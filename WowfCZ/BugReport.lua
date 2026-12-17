----------------------------------------------------------------------
-- Nahlášení chyby přímo ze hry (/wowf nahlasit, tlačítko „!“ v přehrávači, nastavení → Web).
--
-- Addon si pamatuje posledních pár „momentů“ - co právě namluvil dabing (přes WowfCZ.API) a jaké texty questů
-- a rozhovorů NPC hráč viděl, i bez nahrávky (WowfCZ_DB.bugMoments, přežije /reload). V okně hráč vybere
-- moment, kategorii a případně poznámku; hlášení se uloží do WowfCZ_DB.bugReports se vším, co web potřebuje
-- (quest/NPC, česká i anglická hláška, klip, lokace, verze). Hra soubor zapíše při /reload nebo odhlášení,
-- odtud ho na web pošle skript wowf-upload.ps1 (nebo ruční nahrání WowfCZ.lua). Web pozná hlášení podle id,
-- takže opakované nahrání nevadí; addon je po čase sám maže (KEEP_DAYS). Zpracování: backend/app/game_reports.py.
----------------------------------------------------------------------

local _, ns = ...
local Voice = WowfCZVoice

local MAX_MOMENTS = 9
local MAX_REPORTS = 30
local KEEP_DAYS = 45
local MAX_TEXT = 1500  -- bajtů; web přijme nejvýš 2000 znaků
local MAX_NOTE = 500
local WIDTH, HEIGHT = 720, 516
local LIST_W = 230
local ROW = 30          -- dva řádky: kdo / co a kdy
local INFO_H, CATS_H = 206, 76
local LABEL_W = 58
-- Většina hráčů nemá nahrávací skript - soubor nahrají ručně na web (veřejná stránka /nahrat).
local UPLOAD_HOWTO = "Dej |cffffd100/reload|r a nahraj soubor |cffffd100WTF\\Account\\<účet>\\SavedVariables\\WowfCZ.lua|r"
    .. " na |cffffd100wowf.cz/nahrat|r. Se skriptem wowf-upload se pošle samo."

local CATEGORIES = {  -- klíče odpovídají game_reports.TAGS na webu
    { "voice", "Špatný hlas nebo výslovnost" },
    { "emotion", "Nevhodná intonace / emoce" },
    { "translation", "Chybný překlad" },
    { "playback", "Technická chyba (přehrávání)" },
    { "missing_dub", "Chybějící dabing" },
    { "other", "Jiné" },
}
local STAGE = { offer = "přijetí", progress = "průběh", complete = "odevzdání", greet = "pozdrav",
                vendor = "pozdrav", bye = "rozloučení", vendorbye = "rozloučení", intro = "úvod", outro = "závěr" }
local TYPE = { quest = "Quest", quest_text = "Quest", quest_summary = "Shrnutí questu", npc_greeting = "Pozdrav NPC",
               npc_dialogue = "Rozhovor", npc_speech = "Hláška NPC", gossip = "Rozhovor", book = "Kniha",
               chronicle = "Kronika", zone = "Lokace", subzone = "Lokace", intro = "Úvodní video",
               player_error = "Hláška postavy", other = "Jiné" }
local PART_STAGE = { accept = "offer", progress = "progress", complete = "complete" }
local QUEST_EVENT = { QUEST_DETAIL = "offer", QUEST_PROGRESS = "progress", QUEST_COMPLETE = "complete" }
local STAGE_PART = { offer = "accept", progress = "progress", complete = "complete" }

-- vzhled jako přehrávač (VoicePlayer.lua): kamenný rámeček dialogu, tmavé vložené panely, zlato
local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local FONT_UI = ns.FrizQuadrataCZ or "Interface\\AddOns\\WowfCZ\\Fonts\\FRIZQT__.ttf"
local GOLD_DIM = { 0.5, 0.41, 0.23 }
local GOLD_TEXT = { 1, 0.82, 0 }
local PARCHMENT = { 0.93, 0.89, 0.8 }
local GREY = { 0.62, 0.6, 0.55 }
local SPEAKER_TEX = "Interface\\Common\\VoiceChat-Speaker"
local TEXT_TEX = "Interface\\GossipFrame\\GossipGossipIcon"
local QUEST_TEX = "Interface\\GossipFrame\\AvailableQuestIcon"
local BACKDROP_MAIN = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}
local BACKDROP_INSET = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local BugReport = {}
ns.BugReport = BugReport

local f              -- okno (vytvoří se při prvním otevření)
local selected       -- vybraný moment (tabulka z bugMoments, nebo GENERAL)
local category       -- klíč z CATEGORIES
local GENERAL = { type = "other", general = true }  -- „obecná chyba“ bez konkrétní hlášky

----------------------------------------------------------------------
-- Pomocné
----------------------------------------------------------------------

local function DB()
    WowfCZ_DB = WowfCZ_DB or {}
    return WowfCZ_DB
end

local function List(key)
    local db = DB()
    if type(db[key]) ~= "table" then db[key] = {} end
    return db[key]
end

-- Řetězec ze hry: bez tajných hodnot a prázdných textů, zkrácený tak, aby nepřeřízl znak UTF-8.
local function Text(value, limit)
    -- Tajnou hodnotu (jméno NPC v instanci / v boji) nejde ani porovnat s "", proto se kontroluje první.
    if type(value) ~= "string" or (issecretvalue and issecretvalue(value)) or value == "" then return nil end
    limit = limit or MAX_TEXT
    if #value > limit then
        value = value:sub(1, limit):gsub("[\192-\255][\128-\191]*$", "") .. "…"
    end
    return value
