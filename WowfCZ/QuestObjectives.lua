-- Překlad krátkých cílů pro pravý tracker i seznam v quest logu (přepínač Cíle v přehledu úkolů).
local _, ns = ...
local LABELS = {
    ["Gozwin's Mechanic's Log"] = "Získat Gozwinův mechanický deník",
    ["Snow Leopard Prowler slain"] = "Zabít sněžného levharta",
}

local function Split(text)
    local prefix, body = text:match("^([%s%-]*)(.-)%s*$")
    local count, label = body:match("^(%d+%s*/%s*%d+)%s+(.+)$")
    if not count then label, count = body:match("^(.-):%s*(%d+%s*/%s*%d+)$") end
    return prefix, label or body, count
end

function ns.QuestObjectiveText(questID, text, index)
    if not ns.IsEnabled() or not ns.ObjectivesCz() or type(text) ~= "string" then return end
    local prefix, label, count = Split(text)
    local data = ns.GetTranslation(questID)
    local shown = data and data.Objectives and data.Objectives[label] or LABELS[label]
    if not shown and not count and data and data.Objective and data.Objective ~= ""
        and index and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard
        and GetNumQuestLeaderBoards(index) == 1 then
        local original = GetQuestLogLeaderBoard(1, index)
        local _, target = Split(original or "")
        if target == label then shown = ns.ExpandVariables(data.Objective) end
    end
    -- Quest bez cílů: deník pod názvem vypíše celý text úkolu (u splněného questu GetQuestLogCompletionText,
    -- který je u takových questů stejný). Nahradíme ho jen při přesné shodě s anglickým textem úkolu,
    -- jiný text splnění („Vrať se za…“) zůstane, překlad pro něj nemáme.
    if not shown and not count and data and data.Objective and data.Objective ~= ""
        and index and GetQuestLogQuestText then
        local _, objective = GetQuestLogQuestText(index)
        if type(objective) == "string" then
            local _, target = Split(objective)
            if target == label then shown = ns.ExpandVariables(data.Objective) end
        end
    end
    if not shown then
        local name = label:match("^Speak with (.+)%.?$") or label:match("^Speak to (.+)%.?$")
        if name then shown = "Promluv si s " .. name:gsub("%.$", "") .. "." end
    end
    if not shown and count then
        local name = label:match("^(.-) slain$")
        if name then
            shown = "Zabít " .. name
        elseif index and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
            for i = 1, GetNumQuestLeaderBoards(index) do
                local original, kind = GetQuestLogLeaderBoard(i, index)
                if original then
                    local _, target = Split(original)
                    if target == label and kind == "item" then shown = "Získat " .. label; break end
                end
            end
        end
    end
    if shown then return prefix .. (count and (count .. " " .. shown) or shown) end
end


local measure

local function Width(fs, text)
    local font, size, flags = fs:GetFont()
    if not font or not UIParent then return end
    measure = measure or UIParent:CreateFontString(nil, "OVERLAY")
    measure:Hide()
    measure:SetFont(font, size, flags)
    measure:SetText(text)
    return measure:GetStringWidth()
end

