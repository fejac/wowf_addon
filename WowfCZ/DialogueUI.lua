----------------------------------------------------------------------
-- Most k addonu DialogueUI (cizí addon, není součástí WoWF.cz). Když ho hráč má, DialogueUI nahradí
-- herní okno questu - tenhle soubor mu přes jeho API (DialogueUIAPI) předá český text a dabing.
-- Bez DialogueUI se nic neděje. Vypnout: nastavení WoWF.cz > DialogueUI, nebo /wowf dialogueui off.
-- Dabing pouští dál Core (OnQuestEvent) - DialogueUI jen dostane vědět, že nahrávka existuje, a jeho
-- tlačítko přehrát / zastavit ovládá stejný přehrávač. Navrhl uživatel addonu, upraveno.
----------------------------------------------------------------------

local ADDON_NAME, ns = ...

local DUI = {}
ns.DialogueUI = DUI

local NAME = "WoWF.cz"
local PART = { detail = "accept", progress = "progress", completion = "complete" }
local AUTOPLAY_DELAY = 0.5

local registeredText, registeredVO = false, false
local leftNpcAt = 0  -- kdy hráč naposled zavřel okno NPC
local automaticStop -- DialogueUI před automatickým přehráním volá také stopPlaying

----------------------------------------------------------------------
-- Detekce
----------------------------------------------------------------------

function DUI.Available()
    return (DialogueUIAPI and type(DialogueUIAPI.SetTranslator) == "function") and true or false
end

function DUI.Enabled()
    return (WowfCZ_DB.dialogueUI ~= false and DUI.Available()) and true or false
end

-- DialogueUI si okno questu bere tak, že herní QuestFrame odregistruje z událostí
function DUI.FramesTaken()
    if not (DUI.Available() and QuestFrame and QuestFrame.IsEventRegistered) then return false end
    return not QuestFrame:IsEventRegistered("QUEST_DETAIL")
end

----------------------------------------------------------------------
-- Text questu
----------------------------------------------------------------------

