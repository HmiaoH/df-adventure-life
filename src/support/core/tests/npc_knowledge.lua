local worlds={}
local function copy(x)
    if type(x)~='table' then return x end
    local out={}
    for k,v in pairs(x) do out[k]=copy(v) end
    return out
end
local env=setmetatable({df={global={cur_year=10,cur_year_tick=50}},dfhack={persistent={
    getWorldData=function(key,default) return copy(worlds[key] or default) end,
    saveWorldData=function(key,value) worlds[key]=copy(value) end,
}}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/npc_knowledge.lua','t',env))()
local f=assert(env.publish{key='task/17',kind='beast_death',site=5,roles={killer=0,victim=6},
    source={origin='native',history_event_id=17},privacy='public',title='A beast was slain',line='An old threat was ended.'})
assert(f==env.find('history/17') and not env.find('task/17') and #env.for_actor(0)==0)
assert(env.publish{key='rumor/17',kind=f.kind,source=f.source,roles={},privacy='public',title='Duplicate',line='Duplicate'}==f)
assert(env.learn(f,0,{mode='experienced'}))
assert(not env.learn(f,6,{mode='invented'}))
assert(not env.tell(f,0,1,{channel='native_turn'}))
assert(env.tell(f,0,1,{channel='native_turn',turn_id='20/30/1'}))
assert(env.tell(f,1,2,{channel='extension_encounter',turn_id='30/40/2'}))
assert(env.tell(f,2,3,{channel='native_dialogue',turn_id='41/1'}))
assert(not env.tell(f,3,1,{channel='native_dialogue'}))
assert(not env.tell(f,2,3,{channel='native_dialogue'}))
assert(env.account(f,3).origin==0 and env.account(f,3).speaker==2 and env.account(f,3).hop==3)

local private=assert(env.publish{key='a private message',kind='message',site=5,roles={sender=0,recipient=1},
    source={origin='extension'},privacy='confidential',title='A message',line='Someone received a family message.'})
assert(env.learn(private,0,{mode='experienced'}))
assert(env.tell(private,0,1,{channel='native_dialogue'}))
assert(not env.tell(private,1,2,{channel='extension_encounter'}))
assert(env.permit(private,4) and #env.for_actor(4)==0)
assert(#env.for_actor(2)==1)

local claim=assert(env.publish{key='claim/1',kind='personal_claim',roles={speaker=0,listener=1,subject=5},
    source={origin='unverified'},privacy='confidential',title='Reported death',line='Someone claimed a death.'})
assert(env.learn(claim,0,{mode='invented',confidence=95}))
assert(env.tell(claim,0,1,{channel='native_dialogue'}))
local revision=assert(env.learn(claim,1,{mode='witnessed',stance='denied',when=claim.tick+1,key='seen-alive'}))
assert(revision.corrected=='reported' and revision.surprised and env.account(claim,1)==revision)
assert(not select(2,env.learn(claim,1,{mode='witnessed',stance='denied',key='seen-alive'})))
env.reset()
assert(env.account('claim/1',1).stance=='denied' and env.account('history/17',3).origin==0)
assert(env.account('a private message',2)==nil)
assert(worlds['resident-contracts/npc-knowledge/v1'])
