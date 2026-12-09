"""Quest voice button actions on the real playback machinery: state, play now, stop one quest."""
import unittest
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, 'Requires lupa')
class QuestVoiceNowTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.VoicePriorityTests(); setup.setUp(); self.lua = setup.lua

    def test_state_reports_playing_queued_and_paused(self):
        self.lua.execute('''
            assert(V.QuestState(1) == nil)
            V.Play('1-accept'); V.Enqueue('2-accept', true); V.Enqueue('3-accept', true)
            assert(V.QuestState(1) == 'playing')
            local state, pos = V.QuestState(3); assert(state == 'queued' and pos == 2)
            V.Pause(); assert(V.QuestState(1) == 'paused')
        ''')

    def test_play_now_interrupts_and_keeps_rest_of_queue(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept', true); V.Enqueue('3-accept', true)
            assert(V.PlayQuestNow(3))
            assert(V.current == '3-accept' and table.concat(V.queue, ',') == '2-accept' and shown > 0)
            Advance(20); assert(plays[#plays] == 'test/2-accept.mp3')
        ''')

    def test_play_now_prefers_queued_part_of_same_quest(self):
        self.lua.execute('''
            V.Play('2-accept'); V.Enqueue('1-complete', true)
            assert(V.PlayQuestNow(1) and V.current == '1-complete' and #V.queue == 0)
        ''')

    def test_play_now_while_paused_plays_instead_of_queueing(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Pause()
            assert(V.PlayQuestNow(2))
            assert(not V.paused and V.current == '2-accept')
        ''')

    def test_stop_cuts_only_this_quest_and_queue_continues(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept', true); V.Enqueue('3-accept', true)
            assert(V.StopQuest(1))
            assert(V.current == '2-accept' and table.concat(V.queue, ',') == '3-accept')
            assert(V.StopQuest(3) and #V.queue == 0 and V.current == '2-accept')
            assert(not V.StopQuest(1))
        ''')

    def test_stop_paused_quest_resumes_with_queue_not_with_it(self):
        self.lua.execute('''
            V.Play('1-accept'); V.Enqueue('2-accept', true); V.Pause()
            assert(V.StopQuest(1) and V.QuestState(1) == nil)
            V.Resume(); assert(V.current == '2-accept')
        ''')


if __name__ == '__main__':
    unittest.main()
