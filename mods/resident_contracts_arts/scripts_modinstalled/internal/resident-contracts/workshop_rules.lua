-- Editable Adventure-only overrides for fortress workshop jobs.
--@ module=true
local json = require('json')
local artwork = reqscript('internal/resident-contracts/workshop_artwork')
local B,I,S = df.building_type,df.item_type,df.job_skill
local filename = 'dfhack-config/resident-contracts/workshop-recipes.json'
local station_types = {Workshop=df.workshop_type,Furnace=df.furnace_type}
local tool_labels = {EDGE='Edged tool',BLUNT='Blunt tool',HAMMER='Hammer',AXE='Axe',PICK='Pickaxe',
    CARVING_KNIFE='Carving knife'}
local rule_keys = {building=true,subtype=true,custom=true,job=true,reaction=true,
    tools=true,materials=true,output_count=true}
local slot_keys = {count=true,material=true}
local rules,last_error

local function nonempty(value)
    return type(value)=='string' and value:find('%S') and not value:find('%z')
end

local function positive_integer(value)
    return type(value)=='number' and value>=1 and value<=2147483647 and value%1==0
end

local function validate_keys(value,allowed,context)
    assert(type(value)=='table',context..' must be an object')
    for key in pairs(value) do
        assert(allowed[key],context..' has unknown field '..tostring(key))
    end
end

local function validate_array(value,context)
    assert(type(value)=='table',context..' must be an array')
    local size = #value
    for key in pairs(value) do
        assert(positive_integer(key) and key<=size,context..' must be a consecutive array')
    end
    for index=1,size do
        assert(value[index]~=nil,context..' must be a consecutive array')
    end
end

local function normalize_material(value,context)
    if positive_integer(value) then return value end
    validate_keys(value,slot_keys,context)
    assert(value.count~=nil or value.material~=nil,context..' requires count or material')
    assert(value.count==nil or positive_integer(value.count),context..' has an invalid count')
    if value.material~=nil then
        assert(nonempty(value.material) and dfhack.matinfo.find(value.material),
            context..' has an unknown material token '..tostring(value.material))
    end
    return {count=value.count,material=value.material}
end

local function station_key(kind,subtype,custom)
    return table.concat({kind,subtype,custom or ''},'/')
end

