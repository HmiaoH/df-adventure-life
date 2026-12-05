local function enum(name,id)
    return {[name]=id,[id]=name}
end

local env=setmetatable({df={profession=enum('CARPENTER',4),job_type=enum('MakeTool',5),
    building_type=enum('Workshop',1),workshop_type=enum('Carpenters',2),furnace_type={}},
    require=function(name) assert(name=='json');return {} end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/resident_order_rules.lua','t',env))()

local function row(subtype,enabled)
    return {job='MakeTool',base_ticks=14,min_ticks=6,immediate=true,supply={'customer'},
        station='Carpenters',kind='wood',subtype=subtype,enabled=enabled,native=true}
end
local rows=env.parse({version=1,professions={CARPENTER={row(),row('ITEM_TOOL_WHEELBARROW',false)}}}).CARPENTER
local recipe={job='MakeTool',code=false,station={kind=1,sub=2},kind='wood',subtype_code='ITEM_TOOL_BOOKCASE'}
local rule=assert(env.policy_for(rows,recipe,true))
assert(rule.supply.customer and not rule.supply.resident)
assert(env.work_ticks(6,{policy=rule})==11 and env.work_ticks(24,{policy=rule})==6)
assert(not env.policy_for(rows,recipe,false))
recipe.subtype_code='ITEM_TOOL_WHEELBARROW'
assert(not env.policy_for(rows,recipe,true),'a narrow disable should suppress the generic job')
assert(not pcall(env.parse,{version=1,professions={CARPENTER={row(),row()}}}))
assert(not pcall(env.parse,{version=1,professions={METALSMITH={row()}}}))
print('Resident order configuration scopes job, station, subtype, supply, disabled overrides and batch time.')
