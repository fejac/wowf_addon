----------------------------------------------------------------------
-- WoWF.cz – Bestiář: panel nastavení v herních volbách (Volby → AddOny → WoWF.cz – Bestiář).
-- Záložky: zvuk ulovení, tlačítko bestiáře, oznámení a značky, vzhled karet. Hodnoty drží Settings.lua.
-- Otevírá ho /bestiar nastaveni, pravý klik na tlačítko bestiáře a tlačítko Nastavení v okně.
----------------------------------------------------------------------
local ADDON, ns = ...
local S = ns.Settings
local FONT = ns.FrizQuadrataCZ or "Interface\\AddOns\\WowfCZ_Bestiar\\Fonts\\FRIZQT__.ttf"
local TITLE = "WoWF.cz – Bestiář"
local LIGHT, MUTED = { .96, .90, .79 }, { .70, .74, .79 }
local panel, category, pages, tabs, selected
local refreshers = {}

local function Label(parent, text, x, y, width, size, muted)
    local f = parent:CreateFontString(nil, "OVERLAY")
    f:SetFont(FONT, size or 15, "")
    f:SetPoint("TOPLEFT", x, y)
    f:SetWidth(width); f:SetJustifyH("LEFT")
    f:SetTextColor(unpack(muted and MUTED or LIGHT))
    f:SetText(text)
    return f
end

local function Button(parent, text, x, y, width, callback)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 28); b:SetPoint("TOPLEFT", x, y)
    b:SetText(text)
    local label = b.GetFontString and b:GetFontString()
    if label then label:SetFont(FONT, 13, "") end
    b:SetScript("OnClick", callback)
    return b
end

