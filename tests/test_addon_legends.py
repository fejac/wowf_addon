"""Legendy v kronice: odemykání podle zážitků postavy a záložka Legendy v knize (Lua 5.1)."""
import unittest

import test_addon_book as book
LuaRuntime = book.LuaRuntime


@unittest.skipIf(LuaRuntime is None, 'requires lupa.lua51')
class AddonLegendTests(unittest.TestCase):
    def setUp(self):
        book.AddonBookTests.setUp(self)
        self.lua.execute('''
            said={}; npcGuid=nil
            DEFAULT_CHAT_FRAME={AddMessage=function(_,m) said[#said+1]=m end}
            function GetTime() return 1000 end
            function CreateFont() return widget('Font') end
            Minimap=widget('Frame')
            GameTooltip=widget('Frame')
            function hooksecurefunc(obj, key, fn) -- tlačítko u minimapy hlídá, jestli ho přesunul jiný addon
                local old = obj[key]
                obj[key] = function(...) local r = { old(...) }; fn(...); return unpack(r) end
            end
            function UnitLevel() return playerLevel or 60 end
            -- jako ve hře: pojmenovaný rám je i globální proměnná
            local plainFrame=CreateFrame
            CreateFrame=function(kind,name,...) local w=plainFrame(kind,name,...); if name then _G[name]=w end; return w end
            -- GUID jen pro NPC: postava bez GUID má deník pod klíčem 'Realm-Jméno' jako v testech knihy
            function UnitGUID(unit) if unit=='npc' then return npcGuid end return nil end
            WowfCZ_KronikaData.legends={
                [51367]={'Válka tří kladiv',{'První část.','Druhá část.','Třetí část.','Čtvrtá část.'},
                    {},{},{10},{9019},{5},'War of the Three Hammers'},
                [600]={'Pád Thaurissana',{'A.','B.','C.','D.'},{1427},{1444},{},{},{},'Thaurissan'}}
            WowfCZ_KronikaData.legendAreas={[1444]={1411,'Thorium Point'}}
            K=WowfCZKronika
            char=function() return WowfCZ_KronikaDB.chars['Forever-Thrall'] end
        ''')
        source = book.Path(__file__).resolve().parents[1] / 'WowfCZ_Kronika/StoryMenu.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))

    def test_legend_illustration_is_uncropped_and_scrolls_with_text(self):
        self.lua.execute('''
            local data=WowfCZ_KronikaData.legends
            data[51367][9]='Interface\\\\AddOns\\\\WowfCZ_Kronika\\\\Art\\\\legend-51367'
            K.QuestAccepted(10)
            K.Open({legend=51367})
            local B=K.Book
            local image=B.frame.illustration
            assert(image.shown and image.width==884 and image.height==442)
            assert(image.texture==data[51367][9])
            assert(image.uv[1]==0 and image.uv[2]==1 and image.uv[3]==0 and image.uv[4]==1)
            assert(B.sections[1].point[3]==-466)
            data[600][9]=''
            subzone='Thorium Point'
            K.CheckLegendPlace()
            image.SetTexture=function() error('Texture lookup for unillustrated legend') end
            K.Open({legend=600})
            assert(not image.shown and B.sections[1].point[3]==0)
            assert(B.frame.heading.text=='Pád Thaurissana')
        ''')

    def test_npc_discovery_saves_related_stories_and_story_book_menu_groups_them(self):
        self.lua.execute('''
            local data = WowfCZ_KronikaData.legends
            data[701] = {'Příběh postavy', {'Český text.'}, {}, {}, {}, {9019}, {}, 'NPC', '', 0, 1, 0,
                {'source', 'license', 'article'}, {9019}}
            data[702] = {'Další příběh', {'Text.'}, {}, {}, {}, {9019}, {}, 'Other', '', 40}
            npcGuid = 'Creature-0-1-2-3-9019-0000'
            assert(#K.NpcStories(9018,true)==0)
            assert(#K.NpcStories(9019,false)==1 and #K.NpcStories(9019,true)==3)
            assert(K.LegendNpc()==3 and char().unreadLegends[51367]
                and char().unreadLegends[701] and char().unreadLegends[702])

            GossipFrame=widget('Frame')
            local opened, queued
            K.Open=function(args) opened=args; if args.legend then K.MarkRead(args) end end
            K.LegendClips=function(id) return id==51367 and {'l51367-part1'} or {} end
            K.ReadClips=function(clips) queued=clips[1]; return queued~=nil end
            K.CanPlayStory=function(id) return id==51367 end
            K.RefreshNpcStories()
            local orb, M = WowfCZ_KronikaNpcOrb, K.StoryMenu
            local function Row(id)
                for _, row in ipairs(M.active) do if row.action=='story' and row.id==id then return row end end
            end

            -- levé tlačítko knížky vždy jen otevře nabídku: nic se samo nepřehraje ani neotevře
            orb.scripts.OnClick(orb, 'LeftButton')
            assert(M.frame.shown and not opened and not queued)
            assert(#M.groups==1 and M.groups[1].key=='npc' and #M.groups[1].items==3)
            assert(orb.badge.shown and orb.badge.text.text=='3', 'Odznak = kolik nového nabídka nabízí')
            assert(#M.active==4 and M.active[4].action=='journal' and M.active[4].label.text=='Otevřít kroniku')
            assert(Row(51367).tag.text=='přehrát' and Row(701).tag.text=='číst' and Row(702).tag.text=='číst')
            assert(Row(701).label.text=='NPC' and Row(701).label.font==K.FrizQuadrataCZ)
            assert(not M.selected, 'Myší otevřená nabídka nic nepředvybírá')

            -- pravé tlačítko na položce: jen otevřít v kronice (nepřehraje se)
            Row(701).scripts.OnClick(Row(701), 'RightButton')
            assert(not M.frame.shown and opened.legend==701 and not K.LegendPlayed(701))
            opened = nil

            -- levé tlačítko na položce s nahrávkou: přehrát, nic neotevírat
            orb.scripts.OnClick(orb, 'LeftButton')
            assert(not Row(701), 'Přečtený příběh se v knížce už nenabízí')
            Row(51367).scripts.OnClick(Row(51367), 'LeftButton')
            assert(not M.frame.shown and queued=='l51367-part1' and not opened)
            -- zařazená ještě není přehraná: frontu může přebít vypravěč questu nebo místa
            assert(not K.LegendPlayed(51367) and char().unreadLegends[51367])

            -- ve frontě a při hraní ji knížka ukazuje se stavem a podruhé ji nezařadí
            local voice = WowfCZVoice
            voice.storyRuns = {['kr:l51367-part1']={clips={'l51367-part1'}}}
            voice.queue = {'kr:l51367-part1'}
            queued = nil
            orb.scripts.OnClick(orb, 'LeftButton')
            assert(Row(51367).tag.text=='ve frontě')
            Row(51367).scripts.OnClick(Row(51367), 'LeftButton')
            assert(not M.frame.shown and not queued and not opened)
            voice.queue, voice.current = {}, 'kr:l51367-part1'
            orb.scripts.OnClick(orb, 'LeftButton'); assert(Row(51367).tag.text=='hraje')
            orb.scripts.OnClick(orb, 'LeftButton')
            -- vytlačená z fronty, nedohraná: zase normálně k přehrání
            voice.current = nil
            orb.scripts.OnClick(orb, 'LeftButton'); assert(Row(51367).tag.text=='přehrát')
            orb.scripts.OnClick(orb, 'LeftButton')

            -- doposlouchaná = přehraná a přečtená: nenabízí se nikde a v kronice nesvítí jako nepřečtená
            K.MarkClipRead('l51367-part1')
            assert(K.LegendPlayed(51367) and not char().unreadLegends[51367])
            orb.scripts.OnClick(orb, 'LeftButton')
            assert(#M.groups==1 and M.groups[1].key=='npc' and #M.groups[1].items==1 and M.groups[1].items[1]==702)
            assert(not Row(51367))
            assert(orb.badge.text.text=='1' and K.UnreadLegends()==1)

            -- bez nahrávky se příběh otevře v kronice (= přečtený) a v knížce se už nenabídne
            Row(702).scripts.OnClick(Row(702), 'LeftButton')
            assert(opened.legend==702 and not char().unreadLegends[702] and not K.LegendPlayed(702))
            assert(#K.CurrentNpcStories()==0 and #K.NpcStoriesHere()==3)

            -- víc částí: přehraná je až s poslední, přerušená zůstává nová
            K.LegendClips = function(id) return id==702 and {'l702-part1', 'l702-part2'} or {} end
            char().unreadLegends[702] = true
            K.MarkClipRead('l702-part1')
            assert(char().unreadLegends[702] and not K.LegendPlayed(702))
            K.MarkClipRead('l702-part2')
            assert(not char().unreadLegends[702] and K.LegendPlayed(702))

            -- předměty v brašnách a místo: jen nové (uložené, nepřečtené, nepřehrané) - ne jen dostupné
            data[703] = {'Kniha v brašně', {'Text.'}, {}, {}, {}, {}, {}, 'Bag Note', '', 0}
            data[704] = {'Kel v brašně', {'Text.'}, {}, {}, {}, {}, {}, 'Old Tusk', '', 0}
            data[705] = {'Tohle místo', {'Text.'}, {}, {}, {}, {}, {}, 'Some Place', '', 0}
            char().legends[703], char().unreadLegends[703] = 1, true
            char().legends[705] = 1 -- uložené, ale už přečtené
            K.LoreContext = function() return {['Předměty v brašnách']={703, 704}, ['Místo']={705}} end
            orb.scripts.OnClick(orb, 'LeftButton')
            assert(#M.groups==1 and M.groups[1].key=='items' and M.groups[1].title=='Předměty v brašnách')
            assert(#M.groups[1].items==1 and M.groups[1].items[1]==703)
            orb.scripts.OnClick(orb, 'LeftButton')

            -- „Označit jako nepřehranou“ v kronice: legenda je zase nová a knížka ji nabídne
            K.MarkLegendUnplayed(51367)
            assert(char().unreadLegends[51367] and not K.LegendPlayed(51367))
            orb.scripts.OnClick(orb, 'LeftButton'); assert(Row(51367))
            orb.scripts.OnClick(orb, 'LeftButton')
            -- dřívější „přehrané“ (zapsané už při zařazení do přehrávače) se jednou vrátí mezi nové
            char().playedHeard, char().playedLegends = nil, {[701]=1}
            char().unreadLegends[701] = nil
            K.SyncLegends()
            assert(char().unreadLegends[701] and not K.LegendPlayed(701) and char().playedHeard)
            K.MarkLegendPlayed(701)
            K.SyncLegends()
            assert(K.LegendPlayed(701) and not char().unreadLegends[701], 'Jen jednou')

            -- strana nabídky podle nastavení: vpravo (výchozí), vlevo, podle místa
            orb.scripts.OnClick(orb, 'LeftButton')
            assert(M.frame.point[1]=='TOPLEFT' and M.frame.point[2]==orb and M.frame.point[3]=='TOPRIGHT')
            orb.scripts.OnClick(orb, 'LeftButton')
            K.SetOpt('storyMenuSide', 'left')
            orb.scripts.OnClick(orb, 'LeftButton')
            assert(M.frame.point[1]=='TOPRIGHT' and M.frame.point[3]=='TOPLEFT')
            orb.scripts.OnClick(orb, 'LeftButton')
            K.SetOpt('storyMenuSide', 'auto')
            function orb:GetCenter() return 300, 500 end
            orb.scripts.OnClick(orb, 'LeftButton'); assert(M.frame.point[1]=='TOPLEFT')
            orb.scripts.OnClick(orb, 'LeftButton')
            function orb:GetCenter() return 1800, 500 end
            orb.scripts.OnClick(orb, 'LeftButton'); assert(M.frame.point[1]=='TOPRIGHT')
            orb.scripts.OnClick(orb, 'LeftButton')

            -- pravé tlačítko knížky vždy otevře kroniku (a zavře nabídku)
            orb.scripts.OnClick(orb, 'LeftButton'); assert(M.frame.shown)
            orb.scripts.OnClick(orb, 'RightButton')
            assert(not M.frame.shown and opened.legends and opened.available)

            -- druhý klik na knížku nabídku zavře
            orb.scripts.OnClick(orb, 'LeftButton'); orb.scripts.OnClick(orb, 'LeftButton')
            assert(not M.frame.shown)
        ''')

    def test_story_book_menu_works_with_a_gamepad_and_without_stories(self):
        self.lua.execute('''
            local data = WowfCZ_KronikaData.legends
            data[701] = {'Wrenix the Wretched', {'English text.'}, {}, {}, {}, {9019}, {}, 'Wrenix', '', 0, 1, 0,
                {'source', 'license'}, {9019}, 'enUS'}
            npcGuid = 'Creature-0-1-2-3-9019-0000'
            GossipFrame = widget('Frame')
            local opened
            K.Open = function(args) opened = args; if args.legend then K.MarkRead(args) end end
            K.LegendClips = function(id) return id==51367 and {'l51367-part1'} or {} end
            K.ReadClips = function() return false, 'Dabing je vypnutý v nastavení WoWF.cz.' end
            K.LegendNpc() -- rozhovor uloží příběhy postavy jako nové
            K.RefreshNpcStories()
            local M = K.StoryMenu
            local function Shown(text)
                for _, label in ipairs(M.labels) do
                    if label.shown and label.text:find(text, 1, true) then return label end
                end
            end

            -- zkratkou (i tlačítkem ovladače) otevřená nabídka má výběr rovnou na první položce
            K.ToggleStoryMenu('binding')
            assert(M.frame.shown and M.selected==1 and M.active[1].light.shown)
            local english
            for _, row in ipairs(M.active) do if row.id==701 then english = row end end
            assert(english and english.tag.text=='anglicky')
            assert(Shown('Pravým tlačítkem'))
            -- jiná tlačítka ovladače nabídka propouští hře
            assert(M.HandlePad('PADLSHOULDER')==false and M.selected==1)
            -- D-pad jde dokola; nápověda tlačítek ovladače jen v gamepad režimu hry, ne po pouhém stisku
            assert(M.HandlePad('PADDUP') and M.selected==#M.active and M.active[#M.active].action=='journal')
            assert(Shown('Pravým tlačítkem') and not Shown('B zavřít'))
            assert(M.HandlePad('PADDDOWN') and M.selected==1)
            while M.active[M.selected].id ~= 701 do M.HandlePad('PADDDOWN') end
            -- X: jen otevřít v kronice
            M.HandlePad('PAD3')
            assert(not M.frame.shown and opened.legend==701 and not K.LegendPlayed(701))
            -- A: přehrát; dabing vypnutý -> řekne proč a otevře příběh v kronice
            opened = nil
            said = {}
            K.ToggleStoryMenu('binding')
            while M.active[M.selected].id ~= 51367 do M.HandlePad('PADDDOWN') end
            M.HandlePad('PAD1')
            assert(opened.legend==51367 and not char().unreadLegends[51367] and not K.LegendPlayed(51367))
            assert(said[#said]:find('Dabing je vypnutý',1,true) and said[#said]:find('otevírám v kronice',1,true))
            -- B zavře, Y otevře kroniku
            K.ToggleStoryMenu('binding'); M.HandlePad('PAD2'); assert(not M.frame.shown)
            opened = nil
            K.ToggleStoryMenu('binding'); M.HandlePad('PAD4')
            assert(not M.frame.shown and opened.legends)

            -- zapnutý ovladač v klientu (GamePadEnable) bez gamepad režimu: žádné rady pro ovladač
            function GetCVar(name) if name=='GamePadEnable' then return '1' end end
            assert(K.StoryMenuBindingHint()==nil)
            K.ToggleStoryMenu('orb')
            -- (všechno už přečtené: prázdná nabídka bez rady k položkám)
            assert(#M.groups==0 and not M.selected and not Shown('Pravým tlačítkem') and not Shown('B zavřít'))
            K.HideStoryMenu()
            -- gamepad režim hry: nápověda tlačítek a výběr na první položce i po kliknutí na knížku
            function GetCVar(name) if name=='InputDeviceInterfaceStyle' then return '1' end end
            local hint = K.StoryMenuBindingHint()
            assert(hint:find('Key Bindings',1,true) and not hint:find('\\226\\134\\146',1,true), 'Bez šipky - font ji nemá')
            K.ToggleStoryMenu('orb')
            assert(M.selected==1 and Shown('A vybrat · B zavřít') and not Shown('Pravým tlačítkem'))
            M.HandlePad('PAD2')
            GetCVar = nil

            -- bez postavy a bez nových legend: jen vysvětlení a cesta do kroniky
            npcGuid = nil; GossipFrame = nil
            K.MarkAllRead()
            K.ToggleStoryMenu('orb')
            assert(#M.groups==0 and #M.active==1 and M.active[1].action=='journal')
            assert(Shown('Teď tu není nic nového k poslechu.'))
        ''')

    def test_story_book_can_be_hidden_in_settings_and_menu_still_opens(self):
        self.lua.execute('''
            npcGuid = 'Creature-0-1-2-3-9019-0000'
            GossipFrame = widget('Frame')
            K.LegendNpc()
            K.RefreshNpcStories()
            local orb, M = WowfCZ_KronikaNpcOrb, K.StoryMenu
            assert(K.Opt('storyOrb') and orb.shown)
            K.ToggleStoryMenu('orb'); assert(M.frame.shown)
            -- vypnutí v nastavení knížku hned schová, bez /reload (nabídku ve hře zavře její OnHide)
            K.SetOpt('storyOrb', false)
            assert(not orb.shown)
            orb.scripts.OnHide(orb); assert(not M.frame.shown)
            fire('PLAYER_TARGET_CHANGED'); runTimers(); assert(not orb.shown)
            -- nabídka jde dál otevřít zkratkou nebo /kronika pribehy, uprostřed obrazovky
            K.ToggleStoryMenu('binding')
            assert(M.frame.shown and M.frame.point[1]=='CENTER' and #M.groups==1)
            K.HideStoryMenu()
            SlashCmdList.WOWFKRONIKA('pribehy'); assert(M.frame.shown)
            K.HideStoryMenu()
            K.SetOpt('storyOrb', true)
            assert(orb.shown)
        ''')

    def test_npc_orb_keeps_its_position_and_selects_the_current_story(self):
        self.lua.execute('''
            WowfCZ_KronikaData.legends[701] = {'Gornek', {'Český text.'}, {}, {}, {}, {}, {}, 'Gornek', '', 0, 1, 0,
                {'source', 'license'}, {9001}}
            local guid, target = 'Creature-0-1-2-3-9001-0000', nil
            function UnitGUID(unit) if unit=='target' then return target end end
            local width, height, now = 2000, 1200, 1000
            function UIParent:GetWidth() return width end
            function UIParent:GetHeight() return height end
            function UIParent:GetLeft() return 0 end
            function UIParent:GetBottom() return 0 end
            function GetTime() return now end
            local opened, localized
            K.Open=function(args) opened=args; if args.legend then K.MarkRead(args) end end
            K.LegendClips=function() return {} end
            K.ReadClips=function() return false end
            K.CzechTooltipFont=function() localized=true end
            local makeFrame=CreateFrame
            CreateFrame=function(kind, name, ...)
                local frame=makeFrame(kind, name, ...)
                if name=='WowfCZ_KronikaNpcOrb' then
                    function frame:CreateTexture()
                        local texture=widget('Texture')
                        function texture:SetDesaturated(value) self.desaturated=value end
                        function texture:CreateAnimationGroup()
                            local pulse=widget('AnimationGroup')
                            function pulse:CreateAnimation() return widget('Animation') end
                            function pulse:IsPlaying() return self.playing end
                            function pulse:Play() self.playing=true end
                            function pulse:Stop() self.playing=false end
                            return pulse
                        end
                        return texture
                    end
                end
                return frame
            end
            K.RefreshNpcStories()
            local orb = WowfCZ_KronikaNpcOrb
            assert(orb.shown and orb.alpha<=.3 and orb.point[4]==1580 and orb.point[5]==636)
            assert(orb.core.desaturated and not orb.glow.shown and not orb.pulse:IsPlaying())
            assert(orb.core.texture:find('npc_story_book.tga',1,true))
            local idleSize=orb.core.width
            orb.scripts.OnEnter(orb)
            assert(orb.alpha>.3 and orb.alpha<.6 and not orb.glow.shown and not orb.pulse:IsPlaying())
            orb.scripts.OnLeave(orb)
            assert(orb.alpha<=.3)
            orb.scripts.OnClick(orb, 'RightButton'); assert(opened.legends and opened.available)
            opened=nil
            orb.scripts.OnClick(orb, 'LeftButton'); assert(K.StoryMenu.frame.shown and not opened)
            orb.scripts.OnClick(orb, 'LeftButton'); assert(not K.StoryMenu.frame.shown)
            target=guid; fire('PLAYER_TARGET_CHANGED'); runTimers()
            assert(orb.shown and orb.alpha==1 and orb.point[4]==1580)
            assert(not orb.core.desaturated and orb.core.width>idleSize and orb.glow.shown and orb.pulse:IsPlaying())
            orb.scripts.OnEnter(orb)
            assert(localized and GameTooltip.shown and GameTooltip.text=='Knížka příběhů')
            function orb:GetCenter() return 900, 480 end
            orb.scripts.OnDragStart(orb); assert(orb.dragging)
            orb.scripts.OnDragStop(orb); orb.scripts.OnClick(orb, 'LeftButton')
            assert(not opened and not K.StoryMenu.frame.shown and WowfCZ_KronikaDB.opts.npcOrbPosition[1]==.45)
            width, height = 1600, 1000
            fire('DISPLAY_SIZE_CHANGED')
            assert(orb.point[4]==720 and orb.point[5]==400)
            now=1001; orb.scripts.OnClick(orb, 'LeftButton')
            local story=K.StoryMenu.active[1]
            assert(story.action=='story' and story.id==701 and story.tag.text=='číst')
            story.scripts.OnClick(story, 'LeftButton'); assert(opened.legend==701)
            orb.scripts.OnLeave(orb)
            target=nil; fire('PLAYER_TARGET_CHANGED'); runTimers()
            assert(orb.shown and orb.alpha<=.3 and orb.point[4]==720)
            assert(orb.core.width==idleSize and not orb.glow.shown and not orb.pulse:IsPlaying())
            fire('CINEMATIC_START'); assert(not orb.shown)
            fire('CINEMATIC_STOP'); runTimers(); assert(orb.shown and orb.point[4]==720)
        ''')

    def test_selecting_a_character_discovers_its_public_story(self):
        self.lua.execute('''
            local D = WowfCZ_KronikaData
            D.legends[443018] = {'Darkspear na cestě domů', {'Text.'}, {}, {}, {}, {268048}, {}, 'Darkspear tribe', '', 39}
            D.legends[50502] = {'Pád ostrovů Darkspear', {'Text.'}, {}, {}, {}, {268048}, {}, 'Darkspear Islands', '', 39}
            D.loreForever = {
                entries = {[701]={'Postava', {'English text.'}, {}, {}, {}, {}, {}, 'Postava', '', 0, 0, 0, {}, {}, 'enUS'}},
                notes = {[701]='npc'}, npc = {[9019]=701},
            }
            local target, npc, now
            function time() return now end
            function UnitGUID(unit) return unit=='target' and target or unit=='npc' and npc or nil end
            playerLevel = 12
            now = 123
            target = 'Creature-0-1-2-3-268048-0000'
            fire('PLAYER_TARGET_CHANGED'); runTimers()
            assert(char().legends[443018]==123 and char().unreadLegends[443018])
            assert(not char().legends[50502] and not char().pendingLegends[50502])
            assert(K.CurrentNpcStories()[1]==443018)
            npc, now = target, 124
            fire('GOSSIP_SHOW'); runTimers()
            assert(char().legends[443018]==123)
            target = 'Creature-0-1-2-3-9019-0000'
            fire('PLAYER_TARGET_CHANGED'); runTimers()
            assert(char().legends[701]==124 and char().unreadLegends[701])
            assert(not char().legends[51367])
            npc = target
            fire('GOSSIP_SHOW'); runTimers()
            assert(char().legends[51367]==124 and char().unreadLegends[51367])
        ''')

    def test_selecting_a_kolkar_offers_the_clan_story_once(self):
        self.lua.execute('''
            local D = WowfCZ_KronikaData
            local kolkar, original = 78819, 1282736750
            D.legends[kolkar] = {'Rudí kentauři klanu Kolkar', {'Český text.'}, {}, {}, {}, {3389}, {},
                'Kolkar clan', '', 14}
            D.loreForever = {entries={[original]={'Kolkar clan', {'English text.'}, {}, {}, {}, {}, {},
                'Kolkar clan', '', 0, 0, 0, {}, {}, 'enUS'}}, notes={[original]='topic'},
                map={}, zones={}, places={}, dungeons={}, item={}}
            local target, name, now
            function time() return now end
            function UnitGUID(unit) if unit=='target' then return target end end
            local unitName = UnitName
            function UnitName(unit) if unit=='target' then return name else return unitName(unit) end end
            K.LegendClips = function() return {} end
            playerLevel = 12

            target, name, now = 'Creature-0-1-2-3-3274-0000', 'The Kolkarish Stranger', 123
            fire('PLAYER_TARGET_CHANGED'); runTimers()
            local button = WowfCZ_KronikaNpcOrb
            assert(button.alpha<1 and not K.LegendUnlocked(kolkar))

            name = 'Kolkar Pack Runner'
            fire('PLAYER_TARGET_CHANGED'); runTimers()
            assert(button.alpha==1 and K.CurrentNpcStories()[1]==kolkar)
            assert(char().legends[kolkar]==123 and char().unreadLegends[kolkar] and not K.LegendUnlocked(original))
            button.scripts.OnClick(button, 'LeftButton')
            local story = K.StoryMenu.active[1]
            assert(story.id==kolkar)
            story.scripts.OnClick(story, 'LeftButton')
            assert(K.Book.legend==kolkar and K.Book.legendCategory=='topic' and not char().unreadLegends[kolkar])
            K.SyncLegends()
            assert(char().legends[kolkar]==123)

            target, name, now = 'Creature-0-1-2-3-3275-0000', 'Kolkar Marauder', 124
            fire('PLAYER_TARGET_CHANGED'); runTimers()
            assert(#K.CurrentNpcStories()==0 and char().legends[kolkar]==123 and not char().unreadLegends[kolkar])
            D.legends[kolkar] = nil
            assert(K.NpcStoriesHere()[1]==original) -- originál, dokud česká verze chybí (nový až po uložení)
        ''')

    def test_npc_related_legends_respect_level_but_direct_stories_open_immediately(self):
        self.lua.execute('''
            local legends = WowfCZ_KronikaData.legends
            local ragnaros = 554214
            legends[ragnaros] = {'Ragnaros', {'Text.'}, {}, {}, {}, {3934}, {}, 'Ragnaros', '', 50}
            legends[701] = {'Hostinský', {'Text.'}, {}, {}, {}, {}, {}, 'Innkeeper', '', 40, 0, 0, {}, {3934}}
            local target, npc
            function UnitGUID(unit) return unit=='target' and target or unit=='npc' and npc or nil end
            playerLevel = 14
            K.LegendUnlocked(ragnaros)
            local c = char()
            c.legendAt, c.triviaAt = time(), time()
            target = 'Creature-0-1-2-3-3934-0000'
            fire('PLAYER_TARGET_CHANGED')
            assert(not c.legends[ragnaros] and not c.pendingLegends[ragnaros])
            assert(c.legends[701] and c.unreadLegends[701])
            npc = target
            fire('GOSSIP_SHOW')
            local stories = K.NpcStories(3934, true, 'npc')
            assert(#stories==1 and stories[1]==701 and not c.legends[ragnaros])
            playerLevel = 50
            fire('GOSSIP_SHOW')
            assert(c.legends[ragnaros] and c.unreadLegends[ragnaros])
        ''')

    def test_sync_repairs_saved_overlevel_npc_mentions_and_preserves_direct_discoveries(self):
        self.lua.execute('''
            local D = WowfCZ_KronikaData
            D.legends[51367][10] = 50
            D.legends[600][10] = 50 -- vazba na konkrétní místo
            for id=701,705 do
                D.legends[id] = {'L'..id, {'Text.'}, {}, {}, {}, {3934}, {}, 'Legend '..id, '', 50}
            end
            D.legends[701][14] = {3934} -- příběh přímo o NPC
            D.legends[443018] = {'Darkspear', {'Text.'}, {}, {}, {}, {268048}, {}, 'Darkspear', '', 50}
            D.loreForever = {entries={}, notes={[704]='npc'}, npc={[3934]=702}, npcNames={['barrens\\tinnkeeper']=703}}
            D.legends[705][10] = 10
            playerLevel = 14
            local c = char()
            c.legendRules = 2
            c.quests[10] = {chk=true}
            c.legends = {[51367]=123, [600]=123, [701]=123, [702]=123, [703]=123, [704]=123, [705]=123, [443018]=123}
            c.unreadLegends = {[51367]=true, [701]=true}
            c.pendingLegends = {[51367]=124}
            K.SyncLegends()
            assert(not c.legends[51367] and not c.unreadLegends[51367] and not c.pendingLegends[51367])
            for _,id in ipairs({600,701,702,703,704,705,443018}) do assert(c.legends[id]==123) end
            assert(c.quests[10].chk and c.unreadLegends[701] and #said==0)
            playerLevel = 50
            K.SyncLegends()
            assert(c.legends[51367] and not c.unreadLegends[51367])
        ''')

    def test_lore_context_reuses_existing_content_and_only_offers_possessed_items(self):
        self.lua.execute('''
            local D = WowfCZ_KronikaData
            local function source(title)
                return {title, {'Background.'}, {}, {}, {}, {}, {}, title, '', 0, 0, 0,
                    {'source', 'license'}, {}, 'enUS'}
            end
            D.loreForever = {
                entries={[701]=source('Quest'),[702]=source('Item'),[703]=source('Zone'),[704]=source('Npc')},
                notes={[702]='item',[703]='zone',[704]='npc'},
                npc={[17]=704,[18]=51367}, map={[1411]='durotar'}, zones={}, dungeons={}, topics={},
                places={['durotar\\t']=703}, quest={[10]=701,[20]=701,[30]=701}, item={[100]=702}
            }
            C_QuestLog={GetNumQuestLogEntries=function() return 2 end,
                GetInfo=function(i) return {questID=i==1 and 10 or 20} end}
            local getSummary=K.Summary
            K.Summary=function(id) return id==10 and 'Existující příběh' or nil end
            local owned=0
            C_Item={GetItemCount=function() return owned end}
            local ctx=K.LoreContext()
            assert(not ctx['Přijaté úkoly'] and not ctx['Předměty v brašnách'])
            assert(not ctx['Místo']) -- existující český úvod Durotaru
            owned=1; assert(K.LoreContext()['Předměty v brašnách'][1]==702)
            K.SaveWorldNote(702)
            assert(K.LegendEntries()[1].id==702 and K.LegendCategory(702)=='item')
            K.ResetLegends()
            assert(K.LegendEntries()[1].id==702 and K.LegendEntries()[1].unread)
            assert(K.NpcStories(17,false)[1]==704 and #K.LegendClips(704)==0)
            assert(K.NpcStories(18,false)[1]==51367) -- podklad NPC odkazuje na existující českou legendu
            K.Summary=getSummary; K.QuestAccepted(10)
            assert(K.NpcStories(18,false)[1]==51367 and K.UnreadLegends()==2)
        ''')

    def test_unlock_by_quest_npc_place_and_read_in_book(self):
        self.lua.execute('''
            assert(K.UnreadCount()==0)
            K.QuestAccepted(10)
            assert(char().legends[51367]==123 and char().unreadLegends[51367])
            assert(said[#said]:find('War of the Three Hammers',1,true)) -- v oznámení původní název
            local notice=WowfCZ_KronikaAlert -- upozornění nahoře (dřív malé oznámení)
            assert(notice and notice.shown and notice.name.text:find('War of the Three Hammers',1,true))
            local count=#said
            K.QuestAccepted(10); npcGuid='Creature-0-1-2-3-9019-0000'; K.LegendNpc()
            assert(#said==count) -- už odemčená
            assert(K.UnreadLegends()==1 and K.UnreadCount()==2) -- legenda a úvod přijatého questu
            -- místo uvnitř lokace podle názvu podoblasti
            subzone='Thorium Point'
            K.CheckLegendPlace()
            assert(char().legends[600] and char().unreadLegends[600])
            -- legenda se automaticky nečte, z deníku ano
            assert(not K.CanRead('l51367-part1') and K.CanRead('l51367-part1',true))
            local B=K.Book
            K.Open({legend=51367})
            local f=B.frame
            assert(B.legends and not B.library)
            -- otevřená legenda má český název, původní je v podtitulu
            assert(f.heading.text=='Válka tří kladiv' and B.sections[1].title.text=='I.'
                and B.sections[4].body.text=='Čtvrtá část.' and f.meta.text:find('War of the Three Hammers',1,true))
            assert(f.foot.text=='Warcraft Wiki')
            assert(f.play.shown and #f.play.clips==4 and f.play.clips[2]=='l51367-part2')
            assert(not char().unreadLegends[51367] and K.UnreadLegends()==1)
            assert(f.libraryTabs[3].height==82 and f.libraryTabs[1].height==68)
            assert(not f.filters[1].shown)
            assert(B.rows[1].record.label=='Nepřečtené' and B.rows[2].record.label=='Thaurissan')
            assert(B.rows[3].record.label=='Přečtené' and B.rows[4].record.label=='War of the Three Hammers')
            assert(not B.rows[2].unread.shown)
            B.query='hammers'; B.FillList(); assert(B.rows[2].record.legend==51367 and not B.rows[3].shown)
            B.query='kladiv'; B.FillList(); assert(B.rows[2].record.legend==51367) -- hledá i v českém
            B.query=''
            -- abecedně: písmena jako lokace, zavřená, kliknutím se rozbalí; volba se pamatuje
            assert(f.legendSort[1].shown and f.legendSort[2].shown)
            f.legendSort[2].scripts.OnClick()
            assert(WowfCZ_KronikaDB.opts.legendSort=='alpha')
            assert(B.rows[2].record.letter=='T' and B.rows[4].record.letter=='W' and not (B.rows[5] and B.rows[5].shown))
            B.rows[4].scripts.OnClick()
            assert(B.rows[5].record.legend==51367)
            B.query='thaur'; B.FillList() -- při hledání je všechno rozbalené
            assert(B.rows[2].record.letter=='T' and B.rows[3].record.legend==600 and not B.rows[4].shown)
            B.query=''
            f.legendSort[1].scripts.OnClick()
            assert(B.rows[2].record.legend==600 and not f.filters[1].shown)
            f.libraryTabs[1].scripts.OnClick()
            assert(not B.legends and f.filters[1].shown)
            f.libraryTabs[3].scripts.OnClick()
            assert(B.legends and f.stats.text=='Příběhy světa: 2 · legendy 2 z 2', f.stats.text)
            K.MarkAllRead()
            assert(K.UnreadCount()==0)
        ''')

    def test_character_biographies_use_the_people_category_with_older_data(self):
        self.lua.execute('''
            local D=WowfCZ_KronikaData
            D.loreForever={kinds={[513269]='topic',[84591]='topic',[116428]='topic',[702]='topic'}}
            for id, title in pairs({
                [298380]='Sergra Darkthorn', [175515]='Remulos', [513269]='Cenarius', [84591]='Elune',
                [116428]='Innkeeper', [701]='Tauren', [702]='A character with an NPC subject',
            }) do
                D.legends[id]={'Český název', {'Text.'}, {}, {}, {}, {3338}, {}, title}
            end
            D.legends[702][14]={3338}
            for _,id in ipairs({298380,175515,513269,84591,702}) do
                assert(K.LegendCategory(id)=='npc', D.legends[id][8])
            end
            assert(K.LegendCategory(116428)=='topic' and K.LegendCategory(701)=='topic')
        ''')

    def test_one_legend_tab_filters_saved_and_contextual_entries(self):
        self.lua.execute('''
            local D=WowfCZ_KronikaData
            local function source(title, ...)
                return {title, {'English text.'}, {}, {}, {}, {}, {}, title, '', 0, 0, 0,
                    {'source', 'license', ...}, {}, 'enUS'}
            end
            D.loreForever={entries={[702]=source('Old ring', 'Wowpedia: Old ring'),
                    [704]=source('Gornek', 'Wowpedia: Valley of Trials', 'Gornek'),
                    [705]=source('Dark Riders', 'Dark Riders')},
                notes={[702]='item',[704]='npc',[705]='topic'}, kinds={[702]='item',[704]='npc',[705]='topic'},
                item={[100]=702}, npc={[17]=704}, map={}, zones={}, dungeons={}, places={}, topics={705}}
            local owned=0
            C_Item={GetItemCount=function() return owned end}
            K.QuestAccepted(10)
            K.Open({legend=51367})
            local B=K.Book
            local f=B.frame
            assert(#f.libraryTabs==5 and B.legends and B.legendCategory=='topic') -- Příběhy, Knihy, Legendy, Dějiny, Svátky
            assert(B.rows[1].record.label=='Přečtené' and B.rows[2].record.legend==51367)
            assert(not K.LegendUnlocked(705) and not (B.rows[3] and B.rows[3].shown))
            f.search:SetText('Dark Riders')
            assert(not B.rows[1].shown)
            f.search:SetText('')
            f.legendCategories[2].scripts.OnClick()
            assert(B.legendCategory=='item' and not B.rows[1].shown)
            owned=1; K.OnWorldContextChanged()
            assert(B.rows[1].record.label=='Nepřečtené' and B.rows[2].record.legend==702)
            owned=0 -- od posledního vykreslení hráč předmět ztratil
            B.rows[2].scripts.OnClick()
            assert(not K.LegendUnlocked(702) and not B.rows[2].shown)
            owned=1; K.OnWorldContextChanged()
            B.rows[2].scripts.OnClick()
            assert(K.LegendUnlocked(702) and f.heading.text=='Old ring')
            assert(f.meta.text=='Původní anglický text' and f.foot.text=='')
            assert(B.rows[1].record.label=='Přečtené' and not char().unreadLegends[702])
            owned=0; K.OnWorldContextChanged()
            assert(B.rows[2].record.legend==702 and not B.rows[2].record.available)
            npcGuid='Creature-0-1-2-3-17-0000'
            K.LegendNpc()
            f.legendCategories[1].scripts.OnClick()
            assert(B.legendCategory=='npc' and not B.legend and char().unreadLegends[704])
            assert(B.rows[1].record.label=='Nepřečtené' and B.rows[2].record.legend==704)
            assert(not B.rows[2].unread.shown)
            B.rows[2].scripts.OnClick()
            assert(B.legends and B.legendCategory=='npc' and f.heading.text=='Gornek')
            assert(B.rows[1].record.label=='Přečtené' and B.rows[2].record.legend==704 and #K.LegendEntries()==3)
            assert(not char().unreadLegends[704])
            assert(f.meta.text=='Původní anglický text' and f.foot.text=='Warcraft Wiki')
            D.legends[704]={'Gornek', {'Český text.'}, {}, {}, {}, {}, {}, 'Gornek', '', 0, 0, 0,
                {'source', 'license', 'Gornek'}, {}}
            B.ShowLegend()
            assert(f.meta.text:find('České vyprávění',1,true)==1 and f.foot.text=='Warcraft Wiki')
            assert(not f.meta.text:find('Lore Forever',1,true))
        ''')

    def test_places_list_heard_subzones_and_dungeons(self):
        self.lua.execute('''
            local D=WowfCZ_KronikaData
            D.loreForever={entries={}, notes={}, kinds={}, item={}, npc={}, map={}, zones={}, dungeons={}, places={}, topics={}}
            D.subzoneIntros[100389]={0,'','Ragefire Chasm','Úvod dungeonu'}
            D.subzoneIntros[400]={1411,'Razor Hill','Razor Hill',''} -- bez úvodu: mezi místa nepatří
            K.QuestAccepted(10) -- jedna legenda (Příběhy světa)
            K.Open({legends=true})
            local B=K.Book
            local f=B.frame
            f.legendCategories[3].scripts.OnClick()
            assert(B.legendCategory=='place' and not B.rows[1].shown and f.empty.shown)
            assert(f.empty.text:find('úvod podoblasti nebo dungeonu',1,true))
            assert(f.stats.text=='Místa: 0 · celkem odemčeno 1', f.stats.text)
            -- slyšené úvody: dungeon později, podoblast dřív (ta ještě nepřečtená), místo bez úvodu ne
            char().subzones={[363]=500,[100389]=700,[400]=800}
            char().unreadSubzones={[363]=true}
            B.FillList()
            assert(B.rows[1].record.label=='Nepřečtené' and B.rows[2].record.place==363 and B.rows[2].unread.shown)
            assert(B.rows[2].zoneMeta.text=='Durotar' and B.rows[2].label.text=='Údolí zkoušek')
            assert(B.rows[3].record.label=='Přečtené' and B.rows[4].record.place==100389)
            assert(B.rows[4].zoneMeta.text=='Dungeon' and not (B.rows[5] and B.rows[5].shown))
            assert(f.stats.text=='Místa: 2 · celkem odemčeno 3', f.stats.text)
            -- výchozí výběr: naposledy slyšené přečtené místo
            B.PickDefaults(); B.ShowChapter()
            assert(B.place==100389 and f.kicker.text=='Dungeony Azerothu' and f.heading.text=='Ragefire Chasm')
            assert(f.meta.text=='Dungeon' and B.sections[1].body.text=='Úvod dungeonu')
            assert(f.play.shown and f.play.clips[1]=='a100389-intro')
            B.rows[2].scripts.OnClick()
            assert(B.place==363 and not B.legend and f.kicker.text=='Místa Azerothu' and f.heading.text=='Údolí zkoušek')
            assert(f.meta.text=='Durotar' and B.sections[1].title.text=='O místě' and B.sections[1].body.text=='Úvod podoblasti')
            assert(not char().unreadSubzones[363] and B.rows[1].record.label=='Přečtené')
            -- hledá v názvu i lokaci
            f.search:SetText('durotar')
            assert(B.rows[2].record.place==363 and not B.rows[3].shown)
            f.search:SetText('')
            -- jiná kategorie: místo se odvybere (nepřečtená legenda se sama nevybere)
            f.legendCategories[4].scripts.OnClick()
            assert(not B.place and not B.legend and f.kicker.text=='Legendy Azerothu')
            assert(f.stats.text=='Příběhy světa: 1 · celkem odemčeno 3', f.stats.text)
        ''')

    def test_zone_alone_unlocks_nothing_and_legends_come_one_at_a_time(self):
        self.lua.execute('''
            now=1000
            function time() return now end
            -- Darkspear je důležitější (důležitost 3) - z questu, který zmiňuje obě, přijde první
            WowfCZ_KronikaData.legends[700]={'Darkspear',{'Text.'},{1411},{},{10},{},{},'Darkspear tribe','',0,3}
            subzone=''
            K.CheckLegendPlace() -- hráč je v Durotaru (1411), ale samotná lokace legendy neodemyká
            assert(next(char().legends or {})==nil)
            K.QuestAccepted(10) -- quest zmiňuje dvě legendy naráz: jedna hned, druhá počká
            assert(char().legends[700] and not char().legends[51367] and char().pendingLegends[51367])
            assert(#said==1 and said[1]:find('nová legenda v kronice',1,true) and said[1]:find('Darkspear tribe',1,true))
            -- upozornění nahoře: kliknutím otevře legendu v kronice
            local notice=WowfCZ_KronikaAlert
            assert(notice.shown and notice.title.text=='Nová legenda v kronice' and notice.name.text:find('Darkspear tribe',1,true))
            notice.scripts.OnClick(notice)
            assert(K.Book.legends and K.Book.legend==700 and not notice.shown)
            -- další zážitek před uplynutím odstupu nic nepřidá, po něm přijde legenda z fronty
            now=1200; K.CheckZone()
            assert(not char().legends[51367] and #said==1)
            now=1301; K.CheckZone()
            assert(char().legends[51367]==1301 and char().unreadLegends[51367] and not char().pendingLegends[51367])
            assert(#said==2 and said[2]:find('War of the Three Hammers',1,true))
            -- místo, o kterém legenda je, nečeká na odstup
            subzone='Thorium Point'; now=1302; K.CheckZone()
            assert(char().legends[600]==1302)
        ''')

    def test_history_chapters_open_with_their_legends(self):
        self.lua.execute('''
            WowfCZ_KronikaData.history={
                [1]={'Velká temnota',{'Na počátku.','Titáni.','Řád.','Konec.'},{},'art-1'},
                [2]={'Válka tří kladiv',{'A.','B.','C.','D.'},{51367},''}}
            assert(K.HistoryOpen(1) and not K.HistoryOpen(2))
            local B=K.Book
            K.Open({legends=true})
            local f=B.frame
            assert(not B.rows[1] or not B.rows[1].shown) -- v Legendách dějiny nejsou (žádná legenda ještě není)
            f.libraryTabs[4].scripts.OnClick() -- Dějiny mají vlastní záložku
            assert(B.dejiny and not B.legends and f.libraryTabs[4].height==82)
            assert(B.rows[1].record.history==1 and B.rows[2].record.locked)
            assert(B.rows[2].record.label=='2. Zatím neodkryto') -- název neodkryté kapitoly se neprozradí
            assert(f.stats.text=='1 odkrytých kapitol z 2')
            B.rows[2].scripts.OnClick()
            assert(f.heading.text=='Zatím neodkryto' and f.meta.text:find('War of the Three Hammers',1,true))
            assert(not f.play.shown)
            B.rows[1].scripts.OnClick()
            assert(f.heading.text=='Velká temnota' and f.illustration.shown and f.illustration.texture=='art-1')
            assert(B.sections[1].title.text=='I.' and f.play.clips[1]=='h1-part1' and #f.play.clips==4)
            assert(char().historyRead[1] and not K.CanRead('h1-part1') and K.CanRead('h1-part1',true))
            -- legenda odkryje kapitolu a ohlásí ji v chatu
            K.QuestAccepted(10)
            assert(K.HistoryOpen(2))
            local seen=false
            for _,m in ipairs(said) do if m:find('odkryla kapitola',1,true) then seen=true end end
            assert(seen)
            K.Open({history=2})
            assert(B.dejiny and f.heading.text=='Válka tří kladiv' and not f.illustration.shown)
        ''')

    def test_generic_texts_and_legends_above_level_unlock_nothing(self):
        self.lua.execute('''
            -- hostinský zmiňuje pět legend: obecný text, neodemkne žádnou
            for id=801,805 do WowfCZ_KronikaData.legends[id]={'L'..id,{'Text.'},{},{},{},{6740},{},'Legend '..id} end
            npcGuid='Creature-0-1-2-3-6740-0000'; K.LegendNpc()
            assert(next(char().legends or {})==nil and next(char().pendingLegends or {})==nil and #said==0)
            -- legenda pro level 50 se postavě na levelu 12 neodkryje ani nezařadí do fronty
            WowfCZ_KronikaData.legends[51367][10]=50
            playerLevel=12
            K.QuestAccepted(10)
            assert(not char().legends[51367] and not char().pendingLegends[51367] and #said==0)
            playerLevel=50
            K.QuestAccepted(10)
            assert(char().legends[51367])
        ''')

    def test_queue_keeps_only_the_most_important_legends(self):
        self.lua.execute('''
            now=1000
            function time() return now end
            local quest=20
            for id=901,912 do
                WowfCZ_KronikaData.legends[id]={'L'..id,{'Text.'},{},{},{quest},{},{},'Legend '..id,'',0,id==912 and 3 or 1}
                if id%3==0 then quest=quest+1 end
            end
            for q=20,24 do K.QuestAccepted(q) end
            local n=0
            for _ in pairs(char().pendingLegends) do n=n+1 end
            -- fronta drží nejvýš 5 legend: nejdůležitější (912) a nejstarší ID, ostatní vypadly
            assert(n==5 and char().pendingLegends[912] and not char().pendingLegends[906] and char().legends[901])
            now=2000; K.CheckZone()
            assert(char().legends[912]) -- nejdůležitější z fronty má přednost
        ''')

    def test_trivia_waits_behind_stories_and_comes_rarely(self):
        self.lua.execute('''
            now=1000
            function time() return now end
            -- zajímavost (12. pole) s nejvyšší důležitostí stejně dá přednost příběhu
            WowfCZ_KronikaData.legends[950]={'Pavouk',{'Text.'},{},{},{10,30},{},{},'Spider','',0,3,1}
            WowfCZ_KronikaData.legends[951]={'Mírokvět',{'Text.'},{},{},{31},{},{},'Peacebloom','',0,1,1}
            K.QuestAccepted(10)
            assert(char().legends[51367] and char().pendingLegends[950])
            now=1400; K.CheckZone()
            assert(char().legends[950] and char().triviaAt==1400) -- po odstupu přijde i zajímavost
            K.QuestAccepted(31)
            now=1800; K.CheckZone()
            assert(not char().legends[951] and char().pendingLegends[951]) -- další zajímavost čeká 20 minut
            now=2601; K.CheckZone()
            assert(char().legends[951])
        ''')

    def test_legends_unlocked_by_old_rules_are_recomputed_once(self):
        self.lua.execute('''
            char().quests[10]={old=true,chk=true}
            -- postava má legendy ze starých pravidel (Thaurissan z hostinského, žádné místo)
            char().legends={[51367]=50,[600]=60}; char().unreadLegends={[600]=true}
            K.SyncLegends() -- data ze starého exportu (bez levelu): nic se nepřepočítá
            assert(char().legends[600] and char().legendRules==nil)
            for _,l in pairs(WowfCZ_KronikaData.legends) do l[10]=0 end -- nový export
            K.SyncLegends()
            assert(char().legendRules==3 and char().legends[51367] and not char().legends[600])
            assert(next(char().unreadLegends)==nil and #said==0) -- potichu
            char().legends[600]=70
            K.SyncLegends() -- jen jednou
            assert(char().legends[600]==70)
            -- ručně: /kronika legendy reset
            SlashCmdList.WOWFKRONIKA('legendy reset')
            assert(char().legends[51367] and not char().legends[600])
            assert(said[#said]:find('bylo 2, zůstalo 1',1,true))
        ''')

    def test_silent_sync_for_earlier_adventures_and_books(self):
        self.lua.execute('''
            char().quests[10]={old=true,chk=true}
            WowfCZBooks={Entries=function() return {['5']={id=5,title='Tome',pages={}}} end}
            char().subzones={}
            K.SyncLegends()
            assert(char().legends[51367] and K.UnreadLegends()==0 and #said==0)
            assert(char().legends[600]==nil)
        ''')

    def test_reading_one_book_does_not_activate_a_different_book(self):
        self.lua.execute('''
            local data = WowfCZ_KronikaData.legends
            data[701] = {'Jiná kniha', {'Text.'}, {}, {}, {}, {}, {7}, 'Other book', '', 20}
            WowfCZBooks = {Entries=function() return {{id=5}, {id=7}} end}
            playerLevel = 14
            K.CheckLegendBooks(true)
            assert(K.LegendUnlocked(51367) and not K.LegendUnlocked(701))
            playerLevel = 20
            K.CheckLegendBooks(false, 5)
            assert(not K.LegendUnlocked(701))
            K.CheckLegendBooks(false, 7)
            assert(K.LegendUnlocked(701))
        ''')

    def test_places_unlock_stories_but_not_legacy_trivia_triggers(self):
        self.lua.execute('''
            local legends = WowfCZ_KronikaData.legends
            legends[600][10] = 50
            legends[701] = {'Zlato', {'Text.'}, {}, {1444}, {}, {}, {}, 'Gold', '', 1, 3, 1}
            playerLevel = 14
            K.UnlockLegends("areas", 1444, true)
            assert(K.LegendUnlocked(600) and not K.LegendUnlocked(701))
        ''')

    def test_quest_acceptance_respects_the_phase_in_exported_data(self):
        self.lua.execute('''
            local data = WowfCZ_KronikaData
            data.legends[701] = {'Začátek', {'Text.'}, {}, {}, {10}, {}, {}, 'Beginning', '', 0}
            data.legendQuestStarts = {[701]={10}}
            now=1000; function time() return now end
            K.QuestAccepted(10)
            assert(K.LegendUnlocked(701) and not K.LegendUnlocked(51367) and not char().pendingLegends[51367])
            now=1400
            K.Record(10)
            assert(K.LegendUnlocked(51367))
        ''')

    def test_legend_heard_by_another_character_is_written_quietly_and_not_offered(self):
        self.lua.execute('''
            WowfCZ_KronikaDB.chars['Forever-Jaina']={playedHeard=true, legends={[51367]=50, [600]=50},
                playedLegends={[51367]=60, [600]=60}}
            K.SetOpt('accountOnce',true)
            K.QuestAccepted(10)
            -- doposlouchala ji jiná postava: zapíše se bez oznámení a nezdrží další legendu
            assert(K.LegendUnlocked(51367) and #said==0 and not char().legendAt)
            assert(K.LegendPlayed(51367) and K.UnreadLegends()==0 and #K.FreshLegendList()==0)
            assert(K.LegendEntries()[1].id==51367 and not K.LegendEntries()[1].unread)
            subzone='Thorium Point' -- místo, o kterém legenda je: taky jen tichý zápis
            K.CheckLegendPlace()
            assert(K.LegendUnlocked(600) and #said==0)
            -- tady si ji hráč chce poslechnout znovu
            K.MarkLegendUnplayed(51367)
            assert(char().playedLegends[51367]==false and not K.LegendPlayed(51367))
            assert(K.UnreadLegends()==1 and #K.FreshLegendList()==1 and K.FreshLegendList()[1]==51367)
            -- bez volby platí zase jen to, co slyšela tahle postava
            K.SetOpt('accountOnce',false)
            assert(not K.LegendPlayed(600) and K.UnreadLegends()==2)
        ''')

    def test_demo_shows_legends_without_touching_progress(self):
        self.lua.execute('''
            K.SetOpt('testMode',true)
            assert(#K.LegendEntries()==2)
            K.QuestAccepted(10)
            K.SetOpt('testMode',false)
            assert(next(char().legends or {})==nil)
        ''')


if __name__ == '__main__':
    unittest.main()
