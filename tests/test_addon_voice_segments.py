"""Nahrávka po úsecích (WowfCZ_VoiceSegments): plynulé navazování, pauza a pokračování od rozehraného úseku."""
import unittest
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, 'Requires lupa')
class VoiceSegmentTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.VoicePriorityTests(); setup.setUp(); self.lua = setup.lua
        self.lua.execute('''
            WowfCZ_VoiceData['9-accept'] = { 10, 'NPC', 'test/' }
            WowfCZ_VoiceData['9-summary'] = { 10, 'NPC', 'test/' }
            WowfCZ_VoiceSegments = { ['9-accept'] = { 3, 7 }, ['9-summary'] = { 4 } }
            WowfCZ_VoiceSegmentDirs = { ['9-accept'] = 'seg/', ['9-summary'] = 'seg/' }
        ''')

    def test_segments_follow_each_other_slightly_early_and_keep_the_clock(self):
        self.lua.execute('''
            assert(V.Play('9-accept'))
            assert(#plays == 1 and plays[1] == 'seg/9-accept_1.mp3' and V.Elapsed() == 0)
            Advance(2.96); assert(#plays == 1)
            Advance(.02); assert(#plays == 2 and plays[2] == 'seg/9-accept_2.mp3')
            -- hodiny (titulky) se drží skutečného zvuku: úsek začal o 30 ms dřív, tak jsou o 30 ms napřed
            assert(math.abs(V.Elapsed() - 3.01) < 1e-9)
            Advance(3.97); assert(#plays == 3 and plays[3] == 'seg/9-accept_3.mp3')
            assert(V.current == '9-accept' and #V.handles == 3)
            Advance(3.4); assert(not V.current and #plays == 3)
        ''')

    def test_pause_resumes_from_the_segment_that_was_playing(self):
        self.lua.execute('''
            V.Play('9-accept'); Advance(5)  -- uprostřed druhého úseku (3-7 s)
            V.Pause()
            assert(V.paused and V.PausedAt() == 3)
            local stopped = #stops
            Advance(30); assert(#plays == 2)
            assert(V.Resume())
            assert(plays[3] == 'seg/9-accept_2.mp3' and V.current == '9-accept')
            assert(math.abs(V.Elapsed() - 3) < 1e-9 and V.PausedAt() == 0)
            Advance(4); assert(plays[4] == 'seg/9-accept_3.mp3')
            Advance(3.2); assert(V.current == '9-accept')
            Advance(.2); assert(not V.current and #plays == 4)
        ''')

    def test_pause_in_first_segment_or_replay_starts_from_the_beginning(self):
        self.lua.execute('''
            V.Play('9-accept'); Advance(1); V.Pause()
            assert(V.PausedAt() == 0)
            V.Resume(); assert(plays[#plays] == 'seg/9-accept_1.mp3')
            Advance(5); V.Replay()
            assert(plays[#plays] == 'seg/9-accept_1.mp3' and V.Elapsed() == 0)
        ''')

    def test_missing_segment_files_fall_back_to_whole_recording(self):
        self.lua.execute('''
            local real = PlaySoundFile
            PlaySoundFile = function(path, ...)
                if path:find('seg/') then plays[#plays+1] = path; return false end
                return real(path, ...)
            end
            assert(V.Play('9-accept'))
            assert(plays[#plays] == 'test/9-accept.mp3' and V.current == '9-accept')
            Advance(5); local count = #plays
            V.Pause(); V.Resume()
            assert(plays[#plays] == 'test/9-accept.mp3' and V.Elapsed() == 0)
            Advance(3); assert(#plays == count + 2) -- žádné další pokusy o úseky
            assert(V.segmentFailures == 2 and V.lastSegmentFailure == 'seg/9-accept_2.mp3')
            local report = table.concat(V.SegmentReport(), ' | ')
            assert(report:find('nepovedené spuštění úseku: 2', 1, true) and report:find('NEPUSTÍ', 1, true))
        ''')

    def test_report_names_the_playable_last_segment(self):
        self.lua.execute('''
            V.Play('9-accept'); Advance(5); V.Pause()
            local report = table.concat(V.SegmentReport(), ' | ')
            assert(report:find('9-accept: 3 úseků, poslední seg/9-accept_3.mp3 - klient ho pustí', 1, true))
            assert(report:find('pokračuje od 3 s', 1, true))
        ''')

    def test_chronicle_resumes_inside_the_recording_that_was_playing(self):
        self.lua.execute('''
            assert(V.QueueChronicle({'1-accept', '9-summary', '2-accept'}, 'Kapitola'))
            Advance(1); assert(plays[#plays] == 'seg/9-summary_1.mp3')
            Advance(5)  -- 9-summary: 5 s, druhý úsek (od 4 s)
            assert(plays[#plays] == 'seg/9-summary_2.mp3')
            assert(V.CaptionInfo(V.now).clip == '9-summary' and math.abs(V.CaptionElapsed() - 5.03) < 1e-6)
            assert(math.abs(V.Elapsed() - 6.03) < 1e-6)
            V.Pause()
            assert(V.pausedInfo.clip == 'kr:9-summary|2-accept' and V.PausedAt() == 4)
            V.Resume()
            assert(plays[#plays] == 'seg/9-summary_2.mp3' and V.current == 'kr:9-summary|2-accept')
            assert(math.abs(V.Elapsed() - 4) < 1e-6 and math.abs(V.CaptionElapsed() - 4) < 1e-6)
            Advance(6); assert(plays[#plays] == 'test/2-accept.mp3')
            Advance(1.3); assert(not V.current)
        ''')

    def test_release_pack_keeps_segments_next_to_its_recordings(self):
        self.lua.execute('''
            WowfCZ_VoiceSegmentDirs = nil  -- balíček z vydání: úseky ve složce nahrávky, celý soubor tam není
            WowfCZ_VoiceExt = { ['test/'] = '.ogg' }
            V.Play('9-accept'); Advance(5); V.Pause(); V.Resume()
            assert(plays[1] == 'test/9-accept_1.ogg' and plays[2] == 'test/9-accept_2.ogg')
            assert(plays[3] == 'test/9-accept_2.ogg' and V.segmentFailures == nil)
        ''')

    def test_quest_interruption_resumes_automatic_narration_at_current_segment(self):
        self.lua.execute('''
            V.QueueNarration('9-summary'); Advance(10); Advance(5)
            V.PlayQuestNow(1) -- výslovné Přehrát u questu
            assert(V.current=='1-accept' and V.queuedFrom['9-summary']==4)
            Advance(2.8) -- rozehraná kronika pokračuje hned po questu
            assert(V.current=='9-summary' and plays[#plays]=='seg/9-summary_2.mp3')
            assert(math.abs(V.Elapsed()-4)<1e-6)
            Advance(6.3); assert(not V.current)
        ''')

    def test_quest_interruption_resumes_current_part_of_manual_chronicle(self):
        self.lua.execute('''
            V.QueueChronicle({'1-summary','9-summary','2-summary'},'Kapitola')
            Advance(6)
            V.PlayQuestNow(1)
            assert(V.queuedFrom['kr:9-summary|2-summary']==4)
            Advance(2.8)
            assert(V.current=='kr:9-summary|2-summary')
            assert(plays[#plays]=='seg/9-summary_2.mp3')
            assert(math.abs(V.CaptionElapsed()-4)<1e-6)
            Advance(6); assert(plays[#plays]=='test/2-summary.mp3')
        ''')

    def test_multiple_quests_and_interruptions_keep_resume_position(self):
        self.lua.execute('''
            V.Play('9-summary'); Advance(5)
            V.PlayQuestNow(1); V.Enqueue('2-accept') -- další quest počká až za přerušenou kronikou
            Advance(2.8)
            assert(V.current=='9-summary' and plays[#plays]=='seg/9-summary_2.mp3')
            Advance(1); V.PlayQuestNow(3); Advance(2.8)
            assert(V.current=='9-summary' and plays[#plays]=='seg/9-summary_2.mp3')
            assert(V.queue[1]=='2-accept')
        ''')

    def test_automatic_quest_waits_until_narration_ends(self):
        self.lua.execute('''
            V.Play('9-summary'); Advance(5)
            V.OnQuestEvent('QUEST_DETAIL',1); V.OnQuestAccepted(1); V.OnQuestClosed()
            assert(V.current=='9-summary' and V.queue[1]=='1-accept' and #stops==0)
            Advance(5.3); Advance(1.5); assert(V.current=='1-accept')
        ''')

    def test_stop_and_unqueue_discard_interrupted_position(self):
        self.lua.execute('''
            V.Play('9-summary'); Advance(5); V.PlayQuestNow(1)
            V.Unqueue('9-summary'); assert(V.queuedFrom['9-summary']==nil)
            V.Stop(); V.Play('9-summary'); Advance(5); V.PlayQuestNow(1)
            V.Stop(); assert(next(V.queuedFrom)==nil and not V.resumeFirst)
            V.Play('9-summary'); assert(plays[#plays]=='seg/9-summary_1.mp3')
        ''')

    def test_stop_cancels_pending_segments(self):
        self.lua.execute('''
            V.Play('9-accept'); Advance(1); V.Stop(); Advance(20)
            assert(#plays == 1 and not V.current)
        ''')


if __name__ == '__main__':
    unittest.main()
