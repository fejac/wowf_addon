-- Veřejné rozhraní vyprávění a questů pro ostatní addony.
local _, ns = ...
local V = WowfCZVoice
local API = {}
WowfCZ = WowfCZ or {}
WowfCZ.API = API
WoWF = WoWF or {}
WoWF.API = API
local callbacks, active, queued = {}, {}, {}
local serial = 0
local function Copy(data)
    local out = {}
    for k, v in pairs(data or {}) do
        if type(v) ~= "table" and type(v) ~= "function" then out[k] = v end
    end
    return out
end
local events = { WOWF_NARRATION_QUEUED = true, WOWF_NARRATION_STARTED = true,
    WOWF_NARRATION_ENDED = true, WOWF_QUEST_STATE_CHANGED = true }
function API.RegisterCallback(owner, event, fn)
    if owner == nil or not events[event] or type(fn) ~= "function" then return false end
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = fn
    return true
end
function API.UnregisterCallback(owner, event)
    if callbacks[event] then callbacks[event][owner] = nil end
end
function API.UnregisterAllCallbacks(owner)
    for _, list in pairs(callbacks) do list[owner] = nil end
end
local function Emit(event, data)
    local snapshot = {}
    for owner, fn in pairs(callbacks[event] or {}) do snapshot[#snapshot + 1] = { owner, fn } end
    for _, entry in ipairs(snapshot) do
        if callbacks[event][entry[1]] == entry[2] then
            -- Each subscriber receives its own data. Its exception cannot escape into playback.
            pcall(entry[2], event, Copy(data))
        end
    end
end
local function Describe(info)
    local d = Copy(info)
    d.sourceAddon, d.language = "WowfCZ", "cs"
    d.speakerName, d.questId, d.duration = info.who, info.questID, info.length
    local base = V.BaseClip and V.BaseClip(info.clip or "") or (info.clip or ""):gsub("^[mf]%-", "")
    local kind, id, stage = base:match("^([cza])(%d+)%-(%a+)$")
    local book, page = base:match("^b(%-?%d+)%-page(%d+)$")
    if kind then
        d.sourceAddon = "WowfCZ_Kronika"
        d.contentType = kind == "c" and "chronicle" or kind == "z" and "zone" or "subzone"
        d.stage = stage
        if kind == "c" then d.chapterId = tonumber(id)
        elseif kind == "z" then d.zoneId = tonumber(id) else d.areaId = tonumber(id) end
    elseif info.part == "summary" then d.contentType, d.sourceAddon = "quest_summary", "WowfCZ_Kronika"
    elseif info.questID then
        d.contentType = "quest"
        d.stage = ({ accept = "offer", progress = "progress", complete = "complete" })[info.part] or info.part
    elseif book then
        d.contentType, d.bookId, d.page = "book", tonumber(book), tonumber(page)
        if d.bookId > 0 then d.itemId = d.bookId else d.objectId = -d.bookId end
    elseif info.part == "say" then
        d.contentType, d.npcId = "npc_speech", tonumber(base:match("^n(%d+)%-say"))
    elseif info.part == "dialog" then d.contentType = "npc_dialogue"
    elseif info.greeting then d.contentType, d.stage = "npc_greeting", info.part
    else d.contentType = info.contentType or "other" end
    if not d.text and info.questID and V.TextFor then d.text = V.TextFor(info.questID, info.part) end
    return d
end
function V.NarrationStarted(info, channel)
    channel = channel or "voice"
    serial = serial + 1
    local d = queued[info.clip] or Describe(info)
    queued[info.clip] = nil
    d = Copy(d)
    -- Metadata available only when playback starts (e.g. the speaking NPC).
    for k, v in pairs(Describe(info)) do d[k] = v end
    d.playbackId = d.playbackId or ("wowf-" .. serial)
    d.state, d.startedAt = "playing", GetTime()
    active[channel] = d
    Emit("WOWF_NARRATION_STARTED", d)
    return d.playbackId
end
function V.NarrationEnded(reason, channel)
    channel = channel or "voice"
    local d = active[channel]
    active[channel] = nil
    if d then
        d = Copy(d)
        d.state, d.reason, d.endedAt = "ended", reason or "stopped", GetTime()
        Emit("WOWF_NARRATION_ENDED", d)
    end
end
function API.GetAPIVersion() return 1 end
function API.IsNarrating() return next(active) ~= nil end
function API.GetCurrentNarration()
    local d = active.voice or active.intro
    if not d then local _, value = next(active); d = value end
    return d and Copy(d) or nil
end
function API.GetActiveNarrations()
    local out = {}
    for _, d in pairs(active) do out[#out + 1] = Copy(d) end
    return out
end
function API.GetQueue()
    local out = {}
    for _, clip in ipairs(V.queue) do
        local d = queued[clip]
        if d then out[#out + 1] = Copy(d) end
    end
    return out
end
V.Listen(function()
    local present, added = {}, {}
    for _, clip in ipairs(V.queue) do
        present[clip] = true
        if not queued[clip] then
            local info = V.Info(clip)
            if info then
                serial = serial + 1
                local d = Describe(info)
                d.playbackId, d.state = "wowf-" .. serial, "queued"
                queued[clip] = d
                added[#added + 1] = d
            end
        end
    end
    for clip, d in pairs(queued) do
        if not present[clip] then
            queued[clip] = nil
            d = Copy(d)
            d.state, d.reason, d.endedAt = "ended", "cancelled", GetTime()
            Emit("WOWF_NARRATION_ENDED", d)
        end
    end
    for _, d in ipairs(added) do Emit("WOWF_NARRATION_QUEUED", d) end
    if callbacks.WOWF_QUEST_STATE_CHANGED then Emit("WOWF_QUEST_STATE_CHANGED") end
end)

-- Volitelné rozšíření verze 1. Core a QuestObjectives se načítají až po tomto souboru.
local Quest = { version = 1 }
API.Quest = Quest

local function Ready()
    return type(WowfCZ_DB) == "table" and (not IsLoggedIn or IsLoggedIn())
end
local function ValidID(id)
    return not (issecretvalue and issecretvalue(id)) and type(id) == "number"
        and id > 0 and id <= 2147483647 and id == math.floor(id)
end
local function CanTranslate(id)
    return Ready() and ValidID(id) and ns and ns.IsEnabled and ns.IsEnabled() and WowfCZ_QuestData
end

function Quest.GetTitle(id)
    if not CanTranslate(id) then return nil end
    local data = ns.GetTranslation(id)
    return data and ns.QuestTitle(data) or nil
end

-- Vracíme jen přeložená pole. Originály a rozhodnutí, kdy odhalit závěr, zůstávají volajícímu.
local function Text(value)
    if value and value ~= "" then return ns.ExpandVariables(value) end
end
function Quest.GetText(id)
    if not CanTranslate(id) then return nil end
    local data = ns.GetTranslation(id)
    if not data then return nil end
    local result = { title = ns.QuestTitle(data) }
    if ns.QuestTextCz() then
        result.description = Text(data.Description)
        result.objective = Text(data.Objective)
        result.progress = Text(data.Progress)
        result.completion = Text(data.Reward)
    end
    if next(result) then return result end
    return nil
end

function Quest.GetObjective(id, original)
    if not CanTranslate(id) or not ns.QuestObjectiveText or not ns.ObjectivesCz()
        or (issecretvalue and issecretvalue(original)) or type(original) ~= "string" or original == "" then
        return nil
    end
    local index = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id)
    return ns.QuestObjectiveText(id, original, ValidID(index) and index or nil) or nil
end

function Quest.GetFontPath()
    return Ready() and ns and ns.UiFontPath and ns.UiFontPath() or nil
end

-- Dabing má vlastní vypínač. Jen vynechaná část dovoluje výběr napříč celým questem.
local function ValidRequest(id, part)
    return Ready() and ValidID(id) and not (issecretvalue and issecretvalue(part))
        and (part == nil or part == "accept" or part == "progress" or part == "complete")
end
function Quest.IsVoiceEnabled()
    return Ready() and V.Enabled() or false
end
function Quest.HasRecording(id, part)
    return ValidRequest(id, part) and V.FirstClip(id, part) ~= nil
end
function Quest.GetState(id, part)
    if not ValidRequest(id, part) then return nil end
    return V.QuestState(id, part)
end
function Quest.PlayNow(id, part)
    return ValidRequest(id, part) and V.Enabled() and V.PlayQuestNow(id, part) or false
end
function Quest.Queue(id, part)
    return ValidRequest(id, part) and V.Enabled() and V.QueueQuest(id, part) or false
end
function Quest.Stop(id, part)
    return ValidRequest(id, part) and V.StopQuest(id, part) or false
end
