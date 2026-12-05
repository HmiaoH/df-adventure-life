--@ module=true
local hands=reqscript('internal/resident-contracts/hands')
local buildings = require('dfhack.buildings')
local utils = require('utils')
local workshops = require('dfhack.workshops')
local trade = reqscript('internal/resident-contracts/trade')
local catalog = reqscript('internal/resident-contracts/catalog')
local function farm() return reqscript('internal/resident-contracts/farm') end
local reactions = reqscript('internal/resident-contracts/workshop_reactions')
local station = reqscript('internal/resident-contracts/world_station')
local station_types = reqscript('internal/resident-contracts/workshop_stations')
local loaded,ledger=pcall(reqscript,'internal/resident-contracts/structure_ledger')
if not loaded or not ledger or not ledger.begin then
    ledger={begin=function()end,observe=function()end,complete=function()end,cancel=function()end,
        capture=function()end,completion_clear=function() return true end,forget=function()end}
end
local loaded_feedback,feedback=pcall(reqscript,'internal/resident-contracts/feedback')
if not loaded_feedback or not feedback or not feedback.show then
    feedback={show=function()end,completion=function()return false end}
end
local I, B, W, S = df.item_type, df.building_type, df.workshop_type, df.job_skill

categories = {
    {id='fell', label='Chop trees'},
    {id='build', label='Build'},
    {id='work', label='Workshop jobs'},
    {id='dig', label='Dig'},
}

local recipes = {
    fish = {
        {id='fish', label='Go fishing', native='Fish', skill=S.FISH, effort=16},
    },
    fell = {
        {id='fell_tree', label='Fell tree', skill=S.WOODCUTTING, tool=S.AXE, native='FellTree', effort=52,
            detail='Fell a mature tree with a wielded axe.'},
    },
    build = {
        {id='wall', label='Build wall', type=B.Construction, sub=df.construction_type.Wall, input='structural',
            detail='One log, stone boulder, or block.', effort=48},
        {id='floor', label='Build floor', type=B.Construction, sub=df.construction_type.Floor, input='structural',
            detail='One log, stone boulder, or block.', effort=36},
        {id='farm_plot', label='Build farm plot', type=B.FarmPlot, sub=-1, farm=true,
            detail='Prepare a rectangle of soil for planting.', effort=36},
        {id='hive', label='Place hive', type=B.Hive, sub=-1, input='hive', furniture=I.TOOL, tool_use='HIVE',
            detail='One finished hive. Choose an above-ground floor.', effort=28},
        {id='nest_box', label='Place nest box', type=B.NestBox, sub=-1, input='nest_box', furniture=I.TOOL, tool_use='NEST_BOX',
            detail='One finished nest box.', effort=28},
        {id='quern', label='Place quern', type=B.Workshop, sub=W.Quern, input='quern', furniture=I.QUERN,
            detail='One finished quern.', effort=28},
        {id='carpenter', label="Build carpenter's workshop", type=B.Workshop, sub=W.Carpenters, input='structural',
            detail='One log, stone boulder, or block. Select the center of a clear 3x3 area.', effort=76},
        {id='stoneworker', label="Build stoneworker's workshop", type=B.Workshop, sub=W.Masons, input='structural',
            detail='One log, stone boulder, or block. Select the center of a clear 3x3 area.', effort=76},
        {id='craftsdwarf', label="Build craftsdwarf's workshop", type=B.Workshop, sub=W.Craftsdwarfs, input='structural',
            detail='One log, stone boulder, or block. Select the center of a clear 3x3 area.', effort=76},
        {id='mechanic', label="Build mechanic's workshop", type=B.Workshop, sub=W.Mechanics, input='structural',
            detail='One log, stone boulder, or block. Select the center of a clear 3x3 area.', effort=76},
        {id='leatherworks', label='Build leather works', type=B.Workshop, sub=W.Leatherworks, input='structural',
            detail='One log, stone boulder, or block. Select the center of a clear 3x3 area.', effort=76},
        {id='jeweler', label="Build jeweler's workshop", type=B.Workshop, sub=W.Jewelers, input='structural',
            detail='One log, stone boulder, or block. Select the center of a clear 3x3 area.', effort=76},
        {id='still', label='Build still', type=B.Workshop, sub=W.Still, input='structural',
            detail='One log, stone boulder, or block. Select the center of a clear 3x3 area.', effort=76},
        {id='farmer', label="Build farmer's workshop", type=B.Workshop, sub=W.Farmers, input='structural',
            detail='One log, stone boulder, or block. Select the center of a clear 3x3 area.', effort=76},
        {id='screw_press', label='Build screw press', type=B.Workshop, sub=W.Custom, custom='SCREW_PRESS',
            input='mechanisms',furniture=I.TRAPPARTS,skill=S.MECHANICS, pair=true,
            detail='Two mechanisms. Choose a clear tile.', effort=76},
        {id='bed', label='Place bed', type=B.Bed, sub=-1, input='bed', furniture=I.BED,
            detail='One bed.', effort=28},
        {id='table', label='Place table', type=B.Table, sub=-1, input='table', furniture=I.TABLE,
            detail='One table.', effort=28},
        {id='chair', label='Place chair', type=B.Chair, sub=-1, input='chair', furniture=I.CHAIR,
            detail='One wooden chair.', effort=28},
        {id='throne', label='Place throne', type=B.Chair, sub=-1, input='throne', furniture=I.CHAIR,
            detail='One throne.', effort=28},
        {id='door', label='Place door', type=B.Door, sub=-1, input='door', furniture=I.DOOR,
            detail='One door. Choose a floor tile beside a wall.', effort=28},
        {id='box', label='Place storage box', type=B.Box, sub=-1, input='box', furniture=I.BOX,
            detail='One empty chest, coffer, or box.', effort=28},
        {id='cabinet', label='Place cabinet', type=B.Cabinet, sub=-1, input='cabinet', furniture=I.CABINET,
            detail='One empty cabinet.', effort=28},
        {id='coffin', label='Place coffin', type=B.Coffin, sub=-1, input='coffin', furniture=I.COFFIN,
            detail='One empty coffin.', effort=28},
        {id='statue', label='Place statue', type=B.Statue, sub=-1, input='statue', furniture=I.STATUE,
            detail='One finished statue.', effort=28},
        {id='slab', label='Place slab', type=B.Slab, sub=-1, input='slab', furniture=I.SLAB,
            detail='One slab.', effort=28},
        {id='weaponrack', label='Place weapon rack', type=B.Weaponrack, sub=-1, input='weaponrack', furniture=I.WEAPONRACK,
            detail='One weapon rack.', effort=28},
        {id='armorstand', label='Place armor stand', type=B.Armorstand, sub=-1, input='armorstand', furniture=I.ARMORSTAND,
            detail='One armor stand.', effort=28},
    },
    work = {
        {id='wood_cup', label='Make wooden cups', shop=W.Craftsdwarfs, product=I.GOBLET, input='wood', skill=S.WOODCRAFT,
            detail='One log makes three cups.', count=3, effort=44},
        {id='stone_cup', label='Make stone cups', shop=W.Craftsdwarfs, product=I.GOBLET, input='stone', skill=S.STONECRAFT,
            detail='One stone boulder makes three cups.', count=3, effort=44},
        {id='wood_figurine', label='Make wooden figurine', shop=W.Craftsdwarfs, product=I.FIGURINE, input='wood', skill=S.WOODCRAFT,
            detail='One log.', effort=40},
        {id='stone_figurine', label='Make stone figurine', shop=W.Craftsdwarfs, product=I.FIGURINE, input='stone', skill=S.STONECRAFT,
            detail='One stone boulder.', effort=40},
    },
    dig = {
        {id='dig_wall', label='Mine wall', native='Dig', dig_shape='wall',
            detail='Dig a natural wall with a wielded pick.'},
        {id='dig_stair_up', label='Carve up stairs', native='CarveUpwardStaircase', dig_shape='wall',
            result='STAIR_UP'},
        {id='dig_stair_down', label='Carve down stairs', native='CarveDownwardStaircase', dig_shape='floor',
            result='STAIR_DOWN', below=true},
        {id='dig_stair_both', label='Carve up/down stairs', native='CarveUpDownStaircase', dig_shape='wall',
            result='STAIR_UPDOWN', below=true},
        {id='dig_ramp', label='Carve ramp', native='CarveRamp', dig_shape='wall', result='RAMP'},
        {id='dig_channel', label='Dig channel', native='DigChannel', dig_shape='floor', result='EMPTY', below=true},
        {id='dig_remove_construction', label='Remove construction', native='RemoveConstruction',
            dig_shape='construction'},
    },
    surface = {
        {id='smooth_wall', label='Smooth stone wall', native='SmoothWall', surface='wall', skill=S.CUT_STONE, effort=36},
        {id='smooth_floor', label='Smooth stone floor', native='SmoothFloor', surface='floor', skill=S.CUT_STONE, effort=36},
        {id='engrave_wall', label='Engrave stone wall', native='DetailWall', surface='wall',
            engraving=true, skill=S.ENGRAVE_STONE, effort=52},
        {id='engrave_floor', label='Engrave stone floor', native='DetailFloor', surface='floor',
            engraving=true, skill=S.ENGRAVE_STONE, effort=52},
    },
}

for _,recipe in ipairs(recipes.dig) do
    recipe.tool,recipe.skill,recipe.effort=S.MINING,S.MINING,48
end

for _,cart in ipairs(catalog.wooden_carts) do
    recipes.work[#recipes.work+1]={id='Carpenters/'..cart.code,label=cart.name:gsub('^%l',string.upper),
        shop=W.Carpenters,product=I.TOOL,input='wood',skill=S.CARPENTRY,detail='One log.',effort=48,cart=cart}
end

-- These built-in jobs each have one input and a definite product whose
-- material is inherited directly. Other fortress jobs can require a chosen
-- subtype, containers, different amounts, or more than one input material.
local workshop_inputs = {
    {key='Carpenters',kind='wood',skill=S.CARPENTRY,detail='One log.'},
    {key='Masons',kind='stone',skill=S.CARVE_STONE,detail='One stone boulder.'},
    {key='Mechanics',kind='stone',skill=S.MECHANICS,detail='One stone boulder.'},
    {key='Leatherworks',kind='leather',skill=S.LEATHERWORK,detail='One piece of leather.'},
    {key='Jewelers',kind='gem',skill=S.CUTGEM,detail='One rough gem.'},
}
for _,spec in ipairs(workshop_inputs) do
    local sub = W[spec.key]
    for _,entry in ipairs(workshops.jobs_workshop[sub] or {}) do
        local filters, fields = entry.items, entry.job_fields
        local jobtype = fields and fields.job_type
        local attr = jobtype and df.job_type.attrs[jobtype]
        local product = attr and attr.item
        if product and product>=0 and #filters==1 and (not filters[1].quantity or filters[1].quantity==1) and
                dfhack.items.getSubtypeCount(product)<0 and product~=I.STATUE then
            local detail = spec.detail
            if product==I.BLOCKS then
                detail = spec.kind=='wood' and 'One log makes four blocks.' or 'One stone boulder makes four blocks.'
            end
            recipes.work[#recipes.work+1] = {id=spec.key..'/'..df.job_type[jobtype],label=entry.name:gsub('^%l',string.upper),
                shop=sub,product=product,input=spec.kind,skill=spec.key=='Masons' and attr.skill>=0 and attr.skill or spec.skill,
                detail=detail,count=product==I.BLOCKS and 4 or 1,effort=product==I.BLOCKS and 40 or 48}
        end
    end
end

-- Single finished fittings accepted by the fortress building filters. Some share
-- an item type but install in different orientations or require a specific tool use.
local fittings = {
    {'floodgate','floodgate','Floodgate','FLOODGATE'},
    {'hatch','hatch cover','Hatch','HATCH_COVER'},
    {'wall_grate','wall grate','GrateWall','GRATE'}, {'floor_grate','floor grate','GrateFloor','GRATE'},
    {'wall_bars','vertical bars','BarsVertical','BAR'}, {'floor_bars','floor bars','BarsFloor','BAR'},
    {'window','glass window','WindowGlass','WINDOW'}, {'traction_bench','traction bench','TractionBench','TRACTION_BENCH'},
    {'cage','cage','Cage','CAGE'}, {'restraint','restraint','Chain','CHAIN'},
    {'animal_trap','animal trap','AnimalTrap','ANIMALTRAP'},
    {'offering_place','altar','OfferingPlace','TOOL','PLACE_OFFERING'},
    {'bookcase','bookcase','Bookcase','TOOL','BOOKCASE'},
    {'display','display furniture','DisplayFurniture','TOOL','DISPLAY_OBJECT'},
    {'instrument','stationary instrument','Instrument','INSTRUMENT'},
}
for _,f in ipairs(fittings) do
    local kind,item=B[f[3]],I[f[4]]
    if kind and item then
        table.insert(recipes.build,{id=f[1],label='Place '..f[2],type=kind,sub=-1,input='fitting',
            furniture=item,tool_use=f[5],detail='Install a finished item.',effort=28})
    end
end
local blocks_own_tile={statue=true,window=true,wall_bars=true,wall_grate=true,floodgate=true}
local function own_tile(recipe)
    return recipe.id=='floor' or (recipe.furniture and not recipe.pair and not blocks_own_tile[recipe.id])
end

