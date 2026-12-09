----------------------------------------------------------------------
-- Nabídka knížky příběhů (WowfCZ_KronikaNpcOrb v Kronika.lua): co si hráč může právě poslechnout, po skupinách -
-- příběhy vybrané postavy, toto místo, předměty v brašnách a nové legendy v kronice (K.StoryChoices).
-- Knížka se chová vždy stejně: levé tlačítko otevře tuhle nabídku, pravé otevře kroniku. Položka: levé
-- tlačítko (A) přehraje, a když nahrávka není, otevře příběh v kronice; pravé tlačítko (X) ho jen otevře v kronice.
--
-- Ovladač: gamepad UI ve Forever navigací obsluhuje jen herní okna, volné tlačítko na UIParentu ovladačem
-- vybrat nejde. Nabídka se proto otevírá i klávesovou zkratkou (Bindings.xml - dá se přiřadit i tlačítku
-- ovladače) nebo /kronika pribehy. Otevřená si sama bere D-pad, A, B, X a Y (OnGamePadButtonDown), ostatní
-- tlačítka propouští dál. Do navigace hry nezapisuje a herní okna ani popupy neotevírá (WowfCZ/Gamepad.lua);
-- rám vzniká na UIParentu, mimo herní okna, takže ho háček navigace na CreateFrame nepřepočítává.
----------------------------------------------------------------------

local K = WowfCZKronika
if not K then return end

BINDING_HEADER_WOWFCZ_KRONIKA = "WoWF.cz – Kronika"
BINDING_NAME_WOWFCZ_KRONIKA_STORIES = "Knížka příběhů: co si poslechnout"
BINDING_NAME_WOWFCZ_KRONIKA_JOURNAL = "Otevřít kroniku"

local FONT = K.FrizQuadrataCZ
local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local MENU_W, PAD, ROW_H, TAG_W = 320, 12, 24, 78
local LIGHT, DIM, TITLE, HEADER = { .93, .89, .8 }, { .62, .57, .48 }, { .80, .70, .48 }, { .85, .74, .52 }
local VERB_COLOR = { ["přehrát"] = { 1, .84, .45 }, ["číst"] = { .78, .72, .62 }, ["anglicky"] = { .73, .89, 1 },
                     ["hraje"] = { .55, .85, .75 }, ["ve frontě"] = { .55, .85, .75 }, ["pozastaveno"] = { .62, .57, .48 } }
local HINT_MOUSE = "Pravým tlačítkem příběh jen otevřeš v kronice."
local HINT_PAD = "A přehrát · X otevřít v kronice · Y kronika · B zavřít"
local HINT_PAD_EMPTY = "A vybrat · B zavřít"
-- tlačítka ovladače, která si otevřená nabídka bere (PAD1 = A dole, PAD2 = B vpravo, PAD3 = X vlevo, PAD4 = Y nahoře)
local PAD_ACTIONS = { PADDUP = "up", PADDDOWN = "down", PAD1 = "primary", PAD3 = "secondary", PAD2 = "close",
                      PAD4 = "journal" }

local M = { rows = {}, labels = {}, active = {} }
K.StoryMenu = M

local function CVar(name)
    if not GetCVar then return nil end
    local ok, value = pcall(GetCVar, name)
    return ok and value or nil
end

-- Zapnutý gamepad režim hry (gamepad UI Forever), stejně jako WowfCZ/Gamepad.lua. Jen v něm se nabídka
-- chystá na ovladač (nápověda tlačítek, výběr). CVar GamePadEnable nestačí - bývá zapnutý i bez ovladače.
local function GamepadMode()
    if CVar("InputDeviceInterfaceStyle") == "1" then return true end
    local gamepad = Enum and Enum.InputDeviceInterfaceType and Enum.InputDeviceInterfaceType.Gamepad
    local current = C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle
    if gamepad == nil or type(current) ~= "function" then return false end
    local ok, value = pcall(current)
    return ok and value == gamepad
end

local function InCombat()
    return InCombatLockdown and InCombatLockdown() or false
end

-- Řádek do tooltipu knížky: přiřazená zkratka, nebo v gamepad režimu rada, kde si ji přiřadit.
-- (Šipku font kroniky nemá - jen znaky, které FRIZQT__.ttf umí.)
function K.StoryMenuBindingHint()
    local key = GetBindingKey and GetBindingKey("WOWFCZ_KRONIKA_STORIES")
    if key then
        local ok, text = pcall(GetBindingText or tostring, key, "KEY_")
        return "Zkratka nabídky: " .. ((ok and text) or key)
    end
    if GamepadMode() then
        return "Pro ovladač si nabídku přiřaď v Klávesových zkratkách (Key Bindings), skupina WoWF.cz – Kronika."
    end
end

local function SetColor(texture, r, g, b, a)
    if texture.SetColorTexture then texture:SetColorTexture(r, g, b, a) else texture:SetTexture(r, g, b, a) end
end

local function Select(index)
    M.selected = index and M.active[index] and index or nil
    for i, row in ipairs(M.active) do row.light:SetShown(i == M.selected) end
