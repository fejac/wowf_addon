----------------------------------------------------------------------
-- WoWF.cz – Bestiář: sledování ve hře (docs/bestiary-proposal.md, fáze 2). Bez UI - jen zápis do sbírky.
--
-- Zabití (pravidla ověřená sondou ve fázi 0, Probe.lua):
--   PARTY_KILL(útočník, cíl)        - poslední ránu dal hráč nebo člen skupiny; GUID je čitelné mimo instance
--   smrt sledované jednotky          - mazlíček (PARTY_KILL za něj nechodí): tvor je mrtvý, tag je náš
--                                      (UnitIsTapDenied = false) a útočil na něj hráč nebo mazlíček
--   BOSS_KILL(encounterID)           - boss instance, i když hra GUID tají (Forever ho neposílá)
--   ENCOUNTER_END(id, …, success=1)  - boss instance ve Forever; v instanci je PARTY_KILL tajný
--   hláška o XP ("X dies, you gain") - záloha podle jména, kdyby hra v instanci tajila identitu
-- Jedno zabití se započítá jednou (GUID, nebo jméno a čas). V boji se jen zapisuje; oznámení o objevu jde
-- až po boji (ns.Tracker.OnDiscovery - kartička v Toast.lua, do té doby řádek v chatu).
--
-- Stopa: tvor, kterého hráč viděl (cíl, myš, měkký cíl, jmenovka). Kořist: LOOT_OPENED + GetLootSourceInfo -
-- předmět se připíše tvorovi, ze kterého padl (jen jednou za tvora).
--
-- Sbírka je pro celý účet (WowfCZ_BestiarDB je SavedVariables účtu) a je po NPC, ne po kartách - karty z ní
-- skládá až zobrazení podle WowfCZ_BestiarData (web), takže přeskládání karet na webu sbírku nerozbije:
--   collection.npcs[npcID] = { k = zabití, f = čas prvního, fb = postava, fz = uiMapID, lk = poslední zabití,
--                              s = kdy hráč tvora poprvé viděl (Stopa), d = kolikrát hráče zabil,
--                              l = { [itemID] = počet },
--                              n = 1 ulovený v noci, z = { [uiMapID] = true } kraje lovu, h = 1 ulovený silnější
--                              tvor (o 3+ úrovně nad hráčem), dc = počet dnů s lovem, dy = den posledního lovu }
--
-- Poznatky kronikáře (docs/bestiary-proposal.md): karta z webu nese seznam poznatků (card[12], např.
-- "kills,night,variants,loot,stronger,death"). Každý splněný viditelný poznatek odkryje další část poznatků
-- kronikáře (card[13]); všechny viditelné = stupeň Prozkoumán. Tajné poznatky (stronger, death) jsou "???",
-- dokud je hráč nesplní, a do stupně se nepočítají.
--   collection.bosses[encounterID] = { k, f, fb }  (zabití bosse, u kterého hra GUID tajila)
--   collection.statKills[postava-realm][npcID] = zabití bosse z herních statistik (T.ImportStatistics)
--   tracker.creatures[npcID] = typ, rodina, klasifikace, levely, lokace, reakce (pro web, Bestiář → Nahrát ze hry)
----------------------------------------------------------------------

local ADDON, ns = ...
ns = ns or {}
local T = {}
ns.Tracker = T
WowfCZBestiar = T  -- pro ostatní addony a ladění (/dump WowfCZBestiar.Summary())

local SECRET = "<secret>"
local RECENT_CAP = 300       -- GUID zabití, které se už započítaly
local ENGAGED_CAP = 400      -- GUID tvorů, na které útočil hráč nebo mazlíček
local ENGAGED_TTL = 120      -- s: jak dlouho po zacílení se smrt tvora počítá jako naše
local XP_WINDOW = 3          -- s: hláška o XP k zabití, které už jiný zdroj zapsal
local CREATURE_CAP = 8000
local LEVEL_CAP = 400        -- GUID → úroveň tvora (poznatek "silnější tvor")
local NIGHT_FROM, NIGHT_TO = 21, 6  -- herní čas (GetGameTime)
local STRONGER = 3           -- o kolik úrovní nad hráčem musí tvor být
local DAY = 86400
local PREFIX = "|cff66ccff[Bestiář]|r "

local DB, C, CAT                 -- WowfCZ_BestiarDB, .collection, .tracker
local recent, recentOrder = {}, {}
local engaged, engagedCount = {}, 0
local cache = {}                 -- token → poslední čitelná identita
local deadDone = {}
local looted = {}                -- GUID → true: kořist tvora už započítaná
local lastKillName, lastKillAt   -- pro hlášku o XP
local xpPattern
local levels, levelCount = {}, 0 -- GUID → úroveň tvora, když byla čitelná
local pending = {}               -- objevy čekající na konec boje
local listeners = {}
local changeListeners = {}       -- změna sbírky (jmenovky, tooltip)
local frame = CreateFrame("Frame")

local TRACKED = { target = true, mouseover = true, softenemy = true, focus = true }
for i = 1, 40 do TRACKED["nameplate" .. i] = true end

----------------------------------------------------------------------
-- pomocné
----------------------------------------------------------------------

local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function Plain(v) if IsSecret(v) then return SECRET end return v end

