-- Physical pens use the real barriers. Restraints store native building/unit links.
--@ module=true
local access=reqscript('internal/resident-contracts/livestock_access')
local lead=reqscript('internal/resident-contracts/lead_animal')
local identity=reqscript('internal/resident-contracts/livestock_identity')
local positions=reqscript('internal/resident-contracts/map_position')
local sites=reqscript('internal/resident-contracts/world_sites')
local buildings=require('dfhack.buildings')
local type,ref=df.building_type,df.general_ref_type
local pending
local visited={}
local pen_limit=64

local function key(pos)
    return ('%d/%d'):format(pos.x,pos.y)
end

local function world_pos(pos)
    local map=df.global.world.map
    return {x=map.region_x*48+pos.x,y=map.region_y*48+pos.y,z=map.region_z+pos.z}
end

local function target_pos(placement)
    local map=df.global.world.map
    return {x=placement.x-map.region_x*48,y=placement.y-map.region_y*48,z=placement.z-map.region_z}
end

local function matching_gate(required,bid,pos)
    if not required then return true end
    local b=df.building.find(bid)
    return positions.same(required,world_pos(pos)) and b:getType()==required.type
        and (required.world_data<0 or b.world_data_id==required.world_data)
end

local function barrier(pos)
    local design=dfhack.maps.getTileFlags(pos)
    local tile=dfhack.maps.getTileType(pos)
    if not design or design.hidden or not tile or tile<0 then return end
    local shape=df.tiletype.attrs[tile].shape
    local basic=df.tiletype_shape.attrs[shape].basic_shape
    if basic==df.tiletype_shape_basic.Wall then return 'wall' end
    local b=dfhack.buildings.findAtTile(pos)
    if access.complete(b) then
        local kind=b:getType()
        if kind==type.Door and b.door_flags.closed then return 'gate',b.id end
        if kind==type.Floodgate and b.gate_flags.closed and not b.gate_flags.opening then return 'gate',b.id end
        if (kind==type.BarsVertical or kind==type.GrateWall) and b.gate_flags.closed and not b.gate_flags.opening then return 'fence' end
    end
    if basic~=df.tiletype_shape_basic.Floor or design.flow_size>=4 then return end
    return 'inside'
end

