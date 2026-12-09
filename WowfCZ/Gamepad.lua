-- Gamepad UI ve WoW: Forever. Pravidla převzatá ze Spoken (Integrace/Spoken*), který je ve
-- Forever s ovladačem ověřený:
--
-- 1. Navigace ovladače (SmartNavigation) hookuje CreateFrame. Vznikne-li rám s rodičem uvnitř
--    otevřeného herního okna (quest, gossip, deník, mapa, kniha), přestaví navigaci toho okna
--    hned, v kódu addonu. Tím ji zašpiní (taint) a další zavření okna ovladačem je zablokované,
--    a dialog "blokovaná akce" se pak zablokuje sám a klient zamrzne. SetParent hookovaný není:
--    rám proto vždy vzniká bez rodiče a teprve potom se přesune pod okno (CreateDetached).
-- 2. Do navigace ani jejích tabulek nikdy nezapisujeme (žádné SmartNavigation_MarkFrameIgnored
--    a spol.) - i "bezpečný" zápis z addonu je zápis z addonu.
-- 3. Tlačítka nad oknem questu a gossipu nejsou potomky okna, ale UIParentu, jen k oknu ukotvená
--    (CreateOverlay). Navigace okna je tak vůbec nevidí: nekradou focus z Přijmout/Odevzdat a
--    nemůžou nic zašpinit. Myší jdou dál. (Spoken_Quests/UI/DialogPlayButton.lua.)
-- 4. Pod gamepad UI neotevíráme StaticPopup ani herní okna (ShowUIPanel, otevření deníku) z kódu
--    addonu: UI je převezme už při otevření, v našem kódu, a zavření pak blokuje. Hráči to řekne
--    řádek v chatu.
local _, ns = ...
local G = {}
ns.Gamepad = G

function G.IsForever()
    if type(GetBuildInfo) ~= "function" then return false end
    local interface = select(4, GetBuildInfo())
    return type(interface) == "number" and math.floor(interface / 100) == 160
end

-- Aktivní gamepad UI (ne jen připojený ovladač). Spoken čte CVar InputDeviceInterfaceStyle;
-- C_InputInterfaceStyle je novější API téhož. Stačí kterékoli. Era/TBC gamepad UI nemají.
function G.IsActive()
    if not G.IsForever() then return false end
    if GetCVar then
        local ok, style = pcall(GetCVar, "InputDeviceInterfaceStyle")
        if ok and style == "1" then return true end
    end
    local gamepad = Enum and Enum.InputDeviceInterfaceType and Enum.InputDeviceInterfaceType.Gamepad
    local current = C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle
    if gamepad == nil or type(current) ~= "function" then return false end
    local ok, value = pcall(current)
    return ok and value == gamepad
end

-- Rám pod `parent`, vytvořený bez rodiče a přesunutý až potom (pravidlo 1). Platí pro všechny
-- klienty i pro myš: nic to nestojí a hráč může gamepad UI zapnout kdykoli bez reloadu.
function G.CreateDetached(kind, name, parent, template, levelOffset)
    local frame = CreateFrame(kind, name, nil, template)
    if parent then
        frame:SetParent(parent)
        if parent.GetFrameLevel then frame:SetFrameLevel(parent:GetFrameLevel() + (levelOffset or 1)) end
    end
    return frame
end

local STRATA_ORDER = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6,
    FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

-- Vyšší ze dvou vrstev (strata); neznámá jména nevyhrají.
local function HigherStrata(a, b)
    if not b then return a end
    if not a then return b end
    return (STRATA_ORDER[b] or 0) > (STRATA_ORDER[a] or 0) and b or a
end

-- Měřítko, vrstva a viditelnost jako u potomka `host`, ač rám patří UIParentu.
-- frame.wowfMinStrata: vrstva, pod kterou rám neklesne (tlačítka nad oknem questu a gossipu).
local function Follow(frame, host)
    local hostScale, uiScale = host:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if hostScale and uiScale and uiScale > 0 then frame:SetScale(hostScale / uiScale) end
    local strata = HigherStrata(host:GetFrameStrata(), frame.wowfMinStrata)
    if strata then frame:SetFrameStrata(strata) end
    frame:SetFrameLevel(host:GetFrameLevel() + (frame.wowfLevelOffset or 20))
