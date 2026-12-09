"""Short quest objectives keep counts and follow the quest text switch in log and tracker."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class QuestObjectivesTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            ns = {loginHooks={}}
            WowfCZ_DB = {}
            ns.Safe = function(_, fn) return fn end
            ns.IsEnabled = function() return WowfCZ_DB.enabled ~= false end
            ns.QuestTextCz = function() return WowfCZ_DB.questText ~= 'en' end
            ns.ObjectivesCz = function() return (WowfCZ_DB.questObjectives or WowfCZ_DB.questText) ~= 'en' end
            ns.TitleMode = function() return WowfCZ_DB.titleLang or 'cz' end
            quests = {[12]={Title='Grund a Gozwin'},
                      [13]={Title='Senirova pozorování',Objective='Promluv si s Mountaineer Thalosem.'}}
            ns.GetTranslation = function(id) return quests[id] end
            ns.QuestTitle = function(data) return data.Title end
            ns.ExpandVariables = function(text) return text end
            ns.UseCzechFont = function(fs) fs.czFont=true end
            ns.RestoreFont = function(fs) fs.czFont=false end
            function Font(text)
                return {text=text,GetText=function(self) return self.text end,
                    SetText=function(self, text) self.text=text end}
            end
            function Row(id, text)
                return {questID=id,Text=Font(text),IsShown=function() return true end}
            end
            item = Row(12, "0/1 Gozwin's Mechanic's Log")
            kill = Row(12, '0/1 Snow Leopard Prowler slain')
            talk = Row(13, 'Speak with Mountaineer Thalos.')
            rows = {[item]=true,[kill]=true,[talk]=true}
            QuestScrollFrame = {objectiveFramePool={EnumerateActive=function() return pairs(rows) end}}
            C_QuestLog = {GetLogIndexForQuestID=function(id) return id end}
            GetNumQuestLeaderBoards = function(index) return index == 13 and 1 or 2 end
            GetQuestLogLeaderBoard = function(i, index)
                if index == 13 then return 'Speak with Mountaineer Thalos.', 'event' end
                if i == 1 then return "Gozwin's Mechanic's Log: 0/1", 'item' end
                return 'Snow Leopard Prowler slain: 0/1', 'monster'
            end
            function CreateFrame() return {RegisterEvent=function() end,SetScript=function() end} end
            function hooksecurefunc(name, fn)
                local old = _G[name]; _G[name] = function(...) old(...); fn(...) end
            end
            QuestLogQuests_Update = function() end
        ''')
        self.lua.execute((ROOT / 'WowfCZ/QuestObjectives.lua').read_text(encoding='utf-8'),
                         'WowfCZ', self.lua.globals().ns)

    def test_translates_individual_objectives_and_preserves_counts(self):
        self.lua.execute('''
            assert(ns.QuestObjectiveText(12, item.Text.text, 12) == '0/1 Získat Gozwinův mechanický deník')
            assert(ns.QuestObjectiveText(12, kill.Text.text, 12) == '0/1 Zabít sněžného levharta')
            assert(ns.QuestObjectiveText(13, talk.Text.text, 13) == 'Promluv si s Mountaineer Thalosem.')
            assert(ns.QuestObjectiveText(12, "Gozwin's Mechanic's Log: 1/1", 12)
                == '1/1 Získat Gozwinův mechanický deník')
        ''')

    def test_quest_without_objectives_translates_full_objective_row(self):
        # #130: splněný quest bez cílů (Deep Cover) - deník vypíše celý text úkolu
        self.lua.execute('''
            quests[2458] = {Title='Krytí', Objective='Dojdi k věži Venture Co.'}
            GetQuestLogQuestText = function(index)
                if index == 2458 then return 'Desc', 'Travel to the Venture Co. Tower.' end
            end
            local old = GetNumQuestLeaderBoards
            GetNumQuestLeaderBoards = function(index) if index == 2458 then return 0 end return old(index) end
            assert(ns.QuestObjectiveText(2458, 'Travel to the Venture Co. Tower.', 2458) == 'Dojdi k věži Venture Co.')
            -- jiný text (např. text splnění) se nenahrazuje překladem úkolu
            assert(not ns.QuestObjectiveText(2458, 'Return to Fizzule.', 2458))
        ''')

    def test_era_numbered_objective_rows_translate_and_restore(self):
        self.lua.execute('''
            QuestScrollFrame=nil; QuestLogFrame={}
            GetQuestLogSelection=function() return 12 end
            GetQuestLogTitle=function() return 'Quest',1,nil,false,nil,nil,nil,12 end
            QuestLogObjective1=Font("Gozwin's Mechanic's Log: 0/1")
            QuestLogObjective2=Font('Snow Leopard Prowler slain: 0/1')
            ns.RefreshQuestLogObjectives()
            assert(QuestLogObjective1.text=='0/1 Získat Gozwinův mechanický deník')
            assert(QuestLogObjective2.text=='0/1 Zabít sněžného levharta')
            WowfCZ_DB.questObjectives='en'; ns.RefreshQuestLogObjectives()
            assert(QuestLogObjective2.text=='Snow Leopard Prowler slain: 0/1')
        ''')

    def test_quest_log_follows_quest_text_switch(self):
        self.lua.execute('''
            ns.RefreshQuestLogObjectives()
            assert(item.Text.text == '0/1 Získat Gozwinův mechanický deník' and item.Text.czFont)
            assert(kill.Text.text == '0/1 Zabít sněžného levharta')
            assert(talk.Text.text == 'Promluv si s Mountaineer Thalosem.')
            WowfCZ_DB.questText='en'; ns.RefreshQuestLogObjectives()
            assert(item.Text.text == "0/1 Gozwin's Mechanic's Log" and not item.Text.czFont)
            assert(talk.Text.text == 'Speak with Mountaineer Thalos.')
            assert(not ns.QuestObjectiveText(12, kill.Text.text, 12))
        ''')

    def test_objectives_switch_is_independent_of_quest_text(self):
        self.lua.execute('''
            WowfCZ_DB.questObjectives='en'
            ns.RefreshQuestLogObjectives()
            assert(kill.Text.text == '0/1 Snow Leopard Prowler slain')
            WowfCZ_DB.questText='en'; WowfCZ_DB.questObjectives='cz'
            ns.RefreshQuestLogObjectives()
            assert(kill.Text.text == '0/1 Zabít sněžného levharta')
        ''')

    def test_wrapped_objective_continues_under_text_not_dash(self):
        self.lua.execute('''
            local function W(text) return #text * 6 end -- 6 px na bajt
            UIParent = {CreateFontString = function()
                return {Hide = function() end, SetFont = function() end,
                        SetText = function(self, t) self.t = t end,
                        GetStringWidth = function(self) return W(self.t) end}
            end}
            local fs = {GetFont = function() return "font", 12, "" end, GetWidth = function() return 230 end}
            local text = ns.HangingWrap(fs, "- 0/1 Získat Gozwinův mechanický deník")
            assert(text == "- 0/1 Získat Gozwinův mechanický\\n  deník", text)
            for line in text:gmatch("[^\\n]+") do assert(W(line) <= 228) end
            assert(ns.HangingWrap(fs, "- 0/1 Krátký cíl") == "- 0/1 Krátký cíl")
            assert(ns.HangingWrap(fs, "Promluv si s Mountaineer Thalosem a dlouhým textem") ==
                "Promluv si s Mountaineer Thalosem a dlouhým textem")
        ''')

    def test_never_resizes_or_relayouts_quest_log(self):
        self.lua.execute('''
            local resized, layouts = 0, 0
            for row in pairs(rows) do
                row.GetHeight = function() return 12 end
                row.SetHeight = function() resized = resized + 1 end
                row.Text.GetStringHeight = function(self) return #self.text > 32 and 24 or 12 end
            end
            QuestScrollFrame.Contents = {Layout=function() layouts = layouts + 1 end}
            ns.RefreshQuestLogObjectives()
            assert(item.Text.text == '0/1 Získat Gozwinův mechanický deník')
            WowfCZ_DB.questText='en'; ns.RefreshQuestLogObjectives()
            assert(resized == 0 and layouts == 0)
            assert(ns.FitHeight == nil and ns.FitQuestLog == nil and ns.RelayoutQuestLog == nil)
        ''')

    def test_live_set_text_translates_objective_before_game_measures(self):
        self.lua.execute('''
            ns.LiveTextHooked = true
            local function Live(text, parent)
                return {text=text, parent=parent, GetText=function(self) return self.text end,
                    SetText=function(self, t) self.text = t; if ns.OnQuestLogSetText then ns.OnQuestLogSetText(self) end end,
                    GetParent=function(self) return self.parent end}
            end
            local contents = {}
            QuestScrollFrame.Contents = contents
            local row = {questID=12, Dash={}, GetParent=function() return contents end,
                IsShown=function() return true end}
            row.Text = Live('', row)
            contents.GetParent = function() return QuestScrollFrame end
            -- jako QuestLogQuests_AddQuestButton: questID, SetText, hned měření
            row.Text:SetText('0/1 Snow Leopard Prowler slain')
            measured = row.Text:GetText()
            -- dodatečný průchod po překreslení text nevrací ani nepřekládá znovu
            rows = {[row]=true}
            ns.RefreshQuestLogObjectives()
            after = row.Text:GetText()
            -- vypnutí vrátí angličtinu
            WowfCZ_DB.enabled = false; ns.RefreshQuestLogObjectives()
            off = row.Text:GetText()
            -- cizí text mimo deník se nepřekládá
            local other = Live('0/1 Snow Leopard Prowler slain', {})
            WowfCZ_DB.enabled = nil
            other:SetText('0/1 Snow Leopard Prowler slain')
            foreign = other:GetText()
        ''')
        g = self.lua.globals()
        self.assertEqual(g.measured, '0/1 Zabít sněžného levharta')
        self.assertEqual(g.after, '0/1 Zabít sněžného levharta')
        self.assertEqual(g.off, '0/1 Snow Leopard Prowler slain')
        self.assertEqual(g.foreign, '0/1 Snow Leopard Prowler slain')

    def test_tracker_uses_same_translation_and_updates_title(self):
        self.lua.execute('''
            title = Font("[5] Senir's Observations")
            objective = Font('Speak with Mountaineer Thalos.')
            WATCHFRAME_LINKBUTTONS = {{type='QUEST',index=13,startLine=1,lastLine=2,
                lines={{text=title},{text=objective}},IsShown=function() return true end}}
            GetQuestIndexForWatch=function(index) return index end
            GetQuestLogTitle=function() return "Senir's Observations",5,nil,false,false,nil,nil,13 end
            WatchFrame_Update=function() end; WatchFrame_UpdateQuests=function() end
        ''')
        self.lua.execute((ROOT / 'WowfCZ/QuestTracker.lua').read_text(encoding='utf-8'),
                         'WowfCZ', self.lua.globals().ns)
        self.lua.execute('''
            ns.loginHooks[1][2]()
            assert(title.text == '[5] Senirova pozorování')
            assert(objective.text == 'Promluv si s Mountaineer Thalosem.')
            assert(talk.Text.text == 'Speak with Mountaineer Thalos.' and not talk.Text.czFont) -- deník se nepřekreslil
            WatchFrame_UpdateQuests(); WatchFrame_Update()
            assert(title.text == '[5] Senirova pozorování')
            WowfCZ_DB.titleLang='en'; ns.RefreshQuestTracker()
            assert(title.text == "[5] Senir's Observations")
            assert(objective.text == 'Promluv si s Mountaineer Thalosem.')
            WowfCZ_DB.questText='en'; ns.RefreshQuestTracker()
            assert(objective.text == 'Speak with Mountaineer Thalos.')
        ''')
