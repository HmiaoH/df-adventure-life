--@ module=true
local overlay=require('plugins.overlay')
local widgets=require('gui.widgets')
local economy=reqscript('internal/resident-contracts/adventure_economy')
local station=reqscript('internal/resident-contracts/freight_station')
local goods=reqscript('internal/resident-contracts/freight_goods')
local sites=reqscript('internal/resident-contracts/world_sites')
local grade_names={'ordinary','well-crafted','finely-crafted','superior','exceptional','masterwork'}
local selected_book,selected_owner,selected_id

local function active_job(world,id,owner)
    local job=world.jobs[tostring(id)]
    if job and job.owner==owner and job.phase=='hauling' and job.dock and job.dock.delivery then return job end
end

-- The map can render before the card, or while the card overlay is disabled.
-- Always resolve a signed, still-outstanding entry in the current actor's book.
function selected_job(book,owner)
    if not book or not owner or not book.freight_journal or #book.freight_journal==0 then return end
    local world=economy.get_state()
    if not world then return end
    local first
    for _,id in ipairs(book.freight_journal) do
        local job=active_job(world,id,owner)
        if job then
            if book==selected_book and owner==selected_owner and id==selected_id then return job end
            first=first or job
        end
    end
    return first
end

function sheets(book,actor,site)
    local result={}
    if not book or not actor or not book.freight_journal or #book.freight_journal==0 then return result end
    local world=economy.get_state()
    if not world then return result end
    for _,id in ipairs(book.freight_journal) do
        local job=active_job(world,id,actor.hist_figure_id)
        if job then
            local dock=job.dock.delivery
            local at=site and site.id==job.dest and station.arrived(dock,actor)
            result[#result+1]={job=job,arrived=not not at}
        end
    end
    return result
end

function lines(sheet,actor)
    local job=sheet.job
    local site=df.world_site.find(job.dest)
    local name=site and dfhack.df2utf(sites.name(site)) or tostring(job.dest)
    local rows={('Freight for %s'):format(name)}
    if sheet.arrived then
        rows[#rows+1]='You have reached the delivery place.'
        local directions=station.directions(actor,job.dock.delivery):gsub('^the ','')
        rows[#rows+1]=('Delivery at %s'):format(directions)
    end
    if job.procurement then rows[#rows+1]=('Money for the shops: %d'):format(job.purchase_budget) end
    for _,row in ipairs(job.rows) do
        local grade=grade_names[(row.quality or 0)+1] or ''
        rows[#rows+1]=('Cargo: %d %s %s'):format(row.count,grade,goods.label(row.good))
        if row.unit_price then
            rows[#rows+1]=('At %s, %d each (%d total)'):format(row.shop.label,row.unit_price,row.count*row.unit_price)
        end
    end
    return rows
end

Manifest=defclass(Manifest,overlay.OverlayWidget)
Manifest.ATTRS{desc='Show the current freight manifest and delivery place',default_enabled=true,
    viewscreens={'dungeonmode/Default','dungeonmode/Travel'},fullscreen=true,frame={l=0,t=0,r=0,b=0}}

local function label(id,height,color)
    return widgets.Panel{view_id=id,frame_title='Freight manifest',frame={l=1,r=1,t=0,h=height},visible=false,
        subviews={widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,h=height},auto_height=false,
            text_to_wrap='',text_pen=dfhack.pen.parse{fg=color,bg=COLOR_BLACK}}}}
end

function Manifest:init()
    local card=widgets.Window{view_id='manifest',frame_title='Freight manifest',frame={r=1,t=6,w=43,h=1},
        visible=false,frame_style=false,frame_inset=0,draggable=false,resizable=false,
        frame_background=dfhack.pen.parse{ch=32,fg=COLOR_WHITE,bg=COLOR_BLACK}}
    for i=1,10 do card:addviews{label('line'..i,2,i==1 and COLOR_YELLOW or COLOR_WHITE)} end
    card:addviews{label('pages',1,COLOR_LIGHTCYAN)}
    self:addviews{card}
end

function Manifest:preUpdateLayout(parent)
    self.frame={l=0,t=0,w=parent.width,h=parent.height}
    self.subviews.manifest.frame.w=math.max(16,math.min(49,parent.width//2))
end

local function set_line(panel,text,top,height)
    if text==nil then panel.visible=false;return end
    panel.visible=true
    local changed=panel.frame.t~=top or panel.frame.h~=height
    panel.frame.t,panel.frame.h=top,height
    local view=panel.subviews.rc_text
    text=dfhack.utf2df(text)
    if view.text_to_wrap~=text then view.text_to_wrap=text;changed=true end
    if changed then panel:updateLayout() end
end

function Manifest:onRenderBody()
    local card=self.subviews.manifest
    if not dfhack.isWorldLoaded() or not dfhack.world.isAdventureMode() or
            not (dfhack.gui.matchFocusString('dungeonmode/Default') or dfhack.gui.matchFocusString('dungeonmode/Travel')) then
        card.visible=false;return
    end
    local now=dfhack.getTickCount()
    local book,owner=reqscript('resident-contracts').current_book()
    if not book or not book.freight_journal or #book.freight_journal==0 then card.visible=false;return end
    local adventurer=dfhack.world.getAdventurer()
    local actor=adventurer or {hist_figure_id=owner}
    if self.book~=book or self.owner~=owner then self.book,self.owner,self.last_arrival,self.refresh=book,owner,nil,nil end
    if not self.refresh or now<self.refresh or now-self.refresh>=180 then
        self.refresh=now
        local available=sheets(book,actor,adventurer and sites.local_site(adventurer))
        local selected,arrival=1,nil
        for i,sheet in ipairs(available) do
            if book==selected_book and owner==selected_owner and sheet.job.id==selected_id then selected=i end
            if sheet.arrived and not arrival then arrival=i end
        end
        local arrived_id=arrival and available[arrival].job.id
        if arrived_id and self.last_arrival~=arrived_id then selected=arrival end
        self.last_arrival=arrived_id
        self.sheets,self.page=available,selected
        if available[selected] then
            selected_book,selected_owner,selected_id=book,owner,available[selected].job.id
            self.text=lines(available[selected],actor)
        end
    end
    if not self.sheets or #self.sheets==0 then card.visible=false;return end
    card.visible=true
    local width,height=dfhack.screen.getWindowSize()
    local native_cards=#df.global.game.main_interface.adventure.journal_outliner.agreement_entry
    -- DF 53.17 places its first quest card at row 8. Each card occupies six
    -- rows of the rightmost 31 columns. Keep both manifests readable.
    local below=native_cards>0 and 9+6*native_cards or 6
    local page_count=#self.sheets
    local show_pages=page_count>1
    local room=math.max(1,height-8-(show_pages and 1 or 0))
    local line_width=math.max(1,card.frame.w-5)
    local top,heights=0,{}
    for i,text in ipairs(self.text) do
        heights[i]=#text>line_width and room-top>#self.text-i+1 and 2 or 1
        top=top+heights[i]
    end
    local wanted=top+(show_pages and 1 or 0)
    local inset=1
    if below+wanted>height-1 and width>=card.frame.w+33 then inset,below=33,6 end
    below=math.max(0,math.min(below,height-wanted-1))
    if card.frame.h~=wanted or card.frame.r~=inset or card.frame.t~=below then
        card.frame.h,card.frame.r,card.frame.t=wanted,inset,below
        card:updateLayout(self.frame_body)
    end
    top=0
    for i=1,10 do
        set_line(card.subviews['line'..i],self.text[i],top,heights[i] or 1)
        top=top+(heights[i] or 0)
    end
    local caption=show_pages and ('Manifest %d of %d - next'):format(self.page,page_count) or nil
    set_line(card.subviews.pages,caption,top,1)
end

function Manifest:onInput(keys)
    local card=self.subviews.manifest
    if not card.visible or not self.sheets or #self.sheets<2 then return false end
    local over=card:getMouseFramePos()
    local next_page=over and (keys._MOUSE_WHEEL_DOWN or keys._MOUSE_L and card.subviews.pages:getMouseFramePos())
    if not next_page and not (over and keys._MOUSE_WHEEL_UP) then return false end
    local index=(self.page-1+(next_page and 1 or -1))%#self.sheets+1
    selected_book,selected_owner,selected_id=self.book,self.owner,self.sheets[index].job.id
    self.refresh=nil
    return true
end
