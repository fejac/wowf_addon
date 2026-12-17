----------------------------------------------------------------------
-- WoWF.cz - překlad questů do češtiny (WoW: Forever / Classic)
--
-- Data (Data\QuestData.lua, Data\GreetingData.lua) se generují webovým
-- rozhraním wow-cz. Addon zároveň zachytává anglické texty questů a NPC,
-- které hráč ve hře uvidí, do SavedVariables - ty se pak nahrají na web
-- jako originály k překladu.
----------------------------------------------------------------------

local ADDON_NAME, ns = ...

-- Společné místo pro další soubory addonu (Spells.lua…): načítají se po Core.lua a při načtení sem
-- přidají své stránky nastavení, příkazy /wowf <slovo> a kroky po přihlášení.
ns.optionPanels = {}  -- { name = "…", build = function(panel) end }
ns.slash = {}         -- slovo -> function(arg)
ns.loginHooks = {}    -- { "popis", function() end }

WowfCZ_DB = WowfCZ_DB or {}
WowfCZ_QuestData = WowfCZ_QuestData or {}
WowfCZ_GreetingData = WowfCZ_GreetingData or {}

local debugMode = false

local function Print(msg)
    print("|cff00ccff[WoWF.cz]|r " .. tostring(msg))
end

local function Debug(msg)
    if debugMode then
        print("|cffff9900[WoWF Debug]|r " .. tostring(msg))
    end
end

----------------------------------------------------------------------
-- Zachytávání chyb: WoW chyby addonů ve výchozím stavu skrývá. Ukládáme je
-- do SavedVariables (WowfCZ_DB.errors) a jednou za relaci vypíšeme.
-- Zablokované chráněné akce se pouze ukládají, aby hlášení dál nešířilo taint.
----------------------------------------------------------------------

local reportedErrors = {}

local function RecordError(where, err, silent)
    WowfCZ_DB.errors = WowfCZ_DB.errors or {}
    local list = WowfCZ_DB.errors
    table.insert(list, 1, {
        when = date("%Y-%m-%d %H:%M:%S"), where = where, err = tostring(err),
        build = select(4, GetBuildInfo()),
    })
    while #list > 30 do table.remove(list) end
    -- Blocked-action events run inside the failing native call. Logging them
    -- must not enter ChatFrame/AddMessage and spread taint to another UI path.
    if not silent and not reportedErrors[where] then
        reportedErrors[where] = true
        print("|cffff4040[WoWF.cz] Chyba (" .. where .. "):|r " .. tostring(err):match("^[^\n]*"))
    end
end

local function ErrorHandler(err)
    if debugstack then
        return tostring(err) .. "\n" .. debugstack(2, 8, 0)
    end
    return tostring(err)
end

-- Obalí funkci tak, aby chyba neshodila addon, ale zapsala se.
-- Volá se i z OnUpdate (každý snímek) a z háčků na SetText: nesmí při volání nic alokovat, jinak
-- paměť addonu stále roste (stovky KB odpadu za sekundu). Klient WoW předává xpcall argumenty
-- přímo; tabulka a closure jsou jen záloha pro klienta, který to neumí.
-- (do…end: hlavní blok Core.lua je na limitu 200 lokálních proměnných)
local Safe
do
local XPCALL_ARGS = select(2, xpcall(function(a) return a end, ErrorHandler, true)) == true
-- /wowf pamet: dokud je profile tabulka, sčítá se, kolik KB paměti alokovalo každé místo (where)
local profile, calls
local count = collectgarbage
function ns.MemProfile(p, c) profile, calls = p, c end
-- jemnější měření uvnitř funkce: local t = ns.MemOn() and collectgarbage("count") … ns.MemMark("část", t)
function ns.MemOn() return profile ~= nil end
function ns.MemMark(where, before)
    if not (profile and before) then return end
    local used = count("count") - before
    if used > 0 then profile[where] = (profile[where] or 0) + used end
    calls[where] = (calls[where] or 0) + 1
end
function Safe(where, fn)
    if XPCALL_ARGS then
        return function(...)
            if profile then
                local before = count("count")
                local ok, err = xpcall(fn, ErrorHandler, ...)
                local used = count("count") - before
                if profile then
                    if used > 0 then profile[where] = (profile[where] or 0) + used end
                    calls[where] = (calls[where] or 0) + 1
                end
                if not ok then RecordError(where, err) end
                return
            end
            local ok, err = xpcall(fn, ErrorHandler, ...)
            if not ok then RecordError(where, err) end
        end
    end
    return function(...)
        local n, args = select("#", ...), { ... }
        local ok, err = xpcall(function() return fn(unpack(args, 1, n)) end, ErrorHandler)
        if not ok then RecordError(where, err) end
    end
end
end

-- Krátká stopa posledních událostí pro diagnostiku (WowfCZ_DB.trace).
local function Trace(msg)
    local t = WowfCZ_DB.trace
    if type(t) ~= "table" then
        t = {}
        WowfCZ_DB.trace = t
    end
    table.insert(t, 1, date("%H:%M:%S") .. " " .. msg)
    while #t > 40 do table.remove(t) end
end

local function IsEnabled()
    return WowfCZ_DB.enabled ~= false
end

ns.Print, ns.Safe, ns.IsEnabled = Print, Safe, IsEnabled
ns.RecordError = RecordError -- zablokované akce (BlockedActions.lua)

-- Jazyk jednotlivých částí (stránka Jazyk v nastavení). Chybějící hodnota = česky.
local function QuestTextCz() return WowfCZ_DB.questText ~= "en" end    -- popis, cíle, průběh, odevzdání
local function ObjectivesCz()                                          -- krátké cíle v trackeru a seznamu deníku
    return (WowfCZ_DB.questObjectives or WowfCZ_DB.questText) ~= "en"  -- bez vlastní volby jako text questu
end
local function QuestUICz() return WowfCZ_DB.questUI ~= "en" end        -- nadpisy a tlačítka okna questu / deníku
local function NpcTextCz() return WowfCZ_DB.npcText ~= "en" end        -- pozdravy a rozhovory NPC
local function NpcOptionsCz() return WowfCZ_DB.npcOptions ~= "en" end  -- volby rozhovoru
local function TitleMode()                                             -- "cz" nebo "en"
    return WowfCZ_DB.titleLang == "en" and "en" or "cz"
end

ns.QuestTextCz, ns.TitleMode, ns.QuestUICz, ns.NpcTextCz = QuestTextCz, TitleMode, QuestUICz, NpcTextCz
ns.ObjectivesCz = ObjectivesCz

----------------------------------------------------------------------
-- Font s českou diakritikou
-- Výchozí FRIZQT__ v enUS klientu neumí ě, š, č, ř, ů... Fonty se nastaví
-- jednou při PLAYER_LOGIN na globální Font objekty questového okna.
----------------------------------------------------------------------

local FRIZ_CZ = ns.FrizQuadrataCZ or "Interface\\AddOns\\WowfCZ\\Fonts\\FRIZQT__.ttf"
local FONTS = {
    frizquadratactt = FRIZ_CZ,
    nim = "Fonts\\NIM_____.ttf",
    arialn = "Fonts\\ARIALN.TTF",
    frizqt = FRIZ_CZ, -- starší volba stejné rodiny už také podporuje češtinu
}

local function NormPath(p) return type(p) == "string" and (p:lower():gsub("/", "\\")) or p end

-- SetFont, který nespadne a řekne, jestli se font opravdu nastavil. Novější klienti při chybějícím
-- souboru vyhodí chybu, jinde vrátí false/nil - rozhoduje proto GetFont.
local function TrySetFont(fs, path, size, flags)
    if type(path) ~= "string" then return false end
    local ok, res = pcall(fs.SetFont, fs, path, size, flags or "")
    return ok and NormPath(fs:GetFont()) == NormPath(path), res
end
ns.TrySetFont = TrySetFont

local function FontFile(key, default)
    return FONTS[key] or FONTS[default]
end

local FONT_OBJECTS = {
    "QuestFont", "QuestFontLeft", "QuestFontHighlight", "QuestFontNormalSmall",
    "QuestFont_Large", "QuestFont_Huge", "QuestFont_Shadow_Huge", "QuestFont_Super_Huge",
    "QuestTitleFont", "QuestTitleFontBlackShadow",
}

local function FontPath() return FontFile(WowfCZ_DB.font or "frizquadratactt", "frizquadratactt") end
ns.FontPath = FontPath

local function ApplyGlobalFonts()
    local path = FontPath()
    for _, name in ipairs(FONT_OBJECTS) do
        local fontObj = _G[name]
        if fontObj and fontObj.SetFont then
            local _, size, flags = fontObj:GetFont()
            if not TrySetFont(fontObj, path, size or 13, flags) then
                TrySetFont(fontObj, FRIZ_CZ, size or 13, flags)
            end
        end
    end
end

-- Font pro jednotlivé prvky běžného UI (seznam deníku, tooltip, tlačítka), které jinak
-- používají FRIZQT bez české diakritiky. Původní font si pamatujeme a umíme ho vrátit,
-- protože tyto prvky hra recykluje i pro jiné (anglické) texty.
local function SaveOriginalFont(fs)
    -- Snímek bereme pokaždé, když na prvku zrovna nemáme svůj font: hra i skiny (EllesmereUI)
    -- recyklovaným řádkům font mění, starý snímek by po vrácení ukázal zastaralý font.
    local ours = fs.__wowfFontActive
    if type(ours) == "string" and NormPath((fs:GetFont())) ~= ours then ours = nil end
    if fs.__wowfFont == nil or not ours then
        -- tabulku přepisovat, ne tvořit novou: hra některým řádkům (deník) vrací font každý snímek
        -- a nová tabulka pokaždé by byla stálý odpad
        local saved = fs.__wowfFont or {}
        saved.path, saved.size, saved.flags = fs:GetFont()
        saved.object = fs.GetFontObject and fs:GetFontObject() or nil
        fs.__wowfFont = saved
    end
    return fs.__wowfFont
end

local function UseCzechFont(fs, kind)
    if not fs or not fs.GetFont or not fs.SetFont then return end
    local orig = SaveOriginalFont(fs)
    local size, flags = orig.size or 12, orig.flags or ""
    local path
    if kind == "quest" then
        path = FontPath()
    else
        path = ns.UiFontPath()
        if path == FONTS.arialn then size = size + 1 end -- Arial Narrow je opticky menší než Friz
    end
    if not TrySetFont(fs, path, size, flags) then
        TrySetFont(fs, FRIZ_CZ, orig.size or 12, flags)
    end
    fs.__wowfFontActive = NormPath((fs:GetFont())) or true
end

local function RestoreFont(fs)
    if not fs or not fs.__wowfFontActive then return end
    local ours = fs.__wowfFontActive
    fs.__wowfFontActive = nil
    -- Font mezitím změnil někdo jiný (hra, skin) - ten je správný, nesahat na něj.
    if type(ours) == "string" and NormPath((fs:GetFont())) ~= ours then return end
    local orig = fs.__wowfFont
    -- Přednost má font objekt (GameTooltipText…): řádek pak dál dědí jeho font, velikost, stín
    -- i pozdější změny. Pevné SetFont by řádek od objektu odpojilo a při recyklaci (jiný typ
    -- tooltipu, jiná velikost) by na něm zůstal starý font.
    if orig.object and fs.SetFontObject then
        fs:SetFontObject(orig.object)
        local path, size, flags = fs:GetFont()
        if not orig.path or (NormPath(path) == NormPath(orig.path)
            and math.abs((size or 0) - (orig.size or 0)) < 0.5 and (flags or "") == (orig.flags or "")) then
            return
        end
    end
    if orig.path then fs:SetFont(orig.path, orig.size or 12, orig.flags or "") end
end

ns.UseCzechFont, ns.RestoreFont = UseCzechFont, RestoreFont

function ns.UiFontPath()
    return FontFile(WowfCZ_DB.uiFont or "frizquadratactt", "frizquadratactt")
end
if WowfCZVoice then
    WowfCZVoice.FontPath, WowfCZVoice.UiFontPath = FontPath, ns.UiFontPath
end

----------------------------------------------------------------------
-- Proměnné v textu: $N, $C, $R, $B, $Gmužský:ženský;
----------------------------------------------------------------------

local playerName, playerRace, playerClass

local function InitPlayerInfo()
    playerName = UnitName("player")
    playerRace = UnitRace("player")
    playerClass = UnitClass("player")
end

local function Trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Text do titulků: poznámky vypravěče v řeči postavy ("<Thrall se zachmuří.>") vynechá jako export titulků. Je-li
-- poznámka celý text (popis bedny nebo cedule), čte ho vypravěč a titulky ho ukážou bez závorek.
-- V ns, ne jako local: hlavní blok Core.lua je na limitu 200 lokálních proměnných.
function ns.SubtitleText(text)
    local said = text:gsub("<[^<>\n]*>[ \t]*", "")
    if not said:find("%S") then said = text:gsub("<([^<>\n]*)>", "%1") end
    return Trim((said:gsub("[ \t]+\n", "\n"):gsub("\n\n\n+", "\n\n")))
end

local function ExpandVariables(text)
    if not text or text == "" then return text end
    if not playerName then InitPlayerInfo() end

    -- volba „Oslovovat mě“ (Voice.lua), jinak pohlaví postavy
    local V, isFemale = WowfCZVoice, UnitSex("player") == 3
    if V and V.PlayerFemale then isFemale = V.PlayerFemale() end
    text = text:gsub("%$[Gg]([^:;]*):([^;]*);", function(male, female)
        if isFemale then return Trim(female) end
        return Trim(male)
    end)
    text = text:gsub("%$N", playerName)
    text = text:gsub("%$n", playerName:lower())
    text = text:gsub("%$[Bb]", "\n")
    text = text:gsub("%$R", playerRace)
    text = text:gsub("%$r", playerRace:lower())
    text = text:gsub("%$C", playerClass)
    text = text:gsub("%$c", playerClass:lower())
    return text
end
ns.ExpandVariables = ExpandVariables

----------------------------------------------------------------------
-- Vyhledání překladu
----------------------------------------------------------------------

local function GetCurrentQuestID()
    if GetQuestID then
        local id = GetQuestID()
        if id and id > 0 then return id end
    end
    return nil
end

local function GetTranslation(questID)
    if not questID or questID == 0 then return nil end
    return WowfCZ_QuestData[questID]
end

local function GetNpcID()
    local guid = UnitGUID("npc")
    -- GUID, které hra před addony tají (v boji, v instanci…), nejde rozebrat ani porovnat
    if not guid or (issecretvalue and issecretvalue(guid)) then return nil end
    -- Creature-0-XXXX-XXXX-XXXX-NPCID-XXXXXXXXXX
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(id)
end

local function GetGreetingTranslation(npcID)
    if not npcID or npcID == 0 then return nil end
    return WowfCZ_GreetingData[npcID]
end

local function SetFrameText(name, text)
    local obj = _G[name]
    if obj and obj.SetText then
        obj:SetText(text)
        return true
    end
    return false
end

----------------------------------------------------------------------
-- Zachytávání anglických originálů pro web
----------------------------------------------------------------------

local function CaptureEnabled()
    local locale = GetLocale()
    local version, _, _, interface = GetBuildInfo()
    return WowfCZ_DB.captureEnabled ~= false and (locale == "enUS" or locale == "enGB")
        and type(version) == "string"
        and (version:match("^1%.60%.%d+$") or version:match("^1%.60%.%d+%.%d+$")) ~= nil and interface == 16001
end

local function CaptureDB()
    local c = WowfCZ_DB.capture
    if type(c) ~= "table" then
        c = {}
        WowfCZ_DB.capture = c
    end
    c.chars = c.chars or {}
    c.quests = c.quests or {}
    c.npcs = c.npcs or {}
    c.speakers = c.speakers or {}
    c.books = c.books or {}
    return c
end

local function CapturedRecord(c, store, id)
    local rec = c[store][id]
    if rec and (type(rec.build) ~= "string"
        or not (rec.build:match("^1%.60%.%d+$") or rec.build:match("^1%.60%.%d+%.%d+$"))
        or (rec.interface ~= nil and rec.interface ~= 16001)) then
        -- Cizí/neoznačená stará pole nikdy nedostanou značku Forever pouhým doplněním jednoho pole.
        WowfCZ_DB.captureUnverified = WowfCZ_DB.captureUnverified or {}
        local archive = WowfCZ_DB.captureUnverified
        archive[store] = archive[store] or {}
        archive[store][id] = rec
        rec = nil
    end
    if not rec then rec = { who = {} }; c[store][id] = rec end
    return rec
end

local function RegisterChar(c)
    if not playerName then InitPlayerInfo() end
    local key = playerName .. "-" .. (GetRealmName() or "")
    if not c.chars[key] then
        local race, raceFile = UnitRace("player")
        local class, classFile = UnitClass("player")
        c.chars[key] = {
            name = playerName, race = race, raceFile = raceFile,
            class = class, classFile = classFile, sex = UnitSex("player"),
        }
    end
    return key
end

local function CurrentZone()
    if C_Map and C_Map.GetBestMapForUnit then
        local mapID = C_Map.GetBestMapForUnit("player")
        local info = mapID and C_Map.GetMapInfo(mapID)
        -- vystoupej z podzón/jeskyní na úroveň zóny (Enum.UIMapType.Zone = 3)
        while info and info.mapType and info.mapType > 3 and info.parentMapID and info.parentMapID > 0 do
            info = C_Map.GetMapInfo(info.parentMapID)
        end
        if info then return info.mapID, info.name end
    end
    return nil, GetRealZoneText()
end

-- Nové znění nahradí staré; čas každého pole brání přepsání starším uploadem.
local function CaptureInto(store, id, fields, extra, noLocation)
    if not CaptureEnabled() or not id or id == 0 then return end
    local c = CaptureDB()
    local who = RegisterChar(c)
    local rec = CapturedRecord(c, store, id)
    rec.who = rec.who or {}
    rec.at = rec.at or {}
    local added = false
    for k, v in pairs(fields) do
        if type(v) == "string" and not (issecretvalue and issecretvalue(v)) and v ~= "" then
            rec.at[k] = time()
            if rec[k] ~= v then
                rec[k] = v
                rec.who[k] = who
                added = true
            end
        end
    end
    if extra then
        for k, v in pairs(extra) do
            if rec[k] == nil then rec[k] = v end
        end
    end
    if not rec.map and not noLocation then
        rec.map, rec.zone = CurrentZone()
    end
    rec.build = rec.build or (GetBuildInfo())
    rec.interface = rec.interface or select(4, GetBuildInfo())
    if added then Debug("Zachyceno " .. store .. " " .. id) end
end

-- Mluvčí pro dabing: pohlaví a soubor modelu NPC (z modelu web pozná rasu / druh tvora).
local speakerModel

local function NpcModelFileID(unit)
    if WowfCZVoice and WowfCZVoice.GetNpcModelFileID then
        return WowfCZVoice.GetNpcModelFileID(unit)
    end
    if not speakerModel then
        speakerModel = CreateFrame("PlayerModel", nil, UIParent)
        speakerModel:SetSize(1, 1)
        speakerModel:SetAlpha(0)
    end
    if not speakerModel.SetUnit or not speakerModel.GetModelFileID then return nil end
    speakerModel:SetUnit(unit or "npc")
    local fileID = speakerModel:GetModelFileID()
    speakerModel:ClearModel()
    return fileID
end

-- unit = jiné NPC než to s otevřeným oknem (hláška ve světě: cíl, myš, jmenovka)
local function CaptureSpeaker(unit, npcID, attempt)
    if not CaptureEnabled() then return end
    unit = unit or "npc"
    npcID = npcID or GetNpcID()
    if not npcID or not UnitExists(unit) or UnitIsPlayer(unit) then return end
    local c = CaptureDB()
    local rec = CapturedRecord(c, "speakers", npcID)
    -- Starší mluvčí bez původu se nepovyšuje na ověřený pouhým načtením souboru.
    -- Značku dostane až při skutečném pozorování ve správném klientu.
    rec.build = rec.build or (GetBuildInfo())
    rec.interface = rec.interface or select(4, GetBuildInfo())
    rec.name = rec.name or UnitName(unit)
    if rec.sex ~= 2 and rec.sex ~= 3 then
        local sex = UnitSex(unit)
        if sex == 2 or sex == 3 then rec.sex = sex end
    end
    local model = NpcModelFileID(unit)
    if type(model) == "number" and model > 0 then
        if not rec.model or rec.model == 0 then rec.model = model end
        rec.models = rec.models or {}
        local count = 0
        for _ in pairs(rec.models) do count = count + 1 end
        if count < 32 or rec.models[model] then rec.models[model] = UnitSex(unit) or 0 end
    elseif (attempt or 0) < 4 and UnitGUID then
        local guid = UnitGUID(unit)
        if guid and not (issecretvalue and issecretvalue(guid)) then
            C_Timer.After(0.15, function()
                if UnitGUID(unit) == guid then CaptureSpeaker(unit, npcID, (attempt or 0) + 1) end
            end)
        end
    end
end

