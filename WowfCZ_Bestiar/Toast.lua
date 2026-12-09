----------------------------------------------------------------------
-- WoWF.cz – Bestiář: oznámení o objevu. Tracker posílá objevy až po boji a sloučené (Tracker.OnDiscovery);
-- tady se z nich ukáže jedna kartička nahoře uprostřed: "Nový záznam v bestiáři – Murlok (+2 další)", nebo
-- "Nový poznatek kronikáře – Vlk" se splněným poznatkem a začátkem nově odkryté části zápisu.
-- U vzácných tvorů a bossů je rámeček zlatý. Kliknutí otevře bestiář na té kartě, jinak po chvíli zmizí.
----------------------------------------------------------------------

local ADDON, ns = ...
ns = ns or {}

local SHOW_FOR = 7   -- s
local FADE = 1       -- s
local STAGE_TEXT = { [2] = "Nový záznam v bestiáři", [3] = "Tvor prozkoumán", [4] = "Mistr lovec!" }
local GOAL_TITLE, SECRET_TITLE = "Nový poznatek kronikáře", "Tajný poznatek odhalen!"
local BOUNTY_TITLE = "Odměna vyplacena!"
local SNIPPET = 110  -- znaků z nově odkryté části zápisu
local toast, hideAt, current

function ns.HideDiscoveryToast()
    if toast then toast:Hide() end
    hideAt, current = nil, nil
end

local FONT = ns.FrizQuadrataCZ or "Interface\\AddOns\\WowfCZ_Bestiar\\Fonts\\FRIZQT__.ttf"

local function Create()
    toast = CreateFrame("Button", "WowfCZ_BestiarToast", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    toast:SetSize(370, 64)
    toast:SetPoint("TOP", 0, -150)
    toast:SetFrameStrata("HIGH")
    if toast.SetBackdrop then
        toast:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        toast:SetBackdropColor(.08, .065, .05, .95)
    end
    toast.icon = toast:CreateTexture(nil, "ARTWORK")
    -- ikona i text odshora: kartička roste dolů podle délky úryvku zápisu
    toast.icon:SetSize(44, 44); toast.icon:SetPoint("TOPLEFT", 10, -10)
    toast.title = toast:CreateFontString(nil, "OVERLAY")
    toast.title:SetFont(FONT, 12, ""); toast.title:SetTextColor(.62, .57, .48)
    toast.title:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 10, -2)
    toast.name = toast:CreateFontString(nil, "OVERLAY")
    toast.name:SetFont(FONT, 16, ""); toast.name:SetTextColor(.80, .70, .48)
    toast.name:SetPoint("TOPLEFT", toast.title, "BOTTOMLEFT", 0, -4)
    toast.name:SetWidth(296); toast.name:SetJustifyH("LEFT")
    toast.detail = toast:CreateFontString(nil, "OVERLAY")
    toast.detail:SetFont(FONT, 11, ""); toast.detail:SetTextColor(.78, .72, .62)
    toast.detail:SetPoint("TOPLEFT", toast.name, "BOTTOMLEFT", 0, -4)
    toast.detail:SetWidth(296); toast.detail:SetJustifyH("LEFT"); toast.detail:SetWordWrap(true)
    toast:SetScript("OnClick", function()
        toast:Hide()
        if current and ns.OpenBestiary then ns.OpenBestiary(current) end
    end)
    toast:SetScript("OnUpdate", function(self)
        if not hideAt then return end
        local left = hideAt - GetTime()
        if self:IsMouseOver() then hideAt = GetTime() + FADE + 1; self:SetAlpha(1) return end
        if left <= 0 then self:Hide(); hideAt = nil
        elseif left < FADE then self:SetAlpha(left / FADE) end
    end)
    toast:Hide()
end

local ICONS = {
    beast = "Interface\\Icons\\Ability_Hunter_Pet_Wolf", humanoid = "Interface\\Icons\\INV_Misc_Head_Human_01",
    undead = "Interface\\Icons\\Spell_Shadow_RaiseDead", demon = "Interface\\Icons\\Spell_Shadow_SummonImp",
    dragonkin = "Interface\\Icons\\INV_Misc_Head_Dragon_01", elemental = "Interface\\Icons\\Spell_Fire_Elemental_Totem",
    giant = "Interface\\Icons\\Spell_Nature_EarthElemental_Totem", mechanical = "Interface\\Icons\\INV_Gizmo_02",
    critter = "Interface\\Icons\\Ability_Hunter_BeastTaming", other = "Interface\\Icons\\INV_Misc_QuestionMark",
}

local function Snippet(text)
    if type(text) ~= "string" or text == "" then return nil end
    if #text <= SNIPPET then return text end
    local cut = text:sub(1, SNIPPET):match("^(.*)%s") or text:sub(1, SNIPPET)  -- bez rozpůleného slova (UTF-8)
    return cut .. "…"
end

