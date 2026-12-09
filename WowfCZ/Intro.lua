----------------------------------------------------------------------
-- WoWF.cz – Úvodní videa
-- Při prvním přihlášení nové postavy hra pustí úvodní video rasy: let kamerou nad startovní lokací a hlas
-- vypravěče. Video je scéna enginu a hlas samostatný zvukový soubor (sound/cinematicvoices/<rasa>narration.mp3),
-- takže ho addon ztlumí (MuteSoundFile) a místo něj pustí českou nahrávku složenou na časy originálu
-- a k ní české titulky. Nahrávky a titulky jedou v posledním balíčku dabingu WowfCZ_Dabing_<N> (složka Intro,
-- spolu s pozdravy NPC) - bez něj addon nic neztlumí a hraje anglický originál.
--
-- Skyborne let kamerou nemají: úvod je scéna enginu a vypravěč v ní mluví po replikách (každá vlastní soubor).
-- Ztlumí se všechny a česká nahrávka hraje od začátku scény stejně (scene = true). Hra ji znovu pustit neumí.
--
-- Data: WowfCZ_IntroData (Data.lua balíčku dabingu, generuje web) -
--   [raceID] = { race, file = cesta k nahrávce, length = délka nahrávky (s), mute = { FileDataID originálu },
--                scene, lines = { { začátek, konec, titulek } } }
--   (obě rasy Skyborne mají stejné video - druhá je v datech odkaz na tutéž tabulku)
-- Ztlumení platí jen do odhlášení - addon ho nastaví při každém přihlášení (až jsou načtené i balíčky dabingu).
--
-- Zkouška: /intro prehrat (pustí video znovu - hra ho umí přehrát kdykoli) nebo /intro test (jen zvuk a titulky).
----------------------------------------------------------------------

local I = {}
WowfCZIntro = I

local FONT = "Interface\\AddOns\\WowfCZ\\Fonts\\FRIZQT__.ttf"
local HOLD = 0.6 -- s: jak dlouho titulek zůstane po konci repliky (když hned nenavazuje další)
local DEFAULTS = { enabled = true, subtitles = true, channel = "Dialog" }
local RACE_IDS = { human = 1, clovek = 1, orc = 2, ork = 2, dwarf = 3, trpaslik = 3, nightelf = 4, elf = 4,
                   undead = 5, scourge = 5, nemrtvy = 5, tauren = 6, gnome = 7, gnom = 7, troll = 8, skyborne = 95 }

local function Data()
    return type(WowfCZ_IntroData) == "table" and WowfCZ_IntroData or {}
end

local function Say(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100WoWF.cz – Úvodní videa:|r " .. msg)
end

local function DB()
    WowfCZ_IntroDB = type(WowfCZ_IntroDB) == "table" and WowfCZ_IntroDB or {}
    return WowfCZ_IntroDB
end

function I.Opt(key)
    local v = DB()[key]
    if v == nil then return DEFAULTS[key] end
    return v
end

-- Záznam událostí kolem videa (/intro log) - pro hlášení typu "hlas začne v půlce znovu".
-- Kruhový: posledních LOG_MAX řádků v uložených proměnných, přežije /reload i odhlášení.
local LOG_MAX = 80
local function Log(fmt, ...)
    local db = DB()
    db.log = type(db.log) == "table" and db.log or {}
    local ok, text = pcall(string.format, fmt, ...)
    table.insert(db.log, ("%s %.1f %s"):format(date and date("%H:%M:%S") or "", GetTime(), ok and text or fmt))
    while #db.log > LOG_MAX do table.remove(db.log, 1) end
end
I.Log = Log

local function CinematicState()
    return ("inCinematic=%s scene=%s"):format(tostring(InCinematic and InCinematic() or false),
        tostring(IsInCinematicScene and IsInCinematicScene() or false))
end

local function PlayerRace()
    local _, _, raceID = UnitRace("player")
    return raceID
end

-- Rod, kterým texty oslovují hráče (volba „Oslovovat mě“ ve Voice.lua); bez ní podle pohlaví postavy.
local function PlayerFemale()
    local V = WowfCZVoice
    if V and V.PlayerFemale then return V.PlayerFemale() end
    return UnitSex ~= nil and UnitSex("player") == 3
end

-- $Gmuž:žena; podle pohlaví postavy (titulky jsou v datech už bez dalších proměnných)
local function Expand(text)
    local female = PlayerFemale()
    return (text:gsub("%$[Gg]%s*([^:;]-)%s*:%s*([^;]-)%s*;", function(m, f) return female and f or m end))
end

----------------------------------------------------------------------
-- Ztlumení originálu
----------------------------------------------------------------------
function I.ApplyMute()
    if not (MuteSoundFile and UnmuteSoundFile) then return end
    local mute = I.Opt("enabled")
    for _, d in pairs(Data()) do
        for _, fid in ipairs(d.mute or {}) do
            if mute then MuteSoundFile(fid) else UnmuteSoundFile(fid) end
        end
    end
end

----------------------------------------------------------------------
-- Titulky
----------------------------------------------------------------------
local sub
local function Subtitles()
    if sub then return sub end
    -- bez rodiče: během videa je UIParent skrytý, titulky musí být vidět i tak
    sub = CreateFrame("Frame", "WowfCZIntroSubtitles", nil)
    sub:SetFrameStrata("FULLSCREEN_DIALOG")
    sub:SetSize(900, 80)
    sub:SetPoint("BOTTOM", WorldFrame, "BOTTOM", 0, 90)
    local bg = sub:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0, 0, 0, 0.45)
    sub.bg = bg
    local fs = sub:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, 22, "OUTLINE")
    fs:SetPoint("CENTER")
    fs:SetWidth(860)
    fs:SetJustifyH("CENTER")
    fs:SetTextColor(1, 0.95, 0.85)
    sub.text = fs
    sub:Hide()
    return sub
