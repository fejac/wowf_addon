"""Quest display may precede the addon's event during a followup transition."""
import unittest
import test_addon_bilingual_quests as fixture


@unittest.skipIf(fixture.fixture.LuaRuntime is None, 'Requires lupa')
class QuestTextTransitionTests(unittest.TestCase):
    def setUp(self):
        setup = fixture.BilingualQuestTests()
        setup.setUp()
        self.lua = setup.lua
        self.lua.execute('''
            questID=25
            timers={}
            C_Timer.After=function(_,fn) timers[#timers+1]=fn end
            function Flush()
                local pending=timers; timers={}
                for _,fn in ipairs(pending) do fn() end
            end
            function GetQuestID() return questID end
            function GetTitleText() return questID==25 and 'First' or 'Second' end
            function GetQuestText() return questID==25 and 'First text' or 'Second text' end
            function GetObjectiveText() return questID==25 and 'First objective' or 'Second objective' end
            WowfCZ_QuestData[26]={Title='Druhý úkol',Description='Druhý popis',Objective='Druhý cíl',Reward='Druhá odměna'}
            QUEST_TEMPLATE_DETAIL={}; QUEST_TEMPLATE_REWARD={}
            function Find(fn,wanted,seen)
                seen=seen or {}; if seen[fn] then return end; seen[fn]=true
                for i=1,200 do
                    local name,value=debug.getupvalue(fn,i); if not name then break end
                    if name==wanted then return value end
                    if type(value)=='function' then local found=Find(value,wanted,seen); if found then return found end end
                end
            end
            for _,frame in ipairs(frames) do
                if frame.events.QUEST_DETAIL then Display=assert(Find(frame.scripts.OnEvent,'OnQuestInfoDisplay')) end
            end
        ''')

    def test_native_display_before_event_uses_new_quest_not_previous_id(self):
        self.lua.execute('''
            Event('QUEST_DETAIL'); assert(QuestInfoDescriptionText.text=='Ahoj, Thrall.')
            questID=26
            QuestInfoTitleHeader:SetText('Second')
            QuestInfoDescriptionText:SetText('Second text')
            Display(QUEST_TEMPLATE_DETAIL)
            -- No stale translation before the authoritative new quest event.
            assert(QuestInfoTitleHeader.text=='Second' and QuestInfoDescriptionText.text=='Second text')
            Event('QUEST_DETAIL')
            Flush()
            assert(QuestInfoDescriptionText.text=='Druhý popis')
        ''')

    def test_followup_detail_does_not_use_still_visible_previous_reward_panel(self):
        self.lua.execute('''
            QuestFrameDetailPanel:Hide(); QuestFrameRewardPanel:Show(); Event('QUEST_COMPLETE')
            questID=26
            Event('QUEST_DETAIL') -- native panel flags have not switched yet
            assert(QuestInfoDescriptionText.text=='Druhý popis' and QuestInfoObjectivesText.text=='Druhý cíl')
            Display(QUEST_TEMPLATE_DETAIL)
            assert(QuestInfoDescriptionText.text=='Druhý popis')
        ''')

    def test_new_quest_refreshes_english_cache_for_partial_translations(self):
        self.lua.execute('''
            Event('QUEST_DETAIL')
            questID=26; WowfCZ_QuestData[26].Description=nil
            Event('QUEST_DETAIL')
            Display(QUEST_TEMPLATE_DETAIL)
            Flush()
            assert(QuestInfoDescriptionText.text=='Second text')
        ''')

    def test_old_reward_layout_cannot_cancel_new_detail_repaint(self):
        self.lua.execute('''
            Event('QUEST_COMPLETE')
            questID=26; Event('QUEST_DETAIL')
            QuestInfoDescriptionText:SetText('Second text')
            Display(QUEST_TEMPLATE_REWARD) -- delayed old panel callback
            Flush()
            assert(QuestInfoDescriptionText.text=='Druhý popis')
        ''')

    def test_log_update_with_closed_map_keeps_npc_quest_text(self):
        # Hlášení „Quest dialog se přepíše posledním vzatým questem“: QUEST_LOG_UPDATE (ve skupině velmi
        # časté) kreslil quest vybraný v deníku (= naposledy přijatý) do sdíleného QuestInfoFrame, i když
        # mapa byla zavřená - QuestMapFrame:IsShown() je true i se skrytou WorldMapFrame.
        self.lua.execute('''
            selectedID=26
            QuestMapFrame=Widget(); QuestMapFrame.DetailsFrame=Widget()
            function QuestMapFrame:IsVisible() return false end -- skrytá mapa, vlastní příznak shown zůstal
            C_QuestLog={GetSelectedQuest=function() return selectedID end,
                GetLogIndexForQuestID=function() return 1 end,
                GetTitleForQuestID=function() return 'Second' end}
            function GetQuestLogSelection() return 1 end
            function GetQuestLogTitle() return 'Second',1,nil,false,nil,nil,nil,selectedID end
            function GetQuestLogQuestText() return 'Second text', 'Second objective' end
            Event('QUEST_DETAIL'); Flush()
            assert(QuestInfoDescriptionText.text=='Ahoj, Thrall.')
            QuestFrame:Hide() -- i když hra okno NPC zrovna nehlásí jako viditelné
            Event('QUEST_LOG_UPDATE'); Flush()
            assert(QuestInfoTitleHeader.text=='Český úkol' and QuestInfoDescriptionText.text=='Ahoj, Thrall.')
            QuestFrame:Show()
            Event('QUEST_LOG_UPDATE'); Display(QUEST_TEMPLATE_DETAIL); Flush()
            assert(QuestInfoDescriptionText.text=='Ahoj, Thrall.' and QuestInfoObjectivesText.text=='Najdi knihu.')
        ''')

    def test_visible_map_still_translates_selected_log_quest(self):
        self.lua.execute('''
            QuestFrame:Hide()
            QuestMapFrame=Widget(); QuestMapFrame.DetailsFrame=Widget()
            C_QuestLog={GetSelectedQuest=function() return 26 end,
                GetLogIndexForQuestID=function() return 1 end,
                GetTitleForQuestID=function() return 'Second' end}
            function GetQuestLogSelection() return 1 end
            function GetQuestLogTitle() return 'Second',1,nil,false,nil,nil,nil,26 end
            function GetQuestLogQuestText() return 'Second text', 'Second objective' end
            Event('QUEST_LOG_UPDATE')
            assert(QuestInfoDescriptionText.text=='Druhý popis' and QuestInfoObjectivesText.text=='Druhý cíl')
        ''')

    def test_pending_old_quest_cannot_overwrite_new_unknown_quest_or_greeting(self):
        self.lua.execute('''
            Event('QUEST_COMPLETE'); questID=27
            QuestInfoDescriptionText:SetText('Unknown quest')
            Event('QUEST_DETAIL'); Flush()
            assert(QuestInfoDescriptionText.text=='Unknown quest')
            questID=25; Event('QUEST_DETAIL')
            Event('QUEST_GREETING'); QuestInfoDescriptionText:SetText('Greeting panel')
            Flush(); assert(QuestInfoDescriptionText.text=='Greeting panel')
        ''')
