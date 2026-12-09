----------------------------------------------------------------------
-- WoWF.cz – Bestiář: obsah okna (docs/bestiary-proposal.md, fáze 2). Kreslí do předaného rámu, takže stejný
-- pohled půjde vložit do samostatného okna (Standalone.lua) i jako záložka do Kroniky.
--
--   vlevo   rejstřík kategorií s počty (ulovené / všechny)
--   uprostřed průběh sbírky, filtry a mřížka karet (kolečko myši listuje)
--   vpravo  detail karty: stupeň a cesta k dalšímu, první lov, zabil tě, texty kronikáře podle stupně,
--           varianty (ulovené / stopa / ?), kořist z vlastní zkušenosti
-- Malované ilustrace pro dostupné druhy; u ostatních zůstává drobná typová ikona.
----------------------------------------------------------------------

local ADDON, ns = ...
ns = ns or {}
local V = {}
ns.View = V

-- Paleta "deník přírodovědce": inkoust na slonovinovém papíře, matná mosaz a světlý text na tmavé kůži.
local GOLD, TEXT, MUTED = { .34, .12, .07 }, { .16, .11, .065 }, { .32, .25, .17 }
local LIGHT, BRASS = { .96, .90, .79 }, { 1, .82, .46 }
local INK_GLYPH, SEEN_GLYPH = { .40, .30, .19, 1 }, { .54, .40, .25, .8 }
local ART = "Interface\\AddOns\\WowfCZ_Bestiar\\Art\\"
local FONT = ns.FrizQuadrataCZ or "Interface\\AddOns\\WowfCZ_Bestiar\\Fonts\\FRIZQT__.ttf"
local bossMenuFont
local GLYPHS = { all=0, wanted=13, beast=1, humanoid=2, undead=3, demon=4, dragonkin=5,
    elemental=6, giant=7, mechanical=8, critter=9, other=10, rare=11, boss=12, search=13, chevron=14, lock=15 }
local PORTRAITS = {
    beast = { Murloc="murloc", Wolf="wolf", Boar="boar", Bear="bear" },
    humanoid = { Murloc="murloc", Quilboar="quilboar", Centaur="centaur", Kobold="kobold" },
    undead = { Skeleton="skeleton" },
}
-- Malovaný portrét karty (web ho maluje podle renderu herního modelu)
local function Portrait(card, ref)
    local portraitsByRef = WowfCZ_BestiarData and WowfCZ_BestiarData.portraits
    if portraitsByRef and portraitsByRef[ref] then
        return ART .. "portrait_" .. ref .. ".blp"
    end
end

-- Obecná ilustrace čeledi: jen když karta nemá vlastní portrét ani model, protože konkrétní NPC vypadá jinak
local function FamilyPortrait(card)
    local portraits = PORTRAITS[card[4]]
    local name = portraits and portraits[card[1]]
    if name then return ART .. "portrait_" .. name .. ".tga" end
end

local function TintPortrait(texture, stage)
    local seen = stage == 1
    local brightness = seen and .70 or 1
    texture:SetDesaturated(seen)
    texture:SetVertexColor(brightness, brightness, brightness, 1)
end

-- Živý portrét z klienta podle modelu tvora (card[14] = display ID z webu) pro ulovené karty bez malované
-- ilustrace. Herní portrét je čtverec i s pozadím v syrových barvách: tónuje se do sépie, aby na pergamenu
-- působil jako stará rytina. Neulovený tvor portrét nemá (rytina siluety podle typu, jako ostatní karty) -
-- ztmavený herní portrét vypadal jako šedá maska, ne jako tajemství.
local SEPIA = { .93, .78, .58 }
local function LivePortrait(texture, card, stage)
    local display = card[14]
    if stage < 2 or type(display) ~= "number" or display <= 0
        or type(SetPortraitTextureFromCreatureDisplayID) ~= "function" then
        return false
    end
    if not pcall(SetPortraitTextureFromCreatureDisplayID, texture, display) then return false end
    texture:SetTexCoord(.08, .92, .08, .92)
    texture:SetDesaturated(true)
    texture:SetVertexColor(SEPIA[1], SEPIA[2], SEPIA[3], 1)
    return true
end
ns.LivePortrait = LivePortrait

local function SetGlyph(t, key, color, atlas)
    t:SetTexture(ART .. (atlas or "index_glyphs.tga"))
    t:SetDesaturated(color ~= nil)
    t:SetVertexColor(unpack(color or { 1, 1, 1, 1 }))
    local n=GLYPHS[key] or GLYPHS.other
    local x,y=n%4,math.floor(n/4)
    t:SetTexCoord(x/4,(x+1)/4,y/4,(y+1)/4)
end

local function Glyph(parent, key, size, color)
    local t=parent:CreateTexture(nil,"ARTWORK",nil,2)
    t:SetSize(size,size); SetGlyph(t,key,color)
    return t
end

local COLS, ROWS = 5, 3
local TILE_W, TILE_H, GAP = 98, 135, 9
local TILE_LABEL_H, TILE_LABEL_FONT = 35, 13
local GRID_X, GRID_Y = 244, -189
local GRID_WIDTH = COLS * (TILE_W + GAP) - GAP
local FILTER_Y, FILTER_H = -142, 30
local PROGRESS_INSET = 4
local RARITY = { elite = { .95, .72, .30 }, rare = { .62, .84, .98 }, boss = { .95, .39, .27 } }
-- Rám a štítek nesou stupeň poznání, drobný kosočtverec nahoře vzácnost.
local CARD_STYLE = {
    [0] = { frame={ .63,.59,.53 }, paper={ .75,.75,.75 }, plate={ .27,.22,.17 }, ink={ .92,.84,.69 }, metal=true },
    [1] = { frame={ .84,.69,.46 }, paper={ 1,.90,.74 }, plate={ .43,.30,.19 }, ink={ 1,.89,.68 }, metal=true },
    [2] = { frame={ .94,.84,.67 }, paper={ .97,.87,.68 }, plate={ .88,.74,.51 }, ink={ .19,.11,.06 } },
    [3] = { frame={ .78,.98,1 }, paper={ .60,.82,.79 }, plate={ .70,.82,.76 }, ink={ .10,.22,.18 }, metal=true },
    [4] = { frame={ 1,.98,.84 }, paper={ .90,.83,.50 }, plate={ 1,.90,.62 }, ink={ .24,.12,.04 } },
}
local MONTHS = "%d. %d. %d"

local function Data() return WowfCZ_BestiarData end
local function T() return ns.Tracker end

