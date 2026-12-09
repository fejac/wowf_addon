-- Tlačítko dabingu za názvem questu ve sledovači vpravo: ObjectiveTracker, WatchFrame (starší klienti),
-- QuestWatchFrame (Era) i sledovač Questie, podle toho, který je vidět. Tlačítko samo: QuestVoiceButton.lua.
-- Přepočet běží jen po překreslení sledovače nebo změně jeho textu (háček SetText v QuestTracker.lua),
-- žádné tikání na pozadí.
local _, ns = ...
local Voice = WowfCZVoice
local QVB = ns.QuestVoiceButton
local Plain = QVB.Plain
local hooked = {}
local seen, shown = {}, {}       -- tlačítka z tohoto / minulého průchodu
local pending, afterCombat = false, false

-- PrehrajQuest dělá totéž: dvě ikonky by se překrývaly, dokud je zapnutý, ustoupí WoWF.cz
local function OtherAddon()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("PrehrajQuest"))
        or (IsAddOnLoaded and IsAddOnLoaded("PrehrajQuest"))
    return loaded and not (type(PrehrajQuestDB) == "table" and PrehrajQuestDB.enabled == false) or false
end
ns.TrackerVoiceConflict = OtherAddon

local function Offer(row, header, questID, resolve, parent, after)
    if not (questID and Voice.FirstClip(questID)) then return end
    local b = QVB.For(row, resolve, parent)
    if not b then
        afterCombat = true -- nový rám pod chráněným rámem až po boji
        return
    end
    QVB.Place(b, header, parent or row, after)
    QVB.Show(b, questID)
    seen[b] = true
end

-- ObjectiveTracker: bloky questů podle questID
local function BlockQuest(block) return tonumber(Plain(block.id)) end

local function OfferBlock(block)
    if block.HeaderText and block:IsShown() then
        Offer(block, block.HeaderText, QVB.ValidQuest(BlockQuest(block)), BlockQuest)
    end
end

local function ObjectiveTracker()
    if ObjectiveTrackerFrame and ObjectiveTrackerFrame:IsVisible() and ns.EachTrackerQuestBlock then
        ns.EachTrackerQuestBlock(OfferBlock)
    end
end

-- WatchFrame: odkazová tlačítka nesou index sledování a řádky (první = název)
local function WatchFrameQuests()
    if not (WatchFrame and WatchFrame:IsVisible() and GetQuestIndexForWatch) then return end
    for _, button in pairs(WATCHFRAME_LINKBUTTONS or {}) do
        if button.type == "QUEST" and button:IsShown() then
            local line = button.lines and button.lines[button.startLine]
            local fs = line and (line.text or line.Text)
            if fs then
                local _, id = ns.TrackerQuestInfo(GetQuestIndexForWatch(button.index))
                local parent = line.GetFrameLevel and line or WatchFrame
                Offer(line, fs, QVB.ValidQuest(id), nil, parent)
            end
        end
    end
end

-- QuestWatchFrame (Era): řádky QuestWatchLineN bez vazby na quest; název se najde podle textu,
-- v pořadí sledovaných questů (po názvu následují jeho cíle)
local function QuestWatchQuests()
    if not (QuestWatchFrame and QuestWatchFrame:IsVisible() and GetNumQuestWatches and GetQuestIndexForWatch) then
        return
    end
    local nextLine = 1
    for i = 1, GetNumQuestWatches() do
        local english, id = ns.TrackerQuestInfo(GetQuestIndexForWatch(i))
        if type(english) == "string" and english ~= "" then
            for n = nextLine, 60 do
                local fs = _G["QuestWatchLine" .. n]
                if not fs then break end
                local text = fs:IsShown() and Plain(fs:GetText())
                if type(text) == "string" and text:find(english, 1, true) then
                    Offer(fs, fs, QVB.ValidQuest(id), nil, QuestWatchFrame)
                    nextLine = n + 1
                    break
                end
            end
        end
    end
end

