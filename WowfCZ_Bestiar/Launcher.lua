----------------------------------------------------------------------
-- WoWF.cz – Bestiář: tlačítko bestiáře (vlčí hlava) u minimapy, nebo volně na obrazovce.
-- Režim, velikost a zámek drží Settings.lua (launcherMode / launcherSize / launcherLocked);
-- poloha je ve WowfCZ_BestiarDB.minimapAngle (u minimapy) a WowfCZ_BestiarDB.launcherPosition (volně).
----------------------------------------------------------------------
local ADDON, ns = ...
local S = ns.Settings
local ICON = "Interface\\AddOns\\WowfCZ_Bestiar\\Art\\wolf_launcher.tga"
local DEFAULT_ANGLE = 250
local button, dragging, dragMode, ignoreClickUntil

local function Now() return GetTime and GetTime() or 0 end

-- U minimapy vypadá jako ostatní tlačítka (tmavé kolečko se zlatým rámečkem), volně jen samotná vlčí hlava.
local function SetLook(onMinimap)
    local b = button
    b.icon:ClearAllPoints()
    if onMinimap then
        b:SetSize(31, 31)
        b.icon:SetSize(20, 20)
        b.icon:SetPoint("TOPLEFT", 7, -5)
        b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    else
        local size = S.Get("launcherSize")
        b:SetSize(size, size)
        b.icon:SetAllPoints()
        b:SetHighlightTexture(ICON, "ADD")
    end
    local highlight = b.GetHighlightTexture and b:GetHighlightTexture()
    if highlight then highlight:SetAlpha(onMinimap and 1 or .35) end
    b.background:SetShown(onMinimap)
    b.border:SetShown(onMinimap)
end

local function Place()
    if not button or not WowfCZ_BestiarDB then return end
    local mode = S.Get("launcherMode")
    button.placing = true
    button:ClearAllPoints()
    if mode == "minimap" and Minimap then
        if not button.sizeHooked then
            button.sizeHooked = true
            Minimap:HookScript("OnSizeChanged", function()
                if S.Get("launcherMode") == "minimap" and not button.movedByOther then Place() end
            end)
        end
        local angle = math.rad(tonumber(WowfCZ_BestiarDB.minimapAngle) or DEFAULT_ANGLE)
        local x, y = math.cos(angle), math.sin(angle)
        if GetMinimapShape and GetMinimapShape() == "SQUARE" then
            local edge = math.max(math.abs(x), math.abs(y))
            x, y = x / edge, y / edge
        end
        button:SetParent(Minimap)
        SetLook(true)
        button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
        button:SetPoint("CENTER", Minimap, "CENTER", x * (Minimap:GetWidth() / 2 + 10),
            y * (Minimap:GetHeight() / 2 + 10))
    elseif UIParent then
        button:SetParent(UIParent)
        SetLook(false)
        button:SetFrameLevel(8)
        local pos = WowfCZ_BestiarDB.launcherPosition
        local valid = type(pos) == "table" and type(pos[1]) == "number" and type(pos[2]) == "number"
        button:SetPoint("CENTER", UIParent, "BOTTOMLEFT",
            valid and pos[1] or UIParent:GetWidth() - 90, valid and pos[2] or UIParent:GetHeight() / 2)
    end
    button.placing, button.movedByOther = nil, nil
    button:SetShown(mode ~= "hidden" and (mode ~= "minimap" or Minimap ~= nil))
end

local function StopDrag(self)
    if not dragging then return end
    dragging = nil
    ignoreClickUntil = Now() + .15  -- puštění po tažení není kliknutí
    self:SetScript("OnUpdate", nil)
    self:StopMovingOrSizing()
    if dragMode == "free" then
        local x, y = self:GetCenter()
        if x and y then
            local ratio = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
            WowfCZ_BestiarDB.launcherPosition = { x * ratio, y * ratio }
        end
    end
end

local function Create()
    local b = CreateFrame("Button", "WowfCZ_BestiarMinimapButton", Minimap or UIParent)
    button = b
    b:SetFrameStrata("MEDIUM")
    b:SetMovable(true); b:SetClampedToScreen(true); b:EnableMouse(true)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b.background = b:CreateTexture(nil, "BACKGROUND")
    b.background:SetSize(20, 20)
    b.background:SetPoint("TOPLEFT", 7, -5)
    b.background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(ICON)
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetSize(53, 53)
    b.border:SetPoint("TOPLEFT")
    b.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetScript("OnClick", function(_, mouse)
        if dragging or (ignoreClickUntil and Now() < ignoreClickUntil) then return end
        if mouse == "RightButton" then ns.OpenSettings(2) else ns.OpenBestiary() end
    end)
    b:SetScript("OnDragStart", function(self)
        if S.Get("launcherLocked") then return end
        dragging, dragMode = true, S.Get("launcherMode")
        if GameTooltip then GameTooltip:Hide() end
        if dragMode == "free" then
            self:StartMoving()
        else
            self:SetScript("OnUpdate", function()
                local mx, my = Minimap:GetCenter()
                if not mx or not my then return end
                local x, y = GetCursorPosition()
                local scale = Minimap:GetEffectiveScale()
                WowfCZ_BestiarDB.minimapAngle = math.deg(math.atan2(y / scale - my, x / scale - mx))
                Place()
            end)
        end
    end)
    b:SetScript("OnDragStop", StopDrag)
    b:SetScript("OnHide", StopDrag)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Bestiář Azerothu", 1, .88, .62)
        GameTooltip:AddLine("Levý klik: otevřít bestiář · pravý klik: nastavení", .9, .9, .9, true)
        GameTooltip:AddLine(S.Get("launcherLocked") and "Poloha je zamčená, odemkneš ji v nastavení."
            or "Tažením změníš polohu. Volné umístění zapneš v nastavení.", .7, .75, .8, true)
        if ns.UseFrizTooltip then ns.UseFrizTooltip(GameTooltip) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    -- Sběrače ikon (minimapové lišty) tlačítko přesouvají samy - u minimapy je pak necháme být.
    for _, method in ipairs({ "SetPoint", "ClearAllPoints", "SetParent" }) do
        hooksecurefunc(b, method, function(self)
            if not self.placing and not dragging then self.movedByOther = true end
        end)
    end
end

-- force: změna v nastavení (tlačítko se umístí znovu, i když ho přesunul jiný addon)
function ns.UpdateMinimap(force)
    if not WowfCZ_BestiarDB then return end
    if button then StopDrag(button) end
    local mode = S.Get("launcherMode")
    if not button and mode ~= "hidden" and (mode ~= "minimap" or Minimap) then Create(); force = true end
    if not button then return true end
    if force or mode ~= "minimap" or not button.movedByOther then
        Place()
    else
        button:SetShown(true)
    end
    return true
end

function ns.ResetLauncherPosition()
    if not WowfCZ_BestiarDB then return end
    WowfCZ_BestiarDB.launcherPosition = nil
    WowfCZ_BestiarDB.minimapAngle = DEFAULT_ANGLE
    ns.UpdateMinimap(true)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("DISPLAY_SIZE_CHANGED")
events:RegisterEvent("UI_SCALE_CHANGED")
events:SetScript("OnEvent", function(_, event, name)
    if event ~= "ADDON_LOADED" or (name == ADDON and IsLoggedIn and IsLoggedIn()) then
        ns.UpdateMinimap()
    end
end)
