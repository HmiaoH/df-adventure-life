--@ module=true
local utils=require('utils')
local I,B=df.item_type,df.building_type
local station_types={[B.Workshop]=df.workshop_type,[B.Furnace]=df.furnace_type}
-- DF measures bars, full spools and bolts in material dimension units.
local dimensions={[I.BAR]=150,[I.THREAD]=15000,[I.CLOTH]=10000,[I.POWDER_MISC]=150}

local function utf(value)
    return utf8.len(value) and value or dfhack.df2utf(value)
end

local function recipes_by_product()
    local by_product={[I.INSTRUMENT]={},[I.TOOL]={}}
    for _,reaction in ipairs(df.global.world.raws.reactions.reactions) do
        for _,product in ipairs(reaction.products) do
            if df.reaction_product_itemst:is_instance(product) then
                local by_subtype,subtype=by_product[product.item_type],product.item_subtype
                if by_subtype and subtype>=0 and product.probability>0 then
                    local recipes=by_subtype[subtype] or {}
                    if recipes[#recipes]~=reaction then recipes[#recipes+1]=reaction end
                    by_subtype[subtype]=recipes
                end
            end
        end
    end
    return by_product
end

local function stations(reaction)
    local result,seen,magma,other={},{},false,false
    local building=reaction.building
    for i,kind in ipairs(building.type) do
        local enum=station_types[kind]
        local sub,custom=building.subtype[i],building.custom[i]
        local attrs=enum and enum.attrs[sub]
        local definition=custom>=0 and df.building_def.find(custom)
        local name=definition and definition.name or attrs and attrs.name
        if name and not seen[name] then
            seen[name]=true
            result[#result+1]=utf(name)
            local token=enum and enum[sub]
            if token and token:match('^Magma') then magma=true else other=true end
        end
    end
    return result,magma,other
end

local function reagent_name(reaction,reagent)
    local name=utils.call_with_string(reagent,'getDescription',reaction.index)
    if name=='Metal metal bars' then return 'Metal bars' end
    if name~='' then return utf(name) end
    if df.reaction_reagent_itemst:is_instance(reagent) and reagent.mat_type>=0 and reagent.mat_index>=0 then
        local mat=dfhack.matinfo.decode(reagent.mat_type,reagent.mat_index)
        if mat then return utf(mat:toString()) end
    end
    return 'Recipe ingredient'
end

local function reagent_rows(add,depth,reaction,reagent)
    local name=reagent_name(reaction,reagent)
    local quantity=reagent.quantity
    local dimension=df.reaction_reagent_itemst:is_instance(reagent) and dimensions[reagent.item_type]
    if reagent.flags.PRESERVE_REAGENT then
        local container=df.reaction_reagent_itemst:is_instance(reagent) and #reagent.contains>0
        add(depth,(container and 'Required container: %s' or 'Required tool: %s'):format(name))
    elseif dimension and quantity%dimension~=0 then
        add(depth,name)
        add(depth+1,('Material units: %d'):format(quantity))
    else
        add(depth,('%d x %s'):format(dimension and quantity//dimension or quantity,name))
    end
end

function describe(subtype)
    local def=dfhack.items.getSubtypeDef(I.INSTRUMENT,subtype)
    if not def then return {{text='Instrument recipe unavailable.',indent=0}} end
    local by_product=recipes_by_product()
    local parts={}
    for _,piece in ipairs(def.pieces) do parts[piece.index]=true end
    local rows={}
    local function add(depth,line)
        rows[#rows+1]={text=line,indent=2*depth}
    end
    local active={}
    local function add_recipes(depth,recipes,assembly)
        for n,reaction in ipairs(recipes) do
            if not active[reaction] then
                active[reaction]=true
                local names,magma,other=stations(reaction)
                add(depth,assembly and (n==1 and 'Assemble at' or 'Or assemble at')
                    or (n==1 and 'Make at' or 'Or make at'))
                for _,name in ipairs(names) do add(depth+1,name) end
                if #names==0 then add(depth+1,'Workshop unspecified in the recipe.') end
                local function add_ingredient(level,reagent)
                    reagent_rows(add,level,reaction,reagent)
                    if not df.reaction_reagent_itemst:is_instance(reagent) then return end
                    if reagent.item_type==I.TOOL then
                        local component_recipes=by_product[I.TOOL][reagent.item_subtype]
                        if component_recipes then
                            add_recipes(level+1,component_recipes,false)
                        elseif parts[reagent.item_subtype] then
                            add(level+1,'Component recipe unavailable.')
                        end
                    end
                    for _,index in ipairs(reagent.contains) do
                        add_ingredient(level+1,reaction.reagents[index])
                    end
                end
                for _,reagent in ipairs(reaction.reagents) do
                    if not reagent.flags.IN_CONTAINER then add_ingredient(depth+1,reagent) end
                end
                if reaction.flags.FUEL and (other or not magma) then
                    add(depth+1,magma and 'Fuel at non-magma furnaces.' or 'Fuel required.')
                end
                active[reaction]=nil
            end
        end
    end
    add(0,('Instrument recipe: %s'):format(utf(def.name)))
    local recipes=by_product[I.INSTRUMENT][subtype]
    if recipes then
        add_recipes(0,recipes,#def.pieces>0)
    else
        add(0,'Instrument recipe unavailable.')
    end
    return rows
end
