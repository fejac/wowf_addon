-- Journal book layout, traced in native 1536x1024 reference coordinates.
-- A uniform UI scale preserves the book's aspect ratio and all joins.
local K = WowfCZKronika
local Journal = K.Journal
local B = { closed = {}, rows = {}, nodes = {}, sections = {}, status = "all", query = "", legendCategory = "topic" }
K.Book = B
local ART = "Interface\\AddOns\\WowfCZ_Kronika\\Art\\Skin\\book_"
local FONT = K.FrizQuadrataCZ
local INK, RED, META, GOLD = { .13,.085,.035 }, { .26,.045,.018 }, { .30,.23,.14 }, { 1,.83,.36 }
local TAB_WIDTH, TAB_STEP = 106, 113
local LEGEND_CATEGORIES = { {"npc","Postavy",83,86}, {"item","Předměty",172,98},
    {"place","Místa",273,63}, {"topic","Příběhy světa",339,126} }
-- Prázdná kategorie: jak se do ní co dostane
local LEGEND_EMPTY = {
    npc = "Zatím tu nemáš žádné postavy. Zapíší se sem, až potkáš někoho, o kom kronika vypráví.",
    item = "Zatím tu nemáš žádné předměty. Zapíší se sem, až získáš předmět, o kterém kronika ví.",
    place = "Zatím tu nemáš žádná místa. Zapíší se sem, až uslyšíš úvod podoblasti nebo dungeonu.",
    topic = "Zatím tu nemáš žádné příběhy světa. Odkrývají se v úkolech, rozhovorech a na místech, kam se vydáš.",
}
local ROMAN = { "I.", "II.", "III.", "IV.", "V.", "VI." }

local function Text(parent, size, color, width)
    local t = parent:CreateFontString(nil, "OVERLAY")
    t:SetFont(FONT, size, "")
    t:SetTextColor(unpack(color or INK))
    t:SetJustifyH("LEFT"); t:SetJustifyV("TOP")
    if width then t:SetWidth(width) end
    return t
end

local function Fit(t,size,width)
    t:SetWidth(0); t:SetFont(FONT,size,"")
    local measured=t:GetStringWidth() or 0
    if measured>width then size=math.max(15,math.floor(size*width/measured)) end
    t:SetFont(FONT,size,""); t:SetWidth(width)
    t:SetWordWrap(false)
end

local function Place(obj, x, y, w, h)
    obj:SetPoint("TOPLEFT", x, -y)
    if w and h then obj:SetSize(w,h) end
    return obj
end

local function Texture(parent, name, x, y, w, h, layer)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetTexture(ART .. name .. ".tga")
    Place(t,x,y,w,h)
    return t
end

local function Button(parent, label, x,y,w,h, click, material)
    local b = Place(CreateFrame("Button",nil,parent), x,y,w,h)
    local bg = Texture(b,material or "button",0,0,w,h,"BACKGROUND")
    b.background=bg
    local t = Text(b,18,GOLD,w-16)
    t:SetPoint("CENTER"); t:SetJustifyH("CENTER"); t:SetJustifyV("MIDDLE")
    t:SetText(label); b.label = t
    b:SetScript("OnClick",click)
    b:SetScript("OnEnter",function() bg:SetVertexColor(1.2,1.2,1.2) end)
    b:SetScript("OnLeave",function() bg:SetVertexColor(1,1,1) end)
    return b
end

local function Expand(text)
    return K.ExpandText(text) or ""
end

local function Closed(key) return B.closed[key] ~= false end
local function LegendGroupKey(state) return "legend-"..state.."-"..B.legendCategory end

local function OpenChapter(id)
    for key in pairs(B.closed) do
        if key:match('^c') then B.closed[key]=true end
    end
    B.closed['c'..id]=false
end

-- Harmonika: rozbalená je vždy jen jedna oblast (hledání a filtr si otevírají všechny shody samy).
local function OpenZone(zone)
    for key in pairs(B.closed) do
        if key:match('^z') then B.closed[key]=true end
    end
    B.closed['z'..zone]=false
end

local function QuietHover(button)
    button.background:SetAlpha(.14)
    button.label:SetTextColor(unpack(META))
    button:SetScript('OnEnter',function(self)
        self.background:SetAlpha(.48); self.label:SetTextColor(unpack(RED))
    end)
    button:SetScript('OnLeave',function(self)
        self.background:SetAlpha(.14); self.label:SetTextColor(unpack(META))
    end)
end

local function ActiveTab()
    return B.panel or B.svatky and "holidays" or B.dejiny and "history" or B.legends and "legends" or B.library and "books"
        or "stories"
end

local function HolidayEntries(query)
    return K.HolidayEntries and K.HolidayEntries(query) or {}
end

local function BookmarkState(button,hover)
    local active=button.section==ActiveTab()
    button:ClearAllPoints()
    -- Záložky visí ze spodní hrany desek: kniha končí na 1024, okno modulu může mít rám kratší (spec.bottom).
    local edge=B.panel and B.panelBottom or 1024
    local top,height=active and edge-17 or edge-10,active and 82 or 68
    Place(button,button.tabX,top,TAB_WIDTH,height)
    -- Hide the insertion under the book cover; only the hanging cloth is visible.
    local hidden=edge-1-top
    button.background:ClearAllPoints()
    button.background:SetPoint("TOPLEFT",0,-hidden)
    button.background:SetPoint("BOTTOMRIGHT",0,0)
    button.background:SetTexCoord(0,1,hidden/height,1)
    local brightness=hover and 1.15 or active and 1 or .67
    button.background:SetVertexColor(brightness,brightness,brightness)
    button.background:SetAlpha(1)
    button.label:SetTextColor(unpack((active or hover) and GOLD or {.77,.65,.43}))
end

local function KnownQuests(cid)
    local known, firstPending = {}, true
    for _,q in ipairs((K.Chapter(cid) or {})[4] or {}) do
        local done=K.DoneShown(q)
        local logged=K.QuestInLog(q)
        local demo=K.Opt('testMode') and firstPending and K.ChapterStarted(cid)
        if done or logged or demo then known[#known+1]=q end
        if not done then firstPending=false end
    end
    return known
end

local function KnownQuest(id)
    for _,q in ipairs(KnownQuests(K.ChapterOf(id))) do if q==id then return true end end
    return false
end

local function StoryGroups(query, status)
    return K.FilterEntries(K.Entries(status == "deferred"), query, status)
end

local function QuestTitle(id)
    local title=K.Title(id)
    if not title then return 'Příběh' end
    local count,part=0,nil
    for _,q in ipairs(KnownQuests(K.ChapterOf(id))) do
        if K.Title(q)==title then
            count=count+1
            if q==id then part=count end
        end
    end
    if count>1 and part then return title..' ('..part..'. část)' end
    return title
end

local function ChapterTitle(id)
    local chapter=K.Chapter(id)
    local count,part=0,nil
    for otherID,other in pairs((WowfCZ_KronikaData or {}).chapters or {}) do
        if other[6]==chapter[6] and other[1]==chapter[1] and #KnownQuests(otherID)>0 then
            count=count+1
            if otherID<=id then part=(part or 0)+1 end
        end
    end
    return chapter[1]..(count>1 and part and (" ("..part..")") or "")
end

local function Scroll(parent,x,y,w,h)
    local s = Place(CreateFrame("ScrollFrame",nil,parent),x,y,w,h)
    local child = CreateFrame("Frame",nil,s)
    child:SetSize(w,1); s:SetScrollChild(child)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel",function(self,delta)
        self:SetVerticalScroll(math.max(0,math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll()-delta*49)))
    end)
    return s,child
end

local function Row(parent, index)
    local r = Place(CreateFrame("Button",nil,parent),0,(index-1)*49,408,49)
    r.selected = Texture(r,"selected",0,0,408,49,"BACKGROUND")
    r.bookmark = Texture(r,"bookmark",-24,-2,26,60)
    r.icon = Texture(r,"quest",8,8,30,32)
    r.label = Text(r,20,INK,300); r.label:SetPoint("LEFT",49,0)
    r.count = Text(r,17,META,54); r.count:SetPoint("RIGHT",-34,0); r.count:SetJustifyH("RIGHT")
    r.complete = Texture(r,"done",0,0,28,28)
    r.complete:ClearAllPoints(); r.complete:SetPoint("RIGHT",-35,0)
    r.arrow = Texture(r,"arrow_right",0,0,18,20)
    r.arrow:ClearAllPoints(); r.arrow:SetPoint("RIGHT",-7,0)
    r.toggle=CreateFrame("Button",nil,r)
    r.toggle:SetSize(30,34); r.toggle:SetPoint("RIGHT",-2,0)
    r.unread=Text(r,23,RED,18)
    r.unread:SetFont(FONT,23,""); r.unread:SetText('!'); r.unread:SetJustifyH('CENTER')
    r.unread:SetPoint('RIGHT',-65,0); r.unread:Hide()
    r.rule = r:CreateTexture(nil,"BACKGROUND")
    r.rule:SetColorTexture(.38,.24,.08,.36); r.rule:SetHeight(1)
    r.rule:SetPoint("BOTTOMLEFT"); r.rule:SetPoint("BOTTOMRIGHT")
    r.zoneMeta = Text(r,15,META,250); r.zoneMeta:SetPoint("TOPLEFT",64,-33)
    r.zoneMeta:SetFont(FONT,15,""); r.zoneMeta:SetAlpha(.8)
    return r
end

