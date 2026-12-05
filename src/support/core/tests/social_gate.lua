-- Shared conversation gate: sleep, incapacity and confirmed hostility.
local actions={Attack=1,Dodge=2,Block=3,Parry=4}
local job_types={Sleep=9}
local function unit(fields)
    local u={id=20,hist_figure_id=200,dead=false,flags1={},counters={},actions={},
        status={adv_sleep_timer=0,attacker_ids={}},job={}}
    for k,v in pairs(fields or {}) do u[k]=v end
    return u
end
local adv=unit{id=10,hist_figure_id=100}
local env=setmetatable({},{__index=_G})
env.df={unit_action_type=setmetatable(actions,{__index=function(_,k) return actions[k] end}),
    job_type=job_types}
for i=1,4 do env.df.unit_action_type[i]=({[1]='Attack',[2]='Dodge',[3]='Block',[4]='Parry'})[i] end
env.dfhack={units={isDead=function(u) return u.dead end}}
assert(loadfile('scripts/internal/resident-contracts/social_gate.lua','t',env))()
local gate=env

local function check(label,fields,expected)
    local u
    if fields~=nil then u=unit(fields) end
    local state=gate.reason(u,adv)
    assert(state==expected,('%s: expected %s, got %s'):format(label,expected or 'nil',tostring(state)))
    return u
end

local healthy=check('healthy',{},nil)
assert(gate.can_respond(healthy,adv)==true)
assert(gate.can_offer(healthy,adv)==true)
assert(gate.can_transact(healthy,adv)==true)
assert(gate.line(nil)~='')

check('missing unit',nil,'missing')
assert(gate.reason(nil,adv)=='missing')
check('dead',{dead=true},'dead')
check('inactive',{flags1={inactive=true}},'inactive')
check('sleep timer',{status={adv_sleep_timer=20,attacker_ids={}}},'asleep')
check('sleep job',{job={current_job={job_type=9}}},'asleep')
check('unconscious',{counters={unconscious=3}},'unconscious')
check('stunned',{counters={stunned=3}},'stunned')
check('webbed',{counters={webbed=3}},'webbed')
check('suffocating',{counters={suffocation=3}},'suffocating')
check('caged',{flags1={caged=true}},'caged')
check('projectile',{flags1={projectile=true}},'caged')
check('combat',{actions={{type=1}}},'combat')
check('invader',{flags1={active_invader=true}},'hostile')
check('marauder',{flags1={marauder=true}},'hostile')
check('attacked by player',{status={adv_sleep_timer=0,attacker_ids={adv.id}}},'hostile')
check('player attacked',{status={adv_sleep_timer=0,attacker_ids={}},actions={{type=1,data={attack={target_unit_id=adv.id}}}}},'hostile')

local fighting=unit{actions={{type=1}}}
assert(gate.can_respond(fighting,adv)==true,'a fight does not remove the ability to answer')
assert(not gate.can_offer(fighting,adv),'a fight removes the extension daily options')
local hostile=unit{flags1={marauder=true}}
assert(gate.can_respond(hostile,adv)==true)
assert(not gate.can_offer(hostile,adv))
assert(gate.line('asleep')~='' and gate.line('hostile')~=gate.line('asleep'))

-- A sleeping unit can still be addressed, but cannot offer or transact.
local sleeping=unit{status={adv_sleep_timer=5,attacker_ids={}}}
assert(not gate.can_respond(sleeping,adv))
assert(not gate.can_offer(sleeping,adv))
assert(not gate.can_transact(sleeping,adv))
print('social gate regressions passed')