-- Pomlčka je součástí textu, takže hra zalamuje pod ni. Zalomíme sami a další
-- řádky odsadíme mezerami pod začátek textu: „- 0/1 Získat Gozwinův mechanický“ / „   deník“.
function ns.HangingWrap(fs, text)
    if type(text) ~= "string" then return text end
    local prefix, body = text:match("^(%s*%-%s+)(.-)%s*$")
    local avail = prefix and fs.GetWidth and fs.GetFont and fs:GetWidth()
    if not avail or avail <= 0 or body == "" or body:find("\n", 1, true) then return text end
    local full = Width(fs, text)
    if not full or full <= avail then return text end
    local space = (Width(fs, "a a") or 0) - (Width(fs, "aa") or 0)
    if space <= 0 then return text end
    local pad = string.rep(" ", math.floor(((Width(fs, prefix .. "a") or 0) - (Width(fs, "a") or 0)) / space + 0.5))
    local lines, line = {}, nil
    for word in body:gmatch("%S+") do
        local candidate = line and (line .. " " .. word) or word
        if line and Width(fs, (#lines == 0 and prefix or pad) .. candidate) > avail - 2 then
            lines[#lines + 1] = line
            line = word
        else
            line = candidate
        end
    end
    lines[#lines + 1] = line
    return prefix .. table.concat(lines, "\n" .. pad)
end

-- Výšky řádků deníku addon nikdy nemění (dřív FitHeight: SetHeight na řádky a Contents:Layout()).
-- SetHeight a Layout z addonu zašpiní (taint) rozložení deníku i přehledu úkolů: hra pak v boji hlásí
-- zablokovanou akci nebo chybu „tainted by WowfCZ“ (např. po level upu přes EditMode). Místo toho se
-- český text zapíše už v SetText hry (OnQuestLogSetText níže): hra hned potom měří výšku řádku
-- (QuestLogQuests_AddQuestButton: Text:SetText -> GetHeight / GetStringHeight -> SetHeight), takže
-- si ji spočítá sama podle českého textu.
local logRows = setmetatable({}, { __mode = "k" })

-- Háček SetText (QuestTracker.lua) běží? Pak se řádky moderního deníku překládají jen v něm.
local function Live() return ns.LiveTextHooked == true end

local function TranslateObjectiveRow(fs, questID)
    local original = fs:GetText()
    local index = C_QuestLog and C_QuestLog.GetLogIndexForQuestID
        and C_QuestLog.GetLogIndexForQuestID(questID)
    local shown = original and ns.QuestObjectiveText(questID, original, index)
    if shown and shown ~= original then
        ns.UseCzechFont(fs, "ui")
        shown = ns.HangingWrap(fs, shown)
        fs:SetText(shown)
        logRows[fs] = { original = original, shown = shown }
    elseif logRows[fs] then
        ns.RestoreFont(fs)
        logRows[fs] = nil
    end
end

local function TranslateQuestLog()
    local live = Live() and ns.IsEnabled()
    for fs, previous in pairs(logRows) do
        -- živě přeložené řádky moderního deníku: vrátit jen při vypnutí (jinak by zmizela čeština,
        -- kterou hra už změřila); text pak opraví další překreslení deníku
        if not (live and previous.live) then
            if fs:GetText() == previous.shown then fs:SetText(previous.original) end
            ns.RestoreFont(fs)
            logRows[fs] = nil
        end
    end
    local pool = QuestScrollFrame and QuestScrollFrame.objectiveFramePool
    if not pool or not pool.EnumerateActive then
        if QuestMapFrame or not QuestLogFrame then return end
        local index=GetQuestLogSelection and GetQuestLogSelection()
        if not index and C_QuestLog and C_QuestLog.GetSelectedQuest and C_QuestLog.GetLogIndexForQuestID then
            index=C_QuestLog.GetLogIndexForQuestID(C_QuestLog.GetSelectedQuest())
        end
        if not index or not GetQuestLogTitle then return end
        local _,_,_,header,_,_,_,questID=GetQuestLogTitle(index)
        if header or not questID then return end
        local count=GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(index) or 0
        for i=1,count do
            local fs=_G["QuestLogObjective"..i]
            local original=fs and fs:GetText()
            local shown=original and ns.QuestObjectiveText(questID,original,index)
            if shown and shown~=original then
                ns.UseCzechFont(fs,"ui"); fs:SetText(shown)
                logRows[fs]={original=original,shown=shown}
            end
        end
        return
    end
    for row in pool:EnumerateActive() do
        local fs = row.questID and row.Text
        if fs and row:IsShown() then
            local previous = logRows[fs]
            if previous and previous.live then
                -- hra mohla řádku vrátit font, text zůstal český
                if fs:GetText() == previous.shown then ns.UseCzechFont(fs, "ui") end
            elseif not live then
                -- bez háčku SetText (starší klient): jen text, výšky se neupravují
                TranslateObjectiveRow(fs, row.questID)
            end
        end
    end
end

-- Živý překlad v SetText hry: řádek deníku = Text řádku v QuestScrollFrame (název questu nebo cíl).
-- Volá se pro každý SetText mimo přehled úkolů, proto si řádky pamatuje a nic nealokuje.
local inLog = setmetatable({}, { __mode = "k" })
local logBusy = false

local function LogRow(fs)
    local known = inLog[fs]
    if known ~= nil then return known end
    local scroll = QuestScrollFrame
    if not scroll then return false end -- deník ještě není: nic si nepamatovat
    local row = fs.GetParent and fs:GetParent()
    local found = false
    if row and row.Text == fs then
        local frame = row:GetParent()
        for _ = 1, 4 do
            if not frame then break end
            if frame == scroll or frame == scroll.Contents then found = row; break end
            frame = frame.GetParent and frame:GetParent()
        end
    end
    inLog[fs] = found
    return found
end

local function OnQuestLogSetText(fs)
    if logBusy or (fs.IsForbidden and fs:IsForbidden()) then return end
    local row = LogRow(fs)
    if not row or not ns.IsEnabled() then return end
    local questID = row.questID
    if not questID then return end
    logBusy = true
    local pool = QuestScrollFrame.objectiveFramePool
    if row.Dash or (pool and pool.IsActive and pool:IsActive(row)) then
        TranslateObjectiveRow(fs, questID)
        if logRows[fs] then logRows[fs].live = true end
    elseif row.questLogIndex ~= nil or row.Checkbox or row.Check then
        if ns.TranslateLogTitleLive then ns.TranslateLogTitleLive(row, fs) end
    end
    logBusy = false
end
local SafeOnQuestLogSetText = ns.Safe("text v deníku questů", OnQuestLogSetText)
ns.OnQuestLogSetText = function(fs)
    SafeOnQuestLogSetText(fs)
    logBusy = false -- i po chybě, jinak by se překlad deníku zastavil
end

-- Volá ho Core po překladu názvů, aby jeho obnova fontu recyklovaných řádků nepřebila češtinu.
ns.RefreshQuestLogObjectives = ns.Safe("cíle v quest logu", TranslateQuestLog)
