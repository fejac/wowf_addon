-- Dva alternativní pohledy na stejný přehrávač. Tento soubor nepouští ani neřadí zvuk.
local _, ns = ...
local V = WowfCZVoice
local D = {}
V.DialoguePlayer = D
local frame, style, shownInfo, closedInfo, hideAt, pinned, demo, manualScroll
local ART = "Interface\\AddOns\\WowfCZ\\Art\\Player\\"
local GOLD = { .88, .72, .40 }
local function DB() return WowfCZ_DB or {} end
local function Font(parent, size, color)
    local text = parent:CreateFontString(nil, "OVERLAY")
    text:SetFont(ns.FontPath and ns.FontPath() or "Interface\\AddOns\\WowfCZ\\Fonts\\FRIZQT__.ttf", size, "")
    text:SetTextColor(unpack(color or { .94, .91, .84 }))
    text:SetJustifyH("LEFT")
    return text
end
local function Box(parent, name)
    local box = CreateFrame("Frame", name, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    box:SetBackdropColor(.035, .045, .055, .98)
    box:SetBackdropBorderColor(.38, .31, .19, 1)
    return box
end
local function Button(parent, label, width, callback)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 26)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(.16, .14, .10, .85)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local text = Font(b, 12, GOLD)
    text:SetPoint("CENTER"); text:SetJustifyH("CENTER")
    text:SetText(label)
    b.label, b.background = text, bg
    b:SetScript("OnEnter",function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:SetText(self.tooltip or label)
        if V.CzechTooltip then V.CzechTooltip() end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
    b:SetScript("OnClick", callback)
    return b
end
local function TextOf(info)
    local caption = info and info.clip and WowfCZ_VoiceCaptions and WowfCZ_VoiceCaptions[info.clip]
    if caption == "" then caption = nil end -- export maže poznámky v <…>; celá poznámka = prázdný titulek
    local text = caption or (info and (info.text or (info.questID and V.TextFor and V.TextFor(info.questID, info.part))))
    return (text or "Pro tuto nahrávku není text k dispozici."):gsub("%$[Bb]", "\n\n"):gsub("<[^>]+>", "")
end
local function Current()
    return V.now or V.pausedInfo or V.last
end
local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end
local function Position()
    frame:ClearAllPoints()
    local positions = DB().voicePlayerAltPos or {}
    local pos = positions[style]
    if type(pos) == "table" and pos[1] then
        frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        frame:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, style == "dialogue" and 100 or 170)
    end
end
local function UpdateSubtitleHover()
    if not frame or style~="subtitles" then return end
    local hovered=frame:IsMouseOver() or (frame.list:IsShown() and frame.list:IsMouseOver()) or frame.resizeStart~=nil
    for _,button in ipairs({frame.stop,frame.pause,frame.next,frame.listToggle}) do button:SetShown(hovered) end
    frame.report:SetShown(hovered and not demo)
    frame.resize:SetShown(hovered and not demo)
    frame.resize:SetAlpha(.6)
    frame.time:SetShown(hovered)
end
local function FillList()
    local count=#V.queue
    local pages=math.max(1,math.ceil(count/8))
    frame.queuePage=math.max(1,math.min(pages,frame.queuePage or 1))
    local offset=(frame.queuePage-1)*8
    for i,row in ipairs(frame.rows) do
        local clip=V.queue[offset+i]
        local info=clip and V.Info(clip)
        row.entry=clip and {clip=clip,index=offset+i} or nil
        row.number:SetText(clip and tostring(offset+i) or "")
        row.label:SetText(clip and ((info and info.title) or clip) or "")
        local part=info and V.PART[info.part]
        row.meta:SetText(clip and table.concat({(info and info.who) or "Vypravěč",part or "Nahrávka"}," · ") or "")
        row.tooltip=clip and ((info and info.title or clip).."\nLevý klik: přehrát odtud\nPravý klik: odebrat z fronty") or ""
        row:SetShown(clip~=nil)
    end
    frame.listTitle:SetText(("Fronta · %d"):format(count))
    frame.listTitle:SetWidth(frame:GetWidth()-220)
    frame.pageText:SetText(("%d / %d"):format(frame.queuePage,pages))
    frame.pageText:SetShown(pages>1)
    frame.previousPage:SetShown(pages>1); frame.nextPage:SetShown(pages>1)
    frame.previousPage:SetEnabled(frame.queuePage>1); frame.nextPage:SetEnabled(frame.queuePage<pages)
    frame.listEmpty:SetShown(count==0)
    frame.list:SetHeight(166+math.max(1,math.min(8,count-offset))*40)
    frame.listToggle.label:SetText(style=="dialogue" and "=" or ("Fronta · %d"):format(count))
    frame.listToggle.tooltip=("Fronta: %d čekajících nahrávek"):format(count)
    frame.queueBadge:SetText(tostring(count))
    frame.queueBadge:SetShown(style=="subtitles" and not demo)
    frame.queueBadgeBackground:SetShown(style=="subtitles" and not demo)
    frame.queueHint:Hide(); frame.queueHint:SetText("")
end

