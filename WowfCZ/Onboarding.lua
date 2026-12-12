-- První spuštění: volby zůstávají rozepsané až do potvrzení posledního kroku.
local _, ns = ...
local W = {}
WowfCZOnboarding = W
-- Zvýšit při vydání, které má průvodce znovu nabídnout i stávajícím hráčům.
-- Číslo se uloží až po dokončení; běžné aktualizace jej nechávají stejné.
local VERSION = 2
local FONT = "Interface\\AddOns\\WowfCZ\\Fonts\\FRIZQT__.ttf"
local frame, render, step, draft, initial, pages
local ready, cinematic, movie, pending = false, false, false, false
local initialized, resume = false, false
local popupFonts = {}

local function ApplyPopupFonts(self)
    local name = self:GetName()
    local text = self.text or self.Text or (name and _G[name .. "Text"])
    if text then
        local _, size, flags = text:GetFont()
        text:SetFont(FONT, size or 14, flags or "")
    end
    for i = 1, 2 do
        local button = self["button" .. i] or self["Button" .. i]
            or (name and _G[name .. "Button" .. i])
        if button then
            for _, state in ipairs({ "Normal", "Highlight", "Disabled" }) do
                local base = button["Get" .. state .. "FontObject"](button)
                if base then
                    local font = popupFonts[state]
                    if not font then
                        font = CreateFont("WowfCZReload" .. state .. "Font")
                        popupFonts[state] = font
                    end
                    font:CopyFontObject(base)
                    local _, size, flags = base:GetFont()
                    font:SetFont(FONT, size or 14, flags or "")
                    button["Set" .. state .. "FontObject"](button, font)
                end
            end
            local label = button:GetFontString()
            if label then
                local _, size, flags = label:GetFont()
                label:SetFont(FONT, size or 14, flags or "")
            end
        end
    end
end