end

local function Activate(row, secondary)
    if not row or not row.action then return end
    local action, id = row.action, row.id
    M.frame:Hide()
    if action == "story" then
        if secondary then K.OpenStory(id) else K.PlayStory(id) end
    elseif K.Open then -- "Otevřít kroniku" i "… a další v kronice"
        K.Open({ legends = true, available = true })
    end
end
M.Activate = Activate

local function Row(i)
    local row = M.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, M.frame)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.light = row:CreateTexture(nil, "BACKGROUND")
    row.light:SetAllPoints()
    row.light:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row.light:SetBlendMode("ADD")
    row.light:SetAlpha(.55)
    row.light:Hide()
    row.label = row:CreateFontString(nil, "OVERLAY")
    row.label:SetFont(FONT, 13, "")
    row.label:SetPoint("LEFT", 6, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row.tag = row:CreateFontString(nil, "OVERLAY")
    row.tag:SetFont(FONT, 11, "")
    row.tag:SetPoint("RIGHT", -6, 0)
    row.tag:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(self) Select(self.index) end)
    row:SetScript("OnLeave", function(self)
        if not M.padMode and M.selected == self.index then Select(nil) end
    end)
    row:SetScript("OnClick", function(self, button) Activate(self, button == "RightButton") end)
    M.rows[i] = row
    return row
end

