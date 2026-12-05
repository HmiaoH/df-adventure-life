-- Recipe evidence for occupational orders that need the native menu and inputs.
--@ module=true
local native=reqscript('internal/resident-contracts/workshop_builtins')
local rules=reqscript('internal/resident-contracts/resident_order_rules')
local cat=reqscript('internal/resident-contracts/catalog')
local items=reqscript('internal/resident-contracts/world_items')
local artwork=reqscript('internal/resident-contracts/workshop_artwork')
local function glass() return reqscript('internal/resident-contracts/order_glass') end
local I,B,K=df.item_type,df.building_type,df.job_skill
local tools={bone='EDGE'}
local skill_names={BLACKSMITH='FORGE_FURNITURE',METALSMITH='METALCRAFT',METALCRAFTER='METALCRAFT',
    BOWYER='BOWYER',CLOTHIER='CLOTHESMAKING',LEATHERWORKER='LEATHERWORK',WEAVER='WEAVING',
    CARPENTER='CARPENTRY',WOODCRAFTER='WOODCRAFT',STONECRAFTER='STONECRAFT',
    WOOD_BURNER='WOOD_BURNING',FURNACE_OPERATOR='SMELT',POTTER='POTTERY',GLASSMAKER='GLASSMAKER'}
local kind_flags={wood='WOOD',stone='IS_STONE',bone='BONE',metal='IS_METAL',leather='LEATHER'}
local dimensions={BAR=150,THREAD=15000,CLOTH=10000}

local function raw_by_code(code)
    for _,raw in ipairs(df.global.world.raws.reactions.reactions) do
        if raw.code==code then return raw end
    end
end

local function permits(permit,selected)
    for _,value in ipairs(permit or {}) do
        if value==selected then return true end
    end
    return false
end

local function product_code(typ,sub)
    if sub<0 then return end
    local def=dfhack.items.getSubtypeDef(typ,sub)
    return def and def.id
end

local function supported_product(recipe,civ)
    local button=recipe.button
    local typ,sub=recipe.products[1],button.subtype
    if recipe.reaction then
        local raw=raw_by_code(recipe.reaction)
        if not raw or #raw.products~=1 or #raw.reagents~=1 or
                not permits(civ.entity_raw.workshops.permitted_reaction_id,raw.index) then return end
        local product,reagent=raw.products[0],raw.reagents[0]
        if not df.reaction_product_itemst:is_instance(product) or
                not df.reaction_reagent_itemst:is_instance(reagent) or product.probability~=100 or
                product.flags.CRAFTS or product.flags.USE_REAGENT_ITEM or product.product_to_container~='' or
                reagent.quantity~=1 or reagent.flags.PRESERVE_REAGENT or
                not product.flags.GET_MATERIAL_PRODUCT or product.get_material.reagent_code~=reagent.code or
                product.get_material.product_code~='FIRED_MAT' then return end
        return raw,product.item_type,product.item_subtype,product.count
    end
    if #recipe.products~=1 or typ==I.FOOD then return end
    local job=df.job_type[button.jobtype]
    if job=='SmeltOre' then
        local raw=df.inorganic_raw.find(button.matgloss)
        if not raw or #raw.metal_ore.mat_index~=1 or raw.metal_ore.probability[0]~=100 then return end
    end
    if sub>=0 and not product_code(typ,sub) then return end
    return false,typ,sub,
        job=='MakeGoblet' and 3 or job=='MakeFlask' and 3 or job=='SmeltOre' and 4 or 1
end

local function native_kind(button,job)
    if job=='SmeltOre' then return 'ore' end
    if job=='WeaveCloth' then return 'thread' end
    if job=='MakeAsh' or job=='MakeCharcoal' then return 'wood' end
    if button.material==df.builtin_mats.GLASS_GREEN then return 'glass' end
    if button.material>=0 then
        local m=dfhack.matinfo.decode(button.material,button.matgloss)
        if m and m.material.flags.IS_METAL then return 'metal' end
        if m and m.material.flags.IS_GLASS then return 'glass' end
        if button.material==0 and button.matgloss<0 then return 'stone' end
    end
    local flag=button.material_flags
    if flag==2 then return 'wood' end
    if flag==32 then return 'bone' end
    if flag==16 then return 'leather' end
    if flag==4 or flag==8 or flag==4096 then return 'cloth' end
