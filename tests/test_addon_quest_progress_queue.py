"""Continuing a quest preserves progress audio and the order of distinct parts."""
import unittest
from pathlib import Path
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, 'Requires lupa')
class QuestProgressQueueTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.VoicePriorityTests()
        setup.setUp()
        self.lua = setup.lua
        self.lua.execute('''
            hooks={}; progressClicks={}
            function CompleteQuest() end
            function hooksecurefunc(name,fn) hooks[name]=fn end
            QuestFrameCompleteButton={HookScript=function(_,event,fn) progressClicks[event]=fn end}
            WowfCZ_VoiceData['1-progress']={1,'NPC','test/'}
        ''')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ/Voice.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('''
            V=WowfCZVoice
            V.ShowPlayer=function() shown=shown+1 end
            V.ClipInfo=function() return {part='chapter'} end
        ''')

    def test_continue_click_keeps_progress_when_server_takes_longer_than_close_grace(self):
        self.lua.execute('''
            WowfCZ_VoiceData['1-progress'][1]=10
            V.OnQuestEvent('QUEST_PROGRESS',1)
            progressClicks.PreClick()
            V.OnQuestClosed(); Advance(1.5)
            assert(V.current=='1-progress' and #stops==0)
            V.OnQuestEvent('QUEST_COMPLETE',1)
            assert(V.queue[1]=='1-complete' and V.current=='1-progress')
        ''')

    def test_auto_accept_before_detail_does_not_lose_acceptance_marker(self):
        self.lua.execute('''
            WowfCZ_VoiceData['1-summary'][1]=30
            WowfCZ_VoiceData['1-accept'][1]=5
            V.QueueNarration('1-summary'); Advance(10)
            V.OnQuestAccepted(1)
            V.OnQuestEvent('QUEST_DETAIL',1); V.OnQuestClosed()
            Advance(.4) -- přijatý quest po zavření okna zůstane ve frontě za vypravěčem
            assert(V.current=='1-summary' and #plays==1 and V.queue[1]=='1-accept')
            Advance(31.5)
            assert(V.current=='1-accept' and #plays==2)
        ''')

    def test_late_auto_accept_recovers_recording_cancelled_by_close(self):
        self.lua.execute('''
            WowfCZ_VoiceData['1-summary'][1]=30
            WowfCZ_VoiceData['1-accept'][1]=5
            V.QueueNarration('1-summary'); Advance(10)
            V.OnQuestEvent('QUEST_DETAIL',1); V.OnQuestClosed()
            Advance(.4); assert(V.current=='1-summary' and not V.QueuePos('1-accept'))
            V.OnQuestAccepted(1); Advance(0)
            assert(V.current=='1-summary' and V.queue[1]=='1-accept')
        ''')

    def test_auto_accept_without_detail_starts_voice_once(self):
        self.lua.execute('''
            V.OnQuestAccepted(1); Advance(0)
            assert(V.current=='1-accept' and #plays==1)
            V.OnQuestEvent('QUEST_DETAIL',1); V.OnQuestAccepted(1)
            V.OnQuestClosed(); Advance(.4)
            assert(V.current=='1-accept' and #plays==1 and #V.queue==0)
        ''')

    def test_auto_accept_respects_autoplay_and_pause(self):
        self.lua.execute('''
            WowfCZ_DB.voiceAutoPlay=false
            V.OnQuestAccepted(1); Advance(0); assert(#plays==0 and #V.queue==0)
            WowfCZ_DB.voiceAutoPlay=true; V.paused=true
            V.OnQuestAccepted(2); Advance(0)
            assert(#plays==0 and V.paused and V.queue[1]=='2-accept')
        ''')

    def test_completequest_hook_covers_keyboard_and_external_buttons(self):
        self.lua.execute('''
            WowfCZ_VoiceData['1-progress'][1]=10
            V.OnQuestEvent('QUEST_PROGRESS',1)
            V.OnQuestClosed(); hooks.CompleteQuest(); Advance(1.5)
            assert(V.current=='1-progress' and #stops==0)
            V.OnQuestEvent('QUEST_COMPLETE',1)
            assert(V.queue[1]=='1-complete')
        ''')

    def test_accepted_event_identifies_old_quest_after_followup_has_opened(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_DETAIL',1); V.OnQuestClosed()
            V.OnQuestEvent('QUEST_DETAIL',2)
            V.OnQuestAccepted(17,1) -- legacy questLogIndex, questID
            Advance(.4)
            assert(V.current=='1-accept' and V.queue[1]=='2-accept' and #stops==0)
            V.OnQuestClosed(); V.OnQuestEvent('QUEST_DETAIL',3)
            V.OnQuestAccepted(2) -- modern questID, now with third quest open
            Advance(.4)
            assert(V.queue[1]=='2-accept' and V.queue[2]=='3-accept' and #stops==0)
        ''')

    def test_continue_queues_completion_without_interrupting_or_replaying_progress(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_PROGRESS',1); Advance(.2)
            V.OnQuestEvent('QUEST_COMPLETE',1)
            assert(V.current=='1-progress' and V.queue[1]=='1-complete')
            assert(#plays==1 and #stops==0)
            Advance(1.1)
            assert(not V.current and V.queue[1]=='1-complete')
            Advance(1.5)
            assert(V.current=='1-complete' and #V.queue==0 and #plays==2)
        ''')

    def test_waiting_progress_is_not_replaced_by_completion(self):
        self.lua.execute('''
            V.Play('2-accept')
            V.OnQuestEvent('QUEST_PROGRESS',1)
            V.OnQuestEvent('QUEST_COMPLETE',1)
            assert(V.current=='2-accept' and #V.queue==2)
            assert(V.queue[1]=='1-progress' and V.queue[2]=='1-complete')
            Advance(1.3); Advance(1.5)
            assert(V.current=='1-progress' and V.queue[1]=='1-complete')
            Advance(1.3); Advance(1.5)
            assert(V.current=='1-complete' and #V.queue==0)
        ''')

    def test_duplicate_events_and_enqueue_do_not_move_existing_parts(self):
        self.lua.execute('''
            V.Play('2-accept')
            V.OnQuestEvent('QUEST_PROGRESS',1)
            V.OnQuestEvent('QUEST_COMPLETE',1)
            V.OnQuestEvent('QUEST_COMPLETE',1)
            V.Enqueue('1-progress')
            assert(#V.queue==2 and V.queue[1]=='1-progress' and V.queue[2]=='1-complete')
            assert(#plays==1 and #stops==0)
        ''')

    def test_progress_close_before_reward_event_cannot_cut_off_continued_recording(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_PROGRESS',1); Advance(.1)
            V.OnQuestClosed()
            V.OnQuestEvent('QUEST_COMPLETE',1)
            Advance(.31)
            assert(V.current=='1-progress' and V.queue[1]=='1-complete' and #stops==0)
        ''')

    def test_fast_turn_in_and_followup_preserve_all_three_recordings(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_PROGRESS',1)
            V.OnQuestClosed(); V.OnQuestEvent('QUEST_COMPLETE',1)
            V.OnQuestClosed(); V.OnQuestTurnedIn(1)
            V.OnQuestEvent('QUEST_DETAIL',3)
            Advance(.4)
            assert(V.current=='1-progress' and #V.queue==2 and #stops==0)
            assert(V.queue[1]=='1-complete' and V.queue[2]=='3-accept')
            Advance(.9); Advance(1.5)
            assert(V.current=='1-complete' and V.queue[1]=='3-accept')
            Advance(1.3); Advance(1.5)
            assert(V.current=='3-accept' and #V.queue==0)
        ''')

    def test_abandoned_progress_still_obeys_stop_on_close(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_PROGRESS',1); Advance(.1)
            V.OnQuestClosed(); Advance(.31)
            assert(not V.current and #stops==1)
        ''')

    # #62: volba „Zastavit i po přijetí nebo odevzdání“ (voiceStopAccepted)
    def test_accepted_quest_keeps_talking_by_default(self):
        self.lua.execute('''
            WowfCZ_VoiceData['1-accept'][1]=10
            V.OnQuestEvent('QUEST_DETAIL',1); assert(V.current=='1-accept')
            V.OnQuestAccepted(1); V.OnQuestClosed(); Advance(.4)
            assert(V.current=='1-accept' and #stops==0)
        ''')

    def test_stop_accepted_silences_accepted_quest_and_keeps_rest_of_queue(self):
        self.lua.execute('''
            WowfCZ_DB.voiceStopAccepted=true
            WowfCZ_VoiceData['1-accept'][1]=10
            V.OnQuestEvent('QUEST_DETAIL',1); assert(V.current=='1-accept')
            V.Enqueue('2-accept')
            V.OnQuestAccepted(1); V.OnQuestClosed(); Advance(.4)
            assert(V.current=='2-accept' and #stops==1 and #V.queue==0)
        ''')

    def test_stop_accepted_late_accept_does_not_restart_recording(self):
        self.lua.execute('''
            WowfCZ_DB.voiceStopAccepted=true
            V.OnQuestEvent('QUEST_DETAIL',1); V.OnQuestClosed()
            Advance(.4); assert(not V.current)
            V.OnQuestAccepted(1); Advance(0); Advance(1)
            assert(not V.current and #V.queue==0)
        ''')

    def test_stop_accepted_turn_in_silences_progress_and_completion(self):
        self.lua.execute('''
            WowfCZ_DB.voiceStopAccepted=true
            WowfCZ_VoiceData['1-progress'][1]=10
            V.OnQuestEvent('QUEST_PROGRESS',1)
            progressClicks.PreClick()
            V.OnQuestClosed(); V.OnQuestEvent('QUEST_COMPLETE',1); Advance(1.5)
            assert(V.current=='1-progress' and V.queue[1]=='1-complete' and #stops==0)
            V.OnQuestClosed(); V.OnQuestTurnedIn(1); Advance(1.1)
            assert(not V.current and #V.queue==0)
        ''')

    def test_stop_accepted_needs_stop_on_close(self):
        self.lua.execute('''
            WowfCZ_DB.voiceStopAccepted=true; WowfCZ_DB.voiceStopOnClose=false
            WowfCZ_VoiceData['1-accept'][1]=10
            V.OnQuestEvent('QUEST_DETAIL',1)
            V.OnQuestAccepted(1); V.OnQuestClosed(); Advance(.4)
            assert(V.current=='1-accept' and #stops==0)
        ''')

    def test_manual_next_still_skips_to_completion(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_PROGRESS',1)
            V.OnQuestEvent('QUEST_COMPLETE',1)
            V.Next()
            assert(V.current=='1-complete' and #V.queue==0 and #plays==2)
        ''')

    def test_paused_queue_preserves_both_parts_and_stays_paused(self):
        self.lua.execute('''
            V.paused=true
            V.OnQuestEvent('QUEST_PROGRESS',1)
            V.OnQuestEvent('QUEST_COMPLETE',1)
            assert(V.paused and not V.current and #plays==0)
            assert(#V.queue==2 and V.queue[1]=='1-progress' and V.queue[2]=='1-complete')
        ''')
