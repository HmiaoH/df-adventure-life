-- Explicit permissions and batch timings for resident orders.
--@ module=true
local json=require('json')
local filename='/dfhack-config/resident-contracts/resident-order-catalog.json'
local keys={job=true,reaction=true,base_ticks=true,min_ticks=true,immediate=true,supply=true,
    station=true,subtype=true,kind=true,material=true,enabled=true,native=true}
local cached,reported

local function identifier(s)
    return type(s)=='string' and s:find('%S') and not s:find('%z')
end

local function positive(n)
    return math.type(n)=='integer' and n>0 and n<=1200
end

function parse(data)
    assert(type(data)=='table' and data.version==1 and type(data.professions)=='table',
        'Resident order catalog requires version 1 and a professions object.')
    for key in pairs(data) do assert(key=='version' or key=='professions','Unknown catalog field '..key) end
    for profession,rules in pairs(data.professions) do
        assert(identifier(profession) and df.profession[profession] and type(rules)=='table',
            'Unknown catalog profession '..tostring(profession))
        local seen={}
        for index,row in pairs(rules) do
            local path=profession..'['..tostring(index)..']'
            assert(positive(index) and index<=#rules and type(row)=='table',path..' must be an array entry.')
            for key in pairs(row) do assert(keys[key],path..' has unknown field '..tostring(key)) end
            assert((row.job~=nil)~=(row.reaction~=nil),path..' must specify one job or reaction.')
            assert(not row.job or identifier(row.job) and df.job_type[row.job] and row.job~='CustomReaction',
                path..' has an unknown job.')
            assert(not row.reaction or identifier(row.reaction),path..' has an invalid reaction code.')
            assert(not row.station or identifier(row.station) and
                (df.workshop_type[row.station] or df.furnace_type[row.station]),path..' has an unknown station.')
            assert(not row.native or row.station,path..' requires a native workstation.')
            for _,key in ipairs{'kind','subtype','material'} do
                assert(not row[key] or identifier(row[key]),path..' has an invalid '..key..'.')
            end
            for _,key in ipairs{'enabled','native'} do
                assert(row[key]==nil or type(row[key])=='boolean',path..' has an invalid '..key..'.')
            end
            assert(positive(row.base_ticks) and positive(row.min_ticks) and row.min_ticks<=row.base_ticks,
                path..' has invalid batch ticks.')
            assert(type(row.immediate)=='boolean',path..' requires an immediate setting.')
            assert(type(row.supply)=='table' and #row.supply>0,path..' requires supply options.')
            local modes={}
            for key,mode in pairs(row.supply) do
                assert(positive(key) and key<=#row.supply and (mode=='resident' or mode=='customer') and not modes[mode],
                    path..' has an invalid supply option.')
                modes[mode]=true
            end
            row.supply=modes
            local signature=table.concat({row.job or row.reaction,row.station or '',row.kind or '',
                row.subtype or '',row.material or ''},'/')
            assert(not seen[signature],path..' duplicates an earlier entry.')
            seen[signature]=true
        end
    end
    return data.professions
end

function reload()
    local path=dfhack.getDFPath()..filename
    local has_file=not (dfhack.filesystem and dfhack.filesystem.exists) or dfhack.filesystem.exists(path)
    local ok,result
    if has_file then
        ok,result=pcall(function() return parse(json.decode_file(path)) end)
    else
        local ok_default,bundled=pcall(reqscript,'internal/resident-contracts/defaults/resident_order_catalog')
        if ok_default and type(bundled)=='table' and type(bundled.load)=='function' then
            ok,result=pcall(function() return parse(bundled.load()) end)
        else
            ok,result=false,'Missing bundled resident order catalog'
        end
    end
    if ok then cached,reported=result,nil;return true end
    cached={}
    if reported~=result then dfhack.printerr('Resident order catalog '..path..': '..tostring(result)) end
    reported=result
    return nil,result
end

function for_profession(profession)
    if not cached then reload() end
    return cached[df.profession[profession]] or {}
end

function station_name(station)
    if not station then return end
    local enum=station.kind==df.building_type.Workshop and df.workshop_type or df.furnace_type
    return enum[station.sub]
end

function policy_for(rules,recipe,native)
    local station=station_name(recipe.station)
    local selected,priority
    for _,rule in ipairs(rules) do
        if (rule.native==true)==(native==true) and rule.job==recipe.job and rule.reaction==(recipe.code or nil) and
                rule.station==station and (not rule.kind or rule.kind==recipe.kind) and
                (not rule.subtype or rule.subtype==recipe.subtype_code) and
                (not rule.material or not recipe.material or rule.material==recipe.material) then
            local score=(rule.kind and 1 or 0)+(rule.subtype and 2 or 0)+(rule.material and 4 or 0)
            if not selected or score>priority then selected,priority=rule,score end
        end
    end
    if selected and selected.enabled~=false then return selected end
end

function work_ticks(rating,recipe)
    local rule=recipe.policy
    return math.max(rule and rule.min_ticks or 2,
        (rule and rule.base_ticks or (recipe.station and 14 or 6))-rating//2)
end
