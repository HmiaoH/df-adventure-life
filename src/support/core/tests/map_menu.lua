-- The native map list owns its rows; the plugin appends and releases only its own.
local function position(x,y,z)
    return {x=x,y=y,z=z,assign=function(self,p) self.x,self.y,self.z=p.x,p.y,p.z end}
end

local entries={}
local option_vector=setmetatable({
    insert=function(_,_,item) entries[#entries+1]=item end,
    erase=function(_,index) table.remove(entries,index+1) end,
},{
    __len=function() return #entries end,
    __index=function(_,index) return entries[index+1] end,
})
local option_list={open=false,context=0,context_pos=position(0,0,0),option=option_vector,
    context_tmx=0,context_tmy=0,scroll_position=0,scrolling=false,doing_pickup_amount=false}
local ai={option_list=option_list,attack={},aim_projectile={},jump={},create={},abilities={},perform={},inventory={}}
local actor={id=1,hist_figure_id=32,pos=position(10,11,2),inventory={},status2={limbs_grasp_count=2}}
local target=position(11,11,2)
local journal={handcart={id=70},draft_cart={item_id=70}}
local hits={}
local function clear_hits() for i=#hits,1,-1 do hits[i]=nil end end
local lead_calls,lead_resets,native_clicks=0,0,0
local frames={}
local next_frame=0
local animal={}
local is_leading=false
local enabled={}
local items={}

local function clear_entries()
    for i=#entries,1,-1 do entries[i]=nil end
end
local function native_option()
    return {is_native=true,delete=function(self) self.deleted=true end}
end
local function open_native(pos,count)
    clear_entries()
    option_list.open=true
    option_list.context=1
    option_list.context_pos:assign(pos or target)
    option_list.context_tmx,option_list.context_tmy=55,12
    option_list.scroll_position=0
    local slots={}
    for i=1,count or 2 do
        local option=native_option()
        option_list.option:insert('#',option)
        slots[#slots+1]=option
    end
    return slots
end
local function rebuild_native(pos,count)
    return open_native(pos,count)
end
local function close_native()
    option_list.open=false
    clear_entries()
end

local function provider(name)
    return {add_rows=function(rows,a,p)
        assert(a==actor and p.x==target.x and p.y==target.y and p.z==target.z)
        rows[#rows+1]={text=name,run=function() hits[#hits+1]=name end}
    end}
end

local lead=provider('lead_animal')
lead.current=function(a) assert(a==actor);return is_leading and animal or nil end
lead.update=function(a) lead_calls=lead_calls+1;return lead.current(a) end
lead.reset=function() lead_resets=lead_resets+1 end
lead.release_message=function(a) assert(a==animal);return 'Stop leading the donkey first.' end

local modules={
    components={enabled=function(name) return enabled[name] or false end},
    feedback={show=function(message) hits[#hits+1]=message end},
    lead_animal=lead,
    husbandry=provider('husbandry'),
    site_menu=provider('site_menu'),
    dig_menu=provider('dig_menu'),
    furniture=provider('furniture'),
    beekeeping=provider('beekeeping'),
    books=provider('books'),
}
local option={new=function() return {delete=function(self) self.deleted=true end} end}
local env=setmetatable({
    df={
        global={game={main_interface={adventure=ai}},adventure={menu=1},window_x=0,window_y=0,window_z=2,
            gps={mouse_x=55,mouse_y=12,precise_mouse_x=551,precise_mouse_y=125,viewport_zoom_factor=40,
                tile_pixel_x=10,tile_pixel_y=10,screen_pixel_x=1000,screen_pixel_y=300}},
        ui_advmode_menu={Default=1,Build=2,Travel=3,TravelSleep=4},
        inv_item_role_type={Weapon=1,Hauled=2},
        item={find=function(id) return items[id] end},
        adventure_optionst=option,adventure_option_view_itemst=option,
        adventure_interface_option_list_context_type={DIRECT_CLICK=1},
    },
    dfhack={
        gui={getMousePos=function() return target end,getCurViewscreen=function() return ai end,
            matchFocusString=function(s) return s=='dungeonmode/Default' end},
        world={getAdventurer=function() return actor end,isAdventureMode=function() return true end},
        maps={isValidTilePos=function() return true end,isTileVisible=function() return true end},
        screen={getMousePos=function() return 55,12 end,getWindowSize=function() return 100,30 end,
            getKeyDisplay=function() return 'a' end,inGraphicsMode=function() return false end,
            findGraphicsTile=function() end,readTile=function() end,paintTile=function() end},
        isMapLoaded=function() return true end,isWorldLoaded=function() return true end,
        getTickCount=function() return 1000 end,
        timeout=function(delay,unit,callback)
            assert(delay==1 and unit=='frames')
            next_frame=next_frame+1
            frames[next_frame]=callback
            return next_frame
        end,
    },
    defclass=function() return {ATTRS=function() end} end,
},{__index=_G})
env.require=function(name)
    if name=='gui' then
        return {simulateInput=function(screen,key)
            assert(screen==ai)
            if key=='LEAVESCREEN' then
                close_native()
                return
            end
            assert(key=='_MOUSE_R')
            local gps=env.df.global.gps
            assert(gps.precise_mouse_x==115 and gps.precise_mouse_y==115)
            native_clicks=native_clicks+1
            open_native(target,2)
        end}
    end
    assert(name=='plugins.overlay' or name=='gui.widgets',name)
    return {}
end
local function load_module(name)
    local module=setmetatable({},{__index=env})
    assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',module))()
    return module
end
local main={get_book=function(a) assert(a==actor);return journal end}
env.reqscript=function(path)
    if path=='resident-contracts' then return main end
    local name=path:match('[^/]+$')
    assert(modules[name],'Optional or unexpected script requested: '..path)
    return modules[name]
end
for _,name in ipairs{'map_position','map_menu','hands','hand_controls'} do modules[name]=load_module(name) end
local map,hands,controls=modules.map_menu,modules.hands,modules.hand_controls
local function select_row(n) return map.Menu:onInput({['OPTION'..n]=true}) end
local function run_frame()
    local id,callback=next(frames)
    assert(id and callback,'a frame callback was expected')
    frames[id]=nil
    callback()
end
local function run_frames(n)
    for _=1,n or 1 do run_frame() end
end
local function right_click(pos)
    local result=map.Menu:onInput({_MOUSE_R=true})
    if not option_list.open then open_native(pos or target,2) end
    return result
end
local function close_and_refresh()
    close_native()
    map.Menu:onInput({})
end

assert(not controls.Controls:onInput({A_ATTACK=true}))
controls.configure_lead(lead)
is_leading=true
assert(hands.led_animal(actor)==animal)
assert(controls.Controls:onInput({A_ATTACK=true}) and hits[#hits]=='Stop leading the donkey first.')
assert(not controls.Controls:onInput({A_MOVE_E=true}))
ai.perform.open=true
controls.Controls:overlay_onupdate()
assert(not ai.perform.open and lead_calls==1)
controls.reset()
assert(lead_resets==1)
is_leading=false
controls.configure_lead(nil)
assert(not hands.led_animal(actor))
clear_hits()

map.configure(function(rows,adv,_,context)
    assert(adv==actor and context.pos.x==target.x and context.pos.y==target.y)
    for _,name in ipairs({'site_menu','dig_menu','furniture','beekeeping'}) do
        if enabled[name] then modules[name].add_rows(rows,adv,context.pos) end
    end
    if enabled.husbandry then
        modules.husbandry.add_rows(rows,adv,context.pos)
        modules.lead_animal.add_rows(rows,adv,context.pos)
    end
    if enabled.books then modules.books.add_rows(rows,adv,context.pos) end
end)

-- No plugin rows: native rows stay untouched and no merge is installed.
assert(not right_click() and option_list.open)
run_frame()
assert(#entries==2 and not map.is_open())
close_and_refresh()

-- Native merge appends only plugin rows and maps their shortcut keys.
enabled.site_menu=true
assert(not right_click() and option_list.open)
local native1,native2=entries[1],entries[2]
run_frame()
assert(#entries==3 and map.is_open())
assert(entries[1]==native1 and entries[2]==native2)
assert(not select_row(1),'a native row must keep its native callback')
assert(#hits==0 and #entries==3 and not native1.deleted)
assert(select_row(3) and hits[1]=='site_menu')
assert(native1.deleted==nil and native2.deleted==nil,'native rows must never be deleted by the plugin')
assert(#entries==0 and not map.is_open())

-- DF 53.17 can build its native menu from the tile beneath the surface
-- cursor while the native actions still refer to surface items and units.
clear_hits()
assert(not right_click(position(target.x,target.y,target.z-1)))
option_list.context_tmx=option_list.context_tmx+1
run_frame()
assert(#entries==2 and not map.is_open(), 'a different mouse cell must not be treated as the native surface list')
close_and_refresh()
assert(not right_click(position(target.x,target.y,target.z-1)))
local surface_native=entries[1]
run_frame()
assert(#entries==3 and map.is_open() and entries[1]==surface_native,
    'the z-level from the matched native list must not suppress surface extension rows')
assert(select_row(3) and hits[1]=='site_menu' and not surface_native.deleted)

-- Scrolling shifts which native index a shortcut selects; plugin rows follow.
clear_hits()
enabled.husbandry=true
assert(not right_click())
run_frame()
assert(#entries==5 and map.is_open())
option_list.scroll_position=1
assert(select_row(2) and hits[1]=='site_menu')
assert(not right_click())
run_frame()
option_list.scroll_position=1
assert(select_row(3) and hits[2]=='husbandry')
close_and_refresh()
enabled.husbandry=false

-- A plugin row that opens a child list replaces the merged top level with the
-- existing child page and still leaves every native row alone.
clear_hits()
local child_hit=false
map.configure(function(rows,adv,_,context)
    rows[#rows+1]={text='Tend farm',run=function()
        context.open({{text='child action',run=function() child_hit=true end}},nil)
    end}
end)
assert(not right_click())
run_frame()
assert(#entries==3 and map.is_open())
assert(select_row(3) and map.is_open() and #entries==1)
assert(native1.deleted==nil and native2.deleted==nil)
assert(select_row(1) and child_hit)
assert(#entries==0 and not map.is_open())

-- Item rows use DF's own view-item option until the item disappears.
clear_hits()
items[70]={pos=target,flags={on_ground=true}}
map.configure(function(rows)
    rows[#rows+1]={view_item=70}
end)
assert(not right_click())
run_frame()
assert(#entries==3 and map.is_open())
assert(not select_row(3),'the native item row is DF\'s to handle')
assert(#entries==3 and native1.deleted==nil)
items[70].flags.removed=true
assert(select_row(3) and not map.is_open())
assert(native1.deleted==nil and native2.deleted==nil)
close_and_refresh()

-- A rebuilt native list is detected, re-appended a bounded number of times
-- and otherwise left alone instead of deleting native options.
enabled.site_menu,enabled.books=true,true
map.configure(function(rows,adv,_,context)
    if enabled.site_menu then modules.site_menu.add_rows(rows,adv,context.pos) end
    if enabled.books then modules.books.add_rows(rows,adv,context.pos) end
end)
assert(not right_click())
run_frame()
assert(#entries==4 and map.is_open())
local rebuilt=rebuild_native(target,2)
map.Menu:onInput({})
assert(#entries==4 and map.is_open())
assert(rebuilt[1].deleted==nil and rebuilt[2].deleted==nil)
rebuild_native(target,2)
map.Menu:onInput({})
assert(#entries==4 and map.is_open())
rebuild_native(target,2)
map.Menu:onInput({})
assert(#entries==2 and not map.is_open())
close_and_refresh()
enabled.site_menu,enabled.books=false,false

-- Target movement and closing the native list drop the session safely.
enabled.site_menu=true
assert(not right_click())
run_frame()
assert(map.is_open())
local origin=position(actor.pos.x,actor.pos.y,actor.pos.z)
actor.pos=position(origin.x+1,origin.y,origin.z)
assert(not map.is_open(),'moving the adventurer must invalidate the merged list')
map.Menu:onInput({})
close_native()
actor.pos=origin
close_and_refresh()

-- Esc closes the native list; the plugin cleans up on the next observation.
enabled.site_menu=true
assert(not right_click())
run_frame()
assert(map.is_open())
assert(not map.Menu:onInput({LEAVESCREEN=true}))
close_native()
map.Menu:onInput({})
assert(not map.is_open() and #entries==0)

-- Map unload or actor reset removes the appended rows, never native rows.
clear_hits()
enabled.site_menu=true
assert(not right_click())
run_frame()
assert(#entries==3 and map.is_open())
local kept1,kept2=entries[1],entries[2]
map.reset()
assert(#entries==2 and entries[1]==kept1 and entries[2]==kept2)
assert(kept1.deleted==nil and kept2.deleted==nil and not map.is_open())
close_and_refresh()
enabled.site_menu=false

-- If DF never opens its list, the explicit fallback still shows plugin rows.
clear_hits()
enabled.site_menu=true
assert(not map.Menu:onInput({_MOUSE_R=true}))
run_frames(4)
assert(#entries==1 and map.is_open())
assert(select_row(1) and hits[#hits]=='site_menu')
close_and_refresh()
enabled.site_menu=false

-- The shared choice page still owns and releases its own list.
clear_hits()
enabled.site_menu=false
local owner={}
assert(map.open_choices(actor,{{text='Material',run=function() hits[#hits]='material' end}},nil,owner,target))
assert(map.choices_active(owner) and option_list.context_pos.x==target.x)
map.dismiss_choices({})
assert(map.choices_active(owner))
assert(select_row(1) and hits[#hits]=='material' and not map.choices_active(owner))

assert(map.open_choices(actor,{{text='Material',run=function() error('stale action') end}},nil,owner))
local native_option_slot=native_option()
clear_entries()
entries[1]=native_option_slot
assert(not map.choices_active(owner))
map.dismiss_choices(owner)
assert(option_list.open and entries[1]==native_option_slot and not native_option_slot.deleted)
print('The native map list keeps its own rows and callbacks while plugin rows append, map shortcuts, open children, rebuild and clean up safely.')
