local env=setmetatable({},{__index=_G})
local jobs={[80]='ConstructBlocks',[69]='ConstructBed',[114]='PrepareMeal',[216]='MakeTool',[96]='MakeWeapon'}
for _,id in ipairs{80,69,114,216,96} do jobs[jobs[id]]=id end
local items,worker={}, {id=5,hist_figure_id=17}
local native={id=19,job_type=jobs.ConstructBlocks,items={},flags={}}
local building={id=44,jobs={native},contained_items={}}
local world={frame_counter=200}
local function not_instance() return false end
env.df={job_type=jobs,item_type={BLOCKS=2},building_item_role_type={TEMP=7},job_role_type={Reagent=6},
    global={world=world,item_next_id=100},item={find=function(id) return items[id] end},
    item_crafted={is_instance=not_instance},item_constructed={is_instance=not_instance},
    item_weaponst={is_instance=not_instance},item_toolst={is_instance=not_instance}}

local function block(id)
    local result={id=id,flags={},getType=function() return 2 end,getSubtype=function() return -1 end,
        getActualMaterial=function() return 420 end,getActualMaterialIndex=function() return 12 end,
        getMaker=function() return -1 end,getMakerRace=function() return -1 end,getVehicleID=function() return -1 end,
        getStackSize=function() return 1 end,getQuality=function() return 0 end,
        setQuality=function() end,setMaker=function() end,setMakerRace=function() end}
    items[id]=result
    return result
end

local function place(item)
    table.insert(building.contained_items,{item=item,use_mode=env.df.building_item_role_type.TEMP})
end

local live=true
local events={onJobCompleted={},eventType={JOB_COMPLETED=4},enableEvent=function(event,interval)
    assert(event==4 and interval==0)
end}
env.require=function(plugin) assert(plugin=='plugins.eventful');return events end
env.SC_MAP_UNLOADED,env.SC_WORLD_UNLOADED=3,4
env.dfhack={onStateChange={},world={isAdventureMode=function() return live end},job={getWorker=function(job) return job.worker end,
        getHolder=function(job) return job.building end},
    items={getSubtypeCount=function() return -1 end,getContainedItems=function() return {} end,
        getSubtypeDef=function(_,subtype) return {id=subtype==17 and 'ITEM_TOOL_WHEELBARROW' or 'ITEM_TOOL_MINECART'} end,
        moveToGround=function(it)
            it.flags.on_ground=true
            for index,entry in ipairs(building.contained_items) do
                if entry.item==it then table.remove(building.contained_items,index);break end
            end
            return true
        end,
        remove=function(it) it.flags.garbage_collect=true;return true end,
        createItem=function(_,kind,subtype,mt,mi)
            assert(kind==2 and subtype==-1 and mt==420 and mi==12)
            local id=env.df.global.item_next_id
            env.df.global.item_next_id=id+1
            return {block(id)}
        end}}
assert(loadfile('scripts/internal/resident-contracts/workshop_yield.lua','t',env))()

local function record(count,job_type,product,subtype)
    return {native_id=native.id,builtin={products={product or 2},button={jobtype=job_type or jobs.ConstructBlocks,subtype=subtype or -1},
        rules={output_count=count}}}
end

local function next_output()
    local id=env.df.global.item_next_id
    env.df.global.item_next_id=id+1
    local it=block(id)
    place(it)
    return it
end

local input=block(12)
native.items={{item=input,role=env.df.job_role_type.Reagent}}
local old=block(97)
place(old)
local reduction=record(2)
env.watch(reduction,native,worker,building)
local callback=assert(events.onJobCompleted.resident_contracts_workshop_yield)
local completion={id=native.id,job_type=native.job_type,worker=worker,building=building}
local batch={next_output(),next_output(),next_output(),next_output()}
callback({id=native.id+1,job_type=native.job_type,worker=worker,building=building})
callback({id=native.id,job_type=native.job_type,worker={id=6},building=building})
local settled=0
local function consume()
    settled=settled+1
    return true
end
assert(not env.finish(reduction,building,{},worker,consume) and settled==0)
callback(completion)
assert(env.finish(reduction,building,{},worker,consume))
assert(batch[1].flags.on_ground and batch[2].flags.on_ground)
assert(batch[3].flags.garbage_collect and batch[4].flags.garbage_collect)
assert(not old.flags.on_ground and not old.flags.garbage_collect)
assert(env.finish(reduction,building,{},worker,consume) and settled==1)
env.clear(reduction)

local expansion=record(6)
local first=env.df.global.item_next_id
env.watch(expansion,native,worker,building)
for _=1,4 do next_output() end
callback(completion)
assert(env.finish(expansion,building,{},worker,consume) and env.df.global.item_next_id==first+6)
for id=first,first+5 do assert(items[id].flags.on_ground and not items[id].flags.garbage_collect) end
assert(env.finish(expansion,building,{},worker,consume) and env.df.global.item_next_id==first+6)

local ambiguous=record(2)
env.watch(ambiguous,native,worker,building)
local coincidental={next_output(),next_output(),next_output(),next_output(),next_output()}
callback(completion)
local done,notice=env.finish(ambiguous,building,{},worker,consume)
assert(done and notice)
for _,item in ipairs(coincidental) do assert(not item.flags.on_ground and not item.flags.garbage_collect) end

local stale=record(2)
env.watch(stale,native,worker,building)
world.frame_counter=world.frame_counter+2
for _=1,4 do next_output() end
callback(completion)
assert(stale.builtin_yield.completed and not stale.builtin_yield.ids)
env.clear(stale)

local restored=record(2)
restored.builtin_yield={original=4,count=2}
env.dfhack.onStateChange.resident_contracts_workshop_yield(env.SC_MAP_UNLOADED)
assert(not events.onJobCompleted.resident_contracts_workshop_yield)
env.watch(restored,native,worker,building)
assert(events.onJobCompleted.resident_contracts_workshop_yield)
local restored_batch={next_output(),next_output(),next_output(),next_output()}
callback(completion)
env.dfhack.onStateChange.resident_contracts_workshop_yield(env.SC_WORLD_UNLOADED)
assert(env.finish(restored,building,{},worker,consume))
assert(restored_batch[1].flags.on_ground and restored_batch[4].flags.garbage_collect)

local lost=record(2)
lost.builtin_yield={original=4,count=2}
assert(not env.finish(lost,building,{},worker,consume))
building.jobs={}
local old_settled=settled
done,notice=env.finish(lost,building,{},worker,consume)
assert(done and notice and settled==old_settled)

local no_override=record(4)
env.watch(no_override,native,worker,building)
assert(not no_override.builtin_yield)
live=false
local fortress=record(6)
env.watch(fortress,native,worker,building)
assert(not fortress.builtin_yield)
assert(env.validate(record(2,jobs.MakeWeapon,24,0).builtin,2))
assert(env.validate(record(2,jobs.MakeTool,86,17).builtin,2))
assert(not env.validate(record(2,jobs.MakeTool,86,16).builtin,2))
assert(not env.validate(record(2,jobs.PrepareMeal,69,2).builtin,2))
assert(not env.validate(record(2).builtin,101))
print('Native yield tracks the exact completion, protects old and ambiguous items, and settles once.')
