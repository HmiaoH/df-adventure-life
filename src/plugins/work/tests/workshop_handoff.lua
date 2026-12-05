local allocation=setmetatable({},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/workshop_allocation.lua','t',allocation))()
local function material(id,count,unit)
    return {item={id=id},count=count,unit=unit,minimum=1}
end
local shared,ordinary=material(1,1,1),material(2,1,1)
local requirements={
    {id=0,name='Any boulder',amount=1,items={shared,ordinary}},
    {id=1,name='Specific boulder',amount=1,items={shared}},
}
local supplies={[1]=shared,[2]=ordinary}
local choice=allocation.plan(requirements,supplies,{})
assert(choice.slot==0 and #choice.options==1 and choice.options[1].id==2)
assert(not allocation.plan(requirements,supplies,{{slot=0,id=1}}))
assert(not allocation.plan(requirements,{[1]=shared,[2]=material(2,0,1)},{},true))
local complete=allocation.plan(requirements,supplies,{{slot=0,id=2},{slot=1,id=1}})
assert(complete.complete and #complete.attached==2)
ordinary.parents={[shared.item.id]=true}
assert(not allocation.plan(requirements,supplies,{},true))

local bars=material(5,3,150)
requirements={
    {id=0,name='Metal bars',amount=300,dimension=150,items={bars}},
    {id=2,name='Metal bars',amount=150,dimension=150,items={bars}},
}
local plan=allocation.plan(requirements,{[5]=bars},{})
assert(plan.remaining==300 and plan.remaining_count==2)
assert(allocation.plan(requirements,{[5]=bars},{{slot=0,id=5}}).slot==2)
complete=allocation.plan(requirements,{[5]=bars},{{slot=0,id=5},{slot=2,id=5}})
assert(complete.complete and complete.attached[1].count==2 and complete.attached[2].count==1)
assert(not allocation.plan(requirements,{[5]=material(5,2,150)},{},true))

local function vector(values)
    return setmetatable({},{
        __index=function(_,index)
            if index=='erase' then return function(_,i) table.remove(values,i+1) end end
            return values[index+1]
        end,
        __len=function() return #values end,
        __ipairs=function() return function(_,i) i=i+1;if values[i+1] then return i,values[i+1] end end,nil,-1 end,
    })
end
local owner,other={id=4,hist_figure_id=6,job={}},{id=5,hist_figure_id=8,job={}}
local function job(id)
    local pos={x=2,y=3,z=4,assign=function(self,p) self.x,self.y,self.z=p.x,p.y,p.z end}
    return {id=id,job_type=3,item_subtype=6,reaction_name='',flags={},items=vector{},pos=pos}
end
local unrelated,picking,selected=job(11),job(12),job(13)
local queue={unrelated,picking,selected}
local building={id=10,jobs=vector(queue)}
local handoff=setmetatable({
    df={building={find=function(id) return id==10 and building or nil end}},
    dfhack={job={
        getHolder=function() return building end,
        getWorker=function(native) return native.worker end,
        removeWorker=function(native,cooldown)
            assert(not native.flags.special and cooldown==0)
            native.worker.job.current_job=nil
            native.worker=nil
            return true
        end,
        disconnectJobItem=function(_,link) link.connected=false end,
        removeJob=function(native)
            for i,entry in ipairs(building.jobs) do
                if entry==native then building.jobs:erase(i);return true end
            end
            return false
        end,
    }},
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/workshop_handoff.lua','t',handoff))()
local draft=assert(handoff.prepare(owner,building,picking))
local handle=assert(handoff.prepare(other,building,selected))
assert(not handoff.prepare(owner,building,picking))
assert(not handoff.selection(other,draft) and handoff.selection(owner,draft)==picking)
handoff.cancel_pending(owner.hist_figure_id)
assert(not handoff.resolve(draft) and not handoff.cancel(draft))
assert(building.jobs[0]==unrelated and handoff.selection(other,handle)==selected)
local saved=assert(handoff.confirm(handle))
assert(not handoff.cancel(handle) and saved.id==13)
assert(handoff.unassigned(saved)==selected and not saved.worker)
assert(not handoff.prepare(other,building,selected))
selected.worker,selected.flags.special=other,true
assert(not handoff.unassigned(saved))
other.job.current_job=selected
local link={connected=true,delete=function(self) assert(not self.connected);self.deleted=true end}
selected.items=vector{link}
selected.pos.x=33
assert(handoff.park(saved) and selected.flags.suspend and selected.pos.x==2 and link.deleted)
assert(not other.job.current_job and handoff.resolve(saved)==selected)
selected.worker=owner
assert(not handoff.park(saved) and not handoff.remove(saved))
selected.worker=nil
assert(handoff.remove(saved) and not handoff.resolve(saved) and building.jobs[0]==unrelated and #building.jobs==1)
local companion_job=job(14)
queue[#queue+1]=companion_job
local companion_pick=assert(handoff.prepare(owner,building,companion_job))
local assigned=assert(handoff.confirm(companion_pick,other.id))
assert(assigned.unit==owner.id and assigned.worker==other.id)
companion_job.worker,other.job.current_job=other,companion_job
assert(handoff.park(assigned) and not other.job.current_job and handoff.resolve(assigned)==companion_job)
assert(handoff.remove(assigned) and #building.jobs==1)
print('Workshop handoff solves overlapping native slots and preserves the original queue ID across owner-scoped cleanup.')

-- An inventory with 25 interchangeable pieces cannot supply 26 units over
-- two overlapping slots. Listing this job used to enumerate millions of branches.
do
    local a=setmetatable({},{__index=_G})
    assert(loadfile('scripts/internal/resident-contracts/workshop_allocation.lua','t',a))()
    local pool,candidates={},{}
    for n=1,25 do
        local item={id=n}
        pool[n]={count=1,unit=1,item=item}
        candidates[n]={unit=1,minimum=1,item=item}
    end
    assert(not a.plan({{id=0,amount=12,items=candidates},{id=1,amount=14,items=candidates}},pool,{},true))
    local stack=pool[1]
    stack.count=2
    local mixed={{id=0,amount=1,items={{item=stack.item,unit=1,minimum=1}}},
        {id=1,amount=150,items={{item=stack.item,unit=150,minimum=1}}}}
    assert(a.plan(mixed,pool,{},true))
    stack.count=1
    assert(not a.plan(mixed,pool,{},true))
end
