----------------------------------------------------------------------
-- WoWF.cz – Bestiář: uložené volby (WowfCZ_BestiarDB.settings) a zvuk ulovení.
-- Panel s volbami je v Options.lua, tlačítko u minimapy / na obrazovce v Launcher.lua.
-- S Kronikou je tlačítko bez výslovné volby skryté - bestiář je záložka v její knize (Standalone.lua).
-- Hlasitost mění jen tento addon (předehrané úrovně v Sounds/), nikoli CVary hry.
----------------------------------------------------------------------
local _, ns = ...
local S = {}
ns.Settings = S

local defaults = {
    toast = true, plates = true, tooltip = true,
    killSound = true, soundMode = "first", soundType = "ping", soundVolume = 60,
    launcherMode = "minimap", launcherSize = 42, launcherLocked = false,
    factionGlow = false, glowStrength = 60,
    selectionGlow = true, selectionColor = "gold", selectionStrength = 100,
}
S.defaults = defaults

-- { klíč, popisek }: soubory Sounds/<klíč>_<10..100>.ogg
S.sounds = {
    { "ping", "Mapový ping" },
    { "update", "Postup úkolu" },
    { "complete", "Splnění úkolu" },
    { "chime", "Zvonkohra" },
    { "drums", "Válečné bubny" },
}
S.selectionColors = {
    { "gold", "Zlatá", 1, .72, .12 },
    { "faction", "Podle frakce" },
    { "blue", "Modrá", .18, .60, 1 },
    { "red", "Červená", 1, .16, .10 },
    { "purple", "Fialová", .78, .32, 1 },
    { "green", "Zelená", .22, 1, .40 },
    { "white", "Bílá", 1, 1, 1 },
}
S.launcherModes = { minimap = true, free = true, hidden = true }

local colorsByKey, allowedSounds = {}, {}
for _, color in ipairs(S.selectionColors) do colorsByKey[color[1]] = color end
for _, entry in ipairs(S.sounds) do allowedSounds[entry[1]] = true end
local ranges = { soundVolume = { 0, 100 }, launcherSize = { 28, 80 }, glowStrength = { 0, 100 },
    selectionStrength = { 0, 100 } }

local function Saved()
    local db = WowfCZ_BestiarDB
    return db and db.settings
end

function S.Get(key)
    local saved = Saved()
    -- starý přepínač "/bestiar minimapa" = ikona viditelná / skrytá
    if key == "minimap" then return S.Get("launcherMode") ~= "hidden" end
    local value = saved and saved[key]
    if key == "launcherMode" then
        if value == nil and saved and saved.minimap == false then return "hidden" end
        -- s Kronikou je bestiář záložkou v její knize: vlastní tlačítko jen na výslovné přání
        if value == nil and ns.InKronika then return "hidden" end
        return S.launcherModes[value] and value or defaults.launcherMode
    end
    if value == nil then return defaults[key] end
    if key == "soundType" then return allowedSounds[value] and value or defaults.soundType end
    if key == "soundMode" then return (value == "first" or value == "all") and value or defaults.soundMode end
    if key == "selectionColor" then return colorsByKey[value] and value or defaults.selectionColor end
    local range = ranges[key]
    if range then
        value = tonumber(value)
        if not value or value ~= value then return defaults[key] end
        return math.max(range[1], math.min(range[2], value))
    end
    if type(defaults[key]) == "boolean" then return value ~= false end
    return value
end

local function Store(key, value)
    WowfCZ_BestiarDB.settings = WowfCZ_BestiarDB.settings or {}
    WowfCZ_BestiarDB.settings[key] = value
end

function S.Set(key, value)
    if not WowfCZ_BestiarDB then return end
    if key == "minimap" then
        -- zapnutí vrátí poslední viditelný režim (u minimapy nebo volně)
        local saved = Saved() or {}
        key, value = "launcherMode", value and (saved.launcherShown or "minimap") or "hidden"
    end
    if S.Get(key) == value then return end
    if key == "launcherMode" then
        if value ~= "hidden" then Store("launcherShown", value) end
        Store("minimap", nil)  -- nahrazeno launcherMode
    end
    Store(key, value)
    if key:find("^launcher") then
        if ns.UpdateMinimap then ns.UpdateMinimap(true) end
    elseif key == "toast" then
        if not value and ns.HideDiscoveryToast then ns.HideDiscoveryToast() end
    elseif key == "plates" or key == "tooltip" then
        if ns.World then ns.World.Refresh() end
    elseif key == "factionGlow" or key == "glowStrength" or key:find("^selection") then
        local window = ns.Window
        if window and window.frame:IsShown() then window.view:Render() end
    end
    if ns.RefreshSettings then ns.RefreshSettings() end
end

function S.FactionColor()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if faction == "Horde" then return 1, .16, .10 end
    if faction == "Alliance" then return .18, .55, 1 end
    return 1, .76, .30
end

function S.SelectionColor(key)
    local color = colorsByKey[key or S.Get("selectionColor")] or colorsByKey.gold
    if color[1] == "faction" then return S.FactionColor() end
    return color[3], color[4], color[5]
end

-- Zvuk ulovení. Úrovně 10–100 % jsou předehrané, protože hra hlasitost jednoho zvuku nastavit neumí;
-- výstup dál respektuje hlavní hlasitost a vypnutí zvuku ve hře.
-- firstKill: první ulovení druhu (karty) na účtu - v režimu "first" hraje jen tehdy.
local previewHandle, lastPlayed
function S.PlayKillSound(preview, firstKill)
    if not preview and not S.Get("killSound") then return false end
    if not preview and S.Get("soundMode") == "first" and not firstKill then return false end
    local volume = S.Get("soundVolume")
    if volume <= 0 or not PlaySoundFile then return false end
    volume = math.max(10, math.min(100, math.floor(volume / 10 + .5) * 10))
    if preview and previewHandle and StopSound then pcall(StopSound, previewHandle) end
    local path = "Interface\\AddOns\\WowfCZ_Bestiar\\Sounds\\" .. S.Get("soundType") .. "_" .. volume .. ".ogg"
    local ok, played, handle = pcall(PlaySoundFile, path, "Master")
    played = ok and played ~= false
    if preview then previewHandle = ok and handle or nil end
    if played and not preview then lastPlayed = GetTime and GetTime() end
    return played
end

-- Oznámení o objevu svůj zvuk vynechá, když právě zazněl zvuk ulovení (nezdvojuje se).
function S.KillSoundJustPlayed()
    return lastPlayed ~= nil and GetTime and GetTime() - lastPlayed < 1
end
