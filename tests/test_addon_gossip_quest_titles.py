"""Quest choices at an NPC use title language, not NPC dialog language."""
import unittest
from pathlib import Path
from test_addon_quest_objectives import LuaRuntime


@unittest.skipIf(LuaRuntime is None, 'Requires lupa')
class GossipQuestTitleTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            enabled=true; language='cz'; fontWrites=0
            function IsEnabled() return enabled end
            function GetTranslation(id) return id==747 and {Title='Lov začíná'} end
            function QuestTitle(data) if language=='cz' then return data.Title end end
            function UseCzechFont(fs) fs.czech=true; fontWrites=fontWrites+1 end
            function RestoreFont(fs) fs.czech=false end
            function ReplacePlain(text,old,new)
                local a,b=text:find(old,1,true)
                if a then return text:sub(1,a-1)..new..text:sub(b+1) end
            end
            text={value='|cffffff00The Hunt Begins|r',writes=0}
            function text:GetText() return self.value end
            function text:SetText(v) self.value=v; self.writes=self.writes+1 end
            entry={info={questID=747,title='The Hunt Begins'}}
            row={GetElementData=function() return entry end,GetFontString=function() return text end}
            option={GetElementData=function() return {info={name='Bank'}} end}
            scroll={EnumerateFrames=function() return ipairs({row,option}) end}
            GossipFrame={GreetingPanel={ScrollBox=scroll}}
        ''')
        path = Path(__file__).resolve().parents[1] / 'WowfCZ/Core.lua'
        source = path.read_text(encoding='utf-8')
        start = source.index('local gossipQuestTitles =')
        end = source.index('-- First use may lazily', start)
        self.lua.execute(source[start:end] + '\nRefreshTitles=TranslateGossipQuestTitles')

    def test_available_and_active_quest_titles_preserve_native_data_and_formatting(self):
        self.lua.execute('''
            RefreshTitles()
            assert(text.value=='|cffffff00Lov začíná|r' and text.czech)
            assert(entry.info.title=='The Hunt Begins' and entry.info.questID==747)
            RefreshTitles(); RefreshTitles()
            assert(text.writes==1 and fontWrites==1)
        ''')

    def test_english_setting_and_master_disable_restore_original_title(self):
        self.lua.execute('''
            RefreshTitles(); language='en'; RefreshTitles()
            assert(text.value=='|cffffff00The Hunt Begins|r' and not text.czech)
            language='cz'; RefreshTitles(); enabled=false; RefreshTitles()
            assert(text.value=='|cffffff00The Hunt Begins|r' and not text.czech)
        ''')

    def test_recycled_unknown_quest_and_late_native_rewrite_are_handled(self):
        self.lua.execute('''
            RefreshTitles()
            text.value='The Hunt Begins'; RefreshTitles()
            assert(text.value=='Lov začíná')
            entry={info={questID=999,title='Unknown'}}; text.value='Unknown'
            RefreshTitles(); assert(text.value=='Unknown' and not text.czech)
        ''')
