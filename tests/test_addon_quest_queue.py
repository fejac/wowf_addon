"""Quest voice buttons in the quest log and the objective trackers (Blizzard, WatchFrame, Questie).

The buttons must never write to Blizzard frames: no anchors, widths or fields on the rows or texts.
"""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

ADDON = Path(__file__).resolve().parents[1] / 'WowfCZ'

MOCKS = r'''
    ns = { loginHooks = {}, Safe = function(_, fn) return fn end, Print = function(msg) printed = msg end }
    WowfCZ_DB = {}
    enabled = true; states = {}; calls = {}; hooks = {}; timers = {}; listeners = {}
    C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
    function Flush() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end
    function InCombatLockdown() return combat == true end
    function wipe(t) for k in pairs(t) do t[k] = nil end return t end
    WowfCZVoice = {
        queue = {},
        Enabled = function() return enabled end,
        FirstClip = function(id) if id == 12 or id == 13 then return id .. '-accept' end end,
        QuestState = function(id) return states[id], states[id] == 'queued' and 2 or nil end,
        PlayQuestNow = function(id) calls[#calls + 1] = 'play ' .. id end,
        StopQuest = function(id) calls[#calls + 1] = 'stop ' .. id end,
        QueueQuest = function(id) calls[#calls + 1] = 'queue ' .. id end,
        IsPlaying = function() return false end,
        TitleFor = function(id) return 'Quest ' .. id end,
        Listen = function(fn) listeners[#listeners + 1] = fn end,
    }
    function Notify() for _, fn in ipairs(listeners) do fn() end end
    C_QuestLog = { GetLogIndexForQuestID = function(id) if id == 12 or id == 13 or id == 99 then return 1 end end }
    hooksecurefunc = function(a, b, c)
        if type(a) == 'string' then hooks[a] = b else hooks[b] = c end
    end
    UIParent = { GetRight = function() return 1000 end, GetWidth = function() return 1000 end,
        GetEffectiveScale = function() return 1 end }
    GameTooltip = { SetOwner = function() end, SetText = function(_, t) tip = { t } end,
        AddLine = function(_, t) tip[#tip + 1] = t end, Show = function() end, Hide = function() end,
        IsOwned = function() return false end }

    -- Blizzard prvky: každý zápis (kotva, šířka, text, pole) se počítá jako zásah
    touched = 0
    local Region = {}
    Region.__index = Region
    function Region:SetPoint(...) touched = touched + 1 end
    function Region:ClearAllPoints() touched = touched + 1 end
    function Region:SetWidth() touched = touched + 1 end
    function Region:SetHeight() touched = touched + 1 end
    function Region:SetText(t) touched = touched + 1; self.text = t end
    function Region:GetText() return self.text end
    function Region:GetFont() return 'Fonts\\FRIZQT__.TTF', 12, '' end
    function Region:GetWidth() return self.width or 200 end
    function Region:GetUnboundedStringWidth() return self.textWidth or 80 end
    function Region:GetStringWidth() return self.textWidth or 80 end
    function Region:GetNumLines() return self.lines or 1 end
    function Region:GetStringHeight() return 12 * (self.lines or 1) end
    function Region:GetLeft() return self.left or 100 end
    function Region:GetRight() return self.right or 400 end
    function Region:GetEffectiveScale() return 1 end
    function Region:GetParent() return self.parent end
    function Region:GetFrameLevel() return 5 end
    function Region:IsShown() return self.hidden ~= true end
    function Region:IsVisible() return self.hidden ~= true end
    function Region:IsProtected() return self.protected == true end
    function Region:Show() self.hidden = false end
    function Region:Hide() self.hidden = true end
    function Region:GetChildren() return unpack(self.children or {}) end
    function Region:GetObjectType() return self.objectType or 'Frame' end
    function BlizzardFrame(fields) return setmetatable(fields or {}, Region) end

    -- vlastní rámy addonu: kotvy si pamatují
    local Own = {}
    Own.__index = Own
    local noop = function() end
    for _, m in ipairs({ 'SetFrameLevel', 'RegisterForClicks', 'SetAllPoints', 'SetAtlas', 'SetTexture',
        'SetDesaturated', 'SetVertexColor', 'SetAlpha', 'SetLooping', 'SetFromAlpha', 'SetToAlpha',
        'SetDuration', 'Play', 'Stop', 'RegisterEvent', 'SetFont' }) do Own[m] = noop end
    function Own:GetFrameLevel() return 1 end
    function Own:CreateTexture() return setmetatable({}, Own) end
    function Own:CreateAnimationGroup() return setmetatable({}, Own) end
    function Own:CreateAnimation() return setmetatable({}, Own) end
    function Own:CreateFontString() return setmetatable({}, Own) end
    function Own:SetText(t) self.text = t end
    function Own:GetUnboundedStringWidth() return 7 * #(self.text or '') end
    function Own:IsPlaying() return false end
    function Own:SetScript(e, fn) self.scripts = self.scripts or {}; self.scripts[e] = fn end
    function Own:SetSize(w) self.size = w end
    function Own:ClearAllPoints() self.anchor = nil end
    function Own:SetPoint(...) self.anchor = { ... } end
    function Own:Show() self.shown = true end
    function Own:Hide() self.shown = false end
    function Own:IsShown() return self.shown end
    function Own:IsMouseOver() return false end
    function Own:GetCenter() return 900 end
    function Own:GetEffectiveScale() return 1 end
    created = 0
    function CreateFrame(_, _, parent)
        created = created + 1
        return setmetatable({ parent = parent, shown = true }, Own)
    end
'''


