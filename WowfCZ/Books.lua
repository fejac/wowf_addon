----------------------------------------------------------------------
-- WoWF.cz - knihy, dopisy, tabule a nápisy (okno pro čtení, ItemTextFrame)
--
--   * překlad: WowfCZ_BookData[ID] = { e = anglický název, t = český název, p = { [strana] = text },
--     s = { [strana] = podpis anglické strany } } - ID předmětu, u herních objektů -ID objektu
--   * dabing: strana "b<ID>-page<strana>" z balíčku dabingu (Voice.ReadBook)
-- Hra addonu neřekne, kterou knihu hráč čte - jen její název a text strany. Kniha se pozná podle GUID
-- objektu (tabule, nápis), podle předmětu, který hráč právě použil v batohu, jinak podle anglického názvu
-- a začátku strany (podpis - PageSig musí počítat stejně jako export.book_signature na webu).
----------------------------------------------------------------------

local _, ns = ...

WowfCZ_BookData = WowfCZ_BookData or {}

local SIG_LEN = 32
local SIG_MIN = 12          -- kratší podpis (prázdná strana, jedno slovo) nestačí na nalezení knihy jen podle textu
local ITEM_WINDOW = 3       -- s: kniha otevřená do té doby po použití předmětu z batohu je ten předmět
local BOOK_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local HTML_TYPES = { "P", "H1", "H2", "H3" }

local function BookCz() return ns.IsEnabled() and WowfCZ_DB.bookText ~= "en" end
local function Data() return WowfCZ_BookData end
local function SecretValue(v) return issecretvalue and issecretvalue(v) end

local function PageSig(text)
    if type(text) ~= "string" or SecretValue(text) then return "" end
    text = text:gsub("<[^>]*>", " "):gsub("%$[Bb]", " "):lower():gsub("[^a-z0-9]", "")
    return text:sub(1, SIG_LEN)
end

----------------------------------------------------------------------
-- Která kniha je otevřená
----------------------------------------------------------------------

-- Předmět použitý v batohu (pravé tlačítko na dopis, deník…)
local lastItem = { id = nil, at = 0 }

local function RememberItem(bag, slot)
    local get = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
    local id = get and bag and slot and get(bag, slot)
    if id then lastItem.id, lastItem.at = id, GetTime() end
end

local function RecentItem(title)
    if lastItem.id and GetTime() - lastItem.at <= ITEM_WINDOW then
        local name = GetItemInfo and GetItemInfo(lastItem.id)
        if name == title then return lastItem.id end
    end
end

-- Tabule, nápis, kniha na stole: GUID herního objektu "GameObject-0-…-<ID objektu>-…"
local function ObjectBookID()
    local guid = UnitGUID("npc")
    if type(guid) ~= "string" or SecretValue(guid) then return nil end
    local id = guid:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    return id and -tonumber(id)
end

