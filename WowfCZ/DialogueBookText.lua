-- DialogueUI book renderer adapter. Raw page caches and game APIs stay intact.
-- Only its formatted text records are changed, then its own layout recomputes
-- all offsets/page starts using the measured Czech heights. Images are retained.
local _, ns = ...
local T = {}
ns.DialogueBookText = T
local fonts = { p="DUIFont_Book_Paragraph", h1="DUIFont_Book_H1", h2="DUIFont_Book_H2",
    h3="DUIFont_Book_H3", title="DUIFont_Book_Title", smallprint="DUIFont_Book_10" }
local fields = { "text", "fontTag", "textHeight", "spacingAbove", "spacingBelow" }
local attached = setmetatable({}, { __mode="k" })
function T.IsUpdating(frame) return attached[frame] and attached[frame].updating or false end

local function Paragraphs(text)
    local out = {}
    text = ns.ExpandVariables(text):gsub("\r\n", "\n")
    text = text:gsub("<[Bb][Rr]%s*/?>", "\n")
        :gsub("</[Pp]>", "\n\n"):gsub("</[Hh][123]>", "\n\n")
        :gsub("<[^>]*>", ""):gsub("&nbsp;", " "):gsub("&lt;", "<")
        :gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&amp;", "&")
    for part in (text .. "\n\n"):gmatch("(.-)\n%s*\n") do
        part = part:match("^%s*(.-)%s*$")
        if part ~= "" then out[#out+1] = part end
    end
    return out
end

local function Font(obj, tag, czech)
    obj:SetFontObject(fonts[tag] or fonts.p)
    if czech then
        local _, size, flags = obj:GetFont()
        obj:SetFont(ns.FontPath(), size or 14, flags or "")
    end
end

function T.Attach(frame, source)
    if attached[frame] then return true end
    local scroll = frame.ScrollFrame
    if not (scroll and type(scroll.SetContent)=="function" and type(scroll.SetObjectData)=="function"
        and type(frame.RebuildContentFromCache)=="function" and frame.CreateFontString
        and frame.Header and frame.Header.Title and frame.Header.Title.GetWidth) then return false end
    local measure = frame:CreateFontString(nil, "ARTWORK")
    measure:Hide()
    local originalContent, originalObject = scroll.SetContent, scroll.SetObjectData
    local state = { updating=false }
    local saved = setmetatable({}, { __mode="k" })
    local rebuilding = false
    local headerObject = frame.Header.Title.GetFontObject and frame.Header.Title:GetFontObject()
    local headerFont = { frame.Header.Title:GetFont() }

    local function Height(data, czech)
        Font(measure, data.fontTag, czech)
        local _, size = measure:GetFont()
        measure:SetSpacing((size or 14)*.35)
        measure:SetSize(math.max(1,frame.Header.Title:GetWidth()),0)
        measure:SetText(data.text)
        return data.text == "" and 0 or measure:GetHeight()
    end

    local function Convert(content)
        local book, enabled, originalTitle = source()
        local pages, page = {}, 0
        local changed, translated = false, false
        for _, data in ipairs(content) do
            if data.isPageStart then page = page+1 end
            if type(data.text)=="string" then
                local p = math.max(1,page)
                pages[p] = pages[p] or {}
                pages[p][#pages[p]+1] = data
                if saved[data] then
                    for _, key in ipairs(fields) do data[key] = saved[data][key] end
                    saved[data] = nil
                    data.textHeight = Height(data,false)
                    changed = true
                end
            end
        end
        if enabled and book and type(book.p)=="table" then
            for number, records in pairs(pages) do
                local text = book.p[number]
                if type(text)=="string" and text~="" then
                    local parts = Paragraphs(text)
                    if parts[1] == book.t then table.remove(parts,1) end
                    for i, data in ipairs(records) do
                        local original = {}
                        for _, key in ipairs(fields) do original[key] = data[key] end
                        saved[data] = original
                        -- Keep the existing record count/indexes and image entries.
                        -- Surplus Czech paragraphs are merged into the last slot.
                        data.text = i==#records and table.concat(parts,"\n\n",i) or (parts[i] or "")
                        if data.text=="" then data.spacingAbove,data.spacingBelow=0,0 end
                        data.textHeight = Height(data,true)
                        changed, translated = true, true
                    end
                end
            end
        end
        if frame.Header.SetTitle and type(originalTitle)=="string" then
            frame.Header:SetTitle(translated and book.t and ns.ExpandVariables(book.t) or originalTitle or "")
            if translated then
                local _,size,flags=frame.Header.Title:GetFont()
                frame.Header.Title:SetFont(ns.FontPath(),size or 18,flags or "")
            elseif headerObject and frame.Header.Title.SetFontObject then
                frame.Header.Title:SetFontObject(headerObject)
            elseif headerFont[1] then
                frame.Header.Title:SetFont(unpack(headerFont))
            end
        end
        return changed
    end

    scroll.SetObjectData = function(self,obj,data,index,...)
        local result = originalObject(self,obj,data,index,...)
        if result and saved[data] and result.SetFont and result.GetFont then Font(result,data.fontTag,true) end
        return result
    end
    scroll.SetContent = function(self,content,...)
        if rebuilding then return originalContent(self,content,...) end
        state.updating = true
        local args = {...}
        local ok, result = pcall(function()
            local changed = type(content)=="table" and Convert(content)
            local value = originalContent(self,content,unpack(args))
            if changed then
                rebuilding = true
                frame:RebuildContentFromCache()
            end
            return value
        end)
        rebuilding, state.updating = false, false
        if not ok then error(result) end
        return result
    end
    attached[frame] = state
    return true
end
