"""Book narration with DialogueUI's preloading and independent reader pagination."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class AddonBooksTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            frames = {}; played = {}; closed = 0; autoplay = true; page = 1
            title = "Test"; text = "First page"; taken = true; visiblePage = 1
            WowfCZ_DB = {}; WowfCZ_BookData = { [42] = { e = "Test", p = {} } }
            ns = { loginHooks = {}, slash = {}, Capture = { Into = function() end },
                Safe = function(_, f) return f end, UseCzechFont = function() end,
                Print = function() end, IsEnabled = function() return true end }
            function CreateFrame(_, name)
                local f = { scripts = {}, shown = false }
                function f:RegisterEvent() end
                function f:IsEventRegistered() return not taken end
                function f:SetScript(e, fn) self.scripts[e] = fn end
                function f:HookScript(e, fn) self.scripts[e] = fn end
                function f:IsShown() return self.shown end
                function f:Show() self.shown = true end
                function f:Hide() self.shown = false end
                function f:SetShown(v) self.shown = v end
                function f:SetText(v) self.label = v end
                function f:SetSize() end
                function f:SetPoint() end
                function f:Enable() end
                function f:Disable() end
                function f:GetFontString() end
                if name then _G[name] = f end
                frames[#frames + 1] = f
                return f
            end
            function hooksecurefunc(obj, key, fn)
                local old = obj[key]
                obj[key] = function(...) old(...); fn(...) end
            end
            function UnitGUID() end
            function ItemTextGetItem() return title end
            function ItemTextGetText() return text end
            function ItemTextGetPage() return page end
            ItemTextFrame = CreateFrame()
            DUIBookFrame = CreateFrame()
            DUIBookFrame.ScrollFrame = { UpdatePagination = function() end }
            function DUIBookFrame:GetCurrentPage() return visiblePage end
            function DUIBookFrame:ShowUI() self:Show() end
            WowfCZVoice = {
                Enabled = function() return true end, BooksEnabled = function() return true end,
                AutoPlay = function() return autoplay end,
                BookClip = function(id, p) return 'b'..id..'-page'..p end,
                ReadBook = function(id, p) played[#played+1] = p end,
                OnBookClosed = function() closed = closed + 1 end,
                Listen = function() end, Next = function() end,
            }
        ''')
        source = Path(__file__).resolve().parents[1] / "WowfCZ/Books.lua"
        self.lua.execute("local f = assert(loadstring(...)); f('WowfCZ', ns)", source.read_text(encoding="utf-8"))
        self.lua.execute('''
            events = frames[#frames]
            function Event(e) events.scripts.OnEvent(events, e) end
            Event('ADDON_LOADED')
        ''')

    def test_library_demo_is_temporary_and_does_not_replace_real_discoveries(self):
        self.lua.execute('''
            local real=WowfCZBooks.Entries()
            WowfCZ_BookData[42].p={[1]='Translated first page',[2]='Translated second page'}
            WowfCZBooks.SetDemo(true)
            assert(WowfCZBooks.IsDemo() and WowfCZBooks.Entries()['42'].pages[2])
            assert(next(real)==nil)
            Event('ITEM_TEXT_BEGIN'); Event('ITEM_TEXT_READY'); DUIBookFrame:ShowUI()
            assert(real['42'].pages[1]=='First page' and real['42'].pages[2]==nil)
            WowfCZBooks.SetDemo(false)
            assert(not WowfCZBooks.IsDemo() and WowfCZBooks.Entries()==real)
            assert(real['42'].pages[2]==nil)
            WowfCZ_BookData={}
            WowfCZBooks.SetDemo(true)
            assert(WowfCZBooks.Entries().sample.pages[2])
            assert(real.sample==nil)
        ''')

    def test_preloading_does_not_play_until_reader_ready_and_scrolls(self):
        self.lua.execute('''
            local reads = {}
            WowfCZBooks.OnRead = function(id) reads[#reads+1] = id end
            Event('ITEM_TEXT_BEGIN'); Event('ITEM_TEXT_READY')
            page = 2; text = 'Second page'; Event('ITEM_TEXT_READY')
            assert(#played == 0 and #reads == 0)
            DUIBookFrame:ShowUI()
            assert(#played == 1 and played[1] == 1)
            assert(#reads == 1 and reads[1] == 42)
            DUIBookFrame.ScrollFrame:UpdatePagination()
            assert(#played == 1)
            visiblePage = 2; DUIBookFrame.ScrollFrame:UpdatePagination()
            assert(#played == 2 and played[2] == 2)
            visiblePage = 1; DUIBookFrame.ScrollFrame:UpdatePagination()
            assert(#played == 3 and played[3] == 1)
            assert(#reads == 1)
            Event('ITEM_TEXT_BEGIN')
            page = 1; text = 'First page'; Event('ITEM_TEXT_READY'); DUIBookFrame:ShowUI()
            assert(#reads == 2 and reads[2] == 42)
        ''')

    def test_library_records_only_displayed_pages_and_survives_reopening(self):
        self.lua.execute('''
            ns.ExpandVariables = function(text) return text end
            Event('ITEM_TEXT_BEGIN'); Event('ITEM_TEXT_READY')
            page=2; text='Second page'; Event('ITEM_TEXT_READY')
            assert(next(WowfCZBooks.Entries()) == nil) -- DialogueUI cache is not discovery
            DUIBookFrame:ShowUI()
            local rec=WowfCZBooks.Entries()['42']
            assert(rec.pages[1]=='First page' and rec.pages[2]==nil)
            visiblePage=2; DUIBookFrame.ScrollFrame:UpdatePagination()
            assert(rec.pages[2]=='Second page')
            local clips=WowfCZBooks.Clips(rec)
            assert(#clips==2 and clips[1]=='b42-page1' and clips[2]=='b42-page2')
            WowfCZ_BookData[42].p[1]='<P>Translated</P>'
            assert(WowfCZBooks.Pages(rec)[1].text=='Translated\\n\\n')
            Event('ITEM_TEXT_BEGIN'); page=1; text='First page'; Event('ITEM_TEXT_READY')
            DUIBookFrame:ShowUI()
            assert(WowfCZBooks.Entries()['42']==rec and rec.pages[2]=='Second page')
            function UnitName() return 'Other character' end
            assert(next(WowfCZBooks.Entries())==nil)
        ''')

    def test_standard_reader_archives_unknown_book_without_voice_or_capture(self):
        self.lua.execute('''
            ns.ExpandVariables=function(text) return text end
            taken=false; WowfCZVoice=nil
            ns.loginHooks[1][2]()
            ItemTextFrame.scripts.OnEvent(ItemTextFrame,'ITEM_TEXT_BEGIN')
            title='Unknown book'; text='Original page'
            ItemTextFrame.scripts.OnEvent(ItemTextFrame,'ITEM_TEXT_READY')
            local _,rec=next(WowfCZBooks.Entries())
            assert(rec and not rec.id and rec.title=='Unknown book')
            assert(WowfCZBooks.Pages(rec)[1].text=='Original page')
            assert(#WowfCZBooks.Clips(rec)==0)
        ''')

    def test_manual_read_and_close_when_autoplay_disabled(self):
        self.lua.execute('''
            autoplay = false
            Event('ITEM_TEXT_BEGIN'); Event('ITEM_TEXT_READY'); DUIBookFrame:ShowUI()
            assert(#played == 0 and WOWF_VoiceButtonDialogueBook.shown)
            WOWF_VoiceButtonDialogueBook.scripts.OnClick()
            assert(#played == 1 and played[1] == 1)
            Event('ITEM_TEXT_CLOSED')
            assert(closed == 0) -- KeepUIOpen
            DUIBookFrame:Hide(); DUIBookFrame.scripts.OnHide()
            assert(closed == 1)
        ''')

    def test_default_frame_keeps_single_existing_handler(self):
        self.lua.execute('''
            taken = false
            for _, hook in ipairs(ns.loginHooks) do hook[2]() end
            Event('ITEM_TEXT_BEGIN'); ItemTextFrame.scripts.OnEvent(nil, 'ITEM_TEXT_BEGIN')
            Event('ITEM_TEXT_READY'); ItemTextFrame.scripts.OnEvent(nil, 'ITEM_TEXT_READY')
            assert(#played == 1)
        ''')

    def test_new_unknown_book_does_not_reuse_previous_narration(self):
        self.lua.execute('''
            Event('ITEM_TEXT_BEGIN'); Event('ITEM_TEXT_READY'); DUIBookFrame:ShowUI()
            assert(#played == 1)
            title = 'Unknown'; Event('ITEM_TEXT_BEGIN'); Event('ITEM_TEXT_READY')
            DUIBookFrame:ShowUI()
            assert(#played == 1 and not WOWF_VoiceButtonDialogueBook.shown)
        ''')

    def test_without_dialogueui(self):
        self.lua.execute('''
            DUIBookFrame = nil; taken = false
            for _, hook in ipairs(ns.loginHooks) do hook[2]() end
            Event('ADDON_LOADED')
            ItemTextFrame.scripts.OnEvent(nil, 'ITEM_TEXT_BEGIN')
            ItemTextFrame.scripts.OnEvent(nil, 'ITEM_TEXT_READY')
            assert(#played == 1)
        ''')

    def test_dialogue_translation_toggle_keeps_page_and_does_not_restart_voice(self):
        self.lua.execute('''
            local rebuilding=false
            ns.DialogueBookText={
                Attach=function(_,source) textSource=source; return true end,
                IsUpdating=function() return rebuilding end}
            ns.ExpandVariables=function(text) return text end
            WowfCZ_BookData[42].p={[1]='Česká stránka',[2]='Další stránka'}
            function DUIBookFrame:RebuildContentFromCache()
                local book,enabled,original=textSource()
                rendered=enabled and book.p[visiblePage] or 'English'
                rebuilding=true; self.ScrollFrame:UpdatePagination(); rebuilding=false
            end
            function DUIBookFrame:ScrollToPage(page) visiblePage=page; self.ScrollFrame:UpdatePagination() end
            Event('ITEM_TEXT_BEGIN'); Event('ITEM_TEXT_READY')
            page=2; text='Second page'; Event('ITEM_TEXT_READY')
            DUIBookFrame:ShowUI()
            assert(rendered=='Česká stránka' and #played==1)
            visiblePage=2; DUIBookFrame.ScrollFrame:UpdatePagination()
            assert(#played==2 and played[2]==2)
            WOWF_ToggleButtonDialogueBook.scripts.OnClick()
            assert(rendered=='English' and visiblePage==2 and #played==2)
            WOWF_ToggleButtonDialogueBook.scripts.OnClick()
            assert(rendered=='Další stránka' and #played==2)
            WowfCZ_DB.dialogueUI=false
            DUIBookFrame:RebuildContentFromCache(); assert(rendered=='English')
        ''')
