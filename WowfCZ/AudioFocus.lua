-- Plynulé zklidnění hudby, ambience a efektů při čtení. Poměry hlasů řídí dál Voice.lua.
local V = WowfCZVoice
local F = {}
V.AudioFocus = F
local CHANNELS = { "Music", "Ambience", "SFX" }
-- Efekty mají výchozí 100 %: stávajícím uživatelům se bez jejich volby nic neztiší.
local DEFAULT = { Music = 0.35, Ambience = 0.5, SFX = 1 }
local FADE, STEP, SETTLE, EPSILON = 0.8, 0.05, 1.8, 0.005
local read = GetCVar or (C_CVar and C_CVar.GetCVar)
local write = SetCVar or (C_CVar and C_CVar.SetCVar)
local original, applied, released = {}, {}, {}
local fadeTimer, settleTimer, targets
local engaged = false
local function DB() return WowfCZ_DB or {} end
local function Read(channel) return tonumber(read("Sound_" .. channel .. "Volume")) or 1 end
local function Cancel(timer) if timer then timer:Cancel() end end
function F.Enabled() return DB().voiceFocus == true end
function F.Level(channel)
    local levels = DB().voiceFocusLevels or {}
    local value = tonumber(levels[channel]) or DEFAULT[channel] or 1
    return math.max(0, math.min(1, value))
end
local function Persist()
    local saved
    for channel, value in pairs(original) do
        saved = saved or {}
        saved[channel] = { original = value, applied = applied[channel] }
    end
    DB().voiceFocusRestore = saved
end
local function ReleaseChanges()
    for channel, value in pairs(applied) do
        if math.abs(Read(channel) - value) > EPSILON then
            original[channel], applied[channel], released[channel] = nil, nil, true
        end
    end
    Persist()
end
local function Set(channel, value)
    write("Sound_" .. channel .. "Volume", ("%.4f"):format(value))
    applied[channel] = Read(channel)
end
local function Clear()
    original, applied, released, targets = {}, {}, {}, nil
    engaged = false
    Persist()
end
local function FadeTo(nextTargets, done)
    Cancel(fadeTimer); fadeTimer = nil
    ReleaseChanges()
    targets = nextTargets
    local from, started = {}, GetTime()
    for channel in pairs(original) do from[channel] = Read(channel) end
    local function Tick()
        ReleaseChanges()
        local fraction = math.min(1, (GetTime() - started) / FADE)
        for channel, value in pairs(from) do
            if original[channel] and nextTargets[channel] then
                Set(channel, value + (nextTargets[channel] - value) * fraction)
            end
        end
        Persist()
        if fraction >= 1 then
            Cancel(fadeTimer); fadeTimer = nil
            if done then done() end
        end
    end
    -- Jednorázové časovače fungují i v klientech bez NewTicker.
    local function Step()
        Tick()
        if targets == nextTargets and GetTime() - started < FADE then fadeTimer = C_Timer.NewTimer(STEP, Step) end
    end
    fadeTimer = C_Timer.NewTimer(STEP, Step)
end
function F.Restore(immediate)
    if not (read and write) then return end
    Cancel(settleTimer); settleTimer = nil
    if not engaged then return end
    if immediate then
        Cancel(fadeTimer); fadeTimer = nil
        ReleaseChanges()
        for channel, value in pairs(original) do Set(channel, value) end
        Clear()
    else
        local restore = {}
        for channel, value in pairs(original) do restore[channel] = value end
        FadeTo(restore, Clear)
    end
end
local function Reading()
    if DB().voiceEnabled == false or V.paused then return false end
    local info = V.current and V.now or V.npcSpeech and V.npcSpeech.info
    local intro = V.introVolumeActive
    if not intro and (not info or (info.greeting or info.part == "say")) then return false end
    if V.ContentVolume(intro and "intro" or V.VolumeKind(info)) <= 0 then return false end
    local channel = V.Channel()
    return tonumber(read("Sound_MasterVolume")) ~= 0 and read("Sound_EnableAllSound") ~= "0"
        and (channel == "Master" or tonumber(read("Sound_" .. channel .. "Volume")) ~= 0)
end
function F.Sync()
    if not (read and write and C_Timer and C_Timer.NewTimer) then return end
    local active = F.Enabled() and Reading()
    if active then
        Cancel(settleTimer); settleTimer = nil
        local voiceChannel = V.Channel()
        if not engaged then engaged = true end
        ReleaseChanges()
        local nextTargets, changed = {}, false
        for _, channel in ipairs(CHANNELS) do
            -- Kanál, na kterém hraje dabing (např. Efekty), nechává být; jeho poměry řídí Voice.lua.
            -- Netknutý kanál se 100 % se ani nezačne sledovat, aby se do něj zbytečně nezapisovalo.
            local skip = channel == voiceChannel or F.Level(channel) >= 1
            if not released[channel] and not (skip and not original[channel]) then
                if not original[channel] then original[channel] = Read(channel); applied[channel] = original[channel] end
                nextTargets[channel] = original[channel] * (channel == voiceChannel and 1 or F.Level(channel))
                if not targets or targets[channel] ~= nextTargets[channel] then changed = true end
            end
        end
        if changed then FadeTo(nextTargets) end
    elseif engaged and not settleTimer then
        -- Pauza a vypnutí vrátí okolí hned plynule; běžné mezery mezi klipy nepumpují hudbou.
        if not F.Enabled() or V.paused then F.Restore(false); return end
        settleTimer = C_Timer.NewTimer(SETTLE, function() settleTimer = nil; F.Restore(false) end)
    end
end
function F.SetEnabled(value) DB().voiceFocus = value == true; F.Sync() end
function F.SetLevel(channel, value)
    if not DEFAULT[channel] then return end
    local db = DB()
    db.voiceFocusLevels = type(db.voiceFocusLevels) == "table" and db.voiceFocusLevels or {}
    db.voiceFocusLevels[channel] = math.max(0, math.min(1, value))
    F.Sync()
end
V.Listen(F.Sync)
if WowfCZ and WowfCZ.API then
    local api = WowfCZ.API
    api.RegisterCallback(F, "WOWF_NARRATION_STARTED", F.Sync)
    api.RegisterCallback(F, "WOWF_NARRATION_ENDED", F.Sync)
end
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function(_, event)
    if not (read and write) then return end
    if event == "PLAYER_LOGOUT" then F.Restore(true); return end
    local saved = DB().voiceFocusRestore
    if type(saved) == "table" then
        for _, channel in ipairs(CHANNELS) do
            local entry = saved[channel]
            if type(entry) == "table" and tonumber(entry.original) and tonumber(entry.applied)
                and math.abs(Read(channel) - tonumber(entry.applied)) <= EPSILON then
                write("Sound_" .. channel .. "Volume", entry.original)
            end
        end
        DB().voiceFocusRestore = nil
    end
end)