end

local function ShowLine(text)
    local f = Subtitles()
    if not text or not I.Opt("subtitles") then
        f:Hide()
        return
    end
    f:SetScale(UIParent:GetScale())
    f.text:SetText(text)
    local h = f.text:GetStringHeight() + 20
    f.bg:ClearAllPoints()
    f.bg:SetPoint("CENTER")
    f.bg:SetSize(math.min(900, f.text:GetStringWidth() + 40), h)
    f:Show()
end

----------------------------------------------------------------------
-- Přehrávání
----------------------------------------------------------------------
local playing -- { race, data, started, handle, line }
local ticker = CreateFrame("Frame")
ticker:Hide()

local function LineAt(d, t)
    for i, l in ipairs(d.lines or {}) do
        local nextStart = d.lines[i + 1] and d.lines[i + 1][1] or math.huge
        if t >= l[1] and t < math.min(l[2] + HOLD, nextStart) then return i end
    end
end

-- Scéna (Skyborne) má vlastní anglické titulky repliky - během českých je schovat
local function HookGameSubtitles()
    if not SubtitlesFrame or I.subtitlesHooked then return end
    I.subtitlesHooked = true
    SubtitlesFrame:HookScript("OnShow", function(f)
        if playing and playing.data.scene and I.Opt("subtitles") then f:Hide() end
    end)
end

ticker:SetScript("OnUpdate", function(self)
    if not playing then
        self:Hide()
        return
    end
    local t = GetTime() - playing.started
    if t > (playing.data.length or 0) + 1 then
        I.Stop("completed")
        return
    end
    local i = LineAt(playing.data, t)
    if i ~= playing.line then
        playing.line = i
        ShowLine(i and Expand(playing.data.lines[i][3]) or nil)
    end
end)

-- Hra při přepnutí do jiného okna (alt+tab) zvuk utne a nahrávku už neobnoví. Dokud dabing hraje,
-- zapne se proto zvuk na pozadí a po dohrání se vrátí původní nastavení (stejně jako dabing questů ve WowfCZ).
-- Značka v DB: CVar se ukládá do Config.wtf, po pádu hry uprostřed videa by jinak zůstal zapnutý.
local BG_CVAR = "Sound_EnableSoundWhenGameIsInBG"
local ReadCVar = GetCVar or (C_CVar and C_CVar.GetCVar)
local WriteCVar = SetCVar or (C_CVar and C_CVar.SetCVar)

-- Výchozí nastavení titulků hry: nepřekrývat jimi vlastní české titulky.
-- Použít jednou i pro existující instalace; pozdější ruční změnu v nastavení hry ponechat.
local function ApplyGameSubtitleDefault()
    local db = DB()
    if not WriteCVar or db.gameSubtitlesInitialized then return end
    WriteCVar("movieSubtitle", "0")
    db.gameSubtitlesInitialized = true
end

local function ApplyBackground(starting)
    if not (ReadCVar and WriteCVar) then return end
    local db = DB()
    local active = starting or playing ~= nil
    if active and not db.bgRestore and ReadCVar(BG_CVAR) == "0" then
        db.bgRestore = true
        WriteCVar(BG_CVAR, "1")
    elseif not active and db.bgRestore then
        db.bgRestore = nil
        WriteCVar(BG_CVAR, "0")
    end
