"""Veřejné API questů s reálným překladem, přehrávačem a simulovaným klientem."""
import unittest
from pathlib import Path

import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class QuestAPITests(unittest.TestCase):
    def setUp(self):
        setup = fixture.VoicePriorityTests()
        setup.setUp()
        self.lua = setup.lua
        self.lua.execute('''
            ns = {}; SlashCmdList = {}; UIParent = {}
            function UnitName() return "Thrall" end
            function UnitRace() return "Orc" end
            function UnitClass() return "Shaman" end
            function hooksecurefunc() end
            WowfCZ_QuestData = {
                [1] = {Title="Zkouška", Description="Ahoj, $N!$B$GŠel:Šla; jsi.",
                    Objective="Najdi kořist.", Progress="Už?", Reward="Díky!",
                    Objectives={["Wolf slain"]="Zabít vlka"}},
                [2] = {Title="Druhý", Description=""}
            }
        ''')
        root = Path(__file__).resolve().parents[1] / 'WowfCZ'
        for name in ('NarrationAPI.lua', 'Core.lua', 'QuestObjectives.lua'):
            self.lua.execute((root / name).read_text(encoding='utf-8'), 'WowfCZ', self.lua.globals().ns)
        self.lua.execute('API = WowfCZ.API; Q = API.Quest')

    def test_text_snapshots_and_language_choices(self):
        self.lua.execute('''
            assert(WoWF.API == API and API.GetAPIVersion() == 1 and Q.version == 1)
            assert(Q.GetFontPath() == ns.UiFontPath())
            local t = Q.GetText(1)
            assert(t.title == Q.GetTitle(1) and t.description == "Ahoj, Thrall!\\nŠel jsi.")
            assert(t.objective == "Najdi kořist." and t.progress == "Už?" and t.completion == "Díky!")
            t.title = "changed"
            assert(Q.GetTitle(1) == "Zkouška" and Q.GetText(2).description == nil)
            assert(Q.GetText(999) == nil and Q.GetTitle(999) == nil)
            WowfCZ_DB.titleLang = "en"; WowfCZ_DB.addressSex = "f"
            assert(Q.GetTitle(1) == nil and not Q.GetText(1).title)
            assert(Q.GetText(1).description == "Ahoj, Thrall!\\nŠla jsi.")
            WowfCZ_DB.questText = "en"
            assert(Q.GetText(1) == nil)
            WowfCZ_DB.titleLang = "cz"
            assert(Q.GetText(1).title and not Q.GetText(1).completion)
            WowfCZ_DB.enabled = false
            assert(not Q.GetText(1) and not Q.GetTitle(1) and not Q.GetObjective(1, "Wolf slain"))
            assert(Q.PlayNow(1, "accept"))
        ''')

    def test_objective_counts_and_original_fallback(self):
        self.lua.execute('''
            assert(Q.GetObjective(1, "- 2/7 Wolf slain") == "- 2/7 Zabít vlka")
            assert(Q.GetObjective(1, "Wolf slain: 3/7") == "3/7 Zabít vlka")
            assert(Q.GetObjective(1, "Unknown") == nil)
            C_QuestLog = {GetLogIndexForQuestID=function(id) assert(id == 1); return 42 end}
            function GetQuestLogQuestText(index) assert(index == 42); return "", "Find loot." end
            assert(Q.GetObjective(1, "Find loot.") == "Najdi kořist.")
            WowfCZ_DB.questObjectives = "en"
            assert(not Q.GetObjective(1, "Wolf slain") and Q.GetText(1).objective)
        ''')

    def test_exact_moment_queue_stop_and_state_changes(self):
        self.lua.execute('''
            local changes, owner = 0, {}
            assert(API.RegisterCallback(owner, "WOWF_QUEST_STATE_CHANGED", function()
                changes = changes + 1
            end))
            assert(Q.HasRecording(1) and not Q.HasRecording(1, "progress"))
            assert(not Q.Queue(1, "progress") and not Q.PlayNow(1, "progress"))
            assert(Q.PlayNow(1, "accept") and API.GetCurrentNarration().stage == "offer")
            assert(Q.Queue(1, "complete") and Q.Queue(1, "complete") and Q.Queue(2))
            local state, pos = Q.GetState(1, "complete")
            assert(state == "queued" and pos == 1 and #API.GetQueue() == 2)
            assert(Q.GetState(1) == "playing" and not Q.Stop(1, "progress"))
            assert(Q.Stop(1, "complete") and Q.GetState(1, "accept") == "playing")
            assert(Q.Queue(1, "complete") and Q.PlayNow(1, "accept"))
            assert(V.current == "1-accept" and changes > 0)
            local before = changes
            V.Pause()
            assert(changes > before and Q.GetState(1, "accept") == "paused")
            API.UnregisterAllCallbacks(owner)
            before = changes
            assert(Q.Stop(1, "accept") and Q.GetState(1, "complete") == "queued")
            V.Resume()
            assert(Q.GetState(2) == "playing" and Q.Stop(2) and V.current == "1-complete")
            assert(changes == before)
        ''')

    def test_reject_invalid_early_disabled_and_missing_requests(self):
        self.lua.execute('''
            function IsLoggedIn() return false end
            assert(not Q.GetText(1) and not Q.PlayNow(1) and not Q.IsVoiceEnabled())
            function IsLoggedIn() return true end
            function issecretvalue(v) return v == 2 or v == "Wolf slain" end
            assert(not Q.GetObjective(1, "Wolf slain"))
            for _, id in ipairs({"1", 0, 1.5, 2, {}, math.huge}) do
                assert(not Q.HasRecording(id) and not Q.GetText(id) and not Q.Queue(id))
            end
            assert(not Q.PlayNow(nil) and not Q.PlayNow(1, "summary") and not Q.Queue(1, false))
            WowfCZ_DB.voiceEnabled = false
            assert(not Q.IsVoiceEnabled() and Q.HasRecording(1) and not Q.PlayNow(1) and not Q.Queue(1))
            WowfCZ_DB.voiceEnabled = true
            WowfCZ_MutedQuestClips = {["1-accept"]=true}
            assert(not Q.HasRecording(1, "accept") and Q.HasRecording(1, "complete"))
            WowfCZ_VoiceData = nil
            assert(not Q.HasRecording(1) and not Q.PlayNow(1) and not Q.Queue(1))
            assert(#plays == 0 and #V.queue == 0)
        ''')
