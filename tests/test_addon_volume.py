"""Content volume changes restore the shared channel and preserve queue timing."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class AddonVolumeTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            WowfCZ_DB = {}; timers = {}; samples = {}; frames = {}
            cvars = { Sound_DialogVolume = '0.8', Sound_MasterVolume = '1',
                Sound_SFXVolume = '0.5' }
            function GetCVar(key) return cvars[key] or '1' end
            function SetCVar(key, value)
                if normalizeDialog and key=='Sound_DialogVolume' then value=string.format('%.2f',tonumber(value)) end
                cvars[key] = tostring(value)
            end
            function GetTime() return 10 end
            function time() return 10 end
            function wipe(t) for k in pairs(t) do t[k] = nil end end
            function UnitExists() return false end
            function PlaySoundFile(path, channel)
                samples[#samples+1] = { path, channel, tonumber(cvars.Sound_DialogVolume) }
                return not fail and (allowSilentPlayback or tonumber(cvars.Sound_DialogVolume) > 0), #samples
            end
            function StopSound() end
            function CreateFrame()
                local f = { events = {}, RegisterEvent = function(self, e) self.events[e] = true end,
                    SetScript = function(self, _, fn) self.event = fn end }
                frames[#frames+1] = f; return f
            end
            -- rámec přihlášení/odhlášení a změn hlasitosti ve Voice.lua (podle událostí, ne podle pořadí:
            -- za ním jsou další rámce, např. pozastavení dabingu v boji)
            function loginFrame()
                for _, f in ipairs(frames) do if f.events.PLAYER_LOGIN then return f end end
            end
            DEFAULT_CHAT_FRAME = { AddMessage = function() end }
            C_Timer = { NewTimer = function(_, fn)
                local t = { Cancel = function() end, run = fn }
                timers[#timers+1] = t; return t
            end }
            WowfCZ_VoiceData = {
                ['1-accept'] = { 5, 'NPC' }, ['2-summary'] = { 5, 'Vypravěč' },
                ['n123-say1'] = { 2, 'NPC' }, ['b42-page1'] = { 5, '' },
                ['g1-1-greet1'] = { 2, '' }, ['c12-intro'] = { 5, '' },
                ['z1411-intro'] = { 5, '' },
            }
            function near(a, b) assert(math.abs(tonumber(a)-b) < 0.0001, tostring(a)..' ~= '..b) end
        ''')
        path = Path(__file__).resolve().parents[1] / 'WowfCZ/Voice.lua'
        self.lua.execute(path.read_text(encoding='utf-8'))
        self.lua.execute('''
            V = WowfCZVoice
            V.ClipInfo = function(clip)
                return { part = clip:sub(1,1) == 'c' and 'chapter' or 'zone' }
            end
        ''')

    def test_categories_apply_before_sound_and_restore_between_clips(self):
        self.lua.execute('''
            V.SetContentVolume('quests', 0.5)
            V.SetContentVolume('chronicle', 0.25)
            V.SetContentVolume('books', 0.75)
            V.SetContentVolume('greetings', 0.4)
            V.SetContentVolume('zones', 0.3)
            for _, item in ipairs({ {'1-accept', .4}, {'n123-say1', .48},
                {'2-summary', .2}, {'c12-intro', .2}, {'b42-page1', .6},
                {'g1-1-greet1', .32}, {'z1411-intro', .24} }) do
                V.Stop() -- každý druh má vlastní relaci; krátké NPC nesmí přerušit quest
                assert(V.Play(item[1], true, false))
                near(samples[#samples][3], item[2])
                near(V.ChannelVolume('Sound_DialogVolume'), .8)
                near(cvars.Sound_MasterVolume, 1); near(cvars.Sound_SFXVolume, .5)
            end
            V.Stop(); near(cvars.Sound_DialogVolume, .8)
            assert(WowfCZ_DB.voiceSayDuck == nil)
        ''')

    def test_live_controls_and_external_changes_do_not_compound(self):
        self.lua.execute('''
            V.Play('n123-say1'); near(cvars.Sound_DialogVolume, .48)
            V.SetContentVolume('world', .25); near(cvars.Sound_DialogVolume, .2)
            V.ApplySayVolume(); near(cvars.Sound_DialogVolume, .2)
            V.SetChannelVolume('Sound_DialogVolume', .6)
            near(cvars.Sound_DialogVolume, .15)
            V.Stop(); near(cvars.Sound_DialogVolume, .6)
            V.Play('n123-say1'); cvars.Sound_DialogVolume = '0.4'
            V.Stop(); near(cvars.Sound_DialogVolume, .4)
        ''')

    def test_zero_volume_keeps_timer_and_unmuting_restarts_sound(self):
        self.lua.execute('''
            V.SetContentVolume('quests', 0)
            assert(V.Play('1-accept')); assert(V.current == '1-accept')
            near(samples[1][3], 0)
            V.SetContentVolume('quests', .5)
            assert(#samples == 2); near(samples[2][3], .4)
            V.timer.run(); near(cvars.Sound_DialogVolume, .8)
            V.SetContentVolume('quests', 0)
            assert(V.Play('1-accept')); V.timer.run()
            assert(V.current == nil); near(cvars.Sound_DialogVolume, .8)
        ''')

    def test_failed_playback_intro_priority_and_reload_recovery(self):
        self.lua.execute('''
            V.SetContentVolume('quests', .5)
            fail = true; assert(not V.Play('1-accept'))
            near(cvars.Sound_DialogVolume, .8)
            fail = false; V.Play('1-accept')
            V.SetContentVolume('intro', .25); V.SetIntroVolume(true)
            near(cvars.Sound_DialogVolume, .2)
            V.SetIntroVolume(false); near(cvars.Sound_DialogVolume, .4)
            loginFrame().event(); near(cvars.Sound_DialogVolume, .8)
            WowfCZ_DB.voiceSayDuck = { cvar = 'Sound_DialogVolume', value = '0.8', set = '0.24' }
            cvars.Sound_DialogVolume = '0.24'
            loginFrame().event(); near(cvars.Sound_DialogVolume, .8)
        ''')

    def test_distance_ducks_npc_speech_gradually_but_not_quests(self):
        self.lua.execute('''
            dist = 3; guids = { target = 'Creature-0-1-2-3-123-0001' }
            function UnitGUID(unit) return guids[unit] end
            function strsplit(sep, s)
                local out = {}
                for part in (s .. sep):gmatch('(.-)' .. sep) do out[#out+1] = part end
                return unpack(out)
            end
            function CheckInteractDistance(_, index) return dist <= (index == 3 and 10 or 28) end
            itemRange = { [8149] = 5, [1251] = 15, [21519] = 20, [1180] = 30, [18904] = 35 }
            function IsItemInRange(item)
                if noItems then return nil end
                return dist <= itemRange[item] and 1 or 0 -- starší API: 0 je v Lue pravda
            end
            ticks = {}
            C_Timer.NewTicker = function(_, fn)
                local t = { Cancel = function(self) self.cancelled = true end, run = fn }
                ticks[#ticks+1] = t; return t
            end
            function curve(yd) return .1 ^ ((yd - 5) / 35) end
            V.SetContentVolume('greetings', .5)
            -- do 5 yd: plný poměr obsahu
            assert(V.PlayNpcSpeech('g1-1-greet1', 'target')); near(samples[#samples][3], .4)
            V.StopNpcSpeech('stopped')
            -- daleko: rovnou na dálku (před prvním vzorkem), pak po krocích zpět při přiblížení
            dist = 50
            assert(V.PlayNpcSpeech('g1-1-greet1', 'target')); near(samples[#samples][3], .8 * .5 * .1)
            dist = 3; ticks[#ticks].run(); near(cvars.Sound_DialogVolume, .8 * .5 * .25)
            ticks[#ticks].run(); near(cvars.Sound_DialogVolume, .8 * .5 * .4)
            -- neznámá vzdálenost ponechá poslední odhad
            guids.target = nil; ticks[#ticks].run(); near(cvars.Sound_DialogVolume, .8 * .5 * .4)
            V.StopNpcSpeech('stopped'); assert(ticks[#ticks].cancelled)
            near(cvars.Sound_DialogVolume, .8)
            -- hláška ve světě podle GUID mluvčího: plynulá křivka podle pásma dosahu
            dist = 18; guids.mouseover = 'Creature-0-1-2-3-123-0002'
            assert(V.PlayNpcSpeech('n123-say1', nil, nil, guids.mouseover))
            near(samples[#samples][3], .8 * .6 * curve(20))
            V.StopNpcSpeech('stopped')
            -- nenačtené předměty: zbude dosah interakce
            noItems = true
            assert(V.PlayNpcSpeech('n123-say1', nil, nil, guids.mouseover))
            near(samples[#samples][3], .8 * .6 * curve(28))
            V.StopNpcSpeech('stopped'); noItems = nil
            -- vypnutá volba nic neztiší
            WowfCZ_DB.voiceDistance = false
            assert(V.PlayNpcSpeech('n123-say1', nil, nil, guids.mouseover))
            near(samples[#samples][3], .8 * .6)
            V.StopNpcSpeech('stopped'); WowfCZ_DB.voiceDistance = nil
            -- quest se podle vzdálenosti neztišuje
            guids.npc = guids.mouseover; local n = #ticks
            assert(V.Play('1-accept', true, true)); near(samples[#samples][3], .8)
            assert(#ticks == n)
        ''')

    def test_legacy_world_volume_is_preserved(self):
        self.lua.execute('''
            WowfCZ_DB.voiceSayVolume = .35
            near(V.ContentVolume('world'), .35)
            V.Play('n123-say1'); near(cvars.Sound_DialogVolume, .28)
        ''')

    def test_external_change_during_distance_fade_is_not_multiplied_again(self):
        self.lua.execute('''
            V.SetContentVolume('greetings',.5)
            V.Play('g1-1-greet1'); near(cvars.Sound_DialogVolume,.4)
            local speech=V.npcSpeech
            speech.info.distance=.1; V.ApplySayVolume(); near(cvars.Sound_DialogVolume,.04)
            cvars.Sound_DialogVolume='0.3' -- game options or another volume controller
            for i=1,100 do
                speech.info.distance=.1+i/1000
                V.ApplySayVolume()
                near(cvars.Sound_DialogVolume,.3)
            end
            assert(not WowfCZ_DB.voiceSayDuck)
            speech.timer.run(); near(cvars.Sound_DialogVolume,.3)
            assert(not V.volumeOverride and not V.npcSpeech)
            V.Play('g1-1-greet1'); near(cvars.Sound_DialogVolume,.15)
            V.StopNpcSpeech(); near(cvars.Sound_DialogVolume,.3)
        ''')

    def test_distance_repeatedly_changes_around_same_base_and_restores_after_greeting(self):
        self.lua.execute('''
            V.SetContentVolume('greetings',.5)
            V.Play('g1-1-greet1')
            local speech=V.npcSpeech
            for i=1,100 do
                speech.info.distance=i%2==0 and .1 or 1
                V.ApplySayVolume()
                near(cvars.Sound_DialogVolume,.8*.5*speech.info.distance)
                near(V.ChannelVolume('Sound_DialogVolume'),.8)
            end
            speech.timer.run()
            near(cvars.Sound_DialogVolume,.8)
            assert(not WowfCZ_DB.voiceSayDuck)
        ''')

    def test_client_rounding_to_zero_is_not_adopted_as_players_base_volume(self):
        self.lua.execute('''
            -- A client can normalize our fractional CVar write. Read back the
            -- applied value rather than mistaking it for a later user edit.
            normalizeDialog=true; allowSilentPlayback=true
            V.SetContentVolume('quests',.001)
            V.Play('1-accept'); near(cvars.Sound_DialogVolume,0)
            near(WowfCZ_DB.voiceSayDuck.value,.8)
            V.ApplySayVolume(); near(WowfCZ_DB.voiceSayDuck.value,.8)
            V.Stop(); near(cvars.Sound_DialogVolume,.8)
            assert(not WowfCZ_DB.voiceSayDuck)
        ''')

    def test_logout_cannot_start_a_queued_muted_quest_while_stopping_npc_speech(self):
        self.lua.execute('''
            V.Play('n123-say1')
            V.SetContentVolume('quests',0)
            V.Enqueue('1-accept',true)
            local count=#samples
            loginFrame().event(nil,'PLAYER_LOGOUT')
            assert(#samples==count and not V.current and not V.npcSpeech)
            near(cvars.Sound_DialogVolume,.8)
            assert(not WowfCZ_DB.voiceSayDuck)
        ''')

    def test_zero_volume_restores_after_login_and_real_user_mute_is_respected(self):
        self.lua.execute('''
            WowfCZ_DB.voiceSayDuck={cvar='Sound_DialogVolume',value='0.8',set='0.0000'}
            cvars.Sound_DialogVolume='0'
            loginFrame().event(nil,'PLAYER_LOGIN')
            near(cvars.Sound_DialogVolume,.8); assert(not WowfCZ_DB.voiceSayDuck)
            V.SetContentVolume('quests',.5); V.Play('1-accept')
            cvars.Sound_DialogVolume='0' -- deliberate change in the game's sound options
            V.Stop(); near(cvars.Sound_DialogVolume,0)
        ''')

    def _stale_echo_env(self):
        self.lua.execute('''
            after = {}
            C_Timer.After = function(_, fn) after[#after+1] = fn end
            function cvarUpdate(value)
                cvars.Sound_DialogVolume = value
                loginFrame().event(nil, 'CVAR_UPDATE', 'Sound_DialogVolume')
                local pending = after; after = {}
                for _, fn in ipairs(pending) do fn() end
            end
            V.SetContentVolume('greetings', .5)
        ''')

    def test_stale_ducked_value_written_back_after_greeting_is_restored(self):
        self._stale_echo_env()
        self.lua.execute('''
            -- okno nastavení otevřené při ztlumení na dálku si zapamatuje 4 %
            V.Play('g1-1-greet1'); local speech = V.npcSpeech
            speech.info.distance = .1; V.ApplySayVolume(); near(cvars.Sound_DialogVolume, .04)
            speech.timer.run(); near(cvars.Sound_DialogVolume, .8)
            -- ...a po zavření ji zapíše zpět: addon vrátí hráčovu hlasitost
            cvarUpdate('0.0400'); near(cvars.Sound_DialogVolume, .8)
            -- další hláška nezačne od staré ztlumené hodnoty
            cvars.Sound_DialogVolume = '0.0400'
            V.Play('g1-1-greet1'); near(cvars.Sound_DialogVolume, .4)
            near(V.ChannelVolume('Sound_DialogVolume'), .8)
            V.StopNpcSpeech(); near(cvars.Sound_DialogVolume, .8)
            -- vlastní volby hráče platí: jiná hodnota i úplné ztlumení
            cvarUpdate('0.5'); near(cvars.Sound_DialogVolume, .5)
            cvarUpdate('0'); near(cvars.Sound_DialogVolume, 0)
            -- hodnota nad hráčovou hlasitostí není ozvěna
            cvarUpdate('0.4'); near(cvars.Sound_DialogVolume, .4)
        ''')

    def test_stale_value_during_greeting_keeps_ducking_and_restores_base(self):
        self._stale_echo_env()
        self.lua.execute('''
            V.Play('g1-1-greet1'); local speech = V.npcSpeech
            speech.info.distance = .1; V.ApplySayVolume(); near(cvars.Sound_DialogVolume, .04)
            speech.info.distance = 1; V.ApplySayVolume(); near(cvars.Sound_DialogVolume, .4)
            cvarUpdate('0.0400') -- zpožděný zápis starší hodnoty: ztlumení běží dál
            near(cvars.Sound_DialogVolume, .4); assert(WowfCZ_DB.voiceSayDuck)
            speech.timer.run(); near(cvars.Sound_DialogVolume, .8)
        ''')

    def test_player_raise_during_greeting_survives_stale_revert(self):
        self._stale_echo_env()
        self.lua.execute('''
            V.Play('g1-1-greet1'); local speech = V.npcSpeech
            speech.info.distance = .1; V.ApplySayVolume(); near(cvars.Sound_DialogVolume, .04)
            cvarUpdate('1') -- hráč v nastavení posune Dialogy na 100 %
            near(cvars.Sound_DialogVolume, 1); assert(not WowfCZ_DB.voiceSayDuck)
            cvarUpdate('0.0400') -- zavření okna vrátí hodnotu z doby otevření
            near(cvars.Sound_DialogVolume, 1)
            speech.timer.run(); near(cvars.Sound_DialogVolume, 1)
            -- posuvník přehrávače na stejnou hodnotu jako dřívější ztlumení je hráčova volba
            V.SetChannelVolume('Sound_DialogVolume', .04); V.ApplySayVolume()
            near(cvars.Sound_DialogVolume, .04)
        ''')

    def test_reset_unmutes_current_clip_without_changing_base(self):
        self.lua.execute('''
            V.SetContentVolume('quests', 0); V.Play('1-accept')
            V.ResetContentVolumes()
            assert(#samples == 2); near(samples[2][3], .8)
            near(V.ContentVolume('world'), .6)
            near(V.ChannelVolume('Sound_DialogVolume'), .8)
        ''')


if __name__ == '__main__':
    unittest.main()
