"""DialogueUI provider callbacks must preserve the quest playback queue."""
import unittest
from pathlib import Path

import test_addon_voice_priority as fixture


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class DialogueUIPlaybackTests(unittest.TestCase):
    def setUp(self):
        harness = fixture.VoicePriorityTests()
        harness.setUp()
        self.lua = harness.lua
        self.lua.execute('''
            ns = { loginHooks = {}, optionPanels = {}, slash = {},
                IsEnabled = function() return true end,
                FontPath = function() return 'font.ttf' end,
                Safe = function(_, fn) return fn end }
            events = {}
            function CreateFrame()
                local f = { RegisterEvent = function() end }
                function f:SetScript(_, fn) self.event = fn end
                events[#events+1] = f
                return f
            end
        ''')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ/DialogueUI.lua'
        self.lua.execute(source.read_text(encoding='utf-8'), 'WowfCZ', self.lua.globals().ns)
        self.lua.execute('''
            DialogueUIAPI = { SetTranslator = function() end,
                SetVOProvider = function(p) provider = p end }
            ns.loginHooks[1][2]()
            DUIQuestFrame = { IsShown = function() return true end }
            -- Order used by DialogueUI RequestPlayingVoiceoverExternal(true).
            function AutoRead(id, part)
                local delay = provider.getAutoPlayDelay()
                provider.stopPlaying()
                C_Timer.After(delay, function() provider.playFile('quest', id, part) end)
            end
        ''')

    def test_followup_keeps_completion_then_plays_acceptance_once(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_COMPLETE', 1)
            V.OnQuestTurnedIn(1)
            V.OnQuestClosed()
            events[1].event() -- QUEST_FINISHED
            Advance(.1)
            V.OnQuestEvent('QUEST_DETAIL', 2)
            AutoRead(2, 'detail')
            Advance(.6)
            assert(V.current == '1-complete' and #stops == 0)
            assert(#V.queue == 1 and V.queue[1] == '2-accept')
            Advance(2.2)
            assert(V.current == '2-accept' and #V.queue == 0)
            assert(#plays == 2)
            Advance(10)
            assert(not V.current and #plays == 2)
        ''')

    def test_provider_callback_before_core_is_also_queue_only(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_COMPLETE', 1)
            AutoRead(2, 'detail')
            Advance(.5)
            V.OnQuestEvent('QUEST_DETAIL', 2)
            assert(V.current == '1-complete' and #stops == 0)
            assert(#V.queue == 1 and V.queue[1] == '2-accept')
        ''')

    def test_manual_stop_still_works_after_automatic_stop(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_COMPLETE', 1)
            AutoRead(2, 'detail')
            Advance(.5)
            provider.stopPlaying()
            Advance(.2)
            assert(not V.current and #V.queue == 0 and #stops > 0)
        ''')

    def test_unused_automatic_stop_token_expires(self):
        self.lua.execute('''
            V.Play('1-complete')
            provider.getAutoPlayDelay()
            Advance(.01)
            provider.stopPlaying()
            Advance(.2)
            assert(not V.current)
        ''')

    def test_repeated_autoplay_does_not_restart_or_duplicate_current_clip(self):
        self.lua.execute('''
            V.OnQuestEvent('QUEST_COMPLETE', 1)
            AutoRead(1, 'completion')
            Advance(.6)
            assert(V.current == '1-complete' and #plays == 1 and #stops == 0)
            assert(#V.queue == 0)
        ''')


@unittest.skipIf(fixture.LuaRuntime is None, "Requires lupa")
class DialogueUIGossipOptionTests(unittest.TestCase):
    """Volby rozhovoru v okně DialogueUI (SetGossip -> SetButtonText "1. text") se překládají (#230)."""

    def setUp(self):
        harness = fixture.VoicePriorityTests()
        harness.setUp()
        self.lua = harness.lua
        self.lua.execute('''
            optionsCz = true
            ns = { loginHooks = {}, optionPanels = {}, slash = {},
                IsEnabled = function() return true end,
                FontPath = function() return 'font.ttf' end,
                Safe = function(_, fn) return fn end,
                QuestUICz = function() return true end,
                UI_CZ = { Goodbye = 'Sbohem' },
                GetNpcID = function() return 12736 end,
                ExpandVariables = function(s) return (s:gsub('%$Gpřinesl:přinesla;', 'přinesl')) end,
                GossipOptionsCz = function() return optionsCz end,
                OptionTranslation = function(npc, en)
                    if npc == 12736 and en == "I'd like to talk about something else." then
                        return 'Pojďme mluvit o něčem jiném.'
                    end
                    if npc == 12736 and en:find('^May I have the globe') then
                        return 'Můžeš mi dát tu kouli, kterou jsem ti $Gpřinesl:přinesla;?'
                    end
                end }
            WowfCZ_DB = WowfCZ_DB or {}
            function CreateFrame()
                local f = { RegisterEvent = function() end }
                function f:SetScript() end
                return f
            end
            local function fontString()
                local fs = {}
                function fs:GetFontObject() return self end
                function fs:GetFont() return 'dui.ttf', 14, '' end
                function fs:SetFont(path) self.font = path end
                function fs:SetFontObject() self.font = 'dui.ttf' end
                return fs
            end
            DUIDialogOptionButtonMixin = {}
            function DUIDialogOptionButtonMixin:SetButtonText(name) self.text = name end
            function NewButton()
                local b = { Name = fontString() }
                for k, v in pairs(DUIDialogOptionButtonMixin) do b[k] = v end
                return b
            end
            DUIQuestFrame = { IsShown = function() return true end }
            DialogueUIAPI = { SetTranslator = function() end, SetVOProvider = function() end }
        ''')
        source = Path(__file__).resolve().parents[1] / 'WowfCZ/DialogueUI.lua'
        self.lua.execute(source.read_text(encoding='utf-8'), 'WowfCZ', self.lua.globals().ns)
        self.lua.execute('ns.loginHooks[1][2]()')

    def test_gossip_option_keeps_hotkey_and_uses_czech_font(self):
        self.lua.execute('''
            local b = NewButton()
            b.type = 'gossip'
            b:SetButtonText("1. I'd like to talk about something else.")
            assert(b.text == '1. Pojďme mluvit o něčem jiném.', b.text)
            assert(b.Name.font == 'font.ttf')
            b:SetButtonText('2. May I have the globe I brought you? I believe it can help me with something relating to the Highborne in the area.')
            assert(b.text == '2. Můžeš mi dát tu kouli, kterou jsem ti přinesl?', b.text)
        ''')

    def test_untranslated_option_and_english_setting_stay_english(self):
        self.lua.execute('''
            local b = NewButton()
            b.type = 'gossip'
            b:SetButtonText('1. Train me.')
            assert(b.text == '1. Train me.' and b.Name.font ~= 'font.ttf')
            optionsCz = false
            b:SetButtonText("1. I'd like to talk about something else.")
            assert(b.text == "1. I'd like to talk about something else.")
        ''')

    def test_non_gossip_buttons_only_use_fixed_labels(self):
        self.lua.execute('''
            local b = NewButton()
            b.type = 'availableQuest'
            b:SetButtonText("I'd like to talk about something else.")
            assert(b.text == "I'd like to talk about something else.")
            b.type = 'gossip'
            b:SetButtonText('Goodbye')
            assert(b.text == 'Sbohem')
        ''')
