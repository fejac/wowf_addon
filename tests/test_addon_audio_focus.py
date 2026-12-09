import unittest
from pathlib import Path
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class AudioFocusTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.VoicePriorityTests(); setup.setUp(); self.lua = setup.lua
        self.lua.execute('''
            cv={Sound_MusicVolume=.8,Sound_AmbienceVolume=.6,Sound_MasterVolume=1,
                Sound_DialogVolume=.7,Sound_SFXVolume=.9,Sound_EnableAllSound='1'}
            function GetCVar(key) return tostring(cv[key] or 1) end
            function SetCVar(key,value) cv[key]=tonumber(value) or value end
            function CreateFrame()
                local f={events={}}
                function f:RegisterEvent(e) self.events[e]=true end
                function f:SetScript(_,fn) self.event=fn end
                focusFrame=f; return f
            end
            function Near(a,b) return math.abs(a-b)<.006 end
        ''')
        root = Path(__file__).resolve().parents[1] / 'WowfCZ'
        for filename in ('NarrationAPI.lua', 'AudioFocus.lua'):
            self.lua.execute((root / filename).read_text(encoding='utf-8'))
        self.lua.execute('F=V.AudioFocus')

    def test_default_off(self):
        self.lua.execute('''
            V.Play('1-accept'); Advance(.9)
            assert(not F.Enabled() and cv.Sound_MusicVolume==.8 and cv.Sound_AmbienceVolume==.6)
        ''')

    def test_fade_is_smooth_and_restores_after_reading(self):
        self.lua.execute('''
            F.SetEnabled(true); V.Play('1-accept'); Advance(.4)
            assert(cv.Sound_MusicVolume<.8 and cv.Sound_MusicVolume>.28)
            Advance(.5)
            assert(Near(cv.Sound_MusicVolume,.28) and Near(cv.Sound_AmbienceVolume,.3))
            assert(cv.Sound_DialogVolume==.7 and cv.Sound_SFXVolume==.9)
            Advance(4)
            assert(Near(cv.Sound_MusicVolume,.8) and Near(cv.Sound_AmbienceVolume,.6))
            assert(not WowfCZ_DB.voiceFocusRestore)
        ''')

    def test_queue_gap_does_not_raise_music_between_lines(self):
        self.lua.execute('''
            F.SetEnabled(true); V.Play('1-accept'); V.Enqueue('2-accept',true)
            Advance(2.7); assert(Near(cv.Sound_MusicVolume,.28))
            Advance(.2); assert(V.current=='2-accept' and Near(cv.Sound_MusicVolume,.28))
        ''')

    def test_pause_restores_and_resume_ducks(self):
        self.lua.execute('''
            F.SetEnabled(true); V.Play('1-accept'); Advance(.9)
            V.Pause(); Advance(.9); assert(Near(cv.Sound_MusicVolume,.8))
            V.Resume(); Advance(.9); assert(Near(cv.Sound_MusicVolume,.28))
        ''')

    def test_disable_mid_fade_restores(self):
        self.lua.execute('''
            F.SetEnabled(true); V.Play('1-accept'); Advance(.3)
            F.SetEnabled(false); Advance(1)
            assert(Near(cv.Sound_MusicVolume,.8) and not WowfCZ_DB.voiceFocusRestore)
        ''')

    def test_manual_game_volume_change_is_preserved(self):
        self.lua.execute('''
            F.SetEnabled(true); V.Play('1-accept'); Advance(.9)
            cv.Sound_MusicVolume=.55
            V.Stop(); Advance(3)
            assert(Near(cv.Sound_MusicVolume,.55) and Near(cv.Sound_AmbienceVolume,.6))
        ''')

    def test_logout_restores_immediately_and_crash_recovery_checks_last_value(self):
        self.lua.execute('''
            F.SetEnabled(true); V.Play('1-accept'); Advance(.9)
            focusFrame.event(focusFrame,'PLAYER_LOGOUT')
            assert(Near(cv.Sound_MusicVolume,.8) and not WowfCZ_DB.voiceFocusRestore)
            WowfCZ_DB.voiceFocusRestore={Music={original=.8,applied=.28},Ambience={original=.6,applied=.3}}
            cv.Sound_MusicVolume=.28; cv.Sound_AmbienceVolume=.4
            focusFrame.event(focusFrame,'PLAYER_LOGIN')
            assert(Near(cv.Sound_MusicVolume,.8) and Near(cv.Sound_AmbienceVolume,.4))
        ''')

    def test_greetings_and_zero_volume_reading_do_not_duck(self):
        self.lua.execute('''
            F.SetEnabled(true); V.Play('g1-1-greet1'); Advance(.9)
            assert(cv.Sound_MusicVolume==.8)
            V.Stop(); WowfCZ_DB.voiceVolumes={quests=0}
            V.Play('1-accept'); Advance(.9); assert(cv.Sound_MusicVolume==.8)
        ''')

    def test_live_level_change_is_relative_to_original(self):
        self.lua.execute('''
            WowfCZ_VoiceData['1-accept'][1]=10
            F.SetEnabled(true); V.Play('1-accept'); Advance(.9)
            F.SetLevel('Music',.5); Advance(.9)
            assert(Near(cv.Sound_MusicVolume,.4))
            V.Stop(); Advance(.9); assert(Near(cv.Sound_MusicVolume,.8))
        ''')

    def test_intro_and_dialog_reading_are_included(self):
        self.lua.execute('''
            F.SetEnabled(true)
            V.dialogInfo['n123-greeting']={title='NPC',text='Hello'}
            V.PlayNpcSpeech('n123-greeting'); Advance(.9)
            assert(Near(cv.Sound_MusicVolume,.28))
            V.StopNpcSpeech(); Advance(3)
            assert(Near(cv.Sound_MusicVolume,.8))
            V.SetIntroVolume(true)
            V.NarrationStarted({clip='intro',part='intro'},'intro'); Advance(.9)
            assert(Near(cv.Sound_MusicVolume,.28))
            V.SetIntroVolume(false); V.NarrationEnded('stopped','intro'); Advance(3)
            assert(Near(cv.Sound_MusicVolume,.8))
        ''')

    def test_sfx_untouched_by_default_and_ducked_when_lowered(self):
        self.lua.execute('''
            F.SetEnabled(true); V.Play('1-accept'); Advance(.9)
            assert(cv.Sound_SFXVolume==.9 and not WowfCZ_DB.voiceFocusRestore.SFX)
            F.SetLevel('SFX',.5); Advance(.9)
            assert(Near(cv.Sound_SFXVolume,.45) and Near(cv.Sound_MusicVolume,.28))
            assert(cv.Sound_DialogVolume==.7)
            V.Stop(); Advance(3)
            assert(Near(cv.Sound_SFXVolume,.9) and not WowfCZ_DB.voiceFocusRestore)
        ''')

    def test_sfx_not_ducked_when_voice_plays_on_sfx_channel(self):
        self.lua.execute('''
            WowfCZ_DB.voiceChannel='SFX'
            F.SetEnabled(true); F.SetLevel('SFX',.5); V.Play('1-accept'); Advance(.9)
            assert(Near(cv.Sound_MusicVolume,.28))
            assert(not (WowfCZ_DB.voiceFocusRestore or {}).SFX)
        ''')

    def test_sfx_crash_recovery(self):
        self.lua.execute('''
            WowfCZ_DB.voiceFocusRestore={SFX={original=.9,applied=.45}}
            cv.Sound_SFXVolume=.45
            focusFrame.event(focusFrame,'PLAYER_LOGIN')
            assert(Near(cv.Sound_SFXVolume,.9) and not WowfCZ_DB.voiceFocusRestore)
        ''')

    def test_muted_voice_channel_does_not_lower_background(self):
        self.lua.execute('''
            cv.Sound_DialogVolume=0
            F.SetEnabled(true); V.Play('1-accept'); Advance(.9)
            assert(cv.Sound_MusicVolume==.8)
        ''')
