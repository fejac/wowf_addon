-- The QUEST_GREETING panel is separate from GossipFrame's ScrollBox. Translate
-- its pooled quest rows without replacing click handlers, IDs or selection APIs.
local _, ns = ...
local changed = setmetatable({}, {__mode="k"})
local function Paint(fs, original, translated)
    if not (fs and fs.GetText and fs.SetText and type(original)=="string") then return end
    local current, previous = fs:GetText(), changed[fs]
    if previous and current==previous.shown then current=previous.original end
    if type(current)~="string" or (issecretvalue and issecretvalue(current)) then return end
    if translated and (current==original or current==translated) then
        local path=fs.GetFont and fs:GetFont()
        local wanted=ns.UiFontPath and ns.UiFontPath()
        if not path or not wanted or path:lower()~=wanted:lower() then ns.UseCzechFont(fs,"ui") end
        if fs:GetText()~=translated then fs:SetText(translated) end
        changed[fs]={original=original,shown=translated}
    elseif previous then
        if fs:GetText()==previous.shown then fs:SetText(previous.original) end
        ns.RestoreFont(fs); changed[fs]=nil
    end
end

local function Refresh()
    local panel=QuestFrameGreetingPanel
    if not panel or not panel:IsShown() then return end
    local enabled=ns.IsEnabled()
    local english=GetGreetingText and GetGreetingText()
    local cz=enabled and ns.NpcTextCz() and ns.NpcTextTranslation(ns.GetNpcID(),english,true)
    Paint(GreetingText,english,cz and ns.ExpandVariables(cz))
    for _,entry in ipairs({{CurrentQuestsText,"Current Quests","Aktuální úkoly"},
        {AvailableQuestsText,"Available Quests","Dostupné úkoly"}}) do
        Paint(entry[1],entry[2],enabled and ns.QuestUICz() and entry[3])
    end
    if QuestFrameGoodbyeButton and QuestFrameGoodbyeButton.GetFontString then
        Paint(QuestFrameGoodbyeButton:GetFontString(),"Goodbye",enabled and ns.QuestUICz() and "Sbohem")
    end
    local function Row(button)
        if not button:IsShown() or not button.GetID then return end
        local index=button:GetID()
        local active=button.isActive==1 or button.isActive==true
        local id,title
        if active then
            id=GetActiveQuestID and GetActiveQuestID(index)
            title=GetActiveTitle and GetActiveTitle(index)
        else
            id=GetAvailableQuestInfo and select(5,GetAvailableQuestInfo(index))
            title=GetAvailableTitle and GetAvailableTitle(index)
        end
        local data=id and ns.GetTranslation(id)
        local translated=enabled and data and ns.QuestTitle(data)
        local fs=button.GetFontString and button:GetFontString() or button.Text
        Paint(fs,title,translated)
        if button.GetTextHeight and button.SetHeight then
            local icon=button.Icon and button.Icon.GetHeight and button.Icon:GetHeight() or 0
            local height=math.max(button:GetTextHeight()+2,icon)
            if button:GetHeight()~=height then button:SetHeight(height) end
        end
    end
    if panel.titleButtonPool then
        for button in panel.titleButtonPool:EnumerateActive() do Row(button) end
    else
        for i=1,(GetNumActiveQuests and GetNumActiveQuests() or 0)+(GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
            local button=_G["QuestTitleButton"..i]
            if button then Row(button) end
        end
    end
end
local frame=CreateFrame("Frame")
frame:SetScript("OnUpdate",ns.Safe("nabídka questů u NPC",Refresh))
