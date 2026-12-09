----------------------------------------------------------------------
-- Hlášky postavy: co postava hráče řekne nahlas s chybovou hláškou ("Nemám dost many.", "Víc už neunesu.").
--
-- Hra je pouští sama: UIErrorsFrame k chybě zjistí druh hlášky (GetGameMessageInfo -> voiceID) a zavolá
-- PlayVocalErrorSoundID - zvuk podle rasy a pohlaví postavy. Addon nic z toho nepřepisuje: anglické soubory
-- hlášek, které mají český protějšek, ztlumí (MuteSoundFile) a pustí českou
-- nahrávku až po volání původní hlasové funkce, tedy po filtru opakování UIErrorsFrame.
-- Navíc stejnou chybu znovu nečte, dokud úspěšně nezazní jiný druh chyby.
-- Nahrávky a seznamy jsou v balíčku dabingu (s pozdravy NPC), web je generuje ve vocal.py:
--   WowfCZ_VocalData.kits[sada][voiceID] = { pole }, klip "v<sada>-<pole>" ve WowfCZ_VoiceData,
--   WowfCZ_VocalData.mute[sada] = { FileDataID anglických hlášek }, sada = raceID * 10 + (0 muž / 1 žena),
--   WowfCZ_VocalData.aliases[raceID] = raceID se stejnými zvuky (Skyborne).
----------------------------------------------------------------------

local ADDON_NAME, ns = ...
local V = WowfCZVoice
local GAP = 0.3             -- dodatečná ochrana proti překrývání českých nahrávek
local lastPick = {}         -- druh hlášky -> naposledy puštěné pole (ať se varianta neopakuje dvakrát po sobě)
local lastSpokenError       -- stejný druh chyby neopakovat, dokud nezazní jiný
local busyUntil = 0
local muted                 -- sada, jejíž anglické hlášky jsou ztlumené

function V.ErrorsEnabled() return (WowfCZ_DB or {}).voiceErrors ~= false end

function V.ErrorVolume()
    local value = tonumber((WowfCZ_DB or {}).voiceErrorVolume) or 100
    if value ~= value then return 100 end
    return math.max(0, math.min(100, math.floor(value / 20 + 0.5) * 20))
end

local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Sada hlášek postavy hráče (rasa a pohlaví), nebo nil
local function PlayerSet()
    local data = WowfCZ_VocalData
    local _, _, race = UnitRace("player")
    local sex = UnitSex("player")
    if not data or not race or not sex then return nil end
    race = (data.aliases or {})[race] or race
    return race * 10 + (sex == 3 and 1 or 0)
end

