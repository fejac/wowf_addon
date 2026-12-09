----------------------------------------------------------------------
-- České texty rozhraní hry (GlobalStrings).
--
-- Data\UIData.lua generuje web: WowfCZ_UIData["ERR_INV_FULL"] = "Inventář je plný."
-- Anglický text si addon bere přímo z klienta (_G[klíč]), takže vždy odpovídá buildu hry.
-- Globální řetězce se jen čtou, nikdy nepřepisují (viz část Popisky).
--
-- Dvě samostatné části, obě ve výchozím stavu vypnuté:
-- 1) Hlášky: chybové texty uprostřed obrazovky a systémové zprávy v chatu skládá klient sám a
--    posílá je už hotové. Addon hotový text porovná s anglickou předlohou ("You receive loot: %s."),
--    vytáhne z něj dosazené hodnoty a vloží je do české.
-- 2) Popisky (experimentální): text, který hra nastaví do tlačítka, nadpisu nebo nápovědy, addon
--    vymění za český.
----------------------------------------------------------------------

local ADDON_NAME, ns = ...

WowfCZ_UIData = WowfCZ_UIData or {}

local UI = {}
ns.UI = UI

local MIN_LITERAL = 5      -- předloha skoro jen ze zástupných znaků by seděla na cokoli
local MAX_FORM_PARTS = 3   -- |4jednotné:množné; v jedné předloze
local MAX_CAPTURES = 32
local CACHE_SIZE = 400

local function Opt(key)
    return WowfCZ_DB ~= nil and WowfCZ_DB[key] == true
end

local function OptDefaultOn(key)
    return WowfCZ_DB == nil or WowfCZ_DB[key] ~= false
end

----------------------------------------------------------------------
-- Předlohy se zástupnými znaky (%s, %d, %1$s, |4den:dny;)
----------------------------------------------------------------------

local CAPTURE = { s = "(.-)", c = "(.-)", x = "(.-)", X = "(.-)",
                  d = "(%-?%d+)", i = "(%-?%d+)", u = "(%d+)", f = "(%-?[%d%.]+)", g = "(%-?[%d%.]+)" }

