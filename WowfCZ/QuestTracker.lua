-- Pravý přehled úkolů používá vlastní řádky, nezávislé na quest logu.
-- Starší klienti mají WatchFrame, novější ObjectiveTracker s bloky podle questID.
local _, ns = ...
local translated = setmetatable({}, { __mode = "k" })
local hooked = {}
local MODULES = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker",
    "QUEST_TRACKER_MODULE", "CAMPAIGN_QUEST_TRACKER_MODULE" }

local function QuestInfo(index)
    if not index then return end
    if GetQuestLogTitle then
        local title, _, _, _, _, _, _, eighth, ninth = GetQuestLogTitle(index)
        -- Classic vrací ID osmé, starší klienti deváté (za isDaily).
        local id = type(eighth) == "number" and eighth > 0 and eighth
            or (type(ninth) == "number" and ninth > 0 and ninth)
        if not id and GetQuestLink then
            local link = GetQuestLink(index)
            id = link and tonumber(link:match("quest:(%d+)"))
        end
        if id then return title, id end
    end
    if C_QuestLog and C_QuestLog.GetInfo then
        local info = C_QuestLog.GetInfo(index)
        if info then return info.title, info.questID end
    end
end

ns.TrackerQuestInfo = QuestInfo

local function Forbidden(frame)
    return frame.IsForbidden and frame:IsForbidden()
end

local function Restore(fs, previous)
    if Forbidden(fs) then return end
    if fs:GetText() == previous.shown then fs:SetText(previous.original) end
    ns.RestoreFont(fs)
    translated[fs] = nil
end

-- Nadpis nahradí jen anglický název (zachová prefix úrovně), cíl přeloží celý.
-- Výšky rámců přehledu addon nikdy nemění: SetHeight z addonu zašpiní (taint) rozložení
-- trackeru, ten pak přestane překreslovat a kliknutí na quest hlásí zablokovanou akci.
-- Místo toho se český text zapíše už v SetText hry (viz níže), takže si výšku řádku
-- i bloku spočítá rozhraní samo podle českého textu.
-- noWrap: řádek, jehož šířku si počítá cizí sledovač (Questie) - bez vlastního zalomení
local function TranslateText(fs, english, title, id, index, objective, noWrap, source)
    if not fs or Forbidden(fs) then return end
    local current = fs.GetText and fs:GetText()
    local original = source or current
    if type(original) ~= "string" then return end
    local shown
    if title and english and english ~= "" then
        local first, last = original:find(english, 1, true)
        if first then
            shown = original:sub(1, first - 1) .. title .. original:sub(last + 1)
        end
    end
    if not shown and objective and ns.QuestObjectiveText then
        shown = ns.QuestObjectiveText(id, original, index)
    end
    if shown and shown ~= original then
        ns.UseCzechFont(fs, "ui")
        if objective and not noWrap and ns.HangingWrap then shown = ns.HangingWrap(fs, shown) end
        if current ~= shown then fs:SetText(shown) end
        translated[fs] = { original = original, shown = shown, live = noWrap }
    elseif source and current ~= source then
        -- I nepřeložený cíl musí ukazovat aktuální postup.
        fs:SetText(source)
    end
end

local function QuestTitle(id)
    local data = id and ns.GetTranslation(id)
    return data and ns.TitleMode() ~= "en" and ns.QuestTitle(data)
end

local function TranslateWatchFrame()
    if not GetQuestIndexForWatch then return end
    for _, button in pairs(WATCHFRAME_LINKBUTTONS or {}) do
        if button.type == "QUEST" and button:IsShown() then
            local index = GetQuestIndexForWatch(button.index)
            local english, id = QuestInfo(index)
            local title = QuestTitle(id)
            for i = button.startLine, button.lastLine or button.startLine do
                local line = button.lines and button.lines[i]
                TranslateText(line and (line.text or line.Text), english, title, id, index,
                    i > button.startLine)
            end
        end
    end
end

-- usedBlocks bývá [questID] = blok, v novějších verzích [šablona][questID] = blok.
local function EachBlock(blocks, fn)
    for _, value in pairs(blocks or {}) do
        if type(value) == "table" then
            if value.HeaderText then
                fn(value)
            else
                for _, block in pairs(value) do
                    if type(block) == "table" and block.HeaderText then fn(block) end
                end
            end
        end
    end
end

