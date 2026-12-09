-- Zablokované akce: hra zastavila chráněnou funkci a připsala ji WoWF.cz (taint, "zašpinění" kódu hry).
-- Hráč to pozná jen tak, že se přehled úkolů přestane aktualizovat nebo nejde otevřít deník; addon proto
-- událost sám tiše uloží pro /wowf errors i se stavem, ve kterém se stala. Přesné místo ukáže až taint log hry
-- (/wowf taint on), ten se ale zapíná jen na požádání: zpomaluje hru a zapisuje velký soubor.
local ADDON, ns = ...
local seen = {}

local function Loaded(name)
    local ok = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name)
    if ok == nil and IsAddOnLoaded then ok = IsAddOnLoaded(name) end
    return ok and true or false
end

local function Context()
    local version, build, _, interface
    if GetBuildInfo then version, build, _, interface = GetBuildInfo() end
    local metadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local addonVersion = metadata and metadata(ADDON, "Version")
    local parts = {
        "WoW: " .. tostring(version or "?") .. " / " .. tostring(build or "?") .. " / " .. tostring(interface or "?"),
        "addon: " .. tostring(addonVersion or "?"),
        "gamepad: " .. ((ns.Gamepad and ns.Gamepad.IsActive()) and "aktivní" or "neaktivní"),
        "v boji: " .. ((InCombatLockdown and InCombatLockdown()) and "ano" or "ne"),
        "překlad přehledu úkolů: " .. ((ns.IsEnabled() and WowfCZ_DB.trackerTranslate ~= false) and "zapnutý" or "vypnutý"),
        "tlačítka dabingu: " .. (WowfCZ_DB.voiceQuestButtons ~= false and "zapnutá" or "vypnutá"),
    }
    if Loaded("Questie") then parts[#parts + 1] = "Questie" end
    if Loaded("PrehrajQuest") then parts[#parts + 1] = "PrehrajQuest" end
    return table.concat(parts, ", ")
end

local function OnBlocked(event, addon, fn)
    if addon ~= ADDON then return end
    local key = event .. ":" .. tostring(fn)
    if seen[key] then return end -- každou funkci jen jednou za relaci, v boji to umí chodit stále dokola
    seen[key] = true
    local what = event == "ADDON_ACTION_FORBIDDEN" and "zakázala" or "zablokovala"
    -- Save only: synchronous print here taints the native chat buffer while
    -- Blizzard is still handling the original protected call (taint.log).
    ns.RecordError("zablokovaná akce", ("hra %s %s (%s). Přesné místo: /wowf taint on")
        :format(what, tostring(fn or "?"), Context()), true)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, ...) pcall(OnBlocked, ...) end)

local function SetTaintLog(value)
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    return set and pcall(set, "taintLog", value)
end

local function TaintLogLevel()
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    local ok, value = false, nil
    if get then ok, value = pcall(get, "taintLog") end
    return ok and tonumber(value) or 0
end

ns.slash.taint = function(arg)
    arg = (arg or ""):lower()
    if arg == "on" or arg == "zapnout" then
        if not SetTaintLog("1") then
            ns.Print("Taint log se nepodařilo zapnout. Zkus příkaz /console taintLog 1.")
            return
        end
        ns.Print("Taint log zapnutý. Zopakuj chybu (např. boj s otevřeným přehledem úkolů), pak se odhlas nebo "
            .. "dej /reload. Soubor je ve složce hry v Logs\\taint.log (hledej řádky s WowfCZ) a pošli nám ho. "
            .. "Pak ho vypni: /wowf taint off")
    elseif arg == "off" or arg == "vypnout" then
        SetTaintLog("0")
        ns.Print("Taint log vypnutý.")
    else
        ns.Print("Taint log: " .. (TaintLogLevel() > 0 and "zapnutý" or "vypnutý")
            .. ". Použití: /wowf taint on|off (zapíše, který addon zablokoval akci hry).")
    end
end
