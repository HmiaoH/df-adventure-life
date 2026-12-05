local function vector(values)
    return setmetatable({}, {__len=function() return #values end,
        __index=function(_,i) assert(i>=0 and i<#values);return values[i+1] end,
        __ipairs=function()
            return function(_,i) if values[i+2] then return i+1,values[i+2] end end,nil,-1
        end})
end
local function copy(value)
    if type(value)~='table' then return value end
    local out={}
    for key,part in pairs(value) do out[key]=copy(part) end
    return out
end

local root='resident-contracts/npc-evolution/v1'
local figures,by_id,stored,active,nemeses,active_by_id={},{},{},{},{},{}
local sites={{id=1,pos={x=5,y=5}},{id=2,pos={x=7,y=5}},{id=3,pos={x=20,y=20}}}
local rosters={{},{},{}}
local mapped=false
for id=0,10449 do
    local home=id<200 and 1 or id<400 and 2 or 3
    local f={id=id,unit_id=id,died_year=id<15 and 2 or -1,site_links={},info={whereabouts={state=1,
        site_id=id>=15 and id<30 and -1 or home}}}
    figures[#figures+1],by_id[id]=f,f
    rosters[home][#rosters[home]+1]=id
    nemeses[id]={figure=f}
    if home==1 then
        local unit={id=id,hist_figure_id=id,pos={x=home,y=0,z=0},inventory={}}
        active[#active+1],active_by_id[id]=unit,unit
    end
end
for id,site in ipairs(sites) do site.populace={nemesis=vector(rosters[id])} end
local hero={hist_figure_id=35,pos={x=1,y=0,z=0}}
local d={global={cur_year=4,cur_year_tick=65,world={history={figures=vector(figures)},
        units={active=vector(active)},world_data={sites=vector(sites)}}},
    world_site={find=function(id) return sites[id] end},
    unit={find=function(id) return active_by_id[id] end},
    historical_figure={find=function(id) return by_id[id] end},whereabouts_type={[1]='settler'},
    nemesis_record={find=function(id) return nemeses[id] end}}
local env=setmetatable({df=d,dfhack={isMapLoaded=function() return mapped end,printerr=error,
    units={isActive=function() return true end},persistent={
    getWorldData=function(key) return copy(stored[key]) end,
    saveWorldData=function(key,data) stored[key]=copy(data) end}},
    reqscript=function()
        return {party=function() return {[hero.hist_figure_id]=true} end,
            local_position=function(site,x) return site.id==x end}
    end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/npc_evolution.lua','t',env))()
assert(env.layer_for(sites[1],sites[1])=='local' and env.layer_for(sites[2],sites[1])=='near'
    and env.layer_for(sites[3],sites[1])=='far')

local seen,offered,revisited={},{},{}
local layer_filter,available
local function register(id,score)
    env.register(id,function(figure,site,context,candidate)
        assert(figure.died_year<0 and figure.id~=hero.hist_figure_id)
        assert(figure.id>=30 or context.layer=='local')
        assert(not seen[context.key] and context.day<=context.now//1200)
        assert(candidate.key=='specific' and candidate.reason=='verified_need')
        local roll=context.roll('terms')
        assert(roll>=0 and roll<1)
        seen[context.key]={site=site,figure=figure,roll=roll,layer=context.layer,adapter=id}
        offered[#offered+1]={id=id,layer=context.layer,key=context.key}
        return {status=site.id==1 and 'waiting' or 'deferred',reason='stock_unverified',mode='simulated'}
    end,function(figure,site,context,entry)
        assert(context.here and entry.key==context.key and site.id==context.local_site.id)
        assert(seen[context.key].roll==context.roll('terms') and seen[context.key].figure==figure)
        assert(entry.candidate.key=='specific' and entry.layer==seen[context.key].layer)
        revisited[context.key]=(revisited[context.key] or 0)+1
        if site.id==1 and context.clue~='verified_material_arrived'
                and context.clue~='local_presence_or_stock_changed' then return end
        return {status='accepted',reason='native_stock_checked',job_id=101,mode='witnessed'}
    end,function(figure,site,context)
        if layer_filter~=nil and layer_filter~=context.layer then return end
        if available then
            if not available(figure.id,id,site.id) then return end
        elseif figure.id%10==0 then return end
        return {{key='low',kind='commission',shortage='commission/same_need',score=1,reason='other_supplier'},
            {key='specific',kind='order',shortage='order/same_need',score=score,reason='verified_need'},
            {key='invalid',score=1000}}
    end)
end
register('work',100)
register('arts-recital',15)
register('arts-reading',14)
env.advance(nil,nil)
assert(next(stored)==nil)
mapped=true
env.advance(hero,sites[1])
assert(env.status().scanned<=48 and env.status().figures==#figures and #offered<=3)
local early
for key,entry in pairs(seen) do if entry.layer=='local' then early=key;break end end
assert(early and env.result(early).status=='waiting' and not revisited[early])
assert(env.signal(1,'work','verified_material_arrived'))
env.advance(hero,sites[1])
assert(env.result(early).status=='accepted' and revisited[early]==1)
env.advance(hero,sites[1])
assert(revisited[early]==1 and env.status().layers['local']>=2)
local before_travel=env.status().layers['local']
env.reset()
env.advance(hero,nil)
assert(stored[root].anchor_id==1 and env.status().layers['local']==before_travel)

for day=1,27 do
    d.global.cur_year_tick=day*1200+65
    for _=1,25 do env.advance(hero,sites[1]) end
end
local status=env.status()
assert(status.finished and status.scanned==#figures and status.eligible==#figures-31)
assert(#offered==45 and status.selected==45 and status.budget==45)
assert(status.layers['local']+status.layers.near+status.layers.far==45 and status.layers.near>15)
local visit_key
for key,value in pairs(seen) do if value.site.id==2 then visit_key=key;break end end
local before=env.result(visit_key)
assert(before.status=='deferred' and before.layer=='near')
env.reset()
assert(env.result(visit_key).status=='deferred')
for _=1,12 do env.advance(hero,sites[2]) end
local after=env.result(visit_key)
assert(after.status=='accepted' and after.details.job_id==101 and after.initial.status=='deferred')
assert(after.layer=='near' and env.status().selected==45)
env.advance(hero,sites[1])
env.advance(hero,sites[2])
assert(revisited[visit_key]==1 and env.status().selected==45)

local function fresh_world(layer)
    env.reset()
    stored,seen,offered,revisited={},{},{},{}
    layer_filter,available=layer,nil
    d.global.cur_year_tick=65
end

-- Any one range can use the full budget with enough actual candidates.
fresh_world('local')
for _=1,50 do env.advance(hero,sites[1]) end
status=env.status()
assert(#offered==45 and status.selected==45 and status.layers['local']==45)
local waiting={}
for key,value in pairs(seen) do
    if value.layer=='local' and env.result(key).status=='waiting' then waiting[key]=revisited[key] or 0 end
end
local case={id=10,centerx=5,centery=0,z=0,contained_items={},getBuildStage=function() return 1 end,
    getMaxBuildStage=function() return 1 end}
local room={}
env.dfhack.maps={getTileBlock=function() end,isTileVisible=function() return true end}
env.dfhack.units.getUnitsInBox=function() return active end
env.dfhack.buildings={findCivzonesAt=function() return room end}
d.global.world.buildings={other={BOOKCASE={case}}}
env.advance(hero,sites[1])
room[1]={site_id=1,location_id=88}
case.contained_items[1]={item={id=17,flags={}}}
d.global.cur_year_tick=d.global.cur_year_tick+4
for _=1,20 do env.advance(hero,sites[1]) end
for key,count in pairs(waiting) do
    assert(env.result(key).status=='accepted' and revisited[key]==count+1)
end
assert(not env.signal(1,nil,'local_presence_or_stock_changed'))
assert(env.status().selected==45)

fresh_world('local')
local school=false
available=function(figure,id,site)
    return figure==31 and (id=='work' or id=='arts-recital' and school and site==2)
        or figure==32 and id=='arts-reading' and site==1
end
for _=1,20 do env.advance(hero,sites[1]) end
local cycle=env.status().day
local first_key,second_key=('evolution/%d/31'):format(cycle),('evolution/%d/32'):format(cycle)
assert(env.status().selected==2 and env.result(first_key).selected_tick==env.result(second_key).selected_tick)
assert(stored[root].actor_ready['31']==4*403200+185 and stored[root].actor_ready['32']==stored[root].actor_ready['31'])
school=true
active_by_id[31].pos.x=2
by_id[31].info.whereabouts.site_id=2
env.reset()
env.advance(hero,nil)
d.global.cur_year_tick=184
assert(env.signal(2,nil,'other_work_available'))
for _=1,20 do env.advance(hero,sites[2]) end
assert(env.status().selected==2 and not env.result(first_key..'/2'))
env.reset()
d.global.cur_year_tick=185
for _=1,20 do env.advance(hero,sites[2]) end
local later=assert(env.result(first_key..'/2'))
assert(later.adapter=='arts-recital' and later.site==2 and later.figure==31 and env.status().selected==3)
env.reset()
d.global.cur_year_tick=305
for _=1,20 do env.advance(hero,sites[2]) end
assert(env.status().selected==3 and not env.result(first_key..'/3'))
active_by_id[31].pos.x=1
by_id[31].info.whereabouts.site_id=1

fresh_world(nil)
available=function(figure,id,site) return figure==202 and id=='work' and site==2 end
for _=1,15 do env.advance(hero,sites[1]) end
local offsite=('evolution/%d/202'):format(env.status().day)
assert(env.result(offsite).layer=='near' and env.status().selected==1)
local visitor={id=202,hist_figure_id=202,pos={x=2,y=0,z=0},inventory={}}
d.global.world.units.active=vector({visitor})
available=function(figure,id,site) return figure==202 and id=='arts-reading' and site==2 end
d.global.cur_year_tick=184
for _=1,5 do env.advance(hero,sites[2]) end
assert(env.status().selected==1 and not env.result(offsite..'/2'))
d.global.cur_year_tick=185
for _=1,5 do env.advance(hero,sites[2]) end
assert(env.status().selected==2 and env.result(offsite..'/2').layer=='local')
d.global.world.units.active=vector(active)

fresh_world('local')
local opened=false
available=function(figure,id) return opened and figure==31 and id=='work' end
env.advance(hero,sites[1])
opened=true
d.global.cur_year_tick=28*1200-7
for _=1,20 do env.advance(hero,sites[1]) end
assert(env.status().selected==1)
d.global.cur_year_tick=28*1200
env.reset()
for _=1,20 do env.advance(hero,sites[1]) end
assert(env.status().selected==0)
d.global.cur_year_tick=28*1200+113
available=function(figure,id) return figure==31 and id=='arts-reading' end
for _=1,20 do env.advance(hero,sites[1]) end
assert(env.status().selected==1)

fresh_world('near')
for _=1,50 do env.advance(hero,sites[1]) end
status=env.status()
assert(#offered==45 and status.selected==45 and status.layers.near==45)
for _,entry in ipairs(offered) do assert(entry.id=='work') end

fresh_world('far')
for day=0,27 do
    d.global.cur_year_tick=65+day*1200
    for _=1,25 do env.advance(hero,sites[1]) end
end
status=env.status()
assert(#offered==45 and status.selected==45 and status.layers.far==45)
local expire_key=next(seen)
d.global.cur_year_tick=60*1200
for _=1,24 do env.advance(hero,sites[1]) end
assert(env.result(expire_key).status=='closed' and env.result(expire_key).details.reason=='verification_expired')
assert(env.status().day>status.day)

-- Legacy passive farming/husbandry/construction tickets are retained and
-- existing native proof is preserved, but old waiting tickets end here.
layer_filter=false
local day=d.global.cur_year*336+d.global.cur_year_tick//1200
local old_key,completed_key,empty_key=('evolution/%d/600'):format(day),('evolution/%d/601'):format(day),
    ('evolution/%d/602'):format(day)
stored[root]={seed='legacy',origin=day,pending={[old_key]={cycle=day,site=3}},
    cycle={day=day,pivot=0,cursor=-1,upper=10449,size=10450,scanned=0,eligible=0,selected=3,budget=11}}
stored[root..'/results/'..day]={
    [old_key]={key=old_key,day=day,site=3,figure=600,expires=day+28,adapter='farming',
        status='deferred',initial={status='deferred'},details={}},
    [completed_key]={key=completed_key,day=day,site=3,figure=601,expires=day+28,adapter='construction',
        status='accepted',initial={status='accepted'},details={job_id=21}},
    [empty_key]={key=empty_key,day=day,site=3,figure=602,expires=day+28,status='ineligible',initial={},details={}},
}
env.reset()
env.advance(hero,sites[1])
assert(env.result(old_key).status=='closed' and env.result(old_key).details.reason=='adapter_retired')
assert(env.result(completed_key).details.job_id==21 and env.status().budget==45)
assert(env.result(empty_key).status=='ineligible' and env.status().selected==3 and env.status().layers.far==3)

-- Upgrade a later save with per-layer and family allotments. Old spent
-- results and their diagnostic ranges survive without enforcing the old caps.
local local_key=('evolution/%d/120'):format(day)
stored[root]={seed='tiered',origin=day,pending={},checks={['local']={['1']=day},near={['2']=day}},signals={},
    cycle={day=day,pivot=0,cursor=-1,upper=10449,size=10450,scanned=0,eligible=0,selected=2,budget=45,
        used={['local']=1,near=0,far=1},families={work={['local']=1,near=0,far=0}}}}
stored[root..'/results/'..day]={
    [old_key]={key=old_key,day=day,site=3,figure=600,expires=day+28,adapter='farming',layer='far',
        status='closed',initial={status='deferred'},details={reason='adapter_retired'}},
    [local_key]={key=local_key,day=day,site=1,figure=120,expires=day+28,adapter='work',layer='local',
        status='accepted',initial={status='accepted'},details={job_id=22}},
}
env.reset()
layer_filter='local'
available=function(figure,id,site) return figure==31 and id=='work' and site==1 end
for _=1,10 do env.advance(hero,sites[1]) end
status=env.status()
assert(stored[root].schema==3 and stored[root].cycle.families==nil and stored[root].checks.near['2']==day)
assert(status.selected==3 and status.layers['local']==2 and status.layers.far==1)
assert(env.result(old_key).status=='closed' and env.result(local_key).details.job_id==22)
env.reset()
for _=1,10 do env.advance(hero,sites[1]) end
assert(env.status().selected==3)

-- Only a unique old local receipt with a verifiable selection time can
-- reconstruct a settlement cooldown for a historical figure.
layer_filter=false
local clock=day*1200
local bucket_name=root..'/results/'..day
stored[root].schema,stored[root].actor_ready=2,nil
stored[root].local_ready={['1']=clock+120,['2']=clock+120,['3']=clock+120}
stored[bucket_name]={[local_key]=stored[bucket_name][local_key],[old_key]=stored[bucket_name][old_key]}
stored[bucket_name][local_key].checked=clock
for _,figure in ipairs({220,221}) do
    local key=('evolution/%d/%d'):format(day,figure)
    stored[bucket_name][key]={key=key,day=day,site=2,figure=figure,adapter='work',layer='local',
        status='accepted',initial={status='accepted'},details={},checked=clock}
end
local uncertain=('evolution/%d/603'):format(day)
stored[bucket_name][uncertain]={key=uncertain,day=day,site=3,figure=603,adapter='work',layer='local',
    status='waiting',initial={status='waiting'},details={},checked=clock}
local spent=5
stored[root].cycle.selected=spent
env.reset()
env.advance(hero,sites[1])
assert(env.status().selected==spent and stored[root].local_ready==nil)
assert(stored[root].actor_ready['120']==clock+120 and not stored[root].actor_ready['220'] and not stored[root].actor_ready['221'])
assert(not stored[root].actor_ready['1'] and not stored[root].actor_ready['2'] and not stored[root].actor_ready['603'])
print('NPC layers share one budget, preserve historical-figure cooldowns and same-key reviews, and migrate earlier saves.')