for _,recipe in ipairs(station_types.build_recipes()) do
    recipes.build[#recipes.build+1]=recipe
end

local by_id = {}
for category, list in pairs(recipes) do
    for _, recipe in ipairs(list) do
        recipe.category = category
        recipe.needs_blunt = category=='build' and not recipe.farm and (not recipe.furniture or recipe.pair)
        by_id[recipe.id] = recipe
    end
end

local function get_recipe(id)
    return by_id[id] or reactions.get(id)
end

local function recipe_list(category)
    if category~='work' then return recipes[category] end
    local result={table.unpack(recipes.work)}
    for _,recipe in ipairs(reactions.list()) do result[#result+1]=recipe end
    return result
end

local needs = {
    fitting='Bring the matching finished item.',
    mechanisms='Bring two different mechanisms.',
    structural='Bring a log, stone boulder, or block.', bed='Bring a bed.',
    fireproof='Bring a fire-safe boulder or block.', anvil='Bring a fire-safe anvil.',
    table='Bring a table.', chair='Bring a wooden chair.', throne='Bring a throne.', door='Bring a door.',
    box='Bring an empty chest, coffer, or box.',
    cabinet='Bring an empty cabinet.', coffin='Bring an empty coffin.', statue='Bring a finished statue.', slab='Bring a slab.',
    weaponrack='Bring a weapon rack.', armorstand='Bring an armor stand.',
    wood='Bring a log.', stone='Bring a stone boulder.', leather='Bring a piece of leather.', gem='Bring a rough gem.',
    hive='Bring a finished hive.',
    nest_box='Bring a finished nest box.',
    quern='Bring a finished quern.',
}
local no_options = {
    fell='Stand next to a mature tree and wield an axe.',
    build='Stand beside an open floor tile. Bring building materials.',
    work='Stand on or beside a finished workshop.',
    dig='Stand next to a natural wall and wield a pick.',
}

local function offset(pos,x,y,z)
    return {x=pos.x+x,y=pos.y+y,z=pos.z+z}
end

local function global_pos(pos)
    local m = df.global.world.map
    return offset(pos,m.region_x*48,m.region_y*48,m.region_z)
end

local function local_pos(pos)
    local m = df.global.world.map
    return offset(pos,-m.region_x*48,-m.region_y*48,-m.region_z)
end

local function same(a,b)
    return a.x==b.x and a.y==b.y and a.z==b.z
end

local function close(a,b)
    return a.z==b.z and math.abs(a.x-b.x)<=1 and math.abs(a.y-b.y)<=1
end

local function local_actor(adv)
    return adv and dfhack.isMapLoaded() and dfhack.maps.getTileBlock(adv.pos) ~= nil
end

local function hands_and_safety(adv)
    if dfhack.units.isDead(adv) or adv.counters.stunned>0 or adv.counters.unconscious>0 or
            adv.counters.webbed>0 or adv.counters.suffocation>0 then
        return nil,'You cannot work in your current condition.'
    end
    if adv.status2.limbs_grasp_count<=0 then return nil,'You need a working hand.' end
    return true
end

local knife_tools={ITEM_TOOL_KNIFE_CARVING=true,ITEM_TOOL_KNIFE_BONING=true,ITEM_TOOL_KNIFE_SLICING=true}

local function small_knife(item)
    local kind=item:getType()
    if kind~=I.TOOL and kind~=I.WEAPON or item:getSharpness()<=0 then return false end
    local def=dfhack.items.getSubtypeDef(kind,item:getSubtype())
    if not def then return false end
    local name=def.name:lower()
    if kind==I.TOOL then
        -- The base-game carving and slicing knives use volume 15, the boning knife 5.
        return def.size<=20 and (knife_tools[def.id] or name=='knife' or name:match(' knife$')~=nil)
    end
    return item:getMeleeSkill()==S.DAGGER and
        (def.id=='ITEM_WEAPON_DAGGER' or def.id:match('^ITEM_WEAPON_DAGGER_')~=nil or name=='knife' or name=='small knife')
end

local function equipped_tools(adv,skill,for_surface)
    local items,seen = {},{}
    local parts = adv.body.body_plan.body_parts
    local status = adv.body.components and adv.body.components.body_part_status
    for _,entry in ipairs(adv.inventory) do
        local index,item = entry.body_part_id,entry.item
        local held=entry.mode==df.inv_item_role_type.Weapon or for_surface and entry.mode==df.inv_item_role_type.Hauled
        if item and held and index>=0 and index<#parts and parts[index].flags.GRASP and
                (not status or not status[index].missing) and
                not item.flags.in_job and not item.flags.removed and not seen[item.id] and
                (for_surface and small_knife(item) or not for_surface and item:getMeleeSkill()==skill) then
            items[#items+1]=item
            seen[item.id]=true
        end
    end
    return items
end

local function work_tools(adv,recipe)
    return equipped_tools(adv,recipe.tool,recipe.surface~=nil)
end

local function work_tool(adv,recipe,id)
    for _,item in ipairs(work_tools(adv,recipe)) do
        if not id or item.id==id then return item end
    end
end

local function equipped_tool(adv,skill,id)
    for _,item in ipairs(equipped_tools(adv,skill)) do
        if not id or item.id==id then return item end
    end
end

-- An NPC may keep a carving knife strapped to their body between jobs.
-- They hold their own tool in a free hand during the lesson.
function ready_craft_tool(session,worker)
    local saved=session.craft_tool
    if work_tool(worker,recipes.surface[1],saved and saved.item) then return true end
    local modes=df.inv_item_role_type
    local occupied,entry={},nil
    for _,carried in ipairs(worker.inventory) do
        local item=carried.item
        if item and (carried.mode==modes.Weapon or carried.mode==modes.Hauled) then
            occupied[carried.body_part_id]=true
        end
        if item and (not saved or item.id==saved.item) and not item.flags.in_job and not item.flags.removed
                and (carried.mode==modes.Strapped or carried.mode==modes.Hauled) and small_knife(item) then
            local owner=dfhack.items.getOwner(item)
            if not owner or owner.id==worker.id then entry=carried end
        end
    end
    if not entry then return false end
    local components=worker.body.components.body_part_status
    for index,part in ipairs(worker.body.body_plan.body_parts) do
        if part.flags.GRASP and not components[index].missing and not occupied[index] then
            local restore=saved or {item=entry.item.id,mode=entry.mode,part=entry.body_part_id,unit=worker.id}
            if dfhack.items.moveToInventory(entry.item,worker,modes.Hauled,index) then
                restore.hand=index
                session.craft_tool=restore
                return true
            end
        end
    end
    return false
end

function release_craft_tool(session,worker)
    local saved=session.craft_tool
    if not saved or not local_actor(worker) or saved.unit~=worker.id then return end
    for _,entry in ipairs(worker.inventory) do
        if entry.item and entry.item.id==saved.item and entry.mode==df.inv_item_role_type.Hauled
                and entry.body_part_id==saved.hand and not entry.item.flags.in_job then
            dfhack.items.moveToInventory(entry.item,worker,saved.mode,saved.part)
            break
        end
    end
    session.craft_tool=nil
end

local function in_rectangle(point,pos,w,h)
    return point.z==pos.z and point.x>=pos.x and point.x<pos.x+w and point.y>=pos.y and point.y<pos.y+h
end

local function ground_items(pos,w,h)
    local items,blocks,seen = {},{},{}
    for bx=pos.x//16,(pos.x+w-1)//16 do
        for by=pos.y//16,(pos.y+h-1)//16 do
            local p = {x=math.max(pos.x,bx*16),y=math.max(pos.y,by*16),z=pos.z}
            local block = dfhack.maps.getTileBlock(p)
            if block then blocks[#blocks+1]=block end
        end
    end
    for _,block in ipairs(blocks) do
        for _,id in ipairs(block.items) do
            if not seen[id] then
                seen[id]=true
                local item = df.item.find(id)
                if item and item.flags.on_ground and in_rectangle(item.pos,pos,w,h) then items[#items+1]=item end
            end
        end
    end
    return items
end

local function supplies(adv,for_construction,station)
    local items,seen,floor = {},{},{}
    for _,item in ipairs(trade.inventory(adv)) do
        if not seen[item.id] then items[#items+1]=item; seen[item.id]=true end
    end
    local radius = for_construction and 0 or 1
    local origin=offset(adv.pos,-radius,-radius,0)
    local w,h=2*radius+1,2*radius+1
    local workshop=not for_construction and (station or dfhack.buildings.findAtTile(adv.pos))
    if workshop and (workshop:getType()==B.Workshop or workshop:getType()==B.Furnace) then
        origin={x=workshop.x1,y=workshop.y1,z=workshop.z}
        w,h=workshop.x2-workshop.x1+1,workshop.y2-workshop.y1+1
    else workshop=nil end
    local function add(item,pos)
        if seen[item.id] then return end
        seen[item.id]=true
        items[#items+1]=item
        floor[item.id]=pos
        if not workshop then return end
        local f=item.flags
        local owner=dfhack.items.getOwner(item)
        if f.forbid or f.hidden or f.in_job or f.in_building or f.removed or f.garbage_collect
                or owner and owner.id~=adv.id then return end
        for _,child in ipairs(dfhack.items.getContainedItems(item)) do add(child,pos) end
    end
    for _,item in ipairs(ground_items(origin,w,h)) do
        local designation = dfhack.maps.getTileFlags(item.pos)
        if designation and not designation.hidden and
                (not workshop or dfhack.buildings.containsTile(workshop,item.pos.x,item.pos.y)) then
            add(item,item.pos)
        end
    end
    if workshop then
        -- Temporary workshop stock has a BUILDING_HOLDER reference. DF
        -- reserves in_building for structural materials even in a TEMP slot.
        for _,slot in ipairs(workshop.contained_items) do
            local item=slot.item
            if slot.use_mode==df.building_item_role_type.TEMP and item and not item.flags.in_building then
                add(item,item.pos)
            end
        end
    end
    return items,floor
end

local function reaction_tool(adv,recipe,id,items)
    for _,item in ipairs(items or supplies(adv)) do
        local flags=item.flags
        local owner=dfhack.items.getOwner(item)
        if (not id or item.id==id) and not (flags.forbid or flags.hidden or flags.in_job or flags.in_building or
                flags.removed or flags.garbage_collect) and (not owner or owner.id==adv.id) and
                reactions.matches_item(recipe,item,true) then return item end
    end
end

function tools_for(adv,choice)
    local recipe=choice and get_recipe(choice.recipe)
    local result={}
    if not recipe or not local_actor(adv) then return result end
    local function add(item,source,ground_pos)
        result[#result+1]={id=item.id,label=dfhack.df2utf(dfhack.items.getReadableDescription(item)),source=source,
            pos=ground_pos and offset(ground_pos,0,0,0) or nil}
    end
    if recipe.tool_slot then
        local items,ground=supplies(adv)
        for _,item in ipairs(items) do
            if item.id~=choice.material_id and reaction_tool(adv,recipe,item.id,{item}) then
                add(item,ground[item.id] and 'ground' or 'inventory',ground[item.id])
            end
        end
    elseif recipe.tool or recipe.surface then
        for _,item in ipairs(work_tools(adv,recipe)) do add(item,'equipped') end
    end
    return result
end

local function available_furniture(item,adv)
    local flags = item.flags
    local owner = dfhack.items.getOwner(item)
    return not (flags.in_job or flags.in_building or flags.removed or (owner and owner.id~=adv.id)) and item.world_data_id<0 and
        #item.specific_refs==0 and #dfhack.items.getContainedItems(item)==0 and
        not dfhack.items.getGeneralRef(item,df.general_ref_type.CONTAINS_UNIT)
end

local function fire_safe(material)
    -- Match the fortress building reagent's fire_safe test.
    local heat=material and material.heat
    return heat and heat.melting_point>11000 and heat.boiling_point>11000 and heat.ignite_point>11000
        and heat.heatdam_point>11000 and (heat.colddam_point==60001 or heat.colddam_point<11000)
end

local function suitable(item,recipe,adv)
    local kind = recipe.input
    local typ = item:getType()
    if kind=='quern' and typ~=I.QUERN then return false end
    if kind=='anvil' and typ~=I.ANVIL or kind=='fireproof' and typ~=I.BOULDER and typ~=I.BLOCKS then return false end
    if kind=='mechanisms' and typ~=I.TRAPPARTS then return false end
    if recipe.furniture and typ~=recipe.furniture or kind=='wood' and typ~=I.WOOD or kind=='stone' and typ~=I.BOULDER or
            kind=='leather' and typ~=I.SKIN_TANNED or kind=='gem' and typ~=I.ROUGH or
            kind=='structural' and typ~=I.WOOD and typ~=I.BOULDER and typ~=I.BLOCKS then
        return false
    end
    if item.flags.forbid or item.flags.hidden or item.flags.garbage_collect or item:getStackSize()<1 then return false end
    if kind=='mechanisms' then
        local flags=item.flags
        local owner=dfhack.items.getOwner(item)
        return not (flags.in_job or flags.in_building or flags.removed or flags.artifact_mood)
            and (not owner or owner.id==adv.id) and #item.specific_refs==0
    end
    if recipe.tool_use and not item:hasToolUse(df.tool_uses[recipe.tool_use]) then return false end
    if recipe.id=='instrument' then
        local def=dfhack.items.getSubtypeDef(typ,item:getSubtype())
        if not def or not def.flags.PLACED_AS_BUILDING then return false end
    end
    if recipe.furniture then
        if not available_furniture(item,adv) then return false end
    elseif not trade.saleable(item,adv) then
        return false
    end
    if recipe.code then return reactions.matches_item(recipe,item,false) end
    if recipe.furniture and kind~='chair' and kind~='throne' then return true end
    local mat = dfhack.matinfo.decode(item)
    local flags = mat and mat.material.flags
    if not flags then return false end
    if kind=='chair' then return flags.WOOD end
    if kind=='throne' then return not flags.WOOD end
    if kind=='wood' then return typ==I.WOOD and flags.WOOD end
    if kind=='stone' then return typ==I.BOULDER and flags.IS_STONE end
    if kind=='leather' then return flags.LEATHER end
    if kind=='gem' then return flags.IS_GEM end
    if kind=='anvil' then return fire_safe(mat.material) end
    if kind=='fireproof' and not fire_safe(mat.material) then return false end
    return item:isBuildMat() and (flags.WOOD or flags.IS_STONE or flags.IS_METAL or flags.IS_GLASS)
end

local function raw_item(items,recipe,adv,id,exclude)
    for _,item in ipairs(items) do
        if item.id~=exclude and (not id or item.id==id) and suitable(item,recipe,adv) then return item end
    end
end

local function second_component(recipe)
    if recipe.second_input then return {input=recipe.second_input} end
    return recipe
end

local function tile(pos,allow_hidden)
    local tt = dfhack.maps.getTileType(pos)
    if not tt then return end
    local des,occ = dfhack.maps.getTileFlags(pos)
    if des.hidden and not allow_hidden then return end
    return df.tiletype.attrs[tt],des,occ,tt
end

local function fishing_water(adv,pos)
    local dx,dy=pos.x-adv.pos.x,pos.y-adv.pos.y
    if pos.z~=adv.pos.z or math.abs(dx)>1 or math.abs(dy)>1 or dx==0 and dy==0 then return end
    local standing,footing=tile(adv.pos)
    if not standing or footing.flow_size>=4 then return end
    local attr,water=tile(pos)
    if not attr then return end
    local shapes=df.tiletype_shape
    if water.flow_size>0 and not water.liquid_type and
            attr.material~=df.tiletype_material.FROZEN_LIQUID then return true end
    if attr.shape~=shapes.EMPTY and attr.shape~=shapes.RAMP_TOP and attr.shape~=shapes.BROOK_TOP then return end
    attr,water=tile(offset(pos,0,0,-1))
    -- DF's Fish job targets the visible surface even when the liquid is one level below.
    return attr and water.flow_size>0 and not water.liquid_type and
        attr.material~=df.tiletype_material.FROZEN_LIQUID
end

function fishing_available(adv)
    if not local_actor(adv) then return false end
    for dy=-1,1 do
        for dx=-1,1 do
            if fishing_water(adv,offset(adv.pos,dx,dy,0)) then return true end
        end
    end
    return false
end

local function work_reachable(adv,pos,recipe)
    if recipe.category=='fish' then return fishing_water(adv,pos) end
    if close(adv.pos,pos) then return true end
    if recipe.category~='dig' or adv.pos.x~=pos.x or adv.pos.y~=pos.y or math.abs(adv.pos.z-pos.z)~=1 then return false end
    local standing=tile(adv.pos)
    if not standing then return false end
    local shape=standing.shape
    local s=df.tiletype_shape
    return shape==s.STAIR_UPDOWN or pos.z<adv.pos.z and shape==s.STAIR_DOWN or
        pos.z>adv.pos.z and shape==s.STAIR_UP
end

local function stair_below(adv,pos,recipe)
    return (recipe.result=='STAIR_UP' or recipe.result=='STAIR_UPDOWN') and
        pos.z==adv.pos.z-1 and work_reachable(adv,pos,recipe)
end

-- Resolve the native base stratum using the same biome and layer indices
-- that DFHack's map cache uses. The stratum is an identity check, not a
-- conversion from real material strength to a mining timer.
local function geological_material(pos,layer)
    if not dfhack.maps.getTileBiomeRgn or not dfhack.maps.getRegionBiome or
            not df.world_geo_biome or not layer or layer<0 then return end
    local x,y=dfhack.maps.getTileBiomeRgn(pos)
    if not x or not y or x<0 or y<0 then return end
    local biome=dfhack.maps.getRegionBiome(x,y)
    local geology=biome and df.world_geo_biome.find(biome.geo_index)
    local stratum=geology and layer<#geology.layers and geology.layers[layer]
    if stratum and stratum.mat_index>=0 then return stratum.mat_index end
end

local function excavation_site(adv,pos,recipe)
    local attr,des,occ,tt=tile(pos,stair_below(adv,pos,recipe))
    if not attr or same(adv.pos,pos) or des.flow_size>0 or occ.unit or occ.unit_grounded then return end
    local m,s=df.tiletype_material,df.tiletype_shape
    local bld=dfhack.buildings.findAtTile(pos)
    if recipe.dig_shape=='construction' then
        if attr.material~=m.CONSTRUCTION then return end
        if bld and (bld:getType()~=B.Construction or bld:getBuildStage()~=bld:getMaxBuildStage() or #bld.jobs>0) then return end
        local c=dfhack.constructions.findAtTile(pos)
        if not c or c.flags.top_of_wall or c.flags.reinforced then return end
        local identity=('%d/%d/%d/%d/%d/%d'):format(tt,c.original_tile,c.item_type,c.item_subtype,c.mat_type,c.mat_index)
        return identity,c.original_tile
    end
    if bld then return end
    local mat=attr.material
    local earth=mat==m.STONE or mat==m.SOIL or mat==m.MINERAL or mat==m.LAVA_STONE or mat==m.FEATURE
    local grass=mat==m.GRASS_LIGHT or mat==m.GRASS_DARK or mat==m.GRASS_DRY or mat==m.GRASS_DEAD
    if not earth and not (recipe.dig_shape=='floor' and grass) then return end
    if recipe.below and not dfhack.maps.getTileType(offset(pos,0,0,-1)) then return end
    local shape=attr.shape
    if recipe.dig_shape=='wall' and shape==s.WALL or
            recipe.dig_shape=='floor' and (shape==s.FLOOR or shape==s.BOULDER or shape==s.PEBBLES) then
        -- Preserve the actual material assignment when a vein is visible,
        -- but ignore the cosmetic variants of the same excavated tile.
        local identity=tostring(mat)..'/'..tostring(shape)..'/'..tostring(des.geolayer_index or -1)
        if mat==m.STONE or mat==m.SOIL then
            local stratum=geological_material(pos,des.geolayer_index)
            if stratum then identity=identity..'/layer:'..stratum end
        elseif mat==m.MINERAL and dfhack.maps.getTileAssignment and df.block_square_event_mineralst then
            local block=dfhack.maps.getTileBlock(pos)
            for _,event in ipairs(block and block.block_events or {}) do
                if df.block_square_event_mineralst:is_instance(event) and
                        dfhack.maps.getTileAssignment(event.tile_bitmask,pos.x%16,pos.y%16) then
                    identity=identity..'/'..tostring(event.inorganic_mat)
                end
            end
        end
        return identity
    end
end

local function engraving_at(pos)
    local events=df.global.world.event
    for _,record in ipairs(events.engravings) do
        if same(record.pos,pos) then return record end
    end
end

local function stone_surface(attr,recipe,pos)
    if not attr then return end
    local m,s=df.tiletype_material,df.tiletype_shape
    local mat,shape=attr.material,attr.shape
    local fits=recipe.surface=='wall' and shape==s.WALL or
        recipe.surface=='floor' and (shape==s.FLOOR or shape==s.PEBBLES or shape==s.BOULDER)
    if not fits then return end
    if mat==m.CONSTRUCTION then
        if not recipe.engraving then return end
        local structure=dfhack.constructions.findAtTile(pos)
        local material=structure and dfhack.matinfo.decode(structure.mat_type,structure.mat_index)
        if material and material.material and material.material.flags.IS_STONE then
            return ('construction/%s/%d/%d'):format(recipe.surface,structure.mat_type,structure.mat_index)
        end
    elseif mat==m.STONE or mat==m.MINERAL or mat==m.FEATURE or mat==m.LAVA_STONE then
        return tostring(mat)..'/'..recipe.surface
    end
end

local function surface_site(adv,pos,recipe)
    local attr,des,occ=tile(pos)
    local identity=stone_surface(attr,recipe,pos)
    if not identity or des.flow_size>0 then return end
    local occupancy=df.tile_building_occ
    if occ.building>occupancy.Passable and occ.building~=occupancy.Dynamic then return end
    local own_tile=same(adv.pos,pos)
    -- The native floor jobs require the worker to stand on the surface.
    if recipe.surface=='floor' then
        if not own_tile then return end
    elseif own_tile or occ.unit or occ.unit_grounded then
        return
    end
    local smooth=attr.special==df.tiletype_special.SMOOTH
    if recipe.engraving then
        if not smooth or engraving_at(pos) then return end
    else
        local special,s,shape=attr.special,df.tiletype_special,df.tiletype_shape
        local loose=attr.shape==shape.PEBBLES or attr.shape==shape.BOULDER
        local worn=special==s.WORN_1 or special==s.WORN_2 or special==s.WORN_3
        if smooth or not (special==s.NORMAL or worn or loose and special==s.NONE) then return end
    end
    return identity
end

local function native_site(adv,pos,recipe)
    if recipe.category=='fish' then return work_reachable(adv,pos,recipe) end
    if recipe.category=='dig' then return excavation_site(adv,pos,recipe) end
    if recipe.surface then return surface_site(adv,pos,recipe) end
    local attr = tile(pos)
    if not attr or same(adv.pos,pos) then return end
    if attr.material~=df.tiletype_material.TREE then return end
    local tree = dfhack.maps.getPlantAtTile(pos)
    local plants = df.global.world.raws.plants.all
    if tree and tree.tree_info and same(pos,tree.pos) and tree.material>=0 and tree.material<#plants then
        return plants[tree.material],tree.material,tree
    end
end

function felling_tree(adv,pos)
    if not local_actor(adv) then return nil,'Return to the local map first.' end
    local ok,reason=hands_and_safety(adv)
    if not ok then return nil,reason end
    if not close(adv.pos,pos) then return nil,'Stand next to the trunk to chop it.' end
    local attr=tile(pos)
    local tree=attr and attr.material==df.tiletype_material.TREE and dfhack.maps.getPlantAtTile(pos)
    if not tree or not close(adv.pos,tree.pos) or not native_site(adv,tree.pos,by_id.fell_tree) then
        return nil,'Stand next to the trunk to chop it.'
    end
    local tool=equipped_tool(adv,S.AXE)
    if not tool then return nil,'Wield an axe to continue.' end
    return tree,nil,tool.id
end

-- Custom workshop ids belong to the active world. Only offer the press
-- when the installed raw actually specifies the two mechanisms we accept.
local function custom_id(recipe)
    if not recipe.custom then return -1 end
    local defs=df.global.world.raws.buildings
    for _,def in ipairs(defs and defs.workshops or {}) do
        if def.code==recipe.custom and #def.build_items==1 then
            local part=def.build_items[0]
            if part.item_type==I.TRAPPARTS and part.quantity==2 and part.item_subtype<0
                    and part.mat_type<0 and part.mat_index<0 then return def.id end
        end
    end
end

local function building_size(recipe)
    if recipe.farm then return 1,1,0,0 end
    local _,w,h,cx,cy = dfhack.buildings.getCorrectSize(1,1,recipe.type,recipe.sub,custom_id(recipe),0)
    return w,h,cx,cy
end

local function build_reachable(adv,pos,w,h,recipe)
    if not in_rectangle(adv.pos,offset(pos,-1,-1,0),w+2,h+2) then return false end
    if in_rectangle(adv.pos,pos,w,h) then return recipe.farm or own_tile(recipe) end
    local x=math.max(pos.x,math.min(adv.pos.x,pos.x+w-1))
    local y=math.max(pos.y,math.min(adv.pos.y,pos.y+h-1))
    if x==adv.pos.x or y==adv.pos.y then return true end
    -- A diagonal interaction reaches around an open side, not through a
    -- sealed corner. Only check the two side tiles, never a future wall tile.
    local shapes=df.tiletype_shape
    local function open_side(p)
        local attr,des,occ=tile(p)
        return attr and (attr.shape==shapes.FLOOR or attr.shape==shapes.BOULDER
            or attr.shape==shapes.PEBBLES or attr.shape==shapes.RAMP or attr.shape==shapes.SHRUB)
            and (not occ or not df.tile_building_occ or occ.building~=df.tile_building_occ.Impassable)
            and des.flow_size<4
    end
    return open_side({x=x,y=adv.pos.y,z=pos.z}) or open_side({x=adv.pos.x,y=y,z=pos.z})
end

local function door_support(pos)
    for _,direction in ipairs{{-1,0},{1,0},{0,-1},{0,1}} do
        local attr = tile(offset(pos,direction[1],direction[2],0))
        if attr and (attr.shape==df.tiletype_shape.WALL or attr.shape==df.tiletype_shape.FORTIFICATION) then return true end
    end
end

-- Construction tools must be gripped in a working hand. Backpacks, containers
-- and the floor never satisfy the requirement.
local function held_tools(adv)
    local items,seen = {},{}
    local parts=adv.body.body_plan.body_parts
    local status=adv.body.components and adv.body.components.body_part_status
    for _,entry in ipairs(adv.inventory) do
        local index,item=entry.body_part_id,entry.item
        if item and (entry.mode==df.inv_item_role_type.Weapon or entry.mode==df.inv_item_role_type.Hauled)
                and index>=0 and index<#parts and parts[index].flags.GRASP
                and (not status or not status[index].missing) and not seen[item.id] then
            items[#items+1]=item
            seen[item.id]=true
        end
    end
    return items
end

local function is_held(adv,item)
    for _,held in ipairs(held_tools(adv)) do if held.id==item.id then return true end end
    return false
end

local missing_blunt='Hold a blunt tool, such as a hammer or mace, for construction.'
local missing_fitting='Hold the selected finished item in a working hand.'
local function has_construction_tool(adv)
    local workshop=reqscript('internal/resident-contracts/workshop_builtins')
    for _,it in ipairs(held_tools(adv)) do
        if workshop.available_tool(adv,it,'BLUNT') then return true end
    end
    return false
end

local function build_site(adv,pos,recipe,w,h,structure)
    if adv.pos.z~=pos.z then return nil,'Choose a building site on your current level.' end
    if recipe.farm then return farm().validate_site(adv,pos,w,h) end
    if not own_tile(recipe) and in_rectangle(adv.pos,pos,w,h) then return nil,'Stand outside the building footprint.' end
    local shapes=df.tiletype_shape
    local allow_low_plants=recipe.type==B.Workshop and dfhack.world.isAdventureMode()
    for dx=0,w-1 do
        for dy=0,h-1 do
            local p = offset(pos,dx,dy,0)
            local attr,des = tile(p,true)
            local shape=attr and attr.shape
            -- DFHack can place the workshop over these naturally passable tiles.
            local low_plant=allow_low_plants and attr and not des.subterranean
                and (shape==shapes.SHRUB or shape==shapes.SAPLING)
            local existing = attr and dfhack.buildings.findAtTile(p)
            local reason
            if not attr then
                reason='The ground here cannot hold a building.'
            elseif des.hidden then
                reason='Choose a visible tile for the building.'
            elseif not low_plant and shape~=shapes.FLOOR and shape~=shapes.BOULDER and shape~=shapes.PEBBLES then
                reason='The ground here is not flat enough for a building.'
            elseif des.flow_size>0 then
                reason='Clear the liquid from the building area.'
            elseif (existing and existing~=structure)
                    or (recipe.type==B.Construction and dfhack.constructions.findAtTile(p)) then
                reason='Clear the other building from the area.'
            end
            if reason then return nil,reason end
            if recipe.type==B.Hive and des.subterranean then return nil,'Choose an above-ground floor for the hive.' end
        end
    end
    if recipe.type==B.Door and not door_support(pos) then return nil,'A door needs a wall beside it.' end
    local ground = ground_items(pos,w,h)
    local loose
    for _,item in ipairs(ground) do
        if structure or loose then return nil,'Clear other loose items from the building footprint.' end
        loose=item.id
    end
    return true,nil,loose
end

local function build_material(adv,pos,recipe,items,selected,second)
    if recipe.custom and not custom_id(recipe) then return nil,'This workshop is unavailable in this world.' end
    local w,h = building_size(recipe)
    local ok,reason,site_item = build_site(adv,pos,recipe,w,h)
    if not ok then return nil,reason end
    if selected and not raw_item(items,recipe,adv,selected) then return nil,'The selected material is no longer available.' end
    local raw = raw_item(items,recipe,adv,selected or site_item)
    if site_item and (not raw or raw.id~=site_item) then return nil,'Clear other loose items from the building footprint.' end
    if recipe.pair and raw and not raw_item(items,second_component(recipe),adv,second,raw.id) then
        return nil,needs[recipe.second_input or recipe.input]
    end
    if raw and recipe.needs_blunt and not has_construction_tool(adv) then return nil,missing_blunt end
    if raw and recipe.furniture and not recipe.pair and not is_held(adv,raw) then
        if selected then return nil,missing_fitting end
        raw=nil
        for _,item in ipairs(held_tools(adv)) do
            if suitable(item,recipe,adv) then raw=item;break end
        end
        if not raw then return nil,missing_fitting end
    end
    return raw,not raw and needs[recipe.input] or nil
end

local function input_candidate(item,recipe)
    local kind,typ=recipe.input,item:getType()
    if recipe.furniture then return typ==recipe.furniture end
    if kind=='quern' then return typ==I.QUERN end
    if kind=='mechanisms' then return typ==I.TRAPPARTS end
    if kind=='structural' then return typ==I.WOOD or typ==I.BOULDER or typ==I.BLOCKS end
    if kind=='fireproof' then return typ==I.BOULDER or typ==I.BLOCKS end
    if kind=='anvil' then return typ==I.ANVIL end
    if kind=='wood' then return typ==I.WOOD end
    if kind=='stone' then return typ==I.BOULDER end
    if kind=='leather' then return typ==I.SKIN_TANNED end
    if kind=='gem' then return typ==I.ROUGH end
    return false
end

local function unavailable_candidate(item,adv)
    local flags=item.flags
    local owner=dfhack.items.getOwner(item)
    return flags.forbid or flags.hidden or flags.in_job or flags.in_building or flags.removed
        or flags.garbage_collect or owner and owner.id~=adv.id
end

local occupied_material='The matching material is forbidden, in use, or not yours.'

local function material_reason(adv,recipe,items,site_item,second)
    if second then recipe=second_component(recipe) end
    for _,item in ipairs(items) do
        if item.id~=second and (second or not site_item or site_item==item.id)
                and input_candidate(item,recipe) and unavailable_candidate(item,adv) then
            return occupied_material
        end
    end
    return needs[recipe.input]
end

function materials(adv,choice)
    local recipe = choice and get_recipe(choice.recipe)
    local choices = {}
    if not recipe or not recipe.input or not local_actor(adv) then return choices end
    local site_item
    if recipe.type and choice.pos then
        local w,h=building_size(recipe)
        local ok,reason,id=build_site(adv,choice.pos,recipe,w,h)
        if not ok then return choices,reason end
        site_item=id
    end
    local items,floor = supplies(adv,recipe.type)
    local second=recipe.pair and choice.material_id
    local component=second and second_component(recipe) or recipe
    for _,item in ipairs(items) do
        if item.id~=second and (second or not site_item or site_item==item.id) and suitable(item,component,adv)
                and (not recipe.furniture or recipe.pair or is_held(adv,item)) then
            local on_ground=floor[item.id]
            choices[#choices+1]={id=item.id,label=dfhack.df2utf(dfhack.items.getReadableDescription(item)),
                source=on_ground and 'ground' or 'inventory',pos=on_ground and offset(on_ground,0,0,0) or nil}
        end
    end
    if #choices==0 then
        for _,item in ipairs(items) do
            if recipe.furniture and not recipe.pair and suitable(item,recipe,adv) then return choices,missing_fitting end
        end
        return choices,material_reason(adv,recipe,items,site_item,second)
    end
    return choices
end

function build_catalog(adv,onsite)
    if not local_actor(adv) then return {},'Return to the local map first.' end
    local catalog = {}
    local items = supplies(adv,true)
    local has_blunt=has_construction_tool(adv)
    for _,recipe in ipairs(recipes.build) do
        if not onsite or recipe.type==B.Workshop or not recipe.furniture then
            local first=recipe.input and raw_item(items,recipe,adv)
            local second_missing=recipe.pair and first and not raw_item(items,second_component(recipe),adv,nil,first.id)
            local available=recipe.farm or first and not second_missing and (not recipe.custom or custom_id(recipe))
            local missing_tool=available and recipe.needs_blunt and not has_blunt
            local missing_held=false
            if available and recipe.furniture and not recipe.pair then
                missing_held=true
                for _,held in ipairs(held_tools(adv)) do
                    if suitable(held,recipe,adv) then missing_held=false;break end
                end
            end
            if missing_tool or missing_held then available=false end
            if available or onsite then
                local w,h = building_size(recipe)
                local reason
                if not available then
                    reason=missing_tool and missing_blunt or missing_held and missing_fitting
                        or recipe.custom and not custom_id(recipe) and 'This workshop is unavailable in this world.'
                        or needs[second_missing and recipe.second_input or recipe.input]
                end
                catalog[#catalog+1]={recipe=recipe.id,label=recipe.label,detail=recipe.detail,w=w,h=h,
                    category='build',disabled=not available,reason=reason,
                    type=recipe.type,sub=recipe.sub,custom=custom_id(recipe)}
            end
        end
    end
    return catalog,#catalog==0 and 'Carry a building material or furniture, or place it at your feet.' or nil
end

local function building_choice(adv,recipe,cursor,items)
    if recipe.custom and not custom_id(recipe) then
        return {recipe=recipe.id,reason='This workshop is unavailable in this world.'}
    end
    local w,h,cx,cy = building_size(recipe)
    local pos = offset(cursor,-cx,-cy,0)
    local _,reason
    if recipe.farm then _,reason=build_site(adv,pos,recipe,w,h)
    else _,reason=build_material(adv,pos,recipe,items) end
    return {id=('%s/%d/%d/%d'):format(recipe.id,pos.x,pos.y,pos.z),recipe=recipe.id,label=recipe.label,
        detail=recipe.detail,category='build',pos=pos,cursor=offset(cursor,0,0,0),w=w,h=h,
        remote=not build_reachable(adv,pos,w,h,recipe),reason=reason,pair=recipe.pair,second_input=recipe.second_input}
end

function build_choice(adv,recipe_id,cursor,corner)
    if not local_actor(adv) then return nil,'Return to the local map first.' end
    local recipe = get_recipe(recipe_id)
    if not recipe or not recipe.type or not cursor then return nil,'Select a valid job.' end
    if recipe.custom and not custom_id(recipe) then return nil,'This workshop is unavailable in this world.' end
    if recipe.farm and corner and corner.z~=cursor.z then
        return nil,'Choose both corners on the same level.'
    end
    local choice
    if recipe.farm and corner then
        local pos={x=math.min(corner.x,cursor.x),y=math.min(corner.y,cursor.y),z=cursor.z}
        local w,h=math.abs(corner.x-cursor.x)+1,math.abs(corner.y-cursor.y)+1
        local _,reason=build_site(adv,pos,recipe,w,h)
        choice={recipe=recipe.id,label=recipe.label,category='build',pos=pos,w=w,h=h,reason=reason,
            remote=not build_reachable(adv,pos,w,h,recipe)}
    else
        choice=building_choice(adv,recipe,cursor,supplies(adv,true))
    end
    if choice.reason then return nil,choice.reason end
    if choice.remote and (not recipe.farm or corner) then return nil,'Choose a building site beside you.' end
    return choice
end

-- Installations use a finished item in hand. Walls and floors may also
-- use available raw building material at the adventurer's feet.
function placement_choices(adv,pos)
    local result={}
    if not local_actor(adv) or not close(adv.pos,pos) then return result end
    local items=ground_items(adv.pos,1,1)
    local held=held_tools(adv)
    for _,item in ipairs(held) do items[#items+1]=item end
    for _,recipe in ipairs(recipes.build) do
        if (recipe.furniture and not recipe.pair or recipe.type==B.Construction) and
                (not same(adv.pos,pos) or own_tile(recipe)) then
            local ok,required
            for _,item in ipairs(recipe.furniture and held or items) do
                if suitable(item,recipe,adv) then
                    if not ok then
                        local w,h=building_size(recipe)
                        local why
                        ok,why,required=build_site(adv,pos,recipe,w,h)
                        if not ok then break end
                    end
                    if not required or required==item.id then
                        result[#result+1]={recipe=recipe.id,label=recipe.label,material_id=item.id,pos=pos}
                    end
                end
            end
        end
    end
    return result
end

function is_furniture(bld,item)
    for _,r in ipairs(recipes.build) do
        if r.furniture and not r.pair and r.type==bld:getType() and (r.sub<0 or r.sub==bld:getSubtype())
                and item:getType()==r.furniture then return true end
    end
    return false
end

local function compatible_shop(bld,recipe)
    if recipe.code then return reactions.matches_building(recipe,bld) end
    return bld and bld:getType()==B.Workshop and bld:getSubtype()==recipe.shop
end

local function output_subtype(recipe)
    if recipe.code then return recipe.product_subtype end
    if recipe.cart then return catalog.wooden_cart_subtype(recipe.cart) end
    return -1
end

local function target_status(adv,pos,recipe,bld,expected_tree)
    if recipe.native then
        local target,material = native_site(adv,pos,recipe)
        if not target or (expected_tree and material~=expected_tree) then
            if recipe.category=='fish' then return nil,'Choose an adjacent stretch of open water.' end
            if recipe.category=='fell' then return nil,'Select the base of a mature tree.' end
            if recipe.surface then return nil,'The stone surface cannot be worked that way.' end
            return nil,recipe.id=='dig_wall' and 'Select a natural wall.' or 'This tile cannot be worked that way.'
        end
        if (recipe.tool or recipe.surface) and not work_tool(adv,recipe) then
            if recipe.surface then return nil,'Hold a small knife to continue.' end
            return nil,recipe.category=='fell' and 'Wield an axe to continue.' or 'Wield a pick to continue.'
        end
        return true
    end
    if not compatible_shop(bld,recipe) or dfhack.buildings.findAtTile(pos)~=bld then
        return nil,'The workshop is no longer here.'
    end
    if not output_subtype(recipe) then return nil,'The cart recipe is unavailable in this world.' end
    if bld:getBuildStage()~=bld:getMaxBuildStage() or dfhack.buildings.markedForRemoval(bld) then
        return nil,'Finish the workshop before starting work.'
    end
    if #bld.jobs>0 then return nil,'The workshop is busy.' end
    return true
end

local function choice_for(adv,pos,recipe,bld,materials)
    local _,reason = target_status(adv,pos,recipe,bld)
    if not reason and recipe.input and not raw_item(materials,recipe,adv) then reason=needs[recipe.input] end
    if not reason and recipe.tool_slot and not reaction_tool(adv,recipe,nil,materials) then reason='Bring an edged tool.' end
    local species,tree,excavation,original,surface
    if recipe.category=='fell' then
        local raw,material = native_site(adv,pos,recipe)
        if raw then species,tree=dfhack.df2utf(raw.name),material end
    elseif recipe.category=='dig' then
        excavation,original=native_site(adv,pos,recipe)
    elseif recipe.surface then
        surface=native_site(adv,pos,recipe)
    end
    return {id=('%s/%d/%d/%d'):format(recipe.id,pos.x,pos.y,pos.z),label=recipe.label,detail=recipe.detail,species=species,
        recipe=recipe.id,category=recipe.category,pos=offset(pos,0,0,0),cursor=offset(pos,0,0,0),w=1,h=1,
        building=bld and bld.id,tree=tree,excavation=excavation,original=original,surface=surface,
        reason=reason,product=recipe.product,shop=recipe.shop,tool_skill=recipe.tool,engraving=recipe.engraving,
        material_kind=recipe.input,reaction_tool=recipe.tool_slot~=nil,card_label=recipe.code and recipe.label or nil}
end

function fishing_choice(adv,pos)
    if not local_actor(adv) then return nil,'Choose an adjacent stretch of open water.' end
    local choice=choice_for(adv,pos,by_id.fish)
    if choice.reason then return nil,choice.reason end
    return choice
end

function surface_choices(adv,pos)
    local choices={}
    if not local_actor(adv) or not hands_and_safety(adv) or not close(adv.pos,pos) or
            not work_tool(adv,recipes.surface[1]) then return choices end
    for _,recipe in ipairs(recipes.surface) do
        if surface_site(adv,pos,recipe) then choices[#choices+1]=choice_for(adv,pos,recipe) end
    end
    return choices
end

function dig_choices(adv,pos)
    local choices={}
    if not local_actor(adv) or not hands_and_safety(adv) or not equipped_tool(adv,S.MINING) then return choices end
    if not tile(pos) then return choices end
    -- The rock directly below a usable down stair can still be unrevealed.
    -- Offer the reachable stair continuation from the visible stair itself.
    local from_stair=same(adv.pos,pos)
    local target=from_stair and offset(pos,0,0,-1) or pos
    for _,recipe in ipairs(recipes.dig) do
        if (not from_stair or stair_below(adv,target,recipe)) and work_reachable(adv,target,recipe) and
                native_site(adv,target,recipe) then
            local c=choice_for(adv,target,recipe)
            if from_stair then
                c.label=recipe.result=='STAIR_UP' and 'Carve up stairs below' or 'Carve up/down stairs below'
            end
            choices[#choices+1]=c
        end
    end
    return choices
end

function options(adv,category,target)
    if not local_actor(adv) then return {},'Return to the local map first.' end
    if not recipes[category] then return {},'Select a work category.' end
    if target and category~='build' and not close(adv.pos,target) then return {},'Select a tile on or next to your position.' end
    local positions, choices, seen = {},{},{}
    if target then positions[1]=target else
        local range=category=='build' and 2 or 1
        for dy=-range,range do
            for dx=-range,range do positions[#positions+1]=offset(adv.pos,dx,dy,0) end
        end
    end
    local materials = (category=='build' or category=='work') and supplies(adv,category=='build')
    local available_recipes=recipe_list(category)
    for _,pos in ipairs(positions) do
        if tile(pos) then
            local bld = category=='work' and dfhack.buildings.findAtTile(pos) or nil
            for _,recipe in ipairs(available_recipes) do
                local duplicate = bld and seen[bld.id..'/'..recipe.id]
                if recipe.type then
                    local choice=building_choice(adv,recipe,pos,materials)
                    if target or not choice.reason and not choice.remote then choices[#choices+1]=choice end
                elseif not duplicate and (recipe.native and native_site(adv,pos,recipe) or
                        recipe.shop and compatible_shop(bld,recipe) and output_subtype(recipe)) then
                    choices[#choices+1] = choice_for(adv,pos,recipe,bld,materials)
                    if bld then seen[bld.id..'/'..recipe.id]=true end
                end
            end
        end
    end
    return choices,#choices==0 and no_options[category] or nil
end

local function action_view(adv)
    if df.global.window_z~=adv.pos.z then return end
    local dims = dfhack.gui.getDwarfmodeViewDims()
    local map_w,map_h = dfhack.maps.getTileSize()
    local x,y = df.global.window_x,df.global.window_y
    local x1,x2 = math.max(0,x+dims.map_x1),math.min(map_w-1,x+dims.map_x2)
    local y1,y2 = math.max(0,y+dims.map_y1),math.min(map_h-1,y+dims.map_y2)
    if x1<=x2 and y1<=y2 then return {x=x1,y=y1,z=adv.pos.z},x2-x1+1,y2-y1+1 end
end

local function select_visible(adv,pos)
    local origin,w,h = action_view(adv)
    return origin and in_rectangle(pos,origin,w,h) and tile(pos)~=nil
end

local function matching_workshops(origin,w,h)
    local shops,other={},df.global.world.buildings.other
    local function collect(bld)
        if bld.z~=origin.z or bld:getBuildStage()~=bld:getMaxBuildStage() or #bld.jobs>0 or
                dfhack.buildings.markedForRemoval(bld) then return end
        local x1,x2 = math.max(origin.x,bld.x1),math.min(origin.x+w-1,bld.x2)
        local y1,y2 = math.max(origin.y,bld.y1),math.min(origin.y+h-1,bld.y2)
        for x=x1,x2 do
            for y=y1,y2 do
                local pos={x=x,y=y,z=bld.z}
                if tile(pos) and dfhack.buildings.findAtTile(pos)==bld then
                    shops[#shops+1]=bld
                    return
                end
            end
        end
    end
    for _,bld in ipairs(other.WORKSHOP_ANY) do collect(bld) end
    for _,bld in ipairs(other.FURNACE_ANY or {}) do collect(bld) end
    return shops
end

function craft_worksites(adv,worker)
    if not local_actor(adv) or not local_actor(worker) then return {} end
    local shops=matching_workshops(offset(worker.pos,-12,-12,0),25,25)
    local result={}
    for _,shop in ipairs(shops) do
        local center={x=shop.centerx,y=shop.centery,z=shop.z}
        if dfhack.maps.isTileVisible(center) and dfhack.maps.canWalkBetween(worker.pos,center) then
            result[#result+1]=shop
        end
    end
    table.sort(result,function(a,b)
        local da=math.abs(a.centerx-worker.pos.x)+math.abs(a.centery-worker.pos.y)
        local db=math.abs(b.centerx-worker.pos.x)+math.abs(b.centery-worker.pos.y)
        return da==db and a.id<b.id or da<db
    end)
    return result
end

function craft_location(pos) return global_pos(pos) end
function craft_local_position(pos) return local_pos(pos) end

function craft_surface(worker,pos,wants_engraving)
    if not local_actor(worker) then return end
    for _,recipe in ipairs(recipes.surface) do
        if (recipe.engraving==true)==wants_engraving then
            if pos then
                if work_reachable(worker,pos,recipe) and surface_site(worker,pos,recipe) then
                    return choice_for(worker,pos,recipe)
                end
            else
                for y=worker.pos.y-1,worker.pos.y+1 do
                    for x=worker.pos.x-1,worker.pos.x+1 do
                        local target={x=x,y=y,z=worker.pos.z}
                        if surface_site(worker,target,recipe) and dfhack.maps.isTileVisible(target) then
                            return choice_for(worker,target,recipe)
                        end
                    end
                end
            end
        end
    end
end

function craft_engraving(pos)
    local here=local_pos(pos)
    if not tile(here) or not dfhack.maps.isTileVisible(here) then return end
    return engraving_at(here)
end

local function has_workshop(shops,recipe)
    for _,bld in ipairs(shops) do
        if compatible_shop(bld,recipe) then return true end
    end
end

local function visible_native_target(adv,recipe,origin,w,h)
    local pos = {x=origin.x,y=origin.y,z=origin.z}
    for y=origin.y,origin.y+h-1 do
        pos.y=y
        for x=origin.x,origin.x+w-1 do
            pos.x=x
            if native_site(adv,pos,recipe) then return true end
        end
    end
    return false
end

function action_catalog(adv,category)
    if category=='build' then return build_catalog(adv) end
    if not local_actor(adv) then return {},'Return to the local map first.' end
    if not recipes[category] then return {},'Select a work category.' end
    local ok,reason = hands_and_safety(adv)
    if not ok then return {},reason end
    local items = {}
    local origin,w,h = action_view(adv)
    if not origin then return items,'Choose a visible worksite on your current level.' end
    local workshop_materials = category=='work' and supplies(adv)
    local shops = category=='work' and matching_workshops(origin,w,h)
    local why
    for _,recipe in ipairs(recipe_list(category)) do
        local available
        if recipe.native and (recipe.category~='dig' or recipe.id=='dig_wall') then
            if not equipped_tool(adv,recipe.tool) then
                why=category=='fell' and 'Wield an axe to continue.' or 'Wield a pick to continue.'
            else
                available=visible_native_target(adv,recipe,origin,w,h)
            end
        elseif shops and has_workshop(shops,recipe) and output_subtype(recipe) then
            available=raw_item(workshop_materials,recipe,adv)~=nil
            if not available and not why then why=needs[recipe.input] end
            if available and recipe.tool_slot and not reaction_tool(adv,recipe,nil,workshop_materials) then
                available=false
                why='Bring an edged tool.'
            end
        end
        if available then
            items[#items+1]={recipe=recipe.id,label=recipe.label,detail=recipe.detail,w=1,h=1,category=category,
                product=recipe.product,product_code=recipe.cart and recipe.cart.code,
                shop=recipe.shop,tool_skill=recipe.tool,material_kind=recipe.input,
                card_label=recipe.code and recipe.label or nil}
        end
    end
    return items,#items==0 and (why or no_options[category]) or nil
end

function action_choice(adv,category,recipe_id,pos)
    if category=='build' then return build_choice(adv,recipe_id,pos) end
    if not local_actor(adv) then return nil,'Return to the local map first.' end
    local recipe = get_recipe(recipe_id)
    if not recipe or recipe.category~=category or not pos then return nil,'Select a valid job.' end
    if not select_visible(adv,pos) then return nil,'Choose a visible worksite on your current level.' end
    local bld = recipe.shop and dfhack.buildings.findAtTile(pos)
    if recipe.shop and not compatible_shop(bld,recipe) then return nil,'Choose a visible workshop for this job.' end
    local choice=choice_for(adv,pos,recipe,bld,recipe.input and supplies(adv))
    if choice.reason then return nil,choice.reason end
    choice.remote=recipe.code and dfhack.buildings.findAtTile(adv.pos)~=bld or not close(adv.pos,pos)
    return choice
end

local function matches_native(job,native)
    local recipe = job.builtin or get_recipe(job.recipe)
    if not native or native.id~=job.native_id or not recipe or not same(native.pos,local_pos(job.target)) then return end
    if job.builtin and native.job_type==recipe.button.jobtype and dfhack.job.getHolder(native)==df.building.find(job.building) then return native end
    if recipe.code and native.job_type==df.job_type.CustomReaction and native.reaction_name==recipe.code then return native end
    if recipe.native and native.job_type==df.job_type[recipe.native] then return native end
end

local function current_native(job,adv)
    return matches_native(job,adv and adv.job.current_job)
end

local function builtins()
    return reqscript('internal/resident-contracts/workshop_builtins')
end

local function handoffs()
    return reqscript('internal/resident-contracts/workshop_handoff')
end

local function archive_craft(book,job)
    job=job or book.fort_job
    local proof=job and job.craft_proof
    if not proof or proof.archived then return end
    book.craft_recent=book.craft_recent or {}
    table.insert(book.craft_recent,proof)
    if #book.craft_recent>16 then table.remove(book.craft_recent,1) end
    proof.archived=true
end

local function builtin_station(adv,building,recipe)
    if not local_actor(adv) or not building or dfhack.buildings.findAtTile(adv.pos)~=building then
        return nil,'Enter the marked workshop with your selected inputs.'
    end
    if not builtins().matches_building(recipe,building) then return nil,'The workshop is no longer here.' end
    if building:getBuildStage()~=building:getMaxBuildStage() or dfhack.buildings.markedForRemoval(building) then
        return nil,'Finish the workshop before starting work.'
    end
    return true
end

function builtin_materials(adv,building,recipe,selections)
    local ok,reason=builtin_station(adv,building,recipe)
    if not ok then return {reason=reason} end
    if #building.jobs>0 then return {reason='The workshop is busy.'} end
    local materials=supplies(adv)
    local success,plan=pcall(builtins().plan,adv,building,recipe,materials,selections)
    if not success then
        dfhack.printerr(plan)
        return {reason='The native workshop job is unavailable.'}
    end
    return plan
end

function craft_inputs(worker,building,recipe)
    local picked={}
    local plan=builtin_materials(worker,building,recipe,picked)
    while not plan.complete and not plan.reason and plan.options and #plan.options>0 do
        picked[#picked+1]={slot=plan.slot,id=plan.options[1].id}
        plan=builtin_materials(worker,building,recipe,picked)
    end
    if plan.complete then return picked end
    return nil,plan.reason or workshop_material_reason
end

function native_workshop_filter(adv,building)
    local items,available=supplies(adv,false,building),{}
    return function(button)
        local builtin=builtins()
        local recipe=builtin.button_recipe(button,building)
        if not recipe then return false end
        if available[recipe.id]==nil then available[recipe.id]=builtin.available(adv,building,recipe,items) end
        return available[recipe.id]
    end
end

function native_workshop_material_signature(adv,building)
    local entries,seen={},{}
    local function visit(item)
        if seen[item.id] then return end
        seen[item.id]=true
        local owner=dfhack.items.getOwner(item)
        local parent=dfhack.items.getContainer(item)
        entries[#entries+1]=table.concat({item.id,item:getType(),item:getSubtype(),item:getActualMaterial(),
            item:getActualMaterialIndex(),item:getStackSize(),item:getTotalDimension(),item.flags.whole,
            #item.specific_refs,owner and owner.id or -1,parent and parent.id or -1,item.pos.x,item.pos.y,item.pos.z},'/')
        for _,child in ipairs(dfhack.items.getContainedItems(item)) do visit(child) end
    end
    for _,item in ipairs(supplies(adv,false,building)) do visit(item) end
    table.sort(entries)
    entries[#entries+1]=table.concat({adv.id,adv.pos.x,adv.pos.y,adv.pos.z},'/')
    return table.concat(entries,';')
end

function prepare_native_workshop(adv,building,native,label)
    local handle,reason=handoffs().prepare(adv,building,native)
    if not handle then return nil,reason end
    local builtin=builtins()
    local ok,recipe,requirements=pcall(function()
        local choice=builtin.native_recipe(native,building,label)
        return choice,choice and builtin.native_requirements(native,nil,choice)
    end)
    if not ok or not recipe then
        if not ok then dfhack.printerr(recipe) end
        handoffs().cancel(handle)
        return nil,'The native workshop job is unavailable.'
    end
    if recipe.rules_issue then handoffs().cancel(handle);return nil,recipe.rules_issue end
    ok,reason=builtin_station(adv,building,recipe)
    if not ok then handoffs().cancel(handle);return nil,reason end
    handle.recipe,handle.label=recipe,recipe.label
    handle.requirements=requirements
    return handle
end

local function workshop_party()
    local party=df.global.adventure.interactions
    return {party.party_core_members,party.party_extra_members}
end

local function workshop_party_contains(hf)
    for _,group in ipairs(workshop_party()) do
        for _,id in ipairs(group) do if id==hf then return true end end
    end
    return false
end

function workshop_workers(adv)
    local workers,seen={},{}
    for _,group in ipairs(workshop_party()) do
        for _,id in ipairs(group) do
            if id~=adv.hist_figure_id and not seen[id] then
                seen[id]=true
                local hf=df.historical_figure.find(id)
                local unit=hf and df.unit.find(hf.unit_id)
                if unit and local_actor(unit) and dfhack.units.isActive(unit) and not dfhack.units.isDead(unit)
                        and unit.relationship_ids.PetOwner<0 and unit.status2.limbs_grasp_count>0 then
                    workers[#workers+1]=unit
                end
            end
        end
    end
    return workers
end

function workshop_worker(adv,id)
    for _,unit in ipairs(workshop_workers(adv)) do if unit.id==id then return unit end end
end

function native_workshop_materials(adv,handle,selections,materials_only)
    local native,building=handoffs().selection(adv,handle)
    if not native then return {reason='The native workshop job is unavailable.'} end
    local ok,reason=builtin_station(adv,building,handle.recipe)
    if not ok then return {reason=reason} end
    local items,ground=supplies(adv,false,building)
    local builtin=builtins()
    if materials_only then
        local picked={}
        for _,choice in ipairs(selections) do
            if not builtin.is_workshop_tool(native,choice.slot) then picked[#picked+1]=choice end
        end
        selections=picked
    end
    local success,plan=pcall(builtin.native_plan,native,adv,items,selections,false,handle.recipe,materials_only)
    if success then
        plan.ground=ground
        return plan
    end
    dfhack.printerr(plan)
    return {reason='The native workshop job is unavailable.'}
end

function cancel_native_workshop(handle)
    return handoffs().cancel(handle)
end

function cancel_pending_native_workshops(owner)
    handoffs().cancel_pending(owner)
end

function workshop_artwork_available(spec)
    return builtins().artwork_available(spec)
end

local function selected_inputs(selections)
    local picked={}
    for _,item in ipairs(selections) do picked[#picked+1]={id=item.id,slot=item.slot} end
    return picked
end

local function workshop_effort(actor,recipe,skill)
    return skill and math.max(16,recipe.effort-dfhack.units.getEffectiveSkill(actor,skill)*2) or recipe.effort
end

local function builtin_record(adv,building,recipe,selections)
    local pos=global_pos(adv.pos)
    local effort=workshop_effort(adv,recipe,recipe.skill)
    return {owner=adv.hist_figure_id,recipe=recipe.id,builtin=recipe,label=recipe.label,inputs=selected_inputs(selections),
        building=building,target=pos,anchor=pos,total=effort,remaining=effort,state='active',w=1,h=1}
end

local function assign_job_id(book,job)
    if not job or job.id then return job and job.id end
    local seq=(book.fort_job_seq or 0)+1
    book.fort_job_seq=seq
    job.id=seq
    return seq
end

local function material_name(item)
    local info=item and dfhack.matinfo.decode(item)
    if info and info.toString then return dfhack.df2utf(info:toString()) end
end

local function built_name(recipe)
    return (recipe.label:gsub('^Build ',''):gsub('^Place ',''))
end

local function literal_message(text)
    return (text:gsub('%%','%%%%'))
end

function describe_progress(job)
    local recipe=job.builtin or get_recipe(job.recipe)
    local nearly=(job.remaining or 0)*3<=(job.total or 0)
    if recipe and recipe.type then
        if recipe.farm then
            return nearly and 'The earth is nearly ready for seed.' or 'You turn over the earth for the field.'
        end
        local line=nearly and 'The %s is nearly done.' or 'You work on the %s.'
        return line:format(built_name(recipe))
    end
    if recipe and recipe.category=='fell' then
        local line=nearly and 'The %s creaks. It will fall soon.' or 'Your axe bites deeper into the %s.'
        return line:format(job.tree_species or 'tree')
    end
    if recipe and recipe.category=='dig' then
        return nearly and 'The ground is about to give way.' or 'Your pick breaks more of the ground.'
    end
    if recipe and recipe.category=='fish' then return 'You watch the water.' end
    return nearly and 'Your work is nearly done.' or 'You carry on with your work.'
end

function adopt_native_workshop(book,adv,handle,selections)
    if hands.cart_recorded(book) then return nil,'Let go of the cart first.' end
    if book.companion_workshop and book.companion_workshop.building==handle.building then return nil,'The workshop is busy.' end
    local old=book.fort_job
    if old and (old.state=='active' or old.state=='blocked') then return nil,'Finish or cancel your current job first.' end
    local plan=native_workshop_materials(adv,handle,selections)
    if not plan.complete then return nil,plan.reason or 'Choose the original workshop materials again.' end
    local ok,reason=hands_and_safety(adv)
    if not ok then return nil,reason end
    if adv.job.current_job then return nil,'You are already doing another job.' end
    local job=builtin_record(adv,handle.building,handle.recipe,selections)
    job.art_spec=handle.art_spec
    job.handoff=handoffs().confirm(handle)
    if not job.handoff then return nil,'The native workshop job is unavailable.' end
    archive_craft(book)
    assign_job_id(book,job)
    book.fort_job=job
    return job
end

function prepare_companion_workshop(book,adv,handle,selections)
    if book.companion_workshop then return nil,'Finish or cancel the current companion job first.' end
    if hands.cart_recorded(book) then return nil,'Let go of the cart first.' end
    local old=book.fort_job
    if old and old.building==handle.building and (old.state=='active' or old.state=='blocked') then return nil,'The workshop is busy.' end
    local native=handoffs().selection(adv,handle)
    if not native then return nil,'The native workshop job is unavailable.' end
    local plan=native_workshop_materials(adv,handle,selections,true)
    if not plan.complete then return nil,plan.reason or 'Choose the original workshop materials again.' end
    local picks={}
    for _,choice in ipairs(selections) do
        if not builtins().is_workshop_tool(native,choice.slot) then picks[#picks+1]=choice end
    end
    local job=builtin_record(adv,handle.building,handle.recipe,picks)
    job.art_spec=handle.art_spec
    job.state='pending'
    job.handoff=handoffs().confirm(handle)
    if not job.handoff then return nil,'The native workshop job is unavailable.' end
    book.companion_workshop=job
    return job
end

function begin_builtin(book,adv,building,choice,selections)
    if hands.cart_recorded(book) then return nil,'Let go of the cart first.' end
    local old=book.fort_job
    if old and (old.state=='active' or old.state=='blocked') then return nil,'Finish or cancel your current job first.' end
    local ok,reason=builtin_station(adv,building,choice)
    if not ok then return nil,reason end
    ok,reason=hands_and_safety(adv)
    if not ok then return nil,reason end
    if adv.job.current_job then return nil,'You are already doing another job.' end
    local recipe=builtins().get(adv,building,choice.id)
    if not recipe then return nil,'The native workshop job is unavailable.' end
    local plan=builtin_materials(adv,building,recipe,selections)
    if not plan.complete then return nil,plan.reason or 'Choose the original workshop materials again.' end
    local job=builtin_record(adv,building.id,recipe,selections)
    archive_craft(book)
    assign_job_id(book,job)
    book.fort_job=job
    return job
end

local function build_skill(recipe,raw)
    if recipe.skill then return recipe.skill end
    if recipe.furniture then return end
    return dfhack.matinfo.decode(raw).material.flags.WOOD and S.CARPENTRY or S.MASONRY
end

local queue_reason = 'Walk beside the marked building site with your selected material.'
local nearby_material_reason = 'Bring the original material in your inventory or place it on the ground within reach.'
local workshop_material_reason = 'Return the selected materials to this workshop or your inventory.'

local function approach_reason(recipe)
    if recipe.category=='fish' then return 'Return to the water to keep fishing.' end
    if recipe.farm then return 'Walk to the marked farm plot.' end
    if recipe.type then return queue_reason end
    if recipe.tool or recipe.surface then return 'Walk beside the marked worksite and wield your selected tool.' end
    if recipe.code then return 'Enter the marked workshop with your selected inputs.' end
    return 'Walk beside the marked workshop with your selected material.'
end

local function construction_at(job,recipe,pos)
    local bld = job.structure and df.building.find(job.structure)
    if bld and bld:getType()==recipe.type and (recipe.sub<0 or bld:getSubtype()==recipe.sub) and
            (not recipe.custom or bld:getCustomType()==custom_id(recipe)) and
            bld.x1==pos.x and bld.y1==pos.y and bld.z==pos.z and
            bld.x2==pos.x+job.w-1 and bld.y2==pos.y+job.h-1 and bld:getBuildStage()<bld:getMaxBuildStage() then
        return bld
    end
end

local function valid_job(job,adv,book,resuming)
    if hands.cart_recorded(book) then return nil,'Let go of the cart first.' end
    if not local_actor(adv) or adv.hist_figure_id~=job.owner then return nil,'Return to the local map first.' end
    -- job.anchor is a saved reference only. Build reachability and target
    -- status decide whether the current standing tile may continue the job.
    local ok,reason = hands_and_safety(adv)
    if not ok then return nil,reason end
    if adv.job.current_job and not current_native(job,adv) then return nil,'You are already doing another job.' end
    if job.builtin then
        local bld=df.building.find(job.building)
        ok,reason=builtin_station(adv,bld,job.builtin)
        if not ok then return nil,reason end
        if current_native(job,adv) then
            local attachment=job.builtin_attachment
            local checking_tools=attachment and ((attachment.tools and #attachment.tools>0)
                or (attachment.held_tools and #attachment.held_tools>0))
            if checking_tools and not builtins().tools_available(adv,supplies(adv),attachment) then
                return nil,job.builtin.held_tools and 'Wield or hold the selected workshop tool to continue.'
                    or 'Return the selected workshop tool to the work area.'
            end
            return true
        end
        local native
        if job.handoff then
            native=handoffs().resolve(job.handoff)
            if not native or not native.flags.suspend or dfhack.job.getWorker(native) then
                return nil,'The native workshop job is unavailable.'
            end
        elseif #bld.jobs>0 then return nil,'The workshop is busy.' end
        local materials=supplies(adv)
        if resuming and job.builtin.rules then
            local builtin=builtins()
            local success,plan
            if native then success,plan=pcall(builtin.native_plan,native,adv,materials,job.inputs,false,job.builtin)
            else success,plan=pcall(builtin.plan,adv,bld,job.builtin,materials,job.inputs) end
            if not success then dfhack.printerr(plan);return nil,'The native workshop job is unavailable.' end
            if not plan.complete then return nil,plan.reason or workshop_material_reason end
            return true
        end
        local available={}
        for _,item in ipairs(materials) do available[item.id]=true end
        for _,input in ipairs(job.inputs) do
            if not available[input.id] then return nil,workshop_material_reason end
        end
        return true
    end
    local recipe = get_recipe(job.recipe)
    if not recipe then return nil,'This job is no longer available.' end
    local pos = local_pos(job.target)
    if recipe.type then
        if recipe.custom and not custom_id(recipe) then return nil,'This workshop is unavailable in this world.' end
        local w,h
        if recipe.farm then w,h=job.w or 1,job.h or 1
        else w,h=building_size(recipe) end
        if not build_reachable(adv,pos,w,h,recipe) then return nil,approach_reason(recipe) end
        if recipe.farm then
            if job.structure then return farm().validate_unfinished(job,adv,pos) end
            return build_site(adv,pos,recipe,w,h)
        end
        if job.structure then
            if recipe.needs_blunt and not has_construction_tool(adv) then return nil,missing_blunt end
            local bld=construction_at(job,recipe,pos)
            if not bld or dfhack.buildings.markedForRemoval(bld) or #bld.jobs>0 then
                return nil,'The unfinished building is no longer available.'
            end
            local component=bld.contained_items[0]
            local intact=component and component.item and component.item.id==job.build_item
            if recipe.pair then
                local first,second=false,false
                for _,entry in ipairs(bld.contained_items) do
                    first=first or entry.item and entry.item.id==job.build_item
                    second=second or entry.item and entry.item.id==job.second_material
                end
                intact=first and second
            end
            if not intact then
                return nil,'The construction material is no longer in place.'
            end
            return build_site(adv,pos,recipe,w,h,bld)
        end
        local missing = 'Carry the selected building material or place it at your feet.'
        if not job.material then return nil,missing end
        local raw,why = build_material(adv,pos,recipe,supplies(adv,true),job.material,job.second_material)
        if not raw then
            return nil,why=='The selected material is no longer available.' and missing or why
        end
        return true
    end
    if not work_reachable(adv,pos,recipe) then return nil,approach_reason(recipe) end
    if recipe.category=='dig' then
        local identity=native_site(adv,pos,recipe)
        if not identity then return nil,'The excavation tile has changed.' end
        local previous=job.excavation
        if previous and previous~=identity then
            local legacy=previous:match('^[^/]+/[^/]+$') or
                previous:match('^[^/]+/[^/]+/[^/]+$') and identity:sub(#previous+1):match('^/layer:%d+$')
            if not legacy or identity:sub(1,#previous+1)~=previous..'/' then
                return nil,'The excavation tile has changed.'
            end
        end
        job.excavation=identity
    elseif recipe.surface then
        local identity=surface_site(adv,pos,recipe)
        if not identity or identity~=job.surface then return nil,'The stone surface has changed.' end
    elseif job.native_id and recipe.native and not native_site(adv,pos,recipe) then
        return true
    end
    if (recipe.tool or recipe.surface) and job.tool and not work_tool(adv,recipe,job.tool) then
        return nil,'Equip the selected tool to continue.'
    end
    local bld = job.building and df.building.find(job.building)
    if recipe.code then
        if bld~=dfhack.buildings.findAtTile(adv.pos) then return nil,approach_reason(recipe) end
        if current_native(job,adv) then return true end
        if recipe.tool_slot and not reaction_tool(adv,recipe,job.tool) then
            return nil,'Bring the selected edged tool.'
        end
    end
    ok,reason = target_status(adv,pos,recipe,bld,job.tree)
    if not ok then return nil,reason end
    if recipe.input and (not job.material or not raw_item(supplies(adv),recipe,adv,job.material)) then
        return nil,bld and dfhack.buildings.findAtTile(adv.pos)==bld and workshop_material_reason or nearby_material_reason
    end
    return true
end

function begin(book,adv,choice)
    if hands.cart_recorded(book) then return nil,'Let go of the cart first.' end
    if not local_actor(adv) then return nil,'Return to the local map first.' end
    local recipe = choice and get_recipe(choice.recipe)
    if not recipe or not choice.pos then return nil,'Select a valid job.' end
    local old=book.fort_job
    if old and (old.state=='active' or old.state=='blocked') then
        if (recipe.category=='dig' or recipe.category=='fell') and old.recipe==recipe.id
                and same(old.target,global_pos(choice.pos)) then
            if choice.tool_id and old.tool and old.tool~=choice.tool_id then
                return nil,'Equip the selected tool to continue.'
            end
            return resume(book,adv)
        end
        return nil,'Finish or cancel your current job first.'
    end
    local items=recipe.input and supplies(adv,recipe.type)
    local chosen,raw,reason,tool,workshop
    if recipe.farm then
        local ok,why=build_site(adv,choice.pos,recipe,choice.w or 1,choice.h or 1)
        if not ok then return nil,why end
        chosen=choice
    elseif recipe.type then
        if recipe.pair and not (choice.material_id and choice.second_material) then
            return nil,needs[choice.material_id and recipe.second_input or recipe.input]
        end
        raw,reason=build_material(adv,choice.pos,recipe,items,choice.material_id,choice.second_material)
        if not raw then return nil,reason end
        chosen=choice
    else
        if not work_reachable(adv,choice.pos,recipe) and not select_visible(adv,choice.pos) then
            return nil,'Choose a visible worksite on your current level.'
        end
        local bld = recipe.shop and dfhack.buildings.findAtTile(choice.pos)
        if recipe.shop and (not bld or bld.id~=choice.building) then return nil,'The workshop is no longer here.' end
        workshop=bld
        chosen=choice_for(adv,choice.pos,recipe,bld,items)
        if recipe.tool or recipe.surface then
            tool = work_tool(adv,recipe,choice.tool_id)
            if not tool and choice.tool_id then return nil,'Equip the selected tool to continue.' end
        end
        if recipe.category=='fell' and choice.tree and choice.tree~=chosen.tree then
            return nil,'The selected tree is no longer here.'
        end
        if recipe.category=='dig' and choice.excavation and choice.excavation~=chosen.excavation then
            return nil,'The excavation tile has changed.'
        end
        if recipe.surface and choice.surface~=chosen.surface then return nil,'The stone surface has changed.' end
        if chosen.reason and (not choice.material_id or chosen.reason~=needs[recipe.input]) then return nil,chosen.reason end
        raw = recipe.input and raw_item(items,recipe,adv,choice.material_id)
        if recipe.input and not raw then return nil,'The selected material is no longer available.' end
        if recipe.tool_slot then
            tool=choice.tool_id and reaction_tool(adv,recipe,choice.tool_id,items)
            if not tool or tool==raw then return nil,'Bring the selected edged tool.' end
        end
    end
    local skill = recipe.skill or (recipe.type and raw and build_skill(recipe,raw))
    local rating = skill and dfhack.units.getEffectiveSkill(adv,skill) or 0
    local remote,w,h = false
    if recipe.type then
        if recipe.farm then w,h=choice.w or 1,choice.h or 1
        else w,h=building_size(recipe) end
        remote=not build_reachable(adv,chosen.pos,w,h,recipe)
        if remote then return nil,'Choose a building site beside you.' end
    else
        w,h=1,1
        remote=not work_reachable(adv,chosen.pos,recipe) or recipe.code and dfhack.buildings.findAtTile(adv.pos)~=workshop
    end
    local effort=math.max(16,recipe.effort-rating*2)
    if recipe.farm then effort=effort+4*(w*h-1) end
    local job = {owner=adv.hist_figure_id,recipe=recipe.id,label=recipe.type and recipe.label or chosen.label,
        target=global_pos(chosen.pos),building=chosen.building,material=raw and raw.id,tree=chosen.tree,
        tree_species=chosen.species,tool=tool and tool.id,build_material_name=recipe.type and material_name(raw),
        total=effort,remaining=effort,state='active',w=w,h=h,second_material=choice.second_material,
        excavation=chosen.excavation,original=chosen.original,surface=chosen.surface}
    if recipe.engraving and choice.art_spec then
        local spec=choice.art_spec
        job.art_spec={type=spec.type,id=spec.id,subid=spec.subid}
    end
    if remote then
        job.state,job.reason='blocked',approach_reason(recipe)
        assign_job_id(book,job)
        archive_craft(book)
        book.fort_job=job
        feedback.show('Worksite marked.')
        return job
    end
    job.anchor=global_pos(adv.pos)
    local ok,reason = valid_job(job,adv,book)
    if not ok then return nil,reason end
    assign_job_id(book,job)
    archive_craft(book)
    book.fort_job=job
    return job
end

function is_building(job)
    local recipe=job and get_recipe(job.recipe)
    return recipe and recipe.type~=nil
end

function begin_felling(book,adv,tree,tool_id)
    local choice=choice_for(adv,tree.pos,by_id.fell_tree)
    choice.tool_id=tool_id
    return begin(book,adv,choice)
end

function check(book,adv)
    local job = book and book.fort_job
    if not job or job.state~='active' then return false,job and job.reason end
    return valid_job(job,adv,book)
end

local function remove_native(job,adv,keep_handoff,completed)
    if job.handoff then
        local record=job.handoff
        local had_job=handoffs().resolve(record)~=nil
        if keep_handoff and not had_job and job.builtin_yield and not local_actor(adv) then return false end
        local cleanup=keep_handoff and handoffs().park or handoffs().remove
        if not cleanup(record) then return false end
        local id=record.worker or record.unit
        local worker=adv and adv.id==id and adv or df.unit.find(id)
        if worker and job.action then
            for i=#worker.actions-1,0,-1 do
                local action=worker.actions[i]
                if action.id==job.action and action.type==df.unit_action_type.Job then worker.actions:erase(i) end
            end
        end
        if job.builtin_attachment then
            builtins().release_attachment(keep_handoff and handoffs().resolve(record),job.builtin_attachment)
            job.builtin_attachment=nil
        end
        if had_job and not completed then builtins().restore_splits(job.builtin_splits) end
        if job.builtin_yield then reqscript('internal/resident-contracts/workshop_yield').clear(job) end
        if not keep_handoff then job.handoff=nil end
        job.native_id,job.action,job.finishing,job.builtin_first,job.builtin_splits=nil,nil,nil,nil,nil
        return true
    end
    if not job.native_id or not local_actor(adv) or adv.hist_figure_id~=job.owner then return end
    local native = current_native(job,adv)
    if not native and dfhack.job.listNewlyCreated then
        local _, linked=dfhack.job.listNewlyCreated(job.native_id)
        for _,candidate in ipairs(linked or {}) do
            if candidate.id>job.native_id then break end
            if candidate.flags.special and matches_native(job,candidate) then
                local worker=dfhack.job.getWorker(candidate)
                if not worker or worker.id==adv.id then native=candidate end
            end
        end
    end
    for i=#adv.actions-1,0,-1 do
        local action = adv.actions[i]
        if action.id==job.action and action.type==df.unit_action_type.Job then adv.actions:erase(i) end
    end
    if native then
        if adv.job.current_job==native then adv.job.current_job=nil end
        dfhack.job.removeJob(native)
        if not completed and job.builtin_splits then builtins().restore_splits(job.builtin_splits) end
    end
    if job.builtin_attachment then
        builtins().release_attachment(nil,job.builtin_attachment)
        job.builtin_attachment=nil
    end
    if job.builtin_yield then reqscript('internal/resident-contracts/workshop_yield').clear(job) end
    job.builtin_splits=nil
    job.native_id,job.action,job.finishing,job.harvest,job.reaction_input,job.builtin_first = nil,nil,nil,nil,nil,nil
    job.native_timer,job.fish_first_item=nil,nil
end

local function finish(job)
    job.state,job.reason,job.remaining = 'completed',nil,0
    if not job.completion_text then
        local label=job.label or ''
        local made=label:match('^Make (.+)$') or label:match('^Construct (.+)$')
        local smooth=label:match('^Smooth (.+)$')
        local engraving=label:match('^Engrave (.+)$')
        if made then job.completion_text=literal_message(('You finished making %s.'):format(made))
        elseif smooth then job.completion_text=literal_message(('You smoothed the %s.'):format(smooth))
        elseif engraving then job.completion_text=literal_message(('You finished engraving the %s.'):format(engraving))
        else job.completion_text='Your work is done.' end
    end
    job.completion_notice='pending'
end

local function record_start(job,worker,skill)
    if not skill or not worker.status.current_soul then return end
    job.craft_start={skill=skill,worker=worker.hist_figure_id,native=job.native_id,
        xp=dfhack.units.getExperience(worker,skill,true),
        rating=dfhack.units.getNominalSkill(worker,skill),
        time=df.global.cur_year*403200+df.global.cur_year_tick}
end

local function record_craft(job,worker,recipe,outputs,engraving)
    local started=job.craft_start
    if not started or started.worker~=worker.hist_figure_id then return end
    local ids={}
    for _,item in ipairs(outputs or {}) do
        if item:getMaker()==started.worker or recipe.artwork and recipe.artwork.improvement then
            ids[#ids+1]=item.id
        end
    end
    if recipe.category=='work' and #ids==0 then return end
    job.craft_proof={worker=started.worker,skill=started.skill,native=started.native,
        xp_before=started.xp,xp_after=dfhack.units.getExperience(worker,started.skill,true),
        rating_before=started.rating,rating_after=dfhack.units.getNominalSkill(worker,started.skill),
        started=started.time,time=df.global.cur_year*403200+df.global.cur_year_tick,
        recipe=recipe.id,label=job.label,location=job.target,building=job.building,items=ids,
        job_type=recipe.button and recipe.button.jobtype,subtype=recipe.button and recipe.button.subtype,
        reaction=recipe.reaction or recipe.code,
        surface=recipe.surface,engraving=engraving,art_spec=job.art_spec}
end

local function settle_native(job,adv,worker)
    if not job.native_id or not local_actor(adv) or adv.hist_figure_id~=job.owner then return false end
    local pos,recipe = local_pos(job.target),job.builtin or get_recipe(job.recipe)
    if not recipe then return false end
    if job.builtin then
        worker=worker or adv
        if current_native(job,worker) or job.handoff and handoffs().resolve(job.handoff) then return false end
        local settled,notice,outputs=builtins().finish(recipe,job,df.building.find(job.building),pos,worker)
        if not settled then return false end
        record_craft(job,worker,recipe,outputs)
        remove_native(job,adv,false,true)
        if notice then job.completion_text=notice end
        finish(job)
        return true
    end
    if recipe.code then
        if current_native(job,adv) then return false end
        local settled,outputs=reactions.finish(recipe,job,df.building.find(job.building),pos)
        if not settled then return false end
        record_craft(job,adv,recipe,outputs)
        remove_native(job,adv)
        finish(job)
        return true
    end
    if recipe.category=='fish' then
        if current_native(job,adv) then return false end
        local catch
        local bank=local_pos(job.anchor)
        local next_id=df.global.item_next_id
        for id=job.fish_first_item or next_id,next_id-1 do
            local item=df.item.find(id)
            if item and item:getType()==I.FISH_RAW and not item.flags.removed and
                    not item.flags.garbage_collect and item.flags.on_ground and
                    (same(item.pos,bank) or same(item.pos,pos)) then
                catch=item
                break
            end
        end
        if not catch then
            for _,entry in ipairs(adv.inventory) do
                local item=entry.item
                if item and item.id>=(job.fish_first_item or next_id) and item:getType()==I.FISH_RAW then
                    catch=item
                    break
                end
            end
        end
        job.completion_text=catch and 'You caught a fish.' or 'You came away without a catch.'
    elseif recipe.category=='dig' then
        local tt=dfhack.maps.getTileType(pos)
        local shape=tt and df.tiletype.attrs[tt].shape
        local s=df.tiletype_shape
        if not shape or current_native(job,adv) then return false end
        if recipe.id=='dig_remove_construction' then
            if tt~=job.original or dfhack.constructions.findAtTile(pos) then return false end
            ledger.forget(pos)
        elseif recipe.result then
            if shape~=s[recipe.result] then
                if recipe.id~='dig_channel' or shape~=s.RAMP_TOP then return false end
                local below=dfhack.maps.getTileType(offset(pos,0,0,-1))
                if not below or df.tiletype.attrs[below].shape~=s.RAMP then return false end
            end
        elseif shape~=s.FLOOR and shape~=s.BOULDER and shape~=s.PEBBLES then
            return false
        end
        local uncovered
        local next_id=df.global.item_next_id or 0
        for id=job.dig_first_item or next_id,next_id-1 do
            local item=df.item.find(id)
            local type_=item and item:getType()
            if item and (type_==I.BOULDER or type_==I.ROUGH or type_==I.BLOCKS or type_==I.WOOD) and
                    not item.flags.removed and item.flags.on_ground and
                    item.pos.x==pos.x and item.pos.y==pos.y and (item.pos.z==pos.z or
                        recipe.id=='dig_channel' and item.pos.z==pos.z-1) then
                uncovered=material_name(item) or 'loose material'
                break
            end
        end
        job.completion_text=uncovered and literal_message(('Your pick broke through. You uncovered %s.'):format(uncovered))
            or 'Your pick broke through. The excavation is done.'
    elseif recipe.surface then
        local attr=tile(pos)
        if not attr or stone_surface(attr,recipe,pos)~=job.surface or
                attr.special~=df.tiletype_special.SMOOTH or current_native(job,adv) then return false end
        if recipe.engraving then
            local record=engraving_at(pos)
            if not record or record.artist~=job.owner or record.art_id<0 or record.art_subid<0 or
                    record.flags.floor~=(recipe.surface=='floor') then return false end
            local spec=job.art_spec
            if spec and spec.type==df.job_art_specifier_type.ArtImage and
                    (record.art_id~=spec.id or record.art_subid~=spec.subid) then return false end
            record_craft(job,adv,recipe,nil,{artist=record.artist,id=record.art_id,subid=record.art_subid,quality=record.quality})
        else
            record_craft(job,adv,recipe)
        end
    elseif not dfhack.maps.getTileType(pos) or native_site(adv,pos,recipe) then
        return false
    end
    local cut = job.harvest
    if cut then
        -- DF's fortress job creates falling log projectiles. Adventure mode
        -- doesn't start the fall animation for those; land the exact logs
        -- emitted by the job at the former tree base so they can be picked up.
        local timber=false
        for id=cut.first,df.global.item_next_id-1 do
            local item = df.item.find(id)
            if item and item:getType()==I.WOOD and item:getMaterial()==cut.mt and item:getMaterialIndex()==cut.mi and
                    item.pos.x>=pos.x-cut.dx and item.pos.x<pos.x-cut.dx+cut.w and
                    item.pos.y>=pos.y-cut.dy and item.pos.y<pos.y-cut.dy+cut.h and
                    item.pos.z>=pos.z and item.pos.z<pos.z+cut.height then
                if dfhack.items.getGeneralRef(item,df.general_ref_type.PROJECTILE) then
                    dfhack.items.moveToGround(item,pos)
                end
                if item.flags.on_ground then timber=true end
            end
        end
        local line=timber and 'You felled the %s. Its timber lies beside you.' or 'You felled the %s.'
        job.completion_text=literal_message(line:format(job.tree_species or 'tree'))
    end
    remove_native(job,adv)
    finish(job)
    return true
end

function block(book,adv,reason)
    local job = book and book.fort_job
    if not job or job.state~='active' then return false end
    if settle_native(job,adv) then return true end
    remove_native(job,adv,true)
    job.state,job.reason = 'blocked',reason
    if job.notified_block~=reason then
        job.notified_block=reason
        feedback.show(reason)
    end
    return true
end

function pause(book,adv)
    local job = book and book.fort_job
    if not job or job.state~='active' or not job.native_id then return false end
    if not settle_native(job,adv) then remove_native(job,adv,true) end
    return not job.native_id
end

function resume(book,adv)
    local job = book and book.fort_job
    if not job or (job.state~='blocked' and job.state~='active') then return nil,'There is no paused job.' end
    assign_job_id(book,job)
    if job.native_id and local_actor(adv) and adv.hist_figure_id==job.owner then
        if settle_native(job,adv) then return job end
        if not current_native(job,adv) then remove_native(job,adv,true) end
    end
    local ok,reason = valid_job(job,adv,book,true)
    if not ok then return nil,reason end
    local recipe=get_recipe(job.recipe)
    if recipe and recipe.category=='dig' and job.dig_swings then
        local rating=dfhack.units.getEffectiveSkill(adv,recipe.skill)
        local effort=math.max(16,recipe.effort-rating*2)
        job.remaining=(job.remaining*effort+job.dig_swings-1)//job.dig_swings
        job.total,job.dig_swings=effort,nil
    end
    job.retried_felling=nil
    if job.handoff and not job.native_id then
        local pos=global_pos(adv.pos)
        job.anchor,job.target=pos,pos
    else
        -- Record where the current leg resumes, but never require it again.
        job.anchor=global_pos(adv.pos)
    end
    job.state,job.reason = 'active',nil
    return job
end

local function cancel_notice(job)
    local recipe=get_recipe(job.recipe)
    if recipe and recipe.type then return ('You left the %s unfinished.'):format(built_name(recipe)) end
    if recipe and recipe.category=='fell' then
        return ('You lowered your axe and left the %s standing.'):format(job.tree_species or 'tree')
    end
    if recipe and recipe.category=='dig' then return 'You put down your pick and left the excavation unfinished.' end
    if recipe and recipe.category=='fish' then return 'You stopped fishing.' end
    return 'You set aside your work.'
end

local missing_material_notice='The building was removed, but its material could not be recovered.'
local unreachable_material_notice='The building was removed, but its material is not where you can pick it up.'

local function released_material(adv,id)
    local item=id and df.item.find(id)
    if not item or item.flags.removed or item.flags.garbage_collect then
        return nil,missing_material_notice
    end
    if not item.flags.on_ground or item.flags.in_job or item.flags.in_building then
        return nil,unreachable_material_notice
    end
    local owner=dfhack.items.getOwner(item)
    if owner and owner.id~=adv.id then return nil,unreachable_material_notice end
    return item
end

function cancel(book)
    local job = book and book.fort_job
    if not job or (job.state~='active' and job.state~='blocked') then return false end
    local adv = dfhack.world.getAdventurer()
    if settle_native(job,adv) then return true end
    local recipe=get_recipe(job.recipe)
    if recipe and recipe.farm then
        if not local_actor(adv) or adv.hist_figure_id~=job.owner then return false end
        local released,why=farm().release_plot(job)
        if not released then return false end
        if why=='already_completed' then finish(job);return true end
        if remove_native(job,adv)==false then return false end
        job.state,job.reason,job.remaining = 'cancelled',nil,job.total
        ledger.cancel(job,why or 'cancelled')
        return true,cancel_notice(job)
    end
    if job.structure then
        if not local_actor(adv) or adv.hist_figure_id~=job.owner then return false end
        local pos,recipe=local_pos(job.target),get_recipe(job.recipe)
        -- A building stored on another local map cannot be deconstructed here.
        if not dfhack.maps.getTileType(pos) then return false end
        local bld=construction_at(job,recipe,pos)
        local notice
        if bld then
            local stage=bld:getBuildStage()
            bld:setBuildStage(0)
            if not dfhack.buildings.deconstruct(bld) then
                bld:setBuildStage(stage)
                return false
            end
            df.global.world.reindex_pathfinding=true
            local kept,kept_reason=released_material(adv,job.build_item)
            if not kept then notice=kept_reason end
            if job.second_material then
                local second,second_reason=released_material(adv,job.second_material)
                if not second and not notice then notice=second_reason end
            end
            ledger.cancel(job,'cancelled')
        else
            notice='The unfinished building is no longer available. Its material could not be returned.'
            ledger.cancel(job,'missing')
        end
        job.structure,job.build_item,job.build_skill=nil,nil,nil
        if remove_native(job,adv)==false then return false end
        job.state,job.reason,job.remaining = 'cancelled',nil,job.total
        return true,notice or cancel_notice(job)
    end
    if remove_native(job,adv)==false then return false end
    job.state,job.reason,job.remaining = 'cancelled',nil,job.total
    ledger.cancel(job,'cancelled')
    return true,cancel_notice(job)
end

local function schedule_action(job,native,adv)
    if job.builtin and job.builtin.rules and job.builtin.rules.output_count then
        reqscript('internal/resident-contracts/workshop_yield').watch(job,native,adv,df.building.find(job.building))
    end
    for _,action in ipairs(adv.actions) do
        if action.type==df.unit_action_type.Job or action.type==df.unit_action_type.JobRecover then return end
    end
    if native.completion_timer>1 then native.completion_timer=1 end
    adv.path.dest:assign(adv.pos)
    local pos = adv.pos
    job.action=adv.next_action_id
    adv.actions:insert('#',{new=true,type=df.unit_action_type.Job,id=job.action,
        data={job={x=pos.x,y=pos.y,z=pos.z,timer=1}}})
    adv.next_action_id=adv.next_action_id+1
end

local function crafted_material(item)
    local mat=item and dfhack.matinfo.decode(item)
    local flags=mat and mat.material.flags
    if not flags then return end
    if flags.WOOD then return 'wood' end
    if flags.IS_STONE then return 'stone' end
    if flags.IS_METAL then return 'metal' end
end

local function start_workshop_job(job,worker,pos,plan)
    local building=assert(df.building.find(job.building))
    local builtin=builtins()
    local recipe=job.builtin
    job.builtin_splits={}
    local native
    if job.handoff then
        native=assert(handoffs().resolve(job.handoff))
        job.builtin_attachment={}
        builtin.apply_artwork(native,job)
        builtin.attach(native,worker,plan,pos,job.builtin_splits,job.builtin_attachment,recipe)
    else
        native,job.builtin_attachment=builtin.start(worker,building,recipe,supplies(worker),job.inputs,pos,job.builtin_splits)
    end
    job.native_id,job.finishing,job.builtin_first=native.id,0,df.global.item_next_id
    local material
    for _,ref in ipairs(native.items) do
        if ref.role==df.job_role_type.Reagent and ref.item then
            material=crafted_material(ref.item)
            if material then break end
        end
    end
    record_start(job,worker,builtin.craft_skill(recipe,material))
    schedule_action(job,native,worker)
end

-- The party assignment uses ordinary Adventure turns. Map or menu frames
-- cannot create work time, and only the named worker can execute the job.
local companion_task,companion_frame

local function companion_site(job)
    local pos=local_pos(job.anchor)
    if not dfhack.maps.getTileBlock(pos) then return end
    local b=dfhack.buildings.findAtTile(pos)
    local here=b and b.id==job.building and not dfhack.buildings.markedForRemoval(b)
    return here and b or nil,true
end

local function companion_station(job,adv,worker,building)
    local best,steps
    local function reachable(pos)
        if not same(pos,adv.pos) and pos.z==building.z and dfhack.buildings.containsTile(building,pos.x,pos.y) then
            local design,occ=dfhack.maps.getTileFlags(pos)
            return design and not design.hidden and occ and (same(pos,worker.pos) or not occ.unit and not occ.unit_grounded)
                and dfhack.maps.canWalkBetween(worker.pos,pos)
        end
    end
    local current=job.station and local_pos(job.station)
    if current and reachable(current) then best=current
    else
        for y=building.y1,building.y2 do
            for x=building.x1,building.x2 do
                local pos={x=x,y=y,z=building.z}
                local distance=math.abs(x-worker.pos.x)+math.abs(y-worker.pos.y)
                if (not steps or distance<steps) and reachable(pos) then best,steps=pos,distance end
            end
        end
    end
    if not best then station.release_station(job);return end
    local position=global_pos(best)
    if job.hold and job.station and not same(position,job.station) then station.release_station(job) end
    job.station=position
    station.station_worker(job,worker,best)
    return best
end

local function release_companion_station(job)
    if job.hold then station.release_station(job) end
end

function craft_station(session,adv,worker,building)
    return companion_station(session,adv,worker,building)
end

function release_craft_station(session)
    release_companion_station(session)
end

local function companion_plan(job,native,worker,building)
    local selections=selected_inputs(job.inputs)
    local materials=supplies(worker,false,building)
    local builtin=builtins()
    local plan=builtin.native_plan(native,worker,materials,selections,false,job.builtin)
    if not plan.complete and not plan.tool and #selections>0 then
        -- The physical reagents stay selected when a borrowed tool disappears.
        while #selections>0 and builtin.is_workshop_tool(native,selections[#selections].slot) do table.remove(selections) end
        plan=builtin.native_plan(native,worker,materials,selections,false,job.builtin)
    end
    local tool=plan.tool and plan.name
    while not plan.complete and plan.tool and not plan.reason do
        selections[#selections+1]={slot=plan.slot,id=plan.options[1].id}
        plan=builtin.native_plan(native,worker,materials,selections,false,job.builtin)
    end
    return plan,tool
end

local busy_reason='The companion is doing another job.'

local function companion_state(job,state,reason,tool)
    local changed=job.state~=state or job.reason~=reason or job.missing_tool~=tool
    job.state,job.reason,job.missing_tool=state,reason,tool
    return changed,changed and reason
end

local function workshop_snapshot(job)
    return {id=job.handoff and job.handoff.id,building=job.building,label=job.label,state=job.state,
        worker=job.worker,worker_hf=job.worker_hf,name=job.name,remaining=job.remaining,total=job.total,
        reason=job.reason,delay=job.delay,tool=job.missing_tool,missing_tool=job.missing_tool~=nil,
        busy=job.reason==busy_reason}
end

local function owned_workshop(book,adv)
    local job=book and book.companion_workshop
    if job and adv and job.owner==adv.hist_figure_id then return job end
end

function workshop_offer(book,adv,worker)
    local job=owned_workshop(book,adv)
    if not job or job.state~='pending' or job.worker or not worker or workshop_worker(adv,worker.id)~=worker then return end
    local building=companion_site(job)
    local native,holder=handoffs().unassigned(job.handoff)
    if not building or not native or holder~=building then return end
    local plan,tool=companion_plan(job,native,worker,building)
    local offer=workshop_snapshot(job)
    local first=job.inputs[1] and df.item.find(job.inputs[1].id)
    offer.skill=builtins().craft_skill(job.builtin,crafted_material(first))
    local attr=offer.skill and df.job_skill.attrs[offer.skill]
    offer.profession=attr and attr.profession
    offer.tool=plan.tool and plan.name or tool
    offer.busy=worker.job.current_job~=nil
    offer.missing_tool=not not (plan.tool and plan.reason)
    offer.reason=plan.reason
    return offer
end

function workshop_accept(book,adv,worker,id,delay)
    local offer=workshop_offer(book,adv,worker)
    if not offer or offer.id~=id then return nil,'This workshop job is no longer available.' end
    local job=book.companion_workshop
    job.total=workshop_effort(worker,job.builtin,offer.skill)
    job.remaining=job.total
    job.worker,job.worker_hf,job.handoff.worker=worker.id,worker.hist_figure_id,worker.id
    job.name=dfhack.df2utf(dfhack.units.getReadableName(worker))
    job.delay=type(delay)=='number' and math.max(0,math.min(60,math.floor(delay))) or 0
    local reason=offer.reason or offer.busy and busy_reason or nil
    companion_state(job,reason and 'blocked' or 'agreed',reason,offer.missing_tool and offer.tool or nil)
    return workshop_snapshot(job)
end

function workshop_progress(book,adv,worker,id)
    local job=owned_workshop(book,adv)
    if job and worker and job.worker==worker.id and job.worker_hf==worker.hist_figure_id
            and (not id or job.handoff and job.handoff.id==id) then return workshop_snapshot(job) end
end

function workshop_personnel(book,adv,building)
    local job=owned_workshop(book,adv)
    if job and job.building==building then return workshop_snapshot(job) end
    job=book and book.fort_job
    if job and job.builtin and job.building==building and (job.state=='active' or job.state=='blocked') then
        local entry=workshop_snapshot(job)
        entry.name=dfhack.df2utf(dfhack.units.getReadableName(adv))
        entry.state=job.state=='active' and 'working' or job.state
        return entry
    end
end

local function cancel_companion_workshop(book,adv)
    local job=owned_workshop(book,adv)
    if not job then return false end
    local _,site_loaded=companion_site(job)
    if not site_loaded then return false,'The companion workshop is out of reach.' end
    if job.native_id and not handoffs().resolve(job.handoff) then
        -- The turn observer settles the completed native job and keeps its proof.
        return false,'This workshop job is no longer available.'
    end
    if not remove_native(job,adv,false) then return false,'The native workshop job is unavailable.' end
    release_companion_station(job)
    book.companion_workshop=nil
    return true
end

function workshop_cancel(book,adv,worker,id)
    if not id or not workshop_progress(book,adv,worker,id) then return false,'This workshop job is no longer available.' end
    return cancel_companion_workshop(book,adv)
end

function cancel_workshop_preparation(book,adv,id)
    local job=owned_workshop(book,adv)
    if not job or job.state~='pending' or not job.handoff or job.handoff.id~=id then return false end
    return cancel_companion_workshop(book,adv)
end

function pause_companion_workshop(book,adv)
    local job=book and book.companion_workshop
    companion_task,companion_frame=nil,nil
    if not job then return false end
    local had_station=job.hold~=nil
    release_companion_station(job)
    if not job.native_id then return had_station and not job.hold end
    local worker=df.unit.find(job.worker)
    if worker and settle_native(job,adv,worker) then
        archive_craft(book,job)
        book.companion_workshop=nil
        return true
    end
    return remove_native(job,adv,true)
end

function update_companion_workshop(book,adv)
    local job=book and book.companion_workshop
    if not job or not local_actor(adv) or job.owner~=adv.hist_figure_id then
        companion_task,companion_frame=nil,nil
        return
    end
    local menu=df.global.adventure.menu
    if menu==df.ui_advmode_menu.Travel or menu==df.ui_advmode_menu.TravelSleep then
        return pause_companion_workshop(book,adv)
    end
    local building,site_loaded=companion_site(job)
    if job.state=='pending' then
        if site_loaded and (not building or not handoffs().unassigned(job.handoff)) then
            if cancel_companion_workshop(book,adv) then return true,'The prepared workshop job is gone.' end
        end
        return
    end
    local frame=df.global.world.frame_counter
    local first=companion_task~=job
    local elapsed=not first and (frame-companion_frame)&0xffffffff or 0
    companion_task,companion_frame=job,frame
    if not building then
        release_companion_station(job)
        if site_loaded and cancel_companion_workshop(book,adv) then
            return true,'The companion workshop is gone. The job was cancelled.'
        end
        return companion_state(job,'blocked','The companion workshop is out of reach.')
    end
    local worker=workshop_worker(adv,job.worker)
    local previous=df.unit.find(job.worker)
    if job.native_id and previous and settle_native(job,adv,previous) then
        release_companion_station(job)
        archive_craft(book,job)
        book.companion_workshop=nil
        return true,('%s finished the workshop job.'):format(job.name),true
    end
    if not workshop_party_contains(job.worker_hf) or previous and dfhack.units.isDead(previous) then
        if cancel_companion_workshop(book,adv) then return true,'The companion workshop job was cancelled.' end
        return companion_state(job,'blocked','That companion is unavailable.')
    end
    local native=handoffs().resolve(job.handoff)
    if not native then
        remove_native(job,adv,false)
        release_companion_station(job)
        book.companion_workshop=nil
        return true,'The companion workshop job was cancelled.'
    end
    if job.failed then return end
    local reason
    if not worker then reason=previous and dfhack.units.isDead(previous) and 'That companion is unavailable.'
        or 'Bring the companion to the workshop.'
    elseif not hands_and_safety(worker) or worker.flags1.caged or worker.flags1.projectile then
        reason='The companion cannot work in their current condition.'
    elseif worker.job.current_job and not current_native(job,worker) then reason=busy_reason end
    if reason then
        release_companion_station(job)
        if job.native_id then remove_native(job,adv,true) end
        return companion_state(job,'blocked',reason)
    end
    if job.native_id then
        if not current_native(job,worker) or job.finishing>=12 then
            remove_native(job,adv,true)
            release_companion_station(job)
            job.failed=true
            return companion_state(job,'blocked','The game could not complete this job here.')
        end
        if elapsed==0 then return end
        job.finishing=job.finishing+elapsed
        schedule_action(job,native,worker)
        return true
    end
    if elapsed==0 and not first then return end
    local plan=companion_plan(job,native,worker,building)
    if not plan.complete then
        release_companion_station(job)
        return companion_state(job,'blocked',plan.reason or workshop_material_reason,plan.tool and plan.reason and plan.name or nil)
    end
    if job.delay and job.delay>0 then
        job.delay=math.max(0,job.delay-elapsed)
        local changed=companion_state(job,'agreed')
        return changed or elapsed>0
    end
    local station=companion_station(job,adv,worker,building)
    if not station then return companion_state(job,'blocked','The companion workshop is out of reach.') end
    if not same(worker.pos,station) then return companion_state(job,'walking') end
    local working=job.state=='working'
    local changed=companion_state(job,'working')
    if not working or elapsed==0 then return changed end
    job.remaining=math.max(0,job.remaining-elapsed)
    if job.remaining>0 then return true end
    job.target=global_pos(worker.pos)
    local ok,err=pcall(start_workshop_job,job,worker,worker.pos,plan)
    if ok then return true end
    dfhack.printerr(err)
    remove_native(job,adv,true)
    release_companion_station(job)
    job.failed=true
    return companion_state(job,'blocked','The game could not complete this job here.')
end

-- DF only runs adventure job actions while the native waiting turn is active.
-- Start the engine job in its normal setup phase and use its final work action
-- after the paced work has elapsed. The engine handles tree geometry/drops,
-- geology, experience and its own job cleanup.
local function start_native(job,adv,recipe,pos)
    if recipe.category=='fish' then
        job.fish_first_item=df.global.item_next_id
    elseif recipe.category=='dig' then
        job.dig_first_item=df.global.item_next_id
    elseif recipe.category=='fell' then
        local raw,_,tree = native_site(adv,pos,recipe)
        local info,defs = tree.tree_info,raw.material_defs
        job.harvest={first=df.global.item_next_id,mt=defs.type.tree,mi=defs.idx.tree,
            dx=info.dim_x//2,dy=info.dim_y//2,w=info.dim_x,h=info.dim_y,height=info.body_height}
    end
    local native = df.job:new()
    native.flags.special=true
    native.job_type=df.job_type[recipe.native]
    native.completion_timer=-1
    native.pos:assign(pos)
    if job.art_spec then
        local spec=job.art_spec
        native.art_spec.type,native.art_spec.id,native.art_spec.subid=spec.type,spec.id,spec.subid
    end
    if not dfhack.job.addWorker(native,adv) then native:delete(); error('Could not assign the native job.') end
    if not dfhack.job.linkIntoWorld(native,true) then
        adv.job.current_job=nil
        native:delete()
        error('Could not start the native job.')
    end
    job.native_id,job.finishing = native.id,0
    if recipe.surface then record_start(job,adv,recipe.skill) end
    schedule_action(job,native,adv)
end

local function start_workshop_reaction(job,adv,recipe,pos,material)
    local tool=recipe.tool_slot and assert(reaction_tool(adv,recipe,job.tool)) or nil
    local building=assert(df.building.find(job.building))
    local native=df.job:new()
    native.flags.special=true
    native.job_type=df.job_type.CustomReaction
    native.reaction_name=recipe.code
    native.completion_timer=-1
    native.pos:assign(pos)
    native.general_refs:insert('#',{new=df.general_ref_building_holderst,building_id=building.id})
    if not dfhack.job.addWorker(native,adv) then native:delete();error('Could not assign the workshop job.') end
    if not dfhack.job.linkIntoWorld(native,true) then
        adv.job.current_job=nil
        native:delete()
        error('Could not start the workshop job.')
    end
    building.jobs:insert('#',native)
    job.native_id,job.finishing=native.id,0
    record_start(job,adv,recipe.skill)
    job.reaction_input={first=df.global.item_next_id,count=material:getStackSize(),mt=material:getMaterial(),
        mi=material:getMaterialIndex()}
    reactions.attach(native,recipe,material,tool)
    schedule_action(job,native,adv)
end

local function train(adv,id)
    local soul = adv.status.current_soul
    if not id or not soul then return end
    local skill = utils.binsearch(soul.skills,id,'id')
    if not skill then
        skill = df.unit_skill:new()
        skill.id=id
        utils.insert_sorted(soul.skills,skill,'id')
    end
    local threshold = 500+100*skill.rating
    skill.experience=skill.experience+30
    if skill.experience>=threshold then
        skill.experience=skill.experience-threshold
        skill.rating=skill.rating+1
    end
end

local function start_construction(job,recipe,pos,raw,adv)
    local item,stack = raw,raw:getStackSize()
    local bld,remainder_origin
    local skill=build_skill(recipe,raw)
    local w,h = building_size(recipe)
    local ground=ledger.capture(pos,w,h)
    local ok,reason = pcall(function()
        if stack>1 then
            item=assert(raw:splitStack(1,true),'Could not split the building material.')
            item:categorize(true)
            if raw.flags.on_ground and in_rectangle(raw.pos,pos,w,h) then
                remainder_origin=offset(raw.pos,0,0,0)
                assert(dfhack.items.moveToGround(raw,adv.pos),'Could not clear the rest of the material stack.')
            end
        end
        local parts={item}
        if recipe.pair then
            local component=second_component(recipe)
            parts[2]=assert(raw_item(supplies(adv,true),component,adv,job.second_material,job.material),needs[component.input])
        end
        bld=assert(buildings.constructBuilding{type=recipe.type,subtype=recipe.sub,custom=custom_id(recipe),pos=pos,items=parts},
            'Could not place the building.')
        local native=bld.jobs[0]
        assert(native and native.job_type==df.job_type.ConstructBuilding and dfhack.job.removeJob(native),
            'Could not prepare the construction.')
        local usage = recipe.type==B.Construction and df.building_item_role_type.TEMP or df.building_item_role_type.PERM
        for _,part in ipairs(parts) do
            assert(dfhack.items.moveToBuilding(part,bld,usage,true),'Could not install the building material.')
        end
    end)
    if not ok then
        if bld then
            bld:setBuildStage(0)
            dfhack.buildings.deconstruct(bld)
        end
        if item~=raw then
            dfhack.items.remove(item)
            raw:setStackSize(stack)
        end
        if remainder_origin then dfhack.items.moveToGround(raw,remainder_origin) end
        error(reason)
    end
    job.structure,job.build_item,job.build_skill=bld.id,item.id,skill
    ledger.begin(job,adv,bld,pos,w,h,ground)
    return bld
end

local function advance_construction(job,adv,recipe,pos,elapsed)
    local bld=construction_at(job,recipe,pos)
    if not bld then
        -- Only the first placement may create a building. Once an id was
        -- recorded, a missing building is a new fact, not permission to
        -- spend another item.
        if job.structure then return false,'The unfinished building is no longer available.' end
        local raw=assert(raw_item(supplies(adv,true),recipe,adv,job.material))
        bld=start_construction(job,recipe,pos,raw,adv)
    end
    local remaining=math.max(0,job.remaining-elapsed)
    local maximum=bld:getMaxBuildStage()
    if remaining==0 and not ledger.completion_clear(bld) then
        job.remaining=1
        return false,'Wait for creatures to move clear before completing the building.'
    end
    local stage=(job.total-remaining)*maximum//job.total
    if stage~=bld:getBuildStage() then
        if stage==maximum and bld:needsDesign() and bld.design then
            bld.design.flags.built=true
            bld.design.hitpoints,bld.design.max_hitpoints=80640,80640
        end
        bld:setBuildStage(stage)
    end
    job.work_stage=stage
    if remaining==0 then
        dfhack.buildings.completeBuild(bld)
        ledger.complete(job,bld)
        df.global.world.reindex_pathfinding=true
        local material=job.build_material_name or material_name(df.item.find(job.build_item))
        if recipe.furniture and not recipe.pair then
            job.completion_text=literal_message(('You put the %s in place.'):format(built_name(recipe)))
        elseif material then
            job.completion_text=literal_message(('You built the %s out of %s.'):format(built_name(recipe),material))
        else
            job.completion_text=literal_message(('You built the %s.'):format(built_name(recipe)))
        end
        local skill=job.build_skill
        job.structure,job.build_item,job.build_skill=nil,nil,nil
        finish(job)
        dfhack.safecall(train,adv,skill)
    else
        ledger.observe(job,bld)
        job.remaining=remaining
    end
end

local function produce(adv,recipe,raw)
    local rating=dfhack.units.getEffectiveSkill(adv,recipe.skill)
    local sub=assert(output_subtype(recipe),'The cart recipe is unavailable in this world.')
    local made=trade.produce(adv,{type=recipe.product,sub=sub,count=recipe.count or 1,
        mt=raw:getActualMaterial(),mi=raw:getActualMaterialIndex(),quality=math.min(5,rating//3)},adv.hist_figure_id)
    local ok,consumed = pcall(function()
        if raw:getStackSize()==1 then return dfhack.items.remove(raw) end
        raw:setStackSize(raw:getStackSize()-1)
        return true
    end)
    if not ok or not consumed then
        for _,item in ipairs(made) do dfhack.items.setOwner(item,nil); dfhack.items.remove(item) end
        error('Could not use the workshop material.')
    end
    return made
end

function advance(book,adv,elapsed)
    local job=book and book.fort_job
    if not job or job.state~='active' or not elapsed or elapsed<=0 then return false end
    assign_job_id(book,job)
    if settle_native(job,adv) then return true end
    local ok,reason=valid_job(job,adv,book)
    if not ok then return block(book,adv,reason) end
    local recipe,pos=job.builtin or get_recipe(job.recipe),local_pos(job.target)
    if (recipe.tool or recipe.surface) and not job.tool then
        local tool=work_tool(adv,recipe)
        if not tool then return block(book,adv,'Equip the selected tool to continue.') end
        job.tool=tool.id
    end
    if job.native_id then
        local native=current_native(job,adv)
        local felling=recipe.category=='fell'
        if felling and native and job.native_timer~=native.completion_timer then
            job.native_timer=native.completion_timer
            job.finishing=0
        end
        if (not native or job.finishing>=12) and felling and not job.retried_felling then
            -- A native action may detach while the trunk is still intact.
            -- Clear only our action and try a fresh job once from this stance.
            remove_native(job,adv,true)
            job.retried_felling=true
            local started,err=pcall(start_native,job,adv,recipe,pos)
            if not started then
                dfhack.printerr(err)
                block(book,adv,'You cannot finish felling this tree from here. Try from another side.')
            end
        elseif not native or job.finishing>=12 then
            local reason=felling and 'You cannot finish felling this tree from here. Try from another side.'
                or 'The game could not complete this job here.'
            block(book,adv,reason)
        else
            job.finishing=job.finishing+elapsed
            schedule_action(job,native,adv)
        end
        return true
    end
    local done,err=pcall(function()
        if recipe.type and not recipe.farm then
            local progressed,reason=advance_construction(job,adv,recipe,pos,elapsed)
            if progressed==false then block(book,adv,reason) end
            return
        end
        if recipe.farm then
            local progressed,reason=farm().advance_plot(job,adv,pos,elapsed)
            if not progressed then block(book,adv,reason);return end
            if job.remaining==0 then
                job.completion_text='The field is ready for seed.'
                finish(job)
                dfhack.safecall(train,adv,recipe.skill)
            end
            return
        end
        job.remaining=math.max(0,job.remaining-elapsed)
        if job.remaining>0 then return end
        if job.builtin then
            local plan
            if job.handoff then
                local native=assert(handoffs().resolve(job.handoff))
                plan=builtins().native_plan(native,adv,supplies(adv),job.inputs,false,recipe)
                if not plan.complete then
                    block(book,adv,plan.reason or workshop_material_reason)
                    return
                end
            end
            start_workshop_job(job,adv,pos,plan)
            return
        end
        if recipe.native then start_native(job,adv,recipe,pos); return end
        local outputs
        local raw=assert(raw_item(supplies(adv),recipe,adv,job.material))
        if recipe.code then start_workshop_reaction(job,adv,recipe,pos,raw);return end
        record_start(job,adv,recipe.skill)
        outputs=produce(adv,recipe,raw)
        finish(job)
        dfhack.safecall(train,adv,recipe.skill)
        if outputs then record_craft(job,adv,recipe,outputs) end
    end)
    if not done then
        dfhack.printerr(err)
        block(book,adv,'The game could not complete this job here.')
    end
    return true
end
