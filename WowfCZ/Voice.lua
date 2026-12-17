----------------------------------------------------------------------
-- Český dabing questů. Nahrávky jsou v samostatných addonech WowfCZ_Dabing_<N> (každý do 1,9 GB), případně
-- v jednom WowfCZ_Voice se vším: Sounds/<klip>.mp3 a WowfCZ_VoiceData[klip] = { délka, kdo mluví, složka }.
-- Každý balíček přidá své klipy do společné tabulky a zapíše se do WowfCZ_VoicePacks.
-- Dřív byl balíček na každou lokaci (WowfCZ_Voice_<Lokace>) - viz Voice.OldPacks.
-- Klip: "<questID>-accept|progress|complete", případně "m-…"/"f-…", když se text liší podle pohlaví hráče.
-- Hra nové soubory načte až po restartu (ne po /reload).
-- Okno přehrávače je ve VoicePlayer.lua; název a text questu dodává Core.lua (Voice.TitleFor / Voice.TextFor).
-- Fronta: quest otevřený u NPC, zatímco mluví jiný, se nepřeruší, ale zařadí a pustí po dohrání.
-- Pozdravy NPC (součást posledního balíčku dabingu): klip "g<hlas>-<sada>-<část><číslo>", viz konec souboru.
-- Hlášky NPC ve světě: klip "n<ID NPC>-say<číslo>" (Voice.Say, volá NpcSpeech.lua).
-- Knihy: klip "b<ID předmětu>-page<strana>", herní objekt "b-<ID objektu>-page<strana>" (Voice.ReadBook, Books.lua).
----------------------------------------------------------------------

local SOUND_DIR = "Interface\\AddOns\\WowfCZ_Voice\\Sounds\\"
local CLIP = { QUEST_DETAIL = "accept", QUEST_PROGRESS = "progress", QUEST_COMPLETE = "complete" }
local PARTS = { "accept", "progress", "complete" }
local PART = { accept = "přijetí", progress = "průběh", complete = "odevzdání",
               greet = "pozdrav", vendor = "pozdrav", bye = "rozloučení", vendorbye = "rozloučení", book = "kniha",
               dialog = "rozhovor" }
local GREET_CLIP = "^g%d+%-%d+%-(%a+)%d+$"
local SAY_CLIP = "^n(%d+)%-say%d+$"  -- hláška NPC ve světě, bez předpony m-/f-
local BOOK_CLIP = "^b(%-?%d+)%-page(%d+)$"  -- strana knihy, bez předpony m-/f-
local HISTORY_SIZE = 20
local QUEUE_GAP = 1.5 -- s ticha mezi nahrávkami z fronty, ať je poznat, že mluví někdo jiný / jde o jiný text
local NARRATION_DELAY = 10 -- vypravěč počká na klid po questu nebo živé promluvě NPC (Kronika ji umí změnit)
-- Kanál vypnutý v nastavení zvuku hry -> hrát přes Master
local CHANNEL_CVARS = { SFX = "Sound_EnableSFX", Music = "Sound_EnableMusic", Ambience = "Sound_EnableAmbience",
                        Dialog = "Sound_EnableDialog" }

-- now = právě hraje, last = naposledy puštěný klip (zůstane i po dohrání - okno ho ukazuje a umí ho pustit znovu)
-- queue = klipy čekající na přehrání (první se pustí po dohrání aktuálního)
-- handled = questy přijaté / odevzdané (jejich nahrávka se po zavření okna neztlumí)
local Voice = { handles = {}, current = nil, started = 0, warned = {}, now = nil, last = nil, listeners = {},
                queue = {}, queuedFrom = {}, handled = {}, storyRuns = {}, PARTS = PARTS, PART = PART }
WowfCZVoice = Voice

local function DB() return WowfCZ_DB or {} end
local function Data() return WowfCZ_VoiceData end

-- Jakým rodem texty a dabing oslovují hráče: WowfCZ_DB.addressSex = "m" / "f", jinak podle postavy.
-- Vlastní hlas postavy (VocalErrors.lua) a údaje o postavě v hlášení chyb se řídí skutečným pohlavím.
function Voice.PlayerFemale()
    local choice = DB().addressSex
    if choice == "m" then return false end
    if choice == "f" then return true end
    return UnitSex ~= nil and UnitSex("player") == 3
end
local function PlayerPrefix() return Voice.PlayerFemale() and "f-" or "m-" end

