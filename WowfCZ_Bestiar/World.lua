----------------------------------------------------------------------
-- WoWF.cz – Bestiář ve světě: bestiář se ozve tam, kde hráč tvora potká, ne až v okně.
--
--   tooltip   pod jménem tvora: "Bestiář: nový druh – ještě ho nemáš!", nebo stupeň a počet poznatků
--             ("Vlk – Uloven · poznatky 2/5") a další poznatek, který může splnit ("Další: Ulov ho v noci")
--   jmenovky  zlatý kosočtverec u tvora, kterého ještě nemáš uloveného (u vzácných a bossů modrostříbrný);
--             po ulovení zmizí. Hledaný tvor týdne má červený, dokud za něj nemáš pečeť.
--
-- Jen čtení: nic se nezapisuje a nic se nemění v boji kromě vlastních textur na jmenovkách (ty nejsou chráněné).
-- Když hra tají identitu jednotek (instance), GUID je tajné a nic se neukáže. Vypnout: /bestiar tooltip,
-- /bestiar jmenovky.
----------------------------------------------------------------------

local ADDON, ns = ...
ns = ns or {}
local W = {}
ns.World = W

local ART = "Interface\\AddOns\\WowfCZ_Bestiar\\Art\\"
local NEW_COLOR = { 1, .82, .30 }
local RARE_COLOR = { .62, .84, .98 }
local BOUNTY_COLOR = { 1, .48, .32 }
local TITLE_COLOR = { .93, .80, .52 }
local STAGE_COLOR = { [2] = { .86, .76, .56 }, [3] = { .55, .85, .78 }, [4] = { 1, .86, .45 } }
local HINT_COLOR = { .62, .60, .55 }
-- broušený kosočtverec z atlasu index_glyphs (512×512, řada 3, sloupec 4) jako ikona bloku bestiáře
local ICON = "|T" .. ART .. "index_glyphs.tga:14:14:0:0:512:512:384:512:256:384|t "
-- krátké názvy poznatků do pravého sloupce tooltipu
local SHORT = { kills = "ulovit %d", night = "v noci", variants = "%d varianty", elite = "elitní kus",
    zones = "%d kraje", loot = "kořist", again = "znovu jiný den" }

local function T() return ns.Tracker end
local function Data() return WowfCZ_BestiarData end

local function CardName(card) return card[2] ~= "" and card[2] or card[1] end
local function Special(card) return card[3] == "rare" or card[3] == "boss" end

local function NextGoal(st)
    for _, g in ipairs(st.goals or {}) do
        if not g.done and not g.hidden then return g end
    end
end

local function Short(g)
    local text = string.format(SHORT[g.key] or g.key, g.need or 0)
    if g.need and g.need > 1 and g.key == "kills" then text = text .. string.format(" (%d/%d)", math.min(g.have, g.need), g.need) end
    return text
end

-- Blok bestiáře v tooltipu: { { vlevo, barva, vpravo, barva }, … }; nil = tvor do bestiáře nepatří.
--   ◆ Bestiář · Medvěd                Uloven
--     Poznatky 1/5             další: v noci
function W.TooltipLines(npc)
    local tracker, D = T(), Data()
    if not tracker or not D or not npc then return nil end
    local ref, st = tracker.NpcCard(npc)
    local card = ref and D.cards[ref]
    if not card or not st then return nil end
    if st.stage < 2 then
        -- jméno druhu se neprozradí, dokud ho hráč neuloví
        local special = Special(card)
        if tracker.BountyOpen(ref) then
            return { { ICON .. "Bestiář · " .. CardName(card), TITLE_COLOR, "Hledá se – odměna!", BOUNTY_COLOR } }
        end
        return { { ICON .. "Bestiář", TITLE_COLOR, special and "Vzácný úlovek!" or "Nový druh!",
            special and RARE_COLOR or NEW_COLOR } }
    end
    local lines = { { ICON .. "Bestiář · " .. CardName(card), TITLE_COLOR, tracker.STAGES[st.stage] or "",
        STAGE_COLOR[st.stage] or STAGE_COLOR[2] } }
    if st.goalsTotal > 0 then
        local g = NextGoal(st)
        lines[2] = { string.format("     Poznatky %d/%d · uloveno %d×", st.goalsDone, st.goalsTotal, st.kills), HINT_COLOR,
            g and ("další: " .. Short(g)) or "", HINT_COLOR }
    end
    if tracker.BountyOpen(ref) then
        lines[#lines + 1] = { "     Hledaný tvor týdne", BOUNTY_COLOR, "odměna čeká", BOUNTY_COLOR }
    end
    return lines
end

----------------------------------------------------------------------
-- tooltip
----------------------------------------------------------------------

local function Usable(tooltip)
    return tooltip and not (tooltip.IsForbidden and tooltip:IsForbidden())
end

local function OnUnitTooltip(tooltip)
    if not Usable(tooltip) or not T() or not T().Setting("tooltip") then return end
    local okU, _, unit = pcall(tooltip.GetUnit, tooltip)
    if not okU or type(unit) ~= "string" or (issecretvalue and issecretvalue(unit)) then unit = "mouseover" end
    local lines = W.TooltipLines(T().UnitNpc(unit))
    if not lines then return end
    local firstLine = tooltip:NumLines() + 2
    tooltip:AddLine(" ")  -- odstup od řádků hry a questů
    for _, line in ipairs(lines) do
        local l, r = line[2], line[4]
        tooltip:AddDoubleLine(line[1], line[3], l[1], l[2], l[3], r[1], r[2], r[3])
    end
    if ns.UseFrizTooltip then ns.UseFrizTooltip(tooltip, firstLine) end
    tooltip:Show()  -- přepočítá velikost
end

local function HookTooltip()
    local guarded = function(tooltip) pcall(OnUnitTooltip, tooltip) end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
        and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
            if tooltip == GameTooltip then guarded(tooltip) end
        end)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetUnit", guarded)
    end
