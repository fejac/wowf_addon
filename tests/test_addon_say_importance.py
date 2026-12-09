"""Které hlášky NPC přeruší čtení questu: NPC s questem v deníku, scénka po přijetí questu, hláška k hráči."""
import unittest

from test_addon_bubble_font import BubbleFontTests
from test_addon_quest_objectives import LuaRuntime


@unittest.skipIf(LuaRuntime is None, 'Requires lupa')
class SayImportanceTests(unittest.TestCase):
    setUp = BubbleFontTests.setUp

    def setup_world(self):
        self.lua.execute('''
            clock = 100
            function GetTime() return clock end
            function UnitName(unit) if unit == 'player' then return 'Thrall' end end
            WowfCZ_GreetingData[3] = { Name = 'Ringo', Quests = { 4491 }, Says = {} }
            log = { { 'Zóna', true }, { 'A Little Help From My Friends', false, 4491 } }
            function GetNumQuestLogEntries() return #log end
            function GetQuestLogTitle(i)
                local row = log[i]
                return row[1], nil, nil, row[2], nil, nil, nil, row[3]
            end
            function Event(name, ...)
                for _, f in ipairs(frames) do if f.scripts.OnEvent then f.scripts.OnEvent(nil, name, ...) end end
            end
            I = ns.SayImportance
        ''')

    def test_npc_tied_to_quest_in_log(self):
        self.setup_world()
        self.lua.execute('''
            assert(I('CHAT_MSG_MONSTER_SAY', 3, 'Water... I need water.') == 'quest')
            log[2] = nil; Event('QUEST_REMOVED', 4491) -- quest odevzdaný / zrušený
            clock = clock + 60
            assert(I('CHAT_MSG_MONSTER_SAY', 3, 'Water... I need water.') == nil)
        ''')

    def test_new_client_quest_api_wins(self):
        self.setup_world()
        self.lua.execute('''
            C_QuestLog = { IsOnQuest = function(id) return id == 4491 end }
            log = {}
            assert(I('CHAT_MSG_MONSTER_SAY', 3, 'Hi') == 'quest')
            C_QuestLog = nil
        ''')

    def test_scene_shortly_after_quest_accept_or_turn_in(self):
        self.setup_world()
        self.lua.execute('''
            assert(I('CHAT_MSG_MONSTER_SAY', 99, 'Look over there!') == nil)
            Event('QUEST_ACCEPTED', 2, 123)
            clock = clock + 15
            assert(I('CHAT_MSG_MONSTER_YELL', 99, 'Look over there!') == 'recent')
            assert(I('CHAT_MSG_MONSTER_EMOTE', 99, '%s waves.') == nil) -- činnost se nečte
            clock = clock + 1
            assert(I('CHAT_MSG_MONSTER_SAY', 99, 'Look over there!') == nil)
            Event('QUEST_TURNED_IN', 123); assert(I('CHAT_MSG_MONSTER_SAY', 99, 'Thanks!') == 'recent')
        ''')

    def test_speech_addressed_to_player(self):
        self.setup_world()
        self.lua.execute('''
            assert(I('CHAT_MSG_MONSTER_WHISPER', 99, 'Psst.') == 'addressed')
            assert(I('CHAT_MSG_MONSTER_PARTY', 99, 'Stay close.') == 'addressed')
            assert(I('CHAT_MSG_MONSTER_SAY', 99, 'Hello.', 'Thrall') == 'addressed')
            assert(I('CHAT_MSG_MONSTER_SAY', 99, 'Follow me, Thrall!') == 'addressed')
            assert(I('CHAT_MSG_MONSTER_SAY', 99, 'Hello.', 'Jaina') == nil)
            assert(I('CHAT_MSG_MONSTER_SAY', 99, 'Hello.', 'SECRET') == nil)
        ''')

    def test_importance_reaches_voice(self):
        self.setup_world()
        self.lua.execute('''
            WowfCZ_GreetingData[3].Says = { { en = 'Water!', cz = 'Vodu!', n = 1 } }
            said = {}
            WowfCZVoice = { Say = function(...) said = { ... } end }
            function UnitExists() return false end
            Event('CHAT_MSG_MONSTER_SAY', 'Water!', 'Ringo', '', nil, nil, nil, nil, nil, nil, nil, nil,
                'Creature-0-0-0-0-3-0')
            assert(said[1] == 3 and said[2] == 1 and said[8] == 'quest', tostring(said[8]))
        ''')


if __name__ == '__main__':
    unittest.main()
