-- Train the exact captured unit, using its cage and the selected food stack.
--@ module=true
local access=reqscript('internal/resident-contracts/livestock_access')
local trap=reqscript('internal/resident-contracts/livestock_trap')
local identity=reqscript('internal/resident-contracts/livestock_identity')
local positions=reqscript('internal/resident-contracts/map_position')
local I=df.item_type
local levels=df.animal_training_level
local recent_training_ticks=100800
local ready_message='Free a hand and finish your current action first.'
local missing_animal='The animal is no longer in that cage within reach.'
local no_food='Bring suitable raw food for this animal.'
local current

local function trainer_food(caste,item)
    local t=item:getType()
    local mat=dfhack.matinfo.decode(item)
    if not mat or item:getStackSize()<=0 then return false end
    local specific=caste.specific_food
    if #specific.creature>0 or #specific.plant>0 then
        local rows=mat.creature and specific.creature or mat.plant and specific.plant
        local match=false
        for _,index in ipairs(rows or {}) do if index==mat.index then match=true;break end end
        if not match then return false end
    end
    local flags=mat.material.flags
    local flesh=mat.creature and ((t==I.MEAT and flags.MEAT) or t==I.FISH or t==I.FISH_RAW)
    local plants=mat.plant and flags.EDIBLE_RAW and (t==I.PLANT or t==I.PLANT_GROWTH)
    if #specific.creature>0 or #specific.plant>0 then return flesh or plants end
    if caste.flags.CARNIVORE then return flesh end
    return plants
end

local function can_tame(unit)
    local caste=dfhack.units.getCasteRaw(unit)
    if not caste or not dfhack.units.isAlive(unit) or dfhack.units.isOpposedToLife(unit) or not dfhack.units.isTamable(unit)
            or caste.flags.CAN_LEARN or caste.flags.CAN_SPEAK or caste.flags.IMMOBILE_LAND or dfhack.units.isTame(unit)
            or unit.relationship_ids[df.unit_relationship_type.PetOwner]>=0 then return end
    return caste
end

