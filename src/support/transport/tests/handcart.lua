local env = setmetatable({COLOR_YELLOW=14}, {__index=_G})
local function point(x,y,z)
    local p = {x=x,y=y,z=z or 0}
    function p:assign(other)
        self.x,self.y,self.z = other.x,other.y,other.z
    end
    return p
end
local function at(a,x,y)
    return a.x == x and a.y == y
end
local function key(p)
    return ('%d,%d,%d'):format(p.x,p.y,p.z)
end
local cart = {id=42,pos=point(4,5),flags={on_ground=true}}
function cart:getType() return 'TOOL' end
function cart:hasToolUse(use) return use == 'HAUL' end

local player = {id=7,pos=point(5,5),flags1={},flags2={},counters={stunned=0,unconscious=0},
    inventory={},status2={limbs_grasp_count=2},dungeon_control='PROMPT',path={goal=0,dest=point(-1,-1)},job={}}
local ai = {option_list={open=false,option={}},attack={},aim_projectile={},jump={},create={},abilities={},perform={},inventory={}}
local adventure = {player_control_state='INPUT',local_working={type='NONE'},reaction_moment={},
    dungeon_screen={},menu='Default',offload_timer=0,travel_not_moved=0}
local terrain,occupants,book,messages,actions,mouse,menu = {},{},{},{},{},nil,false
local now, offered, ground_moves = 0, 0, 0
local map_loaded,carry_failed,drop_failed = true,false,false
local cargo = {id=43,container=cart}
local block = {items={cart.id}}

