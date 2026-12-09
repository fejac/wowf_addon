-- Tlačítko dabingu u questu: sledovač vpravo (TrackerVoice.lua) i seznam deníku (QuestQueue.lua).
-- Levé tlačítko: pustit hned / zastavit; pravé: zařadit do fronty / vyřadit z ní.
-- Barva ukazuje stav: šedá v klidu, modrá ve frontě, zlatá a pulzuje, když quest mluví.
--
-- Tlačítko je vlastní rám, potomek řádku (schová se s ním), jen ukotvený k textu názvu. Ovladačem
-- (Forever) se na něj dá najet a stisknout ho jako na běžné tlačítko okna. Do rámů
-- Blizzardu se nic nezapisuje (pole, text, kotvy, rozměry): změna rozložení z addonu zašpiní (taint)
-- přepočet okna, ten pak v boji nesmí hýbat chráněnými tlačítky (předměty questů) a hra hlásí
-- zablokovanou akci. Řádek -> tlačítko je proto ve vlastní tabulce, ne v poli řádku.
-- Postup ikonky za konec názvu převzat z addonu PrehrajQuest (Jan Čeněk, MIT).
local _, ns = ...
local Voice = WowfCZVoice

local SPEAKER_ATLASES = { "chatframe-button-icon-speaker-on", "voicechat-icon-speaker" }
local SPEAKER_FILE = "Interface\\Common\\VoiceChat-Speaker"

local QVB = {}
ns.QuestVoiceButton = QVB
local all = {}                                   -- všechna tlačítka (přebarvení při změně přehrávání)
local byRow = setmetatable({}, { __mode = "k" })  -- řádek -> tlačítko
local measure                                    -- neviditelný FontString na měření zalomeného názvu

-- Hodnota z rámu Blizzardu; tajenou (secret value) addon nesmí ani porovnat, bere se jako žádná
local function Plain(v)
    if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
    return v
end
QVB.Plain = Plain

function QVB.Enabled()
    return WowfCZ_DB.voiceQuestButtons ~= false and Voice.Enabled()
end

-- Quest, který má nahrávku a je v deníku (bloky se recyklují, stejné číslo může mít úspěch)
function QVB.ValidQuest(id)
    id = Plain(id)
    if type(id) ~= "number" or id <= 0 then return nil end
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        if not C_QuestLog.GetLogIndexForQuestID(id) then return nil end
    elseif GetQuestLogIndexByID and (GetQuestLogIndexByID(id) or 0) == 0 then
        return nil
    end
    return id
end

local function Paint(b)
    local state = b.questID and Voice.QuestState(b.questID)
    local over = b:IsMouseOver()
    local playing = state == "playing"
    b.icon:SetDesaturated(not (playing or state == "paused"))
    if playing or state == "paused" then
        b.icon:SetVertexColor(1, 0.82, 0)
    elseif state == "queued" then
        b.icon:SetVertexColor(0.55, 0.72, 1)
    else
        local v = over and 1 or 0.8
        b.icon:SetVertexColor(v, v, v)
    end
    if playing then
        if not b.pulse:IsPlaying() then b.pulse:Play() end
    else
        b.pulse:Stop()
        b:SetAlpha(1) -- zastavená animace nechá průhlednost tam, kde zrovna byla
    end
    b.icon:SetAlpha((state or over) and 1 or 0.75)
end
QVB.Paint = Paint