local function Call(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, a, b = pcall(fn, ...)
    if not ok then return false end
    return true, Plain(a), Plain(b)
end

local function Data() return WowfCZ_BestiarData end

local function ParseNpc(guid)
    if type(guid) ~= "string" or guid == SECRET then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

local function PlainGuid(g) return type(g) == "string" and g ~= SECRET end

-- NPC jednotky, když je její identita čitelná (World.lua: tooltip, jmenovky)
function T.UnitNpc(unit)
    local ok, guid = Call(UnitGUID, unit)
    return ok and ParseNpc(guid) or nil
end

-- Volby čte a ukládá Settings.lua; bez něj (samotný Tracker v testech) platí výchozí zapnuto.
function T.Setting(key)
    if ns.Settings then return ns.Settings.Get(key) end
    local s = DB and DB.settings
    return not (s and s[key] == false)
end

T.settings = {
    { key = "toast", command = "oznameni", label = "Oznámení bestiáře na obrazovce",
        description = "Kartička a zvuk při objevení nového druhu, poznatku nebo získání odměny." },
    { key = "plates", command = "jmenovky", label = "Značky nových tvorů na jmenovkách",
        description = "Značky u dosud neulovených tvorů a hledaného tvora týdne." },
    { key = "tooltip", command = "tooltip", label = "Bestiář v tooltipu tvorů",
        description = "Informace ze sbírky při najetí myší na tvora." },
    { key = "minimap", command = "minimapa", label = "Tlačítko bestiáře (vlčí hlava)",
        description = "Levý klik otevře sbírku, pravý klik otevře nastavení." },
}

function T.SetSetting(key, enabled)
    if ns.Settings then return ns.Settings.Set(key, enabled) end
    if not DB or T.Setting(key) == enabled then return end
    DB.settings = DB.settings or {}
    DB.settings[key] = enabled
    if key == "minimap" then
        if ns.UpdateMinimap then ns.UpdateMinimap() end
    elseif key == "toast" then
        if not enabled and ns.HideDiscoveryToast then ns.HideDiscoveryToast() end
    elseif ns.World then
        ns.World.Refresh()
    end
    if ns.RefreshSettings then ns.RefreshSettings() end
end

local function Zone()
    local ok, map = Call(C_Map and C_Map.GetBestMapForUnit, "player")
    return ok and type(map) == "number" and map or nil
end

local function PlayerName()
    local ok, name = Call(UnitName, "player")
    return ok and name ~= SECRET and name or nil
end

----------------------------------------------------------------------
-- karty a stupně poznání (pro zobrazení i oznámení)
----------------------------------------------------------------------

-- Stupně: 0 nic, 1 Stopa (viděl), 2 Uloven (první zabití), 3 Prozkoumán, 4 Mistr lovec
T.STAGES = { "Stopa", "Uloven", "Prozkoumán", "Mistr lovec" }
local EXPLORED = { [0] = 10, [1] = 3, [2] = 1, [3] = 1, [4] = 1 }  -- zabití do "Prozkoumán" podle ranku
local MASTER_KILLS = 100

local cardNpcs  -- ref karty → { npcID, … } (z dat webu, sestaví se jednou)
local function CardNpcs()
    if cardNpcs then return cardNpcs end
    cardNpcs = {}
    local D = Data()
    if D then
        for npc, v in pairs(D.npcs) do
            local list = cardNpcs[v[1]]
            if not list then list = {}; cardNpcs[v[1]] = list end
            list[#list + 1] = npc
        end
    end
    return cardNpcs
end

function T.CardNpcs(ref)
    return CardNpcs()[ref]
end

local cardEncounters
local function CardEncounters()
    if cardEncounters then return cardEncounters end
    cardEncounters = {}
    local D = Data()
    for encounter, ref in pairs(D and D.encounters or {}) do
        if ref > 0 then
            local list = cardEncounters[ref] or {}
            cardEncounters[ref] = list
            list[#list + 1] = encounter
        end
    end
    return cardEncounters
end

-- Poznatky kronikáře: texty pro okno, tooltip a oznámení
T.HIDDEN = { stronger = true, death = true }
local function Pieces(n)
    if n == 1 then return "kus" elseif n >= 2 and n <= 4 then return "kusy" end
    return "kusů"
end
local GOAL_TEXT = {
    kills = function(g) return "Ulov " .. g.need .. " " .. Pieces(g.need) end,
    night = "Ulov ho v noci (21–6 h herního času)",
    variants = function(g) return "Ulov " .. g.need .. (g.need <= 4 and " různé varianty" or " různých variant") end,
    elite = "Ulov elitního zástupce",
    zones = "Ulov ho ve dvou různých krajích",
    loot = "Najdi u něj kořist",
    again = "Ulov ho znovu jiný den",
    stronger = "Ulov kus aspoň o 3 úrovně silnější, než jsi ty",
    death = "Padni jeho rukou",
}

-- Text poznatku; tajný nesplněný poznatek nic neprozradí
function T.GoalText(g)
    if g.hidden and not g.done then return "Tajný poznatek" end
    local text = GOAL_TEXT[g.key]
    if type(text) == "function" then text = text(g) end
    return text or g.key
end

local function Goals(card)
    local list = {}
    if type(card[12]) == "string" then
        for key in card[12]:gmatch("[^,%s]+") do list[#list + 1] = key end
    end
    return list
end

local function Day(t) return math.floor((t or time()) / DAY) end

-- Stav karty: { stage, kills, variants (zabité), total (variant), first, firstBy, firstZone, seen, killedBy,
--               goals = { { key, done, hidden, have, need }, … }, goalsDone, goalsTotal (viditelné), secrets }
function T.CardState(ref)
    local D = Data()
    local card = D and D.cards[ref]
    if not card or not C then return nil end
    local st = { stage = 0, kills = 0, variants = 0, total = 0, killedBy = 0, explore = MASTER_KILLS }
    local f = { zones = {}, zoneCount = 0, days = 0 }  -- fakta pro poznatky
    local function Zone_(z) if z and not f.zones[z] then f.zones[z] = true; f.zoneCount = f.zoneCount + 1 end end
    local normal = false  -- karta druhu s běžnými variantami: počet zabití podle nich, ne podle elitního vůdce
    for _, npc in ipairs(T.CardNpcs(ref) or {}) do
        st.total = st.total + 1
        local rec = C.npcs[npc]
        local rank = D.npcs[npc][5] or 0
        st.explore = math.min(st.explore, EXPLORED[rank] or 10)
        if rank == 0 then normal = true end
        if rec then
            if (rec.k or 0) > 0 then
                st.variants = st.variants + 1
                st.kills = st.kills + rec.k
                if not st.first or (rec.f and rec.f < st.first) then
                    st.first, st.firstBy, st.firstZone, st.firstStat = rec.f, rec.fb, rec.fz, rec.fs == 1
                end
                if rank == 1 or rank == 2 then f.elite = true end
                if rec.n then f.night = true end
                if rec.h then f.stronger = true end
                Zone_(rec.fz)
                for z in pairs(rec.z or {}) do Zone_(z) end
                f.days = math.max(f.days, rec.dc or 1)
            end
            if rec.l and next(rec.l) then f.loot = true end
            if rec.s and (not st.seen or rec.s < st.seen) then st.seen = rec.s end
            st.killedBy = st.killedBy + (rec.d or 0)
        end
    end
    if normal then st.explore = EXPLORED[0] end
    for _, encounter in ipairs(CardEncounters()[ref] or {}) do
        local boss = C.bosses[encounter]
        if boss and (boss.k or 0) > 0 then
            st.kills = math.max(st.kills, boss.k)
            if not st.first or (boss.f and boss.f < st.first) then
                st.first, st.firstBy, st.firstZone, st.firstStat = boss.f, boss.fb, nil, false
            end
            st.variants = math.max(st.variants, 1)
            f.days = math.max(f.days, boss.dc or 1)
            if boss.n then f.night = true end
        end
    end
    -- poznatky
    local goals = Goals(card)
    st.goals, st.goalsDone, st.goalsTotal, st.secrets = {}, 0, 0, 0
    for _, key in ipairs(goals) do
        local g = { key = key, hidden = T.HIDDEN[key] == true }
        if key == "kills" then g.have, g.need = st.kills, st.explore
        elseif key == "variants" then g.have, g.need = st.variants, math.min(3, st.total)
        elseif key == "zones" then g.have, g.need = f.zoneCount, 2
        elseif key == "again" then g.have, g.need = f.days, 2
        elseif key == "night" then g.done = f.night
        elseif key == "elite" then g.done = f.elite
        elseif key == "loot" then g.done = f.loot
        elseif key == "stronger" then g.done = f.stronger
        elseif key == "death" then g.done = st.killedBy > 0
        end
        if g.need then g.done = g.have >= g.need end
        g.done = g.done == true and st.kills > 0 or (key == "death" and st.killedBy > 0)
        st.goals[#st.goals + 1] = g
        if g.hidden then
            if g.done then st.secrets = st.secrets + 1 end
        else
            st.goalsTotal = st.goalsTotal + 1
            if g.done then st.goalsDone = st.goalsDone + 1 end
        end
    end
    if st.kills > 0 then
        st.stage = 2
        local explored
        if st.goalsTotal > 0 then explored = st.goalsDone >= st.goalsTotal
        else explored = st.kills >= st.explore end  -- data bez poznatků (starší export z webu)
        if explored then
            st.stage = 3
            if (st.total > 1 and st.variants >= st.total) or st.kills >= MASTER_KILLS
                or (st.total == 1 and st.kills >= math.max(st.explore, 1) * 3) then
                st.stage = 4
            end
        end
    elseif st.seen then
        st.stage = 1
    end
    return st
end

----------------------------------------------------------------------
-- Hledá se: hledaní tvorové týdne (plakáty) a lovecké pečeti
----------------------------------------------------------------------
-- V každém pásmu úrovní jeden vzácný tvor (card[3] == "rare" s výskytem ve světě). Stejný výpočet má web
-- (bestiary.weekly_pick): seřazené refy pásma, index (týden * 7919 + pásmo * 104729) % počet. Týden začíná
-- v pondělí 00:00 UTC. Kdo hledaného tvora v jeho týdnu uloví, dostane loveckou pečeť:
--   collection.bounties[týden] = { [ref] = čas }

local WEEK, WEEK_EPOCH = 7 * 86400, 4 * 86400
T.BRACKETS = { { 1, 20 }, { 21, 35 }, { 36, 50 }, { 51, 60 } }

function T.Week(now) return math.floor(((now or time()) - WEEK_EPOCH) / WEEK) end
function T.WeekLeft(now)  -- sekund do nového lovu
    now = now or time()
    return WEEK_EPOCH + (T.Week(now) + 1) * WEEK - now
end

local weeklyCache, weeklyWeek
-- { { ref, lo, hi }, … } pro tento týden (pásmo bez vzácného tvora vynechá)
function T.Weekly()
    local week = T.Week()
    if weeklyCache and weeklyWeek == week then return weeklyCache end
    local D = Data()
    local out = {}
    for b, br in ipairs(T.BRACKETS) do
        local refs = {}
        for ref, card in pairs(D and D.cards or {}) do
            local level = card[6] or 0
            if card[3] == "rare" and #(card[7] or {}) > 0 and level >= br[1] and level <= br[2] then
                refs[#refs + 1] = ref
            end
        end
        table.sort(refs)
        if #refs > 0 then
            out[#out + 1] = { ref = refs[(week * 7919 + b * 104729) % #refs + 1], lo = br[1], hi = br[2] }
        end
    end
    weeklyCache, weeklyWeek = out, week
    return out
end

function T.IsWeekly(ref)
    for _, w in ipairs(T.Weekly()) do if w.ref == ref then return w end end
end

function T.BountyClaimed(ref)
    local b = C and C.bounties and C.bounties[T.Week()]
    return b ~= nil and b[ref] ~= nil
end

-- Hledaný tvor týdne, jehož odměna ještě čeká (tooltip, jmenovky)
function T.BountyOpen(ref) return T.IsWeekly(ref) ~= nil and not T.BountyClaimed(ref) end

function T.Seals()
    local n = 0
    for _, week in pairs(C and C.bounties or {}) do
        for _ in pairs(week) do n = n + 1 end
    end
    return n
end

local function ClaimBounty(ref)
    if not T.BountyOpen(ref) then return false end
    C.bounties = C.bounties or {}
    local week = T.Week()
    C.bounties[week] = C.bounties[week] or {}
    C.bounties[week][ref] = time()
    return true
end

function T.OnChange(fn) changeListeners[#changeListeners + 1] = fn end
local function Changed(npc)
    for _, fn in ipairs(changeListeners) do pcall(fn, npc) end
end

-- Souhrn sbírky pro /bestiar a okno: objevené karty podle stupně
function T.Summary()
    local D = Data()
    local out = { cards = 0, stages = { 0, 0, 0, 0 }, kills = 0 }
    if not D or not C then return out end
    for ref in pairs(D.cards) do
        out.cards = out.cards + 1
        local st = T.CardState(ref)
        if st and st.stage > 0 then out.stages[st.stage] = out.stages[st.stage] + 1 end
        if st then out.kills = out.kills + st.kills end
    end
    return out
end

----------------------------------------------------------------------
-- objevy (oznámení až po boji)
----------------------------------------------------------------------

function T.OnDiscovery(fn) listeners[#listeners + 1] = fn end

local function Flush()
    if #pending == 0 or (InCombatLockdown and InCombatLockdown()) then return end
    local list = pending
    pending = {}
    if #listeners == 0 then
        local D = Data()
        local first = list[1]
        local card = D and first.ref and D.cards[first.ref]
        local name = card and (card[2] ~= "" and card[2] or card[1]) or first.name or "?"
        local more = #list > 1 and (" (+" .. (#list - 1) .. " další)") or ""
        local what = first.bounty and "Odměna za hledaného tvora" or first.stage and T.STAGES[first.stage]
            or (first.goals[1] and "Nový poznatek") or "Nový záznam"
        DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. what .. ": " .. name .. more)
        return
    end
    for _, fn in ipairs(listeners) do pcall(fn, list) end
end

-- Objev = vyšší stupeň (od Ulovení) nebo nově splněné poznatky. before/after: T.CardState před a po zápisu.
-- Pending: { ref, stage (nil = stupeň se nezměnil), goals = { poznatek, … }, name }
local function Discover(ref, before, after, name)
    if not after then return end
    before = before or { stage = 0, goals = {} }
    -- Stopa (stupeň 1) se zapíše potichu - jinak by oznámení chodilo u každého tvora při průletu lokací
    local stage = after.stage > before.stage and after.stage >= 2 and after.stage or nil
    local new = {}
    local was = {}
    for _, g in ipairs(before.goals or {}) do was[g.key] = g.done end
    -- první zabití splní poznatky naráz (noc, kraj…); oznámí se jen to, co nebylo samotné ulovení
    for _, g in ipairs(after.goals or {}) do
        if g.done and not was[g.key] and not (before.stage < 2 and g.key == "kills") then new[#new + 1] = g end
    end
    if not stage and #new == 0 then return end
    for _, d in ipairs(pending) do
        if d.ref == ref then
            if stage then d.stage = math.max(d.stage or 0, stage) end
            for _, g in ipairs(new) do d.goals[#d.goals + 1] = g end
            d.state = after
            return
        end
    end
    pending[#pending + 1] = { ref = ref, stage = stage, goals = new, name = name, state = after }
end

-- Hledaný tvor týdne ulovený v jeho týdnu: lovecká pečeť (oznámení s ostatními objevy po boji)
local function Bounty(ref, name, after)
    if not ref or not ClaimBounty(ref) then return end
    for _, d in ipairs(pending) do
        if d.ref == ref then d.bounty, d.seals = true, T.Seals() return end
    end
    pending[#pending + 1] = { ref = ref, goals = {}, name = name, state = after, bounty = true, seals = T.Seals() }
end

----------------------------------------------------------------------
-- zápis do sbírky
----------------------------------------------------------------------

local function NpcRec(npc)
    local rec = C.npcs[npc]
    if not rec then rec = {}; C.npcs[npc] = rec end
    return rec
end

local function CardOf(npc)
    local D = Data()
    local v = D and D.npcs[npc]
    return v and v[1]
end

-- Karta a její stav podle NPC (tooltip, jmenovky)
function T.NpcCard(npc)
    local ref = CardOf(npc)
    if not ref or not C then return nil end
    return ref, T.CardState(ref)
end

local function State(ref) return ref and T.CardState(ref) or nil end

local function GameHour()
    if type(GetGameTime) ~= "function" then return nil end
    local ok, h = pcall(GetGameTime)
    return ok and type(h) == "number" and h or nil
end

local function IsNight()
    local h = GameHour()
    return h ~= nil and (h >= NIGHT_FROM or h < NIGHT_TO)
end

local function RememberLevel(guid, level)
    if not PlainGuid(guid) or type(level) ~= "number" or IsSecret(level) then return end
    if not levels[guid] then
        levelCount = levelCount + 1
        if levelCount > LEVEL_CAP then levels, levelCount = {}, 1 end
    end
    levels[guid] = level
end

local function Stronger(guid)
    local level = guid and levels[guid]
    if not level then return false end
    if level == -1 then return true end  -- lebka: o hodně silnější
    local ok, me = Call(UnitLevel, "player")
    return ok and type(me) == "number" and level - me >= STRONGER
end

-- Fakta k poznatkům u jednoho zabití
local function Facts(rec, guid)
    if IsNight() then rec.n = 1 end
    local zone = Zone()
    if zone then rec.z = rec.z or {}; rec.z[zone] = true end
    if Stronger(guid) then rec.h = 1 end
    local day = Day()
    if rec.dy ~= day then rec.dc, rec.dy = (rec.dc or 0) + 1, day end
end

local function Remember(guid)
    recent[guid] = true
    recentOrder[#recentOrder + 1] = guid
    if #recentOrder > RECENT_CAP then recent[table.remove(recentOrder, 1)] = nil end
end

function T.Kill(npc, guid, name)
    if not C or not npc then return end
    if guid then
        if recent[guid] then return end
        Remember(guid)
    end
    -- PARTY_KILL nemusí vrátit unit token: jméno z dat propojí následnou hlášku o zkušenostech.
    local D = Data()
    if not name and D and D.npcs[npc] then name = D.npcs[npc][2] end
    local ref = CardOf(npc)
    local before = State(ref)
    local rec = NpcRec(npc)
    local now = time()
    local firstKill = (before and before.kills or rec.k or 0) == 0
    rec.k = (rec.k or 0) + 1
    rec.lk = now
    if not rec.f then rec.f, rec.fb, rec.fz = now, PlayerName(), Zone() end
    rec.s = rec.s or now
    Facts(rec, guid)
    lastKillName, lastKillAt = name, GetTime()
    if ns.Settings then ns.Settings.PlayKillSound(false, firstKill) end
    if ref then
        local after = State(ref)
        Discover(ref, before, after, name)
        Bounty(ref, name, after)
    end
    Changed(npc)
    Flush()
end

local bossAt = {}  -- encounterID → GetTime() posledního zápisu (BOSS_KILL i ENCOUNTER_END k jednomu zabití)

-- at: čas zabití (dohrání ze sondy), jinak teď; quiet: bez oznámení
local function BossKill(encounterID, name, at, quiet)
    local D = Data()
    local ref = D and D.encounters[encounterID]
    if not C or not ref then return end
    if not at then
        if bossAt[encounterID] and GetTime() - bossAt[encounterID] < 60 then return end
        bossAt[encounterID] = GetTime()
        C.bossSync = time()  -- sonda zapíše totéž zabití; při dalším načtení se už nedohrává
        -- zabití bosse už zapsal jiný zdroj (GUID bylo čitelné)
        if lastKillAt and GetTime() - lastKillAt < 15 then
            local npcs = CardNpcs()[ref] or {}
            for _, npc in ipairs(npcs) do
                local rec = C.npcs[npc]
                if rec and rec.lk and time() - rec.lk < 15 then return end
            end
        end
    end
    local now = at or time()
    local before = ref > 0 and State(ref)
    local b = C.bosses[encounterID] or {}
    local firstKill = (before and before.kills or b.k or 0) == 0
    C.bosses[encounterID] = b
    b.k = (b.k or 0) + 1
    if not b.f or now < b.f then b.f, b.fb = now, PlayerName() end
    if not at and IsNight() then b.n = 1 end
    local day = Day(now)
    if b.dy ~= day then b.dc, b.dy = (b.dc or 0) + 1, day end
    if quiet then return end
    if ns.Settings then ns.Settings.PlayKillSound(false, firstKill) end
    if ref > 0 then
        local after = State(ref)
        Discover(ref, before, after, name)
        Bounty(ref, name, after)
    end
    Flush()
end

-- Ve Forever hra BOSS_KILL neposílá, jen ENCOUNTER_END (ověřeno sondou v Deadmines 16. 11. 2026).
-- Zabití bossů, která sonda zapsala dřív, než to Tracker uměl, se dohrají jednou do sbírky.
local function SyncProbeBosses()
    local list = DB.probe and DB.probe.encounters
    local since = C.bossSync or 0
    local last = since
    for _, e in ipairs(type(list) == "table" and list or {}) do
        if e.success == 1 and type(e.id) == "number" and type(e.t) == "number" and e.t > since then
            BossKill(e.id, e.name, e.t, true)
            if e.t > last then last = e.t end
        end
    end
    C.bossSync = math.max(last, time())
end

----------------------------------------------------------------------
-- zabití bossů z herních statistik (zpětně, i z doby před instalací addonu)
----------------------------------------------------------------------
-- Forever okno statistik nemá, ale server je počítá (GetStatistic(1197) "Total kills" vrací číslo). Po tvorech
-- jsou jen statistiky posledních bossů dungeonů a raidů; achievementy Spelunker / Conqueror mají v kritériích
-- další bosse (zabit ano / ne). Tabulky z klienta Forever 1.60.1.71139 (wago.tools: Achievement, CriteriaTree,
-- Criteria typ 0 = zabij tvora, Asset = NPC). Statistiky jsou po postavách: každá postava si při přihlášení
-- zapíše své (collection.statKills[postava][npc]), sbírka bere součet postav, a když sledování ve hře
-- napočítalo víc, platí to (stejná zabití jsou ve statistice i ve sledování - sčítat by je zdvojilo).
-- Importované první zabití nemá datum ani místo: rec.fs = 1 (okno píše "podle herních statistik").
local BOSS_STATISTICS = {
    [1092] = 4275, [1093] = 3976, [1094] = 7267, [1095] = 9019, [1096] = 10363, [1097] = 10440,
    [1098] = 10184, [6137] = 4829, [6139] = 4421, [6140] = 7800, [6141] = 7358, [6142] = 2748,
    [6143] = 12201, [6144] = 5709, [6145] = 9568, [6146] = 11501, [15028] = 3654, [15030] = 1853,
    [15031] = 10440, [63570] = 639, [63571] = 250657, [63572] = 246020, [63574] = 261809,
    [63575] = 255702, [63580] = 250079, [63581] = 259912,
}
local BOSS_ACHIEVEMENTS = { 684, 62031, 62032, 62033, 62034, 62035, 64016, 64017, 64018, 64019, 64030 }
local STATS_DELAY = 3  -- s po prvním vstupu do světa (data statistik dorazí se zpožděním)

local function StatNumber(id)
    local ok, value = Call(GetStatistic, id)
    local n = ok and tonumber(value)  -- "2289", nebo "--", když postava nemá nic
    return n and n > 0 and math.floor(n) or nil
end

-- { [npc] = zabití } pro přihlášenou postavu
local function CharacterBossKills()
    local out = {}
    if type(GetStatistic) == "function" then
        for stat, npc in pairs(BOSS_STATISTICS) do
            local n = StatNumber(stat)
            if n then out[npc] = math.max(out[npc] or 0, n) end
        end
    end
    if type(GetAchievementNumCriteria) == "function" and type(GetAchievementCriteriaInfo) == "function" then
        for _, achievement in ipairs(BOSS_ACHIEVEMENTS) do
            local ok, count = Call(GetAchievementNumCriteria, achievement)
            for i = 1, (ok and type(count) == "number") and count or 0 do
                -- criteriaString, criteriaType, completed, quantity, reqQuantity, charName, flags, assetID, …
                local res = { pcall(GetAchievementCriteriaInfo, achievement, i) }
                local kind, done, npc = res[3], res[4], res[9]
                if res[1] and not IsSecret(kind) and not IsSecret(done) and not IsSecret(npc)
                    and kind == 0 and done == true and type(npc) == "number" and npc > 0 then
                    out[npc] = math.max(out[npc] or 0, 1)
                end
            end
        end
    end
    return out
end

function T.ImportStatistics()
    if not C then return end
    local me = PlayerName()
    if not me then return end
    local key = me .. "-" .. (select(2, Call(GetRealmName)) or "")
    C.statKills = C.statKills or {}
    C.statKills[key] = CharacterBossKills()
    local totals, by = {}, {}
    for char, kills in pairs(C.statKills) do
        for npc, n in pairs(kills) do
            totals[npc] = (totals[npc] or 0) + n
            by[npc] = by[npc] or char:match("^(.-)%-") or char
        end
    end
    local changed = 0
    for npc, n in pairs(totals) do
        local rec = NpcRec(npc)
        if (rec.k or 0) < n then
            if not rec.f then rec.f, rec.fb, rec.fs = time(), by[npc], 1 end
            rec.s = rec.s or rec.f
            rec.k = n
            changed = changed + 1
            Changed(npc)
        end
    end
    return changed
end

local function Seen(npc)
    local rec = C.npcs[npc]
    if rec and rec.s then return end
    local ref = CardOf(npc)
    if not ref then return end  -- Stopa jen u tvorů z bestiáře (ne u každého NPC ve městě)
    local before = State(ref)
    rec = NpcRec(npc)
    rec.s = time()
    Discover(ref, before, State(ref))
    Changed(npc)
end

----------------------------------------------------------------------
-- jednotky: identita, katalog tvorů, Stopa
----------------------------------------------------------------------

local function ReadUnit(unit)
    local ok, exists = Call(UnitExists, unit)
    if not ok or exists ~= true then return nil end
    local _, player = Call(UnitIsPlayer, unit)
    if player == true then return nil end
    local r = {}
    local okG, guid = Call(UnitGUID, unit)
    r.guid = okG and guid or nil
    r.npc = ParseNpc(r.guid)
    local _
    _, r.name = Call(UnitName, unit)
    _, r.dead = Call(UnitIsDead, unit)
    _, r.tapDenied = Call(UnitIsTapDenied, unit)
    _, r.attackable = Call(UnitCanAttack, "player", unit)
    _, r.level = Call(UnitLevel, unit)
    RememberLevel(r.guid, r.level)
    return r
end

local function Catalog(unit, npc)
    local cat = CAT.creatures[npc]
    if not cat then
        if CAT.count >= CREATURE_CAP then return end
        CAT.count = CAT.count + 1
        cat = { seen = 0 }
        CAT.creatures[npc] = cat
    end
    cat.seen = cat.seen + 1
    if cat.seen > 1 and cat.typeID and cat.seen % 20 ~= 0 then return end  -- údaje stačí obnovit občas
    local _, name = Call(UnitName, unit)
    local _, ctype, ctypeID = Call(UnitCreatureType, unit)
    local _, family, familyID = Call(UnitCreatureFamily, unit)
    local _, class = Call(UnitClassification, unit)
    local _, level = Call(UnitLevel, unit)
    local _, reaction = Call(UnitReaction, unit, "player")
    local function Set(key, v) if v ~= nil and v ~= SECRET then cat[key] = v end end
    Set("name", name); Set("type", ctype); Set("typeID", ctypeID); Set("family", family)
    Set("familyID", familyID); Set("class", class); Set("reaction", reaction)
    if type(level) == "number" and level > 0 then
        cat.minLevel = math.min(cat.minLevel or level, level)
        cat.maxLevel = math.max(cat.maxLevel or level, level)
    end
    local zone = Zone()
    if zone then
        cat.zones = cat.zones or {}
        cat.zones[zone] = true
    end
end

local function Engage(who, unit)
    local ok, guid = Call(UnitGUID, unit)
    if not ok or not PlainGuid(guid) or not ParseNpc(guid) then return end
    if not engaged[guid] then
        engagedCount = engagedCount + 1
        if engagedCount > ENGAGED_CAP then engaged, engagedCount = {}, 1 end
    end
    engaged[guid] = GetTime()
end

local function Track(unit)
    local r = ReadUnit(unit)
    cache[unit], deadDone[unit] = r, nil
    if not r then return end
    if r.dead == true then deadDone[unit] = true end
    if r.npc then
        local _, onTaxi = Call(UnitOnTaxi, "player")
        if onTaxi == true then return end
        Catalog(unit, r.npc)
        if r.attackable == true then Seen(r.npc) end
    end
end

----------------------------------------------------------------------
-- zdroje zabití
----------------------------------------------------------------------

local function OwnUnitDeath(unit)
    if deadDone[unit] then return end
    deadDone[unit] = true
    local now = ReadUnit(unit)
    local known = now
    if (not now or not PlainGuid(now.guid)) and cache[unit] and PlainGuid(cache[unit].guid) then
        known = cache[unit]  -- hra mohla identitu v boji schovat; platí, co jsme přečetli dřív
    end
    if not known or not known.npc then return end
    local tapDenied = now and now.tapDenied
    local hit = engaged[known.guid]
    if tapDenied == false and hit and GetTime() - hit < ENGAGED_TTL then
        T.Kill(known.npc, known.guid, known.name ~= SECRET and known.name or nil)
    end
end

local function OnUnitHealth(unit)
    if not TRACKED[unit] then return end
    local ok, dead = pcall(UnitIsDead, unit)
    if not ok or IsSecret(dead) then return end
    if dead then
        OwnUnitDeath(unit)
    elseif deadDone[unit] then
        deadDone[unit] = nil
    end
end

local function OnPartyKill(attacker, target)
    if IsSecret(target) then return end  -- tajné: zbývá smrt jednotky z paměti, BOSS_KILL a hláška o XP
    local npc = ParseNpc(target)
    if not npc then return end
    local name
    local ok, token = Call(UnitTokenFromGUID, target)
    if ok and type(token) == "string" and token ~= SECRET then
        local _, n = Call(UnitName, token)
        if n ~= SECRET then name = n end
    end
    T.Kill(npc, target, name)
end

local npcByName  -- anglické jméno → NPC z dat webu (pro hlášku o XP)
local function NpcByName(name)
    if not npcByName then
        npcByName = {}
        local D = Data()
        if D then
            for npc, v in pairs(D.npcs) do
                if not npcByName[v[2]] then npcByName[v[2]] = npc end
            end
        end
    end
    return npcByName[name]
end

local function OnXp(text)
    if IsSecret(text) or type(text) ~= "string" or not xpPattern then return end
    local name = text:match(xpPattern)
    if not name then return end  -- XP za quest, objevení místa…
    if lastKillName == name and lastKillAt and GetTime() - lastKillAt < XP_WINDOW then return end
    local npc = NpcByName(name)
    if npc then T.Kill(npc, nil, name) end
end

local function OnLootOpened()
    if not C or type(GetLootSourceInfo) ~= "function" then return end
    local okN, n = Call(GetNumLootItems)
    if not okN or type(n) ~= "number" then return end
    local seenNow, touched = {}, {}
    for slot = 1, n do
        local okL, link = Call(GetLootSlotLink, slot)
        local item = okL and type(link) == "string" and link ~= SECRET and tonumber(link:match("item:(%d+)"))
        local res = { pcall(GetLootSourceInfo, slot) }
        if item and res[1] then
            for i = 2, #res, 2 do
                local guid = Plain(res[i])
                local npc = PlainGuid(guid) and ParseNpc(guid)
                if npc and not looted[guid] then
                    local qty = Plain(res[i + 1])
                    local ref = CardOf(npc)
                    if ref and not touched[ref] then touched[ref] = State(ref) end
                    local rec = NpcRec(npc)
                    rec.l = rec.l or {}
                    rec.l[item] = (rec.l[item] or 0) + (type(qty) == "number" and qty or 1)
                    seenNow[guid] = true
                end
            end
        end
    end
    for guid in pairs(seenNow) do looted[guid] = true end  -- znovu otevřená mrtvola se nepočítá
    for ref, before in pairs(touched) do Discover(ref, before, State(ref)) end
    Flush()
end

-- Smrt hráče ("Zabil tě N×", tajný poznatek "Padni jeho rukou"): připíše se tvorovi, který dal smrtící ránu,
-- ne tomu v cíli. Smrtící rána je první událost rekapitulace smrti (C_DeathRecap; Blizzard_DeathRecap ji
-- značí causedDeath = i == 1). Rekapitulace bývá hotová až chvíli po PLAYER_DEAD, proto se zkouší opakovaně.
-- Jméno z rekapitulace se spáruje s tvory, které addon v okamžiku smrti viděl (cíl, myš, jmenovky), jinak
-- s jedinečným jménem v datech bestiáře. Pád, prostředí nebo skrytý útočník se nepřipíšou nikomu. Když
-- rekapitulace ve hře není nebo nedorazí, platí záloha: tvor v cíli (dřívější chování).
local DEATH_RETRY, DEATH_ATTEMPTS = 0.5, 10
local deathSerial = 0

local function RecordDeath(npc, name)
    local ref = CardOf(npc)
    local before = State(ref)
    local rec = NpcRec(npc)
    rec.d = (rec.d or 0) + 1
    if ref then Discover(ref, before, State(ref), name) end
    Flush()
end

-- (jméno vraha, čekat dál): nil, true = rekapitulace ještě není; nil, false = vrah není tvor (nebo je skrytý)
local function KillerName()
    local ok, has = Call(C_DeathRecap.HasRecapEvents)
    if ok and has == false then return nil, true end
    local okE, events = Call(C_DeathRecap.GetRecapEvents)
    if not okE or events == nil then return nil, true end
    if type(events) ~= "table" then return nil, false end  -- tajné
    local ev = events[1]
    if IsSecret(ev) then return nil, false end
    if type(ev) ~= "table" then return nil, true end
    local hide, name = ev.hideCaster, ev.sourceName
    if IsSecret(hide) or hide == true or IsSecret(name) then return nil, false end
    if type(name) == "string" and name ~= "" then return name, false end
    return nil, false
end

local function OnPlayerDead()
    deathSerial = deathSerial + 1
    local serial = deathSerial
    local candidates = {}  -- NPC → jméno: tvorové, které addon v okamžiku smrti viděl
    local function Candidate(r)
        if r and r.npc and r.attackable == true and type(r.name) == "string" and r.name ~= SECRET then
            candidates[r.npc] = r.name
        end
    end
    for unit in pairs(TRACKED) do
        Candidate(cache[unit])
        Candidate(ReadUnit(unit))
    end
    local target = ReadUnit("target") or cache.target
    if not (target and target.npc and target.attackable == true) then target = nil end
    local function Fallback()
        if target then RecordDeath(target.npc, target.name ~= SECRET and target.name or nil) end
    end
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents and C_Timer and C_Timer.After) then
        Fallback()
        return
    end
    local function ResolveNpc(name)
        local found
        for npc, n in pairs(candidates) do
            if n == name then
                if found and found ~= npc then return nil end  -- dva různí tvorové stejného jména
                found = npc
            end
        end
        if found then return found end
        local D = Data()
        for npc, v in pairs(D and D.npcs or {}) do
            if v[2] == name then
                if found and found ~= npc then return nil end
                found = npc
            end
        end
        return found
    end
    local attempts = 0
    local function Resolve()
        if serial ~= deathSerial then return end  -- mezitím další smrt
        attempts = attempts + 1
        local ok, name, waiting = pcall(KillerName)
        if not ok or waiting then
            if attempts < DEATH_ATTEMPTS then C_Timer.After(DEATH_RETRY, Resolve) else Fallback() end
            return
        end
        local npc = name and ResolveNpc(name)
        if npc then RecordDeath(npc, name) end
    end
    C_Timer.After(DEATH_RETRY, Resolve)
end

----------------------------------------------------------------------
-- start a příkazy
----------------------------------------------------------------------

local function InitDB()
    WowfCZ_BestiarDB = WowfCZ_BestiarDB or {}
    DB = WowfCZ_BestiarDB
    DB.collection = DB.collection or {}
    C = DB.collection
    C.version = 1
    C.npcs = C.npcs or {}
    C.bosses = C.bosses or {}
    C.bounties = C.bounties or {}
    DB.tracker = DB.tracker or {}
    CAT = DB.tracker
    CAT.creatures = CAT.creatures or {}
    CAT.count = CAT.count or 0
    local fmt = COMBATLOG_XPGAIN_FIRSTPERSON
    if type(fmt) == "string" and fmt:find("%%s") and fmt:find("%%d") then
        local head = fmt:sub(1, fmt:find("%%d") - 1):gsub("%%%d?%$?s", "\1")
        head = head:gsub("([%(%)%.%+%-%*%?%[%]%^%$%%])", "%%%1")
        xpPattern = "^" .. head:gsub("\1", "(.-)", 1) .. "%d"
    else
        xpPattern = "^(.-) dies, you gain %d"
    end
    SyncProbeBosses()
end

local statsImported = false
local HANDLERS = {
    PARTY_KILL = OnPartyKill,
    UNIT_HEALTH = OnUnitHealth,
    UNIT_FLAGS = OnUnitHealth,
    NAME_PLATE_UNIT_ADDED = Track,
    NAME_PLATE_UNIT_REMOVED = function(unit)
        local ok, dead = pcall(UnitIsDead, unit)
        if ok and dead == true then OwnUnitDeath(unit) end
        cache[unit], deadDone[unit] = nil, nil
    end,
    PLAYER_TARGET_CHANGED = function() Track("target"); Engage("me", "target") end,
    UPDATE_MOUSEOVER_UNIT = function() Track("mouseover") end,
    PLAYER_SOFT_ENEMY_CHANGED = function()
        Track("softenemy")
        if InCombatLockdown() then Engage("me", "softenemy") end
    end,
    UNIT_TARGET = function(unit) if unit == "pet" then Engage("pet", "pettarget") end end,
    PLAYER_REGEN_DISABLED = function() Engage("me", "target"); Engage("pet", "pettarget") end,
    PLAYER_REGEN_ENABLED = Flush,
    CHAT_MSG_COMBAT_XP_GAIN = OnXp,
    LOOT_OPENED = OnLootOpened,
    BOSS_KILL = function(encounterID, name)
        if not IsSecret(encounterID) then BossKill(encounterID, Plain(name)) end
    end,
    ENCOUNTER_END = function(encounterID, name, _, _, success)
        if IsSecret(encounterID) or IsSecret(success) or success ~= 1 then return end
        BossKill(encounterID, Plain(name))
    end,
    PLAYER_DEAD = OnPlayerDead,
    PLAYER_ENTERING_WORLD = function()
        if statsImported then return end
        statsImported = true
        if C_Timer and C_Timer.After then
            C_Timer.After(STATS_DELAY, function() pcall(T.ImportStatistics) end)
        else
            T.ImportStatistics()
        end
    end,
}

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... == ADDON then InitDB() end
        return
    end
    if not C then return end
    local ok, err = pcall(HANDLERS[event], ...)
    if not ok and DB then
        DB.errors = DB.errors or {}
        if #DB.errors < 50 then DB.errors[#DB.errors + 1] = event .. ": " .. tostring(err):sub(1, 200) end
    end
end)
frame:RegisterEvent("ADDON_LOADED")
for event in pairs(HANDLERS) do pcall(frame.RegisterEvent, frame, event) end

local function Slash(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    if cmd == "foto" and ns.Photo then
        ns.Photo.Slash((msg or ""):match("^%s*%S*%s*(.*)$"))
        return
    end
    if cmd == "sonda" then
        DB.probeOn = not DB.probeOn
        DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "Sonda detekce zabití (fáze 0): " ..
            (DB.probeOn and "zapnutá" or "vypnutá") .. " – projeví se po /reload.")
        return
    end
    if cmd == "nastaveni" or cmd == "nastavení" or cmd == "options" then
        if ns.OpenSettings then ns.OpenSettings() end
        return
    end
    for _, option in ipairs(T.settings) do
        if cmd == option.command then
            local enabled = not T.Setting(option.key)
            T.SetSetting(option.key, enabled)
            DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. option.label .. ": " .. (enabled and "zapnuto" or "vypnuto"))
            return
        end
    end
    if cmd ~= "" and ns.ProbeSlash and ns.ProbeSlash(msg) then return end
    if ns.OpenBestiary and cmd == "" then ns.OpenBestiary() return end
    local s = T.Summary()
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. string.format(
        "Karet: %d · stopa %d · uloven %d · prozkoumán %d · mistr lovec %d · zabití %d",
        s.cards, s.stages[1], s.stages[2], s.stages[3], s.stages[4], s.kills))
    if not Data() or s.cards == 0 then
        DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "Chybí data karet (Data/BestiarData.lua z webu).")
    end
end

SLASH_WOWFCZBESTIAR1 = "/bestiar"
SLASH_WOWFCZBESTIAR2 = "/bestiář"
SlashCmdList.WOWFCZBESTIAR = function(msg)
    if not C then return end
    local ok, err = pcall(Slash, msg)
    if not ok then DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "Chyba: " .. tostring(err)) end
end
