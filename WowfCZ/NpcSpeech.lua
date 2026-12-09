----------------------------------------------------------------------
-- WoWF.cz - hlášky NPC ve světě
--
-- Co NPC samo řekne, zakřičí, zašeptá nebo udělá (emote) při questu, eskortě či v boji. Hra je pošle jako
-- zprávu do chatu (CHAT_MSG_MONSTER_*) a řečené / zakřičené ukáže i v bublině nad hlavou NPC.
--   * zachytávání: anglický text se uloží k NPC do WowfCZ_DB.capture.npcs[ID].says = { { t, who, type } };
--     když ID nejde zjistit (GUID chybí, NPC není vidět ani v paměti viděných NPC), pod npcs["name:<jméno>"]
--   * překlad: chat a bublina, v instanci s nepřístupnou bublinou vlastní titulek
--   * dabing: nahrávka "n<ID>-say<n>" z balíčku dabingu (Voice.Say)
--   * souboj s bossem: hra text hlášky skryje; boss s jedinou známou hláškou toho druhu ji dostane (FightLine)
-- NPC se pozná podle GUID ve zprávě; když ho hra tají (instance, boj), podle jména (GreetingData[ID].Name).
----------------------------------------------------------------------

local _, ns = ...

local EVENTS = {
    CHAT_MSG_MONSTER_SAY = "say",
    CHAT_MSG_MONSTER_PARTY = "say",
    CHAT_MSG_MONSTER_YELL = "yell",
    CHAT_MSG_MONSTER_WHISPER = "whisper",
    CHAT_MSG_MONSTER_EMOTE = "emote",
    CHAT_MSG_RAID_BOSS_EMOTE = "emote",
    CHAT_MSG_RAID_BOSS_WHISPER = "whisper",
}
local BUBBLE = { say = true, yell = true }  -- bublinu nad hlavou mají jen řečené a zakřičené hlášky
local MAX_SAYS = ns.Capture.MAX
local NAME_KEY = "name:"                     -- capture.npcs["name:<jméno>"]: hlášky NPC bez zjištěného ID
local BUBBLE_TRIES = 5                       -- bublina vzniká až chvíli po zprávě

local function SayCz() return ns.IsEnabled() and WowfCZ_DB.npcSay ~= "en" end

local function SecretValue(v) return issecretvalue and issecretvalue(v) end

-- Zapíná se jen při diagnostice. U chráněných hodnot uložit pouze důvod,
-- nikdy je neporovnávat, neformátovat ani neukládat do SavedVariables.
local traceEnabled = false
local function Trace(event, msg, sender, npcID, item, result)
    if not traceEnabled then return end
    local function Readable(value)
        if SecretValue(value) then return "<chráněno hrou>" end
        return type(value) == "string" and value or nil
    end
    local log = WowfCZ_DB.npcSpeechLog or {}
    WowfCZ_DB.npcSpeechLog = log
    log[#log+1] = { event=event, text=Readable(msg), sender=Readable(sender),
        npc=npcID, n=item and item.n, result=result }
    while #log>20 do table.remove(log,1) end
end

-- Důvod, proč dabing hlášku odmítl (Voice.Say ho zapíše do sayRefusal), k záznamu výše
local function Refusal()
    local reason = WowfCZVoice and WowfCZVoice.sayRefusal
    return type(reason) == "string" and (": " .. reason) or ""
end