local function enclosed(origin,required_gate)
    if barrier(origin)~='inside' then return end
    local found={[key(origin)]=true}
    local queue={origin}
    local gate
    local i=1
    while i<=#queue do
        if #queue>pen_limit then return end
        local p=queue[i]
        for _,next_pos in ipairs(access.neighbors(p)) do
            local k=key(next_pos)
            if not found[k] then
                local edge,bid=barrier(next_pos)
                if not edge then return end
                if edge=='inside' then
                    found[k]=true
                    queue[#queue+1]=next_pos
                elseif edge=='gate' and matching_gate(required_gate,bid,next_pos) then gate=math.min(gate or bid,bid) end
            end
        end
        i=i+1
    end
    if gate then return found,gate end
end

local function pen_at(adv,unit,pos)
    if not access.reachable(adv,pos) or not access.reachable(adv,unit.pos) or unit.pos.z~=pos.z then return end
    local caste=dfhack.units.getCasteRaw(unit)
    if not caste or caste.flags.FLIER then return end
    local inside,gate=enclosed(pos)
    return inside and inside[key(unit.pos)] and inside[key(adv.pos)] and gate
end

local function restraint(id)
    local b=id and df.building.find(id)
    if not b or b:getType()~=type.Chain or not access.complete(b) or #b.jobs>0 then return end
    for _,slot in ipairs(b.contained_items) do
        if slot.item and slot.item:getType()==df.item_type.CHAIN and slot.use_mode==df.building_item_role_type.PERM then
            return b,slot.item
        end
    end
end

local function tethered(building,animal)
    if not animal or not animal.flags1.chained or building.chained~=animal or building.assigned~=animal then return false end
    local link=dfhack.units.getGeneralRef(animal,ref.BUILDING_CHAIN)
    return link and link:getBuilding()==building
end

local function animal_record(book,id)
    return book.livestock and book.livestock.animals[tostring(id)]
end

local function remember(unit,record,pos,kind,gate,part)
    identity.place(unit,record)
    local p=world_pos(pos)
    p.kind,p.part,p.site=kind,part,record.site
    local door=gate and df.building.find(gate)
    if door then
        p.gate=world_pos(access.at(door))
        p.gate.world_data,p.gate.type=door.world_data_id,door:getType()
    end
    record.placement=p
    visited[tostring(unit.id)]=true
end

local function bind(b,unit,link)
    link=link or df.general_ref_building_chainst:new()
    link.building_id=b.id
    unit.general_refs:insert('#',link)
    unit.flags1.chained=true
    b.chained,b.assigned=unit,unit
end

function tie(adv,book,id,animal_id)
    if not access.ready(adv,book,true) then return nil,'Free a hand and finish your current action first.' end
    local b,part=restraint(id)
    if not b or b.chained or b.assigned or not access.reachable(adv,access.at(b)) then
        return nil,'The restraint is no longer available.'
    end
    local unit=lead.current(adv)
    if not unit or unit.id~=animal_id or not dfhack.units.isTame(unit) or not access.reachable(adv,unit.pos)
            or not (positions.same(unit.pos,access.at(b)) or positions.adjacent(unit.pos,access.at(b)))
            or dfhack.units.getGeneralRef(unit,ref.BUILDING_CHAIN) then
        return nil,'Lead the animal next to the restraint first.'
    end
    local link=df.general_ref_building_chainst:new()
    if not lead.finish_at_restraint(adv,unit) then link:delete();return nil,'Lead the animal next to the restraint first.' end
    bind(b,unit,link)
    book.livestock=book.livestock or {animals={},traps={}}
    book.livestock.restraints=book.livestock.restraints or {}
    book.livestock.restraints[tostring(b.id)]=unit.id
    local a=animal_record(book,unit.id)
    if a then
        a.status,a.restraint='placed',b.id
        remember(unit,a,access.at(b),'restraint',nil,part.id)
    end
    reqscript('resident-contracts').save()
    return true,('You tie the %s to the restraint.'):format(dfhack.units.getReadableName(unit))
end

function untie(adv,book,id,animal_id)
    if not access.ready(adv,book) then return nil,'Free a hand and finish your current action first.' end
    local b=restraint(id)
    local unit=b and b.chained
    local owned=book.livestock and book.livestock.restraints
    if not unit or unit.id~=animal_id or not tethered(b,unit) or not owned or owned[tostring(id)]~=unit.id
            or not access.reachable(adv,access.at(b)) or not access.reachable(adv,unit.pos) then
        return nil,'The animal is no longer tethered within reach.'
    end
    if not dfhack.units.teleport(unit,unit.pos) or unit.flags1.chained or b.chained or b.assigned then
        return nil,'The animal could not be untied here.'
    end
    owned[tostring(id)]=nil
    local a=animal_record(book,unit.id)
    if a then a.status,a.restraint,a.placement='loose_tame',nil,nil end
    reqscript('resident-contracts').save()
    return true,('You untie the %s.'):format(dfhack.units.getReadableName(unit))
end

function leave_in_pen(adv,book,pos,animal_id)
    if not access.ready(adv,book,true) then return nil,'Free a hand and finish your current action first.' end
    local unit=lead.current(adv)
    if pending or not unit or unit.id~=animal_id or not pen_at(adv,unit,pos) then
        return nil,'Lead the animal inside a pen with a closed gate first.'
    end
    local ok,why=lead.release(adv)
    if not ok then return nil,why end
    pending={adv=adv.id,animal=unit.id,pos=positions.copy(pos),time=dfhack.getTickCount()}
    return true
end

local function finish_pen_release(book,adv)
    if not pending then return end
    if not adv or adv.id~=pending.adv or not dfhack.isMapLoaded() then pending=nil;return end
    local unit=df.unit.find(pending.animal)
    if unit and unit.relationship_ids[df.unit_relationship_type.Dragger]~=adv.id then
        local pos=pending.pos
        local gate=pen_at(adv,unit,pos)
        pending=nil
        if gate then
            local a=animal_record(book,unit.id)
            if a then
                a.status='placed'
                remember(unit,a,pos,'pen',gate)
            end
            access.show(true,('You leave the %s in the pen.'):format(dfhack.units.getReadableName(unit)))
            return a~=nil
        end
    elseif dfhack.getTickCount()-pending.time>750 then pending=nil end
end

local function replace_restraint(pos,part)
    local b=buildings.constructBuilding{type=type.Chain,pos=pos,items={part}}
    if not b then return end
    local ok,finished=pcall(function()
        local job=b.jobs[0]
        if not job or job.job_type~=df.job_type.ConstructBuilding or not dfhack.job.removeJob(job)
                or not dfhack.items.moveToBuilding(part,b,df.building_item_role_type.PERM,true) then return false end
        b:setBuildStage(b:getMaxBuildStage())
        dfhack.buildings.completeBuild(b)
        return true
    end)
    if ok and finished then return b end
    if dfhack.items.getHolderBuilding(part)==b then
        part.flags.in_building=false
        dfhack.items.moveToGround(part,pos)
    end
    b:setBuildStage(0)
    dfhack.buildings.deconstruct(b)
end

local function recover(adv,book,unit,record)
    local placement=record.placement
    local pos=target_pos(placement)
    if not access.reachable(adv,pos) or not access.walkable(pos) then return end
    local site=sites.local_site({pos=pos})
    if placement.site~=(site and site.id) then return end
    local pos_now=unit.pos
    if placement.kind=='pen' then
        local inside=enclosed(pos,placement.gate)
        if not inside or unit.flags1.chained then return end
        if pos_now.z==pos.z and inside[key(pos_now)] then return true end
        if not dfhack.units.teleport(unit,pos) then return end
    else
        local b,part=restraint(record.restraint)
        local replaced=false
        if b and part.id==placement.part and positions.same(access.at(b),pos) and tethered(b,unit) then return true end
        if unit.flags1.chained or dfhack.units.getGeneralRef(unit,ref.BUILDING_CHAIN) then return end
        if b then
            if part.id~=placement.part or not positions.same(access.at(b),pos) or b.chained or b.assigned then return end
        else
            part=df.item.find(placement.part)
            if dfhack.buildings.findAtTile(pos) or not part or part:getType()~=df.item_type.CHAIN or not part.flags.on_ground
                    or not positions.same(part.pos,pos) or not access.movable(part,adv) then return end
            b=replace_restraint(pos,part)
            if not b then return end
            local restraints=book.livestock.restraints
            restraints[tostring(record.restraint)]=nil
            restraints[tostring(b.id)]=unit.id
            record.restraint=b.id
            replaced=true
        end
        if not positions.same(unit.pos,pos) and not dfhack.units.teleport(unit,pos) then
            return nil,replaced -- reuse the installed original fitting when the animal becomes accessible
        end
        bind(b,unit)
    end
    identity.place(unit,record)
    return true,true
end

function update(book,adv)
    local changed=finish_pen_release(book,adv)
    if not book.livestock or not adv or not dfhack.isMapLoaded()
            or df.global.adventure.menu~=df.ui_advmode_menu.Default then return changed end
    for id,record in pairs(book.livestock.animals) do
        if record.status=='placed' and record.placement and record.figure then
            local unit=df.unit.find(tonumber(id))
            if unit and unit.hist_figure_id==record.figure and unit.race==record.race and unit.caste==record.caste
                    and dfhack.units.isActive(unit) and dfhack.units.isAlive(unit) and dfhack.units.isTame(unit)
                    and not (unit.flags1.caged or unit.flags1.rider or unit.flags1.ridden or unit.flags1.projectile)
                    and unit.relationship_ids[df.unit_relationship_type.PetOwner]==adv.id then
                local dragger=unit.relationship_ids[df.unit_relationship_type.Dragger]
                if dragger==adv.id and record.placement.kind=='pen' then
                    record.status,record.placement='loose_tame',nil
                    changed=true
                elseif dragger<0 and not visited[id] then
                    local done,recovered=recover(adv,book,unit,record)
                    visited[id]=done or nil
                    changed=changed or recovered
                end
            end
        end
    end
    return changed
end

function map_loaded()
    visited={}
end

function reset()
    pending=nil
end

function add_rows(rows,adv,book,pos)
    if not access.reachable(adv,pos) then return end
    local b=dfhack.buildings.findAtTile(pos)
    local unit=lead.current(adv)
    local origin=positions.copy(pos)
    if b and restraint(b.id) then
        local id=b.id
        if unit and not b.chained and not b.assigned and access.reachable(adv,unit.pos) then
            local animal_id=unit.id
            rows[#rows+1]={text=('Tie the %s to the restraint'):format(dfhack.units.getReadableName(unit)),
                run=function() access.show(tie(adv,book,id,animal_id)) end}
        elseif b.chained and tethered(b,b.chained) and book.livestock and book.livestock.restraints
                and book.livestock.restraints[tostring(id)]==b.chained.id then
            local animal_id=b.chained.id
            rows[#rows+1]={text=('Untie the %s'):format(dfhack.units.getReadableName(b.chained)),
                run=function() access.show(untie(adv,book,id,animal_id)) end}
        end
    end
    if unit and pen_at(adv,unit,pos) then
        local id=unit.id
        rows[#rows+1]={text=('Leave the %s in the pen'):format(dfhack.units.getReadableName(unit)),
            run=function() access.show(leave_in_pen(adv,book,origin,id)) end}
    end
    for id,record in pairs(book.livestock and book.livestock.animals or {}) do
        if not visited[id] and record.status=='placed' and record.placement and positions.same(pos,target_pos(record.placement)) then
            rows[#rows+1]={text='The original animal or fittings are awaiting verification here.',read_only=true}
            return
        end
    end
end