-- Přepínač jedné volby; keyed tlačítka se v testech hledají podle .settingKey.
local function Check(parent, text, key, y, description)
    local b = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    b:SetPoint("TOPLEFT", 0, y); b:SetSize(26, 26)
    b.settingKey = key
    Label(b, text, 32, -5, 520, 15)
    if description then Label(parent, description, 32, y - 26, 530, 13, true) end
    b:SetScript("OnClick", function(self) S.Set(key, self:GetChecked() and true or false) end)
    refreshers[#refreshers + 1] = function() b:SetChecked(S.Get(key)) end
    return b
end

-- Volba z několika možností: vybraná je neaktivní (jako stisknutá).
local function Choice(button, key, value)
    button.settingKey, button.settingValue = key, value
    refreshers[#refreshers + 1] = function() button:SetEnabled(S.Get(key) ~= value) end
end

local function Slider(parent, text, key, y, lo, hi, step, suffix)
    Label(parent, text, 4, y, 420, 15)
    local valueLabel = Label(parent, "", 456, y, 104, 15)
    valueLabel:SetJustifyH("RIGHT")
    local b = CreateFrame("Slider", nil, parent, "OptionsSliderTemplate")
    b.settingKey = key
    b:SetPoint("TOPLEFT", 10, y - 28); b:SetSize(540, 17)
    b:SetMinMaxValues(lo, hi); b:SetValueStep(step)
    if b.SetObeyStepOnDrag then b:SetObeyStepOnDrag(true) end
    if type(b.Low) == "table" then b.Low:SetText(lo .. suffix) end
    if type(b.High) == "table" then b.High:SetText(hi .. suffix) end
    if type(b.Text) == "table" then b.Text:SetText("") end
    local refreshing
    b:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value / step + .5) * step
        valueLabel:SetText(value .. suffix)
        if not refreshing then S.Set(key, value) end
    end)
    refreshers[#refreshers + 1] = function()
        refreshing = true; b:SetValue(S.Get(key)); refreshing = nil
        valueLabel:SetText(math.floor(S.Get(key) + .5) .. suffix)
    end
    return b
end

local function SelectTab(index)
    selected = index
    for i, page in ipairs(pages) do
        page:SetShown(i == index)
        tabs[i]:SetEnabled(i ~= index)
    end
end

function ns.RefreshSettings()
    if not panel then return end
    for _, fn in ipairs(refreshers) do fn() end
end

-- Zavře herní volby a ukáže bestiář (náhled vzhledu karet).
local function ShowBestiary()
    if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then HideUIPanel(SettingsPanel) end
    if InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() and HideUIPanel then HideUIPanel(InterfaceOptionsFrame) end
    if not ns.BestiaryShown() then ns.OpenBestiary() end
    return ns.Window and ns.Window.view
end

local function SoundPage(p)
    Check(p, "Zvuk při ulovení", "killSound", 0)
    for i, entry in ipairs({ { "first", "Jen první ulovení druhu" }, { "all", "Každé zabití" } }) do
        Choice(Button(p, entry[2], 4 + (i - 1) * 282, -36, 274, function() S.Set("soundMode", entry[1]) end),
            "soundMode", entry[1])
    end
    Label(p, "První ulovení: jednou za kartu na celém účtu, i u bossů. Když zvuk ulovení zazní,"
        .. " oznámení o objevu už svůj zvuk nepřidá.", 4, -72, 560, 13, true)
    Label(p, "Druh zvuku", 4, -112, 560, 15)
    for i, entry in ipairs(S.sounds) do
        local key = entry[1]
        Choice(Button(p, entry[2], 4 + ((i - 1) % 3) * 188, -138 - math.floor((i - 1) / 3) * 34, 180, function()
            S.Set("soundType", key); S.PlayKillSound(true)
        end), "soundType", key)
    end
    Slider(p, "Hlasitost", "soundVolume", -218, 0, 100, 10, " %")
    Button(p, "Přehrát ukázku", 4, -292, 180, function() S.PlayKillSound(true) end)
    Label(p, "0 % = ticho. Mění jen Bestiář a řídí se hlavní hlasitostí hry.", 200, -298, 360, 13, true)
end

local function LauncherPage(p)
    Label(p, "Kde má být tlačítko bestiáře (vlčí hlava)", 4, -2, 560, 15)
    for i, entry in ipairs({ { "minimap", "U minimapy" }, { "free", "Volně na obrazovce" }, { "hidden", "Skrýt" } }) do
        Choice(Button(p, entry[2], 4 + (i - 1) * 188, -28, 180, function() S.Set("launcherMode", entry[1]) end),
            "launcherMode", entry[1])
    end
    Label(p, "Levým klikem otevřeš bestiář, pravým toto nastavení. Tažením tlačítko posuneš"
        .. " (u minimapy po jejím okraji, volné kamkoli); poloha se uloží.", 4, -68, 560, 13, true)
    Check(p, "Zamknout polohu tlačítka", "launcherLocked", -112)
    Slider(p, "Velikost volného tlačítka", "launcherSize", -156, 28, 80, 2, " px")
    Button(p, "Obnovit polohu", 4, -232, 180, function()
        if ns.ResetLauncherPosition then ns.ResetLauncherPosition() end
    end)
    Label(p, ns.InKronika and "S Kronikou je bestiář záložkou v její knize, proto je tlačítko bez volby skryté."
        .. " Otevřeš ho i příkazem /bestiar." or "I se skrytým tlačítkem otevřeš bestiář příkazem /bestiar a nastavení"
        .. " /bestiar nastaveni.", 200, -238, 360, 13, true)
end

local function NoticePage(p)
    local y = 0
    for _, option in ipairs(ns.Tracker.settings) do
        if option.key ~= "minimap" then  -- tlačítko má vlastní záložku
            Check(p, option.label, option.key, y, option.description)
            y = y - 64
        end
    end
end

local function LookPage(p)
    Check(p, "Záře kolem karet v barvě frakce postavy", "factionGlow", 0,
        "Aliance modrá, Horda červená. Karta pod kurzorem a vybraná karta září víc.")
    Slider(p, "Síla záře", "glowStrength", -62, 0, 100, 10, " %")
    Check(p, "Zářivý okraj vybrané karty", "selectionGlow", -124)
    Label(p, "Barva vybrané karty", 4, -158, 560, 15)
    for i, entry in ipairs(S.selectionColors) do
        local key = entry[1]
        local b = Button(p, entry[2], 4 + ((i - 1) % 4) * 140, -184 - math.floor((i - 1) / 4) * 34, 134, function()
            S.Set("selectionColor", key)
        end)
        Choice(b, "selectionColor", key)
        local swatch = b:CreateTexture(nil, "OVERLAY")
        swatch:SetPoint("BOTTOMLEFT", 8, 3); swatch:SetPoint("BOTTOMRIGHT", -8, 3); swatch:SetHeight(2)
        refreshers[#refreshers + 1] = function() swatch:SetColorTexture(S.SelectionColor(key)) end
    end
    Slider(p, "Síla okraje vybrané karty", "selectionStrength", -262, 0, 100, 10, " %")
    Button(p, "Ukázat v bestiáři", 4, -330, 180, function()
        local view = ShowBestiary()
        if view and view.tiles[1] and view.tiles[1]:IsShown() and view.tiles[1].ref then
            view:Select(view.tiles[1].ref)
        end
    end)
end

local function Create()
    panel = CreateFrame("Frame")
    panel.name = TITLE
    panel:Hide()
    local icon = panel:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\AddOns\\WowfCZ_Bestiar\\Art\\wolf_launcher.tga")
    icon:SetSize(40, 40); icon:SetPoint("TOPLEFT", 14, -12)
    local heading = Label(panel, TITLE, 62, -14, 500, 21)
    heading:SetTextColor(1, .82, .35)
    Label(panel, "Zvuk ulovení, tlačítko bestiáře, oznámení a vzhled sbírky. Změny se ukládají hned.",
        62, -40, 540, 13, true)

    pages, tabs = {}, {}
    for i, name in ipairs({ "Zvuk ulovení", "Tlačítko", "Oznámení a značky", "Vzhled karet" }) do
        tabs[i] = Button(panel, name, 16 + (i - 1) * 146, -70, 140, function() SelectTab(i) end)
        local p = CreateFrame("Frame", nil, panel)
        p:SetPoint("TOPLEFT", 24, -116); p:SetSize(570, 380)
        pages[i] = p
    end
    SoundPage(pages[1]); LauncherPage(pages[2]); NoticePage(pages[3]); LookPage(pages[4])
    SelectTab(1)
    panel:SetScript("OnShow", ns.RefreshSettings)
end

function ns.RegisterSettings()
    if category then return end
    local modern = Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory
    if not modern and not InterfaceOptions_AddCategory then return end
    if not panel then Create() end
    if modern then
        category = Settings.RegisterCanvasLayoutCategory(panel, TITLE)
        Settings.RegisterAddOnCategory(category)
    else
        category = true
        InterfaceOptions_AddCategory(panel)
    end
end

-- tab: rovnou otevřít záložku (1 zvuk, 2 tlačítko, 3 oznámení, 4 vzhled)
function ns.OpenSettings(tab)
    if InCombatLockdown and InCombatLockdown() then
        DEFAULT_CHAT_FRAME:AddMessage("|cff66ccff[Bestiář]|r Nastavení Bestiáře otevři po skončení boje.")
        return
    end
    ns.RegisterSettings()
    if not panel then return end
    if tab then SelectTab(tab) end
    -- okno bestiáře je ve vyšší vrstvě a herní volby by překrylo
    if ns.Window and ns.Window.frame:IsShown() then ns.Window.frame:Hide() end
    if type(category) == "table" and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel) -- starý seznam se při prvním volání teprve otevře
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" or (name == ADDON and IsLoggedIn and IsLoggedIn()) then
        ns.RegisterSettings()
        if category then self:UnregisterAllEvents() end
    end
end)
