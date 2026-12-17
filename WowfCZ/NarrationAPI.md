# Veřejné API vyprávění WoWF.cz — verze 1

API slouží pro vlastní titulky, informační panely, historii poslechu a koordinaci
zvuku ostatních addonů. Dokumentace níže popisuje implementované rozhraní verze 1.
Volitelné rozšíření [WowfCZ.API.Quest](QuestAPI.md) poskytuje překlady, stav a ovládání dabingu questů.

## Obsah

- [Zapojení do addonu](#zapojení-do-addonu)
- [Události](#události)
- [Data](#data)
- [Dotazy](#dotazy)
- [Reference funkcí a dat](#reference-funkcí-a-dat)
- [Životní cyklus a důvody ukončení](#životní-cyklus-a-důvody-ukončení)
- [Praktické příklady](#praktické-příklady)
- [Omezení a řešení potíží](#omezení-a-řešení-potíží)

## Zapojení do addonu

Veřejné rozhraní je `WowfCZ.API`, alias `WoWF.API`. Do TOC svého addonu přidej
`## OptionalDeps: WowfCZ` (nebo `Dependencies`, pokud jej vyžaduješ).
Přihlašuj se po načtení WoWF.cz; při pozdějším přihlášení lze stav načíst dotazem.
Nejde o herní události pro `Frame:RegisterEvent`, ale lokální callbacky bez síťové komunikace.

```lua
local owner = {}
local api = WowfCZ and WowfCZ.API
if api and api.GetAPIVersion() == 1 then
    api.RegisterCallback(owner, "WOWF_NARRATION_STARTED", function(event, data)
        if data.contentType == "book" then
            -- data.title, data.text, data.page
        end
    end)
    -- Při ukončení integrace:
    -- api.UnregisterAllCallbacks(owner)
end
```

Volání jsou s tečkou. Callback dostává přesně `(event, data)`, bez vlastníka.
Registrace stejného vlastníka na stejnou událost nahradí předchozí callback.
`RegisterCallback` vrací boolean. `UnregisterCallback(owner, event)` odhlásí jednu
událost, `UnregisterAllCallbacks(owner)` všechny. Vlastníka si API drží do odhlášení.
Callbacky mají být krátké a pouze pozorovat stav; nespouštěj z nich znovu přehrávač.
Výjimky callbacků jsou zachyceny, každý příjemce dostává vlastní kopii dat.

## Události

| Událost | Význam |
| --- | --- |
| `WOWF_NARRATION_QUEUED` | Nový obsah čeká ve frontě. |
| `WOWF_NARRATION_STARTED` | Hra potvrdila spuštění zvuku. |
| `WOWF_NARRATION_ENDED` | Konec přehrávání nebo zrušení čekající položky. |

`playbackId` propojuje frontu, spuštění a konec; opakované přehrání dostane nové ID.
`state` je `queued`, `playing` nebo `ended`. Konec má `reason`: `completed`,
`stopped`, `skipped`, `interrupted` (nahrazení nebo zavření obsahu) či `cancelled`
(vyřazení z fronty před spuštěním). Neúspěšný pokus o spuštění nevysílá STARTED.
Pro stav tlačítek včetně pauzy lze samostatně odebírat `WOWF_QUEST_STATE_CHANGED`.
Tento callback má prázdnou datovou tabulku. Aktuální stav získáš přes `API.Quest.GetState(questID, part)`.
Časy dokončení vycházejí z délky nahrávky a stávajících časovačů addonu;
nepotvrzují, že hráč zvuk slyšel. Reload/pád hry nelze spolehlivě oznámit.

## Data

Společná pole: `playbackId`, `contentType`, `sourceAddon`, `language = "cs"`,
`clip`, `state`; podle dostupnosti `title`, `text`, `speakerName`, `duration`,
`startedAt`, `endedAt`. Časy jsou sekundy z `GetTime()`, délka v sekundách.
Chybějící údaje jsou `nil`. Mohou být přítomna další pole; ignoruj neznámá pole a typy.

| contentType | Další údaje |
| --- | --- |
| `quest` | `questId`, `stage`: `offer`, `progress`, `complete`; případně `npcId` |
| `quest_summary` | `questId` |
| `npc_greeting` | `stage`: `greet`, `vendor`, `bye`, `vendorbye`; případně `npcId` |
| `npc_dialogue` | Text rozhovoru, případně `npcId` |
| `npc_speech` | Hláška ve světě, `npcId` |
| `book` | `bookId`, `page`; kladné ID má `itemId`, záporné `objectId` s kladnou hodnotou |
| `chronicle` | `chapterId`, `stage`: `intro` nebo `outro` |
| `zone` | `zoneId` (UI map ID), `stage` |
| `subzone` | `areaId` (Area ID), `stage` |
| `intro` | Úvodní video/scéna, `raceId` |
| `player_error` | Hláška postavy, `voiceId` |
| `other` | Další obsah společného přehrávače |

Questy, knihy a Kronika používají společnou frontu. Úvody a hlášky postavy mohou
hrát současně s ní, proto API sleduje i souběžná přehrávání.

## Dotazy

- `GetAPIVersion()` vrací `1`.
- `IsNarrating()` vrací, zda běží některé sledované přehrávání.
- `GetCurrentNarration()` vrací kopii aktuálního obsahu nebo `nil`; přednost má
  společný přehrávač, potom úvod, potom hláška postavy.
- `GetActiveNarrations()` vrací kopie všech aktuálních přehrávání (pořadí není zaručeno).
- `GetQueue()` vrací kopie čekajících položek v pořadí přehrání.

Tyto dotazy nemění přehrávání ani nastavení zvuku. `WowfCZVoice.Listen` zůstává interním rozhraním.

## Reference funkcí a dat

### Pořadí načítání a registrace

Příklad doplnění vlastního `.toc`:

```text
## OptionalDeps: WowfCZ
MyAddon.lua
```

Pokud již `OptionalDeps` existuje, doplň `WowfCZ` do seznamu. Ostatní hlavičky,
zejména `Interface`, ponech podle svého addonu a podporovaného klienta.
S touto závislostí může být registrace přímo v `MyAddon.lua`.

| Funkce | Výsledek |
| --- | --- |
| `RegisterCallback(owner, event, fn)` | `true` při registraci, `false` pro vlastníka `nil`, neznámou událost nebo callback, který není funkcí. |
| `UnregisterCallback(owner, event)` | Odhlásí jednu událost, nemá návratovou hodnotu. |
| `UnregisterAllCallbacks(owner)` | Odhlásí všechny události vlastníka, nemá návratovou hodnotu. |

Jako vlastníka používej stabilní tabulku uloženou v modulu. Při odhlášení musíš
předat tutéž tabulku, nikoliv novou `{}`. Pořadí volání různých odběratelů není
zaručené. Pokud potřebuješ metodu objektu, předej ji přes obal:

```lua
local api = WowfCZ and WowfCZ.API
local owner = {}

function owner:OnNarration(event, data)
    print(event .. ": " .. (data.title or data.clip))
end

if api and api.GetAPIVersion() == 1 then
    api.RegisterCallback(owner, "WOWF_NARRATION_STARTED", function(event, data)
        owner:OnNarration(event, data)
    end)
    -- Při vypnutí vlastního modulu:
    -- api.UnregisterCallback(owner, "WOWF_NARRATION_STARTED")
    -- api.UnregisterAllCallbacks(owner)
end
```

Veřejné funkce voláš s tečkou: `api.GetQueue()`, nikoliv `api:GetQueue()`.
Vlastní metodu `owner:OnNarration(...)` naopak voláš s dvojtečkou podle běžných
pravidel Lua. API samo vlastníka callbacku jako argument neposílá.

### Společná pole podrobně

| Pole | Typ | Význam |
| --- | --- | --- |
| `playbackId` | string | ID jednoho zařazení/přehrání. |
| `contentType` | string | Typ obsahu z přehledu výše. |
| `sourceAddon` | string | `WowfCZ` nebo `WowfCZ_Kronika`; nejde o název balíčku zvukových souborů. |
| `language` | string | V této verzi `cs`. |
| `clip` | string | Klíč nahrávky; pro filtrování upřednostni strukturovaná metadata. |
| `state` | string | `queued`, `playing` nebo `ended`. |
| `title` | string nebo nil | Název obsahu nebo náhradní označení. |
| `text` | string nebo nil | Dostupný text/titulky; není zaručený pro všechny nahrávky. |
| `speakerName` | string nebo nil | Jméno mluvčího, pokud je známé. |
| `duration` | number nebo nil | Délka nahrávky v sekundách podle dat; může být i `0`. |
| `startedAt` | number nebo nil | Čas úspěšného spuštění z `GetTime()`. |
| `endedAt` | number nebo nil | Čas konce z `GetTime()`, pouze u `ENDED`. |
| `reason` | string nebo nil | Důvod konce, pouze u `ENDED`. |

Časy nejsou kalendářní datum ani Unix timestamp. Uplynulý čas odhadneš jako
`GetTime() - data.startedAt`. Metadata při `STARTED` mohou být bohatší než při
`QUEUED`, například o aktuální NPC.

### ID a metadata specifická pro typ obsahu

| Pole | Typ | Význam |
| --- | --- | --- |
| `questId` | number | ID questu, také u jeho shrnutí. |
| `npcId` | number | ID NPC, pokud je dostupné; u živého rozhovoru se může doplnit až při spuštění. |
| `stage` | string | Fáze questu, druh pozdravu nebo část vyprávění podle typu obsahu. |
| `bookId` | number | Kladné ID předmětu nebo záporné ID herního objektu. |
| `itemId` | number | Kladné ID předmětu u knihy z předmětu. |
| `objectId` | number | Kladné ID objektu u knihy z herního objektu. |
| `page` | number | Číslo právě čtené stránky. |
| `chapterId` | number | ID kapitoly Kroniky. |
| `zoneId` | number | UI map ID lokace. |
| `areaId` | number | Area ID podlokace; jde o jiný druh ID než `zoneId`. |
| `raceId` | number | ID rasy úvodního videa/scény. |
| `voiceId` | number | Druh hlasové hlášky postavy. |

Nepoužitelná pole nejsou vyplněná: podlokace nemá automaticky `zoneId`, kniha
nemá současně `itemId` a `objectId`. Čtený předmět používá typ `book`;
samostatný `contentType = "item"` tato verze nevysílá.

Mohou se objevit také původní pole přehrávače jako `questID`, `who`, `length`,
`part`, `npc` nebo `greeting`. Pro integraci používej popsaná veřejná pole.
Zejména `npc` není ID NPC a `part` nemusí být totéž jako `stage`.

### Příklad dat při spuštění questu

Hodnoty jsou ilustrační; volitelná pole mohou ve skutečné události chybět.

```lua
{
    playbackId = "wowf-12",
    contentType = "quest",
    sourceAddon = "WowfCZ",
    language = "cs",
    clip = "456-accept",
    state = "playing",
    questId = 456,
    stage = "offer",
    npcId = 789,
    speakerName = "Jméno NPC",
    title = "Název úkolu",
    text = "Právě předčítaný text…",
    duration = 24.5,
    startedAt = 12345.6,
}
```

## Životní cyklus a důvody ukončení

```text
Okamžité přehrání:       STARTED → ENDED
Přehrání z fronty:       QUEUED → STARTED → ENDED
Vyřazení před spuštěním: QUEUED → ENDED (reason = "cancelled")
Neúspěšný přímý pokus:   žádné STARTED
```

`playbackId` označuje jedno přehrání, zatímco `clip` označuje nahrávku.
ID nerozebírej a nepoužívej jako trvalý klíč napříč relacemi: po reloadu se
čítač resetuje. Události se novému odběrateli zpětně neopakují. Po registraci
načti již aktivní obsah pomocí `GetActiveNarrations()`.

Fronta se sleduje při oznámeních změn stávajícího přehrávače, včetně Kroniky.
`QUEUED` nezaručuje, že položka začne hrát. Pořadí událostí různých položek
nepovažuj za transakční snímek celé fronty; její aktuální pořadí čti přes `GetQueue()`.

| `reason` | Co znamená v aktuální implementaci |
| --- | --- |
| `completed` | Doběhl časovač délky nahrávky. |
| `stopped` | Zastavení společného přehrávače; také zastavení či nahrazení úvodu jeho vlastním přehrávačem. |
| `skipped` | Ukončení přes funkci Další. Tuto cestu používá i zavření některých questových/NPC dialogů a jejich ovládání. |
| `interrupted` | Ostatní přerušení společného přehrávače, například nahrazení jiným klipem nebo zavření knihy. |
| `cancelled` | Odebrání čekající položky před spuštěním, včetně odebrání při neúspěšném pokusu o přehrání. |

Důvod popisuje cestu ukončení přehrávače, nikoliv přesnou akci hráče.
`skipped` tedy nemusí znamenat výslovné kliknutí na Další. Zrušená položka,
která nezačala hrát, nemá `startedAt`. Verze 1 nemá důvod `error` ani samostatnou
událost chyby přehrání.

Dotazy vracejí snímek v okamžiku volání, uložené tabulky se samy neaktualizují.
`IsNarrating()` je `false`, pokud je jen neprázdná fronta a žádná aktivní nahrávka.
`GetActiveNarrations()` i `GetQueue()` vracejí při prázdném stavu `{}`.
Úvody a hlášky postavy nepatří do společné fronty. `GetQueue()` obsahuje jen
rozpoznané čekající položky, které API zachytilo při oznámení změny přehrávače.

## Praktické příklady

Příklady jsou samostatné varianty. Každá předpokládá závislost v TOC z úvodu.
Výpisy pomocí `print` můžeš nahradit vlastním rozhraním.

### Sledování pouze knih a jejich stránek

```lua
local api = WowfCZ and WowfCZ.API
local owner = {}
if api and api.GetAPIVersion() == 1 then
    api.RegisterCallback(owner, "WOWF_NARRATION_STARTED", function(event, data)
        if data.contentType ~= "book" then return end
        print((data.title or "Kniha") .. " — strana " .. tostring(data.page or "?"))
        if data.text and data.text ~= "" then print(data.text) end
        if data.itemId then
            print("Předmět: " .. data.itemId)
        elseif data.objectId then
            print("Herní objekt: " .. data.objectId)
        end
    end)
end
```

Každá stránka je samostatná položka. `ENDED` stránky neznamená, že byla dočtená
celá kniha.

### Rozlišení zadání questu, shrnutí a podlokace

```lua
local api = WowfCZ and WowfCZ.API
local owner = {}
if api and api.GetAPIVersion() == 1 then
    api.RegisterCallback(owner, "WOWF_NARRATION_STARTED", function(event, data)
        if data.contentType == "quest" and data.stage == "offer" then
            print("Zadání questu #" .. tostring(data.questId))
        elseif data.contentType == "quest_summary" then
            print("Shrnutí questu #" .. tostring(data.questId))
        elseif data.contentType == "subzone" then
            print("Podlokace: " .. (data.title or tostring(data.areaId)))
        end
    end)
end
```

### Vlastní jednoduché titulky

Příklad vytvoří textový panel. Po každé změně znovu načítá aktuální stav,
takže konec jedné hlášky neschová text jiného stále aktivního přehrávání.
Při souběhu dává přednost stejnému obsahu jako `GetCurrentNarration()`.

```lua
local api = WowfCZ and WowfCZ.API
if api and api.GetAPIVersion() == 1 then
    local owner = {}
    local panel = CreateFrame("Frame", nil, UIParent)
    panel:SetSize(600, 100)
    panel:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 160)
    local label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetAllPoints(panel)
    label:SetJustifyH("CENTER")

    local function Refresh()
        local data = api.GetCurrentNarration()
        if data and data.text and data.text ~= "" then
            label:SetText((data.speakerName or data.title or "Vypravěč") .. "\n" .. data.text)
            panel:Show()
        else
            panel:Hide()
        end
    end

    api.RegisterCallback(owner, "WOWF_NARRATION_STARTED", Refresh)
    api.RegisterCallback(owner, "WOWF_NARRATION_ENDED", Refresh)
    Refresh() -- Zachytí i obsah spuštěný před registrací.
end
```

Panel zobrazuje celý dostupný text. API nedodává průběžné události po slovech
ani časování jednotlivých titulků. Panel pod `UIParent` se při herním videu může
skrýt spolu s ním. Delší text může vyžadovat vlastní posouvání nebo větší panel.

### Evidence souběžných přehrávání podle playbackId

```lua
local api = WowfCZ and WowfCZ.API
local owner, playing = {}, {}
if api and api.GetAPIVersion() == 1 then
    local function Started(event, data)
        playing[data.playbackId] = data
    end
    local function Ended(event, data)
        playing[data.playbackId] = nil
        if data.reason == "completed" then
            print("Dohrálo: " .. (data.title or data.clip))
        elseif data.reason == "cancelled" then
            print("Vyřazeno před spuštěním: " .. data.clip)
        end
    end
    api.RegisterCallback(owner, "WOWF_NARRATION_STARTED", Started)
    api.RegisterCallback(owner, "WOWF_NARRATION_ENDED", Ended)
    for _, data in ipairs(api.GetActiveNarrations()) do
        playing[data.playbackId] = data
    end
end
```

Konce nepáruj jen podle `questId`, NPC nebo `clip`: stejný obsah může být puštěný
opakovaně. `playbackId` rozlišuje jednotlivá přehrání.

### Výpis fronty a odhad uplynulého času

```lua
local api = WowfCZ and WowfCZ.API
if api and api.GetAPIVersion() == 1 then
    for index, data in ipairs(api.GetQueue()) do
        print(index .. ". " .. (data.title or data.clip) .. " [" .. data.contentType .. "]")
    end

    local data = api.GetCurrentNarration()
    if data and data.startedAt then
        local elapsed = math.max(0, GetTime() - data.startedAt)
        if data.duration and data.duration > 0 then
            elapsed = math.min(elapsed, data.duration)
            print(string.format("%.1f / %.1f s", elapsed, data.duration))
        else
            print(string.format("%.1f s od spuštění", elapsed))
        end
    end
end
```

Pro průběžný ukazatel výpočet opakuj ve vlastním omezeném `OnUpdate` nebo
časovači. Jde o odhad času, nikoliv dotaz na skutečnou pozici zvukového souboru.

## Omezení a řešení potíží

- **Callbacky běží synchronně.** Udržuj je krátké. Zachycení výjimky nezabrání
  zpomalení hry dlouhým výpočtem nebo nekonečnou smyčkou.
- **Výjimky jsou zachycené přes `pcall`.** API je samo nevypisuje; při vývoji
  si vlastní callback diagnostikuj ve svém addonu.
- **Z callbacku neovládej interní přehrávač.** Rekurzivní spouštění nebo
  zastavování přes `WowfCZVoice` není podporovaným použitím veřejného API.
- **Dokončení je časované podle dat.** Společný přehrávač používá délku + 0,3 s,
  úvod kontroluje konec po délce + 1 s, hlášky postavy používají délku z dat
  nebo náhradní 1 s. `completed` nepotvrzuje, že hráč zvuk skutečně slyšel.
- **Pozastavení není podporované.** `PAUSED` a `RESUMED` nelze registrovat.
  Změna hlasitosti není pozastavení přehrávání.
- **Reload, odhlášení nebo pád nemusí dodat koncové oznámení.** Aktivní stav
  neuchovávej jako trvalý záznam; v nové relaci jej načti znovu.
- **Data jsou samostatné snímky s jednoduchými poli.** Jejich změna neovlivní
  přehrávač ani ostatní příjemce. Text nebo konkrétní ID ale mohou chybět.

| Příznak | Co zkontrolovat |
| --- | --- |
| `WowfCZ.API` je `nil` | WoWF.cz musí být zapnuté, podporovat toto API a načíst se před tvým modulem. Zkontroluj závislost v TOC. |
| Registrace vrací `false` | Název podporované události, vlastníka odlišného od `nil`, funkci callbacku a volání s tečkou. |
| Callback neběží | Používáš `RegisterCallback`, nikoliv `Frame:RegisterEvent`? Byl registrovaný včas? Nevzniká uvnitř zachycená chyba? |
| Nevidím obsah, který již hraje | Události se nepřehrávají zpětně. Po registraci zavolej `GetActiveNarrations()`. |
| `ENDED` přišlo bez mého `STARTED` | Může jít o zrušenou frontu nebo obsah spuštěný před registrací. Zkontroluj `reason` a `startedAt`. |
| Chybí text nebo NPC | Tyto údaje nejsou vždy dostupné. Ošetři `nil` a zobraz náhradní název. |
| Odhlášení nefunguje | Použij stejný objekt `owner` jako při registraci. |

Veřejná integrace používá `WowfCZ.API`. `WowfCZVoice.Listen` a pomocné funkce
přehrávače jsou interní implementace, nikoliv další podporované veřejné rozhraní.
