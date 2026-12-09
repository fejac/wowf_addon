"""Bestiář jako záložka v knize Kroniky (Lua 5.1) se skutečným rámem a záhlavím bestiáře."""
import unittest
from pathlib import Path

import test_addon_book as book
LuaRuntime = book.LuaRuntime

ADDON = Path(__file__).resolve().parents[1] / 'WowfCZ_Bestiar'


@unittest.skipIf(LuaRuntime is None, 'requires lupa.lua51')
class KronikaBestiaryTests(unittest.TestCase):
    def setUp(self):
        book.AddonBookTests.setUp(self)
        self.lua.execute('''
            -- jako ve hře: pojmenovaný rám je i globální proměnná
            local plainFrame=CreateFrame
            CreateFrame=function(kind,name,...)
                local w=plainFrame(kind,name,...)
                if name then _G[name]=w end
                w.textures={}
                w.masks={}
                local createTexture=w.CreateTexture
                function w:CreateTexture(...)
                    local t=createTexture(self,...)
                    function t:AddMaskTexture(mask) self.mask=mask end
                    self.textures[#self.textures+1]=t
                    return t
                end
                local createMask=w.CreateMaskTexture
                function w:CreateMaskTexture(...)
                    local t=createMask(self,...)
                    self.masks[#self.masks+1]=t
                    return t
                end
                return w
            end
            BESTIARY={refreshed=0,revealed={}}
            NS={OpenSettings=function() BESTIARY.settings=true end}
            K=WowfCZKronika
            B=K.Book
            function labels()
                local out={}
                for i,tab in ipairs(B.frame.libraryTabs) do out[i]=tab.label.text end
                return table.concat(out,',')
            end
        ''')
        self.lua.execute("assert(loadstring(...))('WowfCZ_Bestiar', NS)", (ADDON / 'View.lua').read_text(encoding='utf-8'))
        self.lua.execute('''
            NS.View.Create=function(parent,w,h,inBook)
                local view={parent=parent,width=w,height=h,inBook=inBook}
                function view:Refresh() BESTIARY.refreshed=BESTIARY.refreshed+1 end
                function view:Reveal(ref) BESTIARY.revealed[#BESTIARY.revealed+1]=ref end
                BESTIARY.view=view
                return view
            end
        ''')
        self.lua.execute("assert(loadstring(...))('WowfCZ_Bestiar', NS)", (ADDON / 'Standalone.lua').read_text(encoding='utf-8'))

    def test_bestiary_uses_the_chronicle_frame_and_clips_only_its_painted_interior(self):
        self.lua.execute('''
            assert(NS.InKronika)
            K.Open()
            local f=B.frame
            assert(labels()=='Příběhy,Knihy,Legendy,Bestiář,Dějiny,Svátky', labels())
            assert(f.libraryTabs[4].tabX==104+3*113 and f.libraryTabs[6].tabX==104+5*113)
            assert(f.pages.shown and not WowfCZ_BestiarPanel and not NS.BestiaryShown())
            -- záložky visí ze spodní hrany knihy (1024): neaktivní od 1014, aktivní od 1007
            assert(f.libraryTabs[4].point[3]==-1014 and f.libraryTabs[1].point[3]==-1007)
            f.libraryTabs[4].scripts.OnClick()
            local panel=WowfCZ_BestiarPanel
            assert(B.panel=='bestiary' and panel.shown and not f.pages.shown)
            assert(panel.width==1200 and panel.height==800 and panel.scale==1536/1200)
            assert(panel.textures[1].texture==f.background.texture and not panel.textures[1].mask)
            assert(panel.textures[2].texture==f.background.texture and panel.textures[2].uv[3]>.95)
            assert(panel.textures[3].texture:find('book_background_horde.tga',1,true))
            assert(panel.textures[4].texture==panel.textures[3].texture)
            assert(panel.textures[4].mask==panel.textures[3].mask)
            assert(panel.textures[3].mask.texture:find('journal_inset_horde.tga',1,true))
            assert(panel.closeButton.textures[1].texture==f.close.textures[1].texture)
            assert(panel.closeButton.point[2]*panel.scale==f.close.point[2])
            assert(BESTIARY.view.width==1148 and BESTIARY.view.height==673 and BESTIARY.view.inBook)
            assert(f.libraryTabs[4].height==82 and f.libraryTabs[3].height==68)
            assert(f.libraryTabs[4].point[3]==-1007 and f.libraryTabs[3].point[3]==-1014)
            assert(f.libraryTabs[3].background.uv[3]==9/68 and f.libraryTabs[4].background.uv[3]==16/82)
            assert(K.PanelShown('bestiary') and NS.BestiaryShown() and BESTIARY.refreshed>=1)
            assert(NS.Window.frame==panel and NS.Window.view==BESTIARY.view)
            panel.settingsButton.scripts.OnClick()
            assert(BESTIARY.settings)
            -- zpět na Legendy: okno se schová, stránky se vrátí
            f.libraryTabs[3].scripts.OnClick()
            assert(not B.panel and not panel.shown and f.pages.shown and B.legends)
            assert(not NS.BestiaryShown() and f.libraryTabs[3].height==82 and f.libraryTabs[4].height==68)
            assert(f.libraryTabs[3].point[3]==-1007 and f.libraryTabs[4].point[3]==-1014)
        ''')

    def test_alliance_bestiary_uses_the_alliance_frame_and_inset(self):
        self.lua.execute('''
            faction='Alliance'
            NS.OpenBestiary()
            local panel=WowfCZ_BestiarPanel
            assert(panel.textures[1].texture==B.frame.background.texture)
            assert(panel.textures[1].texture:find('background_alliance.tga',1,true))
            assert(panel.textures[3].texture:find('book_background.tga',1,true))
            assert(panel.textures[3].mask.texture:find('journal_inset_alliance.tga',1,true))
        ''')

    def test_slash_toast_and_book_toggle_go_to_the_tab(self):
        self.lua.execute('''
            -- oznámení o úlovku: kniha na záložce Bestiář s kartou
            NS.OpenBestiary(1000001)
            local f=B.frame
            assert(f.shown and B.panel=='bestiary' and not f.pages.shown and BESTIARY.revealed[1]==1000001)
            -- /bestiar bez karty přepíná: zavře knihu, znovu otevře na záložce Bestiář
            NS.OpenBestiary()
            assert(not f.shown and not NS.BestiaryShown())
            NS.OpenBestiary()
            assert(f.shown and B.panel=='bestiary' and #BESTIARY.revealed==1)
            -- kronika otevřená bez cíle (tlačítko, /kronika) zůstane na záložce, kde ji hráč nechal
            K.Toggle(); assert(not f.shown)
            K.Toggle(); assert(f.shown and B.panel=='bestiary' and WowfCZ_BestiarPanel.shown)
            -- otevření konkrétního příběhu (upozornění kroniky) vrátí stránky
            K.Open({quest=10})
            assert(not B.panel and f.pages.shown and not WowfCZ_BestiarPanel.shown and B.quest==10)
            assert(f.heading.text=='Vítr v poušti')
        ''')

    def test_window_close_and_drag_act_on_the_book(self):
        self.lua.execute('''
            NS.OpenBestiary()
            local f,panel=B.frame,WowfCZ_BestiarPanel
            f.point={'TOPLEFT',UIParent,'BOTTOMLEFT',40,500}
            panel.scripts.OnDragStart(panel)
            panel.scripts.OnDragStop(panel)
            assert(WowfCZ_KronikaDB.opts.bookPosition[1]=='TOPLEFT' and WowfCZ_KronikaDB.opts.bookPosition[4]==500)
            panel.closeButton.scripts.OnClick()
            assert(not f.shown and not NS.BestiaryShown())
        ''')

    def test_more_modules_and_a_broken_one_do_not_break_the_book(self):
        self.lua.execute('''
            K.Open()
            local f=B.frame
            assert(not K.RegisterPanel({id='bestiary',title='Znovu',Create=function() end})) -- už je
            assert(not K.RegisterPanel({id='bez okna'}))
            -- přihlášení po vytvoření knihy: záložka přibude hned (bez "after" na konec)
            assert(K.RegisterPanel({id='notes',title='Poznámky',Create=function(bookFrame)
                local w=CreateFrame('Frame',nil,bookFrame); w.notes=true; return w end}))
            assert(labels()=='Příběhy,Knihy,Legendy,Bestiář,Dějiny,Svátky,Poznámky', labels())
            f.libraryTabs[7].scripts.OnClick()
            assert(B.panel=='notes' and not f.pages.shown)
            assert(f.libraryTabs[7].point[3]==-1007 and f.libraryTabs[1].point[3]==-1014) -- bez bottom jako kniha
            K.Open({panel='bestiary'})
            assert(B.panel=='bestiary' and WowfCZ_BestiarPanel.shown and f.libraryTabs[4].height==82)
            -- modul, jehož okno spadne: chyba se ohlásí, kniha zůstane, kde byla
            local reported
            geterrorhandler=function() return function(message) reported=message end end
            K.RegisterPanel({id='broken',title='Rozbitý',Create=function() error('chyba modulu') end})
            f.libraryTabs[8].scripts.OnClick()
            assert(reported and reported:find('chyba modulu',1,true) and B.panel=='bestiary')
        ''')


if __name__ == '__main__':
    unittest.main()