-- Pole hlášek k druhu chyby, která mají v nainstalovaném balíčku nahrávku
local function Available(set, voiceID)
    local kits = WowfCZ_VocalData and WowfCZ_VocalData.kits[set]
    local fields, out = kits and kits[voiceID], {}
    local data = WowfCZ_VoiceData
    if not fields or not data then return out end
    for _, field in ipairs(fields) do
        if data["v" .. set .. "-" .. field] then out[#out + 1] = field end
    end
    return out
end

local function Active()
    return V.Enabled() and V.ErrorsEnabled() and WowfCZ_VocalData ~= nil and WowfCZ_VoiceData ~= nil
end

function V.ErrorVolumeReady()
    local set = PlayerSet()
    local kits = set and WowfCZ_VocalData and WowfCZ_VocalData.kits[set]
    local found = false
    for voiceID in pairs(kits or {}) do
        for _, field in ipairs(Available(set, voiceID)) do
            found = true
            if not (WowfCZ_VocalVolumes and WowfCZ_VocalVolumes["v" .. set .. "-" .. field]) then return false end
        end
    end
    return found
end

-- Ztlumí anglické hlášky sady postavy (jen když jsou české zapnuté a nainstalované), jinak vrátí.
function V.ApplyErrorMute()
    if not (MuteSoundFile and UnmuteSoundFile) then return end
    local want = Active() and PlayerSet() or nil
    if want and not (WowfCZ_VocalData.mute[want] and next(WowfCZ_VocalData.kits[want] or {})) then want = nil end
    if want == muted then return end
    if muted then
        for _, file in ipairs(WowfCZ_VocalData.mute[muted] or {}) do pcall(UnmuteSoundFile, file) end
    end
    if want then
        for _, file in ipairs(WowfCZ_VocalData.mute[want]) do pcall(MuteSoundFile, file) end
    end
    muted = want
end

-- Pustí českou hlášku k druhu chyby (voiceID z GetGameMessageInfo). force: i když ještě hraje předchozí.
function V.PlayError(voiceID, force)
    if not Active() then return false end
    if not force and voiceID == lastSpokenError then return false end
    local volume = V.ErrorVolume()
    if volume == 0 then return false end -- anglické náhrady zůstávají ztlumené
    local set = PlayerSet()
    local fields = set and Available(set, voiceID) or {}
    if #fields == 0 or (not force and GetTime() < busyUntil) then return false end
    -- česká hláška bez ztlumené anglické by zněla s ní naráz
    if muted ~= set and not force then return false end
    local pick = math.random(#fields)
    if #fields > 1 and fields[pick] == lastPick[voiceID] then pick = pick % #fields + 1 end
    local clip = "v" .. set .. "-" .. fields[pick]
    local rec = WowfCZ_VoiceData[clip]
    local dir = rec[3]
    local ext = WowfCZ_VoiceExt and WowfCZ_VoiceExt[dir] or ".mp3"
    local file = clip
    if volume < 100 then
        if not (WowfCZ_VocalVolumes and WowfCZ_VocalVolumes[clip]) then
            if not V.warnedErrorVolume then
                V.warnedErrorVolume = true
                ns.Print("Tišší hlášky postavy vyžadují aktualizaci balíčku dabingu.")
            end
            return false
        end
        file = clip .. "-vol" .. volume
    end
    if GetCVar and GetCVar("Sound_EnableErrorSpeech") == "0" and not force then return false end
    -- Master se vyhne dočasnému poměru Dialogů při souběžném dabingu NPC.
    local ok, willPlay = pcall(PlaySoundFile, dir .. file .. ext, "Master")
    if not ok or not willPlay then return false end
    -- Ruční zkouška nastavení neovlivňuje potlačení běžných chyb.
    -- Neúspěšné či přeskočené přehrání také nesmí odblokovat předchozí chybu.
    if not force then lastSpokenError = voiceID end
    if V.NarrationStarted then
        local channel = "vocal-" .. tostring(GetTime()) .. "-" .. clip
        V.NarrationStarted({ clip = clip, contentType = "player_error",
            voiceId = voiceID, length = rec[1] or 1 }, channel)
        C_Timer.After(rec[1] or 1, function() V.NarrationEnded("completed", channel) end)
    end
    lastPick[voiceID] = fields[pick]
    busyUntil = GetTime() + (rec[1] or 1) + GAP
    return true
end

local function OnVocalError(voiceID)
    if IsSecret(voiceID) or type(voiceID) ~= "number" then return end
    V.PlayError(voiceID)
end

-- Neodebírat UI_ERROR_MESSAGE přímo: obsahuje i opakování, která původní UI
-- nepřečte. Háček respektuje jeho filtr i při předávání českého textu z UIText.lua.
if PlayVocalErrorSoundID then
    hooksecurefunc("PlayVocalErrorSoundID", ns.Safe("hláška postavy", OnVocalError))
end
if C_Sound and C_Sound.PlayVocalErrorSound then
    hooksecurefunc(C_Sound, "PlayVocalErrorSound", ns.Safe("hláška postavy", OnVocalError))
end

-- balíčky dabingu (WowfCZ_Dabing_<N>) se načítají až po WowfCZ - ztlumit se dá až po přihlášení
ns.loginHooks[#ns.loginHooks + 1] = { "hlášky postavy", V.ApplyErrorMute }

-- Pro /wowf voice hlasky: co postava umí a jestli je anglické ztlumené
function V.ErrorStatus()
    local set = PlayerSet()
    local kits = set and WowfCZ_VocalData and WowfCZ_VocalData.kits[set]
    local count = 0
    for voiceID in pairs(kits or {}) do
        if #Available(set, voiceID) > 0 then count = count + 1 end
    end
    if not WowfCZ_VocalData then return "balíček dabingu s hláškami postavy není nainstalovaný" end
    if count == 0 then return "pro rasu a pohlaví postavy zatím nejsou namluvené" end
    return count .. " druhů chyb česky" .. (muted == set and ", anglické ztlumené" or "")
end
