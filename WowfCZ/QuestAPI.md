# WoWF.cz quest API for WoW addons

Use `WowfCZ.API.Quest` to show Czech quest text and play Czech recordings in your own journal,
tracker or quest dialog. Everything runs locally in the game client. No account or network calls are required.

Add `WowfCZ` to your TOC's optional dependencies. Keep any existing entries.

```toc
## OptionalDeps: WowfCZ
```

Check for the module at `PLAYER_LOGIN` or later. Older builds may have the narration API without
the quest module. Use dot calls and numeric quest IDs, including for completed quests.

```lua
local api = WowfCZ and WowfCZ.API
local q = api and api.Quest
if not q or q.version ~= 1 then return end
-- Continue initializing only this optional integration.
```

## Journal and tracker

Resolve translations when rendering. Keep the original text for search, NPC and item matching,
directions, links and saved history. Read each step by its own quest ID. Only substitute fields
the player can already see, especially completion text.

```lua
local function displayStep(step)
    local t = q.GetText(step.questID) or {}
    return {
        title = t.title or step.title,
        description = step.description and (t.description or step.description),
        objective = step.objective and (t.objective or step.objective),
        progress = step.progress and (t.progress or step.progress),
        completion = step.completion and (t.completion or step.completion),
    }
end

local function trackerText(questID, originalTitle, row)
    local title = q.GetTitle(questID) or originalTitle
    local line = q.GetObjective(questID, row.text) or row.text
    return title, line
end
```

| Dot call | Result |
| --- | --- |
| `q.GetTitle(id)` | Czech title or `nil`. Suitable for list rows. |
| `q.GetText(id)` | Fresh table with optional `title`, `description`, `objective` (full instructions), `progress` and `completion` (turn-in dialogue). Returns `nil` when no field is available. |
| `q.GetObjective(id, original)` | One short tracker line or `nil`. Pass the plain original string before markup. Counts such as `2/7` are retained. Keep the game's completion flags and numeric counters. |
| `q.GetFontPath()` | Path to the player's configured WoWF.cz UI font, or `nil`. Useful if your font lacks Czech glyphs. |

These lookups respect the player's translation switch and separate language choices for titles,
quest text and tracker lines. Player name, class, race and grammatical gender are expanded in
quest text. Use a per-field fallback and refresh on redraw. Avoid saving the translated result.

## Voice buttons

The optional second argument `part` is one of `"accept"`, `"progress"` or `"complete"`.
An explicit part never substitutes another recording. A missing pack or unavailable clip is safe.
Text and voice preferences are independent.

| Dot call | Result |
| --- | --- |
| `q.IsVoiceEnabled()` | Whether the player has enabled WoWF.cz voice playback. |
| `q.HasRecording(id, part)` | Whether a recording is available in the loaded packs, independent of the voice switch. |
| `q.GetState(id, part)` | `"playing"`, `"paused"`, `"queued"` or `nil`. The second return value for a queued clip is its 1-based position. |
| `q.PlayNow(id, part)` | Interrupts current playback and starts the requested recording. Returns a boolean. |
| `q.Queue(id, part)` | Requests playback through the normal queue. Starts when idle, respects pause and avoids duplicate clips. A true result acknowledges the request, including an already queued clip. |
| `q.Stop(id, part)` | Skips a playing match, discards a paused match or removes matching queued clips. Returns false if nothing matched. |

Omit `part` for a general journal button. Availability and queueing use the first available part
in accept, progress, complete order. PlayNow prefers an already queued part of that quest.
GetState and Stop check playing, paused and queued matches in that order. Pass an explicit
part to control a single stage. The older narration event field `stage = "offer"` corresponds to `"accept"`.

```lua
-- Call from a user click with WoWF.cz selected as the voice provider.
local function toggle(questID, moment)
    if q.GetState(questID, moment) then
        return q.Stop(questID, moment)
    end
    if not q.IsVoiceEnabled() or not q.HasRecording(questID, moment) then
        return false
    end
    return q.PlayNow(questID, moment)
end
```

WoWF.cz already handles automatic quest narration. Use one voice provider per action to avoid double playback.
For a non-interrupting button use `q.Queue` in place of `q.PlayNow`.

## Refreshing buttons

Register once. The callback is a signal to re-read state, including on pause or queue changes.
It can fire more than once for an action and carries no quest data. Keep it read-only.

```lua
local owner = {}
api.RegisterCallback(owner, "WOWF_QUEST_STATE_CHANGED", function()
    ns.RefreshVoiceButtons(false) -- Example from Farsight
end)
ns.RefreshVoiceButtons(false)

-- When disabling the integration, use the same owner.
-- api.UnregisterAllCallbacks(owner)
```

For detailed playback events see the [narration API](NarrationAPI.md).