local function Tooltip(b)
    local questID = b.questID
    if not questID then return end
    local state, pos = Voice.QuestState(questID)
    -- tooltip na stranu, kde je víc místa (sledovač bývá u pravého okraje)
    local x = b:GetCenter()
    local right = x and x * b:GetEffectiveScale() > UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2
    GameTooltip:SetOwner(b, right and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
    GameTooltip:SetText(state == "playing" and "Zastavit dabing" or "Přehrát dabing questu")
    local title = Voice.TitleFor and Voice.TitleFor(questID)
    if title then GameTooltip:AddLine(title, 1, 1, 1, true) end
    if state == "playing" then
        if #Voice.queue > 0 then GameTooltip:AddLine("Fronta pak pokračuje dalším.", 0.7, 0.7, 0.7, true) end
    elseif state == "queued" then
        GameTooltip:AddLine(("Ve frontě (%d.), kliknutím ho pustíš hned."):format(pos), 0.55, 0.72, 1, true)
    elseif state == "paused" then
        GameTooltip:AddLine("Pozastavený, kliknutím ho pustíš od začátku.", 1, 0.82, 0, true)
    elseif Voice.IsPlaying() then
        GameTooltip:AddLine("Přeruší, co právě hraje.", 0.7, 0.7, 0.7, true)
    end
    if state == "queued" then
        GameTooltip:AddLine("Pravé tlačítko: vyřadit z fronty", 0.5, 0.5, 0.5, true)
    elseif state == nil then
        GameTooltip:AddLine("Pravé tlačítko: přidat do fronty", 0.5, 0.5, 0.5, true)
    end
    if Voice.CzechTooltip then Voice.CzechTooltip() end
    GameTooltip:Show()
end

local OnClick = ns.Safe("tlačítko dabingu u questu", function(self, mouse)
    -- řádek mohl mezitím připadnout jinému questu: questID se čte až teď
    local questID = self.questID
    if self.resolve then questID = QVB.ValidQuest(self.resolve(self.row)) end
    if not questID then return end
    self.questID = questID
    local state = Voice.QuestState(questID)
    if mouse == "RightButton" then
        if state == "queued" then Voice.StopQuest(questID)
        elseif state == nil then Voice.QueueQuest(questID) end
    elseif state == "playing" then
        Voice.StopQuest(questID)
    else
        Voice.PlayQuestNow(questID)
    end
    Paint(self)
    if GameTooltip:IsOwned(self) then Tooltip(self) end
end)

-- Tlačítko pro řádek (vytvoří ho jen jednou). resolve(row) -> questID se volá při kliknutí.
-- V boji pod chráněným rámem nový rám nevznikne: vrací nil a volající to zkusí po boji.
function QVB.For(row, resolve, parent)
    local b = byRow[row]
    if b then return b end
    parent = parent or row
    if InCombatLockdown() and parent.IsProtected and parent:IsProtected() then return nil end
    -- Forever: ikonka je běžný potomek řádku, aby ji ovladač vybral a stiskl. Vzniká ale bez rodiče
    -- a teprve pak se přesune pod řádek - vznik rámu přímo pod otevřeným oknem by z addonu
    -- přepočítal jeho navigaci (zablokované zavření okna). Viz Gamepad.CreateDetached.
    if ns.Gamepad and ns.Gamepad.CreateNavigableChild then
        b = ns.Gamepad.CreateNavigableChild("Button", parent, 10)
    else
        b = CreateFrame("Button", nil, parent)
    end
    b:SetFrameLevel(parent:GetFrameLevel() + 10)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    local atlas
    for _, name in ipairs(SPEAKER_ATLASES) do
        if not atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) then atlas = name end
    end
    if atlas then b.icon:SetAtlas(atlas) else b.icon:SetTexture(SPEAKER_FILE) end
    b.pulse = b:CreateAnimationGroup()
    b.pulse:SetLooping("BOUNCE")
    local fade = b.pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.35)
    fade:SetDuration(0.6)
    b.row, b.resolve = row, resolve
    b:SetScript("OnClick", OnClick)
    b:SetScript("OnEnter", function(self) Paint(self); Tooltip(self) end)
    b:SetScript("OnLeave", function(self) Paint(self); GameTooltip:Hide() end)
    b:Hide()
    byRow[row] = b
    all[#all + 1] = b
    return b
end

function QVB.Get(row) return byRow[row] end

function QVB.Show(b, questID)
    b.questID = questID
    b:Show()
    Paint(b)
end

function QVB.Hide(b)
    if not b then return end
    b:Hide()
    b.questID = nil
end

-- Zalomený název ("[9+] WANTED: Vulgara the Insatiable" / "(Elite)"): šířka a pořadí posledního řádku.
-- Hra řádky neprozradí, zalomení po slovech se proto přepočítá na vlastním FontStringu se stejným
-- písmem - název se jen čte.
local function LastLine(header, width)
    local text = Plain(header:GetText())
    local font, size, flags = header:GetFont()
    if type(text) ~= "string" or not font then return nil end
    if not measure then
        local holder = CreateFrame("Frame", nil, UIParent)
        holder:SetSize(1, 1)
        holder:SetAlpha(0)
        measure = holder:CreateFontString(nil, "ARTWORK")
    end
    measure:SetFont(font, size, flags or "")
    local function Width(s)
        measure:SetText(s)
        return measure.GetUnboundedStringWidth and measure:GetUnboundedStringWidth() or measure:GetStringWidth()
    end
    local line, index = "", 0
    for word in text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gmatch("%S+") do
        local candidate = line == "" and word or (line .. " " .. word)
        if line ~= "" and Width(candidate) > width then
            line, index = word, index + 1
        else
            line = candidate
        end
    end
    return Width(line), index
end

-- Kam až smí ikonka (v jednotkách názvu): pravý okraj řádku, ořez posuvného rámu a okraj obrazovky
local function RightLimit(header, row, size)
    local left = Plain(header:GetLeft())
    if not left then return nil end
    local scale = header:GetEffectiveScale()
    local limit = UIParent:GetRight() * UIParent:GetEffectiveScale()
    local rowRight = Plain(row:GetRight())
    if rowRight then limit = math.min(limit, rowRight * row:GetEffectiveScale()) end
    local parent = row:GetParent()
    for _ = 1, 8 do
        if not parent then break end
        if parent.GetObjectType and parent:GetObjectType() == "ScrollFrame" then
            local edge = Plain(parent:GetRight())
            if edge then limit = math.min(limit, edge * parent:GetEffectiveScale()) end
            break
        end
        parent = parent:GetParent()
    end
    return limit / scale - left - size - 2
end

-- Za konec názvu, svisle na střed jeho řádku; zalomený název -> za konec posledního řádku,
-- zkrácený na jeden řádek -> hned za něj. after = prvek, který hra kreslí za název (fajfka
-- sledování v deníku): ikonka jde až za něj.
function QVB.Place(b, header, row, after)
    local _, size = header:GetFont()
    size = Plain(size) or 12
    local iconSize = math.floor(math.max(12, math.min(18, size + 2)) + 0.5)
    b:SetSize(iconSize, iconSize)
    local width = Plain(header:GetWidth()) or 0
    local text = Plain(header.GetUnboundedStringWidth and header:GetUnboundedStringWidth()
        or header:GetStringWidth()) or 0
    local lines = Plain(header.GetNumLines and header:GetNumLines()) or 1
    local line = 0
    if width > 0 and text > width + 0.5 then
        if lines > 1 then
            local last, index = LastLine(header, width)
            text, line = last or width, math.min(index or 0, lines - 1)
        else
            text = width
        end
    end
    local x = text + 4
    if after and after:IsShown() then
        local left, edge = Plain(header:GetLeft()), Plain(after:GetRight())
        if left and edge and edge - left + 2 > x then x = edge - left + 2 end
    end
    local step = lines > 0 and (Plain(header:GetStringHeight()) or size * lines) / lines or size
    local limit = RightLimit(header, row, iconSize)
    if limit then x = math.min(x, limit) end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", header, "TOPLEFT", math.max(0, x), (iconSize - size) / 2 - line * step)
end

-- Změna přehrávání: přebarvit viditelná tlačítka (otevřený tooltip obnovit)
local function Repaint()
    for _, b in ipairs(all) do
        if b:IsShown() then
            Paint(b)
            if GameTooltip:IsOwned(b) then Tooltip(b) end
        end
    end
end
Voice.Listen(ns.Safe("stav tlačítek dabingu", Repaint))
