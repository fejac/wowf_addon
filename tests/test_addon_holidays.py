"""Svátky v kronice (Lua 5.1): termíny podle kalendáře hry, ohlášení jednou za termín na účet a záložka Svátky v knize."""
import unittest
from pathlib import Path

import test_addon_book as book
LuaRuntime = book.LuaRuntime


@unittest.skipIf(LuaRuntime is None, 'requires lupa.lua51')
class AddonHolidayTests(unittest.TestCase):
    def setUp(self):
        book.AddonBookTests.setUp(self)
        source = Path(__file__).resolve().parents[1] / 'WowfCZ_Kronika/Holidays.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('''
            WowfCZ_KronikaData.holidays = {
                [141] = { 'Feast of Winter Veil', 'Svátek dárků a sněhu',
                          { 'Příběh pro tebe, $Gmilý:milá; hrdino', 'Jak se slaví', 'Co tě čeká', 'Závěr' }, 'Ohlášení',
                          { 'fixed', 1215, 102 }, 0, { { 7022, 'Vánoční stromek', 0 }, { 7023, 'Jen pro Alianci', 1 } },
                          'Interface\\\\AddOns\\\\WowfCZ_Kronika\\\\Art\\\\holiday-141', 0 },
                [374] = { 'Darkmoon Faire', '', { 'Pouť', '', '', '' }, '',
                          { 'monthly', 1, 7, 0, 7, { 'Elwynn Forest', 'Mulgore' } }, 0, {}, '', 1 },
                [301] = { 'Stranglethorn Fishing Extravaganza', '', { 'Rybaření', '', '', '' }, 'Ryby!',
                          { 'weekly', 7, 840, 960 }, 0, {}, '', 1 },
                [327] = { 'Lunar Festival', '', { 'Lunar', '', '', '' }, '', { 'dates', { 20270201, 20270215 } }, 0, {}, '', 0 },
                [9] = { 'Jen pro Alianci', '', { 'x', '', '', '' }, '', { 'fixed', 101, 1231 }, 1, {}, '', 0 },
                [10] = { 'Bez termínu', '', { 'x', '', '', '' }, '', {}, 0, {}, '', 0 },
            }
            now = { year = 2026, month = 12, monthDay = 6, hour = 13, minute = 0 } -- neděle
            C_DateAndTime = { GetCurrentCalendarTime = function() return now end }
            done = { [7022] = true }
            C_QuestLog = { IsQuestFlaggedCompleted = function(q) return done[q] or false end }
            function at(y, m, d, h, mi) now = { year = y, month = m, monthDay = d, hour = h or 12, minute = mi or 0 } end
            K = WowfCZKronika
            K.UpdateMinimap = function() end -- tlačítko u minimapy tu není
        ''')

    def test_schedules_follow_the_game_calendar(self):
        self.lua.execute('''
            local wv = K.HolidayStatus(141)
            assert(not wv.active and wv.days == 9)
            assert(K.HolidayWhen(wv) == 'Začíná 15. 12. (za 9 dní), potrvá do 2. 1.')
            local faire = K.HolidayStatus(374)
            assert(faire.active and faire.place == 'Mulgore' and K.HolidayWhen(faire) == 'Probíhá do 12. 12. · Mulgore')
            local fishing = K.HolidayStatus(301)
            assert(not fishing.active and fishing.days == 0 and K.HolidayWhen(fishing) == 'Dnes 14:00–16:00')
            local lunar = K.HolidayStatus(327)
            assert(lunar.days == 57 and K.HolidayShort(lunar) == 'od 1. 2.')
            assert(K.HolidayStatus(10) == nil and K.HolidayShort(nil) == 'termín neznámý')
            at(2026, 12, 6, 15, 0)
            assert(K.HolidayStatus(301).active and K.HolidayWhen(K.HolidayStatus(301)) == 'Právě probíhá, do 16:00')
            at(2026, 12, 6, 17, 0)
            assert(K.HolidayWhen(K.HolidayStatus(301)) == 'V neděli 13. 12. 14:00–16:00')
            -- přes Nový rok
            at(2026, 12, 31)
            assert(K.HolidayStatus(141).active and K.HolidayWhen(K.HolidayStatus(141)) == 'Probíhá do 2. 1.')
            at(2027, 1, 1)
            assert(K.HolidayWhen(K.HolidayStatus(141)) == 'Probíhá do 2. 1. – zítra končí')
            at(2027, 1, 2)
            assert(K.HolidayWhen(K.HolidayStatus(141)) == 'Probíhá – dnes je poslední den')
            at(2027, 1, 3)
            local next = K.HolidayStatus(141)
            assert(not next.active and next.days == 346)
            -- Darkmoon Faire se v lednu stěhuje
            assert(K.HolidayStatus(374).active and K.HolidayStatus(374).place == 'Elwynn Forest')
            at(2027, 1, 14)
            assert(K.HolidayShort(K.HolidayStatus(374)) == 'za 24 dní')
        ''')

    def test_entries_are_for_my_faction_and_active_first(self):
        self.lua.execute('''
            local list = K.HolidayEntries()
            local ids = {}
            for i, e in ipairs(list) do ids[i] = e.id end
            assert(table.concat(ids, ',') == '374,301,141,327,10', table.concat(ids, ','))
            assert(#K.HolidayEntries('fishing') == 1)
            faction = 'Alliance'
            assert(#K.HolidayEntries() == 6)
        ''')

    def test_announcement_once_per_occurrence_and_reading_rules(self):
        self.lua.execute('''
            K.CheckHolidays()
            assert(#played == 1 and played[1] == 'e374-announce')
            K.CheckHolidays()
            assert(#played == 1)
            -- jiná postava na účtu (prázdný deník) ten termín znovu neslyší
            WowfCZ_KronikaDB.chars = {}
            K.CheckHolidays()
            assert(#played == 1 and WowfCZ_KronikaDB.holidaysHeard[374])
            -- nedělní rybářská soutěž se sama neohlašuje (ručně příkazem ano)
            at(2026, 12, 6, 15, 0)
            assert(K.HolidayStatus(301).active)
            K.CheckHolidays()
            assert(#played == 1 and not WowfCZ_KronikaDB.holidaysHeard[301])
            at(2026, 12, 20)
            K.CheckHolidays()
            assert(#played == 2 and played[2] == 'e141-announce')
            -- příští rok je to nový termín
            at(2027, 12, 16)
            K.CheckHolidays()
            local again = 0
            for _, clip in ipairs(played) do if clip == 'e141-announce' then again = again + 1 end end
            assert(again == 2)
            assert(K.CanRead('e141-announce') and not K.CanRead('e141-story') and K.CanRead('e141-story', true))
            K.SetOpt('readHolidays', false)
            assert(not K.CanRead('e141-announce'))
            K.SetOpt('holidays', false)
            at(2028, 12, 16)
            local before = #played
            K.CheckHolidays()
            assert(#played == before)
            assert(K.HolidayText(141, 'announce') == 'Ohlášení' and K.HolidayText(141, 'activities') == 'Co tě čeká')
        ''')

    def test_announcement_waits_for_guide_and_news_of_wowfcz(self):
        self.lua.execute('''
            busy = true
            WowfCZ = { StartupBusy = function() return busy end }
            K.CheckHolidays()
            assert(#played == 0 and WowfCZ_KronikaDB.holidaysHeard[374]) -- zapsáno, ohlášení počká
            runTimers(); runTimers()
            assert(#played == 0)
            busy = false
            runTimers()
            assert(#played == 0) -- po zavření oken ještě chvíli klid
            runTimers()
            assert(#played == 1 and played[1] == 'e374-announce' and #timers == 0)
            -- bez oken WowfCZ jde ohlášení hned
            at(2026, 12, 20)
            K.CheckHolidays()
            assert(#played == 2 and played[2] == 'e141-announce')
        ''')

    def test_book_tab_lists_holidays_and_shows_their_page(self):
        self.lua.execute('''
            assert(K.HolidayUnread(374) and not K.HolidayUnread(141))
            K.Open({holidays=true})
            local B = K.Book
            local f = B.frame
            assert(B.svatky and f.libraryTabs[5].height == 82 and f.libraryTabs[5].label.text == 'Svátky')
            assert(not f.filters[1].shown and not f.markAllRead.shown)
            assert(B.rows[1].record.holiday == 374 and B.rows[1].record.active)
            assert(B.rows[1].zoneMeta.text == 'probíhá do 12. 12.')
            assert(f.stats.text == 'Svátky a události: 5 · právě probíhá: 1')
            -- vybraný je první (probíhající) svátek a otevřením se přečte
            assert(f.heading.text == 'Darkmoon Faire' and f.kicker.text == 'Pravidelné události')
            assert(not K.HolidayUnread(374) and not B.rows[1].unread.shown)
            for _, row in ipairs(B.rows) do
                if row.shown and row.record.holiday == 141 then row.scripts.OnClick() end
            end
            assert(f.heading.text == 'Feast of Winter Veil' and f.kicker.text == 'Svátky Azerothu')
            assert(f.meta.text == 'Svátek dárků a sněhu')
            assert(f.foot.text == 'Začíná 15. 12. (za 9 dní), potrvá do 2. 1.')
            assert(f.illustration.shown and f.illustration.texture:find('holiday-141', 1, true))
            local s = B.sections
            assert(s[1].title.text == 'Příběh svátku' and s[1].body.text == 'Příběh pro tebe, milý hrdino')
            assert(s[1].replay.shown and s[1].replay.clips[1] == 'e141-story')
            assert(s[3].title.text == 'Co tě čeká')
            assert(s[4].title.text == 'Úkoly svátku' and s[4].body.text == '• Vánoční stromek (splněno)')
            assert(not s[4].replay.shown)
            assert(s[5].title.text == 'Slovo na závěr' and s[5].body.text == 'Závěr')
            assert(f.play.shown and #f.play.clips == 4 and f.play.clips[4] == 'e141-farewell')
            f.search:SetText('lunar')
            assert(B.rows[1].record.holiday == 327 and not B.rows[2].shown)
            f.search:SetText('')
            f.libraryTabs[1].scripts.OnClick()
            assert(not B.svatky and f.filters[1].shown)
            K.Open({holiday=301})
            assert(B.svatky and f.heading.text == 'Stranglethorn Fishing Extravaganza' and f.foot.text == 'Dnes 14:00–16:00')
        ''')

    def test_login_opens_unread_running_holiday_once(self):
        self.lua.execute('''
            local B = K.Book
            timers = {}
            local function Shown() return B.frame ~= nil and B.frame.shown end
            -- volba vypnutá: kronika se sama neotevře
            K.SetOpt('openHolidays', false)
            K.OpenHolidayToRead()
            assert(not Shown())
            K.SetOpt('openHolidays', true)
            -- „Každý příběh jen jednou na účtu“: svátek už v tomhle termínu otevřela jiná postava
            WowfCZ_KronikaDB.chars['Forever-Jaina'] = { holidayRead = { [374] = K.HolidayStatus(374).key } }
            K.SetOpt('accountOnce', true)
            K.OpenHolidayToRead()
            assert(not Shown())
            K.SetOpt('accountOnce', false)
            timers = {} -- přepnutí volby si plánuje vlastní kontrolu
            -- průvodce prvním spuštěním má přednost: kronika počká, až skončí
            WowfCZOnboarding = { Active = function() return onboarding end }
            onboarding = true
            K.OpenHolidayToRead()
            assert(not Shown() and #timers == 1)
            onboarding = false
            runTimers()
            -- probíhající nepřečtená Darkmoon Faire: kronika se otevře na její stránce a tím se přečte
            assert(Shown() and B.svatky and B.holiday == 374 and B.frame.heading.text == 'Darkmoon Faire')
            assert(not K.HolidayUnread(374))
            B.frame:Hide()
            K.OpenHolidayToRead()
            assert(not Shown(), 'přečtený svátek se v tomhle termínu znovu neotevře')
            -- nedělní rybářská soutěž kroniku sama neotevře
            at(2026, 12, 6, 15, 0)
            assert(K.HolidayStatus(301).active and K.HolidayUnread(301))
            K.OpenHolidayToRead()
            assert(not Shown())
            -- v boji počká na jeho konec
            at(2026, 12, 20)
            combat = true
            K.OpenHolidayToRead()
            assert(not Shown() and #timers == 1)
            runTimers()
            assert(not Shown() and #timers == 1)
            combat = false
            runTimers()
            assert(Shown() and B.holiday == 141 and B.frame.heading.text == 'Feast of Winter Veil')
            assert(#timers == 0)
        ''')

    def test_login_asks_the_calendar_through_own_callback(self):
        # C_Timer.After ve hře odmítne funkci hry jako callback („Usage: C_Timer.After(seconds, callback)“)
        source = Path(__file__).resolve().parents[1] / 'WowfCZ_Kronika/Holidays.lua'
        self.lua.execute('''
            opened = 0
            C_Calendar = { OpenCalendar = function() opened = opened + 1 end }
            local create = CreateFrame
            CreateFrame = function(...) holidayEvents = create(...); return holidayEvents end
        ''')
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('''
            timers = {}
            holidayEvents.scripts.OnEvent(holidayEvents, 'PLAYER_LOGIN')
            assert(#timers == 1 and timers[1] ~= C_Calendar.OpenCalendar)
            runTimers()
            assert(opened == 1)
        ''')

    def test_game_calendar_gives_exact_times(self):
        self.lua.execute('''
            WowfCZ_KronikaData.holidays[263] = { 'Darkmoon Faire', '', { 'Pouť', '', '', '' }, 'Pouť začíná',
                { 'monthly', 1, 6, 2, 7, { 'Elwynn Forest', 'Mulgore' } }, 0, {}, '', 1 }
            -- kalendář hry: měsíc 0 = prosinec 2026, svátky jako v klientu WoW: Forever (čas serveru)
            local spans = {
                { 141, { 2026, 12, 15, 6, 0 }, { 2027, 1, 2, 6, 0 } },
                { 264, { 2026, 12, 7, 4, 0 }, { 2026, 12, 14, 4, 0 } },
                { 263, { 2027, 1, 4, 4, 0 }, { 2027, 1, 11, 4, 0 } },
                { 301, { 2026, 12, 6, 14, 0 }, { 2026, 12, 6, 16, 0 } },
                { 301, { 2026, 12, 13, 14, 0 }, { 2026, 12, 13, 16, 0 } },
                { 9999, { 2026, 12, 1, 0, 0 }, { 2026, 12, 31, 0, 0 } }, -- svátek, který kronika nezná
            }
            local DAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
            local function MonthOf(offset)
                local y, m = 2026, 12 + (offset or 0)
                if m > 12 then y, m = y + 1, m - 12 elseif m < 1 then y, m = y - 1, m + 12 end
                return y, m
            end
            local function Ord(t) return t[1] * 10000 + t[2] * 100 + t[3] end
            local function T(t) return { year = t[1], month = t[2], monthDay = t[3], hour = t[4], minute = t[5] } end
            local function Events(offset, day)
                local y, m = MonthOf(offset)
                local d, out = Ord({ y, m, day }), {}
                for _, s in ipairs(spans) do
                    if Ord(s[2]) <= d and d <= Ord(s[3]) then out[#out + 1] = s end
                end
                return out
            end
            C_Calendar = {
                GetMonthInfo = function(offset) local y, m = MonthOf(offset); return { year = y, month = m, numDays = DAYS[m] } end,
                GetNumDayEvents = function(offset, day) return #Events(offset, day) end,
                GetDayEvent = function(offset, day, i)
                    local s = Events(offset, day)[i]
                    return { eventID = s[1], title = 'svátek', calendarType = 'HOLIDAY', startTime = T(s[2]), endTime = T(s[3]) }
                end,
            }
            assert(K.HolidayCalendarScan())
            local wv = K.HolidayStatus(141)
            assert(wv.calendar and not wv.active and wv.days == 9)
            assert(K.HolidayWhen(wv) == 'Začíná 15. 12. v 6:00 (za 9 dní), potrvá do 2. 1.', K.HolidayWhen(wv))
            -- Darkmoon Faire: 264 (Mulgore) i 263 (Elwynn Forest) jsou v kronice jeden svátek
            local faire = K.HolidayStatus(263)
            assert(faire.place == 'Mulgore' and not faire.active)
            assert(K.HolidayWhen(faire) == 'Začíná zítra v 4:00 (7. 12.), potrvá do 14. 12. · Mulgore', K.HolidayWhen(faire))
            assert(K.HolidayWhen(K.HolidayStatus(301)) == 'Dnes 14:00–16:00')
            at(2026, 12, 15, 5, 0)
            assert(K.HolidayWhen(K.HolidayStatus(141)) == 'Začíná dnes v 6:00, potrvá do 2. 1.')
            assert(K.HolidayShort(K.HolidayStatus(141)) == 'dnes od 6:00')
            local before = #played
            K.CheckHolidays()
            assert(#played == before, 'svátek se ohlásí až ve chvíli, kdy začne')
            at(2026, 12, 15, 6, 30)
            K.CheckHolidays()
            assert(played[#played] == 'e141-announce')
            assert(K.HolidayWhen(K.HolidayStatus(141)) == 'Probíhá do 2. 1. 6:00')
            at(2027, 1, 1, 12, 0)
            assert(K.HolidayWhen(K.HolidayStatus(141)) == 'Probíhá do 2. 1. 6:00 – zítra končí')
            at(2027, 1, 2, 5, 0)
            assert(K.HolidayWhen(K.HolidayStatus(141)) == 'Probíhá – končí dnes v 6:00')
            -- po konci podle kalendáře rozpis z dat ukáže až příští rok (ne zbytek dnešního dne)
            at(2027, 1, 2, 7, 0)
            local after = K.HolidayStatus(141)
            assert(not after.active and after.days == 347, tostring(after.days))
            at(2027, 1, 5, 12, 0)
            assert(K.HolidayCalendarScan())
            assert(K.HolidayWhen(K.HolidayStatus(263)) == 'Probíhá do 11. 1. 4:00 · Elwynn Forest')
        ''')

    def test_secret_calendar_values_keep_previous_times(self):
        # WoW: Forever v boji / instanci vrací z kalendáře skryté hodnoty; porovnání s nimi hodí chybu (Discord 9. 12.)
        self.lua.execute('''
            local function T(y, m, d, h) return { year = y, month = m, monthDay = d, hour = h, minute = 0 } end
            local events = { { eventID = 141, calendarType = 'HOLIDAY', startTime = T(2026, 12, 15, 6), endTime = T(2027, 1, 2, 6) } }
            C_Calendar = {
                GetMonthInfo = function(offset) return { year = 2026 + (offset > 0 and 1 or 0), month = offset > 0 and 1 or 12, numDays = 31 } end,
                GetNumDayEvents = function(offset, day) return (offset == 0 and day == 15) and #events or 0 end,
                GetDayEvent = function(offset, day, i) return events[i] end,
            }
            assert(K.HolidayCalendarScan())
            assert(K.HolidayWhen(K.HolidayStatus(141)) == 'Začíná 15. 12. v 6:00 (za 9 dní), potrvá do 2. 1.')
            -- skrytá hodnota: tabulka, se kterou nejde porovnávat ani počítat
            local SECRET = setmetatable({}, { __add = function() error('secret') end, __mul = function() error('secret') end })
            issecretvalue = function(v) return v == SECRET end
            events = { { eventID = SECRET, calendarType = SECRET, startTime = SECRET, endTime = SECRET } }
            assert(K.HolidayCalendarScan() == false)
            -- čitelný druh, ale skryté časy
            events = { { eventID = 141, calendarType = 'HOLIDAY',
                         startTime = { year = SECRET, month = SECRET, monthDay = SECRET, hour = SECRET, minute = SECRET },
                         endTime = { year = SECRET, month = SECRET, monthDay = SECRET, hour = SECRET, minute = SECRET } } }
            assert(K.HolidayCalendarScan() == false)
            local count = C_Calendar.GetNumDayEvents
            C_Calendar.GetNumDayEvents = function() return SECRET end
            assert(K.HolidayCalendarScan() == false)
            C_Calendar.GetNumDayEvents = count
            -- termíny z posledního čitelného kalendáře zůstaly
            assert(K.HolidayWhen(K.HolidayStatus(141)) == 'Začíná 15. 12. v 6:00 (za 9 dní), potrvá do 2. 1.')
            K.CheckHolidays()
            issecretvalue = nil
        ''')

    def test_empty_holidays_tab(self):
        self.lua.execute('''
            WowfCZ_KronikaData.holidays = nil
            K.Open({holidays=true})
            local f = K.Book.frame
            assert(f.heading.text == 'Svátky' and f.meta.text == 'Kronika zatím nemá žádné svátky.')
            assert(f.empty.shown and f.empty.text == 'Kronika zatím nemá žádné svátky.')
        ''')


if __name__ == '__main__':
    unittest.main()
