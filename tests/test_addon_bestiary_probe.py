"""Bestiary phase 0 probe: every kill source merges into one record, secret values are never compared."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

SOURCE = Path(__file__).resolve().parents[1] / 'WowfCZ_Bestiar/Probe.lua'

# Minimal game: units are tables in UNITS[token]; a unit's identity is secret while hidden[token] is set.
# Secret values are opaque userdata-like tables that blow up when compared or concatenated.
GAME = r'''
now, clock = 100, 1000
printed = {}
timers = {}
SECRET_MT = { __eq = function() error('compared a secret value') end,
              __concat = function() error('concatenated a secret value') end,
              __index = function() error('indexed a secret value') end }
function secret() return setmetatable({}, SECRET_MT) end
function issecretvalue(v) return type(v) == 'table' and getmetatable(v) == SECRET_MT end
UNITS, hidden = {}, {}
local function U(unit) return UNITS[unit] end
local function Id(unit, v) if hidden[unit] then return secret() end return v end
function UnitExists(unit) return U(unit) ~= nil end
function UnitGUID(unit)
    if unit == 'player' then return 'Player-1-00000001' end
    return U(unit) and Id(unit, U(unit).guid)
end
function UnitName(unit)
    if unit == 'player' then return 'Lovec' end
    return U(unit) and Id(unit, U(unit).name)
end
function UnitLevel(unit) return U(unit) and U(unit).level or 10 end
function UnitClassification(unit) return 'normal' end
function UnitCreatureType(unit) return U(unit) and Id(unit, 'Humanoid'), U(unit) and Id(unit, 7) end
function UnitCreatureFamily(unit) return nil end
function UnitIsDead(unit) return U(unit) ~= nil and U(unit).dead == true end
function UnitIsTapDenied(unit) return U(unit) ~= nil and U(unit).tapDenied == true end
function UnitIsPlayer(unit) return false end
function UnitCanAttack() return true end
function UnitReaction() return 2 end
function UnitClass() return 'Hunter', 'HUNTER' end
function UnitTokenFromGUID(guid)
    if issecretvalue(guid) then return secret() end
    for token, u in pairs(UNITS) do if u.guid == guid then return token end end
end
C_Secrets = { ShouldUnitIdentityBeSecret = function(unit) return hidden[unit] == true end }
C_RestrictedActions = { IsAddOnRestrictionActive = function(id) return id == 0 and inCombat == true end }
C_CombatLog = { IsCombatLogRestricted = function() return true end }
C_Map = { GetBestMapForUnit = function() return 1429 end }
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
function RunTimers() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end
function IsInInstance() return false, 'none' end
function IsInRaid() return false end
function IsInGroup() return false end
function InCombatLockdown() return inCombat == true end
function GetTime() return now end
function time() return clock end
function GetBuildInfo() return '1.60.0', '70707', '', 16001 end
function GetLocale() return 'enUS' end
function GetRealmName() return 'Forever' end
function ReloadUI() end
COMBATLOG_XPGAIN_FIRSTPERSON = '%s dies, you gain %d experience.'
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = msg end }
SlashCmdList = {}
LOOT = {}
function GetNumLootItems() return #LOOT end
function GetLootSlotLink(slot) return LOOT[slot].link end
function GetLootSourceInfo(slot) return unpack(LOOT[slot].sources) end
registered, cleuAttempted = {}, false
function CreateFrame()
    local f = {}
    function f:RegisterEvent(event)
        if event:match('^COMBAT_LOG') then cleuAttempted = true end
        registered[event] = true
    end
    function f:UnregisterEvent(event) registered[event] = nil end
    function f:UnregisterAllEvents() registered = {} end
    function f:SetScript(_, fn) f.handler = fn end
    FRAME = f
    return f
end
function Fire(event, ...) FRAME.handler(FRAME, event, ...) end
'''

MURLOC = 'Creature-0-1-0-1-46-0000000001'
WOLF = 'Creature-0-1-0-1-299-0000000002'
BOAR = 'Creature-0-1-0-1-113-0000000003'


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class BestiaryProbeTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(GAME)
        # sonda je volitelná: zapnutá jen s probeOn (nebo s daty sondy z fáze 0)
        self.lua.execute("NS = {}; WowfCZ_BestiarDB = { probeOn = true, opt = { kills = true, raw = true } }")
        self.lua.execute("assert(loadstring(...))('WowfCZ_Bestiar', NS)", SOURCE.read_text(encoding='utf-8'))
        self.lua.execute("Fire('ADDON_LOADED', 'WowfCZ_Bestiar'); Fire('PLAYER_LOGIN')")

    def run_lua(self, code):
        self.lua.execute(code)

    def kills(self):
        return self.lua.eval('WowfCZ_BestiarDB.probe.kills')

    def test_open_world_kill_merges_all_sources(self):
        self.run_lua(f'''
            UNITS.target = {{ guid = '{MURLOC}', name = 'Murloc Forager', level = 3 }}
            UNITS.nameplate1 = UNITS.target
            Fire('PLAYER_TARGET_CHANGED'); Fire('NAME_PLATE_UNIT_ADDED', 'nameplate1')
            UNITS.target.dead = true
            Fire('PARTY_KILL', 'Player-1-00000001', '{MURLOC}')
            now = now + 0.2; Fire('UNIT_DIED', '{MURLOC}')
            Fire('UNIT_HEALTH', 'target'); Fire('UNIT_HEALTH', 'nameplate1')
            Fire('CHAT_MSG_COMBAT_XP_GAIN', 'Murloc Forager dies, you gain 45 experience.')
            now = now + 4
            LOOT = {{ {{ link = '|Hitem:774::|h[Malachite]|h', sources = {{ '{MURLOC}', 1 }} }} }}
            Fire('LOOT_OPENED')
            RunTimers()
        ''')
        kills = self.kills()
        self.assertEqual(len(kills), 1)
        rec = kills[1]
        self.assertEqual(rec.npc, 46)
        self.assertEqual(rec.name, 'Murloc Forager')
        self.assertEqual(rec.by, 'me')
        for src in ('party_kill', 'unit_died', 'unit_dead', 'xp', 'loot'):
            self.assertIsNotNone(rec.src[src], src)
        self.assertEqual(rec['items'][774], 1)
        self.assertEqual(len(self.lua.eval('printed')), 0)
        creature = self.lua.eval('WowfCZ_BestiarDB.probe.creatures[46]')
        self.assertEqual(creature.type, 'Humanoid')
        self.assertEqual(creature.zones[1429], True)

    def test_identity_hidden_in_combat_comes_from_cache(self):
        self.run_lua(f'''
            UNITS.nameplate2 = {{ guid = '{WOLF}', name = 'Prowler', level = 8 }}
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate2')
            inCombat = true; hidden.nameplate2 = true
            UNITS.nameplate2.dead = true
            Fire('PARTY_KILL', secret(), secret())
            Fire('UNIT_HEALTH', 'nameplate2')
            Fire('UNIT_DIED', secret())
            Fire('CHAT_MSG_COMBAT_XP_GAIN', 'Prowler dies, you gain 80 experience.')
            Fire('NAME_PLATE_UNIT_REMOVED', 'nameplate2')
        ''')
        kills = self.kills()
        self.assertEqual(len(kills), 1)
        rec = kills[1]
        self.assertEqual(rec.guid, WOLF)  # the secret PARTY_KILL got the GUID from the cached nameplate
        self.assertEqual(rec.ident, 'cache')
        self.assertEqual(rec.by, '<secret>')
        for src in ('party_kill', 'unit_dead', 'unit_died', 'xp'):
            self.assertIsNotNone(rec.src[src], src)
        stats = self.lua.eval('WowfCZ_BestiarDB.probe.stats')
        self.assertEqual(stats['ident|unit_dead|cache'], 1)

    def test_other_players_kill_and_lonely_secret_death(self):
        self.run_lua(f'''
            UNITS.nameplate3 = {{ guid = '{BOAR}', name = 'Boar', tapDenied = true }}
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate3')
            UNITS.nameplate3.dead = true
            Fire('UNIT_DIED', '{BOAR}')
            now = now + 30
            Fire('UNIT_DIED', secret())
            Fire('UNIT_DIED', 'Player-1-00000099')
            RunTimers()
        ''')
        kills = self.kills()
        self.assertEqual(len(kills), 1)
        self.assertEqual(kills[1].tapDenied, True)
        stats = self.lua.eval('WowfCZ_BestiarDB.probe.stats')
        self.assertEqual(stats['unmatched|unit_died|world/solo/klid'], 1)
        self.assertEqual(stats['death-other|unit_died|Player'], 1)
        # someone else's kill is not printed unless the raw log is on
        self.assertFalse(any('Boar' in m for m in self.lua.eval('printed').values()))

    def test_pet_kill_without_party_kill(self):
        # The pet's target is cleared when the creature dies, so it has to be remembered while fighting.
        self.lua.execute("NS.ProbeSlash('test')")
        self.run_lua(f'''
            function UnitIsUnit() return false end
            UNITS.nameplate4 = {{ guid = '{BOAR}', name = 'Prairie Stalker', level = 7 }}
            UNITS.pettarget = UNITS.nameplate4
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate4'); Fire('UNIT_TARGET', 'pet')
            UNITS.pettarget = nil
            UNITS.nameplate4.dead = true
            Fire('UNIT_HEALTH', 'nameplate4'); Fire('UNIT_DIED', '{BOAR}')
            RunTimers()
        ''')
        rec = self.kills()[1]
        self.assertEqual(rec.petTarget, True)
        self.assertEqual(rec.petAtDeath, False)
        self.assertIsNone(rec.myTarget)
        self.assertEqual(rec.tapDenied, False)
        self.assertIsNone(rec.src['party_kill'])
        self.assertTrue(any('cíl mazlíčka' in m for m in self.lua.eval('printed').values()))

    def test_xp_alone_reveals_missed_kill(self):
        self.run_lua('''
            Fire('CHAT_MSG_COMBAT_XP_GAIN', 'Kobold Vermin dies, you gain 30 experience. (+15 exp Rested bonus)')
            Fire('CHAT_MSG_COMBAT_XP_GAIN', 'You gain 250 experience.')
            Fire('CHAT_MSG_COMBAT_XP_GAIN', secret())
        ''')
        kills = self.kills()
        self.assertEqual(len(kills), 1)
        self.assertEqual(kills[1].name, 'Kobold Vermin')
        self.assertIsNone(kills[1].guid)
        stats = self.lua.eval('WowfCZ_BestiarDB.probe.stats')
        self.assertEqual(stats['xp|nomatch'], 1)
        self.assertEqual(stats['xp|secret'], 1)

    def test_never_registers_combat_log_and_records_blocked_actions(self):
        # The game shows the "addon blocked" popup for this registration even inside pcall.
        self.assertFalse(self.lua.eval('cleuAttempted'))
        self.run_lua('''
            Fire('ADDON_ACTION_FORBIDDEN', 'WowfCZ_Bestiar', 'SomeProtectedFunction()')
            Fire('ADDON_ACTION_FORBIDDEN', 'WowfCZ_Bestiar', 'SomeProtectedFunction()')
            Fire('ADDON_ACTION_FORBIDDEN', 'OtherAddon', 'Whatever()')
        ''')
        blocked = self.lua.eval('WowfCZ_BestiarDB.probe.blocked')
        self.assertEqual(len(blocked), 1)
        self.assertEqual(blocked[1].fn, 'SomeProtectedFunction()')
        self.assertEqual(blocked[1].n, 2)
        self.assertEqual(len(self.lua.eval('printed')), 0)  # save only, no chat output while blocked

    def test_commands(self):
        self.run_lua('''
            UNITS.target = { guid = 'Creature-0-1-0-1-46-0000000001', name = 'Murloc' }
            NS.ProbeSlash('stav')
            NS.ProbeSlash('cil')
            NS.ProbeSlash('api')
            NS.ProbeSlash('')
        ''')
        self.assertEqual(self.lua.eval('WowfCZ_BestiarDB.probe.api.GetLootSourceInfo'), True)
        self.assertEqual(self.lua.eval("WowfCZ_BestiarDB.probe.xpPattern"), '^(.-) dies, you gain %d')
        printed = list(self.lua.eval('printed').values())
        self.assertFalse(any('Chyba' in m for m in printed), printed)
        self.assertTrue(any('Zabití: 0' in m for m in printed))


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class ProbeOffTests(unittest.TestCase):
    def test_probe_is_off_for_players(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute(GAME)
        lua.execute("NS = {}")
        lua.execute("assert(loadstring(...))('WowfCZ_Bestiar', NS)", SOURCE.read_text(encoding='utf-8'))
        lua.execute("Fire('ADDON_LOADED', 'WowfCZ_Bestiar'); Fire('PLAYER_LOGIN')")
        self.assertEqual(lua.eval("WowfCZ_BestiarDB.probeOn"), False)
        self.assertIsNone(lua.eval("WowfCZ_BestiarDB.probe"))
        self.assertEqual(len(lua.eval("registered")), 0)  # vypnutá sonda neposlouchá žádné události
        self.assertEqual(lua.eval("NS.ProbeSlash('stav')"), False)


if __name__ == '__main__':
    unittest.main()
