----------------------------------------------------------------------
-- České názvy a popisy kouzel, schopností a talentů v tooltipech.
--
-- Data\SpellData.lua generuje web:
--   WowfCZ_SpellData[spellID] = {
--       e = "Fireball", n = "Ohnivá koule",        -- anglický a český název
--       en = "…causes $s1 Fire damage…", d = "…",  -- šablona popisu anglicky a česky
--       ea = "…", a = "…",                         -- totéž pro popis efektu (buff / debuff)
--   }
-- Hra vrací popis už s dosazenými čísly. Addon proto řádek tooltipu porovná s anglickou
-- šablonou, vytáhne z něj hodnoty proměnných ($s1, $d, ${…}) a dosadí je do české šablony.
-- Podmínky $?…[…][…] se rozvinou do variant, odkazy $@spelldesc/$@spellaura/$@spellname se přeloží
-- podle záznamu odkazovaného kouzla. Když šablona nesedí (text změněný hotfixem), řádek zůstane anglicky.
-- Všechno je ve výchozím stavu vypnuté - zapíná se v průvodci, v nastavení (Rozhraní a kouzla) nebo /wowf spell on.
----------------------------------------------------------------------

local ADDON_NAME, ns = ...

WowfCZ_SpellData = WowfCZ_SpellData or {}

local Spells = {}
ns.Spells = Spells

local MAX_CAPTURES = 32   -- limit Lua vzorů
local MIN_LITERAL = 8     -- šablona skoro jen z proměnných by seděla na jakýkoli řádek
local MAX_FORM_PARTS = 4  -- tvarů $l / $g v jedné šabloně (každý zdvojnásobí počet vzorů)
local MAX_MISSES = 60
local MAX_VARIANTS = 16   -- variant šablony z podmínek $?…[…][…]
local MAX_DEPTH = 3       -- vnoření $@spelldesc (popis odkazuje na popis jiného kouzla)

local function Opt(key)
    return WowfCZ_DB ~= nil and WowfCZ_DB[key] == true
end

local function OptDefaultOn(key)
    return WowfCZ_DB == nil or WowfCZ_DB[key] ~= false
end

-- Hodnoty, které hra před addony tají (text v boji…), nejde porovnávat ani použít jako klíč.
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function Trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

----------------------------------------------------------------------
-- Šablony
----------------------------------------------------------------------