function D.Refresh()
    if not frame then return end
    local info = demo and { who="Vypravěč", title="Tvoje dobrodružství začíná",
        text="V dálce se zvedají věže Stormwindu. Cesta před tebou skrývá nové příběhy, přátele i nebezpečí.\n\n"
            .. "Toto je pouze náhled přehrávače. Nahrávka se nespouští a tvoje fronta zůstává zachovaná.", length=40 }
        or Current()
    if demo then info = frame.demoInfo or info; frame.demoInfo = info end
    frame.who:SetText(info and info.who or "Český dabing")
    frame.title:SetText(info and info.title or "Vyber nahrávku k přehrání")
    frame.caption:SetText(demo and "NÁHLED VZHLEDU · BEZ ZVUKU" or (style == "dialogue" and "PŘÍBĚHY AZEROTHU" or "ČESKÝ DABING"))
    local captionInfo=not demo and V.CaptionInfo and V.CaptionInfo(info) or info
    local captionClip=captionInfo and captionInfo.clip
    if shownInfo ~= info or frame.captionClip~=captionClip then
        shownInfo, manualScroll, frame.captionTime = info, false, 0
        frame.captionClip=captionClip
        frame.captionDuration=captionInfo and captionInfo.length or 0
        frame.text:SetText(TextOf(captionInfo))
        frame.child:SetHeight(math.max(1, frame.text:GetStringHeight() + 12))
        frame.scroll:SetVerticalScroll(0)
        frame.timed = false
        if frame.wordCaption then
            local timing = DB().voiceWordHighlight ~= false and captionInfo and WowfCZ_WordTimings and WowfCZ_WordTimings[captionClip]
            if demo then
                timing={}; local t=0
                for word in TextOf(info):gmatch("%S+") do timing[#timing+1]={word,t,t+.5}; t=t+.6 end
            end
            frame.timed = frame.wordCaption:Set(timing,frame.child:GetWidth(),style=="dialogue" and 5 or 3,
                style=="dialogue" and {.18,.09,.035} or {.94,.91,.84},style=="dialogue" and {.42,.075,.015} or {1,.82,.40},style=="subtitles" and {center=true,shadow=true,activeColor={.58,.56,.52}} or nil)
            frame.text:SetShown(not frame.timed)
            if frame.timed then frame.child:SetHeight(style=="dialogue" and 108 or 70) end
        end
        local live = info and info.npc and UnitExists("npc")
        if live and SetPortraitTexture then SetPortraitTexture(frame.portrait, "npc")
        else frame.portrait:SetTexture(ART.."narrator-v1.tga") end
        -- PlayerModel has a transparent background. Never leave the static
        -- portrait underneath it: its second head shows through during animation.
        frame.portrait:Show()
        if frame.model then
            frame.model:Hide()
            if live and style=="dialogue" and frame.model.SetUnit then
                frame.model:SetUnit("npc")
                if frame.model.SetPortraitZoom then frame.model:SetPortraitZoom(1) end
                frame.portrait:Hide()
                frame.model:Show()
            end
        end
    end
    if style=="dialogue" then
        local width=math.min(180,frame.who:GetStringWidth())
        frame.who:SetWidth(width)
        frame.title:ClearAllPoints(); frame.title:SetPoint("LEFT",frame.who,"RIGHT",8,0)
        frame.title:SetWidth(math.max(70,frame:GetWidth()-188-width-220))
    end
    if style=="subtitles" then
        frame.portraitBox:ClearAllPoints(); frame.portraitBox:SetPoint("TOPLEFT",20,-14)
        frame.who:ClearAllPoints(); frame.who:SetPoint("TOPLEFT",frame.portraitBox,"TOPRIGHT",12,-1)
        frame.who:SetWidth(frame:GetWidth()-104)
        frame.title:ClearAllPoints(); frame.title:SetPoint("TOPLEFT",frame.who,"BOTTOMLEFT",0,-5)
        frame.title:SetWidth(frame:GetWidth()-104)
        frame.portraitBadge:SetShown(info and info.questID~=nil)
        local playing=V.IsPlaying() and not V.paused
        frame.pause.icon:SetShown(not playing)
        for _,bar in ipairs(frame.pause.subtitleBars) do bar:SetShown(playing) end
    end
    local active = V.IsPlaying() or V.paused or #V.queue > 0
    frame.replay:SetEnabled(not demo and info ~= nil)
    frame.pause:SetEnabled(not demo and active)
    frame.pause.label:SetText(V.paused and "Pokračovat" or "Pauza")
    frame.pause.tooltip=V.paused and "Pokračovat" or "Pauza"
    if style=="dialogue" then
        frame.pause.label:SetText("")
        frame.pause.tooltip=V.paused and "Pokračovat" or "Pauza"
        frame.pause.icon:SetTexture(ART..(V.paused and "play-v1.tga" or "pause-v1.tga"))
    end
    if frame.wordCaption and frame.timed and not V.IsPlaying() and not demo then
        frame.wordCaption:Update(frame.captionTime or 0,true)
    end
    frame.stop:SetEnabled(not demo and active)
    -- Přeskočit umí ukončit i poslední knihu včetně zbývajících stran.
    frame.next:SetEnabled(not demo and active)
    frame.listToggle:SetEnabled(not demo)
    frame.lock.label:SetText(DB().voicePlayerLocked and "Zámek" or "Volné")
    frame.lock:SetEnabled(not demo)
    frame.timingStatus:Hide()
    frame.timingStatus:SetText(demo and "Náhled zvýraznění" or frame.timed and "Zvýrazňování slov" or "Časování slov není připravené")
    frame.syncing=true
    frame.volume:SetValue(V.ChannelVolume(V.VolumeCVar()))
    frame.syncing=false
    FillList()
end
local function Create()
    frame = Box(UIParent, "WowfCZ_DialoguePlayer")
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true); frame:SetClampedToScreen(true)
    frame:EnableMouse(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if DB().voicePlayerLocked ~= true then self:SetMovable(true); self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if demo then return end
        local point, _, relative, x, y = self:GetPoint()
        WowfCZ_DB.voicePlayerAltPos = WowfCZ_DB.voicePlayerAltPos or {}
        WowfCZ_DB.voicePlayerAltPos[style] = {point,relative,x,y}
    end)
    local stripe = frame:CreateTexture(nil, "ARTWORK")
    stripe:SetColorTexture(unpack(GOLD)); stripe:SetHeight(2)
    stripe:SetPoint("TOPLEFT", 12, -4); stripe:SetPoint("TOPRIGHT", -12, -4)
    frame.stripe=stripe
    frame.skin=frame:CreateTexture(nil,"BACKGROUND")
    frame.skin:SetAllPoints(); frame.skin:SetTexture(ART.."dialogue-frame-v1.tga")
    frame.skin:SetTexCoord(0,1,0,.939453125)
    frame.subtitleShade=frame:CreateTexture(nil,"BACKGROUND")
    frame.subtitleShade:SetPoint("TOPLEFT",0,0); frame.subtitleShade:SetPoint("BOTTOMRIGHT",0,36)
    frame.subtitleShade:SetTexture(ART.."subtitle-panel-v2.tga")
    frame.subtitleRule=frame:CreateTexture(nil,"ARTWORK")
    frame.subtitleRule:SetPoint("TOPLEFT",74,-61); frame.subtitleRule:SetPoint("TOPRIGHT",-24,-61)
    frame.subtitleRule:SetHeight(1); frame.subtitleRule:SetColorTexture(.65,.51,.23,.20)
    frame.portraitBox = CreateFrame("Frame",nil,frame)
    frame.portraitBox:SetSize(92, 92); frame.portraitBox:SetPoint("TOPLEFT", 20, -52)
    frame.portrait = frame.portraitBox:CreateTexture(nil, "ARTWORK")
    frame.portrait:SetPoint("TOPLEFT", 0, 0); frame.portrait:SetPoint("BOTTOMRIGHT", 0, 0)
    frame.portrait:SetTexCoord(.05, .95, .05, .95)
    frame.portraitRing=frame.portraitBox:CreateTexture(nil,"OVERLAY")
    frame.portraitRing:SetAllPoints(); frame.portraitRing:SetTexture(ART.."subtitle-portrait-v1.tga")
    if frame.portraitBox.CreateMaskTexture and frame.portrait.AddMaskTexture then
        frame.portraitMask=frame.portraitBox:CreateMaskTexture(nil,"ARTWORK")
        frame.portraitMask:SetAllPoints(frame.portrait)
        frame.portraitMask:SetTexture(ART.."subtitle-mask-v1.tga")
    end
    frame.portraitBadge=frame.portraitBox:CreateTexture(nil,"OVERLAY")
    frame.portraitBadge:SetSize(13,13); frame.portraitBadge:SetPoint("BOTTOMRIGHT",1,-1)
    frame.portraitBadge:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
    frame.model=CreateFrame("PlayerModel",nil,frame.portraitBox)
    frame.model:SetPoint("TOPLEFT",0,0); frame.model:SetPoint("BOTTOMRIGHT",0,0); frame.model:Hide()
    frame.paper=frame:CreateTexture(nil,"BACKGROUND",nil,1)
    frame.paper:SetPoint("TOPLEFT",4,-4); frame.paper:SetPoint("BOTTOMRIGHT",-4,4)
    frame.paper:SetTexture("Interface\\Stationery\\StationeryTest1")
    frame.paper:SetTexCoord(.04,.96,.08,.92); frame.paper:SetAlpha(.7)
    frame.caption = Font(frame, 10, GOLD); frame.caption:SetPoint("TOPLEFT", 22, -16)
    frame.separator=Font(frame,18,{.6,.6,.6}); frame.separator:SetText("•")
    frame.who = Font(frame, 21, GOLD)
    frame.title = Font(frame, 13, { .62, .68, .72 })
    frame.who:SetWordWrap(false); frame.title:SetWordWrap(false)
    frame.close = Button(frame,"×",24,function()
        closedInfo=V.now; pinned=false; demo=false; frame:Hide(); frame.list:Hide()
    end)
    frame.close:SetPoint("TOPRIGHT", -12, -12)
    frame.report=Button(frame,"!",26,function()
        if demo or not ns.BugReport then return end
        if GameTooltip then GameTooltip:Hide() end
        ns.BugReport.Open((V.now or V.last or {}).clip)
    end)
    frame.report.tooltip="Nahlásit chybu"
    frame.lock=Button(frame,"Volné",56,function()
        WowfCZ_DB.voicePlayerLocked = DB().voicePlayerLocked ~= true
        D.Refresh()
    end)
    frame.lock:SetPoint("TOPRIGHT",-154,-12)
    frame.scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    frame.child = CreateFrame("Frame", nil, frame.scroll)
    frame.child:SetHeight(1); frame.scroll:SetScrollChild(frame.child)
    frame.text = Font(frame.child, 18)
    frame.text:SetPoint("TOPLEFT", 0, -2); frame.text:SetWordWrap(true); frame.text:SetSpacing(4)
    if ns.WordCaption then
        frame.wordCaption=ns.WordCaption.New(frame.child,ns.FontPath(),18)
    end
    frame.scroll:EnableMouseWheel(true)
    frame.scroll:SetScript("OnMouseWheel",function(self,delta)
        if frame.timed then return end
        manualScroll=true
        self:SetVerticalScroll(math.max(0,math.min(self:GetVerticalScrollRange() or 0,self:GetVerticalScroll()-delta*28)))
    end)
    frame.progress = CreateFrame("StatusBar", nil, frame)
    frame.progress:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    frame.progress:SetStatusBarColor(.78,.62,.3,1); frame.progress:SetMinMaxValues(0,1)
    frame.progress:SetHeight(2); frame.progress:SetPoint("BOTTOMLEFT",18,44); frame.progress:SetPoint("BOTTOMRIGHT",-18,44)
    frame.replay=Button(frame,"Znovu",62,function() V.Replay() end)
    frame.pause=Button(frame,"Pauza",86,function() if V.paused then V.Resume() else V.Pause() end end)
    frame.stop=Button(frame,"Stop",52,function() V.Stop() end)
    frame.next=Button(frame,"Další",55,function() V.Next() end)
    local previous
    for _, b in ipairs({frame.replay,frame.pause,frame.stop,frame.next}) do
        if previous then b:SetPoint("LEFT",previous,"RIGHT",5,0) else b:SetPoint("BOTTOMLEFT",18,10) end
        previous=b
    end
    frame.time=Font(frame,12,{.65,.69,.72}); frame.time:SetPoint("LEFT",previous,"RIGHT",12,0)
    frame.queueHint=Font(frame,11,{.82,.73,.53})
    frame.queueHint:SetPoint("BOTTOMLEFT",24,48); frame.queueHint:SetWordWrap(false)
    frame.queueHint:SetShadowColor(0,0,0,.9); frame.queueHint:SetShadowOffset(1,-1)
    frame.queueHint:Hide()
    frame.listToggle=Button(frame,"Seznam",92,function() frame.list:SetShown(not frame.list:IsShown()) end)
    frame.listToggle:SetPoint("BOTTOMRIGHT",-18,10)
    frame.next.subtitleEnd=frame.next:CreateTexture(nil,"OVERLAY")
    frame.next.subtitleEnd:SetSize(2,12); frame.next.subtitleEnd:SetPoint("CENTER",5,0)
    frame.next.subtitleEnd:SetColorTexture(1,.82,0); frame.next.subtitleEnd:Hide()
    frame.pause.subtitleBars={}
    frame.listToggle.subtitleBars={}
    for _,x in ipairs({-3,3}) do
        local bar=frame.pause:CreateTexture(nil,"OVERLAY"); bar:SetSize(3,11)
        bar:SetPoint("CENTER",x,0); bar:SetColorTexture(1,.82,0); bar:Hide()
        frame.pause.subtitleBars[#frame.pause.subtitleBars+1]=bar
    end
    for _,y in ipairs({-4,0,4}) do
        local bar=frame.listToggle:CreateTexture(nil,"OVERLAY"); bar:SetSize(11,1.5)
        bar:SetPoint("CENTER",0,y); bar:SetColorTexture(.72,.78,.82); bar:Hide()
        frame.listToggle.subtitleBars[#frame.listToggle.subtitleBars+1]=bar
    end

    frame.queueBadgeBackground=frame.listToggle:CreateTexture(nil,"ARTWORK")
    frame.queueBadgeBackground:SetTexture(ART.."subtitle-control-v1.tga")
    frame.queueBadgeBackground:SetSize(18,18); frame.queueBadgeBackground:SetPoint("TOPRIGHT",3,4)
    frame.queueBadge=Font(frame.listToggle,10,{1,.87,.48})
    frame.queueBadge:SetPoint("CENTER",frame.queueBadgeBackground,"CENTER",0,0)
    frame.queueBadge:SetShadowColor(0,0,0,1); frame.queueBadge:SetShadowOffset(1,-1)
    frame.volume=CreateFrame("Slider",nil,frame,"OptionsSliderTemplate")
    frame.volume:SetSize(82,14); frame.volume:SetMinMaxValues(0,1); frame.volume:SetValueStep(.05)
    frame.volume:SetPoint("TOPRIGHT",-55,-20)
    for _, key in ipairs({"Low","High","Text"}) do if frame.volume[key] then frame.volume[key]:Hide() end end
    frame.volume:SetScript("OnValueChanged",function(_,value,userInput)
        if not frame.syncing and not demo and userInput ~= false then V.SetChannelVolume(V.VolumeCVar(),value) end
    end)
    frame.list=Box(frame); frame.list:SetPoint("BOTTOMLEFT",frame,"TOPLEFT",0,8)
    frame.list:SetHeight(252); frame.list:SetClampedToScreen(true)
    frame.rows={}
    frame.listTitle=Font(frame.list,17,GOLD); frame.listTitle:SetPoint("TOPLEFT",16,-15)
    frame.listHelp=Font(frame.list,11,{.64,.64,.60})
    frame.listHelp:SetPoint("TOPLEFT",16,-40)
    frame.listHelp:SetText("Levý klik: přehrát odtud    Pravý klik: odebrat")
    frame.pageText=Font(frame.list,11,{.65,.65,.62}); frame.pageText:SetPoint("TOPRIGHT",-110,-19)
    frame.previousPage=Button(frame.list,"<",24,function() frame.queuePage=(frame.queuePage or 1)-1; FillList() end)
    frame.previousPage:SetPoint("TOPRIGHT",-76,-12)
    frame.nextPage=Button(frame.list,">",24,function() frame.queuePage=(frame.queuePage or 1)+1; FillList() end)
    frame.nextPage:SetPoint("TOPRIGHT",-46,-12)
    frame.listClose=Button(frame.list,"×",24,function() frame.list:Hide() end)
    frame.listClose:SetPoint("TOPRIGHT",-16,-12); frame.listClose.tooltip="Zavřít frontu"
    frame.timingStatus=Font(frame.list,11,{.65,.69,.72}); frame.timingStatus:Hide()
    for i=1,8 do
        local row=Button(frame.list,"",560,function(self,button)
            if not self.entry or demo then return end
            if button=="RightButton" then V.RemoveQueued(self.entry.clip)
            else V.PlayFromQueue(self.entry.clip) end
            D.Refresh()
        end)
        row:RegisterForClicks("LeftButtonUp","RightButtonUp")
        row:SetHeight(38); row:SetPoint("TOPLEFT",12,-62-(i-1)*40)
        row.background:SetColorTexture(.12,.12,.11,i%2==0 and .65 or .9)
        row.number=Font(row,13,GOLD); row.number:SetPoint("LEFT",10,0); row.number:SetWidth(24)
        row.label:SetFont(ns.FontPath(),14,""); row.label:SetTextColor(.93,.89,.77)
        row.label:SetJustifyH("LEFT"); row.label:ClearAllPoints()
        row.label:SetPoint("TOPLEFT",42,-5); row.label:SetPoint("TOPRIGHT",-12,-5); row.label:SetWordWrap(false)
        row.meta=Font(row,11,{.55,.55,.51}); row.meta:SetPoint("TOPLEFT",42,-23)
        row.meta:SetPoint("TOPRIGHT",-12,-23); row.meta:SetWordWrap(false)
        frame.rows[i]=row
    end
    frame.listEmpty=Font(frame.list,14,{.64,.64,.60}); frame.listEmpty:SetPoint("TOPLEFT",18,-76)
    frame.listEmpty:SetText("Fronta je prázdná.")
    frame.list:Hide()
    frame.resize=CreateFrame("Button",nil,frame)
    frame.resize:SetSize(20,20); frame.resize:SetPoint("BOTTOMRIGHT",-5,5)
    frame.resize:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    frame.resize:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    frame.resize:SetScript("OnMouseDown",function(_,button)
        if button~="LeftButton" or demo or DB().voicePlayerLocked then return end
        local x=GetCursorPosition()
        frame.resizeStart={x=x,scale=frame:GetScale()}
    end)
    frame.resize:SetScript("OnMouseUp",function() frame.resizeStart=nil end)
    frame.resize:SetScript("OnHide",function() frame.resizeStart=nil end)
    frame.resize:SetScript("OnUpdate",function()
        if not frame.resizeStart then return end
        if not IsMouseButtonDown("LeftButton") then frame.resizeStart=nil; return end
        local x=GetCursorPosition()
        D.SetScale(frame.resizeStart.scale+(x-frame.resizeStart.x)/UIParent:GetEffectiveScale()/frame:GetWidth())
    end)
    local elapsed=0
    frame:SetScript("OnUpdate",function(self,dt)
        elapsed=elapsed+dt; if elapsed<.05 then return end; elapsed=0
        if style=="subtitles" then UpdateSubtitleHover() else frame.resize:SetAlpha(1) end
        local info=shownInfo
        local source=not demo and V.CaptionInfo and V.CaptionInfo(info)
        if source and source.clip~=frame.captionClip then D.Refresh() end
        local duration=info and info.length or 0
        local at=demo and 12 or (V.IsPlaying() and V.Elapsed() or (V.paused and (V.PausedAt and V.PausedAt() or 0) or duration))
        local waiting=not V.IsPlaying() and V.queueTimer and V.IsChronicleClip(V.queue[1])
        frame.time:SetText(demo and "Náhled" or V.paused and "Pauza" or waiting
            and ("Kronika za %d s"):format(math.max(0,math.ceil((V.narrationReadyAt or GetTime())-GetTime())))
            or Clock(at).." / "..Clock(duration))
        local fraction=duration>0 and math.max(0,math.min(1,at/duration)) or 0
        frame.progress:SetValue(fraction)
        local captionAt=not demo and V.CaptionElapsed and V.CaptionElapsed() or at
        if frame.timed and (V.IsPlaying() or demo) then
            frame.captionTime=demo and GetTime()%20 or captionAt
            frame.wordCaption:Update(frame.captionTime)
        elseif V.IsPlaying() and not manualScroll and not demo then
            local line=style=="dialogue" and 19 or 22
            local range=frame.scroll:GetVerticalScrollRange() or 0
            local captionFraction=(frame.captionDuration or 0)>0 and math.min(1,captionAt/frame.captionDuration) or fraction
            frame.scroll:SetVerticalScroll(math.min(range,math.floor(range*captionFraction/line)*line))
        end
        if not pinned and not demo and not V.IsPlaying() and not V.paused and #V.queue==0 then
            hideAt=hideAt or GetTime()+6
            -- Otevřená fronta drží okno jen pod myší: v titulcích je „Skrýt přehrávač“ jen v ní, takže by
            -- jednou otevřený seznam samozavírání vypnul napořád (#213). Při schování se zavře i seznam.
            if self:IsMouseOver() or (frame.list:IsShown() and frame.list:IsMouseOver()) then hideAt=GetTime()+6 end
            if GetTime()>hideAt then self:Hide(); frame.list:Hide() end
        else hideAt=nil end
    end)
    frame:Hide()
end
local function Open(pin, selected, preview)
    if not frame then Create() end
    style, demo = selected or V.PlayerStyle(), preview or false
    shownInfo, frame.demoInfo = nil, nil
    local dialogue=style=="dialogue"
    local subtitle=style=="subtitles"
    local width=dialogue and 800 or 760
    frame:SetSize(width,dialogue and (800*505/2151) or 210)
    frame:SetBackdropColor(dialogue and .87 or .035,dialogue and .69 or .045,dialogue and .43 or .055,1)
    if dialogue then frame:SetBackdrop(nil)
    else
        frame:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=12})
        frame:SetBackdropColor(.035,.045,.055,1)
        frame:SetBackdropBorderColor(.38,.31,.19,1)
    end
    frame.skin:SetShown(dialogue); frame.paper:Hide(); frame.stripe:Hide()
    frame.portraitRing:SetShown(subtitle); frame.portraitBadge:Hide(); frame.separator:Hide()
    frame.subtitleShade:SetShown(subtitle); frame.subtitleRule:SetShown(subtitle)
    frame.next.subtitleEnd:SetShown(subtitle)
    for _,bar in ipairs(frame.pause.subtitleBars) do bar:Hide() end
    for _,bar in ipairs(frame.listToggle.subtitleBars) do bar:SetShown(subtitle) end
    frame.replay:SetParent(frame); frame.next:SetParent(frame); frame.close:SetParent(frame)
    frame.text:SetJustifyH(subtitle and "CENTER" or "LEFT")
    for _,text in ipairs({frame.who,frame.title,frame.separator,frame.text}) do
        text:SetShadowColor(0,0,0,subtitle and .9 or 0)
        text:SetShadowOffset(subtitle and 1 or 0,subtitle and -1 or 0)
    end
    if frame.portraitMask then
        if subtitle and not frame.portraitMasked then frame.portrait:AddMaskTexture(frame.portraitMask); frame.portraitMasked=true
        elseif not subtitle and frame.portraitMasked then frame.portrait:RemoveMaskTexture(frame.portraitMask); frame.portraitMasked=false end
    end
    frame.portrait:ClearAllPoints()
    frame.portrait:SetPoint("TOPLEFT",subtitle and 4 or 0,subtitle and -4 or 0)
    frame.portrait:SetPoint("BOTTOMRIGHT",subtitle and -4 or 0,subtitle and 4 or 0)
    frame.portrait:SetTexCoord(subtitle and 0 or .05,subtitle and 1 or .95,subtitle and 0 or .05,subtitle and 1 or .95)
    frame:SetScale(D.GetScale(style))
    frame.resize:SetShown(not preview)
    if frame.scroll.ScrollBar then frame.scroll.ScrollBar:Hide() end
    local left=dialogue and 188 or 24
    frame.portraitBox:ClearAllPoints(); frame.portraitBox:SetPoint("TOPLEFT",19,-22)
    frame.portraitBox:SetSize(143,143)
    frame.who:SetTextColor(unpack(dialogue and {.25,.10,.025} or GOLD))
    frame.who:SetFont(ns.FontPath(),dialogue and 18 or 21,"")
    frame.title:SetTextColor(unpack(dialogue and {.34,.21,.10} or {.62,.68,.72}))
    frame.title:SetFont(ns.FontPath(),dialogue and 13 or 18,"")
    frame.text:SetTextColor(unpack(dialogue and {.18,.09,.035} or {.94,.91,.84}))
    frame.text:SetFont(ns.FontPath(),dialogue and 15 or 18,"")
    if frame.wordCaption then frame.wordCaption:SetFont(ns.FontPath(),dialogue and 15 or 18) end
    frame.caption:SetShown(not dialogue)
    frame.portraitBox:SetShown(dialogue)
    frame.who:ClearAllPoints(); frame.who:SetPoint("TOPLEFT",left,dialogue and -24 or -40); frame.who:SetWidth(width-left-28)
    frame.title:ClearAllPoints(); frame.title:SetPoint("TOPLEFT",left,-67); frame.title:SetWidth(width-left-28)
    frame.scroll:ClearAllPoints(); frame.scroll:SetPoint("TOPLEFT",left,dialogue and -61 or -94)
    frame.scroll:SetPoint("BOTTOMRIGHT",-24,dialogue and 20 or 55)
    frame.child:SetWidth(width-left-28); frame.text:SetWidth(width-left-28)
    frame.list:SetWidth(width)
    for _, row in ipairs(frame.rows) do row:SetWidth(width-24) end
    frame.list:SetHeight(280)
    local names={"replay","pause","stop","next","list","close"}
    frame.report:ClearAllPoints()
    frame.report:SetSize(subtitle and 32 or 26,subtitle and 32 or 26)
    frame.report:SetShown(not demo)
    if subtitle then
        frame.report:SetPoint("RIGHT",frame.stop,"LEFT",-6,0)
        frame.report.background:SetTexture(ART.."subtitle-control-v1.tga")
        frame.report:SetHighlightTexture(ART.."subtitle-control-v1.tga","ADD")
        frame.report.label:SetTextColor(unpack(GOLD))
    else
        frame.report:SetPoint("TOPRIGHT",-186,-20)
        frame.report.background:SetColorTexture(.25,.10,.025,.15)
        frame.report:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight","ADD")
        frame.report.label:SetTextColor(.25,.10,.025)
    end
    local labels={"Znovu","Pauza","Stop","Další","Seznam","Zavřít"}
    for i,b in ipairs({frame.replay,frame.pause,frame.stop,frame.next,frame.listToggle,frame.close}) do
        b:Show()
        if not b.icon then b.icon=b:CreateTexture(nil,"ARTWORK"); b.icon:SetAllPoints() end
        b.icon:ClearAllPoints(); b.icon:SetAllPoints()
        b.icon:SetTexture(ART..names[i].."-v1.tga"); b.icon:SetShown(dialogue)
        b.background:SetColorTexture(.16,.14,.10,.85)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight","ADD")
        b.tooltip=labels[i]
        b.background:SetAlpha(dialogue and 0 or 1); b.label:SetShown(not dialogue)
        b.label:SetText(labels[i]); b.label:SetTextColor(unpack(GOLD))
        if dialogue then
            b:ClearAllPoints(); b:SetSize(26,26); b:SetPoint("TOPRIGHT",-18-(6-i)*28,-20)
        end
        b:SetScript("OnEnable",function(self)
            if self.icon then self.icon:SetAlpha(1) end
            if self.subtitleEnd then self.subtitleEnd:SetAlpha(1) end
        end)
        b:SetScript("OnDisable",function(self)
            if self.icon then self.icon:SetAlpha(.4) end
            if self.subtitleEnd then self.subtitleEnd:SetAlpha(.4) end
        end)
    end
    if not dialogue then
        local previous
        for i,b in ipairs({frame.replay,frame.pause,frame.stop,frame.next}) do
            b:ClearAllPoints(); b:SetSize(({62,86,52,55})[i],26)
            if previous then b:SetPoint("LEFT",previous,"RIGHT",5,0) else b:SetPoint("BOTTOMLEFT",18,10) end
            previous=b
        end
        frame.listToggle:ClearAllPoints(); frame.listToggle:SetSize(92,26); frame.listToggle:SetPoint("BOTTOMRIGHT",-18,10)
        frame.close:ClearAllPoints(); frame.close:SetSize(24,26); frame.close:SetPoint("TOPRIGHT",-12,-12)
    end
    frame.time:SetShown(not dialogue); frame.progress:SetShown(not dialogue)
    frame.volume:SetParent(dialogue and frame.list or frame); frame.volume:ClearAllPoints()
    if dialogue then frame.volume:SetPoint("BOTTOMRIGHT",frame.list,"BOTTOMRIGHT",-18,12)
    else frame.volume:SetPoint("TOPRIGHT",-55,-20) end
    frame.lock:SetParent(dialogue and frame.list or frame); frame.lock:ClearAllPoints()
    if dialogue then frame.lock:SetPoint("BOTTOMLEFT",frame.list,"BOTTOMLEFT",12,8)
    else frame.lock:SetPoint("TOPRIGHT",-154,-12) end
    if subtitle then
        frame:SetBackdrop(nil)
        frame.caption:Hide(); frame.portraitBox:Show(); frame.portraitBox:SetSize(40,40)
        frame.who:SetFont(ns.FontPath(),18,""); frame.who:SetTextColor(1,.82,0)
        frame.title:SetFont(ns.FontPath(),15,""); frame.title:SetTextColor(.72,.72,.72)
        frame.text:SetTextColor(.98,.98,.96)
        frame.scroll:ClearAllPoints(); frame.scroll:SetPoint("TOPLEFT",20,-70)
        frame.scroll:SetPoint("BOTTOMRIGHT",-20,60)
        frame.child:SetWidth(width-40); frame.text:SetWidth(width-40)
        frame.progress:Show(); frame.progress:SetAlpha(.25)
        frame.time:ClearAllPoints(); frame.time:SetPoint("BOTTOMLEFT",24,18); frame.time:Hide()
        frame.time:SetShadowColor(0,0,0,.9); frame.time:SetShadowOffset(1,-1)
        frame.list:SetHeight(320)
        for i,b in ipairs({frame.stop,frame.pause,frame.next,frame.listToggle}) do
            b:ClearAllPoints(); b:SetSize(32,32)
            b:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",-20-(4-i)*38,8)
            b.background:SetTexture(ART.."subtitle-control-v1.tga"); b.background:SetAlpha(.85)
            b:SetHighlightTexture(ART.."subtitle-control-v1.tga","ADD")
            b.label:Hide(); b.icon:Hide()
        end
        frame.stop.icon:ClearAllPoints(); frame.stop.icon:SetSize(9,9); frame.stop.icon:SetPoint("CENTER")
        frame.stop.icon:SetColorTexture(1,.82,0); frame.stop.icon:Show()
        frame.pause.icon:ClearAllPoints(); frame.pause.icon:SetSize(11,13); frame.pause.icon:SetPoint("CENTER",1,0)
        frame.pause.icon:SetTexture(ART.."classic-play-v1.tga")
        frame.next.icon:ClearAllPoints(); frame.next.icon:SetSize(10,12); frame.next.icon:SetPoint("CENTER",-2,0)
        frame.next.icon:SetTexture(ART.."classic-play-v1.tga"); frame.next.icon:Show()
        frame.next.tooltip="Další nahrávka ve frontě"
        frame.listToggle.tooltip="Fronta, hlasitost a další ovládání"
        for _,b in ipairs({frame.replay,frame.close}) do b:SetParent(frame.list) end
        frame.replay:Hide()
        frame.close:ClearAllPoints(); frame.close:SetSize(132,26); frame.close:SetPoint("BOTTOMRIGHT",-12,44)
        frame.close.label:SetText("Skrýt přehrávač")
        frame.volume:SetParent(frame.list); frame.volume:ClearAllPoints(); frame.volume:SetPoint("BOTTOMRIGHT",-18,12)
        frame.lock:SetParent(frame.list); frame.lock:ClearAllPoints(); frame.lock:SetPoint("BOTTOMLEFT",12,8)
    end
    pinned, hideAt = pin or false, nil
    Position(); frame.syncing=true; D.Refresh(); frame.syncing=false
    frame:SetFrameStrata(preview and "FULLSCREEN_DIALOG" or "MEDIUM")
    if preview then frame:ClearAllPoints(); frame:SetPoint("TOP",UIParent,"TOP",0,-32) end
    frame:SetAlpha(1); frame:Show(); UpdateSubtitleHover()
end
-- Uniform scaling preserves the generated frame and portrait proportions.
function D.GetScale(selected)
    selected=selected or V.PlayerStyle()
    local scales=DB().voicePlayerAltScale or {}
    local value=tonumber(scales[selected]) or 1
    local width=selected=="dialogue" and 800 or 760
    return math.min(math.max(.6,math.min(1.5,value)),(UIParent:GetWidth()-24)/width,
        (UIParent:GetHeight()-24)/(selected=="dialogue" and (800*505/2151) or 210))
end
function D.SetScale(value)
    if type(value)~="number" or value~=value then return end
    local selected=demo and style or V.PlayerStyle()
    if not demo then
        WowfCZ_DB.voicePlayerAltScale=WowfCZ_DB.voicePlayerAltScale or {}
        WowfCZ_DB.voicePlayerAltScale[selected]=math.max(.6,math.min(1.5,value))
    end
    if frame then frame:SetScale(D.GetScale(selected)) end
end
function D.Open(pin) Open(pin) end
function D.ReloadCaptions() if frame then shownInfo=nil; D.Refresh() end end
function D.Preview(selected) Open(true,selected,true) end
function D.Hide() if frame then frame:Hide(); frame.list:Hide() end; demo=false end
function D.IsShown() return frame and frame:IsShown() end
function D.Toggle() if D.IsShown() then D.Hide() else Open(true) end end
function D.Reset()
    if DB().voicePlayerAltPos then DB().voicePlayerAltPos[V.PlayerStyle()]=nil end
    if frame then Position() end
end
function D.Changed()
    if demo then D.Hide() end
    local now=V.now
    if now~=closedInfo then closedInfo=nil end
    if now and not now.greeting and now~=closedInfo and DB().voicePlayer~=false and not D.IsShown() then Open(false)
    elseif D.IsShown() then frame.syncing=true; D.Refresh(); frame.syncing=false end
end
