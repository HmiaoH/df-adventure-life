local data,world={},'first'
local env=setmetatable({df={global={cur_year=10,cur_year_tick=100}},
    dfhack={printerr=function()end,persistent={getWorldData=function(key,default) return data[world..key] or default end,
        saveWorldData=function(key,value) data[world..key]=value end}}},{__index=_G})
local modules={}
local function module(name)
    local file=name:match('([^/]+)$')
    if not modules[file] then
        local scope=setmetatable({reqscript=module},{__index=env})
        assert(loadfile('scripts/internal/resident-contracts/'..file..'.lua','t',scope))()
        modules[file]=scope
    end
    return modules[file]
end

local knowledge=module('npc_knowledge')
local standing=module('npc_public_standing')
local places={[1]={site=1,government=9,civilization=7,culture=3},
    [2]={site=2,government=9,civilization=7,culture=4},
    [3]={site=3,government=10,civilization=8}}
local home={[10]=1,[11]=1,[12]=1,[13]=1,[14]=2,[15]=2,[16]=3,[17]=3}
local turns={['1/2/report/3']=true,['1/2/report/4']=true,['2/3/report/4']=true,
    ['3/3/report/4']=true}
local identity
standing.bind({scope=function(site) return places[site] end,resident=function(hfid,site)
    if home[hfid]==site then return places[site] end
end,dialogue=function(account) return turns[account.turn_id] end,subject=function(hfid,claimed)
    if hfid==10 then return {id=claimed or identity,label=(claimed or identity) and 'Cover' or 'Public name'} end
end})
local actual
standing.register_producer('workshop_supply',function(fact,spec)
    if actual==spec.receipt and spec.receipt.item_id==fact.source.item_id then return actual end
end)

local function fact(key,privacy)
    return knowledge.publish{key=key,kind='public_supply',roles={supplier=10,recipient=11},
        topic='work',site=1,source={origin='extension',item_id=45},
        privacy=privacy or 'public',title='Title',line='A witnessed handover.'}
end
local function offer(f)
    return standing.record_contribution{fact_key=f.key,kind='workshop_supply',role='supplier',actor=10,
        site=1,receipt=actual}
end
local function say(f,from,to,site,key,channel,day)
    env.df.global.cur_year_tick=day or env.df.global.cur_year_tick
    return knowledge.tell(f,from,to,{channel=channel or 'native_dialogue',site=site,turn_id=key})
end
local function witness(f,person,site)
    return knowledge.learn(f,person,{mode='witnessed',site=site})
end

actual={key='stock/8/45/11',item_id=45}
assert(not offer(fact('private','confidential')))
local first=assert(fact('workshop'))
local record=assert(offer(first))
assert(record.status=='pending' and record.label=='Public name')
local spoof=actual
actual=nil
assert(not offer(first))
actual=spoof
assert(knowledge.learn(first,10,{mode='experienced',site=1}))
assert(say(first,10,12,1,'1/2/report/3')) -- self praise cannot qualify the hearer
assert(not record.verifications['1/12/9/7/3'])
assert(witness(first,11,1))
assert(record.status=='pending' and standing.score(11,10,1)==0)
assert(say(first,11,13,1,'1/2/report/3','extension_encounter'))
assert(record.status=='pending')
assert(say(first,13,17,3,'3/3/report/4'))
assert(not knowledge.account(first,17).grounded) -- Real speech does not turn an inferred source into a witness.
local notices,tries,fail=0,0,true
standing.add_recognition_sink('passed',function(_,award) if award.kind=='site' and award.site==1 then notices=notices+1 end end)
standing.add_recognition_sink('interrupted',function(_,award)
    if award.kind=='site' and award.site==1 then
        tries=tries+1
        if fail then error('Simulated interruption') end
    end
end)
assert(say(first,11,13,1,'1/2/report/4')) -- Upgrade an earlier reconstructed encounter through a confirmed turn.
assert(knowledge.account(first,13).grounded and not say(first,11,13,1,'1/2/report/3'))
assert(record.status=='confirmed' and record.awards['site/1'])
assert(notices==1 and tries==1)
standing.reset();knowledge.reset();fail=false;standing.flush();standing.flush()
assert(notices==1 and tries==2)
assert(record.awards['government/9'] and record.awards['culture/3'] and not record.awards['civilization/7'])
assert(standing.score(11,10,1)==4 and standing.score(13,10,1)==4)
assert(standing.score(12,10,1)==0 and #standing.for_observer(12)==0)
local award=knowledge.find(record.awards['site/1'].fact_key)
assert(say(award,11,12,1,'1/2/report/4'))
assert(standing.score(12,10,1)==4 and #standing.for_observer(12)==1)

-- Moving the tale alone grants no second site. Its direct, independent reader qualifies.
assert(say(first,11,14,2,'2/3/report/4'))
assert(not record.awards['site/2'])
assert(witness(first,15,2))
assert(record.awards['site/2'] and record.awards['civilization/7'])
assert(record.awards['government/9'].site==1 and not record.awards['government/9/2'])
assert(record.awards['culture/4'])
assert(witness(first,16,3))
assert(say(first,16,17,3,'3/3/report/4'))
assert(record.awards['site/3'] and not record.awards['civilization/8'])

-- The same receipt from another factual route and after adopting another visible name
-- still refers to the first contribution. The new name receives no recommendation.
identity=66
assert(offer(fact('another-route'))==record)
assert(record.identity==nil and #standing.for_actor(10)==1 and standing.score(11,10,1)==0)
identity=nil
assert(standing.score(11,10,1)==4)

env.df.global.cur_year_tick=140
assert(knowledge.learn(first,11,{mode='witnessed',when=10*403200+140,stance='denied',site=1}))
assert(record.status=='revoked' and record.awards['site/1'].status=='revoked')
assert(standing.score(12,10,1)==0 and knowledge.find(record.correction.fact_key))
assert(say(knowledge.find(record.correction.fact_key),11,12,1,'1/2/report/4'))
assert(#standing.for_observer(12)>=2)
assert(offer(first)==record and not standing.add_verification(record.id,{observer=11,site=1,mode='account'}))

actual={key='stock/8/45/11-second',item_id=45}
local pending_fact=assert(fact('pending'))
local pending=assert(offer(pending_fact))
assert(knowledge.learn(pending_fact,11,{mode='witnessed',when=10*403200+140,stance='denied',site=1}))
assert(pending.status=='revoked' and not pending.correction and next(pending.awards)==nil)

standing.reset(); knowledge.reset()
assert(standing.find(record.id).status=='revoked' and #standing.for_actor(10)==2)
world='different'
standing.reset(); knowledge.reset()
assert(not standing.find(record.id) and #standing.for_actor(10)==0)
print('Public standing requires local firsthand and traceable dialogue, deduplicates scopes and aliases, and persists correction.')
