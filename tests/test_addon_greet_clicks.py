"""Clicking an NPC greets every time, quick repeated clicks make it irritated - like the original client."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class GreetClickTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            WowfCZ_DB = {}; frames = {}; timers = {}; played = {}; clock = 100
            guard = { guid = 'Creature-0-0-0-0-123-1', sex = 2 }
            units = {}
            function GetTime() return clock end
            function UnitGUID(unit) return units[unit] and units[unit].guid end
            function UnitSex(unit) return units[unit] and units[unit].sex or 1 end
            function UnitExists(unit) return units[unit] ~= nil end
            function UnitName() return 'Guard' end
            function UnitCanAttack() return false end
            function UnitIsDead() return false end
            -- NPC mimo dosah interakce: okno nepřijde, pozdrav po kliknutí bez čekání
            function CheckInteractDistance() return false end
            function wipe(t) for k in pairs(t) do t[k] = nil end end
            function strsplit(_, value) return value:match('(%w+)-(%d+)-(%d+)-(%d+)-(%d+)-(%d+)-(%d+)') end
            WorldFrame = {}; focus = WorldFrame
            function GetMouseFocus() return focus end
            function CreateFrame()
                local f = { events = {} }
                function f:RegisterEvent(event) self.events[event] = true end
                function f:SetScript(_, fn) self.event = fn end
                function f:SetSize() end
                function f:SetAlpha() end
                frames[#frames+1] = f; return f
            end
            function Fire(event)
                for _, f in ipairs(frames) do
                    if f.events[event] then f.event(f, event) end
                end
            end
            C_Timer = { After = function(_, fn) timers[#timers+1] = fn end }
            function Flush()
                local pending = timers; timers = {}
                for _, fn in ipairs(pending) do fn() end
            end
            -- kliknutí na NPC ve světě: první ho vezme do cíle, další ho v cíli už má
            function Click(held)
                units.mouseover = guard
                if units.target ~= guard then units.target = guard; Fire('PLAYER_TARGET_CHANGED') end
                Fire('GLOBAL_MOUSE_DOWN'); clock = clock + (held or 0.1); Fire('GLOBAL_MOUSE_UP')
                Flush(); clock = clock + 0.4
            end
            function Last() return (played[#played] or ''):match('%-(%a+)%d+$') end
            WowfCZ_GreetData = { npc = { [123] = '1-1' }, npcSex = { [123] = 2 }, models = {},
                sets = { ['1-1'] = { greet = {1, 2}, bye = {1}, angry = {1, 2} } } }
            WowfCZ_VoiceData = {}
            for _, clip in ipairs({'greet1', 'greet2', 'bye1', 'angry1', 'angry2'}) do
                WowfCZ_VoiceData['g1-1-'..clip] = {1, '', 'test/'}
            end
        ''')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ/Voice.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('''
            V = WowfCZVoice
            V.Play = function(clip) played[#played+1] = clip; return true end
        ''')

    def test_every_click_greets_until_quick_clicks_irritate(self):
        self.lua.execute('''
            for i = 1, 4 do Click(); assert(#played == i and Last() == 'greet', 'click '..i) end
            Click(); assert(#played == 5 and Last() == 'angry')
            Click(); assert(#played == 6 and Last() == 'angry')
            clock = clock + 5 -- řada se přerušila
            Click(); assert(#played == 7 and Last() == 'greet')
        ''')

    def test_npc_with_voiced_dialogue_greets_only_when_window_cannot_open(self):
        self.lua.execute('''
            WowfCZ_VoiceData['n123-greeting'] = {3, '', 'test/'}
            dist, speed = 3, 0
            function CheckInteractDistance(_, index) return dist <= (index == 3 and 10 or 28) end
            function GetUnitSpeed() return speed end
            -- blízko: čeká se na okno rozhovoru, to pozdrav obslouží samo
            Click(); assert(#played == 0, 'greeting would be cut by the dialogue')
            units.npc = guard; Flush(); Flush(); assert(#played == 0)
            units.npc = nil; timers = {}; clock = clock + 5
            -- daleko a v klidu: okno nepřijde, NPC pozdraví hned
            dist = 40; Click(); assert(#played == 1 and Last() == 'greet')
            clock = clock + 5
            -- vzdálené NPC zdraví bez čekání i za pohybu hráče
            speed = 7; Click(); assert(#played == 2)
            Flush(); Flush(); assert(#played == 2, 'no duplicate delayed greeting')
        ''')

    def test_target_change_and_mouse_up_are_one_click(self):
        self.lua.execute('''
            Click(); assert(#played == 1)
            units.target = nil; Click(); assert(#played == 2)
        ''')

    def test_camera_drag_is_not_a_click(self):
        self.lua.execute('''
            Click(); Click(1); assert(#played == 1)
            focus = {}; Click(); assert(#played == 1) -- tlačítko nad oknem rozhraní
        ''')

    def test_window_greets_per_click_but_not_per_dialog_page(self):
        self.lua.execute('''
            units.mouseover = guard; units.target = guard; units.npc = guard
            Fire('GLOBAL_MOUSE_DOWN'); clock = clock + .1; Fire('GLOBAL_MOUSE_UP')
            V.Greet('greet'); Flush(); assert(#played == 1) -- okno zdraví, odložená kontrola už ne
            clock = clock + 1; V.Greet('greet'); assert(#played == 1) -- další stránka rozhovoru
            Fire('GLOBAL_MOUSE_DOWN'); clock = clock + .1; Fire('GLOBAL_MOUSE_UP')
            Flush(); assert(#played == 2) -- okno se znovu neohlásilo: pozdrav za něj
        ''')

    def test_sleeping_npc_does_not_greet(self):
        self.lua.execute('''
            auras = { { name = 'Sleep Visual', spellId = 1 } }
            C_UnitAuras = { GetAuraDataByIndex = function(_, i, filter)
                if filter == 'HELPFUL' then return auras[i] end
            end }
            Click(); assert(#played == 0, 'asleep: no click greeting')
            units.npc = guard; V.Greet('greet'); assert(#played == 0, 'asleep: no window greeting')
            auras = {}; clock = clock + 30
            V.Greet('greet'); assert(#played == 1, 'awake: greets again')
        ''')

    def test_busy_voice_swallows_click(self):
        self.lua.execute('''
            V.current = '1-accept'
            Click(); assert(#played == 0)
            V.current = nil; Click(); assert(#played == 1) -- po dabingu zase zdraví
        ''')


if __name__ == "__main__":
    unittest.main()