-- startItem: QUEST_DETAIL(questStartItemID) - quest z předmětu nemá zadavatele. Jednotka "npc" pak bývá
-- mob, ze kterého hráč předmět právě vybral (Croaky's Head -> Croaky), a ten zadání neříká.
local function CaptureQuest(event, questID, startItem)
    if not questID then return end
    local fields, role
    if event == "QUEST_DETAIL" then
        fields = { title = GetTitleText(), description = GetQuestText(), objective = GetObjectiveText() }
        role = "giverID"
        if type(startItem) == "number" and startItem > 0 then
            CaptureInto("quests", questID, fields, nil)
            return
        end
    elseif event == "QUEST_PROGRESS" then
        fields = { title = GetTitleText(), progress = GetProgressText() }
        role = "enderID"
    elseif event == "QUEST_COMPLETE" then
        fields = { title = GetTitleText(), reward = GetRewardText() }
        role = "enderID"
    end
    if fields then
        local npcID = GetNpcID()
        CaptureInto("quests", questID, fields,
            npcID and { npcID = npcID, npcName = UnitName("npc"), [role] = npcID,
                [role == "giverID" and "giverName" or "enderName"] = UnitName("npc") } or nil)
        CaptureSpeaker()
    end
end

----------------------------------------------------------------------
-- Deník questů - starší (Classic) i novější (C_QuestLog) API
----------------------------------------------------------------------

local QL = {}

function QL.Num()
    if GetNumQuestLogEntries then return (GetNumQuestLogEntries()) or 0 end
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then return (C_QuestLog.GetNumQuestLogEntries()) or 0 end
    return 0
end

-- vrací title, isHeader, questID
function QL.Info(index)
    if GetQuestLogTitle then
        local title, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(index)
        return title, isHeader, questID
    end
    if C_QuestLog and C_QuestLog.GetInfo then
        local info = C_QuestLog.GetInfo(index)
        if info then return info.title, info.isHeader, info.questID end
    end
    return nil
end

function QL.SelectedIndex()
    if GetQuestLogSelection then return GetQuestLogSelection() end
    if C_QuestLog and C_QuestLog.GetSelectedQuest and C_QuestLog.GetLogIndexForQuestID then
        local questID = C_QuestLog.GetSelectedQuest()
        return questID and C_QuestLog.GetLogIndexForQuestID(questID)
    end
    return nil
end

function QL.Select(index)
    if SelectQuestLogEntry then
        SelectQuestLogEntry(index or 0)
        return true
    end
    if C_QuestLog and C_QuestLog.SetSelectedQuest then
        local _, _, questID = QL.Info(index or 0)
        if questID then C_QuestLog.SetSelectedQuest(questID) end
        return true
    end
    return false
end

-- Texty questu z deníku (popis + cíl) - bez lokace, hráč může být kdekoli.
local function CaptureQuestLogEntry(index)
    local title, isHeader, questID = QL.Info(index)
    if isHeader or not questID or questID == 0 or not GetQuestLogQuestText then return end
    local description, objective = GetQuestLogQuestText(index)
    CaptureInto("quests", questID, { title = title, description = description, objective = objective }, nil, true)
end

-- Projde celý deník a zachytí questy, které ještě nemáme.
-- Přednostně čte texty podle indexu bez přepínání výběru: přepínání výběru po každém přijetí
-- questu rozhodí přehled úkolů. Výběr se přepíná jen tam, kde hra index ignoruje
-- (všechny questy pak vrací stejný text vybraného questu), a nikdy ne v boji.
local function CaptureWholeQuestLog()
    if not CaptureEnabled() then return end
    if QuestLogFrame and QuestLogFrame:IsShown() then return end
    local entries, distinct, count = {}, {}, 0
    for i = 1, QL.Num() do
        local _, isHeader, questID = QL.Info(i)
        if not isHeader and questID and questID ~= 0 and GetQuestLogQuestText then
            local description, objective = GetQuestLogQuestText(i)
            entries[#entries + 1] = i
            if description and description ~= "" and not distinct[description] then
                distinct[description] = true
                count = count + 1
            end
        end
    end
    if count >= 2 or (#entries == 1 and count == 1) then
        -- index funguje: každý quest vrátil svůj text
        for _, i in ipairs(entries) do CaptureQuestLogEntry(i) end
        return
    end
    if #entries == 0 or (InCombatLockdown and InCombatLockdown()) then return end
    local selected = QL.SelectedIndex()
    for i = 1, QL.Num() do
        local _, isHeader = QL.Info(i)
        if not isHeader and QL.Select(i) then
            CaptureQuestLogEntry(i)
        end
    end
    QL.Select(selected or 0)
end

local function CaptureNpc(field, text)
    local npcID = GetNpcID()
    if npcID then
        CaptureInto("npcs", npcID, { [field] = text }, { name = UnitName("npc") })
    end
end

-- Rozhovor NPC: každý různý text (texts) a volbu (options). U textu si pamatujeme, kterou volbou
-- se k němu hráč proklikl (via) a u jakého textu volba byla (from) - web z toho složí průběh rozhovoru.
local MAX_NPC_CAPTURE = 2000
local warnedCapture = {}
local function CaptureLimit(npcID, kind)
    local key = tostring(npcID) .. ":" .. kind
    if not warnedCapture[key] then
        warnedCapture[key] = true
        Print("NPC " .. npcID .. ": naplněn limit zachytávání (" .. kind .. "). Nahraj data na web a pak použij /wowf capture clear.")
    end
end

-- Porovnávej varianty se jménem různých postav, originál i jeho autora ponech.
local function CaptureKey(text, who)
    if type(text) ~= "string" then return text end
    local c = CaptureDB()
    local char = who and c.chars[who]
    local name = char and char.name
    if name and #name >= 2 then
        local pattern = name:gsub("(%W)", "%%%1")
        text = text:gsub("%f[%w\128-\255]" .. pattern .. "%f[^%w\128-\255]", "$N")
    end
    return text
end

local function CaptureDialog(npcID, text, optionNames, via, from)
    if not CaptureEnabled() or not npcID or npcID == 0 then return end
    local c = CaptureDB()
    local who = RegisterChar(c)
    local rec = CapturedRecord(c, "npcs", npcID)
    rec.name = rec.name or UnitName("npc")
    if not rec.map then rec.map, rec.zone = CurrentZone() end
    rec.build = rec.build or (GetBuildInfo())
    rec.interface = rec.interface or select(4, GetBuildInfo())
    rec.texts = rec.texts or {}
    rec.options = rec.options or {}
    if text and text ~= "" then
        local found
        for _, t in ipairs(rec.texts) do
            if CaptureKey(t.t, t.who) == CaptureKey(text, who) then found = t break end
        end
        if not found and #rec.texts < MAX_NPC_CAPTURE then
            found = { t = text, who = who }
            table.insert(rec.texts, found)
            Debug("Zachycen text NPC " .. npcID)
        elseif not found then
            CaptureLimit(npcID, "texty")
        end
        if found and via and not found.via then
            found.via, found.from = CaptureKey(via, who), CaptureKey(from, who)
        end
    end
    for _, name in ipairs(optionNames) do
        local found = false
        for _, o in ipairs(rec.options) do
            if CaptureKey(o.t, o.who) == CaptureKey(name, who)
                and CaptureKey(o.from, o.who) == CaptureKey(text, who) then found = true break end
        end
        if not found and #rec.options < MAX_NPC_CAPTURE then
            table.insert(rec.options, { t = name, from = text, who = who })
        elseif not found then
            CaptureLimit(npcID, "volby")
        end
    end
end

-- Pro hlášky NPC ve světě (NpcSpeech.lua)
ns.Capture = { Enabled = CaptureEnabled, DB = CaptureDB, Char = RegisterChar, Zone = CurrentZone,
               Speaker = CaptureSpeaker, Into = CaptureInto, Key = CaptureKey, Limit = CaptureLimit, MAX = MAX_NPC_CAPTURE }

----------------------------------------------------------------------
-- Stav přepínače CZ/EN
----------------------------------------------------------------------

local showOriginal = false
local cachedOriginal = {}
local cachedGossipOriginal = nil
local currentQuestID = nil
local currentNpcID = nil

local function CacheOriginalQuestText()
    cachedOriginal.title = GetTitleText and GetTitleText() or nil
    cachedOriginal.description = GetQuestText and GetQuestText() or nil
    cachedOriginal.objective = GetObjectiveText and GetObjectiveText() or nil
    cachedOriginal.progress = GetProgressText and GetProgressText() or nil
    cachedOriginal.reward = GetRewardText and GetRewardText() or nil
end

----------------------------------------------------------------------
-- Zápis textů do questového okna
----------------------------------------------------------------------

local function SetTitle(text)
    if not SetFrameText("QuestInfoTitleHeader", text) then
        SetFrameText("QuestTitleText", text)
    end
end

local function WriteDetail(t)
    if t.title then SetTitle(t.title) end
    if t.description and not SetFrameText("QuestInfoDescriptionText", t.description) then
        SetFrameText("QuestDescription", t.description)
    end
    if t.objective and not SetFrameText("QuestInfoObjectivesText", t.objective) then
        SetFrameText("QuestObjectiveText", t.objective)
    end
end

local function WriteProgress(t)
    -- panel průběhu má vlastní nadpis; QuestInfoTitleHeader je tu skrytý
    if t.title and not SetFrameText("QuestProgressTitleText", t.title) then SetTitle(t.title) end
    if t.progress then SetFrameText("QuestProgressText", t.progress) end
end

local function WriteReward(t)
    if t.title then SetTitle(t.title) end
    if t.reward and not SetFrameText("QuestInfoRewardText", t.reward) then
        SetFrameText("QuestRewardText", t.reward)
    end
end

local function Field(v)
    if v and v ~= "" then return ExpandVariables(v) end
    return nil
end

-- Název questu podle nastavení: česky, nebo nil (= nechat anglický).
local function QuestTitle(data, mode)
    if (mode or TitleMode()) == "en" then return nil end
    return Field(data.Title)
end
ns.QuestTitle = QuestTitle

-- Štítek [NEW] z addonu Forever Quests. Ten pozná nový quest podle anglického názvu, takže český
-- název neoznačí (a štítek z něj dokonce odstraní). Štítek proto k názvu přidáváme sami - s "|cFF"
-- místo "|cff", aby ho Forever Quests nepovažoval za svůj a neodstranil ho.
-- Nový = chybí v databázi starých questů Forever Quests; ta je soukromá, ale končí ID 9665.
-- Nové questy s nižším ID poznáme podle štítku, který Forever Quests dal anglickému textu.
local FQ_MAX_VANILLA_ID = 9665
local fqNewQuests = {}

local function FQTagParts()
    return FQ_Options.tagText or "[NEW]", FQ_Options.tagColor or "a335ee"
end

local function FQLearn(questID, shownText)
    if not (FQ_Options and questID and type(shownText) == "string") then return end
    local text, color = FQTagParts()
    if shownText:find(" |cff" .. color .. text .. "|r", 1, true) then fqNewQuests[questID] = true end
end

-- setting = přepínač Forever Quests pro dané místo (enableQuestLog, enableGossip…)
local function FQTag(questID, title, setting)
    if not (FQ_Options and questID and type(title) == "string" and title ~= "") then return title end
    if setting and not FQ_Options[setting] then return title end
    if not (fqNewQuests[questID] or questID > FQ_MAX_VANILLA_ID) then return title end
    local text, color = FQTagParts()
    if title:find(text, 1, true) then return title end
    return title .. " |cFF" .. color .. text .. "|r"
end

-- Český název podle nastavení (nil = anglicky) - pro další soubory addonu
local function CzTitle(data) return QuestTitle(data) end

ns.CzTitle, ns.GetTranslation, ns.GetNpcID = CzTitle, GetTranslation, GetNpcID
ns.FQLearn, ns.FQTag = FQLearn, FQTag

-- Je podle nastavení v okně questu něco česky?
local function QuestAnyCz() return QuestTextCz() or TitleMode() ~= "en" end
local function BilingualQuests() return ns.BilingualQuests and ns.BilingualQuests.Enabled() end

-- Texty pro okno questu / detail deníku. en = anglické originály (pro části, které mají zůstat anglicky).
-- flipped = hráč kliknul na přepínač CZ/EN: ukáže se opak nastavení - anglický originál, nebo
-- (když je v nastavení všechno anglicky) celý český překlad.
local function ViewTexts(data, en, flipped)
    en = en or {}
    local textCz, titleMode = QuestTextCz(), TitleMode()
    if BilingualQuests() then
        textCz, titleMode = flipped, flipped and "cz" or "en"
    elseif flipped then
        textCz = not QuestAnyCz()
        titleMode = textCz and "cz" or "en"
    end
    local function pick(czField, enField)
        return (textCz and Field(data[czField])) or en[enField]
    end
    return {
        title = QuestTitle(data, titleMode) or en.title,
        description = pick("Description", "description"), objective = pick("Objective", "objective"),
        progress = pick("Progress", "progress"), reward = pick("Reward", "reward"),
    }
end

-- Je teď v okně vidět čeština? (popisek přepínače CZ/EN)
local function ViewIsCz(flipped)
    if BilingualQuests() then return flipped end
    if flipped then return not QuestAnyCz() end
    return QuestAnyCz()
end

local function PanelShown(name)
    local f = _G[name]
    return f and f:IsShown()
end

-- Aplikuje překlad (nebo originál) podle toho, který panel QuestFrame je vidět.
local function ApplyQuestFrame(kind)
    if not QuestFrame or not QuestFrame:IsShown() then return end
    if not IsEnabled() then
        if ns.BilingualQuests then ns.BilingualQuests.Hide(QuestFrame) end
        return
    end
    -- Only quest events own the dialog identity. A layout hook may run while
    -- GetQuestID still refers to the previous panel: never switch identity here.
    local liveID = GetCurrentQuestID()
    if not currentQuestID or liveID ~= currentQuestID then return end
    local data = GetTranslation(currentQuestID)
    if kind ~= "detail" and kind ~= "progress" and kind ~= "reward" then
        kind = cachedOriginal.kind or (PanelShown("QuestFrameProgressPanel") and "progress"
            or PanelShown("QuestFrameRewardPanel") and "reward" or "detail")
    end
    if ns.BilingualQuests then ns.BilingualQuests.Show(QuestFrame, data, cachedOriginal, kind, currentQuestID, showOriginal) end
    if not data then return end
    local texts = ViewTexts(data, cachedOriginal, showOriginal)
    local header = _G.QuestInfoTitleHeader or _G.QuestTitleText
    FQLearn(currentQuestID, header and header:GetText())
    texts.title = FQTag(currentQuestID, texts.title, "enableGossip")
    if kind == "detail" then
        WriteDetail(texts)
    elseif kind == "progress" then
        WriteProgress(texts)
    elseif kind == "reward" then
        WriteReward(texts)
    end
    ns.questFrameShown = { questID = currentQuestID, kind = kind, texts = texts, repairs = 0 }
end

-- Pojistka: dokud je okno questu otevřené, před každým vykreslením ověří, že v něm je text
-- naposledy vykresleného questu. Cokoli ho přepíše (jiná část addonu, opožděná událost,
-- recyklace sdíleného QuestInfoFrame), vrátí se ještě v tomtéž snímku - hráč nic nepřeskočí.
-- Hlavní blok Core.lua je na limitu 200 lokálních proměnných: vše jen uvnitř do…end.
do
local PANELS = { detail = "QuestFrameDetailPanel", progress = "QuestFrameProgressPanel", reward = "QuestFrameRewardPanel" }
local FIELDS = {
    detail = { { "title", "QuestInfoTitleHeader", "QuestTitleText" },
        { "description", "QuestInfoDescriptionText", "QuestDescription" },
        { "objective", "QuestInfoObjectivesText", "QuestObjectiveText" } },
    progress = { { "title", "QuestProgressTitleText" }, { "progress", "QuestProgressText" } },
    reward = { { "title", "QuestInfoTitleHeader", "QuestTitleText" }, { "reward", "QuestInfoRewardText", "QuestRewardText" } },
}
local guard = CreateFrame("Frame")
guard:SetScript("OnUpdate", Safe("hlídání textu okna questu", function()
    local shown = ns.questFrameShown
    if not shown or shown.repairs > 30 then return end
    if not (QuestFrame and QuestFrame:IsShown()) or not IsEnabled() then return end
    if shown.questID ~= currentQuestID or shown.questID ~= GetCurrentQuestID()
        or not PanelShown(PANELS[shown.kind]) then return end
    for _, f in ipairs(FIELDS[shown.kind]) do
        local want = shown.texts[f[1]]
        local fs = _G[f[2]] or (f[3] and _G[f[3]])
        if want and fs and fs.GetText and fs:GetText() ~= want then
            shown.repairs = shown.repairs + 1 -- pojistka proti nekonečnému přepisování
            Trace("okno questu: opraven přepsaný text (" .. f[1] .. ")")
            fs:SetText(want)
        end
    end
end))
end

do
local paintRevision = 0
function ns.CancelQuestFramePaint() paintRevision = paintRevision + 1 end
function ns.ScheduleQuestFramePaint(kind)
    if kind and cachedOriginal.kind and kind ~= cachedOriginal.kind then return end
    if currentQuestID and GetCurrentQuestID() ~= currentQuestID then return end
    paintRevision = paintRevision + 1
    local revision, questID, npcID = paintRevision, GetCurrentQuestID(), GetNpcID()
    C_Timer.After(0, Safe("text aktuálního questu po vykreslení",function()
        if revision ~= paintRevision or not questID or questID ~= currentQuestID
            or questID ~= GetCurrentQuestID() or npcID ~= GetNpcID() then return end
        if kind and cachedOriginal.kind and kind ~= cachedOriginal.kind then return end
        CacheOriginalQuestText()
        ApplyQuestFrame(kind)
    end))
end
end

----------------------------------------------------------------------
-- Detail questu v deníku (Forever používá novější deník - detail se
-- vykresluje přes QuestInfo_Display se šablonou deníku/mapy)
----------------------------------------------------------------------

local LOG_TEMPLATES = { "QUEST_TEMPLATE_LOG", "QUEST_TEMPLATE_MAP_DETAILS", "QUEST_TEMPLATE_MAP_REWARDS",
    "QUEST_TEMPLATE_MAP1", "QUEST_TEMPLATE_MAP2" }
local NPC_TEMPLATES = { "QUEST_TEMPLATE_DETAIL", "QUEST_TEMPLATE_REWARD" }

local function TemplateName(template)
    if template == nil then return "nil" end
    for _, list in ipairs({ LOG_TEMPLATES, NPC_TEMPLATES }) do
        for _, name in ipairs(list) do
            if _G[name] ~= nil and _G[name] == template then return name end
        end
    end
    return "neznámá"
end

local function IsLogTemplate(template)
    for _, name in ipairs(LOG_TEMPLATES) do
        if _G[name] ~= nil and _G[name] == template then return true end
    end
    return false
end

local function SelectedLogQuestID()
    if C_QuestLog and C_QuestLog.GetSelectedQuest then
        local id = C_QuestLog.GetSelectedQuest()
        if id and id > 0 then return id end
    end
    local index = QL.SelectedIndex()
    if index and index > 0 then
        local _, isHeader, questID = QL.Info(index)
        if not isHeader then return questID end
    end
    return nil
end

-- Přepínač originálu v deníku (tlačítko v detailu questu); platí, dokud ho hráč nepřepne zpět.
local logShowOriginal = false
local UpdateLogButton, UpdateLogVoiceButton, LogEnglishTexts -- definováno níže

-- Pozor: hlavní blok Core.lua je na limitu 200 lokálních proměnných Lua 5.1 - proto ns.*
function ns.QuestInfoOwnedByQuestFrame()
    if not (QuestFrame and QuestFrame:IsShown()) then return false end
    local f = _G.QuestInfoFrame or (_G.QuestInfoTitleHeader and QuestInfoTitleHeader:GetParent())
    for _ = 1, 12 do
        if not f then return false end
        if f == QuestFrame then return true end
        f = f.GetParent and f:GetParent()
    end
    return false
end

-- Smí se do sdíleného QuestInfoFrame zapsat quest vybraný v deníku? Jen když ho právě ukazuje viditelný
-- deník (mapa, vyskakovací detail, starý deník) a není v okně questu u NPC - ani skrytém.
-- QUEST_LOG_UPDATE chodí i se zavřenou mapou (QuestMapFrame:IsShown() je pořád true) a ve skupině
-- velmi často; zápis jinam by v okně NPC ukázal naposledy přijatý quest místo nabízeného.
function ns.QuestInfoOwnedByLog()
    local header = _G.QuestInfoTitleHeader
    if not (header and header.IsVisible and header:IsVisible()) then return false end
    local f = _G.QuestInfoFrame or (header.GetParent and header:GetParent())
    for _ = 1, 12 do
        if not f then break end
        if f == QuestFrame then return false end
        f = f.GetParent and f:GetParent()
    end
    for _, log in ipairs({ _G.QuestMapFrame or false, _G.QuestLogPopupDetailFrame or false, _G.QuestLogFrame or false }) do
        if log and log.IsVisible and log:IsVisible() then return true end
    end
    return false
end

local function ApplyLogDetails()
    local questID = SelectedLogQuestID()
    local parent = QuestMapFrame or QuestLogFrame
    local data = GetTranslation(questID)
    if ns.BilingualQuests then
        ns.BilingualQuests.Show(parent, data, questID and LogEnglishTexts(questID) or {}, "detail", questID, logShowOriginal)
    end
    Trace("deník: vybraný quest " .. tostring(questID) .. (GetTranslation(questID) and " (CZ)" or ""))
    if not questID then return end
    if CaptureEnabled() and C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local index = C_QuestLog.GetLogIndexForQuestID(questID)
        if index then CaptureQuestLogEntry(index) end
    end
    if UpdateLogButton then UpdateLogButton(questID) end
    if UpdateLogVoiceButton then Safe("UpdateLogVoiceButton", UpdateLogVoiceButton)(questID) end
    if not IsEnabled() then return end
    if not data then return end
    -- QuestInfoFrame (a jeho QuestInfoTitleHeader/DescriptionText…) je sdílený: hra ho přesouvá
    -- mezi deník a okno questu u NPC. Když právě patří oknu NPC, zápis vybraného questu z deníku
    -- by tam ukázal úplně jiný quest (QUEST_LOG_UPDATE chodí i při rozhovoru s NPC).
    if not ns.QuestInfoOwnedByLog() then return end
    local texts = ViewTexts(data, LogEnglishTexts(questID), logShowOriginal)
    FQLearn(questID, _G.QuestInfoTitleHeader and QuestInfoTitleHeader:GetText())
    WriteDetail({ title = FQTag(questID, texts.title, "enableQuestLog"), description = texts.description, objective = texts.objective })
end

----------------------------------------------------------------------
-- Popisky rozhraní questů (nadpisy, tlačítka). Překládáme jen známé
-- anglické texty na konkrétních prvcích, nic jiného v UI neměníme.
----------------------------------------------------------------------

local UI_CZ = {
    ["Description"] = "Popis",
    ["Quest Log"] = "Deník úkolů",
    ["Track Quest"] = "Sledovat úkol",
    ["Abandon Quest"] = "Zahodit úkol",
    ["Share Quest"] = "Sdílet úkol",
    ["Exit"] = "Zavřít",
    ["All"] = "Vše",
    ["Quest Objectives"] = "Cíle questu",
    ["Rewards"] = "Odměny",
    ["Reward"] = "Odměna",
    ["You will receive:"] = "Dostaneš:",
    ["You will also receive:"] = "Dále dostaneš:",
    ["You will be able to choose one of these rewards:"] = "Můžeš si vybrat jednu z těchto odměn:",
    ["Choose your reward:"] = "Vyber si odměnu:",
    ["Experience:"] = "Zkušenosti:",
    ["Required items:"] = "Požadované předměty:",
    ["Accept"] = "Přijmout",
    ["Decline"] = "Odmítnout",
    ["Complete Quest"] = "Dokončit quest",
    ["Continue"] = "Pokračovat",
    ["Goodbye"] = "Sbohem",
    ["Current Quests"] = "Aktuální úkoly",
    ["Available Quests"] = "Dostupné úkoly",
    ["Cancel"] = "Zrušit",
    ["Back"] = "Zpět",
    ["Abandon"] = "Zahodit",
    ["Share"] = "Sdílet",
    ["Track"] = "Sledovat",
    ["Untrack"] = "Nesledovat",
    -- tlačítka DialogueUI
    ["Complete"] = "Dokončit",
    ["Incomplete"] = "Nedokončeno",
    ["Quest Accepted"] = "Úkol přijat",
    ["Quest Log Is Full"] = "Deník je plný",
}
ns.UI_CZ = UI_CZ

-- Popisek česky, nebo (popisky okna anglicky) zpět anglicky. __wowfKeepEN: popisek nechá být
-- i překlad popisků rozhraní (UIText.lua), jinak by ho vrátil do češtiny.
local function LocalizeFontString(fs, kind, wantCz)
    if not (fs and fs.GetText and fs.SetText) then return end
    local text = fs:GetText() or ""
    local target = fs.GetFontString and fs:GetFontString() or fs
    if wantCz then
        fs.__wowfKeepEN = nil
        local cz = UI_CZ[text]
        local questCount = text:match("^Quests: (%d+/%d+)$")
        if questCount then cz = "Úkoly: " .. questCount end
        if cz then
            fs.__wowfUiEN, fs.__wowfUiCZ = text, cz
            fs:SetText(cz)
            if cz:find("[\128-\255]") then UseCzechFont(target, kind) end
        end
    else
        fs.__wowfKeepEN = true
        if fs.__wowfUiCZ and text == fs.__wowfUiCZ then
            fs:SetText(fs.__wowfUiEN)
            RestoreFont(target)
        end
    end
end

local function LocalizeQuestUI()
    local wantCz = IsEnabled() and QuestUICz()
    local rewards = QuestInfoRewardsFrame
    -- Client variants omit some globals. ipairs would stop at the first missing
    -- header and skip every remaining reward label in Classic Era.
    for _, fs in pairs({
        QuestInfoDescriptionHeader, QuestInfoObjectivesHeader, QuestInfoRewardsHeader,
        rewards and rewards.Header, rewards and rewards.ItemChooseText, rewards and rewards.ItemReceiveText,
        rewards and rewards.XPFrame and rewards.XPFrame.ReceiveText, QuestInfoXPFrame and QuestInfoXPFrame.ReceiveText,
        QuestProgressRequiredItemsText,
        CurrentQuestsText, AvailableQuestsText,
    }) do
        LocalizeFontString(fs, "quest", wantCz)
    end
    for _, name in ipairs({ "QuestFrameAcceptButton", "QuestFrameDeclineButton", "QuestFrameCompleteQuestButton",
        "QuestFrameCompleteButton", "QuestFrameGoodbyeButton", "QuestFrameCancelButton" }) do
        local b = _G[name]
        if b and b.GetText then LocalizeFontString(b, "ui", wantCz) end
    end
    -- detail v deníku (mapě): tlačítka a nadpis odměn jsou v různých verzích klienta zanořené
    -- jinak (BackFrame.BackButton, RewardsFrame…), proto projdeme celý strom a měníme jen
    -- texty, které přesně odpovídají známému popisku
    local function walk(frame, depth)
        if depth > 6 or not frame then return end
        if frame.GetText and frame.SetText and frame.GetObjectType and frame:GetObjectType() == "Button" then
            LocalizeFontString(frame, "ui", wantCz)
        end
        if frame.GetRegions then
            for _, region in ipairs({ frame:GetRegions() }) do
                if region:GetObjectType() == "FontString" then LocalizeFontString(region, "quest", wantCz) end
            end
        end
        if frame.GetChildren then
            for _, child in ipairs({ frame:GetChildren() }) do walk(child, depth + 1) end
        end
    end
    walk(QuestMapFrame and QuestMapFrame.DetailsFrame, 0)
    walk(rewards, 0)
    if not QuestMapFrame then walk(QuestLogFrame, 0) end
    walk(_G.MapQuestInfoRewardsFrame, 0)
end

local function OnQuestInfoDisplay(template)
    Trace("QuestInfo_Display šablona=" .. TemplateName(template) .. " QuestFrame=" .. tostring(QuestFrame and QuestFrame:IsShown()))
    if IsLogTemplate(template) or not (QuestFrame and QuestFrame:IsShown()) then
        ApplyLogDetails()
    else
        local name = TemplateName(template)
        ns.ScheduleQuestFramePaint(name == "QUEST_TEMPLATE_DETAIL" and "detail"
            or name == "QUEST_TEMPLATE_REWARD" and "reward" or nil)
    end
    LocalizeQuestUI()
end

----------------------------------------------------------------------
-- Seznam questů v deníku a tooltip - anglický název nahradíme českým
----------------------------------------------------------------------

-- Anglický název a cíl questu tak, jak je zná hra (abychom věděli, co nahradit).
local function EnglishQuestTexts(questID)
    local title, objective
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then title = C_QuestLog.GetTitleForQuestID(questID) end
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID and GetQuestLogQuestText then
        local index = C_QuestLog.GetLogIndexForQuestID(questID)
        if index then
            local _, obj = GetQuestLogQuestText(index)
            objective = obj
            if not title then title = QL.Info(index) end
        end
    end
    if not title then
        for i=1,QL.Num() do
            local original, isHeader, id=QL.Info(i)
            if not isHeader and id==questID then title=original; break end
        end
    end
    return title, objective
end

local function ReplacePlain(text, old, new)
    if not text or not old or old == "" or not new then return nil end
    local s, e = text:find(old, 1, true)
    if not s then return nil end
    return text:sub(1, s - 1) .. new .. text:sub(e + 1)
end

local function TranslateQuestButton(button)
    local questID = button.questID
    local fs = button.Text or button.text
    if not questID or not fs or not fs.GetText then return false end
    local data = GetTranslation(questID)
    FQLearn(questID, fs:GetText())
    local english = data and TitleMode() ~= "en" and EnglishQuestTexts(questID)
    local czTitle = english and FQTag(questID, QuestTitle(data), "enableQuestLog")
    local replaced = czTitle and ReplacePlain(fs:GetText(), english, czTitle)
    if replaced and FQ_Options then -- štítek Forever Quests za anglickým názvem už nesedí, máme vlastní
        local text, color = FQTagParts()
        replaced = ReplacePlain(replaced, " |cff" .. color .. text .. "|r", "") or replaced
    end
    if replaced then
        fs:SetText(replaced)
        UseCzechFont(fs, "ui")
        return true
    end
    -- Another layout pass can reset the font while leaving our Czech title.
    -- In that case RestoreFont would remove Czech glyphs from a translated row.
    if czTitle and fs:GetText() and fs:GetText():find(czTitle, 1, true) then
        UseCzechFont(fs, "ui")
        return true
    end
    RestoreFont(fs) -- recyklované tlačítko teď nese anglický quest
    return false
end

local AlignClassicQuestTitle
-- Přeložené názvy v seznamu deníku (Era i nový deník, ten s modern=true). Jedna tabulka:
-- hlavní blok Core.lua je na limitu 200 lokálních proměnných Lua 5.1.
local legacyQuestTitles = setmetatable({}, {__mode="k"})
-- Název v novém deníku přeložený živě v SetText hry, než si hra změří výšku tlačítka (QuestObjectives.lua).
-- Výšky ani rozložení deníku addon nemění: SetHeight / Layout z addonu zašpiní (taint) deník i přehled úkolů.
function ns.TranslateLogTitleLive(button, fs)
    local original = fs:GetText()
    if TranslateQuestButton(button) and fs:GetText() ~= original then
        legacyQuestTitles[fs] = { original = original, shown = fs:GetText(), modern = true, live = true }
    else
        legacyQuestTitles[fs] = nil
    end
end

local function TranslateQuestList()
    local live = ns.LiveTextHooked == true and IsEnabled() and TitleMode() ~= "en"
    for fs, previous in pairs(legacyQuestTitles) do
        -- živě přeložené názvy nechat: hra je už změřila česky (vrací se jen při vypnutí)
        if not (live and previous.live) then
            local same = fs:GetText()==previous.shown
            if same then fs:SetText(previous.original) end
            if same or not previous.modern then RestoreFont(fs) end
            legacyQuestTitles[fs]=nil
        end
    end
    if not IsEnabled() then return end
    if not QuestScrollFrame then
        -- Era uses numbered FauxScrollFrame rows instead of questID children.
        if not QuestLogFrame or not GetQuestLogTitle then return end
        local offset=QuestLogListScrollFrame and FauxScrollFrame_GetOffset and FauxScrollFrame_GetOffset(QuestLogListScrollFrame) or 0
        for i=1,(QUESTS_DISPLAYED or 50) do
            local button=_G["QuestLogTitle"..i]
            if button and button:IsShown() then
                local index=button.GetID and button:GetID()
                if not index or index<1 then index=offset+i end
                local title,isHeader,questID=QL.Info(index)
                local fs=button.Text or button.text or _G["QuestLogTitle"..i.."NormalText"]
                    or (button.GetFontString and button:GetFontString())
                if not isHeader and questID and fs and fs.GetText then
                    if AlignClassicQuestTitle then AlignClassicQuestTitle(button,fs) end
                    local original=fs:GetText()
                    if TranslateQuestButton({questID=questID,Text=fs}) then
                        legacyQuestTitles[fs]={original=original,shown=fs:GetText()}
                    end
                end
            end
        end
        if ns.RefreshQuestLogObjectives then ns.RefreshQuestLogObjectives() end
        return
    end
    local count = 0
    local function walk(frame, depth)
        if depth > 4 or not frame or not frame.GetChildren then return end
        for _, child in ipairs({ frame:GetChildren() }) do
            -- Řádek cíle (s pomlčkou Dash) má také questID a Text. Název v něm nahrazovat nesmíme:
            -- cíl často název obsahuje a změněný text by pak QuestObjectives nepoznal ani nezvětšil.
            if child.questID and child.Dash then
                -- cíle překládá QuestObjectives
            elseif child.questID and child:IsShown() then
                local fs = child.Text or child.text
                local previous = fs and legacyQuestTitles[fs]
                if previous and previous.live then
                    -- přeloženo živě; hra mohla tlačítku vrátit font
                    if fs:GetText() == previous.shown then UseCzechFont(fs, "ui"); count = count + 1 end
                elseif not live then
                    -- bez háčku SetText (starší klient) jen text: výšky se neupravují
                    local original = fs and fs.GetText and fs:GetText()
                    if TranslateQuestButton(child) then
                        count = count + 1
                        local shown = fs:GetText()
                        if shown ~= original then
                            legacyQuestTitles[fs] = { original = original, shown = shown, modern = true }
                        end
                    end
                end
            else
                walk(child, depth + 1)
            end
        end
    end
    walk(QuestScrollFrame.Contents or QuestScrollFrame, 0)
    Trace("seznam deníku: přeloženo názvů " .. count)
    if ns.RefreshQuestLogObjectives then ns.RefreshQuestLogObjectives() end
end

do
local questListRefreshPending = false
function ns.RefreshQuestListAfterLayout()
    TranslateQuestList()
    if questListRefreshPending then return end
    questListRefreshPending = true
    C_Timer.After(0, Safe("fonty seznamu questů po vykreslení", function()
        questListRefreshPending = false
        TranslateQuestList()
    end))
end
end

-- řádky tooltipu, kterým jsme změnili font - po skrytí tooltipu se vrátí
local tooltipFonts = {}

local function RestoreTooltipFonts()
    for i = #tooltipFonts, 1, -1 do
        RestoreFont(tooltipFonts[i])
        tooltipFonts[i] = nil
    end
end

-- řádek tooltipu, kterému jiný soubor addonu nastavil český font
function ns.TrackTooltipFont(fs)
    tooltipFonts[#tooltipFonts + 1] = fs
end

-- Pro ostatní addony WoWF.cz (bestiář): český font na řádek tooltipu, po skrytí tooltipu se vrátí původní
if WowfCZVoice then
    WowfCZVoice.CzechTooltipLine = function(fs)
        if not fs or fs.__wowfFontActive then return end
        UseCzechFont(fs, "ui")
        tooltipFonts[#tooltipFonts + 1] = fs
    end
end

local function TranslateQuestTooltip(button)
    if not IsEnabled() or not button or not button.questID then return end
    local data = GetTranslation(button.questID)
    if not data then return end
    local engTitle, engObjective = EnglishQuestTexts(button.questID)
    local czTitle = QuestTitle(data)
    local czObjective = QuestTextCz() and Field(data.Objective)
    local tip = GameTooltip
    for i = 1, tip:NumLines() do
        local line = _G["GameTooltipTextLeft" .. i]
        local text = line and line:GetText()
        if text then
            if czTitle and text == engTitle then
                line:SetText(czTitle)
                UseCzechFont(line, "ui")
                tooltipFonts[#tooltipFonts + 1] = line
            elseif czObjective and engObjective and text == engObjective then
                line:SetText(czObjective)
                UseCzechFont(line, "ui")
                tooltipFonts[#tooltipFonts + 1] = line
            end
        end
    end
    tip:Show()
end

----------------------------------------------------------------------
-- Tlačítko originálu v detailu questu v deníku
----------------------------------------------------------------------

LogEnglishTexts = function(questID)
    local title, objective = EnglishQuestTexts(questID)
    local description
    local index = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(questID)
        or QL.SelectedIndex()
    if index and index > 0 then
        local originalTitle, isHeader, id = QL.Info(index)
        if not isHeader and id == questID then
            title = title or originalTitle
            if GetQuestLogQuestText then description, objective = GetQuestLogQuestText(index) end
        end
    end
    return { title = title, description = description, objective = objective }
end

local function IsClassicQuestLayout()
    -- Forever can expose Classic APIs too; its interface has its own layout.
    return WOW_PROJECT_ID ~= nil and WOW_PROJECT_CLASSIC ~= nil
        and WOW_PROJECT_ID == WOW_PROJECT_CLASSIC and select(4, GetBuildInfo()) ~= 16001
end

-- Native Era buttons can center their auto-sized NormalText. Keep the original
-- visible text origin when the Czech title has a different measured width.
AlignClassicQuestTitle = function(button, text)
    if not IsClassicQuestLayout() or not text.GetLeft or not button.GetLeft
        or not text.GetTop or not button.GetTop then return end
    local left,top=text:GetLeft(),text:GetTop()
    local rowLeft,rowTop=button:GetLeft(),button:GetTop()
    if not left or not top or not rowLeft or not rowTop then return end
    local width=text:GetWidth()
    local justify=text:GetJustifyH()
    if justify=="CENTER" then left=left+math.max(0,width-text:GetStringWidth())/2
    elseif justify=="RIGHT" then left=left+math.max(0,width-text:GetStringWidth()) end
    local x,y=left-rowLeft,top-rowTop
    text:ClearAllPoints(); text:SetPoint("TOPLEFT",button,"TOPLEFT",x,y)
    text:SetWidth(math.max(1,button:GetWidth()-x-8)); text:SetJustifyH("LEFT")
end

local function StyleQuestHeaderButton(button)
    local text = button.GetFontString and button:GetFontString()
    if not text then return end
    UseCzechFont(text, "ui")
    if IsClassicQuestLayout() then TrySetFont(text, ns.UiFontPath(), 12, "") end
end

-- Okno rozhovoru i questu ve Forever má jméno NPC uprostřed lišty nahoře – přesně tam, kde byla naše
-- tlačítka, takže ho zakrývala. Proto jsou malá:
--   * "strip": herní okno – v tmavém pruhu pod lištou, vpravo nad vnitřním rámem (Inset),
--   * "skin": EllesmereUI (modul Blizzard Skin) portrét odstraní a jméno vycentruje do 25px lišty
--     přes celou šířku – tlačítka jsou vlevo v liště.
-- Era má jiné okno (LayoutQuestHeaderButtons), tam se nic nemění.
-- V ns a v bloku do: hlavní blok Core.lua je na limitu 200 lokálních proměnných.
do
    local CompactHeader = { FONT_SIZE = 10, HEIGHT = 18, TOP_BAR = 25, STRIP_TOP = 40 }
    ns.CompactHeader = CompactHeader

    -- Klíče oken ("gossip", "quest") a "off" podle EllesmereUI.GetBlizzWindowStyle
    function CompactHeader.Skinned(winKey)
        local eui = _G.EllesmereUI
        if type(eui) ~= "table" or type(eui.GetBlizzWindowStyle) ~= "function" then return false end
        local ok, style = pcall(eui.GetBlizzWindowStyle, winKey)
        return ok and type(style) == "string" and style ~= "off"
    end

    -- "skin", "strip", nebo nil = původní velká tlačítka. Skin se bez /reload nesundá, proto
    -- jednou zvolené "skin" zůstává.
    function CompactHeader.Place(toggle, winKey)
        if toggle.wowfPlace == "skin" or CompactHeader.Skinned(winKey) then return "skin" end
        if select(4, GetBuildInfo()) == 16001 then return "strip" end
        return nil
    end

    -- Písmo jako font objekty tlačítka: přímé SetFont by tlačítko při najetí myší nebo vypnutí
    -- přepsalo zpátky na velké písmo šablony.
    function CompactHeader.Fonts()
        if not CreateFont then return nil end
        local fonts = CompactHeader.fonts
        if not fonts then
            fonts = {}
            for key, color in pairs({ normal = { 1, 0.82, 0 }, highlight = { 1, 1, 1 }, disabled = { 0.5, 0.5, 0.5 } }) do
                local font = CreateFont("WowfCZ_HeaderFont_" .. key)
                font:SetTextColor(color[1], color[2], color[3])
                font:SetShadowColor(0, 0, 0, 1)
                font:SetShadowOffset(1, -1)
                fonts[key] = font
            end
            CompactHeader.fonts = fonts
        end
        local path, size = ns.UiFontPath(), CompactHeader.FONT_SIZE -- písmo jde v nastavení změnit
        for _, font in pairs(fonts) do
            if not TrySetFont(font, path, size, "") then TrySetFont(font, FRIZ_CZ, size, "") end
        end
        return fonts
    end

    -- Malé tlačítko má šířku podle textu (CZ/EN, Přehrát/Zastavit)
    function CompactHeader.Fit(button)
        local text = button and button.wowfCompact and button:GetFontString()
        local width = text and text:GetStringWidth()
        if type(width) == "number" and width > 0 then button:SetWidth(math.ceil(width) + 12) end
    end

    -- Malá tlačítka podle místa (CompactHeader.Place). Popisek ukazuje jen jazyk, zbytek je v tooltipu.
    function CompactHeader.Layout(frame, place, toggle, voice, tooltipTitle)
        local fonts = CompactHeader.Fonts()
        local function Shrink(button)
            if not button.wowfCompact then
                button.wowfCompact = true
                button:SetHeight(CompactHeader.HEIGHT)
                if fonts then
                    button:SetNormalFontObject(fonts.normal)
                    button:SetHighlightFontObject(fonts.highlight)
                    button:SetDisabledFontObject(fonts.disabled)
                end
            end
            CompactHeader.Fit(button)
        end
        Shrink(toggle)
        if voice then Shrink(voice) end
        toggle.wowfPlace = place
        toggle:ClearAllPoints()
        if voice then voice:ClearAllPoints() end
        if place == "skin" then
            -- přepínač vlevo v liště, dabing hned za ním
            toggle:SetPoint("LEFT", frame, "TOPLEFT", 8, -CompactHeader.TOP_BAR / 2)
            if voice then voice:SetPoint("LEFT", toggle, "RIGHT", 3, 0) end
        else
            -- přepínač vpravo nad vnitřním rámem, dabing vlevo od něj
            if frame.Inset then
                toggle:SetPoint("BOTTOMRIGHT", frame.Inset, "TOPRIGHT", -2, 5)
            else
                toggle:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -CompactHeader.STRIP_TOP)
            end
            if voice then voice:SetPoint("RIGHT", toggle, "LEFT", -3, 0) end
        end
        if not toggle.wowfCompactTooltip then
            toggle.wowfCompactTooltip = true
            toggle:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(tooltipTitle())
                GameTooltip:AddLine("Přepne mezi českým překladem a anglickým originálem.", 1, 1, 1, true)
                if ns.UseFrizTooltip then ns.UseFrizTooltip(GameTooltip) end
                GameTooltip:Show()
            end)
            toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
    end
end

local function LayoutQuestHeaderButtons(questBtn, voiceBtn)
    local place = ns.CompactHeader.Place(questBtn, "quest")
    if place then
        ns.CompactHeader.Layout(QuestFrame, place, questBtn, voiceBtn, function()
            return "Quest " .. tostring(currentQuestID or "?")
        end)
        return
    end
    questBtn:ClearAllPoints()
    -- Era has a portrait/name bar above an empty strip. Keep controls inside
    -- that strip, clear of both the NPC name and the parchment's quest title.
    questBtn:SetPoint("TOPRIGHT", QuestFrame, "TOPRIGHT", -30, IsClassicQuestLayout() and -56 or -2)
    voiceBtn:ClearAllPoints()
    voiceBtn:SetPoint("RIGHT", questBtn, "LEFT", -4, 0)
    StyleQuestHeaderButton(questBtn)
    StyleQuestHeaderButton(voiceBtn)
end

local function CreateLogButton()
    local details = QuestMapFrame and QuestMapFrame.DetailsFrame or QuestLogFrame
    if not details then return nil end
    local b = (ns.Gamepad and ns.Gamepad.CreateNativeControl or CreateFrame)("Button", "WOWF_ToggleButtonLog", details, "UIPanelButtonTemplate")
    b:SetSize(40, 20)
    StyleQuestHeaderButton(b)
    if IsClassicQuestLayout() and not QuestMapFrame and QuestLogDetailScrollFrame then
        b:SetSize(44,20)
        b:SetPoint("BOTTOMLEFT",QuestLogDetailScrollFrame,"TOPLEFT",4,4)
    elseif not QuestMapFrame and QuestLogDetailScrollFrame then
        b:SetPoint("BOTTOMRIGHT", QuestLogDetailScrollFrame, "TOPRIGHT", -72, 2)
    else
        b:SetPoint("TOPRIGHT", details, "TOPRIGHT", -8, -3)
    end
    b:SetFrameLevel(details:GetFrameLevel() + 20)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(ViewIsCz(logShowOriginal) and "Zobrazit anglický originál" or "Zobrazit český překlad")
        GameTooltip:AddLine("Co je česky natrvalo, nastavíš v /wowf (stránka Jazyk).", 1, 1, 1, true)
        if ns.UseFrizTooltip then ns.UseFrizTooltip(GameTooltip) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    Trace("deník: vytvořeno tlačítko originálu")
    return b
end

local function ToggleLogOriginal()
    logShowOriginal = not logShowOriginal
    local questID = SelectedLogQuestID()
    if not questID then return end
    ApplyLogDetails()
    if not QuestMapFrame then
        -- Starý deník má jiné FontStringy než QuestInfo_Display.
        local data = GetTranslation(questID)
        if data then
            local texts = ViewTexts(data, LogEnglishTexts(questID), logShowOriginal)
            SetFrameText("QuestLogQuestTitle", texts.title)
            SetFrameText("QuestLogQuestDescription", texts.description)
            SetFrameText("QuestLogObjectivesText", texts.objective)
        end
    end
    if GameTooltip:IsOwned(WOWF_ToggleButtonLog) then WOWF_ToggleButtonLog:GetScript("OnEnter")(WOWF_ToggleButtonLog) end
end

-- Tlačítko dabingu v detailu questu v deníku: přehraje quest znovu (kdekoli, bez NPC)
UpdateLogVoiceButton = function(questID)
    local voice = WowfCZVoice
    local details = QuestMapFrame and QuestMapFrame.DetailsFrame
    local parent = details or QuestLogFrame
    if not parent or not voice then return end
    local b = _G["WOWF_VoiceButtonLog"]
    if not b then
        b = (ns.Gamepad and ns.Gamepad.CreateNativeControl or CreateFrame)("Button", "WOWF_VoiceButtonLog", parent, "UIPanelButtonTemplate")
        b:SetSize(64, 20)
        if details then
            b:SetPoint("TOPRIGHT", details, "TOPRIGHT", -52, -3)
        elseif IsClassicQuestLayout() and QuestLogDetailScrollFrame then
            local toggle=_G.WOWF_ToggleButtonLog or CreateLogButton()
            b:SetSize(78,20)
            b:SetPoint("LEFT",toggle,"RIGHT",6,0)
        elseif QuestLogDetailScrollFrame then
            b:SetPoint("BOTTOMRIGHT", QuestLogDetailScrollFrame, "TOPRIGHT", 0, 2)
        else
            b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -60, -40)
        end
        b:SetFrameLevel(parent:GetFrameLevel() + 20)
        b:SetText("Přehrát")
        StyleQuestHeaderButton(b)
        b:SetScript("OnClick", Safe("přehrát z deníku", function(self)
            if voice.IsPlaying() and voice.now and voice.now.questID == self.questID then
                voice.Stop()
            else
                voice.QueueQuest(self.questID) -- zařadit za to, co už hraje
            end
        end))
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Český dabing")
            GameTooltip:AddLine("Zařadí namluvený quest do fronty; když nic nehraje, začne hned. "
                .. "Další části (průběh, odevzdání) přepneš v okně přehrávače.", 1, 1, 1, true)
            voice.CzechTooltip()
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    b.questID = questID
    b:SetShown(voice.Enabled() and questID ~= nil and voice.FirstClip(questID) ~= nil)
end

UpdateLogButton = function(questID)
    local b = _G["WOWF_ToggleButtonLog"] or CreateLogButton()
    if not b then return end
    if not b.wowfClick then
        b:SetScript("OnClick", Safe("ToggleLogOriginal", ToggleLogOriginal))
        b.wowfClick = true
    end
    if not IsEnabled() or not GetTranslation(questID) then
        b:Hide()
        return
    end
    b:SetText(ViewIsCz(logShowOriginal) and "EN" or "CZ")
    b:Show()
end

----------------------------------------------------------------------
-- Pozdravy / gossip NPC
----------------------------------------------------------------------

local SetGossipRowText, SetGossipText
do
    local function FindGossipGreetingText()
        -- Moderní GossipFrame (ScrollBox) - globální GossipGreetingText neexistuje
        if not (GossipFrame and GossipFrame.GreetingPanel and GossipFrame.GreetingPanel.ScrollBox) then
            return _G["GossipGreetingText"]
        end
        for _, gtFrame in GossipFrame.GreetingPanel.ScrollBox:EnumerateFrames() do
            if gtFrame.GreetingText then
                return gtFrame.GreetingText, gtFrame
            end
        end
        return nil
    end

    -- Ve Forever si navigace ovladače drží nativní řádky a jejich rozložení. Přepisujeme jen
    -- FontString. Když se překlad nevejde, vrátíme původní text místo přestavby ScrollBoxu.
    local rejectedGossipText = setmetatable({}, { __mode = "k" })
    SetGossipRowText = function(fs, height, shown, useUiFont)
        if not (fs and fs.GetText and fs.GetStringHeight and height and height > 0) then return false end
        local current = fs:GetText()
        if current == shown then return true, false end
        local width = fs.GetWidth and fs:GetWidth()
        local rejected = rejectedGossipText[fs]
        if rejected and rejected.current == current and rejected.shown == shown
            and rejected.height == height and rejected.width == width then return false end

        if useUiFont then UseCzechFont(fs, "ui") end
        fs:SetText(shown)
        if fs:GetStringHeight() <= height and not (fs.IsTruncated and fs:IsTruncated()) then
            rejectedGossipText[fs] = nil
            return true, true
        end
        if useUiFont then RestoreFont(fs) end
        fs:SetText(current)
        rejectedGossipText[fs] = { current = current, shown = shown, height = height, width = width }
        return false
    end

    SetGossipText = function(text)
        local scrollBox = GossipFrame and GossipFrame.GreetingPanel and GossipFrame.GreetingPanel.ScrollBox
        if scrollBox and ns.Gamepad and ns.Gamepad.IsActive() then
            local visible, row = FindGossipGreetingText()
            return SetGossipRowText(visible, row and row:GetHeight(), text)
        end
        if scrollBox and scrollBox.GetDataProvider and scrollBox.SetDataProvider then
            local provider = scrollBox:GetDataProvider()
            if not provider then return false end
            for _, data in provider:Enumerate() do
                if data.greetingTextFrame then
                    -- ScrollBox měří výšku z dat, ne z právě viditelného FontStringu.
                    -- Pouhé SetText nechá volby na místě pod původním (kratším) textem.
                    local visible = FindGossipGreetingText()
                    local overwritten = visible and visible.GetText and visible:GetText() ~= text
                    if data.text ~= text or overwritten then
                        data.text = text
                        scrollBox:SetDataProvider(provider, true) -- zahodí uložené výšky, zachová pozici
                        return true, true
                    end
                    return true, false
                end
            end
            return false
        end
        local gt = FindGossipGreetingText()
        if gt then
            if gt.GetText and gt:GetText() == text then return true, false end
            gt:SetText(text)
            return true, true
        end
        return false
    end
end

-- Jedno NPC má víc textů (podmenu po kliknutí na volbu, náhodné varianty, texty podle stavu questu)
-- a voleb. Data nesou ke každému překladu anglický originál; překlad se hledá podle textu, který hra
-- právě ukazuje. Bez shody zůstane angličtina - lepší než překlad jiného textu.
--   WowfCZ_GreetingData[npcID] = { QuestGreeting = {en, cz}, Gossip = {{en, cz}, ...}, Options = {{en, cz}, ...} }

local function NormText(s)
    s = s:gsub("%$[Bb]", " "):gsub("%s+", " ")
    return Trim(s):lower()
end

-- Anglická šablona -> Lua vzor, ve kterém proměnné ($N, $C, $R, $G...;) odpovídají čemukoli
-- (originál mohla zachytit jiná postava, rod NPC místo hráče apod.).
local patternCache = {}
local function TemplatePattern(en)
    local p = patternCache[en]
    if not p then
        local s = en:gsub("%$[Gg][^;]*;", "\1"):gsub("%$[NnCcRr]", "\1")
        s = NormText(s):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
        p = "^" .. s:gsub("\1", ".-") .. "$"
        patternCache[en] = p
    end
    return p
end

local function AsPair(item)
    if type(item) == "string" then return { cz = item } end -- starý formát dat (jen český text)
    if type(item) == "table" and type(item.cz) == "string" then return item end
end

local function NpcTexts(data)
    local list = {}
    if type(data) ~= "table" then return list end
    list[#list + 1] = AsPair(data.QuestGreeting)
    if type(data.Gossip) == "table" then
        for _, item in ipairs(data.Gossip) do list[#list + 1] = AsPair(item) end
    else
        list[#list + 1] = AsPair(data.Gossip)
    end
    return list
end

local function MatchPair(list, shown)
    if type(shown) ~= "string" or shown == "" then return nil end
    local norm = NormText(shown)
    for _, item in ipairs(list) do
        if type(item) == "table" and item.en and NormText(ExpandVariables(item.en)) == norm then return item end
    end
    for _, item in ipairs(list) do
        -- šablona bez pevného textu ("$C") by sedla na cokoli: u strážce Thunder Bluff z volby
        -- "Druid" udělala povolání hráče, takže válečník viděl dvakrát Válečník (hlášení #204)
        if type(item) == "table" and item.en and TemplatePattern(item.en) ~= "^.-$"
            and norm:match(TemplatePattern(item.en)) then return item end
    end
end

ns.MatchPair = MatchPair

-- Překlad bez anglického originálu (starší data) jen na první obrazovce rozhovoru.
local function FallbackPair(list)
    for _, item in ipairs(list) do
        if not item.en then return item end
    end
end

-- Deník se otevírá jako rozhovor s objektem, nikoli jako kniha v ItemTextFrame.
ns.RackmoreLog = {
    en = "I am Ulysses Rackmore, captain of the Gallant. And this is the log of the last few days of my doomed ship.$B$B"
        .. "We were sailing to Feathermoon Stronghold with a shipment of supplies when naga stormed the sides of the Gallant. "
        .. "We drove them back but we knew they'd return. Fearing the loss of my most precious belongings, I steered the Gallant "
        .. "to an island off the coast of Desolace, one with old, night elf ruins. And there I left my treasure chest.",
    cz = "Jsem Ulysses Rackmore, kapitán lodi Gallant. Tohle je zápis z posledních dnů mé lodi, jež byla odsouzena k záhubě.$B$B"
        .. "Pluli jsme se zásobami do Feathermoon Stronghold, když se přes boky lodi Gallant začaly drát nagy. "
        .. "Zahnali jsme je, ale věděli jsme, že se vrátí. Ze strachu, že přijdu o to nejcennější, co mám, jsem zamířil "
        .. "s lodí Gallant k ostrovu u pobřeží Desolace, na němž stojí staré ruiny nočních elfů. Tam jsem nechal truhlu s pokladem.",
}

local function NpcTextPair(npcID, shown, firstScreen)
    if issecretvalue and issecretvalue(shown) then return nil end
    if not npcID then
        if type(shown) ~= "string" or shown == "" then return nil end
        local norm = NormText(shown)
        if norm == NormText(ns.RackmoreLog.en) then return ns.RackmoreLog end
        -- V instanci může chybět GUID. Použij jen přesnou shodu s dlouhou replikou
        -- Ardina z vykopávek. Odhad ID pro přehrávání nepatří do sběru herních dat.
        for _, item in ipairs(NpcTexts(GetGreetingTranslation(262681))) do
            if item.en and item.en:find("Caitlin must be worried sick.", 1, true)
                and norm == NormText(item.en) then return item, 262681 end
        end
        return nil
    end
    local list = NpcTexts(GetGreetingTranslation(npcID))
    return MatchPair(list, shown) or (firstScreen and FallbackPair(list))
end

local function NpcTextTranslation(npcID, shown, firstScreen)
    local item = NpcTextPair(npcID, shown, firstScreen)
    return item and item.cz
end

local function NpcHasQuests(questGreeting)
    if questGreeting then
        return (GetNumAvailableQuests and GetNumAvailableQuests() or 0) > 0
            or (GetNumActiveQuests and GetNumActiveQuests() or 0) > 0
    end
    if C_GossipInfo then
        if C_GossipInfo.GetAvailableQuests and #(C_GossipInfo.GetAvailableQuests() or {}) > 0 then return true end
        if C_GossipInfo.GetActiveQuests and #(C_GossipInfo.GetActiveQuests() or {}) > 0 then return true end
    end
    return (GetNumGossipAvailableQuests and GetNumGossipAvailableQuests() or 0) > 0
        or (GetNumGossipActiveQuests and GetNumGossipActiveQuests() or 0) > 0
end

local function ReadNpcDialog(npcID, text, firstScreen, questGreeting)
    if not (WowfCZVoice and WowfCZVoice.OnNpcDialog) then return end
    local item, speaker = NpcTextPair(npcID, text, firstScreen)
    WowfCZVoice.OnNpcDialog(npcID or speaker, item and item.field, item and ExpandVariables(item.cz), NpcHasQuests(questGreeting))
end

-- Volby ("Continue", "Train me." ...) se opakují u spousty NPC - když konkrétní NPC překlad nemá,
-- použije se překlad stejné volby od jiného NPC.
local optionIndex
local function OptionTranslation(npcID, shown)
    if type(shown) ~= "string" or shown == "" then return nil end
    local data = GetGreetingTranslation(npcID)
    local item = type(data) == "table" and type(data.Options) == "table" and MatchPair(data.Options, shown)
    if item then return item.cz end
    if not optionIndex then
        optionIndex = {}
        for _, d in pairs(WowfCZ_GreetingData) do
            if type(d) == "table" and type(d.Options) == "table" then
                for _, o in ipairs(d.Options) do
                    if type(o) == "table" and o.en and o.cz then
                        local key = NormText(ExpandVariables(o.en))
                        if optionIndex[key] == nil then optionIndex[key] = o.cz end
                    end
                end
            end
        end
    end
    return optionIndex[NormText(shown)]
end

-- Stav otevřeného rozhovoru
local gossip = { npcID = nil, text = nil, options = {}, via = nil, from = nil, first = true, available = false }

local function GossipText()
    if C_GossipInfo and C_GossipInfo.GetText then return C_GossipInfo.GetText() end
    if GetGossipText then return GetGossipText() end
end
ns.NpcTextTranslation, ns.GossipText, ns.Gossip = NpcTextTranslation, GossipText, gossip

local function GossipOptions()
    local out = {}
    if C_GossipInfo and C_GossipInfo.GetOptions then
        for i, info in ipairs(C_GossipInfo.GetOptions() or {}) do
            if info.name and info.name ~= "" then
                out[#out + 1] = { id = info.gossipOptionID, index = info.orderIndex or i, pos = i, name = info.name }
            end
        end
    elseif GetGossipOptions then
        local t = { GetGossipOptions() } -- text1, typ1, text2, typ2, ...
        for i = 1, #t, 2 do
            out[#out + 1] = { index = (i + 1) / 2, pos = (i + 1) / 2, name = t[i] }
        end
    end
    return out
end

-- Kliknutí na volbu: další GOSSIP_SHOW je text, ke kterému tahle volba vede.
local function OnGossipOptionSelected(key, byIndex)
    for _, o in ipairs(gossip.options) do
        if (byIndex and (o.index == key or o.pos == key)) or (not byIndex and o.id ~= nil and o.id == key) then
            gossip.via, gossip.from = o.name, gossip.text
            return
        end
    end
end

-- Česky podle nastavení; po kliknutí na přepínač CZ/EN opak (originál, nebo plný překlad, když je v nastavení
-- rozhovor celý anglicky).
local function GossipWantCz(settingCz)
    if not IsEnabled() then return false end
    if not showOriginal then return settingCz end
    return not (NpcTextCz() or NpcOptionsCz())
end
-- Volby rozhovoru pro cizí okna (DialogueUI): překlad volby a zda ho teď chceme
ns.OptionTranslation = OptionTranslation
ns.GossipOptionsCz = function() return GossipWantCz(NpcOptionsCz()) end

local function TranslateGreetingOnQuestFrame()
    if not GossipWantCz(NpcTextCz()) then return end
    if not GreetingText or not GreetingText:IsVisible() then return end
    local shown = GetGreetingText and GetGreetingText() or cachedGossipOriginal
    local cz = NpcTextTranslation(GetNpcID(), shown, true)
    if cz then
        GreetingText:SetText(ExpandVariables(cz))
    end
end

local function TranslateGossip()
    if not GossipWantCz(NpcTextCz()) then return end
    local cz = NpcTextTranslation(gossip.npcID, gossip.text, gossip.first)
    if not cz then return end
    return SetGossipText(ExpandVariables(cz))
end

local TranslateOptionButton
do
    -- Anglický popisek volby si pamatujeme, ať jde vrátit i s formátováním od hry.
    local gamepadGossipLabels = setmetatable({}, { __mode = "k" })
    TranslateOptionButton = function(button, info)
        info = type(info) == "table" and (info.info or info) or nil
        local en = info and info.name
        if not (button and button.SetText and type(en) == "string") then return end
        local cz = GossipWantCz(NpcOptionsCz()) and OptionTranslation(GetNpcID(), en)
        local shown = cz and ExpandVariables(cz) or en
        local fs = button.GetFontString and button:GetFontString()
        if ns.Gamepad and ns.Gamepad.IsActive() then
            if not (fs and fs.GetText and button.GetHeight) then return end
            local current = fs:GetText()
            local previous = gamepadGossipLabels[fs]
            if previous then
                if current == previous.translated then
                    if cz and previous.name == en and previous.translation == shown then return end
                    current = previous.original
                    fs:SetText(current)
                end
                RestoreFont(fs)
                gamepadGossipLabels[fs] = nil
            end
            local translated = cz and ReplacePlain(current, en, shown)
            if translated and translated ~= current and SetGossipRowText(fs, button:GetHeight(), translated, true) then
                gamepadGossipLabels[fs] = { name = en, original = current, translation = shown, translated = translated }
            end
            return
        end
        if cz then UseCzechFont(fs, "ui") else RestoreFont(fs) end
        button:SetText(shown)
        button.__wowfEN, button.__wowfShown = en, shown
        if button.Resize then
            button:Resize()
        elseif GossipResize then
            GossipResize(button)
        end
    end
end

-- Vrací počet nalezených tlačítek voleb (0 = seznam ještě není vykreslený).
local function ForEachOptionButton(fn)
    local count = 0
    if GossipFrame and GossipFrame.GreetingPanel and GossipFrame.GreetingPanel.ScrollBox then
        for _, f in GossipFrame.GreetingPanel.ScrollBox:EnumerateFrames() do
            local data = f.GetElementData and f:GetElementData()
            local info = type(data) == "table" and data.info
            local isOption = type(info) == "table" and (
                (GOSSIP_BUTTON_TYPE_OPTION ~= nil and data.buttonType == GOSSIP_BUTTON_TYPE_OPTION)
                or (info.gossipOptionID ~= nil and info.questID == nil))
            if isOption then fn(f, info); count = count + 1 end
        end
    else
        for i = 1, (NUMGOSSIPBUTTONS or 32) do
            local b = _G["GossipTitleButton" .. i]
            if b and b:IsShown() and b.type == "Gossip" then
                local text = b:GetText()
                fn(b, { name = (text == b.__wowfShown and b.__wowfEN) or text })
                count = count + 1
            end
        end
    end
    return count
end

local function TranslateGossipOptions()
    return ForEachOptionButton(TranslateOptionButton)
end

local gossipQuestTitles = setmetatable({}, { __mode = "k" })
local function TranslateGossipQuestTitles()
    local scroll = GossipFrame and GossipFrame.GreetingPanel and GossipFrame.GreetingPanel.ScrollBox
    if not scroll then return end
    for _, button in scroll:EnumerateFrames() do
        local entry = button.GetElementData and button:GetElementData()
        local info = type(entry) == "table" and entry.info
        if type(info) == "table" and info.questID and type(info.title) == "string" then
            local fs = button.GetFontString and button:GetFontString() or button.Text
            if fs and fs.GetText then
                local current = fs:GetText()
                local previous = gossipQuestTitles[fs]
                local original = previous and previous.questID == info.questID and previous.shown == current
                    and previous.original or current
                local data = GetTranslation(info.questID)
                local cz = IsEnabled() and data and QuestTitle(data)
                if (cz or previous) and not (previous and previous.questID == info.questID
                    and previous.shown == current and previous.cz == cz and previous.title == info.title) then
                    local shown = cz and ReplacePlain(original, info.title, cz) or original
                    if shown ~= current then fs:SetText(shown) end
                    if cz and shown ~= original then
                        UseCzechFont(fs, "ui")
                        gossipQuestTitles[fs] = { questID = info.questID, original = original,
                            shown = shown, cz = cz, title = info.title }
                    else
                        RestoreFont(fs)
                        gossipQuestTitles[fs] = nil
                    end
                end
            end
        end
    end
end

-- First use may lazily rebuild the panel after GOSSIP_SHOW. Repair during
-- OnUpdate before drawing instead of waiting for a 0.1/0.3/0.7 second retry.
-- This short-lived text/layout repair does not hook native navigation or replay.
local gossipRefreshFrame
local function RefreshGossipSoon()
    local token = {}
    local npcID, text = gossip.npcID, gossip.text
    gossip.refresh = token
    if not gossipRefreshFrame then gossipRefreshFrame = CreateFrame("Frame") end
    local optionsRefreshed = false
    local refresh = Safe("obnovení textu NPC", function()
        if gossip.refresh ~= token or gossip.npcID ~= npcID or gossip.text ~= text then return end
        if GetNpcID() ~= npcID or GossipText() ~= text then return end
        if GossipFrame and GossipFrame.IsShown and not GossipFrame:IsShown() then return end
        if not (GossipWantCz(NpcTextCz()) or GossipWantCz(NpcOptionsCz())) then return end
        local _, changed = TranslateGossip()
        -- Seznam voleb hra při prvním otevření vykreslí až po GOSSIP_SHOW. Dokud se žádné tlačítko nenašlo,
        -- zkoušet dál: háček Setup u tlačítek vytvořených před jeho instalací neplatí (mixin se kopíruje).
        if changed or not optionsRefreshed then
            optionsRefreshed = TranslateGossipOptions() > 0 or #(gossip.options or {}) == 0
        end
    end)
    gossipRefreshFrame:SetScript("OnUpdate", refresh)
    C_Timer.After(0, refresh)
    C_Timer.After(1.2, function()
        if gossip.refresh == token then gossipRefreshFrame:SetScript("OnUpdate", nil) end
    end)
end

----------------------------------------------------------------------
-- Přepínací tlačítka CZ/EN
----------------------------------------------------------------------

local function UpdateQuestButton()
    local button = _G["WOWF_ToggleButtonQuest"]
    if not button then return end
    -- Jen u questu s překladem a jen jazyk (CZ/EN); ID questu je v nápovědě tlačítka. Bez překladu
    -- (i stránka s nabídkou více questů) se tlačítko schová - dřív zůstávalo prázdné nebo „Q? [—]“.
    local compact = button.wowfCompact
    if not (currentQuestID and GetTranslation(currentQuestID)) then
        button:Hide()
        return
    end
    button:Enable()
    button.questID = currentQuestID
    button:SetText(ViewIsCz(showOriginal) and "EN" or "CZ")
    if compact then ns.CompactHeader.Fit(button) end
    if QuestFrame and QuestFrame.IsShown and QuestFrame:IsShown() then button:Show() end
end

local function UpdateGossipButton()
    local button = _G["WOWF_ToggleButtonGossip"]
    if not button then return end
    local compact = button.wowfCompact
    if not gossip.available then
        button:SetText(compact and "—" or "NPC [—]")
        button:Disable()
    else
        button:Enable()
        local cz = GossipWantCz(NpcTextCz()) or GossipWantCz(NpcOptionsCz())
        local lang = cz and "EN" or "CZ"
        button:SetText(compact and lang or ("NPC [" .. lang .. "]"))
    end
    if compact then ns.CompactHeader.Fit(button) end
end

local function ToggleQuestTranslation()
    showOriginal = not showOriginal
    ApplyQuestFrame()
    UpdateQuestButton()
end

local function ToggleGossipTranslation()
    showOriginal = not showOriginal
    if GossipWantCz(NpcTextCz()) then
        TranslateGreetingOnQuestFrame()
        TranslateGossip()
    elseif cachedGossipOriginal then
        if GreetingText and GreetingText:IsVisible() then GreetingText:SetText(cachedGossipOriginal) end
        SetGossipText(cachedGossipOriginal)
    end
    TranslateGossipOptions()
    UpdateGossipButton()
    RefreshGossipSoon()
end

local function OnGossipShow()
    local npcID = GetNpcID()
    local text = GossipText()
    local options = GossipOptions()
    local names = {}
    for i, o in ipairs(options) do names[i] = o.name end
    CaptureDialog(npcID, text, names, gossip.via, gossip.from)

    -- první obrazovka = nové otevření rozhovoru, ne text po kliknutí na volbu
    gossip.first = npcID ~= gossip.npcID or not gossip.via
    gossip.npcID, gossip.text, gossip.options = npcID, text, options
    gossip.via, gossip.from = nil, nil
    gossip.available = NpcTextTranslation(npcID, text, gossip.first) ~= nil
    for _, name in ipairs(names) do
        if gossip.available then break end
        gossip.available = OptionTranslation(npcID, name) ~= nil
    end
    Trace("GOSSIP_SHOW npc " .. tostring(npcID) .. (gossip.available and " (CZ)" or ""))

    showOriginal = false
    currentNpcID = npcID
    cachedGossipOriginal = text
    ReadNpcDialog(npcID, text, gossip.first)
    UpdateGossipButton()
    TranslateGossip()
    RefreshGossipSoon()
end

local function OnGossipClosed()
    gossip.refresh = nil
    if gossipRefreshFrame then gossipRefreshFrame:SetScript("OnUpdate", nil) end
    if WowfCZVoice and WowfCZVoice.OnNpcDialogClosed then WowfCZVoice.OnNpcDialogClosed() end
    gossip.npcID, gossip.text, gossip.via, gossip.from = nil, nil, nil, nil
    gossip.options = {}
end

local function HookGossipOptions()
    -- Quest rows are separate from NPC options and can appear on later scrolls.
    -- Inspect visible rows before drawing; do not modify native Setup mixins or
    -- provider titles (the game and other addons still receive English data).
    local titles = CreateFrame("Frame")
    titles:SetScript("OnUpdate", Safe("názvy questů v nabídce NPC", function()
        if GossipFrame and GossipFrame:IsShown() then TranslateGossipQuestTitles() end
    end))
    -- Choose once per UI session: mixin hooks cannot be safely removed from
    -- existing controls. Switching input modes requires /reload (Gamepad.lua).
    if ns.Gamepad then ns.Gamepad.WatchModeChanges() end
    if ns.Gamepad and ns.Gamepad.IsActive() then
        local refresh = CreateFrame("Frame")
        local elapsed = 0
        refresh:SetScript("OnUpdate", Safe("volby NPC ve Forever", function(_, dt)
            if not ns.Gamepad.IsActive() or not (GossipFrame and GossipFrame:IsShown()) then
                elapsed = 0
                return
            end
            elapsed = elapsed + dt
            if elapsed < 0.15 then return end
            elapsed = 0
            TranslateGossipOptions()
        end))
    elseif GossipOptionButtonMixin and GossipOptionButtonMixin.Setup then
        hooksecurefunc(GossipOptionButtonMixin, "Setup", Safe("TranslateOptionButton", function(...)
            if ns.Gamepad and ns.Gamepad.IsActive() then return end
            TranslateOptionButton(...)
        end))
    end
    if C_GossipInfo and C_GossipInfo.SelectOption then
        hooksecurefunc(C_GossipInfo, "SelectOption", function(id) OnGossipOptionSelected(id) end)
    end
    if C_GossipInfo and C_GossipInfo.SelectOptionByIndex then
        hooksecurefunc(C_GossipInfo, "SelectOptionByIndex", function(i) OnGossipOptionSelected(i, true) end)
    end
    if SelectGossipOption then
        hooksecurefunc("SelectGossipOption", function(i) OnGossipOptionSelected(i, true) end)
    end
end

-- Pro okno přehrávače: název questu (česky, jinak anglicky z deníku / zachycených textů) a text části questu
if WowfCZVoice then
    local PART_FIELD = { accept = "Description", progress = "Progress", complete = "Reward" }

    WowfCZVoice.TitleFor = function(questID)
        local english = EnglishQuestTexts(questID)
        if not english then
            local c = WowfCZ_DB.capture
            local rec = c and c.quests and c.quests[questID]
            english = rec and rec.title
        end
        if not english and QuestFrame and QuestFrame:IsShown() and GetCurrentQuestID() == questID and GetTitleText then
            english = GetTitleText()
        end
        local data = GetTranslation(questID)
        return (data and QuestTitle(data)) or english
    end

    -- české písmo pro řádky tooltipu (výchozí font diakritiku neumí); po skrytí tooltipu se vrátí
    WowfCZVoice.CzechTooltip = function()
        if ns.UseFrizTooltip then return ns.UseFrizTooltip(GameTooltip) end
        for i = 1, GameTooltip:NumLines() do
            local line = _G["GameTooltipTextLeft" .. i]
            if line then
                UseCzechFont(line, "ui")
                tooltipFonts[#tooltipFonts + 1] = line
            end
        end
    end

    WowfCZVoice.TextFor = function(questID, part)
        local data = GetTranslation(questID)
        local text = data and PART_FIELD[part] and Field(data[PART_FIELD[part]])
        if not text then return nil end
        return ns.SubtitleText(text)
    end
end

-- Tlačítko dabingu vedle CZ/EN: Přehrát / Zastavit, jen když má quest nahrávku (balíčky WowfCZ_Dabing_…)
local function UpdateVoiceButton()
    local button = _G["WOWF_VoiceButton"]
    if not button then return end
    local voice = WowfCZVoice
    if not (voice and voice.lastClip) then
        button:Hide()
        return
    end
    button:SetText(voice.current == voice.lastClip and "Zastavit" or "Přehrát")
    if button.wowfCompact then ns.CompactHeader.Fit(button) end
    button:Show()
end

local function CreateToggleButtons()
    local questBtn = (ns.Gamepad and ns.Gamepad.CreateNativeControl or CreateFrame)("Button", "WOWF_ToggleButtonQuest", QuestFrame, "UIPanelButtonTemplate")
    questBtn:SetSize(110, 22)
    questBtn:SetPoint("TOPRIGHT", QuestFrame, "TOPRIGHT", -30, -2)
    questBtn:SetScript("OnClick", ToggleQuestTranslation)
    questBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Přepnout češtinu / originál")
        if self.questID then GameTooltip:AddLine("Quest " .. self.questID, 0.7, 0.7, 0.7) end
        GameTooltip:Show()
    end)
    questBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    questBtn:Hide()
    QuestFrame:HookScript("OnShow", function() UpdateQuestButton() end)
    QuestFrame:HookScript("OnHide", function() questBtn:Hide() end)

    local voiceBtn = (ns.Gamepad and ns.Gamepad.CreateNativeControl or CreateFrame)("Button", "WOWF_VoiceButton", QuestFrame, "UIPanelButtonTemplate")
    voiceBtn:SetSize(80, 22)
    voiceBtn:SetPoint("RIGHT", questBtn, "LEFT", -4, 0)
    voiceBtn:SetScript("OnClick", function() WowfCZVoice.Toggle() end)
    voiceBtn:SetScript("OnEnter", function(self)
        local who = WowfCZVoice.Describe(WowfCZVoice.lastClip)
        if not who then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Český dabing")
        GameTooltip:AddLine(who, 1, 1, 1)
        local pos = WowfCZVoice.QueuePos(WowfCZVoice.lastClip)
        if pos then GameTooltip:AddLine(("Ve frontě (%d.)"):format(pos), 0.7, 0.7, 0.7) end
        WowfCZVoice.CzechTooltip()
        GameTooltip:Show()
    end)
    voiceBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    voiceBtn:Hide()
    LayoutQuestHeaderButtons(questBtn, voiceBtn)
    QuestFrame:HookScript("OnShow", function() LayoutQuestHeaderButtons(questBtn, voiceBtn) end)
    QuestFrame:HookScript("OnHide", function() voiceBtn:Hide() end)
    if WowfCZVoice then WowfCZVoice.OnChanged = Safe("UpdateVoiceButton", UpdateVoiceButton) end

    if GossipFrame then
        local gossipBtn = (ns.Gamepad and ns.Gamepad.CreateNativeControl or CreateFrame)("Button", "WOWF_ToggleButtonGossip", GossipFrame, "UIPanelButtonTemplate")
        gossipBtn:SetSize(110, 22)
        gossipBtn:SetPoint("TOPRIGHT", GossipFrame, "TOPRIGHT", -30, -2)
        gossipBtn:SetScript("OnClick", ToggleGossipTranslation)
        StyleQuestHeaderButton(gossipBtn)
        gossipBtn:Hide()
        GossipFrame:HookScript("OnShow", function() gossipBtn:Show() end)
        GossipFrame:HookScript("OnHide", function() gossipBtn:Hide() end)

        -- Přehrát / Zastavit nahrávku rozhovoru - hlavně pro vypnuté automatické přehrávání
        local V = WowfCZVoice
        local dialogBtn
        if V and V.ToggleDialog then
            dialogBtn = (ns.Gamepad and ns.Gamepad.CreateNativeControl or CreateFrame)("Button", "WOWF_VoiceButtonGossip", GossipFrame, "UIPanelButtonTemplate")
            dialogBtn:SetSize(80, 22)
            dialogBtn:SetPoint("RIGHT", gossipBtn, "LEFT", -4, 0)
            dialogBtn:SetScript("OnClick", function() V.ToggleDialog() end)
            dialogBtn:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText("Český dabing")
                GameTooltip:AddLine(UnitName("npc") or "Rozhovor NPC", 1, 1, 1)
                V.CzechTooltip()
                GameTooltip:Show()
            end)
            dialogBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            StyleQuestHeaderButton(dialogBtn)
            dialogBtn:Hide()
            V.OnDialogChanged = Safe("tlačítko dabingu rozhovoru", function()
                if not (V.dialogClip and V.Enabled()) then dialogBtn:Hide(); return end
                dialogBtn:SetText(V.DialogPlaying() and "Zastavit" or "Přehrát")
                if dialogBtn.wowfCompact then ns.CompactHeader.Fit(dialogBtn) end
                dialogBtn:Show()
            end)
            GossipFrame:HookScript("OnHide", function() dialogBtn:Hide() end)
        end

        -- Malá tlačítka mimo jméno NPC (ns.CompactHeader.Place / Layout)
        local function LayoutGossipButtons()
            local place = ns.CompactHeader.Place(gossipBtn, "gossip")
            if not place or place == gossipBtn.wowfPlace then return end
            ns.CompactHeader.Layout(GossipFrame, place, gossipBtn, dialogBtn, function() return "Rozhovor NPC" end)
            UpdateGossipButton()
        end
        LayoutGossipButtons()
        GossipFrame:HookScript("OnShow", LayoutGossipButtons)
    end
end

----------------------------------------------------------------------
-- Deník questů
----------------------------------------------------------------------

local function TranslateQuestLog()
    LocalizeQuestUI()
    ns.RefreshQuestListAfterLayout()
    local index = QL.SelectedIndex()
    local parent = QuestMapFrame or QuestLogFrame
    if not index or index == 0 then
        if ns.BilingualQuests then ns.BilingualQuests.Hide(parent) end
        return
    end
    if CaptureEnabled() then CaptureQuestLogEntry(index) end
    if not IsEnabled() then
        if ns.BilingualQuests then ns.BilingualQuests.Hide(parent) end
        return
    end
    local _, isHeader, questID = QL.Info(index)
    if isHeader or not questID or questID == 0 then
        if ns.BilingualQuests then ns.BilingualQuests.Hide(parent) end
        return
    end
    if QuestMapFrame then
        if QuestMapFrame:IsShown() then ApplyLogDetails() end
        return
    end
    if QuestLogFrame and not QuestMapFrame then
        Safe("UpdateLogVoiceButton", UpdateLogVoiceButton)(questID)
        UpdateLogButton(questID)
    end
    local data = GetTranslation(questID)
    if ns.BilingualQuests and not QuestMapFrame then
        ns.BilingualQuests.Show(parent, data, LogEnglishTexts(questID), "detail", questID, logShowOriginal)
    end
    if not data then return end
    local texts = ViewTexts(data, LogEnglishTexts(questID), logShowOriginal)
    if texts.title then
        FQLearn(questID, _G.QuestLogQuestTitle and QuestLogQuestTitle:GetText())
        SetFrameText("QuestLogQuestTitle", FQTag(questID, texts.title, "enableQuestLog"))
    end
    if texts.description then SetFrameText("QuestLogQuestDescription", texts.description) end
    if texts.objective then SetFrameText("QuestLogObjectivesText", texts.objective) end
    if ns.RefreshQuestLogObjectives then ns.RefreshQuestLogObjectives() end
end

local function RefreshBilingualQuests()
    ApplyQuestFrame()
    if QuestMapFrame and QuestMapFrame:IsShown() then ApplyLogDetails()
    elseif QuestLogFrame and QuestLogFrame:IsShown() then TranslateQuestLog() end
end

----------------------------------------------------------------------
-- Příkazy
----------------------------------------------------------------------

local function Count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

-- Diagnostika: co klient umí. Výsledek se vypíše a uloží do WowfCZ_DB.diag.
local function Diagnose()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end
    local version, build, date_, interface = GetBuildInfo()
    add("klient: " .. tostring(version) .. " build " .. tostring(build) .. " interface " .. tostring(interface)
        .. " locale " .. tostring(GetLocale()))
    local function has(path)
        local obj = _G
        for part in path:gmatch("[^%.]+") do
            if type(obj) ~= "table" then return false end
            obj = obj[part]
        end
        return obj ~= nil
    end
    local apis = { "GetQuestID", "GetTitleText", "GetQuestText", "GetObjectiveText", "GetProgressText",
        "GetRewardText", "GetGreetingText", "GetQuestLogTitle", "GetNumQuestLogEntries", "GetQuestLogSelection",
        "SelectQuestLogEntry", "GetQuestLogQuestText", "C_QuestLog.GetInfo", "C_QuestLog.GetNumQuestLogEntries",
        "C_QuestLog.GetSelectedQuest", "C_QuestLog.SetSelectedQuest", "C_GossipInfo.GetText", "C_GossipInfo.GetOptions",
        "C_GossipInfo.SelectOption", "GossipOptionButtonMixin", "C_Map.GetBestMapForUnit",
        "QuestInfo_Display", "QuestLog_UpdateQuestDetails",
        "QuestLogQuests_Update", "QuestMapLogTitleButton_OnEnter", "C_QuestLog.GetTitleForQuestID" }
    local missing, present = {}, {}
    for _, name in ipairs(apis) do
        if has(name) then present[#present + 1] = name else missing[#missing + 1] = name end
    end
    add("API chybí: " .. (#missing > 0 and table.concat(missing, ", ") or "nic"))
    local frames = { "QuestFrame", "QuestFrameDetailPanel", "QuestFrameProgressPanel", "QuestFrameRewardPanel",
        "QuestInfoTitleHeader", "QuestInfoDescriptionText", "QuestInfoObjectivesText", "QuestInfoRewardText",
        "QuestTitleText", "QuestDescription", "QuestProgressText", "QuestLogFrame", "QuestLogQuestTitle",
        "QuestMapFrame", "QuestScrollFrame", "QuestLogPopupDetailFrame", "WorldMapFrame", "QuestInfoFrame",
        "QuestLogQuestDescription", "GossipFrame", "GreetingText" }
    local fmissing = {}
    for _, name in ipairs(frames) do
        if not _G[name] then fmissing[#fmissing + 1] = name end
    end
    add("rámy chybí: " .. (#fmissing > 0 and table.concat(fmissing, ", ") or "nic"))
    local templates = {}
    for _, name in ipairs({ "QUEST_TEMPLATE_DETAIL", "QUEST_TEMPLATE_REWARD", "QUEST_TEMPLATE_LOG",
        "QUEST_TEMPLATE_MAP_DETAILS", "QUEST_TEMPLATE_MAP_REWARDS", "QUEST_TEMPLATE_MAP1", "QUEST_TEMPLATE_MAP2" }) do
        if _G[name] ~= nil then templates[#templates + 1] = name end
    end
    add("šablony: " .. table.concat(templates, ", "))
    add("vybraný quest v deníku: " .. tostring(SelectedLogQuestID()))
    add("GetQuestID() = " .. tostring(GetQuestID and GetQuestID()) .. ", QuestFrame viditelný: "
        .. tostring(QuestFrame and QuestFrame:IsShown()))
    local n = QL.Num()
    local shown = {}
    for i = 1, n do
        local title, isHeader, questID = QL.Info(i)
        if not isHeader and questID and #shown < 6 then
            shown[#shown + 1] = questID .. (GetTranslation(questID) and "(CZ)" or "") .. " " .. tostring(title)
        end
    end
    add("deník: " .. n .. " řádků; " .. table.concat(shown, " | "))
    add("data: " .. Count(WowfCZ_QuestData) .. " questů, chyb zaznamenáno: "
        .. Count(WowfCZ_DB.errors))
    for _, l in ipairs(lines) do Print(l) end
    WowfCZ_DB.diag = lines
    Print("Diagnostika uložena - dej /reload, aby se zapsala do SavedVariables.")
end

----------------------------------------------------------------------
-- Okno nastavení (Options -> AddOns -> WoWF.cz, nebo /wowf)
-- Hlavní stránka Jazyk (co je česky a co anglicky) a podstránky Rozhraní a kouzla, Dabing,
-- DialogueUI (z DialogueUI.lua, jen když je nainstalované) a Pro web a diagnostika.
----------------------------------------------------------------------

local function HasSpellData()
    return type(WowfCZ_SpellData) == "table" and next(WowfCZ_SpellData) ~= nil
end

local function HasUIData()
    return type(WowfCZ_UIData) == "table" and next(WowfCZ_UIData) ~= nil
end

local function InterfacePageName()
    if HasUIData() and HasSpellData() then return "Rozhraní a kouzla" end
    if HasUIData() then return "Rozhraní a písmo" end
    if HasSpellData() then return "Kouzla a písmo" end
    return "Písmo"
end

local optionsPanel, optionsCategory
local optionControls = {}
local HINT_WIDTH = 560

-- Tracker a cíle v quest logu se po změně nastavení přepíšou hned, bez čekání na překreslení.
local function RefreshQuestTexts()
    if ns.RefreshQuestTracker then ns.RefreshQuestTracker() end
    if ns.RefreshQuestLogObjectives then ns.RefreshQuestLogObjectives() end
end

local function OptionLabel(parent, text, template)
    local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
    fs:SetText(text)
    UseCzechFont(fs, "ui")
    return fs
end

local function RefreshOptions()
    for _, refresh in ipairs(optionControls) do refresh() end
    RefreshQuestTexts()
end

-- Volba, která teď nemá smysl (podvolba vypnutého dabingu…), zešedne a nejde změnit.
local function SetUsable(regions, usable)
    for _, r in ipairs(regions) do
        r:SetAlpha(usable and 1 or 0.4)
        if r.Enable and r.Disable then
            if usable then r:Enable() else r:Disable() end
        end
    end
end

local function HintText(parent, hint, anchor)
    local h = OptionLabel(parent, hint, "GameFontDisableSmall")
    h:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -3)
    h:SetWidth(HINT_WIDTH)
    h:SetJustifyH("LEFT")
    return h, math.max(12, math.ceil(h:GetStringHeight() or 12))
end

local function CzechTooltipLines()
    if ns.UseFrizTooltip then return ns.UseFrizTooltip(GameTooltip) end
    for i = 1, GameTooltip:NumLines() do
        local line = _G["GameTooltipTextLeft" .. i]
        if line then
            UseCzechFont(line, "ui")
            tooltipFonts[#tooltipFonts + 1] = line
        end
    end
end

-- Zaškrtávátko. usableIf = kdy je volba dostupná. Vrací tlačítko a výšku řádku.
local function OptionCheck(parent, y, label, hint, get, set, usableIf)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", 16, y)
    local text = OptionLabel(parent, label)
    text:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    cb:SetHitRectInsets(0, -(text:GetStringWidth() + 8), 0, 0) -- klikat jde i na popisek
    local regions, height = { cb, text }, 26
    if hint then
        local h, hh = HintText(parent, hint, text)
        regions[#regions + 1] = h
        height = height + hh
    end
    cb:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        RefreshOptions()
    end)
    optionControls[#optionControls + 1] = function()
        cb:SetChecked(get() and true or false)
        if usableIf then SetUsable(regions, usableIf() and true or false) end
    end
    return cb, height + 8
end

local function NewRadio(parent)
    local ok, rb = pcall(CreateFrame, "CheckButton", nil, parent, "UIRadioButtonTemplate")
    if not ok or not rb then rb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate") end
    rb:SetSize(16, 16)
    return rb
end

-- Výběr z několika možností (přepínače vedle sebe). choices = { { hodnota, "Popisek" }, ... }
local function OptionChoice(parent, y, label, hint, choices, get, set, usableIf)
    local text = OptionLabel(parent, label)
    text:SetPoint("TOPLEFT", 20, y - 4)
    local regions, radios, x = { text }, {}, 230
    for _, choice in ipairs(choices) do
        local value = choice[1]
        local rb = NewRadio(parent)
        rb:SetPoint("TOPLEFT", x, y - 3)
        local rl = OptionLabel(parent, choice[2])
        rl:SetPoint("LEFT", rb, "RIGHT", 3, 0)
        local w = rl:GetStringWidth()
        rb:SetHitRectInsets(0, -(w + 6), 0, 0)
        rb:SetScript("OnClick", function()
            set(value)
            RefreshOptions()
        end)
        radios[#radios + 1] = { rb, value }
        regions[#regions + 1] = rb
        regions[#regions + 1] = rl
        x = x + 16 + 3 + w + 24
    end
    local height = 22
    if hint then
        local h, hh = HintText(parent, hint, text)
        regions[#regions + 1] = h
        height = height + hh
    end
    optionControls[#optionControls + 1] = function()
        local current = get()
        for _, r in ipairs(radios) do r[1]:SetChecked(r[2] == current) end
        if usableIf then SetUsable(regions, usableIf() and true or false) end
    end
    return height + 10
end

-- Posuvník 0-100 % (hodnota 0-1, krok 5 %, i kolečkem myši).
local SLIDER_BACKDROP = {
    bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
    edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
    tile = true, tileSize = 8, edgeSize = 8,
    insets = { left = 3, right = 3, top = 6, bottom = 6 },
}
local function OptionSlider(parent, y, label, hint, get, set, usableIf, step)
    step = step or 0.05
    local text = OptionLabel(parent, label)
    text:SetPoint("TOPLEFT", 20, y - 4)
    local slider = CreateFrame("Slider", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(180, 17)
    slider:SetPoint("TOPLEFT", 230, y - 2)
    slider:SetBackdrop(SLIDER_BACKDROP)
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    slider:SetMinMaxValues(0, 1)
    slider:SetValueStep(step)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    local value = OptionLabel(parent, "")
    value:SetPoint("LEFT", slider, "RIGHT", 8, 0)
    slider:SetScript("OnValueChanged", function(self, v, userInput)
        v = math.floor(v / step + 0.5) * step
        value:SetText(("%d %%"):format(math.floor(v * 100 + 0.5)))
        if not self.syncing and (userInput ~= false or self.userAdjusting) then set(v) end
    end)
    slider:EnableMouseWheel(true)
    slider:SetScript("OnMouseWheel", function(self, delta)
        if self:IsEnabled() then
            self.userAdjusting = true
            self:SetValue(math.max(0, math.min(1, self:GetValue() + delta * step)))
            self.userAdjusting = nil
        end
    end)
    local regions, height = { text, slider, value }, 22
    if hint then
        local h, hh = HintText(parent, hint, text)
        regions[#regions + 1] = h
        height = height + hh
    end
    optionControls[#optionControls + 1] = function()
        slider.syncing = true
        slider:SetValue(get())
        slider.syncing = false
        if usableIf then SetUsable(regions, usableIf() and true or false) end
    end
    return height + 10
end

-- Řada tlačítek. list = { { "Text", onClick, "nápověda" }, ... }
local function OptionButtons(parent, y, list)
    local x = 16
    for _, def in ipairs(list) do
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetText(def[1])
        local fs = b:GetFontString()
        UseCzechFont(fs, "ui")
        local w = math.max(80, math.ceil(fs:GetStringWidth() or 60) + 28)
        b:SetSize(w, 22)
        b:SetPoint("TOPLEFT", x, y)
        b:SetScript("OnClick", Safe("nastavení: " .. def[1], function()
            def[2]()
            RefreshOptions()
        end))
        if def[3] then
            b:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(def[1])
                GameTooltip:AddLine(def[3], 1, 1, 1, true)
                CzechTooltipLines()
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        x = x + w + 8
    end
    return 32
end

-- Stránka nastavení: obsah se posouvá kolečkem myši, kdyby se do okna nevešel.
local function NewPage(panel, title, subtitle)
    local scroll = CreateFrame("ScrollFrame", nil, panel)
    scroll:SetPoint("TOPLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", -4, 4)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(640, 600)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange() or 0
        self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 40)))
    end)

    local page = { frame = content, y = -12 }
    local t = OptionLabel(content, title, "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", 16, page.y)
    page.y = page.y - 26
    if subtitle then
        local s = OptionLabel(content, subtitle, "GameFontHighlightSmall")
        s:SetPoint("TOPLEFT", 16, page.y)
        s:SetWidth(HINT_WIDTH + 30)
        s:SetJustifyH("LEFT")
        page.y = page.y - math.max(12, math.ceil(s:GetStringHeight() or 12)) - 8
    end

    function page:Header(text)
        self.y = self.y - 8
        local h = OptionLabel(self.frame, text, "GameFontNormal")
        h:SetPoint("TOPLEFT", 16, self.y)
        local line = self.frame:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(1, 0.82, 0, 0.25)
        line:SetSize(HINT_WIDTH + 30, 1)
        line:SetPoint("TOPLEFT", 16, self.y - 16)
        self.y = self.y - 24
    end
    function page:Check(...)
        local _, h = OptionCheck(self.frame, self.y, ...)
        self.y = self.y - h
    end
    function page:Choice(...)
        self.y = self.y - OptionChoice(self.frame, self.y, ...)
    end
    function page:Slider(...)
        self.y = self.y - OptionSlider(self.frame, self.y, ...)
    end
    function page:Buttons(list)
        self.y = self.y - OptionButtons(self.frame, self.y, list)
    end
    function page:Note(text)
        local fs = OptionLabel(self.frame, text or "", "GameFontDisableSmall")
        fs:SetPoint("TOPLEFT", 16, self.y)
        fs:SetWidth(HINT_WIDTH + 30)
        fs:SetJustifyH("LEFT")
        self.y = self.y - math.max(24, math.ceil(fs:GetStringHeight() or 12) + 8)
        return fs
    end
    function page:Done()
        content:SetHeight(-self.y + 16)
    end
    return page
end

ns.OptionLabel, ns.OptionCheck = OptionLabel, OptionCheck

----------------------------------------------------------------------
-- Stránka Jazyk
----------------------------------------------------------------------

local LANG = { { "cz", "Česky" }, { "en", "Anglicky" } }

local function LangGet(key) return function() return WowfCZ_DB[key] == "en" and "en" or "cz" end end
local function LangSet(key) return function(v) WowfCZ_DB[key] = v end end
local function MasterOn() return IsEnabled() end

local PRESETS = {
    { "Vše česky", { titleLang = "cz", questText = "cz", questObjectives = "cz", questUI = "cz", npcText = "cz",
                    npcOptions = "cz", npcSay = "cz", bookText = "cz" },
      "Názvy, texty a okna questů i rozhovory NPC česky." },
    { "Anglické názvy questů", { titleLang = "en", questText = "cz", questObjectives = "cz", questUI = "cz",
                                 npcText = "cz", npcOptions = "cz", npcSay = "cz", bookText = "cz" },
      "Vše česky, jen názvy questů anglicky (průvodci, Wowhead, skupinový chat)." },
    { "Jen texty česky", { titleLang = "en", questText = "cz", questObjectives = "en", questUI = "en", npcText = "cz",
                           npcOptions = "en", npcSay = "cz", bookText = "cz" },
      "Texty questů a NPC česky. Názvy a cíle questů, tlačítka okna a volby rozhovoru anglicky." },
}

local function ApplyPreset(values)
    WowfCZ_DB.enabled = true
    for k, v in pairs(values) do WowfCZ_DB[k] = v end
    if ns.UI then ns.UI.ApplyMessageHooks() end
end

local function BuildLanguagePage(panel)
    local page = NewPage(panel, "WoWF.cz – jazyk",
        "Vyber, co má být česky a co anglicky. Změny se projeví při dalším otevření okna questu, deníku nebo rozhovoru.")

    page:Check("Zapnout češtinu",
        "Hlavní vypínač. Vypnuto = vše zůstane anglicky; dabing a zachytávání textů pro web fungují dál.",
        IsEnabled,
        function(v)
            WowfCZ_DB.enabled = v
            if ns.UI then ns.UI.ApplyMessageHooks() end
            RefreshBilingualQuests()
        end)

    page:Header("Questy – okno u NPC, deník, seznam questů a jeho tooltipy")
    page:Choice("Název questu",
        "Anglicky se hodí pro Wowhead, průvodce a skupinový chat.",
        LANG, TitleMode, LangSet("titleLang"), MasterOn)
    page:Choice("Text questu", "Popis, odstavec cílů, průběh a odevzdání questu.",
        LANG, LangGet("questText"), LangSet("questText"), MasterOn)
    page:Check("Zobrazovat úkoly dvojjazyčně",
        "Anglický originál v herním okně a český překlad na samostatně posuvném pergamenu vedle něj. "
            .. "Platí pro deník i běžné okno úkolu u NPC. Tlačítko CZ/EN oba jazyky prohodí. Výchozí: vypnuto.",
        function() return WowfCZ_DB.questBilingual == true end,
        function(v)
            WowfCZ_DB.questBilingual = v
            showOriginal, logShowOriginal = false, false
            RefreshBilingualQuests()
        end, MasterOn)
    page:Check("Překládat přehled úkolů vpravo",
        "Názvy a cíle questů v přehledu vpravo (i v Questie). Kdyby se přehled přestal aktualizovat nebo hra "
            .. "hlásila zablokovanou akci, zkus ho vypnout a dej nám vědět (/wowf errors).",
        function() return WowfCZ_DB.trackerTranslate ~= false end,
        function(v)
            WowfCZ_DB.trackerTranslate = v
            if ns.RefreshQuestTracker then ns.RefreshQuestTracker() end
        end, MasterOn)
    page:Choice("Cíle v přehledu úkolů",
        "Krátké cíle v přehledu vpravo a v seznamu deníku, např. „0/12 Murloc slain“. Anglicky sedí s průvodci.",
        LANG, function() return ObjectivesCz() and "cz" or "en" end, LangSet("questObjectives"), MasterOn)
    page:Choice("Popisky okna questu",
        "Nadpisy a tlačítka okna questu a deníku: Popis, Cíle questu, Odměny, Přijmout, Zahodit…",
        LANG, LangGet("questUI"), LangSet("questUI"), MasterOn)

    page:Header("Rozhovory s NPC")
    page:Choice("Texty NPC", "Pozdravy a rozhovory (okno rozhovoru i uvítání u NPC s více questy).",
        LANG, LangGet("npcText"), LangSet("npcText"), MasterOn)
    page:Choice("Volby rozhovoru", "Tlačítka voleb, např. „Train me.“ nebo „Let me browse your goods.“",
        LANG, LangGet("npcOptions"), LangSet("npcOptions"), MasterOn)
    page:Choice("Hlášky NPC ve světě",
        "Co NPC samo řekne, zakřičí nebo zašeptá při questu, eskortě či v boji – v chatu i v bublině nad hlavou.",
        LANG, LangGet("npcSay"), LangSet("npcSay"), MasterOn)
    page:Check("Náhradní titulky v instancích",
        "Krátce ukáže českou hlášku nahoře na obrazovce, když ji addon nemůže přeložit přímo v herní bublině.",
        function() return WowfCZ_DB.npcInstanceCaptions ~= false end,
        function(value) WowfCZ_DB.npcInstanceCaptions = value end,
        function() return MasterOn() and WowfCZ_DB.npcSay ~= "en" end)
    page:Choice("Oslovovat mě",
        "Jakým rodem na tebe mluví texty questů, NPC, knihy, Kronika i dabing (např. „Dobře jsi posloužil/posloužila“). "
            .. "Podle postavy = podle pohlaví tvé postavy. Vlastní hlas postavy se nemění.",
        { { "auto", "Podle postavy" }, { "m", "Mužský rod" }, { "f", "Ženský rod" } },
        function()
            local v = WowfCZ_DB.addressSex
            return (v == "m" or v == "f") and v or "auto"
        end,
        function(v)
            WowfCZ_DB.addressSex = (v == "m" or v == "f") and v or nil
            RefreshBilingualQuests()
        end)

    page:Header("Knihy, dopisy a nápisy")
    page:Choice("Text knih", "Okno pro čtení: knihy, dopisy, deníky, tabule a nápisy ve světě.",
        LANG, LangGet("bookText"), LangSet("bookText"), MasterOn)

    page:Header("Rychlé předvolby")
    local buttons = {}
    for _, preset in ipairs(PRESETS) do
        buttons[#buttons + 1] = { preset[1], function() ApplyPreset(preset[2]) end, preset[3] }
    end
    page:Buttons(buttons)

    page:Note("Tlačítko CZ/EN v okně questu, deníku, rozhovoru a knihy přepíná jen dočasně: na anglický originál, "
        .. "nebo na plný překlad, když tu máš vše anglicky. Nastavení písma najdeš na stránce "
        .. InterfacePageName() .. ".")
    local stats = page:Note("")
    page:Done()

    panel:HookScript("OnShow", function()
        local c = WowfCZ_DB.capture
        stats:SetText("Načteno překladů: " .. Count(WowfCZ_QuestData) .. " questů, "
            .. Count(WowfCZ_GreetingData) .. " NPC, " .. Count(WowfCZ_UIData) .. " textů rozhraní, "
            .. Count(WowfCZ_SpellData) .. " kouzel, " .. Count(WowfCZ_BookData) .. " knih. Zachyceno originálů: "
            .. Count(c and c.quests) .. " questů, " .. Count(c and c.npcs) .. " NPC, " .. Count(c and c.books) .. " knih.")
    end)
end

----------------------------------------------------------------------
-- Stránka Rozhraní a kouzla
----------------------------------------------------------------------

local function BuildInterfacePage(panel)
    local page = NewPage(panel, "WoWF.cz – " .. InterfacePageName())

    if HasUIData() then
        page:Header("Hlášky a popisky hry")
        page:Check("Chybové a systémové hlášky česky",
            "Červené hlášky uprostřed obrazovky („Inventář je plný.“) a systémové zprávy v chatu (kořist, zkušenosti, peníze…).",
            function() return WowfCZ_DB.uiMessages == true end,
            function(v)
                WowfCZ_DB.uiMessages = v
                if ns.UI then ns.UI.ApplyMessageHooks() end
            end, MasterOn)
        page:Check("Popisky rozhraní česky (experimentální)",
            "Tlačítka, nadpisy a tooltipy oken hry. Okna, která už byla otevřená, se přeloží (nebo vrátí) až po /reload.",
            function() return WowfCZ_DB.uiLabels == true end,
            function(v)
                WowfCZ_DB.uiLabels = v
                if v and ns.UI then ns.UI.HookLabels() end
            end, MasterOn)
    end

    if HasSpellData() then
        page:Header("Kouzla, schopnosti a talenty (tooltip)")
        local function SpellNames() return WowfCZ_DB.spellNames == true end
        local function SpellDesc() return WowfCZ_DB.spellDesc == true end
        page:Check("Názvy česky", nil, SpellNames, function(v) WowfCZ_DB.spellNames = v end, MasterOn)
        page:Check("Popisy česky", "Popis, který neodpovídá překladové šabloně (změna hotfixem), zůstane anglicky.",
            SpellDesc, function(v) WowfCZ_DB.spellDesc = v end, MasterOn)
        page:Check("Za českým názvem anglický v závorce", "Např. „Ohnivá koule (Fireball)“.",
            function() return WowfCZ_DB.spellOriginalName ~= false end,
            function(v) WowfCZ_DB.spellOriginalName = v end,
            function() return MasterOn() and SpellNames() end)
        page:Check("Alt dočasně přepne jazyk tooltipu (CZ / EN)",
            "Anglické názvy a popisy zobrazí česky, české anglicky. Po puštění Alt obnoví nastavený jazyk.",
            function() return WowfCZ_DB.spellAltOriginal ~= false end,
            function(v) WowfCZ_DB.spellAltOriginal = v end,
            MasterOn)
    end

    page:Header("Písmo (česká diakritika)")
    page:Choice("Okno questu", "Mění se hned.",
        { { "frizquadratactt", "Friz Quadrata CZ" }, { "nim", "Nimrod" }, { "arialn", "Arial Narrow" } },
        function() return FONTS[WowfCZ_DB.font or ""] and WowfCZ_DB.font or "frizquadratactt" end,
        function(v)
            WowfCZ_DB.font = v
            ApplyGlobalFonts()
        end)
    page:Choice("Deník, tooltipy, tlačítka", "Texty, které už jsou na obrazovce, se změní po /reload.",
        { { "frizquadratactt", "Friz Quadrata CZ" }, { "arialn", "Arial Narrow" }, { "nim", "Nimrod" } },
        function() return FONTS[WowfCZ_DB.uiFont or ""] and WowfCZ_DB.uiFont or "frizquadratactt" end,
        function(v) WowfCZ_DB.uiFont = v end)
    page:Done()
end

----------------------------------------------------------------------
-- Stránka Dabing
----------------------------------------------------------------------

local function BuildVoicePage(panel)
    local V = WowfCZVoice
    local page = NewPage(panel, "WoWF.cz – dabing")
    local function VoiceOn() return WowfCZ_DB.voiceEnabled ~= false end
    local function Flag(key) return function() return WowfCZ_DB[key] ~= false end end
    local function SetFlag(key) return function(v) WowfCZ_DB[key] = v end end

    page:Check("Český dabing questů",
        "Přehrává namluvené questy z balíčků WowfCZ_Dabing_…. Nově stažené nahrávky načte hra až po restartu.",
        VoiceOn,
        function(v)
            WowfCZ_DB.voiceEnabled = v
            if not v then V.Stop() end
            V.ApplyGreetingMute()
            V.ApplyErrorMute()
        end)
    page:Check("Přehrát automaticky", "Při otevření questu u NPC se nahrávka pustí sama (jinak tlačítkem Přehrát).",
        Flag("voiceAutoPlay"), SetFlag("voiceAutoPlay"), VoiceOn)
    page:Check("Zastavit při zavření okna questu", "Jen když quest nepřijmeš ani neodevzdáš. Vypnuto = NPC vždy domluví.",
        Flag("voiceStopOnClose"), SetFlag("voiceStopOnClose"), VoiceOn)
    page:Check("Zastavit i po přijetí nebo odevzdání",
        "Zavřením okna ztichne i quest, který jsi právě přijal nebo odevzdal (text si přečteš sám). "
            .. "Ostatní nahrávky ve frontě hrají dál. Výchozí: vypnuto.",
        function() return WowfCZ_DB.voiceStopAccepted == true end,
        function(v) WowfCZ_DB.voiceStopAccepted = v end,
        function() return VoiceOn() and WowfCZ_DB.voiceStopOnClose ~= false end)
    page:Check("Pozastavit dabing v boji",
        "Když začne boj, právě hrající nahrávka se pozastaví a po boji pokračuje. Výchozí: vypnuto.",
        function() return WowfCZ_DB.voiceCombatPause == true end,
        function(v) WowfCZ_DB.voiceCombatPause = v end, VoiceOn)
    page:Check("Okno přehrávače", "Při přehrávání ukáže, kdo mluví, s frontou a titulky.",
        Flag("voicePlayer"), SetFlag("voicePlayer"), VoiceOn)
    page:Check("Tlačítko dabingu u questů",
        "Reproduktor za názvem questu ve sledovači vpravo (i v Questie) a v deníku. Kliknutím dabing pustíš hned "
            .. "nebo zastavíš, pravým tlačítkem quest zařadíš do fronty. Zlatý = mluví, modrý = čeká ve frontě.",
        Flag("voiceQuestButtons"),
        function(v)
            WowfCZ_DB.voiceQuestButtons = v
            if ns.RefreshTrackerVoice then ns.RefreshTrackerVoice() end
            if ns.RefreshQuestLogVoice then ns.RefreshQuestLogVoice() end
        end, VoiceOn)
    page:Choice("Vzhled přehrávače", "Klasický zachová dnešní okno. Dialogový má kompaktní pergamenový pás s velkým portrétem; "
            .. "Titulky mají jemný tmavý podkres, kulatý portrét a centrovaný text. Ovládání se ukáže při najetí myší. Volba nemění dabing ani frontu.",
        { { "classic", "Klasický" }, { "dialogue", "Dialogový" }, { "subtitles", "Titulky" } },
        V.PlayerStyle, V.SetPlayerStyle, VoiceOn)
    page:Buttons({ { "Náhled vzhledu", function() V.PreviewPlayerStyle(V.PlayerStyle()) end,
        "Ukáže zvolený vzhled bez spuštění nahrávky." } })
    page:Choice("Velikost přehrávače", "Dialogový a titulkový přehrávač můžeš také plynule zvětšovat tažením za pravý dolní roh. Zámek okna zamkne i velikost.",
        { { .8, "80 %" }, { 1, "100 %" }, { 1.2, "120 %" } },
        function() return V.DialoguePlayer.GetScale() end,
        function(value) V.DialoguePlayer.SetScale(value) end,
        function() return VoiceOn() and V.PlayerStyle() ~= "classic" end)
    page:Check("Zvýrazňovat právě čtená slova", "Ve všech vzhledech přehrávače sleduje skutečné časování slov, "
        .. "pokud je součástí nahrávky. Bez časování se zobrazí běžný text.",
        function() return WowfCZ_DB.voiceWordHighlight ~= false end,
        function(value) WowfCZ_DB.voiceWordHighlight=value; if V.ReloadPlayerCaptions then V.ReloadPlayerCaptions() elseif V.DialoguePlayer then V.DialoguePlayer.ReloadCaptions() end end, VoiceOn)

    page:Choice("Text rozhovoru NPC",
        "Namluvený úvodní text NPC (rozhovor, nabídka questů). „Jen poprvé“ ho u každého textu pustí jednou "
            .. "a pak už NPC jen pozdraví – hodí se u NPC s více questy. Ručně ho pustíš tlačítkem Přehrát.",
        { { "always", "Pokaždé" }, { "once", "Jen poprvé" }, { "off", "Nikdy" } },
        V.GossipMode, function(v) WowfCZ_DB.voiceGossip = v end, VoiceOn)
    page:Buttons({ { "Zapomenout vyslechnuté rozhovory", function()
        Print(("Zapomenuto vyslechnutých rozhovorů: %d. Při další návštěvě NPC zazní znovu."):format(V.ForgetHeardDialogs()))
    end, "Pro volbu Jen poprvé: všechny texty rozhovorů se znovu jednou přehrají." } })

    page:Choice("Hlášky NPC ve světě",
        "NPC česky namluví, co samo řekne nebo zakřičí při questu, eskortě či v boji. Běžné hlášky "
            .. "dabing questu nepřeruší. „Jen poprvé“ pustí každou hlášku jednou – třeba pokřik ve městě, "
            .. "když ostatní odevzdávají quest. Hlášky k tvému questu, eskortě nebo mířené na tebe zazní vždy.",
        { { "always", "Pokaždé" }, { "once", "Jen poprvé" }, { "off", "Nikdy" } },
        V.SaysMode, V.SetSaysMode, VoiceOn)
    page:Buttons({ { "Zapomenout vyslechnuté hlášky", function()
        Print(("Zapomenuto vyslechnutých hlášek NPC: %d. Každá zase jednou zazní."):format(V.ForgetHeardSays()))
    end, "Pro volbu Jen poprvé: všechny hlášky NPC ve světě se znovu jednou přehrají." } })
    page:Check("Hlášky k příběhu přeruší čtení",
        "Eskorta, rozhovor NPC u questu nebo hláška mířená na tebe platí jen v tu chvíli: čtení questu "
            .. "či kroniky se na ni zastaví a až NPC domluví, pokračuje od rozečtené věty.",
        Flag("voiceSayInterrupt"), SetFlag("voiceSayInterrupt"),
        function() return VoiceOn() and V.SaysEnabled() end)

    page:Check("Předčítat knihy",
        "Kniha, dopis nebo nápis, který má nahrávku, se při otevření přečte (podle volby Přehrát automaticky, "
            .. "jinak tlačítkem Přečíst v okně knihy).",
        Flag("voiceBooks"), SetFlag("voiceBooks"), VoiceOn)

    page:Header("Pozdravy NPC")
    page:Check("České pozdravy NPC",
        "NPC při kliknutí pozdraví česky hlasem, kterým čte questy (balíček dabingu Pozdravy).",
        Flag("voiceGreetings"), SetFlag("voiceGreetings"), VoiceOn)
    page:Check("Česká rozloučení při odchodu", nil,
        Flag("voiceFarewell"), SetFlag("voiceFarewell"),
        function() return VoiceOn() and WowfCZ_DB.voiceGreetings ~= false end)
    page:Choice("Pozdrav obchodníka",
        "Pozdrav a rozloučení u obchodníků. „Jen poprvé“ = každý obchodník promluví jen při první návštěvě, "
            .. "dokud se neodhlásíš.",
        { { "always", "Pokaždé" }, { "once", "Jen poprvé" }, { "off", "Nikdy" } },
        V.VendorGreetMode, function(v) WowfCZ_DB.voiceVendorGreet = v end,
        function() return VoiceOn() and WowfCZ_DB.voiceGreetings ~= false end)
    page:Check("Ztlumit anglické pozdravy NPC, která mluví česky",
        "„Greetings“, „Farewell“… NPC bez českého hlasu mluví dál anglicky.",
        Flag("voiceMuteGreetings"),
        function(v)
            WowfCZ_DB.voiceMuteGreetings = v
            V.ApplyGreetingMute()
        end, VoiceOn)

    page:Header("Hlášky postavy")
    page:Check("České hlášky postavy",
        "Postava řekne česky „Nemám dost many“, „Víc už neunesu“… místo anglické hlášky (balíček dabingu).",
        Flag("voiceErrors"),
        function(v)
            WowfCZ_DB.voiceErrors = v
            V.ApplyErrorMute()
        end, VoiceOn)

    page:Header("Přehrávání")
    page:Note("Hlasitosti jednotlivých druhů dabingu najdeš na samostatné stránce Zvuk.")
    page:Check("Hrát dál při alt+tabu", "Během nahrávky dočasně zapne zvuk hry na pozadí, potom ho zase vrátí.",
        Flag("voiceBackground"),
        function(v)
            WowfCZ_DB.voiceBackground = v
            V.ApplyBackground()
        end, VoiceOn)

    page:Buttons({
        { "Okno přehrávače", function() V.TogglePlayer() end, "Ukáže nebo skryje okno přehrávače (/wowf player)." },
        { "Vrátit okno na místo", function() V.ResetPlayerPosition() end },
        { "Zastavit dabing", function() V.Stop() end, "Zastaví nahrávku i celou frontu (/wowf stop)." },
    })
    local status = page:Note("")
    page:Done()

    panel:HookScript("OnShow", function()
        status:SetText("Nahrávky: " .. (V.Installed() and V.Summary() or "žádný balíček dabingu není nainstalovaný") .. ".")
    end)
end

local function BuildSoundPage(panel)
    local V = WowfCZVoice
    local page = NewPage(panel, "WoWF.cz – zvuk",
        "Všechny hlasitosti na jednom místě. 100 % zachová základní hlasitost, 0 % obsah ztiší.")
    local function VoiceOn() return WowfCZ_DB.voiceEnabled ~= false end
    page:Header("Základní hlasitost")
    page:Slider("NPC a vypravěč", "Základ pro všechny poměry níže kromě hlášek postavy. Stejný posuvník jako v přehrávači; výchozí kanál: Dialogy.",
        function() return V.ChannelVolume(V.VolumeCVar()) end,
        function(v) V.SetChannelVolume(V.VolumeCVar(), v) end, VoiceOn)
    page:Header("Hlasitost podle obsahu")
    for _, def in ipairs({
        { "quests", "Questy a rozhovory" },
        { "greetings", "Pozdravy a rozloučení NPC" },
        { "world", "NPC ve světě" },
        { "books", "Knihy a dopisy" },
        { "chronicle", "Kronika" },
        { "zones", "Vstupy do oblastí" },
        { "intro", "Úvodní videa" },
    }) do
        local kind = def[1]
        page:Slider(def[2], nil,
            function() return V.ContentVolume(kind) end,
            function(v) V.SetContentVolume(kind, v) end, VoiceOn)
    end
    page:Note("Poměry se počítají ze základní hlasitosti. Během dabingu ovlivní i ostatní zvuky stejného kanálu; po dohrání se hlasitost vrátí.")
    page:Header("Zklidnění okolí při čtení")
    page:Check("Plynule ztišit hudbu a okolí",
        "Během čtení úkolů, dialogů, knih a kroniky ztiší hudbu, ruchy prostředí a podle nastavení i zvukové efekty. "
            .. "Po čtení je plynule vrátí. Krátké pozdravy a hlášky postavy toto nespouštějí. Výchozí: vypnuto.",
        function() return V.AudioFocus and V.AudioFocus.Enabled() end,
        function(v) if V.AudioFocus then V.AudioFocus.SetEnabled(v) end end, VoiceOn)
    for _, def in ipairs({
        { "Music", "Hudba během čtení" },
        { "Ambience", "Ruchy prostředí během čtení" },
        { "SFX", "Zvukové efekty během čtení", "Souboje, kouzla a ostatní efekty. Poměr z tvé běžné hlasitosti; "
            .. "100 % (výchozí) je zachová. Pokud dabing hraje na kanálu Efekty, neztiší se." },
    }) do
        local channel = def[1]
        page:Slider(def[2], def[3] or "Poměr z tvé běžné hlasitosti hry; 100 % ji zachová.",
            function() return V.AudioFocus and V.AudioFocus.Level(channel) or 1 end,
            function(v) if V.AudioFocus then V.AudioFocus.SetLevel(channel, v) end end,
            function() return VoiceOn() and V.AudioFocus and V.AudioFocus.Enabled() end)
    end
    page:Header("Vzdálenost NPC")
    page:Check("Ztišovat NPC podle vzdálenosti",
        "Pozdravy, rozloučení a řečené hlášky NPC ve světě zní tišeji, když NPC stojí dál (i když od něj odejdeš). "
            .. "Vzdálenost jde zjistit jen u NPC v cíli, pod myší nebo se jmenovkou; questy, rozhovory a vypravěč se neztišují.",
        function() return WowfCZ_DB.voiceDistance ~= false end,
        function(v) WowfCZ_DB.voiceDistance = v end, VoiceOn)
    page:Slider("Hlasitost na dálku", "Poměr pro NPC 40 yardů a dál. Do 5 yardů plná hlasitost, mezi tím plynule klesá. "
            .. "Odhad pro NPC v cíli: /wowf voice dist.",
        function() return V.DistanceFar() end,
        function(v) WowfCZ_DB.voiceDistanceFar = v end,
        function() return VoiceOn() and WowfCZ_DB.voiceDistance ~= false end)
    page:Header("Hlášky postavy")
    page:Slider("Hlasitost postavy", "„Nemám dost many“… Kroky po 20 %. Vlastní tišší nahrávky bez změny kanálu Dialogy; řídí je hlavní hlasitost hry.",
        function() return V.ErrorVolume() / 100 end,
        function(v) WowfCZ_DB.voiceErrorVolume = math.floor(v * 100 + 0.5) end,
        function() return VoiceOn() and V.ErrorsEnabled() end, 0.2)
    local status = page:Note("")
    page:Buttons({ { "Obnovit výchozí poměry", function()
        V.ResetContentVolumes()
    end, "Poměry vrátí na 100 %, NPC ve světě na 60 %, hlasitost na dálku na 10 %. Základní hlasitost hry se nemění." } })
    page:Header("Pokročilé")
    page:Choice("Zvukový kanál", "Doporučeno: Dialogy. Změna ovlivňuje dabing kromě hlášek postavy.",
        { { "Dialog", "Dialogy" }, { "Master", "Hlavní" }, { "SFX", "Efekty" } },
        function() return WowfCZ_DB.voiceChannel or "Dialog" end,
        function(v)
            if WowfCZIntro and WowfCZIntro.IsPlaying() then WowfCZIntro.Stop() end
            V.Stop()
            WowfCZ_DB.voiceChannel = v
            V.ApplySayVolume()
        end, VoiceOn)
    page:Done()
    panel:HookScript("OnShow", function()
        status:SetText(V.ErrorVolumeReady() and "" or "Tišší hlášky postavy vyžadují nový balíček dabingu. Do aktualizace je dostupných 100 % nebo vypnutí.")
    end)
end

----------------------------------------------------------------------
-- Stránka Pro web a diagnostika
----------------------------------------------------------------------

local function PrintErrors(clear)
    local list = WowfCZ_DB.errors or {}
    if #list == 0 then Print("Žádné zaznamenané chyby.") end
    for i = 1, math.min(#list, 5) do
        Print(list[i].when .. " " .. list[i].where .. ": " .. list[i].err:match("^[^\n]*"))
    end
    if clear then WowfCZ_DB.errors = nil end
end

local function BuildWebPage(panel)
    local page = NewPage(panel, "WoWF.cz – pro web a diagnostika")

    page:Check("Zachytávat anglické texty pro web",
        "Ukládá originální texty questů, NPC a přečtené strany knih, dopisů a nápisů do SavedVariables (jen v anglickém klientu). "
            .. "Nahráním na web pomáháš doplnit chybějící překlady.",
        function() return WowfCZ_DB.captureEnabled ~= false end,
        function(v) WowfCZ_DB.captureEnabled = v end)
    if HasSpellData() then
        page:Check("Zapisovat nepřeložené popisy kouzel", "Pro ladění překladu kouzel – vypíše je /wowf spell misses.",
            function() return WowfCZ_DB.spellDebug == true end,
            function(v) WowfCZ_DB.spellDebug = v end)
    end

    page:Buttons({
        { "Diagnostika", Diagnose, "Vypíše do chatu, co klient umí. Hodí se, když překlady nefungují." },
        { "Zaznamenané chyby", function() PrintErrors(false) end, "Posledních pět chyb addonu do chatu." },
        { "Nahlásit chybu", function() if ns.BugReport then ns.BugReport.Open() end end,
            "Špatný hlas, překlad nebo chybějící dabing: vyber, co se stalo naposledy, a hlášení se pošle na web." },
    })
    local stats = page:Note("")
    page:Done()

    panel:HookScript("OnShow", function()
        local c = WowfCZ_DB.capture
        stats:SetText("Zachyceno originálů: " .. Count(c and c.quests) .. " questů, " .. Count(c and c.npcs)
            .. " NPC, " .. Count(c and c.books) .. " knih (zachytávání " .. (CaptureEnabled() and "běží" or "neběží – vypnuto, nebo klient není anglický")
            .. "). Data jsou v WTF\\Account\\<účet>\\SavedVariables\\WowfCZ.lua a zapíšou se při /reload nebo odhlášení.")
    end)
end

----------------------------------------------------------------------
-- Registrace stránek
----------------------------------------------------------------------

-- Seznam kategorií kreslí klient svým fontem, nikoli fontem našeho panelu.
-- Řádky se recyklují při posunu seznamu; měníme pouze názvy našich kategorií.
local categoryNames, categoryLabels = { ["WoWF.cz – Bestiář"] = true }, setmetatable({}, { __mode = "k" })
local categoryRoots = setmetatable({}, { __mode = "k" })
local function RefreshCategoryFonts(root, depth)
    if not root or (depth or 0) > 18 or not root.GetRegions then return end
    if root.IsForbidden and root:IsForbidden() then return end
    for _, region in ipairs({ root:GetRegions() }) do
        if region.GetText and region.SetFont then
            local text = region:GetText()
            if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
                if categoryNames[text] then
                    UseCzechFont(region, "ui")
                    categoryLabels[region] = true
                elseif categoryLabels[region] then
                    RestoreFont(region)
                    categoryLabels[region] = nil
                end
            end
        end
    end
    if root.GetChildren then
        for _, child in ipairs({ root:GetChildren() }) do
            if not child.IsShown or child:IsShown() then RefreshCategoryFonts(child, (depth or 0) + 1) end
        end
    end
end
local function HookCategoryFonts()
    for _, root in pairs({ SettingsPanel = SettingsPanel, InterfaceOptionsFrame = InterfaceOptionsFrame }) do
        if root.HookScript and not categoryRoots[root] then
            categoryRoots[root] = true
            local refresh = Safe("font kategorií nastavení", function() RefreshCategoryFonts(root) end)
            root:HookScript("OnShow", refresh)
            local elapsed = 0
            root:HookScript("OnUpdate", function(_, dt)
                elapsed = elapsed + dt
                if elapsed < 0.25 then return end
                elapsed = 0
                refresh()
            end)
            if root:IsShown() then refresh() end
        end
    end
end

local function CreateOptionsPanel()
    local panel = CreateFrame("Frame")
    panel.name = "WoWF.cz"
    panel:Hide()
    panel:SetScript("OnShow", RefreshOptions)
    BuildLanguagePage(panel)

    -- podstránky: vlastní + z dalších souborů addonu (ns.optionPanels)
    local defs = { { name = InterfacePageName(), build = BuildInterfacePage } }
    if WowfCZVoice then
        defs[#defs + 1] = { name = "Dabing", build = BuildVoicePage }
        defs[#defs + 1] = { name = "Zvuk", build = BuildSoundPage }
    end
    for _, def in ipairs(ns.optionPanels) do defs[#defs + 1] = def end
    defs[#defs + 1] = { name = "Pro web a diagnostika", build = BuildWebPage }

    local subPanels = {}
    for _, def in ipairs(defs) do
        categoryNames[def.name] = true
        Safe("nastavení: " .. def.name, function()
            local sub = CreateFrame("Frame")
            sub.name, sub.parent = def.name, panel.name
            sub:Hide()
            sub:SetScript("OnShow", RefreshOptions)
            def.build(sub)
            subPanels[#subPanels + 1] = sub
        end)()
    end

    if Settings and Settings.RegisterCanvasLayoutCategory then
        optionsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        if Settings.RegisterCanvasLayoutSubcategory then
            for _, sub in ipairs(subPanels) do
                Settings.RegisterCanvasLayoutSubcategory(optionsCategory, sub, sub.name)
            end
        end
        Settings.RegisterAddOnCategory(optionsCategory)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
        for _, sub in ipairs(subPanels) do InterfaceOptions_AddCategory(sub) end
    end
    optionsPanel = panel
    HookCategoryFonts()
    local loaded = CreateFrame("Frame")
    loaded:RegisterEvent("ADDON_LOADED")
    loaded:SetScript("OnEvent", HookCategoryFonts) -- moderní nastavení mohou vzniknout až při otevření
end

local function OpenOptions()
    if InCombatLockdown and InCombatLockdown() then
        Print("Nastavení WoWF.cz otevři po skončení boje.")
        return
    end
    if optionsCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(optionsCategory:GetID())
    elseif optionsPanel and InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(optionsPanel)
        InterfaceOptionsFrame_OpenToCategory(optionsPanel) -- starý klient napoprvé otevře jen seznam
    else
        Print("Okno nastavení není k dispozici - použij /wowf help.")
    end
end
ns.OpenOptions = OpenOptions

local LANG_NAMES = { cz = "česky", en = "anglicky" }
local LANG_COMMANDS = {
    text = { key = "questText", name = "Texty questů" },
    cile = { key = "questObjectives", name = "Cíle v přehledu úkolů", get = ObjectivesCz },
    questui = { key = "questUI", name = "Popisky okna questu" },
    npc = { key = "npcText", name = "Texty NPC" },
    volby = { key = "npcOptions", name = "Volby rozhovoru" },
}

local function HandleSlashCommand(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$") or ""
    local cmd, arg = msg:match("^(%S+)%s*(.*)$")

    if cmd == nil or cmd == "options" or cmd == "nastaveni" then
        OpenOptions()
    elseif cmd == "title" or cmd == "nazvy" then
        if arg == "cz" or arg == "en" then
            WowfCZ_DB.titleLang = arg
            RefreshQuestTexts()
            Print("Názvy questů: " .. LANG_NAMES[arg] .. ".")
        else
            Print("Použití: /wowf title cz|en (aktuálně: " .. LANG_NAMES[TitleMode()] .. ")")
        end
    elseif LANG_COMMANDS[cmd] then
        local def = LANG_COMMANDS[cmd]
        if arg == "cz" or arg == "en" then
            WowfCZ_DB[def.key] = arg
            RefreshQuestTexts()
            Print(def.name .. ": " .. LANG_NAMES[arg] .. ".")
        else
            Print("Použití: /wowf " .. cmd .. " cz|en (" .. def.name:lower() .. ", aktuálně: "
                .. LANG_NAMES[(def.get and not def.get() or WowfCZ_DB[def.key] == "en") and "en" or "cz"] .. ")")
        end
    elseif cmd == "pamet" or cmd == "paměť" or cmd == "mem" then
        -- Diagnostika: 30 s měří, kolik paměti alokují jednotlivé části addonu
        local seconds = tonumber(arg) or 30
        local profile, calls = {}, {}
        local function Usage()
            if UpdateAddOnMemoryUsage then UpdateAddOnMemoryUsage() end
            local get = GetAddOnMemoryUsage or (C_AddOns and C_AddOns.GetAddOnMemoryUsage)
            return get and get(ADDON_NAME) or 0
        end
        local start, startAll = Usage(), collectgarbage("count")
        ns.MemProfile(profile, calls)
        Print("Měřím paměť " .. seconds .. " s - zůstaň stát a nic neotvírej.")
        C_Timer.After(seconds, function()
            ns.MemProfile(nil, nil)
            local grew, grewAll = Usage() - start, collectgarbage("count") - startAll
            local rows, sum = {}, 0
            for where, kb in pairs(profile) do rows[#rows + 1] = where; sum = sum + kb end
            table.sort(rows, function(a, b) return profile[a] > profile[b] end)
            Print(("WowfCZ +%.1f KB (%.2f KB/s), celé Lua %+.1f KB; z toho háčky addonu %.1f KB:")
                :format(grew, grew / seconds, grewAll, sum))
            for i = 1, math.min(10, #rows) do
                local where = rows[i]
                Print(("  %.1f KB  %dx  %s"):format(profile[where], calls[where] or 0, where))
            end
            if #rows == 0 then Print("  (žádný háček nic nealokoval)") end
        end)
    elseif cmd == "status" then
        Print("Načteno " .. Count(WowfCZ_QuestData) .. " questů, "
            .. Count(WowfCZ_GreetingData) .. " NPC. Čeština: " .. (IsEnabled() and "zapnutá" or "vypnutá"))
        Print("Názvy questů " .. LANG_NAMES[TitleMode()] .. ", texty " .. LANG_NAMES[QuestTextCz() and "cz" or "en"]
            .. ", cíle " .. LANG_NAMES[ObjectivesCz() and "cz" or "en"]
            .. ", popisky okna " .. LANG_NAMES[QuestUICz() and "cz" or "en"] .. ", texty NPC "
            .. LANG_NAMES[NpcTextCz() and "cz" or "en"] .. ", volby rozhovoru " .. LANG_NAMES[NpcOptionsCz() and "cz" or "en"] .. ".")
        local c = WowfCZ_DB.capture
        Print("Zachyceno originálů: " .. Count(c and c.quests) .. " questů, " .. Count(c and c.npcs)
            .. " NPC, " .. Count(c and c.books) .. " knih (zachytávání: " .. (CaptureEnabled() and "zapnuto" or "vypnuto") .. ")")
    elseif cmd == "on" then
        WowfCZ_DB.enabled = true
        RefreshQuestTexts()
        if ns.UI then ns.UI.ApplyMessageHooks() end
        Print("Překlady |cff00ff00zapnuty|r.")
    elseif cmd == "off" then
        WowfCZ_DB.enabled = false
        RefreshQuestTexts()
        if ns.UI then ns.UI.ApplyMessageHooks() end
        Print("Překlady |cffff0000vypnuty|r.")
    elseif cmd == "voice" or cmd == "dabing" then
        if arg == "on" or arg == "off" then
            WowfCZ_DB.voiceEnabled = arg == "on"
            if arg == "off" then WowfCZVoice.Stop() end
            WowfCZVoice.ApplyGreetingMute()
            WowfCZVoice.ApplyErrorMute()
        elseif arg == "auto" then
            WowfCZ_DB.voiceAutoPlay = WowfCZ_DB.voiceAutoPlay == false
        elseif arg == "greet" or arg == "pozdravy" then
            WowfCZ_DB.voiceGreetings = WowfCZ_DB.voiceGreetings == false
        elseif arg == "bye" or arg == "rozlouceni" then
            WowfCZ_DB.voiceFarewell = WowfCZ_DB.voiceFarewell == false
        elseif arg == "gossip" or arg == "rozhovor" then  -- Pokaždé -> Jen poprvé -> Nikdy -> Pokaždé
            WowfCZ_DB.voiceGossip = ({ always = "once", once = "off", off = "always" })[WowfCZVoice.GossipMode()]
        elseif arg == "vendor" or arg == "obchodnik" then
            WowfCZ_DB.voiceVendorGreet = ({ always = "once", once = "off", off = "always" })[WowfCZVoice.VendorGreetMode()]
        elseif arg == "says" or arg == "svet" then  -- hlášky NPC ve světě: Pokaždé -> Jen poprvé -> Nikdy
            WowfCZVoice.SetSaysMode(({ always = "once", once = "off", off = "always" })[WowfCZVoice.SaysMode()])
        elseif arg == "bg" or arg == "pozadi" then
            WowfCZ_DB.voiceBackground = WowfCZ_DB.voiceBackground == false
            WowfCZVoice.ApplyBackground()
        elseif arg == "npc" then
            for _, line in ipairs(WowfCZVoice.GreetDebug()) do Print("Pozdrav: " .. line) end
            return
        elseif arg == "dist" or arg == "vzdalenost" then
            local yards = UnitExists("target") and WowfCZVoice.UnitDistance("target")
            Print("Vzdálenost cíle: " .. (yards and (yards >= 40 and "40+ yd" or "do " .. yards .. " yd")
                .. (", hlasitost %d %%"):format(math.floor(WowfCZVoice.DistanceFactor(yards) * 100 + 0.5))
                or "nejde zjistit (žádný cíl nebo boj)"))
            return
        elseif arg == "hlasky" or arg == "errors" then
            WowfCZ_DB.voiceErrors = WowfCZ_DB.voiceErrors == false
            WowfCZVoice.ApplyErrorMute()
        elseif arg == "hlaska" then  -- zkouška: hláška k nedostatku many (druh 15)
            if not WowfCZVoice.PlayError(15, true) then Print("Hláška postavy: " .. WowfCZVoice.ErrorStatus()) end
            return
        elseif arg == "master" or arg == "dialog" or arg == "sfx" then
            WowfCZ_DB.voiceChannel = ({ master = "Master", dialog = "Dialog", sfx = "SFX" })[arg]
        end
        Print("Dabing: " .. (WowfCZVoice.Enabled() and "zapnutý" or "vypnutý")
            .. ", automaticky: " .. (WowfCZVoice.AutoPlay() and "ano" or "ne")
            .. ", pozdravy NPC: " .. (WowfCZVoice.GreetEnabled() and "ano" or "ne")
            .. (WowfCZVoice.FarewellEnabled() and " (i rozloučení)" or " (bez rozloučení)")
            .. ", text rozhovoru: " .. ({ always = "pokaždé", once = "jen poprvé", off = "nikdy" })[WowfCZVoice.GossipMode()]
            .. ", obchodníci: " .. ({ always = "pokaždé", once = "jen poprvé", off = "mlčí" })[WowfCZVoice.VendorGreetMode()]
            .. ", hlášky NPC ve světě: " .. ({ always = "pokaždé", once = "jen poprvé", off = "nikdy" })[WowfCZVoice.SaysMode()]
            .. ", hlášky postavy: " .. (WowfCZVoice.ErrorsEnabled() and WowfCZVoice.ErrorStatus() or "vypnuté")
            .. ", kanál: " .. (WowfCZ_DB.voiceChannel or "Dialog")
            .. ", při alt+tabu: " .. (WowfCZVoice.Background() and "hraje dál" or "utne se")
            .. ", nahrávek: " .. (WowfCZVoice.Installed() and WowfCZVoice.Summary() or "žádný balíček dabingu"))
    elseif cmd == "stop" then
        WowfCZVoice.Stop()
    elseif cmd == "next" or cmd == "dalsi" then
        WowfCZVoice.Next()
    elseif cmd == "player" or cmd == "prehravac" then
        if arg == "reset" then
            WowfCZVoice.ResetPlayerPosition()
            Print("Okno přehrávače vráceno na výchozí místo.")
        else
            WowfCZVoice.TogglePlayer()
        end
    elseif cmd == "replay" or cmd == "znovu" then
        if not WowfCZVoice.Replay() then Print("Zatím není co přehrát znovu.") end
    elseif cmd == "play" then
        local id, which = arg:match("^(%d+)%s*(%a*)")
        local part = ({ prijeti = "accept", accept = "accept", prubeh = "progress", progress = "progress",
                        odevzdani = "complete", complete = "complete" })[which or ""]
        if not id then
            Print("Použití: /wowf play <číslo questu> [prijeti|prubeh|odevzdani]")
        elseif not WowfCZVoice.PlayQuest(tonumber(id), part) then
            Print("Quest " .. id .. " nemá " .. (part and "tuto část " or "") .. "namluvenou.")
        end
    elseif cmd == "useky" then
        for _, line in ipairs(WowfCZVoice.SegmentReport()) do Print(line) end
    elseif cmd == "diag" then
        Diagnose()
    elseif cmd == "errors" then
        PrintErrors(arg == "clear")
    elseif cmd == "debug" then
        debugMode = not debugMode
        Print("Debug: " .. (debugMode and "ON" or "OFF"))
    elseif cmd == "font" then
        if FONTS[arg] then
            WowfCZ_DB.font = arg
            ApplyGlobalFonts()
            Print("Font nastaven na '" .. arg .. "'. Pro úplný návrat použij /reload.")
        else
            Print("Použití: /wowf font frizquadratactt|nim|arialn|frizqt (aktuálně: " .. (WowfCZ_DB.font or "frizquadratactt") .. ")")
        end
    elseif cmd == "uifont" then
        if arg == "frizquadratactt" or arg == "arialn" or arg == "nim" then
            WowfCZ_DB.uiFont = arg
            Print("Font seznamu deníku a tooltipů: '" .. arg .. "'. Už zobrazené texty se změní po /reload.")
        else
            Print("Použití: /wowf uifont frizquadratactt|arialn|nim (aktuálně: " .. (WowfCZ_DB.uiFont or "frizquadratactt") .. ")")
        end
    elseif cmd == "capture" then
        if arg == "on" then
            WowfCZ_DB.captureEnabled = true
        elseif arg == "off" then
            WowfCZ_DB.captureEnabled = false
        elseif arg == "clear" then
            WowfCZ_DB.capture = nil
            Print("Zachycená data smazána.")
            return
        end
        Print("Zachytávání originálů: " .. (CaptureEnabled() and "zapnuto" or "vypnuto")
            .. ". Data jsou v WTF\\Account\\<účet>\\SavedVariables\\WowfCZ.lua (zapíšou se při /reload nebo odhlášení).")
    elseif ns.slash[cmd] then
        ns.slash[cmd](arg)
    else
        Print("Příkazy (/wowf bez parametru otevře nastavení):")
        print("  /wowf on|off - zapnout/vypnout překlady")
        print("  /wowf title cz|en - názvy questů česky / anglicky")
        print("  /wowf text cz|en - texty questů (popis, cíle, průběh, odevzdání)")
        print("  /wowf cile cz|en - krátké cíle v přehledu úkolů a seznamu deníku")
        print("  /wowf questui cz|en - nadpisy a tlačítka okna questu a deníku")
        print("  /wowf npc cz|en - texty NPC (pozdravy, rozhovory)")
        print("  /wowf volby cz|en - volby v rozhovoru s NPC")
        if HasUIData() then print("  /wowf ui on|off|labels - hlášky a popisky rozhraní hry") end
        if HasSpellData() then print("  /wowf spell on|off|names|desc - názvy a popisy kouzel v tooltipu") end
        print("  /wowf item on|off|names|desc - názvy a tooltipy předmětů")
        print("  /wowf book - kterou knihu addon v otevřeném okně poznal (když se nepřekládá)")
        print("  /wowf status - informace")
        print("  /wowf font frizquadratactt|nim|arialn|frizqt - font questového okna")
        print("  /wowf uifont frizquadratactt|arialn|nim - font seznamu deníku, tooltipů a tlačítek")
        print("  /wowf capture on|off|clear - zachytávání anglických textů pro web")
        print("  /wowf voice on|off|auto|greet|bye|gossip|vendor|svet|hlasky|hlaska|bg|npc|master|dialog|sfx - český dabing (zap/vyp, automaticky, pozdravy a rozloučení NPC, text rozhovoru, pozdrav obchodníka a hlášky NPC ve světě pokaždé/jen poprvé/nikdy, hlášky postavy a jejich zkouška, hraní při alt+tabu, proč NPC nezdraví, kanál)")
        print("  /wowf stop - zastavit dabing (i frontu)")
        print("  /wowf next - přeskočit na další nahrávku ve frontě")
        print("  /wowf player [reset] - okno přehrávače (ukázat/skrýt, vrátit na výchozí místo)")
        print("  /wowf replay - přehrát poslední nahrávku znovu")
        print("  /wowf play <quest> [prijeti|prubeh|odevzdani] - přehrát namluvený quest")
        print("  /wowf nahlasit [smazat|tlacitko] - nahlásit chybu (hlas, překlad, dabing) / smazat uložená hlášení / tlačítko u minimapy")
        print("  /wowf diag - diagnostika (když překlady nefungují)")
        print("  /wowf errors [clear] - zaznamenané chyby addonu")
        print("  /wowf taint on|off - zapsat, který addon zablokoval akci hry (Logs\\taint.log)")
        print("  /wowf debug - ladicí výpisy")
    end
end

----------------------------------------------------------------------
-- Události
----------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("QUEST_DETAIL")
frame:RegisterEvent("QUEST_PROGRESS")
frame:RegisterEvent("QUEST_COMPLETE")
frame:RegisterEvent("QUEST_GREETING")
frame:RegisterEvent("QUEST_LOG_UPDATE")
frame:RegisterEvent("GOSSIP_SHOW")
frame:RegisterEvent("GOSSIP_CLOSED")
frame:RegisterEvent("QUEST_ACCEPTED")
frame:RegisterEvent("QUEST_FINISHED")
pcall(frame.RegisterEvent, frame, "QUEST_TURNED_IN")

-- Příkaz registrujeme hned při načtení, aby /wowf fungoval i kdyby selhalo cokoli dalšího.
SLASH_WOWFCZ1 = "/wowf"
SLASH_WOWFCZ2 = "/wowfcz"
SlashCmdList["WOWFCZ"] = Safe("příkaz /wowf", HandleSlashCommand)

local SafeApplyQuestFrame = Safe("ApplyQuestFrame", ApplyQuestFrame)
local SafeTranslateQuestLog = Safe("TranslateQuestLog", TranslateQuestLog)
local SafeCaptureWholeQuestLog = Safe("CaptureWholeQuestLog", CaptureWholeQuestLog)

local function OnLogin()
    InitPlayerInfo()
    if WowfCZ_DB.enabled == nil then
        WowfCZ_DB.enabled = true
    end
    -- každý krok zvlášť - selhání jednoho nezastaví ostatní
    Safe("fonty", ApplyGlobalFonts)()
    Safe("háček QuestFrame", function()
        QuestFrame:HookScript("OnShow", Safe("TranslateGreetingOnQuestFrame", TranslateGreetingOnQuestFrame))
    end)()
    Safe("tlačítka CZ/EN", CreateToggleButtons)()
    Safe("háčky rozhovoru NPC", HookGossipOptions)()
    Safe("okno nastavení", CreateOptionsPanel)()
    if WowfCZVoice then Safe("ztlumení pozdravů", WowfCZVoice.ApplyGreetingMute)() end
    if WowfCZVoice then Safe("staré balíčky dabingu", WowfCZVoice.WarnOldPacks)() end
    -- Blizzard kód může texty přepsat až po naší události - po každém vykreslení je obnovíme.
    Safe("háčky okna questu", function()
        if QuestInfo_Display then hooksecurefunc("QuestInfo_Display", Safe("QuestInfo_Display", OnQuestInfoDisplay)) end
        if QuestFrameProgressPanel then QuestFrameProgressPanel:HookScript("OnShow", SafeApplyQuestFrame) end
        if QuestLog_UpdateQuestDetails then hooksecurefunc("QuestLog_UpdateQuestDetails", SafeTranslateQuestLog) end
        if QuestFrame then QuestFrame:HookScript("OnShow", Safe("LocalizeQuestUI", LocalizeQuestUI)) end
        if QuestFrameProgressPanel then QuestFrameProgressPanel:HookScript("OnShow", Safe("LocalizeQuestUI", LocalizeQuestUI)) end
        -- "Required items:" nastavuje hra až při vykreslení požadovaných předmětů
        if QuestFrameProgressItems_Update then hooksecurefunc("QuestFrameProgressItems_Update", Safe("LocalizeQuestUI", LocalizeQuestUI)) end
        -- Detail v deníku na mapě: hra volá QuestInfo_Display ještě před DetailsFrame:Show(), takže
        -- ApplyLogDetails z háčku QuestInfo_Display neprojde kontrolou QuestInfoOwnedByLog (skrytý
        -- nadpis) a detail by zůstal anglicky. Po doběhnutí funkce je detail viditelný - zapíšeme znovu.
        if QuestMapFrame_ShowQuestDetails then
            hooksecurefunc("QuestMapFrame_ShowQuestDetails", Safe("detail v deníku po zobrazení", ApplyLogDetails))
        end
        -- Track/Untrack a další tlačítka detailu nastavuje hra až po QuestInfo_Display
        for _, name in ipairs({ "QuestMapFrame_UpdateQuestDetailsButtons", "QuestMapFrame_ShowQuestDetails" }) do
            if _G[name] then hooksecurefunc(name, Safe("LocalizeQuestUI", LocalizeQuestUI)) end
        end
    end)()
    Safe("háčky seznamu deníku", function()
        if QuestLog_Update and not QuestMapFrame then
            hooksecurefunc("QuestLog_Update", SafeTranslateQuestLog)
        end
        if QuestLogFrame and not QuestMapFrame then
            QuestLogFrame:HookScript("OnShow", SafeTranslateQuestLog)
        end
        if QuestLogQuests_Update then
            hooksecurefunc("QuestLogQuests_Update", Safe("TranslateQuestList", ns.RefreshQuestListAfterLayout))
        end
        local translateTooltip = Safe("TranslateQuestTooltip", TranslateQuestTooltip)
        GameTooltip:HookScript("OnHide", Safe("RestoreTooltipFonts", RestoreTooltipFonts))
        if GameTooltip:HasScript("OnTooltipCleared") then
            GameTooltip:HookScript("OnTooltipCleared", Safe("RestoreTooltipFonts", RestoreTooltipFonts))
        end
        if QuestMapLogTitleButton_OnEnter then
            hooksecurefunc("QuestMapLogTitleButton_OnEnter", translateTooltip)
        else
            -- záložní cesta: tooltip, jehož vlastník nese questID
            local busy = false
            GameTooltip:HookScript("OnShow", function(tip)
                if busy then return end
                local owner = tip:GetOwner()
                if owner and owner.questID then
                    busy = true
                    translateTooltip(owner)
                    busy = false
                end
            end)
        end
    end)()

    for _, hook in ipairs(ns.loginHooks) do
        Safe(hook[1], hook[2])()
    end

    local errors = Count(WowfCZ_DB.errors)
    Print("Načteno " .. Count(WowfCZ_QuestData) .. " questů, "
        .. Count(WowfCZ_GreetingData) .. " NPC. Nápověda: /wowf"
        .. (errors > 0 and (" |cffff4040(zaznamenané chyby: " .. errors .. ", /wowf errors)|r") or ""))
    -- deník je po přihlášení k dispozici až chvíli poté
    C_Timer.After(5, SafeCaptureWholeQuestLog)
end

local function OnEvent(self, event, ...)
    Debug("událost " .. event)
    if event == "PLAYER_LOGIN" then
        OnLogin()
        return
    end

    if event == "QUEST_ACCEPTED" then
        if WowfCZVoice then Safe("dabing", WowfCZVoice.OnQuestAccepted)(...) end
        C_Timer.After(1, SafeCaptureWholeQuestLog)
        return
    end

    if event == "QUEST_TURNED_IN" then
        if WowfCZVoice and WowfCZVoice.OnQuestTurnedIn then Safe("dabing", WowfCZVoice.OnQuestTurnedIn)(...) end
        return
    end

    if event == "QUEST_FINISHED" then  -- okno questu zavřené
        ns.CancelQuestFramePaint()
        currentQuestID, cachedOriginal, ns.questFrameShown = nil, {}, nil
        -- jen quest zavřený bez přijetí / odevzdání; deník, historie a fronta běží dál
        if WowfCZVoice then Safe("dabing", WowfCZVoice.OnQuestClosed)() end
        if WowfCZVoice and WowfCZVoice.OnNpcDialogClosed then WowfCZVoice.OnNpcDialogClosed() end
        return
    end

    if event == "QUEST_LOG_UPDATE" then
        TranslateQuestLog()
        return
    end

    if event == "GOSSIP_SHOW" then
        OnGossipShow()
        Safe("CaptureSpeaker", CaptureSpeaker)()
        return
    end

    if event == "GOSSIP_CLOSED" then
        OnGossipClosed()
        return
    end

    if event == "QUEST_GREETING" then
        ns.CancelQuestFramePaint()
        currentQuestID, cachedOriginal, showOriginal, ns.questFrameShown = nil, {}, false, nil
        UpdateQuestButton()
        if ns.BilingualQuests then ns.BilingualQuests.Hide(QuestFrame) end
        if GetGreetingText then CaptureNpc("greeting", GetGreetingText()) end
        currentNpcID = GetNpcID()
        cachedGossipOriginal = GetGreetingText and GetGreetingText() or nil
        ReadNpcDialog(currentNpcID, cachedGossipOriginal, true, true)
        TranslateGreetingOnQuestFrame()
        Safe("CaptureSpeaker", CaptureSpeaker)()
        return
    end

    -- QUEST_DETAIL / QUEST_PROGRESS / QUEST_COMPLETE
    local questID = GetCurrentQuestID()
    Debug(event .. " questID=" .. tostring(questID) .. " překlad=" .. tostring(GetTranslation(questID) ~= nil))
    Trace(event .. " quest " .. tostring(questID) .. (GetTranslation(questID) and " (CZ)" or ""))
    showOriginal = false
    currentQuestID = questID
    cachedOriginal = { kind = ({ QUEST_DETAIL="detail", QUEST_PROGRESS="progress", QUEST_COMPLETE="reward" })[event] }
    Safe("CacheOriginalQuestText", CacheOriginalQuestText)()
    Safe("CaptureQuest", CaptureQuest)(event, questID, event == "QUEST_DETAIL" and (...) or nil)
    UpdateQuestButton()
    SafeApplyQuestFrame(({ QUEST_DETAIL = "detail", QUEST_PROGRESS = "progress", QUEST_COMPLETE = "reward" })[event])
    ns.ScheduleQuestFramePaint(cachedOriginal.kind)
    if WowfCZVoice then Safe("dabing", WowfCZVoice.OnQuestEvent)(event, questID) end
end

frame:SetScript("OnEvent", Safe("OnEvent", OnEvent))