end

local function Font(fs, size, text)
    local path = (text and ns.FontPath and ns.FontPath()) or (ns.UiFontPath and ns.UiFontPath()) or FONT_UI
    if not (ns.TrySetFont and ns.TrySetFont(fs, path, size)) then fs:SetFont(FONT_UI, size, "") end
end

local function AddonVersion()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return get and get("WowfCZ", "Version") or nil
end

local function Location()
    local loc = { zone = Text(GetRealZoneText and GetRealZoneText(), 200),
                  subzone = Text(GetSubZoneText and GetSubZoneText(), 200) }
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if map then
        loc.map = map
        local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
        if pos then
            local x, y = pos:GetXY()
            if x and y and (x > 0 or y > 0) then
                loc.x, loc.y = math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10
            end
        end
    end
    return loc
end

local function NpcID(unit)
    local guid = UnitGUID and UnitGUID(unit)
    if not guid or (issecretvalue and issecretvalue(guid)) then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    return (kind == "Creature" or kind == "Vehicle") and tonumber(id) or nil
end

-- Stejný moment (tentýž quest a část, tatáž nahrávka, týž rozhovor) se nepřidá znovu, jen přesune nahoru.
local function Key(m)
    if m.quest and m.stage then return "q" .. m.quest .. "-" .. m.stage end
    if m.clip then
        local clip = (Voice and Voice.BaseClip and Voice.BaseClip(m.clip)) or m.clip
        -- Stejný pozdrav může zaznít od různých NPC, i když se liší jejich rozhovory.
        if m.type == "npc_greeting" then return "g" .. tostring(m.npc) .. ":" .. clip end
        return "c" .. clip
    end
    return m.type .. ":" .. tostring(m.npc) .. ":" .. tostring(m.en or m.text)
end

local function Prune()
    local moments = List("bugMoments")
    while #moments > MAX_MOMENTS do table.remove(moments) end
    local reports, old = List("bugReports"), time() - KEEP_DAYS * 86400
    for i = #reports, 1, -1 do
        if type(reports[i]) ~= "table" or (reports[i].at or 0) < old then table.remove(reports, i) end
    end
    while #reports > MAX_REPORTS do table.remove(reports, 1) end  -- nejstarší napřed
end

-- Zapamatuje moment; když už je v seznamu, doplní ho (text questu + později spuštěný dabing = jeden moment).
local function Remember(m)
    local moments = List("bugMoments")
    local key = Key(m)
    for i, old in ipairs(moments) do
        if Key(old) == key then
            table.remove(moments, i)
            for k, v in pairs(old) do
                if m[k] == nil then m[k] = v end
            end
            if old.voiced or m.voiced then m.voiced = true; m.type = m.type == "quest_text" and "quest" or m.type end
            break
        end
    end
    m.at = time()
    if not m.zone then
        for k, v in pairs(Location()) do m[k] = v end
    end
    table.insert(moments, 1, m)
    Prune()
    if f and f:IsShown() then BugReport.Refresh() end
end

----------------------------------------------------------------------
-- Záznam momentů
----------------------------------------------------------------------

-- Dabing: vše, co přehrávač opravdu spustil (questy, pozdravy, hlášky NPC, knihy, kronika, hlášky postavy)
local function OnNarration(_, d)
    if d.contentType == "intro" and not d.clip then return end
    local m = {
        type = TYPE[d.contentType] and d.contentType or "other", voiced = true, clip = Text(d.clip, 80),
        quest = d.questId, npc = d.npcId, stage = STAGE[d.stage] and d.stage or nil,
        who = Text(d.speakerName, 200), title = Text(d.title, 200), text = Text(d.text),
        duration = d.duration and math.floor(d.duration * 10 + 0.5) / 10 or nil,
        book = d.bookId, page = d.page, chapter = d.chapterId, voice = d.voiceId,
    }
    if m.quest and not m.stage then m.stage = PART_STAGE[d.stage] end
    if m.quest and Voice and Voice.TitleFor then m.title = Text(Voice.TitleFor(m.quest), 200) or m.title end
    if (m.type == "npc_greeting" or m.type == "npc_dialogue") and not m.npc then m.npc = NpcID("npc") end
    Remember(m)
end

local function QuestEnglish(stage)
    if stage == "offer" then return GetQuestText and GetQuestText() end
    if stage == "progress" then return GetProgressText and GetProgressText() end
    return GetRewardText and GetRewardText()
end

-- Text questu v okně u NPC - i bez nahrávky (chybějící dabing / překlad jde nahlásit taky)
local function OnQuestFrame(stage)
    local quest = GetQuestID and GetQuestID()
    if not quest or quest == 0 then return end
    local cz = Voice and Voice.TextFor and Voice.TextFor(quest, STAGE_PART[stage])
    Remember({
        type = "quest_text", quest = quest, stage = stage, npc = NpcID("npc"),
        who = Text(UnitName and UnitName("npc"), 200),
        title = Text((Voice and Voice.TitleFor and Voice.TitleFor(quest)) or (GetTitleText and GetTitleText()), 200),
        text = Text(cz), en = Text(QuestEnglish(stage)),
    })
end

