"""Legacy-style QUEST_GREETING has its own pool, distinct from GossipFrame."""
import unittest
from pathlib import Path
from test_addon_quest_objectives import LuaRuntime


@unittest.skipIf(LuaRuntime is None,'Requires lupa')
class QuestGreetingTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime()
        self.lua.execute('''
            ns={}; enabled=true; textCz=true; titleCz=true; uiCz=true
            ns.Safe=function(_,fn) return fn end
            ns.IsEnabled=function() return enabled end
            ns.NpcTextCz=function() return textCz end
            ns.QuestUICz=function() return uiCz end
            ns.GetNpcID=function() return 2993 end
            ns.ExpandVariables=function(s) return s end
            ns.NpcTextTranslation=function(_,s) if s=='The land has been good.' then return 'Země je k nám laskavá.' end end
            ns.GetTranslation=function(id) return id==1 and {Title='Sdílení země'} or id==2 and {Title='Trpasličí výkopy'} end
            ns.QuestTitle=function(data) return titleCz and data.Title end
            ns.UseCzechFont=function(fs) fs.font='cz' end
            ns.RestoreFont=function(fs) fs.font='native' end
            function Text(value)
                return {value=value,GetText=function(s) return s.value end,SetText=function(s,v) s.value=v end}
            end
            GreetingText=Text('The land has been good.')
            CurrentQuestsText=Text('Current Quests'); AvailableQuestsText=Text('Available Quests')
            local goodbye=Text('Goodbye')
            QuestFrameGoodbyeButton={GetFontString=function() return goodbye end}
            function Row(id,active,title)
                return {isActive=active,Text=Text(title),IsShown=function() return true end,
                    GetID=function() return id end,GetFontString=function(s) return s.Text end}
            end
            active=Row(1,1,'Sharing the Land'); available=Row(1,0,'Dwarven Digging')
            QuestFrameGreetingPanel={IsShown=function() return visible~=false end,
                titleButtonPool={EnumerateActive=function() return pairs({[active]=true,[available]=true}) end}}
            function GetGreetingText() return 'The land has been good.' end
            function GetActiveQuestID() return 1 end
            function GetActiveTitle() return 'Sharing the Land' end
            function GetAvailableTitle() return 'Dwarven Digging' end
            function GetAvailableQuestInfo() return false,nil,nil,nil,2 end
            function CreateFrame() return {SetScript=function(_,_,fn) Refresh=fn end} end
        ''')
        source=Path(__file__).resolve().parents[1]/'WowfCZ/QuestGreeting.lua'
        self.lua.execute(source.read_text(encoding='utf-8'),'WowfCZ',self.lua.globals().ns)

    def test_baine_style_panel_translates_greeting_headers_and_both_quest_types(self):
        self.lua.execute('''
            Refresh()
            assert(GreetingText.value=='Země je k nám laskavá.')
            assert(CurrentQuestsText.value=='Aktuální úkoly' and AvailableQuestsText.value=='Dostupné úkoly')
            assert(active.Text.value=='Sdílení země' and available.Text.value=='Trpasličí výkopy')
            assert(active:GetID()==1 and available:GetID()==1 and active.isActive==1)
        ''')

    def test_languages_are_independent_and_master_off_restores_english(self):
        self.lua.execute('''
            Refresh(); titleCz=false; uiCz=false; Refresh()
            assert(active.Text.value=='Sharing the Land' and AvailableQuestsText.value=='Available Quests')
            assert(GreetingText.value=='Země je k nám laskavá.')
            enabled=false; Refresh(); assert(GreetingText.value=='The land has been good.')
        ''')

    def test_native_rewrite_and_recycled_unknown_quest_do_not_restore_wrong_title(self):
        self.lua.execute('''
            Refresh(); active.Text.value='Sharing the Land'; Refresh()
            assert(active.Text.value=='Sdílení země')
            GetActiveQuestID=function() return 99 end
            GetActiveTitle=function() return 'Unknown' end
            active.Text.value='Unknown'; Refresh(); assert(active.Text.value=='Unknown')
        ''')
