----------------------------------------------------------------------
-- WoWF.cz – Kronika: svátky (záložka Svátky v deníku a ohlášení začátku svátku v Kronika.lua).
-- Data: WowfCZ_KronikaData.holidays[ID svátku] (popis v Kronika.lua), termín je jeden z tvarů:
--   { "fixed", MMDD začátku, MMDD konce } - každý rok ve stejné dny (konec dřív než začátek = přes Nový rok),
--   { "dates", { RRRRMMDD, RRRRMMDD, … } } - dvojice začátek / konec pro svátky s pohyblivým termínem,
--   { "weekly", den (1 = pondělí … 7 = neděle), minuta začátku, minuta konce } - každý týden v daný čas,
--   { "monthly", kolikátý den v týdnu v měsíci (5 = poslední), den, posun ve dnech, dnů, { místa po měsících } }.
-- Den a čas bere z kalendáře hry (čas serveru), bez něj z počítače. Termín bez dat = { } (neukáže se).
-- Přesný termín (i s hodinou začátku a konce) bere přednostně z kalendáře hry (C_Calendar: svátky tento a příští
-- měsíc, ID události = ID svátku); rozpis z dat je záloha, když kalendář svátek neukazuje (filtr, vzdálený termín).
----------------------------------------------------------------------

local K = WowfCZKronika
if not K then return end

local PARTS = { "story", "celebration", "activities", "farewell" }
local TITLES = { "Příběh svátku", "Jak se slaví", "Co tě čeká", "Slovo na závěr" }
K.HOLIDAY_PARTS, K.HOLIDAY_TITLES = PARTS, TITLES

local function Holidays()
    local data = WowfCZ_KronikaData
    return type(data) == "table" and type(data.holidays) == "table" and data.holidays or {}
end

function K.Holiday(id) return id and Holidays()[id] or nil end

