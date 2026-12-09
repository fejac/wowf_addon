----------------------------------------------------------------------
-- WoWF.cz – Bestiář: okno bestiáře. Obsah kreslí View.lua; tady je rám, pozadí podle frakce, titulek,
-- Nastavení a zavírání.
--   Bez Kroniky: samostatné okno (/bestiar), zavírání i Esc, přesun myší a uložená poloha (WowfCZ_BestiarDB.window).
--   S Kronikou: záložka Bestiář má společný vnější rám, záložky, posouvání a zavírání.
--   /bestiar, oznámení o úlovku a tlačítko bestiáře pak otevírají knihu na této záložce.
----------------------------------------------------------------------

local ADDON, ns = ...
ns = ns or {}

local WIDTH, HEIGHT = 1200, 800
local BOOK_WIDTH = 1536 -- kniha Kroniky (1536 x 1024)
local ART = "Interface\\AddOns\\WowfCZ_Bestiar\\Art\\"
local frame, view

local function CreateContent(window, inBook)
    local content = CreateFrame("Frame", nil, window)
    content:SetPoint("TOPLEFT", 23, -80)
    content:SetSize(WIDTH - 52, 673)
    return ns.View.Create(content, WIDTH - 52, 673, inBook)
end

-- Samostatné okno si nese vlastní grafiku i bez nainstalované Kroniky.
local function Build(window, close)
    local background = window:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    local frameMask = window:CreateMaskTexture(nil, "BACKGROUND")
    frameMask:SetAllPoints(background)
    background:AddMaskTexture(frameMask)
    ns.View.Title(window)
    local closeButton = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    closeButton:SetPoint("TOPRIGHT", -8, -8)
    closeButton:SetScript("OnClick", close)
    window.closeButton = closeButton
    local settings = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    settings:SetSize(112, 25); settings:SetPoint("TOPRIGHT", -64, -29)
    settings:SetText("Nastavení")
    local settingsLabel = settings.GetFontString and settings:GetFontString()
    if settingsLabel then settingsLabel:SetFont(ns.FrizQuadrataCZ or "Interface\\AddOns\\WowfCZ_Bestiar\\Fonts\\FRIZQT__.ttf", 13, "") end
    settings:SetScript("OnClick", function() ns.OpenSettings() end)
    window.settingsButton = settings
    local cards = CreateContent(window)
    window:SetScript("OnShow", function()
        local faction = UnitFactionGroup and UnitFactionGroup("player")
        local horde = faction == "Horde"
        background:SetTexture(ART .. (horde and "book_background_horde.tga" or "book_background.tga"))
        -- Maska kopíruje vnější obrys kování i v rozích.
        local mask = horde and "book_frame_mask_horde.tga" or "book_frame_mask_alliance.tga"
        frameMask:SetTexture(ART .. mask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        cards:Refresh()
    end)
    return cards
end

local function Create()
    frame = CreateFrame("Frame", "WowfCZ_BestiarFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    frame:SetSize(WIDTH, HEIGHT)
    local function ScaleToScreen()
        if not UIParent then return end
        local w, h = UIParent:GetWidth(), UIParent:GetHeight()
        if type(w)=="number" and type(h)=="number" and w>0 and h>0 then
            frame:SetScale(math.min(1, (w-24)/WIDTH, (h-24)/HEIGHT))
        end
    end
    ScaleToScreen()
    frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    frame:SetScript("OnEvent", function(self, event)
        if event == "DISPLAY_SIZE_CHANGED" then
            ScaleToScreen()
        elseif view and self:IsShown() then
            view:Refresh()
        end
    end)
    local pos = WowfCZ_BestiarDB and WowfCZ_BestiarDB.window
    if type(pos) == "table" and type(pos[3]) == "number" and type(pos[4]) == "number" then
        frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        frame:SetPoint("CENTER")
    end
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true); frame:SetMovable(true); frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        if WowfCZ_BestiarDB then WowfCZ_BestiarDB.window = { point, relative, x, y } end
    end)
    tinsert(UISpecialFrames, "WowfCZ_BestiarFrame")  -- Esc zavře okno
    view = Build(frame, function() frame:Hide() end)
    frame:Hide()
    ns.Window = { frame = frame, view = view }  -- pro testy a náhled vzhledu karet z nastavení
end

-- Záložka Bestiář v knize Kroniky (jen s Kronikou, která moduly umí)
local Kronika = _G.WowfCZKronika
if Kronika and Kronika.RegisterPanel and Kronika.Open and Kronika.PanelShown then
    ns.InKronika = Kronika.RegisterPanel({
        id = "bestiary", title = "Bestiář", after = "legends",
        Create = function(book, kit)
            local panel = CreateFrame("Frame", "WowfCZ_BestiarPanel", book)
            panel:SetFrameLevel((book:GetFrameLevel() or 1) + 3) -- nad stránkami, pod záložkami knihy
            panel:SetSize(WIDTH, HEIGHT)
            panel:SetScale(BOOK_WIDTH / WIDTH) -- přes celou knihu, poměr stran je stejný
            panel:SetPoint("TOPLEFT")
            kit.AttachDrag(panel) -- tažením se posouvá celá kniha
            ns.View.BookFrame(panel, kit.Close, BOOK_WIDTH / WIDTH)
            frame, view = panel, CreateContent(panel, true)
            panel:RegisterEvent("PLAYER_ENTERING_WORLD")
            panel:RegisterEvent("ZONE_CHANGED_NEW_AREA")
            panel:SetScript("OnEvent", function()
                if ns.BestiaryShown() then view:Refresh() end
            end)
            ns.Window = { frame = panel, view = view }
            return panel
        end,
        -- open.bestiary = karta, kterou ukázat (z oznámení o úlovku)
        Show = function(_, open)
            if open.bestiary then view:Reveal(open.bestiary) else view:Refresh() end
        end,
    }) and true or false
end

-- Je bestiář na obrazovce (samostatné okno, nebo kniha Kroniky na záložce Bestiář)?
function ns.BestiaryShown()
    if ns.InKronika then return Kronika.PanelShown("bestiary") and true or false end
    return frame ~= nil and frame:IsShown() and true or false
end

-- Otevře bestiář (bez ref přepne viditelnost); s ref ukáže kartu - např. z oznámení o objevu.
function ns.OpenBestiary(ref)
    if ns.InKronika then
        if not ref and ns.BestiaryShown() then
            Kronika.Toggle()
        else
            Kronika.Open({ panel = "bestiary", bestiary = ref })
        end
        return
    end
    if not frame then Create() end
    if ref then
        frame:Show()
        view:Reveal(ref)
    elseif frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end

-- Po zabití se okno, když je otevřené, obnoví: objev hned, počty ulovených i bez objevu
-- (hromadný lov se sloučí do jednoho obnovení).
if ns.Tracker then
    ns.Tracker.OnDiscovery(function()
        if view and ns.BestiaryShown() then view:Refresh() end
    end)
    local scheduled
    ns.Tracker.OnChange(function()
        if scheduled or not view or not ns.BestiaryShown() or not (C_Timer and C_Timer.After) then return end
        scheduled = true
        C_Timer.After(.15, function()
            scheduled = nil
            if view and ns.BestiaryShown() then view:Refresh() end
        end)
    end)
end
