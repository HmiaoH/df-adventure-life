--@ module=true
local positions=reqscript('internal/resident-contracts/map_position')
local hands=reqscript('internal/resident-contracts/hands')
local inventory=reqscript('internal/resident-contracts/world_items').inventory

function at(building)
    return {x=building.centerx,y=building.centery,z=building.z}
end

function neighbors(pos)
    return {{x=pos.x+1,y=pos.y,z=pos.z},{x=pos.x-1,y=pos.y,z=pos.z},
        {x=pos.x,y=pos.y+1,z=pos.z},{x=pos.x,y=pos.y-1,z=pos.z}}
end

function walkable(pos,allow_hidden)
    local des,occ=dfhack.maps.getTileFlags(pos)
    local tile=dfhack.maps.getTileType(pos)
    if not des or (des.hidden and not allow_hidden) or des.flow_size>=4 or not tile or tile<0 then return false end
    local shape=df.tiletype_shape.attrs[df.tiletype.attrs[tile].shape]
    local building=df.tile_building_occ
    if occ.building==building.Impassable or occ.building==building.Well then return false end
    local b=dfhack.buildings.findAtTile(pos)
    if b and b:getType()==df.building_type.Door and b.door_flags.closed then return false end
    if b and b:getType()==df.building_type.Floodgate and b.gate_flags.closed then return false end
    return shape.walkable
end

function reachable(adv,pos)
    local from=adv.pos
    if not (positions.same(from,pos) or positions.adjacent(from,pos)) or not dfhack.maps.isTileVisible(pos) then return false end
    return from.x==pos.x or from.y==pos.y or walkable{x=from.x,y=pos.y,z=pos.z}
        or walkable{x=pos.x,y=from.y,z=pos.z}
end

function ready(adv,book,leading,holding_input)
    if not adv or not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return false end
    local g=df.global.adventure
    if g.menu~=df.ui_advmode_menu.Default or g.tactical_mode or g.reaction_moment.open
            or g.player_control_state~=df.adventure_game_loop_type.TAKING_INPUT
            or adv.dungeon_control~=df.dungeon_control_state.PROMPT or adv.job.current_job
            or g.local_working.type~=df.adventure_work_type.NONE or (book.fort_job and book.fort_job.state=='active') then return false end
    local f,c=adv.flags1,adv.counters
    return dfhack.units.isAlive(adv) and not (f.on_ground or f.caged or f.rider or f.projectile or adv.flags2.swimming
        or c.unconscious>0 or c.stunned>0 or c.webbed>0 or c.suffocation>0 or hands.cart_busy(adv))
        and (holding_input or hands.free_hands(adv)>0) and (leading or not hands.led_animal(adv))
end

function movable(item,adv,occupied)
    if not item then return false end
    local f=item.flags
    local owner=dfhack.items.getOwner(item)
    return not (f.forbid or f.hidden or f.in_job or f.rotten or f.removed or f.garbage_collect
        or (f.in_building and not occupied)) and #item.specific_refs==0 and item.world_data_id==-1
        and (not owner or owner.id==adv.id)
end

function supplies(adv,accept)
    local out,seen={},{}
    local function add(item)
        if item and not seen[item.id] and movable(item,adv) and accept(item) then
            seen[item.id]=true
            out[#out+1]=item
        end
    end
    for _,item in ipairs(inventory(adv)) do
        local x,y,z=dfhack.items.getPosition(item)
        if x==adv.pos.x and y==adv.pos.y and z==adv.pos.z then add(item) end
    end
    local block=dfhack.maps.getTileBlock(adv.pos)
    for _,id in ipairs(block and block.items or {}) do
        local item=df.item.find(id)
        if item and item.flags.on_ground and positions.same(item.pos,adv.pos) then add(item) end
    end
    return out
end

function complete(building)
    return building and building:getBuildStage()==building:getMaxBuildStage()
        and not dfhack.buildings.markedForRemoval(building) and dfhack.buildings.findAtTile(at(building))==building
end

function show(_,message)
    reqscript('internal/resident-contracts/feedback').show(message)
end

function item_rows(items,choose)
    local rows,names,counts={},{},{}
    for _,item in ipairs(items) do
        local name=dfhack.items.getReadableDescription(item)
        names[item.id]=name
        counts[name]=(counts[name] or 0)+1
    end
    for _,item in ipairs(items) do
        local id,name=item.id,names[item.id]
        if counts[name]>1 then name=('%s #%d'):format(name,id) end
        rows[#rows+1]={text=name,run=function() choose(id) end}
    end
    return rows
end