-- Questie: řádek = popisek label + vlastní SetMode; quest v poli Quest (jen čtení přes rawget)
local function QuestieQuest(row)
    if rawget(row, "mode") ~= "quest" then return nil end
    local quest = rawget(row, "Quest")
    return type(quest) == "table" and tonumber(Plain(quest.Id)) or nil
end

local function WalkQuestie(frame, depth)
    for _, child in ipairs({ frame:GetChildren() }) do
        local label = rawget(child, "label")
        if label ~= nil and type(rawget(child, "SetMode")) == "function" then
            if child:IsShown() then Offer(child, label, QVB.ValidQuest(QuestieQuest(child)), QuestieQuest) end
        elseif depth < 6 then
            WalkQuestie(child, depth + 1)
        end
    end
end

local function Refresh()
    pending = false
    wipe(seen)
    if QVB.Enabled() and not OtherAddon() then
        ObjectiveTracker()
        WatchFrameQuests()
        QuestWatchQuests()
        if Questie_BaseFrame and Questie_BaseFrame:IsVisible() then WalkQuestie(Questie_BaseFrame, 0) end
    end
    for b in pairs(shown) do
        if not seen[b] then
            QVB.Hide(b)
            shown[b] = nil
        end
    end
    for b in pairs(seen) do shown[b] = true end
end

local SafeRefresh = ns.Safe("tlačítka dabingu ve sledovači", Refresh)
local function RunPending()
    SafeRefresh()
    pending = false -- i po chybě, jinak by se další přepočet už nenaplánoval
end

-- Až po překreslení (další snímek); volá se i z háčku SetText, proto bez alokací
local function Schedule()
    if pending or not C_Timer then return end
    pending = true
    C_Timer.After(0, RunPending)
end
ns.TrackerTextChanged = Schedule
ns.RefreshTrackerVoice = Schedule

local function Hook(key, tbl, method)
    if hooked[key] then return end
    if tbl == nil then
        if type(_G[method]) ~= "function" then return end
        hooksecurefunc(method, Schedule)
    else
        if type(tbl) ~= "table" or type(tbl[method]) ~= "function" then return end
        hooksecurefunc(tbl, method, Schedule)
    end
    hooked[key] = true
end

local MODULES = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker",
    "QUEST_TRACKER_MODULE", "CAMPAIGN_QUEST_TRACKER_MODULE" }

local function Install()
    Hook("ObjectiveTracker_Update", nil, "ObjectiveTracker_Update")
    Hook("WatchFrame_Update", nil, "WatchFrame_Update")
    Hook("QuestWatch_Update", nil, "QuestWatch_Update")
    Hook("ObjectiveTrackerFrame:Update", ObjectiveTrackerFrame, "Update")
    for _, name in ipairs(MODULES) do Hook(name, _G[name], "Update") end
    -- modul Questie bez QuestieLoader:ImportModule (ten by si neznámý modul sám založil)
    local modules = type(QuestieLoader) == "table" and rawget(QuestieLoader, "_modules")
    local tracker = type(modules) == "table" and rawget(modules, "QuestieTracker")
    Hook("QuestieTracker:Update", tracker, "Update")
    Hook("QuestieTracker:UpdateFormatting", tracker, "UpdateFormatting")
    Schedule()
end

local function NoteConflict()
    if not OtherAddon() or WowfCZ_DB.prehrajQuestNoted then return end
    WowfCZ_DB.prehrajQuestNoted = true
    ns.Print("Addon PrehrajQuest už není potřeba: tlačítko dabingu ve sledovači questů (i u Questie) má teď "
        .. "přímo WoWF.cz. Až PrehrajQuest v seznamu addonů vypneš, ukáže se tlačítko WoWF.cz.")
end

table.insert(ns.loginHooks, { "dabing ve sledovači", function() Install(); NoteConflict() end })
Voice.Listen(Schedule) -- zapnutí / vypnutí dabingu, nově dostupné nahrávky
local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "PLAYER_REGEN_ENABLED" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", ns.Safe("dabing ve sledovači", function(_, event)
    if event == "ADDON_LOADED" then
        Install()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if afterCombat then
            afterCombat = false
            Schedule()
        end
    else
        Schedule()
    end
end))