end

-- Rám nad herním oknem `host`, ale mimo jeho strom (pravidlo 3). Volající ho ukotví k oknu a
-- zobrazuje sám; skryje se s oknem.
function G.CreateOverlay(kind, name, host, template, levelOffset, minStrata)
    local frame = CreateFrame(kind, name, UIParent, template)
    frame.wowfLevelOffset = levelOffset
    frame.wowfMinStrata = minStrata
    frame.wowfHost = host
    if minStrata and frame.SetFrameStrata then frame:SetFrameStrata(minStrata) end
    if host then
        Follow(frame, host)
        frame:HookScript("OnShow", function(self) Follow(self, host) end)
        host:HookScript("OnShow", function() Follow(frame, host) end)
        host:HookScript("OnHide", function() frame:Hide() end)
    end
    return frame
end

-- Okna, na která patří jen překryv (rozhovor s NPC). Ostatní herní okna (deník, mapa, kniha)
-- dostanou běžného potomka vytvořeného mimo okno, jako tlačítka Spoken_Quests v deníku.
local function IsDialogPanel(parent)
    return parent ~= nil and (parent == _G.QuestFrame or parent == _G.GossipFrame)
end

-- Pomocné ovládání addonu na herním okně (CZ/EN, Přehrát).
-- Tlačítka nad oknem questu a gossipu mají vrstvu DIALOG jako Spoken (DialogPlayButton.lua,
-- ContributeButton.lua): ve Forever mají lišta a rámeček okna (TitleContainer 510, NineSlice 500)
-- úroveň o stovky výš než samo okno, takže tlačítko ve vrstvě okna s úrovní okno + 20 leželo pod
-- lištou a nebylo vidět (hlášení #69, rozbor hráče z 25. 11. 2026).
local CONTROL_STRATA = "DIALOG"
function G.CreateNativeControl(kind, name, parent, template, levelOffset)
    if IsDialogPanel(parent) then
        return G.CreateOverlay(kind, name, parent, template, levelOffset, CONTROL_STRATA)
    end
    return G.CreateDetached(kind, name, parent, template, levelOffset)
end

-- Starší jména, ať jiné soubory (a balíčky) nepadají.
function G.CreateNativeChild(kind, name, parent, template)
    return G.CreateNativeControl(kind, name, parent, template)
end

function G.CreateNavigableChild(kind, parent, levelOffset)
    return G.CreateDetached(kind, nil, parent, nil, levelOffset)
end

function G.Ignore() end -- dřív zapisovalo do navigace; to už nikdy (pravidlo 2)

-- Překlad voleb NPC si způsob vybírá jednou při načtení (Core.HookGossipOptions); po změně
-- režimu stačí hráči říct o /reload. Tlačítka reload nepotřebují.
local initialMode, modeNotice
function G.WatchModeChanges()
    if initialMode == nil then initialMode = G.IsActive() end
end

local events = CreateFrame("Frame")
pcall(events.RegisterEvent, events, "INPUT_DEVICE_INTERFACE_TRANSITION")
pcall(events.RegisterEvent, events, "CVAR_UPDATE")
events:SetScript("OnEvent", function()
    if initialMode == nil or modeNotice then return end
    C_Timer.After(0, function()
        if modeNotice or G.IsActive() == initialMode then return end
        modeNotice = true
        if ns.Print then
            ns.Print("Změnil se režim ovládání. Pro úplné přepnutí překladu voleb NPC obnov rozhraní příkazem /reload.")
        end
    end)
end)

-- Pravidlo 4: místo popupu/okna jen řádek v chatu. Vrací true, když se má volající zastavit.
function G.SayInstead(text)
    if not G.IsActive() then return false end
    if ns.Print then ns.Print(text) elseif DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(text) end
    return true
end