-- Číslo dne od 1. 1. 1970 (kalendářní výpočet bez časových pásem a letního času)
local function DayNumber(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end

local function DateOf(day)
    local z = day + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    return yoe + era * 400 + (m <= 2 and 1 or 0), m, d
end

local function Weekday(day) return (day + 3) % 7 + 1 end -- 1 = pondělí (1. 1. 1970 byl čtvrtek)

local function DaysInMonth(y, m)
    return DayNumber(m == 12 and y + 1 or y, m == 12 and 1 or m + 1, 1) - DayNumber(y, m, 1)
end

local function Day(y, m, d) return DayNumber(y, m, math.min(d, DaysInMonth(y, m))) end

local function Ymd(v) return math.floor(v / 10000), math.floor(v / 100) % 100, v % 100 end

-- Dnešek: { day = číslo dne, year, month, monthDay, minute = minuta dne }; nil = čas nejde zjistit
function K.HolidayNow()
    local c = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
    if type(c) == "table" and c.year and c.month and c.monthDay then
        return { day = DayNumber(c.year, c.month, c.monthDay), year = c.year, month = c.month, monthDay = c.monthDay,
                 minute = (c.hour or 0) * 60 + (c.minute or 0) }
    end
    local t = date and date("*t")
    if type(t) == "table" and t.year and t.month and t.day then
        return { day = DayNumber(t.year, t.month, t.day), year = t.year, month = t.month, monthDay = t.day,
                 minute = (t.hour or 0) * 60 + (t.min or 0) }
    end
    return nil
end

-- Termíny z kalendáře hry: [ID svátku] = { { start, finish (minuty od 1. 1. 1970, čas serveru), place } } podle začátku
local calendar = {}
-- Darkmoon Faire má v kalendáři dvě ID (263 Elwynn Forest, 264 Mulgore), v kronice jednu stránku pod 263
local SAME = { [264] = 263 }
local PLACES = { [263] = "Elwynn Forest", [264] = "Mulgore" }

-- Klient WoW: Forever vrací z kalendáře v omezeném stavu (boj, instance) skryté hodnoty ("secret values"): porovnání
-- nebo výpočet s nimi hodí chybu. Takové čtení se přeskočí a zůstanou termíny z minula.
local function Readable(v) return not (issecretvalue and issecretvalue(v)) end

local function Minute(t)
    if type(t) ~= "table" then return nil end
    local y, m, d, h, mi = t.year, t.month, t.monthDay, t.hour, t.minute
    if not (Readable(y) and Readable(m) and Readable(d) and Readable(h) and Readable(mi)) then return nil end
    if not (y and m and d) then return nil end
    return DayNumber(y, m, d) * 1440 + (h or 0) * 60 + (mi or 0)
end

-- Přečte svátky z kalendáře hry od dneška do konce příštího měsíce; true = kalendář nějaký svátek ukázal.
-- Když neukáže nic (data ze serveru ještě nepřišla), zůstanou termíny z minulého čtení.
function K.HolidayCalendarScan()
    local C = C_Calendar
    if not (C and C.GetMonthInfo and C.GetNumDayEvents and C.GetDayEvent) then return false end
    local now, base = K.HolidayNow(), C.GetMonthInfo(0)
    if not (now and now.monthDay and type(base) == "table" and Readable(base.year) and Readable(base.month)
            and base.year and base.month) then return false end
    local found, any = {}, false
    for ahead = 0, 1 do
        local y, m = now.year, now.month + ahead
        if m > 12 then y, m = y + 1, m - 12 end
        local offset = (y * 12 + m) - (base.year * 12 + base.month) -- měsíc v kalendáři může být jiný než dnešní
        local info = offset >= -1 and offset <= 1 and C.GetMonthInfo(offset)
        local days = type(info) == "table" and info.numDays
        if not Readable(days) then return false end
        for day = ahead == 0 and now.monthDay or 1, days or 0 do
            local count = C.GetNumDayEvents(offset, day)
            if not Readable(count) then return false end
            for i = 1, count or 0 do
                local e = C.GetDayEvent(offset, day, i)
                if type(e) == "table" and not (Readable(e.calendarType) and Readable(e.eventID)) then return false end
                if type(e) == "table" and e.calendarType == "HOLIDAY" and e.eventID then
                    local detail = C.GetHolidayInfo and C.GetHolidayInfo(offset, day, i)
                    local s = Minute(type(detail) == "table" and detail.startTime or e.startTime)
                    local f = Minute(type(detail) == "table" and detail.endTime or e.endTime)
                    if s and f and f > s then
                        local id = SAME[e.eventID] or e.eventID
                        local list = found[id] or {}
                        found[id] = list
                        local known = false
                        for _, o in ipairs(list) do known = known or o.start == s end
                        if not known then list[#list + 1] = { start = s, finish = f, place = PLACES[e.eventID] } end
                        any = true
                    end
                end
            end
        end
    end
    if any then
        for _, list in pairs(found) do table.sort(list, function(a, b) return a.start < b.start end) end
        calendar = found
    end
    return any
end

-- Termín, který právě probíhá, jinak nejbližší další: { start, finish (čísla dnů), place, from, to (minuty) }
local function Occurrence(schedule, now)
    local kind, today = type(schedule) == "table" and schedule[1], now.day
    if kind == "fixed" and schedule[2] and schedule[3] then
        local sm, sd = math.floor(schedule[2] / 100), schedule[2] % 100
        local em, ed = math.floor(schedule[3] / 100), schedule[3] % 100
        local wraps = schedule[3] < schedule[2]
        for year = now.year - 1, now.year + 1 do
            local finish = Day(wraps and year + 1 or year, em, ed)
            if finish >= today then return { start = Day(year, sm, sd), finish = finish } end
        end
    elseif kind == "dates" then
        local list = schedule[2] or {}
        for i = 1, #list - 1, 2 do
            local finish = DayNumber(Ymd(list[i + 1]))
            if finish >= today then return { start = DayNumber(Ymd(list[i])), finish = finish } end
        end
    elseif kind == "weekly" then
        local from, to = schedule[3] or 0, schedule[4] or 1440
        local ahead = ((schedule[2] or 7) - Weekday(today)) % 7
        if ahead == 0 and now.minute >= to then ahead = 7 end
        return { start = today + ahead, finish = today + ahead, from = from, to = to }
    elseif kind == "monthly" then
        local nth, wd, offset, days = schedule[2] or 1, schedule[3] or 7, schedule[4] or 0, schedule[5] or 1
        local places = schedule[6] or {}
        local y, m = now.year, now.month - 1
        if m < 1 then y, m = y - 1, 12 end
        for _ = 1, 4 do
            local first
            if nth >= 5 then
                local last = DayNumber(y, m, DaysInMonth(y, m))
                first = last - (Weekday(last) - wd) % 7
            else
                local one = DayNumber(y, m, 1)
                first = one + (wd - Weekday(one)) % 7 + (nth - 1) * 7
            end
            local start = first + offset
            if start + days - 1 >= today then
                return { start = start, finish = start + days - 1, place = places[1] and places[(m - 1) % #places + 1] or nil }
            end
            m = m + 1
            if m > 12 then y, m = y + 1, 1 end
        end
    end
    return nil
end

-- Termín z kalendáře hry jako stav svátku: u svátku na část dne (rybářská soutěž) from/to jako u týdenních událostí,
-- u vícedenního at = minuta začátku a ends = minuta konce v poslední den (konec o půlnoci = předchozí den celý)
local function CalendarStatus(o, now)
    local nowAt = now.day * 1440 + now.minute
    local startDay, at = math.floor(o.start / 1440), o.start % 1440
    local endDay, ends = math.floor(o.finish / 1440), o.finish % 1440
    local status = { active = o.start <= nowAt and nowAt < o.finish, start = startDay, days = startDay - now.day,
                     place = o.place, key = startDay, calendar = true }
    if endDay == startDay or (endDay == startDay + 1 and ends == 0) then
        status.finish, status.from, status.to = startDay, at, ends == 0 and 1440 or ends
    else
        status.finish = ends == 0 and endDay - 1 or endDay
        status.at, status.ends = at, ends > 0 and ends or nil
    end
    status.left = status.finish - now.day
    return status
end

-- Termín z kalendáře, který ještě neskončil; ended = začátky termínů, které podle kalendáře už skončily
local function FromCalendar(id, now)
    local nowAt, ended = now.day * 1440 + now.minute, {}
    for _, o in ipairs(calendar[id] or {}) do
        if o.finish > nowAt then return o, ended end
        ended[math.floor(o.start / 1440)] = true
    end
    return nil, ended
end

-- Stav svátku dnes: { active, start, finish, days (do začátku), left (dnů do konce), place, from, to, at, ends,
-- key = den začátku termínu (podle něj se ohlásí jednou za termín) }; nil = termín není známý
function K.HolidayStatus(id)
    local holiday, now = K.Holiday(id), K.HolidayNow()
    if not (holiday and now) then return nil end
    local fromCalendar, ended = FromCalendar(id, now)
    if fromCalendar then return CalendarStatus(fromCalendar, now) end
    local o = Occurrence(holiday[5], now)
    if o and ended[o.start] then -- podle kalendáře hry tenhle termín už skončil (dnes ráno), rozpis ukáže další
        local y, m = DateOf(o.finish + 1)
        o = Occurrence(holiday[5], { day = o.finish + 1, year = y, month = m, minute = 0 })
    end
    if not o then return nil end
    local active = o.start <= now.day and now.day <= o.finish
    if active and o.from and now.minute < o.from then active = false end -- týdenní událost ještě nezačala
    return { active = active, start = o.start, finish = o.finish, days = o.start - now.day, left = o.finish - now.day,
             place = o.place, from = o.from, to = o.to, key = o.start }
end

local function DateText(day)
    local _, m, d = DateOf(day)
    return d .. ". " .. m .. "."
end

local function Clock(minute) return ("%d:%02d"):format(math.floor(minute / 60), minute % 60) end

local function Days(n) return n .. (n == 1 and " den" or n >= 2 and n <= 4 and " dny" or " dní") end

local WEEKDAY_ON = { "V pondělí", "V úterý", "Ve středu", "Ve čtvrtek", "V pátek", "V sobotu", "V neděli" }

-- Termín česky: „Probíhá do 2. 1. – zítra končí“, „Začíná 15. 12. (za 9 dní), potrvá do 2. 1.“…
function K.HolidayWhen(status)
    if not status then return nil end
    local place = status.place and (" · " .. status.place) or ""
    if status.from then -- týdenní událost: jen ten den, v daný čas
        local hours = Clock(status.from) .. "–" .. Clock(status.to)
        if status.active then return "Právě probíhá, do " .. Clock(status.to) .. place end
        if status.days == 0 then return "Dnes " .. hours .. place end
        if status.days == 1 then return "Zítra " .. hours .. place end
        return WEEKDAY_ON[Weekday(status.start)] .. " " .. DateText(status.start) .. " " .. hours .. place
    end
    local single = status.start == status.finish
    local at = status.at and status.at > 0 and (" v " .. Clock(status.at)) or "" -- hodina začátku z kalendáře hry
    if status.active then
        if status.left == 0 then
            return (status.ends and ("Probíhá – končí dnes v " .. Clock(status.ends)) or "Probíhá – dnes je poslední den") .. place
        end
        return "Probíhá do " .. DateText(status.finish) .. (status.ends and (" " .. Clock(status.ends)) or "")
            .. (status.left == 1 and " – zítra končí" or "") .. place
    end
    local ending = single and "" or (", potrvá do " .. DateText(status.finish))
    if status.days == 0 then return "Začíná dnes" .. at .. ending .. place end
    if status.days == 1 then return "Začíná zítra" .. at .. " (" .. DateText(status.start) .. ")" .. ending .. place end
    return "Začíná " .. DateText(status.start) .. at .. " (za " .. Days(status.days) .. ")" .. ending .. place
end

-- Krátký stav pro obsah deníku: „probíhá“, „za 9 dní“, „15. 12.“
function K.HolidayShort(status)
    if not status then return "termín neznámý" end
    if status.active then return status.from and ("probíhá do " .. Clock(status.to)) or ("probíhá do " .. DateText(status.finish)) end
    if status.days == 0 then return "dnes od " .. Clock(status.from or status.at or 0) end
    if status.days == 1 then return "zítra" end
    if status.days <= 30 then return "za " .. Days(status.days) end
    return "od " .. DateText(status.start)
end

-- Svátky pro frakci postavy: probíhající nahoře, pak podle data začátku. { id, title, status, active }
function K.HolidayEntries(query)
    local out = {}
    query = (query or ""):lower()
    for id, holiday in pairs(Holidays()) do
        local title = holiday[1] or ""
        local mine = not K.ForMe or K.ForMe(holiday[6])
        if mine and (query == "" or title:lower():find(query, 1, true) or (holiday[2] or ""):lower():find(query, 1, true)) then
            local status = K.HolidayStatus(id)
            out[#out + 1] = { id = id, title = title, status = status, active = status and status.active or false }
        end
    end
    table.sort(out, function(a, b)
        if a.active ~= b.active then return a.active end
        local sa, sb = a.status and a.status.start or math.huge, b.status and b.status.start or math.huge
        if sa ~= sb then return sa < sb end
        return a.title < b.title
    end)
    return out
end

-- Text části svátku ("story", "celebration", "activities", "farewell", "announce")
function K.HolidayText(id, part)
    local holiday = K.Holiday(id)
    if not holiday then return nil end
    if part == "announce" then return holiday[4] end
    for i, name in ipairs(PARTS) do
        if name == part then return holiday[3] and holiday[3][i] or nil end
    end
    return nil
end

function K.HolidayClip(id, part)
    local voice = WowfCZVoice
    return voice and voice.ClipForPart and voice.ClipForPart("e" .. id, part) or nil
end

-- Nahrávky vyprávění o svátku v pořadí knihy (ohlášení ne); chybějící část se přeskočí
function K.HolidayClips(id)
    local clips = {}
    for i, part in ipairs(PARTS) do
        local text = (K.Holiday(id) or {})[3]
        local clip = text and text[i] and text[i] ~= "" and K.HolidayClip(id, part)
        if clip then clips[#clips + 1] = clip end
    end
    return clips
end

local function QuestDone(questID)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(questID) and true or false end
    if IsQuestFlaggedCompleted then return IsQuestFlaggedCompleted(questID) and true or false end
    return false
end

-- Úkoly svátku pro frakci postavy: { { id, title, done } }
function K.HolidayQuests(id)
    local out = {}
    for _, q in ipairs((K.Holiday(id) or {})[7] or {}) do
        if not K.ForMe or K.ForMe(q[3]) then out[#out + 1] = { id = q[1], title = q[2], done = QuestDone(q[1]) } end
    end
    return out
end

-- Kalendář hry: po přihlášení si vyžádá data ze serveru (jako otevření kalendáře, okno se neukáže); když přijdou
-- nebo se změní, přečte termíny svátků. Ohlášení dál řeší K.CheckHolidays (po přihlášení a každých 5 minut).
if CreateFrame then
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_LOGIN")
    events:RegisterEvent("CALENDAR_UPDATE_EVENT_LIST")
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGIN" then
            -- callback musí být funkce addonu: funkci hry (C_Calendar.OpenCalendar) C_Timer.After odmítne
            if C_Calendar and C_Calendar.OpenCalendar and C_Timer then
                C_Timer.After(3, function() C_Calendar.OpenCalendar() end)
            end
        else
            K.HolidayCalendarScan()
        end
    end)
end
