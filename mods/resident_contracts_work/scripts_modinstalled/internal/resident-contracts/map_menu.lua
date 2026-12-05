-- Use DF's native map option list for its own rows and append plugin rows as
-- blank options. DF owns the frame, cancel button, shortcut letters, scrolling
-- and every native row/callback; the plugin only draws its appended labels.
--@ module=true
local overlay=require('plugins.overlay')
local widgets=require('gui.widgets')
local gui=require('gui')
local positions=reqscript('internal/resident-contracts/map_position')
local contribute
local session
local pending
local passing_click=false
local passing_key=false
local page_self,replay_native,attach
local function main() return reqscript('resident-contracts') end
local function list() return df.global.game.main_interface.adventure.option_list end
local function direct_context() return df.adventure_interface_option_list_context_type.DIRECT_CLICK end
local coord,same=positions.copy,positions.same
local function row(text,run) return {text=text,run=run} end

function configure(map_actions)
    contribute=map_actions
end

local function still_at(s)
    local a=dfhack.world.getAdventurer()
    if a and a.id==s.actor and same(a.pos,s.origin) then return a end
end

local function self_intact(s)
    local m=list()
    if not s or not m or not m.open or #m.option~=#s.slots then return false end
    if m.context~=direct_context() or not same(m.context_pos,s.pos) then return false end
    for i=0,#m.option-1 do
        if m.option[i]~=s.slots[i+1] then return false end
    end
    return true
end

local function native_context(s,m)
    return m and m.context==direct_context() and same(m.context_pos,s.native_pos)
        and m.context_tmx==s.native_mx and m.context_tmy==s.native_my
        and df.global.window_z==s.view_z
end

local function bind_native(s,m,from_click)
    if m.context~=direct_context() or df.global.window_z~=s.view_z then return false end
    local target=m.context_pos
    if not same(target,s.pos) and not (from_click and target.x==s.pos.x
            and target.y==s.pos.y and target.z==s.pos.z-1) then return false end
    -- On the surface DF may record the tile below the visible cursor. Bind
    -- that raw position only when DF also records this exact clicked pixel cell.
    if from_click and (m.context_tmx~=s.click_x or m.context_tmy~=s.click_y) then return false end
    s.native_pos=coord(target)
    s.native_mx,s.native_my=m.context_tmx,m.context_tmy
    return true
end

local function same_slot(stored,option)
    return option==stored.slot and (not stored.class or tostring(option._type)==stored.class)
        and (not stored.viewed_item or option.item==stored.viewed_item)
end

local function owns_slot(s,option)
    for _,stored in ipairs(s.entries) do
        if same_slot(stored,option) then return true end
    end
end

-- Native hand controls can filter earlier rows. Find the current start of
-- the injected block from the actual slots instead of assuming an ordinal.
local function native_start(s,m)
    m=m or list()
    if not native_context(s,m) or not m.open then return end
    for first=0,#m.option-#s.slots do
        if same_slot(s.entries[1],m.option[first]) then
            for i=2,#s.slots do
                if not same_slot(s.entries[i],m.option[first+i-1]) then return end
            end
            return first
        end
    end
end

function is_open()
    if not session or not dfhack.isMapLoaded() or not still_at(session) then return false end
    if session.mode=='native' then return native_start(session)~=nil end
    return self_intact(session)
end

function owns_option(option)
    return session and owns_slot(session,option) or false
end

local function close_self()
    local s=session
    session=nil
    if not s or s.mode~='self' or not self_intact(s) then return end
    local m=list()
    m.open=false
    for i=#m.option-1,0,-1 do
        local slot=m.option[i]
        m.option:erase(i)
        slot:delete()
    end
    m.scroll_position,m.scrolling=0,false
end

local function remove_appended(s)
    local m=list()
    if not m then return end
    for i=#m.option-1,0,-1 do
        local slot=m.option[i]
        if owns_slot(s,slot) then
            m.option:erase(i)
            slot:delete()
        end
    end
end

function reset()
    if session then
        if session.mode=='native' then remove_appended(session) else close_self() end
    end
    session,pending=nil,nil
end

local function close_foreign_list()
    local m=list()
    if not m.open then return true end
    passing_key=true
    local ok,why=pcall(gui.simulateInput,dfhack.gui.getCurViewscreen(true),'LEAVESCREEN')
    passing_key=false
    if not ok then
        if why then dfhack.printerr(why) end
        return false
    end
    return not list().open
end

-- Drop only this module's rows, then let DF close its own list.
local function seal_native(s)
    local m=list()
    remove_appended(s)
    session=nil
    return not m.open or close_foreign_list()
end

