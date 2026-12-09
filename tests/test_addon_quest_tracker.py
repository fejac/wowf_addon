"""Exercise the live WatchFrame hook with recycled quest/title widgets."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class QuestTrackerTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            ns = { loginHooks = {} }
            WowfCZ_DB = {}
            quests = { [12] = { Title = 'Bratrstvo zlodějů' } }
            ns.Safe = function(_, fn) return fn end
            ns.IsEnabled = function() return WowfCZ_DB.enabled ~= false end
            ns.TitleMode = function() return WowfCZ_DB.titleLang or 'cz' end
            ns.GetTranslation = function(id) return quests[id] end
            ns.QuestTitle = function(data) return data.Title end
            ns.UseCzechFont = function(fs) fs.czFont = true end
            ns.RestoreFont = function(fs) fs.czFont = false end
            function Font(text)
                return { text = text, GetText = function(self) return self.text end,
                    SetText = function(self, value) self.text = value end }
            end
            title = Font('[4] Brotherhood of Thieves')
            objective = Font('0/12 Red Burlap Bandana')
            achievement = Font('Brotherhood of Thieves')
            WATCHFRAME_LINKBUTTONS = {
                {type='QUEST', index=1, startLine=1,
                 lines={{text=title}, {text=objective}}, IsShown=function() return true end},
                {type='ACHIEVEMENT', index=12, startLine=1,
                 lines={{text=achievement}}, IsShown=function() return true end},
            }
            GetQuestIndexForWatch = function(index) return index end
            GetQuestLogTitle = function()
                return 'Brotherhood of Thieves', 4, nil, 0, false, false, nil, false, 12
            end
            WatchFrame_Update = function() end
            hooks = 0
            function hooksecurefunc(name, fn)
                hooks = hooks + 1
                local old = _G[name]
                _G[name] = function(...) old(...); fn(...) end
            end
            function CreateFrame()
                return {RegisterEvent=function() end,
                        SetScript=function(self, _, fn) event = fn end}
            end
        ''')
        self.lua.execute(
            (ROOT / 'WowfCZ/QuestTracker.lua').read_text(encoding='utf-8'),
            'WowfCZ', self.lua.globals().ns,
        )
        self.lua.execute('ns.loginHooks[1][2]()')

    def test_only_title_translates_with_level_prefix_and_czech_font(self):
        self.lua.execute('''
            assert(title.text == '[4] Bratrstvo zlodějů' and title.czFont)
            assert(objective.text == '0/12 Red Burlap Bandana')
            assert(achievement.text == 'Brotherhood of Thieves')
            WatchFrame_Update(); WatchFrame_Update()
            assert(title.text == '[4] Bratrstvo zlodějů')
        ''')

    def test_language_and_master_switch_restore_original(self):
        self.lua.execute('''
            WowfCZ_DB.titleLang = 'en'; ns.RefreshQuestTracker()
            assert(title.text == '[4] Brotherhood of Thieves' and not title.czFont)
            WowfCZ_DB.titleLang = 'cz'; ns.RefreshQuestTracker()
            assert(title.text == '[4] Bratrstvo zlodějů')
            WowfCZ_DB.enabled = false; ns.RefreshQuestTracker()
            assert(title.text == '[4] Brotherhood of Thieves' and not title.czFont)
        ''')

    def test_recycled_line_without_translation_keeps_new_title(self):
        self.lua.execute('''
            title:SetText('Another quest')
            GetQuestLogTitle = function() return 'Another quest',4,nil,0,false,false,nil,false,13 end
            WatchFrame_Update()
            assert(title.text == 'Another quest' and not title.czFont)
        ''')

    def test_classic_eighth_slot_and_modern_info(self):
        self.lua.execute('''
            GetQuestLogTitle = function() return 'Brotherhood of Thieves',4,nil,false,false,nil,nil,12 end
            WatchFrame_Update()
            assert(title.text == '[4] Bratrstvo zlodějů')
            C_QuestLog = {GetInfo=function() return {title='Brotherhood of Thieves',questID=12} end}
            GetQuestLogTitle = nil
            WatchFrame_Update()
            assert(title.text == '[4] Bratrstvo zlodějů')
        ''')

    def test_lazy_load_installs_once(self):
        self.lua.execute('''
            event(); event()
            assert(hooks == 1)
        ''')


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class ObjectiveTrackerTests(unittest.TestCase):
    """Modern ObjectiveTracker: blocks keyed by questID, hooked per module."""

    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            ns = { loginHooks = {} }
            WowfCZ_DB = {}
            quests = { [13] = { Title = 'Senirova pozorování' } }
            ns.Safe = function(_, fn) return fn end
            ns.IsEnabled = function() return WowfCZ_DB.enabled ~= false end
            ns.TitleMode = function() return WowfCZ_DB.titleLang or 'cz' end
            ns.GetTranslation = function(id) return quests[id] end
            ns.QuestTitle = function(data) return data.Title end
            ns.UseCzechFont = function(fs) fs.czFont = true end
            ns.RestoreFont = function(fs) fs.czFont = false end
            ns.QuestObjectiveText = function(id, text, index)
                if WowfCZ_DB.questText ~= 'en' and text == 'Speak with Mountaineer Thalos.'
                    and id == 13 and index == 5 then
                    return 'Promluv si s Mountaineer Thalosem.'
                end
            end
            function Font(text)
                return { text = text, GetText = function(self) return self.text end,
                    SetText = function(self, value) self.text = value end }
            end
            title = Font("[5] Senir's Observations")
            objective = Font('Speak with Mountaineer Thalos.')
            other = Font('[6] Grund and Gozwin')
            C_QuestLog = {
                GetLogIndexForQuestID = function(id) return id == 13 and 5 or 6 end,
                GetTitleForQuestID = function(id)
                    return id == 13 and "Senir's Observations" or 'Grund and Gozwin'
                end,
            }
            updates = 0
            QuestObjectiveTracker = {
                usedBlocks = { ObjectiveTrackerQuestBlockTemplate = {
                    [13] = { id = 13, HeaderText = title, usedLines = { [1] = { Text = objective } } },
                    [14] = { id = 14, HeaderText = other, usedLines = {} },
                } },
                Update = function() updates = updates + 1 end,
            }
            hooks = 0
            function hooksecurefunc(target, name, fn)
                hooks = hooks + 1
                if type(target) == 'string' then
                    local old = _G[target]
                    _G[target] = function(...) old(...); name(...) end
                else
                    local old = target[name]
                    target[name] = function(...) old(...); fn(...) end
                end
            end
            function CreateFrame()
                return {RegisterEvent=function() end,
                        SetScript=function(self, _, fn) event = fn end}
            end
        ''')
        self.lua.execute(
            (ROOT / 'WowfCZ/QuestTracker.lua').read_text(encoding='utf-8'),
            'WowfCZ', self.lua.globals().ns,
        )
        self.lua.execute('ns.loginHooks[1][2]()')

    def test_translates_title_and_objectives(self):
        self.lua.execute('''
            assert(title.text == '[5] Senirova pozorování' and title.czFont)
            assert(objective.text == 'Promluv si s Mountaineer Thalosem.')
            assert(other.text == '[6] Grund and Gozwin' and not other.czFont)
        ''')

    def test_module_update_reapplies_after_redraw(self):
        self.lua.execute('''
            title:SetText("[5] Senir's Observations")
            QuestObjectiveTracker:Update()
            assert(updates == 1)
            assert(title.text == '[5] Senirova pozorování')
        ''')

    def test_settings_restore_english(self):
        self.lua.execute('''
            WowfCZ_DB.titleLang = 'en'; ns.RefreshQuestTracker()
            assert(title.text == "[5] Senir's Observations" and not title.czFont)
            assert(objective.text == 'Promluv si s Mountaineer Thalosem.')
            WowfCZ_DB.enabled = false; ns.RefreshQuestTracker()
            assert(objective.text == 'Speak with Mountaineer Thalos.')
        ''')

    def test_never_resizes_tracker_frames(self):
        self.lua.execute('''
            block = QuestObjectiveTracker.usedBlocks.ObjectiveTrackerQuestBlockTemplate[13]
            resized = 0
            for _, f in ipairs({ block, block.usedLines[1] }) do
                f.GetHeight = function() return 12 end
                f.SetHeight = function() resized = resized + 1 end
            end
            objective.GetStringHeight = function(self) return self.text:find('Promluv') and 24 or 12 end
            objective:SetText('Speak with Mountaineer Thalos.')
            ns.RefreshQuestTracker()
            assert(objective.text == 'Promluv si s Mountaineer Thalosem.')
            assert(resized == 0)
        ''')

    def test_live_set_text_translates_before_game_measures(self):
        self.lua.execute('''
            local methods = {}
            methods.GetText = function(self) return self.text end
            methods.SetText = function(self, value) self.text = value end
            methods.GetParent = function(self) return self.parent end
            local meta = { __index = methods }
            local function Live(text, parent) return setmetatable({ text = text, parent = parent }, meta) end
            ObjectiveTrackerFrame = setmetatable({}, meta)
            UIParent = { CreateFontString = function() return Live('') end }
            local block = setmetatable({ id = 13, parent = ObjectiveTrackerFrame }, meta)
            local line = setmetatable({ parent = block }, meta)
            block.HeaderText = Live('', block)
            line.Text = Live('', line)
            block.usedLines = { line }
            QuestObjectiveTracker.usedBlocks.ObjectiveTrackerQuestBlockTemplate[13] = block
            event()
            -- jako SetStringText hry: zapíše anglický text a hned měří výšku
            line.Text:SetText('Speak with Mountaineer Thalos.')
            measured = line.Text:GetText()
            block.HeaderText:SetText("[5] Senir's Observations")
            header = block.HeaderText:GetText()
            local unrelated = Live('Speak with Mountaineer Thalos.', UIParent)
            unrelated:SetText('Speak with Mountaineer Thalos.')
            other = unrelated:GetText()
        ''')
        g = self.lua.globals()
        self.assertEqual(g.measured, 'Promluv si s Mountaineer Thalosem.')
        self.assertEqual(g.header, '[5] Senirova pozorování')
        self.assertEqual(g.other, 'Speak with Mountaineer Thalos.')

    def test_lazy_load_hooks_module_once(self):
        self.lua.execute('''
            event(); event()
            assert(hooks == 1)
        ''')

    def test_unreadable_parent_does_not_break_live_hook_or_cache_a_false_match(self):
        self.lua.execute('''
            local forbiddenAttempts = 0
            local methods = {
                GetText = function(self) return self.text end,
                SetText = function(self, value) self.text = value end,
                IsForbidden = function(self) return self.forbidden end,
                GetParent = function(self)
                    if self.forbidden then forbiddenAttempts = forbiddenAttempts + 1 end
                    if self.rejectParent then error('Attempt to access forbidden object') end
                    return self.parent
                end,
            }
            local meta = { __index = methods }
            UIParent = { CreateFontString = function() return setmetatable({}, meta) end }
            ObjectiveTrackerFrame = setmetatable({}, meta)
            local block = setmetatable({ id = 13, parent = ObjectiveTrackerFrame, forbidden = true }, meta)
            local row = setmetatable({ parent = block }, meta)
            local fs = setmetatable({ parent = row }, meta)
            block.HeaderText, block.usedLines = title, { { Text = fs } }
            QuestObjectiveTracker.usedBlocks = { [13] = block }
            ns.OnQuestLogSetText = function() error('forwarded inaccessible text to quest log') end
            event()
            local english = 'Speak with Mountaineer Thalos.'
            fs:SetText(english)
            assert(fs:GetText() == english and forbiddenAttempts == 0)

            block.forbidden, row.rejectParent = false, true
            fs:SetText(english)
            assert(fs:GetText() == english)

            row.rejectParent = false
            fs:SetText(english)
            assert(fs:GetText() == 'Promluv si s Mountaineer Thalosem.')
        ''')

    def test_live_write_discards_snapshot_when_new_text_is_not_translated(self):
        self.lua.execute('''
            local methods = {
                GetText = function(self) return self.text end,
                SetText = function(self, value) self.text = value end,
                GetParent = function(self) return self.parent end,
            }
            local meta = {__index=methods}
            ObjectiveTrackerFrame = setmetatable({}, meta)
            UIParent = {CreateFontString=function() return setmetatable({}, meta) end}
            local block = setmetatable({id=13, parent=ObjectiveTrackerFrame}, meta)
            local line = setmetatable({parent=block}, meta)
            block.HeaderText = setmetatable({parent=block}, meta)
            line.Text = setmetatable({parent=line}, meta)
            block.usedLines = {line}
            QuestObjectiveTracker.usedBlocks = {[13]=block}
            event(nil, 'ADDON_LOADED')
            line.Text:SetText('Speak with Mountaineer Thalos.')
            assert(line.Text.czFont)
            -- Recycled row now belongs to a quest without a translation. Its native
            -- text happens to equal the previous Czech rendering: never restore it.
            block.id = 14
            line.Text:SetText('Promluv si s Mountaineer Thalosem.')
            assert(not line.Text.czFont)
            WowfCZ_DB.enabled = false; ns.RefreshQuestTracker()
            assert(line.Text.text == 'Promluv si s Mountaineer Thalosem.')
        ''')

    def test_tracker_switch_restores_and_stops_writing(self):
        self.lua.execute('''
            WowfCZ_DB.trackerTranslate = false; ns.RefreshQuestTracker()
            assert(title.text == "[5] Senir's Observations" and not title.czFont)
            assert(objective.text == 'Speak with Mountaineer Thalos.')
            title.czFont = nil
            QuestObjectiveTracker:Update()
            assert(title.text == "[5] Senir's Observations" and title.czFont == nil)
            WowfCZ_DB.trackerTranslate = nil; ns.RefreshQuestTracker()
            assert(title.text == '[5] Senirova pozorování')
        ''')

    def test_questie_tracker_translates_title_and_objective_on_set_text(self):
        self.lua.execute('''
            local methods = {}
            methods.GetText = function(self) return self.text end
            methods.SetText = function(self, value) self.text = value end
            methods.GetParent = function(self) return self.parent end
            local meta = { __index = methods }
            local function Live(text, parent) return setmetatable({ text = text, parent = parent }, meta) end
            UIParent = { CreateFontString = function() return Live('') end }
            Questie_BaseFrame = setmetatable({}, meta)
            local quest = { Id = 13, name = "Senir's Observations" }
            local row = setmetatable({ parent = Questie_BaseFrame, mode = 'quest', Quest = quest,
                SetMode = function() end }, meta)
            row.label = Live('', row)
            local line = setmetatable({ parent = Questie_BaseFrame, mode = 'objective', Quest = quest,
                SetMode = function() end }, meta)
            line.label = Live('', line)
            changed = 0
            ns.TrackerTextChanged = function() changed = changed + 1 end
            event()
            row.label:SetText("|cFFFFFFFF[5] Senir's Observations|r")
            line.label:SetText('Speak with Mountaineer Thalos.')
            header, objectiveText = row.label:GetText(), line.label:GetText()
            -- překreslení Blizzard sledovače nesmí řádky Questie vrátit do angličtiny
            ns.RefreshQuestTracker()
            kept = row.label:GetText()
            WowfCZ_DB.enabled = false; ns.RefreshQuestTracker()
            restored = row.label:GetText()
        ''')
        g = self.lua.globals()
        self.assertEqual(g.header, '|cFFFFFFFF[5] Senirova pozorování|r')
        self.assertEqual(g.objectiveText, 'Promluv si s Mountaineer Thalosem.')
        self.assertEqual(g.kept, '|cFFFFFFFF[5] Senirova pozorování|r')
        self.assertEqual(g.restored, "|cFFFFFFFF[5] Senir's Observations|r")
        self.assertEqual(g.changed, 2)


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class TrackerProgressTests(unittest.TestCase):
    """Real objective translator + quest-log events, without a native redraw."""

    def setUp(self):
        ObjectiveTrackerTests.setUp(self)
        self.lua.execute('''
            ns.ObjectivesCz = function() return WowfCZ_DB.questObjectives ~= 'en' end
            ns.ExpandVariables = function(text) return text end
            count = 2
            reads = 0
            GetNumQuestLeaderBoards = function(index) return index == 5 and 2 or 0 end
            GetQuestLogLeaderBoard = function(key, index)
                assert(index == 5)
                reads = reads + 1
                if key == 1 then return 'Relic: ' .. count .. '/9', 'item' end
                return 'Wolf slain: 1/3', 'monster'
            end
            block = QuestObjectiveTracker.usedBlocks.ObjectiveTrackerQuestBlockTemplate[13]
            objective:SetText('Relic: 2/9')
            second = Font('Wolf slain: 1/3')
            waypoint = Font('Find the relic')
            block.usedLines[2] = {Text=second}
            block.usedLines.Waypoint = {Text=waypoint}
            timers = {}
            C_Timer = {After=function(delay, fn)
                assert(delay == 0)
                timers[#timers + 1] = fn
            end}
            function Flush()
                local batch = timers
                timers = {}
                for _, fn in ipairs(batch) do fn() end
            end
        ''')
        self.lua.execute(
            (ROOT / 'WowfCZ/QuestObjectives.lua').read_text(encoding='utf-8'),
            'WowfCZ', self.lua.globals().ns,
        )
        self.lua.execute('ns.RefreshQuestTracker()')

    def test_progress_without_native_redraw_after_joining_party(self):
        self.lua.execute('''
            assert(objective.text == '2/9 Získat Relic')
            event(nil, 'GROUP_ROSTER_UPDATE')
            count = 8
            event(nil, 'QUEST_LOG_UPDATE')
            event(nil, 'QUEST_WATCH_UPDATE', 13)
            event(nil, 'BAG_UPDATE_DELAYED')
            local scheduled = #timers
            Flush()
            assert(objective.text == '8/9 Získat Relic', objective.text)
            assert(scheduled == 1)
            assert(second.text == '1/3 Zabít Wolf')
            assert(waypoint.text == 'Find the relic')
            assert(updates == 0) -- never call Blizzard's layout from addon code
        ''')

    def test_each_event_recovers_stale_progress(self):
        for event in ('QUEST_LOG_UPDATE', 'QUEST_WATCH_UPDATE', 'QUEST_WATCH_LIST_CHANGED',
                      'GROUP_ROSTER_UPDATE', 'PLAYER_ENTERING_WORLD',
                      'PLAYER_REGEN_ENABLED', 'BAG_UPDATE_DELAYED'):
            with self.subTest(event=event):
                self.lua.execute('count = 2; ns.RefreshQuestTracker(); count = 8')
                self.lua.globals().event(None, event)
                self.lua.execute("Flush(); assert(objective.text == '8/9 Získat Relic')")

    def test_completion_and_lost_items_can_increase_or_decrease_count(self):
        self.lua.execute('''
            for _, value in ipairs({3, 8, 9, 4, 0}) do
                count = value
                event(nil, 'QUEST_LOG_UPDATE'); Flush()
                assert(objective.text == value .. '/9 Získat Relic')
            end
            WowfCZ_DB.trackerTranslate = false; ns.RefreshQuestTracker()
            assert(objective.text == 'Relic: 0/9')
        ''')

    def test_disabled_translation_cancels_pending_writes(self):
        self.lua.execute('''
            count = 8; event(nil, 'QUEST_LOG_UPDATE')
            WowfCZ_DB.trackerTranslate = false
            ns.RefreshQuestTracker()
            objective:SetText('Relic: 7/9')
            Flush()
            assert(objective.text == 'Relic: 7/9')
            event(nil, 'QUEST_LOG_UPDATE'); assert(#timers == 0)
        ''')

    def test_objectives_in_english_still_show_current_progress(self):
        self.lua.execute('''
            WowfCZ_DB.questObjectives = 'en'
            count = 8; event(nil, 'QUEST_LOG_UPDATE'); Flush()
            assert(objective.text == 'Relic: 8/9')
            assert(not objective.czFont)
        ''')

    def test_no_objective_lookup_for_removed_quest_or_special_lines(self):
        self.lua.execute('''
            C_QuestLog.GetLogIndexForQuestID = function() return 0 end
            reads = 0
            event(nil, 'QUEST_LOG_UPDATE'); Flush()
            assert(reads == 0)
            assert(waypoint.text == 'Find the relic')
        ''')

    def test_missing_objective_data_keeps_last_count(self):
        self.lua.execute('''
            GetQuestLogLeaderBoard = function() return nil end
            event(nil, 'QUEST_LOG_UPDATE'); Flush()
            assert(objective.text == 'Relic: 2/9') -- no item type available for translation
        ''')

    def test_pending_refresh_resolves_recycled_block_again(self):
        self.lua.execute('''
            count = 8; event(nil, 'QUEST_LOG_UPDATE')
            block.id = 14
            objective:SetText('Another objective')
            Flush()
            assert(objective.text == 'Another objective')
        ''')

    def test_combat_refresh_only_updates_text_without_layout_or_protected_actions(self):
        self.lua.execute('''
            InCombatLockdown = function() return true end
            local function forbidden() error('Must not touch protected tracker layout') end
            block.SetHeight, block.SetPoint, block.Show = forbidden, forbidden, forbidden
            QuestObjectiveTracker.Update, QuestObjectiveTracker.MarkDirty = forbidden, forbidden
            for _, line in pairs(block.usedLines) do
                line.SetHeight, line.SetPoint, line.Show = forbidden, forbidden, forbidden
            end
            count = 8; event(nil, 'QUEST_LOG_UPDATE'); Flush()
            assert(objective.text == '8/9 Získat Relic')
        ''')


if __name__ == '__main__':
    unittest.main()
