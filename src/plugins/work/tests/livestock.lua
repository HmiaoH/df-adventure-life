local function pos(x,y)
    return {x=x,y=y,z=1}
end
local function same(a,b)
    return a.x==b.x and a.y==b.y and a.z==b.z
end
local item_type={CAGE='cage',MEAT='meat',FISH='fish',FISH_RAW='raw fish',PLANT='plant',PLANT_GROWTH='growth'}
local game={player_control_state='input'}
local world={frame_counter=0}
local actor={id=13,civ_id=27,pos=pos(5,5)}
local tameable={flags={PET_EXOTIC=true},specific_food={creature={},plant={}}}
local animal={id=34,race=7,caste=0,pos=pos(6,5),raw=tameable,flags1={caged=true,tame=false},
    flags2={roaming_wilderness_population_source=true},relationship_ids={owner=-1},trainable=true}
local record={cage=80,race=7,caste=0,status='caught'}
local book={livestock={animals={['34']=record},traps={}}}
local function item(id,kind,material,count)
    return {id=id,kind=kind,material=material,count=count or 1,flags={on_ground=true},pos=pos(6,5),
        getType=function(self) return self.kind end,getStackSize=function(self) return self.count end,
        setStackSize=function(self,n) self.count=n end}
end
local cage=item(80,item_type.CAGE)
local other_cage=item(81,item_type.CAGE)
animal.container=cage
local plant=item(82,item_type.PLANT,{index=3,plant={},material={flags={EDIBLE_RAW=true}}},3)
local specific_plant=item(83,item_type.PLANT_GROWTH,{index=4,plant={},material={flags={EDIBLE_RAW=true}}},1)
local meat=item(84,item_type.MEAT,{index=6,creature={},material={flags={MEAT=true}}},3)
local block={items={80,81}}
local save_count=0
local messages={}
local on_hand={meat}
local is_ready=true
local can_release=true
local access={
    ready=function() return is_ready end,
    movable=function() return true end,
    reachable=function(a,p) return p.z==a.pos.z and math.abs(p.x-a.pos.x)<=1 and math.abs(p.y-a.pos.y)<=1 end,
    supplies=function(_,accept)
        local result={}
        for _,it in ipairs(on_hand) do if not it.flags.removed and accept(it) then result[#result+1]=it end end
        return result
    end,
    walkable=function() return can_release end,
    item_rows=function() return {} end,
    show=function(_,s) messages[#messages+1]=s end,
}
local modules={
    ['internal/resident-contracts/livestock_access']=access,
    ['internal/resident-contracts/livestock_identity']={adopt=function() return 91 end,place=function() end},
    ['internal/resident-contracts/livestock_trap']={occupants=function(it) return animal.container==it and {animal} or {} end},
    ['internal/resident-contracts/map_position']={same=same,copy=function(p) return pos(p.x,p.y) end},
    ['resident-contracts']={save=function() save_count=save_count+1 end},
}
local env=setmetatable({
    reqscript=function(name) return assert(modules[name],name) end,
    df={item_type=item_type,animal_training_level={Trained='trained'},unit_relationship_type={PetOwner='owner'},
        misc_trait_type={RevertWildTimer='training'},
        adventure_game_loop_type={TAKING_INPUT='input'},general_ref_type={CONTAINS_UNIT='unit'},
        global={world=world,adventure=game},item={find=function(id) return id==80 and cage or id==81 and other_cage end}},
    dfhack={
        isMapLoaded=function() return true end,
        matinfo={decode=function(it) return it.material end},
        maps={getTileBlock=function() return block end},
        units={getCasteRaw=function(unit) return unit.raw end,isAlive=function(unit) return not unit.dead end,
            isOpposedToLife=function() return false end,isTamable=function(unit) return unit.trainable end,
            isTame=function(unit) return unit.flags1.tame end,getContainer=function(unit) return unit.container end,
            getMiscTrait=function(unit) unit.training=unit.training or {value=0};return unit.training end,
            getReadableName=function() return 'ibex' end,
            teleport=function(unit,p)
                unit.pos=pos(p.x,p.y)
                unit.container=nil
                unit.flags1.caged=false
                return true
            end},
        items={getGeneralRef=function(it) return animal.container==it end,
            remove=function(it) it.flags.removed=true;return true end},
    },
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/livestock_training.lua','t',env))()

local ok,why=env.start(actor,book,animal.id,cage.pos,meat.id)
assert(not ok and why=='Bring suitable raw food for this animal.' and meat.count==3)
on_hand={plant,specific_plant}
animal.trainable=false
assert(not env.start(actor,book,animal.id,cage.pos,plant.id))
animal.trainable=true
animal.container=other_cage
assert(not env.start(actor,book,animal.id,cage.pos,plant.id))
assert(not env.release(actor,book,animal.id,cage.pos))
animal.container=cage
tameable.specific_food.plant={4}
assert(not env.start(actor,book,animal.id,cage.pos,plant.id))
assert(env.start(actor,book,animal.id,cage.pos,specific_plant.id))
assert(not env.start(actor,book,animal.id,cage.pos,specific_plant.id))
world.frame_counter=5
assert(env.update(book,actor) and record.progress==5 and not specific_plant.flags.removed)
env.reset()
world.frame_counter=109
assert(not env.update(book,actor) and record.progress==5)
assert(env.start(actor,book,animal.id,cage.pos,specific_plant.id))
actor.pos=pos(6,5)
world.frame_counter=114
assert(not env.update(book,actor) and record.progress==5 and not specific_plant.flags.removed)
assert(env.start(actor,book,animal.id,cage.pos,specific_plant.id))
world.frame_counter=127
assert(env.update(book,actor) and record.status=='trained' and record.progress==18)
assert(animal.flags1.caged and animal.flags1.tame and animal.training_level=='trained' and animal.relationship_ids.owner==actor.id)
assert(animal.training.value>=100800)
assert(record.figure==91 and animal.civ_id==actor.civ_id and not animal.flags2.roaming_wilderness_population_source)
assert(specific_plant.flags.removed and plant.count==3 and #messages==1)
assert(not env.update(book,actor) and not env.start(actor,book,animal.id,cage.pos,specific_plant.id))
can_release=false
assert(not env.release(actor,book,animal.id,cage.pos) and animal.container==cage)
can_release=true
assert(env.release(actor,book,animal.id,cage.pos) and record.status=='loose_tame')
assert(not animal.container and not animal.flags1.caged and not env.release(actor,book,animal.id,cage.pos))
assert(save_count==1 and record.cage==cage.id)
print('Training checks raw food and the original cage, preserves progress, and applies training and release once.')
