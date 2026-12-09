"""Bestiary window and discovery toast (phase 2): the whole addon loads, cards show the right stage,
filters and search do not reveal undiscovered names, the toast opens the card."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

from test_addon_bestiary_probe import GAME
from test_addon_bestiary_tracker import DATA, FORAGER, FORAGER2, MURLOC, VANCLEEF

ADDON = Path(__file__).resolve().parents[1] / 'WowfCZ_Bestiar'

# Okenní API hry: rámy, textury a texty si pamatují text, texturu, barvu, viditelnost a skripty; ostatní metody
# nic nedělají. Události jdou na všechny rámy, které je zaregistrovaly (Fire).
WIDGETS = r'''
FRAMES = {}
UISpecialFrames = {}
tinsert = table.insert
date = os.date
bit = { band = function(a, b)
    local r, p = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + p end
        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
    end
    return r
end }
BackdropTemplateMixin = {}
local M = {}
local function Widget(kind, name)
    local w = setmetatable({ kind = kind, shown = true, text = "", w = 0, h = 0, scripts = {}, events = {}, textures = {} }, {
        __index = function(_, k) return M[k] or function() end end })
    if name then _G[name] = w end
    return w
end
function M:SetSize(w, h) self.w, self.h = w, h end
function M:SetWidth(w) self.w = w end
function M:SetHeight(h) self.h = h end
function M:SetScale(s) self.scale = s end
function M:GetWidth() return self.w end
function M:GetHeight() return self.h end
function M:SetVerticalScroll(y) self.scroll = y end
function M:GetVerticalScroll() return self.scroll or 0 end
function M:GetVerticalScrollRange() return 200 end
function M:GetFrameLevel() return 1 end
function M:Show() self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
function M:Hide() self.shown = false end
function M:IsShown() return self.shown end
function M:SetShown(v) if v then self:Show() else self:Hide() end end
function M:SetText(t) self.text = t end
function M:GetText() return self.text end
function M:SetFont(path, size, flags) self.fontPath, self.fontSize, self.fontFlags = path, size, flags end
function M:GetFont() return self.fontPath, self.fontSize, self.fontFlags end
function M:SetWordWrap(value) self.wordWrap = value end
function M:SetMaxLines(value) self.maxLines = value end
function M:GetStringHeight() return 14 end
function M:SetScript(n, f) self.scripts[n] = f end
function M:GetScript(n) return self.scripts[n] end
function M:CreateTexture()
    local texture = Widget("Texture")
    self.textures[#self.textures + 1] = texture
    return texture
end
function M:CreateMaskTexture() return Widget("MaskTexture") end
function M:CreateFontString() return Widget("FontString") end
function M:SetTexture(t)
    assert(self.kind == "Texture" or self.kind == "MaskTexture", "SetTexture requires a texture")
    self.texture = t
end
function M:SetVertexColor(r, g, b, a) self.vc = { r, g, b, a } end
function M:SetDesaturated(value) self.desaturated = value end
function M:SetTexCoord(...) self.tex_coord = { ... } end
function M:SetChecked(v) self.checked = v end
function M:GetChecked() return self.checked end
function M:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function M:IsMouseOver() return false end
function M:RegisterEvent(e) self.events[e] = true end
function M:UnregisterEvent(e) self.events[e] = nil end
function M:UnregisterAllEvents() self.events = {} end
function M:RegisterForClicks(...) self.clickTypes = {...} end
function M:Click(button) if self.scripts.OnClick then self.scripts.OnClick(self, button or "LeftButton") end end
function CreateFrame(kind, name, parent, template)
    local f = Widget(kind, name)
    FRAMES[#FRAMES + 1] = f
    return f
end
function hooksecurefunc() end
function Fire(event, ...)
    for _, f in ipairs(FRAMES) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end
'''


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class ViewTests(unittest.TestCase):
    def setUp(self):
        self.load()

    def load(self, prelude=''):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(GAME)
        self.lua.execute(WIDGETS)
        self.lua.execute(DATA)
        if prelude:
            self.lua.execute(prelude)
        # třetí karta, kterou hráč neviděl: její jméno se nesmí prozradit
        self.lua.execute('''
            WowfCZ_BestiarData.cards[1000002] = { "Kobold", "", "humanoid", "humanoid", 3, 6, { 1429 }, 0, "", "", 0 }
            WowfCZ_BestiarData.npcs[6] = { 1000002, "Kobold Vermin", 3, 4, 0 }
            WowfCZ_BestiarData.zones[1429] = "Elwynn Forest"
            WowfCZ_BestiarData.types = { humanoid = "Humanoid" }
            WowfCZ_BestiarData.categories = { { "humanoid", "Humanoidi" }, { "boss", "Bossové" } }
            WowfCZ_BestiarData.cards[1000001][9] = "Žabí lidé z pobřeží."
            NS = {}
            function UnitTokenFromGUID() return nil end
        ''')
        self.lua.execute('''
            PLATES = {}
            C_NamePlate = { GetNamePlateForUnit = function(unit) return PLATES[unit] end }
            PORTRAITS = {}
            Enum = { TooltipDataType = { Unit = 2 } }
            TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) UNIT_TOOLTIP = fn end }
            function SetPortraitTextureFromCreatureDisplayID(texture, display) texture.portrait = display end
        ''')
        for name in ('Fonts', 'Data/PetAbilities', 'Tracker', 'Settings', 'View', 'Standalone', 'Options', 'Launcher', 'Toast', 'World'):
            source = (ADDON / f'{name}.lua').read_text(encoding='utf-8')
            self.lua.execute(f"assert(loadstring(...))('WowfCZ_Bestiar', NS)", source)
        self.lua.execute("Fire('ADDON_LOADED', 'WowfCZ_Bestiar'); Fire('PLAYER_LOGIN')")

    def kill(self, guid):
        self.lua.execute(f"Fire('PARTY_KILL', 'Player-1-00000001', '{guid}')")

    def test_toast_and_window(self):
        self.lua.execute(f'''
            UNITS.mouseover = {{ guid = '{MURLOC}', name = 'Murloc' }}
            Fire('UPDATE_MOUSEOVER_UNIT')
            LOOT = {{ {{ link = '|Hitem:774::|h[Malachite]|h', sources = {{ '{FORAGER}', 1 }} }} }}
        ''')
        self.kill(FORAGER)
        self.lua.execute("Fire('LOOT_OPENED')")
        toast = self.lua.eval('WowfCZ_BestiarToast')
        self.assertTrue(toast.shown)
        self.assertEqual(toast.title.text, 'Nový záznam v bestiáři')
        self.assertTrue(toast.name.text.startswith('Murlok'))
        self.lua.execute('WowfCZ_BestiarToast:Click()')
        self.assertTrue(self.lua.eval('WowfCZ_BestiarFrame.shown'))
        view = self.lua.eval('NS.Window.view')
        self.assertEqual(view.state.selected, 1000001)
        rows = [r.text for r in view.detailRows.values() if r.shown]
        self.assertIn('Žabí lidé z pobřeží.', rows)
        self.assertTrue(any(r.startswith('Ulovil/a: Lovec') for r in rows), rows)
        self.assertIn('Kořist z tvých lovů', rows)
        self.assertEqual(view.lootRows[1].text.text, 'Předmět #774  ×1')
        self.assertTrue(any('Murloc Forager' in r and 'Stopa' in r for r in rows), rows)  # varianty

    def give_goals(self):
        self.lua.execute('''
            local card = WowfCZ_BestiarData.cards[1000001]
            card[12] = "kills,night,loot,stronger,death"
            card[13] = { "Murloci žijí u vody a loví v hejnech.", "Bojí se ohně.", "Rybáři je nemají rádi." }
            card[14] = 4321
            WowfCZ_BestiarData.cards[639][14] = 777  -- VanCleef: bez malované ilustrace
        ''')

    def test_insight_toast_and_detail(self):
        self.give_goals()
        self.lua.execute(f'''
            LOOT = {{ {{ link = '|Hitem:774::|h[Malachite]|h', sources = {{ '{FORAGER}', 1 }} }} }}
        ''')
        self.kill(FORAGER)
        toast = self.lua.eval('WowfCZ_BestiarToast')
        self.assertEqual(toast.title.text, 'Nový záznam v bestiáři')
        self.assertFalse(toast.detail.shown)  # u prvního ulovení jen záznam
        self.assertEqual(toast.icon.portrait, 4321)  # živý portrét tvora
        self.lua.execute("Fire('LOOT_OPENED')")
        self.assertEqual(toast.title.text, 'Nový poznatek kronikáře')
        self.assertTrue(toast.detail.shown)
        self.assertIn('Najdi u něj kořist', toast.detail.text)
        self.assertIn('Murloci žijí u vody', toast.detail.text)  # nově odkrytá část zápisu
        self.lua.execute('WowfCZ_BestiarToast:Click()')
        rows = [r.text for r in self.lua.eval('NS.Window.view').detailRows.values() if r.shown]
        self.assertIn('Poznatky kronikáře  1/3', rows)
        self.assertIn('Murloci žijí u vody a loví v hejnech.', rows)
        self.assertNotIn('Bojí se ohně.', rows)
        self.assertIn('Další část zápisu odkryje příští poznatek.', rows)
        goals = next(r for r in rows if 'Najdi u něj kořist' in r)
        self.assertIn('Ulov 10 kusů  (1/10)', goals)
        self.assertIn('Tajný poznatek', goals)
        self.assertNotIn('silnější', goals)  # tajné poznatky se neprozradí

    def test_live_portrait_only_after_hunt_in_sepia(self):
        self.give_goals()
        self.lua.execute(f'''
            UNITS.mouseover = {{ guid = '{VANCLEEF}', name = 'Edwin VanCleef' }}
            Fire('UPDATE_MOUSEOVER_UNIT')
            NS.OpenBestiary()
        ''')
        tile = next(t for t in self.lua.eval('NS.Window.view.tiles').values() if t.ref == 639)
        # Stopa: žádný herní portrét, jen rytina podle typu jako u ostatních neobjevených karet
        self.assertIsNone(self.lua.eval("rawget(NS.Window.view.tiles[1].icon, 'portrait')"))
        self.assertTrue(tile.stamp.shown)
        self.assertEqual(tile.name.text, 'Neznámý tvor')
        self.kill(VANCLEEF)
        self.lua.execute("NS.Window.view:Refresh()")
        # ulovený: portrét z klienta tónovaný do sépie (rytina na pergamenu), ne v syrových herních barvách
        self.assertEqual(tile.icon.portrait, 777)
        self.assertTrue(tile.icon.shown)
        self.assertTrue(tile.icon.desaturated)
        self.assertEqual([round(v, 2) for v in list(tile.icon.vc.values())[:3]], [.93, .78, .58])

    def test_pet_abilities_use_exact_variants_and_keep_unknown_cards_hidden(self):
        self.lua.execute('''
            local D = WowfCZ_BestiarData
            D.cards[1000010] = { "Wolf", "Vlk", "beast", "beast", 9, 12, {}, 1, "", "", 0 }
            D.npcs[833] = { 1000010, "Coyote Packleader", 11, 12, 0 }
            D.npcs[2960] = { 1000010, "Prairie Wolf Alpha", 9, 10, 0 }
            D.cards[1132] = { "Timber", "", "rare", "beast", 10, 10, {}, 0, "", "", 0 }
            D.npcs[1132] = { 1132, "Timber", 10, 10, 4, 0 }
            C_Spell = {
                GetSpellName = function(id)
                    return ({[17253] = "Bite", [17255] = "Bite", [24604] = "Furious Howl"})[id]
                end,
                GetSpellTexture = function(id) return id + 100 end,
            }
            GameTooltip = {
                SetOwner = function(self, owner) self.owner = owner end,
                IsOwned = function(self, owner) return self.owner == owner end,
                SetSpellByID = function(self, id) self.spell = id end,
                AddLine = function(self, line) self.lastLine = line end,
                Show = function(self) self.shown = true end,
                Hide = function(self) self.shown = false end,
            }
            NS.OpenBestiary()
            VIEW = NS.Window.view
            VIEW:Select(1000010)
        ''')
        view = self.lua.globals().VIEW
        self.assertIsNone(view.petToggle)

        self.lua.execute('''
            WowfCZ_BestiarDB.collection.npcs[833] = { s = time() }
            VIEW:Select(1000010)
            VIEW.detailScroll:SetVerticalScroll(23)
            VIEW.petToggle:Click()
        ''')
        self.assertEqual(view.detailScroll.scroll, 23)
        self.assertIn("Bite  ·  rank 2", [r.title.text for r in view.petRows.values() if r.shown])
        self.assertEqual(view.petRows[1].subtitle.text, "Coyote Packleader  ·  úr. 11–12")
        self.assertFalse(any("Prairie Wolf Alpha" in r.subtitle.text for r in view.petRows.values() if r.shown))
        self.lua.execute("local r = VIEW.petRows[1]; r:GetScript('OnEnter')(r)")
        self.assertEqual(self.lua.globals().GameTooltip.spell, 17255)
        self.assertEqual(view.petRows[1].icon.texture, 17355)
        self.assertTrue(any(r.training and r.spell == 17253 for r in view.petRows.values() if r.shown))

        self.kill("Creature-0-1-0-1-833-0000000001")
        self.lua.execute("VIEW:Select(1000010)")
        self.assertTrue(any(r.title.text == "Rychlost útoku 1,4 s" and "Prairie Wolf Alpha" in r.subtitle.text
                            for r in view.petRows.values() if r.shown))
        self.lua.execute("WowfCZ_BestiarDB.collection.npcs[1132] = { s = time() }; VIEW:Select(1132)")
        self.lua.execute("VIEW.petToggle:Click()")
        self.assertEqual(view.petRows[1].subtitle.text, "Timber  ·  úr. 10  ·  nejisté hlášení")
        self.lua.execute("VIEW:Select(1000001)")
        self.assertFalse(view.petToggle.shown)
        self.assertFalse(any(row.shown for row in view.petRows.values()))

    def test_world_tooltip_and_nameplate_mark(self):
        self.give_goals()
        lines = self.lua.eval('NS.World.TooltipLines(46)')
        self.assertTrue(lines[1][1].endswith('Bestiář'))  # jméno druhu se neprozradí
        self.assertEqual(lines[1][3], 'Nový druh!')
        self.assertIsNone(self.lua.eval('NS.World.TooltipLines(66)'))  # tvor mimo bestiář
        self.assertEqual(self.lua.eval('NS.World.TooltipLines(639)')[1][3], 'Vzácný úlovek!')
        self.lua.execute(f'''
            UNITS.nameplate1 = {{ guid = '{FORAGER}', name = 'Murloc Forager' }}
            PLATES.nameplate1 = CreateFrame('Frame')
            PLATES.nameplate1.UnitFrame = {{ healthBar = CreateFrame('StatusBar') }}
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate1')
        ''')
        mark = self.lua.eval('PLATES.nameplate1.WowfCZBestiarMark')
        self.assertTrue(mark.shown)
        self.kill(FORAGER)
        self.assertFalse(mark.shown)  # po ulovení značka zmizí
        lines = self.lua.eval('NS.World.TooltipLines(46)')
        self.assertTrue(lines[1][1].endswith('Bestiář · Murlok'))
        self.assertEqual(lines[1][3], 'Uloven')
        self.assertEqual(lines[2][1].strip(), 'Poznatky 0/3 · uloveno 1×')
        self.assertEqual(lines[2][3], 'další: ulovit 10 (1/10)')
        # vypnuté jmenovky
        self.lua.execute(f'''
            SlashCmdList.WOWFCZBESTIAR('jmenovky')
            UNITS.nameplate2 = {{ guid = '{MURLOC}', name = 'Murloc' }}
            PLATES.nameplate2 = CreateFrame('Frame')
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate2')
        ''')
        self.assertIsNone(self.lua.eval("rawget(PLATES.nameplate2, 'WowfCZBestiarMark')"))

    def test_tooltip_lines_use_czech_font(self):
        self.lua.execute(f'''
            local lines = {{'Native NPC'}}
            GameTooltipTextLeft1 = CreateFrame("FontString")
            GameTooltipTextLeft1:SetFont("native.ttf", 14)
            GameTooltip = {{
                GetName = function() return "GameTooltip" end,
                GetUnit = function() return "Murloc Forager", "mouseover" end,
                HookScript = function() end,
                AddLine = function(self, text)
                    lines[#lines + 1] = text
                    _G["GameTooltipTextLeft" .. #lines] = {{ text = text }}
                end,
                AddDoubleLine = function(self, left, right)
                    lines[#lines + 1] = left
                    _G["GameTooltipTextLeft" .. #lines] = CreateFrame("FontString")
                    _G["GameTooltipTextLeft" .. #lines]:SetText(left)
                    _G["GameTooltipTextRight" .. #lines] = CreateFrame("FontString")
                    _G["GameTooltipTextRight" .. #lines]:SetText(right)
                end,
                NumLines = function() return #lines end,
                Show = function() end,
            }}
            UNITS.mouseover = {{ guid = '{FORAGER}', name = 'Murloc Forager' }}
            UNIT_TOOLTIP(GameTooltip)
        ''')
        self.assertTrue(self.lua.eval('GameTooltipTextLeft3.text').endswith('Bestiář'))
        self.assertEqual(self.lua.eval('GameTooltipTextRight3.text'), 'Nový druh!')
        self.lua.execute('''
            assert(GameTooltipTextLeft1.fontPath == 'native.ttf')
            assert(GameTooltipTextLeft3.fontPath == NS.FrizQuadrataCZ)
            assert(GameTooltipTextRight3.fontPath == NS.FrizQuadrataCZ)
        ''')

    def give_wanted(self):
        """Vzácný Thuros v Elwynnu je jediný vzácný tvor pásma 1–20, takže je hledaným tvorem týdne."""
        self.lua.execute('''
            WowfCZ_BestiarData.cards[61] = { "Thuros Lightfingers", "", "rare", "humanoid", 11, 11, { 1429 }, 0,
                "", "", 0, "loot,again,death", {}, 555, "Bývá k vidění na severu Elwynn Forest." }
            WowfCZ_BestiarData.npcs[61] = { 61, "Thuros Lightfingers", 11, 11, 4 }
        ''')

    def test_wanted_poster_bounty_and_world(self):
        self.give_wanted()
        self.assertEqual([w.ref for w in self.lua.eval('NS.Tracker.Weekly()').values()], [61])
        # ve světě: tooltip i červená značka na jmenovce, ještě než ho hráč potká
        lines = self.lua.eval('NS.World.TooltipLines(61)')
        self.assertEqual(lines[1][3], 'Hledá se – odměna!')
        self.assertTrue(lines[1][1].endswith('Thuros Lightfingers'))
        self.lua.execute('''
            UNITS.nameplate1 = { guid = 'Creature-0-1-0-1-61-0000000077', name = 'Thuros Lightfingers' }
            PLATES.nameplate1 = CreateFrame('Frame')
            Fire('NAME_PLATE_UNIT_ADDED', 'nameplate1')
            NS.OpenBestiary()
        ''')
        mark = self.lua.eval('PLATES.nameplate1.WowfCZBestiarMark')
        self.assertTrue(mark.shown)
        self.assertEqual(list(mark.vc.values())[:2], [1, .48])
        # okno: rejstřík Hledá se, plakát se siluetou a jménem
        view = self.lua.eval('NS.Window.view')
        wanted = next(b for b in view.catButtons.values() if b.key == 'wanted')
        wanted.Click(wanted)
        self.assertEqual([i.ref for i in self.lua.eval('NS.Window.view.list').values()], [61])
        self.assertIn('lovecké pečeti: 0', view.summary.text)
        tile = view.tiles[1]
        self.assertEqual((tile.name.text, tile.badge.text), ('Thuros Lightfingers', 'HLEDÁ SE'))
        # zahlédnutý (Stopa), ale neulovený: rytina typu, žádný herní portrét
        self.assertTrue(tile.stamp.shown)
        self.assertFalse(tile.icon.shown)
        self.lua.execute('NS.Window.view:Select(61)')
        rows = [r.text for r in view.detailRows.values() if r.shown]
        self.assertIn('Hledá se – tvor týdne', rows)
        self.assertIn('Bývá k vidění na severu Elwynn Forest.', rows)
        self.assertTrue(any(r.startswith('Odměna: lovecká pečeť.') for r in rows), rows)
        # ulovení v jeho týdnu: pečeť a oznámení; značka na jmenovce zmizí
        self.kill('Creature-0-1-0-1-61-0000000077')
        toast = self.lua.eval('WowfCZ_BestiarToast')
        self.assertEqual(toast.title.text, 'Odměna vyplacena!')
        self.assertIn('lovecká pečeť č. 1', toast.detail.text)
        self.assertEqual(self.lua.eval('NS.Tracker.Seals()'), 1)
        self.assertFalse(mark.shown)
        lines = [l[1] for l in self.lua.eval('NS.World.TooltipLines(61)').values()]
        self.assertFalse(any('Hledaný tvor týdne' in l for l in lines), lines)  # odměna už nečeká
        self.kill('Creature-0-1-0-1-61-0000000078')  # podruhé už pečeť nedostane
        self.assertEqual(self.lua.eval('NS.Tracker.Seals()'), 1)
        self.lua.execute('NS.Window.view:Refresh()')
        self.assertEqual(tile.badge.text, 'ODMĚNA VYPLACENA')

    def test_tiles_hide_undiscovered_names(self):
        self.lua.execute(f'''
            UNITS.mouseover = {{ guid = '{MURLOC}', name = 'Murloc' }}
            Fire('UPDATE_MOUSEOVER_UNIT')
            NS.OpenBestiary()
        ''')
        view = self.lua.eval('NS.Window.view')
        names = {t.name.text for t in view.tiles.values() if t.shown}
        self.assertIn('Neznámý tvor', names)  # Stopa: murloci
        self.assertEqual(sum(t.name.text == 'Neznámý tvor' for t in view.tiles.values() if t.shown), 3)  # kobold i boss
        self.assertNotIn('Kobold', names)
        self.assertEqual(view.summary.text, 'Uloveno 0 z 3 karet (0 %)')
        # hledání podle jména neprozradí neuloveného tvora, podle lokace ano
        self.lua.execute("NS.Window.view.state.query = 'kobold'; NS.Window.view:Refresh()")
        self.assertEqual(len(self.lua.eval('NS.Window.view.list')), 0)
        self.lua.execute("NS.Window.view.state.query = 'elwynn'; NS.Window.view:Refresh()")
        self.assertEqual(len(self.lua.eval('NS.Window.view.list')), 2)
        self.kill(FORAGER)
        self.lua.execute("NS.Window.view.state.query = 'murl'; NS.Window.view:Refresh()")
        self.assertEqual(self.lua.eval('NS.Window.view.list[1].ref'), 1000001)

    def test_card_labels_fit_long_names_and_clear_tooltip_on_reuse(self):
        self.kill(FORAGER)
        self.lua.execute('''
            NS.OpenBestiary()
            local tile = NS.Window.view.tiles[1]
            function tile.name:IsTruncated()
                return (self.text == 'Barrens Giraffe' and self.fontSize == 13)
                    or self.text == 'Extraordinarily Long Creature Name'
            end
            GameTooltip = {
                SetOwner = function(self, owner) self.owner = owner end,
                SetText = function(self, text) self.text = text end,
                Show = function(self) self.shown = true end,
                IsOwned = function(self, owner) return self.owner == owner end,
                Hide = function(self) self.shown = false; self.owner = nil end,
            }
            WowfCZ_BestiarData.cards[1000001][2] = 'Barrens Giraffe'
            NS.Window.view:Render()
        ''')
        tile = self.lua.eval('NS.Window.view.tiles[1]')
        self.assertEqual(tile.name.text, 'Barrens Giraffe')
        self.assertEqual(tile.name.fontSize, 12)
        self.assertTrue(tile.name.wordWrap)
        self.assertEqual(tile.name.maxLines, 2)
        self.lua.execute('''
            WowfCZ_BestiarData.cards[1000001][2] = 'Extraordinarily Long Creature Name'
            NS.Window.view:Render()
            local tile = NS.Window.view.tiles[1]
            tile:GetScript('OnEnter')(tile)
        ''')
        self.assertEqual(tile.name.fontSize, 11)
        self.assertTrue(self.lua.eval('GameTooltip.shown'))
        self.assertEqual(self.lua.eval('GameTooltip.text'), 'Extraordinarily Long Creature Name')
        self.lua.execute("NS.Window.view.state.status = 'missing'; NS.Window.view:Refresh()")
        self.assertEqual(tile.name.text, 'Neznámý tvor')
        self.assertEqual(tile.name.fontSize, 12)
        self.assertEqual(tile.name.fontPath, self.lua.eval('NS.FrizQuadrataCZ'))
        self.assertFalse(self.lua.eval('GameTooltip.shown'))

    def test_filters_and_counts(self):
        self.kill(FORAGER)
        self.lua.execute("Fire('BOSS_KILL', 2747, 'Edwin VanCleef')")
        self.lua.execute("NS.OpenBestiary()")
        view = self.lua.eval('NS.Window.view')
        labels = [b.label.text for b in view.catButtons.values()]
        self.assertEqual(labels[0], 'Všechny tvory')
        self.assertTrue(view.catButtons[1].on)
        self.assertEqual(view.catButtons[1].count.text, '2 / 3')
        self.assertTrue(any(b.label.text == 'Bossové' and b.count.text == '1 / 1' for b in view.catButtons.values()))
        view.statusButtons[3].Click(view.statusButtons[3])
        self.assertEqual([i.ref for i in self.lua.eval('NS.Window.view.list').values()], [1000002])
        view.statusButtons[1].Click(view.statusButtons[1])
        boss_button = next(b for b in view.catButtons.values() if b.key == 'boss')
        boss_button.Click(boss_button)
        self.assertTrue(boss_button.on)
        self.assertFalse(view.catButtons[1].on)
        self.assertEqual([i.ref for i in self.lua.eval('NS.Window.view.list').values()], [639])
        self.assertTrue(view.tiles[1].rarity.shown)
        self.assertTrue(view.tiles[1].rarity.texture.endswith('index_glyphs.tga'))

    def test_slash_toggles_window(self):
        self.lua.execute("SlashCmdList.WOWFCZBESTIAR('')")
        self.assertTrue(self.lua.eval('WowfCZ_BestiarFrame.shown'))
        self.lua.execute("SlashCmdList.WOWFCZBESTIAR('')")
        self.assertFalse(self.lua.eval('WowfCZ_BestiarFrame.shown'))

    def test_minimap_button_opens_bestiary_and_can_be_hidden(self):
        self.lua.execute("Minimap = CreateFrame('Frame'); Minimap:SetSize(140,140); Fire('PLAYER_LOGIN')")
        button = self.lua.eval('WowfCZ_BestiarMinimapButton')
        self.assertTrue(button.shown)
        button.Click(button)
        self.assertTrue(self.lua.eval('WowfCZ_BestiarFrame.shown'))
        button.Click(button)
        self.assertFalse(self.lua.eval('WowfCZ_BestiarFrame.shown'))
        self.lua.execute("SlashCmdList.WOWFCZBESTIAR('minimapa')")
        self.assertFalse(button.shown)
        self.lua.execute("SlashCmdList.WOWFCZBESTIAR('minimapa')")
        self.assertTrue(button.shown)

    def test_settings_category_works_with_hidden_minimap_icon_and_right_click(self):
        self.lua.execute('''
            REGISTERED = 0
            Settings = {
                RegisterCanvasLayoutCategory = function(panel, name)
                    assert(name == 'WoWF.cz – Bestiář')
                    SETTINGS_PANEL = panel
                    return { GetID = function() return 42 end }
                end,
                RegisterAddOnCategory = function(category)
                    assert(category:GetID() == 42)
                    REGISTERED = REGISTERED + 1
                end,
                OpenToCategory = function(id)
                    OPEN_CATEGORY = id
                    SETTINGS_PANEL:Show()
                end,
            }
            SlashCmdList.WOWFCZBESTIAR('minimapa')
            Minimap = CreateFrame('Frame'); Minimap:SetSize(140,140)
            Fire('PLAYER_LOGIN')
            assert(REGISTERED == 1 and WowfCZ_BestiarMinimapButton == nil)

            SETTINGS_PANEL:Show()
            local function Control(key, value)
                for _, frame in ipairs(FRAMES) do
                    if rawget(frame, 'settingKey') == key and rawget(frame, 'settingValue') == value then return frame end
                end
            end
            local toast = Control('toast')
            assert(toast:GetChecked() and Control('plates'):GetChecked() and Control('tooltip'):GetChecked())
            toast:SetChecked(false)
            toast:Click()
            assert(WowfCZ_BestiarDB.settings.toast == false)
            SlashCmdList.WOWFCZBESTIAR('oznameni')
            assert(toast:GetChecked())

            -- tlačítko se vrátí přes záložku Tlačítko (režim u minimapy)
            Control('launcherMode', 'minimap'):Click()
            local icon = WowfCZ_BestiarMinimapButton
            assert(icon:IsShown() and icon.clickTypes[2] == 'RightButtonUp')
            SETTINGS_PANEL:Hide()
            inCombat = true
            icon:Click('RightButton')
            assert(OPEN_CATEGORY == nil and not SETTINGS_PANEL:IsShown())
            assert(printed[#printed]:find('po skončení boje', 1, true))
            inCombat = false
            icon:Click('RightButton')
            assert(OPEN_CATEGORY == 42 and SETTINGS_PANEL:IsShown() and REGISTERED == 1)
            assert(WowfCZ_BestiarFrame == nil)
        ''')

    def test_kill_sound_plays_on_first_kill_and_replaces_toast_sound(self):
        self.lua.execute('''
            SOUND_FILES, GAME_SOUNDS = {}, 0
            function PlaySoundFile(path, channel) SOUND_FILES[#SOUND_FILES + 1] = path; return true, 7 end
            SOUNDKIT = { IG_QUEST_LOG_OPEN = 1 }
            function PlaySound() GAME_SOUNDS = GAME_SOUNDS + 1 end
        ''')
        self.kill(FORAGER)
        self.assertEqual(list(self.lua.eval('SOUND_FILES').values()),
                         [r'Interface\AddOns\WowfCZ_Bestiar\Sounds\ping_60.ogg'])
        self.assertTrue(self.lua.eval('WowfCZ_BestiarToast.shown'))
        self.assertEqual(self.lua.eval('GAME_SOUNDS'), 0)  # oznámení zvuk nezdvojuje
        # druhé zabití téhož druhu v režimu "jen první ulovení" je tiché
        self.lua.execute("now = now + 5")
        self.kill(FORAGER2)
        self.assertEqual(len(self.lua.eval('SOUND_FILES')), 1)
        # každé zabití, jiný zvuk a hlasitost (zaokrouhlí se na předehranou úroveň)
        self.lua.execute('''
            NS.Settings.Set('soundMode', 'all'); NS.Settings.Set('soundType', 'drums')
            NS.Settings.Set('soundVolume', 34)
        ''')
        self.kill('Creature-0-1-0-1-46-0000000009')
        self.assertTrue(self.lua.eval('SOUND_FILES[2]').endswith(r'Sounds\drums_30.ogg'))
        # zvuk, který addon už nemá (psaní do sešitu), padne na výchozí ping; 0 % = ticho
        self.lua.execute("WowfCZ_BestiarDB.settings.soundType = 'writing'")
        self.assertEqual(self.lua.eval("NS.Settings.Get('soundType')"), 'ping')
        self.lua.execute("NS.Settings.Set('soundVolume', 0)")
        self.kill('Creature-0-1-0-1-46-0000000010')
        self.assertEqual(len(self.lua.eval('SOUND_FILES')), 2)

    def test_legacy_hidden_minimap_icon_and_free_launcher(self):
        self.lua.execute('''
            WowfCZ_BestiarDB.settings = { minimap = false }
            Minimap = CreateFrame('Frame'); Minimap:SetSize(140,140)
            UIParent = CreateFrame('Frame'); UIParent:SetSize(1024, 600)
            Fire('PLAYER_LOGIN')
            assert(NS.Settings.Get('launcherMode') == 'hidden' and WowfCZ_BestiarMinimapButton == nil)
            NS.Settings.Set('launcherMode', 'free')
            local b = WowfCZ_BestiarMinimapButton
            assert(b:IsShown() and b.w == 42 and WowfCZ_BestiarDB.settings.minimap == nil)
            SlashCmdList.WOWFCZBESTIAR('minimapa')
            assert(not b:IsShown() and NS.Settings.Get('launcherMode') == 'hidden')
            SlashCmdList.WOWFCZBESTIAR('minimapa')  -- vrátí poslední viditelný režim
            assert(b:IsShown() and NS.Settings.Get('launcherMode') == 'free')
            NS.Settings.Set('launcherSize', 500)
            assert(NS.Settings.Get('launcherSize') == 80 and b.w == 80)
        ''')

    def test_slash_opens_settings_and_selection_glow_follows_settings(self):
        self.lua.execute('''
            Settings = {
                RegisterCanvasLayoutCategory = function(panel) SETTINGS_PANEL = panel
                    return { GetID = function() return 7 end } end,
                RegisterAddOnCategory = function() end,
                OpenToCategory = function(id) OPEN_CATEGORY = id end,
            }
            SlashCmdList.WOWFCZBESTIAR('nastaveni')
            assert(OPEN_CATEGORY == 7)
        ''')
        self.kill(FORAGER)
        self.lua.execute('''
            NS.OpenBestiary(1000001)
            local tile
            for _, t in ipairs(NS.Window.view.tiles) do if t.ref == 1000001 then tile = t end end
            assert(tile and tile.selectionEdges[1]:IsShown())
            assert(tile.selectionEdges[1].vc[1] == 1 and tile.selectionEdges[1].vc[3] == .12)  -- zlatá
            NS.Settings.Set('selectionColor', 'blue')
            assert(tile.selectionEdges[1].vc[3] == 1)
            NS.Settings.Set('selectionGlow', false)
            assert(not tile.selectionEdges[1]:IsShown())
            assert(not tile.halos[1]:IsShown())
            PLAYER_FACTION = 'Horde'
            function UnitFactionGroup() return PLAYER_FACTION end
            NS.Settings.Set('factionGlow', true)
            assert(tile.halos[1]:IsShown() and tile.halos[1].vc[1] == 1 and tile.halos[1].vc[2] == .16)
        ''')

    def test_minimap_tooltip_uses_czech_font_on_both_lines(self):
        self.lua.execute('''
            Minimap = CreateFrame('Frame'); Minimap:SetSize(140,140); Fire('PLAYER_LOGIN')
            GameTooltip=CreateFrame('GameTooltip')
            function GameTooltip:GetName() return 'GameTooltip' end
            function GameTooltip:NumLines() return 2 end
            GameTooltipTextLeft1=CreateFrame('FontString')
            GameTooltipTextLeft2=CreateFrame('FontString')
            local button=WowfCZ_BestiarMinimapButton
            button.scripts.OnEnter(button)
            WowfCZVoice=nil
            assert(GameTooltipTextLeft1.fontPath==NS.FrizQuadrataCZ)
            assert(GameTooltipTextLeft2.fontPath==NS.FrizQuadrataCZ)
        ''')

    def test_boss_filter_orders_encounters_and_preserves_unassigned_bosses(self):
        self.lua.execute('''
            local d = WowfCZ_BestiarData
            d.cards[640] = { "First boss", "", "boss", "humanoid", 99, 99, {}, 0, "", "", 2741 }
            d.cards[641] = { "Other boss", "", "boss", "humanoid", 1, 1, {1429}, 0, "", "", 2750 }
            d.cards[642] = { "World boss", "", "boss", "humanoid", 1, 1, {1429}, 0, "", "", 0 }
            d.instances = { [36] = { "Deadmines", "party" }, [33] = { "Shadowfang Keep", "party" } }
            d.bossInstances = { [639] = { 36, 6000 }, [640] = { 36, 0 }, [641] = { 33, 2000 } }
            inInstance = true
            function GetInstanceInfo()
                if inInstance then return "Deadmines", "party", nil, nil, nil, nil, nil, 36 end
                return "Elwynn Forest", "none"
            end
            options = {}
            local menuFont
            function CreateFont()
                assert(not menuFont, 'Reuse the font for all boss filter rows')
                menuFont = {SetFont=function(self, font, size, flags)
                    assert(font==NS.FrizQuadrataCZ and size==14 and flags=='')
                    self.ready = true
                end}
                return menuFont
            end
            MenuUtil = { CreateContextMenu = function(button, generate)
                assert(menuFont and menuFont.ready)
                generate(button, {
                    SetScrollMode = function() end,
                    CreateTitle = function() end,
                    CreateRadio = function(_, text, _, activate, value)
                        options[text] = function() activate(value) end
                        return { AddInitializer = function(_, initialize)
                            local label = {
                                SetFont=function() error("Use of function 'SetFont' is disallowed (Call).") end,
                                SetFontObject=function(self, font)
                                    assert(font==menuFont and font.ready)
                                    self.localized = true
                                end,
                            }
                            initialize({fontString=label})
                            assert(label.localized)
                        end }
                    end,
                })
            end }
            NS.OpenBestiary()
            v = NS.Window.view
            v.state.category = "boss"
            v:Refresh()
        ''')
        def refs():
            return [item.ref for item in self.lua.eval('v.list').values()]

        self.assertEqual(refs(), [640, 639, 641, 642])
        self.lua.execute('''
            for _, frame in ipairs(FRAMES) do
                if type(frame.label) == "table" and frame.label.text == "Všechny instance" then
                    bossFilter = frame
                    bossFilter:Click()
                    break
                end
            end
            options.Deadmines()
            v.state.zoneOnly = true
            v:Refresh()
        ''')
        self.assertEqual(refs(), [640, 639])
        boss_filter = self.lua.globals().bossFilter
        self.assertEqual(boss_filter.label.text, 'Deadmines')
        arrow = next(t for t in boss_filter.textures.values() if t.texture.endswith('index_glyphs.tga'))
        self.assertEqual(tuple(arrow.tex_coord.values()), (.5, .75, .75, 1))
        self.assertEqual(self.lua.eval('v.summary.text'), 'Uloveno 0 z 2 karet (0 %)')
        self.assertEqual(self.lua.eval('v.catButtons[1].count.text'), '0 / 6')
        self.lua.execute('options["Všichni bossové"]()')
        self.assertEqual(refs(), [640, 639])
        self.lua.execute('inInstance = false; Fire("ZONE_CHANGED_NEW_AREA")')
        self.assertEqual(refs(), [642])
        self.lua.execute('v.state.zoneOnly = false; options["Bez přiřazené instance"]()')
        self.assertEqual(refs(), [642])
        self.lua.execute('v.state.query = "deadmines"; v:Reveal(639)')
        self.assertIsNone(self.lua.eval('v.state.bossInstance'))
        self.assertEqual(self.lua.eval('v.state.selected'), 639)
        self.assertIn('Deadmines', [row.text for row in self.lua.eval('v.detailRows').values() if row.shown])

    def test_window_uses_player_faction_skin_on_open(self):
        self.lua.execute("function UnitFactionGroup(unit) assert(unit == 'player'); return PLAYER_FACTION end")
        for faction, filename in [
            (None, 'book_background.tga'),
            ('Horde', 'book_background_horde.tga'),
            ('Alliance', 'book_background.tga'),
        ]:
            with self.subTest(faction=faction):
                self.lua.globals().PLAYER_FACTION = faction
                self.lua.execute('NS.OpenBestiary()')
                self.assertTrue(self.lua.eval('NS.Window.frame.textures[1].texture').endswith('\\' + filename))
                self.assertTrue((ADDON / 'Art' / filename).is_file())
                self.lua.execute('NS.OpenBestiary()')

    def test_many_hidden_variants_are_summarized_after_loot(self):
        self.lua.execute('''
            for i=1,60 do
                WowfCZ_BestiarData.npcs[300+i] = {1000001, 'Secret variant '..i, 20, 20, 0}
            end
        ''')
        self.kill(FORAGER)
        self.lua.execute('NS.OpenBestiary(1000001)')
        rows = [r.text for r in self.lua.eval('NS.Window.view.detailRows').values() if r.shown]
        variants = next(r for r in rows if 'Dosud neobjevené varianty:' in r)
        self.assertNotIn('???', variants)
        self.assertNotIn('Secret variant', variants)
        self.assertLess(len(variants.splitlines()), 6)
        self.assertLess(rows.index('Kořist z tvých lovů'), rows.index(variants))

    def test_painted_portrait_is_only_visible_after_unlock(self):
        self.lua.execute('NS.OpenBestiary(1000001)')
        view = self.lua.eval('NS.Window.view')
        self.assertEqual(view.detailIcon.vc[4], 0)
        self.assertNotIn('portrait_', view.detailIcon.texture)
        self.kill(FORAGER)
        self.lua.execute('NS.Window.view:Refresh()')
        self.assertTrue(view.detailIcon.texture.endswith('portrait_murloc.tga'))
        self.assertEqual(view.detailIcon.vc[4], 1)
        self.lua.execute('NS.Window.view:Select(nil)')
        self.assertTrue(view.detailPlate.shown)
        self.assertFalse(view.detailIcon.shown)
        self.assertFalse(any(r.shown for r in view.detailRules.values()))

    def test_npc_model_beats_generic_family_illustration(self):
        # konkrétní NPC vypadá jinak než obecný murlok: živý portrét z modelu má přednost
        self.lua.execute('WowfCZ_BestiarData.cards[1000001][14] = 4321; NS.OpenBestiary(1000001)')
        self.kill(FORAGER)
        self.lua.execute('NS.Window.view:Refresh()')
        view = self.lua.eval('NS.Window.view')
        self.assertEqual(view.detailIcon.portrait, 4321)
        self.assertNotIn('portrait_murloc', view.detailIcon.texture or '')
        self.assertEqual(view.tiles[1].icon.portrait, 4321)

    def test_exported_portrait_is_hidden_then_desaturated_then_colored(self):
        self.lua.execute("WowfCZ_BestiarData.portraits = {[1000001] = true}; NS.OpenBestiary(1000001)")
        view = self.lua.eval('NS.Window.view')
        self.assertNotIn('portrait_1000001.blp', view.detailIcon.texture)
        self.assertTrue(view.tiles[1].icon.texture.endswith('unknown_silhouettes.tga'))
        self.lua.execute(f'''
            UNITS.mouseover = {{ guid = '{MURLOC}', name = 'Murloc' }}
            Fire('UPDATE_MOUSEOVER_UNIT')
            NS.Window.view:Refresh()
        ''')
        self.assertTrue(view.detailIcon.texture.endswith('portrait_1000001.blp'))
        self.assertTrue(view.detailIcon.desaturated)
        self.assertTrue(view.tiles[1].icon.desaturated)
        self.assertEqual(view.tiles[1].name.text, "Neznámý tvor")
        self.kill(FORAGER)
        self.lua.execute('NS.Window.view:Refresh()')
        self.assertTrue(view.detailIcon.texture.endswith('portrait_1000001.blp'))
        self.assertEqual(view.tiles[1].icon.texture, view.detailIcon.texture)
        self.assertFalse(view.detailIcon.desaturated)
        self.assertFalse(view.tiles[1].icon.desaturated)

    def test_unknown_silhouettes_follow_menu_category(self):
        categories = ('beast', 'humanoid', 'undead', 'demon', 'dragonkin', 'elemental', 'giant',
                      'mechanical', 'critter', 'other', 'rare', 'boss', 'legacy', 'beast')
        self.lua.execute('''
            local categories = ...
            WowfCZ_BestiarData.cards = {}
            for i, category in ipairs(categories) do
                WowfCZ_BestiarData.cards[1000100+i] = { 'Creature '..i, '', category, 'humanoid', i, i, {}, 0, '', '', 0 }
            end
            NS.OpenBestiary()
        ''', self.lua.table_from(categories))
        view = self.lua.eval('NS.Window.view')
        for tile_index, glyph in enumerate((*range(1, 13), 10, 1), start=1):
            tile = view.tiles[tile_index]
            x, y = glyph % 4, glyph // 4
            self.assertTrue(tile.icon.texture.endswith('unknown_silhouettes.tga'))
            self.assertEqual(tuple(tile.icon.tex_coord.values()), (x/4, (x+1)/4, y/4, (y+1)/4))
            self.assertTrue(tile.paper.desaturated)
            # vzácné tvory zná hráč z plakátů "Hledá se", ostatní neobjevené se neprozradí
            self.assertEqual(tile.name.text, 'Creature 11' if tile_index == 11 else 'Neznámý tvor')
        boss_button = next(b for b in view.catButtons.values() if b.key == 'boss')
        boss_button.Click(boss_button)
        self.assertEqual(tuple(view.tiles[1].icon.tex_coord.values()), (0, .25, .75, 1))

    def test_book_fits_small_viewport_and_resizes(self):
        self.lua.execute('''
            UIParent = CreateFrame('Frame')
            UIParent:SetSize(1024, 600)
            NS.OpenBestiary()
        ''')
        frame = self.lua.eval('NS.Window.frame')
        self.assertLessEqual(frame.w * frame.scale, 1000)
        self.assertLessEqual(frame.h * frame.scale, 576)
        self.lua.execute("UIParent:SetSize(1920, 1080); Fire('DISPLAY_SIZE_CHANGED')")
        self.assertEqual(frame.scale, 1)

    def test_reveal_and_filter_across_book_pages(self):
        self.lua.execute('''
            for i=1,25 do
                WowfCZ_BestiarData.cards[2000000+i] = { 'Creature '..i, '', 'humanoid', 'humanoid', 20+i, 20+i, {}, 0, '', '', 0 }
                WowfCZ_BestiarData.npcs[200+i] = { 2000000+i, 'Creature '..i, 20+i, 20+i, 0 }
            end
            NS.OpenBestiary(2000025)
        ''')
        view = self.lua.eval('NS.Window.view')
        self.assertEqual(view.state.page, 2)
        self.assertIn(2000025, [t.ref for t in view.tiles.values() if t.shown])
        self.lua.execute("NS.Window.view.state.query = 'no matches'; NS.Window.view:Refresh()")
        self.assertEqual(view.state.page, 1)
        self.assertFalse(any(t.shown for t in view.tiles.values()))


# Kronika s moduly (WowfCZKronika.RegisterPanel): atrapa knihy, která si pamatuje přihlášený modul a otevření
FAKE_KRONIKA = r'''
KRONIKA = { opened = {}, shown = false }
WowfCZKronika = {
    RegisterPanel = function(spec) KRONIKA.spec = spec; return true end,
    Open = function(open) KRONIKA.opened[#KRONIKA.opened + 1] = open; KRONIKA.shown = true end,
    PanelShown = function(id) return KRONIKA.shown and id == "bestiary" end,
    Toggle = function() KRONIKA.shown = not KRONIKA.shown end,
}
'''


@unittest.skipIf(LuaRuntime is None, "Requires lupa")
class KronikaTabTests(unittest.TestCase):
    """S Kronikou je bestiář záložkou v její knize: stejné okno, otevírá se přes knihu, tlačítko je skryté."""

    def setUp(self):
        ViewTests.load(self, FAKE_KRONIKA)
        self.lua.execute('''
            BOOK = CreateFrame("Frame")
            KIT = { Close = function() KRONIKA.shown = false end, AttachDrag = function(region) KRONIKA.drag = region end }
        ''')

    def test_registers_as_book_tab_with_the_same_window(self):
        self.lua.execute('''
            local spec = KRONIKA.spec
            assert(NS.InKronika and spec.id == "bestiary" and spec.title == "Bestiář" and spec.after == "legends")
            local panel = spec.Create(BOOK, KIT)
            assert(panel == WowfCZ_BestiarPanel and panel.w == 1200 and panel.h == 800 and panel.scale == 1536 / 1200)
            assert(KRONIKA.drag == panel and NS.Window.frame == panel and WowfCZ_BestiarFrame == nil)
            panel.closeButton:Click()
            assert(not KRONIKA.shown)
        ''')

    def test_toast_and_slash_open_the_book_tab_on_the_card(self):
        self.lua.execute('''
            local panel = KRONIKA.spec.Create(BOOK, KIT)
            UNITS.mouseover = { guid = "%s", name = "Murloc" }
            Fire("UPDATE_MOUSEOVER_UNIT")
        ''' % MURLOC)
        self.kill(FORAGER)
        self.lua.execute('''
            WowfCZ_BestiarToast:Click()
            local open = KRONIKA.opened[#KRONIKA.opened]
            assert(open.panel == "bestiary" and open.bestiary == 1000001)
            KRONIKA.spec.Show(NS.Window.frame, open) -- kniha ukáže záložku s kartou
            assert(NS.Window.view.state.selected == 1000001 and NS.BestiaryShown())
            SlashCmdList.WOWFCZBESTIAR("")  -- otevřený bestiář /bestiar zavře
            assert(not KRONIKA.shown)
            SlashCmdList.WOWFCZBESTIAR("")
            assert(KRONIKA.shown and KRONIKA.opened[#KRONIKA.opened].panel == "bestiary"
                and KRONIKA.opened[#KRONIKA.opened].bestiary == nil)
        ''')

    def test_launcher_is_hidden_unless_chosen(self):
        self.lua.execute('''
            Minimap = CreateFrame("Frame"); Minimap:SetSize(140, 140)
            Fire("PLAYER_LOGIN")
            assert(NS.Settings.Get("launcherMode") == "hidden" and WowfCZ_BestiarMinimapButton == nil)
            NS.Settings.Set("launcherMode", "minimap")
            local button = WowfCZ_BestiarMinimapButton
            assert(button and button:IsShown())
            button:Click()
            assert(KRONIKA.shown and KRONIKA.opened[1].panel == "bestiary")
        ''')

    def kill(self, guid):
        ViewTests.kill(self, guid)


if __name__ == '__main__':
    unittest.main()
