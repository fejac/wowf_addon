"""První spuštění: skutečný Lua kód s náhradou herního UI."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Vyžaduje lupa")
class OnboardingTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            frames = {}; timers = {}; buttons = {}; WowfCZ_DB = {}
            StaticPopupDialogs = {}; reloads = 0
            function StaticPopup_Show(key) popup = key end
            function ReloadUI()
                assert(WowfCZ_DB.onboardingVersion == 2)
                reloads = reloads + 1
            end
            ns = { slash = {}, Print = function() end, Safe = function(_, f) return f end }
            local methods = {}
            function methods:SetScript(k, v) self.scripts[k] = v end
            function methods:Hide() self.shown = false end
            function methods:Show()
                self.shown = true
                if self.scripts.OnShow then self.scripts.OnShow(self) end
            end
            function methods:IsShown() return self.shown end
            function methods:SetShown(v) self.shown = v end
            function methods:SetText(v) self.text = v end
            function methods:SetChecked(v) self.checked = v end
            function methods:GetChecked() return self.checked end
            function methods:SetEnabled(v) self.enabled = v end
            function methods:SetAlpha(v) self.alpha = v end
            function methods:GetWidth() return 1920 end
            function methods:GetHeight() return 1080 end
            local function object()
                return setmetatable({scripts = {}}, {__index = function(_, k)
                    return methods[k] or function() end
                end})
            end
            function methods:CreateTexture() return object() end
            function methods:CreateFontString() return object() end
            function methods:GetFontString() return object() end
            function CreateFrame(kind, name)
                local f = object(); frames[#frames + 1] = f
                if name then _G[name] = f end
                if kind == "Button" then buttons[#buttons + 1] = f end
                return f
            end
            UIParent = object(); UIParent.shown = true
            C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
            function InCinematic() return inCinema end
            function InCombatLockdown() return combat end
            function Event(e) frames[1].scripts.OnEvent(nil, e) end
            function Tick() frames[1].scripts.OnUpdate(nil, 3) end
            function Click(text)
                for _, b in ipairs(buttons) do
                    if b.text == text then b.scripts.OnClick(b); return end
                end
                error("Missing button: " .. text)
            end
            function Row(text)
                for _, f in ipairs(frames) do
                    local t = rawget(f, "title")
                    if type(t) == "table" and t.text == text and f.shown ~= false then return f end
                end
                error("Missing row: " .. text)
            end
            function Toggle(text)
                local row = Row(text)
                row.checked = not row.checked
                row.scripts.OnClick(row)
            end
        ''')
        source = Path(__file__).resolve().parents[1] / "WowfCZ/Onboarding.lua"
        self.lua.execute(source.read_text(encoding="utf-8"), "WowfCZ", self.lua.globals().ns)

    def run_lua(self, code):
        self.lua.execute(code)

    def test_chapter_playback_defaults_and_independent_choices_are_saved(self):
        self.run_lua('SlashCmdList = {}')
        source = Path(__file__).resolve().parents[1] / "WowfCZ_Kronika/Kronika.lua"
        self.lua.execute(source.read_text(encoding="utf-8"))
        self.lua.execute(source.with_name("Book.lua").read_text(encoding="utf-8"))
        self.run_lua('''
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            Click("Pokračovat"); Click("Pokračovat")
            assert(Row("Přehrávat úvod kapitoly"):GetChecked() == false)
            assert(Row("Přehrávat závěr kapitoly"):GetChecked() == true)
            Toggle("Příběhové kapitoly – hlavní vypínač")
            assert(Row("Přehrávat úvod kapitoly").enabled == false)
            assert(Row("Přehrávat závěr kapitoly").enabled == false)
            assert(Row("Přehrávat závěr kapitoly").alpha < 1)
            assert(Row("Přehrávat závěr kapitoly"):GetChecked() == true)
            assert(Row("Představení lokací").enabled == true)
            Toggle("Příběhové kapitoly – hlavní vypínač")
            assert(Row("Přehrávat úvod kapitoly").enabled == true)
            assert(Row("Přehrávat závěr kapitoly").alpha == 1)
            Toggle("Přehrávat úvod kapitoly")
            Toggle("Přehrávat závěr kapitoly")
            assert(not WowfCZKronika.CanRead("c26-intro"))
            assert(WowfCZKronika.CanRead("c26-outro"))
            Click("Pokračovat"); Click("Uložit a vyrazit")
            assert(WowfCZKronika.CanRead("c26-intro"))
            assert(not WowfCZKronika.CanRead("c26-outro"))
            ns.slash.pruvodce(); Click("Pokračovat"); Click("Pokračovat")
            assert(Row("Přehrávat úvod kapitoly"):GetChecked() == true)
            assert(Row("Přehrávat závěr kapitoly"):GetChecked() == false)
            Toggle("Přehrávat závěr kapitoly")
            assert(Row("Přehrávat úvod kapitoly"):GetChecked() == true)
            Click("Pokračovat"); Click("Uložit a vyrazit")
            assert(WowfCZKronika.CanRead("c26-intro") and WowfCZKronika.CanRead("c26-outro"))
            ns.slash.pruvodce(); Click("Pokračovat"); Click("Pokračovat")
            Toggle("Přehrávat úvod kapitoly"); Toggle("Přehrávat závěr kapitoly")
            Click("Pokračovat"); Click("Uložit a vyrazit")
            assert(not WowfCZKronika.CanRead("c26-intro") and not WowfCZKronika.CanRead("c26-outro"))
        ''')

    def test_waits_for_intro_and_combat(self):
        self.run_lua('''
            Event("PLAYER_ENTERING_WORLD"); timers[1]()
            Event("CINEMATIC_START"); Tick(); assert(not WowfCZWelcome)
            Event("CINEMATIC_STOP"); combat = true; Tick(); assert(not WowfCZWelcome)
            combat = false; Tick(); assert(WowfCZWelcome:IsShown())
        ''')

    def test_other_startup_windows_wait_for_the_guide(self):
        self.run_lua('''
            function StaticPopup_Show(key) popup = key end
            function StaticPopup_Visible(key) return popup == key end
            ns.ReleaseNoticeWaiting = function() return news end
            -- před otevřením (4 s po vstupu do světa) se s průvodcem počítá
            assert(WowfCZOnboarding.Waiting() and WowfCZ.StartupBusy())
            Event("PLAYER_ENTERING_WORLD"); timers[1]()
            combat = true; Tick(); assert(not WowfCZWelcome and WowfCZOnboarding.Waiting())
            combat = false; Tick(); assert(WowfCZWelcome:IsShown() and WowfCZ.StartupBusy())
            -- po uložení čeká i na dotaz na /reload
            Click("Pokračovat"); Click("Pokračovat"); Click("Uložit a vyrazit")
            assert(not WowfCZWelcome:IsShown() and WowfCZOnboarding.Waiting())
            popup = nil
            assert(not WowfCZOnboarding.Waiting() and not WowfCZ.StartupBusy())
            news = true; assert(WowfCZ.StartupBusy())
        ''')

    def test_deferred_or_completed_guide_does_not_hold_other_windows(self):
        self.run_lua('''
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            Click("Později")
            assert(not WowfCZOnboarding.Waiting() and not WowfCZ.StartupBusy())
        ''')
        self.setUp()
        self.run_lua('''
            WowfCZ_DB.onboardingVersion = 2
            assert(not WowfCZOnboarding.Waiting())
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            assert(not WowfCZOnboarding.Waiting())
        ''')

    def test_defer_does_not_save_or_reopen_on_zone_change(self):
        self.run_lua('''
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            Click("Později"); Event("PLAYER_ENTERING_WORLD"); Tick()
            assert(not WowfCZWelcome:IsShown())
            assert(not WowfCZ_DB.onboardingVersion and WowfCZ_DB.enabled == nil)
            ns.slash.pruvodce(); assert(WowfCZWelcome:IsShown())
        ''')

    def test_master_translation_switch_controls_children_without_losing_choices(self):
        self.run_lua('''
            Event('PLAYER_ENTERING_WORLD'); timers[1](); Tick()
            local master=Row('České překlady')
            assert(master.masterLine.shown==true)
            Toggle('České názvy questů')
            Toggle('České překlady')
            for _,name in ipairs({'Questy a rozhovory česky','České názvy questů','České popisky questů'}) do
                local row=Row(name)
                assert(row.enabled==false and row.alpha<1 and row.masterLine.shown==false)
            end
            assert(Row('Questy a rozhovory česky'):GetChecked()==true)
            assert(Row('České názvy questů'):GetChecked()==false)
            Toggle('Questy a rozhovory česky') -- even a direct callback cannot edit a disabled child
            assert(Row('Questy a rozhovory česky'):GetChecked()==true)
            Toggle('České překlady')
            assert(Row('Questy a rozhovory česky').enabled==true)
            assert(Row('České názvy questů'):GetChecked()==false)
            assert(WowfCZ_DB.enabled==nil)
        ''')

    def test_completion_and_existing_installation(self):
        self.run_lua('''
            WowfCZ_DB.titleLang = "en"
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            Click("Pokračovat"); Click("Pokračovat"); Click("Uložit a vyrazit")
            assert(WowfCZ_DB.onboardingVersion == 2)
            assert(WowfCZ_DB.titleLang == "en" and not WowfCZWelcome:IsShown())
        ''')

    def test_player_style_is_exclusive_preview_is_silent_and_selection_is_staged(self):
        self.run_lua('''
            changes=0
            WowfCZVoice={Installed=function() return true end, PlayerStyle=function() return 'classic' end,
                SetPlayerStyle=function(style) changes=changes+1; WowfCZ_DB.voicePlayerStyle=style end,
                PreviewPlayerStyle=function(style) preview=style end,
                Enabled=function() return true end,ApplyGreetingMute=function() end,ApplyErrorMute=function() end}
            Event('PLAYER_ENTERING_WORLD'); timers[1](); Tick()
            Click('Pokračovat'); Click('Pokračovat')
            Toggle('Dialogový')
            assert(Row('Dialogový').checked and not Row('Klasický').checked)
            Row('Dialogový').preview.scripts.OnClick()
            assert(preview=='dialogue' and not WowfCZ_DB.voicePlayerStyle and changes==0)
            Toggle('Titulky')
            assert(Row('Titulky').checked and not Row('Dialogový').checked and not Row('Klasický').checked)
            Row('Titulky').preview.scripts.OnClick()
            assert(preview=='subtitles' and not WowfCZ_DB.voicePlayerStyle and changes==0)
            Click('Pokračovat'); Click('Uložit a vyrazit')
            assert(WowfCZ_DB.voicePlayerStyle=='subtitles' and changes==1)
        ''')

    def test_optional_chronicle_and_interruption_preserve_step(self):
        self.run_lua('''
            saved = {}
            WowfCZKronika = { Opt = function() return false end,
                SetOpt = function(k, v) saved[k] = v end }
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            Click("Pokračovat")
            Event("CINEMATIC_START"); assert(not WowfCZWelcome:IsShown())
            Event("CINEMATIC_STOP"); Tick()
            Click("Pokračovat"); Click("Pokračovat"); Click("Uložit a vyrazit")
            assert(saved.popup == nil and saved.voice == nil)
            assert(saved.chapters == false and saved.zones == false)
        ''')

    def test_completed_guide_does_not_open_automatically(self):
        self.run_lua('''
            WowfCZ_DB.onboardingVersion = 2
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            assert(not WowfCZWelcome)
            ns.slash.guide(); assert(WowfCZWelcome:IsShown())
        ''')

    def test_release_reopens_old_completed_guide_and_preserves_user_settings(self):
        self.run_lua('''
            WowfCZ_DB.onboardingVersion = 1
            WowfCZ_DB.enabled = false
            WowfCZ_DB.titleLang = 'en'
            WowfCZ_DB.voiceVolume = .37
            WowfCZ_DB.itemNames = true
            Event('PLAYER_ENTERING_WORLD'); timers[1](); Tick()
            assert(WowfCZWelcome:IsShown())
            assert(WowfCZ_DB.onboardingVersion == 1) -- opening does not mark it done
            assert(WowfCZ_DB.enabled == false and WowfCZ_DB.titleLang == 'en')
            assert(WowfCZ_DB.voiceVolume == .37 and WowfCZ_DB.itemNames == true)
        ''')
        self.finish()
        self.run_lua('''
            assert(WowfCZ_DB.onboardingVersion == 2)
            assert(WowfCZ_DB.enabled == false and WowfCZ_DB.titleLang == 'en')
            assert(WowfCZ_DB.voiceVolume == .37 and WowfCZ_DB.itemNames == true)
            Event('PLAYER_ENTERING_WORLD'); Tick()
            assert(not WowfCZWelcome:IsShown())
        ''')

    def test_deferred_old_guide_is_not_marked_completed_by_upgrade(self):
        self.run_lua('''
            WowfCZ_DB.onboardingVersion = 1
            WowfCZ_DB.onboardingDeferred = true
            Event('PLAYER_ENTERING_WORLD'); timers[1](); Tick()
            assert(WowfCZWelcome:IsShown())
            Click('Později')
            assert(WowfCZ_DB.onboardingVersion == 1)
            Event('PLAYER_ENTERING_WORLD'); Tick()
            assert(not WowfCZWelcome:IsShown())
        ''')

    def test_reload_is_offered_after_saving_and_only_runs_on_accept(self):
        self.run_lua('''
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            Click("Pokračovat"); Click("Pokračovat"); Click("Uložit a vyrazit")
            assert(popup == "WOWFCZ_ONBOARDING_RELOAD" and reloads == 0)
            assert(WowfCZ_DB.onboardingVersion == 2)
            StaticPopupDialogs[popup].OnCancel()
            assert(reloads == 0 and WowfCZ_DB.onboardingVersion == 2)
            StaticPopupDialogs[popup].OnAccept()
            assert(reloads == 1)
        ''')

    def test_gamepad_save_persists_settings_without_entering_native_popup_stack(self):
        self.run_lua('''
            ns.Gamepad={IsActive=function() return true end}
            ns.Print=function(text) message=text end
            Event('PLAYER_ENTERING_WORLD'); timers[1](); Tick()
            Click('Pokračovat'); Click('Pokračovat'); Click('Uložit a vyrazit')
            assert(WowfCZ_DB.onboardingVersion==2 and not WowfCZWelcome:IsShown())
            assert(popup==nil and reloads==0 and message:find('/reload',1,true))
        ''')

    def test_mouse_mode_still_offers_original_reload_confirmation(self):
        self.run_lua('''
            ns.Gamepad={IsActive=function() return false end}
            Event('PLAYER_ENTERING_WORLD'); timers[1](); Tick()
            Click('Pokračovat'); Click('Pokračovat'); Click('Uložit a vyrazit')
            assert(popup=='WOWFCZ_ONBOARDING_RELOAD' and reloads==0)
        ''')

    def finish(self):
        self.run_lua('''
            for _ = 1, 5 do
                if pcall(Click, "Uložit a vyrazit") then return end
                Click("Pokračovat")
            end
            error("Průvodce neskončil")
        ''')

    def open_spell_step(self, db=""):
        self.run_lua(db + '''
            WowfCZ_SpellData = { [133] = { e = "Fireball", n = "Ohnivá koule" } }
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            Click("Pokračovat")
        ''')

    def test_spells_are_off_by_default_and_wizard_keeps_them_off(self):
        self.open_spell_step()
        self.run_lua('assert(Row("Kouzla a talenty česky"):GetChecked() == false)')
        self.finish()
        self.run_lua('''
            assert(WowfCZ_DB.spellNames ~= true and WowfCZ_DB.spellDesc ~= true)
            assert(WowfCZ_DB.onboardingVersion == 2)
        ''')

    def test_wizard_enables_spell_names_and_descriptions(self):
        self.open_spell_step()
        self.run_lua('Toggle("Kouzla a talenty česky")')
        self.finish()
        self.run_lua('''
            assert(WowfCZ_DB.spellNames == true and WowfCZ_DB.spellDesc == true)
            ns.slash.pruvodce(); Click("Pokračovat")
            assert(Row("Kouzla a talenty česky"):GetChecked() == true)
        ''')

    def test_wizard_keeps_previous_partial_spell_choice(self):
        self.open_spell_step("WowfCZ_DB.spellNames = true")
        self.run_lua('assert(Row("Kouzla a talenty česky"):GetChecked() == true)')
        self.finish()
        self.run_lua('assert(WowfCZ_DB.spellNames == true and WowfCZ_DB.spellDesc == nil)')

    def test_wizard_can_turn_spells_off(self):
        self.open_spell_step("WowfCZ_DB.spellNames, WowfCZ_DB.spellDesc = true, true")
        self.run_lua('Toggle("Kouzla a talenty česky")')
        self.finish()
        self.run_lua('assert(WowfCZ_DB.spellNames == false and WowfCZ_DB.spellDesc == false)')

    def test_spell_step_is_hidden_without_spell_data(self):
        self.run_lua('''
            Event("PLAYER_ENTERING_WORLD"); timers[1](); Tick()
            Click("Pokračovat")
            assert(not pcall(Row, "Kouzla a talenty česky"))
        ''')

    def test_item_choices_are_staged_and_independent(self):
        self.run_lua("ns.loginHooks={}; ns.optionPanels={}")
        source = Path(__file__).resolve().parents[1] / "WowfCZ/Items.lua"
        self.lua.execute(source.read_text(encoding="utf-8"), "WowfCZ", self.lua.globals().ns)
        self.run_lua('''
            WowfCZ_ItemData={[25]={e='Sword',n='Meč'}}
            WowfCZ_DB.itemNames=true
            Event('PLAYER_ENTERING_WORLD'); timers[1](); Tick(); Click('Pokračovat')
            assert(Row('České názvy předmětů'):GetChecked()==true)
            assert(Row('České popisy předmětů'):GetChecked()==false)
            Toggle('České popisy předmětů')
            assert(Row('České statistiky předmětů'):GetChecked()==false)
            assert(WowfCZ_DB.itemDesc==nil)
            Click('Pokračovat');Click('Pokračovat');Click('Uložit a vyrazit')
            assert(WowfCZ_DB.itemNames==true and WowfCZ_DB.itemDesc==true and WowfCZ_DB.itemStats==false)
        ''')

    def test_spell_tooltip_is_translated_only_after_enabling(self):
        self.run_lua('''
            ns.loginHooks = {}
            ns.IsEnabled = function() return true end
            ns.UseCzechFont = function() end
            ns.TrackTooltipFont = function() end
            title = { text = "Fireball" }
            function title:GetText() return self.text end
            function title:SetText(v) self.text = v end
            GameTooltipTextLeft1 = title
            GameTooltip = { scripts = {} }
            function GameTooltip:GetName() return "GameTooltip" end
            function GameTooltip:NumLines() return 1 end
            function GameTooltip:HasScript() return false end
            function GameTooltip:HookScript(k, f) self.scripts[k] = f end
            function GameTooltip:Show() end
        ''')
        spells = Path(__file__).resolve().parents[1] / "WowfCZ/Spells.lua"
        self.lua.execute(spells.read_text(encoding="utf-8"), "WowfCZ", self.lua.globals().ns)
        self.open_spell_step()
        self.run_lua('''
            ns.loginHooks[1][2]()
            GameTooltip.scripts.OnShow(GameTooltip)
            assert(title.text == "Fireball")
            Toggle("Kouzla a talenty česky")
        ''')
        self.finish()
        self.run_lua('''
            GameTooltip.scripts.OnShow(GameTooltip)
            assert(title.text:find("^Ohnivá koule"), title.text)
        ''')