local function normalize_rule(entry,context)
    validate_keys(entry,rule_keys,context)
    local subtype_enum = station_types[entry.building]
    local subtype = subtype_enum and type(entry.subtype)=='string' and subtype_enum[entry.subtype]
    assert(type(subtype)=='number' and subtype>=0,context..' has an unknown workshop or furnace subtype')
    if entry.subtype=='Custom' then
        assert(nonempty(entry.custom),context..' requires a custom building code')
    else
        assert(entry.custom==nil,context..' only accepts a custom code for subtype Custom')
    end
    assert(entry.job==nil or entry.reaction==nil,context..' accepts only one of job and reaction')
    local selector = false -- Station defaults have no job or reaction selector.
    if entry.job~=nil then
        selector = type(entry.job)=='string' and df.job_type[entry.job]
        assert(type(selector)=='number' and selector>=0 and selector~=df.job_type.CustomReaction,
            context..' has an unknown built-in job')
    elseif entry.reaction~=nil then
        assert(nonempty(entry.reaction),context..' requires a reaction code')
        selector = entry.reaction
    end

    local clean = {output_count=entry.output_count}
    if entry.tools~=nil then
        validate_array(entry.tools,context..'.tools')
        clean.tools = {}
        local seen = {}
        for _,id in ipairs(entry.tools) do
            assert(tool_labels[id] and not seen[id],context..' has an unknown or repeated tool '..tostring(id))
            seen[id] = true
            clean.tools[#clean.tools+1] = id
        end
    end
    if entry.materials~=nil then
        assert(type(entry.materials)=='table',context..'.materials must be an object')
        clean.materials = {}
        for slot,value in pairs(entry.materials) do
            assert(type(slot)=='string' and slot:match('^[1-9]%d*$') and positive_integer(tonumber(slot)),
                context..'.materials requires 1-based slot numbers as keys')
            clean.materials[slot] = normalize_material(value,context..'.materials.'..slot)
        end
    end
    assert(entry.output_count==nil or positive_integer(entry.output_count),context..' has an invalid output count')
    return station_key(B[entry.building],subtype,entry.custom),selector,clean
end

local function decode_table(config)
    validate_keys(config,{version=true,rules=true},'Workshop settings')
    assert(config.version==1,'Workshop settings require version 1')
    validate_array(config.rules,'rules')
    local found = {}
    for index,entry in ipairs(config.rules) do
        local context = 'rules['..index..']'
        local key,selector,rule = normalize_rule(entry,context)
        local station = found[key] or {}
        assert(not station[selector],context..' duplicates an earlier rule')
        station[selector] = rule
        found[key] = station
    end
    return found
end

local function decode(path)
    return decode_table(json.decode_file(path))
end

function reload()
    local path = dfhack.getDFPath()..'/'..filename
    if not dfhack.filesystem.exists(path) then
        local ok_default,bundled = pcall(reqscript,'internal/resident-contracts/defaults/workshop_recipes')
        if ok_default and type(bundled)=='table' and type(bundled.load)=='function' then
            local ok,result = pcall(decode_table,bundled.load())
            if ok then
                rules,last_error = result,nil
                return true
            end
            rules = {}
            local message = 'Adventure workshop rules ignored in bundled defaults: '..tostring(result)
            if message~=last_error then dfhack.printerr(message) end
            last_error = message
            return nil,message
        end
        rules,last_error = {},nil
        return true
    end
    local ok,result = pcall(decode,path)
    if ok then
        rules,last_error = result,nil
        return true
    end
    rules = {}
    local message = 'Adventure workshop rules ignored in '..path..': '..tostring(result)
    if message~=last_error then dfhack.printerr(message) end
    last_error = message
    return nil,message
end

local function custom_code(building)
    local id = building:getCustomType()
    if id>=0 then
        local def = df.building_def.find(id)
        return def and def.code
    end
end

local function adventure_reaction(code)
    for _,raw in ipairs(df.global.world.raws.reactions.reactions) do
        if raw.code==code then return raw.flags.ADVENTURE_MODE_ENABLED end
    end
end

function for_recipe(recipe,building)
    if not recipe or not building or not dfhack.world.isAdventureMode() then return end
    local code,job = recipe.reaction,recipe.button and recipe.button.jobtype
    if code and adventure_reaction(code) or not code and job==df.job_type.CustomReaction then return end
    if rules==nil then reload() end
    local station = rules[station_key(building:getType(),building:getSubtype(),custom_code(building))] or {}
    local defaults,override = station[false],station[code or job]
    local art = not code and job and artwork.profile(job,building)
    if not defaults and not override and not art then return end
    defaults,override = defaults or {},override or {}
    return {tools=override.tools or art and {art.tool} or defaults.tools or {},
        materials=override.materials or defaults.materials or {},
        output_count=override.output_count or defaults.output_count}
end

function tool_label(id)
    return tool_labels[id]
end

local function has_edge(def)
    for _,attack in ipairs(def.attacks) do
        if attack.edged then return true end
    end
    return false
end

function matches_tool(id,item)
    local kind = item and item:getType()
    if not tool_labels[id] or kind~=I.TOOL and kind~=I.WEAPON then return false end
    local def = dfhack.items.getSubtypeDef(kind,item:getSubtype())
    if not def then return false end
    if id=='CARVING_KNIFE' then
        return kind==I.TOOL and def.id=='ITEM_TOOL_KNIFE_CARVING' and item:getSharpness()>0 and has_edge(def)
    end
    local skill = def.skill_melee
    if id=='BLUNT' or id=='HAMMER' then
        return (skill==S.HAMMER or id=='BLUNT' and skill==S.MACE) and
            def.skill_ranged<0 and #def.attacks>0 and not has_edge(def)
    end
    return (id=='EDGE' or skill==(id=='AXE' and S.AXE or S.MINING)) and
        item:getSharpness()>0 and has_edge(def)
end
