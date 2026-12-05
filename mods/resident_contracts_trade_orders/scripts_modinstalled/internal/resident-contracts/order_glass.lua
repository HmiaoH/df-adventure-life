-- Green glass uses the real sand inside the selected bag. The bag itself stays with its owner.
--@ module=true
local B,F,I,J=df.building_type,df.furnace_type,df.item_type,df.job_type

local function sand_mask()
    local filter=df.job_item:new()
    filter.flags1.sand_bearing=true
    local mask=filter.flags1.whole
    filter:delete()
    return mask
end

local sand_bearing=sand_mask()

function template(_,building,recipe,inputs)
    if not building or building:getType()~=B.Furnace or df.building.find(building.id)~=building
            or building:getBuildStage()~=building:getMaxBuildStage() or not inputs then return end
    local ordinary=building:getSubtype()==F.GlassFurnace
    if not ordinary and building:getSubtype()~=F.MagmaGlassFurnace then return end
    local button=recipe.button
    local green=dfhack.matinfo.find('GLASS_GREEN')
    if not green or button.material~=green.type or button.matgloss~=green.index
            or (button.jobtype~=J.MakeFlask and button.jobtype~=J.MakeGoblet)
            or #inputs~=(ordinary and 2 or 1) then return end

    local sand,fuel
    for _,slot in ipairs(inputs) do
        if slot.quantity~=1 then return end
        if not sand and slot.flags1 & sand_bearing~=0 then
            sand=slot
        elseif ordinary and not fuel and slot.item_type==I.BAR and slot.mat_type==df.builtin_mats.COAL then
            fuel=slot
        else return end
    end
    if not sand or ordinary and not fuel then return end
    sand.primary,sand.sand=true,true
    if fuel then fuel.fuel=true end
    return inputs,{mt=green.type,mi=green.index,count=3}
end

local function usable(item,unit)
    local f=item.flags
    local owner=dfhack.items.getOwner(item)
    return not (f.hidden or f.forbid or f.in_job or f.in_building or f.removed or f.garbage_collect or
        f.artifact or f.artifact_mood or item:getMagic() or owner and owner.id~=unit.id) and
        #item.specific_refs==0 and item.world_data_id<0
end

function sand_parts(slot,bag,owner)
    if not slot.sand or not owner or not bag or bag:getType()~=I.BAG or not bag:isSandBearing() then return end
    local seen={}
    local container=bag
    while container do
        if seen[container.id] or not usable(container,owner) then return end
        seen[container.id]=true
        container=dfhack.items.getContainer(container)
    end

    local parts={}
    -- One native batch empties the bag. Keep every sand stack's own ID and size.
    for _,item in ipairs(dfhack.items.getContainedItems(bag)) do
        local mat=dfhack.matinfo.decode(item)
        local n=item:getStackSize()
        if seen[item.id] or dfhack.items.getContainer(item)~=bag or item:getType()~=I.POWDER_MISC
                or not mat or not mat.inorganic or not mat.inorganic.flags.SOIL_SAND or not usable(item,owner)
                or n<1 or item:getTotalDimension()<=0 then return end
        seen[item.id]=true
        parts[#parts+1]={id=item.id,n=n,role='raw',container=bag.id}
    end
    if #parts>0 then return parts end
end
