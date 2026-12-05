local function pos(x,y,z) return {x=x,y=y,z=z or 1} end
local function key(p) return ('%d,%d,%d'):format(p.x,p.y,p.z) end
local function assign(p, value) p.x,p.y,p.z=value.x,value.y,value.z end
local tiles, items, blocked = {}, {}, {}
local adv = {id=1,pos=pos(10,10),dungeon_control=0,flags1={},flags2={},flags3={},
    counters={unconscious=0,stunned=0}}
local adventure = {menu=0,wait_timer=0,offload_timer=0,player_control_state=0,
    reaction_moment={},move_direction_x=0,move_direction_y=-1}
local cart = {id=2,pos=pos(11,10),flags={on_ground=true},isTrackCart=function() return true end,
    getVehicleID=function() return 5 end}
local vehicle = {item_id=2,speed_x=0,speed_y=0,speed_z=0,offset_z=0}
local action
local env = setmetatable({df={global={adventure=adventure},ui_advmode_menu={Default=0},
    dungeon_control_state={PROMPT=0},adventure_game_loop_type={TAKING_INPUT=0},
    general_ref_type={UNIT_RIDER=7},vehicle={find=function(id) assert(id==5); return vehicle end},
    item={find=function(id) if id==2 then return cart end end},
    tiletype={attrs={junction={special=1,direction='NEW',shape=0},eastwest={special=1,direction='EW',shape=0},
        northsouth={special=1,direction='NS',shape=0},southwest={special=1,direction='SW',shape=0},floor={shape=0},air={shape=2}}},
    tiletype_special={TRACK=1},tiletype_shape={RAMP=1,RAMP_TOP=3,WALL=4},
    tile_building_occ={Impassable=3,Obstacle=4,Well=5,Dynamic=6},
    adventure_interface_option_list_context_type={BUILDING_INTERACT=8},
    adventure_movement_item_interact_ridest={new=function()
        action = {source={assign=assign},dest={assign=assign},delete=function(self) self.deleted=true end,
            doRealize=function(self)
                assert(self.source.x==11 and self.source.y==10 and self.source.z==1)
                assert(self.option_list_context==8 and self.item_id==cart.id)
                cart.rider={getUnit=function() return adv end}
            end}
        return action
    end}},
    dfhack={isMapLoaded=function() return true end,
        world={isAdventureMode=function() return true end,getAdventurer=function() return adv end},
        items={getGeneralRef=function(i,kind) assert(kind==7);return i.rider end,
            getReadableDescription=function(i) assert(i==cart);return '+maple minecart+' end},
        units={isDead=function() return false end,getUnitsInBox=function(x,y,z,_,_,_,filter)
            local occupant=blocked[key(pos(x,y,z))]
            return occupant and filter(occupant) and {occupant} or {}
        end},
        maps={getTileType=function(p) return tiles[key(p)] end,
            getTileBlock=function(p) return {items=items[key(p)] or {}} end,
            getTileFlags=function() return {flow_size=0},{building=0} end},
    }}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/minecart.lua','t',env))()

tiles[key(cart.pos)], items[key(cart.pos)] = 'junction', {cart.id}
tiles[key(pos(11,9))], tiles[key(pos(12,10))], tiles[key(pos(10,10))] = 'northsouth', 'eastwest', 'eastwest'
assert(env.nearby(adv,cart.pos)[1]==cart)
assert(env.ride(adv,cart.id))
assert(action.dest.x==12 and action.dest.y==10 and action.dest.z==1 and action.deleted,
    'eastward jump keeps going east even when the cart can go north or west')
cart.rider, action = nil, nil

blocked[key(pos(12,10))]={id=3}
local ok, why=env.ride(adv,cart.id)
assert(not ok and not action and why=='The +maple minecart+ has no clear track in your jump direction.',
    'a blocked jump never substitutes a turn or the opposite direction')
blocked[key(pos(12,10))]=nil

vehicle.speed_x=1
assert(#env.nearby(adv,cart.pos)==0 and not env.ride(adv,cart.id))
vehicle.speed_x=0
adv.pos=pos(11,10)
assert(#env.nearby(adv,cart.pos)==0)
adv.pos=pos(10,11)
tiles[key(pos(12,9))]='eastwest'
assert(not env.ride(adv,cart.id) and not action, 'a diagonal first tile needs both incoming track components')
tiles[key(pos(12,9))]='southwest'
tiles[key(cart.pos)]='eastwest'
assert(not env.ride(adv,cart.id) and not action, 'a diagonal departure needs both outgoing track components')
tiles[key(cart.pos)]='junction'
assert(env.ride(adv,cart.id))
assert(action.dest.x==12 and action.dest.y==9 and action.dest.z==1 and action.deleted,
    'the native destination preserves both components of a diagonal leap')
assert(#env.nearby(adv,cart.pos)==0 and not env.ride(adv,cart.id))
print('Minecart: straight and diagonal boarding, blocked directions, and native dispatch passed.')
