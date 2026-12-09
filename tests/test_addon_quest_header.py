"""Quest chrome tolerates Era frame variants without moving Forever controls."""
import unittest
from pathlib import Path
from test_addon_quest_objectives import LuaRuntime

SOURCE = (Path(__file__).resolve().parents[1] / 'WowfCZ/Core.lua').read_text(encoding='utf-8')


@unittest.skipIf(LuaRuntime is None, 'Requires lupa')
class QuestHeaderTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            ns={UiFontPath=function() return 'czech.ttf' end}
            WOW_PROJECT_CLASSIC=1; WOW_PROJECT_ID=1; interface=11509
            function GetBuildInfo() return '1.15.8','','',interface end
            function IsEnabled() return true end
            wantCz=true
            function QuestUICz() return wantCz end
            function UseCzechFont(fs) fs.font='czech.ttf' end
            function RestoreFont(fs) fs.font='original.ttf' end
            function TrySetFont(fs,path,size) fs.font=path; fs.size=size end
            function Text(value)
                return {value=value,size=18,GetText=function(s) return s.value end,
                    SetText=function(s,v) s.value=v end,
                    GetObjectType=function() return 'FontString' end}
            end
            function Button()
                return {text=Text(''),GetFontString=function(s) return s.text end,
                    ClearAllPoints=function() end,SetPoint=function(s,...) s.point={...} end}
            end
            QuestFrame={}; questButton=Button(); voiceButton=Button()
            FRIZ_CZ='friz.ttf'
            function CreateFont(name) return {name=name,SetTextColor=function() end,
                SetShadowColor=function() end,SetShadowOffset=function() end} end
            function Compact(label)
                local b=Button(); b.text.GetStringWidth=function(s) return #s.value*5 end
                b.text.value=label
                b.SetHeight=function(s,v) s.height=v end
                b.SetWidth=function(s,v) s.width=v end
                b.SetNormalFontObject=function(s,f) s.normal=f end
                b.SetHighlightFontObject=function() end
                b.SetDisabledFontObject=function() end
                b.SetScript=function(s,k,fn) s[k]=fn end
                return b
            end
        ''')
        start = SOURCE.index('local function IsClassicQuestLayout()')
        end = SOURCE.index('local function CreateLogButton()', start)
        self.lua.execute(SOURCE[start:end] + '\nRunLayout=LayoutQuestHeaderButtons')
        start = SOURCE.index('local UI_CZ =')
        end = SOURCE.index('local function OnQuestInfoDisplay', start)
        self.lua.execute(SOURCE[start:end] + '\nRunLocalize=LocalizeQuestUI')

    def test_era_places_controls_inside_header_and_uses_czech_font(self):
        self.lua.execute('''
            RunLayout(questButton,voiceButton)
            assert(questButton.point[5]==-56 and voiceButton.point[2]==questButton)
            assert(questButton.text.font=='czech.ttf' and questButton.text.size==12)
            assert(voiceButton.text.font=='czech.ttf' and voiceButton.text.size==12)
        ''')

    def test_translated_title_keeps_native_visible_origin_instead_of_recentering(self):
        self.lua.execute('''
            local row={GetLeft=function() return 20 end,GetTop=function() return 200 end,GetWidth=function() return 300 end}
            local text={GetLeft=function() return 40 end,GetTop=function() return 198 end,
                GetWidth=function() return 240 end,GetStringWidth=function() return 180 end,
                GetJustifyH=function() return 'CENTER' end,
                ClearAllPoints=function() end,SetPoint=function(s,...) s.point={...} end,
                SetWidth=function(s,v) s.width=v end,SetJustifyH=function(s,v) s.justify=v end}
            AlignClassicQuestTitle(row,text)
            assert(text.point[4]==50 and text.point[5]==-2 and text.width==242 and text.justify=='LEFT')
            text.point=nil; interface=16001; AlignClassicQuestTitle(row,text)
            assert(text.point==nil)
        ''')

    def test_language_buttons_show_destination_language_in_quest_log_and_gossip(self):
        self.lua.execute('''
            currentQuestID=7; showOriginal=false; logShowOriginal=false
            function ViewIsCz(flipped) return not flipped end
            function GetTranslation() return {} end
            function Safe(_,fn) return fn end
            function CreateLogButton() end
            function ToggleLogOriginal() end
            function Control()
                return {SetText=function(s,v) s.text=v end,Enable=function() end,
                    Disable=function() end,Show=function() end,Hide=function() end,SetScript=function() end}
            end
            WOWF_ToggleButtonQuest=Control(); WOWF_ToggleButtonLog=Control(); WOWF_ToggleButtonGossip=Control()
            gossip={available=true}; gossipCz=true
            function GossipWantCz() return gossipCz end
            function NpcTextCz() return true end
            function NpcOptionsCz() return true end
        ''')
        start=SOURCE.index('local function UpdateQuestButton()')
        end=SOURCE.index('local function ToggleQuestTranslation()',start)
        self.lua.execute(SOURCE[start:end]+'\nRunQuest=UpdateQuestButton; RunGossip=UpdateGossipButton')
        start=SOURCE.index('UpdateLogButton = function(questID)')
        end=SOURCE.index('-- Pozdravy / gossip NPC',start)
        self.lua.execute(SOURCE[start:end])
        self.lua.execute('''
            RunQuest(); UpdateLogButton(7); RunGossip()
            assert(WOWF_ToggleButtonQuest.text=='EN' and WOWF_ToggleButtonQuest.questID==7)
            assert(WOWF_ToggleButtonLog.text=='EN' and WOWF_ToggleButtonGossip.text=='NPC [EN]')
            showOriginal=true; logShowOriginal=true; gossipCz=false
            RunQuest(); UpdateLogButton(7); RunGossip()
            assert(WOWF_ToggleButtonQuest.text=='CZ')
            assert(WOWF_ToggleButtonLog.text=='CZ' and WOWF_ToggleButtonGossip.text=='NPC [CZ]')
        ''')

    def test_forever_puts_small_buttons_in_strip_above_inset_clear_of_npc_name(self):
        self.lua.execute('''
            interface=16001; questButton=Compact('EN'); voiceButton=Compact('Přehrát')
            QuestFrame.Inset={}
            RunLayout(questButton,voiceButton)
            assert(questButton.wowfCompact and voiceButton.wowfCompact and questButton.wowfPlace=='strip')
            assert(questButton.point[1]=='BOTTOMRIGHT' and questButton.point[2]==QuestFrame.Inset)
            assert(questButton.point[3]=='TOPRIGHT' and questButton.point[4]==-2 and questButton.point[5]==5)
            assert(voiceButton.point[1]=='RIGHT' and voiceButton.point[2]==questButton and voiceButton.point[3]=='LEFT')
            assert(questButton.height==18 and questButton.width==22 and voiceButton.width==#'Přehrát'*5+12)
            assert(questButton.normal.name=='WowfCZ_HeaderFont_normal' and questButton.OnEnter~=nil)
            -- bez vnitřního rámu stejný pruh pod lištou se jménem
            QuestFrame.Inset=nil; RunLayout(questButton,voiceButton)
            assert(questButton.point[2]==QuestFrame and questButton.point[3]=='TOPRIGHT' and questButton.point[5]==-40)
        ''')

    def test_other_clients_keep_existing_position_and_size_even_with_classic_project_id(self):
        self.lua.execute('''
            WOW_PROJECT_ID=nil; interface=20505; RunLayout(questButton,voiceButton)
            assert(questButton.point[5]==-2 and not questButton.wowfCompact)
            interface=11509; RunLayout(questButton,voiceButton)
            assert(questButton.point[5]==-2)
        ''')

    def test_ellesmere_skin_moves_small_buttons_left_of_centered_title(self):
        self.lua.execute('''
            interface=16001; currentQuestID=42
            questButton=Compact('EN'); voiceButton=Compact('Přehrát')
            style='off'
            EllesmereUI={GetBlizzWindowStyle=function(key) assert(key=='quest'); return style end}
            RunLayout(questButton,voiceButton)
            assert(questButton.wowfPlace=='strip')
            style='eui'; RunLayout(questButton,voiceButton)
            assert(questButton.wowfPlace=='skin' and questButton.wowfCompact and voiceButton.wowfCompact)
            assert(questButton.point[1]=='LEFT' and questButton.point[3]=='TOPLEFT')
            assert(questButton.point[4]==8 and questButton.point[5]==-12.5)
            assert(voiceButton.point[1]=='LEFT' and voiceButton.point[2]==questButton)
            assert(questButton.height==18 and questButton.width==22)
            -- skin se bez /reload nesundá: malé rozložení v liště zůstává
            style='off'; RunLayout(questButton,voiceButton)
            assert(questButton.point[5]==-12.5)
        ''')

    def test_small_header_buttons_show_only_the_language(self):
        self.lua.execute('''
            currentQuestID=7; showOriginal=false
            function ViewIsCz(flipped) return not flipped end
            function GetTranslation(id) return id==7 and {} or nil end
            ns.CompactHeader={Fit=function(b) b.fitted=b.text end}
            function Control()
                return {wowfCompact=true,SetText=function(s,v) s.text=v end,Enable=function() end,
                    Disable=function() end,Show=function(s) s.shown=true end,Hide=function(s) s.shown=false end}
            end
            WOWF_ToggleButtonQuest=Control(); WOWF_ToggleButtonGossip=Control()
            gossip={available=true}
            function GossipWantCz() return true end
            function NpcTextCz() return true end
            function NpcOptionsCz() return true end
        ''')
        start = SOURCE.index('local function UpdateQuestButton()')
        end = SOURCE.index('local function ToggleQuestTranslation()', start)
        self.lua.execute(SOURCE[start:end] + '\nRunQuest=UpdateQuestButton; RunGossip=UpdateGossipButton')
        self.lua.execute('''
            RunQuest(); RunGossip()
            assert(WOWF_ToggleButtonQuest.text=='EN' and WOWF_ToggleButtonQuest.fitted=='EN')
            assert(WOWF_ToggleButtonGossip.text=='EN' and WOWF_ToggleButtonGossip.fitted=='EN')
            QuestFrame={IsShown=function() return true end}
            RunQuest(); assert(WOWF_ToggleButtonQuest.shown, 'shown with a translated quest')
            currentQuestID=8; gossip.available=false; RunQuest(); RunGossip()
            assert(WOWF_ToggleButtonQuest.shown==false, 'hidden without translation instead of an empty button')
            assert(WOWF_ToggleButtonGossip.text=='—')
            currentQuestID=nil; RunQuest(); assert(WOWF_ToggleButtonQuest.shown==false, 'greeting page has no quest')
        ''')

    def test_missing_headers_do_not_skip_later_reward_labels_and_language_restores(self):
        self.lua.execute('''
            QuestInfoDescriptionHeader=nil
            QuestInfoObjectivesHeader=Text('Quest Objectives')
            QuestInfoRewardsFrame={Header=Text('Rewards'),ItemReceiveText=Text('You will receive:')}
            RunLocalize()
            assert(QuestInfoObjectivesHeader.value=='Cíle questu')
            assert(QuestInfoRewardsFrame.Header.value=='Odměny')
            assert(QuestInfoRewardsFrame.ItemReceiveText.value=='Dostaneš:')
            wantCz=false; RunLocalize()
            assert(QuestInfoRewardsFrame.Header.value=='Rewards')
            assert(QuestInfoRewardsFrame.ItemReceiveText.value=='You will receive:')
        ''')

    def test_reward_regions_without_named_fields_are_also_translated(self):
        self.lua.execute('''
            local header=Text('Rewards'); local receive=Text('You will receive:')
            QuestInfoRewardsFrame={GetRegions=function() return header,receive end}
            RunLocalize()
            assert(header.value=='Odměny' and receive.value=='Dostaneš:')
        ''')

    def test_era_quest_log_labels_and_buttons_restore_english(self):
        self.lua.execute('''
            local title=Text('Quest Log'); local description=Text('Description')
            local reward=Text('Rewards'); local receive=Text('You will receive:')
            local abandon=Text('Abandon Quest'); local share=Text('Share Quest')
            local count=Text('Quests: 1/20')
            QuestLogFrame={GetRegions=function() return title,description,reward,receive,abandon,share,count end}
            RunLocalize()
            assert(title.value=='Deník úkolů' and description.value=='Popis')
            assert(reward.value=='Odměny' and receive.value=='Dostaneš:')
            assert(abandon.value=='Zahodit úkol' and share.value=='Sdílet úkol')
            assert(count.value=='Úkoly: 1/20')
            wantCz=false; RunLocalize()
            assert(title.value=='Quest Log' and description.value=='Description' and share.value=='Share Quest')
        ''')

    def test_numbered_era_rows_translate_restore_and_recycle_without_modern_api(self):
        self.lua.execute('''
            QL={Num=function() return 3 end}
            function QL.Info(i)
                if i==1 then return 'Northshire',true end
                if i==2 then return 'Kobold Camp Cleanup',false,7 end
                return 'Other quest',false,99
            end
            GetQuestLogTitle=function() end
            function GetTranslation(id) if id==7 then return {Title='Vyčištění koboldího tábora'} end end
            mode='cz'; function TitleMode() return mode end
            function QuestTitle(data) return data.Title end
            function FQLearn() end
            function FQTag(_,title) return title end
            function Trace() end
            QuestLogFrame={}; QuestLogListScrollFrame={}; QUESTS_DISPLAYED=2
            FauxScrollFrame_GetOffset=function() return 1 end
            local row=Text('  [4] Kobold Camp Cleanup')
            QuestLogTitle1={Text=row,IsShown=function() return true end}
            legacyRow=row
        ''')
        start=SOURCE.index('local function EnglishQuestTexts(')
        end=SOURCE.index('-- řádky tooltipu',start)
        self.lua.execute(SOURCE[start:end]+'\nRunList=TranslateQuestList')
        self.lua.execute('''
            RunList(); assert(legacyRow.value=='  [4] Vyčištění koboldího tábora')
            RunList(); assert(legacyRow.value=='  [4] Vyčištění koboldího tábora')
            mode='en'; RunList(); assert(legacyRow.value=='  [4] Kobold Camp Cleanup')
            mode='cz'; RunList()
            legacyRow:SetText('Other quest'); QuestLogTitle1.GetID=function() return 3 end
            RunList(); assert(legacyRow.value=='Other quest')
        ''')

    def test_modern_list_translates_titles_but_leaves_objective_rows_to_quest_objectives(self):
        self.lua.execute('''
            QL={Num=function() return 0 end, Info=function() end}
            C_QuestLog={GetTitleForQuestID=function() return 'Wildmane Cleansing' end}
            function GetTranslation(id) if id==760 then return {Title='Očista Wildmane'} end end
            function TitleMode() return 'cz' end
            function QuestTitle(data) return data.Title end
            function FQLearn() end
            function FQTag(_,title) return title end
            function Trace() end
            local function Child(t) t.IsShown=function() return true end; return t end
            title=Child({questID=760,Text=Text('[10] Wildmane Cleansing')})
            objective=Child({questID=760,Dash=Text('- '),
                Text=Text('Use the Wildmane Cleansing Totem at Wildmane Water Well.')})
            QuestScrollFrame={Contents={GetChildren=function() return title, objective end}}
            objectivesRefreshed=0
            ns.RefreshQuestLogObjectives=function() objectivesRefreshed=objectivesRefreshed+1 end
        ''')
        start = SOURCE.index('local function EnglishQuestTexts(')
        end = SOURCE.index('-- řádky tooltipu', start)
        self.lua.execute(SOURCE[start:end] + '\nRunList=TranslateQuestList')
        self.lua.execute('''
            RunList()
            assert(title.Text.value=='[10] Očista Wildmane', title.Text.value)
            assert(objective.Text.value=='Use the Wildmane Cleansing Totem at Wildmane Water Well.',
                objective.Text.value)
            assert(objectivesRefreshed==1)
            RunList(); assert(title.Text.value=='[10] Očista Wildmane')
        ''')