local byTitle, bySig
local function Indexes()
    if not byTitle then
        byTitle, bySig = {}, {}
        for id, book in pairs(Data()) do
            if type(book) == "table" then
                if type(book.e) == "string" then
                    local list = byTitle[book.e] or {}
                    list[#list + 1] = id
                    byTitle[book.e] = list
                end
                for page, sig in pairs(type(book.s) == "table" and book.s or {}) do
                    local key = page .. ":" .. sig
                    if #sig >= SIG_MIN and bySig[key] == nil then bySig[key] = id end
                end
            end
        end
    end
    return byTitle, bySig
end

local function Fits(id, page, sig)
    local book = Data()[id]
    return book and type(book.s) == "table" and book.s[page] == sig
end

local function Lookup(title, page, text)
    local data = Data()
    local sig = PageSig(text)
    local object, item = ObjectBookID(), RecentItem(title)
    if object and data[object] then return object end
    if item and data[item] then return item end
    local titles, sigs = Indexes()
    local list = type(title) == "string" and not SecretValue(title) and titles[title]
    if list then
        for _, id in ipairs(list) do
            if Fits(id, page, sig) then return id end
        end
        if #list == 1 then return list[1] end  -- jediná kniha toho jména (text se mohl hotfixem změnit)
    end
    -- název se neshoduje (přejmenovaný předmět, jiný název objektu): podle začátku strany
    if #sig >= SIG_MIN then return sigs[page .. ":" .. sig] end
end

----------------------------------------------------------------------
-- Okno knihy
----------------------------------------------------------------------

-- cur = otevřená kniha: id (nil = bez překladu), strana, anglický název a text strany
local cur = { id = nil, page = 1, title = nil, en = nil, captureID = nil }
local flipped = false  -- přepínač CZ/EN v okně: opak nastavení, dokud se kniha nezavře
local dialoguePages = {}
local dialoguePage, dialogueButton, dialogueToggle
local dialogueTextReady = false

local function DialogueBooks()
    return DUIBookFrame and ItemTextFrame and ItemTextFrame.IsEventRegistered
        and not ItemTextFrame:IsEventRegistered("ITEM_TEXT_READY")
end

local function Book() return cur.id and Data()[cur.id] end

local function PageCz()
    local book = Book()
    return book and type(book.p) == "table" and book.p[cur.page] or nil
end

-- Personal library is independent of optional export capture and translation settings.
WowfCZBooks = {}
local Library = WowfCZBooks
local demoLibrary
-- Knihovna je pro každou postavu podle GUID. Jméno nestačí: WoW Forever vrací z UnitName jen první část
-- jména, takže postavy "Alpik Banker" a "Alpik Medded" by sdílely jednu knihovnu. Knihovnu uloženou
-- starší verzí pod "Realm-Jméno" nejde přiřadit jedné postavě - každá s tím jménem dostane její kopii.
local libraryKey
local function RealLibrary()
    WowfCZ_DB = WowfCZ_DB or {}
    WowfCZ_DB.library = WowfCZ_DB.library or {}
    local lib = WowfCZ_DB.library
    local nameKey = (GetRealmName and GetRealmName() or "?") .. "-" .. (UnitName and UnitName("player") or "?")
    if not libraryKey then
        local guid = UnitGUID and UnitGUID("player")
        if guid and not (issecretvalue and issecretvalue(guid)) then
            libraryKey = guid
            if lib[guid] == nil and type(lib[nameKey]) == "table" then
                local function Copy(t)
                    local out = {}
                    for k, v in pairs(t) do out[k] = type(v) == "table" and Copy(v) or v end
                    return out
                end
                lib[guid] = Copy(lib[nameKey])
            end
        end
    end
    local key = libraryKey or nameKey
    lib[key] = lib[key] or {}
    return lib[key]
end
function Library.Entries() return demoLibrary or RealLibrary() end
function Library.IsDemo() return demoLibrary ~= nil end
function Library.SetDemo(enabled)
    demoLibrary = nil
    if enabled then
        demoLibrary = {}
        local ids = {}
        for id, book in pairs(Data()) do
            if type(book) == "table" and type(book.p) == "table" and next(book.p) then ids[#ids+1] = id end
        end
        table.sort(ids)
        for i=1,math.min(6,#ids) do
            local id, pages = ids[i], {}
            for page,text in pairs(Data()[id].p) do pages[page] = text end
            demoLibrary[tostring(id)] = { id=id, title=Data()[id].t or Data()[id].e, pages=pages }
        end
        if not next(demoLibrary) then
            demoLibrary.sample = { title="Deník poutníka", pages={
                [1]="Ráno jsem vyrazil po cestě lemované starými duby. Za posledním stavením se rozprostírala mlha a z lesa se ozýval zpěv ptáků.\n\nDo tohoto deníku si zapíšu místa, která na své cestě objevím.",
                [2]="U mostu jsem potkal obchodníka. Vyprávěl mi o dávno opuštěné věži a knize, která v ní prý dodnes leží.\n\nAž dorazím do hostince, pokusím se o té věži dozvědět více."} }
            demoLibrary.letter = { title="Dopis z hostince", pages={
                [1]="Milý příteli,\n\nnašel jsem přístřeší a teplé jídlo. Hostinský slíbil, že ti předá tento dopis, pokud půjdeš kolem. Počkám tu do úsvitu.\n\nTvůj spolucestující"} }
        end
    end
    if Library.OnChanged then Library.OnChanged() end
end
local function RememberPage()
    if not cur.captureID or not cur.title then return end
    local entries = RealLibrary()
    local key = tostring(cur.captureID)
    local rec = entries[key] or { pages = {} }
    entries[key] = rec
    local changed = rec.pages[cur.page] ~= cur.en or rec.id ~= cur.id
    rec.id, rec.title = cur.id, cur.title
    rec.pages[cur.page] = cur.en
    if changed and Library.OnChanged then Library.OnChanged() end
    if cur.id and cur.readID ~= cur.id and Library.OnRead then
        cur.readID = cur.id
        Library.OnRead(cur.id)
    end
end
function Library.Title(rec)
    local book = rec.id and Data()[rec.id]
    return book and book.t or rec.title
end
function Library.Pages(rec)
    local out, book = {}, rec.id and Data()[rec.id]
    for number, original in pairs(rec.pages) do
        local text = book and book.p and book.p[number] or original
        text = text:gsub("<[Bb][Rr]%s*/?>", "\n"):gsub("</[Pp]>", "\n\n"):gsub("<[^>]*>", "")
        out[#out + 1] = { number = number, text = ns.ExpandVariables(text) }
    end
    table.sort(out, function(a,b) return a.number < b.number end)
    return out
end
function Library.Clips(rec)
    local out, V = {}, WowfCZVoice
    for _,page in ipairs(Library.Pages(rec)) do
        local clip = V and V.BookClip and V.BookClip(rec.id, page.number)
        if clip then out[#out + 1] = clip end
    end
    return out
end

local function WantCz() return BookCz() ~= flipped end

local savedFonts
local function PageFonts(cz)
    local f = ItemTextPageText
    if not (f and f.SetFont and f.GetFont) then return end
    if not savedFonts then
        savedFonts = {}
        for _, t in ipairs(HTML_TYPES) do
            local ok, path, size, flags = pcall(f.GetFont, f, t)
            if ok and path then savedFonts[t] = { path, size, flags } end
        end
    end
    -- SimpleHTML: písmo zvlášť pro odstavce a nadpisy; výchozí písmo hry diakritiku neumí
    for t, font in pairs(savedFonts) do
        if not (cz and pcall(f.SetFont, f, t, ns.FontPath(), font[2] or 13, font[3] or "")) then
            pcall(f.SetFont, f, t, font[1], font[2] or 13, font[3] or "")
        end
    end
end

local function TitleFontString()
    if ItemTextTitleText then return ItemTextTitleText end
    if ItemTextFrame and ItemTextFrame.GetTitleText then return ItemTextFrame:GetTitleText() end
    return ItemTextFrameTitleText
end

local function SetTitle(text)
    if not text then return end
    local fs = TitleFontString()
    if ItemTextTitleText then
        ItemTextTitleText:SetText(text)
    elseif ItemTextFrame and ItemTextFrame.SetTitle then
        ItemTextFrame:SetTitle(text)
    elseif fs then
        fs:SetText(text)
    end
    if fs then ns.UseCzechFont(fs, "ui") end
end

local function SetPage(text)
    local f = ItemTextPageText
    if not f then return end
    f:SetText(text)
    local scroll = ItemTextScrollFrame
    if scroll then
        if scroll.UpdateScrollChildRect then pcall(scroll.UpdateScrollChildRect, scroll) end
        if scroll.SetVerticalScroll then pcall(scroll.SetVerticalScroll, scroll, 0) end
    end
end

local function UpdateButtons()
    local toggle, voice = _G["WOWF_ToggleButtonBook"], _G["WOWF_VoiceButtonBook"]
    if not toggle then return end
    if PageCz() then
        toggle:Enable()
        toggle:SetText("Kniha [" .. (WantCz() and "EN" or "CZ") .. "]")
    else
        toggle:SetText("Kniha [—]")
        toggle:Disable()
    end
    local V = WowfCZVoice
    local clip = V and V.BooksEnabled and V.BooksEnabled() and cur.id and V.BookClip(cur.id, cur.page)
    if clip then
        voice:SetText(V.current == clip and "Zastavit" or "Přečíst")
        voice:Show()
    else
        voice:Hide()
    end
end

-- Text strany podle nastavení a přepínače: český, nebo anglický originál (ten tam hra dala sama)
local function ApplyPage()
    local cz, book = PageCz(), Book()
    local showCz = cz ~= nil and WantCz()
    if showCz or savedFonts then PageFonts(showCz) end  -- písmo zůstává z minulé strany
    if showCz then
        SetPage(ns.ExpandVariables(cz))
        if book.t then SetTitle(ns.ExpandVariables(book.t)) end
    elseif cur.shownCz then  -- přepnuto zpět na originál
        SetPage(cur.en or "")
        if cur.title then SetTitle(cur.title) end
    end
    cur.shownCz = showCz
    UpdateButtons()
end

local function OnBegin()
    dialoguePages, dialoguePage = {}, nil
    cur.id, cur.page, cur.title, cur.en, cur.shownCz = nil, 1, nil, nil, false
    cur.captureID = nil
    cur.readID = nil
    flipped = false
end

local function OnReady(external)
    if not ItemTextGetText then return end
    local title = ItemTextGetItem and ItemTextGetItem()
    local page = ItemTextGetPage and ItemTextGetPage() or 1
    local text = ItemTextGetText()
    if SecretValue(text) or SecretValue(title) then return end
    if type(text) ~= "string" or type(title) ~= "string" then return end
    if type(page) ~= "number" or page < 1 then page = 1 end
    cur.page, cur.title, cur.en = page, title, text
    -- další strany patří stejné knize; první strana ji určí
    if not cur.id then cur.id = Lookup(title, cur.page, text) end
    -- Neznámé ID nevymýšlíme: originál zůstane pod názvem a podpisem, web ho může
    -- přiřadit ke známé knize. Neukládají se jen knihy, pro které existuje překlad.
    if not cur.captureID then
        cur.captureID = ObjectBookID() or RecentItem(title) or cur.id
            or ("unknown:" .. title .. ":" .. PageSig(text))
    end
    ns.Capture.Into("books", cur.captureID, { title = title, ["page" .. page] = text })
    if external then
        -- DialogueUI prochází stránky kvůli cache, ne kvůli čtení hráčem.
        dialoguePages[page] = { title = title, text = text }
        return
    end
    RememberPage()
    cur.shownCz = false  -- hra do okna právě dala anglický originál
    ApplyPage()
    local V = WowfCZVoice
    if cur.id and V and V.ReadBook and V.AutoPlay() then V.ReadBook(cur.id, cur.page) end
end

local function OnClosed()
    if WowfCZVoice and WowfCZVoice.OnBookClosed then WowfCZVoice.OnBookClosed() end
    OnBegin()
end

local function Toggle()
    flipped = not flipped
    ApplyPage()
end

local function ToggleVoice()
    local V = WowfCZVoice
    local clip = V and cur.id and V.BookClip(cur.id, cur.page)
    if not clip then return end
    if V.current == clip then V.Next() else V.ReadBook(cur.id, cur.page, true) end
end

local function CreateButtons()
    if not ItemTextFrame or _G["WOWF_ToggleButtonBook"] then return end
    local create = ns.Gamepad and ns.Gamepad.CreateNativeControl or CreateFrame
    local toggle = create("Button", "WOWF_ToggleButtonBook", ItemTextFrame, "UIPanelButtonTemplate")
    toggle:SetSize(100, 22)
    toggle:SetPoint("TOPRIGHT", ItemTextFrame, "TOPRIGHT", -30, -2)
    toggle:SetScript("OnClick", ns.Safe("přepínač knihy", Toggle))
    local voice = create("Button", "WOWF_VoiceButtonBook", ItemTextFrame, "UIPanelButtonTemplate")
    voice:SetSize(80, 22)
    voice:SetPoint("RIGHT", toggle, "LEFT", -4, 0)
    voice:SetScript("OnClick", ns.Safe("dabing knihy", ToggleVoice))
    voice:Hide()
    for _, b in ipairs({ toggle, voice }) do
        local fs = b:GetFontString()
        if fs then ns.UseCzechFont(fs, "ui") end
    end
    if WowfCZVoice and WowfCZVoice.Listen then
        WowfCZVoice.Listen(function()
            if ItemTextFrame:IsShown() then UpdateButtons() end
        end)
    end
end

----------------------------------------------------------------------
-- Přehrávač: název a text strany (Voice.Describe)
----------------------------------------------------------------------

if WowfCZVoice then
    local V = WowfCZVoice
    V.BookInfo = function(id, page)
        local book = Data()[id]
        if type(book) ~= "table" then return nil end
        local text = type(book.p) == "table" and book.p[page]
        return { title = book.t and ns.ExpandVariables(book.t) or book.e,
                 text = text and ns.ExpandVariables(text) or nil }
    end
    if V.PART_UPPER then V.PART_UPPER.book = "KNIHA" end
    if V.ACCENT then V.ACCENT.book = { 0.85, 0.7, 0.45 } end
    if V.ICON then V.ICON.book = BOOK_ICON end
end

----------------------------------------------------------------------
-- Události
----------------------------------------------------------------------

-- Hra vyplní okno ve svém OnEvent; náš text se zapíše až po ní (událost zaregistrovaná až po přihlášení
-- přijde později než té herní - na pořadí se ale nespoléháme a přepisujeme z háčku jejího OnEvent).
local HANDLERS = { ITEM_TEXT_BEGIN = OnBegin, ITEM_TEXT_READY = OnReady, ITEM_TEXT_CLOSED = OnClosed }

ns.loginHooks[#ns.loginHooks + 1] = { "okno knih", function()
    if not ItemTextFrame then return end
    CreateButtons()
    ItemTextFrame:HookScript("OnEvent", ns.Safe("okno knihy", function(_, event)
        local fn = HANDLERS[event]
        if fn then fn() end
    end))
    ItemTextFrame:HookScript("OnHide", ns.Safe("zavření knihy", function()
        if cur.title then OnClosed() end
    end))
    local remember = ns.Safe("předmět z batohu", RememberItem)
    if C_Container and C_Container.UseContainerItem then
        hooksecurefunc(C_Container, "UseContainerItem", remember)
    end
    if UseContainerItem and UseContainerItem ~= (C_Container and C_Container.UseContainerItem) then
        hooksecurefunc("UseContainerItem", remember)
    end
end }

-- DialogueUI odregistruje ItemTextFrame. Jeho cache sledujeme vlastním
-- posluchačem; přehrávání řídí až zobrazená stránka, nikoli ITEM_TEXT_READY.
local function UpdateDialogueButton()
    if dialogueToggle then
        local book = Book()
        local available = book and type(book.p)=="table" and next(book.p) ~= nil
        dialogueToggle:SetShown(available and dialogueTextReady or false)
        dialogueToggle:SetText(WantCz() and "EN" or "CZ")
    end
    if not dialogueButton then return end
    local V = WowfCZVoice
    local clip = V and V.Enabled() and V.BooksEnabled() and cur.id and V.BookClip(cur.id, cur.page)
    dialogueButton:SetShown(clip ~= nil and clip ~= false)
    if clip then dialogueButton:SetText(V.current == clip and "Zastavit" or "Přečíst") end
end

local function SyncDialoguePage()
    local f = DUIBookFrame
    if not (DialogueBooks() and f:IsShown() and f.GetCurrentPage) then return end
    if ns.DialogueBookText and ns.DialogueBookText.IsUpdating(f) then return end
    local page = f:GetCurrentPage()
    local data = dialoguePages[page]
    if not data then return end
    cur.page, cur.title, cur.en = page, data.title, data.text
    RememberPage()
    if dialoguePage ~= page then
        dialoguePage = page
        local V = WowfCZVoice
        if cur.id and V and V.AutoPlay() then V.ReadBook(cur.id, page) end
    end
    UpdateDialogueButton()
end

local dialogueHooked
local function HookDialogueBooks()
    local f = DUIBookFrame
    if dialogueHooked or not (f and f.ShowUI and f.GetCurrentPage) then return end
    dialogueHooked = true
    local function AttachText()
        dialogueTextReady = ns.DialogueBookText and ns.DialogueBookText.Attach(f,function()
            return Book(), ns.IsEnabled() and WowfCZ_DB.dialogueUI ~= false and WantCz(), cur.title
        end)
        return dialogueTextReady
    end
    -- DialogueUI creates the scroll renderer in Init, on first book opening.
    if type(f.Init)=="function" then hooksecurefunc(f,"Init",ns.Safe("text knihy DialogueUI",AttachText)) end
    AttachText()
    -- Vzniká mimo okno a pak se do něj přesune (Gamepad.CreateDetached), ať háček navigace ovladače
    -- na CreateFrame nepřestavuje otevřené okno z kódu addonu.
    local detached = ns.Gamepad and ns.Gamepad.CreateDetached or CreateFrame
    dialogueToggle = detached("Button","WOWF_ToggleButtonDialogueBook",f,"UIPanelButtonTemplate")
    dialogueToggle:SetSize(48,22)
    dialogueToggle:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",-16,8)
    dialogueToggle:SetScript("OnClick",ns.Safe("jazyk knihy DialogueUI",function()
        local page = f:GetCurrentPage()
        flipped = not flipped
        if f.RebuildContentFromCache then f:RebuildContentFromCache() end
        if f.ScrollToPage then f:ScrollToPage(page) end
        UpdateDialogueButton()
    end))
    local toggleFont=dialogueToggle:GetFontString()
    if toggleFont then ns.UseCzechFont(toggleFont,"ui") end
    dialogueToggle:Hide()
    dialogueButton = detached("Button", "WOWF_VoiceButtonDialogueBook", f, "UIPanelButtonTemplate")
    dialogueButton:SetSize(100, 22)
    dialogueButton:SetPoint("BOTTOM", f, "BOTTOM", 0, 8)
    dialogueButton:SetScript("OnClick", ns.Safe("dabing knihy DialogueUI", function()
        SyncDialoguePage()
        ToggleVoice()
        UpdateDialogueButton()
    end))
    local fs = dialogueButton:GetFontString()
    if fs then ns.UseCzechFont(fs, "ui") end
    dialogueButton:Hide()
    hooksecurefunc(f, "ShowUI", ns.Safe("kniha DialogueUI", function()
        if AttachText() and f.RebuildContentFromCache then f:RebuildContentFromCache() end
        -- Init vytváří UpdatePagination až při prvním otevření.
        if not f.__wowfBookPagination and f.ScrollFrame and f.ScrollFrame.UpdatePagination then
            f.__wowfBookPagination = true
            hooksecurefunc(f.ScrollFrame, "UpdatePagination", ns.Safe("strana DialogueUI", SyncDialoguePage))
        end
        SyncDialoguePage()
    end))
    f:HookScript("OnHide", ns.Safe("zavření knihy DialogueUI", OnClosed))
    if WowfCZVoice and WowfCZVoice.Listen then WowfCZVoice.Listen(UpdateDialogueButton) end
end

local dialogueEvents = CreateFrame("Frame")
dialogueEvents:RegisterEvent("ADDON_LOADED")
for event in pairs(HANDLERS) do dialogueEvents:RegisterEvent(event) end
dialogueEvents:SetScript("OnEvent", ns.Safe("událost knihy DialogueUI", function(_, event)
    if event == "ADDON_LOADED" then HookDialogueBooks(); return end
    if not DialogueBooks() then return end
    if event == "ITEM_TEXT_READY" then
        OnReady(true)
    elseif event == "ITEM_TEXT_BEGIN" then
        OnBegin()
        UpdateDialogueButton()
    elseif event == "ITEM_TEXT_CLOSED" then
        -- BookKeepUIOpen dovoluje číst dál i po ukončení interakce.
        if not DUIBookFrame:IsShown() then OnClosed() end
    end
end))
ns.loginHooks[#ns.loginHooks + 1] = { "knihy DialogueUI", HookDialogueBooks }

ns.slash.book = function()
    if not cur.title then
        ns.Print("Žádná kniha není otevřená.")
        return
    end
    ns.Print(("Kniha: %s, strana %d, ID %s, překlad strany: %s, podpis: %s"):format(tostring(cur.title), cur.page,
        tostring(cur.id or "nenalezeno"), PageCz() and "ano" or "ne", PageSig(cur.en)))
end