-- Rozloží šablonu na části: { text = "…" }, { key = "$s1" } (hodnota z tooltipu),
-- { forms = {…}, plural = true } ($lbod:body:bodů;) a { forms = {…} } ($gjeho:její;).
local function Tokenize(s)
    local parts, pos, len = {}, 1, #s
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
        local d = s:find("$", pos, true)
        if not d then
            literal(s:sub(pos))
            break
        end
        literal(s:sub(pos, d - 1))
        local rest = s:sub(d)
        local tok = rest:match("^%${[^}]*}%.%d+") or rest:match("^%${[^}]*}")
            or rest:match("^%$@%l+%d+") or rest:match("^%$<[^>]+>")
            or rest:match("^%$/%d+;%d*%a%a?%d*")
        if tok then
            parts[#parts + 1] = { key = tok }
        else
            local kind, body = rest:match("^%$([lLgG])([^:;%$]+:[^;%$]*);")
            if kind then
                tok = "$" .. kind .. body .. ";"
                local forms = {}
                for form in (body .. ":"):gmatch("([^:]*):") do forms[#forms + 1] = Trim(form) end
                parts[#parts + 1] = { forms = forms, plural = kind == "l" or kind == "L" }
            else
                tok = rest:match("^%$%d*%a%a?%d*")
                if tok and #tok > 1 then
                    parts[#parts + 1] = { key = tok }
                else
                    tok = "$"
                    literal(tok)
                end
            end
        end
        pos = d + #tok
    end
    return parts
end

local compiled = {}  -- anglická šablona -> { patterns = {…}, keys = {…} } nebo false

local function EscapePattern(text)
    return (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%s+", "%%s+"))
end

-- Lua vzory, které z řádku tooltipu vytáhnou hodnoty proměnných. Tvary $lpoint:points; a $ghis:her;
-- se do vzoru píšou doslova - pro každou kombinaci tvarů jeden vzor (Lua vzory neumí "nebo").
local function Compile(en)
    local c = compiled[en]
    if c ~= nil then return c end
    c = false
    if not en:find("$?", 1, true) then  -- podmínky $?s123[…][…] neumíme
        local parts = Tokenize(Trim(en))
        local keys, formParts, literalChars = {}, {}, 0
        for _, part in ipairs(parts) do
            if part.text then
                literalChars = literalChars + #(part.text:gsub("%s", ""))
            elseif part.key then
                keys[#keys + 1] = part.key
            else
                formParts[#formParts + 1] = part
            end
        end
        if #keys <= MAX_CAPTURES and literalChars >= MIN_LITERAL and #formParts <= MAX_FORM_PARTS then
            local patterns = {}
            local function build(index, choice)
                if index > #formParts then
                    local pattern = { "^%s*" }
                    for i, part in ipairs(parts) do
                        if part.text then
                            local escaped = EscapePattern(part.text)
                            -- Odkazovaný popis může být prázdný (jeho podmínka neplatí) - mezera
                            -- kolem něj pak v tooltipu chybí.
                            local before, after = parts[i - 1], parts[i + 1]
                            if after and after.key and after.key:find("^%$@spell") then
                                escaped = escaped:gsub("%%s%+$", "%%s*")
                            end
                            if before and before.key and before.key:find("^%$@spell") then
                                escaped = escaped:gsub("^%%s%+", "%%s*")
                            end
                            pattern[#pattern + 1] = escaped
                        elseif part.key then
                            pattern[#pattern + 1] = "(.-)"
                        else
                            pattern[#pattern + 1] = EscapePattern(choice[part])
                        end
                    end
                    pattern[#pattern + 1] = "%s*$"
                    patterns[#patterns + 1] = table.concat(pattern)
                    return
                end
                local part = formParts[index]
                for _, form in ipairs(part.forms) do
                    choice[part] = form
                    build(index + 1, choice)
                end
            end
            build(1, {})
            c = { patterns = patterns, keys = keys }
        end
    end
    compiled[en] = c
    return c
end

-- Podmínky $?cond[A][B] (i řetězy $?a[A]?b[B][C]) hra vyhodnotí a do tooltipu dá jen jednu větev.
-- Šablonu proto rozvineme do všech variant; path popisuje zvolené větve, aby šlo spárovat
-- anglickou a českou variantu se stejnými volbami.
local function CloseBracket(s, open)
    local depth = 0
    for i = open, #s do
        local c = s:sub(i, i)
        if c == "[" then
            depth = depth + 1
        elseif c == "]" then
            depth = depth - 1
            if depth == 0 then return i end
        end
    end
end

local function Expand(s)
    local d = s:find("$?", 1, true)
    if not d then return { { text = s, path = "" } } end
    local branches, pos = {}, d + 2
    while true do
        local open = s:find("[", pos, true)
        local close = open and CloseBracket(s, open)
        if not close then return nil end
        branches[#branches + 1] = s:sub(open + 1, close - 1)
        pos = close + 1
        local nextChar = s:sub(pos, pos)
        if nextChar == "[" then
            close = CloseBracket(s, pos)
            if not close then return nil end
            branches[#branches + 1] = s:sub(pos + 1, close - 1)
            pos = close + 1
            break
        elseif nextChar == "?" then
            pos = pos + 1  -- další podmínka řetězu, pokračuje až za ní
        else
            branches[#branches + 1] = ""  -- bez větve "jinak"
            break
        end
    end
    local rest = Expand(s:sub(pos))
    if not rest then return nil end
    local prefix, out = s:sub(1, d - 1), {}
    for i, branch in ipairs(branches) do
        local inner = Expand(branch)
        if not inner then return nil end
        for _, b in ipairs(inner) do
            for _, r in ipairs(rest) do
                if #out >= MAX_VARIANTS then return nil end
                out[#out + 1] = { text = prefix .. b.text .. r.text, path = i .. "(" .. b.path .. ")" .. r.path }
            end
        end
    end
    return out
end

local variantPairs = {}  -- en .. "\0" .. cz -> { { en, cz }, … }

-- Dvojice anglická / česká šablona pro každou variantu podmínek. Delší varianty první:
-- kratší by jinak koncovou proměnnou spolkla i text, který v ní není.
local function Pairs(en, cz)
    local cacheKey = en .. "\0" .. cz
    local list = variantPairs[cacheKey]
    if list then return list end
    list = { { en, cz } }
    if en:find("$?", 1, true) then
        local enVariants, czVariants = Expand(en), Expand(cz)
        if enVariants and czVariants then
            local czByPath = {}
            for _, v in ipairs(czVariants) do czByPath[v.path] = v.text end
            list = {}
            for _, v in ipairs(enVariants) do
                if czByPath[v.path] then list[#list + 1] = { v.text, czByPath[v.path] } end
            end
            table.sort(list, function(a, b) return #a[1] > #b[1] end)
        end
    end
    variantPairs[cacheKey] = list
    return list
end

-- Hodnoty proměnných z řádku tooltipu, nebo nil, když řádek šabloně neodpovídá.
local function Extract(en, text)
    local c = Compile(en)
    if not c then return nil end
    for _, pattern in ipairs(c.patterns) do
        local caps = { text:match(pattern) }
        if #caps > 0 then
            local values = {}
            for i, key in ipairs(c.keys) do
                if values[key] == nil then values[key] = caps[i] end
            end
            return values
        end
    end
    return nil
end

local DAY = { "den", "dny", "dní" }
local UNITS = {
    sec = "s", secs = "s", second = "s", seconds = "s",
    min = "min", mins = "min", minute = "min", minutes = "min",
    hr = "h", hrs = "h", hour = "h", hours = "h",
    day = DAY, days = DAY,
}

local function LastNumber(text)
    local last
    for num in text:gsub("(%d),(%d)", "%1%2"):gmatch("%d[%d%.]*") do last = num end
    return last and tonumber((last:gsub("%.+$", "")))
end

-- Tvar podle čísla: dva tvary (1 / ostatní) nebo tři (1 / 2-4 a desetinná čísla / 5 a více).
local function PluralForm(forms, n)
    if not n then return forms[#forms] end
    if n == 1 then return forms[1] end
    if #forms < 3 then return forms[2] or forms[1] end
    if n ~= math.floor(n) or (n >= 2 and n <= 4) then return forms[2] end
    return forms[3]
end

-- Hodnota z anglického tooltipu v české podobě: "14 to 22" -> "14 až 22", "4 sec" -> "4 s".
local function CzValue(key, value)
    value = value:gsub(" to ", " až ")
    if key:match("^%$%d*[dD]%d*$") then
        value = value:gsub("([%d%.]+) (%a+)", function(num, unit)
            local cz = UNITS[unit:lower()]
            if type(cz) == "table" then cz = PluralForm(cz, tonumber(num)) end
            if cz then return num .. " " .. cz end
        end)
    end
    return value
end

local tokenized = {}  -- česká šablona -> části

-- Dosadí hodnoty do české šablony; nil, když šablona chce proměnnou, která v tooltipu nebyla.
-- Rod, kterým texty oslovují hráče (volba „Oslovovat mě“ ve Voice.lua); bez ní podle pohlaví postavy.
local function PlayerFemale()
    local V = WowfCZVoice
    if V and V.PlayerFemale then return V.PlayerFemale() end
    return UnitSex ~= nil and UnitSex("player") == 3
end

local TranslateWith

-- Text převzatý z jiného kouzla ($@spelldesc123, $@spellaura123, $@spellname123) přeložíme podle
-- jeho záznamu. Když to nejde, zůstane anglicky - zbytek řádku je pořád česky.
local function Reference(key, value, female, depth)
    local kind, id = key:match("^%$@spell(%l+)(%d+)$")
    local data = id and WowfCZ_SpellData[tonumber(id)]
    if not data or value == "" then return nil end
    if kind == "name" then
        return data.e == value and data.n or nil
    end
    if depth >= MAX_DEPTH then return nil end
    if kind == "desc" and data.en and data.d then
        return TranslateWith(data.en, data.d, value, female, depth + 1)
    elseif kind == "aura" and data.ea and data.a then
        return TranslateWith(data.ea, data.a, value, female, depth + 1)
    end
end

local function Render(cz, values, female, depth)
    local parts = tokenized[cz]
    if not parts then
        parts = Tokenize(cz)
        tokenized[cz] = parts
    end
    local out, lastNum = {}, nil
    for _, part in ipairs(parts) do
        if part.text then
            out[#out + 1] = part.text
        elseif part.key then
            local value = values[part.key]
            if not value then return nil end
            if part.key:find("^%$@spell") then
                value = Reference(part.key, value, female, depth or 0) or value
            else
                value = CzValue(part.key, value)
            end
            lastNum = LastNumber(value) or lastNum
            out[#out + 1] = value
        elseif part.plural then
            out[#out + 1] = PluralForm(part.forms, lastNum) or ""
        else
            out[#out + 1] = (female and part.forms[2]) or part.forms[1] or ""
        end
    end
    return table.concat(out)
end

-- Český text řádku tooltipu podle záznamu kouzla (popis nebo popis efektu), jinak nil.
-- Druhá hodnota je délka anglické šablony, která na řádek sedla (víc pevného textu = přesnější shoda).
local function Match(en, cz, text, female, depth)
    for _, pair in ipairs(Pairs(en, cz)) do
        local values = Extract(pair[1], text)
        local out = values and Render(pair[2], values, female, depth)
        if out then return Trim(out), #pair[1] end
    end
    return nil
end

TranslateWith = function(en, cz, text, female, depth)
    return (Match(en, cz, text, female, depth))
end

local function MatchLine(data, text, female)
    if data.en and data.d then
        local cz, size = Match(data.en, data.d, text, female, 0)
        if cz then return cz, size end
    end
    if data.ea and data.a then
        local cz, size = Match(data.ea, data.a, text, female, 0)
        if cz then return cz, size end
    end
    return nil
end

local function TranslateLine(data, text, female)
    return (MatchLine(data, text, female))
end

-- Řádek tooltipu podle záznamů se stejným názvem (ranky kouzla). Krátká šablona nižšího ranku
-- („Increases armor by $s1.“) by do proměnné spolkla i zbytek delšího popisu („88 and all attributes
-- by 3“), proto vyhraje záznam, jehož šablona má nejvíc pevného textu.
local function TranslateBest(cands, text, female)
    local best, bestData, bestSize = nil, nil, -1
    for _, data in ipairs(cands) do
        local cz, size = MatchLine(data, text, female)
        if cz and size > bestSize then
            best, bestData, bestSize = cz, data, size
        end
    end
    return best, bestData
end

Spells.Tokenize, Spells.Compile, Spells.Extract, Spells.Render = Tokenize, Compile, Extract, Render
Spells.TranslateLine, Spells.PluralForm = TranslateLine, PluralForm
Spells.TranslateBest = function(...) return (TranslateBest(...)) end

----------------------------------------------------------------------
-- Tooltip
----------------------------------------------------------------------

local byName  -- anglický název -> { záznamy všech ranků }

local function Index()
    if not byName then
        byName = {}
        for _, data in pairs(WowfCZ_SpellData) do
            if data.e then
                local list = byName[data.e]
                if not list then
                    list = {}
                    byName[data.e] = list
                end
                list[#list + 1] = data
            end
        end
    end
    return byName
end

local function Count()
    local n = 0
    for _ in pairs(WowfCZ_SpellData) do n = n + 1 end
    return n
end

local function TooltipSpellID(tip)
    if tip.GetSpell then
        local ok, _, id = pcall(tip.GetSpell, tip)
        if ok and type(id) == "number" then return id end
    end
end

-- Tooltip předmětu nebo jednotky se stejným jménem jako kouzlo necháme být.
local function IsItemOrUnit(tip)
    for _, method in ipairs({ "GetItem", "GetUnit" }) do
        if tip[method] then
            local ok, name = pcall(tip[method], tip)
            if ok and name then return true end
        end
    end
    return false
end

-- Popisy, které se nepodařilo přeložit, i když pro kouzlo český text je (šablona nesedí) - pro ladění.
local function RecordMiss(name, text)
    if not Opt("spellDebug") then return end
    WowfCZ_DB.spellMisses = WowfCZ_DB.spellMisses or {}
    local list = WowfCZ_DB.spellMisses
    for _, miss in ipairs(list) do
        if miss.text == text then return end
    end
    table.insert(list, 1, { spell = name, text = text })
    while #list > MAX_MISSES do table.remove(list) end
end

local RANK_CZ = "Stupeň"

local busy = false

local function Restore(tip, text)
    local state = tip.__wowfSpell
    local changed = false
    for fs, saved in pairs(state and state.lines or {}) do
        if text and fs:GetText() == saved.cz then fs:SetText(saved.en); changed = true end
        -- Font jen vrátit, pokud je na řádku pořád náš český. Uložený snímek z dřívějšího tooltipu
        -- by jinak přepsal font, který mezitím nastavila hra nebo skin (EllesmereUI…).
        ns.RestoreFont(fs)
    end
    return changed
end

local function Resize(tip, changed)
    if changed then busy = true; tip:Show(); busy = false end
end

local function Translate(tip)
    if busy then return end
    local tipName = tip:GetName()
    local first = tipName and _G[tipName .. "TextLeft1"]
    local shown = first and first:GetText()
    if IsSecret(shown) or not shown or shown == "" then return end

    -- Tooltip se skládá postupně (název, pak popis) a háčků je víc: co už jsme poznali, si pamatujeme.
    local state = tip.__wowfSpell
    local id = TooltipSpellID(tip)
    local same = state and state.id == id and (state.title == shown or state.name == shown)
    if not id and IsItemOrUnit(tip) then same = false end
    local changed = Restore(tip, same)
    if not same then tip.__wowfSpell = nil; state = nil end
    local names, descs = Opt("spellNames"), Opt("spellDesc")
    if OptDefaultOn("spellAltOriginal") and IsAltKeyDown and IsAltKeyDown() then
        names, descs = not names, not descs
    end
    if not ns.IsEnabled() or (not names and not descs) then
        Resize(tip, changed)
        return
    end
    if not state then
        state = nil
        if not id and IsItemOrUnit(tip) then return end
        local exact, cands = id and WowfCZ_SpellData[id], Index()[shown]
        if not exact and not cands then return end
        state = { name = shown, id = id, exact = exact, cands = cands or {}, tracked = {} }
    end
    state.title, state.lines = nil, {}
    tip.__wowfSpell = state

    local female = PlayerFemale()
    local matched = nil
    local function Paint(fs, cz)
        state.lines[fs] = { en = fs:GetText(), cz = cz }
        fs:SetText(cz)
        ns.UseCzechFont(fs, "ui")
        if not state.tracked[fs] then ns.TrackTooltipFont(fs); state.tracked[fs] = true end
        changed = true
    end

    if descs then
        for i = 2, tip:NumLines() do
            local line = _G[tipName .. "TextLeft" .. i]
            local text = line and line:GetText()
            if text and not IsSecret(text) and #text >= 12 then
                local cz = state.exact and TranslateLine(state.exact, text, female)
                if cz then
                    matched = matched or state.exact
                else
                    local data
                    cz, data = TranslateBest(state.cands, text, female)
                    if cz then matched = matched or data end
                end
                if cz then
                    Paint(line, cz)
                elseif #text >= 40 and not text:find("|c", 1, true) then
                    RecordMiss(state.name, text)
                end
            end
        end
    end

    if names and not state.title then
        local data = (state.exact and state.exact.n and state.exact) or (matched and matched.n and matched)
        if not data then
            for _, cand in ipairs(state.cands) do
                if cand.n then
                    data = cand
                    break
                end
            end
        end
        if data and data.n ~= state.name then
            local title = data.n
            if OptDefaultOn("spellOriginalName") then
                title = title .. " |cff9d9d9d(" .. state.name .. ")|r"
            end
            Paint(first, title)
            state.title = title
            tip.__wowfSpell = state
        end
        local right = _G[tipName .. "TextRight1"]
        local function Rank(fs)
            local text = fs and fs:GetText()
            if text and not IsSecret(text) and text:match("^Rank %d") then
                Paint(fs, text:gsub("^Rank ", RANK_CZ .. " "))
            end
        end
        Rank(right)
        local second = _G[tipName .. "TextLeft2"]
        Rank(second)
    end

    Resize(tip, changed)
end

-- Kterými cestami hra tooltip kouzla plní, se mezi verzemi klienta liší - zavěsíme se na všechny,
-- co existují. Překlad je idempotentní, víc volání nevadí.
local SETTERS = {
    "SetSpellByID", "SetSpell", "SetSpellBookItem", "SetAction", "SetPetAction", "SetShapeshift", "SetTalent",
    "SetTrainerService", "SetUnitAura", "SetUnitBuff", "SetUnitDebuff", "SetHyperlink",
}

local function Hook()
    local run = ns.Safe("tooltip kouzla", Translate)
    local function onTooltip(tip)
        if tip == GameTooltip then run(tip) end
    end
    local processor = TooltipDataProcessor
    if processor and processor.AddTooltipPostCall then
        pcall(processor.AddTooltipPostCall, processor.AllTypes or "ALL", onTooltip)
    end
    if GameTooltip:HasScript("OnTooltipSetSpell") then
        GameTooltip:HookScript("OnTooltipSetSpell", onTooltip)
    end
    GameTooltip:HookScript("OnShow", onTooltip)
    if GameTooltip:HasScript("OnTooltipCleared") then
        GameTooltip:HookScript("OnTooltipCleared", function(tip)
            Restore(tip, false)
            tip.__wowfSpell = nil
        end)
    end
    local modifiers = CreateFrame("Frame")
    modifiers:RegisterEvent("MODIFIER_STATE_CHANGED")
    modifiers:SetScript("OnEvent", function()
        if GameTooltip:IsShown() then onTooltip(GameTooltip) end
    end)
    for _, method in ipairs(SETTERS) do
        if type(GameTooltip[method]) == "function" then
            pcall(hooksecurefunc, GameTooltip, method, onTooltip)
        end
    end
end

----------------------------------------------------------------------
-- Příkaz /wowf spell (totéž je v nastavení na stránce Rozhraní a kouzla)
----------------------------------------------------------------------

ns.slash.spell = function(arg)
    if arg == "on" or arg == "off" then
        WowfCZ_DB.spellNames, WowfCZ_DB.spellDesc = arg == "on", arg == "on"
    elseif arg == "names" then
        WowfCZ_DB.spellNames = not Opt("spellNames")
    elseif arg == "desc" then
        WowfCZ_DB.spellDesc = not Opt("spellDesc")
    elseif arg == "debug" then
        WowfCZ_DB.spellDebug = not Opt("spellDebug")
    elseif arg == "misses" or arg == "misses clear" then
        local list = WowfCZ_DB.spellMisses or {}
        if arg == "misses clear" then
            WowfCZ_DB.spellMisses = nil
            ns.Print("Seznam nepřeložených popisů smazán.")
            return
        end
        ns.Print("Nepřeložené popisy (" .. #list .. "), zapisování: " .. (Opt("spellDebug") and "zapnuto" or "vypnuto"))
        for i = 1, math.min(#list, 10) do
            print("  " .. list[i].spell .. ": " .. list[i].text:sub(1, 120))
        end
        return
    elseif arg ~= "" then
        print("  /wowf spell on|off - názvy i popisy spellů a talentů česky")
        print("  /wowf spell names|desc - přepnout jen názvy / jen popisy")
        print("  /wowf spell debug - zapisovat popisy, které se nepodařilo přeložit")
        print("  /wowf spell misses [clear] - vypsat / smazat nepřeložené popisy")
        return
    end
    ns.Print("Spelly a talenty (" .. Count() .. " překladů): názvy " .. (Opt("spellNames") and "česky" or "anglicky")
        .. ", popisy " .. (Opt("spellDesc") and "česky" or "anglicky") .. ".")
end

ns.loginHooks[#ns.loginHooks + 1] = { "háčky tooltipu kouzel", Hook }