local function cages(adv,pos)
    local items={}
    local function add(item)
        if item and item:getType()==I.CAGE and dfhack.items.getGeneralRef(item,df.general_ref_type.CONTAINS_UNIT)
                and access.movable(item,adv) then items[#items+1]=item end
    end
    local block=dfhack.maps.getTileBlock(pos)
    for _,id in ipairs(block and block.items or {}) do
        local it=df.item.find(id)
        if it and it.flags.on_ground and positions.same(it.pos,pos) then add(it) end
    end
    if positions.same(adv.pos,pos) then
        for _,item in ipairs(access.supplies(adv,function(it) return not it.flags.on_ground end)) do add(item) end
    end
    return items
end

local function find_animal(adv,book,unit_id,pos)
    local a=book.livestock and book.livestock.animals[tostring(unit_id)]
    if not a or not access.reachable(adv,pos) then return end
    for _,cage in ipairs(cages(adv,pos)) do
        if cage.id==a.cage then
            for _,unit in ipairs(trap.occupants(cage)) do
                if unit.id==unit_id and unit.race==a.race and unit.caste==a.caste then return unit,cage,a end
            end
        end
    end
end

local function food(adv,caste,id)
    for _,item in ipairs(access.supplies(adv,function(item) return trainer_food(caste,item) end)) do
        if item.id==id then return item end
    end
end

local function stop()
    current=nil
end

function start(adv,book,id,pos,food_id)
    if not access.ready(adv,book) then return nil,ready_message end
    local unit,_,animal=find_animal(adv,book,id,pos)
    local caste=unit and can_tame(unit)
    if not caste or animal.status~='caught' then return nil,'This animal cannot be tamed.' end
    if not food(adv,caste,food_id) then return nil,no_food end
    if current then return nil,'Finish or stop the current animal training first.' end
    current={adv=adv.id,unit=id,food=food_id,cage_position=positions.copy(pos),actor_position=positions.copy(adv.pos),
        frame=df.global.world.frame_counter}
    return true,'Stay next to the cage and wait a short time to tame the animal.'
end

local function feed(unit,adv,item,animal)
    local figure=identity.adopt(unit,adv)
    if not figure then return false end
    local n=item:getStackSize()
    if n>1 then item:setStackSize(n-1)
    elseif not dfhack.items.remove(item) then return false end
    unit.flags1.tame=true
    unit.training_level=levels.Trained
    local training=dfhack.units.getMiscTrait(unit,df.misc_trait_type.RevertWildTimer,true)
    if training then training.value=math.max(training.value,recent_training_ticks) end
    unit.relationship_ids[df.unit_relationship_type.PetOwner]=adv.id
    unit.civ_id=adv.civ_id
    unit.flags2.roaming_wilderness_population_source=false
    unit.flags2.roaming_wilderness_population_source_not_a_map_feature=false
    animal.figure=figure
    identity.place(unit,animal)
    return true
end

function update(book,adv)
    if not current then return end
    if not adv or current.adv~=adv.id or not dfhack.isMapLoaded() or not positions.same(adv.pos,current.actor_position) then return stop() end
    local frame=df.global.world.frame_counter
    if frame==current.frame then return end
    local unit,_,animal=find_animal(adv,book,current.unit,current.cage_position)
    local caste=unit and can_tame(unit)
    local item=caste and food(adv,caste,current.food)
    if not item or animal.status~='caught' then return stop() end
    local g=df.global.adventure
    if g.player_control_state~=df.adventure_game_loop_type.TAKING_INPUT then return end
    local elapsed=frame-current.frame
    current.frame=frame
    if elapsed<1 or not access.ready(adv,book) then return stop() end
    local total=caste.flags.PET_EXOTIC and 18 or 12
    local progress=math.min(total,(animal.progress or 0)+elapsed)
    if progress==total then
        stop()
        if not feed(unit,adv,item,animal) then return end
        animal.status='trained'
        animal.food=item.id
        access.show(true,('You tame the %s.'):format(dfhack.units.getReadableName(unit)))
    end
    animal.progress=progress
    return true
end

function release(adv,book,id,pos)
    if not access.ready(adv,book) then return nil,ready_message end
    local unit,cage,animal=find_animal(adv,book,id,pos)
    if not unit or not dfhack.units.isAlive(unit) then return nil,missing_animal end
    if current and current.unit==id then stop() end
    if not access.walkable(pos) or not dfhack.units.teleport(unit,pos)
            or unit.flags1.caged or dfhack.units.getContainer(unit) then return nil,'The animal could not be released here.' end
    cage.flags.weight_computed=false
    animal.status=animal.status=='trained' and 'loose_tame' or 'released'
    reqscript('resident-contracts').save()
    return true,('You release the %s from the cage.'):format(dfhack.units.getReadableName(unit))
end

function reset()
    stop()
end

function add_rows(rows,adv,book,pos,open,back)
    if not book.livestock or not access.reachable(adv,pos) then return end
    local origin=positions.copy(pos)
    for _,cage in ipairs(cages(adv,pos)) do
        for _,unit in ipairs(trap.occupants(cage)) do
            local id,name=unit.id,dfhack.units.getReadableName(unit)
            local animal=book.livestock.animals[tostring(id)]
            if animal and animal.cage==cage.id then
                local caste=can_tame(unit)
                if current and current.unit==id then
                    rows[#rows+1]={text=('Stop taming the %s'):format(name),run=stop}
                elseif caste and animal.status=='caught' then
                    local total=caste.flags.PET_EXOTIC and 18 or 12
                    local label=animal.progress and ('Continue taming the %s (%d/%d turns)'):format(name,animal.progress,total)
                        or ('Tame the %s'):format(name)
                    rows[#rows+1]={text=label,run=function()
                        local target=find_animal(adv,book,id,origin)
                        local raw=target and can_tame(target)
                        if not raw then return access.show(nil,missing_animal) end
                        local items=access.supplies(adv,function(item) return trainer_food(raw,item) end)
                        local options=access.item_rows(items,function(fid) access.show(start(adv,book,id,origin,fid)) end)
                        if #options==0 then access.show(nil,no_food) else open(options,back) end
                    end}
                end
                rows[#rows+1]={text=('Release the %s from the cage'):format(name),run=function()
                    access.show(release(adv,book,id,origin))
                end}
            end
        end
    end
end
