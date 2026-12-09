"""Behavior of the optional book layout against the real journal data API (Lua 5.1)."""
import unittest
from pathlib import Path
import test_addon_chronicle as chronicle
LuaRuntime = chronicle.LuaRuntime


@unittest.skipIf(LuaRuntime is None, 'requires lupa.lua51')
class AddonBookTests(unittest.TestCase):
    def setUp(self):
        chronicle.AddonChronicleTests.setUp(self)
        self.lua.execute('''
            local methods={}
            setmetatable(methods,{__index=function(_,k)
                if k:match('^%u') then return function() end end
            end})
            function widget(kind)
                return setmetatable({kind=kind,scripts={},text='',shown=true},{__index=methods})
            end
            function methods:SetScript(k,fn) self.scripts[k]=fn end
            function methods:SetSize(w,h) self.width,self.height=w,h end
            function methods:SetWidth(w) self.width=w end
            function methods:SetHeight(h) self.height=h end
            function methods:GetWidth() return self.width or 2000 end
            function methods:GetHeight() return self.height or 1200 end
            function methods:GetFrameLevel() return 1 end
            function methods:SetScale(value) self.scale=value end
            function methods:GetEffectiveScale() return self.scale or 1 end
            function methods:GetLeft() return 100 end
            function methods:GetTop() return 1100 end
            function methods:GetPoint() return unpack(self.point) end
            function methods:SetFont(path,size) self.font,self.fontSize=path,size end
            function methods:SetText(t) self.text=t
                if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
            end
            function methods:GetText() return self.text end
            function methods:SetTextColor(...) self.color={...} end
            function methods:SetTexture(t) self.texture=t end
            function methods:SetAlpha(value) self.alpha=value end
            function methods:SetVertexColor(...) self.color={...} end
            function methods:SetTexCoord(...) self.uv={...} end
            function methods:SetPoint(...) self.point={...} end
            function methods:CreateTexture() return widget('Texture') end
            function methods:CreateFontString() return widget('FontString') end
            function methods:CreateMaskTexture() return widget('Mask') end
            function methods:GetStringHeight() return self.text=='' and 0 or 24 end
            function methods:GetStringWidth() return #self.text*10 end
            function methods:SetShown(value) self.shown=value and true or false end
            function methods:IsShown() return self.shown end
            function methods:Hide() self.shown=false end
            function methods:Show() self.shown=true
                if self.scripts.OnShow then self.scripts.OnShow(self) end
            end
            function methods:GetVerticalScroll() return self.scroll or 0 end
            function methods:SetVerticalScroll(v) self.scroll=v end
            function methods:GetVerticalScrollRange() return 1000 end
            CreateFrame=widget
            UIParent=widget('Frame'); UISpecialFrames={}; tinsert=table.insert
            function UnitFactionGroup() return faction or 'Horde' end
            function date() return '26. 10. 2026' end
            function GetQuestLogIndexByID(q) return q==20 and 1 or 0 end
            function GetCursorPosition() return cursorX or 1000,cursorY or 1000 end
            WowfCZ_KronikaData.zones={[1411]='Durotar'}
            WowfCZ_KronikaData.quests={
                [10]={'Opravená karavana','Vítr v poušti',1411,5,0},
                [20]={'SKRYTÉ SHRNUTÍ','Zabezpečení tras',1411,6,0},
                [30]={'DALŠÍ SKRYTÉ SHRNUTÍ','Doutnající bouře',1411,7,0}}
            WowfCZ_KronikaData.chapters={
                [1]={'Rezlakovy karavany','Úvod kapitoly','Závěr kapitoly',{10,20,30},0,1411}}
            WowfCZ_KronikaData.questChapter={[10]=1,[20]=1,[30]=1}
            WowfCZ_KronikaDB.chars={['Forever-Thrall']={
                quests={[10]={t=100}}, chapters={[1]={t=100}},zones={},subzones={}}}
            WowfCZ_KronikaIllustrations={[1]='test-chapter-art'}
            Journal=WowfCZKronika.Journal
            WowfCZKronika.Changed=function() Journal.Refresh() end
        ''')
        source = Path(__file__).resolve().parents[1]/'WowfCZ_Kronika/Book.lua'
        self.lua.execute(source.read_text(encoding='utf-8'))

    def test_library_tab_reader_search_and_return_to_stories(self):
        self.lua.execute('''
            local rec={title='Test book'}
            WowfCZBooks={Entries=function() return {test=rec} end,
                Title=function(book) return book.title end,
                Pages=function() return {{number=2,text='Discovered page only'}} end,
                Clips=function() return {'b42-page2'} end}
            local B=WowfCZKronika.Book
            B.Open()
            local f=B.frame
            assert(f.libraryTabs[1].point[3]==-1007 and f.libraryTabs[1].height==82)
            assert(f.libraryTabs[2].point[3]==-1014 and f.libraryTabs[2].height==68)
            f.libraryTabs[2].scripts.OnEnter(f.libraryTabs[2])
            assert(f.libraryTabs[2].background.color[1]>1)
            f.libraryTabs[2].scripts.OnLeave(f.libraryTabs[2])
            f.libraryTabs[2].scripts.OnClick()
            assert(f.libraryTabs[2].height==82 and f.libraryTabs[1].height==68)
            assert(B.library and B.rows[1].record.book=='test')
            B.rows[1].scripts.OnClick()
            assert(f.heading.text=='Test book' and B.sections[1].body.text=='Discovered page only')
            assert(f.play.shown and f.play.clips[1]=='b42-page2' and not f.playAll.shown)
            assert(not f.filters[1].shown and not f.markAllRead.shown)
            f.search:SetText('missing'); assert(not B.rows[1].shown)
            f.libraryTabs[1].scripts.OnClick()
            assert(not B.library and f.filters[1].shown and B.rows[1].record.zone)
        ''')

    def test_reference_geometry_and_faction_flags(self):
        self.lua.execute('''
            local K=WowfCZKronika
            WowfCZ_KronikaDB.opts.bookStyle=false
            K.Open({chapter=1})
            local f=K.Book.frame
            assert(f.width==1536 and f.height==1024)
            assert(f.flag.texture:find('book_flag_horde.tga',1,true))
            assert(f.background.texture:find('book_background.tga',1,true))
            assert(f.flag.shown)
            assert(f.heading.text=='Rezlakovy karavany' and f.heading.color[1]<.3)
            assert(f.illustration.texture=='test-chapter-art')
            assert(not f.card.shown and f.story.height==594)
            assert(f.illustration.width==884 and f.illustration.height==442)
            assert(f.illustration.uv[1]==0 and f.illustration.uv[2]==1 and f.illustration.uv[3]==0 and f.illustration.uv[4]==1)
            assert(K.Book.nodes[1].icon.texture:find('book_done.tga',1,true))
            assert(K.Book.nodes[2].icon.texture:find('book_current.tga',1,true))
            assert(#K.Book.nodes==2)
            f:Hide(); K.Book.frame=nil; faction='Alliance'; K.Open({chapter=1})
            assert(K.Book.frame.flag.texture:find('book_flag_alliance.tga',1,true))
            assert(K.Book.frame.background.texture:find('book_background_alliance.tga',1,true))
            assert(not K.Book.frame.flag.shown)
            assert(K.Book.frame.width==1536)
        ''')

    def test_navigation_quests_filters_and_spoilers(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.Open({chapter=1})
            local B=K.Book
            -- otevřeno na vybrané kapitole: její oblast i kapitola jsou rozbalené
            assert(B.rows[1].record.zone==1411 and B.rows[2].record.chapter==1 and #B.rows==4 and B.rows[4].shown)
            assert(B.rows[3].record.complete and B.rows[4].record.active)
            assert(B.rows[3].icon.width==25 and B.rows[3].icon.height==25)
            assert(B.rows[2].selected.shown and (not B.rows[3].shown or not B.rows[3].selected.shown))
            assert(B.rows[2].count.text=='')
            for _,s in pairs(B.sections) do assert(not s.shown) end
            B.rows[3].scripts.OnClick(); assert(B.quest==10)
            assert(B.rows[3].selected.shown and not B.rows[2].selected.shown)
            assert(B.rows[3].selected.height==34 and B.rows[3].label.font==K.FrizQuadrataCZ)
            assert(B.frame.body.text=='Opravená karavana')
            assert(B.frame.initial==nil and B.frame.body.width==870)
            assert(B.frame.body.point[2]==0)
            assert(not B.frame.timeline.shown and not B.frame.card.shown)
            for _,s in pairs(B.sections) do assert(not s.shown) end
            B.rows[2].scripts.OnClick(); assert(B.quest==nil)
            assert(B.rows[2].selected.shown and not B.rows[3].selected.shown)
            assert(B.frame.body.text=='Úvod kapitoly')
            B.frame.search:SetText('nenalezeno'); assert(B.frame.empty.shown)
            B.frame.search.scripts.OnEscapePressed(B.frame.search)
            assert(B.query=='' and not B.frame.empty.shown)
            B.frame.filters[2].scripts.OnClick(); assert(B.frame.empty.shown)
            B.frame.filters[1].scripts.OnClick(); assert(not B.frame.empty.shown)
        ''')

    def test_demo_refresh_and_book_toggle(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.Open({chapter=1})
            K.SetOpt('testMode',true); K.Changed()
            assert(not K.Book.frame.card.shown)
            assert(not K.Book.sections[2])
            assert(K.Book.frame.meta.text:find('Dokončené úkoly: 1',1,true))
            assert(not K.Book.frame.meta.text:find('z 3',1,true))
            assert(WowfCZ_KronikaDB.chars['Forever-Thrall'].quests[20]==nil)
            assert(Journal.frame==K.Book.frame)
            K.Toggle(); assert(not K.Book.frame.shown)
            SlashCmdList.WOWFKRONIKA(''); assert(K.Book.frame.shown)
        ''')

    def test_area_title_opens_information_and_arrow_collapses_under_filter(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.Open({chapter=1})
            local B=K.Book
            B.rows[1].scripts.OnClick()
            assert(B.zone==1411 and B.chapter==nil)
            assert(B.frame.heading.text=='Durotar' and B.frame.body.text=='Úvod celé lokace')
            assert(not B.frame.timeline.shown and not B.frame.playAll.shown)
            assert(B.closed.z1411==false and B.rows[2].shown)
            B.rows[1].scripts.OnClick() -- znovu kliknutá oblast se sbalí
            assert(B.closed.z1411==true and not B.rows[2].shown and B.zone==1411)
            B.rows[1].scripts.OnClick(); assert(B.closed.z1411==false and B.rows[2].shown)
            B.frame.filters[1].scripts.OnClick()
            assert(B.rows[2].shown)
            B.rows[1].toggle.scripts.OnClick()
            assert(not B.rows[2].shown and B.closed.z1411==true)
            B.FillList(); assert(not B.rows[2].shown)
            B.rows[1].toggle.scripts.OnClick(); assert(B.rows[2].shown)
            B.rows[2].scripts.OnClick()
            assert(B.zone==nil and B.chapter==1 and B.frame.timeline.shown)
        ''')

    def test_timeline_has_a_node_for_every_quest_and_button_queues_audio(self):
        self.lua.execute('''
            local K=WowfCZKronika
            local ch=WowfCZ_KronikaData.chapters[1]
            ch[4]={10,20,30,40,50}
            K.Open({chapter=1})
            assert(#K.Book.nodes==2)
            local queued
            K.ReadClips=function(clips) queued=clips; return true end
            K.Book.frame.play.scripts.OnClick(K.Book.frame.play)
            assert(queued==K.Book.frame.play.clips and #queued>0)
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            for _,q in ipairs(ch[4]) do char.quests[q]={t=100} end
            K.Book.ShowChapter()
            assert(#K.Book.nodes==5 and K.Book.nodes[5].shown)
            local first,last=K.Book.nodes[1],K.Book.nodes[5]
            assert(first.point[2]+first.width/2-first.label.width/2>=0)
            assert(last.point[2]+last.width/2+last.label.width/2<=K.Book.frame.timelineChild.width)
            ch[4]={10}; K.Book.ShowChapter()
            assert(not K.Book.nodes[2].shown and not K.Book.nodes[5].shown)
        ''')

    def test_quest_detail_has_only_its_intro_and_completed_ending(self):
        self.lua.execute('''
            local K=WowfCZKronika
            WowfCZ_QuestData={[10]={Description='Vlastní úvod úkolu',Title='Vítr v poušti'},
                [20]={Description='Úvod aktivního úkolu',Title='Zabezpečení tras'}}
            K.Open({quest=10})
            local B=K.Book
            assert(B.frame.heading.text=='Vítr v poušti')
            assert(B.frame.body.text=='Vlastní úvod úkolu')
            local visible=0
            for _,s in pairs(B.sections) do
                if s.shown then
                    visible=visible+1
                    assert(s.title.text=='Závěr úkolu' and s.body.text=='Opravená karavana')
                    assert(s.icon==nil and s.title.point[2]==0 and s.body.point[2]==0)
                    assert(s.body.fontSize==B.frame.body.fontSize and s.body.width==B.frame.body.width)
                    assert(s.title.font==B.frame.intro.font and not s.rule.shown)
                end
            end
            assert(visible==1 and not B.frame.timeline.shown and not B.frame.card.shown)
            assert(B.frame.play.label.text=='Přehrát celý úkol')
            assert(#B.frame.play.clips==2 and B.frame.play.clips[1]=='10-accept')
            assert(B.frame.playAll.shown and B.frame.playAll.label.text=='Přehrát závěr')
            assert(#B.frame.playAll.clips==1 and B.frame.playAll.clips[1]=='10-summary')
            assert(B.frame.foot.text=='Tento příběh je uzavřen.')
            K.Open({quest=20})
            assert(B.frame.body.text=='Úvod aktivního úkolu')
            assert(B.frame.play.shown and B.frame.play.label.text=='Přehrát úvod')
            assert(#B.frame.play.clips==1 and B.frame.play.clips[1]=='20-accept')
            assert(not B.frame.playAll.shown)
            assert(B.frame.foot.text~='Tento příběh je uzavřen.')
            for _,s in pairs(B.sections) do assert(not s.shown) end
            K.Open({chapter=1})
            assert(B.frame.timeline.shown and B.frame.body.text=='Úvod kapitoly')
            for _,s in pairs(B.sections) do assert(not s.shown) end
        ''')

    def test_quest_without_description_shows_objective_and_keeps_ending_separate(self):
        self.lua.execute('''
            local K=WowfCZKronika
            WowfCZ_QuestData={[20]={Description='',Objective='Promluv s Telfem, $N.',Reward='ODMĚNA'}}
            K.Open({quest=20})
            local B=K.Book
            assert(B.frame.intro.text=='Cíl úkolu')
            assert(B.frame.body.text=='Promluv s Telfem, Thrall.')
            for _,s in pairs(B.sections) do assert(not s.shown) end
            WowfCZ_KronikaDB.chars['Forever-Thrall'].quests[20]={t=100}
            B.ShowChapter()
            assert(B.frame.body.text=='Promluv s Telfem, Thrall.')
            local found=false
            for _,s in pairs(B.sections) do
                if s.shown then
                    found=true
                    assert(s.title.text=='Závěr úkolu' and s.body.text=='SKRYTÉ SHRNUTÍ')
                end
            end
            assert(found)
            WowfCZ_QuestData[20].Description='Skutečný úvod'
            B.ShowChapter()
            assert(B.frame.intro.text=='Úvod úkolu' and B.frame.body.text=='Skutečný úvod')
        ''')

    def test_area_replay_is_per_discovered_place_and_hides_unvisited_places(self):
        self.lua.execute('''
            local K=WowfCZKronika
            WowfCZ_KronikaData.subzoneIntros[364]={1411,'Secret','Neobjevené místo','SKRYTÝ ÚVOD'}
            WowfCZ_KronikaDB.chars['Forever-Thrall'].subzones[363]=100
            K.Open({zone=1411})
            local B=K.Book
            assert(B.sections[1].shown and B.sections[1].title.text=='Údolí zkoušek')
            assert(B.sections[1].replay.shown and #B.sections[1].replay.clips==1)
            assert(B.sections[1].replay.clips[1]=='a363-intro')
            local replay=B.sections[1].replay
            assert(replay.background.alpha==.14)
            replay.scripts.OnEnter(replay)
            assert(replay.background.alpha==.48 and replay.label.color[1]==.26)
            replay.scripts.OnLeave(replay)
            assert(replay.background.alpha==.14 and replay.label.color[1]==.30)
            assert(not B.sections[2])
            local heard
            K.ReadClips=function(clips) heard=clips; return true end
            B.sections[1].replay.scripts.OnClick(B.sections[1].replay)
            assert(#heard==1 and heard[1]=='a363-intro')
            K.Open({chapter=1})
            assert(not B.sections[1].replay.shown)
        ''')

    def test_only_one_chapter_expands_at_a_time(self):
        self.lua.execute('''
            local K=WowfCZKronika
            WowfCZ_KronikaData.chapters[2]={'Druhá kapitola','Úvod','Závěr',{40},0,1411}
            WowfCZ_KronikaData.quests[40]={'Text','Další úkol',1411,8,0}
            WowfCZ_KronikaData.questChapter[40]=2
            WowfCZ_KronikaDB.chars['Forever-Thrall'].chapters[2]={t=100}
            C_QuestLog={IsOnQuest=function(q) return q==20 or q==40 end}
            K.Open({chapter=1})
            local B=K.Book
            assert(B.closed.c1==false)
            local second
            for _,r in ipairs(B.rows) do if r.shown and r.record.key=='c2' then second=r end end
            assert(second); second.scripts.OnClick()
            assert(B.closed.c1==true and B.closed.c2==false)
            B.rows[2].toggle.scripts.OnClick()
            assert(B.closed.c1==false and B.closed.c2==true)
        ''')

    def test_only_one_zone_expands_at_a_time(self):
        self.lua.execute('''
            local K=WowfCZKronika
            WowfCZ_KronikaData.zones[1412]='Mulgore'
            WowfCZ_KronikaData.chapters[2]={'Druhá kapitola','Úvod','Závěr',{40},0,1412}
            WowfCZ_KronikaData.quests[40]={'Text','Další úkol',1412,8,0}
            WowfCZ_KronikaData.questChapter[40]=2
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            char.quests[40]={t=200}; char.chapters[2]={t=200}
            K.Open({chapter=1})
            local B=K.Book
            assert(B.closed.z1411==false and B.closed.z1412==nil)
            local mulgore
            for _,r in ipairs(B.rows) do if r.shown and r.record.key=='z1412' then mulgore=r end end
            mulgore.toggle.scripts.OnClick()
            assert(B.closed.z1412==false and B.closed.z1411==true)
            mulgore.toggle.scripts.OnClick()
            assert(B.closed.z1412==true)
        ''')

    def test_first_open_focuses_unfinished_chapter_where_player_stands(self):
        self.lua.execute('''
            local K=WowfCZKronika
            WowfCZ_KronikaData.zones[1412]='Mulgore'
            WowfCZ_KronikaData.chapters[2]={'Druhá kapitola','Úvod','Závěr',{40,41},0,1412}
            WowfCZ_KronikaData.quests[40]={'Text','Další úkol',1412,8,0}
            WowfCZ_KronikaData.quests[41]={'Text','Poslední úkol',1412,9,0}
            WowfCZ_KronikaData.questChapter[40]=2; WowfCZ_KronikaData.questChapter[41]=2
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            char.quests[40]={t=200}; char.chapters[2]={t=200}
            here=1411; K.CurrentZone=function() return here end
            K.Open()
            local B=K.Book
            assert(B.chapter==1 and B.closed.z1411==false and B.closed.c1==false and B.closed.z1412==nil)
            -- zavřít a znovu otevřít: výběr zůstává, obsah se srovná na něj
            B.closed.z1412=false; B.frame:Hide(); K.Open()
            assert(B.chapter==1 and B.closed.z1412==nil)
            -- poprvé v jiné oblasti: rozepsaná kapitola tam
            B.chapter=nil; here=1412; B.frame:Hide(); K.Open()
            assert(B.chapter==2 and B.closed.z1412==false and B.closed.c2==false and B.closed.z1411==nil)
            -- oblast bez rozepsané kapitoly: naposledy rozepsaná jinde
            B.chapter=nil; here=9999; B.frame:Hide(); K.Open()
            assert(B.chapter==2)
        ''')

    def test_unread_indicators_follow_opened_quest_and_mark_all(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.UpdateMinimap=function() badge=K.UnreadCount() end
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            char.quests[10].new=true
            K.SetOpt('bookStyle',true); K.Open({chapter=1})
            local B=K.Book
            assert(B.rows[1].unread.shown and K.UnreadCount()==1)
            assert(B.rows[2].unread.shown and B.rows[3].unread.shown)
            B.rows[3].scripts.OnClick()
            assert(K.UnreadCount()==0 and badge==0)
            assert(not B.rows[1].unread.shown and not B.rows[2].unread.shown and not B.rows[3].unread.shown)
            char.quests[20]={t=101,new=true}
            K.Open({chapter=1})
            assert(K.UnreadCount()==1)
            B.frame.markAllRead.scripts.OnClick()
            assert(K.UnreadCount()==0 and not char.quests[20].new and char.quests[20].t==101)
        ''')

    def test_new_active_quest_has_unread_marker_but_discovered_subzones_do_not(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.UpdateMinimap=function() end
            K.SetOpt('bookStyle',true); K.Open({chapter=1})
            local B=K.Book
            K.QuestAccepted(20)
            assert(K.IsUnread(20) and K.UnreadCount()==1)
            assert(B.rows[4].record.quest==20 and B.rows[4].unread.shown)
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            assert(char.quests[20]==nil) -- accepting a quest does not complete it
            K.MarkClipRead('20-accept')
            assert(not K.IsUnread(20) and not B.rows[4].unread.shown)
            K.QuestAccepted(20); B.rows[4].scripts.OnClick()
            assert(not K.IsUnread(20))
            char.subzones[363]=100; char.unreadSubzones[363]=true
            B.FillList()
            assert(K.UnreadCount()==0 and not B.rows[1].unread.shown)
        ''')

    def test_defer_and_restore_chapter_via_book(self):
        self.lua.execute('''
            local K=WowfCZKronika
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            function UnitLevel() return 30 end
            char.quests[10].new=true
            K.Open({chapter=1})
            local B=K.Book
            local f=B.frame
            assert(f.deferChapter.shown and f.deferChapter.label.text=='Odložit')
            assert(f.meta.text:find('Pod tvou úrovní',1,true) and K.WhereNext(1))
            f.deferChapter.scripts.OnClick()
            assert(K.ChapterDeferred(1) and char.deferredChapters[1])
            assert(K.UnreadCount()==0 and not K.IsUnread(10) and not K.WhereNext(1))
            assert(B.chapter==nil and #K.Entries()==0)
            function UnitName() return 'JinaPostava' end
            assert(not K.ChapterDeferred(1) and #K.Entries(true)==0)
            function UnitName() return 'Thrall' end
            f.filters[4].scripts.OnClick()
            assert(B.status=='deferred' and B.rows[2].record.chapter==1)
            B.rows[2].scripts.OnClick()
            assert(f.deferChapter.label.text=='Pokračovat v kapitole')
            assert(B.rows[3].record.quest==10 and not B.rows[3].unread.shown)
            f.deferChapter.scripts.OnClick()
            assert(B.status=='all' and B.chapter==1 and not K.ChapterDeferred(1))
            assert(K.Done(10) and K.IsUnread(10) and K.WhereNext(1))
        ''')

    def test_removing_quest_refreshes_the_open_book(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.UpdateMinimap=function() end
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            local logged=true
            function GetQuestLogIndexByID(q) return logged and q==20 and 1 or 0 end
            K.QuestAccepted(20)
            K.Open({quest=20})
            assert(K.Book.quest==20)
            logged=false
            fire('QUEST_REMOVED',20); runTimers()
            assert(K.Book.quest==nil and K.Book.chapter==1)
            assert(K.Done(10) and #K.Entries()[1].chapters==1 and not K.IsUnread(20))
        ''')

    def test_retail_accepted_quest_without_saved_chapter_shows_intro(self):
        self.lua.execute('''
            local K=WowfCZKronika
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            char.quests={}; char.chapters={}
            GetQuestLogIndexByID=nil
            C_QuestLog={GetLogIndexForQuestID=function(q) return q==20 and 3 or 0 end}
            WowfCZ_QuestData={[20]={Description='Úvod přijatého úkolu'}}
            K.Open({quest=20})
            local B=K.Book
            assert(B.quest==20 and K.ChapterStarted(1))
            assert(B.frame.body.text=='Úvod přijatého úkolu')
            assert(B.frame.intro.text=='Úvod úkolu')
            assert(B.frame.heading.point[2]==B.frame.story.point[2])
            assert(B.frame.kicker.point[2]==B.frame.story.point[2])
            assert(B.frame.meta.point[2]==B.frame.story.point[2])
            assert(#B.nodes==1 and B.nodes[1].label.text=='Zabezpečení tras')
            assert(not K.QuestInLog(10) and not K.QuestInLog(30))
            assert(next(char.chapters)==nil and next(char.quests)==nil)
        ''')

    def test_duplicate_chapters_are_distinct_and_stale_empty_chapter_is_hidden(self):
        self.lua.execute('''
            local K=WowfCZKronika
            local data=WowfCZ_KronikaData
            data.chapters[2]={'Rezlakovy karavany','Úvod','Závěr',{40},0,1411}
            data.quests[40]={'Text','Další úkol',1411,8,0}
            data.questChapter[40]=2
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            char.chapters[2]={t=100}
            K.Open({chapter=1})
            local B=K.Book
            B.closed.z1411=false; B.FillList()
            for _,r in ipairs(B.rows) do
                assert(not r.shown or r.record.key~='c2')
            end
            C_QuestLog={IsOnQuest=function(q) return q==20 or q==40 end}
            B.FillList(); B.ShowChapter()
            local names={}
            for _,r in ipairs(B.rows) do
                if r.shown and r.record.key and r.record.key:match('^c') then
                    names[r.record.key]=r.label.text
                end
            end
            assert(names.c1=='Rezlakovy karavany (1)')
            assert(names.c2=='Rezlakovy karavany (2)')
            assert(B.frame.heading.text==names.c1)
            B.query='karavany'; B.FillList()
            assert(B.rows[2].record.label==names.c1)
        ''')

    def test_close_button_highlights_on_hover_and_closes(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.Open({chapter=1})
            local f=K.Book.frame
            assert(f.close.hover.alpha==0)
            f.close.scripts.OnEnter(); assert(f.close.hover.alpha==.65)
            f.close.scripts.OnLeave(); assert(f.close.hover.alpha==0)
            f.close.scripts.OnClick(); assert(not f.shown)
        ''')

    def test_duplicate_quest_parts_count_only_discovered_quests(self):
        self.lua.execute('''
            local K=WowfCZKronika
            local data=WowfCZ_KronikaData
            data.quests[10][2]='Volání ohně'
            data.quests[30][2]='Volání ohně'
            K.Open({chapter=1})
            local B=K.Book
            assert(B.nodes[1].label.text=='Volání ohně') -- undiscovered duplicate stays secret
            data.quests[20][2]='Volání ohně' -- second known quest
            B.ShowChapter()
            assert(B.nodes[1].label.text=='Volání ohně (1. část)')
            assert(B.nodes[2].label.text=='Volání ohně (2. část)')
            B.FillList()
            assert(B.rows[3].label.text=='Volání ohně (1. část)')
            assert(B.rows[4].label.text=='Volání ohně (2. část)')
            B.rows[4].scripts.OnClick()
            assert(B.frame.heading.text=='Volání ohně (2. část)')
            WowfCZ_KronikaDB.chars['Forever-Thrall'].quests[30]={t=100}
            K.Open({chapter=1})
            assert(B.nodes[3].label.text=='Volání ohně (3. část)')
        ''')

    def test_book_resizes_proportionally_saves_scale_and_respects_lock(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.Open({chapter=1})
            local f=K.Book.frame
            local original=f.scale
            f.grip.scripts.OnMouseDown(f.grip,'LeftButton')
            cursorX,cursorY=700,1200
            f.grip.scripts.OnUpdate(f.grip)
            assert(f.scale<original and f.width==1536 and f.height==1024)
            f.grip.scripts.OnMouseUp()
            local saved=f.scale
            assert(K.Opt('bookScale')==saved and K.Opt('bookPosition')[1]=='TOPLEFT')
            f.scripts.OnEvent(); assert(f.scale==saved)
            f.grip.scripts.OnMouseDown(f.grip,'LeftButton')
            cursorX,cursorY=900,1050
            f.grip.scripts.OnUpdate(f.grip)
            assert(f.scale>saved)
            f.grip.scripts.OnMouseUp()
            K.SetOpt('journalLocked',true)
            f.grip.scripts.OnMouseDown(f.grip,'LeftButton')
            assert(not f.grip.start)
            K.Book.frame=nil; K.Open({chapter=1})
            assert(K.Book.frame.scale==K.Opt('bookScale'))
        ''')

    def test_chapter_page_contains_only_full_illustration_intro_and_earned_outro(self):
        self.lua.execute('''
            local K=WowfCZKronika
            K.Open({chapter=1})
            local B=K.Book
            assert(B.frame.intro.text=='Úvod')
            assert(B.frame.body.text=='Úvod kapitoly' and not B.frame.card.shown)
            assert(B.frame.intro.point[3]==-466 and B.frame.body.point[3]==-501)
            assert(#B.frame.play.clips==1 and B.frame.play.clips[1]=='c1-intro')
            assert(B.frame.play.height==26 and B.frame.playAll.height==26)
            assert(B.frame.play.point[3]==-96)
            assert(B.frame.play.point[3]==B.frame.playAll.point[3])
            assert(B.frame.playAll.shown and #B.frame.playAll.clips==2)
            assert(B.frame.playAll.clips[2]=='10-summary')
            local played
            K.ReadClips=function(clips) played=clips; return true end
            B.frame.playAll.scripts.OnClick(B.frame.playAll)
            assert(played==B.frame.playAll.clips)
            local char=WowfCZ_KronikaDB.chars['Forever-Thrall']
            char.chapters[1].done=100
            for _,q in ipairs({10,20,30}) do char.quests[q]={t=100} end
            B.ShowChapter()
            local count=0
            for _,s in pairs(B.sections) do
                if s.shown then
                    count=count+1
                    assert(s.title.text=='Závěr' and s.body.text=='Závěr kapitoly')
                end
            end
            assert(count==1 and #B.frame.play.clips==2)
            assert(#B.frame.playAll.clips==5 and B.frame.playAll.clips[5]=='c1-outro')
            B.nodes[2].scripts.OnClick()
            assert(B.quest==20 and not B.frame.illustration.shown)
            assert(B.frame.story.height==706 and B.frame.playAll.label.text=='Přehrát závěr')
        ''')


if __name__=='__main__': unittest.main()