-- Rozhovor NPC (Core.lua už text přečetl a ví, jestli k němu je překlad)
local function OnGossip()
    local gossip = ns.Gossip
    local en = gossip and gossip.text or (ns.GossipText and ns.GossipText())
    if not en or (issecretvalue and issecretvalue(en)) or en == "" then return end
    local npc = gossip and gossip.npcID or NpcID("npc")
    local cz = ns.NpcTextTranslation and ns.NpcTextTranslation(npc, en, gossip and gossip.first)
    Remember({ type = "gossip", npc = npc, who = Text(UnitName and UnitName("npc"), 200),
               title = Text(UnitName and UnitName("npc"), 200), text = Text(cz), en = Text(en) })
end

local events = CreateFrame("Frame")
for event in pairs(QUEST_EVENT) do events:RegisterEvent(event) end
events:RegisterEvent("GOSSIP_SHOW")
events:SetScript("OnEvent", ns.Safe("hlášení chyb: záznam", function(_, event)
    if QUEST_EVENT[event] then OnQuestFrame(QUEST_EVENT[event]) else OnGossip() end
end))

table.insert(ns.loginHooks, { "hlášení chyb", function()
    Prune()
    local api = WowfCZ and WowfCZ.API
    if api then api.RegisterCallback(BugReport, "WOWF_NARRATION_STARTED", ns.Safe("hlášení chyb: dabing", OnNarration)) end
end })

----------------------------------------------------------------------
-- Popis momentu (seznam a „Zjištěné informace“)
----------------------------------------------------------------------

local function Ago(at)
    local s = time() - (at or time())
    if s < 60 then return "teď" end
    if s < 3600 then return math.floor(s / 60) .. " min" end
    if s < 86400 then return math.floor(s / 3600) .. " h" end
    return math.floor(s / 86400) .. " d"
end

local function Label(m)
    if m.general then return "Obecná chyba (bez hlášky)" end
    local name = m.who or m.title or TYPE[m.type]
    local stage = m.stage and STAGE[m.stage]
    if m.type == "book" and m.page then stage = "str. " .. m.page end
    return stage and (name .. " – " .. stage) or name
end

local function Icon(m)
    if m.general then return "Interface\\Buttons\\UI-GuildButton-PublicNote-Up" end
    if m.voiced then return SPEAKER_TEX end
    return m.quest and QUEST_TEX or TEXT_TEX
end

-- Hlavní jméno momentu: u questu, knihy a kroniky název, jinak kdo mluví.
local function Name(m)
    if m.general then return "Obecná chyba" end
    if m.quest or m.book or m.chapter then return m.title or m.who or TYPE[m.type] end
    return m.who or m.title or TYPE[m.type]
end

local function Ref(m)
    if m.quest then return "quest " .. m.quest end
    if m.book then return "kniha " .. m.book end
    if m.chapter then return "kapitola " .. m.chapter end
    if m.npc then return "NPC " .. m.npc end
end

-- „Quest – přijetí · Donna“: druh, část a mluvčí, pokud už není v názvu
local function Kind(m)
    if m.general then return "bez konkrétní hlášky" end
    local stage = m.stage and STAGE[m.stage]
    if m.type == "book" and m.page then stage = "str. " .. m.page end
    local text = (TYPE[m.type] or "Jiné") .. (stage and (" – " .. stage) or "")
    if m.who and m.who ~= Name(m) then text = text .. " · " .. m.who end
    return text
end

local function Muted(text) return "|cff9e998c" .. text .. "|r" end

-- Co hráč v okně uvidí; klip, lokaci a verzi hlášení nese taky, ale ty jsou jen pro web.
local function Details(m)
    local cz = m.text
    if m.general then
        cz = Muted("Chyba, která se netýká jedné hlášky (okno, písmo, addon…). Popiš ji v poznámce.")
    elseif not cz and (m.type == "quest_text" or m.type == "gossip") then
        cz = "|cffff7a6aPřeklad chybí – ve hře je angličtina.|r"
    elseif not cz then
        cz = Muted(m.en and "–" or "Jen zvuková hláška, text addon nemá.")
    end
    local ref = Ref(m)
    return {
        kind = Kind(m) .. (m.general and "" or (m.voiced and " · namluveno" or " · |cffff7a6ajen text, bez dabingu|r")),
        name = Name(m) .. (ref and ("  " .. Muted(ref)) or ""),
        cz = cz, en = m.en,
    }
end

----------------------------------------------------------------------
-- Okno
----------------------------------------------------------------------

local function Inset(parent)
    local box = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    box:SetBackdrop(BACKDROP_INSET)
    box:SetBackdropColor(0, 0, 0, 0.55)
    box:SetBackdropBorderColor(GOLD_DIM[1], GOLD_DIM[2], GOLD_DIM[3], 1)
    return box
end

local function Heading(parent, text, size)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    Font(fs, size or 13, true)
    fs:SetTextColor(GOLD_TEXT[1], GOLD_TEXT[2], GOLD_TEXT[3])
    fs:SetShadowOffset(1, -1)
    fs:SetText(text)
    return fs
end

local function Button(parent, text, width)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(text)
    local fs = b:GetFontString()
    if fs then Font(fs, 12) end
    return b
end

