"""DialogueUI's formatted records retain page/image layout after translation."""
import unittest
from pathlib import Path
from test_addon_books import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / 'WowfCZ'


@unittest.skipIf(LuaRuntime is None, 'Requires lupa')
class DialogueBookTextTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            ns={ExpandVariables=function(s) return s:gsub('%$N','Fejac') end,
                FontPath=function() return 'czech.ttf' end}
            function FontString()
                local fs={text='',width=40,size=10,path='native.ttf'}
                function fs:SetFontObject(obj) self.path='native.ttf'; self.size=obj=='DUIFont_Book_H1' and 18 or 10 end
                function fs:GetFontObject() return 'DUIFont_Book_Paragraph' end
                function fs:SetFont(path,size,flags) self.path=path; self.size=size end
                function fs:GetFont() return self.path,self.size,'' end
                function fs:SetSpacing(value) self.spacing=value end
                function fs:SetSize(width) self.width=width end
                function fs:SetText(text) self.text=text end
                function fs:GetWidth() return self.width end
                function fs:GetHeight() return math.max(1,math.ceil(#self.text/self.width))*self.size end
                function fs:Hide() end
                return fs
            end
            enabled=true; rebuilds=0
            book={t='Česká kniha',p={[1]='Dlouhý český odstavec pro $N. '..string.rep('Další věta. ',20)..
                '\\n\\nDruhý odstavec.\\n\\nTřetí odstavec.',[2]='<P>Druhá stránka.</P>'}}
            data={
                {text='First',fontTag='p',textHeight=10,spacingAbove=0,spacingBelow=5,isPageStart=true},
                {image='image.tga',height=35,spacingAbove=2},
                {text='Second paragraph',fontTag='p',textHeight=10,spacingAbove=0,spacingBelow=7},
                {text='Page two',fontTag='p',textHeight=10,spacingAbove=0,spacingBelow=5,isPageStart=true}}
            frame={Header={Title=FontString()},ScrollFrame={}}
            function frame:CreateFontString() return FontString() end
            function frame.Header:SetTitle(title) self.Title:SetText(title) end
            function frame.ScrollFrame:SetObjectData(obj,record,index)
                if record.text then
                    obj=obj or FontString(); obj:SetFontObject(record.fontTag)
                    obj:SetText(record.text); return obj
                end
                return {image=record.image}
            end
            function frame.ScrollFrame:SetContent(content)
                self.content=content; self.objects={}
                for i,record in ipairs(content) do self.objects[i]=self:SetObjectData(nil,record,i) end
            end
            function frame:RebuildContentFromCache()
                rebuilds=rebuilds+1; self.height=0; self.pageStarts={}
                for _,record in ipairs(data) do
                    self.height=self.height+(record.spacingAbove or 0)
                    if record.isPageStart then self.pageStarts[#self.pageStarts+1]=self.height end
                    record.offsetY=self.height
                    self.height=self.height+(record.textHeight or record.height or 0)+(record.spacingBelow or 0)
                end
                self.ScrollFrame:SetContent(data)
            end
        ''')
        self.lua.execute((ROOT / 'DialogueBookText.lua').read_text(encoding='utf-8'),
                         'WowfCZ', self.lua.globals().ns)
        self.lua.execute('assert(ns.DialogueBookText.Attach(frame,function() return book,enabled,"Original title" end))')

    def test_long_translation_remeasures_native_page_offsets_and_preserves_images(self):
        self.lua.execute('''
            frame:RebuildContentFromCache()
            assert(rebuilds==2 and #data==4)
            assert(data[1].text:find('Fejac',1,true) and data[1].textHeight>10)
            assert(data[3].text=='Druhý odstavec.\\n\\nTřetí odstavec.')
            assert(data[4].text=='Druhá stránka.' and data[4].isPageStart)
            assert(data[2].image=='image.tga' and data[2].height==35)
            assert(frame.pageStarts[2]==data[4].offsetY and frame.pageStarts[2]>60)
            assert(frame.ScrollFrame.objects[1].path=='czech.ttf')
            assert(frame.Header.Title.text=='Česká kniha')
            assert(book.p[1]:find('$N',1,true)) -- source data is untouched
        ''')

    def test_english_toggle_restores_text_spacing_height_and_font(self):
        self.lua.execute('''
            frame:RebuildContentFromCache(); enabled=false; frame:RebuildContentFromCache()
            assert(data[1].text=='First' and data[3].text=='Second paragraph' and data[4].text=='Page two')
            assert(data[1].spacingBelow==5 and data[3].spacingBelow==7)
            assert(frame.ScrollFrame.objects[1].path=='native.ttf')
            assert(frame.Header.Title.text=='Original title' and frame.Header.Title.path=='native.ttf')
            enabled=true; frame:RebuildContentFromCache()
            assert(data[4].text=='Druhá stránka.')
        ''')

    def test_partial_translation_leaves_missing_page_in_english(self):
        self.lua.execute('''
            book.p[2]=nil; frame:RebuildContentFromCache()
            assert(data[4].text=='Page two' and frame.ScrollFrame.objects[4].path=='native.ttf')
            assert(data[1].text:find('Fejac',1,true))
        ''')

    def test_fewer_paragraphs_keep_page_boundaries_and_can_restore_empty_slots(self):
        self.lua.execute('''
            book.p[1]='One paragraph'; frame:RebuildContentFromCache()
            assert(data[1].text=='One paragraph' and data[3].text=='' and data[3].textHeight==0)
            assert(data[4].isPageStart and data[2].image)
            enabled=false; frame:RebuildContentFromCache()
            assert(data[3].text=='Second paragraph' and data[3].spacingBelow==7)
        ''')

    def test_attach_is_idempotent_and_unknown_reader_is_not_modified(self):
        self.lua.execute('''
            local method=frame.ScrollFrame.SetContent
            assert(ns.DialogueBookText.Attach(frame,function() error('second source') end))
            assert(frame.ScrollFrame.SetContent==method)
            assert(not ns.DialogueBookText.Attach({ScrollFrame={}},function() end))
            frame:RebuildContentFromCache(); assert(rebuilds==2)
        ''')
