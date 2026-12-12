-- Release notices work with CurseForge installations and use WoW addon messages.
local addon, ns = ...
local prefix = "WOWFCZ_NOTICE1"
local chunkSize, maxChunks = 210, 22
local channels = { GUILD = true, PARTY = true, RAID = true }
local metadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local function ValidVersion(v)
    return type(v) == "string" and v:match("^%d%d%d%d%.%d%d%.%d%d%.%d%d%d%d$") ~= nil
end

local function Decode(version, hex)
    if not ValidVersion(version) or #hex > 4000 or #hex % 2 ~= 0 or hex:find("[^0-9a-f]") then return end
    local body = hex:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end)
    local declared, packs, message = body:match("^([^\n]+)\n([^\n]*)\n(.*)$")
    if declared ~= version or #message > 1600 or message:find("[|%z]") then return end
    local requirements = {}
    for entry in packs:gmatch("[^,]+") do
        local folder, minimum, required = entry:match("^(WowfCZ_Dabing_[2-6]):([%d.]+):([01])$")
        if not folder or not ValidVersion(minimum) or requirements[folder] then return end
        requirements[folder] = { version = minimum, required = required == "1" }
    end
    return body, {version = version, message = message, packs = requirements}
end

local window, localData, localVersion, latest, shownUpdate, QueuePopup
local function MissingPacks(notice)
    local lines = {}
    for i = 2, 6 do
        local folder = "WowfCZ_Dabing_" .. i
        local pack = notice.packs[folder]
        if pack then
            local ok, installed = pcall(metadata, folder, "Version")
            if not ok then installed = nil end
            if installed and (not ValidVersion(installed) or installed < pack.version) then
                lines[#lines + 1] = ("Aktualizuj Dabing %d (%s)."):format(i, pack.version)
            elseif not installed and pack.required then
                lines[#lines + 1] = ("Nainstaluj Dabing %d (%s)."):format(i, pack.version)
            end
        end
    end
    return table.concat(lines, "\n")
end

local PANEL_WIDTH, BODY_WIDTH = 636, 578
local HEADER_HEIGHT, FOOTER_HEIGHT, MAX_BODY = 158, 63, 392
local ART = "Interface\\AddOns\\WowfCZ\\Art\\Release\\citadel.tga"
local TITLE_FONT = "Interface\\AddOns\\WowfCZ\\Fonts\\FRIZQT__.ttf"
local GOLD = { .88, .69, .39 }
local IVORY = { .96, .92, .83 }
local INK = { .07, .09, .10 }

local function Color(parent, layer, r, g, b, a)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetColorTexture(r, g, b, a or 1)
    return texture
end

local function SetTextStyle(text, size, color, font)
    local path = font or (ns.UiFontPath and ns.UiFontPath()) or TITLE_FONT
    if not ns.TrySetFont or not ns.TrySetFont(text, path, size) then text:SetFont(TITLE_FONT, size) end
    text:SetTextColor(unpack(color))
end

local function Label(parent, size, color, font)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    SetTextStyle(text, size, color, font)
    text:SetJustifyH("LEFT")
    return text
end

local function Action(parent, title, width, primary)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 34)
    local border = Color(button, "BACKGROUND", .46, .36, .22)
    border:SetAllPoints(button)
    local fill = Color(button, "BORDER", unpack(primary and GOLD or { .10, .13, .14 }))
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    local highlight = Color(button, "HIGHLIGHT", 1, .87, .63, .14)
    highlight:SetAllPoints(button)
    local label = Label(button, 15, primary and INK or IVORY, TITLE_FONT)
    label:SetPoint("CENTER", 0, 1)
    button:SetFontString(label)
    button:SetText(title)
    button:SetPushedTextOffset(0, -1)
    return button
end

local function ShowLink(parent, url)
    local panel = parent.linkPanel
    if not panel then
        panel = CreateFrame("Frame", nil, parent)
        panel:SetSize(552, 110)
        panel:SetPoint("CENTER")
        panel:SetFrameLevel(parent:GetFrameLevel() + 10)
        panel:EnableMouse(true)
        local border = Color(panel, "BACKGROUND", .52, .40, .24)
        border:SetAllPoints(panel)
        local surface = Color(panel, "BORDER", .061, .084, .096)
        surface:SetPoint("TOPLEFT", 1, -1)
        surface:SetPoint("BOTTOMRIGHT", -1, 1)

        local hint = Label(panel, 15, IVORY)
        hint:SetPoint("TOPLEFT", 18, -15)
        hint:SetText("Zkopíruj odkaz klávesami Ctrl+C.")
        local input = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
        input:SetPoint("TOPLEFT", 23, -37)
        input:SetPoint("TOPRIGHT", -17, -37)
        input:SetHeight(24)
        input:SetAutoFocus(false)
        input:SetScript("OnEscapePressed", function() panel:Hide() end)
        input:SetScript("OnEnterPressed", function() panel:Hide() end)
        panel:SetScript("OnHide", function() input:ClearFocus() end)

        local close = Action(panel, "Hotovo", 90)
        close:SetPoint("BOTTOMRIGHT", -16, 10)
        close:SetHeight(30)
        close:SetScript("OnClick", function() panel:Hide() end)
        panel.input = input
        parent.linkPanel = panel
    end
    panel.input:SetText(url)
    panel:Show()
    panel.input:SetFocus()
    panel.input:HighlightText()
end

local function BuildWindow()
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:SetScript("OnHide", function()
        if f.linkPanel then f.linkPanel:Hide() end
        QueuePopup()
    end)

    local border = Color(f, "BACKGROUND", .45, .35, .22)
    border:SetAllPoints(f)
    local surface = Color(f, "BORDER", .061, .084, .096)
    surface:SetPoint("TOPLEFT", 2, -2)
    surface:SetPoint("BOTTOMRIGHT", -2, 2)
    local hero = f:CreateTexture(nil, "ARTWORK")
    hero:SetPoint("TOPLEFT", 2, -2)
    hero:SetPoint("TOPRIGHT", -2, -2)
    hero:SetHeight(HEADER_HEIGHT - 2)
    hero:SetTexture(ART)
    local rule = Color(f, "OVERLAY", .69, .50, .26)
    rule:SetPoint("TOPLEFT", 2, -HEADER_HEIGHT)
    rule:SetPoint("TOPRIGHT", -2, -HEADER_HEIGHT)
    rule:SetHeight(1)

    f.titleText = Label(f, 29, IVORY, TITLE_FONT)
    f.titleText:SetPoint("TOPLEFT", 27, -44)
    f.titleText:SetWidth(325)
    f.titleText:SetJustifyV("TOP")
    f.titleText:SetSpacing(2)
    f.titleText:SetShadowOffset(0, -2)
    f.versionText = Label(f, 13, GOLD, TITLE_FONT)
    f.versionText:SetPoint("TOPLEFT", f.titleText, "BOTTOMLEFT", 1, -10)
    f.versionText:SetShadowOffset(0, -1)

    local footer = Color(f, "ARTWORK", .39, .31, .20)
    footer:SetPoint("BOTTOMLEFT", 24, FOOTER_HEIGHT)
    footer:SetPoint("BOTTOMRIGHT", -24, FOOTER_HEIGHT)
    footer:SetHeight(1)
    local close = Action(f, "Zavřít", 112, true)
    close:SetPoint("BOTTOMRIGHT", -24, 15)
    close:SetScript("OnClick", function() f:Hide() end)
    f.dismiss = Action(f, "Pro tuto verzi už nezobrazovat", 243)
    f.dismiss:SetPoint("RIGHT", close, "LEFT", -12, 0)
    f.dismiss:SetScript("OnClick", function()
        if f.version then
            local old = WowfCZ_DB.releaseNoticeDismissed
            if not ValidVersion(old) or old < f.version then WowfCZ_DB.releaseNoticeDismissed = f.version end
        end
        f:Hide()
    end)

    f.scroll = CreateFrame("ScrollFrame", nil, f)
    f.scroll:SetPoint("TOPLEFT", 24, -HEADER_HEIGHT - 17)
    f.scroll:SetWidth(BODY_WIDTH)
    f.scroll:EnableMouseWheel(true)
    f.child = CreateFrame("Frame", nil, f.scroll)
    f.child:SetSize(BODY_WIDTH, 1)
    f.scroll:SetScrollChild(f.child)
    f.rows = {}

    local slider = CreateFrame("Slider", nil, f)
    slider:SetOrientation("VERTICAL")
    slider:EnableMouse(true)
    slider:SetPoint("TOP", f.scroll, "TOPRIGHT", 12, 0)
    slider:SetPoint("BOTTOM", f.scroll, "BOTTOMRIGHT", 12, 0)
    slider:SetWidth(12)
    slider:SetValueStep(1)
    local track = Color(slider, "BACKGROUND", .20, .19, .16)
    track:SetPoint("TOP")
    track:SetPoint("BOTTOM")
    track:SetWidth(2)
    slider:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(4, 32)
    thumb:SetVertexColor(unpack(GOLD))
    slider:SetScript("OnValueChanged", function(_, value) f.scroll:SetVerticalScroll(value) end)
    f.scroll:SetScript("OnMouseWheel", function(_, delta)
        local _, max = slider:GetMinMaxValues()
        slider:SetValue(math.max(0, math.min(max, slider:GetValue() - delta * 36)))
    end)
    f.slider = slider
    return f
end

local function Blocks(message)
    local blocks = {}
    local current
    for line in (message .. "\n"):gmatch("(.-)\n") do
        local bullet = line:match("^%s*•%s+(.+)$") or line:match("^%s*[-*]%s+(.+)$")
        local label, url = line:match("^%s*%[([^%]]+)%]%((https://[^%s%)]+)%)%s*$")
        if line:match("^%s*$") then
            current = nil
        elseif url then
            blocks[#blocks + 1] = { text = label, url = url }
            current = nil
        elseif bullet or not current then
            current = { text = bullet or line, bullet = bullet ~= nil }
            blocks[#blocks + 1] = current
        else
            current.text = current.text .. "\n" .. line
        end
    end
    for index = 2, #blocks - 1 do
        local block = blocks[index]
        -- A short standalone line introducing a list is a section title.
        block.section = not block.bullet and not block.url and blocks[index + 1].bullet
            and #block.text <= 72 and not block.text:find("\n", 1, true) and not block.text:match("[.!?]%s*$")
    end
    return blocks
end

local function CreateRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetWidth(BODY_WIDTH)
    row.fill = Color(row, "BACKGROUND", .15, .127, .085)
    row.fill:SetAllPoints(row)
    row.accent = Color(row, "BORDER", unpack(GOLD))
    row.accent:SetPoint("TOPLEFT")
    row.accent:SetPoint("BOTTOMLEFT")
    row.accent:SetWidth(2)
    row.marker = Color(row, "ARTWORK", unpack(GOLD))
    row.marker:SetSize(4, 4)
    row.marker:SetPoint("TOPLEFT", 6, -16)
    row.rule = Color(row, "BORDER", .21, .24, .23)
    row.rule:SetPoint("BOTTOMLEFT", 20, 0)
    row.rule:SetPoint("BOTTOMRIGHT")
    row.rule:SetHeight(1)
    row.text = Label(row, 16, IVORY)
    row.text:SetSpacing(4)
    row.text:SetWordWrap(true)
    return row
end

local function SetRowLink(f, row, block)
    if not block.url then
        if row.link then row.link:Hide() end
        return
    end
    if not row.link then
        local link = Action(row, "", 240)
        link:SetPoint("LEFT")
        link:SetScript("OnClick", function(self) ShowLink(f, self.url) end)
        row.link = link
    end
    row.link.url = block.url
    row.link:SetText(block.text)
    local width = math.ceil(row.link:GetFontString():GetStringWidth()) + 36
    row.link:SetWidth(math.min(BODY_WIDTH, math.max(180, width)))
    row.link:Show()
end

local function SetMessage(f, message)
    local height, blocks = 0, Blocks(message)
    for index, block in ipairs(blocks) do
        local row = f.rows[index] or CreateRow(f.child)
        f.rows[index] = row
        local lead = index == 1 and not block.bullet and not block.url
        local section = block.section
        local nextBlock = blocks[index + 1]
        local left = section and 0 or lead and 16 or 20
        local padding = section and 9 or lead and 12 or 8
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -height)
        row.text:ClearAllPoints()
        row.text:SetPoint("TOPLEFT", row, "TOPLEFT", left, -padding)
        row.text:SetWidth(BODY_WIDTH - left - 12)
        SetTextStyle(row.text, section and 19 or 16, section and GOLD or IVORY, section and TITLE_FONT or nil)
        row.text:SetText(block.text)
        row.text:SetShown(not block.url)
        SetRowLink(f, row, block)
        row.fill:SetShown(lead)
        row.accent:SetShown(lead)
        row.marker:SetShown(block.bullet)
        row.rule:SetShown(not block.url and not lead and not section and nextBlock ~= nil and not nextBlock.section)
        row:Show()
        local rowHeight = block.url and 44 or math.ceil(row.text:GetStringHeight()) + padding * 2
        row:SetHeight(rowHeight)
        height = height + rowHeight + ((lead and nextBlock or nextBlock and nextBlock.section) and 6 or 0)
    end
    for index = #blocks + 1, #f.rows do f.rows[index]:Hide() end

    local fixedHeight = HEADER_HEIGHT + FOOTER_HEIGHT + 34
    local availableHeight = UIParent:GetHeight() - 24
    local scale = math.min(1, (UIParent:GetWidth() - 24) / PANEL_WIDTH, availableHeight / (fixedHeight + 160))
    local viewportHeight = math.min(MAX_BODY, math.max(48, height), math.floor(availableHeight / scale) - fixedHeight)
    f:SetScale(scale)
    f:SetSize(PANEL_WIDTH, fixedHeight + viewportHeight)
    f.child:SetHeight(math.max(1, height))
    f.scroll:SetHeight(viewportHeight)
    f.slider:SetMinMaxValues(0, math.max(0, height - viewportHeight))
    f.slider:SetValue(0)
    f.slider:SetShown(height > viewportHeight)
    f.scroll:SetVerticalScroll(0)
end

local function Open(title, message, version)
    window = window or BuildWindow()
    if window.linkPanel then window.linkPanel:Hide() end
    window.version = version
    window.titleText:SetText(title)
    window.versionText:SetText("Verze " .. (version or localVersion))
    SetMessage(window, message)
    window.dismiss:SetShown(version ~= nil)
    window:Show()
end

local function UpdateText(notice)
    local packs = MissingPacks(notice)
    local text = "Aktualizace je dostupná na CurseForge."
    if packs ~= "" then text = text .. "\n\n• " .. packs:gsub("\n", "\n• ") end
    if notice.message ~= "" then text = text .. "\n\n" .. notice.message end
    return text
end

local popupQueued
local function MarkNewsSeen()
    local seen = WowfCZ_DB.releaseNewsSeen
    if not ValidVersion(seen) or seen < localVersion then WowfCZ_DB.releaseNewsSeen = localVersion end
end

-- Nová instalace (průvodce ještě nikdy nedokončený a žádné novinky dosud neviděné): novinky k verzi, kterou si
-- hráč právě nainstaloval, mu nic neřeknou. Jen se označí jako přečtené, další aktualizace už je ukáže.
local function FreshInstall()
    return WowfCZ_DB.onboardingVersion == nil and WowfCZ_DB.releaseNewsSeen == nil
end

-- Co čeká na ukázání: novinky této verze, nová verze od ostatních hráčů
local function Pending()
    if not localData then return false, false end
    local seen = WowfCZ_DB.releaseNewsSeen
    local news = localData.news ~= "" and not FreshInstall() and (not ValidVersion(seen) or seen < localVersion)
    local dismissed = WowfCZ_DB.releaseNoticeDismissed
    local update = latest and latest.version ~= shownUpdate
        and (not ValidVersion(dismissed) or latest.version > dismissed)
    return news and true or false, update and true or false
end

-- Pro WowfCZ.StartupBusy (Onboarding.lua): okno je otevřené, nebo se po přihlášení chystá - Kronika počká
function ns.ReleaseNoticeWaiting()
    if window and window:IsShown() then return true end
    if not popupQueued then return false end
    local news, update = Pending()
    return news or update
end

local function ShowPending()
    popupQueued = nil
    if window and window:IsShown() then return end
    if localData and FreshInstall() then MarkNewsSeen() end
    local news, update = Pending()
    if not news and not update then return end
    -- průvodce má přednost: novinky počkají, než se otevře a zavře (i na dotaz na /reload po uložení)
    local guide = WowfCZOnboarding and WowfCZOnboarding.Waiting and WowfCZOnboarding.Waiting()
    if (InCombatLockdown and InCombatLockdown()) or guide then
        popupQueued = true
        C_Timer.After(3, ShowPending)
        return
    end
    if news then
        Open("Novinky ve WoWF.cz", localData.news)
        MarkNewsSeen()
    else
        Open("Je dostupná nová verze WoWF.cz", UpdateText(latest), latest.version)
        shownUpdate = latest.version
    end
end

QueuePopup = function()
    if not popupQueued then popupQueued = true; C_Timer.After(8, ShowPending) end
end

local function Send(channel, text)
    if not C_ChatInfo.SendAddonMessage then return end
    if C_ChatInfo.AreOutgoingAddonChatMessagesRestricted and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted() then return end
    pcall(C_ChatInfo.SendAddonMessage, prefix, text, channel)
end

local lastQuery, lastSent, pendingReply = {}, {}, {}
local function Query(channel)
    local now = GetTime()
    if lastQuery[channel] and now - lastQuery[channel] < 30 then return end
    lastQuery[channel] = now
    Send(channel, "Q" .. localVersion)
end

local function QueryPeers()
    if IsInGuild() then Query("GUILD") end
    if IsInRaid() then Query("RAID")
    elseif IsInGroup() then Query("PARTY") end
end

local function Reply(channel)
    if localData.signature == "" then return end
    local now = GetTime()
    if pendingReply[channel] or (lastSent[channel] and now - lastSent[channel] < 30) then return end
    lastSent[channel] = now
    local ticket = {}
    pendingReply[channel] = ticket
    -- Guilds normally have many peers on the same version. Let the first
    -- responder send the announcement while the others cancel their reply.
    C_Timer.After(.5 + math.random() * 4, function()
        if pendingReply[channel] ~= ticket then return end
        pendingReply[channel] = nil
        local wire = localData.signature .. localData.payload
        local count = math.ceil(#wire / chunkSize)
        for i = 1, count do
            local message = ("D%s:%d:%d:%s"):format(localVersion, i, count,
                wire:sub((i - 1) * chunkSize + 1, i * chunkSize))
            if i == 1 then Send(channel, message)
            else C_Timer.After((i - 1) * .55, function() Send(channel, message) end) end
        end
    end)
end

local transfers = {}
local verifying, lastVerification
local function Verify(version, wire)
    local now = GetTime()
    if verifying or (lastVerification and now - lastVerification < 3) then return end
    local signature, hex = wire:sub(1,512), wire:sub(513)
    local body, notice = Decode(version, hex)
    if not body then return end
    lastVerification = now
    verifying = coroutine.create(function()
        if ns.VerifyReleaseSignature(body, signature, localData.modulus, coroutine.yield)
            and (not latest or version > latest.version) then
            latest = notice
            QueuePopup()
        end
    end)
    local function Step()
        local ok = coroutine.resume(verifying)
        if ok and coroutine.status(verifying) ~= "dead" then C_Timer.After(0, Step)
        else verifying = nil end
    end
    C_Timer.After(0, Step)
end

local function Receive(_, _, tag, message, channel, sender)
    if (issecretvalue and (issecretvalue(tag) or issecretvalue(message) or issecretvalue(channel) or issecretvalue(sender)))
        or tag ~= prefix or not channels[channel] or type(sender) ~= "string"
        or type(message) ~= "string" or #message > 250 then return end
    if message:sub(1,1) == "Q" then
        local version = message:sub(2)
        if ValidVersion(version) then
            if version < localVersion then Reply(channel)
            elseif version > localVersion then Query(channel) end
        end
        return
    end
    local version, index, count, chunk = message:match("^D([%d.]+):(%d+):(%d+):([0-9a-f]+)$")
    if not ValidVersion(version) then return end
    index, count = tonumber(index), tonumber(count)
    if index < 1 or index > count or count > maxChunks or #chunk > chunkSize
        or (index < count and #chunk ~= chunkSize) then return end
    if index == 1 and version == localVersion then pendingReply[channel] = nil end
    if version <= localVersion or (latest and version <= latest.version) then return end
    local now = GetTime()
    local active = 0
    for peer, transfer in pairs(transfers) do
        if transfer.expires < now then transfers[peer] = nil else active = active + 1 end
    end
    local t = transfers[sender]
    if not t then
        if active >= 8 or index ~= 1 then return end
        t = {version = version, count = count, chunks = {}, received = 0, expires = now + 20}
        transfers[sender] = t
    end
    if t.version ~= version or t.count ~= count or t.chunks[index] then return end
    t.chunks[index], t.received = chunk, t.received + 1
    if t.received == count then
        transfers[sender] = nil
        Verify(version, table.concat(t.chunks))
    end
end

ns.slash.novinky = function()
    if latest then Open("Je dostupná nová verze WoWF.cz", UpdateText(latest), latest.version)
    elseif localData and localData.news ~= "" then
        Open("Novinky ve WoWF.cz", localData.news)
        MarkNewsSeen()
    else ns.Print("Pro tuto verzi nejsou uložené novinky.") end
end

table.insert(ns.loginHooks, {"oznámení vydání", function()
    localData = ns.ReleaseNoticeData
    localVersion = metadata and metadata(addon, "Version")
    if not localData or not ValidVersion(localVersion) or localData.version ~= localVersion then localData = nil; return end
    QueuePopup()
    if not (ns.VerifyReleaseSignature and C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) then return end
    C_ChatInfo.RegisterAddonMessagePrefix(prefix)
    local events = CreateFrame("Frame")
    events:RegisterEvent("CHAT_MSG_ADDON")
    events:RegisterEvent("GROUP_ROSTER_UPDATE")
    events:RegisterEvent("PLAYER_GUILD_UPDATE")
    events:SetScript("OnEvent", function(self, event, ...)
        if event == "CHAT_MSG_ADDON" then Receive(self, event, ...) else QueryPeers() end
    end)
    C_Timer.After(12 + math.random() * 4, QueryPeers)
    if C_Timer.NewTicker then C_Timer.NewTicker(120 + math.random() * 20, QueryPeers) end
end})
