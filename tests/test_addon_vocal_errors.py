"""Player speech follows the native UI's playback decisions, not raw errors."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class AddonVocalErrorsTests(unittest.TestCase):
    def load_addon(self, modern):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute('''
            now = 0; played = 0
            WowfCZ_DB = {}
            WowfCZVoice = { Enabled = function() return true end,
                Channel = function() return 'Dialog' end }
            WowfCZ_VocalData = { kits = { [10] = { [7] = { 'mana' } } },
                mute = { [10] = { 123 } } }
            WowfCZ_VoiceData = { ['v10-mana'] = { 1, '', 'test/' } }
            ns = { loginHooks = {}, Safe = function(_, fn) return fn end,
                Print = function() end }
            function UnitRace() return 'Human', 'Human', 1 end
            function UnitSex() return 2 end
            function GetTime() return now end
            function GetCVar() return '1' end
            function MuteSoundFile() end
            function UnmuteSoundFile() end
            function PlaySoundFile(path, channel)
                played = played + 1; lastPath = path; lastChannel = channel; return true
            end
            function hooksecurefunc(obj, key, fn)
                if type(obj) == 'string' then fn = key; key = obj; obj = _G end
                local original = obj[key]
                obj[key] = function(...) original(...); fn(...) end
            end
            -- A raw error must never be enough to trigger translated speech.
            function CreateFrame() error('Unexpected independent event listener') end
        ''')
        lua.execute('C_Sound = { PlayVocalErrorSound = function() end }' if modern
                    else 'function PlayVocalErrorSoundID() end')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ/VocalErrors.lua'
        lua.execute("assert(loadstring(...))('WowfCZ', ns)", source.read_text(encoding='utf-8'))
        lua.execute('WowfCZVoice.ApplyErrorMute()')
        return lua

    def test_quieter_files_silence_and_old_pack(self):
        lua = self.load_addon(False)
        lua.execute('''
            V = WowfCZVoice
            assert(not V.ErrorVolumeReady())
            WowfCZ_DB.voiceErrorVolume = 40
            assert(not V.PlayError(7, true)); assert(played == 0)
            WowfCZ_VocalVolumes = { ['v10-mana'] = true }
            assert(V.ErrorVolumeReady())
            assert(V.PlayError(7, true)); assert(lastPath == 'test/v10-mana-vol40.mp3')
            assert(lastChannel == 'Master')
            WowfCZ_DB.voiceErrorVolume = 0
            assert(not V.PlayError(7, true)); assert(played == 1)
            WowfCZ_DB.voiceErrorVolume = 100
            assert(V.PlayError(7, true)); assert(lastPath == 'test/v10-mana.mp3')
        ''')

    def test_only_native_playback_triggers_speech_on_both_clients(self):
        for modern in (False, True):
            with self.subTest(modern=modern):
                lua = self.load_addon(modern)
                lua.execute('native = C_Sound and C_Sound.PlayVocalErrorSound or PlayVocalErrorSoundID')
                lua.execute('''
                    native(7); assert(played == 1)
                    -- Native UI suppresses repetitions: no native playback call.
                    now = 10; assert(played == 1)
                    native(7); assert(played == 1) -- same error stays suppressed, even after ten seconds
                    native(7); assert(played == 1)
                    now = 20; WowfCZ_DB.voiceErrors = false
                    native(7); assert(played == 1)
                    WowfCZ_DB.voiceErrors = true
                    native(nil); native('7'); assert(played == 1)
                    assert(WowfCZVoice.PlayError(7, true)); assert(played == 2)
                ''')

    def test_other_spoken_error_allows_previous_error_again(self):
        for modern in (False, True):
            with self.subTest(modern=modern):
                lua = self.load_addon(modern)
                lua.execute('''
                    V = WowfCZVoice
                    WowfCZ_VocalData.kits[10][8] = {'range'}
                    WowfCZ_VoiceData['v10-range'] = {1, '', 'test/'}
                    native = C_Sound and C_Sound.PlayVocalErrorSound or PlayVocalErrorSoundID
                    native(7); assert(played == 1)
                    now = 600; native(7); assert(played == 1)
                    native(8); assert(played == 2)
                    now = 602; native(7); assert(played == 3)
                    now = 604; native(7); assert(played == 3)
                ''')

    def test_skipped_failed_and_preview_errors_do_not_reset_suppression(self):
        lua = self.load_addon(False)
        lua.execute('''
            V = WowfCZVoice
            WowfCZ_VocalData.kits[10][8] = {'range'}
            WowfCZ_VoiceData['v10-range'] = {1, '', 'test/'}
            assert(V.PlayError(7))
            assert(not V.PlayError(8)) -- still playing mana
            now = 2; assert(not V.PlayError(7))
            assert(not V.PlayError(999)) -- no recording
            assert(V.PlayError(8, true)) -- preview is independent
            now = 4; assert(not V.PlayError(7))
            local play = PlaySoundFile
            PlaySoundFile = function() return false end
            assert(not V.PlayError(8))
            PlaySoundFile = play
            assert(not V.PlayError(7))
            assert(V.PlayError(8))
            now = 6; assert(V.PlayError(7))
        ''')


if __name__ == '__main__':
    unittest.main()
