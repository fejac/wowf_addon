"""Regrese automatického čtení podoblastí v Lua 5.1."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipIf(LuaRuntime is None, "Lua regresní testy vyžadují volitelný balíček lupa")
class AddonChronicleTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('''
            SlashCmdList = {}; played = {}; subzone = ""; combat = false
            WowfCZ_KronikaDB = { opts = { popup = false } }
            WowfCZ_KronikaData = {
                zoneIntros = { [1411] = { "Durotar", "Úvod celé lokace" } },
                subzoneIntros = { [363] = { 1411, "Valley of Trials", "Údolí zkoušek", "Úvod podoblasti" } }
            }
            frames = {}
            -- okno: události a skripty skutečně, ostatní metody (velikost, text, kotvy…) jako tiché atrapy;
            -- rozměry vrací číslo, kartička s oznámením (Narrate) se s nimi počítá
            local NUMBERS = { GetWidth = 1, GetHeight = 1, GetStringHeight = 1, GetStringWidth = 1,
                              GetNumLines = 1, GetTop = 1, GetBottom = 1, GetLeft = 1, GetRight = 1,
                              GetFrameLevel = 1, GetScale = 1, GetEffectiveScale = 1 }
            function CreateFrame()
                local f = setmetatable({ events = {} }, { __index = function(_, k)
                    if k == "CreateFontString" or k == "CreateTexture" or k == "CreateAnimationGroup"
                        or k == "CreateAnimation" then
                        return function() return CreateFrame() end
                    end
                    if NUMBERS[k] then return function() return 10 end end
                    return function() end
                end })
                f.RegisterEvent = function(self, event) self.events[event] = true end
                f.SetScript = function(self, name, fn) self[name] = fn end
                frames[#frames + 1] = f
                return f
            end
            function fire(event, ...)
                for _, f in ipairs(frames) do
                    if f.events[event] and f.OnEvent then f.OnEvent(f, event, ...) end
                end
            end
            timers = {}
            C_Timer = { After = function(delay, fn) timers[#timers + 1] = fn end }
            function runTimers()
                local due = timers; timers = {}
                for _, fn in ipairs(due) do fn() end
            end
            onTaxi = false
            function UnitOnTaxi() return onTaxi end
            function GetRealmName() return "Forever" end
            function UnitName() return "Thrall" end
            function UnitSex() return 2 end
            function GetSubZoneText() return subzone end
            function InCombatLockdown() return combat end
            function time() return 123 end
            function GetTime() return 123 end
            C_Map = { GetBestMapForUnit = function() return 1411 end,
                      GetMapInfo = function() return { mapType = 3 } end }
            WowfCZVoice = { ClipForPart = function(key, part) return key .. "-" .. part end }
        ''')
        source = Path(__file__).resolve().parents[1] / "WowfCZ_Kronika" / "Kronika.lua"
        self.lua.execute(source.read_text(encoding="utf-8"))
        self.lua.execute(source.with_name("Book.lua").read_text(encoding="utf-8"))
        self.lua.execute('''
            WowfCZKronika.Changed = function() end
            WowfCZKronika.QueueClip = function(clip) played[#played + 1] = clip; return true end
        ''')

    def test_minimap_badge_can_be_hidden(self):
        # #143: číslo nepřečtených u tlačítka jde vypnout, tlačítko zůstane
        self.lua.execute('''
            created = {}
            local function Stub()
                return setmetatable({}, { __index = function(_, k)
                    if k == "SetText" then return function(self, v) self.text = v end end
                    if k == "Show" then return function(self) self.shown = true end end
                    if k == "CreateFontString" or k == "CreateTexture" then return function() return Stub() end end
                    if k == "GetWidth" or k == "GetHeight" then return function() return 140 end end
                    return function() end
                end })
            end
            CreateFrame = function() local f = Stub(); created[#created + 1] = f; return f end
            Minimap = Stub()
            hooksecurefunc = function() end
            GameTooltip = Stub()
            local K = WowfCZKronika
            K.UnreadCount = function() return 3 end
            K.UpdateMinimap()
            for _, f in ipairs(created) do if rawget(f, "badge") then button = f end end
            assert(button and button.badge.text == "3" and button.shown)
            K.SetOpt("minimapBadge", false)
            assert(button.badge.text == "" and button.shown)
            K.SetOpt("minimapBadge", true)
            assert(button.badge.text == "3")
        ''')

    def test_fresh_night_elf_does_not_inherit_reported_completions(self):
        self.lua.execute('''
            function UnitRace() return "Night Elf", "NightElf", 4 end
            function UnitFactionGroup() return "Alliance" end
            function UnitLevel() return 1 end
            function UnitXP() return 0 end
            DEFAULT_CHAT_FRAME = { AddMessage = function() end }
            C_QuestLog = { GetAllCompletedQuestIDs = function() return {10} end,
                           IsQuestFlaggedCompleted = function() return true end }
            WowfCZ_KronikaData.quests = { [10] = { "Příběh", "Úkol", 1439, 5, 1 } }
            SlashCmdList.WOWFKRONIKA("reset")
            assert(not WowfCZKronika.DoneShown(10))
        ''')

    def test_demo_shows_all_chapters_without_changing_character_progress(self):
        self.lua.execute('''
            WowfCZ_KronikaData.quests = { [10] = { "Příběh", "Úkol", 1411, 5, 1 } }
            WowfCZ_KronikaData.chapters = { [20] = { "Kapitola", "Úvod", "Závěr", {10}, 1, 1411 } }
            WowfCZ_KronikaData.questChapter = { [10] = 20 }
            function UnitFactionGroup() return "Horde" end
            WowfCZ_KronikaDB.chars = { ["Forever-Thrall"] = {
                quests = { [99] = { old = true } }, chapters = {}, zones = {}, subzones = {}
            } }
            WowfCZKronika.SetOpt("testMode", true)
            assert(not WowfCZKronika.DoneShown(10))
            assert(not WowfCZKronika.ChapterFinished(20))
            assert(WowfCZKronika.ChapterStarted(20))
            assert(#WowfCZKronika.Entries() == 1)
            assert(WowfCZKronika.Entries()[1].chapters[1].id == 20)
            assert(WowfCZ_KronikaDB.chars["Forever-Thrall"].quests[10] == nil)
            WowfCZKronika.SetOpt("testMode", false)
            assert(not WowfCZKronika.DoneShown(10))
            assert(not WowfCZKronika.ChapterFinished(20))
            assert(WowfCZKronika.Done(99))
        ''')

    def test_live_mode_is_default_and_legacy_demo_is_reset_only_once(self):
        self.lua.execute('''
            assert(WowfCZKronika.Opt('testMode')==false)
            WowfCZ_KronikaDB.opts.demoManualOnly=nil
            WowfCZ_KronikaDB.opts.testMode=true
            WowfCZ_KronikaDB.chars.keep={quests={[99]={t=100}},chapters={},zones={},subzones={}}
        ''')
        source=Path(__file__).resolve().parents[1]/'WowfCZ_Kronika/Kronika.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('''
            assert(WowfCZKronika.Opt('testMode')==false)
            assert(WowfCZ_KronikaDB.chars.keep.quests[99].t==100)
            WowfCZKronika.SetOpt('testMode',true)
        ''')
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute("assert(WowfCZKronika.Opt('testMode')==true)")

    def test_demo_mixes_area_chapter_and_quest_progress(self):
        self.lua.execute('''
            local K=WowfCZKronika
            local data=WowfCZ_KronikaData
            data.quests={}; data.chapters={}; data.questChapter={}
            for zone=1,3 do
                for chapter=1,3 do
                    local cid=zone*10+chapter
                    local ids={}
                    for q=1,5 do
                        local id=cid*10+q
                        ids[q]=id
                        data.quests[id]={'Text','Quest '..id,zone,zone*10,0}
                        data.questChapter[id]=cid
                    end
                    data.chapters[cid]={'Chapter '..cid,'Intro','Outro',ids,0,zone}
                end
            end
            data.subzoneIntros={
                [101]={1,'A','A','Intro A'},[102]={1,'B','B','Intro B'},
                [201]={2,'C','C','Intro C'},[202]={2,'D','D','Intro D'},
                [301]={3,'E','E','Intro E'}}
            K.SetOpt('testMode',true)
            assert(#K.HeardSubzones(1)==1 and #K.HeardSubzones(2)==2 and #K.HeardSubzones(3)==0)
            local done,total=K.ChapterProgress(11)
            assert(done==2 and total==5 and K.ChapterStarted(11) and not K.ChapterFinished(11))
            assert(K.ChapterFinished(12) and not K.ChapterStarted(13))
            assert(K.ChapterFinished(21) and K.ChapterFinished(22) and K.ChapterFinished(23))
            assert(not K.ChapterStarted(31) and not K.ChapterFinished(31))
            local a,b=K.ZoneProgress(1); assert(a==7 and b==15)
            a,b=K.ZoneProgress(2); assert(a==15 and b==15)
            a,b=K.ZoneProgress(3); assert(a==0 and b==15)
            local entries=K.Entries(); assert(#entries==3)
            local visible=K.FilterEntries(entries,'','all')
            assert(#visible==2 and #visible[1].chapters==2)
            assert(#K.FilterEntries(entries,'Chapter 13','all')==0)
            assert(#K.FilterEntries(entries,'Chapter 31','all')==0)
            assert(#K.FilterEntries(entries,'','active')==1)
            local active=K.FilterEntries(entries,'','active')
            assert(#active[1].chapters==1 and active[1].chapters[1].id==11)
            assert(#K.FilterEntries(entries,'','done')==2)
            K.SetOpt('testMode',false)
            assert(not K.DoneShown(111) and not K.ChapterStarted(11))
            K.SetOpt('testMode',true)
            assert(K.DoneShown(111) and not K.DoneShown(115))
        ''')

    DUNGEON = '''
        WowfCZ_KronikaData.subzoneIntros[100036] = { 1436, "", "The Deadmines", "Úvod dungeonu" }
        WowfCZ_KronikaData.dungeons = { [36] = 100036 }
        instanceType, instanceMap = "party", 36
        function IsInInstance() return instanceType ~= "none", instanceType end
        function GetInstanceInfo() return "Deadmines", instanceType, 1, "Normal", 5, 0, false, instanceMap end
    '''

    def test_dungeon_intro_on_first_instance_entry(self):
        self.lua.execute(self.DUNGEON + '''
            local K = WowfCZKronika
            fire("PLAYER_ENTERING_WORLD", false, false); runTimers()
            assert(#played == 1 and played[1] == "a100036-intro", tostring(played[1]))
            fire("PLAYER_ENTERING_WORLD", false, false); runTimers(); K.CheckZone()
            assert(#played == 1) -- jen při prvním vstupu
            assert(K.HeardSubzones(1436)[1] == 100036) -- deník: u lokace se vstupem
            fire("PLAYER_ENTERING_WORLD", true, false); assert(#timers == 0) -- přihlášení řeší PLAYER_LOGIN
        ''')

    def test_dungeon_intro_options_and_other_instances(self):
        self.lua.execute(self.DUNGEON + '''
            local K = WowfCZKronika
            instanceMap = 43; K.CheckZone() -- instance bez úvodu
            instanceType, instanceMap = "pvp", 36; K.CheckZone() -- bojiště se nehlásí
            assert(#played == 0 and not K.HeardSubzones(1436)[1])
            instanceType = "party"
            K.SetOpt("dungeons", false); K.CheckZone()
            assert(#played == 0 and not K.HeardSubzones(1436)[1]) -- vypnuto: ani zápis do deníku
            K.SetOpt("dungeons", true); K.SetOpt("readDungeons", false); K.CheckZone()
            assert(#played == 0 and K.HeardSubzones(1436)[1] == 100036) -- bez čtení jen zápis
            instanceType = "none"; subzone = ""; K.CheckZone() -- venku prázdný název podoblasti dungeonu nenajde
            assert(K.CurrentSubzone(1436) == nil)
        ''')

    def test_dungeon_reading_does_not_follow_subzone_option(self):
        self.lua.execute(self.DUNGEON + '''
            local K = WowfCZKronika
            K.SetOpt("readSubzones", false)
            assert(K.CanRead("a100036-intro") and not K.CanRead("a363-intro"))
        ''')

    def test_zone_without_subzone_intro_is_silent(self):
        self.lua.execute('WowfCZKronika.CheckZone(); subzone = "Unknown"; WowfCZKronika.CheckZone()')
        self.assertEqual(len(self.lua.globals().played), 0)

    def test_demo_does_not_auto_narrate_current_location_after_reload(self):
        self.lua.execute('''
            local K=WowfCZKronika
            subzone='Valley of Trials'
            K.SetOpt('testMode',true)
            K.CheckZone()
            K.SetOpt('testMode',false); K.SetOpt('testMode',true) -- rebuild the demo
            K.CheckZone()
            assert(#played==0)
            K.SetOpt('testMode',false)
            K.CheckZone(); K.CheckZone()
            assert(#played==1 and played[1]=='a363-intro')
        ''')
        source=Path(__file__).resolve().parents[1]/'WowfCZ_Kronika/Kronika.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('''
            WowfCZKronika.CheckZone()
            assert(#played==1) -- real discovery survives a fresh addon load
        ''')

    def test_quest_introduction_expands_all_player_variables(self):
        self.lua.execute('''
            function UnitClass() return 'Shaman' end
            function UnitRace() return 'Orc' end
            function UnitName() return 'Thrall%Test' end
            function UnitSex() return 3 end
            WowfCZ_QuestData={[10]={Description='$N / $n: $C, $c; $R, $r.$B$Gmuž:žena;'}}
            assert(WowfCZKronika.QuestIntroduction(10)==
                'Thrall%Test / thrall%test: Shaman, shaman; Orc, orc.\\nžena')
        ''')

    def test_quest_playback_reveals_ending_only_after_completion(self):
        self.lua.execute('''
            local K=WowfCZKronika
            local clips=K.QuestClips(10)
            assert(#clips==1 and clips[1]=='10-accept')
            WowfCZ_KronikaDB.chars['Forever-Thrall']={quests={[10]={t=100}},chapters={},zones={},subzones={}}
            clips=K.QuestClips(10)
            assert(#clips==2 and clips[1]=='10-accept' and clips[2]=='10-summary')
        ''')

    def test_subzone_plays_once_and_leaving_does_not_read_zone(self):
        self.lua.execute('''
            subzone = "Valley of Trials"
            WowfCZKronika.CheckZone()
            WowfCZKronika.CheckZone()
            subzone = ""
            WowfCZKronika.CheckZone()
        ''')
        self.assertEqual(list(self.lua.globals().played.values()), ["a363-intro"])
        char = self.lua.globals().WowfCZ_KronikaDB.chars["Forever-Thrall"]
        self.assertEqual(char.subzones[363], 123)
        self.assertIsNone(char.zones[1411])

    def test_reload_does_not_replay_heard_subzone_even_with_namesake_on_account(self):
        # hlášení ze hry: po /reload Kronika znovu četla už objevená místa. Forever vrací z UnitName jen
        # první část jména - dvě postavy „Thrall“ si dřív (klíč Realm-Jméno) přepisovaly deník.
        source = Path(__file__).resolve().parents[1] / "WowfCZ_Kronika/Kronika.lua"
        self.lua.execute('''
            guid = "Player-1-0000000A"
            function UnitGUID(unit) return unit == "player" and guid or nil end
            hooksecurefunc = function() end; DEFAULT_CHAT_FRAME = { AddMessage = function() end }
            Minimap = CreateFrame(); GameTooltip = CreateFrame(); UIParent = CreateFrame()
            subzone = "Valley of Trials"
            WowfCZKronika.CheckZone()
            assert(#played == 1 and played[1] == "a363-intro")
            guid = "Player-1-0000000B" -- jiná postava se stejným křestním jménem, stejné místo
        ''')
        self.lua.execute('frames = {}')
        self.lua.execute(source.read_text(encoding="utf-8"))
        self.lua.execute('''
            WowfCZKronika.QueueClip = function(clip) played[#played + 1] = clip; return true end
            WowfCZKronika.CheckZone()
            assert(#played == 2) -- druhá postava místo ještě neslyšela
            guid = "Player-1-0000000A" -- zpátky první postava a /reload
        ''')
        self.lua.execute('frames = {}')
        self.lua.execute(source.read_text(encoding="utf-8"))
        self.lua.execute('''
            WowfCZKronika.QueueClip = function(clip) played[#played + 1] = clip; return true end
            WowfCZKronika.CheckZone() -- po přihlášení / reloadu ji spustí časovač z PLAYER_LOGIN
            assert(#played == 2, "po /reload se místo přečetlo znovu")
            local chars = WowfCZ_KronikaDB.chars
            assert(chars["Player-1-0000000A"].subzones[363] and chars["Player-1-0000000B"].subzones[363])
        ''')

    def heard(self):
        char = self.lua.globals().WowfCZ_KronikaDB.chars["Forever-Thrall"]
        return char.subzones[363] if char else None

    def test_flying_over_subzone_reads_nothing_and_landing_reads_it(self):
        self.lua.execute('''
            onTaxi = true; subzone = "Valley of Trials"
            WowfCZKronika.CheckZone(); WowfCZKronika.CheckZone()
        ''')
        self.assertEqual(len(self.lua.globals().played), 0)
        self.assertIsNone(self.heard())  # přelétnuté místo se nezapíše jako slyšené
        self.lua.execute('onTaxi = false; fire("PLAYER_CONTROL_GAINED"); runTimers()')
        self.assertEqual(list(self.lua.globals().played.values()), ["a363-intro"])
        self.assertEqual(self.heard(), 123)

    def test_flight_over_subzone_landing_elsewhere_keeps_it_unheard(self):
        self.lua.execute('''
            onTaxi = true; subzone = "Valley of Trials"; WowfCZKronika.CheckZone()
            subzone = "Orgrimmar"; onTaxi = false; fire("PLAYER_CONTROL_GAINED"); runTimers()
        ''')
        self.assertEqual(len(self.lua.globals().played), 0)
        self.assertIsNone(self.heard())
        self.lua.execute('subzone = "Valley of Trials"; WowfCZKronika.CheckZone()')  # skutečný příchod
        self.assertEqual(list(self.lua.globals().played.values()), ["a363-intro"])

    def test_landing_without_control_event_is_caught_by_poll(self):
        self.lua.execute('onTaxi = true; subzone = "Valley of Trials"; WowfCZKronika.CheckZone(); runTimers()')
        self.assertEqual(len(self.lua.globals().played), 0)  # pořád letí - jen další kontrola
        self.lua.execute('onTaxi = false; runTimers()')
        self.assertEqual(list(self.lua.globals().played.values()), ["a363-intro"])

    def test_control_gained_without_flight_does_nothing(self):
        self.lua.execute('subzone = "Valley of Trials"; fire("PLAYER_CONTROL_GAINED")')
        self.assertEqual(len(self.lua.globals().timers), 0)
        self.assertEqual(len(self.lua.globals().played), 0)

    def test_subzone_waits_for_combat_to_end(self):
        self.lua.execute('subzone = "Valley of Trials"; combat = true; WowfCZKronika.CheckZone()')
        self.assertEqual(len(self.lua.globals().played), 0)
        self.lua.execute('combat = false; WowfCZKronika.CheckZone()')
        self.assertEqual(list(self.lua.globals().played.values()), ["a363-intro"])

    def test_story_order_missing_recordings_and_unplayed_quests(self):
        self.lua.execute('''
            WowfCZ_KronikaData.quests = {
                [10] = { "První", "První" }, [20] = { "Druhý", "Druhý" },
                [30] = { "Třetí", "Třetí" }, [40] = { "Jiná postava", "Jiná postava" }
            }
            WowfCZ_KronikaData.chapters = { [1] = { "Linie", "Úvod", "Závěr", {20, 10, 40, 30} } }
            WowfCZ_KronikaDB.chars = { ["Forever-Thrall"] = {
                quests = { [10] = {t = 100}, [20] = {t = 200}, [40] = {alt = true} }, chapters = {}
            } }
            local clips = WowfCZKronika.StoryClips(1)
            assert(table.concat(clips, ",") == "c1-intro,20-summary,10-summary")
            assert(table.concat(WowfCZKronika.StoryClips(1, true), ",") == "c1-intro")
            WowfCZVoice.ClipForPart = function(key, part)
                if key == 20 or key == "c1" then return nil end
                return key .. "-" .. part
            end
            clips = WowfCZKronika.StoryClips(1)
            assert(#clips == 1 and clips[1] == "10-summary")
            assert(#WowfCZKronika.StoryClips(999) == 0)
        ''')

    def test_full_chapter_replaces_repeated_intro_with_richer_first_summary(self):
        self.lua.execute('''            local K=WowfCZKronika
            local intro='V Northshire tě Deputy Willem přivítal varováním, že tu čeká práce, která s farmařením nemá nic společného. Stormwindských strážných je málo, protože mnozí slouží v dalekých zemích, a domov je třeba bránit. První krok vede do opatství za Marshalem McBridem.'
            local summary='V Northshire tě Deputy Willem přivítal varováním, že tu čeká práce, která nemá nic společného s farmařením. Stormwindští strážní sotva udrží pořádek, když je tolik jejich druhů v dalekých zemích, a proto hledají každého, kdo je ochoten bránit svůj domov. Poslal tě do opatství za Marshalem McBridem, který tě přijal mezi dobrovolníky a pověděl ti o dalších hrozbách.'
            WowfCZ_KronikaData.quests={[10]={summary,'První'},[20]={'Pak jsi vyrazil proti koboldům.','Druhý'}}
            WowfCZ_KronikaData.chapters={[1]={'Northshire',intro,'Závěr',{10,20}}}
            WowfCZ_KronikaDB.chars={['Forever-Thrall']={quests={[10]={t=1}},chapters={}}}
            assert(table.concat(K.StoryClips(1),',')=='10-summary')
            assert(table.concat(K.StoryClips(1,true),',')=='c1-intro')
            assert(table.concat(K.QuestClips(10),',')=='10-accept,10-summary')
            assert(WowfCZ_KronikaData.chapters[1][2]==intro and K.Summary(10)==summary)
            WowfCZ_KronikaDB.chars['Forever-Thrall'].quests[20]={t=2}
            assert(table.concat(K.StoryClips(1),',')=='10-summary,20-summary,c1-outro')
        ''')

    def test_intro_is_kept_when_replacement_is_unheard_missing_or_unrelated(self):
        self.lua.execute('''            local K=WowfCZKronika
            local intro='Nad údolím se zvedají vysoké hory a na cestě tě vítá hlídka místních strážných.'
            WowfCZ_KronikaData.quests={[10]={intro,'První'},[20]={'Vrátil ses z jeskyně s knihou.','Druhý'}}
            WowfCZ_KronikaData.chapters={[1]={'Údolí',intro,'Závěr',{10,20}}}
            WowfCZ_KronikaDB.chars={['Forever-Thrall']={quests={},chapters={}}}
            assert(table.concat(K.StoryClips(1),',')=='c1-intro')
            WowfCZ_KronikaDB.chars['Forever-Thrall'].quests[10]={alt=true}
            assert(table.concat(K.StoryClips(1),',')=='c1-intro')
            WowfCZ_KronikaDB.chars['Forever-Thrall'].quests[10]={t=1}
            assert(table.concat(K.StoryClips(1),',')=='10-summary')
            WowfCZVoice.ClipForPart=function(key,part) if key~=10 then return key..'-'..part end end
            assert(table.concat(K.StoryClips(1),',')=='c1-intro')
            WowfCZVoice.ClipForPart=function(key,part) return key..'-'..part end
            WowfCZ_KronikaData.quests[10][1]='Koboldi ukradli obilí z farmy. V jeskyni jsi našel zásoby a vrátil je jejich majiteli.'
            assert(table.concat(K.StoryClips(1),',')=='c1-intro,10-summary')
        ''')

    def test_line_filters_and_stable_chapter_numbers(self):
        self.lua.execute('''
            function UnitFactionGroup() return "Horde" end
            WowfCZ_KronikaData.chapters = {
                [30] = { "Černý příběh", "", "", {}, 2, 1411 },
                [10] = { "Začátek", "", "", {}, 2, 1411 },
                [20] = { "Jiná frakce", "", "", {}, 1, 1411 },
                [40] = { "Jiná oblast", "", "", {}, 2, 999 }
            }
            WowfCZ_KronikaDB.chars = { ["Forever-Thrall"] = {
                quests = {}, chapters = { [10] = {done = 100}, [30] = {t = 200} }
            } }
            local entries = { { zone = 1411, count = 5, new = 1,
                chapters = { {id = 10, entries = {}}, {id = 30, entries = {}} }, loose = {{id = 99}} } }
            local number, total = WowfCZKronika.ChapterNumber(30)
            assert(number == 2 and total == 2)
            local all = WowfCZKronika.FilterEntries(entries, "", "all")
            assert(#all == 1 and #all[1].chapters == 2 and #all[1].loose == 0)
            local active = WowfCZKronika.FilterEntries(entries, "", "active")
            assert(#active == 1 and #active[1].chapters == 1 and active[1].chapters[1].id == 30)
            assert(#active[1].loose == 0)
            local done = WowfCZKronika.FilterEntries(entries, "zacatek", "done")
            assert(#done == 1 and done[1].chapters[1].id == 10)
            local found = WowfCZKronika.FilterEntries(entries, "  ČERNÝ  ", "all")
            assert(#found == 1 and found[1].chapters[1].id == 30)
            assert(#WowfCZKronika.FilterEntries(entries, "[", "all") == 0)
            assert(#WowfCZKronika.FilterEntries(entries, "cerny", "done") == 0)
            assert(#entries[1].chapters == 2 and #entries[1].loose == 1)
            number, total = WowfCZKronika.ChapterNumber(30)
            assert(number == 2 and total == 2)
        ''')

    def test_abandon_last_quest_and_accept_again_with_empty_log(self):
        self.lua.execute('''
            local K=WowfCZKronika
            local logged=false
            function UnitLevel() return 5 end
            C_QuestLog={IsOnQuest=function(q) return logged and q==10 end}
            WowfCZ_KronikaData.quests={[10]={'Shrnutí','První',1411,3,0}, [20]={'Shrnutí','Druhý',1411,4,0}}
            WowfCZ_KronikaData.chapters={[1]={'Kapitola','Úvod','Závěr',{10,20},0,1411}}
            WowfCZ_KronikaData.questChapter={[10]=1,[20]=1}
            logged=true; fire('QUEST_ACCEPTED',10); runTimers()
            assert(K.ChapterStarted(1) and K.IsUnread(10) and K.UnreadCount()>0)
            logged=false; fire('QUEST_REMOVED',10); runTimers()
            assert(not K.ChapterStarted(1) and not K.IsUnread(10) and K.UnreadCount()==0)
            assert(#K.Entries()==0)
            logged=true; fire('QUEST_ACCEPTED',10); runTimers()
            assert(K.ChapterStarted(1) and K.IsUnread(10))
            -- Odevzdání také odstraní úkol z deníku, ale jeho nový záznam musí zůstat.
            logged=false; fire('QUEST_REMOVED',10); fire('QUEST_TURNED_IN',10); runTimers()
            assert(K.Done(10) and K.IsUnread(10) and K.ChapterStarted(1) and not K.ChapterFinished(1))
        ''')

    def test_sync_drops_chapter_started_by_quest_that_moved_away(self):
        # tauren rozehrál orčí kapitolu questem 1521, který nová data přesunula do tauří kapitoly
        self.lua.execute('''
            inLog = { [3] = true }
            function GetNumQuestLogEntries() return 1 end
            C_QuestLog = { GetLogIndexForQuestID = function(id) return inLog[id] and 1 or nil end }
            WowfCZ_KronikaData.quests = {}
            WowfCZ_KronikaData.chapters = { [7] = {'Orc', '', '', {1516, 1518}, 2, 1411},
                                            [8] = {'Started', '', '', {3, 4}, 2, 1411},
                                            [95] = {'Tauren', '', '', {1520, 1521}, 2, 1412} }
            WowfCZ_KronikaData.questChapter = {}
            WowfCZ_KronikaDB.chars = { ['Forever-Thrall'] = {
                quests = { [1520] = {t = 100}, [1521] = {t = 101} },
                chapters = { [7] = {t = 90}, [8] = {t = 95}, [95] = {t = 99} }
            } }
            WowfCZKronika.SyncChapters()
            local chapters = WowfCZ_KronikaDB.chars['Forever-Thrall'].chapters
            assert(chapters[7] == nil)       -- nic z ní nemá
            assert(chapters[8].t == 95)      -- quest z ní je v deníku úkolů
            assert(chapters[95].done)        -- tauří kapitola dohraná
        ''')

    def test_orphan_quests_are_hidden_from_groups_progress_and_unread_counts(self):
        self.lua.execute('''
            WowfCZ_KronikaData.quests = {
                [10] = {'Summary', 'Chapter quest', 1411, 1, 0},
                [20] = {'Letter', 'Posvěcený dopis', 1411, 1, 0},
                [30] = {'Unassigned', 'Orphan-only zone', 999, 1, 0},
                [40] = {'Missing chapter', 'Stale assignment', 1411, 1, 0}
            }
            WowfCZ_KronikaData.chapters = { [1] = {'Chapter', '', '', {10}, 0, 1411} }
            WowfCZ_KronikaData.questChapter = { [10] = 1, [40] = 999 }
            WowfCZ_KronikaDB.chars = { ['Forever-Thrall'] = {
                quests = { [10] = {t = 100, new = true}, [20] = {t = 101, new = true},
                           [30] = {t = 102, new = true}, [40] = {t = 103, new = true} }, chapters = {}
            } }
            local groups = WowfCZKronika.Entries()
            assert(#groups == 1 and groups[1].zone == 1411 and groups[1].count == 1)
            assert(#groups[1].loose == 0 and groups[1].chapters[1].entries[1].id == 10)
            assert(WowfCZKronika.UnreadCount() == 1)
            local done, total = WowfCZKronika.ZoneProgress(1411)
            assert(done == 1 and total == 1)
            assert(WowfCZ_KronikaDB.chars['Forever-Thrall'].quests[20].t == 101)
            -- Pozdější zařazení do kapitoly obnoví zobrazení bez ztráty historie.
            WowfCZ_KronikaData.questChapter[20] = 1
            groups = WowfCZKronika.Entries()
            assert(groups[1].count == 2 and WowfCZKronika.UnreadCount() == 2)
        ''')

    def test_options_group_events_and_grey_out_reading_without_parent(self):
        self.lua.execute('''
            local methods = {}
            widgets = {}
            setmetatable(methods, {__index = function(_, key)
                if key:match("^%u") then return function() end end
            end})
            function methods:SetScript(event, fn) self.scripts[event] = fn end
            function methods:SetText(text) self.text = text end
            function methods:GetStringHeight() return 13 end
            function methods:SetChecked(v) self.checked = v end
            function methods:GetChecked() return self.checked end
            function methods:Enable() self.enabled = true end
            function methods:Disable() self.enabled = false end
            function methods:SetTextColor(r) self.shade = r end
            function methods:SetPoint(_, x, y) if type(x) == "number" then self.x = x end end
            local function widget(kind)
                local w = setmetatable({kind = kind, scripts = {}}, {__index = methods})
                widgets[#widgets + 1] = w
                return w
            end
            function methods:CreateFontString() return widget("FontString") end
            function methods:CreateTexture() return widget("Texture") end
            function CreateFrame(kind) return widget(kind) end
            function CreateFont() return widget("Font") end
            C_Timer = { After = function() end }
        ''')
        source = Path(__file__).resolve().parents[1] / "WowfCZ_Kronika" / "Kronika.lua"
        self.lua.execute(source.read_text(encoding="utf-8"))
        self.lua.execute(source.with_name("Book.lua").read_text(encoding="utf-8"))
        self.lua.execute('''
            for _, w in ipairs(widgets) do
                if w.scripts.OnEvent then pcall(w.scripts.OnEvent, w, "PLAYER_LOGIN") end
            end
            local texts, checks, labels = {}, {}, {}
            local last
            for _, w in ipairs(widgets) do
                if w.kind == "CheckButton" then last = w end
                if w.kind == "FontString" and w.text then
                    texts[#texts + 1] = w.text
                    if last and not labels[last] then labels[last] = w; checks[w.text] = last end
                end
            end
            assert(checks["Vzhled otevřené knihy"]==nil)
            local order = table.concat(texts, "|")
            local function before(a, b) return assert(order:find(a, 1, true)) < assert(order:find(b, 1, true)) end
            assert(before("Kapitoly", "Oznamovat začátek a konec kapitol"))
            assert(before("Oznamovat začátek a konec kapitol", "Číst úvod kapitoly"))
            assert(before("Podlokace", "Číst úvod podlokace") and before("Shrnutí questů", "Číst shrnutí"))
            local panel
            for _, w in ipairs(widgets) do if w.name == "WoWF.cz – Kronika" then panel = w end end
            panel.scripts.OnShow()
            local intro, chapters = checks["Číst úvod kapitoly"], checks["Oznamovat začátek a konec kapitol"]
            assert(intro.enabled and labels[intro].shade == 1 and intro.x > chapters.x)
            chapters.checked = false; chapters.scripts.OnClick(chapters)
            assert(WowfCZKronika.Opt("chapters") == false)
            assert(not intro.enabled and labels[intro].shade == 0.5)
            assert(checks["Číst úvod podlokace"].enabled)
            local voice = checks["Předčítání kroniky"]
            voice.checked = false; voice.scripts.OnClick(voice)
            assert(not checks["Číst úvod podlokace"].enabled and not checks["Číst shrnutí po odevzdání questu"].enabled)
            local four
            for _, w in ipairs(widgets) do if w.kind == "Button" and w.text == "4 s" then four = w end end
            assert(four and not four.enabled)
            voice.checked = true; voice.scripts.OnClick(voice)
            assert(four.enabled)
            four.scripts.OnClick(four)
            assert(WowfCZKronika.Opt("narrationDelay") == 4 and WowfCZVoice.narrationDelay == 4)
            -- postavy na účtu: stará volba míst je součástí „jen jednou na účtu“, společná kronika ji zahrnuje
            assert(checks["Neopakovat místa známá z jiných postav"] == nil)
            local once, wide = checks["Každý příběh jen jednou na účtu"], checks["Společná kronika pro celý účet"]
            assert(before("Postavy na účtu", "Každý příběh jen jednou na účtu"))
            assert(before("Každý příběh jen jednou na účtu", "Společná kronika pro celý účet"))
            assert(once.enabled and not once.checked and not wide.checked)
            WowfCZKronika.Changed = function() end -- deník a tlačítko u minimapy tu nejsou
            wide.checked = true; wide.scripts.OnClick(wide)
            assert(WowfCZKronika.Opt("accountWide") == true and WowfCZKronika.Opt("accountOnce") == false)
            assert(once.checked and not once.enabled and labels[once].shade == 0.5)
            wide.checked = false; wide.scripts.OnClick(wide)
            assert(once.enabled and not once.checked)
        ''')

    def test_account_once_does_not_repeat_what_another_character_heard(self):
        self.lua.execute('''
            function UnitLevel() return 10 end
            local K = WowfCZKronika
            local data, opts = WowfCZ_KronikaData, WowfCZ_KronikaDB.opts
            data.quests = { [10] = { "Shrnutí", "Úkol", 1411, 5, 0 }, [11] = { "Další", "Úkol 2", 1411, 5, 0 } }
            data.chapters = { [20] = { "Kapitola", "Úvod", "Závěr", {10}, 0, 1411 },
                              [21] = { "Nová", "Úvod 2", "Závěr 2", {11}, 0, 1411 } }
            data.questChapter = { [10] = 20, [11] = 21 }
            opts.readSummaries, opts.readChapterIntros, opts.readChapterOutros = true, true, true
            -- jiná postava na účtu: místo slyšela, shrnutí i kapitolu má v deníku přečtené
            WowfCZ_KronikaDB.chars["Forever-Jaina"] = { subzones = { [363] = 50 },
                quests = { [10] = { t = 50 } }, chapters = { [20] = { t = 40, done = 50 } } }
            subzone = "Valley of Trials"
            K.CheckZone()
            assert(played[1] == "a363-intro") -- bez volby se čte jako dřív
            played = {}; WowfCZ_KronikaDB.chars["Forever-Thrall"].subzones[363] = nil
            K.SetOpt("accountOnce", true)
            K.CheckZone()
            K.QuestAccepted(10); K.Record(10)
            assert(#played == 0, table.concat(played, ","))
            local me = WowfCZ_KronikaDB.chars["Forever-Thrall"]
            assert(me.subzones[363] and me.quests[10].t and not me.quests[10].new)
            assert(me.chapters[20].done and not me.chapters[20].newIntro and not me.chapters[20].newOutro)
            -- co jiná postava nezná, vypravěč přečte
            K.QuestAccepted(11); K.Record(11)
            assert(table.concat(played, ",") == "c21-intro,11-summary,c21-outro", table.concat(played, ","))
            assert(me.quests[11].new and me.chapters[21].newIntro and me.chapters[21].newOutro)
        ''')

    def test_account_wide_journal_merges_characters_and_returns_on_disable(self):
        self.lua.execute('''
            function UnitLevel() return 10 end
            DEFAULT_CHAT_FRAME = { AddMessage = function() end }
            local K = WowfCZKronika
            local data = WowfCZ_KronikaData
            data.quests = { [10] = { "Shrnutí", "Úkol", 1411, 5, 0 }, [11] = { "Další", "Úkol 2", 1411, 5, 0 },
                            [12] = { "Třetí", "Úkol 3", 1411, 5, 0 } }
            data.chapters = { [20] = { "Kapitola", "Úvod", "Závěr", {10, 11}, 0, 1411 } }
            data.questChapter = { [10] = 20, [11] = 20 }
            data.legends = { [600] = { "Legenda", { "A." } }, [601] = { "Jiná legenda", { "B." } } }
            WowfCZ_KronikaDB.opts.readSummaries = true
            local chars = WowfCZ_KronikaDB.chars
            chars["Forever-Thrall"] = { quests = { [10] = { t = 100, new = true }, [12] = { old = true, alt = true } },
                chapters = { [20] = { t = 100, newIntro = true } }, legends = { [600] = 90 },
                unreadLegends = { [600] = true } }
            chars["Forever-Jaina"] = { playedHeard = true, quests = { [10] = { t = 50 } }, subzones = { [363] = 60 },
                chapters = { [20] = { t = 40 } }, legends = { [600] = 70, [601] = 75 },
                unreadLegends = { [601] = true }, playedLegends = { [601] = 80 }, historyRead = { [2] = true } }
            K.SetOpt("accountWide", true)
            local acc = chars.account
            assert(acc and not acc.guid)
            -- nejdřívější odevzdání, přečtené na kterékoli postavě je přečtené, questy jiných postav jsou tvoje
            assert(acc.quests[10].t == 50 and not acc.quests[10].new)
            assert(acc.quests[12].old and not acc.quests[12].alt and K.Done(12))
            assert(acc.chapters[20].t == 40 and not acc.chapters[20].newIntro)
            assert(acc.subzones[363] == 60 and acc.legends[600] == 70 and not acc.unreadLegends[600])
            assert(acc.playedLegends[601] == 80 and not acc.unreadLegends[601] and acc.historyRead[2])
            assert(K.LegendPlayed(601) and K.UnreadLegends() == 0)
            -- deníky postav zůstaly, jak byly
            assert(chars["Forever-Thrall"].quests[10].new and chars["Forever-Thrall"].unreadLegends[600])
            -- místo, které slyšela Jaina, se znovu nečte; nové zápisy jdou do společného deníku
            subzone = "Valley of Trials"
            K.CheckZone()
            K.Record(11)
            assert(table.concat(played, ",") == "11-summary,c20-outro", table.concat(played, ","))
            assert(acc.quests[11].t and acc.chapters[20].done and chars["Forever-Thrall"].quests[11] == nil)
            SlashCmdList.WOWFKRONIKA("reset") -- společný deník příkaz pro jednu postavu nesmaže
            assert(chars.account == acc and acc.quests[11])
            -- po vypnutí má postava zase svůj deník
            K.SetOpt("accountWide", false)
            assert(K.Done(10) and not K.Done(11) and not K.Done(12) and not K.LegendPlayed(601))
            assert(K.UnreadLegends() == 1)
        ''')

    def test_known_places_option_becomes_account_once(self):
        source = Path(__file__).resolve().parents[1] / "WowfCZ_Kronika" / "Kronika.lua"
        self.lua.execute('WowfCZ_KronikaDB.opts.skipKnownPlaces = true; frames = {}')
        self.lua.execute(source.read_text(encoding="utf-8"))
        self.lua.execute('''
            assert(WowfCZKronika.Opt("accountOnce") == true and WowfCZ_KronikaDB.opts.skipKnownPlaces == nil)
        ''')

    def test_reading_categories_are_independent_and_support_gendered_clips(self):
        self.lua.execute('''
            local categories = {
                { "readSummaries", "363-summary" }, { "readChapterIntros", "c26-intro" },
                { "readChapterOutros", "c26-outro" }, { "readZones", "z1411-intro" },
                { "readSubzones", "a363-intro" }
            }
            assert(not WowfCZKronika.CanRead('363-summary'))
            assert(not WowfCZKronika.CanRead('z1411-intro'))
            assert(not WowfCZKronika.CanRead('c26-intro') and WowfCZKronika.CanRead('c26-outro'))
            assert(WowfCZKronika.CanRead('a363-intro'))
            for _, category in ipairs(categories) do WowfCZKronika.SetOpt(category[1], true) end
            for _, disabled in ipairs(categories) do
                WowfCZKronika.SetOpt(disabled[1], false)
                for _, category in ipairs(categories) do
                    local expected = category[1] ~= disabled[1]
                    assert(WowfCZKronika.CanRead(category[2]) == expected)
                    assert(WowfCZKronika.CanRead("f-" .. category[2]) == expected)
                    assert(WowfCZKronika.CanRead("m-" .. category[2]) == expected)
                    assert(WowfCZKronika.CanRead(category[2], true))
                end
                WowfCZKronika.SetOpt(disabled[1], true)
            end
            WowfCZKronika.SetOpt("voice", false)
            for _, category in ipairs(categories) do
                assert(not WowfCZKronika.CanRead(category[2]))
                assert(not WowfCZKronika.CanRead(category[2], true))
            end
        ''')

    def test_manual_reading_bypasses_category_switches_but_obeys_master_switch(self):
        self.lua.execute('''
            function UnitLevel() return 1 end
            WowfCZ_KronikaData.quests = { [363] = { "Příběh", "Úkol", 1411, 1, 0 } }
            WowfCZKronika.SetOpt("readSummaries", false)
            WowfCZKronika.Record(363)
            assert(#played == 0)
            assert(WowfCZ_KronikaDB.chars["Forever-Thrall"].quests[363].t == 123)
            WowfCZVoice.Play = function(clip) played[#played + 1] = clip; return true end
            assert(WowfCZKronika.ReadClips({ "363-summary", "c26-intro", "c26-outro" }))
            assert(#played == 3 and played[1] == "363-summary" and played[3] == "c26-outro")
            WowfCZKronika.SetOpt("voice", false)
            assert(not WowfCZKronika.ReadClips({ "c26-intro" }) and #played == 3)
        ''')

    def test_manual_reading_joins_voice_queue(self):
        self.lua.execute('''
            queued = nil
            WowfCZVoice.Play = function() error("nesmí přerušit") end
            WowfCZVoice.QueueClips = function(clips) queued = clips; return true end
            assert(WowfCZKronika.ReadClips({ "c26-intro", "c26-outro" }))
            assert(#queued == 2 and queued[1] == "c26-intro" and queued[2] == "c26-outro")
        ''')

    def test_read_markers_clear_individually_and_mark_all_preserves_progress(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.UpdateMinimap=function() badge=K.UnreadCount() end
            WowfCZ_KronikaData.quests={[10]={'Zápis','Úkol',1411,5,0}}
            WowfCZ_KronikaData.chapters={[1]={'Kapitola','Úvod','Závěr',{10},0,1411}}
            WowfCZ_KronikaData.questChapter={[10]=1}
            local char={quests={[10]={t=100,new=true}},chapters={[1]={t=90,done=110,newIntro=true,newOutro=true}},
                zones={},subzones={[363]=95},unreadSubzones={[363]=true}}
            WowfCZ_KronikaDB.chars={['Forever-Thrall']=char}
            assert(K.UnreadCount()==3) -- discovered places are not unread story alerts
            K.MarkClipRead('10-accept'); assert(K.IsUnread(10))
            K.MarkClipRead('c1-intro'); assert(K.UnreadCount()==2 and char.chapters[1].newOutro)
            K.MarkClipRead('10-summary'); assert(not K.IsUnread(10) and K.UnreadCount()==1)
            K.MarkAllRead()
            assert(K.UnreadCount()==0 and badge==0)
            assert(char.quests[10].t==100 and char.chapters[1].done==110 and char.subzones[363]==95)
        ''')

    def test_accepting_later_barrens_quest_starts_chapter_without_earlier_intro(self):
        self.lua.execute('''
            local K = WowfCZKronika
            WowfCZ_KronikaData.quests = {
                [97005] = {"Příběh", "Chol'aruk", 1413, 21, 1},
                [3370] = {"Příběh", "V nočních můrách", 1413, 25, 1}
            }
            function UnitFactionGroup() return "Alliance" end
            WowfCZ_KronikaData.chapters = {[279] = {"Drobné příběhy", "Bainhamův úvod", "", {97005, 3370}, 1, 1413}}
            WowfCZ_KronikaData.questChapter = {[97005] = 279, [3370] = 279}
            K.StartChapter(3370)
            assert(K.ChapterStarted(279))
            assert(K.UnreadCount() == 0 and #played == 0)
        ''')

    def test_new_chapter_phases_are_unread_without_marking_unseen_quest_summaries_read(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.UpdateMinimap=function() end
            function UnitLevel() return 5 end
            WowfCZ_KronikaData.quests={[10]={'První','První',1411,5,0},[20]={'Závěr questu','Druhý',1411,5,0}}
            WowfCZ_KronikaData.chapters={[1]={'Kapitola','Úvod','Závěr kapitoly',{10,20},0,1411}}
            WowfCZ_KronikaData.questChapter={[10]=1,[20]=1}
            K.StartChapter(10)
            assert(K.UnreadCount()==1)
            K.MarkRead({chapter=1}); assert(K.UnreadCount()==0)
            K.Record(20)
            assert(not K.ChapterFinished(1))
            assert(K.UnreadCount()==1 and K.IsUnread(20))
            K.Record(10)
            assert(K.ChapterFinished(1))
            K.MarkRead({quest=10})
            assert(K.UnreadCount()==2 and K.IsUnread(20))
            K.MarkRead({chapter=1})
            assert(K.UnreadCount()==1 and K.IsUnread(20))
        ''')

    def test_demo_read_acknowledgements_survive_rebuilding_without_real_progress_changes(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.UpdateMinimap=function() end
            WowfCZ_KronikaData.quests={[10]={'První','Úkol',1411,5,0},[20]={'Druhý','Druhý',1411,6,0}}
            WowfCZ_KronikaData.chapters={[1]={'Kapitola','Úvod','Závěr',{10,20},0,1411}}
            WowfCZ_KronikaData.questChapter={[10]=1,[20]=1}
            K.SetOpt('testMode',true)
            assert(K.IsUnread(10))
            K.MarkAllRead(); assert(K.UnreadCount()==0)
            K.SetOpt('testMode',false); K.SetOpt('testMode',true)
            assert(K.UnreadCount()==0 and not K.IsUnread(10))
            assert(not WowfCZ_KronikaDB.chars or WowfCZ_KronikaDB.chars['Forever-Thrall']==nil)
        ''')
        source=Path(__file__).resolve().parents[1]/'WowfCZ_Kronika/Kronika.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))
        self.lua.execute('assert(WowfCZKronika.UnreadCount()==0)')

    def test_manual_reading_prefers_a_single_chronicle_track(self):
        self.lua.execute('''
            local queued,title
            WowfCZVoice.QueueChronicle=function(clips,label) queued,title=clips,label; return true end
            WowfCZVoice.QueueClips=function() error('must group chronicle playback') end
            assert(WowfCZKronika.ReadClips({'c26-intro','c26-outro'},'Moje kapitola'))
            assert(#queued==2 and title=='Moje kapitola')
        ''')

    def test_chronicle_master_switch_stops_combined_playback(self):
        self.lua.execute('''
            WowfCZVoice.queue={'kr:c26-intro|c26-outro'}
            WowfCZVoice.current='kr:1-accept|1-summary'
            WowfCZVoice.Parse=function() return nil,nil end
            local stopped
            WowfCZVoice.Next=function() stopped=true end
            WowfCZKronika.SetOpt('voice',false)
            assert(stopped and #WowfCZVoice.queue==0)
        ''')

    def test_manual_area_playlist_queues_disabled_categories(self):
        self.lua.execute('''
            WowfCZKronika.QueueClip = nil
        ''')
        # Obnovit skutečnou funkci místo testovacího záznamníku z setUp.
        source = Path(__file__).resolve().parents[1] / "WowfCZ_Kronika" / "Kronika.lua"
        self.lua.execute(source.read_text(encoding="utf-8"))
        self.lua.execute(source.with_name("Book.lua").read_text(encoding="utf-8"))
        self.lua.execute('''
            WowfCZKronika.Changed = function() end
            WowfCZKronika.SetOpt("readZones", false)
            WowfCZKronika.SetOpt("readSummaries", false)
            WowfCZVoice.queue = {}
            WowfCZVoice.Enabled = function() return true end
            WowfCZVoice.IsPlaying = function() return WowfCZVoice.current ~= nil end
            WowfCZVoice.Play = function(clip) WowfCZVoice.current = clip; return true end
            assert(not WowfCZKronika.QueueClip("z1412-intro"))
            assert(WowfCZKronika.ReadClips({"z1412-intro", "363-summary"}))
            assert(WowfCZVoice.current == "z1412-intro")
            assert(#WowfCZVoice.queue == 1 and WowfCZVoice.queue[1] == "363-summary")
        ''')

    def test_disabling_category_stops_it_and_removes_only_matching_queued_narration(self):
        self.lua.execute('''
            WowfCZKronika.SetOpt("readChapterIntros", true)
            WowfCZVoice.Parse = function(clip) return nil, clip:match("(%a+)$") end
            WowfCZVoice.current = "f-363-summary"
            WowfCZVoice.queue = { "364-summary", "c26-intro", "25-accept", "a363-intro" }
            WowfCZVoice.Next = function() stopped = true; WowfCZVoice.current = nil end
            WowfCZKronika.SetOpt("readSummaries", false)
            assert(stopped and #WowfCZVoice.queue == 3)
            assert(WowfCZVoice.queue[1] == "c26-intro" and WowfCZVoice.queue[2] == "25-accept")
            WowfCZKronika.SetOpt("readSubzones", false)
            assert(#WowfCZVoice.queue == 2)
            WowfCZKronika.SetOpt("voice", false)
            assert(#WowfCZVoice.queue == 1 and WowfCZVoice.queue[1] == "25-accept")
        ''')