local function Text(parent, size, color, width, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(FONT, size, "")
    fs:SetTextColor(unpack(color or TEXT))
    fs:SetJustifyH("LEFT"); fs:SetJustifyV("TOP")
    if width then fs:SetWidth(width) end
    return fs
end

-- Tři díly drží šířku ozdobných konců i u úzké šipky nebo dlouhé kategorie.
local function Plaque(parent, layer, sublevel, cap)
    local l=parent:CreateTexture(nil,layer,nil,sublevel)
    local r=parent:CreateTexture(nil,layer,nil,sublevel)
    local m=parent:CreateTexture(nil,layer,nil,sublevel)
    for _, t in ipairs({l,m,r}) do t:SetTexture(ART.."index_plaque.tga") end
    l:SetPoint("TOPLEFT"); l:SetPoint("BOTTOMLEFT"); l:SetWidth(cap)
    r:SetPoint("TOPRIGHT"); r:SetPoint("BOTTOMRIGHT"); r:SetWidth(cap)
    m:SetPoint("TOPLEFT",l,"TOPRIGHT"); m:SetPoint("BOTTOMRIGHT",r,"BOTTOMLEFT")
    l:SetTexCoord(0,.0625,0,1); m:SetTexCoord(.0625,.9375,0,1); r:SetTexCoord(.9375,1,0,1)
    return {l,m,r}
end

local function Tint(parts, r, g, b, a)
    for _, t in ipairs(parts) do t:SetVertexColor(r,g,b,a or 1) end
end

local function SkinButton(b, height)
    b.plate = Plaque(b,"BACKGROUND",1,height*.40)
    b.shine = Plaque(b,"BACKGROUND",2,height*.40)
    Tint(b.plate, 1, .91, .77)
    for _, t in ipairs(b.shine) do t:SetBlendMode("ADD") end
    function b:Paint()
        local alpha = self.on and .75 or self.hover and .42 or 0
        Tint(self.shine, 1, .77, .38, alpha)
        self.label:SetTextColor(unpack(self.on and BRASS or LIGHT))
    end
    function b:SetOn(on) self.on=on; self:Paint() end
    b:SetScript("OnEnter",function(self) self.hover=true; self:Paint() end)
    b:SetScript("OnLeave",function(self) self.hover=false; self:Paint() end)
    b:Paint()
end

local function Button(parent, label, width, height, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    b.label = Text(b, 13, LIGHT)
    b.label:SetPoint("LEFT", 4, 0); b.label:SetPoint("RIGHT", -4, 0)
    b.label:SetJustifyH("CENTER"); b.label:SetJustifyV("MIDDLE"); b.label:SetWordWrap(false)
    b.label:SetText(label)
    b:SetScript("OnClick", onClick)
    SkinButton(b,height)
    return b
end

function V.Title(parent)
    local title = Text(parent, 29, BRASS)
    title:SetPoint("TOP",0,-16); title:SetText("Bestiář Azerothu")
end

function V.BookFrame(parent, close, scale)
    local alliance = UnitFactionGroup and UnitFactionGroup("player") == "Alliance"
    local bookArt = ART .. (alliance and "book_background.tga" or "book_background_horde.tga")
    local skin = "Interface\\AddOns\\WowfCZ_Kronika\\Art\\Skin\\book_"
    local journalArt = skin .. (alliance and "background_alliance.tga" or "background.tga")
    local width, height = parent:GetWidth(), parent:GetHeight()
    local left, top, right, bottom = 23, 58, width-22, height-18
    local u0, u1, v0, v1 = 12/width, (width-14)/width, 59/height, (height-19)/height

    local frame = parent:CreateTexture(nil, "BACKGROUND")
    frame:SetTexture(journalArt)
    frame:SetAllPoints()

    -- Nad kovovou lištou se mění vazba knihy. Zakryjeme konec původní stuhy sousedním výřezem lišty.
    local rail = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
    rail:SetTexture(journalArt)
    rail:SetPoint("TOPLEFT", 375, -774)
    rail:SetSize(44, height-776)
    rail:SetTexCoord(314/width, 358/width, 774/height, (height-2)/height)

    local paintedBook = parent:CreateTexture(nil, "BACKGROUND", nil, 2)
    paintedBook:SetTexture(bookArt)
    paintedBook:SetPoint("TOPLEFT", left, -top)
    paintedBook:SetPoint("BOTTOMRIGHT", right-width, height-bottom)
    paintedBook:SetTexCoord(u0, u1, v0, v1)
    local mask = parent:CreateMaskTexture(nil, "BACKGROUND")
    mask:SetTexture(ART .. (alliance and "journal_inset_alliance.tga" or "journal_inset_horde.tga"),
        "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(parent)
    paintedBook:AddMaskTexture(mask)

    -- Vrstva je vyříznutá z vlastní malby knihy, aby ztlumila žlutou jen na pergamenu.
    local paperLeft = 234
    local paper = parent:CreateTexture(nil, "BACKGROUND", nil, 3)
    paper:SetTexture(bookArt)
    paper:SetPoint("TOPLEFT", paperLeft, -top)
    paper:SetPoint("BOTTOMRIGHT", right-width, height-bottom)
    paper:SetTexCoord(u0+(u1-u0)*(paperLeft-left)/(right-left), u1, v0, v1)
    paper:SetDesaturated(true)
    paper:SetVertexColor(1, .97, .91, .40)
    paper:AddMaskTexture(mask)

    local title = Text(parent, 23, { 1, .83, .36 })
    title:SetPoint("TOPLEFT", 104/scale, -11/scale)
    title:SetText("Bestiář Azerothu")
    local subtitle = Text(parent, 16, { .74, .69, .59 })
    subtitle:SetPoint("TOPLEFT", 104/scale, -43/scale)
    subtitle:SetText("Záznamy o tvorech a bestiích Azerothu")

    local closeButton = CreateFrame("Button", nil, parent)
    closeButton:SetPoint("TOPLEFT", 1478/scale, -16/scale)
    closeButton:SetSize(40/scale, 41/scale)
    local closeArt = closeButton:CreateTexture(nil, "ARTWORK")
    closeArt:SetTexture(skin .. "close.tga")
    closeArt:SetAllPoints()
    closeButton:SetScript("OnEnter", function() closeArt:SetVertexColor(1.3, 1.3, 1.3) end)
    closeButton:SetScript("OnLeave", function() closeArt:SetVertexColor(1, 1, 1) end)
    closeButton:SetScript("OnClick", close)
    parent.closeButton = closeButton

    local settings = Button(parent, "Nastavení", 108, 27, function() ns.OpenSettings() end)
    settings:SetPoint("RIGHT", closeButton, "LEFT", -14, 0)
    parent.settingsButton = settings
end

local function Levels(lo, hi)
    if (lo or 0) == 0 and (hi or 0) == 0 then return nil end
    if lo and hi and lo > 0 and hi > 0 and lo ~= hi then return lo .. "–" .. hi end
    return tostring((hi and hi > 0) and hi or lo)
end

local function ZoneNames(card, limit)
    local D, out = Data(), {}
    for i, z in ipairs(card[7] or {}) do
        if i > (limit or 3) then break end
        out[#out + 1] = D.zones[z] or ("#" .. z)
    end
    return table.concat(out, ", ")
end

local function CardName(card, stage)
    -- vzácné tvory zná každý z plakátů "Hledá se"
    if stage >= 2 or card[3] == "rare" then return card[2] ~= "" and card[2] or card[1] end
    return "Neznámý tvor"
end

local function Date(t)
    if not t then return "" end
    local d = date("*t", t)
    return string.format(MONTHS, d.day, d.month, d.year)
end

local function Rarity(card)
    if RARITY[card[3]] then return RARITY[card[3]] end
    if bit and bit.band and bit.band(card[8] or 0, 2) > 0 then return RARITY.elite end
end

local function ItemIcon(item)
    local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    local ok, icon = pcall(fn, item)
    return ok and icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function ItemName(item)
    local fn = (C_Item and C_Item.GetItemNameByID) or GetItemInfo
    local ok, name = pcall(fn, item)
    return ok and name or ("Předmět #" .. item)
end

----------------------------------------------------------------------
-- seznam karet podle filtrů
----------------------------------------------------------------------

-- Hledá se: hledaní tvorové týdne a vzácní tvorové lokace, kde hráč stojí
local function Wanted(ref, card, zone)
    if T().IsWeekly(ref) then return true end
    if card[3] ~= "rare" or not zone then return false end
    for _, z in ipairs(card[7] or {}) do if z == zone then return true end end
    return false
end

local function Matches(state, ref, card, st, instance)
    if state.category == "wanted" then
        if not Wanted(ref, card, state.zone) then return false end
    elseif state.category and card[3] ~= state.category then return false end
    if state.category == "boss" and state.bossInstance and (instance and instance[1] or 0) ~= state.bossInstance then
        return false
    end
    if state.status == "found" and st.stage < 2 then return false end
    if state.status == "missing" and st.stage >= 2 then return false end
    if state.zoneOnly then
        local found
        if instance and instance[1] > 0 then
            found = instance[1] == state.instanceMap
        elseif not state.instanceMap or (not instance and card[3] ~= "boss") then
            for _, z in ipairs(card[7] or {}) do if z == state.zone then found = true break end end
        end
        if not found then return false end
    end
    local q = state.query
    if q ~= "" then
        -- jméno prozradí hledání jen u ulovených karet; lokace u všech (hledáš, co v ní žije)
        local hay = (ZoneNames(card, 12)):lower()
        if instance then hay = hay .. " " .. Data().instances[instance[1]][1]:lower() end
        if st.stage >= 2 or card[3] == "rare" then hay = hay .. " " .. card[1]:lower() .. " " .. (card[2] or ""):lower() end
        if not hay:find(q, 1, true) then return false end
    end
    return true
end

function V.List(state)
    local D, out, counts, instanceCounts = Data(), {}, {}, {}
    if not D or not T() then return out, counts, instanceCounts end
    for ref, card in pairs(D.cards) do
        local st = T().CardState(ref)
        if st then
            local instance = D.bossInstances and D.bossInstances[ref]
            local c = counts[card[3]] or { found = 0, total = 0 }
            counts[card[3]] = c
            c.total = c.total + 1
            if st.stage >= 2 then c.found = c.found + 1 end
            if card[3] == "boss" then
                local map = instance and instance[1] or 0
                local bucket = instanceCounts[map] or { found = 0, total = 0 }
                instanceCounts[map] = bucket
                bucket.total = bucket.total + 1
                if st.stage >= 2 then bucket.found = bucket.found + 1 end
            end
            if Wanted(ref, card, state.zone) then
                local w = counts.wanted or { found = 0, total = 0, wanted = true }
                counts.wanted = w
                w.total = w.total + 1
                if st.stage >= 2 then w.found = w.found + 1 end
            end
            if Matches(state, ref, card, st, instance) then
                out[#out + 1] = { ref = ref, card = card, st = st, instance = instance }
            end
        end
    end
    -- Bossové v pořadí instance a souboje. Ostatní objevené napřed, pak podle úrovně.
    local wanted = state.category == "wanted"
    table.sort(out, function(a, b)
        if state.category == "boss" then
            local ai, bi = a.instance, b.instance
            if (ai ~= nil) ~= (bi ~= nil) then return ai ~= nil end
            if ai and bi then
                if ai[1] ~= bi[1] then
                    local an, bn = D.instances[ai[1]][1], D.instances[bi[1]][1]
                    if an ~= bn then return an < bn end
                    return ai[1] < bi[1]
                end
                if ai[2] ~= bi[2] then return ai[2] < bi[2] end
            end
        end
        if wanted then  -- hledaní tvorové týdne napřed, od nejnižšího pásma
            local wa, wb = T().IsWeekly(a.ref), T().IsWeekly(b.ref)
            if (wa ~= nil) ~= (wb ~= nil) then return wa ~= nil end
            if wa and wb then return wa.lo < wb.lo end
        end
        local sa, sb = math.min(a.st.stage, 2), math.min(b.st.stage, 2)
        if sa ~= sb then return sa > sb end
        local la, lb = a.card[5] or 0, b.card[5] or 0
        if la == 0 then la = 999 end
        if lb == 0 then lb = 999 end
        if la ~= lb then return la < lb end
        return a.card[1] < b.card[1]
    end)
    return out, counts, instanceCounts
end

----------------------------------------------------------------------
-- dlaždice v mřížce
----------------------------------------------------------------------

local function Texture(parent, layer, sublevel, file)
    local t = parent:CreateTexture(nil, layer, nil, sublevel)
    if file then t:SetTexture(ART..file..".tga") end
    return t
end

local function UpdateTileTooltip(tile)
    if not GameTooltip then return end
    if tile.hover and tile.name:IsTruncated() then
        GameTooltip:SetOwner(tile, "ANCHOR_RIGHT")
        GameTooltip:SetText(tile.name:GetText(), 1, .90, .70, 1, true)
        if ns.UseFrizTooltip then ns.UseFrizTooltip(GameTooltip) end
        GameTooltip:Show()
    elseif GameTooltip:IsOwned(tile) then
        GameTooltip:Hide()
    end
end

-- Okraj vybrané karty: jasná linka a šest průsvitných prstenců (barva se nenásobí zlatou texturou).
-- Textury vzniknou jednou s dlaždicí; při výběru se jen přebarví a ukážou.
local function CreateSelectionEdges(tile)
    local edges = {}
    for ring = 0, 6 do
        local width = ring == 0 and 2 or 1
        local alpha = ring == 0 and .95 or .42 * ((7 - ring) / 6) ^ 2
        for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
            local edge = tile:CreateTexture(nil, "OVERLAY", nil, -1)
            edge:SetColorTexture(1, 1, 1, 1)
            edge:SetBlendMode("ADD")
            if side == "TOP" then
                edge:SetPoint("TOPLEFT", -ring, ring); edge:SetPoint("TOPRIGHT", ring, ring); edge:SetHeight(width)
            elseif side == "BOTTOM" then
                edge:SetPoint("BOTTOMLEFT", -ring, -ring); edge:SetPoint("BOTTOMRIGHT", ring, -ring); edge:SetHeight(width)
            elseif side == "LEFT" then
                edge:SetPoint("TOPLEFT", -ring, ring - width); edge:SetPoint("BOTTOMLEFT", -ring, -ring + width)
                edge:SetWidth(width)
            else
                edge:SetPoint("TOPRIGHT", ring, ring - width); edge:SetPoint("BOTTOMRIGHT", ring, -ring + width)
                edge:SetWidth(width)
            end
            edge.glowAlpha = alpha
            edge:Hide()
            edges[#edges + 1] = edge
        end
    end
    return edges
end

local function CreateTile(view, parent, i)
    local t = CreateFrame("Button", nil, parent)
    t:SetSize(TILE_W, TILE_H)
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    t:SetPoint("TOPLEFT", col * (TILE_W + GAP), -row * (TILE_H + GAP))

    t.glow = Texture(t,"BACKGROUND",-1,"collection_frame")
    t.glow:SetPoint("TOPLEFT",-2,2); t.glow:SetPoint("BOTTOMRIGHT",2,-2)
    t.glow:SetBlendMode("ADD")
    t.glow:SetDrawLayer("OVERLAY", -2)
    t.glow:SetDesaturated(true)  -- barvu dává jen SetVertexColor (zlatá, frakce, vybraná barva)
    t.halos = {}  -- měkká záře za kartou (volba "Záře v barvě frakce")
    for n = 1, 2 do
        local halo = Texture(t, "BACKGROUND", -n - 1, "collection_frame")
        local spread = n * 2 + 2
        halo:SetPoint("TOPLEFT", -spread, spread); halo:SetPoint("BOTTOMRIGHT", spread, -spread)
        halo:SetBlendMode("ADD"); halo:SetDesaturated(true)
        halo:Hide()
        t.halos[n] = halo
    end
    t.paper = Texture(t,"BACKGROUND",0,"card_background")
    t.paper:SetPoint("TOPLEFT",3,-5); t.paper:SetPoint("BOTTOMRIGHT",-3,3)
    t.paper:SetTexCoord(.12,.87,.06,.76)  -- čistá kůže uvnitř původní karty

    t.icon = Texture(t,"ARTWORK",0)
    t.icon:SetPoint("TOPLEFT",5,-5); t.icon:SetPoint("BOTTOMRIGHT",-5,TILE_LABEL_H+3)
    t.stamp = Glyph(t,"lock",75)
    t.stamp:SetPoint("TOP",0,-13)
    t.plate = Texture(t,"ARTWORK",1,"book_background")
    t.plate:SetPoint("BOTTOMLEFT",3,3); t.plate:SetPoint("BOTTOMRIGHT",-3,3); t.plate:SetHeight(TILE_LABEL_H)
    t.plate:SetTexCoord(.34,.60,.37,.46)  -- čistý pergamen uprostřed levé strany
    t.seam = Texture(t,"ARTWORK",2)
    t.seam:SetPoint("TOPLEFT",t.plate,"TOPLEFT"); t.seam:SetPoint("TOPRIGHT",t.plate,"TOPRIGHT")
    t.seam:SetHeight(1)
    t.rim = Texture(t,"ARTWORK",3,"collection_frame")
    t.rim:SetAllPoints()
    t.rarity = Glyph(t,"rare",13)
    t.rarity:SetDrawLayer("OVERLAY",0); t.rarity:SetPoint("TOP",0,-5)
    t.master = Glyph(t,"boss",16)
    t.master:SetDrawLayer("OVERLAY",0); t.master:SetPoint("TOPRIGHT",-6,-6)
    t.mystery = Text(t, 30, LIGHT)
    t.mystery:SetPoint("CENTER",t,"TOP",0,-81); t.mystery:SetText("?")
    t.mystery:SetShadowColor(.06,.04,.02,1); t.mystery:SetShadowOffset(0,-1)
    t.badge = Text(t, 11, { 1, .86, .62 }, TILE_W - 10)
    t.badge:SetDrawLayer("OVERLAY", 2)
    t.badge:SetPoint("TOP", 0, -20); t.badge:SetJustifyH("CENTER")
    t.badge:SetShadowColor(0, 0, 0, 1); t.badge:SetShadowOffset(1, -1)
    t.name = Text(t, TILE_LABEL_FONT, TEXT, TILE_W - 12)
    t.name:SetPoint("CENTER", t.plate, "CENTER")
    t.name:SetJustifyH("CENTER"); t.name:SetJustifyV("MIDDLE")
    t.name:SetHeight(TILE_LABEL_H - 4)
    t.name:SetWordWrap(true); t.name:SetMaxLines(2)
    t.selectionEdges = CreateSelectionEdges(t)
    function t:PaintFocus()
        local S = ns.Settings
        local selected = self.ref == view.state.selected
        local focus = selected or self.hover
        local r, g, b = 1, .76, .30
        local faction = S and S.Get("factionGlow") and S.Get("glowStrength") / 100 or 0
        if faction > 0 then r, g, b = S.FactionColor() end
        local edge = selected and S and S.Get("selectionGlow") and S.Get("selectionStrength") / 100 or 0
        local sr, sg, sb = 1, .72, .12
        if edge > 0 then sr, sg, sb = S.SelectionColor() end
        for _, e in ipairs(self.selectionEdges) do
            e:SetShown(edge > 0)
            e:SetVertexColor(sr, sg, sb, e.glowAlpha * edge)
        end
        if edge > 0 then r, g, b = sr, sg, sb end
        local alpha
        if edge > 0 then alpha = edge
        elseif faction > 0 then alpha = faction * (selected and 1 or self.hover and .95 or .72)
        else alpha = selected and .92 or .45 end
        self.glow:SetShown(focus or faction > 0)
        self.glow:SetVertexColor(r, g, b, alpha)
        for n, halo in ipairs(self.halos) do
            halo:SetShown(faction > 0)
            halo:SetVertexColor(r, g, b, faction * (focus and .20 or .09) / n)
        end
    end
    t:SetScript("OnClick", function(self) view:Select(self.ref) end)
    t:SetScript("OnEnter", function(self)
        self.hover = true
        self:PaintFocus()
        UpdateTileTooltip(self)
    end)
    local function ClearHover(self)
        self.hover = false
        self:PaintFocus()
        UpdateTileTooltip(self)
    end
    t:SetScript("OnLeave", ClearHover)
    t:SetScript("OnHide", ClearHover)
    t:EnableMouseWheel(true)
    t:SetScript("OnMouseWheel", function(_, delta) view:Page(-delta) end)
    return t
end

local function FillTile(view, t, item)
    t.ref = item.ref
    local card, stage = item.card, item.st.stage
    local style = CARD_STYLE[stage]
    t:PaintFocus()
    t.rim:SetDesaturated(style.metal == true)
    t.rim:SetVertexColor(unpack(style.frame))
    t.paper:SetDesaturated(stage == 0 or stage == 3)
    t.paper:SetVertexColor(unpack(style.paper))
    t.plate:SetDesaturated(stage == 3)
    t.plate:SetVertexColor(unpack(style.plate))
    t.seam:SetColorTexture(style.frame[1]*.72,style.frame[2]*.72,style.frame[3]*.72,1)
    local rarity = stage >= 1 and Rarity(card)
    t.rarity:SetShown(not not rarity)
    if rarity then SetGlyph(t.rarity,"rare",rarity) end
    t.master:SetShown(stage == 4)

    local portrait = stage >= 1 and Portrait(card, item.ref) or nil
    local live = not portrait and LivePortrait(t.icon, card, stage)
    if not portrait and not live and stage >= 1 then portrait = FamilyPortrait(card) end
    t.icon:SetShown(stage == 0 or portrait ~= nil or live)
    t.stamp:SetShown(stage > 0 and not portrait and not live)
    -- plakát: hledaný tvor týdne (odměna čeká / vyplacena)
    local weekly = T().IsWeekly(item.ref)
    t.badge:SetText(weekly and (T().BountyClaimed(item.ref) and "ODMĚNA VYPLACENA" or "HLEDÁ SE") or "")
    t.badge:SetTextColor(unpack(weekly and T().BountyClaimed(item.ref) and { .70, .90, .62 } or { 1, .55, .40 }))
    t.badge:SetShown(weekly ~= nil)
    if live then
        -- portrét už nastavil LivePortrait (u neobjeveného vzácného tvora silueta)
    elseif stage == 0 then
        SetGlyph(t.icon, card[3], nil, "unknown_silhouettes.tga")
    elseif portrait then
        t.icon:SetTexture(portrait)
        t.icon:SetTexCoord(.195,.805,0,1)
        TintPortrait(t.icon, stage)
    else
        local color = stage == 1 and { .73,.55,.33,.68 }
            or {style.frame[1],style.frame[2],style.frame[3],.95}
        SetGlyph(t.stamp,card[4],color)
    end
    t.mystery:SetShown(stage == 0 and not live)
    local known = stage >= 2 or card[3] == "rare"
    local labelSize = not known and 12 or TILE_LABEL_FONT
    t.name:SetFont(FONT, labelSize, "")
    t.name:SetText(CardName(card, stage))
    t.name:SetTextColor(unpack(style.ink))
    t:Show()
    while labelSize > 11 and t.name:IsTruncated() do
        labelSize = labelSize - 1
        t.name:SetFont(FONT, labelSize, "")
    end
    if t.hover then UpdateTileTooltip(t) end
end

----------------------------------------------------------------------
-- detail karty
----------------------------------------------------------------------

local function Detail(view, parent, width, height)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:SetPoint("TOPLEFT", 0, 0); scroll:SetSize(width - 8, height-20)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",function(self,delta)
        self:SetVerticalScroll(math.max(0,math.min(self:GetVerticalScrollRange(),self:GetVerticalScroll()-delta*42)))
    end)
    local hint=Text(parent,10,MUTED,width-8)
    hint:SetPoint("BOTTOM",0,0); hint:SetJustifyH("CENTER"); hint:SetText("Listuj zápisem kolečkem myši")
    view.detailHint=hint
    local child = CreateFrame("Frame", nil, scroll)
    view.detailWidth = width - 12
    child:SetSize(view.detailWidth, 10)
    scroll:SetScrollChild(child)
    view.detailChild, view.detailScroll, view.detailRows, view.detailRules = child, scroll, {}, {}
    view.detailHeight=height-20
    view.detailIcon = child:CreateTexture(nil, "ARTWORK")
    view.detailIcon:SetSize(104, 104); view.detailIcon:SetPoint("TOP", 0, -12)
    view.detailMask = child:CreateMaskTexture(nil,"ARTWORK")
    view.detailMask:SetTexture(ART.."art_mask.tga","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
    view.detailMask:SetAllPoints(view.detailIcon)
    view.detailIcon:AddMaskTexture(view.detailMask)
    view.detailPlate = child:CreateTexture(nil, "BACKGROUND")
    view.detailPlate:SetSize(view.detailWidth, view.detailWidth*2/3)
    view.detailPlate:SetPoint("TOPLEFT", 0, -20)
    view.detailPlate:SetTexture(ART .. "field_notes.tga")
end

-- Odstavce detailu pod sebou; FontStringy se recyklují.
local function DetailText(view, i, size, color, text, gap)
    local rows = view.detailRows
    local fs = rows[i]
    if not fs then
        fs = Text(view.detailChild, size, color, view.detailWidth)
        rows[i] = fs
    end
    fs:SetFont(FONT, size, "")
    fs:SetTextColor(unpack(color))
    fs:SetWidth(view.detailWidth); fs:SetHeight(0); fs:SetWordWrap(true)
    fs:SetJustifyV("TOP"); fs:SetJustifyH("LEFT")
    fs:SetSpacing(2)
    fs:SetText(text)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", 0, -(view.detailY + (gap or 4)))
    fs:Show()
    view.detailY = view.detailY + (gap or 4) + (fs:GetStringHeight() or size)
    return fs
end

local function PetInfo(ref, tameable, stage)
    local pet = ns.PetData
    if not pet then return tameable end
    local abilities, sources, families = {}, {}, {}
    local npcs = Data().npcs
    local collection = WowfCZ_BestiarDB and WowfCZ_BestiarDB.collection
    local hidden = false
    for _, npc in ipairs(T().CardNpcs(ref) or {}) do
        local teaches = pet.teaches[npc]
        local variant = npcs[npc]
        local family = variant[6]
        if teaches then
            tameable = true
            if not family or family == 0 then family = pet.npcFamilies[npc] end
            local seen = collection and collection.npcs[npc]
            if stage >= 2 or (seen and seen.s) then
                for _, source in ipairs(teaches) do
                    sources[#sources + 1] = { spell = source[1], confidence = source[2], npc = npc }
                end
            else
                hidden = true
            end
        end
        -- Vývozy ze starších verzí nemají ID rodiny u varianty.
        family = family or pet.npcFamilies[npc]
        if family and family > 0 then families[family] = true end
    end
    if not tameable then return false end
    for family in pairs(families) do
        for _, spell in ipairs(pet.families[family] or {}) do abilities[spell] = true end
    end
    local learned = {}
    for spell in pairs(abilities) do learned[#learned + 1] = spell end
    table.sort(learned)
    table.sort(sources, function(a, b)
        if a.spell ~= b.spell then return a.spell < b.spell end
        local first, second = npcs[a.npc][2], npcs[b.npc][2]
        if first ~= second then return first < second end
        return a.npc < b.npc
    end)
    return true, { abilities = learned, sources = sources, hidden = hidden }
end

local function SpellName(spell)
    return (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell))
        or (GetSpellInfo and GetSpellInfo(spell))
        or ("Schopnost #" .. spell)
end

local function PetSpellRow(view, index, spell, title, subtitle, training)
    local row = view.petRows[index]
    if not row then
        row = CreateFrame("Frame", nil, view.detailChild)
        row:EnableMouse(true)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("TOPLEFT")
        row.title = Text(row, 13, TEXT)
        row.title:SetPoint("TOPLEFT", 26, 0)
        row.title:SetWordWrap(true)
        row.subtitle = Text(row, 11, MUTED)
        row.subtitle:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -1)
        row.subtitle:SetWordWrap(true)
        row:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if GameTooltip.SetSpellByID then GameTooltip:SetSpellByID(self.spell)
            else GameTooltip:SetHyperlink("spell:" .. self.spell) end
            if self.training then
                local firstLine = GameTooltip:NumLines() + 1
                GameTooltip:AddLine("Výcvik mazlíčka")
                for _, id in ipairs(ns.PetData.ranks[self.spell]) do
                    local rank, level, points = unpack(ns.PetData.spells[id])
                    local text = "Rank " .. rank
                    if level > 0 then text = text .. "  ·  úroveň " .. level end
                    if points > 0 then text = text .. "  ·  výcvikové body: " .. points end
                    GameTooltip:AddLine(text, 1, 1, 1)
                end
                if ns.UseFrizTooltip then ns.UseFrizTooltip(GameTooltip, firstLine) end
            end
            GameTooltip:Show()
        end)
        local function HideTooltip(self)
            if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end
        row:SetScript("OnLeave", HideTooltip)
        row:SetScript("OnHide", HideTooltip)
        view.petRows[index] = row
    end
    row.spell, row.training = spell, training == true
    local icon = (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spell))
        or (GetSpellTexture and GetSpellTexture(spell))
    row.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.title:SetText(title); row.subtitle:SetText(subtitle)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -(view.detailY + 5))
    row:SetWidth(view.detailWidth)
    row.title:SetWidth(view.detailWidth - 28)
    row.subtitle:SetWidth(view.detailWidth - 28)
    row:Show()
    local height = math.max(20, row.title:GetStringHeight() + 1 + row.subtitle:GetStringHeight())
    row:SetHeight(height)
    view.detailY = view.detailY + height + 5
end

local function PetDetail(view, ref, info, Add)
    if not view.petToggle then
        view.petToggle = Button(view.detailChild, "", 176, 23, function()
            local current = view.petToggle.ref
            view.petOpenRef = view.petOpenRef ~= current and current or nil
            V.ShowDetail(view, current, view.detailScroll:GetVerticalScroll())
        end)
        view.petRows = {}
    end
    local expanded = view.petOpenRef == ref
    view.petToggle.ref = ref
    view.petToggle.label:SetText(expanded and "Skrýt schopnosti" or "Schopnosti mazlíčka")
    view.petToggle:SetOn(expanded)
    view.petToggle:ClearAllPoints()
    view.petToggle:SetPoint("TOPLEFT", 0, -(view.detailY + 8))
    view.petToggle:Show()
    view.detailY = view.detailY + 31
    if not expanded then return end

    local pet = ns.PetData
    local row = 0
    local function Spell(spell, title, subtitle, training)
        row = row + 1
        PetSpellRow(view, row, spell, title, subtitle, training)
    end
    Add(14, GOLD, "Získáš ochočením", 8)
    if #info.sources == 0 and not info.hidden then
        Add(12, MUTED, "Pro tyto varianty zatím nemáme údaje z ochočení.", 3)
    end
    for _, source in ipairs(info.sources) do
        local spell = source.spell
        local rank, _, _, speed = unpack(pet.spells[spell])
        local variant = Data().npcs[source.npc]
        local title
        if speed > 0 then
            title = "Rychlost útoku " .. string.format("%.1f", speed):gsub("%.", ",") .. " s"
        else
            title = SpellName(spell) .. "  ·  rank " .. rank
        end
        local details = variant[2]
        local npcLevel = Levels(variant[3], variant[4])
        if npcLevel then details = details .. "  ·  úr. " .. npcLevel end
        if source.confidence ~= 1 then details = details .. "  ·  nejisté hlášení" end
        Spell(spell, title, details)
    end
    if info.hidden then Add(12, MUTED, "Další zdroje se ukážou po prvním lovu této karty.", 4) end

    local function Training(title, spells)
        if #spells == 0 then return end
        Add(14, GOLD, title, 10)
        for _, base in ipairs(spells) do
            local ranks = {}
            for _, spell in ipairs(pet.ranks[base]) do ranks[#ranks + 1] = pet.spells[spell][1] end
            Spell(base, SpellName(base), "Doložené ranky: " .. table.concat(ranks, ", "), true)
        end
    end
    Training("Schopnosti rodiny", info.abilities)
    Training("U trenéra mazlíčků", pet.trainer)
    Add(11, MUTED, "Herní pozorování ze zdroje Forever Hunter Pets.", 8)
end

local function Variants(card, ref)
    local D, C = Data(), WowfCZ_BestiarDB and WowfCZ_BestiarDB.collection
    local lines, hidden = {}, 0
    for npc, v in pairs(D.npcs) do
        if v[1] == ref then
            local rec = C and C.npcs[npc]
            local kills = rec and rec.k or 0
            local lvl = Levels(v[3], v[4])
            local line
            if kills > 0 then
                line = "|cff375327" .. v[2] .. "|r" .. (lvl and ("  úr. " .. lvl) or "") .. "  · " .. kills .. "×"
            elseif rec and rec.s then
                line = "|cff786044Stopa|r" .. (lvl and ("  úr. " .. lvl) or "")
            else
                hidden = hidden + 1
            end
            if line then lines[#lines + 1] = { kills > 0 and 0 or 1, v[3] or 0, line } end
        end
    end
    table.sort(lines, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
    local out = {}
    for _, l in ipairs(lines) do out[#out + 1] = l[3] end
    if hidden>0 then out[#out+1]="Dosud neobjevené varianty: "..hidden end
    return out
end

local function Loot(ref)
    local D, C = Data(), WowfCZ_BestiarDB and WowfCZ_BestiarDB.collection
    local items = {}
    if not C then return items end
    for npc, v in pairs(D.npcs) do
        local rec = v[1] == ref and C.npcs[npc]
        if rec and rec.l then
            for item, n in pairs(rec.l) do items[item] = (items[item] or 0) + n end
        end
    end
    local out = {}
    for item, n in pairs(items) do out[#out + 1] = { item = item, n = n } end
    table.sort(out, function(a, b) return a.n > b.n end)
    return out
end

-- Ikony poznatků: splněný = zelená fajfka hry, nesplněný = kompasová hvězda, tajný = zámek (atlas index_glyphs,
-- 512×512, buňky 128 px; za souřadnicemi barva). Otazník by vypadal jako quest.
local DONE_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t "
local OPEN_ICON = "|T" .. ART .. "index_glyphs.tga:15:15:0:0:512:512:256:384:256:384:120:92:58|t "
local SECRET_ICON = "|T" .. ART .. "index_glyphs.tga:15:15:0:0:512:512:384:512:384:512:120:92:58|t "

-- Seznam poznatků karty: splněné, rozpracované s počtem, tajné jako "Tajný poznatek"
function V.GoalLines(st)
    local lines = {}
    for _, g in ipairs(st.goals or {}) do
        local text = T().GoalText(g)
        local icon = g.done and DONE_ICON or (g.hidden and SECRET_ICON or OPEN_ICON)
        if g.done then
            text = "|cff3c2a14" .. text .. "|r"
        else
            if g.need and g.need > 1 and not g.hidden then text = text .. string.format("  (%d/%d)", math.min(g.have, g.need), g.need) end
            text = "|cff6b5a43" .. text .. "|r"
        end
        lines[#lines + 1] = icon .. text
    end
    return table.concat(lines, "\n")
end

function V.ShowDetail(view, ref, scrollOffset)
    local D = Data()
    local card = ref and D and D.cards[ref]
    for _, fs in ipairs(view.detailRows) do fs:Hide() end
    for _, b in ipairs(view.lootRows or {}) do b:Hide() end
    for _, rule in ipairs(view.detailRules) do rule:Hide() end
    for _, row in ipairs(view.petRows or {}) do row:Hide() end
    if view.petToggle then view.petToggle:Hide() end
    view.detailY = 172
    view.detailPlate:SetShown(not card)
    if not card then
        view.detailIcon:Hide()
        view.detailY = view.detailWidth*2/3 + 40
        local title = DetailText(view, 1, 24, GOLD, "Zápisky z divočiny", 12)
        title:SetJustifyH("CENTER")
        local intro = DetailText(view, 2, 15, TEXT, "Každé setkání zanechá stopu. Každý lov přidá nový zápis do tvého bestiáře.", 16)
        intro:SetJustifyH("CENTER")
        DetailText(view, 3, 13, MUTED, "Vyber kartu na protější stránce a prohlédni si své poznatky, objevené varianty a kořist.", 24):SetJustifyH("CENTER")
        view.detailChild:SetHeight(view.detailY + 24)
        view.detailScroll:SetVerticalScroll(0)
        view.detailHint:SetShown(view.detailY+24>view.detailHeight)
        return
    end
    local st = T().CardState(ref)
    local i = 0
    local function Add(size, color, text, gap) i = i + 1; return DetailText(view, i, size, color, text, gap) end
    local ruleIndex=0
    local function Rule()
        ruleIndex=ruleIndex+1
        local rule=view.detailRules[ruleIndex]
        if not rule then
            rule=view.detailChild:CreateTexture(nil,"ARTWORK")
            rule:SetTexture(ART.."divider.tga"); rule:SetSize(view.detailWidth,10)
            rule:SetAlpha(.65); view.detailRules[ruleIndex]=rule
        end
        rule:ClearAllPoints(); rule:SetPoint("TOPLEFT",0,-(view.detailY+8)); rule:Show()
        view.detailY=view.detailY+24
    end
    local portrait=st.stage>=1 and Portrait(card, ref)
    view.detailIcon:Show()
    view.detailIcon:ClearAllPoints(); view.detailIcon:SetPoint("TOP",0,0)
    local live = not portrait and LivePortrait(view.detailIcon, card, st.stage)
    if not portrait and not live and st.stage >= 1 then portrait = FamilyPortrait(card) end
    if live then
        view.detailIcon:SetSize(150,150)
        view.detailY=160
    elseif portrait then
        view.detailIcon:SetSize(view.detailWidth,view.detailWidth*2/3)
        view.detailIcon:SetTexture(portrait)
        view.detailIcon:SetTexCoord(0,1,0,1)
        TintPortrait(view.detailIcon, st.stage)
        view.detailY=view.detailWidth*2/3+10
    else
        -- bez ilustrace: rytina kategorie tuší (neobjevený tvor nic neprozradí)
        view.detailIcon:SetSize(76,76)
        SetGlyph(view.detailIcon,st.stage == 0 and "lock" or card[4],
            st.stage >= 2 and INK_GLYPH or st.stage == 1 and SEEN_GLYPH or {1,1,1,0})
        view.detailY=84
    end
    local title=Add(32,TEXT,CardName(card,st.stage),0)
    title:SetJustifyH("CENTER")
    local instance = D.bossInstances and D.bossInstances[ref]
    if instance then Add(13, MUTED, D.instances[instance[1]][1], 0):SetJustifyH("CENTER") end
    Rule()
    if card[3] == "rare" then
        -- plakát "Hledá se": hádanka (nebo popis místa), kraj a u tvora týdne odměna
        local weekly = T().IsWeekly(ref)
        Add(19, GOLD, weekly and "Hledá se – tvor týdne" or "Hledá se", 0)
        if (card[15] or "") ~= "" then Add(13, TEXT, card[15], 4) end
        local lvl, zones = Levels(card[5], card[6]), ZoneNames(card, 3)
        local where = (zones ~= "" and ("Kraj: " .. zones) or "") .. (lvl and ((zones ~= "" and "  ·  " or "") .. "úroveň " .. lvl) or "")
        if where ~= "" then Add(12, MUTED, where, 4) end
        if weekly and T().BountyClaimed(ref) then
            Add(12, { .25, .45, .18 }, "Odměna vyplacena: lovecká pečeť je tvoje.", 4)
        elseif weekly then
            local days = math.max(1, math.ceil(T().WeekLeft() / 86400))
            Add(12, { .55, .12, .06 }, string.format("Odměna: lovecká pečeť. Lov končí za %d %s.", days,
                days == 1 and "den" or (days <= 4 and "dny" or "dní")), 4)
        end
        Rule()
    end
    if st.stage>=1 then
        local typeName=D.types[card[4]] or card[4]
        local lvl=Levels(card[5],card[6])
        Add(14,TEXT,"Typ: "..typeName..(lvl and "  ·  Úroveň: "..lvl or ""),0)
        local zones=ZoneNames(card,4)
        if zones~="" then Add(13,TEXT,"Výskyt: "..zones,8) end
        local tameable, pet = PetInfo(ref, (card[8] or 0) % 2 == 1, st.stage)
        Add(12, MUTED, tameable and "Lze ochočit" or "Nelze ochočit", 8)
        if pet then PetDetail(view, ref, pet, Add) end
    end
    Rule()
    Add(19, GOLD, "Záznam kronikáře", 0)
    if st.stage >= 2 then
        Add(13, TEXT, card[9] ~= "" and card[9] or "Kronikář sem zatím nic nezapsal.", 6)
    else
        Add(12, MUTED, "Odemkne se prvním ulovením.", 2)
    end
    local loot = Loot(ref)
    if st.stage >= 2 then
        Rule()
        Add(19, GOLD, "Kořist z tvých lovů", 0)
        if #loot == 0 then Add(12, MUTED, "Zatím nic.", 2) end
        view.lootRows = view.lootRows or {}
        local lootTop=view.detailY+8
        for n, l in ipairs(loot) do
            if n > 24 then break end
            local row = view.lootRows[n]
            if not row then
                row = CreateFrame("Frame", nil, view.detailChild)
                row:SetSize(38,38)
                row:EnableMouse(true)
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetPoint("TOPLEFT",3,-3); row.icon:SetPoint("BOTTOMRIGHT",-3,3)
                local rim = Texture(row,"OVERLAY",0,"collection_frame")
                rim:SetAllPoints()
                row.text = Text(row, 12, TEXT); row.text:Hide()
                row.count = Text(row, 11, {1,1,1})
                row.count:SetPoint("BOTTOMRIGHT",-2,2)
                row.count:SetShadowColor(0,0,0,1); row.count:SetShadowOffset(1,-1)
                row:SetScript("OnEnter",function(self)
                    if GameTooltip then
                        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
                        GameTooltip:SetHyperlink("item:"..self.item)
                        GameTooltip:Show()
                    end
                end)
                row:SetScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
                view.lootRows[n] = row
            end
            row:ClearAllPoints(); row:SetPoint("TOPLEFT", ((n-1)%6)*46, -(lootTop+math.floor((n-1)/6)*46))
            row.item=l.item
            row.icon:SetTexture(ItemIcon(l.item))
            row.text:SetText(ItemName(l.item) .. "  ×" .. l.n)
            row.count:SetText(l.n>1 and tostring(l.n) or "")
            row:Show()
        end
        if #loot>0 then view.detailY=lootTop+math.ceil(math.min(#loot,24)/6)*46 end
    end
    Rule()
    local stageName = st.stage > 0 and T().STAGES[st.stage] or "Neobjeveno"
    local next
    local goals = st.goalsTotal > 0
    if st.stage == 2 and goals then
        next = string.format("  (poznatky %d/%d do stupně Prozkoumán)", st.goalsDone, st.goalsTotal)
    elseif st.stage == 2 then next = string.format("  (%d/%d zabití do stupně Prozkoumán)", st.kills, st.explore)
    elseif st.stage == 3 then next = string.format("  (ulovené varianty %d/%d)", st.variants, st.total) end
    Add(13, GOLD, "Stupeň: " .. stageName .. (next or ""), 0)
    if goals then
        Add(19, GOLD, string.format("Poznatky kronikáře  %d/%d", st.goalsDone, st.goalsTotal), 10)
        if st.stage < 1 then
            Add(12, MUTED, "Nejdřív tvora najdi.", 2)
        else
            Add(12, TEXT, V.GoalLines(st), 4)
            -- každý splněný poznatek odkryje další část zápisu
            local parts = type(card[13]) == "table" and card[13] or {}
            local shown = math.min(st.goalsDone, #parts)
            if #parts == 0 and (card[10] or "") ~= "" and st.stage >= 3 then
                Add(13, TEXT, card[10], 8)
            end
            for n = 1, shown do Add(13, TEXT, parts[n], n == 1 and 10 or 6) end
            if #parts == 0 and (card[10] or "") == "" then
                Add(12, MUTED, "Kronikář sem zatím nic nezapsal.", 8)
            elseif shown < #parts then
                Add(12, MUTED, "Další část zápisu odkryje příští poznatek.", 8)
            end
        end
    else
        Add(14, GOLD, "Poznatky kronikáře", 10)
        if st.stage >= 3 then
            Add(13, TEXT, card[10] ~= "" and card[10] or "Kronikář sem zatím nic nezapsal.", 2)
        else
            Add(12, MUTED, "Odemknou se na stupni Prozkoumán.", 2)
        end
    end
    if st.first then
        Rule()
        Add(15,GOLD,"Záznam lovu",0)
        local where = st.firstZone and D.zones[st.firstZone]
        if st.firstStat then  -- zabití z herních statistik: datum ani místo hra neuchovává
            Add(12, TEXT, "Ulovil/a: " .. (st.firstBy or "?") .. " (podle herních statistik)", 2)
        else
            Add(12, TEXT, "Ulovil/a: " .. (st.firstBy or "?") .. ", " .. Date(st.first) .. (where and (", " .. where) or ""), 2)
        end
        Add(12, TEXT, "Zabito celkem: " .. st.kills .. "×", 2)
    end
    if (st.killedBy or 0) > 0 then Add(12, { .55, .12, .06 }, "Zabil tě " .. st.killedBy .. "×", 2) end


    local variants = Variants(card, ref)
    if st.stage>=1 and st.total>1 then
        Rule()
        Add(15,GOLD,"Varianty ("..st.variants.."/"..st.total..")",0)
        Add(12,TEXT,table.concat(variants,"\n"),8)
    end
    view.detailChild:SetHeight(view.detailY + 10)
    view.detailHint:SetShown(view.detailY+10>view.detailHeight)
    view.detailScroll:UpdateScrollChildRect()
    view.detailScroll:SetVerticalScroll(math.min(scrollOffset or 0, view.detailScroll:GetVerticalScrollRange()))
end

----------------------------------------------------------------------
-- pohled
----------------------------------------------------------------------

-- width, height: rozměr obsahu (výslovně - GetWidth rámu před prvním vykreslením nemusí platit)
function V.Create(parent, width, height, inBook)
    local view = { state = { category = nil, status = "all", query = "", zoneOnly = false, page = 1 }, tiles = {} }

    local indexWidth = inBook and 210 or 215
    local left = CreateFrame("Frame", nil, parent)
    left:SetPoint("TOPLEFT", inBook and 7 or -8, 0); left:SetSize(indexWidth, height)

    view.catButtons = {}
    local rowHeight = 32
    local function CatButton(key, label)
        local b = CreateFrame("Button", nil, left)
        b:SetSize(indexWidth, rowHeight)
        b:SetPoint("TOPLEFT", 0, -18 - #view.catButtons * rowHeight)
        b.key = key or false
        b.hovered = false

        local divider = Texture(b, "BACKGROUND", 0)
        divider:SetPoint("BOTTOMLEFT", 36, 0); divider:SetPoint("BOTTOMRIGHT", -9, 0)
        divider:SetHeight(1); divider:SetColorTexture(.64, .51, .34, .24)
        local hover = Texture(b, "BACKGROUND", 0)
        hover:SetAllPoints(); hover:SetColorTexture(1, .77, .43, .08)
        hover:Hide()
        local selected = Plaque(b, "BACKGROUND", 1, 13)
        local shine = Plaque(b, "BACKGROUND", 2, 13)
        Tint(selected, 1, .93, .75)
        Tint(shine, 1, .78, .28, .95)
        for _, part in ipairs(shine) do part:SetBlendMode("ADD") end

        local icon = Glyph(b,key or "all",29); icon:SetPoint("LEFT",6,0)
        b.label = Text(b,15,LIGHT,108); b.label:SetPoint("LEFT",36,0)
        b.label:SetFont(FONT,15,"")
        b.label:SetJustifyV("MIDDLE"); b.label:SetWordWrap(false); b.label:SetText(label)
        b.count = Text(b,11,BRASS,70); b.count:SetPoint("RIGHT",-8,0)
        b.count:SetJustifyH("RIGHT"); b.count:SetJustifyV("MIDDLE"); b.count:SetWordWrap(false)
        function b:SetOn(on)
            self.on = on
            divider:SetShown(not on)
            hover:SetShown(self.hovered and not on)
            for _, part in ipairs(selected) do part:SetShown(on) end
            for _, part in ipairs(shine) do part:SetShown(on) end
            icon:SetAlpha(on and 1 or .88)
            self.label:SetTextColor(unpack(on and BRASS or LIGHT))
        end
        b:SetScript("OnEnter", function(self)
            self.hovered = true
            hover:SetShown(not self.on)
        end)
        b:SetScript("OnLeave", function(self)
            self.hovered = false
            hover:Hide()
        end)
        b:SetScript("OnClick",function()
            view.state.category=key; view.state.bossInstance=nil
            view.state.page=1; view:Refresh()
        end)
        view.catButtons[#view.catButtons + 1] = b
    end
    CatButton(nil, "Všechny tvory")
    CatButton("wanted", "Hledá se")
    local D = Data()
    for _, c in ipairs(D and D.categories or {}) do CatButton(c[1], c[2]) end
    local menuBacking = Texture(left, "BACKGROUND", 0)
    local backingInset = inBook and 0 or 7
    menuBacking:SetPoint("TOPLEFT", -backingInset, 15)
    menuBacking:SetSize(indexWidth + backingInset + 1, #view.catButtons * rowHeight + 33)
    menuBacking:SetColorTexture(.035, .025, .02, .38)

    -- Uprostřed: hlavička sbírky a nástroje nad mřížkou.
    local heading = Text(parent,32,GOLD,GRID_WIDTH-28)
    heading:SetPoint("TOPLEFT",GRID_X+14,-1); heading:SetText("Sbírka tvorů")
    local instances = D and D.instances or {}
    local bossFilter
    if next(instances) and MenuUtil and MenuUtil.CreateContextMenu then
        local maps = {}
        for map in pairs(instances) do maps[#maps + 1] = map end
        table.sort(maps, function(a, b)
            if instances[a][1] == instances[b][1] then return a < b end
            return instances[a][1] < instances[b][1]
        end)
        local function IsSelected(map) return view.state.bossInstance == map end
        local function SelectInstance(map)
            view.state.bossInstance = map
            view.state.selected = nil
            view.state.page = 1
            view:Refresh()
        end
        local function MenuFont(frame)
            if frame.fontString then frame.fontString:SetFontObject(bossMenuFont) end
        end
        bossFilter = Button(parent, "Všechny instance", 198, 27, function()
            if not bossMenuFont then
                bossMenuFont = CreateFont("WowfCZ_BestiarBossMenuFont")
                bossMenuFont:SetFont(FONT, 14, "")
            end
            MenuUtil.CreateContextMenu(bossFilter, function(_, menu)
                menu:SetScrollMode(310)
                local function Option(label, map)
                    menu:CreateRadio(label, IsSelected, SelectInstance, map):AddInitializer(MenuFont)
                end
                Option("Všichni bossové", nil)
                if instances[-1] then Option(instances[-1][1], -1) end
                Option("Bez přiřazené instance", 0)
                for _, group in ipairs({ { "party", "Dungeony" }, { "raid", "Raidy" } }) do
                    menu:CreateTitle(group[2])
                    for _, map in ipairs(maps) do
                        if instances[map][2] == group[1] then
                            Option(instances[map][1], map)
                        end
                    end
                end
            end)
        end)
        bossFilter:SetPoint("TOPRIGHT", parent, "TOPLEFT", GRID_X+GRID_WIDTH-5, -5)
        bossFilter.label:ClearAllPoints()
        bossFilter.label:SetPoint("LEFT", 22, 0)
        bossFilter.label:SetPoint("RIGHT", -22, 0)
        local chevron = Glyph(bossFilter, "chevron", 13)
        chevron:SetPoint("RIGHT", -8, 0)
    end
    for _, y in ipairs({ -45, -116 }) do
        local rule = Texture(parent,"ARTWORK",0,"divider")
        rule:SetPoint("TOPLEFT",GRID_X+12,y); rule:SetSize(GRID_WIDTH-24,10)
    end
    view.summary = Text(parent,16,TEXT,GRID_WIDTH-66)
    view.summary:SetPoint("TOPLEFT",GRID_X+34,-62)
    local track = CreateFrame("Frame",nil,parent)
    local trackWidth = GRID_WIDTH - 68
    track:SetPoint("TOPLEFT",GRID_X+34,-87); track:SetSize(trackWidth,16)
    Tint(Plaque(track,"BACKGROUND",0,8),.75,.65,.52)
    view.progress = Texture(track,"ARTWORK",0)
    view.progress:SetHeight(8); view.progress:SetPoint("LEFT",PROGRESS_INSET,0)
    view.progress:SetColorTexture(.27,.55,.13,1)
    view.progressLight = Texture(track,"ARTWORK",1)
    view.progressLight:SetPoint("TOPLEFT",view.progress,"TOPLEFT")
    view.progressLight:SetPoint("TOPRIGHT",view.progress,"TOPRIGHT")
    view.progressLight:SetHeight(2); view.progressLight:SetColorTexture(.69,.79,.36,.7)

    local searchBox = CreateFrame("Frame",nil,parent)
    local searchWidth = 202
    searchBox:SetPoint("TOPLEFT",GRID_X,FILTER_Y); searchBox:SetSize(searchWidth,FILTER_H)
    searchBox.plate = Plaque(searchBox,"BACKGROUND",0,10)
    Tint(searchBox.plate,1,.94,.80)
    local searchIcon = Glyph(searchBox,"search",22); searchIcon:SetPoint("LEFT",3,0)
    local search = CreateFrame("EditBox",nil,searchBox)
    search:SetPoint("TOPLEFT",25,-2); search:SetPoint("BOTTOMRIGHT",-6,2)
    search:SetAutoFocus(false); search:SetFont(FONT,13,"")
    search:SetTextInsets(0,0,0,0)
    search:SetTextColor(unpack(LIGHT))
    search.hint = Text(search,13,LIGHT)
    search.hint:SetPoint("LEFT",0,0); search.hint:SetText("Hledat (jméno, lokace)…")
    search:SetScript("OnTextChanged",function(self)
        view.state.query = (self:GetText() or ""):lower(); view.state.page = 1
        self.hint:SetShown(view.state.query == "")
        view:Refresh()
    end)
    search:SetScript("OnEscapePressed",function(self) self:SetText(""); self:ClearFocus() end)
    search:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    search:SetScript("OnEditFocusGained",function() Tint(searchBox.plate,1,.98,.90) end)
    search:SetScript("OnEditFocusLost",function() Tint(searchBox.plate,1,.94,.80) end)

    view.statusButtons = {}
    local x = GRID_X+searchWidth+8
    for n, s in ipairs({ { "all", "Vše", 42 }, { "found", "Ulovené", 65 }, { "missing", "Chybí", 52 } }) do
        local key = s[1]
        local b = Button(parent,s[2],s[3],FILTER_H,function()
            view.state.status=key; view.state.page=1; view:Refresh()
        end)
        b:SetPoint("TOPLEFT",x,FILTER_Y); b.key=key
        x=x+s[3]+4
        view.statusButtons[n] = b
    end
    local here = Button(parent,"Jen tato lokace",GRID_X+GRID_WIDTH-x,FILTER_H,function()
        view.state.zoneOnly=not view.state.zoneOnly; view.state.page=1; view:Refresh()
    end)
    here:SetPoint("TOPLEFT",x,FILTER_Y)

    local grid = CreateFrame("Frame", nil, parent)
    grid:SetPoint("TOPLEFT", GRID_X, GRID_Y)
    grid:SetSize(GRID_WIDTH, ROWS * (TILE_H + GAP) - GAP)
    grid:EnableMouseWheel(true)
    grid:SetScript("OnMouseWheel", function(_, delta) view:Page(-delta) end)
    for i = 1, COLS * ROWS do view.tiles[i] = CreateTile(view, grid, i) end
    view.empty = Text(grid,15,MUTED,GRID_WIDTH)
    view.empty:SetPoint("TOP",0,-40); view.empty:SetJustifyH("CENTER")
    local prev = Button(parent,"‹",32,23,function() view:Page(-1) end)
    prev:SetPoint("TOPRIGHT",grid,"BOTTOM",-47,-15)
    local nextB = Button(parent,"›",32,23,function() view:Page(1) end)
    nextB:SetPoint("TOPLEFT",grid,"BOTTOM",47,-15)
    prev.label:SetFont(FONT,19,""); nextB.label:SetFont(FONT,19,"")
    view.pageText = Text(parent,13,TEXT,92)
    view.pageText:SetPoint("TOP",grid,"BOTTOM",0,-20); view.pageText:SetJustifyH("CENTER")

    local detail = CreateFrame("Frame",nil,parent)
    local detailX = 814
    local detailWidth = width-detailX
    detail:SetPoint("TOPLEFT",detailX,-6); detail:SetSize(detailWidth,height)
    Detail(view,detail,detailWidth,height)

    function view:Page(delta)
        local pages = math.max(1, math.ceil(#(self.list or {}) / (COLS * ROWS)))
        self.state.page = math.max(1, math.min(pages, self.state.page + delta))
        self:Render()
    end

    function view:Select(ref)
        self.state.selected = ref
        self:Render()
        V.ShowDetail(self, ref)
    end

    -- Najde stránku s kartou (z oznámení o objevu) a otevře ji.
    function view:Reveal(ref)
        self.state.category, self.state.status, self.state.query, self.state.zoneOnly = nil, "all", "", false
        self.state.bossInstance = nil
        search:SetText("")
        self:Refresh()
        for i, item in ipairs(self.list) do
            if item.ref == ref then self.state.page = math.floor((i - 1) / (COLS * ROWS)) + 1 break end
        end
        self:Select(ref)
    end

    function view:Render()
        local list = self.list or {}
        local per = COLS * ROWS
        local pages = math.max(1, math.ceil(#list / per))
        if self.state.page > pages then self.state.page = pages end
        local first = (self.state.page - 1) * per
        for i = 1, per do
            local item = list[first + i]
            if item then FillTile(self, self.tiles[i], item) else self.tiles[i]:Hide() end
        end
        self.empty:SetText(#list == 0 and "Žádná karta tomu neodpovídá." or "")
        self.pageText:SetText(#list > 0 and string.format("%d / %d", self.state.page, pages) or "")
        prev:SetShown(pages > 1); nextB:SetShown(pages > 1)
    end

    function view:Refresh()
        local ok, map = pcall(C_Map and C_Map.GetBestMapForUnit or function() end, "player")
        self.state.zone = ok and map or nil
        self.state.instanceMap = nil
        if self.state.zoneOnly and GetInstanceInfo then
            local _, kind, _, _, _, _, _, instanceMap = GetInstanceInfo()
            if kind == "party" or kind == "raid" then self.state.instanceMap = instanceMap end
        end
        local list, counts, instanceCounts = V.List(self.state)
        self.list = list
        if self.state.selected then
            local selected
            for _, item in ipairs(list) do
                if item.ref == self.state.selected then selected = item.ref break end
            end
            self.state.selected = selected
        end
        local found, total = 0, 0
        for key, c in pairs(counts) do
            if key ~= "wanted" then found, total = found + c.found, total + c.total end
        end
        local allFound, catalogTotal = found, total
        if self.state.category == "boss" then
            local selected = self.state.bossInstance
            local scope = selected == nil and counts.boss or instanceCounts[selected]
            found, total = scope and scope.found or 0, scope and scope.total or 0
        end
        if bossFilter then
            local selected = self.state.bossInstance
            local label = selected == 0 and "Bez přiřazené instance" or selected and instances[selected][1]
            bossFilter.label:SetText(label or "Všechny instance")
            bossFilter:SetShown(self.state.category == "boss")
        end
        local fraction = total > 0 and found/total or 0
        local percent = fraction > 0 and fraction < .01 and "<1" or tostring(math.floor(100*fraction))
        self.summary:SetText(catalogTotal > 0 and string.format("Uloveno %d z %d karet (%s %%)", found, total, percent)
            or "Chybí data karet (Data/BestiarData.lua).")
        if self.state.category == "wanted" and total > 0 then
            local days = math.max(1, math.ceil(T().WeekLeft() / 86400))
            self.summary:SetText(string.format("Hledá se · nový lov za %d %s · lovecké pečeti: %d", days,
                days == 1 and "den" or (days <= 4 and "dny" or "dní"), T().Seals()))
        end
        self.progress:SetWidth(math.max(1,(trackWidth-2*PROGRESS_INSET)*fraction))
        self.progress:SetShown(found>0)
        self.progressLight:SetShown(found>0)
        here:SetOn(self.state.zoneOnly)
        for _, b in ipairs(self.catButtons) do
            local c = type(b.key)=="string" and (counts[b.key] or { found = 0, total = 0 }) or { found = allFound, total = catalogTotal }
            if b.key == "wanted" then c = counts.wanted or { found = 0, total = 0 } end
            b.count:SetText(string.format("%d / %d", c.found, c.total))
            b:SetOn(b.key == (self.state.category or false))
        end
        for _, b in ipairs(self.statusButtons) do b:SetOn(b.key == self.state.status) end
        self:Render()
        V.ShowDetail(self, self.state.selected)
    end

    view:Refresh()
    return view
end
