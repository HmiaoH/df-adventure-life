local world = {frame_counter=0, map={region_x=1,region_y=2,region_z=3}}
local units, items, blocked, loaded, fail_move, allow_projectile, roll, rolls, projectile
local function pos(x, y, z)
    return {x=x,y=y,z=z or 5}
end

local player = {id=10,pos=pos(10,10)}
local function unit(id, race, flags, x, y)
    return {id=id,race=race,flags1={},flags2={},caste={flags=flags},pos=pos(x,y),
        path={goal=0},body={components={body_part_status={}}},actions={}}
end

local function tool(id, subtype, x, y)
    return {id=id,subtype={id=subtype},pos=pos(x,y),flags={on_ground=true},
        getType=function() return 1 end,hasToolUse=function(self) return self.hauling end}
end

local env = setmetatable({
    math=setmetatable({random=function() rolls=rolls+1; return roll end},{__index=math}),
    df={global={world=world},item_type={TOOL=1},tool_uses={HEAVY_OBJECT_HAULING=1},
        tiletype={attrs={[1]={shape=1}}},tiletype_shape={attrs={[1]={walkable=true,basic_shape=1}},RAMP=2},
        tiletype_shape_basic={Floor=1},
        tile_building_occ={Impassable=1,Obstacle=2,Well=3},
        unit_path_goal={FleeFromOpponent=1,FleeFromOpponentClimb=2,FleeTerrain=3},
        unit_action_type={Attack=1},
        unit={find=function(id) return units[id] end},item={find=function(id) return items[id] end}},
    dfhack={isMapLoaded=function() return loaded end,world={isAdventureMode=function() return true end},
        items={getReadableDescription=function() return '+pine wheelbarrow+' end,moveToGround=function(cart, p)
            if fail_move then return false end
            cart.pos=pos(p.x,p.y,p.z)
            return true
        end,makeProjectile=function(cart)
            if not allow_projectile then return end
            projectile={flags={},item=cart}
            cart.flags.on_ground=false
            return projectile
        end},
        maps={getTileBlock=function(p)
            if p.x < 0 or p.y < 0 then return end
            local ids={}
            for id in pairs(items) do ids[#ids+1]=id end
            return {items=ids}
        end,
            getTileType=function(p) if not blocked[p.x..','..p.y] then return 1 end end,
            getTileFlags=function() return {flow_size=0}, {building=0} end,
            canWalkBetween=function() return true end},
        units={getCasteRaw=function(u) return u.caste end,getRaceName=function(u) return u.race end,
            isDead=function(u) return u.dead end,isTame=function(u) return u.tame end,
            isOpposedToLife=function(u) return u.undead end,
            getUnitsInBox=function(x1,y1,z1,x2,y2,z2,filter)
                local result={}
                for _, u in pairs(units) do
                    local p=u.pos
                    if p.x>=x1 and p.y>=y1 and p.z>=z1 and p.x<=x2 and p.y<=y2 and p.z<=z2 and filter(u) then
                        result[#result+1]=u
                    end
                end
                return result
            end},
    },
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/draft_cart.lua','t',env))()

local book, horse, cart
local function reset()
    env.reset()
    book, units, items, blocked = {}, {}, {}, {}
    loaded, fail_move, allow_projectile = true, false, true
    roll, rolls, projectile = 0, 0, nil
    player.pos=pos(10,10)
    world.frame_counter = 0
    world.map.region_x, world.map.region_y, world.map.region_z = 1, 2, 3
    horse=unit(11,'HORSE',{COMMON_DOMESTIC=true,PACK_ANIMAL=true,WAGON_PULLER=true},11,10)
    cart=tool(70,'ITEM_TOOL_WHEELBARROW',9,10)
    units[horse.id], items[cart.id] = horse, cart
end

local function step(x,y,ticks)
    horse.pos=pos(x,y,horse.pos.z)
    world.frame_counter=world.frame_counter+ticks
    return env.update(book,player)
end

reset()
local cow=unit(12,'COW',{COMMON_DOMESTIC=true},9,9)
local dog=unit(13,'DOG',{COMMON_DOMESTIC=true},10,9)
local camel=unit(14,'CAMEL_1_HUMP',{PACK_ANIMAL=true},11,11)
camel.flags2.roaming_wilderness_population_source=true
local same_tile=unit(15,'HORSE',horse.caste.flags,10,10)
local distant=unit(16,'HORSE',horse.caste.flags,12,10)
local dead=unit(17,'HORSE',horse.caste.flags,9,10)
dead.dead=true
for _, u in ipairs{cow,dog,camel,same_tile,distant,dead} do units[u.id]=u end
local options=env.nearby_animals(player)
assert(#options==2 and options[1]==horse and options[2]==cow)
local minecart=tool(71,'ITEM_TOOL_MINECART',11,10)
local busy=tool(72,'ITEM_TOOL_WHEELBARROW',10,11)
busy.flags.in_job=true
items[minecart.id], items[busy.id] = minecart,busy
options=env.nearby_carts(player)
assert(#options==1 and options[1]==cart)
assert(not env.hitch(book,player,horse,minecart))
assert(not env.hitch(book,player,dog,cart))
fail_move=true
assert(not env.hitch(book,player,horse,cart) and not book.draft_cart and cart.pos.x==9)
fail_move=false
assert(env.hitch(book,player,horse,cart) and book.draft_cart.item_id==70 and book.draft_cart.animal_id==11)
assert(cart.pos.x==10 and cart.pos.y==10)
assert(not env.hitch(book,player,cow,cart))
assert(not step(12,10,0) and cart.pos.x==10)
assert(step(12,10,3) and cart.pos.x==11 and cart.pos.y==10)
assert(step(12,11,3) and cart.pos.x==12 and book.draft_cart and rolls==0)
assert(not env.detach(book,player))
player.pos=pos(11,11)
assert(env.detach(book,player) and not book.draft_cart and cart.pos.x==12)

reset()
assert(env.hitch(book,player,horse,cart))
horse.path.goal=1
assert(step(12,10,3) and rolls==0 and book.draft_cart, 'a slow start must stay below the acceleration limit')
assert(step(13,10,3) and rolls==0 and book.draft_cart, 'steady speed must not roll a frightened animal')
roll=0.99
assert(step(14,10,1) and rolls==1 and book.draft_cart, 'exceeding a limit gives a chance of a throw')
roll=0
local changed, message=step(15,10,2)
assert(changed and message=='The startled animal flings the +pine wheelbarrow+ away!' and rolls==2)
assert(not book.draft_cart and projectile.item==cart and projectile.speed_x<0 and projectile.flags.no_impact_destroy)

reset()
assert(env.hitch(book,player,horse,cart))
horse.path.goal=1
assert(step(12,10,3) and rolls==0)
local changed, message=step(13,10,1)
assert(changed and message=='The startled animal flings the +pine wheelbarrow+ away!' and rolls==1)
assert(projectile.speed_x<0 and projectile.speed_y==0, 'an abrupt straight acceleration throws the cart backwards')

reset()
assert(env.hitch(book,player,horse,cart))
assert(step(12,10,2) and cart.pos.x==10)
units[20]=unit(20,'DOG',{},12,8)
units[20].actions={{type=1,data={attack={target_unit_id=horse.id}}}}
assert(step(12,9,2) and rolls==1 and not book.draft_cart)
assert(projectile.item==cart and projectile.speed_x>0 and projectile.speed_y==0, 'a fast right-angle turn can throw a cart without a net speed increase')

reset()
assert(env.hitch(book,player,horse,cart))
assert(step(12,10,2) and cart.pos.x==10)
horse.path.goal=1
assert(step(13,9,2) and rolls==1 and not book.draft_cart)
assert(projectile.speed_x>0 and projectile.speed_y==0, 'sideways acceleration alone can throw the cart')

reset()
assert(env.hitch(book,player,horse,cart))
horse.path.goal=1
allow_projectile=false
assert(step(12,10,1) and not book.draft_cart and cart.pos.x==8, 'the original cart lands on reachable ground when projectile creation fails')

reset()
assert(env.hitch(book,player,horse,cart))
horse.path.goal=1
blocked['7,10']=true
assert(step(12,10,1) and not projectile and cart.pos.x==8, 'a short corridor limits the throw')

reset()
assert(env.hitch(book,player,horse,cart))
blocked['12,10']=true
assert(step(12,10,1) and not book.draft_cart and cart.pos.x==10)

reset()
assert(env.hitch(book,player,horse,cart))
assert(step(12,10,3) and cart.pos.x==11)
loaded=false
env.reset()
assert(not env.update(book,player) and book.draft_cart)
loaded=true
assert(not env.update(book,player) and book.draft_cart)
assert(step(13,10,3) and cart.pos.x==12)
world.map.region_x=2
assert(env.update(book,player) and not book.draft_cart and cart.pos.x==12)

reset()
player.pos, horse.pos, cart.pos = pos(69,71),pos(70,71),pos(68,71)
assert(env.hitch(book,player,horse,cart))
assert(book.draft_cart.animal_pos.x==118 and book.draft_cart.cart_pos.x==117)
world.map.region_x, world.map.region_y, world.map.region_z = 2, 3, 4
player.pos, horse.pos, cart.pos = pos(21,23,4),pos(22,23,4),pos(21,23,4)
assert(not env.update(book,player) and book.draft_cart and cart.pos.x==21, 'rebasing does not move a cart on the same game tick')
local changed, message=step(23,23,3)
assert(changed and not message and book.draft_cart and cart.pos.x==22 and cart.pos.z==4)
assert(book.draft_cart.cart_pos.x==118 and book.draft_cart.cart_pos.y==167 and book.draft_cart.cart_pos.z==8)
world.map.region_x=1
player.pos, horse.pos, cart.pos = pos(70,23,4),pos(71,23,4),pos(70,23,4)
assert(step(72,23,3) and book.draft_cart and cart.pos.x==71, 'a step can cross the rebase itself')
env.reset()
assert(not env.update(book,player) and book.draft_cart, 'a reload on these world tiles keeps the tether')
assert(step(73,23,3) and book.draft_cart and cart.pos.x==72)
world.map.region_x=12
local cargo={id=85}
cart.cargo=cargo
local changed, message=env.update(book,player)
assert(changed and message=='The +pine wheelbarrow+ was left on the previous map.' and not book.draft_cart and cart.pos.x==72)
assert(items[cart.id]==cart and cart.flags.on_ground and cart.cargo==cargo and not projectile)

reset()
assert(env.hitch(book,player,horse,cart))
items[cart.id]=nil
env.reset()
local changed, message=env.update(book,player)
assert(changed and message=='The wheelbarrow is no longer hitched.' and not book.draft_cart and not next(items))

reset()
assert(env.hitch(book,player,horse,cart))
assert(step(12,11,3) and book.draft_cart and cart.pos.x==11 and cart.pos.y==10)
blocked['11,11']=true
assert(step(13,11,1) and not book.draft_cart and cart.pos.x==11 and cart.pos.y==10,
    'the wheelbarrow may not sweep a blocked cardinal tile while turning a diagonal')

reset()
book.draft_cart={animal_id=horse.id,item_id=cart.id,region_x=1,region_y=2,region_z=3}
cart.pos=player.pos
assert(env.update(book,player) and book.draft_cart and book.draft_cart.cart_pos.x==58 and not book.draft_cart.region_x)

reset()
assert(env.hitch(book,player,horse,cart))
local native_actions={{type=1,data={attack={target_unit_id=10}}}}
horse.actions=native_actions
assert(step(12,10,1) and horse.pos.x==12 and cart.pos.x==10 and #book.draft_cart.trail==1)
assert(not step(12,10,0) and cart.pos.x==10, 'polling faster cannot bypass the longitudinal limit')
assert(not step(12,10,1) and cart.pos.x==10)
assert(step(12,10,1) and cart.pos.x==11 and not book.draft_cart.trail,
    'the calm cart advances once its acceleration is within limits')
assert(horse.actions==native_actions and rolls==0)
assert(step(12,11,1) and cart.pos.x==11)
assert(step(12,11,1) and cart.pos.x==12 and cart.pos.y==10)
assert(step(13,11,1) and cart.pos.y==10)
assert(not step(13,11,1) and cart.pos.y==10)
assert(step(13,11,1) and cart.pos.y==11 and not book.draft_cart.trail,
    'with a calm animal the cart takes extra time to complete a sharp turn')

reset()
assert(env.hitch(book,player,horse,cart))
assert(step(12,10,1) and cart.pos.x==10 and #book.draft_cart.trail==1)
env.reset()
assert(not env.update(book,player) and book.draft_cart and #book.draft_cart.trail==1)
assert(step(12,10,3) and cart.pos.x==11, 'a pending legal step can resume after loading')

reset()
assert(env.hitch(book,player,horse,cart))
assert(step(12,10,1) and book.draft_cart)
assert(step(13,10,1) and book.draft_cart)
assert(step(14,10,1) and book.draft_cart and cart.pos.x==11)
local changed, message=step(15,10,1)
assert(changed and message=='The animal pulled free of the +pine wheelbarrow+.' and not book.draft_cart)
assert(cart.pos.x==11 and cart.flags.on_ground and not projectile and rolls==0, 'an overlong tether releases the calm cart where it stands')

print('draft_cart tests passed')
