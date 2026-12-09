"""Regrese přehrávání intra v Lua 5.1 bez běžící hry."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Lua regresní testy vyžadují volitelný balíček lupa")
class AddonIntroTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            frames = {}; timers = {}; stopped = {}; soundID = 0; background = "0"; movieSubtitle = "1"
            SlashCmdList = {}; DEFAULT_CHAT_FRAME = { AddMessage = function() end }
            WowfCZ_IntroData = { [1] = { file = "intro.mp3", length = 60 } }
            function CreateFrame()
                local f = { scripts = {}, shown = false }
                function f:RegisterEvent() end
                function f:SetScript(event, callback) self.scripts[event] = callback end
                function f:Hide() self.shown = false end
                function f:Show() self.shown = true end
                frames[#frames + 1] = f
                return f
            end
            function GetTime() return 10 end
            function UnitRace() return "Human", "Human", 1 end
            function UnitLevel() return 1 end
            function GetCVar(name) return name == "movieSubtitle" and movieSubtitle or background end
            function SetCVar(name, value)
                if name == "movieSubtitle" then movieSubtitle = value else background = value end
            end
            function PlaySoundFile()
                soundID = soundID + 1
                return true, soundID
            end
            function StopSound(handle) stopped[#stopped + 1] = handle end
            C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
            function Event(event, arg) frames[2].scripts.OnEvent(nil, event, arg) end
        ''')
        source = Path(__file__).resolve().parents[1] / "WowfCZ" / "Intro.lua"
        self.lua.execute(source.read_text(encoding="utf-8"))

    def test_game_subtitles_default_off_but_czech_subtitles_stay_on(self):
        self.lua.execute('''
            WowfCZ_IntroDB = { enabled = true, subtitles = true }
            Event("ADDON_LOADED", "OtherAddon")
            assert(movieSubtitle == "1")
            Event("ADDON_LOADED", "WowfCZ")
            assert(movieSubtitle == "0")
            assert(WowfCZIntro.Opt("subtitles") == true)
            assert(background == "0")
            movieSubtitle = "1"
            Event("PLAYER_LOGIN")
            Event("ADDON_LOADED", "WowfCZ")
            assert(movieSubtitle == "1") -- pozdější ruční změna se nepřepisuje
        ''')

    def test_game_subtitles_default_applies_for_new_installation(self):
        self.lua.execute('''
            Event("PLAYER_LOGIN")
            assert(movieSubtitle == "0" and WowfCZ_IntroDB.gameSubtitlesInitialized)
            assert(WowfCZIntro.Opt("subtitles") == true)
        ''')

    def test_skipping_intro_stops_the_playing_sound(self):
        self.lua.execute('Event("CINEMATIC_START"); Event("CINEMATIC_STOP"); timers[1]()')
        state = self.lua.globals()
        self.assertEqual(state.stopped[1], 1)
        self.assertFalse(state.WowfCZIntro.IsPlaying())
        self.assertFalse(state.frames[1].shown)
        self.assertEqual(state.background, "0")

    def test_replaying_stops_previous_sound_and_keeps_new_handle(self):
        self.lua.execute('WowfCZIntro.Play(1); WowfCZIntro.Play(1); WowfCZIntro.Stop()')
        self.assertEqual(list(self.lua.globals().stopped.values()), [1, 2])

    def test_repeated_start_mid_intro_does_not_restart_audio(self):
        self.lua.execute('''
            clock=0; GetTime=function() return clock end
            Event('CINEMATIC_START'); clock=30; Event('CINEMATIC_START')
            assert(soundID==1 and #stopped==0 and WowfCZIntro.IsPlaying())
        ''')

    def test_stop_then_start_within_grace_keeps_original_audio(self):
        self.lua.execute('''
            Event('CINEMATIC_START'); Event('CINEMATIC_STOP')
            Event('CINEMATIC_START'); timers[1]()
            assert(soundID==1 and #stopped==0 and WowfCZIntro.IsPlaying())
        ''')

    def test_late_duplicate_start_after_stop_does_not_replay_automatic_intro(self):
        self.lua.execute('''
            Event('CINEMATIC_START'); Event('CINEMATIC_STOP'); timers[1]()
            assert(not WowfCZIntro.IsPlaying())
            Event('CINEMATIC_START')
            assert(soundID==1 and not WowfCZIntro.IsPlaying())
        ''')

    def test_old_stop_callback_does_not_stop_explicit_new_playback(self):
        self.lua.execute('''
            Event('CINEMATIC_START'); Event('CINEMATIC_STOP')
            WowfCZIntro.Play(1); timers[1]()
            assert(soundID==2 and WowfCZIntro.IsPlaying() and #stopped==1)
        ''')

    def test_explicit_cinematic_replay_remains_available(self):
        self.lua.execute('''
            strtrim=function(s) return s end
            OpeningCinematic=function() Event('CINEMATIC_START') end
            Event('CINEMATIC_START'); WowfCZIntro.Stop()
            SlashCmdList.WOWFINTRO('prehrat')
            assert(soundID==2 and WowfCZIntro.IsPlaying())
            Event('CINEMATIC_START'); assert(soundID==2)
        ''')

    def test_completed_intro_cannot_restart_from_a_duplicate_start(self):
        self.lua.execute('''
            clock=0; GetTime=function() return clock end
            Event('CINEMATIC_START'); clock=62
            frames[1].scripts.OnUpdate(frames[1])
            assert(not WowfCZIntro.IsPlaying())
            Event('CINEMATIC_START'); assert(soundID==1)
        ''')

    def test_missing_file_does_not_start_playback(self):
        self.lua.execute('WowfCZ_IntroData[1].file = nil')
        self.assertFalse(self.lua.globals().WowfCZIntro.Play(1))
        self.assertEqual(self.lua.globals().soundID, 0)
        self.assertFalse(self.lua.globals().WowfCZIntro.IsPlaying())

    def test_intro_starting_in_background_enables_sound_before_playback(self):
        self.lua.execute('''
            PlaySoundFile = function()
                assert(background == "1", "Zvuk na pozadí musí být zapnutý před startem nahrávky")
                soundID = soundID + 1
                return true, soundID
            end
            Event("CINEMATIC_START")
            assert(WowfCZIntro.IsPlaying() and soundID == 1)
            assert(WowfCZ_IntroDB.bgRestore)
            WowfCZIntro.Stop()
            assert(background == "0" and not WowfCZ_IntroDB.bgRestore)
        ''')

    def test_failed_playback_restores_background_setting(self):
        self.lua.execute('''
            PlaySoundFile = function()
                assert(background == "1")
                return false
            end
            assert(not WowfCZIntro.Play(1))
            assert(not WowfCZIntro.IsPlaying())
            assert(background == "0" and not WowfCZ_IntroDB.bgRestore)
        ''')

    def test_existing_background_sound_setting_is_preserved(self):
        self.lua.execute('''
            background = "1"
            assert(WowfCZIntro.Play(1))
            WowfCZIntro.Stop()
            assert(background == "1" and not WowfCZ_IntroDB.bgRestore)
        ''')

    def test_volume_lease_precedes_sound_and_is_released_on_stop_or_failure(self):
        self.lua.execute('''
            lease = false
            WowfCZVoice = {
                SetIntroVolume = function(active) lease = active end,
                Channel = function() return 'Dialog' end,
                ContentVolume = function() return volume or 1 end,
            }
            PlaySoundFile = function(_, channel)
                assert(lease and channel == 'Dialog')
                return not fail, not fail and 1 or nil
            end
            assert(WowfCZIntro.Play(1)); assert(lease)
            WowfCZIntro.Stop(); assert(not lease)
            fail = true
            assert(not WowfCZIntro.Play(1)); assert(not lease)
            volume = 0
            assert(WowfCZIntro.Play(1)); assert(lease)
            WowfCZIntro.Stop(); assert(not lease)
        ''')
