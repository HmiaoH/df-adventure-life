--@ module=true
local B,I=df.building_type,df.item_type
local prefix='reaction/'
local world,count,recipes,by_id,native_recipes,native_by_code
local input_kinds={[I.WOOD]='wood',[I.BOULDER]='stone',[I.SKIN_TANNED]='leather',[I.ROUGH]='gem'}

local function stations(reaction)
    local building=reaction.building
    local result={}
    for i,kind in ipairs(building.type) do
        local sub=building.subtype[i]
        if (kind==B.Workshop or kind==B.Furnace) and sub>=0 then
            result[#result+1]={kind=kind,sub=sub,custom=building.custom[i]}
        end
    end
    return result
end

local function native_definition(reaction)
    if not reaction.flags.ADVENTURE_MODE_ENABLED or reaction.flags.FUEL or reaction.flags.AUTOMATIC or
            #reaction.products==0 or #reaction.reagents==0 then return end
    local shops=stations(reaction)
    if #shops==0 then return end
    local inputs={}
    for _,reagent in ipairs(reaction.reagents) do
        if not df.reaction_reagent_itemst:is_instance(reagent) or reagent.quantity<=0 or
                reagent.flags.IN_CONTAINER or #reagent.contains>0 then return end
        inputs[reagent.code]=true
    end
    for _,product in ipairs(reaction.products) do
        if not df.reaction_product_itemst:is_instance(product) or product.probability~=100 or product.count<1 or
                product.item_type<0 or product.product_to_container~='' or product.flags.CRAFTS or
                product.flags.USE_REAGENT_ITEM then return end
        if (product.flags.GET_MATERIAL_SAME or product.flags.GET_MATERIAL_PRODUCT) and
                not inputs[product.get_material.reagent_code] then return end
        for _,flag in ipairs{'PASTE','PRESSED','USE_FULL_REACTION_PRODUCT_CLASS','TRANSFER_ARTIFACT_STATUS'} do
            if product.flags[flag] then return end
        end
    end
    return {id=prefix..reaction.code,code=reaction.code,index=reaction.index,category='work',stations=shops,shop=shops[1].sub,
        label=reaction.name:gsub('^%l',string.upper),skill=reaction.skill>=0 and reaction.skill or nil,effort=44,
        single_product=#reaction.products==1}
end

local function definition(reaction,native)
    if not native.single_product or #reaction.reagents>2 then return end
    local product=reaction.products[0]
    if not product.flags.GET_MATERIAL_SAME or product.flags.GET_MATERIAL_PRODUCT then return end
    local material,tool,input
    for i,reagent in ipairs(reaction.reagents) do
        if reagent.quantity~=1 or reagent.min_dimension>0 then return end
        if reagent.flags.PRESERVE_REAGENT then
            if tool or not reagent.flags3.edged then return end
            tool=i
        else
            if material then return end
            material,input=i,input_kinds[reagent.item_type]
        end
    end
    if not input or product.get_material.reagent_code~=reaction.reagents[material].code then return end
    local desc=tool and 'Choose the material and an edged tool.' or 'Choose the material.'
    return {id=native.id,code=native.code,index=native.index,category=native.category,stations=native.stations,shop=native.shop,
        label=native.label,detail=desc,product=product.item_type,product_subtype=product.item_subtype,
        material_slot=material,tool_slot=tool,input=input,skill=native.skill,effort=native.effort}
end

local function refresh()
    local w=df.global.world
    local current_world=w and w.world_data
    local raws=w and w.raws and w.raws.reactions
    local entries=raws and raws.reactions
    if recipes and world==current_world and count==(entries and #entries or 0) then return end
    world,count=current_world,entries and #entries or 0
    recipes,by_id,native_recipes,native_by_code={},{},{},{}
    for _,reaction in ipairs(entries or {}) do
        local native=native_definition(reaction)
        if native then
            native_recipes[#native_recipes+1]=native
            native_by_code[native.code]=native
            local recipe=definition(reaction,native)
            if recipe then recipes[#recipes+1]=recipe;by_id[recipe.id]=recipe end
        end
    end
end

dfhack.onStateChange.resident_contracts_workshop_reactions=function(event)
    if event==SC_WORLD_UNLOADED then world,count,recipes,by_id,native_recipes,native_by_code=nil,nil,nil,nil,nil,nil end
end

function list()
    refresh()
    return recipes
end

function get(id)
    if id and id:sub(1,#prefix)==prefix then
        refresh()
        return by_id[id]
    end
end

function native_list()
    refresh()
    return native_recipes
end

function for_code(code)
    refresh()
    return native_by_code[code]
end

function material_kind(item_type)
    return input_kinds[item_type]
end

function matches_building(recipe,building)
    if not building then return false end
    for _,station in ipairs(recipe.stations) do
        if building:getType()==station.kind and building:getSubtype()==station.sub and
                (station.custom<0 or building:getCustomType()==station.custom) then return true end
    end
    return false
end

local function resolve(recipe)
    local reaction=df.global.world.raws.reactions.reactions[recipe.index]
    if reaction and reaction.code==recipe.code and reaction.flags.ADVENTURE_MODE_ENABLED then return reaction end
end

function matches_item(recipe,item,tool)
    local slot=tool and recipe.tool_slot or not tool and recipe.material_slot
    local reaction=slot and resolve(recipe)
    return reaction and reaction.reagents[slot]:matchesRoot(item,reaction.index)
end

function attach(native,recipe,material,tool)
    local reaction=assert(resolve(recipe),'The reaction is no longer available.')
    for slot,reagent in ipairs(reaction.reagents) do
        reagent:contribute_to_job_req(native.job_items,slot,reaction.index)
        local item=slot==recipe.material_slot and material or tool
        assert(dfhack.job.attachJobItem(native,item,df.job_role_type.Reagent,slot,-1),'Could not attach the reaction input.')
    end
end

function finish(recipe,job,building,destination)
    if not building then return false end
    local material=df.item.find(job.material)
    if material and not material.flags.removed and material:getStackSize()>=job.reaction_input.count then return false end
    local outputs={}
    for _,slot in ipairs(building.contained_items) do
        local item=slot.item
        if slot.use_mode==df.building_item_role_type.TEMP and item and item.id>=job.reaction_input.first and
                item:getType()==recipe.product and item:getSubtype()==recipe.product_subtype and
                item:getMaterial()==job.reaction_input.mt and item:getMaterialIndex()==job.reaction_input.mi then
            outputs[#outputs+1]=item
        end
    end
    local delivered={}
    for _,item in ipairs(outputs) do
        -- Deliver the completed goods on the selected tile for ground pickup.
        if dfhack.items.moveToGround(item,destination) then delivered[#delivered+1]=item end
    end
    return #outputs>0,delivered
end