local function TranslateBlock(block)
    if Forbidden(block) then return end
    local id = tonumber(block.id)
    if not id then return end
    local index = C_QuestLog and C_QuestLog.GetLogIndexForQuestID
        and C_QuestLog.GetLogIndexForQuestID(id)
    local english = C_QuestLog and C_QuestLog.GetTitleForQuestID
        and C_QuestLog.GetTitleForQuestID(id)
    if not english then english = QuestInfo(index) end
    TranslateText(block.HeaderText, english, QuestTitle(id), id, index, false)
    local count = index and index > 0 and GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(index) or 0
    for key, line in pairs(block.usedLines or block.lines or {}) do
        if type(line) == "table" and line.Text then
            -- Moderní Blizzard tracker klíčuje cíle indexem leaderboardu. Speciální
            -- řádky (Waypoint, Money, QuestComplete...) mají jiné klíče. Staré .lines
            -- nemají tuto záruku. Čteme quest log, nikdy počet předmětů v batohu.
            local source
            if block.usedLines and type(key) == "number" and key >= 1 and key <= count
                and key == math.floor(key) and GetQuestLogLeaderBoard then
                source = GetQuestLogLeaderBoard(key, index, true)
                if type(source) ~= "string" or source == "" then source = nil end
            end
            TranslateText(line.Text, nil, nil, id, index, true, false, source)
        end
    end
end

local function EachQuestBlock(fn)
    for _, name in ipairs(MODULES) do
        local module = _G[name]
        if type(module) == "table" then EachBlock(module.usedBlocks, fn) end
    end
end
ns.EachTrackerQuestBlock = EachQuestBlock -- ikonky dabingu (TrackerVoice.lua)

local function TranslateObjectiveTracker() EachQuestBlock(TranslateBlock) end

-- Vypínač v nastavení (Jazyk): bez něj se do textů přehledu nezapisuje vůbec nic (text ani písmo)
local function On() return ns.IsEnabled() and WowfCZ_DB.trackerTranslate ~= false end

local busy = false
local function Translate()
    busy = true
    local enabled = On()
    for fs, previous in pairs(translated) do
        -- řádky Questie se překládají jen při jejich SetText; vrátit je jen při vypnutí překladu
        if not previous.live or not enabled then Restore(fs, previous) end
    end
    if enabled then
        TranslateWatchFrame()
        TranslateObjectiveTracker()
    end
    busy = false
end

-- Řádky nového trackeru: hra volá SetText a hned potom měří výšku textu. Háček na SetText
-- proto podstrčí český text dřív, než se měří - rozložení pak sedí bez zásahu do výšek.
local ROOTS = { "ObjectiveTrackerFrame", "WatchFrame", "QuestWatchFrame", "Questie_BaseFrame" }
local inTracker = setmetatable({}, { __mode = "k" })

-- SetText běží i pro cizí rámy. Přístupný popisek může mít nepřístupného rodiče.
local function TrackerParent(frame)
    if Forbidden(frame) then return nil, false end
    local getParent = frame.GetParent
    if not getParent then return nil, true end
    local ok, parent = pcall(getParent, frame)
    if not ok or (parent and Forbidden(parent)) then return nil, false end
    return parent, true
end

local function IsTrackerText(fs)
    local known = inTracker[fs]
    if known ~= nil then return known end
    local roots = {}
    for _, name in ipairs(ROOTS) do if _G[name] then roots[_G[name]] = true end end
    local frame, found = fs, false
    for _ = 1, 12 do
        local readable
        frame, readable = TrackerParent(frame)
        if not readable then return end -- při příštím SetText může být rám zase přístupný
        if not frame then break end
        if roots[frame] then found = true; break end
    end
    -- Dokud tracker neexistuje, nic si nepamatovat - rodiče se ještě můžou změnit.
    if found or next(roots) then inTracker[fs] = found end
    return found
end

-- Blok questu je rodič nadpisu, cíle jsou o úroveň níž (řádek -> blok).
local function OwningBlock(fs)
    local frame = fs
    for _ = 1, 3 do
        frame = TrackerParent(frame)
        if not frame then return end
        if frame.HeaderText and tonumber(frame.id) then return frame end
    end
end

-- Jen bloky questů - achievementy a scénáře mají taky číselné id.
local function IsQuestBlock(block)
    local found = false
    for _, name in ipairs(MODULES) do
        local module = _G[name]
        if type(module) == "table" then
            EachBlock(module.usedBlocks, function(b) if b == block then found = true end end)
        end
        if found then return true end
    end
    return false
end

-- Řádek sledovače Questie: popisek label + vlastní SetMode (questy, cíle, zóny…). Jen se čte.
local function QuestieRow(fs)
    if not Questie_BaseFrame then return nil end
    local frame = fs
    for _ = 1, 2 do
        frame = TrackerParent(frame)
        if not frame then return nil end
        if rawget(frame, "label") == fs and type(rawget(frame, "SetMode")) == "function" then return frame end
    end
end

