"""Quest priority, ten seconds of quiet, and NPC speech outside the player."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class VoicePriorityTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            WowfCZ_DB = {}; timers = {}; clock = 100; plays = {}; stops = {}; shown = 0
            function GetTime() return clock end
            function time() return clock end
            function UnitName() return 'NPC' end
            function UnitSex() return 2 end
            function UnitExists() return false end
            function GetCVar() return '1' end
            function SetCVar() end
            function wipe(t) for k in pairs(t) do t[k] = nil end end
            function CreateFrame() return { RegisterEvent = function() end, SetScript = function() end } end
            function PlaySoundFile(path)
                plays[#plays+1] = path; return true, #plays
            end
            function StopSound(handle) stops[#stops+1] = handle end
            DEFAULT_CHAT_FRAME = { AddMessage = function() end }
            C_Timer = { NewTimer = function(delay, fn)
                local t = { due = clock+delay, run = fn, Cancel = function(self) self.cancelled = true end }
                timers[#timers+1] = t; return t
            end }
            C_Timer.After = function(delay, fn) C_Timer.NewTimer(delay, fn) end
            function Advance(seconds)
                local target = clock + seconds
                for guard = 1, 1000 do
                    local nextTimer
                    for _, t in ipairs(timers) do
                        if not t.cancelled and not t.done and t.due <= target
                            and (not nextTimer or t.due < nextTimer.due) then nextTimer = t end
                    end
                    if not nextTimer then clock = target; return end
                    clock = nextTimer.due; nextTimer.done = true; nextTimer.run()
                end
                error('timer loop')
            end
            WowfCZ_VoiceData = {}
            for _, clip in ipairs({'1-accept', '1-complete', '2-accept', '3-accept', 'b5-page1', 'b5-page2', '2-summary', '1-summary',
                'c26-intro', 'a363-intro', 'n123-say1', 'n456-say1', 'n123-greeting', 'g1-1-greet1'}) do
                WowfCZ_VoiceData[clip] = { 1, 'NPC', 'test/' }
            end
        ''')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ/Voice.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('''
            V = WowfCZVoice
            V.ShowPlayer = function() shown = shown+1 end
            V.ClipInfo = function() return { part = 'chapter' } end
        ''')

    def test_npc_voice_rules_keep_dialogue_when_only_greetings_are_disabled(self):
        self.lua.execute('''
            function UnitGUID() return "Creature-0-0-0-0-123-00000001" end
            function strsplit() return "Creature", "0", "0", "0", "0", "123" end
            WowfCZ_NpcVoiceModes = { [123] = "greetings_off" }
            assert(not V.PlayNpcSpeech("g1-1-greet1", "npc", true))
            assert(V.PlayNpcSpeech("n123-greeting", "npc", true))
            assert(#plays == 1)
        ''')

    def test_muted_npc_cannot_start_quest_dialogue_or_world_speech(self):
        self.lua.execute('''
            function UnitGUID() return "Creature-0-0-0-0-123-00000001" end
            function strsplit() return "Creature", "0", "0", "0", "0", "123" end
            WowfCZ_NpcVoiceModes = { [123] = "off" }
            V.OnQuestEvent("QUEST_DETAIL", 1)
            assert(not V.lastClip and #V.queue == 0)
            assert(not V.DialogClip(123, "greeting"))
            assert(not V.PlayNpcSpeech("n123-greeting"))
            assert(not V.Say(123, 1, "NPC"))
            assert(#plays == 0)
            assert(V.Say(456, 1, "Other NPC"))
            WowfCZ_MutedQuestClips = { ["1-accept"] = true }
            assert(not V.ClipForPart(1, "accept"))
            assert(not V.Play("1-accept"))
            assert(not V.RestoreStory("kr:1-accept"))
        ''')

    def test_beaten_corpse_default_can_be_overridden(self):
        self.lua.execute('''
            function UnitName() return "Beaten Corpse" end
            V.OnQuestEvent("QUEST_DETAIL", 1)
            assert(not V.lastClip and #plays == 0)
            assert(not V.Say(123, 1, "Beaten Corpse"))
            WowfCZ_NpcVoiceModes = { [123] = "on" }
            assert(V.Say(123, 1, "Beaten Corpse"))
        ''')

    def test_combat_pause_option_pauses_and_resumes_only_its_own_pause(self):
        # #153: volba Pozastavit dabing v boji
        self.lua.execute('''
            assert(V.Play('1-accept') and V.current == '1-accept')
            V.OnCombat(true); assert(not V.paused, 'option off by default')
            WowfCZ_DB.voiceCombatPause = true
            V.OnCombat(true); assert(V.paused and V.pausedByCombat)
            V.OnCombat(false); assert(not V.paused and V.current == '1-accept', 'resumes after combat')
            V.Pause(); assert(V.paused)
            V.OnCombat(true); V.OnCombat(false)
            assert(V.paused, 'manual pause survives combat')
        ''')

    def test_idle_narration_waits_ten_seconds(self):
        self.lua.execute('''
            assert(V.QueueNarration('1-summary'))
            assert(V.current == nil and #V.queue == 1)
            Advance(9.9); assert(#plays == 0)
            Advance(.1); assert(V.current == '1-summary' and #V.queue == 0)
        ''')

    def test_manual_chronicle_is_one_track_with_no_interpart_gap(self):
        self.lua.execute('''
            local completed={}
            V.ChronicleClipFinished=function(clip) completed[#completed+1]=clip end
            assert(V.QueueChronicle({'1-accept','1-summary'},'Celý úkol'))
            local key=V.current
            assert(key=='kr:1-accept|1-summary' and #V.queue==0)
            assert(#plays==1 and plays[1]=='test/1-accept.mp3')
            assert(V.now.title=='Celý úkol' and V.now.length==2)
            Advance(.99); assert(#plays==1)
            Advance(.01)
            assert(#completed==1 and completed[1]=='1-accept')
            assert(#plays==2 and plays[2]=='test/1-summary.mp3')
            assert(V.current==key and #V.queue==0 and #V.History()==1)
            assert(V.QueueChronicle({'1-accept','1-summary'},'Celý úkol'))
            assert(#plays==2 and #V.queue==0) -- duplicate click does not queue another run
            Advance(1.3); assert(not V.current and #plays==2)
            assert(#completed==2 and completed[2]=='1-summary')
        ''')

    def test_manual_chronicle_queues_as_one_item_without_interrupting(self):
        self.lua.execute('''
            V.Play('1-accept')
            assert(V.QueueChronicle({'c26-intro','a363-intro'},'Kapitola'))
            assert(V.current=='1-accept' and #V.queue==1)
            assert(V.Info(V.queue[1]).title=='Kapitola')
            Advance(1.3); Advance(1.5)
            assert(V.current=='kr:c26-intro|a363-intro' and #plays==2)
            Advance(1); assert(#plays==3 and plays[3]=='test/a363-intro.mp3')
        ''')

    def test_stop_and_skip_cancel_every_remaining_chronicle_part(self):
        self.lua.execute('''
            local read=0
            V.ChronicleClipFinished=function() read=read+1 end
            V.QueueChronicle({'c26-intro','a363-intro','1-summary'},'Kapitola')
            Advance(.3); V.Stop(); Advance(10)
            assert(#plays==1 and not V.current)
            V.QueueChronicle({'c26-intro','a363-intro'},'Kapitola')
            V.Next(); Advance(10)
            assert(#plays==2 and not V.current)
            assert(read==0) -- skipped/unfinished content must remain unread
        ''')

    def test_chronicle_pause_restarts_one_track_and_history_restores_it(self):
        self.lua.execute('''
            V.QueueChronicle({'1-accept','1-summary'},'Celý úkol')
            local key=V.current
            Advance(.3); V.Pause(); Advance(5)
            assert(#plays==1 and V.pausedInfo.clip==key)
            assert(V.Resume()); Advance(1)
            assert(#plays==3 and V.current==key)
            V.Stop()
            WowfCZ_VoiceData[key]=nil; V.storyRuns={}
            local history=V.History()
            assert(#history==1 and history[1].clip==key)
            assert(V.Info(key).title=='Celý úkol' and V.Info(key).length==2)
            assert(V.Replay() and V.current==key)
        ''')

    def test_manual_chronicle_adopts_waiting_automatic_summary(self):
        self.lua.execute('''
            V.QueueNarration('1-summary')
            assert(#V.queue==1 and V.current==nil)
            V.QueueChronicle({'1-summary'},'Závěr úkolu')
            assert(V.current=='kr:1-summary' and #V.queue==0 and #plays==1)
            Advance(11); assert(#plays==1)
        ''')

    def test_manual_same_narration_bypasses_pending_automatic_delay(self):
        self.lua.execute('''
            V.QueueNarration('1-summary')
            assert(V.current==nil and V.queueTimer)
            assert(V.QueueClips({'1-summary'}))
            assert(V.current=='1-summary' and #plays==1 and #V.queue==0)
            Advance(10); assert(#plays==1)
        ''')

    def test_manual_single_clip_starts_without_automatic_delay(self):
        self.lua.execute('''
            assert(V.QueueClip('c26-intro'))
            assert(V.current=='c26-intro' and #plays==1)
        ''')

    def test_idle_manual_playlist_unpauses_empty_player(self):
        self.lua.execute('''
            V.paused=true
            assert(V.QueueClips({'c26-intro','1-summary'}))
            assert(not V.paused and V.current=='c26-intro')
            assert(#V.queue==1 and V.queue[1]=='1-summary')
        ''')

    def test_narration_delay_follows_chronicle_setting(self):
        self.lua.execute('''
            V.narrationDelay = 4
            assert(V.QueueNarration('1-summary'))
            Advance(3.9); assert(#plays == 0)
            Advance(.1); assert(V.current == '1-summary')
        ''')

    def test_manual_clips_join_queue_without_interrupting(self):
        self.lua.execute('''
            assert(V.QueueClips({'c26-intro'}) and V.current == 'c26-intro' and #plays == 1)
            V.Play('1-accept', true) -- výslovné Přehrát (automatický quest by počkal za kronikou)
            assert(V.QueueClips({'a363-intro', '2-summary', 'missing'}))
            assert(V.QueueClips({'a363-intro'}))
            assert(V.current == '1-accept' and #V.queue == 3)
            assert(V.QueuePos('c26-intro') and V.QueuePos('a363-intro') < V.QueuePos('2-summary'))
            assert(not V.QueueClips({'missing'}))
        ''')

    def test_pause_restarts_same_clip_and_preserves_queue(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept'); Advance(.2)
            V.Pause()
            assert(V.paused and not V.current and V.pausedInfo.clip == '1-accept')
            assert(stops[1] == 1 and V.queue[1] == '2-accept')
            Advance(30); assert(#plays == 1 and #V.queue == 1)
            assert(V.Resume() and V.current == '1-accept' and V.Elapsed() == 0)
            assert(not V.paused and not V.pausedInfo and #V.queue == 1)
            Advance(3); assert(V.current == '2-accept' and #V.queue == 0)
        ''')

    def test_automatic_quest_and_manual_queue_stay_paused(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Pause()
            V.OnQuestEvent('QUEST_DETAIL', 2)
            assert(V.QueueQuest(1) and V.QueueQuest(2) and V.QueueQuest(2))
            assert(V.paused and not V.current and #V.queue == 1)
            V.PlayNext(); Advance(30)
            assert(#plays == 1 and V.queue[1] == '2-accept')
            V.Resume(); assert(V.current == '1-accept')
        ''')

    def test_stop_clears_paused_clip_and_next_skips_it(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept'); V.Pause(); V.Next()
            assert(V.current == '2-accept' and not V.paused and not V.pausedInfo)
            V.Pause(); V.Stop(); Advance(30)
            assert(not V.paused and not V.pausedInfo and not V.current and #V.queue == 0)
            assert(not V.Resume() and #plays == 2)
        ''')

    def test_pause_cancels_narration_wait_and_gap_between_clips(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); V.Pause(); Advance(30)
            assert(#plays == 0 and V.paused and not V.queueTimer)
            V.Resume(); assert(V.current == '1-summary')
            V.Stop()
            V.Play('1-accept'); V.Enqueue('2-accept'); Advance(1.3)
            assert(not V.current and #V.queue == 1)
            V.Pause(); Advance(30); assert(#plays == 2)
            V.Resume(); assert(V.current == '2-accept')
        ''')

    def test_manual_quest_queue_preserves_current_and_avoids_duplicates(self):
        self.lua.execute('''
            V.Play('1-summary')
            assert(V.QueueQuest(2) and V.QueueQuest(2) and not V.QueueQuest(99))
            assert(V.current == '1-summary' and #V.queue == 1)
            V.Pause(); V.Resume()
            assert(V.current == '1-summary' and V.queue[1] == '2-accept')
            Advance(3); assert(V.current == '2-accept')
            V.Stop(); assert(V.QueueQuest(1) and V.current == '1-accept')
        ''')

    def test_player_pause_controls_remain_visible_in_mini_mode(self):
        self.lua.execute('''
            function Widget()
                local w = { scripts = {}, shown = true }
                setmetatable(w, {__index = function(_, key)
                    if key:match('^[A-Z]') then return function() end end
                end})
                function w:SetScript(event, fn) self.scripts[event] = fn end
                function w:HookScript() end
                function w:GetScript(event) return self.scripts[event] end
                function w:CreateTexture() return Widget() end
                function w:CreateFontString() return Widget() end
                function w:GetFontString() self.font = self.font or Widget(); return self.font end
                function w:SetText(value) self.textValue = value end
                function w:GetText() return self.textValue end
                function w:GetStringWidth() return 60 end
                function w:GetStringHeight() return 16 end
                function w:GetHeight() return 40 end
                function w:GetFrameLevel() return 1 end
                function w:SetShown(value) self.shown = value end
                function w:Show() self.shown = true end
                function w:Hide() self.shown = false end
                function w:IsShown() return self.shown end
                function w:Enable() self.enabled = true end
                function w:Disable() self.enabled = false end
                function w:IsEnabled() return self.enabled end
                function w:SetSize(width, height) self.width, self.height = width, height end
                function w:SetWidth(width) self.width = width end
                function w:SetAlpha(value) self.alpha = value end
                function w:GetAlpha() return self.alpha or 1 end
                return w
            end
            function CreateFrame(_, name) local w = Widget(); if name then _G[name] = w end; return w end
            ns = { TrySetFont = function() return true end }
            UIParent = Widget(); GameTooltip = Widget()
            SetPortraitTexture = function() end
            WowfCZ_DB.voicePlayerMini = true
        ''')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ/VoicePlayer.lua'
        self.lua.execute(source.read_text(encoding='utf-8'), 'WowfCZ', self.lua.globals().ns)
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept')
            local f = WowfCZ_VoicePlayer
            assert(f.pause.shown and f.stop.shown and f.next.shown and not f.title.shown)
            assert(f.report.shown and f.width == 198 and f.pause.bars[1].shown and not f.pause.icon.shown)
            f.pause.scripts.OnClick(); Advance(30)
            assert(V.paused and f.pause.enabled and f.stop.enabled and f.pause.icon.shown)
            assert(not f.pause.bars[1].shown and f.time.textValue == 'Pauza')
            assert(f.shown and #plays == 1)
            f.expand.scripts.OnClick()
            assert(f.pause.shown and f.title.shown and f.width == 470)
            f.pause.scripts.OnClick()
            assert(V.current == '1-accept' and f.pause.bars[1].shown)
            V.Pause(); assert(V.Replay() and not V.paused)
            f.stop.scripts.OnClick()
            assert(#V.queue == 0 and not V.pausedInfo and not f.stop.enabled)
        ''')

    def test_new_quest_overtakes_and_resets_delay_from_its_end(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); Advance(9)
            V.OnQuestEvent('QUEST_DETAIL', 2)
            assert(V.current == '2-accept' and V.queue[1] == '1-summary')
            Advance(1.3); assert(V.current == nil)
            Advance(9); assert(V.current == nil)
            Advance(1); assert(V.current == '1-summary')
        ''')

    def test_new_narration_after_long_silence_gets_its_own_delay(self):
        self.lua.execute('''
            V.Play('1-accept'); Advance(30)
            V.QueueNarration('a363-intro')
            Advance(9.9); assert(not V.current)
            Advance(.1); assert(V.current == 'a363-intro')
        ''')

    def test_skipping_quest_starts_a_fresh_delay(self):
        self.lua.execute('''
            WowfCZ_VoiceData['1-accept'][1] = 30
            V.Play('1-accept'); V.QueueNarration('1-summary')
            Advance(15); V.Next()
            Advance(9.9); assert(not V.current)
            Advance(.1); assert(V.current == '1-summary')
        ''')

    def test_quest_waits_for_narrator_and_explicit_play_interrupts_without_losing_summary(self):
        self.lua.execute('''
            V.Play('1-summary'); Advance(.2)
            V.Enqueue('2-accept') -- dabing questu vypravěče kroniky nepřeruší
            assert(V.current == '1-summary' and V.queue[1] == '2-accept' and #stops == 0)
            assert(V.Play('3-accept')) -- ani otevřené okno questu (bez výslovného Přehrát)
            assert(V.current == '1-summary' and V.QueuePos('3-accept') and #stops == 0)
            Advance(1.1); Advance(1.5); assert(V.current == '2-accept')
            V.Stop()
            -- výslovné Přehrát přeruší; kronika pak pokračuje dřív než další quest ve frontě
            V.Play('1-summary'); Advance(.2)
            assert(V.Play('2-accept', true)); V.Enqueue('3-accept')
            assert(V.current == '2-accept' and V.QueuePos('1-summary') and V.resumeFirst == '1-summary')
            Advance(1.3); Advance(1.5); assert(V.current == '1-summary' and not V.resumeFirst)
            Advance(1.3); Advance(1.5); assert(V.current == '3-accept')
        ''')

    def test_npc_greetings_dialogue_quest_and_world_says_never_cut_chronicle(self):
        self.lua.execute('''
            V.Play('1-summary'); Advance(.2)
            assert(not V.Say(123, 1, 'NPC') and V.current == '1-summary') -- hláška okolo nepřeruší
            -- krátký pozdrav (i rozloučení) se během vypravěče přeskočí, kronika hraje dál bez pauzy
            assert(not V.Play('g1-1-greet1') and V.current == '1-summary' and not V.npcSpeech and not V.scene)
            -- stejně sám puštěný text rozhovoru NPC (gossip, uvítání v nabídce questů); výslovné
            -- Přehrát v okně rozhovoru vypravěče přeruší (test_addon_chronicle_interrupts)
            V.dialogInfo['n123-greeting'] = { title = 'NPC', text = 'Hello' }
            assert(not V.Play('n123-greeting') and V.current == '1-summary' and not V.npcSpeech and not V.scene)
            assert(#stops == 0 and #plays == 1)
            V.OnQuestEvent('QUEST_DETAIL', 2) -- okno questu: dabing počká za kronikou
            assert(V.current == '1-summary' and V.QueuePos('2-accept') and #stops == 0)
            Advance(1.1); Advance(1.5); assert(V.current == '2-accept')
        ''')

    def test_queue_preserves_summaries_for_same_quest_and_unrelated_chapters(self):
        self.lua.execute('''
            V.Enqueue('1-summary'); V.Enqueue('2-summary'); V.Enqueue('c26-intro')
            V.Enqueue('a363-intro'); V.Enqueue('1-accept'); V.Enqueue('1-complete')
            assert(#V.queue == 6 and V.queue[1] == '1-accept' and V.queue[2] == '1-complete')
            assert(V.QueuePos('1-summary') and V.QueuePos('2-summary'))
            assert(V.QueuePos('c26-intro') and V.QueuePos('a363-intro'))
        ''')

    def test_refused_say_records_reason_for_npclog(self):
        self.lua.execute('''
            V.Play('1-accept')
            assert(not V.Say(123, 1, 'NPC') and V.sayRefusal == 'hraje quest 1-accept')
            V.Stop()
            assert(V.Say(123, 1, 'NPC') and not V.sayRefusal)
            assert(V.Say(456, 1, 'Other NPC') and #V.pendingSays == 1) -- počká za první hláškou
            Advance(2)
            assert(not V.Say(123, 1, 'NPC') and V.sayRefusal:find('méně než 15 s', 1, true))
            -- NPC s hlasy podle modelu: bez jednotky a GUID mluvčího nejde nahrávku vybrat
            WowfCZ_VoiceBodies = { npcs = { [456] = true }, models = {} }
            Advance(20)
            assert(not V.Say(456, 1, 'Other NPC') and V.sayRefusal:find('mluvčího nejde určit', 1, true))
        ''')

    def test_world_says_once_mode_skips_heard_lines_but_not_story_lines(self):
        self.lua.execute('''
            assert(V.SaysMode() == 'always')
            assert(V.Say(123, 1, 'NPC')); Advance(20)
            assert(V.Say(123, 1, 'NPC')); Advance(20) -- Pokaždé: po odstupu zazní znovu
            V.SetSaysMode('once')
            assert(WowfCZ_DB.voiceSays == true and V.SaysMode() == 'once')
            -- slyšená už před přepnutím: mlčí
            assert(not V.Say(123, 1, 'NPC') and V.sayRefusal:find('Jen poprvé', 1, true))
            -- hláška k příběhu zazní i tak
            assert(V.Say(123, 1, 'NPC', nil, nil, nil, nil, 'recent')); Advance(20)
            -- čekající hláška se počítá, až opravdu zazní
            assert(V.Say(456, 1, 'Other NPC'))
            assert(V.SayHeard('456:1'))
            assert(V.ForgetHeardSays() == 2 and not V.SayHeard('123:1'))
            Advance(20); assert(V.Say(123, 1, 'NPC')) -- po zapomenutí zase jednou
            assert(V.Say(456, 1, 'Other NPC') and #V.pendingSays == 1 and not V.SayHeard('456:1'))
            Advance(1.3); assert(V.npcSpeech.info.clip == 'n456-say1' and V.SayHeard('456:1'))
            Advance(20)
            V.SetSaysMode('off')
            assert(WowfCZ_DB.voiceSays == false and not WowfCZ_DB.voiceSaysOnce)
            assert(not V.Say(123, 1, 'NPC', nil, nil, nil, nil, 'quest'))
            WowfCZ_DB.voiceSays = nil; assert(V.SaysMode() == 'always') -- staré nastavení zaškrtávátka
        ''')

    def test_npc_speech_has_no_player_state_history_or_queue(self):
        self.lua.execute('''
            V.Play('g1-1-greet1')
            assert(V.npcSpeech and not V.current and not V.last and #V.History() == 0)
            assert(#V.queue == 0 and shown == 0)
            V.dialogInfo['n123-greeting'] = { title = 'NPC', text = 'Hello' }
            assert(V.Play('n123-greeting')) -- rozhovor předběhne pozdrav
            assert(V.npcSpeech.info.part == 'dialog')
            assert(V.Say(456, 1, 'Other NPC') and #V.pendingSays == 1) -- hláška počká za rozhovorem
            V.OnQuestEvent('QUEST_DETAIL', 1)
            assert(not V.npcSpeech and V.current == '1-accept')
            assert(not V.Say(123, 1, 'NPC') and #V.queue == 0)
            assert(#V.History() == 1 and V.History()[1].clip == '1-accept')
            Advance(1.3); Advance(20); assert(#plays == 3) -- žádné zastaralé hlášky po questu
        ''')

    def test_live_npc_speech_defers_narration_and_cannot_overlap(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); Advance(9)
            assert(V.Say(123, 1, 'NPC'))
            assert(not V.Say(456, 1, 'Other NPC'))
            Advance(1.3); Advance(9.9); assert(not V.current)
            Advance(.1); assert(V.current == '1-summary' and not V.npcSpeech)
        ''')

    def test_quest_started_over_npc_speech_keeps_queued_quest_waiting(self):
        self.lua.execute('''
            assert(V.Say(123, 1, 'NPC') and V.QueueClips({'2-accept'}))
            assert(V.npcSpeech and not V.current and V.queue[1] == '2-accept')
            assert(V.Play('1-accept', true))
            assert(not V.npcSpeech and V.current == '1-accept' and V.queue[1] == '2-accept')
            assert(#plays == 2) -- hláška a 1-accept, žádná druhá nahrávka přes ni
            Advance(1.3); Advance(1.5); assert(V.current == '2-accept' and #V.queue == 0)
        ''')

    def test_npc_speech_plays_during_pause_and_resume_cuts_it(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept'); V.Pause()
            assert(V.Say(123, 1, 'NPC') and V.npcSpeech and V.paused)
            assert(V.Say(456, 1, 'Other NPC') and #V.pendingSays == 1)
            Advance(1.3) -- první dohraje, čekající hláška naváže, fronta stojí
            assert(V.npcSpeech and V.npcSpeech.info.clip == 'n456-say1' and V.paused and not V.current)
            assert(V.Resume() and V.current == '1-accept' and not V.npcSpeech and #V.pendingSays == 0)
            assert(V.queue[1] == '2-accept')
            assert(not V.Say(123, 1, 'NPC')) -- po pauze zase hlavní čtení přednost
        ''')

    def test_pause_keeps_speech_already_playing(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); assert(V.Say(123, 1, 'NPC'))
            V.Pause(); assert(V.paused and V.npcSpeech)
            V.Resume(); assert(not V.npcSpeech and not V.paused)
        ''')

    def test_quest_opened_in_gap_between_queued_quests_goes_last(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept'); Advance(1.3)
            assert(not V.current and V.queue[1] == '2-accept') -- mezera mezi questy
            V.OnQuestEvent('QUEST_DETAIL', 3)
            assert(not V.current and V.queue[1] == '2-accept' and V.queue[2] == '3-accept')
            V.OnQuestEvent('QUEST_DETAIL', 2) -- čekající quest znovu otevřený drží místo
            assert(V.queue[1] == '2-accept' and V.queue[2] == '3-accept')
            Advance(1.5); assert(V.current == '2-accept')
            Advance(1.3); Advance(1.5); assert(V.current == '3-accept' and #V.queue == 0)
        ''')

    def test_next_part_of_playing_quest_waits_in_fifo_order(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept')
            V.OnQuestEvent('QUEST_COMPLETE', 1)
            assert(V.current == '1-accept' and V.queue[1] == '2-accept' and V.queue[2] == '1-complete')
        ''')

    def test_quest_command_queues_instead_of_interrupting(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept')
            assert(V.PlayQuest(3) and V.current == '1-accept')
            assert(V.queue[1] == '2-accept' and V.queue[2] == '3-accept')
            V.Stop(); assert(V.PlayQuest(1, 'complete') and V.current == '1-complete')
        ''')

    def test_book_queues_once_and_turning_forward_preserves_reading(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept')
            assert(V.ReadBook(5, 1) and V.current == '1-accept')
            assert(V.queue[1] == '2-accept' and V.queue[2] == 'b5-page1')
            assert(V.ReadBook(5, 2) and V.queue[2] == 'b5-page1' and #V.queue == 2)
            V.Stop(); assert(V.ReadBook(5, 1) and V.current == 'b5-page1')
            assert(V.ReadBook(5, 2) and V.current == 'b5-page1') -- budoucí strana je součástí téže knihy
        ''')

    def test_closed_book_drops_waiting_pages(self):
        self.lua.execute('''
            V.Play('1-accept'); V.ReadBook(5, 1)
            V.OnBookClosed()
            assert(V.current == '1-accept' and #V.queue == 0)
        ''')

    def test_play_buttons_add_to_queue(self):
        self.lua.execute('''
            V.Play('2-accept'); V.Stop()
            V.Play('1-accept')
            V.lastClip = '3-accept'; V.Toggle() -- tlačítko v okně questu
            assert(V.current == '1-accept' and V.queue[1] == '3-accept')
            V.Toggle(); assert(#V.queue == 1) -- už čeká, nic se nemění
            assert(V.QueueClip('2-accept') and V.queue[2] == '2-accept') -- řádek historie
            V.last = { clip = '1-summary' }
            assert(V.Replay() and V.current == '1-accept' and V.queue[3] == '1-summary')
            V.last = { clip = '1-accept' }; Advance(.5)
            assert(V.Replay() and V.current == '1-accept' and V.Elapsed() == 0) -- Znovu hrající od začátku
            V.lastClip = '1-accept'; V.Toggle(); assert(V.current == '3-accept') -- Zastavit
        ''')

    def test_failed_quest_over_npc_speech_still_resumes_queue(self):
        self.lua.execute('''
            assert(V.Say(123, 1, 'NPC') and V.QueueClips({'2-accept'}))
            local play = PlaySoundFile
            PlaySoundFile = function(path)
                if path:find('1%-accept') then return false end
                return play(path)
            end
            assert(not V.Play('1-accept', true))
            assert(not V.current and V.queue[1] == '2-accept')
            Advance(0); assert(V.current == '2-accept' and #V.queue == 0)
        ''')

    def test_manual_chronicle_does_not_interrupt_quest_and_stop_cancels_delay(self):
        self.lua.execute('''
            V.Play('1-accept'); assert(V.Play('1-summary', true))
            assert(V.current == '1-accept' and V.QueuePos('1-summary'))
            V.Stop(); Advance(30); assert(#plays == 1 and #V.queue == 0)
            V.QueueNarration('2-summary'); V.Stop(); Advance(30)
            assert(#plays == 1 and not V.queueTimer)
        ''')

    def test_chronicle_uses_player_without_card_even_with_old_popup_setting(self):
        self.lua.execute('''
            -- horní upozornění (alert) je samostatná volba; tady jde jen o starou kartičku (popup)
            WowfCZ_KronikaDB = { opts = { popup = true, readSummaries = true, alert = false } }
            WowfCZ_KronikaData = { quests = { [1] = { 'Summary', 'Title', 1411 } } }
            SlashCmdList = {}
        ''')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ_Kronika/Kronika.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('''
            WowfCZKronika.Announce(1) -- toast creation would fail with this minimal frame mock
            assert(V.current == nil and V.queue[1] == '1-summary')
            Advance(10); assert(V.current == '1-summary')
        ''')


if __name__ == '__main__':
    unittest.main()

    def test_turn_in_text_finishes_before_followup_even_without_click_hook(self):
        self.lua.execute('''
            -- odevzdání bez zachyceného kliknutí: okno se zavře a NPC hned nabídne navazující quest
            V.OnQuestEvent('QUEST_COMPLETE', 1); Advance(.2)
            V.OnQuestClosed(); V.OnQuestEvent('QUEST_DETAIL', 2)
            Advance(.5); Advance(.6)
            assert(V.current == '1-complete' and V.queue[1] == '2-accept')
        ''')

    def test_turn_in_confirmed_late_by_server_keeps_reading(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_COMPLETE', 1); Advance(.2)
            V.OnQuestClosed(); Advance(.5)
            V.OnQuestTurnedIn(1) -- QUEST_TURNED_IN po půl vteřině
            Advance(.6)
            assert(V.current == '1-complete')
        ''')

    def test_reward_window_closed_without_turn_in_still_stops(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_COMPLETE', 1); Advance(.2)
            V.OnQuestClosed(); Advance(.5)
            assert(V.current == '1-complete') -- čeká na potvrzení odevzdání
            Advance(.6)
            assert(not V.current)
        ''')

    # Scénka: důležitá hláška (eskorta, rozhovor u questu) přeruší čtení, to pak pokračuje.
    def test_important_say_interrupts_quest_and_whole_conversation_plays_before_resume(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept')
            assert(not V.Say(456, 1, 'Other NPC')) -- běžná hláška čtení dál nepřeruší
            assert(V.Say(123, 1, 'NPC', nil, nil, nil, nil, 'quest'))
            assert(V.scene and not V.current and V.npcSpeech.info.clip == 'n123-say1')
            assert(V.queue[1] == '1-accept' and V.queue[2] == '2-accept') -- přerušený quest první
            -- druhé NPC rozhovoru nemá s questem nic společného, ale do scénky patří
            assert(V.Say(456, 1, 'Other NPC') and #V.pendingSays == 1)
            Advance(1.3); assert(V.npcSpeech.info.clip == 'n456-say1' and not V.current)
            Advance(1.3); assert(V.scene and not V.current and not V.npcSpeech)
            Advance(5.9); assert(not V.current) -- NPC může ještě navázat
            Advance(.2); assert(not V.scene and V.current == '1-accept' and V.queue[1] == '2-accept')
            assert(#plays == 4)
        ''')

    def test_scene_resumes_reading_from_interrupted_segment(self):
        self.lua.execute('''
            WowfCZ_VoiceData['1-accept'] = { 5, 'NPC', 'test/' }
            WowfCZ_VoiceSegments = { ['1-accept'] = { 2, 4 } }
            V.Play('1-accept'); Advance(3)
            assert(V.Say(123, 1, 'NPC', nil, nil, nil, nil, 'recent'))
            assert(V.queue[1] == '1-accept' and V.queuedFrom['1-accept'] == 2)
            Advance(1.3); Advance(6.1)
            assert(V.current == '1-accept' and V.queuedFrom['1-accept'] == nil)
        ''')

    def test_scene_resumes_chronicle_without_new_narrator_delay(self):
        self.lua.execute('''
            V.QueueNarration('1-summary'); Advance(10); assert(V.current == '1-summary')
            assert(V.Say(123, 1, 'NPC', nil, nil, nil, nil, 'quest') and not V.current)
            Advance(1.3); Advance(6.1); assert(V.current == '1-summary')
        ''')

    def test_scene_holds_quest_accepted_just_before_escort_and_player_action_ends_it(self):
        self.lua.execute('''
            assert(V.Say(123, 1, 'NPC', nil, nil, nil, nil, 'quest') and V.scene)
            V.Enqueue('2-accept') -- přijatý quest počká, až NPC domluví
            assert(not V.current and V.queue[1] == '2-accept')
            V.OnQuestEvent('QUEST_DETAIL', 3) -- hráč sám otevřel quest: scénka končí
            assert(not V.scene and V.current == '3-accept' and not V.npcSpeech)
            assert(V.queue[1] == '2-accept')
        ''')

    def test_scene_rules_cooldown_setting_and_pause(self):
        self.lua.execute('''
            V.Play('1-accept')
            assert(V.StartScene('addressed', 123)); V.EndScene()
            assert(V.current == '1-accept' and not V.scene)
            assert(not V.StartScene('addressed', 123)) -- stejné NPC na hráče znovu až po minutě
            assert(V.StartScene('quest', 123)); V.EndScene(true)
            assert(not V.current and V.queue[1] == '1-accept') -- silent: fronta stojí
            WowfCZ_DB.voiceSayInterrupt = false
            assert(not V.StartScene('quest', 456) and not V.scene)
            assert(not V.Say(123, 1, 'NPC', nil, nil, nil, nil, 'quest') or not V.current)
            WowfCZ_DB.voiceSayInterrupt = nil
            V.PlayNext(); V.Pause(); assert(V.paused)
            assert(not V.StartScene('quest', 456)) -- při pauze hlášky hrají i bez scénky
        ''')
