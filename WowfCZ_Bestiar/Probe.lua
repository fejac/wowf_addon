----------------------------------------------------------------------
-- WoWF.cz – Bestiář, fáze 0: sonda detekce zabití (docs/bestiary-proposal.md, kapitola 4)
--
-- Nic nekreslí. Poslouchá všechno, z čeho by addon mohl poznat, že hráč zabil tvora, a zapisuje,
-- co z toho ve hře opravdu chodí a co hra před addony tají (secret values):
--   PARTY_KILL(attackerGUID, targetGUID)   - zabití hráčem nebo členem skupiny (ve Forever samostatná událost,
--                                            mimo combat log; tajná, když hra tají identitu jednotek)
--   UNIT_DIED(unitGUID)                    - smrt jakékoli jednotky v dosahu
--   UNIT_HEALTH / UNIT_FLAGS               - sledovaná jednotka (cíl, myš, měkký cíl, jmenovka) je mrtvá
--   NAME_PLATE_UNIT_REMOVED                - jmenovka zmizela a jednotka je mrtvá
--   CHAT_MSG_COMBAT_XP_GAIN                - "X dies, you gain N experience." (podle jména)
--   LOOT_OPENED + GetLootSourceInfo        - kořist a z koho je
--   BOSS_KILL / ENCOUNTER_END              - bossové instancí
-- Combat log (COMBAT_LOG_EVENT_UNFILTERED) sonda NEregistruje: hra to addonům zakazuje a ukáže okno
-- „addon byl zablokován“ (ověřeno ve hře 11. 11. 2026). Zapisuje jen C_CombatLog.IsCombatLogRestricted().
-- Kdyby hra zablokovala ještě něco jiného, ADDON_ACTION_FORBIDDEN/BLOCKED se tiše uloží do P.blocked.
-- Identitu jednotek (GUID → NPC ID, jméno, typ, rodina, klasifikace, level, tag) čte při změně cíle, najetí
-- myší, měkkém cíli a objevení jmenovky a pamatuje si ji pro případ, že ji hra v boji schová.
--
-- Jedno zabití = jeden záznam (kills), do kterého se sbíhají všechny zdroje, které ho zachytily
-- (src[zdroj] = zpoždění v s od prvního zdroje). Z toho jde spočítat, který zdroj co pokryje.
--
-- Sonda je volitelná (/bestiar sonda, projeví se po /reload): hráčům nic nepíše a nic nesleduje. Zapnutá je sama,
-- když už v SavedVariables data sondy jsou (vývojová instalace z fáze 0). Sledování bestiáře je Tracker.lua.
-- Příkazy (se zapnutou sondou): /bestiar test | podrobne | stav | cil | api | smazat
-- Data: WowfCZ_BestiarDB.probe (vyhodnotí backend/scripts/bestiary_probe_report.py)
----------------------------------------------------------------------

local ADDON, ns = ...
ns = ns or {}
local PREFIX = "|cff66ccff[Bestiář]|r "
local SECRET = "<secret>"          -- hodnota, kterou hra tají (nesmí se porovnat ani použít jako klíč)
local LOG_CAP = 4000               -- záznamů v kruhovém logu
local KILL_CAP = 1500              -- uložených zabití
local RECENT_CAP = 300             -- zabití, ke kterým se ještě mohou přidat další zdroje
local CREATURE_CAP = 6000          -- NPC s přečteným typem a levelem
local SAMPLE_CAP = 20              -- vzorků textu (hláška o XP…)
local MATCH_BY_NAME = 15           -- s: jak dlouho po smrti se zdroj bez GUID přiřadí podle jména
local MATCH_BY_TIME = 1.5          -- s: zdroj bez GUID i jména (vše tajné) se přiřadí k zabití jen podle času
local PRINT_DELAY = 3              -- s: výpis zabití počká, až se sejdou ostatní zdroje

-- zdroje v pořadí výpisu
local SOURCES = { "party_kill", "unit_died", "unit_dead", "plate_removed", "xp", "loot", "boss" }
local SOURCE_LABEL = { party_kill = "PARTY_KILL", unit_died = "UNIT_DIED", unit_dead = "smrt jednotky",
    plate_removed = "zmizení jmenovky", xp = "hláška XP", loot = "kořist", boss = "BOSS_KILL" }
-- zdroje, které samy dokazují, že zabití patří hráči (nebo jeho skupině)
local OWN_SOURCES = { party_kill = true, xp = true, loot = true, boss = true }

local RESTRICTIONS = { [0] = "Combat", "Encounter", "ChallengeMode", "PvPMatch", "Map", "Chat" }

