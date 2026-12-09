"""Explicit queue selection and removal use the real playback/timer machinery."""
import unittest
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, 'Requires lupa')
class PlaybackQueueTests(unittest.TestCase):
    def setUp(self):
        setup=fixture.VoicePriorityTests(); setup.setUp(); self.lua=setup.lua

    def test_selection_skips_prefix_and_preserves_visible_suffix_order(self):
        self.lua.execute('''
            V.Play('1-accept')
            V.queue={'2-accept','c26-intro','3-accept','1-summary'}
            assert(V.PlayFromQueue('c26-intro'))
            assert(V.current=='c26-intro' and table.concat(V.queue,',')=='3-accept,1-summary')
            Advance(2.9); assert(V.current=='3-accept')
            Advance(2.9); assert(V.current=='1-summary')
            Advance(1.6); assert(not V.current and #V.queue==0 and not V.queueManualOrder)
        ''')

    def test_selecting_while_paused_does_not_resume_the_old_track(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept',true); V.Enqueue('3-accept',true); V.Pause()
            assert(V.PlayFromQueue('2-accept'))
            assert(not V.paused and not V.pausedInfo and V.current=='2-accept')
            assert(table.concat(V.queue,',')=='3-accept')
        ''')

    def test_remove_does_not_interrupt_playback_or_reanimate_history(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept',true); V.Enqueue('3-accept',true)
            local count=#plays; local started=V.started
            assert(V.RemoveQueued('2-accept'))
            assert(V.current=='1-accept' and V.started==started and #plays==count)
            assert(table.concat(V.queue,',')=='3-accept')
            assert(not V.PlayFromQueue('2-accept') and not V.RemoveQueued('1-accept'))
            assert(V.current=='1-accept' and #plays==count)
        ''')

    def test_removing_last_waiting_narration_cancels_its_timer(self):
        self.lua.execute('''
            V.QueueNarration('c26-intro'); assert(V.queueTimer)
            assert(V.RemoveQueued('c26-intro'))
            Advance(20); assert(#plays==0 and not V.queueTimer and #V.queue==0)
        ''')

    def test_selection_during_npc_speech_cannot_autostart_another_queue_item(self):
        self.lua.execute('''
            V.npcSpeech={handle=99}; V.queue={'2-accept','3-accept'}
            assert(V.PlayFromQueue('3-accept'))
            assert(V.current=='3-accept' and #V.queue==0 and #plays==1)
            assert(plays[1]=='test/3-accept.mp3' and not V.npcSpeech)
        ''')

    def test_selected_chronicle_is_still_one_track_and_later_quest_restores_priority(self):
        self.lua.execute('''
            V.Play('1-accept'); V.QueueChronicle({'c26-intro','1-summary'},'Kapitola')
            local key=V.queue[1]
            assert(V.PlayFromQueue(key) and V.current==key)
            V.Enqueue('2-accept') -- quest vybranou kroniku nepřeruší, ale vrátí frontě běžné pořadí
            assert(V.current==key and V.queue[1]=='2-accept' and not V.queueManualOrder)
        ''')

    def test_interrupted_place_intro_resumes_before_the_next_place_waiting_in_queue(self):
        self.lua.execute('''
            V.QueueNarration('a363-intro'); Advance(10.2); assert(V.current=='a363-intro')
            V.QueueNarration('c26-intro') -- hráč došel do dalšího místa
            V.Play('1-accept', true) -- výslovné Přehrát u questu přeruší vypravěče
            assert(V.current=='1-accept' and table.concat(V.queue,',')=='a363-intro,c26-intro')
        ''')

    def test_interrupted_multipart_chronicle_resumes_from_the_part_that_was_playing(self):
        self.lua.execute('''
            local key='kr:c26-intro|a363-intro|1-summary'
            V.QueueChronicle({'c26-intro','a363-intro','1-summary'},'Legenda')
            Advance(.3); Advance(1.2) -- dohrála 1. část, hraje 2.
            assert(V.current==key and plays[#plays]=='test/a363-intro.mp3')
            V.Play('2-accept', true) -- výslovné Přehrát u questu přeruší vypravěče
            assert(V.current=='2-accept' and V.queue[1]=='kr:a363-intro|1-summary')
            assert(V.Info(V.queue[1]).title=='Legenda')
            Advance(20)
            assert(plays[#plays-1]=='test/a363-intro.mp3' and plays[#plays]=='test/1-summary.mp3')
            -- pozastavení: pokračuje se od rozehrané části
            V.QueueChronicle({'c26-intro','a363-intro','1-summary'},'Legenda')
            Advance(.3); Advance(2.2) -- hraje 3. část
            V.Pause(); assert(V.pausedInfo.clip=='kr:1-summary')
            V.Resume(); assert(V.current=='kr:1-summary' and plays[#plays]=='test/1-summary.mp3')
        ''')
