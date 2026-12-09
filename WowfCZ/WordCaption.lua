-- Čtení skutečných časů slov z balíčku. Chybějící časování se neodhaduje z délky MP3.
local _, ns = ...
local C = {}
ns.WordCaption = C
-- Balíčky ukládají časování jako jeden řetězec na nahrávku: "slovo\31začátek\31konec\30…" (setiny sekundy).
-- Tabulky slov se postaví až při přehrání - při přihlášení by jich bylo přes milion. Starší balíčky mají
-- rovnou tabulku { {slovo, začátek, konec}, … }, ta projde beze změny.
function C.Decode(words)
    if type(words)~="string" then return words end
    local out={}
    for word,start,finish in words:gmatch("([^\30]*)\31(%d+)\31(%d+)") do
        out[#out+1]={word,tonumber(start)/100,tonumber(finish)/100}
    end
    return out
end
function C.New(parent, fontPath, size)
    local self = { parent=parent, pool={}, pages={}, words={} }
    local emphasis=parent:CreateFontString(nil,"OVERLAY")
    emphasis:SetFont(fontPath,size,""); emphasis:SetWordWrap(false)
    emphasis:SetJustifyH("LEFT"); emphasis:SetAlpha(.85); emphasis:Hide()
    self.emphasis=emphasis
    local highlight=parent:CreateTexture(nil,"ARTWORK")
    highlight:Hide()
    self.highlight=highlight
    local measure = parent:CreateFontString(nil,"ARTWORK")
    measure:SetFont(fontPath,size,""); measure:SetWordWrap(false); measure:Hide()
    function self:SetFont(path, pixels)
        fontPath,size=path,pixels
        measure:SetFont(fontPath,size,"")
        emphasis:SetFont(fontPath,size,"")
        for _,text in ipairs(self.pool) do text:SetFont(fontPath,size,"") end
    end
    function self:Clear()
        emphasis:Hide()
        highlight:Hide()
        for _, text in ipairs(self.pool) do text:Hide() end
        self.page,self.active=nil,nil
    end
    function self:Set(words,width,lines,normal,accent,options)
        self:Clear(); self.words={}; self.pages={}; self.normal=normal; self.accent=accent
        self.options=options or {}
        -- A solid marker stays visible on parchment and on dark subtitles.
        highlight:SetColorTexture(accent[1],accent[2],accent[3],1)
        local lightAccent=.2126*accent[1]+.7152*accent[2]+.0722*accent[3]>.5
        self.activeColor=self.options.activeColor or (lightAccent and {.12,.06,.02} or {1,.97,.88})
        emphasis:SetShadowColor(0,0,0,0)
        emphasis:SetShadowOffset(0,0)
        words=C.Decode(words)
        if type(words)~="table" or #words==0 then return false end
        local previous=0
        for _, word in ipairs(words) do
            if type(word)~="table" or type(word[1])~="string" or type(word[2])~="number" or type(word[3])~="number"
                or word[2]~=word[2] or word[3]~=word[3] or word[2]<previous or word[3]<word[2]
                or word[3]>100000 then return false end
            previous=word[2]
        end
        self.words=words
        local page,x,line={},0,0
        self.pages[1]=page
        for i,word in ipairs(words) do
            measure:SetText(word[1].." ")
            local length=measure:GetStringWidth()
            if x>0 and x+length>width then x=0; line=line+1 end
            if line>=lines then page={}; self.pages[#self.pages+1]=page; line=0 end
            page[#page+1]={index=i,text=word[1],x=x,y=-line*(size+5),width=length}
            x=x+length
        end
        if self.options.center then
            measure:SetText(" "); local space=measure:GetStringWidth()
            for _,entries in ipairs(self.pages) do
                local right={}
                for _,entry in ipairs(entries) do right[entry.y]=entry.x+entry.width end
                for _,entry in ipairs(entries) do entry.x=entry.x+math.max(0,(width-right[entry.y]+space)/2) end
            end
        end
        self:Update(0)
        return true
    end
    function self:Update(seconds, clear)
        local low,high,index=1,#self.words,1
        while low<=high do
            local middle=math.floor((low+high)/2)
            if self.words[middle][2]<=seconds then index=middle; low=middle+1 else high=middle-1 end
        end
        local word=self.words[index]
        -- Krátkou mezeru časování překlenout předchozím slovem, ať marker nebliká.
        -- Pauzy mezi větami i konec nahrávky zůstávají bez zvýraznění.
        local nextWord=self.words[index+1]
        local finish=word and word[3]
        if word and nextWord and nextWord[2]-word[3]<=.12 then finish=math.max(finish,nextWord[2]) end
        local active=not clear and word and seconds>=word[2] and seconds<finish and index or nil
        local pageNumber=1
        for i,page in ipairs(self.pages) do
            if page[1].index<=index then pageNumber=i else break end
        end
        if self.page==pageNumber and self.active==active then return end
        self.page,self.active=pageNumber,active
        emphasis:Hide()
        highlight:Hide()
        local page=self.pages[pageNumber] or {}
        for i,entry in ipairs(page) do
            local text=self.pool[i]
            if not text then
                text=self.parent:CreateFontString(nil,"OVERLAY"); text:SetFont(fontPath,size,"")
                text:SetJustifyH("LEFT"); text:SetWordWrap(false); self.pool[i]=text
            end
            text:ClearAllPoints(); text:SetPoint("TOPLEFT",entry.x,entry.y)
            text:SetText(entry.text)
            -- Keep glyphs at their measured size so the marker never reflows text.
            text:SetFont(fontPath,size,"")
            text:SetShadowColor(0,0,0,self.options.shadow and .9 or 0)
            text:SetShadowOffset(self.options.shadow and 1 or 0,self.options.shadow and -1 or 0)
            if entry.index==active then
                -- activeColor bez podkladu: slovo jen změní barvu a stín zůstane jako u ostatních.
                if not self.options.activeColor then
                    highlight:ClearAllPoints(); highlight:SetPoint("TOPLEFT",entry.x-2,entry.y+1)
                    highlight:SetSize(text:GetStringWidth()+4,size+3); highlight:Show()
                    text:SetShadowColor(0,0,0,0)
                end
                emphasis:ClearAllPoints(); emphasis:SetPoint("TOPLEFT",entry.x+.6,entry.y)
                emphasis:SetText(entry.text); emphasis:SetTextColor(unpack(self.activeColor)); emphasis:Show()
            end
            text:SetTextColor(unpack(entry.index==active and self.activeColor or self.normal)); text:Show()
        end
        for i=#page+1,#self.pool do self.pool[i]:Hide() end
    end
    return self
end
