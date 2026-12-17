"""Greetings keep the voice of the concrete NPC through dialogue events."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class AddonGreetingTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            WowfCZ_DB = {}; frames = {}; timers = {}; played = {}; clock = 100
            units = { npc = { guid = 'Creature-0-0-0-0-123-1', sex = 2, model = 10 } }
            function GetTime() return clock end
            function UnitGUID(unit) return units[unit] and units[unit].guid end
            function UnitSex(unit) return units[unit] and units[unit].sex or 1 end
            function UnitExists(unit) return units[unit] ~= nil end
            function strsplit(_, value) return value:match('(%w+)-(%d+)-(%d+)-(%d+)-(%d+)-(%d+)-(%d+)') end
            function CreateFrame()
                local f = { events = {} }
                function f:RegisterEvent(event) self.events[event] = true end
                function f:SetScript(_, fn) self.event = fn end
                function f:SetSize() end
                function f:SetAlpha() end
                function f:ClearModel() end
                function f:SetUnit(unit) self.unit = unit end
                function f:GetModelFileID() return units[self.unit].model end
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
            WowfCZ_GreetData = {
                npc = { [123] = '1-1' }, npcSex = { [123] = 2 },
                models = { [10] = { set = 1, voices = {1} }, [20] = { set = 1, voices = {2} } },
                sets = { ['1-1'] = { greet = {1}, bye = {1} }, ['2-1'] = { greet = {1}, bye = {1} } }
            }
            WowfCZ_VoiceData = {}
            for _, voice in ipairs({'1-1', '2-1'}) do
                for _, part in ipairs({'greet', 'bye'}) do
                    WowfCZ_VoiceData['g'..voice..'-'..part..'1'] = {1, '', 'test/'}
                end
            end
        ''')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ/Voice.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('''
            V = WowfCZVoice
            V.IsPlaying = function() return false end
            V.Play = function(clip) played[#played+1] = clip; return true end
            PlayNpcSpeech = V.PlayNpcSpeech
            V.PlayNpcSpeech = V.Play
            function Close()
                units.npc = nil; Fire('GOSSIP_CLOSED'); Flush()
            end
        ''')

    def test_farewell_reports_the_speaker_after_the_npc_unit_disappears(self):
        self.lua.execute("""
            function UnitName(unit) if units[unit] then return "Kaya" end end
            function PlaySoundFile() return true, 1 end
            C_Timer.NewTimer = function() return {Cancel=function() end} end
            V.NarrationStarted = function(info) last=info end
            V.Greet('greet')
            V.PlayNpcSpeech = PlayNpcSpeech
            Close()
            assert(last and last.part == 'bye' and last.npcId == 123)
            assert(last.who == 'Kaya' and last.title == 'Kaya')
        """)

    def test_player_gender_variant_wins_over_shared_clip(self):
        # hláška s $P má klipy m-/f- podle pohlaví hráče; ostatní hlášky zůstávají bez předpony
        self.lua.execute("""
            WowfCZ_VoiceData['m-g1-1-greet1'] = {1, '', 'test/'}
            WowfCZ_VoiceData['f-g1-1-greet1'] = {1, '', 'test/'}
            units.player = { sex = 3 }
            V.Greet('greet')
            assert(played[1] == 'f-g1-1-greet1', tostring(played[1]))
            Close()
            assert(played[2] == 'g1-1-bye1', tostring(played[2]))
        """)

    def test_vendor_with_multiple_bodies_uses_matching_set_even_for_same_sex(self):
        # #390: Fizzlefuse bývá goblin i troll. Oba modely jsou mužské.
        self.lua.execute('''
            local data = WowfCZ_GreetData
            data.npc[248200], data.npcSex[248200] = '52-9', 2
            data.models[122560] = { set = 8, voices = {35} }
            data.modelSex = { [122560] = 2 }
            WowfCZ_VoiceBodies = { npcs = { [248200] = true }, models = { [122560] = 'troll-male' } }
            for _, key in ipairs({'52-9', '35-8', 'n248200-9'}) do
                data.sets[key] = { vendor = {1}, bye = {1} }
                WowfCZ_VoiceData['g'..key..'-vendor1'] = {1, '', 'test/'}
                WowfCZ_VoiceData['g'..key..'-bye1'] = {1, '', 'test/'}
            end
            local function Visit(spawn)
                units.npc = { guid = 'Creature-0-0-0-0-248200-'..spawn, sex = 2, model = 122560 }
                V.Greet('vendor'); Close()
            end
            Visit(1)
            assert(played[1]=='g35-8-vendor1' and played[2]=='g35-8-bye1', tostring(played[1]))
            data.npc[248200] = 'n248200-9'
            Visit(2)
            assert(played[3]=='gn248200-9-vendor1', 'keep custom recordings')
            data.npc[248200], data.models[122560].set = '52-9', 9
            Visit(3)
            assert(played[5]=='g52-9-vendor1', 'keep the assigned voice in the same set')
            data.models[122560].set, WowfCZ_VoiceBodies = 8, nil
            Visit(4)
            assert(played[7]=='g52-9-vendor1', 'keep the assigned voice without body variants')
        ''')

    def test_unknown_sex_waits_before_using_fixed_voice(self):
        self.lua.execute('''
            units.npc.sex = 1; units.npc.model = 20
            V.Greet('greet')
            assert(#played == 0, 'must wait for the actual NPC sex')
            units.npc.sex = 3; Flush()
            Close()
            assert(played[1] == 'g2-1-greet1' and played[2] == 'g2-1-bye1')
        ''')

    def test_later_dialogue_event_keeps_greeting_voice(self):
        self.lua.execute('''
            units.npc.sex = 3; units.npc.model = 20
            V.Greet('greet')
            units.npc.sex = 1
            V.Greet('greet', nil, true)
            Close()
            assert(played[1] == 'g2-1-greet1' and played[2] == 'g2-1-bye1', 'voice changed at farewell')
        ''')

    def test_target_greeting_keeps_voice_when_dialogue_opens(self):
        self.lua.execute('''
            units.target = units.npc; units.npc = nil
            units.target.sex = 3; units.target.model = 20
            V.Greet('greet', nil, false, 'target')
            units.npc = units.target; units.npc.sex = 1
            V.Greet('greet')
            Close()
            assert(#played == 2 and played[1] == 'g2-1-greet1' and played[2] == 'g2-1-bye1')
        ''')

    def test_loaded_sex_does_not_change_voice_mid_visit(self):
        self.lua.execute('''
            V.Greet('greet')
            units.npc.sex = 3; units.npc.model = 20
            V.Greet('vendor', nil, true)
            Close()
            assert(played[1] == 'g1-1-greet1' and played[2] == 'g1-1-bye1')
        ''')

    def test_unknown_model_and_unavailable_sex_exhaust_retries_without_guessing(self):
        self.lua.execute('''
            units.npc.sex = 1; units.npc.model = 999
            V.Greet('greet')
            for i = 1, 5 do Flush() end
            assert(#timers == 0 and #played == 0)
            Close()
            assert(#played == 0)
        ''')

    def test_loaded_model_can_identify_body_when_unit_sex_is_unavailable(self):
        self.lua.execute('''
            units.npc.sex = 1
            V.Greet('greet')
            assert(#played==1 and played[1]=='g1-1-greet1')
        ''')

    def test_retry_does_not_greet_different_spawn_with_same_npc_id(self):
        self.lua.execute('''
            WowfCZ_GreetData.npc = {}; units.npc.model = nil
            V.Greet('greet')
            units.npc = { guid = 'Creature-0-0-0-0-123-2', sex = 3, model = 20 }
            Flush()
            assert(#played == 0, 'retry followed another NPC instance')
        ''')

    def test_different_spawns_with_same_id_use_their_own_voice(self):
        self.lua.execute('''
            V.Greet('greet'); Close()
            units.npc = { guid = 'Creature-0-0-0-0-123-2', sex = 3, model = 20 }
            V.Greet('greet'); Close()
            assert(played[1] == 'g1-1-greet1' and played[2] == 'g1-1-bye1')
            assert(played[3] == 'g2-1-greet1' and played[4] == 'g2-1-bye1')
        ''')
