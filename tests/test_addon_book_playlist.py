import unittest
import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class BookPlaylistTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.VoicePriorityTests(); setup.setUp(); self.lua = setup.lua
        self.lua.execute('''
            for _,clip in ipairs({'b5-page3','b6-page1','b6-page2','b-8-page1','b-8-page3'}) do
                WowfCZ_VoiceData[clip]={1,'Book','test/'}
            end
        ''')

    def test_pages_are_one_queue_entry_and_read_in_order(self):
        self.lua.execute('''
            V.Play('1-accept'); V.ReadBook(5,1)
            assert(#V.queue==1 and V.queue[1]=='b5-page1')
            V.Next(); assert(V.current=='b5-page1' and #V.queue==0)
            Advance(1.31); assert(V.current=='b5-page2')
            Advance(1.31); assert(V.current=='b5-page3')
            Advance(1.31); assert(not V.current and not V.bookRuns[5])
            local books=0
            for _,h in ipairs(V.History()) do if V.IsBookClip(h.clip) then books=books+1 end end
            assert(books==1, 'book should not fill history with individual pages')
        ''')

    def test_turning_forward_does_not_restart_and_backwards_does(self):
        self.lua.execute('''
            V.ReadBook(5,1); local count=#plays
            V.ReadBook(5,2); assert(V.current=='b5-page1' and #plays==count)
            Advance(1.31); assert(V.current=='b5-page2')
            V.ReadBook(5,1); assert(V.current=='b5-page1')
        ''')

    def test_skip_skips_rest_of_book(self):
        self.lua.execute('''
            V.ReadBook(5,1); V.ReadBook(6,1)
            assert(#V.queue==1)
            V.Next(); assert(V.current=='b6-page1' and not V.bookRuns[5])
            Advance(1.31); assert(V.current=='b6-page2')
            Advance(10); assert(not V.current)
        ''')

    def test_remove_queued_book_and_stop_clear_playlists(self):
        self.lua.execute('''
            V.Play('1-accept'); V.ReadBook(5,1)
            V.Unqueue('b5-page1'); assert(#V.queue==0 and not V.bookRuns[5])
            V.ReadBook(5,1); V.Stop()
            assert(next(V.bookRuns)==nil and #V.queue==0)
            Advance(20); assert(not V.current)
        ''')

    def test_pause_preserves_remaining_pages(self):
        self.lua.execute('''
            V.ReadBook(5,1); V.Pause(); Advance(10)
            assert(not V.current and V.bookRuns[5])
            V.Resume(); assert(V.current=='b5-page1')
            Advance(1.31); assert(V.current=='b5-page2')
        ''')

    def test_quest_interrupts_book_and_book_continues_after_quest(self):
        self.lua.execute('''
            V.ReadBook(5,1); V.OnQuestEvent('QUEST_DETAIL',1)
            assert(V.current=='1-accept' and #V.queue==1 and V.queue[1]=='b5-page1')
            Advance(2.81); assert(V.current=='b5-page1')
            Advance(1.31); assert(V.current=='b5-page2')
        ''')

    def test_queued_quest_precedes_next_book_page(self):
        self.lua.execute('''
            V.ReadBook(5,1); V.Enqueue('2-accept',true)
            Advance(1.31); assert(V.current=='2-accept')
            assert(#V.queue==1 and V.queue[1]=='b5-page2')
        ''')

    def test_missing_pages_and_gendered_object_books(self):
        self.lua.execute('''
            WowfCZ_VoiceData['m-b-8-page1']={1,'Book','test/'}
            V.ReadBook(-8,1); assert(V.current=='m-b-8-page1')
            Advance(1.31); assert(V.current=='b-8-page3')
        ''')

    def test_close_obeys_stop_on_close(self):
        self.lua.execute('''
            V.ReadBook(5,1); V.OnBookClosed()
            assert(not V.current and next(V.bookRuns)==nil)
            WowfCZ_DB.voiceStopOnClose=false
            V.ReadBook(5,1); V.OnBookClosed(); Advance(1.31)
            assert(V.current=='b5-page2')
        ''')
