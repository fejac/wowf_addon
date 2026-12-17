----------------------------------------------------------------------
-- Okno přehrávače dabingu (kompaktní): kdo mluví, který quest, průběh,
-- ovládání (znovu / pauza / zastavit / další ve frontě), titulky s automatickým posunem
-- a seznam čekajících nahrávek ve frontě.
-- Okno jde přesunout tažením; pozice se ukládá do WowfCZ_DB.voicePlayerPos.
----------------------------------------------------------------------

local _, ns = ...
local Voice = WowfCZVoice

local FONT_UI = ns.FrizQuadrataCZ or "Interface\\AddOns\\WowfCZ\\Fonts\\FRIZQT__.ttf"
local FONT_TEXT = "Fonts\\NIM_____.ttf"
local WIDTH = 470
local PAD = 17 -- včetně kamenného okraje okna
local TOP = 30 -- obsah začíná pod hlavičkou okna
local PORTRAIT = 60
local TEXT_LEFT = PAD + PORTRAIT + 12 -- název questu a ovládání vedle portrétu
local MINI_PAD = 9 -- odsazení tlačítek v minimalizovaném okně
local SUBS_HEIGHT = 120
-- roztažení plného okna úchytem vpravo dole: šířka okna a výška titulků
local MIN_WIDTH, MAX_WIDTH = 440, 900
local MIN_SUBS, MAX_SUBS = 60, 600
local GRIP_TEX = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber"
-- hlasitost: posuvník vpravo vedle názvu questu, je to přímo hlasitost kanálu v nastavení zvuku hry
local VOLUME_WIDTH = 90
local VOLUME_CVARS = { Master = "Sound_MasterVolume", Dialog = "Sound_DialogVolume", SFX = "Sound_SFXVolume" }
local ENABLE_CVARS = { Dialog = "Sound_EnableDialog", SFX = "Sound_EnableSFX" }
local CHANNEL_NAME = { Master = "Hlavní hlasitost", Dialog = "Hlasitost dialogů", SFX = "Hlasitost efektů" }
local SPEAKER_TEX = "Interface\\Common\\VoiceChat-Speaker"
local BACKDROP_SLIDER = {
    bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
    edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
    tile = true, tileSize = 8, edgeSize = 8,
    insets = { left = 3, right = 3, top = 6, bottom = 6 },
}
local LIST_ROWS = 10
local ROW = 19
local AUTO_HIDE = 6 -- s po dohrání, pak okno pomalu zmizí (ne když je nad ním myš)

-- barva části questu (jen nápis části - zbytek okna drží klidné zlato jako herní okna)
local ACCENT = { accept = { 1, 0.78, 0.25 }, progress = { 0.55, 0.72, 1 }, complete = { 0.4, 0.88, 0.5 } }
local QUEUE_COLOR = "|cff8cb4ff"
local PART_UPPER = { accept = "PŘIJETÍ", progress = "PRŮBĚH", complete = "ODEVZDÁNÍ" } -- upper() neumí diakritiku
local ICON = { accept = "Interface\\GossipFrame\\AvailableQuestIcon", progress = "Interface\\GossipFrame\\ActiveQuestIcon",
               complete = "Interface\\GossipFrame\\ActiveQuestIcon" }
local REPLAY_ICON = "Interface\\Buttons\\UI-RefreshButton" -- kruhová šipka (bez rámečku tlačítka)
-- další části (např. "summary" z addonu WowfCZ_Kronika) si barvu, nápis a ikonu doplní sem
Voice.ACCENT, Voice.PART_UPPER, Voice.ICON = ACCENT, PART_UPPER, ICON

-- vzhled jako ve vanille: kamenný rámeček dialogu s hlavičkou, červená tlačítka,
-- průběh jako cast bar a titulky na pergamenu (jako text questu)
local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local GOLD = { 0.8, 0.64, 0.32 }
local GOLD_DIM = { 0.5, 0.41, 0.23 }
local GOLD_TEXT = { 1, 0.82, 0 }
local PARCHMENT = { 0.93, 0.89, 0.8 }
local QUEST_TEXT = { 0.18, 0.12, 0.06 } -- hnědý text questu na pergamenu
local PARCHMENT_TEX = "Interface\\AddOns\\WowfCZ\\Art\\Player\\classic-parchment-v1.tga"
local HEADER_TEX = "Interface\\DialogFrame\\UI-DialogBox-Header"
local BACKDROP_MAIN = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}
-- minimalizované okno: stejný kamenný rámeček, jen poloviční, aby se vešel kolem jedné řady tlačítek
local BACKDROP_MINI = {
    bgFile = BACKDROP_MAIN.bgFile,
    edgeFile = BACKDROP_MAIN.edgeFile,
    tile = true, tileSize = 32, edgeSize = 16,
    insets = { left = 5, right = 5, top = 5, bottom = 5 },
}
local BACKDROP_INSET = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local f -- okno (vytvoří se při prvním použití)
local P = { subs = false, list = false, mini = false, width = WIDTH, subsHeight = SUBS_HEIGHT, shown = nil, hideAt = nil, pinned = false, closed = nil,
            portraitQuest = nil, portraitNpc = false, manualScroll = false, wasPlaying = false, finished = false }

local function DB() return WowfCZ_DB or {} end
local function Enabled() return DB().voicePlayer ~= false end
function Voice.PlayerStyle()
    local style = DB().voicePlayerStyle
    return (style == "dialogue" or style == "subtitles") and style or "classic"
end

-- písmo podle nastavení addonu (Core.lua se načítá až po tomto souboru, proto až při volání)
local function Font(fs, size, path, flags)
    if path == FONT_TEXT then
        path = ns.FontPath and ns.FontPath() or FONT_UI
    else
        path = path or (ns.UiFontPath and ns.UiFontPath()) or FONT_UI
    end
    if not ns.TrySetFont(fs, path, size, flags) then fs:SetFont(FONT_UI, size, flags or "") end
end