local function Tooltip(widget, title, line)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title)
        local text = type(line) == "function" and line() or line
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        if Voice and Voice.CzechTooltip then Voice.CzechTooltip() end
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Header(frame, text)
    local header = CreateFrame("Frame", nil, frame)
    header:SetHeight(39)
    header:SetPoint("TOP", 0, 12)
    local function Piece(left, right)
        local t = header:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
        t:SetTexCoord(left, right, 0, 0.609375)
        t:SetHeight(39)
        return t
    end
    local l = Piece(0.21875, 0.31640625)
    l:SetWidth(25)
    l:SetPoint("LEFT")
    local r = Piece(0.68359375, 0.78125)
    r:SetWidth(25)
    r:SetPoint("RIGHT")
    local m = Piece(0.31640625, 0.68359375)
    m:SetPoint("LEFT", l, "RIGHT")
    m:SetPoint("RIGHT", r, "LEFT")
    local fs = Heading(header, text, 15)
    fs:SetPoint("TOP", 0, -12)
    header:SetWidth(fs:GetStringWidth() + 70)
end

local function UpdateSave()
    local ok = selected ~= nil and category ~= nil
    if ok then f.save:Enable() else f.save:Disable() end
    local reports = List("bugReports")
    local status = not category and "|cffffd100Vyber, co je špatně|r – pak půjde hlášení uložit."
        or #reports > 0 and ("Uložených hlášení čeká na odeslání: %d"):format(#reports)
        or "Hlášení se uloží do souboru WowfCZ.lua."
    f.queue:SetText(status .. "\n" .. UPLOAD_HOWTO)
end

local function ShowDetails()
    local m = selected or GENERAL
    local d = Details(m)
    f.kind:SetText(d.kind)
    f.name:SetText(d.name)
    f.cz:SetText(d.cz)
    f.en:SetText(d.en or "")
    f.enLabel:SetShown(d.en ~= nil)
    f.replay:SetShown(m.voiced and m.clip ~= nil and Voice and Voice.Play ~= nil or false)
end

-- Rozloučení hraje až po zavření okna NPC, tedy těsně před otevřením hlášení, a hráč pak skoro vždy hlásí rozhovor
-- nebo quest, který právě zavřel. Předvybere se proto nejnovější moment, který není rozloučení, pokud je z posledních
-- pár minut (rozloučení jde vybrat ručně, tlačítko v přehrávači ho vybere samo).
local FAREWELL_WINDOW = 300
local function Farewell(m) return m.type == "npc_greeting" and (m.stage == "bye" or m.stage == "vendorbye") end

local function DefaultMoment(shown)
    local first = shown[1]
    if not first or first.general or not Farewell(first) then return first end
    for _, m in ipairs(shown) do
        if m.general or (first.at or 0) - (m.at or 0) > FAREWELL_WINDOW then break end
        if not Farewell(m) then return m end
    end
    return first
end

local function Select(m)
    selected = m
    for _, row in ipairs(f.rows) do
        if row.moment and row.moment == m then row:LockHighlight() else row:UnlockHighlight() end
    end
    ShowDetails()
    UpdateSave()
end

