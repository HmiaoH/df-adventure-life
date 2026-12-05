-- Native fortress manufacturing choices exposed in local Adventure mode.
--@ module=true
local utils = require('utils')
local sites = reqscript('internal/resident-contracts/world_sites')
local apiary = reqscript('internal/resident-contracts/apiary_workshops')
local binding_observer
local book_recipes = reqscript('internal/resident-contracts/workshop_book_recipes')
local allocation = reqscript('internal/resident-contracts/workshop_allocation')
local adventure_reactions = reqscript('internal/resident-contracts/workshop_reactions')
local workshop_rules = reqscript('internal/resident-contracts/workshop_rules')
local artwork = reqscript('internal/resident-contracts/workshop_artwork')
local workshop_yield = reqscript('internal/resident-contracts/workshop_yield')
local I,B = df.item_type,df.building_type
local prefix = 'builtin/'
local selectors = {'category','material','matgloss','job','color_index','current_custom_category_token'}
local vectors = {'button','press_button','filtered_button'}
local reset_selector = {df.interface_category_building.NONE,-1,-1,-1,-1,'',0}
local button_fields = {'jobtype','mstring','itemtype','subtype','material','matgloss','add_building_location',
    'art_specifier','art_specifier_id1','art_specifier_id2','list_priority'}
local not_ready = 'The native workshop job is unavailable.'
local wrong_input = 'Choose the original workshop materials again.'
local missing_input = 'The nearby materials cannot fill every workshop requirement.'
local dimensions={THREAD=15000,CLOTH=10000,SHEET=10000,BAR=150,LIQUID_MISC=150,DRINK=150,POWDER_MISC=150}

local function shop_supported(building)
    local kind = building and building:getType()
    return kind == B.Workshop or kind == B.Furnace
end

