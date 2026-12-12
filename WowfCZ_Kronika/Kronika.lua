----------------------------------------------------------------------
-- WoWF.cz – Kronika
-- Po odevzdání questu vypravěč v pár větách shrne, co hráč udělal a pro koho: kartička s textem a nahrávka
-- vypravěče (klip "<questID>-summary"). Nahrávky jsou v tomhle addonu (VoiceData.lua, generuje web) a v dalších
-- dílech WowfCZ_Kronika_2…, které ho jen doplňují. Nahrávka se zařadí do fronty dabingu
-- addonu WowfCZ, takže počká, až domluví postava - nic nemluví přes sebe.
-- Navazující questy tvoří kapitoly: při přijetí prvního questu kapitoly vypravěč přečte úvod (klip "c<id>-intro"),
-- po posledním závěr ("c<id>-outro"). Při prvním příchodu na místo s vlastním úvodem (Valley of Trials,
-- Razor Hill…) přečte úvod podoblasti ("a<AreaID>-intro"). Úvody celých lokací automaticky nečte. Při prvním
-- vstupu do dungeonu nebo raidu přečte jeho úvod - je to úvod podoblasti s klíčem 100 000 + ID mapy instance
-- (GetInstanceInfo), dungeons[ID mapy] ho najde; v deníku je u lokace se vstupem.
-- Legendy (vyprávění o dějinách světa, "l<pageid>-part1" až "-part4") se odemknou, když se o nich zmíní quest,
-- NPC nebo kniha, nebo když hráč přijde na místo, o kterém legenda je (ne při pouhém příchodu do lokace); ukáže
-- se kartička a legenda čeká v deníku (záložka Legendy). Odkrývají se po jedné a s odstupem (LEGEND_GAP), ne
-- dřív, než na ně postava má level; co se sejde naráz, počká ve frontě. Zajímavosti (zvíře, bylina, herní pojem)
-- až za příběhy a nejvýš jedna za TRIVIA_GAP. Automaticky se nečtou - bývají dlouhé
-- (až 4 minuty).
-- Vše zažité se zapisuje do deníku (/kronika nebo kniha u minimapy): lokace -> kapitoly -> příběhy.
--
-- Data: WowfCZ_KronikaData (Data/KronikaData.lua, generuje web) -
--   quests[questID] = { shrnutí ("" = zatím není), název questu, ID lokace (uiMapID), level, frakce, zadavatel },
--   zones[uiMapID] = název, chapters[id] = { název, úvod, závěr, { questID v pořadí }, frakce, ID lokace },
--   questChapter[questID] = id kapitoly, zoneIntros[uiMapID] = { název, úvod },
--   subzoneIntros[AreaID] = { uiMapID zóny, název podoblasti ve hře (GetSubZoneText), název, úvod },
--   dungeons[ID mapy instance] = klíč úvodu dungeonu v subzoneIntros (název podoblasti je u něj prázdný),
--   legends[pageid] = { název, { 4 části }, { uiMapID }, { AreaID }, { questID }, { npcID }, { ID knihy },
--     článek, ilustrace, nejnižší level, důležitost, zajímavost } (seznamy jsou spouštěče; level 0 = kdykoli,
--     důležitost 1-3 - ze spouštěčů jedné události se odkryje nejdůležitější; zajímavost 1 = zvíře, bylina,
--     herní pojem - vzácněji), legendAreas[AreaID] = { uiMapID zóny,
--     název podoblasti ve hře },
--   history[číslo] = { název, { 4 části }, { pageid legend - kapitola se odkryje s kteroukoli, prázdné = hned },
--     ilustrace } - kapitoly Dějin Azerothu ("h<číslo>-part1"…),
--   holidays[ID svátku] = { název, podtitulek, { příběh, jak se slaví, co tě čeká, slovo na závěr }, ohlášení, termín,
--     frakce, { { questID, název, frakce } }, ilustrace, opakovaná událost (1) } - záložka Svátky v deníku; vypravěč
--     ("e<ID>-story", "-celebration", "-activities", "-farewell") jen na vyžádání, krátké ohlášení ("e<ID>-announce")
--     při prvním přihlášení během svátku - jednou za termín pro celý účet (WowfCZ_KronikaDB.holidaysHeard[ID] = den
--     začátku termínu); QUIET_HOLIDAYS se neohlašují vůbec. Po přihlášení se k tomu kronika otevře na probíhajícím
--     svátku, který postava v tomhle termínu ještě neotevřela (holidayRead, volba openHolidays). Termíny počítá
--     Holidays.lua.
-- Legendy → Místa: poznatky o místech a úvody podoblastí a dungeonů, které postava slyšela (K.PlaceEntries).
-- Moduly jiných addonů: K.RegisterPanel (Book.lua) přidá dole v knize záložku, jejíž okno překryje stránky -
--   takhle se do knihy vkládá Bestiář (WowfCZ_Bestiar/Standalone.lua).
-- Deník je pro každou postavu zvlášť: WowfCZ_KronikaDB.chars[GUID postavy] (starší verze: "Realm-Jméno") =
--   quests[questID] = { t = čas odevzdání, lvl = level postavy, z = lokace, new = nepřečteno } nebo { old = true }
--     (splněno dřív, než byl addon nainstalovaný - doplní se z GetAllCompletedQuestIDs; hra tam vrací i questy
--     ostatních postav na účtu - takové dostanou alt = true a deník je ukáže jen s volbou „Příběhy jiných postav“),
--   chapters[id] = { t = začátek, done = dokončení }, zones[uiMapID] = kdy hráč úvod lokace slyšel,
--   subzones[AreaID] = kdy slyšel úvod podoblasti, legends[pageid] = kdy legendu odemkl,
--   unreadLegends[pageid] = odemčená legenda, kterou hráč ještě neotevřel, historyRead[číslo] = přečtená kapitola
--   Dějin, pendingLegends[pageid] = legenda čekající ve frontě (kdy na ni hráč narazil), legendAt = kdy se
--   naposledy ohlásila legenda, triviaAt = kdy naposledy zajímavost, legendRules = podle jakých pravidel
--   (LEGEND_RULES) má postava legendy odemčené, playedLegends[pageid] = kdy legendu doposlouchala (false =
--   označená jako nepřehraná, i když ji doposlouchala jiná postava), holidays[ID svátku] = den začátku termínu,
--   který tahle postava už slyšela (ohlášení hlídá holidaysHeard účtu),
--   holidayRead[ID svátku] = den začátku termínu, který hráč v deníku otevřel.
-- Volba „Společná kronika pro celý účet“ (accountWide): všechny postavy píšou do jednoho deníku
--   WowfCZ_KronikaDB.chars.account (stejný tvar; leží mezi deníky postav, takže se synchronizuje jako ony).
--   Při zapnutí se do něj sloučí deníky všech postav; deník postavy zůstane, jak byl, a vrátí se po vypnutí.
-- Volba „Každý příběh jen jednou na účtu“ (accountOnce): co už zná jiný deník na účtu (KnownElsewhere), vypravěč
--   znovu nečte a nehlásí, jen se to zapíše do deníku.
----------------------------------------------------------------------

local _, ns = ...
ns = ns or {}
local FONT = ns.FrizQuadrataCZ or "Interface\\AddOns\\WowfCZ_Kronika\\Fonts\\FRIZQT__.ttf"
local K = { FrizQuadrataCZ = FONT }
WowfCZKronika = K

local BOOK_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local CHAPTER_ICON = "Interface\\Icons\\INV_Misc_Book_11"
local ZONE_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local LEGEND_ICON = "Interface\\Icons\\INV_Misc_Book_06"
local DUNGEON_ICON = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01"
local HOLIDAY_ICON = "Interface\\Icons\\INV_Misc_Gift_02"
-- Svátky, které se samy neohlašují: Stranglethorn Fishing Extravaganza je každou neděli na dvě hodiny
local QUIET_HOLIDAYS = { [301] = true }
local DUNGEON_BASE = 100000 -- klíč úvodu dungeonu v subzoneIntros = DUNGEON_BASE + ID mapy instance
local PART = "summary"
local DOUBLE_EVENT = 10 -- s: QUEST_TURNED_IN i háček GetQuestReward pro tentýž quest se zapíší jednou
local TOAST_MIN = 9     -- s: jak dlouho kartička zůstane (bez myši nad ní)
-- barva druhu textu (v přehrávači dabingu, na kartičce i v deníku)
local ACCENT = { quest = { 0.86, 0.68, 1 }, chapter = { 1, 0.62, 0.35 }, zone = { 0.55, 0.85, 0.75 },
                 legend = { 1, 0.84, 0.45 }, holiday = { 1, 0.6, 0.45 } }

local DEFAULTS = { popup = false, alert = true, voice = true, minimap = true, minimapBadge = true, chapters = true, zones = true, others = false,
                   readSummaries = false, readChapterIntros = false, readChapterOutros = true,
                   readZones = false, readSubzones = true, dungeons = true, readDungeons = true,
                   legends = true, readLegends = false, holidays = true, readHolidays = true, openHolidays = true,
                   accountOnce = false, accountWide = false,
                   narrationDelay = 10, testMode = false, storyOrb = true, storyMenuSide = "right" }

local function Data()
    local d = WowfCZ_KronikaData
    if type(d) ~= "table" then
        d = {}
        WowfCZ_KronikaData = d
    end
    d.quests, d.zones = d.quests or {}, d.zones or {}
    d.chapters, d.questChapter, d.zoneIntros = d.chapters or {}, d.questChapter or {}, d.zoneIntros or {}
    d.subzoneIntros, d.dungeons = d.subzoneIntros or {}, d.dungeons or {}
    d.legends, d.legendAreas, d.history = d.legends or {}, d.legendAreas or {}, d.history or {}
    d.holidays = d.holidays or {}
    return d
end

