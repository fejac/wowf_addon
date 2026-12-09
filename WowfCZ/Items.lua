----------------------------------------------------------------------
-- Předměty: tooltipy, porovnání výbavy, odkazy a názvy v oknech hry.
-- Čteme ID z odkazu, nikdy neměníme GetItemInfo, odkazy samotné ani herní data.
-- Neznámý text nebo efekt s odlišnou šablonou ponecháme v originále.
----------------------------------------------------------------------
local _, ns = ...
local Items = {}
ns.Items = Items
WowfCZ_ItemData = WowfCZ_ItemData or {}

local function Secret(v) return issecretvalue and issecretvalue(v) end
local function Opt(key)
    local db = WowfCZ_DB
    if not db then return false end
    if key == "itemStats" and db.itemStats == nil then return db.itemDesc == true end
    return db[key] == true
end
Items.GetOption = Opt

function Items.SetOption(key, value)
    local db = WowfCZ_DB
    -- Starší nastavení mělo popisy i statistiky v jedné volbě.
    if key == "itemDesc" and db.itemStats == nil then db.itemStats = Opt("itemStats") end
    db[key] = value
    Items.Schedule()
end
local function DefaultOn(key) return not WowfCZ_DB or WowfCZ_DB[key] ~= false end
local function Enabled() return ns.IsEnabled() end
local function TooltipOpt(key)
    local value=Opt(key)
    if DefaultOn("itemAltOriginal") and IsAltKeyDown and IsAltKeyDown() then return not value end
    return value
end
local function ItemID(link)
    if type(link) ~= "string" or Secret(link) then return nil end
    return tonumber(link:match("item:(%d+)"))
end
Items.ItemID = ItemID

-- Název v odkazu lze měnit bez zásahu do itemString (enchant, gem, random suffix…).
function Items.Links(text)
    if type(text) ~= "string" or Secret(text) or not Enabled() or not Opt("itemNames") then return text end
    return (text:gsub("(|Hitem:[^|]+|h)%[([^%]]*)%](|h)", function(open, title, close)
        local data = WowfCZ_ItemData[ItemID(open)]
        if data and data.n and title == data.e then return open .. "[" .. data.n .. "]" .. close end
        return open .. "[" .. title .. "]" .. close
    end))
end