end

function I.Stop(reason)
    if playing then
        Log("stop %s po %.1f s handle=%s", tostring(reason or "stopped"), GetTime() - playing.started,
            tostring(playing.handle))
    end
    if playing and playing.handle then StopSound(playing.handle, 400) end
    playing = nil
    if WowfCZVoice and WowfCZVoice.SetIntroVolume then WowfCZVoice.SetIntroVolume(false) end
    if WowfCZVoice and WowfCZVoice.NarrationEnded then WowfCZVoice.NarrationEnded(reason or "stopped", "intro") end
    ticker:Hide()
    if sub then sub:Hide() end
    ApplyBackground()
end

function I.IsPlaying() return playing ~= nil end

function I.Play(raceID)
    local d = Data()[raceID]
    if not d then return false end
    I.Stop()
    -- rasa se stejným videem (Windshaper Skyborne) má v datech odkaz na tutéž tabulku i se souborem
    local willPlay, handle
    local voice = WowfCZVoice
    if voice and voice.SetIntroVolume then voice.SetIntroVolume(true) end
    local channel = voice and voice.Channel and voice.Channel() or I.Opt("channel")
    -- Intro může začít už při načítání hry na pozadí; zvuk povolit před PlaySoundFile.
    ApplyBackground(true)
    if d.file then willPlay, handle = PlaySoundFile(d.file, channel) end
    Log("play rasa=%s kanál=%s willPlay=%s handle=%s %s", tostring(raceID), tostring(channel), tostring(willPlay),
        tostring(handle), CinematicState())
    if d.file and not willPlay and voice and voice.ContentVolume and voice.ContentVolume("intro") == 0 then willPlay = true end
    if not willPlay then
        if voice and voice.SetIntroVolume then voice.SetIntroVolume(false) end
        ApplyBackground()
        Say("nahrávku hra nenašla – nové soubory dabingu načte až po restartu hry (ne po /reload). Nebo máš vypnutý zvuk.")
        return false
    end
    playing = { race = raceID, data = d, started = GetTime(), handle = handle }
    if d.scene then
        HookGameSubtitles()
        if SubtitlesFrame and I.Opt("subtitles") then SubtitlesFrame:Hide() end
    end
    ticker:Show()
    if WowfCZVoice and WowfCZVoice.NarrationStarted then
        local lines = {}
        for _, line in ipairs(d.lines or {}) do lines[#lines + 1] = Expand(line[3]) end
        WowfCZVoice.NarrationStarted({ clip = "intro-" .. raceID, contentType = "intro",
            raceId = raceID, title = d.race, text = table.concat(lines, "\n"), length = d.length }, "intro")
    end
    return true
end

----------------------------------------------------------------------
-- Události
----------------------------------------------------------------------
local forced = false -- /intro prehrat: pustit dabing i postavě, která už není na prvním levelu
local automaticStarted = false -- one automatic intro per UI session, even after stop/end
local cinematicGeneration = 0 -- stale stop callbacks must not affect a later start
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("CINEMATIC_START")
events:RegisterEvent("CINEMATIC_STOP")
-- jen pro záznam (/intro log); některé klienty některé z nich neznají
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "LOADING_SCREEN_ENABLED", "LOADING_SCREEN_DISABLED",
                     "SOUND_DEVICE_UPDATE", "PLAY_MOVIE", "STOP_MOVIE" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event ~= "ADDON_LOADED" or arg1 == "WowfCZ" then
        Log("%s %s %s lvl=%s %s%s", event, tostring(arg1), tostring(arg2), tostring(UnitLevel("player")),
            CinematicState(), playing and (" hraje %.1f s"):format(GetTime() - playing.started) or "")
    end
    if event == "ADDON_LOADED" then
        if arg1 == "WowfCZ" then
            ApplyGameSubtitleDefault()
            ApplyBackground() -- po pádu hry během videa vrátí zvuk na pozadí do původního stavu
        end
    elseif event == "PLAYER_LOGIN" then
        ApplyGameSubtitleDefault()
        I.ApplyMute() -- data jsou v balíčku dabingu, který se načítá až po WowfCZ
    elseif event == "CINEMATIC_START" then
        cinematicGeneration = cinematicGeneration + 1
        -- úvodní video běží jen při prvním přihlášení; jiná videa (pozdější) dabing nemají
        -- (Skyborne: scéna enginu hlásí také CINEMATIC_START)
        -- (už hrající dabing nepouštět znovu od začátku, kdyby hra start ohlásila víckrát)
        local race = PlayerRace()
        if I.Opt("enabled") and race and Data()[race] and (forced or (UnitLevel("player") or 0) <= 1)
            and (forced or (not automaticStarted and not playing)) then
            if I.Play(race) then automaticStarted = true end
        elseif automaticStarted or playing then
            Log("start přeskočen: dabing už %s", playing and "hraje" or "proběhl")
        end
        forced = false
    elseif event == "CINEMATIC_STOP" then
        local generation, stoppedPlaying = cinematicGeneration, playing
        -- přeskočení videa (Esc) dabing utne; když video podle hry ještě běží, nechat dohrát
        C_Timer.After(0.5, function()
            if generation ~= cinematicGeneration or playing ~= stoppedPlaying then return end
            if not ((InCinematic and InCinematic()) or (IsInCinematicScene and IsInCinematicScene())) then I.Stop("cinematic_stop") end
        end)
    end
end)