local function selector_state(menu)
    local saved = {}
    for index,field in ipairs(selectors) do saved[index] = menu[field] end
    saved[#selectors+1] = menu.job_item_flag.whole
    return saved
end

local function apply_selector(menu,state)
    for index,field in ipairs(selectors) do menu[field] = state[index] end
    menu.job_item_flag.whole = state[#selectors+1]
end

-- Native menu generation uses fortress context even when called from the
-- Adventure viewscreen. Keep the fortress state, including its owned buttons,
-- detached for the duration of the call and restore it before returning.
local function in_context(adv,operation,resident)
    local plot = df.global.plotinfo
    local site = sites.local_site(adv)
    local civ = resident and df.historical_entity.find(adv.civ_id)
        or site and df.historical_entity.find(site.civ_id) or df.historical_entity.find(adv.civ_id)
    if not civ then return end
    local menu = df.global.game.main_interface.building
    local previous = selector_state(menu)
    local old_civ,old_group,old_site,old_race,old_entity = plot.civ_id,plot.group_id,plot.site_id,plot.race_id,plot.main.fortress_entity
    local old_selected,old_tip = menu.selected,menu.current_tool_tip_address
    local saved = {}
    for _,field in ipairs(vectors) do
        saved[field] = {}
        for _,button in ipairs(menu[field]) do saved[field][#saved[field]+1] = button end
    end
    for _,field in ipairs(vectors) do menu[field]:resize(0) end
    local ok,result = xpcall(function()
        plot.civ_id,plot.race_id,plot.main.fortress_entity = civ.id,civ.race,civ
        plot.group_id,plot.site_id = site and site.cur_owner_id or -1,site and site.id or -1
        menu.selected,menu.current_tool_tip_address = -1,0
        apply_selector(menu,reset_selector)
        return operation(menu)
    end,debug.traceback)
    for _,button in ipairs(menu.button) do button:delete() end
    for _,field in ipairs(vectors) do
        menu[field]:resize(0)
        for _,button in ipairs(saved[field]) do menu[field]:insert('#',button) end
    end
    apply_selector(menu,previous)
    menu.selected,menu.current_tool_tip_address = old_selected,old_tip
    plot.civ_id,plot.group_id,plot.site_id,plot.race_id,plot.main.fortress_entity = old_civ,old_group,old_site,old_race,old_entity
    if not ok then error(result) end
    return result
end

local function raw_reaction(code)
    for _,reaction in ipairs(df.global.world.raws.reactions.reactions) do
        if reaction.code == code then return reaction end
    end
end

local function products_for(reaction)
    if not reaction or #reaction.reagents == 0 then return end
    local selected=apiary.products(reaction) or book_recipes.products_for(reaction)
    if selected then return selected end
    for _,reagent in ipairs(reaction.reagents) do
        if not df.reaction_reagent_itemst:is_instance(reagent) then return end
    end
    local products = {}
    for _,product in ipairs(reaction.products) do
        if not df.reaction_product_itemst:is_instance(product) or product.item_type < 0
                or product.product_to_container ~= '' or product.flags.USE_REAGENT_ITEM then return end
        products[#products+1] = product.item_type
    end
    if #products > 0 then return products end
end

local function job_products(job_type,subtype,item_type,reaction)
    if job_type==df.job_type.CustomReaction then return products_for(reaction) end
    local attrs=df.job_type.attrs[job_type]
    if not attrs or attrs.type==df.job_type_class.Gathering or attrs.type==df.job_type_class.Improvement then return end
    local product=job_type==df.job_type.SpinThread and I.THREAD or attrs.item or -1
    if product<0 and subtype>=0 and item_type and df.item_type[item_type] then product=item_type end
    if product>=0 then return {product} end
end

local function leaf(button,building)
    -- Adventure has no fortress stock ledger. A native material objection
    -- is checked against the real nearby items below. Other help-only
    -- buttons can represent unavailable terrain or a different action.
    if button.show_help_instead and not button.objection:match('^%[Requires .+%]$') then return end
    local reaction=button.jobtype==df.job_type.CustomReaction and raw_reaction(button.mstring)
    local art=building and artwork.profile(button.jobtype,building)
    local products=art and art.improvement and {} or job_products(button.jobtype,button.subtype,button.itemtype,reaction)
    if not products then return end
    local values = {}
    for _,field in ipairs(button_fields) do values[field] = button[field] end
    values.job_flags,values.spec_data,values.material_flags = button.specflag.whole,button.specdata.hist_figure_id,
        button.job_item_flag.whole
    local label = utils.call_with_string(button,'text')
    -- The native button can leave itemtype and union fields unused. The
    -- printed choice plus its material/subtype identifies the actual action.
    local identity = {values.jobtype,label,values.subtype,values.material,values.matgloss,values.material_flags,values.mstring}
    return {id=prefix..table.concat(identity,'/'),label=label,products=products,button=values,artwork=art,
        reaction=reaction and reaction.code,
        category='work',effort=44,detail='Choose the required workshop materials.'}
end

local function set_station(recipe,building)
    recipe.station_type,recipe.station_subtype,recipe.station_custom=
        building:getType(),building:getSubtype(),building:getCustomType()
    recipe.rules=workshop_rules.for_recipe(recipe,building)
    if recipe.rules and recipe.rules.output_count then
        local valid,reason=workshop_yield.validate(recipe,recipe.rules.output_count)
        if not valid then recipe.rules_issue=reason end
    end
    return recipe
end

function button_recipe(button,building)
    if not df.interface_button_building_new_jobst:is_instance(button) then return end
    local recipe=leaf(button,building)
    if recipe then return set_station(recipe,building) end
end

local function product_key(kind,subtype,material)
    if not material then return end
    if dfhack.items.getSubtypeCount(kind)<0 then subtype=-1 end
    return table.concat({kind,subtype,material},'/')
end

local function concrete_material_kind(mat_type,mat_index)
    if not mat_type or mat_type<0 then return end
    local material=dfhack.matinfo.decode(mat_type,mat_index)
    local flags=material and material.material.flags
    if not flags then return end
    if flags.WOOD then return 'wood' end
    if flags.IS_STONE then return 'stone' end
    if flags.LEATHER then return 'leather' end
    if flags.IS_GEM then return 'gem' end
end

local function raw_product_key(raw)
    if not raw or #raw.products~=1 then return end
    local product=raw.products[0]
    if not df.reaction_product_itemst:is_instance(product) or product.item_type<0 or
            product.flags.CRAFTS or product.flags.GET_MATERIAL_PRODUCT or product.flags.USE_REAGENT_ITEM then return end
    local material
    if product.flags.GET_MATERIAL_SAME then
        for _,reagent in ipairs(raw.reagents) do
            if reagent.code==product.get_material.reagent_code and df.reaction_reagent_itemst:is_instance(reagent) then
                material=adventure_reactions.material_kind(reagent.item_type)
                    or concrete_material_kind(reagent.mat_type,reagent.mat_index)
                break
            end
        end
    else material=concrete_material_kind(product.mat_type,product.mat_index) end
    return product_key(product.item_type,product.item_subtype,material)
end

function adventure_product_key(recipe)
    local raw=df.global.world.raws.reactions.reactions[recipe.index]
    if raw and raw.code==recipe.code then return raw_product_key(raw) end
end

local function material_kind(button,building)
    local material=concrete_material_kind(button.material,button.matgloss)
    if material or button.material>=0 and button.matgloss>=0 then return material end
    local flags=button.job_item_flag
    if flags.wood or flags.wood2 then return 'wood' end
    if flags.leather then return 'leather' end
    if building:getType()~=B.Workshop then return end
    local shop=df.workshop_type[building:getSubtype()]
    if shop=='Carpenters' then return 'wood' end
    if shop=='Masons' or shop=='Mechanics' then return 'stone' end
    if shop=='Leatherworks' then return 'leather' end
    if shop=='Jewelers' then return 'gem' end
end

function button_product_key(button,building)
    if not df.interface_button_building_new_jobst:is_instance(button) then return end
    if button.show_help_instead and not button.objection:match('^%[Requires .+%]$') then return end
    if button.jobtype==df.job_type.CustomReaction then
        return raw_product_key(raw_reaction(button.mstring))
    end
    local products=job_products(button.jobtype,button.subtype,button.itemtype)
    if products then return product_key(products[1],button.subtype,material_kind(button,building)) end
end

function native_recipe(native,building,label)
    local raw=native.job_type==df.job_type.CustomReaction and raw_reaction(native.reaction_name)
    local art=artwork.profile(native.job_type,building)
    local products=art and art.improvement and {} or job_products(native.job_type,native.item_subtype,nil,raw)
    if not products or #native.job_items.elements==0 then return end
    label=label or dfhack.job.getName(native)
    if not utf8.len(label) then label=dfhack.df2utf(label) end
    local recipe={id=prefix..'native/'..native.job_type..'/'..(native.reaction_name or ''),label=label,products=products,
        button={jobtype=native.job_type,subtype=native.item_subtype},reaction=raw and raw.code,artwork=art,
        category='work',effort=44,detail='Choose the required workshop materials.'}
    if native.job_type==df.job_type.PrepareMeal and native.mat_type>0 then recipe.meal_level=native.mat_type end
    local adventure=raw and adventure_reactions.for_code(raw.code)
    if adventure then recipe.skill,recipe.effort=adventure.skill,adventure.effort end
    return set_station(recipe,building)
end

local station_skills={Carpenters='CARPENTRY',Masons='CARVE_STONE',Leatherworks='LEATHERWORK',
    Mechanics='MECHANICS',Jewelers='CUTGEM',Loom='WEAVING',Clothiers='CLOTHESMAKING',
    Tanners='TANNER',Bowyers='BOWYER'}

-- Some shared jobs declare their skill on their material rather than the job.
function craft_skill(recipe,material)
    if recipe.skill then return recipe.skill end
    if recipe.reaction then
        local raw=raw_reaction(recipe.reaction)
        return raw and raw.skill>=0 and raw.skill or nil
    end
    local attr=df.job_type.attrs[recipe.button.jobtype]
    if not attr then return end
    if recipe.button.jobtype==df.job_type.StudWith then return df.job_skill.METALCRAFT end
    if recipe.button.jobtype==df.job_type.DecorateWith then return df.job_skill.BONECARVE end
    local kind=material or concrete_material_kind(recipe.button.material,recipe.button.matgloss)
    local station=recipe.station_type==B.Workshop and df.workshop_type[recipe.station_subtype]
    if recipe.button.jobtype==df.job_type.ConstructBlocks and (kind=='wood' or station=='Carpenters') then
        return df.job_skill.CARPENTRY
    end
    local skill=(kind=='wood' or kind=='stone' or kind=='metal') and attr['skill_'..kind]
    if skill and skill>=0 then return skill end
    if attr.skill>=0 then return attr.skill end
    local name=station and station_skills[station]
    return name and df.job_skill[name] or nil
end

local function product_subtype(recipe)
    if not recipe.reaction then return recipe.button.subtype end
    local raw=raw_reaction(recipe.reaction)
    for _,product in ipairs(raw.products) do
        if df.reaction_product_itemst:is_instance(product) and product.item_type==recipe.products[1] then
            return product.item_subtype
        end
    end
end

local function next_selector(button,state)
    local next_state = {table.unpack(state)}
    if df.interface_button_building_category_selectorst:is_instance(button) then
        if button.category == df.interface_category_building.SELECT_MEMORIAL_UNIT then return end
        next_state[1] = button.category
    elseif df.interface_button_building_material_selectorst:is_instance(button) then
        next_state[2],next_state[3],next_state[7] = button.material,button.matgloss,button.job_item_flag.whole
    elseif df.interface_button_building_color_selectorst:is_instance(button) then
        next_state[4],next_state[5] = button.job,button.color_index
    elseif df.interface_button_building_custom_category_selectorst and
            df.interface_button_building_custom_category_selectorst:is_instance(button) then
        next_state[6] = button.custom_category_token
    else
        return
    end
    return next_state
end

local function native_tip(button)
    local box=df.curses_text_boxst:new()
    local ok,lines=pcall(function()
        local output,wrapped,required={},false,false
        button:prepare_tool_tip(box)
        for _,line in ipairs(box.text) do
            local value=line.value
            if required and value~='' then
                if wrapped and #output>0 then output[#output]=output[#output]..' '..value:gsub('%s+$','')
                else output[#output+1]=value:gsub('%s+$','') end
                wrapped=value:match('%s$')~=nil
            end
            if value=='Requires:' then required=true end
        end
        return output
    end)
    for _,line in ipairs(box.text) do line:delete() end
    box.text:resize(0)
    box:delete()
    return ok and lines or {}
end

local function collect(adv,building,presentation,resident)
    if not shop_supported(building) then return {entries={},recipes={}} end
    return in_context(adv,function(menu)
        local root={entries={},recipes={}}
        local seen_states,seen_recipes={},{}
        local states={{selector=reset_selector,entries=root.entries}}
        seen_states[table.concat(reset_selector,'/')] = true
        for _,state in ipairs(states) do
            apply_selector(menu,state.selector)
            building:fillSidebarMenu()
            for _,button in ipairs(menu.button) do
                if not button.leave_button then
                    if df.interface_button_building_new_jobst:is_instance(button) then
                        local recipe=leaf(button,presentation and building or nil)
                        if recipe and not seen_recipes[recipe.id] then
                            if resident then
                                recipe.station_type,recipe.station_subtype,recipe.station_custom=
                                    building:getType(),building:getSubtype(),building:getCustomType()
                                recipe.resident=true
                            else
                                set_station(recipe,building)
                            end
                            seen_recipes[recipe.id] = true
                            root.recipes[#root.recipes+1] = recipe
                            if presentation then
                                recipe.requirements = native_tip(button)
                                recipe.glyph = button:tile()
                                recipe.product_subtype = product_subtype(recipe)
                                recipe.product_key = button_product_key(button,building)
                                state.entries[#state.entries+1] = {recipe=recipe}
                            end
                        end
                    else
                        local child=next_selector(button,state.selector)
                        local key=child and table.concat(child,'/')
                        if key and not seen_states[key] then
                            seen_states[key]=true
                            local branch={selector=child,entries={}}
                            states[#states+1]=branch
                            if presentation then
                                branch.label=utils.call_with_string(button,'text'):gsub(' %(opens menu%)$',''):gsub('^%l',string.upper)
                                branch.glyph=button:tile()
                                state.entries[#state.entries+1]=branch
                            end
                        end
                    end
                end
            end
        end
        return root
    end,resident) or {entries={},recipes={}}
end

function list(adv,building)
    return collect(adv,building,false).recipes
end

function resident_list(worker,building)
    return collect(worker,building,false,true).recipes
end

function menu(adv,building)
    return collect(adv,building,true)
end

function get(adv,building,id)
    if type(id) ~= 'string' or id:sub(1,#prefix) ~= prefix then return end
    for _,recipe in ipairs(list(adv,building)) do
        if recipe.id == id then return recipe end
    end
end

function is_builtin(id)
    return type(id) == 'string' and id:sub(1,#prefix) == prefix
end

function matches_building(recipe,building)
    return shop_supported(building) and building:getType() == recipe.station_type
        and building:getSubtype() == recipe.station_subtype and building:getCustomType() == recipe.station_custom
end

function enqueue(adv,building,recipe)
    assert(matches_building(recipe,building),not_ready)
    local before={}
    for _,job in ipairs(building.jobs) do before[job.id or job]=true end
    return in_context(adv,function()
        local button = df.interface_button_building_new_jobst:new()
        local ok,message = xpcall(function()
            for _,field in ipairs(button_fields) do button[field] = recipe.button[field] end
            button.bd = building
            button.show_help_instead = false
            button.specflag.whole = recipe.button.job_flags
            button.specdata.hist_figure_id = recipe.button.spec_data
            button.job_item_flag.whole = recipe.button.material_flags
            button:press()
        end,debug.traceback)
        button:delete()
        local added={}
        for _,job in ipairs(building.jobs) do
            if not before[job.id or job] then added[#added+1]=job end
        end
        local native=added[1]
        if not ok or #added~=1 or native.job_type~=recipe.button.jobtype then
            for _,job in ipairs(added) do dfhack.job.removeJob(job) end
            error(ok and not_ready or message)
        end
        return native
    end,recipe.resident)
end

local function usable_item(adv,item,reserved)
    local flags = item.flags
    if flags.forbid or flags.hidden or flags.in_job and not reserved or flags.in_building or flags.removed or flags.garbage_collect
            or #item.specific_refs > 0 then return false end
    local owner = dfhack.items.getOwner(item)
    return not owner or owner.id==adv.id
end

local function usable_source(adv,item,reserved)
    if not usable_item(adv,item,reserved) then return false end
    local seen={[item.id]=true}
    local holder=dfhack.items.getContainer(item)
    while holder do
        if seen[holder.id] or not usable_item(adv,holder) then return false end
        seen[holder.id]=true
        holder=dfhack.items.getContainer(holder)
    end
    return true
end

function available_tool(adv,item,kind)
    return workshop_rules.matches_tool(kind,item) and usable_source(adv,item)
end

local function matches_item(filter,item,raw,adventure,art)
    local flags = item.flags
    if flags.artifact and not (raw and book_recipes.artifact_input(raw.code,item)) then return false end
    local index = filter.reagent_index
    local reagent = raw and index >= 0 and index < #raw.reagents and raw.reagents[index]
    if reagent and not reagent:matchesRoot(item,raw.index) then return false end
    if reagent and adventure then return true end
    local kind,sub = item:getType(),item:getSubtype()
    if filter.item_type >= 0 and kind ~= filter.item_type or filter.item_subtype >= 0 and sub ~= filter.item_subtype then
        return false
    end
    if filter.flags1.unrotten and flags.rotten or filter.flags1.milk and kind ~= I.LIQUID_MISC
            or filter.flags1.cookable and (kind == I.FOOD or flags.rotten)
            or filter.flags1.solid and (kind == I.DRINK or kind == I.LIQUID_MISC)
            or filter.flags1.empty and #dfhack.items.getContainedItems(item) > 0
            or filter.flags1.sand_bearing and not item:isSandBearing() then return false end
    if (filter.vector_id == df.job_item_vector_id.ANY_MELT_DESIGNATED or filter.flags2.melt_designated)
            and not flags.melt then return false end
    if filter.metal_ore >= 0 and not item:isMetalOre(filter.metal_ore) then return false end
    if filter.has_tool_use >= 0 and not item:hasToolUse(filter.has_tool_use) then return false end
    if filter.min_dimension > 0 and item:getTotalDimension() < filter.min_dimension then return false end
    local mt,mi = item:getActualMaterial(),item:getActualMaterialIndex()
    if filter.mat_type >= 0 and filter.mat_type ~= mt or filter.mat_index >= 0 and filter.mat_index ~= mi then return false end
    if art and art.sewing then
        local mat=dfhack.matinfo.decode(mt,mi)
        if not mat then return false end
        local m=mat.material.flags
        if kind==I.SKIN_TANNED then return m.LEATHER end
        return kind==I.CLOTH and (filter.flags2.plant and m.THREAD_PLANT or
            filter.flags2.silk and m.SILK or filter.flags2.yarn and m.YARN)
    end
    if art and filter.flags2.body_part then
        if not df.item_body_component:is_instance(item) then return false end
        local m=dfhack.matinfo.decode(mt,mi)
        local flags=m and m.material.flags
        return flags and (filter.flags2.bone and flags.BONE or filter.flags2.shell and flags.SHELL or
            filter.flags2.ivory_tooth and flags.TOOTH or filter.flags2.horn and flags.HORN or
            filter.flags2.pearl and flags.PEARL)
    end
    if reagent and (apiary.uses_raw_filter(raw.code) or book_recipes.raw_filter(raw.code)) then return true end
    if not dfhack.job.isSuitableMaterial(filter,mt,mi,kind) then return false end
    if not filter.flags3 or not filter.flags3.hard then return dfhack.job.isSuitableItem(filter,kind,sub) end
    -- The native tool filter puts material hardness in the flags passed to
    -- both checks. Once the material passed, check the remaining item flags.
    filter.flags3.hard=false
    local ok,result=pcall(dfhack.job.isSuitableItem,filter,kind,sub)
    filter.flags3.hard=true
    if not ok then error(result) end
    return result
end

local function input_name(filter)
    if filter.flags1.sand_bearing then return 'Bag of sand' end
    if filter.flags1.cookable then
        return filter.flags1.solid and 'Solid cooking ingredient' or 'Cooking ingredient'
    end
    if filter.item_type == I.BAR and filter.mat_type == df.builtin_mats.COAL then return 'Fuel' end
    local value = filter.item_type >= 0 and df.item_type.attrs[filter.item_type].caption
    if filter.mat_type > 0 or filter.mat_type==0 and filter.mat_index>=0 then
        local material = dfhack.matinfo.decode(filter.mat_type,filter.mat_index)
        if material then return material:toString()..(value and value~='' and (' '..value) or '') end
    end
    return value and value ~= '' and value or 'Workshop ingredient'
end

local function requirement_name(filter,raw)
    local reagent = raw and filter.reagent_index >= 0 and filter.reagent_index < #raw.reagents
        and raw.reagents[filter.reagent_index]
    local name = reagent and (apiary.input_name(raw.code,reagent.code) or
        utils.call_with_string(reagent,'getDescription',raw.index))
    return name and name~='' and name or input_name(filter)
end

local function item_capacity(item)
    local amount=math.max(1,item:getTotalDimension())
    local stack=item.getStackSize and math.max(1,item:getStackSize()) or 1
    -- Some partially used stacks cannot be split into equal-sized pieces.
    -- Count their physical pieces but use the whole stack as one allocation.
    local count=amount%stack==0 and stack or 1
    local parents={}
    local holder=dfhack.items.getContainer(item)
    while holder and not parents[holder.id] do
        parents[holder.id]=true
        holder=dfhack.items.getContainer(holder)
    end
    return {item=item,count=count,unit=amount//count,pieces=stack//count,parents=parents}
end

local function dimension_unit(filter)
    -- A native filter counts bars as physical fuel pieces, but measures
    -- metal and raw-reaction bars in material units.
    if filter.reagent_index>=0 or filter.min_dimension>0 then
        return dimensions[I[filter.item_type]] or 1
    end
    return 1
end

local function slot_rule(filter,index,rules)
    local setting=rules and rules.materials and rules.materials[tostring(index+1)]
    local count,token
    if type(setting)=='table' then count,token=setting.count,setting.material
    else count=setting end
    local dimension=dimension_unit(filter)
    return {id=index,amount=count or filter.quantity,dimension=count and 1 or dimension,
        native_pieces=dimension==1 and dimensions[I[filter.item_type]]~=nil,
        count=count,token=token,material=token and dfhack.matinfo.find(token)}
end

local function display_name(slot,filter,raw,native_name)
    local name=native_name
    if not name or slot.count or slot.token then name=requirement_name(filter,raw) end
    if slot.count and name:match('^%s*%d') then name=input_name(filter) end
    if slot.token then
        local material=slot.material and slot.material:toString() or slot.token
        if not name:lower():find(material:lower(),1,true) then name=material..' '..name end
    end
    return name
end

local function allowed_material(slot,item)
    return not slot.token or slot.material and slot.material.type==item:getActualMaterial()
        and slot.material.index==item:getActualMaterialIndex()
end

local function improvement_target(recipe,slot)
    return recipe and recipe.artwork and recipe.artwork.improvement and
        slot==(recipe.artwork.sewing and 0 or 1)
end

local function requirements_issue(filters,recipe)
    if not recipe then return end
    if recipe.rules_issue then return recipe.rules_issue end
    for key,setting in pairs(recipe.rules and recipe.rules.materials or {}) do
        local slot=tonumber(key)-1
        local count=type(setting)=='table' and setting.count or setting
        if slot<0 or slot>=#filters or filters[slot].quantity<=0
                or improvement_target(recipe,slot) and type(count)=='number' and count~=1 then
            return ('Configured workshop material slot %s is unavailable.'):format(key)
        end
    end
end

local function native_tool_slot(filter,raw)
    local index=filter.reagent_index
    local reagent=raw and index>=0 and index<#raw.reagents and raw.reagents[index]
    return reagent and reagent.flags and reagent.flags.PRESERVE_REAGENT and
        (reagent.code:lower()=='tool' or reagent.flags3 and reagent.flags3.edged or filter.has_tool_use>=0
            or filter.item_type==I.TOOL or filter.item_type==I.WEAPON)
end

local function matching_decoration(item,material)
    for _,imp in ipairs(item.improvements) do
        if imp:isDecoration() and imp.mat_type==material:getActualMaterial()
                and imp.mat_index==material:getActualMaterialIndex() then return true end
    end
    return false
end

local function target_fit(item,filter,material,sewn)
    if not material or not df.item_constructed:is_instance(item) then return false end
    local kind=item:getType()
    if sewn then
        if not item:canHaveImageSewnOnto() or #dfhack.items.getContainedItems(item)>0 then return false end
        local new=dfhack.matinfo.decode(material)
        if not new then return false end
        for _,imp in ipairs(item.improvements) do
            local kind=imp:getType()
            if kind==df.improvement_type.SEWN_IMAGE or kind==df.improvement_type.ART_IMAGE then
                local old=dfhack.matinfo.decode(imp.mat_type,imp.mat_index)
                if (kind==df.improvement_type.SEWN_IMAGE or old and old.material.flags.LEATHER)
                        and (imp.mat_type~=new.type or imp.mat_index~=new.index) then return false end
            end
        end
        return true
    end
    if not item:isCrafted() or filter.flags1.ammo and kind~=I.AMMO
            or filter.flags1.furniture and not item:isFurniture(true)
            or filter.flags1.finished_goods and (kind==I.AMMO or item:isFurniture(true) and not item:canSewImage()) then
        return false
    end
    return (item:getActualMaterial()~=material:getActualMaterial() or
        item:getActualMaterialIndex()~=material:getActualMaterialIndex()) and not matching_decoration(item,material)
end

function is_workshop_tool(native,slot)
    local filters=native.job_items.elements
    if slot>=#filters then return true end
    local raw=native.job_type==df.job_type.CustomReaction and raw_reaction(native.reaction_name)
    return native_tool_slot(filters[slot],raw)
end

local function held_ids(adv)
    local held={}
    for _,item in ipairs(reqscript('internal/resident-contracts/hands').held_items(adv)) do held[item.id]=true end
    return held
end

function native_plan(native,adv,materials,selections,availability_only,recipe,materials_only)
    local filters=native.job_items.elements
    local issue=requirements_issue(filters,recipe)
    if issue then
        if availability_only then return false end
        return {reason=issue}
    end
    if #filters==0 then
        if availability_only then return false end
        return {reason=not_ready}
    end
    local rules=recipe and recipe.rules
    local raw = native.job_type == df.job_type.CustomReaction and raw_reaction(native.reaction_name)
    local adventure = raw and adventure_reactions.for_code(raw.code)
    local slots,tools,items,eligible,overrides={},{},{},{},{}
    local held=recipe and recipe.held_tools and held_ids(adv)
    for _,item in ipairs(materials) do
        if not items[item.id] and usable_source(adv,item) then
            items[item.id]=item_capacity(item)
            eligible[#eligible+1]=item
        end
    end
    for index,filter in ipairs(filters) do
        local tool=native_tool_slot(filter,raw)
        if filter.quantity>0 and (not materials_only or not tool) then
            local slot=slot_rule(filter,index,rules)
            slot.tool=tool
            local target=improvement_target(recipe,index)
            local sewn=recipe and recipe.artwork and recipe.artwork.sewing
            if target then
                slot.accepts=function(item,chosen)
                    return target_fit(item,filter,chosen[1] and chosen[1].item,sewn)
                end
            end
            local candidates,available={},0
            for _,item in ipairs(eligible) do
                if (not held or not tool or held[item.id]) and allowed_material(slot,item)
                        and (target and not item.flags.artifact and df.item_constructed:is_instance(item)
                        or not target and matches_item(filter,item,raw,adventure,recipe and recipe.artwork)) then
                    local entry=items[item.id]
                    local unit=(slot.count or slot.native_pieces) and entry.pieces or entry.unit
                    local minimum=math.max(1,math.ceil(filter.min_dimension/entry.unit))
                    if entry.count>=minimum then
                        candidates[#candidates+1]={item=item,unit=unit,minimum=minimum,pieces=entry.pieces}
                        available=available+entry.count*unit
                    end
                end
            end
            slot.name=not availability_only and (target and 'Item to decorate' or display_name(slot,filter,raw))
            if available<slot.amount then
                if availability_only then return false end
                local remaining=slot.amount-available
                local reason=tool and (held and 'Hold the required workshop tool: %s.' or 'Missing workshop tool: %s.')
                    or 'Missing workshop material: %s.'
                return {reason=reason:format(slot.name),name=slot.name,tool=tool,
                    slot=index,remaining=remaining,remaining_count=remaining/slot.dimension,options={}}
            end
            if slot.count then overrides[index]=slot end
            slot.items=candidates
            local group=tool and tools or slots
            group[#group+1]=slot
        end
    end
    if slots[1] and slots[1].accepts then slots[1],slots[2]=slots[2],slots[1] end
    for _,slot in ipairs(tools) do slots[#slots+1]=slot end
    for index,tool in ipairs(not materials_only and rules and rules.tools or {}) do
        local candidates={}
        for _,item in ipairs(eligible) do
            if (not held or held[item.id]) and workshop_rules.matches_tool(tool,item) then
                candidates[#candidates+1]={item=item,unit=1,minimum=1}
            end
        end
        local slot=#filters+index-1
        local name=not availability_only and workshop_rules.tool_label(tool)
        if #candidates==0 then
            if availability_only then return false end
            local reason=held and 'Hold the required workshop tool: %s.' or 'Missing workshop tool: %s.'
            return {reason=reason:format(name),name=name,slot=slot,tool=tool,
                remaining=1,remaining_count=1,options={}}
        end
        slots[#slots+1]={id=slot,name=name,amount=1,tool=tool,items=candidates}
    end
    if availability_only and not (recipe and recipe.artwork and recipe.artwork.improvement) then
        table.sort(slots,function(a,b) return #a.items<#b.items end)
    end
    if #slots==0 and materials_only then return {complete=true,attached={}} end
    local result=allocation.plan(slots,items,selections or {},availability_only)
    if result and not availability_only and result.complete then
        result.quantities,result.held_tools={},recipe and recipe.held_tools
        for _,choice in ipairs(result.attached) do
            local slot=overrides[choice.slot]
            if slot then
                local entry=items[choice.item.id]
                local unit=slot.native_pieces and entry.pieces or entry.unit
                local quantities=result.quantities
                quantities[choice.slot]=(quantities[choice.slot] or 0)+choice.count*unit
            end
        end
    end
    if held and result and not availability_only and not result.complete then
        local filter=result.slot<#filters and filters[result.slot]
        local index=filter and filter.reagent_index
        local reagent=raw and index and index>=0 and index<#raw.reagents and raw.reagents[index]
        result.preserve=not not (result.tool or reagent and reagent.flags.PRESERVE_REAGENT)
    end
    if availability_only or result then return result end
    return {reason=#(selections or {})>0 and wrong_input or missing_input}
end

local function preview(adv,building,recipe,inspect)
    local native = enqueue(adv,building,recipe)
    if not native then return end
    local ok,result = xpcall(inspect,debug.traceback,native)
    assert(dfhack.job.removeJob(native),'Could not remove the workshop preview job.')
    if not ok then error(result) end
    return result
end

function plan(adv,building,recipe,materials,selections)
    return preview(adv,building,recipe,function(native)
        return native_plan(native,adv,materials,selections,false,recipe)
    end) or {reason=not_ready}
end

function available(adv,building,recipe,materials,alternates)
    local ok,result=pcall(preview,adv,building,recipe,function(native)
        if native_plan(native,adv,materials,{},true,recipe) then return true end
        for _,source in ipairs(alternates or {}) do
            if native_plan(native,source.worker,source.items,{},true,recipe) then return true end
        end
        return false
    end)
    return ok and result==true
end

function native_requirements(native,names,recipe)
    local filters=native.job_items.elements
    local issue=requirements_issue(filters,recipe)
    if issue then return {issue} end
    if names and #names~=#filters then names=nil end
    local raw=native.job_type==df.job_type.CustomReaction and raw_reaction(native.reaction_name)
    local display={}
    local rules=recipe and recipe.rules
    for index,filter in ipairs(filters) do
        local slot=slot_rule(filter,index,rules)
        local name=improvement_target(recipe,index) and 'Item to decorate' or display_name(slot,filter,raw,names and names[index+1])
        if not slot.count and name:match('^%s*%d') then display[#display+1]=name
        else display[#display+1]=('%g x %s'):format(slot.amount/slot.dimension,name) end
    end
    for _,tool in ipairs(rules and rules.tools or {}) do
        display[#display+1]=('%s (kept)'):format(workshop_rules.tool_label(tool))
    end
    return display
end

function requirements(adv,building,recipe)
    local ok,lines=pcall(preview,adv,building,recipe,function(native)
        return native_requirements(native,recipe.requirements,recipe)
    end)
    return ok and lines or recipe.requirements or {}
end

local input_fields={'item_type','item_subtype','mat_type','mat_index','quantity','vector_id',
    'flags4','flags5','metal_ore','reaction_class','has_material_reaction_product','min_dimension','has_tool_use'}
local input_flags={'flags1','flags2','flags3'}

local function native_input(filter)
    local input={name=input_name(filter),dimension=dimension_unit(filter)}
    for _,field in ipairs(input_fields) do input[field]=filter[field] end
    for _,field in ipairs(input_flags) do input[field]=filter[field].whole end
    return input
end

function input_snapshot(job)
    local inputs={}
    for _,filter in ipairs(job.job_items.elements) do
        if filter.quantity>0 then inputs[#inputs+1]=native_input(filter) end
    end
    return inputs
end

function recipe_inputs(actor,building,recipe)
    local ok,result=pcall(preview,actor,building,recipe,input_snapshot)
    return ok and result or nil
end

function template_input(template,defaults)
    local filter=df.job_item:new()
    for _,source in ipairs{defaults or {},template} do
        for _,field in ipairs(input_fields) do
            if source[field]~=nil then filter[field]=source[field] end
        end
        for _,field in ipairs(input_flags) do
            for flag,value in pairs(source[field] or {}) do filter[field][flag]=value end
        end
    end
    local input=native_input(filter)
    filter:delete()
    return input
end

function with_input_matcher(callback)
    local filter=df.job_item:new()
    local function match(input,item)
        for _,field in ipairs(input_fields) do filter[field]=input[field] end
        for _,field in ipairs(input_flags) do filter[field].whole=input[field] end
        return matches_item(filter,item)
    end
    local ok,result,reason=xpcall(callback,debug.traceback,match)
    filter:delete()
    if not ok then error(result) end
    return result,reason
end

function accepts_commodity(input,typ,sub,mt,mi)
    if input.item_type>=0 and input.item_type~=typ or input.item_subtype>=0 and input.item_subtype~=sub
            or input.mat_type>=0 and input.mat_type~=mt or input.mat_index>=0 and input.mat_index~=mi then return false end
    local filter=df.job_item:new()
    local ok,result=pcall(function()
        for _,field in ipairs(input_fields) do filter[field]=input[field] end
        for _,field in ipairs(input_flags) do filter[field].whole=input[field] end
        return dfhack.job.isSuitableMaterial(filter,mt,mi,typ) and dfhack.job.isSuitableItem(filter,typ,sub)
    end)
    filter:delete()
    if not ok then error(result,0) end
    return result
end

local function retained_input(native,slot)
    local filter=native.job_items.elements[slot]
    if filter.flags1.sand_bearing then return true end
    local raw=native.job_type==df.job_type.CustomReaction and raw_reaction(native.reaction_name)
    local reagent=raw and filter.reagent_index>=0 and raw.reagents[filter.reagent_index]
    return reagent and reagent.flags and reagent.flags.PRESERVE_REAGENT
end

function attach(native,adv,plan,pos,splits,attachment,recipe)
    assert(plan.complete,wrong_input)
    attachment=attachment or {}
    attachment.quantities,attachment.tools,attachment.consumption,attachment.held_tools={},{},{},{}
    local held=plan.held_tools and held_ids(adv)
    for slot,quantity in pairs(plan.quantities or {}) do
        local filter=native.job_items.elements[slot]
        attachment.quantities[#attachment.quantities+1]={slot=slot,quantity=filter.quantity}
        filter.quantity=quantity
    end
    for _,choice in ipairs(plan.attached) do
        local item=choice.item
        assert(usable_source(adv,item),wrong_input)
        if held and choice.tool then
            assert(held[item.id],'Wield or hold the selected workshop tool to continue.')
            attachment.held_tools[#attachment.held_tools+1]=item.id
        end
        if choice.tool and choice.slot>=#native.job_items.elements then
            assert(workshop_rules.matches_tool(choice.tool,item),wrong_input)
            attachment.tools[#attachment.tools+1]={id=item.id,tool=choice.tool}
            -- Additional tools are local reservations. A native job-item
            -- link can be interpreted as a reagent by the game's worker.
            item.flags.in_job=true
        else
            local pieces=choice.pieces
            local target=improvement_target(recipe,choice.slot)
            if item.getStackSize and pieces<item:getStackSize() and not target then
                local split=assert(item:splitStack(pieces,true),wrong_input)
                splits[#splits+1]={part=split.id,source=item.id}
                split:categorize(true)
                item=split
            end
            assert(dfhack.job.attachJobItem(native,item,df.job_role_type.Reagent,choice.slot,-1),wrong_input)
            if target then
                attachment.improvement={item=item.id,before=#item.improvements}
            elseif plan.quantities and plan.quantities[choice.slot] and not retained_input(native,choice.slot) then
                attachment.consumption[#attachment.consumption+1]={id=item.id,count=pieces}
            end
        end
    end
    native.flags.special,native.flags.working,native.flags.suspend=true,true,false
    native.pos:assign(pos)
    assert(dfhack.job.addWorker(native,adv),not_ready)
    return attachment
end

function tools_available(adv,materials,attachment)
    if not attachment then return true end
    if attachment.held_tools and #attachment.held_tools>0 then
        local held=held_ids(adv)
        for _,id in ipairs(attachment.held_tools) do if not held[id] then return false end end
    end
    if not attachment.tools or #attachment.tools==0 then return true end
    local selected={}
    for _,entry in ipairs(attachment.tools) do selected[entry.id]=entry.tool end
    for _,item in ipairs(materials) do
        local tool=selected[item.id]
        if tool and item.flags.in_job and usable_source(adv,item,true) and workshop_rules.matches_tool(tool,item) then
            selected[item.id]=nil
        end
    end
    return next(selected)==nil
end

function release_attachment(native,attachment)
    if not attachment then return end
    if native then
        for _,entry in ipairs(attachment.quantities or {}) do
            native.job_items.elements[entry.slot].quantity=entry.quantity
        end
    end
    for _,entry in ipairs(attachment.tools or {}) do
        local item=df.item.find(entry.id)
        if item and #item.specific_refs==0 then item.flags.in_job=false end
    end
end

function settle_inputs(attachment)
    local remaining={}
    for _,entry in ipairs(attachment and attachment.consumption or {}) do
        local item=df.item.find(entry.id)
        if item and not item.flags.removed and not item.flags.garbage_collect then
            if item.flags.in_job or #item.specific_refs>0 or item:getStackSize()>entry.count then return false end
            remaining[#remaining+1]=item
        end
    end
    for _,item in ipairs(remaining) do
        if not dfhack.items.remove(item) then return false end
    end
    return true
end

function restore_splits(splits)
    for _,split in ipairs(splits or {}) do
        local part,source=df.item.find(split.part),df.item.find(split.source)
        if part and source and not part.flags.removed and not source.flags.removed
                and not part.flags.in_job and not source.flags.in_job then
            local amount=part:getStackSize()
            if dfhack.items.remove(part) then source:setStackSize(source:getStackSize()+amount) end
        end
    end
end

function start(adv,building,recipe,materials,selections,pos,splits,attachment)
    local native = assert(enqueue(adv,building,recipe),not_ready)
    splits=splits or {}
    attachment=attachment or {}
    local ok,reason = xpcall(function()
        attach(native,adv,native_plan(native,adv,materials,selections,false,recipe),pos,splits,attachment)
    end,debug.traceback)
    if not ok then
        if adv.job.current_job == native then adv.job.current_job = nil end
        dfhack.job.removeJob(native)
        release_attachment(nil,attachment)
        restore_splits(splits)
        error(reason)
    end
    return native,attachment
end

function set_binding_observer(observer)
    binding_observer=observer
end

local function finish_binding(job,item)
    book_recipes.finish_binding(item)
    if binding_observer then binding_observer(job,item) end
end

function apply_artwork(native,job)
    local art,spec=job.builtin.artwork,job.art_spec
    if not art or not spec or spec.type==df.job_art_specifier_type.None then return end
    native.art_spec.type,native.art_spec.id,native.art_spec.subid=spec.type,spec.id,spec.subid
    if art.choose_style then native.specdata.improvement=df.improvement_type[art.improvement] end
end

function artwork_available(spec)
    return reqscript('internal/resident-contracts/workshop_image_products').available(spec)
end

local function product_image(item,job,worker)
    -- Native statues and figurines can defer creating their image until a
    -- description is requested. Resolve it before checking job completion.
    if (not job.art_spec or job.art_spec.type==df.job_art_specifier_type.None) and item.image.id<0 then
        dfhack.items.getReadableDescription(item)
    end
    return reqscript('internal/resident-contracts/workshop_image_products').apply(job,item.image,worker,item)
end

local function finish_improvement(recipe,job,building,destination,worker)
    local claim=job.builtin_attachment and job.builtin_attachment.improvement
    local item=claim and df.item.find(claim.item)
    if not item or item.flags.removed or item.flags.garbage_collect then return false end
    local artwork=recipe.artwork
    local spec=job.art_spec
    local want_image=not artwork.choose_style or spec and spec.type~=df.job_art_specifier_type.None
    for i=claim.before,#item.improvements-1 do
        local imp=item.improvements[i]
        if want_image and imp:getType()==df.improvement_type[artwork.improvement] and not spec then
            imp:getImage(item)
        end
        if imp:isDecoration() and (not want_image or imp:getType()==df.improvement_type[artwork.improvement] and
                reqscript('internal/resident-contracts/workshop_image_products').apply(job,imp.image,worker)) then
            for _,entry in ipairs(building.contained_items) do
                if entry.item==item and entry.use_mode==df.building_item_role_type.TEMP then
                    if not dfhack.items.moveToGround(item,destination) then return false end
                    break
                end
            end
            return settle_inputs(job.builtin_attachment),nil,{item}
        end
    end
    return false
end

function finish(recipe,job,building,destination,adv)
    if job.builtin_yield then return workshop_yield.finish(job,building,destination,adv,settle_inputs) end
    if not building or not job.builtin_first then return false end
    if recipe.artwork and recipe.artwork.improvement then return finish_improvement(recipe,job,building,destination,adv) end
    local container_kind=recipe.reaction and apiary.container_product(recipe.reaction)
    local raw=recipe.reaction and raw_reaction(recipe.reaction)
    local direct=raw and not apiary.products(raw) and not book_recipes.products_for(raw)
    if container_kind then
        if not apiary.claim_container(job,building,destination,container_kind) then return false end
        if #recipe.products == 1 then return settle_inputs(job.builtin_attachment) end
    end
    local function expected(item)
        if recipe.reaction and not book_recipes.matches_product(recipe.reaction,item) then return false end
        if recipe.meal_level then
            if item:getType()~=I.FOOD then return false end
            local subtype=item:getSubtype()
            local defs=df.global.world.raws.itemdefs.food
            local def=subtype>=0 and subtype<#defs and defs[subtype]
            return def and def.level==recipe.meal_level
        end
        if direct then
            for _,product in ipairs(raw.products) do
                if df.reaction_product_itemst:is_instance(product) and product.item_type==item:getType()
                        and (product.item_subtype<0 or product.item_subtype==item:getSubtype()) then return true end
            end
            return false
        end
        for _,kind in ipairs(recipe.products) do
            if kind ~= container_kind and item:getType() == kind and (recipe.reaction or recipe.button.subtype < 0
                    or item:getSubtype() == recipe.button.subtype) then
                return not recipe.artwork or item:getMaker()==adv.hist_figure_id and product_image(item,job,adv)
            end
        end
    end
    local outputs = {}
    for _,slot in ipairs(building.contained_items) do
        local item = slot.item
        if slot.use_mode == df.building_item_role_type.TEMP and item and item.id >= job.builtin_first and expected(item) then
            outputs[#outputs+1] = item
        end
    end
    local delivered={}
    if #outputs>0 and not settle_inputs(job.builtin_attachment) then return false end
    for _,item in ipairs(outputs) do
        if dfhack.items.moveToGround(item,destination) then
            if recipe.reaction=='BIND_BOOK' then finish_binding(job,item) end
            delivered[#delivered+1]=item
        end
    end
    if #delivered>0 then return true,nil,delivered end
    for bx=building.x1//16,building.x2//16 do
        for by=building.y1//16,building.y2//16 do
            local block=dfhack.maps.getTileBlock(bx*16,by*16,building.z)
            for _,id in ipairs(block and block.items or {}) do
                local item=id>=job.builtin_first and df.item.find(id)
                if item and item.flags.on_ground and expected(item) and item.pos.z==building.z
                        and item.pos.x>=building.x1 and item.pos.x<=building.x2
                        and item.pos.y>=building.y1 and item.pos.y<=building.y2 then
                    if not settle_inputs(job.builtin_attachment) then return false end
                    if recipe.reaction=='BIND_BOOK' then finish_binding(job,item) end
                    return true,nil,{item}
                end
            end
        end
    end
    return false
end