local formats, exact
-- Řádky klienta jsou v GlobalStrings, české šablony z UIData je mohou rozšířit.
-- Počty, hodnoty, požadované úrovně a rychlost zůstávají přesně podle tooltipu.
local LABELS = {
    ITEM_SOULBOUND="Vázáno na duši", ITEM_BIND_ON_EQUIP="Při nasazení se sváže",
    ITEM_BIND_ON_PICKUP="Při sebrání se sváže", ITEM_BIND_ON_USE="Při použití se sváže",
    ITEM_BIND_QUEST="Předmět úkolu", ITEM_UNIQUE="Unikátní", ITEM_UNIQUE_EQUIPPABLE="Unikátní při nasazení",
    ITEM_STARTS_QUEST="Tento předmět začíná úkol", ITEM_CONJURED="Vyčarovaný předmět",
    ITEM_UNSELLABLE="Nelze prodat", ITEM_DISENCHANT_NOT_DISENCHANTABLE="Nelze rozčarovat",
    ITEM_MOD_STRENGTH_SHORT="Síla", ITEM_MOD_AGILITY_SHORT="Obratnost", ITEM_MOD_STAMINA_SHORT="Výdrž",
    ITEM_MOD_INTELLECT_SHORT="Intelekt", ITEM_MOD_SPIRIT_SHORT="Duch",
    ITEM_MOD_HEALTH_SHORT="Zdraví", ITEM_MOD_MANA_SHORT="Mana",
    ARMOR_TEMPLATE="Zbroj: %s", DURABILITY_TEMPLATE="Odolnost: %d / %d",
    ITEM_MIN_LEVEL="Vyžaduje úroveň %d", ITEM_LEVEL="Úroveň předmětu %d",
    ITEM_REQ_SKILL="Vyžaduje %s (%d)", ITEM_REQ_REPUTATION="Vyžaduje %s – %s",
    ITEM_CLASSES_ALLOWED="Třídy: %s", ITEM_RACES_ALLOWED="Rasy: %s",
    DAMAGE_TEMPLATE="Poškození: %s–%s", DPS_TEMPLATE="(%s poškození za sekundu)",
    WEAPON_SPEED="Rychlost %s", ITEM_SPELL_CHARGES="%d nabití",
    ITEM_RANDOM_ENCHANT="<Náhodné očarování>", ITEM_SOCKETABLE="Lze osadit drahokamy",
    EMPTY_SOCKET_RED="Červená zásuvka", EMPTY_SOCKET_YELLOW="Žlutá zásuvka", EMPTY_SOCKET_BLUE="Modrá zásuvka",
    EMPTY_SOCKET_META="Meta zásuvka", SOCKET_BONUS="Bonus zásuvek: %s",
    INVTYPE_HEAD="Hlava", INVTYPE_NECK="Krk", INVTYPE_SHOULDER="Ramena", INVTYPE_BODY="Košile",
    INVTYPE_CHEST="Hruď", INVTYPE_WAIST="Pas", INVTYPE_LEGS="Nohy", INVTYPE_FEET="Chodidla",
    INVTYPE_WRIST="Zápěstí", INVTYPE_HAND="Ruce", INVTYPE_FINGER="Prst", INVTYPE_TRINKET="Doplněk",
    INVTYPE_CLOAK="Záda", INVTYPE_WEAPON="Jednoruční", INVTYPE_2HWEAPON="Obouruční",
    INVTYPE_WEAPONMAINHAND="Hlavní ruka", INVTYPE_WEAPONOFFHAND="Vedlejší ruka", INVTYPE_SHIELD="Štít",
    INVTYPE_HOLDABLE="Drženo ve vedlejší ruce", INVTYPE_RANGED="Na dálku", INVTYPE_TABARD="Tabard",
    ITEM_QUALITY0_DESC="Nekvalitní", ITEM_QUALITY1_DESC="Běžný", ITEM_QUALITY2_DESC="Neobvyklý",
    ITEM_QUALITY3_DESC="Vzácný", ITEM_QUALITY4_DESC="Epický", ITEM_QUALITY5_DESC="Legendární",
}
local TERMS = {
    ["Cloth"]="Látka", ["Leather"]="Kůže", ["Mail"]="Kroužková zbroj", ["Plate"]="Plátová zbroj",
    ["Miscellaneous"]="Různé", ["Dagger"]="Dýka", ["Daggers"]="Dýky", ["Sword"]="Meč", ["Swords"]="Meče",
    ["Axe"]="Sekera", ["Axes"]="Sekery", ["Mace"]="Palcát", ["Maces"]="Palcáty", ["Staff"]="Hůl",
    ["Staves"]="Hole", ["Polearm"]="Tyčová zbraň", ["Polearms"]="Tyčové zbraně", ["Bow"]="Luk",
    ["Crossbow"]="Kuše", ["Gun"]="Puška", ["Wand"]="Hůlka", ["Thrown"]="Vrhací zbraň",
    ["Fist Weapon"]="Pěstní zbraň", ["Shield"]="Štít", ["Held In Off-hand"]="Drženo ve vedlejší ruce",
    ["Warrior"]="Válečník", ["Paladin"]="Paladin", ["Hunter"]="Lovec", ["Rogue"]="Tulák",
    ["Priest"]="Kněz", ["Shaman"]="Šaman", ["Mage"]="Mág", ["Warlock"]="Černokněžník", ["Druid"]="Druid",
    ["Fishing"]="Rybaření", ["Cooking"]="Vaření", ["First Aid"]="První pomoc", ["Alchemy"]="Alchymie",
    ["Blacksmithing"]="Kovářství", ["Enchanting"]="Očarovávání", ["Engineering"]="Inženýrství",
    ["Herbalism"]="Bylinkářství", ["Leatherworking"]="Kožedělnictví", ["Mining"]="Těžba",
    ["Skinning"]="Stahování kůží", ["Tailoring"]="Krejčovství", ["Jewelcrafting"]="Klenotnictví",
}
local function BuildFormats()
    formats, exact = {}, {}
    for en, cz in pairs(TERMS) do exact[en]=cz end
    local dict = {}
    for key, cz in pairs(LABELS) do dict[key] = cz end
    for key, cz in pairs(WowfCZ_UIData or {}) do dict[key] = cz end
    for key, cz in pairs(dict) do
        local en = _G[key]
        if type(en) == "string" and not Secret(en) and type(cz) == "string" then
            exact[en] = cz
            local compiled = ns.UI and ns.UI.Compile(en)
            if compiled then compiled.cz = cz; formats[#formats+1] = compiled end
        end
    end
    -- Stabilní pořadí: konkrétnější předloha má přednost před obecnou.
    table.sort(formats, function(a,b) return a.literal > b.literal end)
end
local function Standard(text)
    if not exact then BuildFormats() end
    if exact[text] then return exact[text] end
    -- Často klient skládá "+5 Strength" z názvu atributu, ne z jedné GlobalString.
    local value, stat = text:match("^([%+%-]%d+) (.+)$")
    if value and exact[stat] then return value .. " " .. exact[stat] end
    for _, fmt in ipairs(formats) do
        for _, pattern in ipairs(fmt.patterns) do
            local caps = {text:match(pattern)}
            if #caps > 0 then
                local args = {}
                for i, arg in ipairs(fmt.args) do
                    args[arg] = (caps[i]:gsub("[^,]+",function(term)
                        local lead, body, tail=term:match("^(%s*)(.-)(%s*)$")
                        return lead .. (exact[body] or body) .. tail
                    end))
                end
                local cz = ns.UI.Fill(fmt.cz, args)
                if cz then return cz end
            end
        end
    end
end

local TRIGGERS = {
    [0] = {"ITEM_SPELL_TRIGGER_ONUSE", "Use:", "Použití:"},
    [1] = {"ITEM_SPELL_TRIGGER_ONEQUIP", "Equip:", "Při nasazení:"},
    [2] = {"ITEM_SPELL_TRIGGER_ONPROC", "Chance on hit:", "Šance při zásahu:"},
}
-- Rod, kterým texty oslovují hráče (volba „Oslovovat mě“ ve Voice.lua); bez ní podle pohlaví postavy.
local function PlayerFemale()
    local V = WowfCZVoice
    if V and V.PlayerFemale then return V.PlayerFemale() end
    return UnitSex ~= nil and UnitSex("player") == 3
end

local function Effect(data, text, itemLink)
    if not (ns.Spells and ns.Spells.TranslateLine) then return end
    local effects=data.fx or {}
    -- Starší importy nemají ItemEffect vazby. Použitelný efekt umí klient
    -- určit z celého odkazu sám; netipujeme podle názvu ani podle textu.
    local usePrefix=_G[TRIGGERS[0][1]] or TRIGGERS[0][2]
    if itemLink and text:sub(1,#usePrefix)==usePrefix then
        local hasUse=false
        for _, fx in ipairs(effects) do if fx[1]==0 then hasUse=true; break end end
        local getter=(C_Item and C_Item.GetItemSpell) or GetItemSpell
        if not hasUse and type(getter)=="function" then
            local ok, _, spellID=pcall(getter,itemLink)
            if ok and not Secret(spellID) and type(spellID)=="number" and spellID>0 then
                effects={unpack(effects)}
                effects[#effects+1]={0,spellID}
            end
        end
    end
    for _, fx in ipairs(effects) do
        local trigger, spell = TRIGGERS[fx[1]], WowfCZ_SpellData and WowfCZ_SpellData[fx[2]]
        if trigger and spell then
            local prefix = _G[trigger[1]] or trigger[2]
            if text:sub(1,#prefix) == prefix then
                local body = text:sub(#prefix+1):gsub("^%s+", "")
                local cz
                -- Klient může za popis kouzla připojit dobu obnovení. Oddělit ji musíme předem:
                -- koncová proměnná šablony (třeba $@spelldesc) by ji jinak spolkla a nechala anglicky.
                -- Oddělit lze jen tento rozpoznaný dovětek, ne libovolnou závorku.
                local description, cooldown=body:match("^(.-)%s+(%([^()]*[Cc]ooldown%))$")
                if description then
                    cz=ns.Spells.TranslateLine(spell,description,PlayerFemale())
                    if cz then
                        cooldown=cooldown:gsub("[Cc]ooldown","obnovení")
                            :gsub("Min", "min"):gsub("Sec", "s"):gsub("Hour", "h"):gsub("Hr", "h")
                        cz=cz .. " " .. cooldown
                    end
                end
                cz = cz or ns.Spells.TranslateLine(spell, body, PlayerFemale())
                if cz then return trigger[3] .. " " .. cz end
            end
        end
    end
end
function Items.Line(data, text, itemLink, descriptions, stats)
    if type(text) ~= "string" or Secret(text) then return end
    -- Barvu podmínky (např. červenou u nízké úrovně) zachováme.
    local color, inner = text:match("^(|c%x%x%x%x%x%x%x%x)(.-)|r$")
    if color then
        local cz = Items.Line(data, inner, itemLink, descriptions, stats)
        return cz and (color .. cz .. "|r")
    end
    if descriptions ~= false then
        if data.en and data.d then
            if text == data.en then return data.d end
            if text == '"' .. data.en .. '"' then return '"' .. data.d .. '"' end
        end
        local effect = Effect(data, text, itemLink)
        if effect then return effect end
    end
    if stats ~= false then return Standard(text) end
end

local tooltips = setmetatable({}, {__mode="k"})
local function ResetTooltip(tip)
    local state=tooltips[tip]
    if state then
        for fs, old in pairs(state.lines) do
            ns.RestoreFont(fs)
        end
    end
    tooltips[tip]=nil
end
local busy = false
local function TooltipItem(tip, tooltipData)
    local nativeLink
    if tip.GetItem then
        local ok, _, link = pcall(tip.GetItem, tip)
        if ok and ItemID(link) then
            if not tip.CompareHeader then return link end
            nativeLink = link
        end
    end
    -- Shopping tooltips are filled by ProcessInfo, which need not set GetItem().
    local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if itemType ~= nil then
        if not tooltipData and tip.GetTooltipData then
            local ok, data = pcall(tip.GetTooltipData, tip)
            if ok then tooltipData = data end
        end
        if type(tooltipData) == "table" and not Secret(tooltipData)
            and not Secret(tooltipData.type) and tooltipData.type == itemType then
            local link = tooltipData.hyperlink
            if ItemID(link) then return link end
            local id = tooltipData.id
            if type(id) == "number" and not Secret(id) and id > 0 then
                return "item:" .. id
            end
        end
    end
    return nativeLink
end

local function TranslateCompareHeader(tip, state, stats)
    local header = tip.CompareHeader
    local fs = header and header.Label
    if not fs then return end
    local current = fs:GetText()
    if type(current) ~= "string" or Secret(current) then return end
    local old = state.lines[fs]
    local original = old and old.cz == current and old.en or current
    local translated
    if stats and original == EQUIPPED then translated = "Nasazeno"
    elseif stats and original == IF_EQUIPPED_TOGETHER then translated = "Při společném nasazení" end
    local shown = translated or original
    if current ~= shown then
        fs:SetText(shown)
        if translated then ns.UseCzechFont(fs, "ui") else ns.RestoreFont(fs) end
        if header.SetWidth and fs.GetStringWidth then header:SetWidth(fs:GetStringWidth() + 30) end
    end
    state.lines[fs] = translated and {en=original, cz=translated} or nil
end

function Items.Tooltip(tip, tooltipData)
    if busy or not tip or not tip.GetName or not tip.NumLines then return end
    local link = TooltipItem(tip, tooltipData)
    local id = ItemID(link)
    local name = tip:GetName()
    if not id or not name then return end
    local data = WowfCZ_ItemData[id] or {}
    local state = tooltips[tip]
    if not state or state.link ~= link then ResetTooltip(tip); state = {link=link, lines={}}; tooltips[tip] = state end
    local enabled = Enabled()
    local names = enabled and TooltipOpt("itemNames")
    local descriptions = enabled and TooltipOpt("itemDesc")
    local stats = enabled and TooltipOpt("itemStats")
    TranslateCompareHeader(tip, state, stats)
    local changed = false
    for i=1,tip:NumLines() do
        for _, side in ipairs({"Left", "Right"}) do
            local fs = _G[name .. "Text" .. side .. i]
            local text = fs and fs:GetText()
            if type(text) == "string" and not Secret(text) then
                local old = state.lines[fs]
                if old and old.cz == text then
                    text = old.en
                    fs:SetText(text)
                    ns.RestoreFont(fs)
                    changed = true
                end
                state.lines[fs] = nil
                local cz
                if enabled then
                    if i == 1 and side == "Left" and names and data.n and text == data.e then
                        cz = data.n
                        if DefaultOn("itemOriginalName") then cz = cz .. " |cff9d9d9d(" .. data.e .. ")|r" end
                    elseif i > 1 and (descriptions or stats) then
                        cz = Items.Line(data, text, link, descriptions, stats)
                    end
                end
                if cz and cz ~= text then
                    state.lines[fs] = {en=text, cz=cz}
                    fs:SetText(cz)
                    ns.UseCzechFont(fs, "ui")
                    changed = true
                end
            end
        end
    end
    -- Native ProcessInfo shows the tooltip after its post-call.
    if changed and not tooltipData then busy=true; tip:Show(); busy=false end
end

-- Měníme jen zobrazovaný text v konkrétních oknech předmětů, žádné globální API.
-- Shodné anglické názvy s rozdílnými překlady záměrně neodhadujeme.
local byName
local function NameIndex()
    if not byName then
        byName = {}
        for _, data in pairs(WowfCZ_ItemData) do
            if data.e and data.n then
                local old = byName[data.e]
                if old == nil then byName[data.e]=data.n
                elseif old ~= data.n then byName[data.e]=false end
            end
        end
    end
    return byName
end
local labels = setmetatable({}, {__mode="k"})
local function LabelData(fs, text)
    local parent=fs.GetParent and fs:GetParent()
    for _=1,4 do
        if not parent then break end
        local id=parent.itemID
        if Secret(id) then return end
        if type(id)~="number" then id=ItemID(parent.itemLink or parent.hyperlink) end
        local data=id and WowfCZ_ItemData[id]
        if data and data.e==text then return data.n end
        parent=parent.GetParent and parent:GetParent()
    end
    return NameIndex()[text]
end
local function Label(fs)
    if not (fs.GetText and fs.SetText) then return end
    if fs.IsForbidden and fs:IsForbidden() then return end
    if fs.IsProtected and fs:IsProtected() and InCombatLockdown and InCombatLockdown() then return end
    local text = fs:GetText()
    if type(text) ~= "string" or Secret(text) then return end
    local old = labels[fs]
    if old and text == old.cz then
        text=old.en; fs:SetText(text)
        ns.RestoreFont(fs)
    end
    labels[fs]=nil
    if not Enabled() or not Opt("itemNames") or not DefaultOn("itemWindows") then return end
    local cz = Items.Links(text)
    local color, inner = text:match("^(|c%x%x%x%x%x%x%x%x)(.-)|r$")
    local translated = LabelData(fs,inner or text)
    if translated then cz = color and color .. translated .. "|r" or translated end
    if cz ~= text then
        labels[fs] = {en=text, cz=cz}
        fs:SetText(cz); ns.UseCzechFont(fs,"ui")
    end
end
local ROOTS = {"MerchantFrame", "LootFrame", "QuestFrame", "QuestLogFrame", "QuestMapFrame",
    "AuctionFrame", "AuctionHouseFrame", "MailFrame", "OpenMailFrame", "SendMailFrame",
    "TradeFrame", "TradeSkillFrame", "CraftFrame", "CharacterFrame", "BankFrame", "GuildBankFrame"}
local hooked = setmetatable({}, {__mode="k"})
-- GetChildren může vrátit i rámec s nepřístupným nativním objektem.
-- Samotná existence metody IsShown ještě neznamená, že ji lze zavolat.
local function Accessible(object)
    if not object then return false end
    if object.IsForbidden then
        local ok, forbidden=pcall(object.IsForbidden,object)
        if not ok or Secret(forbidden) or forbidden then return false end
    end
    return true
end
local function Shown(object)
    if not Accessible(object) or type(object.IsShown)~="function" then return false end
    local ok, shown=pcall(object.IsShown,object)
    return ok and not Secret(shown) and shown
end
local function Children(object, method)
    if type(object[method])~="function" then return {} end
    local ok, list=pcall(function() return {object[method](object)} end)
    return ok and list or {}
end
local function Walk(frame, depth)
    if not frame or depth > 12 or not frame.GetRegions then return end
    if not Accessible(frame) then return end
    if frame.IsProtected then
        local ok, protected=pcall(frame.IsProtected,frame)
        if not ok or Secret(protected) or (protected and InCombatLockdown and InCombatLockdown()) then return end
    end
    for _, region in ipairs(Children(frame,"GetRegions")) do
        if Accessible(region) and type(region.GetObjectType)=="function" then
            local ok, kind=pcall(region.GetObjectType,region)
            if ok and not Secret(kind) and kind=="FontString" then Label(region) end
        end
    end
    for _, child in ipairs(Children(frame,"GetChildren")) do
        if Shown(child) then Walk(child,depth+1) end
    end
end
local scheduled = false
function Items.Refresh()
    scheduled=false
    -- Při vypnutí obnovíme také texty, jejichž okno je právě skryté.
    for fs in pairs(labels) do Label(fs) end
    for tip in pairs(tooltips) do
        if Shown(tip) then Items.Tooltip(tip) end
    end
    for _, name in ipairs(ROOTS) do
        local root = _G[name]
        if Accessible(root) and root.HookScript and not hooked[root] then
            local ok=pcall(root.HookScript,root,"OnShow",Items.Schedule)
            if ok then hooked[root]=true end
        end
        if Shown(root) then Walk(root,0) end
    end
end
local RefreshSafe
function Items.Schedule()
    if scheduled then return end
    scheduled=true
    RefreshSafe = RefreshSafe or ns.Safe("předměty v oknech", Items.Refresh)
    C_Timer.After(0,RefreshSafe)
end

local function ChatFilter(_, _, message, ...)
    if DefaultOn("itemChat") then return false, Items.Links(message), ... end
    return false
end
local function Hook()
    for _, name in ipairs({"GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2",
        "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2"}) do
        local tip = _G[name]
        if tip then
            local run = ns.Safe("tooltip předmětu", Items.Tooltip)
            tip:HookScript("OnShow",run)
            if tip.HasScript and tip:HasScript("OnTooltipSetItem") then tip:HookScript("OnTooltipSetItem",run) end
            if tip.HasScript and tip:HasScript("OnTooltipCleared") then
                tip:HookScript("OnTooltipCleared",function() ResetTooltip(tip) end)
            end
            for _, setter in ipairs({"SetHyperlink", "SetBagItem", "SetInventoryItem", "SetMerchantItem",
                "SetBuybackItem", "SetLootItem", "SetLootRollItem", "SetTradePlayerItem", "SetTradeTargetItem",
                "SetQuestItem", "SetQuestLogItem", "SetInboxItem", "SetSendMailItem", "SetAuctionItem",
                "SetAuctionSellItem", "SetTradeSkillItem", "SetTradeSkillReagentItem", "SetCraftItem",
                "SetCraftSpell", "SetGuildBankItem", "SetAction"}) do
                if type(tip[setter])=="function" then pcall(hooksecurefunc,tip,setter,run) end
            end
        end
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
        and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item,ns.Safe("tooltip předmětu",Items.Tooltip))
    end
    if ChatFrame_AddMessageEventFilter then
        for _, event in ipairs({"LOOT", "SAY", "YELL", "PARTY", "PARTY_LEADER", "RAID", "RAID_LEADER",
            "RAID_WARNING", "GUILD", "OFFICER", "WHISPER", "WHISPER_INFORM", "CHANNEL", "INSTANCE_CHAT",
            "INSTANCE_CHAT_LEADER", "SYSTEM", "CURRENCY"}) do
            ChatFrame_AddMessageEventFilter("CHAT_MSG_" .. event,ChatFilter)
        end
    end
    -- Každá verze klienta má jen část metod; nepřepisujeme skripty cizích addonů.
    for _, name in ipairs({"MerchantFrame_Update", "MerchantFrame_UpdateBuybackInfo", "LootFrame_Update",
        "QuestInfo_Display", "QuestInfo_ShowRewards", "QuestLog_Update", "QuestLog_UpdateQuestDetails",
        "AuctionFrameBrowse_Update", "AuctionFrameBid_Update", "AuctionFrameAuctions_Update",
        "InboxFrame_Update", "OpenMail_Update", "SendMailFrame_Update", "TradeFrame_Update",
        "TradeSkillFrame_Update", "CraftFrame_Update", "GuildBankFrame_Update"}) do
        if type(_G[name])=="function" then hooksecurefunc(name,Items.Schedule) end
    end
    local events=CreateFrame("Frame")
    for _, event in ipairs({"ADDON_LOADED", "GET_ITEM_INFO_RECEIVED", "PLAYER_REGEN_ENABLED", "MODIFIER_STATE_CHANGED",
        "MERCHANT_UPDATE", "LOOT_OPENED", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_LOG_UPDATE",
        "TRADE_UPDATE", "MAIL_INBOX_UPDATE", "MAIL_SHOW", "TRADE_SKILL_UPDATE", "CRAFT_UPDATE",
        "AUCTION_ITEM_LIST_UPDATE", "AUCTION_OWNED_LIST_UPDATE", "AUCTION_BIDDER_LIST_UPDATE", "BAG_UPDATE_DELAYED"}) do
        pcall(events.RegisterEvent,events,event)
    end
    events:SetScript("OnEvent",Items.Schedule)
    Items.Schedule()
end
ns.loginHooks[#ns.loginHooks+1]={"předměty",Hook}

ns.optionPanels[#ns.optionPanels+1]={name="Předměty",build=function(panel)
    local label=ns.OptionLabel(panel,"Předměty, výbava a odkazy","GameFontNormalLarge")
    label:SetPoint("TOPLEFT",16,-16)
    for i, option in ipairs({
        {"itemNames","České názvy předmětů","Názvy v tooltipech, odkazech a podporovaných oknech hry."},
        {"itemDesc","České popisy předmětů","Popisné texty a efekty jako Použití nebo Při nasazení."},
        {"itemStats","České statistiky předmětů","Atributy, zbroj, poškození, požadavky a další běžné údaje v tooltipu."},
        {"itemOriginalName","V tooltipu také anglický název","Anglický název v závorce usnadní hledání a domluvu."},
        {"itemWindows","Názvy také v herních oknech","Odměny, obchodníci, kořist, pošta, aukce, obchodování a výroba. Změna vyhledávacích pravidel hry není potřeba."},
        {"itemChat","České názvy odkazů v chatu","Mění pouze zobrazení přijatých zpráv. Odkaz stále otevře stejný předmět."},
        {"itemAltOriginal","Alt dočasně přepne jazyk tooltipu (CZ / EN)","Přepne jazyk názvů, popisů a statistik podle jejich vlastního nastavení. Po puštění Alt obnoví nastavený jazyk, i v otevřeném tooltipu."},
    }) do
        local key=option[1]
        ns.OptionCheck(panel,-58-(i-1)*46,option[2],option[3],
            function() if key=="itemNames" or key=="itemDesc" or key=="itemStats" then return Opt(key) end; return DefaultOn(key) end,
            function(v) Items.SetOption(key,v) end)
    end
    local note=ns.OptionLabel(panel,"Efekty předmětů potřebují překlady příslušných kouzel v balíčku. Změny odkazů v chatu platí pro nové zprávy.","GameFontDisableSmall")
    note:SetPoint("TOPLEFT",16,-390); note:SetWidth(550); note:SetJustifyH("LEFT")
end}
ns.slash.item=function(arg)
    if arg=="on" or arg=="off" then
        local value = arg=="on"
        WowfCZ_DB.itemNames, WowfCZ_DB.itemDesc, WowfCZ_DB.itemStats = value, value, value
        Items.Schedule()
    elseif arg=="names" then Items.SetOption("itemNames", not Opt("itemNames"))
    elseif arg=="desc" then Items.SetOption("itemDesc", not Opt("itemDesc"))
    elseif arg=="stats" then Items.SetOption("itemStats", not Opt("itemStats")) end
    ns.Print("Předměty: názvy " .. (Opt("itemNames") and "česky" or "anglicky")
        .. ", popisy " .. (Opt("itemDesc") and "česky" or "anglicky")
        .. ", statistiky " .. (Opt("itemStats") and "česky" or "anglicky") .. ". /wowf item on|off|names|desc|stats")
end
