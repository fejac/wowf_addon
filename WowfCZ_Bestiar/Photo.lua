----------------------------------------------------------------------
-- WoWF.cz – Bestiář: fotoateliér (/bestiar foto). Vyfotí herní model tvora každé karty přes celou obrazovku
-- na šedém pozadí. Web z fotek bere předlohu pro malované portréty u tvorů, jejichž model Wowhead nemá
-- (nová NPC a modely Forever). Fotku pozná podle čárového kódu dole: ref karty, display ID modelu
-- a kontrolní součet (formát čte backend/app/chronicle_art_batch.py - decode_photo, musí sedět).
--
--   /bestiar foto            karty bez modelu na webu (display 0) a karty, které web označil (D.photo)
--   /bestiar foto vse        všechny karty
--   /bestiar foto <kategorie> karty jedné kategorie (boss, rare, beast, …)
--   /bestiar foto stop       přeruší focení (hotové karty se příště přeskočí)
--   /bestiar foto znovu      zapomene vyfocené karty
--   /bestiar foto test <NPC> ukáže model bez focení a vypíše, co o něm hra hlásí (ladění)
----------------------------------------------------------------------

local ADDON, ns = ...
ns = ns or {}
local P = {}
ns.Photo = P

local PREFIX = "|cff66ccff[Bestiář]|r "
-- geometrie (zlomky obrazovky) - stejné konstanty má server
local MODEL_TOP, MODEL_SIZE = .05, .82        -- čtverec modelu: shora a velikost (zlomek výšky)
local CODE_LEFT, CODE_RIGHT = .10, .90        -- pruh kódu: vodorovně (zlomek šířky)
local CODE_TOP, CODE_BOTTOM = .91, .97        -- svisle (zlomek výšky)
local START, STOP = { 1, 0, 1, 0 }, { 0, 1, 1, 0 }
local CELLS = #START + 56 + #STOP             -- 24 b ref + 24 b display + 8 b součet
local GRAY = .5                               -- pozadí 128/255, jako šedá u renderů z Wowheadu
local SETTLE, TIMEOUT, SHOT_WAIT = 1.0, 3.0, 4.0  -- s: model se dočte / nenačte se / screenshot se nepotvrdí
-- s: kód se vykreslí před focením / obraz zůstane po potvrzení. Hra hlásí SCREENSHOT_SUCCEEDED dřív, než snímek
-- opravdu zachytí - kdyby se model hned smazal, fotka by byla prázdná šedá plocha.
local PAINTED, HOLD = .4, 1.0

local frame, model, cells, progress
local queue, index, phase, elapsed, current
local saved = {}

local function Say(text) DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. text) end
local function Data() return WowfCZ_BestiarData end
local function Store()
    WowfCZ_BestiarDB = WowfCZ_BestiarDB or {}
    WowfCZ_BestiarDB.photo = WowfCZ_BestiarDB.photo or { done = {}, failed = {} }
    return WowfCZ_BestiarDB.photo
end

local function GetVar(name)
    if C_CVar and C_CVar.GetCVar then return C_CVar.GetCVar(name) end
    if GetCVar then return GetCVar(name) end
end
local function SetVar(name, value)
    if value == nil then return end
    if C_CVar and C_CVar.SetCVar then pcall(C_CVar.SetCVar, name, value)
    elseif SetCVar then pcall(SetCVar, name, value) end
end