local function Paragraphs(text)
    local out = {}
    for piece in text:gmatch("[%C]+") do
        if piece ~= " " then out[#out + 1] = piece end
    end
    return out
end

-- DialogueUI stránkuje podle odstavců originálu: český text s víc odstavci se přebytkem slije do posledního
local function Align(czech, english)
    if not (czech and english) then return czech end
    local en, cz = Paragraphs(english), Paragraphs(czech)
    if #en == 0 or #cz <= #en then return czech end
    local out = {}
    for i = 1, #en - 1 do out[i] = cz[i] end
    out[#en] = table.concat(cz, " ", #en, #cz)
    return table.concat(out, "\n\n")
end

local function English(fn)
    if type(fn) ~= "function" then return nil end
    local ok, text = pcall(fn)
    return (ok and text and text ~= "") and text or nil
end

local function QuestData(questID)
    if not (DUI.Enabled() and ns.IsEnabled()) then return nil end
    local data = WowfCZ_QuestData and WowfCZ_QuestData[questID]
    if not data then return nil end
    -- jazyk názvu a textu podle nastavení WoWF.cz (stránka Jazyk); anglicky = originál ze hry
    local expand, textCz = ns.ExpandVariables, ns.QuestTextCz()
    local function Text(czField, getter)
        local english = English(getter)
        if not textCz or not data[czField] then return english end
        return Align(expand(data[czField]), english)
    end
    -- DialogueUI bez názvu překlad nezobrazí - když český chybí (nebo je název anglicky), dáme anglický
    local title = ns.CzTitle(data) or English(GetTitleText) or ""
    -- Štítek [NEW] z Forever Quests (viz FQTag v Core); hlavička okna se kreslí dřív než text
    -- questu, takže z ní poznáme i nové questy s nízkým ID
    local header = DUIQuestFrame and DUIQuestFrame.FrontFrame and DUIQuestFrame.FrontFrame.Header
    ns.FQLearn(questID, header and header.Title and header.Title:GetText())
    title = ns.FQTag(questID, title, "enableGossip")
    return {
        title = title,
        description = Text("Description", GetQuestText),
        objective = Text("Objective", GetObjectiveText),
        progress = Text("Progress", GetProgressText),
        completion = Text("Reward", GetRewardText),
    }
end

----------------------------------------------------------------------
-- Dabing (jen questy, pozdravy v gossipu DialogueUI nedostane)
----------------------------------------------------------------------

local function Clip(kind, id, arg1)
    local V = WowfCZVoice
    if kind ~= "quest" or not (V and V.Enabled() and id and PART[arg1]) then return nil end
    return V.ClipForPart(id, PART[arg1])
end

local function DoesFileExist(kind, id, arg1)
    return Clip(kind, id, arg1) ~= nil
end

-- Do fronty: hraje-li už tenhle klip (pustil ho Core při otevření questu), nechá ho dohrát
local function PlayFile(kind, id, arg1)
    local clip = Clip(kind, id, arg1)
    if clip then WowfCZVoice.QueueClip(clip) end
end

-- Zavření okna řeší Core (Voice.OnQuestClosed: přijatý quest dohraje, jinak podle nastavení).
-- Zastavit hned jen na pokyn hráče v DialogueUI; odložené, protože DialogueUI může volat dřív než QUEST_FINISHED.
-- DialogueUI volá stopPlaying i ze svého OnHide - po odevzdání až po zpracování QUEST_FINISHED, klidně o 0,5-1,5 s
-- později. To se ignoruje (okno už je skryté), jinak by to utnulo odevzdání NPC i frontu (shrnutí v Kronice).
local function StopPlaying()
    if automaticStop then automaticStop = nil; return end
    if not (DUIQuestFrame and DUIQuestFrame:IsShown()) then return end
    local askedAt = GetTime()
    C_Timer.After(0.2, function()
        if leftNpcAt >= askedAt - 0.1 then return end
        if WowfCZVoice then WowfCZVoice.Stop() end
    end)
end

-- RequestPlayingVoiceoverExternal(true) volá synchronně getAutoPlayDelay a pak
-- stopPlaying. Tento stop patří přechodu na další dialog, nikoli kliknutí hráče.
-- Po tomto průchodu token zahodíme i tehdy, kdyby jiná verze DialogueUI stop nevolala.
local function AutoPlayDelay()
    local token = {}
    automaticStop = token
    C_Timer.After(0, function()
        if automaticStop == token then automaticStop = nil end
    end)
    return AUTOPLAY_DELAY
end

local function IsPlaying()
    return WowfCZVoice and WowfCZVoice.IsPlaying() or false
end

----------------------------------------------------------------------
-- Zbytek okna DialogueUI česky (tlačítka, text NPC, hlášky, tooltip ikony překladu).
-- Na tohle API DialogueUI nemá, napojujeme se na metody jeho okna.
----------------------------------------------------------------------

local function Active()
    return DUI.Enabled() and ns.IsEnabled()
end

-- Český font na řádek DialogueUI; velikost z jeho font objektu (mění se v jeho nastavení)
local function CzechFont(fs, fallbackSize)
    fs.__wowfDuiObj = fs.__wowfDuiObj or fs:GetFontObject()
    local _, size, flags = (fs.__wowfDuiObj or fs):GetFont()
    fs:SetFont(ns.FontPath(), size or fallbackSize, flags or "")
end

local function RestoreFont(fs)
    if fs.__wowfDuiObj then fs:SetFontObject(fs.__wowfDuiObj) end
end

-- Projde všechny rámce; chyba na jednom (zakázané rámce apod.) nezastaví ostatní
local function ForEachFrame(fn)
    if not EnumerateFrames then return end
    local f = EnumerateFrames()
    while f do
        pcall(fn, f)
        f = EnumerateFrames(f)
    end
end

-- Tlačítka (Přijmout, Odmítnout, Sbohem…): popisky nastavuje SetButtonText z DUIDialogOptionButtonMixin.
-- Mixin se do tlačítka kopíruje při vytvoření a Přijmout / Odmítnout vznikají už při načtení DialogueUI,
-- proto obalujeme i každé tlačítko, které si okno vyzvedne (Acquire…Button).
-- Volby rozhovoru NPC: DialogueUI je kreslí přes SetGossip -> SetButtonText("1. text"), háček Core
-- na herní GossipFrame je nevidí. Klávesu před textem necháme, přeložíme zbytek.
local function GossipOptionCz(self, name)
    if self.type ~= "gossip" or not (ns.OptionTranslation and ns.GossipOptionsCz and ns.GossipOptionsCz()) then
        return nil
    end
    local key, text = name:match("^(%d+%. )(.+)$")
    if not key then key, text = "", name end
    local cz = ns.OptionTranslation(ns.GetNpcID(), text)
    return cz and (key .. ns.ExpandVariables(cz)) or nil
end

local function ButtonSetText(orig)
    return function(self, name, ...)
        local fs = self.Name
        local cz = Active() and type(name) == "string"
            and (ns.QuestUICz() and ns.UI_CZ[name] or GossipOptionCz(self, name))
        if fs and fs.GetFontObject then
            if cz then CzechFont(fs, 14) else RestoreFont(fs) end
        end
        return orig(self, cz or name, ...)
    end
end

local wrappedButtons = setmetatable({}, { __mode = "k" }) -- naše obaly, ať nebalíme dvakrát
local function PatchButton(b)
    if type(b) ~= "table" or type(b.SetButtonText) ~= "function" or wrappedButtons[b.SetButtonText] then return end
    local wrapped = ButtonSetText(b.SetButtonText)
    wrappedButtons[wrapped] = true
    b.SetButtonText = wrapped
end

local function HookButtons(f)
    if type(DUIDialogOptionButtonMixin) == "table" then PatchButton(DUIDialogOptionButtonMixin) end
    PatchButton(f.AcceptButton)
    PatchButton(f.ExitButton)
    for _, method in ipairs({ "AcquireAcceptButton", "AcquireExitButton", "AcquireOptionButton" }) do
        local orig = f[method]
        if type(orig) == "function" then
            f[method] = function(self, ...)
                local b = orig(self, ...)
                PatchButton(b)
                return b
            end
        end
    end
end

-- Text NPC v rozhovoru (gossip, pozdrav s nabídkou questů) kreslí DialogueUI přes FormatParagraph.
-- Přeložený kreslíme jeho vlastním FormatDualParagraph (český font, respektuje "zobrazit originál").
local function NpcTranslation(shown)
    if not ns.NpcTextCz() then return nil end
    local npcID = ns.GetNpcID()
    if issecretvalue and issecretvalue(shown) then return nil end
    local name = UnitName("npc")
    if name and not (issecretvalue and issecretvalue(name)) then
        local prefix = name .. ": " -- DialogueUI umí před text přidat "Jméno: "
        if shown:sub(1, #prefix) == prefix then shown = shown:sub(#prefix + 1) end
    end
    -- FormatParagraph kreslí i texty questů - bereme jen aktuální text rozhovoru / pozdravu
    local greeting = GetGreetingText and GetGreetingText()
    if shown ~= ns.GossipText() and shown ~= greeting then return nil end
    -- DialogueUI zpracuje GOSSIP_SHOW dřív než Core, stav rozhovoru může být z minulé obrazovky
    local g, first = ns.Gossip, nil
    if g.npcID == npcID and g.text == shown then
        first = g.first
    else
        first = npcID ~= g.npcID or not g.via
    end
    return ns.NpcTextTranslation(npcID, shown, first)
end

local function HookGossipText(f)
    if not (f.FormatParagraph and f.FormatDualParagraph) then return end
    local origFormat, busy = f.FormatParagraph, false
    f.FormatParagraph = function(self, offsetY, text, ...)
        if busy or not Active() or type(text) ~= "string" or text == "" then
            return origFormat(self, offsetY, text, ...)
        end
        local ok, cz = pcall(NpcTranslation, text)
        if not ok or not cz or cz == "" then return origFormat(self, offsetY, text, ...) end
        busy = true -- FormatDualParagraph v nouzi sám volá FormatParagraph
        local r = { pcall(self.FormatDualParagraph, self, offsetY, text, ns.ExpandVariables(cz)) }
        busy = false
        if not r[1] then return origFormat(self, offsetY, text, ...) end
        return unpack(r, 2)
    end
end

-- Hlášky vpravo nahoře po přijetí / odevzdání; formáty si DialogueUI vzal z ERR_QUEST_* při načtení
local ALERT_CZ = {
    ["Quest accepted: %s"] = "Úkol přijat: %s",
    ["%s completed."] = "Úkol %s dokončen.",
}

local function HookAlertFrame(f)
    if not (type(f.DisplayQuestMessage) == "function" and type(f.QueueMessage) == "function"
        and type(f.DisplayMessage) == "function") or f.__wowfHooked then return end
    f.__wowfHooked = true
    local origQuest, origDisplay = f.DisplayQuestMessage, f.DisplayMessage
    f.DisplayQuestMessage = function(self, questID, fmt, ...)
        local cz = Active() and ns.QuestUICz() and ALERT_CZ[fmt]
        if not cz then return origQuest(self, questID, fmt, ...) end
        local data = ns.GetTranslation(questID)
        local title = data and ns.CzTitle(data)
        if not title then return origQuest(self, questID, cz, ...) end -- anglický název
        return self:QueueMessage(cz:format(title), (...))
    end
    -- font DialogueUI neumí ř, ě… - hlášky s diakritikou kreslíme českým
    f.DisplayMessage = function(self, message, ...)
        local czech = Active() and type(message) == "string" and message:find("[\128-\255]")
        for _, r in ipairs({ self:GetRegions() }) do
            if r.GetObjectType and r:GetObjectType() == "FontString" then
                if czech then CzechFont(r, 14) else RestoreFont(r) end
            end
        end
        return origDisplay(self, message, ...)
    end
end

-- Tooltip ikony překladu: texty jsou v soukromé lokalizaci DialogueUI; řádek se zdrojem vynecháváme
local TOOLTIP_CZ = {
    ["Left click to hide the translation."] = "Levým kliknutím skryješ překlad.",
    ["Left click to show the translation."] = "Levým kliknutím zobrazíš překlad.",
    ["Right click to hide original texts."] = "Pravým kliknutím skryješ původní text.",
    ["Right click to show original texts."] = "Pravým kliknutím zobrazíš původní text.",
}

local function TooltipText(text)
    if type(text) ~= "string" then return nil end
    return TOOLTIP_CZ[text]
end

-- Tooltip je bezejmenný rámec; fontStrings zakládá až při prvním zobrazení, hledáme proto podle
-- ShowFrame/HideFrame/grid (má je hned) a dokud ho nenajdeme, zkoušíme to znovu
local tooltipsHooked = false
local function HookTooltip(f)
    if not (type(f.AddLeftLine) == "function" and f.ShowFrame and f.HideFrame and f.grid) or f.__wowfHooked then return end
    f.__wowfHooked, tooltipsHooked = true, true
    local orig = f.AddLeftLine
    f.AddLeftLine = function(self, text, ...)
        -- řádek "Source: <název překladače z registrace>" v tooltipu nechceme
        if type(text) == "string" and text:find("^Source: ") then return nil end
        local cz = TooltipText(text)
        local fs = orig(self, cz or text, ...)
        if cz and fs and fs.SetFont then
            local _, size, flags = fs:GetFont()
            fs:SetFont(ns.FontPath(), size or 12, flags or "")
            fs.sizeIndex = nil -- DialogueUI pak řádku při dalším použití vrátí svůj font
        end
        return fs
    end
end

-- Anglický název v hlavičce: štítek [NEW], kdyby ho tam Forever Quests nedal (jeho háček běží dřív,
-- FQTag štítek nezdvojí)
local function TagHeader(self)
    local fs = self.FrontFrame and self.FrontFrame.Header and self.FrontFrame.Header.Title
    local questID = GetQuestID and GetQuestID()
    local shown = fs and fs:GetText()
    if not (questID and questID ~= 0 and type(shown) == "string") then return end
    ns.FQLearn(questID, shown)
    local tagged = ns.FQTag(questID, shown, "enableGossip")
    if tagged ~= shown then fs:SetText(tagged) end
end

local windowHooked = false
local function HookWindow()
    local f = DUIQuestFrame
    if windowHooked or type(f) ~= "table" then return end
    windowHooked = true
    local Safe = ns.Safe

    -- Ve výchozím stavu jen čeština (DialogueUI jinak ukazuje i originál). Jen poprvé -
    -- když si hráč originál pak zapne pravým klikem na ikonu překladu, necháme mu to.
    if type(DialogueUI_DB) == "table" and not WowfCZ_DB.duiOriginalDefaultSet then
        DialogueUI_DB.TranslatorShowOriginalText = false
        WowfCZ_DB.duiOriginalDefaultSet = true
    end

    -- Přijetí questu: AcceptQuest si DialogueUI uložil dřív, než ho dabing obalil, takže háček
    -- dabingu nezabere - značíme přes metodu okna, kterou DialogueUI volá těsně před AcceptQuest()
    if WowfCZVoice and WowfCZVoice.MarkHandled and f.SetAcceptCurrentQuest then
        hooksecurefunc(f, "SetAcceptCurrentQuest", Safe("dabing", WowfCZVoice.MarkHandled))
    end

    Safe("DialogueUI tlačítka", HookButtons)(f)
    Safe("DialogueUI rozhovor", HookGossipText)(f)
    Safe("DialogueUI hlášky", ForEachFrame)(HookAlertFrame)
    if f.UpdateQuestTitle then
        hooksecurefunc(f, "UpdateQuestTitle", Safe("DialogueUI štítek", TagHeader))
    end
    if f.ShowTranslatorButton then
        hooksecurefunc(f, "ShowTranslatorButton", Safe("DialogueUI tooltip", function()
            if not tooltipsHooked then ForEachFrame(HookTooltip) end
        end))
    end
end

----------------------------------------------------------------------
-- Registrace
----------------------------------------------------------------------

local function Register()
    if not DUI.Enabled() then return end
    HookWindow()
    if not registeredVO and type(DialogueUIAPI.SetVOProvider) == "function" then
        registeredVO = pcall(DialogueUIAPI.SetVOProvider, {
            name = NAME,
            doesFileExist = DoesFileExist,
            playFile = PlayFile,
            stopPlaying = StopPlaying,
            isPlaying = IsPlaying,
            getAutoPlayDelay = AutoPlayDelay,
        })
    end
    if not registeredText then
        registeredText = pcall(DialogueUIAPI.SetTranslator, {
            name = NAME,
            font = ns.FontPath(),
            questDataGetter = QuestData,
        })
    end
end

table.insert(ns.loginHooks, { "DialogueUI", Register })

local events = CreateFrame("Frame")
events:RegisterEvent("QUEST_FINISHED")
events:RegisterEvent("GOSSIP_CLOSED")
events:SetScript("OnEvent", function() leftNpcAt = GetTime() end)

----------------------------------------------------------------------
-- Nastavení a příkaz (jen když je DialogueUI nainstalované; načte se dřív díky OptionalDeps)
----------------------------------------------------------------------

local function Status()
    return "DialogueUI: okno questu " .. (DUI.FramesTaken() and "má DialogueUI" or "má hra")
        .. ", český text " .. (DUI.Enabled() and (registeredText and "zapnutý" or "zapnutý, registrace selhala") or "vypnutý")
        .. ", dabing " .. (registeredVO and "napojený" or "nenapojený") .. "."
end

if DUI.Available() then
    table.insert(ns.optionPanels, { name = "DialogueUI", build = function(panel)
        ns.OptionCheck(panel, -16, "Český text v okně DialogueUI",
            "Překlad questů a dabing se předají addonu DialogueUI. Vypnutí se projeví po /reload.",
            function() return WowfCZ_DB.dialogueUI ~= false end,
            function(v)
                WowfCZ_DB.dialogueUI = v
                if v then Register() end
            end)
        local status = ns.OptionLabel(panel, "", "GameFontDisableSmall")
        status:SetPoint("TOPLEFT", 16, -76)
        panel:HookScript("OnShow", function() status:SetText(Status()) end)
    end })

    ns.slash.dialogueui = function(arg)
        if arg == "on" or arg == "off" then
            WowfCZ_DB.dialogueUI = (arg == "on")
            if arg == "on" then Register() end
            ns.Print("DialogueUI " .. (arg == "on" and "zapnuto." or "vypnuto - projeví se po /reload."))
        else
            ns.Print(Status() .. " Přepnout: /wowf dialogueui on|off")
        end
    end
end
