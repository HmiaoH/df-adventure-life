-- Shared agreements belong to the world, with one record per agreement.
--@ module=true
local storage = 'resident-contracts/npc-agreements/v1'
local closed = {completed=true, cancelled=true, breached=true}
local handlers = {residents=true, arts=true}
local evidence_modes = {witnessed=true, reported=true, simulated=true}
local world, by_actor, by_site, by_handler, by_plan, membership, sent
local sinks={}

local function valid_id(id)
    return math.type(id)=='integer' and id>=0
end

function now()
    return df.global.cur_year*403200 + df.global.cur_year_tick
end

function is_closed(record)
    return closed[record.stage] == true
end

local function add(index,key,record,keys)
    if key==nil then return end
    index[key]=index[key] or {}
    index[key][record.id]=record
    keys[key]=true
end

local function remove(index,keys,id)
    for key in pairs(keys) do
        local bucket=index[key]
        bucket[id]=nil
        if not next(bucket) then index[key]=nil end
    end
end

local function index(record)
    local previous=membership[record.id]
    if previous then
        remove(by_actor,previous.actors,record.id)
        remove(by_site,previous.sites,record.id)
        remove(by_handler,previous.handlers,record.id)
        remove(by_plan,previous.plans,record.id)
    end
    local keys={actors={},sites={},handlers={},plans={}}
    for _,id in pairs(record.actors) do add(by_actor,id,record,keys.actors) end
    for _,event in ipairs(record.evidence) do
        add(by_actor,event.observer or event.witness,record,keys.actors)
        if event.mode=='reported' then add(by_actor,event.subject,record,keys.actors) end
    end
    add(by_site,record.site,record,keys.sites)
    add(by_site,record.site2,record,keys.sites)
    if not is_closed(record) then add(by_handler,record.handler,record,keys.handlers) end
    local plan=record.payload.plan
    if plan and plan.state=='working' then add(by_plan,record.handler,record,keys.plans) end
    membership[record.id]=keys
end

local function load_world(create)
    if not world then
        local data=dfhack.persistent.getWorldData(storage)
        -- DFHack can query a world before all persisted values are available.
        -- Let the next read retry instead of retaining a transient empty cache.
        if not data and not create then return end
        world=data or {next_id=1,records={},keys={}}
        by_actor,by_site,by_handler,by_plan,membership,sent={},{},{},{},{},{}
        for _,record in pairs(world.records) do
            index(record)
            sent[record.id]=#record.evidence
        end
    end
    return world
end

local function validate_actors(record)
    local actors=record.actors
    if type(actors)~='table' or not valid_id(actors.issuer) then return false end
    local solo_reading=record.handler=='arts' and record.kind=='reading' and actors.performer==nil
    if not solo_reading and (not valid_id(actors.performer) or actors.issuer==actors.performer) then return false end
    for role,id in pairs(actors) do
        if type(role)~='string' or not valid_id(id) then return false end
    end
    return true
end