StaticPopupDialogs["WOWFCZ_ONBOARDING_RELOAD"] = {
    text = "Nastavení WoWF.cz je uložené. Pro načtení všech změn obnov rozhraní.\n\nObnovit ho teď?",
    button1 = "Obnovit rozhraní",
    button2 = "Později",
    OnShow = function(self)
        ApplyPopupFonts(self)
        -- StaticPopup může při dokončení inicializace znovu nastavit font tlačítek.
        C_Timer.After(0, function()
            if self:IsShown() and self.which == "WOWFCZ_ONBOARDING_RELOAD" then ApplyPopupFonts(self) end
        end)
    end,
    OnAccept = function() ReloadUI() end,
    OnCancel = function()
        ns.Print("Nastavení je uložené. Rozhraní můžeš později obnovit příkazem /reload.")
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function Busy()
    return cinematic or movie or (InCinematic and InCinematic())
        or (IsInCinematicScene and IsInCinematicScene())
        or (MovieFrame and MovieFrame:IsShown())
        or (WowfCZIntro and WowfCZIntro.IsPlaying())
        or (InCombatLockdown and InCombatLockdown())
        or not UIParent:IsShown()
end

local function Flag(key, title, hint, language, parent)
    return { key = key, title = title, hint = hint, language = language, parent = parent }
end

-- Kouzla a talenty mají v nastavení zvlášť názvy a popisy (výchozí vypnuto). Průvodce je zapíná
-- naráz a hodnoty mění jen při změně volby, takže hráči s jedním z nich zapnutým nic nezmizí.
local function SpellsOn()
    return WowfCZ_DB.spellNames == true or WowfCZ_DB.spellDesc == true
end

local function SetSpells(value)
    WowfCZ_DB.spellNames, WowfCZ_DB.spellDesc = value, value
end

local function Prepare()
    local voice = WowfCZVoice and WowfCZVoice.Installed()
    pages = {
        { title = "Azeroth tvými slovy", icon = "Interface\\Icons\\INV_Misc_Book_09", master = "enabled",
          subtitle = "Vítej ve WoWF.cz. Za chvilku si připravíš dobrodružství podle sebe.",
          note = "Vyber, co chceš mít česky. Kde překlad chybí, uvidíš původní text. Vše můžeš později změnit přes /wowf.",
          choices = {
              Flag("enabled", "České překlady", "Hlavní vypínač češtiny. Jednotlivé části si můžeš vybrat níže."),
              Flag("questText", "Questy a rozhovory česky", "Popisy, cíle, texty NPC a volby rozhovoru.", true, "enabled"),
              Flag("titleLang", "České názvy questů", "Vypni, pokud chceš anglické názvy pro Wowhead nebo domluvu ve skupině.", true, "enabled"),
              Flag("questUI", "České popisky questů", "Nadpisy a tlačítka v okně questu a deníku.", true, "enabled"),
          } },
    }
    if type(WowfCZ_ItemData) == "table" and next(WowfCZ_ItemData) ~= nil then
        pages[#pages+1] = { title="Předměty a výbava", icon="Interface\\Icons\\INV_Chest_Chain_05",
            subtitle="Vyber jazyk názvů, popisů a statistik předmětů.",
            note="Anglický název může zůstat v závorce. Alt dočasně přepne tooltip do opačného jazyka (CZ / EN). Podrobnosti jsou v nastavení na stránce Předměty.",
            choices={
                { key="itemNames", title="České názvy předmětů", hint="Také v odkazech a podporovaných herních oknech.",
                    get=function() return WowfCZ_DB.itemNames==true end,
                    set=function(v) ns.Items.SetOption("itemNames",v) end },
                { key="itemDesc", title="České popisy předmětů", hint="Popisné texty a efekty předmětů.",
                    get=function() return ns.Items.GetOption("itemDesc") end,
                    set=function(v) ns.Items.SetOption("itemDesc",v) end },
                { key="itemStats", title="České statistiky předmětů", hint="Atributy, zbroj, poškození a požadavky.",
                    get=function() return ns.Items.GetOption("itemStats") end,
                    set=function(v) ns.Items.SetOption("itemStats",v) end },
            } }
    end
    if type(WowfCZ_SpellData) == "table" and next(WowfCZ_SpellData) ~= nil then
        pages[#pages + 1] = { title = "Kouzla a talenty", icon = "Interface\\Icons\\INV_Misc_Book_11",
            subtitle = "Názvy a popisy kouzel, schopností a talentů mohou být také česky.",
            note = "Ve výchozím stavu zůstávají anglicky, jak je znáš z Wowheadu a ze skupin. Podrobnosti najdeš v /wowf v sekci Rozhraní a kouzla.",
            choices = {
                { key = "spells", title = "Kouzla a talenty česky",
                  hint = "České názvy a popisy v tooltipech kouzel, schopností a talentů. Alt dočasně přepne jazyk tooltipu (CZ / EN).",
                  get = SpellsOn, set = SetSpells },
            } }
    end
    pages[#pages + 1] = { title = "Dej příběhu hlas", icon = "Interface\\Icons\\INV_Misc_Horn_03",
          subtitle = voice and "Balíček dabingu je připravený. Zvol si, jak chceš poslouchat."
              or "Dabing zatím není načtený. Volby si můžeš připravit už teď.",
          note = voice and "Český hlas se přehraje tam, kde je dostupná nahrávka. Hlasitosti najdeš v /wowf v sekci Zvuk."
              or "Pro české hlasy stáhni balíčky WowfCZ_Dabing a restartuj celou hru. Samotné /reload nové zvuky nenačte.",
          choices = {
              Flag("voiceEnabled", "Český dabing", "Namluvené questy a další dostupné české hlasy."),
              Flag("voiceAutoPlay", "Spouštět automaticky", "NPC začne číst při otevření questu. Vypnuto = přehrávání tlačítkem."),
              Flag("voicePlayer", "Zobrazovat přehrávač", "Při poslechu zobrazí mluvčího, titulky, frontu a ovládání."),
              Flag("voiceGreetings", "České pozdravy NPC", "Dostupné pozdravy nahradí anglické přivítání."),
          } }
    if WowfCZVoice and WowfCZVoice.PlayerStyle then
        pages[#pages + 1] = { title = "Tvůj přehrávač", icon = "Interface\\Icons\\INV_Misc_Book_09",
            subtitle = "Tři podoby stejného přehrávače. Vyber tu, která ti při hraní sedí nejlépe.",
            note = "Náhled nespustí nahrávku. Výběr se uloží až na konci průvodce. Později ho změníš v nastavení /wowf, v sekci Dabing.",
            choices = {} }
        for _, item in ipairs({
            { "classic", "Klasický", "Kamenný rám a pergamen. Dosavadní vzhled přehrávače." },
            { "dialogue", "Dialogový", "Pergamen, velký portrét a drobné ovládání jako v dialogu hry." },
            { "subtitles", "Titulky", "Kompaktní tmavý podkres, kulatý portrét a centrované titulky. Ovládání se ukáže při najetí myší." },
        }) do
            pages[#pages].choices[#pages[#pages].choices + 1] = { key = "voicePlayerStyle", value = item[1],
                title = item[2], hint = item[3], get = WowfCZVoice.PlayerStyle, set = WowfCZVoice.SetPlayerStyle }
        end
    end
    if WowfCZKronika then
        pages[#pages + 1] = { title = "Tvůj příběh má kroniku", icon = "Interface\\Icons\\INV_Misc_Book_09",
            subtitle = "Kronika je nainstalovaná. Uchová tvoje dobrodružství a propojí příběh questů.",
            note = "Deník otevřeš příkazem /kronika. Splněné questy se do něj zapisují automaticky. Vypravěč potřebuje dostupné nahrávky.",
            chronicle = true, choices = {
                Flag("chapters", "Příběhové kapitoly – hlavní vypínač", "Zapíná oznamování kapitol. Přehrávání úvodu a závěru zvol níže."),
                { key = "readChapterIntros", title = "Přehrávat úvod kapitoly",
                  hint = "Vypravěč přečte úvod při začátku nové kapitoly.", parent = "chapters" },
                { key = "readChapterOutros", title = "Přehrávat závěr kapitoly",
                  hint = "Vypravěč přečte závěr po dokončení kapitoly.", parent = "chapters" },
                Flag("zones", "Představení lokací", "Přivítat tě příběhovým vstupem při objevování oblasti."),
            } }
    end
    draft, initial = {}, {}
    for i, page in ipairs(pages) do
        draft[i], initial[i] = {}, {}
        for _, choice in ipairs(page.choices) do
            local value
            if choice.get then value = choice.get()
            elseif page.chronicle then value = WowfCZKronika.Opt(choice.key)
            elseif choice.language then value = WowfCZ_DB[choice.key] ~= "en"
            else value = WowfCZ_DB[choice.key] ~= false end
            draft[i][choice.key], initial[i][choice.key] = value, value
        end
    end
    pages[#pages + 1] = { title = "Dobrodružství může začít", icon = "Interface\\Icons\\INV_Misc_Map_01",
        subtitle = "Všechno připraveno. Tady je přehled tvých voleb.",
        note = "CZ/EN v okně questu dočasně přepne překlad a originál. Nastavení: /wowf. Průvodce znovu: /wowf pruvodce." }
end

local function Apply()
    for i, page in ipairs(pages) do
        for _, choice in ipairs(page.choices or {}) do
            local value = draft[i][choice.key]
            if not choice.value or value == choice.value then
            if choice.set then
                if value ~= initial[i][choice.key] then choice.set(value) end
            elseif page.chronicle then WowfCZKronika.SetOpt(choice.key, value)
            else
                WowfCZ_DB[choice.key] = choice.language and (value and "cz" or "en") or value
                if choice.key == "questText" then
                    for _, key in ipairs({ "npcText", "npcOptions" }) do
                        WowfCZ_DB[key] = value and "cz" or "en"
                    end
                end
            end
            end
        end
    end
    if ns.UI then ns.UI.ApplyMessageHooks() end
    local v = WowfCZVoice
    if v then
        if v.ClosePlayerPreview then v.ClosePlayerPreview() end
        if not v.Enabled() then v.Stop() end
        v.ApplyGreetingMute()
        v.ApplyErrorMute()
    end
    WowfCZ_DB.onboardingVersion = VERSION
    WowfCZ_DB.onboardingDeferred = nil
    frame:Hide()
    if ns.Gamepad and ns.Gamepad.IsActive() then
        -- A standard popup joins the native controller binding stack. Do not
        -- open it from our save callback; the settings are already persisted.
        ns.Print("Nastavení je uložené. Pro načtení všech změn obnov rozhraní příkazem /reload.")
    else
        StaticPopup_Show("WOWFCZ_ONBOARDING_RELOAD")
    end
end

local function Text(parent, size, color)
    local t = parent:CreateFontString(nil, "OVERLAY")
    t:SetFont(FONT, size)
    t:SetTextColor(unpack(color or { .88, .9, .93 }))
    t:SetJustifyH("LEFT")
    return t
end

local function Build()
    frame = CreateFrame("Frame", "WowfCZWelcome", UIParent)
    frame:SetSize(700, 590)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(.035, .055, .085, .98)
    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", 0, 0)
    line:SetSize(700, 3)
    line:SetColorTexture(.86, .68, .35)
    local brand = Text(frame, 13, { .86, .72, .44 })
    brand:SetPoint("TOPLEFT", 30, -24)
    brand:SetText("WoWF.cz  /  TVOJE DOBRODRUŽSTVÍ")
    local progress = Text(frame, 13)
    progress:SetPoint("TOPRIGHT", -30, -24)
    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(58, 58)
    icon:SetPoint("TOPLEFT", 30, -65)
    local title = Text(frame, 27, { 1, .86, .59 })
    title:SetPoint("TOPLEFT", 108, -65)
    title:SetWidth(560)
    local subtitle = Text(frame, 15)
    subtitle:SetPoint("TOPLEFT", 108, -101)
    subtitle:SetWidth(555)
    local rows = {}
    for n = 1, 4 do
        local row = CreateFrame("CheckButton", nil, frame)
        row:SetSize(640, 64)
        row:SetPoint("TOPLEFT", 30, -157 - (n - 1) * 72)
        local fill = row:CreateTexture(nil, "BACKGROUND")
        fill:SetAllPoints()
        fill:SetColorTexture(.075, .105, .15)
        row.fill = fill
        row.masterLine = row:CreateTexture(nil, "ARTWORK")
        row.masterLine:SetPoint("TOPLEFT")
        row.masterLine:SetPoint("BOTTOMLEFT")
        row.masterLine:SetWidth(3)
        row.masterLine:SetColorTexture(.86, .68, .35)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        local check = row:CreateTexture(nil, "ARTWORK")
        check:SetSize(26, 26)
        check:SetPoint("LEFT", 12, 0)
        check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        row:SetCheckedTexture(check)
        row.title = Text(row, 16, { 1, .94, .8 })
        row.title:SetPoint("TOPLEFT", 50, -10)
        row.hint = Text(row, 13, { .67, .74, .83 })
        row.hint:SetPoint("TOPLEFT", 50, -33)
        row.hint:SetWidth(575)
        row.preview = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.preview:SetSize(82, 24)
        row.preview:SetPoint("RIGHT", -12, 0)
        row.preview:SetText("Náhled")
        row.preview:GetFontString():SetFont(FONT, 12)
        row.preview:SetScript("OnClick", function()
            local choice = pages[step].choices[n]
            if choice and choice.value and WowfCZVoice then WowfCZVoice.PreviewPlayerStyle(choice.value) end
        end)
        row:SetScript("OnClick", function(self)
            local choice = pages[step].choices[n]
            if choice.parent and not draft[step][choice.parent] then render(); return end
            draft[step][choice.key] = choice.value or (self:GetChecked() and true or false)
            render()
        end)
        rows[n] = row
    end
    -- přehled na konci: vlevo název stránky, vpravo její volby (jeden text pod sebou se nevešel)
    local summary = CreateFrame("Frame", nil, frame)
    summary:SetPoint("TOPLEFT", 30, -157)
    summary:SetSize(640, 310)
    local summaryRows = {}
    local function SummaryRow(n)
        local r = summaryRows[n]
        if not r then
            r = { label = Text(summary, 14, { 1, .85, .58 }), value = Text(summary, 13) }
            r.label:SetWidth(175)
            r.value:SetWidth(450)
            r.value:SetSpacing(3)
            summaryRows[n] = r
        end
        return r
    end
    local note = Text(frame, 14, { .67, .74, .83 })
    note:SetPoint("TOPLEFT", 30, -478)
    note:SetWidth(640)
    local function Button(label, x, width, callback)
        local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        b:SetSize(width, 32)
        b:SetPoint("BOTTOMLEFT", x, 26)
        b:SetText(label)
        b:GetFontString():SetFont(FONT, 14)
        b:SetScript("OnClick", callback)
        return b
    end
    Button("Později", 30, 110, function()
        if WowfCZVoice and WowfCZVoice.ClosePlayerPreview then WowfCZVoice.ClosePlayerPreview() end
        WowfCZ_DB.onboardingDeferred = true
        frame:Hide()
        ns.Print("Průvodce je odložený. Otevřeš ho přes /wowf pruvodce, nebo při příštím přihlášení.")
    end)
    local back = Button("Zpět", 374, 100, function() step = step - 1; render() end)
    local nextButton = Button("Pokračovat", 490, 180, function()
        if step == #pages then Apply() else step = step + 1; render() end
    end)
    render = function()
        if WowfCZVoice and WowfCZVoice.ClosePlayerPreview then WowfCZVoice.ClosePlayerPreview() end
        local p = pages[step]
        progress:SetText(step .. " / " .. #pages)
        icon:SetTexture(p.icon)
        title:SetText(p.title)
        subtitle:SetText(p.subtitle)
        note:SetText(p.note)
        for n, row in ipairs(rows) do
            local choice = p.choices and p.choices[n]
            row:SetShown(choice ~= nil)
            if choice then
                local indent = choice.parent and 24 or 0
                local enabled = not choice.parent or draft[step][choice.parent]
                local master = choice.key == p.master
                local gap = p.master and choice.parent == p.master and 12 or 0
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 30 + indent, -157 - (n - 1) * 72 - gap)
                row:SetWidth(640 - indent)
                row.masterLine:SetShown(master)
                if master then row.fill:SetColorTexture(.13, .12, .085)
                else row.fill:SetColorTexture(.075, .105, .15) end
                row:SetEnabled(enabled)
                row:SetAlpha(enabled and 1 or .45)
                row.title:SetText(choice.title)
                row.hint:SetText(choice.hint)
                row:SetChecked(choice.value and draft[step][choice.key] == choice.value or not choice.value and draft[step][choice.key])
                row.preview:SetShown(choice.value ~= nil)
                row.hint:SetWidth((choice.value and 470 or 575) - indent)
            end
        end
        summary:SetShown(not p.choices)
        if not p.choices then
            local n, y = 0, 0
            for i, page in ipairs(pages) do
                if page.choices then
                    local on = {}
                    for _, c in ipairs(page.choices) do
                        if not c.value or draft[i][c.key] == c.value then
                        on[#on + 1] = (draft[i][c.key] and "|cff8ed9b0" or "|cff99a3b2")
                            .. c.title .. (c.value and "|r" or draft[i][c.key] and ": ano|r" or ": ne|r")
                        end
                    end
                    n = n + 1
                    local r = SummaryRow(n)
                    r.label:SetText(page.title)
                    r.value:SetText(table.concat(on, "  ·  "))
                    r.label:ClearAllPoints()
                    r.label:SetPoint("TOPLEFT", 8, y)
                    r.value:ClearAllPoints()
                    r.value:SetPoint("TOPLEFT", 190, y - 1)
                    r.label:Show()
                    r.value:Show()
                    y = y - math.max(r.label:GetStringHeight() or 16, r.value:GetStringHeight() or 16) - 12
                end
            end
            for k = n + 1, #summaryRows do
                summaryRows[k].label:Hide()
                summaryRows[k].value:Hide()
            end
        end
        back:SetShown(step > 1)
        nextButton:SetText(step == #pages and "Uložit a vyrazit" or "Pokračovat")
    end
    frame:SetScript("OnShow", function()
        frame:SetScale(math.min(1, UIParent:GetWidth() / 740, UIParent:GetHeight() / 630))
    end)
    frame:Hide()
end

function W.Open()
    pending = true
    if not ready or Busy() then return end
    pending = false
    if not frame then Build() end
    if not resume then Prepare(); step = 1 end
    resume = false
    render()
    frame:Show()
end

-- Průvodce je otevřený nebo čeká na chvíli, kdy se otevře (Kronika zatím sama neotevírá deník)
function W.Active() return pending or (frame ~= nil and frame:IsShown()) or false end

ns.slash.pruvodce = W.Open
ns.slash.guide = W.Open

-- Průvodce má po přihlášení přednost: novinky (ReleaseNotices.lua) i ohlášení Kroniky čekají, dokud
-- se neotevře a nezavře, i na dotaz na /reload po uložení. Před prvním otevřením (4 s po vstupu do světa)
-- se počítá, že se otevře, když ho hráč v této verzi ještě nedokončil.
function W.Waiting()
    if pending or (frame and frame:IsShown()) then return true end
    if not ready and type(WowfCZ_DB) == "table" and (WowfCZ_DB.onboardingVersion or 0) < VERSION then return true end
    return StaticPopup_Visible and StaticPopup_Visible("WOWFCZ_ONBOARDING_RELOAD") and true or false
end

-- Pro Kroniku (WowfCZ_Kronika): svítí, nebo se po přihlášení chystá průvodce či novinky? Pak ohlášení počkají.
WowfCZ = WowfCZ or {}
function WowfCZ.StartupBusy()
    return W.Waiting() or (ns.ReleaseNoticeWaiting and ns.ReleaseNoticeWaiting()) or false
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "CINEMATIC_START", "CINEMATIC_STOP", "PLAY_MOVIE", "STOP_MOVIE" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", ns.Safe("průvodce", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" and not initialized then
        initialized = true
        C_Timer.After(4, function()
            ready = true
            if (WowfCZ_DB.onboardingVersion or 0) < VERSION then pending = true end
        end)
    elseif event == "CINEMATIC_START" then cinematic = true
    elseif event == "CINEMATIC_STOP" then cinematic = false
    elseif event == "PLAY_MOVIE" then movie = true
    elseif event == "STOP_MOVIE" then movie = false end
    if frame and frame:IsShown() and Busy() then frame:Hide(); pending = true; resume = true end
end))
local elapsed, quiet = 0, 0
events:SetScript("OnUpdate", ns.Safe("čekání průvodce", function(_, dt)
    if not pending then quiet = 0; return end
    elapsed = elapsed + dt
    if elapsed < .25 then return end
    local delta = elapsed
    elapsed = 0
    if Busy() then quiet = 0; return end
    quiet = quiet + delta
    if ready and pending and quiet >= 2 then W.Open() end
end))
