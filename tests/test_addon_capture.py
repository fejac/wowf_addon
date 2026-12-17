"""Sběr originálů v addonu (Core.lua → SavedVariables). Import nahraného souboru na serveru testuje backend."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Lua regresní testy vyžadují volitelný balíček lupa")
class AddonCaptureTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            ns = {}; frames = {}; hooks = {}; messages = {}; now = 1800000000
            SlashCmdList = {}; UIParent = {}; npcGUID = nil; targetGUID = "Creature-0-1-2-3-999-1"
            function print(msg) table.insert(messages, msg) end
            function time() return now end
            function date() return "2026-10-17" end
            function GetTime() return 10 end
            function GetBuildInfo() return "1.60.1", "1", "", 16001 end
            function GetLocale() return "enUS" end
            function GetRealmName() return "Forever" end
            function UnitName(u) if u == "player" then return "Thrall" else return "Receiver" end end
            function UnitRace() return "Orc", "Orc" end
            function UnitClass() return "Warrior", "WARRIOR" end
            function UnitSex() return 2 end
            function GetRealZoneText() return "Durotar" end
            function UnitGUID(u) if u == "npc" then return npcGUID elseif u == "target" then return targetGUID end end
            function UnitExists(u) return u == "npc" and npcGUID ~= nil end
            function UnitIsPlayer() return false end
            function CreateFrame(kind, name)
                local f = { scripts = {}, events = {}, name = name }
                function f:RegisterEvent(e) self.events[e] = true end
                function f:SetScript(e, fn) self.scripts[e] = fn end
                function f:HookScript(e, fn) self.scripts[e] = fn end
                function f:SetSize() end; function f:SetPoint() end; function f:SetAlpha() end
                function f:Hide() end; function f:Show() end; function f:SetText() end
                function f:Enable() end; function f:Disable() end
                function f:GetFontString() end; function f:SetUnit() end
                function f:GetModelFileID() return modelFile or 123 end; function f:ClearModel() end
                if name then _G[name] = f end
                table.insert(frames, f); return f
            end
            function hooksecurefunc(a, b, c) hooks[type(a) == "table" and b or a] = c or b end
            function GetItemInfo(id) return "Letter" end
            C_Container = { GetContainerItemID = function() return 889 end, UseContainerItem = function() end }
            ItemTextFrame = CreateFrame("Frame")
            function ItemTextGetItem() return bookTitle or "Letter" end
            function ItemTextGetPage() return bookPage or 1 end
            function ItemTextGetText() return bookText or "Hello Thrall." end
            function GetQuestID() return 25 end
            function GetTitleText() return "A Quest" end
            function GetQuestText() return questText or "Description." end
            function GetObjectiveText() return "Objective." end
            function GetRewardText() return "Thank you!" end
            function GetProgressText() return "Not yet." end
            C_Timer = { After = function() end }
            function RunLoginHook(name)
                for _, hook in ipairs(ns.loginHooks) do if hook[1] == name then return hook[2]() end end
                error("login hook not found: " .. name)
            end
        ''')
        self.root = Path(__file__).resolve().parents[1] / "WowfCZ"
        self.load("Core.lua")

    def load(self, filename):
        self.lua.execute((self.root / filename).read_text(encoding="utf-8"), "WowfCZ", self.lua.globals().ns)

    def test_all_addon_files_parse_on_lua51(self):
        compile_lua = self.lua.eval("function(source) local fn, err = loadstring(source); assert(fn, err) end")
        for path in self.root.glob("*.lua"):
            compile_lua(path.read_text(encoding="utf-8"))

    def test_bug_report_keeps_shared_farewells_separate_by_npc(self):
        self.lua.execute('''
            WowfCZ = {API={RegisterCallback=function(_,_,fn) reportNarration=fn end}}
        ''')
        self.load("BugReport.lua")
        self.lua.execute('''
            RunLoginHook("hlášení chyb")
            for _,id in ipairs({123,456,123}) do
                reportNarration(nil,{contentType="npc_greeting",clip="g1-1-bye1",stage="bye",npcId=id})
            end
            local m=WowfCZ_DB.bugMoments
            assert(#m==2 and m[1].npc==123 and m[2].npc==456)
        ''')

    def test_speaker_capture_keeps_models_of_both_spawns_with_same_npc_id(self):
        self.lua.execute('''
            npcGUID='Creature-0-1-2-3-68-1'; modelFile=119940
            WowfCZVoice={GetNpcModelFileID=function() return modelFile end}
            ns.Capture.Speaker('npc',68)
            npcGUID='Creature-0-1-2-3-68-2'; modelFile=119563
            ns.Capture.Speaker('npc',68)
            local rec=WowfCZ_DB.capture.speakers[68]
            assert(rec.model==119940)
            assert(rec.models[119940]==2 and rec.models[119563]==2)
        ''')

    def setup_gossip_layout(self):
        self.lua.execute('''
            coreFrame = frames[#frames]; timers = {}
            C_Timer.After = function(delay, callback)
                timers[#timers + 1] = { delay = delay, callback = callback }
            end
            npcGUID = "Creature-0-1-2-3-5759-1"
            english = "I can train you in First Aid techniques."
            czech = "Můžu tě naučit techniky první pomoci. Ironie, že se jimi zabývá někdo, kdo už má smrt za sebou."
            WowfCZ_GreetingData[5759] = {
                Gossip = {{ en = english, cz = czech }},
                Options = {{ en = "Train me.", cz = "Uč mě." }}
            }
            C_GossipInfo = {
                GetText = function() return english end,
                GetOptions = function() return {{ gossipOptionID = 1, name = "Train me." }} end
            }
            local provider = { { text = english, greetingTextFrame = {} },
                { buttonType = 3, info = { gossipOptionID = 1, name = "Train me." } } }
            function provider:Enumerate() return ipairs(self) end
            local greeting = {}
            function greeting:SetText(text) self.text = text end
            function greeting:GetHeight() return math.ceil(#self.text / 40) * 15 end
            local title = { GreetingText = greeting }
            function title:GetHeight() return self.height end
            local option = {}
            local optionText = {}
            function optionText:GetText() return option.text end
            function optionText:SetText(text) option.text = text end
            function optionText:GetStringHeight() return 14 end
            function option:GetElementData() return provider[2] end
            function option:GetFontString() return optionText end
            function option:GetHeight() return 16 end
            function option:SetText(text) self.text = text end
            function option:Resize() end
            scrollBox = { updates = 0 }
            function scrollBox:GetDataProvider() return self.provider end
            function scrollBox:EnumerateFrames() return ipairs({ title, option }) end
            function scrollBox:SetDataProvider(data, retainPosition)
                self.provider = data
                self.updates = self.updates + 1
                self.retainPosition = retainPosition
                -- Stejně jako Blizzard: výška i inicializace se berou z dat.
                greeting:SetText(data[1].text)
                title.height = greeting:GetHeight()
                option.top = title.height + 32
                option:SetText(data[2].info.name)
            end
            GossipFrame = { GreetingPanel = { ScrollBox = scrollBox } }
            scrollBox:SetDataProvider(provider, true)
            originalTop = option.top
            gossipGreeting, gossipOption, gossipProvider = greeting, option, provider
            function FlushGossipTimers()
                local pending = timers; timers = {}
                for _, timer in ipairs(pending) do timer.callback() end
            end
            function FindUpvalue(fn, wanted, seen)
                seen = seen or {}
                if seen[fn] then return end
                seen[fn] = true
                for i = 1, 200 do
                    local name, value = debug.getupvalue(fn, i)
                    if not name then break end
                    if name == wanted then return value end
                    if type(value) == "function" then
                        local found = FindUpvalue(value, wanted, seen)
                        if found then return found end
                    end
                end
            end
        ''')

    def test_long_gossip_translation_moves_train_option_below_text_and_toggles_back(self):
        self.setup_gossip_layout()
        self.lua.execute('''
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            FlushGossipTimers()
            assert(gossipGreeting.text == czech)
            assert(gossipOption.top > originalTop)
            assert(gossipOption.top > gossipGreeting:GetHeight())
            assert(gossipOption.text == "Uč mě.")
            assert(gossipProvider[2].info.name == "Train me.")
            assert(scrollBox.retainPosition)
            local toggle = assert(FindUpvalue(coreFrame.scripts.OnEvent, "ToggleGossipTranslation"))
            toggle()
            assert(gossipGreeting.text == english and gossipOption.text == "Train me.")
            assert(gossipOption.top == originalTop)
            toggle()
            assert(gossipGreeting.text == czech and gossipOption.text == "Uč mě.")
            assert(gossipOption.top > originalTop)
        ''')

    def test_gossip_created_after_event_is_translated_before_options(self):
        self.setup_gossip_layout()
        self.lua.execute('''
            scrollBox.provider = nil
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            scrollBox:SetDataProvider(gossipProvider, true)
            FlushGossipTimers()
            assert(gossipProvider[1].text == czech and gossipGreeting.text == czech)
            assert(gossipOption.top > originalTop and gossipOption.text == "Uč mě.")
        ''')

    def test_deferred_gossip_translation_does_not_change_next_npc(self):
        self.setup_gossip_layout()
        self.lua.execute('''
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            coreFrame.scripts.OnEvent(nil, "GOSSIP_CLOSED")
            npcGUID = "Creature-0-1-2-3-99-1"
            english = "Another NPC."
            gossipProvider[1].text = english
            scrollBox:SetDataProvider(gossipProvider, true)
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            FlushGossipTimers()
            assert(gossipGreeting.text == "Another NPC.")
            assert(gossipOption.text == "Uč mě.") -- sdílený překlad stejné volby
        ''')

    def test_experimental_settings_follow_bundled_data(self):
        for ui, spell, name in ((False, False, "Písmo"), (True, False, "Rozhraní a písmo"),
                                (False, True, "Kouzla a písmo"), (True, True, "Rozhraní a kouzla")):
            with self.subTest(ui=ui, spell=spell):
                self.setUp()
                self.lua.globals().withUI = ui
                self.lua.globals().withSpells = spell
                self.lua.globals().expectedName = name
                self.lua.execute('''
                    WowfCZ_UIData = withUI and { ERR_INV_FULL = "Plno" } or {}
                    WowfCZ_SpellData = withSpells and { [1] = { n = "Kouzlo" } } or {}
                    WowfCZ_DB.uiLabels, WowfCZ_DB.spellDesc = true, true
                    local function find(fn, wanted, seen)
                        seen = seen or {}
                        if seen[fn] then return end
                        seen[fn] = true
                        for i = 1, 200 do
                            local name, value = debug.getupvalue(fn, i)
                            if not name then break end
                            if name == wanted then return value, fn, i end
                            if type(value) == "function" then
                                local found, parent, index = find(value, wanted, seen)
                                if found then return found, parent, index end
                            end
                        end
                    end
                    local event = frames[#frames].scripts.OnEvent
                    local build = assert(find(event, "BuildInterfacePage"))
                    local _, parent, index = find(build, "NewPage")
                    checks = {}; headers = {}; choices = 0
                    debug.setupvalue(parent, index, function(_, title)
                        pageTitle = title
                        return {
                            Header = function(_, text) headers[text] = true end,
                            Check = function(_, text) checks[text] = true end,
                            Choice = function() choices = choices + 1 end,
                            Done = function() end,
                            Buttons = function() end,
                            Note = function() return { SetText = function() end } end
                        }
                    end)
                    build({})
                    assert((checks["Chybové a systémové hlášky česky"] == true) == withUI)
                    assert((checks["Popisky rozhraní česky (experimentální)"] == true) == withUI)
                    assert((checks["Názvy česky"] == true) == withSpells)
                    assert((checks["Popisy česky"] == true) == withSpells)
                    assert(choices == 2 and headers["Písmo (česká diakritika)"])
                    assert(find(build, "InterfacePageName")() == expectedName)
                    local web = assert(find(event, "BuildWebPage"))
                    web(CreateFrame("Frame"))
                    assert((checks["Zapisovat nepřeložené popisy kouzel"] == true) == withSpells)
                ''')
                self.lua.execute('SlashCmdList.WOWFCZ("help")')
                help_text = "\n".join(self.lua.globals().messages.values())
                self.assertEqual("/wowf spell on|off" in help_text, spell)
                self.assertEqual("/wowf ui on|off" in help_text, ui)

    def setup_dialog_audio(self):
        self.lua.execute('''
            coreFrame = frames[#frames]; played = {}; stopped = {}; timers = {}; dialogText = "Hello Thrall."
            npcGUID = "Creature-0-1-2-3-12-1"
            function wipe(t) for k in pairs(t) do t[k] = nil end end
            function strsplit(separator, text)
                local parts = {}
                for part in text:gmatch("[^" .. separator .. "]+") do parts[#parts + 1] = part end
                return unpack(parts)
            end
            function PlaySoundFile(path) played[#played + 1] = path; return true, #played end
            function StopSound(handle) stopped[#stopped + 1] = handle end
            function GetGossipText() return dialogText end
            function GetGreetingText() return "Choose a quest." end
            C_Timer.NewTimer = function(delay, callback)
                local timer = { delay = delay, callback = callback, Cancel = function(self) self.cancelled = true end }
                timers[#timers + 1] = timer
                return timer
            end
            WowfCZ_VoiceData = {
                ["n12-gossip"] = { 3, "Receiver" }, ["n12-gossip2"] = { 4, "Receiver" },
                ["f-n12-gossip2"] = { 4, "Receiver" }, ["n12-greeting"] = { 2, "Receiver" },
                ["g1-1-greet1"] = { 1, "Receiver" }
            }
            WowfCZ_GreetingData[12] = {
                QuestGreeting = { en = "Choose a quest.", cz = "Vyber si úkol.", field = "greeting" },
                Gossip = {
                    { en = "Hello $N.", cz = "Ahoj.", field = "gossip" },
                    { en = "More information.", cz = "Další informace.", field = "gossip2" }
                }
            }
        ''')
        self.load("Voice.lua")
        self.lua.execute('''
            function Speaking() local s = WowfCZVoice.npcSpeech; return s and s.info.clip end
        ''')

    def setup_volume_audio(self):
        self.lua.execute('''
            cvars = { Sound_DialogVolume = "0.80", Sound_MasterVolume = "1", Sound_EnableDialog = "1" }
            function GetCVar(name) return cvars[name] or "1" end
            function SetCVar(name, value) cvars[name] = value end
        ''')
        self.setup_dialog_audio()
        self.lua.execute('''
            WowfCZ_VoiceData["25-accept"] = { 5, "Receiver" }
            WowfCZ_VoiceData["26-accept"] = { 5, "Receiver" }
            local play = PlaySoundFile
            function PlaySoundFile(path)
                if tonumber(cvars.Sound_DialogVolume) == 0 then return false end
                return play(path)
            end
        ''')

    def test_unmuting_restarts_current_sound_and_preserves_quest_queue(self):
        self.setup_volume_audio()
        self.lua.execute('''
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 25)
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 26)
            WowfCZVoice.SetChannelVolume("Sound_DialogVolume", 0)
            WowfCZVoice.SetChannelVolume("Sound_DialogVolume", 0.5)
            assert(cvars.Sound_DialogVolume == "0.50")
            assert(#played == 2 and #stopped == 1 and stopped[1] == 1)
            assert(timers[1].cancelled)
            assert(WowfCZVoice.current == "25-accept" and WowfCZVoice.queue[1] == "26-accept")
            WowfCZVoice.SetChannelVolume("Sound_DialogVolume", 0.6)
            assert(#played == 2) -- běžná změna hlasitosti nahrávku nerestartuje
        ''')

    def test_unmuting_retries_sound_that_could_not_start_at_zero(self):
        self.setup_volume_audio()
        self.lua.execute('''
            cvars.Sound_DialogVolume = "0"
            playerShown = false
            WowfCZVoice.ShowPlayer = function() playerShown = true end
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 25)
            assert(WowfCZVoice.current == nil and #played == 0)
            assert(WowfCZVoice.last.clip == "25-accept" and playerShown)
            assert(not WowfCZVoice.warned["25-accept"])
            WowfCZVoice.SetChannelVolume("Sound_DialogVolume", 0.5)
            assert(WowfCZVoice.current == "25-accept" and #played == 1)
            assert(WowfCZVoice.mutedPlayback == nil)
        ''')

    def test_stop_cancels_pending_muted_playback(self):
        self.setup_volume_audio()
        self.lua.execute('''
            cvars.Sound_DialogVolume = "0"
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 25)
            WowfCZVoice.Stop()
            WowfCZVoice.SetChannelVolume("Sound_DialogVolume", 0.5)
            assert(WowfCZVoice.current == nil and #played == 0)
        ''')

    def test_closing_dialog_cancels_pending_muted_playback(self):
        self.setup_volume_audio()
        self.lua.execute('''
            cvars.Sound_DialogVolume = "0"
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            coreFrame.scripts.OnEvent(nil, "GOSSIP_CLOSED")
            WowfCZVoice.SetChannelVolume("Sound_DialogVolume", 0.5)
            assert(WowfCZVoice.current == nil and #played == 0)
        ''')

    def test_unmuting_npc_speech_restores_volume_after_playback(self):
        self.setup_volume_audio()
        self.lua.execute('''
            WowfCZ_VoiceData["n12-say1"] = { 5, "Receiver" }
            WowfCZVoice.Say(12, 1, "Receiver")
            WowfCZVoice.SetChannelVolume("Sound_DialogVolume", 0)
            WowfCZVoice.SetChannelVolume("Sound_DialogVolume", 0.5)
            assert(#played == 2 and tonumber(cvars.Sound_DialogVolume) == 0.3)
            assert(WowfCZVoice.ChannelVolume("Sound_DialogVolume") == 0.5)
            WowfCZVoice.Stop()
            assert(cvars.Sound_DialogVolume == "0.50" and WowfCZ_DB.voiceSayDuck == nil)
        ''')

    def test_npc_dialog_matches_text_and_changes_page(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            assert(Speaking() == "n12-gossip")
            assert(WowfCZVoice.npcSpeech.info.text == "Ahoj.")
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            assert(#played == 1)
            ns.Gossip.via = "More"; dialogText = "More information."
            function UnitSex() return 3 end
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            assert(Speaking() == "f-n12-gossip2")
            ns.Gossip.via = "Unknown"; dialogText = "Unrecorded text."
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            assert(Speaking() == nil)
        ''')
        self.assertEqual(len(self.lua.globals().played), 2)

    def test_npc_dialog_skips_greeting_and_closes(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            WowfCZ_GreetData = { npc = { [12] = "1-1" }, sets = { ["1-1"] = { greet = { 1 } } } }
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            assert(Speaking() == "n12-gossip")
            assert(#played == 1 and #WowfCZVoice.queue == 0)
            coreFrame.scripts.OnEvent(nil, "GOSSIP_CLOSED")
            assert(Speaking() == nil and #WowfCZVoice.queue == 0)
        ''')

    def test_npc_dialog_interrupts_greeting_and_discards_queued_greetings(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            WowfCZVoice.Play("g1-1-greet1", true, true)
            WowfCZVoice.queue[1] = "g1-1-greet1"
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            assert(Speaking() == "n12-gossip" and #played == 2)
            assert(timers[1].cancelled and #WowfCZVoice.queue == 0)
            assert(#timers == 2 and timers[2].delay == 3.3)
        ''')

    def test_pause_between_queued_quests_is_preserved(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            WowfCZ_VoiceData["25-accept"] = { 5, "Receiver" }
            WowfCZ_VoiceData["26-accept"] = { 5, "Receiver" }
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 25)
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 26)
            timers[1].callback()
            assert(WowfCZVoice.current == nil and #played == 1)
            assert(timers[2].delay == 1.5)
            timers[2].callback()
            assert(WowfCZVoice.current == "26-accept" and #played == 2)
        ''')

    def test_quest_interrupts_greeting_and_removes_queued_dialog(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            WowfCZ_VoiceData["25-accept"] = { 5, "Receiver" }
            WowfCZVoice.Play("g1-1-greet1", true, true)
            WowfCZVoice.dialogInfo["n12-gossip"] = { title = "Receiver", text = "Ahoj." }
            WowfCZVoice.dialogClip = "n12-gossip"
            WowfCZVoice.queue[1] = "n12-gossip"
            assert(WowfCZVoice.queue[1] == "n12-gossip")
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 25)
            assert(WowfCZVoice.current == "25-accept")
            assert(#WowfCZVoice.queue == 0 and WowfCZVoice.dialogClip == nil)
        ''')

    def test_quest_interrupts_dialog_but_keeps_other_quest_priority(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            WowfCZ_VoiceData["25-accept"] = { 5, "Receiver" }
            WowfCZ_VoiceData["26-accept"] = { 5, "Receiver" }
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            assert(Speaking() == "n12-gossip")
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 25)
            assert(WowfCZVoice.current == "25-accept")
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 26)
            assert(WowfCZVoice.current == "25-accept" and WowfCZVoice.queue[1] == "26-accept")
        ''')

    def test_quest_menu_reads_dialog_without_greeting_on_all_clients(self):
        for api in (
            'C_GossipInfo = { GetAvailableQuests = function() return {{ questID = 25 }} end }',
            'C_GossipInfo = { GetActiveQuests = function() return {{ questID = 25 }} end }',
            'function GetNumGossipAvailableQuests() return 1 end',
            'function GetNumGossipActiveQuests() return 1 end',
            'function GetNumAvailableQuests() return 1 end',
            'function GetNumActiveQuests() return 1 end',
        ):
            with self.subTest(api=api):
                self.setUp()
                self.setup_dialog_audio()
                self.lua.execute(api)
                event = "QUEST_GREETING" if "GetNumAvailableQuests" in api or "GetNumActiveQuests" in api else "GOSSIP_SHOW"
                self.lua.execute('''
                    WowfCZVoice.Greet = function(_, _, silent) assert(silent) end
                    WowfCZVoice.Play("g1-1-greet1", true, true)
                ''')
                self.lua.globals().coreFrame.scripts.OnEvent(None, event)
                expected_clip = "n12-greeting" if event == "QUEST_GREETING" else "n12-gossip"
                self.assertEqual(self.lua.eval('Speaking()'), expected_clip)
                self.lua.execute('assert(#WowfCZVoice.queue == 0)')

    def test_greeting_only_without_dialog_audio_and_quests(self):
        for has_quests in (False, True):
            with self.subTest(has_quests=has_quests):
                self.setUp()
                self.setup_dialog_audio()
                self.lua.execute('''
                    WowfCZ_GreetData = { npc = { [12] = "1-1" }, sets = { ["1-1"] = { greet = { 1 } } } }
                    WowfCZ_VoiceData["n12-gossip"] = nil
                ''')
                if has_quests:
                    self.lua.execute('function GetNumGossipAvailableQuests() return 1 end')
                self.lua.execute('coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")')
                self.assertEqual(self.lua.eval('Speaking()'), None if has_quests else "g1-1-greet1")

    def test_quest_menu_without_dialog_audio_interrupts_greeting(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            WowfCZ_VoiceData["n12-gossip"] = nil
            function GetNumGossipAvailableQuests() return 1 end
            WowfCZVoice.Play("g1-1-greet1", true, true)
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            assert(WowfCZVoice.current == nil and #WowfCZVoice.queue == 0)
        ''')

    def test_quest_without_audio_still_skips_npc_intro(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            WowfCZVoice.Greet = function(_, _, silent) assert(silent) end
            WowfCZVoice.OnQuestEvent("QUEST_DETAIL", 25)
            assert(WowfCZVoice.current == nil and #WowfCZVoice.queue == 0)
        ''')

    def test_quest_greeting_dialog_and_disabled_autoplay(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            coreFrame.scripts.OnEvent(nil, "QUEST_GREETING")
            assert(Speaking() == "n12-greeting")
            coreFrame.scripts.OnEvent(nil, "QUEST_FINISHED")
            assert(Speaking() == nil)
            WowfCZ_DB.voiceAutoPlay = false
            coreFrame.scripts.OnEvent(nil, "GOSSIP_SHOW")
            assert(Speaking() == nil)
        ''')

    def test_greetings_follow_model_of_each_guard_with_same_npc_id(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            WowfCZ_GreetData = { npc = {}, sets = {
                ["1-1"] = { greet = { 1 } }, ["2-1"] = { greet = { 1 } }
            }, models = {
                [100] = { set = 1, voices = { 1 } }, [200] = { set = 1, voices = { 2 } }
            } }
            WowfCZ_VoiceData["g2-1-greet1"] = { 1, "Guard" }
            modelFile = 100
            WowfCZVoice.Greet("greet")
            assert((WowfCZVoice.npcSpeech and WowfCZVoice.npcSpeech.info.clip) == "g1-1-greet1")
            WowfCZVoice.Stop()
            npcGUID = "Creature-0-1-2-3-12-2"; modelFile = 200
            WowfCZVoice.Greet("greet")
            assert((WowfCZVoice.npcSpeech and WowfCZVoice.npcSpeech.info.clip) == "g2-1-greet1")
        ''')

    def test_fixed_guard_voice_is_only_used_for_matching_npc_sex(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            local sex = 2
            function UnitSex(unit) return unit == "player" and 2 or sex end
            WowfCZ_GreetData = { npc = { [12] = "1-1" }, npcSex = { [12] = 2 }, sets = {
                ["1-1"] = { greet = { 1 } }, ["2-1"] = { greet = { 1 } }
            }, models = { [200] = { set = 1, voices = { 2 } } } }
            WowfCZ_VoiceData["g2-1-greet1"] = { 1, "Guard" }
            WowfCZVoice.Greet("greet")
            assert((WowfCZVoice.npcSpeech and WowfCZVoice.npcSpeech.info.clip) == "g1-1-greet1")
            WowfCZVoice.Stop()
            sex = 3; npcGUID = "Creature-0-1-2-3-12-2"; modelFile = 200
            WowfCZVoice.Greet("greet")
            assert((WowfCZVoice.npcSpeech and WowfCZVoice.npcSpeech.info.clip) == "g2-1-greet1")
            WowfCZVoice.Stop()
            WowfCZVoice.Greet("greet")
            assert(not WowfCZVoice.npcSpeech) -- stejná stráž má pořád cooldown
        ''')

    def test_new_guard_model_is_cleared_once_while_loading(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            WowfCZ_GreetData = { npc = {}, sets = { ["1-1"] = { greet = { 1 } } },
                models = { [100] = { set = 1, voices = { 1 } } } }
            local makeFrame = CreateFrame
            clears = 0
            function CreateFrame(kind, name, ...)
                local frame = makeFrame(kind, name, ...)
                if kind == "PlayerModel" then
                    function frame:ClearModel() clears = clears + 1; modelFile = 0 end
                end
                return frame
            end
            modelFile = 100
            WowfCZVoice.Greet("greet")
            assert(not WowfCZVoice.npcSpeech and clears == 1)
            modelFile = 100
            WowfCZVoice.Greet("greet")
            assert((WowfCZVoice.npcSpeech and WowfCZVoice.npcSpeech.info.clip) == "g1-1-greet1" and clears == 1)
        ''')

    def test_female_model_overrides_male_template_and_unit_sex(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            function UnitSex() return 2 end -- male template, actual female body
            WowfCZ_GreetData = { npc = { [12] = "1-1", [99] = "2-1" },
                npcSex = { [12] = 2, [99] = 3 }, sets = {
                    ["1-1"] = { greet = {1} }, ["2-1"] = { greet = {1} }
                }, models = { [200] = { set = 1, voices = {2} },
                              [100] = { set = 1, voices = {1} } } }
            WowfCZ_VoiceData["g2-1-greet1"] = {1, "Guard"}
            modelFile = 200
            WowfCZVoice.Greet("greet")
            assert((WowfCZVoice.npcSpeech and WowfCZVoice.npcSpeech.info.clip) == "g2-1-greet1")
            WowfCZVoice.Stop()
            npcGUID = "Creature-0-1-2-3-12-2"; modelFile = 100
            WowfCZVoice.Greet("greet")
            assert((WowfCZVoice.npcSpeech and WowfCZVoice.npcSpeech.info.clip) == "g1-1-greet1")
        ''')

    def test_fixed_voice_waits_for_model_and_explicit_model_gender_wins(self):
        self.setup_dialog_audio()
        self.lua.execute('''
            function UnitSex() return 2 end
            WowfCZ_GreetData = { npc = { [12] = "1-1" }, npcSex = { [12] = 2 },
                modelSex = { [200] = 3 }, sets = {
                    ["1-1"] = { greet = {1} }, ["2-1"] = { greet = {1} }
                }, models = { [200] = { set = 1, voices = {2} } } }
            WowfCZ_VoiceData["g2-1-greet1"] = {1, "Guard"}
            modelFile = 0
            WowfCZVoice.Greet("greet")
            assert(not WowfCZVoice.npcSpeech)
            modelFile = 200
            WowfCZVoice.Greet("greet")
            assert((WowfCZVoice.npcSpeech and WowfCZVoice.npcSpeech.info.clip) == "g2-1-greet1")
        ''')

    def test_quest_without_npc_does_not_use_target(self):
        self.lua.execute('frames[#frames].scripts.OnEvent(nil, "QUEST_DETAIL")')
        rec = self.lua.globals().WowfCZ_DB.capture.quests[25]
        self.assertIsNone(rec.giverID)
        self.assertEqual(rec.description, "Description.")
        self.lua.execute('now = now + 1; questText = "Changed."; frames[#frames].scripts.OnEvent(nil, "QUEST_DETAIL")')
        self.assertEqual(rec.description, "Changed.")
        self.assertEqual(rec.at.description, 1800000001)

    def test_quest_from_item_has_no_giver(self):
        """Quest z předmětu: jednotka "npc" je mob, ze kterého hráč předmět vybral - ten zadání neříká."""
        self.lua.execute('npcGUID = "Creature-0-1-2-3-3284-1"; '
                         'frames[#frames].scripts.OnEvent(nil, "QUEST_DETAIL", 11668)')
        rec = self.lua.globals().WowfCZ_DB.capture.quests[25]
        self.assertIsNone(rec.giverID)
        self.assertIsNone(rec.npcID)
        self.assertEqual(rec.description, "Description.")
        self.lua.execute('frames[#frames].scripts.OnEvent(nil, "QUEST_DETAIL", 0)')
        self.assertEqual(rec.giverID, 3284)  # 0 = quest od NPC

    def test_object_is_not_an_npc(self):
        self.lua.execute('npcGUID = "GameObject-0-1-2-3-179706-1"; frames[#frames].scripts.OnEvent(nil, "QUEST_COMPLETE")')
        self.assertIsNone(self.lua.globals().WowfCZ_DB.capture.quests[25].enderID)

    def test_bag_book_id_and_multiple_pages(self):
        self.load("Books.lua")
        self.lua.execute('''
            WowfCZ_BookData[889] = { e = "Different title", p = {} }
            RunLoginHook("okno knih")
            hooks.UseContainerItem(0, 1)
            ItemTextFrame.scripts.OnEvent(nil, "ITEM_TEXT_BEGIN")
            ItemTextFrame.scripts.OnEvent(nil, "ITEM_TEXT_READY")
            bookPage = 2; bookText = "The end."
            ItemTextFrame.scripts.OnEvent(nil, "ITEM_TEXT_READY")
            ns.slash.book()
        ''')
        rec = self.lua.globals().WowfCZ_DB.capture.books[889]
        self.assertEqual((rec.page1, rec.page2), ("Hello Thrall.", "The end."))
        self.assertEqual(rec.who.page1, "Thrall-Forever")
        self.assertIn("ID 889", self.lua.globals().messages[1])

    def test_unknown_book_preserved_and_capture_off(self):
        self.load("Books.lua")
        self.lua.execute('''
            RunLoginHook("okno knih")
            ItemTextFrame.scripts.OnEvent(nil, "ITEM_TEXT_BEGIN")
            ItemTextFrame.scripts.OnEvent(nil, "ITEM_TEXT_READY")
        ''')
        books = self.lua.globals().WowfCZ_DB.capture.books
        key = next(iter(books))
        self.assertTrue(key.startswith("unknown:Letter:"))
        self.assertEqual(books[key].page1, "Hello Thrall.")
        self.lua.execute('WowfCZ_DB.captureEnabled = false; bookPage = 2; ItemTextFrame.scripts.OnEvent(nil, "ITEM_TEXT_READY")')
        self.assertIsNone(books[key].page2)

    def test_object_book_keeps_negative_id(self):
        self.load("Books.lua")
        self.lua.execute('''
            RunLoginHook("okno knih")
            npcGUID = "GameObject-0-1-2-3-179706-1"
            ItemTextFrame.scripts.OnEvent(nil, "ITEM_TEXT_READY")
        ''')
        self.assertEqual(self.lua.globals().WowfCZ_DB.capture.books[-179706].page1, "Hello Thrall.")

    def test_speech_retries_incomplete_speaker_on_duplicate(self):
        self.load("NpcSpeech.lua")
        self.lua.execute('''
            npcGUID = "Creature-0-1-2-3-12-1"
            function UnitExists(u) return u == "target" end
            targetGUID = npcGUID
            speechHandler = frames[#frames].scripts.OnEvent
            modelFile = 0
            speechHandler(nil, "CHAT_MSG_MONSTER_SAY", "Hello Thrall.", "Receiver",
                nil,nil,nil,nil,nil,nil,nil,nil,nil,npcGUID)
            assert(ns.Capture.DB().speakers[12].model == nil)
            modelFile = 123
            speechHandler(nil, "CHAT_MSG_MONSTER_SAY", "Hello Thrall.", "Receiver",
                nil,nil,nil,nil,nil,nil,nil,nil,nil,npcGUID)
        ''')
        speaker = self.lua.globals().WowfCZ_DB.capture.speakers[12]
        self.assertEqual((speaker.sex, speaker.model), (2, 123))
        self.assertEqual(len(self.lua.globals().WowfCZ_DB.capture.npcs[12].says), 1)

    def test_escort_party_speech_captures_new_npc_without_message_guid(self):
        self.load("NpcSpeech.lua")
        self.lua.execute('''
            local originalName = UnitName
            function UnitExists(unit) return unit == "target" end
            function UnitName(unit)
                if unit == "target" then return "Bareth Dawnstone" end
                return originalName(unit)
            end
            local originalGuid = UnitGUID
            function UnitGUID(unit)
                if unit == "target" then return "Creature-0-1-2-3-275954-1" end
                return originalGuid(unit)
            end
            local speech = frames[#frames]
            assert(speech.events.CHAT_MSG_MONSTER_PARTY)
            speech.scripts.OnEvent(nil, "CHAT_MSG_MONSTER_PARTY", "Follow me.", "Bareth Dawnstone", "Universal")
            local record = ns.Capture.DB().npcs[275954]
            assert(record and record.says[1].t == "Follow me." and record.says[1].type == "say")
        ''')

    def setup_unseen_speech(self):
        self.load("NpcSpeech.lua")
        self.lua.execute('''
            shown = {}  -- jednotka -> { name, guid }; nic není vidět, dokud test neřekne
            function UnitExists(unit) return shown[unit] ~= nil end
            function UnitName(unit)
                if unit == "player" then return "Thrall" end
                return shown[unit] and shown[unit].name
            end
            function UnitGUID(unit) return shown[unit] and shown[unit].guid end
            for _, f in ipairs(frames) do
                if f.events.PLAYER_TARGET_CHANGED then seenFrame = f end
                if f.events.CHAT_MSG_MONSTER_PARTY then speechFrame = f end
            end
            function Speak(text, sender, language)
                speechFrame.scripts.OnEvent(nil, "CHAT_MSG_MONSTER_PARTY", text, sender, language or "Universal")
            end
        ''')

    def test_escort_speech_out_of_sight_uses_npc_seen_earlier(self):
        self.setup_unseen_speech()
        self.lua.execute('''
            -- quest si hráč vzal v okně rozhovoru: NPC tehdy addon viděl s GUID
            shown.npc = { name = "Bareth Dawnstone", guid = "Creature-0-1-2-3-275954-1" }
            seenFrame.scripts.OnEvent(nil, "QUEST_DETAIL")
            shown.npc = nil
            Speak("Follow me.", "Bareth Dawnstone")
            local record = ns.Capture.DB().npcs[275954]
            assert(record and record.says[1].t == "Follow me.")
            assert(ns.Capture.DB().npcs["name:Bareth Dawnstone"] == nil)
        ''')

    def test_unresolved_speech_is_kept_under_npc_name(self):
        self.setup_unseen_speech()
        self.lua.execute('''
            -- dvě různá NPC stejného jména: podle paměti se nepřiřazuje
            shown.target = { name = "Deathguard", guid = "Creature-0-1-2-3-100-1" }
            seenFrame.scripts.OnEvent(nil, "PLAYER_TARGET_CHANGED")
            shown.target = nil
            shown.nameplate3 = { name = "Deathguard", guid = "Creature-0-1-2-3-101-1" }
            seenFrame.scripts.OnEvent(nil, "NAME_PLATE_UNIT_ADDED", "nameplate3")
            shown.nameplate3 = nil
            Speak("Stay close.", "Deathguard")
            Speak("Nobody saw me.", "Unseen Wanderer")
            function GetNumLanguages() return 1 end
            function GetLanguageByIndex() return "Orcish" end
            Speak("Garbled common words.", "Unseen Wanderer", "Common")  -- jazyk, který postava neumí, se nezachytí
            local npcs = ns.Capture.DB().npcs
            assert(npcs[100] == nil and npcs[101] == nil)
            assert(npcs["name:Deathguard"].says[1].t == "Stay close.")
            local wanderer = npcs["name:Unseen Wanderer"]
            assert(wanderer.name == "Unseen Wanderer" and wanderer.build == "1.60.1")
            assert(#wanderer.says == 1 and wanderer.says[1].t == "Nobody saw me." and wanderer.says[1].type == "say")
        ''')

    def test_speech_limit_warns_once(self):
        self.load("NpcSpeech.lua")
        self.lua.execute('''
            npcGUID = "Creature-0-1-2-3-12-1"
            local rec = { says = {} }
            ns.Capture.DB().npcs[12] = rec
            for i = 1, ns.Capture.MAX do rec.says[i] = {t = "Text " .. i, type = "say"} end
            local handler = frames[#frames].scripts.OnEvent
            for i = 1, 2 do
                handler(nil, "CHAT_MSG_MONSTER_SAY", "New text.", "Receiver",
                    nil,nil,nil,nil,nil,nil,nil,nil,nil,npcGUID)
            end
        ''')
        self.assertEqual(len(self.lua.globals().messages), 1)
        self.assertEqual(len(self.lua.globals().WowfCZ_DB.capture.npcs[12].says), 2000)

    def test_name_variants_share_comparison_key(self):
        self.lua.execute('''
            local c = ns.Capture.DB()
            c.chars.a = { name = "Thrall" }; c.chars.b = { name = "Jaina" }
            keyA = ns.Capture.Key("Hello Thrall!", "a")
            keyB = ns.Capture.Key("Hello Jaina!", "b")
        ''')
        self.assertEqual(self.lua.globals().keyA, self.lua.globals().keyB)
