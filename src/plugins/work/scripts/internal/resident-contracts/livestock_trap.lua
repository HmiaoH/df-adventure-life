-- Adventure work around a native cage-trap building and its original items.
--@ module=true
local buildings=require('dfhack.buildings')
local access=reqscript('internal/resident-contracts/livestock_access')
local poslib=reqscript('internal/resident-contracts/map_position')
local hands=reqscript('internal/resident-contracts/hands')
local I,R=df.item_type,df.general_ref_type
local ready_message='Finish your current action before working on the cage trap.'
local no_cage='Hold an empty cage in your hands.'
local no_mechanism='Bring a mechanism.'
local missing_trap='The cage trap is no longer available.'
local last_frame

local function animal_ref(ref)
    return ref:getType()==R.CONTAINS_UNIT
end

local function empty_cage(item)
    return item:getType()==I.CAGE and item:getStackSize()==1 and #dfhack.items.getContainedItems(item)==0
        and not dfhack.items.getGeneralRef(item,R.CONTAINS_UNIT) and not dfhack.items.getGeneralRef(item,R.BUILDING_CAGED)
end

local function mechanism(item)
    return item:getType()==I.TRAPPARTS and item:getStackSize()==1
        and not dfhack.items.getGeneralRef(item,R.BUILDING_TRIGGER) and not dfhack.items.getGeneralRef(item,R.BUILDING_TRIGGERTARGET)
end

local function selected(adv,id,accept)
    for _,item in ipairs(access.supplies(adv,accept)) do if item.id==id then return item end end
end