----------------------------------------------------------------------
-- Příkazy
----------------------------------------------------------------------
local function RaceName(id)
    local d = Data()[id]
    return d and d.race or tostring(id)
end

local function Status()
    local list = {}
    for id in pairs(Data()) do list[#list + 1] = id end
    table.sort(list)
    local names, seen = {}, {}
    for _, id in ipairs(list) do
        local d = Data()[id]
        if not seen[d] then
            seen[d] = true
            names[#names + 1] = RaceName(id)
        end
    end
    Say(("dabing: %s, titulky: %s. Nadabovaná videa: %s."):format(I.Opt("enabled") and "zapnutý" or "vypnutý",
        I.Opt("subtitles") and "ano" or "ne", #names > 0 and table.concat(names, ", ") or "žádná"))
    local race = PlayerRace()
    if race and not Data()[race] then Say("pro rasu tvé postavy zatím český dabing není.") end
end

local function Help()
    Say("příkazy:")
    Say("  /intro prehrat – pustí úvodní video tvé rasy znovu (s českým dabingem)")
    Say("  /intro test [rasa] – jen český zvuk a titulky bez videa (rasa: human, orc, dwarf, nightelf, undead, tauren, gnome, troll, skyborne)")
    Say("  /intro stop – zastaví přehrávání")
    Say("  /intro log – záznam událostí kolem videa (pro hlášení chyb)")
    Say("  /intro on | off – český dabing (vypnutý = původní anglický hlas)")
    Say("  /intro titulky on | off – české titulky")
    Status()
end

SLASH_WOWFINTRO1 = "/intro"
SlashCmdList.WOWFINTRO = function(msg)
    local cmd, arg = strtrim(msg or ""):lower():match("^(%S*)%s*(.-)$")
    if cmd == "" or cmd == "help" then
        Help()
    elseif cmd == "prehrat" or cmd == "přehrát" or cmd == "play" then
        local d = Data()[PlayerRace()]
        if d and d.scene then
            Say("úvodní scénu " .. d.race .. " hra znovu pustit neumí – zkus /intro test.")
            return
        end
        if not OpeningCinematic then
            Say("tahle verze hry neumí video pustit znovu – zkus /intro test.")
            return
        end
        forced = true
        OpeningCinematic()
    elseif cmd == "test" then
        local race = arg ~= "" and (tonumber(arg) or RACE_IDS[arg:gsub("[%s%-]", "")]) or PlayerRace()
        if not Data()[race] then
            Say("pro tuto rasu český dabing není.")
        elseif I.Play(race) then
            Say("hraje " .. RaceName(race) .. " (/intro stop zastaví).")
        end
    elseif cmd == "log" then
        local log = DB().log
        if type(log) ~= "table" or #log == 0 then
            Say("záznam je prázdný.")
        else
            Say("posledních " .. math.min(#log, 40) .. " událostí (čas, GetTime, událost):")
            for i = math.max(1, #log - 39), #log do DEFAULT_CHAT_FRAME:AddMessage("  " .. log[i]) end
        end
    elseif cmd == "stop" then
        I.Stop()
    elseif cmd == "on" or cmd == "off" then
        DB().enabled = cmd == "on"
        I.ApplyMute()
        if cmd == "off" then I.Stop() end
        Status()
    elseif cmd == "titulky" or cmd == "subtitles" then
        DB().subtitles = arg ~= "off"
        if not DB().subtitles and sub then sub:Hide() end
        Status()
    else
        Help()
    end
end