local function Say(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100WoWF.cz:|r " .. msg)
end

function Voice.Enabled() return DB().voiceEnabled ~= false end
function Voice.AutoPlay() return DB().voiceAutoPlay ~= false end
function Voice.StopOnClose() return DB().voiceStopOnClose ~= false end
-- Zavření okna utne i přijatý / odevzdaný quest (hráč text přečetl sám). Výchozí vypnuto = NPC domluví.
function Voice.StopAccepted() return Voice.StopOnClose() and DB().voiceStopAccepted == true end
-- "always" | "once" | "off" - jak často se sám pouští namluvený text rozhovoru NPC (gossip, uvítání u questů),
-- resp. pozdrav a rozloučení obchodníka. Výchozí "once". Ručně (tlačítko Přehrát) jde text pustit vždy.
local function Mode(value) return (value == "always" or value == "off") and value or "once" end
function Voice.GossipMode() return Mode(DB().voiceGossip) end
function Voice.VendorGreetMode() return Mode(DB().voiceVendorGreet) end
function Voice.Installed() return Data() ~= nil end
function Voice.MuteGreetings() return DB().voiceMuteGreetings ~= false end
function Voice.Background() return DB().voiceBackground ~= false end

function Voice.Count()
    local n = 0
    for _ in pairs(Data() or {}) do n = n + 1 end
    return n
end

-- Počet nainstalovaných balíčků dabingu
function Voice.PackCount()
    local n = 0
    for _ in pairs(WowfCZ_VoicePacks or {}) do n = n + 1 end
    return n
end

-- Kolik starých balíčků po lokacích (WowfCZ_Voice_<Lokace>) zůstalo vedle nových WowfCZ_Dabing_<N>.
-- Načítají se až po nových (abecedně), takže by jejich starší nahrávky ty nové přebily - hráč je má smazat.
function Voice.OldPacks()
    local old, new = 0, false
    for name in pairs(WowfCZ_VoicePacks or {}) do
        if name:find("^WowfCZ_Voice_") then old = old + 1 end
        if name:find("^WowfCZ_Dabing_") then new = true end
    end
    return new and old or 0
end

function Voice.WarnOldPacks()
    local old = Voice.OldPacks()
    if old > 0 then
        Say(("máš nainstalovaných %d starých balíčků dabingu po lokacích. Zavři hru a ze složky Interface\\AddOns "
            .. "smaž složky WowfCZ_Voice_… – nahrazují je WowfCZ_Dabing_…"):format(old))
    end
end

-- "1234 nahrávek (balíčků: 5)" pro nastavení a /wowf voice
function Voice.Summary()
    local packs = Voice.PackCount()
    local text = Voice.Count() .. " nahrávek"
    if packs > 0 then text = text .. " (balíčků: " .. packs .. ")" end
    return text
end

-- Hra při přepnutí do jiného okna (alt+tab) zvuk utne a nahrávku už neobnoví; pozastavit ji API neumí.
-- Dokud dabing hraje, zapne se proto zvuk na pozadí a po dohrání se vrátí původní nastavení.
-- Značka v DB: CVar se ukládá do Config.wtf, po pádu hry uprostřed nahrávky by jinak zůstal zapnutý.
local BG_CVAR = "Sound_EnableSoundWhenGameIsInBG"
local ReadCVar = GetCVar or (C_CVar and C_CVar.GetCVar)
local WriteCVar = SetCVar or (C_CVar and C_CVar.SetCVar)

function Voice.ApplyBackground()
    local db = WowfCZ_DB
    if not db or not (ReadCVar and WriteCVar) then return end
    local want = Voice.current ~= nil and Voice.Background()
    if want and not db.voiceBgRestore and ReadCVar(BG_CVAR) == "0" then
        db.voiceBgRestore = true
        WriteCVar(BG_CVAR, "1")
    elseif not want and db.voiceBgRestore then
        db.voiceBgRestore = nil
        WriteCVar(BG_CVAR, "0")
    end
end

-- Poměry podle obsahu. Značka voiceSayDuck zůstává kvůli obnově nastavení
-- i po pádu starší verze; uchovává základ kanálu, nikdy už ztlumenou hodnotu.
local VOLUME_CVARS = { Master = "Sound_MasterVolume", Dialog = "Sound_DialogVolume", SFX = "Sound_SFXVolume" }

function Voice.SayVolume()
    return Voice.ContentVolume("world")
end

local function ClampVolume(value, default)
    local v = tonumber(value)
    return v and v == v and math.max(0, math.min(1, v)) or default
end

function Voice.ContentVolume(kind)
    local volumes = type(DB().voiceVolumes) == "table" and DB().voiceVolumes or {}
    local fallback = kind == "world" and ClampVolume(DB().voiceSayVolume, 0.6) or 1
    return ClampVolume(volumes[kind], fallback)
end

function Voice.VolumeKind(info)
    local part = info and info.part
    if part == "say" then return "world" end
    if info and info.greeting then return "greetings" end
    if part == "book" then return "books" end
    if part == "summary" or part == "chapter" then return "chronicle" end
    if part == "zone" then return "zones" end
    return "quests"
end

-- Poměr obsahu krát ztišení podle vzdálenosti mluvčího (jen živé promluvy NPC, viz Voice.UpdateDistance)
local function VolumeFactor(info)
    if Voice.introVolumeActive then return Voice.ContentVolume("intro") end
    if not info then return 1 end
    return Voice.ContentVolume(Voice.VolumeKind(info)) * (info.distance or 1)
end

function Voice.SetContentVolume(kind, value)
    local db = WowfCZ_DB
    if not db then return end
    local old = Voice.ContentVolume(kind)
    db.voiceVolumes = type(db.voiceVolumes) == "table" and db.voiceVolumes or {}
    db.voiceVolumes[kind] = ClampVolume(value, 1)
    Voice.volumeOverride = nil -- explicit addon volume choice starts a new adjustment
    Voice.ApplySayVolume()
    if old == 0 and value > 0 and Voice.current and Voice.VolumeKind(Voice.now) == kind then
        Voice.Play(Voice.current, true, Voice.now.npc)
    end
end

function Voice.ResetContentVolumes()
    local old = Voice.now and Voice.ContentVolume(Voice.VolumeKind(Voice.now))
    WowfCZ_DB.voiceVolumes, WowfCZ_DB.voiceSayVolume, WowfCZ_DB.voiceErrorVolume = nil, nil, nil
    WowfCZ_DB.voiceDistanceFar, WowfCZ_DB.voiceFocusLevels = nil, nil
    if Voice.AudioFocus then Voice.AudioFocus.Sync() end
    Voice.ApplySayVolume()
    if old == 0 and Voice.current then Voice.Play(Voice.current, true, Voice.now.npc) end
end

-- Úvodní video může běžet současně s přehrávačem; po něm obnovit poměr jeho obsahu.
function Voice.SetIntroVolume(active)
    if active then Voice.StopNpcSpeech("interrupted") end
    Voice.introVolumeActive = active or nil
    Voice.ApplySayVolume()
end

-- CVar hlasitosti kanálu, přes který dabing hraje (vypnutý kanál -> Master, jako Channel)
function Voice.VolumeCVar()
    local channel = DB().voiceChannel or "Dialog"
    local enable = CHANNEL_CVARS[channel]
    if not VOLUME_CVARS[channel] or (enable and ReadCVar and ReadCVar(enable) == "0") then channel = "Master" end
    return VOLUME_CVARS[channel]
end

local function SameVolume(a, b)
    a, b = tonumber(a), tonumber(b)
    return a ~= nil and b ~= nil and math.abs(a - b) < 0.00005
end

-- Ozvěna ztlumení: okno nastavení hry (nebo jiný addon) může později zapsat zpět
-- starší ztlumenou hodnotu, typicky tu z chvíle, kdy se okno otevřelo, zatímco hlášku
-- ztlumilo vzdálené NPC. Taková hodnota není hráčova volba: addon místo ní vrátí
-- hráčovu hlasitost (base) a nepřevezme ji jako nový základ. Platí jen pro hodnoty,
-- které addon sám zapsal, jsou nižší než base a nenulové (vypnutí zvuku hráčem platí vždy).
local ECHO_SIZE = 16
local echo -- { cvar, base = hráčova hlasitost, trail = { naposledy zapsané ztlumené hodnoty } }

local function NoteBase(cvar, base)
    if not echo or echo.cvar ~= cvar then echo = { cvar = cvar, trail = {} } end
    echo.base = base
end

local function NoteDucked(cvar, value)
    local v = tonumber(value)
    if not echo or echo.cvar ~= cvar or not v or v <= 0.0001 then return end
    for _, w in ipairs(echo.trail) do
        if SameVolume(w, v) then return end
    end
    table.insert(echo.trail, v)
    if #echo.trail > ECHO_SIZE then table.remove(echo.trail, 1) end
end

local function IsEcho(cvar, value)
    local v, base = tonumber(value), echo and echo.cvar == cvar and tonumber(echo.base)
    if not v or not base or v <= 0.0001 or v >= base - 0.00005 then return false end
    for _, w in ipairs(echo.trail) do
        if SameVolume(w, v) then return true end
    end
    return false
end

local function WriteDuckedVolume(duck, value)
    -- Publish before the write for synchronous CVAR_UPDATE listeners; then
    -- remember the actual value accepted/rounded by the client's CVar system.
    duck.set = value
    WriteCVar(duck.cvar, value)
    duck.set = ReadCVar(duck.cvar) or value
    NoteDucked(duck.cvar, duck.set)
end

function Voice.ApplySayVolume()
    local db = WowfCZ_DB
    if not db or not (ReadCVar and WriteCVar) then return end
    local duck = type(db.voiceSayDuck) == "table" and db.voiceSayDuck or nil
    local cvar = Voice.VolumeCVar()
    local info = Voice.volumePreview or (Voice.current and Voice.now) or (Voice.npcSpeech and Voice.npcSpeech.info)
    local owner = Voice.introVolumeActive and "intro" or info
    if Voice.volumeOverride ~= owner then Voice.volumeOverride = nil end
    local factor = VolumeFactor(info)
    if owner and Voice.volumeOverride == owner then factor = 1 end
    local want = factor < 1
    if duck and (not echo or echo.cvar ~= duck.cvar) then
        -- značka z minulé relace (reload, pád): základ a poslední ztlumení z ní
        NoteBase(duck.cvar, duck.value)
        NoteDucked(duck.cvar, duck.set)
    end
    if duck then
        local current = ReadCVar(duck.cvar)
        if not SameVolume(current, duck.set) and not IsEcho(duck.cvar, current) then
            -- An external control now owns this channel. Reapplying distance to
            -- its value can create a feedback loop with another slider/addon and
            -- repeatedly multiply the volume down to zero. Release the lease and
            -- suspend automatic adjustment for this recording, preserving the edit.
            if duck.cvar == cvar then
                Voice.volumeOverride = owner
                factor, want = 1, false
            end
            NoteBase(duck.cvar, current)
            db.voiceSayDuck, duck = nil, nil
        end
    end
    if duck and (not want or duck.cvar ~= cvar) then
        -- konec ztlumení: vrátit hráčovu hlasitost (i přes ozvěnu starší ztlumené hodnoty)
        local current = ReadCVar(duck.cvar)
        if SameVolume(current, duck.set) or IsEcho(duck.cvar, current) then WriteCVar(duck.cvar, duck.value) end
        NoteBase(duck.cvar, duck.value)
        db.voiceSayDuck, duck = nil, nil
    end
    if want and not duck then
        local value = ReadCVar(cvar)
        -- kanál zůstal na staré ztlumené hodnotě: základem je hráčova hlasitost, ne ztlumení
        if IsEcho(cvar, value) then value = echo.base end
        NoteBase(cvar, value)
        local set = ("%.4f"):format((tonumber(value) or 1) * factor)
        duck = { cvar = cvar, value = value, set = set }
        db.voiceSayDuck = duck
        WriteDuckedVolume(duck, set)
    elseif want and duck then
        local set = ("%.4f"):format((tonumber(duck.value) or 1) * factor)
        if not SameVolume(ReadCVar(cvar), set) then WriteDuckedVolume(duck, set) end
    elseif echo and echo.cvar == cvar then
        -- bez ztlumení: ozvěnu opravit, jinou hodnotu brát jako hráčovu
        local current = ReadCVar(cvar)
        if IsEcho(cvar, current) then
            WriteCVar(cvar, echo.base)
        else
            NoteBase(cvar, current)
        end
    end
end

-- Hlasitost kanálu bez ztlumení hlášky (posuvník v okně přehrávače)
function Voice.ChannelVolume(cvar)
    local duck = WowfCZ_DB and WowfCZ_DB.voiceSayDuck
    if type(duck) == "table" and duck.cvar == cvar then return tonumber(duck.value) or 1 end
    return tonumber(ReadCVar and ReadCVar(cvar)) or 1
end

function Voice.SetChannelVolume(cvar, value)
    local wasMuted = Voice.ChannelVolume(cvar) == 0
    local duck = WowfCZ_DB and WowfCZ_DB.voiceSayDuck
    if type(duck) == "table" and duck.cvar == cvar then
        duck.value = ("%.2f"):format(value)
        NoteBase(cvar, duck.value)
        local info = Voice.volumePreview or Voice.now or (Voice.npcSpeech and Voice.npcSpeech.info)
        WriteDuckedVolume(duck, ("%.4f"):format(value * VolumeFactor(info)))
    else
        WriteCVar(cvar, ("%.2f"):format(value))
        if echo and echo.cvar == cvar then NoteBase(cvar, ReadCVar(cvar)) end
    end
    -- Klient může při nulové hlasitosti zvuk zahodit, i když časovač dál běží.
    -- Zvuk neumíme posunout: při zesílení ho znovu pustit od začátku.
    if wasMuted and value > 0 and cvar == Voice.VolumeCVar() then
        local pending = Voice.mutedPlayback
        if Voice.current then
            Voice.Play(Voice.current, true, Voice.now and Voice.now.npc)
        elseif pending then
            Voice.Play(pending.clip, true, pending.fromNpc, pending.unit)
        end
        if Voice.npcSpeech then Voice.RestartNpcSpeech() end
    end
end

-- Změna stavu: tlačítko v okně questu (OnChanged z Core.lua) a okno přehrávače (listeners)
local function Notify()
    Voice.ApplyBackground()
    Voice.ApplySayVolume()
    if Voice.OnChanged then Voice.OnChanged() end
    for _, fn in ipairs(Voice.listeners) do fn() end
end

function Voice.Listen(fn) table.insert(Voice.listeners, fn) end

-- "f-123-accept" -> 123, "accept", "f"
function Voice.BaseClip(clip)
    if type(clip) ~= "string" then return clip end
    local base = clip:gsub("^[mf]%-", "")
    base = base:gsub("^s%d+%-%a+%-male%-", ""):gsub("^s%d+%-%a+%-female%-", "")
    base = base:gsub("^p%d+%-", "") -- další mluvčí questu ("m-p5516-8151-accept")
    return base
end

function Voice.Parse(clip)
    if not clip then return nil end
    local variant = clip:match("^([mf])%-")
    local id, part = Voice.BaseClip(clip):match("^(%d+)%-(%a+)$")
    return tonumber(id), part, variant
end

local function MutedQuestClip(clip)
    return clip and WowfCZ_MutedQuestClips and WowfCZ_MutedQuestClips[clip]
end

-- Jméno klipu pro quest a část (podle pohlaví postavy, pokud existují obě verze)
function Voice.ClipForPart(questID, part, originalOnly)
    local data = Data()
    if not data or not questID or not part then return nil end
    local base = questID .. "-" .. part
    if Voice.SpeakerClip and not originalOnly then
        local bodyClip, loading = Voice.SpeakerClip(base)
        if (bodyClip and not MutedQuestClip(bodyClip)) or loading then
            return not MutedQuestClip(bodyClip) and bodyClip or nil, loading
        end
    end
    local gendered = PlayerPrefix() .. base
    if data[gendered] and not MutedQuestClip(gendered) then return gendered end
    if data[base] and not MutedQuestClip(base) then return base end
    return nil
end

function Voice.ClipFor(questID, event)
    return Voice.ClipForPart(questID, CLIP[event])
end

-- Bez určené části první klip (přijetí > průběh > odevzdání), jinak jen přesná shoda.
function Voice.FirstClip(questID, requestedPart)
    if requestedPart then return Voice.ClipForPart(questID, requestedPart) end
    for _, part in ipairs(PARTS) do
        local clip = Voice.ClipForPart(questID, part)
        if clip then return clip end
    end
    return nil
end

function Voice.IsPlaying() return Voice.current ~= nil end

function Voice.Elapsed()
    if not Voice.current then return 0 end
    return GetTime() - Voice.started
end

local function StopSounds(reason)
    if Voice.clipTimer then Voice.clipTimer:Cancel(); Voice.clipTimer = nil end
    Voice.clipRun = nil
    Voice.chronicleGap = nil -- ruší i čekání mezi nahrávkami (Voice.timer níže)
    local wasQuest = Voice.IsQuestClip and Voice.IsQuestClip(Voice.current)
    Voice.mutedPlayback = nil
    -- všechny spuštěné zvuky: délka z dat může být kratší než skutečný soubor
    for _, handle in ipairs(Voice.handles) do StopSound(handle) end
    wipe(Voice.handles)
    Voice.current, Voice.now = nil, nil
    if wasQuest then Voice.DeferNarration() end
    Voice.ApplySayVolume()
    if Voice.timer then Voice.timer:Cancel() end
    if Voice.NarrationEnded then Voice.NarrationEnded(reason or "interrupted") end
end

-- Zastavit všechno včetně fronty (tlačítko, vypnutí dabingu, /wowf stop)
function Voice.Stop()
    if Voice.scene then Voice.EndScene(true) end
    Voice.queueManualOrder=nil
    Voice.bookRuns = {}
    Voice.paused, Voice.pausedInfo = true, nil
    StopSounds("stopped")
    Voice.StopNpcSpeech("stopped")
    Voice.CancelQueueTimer()
    Voice.narrationReadyAt = nil
    wipe(Voice.queue)
    wipe(Voice.queuedFrom)
    Voice.resumeFirst = nil
    Voice.paused = false
    Notify()
end

-- Klient neumí zvuk obnovit uprostřed souboru; pokračování začne stejnou nahrávkou (kronika z víc nahrávek,
-- např. legenda po částech, od části, která hrála), nahrávka s úseky od začátku rozehraného úseku (Voice.Segments).
function Voice.Pause()
    if Voice.paused or (not Voice.current and #Voice.queue == 0) then return end
    if Voice.scene then Voice.EndScene(true) end
    local rest = Voice.current and Voice.StoryRest(Voice.current)
    local run = Voice.current and Voice.storyRuns[Voice.current]
    local clip = run and run.captionClip or Voice.current
    local from = clip and Voice.SegmentStart(clip, run and Voice.CaptionElapsed() or Voice.Elapsed()) or 0
    Voice.paused, Voice.pausedInfo = true, rest ~= Voice.current and Voice.Info(rest) or Voice.now
    Voice.pausedFrom = Voice.pausedInfo and from > 0 and { clip = Voice.pausedInfo.clip, at = from } or nil
    StopSounds("paused")
    Voice.CancelQueueTimer()
    Notify()
end

-- Odkud bude pokračovat pozastavená nahrávka (s od jejího začátku); 0 = od začátku.
function Voice.PausedAt()
    local from = Voice.pausedFrom
    return Voice.paused and from and Voice.pausedInfo and from.clip == Voice.pausedInfo.clip and from.at or 0
end

function Voice.Resume()
    if not Voice.paused then return false end
    -- hlášky puštěné během pauzy utnout (i čekající), fronta má přednost; dokud je pauza, PlayNext nic nespustí
    wipe(Voice.pendingSays)
    Voice.StopNpcSpeech("interrupted")
    local info, from = Voice.pausedInfo, Voice.PausedAt()
    Voice.paused, Voice.pausedFrom = false, nil
    if info then
        -- Play rozpozná pozastavený klip i před čekajícími questy.
        Voice.resumeFrom = from
        local played = Voice.Play(info.clip, true)
        Voice.resumeFrom = nil
        Voice.pausedInfo = nil
        if played then return true end
    end
    Voice.pausedInfo = nil
    local played = Voice.PlayNext()
    Notify()
    return played
end

-- GUID, které hra před addony tají (v boji, v instanci…), nejde rozebrat ani porovnat - bere se jako žádné
local function Guid(unit)
    local guid = UnitGUID and UnitGUID(unit)
    if guid and issecretvalue and issecretvalue(guid) then return nil end
    return guid
end

local function NpcID(unit)
    local guid = Guid(unit or "npc")
    if not guid then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    return (kind == "Creature" or kind == "Vehicle") and tonumber(id) or nil
end

local function NpcVoiceMode(id, unit, name)
    local mode = id and WowfCZ_NpcVoiceModes and WowfCZ_NpcVoiceModes[id]
    if mode then return mode end
    name = name or (unit and UnitName and UnitName(unit))
    if name and not (issecretvalue and issecretvalue(name)) and name:lower() == "beaten corpse" then
        return "off"
    end
end

-- Aury jednotky (název, ID kouzla) - pomocné i pro /wowf voice npc
local function Auras(unit)
    local list = {}
    for _, filter in ipairs({ "HELPFUL", "HARMFUL" }) do
        for i = 1, 40 do
            local name, spellID
            if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
                local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
                if ok and aura then name, spellID = aura.name, aura.spellId end
            elseif UnitAura then
                local ok, n, _, _, _, _, _, _, _, _, id = pcall(UnitAura, unit, i, filter)
                if ok then name, spellID = n, id end
            end
            if not name or (issecretvalue and issecretvalue(name)) then break end
            list[#list + 1] = { name = name, id = spellID }
        end
    end
    return list
end

-- Spící NPC v originále na kliknutí nemluví. Stav "spí" hra addonům neprozradí, poznají se jen podle aury
-- spánku ("Sleep", "Sleeping", "Sleep Visual"…); NPC uspaná jen pozicí bez aury takhle poznat nejde.
local function Asleep(unit)
    if not unit or not UnitExists(unit) then return false end
    for _, aura in ipairs(Auras(unit)) do
        if type(aura.name) == "string" and aura.name:lower():find("sleep") then return true end
    end
    return false
end
Voice.Asleep = Asleep

-- NPC, která hráči česky přečetla quest (WowfCZ_DB.voiceTalkers) - poznají se i bez balíčku pozdravů
local function Talkers()
    local db = WowfCZ_DB
    if not db then return {} end
    db.voiceTalkers = type(db.voiceTalkers) == "table" and db.voiceTalkers or {}
    return db.voiceTalkers
end

local GreetKey  -- definováno níže (pozdravy NPC)
local dialogMuteData, dialogMuteNpcs
local function HasCzechDialog(id)
    local data = Data()
    if data ~= dialogMuteData then
        dialogMuteData, dialogMuteNpcs = data, {}
        for clip in pairs(data or {}) do
            local base = clip:gsub("^[mf]%-", ""):gsub("^s%d+%-%a+%-%a+%-", "")
            local npc, part = base:match("^n(%d+)%-(.+)$")
            if npc and (part == "greeting" or part:match("^gossip%d*$")) then
                dialogMuteNpcs[tonumber(npc)] = true
            end
        end
    end
    return dialogMuteNpcs and dialogMuteNpcs[id]
end

-- Mluví NPC česky (čte questy, nebo má český pozdrav)? Druhá hodnota true = model ještě není načtený.
local function SpeaksCzech(id, unit)
    local mode = NpcVoiceMode(id, unit)
    if mode == "off" or mode == "greetings_off" then return false end
    if Talkers()[id] or HasCzechDialog(id) then return true end
    if not WowfCZ_GreetData then return false end
    if WowfCZ_GreetData.npc[id] then return true end
    if not Voice.GreetEnabled() then return false end
    local key, loading = GreetKey(id, unit)
    return key ~= nil, loading
end

-- Anglické hlasy NPC při kliknutí ("Greetings", "Farewell"…) ztlumit, ať NPC nezdraví anglicky a pak nemluví česky.
-- Hra hlášku pouští hned při kliknutí a ztlumit jde jen soubor, ne NPC - proto se tlumí podle toho, na které NPC
-- hráč právě míří (myš, cíl, otevřené okno): mluví česky -> ztlumit, jinak nechat anglicky.
-- unit = nil: po přihlášení a při změně nastavení (Core.lua). MuteSoundFile platí jen do odhlášení.
-- Seznam souborů: GreetingSounds.lua (backend/scripts/build_greeting_sounds.py).
local MODEL_RETRIES = 4     -- kolikrát počkat na načtení modelu NPC (po 0,15 s)
local greetingsMuted = false
local muteRequest = 0
function Voice.ApplyGreetingMute(unit, attempt, request)
    if not (MuteSoundFile and UnmuteSoundFile and WowfCZ_GreetingSounds) then return end
    if not attempt then muteRequest = muteRequest + 1; request = muteRequest end
    if request ~= muteRequest then return end
    local id = NpcID(unit)
    if unit and not id then return end  -- hráč apod.: nechat, jak je
    local want = false
    local hostile = unit and UnitCanAttack and UnitCanAttack("player", unit)
    if id and not hostile and Voice.Enabled() and Voice.MuteGreetings() then
        local loading
        want, loading = SpeaksCzech(id, unit or "npc")
        attempt = attempt or 0
        if loading and attempt < MODEL_RETRIES then
            -- Hra pozdrav spustí už při kliknutí, model může dorazit až po něm.
            -- Nechat jej zatím ztlumený, po načtení neznámé NPC zase odtlumit.
            want = true
            local guid = Guid(unit or "npc")
            C_Timer.After(0.15, function()
                if request == muteRequest and Guid(unit or "npc") == guid then
                    Voice.ApplyGreetingMute(unit, attempt + 1, request)
                end
            end)
        end
    end
    if want == greetingsMuted then return end
    local fn = want and MuteSoundFile or UnmuteSoundFile
    for _, file in ipairs(WowfCZ_GreetingSounds) do pcall(fn, file) end
    greetingsMuted = want
end

local function Channel()
    local channel = DB().voiceChannel or "Dialog"
    local cvar = CHANNEL_CVARS[channel]
    if cvar and GetCVar and GetCVar(cvar) == "0" then
        if not Voice.warned[channel] then
            Voice.warned[channel] = true
            Say(("zvukový kanál '%s' máš ve hře vypnutý – dabing hraje přes Master."):format(channel))
        end
        return "Master"
    end
    return channel
end

Voice.Channel = Channel  -- hlášky postavy (VocalErrors.lua) hrají stejným kanálem

-- Úseky dlouhé nahrávky: WowfCZ_VoiceSegments[klip] = { řez1, řez2, … } (s), soubory <klip>_<k> (k od 1) ve složce
-- nahrávky - balíčky z vydání mají dlouhé nahrávky jen takhle, bez celého souboru (release.py). Zkušební balíčky
-- (backend/scripts/build_voice_segments.py) mají vlastní složku ve WowfCZ_VoiceSegmentDirs[klip]. Klient neumí pustit soubor od půlky, takže nahrávka hraje
-- po úsecích za sebou a po pauze pokračuje od začátku rozehraného úseku (věty). Řezy jsou uprostřed ticha za větou
-- (backend app/segments.py); další úsek startuje o SEGMENT_LEAD dřív, takže se překryje jen ticho a zpoždění
-- časovače o snímek pauzu mezi větami nanejvýš nepatrně prodlouží.
local SEGMENT_LEAD = 0.03

function Voice.Segments(clip)
    local cuts = clip and WowfCZ_VoiceSegments and WowfCZ_VoiceSegments[clip]
    return type(cuts) == "table" and #cuts > 0 and cuts or nil
end

-- Začátek úseku, ve kterém je čas `at` (s od začátku nahrávky); nahrávka bez úseků 0.
function Voice.SegmentStart(clip, at)
    local start = 0
    for _, cut in ipairs(Voice.Segments(clip) or {}) do
        if cut <= (at or 0) + SEGMENT_LEAD then start = cut else break end
    end
    return start
end

local SoundPath

-- /wowf useky: jsou úseky načtené a umí je klient pustit? (zkouška pauzy uprostřed nahrávky)
function Voice.SegmentReport()
    local lines, count = {}, 0
    for _ in pairs(WowfCZ_VoiceSegments or {}) do count = count + 1 end
    lines[#lines + 1] = "nahrávek s úseky: " .. count .. ", nepovedené spuštění úseku: " .. (Voice.segmentFailures or 0)
        .. (Voice.lastSegmentFailure and (" (naposledy " .. Voice.lastSegmentFailure .. ")") or "")
    local run = Voice.current and Voice.storyRuns[Voice.current]
    local clip = run and run.captionClip or Voice.current or (Voice.pausedInfo and Voice.pausedInfo.clip)
        or (Voice.last and Voice.last.clip)
    local story = clip and Voice.storyRuns[clip]
    if story then clip = story.clips[1] end
    local cuts = clip and Data() and Data()[clip] and Voice.Segments(clip)
    if not cuts then
        lines[#lines + 1] = "nahrávka " .. tostring(clip) .. ": bez úseků"
    else
        local path = SoundPath(clip, #cuts + 1)
        local ok, handle = PlaySoundFile(path, "Master")
        if handle then StopSound(handle) end
        lines[#lines + 1] = "nahrávka " .. clip .. ": " .. (#cuts + 1) .. " úseků, poslední " .. path
            .. (ok and " - klient ho pustí" or " - klient ho NEPUSTÍ")
    end
    if Voice.paused then lines[#lines + 1] = "pauza: pokračuje od " .. Voice.PausedAt() .. " s" end
    return lines
end

function SoundPath(clip, part)
    local dir = part and WowfCZ_VoiceSegmentDirs and WowfCZ_VoiceSegmentDirs[clip] or Data()[clip][3] or SOUND_DIR
    -- balíček s jinými soubory než .mp3 (OGG) zapíše příponu do WowfCZ_VoiceExt[složka]
    local ext = WowfCZ_VoiceExt and WowfCZ_VoiceExt[dir] or ".mp3"
    return dir .. clip .. (part and "_" .. part or "") .. ext
end

-- Zvuk jedné nahrávky od úseku s časem `from` (bez úseků celý soubor od začátku). onSegment(začátek v s) při
-- spuštění každého úseku (titulky se tak drží skutečného zvuku), onEnd() po dohrání; keepTime: časovat dál, i když
-- klient zvuk nepustí (nulová hlasitost). Vrací ok, handle prvního zvuku a skutečný začátek (s od začátku nahrávky).
function Voice.StartClipAudio(clip, from, onSegment, onEnd, keepTime)
    local length = math.max(.001, tonumber(Data()[clip][1]) or 0)
    local cuts = Voice.Segments(clip)
    local run = {}
    Voice.clipRun = run
    if Voice.clipTimer then Voice.clipTimer:Cancel(); Voice.clipTimer = nil end
    local function After(delay, fn)
        Voice.clipTimer = C_Timer.NewTimer(math.max(.001, delay), function()
            Voice.clipTimer = nil
            if Voice.clipRun == run then fn() end
        end)
    end
    local function Whole()
        local ok, handle = PlaySoundFile(SoundPath(clip), Channel())
        if onSegment then onSegment(0) end
        if onEnd and (ok or keepTime) then After(length, onEnd) end
        return ok, handle, 0
    end
    if not cuts then return Whole() end
    local first = 1
    while cuts[first] and cuts[first] <= (from or 0) + SEGMENT_LEAD do first = first + 1 end
    local function Start(i)
        local start, stop = cuts[i - 1] or 0, math.max(cuts[i] or length, cuts[i - 1] or 0)
        local ok, handle = PlaySoundFile(SoundPath(clip, i), Channel())
        if i > first and handle then table.insert(Voice.handles, handle) end
        if onSegment then onSegment(start) end
        -- chybějící úsek uprostřed jen mlčí, časování (titulky, konec) běží dál
        if cuts[i] then After(stop - start - SEGMENT_LEAD, function() Start(i + 1) end)
        elseif onEnd then After(stop - start, onEnd) end
        return ok, handle
    end
    local ok, handle = Start(first)
    if ok or keepTime then return ok, handle, cuts[first - 1] or 0 end
    -- úseky klient nenašel (balíček přidaný bez restartu hry…): celá nahrávka od začátku
    Voice.segmentFailures = (Voice.segmentFailures or 0) + 1
    Voice.lastSegmentFailure = SoundPath(clip, first)
    if not Voice.warnedSegments then
        Voice.warnedSegments = true
        Say("úsek nahrávky hra nepustila (" .. Voice.lastSegmentFailure .. "), hraje celá nahrávka od začátku. "
            .. "Nové soubory se načtou až po restartu hry; podrobnosti: /wowf useky")
    end
    if Voice.clipTimer then Voice.clipTimer:Cancel(); Voice.clipTimer = nil end
    run = {}
    Voice.clipRun = run
    return Whole()
end

-- Popis klipu pro okno a historii: quest, část, mluvčí, název, délka
local function Describe(clip, fromNpc, unit)
    local rec = Data()[clip]
    local story = Voice.storyRuns[clip]
    if story then
        return { clip = clip, part = story.part, length = rec[1], title = story.title,
                 text = story.text, who = "Kronika", npc = false }
    end
    local questID, part = Voice.Parse(clip)
    local title = questID and Voice.TitleFor and Voice.TitleFor(questID)
    local dialog = Voice.dialogInfo and Voice.dialogInfo[clip]
    if dialog then
        return { clip = clip, part = "dialog", length = rec[1] or 0, who = rec[2] ~= "" and rec[2] or nil,
                 title = dialog.title, text = dialog.text, npc = fromNpc and UnitExists("npc") or false }
    end
    local sayNpc = Voice.BaseClip(clip):match(SAY_CLIP)
    if sayNpc then  -- hláška NPC ve světě: jako pozdrav, do historie se nepočítá
        local who = (Voice.sayWho and Voice.sayWho[clip]) or (rec[2] ~= "" and rec[2]) or nil
        return { clip = clip, part = "say", length = rec[1] or 0, who = who, title = who or "Hláška NPC",
                 npc = false, greeting = true }
    end
    local book, page = (clip:gsub("^[mf]%-", "")):match(BOOK_CLIP)
    if book then  -- strana knihy: název a text dodá Books.lua (Voice.BookInfo)
        local extra = Voice.BookInfo and Voice.BookInfo(tonumber(book), tonumber(page)) or {}
        return { clip = clip, part = "book", length = rec[1] or 0, who = rec[2] ~= "" and rec[2] or nil,
                 title = extra.title or "Kniha", text = extra.text, npc = false }
    end
    local greeting = clip:match(GREET_CLIP)
    if greeting then  -- pozdrav NPC: nepatří k questu, do historie ani jako "poslední nahrávka" se nepočítá
        unit = unit or "npc"
        local who = UnitExists(unit) and UnitName(unit) or nil
        return { clip = clip, part = greeting, length = rec[1] or 0, who = who, title = who or "Pozdrav NPC",
                 npc = fromNpc and who ~= nil, greeting = true }
    end
    -- klip, který nepatří questu (kronika: úvod kapitoly "c12-intro", lokace "z1411-intro") - popis dodá jiný addon
    local extra = not questID and Voice.ClipInfo and Voice.ClipInfo(clip)
    if extra then
        return { clip = clip, part = extra.part, length = rec[1] or 0, who = rec[2] ~= "" and rec[2] or nil,
                 title = extra.title or clip, text = extra.text, npc = false }
    end
    return {
        clip = clip, questID = questID, part = part, length = rec[1] or 0,
        who = rec[2] ~= "" and rec[2] or nil,
        title = title or (questID and ("Quest #" .. questID)) or clip,
        npc = fromNpc and UnitExists("npc") and not UnitIsPlayer("npc") or false,
    }
end

function Voice.Info(clip)
    local data = Data()
    if clip and data and not data[clip] and Voice.RestoreStory then Voice.RestoreStory(clip) end
    return clip and data and data[clip] and Describe(clip, false) or nil
end

-- A chronicle is one queue item, but captions follow the original recording
-- currently playing, including its own text, timing key and audio start time.
function Voice.CaptionInfo(info)
    local run=info and Voice.storyRuns[info.clip]
    return (run and run.captionClip and Voice.Info(run.captionClip)) or info
end
function Voice.CaptionElapsed()
    local run=Voice.current and Voice.storyRuns[Voice.current]
    if run and run.captionStarted then return math.max(0,GetTime()-run.captionStarted) end
    return Voice.Elapsed()
end

local function Remember(info)
    local db = WowfCZ_DB
    if not db then return end
    db.voiceHistory = type(db.voiceHistory) == "table" and db.voiceHistory or {}
    local list = db.voiceHistory
    local book = Voice.BookID and Voice.BookID(info.clip)
    for i = #list, 1, -1 do
        if list[i].clip == info.clip or (book and Voice.BookID(list[i].clip) == book) then table.remove(list, i) end
    end
    table.insert(list, 1, { clip = info.clip, title = info.title, who = info.who, at = time() })
    while #list > HISTORY_SIZE do table.remove(list) end
end

function Voice.History()
    local list = type(DB().voiceHistory) == "table" and DB().voiceHistory or {}
    local data, out = Data() or {}, {}
    for _, h in ipairs(list) do
        if not data[h.clip] and Voice.RestoreStory then Voice.RestoreStory(h.clip, h.title) end
        if data[h.clip] and not Voice.IsNpcClip(h.clip) then out[#out + 1] = h end
    end
    return out
end

-- Ztišení živé promluvy (pozdrav, rozloučení, hláška ve světě) podle vzdálenosti mluvčího. Polohu NPC addon
-- nezjistí (UnitPosition jen pro skupinu), vzdálenost se proto odhadne z dosahu předmětů a interakce
-- (jako LibRangeCheck): do 5 yd plná hlasitost, pak plynule (stejně decibelů na yard) až na „Hlasitost na dálku“
-- ve 40 yd. Mluvčí bez jednotky (není v cíli, pod myší ani nemá jmenovku) a boj (dosah je v boji chráněný)
-- poměr nemění. Rozhovor v okně NPC, questy a vypravěč se neztišují.
local DISTANCE_TICK = 0.25
local DISTANCE_STEP = 0.15  -- největší změna poměru za krok, ať hlasitost neskáče
local DISTANCE_UNITS = { "target", "npc", "mouseover", "focus", "softinteract" }
local DISTANCE_FULL, DISTANCE_FAR = 5, 40  -- yd: plná hlasitost / „Hlasitost na dálku“
-- Zkoušky dosahu od nejbližší: { yd, předmět } nebo { yd, nil, CheckInteractDistance }; předměty jsou z Classicu
-- a hráč je mít nemusí (Voodoo Charm, Linen Bandage, Mistletoe, Scroll of Stamina, Zorbin's Ultra-Shrinker)
local RANGE_CHECKS = {
    { 5, 8149 }, { 10, nil, 3 }, { 15, 1251 }, { 20, 21519 }, { 28, nil, 4 }, { 30, 1180 }, { 35, 18904 },
}
local itemsRequested

function Voice.DistanceEnabled() return DB().voiceDistance ~= false end
function Voice.DistanceFar() return ClampVolume(DB().voiceDistanceFar, 0.1) end

local function UnitByGuid(guid)
    for _, u in ipairs(DISTANCE_UNITS) do
        if Guid(u) == guid then return u end
    end
    for i = 1, 40 do
        local u = "nameplate" .. i
        if Guid(u) == guid then return u end
    end
end

-- true / false, nil = nejde zjistit (předmět ještě není načtený, utajená hodnota…); starší API vrací 1 / 0
local function Answer(ok, v)
    if not ok or v == nil or (issecretvalue and issecretvalue(v)) then return nil end
    return v == true or v == 1
end

local function InRange(unit, check)
    if check[2] then
        local ItemInRange = (C_Item and C_Item.IsItemInRange) or IsItemInRange
        if not ItemInRange then return nil end
        return Answer(pcall(ItemInRange, check[2], unit))
    end
    if not CheckInteractDistance then return nil end
    return Answer(pcall(CheckInteractDistance, unit, check[3]))
end

-- Odhad vzdálenosti jednotky v yardech (horní mez pásma; DISTANCE_FAR = dál než všechny zkoušky), nil = neznámá
function Voice.UnitDistance(unit)
    if not unit or (InCombatLockdown and InCombatLockdown()) then return nil end
    if not itemsRequested then
        itemsRequested = true
        for _, check in ipairs(RANGE_CHECKS) do
            if check[2] and C_Item and C_Item.RequestLoadItemDataByID then
                pcall(C_Item.RequestLoadItemDataByID, check[2])
            elseif check[2] and GetItemInfo then
                pcall(GetItemInfo, check[2])
            end
        end
    end
    local known = false
    for _, check in ipairs(RANGE_CHECKS) do
        local near = InRange(unit, check)
        if near then return check[1] end
        known = known or near == false
    end
    return known and DISTANCE_FAR or nil
end

function Voice.DistanceFactor(yards)
    local t = math.max(0, math.min(1, (yards - DISTANCE_FULL) / (DISTANCE_FAR - DISTANCE_FULL)))
    return Voice.DistanceFar() ^ t
end

-- Poměr podle vzdálenosti mluvčího, nil = nejde zjistit
local function DistanceTarget(guid)
    if not Voice.DistanceEnabled() then return 1 end
    local yards = Voice.UnitDistance(UnitByGuid(guid))
    return yards and Voice.DistanceFactor(yards)
end

-- instant: první měření před spuštěním zvuku; jinak se poměr k cíli posouvá po krocích
function Voice.UpdateDistance(instant)
    local speech = Voice.npcSpeech
    if not speech or not speech.guid then return end
    local target = DistanceTarget(speech.guid)
    if not target then return end  -- neznámá vzdálenost: ponechat poslední odhad
    local current = speech.info.distance or 1
    local value = instant and target or current + math.max(-DISTANCE_STEP, math.min(DISTANCE_STEP, target - current))
    if math.abs(value - current) < 0.001 then return end
    speech.info.distance = value < 1 and value or nil
    if not instant then Voice.ApplySayVolume() end
end

-- Stav rozhovoru NPC (klip / hraje) pro tlačítko v okně rozhovoru (Voice.OnDialogChanged z Core.lua)
local function DialogChanged()
    if Voice.OnDialogChanged then Voice.OnDialogChanged() end
end

-- Živé promluvy nejsou položky přehrávače. Na společném kanálu je nestavíme
-- přes quest ani vypravěče: jinak by jejich poměr hlasitosti ztišil i hlavní čtení.
function Voice.StopNpcSpeech(reason)
    local speech = Voice.npcSpeech
    if not speech then return end
    Voice.npcSpeech = nil
    DialogChanged()
    if speech.timer then speech.timer:Cancel() end
    if speech.ticker then speech.ticker:Cancel() end
    if speech.handle then StopSound(speech.handle) end
    Voice.ApplySayVolume()
    if Voice.NarrationEnded then Voice.NarrationEnded(reason or "stopped", "npc") end
    Voice.DeferNarration()
    -- Voice.Play si frontu řídí samo: tady rozjetá by hrála přes jeho nahrávku a vyňatý klip by se ztratil
    if not Voice.current and not Voice.starting and #Voice.queue > 0 then Voice.PlayNext() end
    if reason == "completed" then
        Voice.PlayPendingSay()
    elseif reason ~= "interrupted" then
        wipe(Voice.pendingSays)
    end
    -- scénka skončí, až NPC chvíli mlčí (další replika okno prodlouží)
    if Voice.scene and not Voice.npcSpeech then Voice.ArmScene() end
end

-- Hlavní čtení, kterému živá promluva ustoupí. Pozastavená fronta hlášky nechá hrát, Resume je pak utne.
-- Během scénky (Voice.StartScene) hlavní čtení čeká a hlášky mají přednost.
function Voice.MainBusy()
    return not Voice.paused and not Voice.scene
        and (Voice.current ~= nil or Voice.HasQueuedQuest() or Voice.ChronicleGap())
end

-- Vypravěče kroniky nepřeruší nic, co přinese otevření NPC: pozdrav, rozloučení ani sám puštěný text
-- rozhovoru (gossip, uvítání v nabídce questů) se během čtení přeskočí, okno questu počká ve frontě za ním.
-- Platí i v krátké mezeře mezi dvěma jeho nahrávkami (Voice.ChronicleGap). Ustoupí jen textu rozhovoru,
-- který si hráč pustí sám (Přehrát, Voice.ToggleDialog): přeruší se jako při scénce (Voice.StartScene "talk")
-- a po promluvě pokračuje od rozehraného úseku - dřív než quest, který mezitím přišel.
function Voice.ChronicleYields()
    return not Voice.paused and not Voice.scene and (Voice.IsChronicleClip(Voice.current) or Voice.ChronicleGap())
end

-- Proč se živá promluva nepustila (jen pro diagnostiku /wowf npclog, chování nemění)
local function Refuse(reason)
    Voice.speechRefusal = reason
    return false
end

-- Co právě drží hlavní čtení (důvod odmítnuté hlášky v /wowf npclog)
local function BusyWith()
    if Voice.current then
        return (Voice.IsQuestClip(Voice.current) and "hraje quest " or Voice.IsChronicleClip(Voice.current)
            and "čte vypravěč kroniky " or "hraje ") .. Voice.current
    end
    if Voice.HasQueuedQuest() then return "quest čeká ve frontě" end
    if Voice.ChronicleGap() then return "pauza mezi nahrávkami kroniky" end
    return "hlavní čtení"
end

-- guid: mluvčí pro ztišení podle vzdálenosti, když ho nejde určit z unit (hláška ve světě, rozloučení)
-- explicit: text rozhovoru pustil hráč sám (Voice.ToggleDialog) - jen kvůli němu vypravěč kroniky ustoupí
function Voice.PlayNpcSpeech(clip, unit, fromNpc, guid, explicit, farewell)
    Voice.speechRefusal = nil
    local yields = explicit and Voice.MainBusy() and Voice.ChronicleYields()
    if not Voice.Enabled() then return Refuse("dabing vypnutý") end
    if Voice.MainBusy() and not yields then return Refuse(BusyWith()) end
    if Voice.introVolumeActive then return Refuse("běží úvodní video") end
    local data = Data()
    if not data or not data[clip] then return Refuse("nahrávka " .. tostring(clip) .. " v balíčku není") end
    local base = Voice.BaseClip(clip)
    local npcId = tonumber(base:match("^n(%d+)%-"))
    local greeting = base:match(GREET_CLIP)
    local speakerUnit = unit or (fromNpc and "npc" or nil)
    local mode = NpcVoiceMode(npcId or (speakerUnit and NpcID(speakerUnit)), speakerUnit)
    if mode == "off" or (greeting and mode == "greetings_off") then return Refuse("NPC má hlas vypnutý") end
    local info = Describe(clip, fromNpc, unit)
    local priority = info.part == "dialog" and 3 or (info.part == "say" and 1 or 2)
    local old = Voice.npcSpeech
    if old and old.info.clip == clip then return true end
    if old and (old.priority > priority or priority == 1) then return Refuse("mluví jiné NPC (" .. old.info.clip .. ")") end
    -- hlášky okolo (say) vypravěče nepřeruší, ani nenatahují rozhovor, kvůli kterému ustoupil
    if priority == 1 and Voice.scene and Voice.scene.kind == "talk" then return Refuse("rozhovor s NPC") end
    -- pozdrav, rozloučení (2) ani hláška okolo (1) vypravěče nepřeruší - jen výslovně puštěný text rozhovoru (3)
    if yields and (priority < 3 or not Voice.StartScene("talk")) then return Refuse(BusyWith()) end
    Voice.StopNpcSpeech("interrupted")
    local dir = data[clip][3] or SOUND_DIR
    local ext = WowfCZ_VoiceExt and WowfCZ_VoiceExt[dir] or ".mp3"
    local speech = { info = info, priority = priority }
    Voice.npcSpeech = speech
    if info.greeting then
        speech.guid = guid or (unit and Guid(unit)) or (info.part ~= "say" and Guid("npc")) or nil
        if speech.guid then Voice.UpdateDistance(true) end
    end
    Voice.ApplySayVolume()
    local ok, handle = PlaySoundFile(dir .. clip .. ext, Channel())
    if not ok then
        Voice.StopNpcSpeech("failed")
        return Refuse("hra soubor " .. clip .. ext .. " nepřehrála")
    end
    speech.handle = handle
    DialogChanged()
    -- Po zavření okna již jednotka "npc" neexistuje. Pozdrav sdílí více NPC,
    -- takže z názvu klipu nelze pro hlášení chyby určit, kdo se loučil.
    info.npcId = farewell and farewell.id or NpcID(unit) or npcId
    if farewell and farewell.name then info.who, info.title = farewell.name, farewell.name end
    Voice.DeferNarration()
    if Voice.NarrationStarted then Voice.NarrationStarted(info, "npc") end
    speech.timer = C_Timer.NewTimer((info.length or 0) + 0.3, function()
        if Voice.npcSpeech == speech then Voice.StopNpcSpeech("completed") end
    end)
    if speech.guid and C_Timer.NewTicker then
        speech.ticker = C_Timer.NewTicker(DISTANCE_TICK, function() Voice.UpdateDistance() end)
    end
    return true
end

-- Živou promluvu znovu od začátku (klient ji při nulové hlasitosti mohl zahodit).
function Voice.RestartNpcSpeech()
    local speech = Voice.npcSpeech
    local data = Data()
    if not speech or not data or not data[speech.info.clip] then return false end
    local clip = speech.info.clip
    local dir = data[clip][3] or SOUND_DIR
    local ext = WowfCZ_VoiceExt and WowfCZ_VoiceExt[dir] or ".mp3"
    if speech.handle then StopSound(speech.handle) end
    local ok, handle = PlaySoundFile(dir .. clip .. ext, Channel())
    if not ok then
        Voice.StopNpcSpeech("failed")
        return false
    end
    speech.handle = handle
    if speech.timer then speech.timer:Cancel() end
    speech.timer = C_Timer.NewTimer((speech.info.length or 0) + 0.3, function()
        if Voice.npcSpeech == speech then Voice.StopNpcSpeech("completed") end
    end)
    return true
end

-- Nepovedené Play po utnuté živé promluvě: frontu, kterou StopNpcSpeech nerozjel, pustit až po volajícím
-- (PlayNext po neúspěchu sám zkouší další klip)
local function ResumeQueue()
    C_Timer.After(0, function()
        if not Voice.current and not Voice.paused and not Voice.npcSpeech then Voice.PlayNext() end
    end)
end

-- force = pustit od začátku i klip, který právě hraje (tlačítko Znovu, historie)
-- unit = kdo zdraví, když to není NPC z otevřeného okna (pozdrav při kliknutí)
function Voice.Play(clip, force, fromNpc, unit)
    local data = Data()
    if MutedQuestClip(clip) then return false end
    if clip and data and not data[clip] and Voice.RestoreStory then Voice.RestoreStory(clip) end
    if not clip or not data or not data[clip] then return false end
    if Voice.IsNpcClip(clip) then return Voice.PlayNpcSpeech(clip, unit, fromNpc) end
    if Voice.paused then
        Voice.Enqueue(clip)
        return Voice.Enabled()
    end
    -- Dabing questu (otevřené okno) vypravěče kroniky nepřeruší - ani toho, kterého zrovna přerušilo NPC:
    -- počká ve frontě hned za ním. Výslovné „Přehrát“ u questu (force) přeruší jako dřív.
    if not force and Voice.IsQuestClip(clip) and (Voice.IsChronicleClip(Voice.current) or Voice.ResumingChronicle()) then
        Voice.Enqueue(clip, true)
        return Voice.Enabled()
    end
    -- Hráč si sám pustil čtení (otevřel quest, kliknul): scénka končí, přerušené čtení čeká ve frontě.
    if Voice.scene then Voice.EndScene(true) end
    -- I ruční čtení kroniky počká, pokud právě mluví nebo čeká quest - kromě rozehrané, ta pokračuje první.
    if not Voice.queueManualOrder and Voice.IsChronicleClip(clip) and not (Voice.pausedInfo and Voice.pausedInfo.clip == clip)
        and clip ~= Voice.resumeFirst and (Voice.IsQuestClip(Voice.current) or Voice.HasQueuedQuest()) then
        return Voice.QueueNarration(clip)
    end
    if clip == Voice.current and not force then
        -- událost + háček ve stejném okamžiku, nebo stejný quest otevřený znovu: nechat dohrát
        return true
    end
    local interrupted = Voice.IsQuestClip(clip)
        and (Voice.IsChronicleClip(Voice.current) or Voice.IsBookClip(Voice.current)) and Voice.current
    local rest, interruptedFrom
    if interrupted then
        rest = Voice.StoryRest(interrupted)
        local run = Voice.storyRuns[interrupted]
        interruptedFrom = Voice.SegmentStart(run and run.captionClip or interrupted,
            run and Voice.CaptionElapsed() or Voice.Elapsed())
    end
    StopSounds()
    local resume = Voice.npcSpeech ~= nil and #Voice.queue > 0
    Voice.starting = true
    Voice.StopNpcSpeech("interrupted")
    Voice.starting = nil
    Voice.CancelQueueTimer()
    if interrupted then
        Voice.Enqueue(rest)
        Voice.queuedFrom[rest] = interruptedFrom
        -- kronika přerušená výslovným questem pokračuje hned po něm, před dalšími questy ve frontě
        if Voice.IsChronicleClip(rest) then Voice.resumeFirst = rest end
        -- Přerušené čtení pokračuje před kronikou, která čekala za ním (jinak by po questu začal
        -- úvod dalšího místa a rozehraný by zůstal ve frontě).
        local pos = Voice.QueuePos(rest)
        local story = Voice.IsChronicleClip(rest)
        for i = 1, (pos or 1) - 1 do
            local queued = Voice.queue[i]
            if not Voice.IsQuestClip(queued) and (not story or Voice.IsChronicleClip(queued)) then
                table.insert(Voice.queue, i, table.remove(Voice.queue, pos))
                break
            end
        end
    end
    if Voice.IsQuestClip(clip) then Voice.DeferNarration() end
    Voice.Unqueue(clip, true)
    if not Voice.Enabled() then
        Notify()
        return false
    end
    local info = Describe(clip, fromNpc, unit)
    Voice.volumePreview = info
    Voice.ApplySayVolume() -- poměr nastavit ještě před prvním zvukovým vzorkem
    Voice.volumePreview = nil
    -- Nulový poměr zachová časování, titulky i postup fronty, i když klient zvuk zahodí.
    local muted = Voice.ContentVolume(Voice.VolumeKind(info)) == 0
    local from = Voice.resumeFrom or 0  -- pokračování po pauze (Resume): od rozehraného úseku
    Voice.resumeFrom = nil
    local willPlay, handle, at
    if Voice.storyRuns[clip] then
        willPlay, handle, at = Voice.StartStoryAudio(clip, from)
    else
        willPlay, handle, at = Voice.StartClipAudio(clip, from, function(start)
            if Voice.current == clip then Voice.started = GetTime() - start end
        end, nil, muted)
    end
    at = at or 0
    if not willPlay and muted then willPlay = true end
    if not willPlay then
        if resume then ResumeQueue() end
        -- Nulová hlasitost může zabránit spuštění; nehlásit chybějící soubor.
        -- Uchovat pokus pro zesílení a nechat dostupné ovládání přehrávače.
        if ReadCVar and (tonumber(ReadCVar(Voice.VolumeCVar())) == 0
            or tonumber(ReadCVar("Sound_MasterVolume")) == 0) then
            Voice.mutedPlayback = { clip = clip, fromNpc = fromNpc, unit = unit }
            local info = Describe(clip, fromNpc, unit)
            if not info.greeting then
                Voice.last = info
                if Voice.ShowPlayer and DB().voicePlayer ~= false then Voice.ShowPlayer() end
            end
            Notify()
            return false
        end
        if not Voice.warned[clip] then
            Voice.warned[clip] = true
            Say("nahrávku " .. clip .. " hra nenašla – nové nahrávky se načtou až po restartu hry (ne jen /reload).")
        end
        Notify()
        return false
    end
    if handle then table.insert(Voice.handles, handle) end
    Voice.current, Voice.started = clip, GetTime() - at
    Voice.pausedInfo, Voice.pausedFrom = nil, nil
    info.npcId = (fromNpc or unit) and NpcID(unit) or nil
    Voice.now = info
    if not info.greeting then
        Voice.last = info
        Remember(info)
    end
    Voice.timer = C_Timer.NewTimer(math.max(0, info.length - at) + 0.3, function()
        if Voice.current ~= clip then return end
        Voice.current, Voice.now = nil, nil
        if not Voice.storyRuns[clip] and Voice.ChronicleClipFinished then Voice.ChronicleClipFinished(clip) end
        if Voice.IsQuestClip(clip) then Voice.DeferNarration() end
        if Voice.NarrationEnded then Voice.NarrationEnded("completed") end
        if Voice.BookFinished and Voice.BookFinished(clip) then
            if Voice.PlayNext() then return end
        end
        if #Voice.queue == 0 then
            Voice.queueManualOrder=nil
            Notify()
            return
        end
        -- další z fronty po krátké pauze; Play (NPC, Znovu), Next i Stop čekání zruší přes Voice.timer
        -- Po nahrávce kroniky, za kterou jde další, vypravěč dál čte (Voice.ChronicleGap).
        local nextClip = Voice.queue[Voice.NextIndex()]
        Voice.chronicleGap = Voice.IsChronicleClip(clip) and Voice.IsChronicleClip(nextClip) and nextClip or nil
        Notify()
        Voice.timer = C_Timer.NewTimer(QUEUE_GAP, function()
            if not Voice.current and not Voice.PlayNext() then Notify() end
        end)
    end)
    if Voice.NarrationStarted then Voice.NarrationStarted(info) end
    Notify()
    return true
end

----------------------------------------------------------------------
-- Fronta
----------------------------------------------------------------------

function Voice.Unqueue(clip, keepBook)
    if clip then Voice.queuedFrom[clip] = nil end
    if not keepBook and Voice.CancelBook then Voice.CancelBook(clip) end
    if Voice.mutedPlayback and Voice.mutedPlayback.clip == clip then Voice.mutedPlayback = nil end
    for i = #Voice.queue, 1, -1 do
        if Voice.queue[i] == clip then table.remove(Voice.queue, i) end
    end
end

function Voice.IsQuestClip(clip, questID, requestedPart)
    local id, part = Voice.Parse(clip)
    return id ~= nil and (not questID or id == questID) and (not requestedPart or part == requestedPart)
        and (part == "accept" or part == "progress" or part == "complete")
end

function Voice.IsChronicleClip(clip)
    if not clip then return false end
    if clip:sub(1,3) == "kr:" then return true end
    local base = Voice.BaseClip(clip)
    return base:match("^%d+%-summary$") ~= nil or base:match("^[cza]%d+%-%a+$") ~= nil
end

function Voice.IsNpcClip(clip)
    if not clip then return false end
    local base = Voice.BaseClip(clip)
    return base:match(GREET_CLIP) ~= nil or base:match(SAY_CLIP) ~= nil
        or base:match("^n%d+%-greeting$") ~= nil or base:match("^n%d+%-gossip%d*$") ~= nil
end

function Voice.HasQueuedQuest()
    for _, clip in ipairs(Voice.queue) do if Voice.IsQuestClip(clip) then return true end end
    return false
end

-- Kronika přerušená NPC (scénka) nebo výslovným questem čeká ve frontě, aby pokračovala jako první
-- (Voice.resumeFirst; PlayNext ji vezme před questy)
function Voice.ResumingChronicle()
    return Voice.resumeFirst ~= nil and Voice.QueuePos(Voice.resumeFirst) ~= nil
end

function Voice.CancelQueueTimer()
    if Voice.queueTimer then Voice.queueTimer:Cancel(); Voice.queueTimer = nil end
end

-- Kronika nastaví Voice.narrationDelay podle volby „Prodleva před čtením“.
local function NarrationDelay() return tonumber(Voice.narrationDelay) or NARRATION_DELAY end

function Voice.DeferNarration()
    Voice.narrationReadyAt = GetTime() + NarrationDelay()
    Voice.CancelQueueTimer()
end

local function Priority(clip)
    return Voice.IsQuestClip(clip) and 3 or (Voice.IsChronicleClip(clip) and 1 or 2)
end

-- Pořadí ve frontě, kterou nahrávku PlayNext pustí jako další (nevyjme ji); nil = prázdná fronta.
-- Frontu mohou rozšířit i starší integrace přímým table.insert.
function Voice.NextIndex()
    if #Voice.queue == 0 then return nil end
    if Voice.queueManualOrder then return 1 end
    -- rozehraná kronika (přerušená NPC nebo výslovným questem) pokračuje před questy
    local resume = Voice.resumeFirst and Voice.QueuePos(Voice.resumeFirst)
    if resume then return resume end
    local best = 1
    for i = 2, #Voice.queue do
        if Priority(Voice.queue[i]) > Priority(Voice.queue[best]) then best = i end
    end
    return best
end

-- Krátká mezera (QUEUE_GAP) mezi dvěma nahrávkami vypravěče kroniky, např. shrnutí questu a závěr kapitoly:
-- vypravěč pořád čte, jen se nadechne. Pozdrav, rozloučení ani text rozhovoru ji nevyužijí - jinak by
-- další část odložily o celou prodlevu před čtením (Voice.DeferNarration).
function Voice.ChronicleGap()
    local clip = Voice.chronicleGap
    return clip ~= nil and not Voice.current and not Voice.paused and Voice.queue[Voice.NextIndex() or 0] == clip
end

-- Preserve each distinct part, including parts of the same quest. Repeated
-- events for an already queued recording must not move it to the back.
function Voice.Enqueue(clip, waitForCurrent)
    if not clip or clip == Voice.current or not Voice.Enabled() or Voice.IsNpcClip(clip) then return end
    if Voice.pausedInfo and Voice.pausedInfo.clip == clip then return end
    if Voice.QueuePos(clip) then return end
    Voice.queueManualOrder=nil -- new incoming content restores the normal quest priority
    local wasWaiting = Voice.queueTimer ~= nil or Voice.npcSpeech ~= nil
    local hadNarration = Voice.IsChronicleClip(Voice.current)
    for _, queued in ipairs(Voice.queue) do
        if Voice.IsChronicleClip(queued) then hadNarration = true; break end
    end
    local pos = #Voice.queue + 1
    for i, queued in ipairs(Voice.queue) do
        if Priority(clip) > Priority(queued) then pos = i; break end
    end
    table.insert(Voice.queue, pos, clip)
    if Voice.IsQuestClip(clip) then
        Voice.DeferNarration()
    elseif Voice.IsChronicleClip(clip) and (not hadNarration or not Voice.narrationReadyAt) then
        Voice.DeferNarration()
    end
    Notify()
    -- hrající vypravěč kroniky se nepřerušuje (Voice.ChronicleYields): quest jde ve frontě hned za něj
    if Voice.IsQuestClip(clip) and not waitForCurrent and wasWaiting and not Voice.current then
        Voice.PlayNext()
    end
end

function Voice.QueueNarration(clip)
    if not clip or not Data() or not Data()[clip] or not Voice.Enabled() then return false end
    if clip == Voice.current or Voice.QueuePos(clip) then return true end
    Voice.Enqueue(clip)
    if not Voice.current then Voice.PlayNext() end
    return true
end

-- Pustit první z fronty; false, když je fronta prázdná.
-- Okno questu, který přišel na řadu, může být pořád otevřené -> chová se jako puštěný u NPC.
function Voice.PlayNext()
    if Voice.paused then return false end
    Voice.chronicleGap = nil
    if Voice.scene then return true end -- čeká, až NPC domluví (Voice.EndScene frontu rozjede)
    Voice.CancelQueueTimer()
    while #Voice.queue > 0 do
        local best = Voice.NextIndex()
        if best ~= 1 then table.insert(Voice.queue, 1, table.remove(Voice.queue, best)) end
        if not Voice.queueManualOrder and Voice.IsChronicleClip(Voice.queue[1]) and Voice.queue[1]:sub(1,3) ~= "kr:"
            and Voice.queue[1] ~= Voice.resumeFirst then
            local wait = (Voice.narrationReadyAt or (GetTime() + NarrationDelay())) - GetTime()
            Voice.narrationReadyAt = Voice.narrationReadyAt or (GetTime() + NarrationDelay())
            if Voice.npcSpeech then wait = math.max(wait, 0.5) end
            if wait > 0 then
                Voice.queueTimer = C_Timer.NewTimer(wait, function()
                    Voice.queueTimer = nil
                    if not Voice.current then Voice.PlayNext() end
                end)
                return true -- čeká; nahrávka není z fronty vyjmuta
            end
        end
        local clip = table.remove(Voice.queue, 1)
        Voice.resumeFrom = Voice.queuedFrom[clip]
        Voice.queuedFrom[clip] = nil
        local played = Voice.Play(clip, true, clip == Voice.lastClip or clip == Voice.dialogClip)
        Voice.resumeFrom = nil
        if clip == Voice.resumeFirst then Voice.resumeFirst = nil end
        if played then return true end
        if Voice.CancelBook then Voice.CancelBook(clip) end
    end
    Voice.narrationReadyAt = nil
    Voice.queueManualOrder=nil
    return false
end

-- Přeskočit: aktuální utnout a pokračovat frontou
function Voice.Next()
    if Voice.scene then Voice.EndScene(true) end
    if Voice.CancelBook then Voice.CancelBook(Voice.current or (Voice.pausedInfo and Voice.pausedInfo.clip)) end
    Voice.paused, Voice.pausedInfo = false, nil
    StopSounds("skipped")
    if not Voice.PlayNext() then Notify() end
end

function Voice.QueuePos(clip)
    for i, queued in ipairs(Voice.queue) do
        if queued == clip then return i end
    end
    return nil
end

-- Explicit selection jumps to that queued item and keeps only the visible
-- suffix. It must not reinsert the interrupted track or defer a selected chronicle.
function Voice.PlayFromQueue(clip)
    local index=Voice.QueuePos(clip)
    if not index or not Voice.Enabled() or not Voice.Info(clip) or Voice.IsNpcClip(clip) then return false end
    local old=Voice.current or (Voice.pausedInfo and Voice.pausedInfo.clip)
    if Voice.CancelBook and Voice.BookID(old)~=Voice.BookID(clip) then Voice.CancelBook(old) end
    Voice.paused,Voice.pausedInfo=false,nil
    StopSounds("skipped")
    Voice.starting=true
    Voice.StopNpcSpeech("interrupted")
    Voice.starting=nil
    wipe(Voice.pendingSays); Voice.CancelQueueTimer()
    for i=1,index do
        local removed=table.remove(Voice.queue,1)
        Voice.queuedFrom[removed]=nil
        if removed~=clip and Voice.CancelBook then Voice.CancelBook(removed) end
    end
    Voice.queueManualOrder=true
    Voice.narrationReadyAt=GetTime()
    local played=Voice.Play(clip,true,false)
    if not played then Voice.PlayNext() end
    Notify()
    return played
end

function Voice.RemoveQueued(clip)
    if not Voice.QueuePos(clip) then return false end
    Voice.Unqueue(clip)
    if #Voice.queue==0 then
        Voice.queueManualOrder=nil; Voice.narrationReadyAt=nil; Voice.CancelQueueTimer()
    elseif Voice.queueTimer and not Voice.current and not Voice.paused then
        Voice.CancelQueueTimer(); Voice.PlayNext()
    end
    Notify()
    return true
end

-- Zařadit na konec fronty (podle priority), nic nepřerušit; když nic nehraje, začne hned
local function QueueClip(clip)
    local idle = not Voice.current and not Voice.npcSpeech and not Voice.pausedInfo
    for _,queued in ipairs(Voice.queue) do if queued ~= clip then idle = false; break end end
    if clip ~= Voice.current and not Voice.QueuePos(clip) then Voice.Enqueue(clip, true) end
    if idle and Voice.IsChronicleClip(clip) then
        Voice.paused = false
        Voice.narrationReadyAt = GetTime()
    end
    if not Voice.current then Voice.PlayNext() end
    return true
end
Voice.QueueClip = QueueClip -- tlačítka Přehrát (přehrávač, DialogueUI)

-- Přehrát quest (příkaz): zadaná část, jinak první, která má nahrávku; zařadí se do fronty
function Voice.PlayQuest(questID, part)
    local clip = part and Voice.ClipForPart(questID, part) or Voice.FirstClip(questID)
    if not clip or not Voice.Enabled() then return false end
    if Voice.ShowPlayer then Voice.ShowPlayer() end
    return QueueClip(clip)
end

-- Ruční přidání z deníku zachová pořadí i právě přehrávaný quest.
function Voice.QueueQuest(questID, part)
    local clip = Voice.FirstClip(questID, part)
    if not clip or not Voice.Enabled() then return false end
    QueueClip(clip)
    if Voice.ShowPlayer then Voice.ShowPlayer() end
    return true
end

-- Stav questu pro tlačítka dabingu (sledovač, deník): "playing" | "paused" | "queued" + pořadí | nil
function Voice.QuestState(questID, part)
    if not questID then return nil end
    if Voice.IsQuestClip(Voice.current, questID, part) then return "playing" end
    local paused = Voice.paused and Voice.pausedInfo and Voice.pausedInfo.clip
    if Voice.IsQuestClip(paused, questID, part) then return "paused" end
    for i, clip in ipairs(Voice.queue) do
        if Voice.IsQuestClip(clip, questID, part) then return "queued", i end
    end
    return nil
end

-- Pustit quest hned (tlačítko u questu): přeruší, co hraje, zbytek fronty počká na něj.
-- Pozastavený přehrávač by klip jen zařadil, proto se pauza zruší jako při výběru ze seznamu.
function Voice.PlayQuestNow(questID, part)
    local clip = Voice.FirstClip(questID, part)
    if not clip or not Voice.Enabled() then return false end
    for _, queued in ipairs(Voice.queue) do
        -- už zařazená část téhož questu (průběh, odevzdání) má přednost před první nahrávkou
        if Voice.IsQuestClip(queued, questID, part) then clip = queued; break end
    end
    if Voice.paused then Voice.paused, Voice.pausedInfo = false, nil end
    if Voice.ShowPlayer then Voice.ShowPlayer() end
    return Voice.Play(clip, true, false)
end

-- Zastavit quest (tlačítko u questu, který mluví): jen tenhle, fronta pokračuje dál.
-- Zařazený quest z fronty vyřadí.
function Voice.StopQuest(questID, part)
    local state = Voice.QuestState(questID, part)
    if state == "playing" then
        Voice.Next()
        return true
    elseif state == "paused" then
        Voice.pausedInfo = nil
        Notify()
        return true
    elseif state == "queued" then
        for i = #Voice.queue, 1, -1 do
            local clip = Voice.queue[i]
            if Voice.IsQuestClip(clip, questID, part) then Voice.RemoveQueued(clip) end
        end
        return true
    end
    return false
end

-- Ruční přehrání (kronika, deník): zařadit na konec fronty, nic nepřerušit.
-- Když nic nehraje ani nečeká, první nahrávka začne hned.
function Voice.QueueClips(clips)
    local data = Data()
    if not data or not Voice.Enabled() then return false end
    local added = false
    local requested = {}
    for _,clip in ipairs(clips or {}) do if data[clip] then requested[clip] = true end end
    local idle = not Voice.current and not Voice.npcSpeech and not Voice.pausedInfo
    for _,queued in ipairs(Voice.queue) do if not requested[queued] then idle = false; break end end
    for _, clip in ipairs(clips or {}) do
        if data[clip] then
            added = true
            if clip ~= Voice.current and not Voice.QueuePos(clip) then
                Voice.Enqueue(clip, true)
            end
        end
    end
    if added and idle then
        Voice.paused = false
        Voice.narrationReadyAt = GetTime()
        Voice.PlayNext()
    end
    if added and Voice.ShowPlayer then Voice.ShowPlayer() end
    return added
end

-- A manually selected chronicle is one logical track. Its original audio files
-- are scheduled consecutively inside Play, never exposed as separate queue rows.
-- Encoding source IDs in the key also makes saved history replayable after reload.
function Voice.RestoreStory(key, title, part)
    if type(key) ~= "string" or key:sub(1,3) ~= "kr:" or not Data() then return false end
    if Voice.storyRuns[key] then return true end
    local clips, texts, length = {}, {}, 0
    local first
    for clip in key:sub(4):gmatch("[^|]+") do
        local rec = Data()[clip]
        if rec and clip:sub(1,3) ~= "kr:" and not MutedQuestClip(clip) then
            clips[#clips+1] = clip
            length = length + math.max(.001, tonumber(rec[1]) or 0)
            local info = Voice.Info(clip)
            first = first or info
            local text = info and info.text
            if not text and info and info.questID and Voice.TextFor then text = Voice.TextFor(info.questID, info.part) end
            if text and text ~= "" then texts[#texts+1] = text end
        end
    end
    if #clips == 0 then return false end
    Voice.storyRuns[key] = { clips = clips, title = title or (first and first.title) or "Kronika",
        part = part or (first and first.questID and "summary" or first and first.part == "zone" and "zone" or "chapter"),
        text = table.concat(texts,"\n\n") }
    Data()[key] = { length, "Kronika" }
    return true
end

-- Přerušená kronika z víc nahrávek pokračuje od nahrávky, která hrála (legenda od rozehrané části), ne od první:
-- vrátí klíč stopy se zbývajícími nahrávkami (jiný klip nebo ještě nezačatá stopa vrátí beze změny).
function Voice.StoryRest(key)
    local run = key and Voice.storyRuns[key]
    if not run or (run.index or 1) <= 1 then return key end
    local rest = {}
    for i = run.index, #run.clips do rest[#rest + 1] = run.clips[i] end
    local restKey = "kr:" .. table.concat(rest, "|")
    return Voice.RestoreStory(restKey, run.title, run.part) and restKey or key
end

-- from = s od začátku první nahrávky stopy (pokračování po pauze od rozehraného úseku)
function Voice.StartStoryAudio(key, from)
    local run = Voice.storyRuns[key]
    if not run then return false end
    local muted = Voice.ContentVolume(run.part == "zone" and "zones" or "chronicle") == 0
    local function Start(index, offset)
        local clip = run.clips[index]
        local rec = clip and Data()[clip]
        if not rec then return false end
        local before = 0  -- délka předchozích nahrávek stopy: Elapsed běží přes celou stopu
        for i = 1, index - 1 do before = before + math.max(.001, tonumber(Data()[run.clips[i]][1]) or 0) end
        local ok, handle, at = Voice.StartClipAudio(clip, offset, function(start)
            run.captionClip, run.captionStarted = clip, GetTime() - start
            if Voice.current == key then Voice.started = GetTime() - before - start end
        end, function()
            if Voice.current ~= key then return end
            -- Start audio before refreshing unread badges/UI, so bookkeeping
            -- cannot introduce a gap between consecutive source recordings.
            local nextStarted = true
            if run.clips[index+1] then nextStarted = Start(index+1) end
            if Voice.ChronicleClipFinished then Voice.ChronicleClipFinished(clip) end
            if not nextStarted then
                Say("nahrávku " .. run.clips[index+1] .. " se nepodařilo přehrát.")
                Voice.Next()
            end
        end, muted)
        if not ok and not muted then return false end
        run.index=index
        if index > 1 and handle then table.insert(Voice.handles,handle) end
        return true, handle, at
    end
    return Start(1, from)
end

function Voice.QueueChronicle(clips, title)
    if not Data() or not Voice.Enabled() then return false end
    local available, seen = {}, {}
    for _,clip in ipairs(clips or {}) do
        if type(clip)=="string" and clip:sub(1,3)~="kr:" and Data()[clip] and not seen[clip] then
            available[#available+1] = clip; seen[clip] = true
        end
    end
    if #available == 0 then return false end
    local key = "kr:" .. table.concat(available,"|")
    if not Voice.RestoreStory(key,title) then return false end
    -- Adopt matching automatic entries rather than narrating the same text twice.
    for i=#Voice.queue,1,-1 do
        if seen[Voice.queue[i]] then Voice.Unqueue(Voice.queue[i]) end
    end
    return Voice.QueueClips({key})
end

-- Znovu: hrající nahrávku pustit od začátku, jinak poslední zařadit do fronty
function Voice.Replay()
    if Voice.paused then return Voice.Resume() end
    local clip = (Voice.last and Voice.last.clip) or (Voice.History()[1] or {}).clip
    if not clip or not Data() or not Data()[clip] or not Voice.Enabled() then return false end
    if Voice.IsBookClip(clip) then
        local id, page = Voice.BookID(clip)
        return Voice.ReadBook(id, page, true)
    end
    if clip == Voice.current then return Voice.Play(clip, true) end
    return QueueClip(clip)
end

-- Quest přeskočí pozdrav i text dialogu, včetně nahrávek čekajících ve frontě.
-- keepDialog: nabídka NPC přeskočí jen pozdrav, text dialogu ponechá.
local function SkipNpcIntro(keepDialog)
    local function intro(clip)
        return clip and (clip:match(GREET_CLIP) or (not keepDialog and Voice.dialogInfo and Voice.dialogInfo[clip]))
    end
    -- Frontu vyčistit dřív, než StopNpcSpeech rozjede další klip - jinak by zazněl vyřazený pozdrav.
    for i = #Voice.queue, 1, -1 do
        if intro(Voice.queue[i]) then table.remove(Voice.queue, i) end
    end
    if Voice.npcSpeech and not (keepDialog and Voice.npcSpeech.info.part == "dialog") then
        Voice.StopNpcSpeech("interrupted")
    end
    if not keepDialog then Voice.dialogClip = nil end
    if intro(Voice.current) then StopSounds() end
end

-- Keep the close callback tied to the actual panel instance, so continuing
-- from progress to rewards cannot later cancel that progress recording.
local questDialog, closedQuestDialog

-- Automatic quest parts share FIFO order, including progress -> completion.
function Voice.OnQuestEvent(event, questID, attempt, request)
    if not attempt then
        Voice.bodyRequest = (Voice.bodyRequest or 0) + 1; request = Voice.bodyRequest
        local previous = questDialog or closedQuestDialog
        if previous and previous.questID == questID and previous.part == "progress" and CLIP[event] == "complete" then
            previous.continued = true
        end
        questDialog = { questID = questID, part = CLIP[event] }
        Voice.lastClip = nil
    end
    if NpcVoiceMode(NpcID(), "npc") == "off" then
        if questDialog then questDialog.resolved = true end
        Notify()
        return
    end
    Voice.DeferNarration()
    SkipNpcIntro()
    local clip, loading = Voice.ClipFor(questID, event)
    if loading and (attempt or 0) < MODEL_RETRIES then
        local guid = Guid("npc")
        local dialog = questDialog
        C_Timer.After(0.15, function()
            if request == Voice.bodyRequest and Guid("npc") == guid and not dialog.resolved then
                Voice.OnQuestEvent(event, questID, (attempt or 0) + 1, request)
            end
        end)
        return
    elseif loading then
        clip = Voice.ClipForPart(questID, CLIP[event], true)
    end
    Voice.lastClip = clip
    if questDialog then questDialog.clip, questDialog.resolved = clip, true end
    local npc = clip and NpcID()
    if npc then  -- čte quest česky: anglický pozdrav se u něj příště ztlumí i bez balíčku pozdravů
        Talkers()[npc] = true
        Voice.ApplyGreetingMute("npc")
    end
    -- Jen zapamatovat NPC pro rozloučení, quest má přednost i bez vlastní nahrávky.
    Voice.Greet("greet", nil, true)
    -- znovu otevřený quest se po zavření zase ztlumí. Navazující quest ale přijde dřív, než se rozhodne
    -- o zavření toho právě odevzdaného - jeho značka musí vydržet, jinak by ho další quest utnul.
    if questID and questID ~= Voice.Parse(Voice.closedClip) then Voice.handled[questID] = nil end
    -- NPC hned nabídl další quest po zavřeném okně s odměnou: ten předchozí byl odevzdaný, ať dočte
    -- (i když háček kliknutí nezachytil a QUEST_TURNED_IN od serveru ještě nepřišlo)
    local closedQuest, closedPart = Voice.Parse(Voice.closedClip)
    if closedQuest and closedQuest ~= questID and closedPart == "complete" then Voice.handled[closedQuest] = true end
    if clip and Voice.AutoPlay() then
        -- Even another part of the current quest waits; duplicate events keep
        -- the original position. Also preserve order during the queue gap.
        if Voice.IsQuestClip(Voice.current) or Voice.HasQueuedQuest() then
            if not Voice.QueuePos(clip) then Voice.Enqueue(clip) end
        else
            Voice.Play(clip, false, true)
        end
    elseif not Voice.current and #Voice.queue > 0 then
        Voice.PlayNext()
    end
    Notify()
end

-- Přijetí / odevzdání questu: okno se zavře, ale nahrávka (i fronta) má dohrát.
-- Klient může QUEST_FINISHED poslat ještě uvnitř AcceptQuest() - tedy dřív, než proběhne háček
-- hooksecurefunc. Proto se značí už při kliknutí (PreClick) a o ztlumení se rozhoduje až o chvíli později.
local function Handled()
    local clip = Voice.lastClip or Voice.closedClip
    local dialog = questDialog or closedQuestDialog
    local questID = dialog and dialog.questID or Voice.Parse(clip)
    if questID then Voice.handled[questID] = true end
end
Voice.MarkHandled = Handled -- pro okna jiných addonů (DialogueUI), která AcceptQuest volají mimo háček
if AcceptQuest then hooksecurefunc("AcceptQuest", Handled) end
if GetQuestReward then hooksecurefunc("GetQuestReward", Handled) end
-- The server can take longer than the close grace period to send rewards.
-- Record the user's Continue action immediately, before QUEST_FINISHED.
local function Continued()
    local dialog = questDialog or closedQuestDialog
    if dialog and dialog.part == "progress" then dialog.continued = true end
end
if CompleteQuest then hooksecurefunc("CompleteQuest", Continued) end
if QuestFrameCompleteButton and QuestFrameCompleteButton.HookScript then
    QuestFrameCompleteButton:HookScript("PreClick", Continued)
end
for _, name in ipairs({ "QuestFrameAcceptButton", "QuestFrameCompleteQuestButton" }) do
    local button = _G[name]
    if button and button.HookScript then button:HookScript("PreClick", Handled) end
end

-- QUEST_ACCEPTED z Core.lua (Classic: questLogIndex, questID; novější klient jen questID)
function Voice.OnQuestAccepted(a, b)
    local questID = b or a
    -- This event identifies the accepted quest even if a followup is already
    -- open. lastClip/closedClip describe the UI, not the authoritative event.
    if not questID then return end
    Voice.handled[questID] = true
    local dialog = questDialog and questDialog.questID == questID and questDialog
        or closedQuestDialog and closedQuestDialog.questID == questID and closedQuestDialog
    -- Auto-accept addons may close the panel before our QUEST_DETAIL handler,
    -- or bypass the AcceptQuest hook. Finish this event dispatch before deciding
    -- whether the detail recording still needs to be started.
    C_Timer.After(0, function()
        dialog = dialog or (questDialog and questDialog.questID == questID and questDialog)
            or (closedQuestDialog and closedQuestDialog.questID == questID and closedQuestDialog)
        if dialog and dialog.part ~= "accept" then return end
        if dialog then
            dialog.accepted = true
            if dialog.resolved and not dialog.cancelled then return end
            -- hráč okno zavřel a chce ticho i u přijatých questů: pozdní přijetí nahrávku neobnoví
            if dialog.cancelled and Voice.StopAccepted() then return end
        end
        -- The NPC may already be gone or replaced by the next quest giver.
        local clip = dialog and dialog.clip or Voice.ClipForPart(questID, "accept", true)
        if dialog then dialog.clip, dialog.resolved, dialog.cancelled = clip, true, nil end
        if clip and Voice.AutoPlay() and Voice.Enabled() then
            Voice.Enqueue(clip)
            if not Voice.current and not Voice.queueTimer then Voice.PlayNext() end
        end
    end)
end

-- QUEST_TURNED_IN (questID, xp, money): odevzdaný quest nechat dohrát - i když už je otevřený
-- navazující quest (lastClip patří jemu); odevzdaný quest se znovu neotevře, značka nevadí
function Voice.OnQuestTurnedIn(questID)
    if questID then Voice.handled[questID] = true end
end

-- Odevzdaný podle hry (QUEST_TURNED_IN může od serveru dorazit až po rozhodnutí o zavření)
local function TurnedIn(questID)
    local log = C_QuestLog
    return questID and log and log.IsQuestFlaggedCompleted and log.IsQuestFlaggedCompleted(questID) or false
end

-- Utnout všechny části questu (hrající i ve frontě), zbytek fronty jede dál
local function StopQuestClips(questID)
    for i = #Voice.queue, 1, -1 do
        if Voice.Parse(Voice.queue[i]) == questID and Voice.IsQuestClip(Voice.queue[i]) then
            Voice.Unqueue(Voice.queue[i])
        end
    end
    local current = Voice.current
    if current and Voice.Parse(current) == questID and Voice.IsQuestClip(current) then Voice.Next() else Notify() end
end

-- Okno questu zavřené bez přijetí: podle nastavení ztlumit tenhle quest (hrající i ve frontě), zbytek fronty jede dál.
-- S volbou StopAccepted i přijatý / odevzdaný quest (všechny jeho části); „Pokračovat“ z průběhu do odevzdání ne.
function Voice.OnQuestClosed()
    Voice.bodyRequest = (Voice.bodyRequest or 0) + 1
    local dialog = questDialog
    questDialog = nil
    if dialog then closedQuestDialog = dialog end
    local clip = Voice.lastClip
    Voice.lastClip, Voice.closedClip = nil, clip
    Notify()
    if not clip or not Voice.StopOnClose() then return end
    -- DialogueUI volá GetQuestReward mimo náš háček - odevzdání poznáme až z QUEST_TURNED_IN,
    -- které chodí se zpožděním od serveru, proto s ním čekáme déle. Stejně u okna s odměnou: text
    -- odevzdání se nesmí utnout jen proto, že potvrzení od serveru ještě nedorazilo.
    local questID, part = Voice.Parse(clip)
    local wait = (DUIQuestFrame or part == "complete") and 1.0 or 0.3
    C_Timer.After(wait, function()
        if Voice.closedClip == clip then Voice.closedClip = nil end
        if dialog and dialog.continued then return end
        if (dialog and dialog.accepted) or Voice.handled[questID] or TurnedIn(questID) then  -- přijatý / odevzdaný
            Voice.handled[questID] = nil
            if not Voice.StopAccepted() then return end  -- nechat dohrát
            if clip == Voice.lastClip then return end  -- znovu otevřený
            if dialog then dialog.cancelled = true end
            StopQuestClips(questID)
            return
        end
        if clip == Voice.lastClip then return end  -- znovu otevřený
        if dialog then dialog.cancelled = true end
        Voice.Unqueue(clip)
        if Voice.current == clip then Voice.Next() else Notify() end
    end)
end

-- Tlačítko v okně questu: zastavit tenhle quest (fronta pokračuje), nebo ho pustit hned
function Voice.Toggle()
    local clip = Voice.lastClip
    if not clip then return end
    if clip == Voice.current then
        Voice.Next()
    else
        QueueClip(clip)
    end
end

function Voice.Describe(clip)
    local data = Data()
    local rec = clip and data and data[clip]
    if not rec then return nil end
    local _, part = Voice.Parse(clip)
    return (rec[2] ~= "" and rec[2] or "?") .. " – " .. (PART[part] or part or "")
end

----------------------------------------------------------------------
-- Pozdravy NPC: krátká česká hláška při otevření okna NPC místo anglického "Greetings" (to tlumí
-- ApplyGreetingMute). Balíček dabingu s pozdravy dodá WowfCZ_GreetData:
--   npc[ID NPC] = "hlas-sada" (hlas, kterým NPC čte questy, a sada hlášek jeho rasy),
--   models[soubor modelu] = { set = sada, voices = hlasy } pro NPC mimo seznam (obchodníci, stráže…):
--     rasu a pohlaví prozradí model, hlas se mezi hlasy skupiny vybere podle ID NPC (pokaždé stejný),
--   sets["hlas-sada"] = { greet = čísla hlášek, bye = …, vendor = …, vendorbye = …, angry = … }.
-- Pozdrav nepřeruší dabing questu ani frontu; otevřený dialog s nahrávkou nebo quest pozdrav přeskočí.
-- Jako v originále zdraví NPC při každém kliknutí; při rychlém klikání za sebou podrážděně odsekne (angry).
----------------------------------------------------------------------

local GREET_COOLDOWN = 20   -- bez kliknutí (další stránka rozhovoru, klávesa interakce) NPC znovu nezdraví dřív
local greetedAt = {}        -- GUID konkrétního NPC -> čas posledního pozdravu
-- Přesný práh podráždění hra neuvádí - odhad podle chování klienta
local CLICK_STREAK = 3      -- s; kliknutí do té doby po předchozím navazuje na řadu (rychlé klikání)
local ANGRY_FROM = 5        -- od kolikátého kliknutí v řadě NPC místo pozdravu podrážděně odsekne
local CLICK_FRESH = 1.5     -- s; okno NPC otevřené do té doby patří ke kliknutí (odpověď serveru)
local CLICK_SAME = 0.2      -- s; změna cíle i puštění tlačítka myši jsou jedno kliknutí
local clicks = {}           -- GUID NPC -> { n = kliknutí v řadě, at = čas posledního, answered = už odpovědělo }
local lastNumber = {}       -- "hlas-sada" .. část -> naposledy puštěná hláška (ať se neopakuje dvakrát po sobě)
local visiting              -- NPC, se kterým hráč právě mluví (pro rozloučení)
-- Obchodníci (GUID) poznaní v této herní relaci: { greet = už pozdravil, bye = už se rozloučil } (volba "Jen poprvé")
local vendors = {}

-- Obchodník má podle nastavení mlčet; what = "greet" / "bye"
local function VendorQuiet(guid, what)
    local mode = Voice.VendorGreetMode()
    if mode == "off" then return true end
    return mode == "once" and guid ~= nil and vendors[guid] ~= nil and vendors[guid][what] == true
end

function Voice.GreetEnabled() return DB().voiceGreetings ~= false end
function Voice.FarewellEnabled() return DB().voiceFarewell ~= false end

-- Soubor modelu NPC (z modelu plyne rasa a pohlaví)
local greetModel
local greetModelGUID
local greetModelFile
local greetModels, greetModelOrder = {}, {}
local function NpcModelFileID(unit)
    local guid = Guid(unit or "npc")
    if not guid then return nil end
    if greetModels[guid] then return greetModels[guid] end
    if not greetModel then
        greetModel = CreateFrame("PlayerModel", nil, UIParent)
        greetModel:SetSize(1, 1)
        greetModel:SetAlpha(0)
    end
    if not greetModel.SetUnit or not greetModel.GetModelFileID then return nil end
    if guid ~= greetModelGUID then
        greetModelGUID = guid
        greetModelFile = nil
        if greetModel.ClearModel then greetModel:ClearModel() end
        greetModel:SetUnit(unit or "npc")
    end
    if greetModelFile then return greetModelFile end
    local fileID = greetModel:GetModelFileID()
    greetModelFile = fileID and fileID > 0 and fileID or nil
    if greetModelFile then
        greetModels[guid] = greetModelFile
        greetModelOrder[#greetModelOrder + 1] = guid
        if #greetModelOrder > 128 then greetModels[table.remove(greetModelOrder, 1)] = nil end
    end
    return greetModelFile
end
Voice.GetNpcModelFileID = NpcModelFileID

-- A body-prefixed recording is separate from m-/f- player-address variants.
local function BodyClip(base, id, body)
    local candidate = "s" .. id .. "-" .. body .. "-" .. base
    local player = PlayerPrefix() .. candidate
    local data = Data()
    if data[player] then return player end
    if data[candidate] then return candidate end
end

-- Quest s více zadavateli / příjemci (třídní questy u trenérů): NPC jiné rasy nebo pohlaví než hlavní
-- mluvčí má vlastní nahrávku "p<ID NPC>-<quest>-<část>" (s m-/f- podle hráče). Jen při rozhovoru s ním.
local function OtherSpeakerClip(base, id)
    local data = Data()
    if not (data and id and base:match("^%d+%-%a+$")) then return nil end
    local candidate = "p" .. id .. "-" .. base
    local player = PlayerPrefix() .. candidate
    if data[player] then return player end
    if data[candidate] then return candidate end
end

function Voice.SpeakerClip(base, unit)
    local bodies = WowfCZ_VoiceBodies
    local id = NpcID(unit)
    local other = OtherSpeakerClip(base, id)
    if other then return other end
    if not bodies or not id or not bodies.npcs[id] then return nil end
    local named = base:match("^n(%d+)%-")
    if named and tonumber(named) ~= id then return nil end
    if not named and not base:match("^%d+%-%a+$") then return nil end
    local fileID = NpcModelFileID(unit)
    if not fileID then return nil, true end
    local body = bodies.models[fileID]
    if not body then return nil end
    return BodyClip(base, id, body) -- the primary body may use the original line
end

-- Starší balíčky nemají pohlaví modelů zvlášť. Zjistíme je z pohlaví
-- již přiřazených hlasů; nejednoznačnou skupinu nepoužijeme jako důkaz.
local greetSexData, greetSexByKey
local function GreetingModelSex(data, fileID, model)
    if data.modelSex and data.modelSex[fileID] then return data.modelSex[fileID] end
    if greetSexData ~= data then
        greetSexData, greetSexByKey = data, {}
        for npcID, key in pairs(data.npc) do
            local sex = data.npcSex and data.npcSex[npcID]
            if sex == 2 or sex == 3 then
                local old = greetSexByKey[key]
                greetSexByKey[key] = old == nil and sex or (old == sex and sex or false)
            end
        end
    end
    local result
    for _, voiceID in ipairs(model.voices) do
        local sex = greetSexByKey[voiceID .. "-" .. model.set]
        if sex == false then return nil end
        if sex then
            if result and result ~= sex then return nil end
            result = sex
        end
    end
    return result
end

-- "hlas-sada" pro NPC: model konkrétního spawnu má přednost před
-- šablonou NPC i UnitSex (stráže stejného ID mohou mít různá těla).
-- Druhá hodnota true = model ještě není načtený
-- (zkusit za chvíli znovu).
-- Jednou vybraný hlas konkrétního NPC (GUID) se už nemění - pozdrav, další okna i rozloučení mluví stejně,
-- i když hra pohlaví nebo model mezitím vrátí jinak.
local greetKeys = {}
local function PickGreetKey(id, unit)
    local data = WowfCZ_GreetData
    local fixed = data.npc[id]
    local unitSex = UnitSex and UnitSex(unit or "npc")
    local sex = unitSex
    local fixedSex = data.npcSex and data.npcSex[id]
    -- NPC s hlasem jen pro jedno pohlaví: bez skutečného pohlaví spawnu nehádat, počkat (a pak radši mlčet)
    local model
    if data.models and next(data.models) then
        local fileID = NpcModelFileID(unit)
        if not fileID then return nil, true end
        model = data.models[fileID]
        if model then
            sex = GreetingModelSex(data, fileID, model) or sex
            -- I dvě mužské podoby téhož NPC mohou mít různé sady (Fizzlefuse: goblin a troll).
            -- Vlastní nahrávky dabéra (n<ID>-sada) a přiřazený hlas ve stejné sadě mají přednost.
            local bodies = WowfCZ_VoiceBodies
            if fixed and bodies and bodies.npcs[id] and bodies.models[fileID] and #model.voices > 0 then
                local assignedSet = tonumber(fixed:match("^%d+%-(%d+)$"))
                if assignedSet and assignedSet ~= model.set then fixed = nil end
            end
        end
    end
    if fixed and fixedSex and sex ~= 2 and sex ~= 3 then return nil, true end
    if fixed and (not fixedSex or (sex ~= 2 and sex ~= 3) or sex == fixedSex) then return fixed end
    return model and #model.voices > 0 and (model.voices[id % #model.voices + 1] .. "-" .. model.set) or nil
end

GreetKey = function(id, unit)
    local guid = Guid(unit or "npc")
    if guid and greetKeys[guid] then return greetKeys[guid] end
    local key, loading = PickGreetKey(id, unit)
    if key and guid then greetKeys[guid] = key end
    return key, loading
end

-- Náhodná hláška (jiná než minule) z první části v seznamu, kterou hlas má
local function GreetClip(key, ...)
    local set, data = WowfCZ_GreetData.sets[key], Data()
    if not set or not data then return nil end
    for i = 1, select("#", ...) do
        local part = select(i, ...)
        local nums = set[part]
        if nums and #nums > 0 then
            local pick = math.random(#nums)
            if #nums > 1 and nums[pick] == lastNumber[key .. part] then pick = pick % #nums + 1 end
            local clip = "g" .. key .. "-" .. part .. nums[pick]
            -- hláška s $P má dvě nahrávky podle pohlaví hráče ("m-g…" / "f-g…")
            local gendered = PlayerPrefix() .. clip
            if data[gendered] then clip = gendered end
            if data[clip] then
                lastNumber[key .. part] = nums[pick]
                return clip
            end
        end
    end
    return nil
end

local function GreetReady()
    -- hlavní čtení má přednost, pozdrav se během něj přeskočí (i během vypravěče kroniky)
    return Voice.Enabled() and Voice.GreetEnabled() and not Voice.MainBusy()
end

-- part: "greet" (rozhovor, nabídka questů, trenér) nebo "vendor" (obchodník; bez vlastních hlášek pozdraví obecně)
-- silent: nezdravit, jen si zapamatovat NPC pro rozloučení (okno questu, který má vlastní dabing)
-- unit: NPC, na které hráč jen kliknul ("target") - okno se neotevřelo, takže se pak ani neloučí
function Voice.Greet(part, attempt, silent, unit, request)
    if not WowfCZ_GreetData then return end
    local id = NpcID(unit)
    if not id or Asleep(unit or "npc") then return end
    local mode = NpcVoiceMode(id, unit or "npc")
    if mode == "off" or mode == "greetings_off" then
        if not unit then visiting = nil end
        Voice.ApplyGreetingMute(unit or "npc")
        return
    end
    local instance = Guid(unit or "npc") or id
    if request and (clicks[instance] ~= request or request.answered) then return end
    local key, loading = GreetKey(id, unit)
    if not key then
        attempt = attempt or 0
        if loading and attempt < MODEL_RETRIES then
            C_Timer.After(0.15, function()
                if Guid(unit or "npc") == instance then Voice.Greet(part, attempt + 1, silent, unit, request) end
            end)
        end
        return
    end
    if not unit then
        local name = UnitName and UnitName("npc")
        if issecretvalue and issecretvalue(name) then name = nil end
        visiting = { key = key, id = id, name = name, vendor = part == "vendor" or (visiting and visiting.key == key and visiting.vendor),
                     guid = Guid("npc") }
        Voice.ApplyGreetingMute("npc")
    end
    -- obchodník (i ten, u kterého se nejdřív otevře rozhovor a do obchodu se jde až z něj)
    local vendor = type(instance) == "string" and vendors[instance]
    if part == "vendor" and type(instance) == "string" and not vendor then
        vendor = { greet = greetedAt[instance] ~= nil }  -- pozdravil už v rozhovoru před otevřením obchodu
        vendors[instance] = vendor
    end
    if vendor and VendorQuiet(instance, "greet") then silent = true end
    -- kliknutí, na které NPC ještě neodpovědělo; okno bez něj (další stránka rozhovoru) hlídá GREET_COOLDOWN
    local click = clicks[instance]
    if click and (click.answered or GetTime() - click.at > CLICK_FRESH) then click = nil end
    if click and (silent or not GreetReady()) then click.answered = true end  -- quest, dialog s nahrávkou, dabing
    if silent or not GreetReady() then return end
    if not click and greetedAt[instance] and GetTime() - greetedAt[instance] < GREET_COOLDOWN then return end
    local clip = click and click.n >= ANGRY_FROM and GreetClip(key, "angry") or GreetClip(key, part, "greet")
    if click then click.answered = true end
    if clip and Voice.Play(clip, true, not unit, unit) then
        greetedAt[instance] = GetTime()
        if vendor then vendor.greet = true end
    end
end

-- Kliknutí na NPC: hra o něm addonu neřekne, pozná se ze změny cíle a z puštění tlačítka myši nad NPC ve světě
-- (to zachytí i další kliknutí na NPC, které už je v cíli). Kliknutí se hned započítá do řady; když se do chvíle
-- neotevře okno (stráž, kolemjdoucí), zdraví se tady, jinak zdraví Voice.Greet z události okna (obchodník vlastní
-- hláškou). Nepřátelé a mrtví se vynechávají.
local CLICK_DELAY = 0.05
local CLICK_HOLD = 0.3      -- s; déle držené tlačítko je otáčení kamerou, ne kliknutí
-- Pozdrav jen tehdy, když okno nepřijde (hráč je moc daleko, NPC okno nemá). Jinak by nahrávka rozhovoru nebo
-- questu, které okno spustí, pozdrav utnula uprostřed - a předem se nepozná, jestli NPC nabídne quest. Jen blízko
-- NPC (nebo při neznámém dosahu) dát serveru krátkou šanci otevřít okno; samotný pohyb hráče není důvod odkládat
-- pozdrav vzdáleného NPC.
local DIALOG_STEP = 0.05    -- s; krok čekání na okno
local DIALOG_RANGE = 10     -- yd; blíž se okno nejspíš otevře (dosah interakce + nepřesnost odhadu)
local DIALOG_PATIENCE = 0.35 -- s celkem; při výpadku měření také nečekat neurčitě

local function AnswerClick(guid, request)
    if UnitExists("npc") then
        -- okno už je otevřené a znovu se neohlásilo: odpovědět za něj
        if Guid("npc") == guid then Voice.Greet(visiting and visiting.vendor and "vendor" or "greet") end
    elseif Guid("target") == guid then
        Voice.Greet("greet", nil, false, "target", request)
    end
end

local function AwaitDialog(c, guid, elapsed)
    if c.answered or clicks[guid] ~= c or UnitExists("npc") then return end  -- okno pozdrav obslouží samo
    if Guid("target") ~= guid then return end
    local yards = Voice.UnitDistance(UnitByGuid(guid))
    if (not yards or yards <= DIALOG_RANGE) and elapsed < DIALOG_PATIENCE then
        C_Timer.After(DIALOG_STEP, function() AwaitDialog(c, guid, elapsed + DIALOG_STEP) end)
        return
    end
    AnswerClick(guid, c)
end

local function Clicked(unit)
    local guid = Guid(unit)
    if not guid or not NpcID(unit) then return end
    if UnitCanAttack("player", unit) or UnitIsDead(unit) or Asleep(unit) then return end
    local now, c = GetTime(), clicks[guid]
    if c and now - c.at < CLICK_SAME then return end
    -- Každé kliknutí má vlastní objekt, staré časovače se nesmějí přihlásit k novému kliknutí.
    c = { n = c and now - c.at <= CLICK_STREAK and c.n + 1 or 1, at = now, answered = false }
    clicks[guid] = c
    if Voice.Enabled() and Voice.GreetEnabled() and WowfCZ_GreetData and WowfCZ_GreetData.models
        and next(WowfCZ_GreetData.models) then NpcModelFileID(unit) end
    local dialog = HasCzechDialog(NpcID(unit))
    C_Timer.After(CLICK_DELAY, function()
        if c.answered or clicks[guid] ~= c then return end
        -- okno už otevřené (další kliknutí na NPC v rozhovoru) se znovu neohlásí; rozhovor s nahrávkou nepřerušovat
        if UnitExists("npc") and not dialog then return AnswerClick(guid, c) end
        AwaitDialog(c, guid, CLICK_DELAY)
    end)
end
Voice.Clicked = Clicked

local function MouseOnWorld()
    if GetMouseFoci then
        local focus = GetMouseFoci()
        return not focus or not focus[1] or focus[1] == WorldFrame
    end
    if GetMouseFocus then
        local focus = GetMouseFocus()
        return not focus or focus == WorldFrame
    end
    return false
end

local MUTE_UNITS = { UPDATE_MOUSEOVER_UNIT = "mouseover", PLAYER_TARGET_CHANGED = "target",
                     PLAYER_SOFT_INTERACT_CHANGED = "softinteract" }
local mouseDownAt
local muteFrame = CreateFrame("Frame")
for event in pairs(MUTE_UNITS) do pcall(muteFrame.RegisterEvent, muteFrame, event) end
pcall(muteFrame.RegisterEvent, muteFrame, "GLOBAL_MOUSE_DOWN")
pcall(muteFrame.RegisterEvent, muteFrame, "GLOBAL_MOUSE_UP")
muteFrame:SetScript("OnEvent", function(_, event)
    if event == "GLOBAL_MOUSE_DOWN" then
        mouseDownAt = GetTime()
        if MouseOnWorld() and UnitExists("mouseover") then Voice.ApplyGreetingMute("mouseover") end
        return
    elseif event == "GLOBAL_MOUSE_UP" then
        local held = mouseDownAt and GetTime() - mouseDownAt
        mouseDownAt = nil
        if held and held <= CLICK_HOLD and UnitExists("mouseover") and MouseOnWorld() then Clicked("mouseover") end
        return
    end
    -- Změna cíle nesmí odtlumit jiné NPC, na které právě míří myš.
    local unit = MUTE_UNITS[event]
    if MouseOnWorld() and UnitExists("mouseover") then unit = "mouseover" end
    if unit and NpcID(unit) and Voice.Enabled() and Voice.GreetEnabled()
        and not UnitCanAttack("player", unit) and WowfCZ_GreetData and WowfCZ_GreetData.models
        and next(WowfCZ_GreetData.models) then NpcModelFileID(unit) end
    Voice.ApplyGreetingMute(unit)
    if event == "PLAYER_TARGET_CHANGED" then Clicked("target") end
end)

-- Okno NPC zavřené: rozloučení, pokud hráč opravdu odešel (ne přechod z rozhovoru na quest / obchod)
local function Farewell()
    C_Timer.After(0.3, function()
        local was = visiting
        if not was or UnitExists("npc") then return end
        visiting = nil
        if not WowfCZ_GreetData or not Voice.Enabled() or not Voice.GreetEnabled() or not Voice.FarewellEnabled() then
            return
        end
        if Voice.MainBusy() then return end
        local vendor = was.vendor and was.guid and vendors[was.guid]
        if was.vendor and VendorQuiet(was.guid, "bye") then return end
        local clip
        if was.vendor then clip = GreetClip(was.key, "vendorbye", "bye") else clip = GreetClip(was.key, "bye") end
        if not clip then return end
        if Voice.PlayNpcSpeech(clip, nil, nil, was.guid, false, was) and vendor then vendor.bye = true end
    end)
end

-- Rozhovory a nabídku questů obslouží Core.lua spolu s jejich konkrétním textem.
local GREET_EVENTS = { TRAINER_SHOW = "greet", MERCHANT_SHOW = "vendor" }
local BYE_EVENTS = { "GOSSIP_CLOSED", "MERCHANT_CLOSED", "TRAINER_CLOSED", "QUEST_FINISHED" }
local greetFrame = CreateFrame("Frame")
for event in pairs(GREET_EVENTS) do pcall(greetFrame.RegisterEvent, greetFrame, event) end
for _, event in ipairs(BYE_EVENTS) do pcall(greetFrame.RegisterEvent, greetFrame, event) end
greetFrame:SetScript("OnEvent", function(_, event)
    if GREET_EVENTS[event] then
        Voice.Greet(GREET_EVENTS[event])
    else
        Farewell()
    end
end)

----------------------------------------------------------------------
-- Text otevřeného dialogu NPC (Core.lua vybírá pole podle anglického originálu).
----------------------------------------------------------------------
Voice.dialogInfo = {}

function Voice.DialogClip(npcID, field)
    if not npcID or not field or not (field == "greeting" or field:match("^gossip%d*$")) then return nil end
    if NpcVoiceMode(npcID, "npc") == "off" then return nil end
    return Voice.ClipForPart("n" .. npcID, field)
end

function Voice.OnNpcDialog(npcID, field, text, hasQuests, attempt, request)
    if not attempt then Voice.bodyRequest = (Voice.bodyRequest or 0) + 1; request = Voice.bodyRequest end
    local clip, loading = Voice.DialogClip(npcID, field)
    if loading and (attempt or 0) < MODEL_RETRIES then
        SkipNpcIntro(true)
        local guid = Guid("npc")
        C_Timer.After(0.15, function()
            if request == Voice.bodyRequest and Guid("npc") == guid then
                Voice.OnNpcDialog(npcID, field, text, hasQuests, (attempt or 0) + 1, request)
            end
        end)
        return
    elseif loading then
        clip = Voice.ClipForPart("n" .. npcID, field, true)
    end
    -- Volba "Jen poprvé" / "Nikdy": text se sám nepustí, místo něj NPC jen pozdraví (tlačítko Přehrát zůstává).
    local key = clip and (npcID .. ":" .. field)
    local mode = Voice.GossipMode()
    local held = clip and (mode == "off" or (mode == "once" and Voice.DialogHeard(key)))
    -- Hláška má přednost před pozdravem i v nabídce questů; konkrétní quest ji přeruší až po otevření.
    local skipGreeting = (clip ~= nil and not held) or hasQuests
    if skipGreeting then SkipNpcIntro(true) end
    local previous = Voice.dialogClip
    if previous and previous ~= clip then
        Voice.Unqueue(previous)
        if Voice.npcSpeech and Voice.npcSpeech.info.clip == previous then Voice.StopNpcSpeech("interrupted") end
    end
    Voice.dialogClip = clip
    Voice.Greet("greet", nil, skipGreeting)
    -- text i pro ruční přehrání tlačítkem (vypnuté automatické přehrávání)
    if clip then Voice.dialogInfo[clip] = { title = UnitName("npc") or "Rozhovor NPC", text = text, key = key } end
    if clip and not held and Voice.AutoPlay() and Voice.Enabled() and Voice.PlayNpcSpeech(clip, "npc", true) then
        Voice.MarkDialogHeard(key)
    end
    DialogChanged()
end

-- Vyslechnuté texty rozhovorů ("<ID NPC>:<pole>") pro volbu "Jen poprvé"; platí pro celý účet.
-- Počítá se už začátek přehrávání - typicky ho utne quest, který si hráč u NPC hned otevře.
function Voice.DialogHeard(key)
    local heard = WowfCZ_DB and WowfCZ_DB.voiceHeardDialog
    return key ~= nil and heard ~= nil and heard[key] == true
end

function Voice.MarkDialogHeard(key)
    if not key or not WowfCZ_DB then return end
    WowfCZ_DB.voiceHeardDialog = WowfCZ_DB.voiceHeardDialog or {}
    WowfCZ_DB.voiceHeardDialog[key] = true
end

function Voice.ForgetHeardDialogs()
    local n = 0
    for _ in pairs(WowfCZ_DB and WowfCZ_DB.voiceHeardDialog or {}) do n = n + 1 end
    if WowfCZ_DB then WowfCZ_DB.voiceHeardDialog = nil end
    return n
end

-- Tlačítko Přehrát / Zastavit v okně rozhovoru (Core.lua)
function Voice.DialogPlaying()
    local clip = Voice.dialogClip
    return clip ~= nil and Voice.npcSpeech ~= nil and Voice.npcSpeech.info.clip == clip
end

function Voice.ToggleDialog()
    local clip = Voice.dialogClip
    if not clip then return end
    if Voice.DialogPlaying() then
        Voice.StopNpcSpeech("stopped")
    else
        -- výslovný klik: rozhovor má přednost před právě čteným questem (vypravěč kroniky jen ustoupí)
        if Voice.MainBusy() and not Voice.ChronicleYields() then Voice.Stop() end
        local info = Voice.dialogInfo[clip]
        if Voice.PlayNpcSpeech(clip, "npc", true, nil, true) and info then Voice.MarkDialogHeard(info.key) end
    end
    DialogChanged()
end

function Voice.OnNpcDialogClosed()
    Voice.bodyRequest = (Voice.bodyRequest or 0) + 1
    local clip = Voice.dialogClip
    Voice.dialogClip = nil
    DialogChanged()
    if not clip or not Voice.StopOnClose() then return end
    Voice.Unqueue(clip)
    if Voice.npcSpeech and Voice.npcSpeech.info.clip == clip then Voice.StopNpcSpeech("stopped") end
end

----------------------------------------------------------------------
-- Hlášky NPC ve světě (NpcSpeech.lua): klip "n<ID NPC>-say<číslo>", případně "m-…"/"f-…" podle pohlaví hráče.
-- Živá promluva mimo přehrávač; hlavní čtení má přednost, zastaralé hlášky se neřadí do fronty.
----------------------------------------------------------------------

local SAY_COOLDOWN = 15  -- stejnou hlášku nepouštět znovu dřív (NPC ji opakuje, víc NPC stejného druhu)
-- NPC spolu mluví rychleji, než český hlas stihne dočíst: hláška počká, až dohraje předchozí promluva
local SAY_WAIT = 30      -- s; déle čekající hláška je zastaralá (rozhovor už je jinde)
local SAY_PENDING = 6
local saidAt = {}
Voice.sayWho = {}
Voice.pendingSays = {}

-- Další čekající hláška po dohrání živé promluvy; hlavní čtení (i čekající ve frontě) má přednost.
function Voice.PlayPendingSay()
    local pending = Voice.pendingSays
    while #pending > 0 do
        if Voice.MainBusy() or (not Voice.paused and not Voice.scene and #Voice.queue > 0) then wipe(pending) return false end
        local item = table.remove(pending, 1)
        if GetTime() - item.at <= SAY_WAIT and Voice.PlayNpcSpeech(item.clip, nil, nil, item.speaker) then
            Voice.MarkSayHeard(item.key)
            return true
        end
    end
    return false
end

-- "always" | "once" | "off". voiceSays zůstává zap/vyp (dřívější zaškrtávátko), "Jen poprvé" je voiceSaysOnce.
function Voice.SaysMode()
    local db = DB()
    if db.voiceSays == false then return "off" end
    return db.voiceSaysOnce == true and "once" or "always"
end

function Voice.SetSaysMode(mode)
    local db = DB()
    db.voiceSays = mode ~= "off"
    db.voiceSaysOnce = mode == "once" or nil
end

function Voice.SaysEnabled() return Voice.SaysMode() ~= "off" end

-- Vyslechnuté hlášky ("<ID NPC>:<číslo>") pro volbu "Jen poprvé"; platí pro celý účet. Zapisují se vždy,
-- aby po přepnutí na "Jen poprvé" mlčely i hlášky slyšené předtím (oslavné pokřiky ve městě).
function Voice.SayHeard(key)
    local heard = WowfCZ_DB and WowfCZ_DB.voiceHeardSays
    return key ~= nil and heard ~= nil and heard[key] == true
end

function Voice.MarkSayHeard(key)
    if not key or not WowfCZ_DB then return end
    WowfCZ_DB.voiceHeardSays = WowfCZ_DB.voiceHeardSays or {}
    WowfCZ_DB.voiceHeardSays[key] = true
end

function Voice.ForgetHeardSays()
    local n = 0
    for _ in pairs(WowfCZ_DB and WowfCZ_DB.voiceHeardSays or {}) do n = n + 1 end
    if WowfCZ_DB then WowfCZ_DB.voiceHeardSays = nil end
    return n
end

function Voice.SayClip(npcID, n, unit, sourceGUID)
    local data = Data()
    if not data or not npcID or not n then return nil end
    local base = "n" .. npcID .. "-say" .. n
    local bodies = WowfCZ_VoiceBodies
    if bodies and bodies.npcs[npcID] then
        local fileID
        if unit and NpcID(unit) == npcID and (not sourceGUID or Guid(unit) == sourceGUID) then
            fileID = NpcModelFileID(unit)
            if not fileID then return nil, true end
        elseif sourceGUID then
            fileID = greetModels[sourceGUID]
        end
        local body = fileID and bodies.models[fileID]
        if not body then return nil end
        local clip = BodyClip(base, npcID, body)
        if clip then return clip end
    end
    local gendered = PlayerPrefix() .. base
    if data[gendered] then return gendered end
    if data[base] then return base end
    return nil
end

----------------------------------------------------------------------
-- Scénka: hláška, která patří k příběhu (eskorta, rozhovor NPC při questu), platí jen teď - quest
-- nebo kronika počkat můžou. Důležitá hláška (NpcSpeech.lua určí druh) proto přeruší hlavní čtení,
-- to se vrátí na začátek fronty od rozehraného úseku a pokračuje, až NPC SCENE_QUIET s mlčí.
-- Repliky ostatních NPC během scénky patří k rozhovoru (druhé NPC u questu nic nedává).
--   kind: "quest" (NPC má s questem v deníku co dělat), "recent" (chvíli po přijetí / odevzdání
--   questu), "addressed" (mluví k hráči) - jen ta má odstup SCENE_COOLDOWN na NPC (žebrák, stráž).
----------------------------------------------------------------------

local SCENE_QUIET = 6       -- s ticha, po kterých scénka skončí a fronta pokračuje
local SCENE_MAX = 120       -- s; delší scénka už nepřijímá běžné hlášky (povídání ve městě), jen důležité
local SCENE_COOLDOWN = 60   -- s; hláška mířená na hráče od stejného NPC znovu přeruší až po této době
local SCENE_TALK_QUIET = 2.5 -- s ticha po pozdravu / rozhovoru NPC, po kterých vypravěč kroniky pokračuje
local sceneAt = {}

function Voice.SceneInterruptsEnabled() return DB().voiceSayInterrupt ~= false end

-- Okno ticha: dokud NPC mluví, scénka trvá; po SCENE_QUIET s ticha skončí.
function Voice.ArmScene()
    local scene = Voice.scene
    if not scene then return end
    if scene.timer then scene.timer:Cancel() end
    scene.timer = C_Timer.NewTimer(scene.quiet or SCENE_QUIET, function()
        if Voice.scene ~= scene then return end
        scene.timer = nil
        if not Voice.npcSpeech then Voice.EndScene() end -- jinak ji znovu natáhne StopNpcSpeech
    end)
end

-- Spustit scénku; hrající čtení se vrátí na začátek fronty i s místem, odkud pokračovat.
-- kind "talk": vypravěč kroniky ustoupil NPC, se kterým hráč mluví (Voice.ChronicleYields) - nezávisí na
-- volbě přerušování hláškami a po promluvě se pokračuje dřív (SCENE_TALK_QUIET).
function Voice.StartScene(kind, npcID)
    if Voice.scene then return true end
    local talk = kind == "talk"
    if (not talk and not Voice.SceneInterruptsEnabled()) or Voice.paused or Voice.introVolumeActive then return false end
    if kind == "addressed" and npcID and sceneAt[npcID] and GetTime() - sceneAt[npcID] < SCENE_COOLDOWN then
        return false
    end
    if npcID then sceneAt[npcID] = GetTime() end
    local scene = { started = GetTime(), kind = kind, npcID = npcID, quiet = talk and SCENE_TALK_QUIET or nil }
    Voice.scene = scene -- před StopSounds: PlayNext ani Enqueue nesmí nic rozjet
    local clip = Voice.current
    if clip then
        local rest = Voice.StoryRest(clip)
        local run = Voice.storyRuns[clip]
        local from = Voice.SegmentStart(run and run.captionClip or clip,
            run and Voice.CaptionElapsed() or Voice.Elapsed()) or 0
        StopSounds("interrupted")
        if rest and not Voice.QueuePos(rest) then
            table.insert(Voice.queue, 1, rest) -- přímo: Enqueue by zrušil ruční pořadí fronty
        end
        if rest then
            Voice.queuedFrom[rest] = from > 0 and from or nil
            scene.resumed = rest
            -- přerušená kronika pak pokračuje dřív než quest, který mezitím přišel
            if Voice.IsChronicleClip(rest) then Voice.resumeFirst = rest end
        end
    elseif Voice.ChronicleGap() then
        -- mezi dvěma nahrávkami kroniky: další část po scénce naváže hned, jako přerušená
        scene.resumed, Voice.resumeFirst = Voice.chronicleGap, Voice.chronicleGap
    end
    Voice.chronicleGap = nil
    Voice.CancelQueueTimer()
    Voice.ArmScene() -- kdyby se hláška nakonec nepustila, fronta nezůstane stát
    Notify()
    return true
end

-- silent: hráč sám pouští něco jiného, fronta se nerozjíždí
function Voice.EndScene(silent)
    local scene = Voice.scene
    if not scene then return end
    Voice.scene = nil
    if scene.timer then scene.timer:Cancel() end
    if silent or Voice.paused or Voice.current or Voice.npcSpeech then return end
    -- přerušená kronika už na vypravěče čekala - pokračuje hned, bez nové pauzy
    if scene.resumed and Voice.queue[1] == scene.resumed and Voice.IsChronicleClip(scene.resumed) then
        Voice.narrationReadyAt = GetTime()
    end
    if not Voice.PlayNext() then Notify() end
end

-- speaker: GUID mluvčího pro ztišení podle vzdálenosti (zakřičené a šeptané hlášky ho nedostanou)
-- important: druh důležité hlášky ze NpcSpeech.lua ("quest" | "recent" | "addressed"), viz Voice.StartScene
-- Proč se hláška nepustila - čte ji jen diagnostika /wowf npclog (NpcSpeech.lua), chování nemění
local function SayRefused(reason)
    Voice.sayRefusal = reason
    return false
end

function Voice.Say(npcID, n, who, unit, attempt, speaker, sourceGUID, important)
    Voice.sayRefusal = nil
    if not Voice.Enabled() or not Voice.SaysEnabled() then return SayRefused("dabing nebo hlášky NPC vypnuté") end
    if NpcVoiceMode(npcID, unit, who) == "off" then return SayRefused("NPC má hlas vypnutý") end
    local clip, loading = Voice.SayClip(npcID, n, unit, sourceGUID)
    if loading and (attempt or 0) < MODEL_RETRIES then
        local guid = Guid(unit)
        C_Timer.After(0.15, function()
            if Guid(unit) == guid then
                Voice.Say(npcID, n, who, unit, (attempt or 0) + 1, speaker, sourceGUID, important)
            end
        end)
        return SayRefused("čeká na model NPC (zkusí znovu)")
    end
    if not clip then
        local bodies = WowfCZ_VoiceBodies
        if loading then return SayRefused("model NPC se nenačetl") end
        if bodies and bodies.npcs[npcID] then
            return SayRefused(unit and "model NPC nemá vlastní hlas"
                or "NPC má hlasy podle modelu, ale mluvčího nejde určit (hra tají jednotku)")
        end
        return SayRefused("nahrávka hlášky v balíčku dabingu není")
    end
    if saidAt[clip] and GetTime() - saidAt[clip] < SAY_COOLDOWN then
        return SayRefused("stejná hláška zazněla před méně než " .. SAY_COOLDOWN .. " s")
    end
    -- "Jen poprvé": hláška k příběhu hráče (eskorta, jeho quest, mířená na něj) zazní vždy
    local key = npcID .. ":" .. n
    if not important and Voice.SaysMode() == "once" and Voice.SayHeard(key) then
        return SayRefused("hláška už jednou zazněla (volba Jen poprvé)")
    end
    -- Hláška NPC, se kterým hráč právě mluví (otevřené okno), patří k otevření okna jako pozdrav: vypravěče
    -- kroniky nepřeruší a propadne jako běžná hláška. Čtení questu dál přeruší.
    if important and Voice.ChronicleYields() and UnitExists("npc")
        and ((sourceGUID and sourceGUID == Guid("npc")) or (not sourceGUID and NpcID("npc") == npcID)) then
        important = nil
    end
    -- dlouhá scénka (NPC ve městě pořád mluví) už nepřijímá běžné hlášky
    if Voice.scene and not important and GetTime() - Voice.scene.started > SCENE_MAX then
        return SayRefused("dlouhá scénka, přijímá jen důležité hlášky")
    end
    -- i bez hrajícího čtení: quest přijatý těsně před eskortou počká, až NPC domluví
    if important and not Voice.paused then Voice.StartScene(important, npcID) end
    Voice.sayWho[clip] = who
    if Voice.PlayNpcSpeech(clip, nil, nil, speaker) then
        saidAt[clip] = GetTime()
        Voice.MarkSayHeard(key)
        return true
    end
    -- Blokuje ji jen jiná živá promluva (hláška, pozdrav, rozhovor) -> zařadit za ni
    local speech = Voice.npcSpeech
    if speech and speech.info.clip ~= clip and #Voice.pendingSays < SAY_PENDING and not Voice.introVolumeActive
        and (Voice.paused or (Voice.scene and Voice.scene.kind ~= "talk") or (not Voice.current and #Voice.queue == 0)) then
        table.insert(Voice.pendingSays, { clip = clip, at = GetTime(), speaker = speaker, key = key })
        saidAt[clip] = GetTime()
        return true
    end
    return SayRefused(Voice.speechRefusal or "promluva se nepustila")
end

----------------------------------------------------------------------
-- Knihy, dopisy a nápisy (Books.lua): klip "b<ID>-page<strana>", případně "m-…"/"f-…" podle pohlaví hráče.
-- Strana se zařadí do fronty jako cokoli jiného; jen další strana rozečtené knihy přeruší tu předchozí.
----------------------------------------------------------------------

function Voice.BooksEnabled() return DB().voiceBooks ~= false end

function Voice.BookClip(bookID, page)
    local data = Data()
    if not data or not bookID or not page then return nil end
    local base = "b" .. bookID .. "-page" .. page
    local gendered = PlayerPrefix() .. base
    if data[gendered] then return gendered end
    if data[base] then return base end
    return nil
end

function Voice.IsBookClip(clip)
    return type(clip) == "string" and (clip:gsub("^[mf]%-", "")):match(BOOK_CLIP) ~= nil
end

local function SameBook(clip, bookID)
    local id = type(clip) == "string" and (clip:gsub("^[mf]%-", "")):match(BOOK_CLIP)
    return id ~= nil and tonumber(id) == tonumber(bookID)
end

Voice.bookRuns = {}
function Voice.BookID(clip)
    if type(clip) ~= "string" then return nil end
    local id, page = (clip:gsub("^[mf]%-", "")):match(BOOK_CLIP)
    return tonumber(id), tonumber(page)
end

function Voice.CancelBook(clip)
    local id = Voice.BookID(clip)
    if id then Voice.bookRuns[id] = nil end
end

-- Ve frontě je vždy jen aktuální/nejbližší strana knihy. Zbytek drží její playlist.
function Voice.BookFinished(clip)
    local id = Voice.BookID(clip)
    local run = id and Voice.bookRuns[id]
    if not run or run.clips[run.index] ~= clip then return false end
    run.index = run.index + 1
    local nextClip = run.clips[run.index]
    if not nextClip then Voice.bookRuns[id] = nil; return false end
    local pos = #Voice.queue + 1
    for i, queued in ipairs(Voice.queue) do
        if not Voice.IsQuestClip(queued) then pos = i; break end
    end
    table.insert(Voice.queue, pos, nextClip)
    return true
end

-- Číst od vybrané strany do konce. Otočení na současnou nebo budoucí stranu
-- čtení nerestartuje; návrat na již přečtenou stranu začne znovu od ní.
function Voice.ReadBook(bookID, page, force)
    if not Voice.Enabled() or not Voice.BooksEnabled() then return false end
    bookID, page = tonumber(bookID), tonumber(page)
    local clip = Voice.BookClip(bookID, page)
    if not clip then return false end
    local run = Voice.bookRuns[bookID]
    if run and not force then
        for i = run.index, #run.clips do if run.clips[i] == clip then return true end end
    end
    local pages, seen = {}, {}
    for name in pairs(Data() or {}) do
        local id, number = Voice.BookID(name)
        if id == bookID and number >= page and not seen[number] then
            pages[#pages + 1], seen[number] = number, true
        end
    end
    table.sort(pages)
    local clips = {}
    for _, number in ipairs(pages) do clips[#clips + 1] = Voice.BookClip(bookID, number) end
    Voice.bookRuns[bookID] = { clips = clips, index = 1 }
    if SameBook(Voice.current, bookID) then return Voice.Play(clip, true, false) end
    local pos
    for i = #Voice.queue, 1, -1 do
        if SameBook(Voice.queue[i], bookID) then pos = i; table.remove(Voice.queue, i) end
    end
    if pos and clip ~= Voice.current then
        table.insert(Voice.queue, pos, clip)
        Notify()
        return true
    end
    return QueueClip(clip)
end

-- Okno knihy zavřené: podle nastavení utnout dočítanou stranu a vyřadit čekající (jako zavřený quest),
-- fronta jede dál
function Voice.OnBookClosed()
    if not Voice.StopOnClose() then return end
    Voice.bookRuns = {}
    for i = #Voice.queue, 1, -1 do
        if Voice.IsBookClip(Voice.queue[i]) then table.remove(Voice.queue, i) end
    end
    if not Voice.IsBookClip(Voice.current) then
        Notify()
        return
    end
    StopSounds()
    if not Voice.PlayNext() then Notify() end
end

-- Odhlášení / reload uprostřed nahrávky (nebo pád hry minule): vrátit hráčovo nastavení zvuku na pozadí
local bgFrame = CreateFrame("Frame")
bgFrame:RegisterEvent("PLAYER_LOGIN")
bgFrame:RegisterEvent("PLAYER_LOGOUT")
bgFrame:RegisterEvent("CVAR_UPDATE")
local cvarCheckPending
bgFrame:SetScript("OnEvent", function(_, event, cvar)
    if event == "CVAR_UPDATE" then
        -- Změna hlasitosti zvenku (okno nastavení, jiný addon): ozvěnu staré ztlumené hodnoty
        -- opravit i mimo hlášku. Až po doběhnutí volajícího, ne uprostřed vlastního zápisu.
        if type(cvar) == "string" and not cvar:lower():find("volume") and not cvar:lower():find("enable") then return end
        if cvarCheckPending or not (C_Timer and C_Timer.After) then return end
        cvarCheckPending = true
        C_Timer.After(0, function()
            cvarCheckPending = nil
            Voice.ApplySayVolume()
        end)
        return
    end
    -- StopNpcSpeech normally resumes waiting content. During logout/login
    -- cleanup this must not start a new clip and leave its ducking active.
    local starting = Voice.starting
    Voice.starting = true
    Voice.current, Voice.now, Voice.volumePreview = nil, nil, nil
    Voice.StopNpcSpeech("stopped")
    Voice.starting = starting
    Voice.CancelQueueTimer()
    Voice.introVolumeActive = nil
    Voice.ApplyBackground()
    Voice.ApplySayVolume()
end)

-- Volba „Pozastavit dabing v boji“ (výchozí vypnuto): při vstupu do boje pozastaví, co právě hraje,
-- a po boji to pustí dál. Pokračuje jen to, co pozastavil boj - ne pauza, kterou hráč dal sám.
function Voice.CombatPause() return DB().voiceCombatPause == true end
Voice.pausedByCombat = false
function Voice.OnCombat(inCombat)
    if inCombat then
        if Voice.CombatPause() and Voice.Enabled() and not Voice.paused then
            local before = Voice.paused
            Voice.Pause()
            Voice.pausedByCombat = Voice.paused and not before
        end
    elseif Voice.pausedByCombat then
        Voice.pausedByCombat = false
        if Voice.paused then Voice.Resume() end
    end
end
local combatFrame = CreateFrame("Frame")
combatFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
combatFrame:SetScript("OnEvent", function(_, event) Voice.OnCombat(event == "PLAYER_REGEN_DISABLED") end)

-- /wowf voice npc: proč NPC, se kterým hráč právě mluví, (ne)zdraví - řádky do chatu
function Voice.GreetDebug()
    local data = WowfCZ_GreetData
    if not data then return { "balíček dabingu s pozdravy (poslední WowfCZ_Dabing_…) není nainstalovaný nebo zapnutý" } end
    local unit = UnitExists("npc") and "npc" or "target"
    local id = NpcID(unit)
    if not id then return { "otevři okno NPC (rozhovor, obchod, trenér) nebo NPC označ a zadej příkaz znovu" } end
    local out = { ("NPC %s (#%d)"):format(UnitName(unit) or "?", id) }
    local auras = {}
    for _, aura in ipairs(Auras(unit)) do auras[#auras + 1] = ("%s (%s)"):format(aura.name, tostring(aura.id)) end
    out[#out + 1] = "aury: " .. (#auras > 0 and table.concat(auras, ", ") or "žádné")
    if Asleep(unit) then out[#out + 1] = "NPC spí - nezdraví" end
    local key = GreetKey(id, unit)
    if key then
        out[#out + 1] = "vybraný hlas-sada: " .. key
    elseif not data.models then
        out[#out + 1] = "není v seznamu NPC a balíček nemá tabulku modelů - stáhni novější dabing"
    else
        local fileID = NpcModelFileID(unit)
        local model = fileID and data.models[fileID]
        out[#out + 1] = "není v seznamu NPC, soubor modelu: " .. tostring(fileID or "hra ho nevrátila")
        if model then
            key = model.voices[id % #model.voices + 1] .. "-" .. model.set
            out[#out + 1] = ("podle modelu: sada %s, hlasů %d -> hlas-sada %s"):format(model.set, #model.voices, key)
        elseif fileID then
            out[#out + 1] = "tenhle model v tabulce není (rasa bez sady pozdravů nebo bez namluveného hlasu)"
        end
    end
    local set = key and data.sets[key]
    if key and not set then out[#out + 1] = "hlas-sada " .. key .. " nemá žádné nahrávky" end
    if set then
        local parts = {}
        for _, part in ipairs({ "greet", "bye", "vendor", "vendorbye", "angry" }) do
            local found = 0
            for _, n in ipairs(set[part] or {}) do
                if Data() and Data()["g" .. key .. "-" .. part .. n] then found = found + 1 end
            end
            parts[#parts + 1] = ("%s %d/%d"):format(part, found, #(set[part] or {}))
        end
        out[#out + 1] = "nahrávky (nalezené / v sadě): " .. table.concat(parts, ", ")
    end
    out[#out + 1] = "anglický hlas při kliknutí: " .. (greetingsMuted and "ztlumený" or "hraje")
        .. (SpeaksCzech(id, unit) and "" or " (NPC nemá český hlas)")
    if not Voice.Enabled() then out[#out + 1] = "dabing je vypnutý" end
    if not Voice.GreetEnabled() then out[#out + 1] = "pozdravy NPC jsou vypnuté (/wowf voice greet)" end
    out[#out + 1] = "rozloučení při odchodu: " .. (Voice.FarewellEnabled() and "zapnuté" or "vypnuté (/wowf voice bye)")
        .. " - nepustí se, dokud hraje dabing questu"
    if Voice.IsPlaying() or #Voice.queue > 0 then out[#out + 1] = "právě hraje dabing nebo čeká fronta - pozdrav se nepouští" end
    local instance = Guid(unit) or id
    local wait = greetedAt[instance] and GREET_COOLDOWN - (GetTime() - greetedAt[instance])
    if wait and wait > 0 then out[#out + 1] = ("pozdravilo před chvílí, znovu nejdřív za %d s"):format(wait) end
    return out
end
