"""Repeated native layout must not restore a Latin-only font on Czech titles."""
import unittest
from pathlib import Path
from test_addon_quest_objectives import LuaRuntime

SOURCE = (Path(__file__).resolve().parents[1] / 'WowfCZ/Core.lua').read_text(encoding='utf-8')


@unittest.skipIf(LuaRuntime is None, 'Requires lupa')
class QuestListFontTests(unittest.TestCase):
    def test_visible_row_font_is_repaired_even_after_deferred_layout_has_finished(self):
        lua = LuaRuntime()
        lua.execute('''
            ns={}; WowfCZ_DB={}; enabled=true; shown=true; writes=0
            function GetTime() return 1 end
            function wipe(t) for k in pairs(t) do t[k]=nil end end
            ns.Safe=function(_,fn) return fn end
            ns.IsEnabled=function() return enabled end
            ns.UiFontPath=function() return 'czech.ttf' end
            ns.GetTranslation=function(id) if id==1 then return {Title='Město'} end end
            ns.QuestTitle=function(data) return data.Title end
            ns.UseCzechFont=function(fs) writes=writes+1; fs.path='czech.ttf' end
            ns.RestoreFont=function(fs) fs.path='native.ttf' end
            fs={path='native.ttf',text='[1] Město'}
            function fs:GetFont() return self.path,12,'' end
            function fs:GetText() return self.text end
            row={questID=1,Text=fs,IsShown=function() return true end}
            QuestMapFrame={IsVisible=function() return shown end}
            QuestScrollFrame={titleFramePool={EnumerateActive=function() return pairs({[row]=true}) end}}
            function CreateFrame() return {SetScript=function(_,_,fn) update=fn end} end
        ''')
        source = (Path(__file__).resolve().parents[1] / 'WowfCZ/QuestListFont.lua').read_text(encoding='utf-8')
        lua.execute(source,'WowfCZ',lua.globals().ns)
        lua.execute('''
            update(); assert(fs.path=='czech.ttf' and writes==1)
            update(); assert(writes==1)
            fs.path='native.ttf'; update(); assert(fs.path=='czech.ttf' and writes==2)
            shown=false; fs.path='native.ttf'; update(); assert(writes==2)
            shown=true; update(); enabled=false; update(); assert(fs.path=='native.ttf')
            enabled=true; row.questID=2; fs.text='Unknown'; update()
            assert(fs.path=='native.ttf' and fs.text=='Unknown')
        ''')

    def test_already_translated_title_keeps_czech_font_after_native_reset(self):
        lua = LuaRuntime()
        lua.execute('''
            mode='cz'
            function GetTranslation(id) if id==1 then return {Title='Lov začíná v městě'} end end
            function TitleMode() return mode end
            function EnglishQuestTexts() return 'The Hunt Begins' end
            function QuestTitle(data) return data.Title end
            function FQLearn() end
            function FQTag(_,text) return text end
            function ReplacePlain(text,old,new)
                local a,b=text:find(old,1,true)
                if a then return text:sub(1,a-1)..new..text:sub(b+1) end
            end
            function UseCzechFont(fs) fs.font='czech' end
            function RestoreFont(fs) fs.font='native' end
            row={questID=1,Text={value='[1] The Hunt Begins',font='native'}}
            function row.Text:GetText() return self.value end
            function row.Text:SetText(v) self.value=v end
        ''')
        start = SOURCE.index('local function TranslateQuestButton(')
        end = SOURCE.index('local AlignClassicQuestTitle',start)
        lua.execute(SOURCE[start:end] + '''
            assert(TranslateQuestButton(row) and row.Text.font=='czech')
            row.Text.font='native'
            assert(TranslateQuestButton(row) and row.Text.font=='czech')
            assert(row.Text.value=='[1] Lov začíná v městě')
            row.questID=2; row.Text.value='Unknown'; TranslateQuestButton(row)
            assert(row.Text.font=='native' and row.Text.value=='Unknown')
        ''')

    def test_layout_refresh_runs_again_after_native_work_and_coalesces_events(self):
        lua = LuaRuntime()
        lua.execute('''
            ns={}; calls=0; timers={}
            function TranslateQuestList() calls=calls+1; font='czech' end
            function Safe(_,fn) return fn end
            C_Timer={After=function(_,fn) timers[#timers+1]=fn end}
        ''')
        start = SOURCE.index('do\nlocal questListRefreshPending =')
        end = SOURCE.index('-- řádky tooltipu',start)
        lua.execute(SOURCE[start:end] + '''
            ns.RefreshQuestListAfterLayout(); ns.RefreshQuestListAfterLayout()
            assert(calls==2 and #timers==1)
            font='native'; timers[1]()
            assert(calls==3 and font=='czech')
        ''')