local function Clock(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
end

-- Vnořený panel s tmavým podkladem a tlumeným zlatým okrajem
local function Inset(parent, frameType)
    local box = CreateFrame(frameType or "Frame", nil, parent, BACKDROP_TEMPLATE)
    box:SetBackdrop(BACKDROP_INSET)
    box:SetBackdropColor(0, 0, 0, 0.55)
    box:SetBackdropBorderColor(GOLD_DIM[1], GOLD_DIM[2], GOLD_DIM[3], 1)
    return box
end

-- Klasické červené herní tlačítko (UIPanelButtonTemplate); zapnutý přepínač drží zvýraznění
local function PanelButton(parent, text, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, height or 22)
    b:SetText(text ~= "" and text or " ")
    b.text = b:GetFontString()
    if b.text then Font(b.text, 12) end
    if text == "" then b.text:SetText("") end
    -- stisk: ikona o pixel dolů (text posouvá šablona sama)
    b:HookScript("OnMouseDown", function(self)
        if self:IsEnabled() and self.icon then self.icon:SetPoint("CENTER", 1, -1) end
    end)
    b:HookScript("OnMouseUp", function(self)
        if self.icon then self.icon:SetPoint("CENTER", 0, 0) end
    end)
    b.SetLook = function(self, enabled, selected)
        if enabled then self:Enable() else self:Disable() end
        if selected then
            self:LockHighlight()
            self.text:SetTextColor(1, 1, 1)
        else
            self:UnlockHighlight()
            if enabled then self.text:SetTextColor(GOLD_TEXT[1], GOLD_TEXT[2], GOLD_TEXT[3]) end
        end
        if not enabled then self.text:SetTextColor(0.5, 0.5, 0.5) end
        if self.icon then
            self.icon:SetDesaturated(not enabled)
            self.icon:SetAlpha(enabled and 1 or 0.4)
        end
    end
    return b
end

-- Řádek seznamu: bez rámečku, při najetí zvýraznění jako v deníku questů
local function RowButton(parent, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    hl:SetAlpha(0.5)
    b.text = b:CreateFontString(nil, "OVERLAY")
    Font(b.text, 12)
    b.text:SetTextColor(PARCHMENT[1], PARCHMENT[2], PARCHMENT[3])
    b.text:SetPoint("LEFT", 6, 0)
    b.text:SetPoint("RIGHT", -6, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)
    return b
end

local function Tooltip(b, title, line)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title)
        local text = type(line) == "function" and line(self) or line
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        if Voice.CzechTooltip then Voice.CzechTooltip() end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function SavePosition()
    local point, _, relPoint, x, y = f:GetPoint()
    WowfCZ_DB.voicePlayerPos = { point, relPoint, x, y }
end

local function RestorePosition()
    f:ClearAllPoints()
    local pos = DB().voicePlayerPos
    if type(pos) == "table" and pos[1] then
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 200)
    end
end

----------------------------------------------------------------------
-- Rozložení: hlavička, průběh, ovládání, titulky, seznam
----------------------------------------------------------------------

local Refresh -- níže