local function held_cages(adv)
    local cages={}
    for _,item in ipairs(hands.held_items(adv)) do
        if empty_cage(item) and access.movable(item,adv) then cages[#cages+1]=item end
    end
    return cages
end

local function held_cage(adv,id)
    for _,item in ipairs(held_cages(adv)) do if item.id==id then return item end end
end

local function at_site(adv,pos)
    if poslib.same(adv.pos,pos) or not access.reachable(adv,pos) or not access.walkable(pos)
            or dfhack.buildings.findAtTile(pos) then return false end
    local tile=dfhack.maps.getTileType(pos)
    local shape=df.tiletype.attrs[tile].shape
    local des,occ=dfhack.maps.getTileFlags(pos)
    return shape==df.tiletype_shape.FLOOR and des.flow_size==0 and not occ.unit and not occ.unit_grounded and not occ.item
end

local function trap_record(book,id)
    local record=book.livestock and book.livestock.traps[tostring(id)]
    local trap=record and df.building.find(id)
    if trap and trap:getType()==df.building_type.Trap and trap:getSubtype()==df.trap_type.CageTrap
            and access.complete(trap) then
        for _,slot in ipairs(trap.contained_items) do
            if slot.item and slot.item.id==record.mechanism and slot.use_mode==df.building_item_role_type.PERM then
                return trap,record
            end
        end
    end
end

local function armed_cage(trap,record)
    if not record.cage then return end
    for _,slot in ipairs(trap.contained_items) do
        if slot.item and slot.item.id==record.cage and slot.item:getType()==I.CAGE
                and slot.use_mode==df.building_item_role_type.TEMP then return slot.item end
    end
end

local function load(trap,record,cage)
    if not dfhack.items.moveToBuilding(cage,trap,df.building_item_role_type.TEMP,true) then return false end
    trap.state=0
    record.cage=cage.id
    return true
end

function build(adv,book,pos,mechanism_id,cage_id)
    if not access.ready(adv,book,false,true) then return nil,ready_message end
    if not at_site(adv,pos) then return nil,'Choose a clear floor tile next to you.' end
    local cage=held_cage(adv,cage_id)
    if not cage then return nil,no_cage end
    local part=selected(adv,mechanism_id,mechanism)
    if not part then return nil,no_mechanism end
    local trap=buildings.constructBuilding{type=df.building_type.Trap,subtype=df.trap_type.CageTrap,pos=pos,items={part}}
    if not trap then return nil,'The cage trap could not be built here.' end
    local record={mechanism=part.id}
    local function abort()
        if record.cage then
            cage.flags.in_building=false
            dfhack.items.moveToGround(cage,adv.pos)
        end
        if dfhack.items.getHolderBuilding(part)==trap then
            part.flags.in_building=false
            dfhack.items.moveToGround(part,adv.pos)
        end
        trap:setBuildStage(0)
        dfhack.buildings.deconstruct(trap)
        return nil,'The cage trap could not be built here.'
    end
    local job=trap.jobs[0]
    if not job or job.job_type~=df.job_type.ConstructBuilding or not dfhack.job.removeJob(job) then return abort() end
    if not dfhack.items.moveToBuilding(part,trap,df.building_item_role_type.PERM,true) then return abort() end
    trap:setBuildStage(trap:getMaxBuildStage())
    dfhack.buildings.completeBuild(trap)
    -- completeBuild makes the construction materials permanent. Load the
    -- removable cage afterward so it stays a distinct native trap component.
    if not load(trap,record,cage) then return abort() end
    book.livestock=book.livestock or {animals={},traps={}}
    book.livestock.traps[tostring(trap.id)]=record
    reqscript('resident-contracts').save()
    return true,'You set a cage trap.'
end

function arm(adv,book,id,cage_id)
    if not access.ready(adv,book,false,true) then return nil,ready_message end
    local trap,record=trap_record(book,id)
    if not trap or record.cage or #trap.jobs>0 or not access.reachable(adv,access.at(trap)) then return nil,missing_trap end
    local cage=held_cage(adv,cage_id)
    if not cage then return nil,no_cage end
    if not load(trap,record,cage) then return nil,'The cage could not be installed.' end
    reqscript('resident-contracts').save()
    return true,'You reload the cage trap.'
end

function occupants(cage)
    local found={}
    for _,ref in ipairs(cage.general_refs) do
        if animal_ref(ref) then
            local unit=ref:getUnit()
            if unit and unit.flags1.caged and dfhack.units.getContainer(unit)==cage then found[#found+1]=unit end
        end
    end
    return found
end

local function track(book,record,cage,trap,source)
    for _,unit in ipairs(occupants(cage)) do
        local key=tostring(unit.id)
        local prior=book.livestock.animals[key]
        if not prior or prior.cage~=cage.id or prior.status=='released' or prior.status=='placed' then
            local tracked=prior and prior.race==unit.race and prior.caste==unit.caste and prior or {race=unit.race,caste=unit.caste}
            tracked.cage,tracked.trap,tracked.source=cage.id,trap.id,source
            tracked.status=dfhack.units.isTame(unit) and 'trained' or 'caught'
            tracked.restraint,tracked.placement=nil,nil
            if tracked.status=='caught' then tracked.progress,tracked.food=nil,nil end
            book.livestock.animals[key]=tracked
            record.capture=source
        end
    end
end

local function eligible(unit,adv)
    local f,ext,caste=unit.flags1,unit.flags2,dfhack.units.getCasteRaw(unit)
    local links=unit.relationship_ids
    return unit.id~=adv.id and ext.roaming_wilderness_population_source and not ext.swimming and caste
        and not (caste.flags.CAN_LEARN or caste.flags.CAN_SPEAK or caste.flags.TRAPAVOID or caste.flags.IMMOBILE_LAND or f.on_ground
            or f.caged or f.chained or f.ridden or f.rider or f.projectile or f.inactive or f.left or f.merchant
            or f.active_invader or f.marauder or f.hidden_in_ambush or unit.job.current_job)
        and links[df.unit_relationship_type.PetOwner]<0 and links[df.unit_relationship_type.Dragger]<0
        and dfhack.units.isAlive(unit) and not dfhack.units.isTame(unit) and not dfhack.units.isOpposedToLife(unit)
end

-- Adventure does not always trip a fortress trap for a roaming animal. Observe
-- its actual arrival on an armed tile after a turn and attach the same native
-- cage references if the engine has not already captured it.
local function cage_unit(trap,cage,unit)
    local captured=df.general_ref_contains_unitst:new()
    local container=df.general_ref_contained_in_itemst:new()
    captured.unit_id,container.item_id=unit.id,cage.id
    cage.general_refs:insert('#',captured)
    unit.general_refs:insert('#',container)
    unit.flags1.caged=true
    cage.flags.weight_computed=false
    trap.state=1
    local _,occ=dfhack.maps.getTileFlags(unit.pos)
    local x,y,z=unit.pos.x,unit.pos.y,unit.pos.z
    occ.unit=#dfhack.units.getUnitsInBox(x,y,z,x,y,z,function(other)
        return other.id~=unit.id and not other.flags1.caged and not other.flags1.projectile and not other.flags1.on_ground
    end)>0
end

function update(book,adv)
    if not book.livestock or not adv or not dfhack.isMapLoaded() then return end
    local frame=df.global.world.frame_counter
    if last_frame==frame then return end
    local local_turn=last_frame and frame>last_frame
    last_frame=frame
    local changed
    for id in pairs(book.livestock.traps) do
        local trap,record=trap_record(book,tonumber(id))
        local cage=trap and armed_cage(trap,record)
        if trap and not cage and record.cage then
            local previous=df.item.find(record.cage)
            if previous then track(book,record,previous,trap,'native_trap') end
            record.cage,record.capture=nil,nil
            changed=true
        elseif cage and not record.capture then
            if dfhack.items.getGeneralRef(cage,R.CONTAINS_UNIT) then
                track(book,record,cage,trap,'native_trap')
                changed=record.capture~=nil or changed
            elseif local_turn and trap.state==0 and not trap.stop_flags.disabled and trap.ready_timeout==0 and empty_cage(cage) then
                local p=access.at(trap)
                local candidates=dfhack.units.getUnitsInBox(p.x,p.y,p.z,p.x,p.y,p.z,function(unit) return eligible(unit,adv) end)
                if #candidates>0 then
                    table.sort(candidates,function(a,b) return a.id<b.id end)
                    cage_unit(trap,cage,candidates[1])
                    track(book,record,cage,trap,'adventure_trap')
                    changed=true
                end
            end
        end
    end
    return changed
end

function reset()
    last_frame=nil
end

function collect(adv,book,id)
    if not access.ready(adv,book) then return nil,'Free a hand and finish your current action first.' end
    local trap,record=trap_record(book,id)
    local cage=trap and armed_cage(trap,record)
    if not cage or #trap.jobs>0 or not access.reachable(adv,access.at(trap)) or not access.movable(cage,adv,true) then
        return nil,missing_trap
    end
    if dfhack.items.getGeneralRef(cage,R.CONTAINS_UNIT) and not record.capture then track(book,record,cage,trap,'native_trap') end
    cage.flags.in_building=false
    if not dfhack.items.moveToGround(cage,adv.pos) then
        cage.flags.in_building=true
        return nil,'The cage could not be removed.'
    end
    trap.state=1
    record.cage,record.capture=nil,nil
    reqscript('resident-contracts').save()
    return true,'You set the trap cage down at your feet.'
end

function add_rows(rows,adv,book,pos,open,back)
    local b=dfhack.buildings.findAtTile(pos)
    local trap,record
    if b then trap,record=trap_record(book,b.id) end
    if trap and access.reachable(adv,pos) then
        local id=trap.id
        local cage=armed_cage(trap,record)
        if cage then
            rows[#rows+1]={text=#occupants(cage)>0 and 'Collect the occupied trap cage' or 'Remove the cage from the trap',
                run=function() access.show(collect(adv,book,id)) end}
        elseif not record.cage then
            rows[#rows+1]={text='Reload the cage trap',run=function()
                local options=access.item_rows(held_cages(adv),function(cid) access.show(arm(adv,book,id,cid)) end)
                if #options==0 then access.show(nil,no_cage) else open(options,back) end
            end}
        end
        return
    end
    if not at_site(adv,pos) then return end
    local origin=poslib.copy(pos)
    rows[#rows+1]={text='Set cage trap',run=function()
        local function parts()
            if #held_cages(adv)==0 then access.show(nil,no_cage);return end
            local options=access.item_rows(access.supplies(adv,mechanism),function(mid)
                local cages=access.item_rows(held_cages(adv),function(cid) access.show(build(adv,book,origin,mid,cid)) end)
                if #cages==0 then access.show(nil,no_cage) else open(cages,parts) end
            end)
            if #options==0 then access.show(nil,no_mechanism) else open(options,back) end
        end
        parts()
    end}
end