local function Say(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100WoWF.cz – Kronika:|r " .. msg)
end

local function DB()
    WowfCZ_KronikaDB = type(WowfCZ_KronikaDB) == "table" and WowfCZ_KronikaDB or {}
    local db = WowfCZ_KronikaDB
    db.opts = type(db.opts) == "table" and db.opts or {}
    db.chars = type(db.chars) == "table" and db.chars or {}
    return db
end

function K.Opt(key)
    local v = DB().opts[key]
    if v == nil then return DEFAULTS[key] end
    return v
end

local testChar
-- Retire the local installation's old automatic demo opt-in once. Afterwards
-- /kronika demo remains an explicit, saved user choice across reloads.
if not DB().opts.demoManualOnly then
    DB().opts.testMode = false
    DB().opts.demoManualOnly = true
end
-- „Neopakovat místa známá z jiných postav“ je teď součástí volby „Každý příběh jen jednou na účtu“.
if DB().opts.skipKnownPlaces ~= nil then
    if DB().opts.accountOnce == nil then DB().opts.accountOnce = DB().opts.skipKnownPlaces end
    DB().opts.skipKnownPlaces = nil
end
local function DemoReceipts(create)
    local db = DB()
    local key = (GetRealmName() or "?") .. "-" .. (UnitName("player") or "?")
    if create then
        db.demoRead = db.demoRead or {}
        db.demoRead[key] = db.demoRead[key] or { quests = {}, intro = {}, outro = {}, subzones = {} }
        db.demoRead[key].questIntros = db.demoRead[key].questIntros or {}
        db.demoRead[key].legends = db.demoRead[key].legends or {}
    end
    return db.demoRead and db.demoRead[key]
end
function K.SetOpt(key, value)
    DB().opts[key] = value
    if key == "testMode" then testChar = nil end
    if K.OnOptionChanged then K.OnOptionChanged(key) end
end

-- Ukázkový deník žije jen v paměti; skutečný postup postavy se nemění.
local function DemoCharacter()
    local data = Data()
    local demo = { quests = {}, chapters = {}, zones = {}, subzones = {}, unreadSubzones = {}, unreadQuestIntros = {},
                   legends = {}, unreadLegends = {}, historyRead = {}, pendingLegends = {}, deferredChapters = {},
                   playedLegends = {}, holidays = {}, holidayRead = {} }
    local zones, byZone = {}, {}
    for id,ch in pairs(data.chapters) do
        local zone = ch[6] or 0
        if not byZone[zone] then
            byZone[zone] = { id = zone, chapters = {}, level = math.huge }
            zones[#zones+1] = byZone[zone]
        end
        local group = byZone[zone]
        group.chapters[#group.chapters+1] = id
        for _,q in ipairs(ch[4] or {}) do
            local level = data.quests[q] and tonumber(data.quests[q][4])
            if level and level > 0 then group.level = math.min(group.level,level) end
        end
    end
    table.sort(zones,function(a,b) return a.level == b.level and a.id < b.id or a.level < b.level end)
    local stamp, order = math.max(2,(time and time() or 1)-604800), 0
    for zi,group in ipairs(zones) do
        table.sort(group.chapters)
        -- Repeat mixed / complete / unvisited areas in level order.
        local areaState = (zi-1)%3
        group.demoState = areaState
        for ci,id in ipairs(group.chapters) do
            local quests = data.chapters[id][4] or {}
            local state = areaState == 0 and (ci-1)%3 or areaState
            order = order+1
            local started = stamp+order*120
            local count = state == 1 and #quests or state == 0 and math.min(#quests-1,math.floor(#quests/2)) or 0
            demo.chapters[id] = state == 2 and {} or { t = started }
            for i=1,math.max(0,count) do
                demo.quests[quests[i]] = { t = started+i*10, chk = true,
                    z = group.id, new = state == 0 and i == count or nil }
            end
            if state == 1 then demo.chapters[id].done = started+(#quests+1)*10 end
        end
        if areaState ~= 2 then demo.zones[group.id] = stamp end
    end
    local places = {}
    for id,s in pairs(data.subzoneIntros) do
        if demo.zones[s[1]] then
            places[s[1]] = places[s[1]] or {}
            table.insert(places[s[1]],id)
        end
    end
    for zone,ids in pairs(places) do
        table.sort(ids)
        local count = byZone[zone].demoState == 1 and #ids or math.ceil(#ids/2)
        for i=1,count do demo.subzones[ids[i]] = stamp+i*60 end
    end
    local receipts = DemoReceipts(false)
    for id,rec in pairs(demo.quests) do
        if receipts and receipts.quests[id] then rec.new = nil end
    end
    -- všechny legendy odemčené, každá druhá nepřečtená
    local legendIDs = {}
    for id in pairs(data.legends) do legendIDs[#legendIDs+1] = id end
    table.sort(legendIDs)
    for i,id in ipairs(legendIDs) do
        demo.legends[id] = stamp+i*30
        if i % 2 == 1 and not (receipts and receipts.legends and receipts.legends[id]) then demo.unreadLegends[id] = true end
    end
    return demo
end

-- GUID hráče (nil, dokud ho hra nezná, nebo když ho tají jako secret). Za sezení se nemění.
local playerGuid
local function PlayerGuid()
    if not playerGuid and UnitGUID then
        local guid = UnitGUID("player")
        if guid and not (issecretvalue and issecretvalue(guid)) then playerGuid = guid end
    end
    return playerGuid
end

local function NameKey()
    return (GetRealmName() or "?") .. "-" .. (UnitName("player") or "?")
end

-- Klíč deníku je GUID. Jméno nestačí: WoW Forever vrací z UnitName jen první část jména ("Alpik Banker"
-- i "Alpik Medded" jsou "Alpik"), takže by si postavy na jednom realmu navzájem mazaly deník.
-- Deník pod starým klíčem "Realm-Jméno" přejde na postavu se stejným GUID; deník úplně staré verze (bez GUID)
-- si vezme první postava s tím jménem a CheckIdentity ho vrátí zpátky, pokud jí nepatří.
local charKey, legacyChar
local function CharKey()
    if charKey then return charKey end
    local db, nameKey = DB(), NameKey()
    local guid = PlayerGuid()
    if not guid then return nameKey end
    local old = db.chars[nameKey]
    if type(old) == "table" and (old.guid == guid or not old.guid) and not db.chars[guid] then
        db.chars[guid] = old
        db.chars[nameKey] = nil
        if not old.guid then legacyChar = old end
    end
    charKey = guid
    return charKey
end

local CHAR_LISTS = { "quests", "chapters", "zones", "subzones", "unreadSubzones", "unreadQuestIntros", "legends",
                     "unreadLegends", "historyRead", "pendingLegends", "deferredChapters", "playedLegends",
                     "holidays", "holidayRead" }
local function Fill(c)
    for _, k in ipairs(CHAR_LISTS) do
        c[k] = type(c[k]) == "table" and c[k] or {}
    end
    return c
end

-- Deník téhle postavy - i se společnou kronikou podle něj CheckIdentity pozná, čí deník je
local function OwnChar()
    local db = DB()
    local key = CharKey()
    local c = db.chars[key]
    if type(c) ~= "table" then
        c = {}
        db.chars[key] = c
    end
    return Fill(c)
end

-- Společný deník účtu: klíč postavy je GUID ("Player-…") nebo "Realm-Jméno", s tímhle se nesrazí
local ACCOUNT = "account"

local function List(c, k) return type(c[k]) == "table" and c[k] or {} end
local function Copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end
local function Earlier(a, b)
    if type(a) ~= "number" then return b end
    if type(b) ~= "number" then return a end
    return math.min(a, b)
end

-- Přidat deník postavy do společného (deník postavy se nemění). Časy nejdřívější; přečtené nebo přehrané kdekoli
-- je přečtené / přehrané i ve společném. Questy jiných postav na účtu jsou ve společném deníku tvoje (bez alt).
local function MergeInto(acc, c)
    for id, r in pairs(List(c, "quests")) do
        if type(r) == "table" then
            local a = type(acc.quests[id]) == "table" and acc.quests[id] or {}
            if r.t then
                local new = r.new and (a.t == nil or a.new) and true or nil
                if not a.t or r.t < a.t then a.t, a.lvl, a.z = r.t, r.lvl, r.z end
                a.new = new
            end
            a.old = (not a.t and (a.old or r.old)) or nil
            a.chk = (a.chk or r.chk) or nil
            a.alt = nil
            acc.quests[id] = a
        end
    end
    for id, s in pairs(List(c, "chapters")) do
        if type(s) == "table" then
            local a = acc.chapters[id]
            if type(a) ~= "table" then
                a = Copy(s)
            else
                if s.t then
                    a.newIntro = (not a.t and s.newIntro) or (a.newIntro and s.newIntro) or nil
                    a.t = Earlier(a.t, s.t)
                end
                if type(s.done) == "number" then
                    if type(a.done) == "number" then
                        a.newOutro = (a.newOutro and s.newOutro) or nil
                        a.quiet = (a.quiet and s.quiet) or nil
                        if s.done > 1 and (a.done <= 1 or s.done < a.done) then a.done = s.done end
                    else
                        a.done, a.newOutro, a.quiet = s.done, s.newOutro, s.quiet
                    end
                end
            end
            acc.chapters[id] = a
        end
    end
    -- nepřečtená legenda jen tehdy, když ji nemá přečtenou žádný deník, který ji má
    local unread = List(c, "unreadLegends")
    for id in pairs(List(c, "legends")) do
        if acc.legends[id] == nil then
            acc.unreadLegends[id] = unread[id]
        elseif not unread[id] then
            acc.unreadLegends[id] = nil
        end
    end
    for _, k in ipairs({ "zones", "subzones", "legends", "pendingLegends" }) do
        for id, t in pairs(List(c, k)) do acc[k][id] = Earlier(acc[k][id], t) end
    end
    if c.playedHeard then -- bez playedHeard jsou zápisy přehrání ze starší verze a nic nedokazují (SyncLegends)
        for id, t in pairs(List(c, "playedLegends")) do
            if type(t) == "number" and acc.playedLegends[id] ~= false then
                acc.playedLegends[id] = Earlier(acc.playedLegends[id], t)
            end
        end
    end
    for _, k in ipairs({ "unreadQuestIntros", "unreadSubzones", "historyRead", "deferredChapters" }) do
        for id, v in pairs(List(c, k)) do
            if v then acc[k][id] = v end
        end
    end
    -- svátky: den začátku termínu, který deník slyšel / otevřel - platí ten pozdější
    for _, k in ipairs({ "holidays", "holidayRead" }) do
        for id, day in pairs(List(c, k)) do
            if type(day) == "number" and day > (tonumber(acc[k][id]) or 0) then acc[k][id] = day end
        end
    end
    for _, k in ipairs({ "legendAt", "triviaAt", "legendRules" }) do
        local v = tonumber(c[k])
        if v and v > (tonumber(acc[k]) or 0) then acc[k] = v end
    end
end

-- Sloučit deníky všech postav do společného (při zapnutí společné kroniky). Znovu zapnutá přibere, co postavy
-- mezitím zažily; co je ve společném přečtené, zůstane přečtené.
local function MergeAccount()
    local db = DB()
    local acc = type(db.chars[ACCOUNT]) == "table" and db.chars[ACCOUNT] or {}
    db.chars[ACCOUNT] = Fill(acc)
    acc.playedHeard = true
    for key, c in pairs(db.chars) do
        if key ~= ACCOUNT and type(c) == "table" then MergeInto(acc, c) end
    end
    for id, t in pairs(acc.playedLegends) do
        if t then acc.unreadLegends[id] = nil end -- přehraná = přečtená
    end
    return acc
end

local function AccountWide() return K.Opt("accountWide") and not K.Opt("testMode") end

local function Char()
    if K.Opt("testMode") then
        if not testChar then
            testChar = DemoCharacter()
        end
        return testChar
    end
    if K.Opt("accountWide") then
        local acc = DB().chars[ACCOUNT]
        return type(acc) == "table" and Fill(acc) or MergeAccount()
    end
    return OwnChar()
end

-- „Každý příběh jen jednou na účtu“ (se společnou kronikou platí vždy)
local function OnceOnAccount()
    return (K.Opt("accountOnce") or K.Opt("accountWide")) and not K.Opt("testMode")
end

-- Kdy příběh zná jiný deník na účtu (jiná postava nebo společný deník): shrnutí questu a úvod či závěr kapitoly
-- má v deníku a ne jako nové (slyšel nebo přečetl), místo slyšel, legendu doposlouchal. Tiché zápisy (kapitola
-- dokončená bez kroniky, legenda doplněná ze starších questů) se nepočítají - ty nikdo neslyšel.
local KNOWN = {
    quest = function(c, id)
        local r = List(c, "quests")[id]
        return type(r) == "table" and r.t ~= nil and not r.new
    end,
    intro = function(c, id)
        local s = List(c, "chapters")[id]
        return type(s) == "table" and s.t ~= nil and not s.quiet and not s.newIntro
    end,
    outro = function(c, id)
        local s = List(c, "chapters")[id]
        return type(s) == "table" and s.done ~= nil and not s.quiet and not s.newOutro
    end,
    place = function(c, id) return List(c, "subzones")[id] ~= nil end,
    legend = function(c, id) return type(List(c, "playedLegends")[id]) == "number" end,
}

local function KnownElsewhere(kind, id)
    if id == nil or not OnceOnAccount() then return false end
    local mine, known = Char(), KNOWN[kind]
    for _, c in pairs(DB().chars) do
        if c ~= mine and type(c) == "table" and known(c, id) then return true end
    end
    return false
end
K.KnownElsewhere = KnownElsewhere

-- 1 Aliance, 2 Horda (jako frakce v datech; 0 = obě)
local function PlayerSide()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return faction == "Alliance" and 1 or faction == "Horde" and 2 or 0
end

local function ForMe(side)
    local mine = PlayerSide()
    return not side or side == 0 or mine == 0 or side == mine
end
function K.ForMe(side) return ForMe(side) end

-- Třída / rasa postavy jako bit masky z dat (1 << (ID - 1)); 0 = nezjištěno (pak se neomezuje)
local function PlayerBit(fn)
    if not fn then return 0 end
    local id = select(3, fn("player"))
    return type(id) == "number" and id > 0 and 2 ^ (id - 1) or 0
end

local function HasBit(mask, bitValue) return math.floor(mask / bitValue) % 2 == 1 end

-- Sedí maska tříd a ras (0 = bez omezení) na tuto postavu?
local function FitsMasks(classes, races)
    local myClass, myRace = PlayerBit(UnitClass), PlayerBit(UnitRace)
    if (classes or 0) > 0 and myClass > 0 and not HasBit(classes, myClass) then return false end
    if (races or 0) > 0 and myRace > 0 and not HasBit(races, myRace) then return false end
    return true
end

----------------------------------------------------------------------
-- Texty
----------------------------------------------------------------------

-- Rod, kterým texty oslovují hráče (volba „Oslovovat mě“ ve Voice.lua); bez ní podle pohlaví postavy.
local function PlayerFemale()
    local V = WowfCZVoice
    if V and V.PlayerFemale then return V.PlayerFemale() end
    return UnitSex ~= nil and UnitSex("player") == 3
end

-- Quest introductions also contain the standard player name, class and race tokens.
local function Expand(text)
    if not text or text == "" then return nil end
    local female = PlayerFemale()
    text = text:gsub("%$[Gg]%s*([^:;]-)%s*:%s*([^;]-)%s*;", function(m, f) return female and f or m end)
    local values = {
        N = UnitName("player") or "dobrodruhu",
        C = UnitClass and UnitClass("player") or "dobrodruh",
        R = UnitRace and UnitRace("player") or "dobrodruh",
    }
    text = text:gsub("%$([NnCcRr])", function(key)
        local value = values[key:upper()]
        return key == key:lower() and value:lower() or value
    end)
    return (text:gsub("%$[Bb]", "\n"))
end
K.ExpandText = Expand

function K.Summary(questID)
    local q = Data().quests[questID]
    return q and Expand(q[1]) or nil
end

function K.QuestIntroduction(questID)
    local q = WowfCZ_QuestData and WowfCZ_QuestData[questID]
    return q and type(q.Description) == "string" and Expand(q.Description) or nil
end

function K.QuestObjective(questID)
    local q = WowfCZ_QuestData and WowfCZ_QuestData[questID]
    return q and type(q.Objective) == "string" and Expand(q.Objective) or nil
end

-- Název questu: český z WowfCZ (pokud ho hráč nechce anglicky), jinak z dat kroniky / deníku hry
function K.Title(questID)
    local q = WowfCZ_QuestData and WowfCZ_QuestData[questID]
    if q and q.Title and q.Title ~= "" and not (WowfCZ_DB and WowfCZ_DB.titleLang == "en") then
        return Expand(q.Title)
    end
    local k = Data().quests[questID]
    if k and k[2] then return k[2] end
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local title = C_QuestLog.GetTitleForQuestID(questID)
        if title and title ~= "" then return title end
    end
    return nil
end

function K.ZoneName(zoneID)
    if not zoneID or zoneID == 0 then return "Na cestách" end
    local name = Data().zones[zoneID]
    if not name and C_Map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(zoneID)
        name = info and info.name
    end
    return name or ("Oblast " .. zoneID)
end

function K.Chapter(id) return id and Data().chapters[id] or nil end

-- Dostane tahle postava quest / kapitolu (frakce, třída, rasa)? Quest, který data neznají, ano.
function K.QuestForMe(questID)
    local q = Data().quests[questID]
    return not q or (ForMe(q[5]) and FitsMasks(q[7], q[8]))
end

function K.ChapterForMe(id)
    local ch = K.Chapter(id)
    return ch ~= nil and ForMe(ch[5]) and FitsMasks(ch[7], ch[8])
end

-- Ukázat v deníku i příběhy jiných tříd a ras (nastavení „others“, výchozí vypnuto)?
local function Shown(questID) return K.Opt("testMode") or K.Opt("others") or K.QuestForMe(questID) end
local function ChapterShown(id) return K.Opt("testMode") or K.Opt("others") or K.ChapterForMe(id) end
function K.ChapterOf(questID) return Data().questChapter[questID] end
-- Splnila quest tahle postava? (alt = quest jiné postavy na účtu, který hra vrátila v seznamu splněných)
function K.Done(questID)
    local rec = Char().quests[questID]
    return type(rec) == "table" and not rec.alt
end

-- Pro deník: hotové questy, se zapnutou volbou „Příběhy jiných postav“ i questy ostatních postav na účtu
function K.DoneShown(questID)
    local rec = Char().quests[questID]
    return type(rec) == "table" and (not rec.alt or K.Opt("others"))
end

-- Lokace, kde hráč je (zóna, ne město ani jeskyně uvnitř ní) - pro questy, které data kroniky nemají
local function CurrentZone()
    if not (C_Map and C_Map.GetBestMapForUnit) then return 0 end
    local id = C_Map.GetBestMapForUnit("player")
    for _ = 1, 6 do
        local info = id and C_Map.GetMapInfo(id)
        if not info then break end
        if info.mapType and info.mapType <= 3 then return id end -- 3 = zóna, výš kontinent / svět
        id = info.parentMapID
    end
    return id or 0
end
K.CurrentZone = CurrentZone

local function DateText(t)
    return ("%d. %d. %s"):format(tonumber(date("%d", t)), tonumber(date("%m", t)), date("%Y", t))
end

local function QuestZone(questID)
    local q = Data().quests[questID]
    local rec = Char().quests[questID]
    return (q and q[3] ~= 0 and q[3]) or (type(rec) == "table" and rec.z) or 0
end

----------------------------------------------------------------------
-- Hlas vypravěče (přes frontu dabingu z WowfCZ)
----------------------------------------------------------------------

local function Voice() return WowfCZVoice end

-- Prodleva před čtením se předá dabingu, který vypravěče řadí do fronty.
function K.ApplyNarrationDelay()
    local voice = Voice()
    if voice then voice.narrationDelay = tonumber(K.Opt("narrationDelay")) or 10 end
end

local function NotifyVoice()
    local voice = Voice()
    if not voice then return end
    if voice.OnChanged then voice.OnChanged() end
    for _, fn in ipairs(voice.listeners or {}) do fn() end
end

function K.Clip(questID)
    local voice = Voice()
    return voice and voice.ClipForPart and voice.ClipForPart(questID, PART) or nil
end

function K.QuestClips(questID)
    local voice = Voice()
    local clips = {}
    local intro = voice and voice.ClipForPart and voice.ClipForPart(questID, "accept")
    if intro then clips[#clips+1] = intro end
    local ending = K.DoneShown(questID) and K.Clip(questID)
    if ending and ending ~= intro then clips[#clips+1] = ending end
    return clips
end

-- "c12" + "intro" -> "c12-intro" (nebo verze podle pohlaví "m-c12-intro", když existuje)
local function NarrationClip(key, part)
    local voice = Voice()
    return voice and voice.ClipForPart and voice.ClipForPart(key, part) or nil
end

function K.ChapterClip(id, part) return NarrationClip("c" .. id, part) end
function K.ZoneClip(zoneID) return NarrationClip("z" .. zoneID, "intro") end
function K.SubzoneClip(areaID) return NarrationClip("a" .. areaID, "intro") end
function K.IsDungeonPlace(id) return type(id) == "number" and id >= DUNGEON_BASE end
function K.Legend(id)
    if not id then return end
    local data = Data()
    return data.legends[id] or (data.loreForever and data.loreForever.entries[id])
end
function K.WorldNoteKind(id)
    local lore = Data().loreForever
    return id and lore and lore.notes and lore.notes[id]
end
local LEGEND_CATEGORY = { npc = "npc", item = "item", place = "place", zone = "place", city = "place", subzone = "place", dungeon = "place" }
-- Zdrojové názvy příběhů o postavách, které starší export nemá jako NPC nebo je Lore Forever vede jako témata.
local CHARACTER_LEGENDS = {
    Agamaggan = true, ["Anduin Lothar"] = true, ["Arthas Menethil"] = true, Cenarius = true,
    ["Earth Mother"] = true, Elune = true, ["Grommash Hellscream"] = true, ["Llane Wrynn I"] = true,
    Medivh = true, ["Mor'Ladim"] = true, ["Muradin Bronzebeard"] = true, Remulos = true,
    Sargeras = true, ["Sergra Darkthorn"] = true, ["Terenas Menethil II"] = true, ["Varian Wrynn"] = true,
}
function K.LegendCategory(id)
    local data = Data()
    local source = data.loreForever
    local kind = id and source and source.kinds and source.kinds[id] or K.WorldNoteKind(id)
    local legend = K.Legend(id)
    if kind and kind ~= "topic" then return LEGEND_CATEGORY[kind] or "topic" end
    if legend and (CHARACTER_LEGENDS[legend[8]] or (legend[14] and legend[14][1])) then return "npc" end
    return "topic"
end
-- Nahrávky legendy v pořadí částí (chybějící část se přeskočí)
function K.LegendClips(id)
    local clips = {}
    local legend = K.Legend(id)
    if legend and legend[15] == "enUS" then return clips end
    for n = 1, #((legend and legend[2]) or {}) do
        local clip = NarrationClip("l" .. id, "part" .. n)
        if clip then clips[#clips + 1] = clip end
    end
    return clips
end

function K.History(n) return n and Data().history[n] or nil end
function K.HistoryClips(n)
    local clips = {}
    for i = 1, #((K.History(n) or {})[2] or {}) do
        local clip = NarrationClip("h" .. n, "part" .. i)
        if clip then clips[#clips + 1] = clip end
    end
    return clips
end

-- Klip kapitoly / lokace / podoblasti / legendy / Dějin / svátku: "c12-intro", "f-c12-outro", "z1411-intro",
-- "a363-intro", "l51367-part2", "h3-part1", "e141-story" -> "c", 12, "intro"
local function ParseNarration(clip)
    if not clip then return nil end
    local kind, id, part = clip:match("^([czalhe])(%d+)%-(%w+)$")
    if not kind then kind, id, part = clip:match("^[mf]%-([czalhe])(%d+)%-(%w+)$") end
    return kind, tonumber(id), part
end

-- Je to vypravěč kroniky (shrnutí, kapitola, lokace)? Ten dává přednost postavám.
local function IsNarration(clip)
    if type(clip) == "string" and clip:sub(1,3) == "kr:" then return true end
    local voice = Voice()
    local _, part = voice.Parse(clip)
    return part == PART or ParseNarration(clip) ~= nil
end

-- Zařadit nahrávku vypravěče až za to, co právě mluví a čeká (NPC dořekne odevzdání)
function K.CanRead(clip, manual)
    if not clip or not K.Opt("voice") then return false end
    if manual then return true end -- výslovný klik v deníku obchází automatické čtení kategorií
    local base = clip:gsub("^[mf]%-", "")
    if base:match("^%d+%-summary$") then return K.Opt("readSummaries") end
    local kind, id, part = ParseNarration(clip)
    if kind == "c" then return K.Opt(part == "outro" and "readChapterOutros" or "readChapterIntros") end
    if kind == "z" then return K.Opt("readZones") end
    if kind == "a" then return K.Opt(K.IsDungeonPlace(id) and "readDungeons" or "readSubzones") end
    if kind == "l" then return K.Opt("readLegends") end
    if kind == "h" then return false end -- Dějiny jen na vyžádání z deníku
    if kind == "e" then return part == "announce" and K.Opt("readHolidays") or false end -- svátek: sám jen ohlášení
    return true
end

function K.QueueClip(clip, manual)
    local voice = Voice()
    if not (K.CanRead(clip, manual) and voice and voice.Enabled()) then return false end
    if manual and voice.QueueClips then return voice.QueueClips({ clip }) end
    if voice.QueueNarration then return voice.QueueNarration(clip) end
    if not voice.IsPlaying() and #voice.queue == 0 then
        return voice.Play(clip, true, false)
    end
    if voice.current == clip then return true end
    for _, queued in ipairs(voice.queue) do
        if queued == clip then return true end
    end
    table.insert(voice.queue, clip)
    NotifyVoice()
    return true
end

function K.ReadClips(clips, title)
    local voice = Voice()
    if not voice then return false, "Přehrávač dabingu není načtený." end
    if not K.Opt("voice") then return false, "Předčítání kroniky je vypnuté v nastavení kroniky." end
    if voice.Enabled and not voice.Enabled() then return false, "Dabing je vypnutý v nastavení WoWF.cz." end
    local readable = {}
    for _, clip in ipairs(clips or {}) do
        if K.CanRead(clip, true) then readable[#readable + 1] = clip end
    end
    if #readable == 0 then return false, "Pro tento příběh není dostupná nahrávka." end
    -- Zařadit za to, co už hraje nebo čeká; starší dabing umí jen přehrát hned.
    if voice.QueueChronicle then
        local queued = voice.QueueChronicle(readable, title)
        return queued, not queued and "Nahrávku se nepodařilo zařadit do přehrávače." or nil
    end
    if voice.QueueClips then
        local queued = voice.QueueClips(readable)
        return queued, not queued and "Nahrávku se nepodařilo zařadit do přehrávače." or nil
    end
    if voice.ShowPlayer then voice.ShowPlayer() end
    if not voice.Play(readable[1], true, false) then return false end
    for i = 2, #readable do K.QueueClip(readable[i], true) end
    return true
end

-- Hráč otevřel další quest dřív, než vypravěč přišel na řadu: vypravěč počká i na tohle NPC
local function YieldToNpc()
    local voice = Voice()
    if not voice then return end
    if voice.DeferNarration then
        voice.DeferNarration()
        if not voice.IsPlaying() then voice.PlayNext() end
        return
    end
    local moved = {}
    for i = #voice.queue, 1, -1 do
        if IsNarration(voice.queue[i]) then table.insert(moved, 1, table.remove(voice.queue, i)) end
    end
    if #moved == 0 then return end
    for _, clip in ipairs(moved) do table.insert(voice.queue, clip) end
    NotifyVoice()
end

-- Okno přehrávače dabingu: nápis, barva, ikona a titulky pro shrnutí, kapitoly a lokace
local function ExtendPlayer()
    local voice = Voice()
    if not voice then return end
    voice.ChronicleClipFinished = function(clip) K.MarkClipRead(clip) end
    local looks = {
        [PART] = { "kronika", "KRONIKA", ACCENT.quest, BOOK_ICON },
        chapter = { "kapitola", "KAPITOLA", ACCENT.chapter, CHAPTER_ICON },
        zone = { "oblast", "OBLAST", ACCENT.zone, ZONE_ICON },
        legend = { "legenda", "LEGENDA", ACCENT.legend, LEGEND_ICON },
        history = { "dějiny", "DĚJINY AZEROTHU", ACCENT.legend, LEGEND_ICON },
        holiday = { "svátek", "SVÁTEK", ACCENT.holiday, HOLIDAY_ICON },
    }
    for part, look in pairs(looks) do
        if voice.PART then voice.PART[part] = look[1] end
        if voice.PART_UPPER then voice.PART_UPPER[part] = look[2] end
        if voice.ACCENT then voice.ACCENT[part] = look[3] end
        if voice.ICON then voice.ICON[part] = look[4] end
    end
    local textFor = voice.TextFor
    voice.TextFor = function(questID, part)
        if part == PART then return K.Summary(questID) end
        return textFor and textFor(questID, part) or nil
    end
    -- popis klipů, které nepatří questu (Voice.lua je volá z Describe)
    voice.ClipInfo = function(clip)
        local kind, id, part = ParseNarration(clip)
        if kind == "c" then
            local ch = K.Chapter(id)
            if not ch then return nil end
            return { part = "chapter", title = ch[1], text = Expand(part == "outro" and ch[3] or ch[2]) }
        elseif kind == "z" then
            local intro = Data().zoneIntros[id]
            return { part = "zone", title = intro and intro[1] or K.ZoneName(id), text = intro and Expand(intro[2]) }
        elseif kind == "a" then
            local intro = Data().subzoneIntros[id]
            if not intro then return nil end
            return { part = "zone", title = intro[3] or intro[2], text = Expand(intro[4]) }
        elseif kind == "l" then
            local legend = K.Legend(id)
            local n = tonumber((part or ""):match("^part(%d+)$"))
            if not legend or not n then return nil end
            return { part = "legend", title = legend[1], text = Expand(legend[2][n]) }
        elseif kind == "h" then
            local chapter = K.History(id)
            local n = tonumber((part or ""):match("^part(%d+)$"))
            if not chapter or not n then return nil end
            return { part = "history", title = chapter[1], text = Expand(chapter[2][n]) }
        elseif kind == "e" then
            local holiday = K.Holiday and K.Holiday(id)
            if not holiday then return nil end
            return { part = "holiday", title = holiday[1], text = Expand(K.HolidayText(id, part)) }
        end
        return nil
    end
end

----------------------------------------------------------------------
-- Zápis do deníku
----------------------------------------------------------------------

local Toast, Journal, Alert -- níže

function K.Changed()
    if Journal and Journal.frame and Journal.frame:IsShown() then Journal.Refresh() end
    if K.UpdateMinimap then K.UpdateMinimap() end
    if K.UpdateNpcOrb then K.UpdateNpcOrb() end
end

-- Po přihlášení mají přednost okna WowfCZ (průvodce nastavením, novinky): ohlášení kroniky (kartička,
-- upozornění i hlas vypravěče) do té doby počkají a potom přijdou postupně, v pořadí, v jakém vznikla.
local held, heldPoll, heldQuiet = {}, false, 0
local HELD_QUIET = 2 -- s: po zavření oken chvíli počkat, ať se ohlášení nevyřítí hned za nimi

local function StartupBusy()
    local busy = WowfCZ and WowfCZ.StartupBusy
    if type(busy) ~= "function" then return false end
    local ok, result = pcall(busy)
    return ok and result and true or false
end

local function ReleaseHeld()
    heldPoll = false
    if StartupBusy() then heldQuiet = 0
    else heldQuiet = heldQuiet + 1 end
    if heldQuiet < HELD_QUIET then
        heldPoll = true
        C_Timer.After(1, ReleaseHeld)
        return
    end
    heldQuiet = 0
    local due = held
    held = {}
    for _, entry in ipairs(due) do entry.fn(unpack(entry.args, 1, entry.n)) end
end

-- true = ohlášení se odložilo (fn s argumenty se zavolá, až okna WowfCZ zmizí)
local function Held(fn, ...)
    if #held == 0 and not StartupBusy() then return false end
    held[#held + 1] = { fn = fn, args = { ... }, n = select("#", ...) }
    if not heldPoll then
        heldPoll, heldQuiet = true, 0
        C_Timer.After(1, ReleaseHeld)
    end
    return true
end

-- Kartička + nahrávka vypravěče (clip může chybět - pak jen kartička)
local function Narrate(card, clip)
    if Held(Narrate, card, clip) then return end
    local speaking = K.CanRead(clip) and K.QueueClip(clip) or false
    card.clip = speaking and clip or nil
    if not speaking and K.Opt("popup") then
        Toast.Show(card)
    else
        Alert.FromCard(card) -- kartičku s celým textem nahrazuje krátké upozornění uprostřed obrazovky
    end
end

function K.Announce(questID)
    if not K.Summary(questID) then return end
    Narrate({ label = "KRONIKA", icon = BOOK_ICON, title = K.Title(questID) or ("Quest #" .. questID),
              body = K.Summary(questID), open = { quest = questID } }, K.Clip(questID))
end

-- Ohlášení svátku: kartička (a krátké slovo vypravěče), kliknutím se otevře svátek v deníku
function K.AnnounceHoliday(id)
    local holiday = K.Holiday and K.Holiday(id)
    if not holiday then return end
    local status = K.HolidayStatus(id)
    local body = Expand(holiday[4]) or Expand(holiday[2]) or ""
    local when = status and K.HolidayWhen(status) or nil
    if when then body = body ~= "" and (body .. "\n\n" .. when) or when end
    Narrate({ label = holiday[9] == 1 and "UDÁLOST" or "SVÁTEK", icon = HOLIDAY_ICON, title = holiday[1], body = body,
              open = { holiday = id } }, K.HolidayClip(id, "announce"))
end

-- Probíhající svátky (jen pro frakci postavy), které se v aktuálním termínu na tomhle účtu ještě neohlásily:
-- jednou za termín, ne po každém přihlášení ani na každé postavě znovu
function K.CheckHolidays()
    if not (K.Opt("holidays") and K.HolidayEntries) then return end
    if K.HolidayCalendarScan then K.HolidayCalendarScan() end -- přesný termín z kalendáře hry
    local db = DB()
    db.holidaysHeard = type(db.holidaysHeard) == "table" and db.holidaysHeard or {}
    local heard, seen = db.holidaysHeard, Char().holidays -- seen: postava to slyšela ještě před společným záznamem
    for _, entry in ipairs(K.HolidayEntries()) do
        local status, id = entry.status, entry.id
        if status and status.active and not QUIET_HOLIDAYS[id] and heard[id] ~= status.key and seen[id] ~= status.key then
            heard[id], seen[id] = status.key, status.key
            K.AnnounceHoliday(id)
        end
    end
end

-- Probíhající svátek, který hráč v tomhle termínu v deníku ještě neotevřel
function K.HolidayUnread(id)
    local status = K.HolidayStatus and K.HolidayStatus(id)
    return (status and status.active and Char().holidayRead[id] ~= status.key) and true or false
end

-- Úvod kapitoly: při přijetí jejího prvního questu (jen když z ní hráč ještě nic nezažil)
function K.StartChapter(questID)
    local id = K.ChapterOf(questID)
    local ch = K.Chapter(id)
    local chapters = Char().chapters
    if not ch or not K.ChapterForMe(id) or chapters[id] then return end
    local first
    local fresh = true
    for _, q in ipairs(ch[4] or {}) do
        if not first and K.QuestForMe(q) then first = q end
        if K.Done(q) then fresh = false end
    end
    -- úvod, který zná jiná postava na účtu, se jen zapíše jako přečtený
    fresh = fresh and questID == first and not KnownElsewhere("intro", id)
    chapters[id] = { t = time(), newIntro = fresh and Expand(ch[2]) and true or nil }
    if fresh and not K.ChapterDeferred(id) and K.Opt("chapters") and Expand(ch[2]) then
        Narrate({ label = "NOVÁ KAPITOLA", icon = CHAPTER_ICON, title = ch[1], body = Expand(ch[2]),
                  open = { chapter = id } }, K.ChapterClip(id, "intro"))
    end
    K.Changed()
end

function K.QuestAccepted(questID)
    K.UnlockLegends("questStarts", questID)
    local id = K.ChapterOf(questID)
    if not K.Chapter(id) or not K.QuestForMe(questID) then return end
    -- Accepted quests are not completed journal records yet. Track their unread
    -- introductions separately instead of manufacturing a completion record.
    Char().unreadQuestIntros[questID] = true
    K.StartChapter(questID)
    K.Changed()
end

-- Je kapitola u konce? Hotové jsou všechny questy dostupné postavě podle rasy, třídy a frakce.
-- Pozná to i ze starších questů (old - splněné dřív, než je
-- kronika zapsala), nejen z odevzdání naživo. Vrací (hotovo?, kdy - nil, když čas není známý).
function K.ChapterFinished(id)
    local st = Char().chapters[id]
    if K.Opt("testMode") then return st and st.done and true or false, st and st.done or nil end
    if type(st) == "table" and st.done then
        return true, type(st.done) == "number" and st.done > 1 and st.done or nil
    end
    local ch = K.Chapter(id)
    local quests = {}
    for _, q in ipairs(ch and ch[4] or {}) do -- jen questy, které tahle postava může dostat (ne třídní cizích tříd)
        if K.QuestForMe(q) then quests[#quests + 1] = q end
    end
    if #quests == 0 then return false end
    local all, last = true, 0
    for _, q in ipairs(quests) do
        local rec = Char().quests[q]
        if type(rec) ~= "table" or rec.alt then
            all = false
        elseif rec.t and rec.t > last then
            last = rec.t
        end
    end
    if all then return true, last > 0 and last or nil end
    return false
end

local function HasQuestLog()
    return (C_QuestLog and (C_QuestLog.IsOnQuest or C_QuestLog.GetLogIndexForQuestID)) or GetQuestLogIndexByID
end

function K.QuestInLog(id)
    if C_QuestLog and C_QuestLog.IsOnQuest then return C_QuestLog.IsOnQuest(id) and true or false end
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        return (C_QuestLog.GetLogIndexForQuestID(id) or 0) > 0
    end
    return (GetQuestLogIndexByID and GetQuestLogIndexByID(id) or 0) > 0
end

function K.ChapterStarted(id)
    local st = Char().chapters[id]
    if st and (st.t or st.done) then return true end
    for _,q in ipairs((K.Chapter(id) or {})[4] or {}) do
        if K.DoneShown(q) or K.QuestInLog(q) then return true end
    end
    return false
end

function K.ChapterDeferred(id)
    return id ~= nil and Char().deferredChapters[id] == true
end

function K.SetChapterDeferred(id, deferred)
    if not K.Chapter(id) then return false end
    local chapters = Char().deferredChapters
    if deferred then
        if not K.ChapterStarted(id) or K.ChapterFinished(id) then return false end
        chapters[id] = true
    else
        chapters[id] = nil
    end
    K.Changed()
    return true
end

local function StaleStart(ch)
    for _, q in ipairs(ch[4] or {}) do
        if K.DoneShown(q) or (K.QuestForMe(q) and K.QuestInLog(q)) then return false end
    end
    return true
end

local function ClearStaleStart(char, id)
    local ch, st = K.Chapter(id), char.chapters[id]
    if ch and type(st) == "table" and not st.done and StaleStart(ch) then
        char.chapters[id] = nil
        return true
    end
end

-- Zahození i odevzdání vyvolají QUEST_REMOVED. Po změně deníku zůstane jen skutečný postup.
local function QuestRemoved(questID)
    if K.Opt("testMode") or (HasQuestLog() and K.QuestInLog(questID)) then return end
    local char, id = Char(), K.ChapterOf(questID)
    char.unreadQuestIntros[questID] = nil
    if id then
        -- společný deník: kapitolu mohla začít jiná postava, deník úkolů téhle postavy o ní nic neříká
        if HasQuestLog() and not AccountWide() then ClearStaleStart(char, id) end
        K.Changed()
    end
end

-- Už dokončené kapitoly zapsat potichu. done = 1: čas dokončení není známý.
function K.SyncChapters()
    local char = Char()
    local chapters = char.chapters
    -- Společný deník podle deníku úkolů jedné postavy nečistit: rozehrané kapitoly a nepřečtené úvody questů
    -- můžou patřit jiné postavě. Tiché dokončení se přepočítá jen u kapitol pro tuto postavu (ostatní zůstanou).
    local shared = AccountWide()
    local logReady = HasQuestLog() and not K.Opt("testMode") and not shared
    local changed = false
    for id, ch in pairs(Data().chapters) do
        local st = chapters[id]
        if type(st) == "table" and st.quiet and (not shared or K.ChapterForMe(id)) then
            -- tiché dokončení přepočítat: mohlo stát na questech jiné postavy
            chapters[id], st = nil, nil
        elseif logReady and ClearStaleStart(char, id) then
            st = nil
            changed = true
        end
        if K.ChapterForMe(id) and not (type(st) == "table" and st.done) then
            local done, when = K.ChapterFinished(id)
            if done then
                chapters[id] = { t = type(st) == "table" and st.t or when, done = when or 1, quiet = true }
            end
        end
    end
    if logReady then
        for id in pairs(char.unreadQuestIntros) do
            if not K.QuestInLog(id) then
                char.unreadQuestIntros[id] = nil
                changed = true
            end
        end
    end
    return changed
end

-- Po odevzdání: je kapitola u konce (všechny dostupné questy jsou hotové)?
local function FinishChapter(questID)
    local id = K.ChapterOf(questID)
    local ch = K.Chapter(id)
    if not ch or not K.ChapterForMe(id) then return end
    local chapters = Char().chapters
    local st = chapters[id] or { t = time() }
    chapters[id] = st
    if st.done then return end
    if not K.ChapterFinished(id) then return end
    st.done = time()
    local known = KnownElsewhere("outro", id)
    st.newOutro = not known and Expand(ch[3]) and true or nil
    if not known and not K.ChapterDeferred(id) and K.Opt("chapters") and Expand(ch[3]) then
        Narrate({ label = "KAPITOLA DOKONČENA", icon = CHAPTER_ICON, title = ch[1], body = Expand(ch[3]),
                  open = { chapter = id } }, K.ChapterClip(id, "outro"))
    end
end

-- Quest odevzdán: zapsat a (je-li shrnutí) ukázat kartičku a pustit vypravěče; případně konec kapitoly
function K.Record(questID)
    if not questID or questID <= 0 then return end
    local quests = Char().quests
    local rec, now = quests[questID], time()
    if type(rec) == "table" and rec.t and now - rec.t < DOUBLE_EVENT then return end
    local q = Data().quests[questID]
    local zone = q and q[3] ~= 0 and q[3] or CurrentZone()
    -- shrnutí, které zná jiná postava na účtu, se jen zapíše jako přečtené
    local known = KnownElsewhere("quest", questID)
    quests[questID] = { t = now, lvl = UnitLevel("player"), z = zone,
                        new = not known and K.Summary(questID) and true or nil }
    if not known and not K.ChapterDeferred(K.ChapterOf(questID)) then K.Announce(questID) end
    FinishChapter(questID)
    if K.UnlockLegends("quests", questID) == 0 then K.ReleaseLegend() end -- jinak legenda čekající ve frontě
    K.Changed()
end

-- Úvod podoblasti při prvním příchodu (ne v boji ani během videa - počká na jejich konec, ne v instanci)
local zoneWaiting = false
-- Za letu (taxi) se místa nečtou: přelétnutá podoblast by se zapsala jako slyšená a při skutečném příchodu by
-- už mlčela. Po přistání (PLAYER_CONTROL_GAINED) se vyhodnotí jen místo, kde hráč je.
local taxiWaiting = false
local function OnTaxi() return UnitOnTaxi and UnitOnTaxi("player") and true or false end
local taxiPoll = false
-- Pojistka k PLAYER_CONTROL_GAINED (může přijít dřív, než hra let ukončí): za letu jednou za 5 s.
local function WatchLanding()
    if taxiPoll then return end
    taxiPoll = true
    C_Timer.After(5, function()
        taxiPoll = false
        if not taxiWaiting then return end
        if OnTaxi() then
            WatchLanding()
        else
            taxiWaiting = false
            K.CheckZone()
        end
    end)
end
local identityPending = false -- deník bez GUID čeká na seznam splněných questů (úvody lokací zatím ne)
local inCinematic = false -- CINEMATIC_START/STOP; InCinematic() nemusí být v každém klientu
local cinematicSince -- kdy začalo čekání na konec videa
local cinematicPoll = false -- naplánovaná další kontrola
local CINEMATIC_MAX = 300 -- s: déle na video nečekat (pojistka, kdyby hra konec neohlásila)

-- Běží video? Událost CINEMATIC_STOP nemusí přijít (nebo přijde dřív, než InCinematic() zhasne),
-- proto se během videa kontroluje znovu každé 2 s.
local function WaitForCinematic()
    local dubbing = WowfCZIntro and WowfCZIntro.IsPlaying and WowfCZIntro.IsPlaying() -- český dabing videa
    if not (inCinematic or dubbing or (InCinematic and InCinematic())) then
        cinematicSince = nil
        return false
    end
    cinematicSince = cinematicSince or GetTime()
    if GetTime() - cinematicSince > CINEMATIC_MAX then return false end
    if not cinematicPoll then
        cinematicPoll = true
        C_Timer.After(2, function()
            cinematicPoll = false
            K.CheckZone()
        end)
    end
    return true
end

-- Svátek, který v tomhle termínu otevřel jiný deník na účtu (jen s „Každý příběh jen jednou na účtu“)
local function HolidayReadElsewhere(id, key)
    if not OnceOnAccount() then return false end
    local mine = Char()
    for _, c in pairs(DB().chars) do
        if c ~= mine and type(c) == "table" and List(c, "holidayRead")[id] == key then return true end
    end
    return false
end

-- Kronika se teď nemá sama otevírat: boj, video, český dabing videa, průvodce prvním spuštěním, skryté rozhraní
local function HolidayOpenBlocked()
    local onboarding = WowfCZOnboarding
    return (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player"))
        or inCinematic or (InCinematic and InCinematic()) or (MovieFrame and MovieFrame:IsShown())
        or (WowfCZIntro and WowfCZIntro.IsPlaying and WowfCZIntro.IsPlaying())
        or (onboarding and onboarding.Active and onboarding.Active())
        or (UIParent and not UIParent:IsShown()) or false
end

local HOLIDAY_OPEN_WAIT, HOLIDAY_OPEN_TRIES = 3, 60 -- s, pokusů: déle než 3 minuty po přihlášení nečekat
local holidayOpenTries = 0

-- Po přihlášení: probíhající svátek, který hráč v tomhle termínu ještě neotevřel, otevře kroniku na své stránce
-- (otevřením se přečte, takže jednou za termín). Rybářská soutěž ne (je každou neděli). Víc takových svátků =
-- otevře se ten, který probíhá nejdéle, další při příštím přihlášení.
function K.OpenHolidayToRead(retry)
    if not retry then holidayOpenTries = 0 end
    if not (K.Opt("holidays") and K.Opt("openHolidays") and K.HolidayEntries) then return end
    local open
    for _, entry in ipairs(K.HolidayEntries()) do
        local status, id = entry.status, entry.id
        if status and status.active and not QUIET_HOLIDAYS[id] and K.HolidayUnread(id)
            and not HolidayReadElsewhere(id, status.key) then
            open = id
            break
        end
    end
    if not open then return end
    if HolidayOpenBlocked() then
        holidayOpenTries = holidayOpenTries + 1
        if holidayOpenTries < HOLIDAY_OPEN_TRIES then
            C_Timer.After(HOLIDAY_OPEN_WAIT, function() K.OpenHolidayToRead(true) end)
        end
        return
    end
    Journal.Open({ holiday = open })
end

-- Podoblast s úvodem, ve které hráč je (podle názvu z GetSubZoneText v rámci zóny) - AreaID, nebo nil
local subzoneIndex -- [uiMapID][název] = AreaID
function K.CurrentSubzone(zone)
    if not subzoneIndex then
        subzoneIndex = {}
        for id, s in pairs(Data().subzoneIntros) do
            subzoneIndex[s[1]] = subzoneIndex[s[1]] or {}
            subzoneIndex[s[1]][s[2]] = id
        end
    end
    local name = GetSubZoneText and GetSubZoneText()
    return name and name ~= "" and subzoneIndex[zone] and subzoneIndex[zone][name] or nil
end

-- Úvody podoblastí zóny, které hráč už slyšel (pro deník), v pořadí, jak je slyšel
function K.HeardSubzones(zone)
    local out, heard = {}, Char().subzones
    for id, s in pairs(Data().subzoneIntros) do
        if s[1] == zone and heard[id] then out[#out + 1] = id end
    end
    table.sort(out, function(a, b) return heard[a] < heard[b] end)
    return out
end

-- Místa v deníku (Legendy → Místa): podoblasti a dungeony s úvodem, který postava slyšela (klíč ze subzoneIntros)
function K.Place(id) return id and Data().subzoneIntros[id] or nil end
function K.PlaceName(id)
    local place = K.Place(id)
    if not place then return "" end
    return place[3] and place[3] ~= "" and place[3] or place[2] or ""
end
function K.PlaceHeard(id)
    local place = K.Place(id)
    return place and place[4] and place[4] ~= "" and Char().subzones[id] and true or false
end
function K.PlaceEntries()
    local out, char = {}, Char()
    for id, t in pairs(char.subzones) do
        if K.PlaceHeard(id) then
            local place = K.Place(id)
            out[#out + 1] = { id = id, t = type(t) == "number" and t or 0, title = K.PlaceName(id), zone = place[1],
                              dungeon = K.IsDungeonPlace(id), unread = char.unreadSubzones[id] and true or false }
        end
    end
    table.sort(out, function(a, b)
        if a.t ~= b.t then return a.t > b.t end
        return a.id < b.id
    end)
    return out
end

-- Automaticky číst jen podoblasti, bez náhradního úvodu celé lokace.
function K.CheckZone()
    -- Demo discoveries are rebuilt in memory after every reload. They must not
    -- trigger live arrival narration or treat the preview as real exploration.
    if K.Opt("testMode") then return end
    if identityPending then return end
    -- let: ani úvody míst, ani legendy podle přelétaných míst (odemkly by se místa, kde hráč nebyl)
    if OnTaxi() then
        taxiWaiting = true
        WatchLanding()
        return
    end
    K.CheckLegendPlace()
    K.ReleaseLegend() -- legenda čekající ve frontě, když od minulé uplynul odstup
    if IsInInstance and IsInInstance() then return K.CheckDungeon() end
    if not K.Opt("zones") then return end
    local zone = CurrentZone()
    local sub = K.CurrentSubzone(zone)
    if not sub then return end
    K.HearPlace(sub)
end

-- Dungeon / raid, ve kterém hráč je: klíč jeho úvodu v subzoneIntros, nebo nil (bojiště, aréna, instance bez úvodu)
function K.CurrentDungeon()
    if not GetInstanceInfo then return nil end
    local _, kind, _, _, _, _, _, mapID = GetInstanceInfo()
    if kind == "pvp" or kind == "arena" or kind == "none" or type(mapID) ~= "number" then return nil end
    return Data().dungeons[mapID]
end

-- Vstup do instance: legendy o ní (spouštěč "areas" s jejím klíčem) a při prvním vstupu její úvod
function K.CheckDungeon()
    local key = K.CurrentDungeon()
    if not key then return end
    K.UnlockLegends("areas", key)
    if K.Opt("dungeons") then K.HearPlace(key) end
end

-- Úvod místa (podoblasti nebo dungeonu), pokud ho postava ještě neslyšela
function K.HearPlace(sub)
    local intro = Data().subzoneIntros[sub]
    local char = Char()
    local heard = char.subzones
    if not intro or heard[sub] then return end
    -- Místo zná jiná postava: znovu se nečte, jen se zapíše do deníku (přehrát jde ručně z deníku).
    if KnownElsewhere("place", sub) then
        heard[sub] = time()
        K.Changed()
        return
    end
    if WaitForCinematic() then return end
    if (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) then
        zoneWaiting = true
        return
    end
    zoneWaiting = false
    heard[sub] = time()
    local dungeon = K.IsDungeonPlace(sub)
    Narrate({ label = dungeon and "DUNGEON" or "MÍSTO", icon = dungeon and DUNGEON_ICON or ZONE_ICON,
              title = intro[3] or intro[2], body = Expand(intro[4]), open = { zone = intro[1] } }, K.SubzoneClip(sub))
    K.Changed()
end

----------------------------------------------------------------------
-- Legendy: odemknou se tím, co hráč zažije (lokace, místo, quest, NPC, kniha)
----------------------------------------------------------------------

local LEGEND_KEYS = { "zones", "areas", "quests", "npcs", "books" } -- pořadí seznamů v datech (legends[id][3..7])
-- Quest, NPC nebo kniha, které zmiňují víc legend, jsou obecný text (hostinský, kronika světa…): neodemknou nic -
-- hráč by dostal desítky legend, které s tím, co právě dělá, nesouvisí.
local LEGEND_NOISY = 4
local LEGEND_GAP = 300 -- s: nejméně mezi dvěma ohlášenými legendami (místo, o kterém legenda je, čekat nemusí)
local LEGEND_QUEUE = 5 -- nejvýš legend ve frontě; méně důležité vypadnou (hráč na ně narazí znovu)
local TRIVIA_GAP = 1200 -- s: nejméně mezi dvěma zajímavostmi (zvíře, bylina, herní pojem - legends[id][12])
local legendIndex -- [druh][ID] = { pageid, … }
local legendSpread -- [pageid] = kolik spouštěčů legenda má (méně = užší, víc souvisí s tím, co je spustilo)
local function LegendIndex()
    if not legendIndex then
        legendIndex, legendSpread = { npcSubjects = {}, questStarts = {} }, {}
        for _, key in ipairs(LEGEND_KEYS) do legendIndex[key] = {} end
        local data = Data()
        for id, legend in pairs(data.legends) do
            legendSpread[id] = 0
            for i, key in ipairs(LEGEND_KEYS) do
                -- Přímé poznatky postav se odkrývají přes vlastní vazbu na postavu.
                if not K.WorldNoteKind(id) and (key ~= "npcs" or not (legend[13] and legend[13][1])) then
                    for _, ref in ipairs(legend[i + 2] or {}) do
                        local list = legendIndex[key][ref] or {}
                        legendIndex[key][ref] = list
                        list[#list + 1] = id
                        legendSpread[id] = legendSpread[id] + 1
                    end
                end
            end
            if not K.WorldNoteKind(id) then
                local starts = data.legendQuestStarts
                local refs = starts and starts[id] or not starts and legend[5]
                for _, ref in ipairs(refs or {}) do
                    local list = legendIndex.questStarts[ref] or {}
                    legendIndex.questStarts[ref] = list
                    list[#list + 1] = id
                end
            end
            for _, ref in ipairs(legend[14] or {}) do
                local list = legendIndex.npcSubjects[ref] or {}
                legendIndex.npcSubjects[ref] = list
                list[#list + 1] = id
            end
        end
    end
    return legendIndex
end

local function IsTrivia(id)
    local legend = K.Legend(id)
    return legend and legend[12] == 1 or false
end

-- Která legenda má přednost: příběh před zajímavostí, pak důležitější (legends[id][11]), pak užší (méně
-- spouštěčů), pak nižší ID
local function LegendBefore(a, b)
    local ta, tb = IsTrivia(a), IsTrivia(b)
    if ta ~= tb then return tb end
    local la, lb = K.Legend(a), K.Legend(b)
    local pa, pb = tonumber(la and la[11]) or 0, tonumber(lb and lb[11]) or 0
    if pa ~= pb then return pa > pb end
    LegendIndex()
    local sa, sb = legendSpread[a] or 0, legendSpread[b] or 0
    if sa ~= sb then return sa < sb end
    return a < b
end

-- Může postava legendu dostat teď? Je v datech, ještě ji nemá a má na ni level (legends[id][10]; anyLevel = hráč
-- stojí na místě, o kterém legenda je - tam na levelu nezáleží).
local function LegendFits(id, anyLevel)
    local legend = K.Legend(id)
    if not legend or Char().legends[id] then return false end
    if anyLevel then return true end
    local need = tonumber(legend[10]) or 0
    return need <= 0 or (UnitLevel and UnitLevel("player") or 0) >= need
end

function K.LegendUnlocked(id) return Char().legends[id] ~= nil end

-- Přehraná legenda (playedLegends[id] = čas) se už nenabízí v knížce příběhů; v kronice zůstává.
-- Přehraná = doposlouchaná až do poslední části (K.MarkClipRead), ne jen zařazená do přehrávače - frontu
-- může přebít vypravěč questu nebo místa. Přehrát = přečíst: zároveň se označí jako přečtená, ať kronika,
-- knížka i čísla říkají totéž.
-- S volbou „jen jednou na účtu“ je přehraná i legenda, kterou doposlouchala jiná postava (dokud ji tu hráč
-- neoznačí jako nepřehranou - playedLegends[id] = false).
function K.LegendPlayed(id)
    local own = Char().playedLegends[id]
    if own ~= nil then return own ~= false end
    return KnownElsewhere("legend", id)
end
function K.MarkLegendPlayed(id)
    if not id then return end
    local played = Char().playedLegends
    if not played[id] then played[id] = time() end
    if K.MarkRead then K.MarkRead({ legend = id }) end
    if K.QueueNpcStoryRefresh then K.QueueNpcStoryRefresh() end
end
-- Hráč si legendu v kronice označil zpátky jako nepřehranou: je zase nová (nepřečtená) a knížka ji nabídne.
function K.MarkLegendUnplayed(id)
    if not id then return end
    local char = Char()
    char.playedLegends[id] = nil
    if K.LegendPlayed(id) then char.playedLegends[id] = false end -- doposlouchaná jinou postavou: tady zase nová
    if char.legends[id] then char.unreadLegends[id] = true end
    if K.UpdateMinimap then K.UpdateMinimap() end
    if K.OnReadChanged then K.OnReadChanged() end -- jen seznam; otevřenou stránku nepřekreslovat (znovu by ji přečetla)
    if K.QueueNpcStoryRefresh then K.QueueNpcStoryRefresh() end
end

-- Nepřečtená legenda. Kterou doposlouchala jiná postava na účtu (a tady ji hráč nepřehrál ani neoznačil jako
-- nepřehranou), ta s volbou „jen jednou na účtu“ za novou nepočítá - po vypnutí volby je zase nová.
local function LegendUnread(char, id)
    return char.unreadLegends[id] ~= nil and (char.playedLegends[id] ~= nil or not KnownElsewhere("legend", id))
end

-- Název legendy v seznamech a oznámeních: původní anglický (článek Warcraft Wiki bez upřesnění v závorce);
-- český název je až v otevřené legendě
function K.LegendName(id)
    local legend = K.Legend(id)
    if not legend then return nil end
    local original = legend[8] and legend[8]:gsub("%s*%b()$", "") or ""
    return original ~= "" and original or legend[1]
end

-- Ohlásit právě odemčenou legendu (chat, kartička nebo rovnou hlas vypravěče) a kapitolu Dějin, kterou odkryla
local function AnnounceLegend(id)
    if Held(AnnounceLegend, id) then return end
    local char, legend = Char(), K.Legend(id)
    for _, chapter in pairs(Data().history) do
        local mine, before = false, false
        for _, other in ipairs(chapter[3] or {}) do
            if other == id then mine = true elseif char.legends[other] then before = true end
        end
        if mine and not before then Say("v Dějinách Azerothu se odkryla kapitola: |cffffd56e" .. chapter[1] .. "|r") end
    end
    Say("nová legenda v kronice: |cffffd56e" .. K.LegendName(id) .. "|r (/kronika)")
    local clips = K.LegendClips(id)
    local speaking = K.Opt("readLegends") and #clips > 0 and K.ReadClips(clips, legend[1]) or false
    Alert.Legend(id, speaking) -- přehraná bude, až ji vypravěč dočte (K.MarkClipRead)
end

local function UnlockLegend(id, mode)
    local char = Char()
    char.legends[id] = time()
    char.pendingLegends[id] = nil
    if mode ~= "backfill" then char.unreadLegends[id] = true end
    if mode then return end
    -- doposlouchaná jinou postavou: jen zapsat, bez oznámení a bez odstupu pro další legendu
    if KnownElsewhere("legend", id) then return end
    char.legendAt = time()
    if IsTrivia(id) then char.triviaAt = time() end
    if K.Opt("legends") then AnnounceLegend(id) end
end

-- Odkrýt nejdůležitější legendu z fronty, když od posledního oznámení uplynulo LEGEND_GAP (now = bez čekání).
-- Volá se po každém zážitku (quest, místo, přihlášení), takže fronta se postupně vyprázdní.
function K.ReleaseLegend(now)
    if K.Opt("testMode") or identityPending then return 0 end
    local char = Char()
    local last, t = tonumber(char.legendAt), time()
    if not now and last and t >= last and t - last < LEGEND_GAP then return 0 end
    local trivia = tonumber(char.triviaAt)
    local triviaWaits = trivia and t >= trivia and t - trivia < TRIVIA_GAP -- zajímavost zatím počká ve frontě
    local quiet = 0
    while true do
        local best
        for id in pairs(char.pendingLegends) do
            if K.WorldNoteKind(id) or not LegendFits(id) then
                char.pendingLegends[id] = nil -- už odemčená, z dat zmizela, nebo na ni postava (zatím) nemá level
            elseif not (triviaWaits and IsTrivia(id)) and (not best or LegendBefore(id, best)) then
                best = id
            end
        end
        if not best then break end
        UnlockLegend(best)
        if not KnownElsewhere("legend", best) then
            K.Changed()
            return 1
        end
        quiet = quiet + 1 -- doposlouchala ji jiná postava: zapsaná potichu, na řadu jde další
    end
    if quiet > 0 then K.Changed() end
    return 0
end

-- Odemknout legendy, kterých se týká to, co hráč právě zažil (key = druh spouštěče, ref = jeho ID). Postava
-- dostane nejvýš jednu - nejdůležitější; ostatní počkají ve frontě (K.ReleaseLegend). Obecné texty, které zmiňují
-- víc než LEGEND_NOISY legend, a legendy nad level postavy se přeskočí.
-- silent: doplnění starších zážitků při přihlášení, bez fronty a bez označení za nové.
function K.UnlockLegends(key, ref, silent)
    if not ref or K.Opt("testMode") or identityPending then return 0 end
    local ids = LegendIndex()[key] and LegendIndex()[key][ref]
    if not ids or (key ~= "areas" and #ids > LEGEND_NOISY) then return 0 end
    local char, found = Char(), {}
    for _, id in ipairs(ids) do
        if (key ~= "areas" or not IsTrivia(id)) and LegendFits(id, key == "areas") then
            found[#found + 1] = id
        end
    end
    if #found == 0 then return 0 end
    if silent then
        for _, id in ipairs(found) do UnlockLegend(id, "backfill") end
        K.Changed()
        return #found
    end
    for _, id in ipairs(found) do char.pendingLegends[id] = char.pendingLegends[id] or time() end
    local queue = {}
    for id in pairs(char.pendingLegends) do queue[#queue + 1] = id end
    table.sort(queue, LegendBefore)
    for i = LEGEND_QUEUE + 1, #queue do char.pendingLegends[queue[i]] = nil end
    if key == "areas" then -- hráč stojí na místě, o kterém legenda je: hned, bez čekání na odstup
        table.sort(found, LegendBefore)
        for _, id in ipairs(found) do -- ty, které doposlouchala jiná postava, se zapíšou potichu
            UnlockLegend(id)
            if not KnownElsewhere("legend", id) then
                K.Changed()
                return 1
            end
        end
        K.Changed()
        return 0
    end
    local released = K.ReleaseLegend()
    if released == 0 then K.Changed() end
    return released
end

-- Vybrané NPC nebo NPC v otevřeném dialogu (GUID "Creature-0-…-<npcID>-…").
local function NpcID(unit)
    local guid = UnitGUID and UnitGUID(unit or "npc")
    -- V instancích/boji může být GUID "secret" hodnota – nelze ji indexovat ani parsovat
    if type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    return (kind == "Creature" or kind == "Vehicle") and tonumber(id) or nil
end
local function LoreKey(value)
    if type(value) ~= "string" or (issecretvalue and issecretvalue(value)) then return "" end
    return value:lower():gsub("’", "'"):gsub("_", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
end

local function LoreZone(lore, zone)
    return lore.map[zone] or lore.zones[LoreKey(GetRealZoneText and GetRealZoneText())]
end

local function NpcLoreSource(ref, unit)
    local lore = Data().loreForever
    local source = lore and lore.npc and lore.npc[ref]
    if not source and lore and lore.npcNames and unit and UnitName then
        local slug = LoreZone(lore, CurrentZone())
        if slug then source = lore.npcNames[slug .. "\t" .. LoreKey(UnitName(unit))] end
    end
    return source
end

local function NpcPublicTopic(ref)
    if ref == 268048 then -- Darkspear Emissary: veřejný příběh kmene Darkspear
        if K.Legend(443018) then return 443018 end
        if K.Legend(1332669466) then return 1332669466 end -- topic:darkspear-tribe v anglických podkladech
    end
end

local KOLKAR_TOPIC, KOLKAR_TOPIC_EN = 78819, 1282736750
local function KolkarTopic(name)
    if not name:find("%f[%w]kolkar%f[%W]") then return end
    if K.Legend(KOLKAR_TOPIC) then return KOLKAR_TOPIC end
    if K.Legend(KOLKAR_TOPIC_EN) then return KOLKAR_TOPIC_EN end
end

function K.NpcStories(ref, includeRelated, unit)
    if not ref or identityPending then return {} end
    local index = LegendIndex()
    local direct, found, added = {}, {}, {}
    local topic = NpcPublicTopic(ref)
    local related = index.npcs[ref] or {}
    if topic then
        direct[topic] = true
    else
        for _, id in ipairs(index.npcSubjects[ref] or {}) do direct[id] = true end
        local source = NpcLoreSource(ref, unit)
        if source then direct[source] = true end
        local name = unit and UnitName and LoreKey(UnitName(unit)) or ""
        local clan = KolkarTopic(name)
        if clan then direct[clan] = true end
        -- Starší export rozlišoval jen ručně přiřazené postavy.
        if name ~= "" then
            for _, id in ipairs(related) do
                if not IsTrivia(id) and LoreKey(K.LegendName(id)) == name then direct[id] = true end
            end
        end
    end
    local function add(id, mayUnlock)
        if not added[id] and K.Legend(id) and (mayUnlock or K.LegendUnlocked(id)) then
            found[#found + 1], added[id] = id, true
        end
    end
    for id in pairs(direct) do add(id, true) end
    for _, id in ipairs(related) do
        add(id, not topic and includeRelated and #related <= LEGEND_NOISY and LegendFits(id))
    end
    table.sort(found, function(a, b)
        local aOriginal, bOriginal = K.Legend(a)[15] == "enUS", K.Legend(b)[15] == "enUS"
        if aOriginal ~= bOriginal then return bOriginal end
        if direct[a] ~= direct[b] then return direct[a] == true end
        return LegendBefore(a, b)
    end)
    return found
end

function K.LegendNpc(unit)
    if K.Opt("testMode") or identityPending then return 0 end
    unit = unit or "npc"
    local ref = NpcID(unit)
    if not ref then return 0 end
    local char, discovered = Char(), 0
    for _, id in ipairs(K.NpcStories(ref, unit ~= "target", unit)) do
        if not char.legends[id] then
            UnlockLegend(id, "quiet")
            discovered = discovered + 1
        end
    end
    if discovered > 0 then K.Changed() end
    return discovered
end

do
    function K.SaveWorldNote(id)
        if not K.WorldNoteKind(id) then return false end
        if K.LegendUnlocked(id) then return true end
        -- Nabídka může pocházet z doby před změnou lokace, cíle nebo obsahu brašen.
        for _, refs in pairs(K.LoreContext()) do
            for _, ref in ipairs(refs) do
                if ref == id then
                    UnlockLegend(id, "quiet")
                    K.Changed()
                    return true
                end
            end
        end
        return false
    end

    function K.LoreContext()
        local data = Data()
        local lore = data.loreForever
        if not lore or identityPending then return {} end
        local choices, seen = {}, {}
        local function Add(group, ref)
            if not ref or seen[ref] or not K.WorldNoteKind(ref) then return end
            local list = choices[group] or {}
            list[#list + 1], seen[ref], choices[group] = ref, true, list
        end

        local instance, kind
        if GetInstanceInfo then instance, kind = GetInstanceInfo() end
        if kind == "party" or kind == "raid" then
            if not K.CurrentDungeon() then Add("Místo", lore.dungeons[LoreKey(instance):gsub("^the ", "")]) end
        else
            local zone = CurrentZone()
            local slug = LoreZone(lore, zone)
            if slug then
                if not data.zoneIntros[zone] then Add("Místo", lore.places[slug .. "\t"]) end
                if not K.CurrentSubzone(zone) then
                    local sub = LoreKey(GetSubZoneText and GetSubZoneText())
                    if sub ~= "" then Add("Místo", lore.places[slug .. "\t" .. sub]) end
                end
            end
        end
        for _, ref in ipairs(K.NpcStoriesHere()) do Add("Postavy", ref) end
        local books = WowfCZBooks and WowfCZBooks.Entries and WowfCZBooks.Entries() or {}
        local bookNames = {}
        for _, book in pairs(books) do bookNames[LoreKey(book.title)] = true end
        local function AddItem(ref)
            local legend = K.Legend(ref)
            if legend and not bookNames[LoreKey(legend[1])] then Add("Předměty v brašnách", ref) end
        end
        local bag = C_Container
        local name = C_Item and C_Item.GetItemNameByID
        if bag and bag.GetContainerNumSlots and bag.GetContainerItemID then
            for bagID = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
                for slot = 1, bag.GetContainerNumSlots(bagID) do
                    local item = bag.GetContainerItemID(bagID, slot)
                    if item then
                        AddItem(lore.item[item] or (name and lore.itemNames and lore.itemNames[LoreKey(name(item))]))
                    end
                end
            end
        else
            local count = C_Item and C_Item.GetItemCount or GetItemCount
            if count then
                for item, ref in pairs(lore.item) do
                    if (count(item) or 0) > 0 then AddItem(ref) end
                end
            end
        end
        for _, list in pairs(choices) do
            table.sort(list, function(a, b) return K.LegendName(a):lower() < K.LegendName(b):lower() end)
        end
        return choices
    end

    -- Předmět s legendou, který hráč právě získal (přibyl do brašen), se rovnou uloží jako nepřečtený a ohlásí.
    -- První kontrola po přihlášení si jen zapamatuje, co v brašnách už je - to dál čeká v kronice jako dostupné.
    local bagNotes
    function K.CheckBagNotes()
        if K.Opt("testMode") or identityPending or not Data().loreForever then return end
        local current = {}
        for _, id in ipairs(K.LoreContext()["Předměty v brašnách"] or {}) do current[id] = true end
        local known = bagNotes
        bagNotes = current
        if not known then return end
        local added = false
        for id in pairs(current) do
            if not known[id] and not K.LegendUnlocked(id) then
                UnlockLegend(id, "quiet")
                added = true
                if K.Opt("legends") and not KnownElsewhere("legend", id) then
                    Say("nový předmět v kronice: |cffffd56e" .. K.LegendName(id) .. "|r (/kronika)")
                    if not Held(Alert.Legend, id, false, "Nový předmět v kronice") then
                        Alert.Legend(id, false, "Nový předmět v kronice")
                    end
                end
            end
        end
        if added then K.Changed() end
    end
end

do
    local ORB_ART = "Interface\\AddOns\\WowfCZ_Kronika\\Art\\Skin\\npc_story_book.tga"
    local ORB_GLOW = "Interface\\AddOns\\WowfCZ_Kronika\\Art\\Skin\\npc_story_orb.tga"
    local orb
    local refreshQueued
    local STORY_GROUP_LIMIT = 6 -- víc položek jedné skupiny se v nabídce knížky jen sečte (zbytek čeká v kronice)

    -- Postava, o které knížka mluví: NPC v otevřeném rozhovoru, jinak vybraný cíl
    local function StoryUnit()
        local talking = (QuestFrame and QuestFrame:IsShown()) or (GossipFrame and GossipFrame:IsShown())
        local npc = talking and NpcID("npc")
        if npc then return "npc", npc end
        return "target", NpcID("target")
    end

    -- Knížka nabízí jen nové: uložené v kronice, nepřečtené a nepřehrané. Jen dostupné (např. předmět, který
    -- hráč nosí od začátku, ale v kronice ho nemá) ani přečtené či přehrané ne - ty jsou v kronice.
    local function FreshStory(id)
        return LegendUnread(Char(), id) and K.LegendUnlocked(id) and not K.LegendPlayed(id)
    end
    K.FreshStory = FreshStory

    -- Nové legendy pro knížku (odznak, tooltip): nepřečtené a nepřehrané - přesně to, co nabízí její nabídka.
    -- Rozposlouchaná legenda se tu už nepočítá; nepřečtená zůstává v kronice (číslo u minimapy).
    function K.FreshLegendList()
        local list = {}
        for _, id in ipairs(K.UnreadLegendList()) do
            if FreshStory(id) then list[#list + 1] = id end
        end
        return list
    end

    -- Všechny příběhy postavy, se kterou hráč mluví (nebo vybrané) - i přečtené; pro dostupné v kronice
    local function NpcStoriesHere()
        local unit, npc = StoryUnit()
        return K.NpcStories(npc, unit == "npc", unit)
    end
    K.NpcStoriesHere = NpcStoriesHere

    -- Nové příběhy postavy: podle nich knížka svítí a nabízí je
    local function CurrentStories()
        local fresh = {}
        for _, id in ipairs(NpcStoriesHere()) do
            if FreshStory(id) then fresh[#fresh + 1] = id end
        end
        return fresh
    end
    K.CurrentNpcStories = CurrentStories

    -- Dá se legenda hned poslechnout? (nahrávka existuje a předčítání ani dabing nejsou vypnuté)
    function K.CanPlayStory(id)
        local legend = K.Legend(id)
        if not legend or legend[15] == "enUS" or #K.LegendClips(id) == 0 or not K.Opt("voice") then return false end
        local voice = Voice()
        return voice ~= nil and not (voice.Enabled and not voice.Enabled())
    end

    -- Co udělá hlavní volba u příběhu: "přehrát" (vypravěč), "číst" (otevře se v kronice), "anglicky" (originál)
    function K.StoryVerb(id)
        local legend = K.Legend(id)
        if legend and legend[15] == "enUS" then return "anglicky" end
        return K.CanPlayStory(id) and "přehrát" or "číst"
    end

    local function KeepStory(id)
        if not K.LegendUnlocked(id) then
            UnlockLegend(id, "quiet")
            K.Changed()
        end
    end

    -- Hraje legenda, nebo čeká ve frontě přehrávače? "hraje" / "ve frontě" / "pozastaveno", jinak nil.
    -- Kronika ji tam má jako jednu stopu "kr:<klip>|<klip>…" (Voice.QueueChronicle), samotné klipy jen výjimečně.
    function K.StoryQueued(id)
        local voice = Voice()
        if not voice then return nil end
        local mine = {}
        for _, clip in ipairs(K.LegendClips(id)) do mine[clip] = true end
        local function Has(key)
            if not key then return false end
            if mine[key] then return true end
            local run = voice.storyRuns and voice.storyRuns[key]
            for _, clip in ipairs(run and run.clips or {}) do
                if mine[clip] then return true end
            end
            return false
        end
        if Has(voice.current) then return voice.paused and "pozastaveno" or "hraje" end
        if voice.pausedInfo and Has(voice.pausedInfo.clip) then return "pozastaveno" end
        for _, key in ipairs(voice.queue or {}) do
            if Has(key) then return "ve frontě" end
        end
        return nil
    end

    -- Hlavní volba v knížce příběhů: přehrát, a když nahrávka není (nebo předčítání je vypnuté), otevřít v kronice
    -- (otevřená = přečtená). Přehraná bude, až ji hráč doposlouchá; do té doby ji knížka ukazuje jako "ve frontě"
    -- nebo "hraje", a kdyby ji z fronty vytlačilo něco jiného, nabídne ji znovu.
    function K.PlayStory(id)
        local legend = K.Legend(id)
        if not legend then return nil end
        KeepStory(id)
        if K.StoryQueued(id) then return "queued" end -- už je v přehrávači, podruhé ji nezařazovat
        local clips = K.LegendClips(id)
        if #clips > 0 then
            local queued, reason = K.ReadClips(clips, legend[1])
            if queued then return "play" end
            if reason then Say(reason .. " Příběh otevírám v kronice.") end
        end
        if K.Open then K.Open({ legend = id }) end
        return "open"
    end

    -- Vedlejší volba: jen otevřít v kronice (přečíst si text, ilustraci) - v knížce zůstane nabízená
    function K.OpenStory(id)
        if not K.Legend(id) then return end
        KeepStory(id)
        if K.Open then K.Open({ legend = id }) end
    end

    -- Co knížka příběhů nabízí, po skupinách: { key, title, items = { id… }, more = kolik se nevešlo }.
    -- Všude stejné pravidlo - jen nové (FreshStory); skupiny je jen řadí podle toho, k čemu se právě vážou.
    -- Každá legenda jen v první skupině, kam patří. Přečtené, přehrané i jen dostupné jsou v kronice.
    function K.StoryChoices()
        local groups, seen = {}, {}
        local function Group(key, title, ids)
            local items, more = {}, 0
            for _, id in ipairs(ids or {}) do
                if not seen[id] and K.Legend(id) and FreshStory(id) then
                    seen[id] = true
                    if #items < STORY_GROUP_LIMIT then items[#items + 1] = id else more = more + 1 end
                end
            end
            if #items > 0 then groups[#groups + 1] = { key = key, title = title, items = items, more = more } end
        end
        local unit = StoryUnit()
        local name = UnitName and UnitName(unit)
        if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) or name == "" then name = nil end
        Group("npc", name and ("Postava · " .. name) or "Postava", CurrentStories())
        local context = K.LoreContext()
        Group("place", "Toto místo", context["Místo"])
        Group("items", "Předměty v brašnách", context["Předměty v brašnách"])
        Group("new", "Nové v kronice", K.UnreadLegendList())
        return groups
    end

    function K.PlaceNpcOrb()
        if not orb or orb.dragging then return end
        local pos = DB().opts.npcOrbPosition
        local x, y = .79, .53
        if type(pos) == "table" then
            x, y = tonumber(pos[1]) or x, tonumber(pos[2]) or y
        end
        orb:ClearAllPoints()
        orb:SetPoint("CENTER", UIParent, "BOTTOMLEFT",
            math.max(0, math.min(1, x)) * UIParent:GetWidth(), math.max(0, math.min(1, y)) * UIParent:GetHeight())
    end

    local function StopDrag(self)
        if not self.dragging then return end
        self:StopMovingOrSizing()
        self.dragging = nil
        self.dragEnd = GetTime()
        local x, y = self:GetCenter()
        local width, height = UIParent:GetWidth(), UIParent:GetHeight()
        if x and y and width > 0 and height > 0 then
            DB().opts.npcOrbPosition = { (x - (UIParent:GetLeft() or 0)) / width,
                (y - (UIParent:GetBottom() or 0)) / height }
        end
        self:SetUserPlaced(false)
    end

    local function HideTooltip(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end

    local function CreateNpcOrb()
        local button = CreateFrame("Button", "WowfCZ_KronikaNpcOrb", UIParent)
        button:SetSize(43, 43)
        button:SetFrameStrata("LOW")
        button:SetFrameLevel(20)
        button:SetClampedToScreen(true)
        button:SetMovable(true)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:RegisterForDrag("LeftButton")
        button:Hide()

        local core = button:CreateTexture(nil, "ARTWORK")
        core:SetTexture(ORB_ART)
        core:SetPoint("CENTER")
        button.core = core
        local glow = button:CreateTexture(nil, "BACKGROUND")
        glow:SetTexture(ORB_GLOW)
        glow:SetSize(104, 104)
        glow:SetPoint("CENTER")
        glow:SetBlendMode("ADD")
        glow:SetVertexColor(.57, .80, 1)
        button.glow = glow
        local pulse = glow.CreateAnimationGroup and glow:CreateAnimationGroup()
        if pulse then
            button.pulse = pulse
            pulse:SetLooping("BOUNCE")
            local fade = pulse:CreateAnimation("Alpha")
            fade:SetFromAlpha(.32)
            fade:SetToAlpha(.82)
            fade:SetDuration(1.5)
            fade:SetSmoothing("IN_OUT")
            local scale = pulse:CreateAnimation("Scale")
            scale:SetScaleFrom(1, 1)
            scale:SetScaleTo(1.14, 1.14)
            scale:SetDuration(1.5)
            scale:SetSmoothing("IN_OUT")
        end
        -- nepřečtené legendy: číslo v tmavém kolečku vpravo nahoře a krátké cuknutí při nové legendě
        local badge = CreateFrame("Frame", nil, button)
        badge:SetSize(20, 20)
        badge:SetPoint("CENTER", button, "TOPRIGHT", -2, -4)
        badge:SetFrameLevel(button:GetFrameLevel() + 5)
        local disc = badge:CreateTexture(nil, "BACKGROUND")
        disc:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
        disc:SetAllPoints()
        disc:SetVertexColor(.12, .08, .03, .92)
        badge.text = badge:CreateFontString(nil, "OVERLAY")
        badge.text:SetFont(K.FrizQuadrataCZ, 12, "OUTLINE")
        badge.text:SetPoint("CENTER", 0, 0)
        badge.text:SetTextColor(1, .84, .45)
        badge:Hide()
        button.badge = badge
        local flash = core.CreateAnimationGroup and core:CreateAnimationGroup()
        if flash then
            local grow = flash:CreateAnimation("Scale")
            grow:SetScaleFrom(1, 1)
            grow:SetScaleTo(1.3, 1.3)
            grow:SetDuration(.25)
            grow:SetSmoothing("OUT")
            local back = flash:CreateAnimation("Scale")
            back:SetScaleFrom(1.3, 1.3)
            back:SetScaleTo(1, 1)
            back:SetDuration(.35)
            back:SetStartDelay(.25)
            back:SetSmoothing("IN")
            button.flash = flash
        end

        local function CloseMenu()
            if K.HideStoryMenu then K.HideStoryMenu() end
        end
        button:SetScript("OnDragStart", function(self)
            HideTooltip(self)
            CloseMenu()
            self.dragging = true
            self:StartMoving()
        end)
        button:SetScript("OnDragStop", StopDrag)
        button:SetScript("OnHide", function(self)
            StopDrag(self)
            self.hovered = nil
            if pulse then pulse:Stop() end
            HideTooltip(self)
            CloseMenu()
        end)
        -- Vždy stejně: levé tlačítko = nabídka toho, co se dá poslechnout (StoryMenu.lua), pravé = kronika
        button:SetScript("OnClick", function(self, mouseButton)
            if self.dragging or (self.dragEnd and GetTime() - self.dragEnd < .2) then return end
            HideTooltip(self)
            if mouseButton == "RightButton" or not K.ToggleStoryMenu then
                CloseMenu()
                if K.Open then K.Open({legends = true, available = true}) end
                return
            end
            K.ToggleStoryMenu("orb")
        end)
        button:SetScript("OnEnter", function(self)
            if not GameTooltip or self.dragging then return end
            local stories = CurrentStories()
            self.hovered = true
            K.UpdateNpcOrb()
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Knížka příběhů", .73, .89, 1)
            if #stories > 0 then
                GameTooltip:AddLine((#stories == 1 and "Tahle postava má příběh" or ("Tahle postava má příběhy: " .. #stories)),
                    .73, .89, 1)
            end
            local unread = K.FreshLegendList() -- totéž, co nabídka a odznak
            if #unread > 0 then
                GameTooltip:AddLine(#unread == 1 and "Nová legenda v kronice:" or ("Nové legendy v kronice: " .. #unread),
                    1, .84, .45)
                for i = 1, math.min(3, #unread) do GameTooltip:AddLine("  " .. K.LegendName(unread[i]), .93, .89, .8) end
                if #unread > 3 then GameTooltip:AddLine("  … a " .. (#unread - 3) .. " další", .62, .57, .48) end
            elseif #stories == 0 then
                GameTooltip:AddLine("Teď tu není nic nového k poslechu.", .62, .57, .48)
            end
            GameTooltip:AddLine("Kliknutím vybereš, co si poslechnout.", .85, .88, .92)
            GameTooltip:AddLine("Pravé tlačítko otevře kroniku.", .85, .88, .92)
            local hint = K.StoryMenuBindingHint and K.StoryMenuBindingHint()
            if hint then GameTooltip:AddLine(hint, .65, .73, .81, true) end
            GameTooltip:AddLine("Polohu změníš přetažením.", .65, .73, .81)
            K.CzechTooltipFont()
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function(self)
            HideTooltip(self)
            self.hovered = nil
            K.UpdateNpcOrb()
        end)
        return button
    end

    function K.UpdateNpcOrb()
        if not orb then return end
        local ready = #CurrentStories() > 0
        local unread = #K.FreshLegendList() -- odznak = kolik nového nabídka nabízí
        local lit = ready or unread > 0
        orb:SetAlpha(lit and 1 or (orb.hovered and .48 or .27))
        local size = ready and 92 or (unread > 0 and 80 or 68)
        orb.core:SetSize(size, size)
        orb.core:SetDesaturated(not lit)
        orb.glow:SetShown(lit)
        -- modrá záře = NPC s příběhem, zlatá = nová legenda čeká v kronice
        if ready then orb.glow:SetVertexColor(.57, .80, 1) else orb.glow:SetVertexColor(1, .78, .36) end
        orb.badge.text:SetText(unread > 9 and "9+" or tostring(unread))
        orb.badge:SetShown(unread > 0)
        if orb.flash and orb.lastUnread and unread > orb.lastUnread and orb:IsShown() then orb.flash:Play() end
        orb.lastUnread = unread
        local pulse = orb.pulse
        if pulse then
            local shouldPulse = lit and orb:IsShown()
            local pulsing = pulse:IsPlaying()
            if shouldPulse and not pulsing then pulse:Play()
            elseif pulsing and not shouldPulse then pulse:Stop() end
        end
    end

    function K.RefreshNpcStories()
        refreshQueued = false
        if not UIParent then return end
        if inCinematic then
            if orb then orb:Hide() end
            return
        end
        -- knížka vypnutá v nastavení: schovat; nabídka jde dál otevřít zkratkou nebo /kronika pribehy
        if not K.Opt("storyOrb") then
            if orb then orb:Hide() end
            if K.OnWorldContextChanged then K.OnWorldContextChanged() end
            if K.RefreshStoryMenu then K.RefreshStoryMenu() end
            return
        end
        if not orb then
            orb = CreateNpcOrb()
            K.PlaceNpcOrb()
        end
        orb:Show()
        K.UpdateNpcOrb()
        if K.OnWorldContextChanged then K.OnWorldContextChanged() end
        if K.RefreshStoryMenu then K.RefreshStoryMenu() end -- jiný cíl / rozhovor: otevřená nabídka se přepočítá
    end

    function K.QueueNpcStoryRefresh()
        if refreshQueued then return end
        refreshQueued = true
        C_Timer.After(0, K.RefreshNpcStories)
    end
end

-- Místo, kde hráč je (podoblast podle názvu z GetSubZoneText v rámci zóny). Samotná lokace legendy neodemyká.
local legendAreaIndex -- [uiMapID][název] = AreaID
function K.CheckLegendPlace(silent)
    if IsInInstance and IsInInstance() then return end
    local zone = CurrentZone()
    if not zone or zone == 0 then return end
    if not legendAreaIndex then
        legendAreaIndex = {}
        for id, a in pairs(Data().legendAreas) do
            legendAreaIndex[a[1]] = legendAreaIndex[a[1]] or {}
            legendAreaIndex[a[1]][a[2]] = id
        end
    end
    local name = GetSubZoneText and GetSubZoneText()
    local area = name and name ~= "" and legendAreaIndex[zone] and legendAreaIndex[zone][name]
    if area then K.UnlockLegends("areas", area, silent) end
end

-- Kniha, kterou hráč četl (knihovna WowfCZ si pamatuje přečtené strany; demo knih se nepočítá)
function K.CheckLegendBooks(silent, bookID)
    local library = WowfCZBooks
    if not (library and library.Entries) or (library.IsDemo and library.IsDemo()) then return end
    if bookID then return K.UnlockLegends("books", bookID, silent) end
    if not silent then return end
    for _, rec in pairs(library.Entries()) do
        if type(rec) == "table" and rec.id then K.UnlockLegends("books", rec.id, silent) end
    end
end

-- Po přihlášení: legendy k tomu, co postava zažila dřív (splněné questy, slyšená místa, přečtené knihy).
-- Platí stejná pravidla jako ve hře (obecné texty nic, nejvýš do levelu postavy), jen potichu.
-- Pravidla odkrývání legend, podle kterých má postava legendy odemčené. Postava se staršími pravidly (všechno, co
-- text zmínil, bez levelu) dostane po přihlášení legendy přepočítané - jen když data už jsou z nového exportu
-- (legenda má level, legends[id][10]); se starými daty by přepočet nic nezměnil.
local LEGEND_RULES = 3

-- Zapomenout odemčené legendy postavy (a frontu); co podle pravidel odemknout má, doplní SyncLegends potichu
-- ze splněných questů, slyšených míst a přečtených knih. Kapitoly Dějin se odvozují z legend - přepočítají se samy.
function K.ResetLegends()
    local char = Char()
    local notes, unreadNotes = {}, {}
    for id, seenAt in pairs(char.legends) do
        if K.WorldNoteKind(id) or id == KOLKAR_TOPIC then
            notes[id] = seenAt
            unreadNotes[id] = char.unreadLegends[id]
        end
    end
    char.legends, char.unreadLegends, char.pendingLegends = notes, unreadNotes, {}
    char.legendAt, char.triviaAt = nil, nil
end

local function NewLegendData()
    for _, legend in pairs(Data().legends) do return legend[10] ~= nil end
    return false
end

local function RepairNpcLegendUnlocks(char, level)
    local lore = Data().loreForever
    local direct = { [KOLKAR_TOPIC] = true }
    if lore then
        for _, index in ipairs({ lore.npc or {}, lore.npcNames or {} }) do
            for _, id in pairs(index) do direct[id] = true end
        end
    end
    local publicTopic = NpcPublicTopic(268048)
    for id in pairs(char.legends) do
        local legend = K.Legend(id)
        -- Staré deníky neukládají původ odemčení. Zachovej legendy, které mohly
        -- být odemčeny bez ohledu na level přímým setkáním nebo návštěvou místa.
        if legend and (tonumber(legend[10]) or 0) > level and legend[6] and legend[6][1]
            and not (legend[4] and legend[4][1]) and not (legend[14] and legend[14][1])
            and not direct[id] and id ~= publicTopic and not K.WorldNoteKind(id) then
            char.legends[id], char.unreadLegends[id], char.pendingLegends[id] = nil, nil, nil
        end
    end
end

function K.SyncLegends()
    if K.Opt("testMode") or identityPending then return end
    local char = Char()
    local previouslyUnread
    local rules = tonumber(char.legendRules) or 0
    if rules < LEGEND_RULES and NewLegendData() then
        if rules < 2 then
            previouslyUnread = char.unreadLegends
            K.ResetLegends()
            char.legendRules = 2
        end
        local level = UnitLevel and UnitLevel("player")
        if level and level > 0 then
            RepairNpcLegendUnlocks(char, level)
            char.legendRules = LEGEND_RULES
        end
    end
    for id, rec in pairs(char.quests) do
        if type(rec) == "table" and not rec.alt then K.UnlockLegends("quests", id, true) end
    end
    for id in pairs(char.subzones) do K.UnlockLegends("areas", id, true) end
    K.CheckLegendBooks(true)
    if previouslyUnread then
        for id in pairs(previouslyUnread) do
            if char.legends[id] then char.unreadLegends[id] = true end
        end
    end
    -- Dřív se legenda zapsala jako přehraná už při zařazení do přehrávače - i ta, kterou pak přebil vypravěč
    -- questu nebo místa. Takové zápisy nic nedokazují: jednou je zahodit a vrátit ty legendy mezi nové.
    if not char.playedHeard then
        for id in pairs(char.playedLegends) do
            if char.legends[id] then char.unreadLegends[id] = true end
        end
        char.playedLegends, char.playedHeard = {}, true
    end
    K.Changed()
end

-- Kapitola Dějin je odkrytá: nemá legendy (pradávno), nebo hráč odemkl některou z nich
function K.HistoryOpen(n)
    local chapter = K.History(n)
    if not chapter then return false end
    if K.Opt("testMode") or #(chapter[3] or {}) == 0 then return true end
    for _, id in ipairs(chapter[3]) do
        if Char().legends[id] then return true end
    end
    return false
end

-- Kapitoly Dějin v pořadí: { id, title, open, unread }
function K.HistoryEntries()
    local out, numbers = {}, {}
    for n in pairs(Data().history) do numbers[#numbers + 1] = n end
    table.sort(numbers)
    for _, n in ipairs(numbers) do
        local open = K.HistoryOpen(n)
        out[#out + 1] = { id = n, title = Data().history[n][1], open = open,
                          unread = open and not Char().historyRead[n] or false }
    end
    return out
end

-- Odemčené legendy, nejnovější nahoře
function K.LegendEntries()
    local out, char = {}, Char()
    for id, t in pairs(char.legends) do
        local legend = K.Legend(id)
        if legend then
            out[#out + 1] = { id = id, t = t, title = K.LegendName(id), czech = legend[1],
                              unread = LegendUnread(char, id) }
        end
    end
    table.sort(out, function(a, b)
        if a.t ~= b.t then return a.t > b.t end
        return a.id < b.id
    end)
    return out
end

-- Seznam questů, které hra u postavy vede jako splněné (po přihlášení je k dispozici až chvíli poté)
local function CompletedIDs()
    local ids
    if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
        ids = C_QuestLog.GetAllCompletedQuestIDs()
    elseif GetQuestsCompleted then
        ids = {}
        for id, done in pairs(GetQuestsCompleted() or {}) do
            if done then ids[#ids + 1] = id end
        end
    end
    return type(ids) == "table" and ids or nil
end

-- Deník patří postavě podle GUID: smazaná a znovu založená postava se stejným jménem dostane čistý deník
-- (jinak by zdědila odevzdané questy a slyšené úvody lokací té staré). Deník ze starší verze addonu GUID
-- nemá - ten se zahodí, jen když hra nepotvrdí žádný z jeho odevzdaných questů (deník ze starého klíče
-- "Realm-Jméno" se místo zahození vrátí na něj - patří jiné postavě se stejným jménem).
local function ResetChar(guid)
    local db = DB()
    local old = db.chars[CharKey()]
    if old ~= nil and old == legacyChar and not old.guid then -- CheckIdentity ho postavě nepotvrdil
        legacyChar = nil
        if db.chars[NameKey()] == nil then db.chars[NameKey()] = old end
    end
    db.chars[CharKey()] = { guid = guid }
    K.Changed()
end

local function CheckIdentity(late)
    local guid = PlayerGuid()
    local c = OwnChar() -- skutečný deník postavy, i se společnou kronikou nebo v ukázce
    if not guid or c.guid == guid then
        identityPending = false
        return
    end
    if c.guid then -- deník pod klíčem jména (GUID hra zatím nedala) patří jiné postavě
        ResetChar(guid)
        identityPending = false
        return
    end
    if not late then
        identityPending = true
        return
    end
    local completed, confirmed, stale = {}, 0, {}
    for _, id in ipairs(CompletedIDs() or {}) do completed[id] = true end
    for id, rec in pairs(c.quests) do
        if type(rec) == "table" and rec.t then
            if completed[id] then confirmed = confirmed + 1 else stale[#stale + 1] = id end
        end
    end
    -- prázdný seznam u vyšší postavy = hra ho ještě nenačetla; radši nic nemazat
    local low = (UnitLevel("player") or 1) <= 5
    identityPending = false
    if not (next(completed) or low) then
        c.guid = guid
    elseif confirmed == 0 or (low and #stale > 0) then
        ResetChar(guid) -- nová postava (u nízkého levelu stačí jediný quest, který hra nepotvrdí)
    else
        for _, id in ipairs(stale) do c.quests[id] = nil end -- tahle postava je neodevzdala
        c.guid = guid
        if #stale > 0 then K.Changed() end
    end
end

-- Questy splněné dřív, než byl addon nainstalovaný (bez data a levelu)
-- Splnila quest opravdu tahle postava? Hra v seznamu splněných questů vrací i questy ostatních postav na účtu.
-- Cizí je quest, který hra u postavy nepotvrdí (klient, který rozlišuje postavu a účet), quest jiné frakce, třídy
-- či rasy, nebo quest o víc než 5 levelů nad postavou.
-- Startovní lokace ras (uiMapID -> maska ras, které tam začínají) a do kterého levelu jsou jejich questy
local START_ZONE_RACES = { [1429] = 1, [1411] = 2 + 128, [1426] = 4 + 64, [1438] = 8, [1420] = 16, [1412] = 32 }
local START_LEVEL = 10 -- startovní lokace jsou pro levely 1-10, jiná rasa tam questy skoro nedělá

-- mine = názvy questů, které postava splnila ve své startovní lokaci (varianty téhož questu v jiných lokacích)
local function CompletedByMe(id, mine, level, fresh)
    -- Postava na začátku hry nemá historii k obnově. Odevzdání addon zaznamenává zvlášť.
    if fresh then return false end
    local log = C_QuestLog
    if log and log.IsQuestFlaggedCompleted and log.IsQuestFlaggedCompleted(id) == false then
        return false
    end
    if not K.QuestForMe(id) then return false end
    local q = Data().quests[id]
    if q and (q[4] or 0) > 0 and level > 0 and q[4] > level + 5 then return false end
    -- questy startovní lokace jiné rasy (např. Mulgore u orka) dělá jen rasa, která tam začíná
    local starts = q and START_ZONE_RACES[q[3]]
    local myRace = PlayerBit(UnitRace)
    if starts and myRace > 0 and not HasBit(starts, myRace) then
        if (q[4] or 0) > 0 and q[4] <= START_LEVEL then return false end
        -- varianta questu, který postava splnila ve své startovní lokaci (Forever má stejný quest v každé zvlášť)
        if mine and q[2] and mine[q[2]] then return false end
    end
    return true
end

-- Názvy questů splněných ve startovní lokaci rasy postavy
local function OwnStartTitles(ids)
    local myRace, out = PlayerBit(UnitRace), {}
    if myRace == 0 then return out end
    local data = Data().quests
    for _, id in ipairs(ids) do
        local q = data[id]
        local starts = q and START_ZONE_RACES[q[3]]
        if starts and HasBit(starts, myRace) and q[2] then out[q[2]] = true end
    end
    return out
end

local function Backfill()
    local ids = CompletedIDs() or {}
    local quests, added = Char().quests, 0
    local mine = OwnStartTitles(ids)
    local level = UnitLevel("player") or 0
    local fresh = level == 1 and UnitXP and UnitXP("player") == 0
    -- ve společném deníku je každý splněný quest na účtu tvůj (žádné alt)
    local shared = AccountWide()
    for _, id in ipairs(ids) do
        local rec = quests[id]
        if rec == nil then
            quests[id] = { old = true, alt = not (shared or CompletedByMe(id, mine, level, fresh)) or nil, chk = true }
            added = added + 1
        elseif type(rec) == "table" and rec.old then
            -- Starý import mohl vzniknout před opravou nebo před načtením údajů o questu.
            local alt = not (shared or CompletedByMe(id, mine, level, fresh)) or nil
            if rec.alt ~= alt or not rec.chk then
                rec.alt, rec.chk = alt, true
                added = added + 1
            end
        end
    end
    local changed = K.SyncChapters() -- i bez nových questů: nová data mohou změnit stav kapitol
    if changed or added > 0 then K.Changed() end
end

-- Stav kapitoly pro postavu: hotové questy, celkem, další nesplněný quest (pro „Kam dál“)
function K.ChapterProgress(id)
    local ch = K.Chapter(id)
    if not ch then return 0, 0, nil end
    local done, total, nextQuest = 0, 0, nil
    for _, q in ipairs(ch[4] or {}) do
        if K.DoneShown(q) then
            done, total = done + 1, total + 1
        elseif Shown(q) then
            total = total + 1
            -- „Kam dál“ jen k questu, který postava opravdu dostane
            if not nextQuest and K.QuestForMe(q) then nextQuest = q end
        end
    end
    return done, total, nextQuest
end

-- „Kam dál“ bez prozrazení děje: jen u koho příběh pokračuje
function K.WhereNext(id)
    if K.ChapterDeferred(id) then return nil end
    local _, _, nextQuest = K.ChapterProgress(id)
    if not nextQuest then return nil end
    local q = Data().quests[nextQuest]
    local giver = q and q[6]
    if giver and giver ~= "" then
        return ("Příběh pokračuje u postavy %s (%s)."):format(giver, K.ZoneName(QuestZone(nextQuest)))
    end
    return ("Příběh pokračuje v oblasti %s."):format(K.ZoneName(QuestZone(nextQuest)))
end

-- Nápověda k odložení až tehdy, když jsou všechny zbývající úkoly výrazně pod úrovní postavy.
function K.ChapterBelowLevel(id)
    local level = UnitLevel and UnitLevel("player")
    if not level or K.Opt("testMode") then return false end
    local pending = false
    for _, q in ipairs((K.Chapter(id) or {})[4] or {}) do
        if K.QuestForMe(q) and not K.Done(q) then
            local quest = Data().quests[q]
            local questLevel = quest and quest[4] or 0
            if questLevel <= 0 or level - questLevel < 10 then return false end
            pending = true
        end
    end
    return pending
end

-- Stabilní pořadí všech dostupných kapitol v oblasti, nezávislé na čase hraní a filtru.
function K.ChapterNumber(id)
    local ch = K.Chapter(id)
    if not ch then return nil, 0 end
    local ids = {}
    for cid, candidate in pairs(Data().chapters) do
        if candidate[6] == ch[6] and ChapterShown(cid) then ids[#ids + 1] = cid end
    end
    table.sort(ids)
    for i, cid in ipairs(ids) do
        if cid == id then return i, #ids end
    end
    return nil, #ids
end

local function LineSearchKey(text)
    -- Lua 5.1 lower nepřevádí české znaky v UTF-8; hledání funguje i bez diakritiky.
    local accents = { ["á"] = "a", ["Á"] = "a", ["č"] = "c", ["Č"] = "c", ["ď"] = "d", ["Ď"] = "d",
        ["é"] = "e", ["É"] = "e", ["ě"] = "e", ["Ě"] = "e", ["í"] = "i", ["Í"] = "i",
        ["ň"] = "n", ["Ň"] = "n", ["ó"] = "o", ["Ó"] = "o", ["ř"] = "r", ["Ř"] = "r",
        ["š"] = "s", ["Š"] = "s", ["ť"] = "t", ["Ť"] = "t", ["ú"] = "u", ["Ú"] = "u",
        ["ů"] = "u", ["Ů"] = "u", ["ý"] = "y", ["Ý"] = "y", ["ž"] = "z", ["Ž"] = "z" }
    return (text:gsub("[\192-\223][\128-\191]", accents):lower())
end

-- Compare ordered words, not just common NPC names or bag-of-words overlap.
-- A repeated opening is replaced by its richer quest summary only in full playback.
local function RepeatsChapterIntro(intro, summary)
    if not intro or not summary then return false end
    local function words(text)
        local result={}
        for word in LineSearchKey(text):gsub("[%p%c]"," "):gmatch("%S+") do result[#result+1]=word end
        return result
    end
    local a,b=words(intro),words(summary)
    if #a==0 or #b==0 then return false end
    local previous,previousRun,longest={},{},0
    for i=1,#a do
        local row,run={},{}
        for j=1,#b do
            if a[i]==b[j] then
                row[j]=(previous[j-1] or 0)+1
                run[j]=(previousRun[j-1] or 0)+1
                longest=math.max(longest,run[j])
            else
                row[j]=math.max(previous[j] or 0,row[j-1] or 0); run[j]=0
            end
        end
        previous,previousRun=row,run
    end
    if math.min(#a,#b)<12 then return #a>=4 and #a==#b and longest==#a end
    return (previous[#b] or 0)/#a>=.60 and longest>=6
end

-- Poslech příběhu respektuje pořadí questů v datech a neprozrazuje nesplněné questy.
function K.StoryClips(id, summaryOnly)
    local ch, clips = K.Chapter(id), {}
    if not ch then return clips end
    local function add(clip) if clip then clips[#clips + 1] = clip end end
    local intro=Expand(ch[2])
    local introClip=intro and K.ChapterClip(id,"intro")
    local firstSummary
    if not summaryOnly then
        for _, q in ipairs(ch[4] or {}) do
            local summary=K.DoneShown(q) and K.Summary(q)
            local clip=summary and K.Clip(q)
            if clip then
                firstSummary=firstSummary or summary
                add(clip)
            end
        end
    end
    -- Missing/undiscovered quest audio cannot replace the introduction.
    if introClip and (summaryOnly or not RepeatsChapterIntro(intro,firstSummary)) then
        table.insert(clips,1,introClip)
    end
    if K.ChapterFinished(id) and Expand(ch[3]) then add(K.ChapterClip(id, "outro")) end
    return clips
end

-- Filtr pracuje nad kopií skupin; původní statistiky a průběh se nemění.
function K.FilterEntries(entries, query, status)
    query = (query or ""):match("^%s*(.-)%s*$")
    query = LineSearchKey(query)
    local out = {}
    for _, g in ipairs(entries) do
        local copy = { zone = g.zone, count = g.count, new = g.new, chapters = {}, loose = {}, discovered = g.discovered }
        for _, c in ipairs(g.chapters) do
            local ch = K.Chapter(c.id)
            local finished = K.ChapterFinished(c.id)
            if (status == "deferred" or K.ChapterStarted(c.id)) and (query == "" or LineSearchKey(ch[1]):find(query, 1, true))
                and (not status or status == "all" or status == "deferred" or (status == "done" and finished)
                    or (status == "active" and not finished)) then
                copy.chapters[#copy.chapters + 1] = c
            end
        end
        if #copy.chapters > 0 or (g.discovered and query == "" and (not status or status == "all")) then out[#out + 1] = copy end
    end
    return out
end

-- Postup lokace: zažité příběhy kroniky z těch, které v lokaci pro frakci postavy jsou
function K.ZoneProgress(zone)
    local done, total = 0, 0
    for id, q in pairs(Data().quests) do
        if q[3] == zone and K.Chapter(K.ChapterOf(id))
            and (K.Opt("testMode") or K.Opt("others") or (ForMe(q[5]) and FitsMasks(q[7], q[8])) or K.Done(id)) then
            total = total + 1
            if K.Done(id) then done = done + 1 end
        end
    end
    return done, total
end

-- Deník po lokacích a kapitolách. Questy bez platné kapitoly se nezobrazují.
-- Pořadí lokací: nejdřív ty jen se staršími questy (podle levelu), pak podle toho, kdy tam hráč poprvé něco zažil.
function K.Entries(deferred)
    local data = Data()
    local char = Char()
    local byZone = {}
    local function group(zone)
        local g = byZone[zone]
        if not g then
            g = { zone = zone, chapters = {}, byChapter = {}, loose = {}, first = math.huge, level = math.huge,
                  new = 0, count = 0 }
            byZone[zone] = g
        end
        return g
    end
    local function chapterGroup(g, id)
        local c = g.byChapter[id]
        if not c then
            local st = char.chapters[id]
            c = { id = id, entries = {}, first = st and st.t or math.huge, new = 0 }
            if not deferred and st and st.newIntro then c.new = c.new + 1; g.new = g.new + 1 end
            if not deferred and st and st.newOutro then c.new = c.new + 1; g.new = g.new + 1 end
            g.byChapter[id] = c
            g.chapters[#g.chapters + 1] = c
        end
        return c
    end
    local function InView(id)
        return (char.deferredChapters[id] == true) == (deferred == true)
    end
    for id, rec in pairs(char.quests) do
        local q = data.quests[id]
        local cid = data.questChapter[id]
        if cid and InView(cid) and K.Chapter(cid) and type(rec) == "table" and (q or (rec.t and K.Title(id))) and (rec.t or Shown(id))
            and (not rec.alt or K.Opt("others")) then
            local g = group((q and q[3] ~= 0 and q[3]) or rec.z or 0)
            local level = rec.lvl or (q and q[4]) or 0
            local e = { id = id, rec = rec, level = level, t = rec.t or 0 }
            local c = chapterGroup(g, cid)
            c.entries[#c.entries + 1] = e
            if rec.t then c.first = math.min(c.first, rec.t) end
            g.count = g.count + 1
            if rec.t then g.first = math.min(g.first, rec.t) end
            g.level = math.min(g.level, level)
            if rec.new and not deferred then g.new = g.new + 1; c.new = c.new + 1 end
        end
    end
    -- rozehrané kapitoly, ze kterých hráč ještě nic neodevzdal
    for id, ch in pairs(data.chapters) do
        if InView(id) and ChapterShown(id) then
            for _, q in ipairs(ch[4] or {}) do
                if K.QuestInLog(q) then
                    chapterGroup(group(ch[6] or 0), id)
                    break
                end
            end
        end
    end
    for id, st in pairs(char.chapters) do
        local ch = K.Chapter(id)
        if ch and InView(id) and type(st) == "table" and ChapterShown(id) then
            local g = group(ch[6] or 0)
            chapterGroup(g, id)
            if st.t then g.first = math.min(g.first, st.t) end
        end
    end
    if deferred then
        for id in pairs(char.deferredChapters) do
            local ch = K.Chapter(id)
            if ch and ChapterShown(id) then chapterGroup(group(ch[6] or 0), id) end
        end
    else
        for id in pairs(char.unreadQuestIntros) do
            local cid = K.ChapterOf(id)
            local ch = K.Chapter(cid)
            if ch and InView(cid) and Shown(id) then
                local g = group(ch[6] or 0)
                local c = chapterGroup(g,cid)
                local rec = char.quests[id]
                if not (rec and rec.new) then g.new = g.new + 1; c.new = c.new + 1 end
            end
        end
        for id in pairs(char.subzones) do
            local place = data.subzoneIntros[id]
            if place then
                local g = group(place[1]); g.discovered = true
            end
        end
    end
    local function byTime(a, b)
        if a.t ~= b.t then return a.t < b.t end -- starší (bez času) napřed
        if a.level ~= b.level then return a.level < b.level end
        return a.id < b.id
    end
    local out = {}
    for _, g in pairs(byZone) do
        table.sort(g.loose, byTime)
        for _, c in ipairs(g.chapters) do table.sort(c.entries, byTime) end
        table.sort(g.chapters, function(a, b)
            return a.id < b.id
        end)
        out[#out + 1] = g
    end
    table.sort(out, function(a, b)
        if a.first ~= b.first then return a.first < b.first end
        if a.level ~= b.level then return a.level < b.level end
        return K.ZoneName(a.zone) < K.ZoneName(b.zone)
    end)
    return out
end

function K.UnreadCount()
    local n = 0
    for _, group in ipairs(K.Entries()) do n = n + group.new end
    return n + K.UnreadLegends()
end

function K.UnreadLegends()
    local char, n = Char(), 0
    for id in pairs(char.unreadLegends) do
        if K.Legend(id) and LegendUnread(char, id) then n = n + 1 end
    end
    return n
end

-- Nepřečtené legendy od nejnovější (podle času odemčení)
function K.UnreadLegendList()
    local char, list = Char(), {}
    for id in pairs(char.unreadLegends) do
        if K.Legend(id) and LegendUnread(char, id) then list[#list + 1] = id end
    end
    table.sort(list, function(a, b)
        local ta, tb = tonumber(char.legends[a]) or 0, tonumber(char.legends[b]) or 0
        if ta ~= tb then return ta > tb end
        return tostring(a) < tostring(b)
    end)
    return list
end

function K.NewestUnreadLegend()
    return K.UnreadLegendList()[1]
end

-- Read acknowledgements update badges without rerendering the reader or resetting
-- its scroll position. Demo acknowledgements persist separately from real progress.
function K.IsUnread(questID)
    if K.ChapterDeferred(K.ChapterOf(questID)) then return false end
    local char = Char()
    local rec = char.quests[questID]
    return (char.unreadQuestIntros[questID] or (type(rec) == "table" and rec.new)) and true or false
end

local readBatch, readBatchChanged = false, false
local function ReadChanged()
    if readBatch then readBatchChanged = true; return end
    if K.UpdateMinimap then K.UpdateMinimap() end
    if K.UpdateNpcOrb then K.UpdateNpcOrb() end
    if K.OnReadChanged then K.OnReadChanged() end
end

function K.MarkRead(open)
    local char, changed = Char(), false
    local receipts = K.Opt("testMode") and DemoReceipts(true)
    local function Clear(record, field, kind, id)
        if record and record[field] then
            record[field] = nil; changed = true
            if receipts then receipts[kind][id] = true end
        end
    end
    if open.quest then
        if open.part ~= "intro" then Clear(char.quests[open.quest], "new", "quests", open.quest) end
        if open.part ~= "outro" then Clear(char.unreadQuestIntros,open.quest,"questIntros",open.quest) end
    end
    if open.chapter then
        local st = char.chapters[open.chapter]
        if not open.part or open.part == "intro" then Clear(st,"newIntro","intro",open.chapter) end
        if not open.part or open.part == "outro" then Clear(st,"newOutro","outro",open.chapter) end
    end
    if open.subzone then Clear(char.unreadSubzones,open.subzone,"subzones",open.subzone) end
    if open.legend then Clear(char.unreadLegends,open.legend,"legends",open.legend) end
    if open.history and not char.historyRead[open.history] and not K.Opt("testMode") then
        char.historyRead[open.history] = true; changed = true
    end
    if open.holiday and K.HolidayStatus then
        local status = K.HolidayStatus(open.holiday)
        if status and status.active and char.holidayRead[open.holiday] ~= status.key then
            char.holidayRead[open.holiday] = status.key; changed = true
        end
    end
    if open.zone then
        for _,id in ipairs(K.HeardSubzones(open.zone)) do Clear(char.unreadSubzones,id,"subzones",id) end
    end
    if changed then
        ReadChanged()
    end
    return changed
end

function K.MarkClipRead(clip)
    if type(clip) ~= "string" then return end
    local base = clip:gsub("^[mf]%-", "")
    local voice = Voice()
    if voice and voice.BaseClip then base = voice.BaseClip(clip) end
    local quest = base:match("^(%d+)%-summary$")
    if quest then return K.MarkRead({quest=tonumber(quest),part="outro"}) end
    local accepted = base:match("^(%d+)%-accept$")
    if accepted then return K.MarkRead({quest=tonumber(accepted),part="intro"}) end
    local kind,id,part = ParseNarration(base)
    if kind == "c" then return K.MarkRead({chapter=id,part=part}) end
    if kind == "a" then return K.MarkRead({subzone=id}) end
    if kind == "l" then
        -- legenda je doposlouchaná (přehraná = přečtená) až s poslední částí; přerušená zůstává nová
        local clips = K.LegendClips(id)
        local last = clips[#clips]
        if last and voice and voice.BaseClip then last = voice.BaseClip(last) end
        local _, _, lastPart = ParseNarration(last and (last:gsub("^[mf]%-", "")))
        if not lastPart or lastPart == part then return K.MarkLegendPlayed(id) end
        return
    end
    if kind == "h" then return K.MarkRead({history=id}) end
    if kind == "e" and part ~= "announce" then return K.MarkRead({holiday=id}) end
end

function K.MarkAllRead()
    local char = Char()
    readBatch = true
    for id in pairs(char.quests) do K.MarkRead({quest=id}) end
    for id in pairs(char.unreadQuestIntros) do K.MarkRead({quest=id}) end
    for id in pairs(char.chapters) do K.MarkRead({chapter=id}) end
    for id in pairs(char.unreadSubzones) do K.MarkRead({subzone=id}) end
    for id in pairs(char.unreadLegends) do K.MarkRead({legend=id}) end
    readBatch = false
    if readBatchChanged then readBatchChanged = false; ReadChanged() end
end

----------------------------------------------------------------------
-- Pomůcky pro okna: vzhled jako přehrávač dabingu (WowfCZ/VoicePlayer.lua) - kamenný rámeček dialogu
-- s hlavičkou, tmavé vnořené panely se zlatým okrajem, červená tlačítka a hnědý text na pergamenu
----------------------------------------------------------------------

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local GOLD = { 0.8, 0.64, 0.32 }
local GOLD_DIM = { 0.5, 0.41, 0.23 }
local GOLD_TEXT = { 0.92, 0.76, 0.43 }
local LIGHT = { 0.93, 0.89, 0.8 }  -- světlý text na tmavém podkladu
local BACKDROP_MAIN = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}
-- kartička: stejný kamenný rámeček, jen subtilnější
local BACKDROP_TOAST = {
    bgFile = BACKDROP_MAIN.bgFile,
    edgeFile = BACKDROP_MAIN.edgeFile,
    tile = true, tileSize = 32, edgeSize = 24,
    insets = { left = 8, right = 8, top = 8, bottom = 8 },
}
local BACKDROP_INSET = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local function Font(fs, size, flags)
    fs:SetFont(FONT, size, flags or "")
end

local function Text(parent, size, color, shadow)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    Font(fs, size)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if color then fs:SetTextColor(color[1], color[2], color[3]) end
    if shadow then
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    end
    return fs
end

-- Vnořený panel s tmavým podkladem a tlumeným zlatým okrajem
local function Inset(parent)
    local box = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    box:SetBackdrop(BACKDROP_INSET)
    box:SetBackdropColor(0, 0, 0, 0.55)
    box:SetBackdropBorderColor(GOLD_DIM[1], GOLD_DIM[2], GOLD_DIM[3], 1)
    return box
end

-- Ikona v zarámovaném čtverci (jako portrét v přehrávači); framed = zlatý rámeček stránky kroniky
local function IconBox(parent, size)
    local box = Inset(parent)
    box:SetSize(size, size)
    box:SetBackdropColor(0, 0, 0, 0.9)
    box:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
    box.icon = box:CreateTexture(nil, "ARTWORK")
    box.icon:SetPoint("TOPLEFT", 3, -3)
    box.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    box.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    return box
end

local buttonFonts
local function ButtonFonts()
    if buttonFonts then return buttonFonts end
    buttonFonts = {}
    for i, c in ipairs({ GOLD_TEXT, { 1, 1, 1 }, { 0.5, 0.5, 0.5 } }) do
        local font = CreateFont("WowfCZ_KronikaButtonFont" .. i)
        font:SetFont(FONT, 12, "")
        font:SetTextColor(c[1], c[2], c[3])
        font:SetShadowColor(0, 0, 0, 1)
        font:SetShadowOffset(1, -1)
        buttonFonts[i] = font
    end
    return buttonFonts
end

-- Klasické červené herní tlačítko (UIPanelButtonTemplate)
local function RedButton(parent, label, width)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    local fonts = ButtonFonts()
    b:SetNormalFontObject(fonts[1])
    b:SetHighlightFontObject(fonts[2])
    b:SetDisabledFontObject(fonts[3])
    b:SetText(label)
    b.SetEnabledLook = function(self, enabled)
        if enabled then self:Enable() else self:Disable() end
    end
    return b
end

function K.CzechTooltipFont()
    if ns.UseFrizTooltip then ns.UseFrizTooltip(GameTooltip) end
end

local function PositionLock(f, opts, key, x, y, savePosition, buttonFactory)
    local b = (buttonFactory or RedButton)(f, " ", 24)
    b:SetPoint("TOPRIGHT", x, y)
    local parts = {}
    if not b.SetLocked then -- tlačítko bez vlastní kresby zámku: složit zámek z obdélníčků
        for i, rect in ipairs({ { 10, 7, 0, -3 }, { 8, 2, 0, 5 }, { 2, 5, -3, 2 }, { 2, 5, 3, 2 } }) do
            local t = b:CreateTexture(nil, "OVERLAY")
            t:SetSize(rect[1], rect[2])
            t:SetPoint("CENTER", rect[3], rect[4])
            t:SetColorTexture(1, 0.82, 0)
            parts[i] = t
        end
    end
    local function Update()
        local locked = opts[key] == true
        f:SetMovable(not locked)
        if b.SetLocked then
            b:SetLocked(locked)
            return
        end
        parts[3]:SetShown(locked)
        if locked then b:LockHighlight() else b:UnlockHighlight() end
    end
    b:SetScript("OnClick", function()
        f:StopMovingOrSizing()
        savePosition(f)
        opts[key] = not opts[key]
        Update()
        GameTooltip:Hide()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(opts[key] and "Odemknout polohu" or "Zamknout polohu")
        GameTooltip:AddLine("Zámek brání přesouvání a změně velikosti okna.", 1, 1, 1, true)
        K.CzechTooltipFont()
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Update()
    return b
end

-- Ukazatel postupu: tmavý žlábek se zlatými hroty, frakční výplň a vpravo štítek s živým textem.
-- Díly progress_frame: levý hrot | žlábek | levý okraj štítku | střed štítku (podle textu) | pravý hrot.
local function KindOf(icon)
    return icon == CHAPTER_ICON and "chapter" or icon == ZONE_ICON and "zone" or icon == LEGEND_ICON and "legend"
        or "quest"
end

local function Hex(c)
    return ("|cff%02x%02x%02x"):format(math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end

----------------------------------------------------------------------
-- Kartička (shrnutí, kapitola, lokace). Víc kartiček naráz čeká ve frontě, ukazují se postupně.
-- Celá na kameni jako přehrávač dabingu: ikona, druh a název (zlatě), pod tím text v tmavém panelu, který
-- se posouvá s vypravěčem. Jde přesunout tažením, roztáhnout úchytem vpravo dole a minimalizovat;
-- pozice, velikost i minimalizace se ukládají do WowfCZ_KronikaDB.opts.toast.
----------------------------------------------------------------------

Toast = { queue = {} }
local TOAST_PAD, TOAST_ICON = 14, 40
local TOAST_HEAD = TOAST_PAD + TOAST_ICON -- kámen s ikonou a názvem
local TOAST_W, TOAST_BODY = 400, 200      -- výchozí šířka okna a nejvyšší výška textu
local TOAST_MIN_W, TOAST_MAX_W = 300, 800
local TOAST_MIN_BODY, TOAST_MAX_BODY = 60, 600
local GRIP_TEX = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber"

local function ToastOpts()
    local opts = DB().opts
    opts.toast = type(opts.toast) == "table" and opts.toast or {}
    return opts.toast
end

local function ToastSize()
    local o = ToastOpts()
    local w = math.max(TOAST_MIN_W, math.min(TOAST_MAX_W, tonumber(o.width) or TOAST_W))
    local body = math.max(TOAST_MIN_BODY, math.min(TOAST_MAX_BODY, tonumber(o.body) or TOAST_BODY))
    return w, body
end

local function SaveToastPosition(f)
    local point, _, relPoint, x, y = f:GetPoint()
    ToastOpts().pos = { point, relPoint, x, y }
end

-- rozložení podle šířky, výšky textu a minimalizace
local function ToastLayout(f)
    local w, maxBody = ToastSize()
    local mini = ToastOpts().mini == true
    f:SetWidth(w)
    local textW = w - TOAST_PAD - TOAST_ICON - 10 - 92 -- vpravo zámek, minimalizace a křížek
    f.label:SetWidth(textW)
    f.title:SetWidth(textW)
    for _, region in ipairs(f.fullOnly) do region:SetShown(not mini) end
    f.miniBar:SetShown(not mini)
    for _, t in ipairs(f.miniPlus) do t:SetShown(mini) end
    if mini then
        f:SetHeight(TOAST_HEAD + TOAST_PAD)
        return
    end
    f.bodyBox:SetWidth(w - 2 * TOAST_PAD)
    f.bodyChild:SetWidth(w - 2 * TOAST_PAD - 16)
    f.body:SetWidth(w - 2 * TOAST_PAD - 20)
    local textH = f.body:GetStringHeight() + 4
    f.bodyChild:SetHeight(textH)
    local boxH = math.min(textH, maxBody) + 14
    f.bodyBox:SetHeight(boxH)
    local range = math.max(0, textH - (boxH - 14))
    f.scroll:SetVerticalScroll(math.min(f.scroll:GetVerticalScroll(), range))
    f:SetHeight(TOAST_HEAD + 8 + boxH + 6 + 22 + 12)
end

local function CreateToast()
    local f = CreateFrame("Frame", "WowfCZ_KronikaToast", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(TOAST_W, 120)
    local pos = ToastOpts().pos
    if type(pos) == "table" and pos[1] then
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(ToastOpts().locked ~= true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if ToastOpts().locked ~= true then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveToastPosition(self)
    end)
    f:SetBackdrop(BACKDROP_TOAST)
    f:SetBackdropColor(1, 1, 1, 1)

    local iconBox = IconBox(f, TOAST_ICON)
    iconBox:SetPoint("TOPLEFT", TOAST_PAD, -TOAST_PAD)
    f.icon = iconBox.icon
    f.label = Text(f, 10, GOLD, true)
    f.label:SetPoint("TOPLEFT", iconBox, "TOPRIGHT", 10, -3)
    f.label:SetWordWrap(false)
    f.title = Text(f, 17, GOLD_TEXT, true)
    f.title:SetPoint("TOPLEFT", f.label, "BOTTOMLEFT", 0, -4)
    f.title:SetWordWrap(false)

    -- text v tmavém panelu (kolečkem myši se posouvá; jinak jede s vypravěčem)
    f.bodyBox = Inset(f)
    f.bodyBox:SetPoint("TOPLEFT", TOAST_PAD, -(TOAST_HEAD + 8))
    f.scroll = CreateFrame("ScrollFrame", nil, f.bodyBox)
    f.scroll:SetPoint("TOPLEFT", 7, -7)
    f.scroll:SetPoint("BOTTOMRIGHT", -7, 7)
    f.bodyChild = CreateFrame("Frame", nil, f.scroll)
    f.bodyChild:SetSize(10, 10)
    f.scroll:SetScrollChild(f.bodyChild)
    f.body = Text(f.bodyChild, 14, LIGHT, true)
    f.body:SetPoint("TOPLEFT", 2, -1)
    f.body:SetSpacing(2)
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = math.max(0, f.bodyChild:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 18)))
        f.manualScroll = true
    end)

    f.open = RedButton(f, "Otevřít kroniku", 124)
    f.open:SetPoint("BOTTOMRIGHT", -TOAST_PAD - 12, 12)
    f.open:SetScript("OnClick", function()
        local open = f.card and f.card.open
        f:Hide()
        Journal.Open(open)
    end)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(28, 28)
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() f:Hide() end)
    f.lock = PositionLock(f, ToastOpts(), "locked", -60, -7, SaveToastPosition)

    -- minimalizace vlevo od křížku: zůstane jen ikona a název
    local mini = RedButton(f, " ", 24)
    mini:SetPoint("TOPRIGHT", -32, -7)
    f.miniBar = mini:CreateTexture(nil, "OVERLAY")
    f.miniBar:SetSize(9, 2)
    f.miniBar:SetPoint("CENTER", 0, -3)
    f.miniBar:SetColorTexture(1, 0.82, 0)
    f.miniPlus = {}
    for _, size in ipairs({ { 9, 2 }, { 2, 9 } }) do
        local t = mini:CreateTexture(nil, "OVERLAY")
        t:SetSize(size[1], size[2])
        t:SetPoint("CENTER")
        t:SetColorTexture(1, 0.82, 0)
        f.miniPlus[#f.miniPlus + 1] = t
    end
    mini:SetScript("OnClick", function()
        local o = ToastOpts()
        o.mini = not o.mini or nil
        ToastLayout(f)
    end)

    -- úchyt pro roztažení: doprava širší okno, dolů vyšší text
    f.grip = CreateFrame("Button", nil, f)
    f.grip:SetSize(16, 16)
    f.grip:SetPoint("BOTTOMRIGHT", -6, 6)
    f.grip:SetFrameLevel(f:GetFrameLevel() + 10)
    f.grip:SetNormalTexture(GRIP_TEX .. "-Up")
    f.grip:SetHighlightTexture(GRIP_TEX .. "-Highlight")
    f.grip:SetPushedTexture(GRIP_TEX .. "-Down")
    f.grip:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or ToastOpts().locked == true then return end
        -- ukotvit levý horní roh, ať se okno roztahuje jen doprava a dolů
        local left, top = f:GetLeft(), f:GetTop()
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        local scale = f:GetEffectiveScale()
        local x, y = GetCursorPosition()
        local w, body = ToastSize()
        self.start = { x = x / scale, y = y / scale, width = w, body = body }
        self:SetScript("OnUpdate", function()
            local cx, cy = GetCursorPosition()
            local o = ToastOpts()
            o.width = math.floor(math.max(TOAST_MIN_W,
                math.min(TOAST_MAX_W, self.start.width + cx / scale - self.start.x)))
            o.body = math.floor(math.max(TOAST_MIN_BODY,
                math.min(TOAST_MAX_BODY, self.start.body + self.start.y - cy / scale)))
            ToastLayout(f)
        end)
    end)
    f.grip:SetScript("OnMouseUp", function(self)
        if not self.start then return end
        self:SetScript("OnUpdate", nil)
        self.start = nil
        SaveToastPosition(f)
    end)

    f.fullOnly = { f.bodyBox, f.open, f.grip }
    f:SetScript("OnHide", function() C_Timer.After(0.3, Toast.Next) end)
    f:SetScript("OnUpdate", function(self, dt)
        local voice = Voice()
        local clip = self.card and self.card.clip
        -- text jede s vypravěčem (první a poslední vteřinu stojí), dokud hráč neposune kolečkem
        if clip and voice and voice.current == clip and voice.IsPlaying() and not self.manualScroll
            and voice.now and voice.Elapsed then
            local length = voice.now.length or 0
            local range = math.max(0, self.bodyChild:GetHeight() - self.scroll:GetHeight())
            if length > 2 and range > 0 then
                local progress = math.max(0, math.min(1, (voice.Elapsed() - 1) / (length - 2)))
                self.scroll:SetVerticalScroll(range * progress)
            end
        end
        if self:IsMouseOver() or self.grip.start then
            self.hideAt = math.max(self.hideAt, GetTime() + 2)
            self:SetAlpha(1)
            return
        end
        if clip and voice and (voice.current == clip or voice.QueuePos and voice.QueuePos(clip)) then
            self.hideAt = math.max(self.hideAt, GetTime() + 2) -- dokud vypravěč čte (nebo na něj čeká)
        end
        if GetTime() > self.hideAt then
            local alpha = self:GetAlpha() - dt * 0.8
            if alpha <= 0 then self:Hide() else self:SetAlpha(alpha) end
        end
    end)
    f:Hide()
    return f
end

local function ShowCard(card)
    local f = Toast.frame or CreateToast()
    Toast.frame = f
    f.card = card
    f.icon:SetTexture(card.icon or BOOK_ICON)
    local accent = ACCENT[KindOf(card.icon)]
    f.label:SetText(Hex(accent) .. card.label .. "|r" .. (card.clip and "|cff9d9d9d  ·  čte vypravěč|r" or ""))
    f.title:SetText(card.title or "")
    f.body:SetText(card.body or "")
    f.scroll:SetVerticalScroll(0)
    f.manualScroll = false
    ToastLayout(f)
    f.hideAt = GetTime() + math.max(TOAST_MIN, #(card.body or "") / 18)
    f:SetAlpha(1)
    f:Show()
end

function Toast.Show(card)
    if Toast.frame and Toast.frame:IsShown() then
        table.insert(Toast.queue, card)
    else
        ShowCard(card)
    end
end

function Toast.Next()
    if (Toast.frame and Toast.frame:IsShown()) or #Toast.queue == 0 then return end
    ShowCard(table.remove(Toast.queue, 1))
end

----------------------------------------------------------------------
-- Upozornění na nový záznam v kronice: kartička uprostřed obrazovky ve stejném vzhledu jako oznámení
-- bestiáře (WowfCZ_Bestiar/Toast.lua) - tmavě hnědý podklad, ikona, šedý druh záznamu, zlatý název a řádek
-- s nápovědou. Legendy mají zlatý rámeček. Kliknutí otevře záznam v kronice, pravé tlačítko ho zavře,
-- jinak po chvíli zmizí (dokud je nad ním myš, zůstane). Víc záznamů naráz se ukazuje postupně.
----------------------------------------------------------------------

Alert = { queue = {} }
K.Alert = Alert
local ALERT_TIME, ALERT_QUEUED, ALERT_FADE = 6, 3, 1 -- s: zobrazení, zkrácené při čekající frontě, mizení
local ALERT_W, ALERT_TEXT_W = 370, 296
local ALERT_TITLE = {
    ["KRONIKA"] = "Nový záznam v kronice",
    ["NOVÁ KAPITOLA"] = "Nová kapitola v kronice",
    ["KAPITOLA DOKONČENA"] = "Kapitola dokončena",
    ["MÍSTO"] = "Nové místo v kronice",
    ["OBLAST"] = "Nové místo v kronice",
    ["DUNGEON"] = "Nový dungeon v kronice",
    ["SVÁTEK"] = "Začal svátek",
    ["UDÁLOST"] = "Právě probíhá",
}
local BORDER, BORDER_SPECIAL = { 0.49, 0.45, 0.40 }, { 0.72, 0.57, 0.23 }

local function AlertLayout(f)
    local height = 30 + f.title:GetStringHeight() + f.name:GetStringHeight()
        + (f.detail:IsShown() and f.detail:GetStringHeight() + 4 or 0)
    f:SetHeight(math.max(64, math.ceil(height)))
end

local function AlertCount(f)
    local waiting = #Alert.queue
    f.name:SetText((f.entry.name or "") .. (waiting > 0 and ("  |cff9a8f7d(+" .. waiting .. " další)|r") or ""))
    AlertLayout(f)
end

local function CreateAlert()
    local f = CreateFrame("Button", "WowfCZ_KronikaAlert", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(ALERT_W, 64)
    f:SetPoint("TOP", UIParent, "TOP", 0, -150)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        f:SetBackdropColor(0.08, 0.065, 0.05, 0.95)
    end
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(44, 44)
    f.icon:SetPoint("TOPLEFT", 10, -10)
    f.title = f:CreateFontString(nil, "OVERLAY")
    Font(f.title, 12)
    f.title:SetTextColor(0.62, 0.57, 0.48)
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -2)
    f.title:SetWidth(ALERT_TEXT_W)
    f.title:SetJustifyH("LEFT")
    f.name = f:CreateFontString(nil, "OVERLAY")
    Font(f.name, 16)
    f.name:SetTextColor(0.80, 0.70, 0.48)
    f.name:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.name:SetWidth(ALERT_TEXT_W)
    f.name:SetJustifyH("LEFT")
    f.detail = f:CreateFontString(nil, "OVERLAY")
    Font(f.detail, 11)
    f.detail:SetTextColor(0.78, 0.72, 0.62)
    f.detail:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
    f.detail:SetWidth(ALERT_TEXT_W)
    f.detail:SetJustifyH("LEFT")
    f.detail:SetWordWrap(true)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnClick", function(self, button)
        local open = self.entry and self.entry.open
        if button == "RightButton" then
            wipe(Alert.queue) -- pravé tlačítko zavře i čekající upozornění (v deníku zůstanou)
            self:Hide()
            return
        end
        self:Hide()
        Journal.Open(open)
    end)
    f:SetScript("OnHide", function() C_Timer.After(0.25, Alert.Next) end)
    f:SetScript("OnUpdate", function(self)
        if not self.hideAt then return end
        if self:IsMouseOver() then
            self.hideAt = math.max(self.hideAt, GetTime() + ALERT_FADE + 1)
            self:SetAlpha(1)
            return
        end
        local left = self.hideAt - GetTime()
        if left <= 0 then
            self.hideAt = nil
            self:Hide()
        elseif left < ALERT_FADE then
            self:SetAlpha(left / ALERT_FADE)
        end
    end)
    f:Hide()
    return f
end

local function ShowAlert(entry)
    local f = Alert.frame or CreateAlert()
    Alert.frame = f
    f.entry = entry
    f.icon:SetTexture(entry.icon or BOOK_ICON)
    f.title:SetText(entry.title or ALERT_TITLE.KRONIKA)
    f.detail:SetText(entry.detail or "")
    f.detail:SetShown(entry.detail ~= nil)
    AlertCount(f)
    local border = entry.special and BORDER_SPECIAL or BORDER
    if f.SetBackdropBorderColor then f:SetBackdropBorderColor(border[1], border[2], border[3], 1) end
    f.hideAt = GetTime() + (#Alert.queue > 0 and ALERT_QUEUED or ALERT_TIME)
    -- Svítí-li zrovna kartička bestiáře (stejné místo nahoře), postavit se pod ni. Pevná poloha, ne kotva
    -- na ni - jinak by se kartičky mohly navzájem zakotvit do kruhu.
    local other = _G.WowfCZ_BestiarToast
    local below = other and other:IsShown() and other:GetBottom()
    f:ClearAllPoints()
    if below then f:SetPoint("TOP", UIParent, "BOTTOM", 0, below - 6)
    else f:SetPoint("TOP", UIParent, "TOP", 0, -150) end
    f:SetAlpha(1)
    f:Show()
    if PlaySound and SOUNDKIT then
        local sound = SOUNDKIT.IG_ABILITY_PAGE_TURN or SOUNDKIT.IG_QUEST_LOG_OPEN
        if sound then pcall(PlaySound, sound) end
    end
end

-- entry = { icon, title (druh záznamu), name (název), detail (nepovinné), open (co otevřít v deníku), special }
function Alert.Show(entry)
    if not K.Opt("alert") then return end
    local f = Alert.frame
    if f and f:IsShown() then
        table.insert(Alert.queue, entry)
        AlertCount(f)
        f.hideAt = math.min(f.hideAt or 0, GetTime() + ALERT_QUEUED) -- ať fronta nečeká dlouho
        return
    end
    ShowAlert(entry)
end

function Alert.Next()
    if (Alert.frame and Alert.frame:IsShown()) or #Alert.queue == 0 then return end
    ShowAlert(table.remove(Alert.queue, 1))
end

-- Upozornění k události kroniky (kartička z Narrate)
function Alert.FromCard(card)
    local hint = "Klikni pro otevření kroniky"
    Alert.Show({ icon = card.icon, title = ALERT_TITLE[card.label], name = card.title,
                 detail = card.clip and ("|cffd8b25aČte vypravěč|r · " .. hint) or hint, open = card.open })
end

function Alert.Legend(id, speaking, title)
    local hint = "Klikni pro otevření legendy"
    Alert.Show({ icon = LEGEND_ICON, title = title or "Nová legenda v kronice", name = K.LegendName(id),
                 detail = (speaking and "|cffd8b25aČte vypravěč|r · " or "") .. hint .. " (čeká i v knížce příběhů)",
                 open = { legend = id },
                 special = true })
end

function Alert.Hide()
    wipe(Alert.queue)
    if Alert.frame then Alert.frame:Hide() end
end

----------------------------------------------------------------------
Journal = {}
K.Journal = Journal -- Book.lua supplies the only journal layout.

----------------------------------------------------------------------
-- Tlačítko u minimapy (přetažením se posouvá po okraji)
----------------------------------------------------------------------

local minimapButton

local function PlaceMinimapButton()
    local angle = math.rad(DB().opts.minimapAngle or 200)
    -- na vnějším okraji minimapy podle její skutečné velikosti (klient i addony ji mohou zvětšit)
    local radius = (Minimap:GetWidth() or 140) / 2 + 10
    local x, y = math.cos(angle), math.sin(angle)
    if GetMinimapShape and GetMinimapShape() == "SQUARE" then -- hranatá minimapa: po obvodu čtverce
        local edge = math.max(math.abs(x), math.abs(y))
        x, y = x / edge, y / edge
    end
    minimapButton.kronikaPlacing = true
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
    minimapButton.kronikaPlacing = nil
    minimapButton.kronikaMovedByOther = nil
end

local function CreateMinimapButton()
    local b = CreateFrame("Button", "WowfCZ_KronikaMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -5)
    icon:SetTexture(BOOK_ICON)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b.badge = b:CreateFontString(nil, "OVERLAY")
    Font(b.badge, 11, "OUTLINE")
    b.badge:SetPoint("BOTTOMRIGHT", -2, 3)
    b.badge:SetTextColor(0.5, 1, 0.4)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick", function(self, button)
        if button ~= "RightButton" then return Journal.Toggle() end
        -- menu sdílené s WowfCZ (Nahlásit chybu, nastavení addonu); starší WowfCZ ho nemá
        if WowfCZ and WowfCZ.MinimapMenu then
            WowfCZ.MinimapMenu(self, { { "Otevřít deník", Journal.Toggle, BOOK_ICON },
                { "Nastavení Kroniky", K.OpenOptions, "Interface\\Icons\\INV_Misc_Gear_01" } })
        else
            K.OpenOptions()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            DB().opts.minimapAngle = math.deg(math.atan2(py / scale - my, px / scale - mx))
            PlaceMinimapButton()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Kronika")
        local unread = K.UnreadCount()
        GameTooltip:AddLine(unread > 0 and ("Nepřečtené příběhy: " .. unread) or "Deník tvého příběhu", 1, 1, 1)
        GameTooltip:AddLine("Klik: otevřít deník  ·  pravý klik: menu (nastavení, nahlásit chybu)  ·  táhnout: posunout",
            0.7, 0.7, 0.7)
        K.CzechTooltipFont()
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Tlačítko mohou přesouvat jiné addony (správci tlačítek u minimapy) - pak ho už nevracíme na okraj.
    local function MovedBySomeone(self)
        if not self.kronikaPlacing then self.kronikaMovedByOther = true end
    end
    hooksecurefunc(b, "SetPoint", MovedBySomeone)
    hooksecurefunc(b, "ClearAllPoints", MovedBySomeone)
    hooksecurefunc(b, "SetParent", MovedBySomeone)
    Minimap:HookScript("OnSizeChanged", function()
        if not b.kronikaMovedByOther then PlaceMinimapButton() end
    end)
    return b
end

function K.UpdateMinimap()
    -- u minimapy jen jedno tlačítko: s naším se schová to z WowfCZ (Nahlásit chybu je v našem menu)
    if WowfCZ and WowfCZ.SetMinimapCovered then WowfCZ.SetMinimapCovered(K.Opt("minimap")) end
    if not K.Opt("minimap") then
        if minimapButton then minimapButton:Hide() end
        return
    end
    if not minimapButton then -- umístit jen při vytvoření; volá se při každé změně počtu nepřečtených
        minimapButton = CreateMinimapButton()
        PlaceMinimapButton()
    end
    local unread = K.UnreadCount()
    minimapButton.badge:SetText(unread > 0 and K.Opt("minimapBadge") and tostring(unread) or "")
    minimapButton:Show()
end

----------------------------------------------------------------------
-- Nastavení (Options -> AddOns -> WoWF.cz – Kronika, nebo pravý klik na knihu)
----------------------------------------------------------------------

local optionsCategory
-- Skupiny podle událostí. needs = nadřazené volby; když je některá vypnutá, volba zešedne.
-- sub = odsazená podvolba události.
local OPTIONS = {
    { header = "Obecné" },
    { "voice", "Předčítání kroniky", "Hlavní vypínač hlasu vypravěče, i pro ruční přehrávání z deníku. "
        .. "Co se má číst samo, vybereš u jednotlivých událostí níže." },
    { "narrationDelay", "Prodleva před čtením", "Kolik sekund vypravěč počká na klid po questu nebo promluvě NPC, "
        .. "než začne číst kroniku.", choices = { 2, 4, 6, 8, 10 }, needs = { "voice" } },
    { "popup", "Kartička, když se nic nečte", "Text události ukáže na kartičce, když se nepředčítá (čtení je "
        .. "vypnuté nebo chybí nahrávka). Při předčítání stačí okno přehrávače." },
    { "alert", "Upozornění na nový záznam", "Uprostřed obrazovky krátce ukáže, že v kronice přibyl záznam "
        .. "(příběh questu, kapitola, místo, dungeon nebo legenda). Kliknutím ho otevřeš, pravým tlačítkem zavřeš." },
    { header = "Kapitoly" },
    { "chapters", "Oznamovat začátek a konec kapitol", "Úvod při prvním questu nové kapitoly a závěr po jejím "
        .. "dokončení. Vypnuto = kapitoly se jen tiše zapíšou do deníku." },
    { "readChapterIntros", "Číst úvod kapitoly", "Hlas vypravěče na začátku kapitoly.", needs = { "chapters", "voice" }, sub = true },
    { "readChapterOutros", "Číst závěr kapitoly", "Hlas vypravěče po dokončení kapitoly.", needs = { "chapters", "voice" }, sub = true },
    { header = "Podlokace" },
    { "zones", "Oznamovat příchod do podlokace", "Při prvním příchodu na místo jako Valley of Trials se dozvíš, kde jsi, "
        .. "kdo tu žije a co tu hrozí. Vypnuto = místo se neoznámí ani nezapíše do deníku." },
    { "readSubzones", "Číst úvod podlokace", "Hlas vypravěče při prvním příchodu na místo s vlastním příběhem.",
        needs = { "zones", "voice" }, sub = true },
    { header = "Dungeony a raidy" },
    { "dungeons", "Oznamovat vstup do dungeonu", "Při prvním vstupu do dungeonu nebo raidu se dozvíš, kam vstupuješ, "
        .. "kdo tu vládne a co tu hrozí. Úvod se zapíše do deníku u lokace, kde je vstup. Vypnuto = nic se neoznámí "
        .. "ani nezapíše." },
    { "readDungeons", "Číst úvod dungeonu", "Hlas vypravěče při prvním vstupu do dungeonu nebo raidu.",
        needs = { "dungeons", "voice" }, sub = true },
    { header = "Legendy" },
    { "legends", "Oznamovat nové legendy", "Když se někdo zmíní o postavě nebo události z dějin světa (nebo přijdeš "
        .. "na místo, o kterém legenda je), legenda se odemkne v deníku (záložka Legendy) a ukáže se kartička. "
        .. "Vypnuto = legendy se odemykají potichu." },
    { "readLegends", "Hned číst novou legendu", "Hlas vypravěče přečte novou legendu celou (až 4 minuty). Jinak si ji "
        .. "pustíš z deníku, až se ti to hodí.", needs = { "legends", "voice" }, sub = true },
    { "storyOrb", "Knížka příběhů na obrazovce", "Knížka ukazuje nové legendy a příběhy vybrané postavy, kliknutím "
        .. "vybereš, co si poslechnout. Vypnuto = knížka se schová, nabídku otevřeš klávesovou zkratkou "
        .. "(WoWF.cz – Kronika) nebo příkazem /kronika pribehy." },
    { "storyMenuSide", "Nabídka knížky příběhů", "Na kterou stranu od knížky se otevře nabídka příběhů. Podle místa = "
        .. "tam, kde je na obrazovce víc prostoru.", choices = { "right", "left", "auto" },
        labels = { "Vpravo", "Vlevo", "Podle místa" }, needs = { "storyOrb" }, sub = true },
    { header = "Svátky" },
    { "holidays", "Oznamovat svátky", "Když ve hře začne svátek nebo událost (Feast of Winter Veil, Darkmoon Faire…), "
        .. "při prvním přihlášení se jednou ukáže kartička s ohlášením (na účtu jednou za termín, ne na každé postavě). "
        .. "Nedělní rybářská soutěž ve Stranglethornu se neohlašuje. Vše o svátku najdeš v deníku na záložce Svátky." },
    { "readHolidays", "Číst ohlášení svátku", "Hlas vypravěče přečte krátké ohlášení. Celé vyprávění o svátku si "
        .. "pustíš z deníku.", needs = { "holidays", "voice" }, sub = true },
    { "openHolidays", "Otevřít kroniku na svátku", "Když probíhá svátek, který máš v tomhle termínu ještě "
        .. "nepřečtený, kronika se po přihlášení otevře na jeho stránce - jednou za termín (otevřením se svátek "
        .. "přečte).", needs = { "holidays" }, sub = true },
    { header = "Shrnutí questů" },
    { "readSummaries", "Číst shrnutí po odevzdání questu", "Příběh questu se do deníku zapíše vždy. Bez čtení ho "
        .. "uvidíš na kartičce jen se zapnutou volbou „Kartička, když se nic nečte“.", needs = { "voice" } },
    { header = "Deník" },
    { "minimap", "Tlačítko u minimapy", "Kniha u minimapy otevře deník; jinak /kronika." },
    { "minimapBadge", "Počet nepřečtených u tlačítka", "Číslo u knihy ukazuje, kolik příběhů v deníku čeká na "
        .. "přečtení. Vypnuto = tlačítko bez čísla (počet uvidíš v tooltipu).", needs = { "minimap" }, sub = true },
    { header = "Postavy na účtu" },
    -- implied = volba, ze které tahle plyne: když je zapnutá, políčko je zaškrtnuté a zešedlé
    { "accountOnce", "Každý příběh jen jednou na účtu", "Shrnutí questu, kapitolu, místo nebo dungeon, které už "
        .. "jiná tvá postava slyšela nebo si přečetla, a legendu, kterou doposlouchala, vypravěč znovu nečte ani "
        .. "nehlásí - jen se tiše zapíšou do deníku, odkud si je kdykoli pustíš. Knížka příběhů je nenabízí.",
        implied = "accountWide" },
    { "accountWide", "Společná kronika pro celý účet", "Všechny tvé postavy píšou do jednoho deníku: kapitoly, "
        .. "místa, legendy i co je přečtené mají společné, takže každý příběh uslyšíš jen jednou. Při zapnutí se "
        .. "deníky postav sloučí; po vypnutí má každá postava zase svůj deník, jaký byl před zapnutím." },
    { "others", "Příběhy jiných postav", "Deník ukáže i kapitoly a questy tvých ostatních postav na účtu a příběhy, "
        .. "které tvá postava nedostane (jiná frakce, třída či rasa)." },
}

local function OptionUsable(o)
    for _, key in ipairs(o.needs or {}) do
        if not K.Opt(key) then return false end
    end
    return true
end

local function CreateOptions()
    local panel = CreateFrame("Frame")
    panel.name = "WoWF.cz – Kronika"
    panel:Hide()
    local title = Text(panel, 16, { 1, 0.82, 0 })
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("WoWF.cz – Kronika")
    -- Voleb je víc, než se vejde do okna nastavení - obsah se posouvá.
    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -44)
    scroll:SetPoint("BOTTOMRIGHT", -30, 8)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(600, 1)
    scroll:SetScrollChild(content)
    local checks, rows = {}, {}
    local function RefreshAll() for _, refresh in ipairs(checks) do refresh() end end
    for _, o in ipairs(OPTIONS) do
        if o.header then
            local header = Text(content, 14, { 1, 0.82, 0 })
            header:SetText(o.header)
            rows[#rows + 1] = { header = header }
        elseif o.choices then
            -- Výběr z několika hodnot: řada tlačítek, zvolené zůstane zvýrazněné.
            local key = o[1]
            local label = Text(content, 13, { 1, 1, 1 })
            label:SetText(o[2])
            local hint = Text(content, 11, { 0.6, 0.6, 0.6 })
            hint:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
            hint:SetText(o[3])
            local buttons, prev = {}, nil
            for i, value in ipairs(o.choices) do
                local b = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
                -- labels = slovní volby; bez nich jsou to sekundy
                b:SetSize(o.labels and 96 or 44, 20)
                b:SetText(o.labels and o.labels[i] or (value .. " s"))
                if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("LEFT", label, "RIGHT", 12, 0) end
                b:SetScript("OnClick", function()
                    K.SetOpt(key, value)
                    RefreshAll()
                end)
                buttons[#buttons + 1], prev = b, b
                b.value = value
            end
            checks[#checks + 1] = function()
                local usable, current = OptionUsable(o), K.Opt(key)
                if not o.labels then current = tonumber(current) end
                for _, b in ipairs(buttons) do
                    if usable then b:Enable() else b:Disable() end
                    if b.value == current then b:LockHighlight() else b:UnlockHighlight() end
                end
                local shade = usable and 1 or 0.5
                label:SetTextColor(shade, shade, shade)
            end
            rows[#rows + 1] = { label = label, hint = hint, indent = o.sub and 24 or 0 }
        else
            local key = o[1]
            local cb = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
            local label = Text(content, 13, { 1, 1, 1 })
            label:SetPoint("LEFT", cb, "RIGHT", 4, 1)
            label:SetText(o[2])
            local hint = Text(content, 11, { 0.6, 0.6, 0.6 })
            hint:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -2)
            hint:SetText(o[3])
            -- Přepnutí nadřazené volby hned zešedí nebo povolí podřízené.
            cb:SetScript("OnClick", function(self)
                K.SetOpt(key, self:GetChecked() and true or false)
                RefreshAll()
            end)
            checks[#checks + 1] = function()
                local implied = o.implied and K.Opt(o.implied)
                local usable = OptionUsable(o) and not implied
                cb:SetChecked(implied or K.Opt(key))
                if usable then cb:Enable() else cb:Disable() end
                local shade = usable and 1 or 0.5
                label:SetTextColor(shade, shade, shade)
            end
            rows[#rows + 1] = { cb = cb, hint = hint, indent = o.sub and 24 or 0 }
        end
    end
    -- Rozložení až podle skutečné šířky: zalomené popisky posunou další řádky níž.
    local function Layout()
        local width = math.max(300, (scroll:GetWidth() or 600))
        content:SetWidth(width)
        local y = -4
        for _, row in ipairs(rows) do
            if row.header then
                y = y - 8
                row.header:ClearAllPoints()
                row.header:SetPoint("TOPLEFT", 18, y)
                y = y - 24
            elseif row.label then
                local x = 16 + row.indent
                row.label:ClearAllPoints()
                row.label:SetPoint("TOPLEFT", x + 30, y - 6) -- zarovnat s popisky zaškrtávacích políček
                row.hint:SetWidth(width - x - 80)
                y = y - math.max(34, 30 + (row.hint:GetStringHeight() or 13)) - 6
            else
                local x = 16 + row.indent
                row.cb:ClearAllPoints()
                row.cb:SetPoint("TOPLEFT", x, y)
                row.hint:SetWidth(width - x - 50)
                y = y - math.max(34, 24 + (row.hint:GetStringHeight() or 13)) - 6
            end
        end
        content:SetHeight(-y + 8)
    end
    scroll:SetScript("OnSizeChanged", Layout)
    panel:SetScript("OnShow", function()
        Layout()
        RefreshAll()
    end)
    if Settings and Settings.RegisterCanvasLayoutCategory then
        optionsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(optionsCategory)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
        optionsCategory = panel
    end
end

function K.OpenOptions()
    if InCombatLockdown and InCombatLockdown() then
        Say("Nastavení Kroniky otevři po skončení boje.")
        return
    end
    if optionsCategory and Settings and Settings.OpenToCategory and optionsCategory.GetID then
        Settings.OpenToCategory(optionsCategory:GetID())
    elseif optionsCategory and InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(optionsCategory)
    end
end

K.OnOptionChanged = function(key)
    if key == "others" then K.Changed() end
    if key == "accountWide" or key == "accountOnce" then
        if key == "accountWide" and AccountWide() then MergeAccount() end
        -- deník, na který se přepnulo: doplnit splněné questy (ve společném bez alt) a legendy k nim
        if key == "accountWide" and K.ready and not identityPending then
            Backfill()
            K.SyncLegends()
        end
        K.Changed()
        if K.QueueNpcStoryRefresh then K.QueueNpcStoryRefresh() end
    end
    if key == "minimap" or key == "minimapBadge" then K.UpdateMinimap() end
    if key == "storyOrb" and K.RefreshNpcStories then K.RefreshNpcStories() end -- hned, bez /reload
    if key == "narrationDelay" then K.ApplyNarrationDelay() end
    if key == "voice" or key:match("^read") then
        local voice = Voice()
        if voice and voice.queue then
            for i = #voice.queue, 1, -1 do
                if IsNarration(voice.queue[i]) and not K.CanRead(voice.queue[i]) then table.remove(voice.queue, i) end
            end
            if voice.current and IsNarration(voice.current) and not K.CanRead(voice.current) then
                voice.Next()
            else
                NotifyVoice()
            end
        end
        Journal.Refresh()
    end
end

----------------------------------------------------------------------
-- Příkaz a události
----------------------------------------------------------------------

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

SLASH_WOWFKRONIKA1 = "/kronika"
SlashCmdList["WOWFKRONIKA"] = function(msg)
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local id = tonumber(arg)
    if cmd == "" then
        Journal.Toggle()
    elseif cmd == "nastaveni" or cmd == "options" then
        K.OpenOptions()
    elseif cmd == "minimap" then
        K.SetOpt("minimap", not K.Opt("minimap"))
        Say("tlačítko u minimapy " .. (K.Opt("minimap") and "zapnuto" or "vypnuto") .. ".")
    elseif cmd == "knihy" then
        local library = WowfCZBooks
        if not library then Say("Knihovna není načtená."); return end
        if arg == "demo" or arg == "demo on" then
            library.SetDemo(true)
            Say("Demo knih zapnuté pouze do /reload. Vypnutí: /kronika knihy demo off.")
        elseif arg == "demo off" then
            library.SetDemo(false)
            Say("Demo knih vypnuté: zobrazuji skutečně nalezené knihy.")
        end
        Journal.Open({library=true})
    elseif cmd == "poznatky" then
        Journal.Open({legends=true, available=true})
    elseif cmd == "svatky" or cmd == "svátky" then
        Journal.Open({holidays=true})
    elseif cmd == "svatek" or cmd == "svátek" then -- vyzkoušet ohlášení svátku (bez čísla seznam svátků)
        if id and K.Holiday and K.Holiday(id) then
            K.AnnounceHoliday(id)
        else
            local names = {}
            for hid, h in pairs(Data().holidays) do names[#names + 1] = hid .. " " .. h[1] end
            table.sort(names)
            Say(#names > 0 and ("svátky: " .. table.concat(names, ", ")) or "kronika zatím nemá žádné svátky.")
        end
    elseif cmd == "pribehy" or cmd == "příběhy" then -- nabídka knížky příběhů (do makra / pro ovladač)
        if K.ToggleStoryMenu then K.ToggleStoryMenu("slash") end
    elseif cmd == "demo" then
        local enabled = arg ~= "off" and arg ~= "vypnout"
        K.SetOpt("testMode", enabled)
        testChar = nil
        K.Changed()
        Say(enabled and "testovací režim zapnutý: kronika obsahuje dokončené, rozehrané i nezačaté oblasti a kapitoly. Vypnutí: /kronika demo off."
            or "testovací režim vypnutý: zobrazuji skutečný postup postavy.")
        Journal.Open()
    elseif cmd == "test" and id then -- vyzkoušet shrnutí questu bez odevzdání
        if K.Summary(id) then K.Announce(id) else Say("quest " .. id .. " v kronice nemá shrnutí.") end
    elseif cmd == "kapitola" and id then -- vyzkoušet úvod kapitoly
        local ch = K.Chapter(id)
        if ch and Expand(ch[2]) then
            Narrate({ label = "NOVÁ KAPITOLA", icon = CHAPTER_ICON, title = ch[1], body = Expand(ch[2]),
                      open = { chapter = id } }, K.ChapterClip(id, "intro"))
        else
            Say("kapitola " .. id .. " nemá dostupný úvod.")
        end
    elseif cmd == "oblast" then -- vyzkoušet úvod lokace (bez čísla aktuální)
        local zone = id or CurrentZone()
        local intro = Data().zoneIntros[zone]
        if intro then
            Narrate({ label = "OBLAST", icon = ZONE_ICON, title = intro[1], body = Expand(intro[2]),
                      open = { zone = zone } }, K.ZoneClip(zone))
        else
            Say("lokace " .. zone .. " nemá v kronice úvod.")
        end
    elseif cmd == "misto" then -- vyzkoušet úvod podoblasti (bez čísla aktuální)
        local sub = id or K.CurrentSubzone(CurrentZone())
        local intro = sub and Data().subzoneIntros[sub]
        if intro then
            Narrate({ label = "MÍSTO", icon = ZONE_ICON, title = intro[3] or intro[2], body = Expand(intro[4]),
                      open = { zone = intro[1] } }, K.SubzoneClip(sub))
        else
            Say("místo " .. (sub or (GetSubZoneText and GetSubZoneText() or "?")) .. " nemá v kronice úvod.")
        end
    elseif cmd == "dungeon" then -- vyzkoušet úvod dungeonu (bez čísla mapy ten, ve kterém hráč je)
        local key = id and Data().dungeons[id] or (not id and K.CurrentDungeon())
        local intro = key and Data().subzoneIntros[key]
        if intro then
            Narrate({ label = "DUNGEON", icon = DUNGEON_ICON, title = intro[3] or intro[2], body = Expand(intro[4]),
                      open = { zone = intro[1] } }, K.SubzoneClip(key))
        else
            Say("dungeon " .. (id or "?") .. " nemá v kronice úvod (číslo = ID mapy instance).")
        end
    elseif cmd == "legendy" and arg == "reset" then -- odemčené legendy znovu podle současných pravidel
        local before = 0
        for _ in pairs(Char().legends) do before = before + 1 end
        K.ResetLegends()
        K.SyncLegends()
        local after = 0
        for _ in pairs(Char().legends) do after = after + 1 end
        K.Changed()
        Say(("legendy přepočítané podle současných pravidel: bylo %d, zůstalo %d (ze splněných questů, navštívených "
            .. "míst a přečtených knih). Další přijdou postupně ve hře."):format(before, after))
    elseif cmd == "legenda" then -- vyzkoušet oznámení legendy (bez čísla seznam legend v datech)
        local legend = id and K.Legend(id)
        if legend then
            Alert.Legend(id)
        else
            local names = {}
            for lid, l in pairs(Data().legends) do names[#names + 1] = lid .. " " .. l[1] end
            table.sort(names)
            Say(#names > 0 and ("legendy: " .. table.concat(names, ", ")) or "kronika zatím nemá žádné legendy.")
        end
    elseif cmd == "reset" then -- smazat deník této postavy (odevzdané questy, slyšené úvody)
        if AccountWide() then
            Say("kronika je společná pro celý účet - deník jedné postavy teď smazat nejde. Vypni v nastavení "
                .. "„Společná kronika pro celý účet“ a zopakuj /kronika reset.")
            return
        end
        ResetChar(PlayerGuid())
        Backfill()
        Say("deník této postavy je smazaný; questy splněné ve hře se doplní bez data.")
        K.CheckZone()
    elseif cmd == "status" then
        local d = Data()
        Say(("shrnutí v datech: %d, kapitoly: %d, úvody lokací: %d, podoblastí: %d, dungeonů: %d, svátky: %d, legendy: %d "
            .. "(odemčené: %d, ve frontě: %d), nahrávky vypravěče: %s."):format(
            Count(d.quests), Count(d.chapters), Count(d.zoneIntros), Count(d.subzoneIntros), Count(d.dungeons),
            Count(d.holidays), Count(d.legends),
            Count(Char().legends), Count(Char().pendingLegends),
            K.Clip(next(d.quests) or 0) and "ano" or "ne (verze bez nahrávek, nebo chybí díl WowfCZ_Kronika_…)"))
    else
        Say("/kronika – deník, /kronika nastaveni, /kronika minimap, /kronika test <quest>, "
            .. "/kronika kapitola <číslo>, /kronika oblast [uiMapID], /kronika misto [AreaID], /kronika dungeon [ID mapy], "
            .. "/kronika legenda [číslo], /kronika poznatky, /kronika svatky, /kronika svatek [číslo], "
            .. "/kronika pribehy (nabídka knížky příběhů), "
            .. "/kronika legendy reset, /kronika status, /kronika demo [on|off], /kronika reset")
    end
end

local frame = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "QUEST_DETAIL", "QUEST_ACCEPTED", "ZONE_CHANGED_NEW_AREA",
                         "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_REGEN_ENABLED", "CINEMATIC_START",
                         "CINEMATIC_STOP", "GOSSIP_SHOW", "GOSSIP_CLOSED", "QUEST_GREETING",
                         "QUEST_FINISHED", "PLAYER_TARGET_CHANGED" }) do
    frame:RegisterEvent(event)
end
local hasTurnedIn = pcall(frame.RegisterEvent, frame, "QUEST_TURNED_IN")
pcall(frame.RegisterEvent, frame, "QUEST_REMOVED")
pcall(frame.RegisterEvent, frame, "DISPLAY_SIZE_CHANGED")
pcall(frame.RegisterEvent, frame, "UI_SCALE_CHANGED")
pcall(frame.RegisterEvent, frame, "PLAYER_CONTROL_GAINED") -- konec letu (taxi); přichází i po omráčení apod.
pcall(frame.RegisterEvent, frame, "PLAYER_ENTERING_WORLD") -- po načítací obrazovce (vstup do instance a ven)
pcall(frame.RegisterEvent, frame, "BAG_UPDATE_DELAYED")
pcall(frame.RegisterEvent, frame, "MERCHANT_SHOW")
pcall(frame.RegisterEvent, frame, "TRAINER_SHOW")

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "QUEST_TURNED_IN" then
        K.Record((...))
    elseif event == "QUEST_REMOVED" then
        local questID = ...
        if type(questID) == "number" then
            -- Počkat na aktualizaci deníku i na zápis případného odevzdání.
            C_Timer.After(0.6, function() QuestRemoved(questID) end)
        end
    elseif event == "QUEST_ACCEPTED" then
        local a, b = ...
        local questID = b or a -- Classic: questLogIndex, questID; novější klient jen questID
        -- až po tom, co WowfCZ zařadí nahrávku přijetí - vypravěč půjde za ní
        C_Timer.After(0.2, function()
            if questID and (not HasQuestLog() or K.QuestInLog(questID)) then K.QuestAccepted(questID) end
        end)
    elseif event == "QUEST_DETAIL" then
        C_Timer.After(0, YieldToNpc) -- až po tom, co WowfCZ zařadí nahrávku NPC
        K.LegendNpc()
        K.QueueNpcStoryRefresh()
    elseif event == "GOSSIP_SHOW" or event == "QUEST_GREETING" or event == "MERCHANT_SHOW" or event == "TRAINER_SHOW" then
        K.LegendNpc()
        K.QueueNpcStoryRefresh()
    elseif event == "PLAYER_TARGET_CHANGED" then
        K.LegendNpc("target")
        K.QueueNpcStoryRefresh()
    elseif event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" then
        K.QueueNpcStoryRefresh()
    elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
        K.PlaceNpcOrb()
    elseif event == "BAG_UPDATE_DELAYED" then
        K.CheckBagNotes()
        if K.OnWorldContextChanged then K.OnWorldContextChanged() end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        C_Timer.After(1, K.CheckZone) -- mapa se po přechodu chvíli načítá
    elseif event == "PLAYER_ENTERING_WORLD" then
        local login, reload = ...
        if not login then K.QueueNpcStoryRefresh() end
        -- přihlášení řeší PLAYER_LOGIN (až po seznamu splněných questů); tady jen přechod do / z instance
        if not login and not reload then C_Timer.After(2, K.CheckZone) end
    elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
        C_Timer.After(0.5, K.CheckZone) -- jiná podoblast (místo s vlastním úvodem, nebo už mimo něj)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if zoneWaiting then C_Timer.After(1, K.CheckZone) end
    elseif event == "PLAYER_CONTROL_GAINED" then
        if taxiWaiting then -- přistání: jen místo přistání (hra podoblast po přistání nemusí znovu ohlásit)
            taxiWaiting = false
            C_Timer.After(1, K.CheckZone)
        end
    elseif event == "CINEMATIC_START" then
        inCinematic = true
        K.RefreshNpcStories()
    elseif event == "CINEMATIC_STOP" then
        inCinematic = false -- čekající úvod lokace pustí nejbližší kontrola z WaitForCinematic
        K.QueueNpcStoryRefresh()
    elseif event == "PLAYER_LOGIN" then
        CheckIdentity() -- první: čí je deník, než se cokoli zapíše
        ExtendPlayer()
        CreateOptions()
        K.ApplyNarrationDelay()
        K.UpdateMinimap()
        K.LegendNpc("target")
        K.RefreshNpcStories()
        if WowfCZBooks then
            WowfCZBooks.OnRead = function(bookID) K.CheckLegendBooks(false, bookID) end
        end
        C_Timer.After(5, function() -- seznam splněných questů je po přihlášení k dispozici až chvíli poté
            if identityPending then CheckIdentity(true) end
            Backfill()
            K.SyncLegends()
            K.ready = true -- seznam splněných questů je načtený: přepnutí deníku v nastavení ho smí doplnit
            K.QueueNpcStoryRefresh()
        end)
        C_Timer.After(6, K.CheckZone) -- nová postava začíná v lokaci, kterou ještě neviděla
        C_Timer.After(8, function()
            K.CheckHolidays() -- svátek, který mezitím začal, se ohlásí jednou za termín (pro celý účet)
            K.OpenHolidayToRead() -- a nepřečtený probíhající svátek se otevře v kronice
        end)
        if C_Timer.NewTicker then C_Timer.NewTicker(300, K.CheckHolidays) end -- začátek svátku během hraní
    end
end)

-- Starší klient bez QUEST_TURNED_IN: odevzdání podle kliknutí na odměnu
if not hasTurnedIn and GetQuestReward then
    hooksecurefunc("GetQuestReward", function()
        local id = GetQuestID and GetQuestID()
        if id and id > 0 then C_Timer.After(0.5, function() K.Record(id) end) end
    end)
end
