-- Tlačítko dabingu přímo u řádku deníku (Classic i seznam u mapy). Tlačítko samo: QuestVoiceButton.lua.
-- Název ani ostatní prvky řádku se nepřesouvají ani nezužují: tlačítko se jen ukotví za konec názvu
-- (a za fajfku sledování), řádek bez textu názvu (Classic) ho má vlevo vedle sebe.
local _, ns = ...
local Voice = WowfCZVoice
local QVB = ns.QuestVoiceButton
local hooked = {}
local seen, shown = {}, {}

local function UpdateRow(row, questID, isHeader)
    if isHeader or not questID or not Voice.FirstClip(questID) then return end
    local b = QVB.Get(row)
    -- Tentýž řádek může být dostupný klasickým seznamem i poolem názvů.
    if b and seen[b] then return end
    b = b or QVB.For(row)
    if not b then return end
    if row.Text then
        QVB.Place(b, row.Text, row, row.Check)
    else
        b:SetSize(16, 16)
        b:ClearAllPoints()
        b:SetPoint("RIGHT", row, "LEFT", -2, 0)
    end
    QVB.Show(b, questID)
    seen[b] = true
end

local function Refresh()
    wipe(seen)
    if QVB.Enabled() then
        -- Classic recykluje řádky; ID je potřeba vždy odvodit z aktuálního offsetu.
        if GetQuestLogTitle then
            local offset = FauxScrollFrame_GetOffset and QuestLogListScrollFrame
                and FauxScrollFrame_GetOffset(QuestLogListScrollFrame) or 0
            for i = 1, QUESTS_DISPLAYED or 50 do
                local row = _G["QuestLogTitle" .. i]
                if row and row:IsShown() then
                    local _, _, _, isHeader, _, _, _, eighth, ninth = GetQuestLogTitle(offset + i)
                    local questID = type(ninth) == "number" and ninth or (type(eighth) == "number" and eighth)
                    if not questID and GetQuestLink then
                        local link = GetQuestLink(offset + i)
                        questID = link and tonumber(link:match("quest:(%d+)"))
                    end
                    UpdateRow(row, questID, isHeader)
                end
            end
        end
        -- Názvy i cíle mají questID. Pool názvů je odliší bez odhadování podle ID.
        if QuestScrollFrame and QuestScrollFrame.titleFramePool then
            for row in QuestScrollFrame.titleFramePool:EnumerateActive() do
                if row:IsShown() then UpdateRow(row, row.questID, row.isHeader) end
            end
        else
            local function Walk(frame, depth)
                if not frame or depth > 4 or not frame.GetChildren then return end
                for _, row in ipairs({ frame:GetChildren() }) do
                    if row.questID and row.Text and row.Check and row:IsShown() then
                        UpdateRow(row, row.questID, row.isHeader)
                    else
                        Walk(row, depth + 1)
                    end
                end
            end
            Walk(QuestScrollFrame and (QuestScrollFrame.Contents or QuestScrollFrame), 0)
        end
    end
    for b in pairs(shown) do
        if not seen[b] then
            QVB.Hide(b)
            shown[b] = nil
        end
    end
    for b in pairs(seen) do shown[b] = true end
end

local SafeRefresh = ns.Safe("dabing v deníku questů", Refresh)
ns.RefreshQuestLogVoice = SafeRefresh
local refreshPending = false
local function RefreshAfterLayout()
    SafeRefresh()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0, function()
        refreshPending = false
        SafeRefresh()
    end)
end
local function Install()
    for _, name in ipairs({ "QuestLog_Update", "QuestLogQuests_Update",
        "QuestMapFrame_UpdateAll", "QuestMapFrame_CloseQuestDetails",
        "QuestMapLogTitleButton_OnMouseUp" }) do
        if not hooked[name] and type(_G[name]) == "function" then
            hooksecurefunc(name, RefreshAfterLayout)
            hooked[name] = true
        end
    end
    SafeRefresh()
end

table.insert(ns.loginHooks, { "dabing v deníku questů", Install })
Voice.Listen(SafeRefresh)
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", ns.Safe("načtení dabingu v deníku", Install))
