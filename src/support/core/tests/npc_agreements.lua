local storage={}
local storage_ready=true
local function copy(value)
    if type(value)~='table' then return value end
    local out={}
    for key,part in pairs(value) do out[key]=copy(part) end
    return out
end
local env=setmetatable({df={global={cur_year=4,cur_year_tick=23}},dfhack={persistent={
    getWorldData=function(key,default) return copy(storage_ready and storage[key] or default) end,
    saveWorldData=function(key,data) storage[key]=copy(data) end,
}}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/npc_agreements.lua','t',env))()
local stamp=4*403200+23
assert(env.now()==stamp)
local spec={key='source',handler='residents',kind='supply',stage='waiting',site=3,site2=4,
    actors={issuer=0,performer=2},due_tick=stamp+1}
local first=assert(env.create(spec))
assert(env.find(tostring(first.id))==first and env.create(spec)==first)
assert(env.for_actor(0)[1]==first and env.for_actor(2)[1]==first)
assert(env.at_site(3,'residents')[1]==first and env.at_site(4,'residents')[1]==first)
assert(#env.due('residents',stamp)==0 and env.due('residents',stamp+1)[1]==first)
local second=assert(env.create{handler='residents',kind='order',stage='waiting',site=9,
    actors={issuer=8,performer=3},due_tick=stamp})
assert(env.due('residents',stamp+1,1)[1]==second)
local sent={}
env.add_evidence_sink('test',function(record,event,index)
    assert(storage['resident-contracts/npc-agreements/v1'].records[tostring(record.id)].evidence[index].kind==event.kind)
    sent[#sent+1]={record.id,event.kind,index}
end)
assert(not env.create{key='source',handler='residents',kind='order',stage='waiting',site=9,
    actors={issuer=8,performer=3}})
local event={kind='handoff',mode='witnessed',item_id=42,key='one-handoff'}
assert(select(2,env.append_evidence(first,event)))
assert(not select(2,env.append_evidence(first,event)))
first.site2=7
first.actors.witness=6
first.stage='completed'
assert(env.save(first))
assert(#sent==1 and sent[1][1]==first.id and sent[1][2]=='handoff' and sent[1][3]==1)
assert(#env.at_site(4,'residents',true)==0 and #env.at_site(7,'residents')==0)
assert(env.at_site(7,'residents',true)[1]==first and env.for_actor(6)[1]==first)
assert(#env.due('residents',stamp+1)==1)
local reading=assert(env.create{handler='arts',kind='reading',stage='completed',site=9,actors={issuer=3}})
env.reset()
storage_ready=false
assert(not env.find(first.id) and #env.for_actor(0)==0 and #env.at_site(3,'residents',true)==0)
storage_ready=true
local loaded=assert(env.find(first.id))
assert(loaded~=first and env.for_actor(0)[1]==loaded and env.for_actor(2)[1]==loaded)
assert(env.at_site(7,'residents',true)[1]==loaded and loaded.evidence[1].item_id==42)
assert(env.create(spec)==loaded and env.find(reading.id).actors.performer==nil)
assert(env.save(loaded) and #sent==1)
local work=assert(env.find(second.id))
assert(env.plan_work(work,'production',stamp,stamp+2,{job_id=51,item_id=42,building_id=18,worker=3}))
assert(env.save(work) and #env.due_plans('residents',stamp+1)==0)
assert(env.due_plans('residents',stamp+2)[1]==work and env.advance_plan(work,stamp+2))
assert(env.save(work) and #sent==2 and sent[2][2]=='plan_ready_to_verify')
assert(work.stage=='waiting' and work.payload.plan.state=='ready_to_verify' and not work.payload.plan.result_item)
assert(not env.advance_plan(work,stamp+3))
assert(env.check_plan(work,'production',stamp+3,nil,'original_input_still_present') and env.save(work))
assert(work.payload.plan.state=='revised' and #sent==3 and sent[3][2]=='plan_revised')
assert(not env.check_plan(work,'production',stamp+4,nil,'original_input_still_present'))
assert(storage['resident-contracts/npc-agreements/v1'] and not storage['resident-contracts/v1'])