env.df = {
    global={adventure=adventure,game={main_interface={adventure=ai}},
        world={map={region_x=3,region_y=10,region_z=20},status={temp_flag={}}}},
    item={find=function(id) return id == cart.id and cart or nil end},
    item_type={TOOL='TOOL'},tool_uses={HEAVY_OBJECT_HAULING='HAUL'},
    inv_item_role_type={Weapon='Weapon',Hauled='Hauled'},
    adventure_game_loop_type={TAKING_INPUT='INPUT'},dungeon_control_state={PROMPT='PROMPT'},
    adventure_work_type={NONE='NONE'},
    ui_advmode_menu={Travel='Travel',TravelSleep='TravelSleep',Default='Default',Build='Build'},
    unit_path_goal={[0]='None',[1]='AdventureMove',[2]='AdventureAutomoveAcrobatic'},
    tile_liquid={Water=0,Magma=1},tiletype_shape_basic={Floor=0},
    tiletype={attrs={[0]={shape=0},[1]={shape=1},[4]={shape=4},[5]={shape=5},[6]={shape=6}}},
    tiletype_shape={WALL=1,BOULDER=3,RAMP=4,RAMP_TOP=5,
        attrs={[0]={walkable=true,basic_shape=0},[1]={walkable=false},[4]={walkable=true},
            [5]={walkable=false},[6]={walkable=true}}},
    tile_building_occ={None=0,Impassable=1,Well=2,Obstacle=3,Dynamic=4,Floored=5},
}
env.dfhack = {
    isMapLoaded=function() return map_loaded end, getTickCount=function() return now end,
    maps={
        getTileFlags=function(p)
            return {flow_size=0},{building=0,unit=key(p)==key(player.pos) or occupants[key(p)]}
        end,
        getTileType=function(p) return terrain[key(p)] or 0 end,
        getTileBlock=function() return block end,
    },
    units={isDead=function() return false end},
    items={moveToGround=function(item,p)
            if drop_failed then return false end
            item.pos:assign(p)
            item.flags.on_ground,item.flags.in_inventory = true,false
            ground_moves = ground_moves+1
            return true
        end,
        moveToInventory=function(item,unit,role,body_part)
            assert(unit==player and role=='Hauled' and body_part==-1)
            if carry_failed then return false end
            item.flags.on_ground,item.flags.in_inventory = false,true
            return true
        end,
        getHolderUnit=function(item) return item.flags.in_inventory and player or nil end,
        getReadableDescription=function(item) assert(item==cart);return '+pine wheelbarrow+' end},
    gui={matchFocusString=function() return not ai.option_list.open end,getMousePos=function() return mouse end,
        showAnnouncement=function(msg) messages[#messages+1]=msg end},
}
local moves={A_MOVE_E={1,0},A_MOVE_W={-1,0},A_MOVE_S={0,1},A_MOVE_N={0,-1},A_MOVE_NE={1,-1},
    A_MOVE_E_UP={1,0,1},A_MOVE_W_DOWN={-1,0,-1}}
local function simulate(_,input)
    actions[#actions+1] = input
    if input == 'A_TRAVEL' then
        adventure.menu,adventure.travel_not_moved = 'Travel',1
        return
    elseif input == 'A_END_TRAVEL' then
        adventure.menu,adventure.travel_not_moved = 'Default',0
        return
    elseif input == '_MOUSE_L' then
        if not mouse then return end
        player.path.goal = 2
        player.path.dest:assign(mouse)
        player.dungeon_control = 'CONTINUE'
    else
        local delta = assert(moves[input],input)
        player.path.goal = 1
        local to = point(player.pos.x+delta[1],player.pos.y+delta[2],player.pos.z+(delta[3] or 0))
        if not delta[3] then
            if terrain[key(to)] == 1 and terrain[key(player.pos)] == 4 then
                to.z = to.z+1
            elseif terrain[key(to)] == 5 then
                to.z = to.z-1
            end
        end
        player.path.dest:assign(to)
    end
    adventure.player_control_state = 'ENTER'
end
env.require = function(name)
    if name == 'gui' then return {simulateInput=simulate} end
    return {}
end
local modules={}
env.reqscript = function(path)
    if path:match('/feedback$') then return {show=env.dfhack.gui.showAnnouncement} end
    return assert(modules[path])
end
for _,name in ipairs{'hands','map_position'} do
    local path='internal/resident-contracts/'..name
    local module=setmetatable({},{__index=env})
    assert(loadfile('scripts/'..path..'.lua','t',module))()
    modules[path]=module
end
env.defclass = function() return {ATTRS=function() end} end
assert(loadfile('scripts/internal/resident-contracts/handcart.lua','t',env))()
modules['internal/resident-contracts/hands'].configure_cart(env)
env.configure(function() return book end,function() end,
    function() return menu end,function() offered=offered+1; return true end)

local function finish_move()
    assert(player.path.goal == 1 and adventure.player_control_state == 'ENTER')
    player.pos:assign(player.path.dest)
    player.path.goal = 0
    adventure.player_control_state = 'INPUT'
    assert(env.update(player) == cart)
end

assert(#env.nearby(player) == 1)
cart.pos:assign(player.pos)
assert(#env.nearby(player) == 0 and not env.start(player,cart))
cart.pos:assign(point(4,4))
assert(env.start(player,cart))
terrain['4,5,0'] = 1
assert(env.on_input(player,{A_MOVE_E=true}))
assert(#actions == 0 and at(player.pos,5,5) and at(cart.pos,4,4))
assert(messages[#messages] == 'The +pine wheelbarrow+ cannot pass.')
terrain = {}
assert(env.on_input(player,{A_MOVE_E=true}))
assert(at(player.pos,5,5) and at(cart.pos,4,4))
finish_move()
assert(at(player.pos,6,5) and at(cart.pos,5,5))

-- The cart stays put as long as the player can still reach it.
assert(env.on_input(player,{A_MOVE_S=true}))
finish_move()
assert(at(player.pos,6,6) and at(cart.pos,5,5) and ground_moves==1)

-- Mouse path submission is reduced to the same checked local step.
-- DF can dismiss the grip announcement and submit movement in one click.
local report_flags = env.df.global.world.status.temp_flag
report_flags.adv_showing_announcements = true
mouse = point(10,6)
assert(env.on_input(player,{_MOUSE_L=true}))
assert(actions[#actions-1] == '_MOUSE_L' and actions[#actions] == 'A_MOVE_E')
assert(player.dungeon_control == 'PROMPT' and at(player.path.dest,7,6))
finish_move()
assert(at(cart.pos,6,6))
-- An announcement click that stages no movement is left to DF.
mouse = nil
assert(env.on_input(player,{_MOUSE_L=true}))
assert(actions[#actions] == '_MOUSE_L' and at(player.pos,7,6) and at(cart.pos,6,6))
assert(env.current(player) == cart)
report_flags.adv_showing_announcements = false
assert(env.on_input(player,{A_ATTACK=true}))
assert(actions[#actions] == '_MOUSE_L' and messages[#messages] == 'Let go of the +pine wheelbarrow+ first.')

env.reset()
assert(env.hands_busy(player))
-- Local coordinates can shift when DF reloads the adventure map around the
-- player. Both persisted world positions still identify the same grip.
local map = env.df.global.world.map
map.region_x = map.region_x+1
player.pos.x,cart.pos.x = player.pos.x-48,cart.pos.x-48
assert(env.hands_busy(player))
map.region_x = map.region_x-1
player.pos.x,cart.pos.x = player.pos.x+48,cart.pos.x+48
cart.pos:assign(point(7,5))
assert(not env.current(player) and not book.handcart)

-- The backing move stays unavailable on open terrain, then both actors move
-- one tile once the player confirms it in a one-tile passage.
cart.pos:assign(point(6,6))
assert(env.start(player,cart) and not env.can_reverse(player))
for x=3,7 do
    terrain[x..',5,0'],terrain[x..',7,0'] = 1,1
end
assert(env.can_reverse(player))
assert(env.on_input(player,{A_MOVE_W=true}) and offered == 1)
assert(at(player.pos,7,6) and at(cart.pos,6,6))
assert(env.reverse(player))
finish_move()
assert(at(player.pos,6,6) and at(cart.pos,5,6))
assert(env.can_reverse(player))
occupants['4,6,0'] = true
assert(not env.can_reverse(player))
assert(env.release(player) and not env.hands_busy(player))

local function option(class,mass)
    local item = {flags={weight_computed=true},weight={whole=mass,fraction=0},
        getType=function() return 'MISC' end}
    return {_type='<type: '..class..'>',getPickupItem=function() return item end,
        delete=function(self) self.deleted=true end}
end
local light = option('adventure_environment_pick_up_ground_itemst',1)
local heavy = option('adventure_environment_pick_up_ground_itemst',20)
local plant = option('adventure_environment_pick_vegetationst')
local chop = option('adventure_environment_pickup_chop_treest')
local list = {_options={light,heavy,plant,chop}}
local methods = {erase=function(self,i) table.remove(self._options,i+1) end}
setmetatable(list, {
    __len=function(self) return #self._options end,
    __index=function(self,i) if type(i)=='number' then return self._options[i+1] end; return methods[i] end,
})
assert(env.start(player,cart))
ai.option_list.open,ai.option_list.option = true,list
env.on_input(player,{})
assert(light == list[0] and plant == list[1] and #list == 2)
assert(heavy.deleted and chop.deleted)
menu = true
table.insert(list._options,option('adventure_optionst'))
env.on_input(player,{})
assert(#list == 3)
player.pos:assign(point(10,6))
assert(not env.current(player) and at(cart.pos,5,6))

terrain,occupants,menu,ai.option_list.open = {},{},false,false
player.pos:assign(point(4,4))
cart.pos:assign(point(5,5))
assert(env.start(player,cart))
local before = ground_moves
assert(env.on_input(player,{A_MOVE_S=true}))
finish_move()
assert(at(player.pos,4,5) and at(cart.pos,5,5) and ground_moves==before)
assert(env.on_input(player,{A_MOVE_N=true}))
finish_move()
assert(env.on_input(player,{A_MOVE_W=true}))
finish_move()
assert(at(player.pos,3,4) and at(cart.pos,4,4) and ground_moves==before+1)
assert(env.release(player))

-- A natural ramp connects the ramp on the lower level to the adjacent floor
-- above. The same native movement keys that work unladen move the loaded cart.
terrain['5,5,0'],terrain['5,5,1'],terrain['6,5,0'] = 4,5,1
player.pos:assign(point(5,5))
cart.pos:assign(point(4,5))
assert(env.start(player,cart))
assert(env.on_input(player,{A_MOVE_E=true}))
finish_move()
assert(key(player.pos)=='6,5,1' and key(cart.pos)=='5,5,0')
assert(env.grip_adjacent(player.pos,cart.pos) and not env.adjacent(player.pos,cart.pos))
assert(env.on_input(player,{A_MOVE_E=true}))
finish_move()
assert(key(player.pos)=='7,5,1' and key(cart.pos)=='6,5,1')
assert(env.release(player))

player.pos:assign(point(6,5,1))
cart.pos:assign(point(7,5,1))
assert(env.start(player,cart))
assert(env.on_input(player,{A_MOVE_W_DOWN=true}))
finish_move()
assert(key(player.pos)=='5,5,0' and key(cart.pos)=='6,5,1')
assert(env.on_input(player,{A_MOVE_W=true}))
finish_move()
assert(key(player.pos)=='4,5,0' and key(cart.pos)=='5,5,0')
assert(env.release(player))

-- With a wall in the vacated tile's diagonal sweep, a cart on another
-- ramp can take a clear one-step route to the same upper landing.
terrain['4,4,0'],terrain['4,4,1'],terrain['4,5,0'] = 4,5,1
player.pos:assign(point(5,5))
cart.pos:assign(point(4,4))
assert(env.start(player,cart))
assert(env.on_input(player,{A_MOVE_E=true}))
finish_move()
assert(key(player.pos)=='6,5,1' and key(cart.pos)=='5,4,1')
assert(env.release(player))

-- A mere level change cannot be mistaken for a ramp or staircase shortcut.
player.pos:assign(point(9,5))
cart.pos:assign(point(8,5))
terrain['10,5,1'] = 6
assert(env.start(player,cart))
local inputs = #actions
assert(env.on_input(player,{A_MOVE_E_UP=true}))
assert(#actions == inputs)

-- Native travel entry, cancel, map offload, reload, and drop recovery all
-- work on the same cart reference and preserve its contents.
assert(not env.on_input(player,{A_TRAVEL=true}))
simulate(nil,'A_TRAVEL')
assert(env.update(player)==cart and book.handcart.travel and not cart.flags.on_ground)
assert(not env.on_input(player,{A_END_TRAVEL=true}))
simulate(nil,'A_END_TRAVEL')
assert(env.update(player)==cart and not book.handcart.travel and key(cart.pos)=='8,5,0')

carry_failed = true
simulate(nil,'A_TRAVEL')
assert(env.update(player)==cart and not book.handcart.travel and cart.flags.on_ground)
assert(adventure.menu=='Default' and key(cart.pos)=='8,5,0')
carry_failed = false
simulate(nil,'A_TRAVEL')
assert(env.update(player)==cart and book.handcart.travel)
assert(not env.on_input(player,{A_MOVE_E=true}))
map_loaded = false
assert(not env.update(nil) and book.handcart.travel and cart.flags.in_inventory)
env.reset()
player.pos:assign(point(20,20))
map_loaded = true
simulate(nil,'A_END_TRAVEL')
drop_failed = true
assert(env.update(player)==cart and book.handcart.travel and cart.flags.in_inventory)
assert(cargo.id==43 and cargo.container==cart)
drop_failed = false
assert(env.update(player)==cart and not book.handcart.travel and cart.flags.on_ground)
assert(key(cart.pos)=='20,19,0' and cargo.id==43 and cargo.container==cart)
assert(env.release(player))
print('Cart movement, ramp edges, reversing, hand limits, and native travel passed.')