ns.slash = ns.slash or {}
ns.slash.npclog = function(arg)
    local function Print(text) print("|cff00ccff[WoWF.cz NPC]|r "..text) end
    if arg == "on" then
        WowfCZ_DB.npcSpeechLog = nil
        traceEnabled = true
        Print("Záznam hlášek zapnutý. Po promluvě bosse zadej /wowf npclog.")
    elseif arg == "off" then
        traceEnabled = false
        Print("Záznam hlášek vypnutý.")
    else
        local log = WowfCZ_DB.npcSpeechLog or {}
        Print("Záznamů: "..#log.."; záznam "..(traceEnabled and "zapnutý" or "vypnutý"))
        for _,row in ipairs(log) do
            Print((row.event or "?").." | "..(row.sender or "?").." | NPC "..tostring(row.npc or "?")
                .." | "..(row.result or "?").." | "..(row.text or "<bez textu>"))
        end
    end
end

local function GuidNpcID(guid)
    if type(guid) ~= "string" or SecretValue(guid) then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(id)
end

-- Jméno -> ID NPC z dat překladu (jen NPC, která nějakou hlášku mají)
local byName
local function NameNpcID(name)
    if type(name) ~= "string" or SecretValue(name) then return nil end
    if not byName then
        byName = {}
        for id, d in pairs(WowfCZ_GreetingData or {}) do
            if type(d) == "table" and type(d.Name) == "string" and d.Says then
                if byName[d.Name] == nil then byName[d.Name] = id
                elseif byName[d.Name] ~= id then byName[d.Name] = false end
            end
        end
    end
    return byName[name]
end

local function Translation(npcID, msg)
    local data = npcID and WowfCZ_GreetingData and WowfCZ_GreetingData[npcID]
    if type(data) ~= "table" or type(data.Says) ~= "table" then return nil end
    return ns.MatchPair(data.Says, msg)
end

-- Text pro chat: proměnné hráče a u činnosti právě jedno %s (jméno NPC, dosadí ho chat) - jiné % by
-- formátování chatu shodilo.
local function ChatText(cz, sayType)
    local text = ns.ExpandVariables(cz):gsub("\n", " ")
    if sayType ~= "emote" then return text end
    local first = true
    text = text:gsub("%%(.?)", function(c)
        if c == "s" and first then
            first = false
            return "%s"
        end
        return "%%" .. c
    end)
    return text
end

----------------------------------------------------------------------
-- Zachytávání
----------------------------------------------------------------------

-- Jednotka, kterou hráč na mluvící NPC zrovna vidí (pro rasu a pohlaví hlasu)
local UNITS = { "target", "mouseover", "focus", "npc", "softinteract", "softenemy" }
local function UnitFor(guid)
    local function Matches(unit)
        if not UnitExists(unit) then return false end
        local candidate = UnitGUID(unit)
        return not SecretValue(candidate) and candidate == guid
    end
    for _, u in ipairs(UNITS) do
        if Matches(u) then return u end
    end
    for i = 1, 40 do
        local u = "nameplate" .. i
        if Matches(u) then return u end
    end
end

-- Paměť viděných NPC (jméno -> ID) po dobu sezení. Eskortní NPC mluví bez GUID, často mimo dohled -
-- ale hráč si od něj quest vzal, takže ho addon předtím viděl (okno rozhovoru, target, nameplate).
-- Jméno, pod kterým se objevila různá ID, se označí false a podle něj se nepřiřazuje.
local seen = {}
local function Remember(unit)
    if not (UnitExists and UnitGUID and UnitName) or type(unit) ~= "string" then return end
    if not UnitExists(unit) or (UnitIsPlayer and UnitIsPlayer(unit)) then return end
    local guid, name = UnitGUID(unit), UnitName(unit)
    if SecretValue(name) or type(name) ~= "string" or name == "" then return end
    local id = GuidNpcID(guid)
    if not id then return end
    if seen[name] == nil then seen[name] = id elseif seen[name] ~= id then seen[name] = false end
end
ns.RememberNpcUnit = Remember

local SEEN_EVENTS = {
    PLAYER_TARGET_CHANGED = "target", UPDATE_MOUSEOVER_UNIT = "mouseover", PLAYER_FOCUS_CHANGED = "focus",
    GOSSIP_SHOW = "npc", QUEST_GREETING = "npc", QUEST_DETAIL = "npc", QUEST_PROGRESS = "npc",
    QUEST_COMPLETE = "npc", NAME_PLATE_UNIT_ADDED = true,
}
local function SeenNpcID(sender)
    if type(sender) ~= "string" or SecretValue(sender) then return nil end
    return seen[sender] or nil
end

-- Some NPC chat events omit the sender GUID. A new NPC can still be
-- identified by its visible unit if the name matches just one creature ID.
local function VisibleNpcID(sender)
    if not UnitName or type(sender) ~= "string" or SecretValue(sender) or sender == "" then return nil end
    local found
    for i = 1, #UNITS + 40 do
        local unit = UNITS[i] or ("nameplate" .. (i - #UNITS))
        if UnitExists(unit) then
            local name = UnitName(unit)
            if not SecretValue(name) and name == sender then
                local id = GuidNpcID(UnitGUID(unit))
                if id then
                    if found and found ~= id then return nil, true end
                    found = id
                end
            end
        end
    end
    return found
end

local function Capture(npcID, name, msg, sayType, guid)
    local C = ns.Capture
    if not C.Enabled() or not npcID then return end
    local c = C.DB()
    local who = C.Char(c)
    local rec = c.npcs[npcID]
    if not rec then
        rec = { who = {} }
        c.npcs[npcID] = rec
    end
    rec.name = rec.name or name
    if not rec.map then rec.map, rec.zone = C.Zone() end
    rec.build = rec.build or (GetBuildInfo())
    rec.says = rec.says or {}
    local unit = guid and UnitFor(guid)
    if unit then C.Speaker(unit, npcID) end
    for _, s in ipairs(rec.says) do
        if C.Key(s.t, s.who) == C.Key(msg, who) and s.type == sayType then return end
    end
    if #rec.says >= MAX_SAYS then C.Limit(npcID, "hlášky") return end
    table.insert(rec.says, { t = msg, who = who, type = sayType })
end

----------------------------------------------------------------------
-- Bublina nad hlavou
----------------------------------------------------------------------

local function BubbleText(bubble, depth)
    if bubble.IsForbidden and bubble:IsForbidden() then return end
    for _, region in ipairs({ bubble:GetRegions() }) do
        if region.GetObjectType and region:GetObjectType() == "FontString" then return region end
    end
    if (depth or 0) < 3 then
        for _, child in ipairs({ bubble:GetChildren() }) do
            local found = BubbleText(child, (depth or 0) + 1)
            if found then return found end
        end
    end
end

local bubbleFonts = setmetatable({}, { __mode = "k" })
local czechLetters = {}
for letter in ("áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ"):gmatch("[\194-\244][\128-\191]+") do czechLetters[letter] = true end
local function CzechText(text)
    if type(text) ~= "string" or SecretValue(text) then return false end
    for letter in text:gmatch("[\194-\244][\128-\191]+") do
        if czechLetters[letter] then return true end
    end
    return false
end

-- Běží každý snímek, takže nesmí tvořit odpad: GetAllChatBubbles vrací pokaždé novou tabulku,
-- hledání textu v bublině tvoří tabulky {GetRegions()} a kontrola diakritiky iterátor gmatch.
-- Proto: bubliny se procházejí jen chvíli po zprávě, která bublinu vytváří (nebo dokud nějaká
-- česká bublina visí), text bubliny i výsledek kontroly diakritiky se pamatují.
local BUBBLE_LIFETIME = 20  -- s; bublina zmizí dřív, rezerva pro dlouhé zprávy
local BUBBLE_EVENTS = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_PARTY" }
local bubblesUntil = 0
local bubbleWatch = CreateFrame("Frame")
for _, event in ipairs(BUBBLE_EVENTS) do pcall(bubbleWatch.RegisterEvent, bubbleWatch, event) end
bubbleWatch:SetScript("OnEvent", function() bubblesUntil = GetTime() + BUBBLE_LIFETIME end)

local bubbleText = setmetatable({}, { __mode = "k" })   -- bublina -> její FontString (false = žádný)
local lastText = setmetatable({}, { __mode = "k" })     -- FontString -> naposledy zkontrolovaný text
local lastCzech = setmetatable({}, { __mode = "k" })    -- FontString -> má ten text českou diakritiku
local function CachedBubbleText(bubble)
    local fs = bubbleText[bubble]
    if fs == nil then
        local readable, found = pcall(BubbleText, bubble)
        fs = readable and found or false
        bubbleText[bubble] = fs
    end
    return fs or nil
end
local function CachedCzech(fs, text)
    if lastText[fs] ~= text then
        lastText[fs], lastCzech[fs] = text, CzechText(text)
    end
    return lastCzech[fs]
end

local seen = {}
local function RefreshBubbleFonts()
    if GetTime() > bubblesUntil and next(bubbleFonts) == nil then return end
    wipe(seen)
    local get = C_ChatBubbles and C_ChatBubbles.GetAllChatBubbles
    if ns.IsEnabled() and type(get) == "function" then
        local ok, bubbles = pcall(get, false)
        if ok and type(bubbles) == "table" then
            for _, bubble in pairs(bubbles) do
                local fs = CachedBubbleText(bubble)
                if fs and fs.GetFont and fs.GetText then
                    local read, text = pcall(fs.GetText,fs)
                    if read and type(text) == "string" and not SecretValue(text) and CachedCzech(fs, text) then
                        seen[fs] = true
                        -- The native bubble renderer may reset the font after
                        -- SetText. Check the live font, not only translated text.
                        local path = fs:GetFont()
                        local wanted = ns.UiFontPath()
                        if type(path) ~= "string" or path:lower() ~= wanted:lower() then ns.UseCzechFont(fs,"ui") end
                        bubbleFonts[fs] = true
                    end
                end
            end
        end
    end
    for fs in pairs(bubbleFonts) do
        if not seen[fs] then
            pcall(ns.RestoreFont,fs)
            bubbleFonts[fs] = nil
        end
    end
end

local caption, captionUntil
local CAPTION_FADE = .35

local function HideCaption()
    captionUntil = nil
    if caption then caption:Hide() end
end

local function CaptionEnabled()
    return SayCz() and WowfCZ_DB.npcInstanceCaptions ~= false
end

local function ShowInstanceCaption(name, text)
    local inInstance = IsInInstance and IsInInstance()
    local bubblesEnabled = (C_CVar and C_CVar.GetCVarBool) or GetCVarBool
    if not CaptionEnabled() or not inInstance
        or (bubblesEnabled and bubblesEnabled("chatBubbles") == false) then return end
    if not caption then
        caption = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        caption:SetPoint("TOP", UIParent, "TOP", 0, -108)
        caption:SetFrameStrata("HIGH")
        caption:EnableMouse(false)
        caption:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
        caption:SetBackdropColor(.02, .02, .02, .78)
        caption.name = caption:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        caption.name:SetPoint("TOP", 0, -7)
        caption.text = caption:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        caption.text:SetPoint("TOP", caption.name, "BOTTOM", 0, -4)
        caption.text:SetJustifyH("CENTER")
    end
    ns.UseCzechFont(caption.name, "ui")
    ns.UseCzechFont(caption.text, "ui")
    caption.name:SetText(name and name:gsub("|", "||") or "NPC")
    caption.text:SetText(text)
    local width = math.min(540, UIParent:GetWidth() * .8)
    if caption.text.GetUnboundedStringWidth and caption.name.GetUnboundedStringWidth then
        local textWidth = math.max(caption.text:GetUnboundedStringWidth(), caption.name:GetUnboundedStringWidth())
        width = math.min(width, math.max(140, math.ceil(textWidth) + 26))
    end
    caption.name:SetWidth(width - 26)
    caption.text:SetWidth(width - 26)
    caption:SetSize(width, math.ceil(caption.name:GetStringHeight() + caption.text:GetStringHeight()) + 19)
    local _, words = text:gsub("%S+", "")
    captionUntil = GetTime() + math.max(3.5, math.min(12, 1.5 + words * .33))
    caption:SetAlpha(1)
    caption:Show()
end

local function TryBubble(en, cz)
    local get = C_ChatBubbles and C_ChatBubbles.GetAllChatBubbles
    if not get then return false end
    local ok, bubbles = pcall(get, false)
    if not ok or type(bubbles) ~= "table" then return false end
    for _, bubble in pairs(bubbles) do
        local fs = CachedBubbleText(bubble)
        if fs and fs.GetText and fs.SetText then
            local readable, text = pcall(fs.GetText, fs)
            if readable and not SecretValue(text) and text == en then
                local function Replace()
                    ns.UseCzechFont(fs, "ui")
                    fs:SetText(cz)
                end
                if pcall(Replace) then return true end
            end
        end
    end
    return false
end

local bubbleZone = 0
local function ReplaceBubble(en, cz, name, attempt, zone)
    if not SayCz() then return end
    if zone ~= bubbleZone or TryBubble(en, cz) then return end
    if attempt < BUBBLE_TRIES then
        C_Timer.After(0.05, function() ReplaceBubble(en, cz, name, attempt + 1, zone) end)
    else
        ShowInstanceCaption(name, cz)
    end
end

----------------------------------------------------------------------
-- Důležité hlášky: přeruší hlavní čtení (Voice.StartScene), protože platí jen teď
----------------------------------------------------------------------

local RECENT_QUEST = 15  -- s po přijetí / odevzdání questu: hlášky NPC poblíž jsou nejspíš scénka k němu
local STORMWIND_CRIER = 269863
local questEventAt
local logQuests          -- questID -> true (deník), nil = přepočítat při další hlášce

local function LogQuestID(index)
    if GetQuestLogTitle then
        -- Classic vrací ID osmé, starší klienti deváté (za isDaily)
        local _, _, _, isHeader, _, _, _, eighth, ninth = GetQuestLogTitle(index)
        if isHeader then return nil end
        return type(eighth) == "number" and eighth > 0 and eighth
            or (type(ninth) == "number" and ninth > 0 and ninth) or nil
    end
    local info = C_QuestLog and C_QuestLog.GetInfo and C_QuestLog.GetInfo(index)
    return info and not info.isHeader and info.questID or nil
end

local function OnQuest(questID)
    if C_QuestLog and C_QuestLog.IsOnQuest then return C_QuestLog.IsOnQuest(questID) == true end
    if not logQuests then
        logQuests = {}
        local num = GetNumQuestLogEntries and GetNumQuestLogEntries()
            or (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries()) or 0
        for i = 1, num do
            local id = LogQuestID(i)
            if id then logQuests[id] = true end
        end
    end
    return logQuests[questID] == true
end

-- Druh důležité hlášky, nebo nil (běžná hláška počká, až dočte quest nebo kronika - a propadne):
--   "quest"     NPC zadává, přijímá nebo plní cíl questu, který má hráč v deníku (eskorta, scénka u questu)
--   "recent"    chvíli po přijetí / odevzdání questu (scénka, kterou quest spustil, i u NPC bez vazby)
--   "addressed" NPC mluví k hráči (šepot, hláška do skupiny, cíl zprávy nebo jméno hráče v textu)
local function Importance(event, npcID, msg, target)
    -- Městská hlášení tohoto hlasatele běží nezávisle na hráčově questu.
    if npcID == STORMWIND_CRIER then return nil end
    local data = WowfCZ_GreetingData and WowfCZ_GreetingData[npcID]
    if type(data) == "table" and type(data.Quests) == "table" then
        for _, questID in ipairs(data.Quests) do
            if OnQuest(questID) then return "quest" end
        end
    end
    if questEventAt and GetTime() - questEventAt <= RECENT_QUEST and event ~= "CHAT_MSG_MONSTER_EMOTE" then
        return "recent"
    end
    if event == "CHAT_MSG_MONSTER_WHISPER" or event == "CHAT_MSG_MONSTER_PARTY" then return "addressed" end
    local me = UnitName and UnitName("player")
    if type(me) ~= "string" or SecretValue(me) or me == "" then return nil end
    if type(target) == "string" and not SecretValue(target)
        and (target == me or (Ambiguate and Ambiguate(target, "none") == me)) then
        return "addressed"
    end
    if type(msg) == "string" and msg:find(me, 1, true) then return "addressed" end
    return nil
end
ns.SayImportance = Importance

-- true = přijetí / odevzdání (může spustit scénku); všechny mění obsah deníku
local QUEST_EVENTS = { QUEST_ACCEPTED = true, QUEST_TURNED_IN = true, QUEST_REMOVED = false, QUEST_LOG_UPDATE = false }

----------------------------------------------------------------------
-- Souboj s bossem: od ENCOUNTER_START do ENCOUNTER_END hra addonům skryje text i mluvčího hlášek
-- (chráněná hodnota - nejde přečíst ani porovnat; ověřeno ve Wailing Caverns 22. 11. 2026). Boss, který má
-- v datech jedinou hlášku toho druhu (bojový pokřik Fanglords), ji nejspíš právě řekl: zazní ta - jednou
-- za souboj, ať se při dalších skrytých hláškách neopakuje. Víc možných hlášek = nehádá se.
----------------------------------------------------------------------

local fight  -- { name, npcID, played } během souboje s bossem

local function NewFight(name)
    if SecretValue(name) or type(name) ~= "string" or name == "" then name = nil end
    return { name = name, npcID = name and NameNpcID(name) or nil }
end

-- Jednotka bosse (boss1-5) s čitelným GUID; bez npcID první takový boss
local function BossUnit(npcID)
    if not (UnitExists and UnitGUID) then return nil end
    for i = 1, 5 do
        local unit = "boss" .. i
        if UnitExists(unit) then
            local guid = UnitGUID(unit)
            local id = GuidNpcID(guid)
            if id and (not npcID or id == npcID) then return unit, guid, id end
        end
    end
end

-- Druh hlášky z dat (type; WowfCZ_SayTypes = data ho nesou, bez něj řečená). Starší data druh nemají:
-- "%s" je činnost, jinak nil - platí pro řečenou i zakřičenou.
local function LineType(item)
    if item.type then return item.type end
    if WowfCZ_SayTypes then return "say" end
    if type(item.en) == "string" and item.en:find("%s", 1, true) then return "emote" end
    return nil
end

local function OnlyLine(npcID, sayType)
    local data = WowfCZ_GreetingData and WowfCZ_GreetingData[npcID]
    if type(data) ~= "table" or type(data.Says) ~= "table" then return nil end
    local found
    for _, item in ipairs(data.Says) do
        local kind = LineType(item)
        if kind == sayType or (kind == nil and BUBBLE[sayType]) then
            if found then return nil end
            found = item
        end
    end
    return found
end

local function FightLine(event, msg, sender, sayType)
    local f = fight
    if not f then return Trace(event, msg, sender, nil, nil, "chráněný text") end
    if not f.npcID then f.npcID = select(3, BossUnit()) end
    local npcID = f.npcID
    if not npcID then return Trace(event, msg, sender, nil, nil, "souboj: neznámý boss") end
    if not BUBBLE[sayType] then return Trace(event, msg, sender, npcID, nil, "souboj: jen řečené a zakřičené") end
    if f.played then return Trace(event, msg, sender, npcID, nil, "souboj: hláška bosse už zazněla") end
    local item = OnlyLine(npcID, sayType)
    if not item then return Trace(event, msg, sender, npcID, nil, "souboj: hláška bosse není jednoznačná") end
    f.played = true
    local name = f.name or WowfCZ_GreetingData[npcID].Name
    if SayCz() then ShowInstanceCaption(name, ChatText(item.cz, sayType)) end
    local played = false
    if item.n and WowfCZVoice and WowfCZVoice.Say then
        local unit, guid = BossUnit(npcID)
        played = WowfCZVoice.Say(npcID, item.n, name, unit, nil,
            event == "CHAT_MSG_MONSTER_SAY" and guid or nil, guid, Importance(event, npcID))
    end
    Trace(event, msg, sender, npcID, item, played and "souboj: odhad, dabing přijat" or ("souboj: odhad, dabing odmítnut" .. Refusal()))
end

----------------------------------------------------------------------
-- Události
----------------------------------------------------------------------

-- Hra pošle stejnou zprávu každému oknu chatu - filtr ji tedy dostane víckrát; odpověď si pamatujeme.
local last = {}

local function Resolve(event, msg, sender, guid, checkVisible)
    if type(msg) ~= "string" or SecretValue(msg) or msg == "" then return nil end
    local npcID = GuidNpcID(guid)
    if not npcID and checkVisible and (guid == nil or guid == "") then
        local ambiguous
        npcID, ambiguous = VisibleNpcID(sender)
        if ambiguous then return nil end
    end
    local byName = NameNpcID(sender) or nil
    npcID = npcID or SeenNpcID(sender) or byName
    local item = Translation(npcID, msg)
    if item then return npcID, item, npcID end
    -- An alternate spawn may have a different ID, but a unique name and the
    -- exact same line. Keep the real ID for capture and use the known text.
    if byName and byName ~= npcID then return npcID, Translation(byName, msg), byName end
    return npcID
end

local function ChatFilter(_, event, msg, sender, ...)
    if not SayCz() or SecretValue(msg) or SecretValue(sender) then return false end
    local lineID, guid = select(9, ...)
    if SecretValue(lineID) then lineID = nil end
    if SecretValue(guid) then guid = nil end
    if last.msg ~= msg or last.sender ~= sender or last.guid ~= guid or last.event ~= event
        or last.lineID ~= lineID then
        local _, item = Resolve(event, msg, sender, guid, true)
        last.msg, last.sender, last.guid, last.event, last.lineID = msg, sender, guid, event, lineID
        last.cz = item and ChatText(item.cz, EVENTS[event]) or false
    end
    if last.cz then return false, last.cz, sender, ... end
    return false
end

-- Hlášku v jazyce, který postava neumí (NPC opačné frakce), hra zakóduje ("Kek mog zug!"):
-- takový text není originál, nezachytává se. Prázdný jazyk a Universal jsou čitelné vždy.
local function Garbled(language)
    if type(language) ~= "string" or SecretValue(language) or language == "" or language == "Universal" then
        return false
    end
    if not (GetNumLanguages and GetLanguageByIndex) then return false end
    for i = 1, GetNumLanguages() do
        if GetLanguageByIndex(i) == language then return false end
    end
    return true
end
ns.GarbledLanguage = Garbled

local function OnEvent(_, event, msg, sender, language, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        bubbleZone = bubbleZone + 1
        fight = nil
        HideCaption()
        return
    end
    if event == "ENCOUNTER_START" then fight = NewFight(sender) return end  -- encounterID, encounterName
    if event == "ENCOUNTER_END" then fight = nil return end
    if QUEST_EVENTS[event] ~= nil then
        logQuests = nil
        if QUEST_EVENTS[event] then questEventAt = GetTime() end
        return
    end
    local seenUnit = SEEN_EVENTS[event]
    if seenUnit then  -- paměť viděných NPC; u nameplatu je jednotka prvním argumentem
        Remember(seenUnit == true and msg or seenUnit)
        return
    end
    local guid = select(9, ...)
    if SecretValue(guid) then guid = nil end
    local sayType = EVENTS[event]
    local npcID, item, translationID = Resolve(event, msg, sender, guid, true)
    local name = type(sender) == "string" and not SecretValue(sender) and sender ~= "" and sender or nil
    if not npcID then
        if SecretValue(msg) then return FightLine(event, msg, sender, sayType) end
        -- ID nejde zjistit: hláška se uloží pod jménem a server ji přiřadí, pokud je jméno jednoznačné
        if name and type(msg) == "string" and msg ~= "" and not Garbled(language) then
            Capture(NAME_KEY .. name, name, msg, sayType)
        end
        Trace(event,msg,sender,nil,nil,"nerozpoznané NPC")
        return
    end
    local known = GuidNpcID(guid) and guid or nil
    if not Garbled(language) then Capture(npcID, name, msg, sayType, known) end
    if not item then Trace(event,msg,sender,npcID,nil,"nenalezena shoda textu"); return end
    if SayCz() and BUBBLE[sayType] then ReplaceBubble(msg, ChatText(item.cz, sayType), name, 0, bubbleZone) end
    if translationID == npcID and item.n and WowfCZVoice and WowfCZVoice.Say then
        -- vzdálenost ztiší jen řečené: zakřičené má být slyšet daleko, šeptané patří hráči
        local played = WowfCZVoice.Say(npcID, item.n, name, known and UnitFor(known) or nil, nil,
            event == "CHAT_MSG_MONSTER_SAY" and known or nil, known, Importance(event, npcID, msg, select(2, ...)))
        Trace(event,msg,sender,npcID,item,played and "dabing přijat" or ("dabing odmítnut" .. Refusal() .. (known and "" or "; GUID mluvčího hra tají")))
    else
        Trace(event,msg,sender,npcID,item,"překlad nalezen, chybí přímá vazba dabingu")
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(frame.RegisterEvent, frame, "ENCOUNTER_START")
pcall(frame.RegisterEvent, frame, "ENCOUNTER_END")
for event in pairs(EVENTS) do pcall(frame.RegisterEvent, frame, event) end
for event in pairs(SEEN_EVENTS) do pcall(frame.RegisterEvent, frame, event) end
for event in pairs(QUEST_EVENTS) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", ns.Safe("hláška NPC", OnEvent))
-- Font repair applies to Czech text already in a bubble (including player
-- speech), independently of whether NPC speech translation is enabled.
frame:SetScript("OnUpdate", ns.Safe("český font řečových bublin", function()
    if captionUntil then
        local remaining = captionUntil - GetTime()
        if remaining <= 0 or not CaptionEnabled() then HideCaption()
        elseif remaining < CAPTION_FADE then caption:SetAlpha(remaining / CAPTION_FADE) end
    end
    RefreshBubbleFonts()
end))

-- Filtr musí vrátit upravenou zprávu - ns.Safe výsledek zahodí; při chybě zpráva projde beze změny
local function Filtered(ok, ...)
    if ok then return ... end
    return false
end
local function SafeFilter(...) return Filtered(pcall(ChatFilter, ...)) end

ns.loginHooks[#ns.loginHooks + 1] = { "hlášky NPC v chatu", function()
    if not ChatFrame_AddMessageEventFilter then return end
    for event in pairs(EVENTS) do ChatFrame_AddMessageEventFilter(event, SafeFilter) end
end }