end

local function is_fuel(filter)
    return filter.item_type==I.BAR and filter.mat_type==df.builtin_mats.COAL
end

local function smithy_id(recipe)
    local b=recipe.button
    return table.concat({b.jobtype,b.subtype,b.material,b.matgloss,b.material_flags},'/')
end

function find_smithy(worker,building,id)
    for _,recipe in ipairs(native.resident_list(worker,building)) do
        if not recipe.reaction and smithy_id(recipe)==id then return recipe end
    end
end

local function template(worker,building,recipe,kind)
    local inputs=native.recipe_inputs(worker,building,recipe)
    if not inputs or #inputs==0 then return end
    if kind=='glass' then return glass().template(worker,building,recipe,inputs) end
    local primary
    for _,input in ipairs(inputs) do
        if is_fuel(input) then
            input.fuel=true
        elseif not primary then
            primary=input
        else
            -- Recipes with additional nonfuel inputs, containers or retained
            -- materials need a more expressive deposit than a single object.
            return
        end
    end
    if not primary then return end
    primary.primary=true
    return inputs
end

local function profile_allows(worker,building,skill)
    local profile=building:getWorkshopProfile()
    if not profile then return true end
    local level=cat.skill(worker,skill)
    return level>=profile.min_level and level<=profile.max_level and
        (#profile.permitted_workers==0 or permits(profile.permitted_workers,worker.id))
end

function station_ready(worker,r,building)
    if not building or building:getType()~=r.station.kind or building:getSubtype()~=r.station.sub or
            building:getCustomType()~=r.station.custom or building:getBuildStage()~=building:getMaxBuildStage() or
            dfhack.buildings.markedForRemoval(building) then return false,'The workplace is unreachable.' end
    if not profile_allows(worker,building,r.skill) or r.profession and dfhack.units.getProfession(worker)~=r.profession or
            r.civ and worker.civ_id~=r.civ then
        return false,cat.smithy(r.station) and 'I am not authorized to use this smithy.' or 'The workplace is unreachable.'
    end
    return cat.shop_facilities(r.station,building)
end

function list(worker,_,stations,policies)
    local rows,seen={},{}
    if #policies==0 then return rows end
    local profession=dfhack.units.getProfession(worker)
    local civ=df.historical_entity.find(worker.civ_id)
    if not civ or not civ.entity_raw then return rows end
    local by_station={}
    for _,policy in ipairs(policies) do
        if policy.native then
            by_station[policy.station]=by_station[policy.station] or {}
            local group=by_station[policy.station]
            group[#group+1]=policy
        end
    end
    local excluded,forge_seen
    for _,station in ipairs(stations) do
        local policies=by_station[rules.station_name(station)]
        local building=policies and df.building.find(station.id)
        if building and building:getType()==station.kind then
            if cat.smithy(station) then forge_seen=true end
            for _,recipe in ipairs(native.resident_list(worker,building)) do
                local button=recipe.button
                local job=df.job_type[button.jobtype]
                local kind=native_kind(button,job)
                local candidate={job=not recipe.reaction and job or nil,code=recipe.reaction or nil,
                    kind=kind,station=station,subtype_code=product_code(recipe.products[1],button.subtype)}
                if recipe.reaction then
                    local raw=raw_by_code(recipe.reaction)
                    local product=raw and #raw.products==1 and raw.products[0]
                    if product and df.reaction_product_itemst:is_instance(product) then
                        candidate.subtype_code=product_code(product.item_type,product.item_subtype)
                    end
                end
                if kind=='metal' or kind=='ore' then
                    local material=dfhack.matinfo.decode(button.material,button.matgloss)
                    candidate.material=material and material:getToken()
                end
                local policy=not seen[recipe.id] and rules.policy_for(policies,candidate,true)
                if policy then
                    local raw,typ,sub,count=supported_product(recipe,civ)
                    local skill=raw and raw.skill or K[skill_names[df.profession[profession]]] or
                        native.craft_skill(recipe,kind)
                    if typ and skill and skill>=0 then
                        local facility,missing=station_ready(worker,{station=station,skill=skill},building)
                        if not facility then excluded=missing end
                        local inputs,glass_product
                        if facility then inputs,glass_product=template(worker,building,recipe,kind) end
                        if inputs then
                            seen[recipe.id]=true
                            local art=artwork.profile(button.jobtype,building)
                            local smithy=cat.smithy(station) and kind=='metal' and not recipe.reaction
                            rows[#rows+1]={name=recipe.label:gsub('^%u',string.lower),type=typ,sub=sub,
                                job=job,code=recipe.reaction or nil,skill=skill,profession=profession,
                                kind=kind,station=station,policy=policy,source='native_order',inputs=inputs,
                                smithy=smithy and smithy_id(recipe) or nil,
                                civ=smithy and worker.civ_id or nil,
                                material_type=smithy and button.material or nil,
                                material_index=smithy and button.matgloss or nil,
                                count=glass_product and glass_product.count or count,
                                batch_output=(job=='MakeGloves' or job=='MakeShoes') and 2 or nil,
                                stack=job=='MakeAmmo' and 25 or nil,tool=smithy and 'HAMMER' or art and art.tool or tools[kind],
                                image=art~=nil or nil,glass=glass_product,dimension=typ==I.BAR and 150 or nil}
                        end
                    end
                end
            end
        end
    end
    return rows,excluded or forge_seen and 'The local forges cannot make any goods on this shop order list.' or nil
end

local function available(item)
    local flags=item.flags
    return not (flags.rotten or flags.hidden or flags.forbid or flags.in_job or flags.in_building or
        flags.removed or flags.garbage_collect or flags.artifact or flags.artifact_mood or item:getMagic()) and
        #item.specific_refs==0 and item.world_data_id<0 and #dfhack.items.getContainedItems(item)==0
end

local function material_matches(r,item)
    local m=dfhack.matinfo.decode(item)
    if not m then return false end
    if r.smithy and (m.type~=r.material_type or m.index~=r.material_index) then return false end
    local restriction=r.policy.material
    if restriction and m:getToken()~=restriction then return false end
    local flag=kind_flags[r.kind]
    if flag and not m.material.flags[flag] then return false end
    if r.code then
        local raw=raw_by_code(r.code)
        return raw and raw.reagents[0]:matchesRoot(item,raw.index)
    end
    return true
end

local function quantity(slot,item)
    local total,stack=item:getTotalDimension(),item:getStackSize()
    local per_piece=stack>0 and total//stack or 0
    if per_piece<=0 then return end
    local dimension=slot.dimension
    if dimension>1 or slot.min_dimension>0 then
        if total%stack~=0 or slot.quantity%per_piece~=0 then return end
        local count=slot.quantity//per_piece
        if count>=1 and count<=stack then return count end
    elseif dimensions[I[slot.item_type]] and per_piece<dimensions[I[slot.item_type]] then
        return
    elseif slot.quantity<=stack then return slot.quantity end
end

function input_product(r,mt,mi)
    if r.glass then return {type=r.glass.mt,index=r.glass.mi} end
    if r.job=='MakeCharcoal' or r.job=='MakeAsh' then
        return dfhack.matinfo.find(r.job=='MakeCharcoal' and 'COAL:CHARCOAL' or 'ASH')
    end
    if r.job=='SmeltOre' then
        local ore=df.inorganic_raw.find(mi)
        if ore and #ore.metal_ore.mat_index==1 and ore.metal_ore.probability[0]==100 then
            return dfhack.matinfo.decode(0,ore.metal_ore.mat_index[0])
        end
        return
    end
    local mat=dfhack.matinfo.decode(mt,mi)
    if r.code then
        local products=mat and mat.material.reaction_product
        for index,id in ipairs(products and products.id or {}) do
            if id.value=='FIRED_MAT' then
                return dfhack.matinfo.decode(products.material.mat_type[index],products.material.mat_index[index])
            end
        end
        return
    end
    return mat
end

local function output(r,source)
    return input_product(r,source:getActualMaterial(),source:getActualMaterialIndex())
end

-- Find the missing slot only when the other inputs and tool already cover
-- this batch. A shipment of extra thread cannot make up for missing fuel.
function import_slot(r,worker)
    if not r.inputs or not r.policy.supply.resident or not has_tool(r,worker) then return end
    local stock=items.inventory(worker)
    return native.with_input_matcher(function(matches)
        local missing,material,used=nil,nil,{}
        for i,slot in ipairs(r.inputs) do
            if slot.sand then return end
            local chosen
            for _,it in ipairs(stock) do
                if not used[it.id] and available(it) and matches(slot,it) and quantity(slot,it)
                    and (not slot.primary or material_matches(r,it)) then chosen=it;break end
            end
            if chosen then
                used[chosen.id]=true
                if slot.primary then material=output(r,chosen) end
            elseif missing then return
            else missing=i end
        end
        return missing,material
    end)
end

function plan(r,worker,customer_item,customer,reserved_inputs,reserved_slot)
    if customer_item and not r.policy.supply.customer or not customer_item and not r.policy.supply.resident then return end
    local stock=items.inventory(worker)
    if not has_tool(r,worker) then return nil,tool_reason(r) end
    return native.with_input_matcher(function(matches)
        local used,parts,material={},{}
        for index,slot in ipairs(r.inputs) do
            local candidates=reserved_inputs and (reserved_slot==index or not reserved_slot and slot.primary) and reserved_inputs
                or slot.primary and customer_item and {customer_item} or stock
            local selected,amount,sand
            for _,item in ipairs(candidates) do
                if slot.sand and not used[item.id] and matches(slot,item) then
                    local owner=customer_item and (customer or dfhack.world.getAdventurer()) or worker
                    sand=glass().sand_parts(slot,item,owner)
                    if sand and r.policy.material then
                        for _,part in ipairs(sand) do
                            local mat=dfhack.matinfo.decode(df.item.find(part.id))
                            if not mat or mat:getToken()~=r.policy.material then sand=nil;break end
                        end
                    end
                    if sand then selected=item;break end
                elseif not slot.sand and not used[item.id] and available(item) and matches(slot,item) and
                        (not slot.primary or material_matches(r,item)) then
                    amount=quantity(slot,item)
                    if amount then selected=item;break end
                end
            end
            if not selected then
                return nil,slot.fuel and 'The artisan needs fuel for this work.' or
                    'The materials for a full batch are missing.'
            end
            used[selected.id]=true
            if slot.primary then material=output(r,selected) end
            local customer=slot.primary and customer_item~=nil
            if sand then
                for _,part in ipairs(sand) do
                    if used[part.id] then return end
                    used[part.id]=true
                    part.customer=customer
                    parts[#parts+1]=part
                end
            else
                parts[#parts+1]={id=selected.id,n=amount,role='raw',customer=customer,slot=index-1,quantity=slot.quantity}
            end
        end
        if not material then return end
        return {parts=parts,mt=material.type,mi=material.index}
    end)
end

function waiting_material(reason)
    return reason=='The artisan needs fuel for this work.' or reason=='The materials for a full batch are missing.'
end

function tool_reason(r)
    return r.smithy and 'The smith needs a working hammer.' or 'The artisan needs a suitable tool for this work.'
end

function has_tool(r,worker)
    if not r.tool then return true end
    for _,item in ipairs(items.inventory(worker)) do
        if native.available_tool(worker,item,r.tool) then return true end
    end
    return false
end