local function ordered(bucket,include,compare,limit)
    local rows={}
    for _,record in pairs(bucket or {}) do
        if not include or include(record) then rows[#rows+1]=record end
    end
    table.sort(rows,compare or function(a,b) return a.id<b.id end)
    if limit then
        for i=#rows,limit+1,-1 do rows[i]=nil end
    end
    return rows
end

function find(id)
    local data=load_world()
    return data and data.records[tostring(id)]
end

function by_key(handler,key)
    local data=load_world()
    return data and find(data.keys[handler..'/'..key])
end

function for_actor(hfid)
    if not load_world() then return {} end
    return ordered(by_actor[hfid])
end

function at_site(site,handler,include_closed)
    if not load_world() then return {} end
    return ordered(by_site[site],function(record)
        return (not handler or record.handler==handler) and (include_closed or not is_closed(record))
    end)
end

function due(handler,tick,limit)
    if not load_world() then return {} end
    return ordered(by_handler[handler],function(record)
        return record.due_tick and record.due_tick<=tick
    end,function(a,b)
        return a.due_tick<b.due_tick or a.due_tick==b.due_tick and a.id<b.id
    end,limit)
end

function due_plans(handler,tick)
    if not load_world() then return {} end
    return ordered(by_plan[handler],function(record) return record.payload.plan.finish_tick<=tick end)
end

-- A forecast is drawn only from a specific, previously inspected worksite
-- and source item. Its state is distinct from the agreement's native evidence.
function plan_work(record,phase,tick,finish,proof)
    assert(type(phase)=='string' and type(proof)=='table' and finish>=tick)
    local plan=record.payload.plan
    if plan and plan.phase==phase and plan.state=='working' and plan.job_id==proof.job_id then return false end
    record.payload.plan={phase=phase,evidence_tick=tick,finish_tick=finish,state='working',
        job_id=proof.job_id,item_id=proof.item_id,building_id=proof.building_id,worker=proof.worker}
    return true
end

function advance_plan(record,tick)
    local plan=record.payload.plan
    if not plan or plan.state~='working' or tick<plan.finish_tick then return false end
    plan.state='ready_to_verify'
    append_evidence(record,{key=('forecast/%s/%d'):format(plan.phase,plan.evidence_tick),
        mode='simulated',kind='plan_ready_to_verify',tick=tick,site=record.site,phase=plan.phase,
        actor=plan.worker,forecast_for=plan.finish_tick,source_tick=plan.evidence_tick})
    return true
end

function check_plan(record,phase,tick,proof,reason)
    local plan=record.payload.plan
    if not plan or plan.phase~=phase or plan.state=='verified' or plan.state=='revised' then return false end
    plan.checked_tick=tick
    if proof then
        plan.state,plan.result_item,plan.result_job='verified',proof.item_id,proof.job_id
    else
        plan.state,plan.reason='revised',reason
        append_evidence(record,{key=('forecast-revised/%s/%d'):format(phase,plan.evidence_tick),
            mode='simulated',kind='plan_revised',tick=tick,site=record.site,phase=phase,reason=reason,
            actor=plan.worker,forecast_for=plan.finish_tick,source_tick=plan.evidence_tick})
    end
    return true
end

function create(spec)
    if type(spec)~='table' or not handlers[spec.handler] or type(spec.kind)~='string' or spec.kind=='' or
            type(spec.stage)~='string' or spec.stage=='' or not validate_actors(spec) or
            not valid_id(spec.site) or (spec.site2~=nil and not valid_id(spec.site2)) or
            (spec.payload~=nil and type(spec.payload)~='table') or
            (spec.evidence~=nil and type(spec.evidence)~='table') or
            (spec.key~=nil and (type(spec.key)~='string' or spec.key=='')) then
        return nil,'The agreement terms are invalid.'
    end
    local stamp=spec.created_tick or now()
    if not valid_id(stamp) or spec.due_tick~=nil and
            (not valid_id(spec.due_tick) or spec.due_tick<stamp) then
        return nil,'The agreement date is invalid.'
    end
    local data=load_world(true)
    local key=spec.key and spec.handler..'/'..spec.key
    local previous=key and find(data.keys[key])
    if previous then
        if previous.kind==spec.kind and previous.actors.issuer==spec.actors.issuer and
                previous.actors.performer==spec.actors.performer then return previous end
        return nil,'An existing agreement uses this reference.'
    end

    local record={id=data.next_id, schema=1, handler=spec.handler, kind=spec.kind, stage=spec.stage,
        actors=spec.actors, site=spec.site, site2=spec.site2, created_tick=stamp, due_tick=spec.due_tick,
        payload=spec.payload or {}, evidence=spec.evidence or {}, key=spec.key}
    data.next_id=record.id+1
    data.records[tostring(record.id)]=record
    if key then data.keys[key]=record.id end
    save(record)
    return record
end

function save(record)
    local data=load_world()
    assert(find(record.id)==record,'The agreement is not part of this world.')
    assert(handlers[record.handler] and validate_actors(record),'The agreement participants are invalid.')
    index(record)
    dfhack.persistent.saveWorldData(storage,data)
    local first=(sent[record.id] or 0)+1
    sent[record.id]=#record.evidence
    for i=first,sent[record.id] do
        for id,sink in pairs(sinks) do
            local ok,err=pcall(sink,record,record.evidence[i],i)
            if not ok then dfhack.printerr(('NPC agreement evidence sink %s: %s'):format(id,tostring(err))) end
        end
    end
    return true
end

function add_evidence_sink(id,sink)
    assert(type(id)=='string' and (sink==nil or type(sink)=='function'),'Invalid NPC agreement evidence sink.')
    sinks[id]=sink
end

-- The caller saves once after recording the evidence and its resulting state.
function append_evidence(record,event)
    assert(evidence_modes[event.mode] and type(event.kind)=='string','The agreement evidence is invalid.')
    if event.key then
        for _,previous in ipairs(record.evidence) do
            if previous.key==event.key then return previous,false end
        end
    end
    event.tick=event.tick or now()
    record.evidence[#record.evidence+1]=event
    return event,true
end

function reset()
    world,by_actor,by_site,by_handler,by_plan,membership,sent=nil,nil,nil,nil,nil,nil,nil
end