local P                            -- WowfCZ_BestiarDB.probe
local opt = {}                     -- výpis se zapíná jen pro aktuální relaci
local recent, recentOrder = {}, {} -- GUID → záznam zabití (jen v paměti)
local cache = {}                   -- token → poslední přečtená identita (i tajná)
local deadDone = {}                -- token → smrt už zapsaná
local xpPattern
local frame = CreateFrame("Frame")

----------------------------------------------------------------------
-- pomocné
----------------------------------------------------------------------

local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function Plain(v) if IsSecret(v) then return SECRET end return v end

local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg) end

-- Bezpečné volání API, které nemusí existovat nebo může s tajnou hodnotou spadnout.
-- Vrací ok a první dvě návratové hodnoty, tajné nahrazené značkou SECRET.
local function Call(fn, ...)
    if type(fn) ~= "function" then return false, "missing" end
    local ok, a, b = pcall(fn, ...)
    if not ok then return false, "error" end
    return true, Plain(a), Plain(b)
end

local function Count(key) P.stats[key] = (P.stats[key] or 0) + 1 end

local function Path(root, path)
    local v = root
    for part in path:gmatch("[^%.]+") do
        if type(v) ~= "table" then return nil end
        v = v[part]
    end
    return v
end

local function ParseGuid(guid)
    if type(guid) ~= "string" or guid == SECRET then return nil end
    local kind = guid:match("^(%a+)%-")
    if kind == "Creature" or kind == "Vehicle" then
        return kind, tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
    end
    return kind
end

local function TokenKind(unit) return unit:match("^nameplate") and "nameplate" or unit end

-- Stav hry v okamžiku události: kde, s kým, v boji, která omezení addonů jsou aktivní.
local function Context()
    local c = {}
    local ok, inInstance, kind = Call(IsInInstance)
    c.inst = ok and inInstance == true and kind or "world"
    c.grp = (IsInRaid and IsInRaid() and "raid") or (IsInGroup and IsInGroup() and "party") or "solo"
    c.combat = (InCombatLockdown and InCombatLockdown()) or nil
    local active = Path(_G, "C_RestrictedActions.IsAddOnRestrictionActive")
    if active then
        local list
        for id = 0, #RESTRICTIONS do
            local okR, on = Call(active, id)
            if okR and on == true then list = (list and list .. "," or "") .. RESTRICTIONS[id] end
        end
        c.restr = list
    end
    local ok2, restricted = Call(Path(_G, "C_CombatLog.IsCombatLogRestricted"))
    if ok2 then c.cl = restricted end
    local ok3, map = Call(Path(_G, "C_Map.GetBestMapForUnit"), "player")
    if ok3 and type(map) == "number" then c.zone = map end
    return c
end

local function CtxTag(c) return c.inst .. "/" .. c.grp .. "/" .. (c.combat and "boj" or "klid") end