local function view_item_at(s,entry)
    local item=df.item.find(entry.view_item)
    if not item or item.flags.removed or item.flags.garbage_collect then return end
    if not entry.building_id then
        return item.flags.on_ground and not item.flags.hidden and same(item.pos,s.pos) and item or nil
    end
    local building=dfhack.buildings.findAtTile(s.pos)
    if not building or building.id~=entry.building_id then return end
    for _,slot in ipairs(building.contained_items) do
        if slot.item==item then return item end
    end
end

local function set_scroll(m,position)
    m.scroll_position=math.min(position or 0,math.max(0,#m.option-1))
end

local function append_rows(s,m,rows)
    s.slots,s.entries={},{}
    local actor=still_at(s)
    for _,entry in ipairs(rows) do
        local slot
        if entry.view_item then
            local item=view_item_at(s,entry)
            if item then
                slot=df.adventure_option_view_itemst:new()
                slot.item=item
            end
        elseif entry.native_slot then
            slot=entry.native_slot(actor)
        end
        local native=slot~=nil
        if not slot then
            slot=df.adventure_optionst:new()
            if entry.view_item or entry.native_slot then
                entry={text='The item is no longer here.',read_only=true}
            end
        end
        slot.option_list_context=m.context
        m.option:insert('#',slot)
        s.slots[#s.slots+1]=slot
        s.entries[#s.entries+1]={entry=entry,native=native,slot=slot,
            class=slot._type and tostring(slot._type),viewed_item=entry.view_item and slot.item}
    end
end

page_self=function(s,rows,back,scroll,return_on_escape)
    local m=list()
    if m.open or #m.option~=0 or not still_at(s) then return end
    local options={}
    for i,entry in ipairs(rows) do options[i]=entry end
    if back then options[#options+1]=row('Back',back) end
    if #options==0 then return end
    m.context=direct_context()
    m.context_pos:assign(s.pos)
    m.context_tmx,m.context_tmy=s.mx,s.my
    m.scrolling,m.doing_pickup_amount=false,false
    local page={mode='self',actor=s.actor,origin=s.origin,pos=s.pos,mx=s.mx,my=s.my,owner=s.owner,
        back=return_on_escape and back or nil,open_x=s.open_x,open_y=s.open_y,open_time=s.open_time}
    page.reopen=function(position) return page_self(s,rows,back,position,return_on_escape) end
    append_rows(page,m,options)
    set_scroll(m,scroll)
    session=page
    m.open=true
    return true
end

local function build_rows(s,native_options)
    local a=still_at(s)
    if not a or not dfhack.maps.isTileVisible(s.pos) then return end
    local book=main().get_book(a)
    if not book then return end
    local rows={}
    local function back() replay_native(s) end
    local function open(children,parent) return page_self(s,children,parent,nil,true) end
    if contribute then
        contribute(rows,a,book,{pos=s.pos,native_options=native_options,open=open,back=back,current=function() return still_at(s) end})
    end
    return rows
end

-- Replay the original click at the original map tile, even if the mouse
-- has since moved to a menu row. DF creates and owns this second list.
local function native_actions(s)
    local gps=df.global.gps
    local input={gps.mouse_x,gps.mouse_y,gps.precise_mouse_x,gps.precise_mouse_y}
    local tile_size=gps.viewport_zoom_factor//4
    local x=(s.pos.x-df.global.window_x)*tile_size+tile_size//2
    local y=(s.pos.y-df.global.window_y)*tile_size+tile_size//2
    if df.global.window_z~=s.view_z or x<0 or y<0 or x>=gps.screen_pixel_x or y>=gps.screen_pixel_y then return end
    gps.precise_mouse_x,gps.precise_mouse_y=x,y
    gps.mouse_x,gps.mouse_y=x//gps.tile_pixel_x,y//gps.tile_pixel_y
    s.click_x,s.click_y=gps.mouse_x,gps.mouse_y
    passing_click=true
    local ok,why=pcall(gui.simulateInput,dfhack.gui.getCurViewscreen(true),'_MOUSE_R')
    passing_click=false
    gps.mouse_x,gps.mouse_y,gps.precise_mouse_x,gps.precise_mouse_y=table.unpack(input)
    if not ok then dfhack.printerr(why) end
end

replay_native=function(s)
    pending=s
    dfhack.timeout(1,'frames',function()
        if pending~=s then return end
        if not dfhack.isMapLoaded() or not still_at(s)
                or not dfhack.gui.matchFocusString('dungeonmode/Default') then
            pending=nil
            return
        end
        native_actions(s)
        dfhack.timeout(1,'frames',function() attach(s,0) end)
    end)
end

local function start_merge(s)
    local m=list()
    if not m.open or not native_context(s,m) then return false end
    if not still_at(s) then return false end
    local rows=build_rows(s,m.option)
    if not rows or #rows==0 then return false end
    local kinds=df.adventure_option_type
    if kinds then
        local visible_items={}
        for _,slot in ipairs(m.option) do
            if slot:getType()==kinds.VIEW_ITEM then
                local item=slot:getItem()
                if item then visible_items[item.id]=true end
            end
        end
        for i=#rows,1,-1 do
            if visible_items[rows[i].view_item] then table.remove(rows,i) end
        end
    end
    if #rows==0 then return false end
    s.first=#m.option
    append_rows(s,m,rows)
    if s.restore_scroll then set_scroll(m,s.restore_scroll);s.restore_scroll=nil end
    s.mode='native'
    s.bounds=nil
    session=s
    return true
end

attach=function(s,attempt)
    if pending~=s then return end
    if not dfhack.isMapLoaded() or not still_at(s) then pending=nil;return end
    local m=list()
    if m.open then
        pending=nil
        if bind_native(s,m,true) then start_merge(s) end
        return
    end
    if attempt<3 then
        dfhack.timeout(1,'frames',function() attach(s,attempt+1) end)
        return
    end
    pending=nil
    if not dfhack.gui.matchFocusString('dungeonmode/Default') then return end
    -- A tile with no native actions can still have valid plugin actions.
    local rows=build_rows(s)
    if rows and #rows>0 then
        page_self(s,rows,nil,s.restore_scroll)
    end
end

-- A rebuilt native list loses the appended pointers. Re-append once or twice,
-- then leave the native list alone instead of deleting anything DF owns.
local function refresh()
    local s=session
    if not s then return end
    if s.mode=='self' then
        if not self_intact(s) then session=nil
        elseif not still_at(s) then close_self() end
        return
    end
    local m=list()
    if still_at(s) then
        local first=native_start(s,m)
        if first then s.first=first;return end
    end
    if m.doing_pickup_amount and native_context(s,m) then return end
    remove_appended(s)
    session=nil
    if m.open and native_context(s,m) and still_at(s) and (s.rebuilds or 0)<2 then
        s.rebuilds=(s.rebuilds or 0)+1
        start_merge(s)
    end
end

local function option_at(s,screen_row)
    local m=list()
    if m.doing_pickup_amount then return end
    local index=m.scroll_position+screen_row-1
    local first=s.mode=='native' and s.first or 0
    local stored=s.entries[index-first+1]
    if stored and same_slot(stored,m.option[index]) then return stored end
end

-- Ownership lets a caller release a staged workshop job if DF closes or
-- replaces its material picker (including its native Cancel button).
function choices_active(owner)
    return session and session.owner==owner and is_open() or false
end

function dismiss_choices(owner)
    if session and session.owner==owner then
        if session.mode=='native' then seal_native(session) else close_self() end
    end
end

function open_choices(a,rows,back,owner,pos)
    if not a or not dfhack.isMapLoaded() then return end
    local w,h=dfhack.screen.getWindowSize()
    local s={actor=a.id,origin=coord(a.pos),pos=coord(pos or a.pos),mx=w//2,my=h//2,owner=owner}
    if owner then
        s.open_x,s.open_y=dfhack.screen.getMousePos()
        s.open_time=dfhack.getTickCount()
    end
    return page_self(s,rows,back)
end

function open_workshop(a)
    local b=dfhack.buildings.findAtTile(a.pos)
    if not b or (b:getType()~=df.building_type.Workshop and b:getType()~=df.building_type.Furnace) then return end
    local w,h=dfhack.screen.getWindowSize()
    return open_at(a,a.pos,w//2,h//2)
end

function open_at(a,pos,mx,my)
    if not a or not pos or not dfhack.maps.isValidTilePos(pos) or not dfhack.maps.isTileVisible(pos) then return end
    local w,h=dfhack.screen.getWindowSize()
    local s={actor=a.id,origin=coord(a.pos),pos=coord(pos),mx=mx or w//2,my=my or h//2,
        view_z=df.global.window_z}
    local m=list()
    if m.open then
        if is_open() then return session.mode=='native' and same(session.pos,pos) end
        return bind_native(s,m,false) and start_merge(s)
    end
    if not dfhack.gui.matchFocusString('dungeonmode/Default') then return false end
    replay_native(s)
    return true
end

Menu=defclass(Menu,overlay.OverlayWidget)
Menu.ATTRS{desc='Vehicle, workshop and farm actions on the adventure map',default_enabled=true,
    viewscreens={'dungeonmode/Default','dungeonmode/OptionList'},fullscreen=true,frame={l=0,t=0,r=0,b=0}}
function Menu:preUpdateLayout(parent) self.frame={l=0,t=0,w=parent.width,h=parent.height} end
function Menu:init()
    local lines={}
    for i=1,20 do lines[i]=widgets.Panel{view_id='line'..i,visible=false,
        subviews={widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,t=0,h=1},auto_height=false}}} end
    self:addviews{widgets.Window{view_id='captions',frame_title='Adventure cart',visible=false,
        frame_style=false,frame_background=false,frame_inset=0,draggable=false,frame={l=0,t=0,r=0,b=0},subviews=lines},
        widgets.Window{view_id='workshop_tip',visible=false,frame_title='Required materials',
            frame_style=gui.FRAME_THIN,frame_background=COLOR_BLACK,frame_inset=0,draggable=false,
            frame={l=0,t=0,w=26,h=3}}}
end

-- The game chooses the side of the pointer and moves its menu near screen
-- edges. Locate the first shortcut on the actual rendered button, once per
-- layout. All rows use identical, three-line native buttons.
local function locate(w,h)
    local key=dfhack.screen.getKeyDisplay(df.interface_key.OPTION1):byte()
    local graphics=dfhack.screen.inGraphicsMode()
    local fill=dfhack.screen.findGraphicsTile('INTERFACE_BITS',1,8)
    for y=1,h-1 do
        for x=7,w-2 do
            local p=dfhack.screen.readTile(x,y)
            if p and p.ch==key then
                local left=dfhack.screen.readTile(x-7,y)
                local n=dfhack.screen.readTile(x+1,y)
                local before=dfhack.screen.readTile(x-1,y)
                if before and (before.ch==0 or before.ch==32) and n and (n.ch==0 or n.ch==32)
                        and left and (not graphics or p.tile==fill or (p.tile and p.tile==n.tile and left.tile~=n.tile)) then
                    local right=math.min(w-1,x+61)
                    if graphics and n.tile then
                        for j=x+2,right do
                            local t=dfhack.screen.readTile(j,y)
                            if not t or t.tile~=n.tile then right=j-1;break end
                        end
                    end
                    return {x=x-7,y=y-1,r=right}
                end
            end
        end
    end
end

local function mouse_row(bounds)
    local x,y=dfhack.screen.getMousePos()
    if not x or not bounds or x<bounds.x or x>bounds.r or y<bounds.y then return end
    local index=(y-bounds.y)//3+1
    local shortcut=df.interface_key['OPTION'..index]
    if not shortcut then return end
    local marker=dfhack.screen.readTile(bounds.x+7,bounds.y+3*(index-1)+1)
    if marker and marker.ch==dfhack.screen.getKeyDisplay(shortcut):byte() then return index end
end

local function show_tip(window,s,w,h,parent)
    local index=mouse_row(s.bounds)
    local stored=index and option_at(s,index)
    local entry=stored and stored.entry
    window.visible=false
    if not entry or not entry.tooltip then return end
    if not entry.description then
        entry.description=type(entry.tooltip)=='function' and entry.tooltip() or entry.tooltip
    end
    local lines=entry.description
    if not lines or #lines==0 then return end
    local text=table.concat(lines,'\n')
    local width=25
    for _,line in ipairs(lines) do width=math.max(width,#line+6) end
    width=math.min(width,42,w-2)
    if width<10 then return end
    local heights,height={},2
    for i,line in ipairs(lines) do
        heights[i]=math.min(h-height,#line:wrap(width-6,{return_as_table=true}))
        height=height+heights[i]
    end
    local b=s.bounds
    local x,y=b.r+1,b.y+3*(index-1)
    if x+width>w then x=b.x-width end
    if x<0 then
        x=math.min(b.x,w-width)
        local m=list()
        local below=math.min(h,b.y+3*(#m.option-m.scroll_position))
        y=below+height<=h and below or math.max(0,b.y-height)
    end
    y=math.min(y,h-height)
    local frame=window.frame
    if window.material_text~=text or frame.l~=x or frame.t~=y or frame.w~=width or frame.h~=height then
        window.frame={l=x,t=y,w=width,h=height}
        window.material_text=text
        local top=0
        for i,line in ipairs(lines) do
            local id='material_'..i
            local row=window.subviews[id]
            if not row then
                row=widgets.Panel{view_id=id,subviews={
                    widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,t=0,b=0},auto_height=false}}}
                window:addviews{row}
            end
            row.frame={l=1,r=0,t=top,h=heights[i]}
            row.subviews.rc_text.text_to_wrap=line
            row.visible=heights[i]>0
            top=top+heights[i]
        end
        for i=#lines+1,#window.subviews do window.subviews[i].visible=false end
        window:updateLayout(parent)
    end
    window.visible=true
end

function Menu:onRenderBody()
    refresh()
    local panel=self.subviews.captions
    local tip=self.subviews.workshop_tip
    panel.visible=is_open() and not list().doing_pickup_amount or false
    if not panel.visible then tip.visible=false;return end
    local s=session
    local w,h=dfhack.screen.getWindowSize()
    local b=s.bounds
    local marker=b and dfhack.screen.readTile(b.x+7,b.y+1)
    if s.w~=w or s.h~=h or not marker or marker.ch~=dfhack.screen.getKeyDisplay(df.interface_key.OPTION1):byte() then
        s.bounds=locate(w,h);s.w,s.h=w,h
    end
    for i=1,20 do
        local line=panel.subviews['line'..i]
        local stored=option_at(s,i)
        local entry=stored and not stored.native and stored.entry
        local y=s.bounds and s.bounds.y+3*(i-1)+1
        local marker=y and y<h and dfhack.screen.readTile(s.bounds.x+7,y)
        local shortcut=df.interface_key['OPTION'..i]
        line.visible=entry and marker and shortcut and marker.ch==dfhack.screen.getKeyDisplay(shortcut):byte() or false
        if line.visible then
            local b2=s.bounds
            local f={l=b2.x+9,t=b2.y+3*(i-1)+1,w=math.max(1,b2.r-b2.x-9),h=1}
            local label=line.subviews.rc_text
            if label.text_to_wrap~=entry.text or line.frame.l~=f.l or line.frame.t~=f.t or line.frame.w~=f.w then
                line.frame=f;label.text_to_wrap=entry.text;line:updateLayout(panel.frame_body)
            end
            if entry.icon then
                dfhack.screen.paintTile({tile=entry.icon.tile,ch=entry.icon.ch,fg=COLOR_WHITE},b2.x+4,f.t)
            end
        end
    end
    show_tip(tip,s,w,h,self.frame_body)
end

function Menu:onInput(keys)
    if passing_click or passing_key or not dfhack.isMapLoaded() then return false end
    refresh()
    if is_open() then
        local s=session
        local m=list()
        if m.doing_pickup_amount then return false end
        if keys.LEAVESCREEN and s.back then
            close_self()
            if still_at(s) then s.back() end
            return true
        end
        local n
        for i=1,20 do if keys['OPTION'..i] then n=i;break end end
        if not n and keys._MOUSE_L then
            -- The second click on the workshop recipe must not dismiss the
            -- newly opened material picker or select an unreviewed input.
            if s.open_time then
                local x,y=dfhack.screen.getMousePos()
                local elapsed=(dfhack.getTickCount()-s.open_time)&0xffffffff
                if x==s.open_x and y==s.open_y and elapsed<=widgets.getDoubleClickMs() then return true end
                s.open_time=nil
            end
            n=mouse_row(s.bounds)
        end
        local stored=n and option_at(s,n)
        if not stored then return false end -- DF handles native rows and scrolling.
        local entry=stored.entry
        if entry.read_only then return true end
        if stored.native then
            local actor=still_at(s)
            local valid=actor and (entry.view_item and view_item_at(s,entry)==stored.slot.item
                or entry.native_slot and entry.native_slot(actor,stored.slot))
            if valid then return false end -- DF executes its own real option, including pickup amount.
            if s.mode=='native' then seal_native(s) else close_self() end
            return true
        end
        local reopen
        if s.mode=='native' then
            s.restore_scroll=m.scroll_position
            if not seal_native(s) then return true end
            reopen=function() replay_native(s) end
        else
            local scroll=m.scroll_position
            close_self()
            reopen=function() s.reopen(scroll) end
        end
        if still_at(s) and entry.run then entry.run(reopen) end
        return true
    end
    if keys._MOUSE_R and not list().open and dfhack.gui.matchFocusString('dungeonmode/Default') then
        local x,y=dfhack.screen.getMousePos()
        local a=dfhack.world.getAdventurer()
        local pos=dfhack.gui.getMousePos()
        if x and a and pos and dfhack.maps.isValidTilePos(pos) and dfhack.maps.isTileVisible(pos) then
            local s={actor=a.id,origin=coord(a.pos),pos=coord(pos),mx=x,my=y,
                click_x=x,click_y=y,view_z=df.global.window_z}
            pending=s
            -- Let DF open the native list for this click, then append above it.
            dfhack.timeout(1,'frames',function() attach(s,0) end)
            return false
        end
    end
    return false
end