-- Rozloží předlohu na části: { text = "…" }, { arg = pořadí, conv = "s" } a
-- { forms = { "day", "days" }, raw = "|4day:days;" }.
local function Tokenize(fmt)
    local parts, pos, len, nextArg = {}, 1, #fmt, 1
    local function literal(t)
        if t == "" then return end
        local last = parts[#parts]
        if last and last.text then
            last.text = last.text .. t
        else
            parts[#parts + 1] = { text = t }
        end
    end
    while pos <= len do
        local s = fmt:find("[%%|]", pos)
        if not s then
            literal(fmt:sub(pos))
            break
        end
        literal(fmt:sub(pos, s - 1))
        local rest = fmt:sub(s)
        local used
        if rest:sub(1, 2) == "%%" then
            literal("%")
            used = 2
        elseif rest:sub(1, 1) == "%" then
            local _, e, index, conv = rest:find("^%%(%d+)%$[-+0#]*%d*%.?%d*([sdifgucxX])")
            if not e then
                _, e, conv = rest:find("^%%[-+0#]*%d*%.?%d*([sdifgucxX])")
            end
            if e then
                local arg = tonumber(index)
                if not arg then
                    arg = nextArg
                    nextArg = nextArg + 1
                end
                parts[#parts + 1] = { arg = arg, conv = conv }
                used = e
            else
                literal("%")
                used = 1
            end
        else
            local _, e, a, b = rest:find("^|4([^:;|]+):([^;|]*);?")
            if e then
                parts[#parts + 1] = { forms = { a, b }, raw = rest:sub(1, e) }
                used = e
            else
                literal("|")
                used = 1
            end
        end
        pos = s + used
    end
    return parts
end

local function EscapePattern(text)
    return (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

-- Lua vzory pro hotovou zprávu. Vrací { patterns, args = pořadí zástupných znaků, literal, prefix } nebo nil.
local function Compile(en)
    local parts = Tokenize(en)
    local args, formParts, literalChars = {}, {}, 0
    for _, part in ipairs(parts) do
        if part.text then
            literalChars = literalChars + #(part.text:gsub("%s", ""))
        elseif part.arg then
            args[#args + 1] = part.arg
        else
            formParts[#formParts + 1] = part
        end
    end
    if #args == 0 and #formParts == 0 then return nil end  -- bez zástupných znaků stačí přesná shoda
    if #args > MAX_CAPTURES or #formParts > MAX_FORM_PARTS or literalChars < MIN_LITERAL then return nil end
    local patterns = {}
    local function build(index, choice)
        if index > #formParts then
            local pattern = { "^" }
            for _, part in ipairs(parts) do
                if part.text then
                    pattern[#pattern + 1] = EscapePattern(part.text)
                elseif part.arg then
                    pattern[#pattern + 1] = CAPTURE[part.conv] or "(.-)"
                else
                    pattern[#pattern + 1] = EscapePattern(choice[part])
                end
            end
            pattern[#pattern + 1] = "$"
            patterns[#patterns + 1] = table.concat(pattern)
            return
        end
        local part = formParts[index]
        -- klient tvar buď už vybral, nebo ho nechal na vykreslení (pak je ve zprávě celé |4…;)
        for _, form in ipairs({ part.forms[1], part.forms[2], part.raw }) do
            choice[part] = form
            build(index + 1, choice)
        end
    end
    build(1, {})
    local first = parts[1]
    return { patterns = patterns, args = args, literal = literalChars,
             prefix = first and first.text and #first.text >= 2 and first.text:sub(1, 2) or "" }
end

-- Dosadí zachycené hodnoty do české předlohy; nil, když česká chce hodnotu, která v anglické není.
local function Fill(cz, values)
    local out = {}
    for _, part in ipairs(Tokenize(cz)) do
        if part.text then
            out[#out + 1] = part.text
        elseif part.arg then
            local value = values[part.arg]
            if not value then return nil end
            out[#out + 1] = value
        else
            out[#out + 1] = part.raw  -- tvar podle čísla vybere hra při vykreslení
        end
    end
    return table.concat(out)
end

UI.Tokenize, UI.Compile, UI.Fill = Tokenize, Compile, Fill

----------------------------------------------------------------------
-- Slovník: anglický text klienta -> český
----------------------------------------------------------------------

-- Hodnoty, které hra před addony tají (životy, text v boji…), nejde porovnávat ani použít jako klíč.
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local exact, formats, buckets  -- přesný text -> český; předloha -> česká předloha; první dva znaky -> { předlohy }

local function BuildIndex()
    exact, formats, buckets = {}, {}, {}
    local exactKey = {}
    for key, cz in pairs(WowfCZ_UIData) do
        local en = _G[key]
        -- příkazy (/cast) a texty bez písmen se nepřekládají nikdy
        if type(en) == "string" and type(cz) == "string" and cz ~= "" and cz ~= en and not IsSecret(en)
            and key:sub(1, 6) ~= "SLASH_" and en:sub(1, 1) ~= "/" and en:find("%a") then
            local hasFormat = en:find("%%[%d%$%-%+#0%.]*[sdifgucxX]") ~= nil
            if hasFormat then formats[en] = formats[en] or cz end
            local compiled = en:find("[%%|]") and Compile(en)
            if compiled then
                compiled.cz = cz
                local list = buckets[compiled.prefix]
                if not list then
                    list = {}
                    buckets[compiled.prefix] = list
                end
                list[#list + 1] = compiled
            elseif not hasFormat then
                -- stejný anglický text pod víc klíči: přednost má chybová hláška
                local have = exactKey[en]
                if not have or (key:sub(1, 4) == "ERR_" and have:sub(1, 4) ~= "ERR_") then
                    exact[en], exactKey[en] = cz, key
                end
            end
        end
    end
    for _, list in pairs(buckets) do
        table.sort(list, function(a, b) return a.literal > b.literal end)  -- nejkonkrétnější předloha první
    end
end

local function MatchList(list, msg)
    if not list then return nil end
    for _, compiled in ipairs(list) do
        for _, pattern in ipairs(compiled.patterns) do
            local caps = { msg:match(pattern) }
            if #caps > 0 then
                local values = {}
                for i, arg in ipairs(compiled.args) do
                    if values[arg] == nil then values[arg] = caps[i] end
                end
                local cz = Fill(compiled.cz, values)
                if cz then return cz end
            end
        end
    end
    return nil
end

local function NewCache()
    return { items = {}, count = 0 }
end

-- Český text hotového textu, nebo nil. leading = zkoušet i předlohy začínající zástupným znakem
-- ("%s has come online.") - těch je hodně, u popisků se kvůli rychlosti vynechávají.
local function Lookup(msg, leading, cache)
    if IsSecret(msg) or type(msg) ~= "string" or msg == "" then return nil end
    local hit = cache.items[msg]
    if hit ~= nil then return hit or nil end
    if not exact then BuildIndex() end
    local cz = exact[msg] or MatchList(buckets[msg:sub(1, 2)], msg) or (leading and MatchList(buckets[""], msg)) or nil
    if cache.count >= CACHE_SIZE then
        cache.items, cache.count = {}, 0
    end
    cache.items[msg], cache.count = cz or false, cache.count + 1
    return cz
end

local messageCache, labelCache = NewCache(), NewCache()

local function TranslateMessage(msg)
    return Lookup(msg, true, messageCache)
end

local function TranslateLabel(text)
    if IsSecret(text) or type(text) ~= "string" or #text < 2 or not text:find("%a%a") then return nil end
    return Lookup(text, false, labelCache)
end

UI.TranslateMessage, UI.TranslateLabel = TranslateMessage, TranslateLabel

----------------------------------------------------------------------
-- Hlášky: chybové texty uprostřed obrazovky a systémové zprávy v chatu
----------------------------------------------------------------------

local CHAT_EVENTS = {
    "CHAT_MSG_SYSTEM", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "CHAT_MSG_CURRENCY", "CHAT_MSG_SKILL",
    "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_COMBAT_FACTION_CHANGE", "CHAT_MSG_COMBAT_HONOR_GAIN",
    "CHAT_MSG_COMBAT_MISC_INFO", "CHAT_MSG_TRADESKILLS", "CHAT_MSG_OPENING",
}
local ERROR_EVENTS = { "UI_ERROR_MESSAGE", "UI_INFO_MESSAGE" }

local function MessagesOn()
    return ns.IsEnabled() and Opt("uiMessages")
end

-- Filtr mění jen to, co ukáže okno chatu; ostatní addony dostávají událost s původním textem.
local function ChatFilter(self, event, msg, ...)
    if MessagesOn() then
        local ok, cz = pcall(TranslateMessage, msg)
        if ok and cz then return false, cz, ... end
    end
    return false
end

-- Chybové hlášky: události si převezmeme od UIErrorsFrame a jeho vlastní obsluze je předáme už
-- s českým textem. Blizzard kód se tím nemění (žádná jeho funkce se nepřepisuje).
local errorFrame
local takenEvents = {}

local function OnErrorEvent(_, event, a, b)
    local handler = UIErrorsFrame:GetScript("OnEvent")
    local hasType = b ~= nil  -- novější klient: (typ, text), starší: (text)
    local msg = hasType and b or a
    -- hlášky vypnuté hlavním vypínačem: háček zůstane do dalšího ApplyMessageHooks, text ale nesmí měnit
    local ok, cz = false, nil
    if MessagesOn() then ok, cz = pcall(TranslateMessage, msg) end
    if ok and cz then
        msg = cz
        ns.UseCzechFont(UIErrorsFrame, "ui")  -- výchozí font hlášek nemá českou diakritiku
    end
    if handler then
        if hasType then handler(UIErrorsFrame, event, a, msg) else handler(UIErrorsFrame, event, msg) end
    else
        UIErrorsFrame:AddMessage(msg, 1, 0.1, 0.1)
    end
end

local messagesHooked = false

-- Zapne / vypne háčky hlášek. Když jsou hlášky vypnuté, addon do chatu ani do chybových hlášek nesahá.
local function ApplyMessageHooks()
    local on = MessagesOn()
    if on == messagesHooked then return end
    messagesHooked = on
    local add, remove = ChatFrame_AddMessageEventFilter, ChatFrame_RemoveMessageEventFilter
    if add and remove then
        for _, event in ipairs(CHAT_EVENTS) do
            pcall(on and add or remove, event, ChatFilter)
        end
    end
    if UIErrorsFrame and UIErrorsFrame.GetScript then
        if on and not errorFrame then
            errorFrame = CreateFrame("Frame")
            errorFrame:SetScript("OnEvent", ns.Safe("chybová hláška", OnErrorEvent))
        end
        for _, event in ipairs(ERROR_EVENTS) do
            if on then
                if UIErrorsFrame:IsEventRegistered(event) then
                    takenEvents[event] = true
                    UIErrorsFrame:UnregisterEvent(event)
                    errorFrame:RegisterEvent(event)
                end
            elseif takenEvents[event] then
                takenEvents[event] = nil
                errorFrame:UnregisterEvent(event)
                UIErrorsFrame:RegisterEvent(event)
            end
        end
    end
end

UI.ApplyMessageHooks = ApplyMessageHooks

----------------------------------------------------------------------
-- Popisky: tlačítka, nadpisy, nápovědy (experimentální)
--
-- Globální řetězce hry se NEPŘEPISUJÍ: přepsaný řetězec by "nakazil" každý Blizzard kód, který ho
-- přečte, a ten pak nesmí pracovat s tajenými hodnotami (chyba "attempt to compare a secret number
-- value (execution tainted by 'WowfCZ')" třeba při otevření okna postavy). Místo toho addon čeká, až
-- hra text do popisku sama nastaví, a hotový anglický text v něm vymění za český.
----------------------------------------------------------------------

local labelsHooked = false
local labelBusy = false
local labelCount = 0

local function LabelsOn()
    return labelsHooked and ns.IsEnabled() and Opt("uiLabels")
end

local function SetLabel(obj, cz, fontTarget)
    obj:SetText(cz)
    if fontTarget then ns.UseCzechFont(fontTarget, "ui") end
end

-- obj: FontString nebo tlačítko; text: co do něj hra právě nastavila
local function ApplyLabel(obj, text, isButton)
    if labelBusy or obj.__wowfKeepEN then return end  -- popisek okna questu, který má podle nastavení zůstat anglicky
    local cz = TranslateLabel(text)
    if not cz then return end
    if obj.IsForbidden and obj:IsForbidden() then return end
    labelBusy = true
    pcall(SetLabel, obj, cz, isButton and obj:GetFontString() or obj)
    labelBusy = false
    labelCount = labelCount + 1
end

local function OnSetText(self, text)
    if LabelsOn() then pcall(ApplyLabel, self, text, false) end
end

local function OnButtonSetText(self, text)
    if LabelsOn() then pcall(ApplyLabel, self, text, true) end
end

-- SetFormattedText(předloha, hodnoty…): vyměníme předlohu a hodnoty necháme, jak jsou (smějí být i tajené).
local function ApplyFormat(obj, fmt, ...)
    if labelBusy or IsSecret(fmt) or type(fmt) ~= "string" then return end
    if not exact then BuildIndex() end
    local cz = formats[fmt]
    if not cz or (obj.IsForbidden and obj:IsForbidden()) then return end
    labelBusy = true
    local ok = pcall(obj.SetFormattedText, obj, cz, ...)
    if ok then pcall(ns.UseCzechFont, obj.GetFontString and obj:GetFontString() or obj, "ui") end
    labelBusy = false
    labelCount = labelCount + 1
end

local function OnSetFormattedText(self, fmt, ...)
    if LabelsOn() then pcall(ApplyFormat, self, fmt, ...) end
end

-- Texty zadané přímo v XML hra nenastavuje přes SetText - po otevření okna je projdeme jednou ručně.
local function ScanFrame(frame, depth)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    for _, region in ipairs({ frame:GetRegions() }) do
        if region.GetObjectType and region:GetObjectType() == "FontString" then
            ApplyLabel(region, region:GetText(), false)
        end
    end
    if depth < 6 then
        for _, child in ipairs({ frame:GetChildren() }) do ScanFrame(child, depth + 1) end
    end
end

local function ScanSoon(frame)
    if not LabelsOn() or type(frame) ~= "table" then return end
    C_Timer.After(0, function() pcall(ScanFrame, frame, 0) end)
end

local tipBusy = false

local function TranslateTooltip(tip)
    local name = tip:GetName()
    if not name then return end
    local changed = false
    for i = 1, tip:NumLines() do
        local line = _G[name .. "TextLeft" .. i]
        local cz = line and TranslateLabel(line:GetText())
        if cz then
            line:SetText(cz)
            ns.UseCzechFont(line, "ui")
            ns.TrackTooltipFont(line)
            changed = true
        end
    end
    if changed then
        tipBusy = true
        tip:Show()  -- přepočítá velikost tooltipu
        tipBusy = false
    end
end

local function WidgetMethods(widget)
    local meta = widget and getmetatable(widget)
    return meta and type(meta.__index) == "table" and meta.__index or nil
end

-- Háčky se nasazují jen se zapnutými popisky (při přihlášení) - bez nich addon do SetText nesahá.
local function HookLabels()
    if labelsHooked then return end
    labelsHooked = true
    local fontString = WidgetMethods(UIParent:CreateFontString())
    if fontString then
        hooksecurefunc(fontString, "SetText", OnSetText)
        hooksecurefunc(fontString, "SetFormattedText", OnSetFormattedText)
    end
    for _, kind in ipairs({ "Button", "CheckButton" }) do
        local methods = WidgetMethods(CreateFrame(kind))
        if methods then
            hooksecurefunc(methods, "SetText", OnButtonSetText)
            hooksecurefunc(methods, "SetFormattedText", OnSetFormattedText)
        end
    end
    if ShowUIPanel then hooksecurefunc("ShowUIPanel", ScanSoon) end
    if GameMenuFrame then GameMenuFrame:HookScript("OnShow", ScanSoon) end
    GameTooltip:HookScript("OnShow", function(tip)
        if tipBusy or not LabelsOn() then return end
        pcall(TranslateTooltip, tip)
    end)
end

UI.HookLabels = HookLabels

local function Count()
    local n = 0
    for _ in pairs(WowfCZ_UIData) do n = n + 1 end
    return n
end

local function OnLogin()
    ApplyMessageHooks()
    if ns.IsEnabled() and Opt("uiLabels") then HookLabels() end
end

----------------------------------------------------------------------
-- Příkaz /wowf ui (totéž je v nastavení na stránce Rozhraní a kouzla)
----------------------------------------------------------------------

ns.slash.ui = function(arg)
    if arg == "on" or arg == "off" then
        WowfCZ_DB.uiMessages = arg == "on"
        ApplyMessageHooks()
    elseif arg == "messages" then
        WowfCZ_DB.uiMessages = not Opt("uiMessages")
        ApplyMessageHooks()
    elseif arg == "labels" then
        WowfCZ_DB.uiLabels = not Opt("uiLabels")
        if Opt("uiLabels") then HookLabels() end
        ns.Print("Popisky rozhraní: " .. (Opt("uiLabels") and "česky" or "anglicky")
            .. " - už otevřená okna se změní po /reload.")
        return
    elseif arg ~= "" then
        print("  /wowf ui on|off - chybové a systémové hlášky česky")
        print("  /wowf ui labels - přepnout české popisky rozhraní (experimentální)")
        return
    end
    ns.Print("Rozhraní (" .. Count() .. " překladů): hlášky " .. (Opt("uiMessages") and "česky" or "anglicky")
        .. ", popisky " .. (LabelsOn() and ("česky, přeloženo " .. labelCount) or "anglicky") .. ".")
end

ns.loginHooks[#ns.loginHooks + 1] = { "texty rozhraní", OnLogin }
