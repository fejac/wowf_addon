"""Bestiary tracker (phase 2): kills from every source count once, the collection is per NPC and account-wide,
discoveries wait until combat ends."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

from test_addon_bestiary_probe import GAME

ADDON = Path(__file__).resolve().parents[1] / 'WowfCZ_Bestiar'

# Two cards: murlocs (two variants) and a boss with an encounter.
DATA = r'''
WowfCZ_BestiarData = { cards = {}, npcs = {}, encounters = {}, zones = {}, categories = {}, types = {} }
local D = WowfCZ_BestiarData
D.cards[1000001] = { "Murloc", "Murlok", "humanoid", "humanoid", 1, 12, { 1429 }, 0, "", "", 0 }
D.cards[639] = { "Edwin VanCleef", "", "boss", "humanoid", 21, 21, { }, 2, "", "", 2747 }
D.npcs[46] = { 1000001, "Murloc Forager", 9, 10, 0 }
D.npcs[285] = { 1000001, "Murloc", 8, 8, 0 }
D.npcs[639] = { 639, "Edwin VanCleef", 21, 21, 3 }
D.encounters[2747] = 639
'''

FORAGER = 'Creature-0-1-0-1-46-0000000001'
FORAGER2 = 'Creature-0-1-0-1-46-0000000002'
MURLOC = 'Creature-0-1-0-1-285-0000000003'
VANCLEEF = 'Creature-0-1-0-1-639-0000000004'


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class TrackerTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(GAME)
        self.lua.execute(DATA)
        self.lua.execute('''
            NS = {}
            FRAMES = {}
            local make = CreateFrame
            function CreateFrame(...) local f = make(...); FRAMES[#FRAMES + 1] = f; return f end
            function Fire(event, ...) for _, f in ipairs(FRAMES) do f.handler(f, event, ...) end end
            function UnitTokenFromGUID(guid)
                if issecretvalue(guid) then return secret() end
                for token, u in pairs(UNITS) do if u.guid == guid then return token end end
            end
        ''')
        source = (ADDON / 'Tracker.lua').read_text(encoding='utf-8')
        self.lua.execute("assert(loadstring(...))('WowfCZ_Bestiar', NS)", source)
        self.lua.execute("Fire('ADDON_LOADED', 'WowfCZ_Bestiar'); Fire('PLAYER_LOGIN')")

    def npc(self, nid):
        return self.lua.eval(f'WowfCZ_BestiarDB.collection.npcs[{nid}]')

    def stage(self, ref):
        return self.lua.eval(f'NS.Tracker.CardState({ref}).stage')

    def test_party_kill_counts_once_across_sources(self):
        self.lua.execute(f'''
            UNITS.target = {{ guid = '{FORAGER}', name = 'Murloc Forager' }}
            Fire('PLAYER_TARGET_CHANGED')
            UNITS.target.dead = true
            Fire('PARTY_KILL', 'Player-1-00000001', '{FORAGER}')
            Fire('UNIT_HEALTH', 'target')
            Fire('CHAT_MSG_COMBAT_XP_GAIN', 'Murloc Forager dies, you gain 45 experience.')
        ''')
        rec = self.npc(46)
        self.assertEqual((rec.k, rec.fb, rec.fz), (1, 'Lovec', 1429))
        self.assertEqual(self.stage(1000001), 2)
        printed = list(self.lua.eval('printed').values())
        self.assertTrue(any('Uloven: Murlok' in m for m in printed), printed)

    def test_discovery_toast_can_toggle_without_affecting_collection(self):
        self.lua.execute('''
            local function noop() end
            local properties = { __index = function() return noop end }
            local function region() return setmetatable({ GetStringHeight = function() return 12 end }, properties) end
            toast = setmetatable({
                CreateTexture = region, CreateFontString = region,
                Show = function(self) self.visible = true end,
                Hide = function(self) self.visible = false end,
            }, properties)
            local originalCreate = CreateFrame
            function CreateFrame(kind, name, ...)
                if name == 'WowfCZ_BestiarToast' then return toast end
                return originalCreate(kind, name, ...)
            end
            sounds = 0
            SOUNDKIT = { IG_QUEST_LOG_OPEN = 875 }
            function PlaySound() sounds = sounds + 1 end
        ''')
        source = (ADDON / 'Toast.lua').read_text(encoding='utf-8')
        self.lua.execute("assert(loadstring(...))('WowfCZ_Bestiar', NS)", source)
        self.lua.execute(f'''
            SlashCmdList.WOWFCZBESTIAR('oznameni')
            UNITS.target = {{ guid = '{FORAGER}', name = 'Murloc Forager' }}
            Fire('PLAYER_TARGET_CHANGED')
            Fire('PARTY_KILL', 'Player-1-00000001', '{FORAGER}')
        ''')
        self.assertEqual(self.stage(1000001), 2)
        self.assertFalse(self.lua.eval('toast.visible == true'))
        self.assertEqual(self.lua.eval('sounds'), 0)
        self.lua.execute("SlashCmdList.WOWFCZBESTIAR('oznameni'); Fire('BOSS_KILL', 2747, 'Edwin VanCleef')")
        self.assertTrue(self.lua.eval('toast.visible'))
        self.assertEqual(self.lua.eval('sounds'), 1)
        self.lua.execute("SlashCmdList.WOWFCZBESTIAR('oznameni')")
        self.assertFalse(self.lua.eval('toast.visible'))
        self.assertTrue(self.lua.eval('NS.Tracker.Setting("plates") and NS.Tracker.Setting("tooltip")'))

    def test_pet_kill_needs_our_tag_and_engagement(self):
        self.lua.execute(f'''
            UNITS.nameplate1 = {{ guid = '{FORAGER}', name = 'Murloc Forager' }}
            UNITS.pettarget = UNITS.nameplate1
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate1'); Fire('UNIT_TARGET', 'pet')
            UNITS.pettarget = nil
            UNITS.nameplate1.dead = true
            Fire('UNIT_HEALTH', 'nameplate1')
            -- tvor s cizím tagem se nepočítá
            UNITS.nameplate2 = {{ guid = '{FORAGER2}', name = 'Murloc Forager', tapDenied = true }}
            UNITS.pettarget = UNITS.nameplate2
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate2'); Fire('UNIT_TARGET', 'pet')
            UNITS.nameplate2.dead = true
            Fire('UNIT_HEALTH', 'nameplate2')
            -- tvor, na kterého nikdo z nás neútočil (zabila ho stráž), se nepočítá
            UNITS.nameplate3 = {{ guid = '{MURLOC}', name = 'Murloc' }}
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate3')
            UNITS.nameplate3.dead = true
            Fire('UNIT_HEALTH', 'nameplate3')
        ''')
        self.assertEqual(self.npc(46).k, 1)
        self.assertIsNone(self.npc(285).k)  # jen Stopa
        self.assertEqual(self.stage(1000001), 2)

    def test_hidden_identity_uses_cached_nameplate(self):
        self.lua.execute(f'''
            UNITS.nameplate1 = {{ guid = '{MURLOC}', name = 'Murloc' }}
            UNITS.target = UNITS.nameplate1
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate1'); Fire('PLAYER_TARGET_CHANGED')
            inCombat = true; hidden.nameplate1 = true; hidden.target = true
            UNITS.nameplate1.dead = true
            Fire('PARTY_KILL', secret(), secret())
            Fire('UNIT_HEALTH', 'nameplate1'); Fire('UNIT_HEALTH', 'target')
        ''')
        self.assertEqual(self.npc(285).k, 1)
        printed = list(self.lua.eval('printed').values())
        self.assertFalse(any('Uloven' in m for m in printed))  # v boji nic
        self.lua.execute("inCombat = false; Fire('PLAYER_REGEN_ENABLED')")
        printed = list(self.lua.eval('printed').values())
        self.assertEqual(sum('Uloven: Murlok' in m for m in printed), 1)

    def test_boss_kill_by_encounter_and_no_double_count(self):
        self.lua.execute("Fire('BOSS_KILL', 2747, 'Edwin VanCleef')")
        self.assertEqual(self.lua.eval('WowfCZ_BestiarDB.collection.bosses[2747].k'), 1)
        self.assertGreaterEqual(self.stage(639), 2)
        self.lua.execute(f'''
            UNITS.target = {{ guid = '{VANCLEEF}', name = 'Edwin VanCleef' }}
            Fire('PARTY_KILL', 'Player-1-00000001', '{VANCLEEF}')
            Fire('BOSS_KILL', 2747, 'Edwin VanCleef')
        ''')
        self.assertEqual(self.npc(639).k, 1)
        self.assertEqual(self.lua.eval('WowfCZ_BestiarDB.collection.bosses[2747].k'), 1)

    def test_encounter_end_counts_boss_in_forever(self):
        """Forever BOSS_KILL neposílá - boss se započítá z ENCOUNTER_END (jen úspěšný, jednou)."""
        self.lua.execute('''
            Fire('ENCOUNTER_END', 2747, 'Edwin VanCleef', 1, 5, 0)
            Fire('ENCOUNTER_END', 2747, 'Edwin VanCleef', 1, 5, secret())
        ''')
        self.assertIsNone(self.lua.eval('WowfCZ_BestiarDB.collection.bosses[2747]'))
        self.lua.execute('''
            Fire('ENCOUNTER_END', 2747, 'Edwin VanCleef', 1, 5, 1)
            Fire('BOSS_KILL', 2747, 'Edwin VanCleef')
        ''')
        self.assertEqual(self.lua.eval('WowfCZ_BestiarDB.collection.bosses[2747].k'), 1)
        self.assertGreaterEqual(self.stage(639), 2)

    def test_encounter_progress_only_applies_to_exported_owner(self):
        self.lua.execute('''
            local d = WowfCZ_BestiarData
            d.cards[640] = { "Edwin VanCleef", "", "boss", "humanoid", 0, 0, {}, 0, "", "", 2747 }
            d.npcs[640] = { 640, "Edwin VanCleef", 0, 0, 3 }
            d.encounters[2748] = 639
            d.encounters[2749] = 0
            Fire('ENCOUNTER_END', 2748, 'Edwin VanCleef', 1, 5, 1)
            Fire('ENCOUNTER_END', 2749, 'Ambiguous encounter', 1, 5, 1)
        ''')
        self.assertEqual(self.lua.eval('WowfCZ_BestiarDB.collection.bosses[2749].k'), 1)
        self.assertGreaterEqual(self.stage(639), 2)
        self.assertEqual(self.stage(640), 0)
        self.lua.execute("NS.Tracker.Kill(640, 'Creature-0-1-0-1-640-0000000001', 'Edwin VanCleef')")
        self.assertGreaterEqual(self.stage(640), 2)

    def test_probe_encounters_are_synced_once(self):
        """Zabití bossů, která zapsala jen sonda, se při načtení dohrají do sbírky - a jen jednou."""
        self.lua.execute('''
            WowfCZ_BestiarDB.probe = { encounters = {
                { t = 1000, id = 2747, name = 'Edwin VanCleef', success = 1 },
                { t = 1001, id = 2747, name = 'Edwin VanCleef', success = 0 },
                { t = 1002, id = 9999, name = 'Neznámý', success = 1 } } }
            WowfCZ_BestiarDB.collection.bossSync = nil
            Fire('ADDON_LOADED', 'WowfCZ_Bestiar')
        ''')
        self.assertEqual(self.lua.eval('WowfCZ_BestiarDB.collection.bosses[2747].k'), 1)
        self.assertEqual(self.lua.eval('WowfCZ_BestiarDB.collection.bosses[2747].f'), 1000)
        self.lua.execute("Fire('ADDON_LOADED', 'WowfCZ_Bestiar')")
        self.assertEqual(self.lua.eval('WowfCZ_BestiarDB.collection.bosses[2747].k'), 1)

    def test_xp_message_is_fallback_by_name(self):
        self.lua.execute('''
            Fire('CHAT_MSG_COMBAT_XP_GAIN', 'Murloc dies, you gain 30 experience.')
            Fire('CHAT_MSG_COMBAT_XP_GAIN', 'You gain 250 experience.')
            Fire('CHAT_MSG_COMBAT_XP_GAIN', 'Unknown Thing dies, you gain 5 experience.')
            Fire('CHAT_MSG_COMBAT_XP_GAIN', secret())
        ''')
        self.assertEqual(self.npc(285).k, 1)

    def test_loot_counts_once_per_creature(self):
        self.lua.execute(f'''
            LOOT = {{ {{ link = '|Hitem:774::|h[Malachite]|h', sources = {{ '{FORAGER}', 1 }} }},
                     {{ link = '|Hitem:730::|h[Murloc Eye]|h', sources = {{ '{FORAGER}', 2 }} }} }}
            Fire('LOOT_OPENED'); Fire('LOOT_OPENED')
        ''')
        loot = self.npc(46).l
        self.assertEqual((loot[774], loot[730]), (1, 2))

    def test_stages_and_killed_by(self):
        for i in range(10):
            self.lua.execute(f"Fire('PARTY_KILL', 'Player-1-00000001', 'Creature-0-1-0-1-46-00000001{i:02d}')")
        self.assertEqual(self.stage(1000001), 3)  # 10 zabití: Prozkoumán
        self.lua.execute(f"Fire('PARTY_KILL', 'Player-1-00000001', '{MURLOC}')")
        self.assertEqual(self.stage(1000001), 4)  # všechny varianty: Mistr lovec
        self.lua.execute(f'''
            UNITS.target = {{ guid = '{MURLOC}', name = 'Murloc' }}
            Fire('PLAYER_DEAD')
        ''')
        self.assertEqual(self.npc(285).d, 1)
        self.assertEqual(self.lua.eval('NS.Tracker.CardState(1000001).killedBy'), 1)

    def death(self, recap):
        """Smrt hráče s rekapitulací smrti: recap = seznam pokusů (None = ještě není, jinak tabulka událostí)."""
        self.lua.execute(f'''
            UNITS.target = {{ guid = '{MURLOC}', name = 'Murloc' }}
            UNITS.nameplate1 = {{ guid = '{FORAGER}', name = 'Murloc Forager' }}
            Fire('PLAYER_TARGET_CHANGED'); Fire('NAME_PLATE_UNIT_ADDED', 'nameplate1')
            RECAP = {recap}
            local call = 0
            -- každý pokus addonu začíná HasRecapEvents; poslední položka RECAP platí i pro další pokusy
            C_DeathRecap = {{
                HasRecapEvents = function()
                    call = call + 1
                    return RECAP[math.min(call, #RECAP)] ~= false
                end,
                GetRecapEvents = function() return RECAP[math.min(call, #RECAP)] or nil end,
            }}
            Fire('PLAYER_DEAD')
            for i = 1, 12 do RunTimers() end
        ''')

    def test_death_goes_to_killing_blow_not_target(self):
        # v cíli murlok, smrtící ránu dal Murloc Forager ze jmenovky
        self.death("{ { { sourceName = 'Murloc Forager' }, { sourceName = 'Murloc' } } }")
        self.assertEqual(self.npc(46).d, 1)
        self.assertIsNone(self.npc(285).d)

    def test_death_waits_for_recap(self):
        self.death("{ false, false, { { sourceName = 'Murloc Forager' } } }")
        self.assertEqual(self.npc(46).d, 1)

    def test_death_falls_back_to_target_without_recap(self):
        self.death("{ false }")  # rekapitulace nedorazí ani po opakovaných pokusech
        self.assertEqual(self.npc(285).d, 1)
        self.assertIsNone(self.npc(46).d)

    def test_death_by_environment_or_hidden_caster_counts_for_nobody(self):
        self.death("{ { { sourceName = nil } } }")  # pád, oheň…
        self.death("{ { { sourceName = 'Murloc Forager', hideCaster = true } } }")
        self.assertIsNone(self.npc(46).d)
        self.assertIsNone(self.npc(285).d)

    def stats(self, values, player='Lovec'):
        """Herní statistiky a kritéria achievementů přihlášené postavy."""
        self.lua.execute(f'''
            STATS = {values}
            function GetStatistic(id) return STATS[id] or '--', false, id end
            function GetAchievementNumCriteria(id) return id == 62031 and 2 or 0 end
            function GetAchievementCriteriaInfo(id, i)
                -- criteriaString, criteriaType, completed, quantity, reqQuantity, charName, flags, assetID
                if i == 1 then return 'Murloc', 0, true, 1, 1, nil, 0, 285 end
                return 'Kobold', 0, false, 0, 1, nil, 0, 6
            end
            local name = UnitName
            UnitName = function(unit) if unit == 'player' then return '{player}' end return name(unit) end
        ''')

    def test_boss_kills_from_game_statistics(self):
        self.stats("{ [63570] = '3' }")
        self.lua.execute("Fire('PLAYER_ENTERING_WORLD'); RunTimers(); Fire('PLAYER_ENTERING_WORLD'); RunTimers()")
        vancleef = self.npc(639)
        self.assertEqual((vancleef.k, vancleef.fs, vancleef.fb), (3, 1, 'Lovec'))
        self.assertGreaterEqual(self.stage(639), 2)
        self.assertEqual(self.npc(285).k, 1)  # splněné kritérium achievementu Spelunker
        self.assertIsNone(self.npc(6))         # nesplněné ne
        self.assertTrue(self.lua.eval('NS.Tracker.CardState(639).firstStat'))
        self.assertEqual(len(self.lua.eval('printed')), 0)  # zpětný import bez oznámení
        # druhá postava účtu: statistiky postav se sčítají
        self.stats("{ [63570] = '2' }", player='Alt')
        self.lua.execute('NS.Tracker.ImportStatistics()')
        self.assertEqual(self.npc(639).k, 5)
        # opakovaný import stejné postavy nic nezdvojí
        self.lua.execute('NS.Tracker.ImportStatistics()')
        self.assertEqual(self.npc(639).k, 5)

    def test_tracked_kills_are_not_doubled_by_statistics(self):
        for i in range(4):
            self.lua.execute(f"Fire('PARTY_KILL', 'Player-1-00000001', 'Creature-0-1-0-1-639-00000009{i}')")
        self.stats("{ [63570] = '3' }")  # statistika obsahuje i zabití, která addon napočítal
        self.lua.execute('NS.Tracker.ImportStatistics()')
        rec = self.npc(639)
        self.assertEqual(rec.k, 4)
        self.assertIsNone(rec.fs)  # první lov zůstává ten skutečný

    def test_seen_is_quiet_and_catalog_is_kept(self):
        self.lua.execute(f'''
            UNITS.mouseover = {{ guid = '{FORAGER}', name = 'Murloc Forager', level = 9 }}
            taxi = true
            function UnitOnTaxi() return taxi end
            Fire('UPDATE_MOUSEOVER_UNIT')
        ''')
        self.assertEqual(self.stage(1000001), 0)
        self.assertIsNone(self.lua.eval('WowfCZ_BestiarDB.tracker.creatures[46]'))
        self.lua.execute("taxi = false; Fire('UPDATE_MOUSEOVER_UNIT'); Fire('PLAYER_REGEN_ENABLED')")
        self.assertEqual(self.stage(1000001), 1)  # Stopa
        self.assertEqual(len(self.lua.eval('printed')), 0)
        cat = self.lua.eval('WowfCZ_BestiarDB.tracker.creatures[46]')
        self.assertEqual((cat.typeID, cat.minLevel), (7, 9))

    def give_goals(self):
        """Murloci s poznatky kronikáře z webu (bestiary.insights + lore_parts)."""
        self.lua.execute('''
            HOUR, ZONE = 12, 1429
            function GetGameTime() return HOUR, 0 end
            C_Map.GetBestMapForUnit = function() return ZONE end
            local card = WowfCZ_BestiarData.cards[1000001]
            card[12] = "kills,night,zones,loot,stronger,death"
            card[13] = { "Část 1.", "Část 2.", "Část 3.", "Část 4." }
            N = 0
            function KillForager(level)
                N = N + 1
                local guid = string.format('Creature-0-1-0-1-46-0000009%03d', N)
                UNITS.target = { guid = guid, name = 'Murloc Forager', level = level }
                Fire('PLAYER_TARGET_CHANGED')
                Fire('PARTY_KILL', 'Player-1-00000001', guid)
                return guid
            end
        ''')

    def state(self):
        return self.lua.eval('NS.Tracker.CardState(1000001)')

    def test_insights_unlock_explored_stage(self):
        self.give_goals()
        guid = self.lua.eval('KillForager(9)')
        st = self.state()
        self.assertEqual((st.stage, st.goalsDone, st.goalsTotal), (2, 0, 4))
        self.lua.execute(f'''
            LOOT = {{ {{ link = '|Hitem:774::|h[Malachite]|h', sources = {{ '{guid}', 1 }} }} }}
            Fire('LOOT_OPENED')
        ''')
        printed = list(self.lua.eval('printed').values())
        self.assertTrue(any('Nový poznatek: Murlok' in m for m in printed), printed)
        self.lua.execute("HOUR = 23; KillForager(9); HOUR = 12; ZONE = 1436; KillForager(9)")
        st = self.state()
        self.assertEqual((st.goalsDone, st.stage), (3, 2))  # kořist, noc, dva kraje; zbývá 10 zabití
        goals = {g.key: g for g in st.goals.values()}
        self.assertEqual((goals['kills'].have, goals['kills'].need), (3, 10))
        self.lua.execute("for i = 1, 7 do KillForager(9) end")
        st = self.state()
        # tajné poznatky (silnější tvor, smrt) do stupně Prozkoumán nepatří
        self.assertEqual((st.goalsDone, st.stage, st.secrets), (4, 3, 0))
        self.assertEqual(self.lua.eval('NS.Tracker.GoalText(NS.Tracker.CardState(1000001).goals[5])'),
                         'Tajný poznatek')
        self.lua.execute("KillForager(14)")  # o 4 úrovně silnější než hráč (10)
        self.assertEqual(self.state().secrets, 1)
        self.assertEqual(self.lua.eval('NS.Tracker.GoalText(NS.Tracker.CardState(1000001).goals[5])'),
                         'Ulov kus aspoň o 3 úrovně silnější, než jsi ty')

    def test_elite_leader_does_not_lower_kills_for_species(self):
        # Medvěd: běžné varianty a elitní vůdce (Ol' Sooty) - ulovit se má 10 kusů, ne 3 jako u elitních
        self.give_goals()
        self.lua.execute("WowfCZ_BestiarData.npcs[1225] = { 1000001, \"Ol' Sooty\", 20, 20, 1 }")
        self.lua.execute('''
            WowfCZ_BestiarData.cards[1000003] = { "Ogre", "", "humanoid", "humanoid", 1, 1, { }, 2, "", "", 0, "kills" }
            WowfCZ_BestiarData.npcs[700] = { 1000003, "Ogre Brute", 30, 30, 1 }
        ''')
        self.lua.execute("for i = 1, 5 do KillForager(9) end")
        goals = {g.key: g for g in self.state().goals.values()}
        self.assertEqual((goals['kills'].have, goals['kills'].need, goals['kills'].done), (5, 10, False))
        # karta jen z elitních variant: 3 kusy
        self.assertEqual(self.lua.eval('NS.Tracker.CardState(1000003).goals[1].need'), 3)

    def test_first_kill_does_not_announce_insights_separately(self):
        self.give_goals()
        self.lua.execute("HOUR = 23; KillForager(9)")  # první ulovení v noci
        printed = list(self.lua.eval('printed').values())
        self.assertEqual(printed, ['|cff66ccff[Bestiář]|r Uloven: Murlok'])
        self.assertEqual(self.state().goalsDone, 1)

    def test_settings_toggle(self):
        self.lua.execute("SlashCmdList.WOWFCZBESTIAR('jmenovky')")
        self.assertFalse(self.lua.eval("NS.Tracker.Setting('plates')"))
        self.assertTrue(self.lua.eval("NS.Tracker.Setting('tooltip')"))
        self.lua.execute("SlashCmdList.WOWFCZBESTIAR('jmenovky')")
        self.assertTrue(self.lua.eval("NS.Tracker.Setting('plates')"))

    def test_slash_summary(self):
        self.lua.execute(f"Fire('PARTY_KILL', 'Player-1-00000001', '{FORAGER}')")
        self.lua.execute("SlashCmdList.WOWFCZBESTIAR('')")
        printed = list(self.lua.eval('printed').values())
        self.assertTrue(any('Karet: 2' in m and 'uloven 1' in m for m in printed), printed)


if __name__ == '__main__':
    unittest.main()