def load(lua, *files):
    for name in files:
        lua.execute((ADDON / name).read_text(encoding='utf-8'), 'WowfCZ', lua.globals().ns)


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class QuestLogButtonTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute(MOCKS)
        self.lua.execute('''
            offset = 0
            QuestLogTitle1 = BlizzardFrame(); QuestLogTitle2 = BlizzardFrame()
            QuestLogListScrollFrame = {}; QUESTS_DISPLAYED = 2
            FauxScrollFrame_GetOffset = function() return offset end
            GetQuestLogTitle = function(index)
                if index == 1 then return 'Zone',0,nil,true end
                return 'Quest',4,nil,false,false,nil,nil,index+10
            end
            QuestLog_Update = function() end
        ''')
        load(self.lua, 'QuestVoiceButton.lua', 'QuestQueue.lua')
        self.lua.execute('ns.loginHooks[1][2]()')

    def test_classic_rows_follow_scroll_offset_and_clicks(self):
        self.lua.execute('''
            assert(not ns.QuestVoiceButton.Get(QuestLogTitle1))
            local b = ns.QuestVoiceButton.Get(QuestLogTitle2)
            assert(b.shown and b.questID == 12 and b.anchor[1] == 'RIGHT' and b.anchor[2] == QuestLogTitle2)
            b.scripts.OnClick(b, 'LeftButton'); assert(calls[1] == 'play 12')
            b.scripts.OnClick(b, 'RightButton'); assert(calls[2] == 'queue 12')
            offset = 1; hooks.QuestLog_Update()
            assert(ns.QuestVoiceButton.Get(QuestLogTitle2) == b and b.questID == 13)
            offset = 2; hooks.QuestLog_Update(); assert(not b.shown)
            offset = 0; enabled = false; hooks.QuestLog_Update(); assert(not b.shown)
            assert(touched == 0)
        ''')

    def test_state_drives_click_and_tooltip(self):
        self.lua.execute('''
            local b = ns.QuestVoiceButton.Get(QuestLogTitle2)
            states[12] = 'playing'
            b.scripts.OnClick(b, 'LeftButton'); assert(calls[1] == 'stop 12')
            b.scripts.OnEnter(b); assert(tip[1] == 'Zastavit dabing')
            states[12] = 'queued'
            b.scripts.OnClick(b, 'RightButton'); assert(calls[2] == 'stop 12')
            b.scripts.OnEnter(b); assert(tip[3]:find('Ve frontě %(2%.%)'))
            states[12] = nil
            b.scripts.OnClick(b, 'LeftButton'); assert(calls[3] == 'play 12')
        ''')

    def test_modern_title_is_only_read_never_moved(self):
        self.lua.execute('''
            local row = BlizzardFrame({ questID = 12, Text = BlizzardFrame({ textWidth = 90 }),
                Check = BlizzardFrame({ right = 230 }) })
            QuestScrollFrame = { Contents = BlizzardFrame({ children = { row } }) }
            hooks.QuestLog_Update(); Flush()
            local b = ns.QuestVoiceButton.Get(row)
            assert(b.shown and b.anchor[1] == 'TOPLEFT' and b.anchor[2] == row.Text)
            assert(b.anchor[4] == 132) -- za fajfkou sledování (230 - 100 + 2)
            row.Check:Hide(); hooks.QuestLog_Update(); Flush()
            assert(b.anchor[4] == 94) -- za koncem názvu (90 + 4)
            row.questID = 99; hooks.QuestLog_Update(); Flush(); assert(not b.shown)
            row.questID = 12; row:Hide(); hooks.QuestLog_Update(); Flush(); assert(not b.shown)
            assert(touched == 0)
        ''')

    def test_title_pool_excludes_objectives_and_counts_once(self):
        self.lua.execute('''
            local title = QuestLogTitle2
            title.Text = BlizzardFrame(); title.Check = BlizzardFrame(); title.questID = 12
            local objective = BlizzardFrame({ questID = 12, Text = BlizzardFrame() })
            QuestScrollFrame = { Contents = BlizzardFrame({ children = { title, objective } }),
                titleFramePool = { EnumerateActive = function() return pairs({ [title] = true }) end } }
            local before = created
            hooks.QuestLog_Update(); hooks.QuestLog_Update(); Flush()
            assert(ns.QuestVoiceButton.Get(title).shown and not ns.QuestVoiceButton.Get(objective))
            assert(touched == 0)
        ''')

    def test_setting_hides_buttons(self):
        self.lua.execute('''
            local b = ns.QuestVoiceButton.Get(QuestLogTitle2)
            WowfCZ_DB.voiceQuestButtons = false; ns.RefreshQuestLogVoice(); assert(not b.shown)
            WowfCZ_DB.voiceQuestButtons = nil; ns.RefreshQuestLogVoice(); assert(b.shown)
        ''')


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class TrackerButtonTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute(MOCKS)
        self.lua.execute('''
            header = BlizzardFrame({ text = '[4] Brotherhood of Thieves', textWidth = 150 })
            block = BlizzardFrame({ id = 12, HeaderText = header })
            header.parent = block
            ObjectiveTrackerFrame = BlizzardFrame({ Update = function() end })
            ns.EachTrackerQuestBlock = function(fn) fn(block) end
            ns.TrackerQuestInfo = function() end
        ''')
        load(self.lua, 'QuestVoiceButton.lua', 'TrackerVoice.lua')
        self.lua.execute('ns.loginHooks[1][2](); Flush()')

    def test_objective_tracker_block_gets_button_after_title(self):
        self.lua.execute('''
            local b = ns.QuestVoiceButton.Get(block)
            assert(b and b.shown and b.parent == block and b.anchor[2] == header and b.anchor[4] == 154)
            block.id = 13; hooks.Update(); Flush(); assert(b.questID == 13)
            block.id = 77; hooks.Update(); Flush(); assert(not b.shown)
            block.id = 12; ns.TrackerTextChanged(); Flush(); assert(b.shown)
            ObjectiveTrackerFrame:Hide(); ns.TrackerTextChanged(); Flush(); assert(not b.shown)
            assert(touched == 0)
        ''')

    def test_click_reads_quest_of_recycled_block(self):
        self.lua.execute('''
            local b = ns.QuestVoiceButton.Get(block)
            block.id = 13
            b.scripts.OnClick(b, 'LeftButton'); assert(calls[1] == 'play 13')
        ''')

    def test_wrapped_title_puts_button_after_last_line_and_stays_in_row(self):
        self.lua.execute('''
            header.text = 'WANTED: Vulgara the Insatiable'; header.textWidth = 260; header.width = 120
            header.lines = 2
            hooks.Update(); Flush()
            local b = ns.QuestVoiceButton.Get(block)
            assert(b.anchor[5] < -10) -- o řádek níž
            assert(b.anchor[4] > 0 and b.anchor[4] <= 400 - 100 - b.size - 2)
        ''')

    def test_combat_defers_button_under_protected_block(self):
        self.lua.execute('''
            local other = BlizzardFrame({ id = 13, protected = true,
                HeaderText = BlizzardFrame({ text = 'Other' }) })
            ns.EachTrackerQuestBlock = function(fn) fn(block); fn(other) end
            combat = true; hooks.Update(); Flush()
            assert(not ns.QuestVoiceButton.Get(other))
            combat = false; events = nil
        ''')

    def test_questie_rows(self):
        self.lua.execute('''
            local label = BlizzardFrame({ text = '[4] Brotherhood of Thieves' })
            local row = BlizzardFrame({ label = label, SetMode = function() end, mode = 'quest',
                Quest = { Id = 12 } })
            local objective = BlizzardFrame({ label = BlizzardFrame(), SetMode = function() end,
                mode = 'objective', Quest = { Id = 12 } })
            local scroll = BlizzardFrame({ objectType = 'ScrollFrame', right = 300,
                children = { BlizzardFrame({ children = { row, objective } }) } })
            row.parent = scroll.children[1]; scroll.children[1].parent = scroll
            Questie_BaseFrame = BlizzardFrame({ children = { scroll } })
            ObjectiveTrackerFrame:Hide()
            ns.TrackerTextChanged(); Flush()
            local b = ns.QuestVoiceButton.Get(row)
            assert(b and b.shown and b.anchor[2] == label)
            assert(b.anchor[4] <= 300 - 100 - b.size - 2) -- ořez posuvného rámu
            assert(not ns.QuestVoiceButton.Get(objective))
            row.mode = 'zone'; ns.TrackerTextChanged(); Flush(); assert(not b.shown)
            assert(touched == 0)
        ''')

    def test_prehrajquest_takes_precedence_until_disabled(self):
        self.lua.execute('''
            IsAddOnLoaded = function(name) return name == 'PrehrajQuest' end
            ns.TrackerTextChanged(); Flush()
            assert(not ns.QuestVoiceButton.Get(block).shown)
            ns.loginHooks[1][2](); assert(printed:find('PrehrajQuest'))
            printed = nil; ns.loginHooks[1][2](); assert(printed == nil)
            PrehrajQuestDB = { enabled = false }
            ns.TrackerTextChanged(); Flush()
            assert(ns.QuestVoiceButton.Get(block).shown)
        ''')

    def test_text_change_schedules_one_refresh_per_frame(self):
        self.lua.execute('''
            for i = 1, 20 do ns.TrackerTextChanged() end
            assert(#timers == 1)
        ''')


if __name__ == '__main__':
    unittest.main()
