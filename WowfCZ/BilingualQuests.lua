-- Volitelný druhý, samostatně posuvný list vedle deníku / okna úkolu.
local _, ns = ...
local B = { panels = {} }
ns.BilingualQuests = B
-- Panel patří UIParentu a k oknu je jen ukotvený (Gamepad.CreateOverlay): navigace ovladače
-- okna questu ani deníku ho nevidí, takže ho nemůže zašpinit (stejně jako panel Spoken_Places u mapy).
local function NewOverlay(kind, parent, template)
    if ns.Gamepad and ns.Gamepad.CreateOverlay then return ns.Gamepad.CreateOverlay(kind, nil, parent, template, 5) end
    return CreateFrame(kind, nil, parent, template)
end

function B.Enabled()
    return ns.IsEnabled() and WowfCZ_DB.questBilingual == true
end

-- Nevkládat chybějící překlad pod český nadpis jako anglický text.
function B.Text(data, english, kind, flipped)
    local fields = kind == "progress" and {{"Progress", "progress", "Průběh", "Progress"}}
        or kind == "reward" and {{"Reward", "reward", "Odevzdání", "Completion"}}
        or {{"Objective", "objective", "Cíle úkolu", "Quest Objectives"},
            {"Description", "description", "Popis", "Description"}}
    local sections, translated = {}, data.Title ~= nil and data.Title ~= ""
    for _, field in ipairs(fields) do
        local cz = data[field[1]]
        if cz and cz ~= "" then
            translated = true
            local text
            if flipped then text = english[field[2]] else text = ns.ExpandVariables(cz) end
            if text and text ~= "" then
                sections[#sections + 1] = { title = flipped and field[4] or field[3], text = text }
            end
        end
    end
    return { title = flipped and english.title or ns.ExpandVariables(data.Title or english.title or ""),
        language = flipped and "English · originál" or "Čeština · překlad", sections = sections }, translated
end

local function NewPanel(parent)
    local f = NewOverlay("Frame", parent, "BackdropTemplate")
    f:SetSize(320, 480)
    f:SetClampedToScreen(true)
    f:SetFrameLevel(parent:GetFrameLevel() + 5)
    -- QuestBG je atlas s průhlednou pravou/spodní částí, ne celoplošný papír.
    -- Neprůhledná barva vyplní panel i tam, kde má ozdobná textura alfa kanál.
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false, edgeSize = 16, insets = {left=4, right=4, top=4, bottom=4} })
    f:SetBackdropColor(0.90, 0.77, 0.52, 1)
    f:SetBackdropBorderColor(0.65, 0.5, 0.25, 1)
    local paper = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    paper:SetPoint("TOPLEFT", 4, -4)
    paper:SetPoint("BOTTOMRIGHT", -4, 4)
    paper:SetTexture("Interface\\Stationery\\StationeryTest1")
    paper:SetTexCoord(0.04, 0.96, 0.08, 0.92)
    paper:SetAlpha(0.3)
    local function Font(parentFrame, size)
        local text = parentFrame:CreateFontString(nil, "ARTWORK")
        text:SetFont(ns.FontPath(), size, "")
        text:SetTextColor(0.16, 0.1, 0.04)
        text:SetJustifyH("LEFT")
        text:SetWordWrap(true)
        return text
    end
    f.label = Font(f, 12)
    f.label:SetWidth(268)
    f.label:SetPoint("TOPLEFT", 18, -16)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.3, 0.18, 0.04, 0.35)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 16, -36)
    line:SetPoint("TOPRIGHT", -16, -36)
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -48)
    scroll:SetPoint("BOTTOMRIGHT", -34, 20)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(268, 1)
    scroll:SetScrollChild(content)
    f.scroll, f.content = scroll, content
    f.title = Font(content, 20)
    f.rows = {}
    for i = 1, 2 do f.rows[i] = { heading = Font(content, 16), text = Font(content, 14) } end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange() or 0,
            self:GetVerticalScroll() - delta * 36)))
    end)
    -- Výšku textu přepočítat i při změně měřítka nebo velikosti herního okna.
    function f:Layout()
        local width = self:GetWidth() - 52
        content:SetWidth(width)
        self.title:SetWidth(width)
        self.title:ClearAllPoints()
        self.title:SetPoint("TOPLEFT", 0, 0)
        local y = -(self.title:GetStringHeight() or 24) - 20
        for _, row in ipairs(self.rows) do
            if row.used then
                row.heading:SetWidth(width)
                row.heading:ClearAllPoints()
                row.heading:SetPoint("TOPLEFT", 0, y)
                y = y - (row.heading:GetStringHeight() or 18) - 8
                row.text:SetWidth(width)
                row.text:ClearAllPoints()
                row.text:SetPoint("TOPLEFT", 0, y)
                y = y - (row.text:GetStringHeight() or 16) - 24
            end
        end
        content:SetHeight(math.max(1, -y))
        scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), scroll:GetVerticalScrollRange() or 0))
    end
    f:SetScript("OnSizeChanged", function(self) if self.content then self:Layout() end end)
    -- Overlay je pod UIParent: nezmizí automaticky, když mapa skryje svého rodiče.
    -- QUEST_LOG_UPDATE navíc může přijít i se skrytým oknem.
    f:SetScript("OnUpdate", function(self)
        if not B.Enabled() or not parent:IsVisible() then B.Hide(parent) end
    end)
    f:Hide()
    return f
end

function B.Hide(parent)
    local panel = parent and B.panels[parent]
    if panel then panel:Hide(); panel.key = nil end
end

function B.Show(parent, data, english, kind, questID, flipped)
    if not parent then return end
    if not B.Enabled() or not data or not parent:IsVisible() then B.Hide(parent); return end
    local text, translated = B.Text(data, english or {}, kind, flipped)
    if not translated then B.Hide(parent); return end
    local panel = B.panels[parent]
    if not panel then panel = NewPanel(parent); B.panels[parent] = panel end
    panel:SetHeight(math.max(220, math.min(600, parent:GetHeight(), UIParent:GetHeight() - 40)))
    panel:ClearAllPoints()
    local scale = parent:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local room = UIParent:GetWidth() - (parent:GetRight() or 0) * scale
    if room >= (panel:GetWidth() + 8) * scale then
        panel:SetPoint("TOPLEFT", parent, "TOPRIGHT", 8, 0)
    else
        panel:SetPoint("TOPRIGHT", parent, "TOPLEFT", -8, 0)
    end
    panel.label:SetText(text.language)
    panel.title:SetText(text.title)
    for i, row in ipairs(panel.rows) do
        local section = text.sections[i]
        row.used = section ~= nil
        row.heading:SetText(section and section.title or "")
        row.text:SetText(section and section.text or "")
    end
    local key = tostring(questID) .. ":" .. tostring(kind) .. ":" .. tostring(flipped)
    if panel.key ~= key then panel.scroll:SetVerticalScroll(0); panel.key = key end
    panel:Layout()
    panel:Show()
end
