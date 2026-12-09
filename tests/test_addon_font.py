"""The bundled Friz supports Czech, including the letters absent in the CTT ZIP."""
import unittest
from pathlib import Path

try:
    from fontTools.ttLib import TTFont
except ImportError:
    TTFont = None
try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

ROOT = Path(__file__).resolve().parents[1]
# Friz Quadrata (upravená verze s českými znaky) je komerční písmo: ve veřejném repozitáři addonu není,
# do vydání ho přidává server. Testy písma samotného pak přeskočí.
FONT = ROOT / "WowfCZ/Fonts/FRIZQT__.ttf"
NO_FONT = "Friz Quadrata není v repozitáři (licence) – přidává ho až server do vydání"


class AddonFontTests(unittest.TestCase):
    def test_interactive_addons_ship_the_same_font_and_load_it_first(self):
        root = ROOT
        font = FONT.read_bytes() if FONT.exists() else None
        loader = (root / "WowfCZ/Fonts.lua").read_bytes()
        for name in ("WowfCZ", "WowfCZ_Kronika", "WowfCZ_Bestiar"):
            with self.subTest(addon=name):
                addon = root / name
                if font is not None:
                    self.assertEqual((addon / "Fonts/FRIZQT__.ttf").read_bytes(), font)
                self.assertEqual((addon / "Fonts.lua").read_bytes(), loader)
                toc = (addon / f"{name}.toc").read_text(encoding="utf-8").splitlines()
                self.assertEqual(next(line for line in toc if line and not line.startswith("#")), "Fonts.lua")

    @unittest.skipIf(LuaRuntime is None, "Requires lupa")
    def test_late_shared_media_registration_and_tooltip_font_restoration(self):
        lua = LuaRuntime()
        lua.execute('''
            NS = {}
            Event = {}
            function Event:RegisterEvent(name) self.registered = name end
            function Event:UnregisterEvent(name) self.registered = nil end
            function Event:SetScript(_, handler) self.handler = handler end
            function CreateFrame() return Event end
        ''')
        source = (ROOT / "WowfCZ_Bestiar/Fonts.lua").read_text(encoding="utf-8")
        lua.execute("assert(loadstring(...))('WowfCZ_Bestiar', NS)", source)
        lua.execute('''
            assert(Event.registered == "ADDON_LOADED")
            function LibStub(name, silent)
                assert(name == "LibSharedMedia-3.0" and silent)
                return { Register = function(_, kind, name, path)
                    assert(kind == "font" and name == "Friz Quadrata CZ" and path == NS.FrizQuadrataCZ)
                    registered = true
                end }
            end
            Event:handler()
            assert(registered and not Event.registered)

            local function Line()
                local native = { "native.ttf", 13, "OUTLINE" }
                return { actual = native, GetFont = function(self) return unpack(self.actual) end,
                    GetFontObject = function(self) return self.actual end,
                    SetFont = function(self, ...) self.actual = { ... } end,
                    SetFontObject = function(self, font) self.actual = font end }
            end
            local hooks = {}
            local tooltip = { GetName = function() return "GameTooltip" end, NumLines = function() return 2 end,
                HookScript = function(_, name, handler) hooks[name] = handler end,
                HasScript = function() return true end }
            GameTooltipTextLeft1 = Line()
            GameTooltipTextLeft2 = Line()
            GameTooltipTextRight2 = Line()
            local native = GameTooltipTextRight2:GetFontObject()
            NS.UseFrizTooltip(tooltip, 2)
            assert(GameTooltipTextLeft1:GetFont() == "native.ttf")
            assert(GameTooltipTextLeft2:GetFont() == NS.FrizQuadrataCZ)
            local file, size, flags = GameTooltipTextRight2:GetFont()
            assert(file == NS.FrizQuadrataCZ and size == 13 and flags == "OUTLINE")
            GameTooltipTextLeft2:SetFont("skin.ttf", 17)
            hooks.OnTooltipCleared(tooltip)
            assert(GameTooltipTextLeft2:GetFont() == "skin.ttf")
            assert(GameTooltipTextRight2:GetFontObject() == native)
            NS.UseFrizTooltip(tooltip)
            hooks.OnHide(tooltip)
            assert(GameTooltipTextLeft1:GetFont() == "native.ttf")
            assert(GameTooltipTextLeft2:GetFont() == "skin.ttf")
        ''')

    @unittest.skipIf(LuaRuntime is None, "Requires lupa")
    def test_settings_category_font_is_scoped_and_restored_on_recycled_rows(self):
        source = (ROOT / 'WowfCZ/Core.lua').read_text(encoding='utf-8')
        section = source[source.index('local categoryNames, categoryLabels'):source.index('local function CreateOptionsPanel()')]
        lua = LuaRuntime()
        lua.execute('''
            function Safe(_, fn) return fn end
            function UseCzechFont(fs) fs.font='czech' end
            function RestoreFont(fs) fs.font='native' end
            function Label(text)
                return { text=text, font='native',GetText=function(s) return s.text end,SetFont=function() end }
            end
            ours=Label('Předměty');foreign=Label('Other addon')
            child={GetRegions=function() return ours,foreign end,IsShown=function() return true end}
            SettingsPanel={scripts={},GetRegions=function() end,GetChildren=function() return child end,
                IsShown=function() return true end,HookScript=function(s,event,fn) s.scripts[event]=fn end}
        ''')
        lua.execute(section + '''
            categoryNames['Předměty']=true
            HookCategoryFonts()
            assert(ours.font=='czech' and foreign.font=='native')
            ours.text='Other category'
            SettingsPanel.scripts.OnUpdate(SettingsPanel,.25)
            assert(ours.font=='native')
            ours.text='Předměty'
            SettingsPanel.scripts.OnShow()
            assert(ours.font=='czech')
        ''')

    @unittest.skipIf(TTFont is None, "Requires fonttools")
    @unittest.skipUnless(FONT.exists(), NO_FONT)
    def test_all_czech_letters_have_correct_latin_glyphs(self):
        from fontTools.agl import UV2AGL

        with TTFont(FONT) as font:
            cmap = font.getBestCmap()
            for letter in 'áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ':
                with self.subTest(letter=letter):
                    glyph = font['glyf'][cmap[ord(letter)]]
                    self.assertEqual(cmap[ord(letter)], UV2AGL[ord(letter)])
                    self.assertGreater(glyph.yMax, glyph.yMin)
                    self.assertLessEqual(glyph.yMax, font['OS/2'].usWinAscent)

    @unittest.skipIf(LuaRuntime is None, "Requires lupa")
    def test_new_default_and_saved_user_font_choices(self):
        source = (ROOT / 'WowfCZ/Core.lua').read_text(encoding='utf-8')
        start = source.index('local FRIZ_CZ =')
        end = source.index('\n----------------------------------------------------------------------\n-- Proměnné', start)
        lua = LuaRuntime()
        lua.execute('ns = {}; WowfCZ_DB = {}; WowfCZVoice = {}')
        lua.execute(source[start:end])
        lua.execute('''
            assert(ns.FontPath():find('Interface') and ns.FontPath():find('FRIZQT__'))
            assert(ns.UiFontPath() == ns.FontPath())
            assert(WowfCZVoice.FontPath() == ns.FontPath())
            WowfCZ_DB.font = 'frizqt'
            assert(ns.FontPath() == ns.UiFontPath())
            WowfCZ_DB.font = 'nim'; WowfCZ_DB.uiFont = 'arialn'
            assert(ns.FontPath():find('NIM'))
            assert(ns.UiFontPath():find('ARIALN'))
        ''')


if __name__ == '__main__':
    unittest.main()