-- bity kódu: start, ref (24), display (24), součet bajtů + 0x5A (8), stop; nejvyšší bit první
local function Bits(value, count, out)
    for i = count - 1, 0, -1 do
        out[#out + 1] = math.floor(value / 2 ^ i) % 2
    end
end
function P.Code(ref, display)
    local out = {}
    for _, b in ipairs(START) do out[#out + 1] = b end
    Bits(ref, 24, out)
    Bits(display, 24, out)
    local sum = 0x5A
    for _, v in ipairs({ ref, display }) do
        sum = sum + math.floor(v / 65536) % 256 + math.floor(v / 256) % 256 + v % 256
    end
    Bits(sum % 256, 8, out)
    for _, b in ipairs(STOP) do out[#out + 1] = b end
    return out
end

-- reprezentativní NPC karty: běžné (rank 0) před elitními, pak nejnižší ID
local function CardNpcs()
    local best = {}
    for npc, row in pairs(Data().npcs or {}) do
        local ref, rank = row[1], row[5] or 0
        local b = best[ref]
        if not b or (rank == 0 and b.rank ~= 0) or ((rank == 0) == (b.rank == 0) and npc < b.npc) then
            best[ref] = { npc = npc, rank = rank }
        end
    end
    return best
end

local function Build(mode)
    local data, store = Data(), Store()
    local npcs, out = CardNpcs(), {}
    local wanted = data.photo or {}
    for ref, card in pairs(data.cards or {}) do
        local pick = npcs[ref]
        local include
        if mode == "vse" then include = true
        elseif mode == "" then include = (tonumber(card[14]) or 0) <= 0 or wanted[ref]
        else include = card[3] == mode end
        if pick and include and not store.done[ref] then
            -- display z webu: model jde načíst i u tvora, kterého klient nemá v mezipaměti
            out[#out + 1] = { ref = ref, npc = pick.npc, known = tonumber(card[14]) or 0 }
        end
    end
    table.sort(out, function(a, b) return a.ref < b.ref end)
    return out
end

local function Layout()
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    local size = h * MODEL_SIZE
    model:ClearAllPoints()
    model:SetPoint("TOP", frame, "TOP", 0, -h * MODEL_TOP)
    model:SetSize(size, size)
    local cw = w * (CODE_RIGHT - CODE_LEFT) / CELLS
    for i, cell in ipairs(cells) do
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", frame, "TOPLEFT", w * CODE_LEFT + (i - 1) * cw, -h * CODE_TOP)
        cell:SetSize(cw + .5, h * (CODE_BOTTOM - CODE_TOP))
    end
end

local function Paint(bits)
    for i, cell in ipairs(cells) do
        local v = bits and bits[i] or nil
        if v == nil then cell:SetColorTexture(GRAY, GRAY, GRAY, 1)
        else cell:SetColorTexture(v, v, v, 1) end
    end
end

local Next

local function Finish(message)
    if frame then
        frame:SetScript("OnUpdate", nil)
        frame:UnregisterAllEvents()
        frame:Hide()
    end
    SetVar("screenshotQuality", saved.quality)
    if ActionStatus and saved.status then ActionStatus:SetAlpha(saved.status) end
    queue, current, phase = nil, nil, nil
    if message then Say(message) end
end

-- metoda modelu, jen pokud ji klient má (Classic Forever nemusí mít všechny z retailu)
local function Call(method, ...)
    local fn = model[method]
    if type(fn) == "function" then return pcall(fn, model, ...) end
end

-- kamera na celé tělo uprostřed, mírně oddálená (dlouhý tvor natočený do tří čtvrtin se jinak nevejde)
local function Frame()
    Call("SetPortraitZoom", 0)
    Call("SetCamDistanceScale", 1.3)
    Call("SetPosition", 0, 0, 0)
    Call("SetFacing", .35)
    Call("RefreshCamera")
end

local function FileID()
    local ok, file = Call("GetModelFileID")
    return ok and file or nil
end

-- Načte tvora karty. Když ho klient nezná, zůstane v rámečku předchozí model a GetDisplayInfo vrací jeho staré
-- ID - fotky by ukazovaly pořád stejného tvora. Proto se pozná skutečné načtení (Loaded).
local function Load(item)
    item.loaded = nil
    model:ClearModel()
    item.before = FileID()
    if item.known and item.known > 0 then Call("SetDisplayInfo", item.known)
    else model:SetCreature(item.npc) end
    Frame()
end

-- Načteno: událost OnModelLoaded (ne každý klient ji posílá), nebo se v rámečku objevil jiný soubor modelu,
-- nebo u známého display ID hra hlásí právě ten model
local function Loaded(item)
    if item.loaded then return true end
    local file = FileID()
    if not file then return false end
    if file ~= item.before then return true end
    return item.known and item.known > 0 and (model:GetDisplayInfo()) == item.known
end

local function ModelInfo()
    local ok, file = Call("GetModelFileID")
    return string.format("display %s, model %s, viditelný %s, %dx%d, úroveň %s",
        tostring((model:GetDisplayInfo())), ok and tostring(file) or "?",
        tostring((model:IsVisible())), (model:GetWidth()) or 0, (model:GetHeight()) or 0, tostring((model:GetFrameLevel())))
end

local Step
local function OnUpdate(self, dt)
    local ok, err = pcall(Step, self, dt)
    if not ok then
        local where = current and string.format(" (karta %s, NPC %s)", tostring(current.ref), tostring(current.npc)) or ""
        Finish("Focení se zastavilo kvůli chybě" .. where .. ": " .. tostring(err):sub(1, 180))
    end
end

function Step(_, dt)
    if not current then return end
    elapsed = elapsed + dt
    if phase == "test" then
        if elapsed >= SETTLE and not current.reported then
            current.reported = true
            Frame()
            Say("Test " .. current.npc .. ": " .. ModelInfo() .. ", načten " .. tostring(current.loaded == true)
                .. ". Vidíš tvora? Kliknutím zavřeš.")
        end
        return
    end
    if phase == "load" then
        if not current.seen and Loaded(current) then
            -- dočítání textur se počítá od chvíle, kdy je model v rámečku
            current.seen, elapsed = true, 0
        elseif current.seen and elapsed >= SETTLE then
            -- po načtení už GetDisplayInfo patří tomuto tvorovi; display z webu má přednost
            local display = current.known and current.known > 0 and current.known or (model:GetDisplayInfo()) or 0
            current.display = display
            Paint(P.Code(current.ref, display))
            phase, elapsed = "shoot", 0
            P.misses = 0
        elseif not current.seen and elapsed >= TIMEOUT then
            Store().failed[current.ref] = current.npc
            P.failed = P.failed + 1
            P.misses = (P.misses or 0) + 1
            if P.misses == 3 then
                Say("Poslední 3 tvory hra nenačetla (nejsou v mezipaměti klienta). Pokračuji; kliknutím přerušíš.")
            end
            Next()
        end
    elseif phase == "shoot" and elapsed >= PAINTED then
        -- kód i model už jsou několik snímků na obrazovce
        phase, elapsed = "wait", 0
        Screenshot()
    elseif phase == "wait" and elapsed >= SHOT_WAIT then
        Store().failed[current.ref] = current.npc
        phase, elapsed = "hold", 0
    elseif phase == "hold" and elapsed >= HOLD then
        Next()
    end
end

local function OnEvent(_, event)
    if phase ~= "wait" or not current then return end
    if event == "SCREENSHOT_SUCCEEDED" then
        P.shot = P.shot + 1
        Store().done[current.ref] = current.display
        Store().failed[current.ref] = nil
    else
        Store().failed[current.ref] = current.npc
    end
    -- obraz nechat beze změny, než ho hra opravdu uloží
    phase, elapsed = "hold", 0
end

function Next()
    index = index + 1
    current = queue and queue[index]
    if not current then
        local failed = index - 1 - P.shot
        Finish(string.format("Hotovo: vyfoceno %d karet%s. Nahraj fotky ze složky Screenshots na web (Bestiář → Portréty).",
            P.shot, failed > 0 and (", nepodařilo se " .. failed) or ""))
        return
    end
    if index % 25 == 0 then Say(string.format("Focení %d / %d…", index, #queue)) end
    -- průběh v levém horním rohu: mimo výřez modelu i pruh kódu, server ho ignoruje
    progress:SetText(string.format("Bestiář – focení %d / %d · vyfoceno %d · nenačteno %d · klik = stop",
        index, #queue, P.shot, P.failed))
    Paint(nil)
    phase, elapsed, current.display = "load", 0, nil
    Load(current)
end

local function Ensure()
    if frame then return end
    frame = CreateFrame("Frame", nil, UIParent)
    -- ne TOOLTIP / vysoká úroveň: tam klient 3D model nevykreslí
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetFrameLevel(20)
    frame:SetAllPoints(UIParent)
    frame:EnableMouse(true)
    frame:SetScript("OnMouseDown", function() Finish("Focení přerušeno.") end)
    local background = frame:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints(frame)
    background:SetColorTexture(GRAY, GRAY, GRAY, 1)
    model = CreateFrame("PlayerModel", nil, frame)
    Call("SetKeepModelOnHide", true)
    -- model opravdu načtený; dočítání (SETTLE) se počítá od teď
    model:SetScript("OnModelLoaded", function()
        if current then current.loaded, elapsed = true, 0 end
    end)
    cells = {}
    for i = 1, CELLS do cells[i] = frame:CreateTexture(nil, "ARTWORK") end
    progress = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    progress:SetFont(ns.FrizQuadrataCZ or "Interface\\AddOns\\WowfCZ_Bestiar\\Fonts\\FRIZQT__.ttf", 18, "")
    progress:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -14)
    progress:SetTextColor(.85, .85, .85, 1)
    frame:Hide()
end

function P.Start(mode)
    if queue then Say("Focení už běží (/bestiar foto stop).") return end
    if not Data() then Say("Chybí data karet (Data/BestiarData.lua z webu).") return end
    if InCombatLockdown and InCombatLockdown() then Say("V boji fotit nejde.") return end
    local list = Build(mode)
    if #list == 0 then
        Say("Není co fotit. Vyfocené karty zapomene /bestiar foto znovu.")
        return
    end
    Ensure()
    Layout()
    saved.quality = GetVar("screenshotQuality")
    SetVar("screenshotQuality", "10")
    if ActionStatus then saved.status = ActionStatus:GetAlpha(); ActionStatus:SetAlpha(0) end
    queue, index, P.shot, P.failed = list, 0, 0, 0
    frame:RegisterEvent("SCREENSHOT_SUCCEEDED")
    frame:RegisterEvent("SCREENSHOT_FAILED")
    frame:SetScript("OnEvent", OnEvent)
    frame:SetScript("OnUpdate", OnUpdate)
    frame:Show()
    Say(string.format("Fotím %d karet (asi %d min). Kliknutím nebo /bestiar foto stop přerušíš.",
        #list, math.ceil(#list * 3 / 60)))
    Next()
end

-- /bestiar foto test <ID NPC> | d<display ID> | cil: model bez focení a do chatu, co o něm hra hlásí (ladění)
function P.Test(arg)
    if queue then Say("Focení už běží (/bestiar foto stop).") return end
    local display = tonumber((arg or ""):match("^d(%d+)$"))
    local npc = tonumber((arg or ""):match("^(%d+)$"))
    local target = arg == "cil"
    if not (display or npc or target) then
        Say("Použití: /bestiar foto test <ID NPC> | d<display ID> | cil (tvor v cíli)")
        return
    end
    Ensure()
    Layout()
    Paint(nil)
    queue, index, P.shot, P.failed = {}, 0, 0, 0
    current = { ref = 0, npc = npc or display or 0, target = target }
    frame:SetScript("OnUpdate", OnUpdate)
    frame:Show()
    phase, elapsed = "test", 0
    if target then
        model:ClearModel()
        model:SetUnit("target")
        Frame()
    else
        current.known = display
        Load(current)
    end
    Say(string.format("ModelScene: %s, vrstva %s/%s", tostring(type(CreateFrame) == "function" and C_ModelInfo ~= nil),
        tostring((frame:GetFrameStrata())), tostring((frame:GetFrameLevel()))))
end

function P.Slash(rest)
    local mode = (rest or ""):lower():match("^%s*(%S*)") or ""
    if mode == "test" then
        P.Test(((rest or ""):lower():match("test%s+(%S+)")))
        return
    end
    if mode == "stop" then
        if queue then Finish("Focení přerušeno. Vyfocené karty se příště přeskočí.") end
        return
    end
    if mode == "znovu" then
        WowfCZ_BestiarDB = WowfCZ_BestiarDB or {}
        WowfCZ_BestiarDB.photo = { done = {}, failed = {} }
        Say("Vyfocené karty zapomenuty.")
        return
    end
    P.Start(mode)
end
