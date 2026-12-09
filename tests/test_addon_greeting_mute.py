"""Native greetings must be muted before delayed Czech model selection."""
import unittest
import test_addon_greetings as fixture


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class GreetingMuteTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.AddonGreetingTests()
        setup.setUp()
        self.lua = setup.lua
        self.lua.execute('''
            muted = {}; changes = 0
            WowfCZ_GreetingSounds = {101, 102}
            function MuteSoundFile(id) muted[id] = true; changes = changes + 1 end
            function UnmuteSoundFile(id) muted[id] = nil; changes = changes + 1 end
            function UnitCanAttack() return false end
            function UnitIsDead() return false end
            WorldFrame = {}; function GetMouseFocus() return WorldFrame end
        ''')

    def test_loading_model_mutes_before_czech_greeting(self):
        self.lua.execute('''
            WowfCZ_GreetData.npc = {}; units.npc.model = nil
            V.ApplyGreetingMute('npc')
            assert(muted[101] and muted[102], 'English greeting escaped while model loaded')
            units.npc.model = 20; units.npc.sex = 3; Flush()
            V.Greet('greet')
            assert(muted[101] and played[1] == 'g2-1-greet1')
        ''')

    def test_unknown_model_restores_english_and_retry_is_bounded(self):
        self.lua.execute('''
            WowfCZ_GreetData.npc = {}; units.npc.model = nil
            V.ApplyGreetingMute('npc'); assert(muted[101])
            units.npc.model = 999; Flush(); assert(not muted[101])
            units.npc = {guid='Creature-0-0-0-0-999-2', sex=2}
            V.ApplyGreetingMute('npc')
            for i=1,5 do Flush() end
            assert(not muted[101] and #timers == 0)
        ''')

    def test_stale_model_retry_cannot_override_new_hover(self):
        self.lua.execute('''
            WowfCZ_GreetData.npc = {}; units.npc.model = nil
            V.ApplyGreetingMute('npc'); assert(muted[101])
            units.mouseover = {guid='Creature-0-0-0-0-999-2', sex=2, model=999}
            V.ApplyGreetingMute('mouseover'); assert(not muted[101])
            units.npc.model = 10; Flush()
            assert(not muted[101], 'old NPC stole mute state')
        ''')

    def test_dialog_is_known_before_first_visit_without_greeting_pack(self):
        self.lua.execute('''
            WowfCZ_GreetData = nil
            WowfCZ_VoiceData = {['f-s123-human-female-n123-gossip2']={1,'NPC','test/'}}
            V.ApplyGreetingMute('npc')
            assert(muted[101], 'first Czech dialogue not recognized')
            WowfCZ_DB.voiceMuteGreetings = false; V.ApplyGreetingMute('npc')
            assert(not muted[101], 'explicit setting ignored')
        ''')

    def test_target_change_keeps_hover_muted_and_mouse_down_rechecks(self):
        self.lua.execute('''
            units.mouseover = units.npc
            units.target = {guid='Creature-0-0-0-0-999-2',sex=2,model=999}
            Fire('PLAYER_TARGET_CHANGED'); assert(muted[101])
            WowfCZ_DB.voiceMuteGreetings = false
            V.ApplyGreetingMute('npc'); assert(not muted[101])
            WowfCZ_DB.voiceMuteGreetings = true
            Fire('GLOBAL_MOUSE_DOWN'); assert(muted[101])
        ''')

    def test_greeting_retry_does_not_follow_another_spawn(self):
        self.lua.execute('''
            WowfCZ_GreetData.npc = {}; units.npc.model = nil
            V.Greet('greet')
            units.npc = {guid='Creature-0-0-0-0-123-2', sex=3, model=20}
            Flush(); assert(#played == 0)
        ''')