-- Only pending queue entries; playback history is never mixed into this list.
local function ListEntries()
    local out={}
    for i,clip in ipairs(Voice.queue) do
        local info=Voice.Info(clip)
        out[#out+1]={clip=clip,who=info and info.who,title=(info and info.title) or clip,part=info and info.part,queued=i}
    end
    return out
end

-- Kanál, přes který dabing hraje (stejně jako Voice.lua: vypnutý kanál -> Master)
local function VolumeChannel()
    local channel = DB().voiceChannel or "Dialog"
    local enable = ENABLE_CVARS[channel]
    if not VOLUME_CVARS[channel] or (enable and GetCVar(enable) == "0") then channel = "Master" end
    return channel, VOLUME_CVARS[channel]
end

-- posuvník podle nastavení hry (změna v Nastavení -> Zvuk se sem propíše přes CVAR_UPDATE);
-- ukazuje základní hlasitost bez dočasného poměru podle obsahu
local function SyncVolume()
    if not f or not f.volume then return end
    local _, cvar = VolumeChannel()
    local value = Voice.ChannelVolume(cvar)
    f.volume.syncing = true
    f.volume:SetValue(value)
    f.volume.syncing = false
end

-- šířka plného okna a všeho, co se podle ní řídí (titulky se při změně přeskládají)
local function ApplyWidth()
    local w = P.width
    f:SetWidth(w)
    if P.appliedWidth == w then return end
    P.appliedWidth = w
    f.title:SetWidth(w - TEXT_LEFT - PAD - VOLUME_WIDTH - 30)
    f.subsBox:SetWidth(w - 2 * PAD)
    f.subsChild:SetWidth(w - 2 * PAD - 12)
    f.subsText:SetWidth(w - 2 * PAD - 20)
    f.subsChild:SetHeight(f.subsText:GetStringHeight() + 6)
    f.listBox:SetWidth(w - 2 * PAD)
    for _, row in ipairs(f.listRows) do row:SetWidth(w - 2 * PAD - 12) end
end

local function Layout(listCount)
    -- Sbalené okno ponechá ovládání přehrávání, zvětšení a hlášení chyby.
    for _, region in ipairs(f.fullOnly) do region:SetShown(not P.mini) end
    f.expand:SetShown(P.mini)
    f.report:SetShown(not Voice.playerPreview)
    f.report:ClearAllPoints()
    if P.mini then
        f.report:SetPoint("LEFT", f.expand, "RIGHT", 2, 0)
    else
        f.report:SetPoint("TOPRIGHT", -92, -9)
    end
    f.replay:ClearAllPoints()
    if P.mini ~= P.miniShown then
        P.miniShown = P.mini
        f:SetBackdrop(P.mini and BACKDROP_MINI or BACKDROP_MAIN)
        f:SetBackdropColor(1, 1, 1, 1)
    end
    if P.mini then
        f.subsBox:Hide()
        f.listBox:Hide()
        f.replay:SetPoint("LEFT", f, "LEFT", MINI_PAD, 0)
        f:SetSize(MINI_PAD + 28 + 2 + 28 + 2 + 28 + 2 + 34 + 2 + 28 + 2 + 24 + MINI_PAD, 22 + 2 * MINI_PAD)
        return
    end
    f.replay:SetPoint("BOTTOMLEFT", f, "TOPLEFT", TEXT_LEFT, -(TOP + PORTRAIT))
    ApplyWidth()

    -- pod portrétem (ovládání je vedle něj) titulky a seznam
    local y = -(TOP + PORTRAIT)
    f.subsBox:SetShown(P.subs)
    if P.subs then
        y = y - 10
        f.subsBox:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
        f.subsBox:SetHeight(P.subsHeight)
        y = y - P.subsHeight
    end
    f.listBox:SetShown(P.list)
    if P.list then
        y = y - 6
        f.listBox:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
        local n = math.max(1, math.min(listCount, LIST_ROWS))
        f.listBox:SetHeight(n * ROW + 12 + (listCount>LIST_ROWS and 14 or 0))
        y = y - (n * ROW + 12 + (listCount>LIST_ROWS and 14 or 0))
    end
    f:SetHeight(-y + PAD)
end

local function SetSubtitles(info, force)
    local source=Voice.CaptionInfo and Voice.CaptionInfo(info) or info
    local clip=source and source.clip
    local enabled=DB().voiceWordHighlight~=false
    local width=P.width-2*PAD-20
    local path,size=f.subsText:GetFont()
    size=size or 14
    if not force and P.captionInfo==info and P.captionSource==clip and P.captionWidth==width
        and P.captionEnabled==enabled and P.captionFont==path and P.captionSize==size then return end
    if P.captionInfo~=info or P.captionSource~=clip then
        P.manualScroll=false; P.captionTime=0; f.subs:SetVerticalScroll(0)
    end
    P.captionInfo,P.captionSource,P.captionWidth=info,clip,width
    P.captionEnabled,P.captionFont,P.captionSize=enabled,path,size
    P.captionDuration=source and source.length or 0
    local caption=clip and WowfCZ_VoiceCaptions and WowfCZ_VoiceCaptions[clip]
    if caption=="" then caption=nil end -- export maže poznámky v <…>; celá poznámka = prázdný titulek
    local text=caption or (source and (source.text or (source.questID and Voice.TextFor and Voice.TextFor(source.questID,source.part))))
    f.subsText:SetText(text and text~="" and text or "|cff6a5a40Text k této nahrávce v překladech není.|r")
    P.timed=false
    if f.wordCaption then
        f.wordCaption:SetFont(path,size)
        -- Keep one scrollable transcript, preserving the classic player's wheel
        -- scrolling instead of replacing it with the dialogue player's pages.
        local timing=enabled and clip and WowfCZ_WordTimings and WowfCZ_WordTimings[clip]
        P.timed=f.wordCaption:Set(timing,width,math.huge,QUEST_TEXT,{.42,.075,.015})
    end
    f.subsText:SetShown(not P.timed)
    local height=f.subsText:GetStringHeight()+6
    if P.timed then
        local page=f.wordCaption.pages[1]
        local last=page and page[#page]
        height=last and -last.y+size+9 or 1
    end
    f.subsChild:SetHeight(height)
    f.wordsHost:SetSize(width,height)
end

local function FillList(entries)
    P.queueOffset=math.max(0,math.min(P.queueOffset or 0,math.max(0,#entries-LIST_ROWS)))
    for i, row in ipairs(f.listRows) do
        local e = entries[i+P.queueOffset]
        if e then
            row.clip, row.queued = e.clip, e.queued
            local prefix = e.queued and (QUEUE_COLOR .. e.queued .. ".|r  ") or ""
            local part=e.part and Voice.PART[e.part]
            row.text:SetText(prefix..(e.title or e.clip)..(part and (" |cff9a927d· "..part.."|r") or ""))
            row:Show()
        else
            row:Hide()
        end
    end
    f.listEmpty:SetShown(#entries == 0)
    f.listRange:SetShown(#entries>LIST_ROWS)
    f.listRange:SetText(("%d–%d z %d · kolečkem další"):format(P.queueOffset+1,math.min(#entries,P.queueOffset+LIST_ROWS),#entries))
end

local function SetPortrait(info)
    local tex = f.portrait
    if info and info.npc then
        SetPortraitTexture(tex, "npc")
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetDesaturated(false)
        P.portraitQuest, P.portraitNpc = info.questID, true
    elseif not info or info.questID ~= P.portraitQuest or not P.portraitNpc then
        -- přehrání z deníku / historie / fronty: NPC tu není, místo tváře ikona questu
        tex:SetTexture(ICON[info and info.part] or ICON.accept)
        tex:SetTexCoord(0.05, 0.95, 0.05, 0.95)
        tex:SetDesaturated(info and info.part == "progress" or false)
        P.portraitQuest, P.portraitNpc = info and info.questID, false
    end
end

Refresh = function()
    if not f then return end
    local info = Voice.now or Voice.pausedInfo or Voice.last
    local playing = Voice.IsPlaying()
    local queued = #Voice.queue

    if info ~= P.shown then
        P.shown = info
        SetPortrait(info)
    end

    -- hlavička se natáhne podle jména (ne přes křížek)
    f.who:SetText(info and info.who or "Český dabing")
    local maxName = P.width - 300 -- místo pro nahlášení, zámek, minimalizaci a křížek
    f.who:SetWidth(0)
    local nameWidth = math.min(f.who:GetStringWidth(), maxName)
    f.who:SetWidth(nameWidth)
    f.header:SetWidth(math.max(140, nameWidth + 64))
    f.title:SetText(info and info.title or "Zatím nic nehrálo")

    f.replay:SetLook(info ~= nil, false)
    f.pause:SetLook(playing or Voice.paused or queued > 0, Voice.paused)
    f.pause.icon:SetShown(Voice.paused == true)
    for _, bar in ipairs(f.pause.bars) do
        bar:SetShown(not Voice.paused)
        bar:SetAlpha((playing or queued > 0) and 1 or 0.4)
    end
    f.stop:SetLook(playing or Voice.paused or queued > 0, false)
    f.next:SetLook(queued > 0, false)
    f.next.text:SetText(queued > 0 and ("» " .. queued) or "»")
    f.subsBtn:SetLook(true, P.subs)
    f.listBtn:SetLook(true, P.list)
    f.minimize:SetLook(true, false)
    SyncVolume()
    f.expand:SetLook(true, false)

    if Voice.paused then
        P.finished, P.hideAt = false, nil
        local at = Voice.PausedAt and Voice.PausedAt() or 0
        f.time:SetText(at > 0 and "Pauza · " .. Clock(at) or "Pauza")
    elseif not playing then
        if P.wasPlaying then
            P.finished = true -- dohrálo (nebo zastaveno): čas zůstane na konci, okno časem zmizí
            if not P.pinned then P.hideAt = GetTime() + AUTO_HIDE end
        end
        local length = info and info.length or 0
        f.time:SetText(Clock(P.finished and length or 0) .. " / " .. Clock(length))
    else
        P.finished, P.hideAt = false, nil
    end
    P.wasPlaying = playing

    local entries = P.list and ListEntries() or {}
    if P.list then FillList(entries) end
    Layout(#entries)
    SetSubtitles(info)
    if P.timed and not playing then f.wordCaption:Update(P.captionTime or 0,true) end
end

----------------------------------------------------------------------
-- Průběžná animace: průběh, čas, posun titulků, mizení okna
----------------------------------------------------------------------

local elapsedSinceUpdate = 0

local function OnUpdate(self, dt)
    elapsedSinceUpdate = elapsedSinceUpdate + dt
    if elapsedSinceUpdate < 0.03 then return end
    dt, elapsedSinceUpdate = elapsedSinceUpdate, 0

    local info = Voice.now
    local waiting = not Voice.IsPlaying() and Voice.IsChronicleClip(Voice.queue[1]) and Voice.queueTimer
    f.waitText:SetText(waiting and ("Kronika za %d s"):format(math.max(0, math.ceil((Voice.narrationReadyAt or GetTime()) - GetTime()))) or "")
    f.waitText:SetShown(waiting and not P.mini)
    f.time:SetShown(not waiting and not P.mini)
    if info and Voice.IsPlaying() then
        local t, length = Voice.Elapsed(), info.length or 0
        f.time:SetText(Clock(t) .. " / " .. Clock(length))
        SetSubtitles(info)
        local captionAt=Voice.CaptionElapsed and Voice.CaptionElapsed() or t
        if P.timed then
            P.captionTime=captionAt
            f.wordCaption:Update(captionAt)
            if P.subs and not P.manualScroll and f.wordCaption.active then
                local entry=f.wordCaption.pages[1][f.wordCaption.active]
                local line=(P.captionSize or 14)+5
                local range=math.max(0,f.subsChild:GetHeight()-f.subs:GetHeight())
                local top=math.max(0,-entry.y-f.subs:GetHeight()*.4)
                f.subs:SetVerticalScroll(math.min(range,math.floor(top/line)*line))
            end
        elseif P.subs and not P.manualScroll and (P.captionDuration or 0)>2 then
            local range=math.max(0,f.subsChild:GetHeight()-f.subs:GetHeight())
            local progress=math.max(0,math.min(1,(captionAt-1)/(P.captionDuration-2)))
            f.subs:SetVerticalScroll(range*progress)
        end
    end

    if P.hideAt then
        -- Seznam je uvnitř okna. Prázdná fronta sama o sobě zavření nebrání.
        if #Voice.queue > 0 or self:IsMouseOver() then
            P.hideAt = GetTime() + AUTO_HIDE
            self:SetAlpha(1)
        elseif GetTime() > P.hideAt then
            local alpha = self:GetAlpha() - dt * 1.2
            if alpha <= 0 then
                self:Hide()
                self:SetAlpha(1)
                P.hideAt = nil
            else
                self:SetAlpha(alpha)
            end
        end
    end
end

----------------------------------------------------------------------
-- Vytvoření okna
----------------------------------------------------------------------

local function Create()
    f = CreateFrame("Frame", "WowfCZ_VoicePlayer", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(WIDTH, 100)
    f:SetFrameStrata("MEDIUM")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(DB().voicePlayerLocked ~= true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if DB().voicePlayerLocked ~= true then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    RestorePosition()

    -- kamenný rámeček dialogu jako ve vanille (StaticPopup, nastavení hry)
    f:SetBackdrop(BACKDROP_MAIN)
    f:SetBackdropColor(1, 1, 1, 1)

    -- hlavička na horní hraně rámečku se jménem toho, kdo mluví; ze tří dílů, aby se natáhla podle jména
    f.header = CreateFrame("Frame", nil, f)
    f.header:SetHeight(39)
    f.header:SetPoint("TOP", 0, 12)
    local function HeaderPiece(left, right)
        local t = f.header:CreateTexture(nil, "ARTWORK")
        t:SetTexture(HEADER_TEX)
        t:SetTexCoord(left, right, 0, 0.609375)
        t:SetHeight(39)
        return t
    end
    local hLeft = HeaderPiece(0.21875, 0.31640625)
    hLeft:SetWidth(25)
    hLeft:SetPoint("LEFT")
    local hRight = HeaderPiece(0.68359375, 0.78125)
    hRight:SetWidth(25)
    hRight:SetPoint("RIGHT")
    local hMid = HeaderPiece(0.31640625, 0.68359375)
    hMid:SetPoint("LEFT", hLeft, "RIGHT")
    hMid:SetPoint("RIGHT", hRight, "LEFT")
    f.who = f.header:CreateFontString(nil, "OVERLAY")
    Font(f.who, 15, FONT_TEXT)
    f.who:SetTextColor(GOLD_TEXT[1], GOLD_TEXT[2], GOLD_TEXT[3])
    f.who:SetShadowOffset(1, -1)
    f.who:SetPoint("TOP", f.header, "TOP", 0, -12)
    f.who:SetWordWrap(false)

    -- tvář NPC (nebo ikona questu) v zarámovaném čtverci
    local portraitBox = Inset(f)
    portraitBox:SetSize(PORTRAIT, PORTRAIT)
    portraitBox:SetPoint("TOPLEFT", PAD, -TOP)
    portraitBox:SetBackdropColor(0, 0, 0, 0.9)
    portraitBox:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
    f.portrait = portraitBox:CreateTexture(nil, "ARTWORK")
    f.portrait:SetPoint("TOPLEFT", 3, -3)
    f.portrait:SetPoint("BOTTOMRIGHT", -3, 3)

    -- Minimalizace vlevo od křížku.
    local function SetMini(mini)
        P.mini = mini
        WowfCZ_DB.voicePlayerMini = mini
        GameTooltip:Hide()
        Refresh()
    end
    f.minimize = PanelButton(f, "", 24, 22)
    f.minimize:SetPoint("TOPRIGHT", f, "TOPRIGHT", -36, -9)
    local bar = f.minimize:CreateTexture(nil, "OVERLAY")
    bar:SetSize(9, 2)
    bar:SetPoint("CENTER", 0, -3)
    bar:SetColorTexture(1, 0.82, 0)
    f.minimize:SetScript("OnClick", function() SetMini(true) end)
    Tooltip(f.minimize, "Minimalizovat", "Sbalí přehrávač do jedné řady tlačítek.")

    f.lock = PanelButton(f, "", 24, 22)
    f.lock:SetPoint("TOPRIGHT", -64, -9)
    local lockParts = {}
    for i, rect in ipairs({ { 10, 7, 0, -3 }, { 8, 2, 0, 5 }, { 2, 5, -3, 2 }, { 2, 5, 3, 2 } }) do
        local t = f.lock:CreateTexture(nil, "OVERLAY")
        t:SetSize(rect[1], rect[2])
        t:SetPoint("CENTER", rect[3], rect[4])
        t:SetColorTexture(1, 0.82, 0)
        lockParts[i] = t
    end
    local function UpdateLock()
        local locked = DB().voicePlayerLocked == true
        f:SetMovable(not locked)
        f.lock:SetLook(true, locked)
        lockParts[3]:SetShown(locked)
    end
    f.lock:SetScript("OnClick", function()
        f:StopMovingOrSizing()
        SavePosition()
        WowfCZ_DB.voicePlayerLocked = not DB().voicePlayerLocked
        UpdateLock()
        GameTooltip:Hide()
    end)
    Tooltip(f.lock, "Uzamčení polohy", function()
        return DB().voicePlayerLocked and "Zamčeno. Kliknutím povolíš přesouvání a změnu velikosti."
            or "Odemčeno. Kliknutím uzamkneš polohu a velikost okna."
    end)
    UpdateLock()

    -- nahlášení chyby právě hrající (nebo poslední) nahrávky - okno je v BugReport.lua
    f.report = PanelButton(f, "!", 24, 22)
    f.report:SetScript("OnClick", function()
        if Voice.playerPreview then return end
        GameTooltip:Hide()
        if ns.BugReport then ns.BugReport.Open((Voice.now or Voice.last or {}).clip) end
    end)
    Tooltip(f.report, "Nahlásit chybu", "Špatný hlas, výslovnost, intonace nebo překlad této nahrávky.")

    -- zvětšení zpět (jen v minimalizovaném okně, vpravo od tlačítka další)
    f.expand = PanelButton(f, "", 28, 22)
    f.expand:SetPoint("LEFT", f, "LEFT", MINI_PAD + 28 + 2 + 28 + 2 + 28 + 2 + 34 + 2, 0)
    for _, size in ipairs({ { 9, 2 }, { 2, 9 } }) do
        local plus = f.expand:CreateTexture(nil, "OVERLAY")
        plus:SetSize(size[1], size[2])
        plus:SetPoint("CENTER")
        plus:SetColorTexture(1, 0.82, 0)
    end
    f.expand:SetScript("OnClick", function() SetMini(false) end)
    Tooltip(f.expand, "Zvětšit", "Ukáže celé okno s titulky a seznamem.")
    f.expand:Hide()

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(30, 30)
    close:SetPoint("TOPRIGHT", -5, -5)
    close:SetScript("OnClick", function()
        P.closed = Voice.now
        P.pinned = false
        f:Hide()
    end)

    -- Menší název na dva řádky; vpravo kompaktní hlasitost.
    local textLeft = TEXT_LEFT
    f.title = f:CreateFontString(nil, "OVERLAY")
    Font(f.title, 14, FONT_TEXT)
    f.title:SetTextColor(GOLD_TEXT[1], GOLD_TEXT[2], GOLD_TEXT[3])
    f.title:SetShadowOffset(1, -1)
    f.title:SetPoint("TOPLEFT", textLeft, -TOP - 4)
    f.title:SetJustifyH("LEFT")
    f.title:SetJustifyV("TOP")
    f.title:SetWordWrap(true)
    f.title:SetHeight(32)
    f.titleHover = CreateFrame("Frame", nil, f)
    f.titleHover:SetAllPoints(f.title)
    f.titleHover:EnableMouse(true)
    f.titleHover:RegisterForDrag("LeftButton")
    f.titleHover:SetScript("OnDragStart", function() f:GetScript("OnDragStart")(f) end)
    f.titleHover:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
    Tooltip(f.titleHover, "Název", function() return (Voice.now or Voice.last or {}).title end)
    f.waitText = f:CreateFontString(nil, "OVERLAY")
    Font(f.waitText, 11)
    f.waitText:SetTextColor(GOLD_TEXT[1], GOLD_TEXT[2], GOLD_TEXT[3])

    -- ovládání vedle portrétu: znovu, pauza, zastavit, další, čas | Text, Seznam
    f.replay = PanelButton(f, "", 28)
    f.replay:SetPoint("BOTTOMLEFT", f, "TOPLEFT", textLeft, -(TOP + PORTRAIT))
    f.replay.icon = f.replay:CreateTexture(nil, "OVERLAY")
    f.replay.icon:SetSize(14, 14)
    f.replay.icon:SetPoint("CENTER")
    if f.replay.icon:SetTexture(REPLAY_ICON) == false then f.replay.text:SetText("Znovu") end
    f.replay:SetScript("OnClick", function() Voice.Replay() end)
    Tooltip(f.replay, "Přehrát znovu", "Pustí tuhle nahrávku od začátku.")

    f.pause = PanelButton(f, "", 28)
    f.pause:SetPoint("LEFT", f.replay, "RIGHT", 2, 0)
    f.pause.bars = {}
    for _, x in ipairs({ -3, 3 }) do
        local bar = f.pause:CreateTexture(nil, "OVERLAY")
        bar:SetSize(3, 10)
        bar:SetPoint("CENTER", x, 0)
        bar:SetColorTexture(1, 0.82, 0)
        table.insert(f.pause.bars, bar)
    end
    f.pause.icon = f.pause:CreateTexture(nil, "OVERLAY")
    f.pause.icon:SetSize(10, 12)
    f.pause.icon:SetPoint("CENTER")
    f.pause.icon:SetTexture("Interface\\AddOns\\WowfCZ\\Art\\Player\\classic-play-v1.tga")
    f.pause:SetScript("OnClick", function()
        if Voice.paused then Voice.Resume() else Voice.Pause() end
    end)
    Tooltip(f.pause, "Pauza / pokračovat", function()
        return Voice.paused and "Pokračuje od začátku rozehrané věty (nahrávky bez úseků od začátku, kroniku od rozehrané části) a pak ve frontě."
            or "Pozastaví přehrávání a zachová nahrávku i celou frontu."
    end)

    f.stop = PanelButton(f, "", 28)
    f.stop:SetPoint("LEFT", f.pause, "RIGHT", 2, 0)
    f.stop.icon = f.stop:CreateTexture(nil, "OVERLAY")
    f.stop.icon:SetSize(8, 8)
    f.stop.icon:SetPoint("CENTER")
    f.stop.icon:SetColorTexture(1, 0.82, 0)
    f.stop:SetScript("OnClick", function() Voice.Stop() end)
    Tooltip(f.stop, "Zastavit", "Zastaví dabing a vyprázdní frontu.")

    f.next = PanelButton(f, "»", 34)
    f.next:SetPoint("LEFT", f.stop, "RIGHT", 2, 0)
    f.next:SetScript("OnClick", function() Voice.Next() end)
    Tooltip(f.next, "Další ve frontě", function()
        local lines = {}
        for i, clip in ipairs(Voice.queue) do
            local info = Voice.Info(clip)
            if info then lines[#lines + 1] = i .. ". " .. (info.who and (info.who .. " – ") or "") .. info.title end
        end
        return #lines > 0 and table.concat(lines, "\n") or "Fronta je prázdná."
    end)

    f.listBtn = PanelButton(f, "Fronta", 62, 22)
    f.listBtn:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -PAD, -(TOP + PORTRAIT))
    f.listBtn:SetScript("OnClick", function()
        P.list = not P.list
        Refresh()
    end)
    Tooltip(f.listBtn, "Fronta nahrávek", "Levým klikem přehraješ od vybrané položky, pravým ji odstraníš.")
    f.subsBtn = PanelButton(f, "Text", 50, 22)
    f.subsBtn:SetPoint("RIGHT", f.listBtn, "LEFT", -2, 0)
    f.subsBtn:SetScript("OnClick", function()
        P.subs = not P.subs
        WowfCZ_DB.voiceSubtitles = P.subs
        Refresh()
    end)
    Tooltip(f.subsBtn, "Titulky", "Český text questu, který se posouvá s nahrávkou (kolečkem myši ho posuneš sám).")

    -- čas nahrávky hned za tlačítky
    f.time = f:CreateFontString(nil, "OVERLAY")
    Font(f.time, 13)
    f.time:SetTextColor(1, 1, 1)
    f.time:SetShadowOffset(1, -1)
    f.time:SetPoint("LEFT", f.next, "RIGHT", 10, 0)
    f.waitText:SetPoint("LEFT", f.next, "RIGHT", 10, 0)

    -- titulky: hnědý text na pergamenu jako v okně questu
    f.subsBox = Inset(f)
    f.subsBox:SetBackdropColor(0, 0, 0, 0)
    -- pod texturou plná pergamenová barva, aby byl text čitelný, i kdyby textura chyběla
    local paper = f.subsBox:CreateTexture(nil, "BACKGROUND", nil, 1)
    paper:SetPoint("TOPLEFT", 3, -3)
    paper:SetPoint("BOTTOMRIGHT", -3, 3)
    paper:SetColorTexture(0.84, 0.76, 0.6, 1)
    local parchment = f.subsBox:CreateTexture(nil, "BACKGROUND", nil, 2)
    parchment:SetAllPoints(paper)
    parchment:SetTexture(PARCHMENT_TEX)
    parchment:SetTexCoord(0, 1, 0, 1)
    f.subs = CreateFrame("ScrollFrame", nil, f.subsBox)
    f.subs:SetPoint("TOPLEFT", 5, -5)
    f.subs:SetPoint("BOTTOMRIGHT", -5, 5)
    f.subsChild = CreateFrame("Frame", nil, f.subs)
    f.subsChild:SetHeight(10)
    f.subs:SetScrollChild(f.subsChild)
    f.subsText = f.subsChild:CreateFontString(nil, "OVERLAY")
    Font(f.subsText, 14, FONT_TEXT)
    f.subsText:SetTextColor(QUEST_TEXT[1], QUEST_TEXT[2], QUEST_TEXT[3])
    f.subsText:SetShadowOffset(0, 0)
    f.subsText:SetPoint("TOPLEFT", 4, -3)
    f.subsText:SetJustifyH("LEFT")
    f.subsText:SetSpacing(2)
    f.wordsHost=CreateFrame("Frame",nil,f.subsChild)
    f.wordsHost:SetPoint("TOPLEFT",4,-3)
    if ns.WordCaption then
        local path,size=f.subsText:GetFont()
        f.wordCaption=ns.WordCaption.New(f.wordsHost,path,size or 14)
    end
    f.subs:EnableMouseWheel(true)
    f.subs:SetScript("OnMouseWheel", function(self, delta)
        local range = math.max(0, f.subsChild:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 18)))
        P.manualScroll = true
    end)

    -- seznam: pouze čekající nahrávky
    f.listBox = Inset(f)
    f.listEmpty = f.listBox:CreateFontString(nil, "OVERLAY")
    Font(f.listEmpty, 12)
    f.listEmpty:SetTextColor(0.55, 0.55, 0.55)
    f.listEmpty:SetPoint("TOPLEFT", 10, -9)
    f.listEmpty:SetText("Fronta je prázdná.")
    f.listRange=f.listBox:CreateFontString(nil,"OVERLAY"); Font(f.listRange,10)
    f.listRange:SetPoint("BOTTOMRIGHT",-8,4); f.listRange:SetTextColor(.65,.65,.60)
    f.listBox:EnableMouseWheel(true)
    f.listBox:SetScript("OnMouseWheel",function(_,delta)
        P.queueOffset=math.max(0,math.min((P.queueOffset or 0)-delta,math.max(0,#Voice.queue-LIST_ROWS)))
        Refresh()
    end)
    f.listRows = {}
    for i = 1, LIST_ROWS do
        local row = RowButton(f.listBox, 100, ROW - 1) -- šířku nastaví ApplyWidth
        row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * ROW)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", function(self, button)
            if not self.clip then return end
            if button == "RightButton" then
                if self.queued then
                    Voice.RemoveQueued(self.clip)
                    Refresh()
                end
            else
                Voice.PlayFromQueue(self.clip)
            end
        end)
        Tooltip(row, "Přehrát odtud", function(self)
            return "Levý klik: přehrát tuto a následující nahrávky. Pravý klik: odebrat z fronty."
        end)
        f.listRows[i] = row
    end

    -- Posuvník vedle názvu nepřidává žádný řádek ani výšku okna.
    f.volume = CreateFrame("Slider", nil, f, BACKDROP_TEMPLATE)
    f.volume:SetOrientation("HORIZONTAL")
    f.volume:SetSize(VOLUME_WIDTH, 17)
    f.volume:SetPoint("RIGHT", f, "TOPRIGHT", -PAD, -TOP - 15)
    f.volume:SetBackdrop(BACKDROP_SLIDER)
    f.volume:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    f.volume:SetMinMaxValues(0, 1)
    f.volume:SetValueStep(0.05)
    if f.volume.SetObeyStepOnDrag then f.volume:SetObeyStepOnDrag(true) end
    f.volume:SetScript("OnValueChanged", function(self, value, userInput)
        if self.syncing or (userInput == false and not self.userAdjusting) then return end
        local _, cvar = VolumeChannel()
        Voice.SetChannelVolume(cvar, value)
        if GameTooltip:IsOwned(self) then self:GetScript("OnEnter")(self) end
    end)
    f.volume:EnableMouseWheel(true)
    f.volume:SetScript("OnMouseWheel", function(self, delta)
        self.userAdjusting = true -- wheel uses SetValue, which reports programmatic input
        self:SetValue(math.max(0, math.min(1, self:GetValue() + delta * 0.05)))
        self.userAdjusting = nil
    end)
    Tooltip(f.volume, "Hlasitost dabingu", function(self)
        local channel = VolumeChannel()
        return ("%s: %d %%\nStejný posuvník jako v Nastavení → Zvuk (kolečkem myši po 5 %%)."):format(
            CHANNEL_NAME[channel], math.floor(self:GetValue() * 100 + 0.5))
    end)
    f.volume:SetScript("OnEvent", function(_, _, cvar)
        local _, current = VolumeChannel()
        if not cvar or cvar == current or cvar:lower() == current:lower() or cvar:find("Enable") then SyncVolume() end
    end)
    f.volume:RegisterEvent("CVAR_UPDATE")
    f.volumeIcon = f:CreateTexture(nil, "OVERLAY")
    f.volumeIcon:SetSize(16, 16)
    f.volumeIcon:SetPoint("RIGHT", f.volume, "LEFT", -3, 0)
    if f.volumeIcon:SetTexture(SPEAKER_TEX) == false then
        f.volumeIcon:SetTexture("Interface\\GossipFrame\\GossipGossipIcon")
    end

    -- úchyt pro roztažení (vpravo dole): doprava širší okno, dolů vyšší titulky
    f.grip = CreateFrame("Button", nil, f)
    f.grip:SetSize(16, 16)
    f.grip:SetPoint("BOTTOMRIGHT", -6, 6)
    f.grip:SetFrameLevel(f:GetFrameLevel() + 10)
    f.grip:SetNormalTexture(GRIP_TEX .. "-Up")
    f.grip:SetHighlightTexture(GRIP_TEX .. "-Highlight")
    f.grip:SetPushedTexture(GRIP_TEX .. "-Down")
    f.grip:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or DB().voicePlayerLocked == true then return end
        -- ukotvit levý horní roh, ať se okno roztahuje jen doprava a dolů
        local left, top = f:GetLeft(), f:GetTop()
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        local scale = f:GetEffectiveScale()
        local x, y = GetCursorPosition()
        self.start = { x = x / scale, y = y / scale, width = P.width, subsHeight = P.subsHeight }
        self:SetScript("OnUpdate", function()
            local cx, cy = GetCursorPosition()
            cx, cy = cx / scale, cy / scale
            P.width = math.floor(math.max(MIN_WIDTH, math.min(MAX_WIDTH, self.start.width + cx - self.start.x)))
            P.subsHeight = math.floor(math.max(MIN_SUBS, math.min(MAX_SUBS, self.start.subsHeight + self.start.y - cy)))
            Refresh()
        end)
    end)
    f.grip:SetScript("OnMouseUp", function(self)
        if not self.start then return end
        self:SetScript("OnUpdate", nil)
        self.start = nil
        WowfCZ_DB.voicePlayerSize = { P.width, P.subsHeight }
        SavePosition()
    end)
    Tooltip(f.grip, "Roztáhnout", "Táhni doprava pro širší okno, dolů pro vyšší titulky.")

    -- co se v minimalizovaném okně schová
    f.fullOnly = { f.header, portraitBox, close, f.minimize, f.lock, f.title, f.titleHover, f.waitText, f.time, f.subsBtn, f.listBtn, f.grip,
                   f.volume, f.volumeIcon }
    local size = DB().voicePlayerSize
    if type(size) == "table" then
        P.width = math.max(MIN_WIDTH, math.min(MAX_WIDTH, tonumber(size[1]) or WIDTH))
        P.subsHeight = math.max(MIN_SUBS, math.min(MAX_SUBS, tonumber(size[2]) or SUBS_HEIGHT))
    end
    P.subs = DB().voiceSubtitles == true
    P.mini = DB().voicePlayerMini == true
    f:SetScript("OnUpdate", OnUpdate)
    f:Hide()
end

----------------------------------------------------------------------
-- Veřejné funkce a reakce na dabing
----------------------------------------------------------------------

local function Open(pin, classicPreview)
    if not classicPreview and Voice.PlayerStyle() ~= "classic" and Voice.DialoguePlayer then
        if f then f:Hide() end
        return Voice.DialoguePlayer.Open(pin)
    end
    if Voice.DialoguePlayer then Voice.DialoguePlayer.Hide() end
    if not f then Create() end
    -- Ruční připnutí platí jen po dobu otevření okna, ne po zavření náhledu.
    P.pinned = pin or (f:IsShown() and P.pinned)
    P.hideAt = nil
    f:SetAlpha(1)
    f:Show()
    Refresh()
    -- otevřené, ale nic nehraje (nahrávka se nepustila): ať tu nezůstane viset napořád
    if not P.pinned and not Voice.IsPlaying() and not Voice.paused then P.hideAt = GetTime() + AUTO_HIDE end
end

-- Z deníku / příkazu: okno ukázat i po vypnutí automatického zobrazení
function Voice.ShowPlayer() Open(false) end

function Voice.ReloadPlayerCaptions()
    if f then
        SetSubtitles(Voice.now or Voice.pausedInfo or Voice.last,true)
        Refresh()
    end
    if Voice.DialoguePlayer then Voice.DialoguePlayer.ReloadCaptions() end
end

function Voice.TogglePlayer()
    if Voice.PlayerStyle() ~= "classic" and Voice.DialoguePlayer then return Voice.DialoguePlayer.Toggle() end
    if f and f:IsShown() then
        P.pinned = false
        f:Hide()
    else
        Open(true)
    end
end

function Voice.ResetPlayerPosition()
    if Voice.PlayerStyle() ~= "classic" and Voice.DialoguePlayer then return Voice.DialoguePlayer.Reset() end
    WowfCZ_DB.voicePlayerPos = nil
    if f then RestorePosition() end
end

function Voice.SetPlayerStyle(style)
    if style ~= "classic" and style ~= "dialogue" and style ~= "subtitles" then return false end
    local visible = (f and f:IsShown()) or (Voice.DialoguePlayer and Voice.DialoguePlayer.IsShown())
    if f then f:Hide() end
    if Voice.DialoguePlayer then Voice.DialoguePlayer.Hide() end
    Voice.playerPreview = nil
    WowfCZ_DB.voicePlayerStyle = style
    if visible or (Enabled() and (Voice.IsPlaying() or Voice.paused)) then Open(false) end
    return true
end

-- Vzhled lze vyzkoušet bez přehrávání nebo změny uložené volby.
function Voice.PreviewPlayerStyle(style)
    if style ~= "classic" and style ~= "dialogue" and style ~= "subtitles" then return false end
    Voice.playerPreview = true
    if f then f:Hide() end
    if Voice.DialoguePlayer then Voice.DialoguePlayer.Hide() end
    if style == "classic" then Open(true, true)
    elseif Voice.DialoguePlayer and (style == "dialogue" or style == "subtitles") then
        Voice.DialoguePlayer.Preview(style)
    end
end

function Voice.ClosePlayerPreview()
    if not Voice.playerPreview then return end
    Voice.playerPreview = nil
    if f then f:Hide() end
    if Voice.DialoguePlayer then Voice.DialoguePlayer.Hide() end
end

Voice.Listen(function()
    Voice.ClosePlayerPreview()
    if Voice.PlayerStyle() ~= "classic" and Voice.DialoguePlayer then
        if f then f:Hide() end
        Voice.DialoguePlayer.Changed()
        return
    end
    if Voice.DialoguePlayer then Voice.DialoguePlayer.Hide() end
    local now = Voice.now
    -- zavřené křížkem zůstane schované jen do konce toho jednoho přehrání (i stejný klip puštěný znovu okno ukáže)
    if now ~= P.closed then P.closed = nil end
    -- pozdrav NPC je na vteřinu - okno kvůli němu nevyskakuje (otevřené ho ale ukáže)
    if now and not now.greeting and now ~= P.closed and Enabled() and not (f and f:IsShown()) then
        Open(false)
        return
    end
    if f and f:IsShown() then
        f:SetAlpha(1)
        Refresh()
    end
end)