local function TranslateQuestie(row, fs)
    local mode, quest = rawget(row, "mode"), rawget(row, "Quest")
    local id = type(quest) == "table" and tonumber(quest.Id)
    if not id or (mode ~= "quest" and mode ~= "objective") then return end
    local index = C_QuestLog and C_QuestLog.GetLogIndexForQuestID
        and C_QuestLog.GetLogIndexForQuestID(id)
    if mode == "quest" then
        local english = type(quest.name) == "string" and quest.name
            or (C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id))
            or QuestInfo(index)
        TranslateText(fs, english, QuestTitle(id), id, index, false, true)
    else
        TranslateText(fs, nil, nil, id, index, true, true)
    end
end

local function OnTrackerSetText(fs)
    if busy then return end
    if not IsTrackerText(fs) then return end
    -- Nový zápis hry ruší starý snímek i tehdy, když nový text nemá překlad
    -- (dokončení cíle, jiný quest nebo přepnutí jazyka).
    if translated[fs] then
        ns.RestoreFont(fs)
        translated[fs] = nil
    end
    -- ikonky dabingu: řádek mohl připadnout jinému questu (jen naplánuje, nic nealokuje)
    if ns.TrackerTextChanged then ns.TrackerTextChanged() end
    if not On() then return end
    local row = QuestieRow(fs)
    if row then
        busy = true
        TranslateQuestie(row, fs)
        busy = false
        return
    end
    local block = OwningBlock(fs)
    if not block or not IsQuestBlock(block) then return end
    local id = tonumber(block.id)
    local index = C_QuestLog and C_QuestLog.GetLogIndexForQuestID
        and C_QuestLog.GetLogIndexForQuestID(id)
    busy = true
    if fs == block.HeaderText then
        local english = C_QuestLog and C_QuestLog.GetTitleForQuestID
            and C_QuestLog.GetTitleForQuestID(id)
        if not english then english = QuestInfo(index) end
        TranslateText(fs, english, QuestTitle(id), id, index, false)
    else
        TranslateText(fs, nil, nil, id, index, true)
    end
    busy = false
end
local SafeOnTrackerSetText = ns.Safe("text v přehledu úkolů", OnTrackerSetText)

local liveHooked = false
local function InstallLiveHook()
    if liveHooked or not (UIParent and UIParent.CreateFontString) then return end
    local probe = UIParent:CreateFontString()
    local methods = probe and getmetatable(probe)
    methods = methods and methods.__index
    if type(methods) ~= "table" or type(methods.SetText) ~= "function" then return end
    -- Háček běží pro každý SetText v celém rozhraní: známé řádky mimo tracker hned končí.
    hooksecurefunc(methods, "SetText", function(fs)
        if busy or Forbidden(fs) then return end
        if inTracker[fs] ~= false then
            SafeOnTrackerSetText(fs)
            busy = false -- i po chybě, jinak by se překlad přehledu zastavil
        end
        -- řádky deníku (QuestObjectives.lua): stejný princip, český text před měřením výšky
        if inTracker[fs] == false and ns.OnQuestLogSetText then ns.OnQuestLogSetText(fs) end
    end)
    liveHooked = true
    ns.LiveTextHooked = true
end

local SafeTranslate = ns.Safe("názvy v přehledu úkolů", Translate)
ns.RefreshQuestTracker = function()
    if busy then return end
    SafeTranslate()
    busy = false
end

-- SetText/Update nejsou zdroj postupu: pokud hra vynechá překreslení, zůstane
-- v řádku staré 2/9. Události sloučíme do jednoho čtení quest logu po jejich
-- zpracování hrou. Bez pollingu, volání Blizzard Update/MarkDirty a změn layoutu.
local pending = false
local function ScheduleRefresh()
    if pending or not On() then return end
    if not (C_Timer and C_Timer.After) then ns.RefreshQuestTracker(); return end
    pending = true
    C_Timer.After(0, function()
        pending = false
        ns.RefreshQuestTracker()
    end)
end

local function Install()
    InstallLiveHook()
    for _, name in ipairs({ "WatchFrame_Update", "WatchFrame_UpdateQuests", "ObjectiveTracker_Update" }) do
        if not hooked[name] and type(_G[name]) == "function" then
            hooksecurefunc(name, ns.RefreshQuestTracker)
            hooked[name] = true
        end
    end
    -- Moduly nového trackeru se překreslují samostatně, bez globální funkce.
    for _, name in ipairs(MODULES) do
        local module = _G[name]
        if not hooked[name] and type(module) == "table" and type(module.Update) == "function" then
            hooksecurefunc(module, "Update", ns.RefreshQuestTracker)
            hooked[name] = true
        end
    end
    ns.RefreshQuestTracker()
end

table.insert(ns.loginHooks, { "přehled úkolů", Install })
-- Rozhraní může být načteno až později jiným addonem.
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_UPDATE", "QUEST_WATCH_LIST_CHANGED",
    "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "BAG_UPDATE_DELAYED" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", ns.Safe("aktualizace přehledu úkolů", function(_, event)
    if event == "ADDON_LOADED" or event == nil then Install() else ScheduleRefresh() end
end))