function BugReport.Refresh()
    if not f then return end
    local moments = List("bugMoments")
    local shown = {}
    for i = 1, math.min(#moments, MAX_MOMENTS) do shown[#shown + 1] = moments[i] end
    shown[#shown + 1] = GENERAL
    local stillThere = false
    for i, row in ipairs(f.rows) do
        local m = shown[i]
        row.moment = m
        if m then
            row.icon:SetTexture(Icon(m))
            row.text:SetText(Name(m))
            row.sub:SetText(m.general and "okno, písmo, addon…" or (Kind(m) .. " · " .. Ago(m.at)))
            row:Show()
            if m == selected then stillThere = true end
        else
            row:Hide()
        end
    end
    f.empty:SetShown(#moments == 0)
    if not stillThere then selected = DefaultMoment(shown) end
    Select(selected)
end

local function SetCategory(key)
    category = key
    for _, rb in ipairs(f.radios) do rb:SetChecked(rb.key == key) end
    UpdateSave()
end

local function Reset()
    f.note:SetText("")
    f.note:ClearFocus()
    SetCategory(nil)
end

local function Save()
    if not (selected and category) then return end
    local m = {}
    for k, v in pairs(selected) do
        if k ~= "general" then m[k] = v end
    end
    local loc = selected.general and Location() or selected
    local _, race = UnitRace("player")
    local _, class = UnitClass("player")
    local build, _, _, interface = GetBuildInfo()
    local note = Text((f.note:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""), MAX_NOTE * 2)
    local report = {
        id = ("%x-%x-%x"):format(time(), math.random(0, 0xffffff), math.floor((GetTime() or 0) * 1000) % 0xfffff),
        at = time(), tag = category, note = note,
        moment = not selected.general and m or nil,
        map = loc.map, zone = loc.zone, subzone = loc.subzone, x = loc.x, y = loc.y,
        version = AddonVersion(), build = build, interface = interface, locale = GetLocale and GetLocale(),
        race = race, class = class, sex = UnitSex and UnitSex("player"),
    }
    local reports = List("bugReports")
    table.insert(reports, report)
    Prune()
    ns.Print(("Díky! Hlášení je uložené (%s). Odeslání na web: %s"):format(Label(selected), UPLOAD_HOWTO))
    Reset()
    f:Hide()
end

local function Create()
    f = CreateFrame("Frame", "WowfCZ_BugReport", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop(BACKDROP_MAIN)
    tinsert(UISpecialFrames, "WowfCZ_BugReport")  -- zavře se Escapem
    Header(f, "WoWF.cz – Nahlásit chybu")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetScript("OnClick", function() f:Hide() end)
    close:SetPoint("TOPRIGHT", -5, -5)

    -- vlevo: poslední momenty
    local listTitle = Heading(f, "Co se stalo naposledy")
    listTitle:SetPoint("TOPLEFT", 22, -30)
    local list = Inset(f)
    list:SetPoint("TOPLEFT", 18, -48)
    list:SetSize(LIST_W, INFO_H + 28 + CATS_H)  -- stejně vysoký jako informace + kategorie
    f.rows = {}
    for i = 1, MAX_MOMENTS + 1 do
        local row = CreateFrame("Button", nil, list)
        row:SetSize(LIST_W - 10, ROW)
        row:SetPoint("TOPLEFT", 5, -5 - (i - 1) * ROW)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        hl:SetBlendMode("ADD")
        hl:SetAlpha(0.6)
        row:SetHighlightTexture(hl)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(14, 14)
        row.icon:SetPoint("TOPLEFT", 4, -3)
        row.text = row:CreateFontString(nil, "OVERLAY")
        Font(row.text, 12)
        row.text:SetTextColor(PARCHMENT[1], PARCHMENT[2], PARCHMENT[3])
        row.text:SetPoint("TOPLEFT", 23, -3)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.sub = row:CreateFontString(nil, "OVERLAY")
        Font(row.sub, 10)
        row.sub:SetTextColor(GREY[1], GREY[2], GREY[3])
        row.sub:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -2)
        row.sub:SetPoint("RIGHT", -4, 0)
        row.sub:SetJustifyH("LEFT")
        row.sub:SetWordWrap(false)
        row:SetScript("OnClick", function(self) if self.moment then Select(self.moment) end end)
        Tooltip(row, "Moment", function()
            local m = row.moment
            if not m or m.general then return "Chyba, která se netýká konkrétní hlášky (okno, písmo, addon…)." end
            local ref = Ref(m)
            return Name(m) .. (ref and (" (" .. ref .. ")") or "") .. "\n" .. Kind(m)
                .. (m.voiced and "\nNamluveno" or "\nJen text, bez dabingu")
        end)
        f.rows[i] = row
    end
    f.empty = list:CreateFontString(nil, "OVERLAY")
    Font(f.empty, 11)
    f.empty:SetTextColor(GREY[1], GREY[2], GREY[3])
    f.empty:SetPoint("BOTTOMLEFT", 10, 10)
    f.empty:SetPoint("BOTTOMRIGHT", -10, 10)
    f.empty:SetJustifyH("LEFT")
    f.empty:SetText("Zatím nic. Otevři quest nebo si promluv s NPC – objeví se tu.")

    -- vpravo: zjištěné informace o vybraném momentu -
    -- hlavička (druh, jméno, Přehrát znovu) · česky / anglicky
    local right = 18 + LIST_W + 12
    local infoTitle = Heading(f, "Zjištěné informace")
    infoTitle:SetPoint("TOPLEFT", right + 4, -30)
    local info = Inset(f)
    info:SetPoint("TOPLEFT", right, -48)
    info:SetPoint("TOPRIGHT", -18, -48)
    info:SetHeight(INFO_H)

    f.replay = Button(info, "Přehrát znovu", 118)
    f.replay:SetPoint("TOPRIGHT", -8, -9)
    f.replay:SetScript("OnClick", function()
        if selected and selected.clip then Voice.Play(selected.clip, true) end
    end)
    Tooltip(f.replay, "Přehrát znovu", "Pustí nahrávku ještě jednou, ať si chybu ověříš.")

    local function Line(size, color, wrap, text)
        local fs = info:CreateFontString(nil, "OVERLAY")
        Font(fs, size, text)
        fs:SetTextColor(color[1], color[2], color[3])
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        fs:SetWordWrap(wrap or false)
        return fs
    end
    local function Rule(point, y)
        local t = info:CreateTexture(nil, "ARTWORK")
        t:SetHeight(1)
        t:SetPoint(point .. "LEFT", 8, y)
        t:SetPoint(point .. "RIGHT", -8, y)
        if t.SetColorTexture then t:SetColorTexture(GOLD_DIM[1], GOLD_DIM[2], GOLD_DIM[3], 0.6) end
    end

    f.kind = Line(11, GOLD_TEXT)
    f.kind:SetPoint("TOPLEFT", 10, -9)
    f.kind:SetPoint("RIGHT", f.replay, "LEFT", -8, 0)
    f.name = Line(15, PARCHMENT, false, true)
    f.name:SetPoint("TOPLEFT", f.kind, "BOTTOMLEFT", 0, -3)
    f.name:SetPoint("RIGHT", f.replay, "LEFT", -8, 0)
    Rule("TOP", -50)

    -- texty: česky nejvýš 6 řádků, anglicky 3 (celé v tooltipu)
    local czLabel = Line(11, GREY)
    czLabel:SetPoint("TOPLEFT", 10, -58)
    czLabel:SetText("Česky")
    f.cz = Line(12, PARCHMENT, true, true)
    f.cz:SetPoint("TOPLEFT", 10 + LABEL_W, -58)
    f.cz:SetPoint("RIGHT", -10, 0)
    f.enLabel = Line(11, GREY)
    f.enLabel:SetPoint("TOPLEFT", f.cz, "BOTTOMLEFT", -LABEL_W, -6)
    f.enLabel:SetText("Anglicky")
    f.en = Line(12, GREY, true)
    f.en:SetPoint("TOPLEFT", f.cz, "BOTTOMLEFT", 0, -6)
    f.en:SetPoint("RIGHT", -10, 0)
    if f.cz.SetMaxLines then
        f.cz:SetMaxLines(6)
        f.en:SetMaxLines(3)
    else
        f.cz:SetHeight(84)
        f.en:SetHeight(42)
    end
    local texts = CreateFrame("Frame", nil, info)
    texts:SetPoint("TOPLEFT", 0, -52)
    texts:SetPoint("BOTTOMRIGHT", 0, 6)
    texts:EnableMouse(true)
    Tooltip(texts, "Celý text", function()
        local m = selected or GENERAL
        if m.general or not (m.text or m.en) then return nil end
        return (m.text or "–") .. (m.en and ("\n\n" .. Muted(m.en)) or "")
    end)

    -- kategorie
    local catTitle = Heading(f, "Co je špatně?")
    catTitle:SetPoint("TOPLEFT", info, "BOTTOMLEFT", 4, -10)
    local cats = Inset(f)
    cats:SetPoint("TOPLEFT", info, "BOTTOMLEFT", 0, -28)
    cats:SetPoint("TOPRIGHT", info, "BOTTOMRIGHT", 0, -28)
    cats:SetHeight(CATS_H)
    f.radios = {}
    local colWidth = (WIDTH - right - 18 - 16) / 2
    for i, c in ipairs(CATEGORIES) do
        local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
        local ok, rb = pcall(CreateFrame, "CheckButton", nil, cats, "UIRadioButtonTemplate")
        if not ok or not rb then rb = CreateFrame("CheckButton", nil, cats, "UICheckButtonTemplate") end
        rb:SetSize(16, 16)
        rb:SetPoint("TOPLEFT", 8 + col * colWidth, -9 - line * 21)
        rb.key = c[1]
        local label = rb:CreateFontString(nil, "OVERLAY")
        Font(label, 12)
        label:SetTextColor(PARCHMENT[1], PARCHMENT[2], PARCHMENT[3])
        label:SetPoint("LEFT", rb, "RIGHT", 4, 0)
        label:SetWidth(colWidth - 24)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        label:SetText(c[2])
        rb:SetHitRectInsets(0, -(colWidth - 20), 0, 0)  -- klik i na popisek
        rb:SetScript("OnClick", function(self) SetCategory(self.key) end)
        f.radios[i] = rb
    end

    -- poznámka přes celou šířku
    local noteTitle = Heading(f, "Poznámka (nepovinná)")
    noteTitle:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 4, -10)
    local noteBox = Inset(f)
    noteBox:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -28)
    noteBox:SetPoint("RIGHT", f, "RIGHT", -18, 0)
    noteBox:SetHeight(58)
    local scroll = CreateFrame("ScrollFrame", nil, noteBox)
    scroll:SetPoint("TOPLEFT", 8, -6)
    scroll:SetPoint("BOTTOMRIGHT", -8, 6)
    local note = CreateFrame("EditBox", nil, scroll)
    note:SetMultiLine(true)
    note:SetAutoFocus(false)
    note:SetMaxLetters(MAX_NOTE)
    note:SetWidth(WIDTH - 36 - 16)
    Font(note, 12)
    note:SetTextColor(PARCHMENT[1], PARCHMENT[2], PARCHMENT[3])
    scroll:SetScrollChild(note)
    noteBox:EnableMouse(true)
    noteBox:SetScript("OnMouseDown", function() note:SetFocus() end)
    local placeholder = noteBox:CreateFontString(nil, "OVERLAY")
    Font(placeholder, 12)
    placeholder:SetTextColor(GREY[1], GREY[2], GREY[3])
    placeholder:SetPoint("TOPLEFT", 9, -7)
    placeholder:SetText("Zde můžeš doplnit podrobnosti – např. které slovo je špatně nebo jak by mělo znít…")
    local function UpdatePlaceholder()
        placeholder:SetShown(note:GetText() == "" and not note:HasFocus())
    end
    note:SetScript("OnEditFocusGained", UpdatePlaceholder)
    note:SetScript("OnEditFocusLost", UpdatePlaceholder)
    note:SetScript("OnTextChanged", UpdatePlaceholder)
    note:SetScript("OnEscapePressed", note.ClearFocus)
    note:SetScript("OnCursorChanged", function(_, _, cy, _, ch)
        local top, height = scroll:GetVerticalScroll(), scroll:GetHeight()
        cy = -cy
        if cy < top then scroll:SetVerticalScroll(cy)
        elseif cy + ch > top + height then scroll:SetVerticalScroll(cy + ch - height) end
    end)
    f.note = note

    -- spodní lišta
    f.save = Button(f, "Uložit hlášení", 140)
    f.save:SetPoint("BOTTOMRIGHT", -18, 18)
    f.save:SetScript("OnClick", ns.Safe("uložit hlášení", Save))
    local cancel = Button(f, "Zrušit", 100)
    cancel:SetPoint("RIGHT", f.save, "LEFT", -8, 0)
    cancel:SetScript("OnClick", function() Reset(); f:Hide() end)
    f.queue = f:CreateFontString(nil, "OVERLAY")
    Font(f.queue, 11)
    f.queue:SetTextColor(GREY[1], GREY[2], GREY[3])
    f.queue:SetPoint("BOTTOMLEFT", 22, 16)
    f.queue:SetPoint("RIGHT", cancel, "LEFT", -12, 0)
    f.queue:SetJustifyH("LEFT")
    f.queue:SetJustifyV("BOTTOM")
    f.queue:SetHeight(56)

    f:SetScript("OnShow", BugReport.Refresh)
    f:Hide()
end

-- Otevře okno; s klipem (tlačítko v přehrávači) rovnou vybere moment s touto nahrávkou.
function BugReport.Open(clip)
    if not f then Create() end
    if not f:IsShown() then selected = nil end -- nové otevření: předvybrat aktuální moment, ne ten z minula
    f:Show()
    if clip then
        for _, m in ipairs(List("bugMoments")) do
            if m.clip == clip then Select(m); break end
        end
    end
end

function BugReport.Toggle()
    if f and f:IsShown() then f:Hide() else BugReport.Open() end
end

----------------------------------------------------------------------
-- Tlačítko u minimapy a jeho menu (pravý klik)
--
-- U minimapy má být jen jedno tlačítko WoWF.cz. Je-li nainstalovaná Kronika, má tlačítko ona (kniha s počtem
-- nepřečtených) a zavolá WowfCZ.SetMinimapCovered(true); naše se pak schová. Obě tlačítka na pravý klik otevřou
-- totéž menu (WowfCZ.MinimapMenu): položky Kroniky + Nahlásit chybu + Nastavení WoWF.cz.
----------------------------------------------------------------------

local minimapButton
local covered = false  -- tlačítko u minimapy má Kronika
local menuFrame
local MENU_ROW = 24
local MENU_SEPARATOR = {}
local MENU_GEAR = "Interface\\Icons\\INV_Misc_Gear_01"

-- Vlastní menu místo menu hry: to má písmo bez českých znaků (ř) a nejde mu dát vzhled okna WoWF.cz.
local function MenuRow(menu)
    local row = CreateFrame("Button", nil, menu)
    row:SetHeight(MENU_ROW - 2)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    hl:SetAlpha(0.7)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 8, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.text = row:CreateFontString(nil, "OVERLAY")
    Font(row.text, 13)
    row.text:SetTextColor(PARCHMENT[1], PARCHMENT[2], PARCHMENT[3])
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1) end)
    row:SetScript("OnLeave", function(self) self.text:SetTextColor(PARCHMENT[1], PARCHMENT[2], PARCHMENT[3]) end)
    row:SetScript("OnClick", function(self)
        menu:Hide()
        if self.action then self.action() end
    end)
    return row