-- Řádek pod jménem: splněný poznatek a začátek části zápisu, kterou odkryl
local function GoalDetail(card, d)
    local g = d.goals and d.goals[1]
    if not g or not ns.Tracker then return nil end
    local text = "|cffd8b25a" .. ns.Tracker.GoalText(g) .. "|r"
    if #d.goals > 1 then text = text .. "  |cff9a8f7d(+" .. (#d.goals - 1) .. ")|r" end
    local parts = type(card[13]) == "table" and card[13]
    local part = parts and not g.hidden and d.state and parts[d.state.goalsDone]
    local snippet = Snippet(part)
    if snippet then text = text .. "\n|cffb8ad99„" .. snippet .. "“|r" end
    return text
end

local function Show(list)
    if not ns.Tracker.Setting("toast") then return end
    local D = WowfCZ_BestiarData
    -- napřed vyšší stupeň, pak vzácní a bossové, pak poznatky
    table.sort(list, function(a, b)
        if (a.bounty or false) ~= (b.bounty or false) then return a.bounty == true end
        if (a.stage or 0) ~= (b.stage or 0) then return (a.stage or 0) > (b.stage or 0) end
        local ca, cb = D.cards[a.ref], D.cards[b.ref]
        local ra = ca and (ca[3] == "boss" or ca[3] == "rare") and 1 or 0
        local rb = cb and (cb[3] == "boss" or cb[3] == "rare") and 1 or 0
        if ra ~= rb then return ra > rb end
        return #(a.goals or {}) > #(b.goals or {})
    end)
    local first = list[1]
    local card = D and D.cards[first.ref]
    if not card then return end
    if not toast then Create() end
    current = first.ref
    local live = ns.LivePortrait and ns.LivePortrait(toast.icon, card, 2)
    if not live then
        toast.icon:SetTexture(ICONS[card[4]] or ICONS.other)
        toast.icon:SetTexCoord(0, 1, 0, 1); toast.icon:SetVertexColor(1, 1, 1, 1)
    end
    local secret = not first.stage and first.goals[1] and first.goals[1].hidden
    toast.title:SetText(first.bounty and BOUNTY_TITLE or first.stage and STAGE_TEXT[first.stage]
        or (secret and SECRET_TITLE or GOAL_TITLE))
    local name = card[2] ~= "" and card[2] or card[1]
    toast.name:SetText(name .. (#list > 1 and ("  |cff9a8f7d(+" .. (#list - 1) .. " další)|r") or ""))
    -- u prvního ulovení poznatky nepřipomínáme (splní se jich víc naráz); u dalšího zápisu ano
    local detail = first.stage ~= 2 and GoalDetail(card, first) or nil
    if first.bounty then
        detail = "|cffd8b25aHledaný tvor týdne|r · lovecká pečeť č. " .. (first.seals or 1)
    end
    toast.detail:SetText(detail or "")
    toast.detail:SetShown(detail ~= nil)
    -- výška podle skutečného textu (úryvek zápisu se zalomí do víc řádků)
    local height = 30 + toast.title:GetStringHeight() + toast.name:GetStringHeight()
        + (detail and toast.detail:GetStringHeight() + 4 or 0)
    toast:SetHeight(math.max(64, math.ceil(height)))
    -- Svítí-li zrovna upozornění kroniky (stejné místo nahoře), postavit se pod něj (pevná poloha, ne kotva).
    local other = _G.WowfCZ_KronikaAlert
    local below = other and other:IsShown() and other:GetBottom()
    toast:ClearAllPoints()
    if below then toast:SetPoint("TOP", UIParent, "BOTTOM", 0, below - 6)
    else toast:SetPoint("TOP", 0, -150) end
    local special = card[3] == "boss" or card[3] == "rare" or first.stage == 4 or secret or first.bounty
    if toast.SetBackdropBorderColor then
        if special then toast:SetBackdropBorderColor(.72, .57, .23, 1) else toast:SetBackdropBorderColor(.49, .45, .40, 1) end
    end
    toast:SetAlpha(1); toast:Show()
    hideAt = GetTime() + SHOW_FOR + (detail and 2 or 0)
    -- zvuk ulovení (Settings.lua) právě zazněl: oznámení ho nezdvojuje
    local killSound = ns.Settings and ns.Settings.KillSoundJustPlayed()
    if PlaySound and SOUNDKIT and not killSound then
        local sound
        if special then sound = SOUNDKIT.UI_EPICLOOT_TOAST or SOUNDKIT.IG_QUEST_LOG_OPEN
        elseif not first.stage then sound = SOUNDKIT.IG_ABILITY_PAGE_TURN or SOUNDKIT.IG_QUEST_LOG_OPEN
        else sound = SOUNDKIT.IG_QUEST_LOG_OPEN end
        pcall(PlaySound, sound or 875)
    end
end

if ns.Tracker then ns.Tracker.OnDiscovery(Show) end