local function Log(event, data)
    data = data or {}
    data.e, data.t = event, time()
    P.logPos = P.logPos % LOG_CAP + 1
    P.log[P.logPos] = data
    if opt.raw then
        local parts = {}
        for k, v in pairs(data) do
            if k ~= "e" and k ~= "t" and type(v) ~= "table" then parts[#parts + 1] = k .. "=" .. tostring(v) end
        end
        table.sort(parts)
        Print("|cff999999" .. event .. "|r " .. table.concat(parts, " "))
    end
end

local function Sample(list, text)
    if #list < SAMPLE_CAP then list[#list + 1] = text end
end

----------------------------------------------------------------------
-- identita jednotky
----------------------------------------------------------------------

-- Přečte, co hra o jednotce řekne. Každý údaj může být SECRET, nil (API chybí) nebo "error".
local function ReadUnit(unit)
    local ok, exists = Call(UnitExists, unit)
    if not ok or exists ~= true then return nil end
    local r = { unit = unit, gt = GetTime() }
    local okS, idSecret = Call(Path(_G, "C_Secrets.ShouldUnitIdentityBeSecret"), unit)
    if okS then r.idSecret = idSecret end
    local okG, guid = Call(UnitGUID, unit)
    r.guid = okG and guid or "error"
    r.kind, r.npc = ParseGuid(r.guid)
    local _
    _, r.name = Call(UnitName, unit)
    _, r.level = Call(UnitLevel, unit)
    _, r.class = Call(UnitClassification, unit)
    _, r.ctype, r.ctypeID = Call(UnitCreatureType, unit)
    _, r.family, r.familyID = Call(UnitCreatureFamily, unit)
    _, r.dead = Call(UnitIsDead, unit)
    _, r.tapDenied = Call(UnitIsTapDenied, unit)
    _, r.player = Call(UnitIsPlayer, unit)
    _, r.attackable = Call(UnitCanAttack, "player", unit)
    _, r.reaction = Call(UnitReaction, unit, "player")
    return r
end

local function GuidOutcome(r)
    if not r then return "none" end
    if r.guid == SECRET then return "secret" end
    if r.guid == "error" then return "error" end
    if r.guid == nil then return "nil" end
    return "guid"
end

-- Zapíše tvora do katalogu (typ, rodina, klasifikace, rozsah levelů, lokace) - podklad i pro fázi 1.
local function RememberCreature(r, ctx)
    if not r or not r.npc or r.player == true then return end
    local c = P.creatures[r.npc]
    if not c then
        if P.creatureCount >= CREATURE_CAP then return end
        P.creatureCount = P.creatureCount + 1
        c = { seen = 0 }
        P.creatures[r.npc] = c
    end
    c.seen = c.seen + 1
    local function Set(key, v) if v ~= nil and v ~= SECRET and v ~= "error" then c[key] = v end end
    Set("name", r.name); Set("type", r.ctype); Set("typeID", r.ctypeID); Set("family", r.family)
    Set("familyID", r.familyID); Set("class", r.class); Set("reaction", r.reaction)
    if type(r.level) == "number" then
        c.minLevel = math.min(c.minLevel or r.level, r.level)
        c.maxLevel = math.max(c.maxLevel or r.level, r.level)
    end
    if ctx.zone then
        c.zones = c.zones or {}
        c.zones[ctx.zone] = true
    end
    -- které údaje byly tajné, i když GUID ne
    for _, key in ipairs({ "name", "ctype", "family", "level", "class" }) do
        if r[key] == SECRET then Count("field-secret|" .. key) end
    end
end

-- Nová jednotka pod tokenem (cíl, myš, měkký cíl, jmenovka).
local function Track(unit, why)
    local r = ReadUnit(unit)
    cache[unit], deadDone[unit] = r, nil
    if not r or r.player == true then return end
    local ctx = Context()
    Count("read|" .. TokenKind(unit) .. "|" .. CtxTag(ctx) .. "|" .. GuidOutcome(r))
    if r.idSecret ~= nil then Count("idSecret|" .. CtxTag(ctx) .. "|" .. tostring(r.idSecret)) end
    RememberCreature(r, ctx)
    if r.dead == true then deadDone[unit] = true end
    if opt.raw and why then Log(why, { unit = unit, guid = r.guid, name = r.name, npc = r.npc }) end
end

----------------------------------------------------------------------
-- záznamy zabití
----------------------------------------------------------------------

local function Owned(rec)
    for src in pairs(rec.src) do if OWN_SOURCES[src] then return true end end
    return rec.tapDenied == false
end

local function PrintKill(rec)
    if not opt.kills then return end
    -- cizí zabití (tvor s cizím tagem) jen v podrobném výpisu, jinak by ve městě zaplavila chat
    if rec.tapDenied == true and not Owned(rec) and not opt.raw then return end
    local srcs = {}
    for _, s in ipairs(SOURCES) do
        if rec.src[s] then
            srcs[#srcs + 1] = SOURCE_LABEL[s] .. (rec.src[s] > 0 and string.format(" +%.1fs", rec.src[s]) or "")
        end
    end
    local who = rec.name or (rec.guid == SECRET and "|cffff6060(tajné)|r") or "?"
    local id = rec.npc and (" #" .. rec.npc) or ""
    local tag = rec.tapDenied == true and "|cffff9900cizí tag|r"
        or (Owned(rec) and "|cff60ff60můj|r") or "|cffaaaaaa?|r"
    local ident = rec.ident and (" [id: " .. rec.ident .. "]") or ""
    if rec.petTarget or rec.petAtDeath then ident = ident .. " [cíl mazlíčka]" end
    if rec.myTarget then ident = ident .. " [tvůj cíl]" end
    Print(string.format("%s%s%s – %s · tag %s · %s", who, id, ident, table.concat(srcs, ", "), tag,
        CtxTag(rec.ctx)))
end

local function NewKill(guid)
    local rec = { t = time(), gt = GetTime(), guid = guid, src = {}, ctx = Context() }
    local kills = P.kills
    kills[#kills + 1] = rec
    if #kills > KILL_CAP then table.remove(kills, 1) end
    if type(guid) == "string" and guid ~= SECRET then
        recent[guid] = rec
    end
    recentOrder[#recentOrder + 1] = rec
    if #recentOrder > RECENT_CAP then
        local old = table.remove(recentOrder, 1)
        if old.guid and recent[old.guid] == old then recent[old.guid] = nil end
    end
    C_Timer.After(PRINT_DELAY, function() PrintKill(rec) end)
    return rec
end

local function PlainGuid(guid) return type(guid) == "string" and guid ~= SECRET and guid ~= "error" end

-- Na koho útočil hráč a mazlíček: GUID → { me = čas, pet = čas }. Cíl mazlíčka hra po smrti tvora ruší,
-- proto si ho pamatujeme průběžně (UNIT_TARGET pro "pet", změna cíle hráče, začátek boje).
local engaged, engagedCount = {}, 0
local function Engage(who, unit)
    local ok, guid = Call(UnitGUID, unit)
    if not ok or not PlainGuid(guid) then return end
    if not engaged[guid] then
        engagedCount = engagedCount + 1
        if engagedCount > 500 then engaged, engagedCount = {}, 1 end
        engaged[guid] = {}
    end
    engaged[guid][who] = GetTime()
end

-- Najde zabití, ke kterému patří zdroj, který ho nezná podle GUID: podle jména, nebo (jméno chybí či je tajné)
-- jen podle času. Zdroj s GUID se připojí jen k zabití, které GUID ještě nemá.
-- Tentýž zdroj se smí opakovat jen těsně po sobě (smrt hlásí cíl, měkký cíl i jmenovka zároveň).
local function FindKill(src, name, withGuid)
    local now = GetTime()
    local named = name and name ~= SECRET
    for i = #recentOrder, 1, -1 do
        local rec = recentOrder[i]
        local age = now - rec.gt
        if age > MATCH_BY_NAME then break end
        if (not rec.src[src] or age < 0.5) and not (withGuid and PlainGuid(rec.guid)) then
            if named and rec.name == name then return rec end
            -- jméno neznáme na jedné ze stran (tajné PARTY_KILL a pak smrt jmenovky z paměti): rozhodne čas
            if (not named or rec.name == nil) and age <= MATCH_BY_TIME then return rec end
        end
    end
end

-- zdroje, které smějí založit nové zabití, i když neznají GUID (jinak by se jen připojily k existujícímu)
local CREATES_WITHOUT_GUID = { party_kill = true, xp = true, boss = true, unit_dead = true, plate_removed = true }

-- Zdroj src zachytil smrt jednotky guid. info = přečtená identita (z ReadUnit), může chybět.
local function Observe(src, guid, info, extra)
    local plain = PlainGuid(guid)
    local kind, npc = ParseGuid(guid)
    if plain and kind ~= "Creature" and kind ~= "Vehicle" then
        Count("death-other|" .. src .. "|" .. tostring(kind))
        return
    end
    local name = info and info.name
    local rec = plain and recent[guid] or FindKill(src, name, plain)
    if not rec then
        if not plain and not CREATES_WITHOUT_GUID[src] then
            -- tajná smrt cizí jednotky (UNIT_DIED v instanci…), kořist bez zdroje: jen počítadlo
            Count("unmatched|" .. src .. "|" .. CtxTag(Context()))
            return
        end
        rec = NewKill(plain and guid or (guid == SECRET and SECRET) or nil)
    end
    if rec.src[src] == nil then rec.src[src] = math.floor((GetTime() - rec.gt) * 10 + 0.5) / 10 end
    Count("src|" .. src .. "|" .. (plain and "guid" or guid == SECRET and "secret" or "none") .. "|" .. CtxTag(rec.ctx))
    if plain and not PlainGuid(rec.guid) then rec.guid = guid; recent[guid] = rec end
    rec.npc = rec.npc or npc
    if info then
        if rec.name == nil and name ~= SECRET then rec.name = name end
        rec.class = rec.class or (info.class ~= SECRET and info.class or nil)
        rec.level = rec.level or (type(info.level) == "number" and info.level or nil)
        if info.tapDenied ~= nil and info.tapDenied ~= SECRET and rec.tapDenied == nil then
            rec.tapDenied = info.tapDenied
        end
    end
    if extra then for k, v in pairs(extra) do if rec[k] == nil then rec[k] = v end end end
    local e = PlainGuid(rec.guid) and engaged[rec.guid]
    if e then
        if e.pet then rec.petTarget = true end
        if e.me then rec.myTarget = true end
    end
    return rec
end

----------------------------------------------------------------------
-- smrt sledované jednotky (UNIT_HEALTH, UNIT_FLAGS, NAME_PLATE_UNIT_REMOVED)
----------------------------------------------------------------------

local function TrackedToken(unit)
    return unit == "target" or unit == "mouseover" or unit == "softenemy" or unit == "focus"
        or (type(unit) == "string" and unit:match("^nameplate%d+$") ~= nil)
end

local function UnitDeath(unit, src)
    if deadDone[unit] then return end
    deadDone[unit] = true
    local now = ReadUnit(unit)
    local known, ident = now, "live"
    -- hra mohla identitu v boji schovat: použijeme, co jsme přečetli dřív pod stejným tokenem
    if (not now or now.guid == SECRET) and cache[unit] and cache[unit].guid ~= SECRET then
        known, ident = cache[unit], "cache"
        if now and now.tapDenied ~= nil then known.tapDenied = now.tapDenied end
    elseif not now or now.guid == SECRET then
        ident = "secret"
    end
    Count("ident|" .. src .. "|" .. ident)
    local rec = Observe(src, known and known.guid, known, { ident = ident, token = TokenKind(unit) })
    if rec and now and now.tapDenied ~= nil and now.tapDenied ~= SECRET then rec.tapDenied = now.tapDenied end
    -- PARTY_KILL nechodí, když poslední ránu dá mazlíček (ověřeno ve hře): je tvor v okamžiku smrti
    -- ještě cílem mazlíčka? (hra cíl mazlíčka po smrti nejspíš hned ruší - proto i Engaged v Observe)
    if rec and rec.petAtDeath == nil then
        local okP, isPet = Call(UnitIsUnit, unit, "pettarget")
        if okP and isPet ~= SECRET then rec.petAtDeath = isPet and true or false end
    end
end

local function OnUnitHealth(unit)
    if not TrackedToken(unit) then return end
    local ok, dead = pcall(UnitIsDead, unit)
    if not ok or IsSecret(dead) then return end
    if dead then
        UnitDeath(unit, "unit_dead")
    elseif deadDone[unit] then
        deadDone[unit] = nil -- oživená, nebo token patří jiné jednotce
    end
end

----------------------------------------------------------------------
-- zdroje událostí
----------------------------------------------------------------------

local function OnPartyKill(attacker, target)
    local me = Plain(UnitGUID("player"))
    local by
    if IsSecret(attacker) then by = SECRET
    elseif attacker == me then by = "me"
    else
        by = "party"
        for _, u in ipairs({ "pet", "party1", "party2", "party3", "party4" }) do
            local g = Plain(UnitGUID(u))
            if g ~= SECRET and g == attacker then by = u == "pet" and "pet" or "party" break end
        end
    end
    target = Plain(target)
    Log("PARTY_KILL", { by = by, guid = target })
    -- jméno zkusíme dohledat přes token (cíl, jmenovka), pokud ho hra dá
    local info
    if target ~= SECRET then
        local ok, token = Call(UnitTokenFromGUID, target)
        if ok and type(token) == "string" and token ~= SECRET then info = ReadUnit(token) end
    end
    Observe("party_kill", target, info, { by = by })
end

local function OnUnitDied(guid)
    guid = Plain(guid)
    local kind = ParseGuid(guid)
    if guid ~= SECRET and kind ~= "Creature" and kind ~= "Vehicle" then
        Count("death-other|unit_died|" .. tostring(kind))
        return
    end
    local info
    if guid ~= SECRET then
        local ok, token = Call(UnitTokenFromGUID, guid)
        if ok and type(token) == "string" and token ~= SECRET then
            info = ReadUnit(token)
            Count("unit_died-token|" .. TokenKind(token))
        else
            Count("unit_died-token|none")
        end
    end
    if opt.raw then Log("UNIT_DIED", { guid = guid, name = info and info.name }) end
    Observe("unit_died", guid, info)
end

local function OnXp(text)
    if IsSecret(text) then
        Count("xp|secret")
        Log("XP", { text = SECRET })
        Observe("xp", SECRET, nil)
        return
    end
    Sample(P.samples.xp, text)
    local name = xpPattern and text:match(xpPattern)
    if not name then
        Count("xp|nomatch")
        return -- XP za quest, objevení místa…
    end
    Count("xp|match")
    Log("XP", { name = name })
    Observe("xp", nil, { name = name })
end

local function OnLootOpened()
    local okN, n = Call(GetNumLootItems)
    if not okN or type(n) ~= "number" then return end
    local hasSource = type(GetLootSourceInfo) == "function"
    Count("loot|" .. (hasSource and "source-api" or "no-source-api"))
    local found = {}
    for slot = 1, n do
        local item
        local okL, link = Call(GetLootSlotLink, slot)
        if okL and type(link) == "string" and link ~= SECRET then item = tonumber(link:match("item:(%d+)")) end
        if hasSource then
            local res = { pcall(GetLootSourceInfo, slot) }
            if not res[1] then
                Count("loot|source-error")
            else
                for i = 2, #res, 2 do
                    local guid = Plain(res[i])
                    if guid == SECRET then Count("loot|source-secret") end
                    if guid then
                        found[guid] = found[guid] or {}
                        if item then found[guid][item] = (found[guid][item] or 0) + (Plain(res[i + 1]) ~= SECRET and res[i + 1] or 1) end
                    end
                end
            end
        end
    end
    local any = false
    for guid, items in pairs(found) do
        any = true
        local rec = Observe("loot", guid, nil)
        if rec then
            rec.items = rec.items or {}
            for id, q in pairs(items) do rec.items[id] = (rec.items[id] or 0) + q end
        end
    end
    if not any then
        -- záloha bez zdroje kořisti: mrtvý cíl
        local r = ReadUnit("target")
        Count("loot|fallback-target|" .. GuidOutcome(r))
        if r and r.dead == true then Observe("loot", r.guid, r, { lootVia = "target" }) end
    end
    Log("LOOT_OPENED", { slots = n, sources = any or nil })
end

local function OnBossKill(encounterID, name)
    encounterID, name = Plain(encounterID), Plain(name)
    P.bosses[#P.bosses + 1] = { t = time(), id = encounterID, name = name, ctx = Context() }
    Log("BOSS_KILL", { id = encounterID, name = name })
    Observe("boss", nil, { name = name }, { encounter = encounterID }) -- BOSS_KILL GUID nenese
end

local function OnEncounterEnd(encounterID, name, difficulty, size, success, units)
    local rec = { t = time(), id = Plain(encounterID), name = Plain(name), diff = Plain(difficulty),
        size = Plain(size), success = Plain(success), units = {} }
    if IsSecret(units) then
        rec.units = SECRET
    elseif type(units) == "table" then
        for i, u in ipairs(units) do
            rec.units[i] = { id = Plain(u.creatureID), name = Plain(u.creatureName), hp = Plain(u.remainingHealthPercent) }
        end
    end
    P.encounters[#P.encounters + 1] = rec
    Log("ENCOUNTER_END", { id = rec.id, name = rec.name, success = rec.success })
end

local function OnPlayerDead()
    local d = { t = time(), ctx = Context() }
    for _, u in ipairs({ "target", "softenemy", "mouseover" }) do
        local r = ReadUnit(u)
        if r then d[u] = { guid = r.guid, npc = r.npc, name = r.name, attackable = r.attackable } end
    end
    P.deaths[#P.deaths + 1] = d
    if #P.deaths > 200 then table.remove(P.deaths, 1) end
    Log("PLAYER_DEAD", { target = d.target and d.target.name })
end

-- Hra zablokovala akci sondy (okno „addon byl zablokován“). Jen tiše zapsat, co to bylo: výpis do chatu
-- v tuhle chvíli by zašpinil chat, protože hra ještě obsluhuje původní volání.
local function OnBlocked(event, addon, fn)
    if Plain(addon) ~= ADDON then return end
    fn = tostring(Plain(fn))
    for _, b in ipairs(P.blocked) do
        if b.fn == fn and b.e == event then b.n = b.n + 1 return end
    end
    P.blocked[#P.blocked + 1] = { e = event, fn = fn, n = 1, t = time(), ctx = Context() }
end

----------------------------------------------------------------------
-- přehled a příkazy
----------------------------------------------------------------------

local API = { "UnitGUID", "UnitIsDead", "UnitIsTapDenied", "UnitCreatureType", "UnitCreatureFamily",
    "UnitClassification", "UnitTokenFromGUID", "GetLootSourceInfo", "GetNumLootItems", "GetLootSlotLink",
    "issecretvalue", "C_Secrets.ShouldUnitIdentityBeSecret", "C_RestrictedActions.IsAddOnRestrictionActive",
    "C_CombatLog.GetCurrentEventInfo", "CombatLogGetCurrentEventInfo", "C_CombatLog.IsCombatLogRestricted",
    "C_ChatInfo.SendAddonMessage", "GetItemIcon", "C_Item.GetItemIconByID", "C_EncounterJournal.GetEncounterInfo" }

local function CheckApi()
    for _, name in ipairs(API) do P.api[name] = type(Path(_G, name)) == "function" end
end

local function Report()
    local total, own, alone, seen, secret = 0, 0, {}, {}, {}
    for _, rec in ipairs(P.kills) do
        total = total + 1
        if Owned(rec) then own = own + 1 end
        local n, last = 0
        for src in pairs(rec.src) do
            n, last = n + 1, src
            seen[src] = (seen[src] or 0) + 1
        end
        if n == 1 then alone[last] = (alone[last] or 0) + 1 end
        if rec.guid == SECRET then secret[CtxTag(rec.ctx)] = (secret[CtxTag(rec.ctx)] or 0) + 1 end
    end
    Print(string.format("Zabití: %d (z toho prokazatelně tvých %d)", total, own))
    for _, s in ipairs(SOURCES) do
        if seen[s] then
            Print(string.format("  %-16s %4d× (%d%%), jen on: %d", SOURCE_LABEL[s], seen[s],
                math.floor(seen[s] * 100 / total + 0.5), alone[s] or 0))
        end
    end
    for ctx, n in pairs(secret) do Print("  bez GUID (tajné): " .. n .. "× v " .. ctx) end
    -- čitelnost identity při najetí myší / cíli
    local reads = {}
    for key, n in pairs(P.stats) do
        local token, ctx, outcome = key:match("^read|([^|]+)|([^|]+)|([^|]+)$")
        if token then
            local k = token .. " " .. ctx
            reads[k] = reads[k] or {}
            reads[k][outcome] = n
        end
    end
    for k, o in pairs(reads) do
        Print(string.format("  identita %s: čitelná %d, tajná %d", k, o.guid or 0, o.secret or 0))
    end
    for _, b in ipairs(P.blocked) do Print("  |cffff6060zablokováno|r: " .. b.fn .. " (" .. b.n .. "×)") end
    Print("  bossové: " .. #P.bosses .. ", souboje: " .. #P.encounters .. ", tvoje smrti: " .. #P.deaths
        .. ", tvorů v katalogu: " .. P.creatureCount)
end

local function DumpUnit(unit)
    local r = ReadUnit(unit)
    if not r then Print(unit .. ": nic") return end
    local ctx = Context()
    Print(string.format("%s: guid=%s npc=%s jméno=%s lvl=%s klas=%s typ=%s(%s) rodina=%s(%s)", unit,
        tostring(r.guid), tostring(r.npc), tostring(r.name), tostring(r.level), tostring(r.class),
        tostring(r.ctype), tostring(r.ctypeID), tostring(r.family), tostring(r.familyID)))
    Print(string.format("  mrtvý=%s cizí tag=%s útočitelný=%s reakce=%s tajná identita=%s · %s · omezení=%s · CL=%s",
        tostring(r.dead), tostring(r.tapDenied), tostring(r.attackable), tostring(r.reaction),
        tostring(r.idSecret), CtxTag(ctx), tostring(ctx.restr), tostring(ctx.cl)))
end

local function Slash(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    if cmd == "test" then
        opt.kills = not opt.kills
        Print("Výpis zabití do chatu: " .. (opt.kills and "zapnutý" or "vypnutý"))
    elseif cmd == "podrobne" or cmd == "podrobně" then
        opt.raw = not opt.raw
        Print("Výpis všech událostí: " .. (opt.raw and "zapnutý" or "vypnutý"))
    elseif cmd == "stav" then
        Report()
    elseif cmd == "cil" or cmd == "cíl" then
        DumpUnit("target"); DumpUnit("softenemy")
    elseif cmd == "api" then
        for _, name in ipairs(API) do Print(name .. ": " .. (P.api[name] and "ano" or "|cffff6060ne|r")) end
        for event, ok in pairs(P.events) do if ok ~= true then Print("událost " .. event .. ": " .. tostring(ok)) end end
    elseif cmd == "smazat" then
        WowfCZ_BestiarDB.probe = nil
        WowfCZ_BestiarDB.probeOn = true
        ReloadUI()
    else
        Print("Sonda detekce zabití (fáze 0). Hraj normálně, sonda zapisuje sama.")
        Print("  /bestiar test – výpis každého zabití do chatu (" .. (opt.kills and "zapnutý" or "vypnutý") .. ")")
        Print("  /bestiar podrobne – výpis všech událostí (" .. (opt.raw and "zapnutý" or "vypnutý") .. ")")
        Print("  /bestiar stav – souhrn, co funguje · /bestiar cil – co hra řekne o cíli")
        Print("  /bestiar api – dostupné funkce · /bestiar smazat – začít znovu (reload)")
    end
end

----------------------------------------------------------------------
-- start
----------------------------------------------------------------------

local function InitDB()
    WowfCZ_BestiarDB = WowfCZ_BestiarDB or {}
    local db = WowfCZ_BestiarDB
    db.probe = db.probe or {}
    P = db.probe
    P.version = 1
    for _, key in ipairs({ "stats", "log", "kills", "creatures", "bosses", "encounters", "deaths", "api",
                           "events", "sessions" }) do
        P[key] = P[key] or {}
    end
    P.samples = P.samples or { xp = {} }
    P.cleu = P.cleu or {}
    P.blocked = P.blocked or {}
    P.logPos = P.logPos or 0
    P.creatureCount = P.creatureCount or 0
end

local function OnLogin()
    local version, build, _, interface = GetBuildInfo()
    local okN, name = Call(UnitName, "player")
    local _, class = UnitClass("player")
    P.sessions[#P.sessions + 1] = { t = time(), version = version, build = build, interface = interface,
        locale = GetLocale(), char = okN and name or nil, realm = GetRealmName(), class = class,
        level = UnitLevel("player") }
    if #P.sessions > 100 then table.remove(P.sessions, 1) end
    CheckApi()
    local fmt = COMBATLOG_XPGAIN_FIRSTPERSON
    if type(fmt) == "string" and fmt:find("%%s") and fmt:find("%%d") then
        -- "%s dies, you gain %d experience." → začátek do čísla platí pro všechny varianty (odpočinek, skupina)
        local head = fmt:sub(1, fmt:find("%%d") - 1)
        head = head:gsub("%%%d?%$?s", "\1")
        head = head:gsub("([%(%)%.%+%-%*%?%[%]%^%$%%])", "%%%1")
        xpPattern = "^" .. head:gsub("\1", "(.-)", 1) .. "%d"
    else
        xpPattern = "^(.-) dies, you gain %d"
    end
    P.xpPattern = xpPattern
    local ok, restricted = Call(Path(_G, "C_CombatLog.IsCombatLogRestricted"))
    P.cleu.restrictedAtLogin = ok and restricted or nil
end

local HANDLERS = {
    PARTY_KILL = OnPartyKill,
    UNIT_DIED = OnUnitDied,
    UNIT_HEALTH = OnUnitHealth,
    UNIT_FLAGS = OnUnitHealth,
    NAME_PLATE_UNIT_ADDED = function(unit) Track(unit) end,
    NAME_PLATE_UNIT_REMOVED = function(unit)
        local ok, dead = pcall(UnitIsDead, unit)
        Count("plate_removed|" .. (not ok and "error" or IsSecret(dead) and "secret" or tostring(dead)))
        if ok and dead == true then UnitDeath(unit, "plate_removed") end
        cache[unit], deadDone[unit] = nil, nil
    end,
    PLAYER_TARGET_CHANGED = function() Track("target", "TARGET"); Engage("me", "target") end,
    UNIT_TARGET = function(unit) if unit == "pet" then Engage("pet", "pettarget") end end,
    UPDATE_MOUSEOVER_UNIT = function() Track("mouseover") end,
    PLAYER_SOFT_ENEMY_CHANGED = function() Track("softenemy") end,
    PLAYER_FOCUS_CHANGED = function() Track("focus") end,
    CHAT_MSG_COMBAT_XP_GAIN = OnXp,
    LOOT_OPENED = OnLootOpened,
    BOSS_KILL = OnBossKill,
    ENCOUNTER_END = OnEncounterEnd,
    PLAYER_DEAD = OnPlayerDead,
    ADDON_ACTION_FORBIDDEN = function(...) OnBlocked("ADDON_ACTION_FORBIDDEN", ...) end,
    ADDON_ACTION_BLOCKED = function(...) OnBlocked("ADDON_ACTION_BLOCKED", ...) end,
    ADDON_RESTRICTION_STATE_CHANGED = function(kind, state)
        Log("RESTRICTION", { kind = RESTRICTIONS[Plain(kind)] or tostring(Plain(kind)), state = Plain(state) })
    end,
    PLAYER_REGEN_DISABLED = function()
        Log("COMBAT_START")
        Engage("me", "target"); Engage("pet", "pettarget")
    end,
    PLAYER_REGEN_ENABLED = function() Log("COMBAT_END") end,
}

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        local db = WowfCZ_BestiarDB or {}
        WowfCZ_BestiarDB = db
        if db.probeOn == nil then db.probeOn = db.probe ~= nil end  -- vývojová instalace z fáze 0
        if db.probeOn then
            InitDB()
        else
            frame:UnregisterAllEvents()  -- vypnutá sonda nesmí stát nic (UNIT_HEALTH chodí stále)
        end
        return
    elseif event == "PLAYER_LOGIN" then
        if not P then return end
        OnLogin()
        -- registrace se zapisují až teď, kdy je databáze načtená
        for name, ok in pairs(frame.registered) do P.events[name] = ok end
        return
    end
    if not P then return end
    local ok, err = pcall(HANDLERS[event], ...)
    if not ok then
        Count("error|" .. event)
        Log("ERROR", { event = event, err = tostring(err):sub(1, 300) })
    end
end)

frame.registered = {}
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
for event in pairs(HANDLERS) do
    local ok, err = pcall(frame.RegisterEvent, frame, event)
    frame.registered[event] = ok or tostring(err):sub(1, 200)
end

-- Příkazy sondy volá /bestiar v Tracker.lua (jeden příkaz pro celý addon); false = sonda je vypnutá.
function ns.ProbeSlash(msg)
    if not P then return false end
    local ok, err = pcall(Slash, msg)
    if not ok then Print("Chyba: " .. tostring(err)) end
    return true
end
