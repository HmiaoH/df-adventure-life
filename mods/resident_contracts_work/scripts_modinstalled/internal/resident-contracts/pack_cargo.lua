-- Physical pack animals and cages used by Adventure transport and trade.
--@ module=true
local access=reqscript('internal/resident-contracts/livestock_access')

function pack_animal(unit)
    if not unit or not dfhack.units.isAlive(unit) then return false end
    local raw=dfhack.units.getCasteRaw(unit)
    return raw and raw.flags.PACK_ANIMAL and not (unit.flags1.active_invader or unit.flags1.projectile)
end

function cage_empty(cage)
    if not cage or cage:getType()~=df.item_type.CAGE or #dfhack.items.getContainedItems(cage)>0 then return false end
    for _,ref in ipairs(cage.general_refs) do
        if ref:getType()==df.general_ref_type.CONTAINS_UNIT then return false end
    end
    return true
end

function cage_animal(unit,cage)
    if not (pack_animal(unit) and cage_empty(cage)) or unit.flags1.caged or unit.flags1.chained
            or dfhack.units.getContainer(unit) then return end
    local _,occ=dfhack.maps.getTileFlags(unit.pos)
    if not occ then return end
    local contains=df.general_ref_contains_unitst:new()
    local inside=df.general_ref_contained_in_itemst:new()
    contains.unit_id,inside.item_id=unit.id,cage.id
    cage.general_refs:insert('#',contains)
    unit.general_refs:insert('#',inside)
    unit.flags1.caged=true
    cage.flags.weight_computed=false
    local x,y,z=unit.pos.x,unit.pos.y,unit.pos.z
    local standing,grounded=false,false
    for _,other in ipairs(dfhack.units.getUnitsInBox(x,y,z,x,y,z)) do
        if other.id~=unit.id and not (other.flags1.caged or other.flags1.projectile) then
            if other.flags1.on_ground then grounded=true else standing=true end
        end
    end
    occ.unit,occ.unit_grounded=standing,grounded
    return true
end

function release_cage(unit,cage,target)
    if not (pack_animal(unit) and dfhack.units.getContainer(unit)==cage and access.walkable(target)) then return end
    if not dfhack.units.teleport(unit,target) or unit.flags1.caged or dfhack.units.getContainer(unit) then return end
    cage.flags.weight_computed=false
    return true
end

function reachable(actor,animal)
    if not actor or not pack_animal(animal) or not dfhack.units.isAlive(actor) then return false end
    local f=animal.flags1
    if f.caged or f.inactive or f.left or animal.relationship_ids[df.unit_relationship_type.PetOwner]~=actor.id then
        return false
    end
    local a,p=actor.pos,animal.pos
    return a.z==p.z and math.abs(a.x-p.x)<=9 and math.abs(a.y-p.y)<=9
        and dfhack.maps.getTileBlock(a) and dfhack.maps.getTileBlock(p) and true or false
end