end

local function MenuLine(menu)
    local line = menu:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    if line.SetColorTexture then line:SetColorTexture(GOLD_DIM[1], GOLD_DIM[2], GOLD_DIM[3], 0.7) end
    return line
end

local function CreateMenu()
    local menu = CreateFrame("Frame", "WowfCZ_MinimapMenu", UIParent, BACKDROP_TEMPLATE)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:SetBackdrop(BACKDROP_INSET)
    menu:SetBackdropColor(0.05, 0.04, 0.03, 0.95)
    menu:SetBackdropBorderColor(GOLD_DIM[1], GOLD_DIM[2], GOLD_DIM[3], 1)
    menu.title = Heading(menu, "WoWF.cz", 13)
    menu.title:SetPoint("TOPLEFT", 12, -10)
    local rule = MenuLine(menu)
    rule:SetPoint("TOPLEFT", 10, -28)
    rule:SetPoint("TOPRIGHT", -10, -28)
    menu.rows, menu.lines = {}, {}
    tinsert(UISpecialFrames, "WowfCZ_MinimapMenu")  -- Escape zavře
    -- zavře se kliknutím jinam, nebo když z něj myš na chvíli odjede
    -- Metoda IsMouseOver, ne globální MouseIsOver: ta v některých klientech chybí a menu by se pak
    -- zavřelo už při stisku myši, takže klik na položku by se nikdy nedokončil.
    local function Hovered(self)
        return self:IsMouseOver() or (self.owner and self.owner:IsVisible() and self.owner:IsMouseOver())
    end
    pcall(menu.RegisterEvent, menu, "GLOBAL_MOUSE_DOWN")  -- starší klient událost nezná
    menu:SetScript("OnEvent", function(self)
        if not Hovered(self) then self:Hide() end
    end)
    menu:SetScript("OnUpdate", function(self, elapsed)
        if Hovered(self) then
            self.idle = 0
        else
            self.idle = (self.idle or 0) + elapsed
            if self.idle > 2 then self:Hide() end
        end
    end)
    menu:Hide()
    menuFrame = menu
    return menu
