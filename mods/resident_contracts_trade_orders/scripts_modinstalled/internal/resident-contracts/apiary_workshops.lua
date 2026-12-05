-- Rules needed to select and collect the vanilla apiary products.
--@ module=true
local I=df.item_type
local PRESS,MEAD,WAX='PRESS_HONEYCOMB','MAKE_MEAD','MAKE_WAX_CRAFTS'
local crafts={I.FIGURINE,I.AMULET,I.SCEPTER,I.CROWN,I.RING,I.EARRING,I.BRACELET}

function uses_raw_filter(code)
    return code==PRESS or code==MEAD or code==WAX or code=='MAKE_CLAY_HIVE'
end

function products(raw)
    local code=raw.code
    if code==WAX then
        local p=#raw.products==1 and raw.products[0]
        if p and df.reaction_product_itemst:is_instance(p) and p.flags.CRAFTS then return crafts end
    elseif (code==PRESS or code==MEAD) and #raw.products>0 then
        local p=raw.products[0]
        local expected=code==PRESS and I.LIQUID_MISC or I.DRINK
        if not p or not df.reaction_product_itemst:is_instance(p) or p.item_type~=expected or
                p.product_to_container=='' then return end
        if code==MEAD and #raw.products==1 then return {expected} end
        local cake=#raw.products==2 and raw.products[1]
        if code==PRESS and cake and df.reaction_product_itemst:is_instance(cake) and
                cake.item_type==I.GLOB and cake.flags.PRESSED then return {expected,I.GLOB} end
    end
end

function input_name(code,reagent)
    if code==PRESS then
        if reagent=='honeycomb' then return 'Unpressed honeycomb' end
        if reagent=='liquid container' then return 'Empty non-absorbing jug' end
    elseif code==MEAD then
        if reagent=='honey container' then return 'Jug of honey' end
        if reagent=='barrel/pot' then return 'Empty barrel or non-absorbing food pot' end
    elseif code==WAX and reagent=='wax' then
        return 'Wax cake'
    end
end

function container_product(code)
    if code==PRESS then return I.LIQUID_MISC end
    if code==MEAD then return I.DRINK end
end

function claim_container(job,building,destination,kind)
    for _,source in ipairs(job.inputs) do
        local container=df.item.find(source.id)
        if container and not container.flags.removed then
            for _,item in ipairs(dfhack.items.getContainedItems(container)) do
                if item.id>=job.builtin_first and item:getType()==kind then
                    if container.flags.on_ground or container.flags.in_inventory then return true end
                    for _,slot in ipairs(building.contained_items) do
                        if slot.item==container and slot.use_mode==df.building_item_role_type.TEMP then
                            return dfhack.items.moveToGround(container,destination)
                        end
                    end
                end
            end
        end
    end
    return false
end