local function Build()
    local f = M.frame
    local keep = M.selected and M.active[M.selected]
    keep = keep and (keep.action .. tostring(keep.id))
    local rowCount, labelCount, y = 0, 0, -PAD
    for i = #M.active, 1, -1 do M.active[i] = nil end
    local function Label(text, size, color, gap)
        labelCount = labelCount + 1
        local fs = M.labels[labelCount]
        if not fs then
            fs = f:CreateFontString(nil, "OVERLAY")
            fs:SetJustifyH("LEFT")
            M.labels[labelCount] = fs
        end
        fs:SetFont(FONT, size, "")
        fs:SetTextColor(color[1], color[2], color[3])
        fs:SetWidth(MENU_W - 2 * PAD)
        y = y - (gap or 0)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", PAD, y)
        fs:SetText(text)
        fs:Show()
        y = y - math.ceil(fs:GetStringHeight())
        return fs
    end
    local function AddRow(text, tag, action, id, color)
        rowCount = rowCount + 1
        local row = Row(rowCount)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", PAD - 6, y)
        row:SetWidth(MENU_W - 2 * (PAD - 6))
        row.label:SetText(text)
        row.label:SetWidth(MENU_W - 2 * PAD - (tag and TAG_W or 0))
        color = color or LIGHT
        row.label:SetTextColor(color[1], color[2], color[3])
        local tagColor = VERB_COLOR[tag or ""] or DIM
        row.tag:SetText(tag or "")
        row.tag:SetTextColor(tagColor[1], tagColor[2], tagColor[3])
        row.action, row.id = action, id
        M.active[#M.active + 1] = row
        row.index = #M.active
        row:Show()
        y = y - ROW_H
    end

    Label("Knížka příběhů", 15, TITLE)
    local groups = K.StoryChoices()
    M.groups = groups
    for _, group in ipairs(groups) do
        Label(group.title, 11, HEADER, 9)
        y = y - 2
        for _, id in ipairs(group.items) do
            -- v přehrávači už je: místo slovesa stav (hraje, ve frontě) - podruhé se nezařadí
            local state = K.StoryQueued and K.StoryQueued(id)
            AddRow(K.LegendName(id) or K.Legend(id)[1], state or K.StoryVerb(id), "story", id)
        end
        if group.more > 0 then AddRow("… a " .. group.more .. " další v kronice", nil, "more", group.key, DIM) end
    end
    if #groups == 0 then
        Label("Teď tu není nic nového k poslechu.", 13, LIGHT, 9)
        Label("Nové příběhy přibývají u postav, míst a předmětů, na které narazíš. Přečtené a přehrané najdeš "
            .. "v kronice.", 11, DIM, 3)
    end
    y = y - 7
    f.divider:ClearAllPoints()
    f.divider:SetPoint("TOPLEFT", PAD, y)
    f.divider:SetWidth(MENU_W - 2 * PAD)
    y = y - 4
    AddRow("Otevřít kroniku", nil, "journal", nil, TITLE)
    -- nápověda k položkám jen tam, kde nějaké jsou; bez nich myši nic radit netřeba
    if GamepadMode() then
        Label(#groups > 0 and HINT_PAD or HINT_PAD_EMPTY, 10, DIM, 4)
    elseif #groups > 0 then
        Label(HINT_MOUSE, 10, DIM, 4)
    end
    for i = rowCount + 1, #M.rows do M.rows[i]:Hide(); M.rows[i].action = nil end
    for i = labelCount + 1, #M.labels do M.labels[i]:Hide() end
    f:SetHeight(math.ceil(-y + PAD))

    local index
    for i, row in ipairs(M.active) do
        if keep and row.action .. tostring(row.id) == keep then index = i; break end
    end
    if not index and M.padMode then index = 1 end
    Select(index)
end

local function Move(step)
    local count = #M.active
    if count == 0 then return end
    local i = M.selected and (M.selected + step) or (step > 0 and 1 or count)
    if i < 1 then i = count elseif i > count then i = 1 end
    Select(i)
end

-- Tlačítko ovladače v otevřené nabídce; vrací true, když si ho nabídka vzala (ostatní propustí hře)
function M.HandlePad(button)
    local action = PAD_ACTIONS[button]
    if not action then return false end
    if not M.padMode then -- první stisk ovladače: výběr zůstane zvýrazněný i bez myši
        M.padMode = true
        if not M.selected then Select(1) end
    end
    local row = M.selected and M.active[M.selected]
    if action == "up" then Move(-1)
    elseif action == "down" then Move(1)
    elseif action == "close" then M.frame:Hide()
    elseif action == "journal" then
        M.frame:Hide()
        if K.Open then K.Open({ legends = true, available = true }) end
    elseif not row then Select(1)
    elseif action == "primary" then Activate(row, false)
    elseif action == "secondary" and row.action == "story" then Activate(row, true)
    end
    return true
end

-- Ovladač jen pro otevřenou nabídku (skrytý rám vstup nedostává). Mimo boj - v boji se nabídka zavírá.
local function EnablePad(f)
    if f.padReady or not f.EnableGamePadButton or InCombat() then return end
    f.padReady = pcall(f.EnableGamePadButton, f, true)
    if f.padReady and f.SetPropagateKeyboardInput then pcall(f.SetPropagateKeyboardInput, f, true) end
end

local function Place(f)
    f:ClearAllPoints()
    local orb = _G.WowfCZ_KronikaNpcOrb
    if orb and orb:IsShown() then
        -- strana z nastavení kroniky; "auto" = tam, kde je víc místa (knížka v pravé půlce -> vlevo)
        local side = K.Opt("storyMenuSide")
        if side ~= "left" and side ~= "right" then
            local x, width = orb:GetCenter(), UIParent:GetWidth()
            side = (x and width and x > width / 2) and "left" or "right"
        end
        if side == "left" then
            f:SetPoint("TOPRIGHT", orb, "TOPLEFT", -4, 8)
        else
            f:SetPoint("TOPLEFT", orb, "TOPRIGHT", 4, 8)
        end
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    end
end

local function Create()
    local f = CreateFrame("Frame", "WowfCZ_KronikaStoryMenu", UIParent, BACKDROP_TEMPLATE)
    M.frame = f
    f:SetSize(MENU_W, 120)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        f:SetBackdropColor(0.08, 0.065, 0.05, 0.96)
        f:SetBackdropBorderColor(0.72, 0.57, 0.23, 1)
    end
    f.divider = f:CreateTexture(nil, "ARTWORK")
    f.divider:SetHeight(1)
    SetColor(f.divider, .72, .57, .23, .35)
    tinsert(UISpecialFrames, "WowfCZ_KronikaStoryMenu") -- Esc zavře
    -- klient bez gamepad API by na neznámý skript skončil chybou - nabídka pak jde jen myší
    if f.HasScript and f:HasScript("OnGamePadButtonDown") then
        f:SetScript("OnGamePadButtonDown", function(self, button)
            local handled = M.HandlePad(button)
            if self.SetPropagateKeyboardInput and not InCombat() then
                pcall(self.SetPropagateKeyboardInput, self, not handled)
            end
        end)
    end
    f:SetScript("OnShow", function(self)
        pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN")
        pcall(self.RegisterEvent, self, "PLAYER_REGEN_DISABLED")
    end)
    f:SetScript("OnHide", function(self)
        pcall(self.UnregisterEvent, self, "GLOBAL_MOUSE_DOWN")
        pcall(self.UnregisterEvent, self, "PLAYER_REGEN_DISABLED")
        Select(nil)
    end)
    f:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_DISABLED" then self:Hide(); return end
        -- klik mimo nabídku ji zavře; klik na knížku si ji přepne sám
        local orb = _G.WowfCZ_KronikaNpcOrb
        if not self:IsMouseOver() and not (orb and orb:IsShown() and orb:IsMouseOver()) then self:Hide() end
    end)
    return f
end

-- source: "orb" (klik na knížku), "binding" (klávesová zkratka), "slash" (/kronika pribehy)
function K.ToggleStoryMenu(source)
    local f = M.frame or Create()
    if f:IsShown() then f:Hide(); return end
    M.padMode = GamepadMode()
    M.selected = nil
    if M.padMode or source ~= "orb" then EnablePad(f) end
    Place(f)
    f:Show()
    Build()
    -- otevřeno zkratkou: výběr rovnou na první položce, ať jde potvrdit bez myši
    if not M.selected and source ~= "orb" then Select(1) end
end

function K.HideStoryMenu()
    if M.frame and M.frame:IsShown() then M.frame:Hide() end
end

function K.RefreshStoryMenu()
    if M.frame and M.frame:IsShown() then Build() end
end