end

-- items: { { "text", fn, ikona }, ... } - doplní se o položky WowfCZ
local function MinimapMenu(owner, items)
    local all = {}
    for _, item in ipairs(items or {}) do all[#all + 1] = item end
    if #all > 0 then all[#all + 1] = MENU_SEPARATOR end
    all[#all + 1] = { "Nahlásit chybu", function() BugReport.Open() end, "Interface\\Icons\\INV_Misc_Note_01" }
    if ns.OpenOptions then all[#all + 1] = { "Nastavení WoWF.cz", ns.OpenOptions, MENU_GEAR } end
    local menu = menuFrame or CreateMenu()
    if menu:IsShown() and menu.owner == owner then return menu:Hide() end  -- druhý pravý klik menu zavře
    menu.owner = owner
    local y, width = -32, menu.title:GetStringWidth() + 24
    for _, row in ipairs(menu.rows) do row:Hide() end
    for _, line in ipairs(menu.lines) do line:Hide() end
    local rowIndex, lineIndex = 0, 0
    for _, item in ipairs(all) do
        if item == MENU_SEPARATOR then
            lineIndex = lineIndex + 1
            local line = menu.lines[lineIndex] or MenuLine(menu)
            menu.lines[lineIndex] = line
            line:SetPoint("TOPLEFT", 10, y - 4)
            line:SetPoint("TOPRIGHT", -10, y - 4)
            line:Show()
            y = y - 9
        else
            rowIndex = rowIndex + 1
            local row = menu.rows[rowIndex] or MenuRow(menu)
            menu.rows[rowIndex] = row
            row.icon:SetTexture(item[3] or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.text:SetText(item[1])
            row.action = item[2]
            row:SetPoint("TOPLEFT", 6, y)
            row:SetPoint("TOPRIGHT", -6, y)
            row:Show()
            width = math.max(width, row.text:GetStringWidth() + 52)
            y = y - MENU_ROW
        end
    end
    menu:SetSize(math.max(width, 190), -y + 8)
    menu:ClearAllPoints()
    if owner then
        menu:SetPoint("TOPRIGHT", owner, "BOTTOMLEFT", 10, 6)  -- minimapa bývá vpravo nahoře
    else
        menu:SetPoint("CENTER")
    end
    menu.idle = 0
    menu:Show()
end

local function PlaceMinimapButton()
    local angle = math.rad(DB().bugMinimapAngle or 225)  -- Kronika má výchozí 200, ať se nepřekrývají
    local radius = (Minimap:GetWidth() or 140) / 2 + 10
    local x, y = math.cos(angle), math.sin(angle)
    if GetMinimapShape and GetMinimapShape() == "SQUARE" then
        local edge = math.max(math.abs(x), math.abs(y))
        x, y = x / edge, y / edge
    end
    minimapButton.wowfPlacing = true
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
    minimapButton.wowfPlacing = nil
    minimapButton.wowfMovedByOther = nil
end

local function CreateMinimapButton()
    local b = CreateFrame("Button", "WowfCZ_BugReportMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -5)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then MinimapMenu(self) else BugReport.Toggle() end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            DB().bugMinimapAngle = math.deg(math.atan2(py / scale - my, px / scale - mx))
            PlaceMinimapButton()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    Tooltip(b, "WoWF.cz – Nahlásit chybu", function()
        local waiting = #List("bugReports")
        return "Špatný hlas, překlad nebo chybějící dabing."
            .. (waiting > 0 and ("\nUložených hlášení: " .. waiting) or "")
            .. "\n|cffb3b3b3Klik: nahlásit chybu · pravý klik: menu · táhnout: posunout|r"
    end)
    -- Tlačítko mohou přesouvat jiné addony (správci tlačítek u minimapy) - pak ho už nevracíme na okraj.
    local function MovedBySomeone(self)
        if not self.wowfPlacing then self.wowfMovedByOther = true end
    end
    hooksecurefunc(b, "SetPoint", MovedBySomeone)
    hooksecurefunc(b, "ClearAllPoints", MovedBySomeone)
    hooksecurefunc(b, "SetParent", MovedBySomeone)
    Minimap:HookScript("OnSizeChanged", function()
        if not b.wowfMovedByOther then PlaceMinimapButton() end
    end)
    return b
end

local function UpdateMinimap()
    if not Minimap then return end
    if covered or DB().bugMinimap == false then
        if minimapButton then minimapButton:Hide() end
        return
    end
    if not minimapButton then -- umístit jen při vytvoření (Kronika sem volá při každé změně deníku)
        minimapButton = CreateMinimapButton()
        PlaceMinimapButton()
    end
    minimapButton:Show()
end

table.insert(ns.loginHooks, { "hlášení chyb: minimapa", UpdateMinimap })

-- pro Kroniku (WowfCZ_Kronika): sdílené menu a jedno tlačítko u minimapy
WowfCZ = WowfCZ or {}
WowfCZ.OpenBugReport = function() BugReport.Open() end
WowfCZ.MinimapMenu = MinimapMenu
function WowfCZ.SetMinimapCovered(value)
    covered = value and true or false
    UpdateMinimap()
end

local function Slash(arg)
    if arg == "smazat" or arg == "clear" then
        DB().bugReports = nil
        ns.Print("Uložená hlášení chyb smazána.")
    elseif arg == "tlacitko" or arg == "tlačítko" or arg == "minimap" then
        if covered then
            ns.Print("U minimapy je tlačítko Kroniky – Nahlásit chybu najdeš v jeho menu (pravý klik).")
            return
        end
        DB().bugMinimap = DB().bugMinimap == false
        UpdateMinimap()
        ns.Print("Tlačítko WoWF.cz u minimapy " .. (DB().bugMinimap and "zapnuto" or "vypnuto") .. ".")
    else
        BugReport.Toggle()
    end
end
ns.slash.nahlasit, ns.slash.report, ns.slash.bug = Slash, Slash, Slash