end

----------------------------------------------------------------------
-- jmenovky
----------------------------------------------------------------------

local plates = {}  -- token jmenovky → { plate, npc }

local function Mark(plate)
    local mark = rawget(plate, "WowfCZBestiarMark")
    if mark then return mark end
    mark = plate:CreateTexture(nil, "OVERLAY", nil, 7)
    mark:SetTexture(ART .. "index_glyphs.tga")
    mark:SetTexCoord(.75, 1, .5, .75)  -- broušený kosočtverec (řada 3, sloupec 4)
    mark:SetSize(18, 18)
    -- skiny jmenovek (Plater, EllesmereUI) UnitFrame nahrazují nebo skrývají: jen když je to opravdu rám
    local uf = rawget(plate, "UnitFrame")
    local bar = type(uf) == "table" and (rawget(uf, "healthBar") or rawget(uf, "HealthBar"))
    if type(bar) == "table" then mark:SetPoint("RIGHT", bar, "LEFT", -3, 0) else mark:SetPoint("LEFT", plate, "LEFT", -6, 0) end
    -- jemné pulzování, ať značka upoutá, ale neruší
    if mark.CreateAnimationGroup then
        pcall(function()
            local group = mark:CreateAnimationGroup()
            group:SetLooping("BOUNCE")
            local fade = group:CreateAnimation("Alpha")
            fade:SetFromAlpha(1); fade:SetToAlpha(.45); fade:SetDuration(.9)
            mark.pulse = group
        end)
    end
    plate.WowfCZBestiarMark = mark
    return mark
end

local function ShowMark(plate, color)
    local mark = Mark(plate)
    mark:SetVertexColor(color[1], color[2], color[3], 1)
    mark:Show()
    local pulse = rawget(mark, "pulse")
    if pulse and not pulse:IsPlaying() then pulse:Play() end
end

local function HideMark(plate)
    local mark = plate and rawget(plate, "WowfCZBestiarMark")
    if not mark then return end
    local pulse = rawget(mark, "pulse")
    if pulse then pulse:Stop() end
    mark:Hide()
end

local function UpdatePlate(unit)
    local entry = plates[unit]
    if not entry then return end
    local tracker, D = T(), Data()
    local ref, st
    if tracker and entry.npc then ref, st = tracker.NpcCard(entry.npc) end
    local card = ref and D and D.cards[ref]
    local bounty = card and tracker.BountyOpen(ref)
    if card and st and (st.stage < 2 or bounty) and tracker.Setting("plates") then
        ShowMark(entry.plate, bounty and BOUNTY_COLOR or (Special(card) and RARE_COLOR or NEW_COLOR))
    else
        HideMark(entry.plate)
    end
end

local function PlateAdded(unit)
    if not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then return end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not ok or not plate or (plate.IsForbidden and plate:IsForbidden()) then return end
    local npc = T() and T().UnitNpc(unit)
    plates[unit] = { plate = plate, npc = npc }
    UpdatePlate(unit)
end

local function PlateRemoved(unit)
    local entry = plates[unit]
    plates[unit] = nil
    if entry then HideMark(entry.plate) end
end

-- Po změně sbírky (ulovení) nebo nastavení
function W.Refresh(npc)
    for unit, entry in pairs(plates) do
        if not npc or entry.npc == npc then UpdatePlate(unit) end
    end
end

----------------------------------------------------------------------
-- start
----------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, arg)
    if event == "PLAYER_LOGIN" then
        pcall(HookTooltip)
        if T() and T().OnChange then T().OnChange(W.Refresh) end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        pcall(PlateAdded, arg)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        pcall(PlateRemoved, arg)
    end
end)
for _, event in ipairs({ "PLAYER_LOGIN", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED" }) do
    pcall(frame.RegisterEvent, frame, event)
end