function B.FillList()
    local f = B.frame
    if not f then return end
    f.search.hint:SetText(B.svatky and "Hledat svátek…" or B.dejiny and "Hledat v dějinách…" or B.legends and "Hledat v kategorii…"
        or B.library and "Hledat v knihách…" or "Hledat v příbězích…")
    local special=B.library or B.legends or B.dejiny or B.svatky
    local groups = special and {} or StoryGroups(B.query,B.status)
    local records = {}
    if B.library then
        local library=WowfCZBooks
        for key,book in pairs(library and library.Entries() or {}) do
            local title=library.Title(book)
            if B.query=="" or title:lower():find(B.query:lower(),1,true) then
                records[#records+1]={book=key,label=title}
            end
        end
        table.sort(records,function(a,b) return a.label<b.label end)
    elseif B.svatky then
        -- probíhající svátky nahoře, pak podle toho, který začne nejdřív
        for _,h in ipairs(HolidayEntries(B.query)) do
            records[#records+1]={holiday=h.id,label=h.title,active=h.active,
                unread=K.HolidayUnread and K.HolidayUnread(h.id) or false,when=K.HolidayShort(h.status)}
        end
    elseif B.dejiny then
        -- kapitoly Dějin Azerothu po pořadí, neodkryté bez názvu
        for _,h in ipairs(K.HistoryEntries()) do
            if h.open and (B.query=="" or h.title:lower():find(B.query:lower(),1,true)) or not h.open and B.query=="" then
                records[#records+1]={history=h.id,locked=not h.open,unread=h.unread,
                    label=h.id..". "..(h.open and h.title or "Zatím neodkryto")}
            end
        end
    elseif B.legends then
        local query=B.query:lower()
        local function Matches(id, title, original)
            return K.LegendCategory(id)==B.legendCategory and (query=="" or title:lower():find(query,1,true)
                or original:lower():find(query,1,true))
        end
        local unread, read, available={}, {}, {}
        for _,legend in ipairs(K.LegendEntries()) do
            if Matches(legend.id,legend.czech,legend.title) then
                local list=legend.unread and unread or read
                list[#list+1]={legend=legend.id,label=legend.title,t=legend.t}
            end
        end
        if B.legendCategory=="place" then
            -- Místa: podoblasti a dungeony, jejichž úvod postava slyšela, mezi poznatky o místech podle času
            for _,place in ipairs(K.PlaceEntries()) do
                local where=place.dungeon and "Dungeon" or K.ZoneName(place.zone)
                if query=="" or place.title:lower():find(query,1,true) or where:lower():find(query,1,true) then
                    local list=place.unread and unread or read
                    list[#list+1]={place=place.id,label=place.title,where=where,unread=place.unread,t=place.t}
                end
            end
            local function Newest(a,b)
                if (a.t or 0)~=(b.t or 0) then return (a.t or 0)>(b.t or 0) end
                return a.label:lower()<b.label:lower()
            end
            table.sort(unread,Newest); table.sort(read,Newest)
        end
        for _,list in pairs(K.LoreContext()) do
            for _,id in ipairs(list) do
                local title=K.Legend(id)[1]
                if not K.LegendUnlocked(id) and Matches(id,title,K.LegendName(id)) then
                    available[#available+1]={legend=id,label=title,available=true}
                end
            end
        end
        local function Alphabetical(a,b) return a.label:lower()<b.label:lower() end
        table.sort(available,Alphabetical)
        for _,entry in ipairs(available) do unread[#unread+1]=entry end
        local function AddGroup(state,label,entries)
            if #entries==0 then return end
            local key=LegendGroupKey(state)
            if B.closed[key]==nil then B.closed[key]=false end
            records[#records+1]={legendGroup=true,key=key,label=label}
            if query=="" and Closed(key) then return end
            if K.Opt("legendSort")=="alpha" then
                table.sort(entries,Alphabetical)
                local group
                for _,rec in ipairs(entries) do
                    local first=rec.label:sub(1,1):upper()
                    if not first:match("%a") then first="#" end
                    if not group or first~=group.letter then
                        group={letter=first,key=key.."-"..first,label=first}
                        records[#records+1]=group
                    end
                    if query~="" or not Closed(group.key) then records[#records+1]=rec end
                end
            else
                for _,entry in ipairs(entries) do records[#records+1]=entry end
            end
        end
        AddGroup("unread","Nepřečtené",unread)
        AddGroup("read","Přečtené",read)
    end
    for _,g in ipairs(groups) do
        local chapterCount=0
        for _,c in ipairs(g.chapters) do
            if K.ChapterDeferred(c.id) or #KnownQuests(c.id)>0 then chapterCount=chapterCount+1 end
        end
        records[#records+1] = {zone=g.zone,key="z"..g.zone,label=K.ZoneName(g.zone),unread=g.new>0,chapterCount=chapterCount}
        if not Closed("z"..g.zone) then
            for _,c in ipairs(g.chapters) do
                if K.ChapterDeferred(c.id) or #KnownQuests(c.id)>0 then
                    records[#records+1] = {chapter=c.id,key="c"..c.id,label=ChapterTitle(c.id),unread=(c.new or 0)>0}
                    if not Closed("c"..c.id) then
                        for _,q in ipairs(KnownQuests(c.id)) do
                            local complete=K.DoneShown(q)
                            local active=not complete
                            records[#records+1] = {chapter=c.id,quest=q,complete=complete,active=active,unread=K.IsUnread(q),
                                label=(complete or active) and QuestTitle(q) or "Další část příběhu"}
                        end
                    end
                end
            end
        end
    end
    local rowY = 0
    for i,rec in ipairs(records) do
        local r = B.rows[i] or Row(f.navChild,i); B.rows[i] = r
        r.record = rec
        r.unread:SetShown(rec.unread and true or false)
        local rowH=(rec.zone or rec.holiday or rec.place) and 58 or rec.quest and 38 or 49
        if rec.zone and i>1 then rowY=rowY+12 end
        r:ClearAllPoints(); Place(r,0,rowY,404,rowH); rowY=rowY+rowH
        local head = rec.zone or rec.letter or rec.legendGroup
        local selected = (rec.book and B.libraryBook==rec.book) or (rec.legend and B.legend==rec.legend)
            or (rec.place and B.place==rec.place)
            or (rec.holiday and B.holiday==rec.holiday)
            or (rec.history and B.history==rec.history) or (rec.zone and B.zone==rec.zone) or (not B.zone and rec.chapter and B.chapter == rec.chapter and
            ((rec.quest and B.quest == rec.quest) or (not rec.quest and not B.quest)))
        r.selected:ClearAllPoints()
        local inset=rec.quest and 66 or rec.chapter and 33 or 0
        Place(r.selected,inset,rec.quest and 2 or 0,404-inset,rec.quest and 34 or rowH)
        r.selected:SetShown(selected and true or false)
        r.selected:SetAlpha(rec.zone and .35 or rec.chapter and .65 or 1)
        r.bookmark:SetShown(selected and not rec.quest and not rec.zone)
        r.label:SetText(rec.letter and rec.label:upper() or rec.label)
        r.label:SetTextColor(unpack(head and RED or (rec.locked or rec.quest and not rec.complete and not rec.active) and META or INK))
        r.label:SetFont(FONT,head and 23 or rec.quest and 20 or 21,"")
        r.label:SetWidth(rec.quest and 270 or 264)
        local labelX=rec.zone and 64 or rec.quest and 100 or rec.chapter and 69 or head and 72 or 49
        local labelRight=(rec.unread or rec.chapter and not rec.quest) and 320 or 365
        Fit(r.label,head and 23 or rec.quest and 19 or 21,labelRight-labelX)
        r.label:ClearAllPoints(); r.label:SetPoint("LEFT",labelX,(rec.zone or rec.holiday or rec.place) and 10 or 0)
        r.icon:SetTexture(ART..(head and "zone" or rec.locked and "locked" or rec.holiday and (rec.active and "current" or "quest") or rec.quest and
            (rec.complete and "done" or rec.active and "current" or "locked") or "quest")..".tga")
        r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT",rec.quest and 70 or rec.chapter and 39 or 8,0)
        local iconHeight=rec.zone and 27 or head and 33 or rec.quest and (rec.active and 29 or 25) or rec.chapter and 25 or 30
        r.icon:SetSize(rec.zone and 46 or head and 54 or rec.quest and 25 or rec.chapter and 24 or 30,iconHeight)
        r.icon:SetAlpha(rec.zone and .75 or rec.chapter and not rec.quest and .65 or 1)
        r.count:SetText("")
        r.complete:Hide()
        r.zoneMeta:SetShown(rec.zone~=nil or rec.holiday~=nil or rec.place~=nil)
        r.zoneMeta:ClearAllPoints(); r.zoneMeta:SetPoint("TOPLEFT",(rec.holiday or rec.place) and labelX or 64,-33)
        if rec.holiday then r.zoneMeta:SetText(rec.when or "") end
        if rec.place then r.zoneMeta:SetText(rec.where or "") end
        if rec.zone then
            local n=rec.chapterCount
            r.zoneMeta:SetText(n==0 and "Zatím bez kapitol" or n..(n==1 and " kapitola" or n<5 and " kapitoly" or " kapitol"))
        end
        r.rule:ClearAllPoints(); r.rule:SetPoint("BOTTOMLEFT",rec.zone and 64 or 0,0); r.rule:SetPoint("BOTTOMRIGHT",rec.zone and -12 or 0,0)
        r.rule:SetAlpha(rec.zone and .3 or 1)
        r.rule:SetShown(rec.chapter==nil)
        if rec.chapter and not rec.quest then
            -- stejná podmínka jako záhlaví („Dokončená kapitola“) a filtr Dokončené; ChapterProgress
            -- počítá i questy, které postava nedostane (jiná třída/rasa), takže d==t by nemuselo nastat
            r.complete:SetShown(K.ChapterFinished(rec.chapter) and true or false)
        end
        r.arrow:SetShown(rec.key~=nil)
        r.toggle:SetShown(rec.key~=nil)
        r.toggle:SetScript("OnClick",function()
            if rec.key then
                if rec.chapter and Closed(rec.key) then OpenChapter(rec.chapter)
                elseif rec.zone and Closed(rec.key) then OpenZone(rec.zone)
                else B.closed[rec.key]=not Closed(rec.key) end
                B.FillList()
            end
        end)
        r.arrow:SetTexture(ART..(rec.key and (not Closed(rec.key) or (rec.letter or rec.legendGroup) and B.query~="")
            and "arrow_down" or "arrow_right")..".tga")
        r:SetScript("OnClick",function()
            if rec.book then B.libraryBook=rec.book; B.ShowChapter(); B.FillList(); return end
            if rec.legend then
                if rec.available and not K.SaveWorldNote(rec.legend) then B.FillList(); return end
                B.legend,B.history,B.place=rec.legend,nil,nil
                B.ShowChapter(); B.FillList(); return
            end
            if rec.place then B.place,B.legend=rec.place,nil; B.ShowChapter(); B.FillList(); return end
            if rec.key and (rec.letter or rec.legendGroup) then
                B.closed[rec.key]=not Closed(rec.key)
                B.FillList(); return
            end
            if rec.history then B.history,B.legend=rec.history,nil; B.ShowChapter(); B.FillList(); return end
            if rec.holiday then B.holiday=rec.holiday; B.ShowChapter(); B.FillList(); return end
            if rec.zone then
                -- znovu kliknutá rozbalená oblast se sbalí, jinak se otevře její stránka a rozbalí se
                if B.zone==rec.zone and not Closed(rec.key) then B.closed[rec.key]=true; B.FillList(); return end
                B.Open({zone=rec.zone}); return
            end
            if rec.key then
                if rec.chapter and Closed(rec.key) then OpenChapter(rec.chapter)
                else B.closed[rec.key]=not Closed(rec.key) end
            end
            if rec.chapter then B.zone=nil; B.chapter,B.quest = rec.chapter,rec.quest; B.ShowChapter() end
            B.FillList()
        end)
        r:Show()
    end
    for i=#records+1,#B.rows do
        B.rows[i].selected:Hide(); B.rows[i].bookmark:Hide(); B.rows[i]:Hide()
    end
    f.navChild:SetHeight(math.max(1,rowY))
    f.nav:SetVerticalScroll(math.min(f.nav:GetVerticalScroll(),f.nav:GetVerticalScrollRange()))
    local total = 0
    local deferred = B.status=="deferred"
    local visibleEntries=special and {} or StoryGroups("",deferred and "deferred" or "all")
    for _,g in ipairs(visibleEntries) do total = total+(deferred and #g.chapters or g.count) end
    f.stats:SetText(deferred and ("Odložené kapitoly: %d"):format(total)
        or ("%d příběhů · %d oblastí"):format(total,#visibleEntries))
    if B.library then f.stats:SetText(#records.." nalezených knih") end
    if B.legends then
        -- vybraná kategorie a vše odemčené (legendy a slyšená místa)
        local data=WowfCZ_KronikaData or {}
        local entries,places=K.LegendEntries(),K.PlaceEntries()
        local here=B.legendCategory=="place" and #places or 0
        for _,legend in ipairs(entries) do
            if K.LegendCategory(legend.id)==B.legendCategory then here=here+1 end
        end
        local label=LEGEND_CATEGORIES[1][2]
        for _,cat in ipairs(LEGEND_CATEGORIES) do if cat[1]==B.legendCategory then label=cat[2] end end
        local visible=#entries+#places
        if data.loreForever then
            f.stats:SetText(("%s: %d · celkem odemčeno %d"):format(label,here,visible))
        else
            local all=0
            for _ in pairs(data.legends or {}) do all=all+1 end
            f.stats:SetText(("%s: %d · legendy %d z %d"):format(label,here,#entries,all))
        end
    end
    if B.svatky then
        local active,entries=0,HolidayEntries("")
        for _,h in ipairs(entries) do if h.active then active=active+1 end end
        f.stats:SetText(("Svátky a události: %d · právě probíhá: %d"):format(#entries,active))
    end
    if B.dejiny then
        local open,chapters=0,K.HistoryEntries()
        for _,h in ipairs(chapters) do if h.open then open=open+1 end end
        f.stats:SetText(("%d odkrytých kapitol z %d"):format(open,#chapters))
    end
    for _,button in ipairs(f.filters) do
        local active=button.status==B.status
        button:SetShown(not special)
        button.label:SetTextColor(unpack(active and GOLD or {.78,.72,.6}))
        button.background:SetTexture(ART..(active and "filter_selected" or "filter")..".tga")
    end
    for _,button in ipairs(f.legendSort) do
        local active=button.sort==(K.Opt("legendSort")=="alpha" and "alpha" or "time")
        button:SetShown(B.legends and true or false)
        button.label:SetTextColor(unpack(active and GOLD or {.78,.72,.6}))
        button.background:SetTexture(ART..(active and "filter_selected" or "filter")..".tga")
    end
    for _,button in ipairs(f.legendCategories) do
        local active=button.category==B.legendCategory
        button:SetShown(B.legends and true or false)
        button.label:SetTextColor(unpack(active and GOLD or {.78,.72,.6}))
        button.background:SetTexture(ART..(active and "filter_selected" or "filter")..".tga")
    end
    for _,button in ipairs(f.libraryTabs or {}) do BookmarkState(button,false) end
    f.markAllRead:SetShown(not special)
    f.empty:SetText(B.library and "Zatím zde nejsou žádné nalezené knihy. Otevři knihu ve světě a její stránky se zde uloží."
        or B.legends and (B.query~="" and "V této kategorii se nic nenašlo." or LEGEND_EMPTY[B.legendCategory]
            or "V této kategorii zatím nic nemáš.")
        or B.dejiny and "Dějiny Azerothu zatím nemají žádné kapitoly."
        or B.svatky and (B.query~="" and "Žádný svátek neodpovídá hledání." or "Kronika zatím nemá žádné svátky.")
        or deferred and "Zatím nemáš žádné odložené kapitoly."
        or "Zatím zde nejsou žádné kapitoly odpovídající filtru.")
    if f.markAllRead then
        local unread=K.UnreadCount()
        f.markAllRead:SetEnabled(unread>0)
        f.markAllRead:SetAlpha(unread>0 and 1 or .45)
    end
    f.empty:SetShown(#records==0)
end

local function Section(parent,index)
    local s = CreateFrame("Frame",nil,parent)
    s:SetWidth(882)
    s.title = Text(s,22,INK,870); Place(s.title,0,5)
    s.title:SetFont(FONT,22,"")
    s.date = Text(s,15,META,120); s.date:SetPoint("TOPRIGHT",-3,-9); s.date:SetJustifyH("RIGHT")
    s.body = Text(s,21,INK,870); Place(s.body,0,40)
    s.rule = s:CreateTexture(nil,"BACKGROUND")
    s.rule:SetColorTexture(.4,.27,.1,.3); s.rule:SetHeight(1)
    s.rule:SetPoint("BOTTOMLEFT"); s.rule:SetPoint("BOTTOMRIGHT")
    s.replay=Button(s,"Přehrát",720,0,150,26,function(self)
        local queued,reason=K.ReadClips(self.clips or {},self.playTitle)
        if not queued and DEFAULT_CHAT_FRAME then
            DEFAULT_CHAT_FRAME:AddMessage("|cffffd100WoWF.cz – Kronika:|r "..(reason or "Přehrávání se nepodařilo spustit."))
        end
    end)
    s.replay.label:SetFont(FONT,15,""); QuietHover(s.replay); s.replay:Hide()
    return s
end

function B.ShowZone()
    local f=B.frame
    K.MarkRead({zone=B.zone})
    local data=WowfCZ_KronikaData or {}
    local intro=(data.zoneIntros or {})[B.zone]
    for _,n in pairs(B.nodes) do n:Hide() end
    for _,s in pairs(B.sections) do s.replay:Hide(); s:Hide() end
    f.timeline:Hide(); f.illustration:Hide(); f.card:Hide(); f.playAll:Hide()
    f.story:ClearAllPoints(); Place(f.story,577,230,884,706)
    f.story:SetVerticalScroll(0)
    f.kicker:SetText("Oblast")
    f.heading:SetText(K.ZoneName(B.zone)); Fit(f.heading,51,828)
    local count=0
    for _,g in ipairs(K.Entries()) do if g.zone==B.zone then count=g.count; break end end
    f.meta:SetFont(FONT,18,""); f.meta:SetTextColor(unpack(META))
    f.meta:SetText("Zapsané příběhy: "..count)
    f.pageNumber:SetText(""); f.foot:SetText("")
    f.intro:ClearAllPoints(); f.intro:SetPoint("TOPLEFT",0,0); f.intro:SetText("O oblasti")
    f.body:ClearAllPoints(); f.body:SetPoint("TOPLEFT",0,-35); f.body:SetWidth(870)
    local description=intro and Expand(intro[2])
    f.body:SetText(description and description~="" and description or "Úvod této oblasti zatím není v kronice k dispozici.")
    f.bodyRule:Hide()
    local clips={}
    local clip=intro and K.ZoneClip(B.zone)
    if clip then clips[#clips+1]=clip end
    local y=35+math.max(58,f.body:GetStringHeight() or 58)+30
    for i,id in ipairs(K.HeardSubzones(B.zone)) do
        local place=(data.subzoneIntros or {})[id]
        if place and place[4] and place[4]~="" then
            local s=B.sections[i] or Section(f.storyChild,i); B.sections[i]=s
            s:ClearAllPoints(); s:SetPoint("TOPLEFT",0,-y)
            s.title:SetText(place[3] or place[2]); Fit(s.title,22,700)
            s.body:SetText(Expand(place[4])); s.date:SetText(""); s.rule:Hide()
            local height=40+math.max(24,s.body:GetStringHeight() or 24)+18
            s:SetHeight(height); s:Show(); y=y+height+12
            local subclip=K.SubzoneClip(id)
            s.replay.clips=subclip and {subclip} or {}
            s.replay.playTitle=place[3] or place[2]
            s.replay:SetShown(subclip~=nil)
            if subclip then clips[#clips+1]=subclip end
        end
    end
    f.storyChild:SetHeight(y)
    f.play.clips=clips; f.play.playTitle=K.ZoneName(B.zone)
    f.play.label:SetText("Přehrát oblast"); f.play:SetShown(#clips>0)
end

function B.ShowChapter()
    local f = B.frame
    if not f then return end
    f.deferChapter:Hide()
    f.unplay:Hide()
    if B.library then B.ShowLibraryBook(); return end
    if B.svatky then B.ShowHoliday(); return end
    if B.dejiny then B.ShowHistory(); return end
    if B.legends then if B.place then B.ShowPlace() else B.ShowLegend() end; return end
    if B.zone then B.ShowZone(); return end
    if B.chapter and not (K.ChapterDeferred(B.chapter) or K.ChapterStarted(B.chapter)) then
        B.chapter,B.quest=nil,nil
    elseif B.quest and not KnownQuest(B.quest) then
        B.quest=nil
    end
    local ch = K.Chapter(B.chapter)
    for _,n in ipairs(B.nodes) do n:Hide() end
    for _,s in pairs(B.sections) do s.replay:Hide(); s:Hide() end
    f.story:SetVerticalScroll(0)
    f.illustration:Hide(); f.card:Hide(); f.play:Hide(); f.playAll:Hide()
    if not ch then
        f.timeline:Hide()
        f.kicker:SetText(""); f.heading:SetText("Tvoje kronika")
        f.meta:SetText("Otevři oblast a vyber kapitolu v obsahu kroniky.")
        f.intro:SetText(""); f.pageNumber:SetText(""); f.storyChild:SetHeight(1)
        f.body:SetText(""); f.bodyRule:Hide()
        f.foot:SetText("")
        return
    end
    local done = K.ChapterProgress(B.chapter)
    local questDetail=B.quest and KnownQuest(B.quest)
    K.MarkRead(questDetail and {quest=B.quest} or {chapter=B.chapter})
    f.timeline:SetShown(not questDetail)
    f.story:ClearAllPoints(); Place(f.story,577,questDetail and 230 or 342,884,questDetail and 706 or 594)
    local number = K.ChapterNumber(B.chapter)
    local finished = K.ChapterFinished(B.chapter)
    f.kicker:SetText(K.ZoneName(ch[6])..(not questDetail and number and (" · KAPITOLA "..number) or ""))
    f.heading:SetFont(FONT,51,""); f.heading:SetText(questDetail and QuestTitle(B.quest) or ChapterTitle(B.chapter))
    Fit(f.heading,51,828)
    -- Long real chapter names fit the title area, leaving the narration button clear.
    local size=51
    while (f.heading:GetStringHeight() or 0)>58 and size>25 do
        size=size-1; f.heading:SetFont(FONT,size,"")
    end
    local started = K.ChapterStarted(B.chapter)
    local deferred = K.ChapterDeferred(B.chapter)
    local canDefer = started and not finished
    local chapterStatus = deferred and "Odložená kapitola" or finished and "Dokončená kapitola"
        or started and "Rozepsaná kapitola" or "Zatím nezačatá kapitola"
    if not questDetail and canDefer and not deferred and K.ChapterBelowLevel(B.chapter) then
        chapterStatus = chapterStatus.." · Pod tvou úrovní"
    end
    f.meta:SetFont(FONT,questDetail and 18 or 22,"")
    f.meta:SetTextColor(unpack(questDetail and META or INK))
    f.meta:SetText(questDetail and (K.DoneShown(B.quest) and "Dokončený úkol" or "Rozepsaný úkol") or
        chapterStatus.." · Dokončené úkoly: "..done)
    f.deferChapter.label:SetText(deferred and "Pokračovat v kapitole" or "Odložit")
    f.deferChapter:SetShown(not questDetail and (deferred or canDefer))
    local closedStory=questDetail and K.DoneShown(B.quest) or not questDetail and finished
    f.foot:SetText(closedStory and "Tento příběh je uzavřen." or deferred and ""
        or "Příběh se dopíše s tvým dalším dobrodružstvím…")
    f.pageNumber:SetText(not questDetail and number and ("—  "..number.."  —") or "")
    f.play.clips = K.StoryClips(B.chapter,true)
    if questDetail then
        f.play.clips=K.QuestClips(B.quest)
    end
    f.play:SetShown(#f.play.clips > 0)
    f.play.playTitle=questDetail and QuestTitle(B.quest) or ChapterTitle(B.chapter)
    f.play.label:SetText(questDetail and (K.DoneShown(B.quest) and "Přehrát celý úkol" or "Přehrát úvod") or finished and "Přehrát úvod a závěr" or "Přehrát úvod")
    f.playAll.clips=questDetail and {} or K.StoryClips(B.chapter)
    f.playAll.label:SetText(questDetail and "Přehrát závěr" or "Přehrát celou kapitolu")
    f.playAll.playTitle=questDetail and (QuestTitle(B.quest).." — závěr") or (ChapterTitle(B.chapter).." — celá kapitola")
    if questDetail and K.DoneShown(B.quest) then
        local ending=K.Clip(B.quest)
        f.playAll.clips=ending and {ending} or {}
    end
    f.playAll:SetShown(#f.playAll.clips>0)
    local quests = KnownQuests(B.chapter)
    local current
    for i,q in ipairs(quests) do if not K.DoneShown(q) then current=i; break end end
    local visible=math.min(7,#quests)
    local spacing=visible>1 and 660/(visible-1) or 220
    -- Keep half a label's width inside BOTH ends of the scrolling viewport.
    -- Node hitboxes are narrower than their centred text labels.
    local contentWidth=math.max(884,(#quests-1)*spacing+238)
    f.timelineChild:SetWidth(contentWidth)
    f.timeline:SetHorizontalScroll(math.max(0,math.min(contentWidth-884,((current or 1)-2)*spacing)))
    for slot=1,#quests do
        local index = slot
        local q = quests[index]
        local complete = K.DoneShown(q)
        local active = index==current
        local n = B.nodes[slot]
        if not n then
            n = CreateFrame("Button",nil,f.timelineChild)
            n.rail = Texture(n,"progress_wait",70,19,220,19,"BACKGROUND")
            n.icon = Texture(n,"locked",40,0,62,59)
            n.label = Text(n,19,INK,190); n.label:SetPoint("TOP",0,-63); n.label:SetJustifyH("CENTER")
            n.note = Text(n,17,INK,190); n.note:SetPoint("TOP",0,-87); n.note:SetJustifyH("CENTER")
            B.nodes[slot]=n
        end
        local nodeWidth=math.min(137,spacing)
        n:ClearAllPoints(); Place(n,119+(slot-1)*spacing-nodeWidth/2,0,nodeWidth,112)
        n.icon:ClearAllPoints(); Place(n.icon,(nodeWidth-62)/2,0,62,59)
        n.rail:ClearAllPoints(); Place(n.rail,nodeWidth/2,19,spacing,19)
        n.icon:SetTexture(ART..(complete and "done" or active and "current" or "locked")..".tga")
        n.icon:SetHeight(active and 67 or 59)
        n.rail:SetShown(slot<#quests)
        n.rail:SetTexture(ART..(complete and "progress_done" or "progress_wait")..".tga")
        n.label:SetText((complete or active) and QuestTitle(q) or "Neodhaleno")
        Fit(n.label,19,math.min(190,spacing-10))
        n.note:SetText(complete and "Dokončeno" or active and started and "Rozepsáno" or "Další část")
        n:SetScript("OnClick",function() OpenChapter(B.chapter); B.quest=q; B.ShowChapter(); B.FillList() end)
        n:SetScript("OnEnter",function(self)
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:SetText((complete or active) and QuestTitle(q) or "Neodhaleno")
            K.CzechTooltipFont()
            GameTooltip:Show()
        end)
        n:SetScript("OnLeave",function() GameTooltip:Hide() end)
        n:Show()
    end
    local art = WowfCZ_KronikaIllustrations and WowfCZ_KronikaIllustrations[B.chapter]
    local textTop=0
    if art and not questDetail then
        f.illustration:SetTexture(art)
        -- Installed chapter textures are 1024x512. Preserve every pixel and
        -- scroll the illustration with the prose instead of cropping a banner.
        f.illustration:SetTexCoord(0,1,0,1)
        f.illustration:ClearAllPoints(); Place(f.illustration,0,0,884,442)
        f.illustration:Show()
        textTop=466
    end
    local summary = questDetail and K.DoneShown(B.quest) and K.Summary(B.quest)
    local introduction=questDetail and K.QuestIntroduction(B.quest)
    local objective=questDetail and not introduction and K.QuestObjective(B.quest)
    local opening=introduction or objective
    f.intro:SetText(questDetail and (introduction and "Úvod úkolu" or objective and "Cíl úkolu" or "Zápis úkolu") or "Úvod")
    f.intro:ClearAllPoints(); f.intro:SetPoint("TOPLEFT",0,-textTop)
    local body=questDetail and (opening or summary or "Úvod tohoto úkolu zatím není k dispozici.") or Expand(ch[2])
    f.body:ClearAllPoints()
    f.body:SetPoint("TOPLEFT",0,-textTop-35); f.body:SetWidth(870)
    f.body:SetText(body)
    local y = textTop+35 + math.max(58,f.body:GetStringHeight() or 58)+30
    f.bodyRule:ClearAllPoints(); f.bodyRule:SetPoint("TOPLEFT",0,-y+22)
    f.bodyRule:SetShown(((not questDetail and finished) or (questDetail and opening and summary)) and true or false)
    if (not questDetail and finished) or (questDetail and opening and summary) then
        local outro = questDetail and summary or Expand(ch[3])
        if outro ~= "" then
            local i=#quests+1
            local s = B.sections[i] or Section(f.storyChild,i); B.sections[i]=s
            s:ClearAllPoints(); s:SetPoint("TOPLEFT",0,-y)
            s.title:SetText(questDetail and "Závěr úkolu" or "Závěr"); s.body:SetText(outro)
            Fit(s.title,22,870)
            s.date:SetText("")
            s.rule:Hide()
            local h = 40+math.max(24,s.body:GetStringHeight() or 24)+18
            s:SetHeight(h); s:Show(); y=y+h+8
        end
    end
    f.storyChild:SetHeight(math.max(1,y))
end

function B.ShowLibraryBook()
    local f,library=B.frame,WowfCZBooks
    local entries=library and library.Entries() or {}
    local book=entries[B.libraryBook]
    for _,n in pairs(B.nodes) do n:Hide() end
    for _,s in pairs(B.sections) do s.replay:Hide(); s:Hide() end
    f.timeline:Hide(); f.illustration:Hide(); f.card:Hide(); f.play:Hide(); f.playAll:Hide()
    f.bodyRule:Hide(); f.intro:SetText(""); f.body:SetText("")
    f.story:ClearAllPoints(); Place(f.story,577,230,884,706); f.story:SetVerticalScroll(0)
    f.kicker:SetText("Knihovna")
    f.heading:SetText(book and library.Title(book) or "Nalezené knihy"); Fit(f.heading,51,828)
    f.meta:SetFont(FONT,18,""); f.meta:SetTextColor(unpack(META))
    f.meta:SetText(book and "Záznam nalezených stránek" or "Vyber knihu v obsahu kroniky.")
    f.foot:SetText("Ukládají se pouze stránky, které jsi otevřel."); f.pageNumber:SetText("")
    if library and library.IsDemo and library.IsDemo() then
        f.foot:SetText("Demo knih · vypnutí: /kronika knihy demo off · po /reload se vypne automaticky.")
    end
    local y=0
    if book then
        for i,page in ipairs(library.Pages(book)) do
            local s=B.sections[i] or Section(f.storyChild,i); B.sections[i]=s
            s:ClearAllPoints(); s:SetPoint("TOPLEFT",0,-y)
            s.title:SetText("Strana "..page.number); s.date:SetText(""); s.rule:Hide()
            s.body:SetText(page.text)
            local height=40+math.max(24,s.body:GetStringHeight() or 24)+30
            s:SetHeight(height); s:Show(); y=y+height
        end
        local clips=library.Clips(book)
        f.play.clips=clips; f.play.playTitle=library.Title(book)
        f.play.label:SetText("Přehrát knihu"); f.play:SetShown(#clips>0)
        if #clips==0 then f.meta:SetText("Záznam nalezených stránek · dabing není k dispozici") end
    end
    f.storyChild:SetHeight(math.max(1,y))
end

function B.ShowHistory()
    local f=B.frame
    local chapter=K.History(B.history)
    local open=K.HistoryOpen(B.history)
    for _,n in pairs(B.nodes) do n:Hide() end
    for _,s in pairs(B.sections) do s.replay:Hide(); s:Hide() end
    f.timeline:Hide(); f.illustration:Hide(); f.card:Hide(); f.play:Hide(); f.playAll:Hide()
    f.bodyRule:Hide(); f.intro:SetText(""); f.body:SetText("")
    f.story:ClearAllPoints(); Place(f.story,577,230,884,706); f.story:SetVerticalScroll(0)
    local total=0
    for _ in pairs((WowfCZ_KronikaData or {}).history or {}) do total=total+1 end
    f.kicker:SetText(("Dějiny Azerothu · kapitola %d z %d"):format(B.history or 0,total))
    f.meta:SetFont(FONT,18,""); f.meta:SetTextColor(unpack(META))
    f.pageNumber:SetText(chapter and ("—  "..B.history.."  —") or "")
    f.foot:SetText("Podle Warcraft Wiki (CC BY-SA)")
    if not (chapter and open) then
        f.heading:SetText("Zatím neodkryto"); Fit(f.heading,51,828)
        local names={}
        for _,id in ipairs(chapter and chapter[3] or {}) do
            local name=K.LegendName(id); if name then names[#names+1]=name end
        end
        f.meta:SetText(#names>0 and ("Kapitola se odkryje, až narazíš na legendu: "..table.concat(names,", "))
            or "Vyber kapitolu v obsahu kroniky.")
        f.storyChild:SetHeight(1)
        return
    end
    K.MarkRead({history=B.history})
    f.heading:SetText(chapter[1]); Fit(f.heading,51,828)
    local clips=K.HistoryClips(B.history)
    f.meta:SetText(#clips>0 and "Kapitola z dějin světa" or "Kapitola z dějin světa · nahrávka vypravěče zatím není")
    local y=0
    if chapter[4] and chapter[4]~="" then
        f.illustration:SetTexture(chapter[4]); f.illustration:SetTexCoord(0,1,0,1)
        f.illustration:ClearAllPoints(); Place(f.illustration,0,0,884,442)
        f.illustration:Show(); y=466
    end
    for i,text in ipairs(chapter[2] or {}) do
        local s=B.sections[i] or Section(f.storyChild,i); B.sections[i]=s
        s:ClearAllPoints(); s:SetPoint("TOPLEFT",0,-y)
        s.title:SetText(ROMAN[i] or (i.."."))
        s.date:SetText(""); s.rule:Hide()
        s.body:SetText(Expand(text))
        local height=40+math.max(24,s.body:GetStringHeight() or 24)+22
        s:SetHeight(height); s:Show(); y=y+height
    end
    f.play.clips=clips; f.play.playTitle=chapter[1]
    f.play.label:SetText("Přehrát kapitolu"); f.play:SetShown(#clips>0)
    f.storyChild:SetHeight(math.max(1,y))
end

function B.ShowHoliday()
    local f=B.frame
    local holiday=K.Holiday and K.Holiday(B.holiday)
    for _,n in pairs(B.nodes) do n:Hide() end
    for _,s in pairs(B.sections) do s.replay:Hide(); s:Hide() end
    f.timeline:Hide(); f.illustration:Hide(); f.card:Hide(); f.play:Hide(); f.playAll:Hide()
    f.bodyRule:Hide(); f.intro:SetText(""); f.body:SetText("")
    f.story:ClearAllPoints(); Place(f.story,577,230,884,706); f.story:SetVerticalScroll(0)
    f.kicker:SetText(holiday and holiday[9]==1 and "Pravidelné události" or "Svátky Azerothu")
    f.meta:SetFont(FONT,18,""); f.meta:SetTextColor(unpack(META))
    f.pageNumber:SetText("")
    if not holiday then
        f.heading:SetText("Svátky"); Fit(f.heading,51,828)
        f.meta:SetText(#HolidayEntries("")>0 and "Vyber svátek v obsahu kroniky." or "Kronika zatím nemá žádné svátky.")
        f.foot:SetText(""); f.storyChild:SetHeight(1)
        return
    end
    K.MarkRead({holiday=B.holiday})
    f.heading:SetText(holiday[1]); Fit(f.heading,51,828)
    local tagline=Expand(holiday[2])
    local clips=K.HolidayClips(B.holiday)
    f.meta:SetText((tagline~="" and tagline or "Svátek")..(#clips==0 and " · nahrávka vypravěče zatím není" or ""))
    Fit(f.meta,18,590)
    f.foot:SetText(K.HolidayWhen(K.HolidayStatus(B.holiday)) or "Termín zatím není v kronice")
    local y=0
    if holiday[8] and holiday[8]~="" then
        f.illustration:SetTexture(holiday[8]); f.illustration:SetTexCoord(0,1,0,1)
        f.illustration:ClearAllPoints(); Place(f.illustration,0,0,884,442)
        f.illustration:Show(); y=466
    end
    local index=0
    local function Add(title,text,clip)
        if not text or text=="" then return end
        index=index+1
        local s=B.sections[index] or Section(f.storyChild,index); B.sections[index]=s
        s:ClearAllPoints(); s:SetPoint("TOPLEFT",0,-y)
        s.title:SetText(title); Fit(s.title,22,700)
        s.date:SetText(""); s.rule:Hide()
        s.body:SetText(text)
        s.replay.clips=clip and {clip} or {}; s.replay.playTitle=holiday[1]..": "..title
        s.replay:SetShown(clip~=nil)
        local height=40+math.max(24,s.body:GetStringHeight() or 24)+22
        s:SetHeight(height); s:Show(); y=y+height
    end
    local parts,titles=K.HOLIDAY_PARTS,K.HOLIDAY_TITLES
    for i=1,3 do Add(titles[i],Expand((holiday[3] or {})[i]),K.HolidayClip(B.holiday,parts[i])) end
    local lines={}
    for _,q in ipairs(K.HolidayQuests(B.holiday)) do
        lines[#lines+1]="• "..q.title..(q.done and " (splněno)" or "")
    end
    Add("Úkoly svátku",table.concat(lines,"\n"))
    Add(titles[4],Expand((holiday[3] or {})[4]),K.HolidayClip(B.holiday,parts[4]))
    f.play.clips=clips; f.play.playTitle=holiday[1]
    f.play.label:SetText("Přehrát svátek"); f.play:SetShown(#clips>0)
    f.storyChild:SetHeight(math.max(1,y))
end

local function LegendSource(legend)
    local credits=legend[13]
    if not credits or not credits[1] then return "Warcraft Wiki" end
    -- U poznatků z Lore Forever následují články za URL a licencí.
    for i=3,#credits do
        local article=credits[i]
        if not (article:match("^Wowpedia: ") or article:match("^In%-game quest text: ")
                or article:match("^Classic quest text: ")) then return "Warcraft Wiki" end
    end
    return ""
end

-- Místo v Legendách (Místa): úvod podoblasti nebo dungeonu, který postava slyšela
function B.ShowPlace()
    local f=B.frame
    local place=K.PlaceHeard(B.place) and K.Place(B.place)
    for _,n in pairs(B.nodes) do n:Hide() end
    for _,s in pairs(B.sections) do s.replay:Hide(); s:Hide() end
    f.timeline:Hide(); f.illustration:Hide(); f.card:Hide(); f.play:Hide(); f.playAll:Hide()
    f.bodyRule:Hide(); f.intro:SetText(""); f.body:SetText("")
    f.story:ClearAllPoints(); Place(f.story,577,230,884,706); f.story:SetVerticalScroll(0)
    local dungeon=K.IsDungeonPlace(B.place)
    f.kicker:SetText(dungeon and "Dungeony Azerothu" or "Místa Azerothu")
    f.heading:SetText(place and K.PlaceName(B.place) or "Místa"); Fit(f.heading,51,828)
    f.meta:SetFont(FONT,18,""); f.meta:SetTextColor(unpack(META))
    f.pageNumber:SetText("")
    if not place then
        f.meta:SetText("Vyber místo v obsahu kroniky.")
        f.foot:SetText(""); f.storyChild:SetHeight(1)
        return
    end
    K.MarkRead({subzone=B.place})
    local clip=K.SubzoneClip(B.place)
    f.meta:SetText((dungeon and "Dungeon" or K.ZoneName(place[1]))..(clip and "" or " · nahrávka vypravěče zatím není"))
    Fit(f.meta,18,590)
    f.foot:SetText("Úvod místa z tvé cesty")
    local s=B.sections[1] or Section(f.storyChild,1); B.sections[1]=s
    s:ClearAllPoints(); s:SetPoint("TOPLEFT",0,0)
    s.title:SetText(dungeon and "O dungeonu" or "O místě"); s.date:SetText(""); s.rule:Hide()
    s.body:SetText(Expand(place[4]))
    local height=40+math.max(24,s.body:GetStringHeight() or 24)+22
    s:SetHeight(height); s:Show()
    f.play.clips=clip and {clip} or {}; f.play.playTitle=K.PlaceName(B.place)
    f.play.label:SetText("Přehrát místo"); f.play:SetShown(clip~=nil)
    f.storyChild:SetHeight(height)
end

function B.ShowLegend()
    local f=B.frame
    local legend=K.LegendUnlocked(B.legend) and K.Legend(B.legend)
    for _,n in pairs(B.nodes) do n:Hide() end
    for _,s in pairs(B.sections) do s.replay:Hide(); s:Hide() end
    f.timeline:Hide(); f.illustration:Hide(); f.card:Hide(); f.play:Hide(); f.playAll:Hide()
    f.bodyRule:Hide(); f.intro:SetText(""); f.body:SetText("")
    f.story:ClearAllPoints(); Place(f.story,577,230,884,706); f.story:SetVerticalScroll(0)
    f.kicker:SetText("Legendy Azerothu")
    f.heading:SetText(legend and legend[1] or "Legendy"); Fit(f.heading,51,828)
    f.meta:SetFont(FONT,18,""); f.meta:SetTextColor(unpack(META))
    f.pageNumber:SetText("")
    if not legend then
        f.meta:SetText("Vyber legendu v obsahu kroniky.")
        f.foot:SetText("Další legendy najdeš při průzkumu, v rozhovorech a v úkolech.")
        f.storyChild:SetHeight(1)
        return
    end
    K.MarkRead({legend=B.legend})
    local original=K.LegendName(B.legend)
    f.meta:SetText(legend[15]=="enUS" and "Původní anglický text"
        or "České vyprávění"..(original~=legend[1] and (" · "..original) or ""))
    f.foot:SetText(LegendSource(legend))
    local y=0
    local art=legend[9]
    if art and art~="" then
        f.illustration:SetTexture(art)
        f.illustration:SetTexCoord(0,1,0,1)
        f.illustration:ClearAllPoints(); Place(f.illustration,0,0,884,442)
        f.illustration:Show(); y=466
    end
    for i,text in ipairs(legend[2] or {}) do
        local s=B.sections[i] or Section(f.storyChild,i); B.sections[i]=s
        s:ClearAllPoints(); s:SetPoint("TOPLEFT",0,-y)
        s.title:SetText(ROMAN[i] or (i.."."))
        s.date:SetText(""); s.rule:Hide()
        s.body:SetText(Expand(text))
        local height=40+math.max(24,s.body:GetStringHeight() or 24)+22
        s:SetHeight(height); s:Show(); y=y+height
    end
    local clips=K.LegendClips(B.legend)
    f.play.clips=clips; f.play.playTitle=legend[1]
    f.unplay.legend=B.legend; f.unplay:SetShown(K.LegendPlayed and K.LegendPlayed(B.legend) or false)
    f.play.label:SetText("Přehrát legendu"); f.play:SetShown(#clips>0)
    if #clips==0 and legend[15]~="enUS" then f.meta:SetText(f.meta:GetText().." · nahrávka vypravěče zatím není") end
    f.storyChild:SetHeight(math.max(1,y))
end

-- Záložky dole: vlastní záložky kroniky a za nimi moduly jiných addonů (K.RegisterPanel), např. Bestiář za Legendami.
local TABS={{id="stories",title="Příběhy"},{id="books",title="Knihy"},{id="legends",title="Legendy"},
    {id="history",title="Dějiny"},{id="holidays",title="Svátky"}}
local panels={}

local function PanelById(id)
    for _,panel in ipairs(panels) do if panel.id==id then return panel end end
end

local function TabList()
    local list,placed={},{}
    local function Add(tab) list[#list+1]=tab; placed[tab]=true end
    for _,tab in ipairs(TABS) do
        Add(tab)
        for _,panel in ipairs(panels) do if panel.after==tab.id then Add(panel) end end
    end
    for _,panel in ipairs(panels) do if not placed[panel] then Add(panel) end end
    return list
end

local function SelectTab(tab)
    local f=B.frame
    if tab.panel then B.ShowPanel(tab.id); return end
    B.HidePanels()
    B.library=tab.id=="books"; B.legends=tab.id=="legends"; B.dejiny=tab.id=="history"; B.svatky=tab.id=="holidays"
    B.query=""; f.search:SetText("")
    B.PickDefaults()
    f.nav:SetVerticalScroll(0); B.FillList(); B.ShowChapter()
end

local function MakeTab(f,tab)
    local faction=UnitFactionGroup and UnitFactionGroup("player")
    local button=Button(f,tab.title,104,1014,TAB_WIDTH,68,function() SelectTab(tab) end)
    button.section=tab.id
    button.background:SetTexture(ART..(faction=="Alliance" and "tab_alliance" or "tab_horde")..".tga")
    button.background:ClearAllPoints(); button.background:SetAllPoints()
    button.label:ClearAllPoints(); button.label:SetPoint("TOP",0,-19)
    button.label:SetFont(FONT,19,"")
    button:SetScript("OnEnter",function(self) BookmarkState(self,true) end)
    button:SetScript("OnLeave",function(self) BookmarkState(self,false) end)
    button:SetFrameLevel(f:GetFrameLevel()+12) -- nad oknem modulu, které překryje stránky
    return button
end

-- Rozmístí záložky podle pořadí (i po přihlášení modulu, když už kniha existuje)
function B.LayoutTabs()
    local f=B.frame
    if not f then return end
    local tabs={}
    for i,tab in ipairs(TabList()) do
        local button=f.tabButtons[tab.id] or MakeTab(f,tab)
        f.tabButtons[tab.id]=button
        button.tabX=104+(i-1)*TAB_STEP
        tabs[i]=button
        BookmarkState(button,false)
    end
    f.libraryTabs=tabs
end

-- Pomůcky pro okno modulu: zavřít knihu, posouvat knihu tažením za okno (poloha se uloží jako u kroniky)
local function PanelKit(f)
    return {
        Close=function() f:Hide() end,
        AttachDrag=function(region)
            region:EnableMouse(true); region:RegisterForDrag("LeftButton")
            region:SetScript("OnDragStart",function() if not K.Opt("journalLocked") then f:StartMoving() end end)
            region:SetScript("OnDragStop",function()
                f:StopMovingOrSizing()
                local point,_,relative,x,y=f:GetPoint()
                K.SetOpt("bookPosition",{point,relative,x,y})
            end)
        end,
    }
end

-- Ukáže okno modulu místo stránek kroniky; open = tabulka z K.Open (např. { panel = "bestiary", bestiary = karta }).
-- Okno vznikne až při prvním otevření (Create); chyba modulu kroniku nerozbije, stránky zůstanou.
function B.ShowPanel(id,open)
    local f,panel=B.frame,PanelById(id)
    if not (f and panel) then return false end
    if not panel.frame then
        local ok,frame=pcall(panel.Create,f,PanelKit(f))
        if not ok or type(frame)~="table" then
            if not ok and geterrorhandler then geterrorhandler()(frame) end
            return false
        end
        panel.frame=frame
    end
    B.panel,B.panelBottom=id,tonumber(panel.bottom) or 1024
    B.library,B.legends,B.dejiny,B.svatky=false,false,false,false
    f.pages:Hide()
    for _,other in ipairs(panels) do
        if other~=panel and other.frame then other.frame:Hide() end
    end
    panel.frame:Show()
    if panel.Show then panel.Show(panel.frame,open or {}) end
    for _,button in ipairs(f.libraryTabs) do BookmarkState(button,false) end
    return true
end

function B.HidePanels()
    B.panel=nil
    for _,panel in ipairs(panels) do
        if panel.frame then panel.frame:Hide() end
    end
    if B.frame then B.frame.pages:Show() end
end

function B.RefreshPanel()
    local panel=PanelById(B.panel)
    if panel and panel.frame and panel.Show then panel.Show(panel.frame,{}) end
end

-- Modul jiného addonu jako záložka knihy: { id, title, after = id záložky, za kterou patří,
-- bottom = spodní hrana rámu okna v bodech knihy (záložky z ní visí; bez ní 1024 jako u kroniky),
-- Create(kniha, pomůcky) -> rám okna přes celou knihu (1536 x 1024), Show(rám, open) }
function K.RegisterPanel(spec)
    if type(spec)~="table" or type(spec.id)~="string" or type(spec.Create)~="function" or PanelById(spec.id) then
        return false
    end
    spec.panel=true; spec.title=spec.title or spec.id
    panels[#panels+1]=spec
    B.LayoutTabs()
    return true
end

-- Je kniha otevřená na záložce tohoto modulu?
function K.PanelShown(id)
    return B.frame and B.frame:IsShown() and B.panel==id or false
end

function B.Create()
    local f = CreateFrame("Frame","WowfCZ_KronikaBook",UIParent)
    B.frame=f
    f:SetSize(1536,1024)
    local pos=K.Opt("bookPosition")
    if type(pos)=="table" and pos[1] and pos[2] and type(pos[3])=="number" and type(pos[4])=="number" then
        f:SetPoint(pos[1],UIParent,pos[2],pos[3],pos[4])
    else f:SetPoint("CENTER") end
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true); f:SetMovable(true); f:EnableMouse(true)
    f:SetClampRectInsets(0,0,0,-66)
    local function ClampScale(value)
        local maxScale=math.min(1.5,(UIParent:GetWidth()*.96)/1536,(UIParent:GetHeight()*.96)/1090)
        return math.max(math.min(.45,maxScale),math.min(maxScale,value))
    end
    local function Scale()
        f.bookScale=ClampScale(tonumber(K.Opt('bookScale')) or 1)
        f:SetScale(f.bookScale)
    end
    Scale(); f:RegisterEvent("DISPLAY_SIZE_CHANGED"); f:RegisterEvent("UI_SCALE_CHANGED")
    f:SetScript("OnEvent",Scale)
    -- Stránky knihy (i záhlaví) v jednom rámu: záložka modulu (Bestiář) je schová a ukáže místo nich své okno.
    -- Záložky dole a roh pro změnu velikosti zůstávají na knize.
    local page=CreateFrame("Frame",nil,f)
    page:SetAllPoints(); f.pages=page
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    f.background=Texture(page,faction=="Alliance" and "background_alliance" or "background",0,0,1536,1024,"BACKGROUND")
    f.flag=Texture(page,faction=="Alliance" and "flag_alliance" or "flag_horde",18,0,72,94)
    -- The user-authored Alliance plate already includes its complete banner.
    -- A second flag overlay would cover that artwork with the old emblem.
    if faction=="Alliance" then f.flag:Hide() end
    f.title=Text(page,29,GOLD,1050); Place(f.title,104,11)
    f.title:SetFont(FONT,29,"")
    f.title:SetText("Kronika – "..(UnitName("player") or ""))
    local subtitle=Text(page,20,{.74,.69,.59}); Place(subtitle,104,43)
    subtitle:SetText("Příběhy tvého dobrodružství")
    local drag = Place(CreateFrame("Button",nil,page),94,0,1374,73)
    drag:EnableMouse(true); drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart",function() if not K.Opt("journalLocked") then f:StartMoving() end end)
    drag:SetScript("OnDragStop",function()
        f:StopMovingOrSizing()
        local point,_,relative,x,y=f:GetPoint()
        K.SetOpt("bookPosition",{point,relative,x,y})
    end)
    drag:SetScript("OnClick",function(_,button) if button=="RightButton" then K.OpenOptions() end end)
    drag:RegisterForClicks("RightButtonUp")
    local close=Place(CreateFrame("Button",nil,page),1478,16,40,41)
    f.close=close
    local closeArt=Texture(close,"close",0,0,40,41)
    close.hover=Texture(close,"close",0,0,40,41)
    close.hover:SetBlendMode('ADD'); close.hover:SetAlpha(0)
    close:SetScript('OnEnter',function() close.hover:SetAlpha(.65) end)
    close:SetScript('OnLeave',function() close.hover:SetAlpha(0); closeArt:SetVertexColor(1,1,1) end)
    close:SetScript('OnMouseDown',function() closeArt:SetVertexColor(.7,.7,.7) end)
    close:SetScript('OnMouseUp',function() closeArt:SetVertexColor(1,1,1) end)
    close:SetScript("OnClick",function() f:Hide() end)
    tinsert(UISpecialFrames,"WowfCZ_KronikaBook")
    local navTitle=Text(page,33,INK); Place(navTitle,112,115); navTitle:SetText("Obsah kroniky")
    navTitle:SetFont(FONT,33,"")
    f.libraryTabs,f.tabButtons={},{}
    B.LayoutTabs()
    local search=Place(CreateFrame("EditBox",nil,page),83,159,382,39)
    Texture(search,"search",0,0,382,39,"BACKGROUND")
    search:SetFont(FONT,19,""); search:SetTextColor(.92,.85,.7)
    search:SetAutoFocus(false); search:SetTextInsets(39,10,0,0); search:SetMaxLetters(100)
    search.hint=Text(search,18,{.72,.68,.59}); search.hint:SetPoint("LEFT",39,0)
    search.hint:SetText("Hledat v příbězích…")
    search:SetScript("OnTextChanged",function(self)
        B.query=self:GetText() or ""; search.hint:SetShown(B.query=="")
        if B.query~="" then
            for _,g in ipairs(StoryGroups(B.query,B.status)) do B.closed['z'..g.zone]=false end
        end
        f.nav:SetVerticalScroll(0); B.FillList()
    end)
    search:SetScript("OnEscapePressed",function(self) self:SetText(""); self:ClearFocus() end)
    search:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    f.search=search
    f.filters={}
    for i,filter in ipairs({{"active","Rozepsané",83,104},{"done","Dokončené",193,110},
            {"all","Vše",309,54},{"deferred","Odložené",369,94}}) do
        local b=Button(page,filter[2],filter[3],205,filter[4],34,function()
            if (B.status=="deferred") ~= (filter[1]=="deferred") then
                B.chapter,B.quest,B.zone=nil,nil,nil
                B.ShowChapter()
            end
            B.status=filter[1]; f.nav:SetVerticalScroll(0)
            if B.status~='all' then
                for _,g in ipairs(StoryGroups(B.query,B.status)) do B.closed['z'..g.zone]=false end
            end
            B.FillList()
        end,filter[1]==B.status and "filter_selected" or "filter")
        b.status=filter[1]; f.filters[i]=b
    end
    f.legendCategories={}
    for i,cat in ipairs(LEGEND_CATEGORIES) do
        local b=Button(page,cat[2],cat[3],205,cat[4],34,function()
            B.legendCategory=cat[1]
            B.PickDefaults()
            f.nav:SetVerticalScroll(0); B.FillList(); B.ShowChapter()
        end,"filter")
        Fit(b.label,17,cat[4]-16)
        b.category=cat[1]; b:Hide(); f.legendCategories[i]=b
    end
    f.legendSort={}
    for i,sort in ipairs({{"time","Nejnovější"},{"alpha","Abecedně"}}) do
        local b=Button(page,sort[2],i==1 and 119 or 275,907,148,29,function()
            K.SetOpt("legendSort",sort[1]); f.nav:SetVerticalScroll(0); B.FillList()
        end,"filter")
        b.sort=sort[1]; b:Hide(); f.legendSort[i]=b
    end
    f.nav,f.navChild=Scroll(page,76,259,404,644)
    f.empty=Text(page,20,META,338); Place(f.empty,105,280)
    f.empty:SetText("Zatím zde nejsou žádné kapitoly odpovídající filtru.")
    f.stats=Text(page,18,META); Place(f.stats,155,941)
    f.markAllRead=Button(page,'Označit vše jako přečtené',105,907,350,27,function() K.MarkAllRead() end)
    f.markAllRead.label:SetFont(FONT,15,""); QuietHover(f.markAllRead)
    f.kicker=Text(page,17,META,560); Place(f.kicker,577,109)
    f.heading=Text(page,51,RED,828); Place(f.heading,577,128)
    f.heading:SetHeight(57)
    f.meta=Text(page,22,INK,590); Place(f.meta,577,184)
    f.deferChapter=Button(page,"Odložit",1224,181,224,28,function()
        local id=B.chapter
        if not id then return end
        local restore=K.ChapterDeferred(id)
        if not K.SetChapterDeferred(id,not restore) then return end
        if restore then B.status="all" end
        if restore and K.ChapterStarted(id) then
            B.Open({chapter=id})
        else
            B.chapter,B.quest=nil,nil
            B.ShowChapter(); B.FillList()
        end
    end,"filter")
    f.deferChapter.label:SetFont(FONT,16,""); QuietHover(f.deferChapter); f.deferChapter:Hide()
    local function Read(self)
        -- legenda se zapíše jako přehraná, až ji hráč doposlouchá (K.MarkClipRead -> K.OnReadChanged níže)
        local queued,reason=K.ReadClips(self.clips or {},self.playTitle)
        if not queued and DEFAULT_CHAT_FRAME then
            DEFAULT_CHAT_FRAME:AddMessage("|cffffd100WoWF.cz – Kronika:|r "..(reason or "Přehrávání se nepodařilo spustit."))
        end
    end
    f.play=Button(page,"Přehrát úvod a závěr",1068,96,174,26,Read)
    f.playAll=Button(page,"Přehrát celou kapitolu",1254,96,194,26,Read)
    -- Přehraná legenda se u NPC už nenabízí; tímhle si ji hráč označí, že ji ještě slyšet chce.
    f.unplay=Button(page,"Označit jako nepřehranou",1254,96,194,26,function(self)
        if K.MarkLegendUnplayed then K.MarkLegendUnplayed(self.legend) end
        self:Hide()
    end)
    Fit(f.unplay.label,15,f.unplay:GetWidth()-16)
    QuietHover(f.unplay); f.unplay:Hide()
    for _,button in ipairs({f.play,f.playAll}) do
        local icon=Texture(button,"play",9,6,12,14)
        icon:SetAlpha(.65)
        Fit(button.label,15,button:GetWidth()-34)
        button.label:ClearAllPoints(); button.label:SetPoint("CENTER",8,0)
        QuietHover(button)
    end
    f.timeline,f.timelineChild=Scroll(page,577,220,884,112)
    f.timelineChild:SetHeight(112)
    f.timeline:SetScript("OnMouseWheel",function(self,delta)
        self:SetHorizontalScroll(math.max(0,math.min(self:GetHorizontalScrollRange(),self:GetHorizontalScroll()-delta*165)))
    end)
    f.story,f.storyChild=Scroll(page,577,585,884,351)
    f.illustration=f.storyChild:CreateTexture(nil,"ARTWORK")
    f.intro=Text(f.storyChild,23,INK,870); Place(f.intro,0,0)
    f.intro:SetFont(FONT,22,"")
    f.body=Text(f.storyChild,21,INK,870); Place(f.body,0,35)
    f.bodyRule=Texture(f.storyChild,"divider",0,100,884,19,"BACKGROUND")
    f.card=Place(CreateFrame("Frame",nil,page),577,817,890,118)
    Texture(f.card,"card",0,0,890,118,"BACKGROUND")
    f.card.icon=f.card:CreateTexture(nil,"ARTWORK"); Place(f.card.icon,27,31,70,70)
    f.card.kicker=Text(f.card,18,INK); Place(f.card.kicker,120,12); f.card.kicker:SetText("Rozepsaná stránka")
    f.card.title=Text(f.card,28,RED,550); Place(f.card.title,120,36)
    f.card.title:SetFont(FONT,28,"")
    f.card.note=Text(f.card,19,INK,525); Place(f.card.note,120,72)
    f.card.note:SetHeight(40)
    f.card.action=Button(f.card,"Zobrazit úkol",677,35,180,48,function()
        local q=f.card.quest
        -- Gamepad UI ve Forever převezme herní okno už při otevření, tady v kódu addonu; jeho
        -- zavření ovladačem je pak zablokované a klient zamrzne (stejně řeší Spoken). Jen poradíme.
        local ok,style=pcall(GetCVar,"InputDeviceInterfaceStyle")
        if ok and style=="1" then
            DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Kronika:|r Úkol najdeš v deníku úkolů (otevři ho ovladačem).")
            return
        end
        if QuestMapFrame_OpenToQuestDetails then QuestMapFrame_OpenToQuestDetails(q)
        elseif QuestLog_OpenToQuest then QuestLog_OpenToQuest(q)
        elseif GetQuestLogIndexByID and SelectQuestLogEntry then
            local index=GetQuestLogIndexByID(q)
            if index and index>0 then SelectQuestLogEntry(index); if QuestLogFrame then ShowUIPanel(QuestLogFrame) end end
        end
    end,"quest_button")
    local foot=Text(page,17,META,850); Place(foot,585,943); foot:SetJustifyH("CENTER")
    f.foot=foot
    foot:SetFont(FONT,17,"")
    foot:SetText("Příběh se dopíše s tvým dalším dobrodružstvím…")
    f.pageNumber=Text(page,19,INK,850); Place(f.pageNumber,585,968); f.pageNumber:SetJustifyH("CENTER")
    local grip=CreateFrame('Button',nil,f)
    f.grip=grip
    grip:SetSize(26,26); grip:SetPoint('BOTTOMRIGHT',-7,7)
    grip:SetFrameLevel(f:GetFrameLevel()+10)
    local gripArt='Interface\\ChatFrame\\UI-ChatIM-SizeGrabber'
    grip:SetNormalTexture(gripArt..'-Up')
    grip:SetHighlightTexture(gripArt..'-Highlight')
    grip:SetPushedTexture(gripArt..'-Down')
    local function StopResize()
        if not grip.start then return end
        grip:SetScript('OnUpdate',nil); grip.start=nil
        K.SetOpt('bookScale',f.bookScale)
        local point,_,relative,x,y=f:GetPoint()
        K.SetOpt('bookPosition',{point,relative,x,y})
    end
    grip:SetScript('OnMouseDown',function(self,button)
        if button~='LeftButton' or K.Opt('journalLocked') then return end
        f:StopMovingOrSizing()
        local parentScale=UIParent:GetEffectiveScale()
        local factor=f:GetEffectiveScale()/parentScale
        local x,y=GetCursorPosition()
        self.start={x=x/parentScale,y=y/parentScale,scale=f.bookScale,
            left=f:GetLeft()*factor,top=f:GetTop()*factor}
        self:SetScript('OnUpdate',function()
            if K.Opt('journalLocked') then StopResize(); return end
            local cx,cy=GetCursorPosition()
            local start=self.start
            local dx,dy=cx/parentScale-start.x,cy/parentScale-start.y
            local scale=ClampScale(start.scale+(dx*1536-dy*1024)/(1536*1536+1024*1024))
            f.bookScale=scale; f:SetScale(scale)
            f:ClearAllPoints()
            f:SetPoint('TOPLEFT',UIParent,'BOTTOMLEFT',start.left/scale,start.top/scale)
        end)
    end)
    grip:SetScript('OnMouseUp',StopResize)
    grip:SetScript('OnEnter',function(self)
        GameTooltip:SetOwner(self,'ANCHOR_TOP')
        GameTooltip:SetText('Změnit velikost kroniky')
        GameTooltip:AddLine(K.Opt('journalLocked') and 'Nejprve odemkni polohu kroniky.'
            or 'Táhni za roh. Kniha si zachová poměr stran.',1,1,1,true)
        K.CzechTooltipFont()
        GameTooltip:Show()
    end)
    grip:SetScript('OnLeave',function() GameTooltip:Hide() end)
    f:SetScript('OnHide',StopResize)
    f:SetScript("OnShow",function()
        if B.panel then B.RefreshPanel() else B.FillList(); B.ShowChapter() end
    end)
    f:Hide()
    return f
end

-- Při přepnutí kategorie zobraz jen už přečtenou legendu, aby výběr kategorie neoznačil nový záznam.
function B.PickDefaults()
    if B.legends and B.place and not (B.legendCategory=="place" and K.PlaceHeard(B.place)) then B.place=nil end
    if B.legends and B.place then
        B.legend=nil
    elseif B.legends and (not K.LegendUnlocked(B.legend) or K.LegendCategory(B.legend)~=B.legendCategory) then
        B.legend=nil
        for _,entry in ipairs(K.LegendEntries()) do
            if not entry.unread and K.LegendCategory(entry.id)==B.legendCategory then B.legend=entry.id; break end
        end
        if not B.legend and B.legendCategory=="place" then
            for _,place in ipairs(K.PlaceEntries()) do
                if not place.unread then B.place=place.id; break end
            end
        end
    end
    if B.dejiny and not K.History(B.history) then
        local first=K.HistoryEntries()[1]; B.history=first and first.id
    end
    if B.svatky and not (K.Holiday and K.Holiday(B.holiday)) then
        local first=HolidayEntries("")[1]; B.holiday=first and first.id
    end
end

-- Kapitola, na které se kronika otevře poprvé: rozepsaná v oblasti, kde hráč stojí, jinak naposledy
-- rozepsaná, jinak cokoli z téhle oblasti, jinak první v obsahu.
local function FocusChapter()
    local groups=StoryGroups("","all")
    local here=K.CurrentZone and K.CurrentZone()
    local latest,nearby,first
    for _,g in ipairs(groups) do
        for _,c in ipairs(g.chapters) do
            if #KnownQuests(c.id)>0 then
                first=first or c.id
                if g.zone==here then nearby=nearby or c.id end
                if not K.ChapterFinished(c.id) then
                    if g.zone==here then return c.id end
                    latest=c.id
                end
            end
        end
    end
    return latest or nearby or first or (groups[1] and groups[1].chapters[1] and groups[1].chapters[1].id)
end

-- Obsah při otevření: rozbalená jen oblast a kapitola, které jsou právě vybrané.
local function RevealSelection()
    if B.query~="" then return end
    for key in pairs(B.closed) do
        if key:match('^[zc]') then B.closed[key]=nil end
    end
    local zone=B.zone
    if not zone and B.chapter then
        for _,g in ipairs(StoryGroups("",B.status)) do
            for _,c in ipairs(g.chapters) do
                if c.id==B.chapter then zone=g.zone; break end
            end
            if zone then break end
        end
        B.closed['c'..B.chapter]=false
    end
    if zone then B.closed['z'..zone]=false end
end

function B.Open(open)
    local f=B.frame or B.Create()
    local wasShown=f:IsShown() and B.opened
    if type(open)=="table" and open.panel and PanelById(open.panel) then
        B.opened=true
        f:Show()
        if B.ShowPanel(open.panel,open) then return end
        open=nil
    end
    if type(open)=="number" then open={quest=open} end
    if type(open)=="table" then B.HidePanels() end
    if B.panel then -- bez cíle zůstane kniha na záložce modulu, kde ji hráč nechal
        B.opened=true
        if f:IsShown() then B.RefreshPanel() else f:Show() end
        return
    end
    if type(open)=="table" then
        B.library=open.library==true
        B.legends=open.legend~=nil or open.legends==true or open.notes==true
        B.dejiny=open.history~=nil
        B.svatky=open.holiday~=nil or open.holidays==true
        B.legend,B.history=open.legend or B.legend,open.history or B.history
        B.holiday=open.holiday or B.holiday
        if open.legend then
            B.place=nil
            B.legendCategory=K.LegendCategory(open.legend)
            f.search:SetText("")
        elseif B.legends and (open.available or open.notes) then
            local current=K.LoreContext()
            local found
            for _,group in ipairs({"Postavy","Místo","Předměty v brašnách"}) do
                for _,id in ipairs(current[group] or {}) do
                    if not K.LegendUnlocked(id) then found=id; break end
                end
                if found then break end
            end
            if found then
                B.legendCategory=K.LegendCategory(found)
                B.closed[LegendGroupKey("unread")]=false
                f.search:SetText("")
            end
        end
        B.PickDefaults()
        if B.library then
            local entries=WowfCZBooks and WowfCZBooks.Entries() or {}
            if not entries[B.libraryBook] then
                local keys={}; for key in pairs(entries) do keys[#keys+1]=key end
                table.sort(keys); B.libraryBook=keys[1]
            end
        end
        B.zone=open.zone
        B.quest=open.quest and KnownQuest(open.quest) and open.quest or nil
        B.chapter=open.chapter or (open.quest and K.ChapterOf(open.quest))
        if K.ChapterDeferred(B.chapter) then
            B.status="deferred"
        elseif B.chapter and B.status=="deferred" then
            B.status="all"
        end
    end
    if not B.zone and not K.ChapterDeferred(B.chapter) and (not K.Chapter(B.chapter) or not K.ChapterStarted(B.chapter)) then
        B.chapter=B.status~="deferred" and FocusChapter() or nil
        B.quest=nil
    end
    if type(open)=="table" or not wasShown then RevealSelection() end
    B.opened=true
    f:Show(); B.FillList(); B.ShowChapter()
end

function Journal.Open(open)
    B.Open(open)
    Journal.frame=B.frame
end
function Journal.Toggle()
    if B.frame and B.frame:IsShown() then B.frame:Hide() else Journal.Open() end
end
function Journal.Refresh()
    if B.frame and B.frame:IsShown() and not B.panel then B.FillList(); B.ShowChapter() end
end
K.Open,K.Toggle=Journal.Open,Journal.Toggle
if WowfCZBooks then
    WowfCZBooks.OnChanged=function()
        if B.library and B.frame and B.frame:IsShown() then B.FillList(); B.ShowChapter() end
    end
end
K.OnReadChanged=function()
    if not B.frame then return end
    B.FillList()
    -- otevřená legenda se mezitím doposlouchala (nebo ji hráč vrátil mezi nové): tlačítko podle toho
    local unplay=B.frame.unplay
    if unplay and unplay.legend and B.legends and B.legend==unplay.legend and K.LegendPlayed then
        unplay:SetShown(K.LegendPlayed(unplay.legend))
    end
end
K.OnWorldContextChanged=function()
    if B.legends and B.frame and B.frame:IsShown() then B.FillList() end
end
