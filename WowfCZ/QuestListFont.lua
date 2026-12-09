-- Modern quest rows can receive a native font after all layout hooks/timers.
-- Repair only translated visible titles, immediately before drawing. Do not
-- replace native font objects globally or rewrite the row's text/anchors.
--
-- Běží každý snímek, takže nesmí tvořit odpad (paměť addonu by stále rostla):
-- * pool:EnumerateActive() tvoří při každém volání nový iterátor (~190 B) - řádky si proto
--   pamatujeme a seznam obnovíme jen po přestavění deníku (QuestLogQuests_Update), po jeho
--   otevření a pro jistotu jednou za sekundu;
-- * český název (ExpandVariables = gsub) se skládá jen při změně textu/questu v řádku;
-- * font se porovnává s tím, co hra vrátila po našem nastavení - bez převodu cesty na malá písmena.
local _, ns = ...
local applied = setmetatable({}, { __mode="k" })   -- FontString -> cesta fontu po našem nastavení
local lastText = setmetatable({}, { __mode="k" })  -- FontString -> text, pro který platí lastMatch
local lastID = setmetatable({}, { __mode="k" })
local lastMatch = setmetatable({}, { __mode="k" })
local lastState, lastEnabled, lastLang, lastFont  -- nastavení, pro které platí lastMatch/applied
local FORCE = ""  -- applied: font se má nastavit znovu (změna nastavení)
local REBUILD_EVERY = 1  -- s; pojistka, kdyby hra řádky přidala bez QuestLogQuests_Update

local rows, rowCount = {}, 0   -- naposledy zjištěné aktivní řádky poolu
local dirty, rebuiltAt, wasVisible, hooked = true, 0, false, false

local function Matches(row, fs, text)
    if lastText[fs] == text and lastID[fs] == row.questID then return lastMatch[fs] end
    local data = row.questID and ns.GetTranslation(row.questID)
    local cz = ns.IsEnabled() and data and ns.QuestTitle(data)
    local match = cz and type(text)=="string" and not (issecretvalue and issecretvalue(text))
        and text:find(cz,1,true) and true or false
    lastText[fs], lastID[fs], lastMatch[fs] = text, row.questID, match
    return match
end

local function Row(row)
    local fs = row.Text or row.text
    if row:IsShown() and fs and fs.GetFont and fs.GetText then
        if Matches(row, fs, fs:GetText()) then
            local path = fs:GetFont()
            if applied[fs] == nil or applied[fs] == FORCE or path ~= applied[fs] then
                ns.UseCzechFont(fs,"ui")
                applied[fs] = fs:GetFont() or FORCE
            end
        elseif applied[fs] then
            ns.RestoreFont(fs)
            applied[fs] = nil
        end
    end
end

local function Rebuild(pool)
    local t = ns.MemOn and ns.MemOn() and collectgarbage("count")
    local n = 0
    for row in pool:EnumerateActive() do
        n = n + 1
        rows[n] = row
    end
    for i = n + 1, rowCount do rows[i] = nil end
    rowCount, dirty, rebuiltAt = n, false, GetTime()
    if t then ns.MemMark("deník: obnova seznamu řádků", t) end
end

local function Refresh()
    local pool = QuestScrollFrame and QuestScrollFrame.titleFramePool
    local window = QuestMapFrame or QuestLogFrame
    -- IsVisible, ne IsShown: QuestMapFrame je "shown" i při zavřené mapě (skrytý je jeho rodič)
    if not pool or not window or not window:IsVisible() then
        wasVisible = false
        return
    end
    if not wasVisible then
        wasVisible, dirty = true, true
        -- háček až teď: mapa s deníkem se může načíst později než addon
        if not hooked and QuestLogQuests_Update then
            hooked = true
            hooksecurefunc("QuestLogQuests_Update", function() dirty = true end)
        end
    end
    local enabled, lang, font = ns.IsEnabled(), WowfCZ_DB.titleLang, WowfCZ_DB.uiFont
    if enabled ~= lastEnabled or lang ~= lastLang or font ~= lastFont or not lastState then
        lastState, lastEnabled, lastLang, lastFont = true, enabled, lang, font
        wipe(lastText)
        for fs in pairs(applied) do applied[fs] = FORCE end
    end
    if dirty or GetTime() - rebuiltAt > REBUILD_EVERY then Rebuild(pool) end
    -- uvolněné řádky jsou skryté - Row je přeskočí, než se seznam obnoví
    for i = 1, rowCount do Row(rows[i]) end
end

local monitor = CreateFrame("Frame")
monitor:SetScript("OnUpdate",ns.Safe("font názvů v otevřeném deníku",Refresh))
