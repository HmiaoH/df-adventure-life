-- World-date opportunities for historical figures, independent of map visits.
--@ module=true
local root='resident-contracts/npc-evolution/v1'
local ticks_per_day,days_per_cycle=1200,28
local budget,cooldown=45,120
local layers={
    ['local']={batch=48},
    near={batch=32,interval=4,radius=2},
    far={batch=48,rate=0.012},
}
local retired={farming=true,husbandry=true,construction=true}
local outcomes={accepted=true,waiting=true,declined=true,deferred=true}
local adapters={}
local state,buckets,last_visit
local local_scan,near_scan,observed,site_grid,site_count

local function hash(text)
    local value=2166136261
    for i=1,#text do
        value=((value ~ text:byte(i))*16777619)&0xffffffff
    end
    value=((value ~ (value >> 16))*2246822507)&0xffffffff
    value=((value ~ (value >> 13))*3266489909)&0xffffffff
    return value ~ (value >> 16)
end

local function random(key,label)
    return hash(key..'/'..label)/4294967296
end

local function bucket(day)
    if not buckets then buckets={} end
    if not buckets[day] then
        buckets[day]=dfhack.persistent.getWorldData(root..'/results/'..day) or {}
    end
    return buckets[day]
end

local function save_bucket(day)
    dfhack.persistent.saveWorldData(root..'/results/'..day,bucket(day))
end

function register(id,handler,revisit,candidates)
    assert(type(id)=='string' and id~='' and type(handler)=='function' and
        (revisit==nil or type(revisit)=='function') and (candidates==nil or type(candidates)=='function'),
        'Invalid NPC evolution adapter.')
    adapters[id]={offer=handler,revisit=revisit,candidates=candidates}
end

function enabled()
    return next(adapters)~=nil
end

local function valid_site(id)
    return type(id)=='number' and id>=0 and df.world_site.find(id) or nil
end

function location(figure)
    if not figure or figure.died_year>=0 then return end
    local whereabouts=figure.info and figure.info.whereabouts
    local kind=whereabouts and df.whereabouts_type[whereabouts.state]
    if kind=='settler' or kind=='visitor' or kind=='refugee' then
        local site=valid_site(whereabouts.site_id)
        if site then return site end
    end
    -- A mobile or captive figure's retained home does not put them there.
    if kind and kind~='unknown' and kind~='settler' then return end
    local unique
    for _,link in ipairs(figure.site_links) do
        local role=df.histfig_site_link_type[link:getType()]
        if role and role:match('^HOME_SITE_') then
            local site=valid_site(link.site)
            if site and unique and unique.id~=site.id then return end
            unique=site or unique
        end
    end
    return unique
end

local function figures()
    local world=df.global.world
    return world and world.history.figures
end

function layer_for(site,local_site)
    if local_site and site.id==local_site.id then return 'local' end
    local a,b=site.pos,local_site and local_site.pos
    if a and b and math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))<=layers.near.radius then return 'near' end
    return 'far'
end

local function new_counts()
    return {['local']=0,near=0,far=0}
end

-- Historical figures are ordered by their native IDs. Resume by identity,
-- including when a save removed an entry or appended new figures.
local function first_after(list,id)
    local low,high=0,#list
    while low<high do
        local mid=(low+high)//2
        if list[mid].id<=id then low=mid+1 else high=mid end
    end
    return low
end

local function begin_cycle(data,list,day)
    local pivot=list[hash(data.seed..'/pivot/'..day)%#list].id
    data.cycle={day=day,pivot=pivot,cursor=pivot-1,upper=list[#list-1].id, size=#list,
        scanned=0,eligible=0,selected=0,used=new_counts()}
end

local function upgrade_counts(data)
    local cycle=data.cycle
    local recorded=cycle.selected or 0
    cycle.used,cycle.selected=new_counts(),0
    cycle.families,cycle.budget=nil,nil
    for _,entry in pairs(bucket(cycle.day)) do
        if entry.adapter then
            local layer=entry.layer or 'far'
            cycle.selected=cycle.selected+1
            cycle.used[layer]=cycle.used[layer]+1
        end
    end
    -- The first scheduler also charged unsuccessful census draws.
    if cycle.selected<recorded then
        cycle.used.far=cycle.used.far+recorded-cycle.selected
        cycle.selected=recorded
    end
    -- An old quota could have marked a partly visited local roster as done for the day.
    data.checks={['local']={},near=data.checks and data.checks.near or {}}
    data.signals=data.signals or {}
    for _,request in pairs(data.signals) do request.scanned=nil end
end

local function upgrade(data,now)
    if data.schema==3 then return end
    if data.schema~=2 then upgrade_counts(data) end
    data.actor_ready,data.local_retry={},{}
    for site_id,ready in pairs(data.local_ready or {}) do
        if ready>now then
            local selected=ready-cooldown
            local day=selected//ticks_per_day
            local cycle_day=data.origin+((day-data.origin)//days_per_cycle)*days_per_cycle
            local actor
            for key,entry in pairs(bucket(cycle_day)) do
                local initial=entry.initial and entry.initial.status
                local picked_at=entry.selected_tick or ((initial=='accepted' or initial=='declined') and entry.checked)
                if entry.adapter and entry.layer=='local' and tostring(entry.site)==site_id and entry.day==day
                        and picked_at==selected
                        and type(entry.figure)=='number' and entry.figure>=0
                        and key==('evolution/%d/%d'):format(cycle_day,entry.figure) then
                    if actor then actor=nil;break end
                    actor=tostring(entry.figure)
                end
            end
            if actor then data.actor_ready[actor]=math.max(ready,data.actor_ready[actor] or 0) end
        end
    end
    data.checks['local']={}
    data.local_ready=nil
    data.schema=3
    dfhack.persistent.saveWorldData(root,data)
end

local function load_state(list,now,adv)
    if state then return state end
    local stored=dfhack.persistent.getWorldData(root)
    if stored then state=stored;upgrade(state,now);return state end
    -- A world can be reported as loaded before its plugin data is readable.
    if not (adv and dfhack.isMapLoaded()) then return end
    local seed=('%d/%d/%d'):format(now,#list,list[#list-1].id)
    local data={schema=3,seed=seed,origin=now//ticks_per_day,pending={},
        checks={['local']={},near={}},signals={},actor_ready={},local_retry={}}
    begin_cycle(data,list,data.origin)
    dfhack.persistent.saveWorldData(root,data)
    state=data
    return state
end

local function context_for(data,entry,now,adv,local_site)
    return {day=entry.day,now=now,adv=adv,local_site=local_site,key=entry.key,
        layer=entry.layer or 'far',here=entry.site== (local_site and local_site.id),
        candidate=entry.candidate,
        roll=function(label) return random(data.seed..'/'..entry.key,label) end}
end

local function room(cycle)
    return cycle.selected<budget
end

local function active_signal(data,site_id)
    local request=site_id and data.signals[tostring(site_id)]
    return request and not request.consumed and request or nil
end

local function data_fields(source)
    local fields={}
    for key,value in pairs(source) do
        if type(value)=='number' or type(value)=='string' or type(value)=='boolean' then fields[key]=value end
    end
    return fields
end

local function reason_key(adapter,choice)
    if type(choice.teacher)=='number' and type(choice.student)=='number' and type(choice.skill)=='number' then
        return ('%s/study/%d/%d/%d'):format(adapter,choice.teacher,choice.student,choice.skill)
    end
    local shortage=choice.shortage
    if type(shortage)=='string' and type(choice.kind)=='string' and shortage:sub(1,#choice.kind+1)==choice.kind..'/' then
        shortage=shortage:sub(#choice.kind+2)
    end
    return adapter..'/'..(shortage or choice.key)
end

local function known_reasons(data,cycle,figure,results)
    local known={}
    local function remember(entry)
        if entry and entry.figure==figure and entry.adapter and entry.candidate and type(entry.candidate.key)=='string' then
            known[reason_key(entry.adapter,entry.candidate)]=true
        end
    end
    for _,entry in pairs(results) do remember(entry) end
    for key,ref in pairs(data.pending) do
        if ref.cycle~=cycle.day then remember(bucket(ref.cycle)[key]) end
    end
    return known
end

local function discover(figure,site,context,known)
    local best
    for id,adapter in pairs(adapters) do
        if adapter.candidates then
            local ok,choices=pcall(adapter.candidates,figure,site,context)
            if not ok then
                dfhack.printerr(('NPC evolution candidates %s: %s'):format(id,tostring(choices)))
            elseif type(choices)=='table' then
                for _,choice in ipairs(choices.key and {choices} or choices) do
                    if type(choice)=='table' and type(choice.key)=='string' and choice.key~=''
                            and type(choice.reason)=='string' and choice.reason~=''
                            and type(choice.score)=='number' and choice.score>0 and choice.score<math.huge
                            and not known[reason_key(id,choice)] then
                        local key=id..'/'..choice.key
                        local score=choice.score*(0.85+0.3*context.roll('candidate/'..key))
                        if not best or score>best.score or score==best.score and key<best.key then
                            best={adapter=id,key=key,score=score,candidate=data_fields(choice)}
                        end
                    end
                end
            end
        end
    end
    return best
end

local function apply_result(entry,result,now)
    assert(type(result)=='table' and outcomes[result.status],'Invalid NPC evolution result.')
    entry.status,entry.checked=result.status,now
    entry.details={}
    for key,value in pairs(result) do
        if key~='status' and (type(value)=='number' or type(value)=='string' or type(value)=='boolean') then
            entry.details[key]=value
        end
    end
end

local function pending(entry)
    return entry.status=='waiting' or entry.status=='deferred'
end

local function invoke(id,handler,...)
    local ok,result=pcall(handler,...)
    if ok and (result==nil or type(result)=='table' and outcomes[result.status]) then return result end
    dfhack.printerr(('NPC evolution adapter %s: %s'):format(id,ok and 'invalid result' or tostring(result)))
    return {status='deferred',mode='simulated',reason='adapter_unavailable'}
end

local function try_candidate(data,cycle,figure,site,layer,day,now,adv,local_site)
    if not room(cycle) then return end
    local actor=tostring(figure.id)
    local ready=data.actor_ready[actor]
    if ready and now<ready then return nil,ready end
    local base=('evolution/%d/%d'):format(cycle.day,figure.id)
    local results=bucket(cycle.day)
    local key,ordinal=base,1
    while results[key] do
        ordinal=ordinal+1
        key=base..'/'..ordinal
    end
    local entry={key=key,day=day,figure=figure.id,site=site.id,expires=day+days_per_cycle,
        layer=layer,initial={},details={},selected_tick=now}
    local context=context_for(data,entry,now,adv,local_site)
    local choice=discover(figure,site,context,known_reasons(data,cycle,figure.id,results))
    if not choice then return end
    local adapter=adapters[choice.adapter]
    entry.adapter,entry.candidate,entry.score=choice.adapter,choice.candidate,choice.score
    context.candidate=entry.candidate
    local result=invoke(entry.adapter,adapter.offer,figure,site,context,entry.candidate)
        or {status='declined',reason='candidate_no_longer_available',mode='simulated'}
    apply_result(entry,result,now)
    entry.initial=data_fields(entry.details)
    entry.initial.status=entry.status
    results[key]=entry
    cycle.selected,cycle.used[layer]=cycle.selected+1,cycle.used[layer]+1
    data.actor_ready[actor]=now+cooldown
    if pending(entry) then
        local signal=active_signal(data,site.id)
        data.pending[key]={cycle=cycle.day,site=site.id,adapter=entry.adapter,
            local_day=layer=='local' and day or nil,last_signal=layer=='local' and signal and signal.revision or nil}
    end
    save_bucket(cycle.day)
    return true,data.actor_ready[actor]
end

local function revisit(data,now,adv,local_site)
    local day=now//ticks_per_day
    local site_id=local_site and local_site.id
    local signal=active_signal(data,site_id)
    local revision=signal and signal.revision
    if last_visit and last_visit.site==site_id and last_visit.now==now and last_visit.revision==revision then return false end
    local keys={}
    for key,ref in pairs(data.pending) do
        if day>=ref.cycle+days_per_cycle or ref.site==site_id or not ref.adapter or retired[ref.adapter] then
            keys[#keys+1]=key
        end
    end
    table.sort(keys)
    local changed,checked=false,0
    for _,key in ipairs(keys) do
        local ref=data.pending[key]
        local entry=bucket(ref.cycle)[key]
        if entry then
            local figure=df.historical_figure.find(entry.figure)
            local site=location(figure)
            if not site and site_id==entry.site and figure and figure.died_year<0 then
                local unit=df.unit and df.unit.find(figure.unit_id)
                if unit and unit.hist_figure_id==figure.id and dfhack.units.isActive(unit)
                        and reqscript('internal/resident-contracts/world_sites').local_position(
                            local_site,unit.pos.x,unit.pos.y) then
                    site=local_site
                end
            end
            local reason
            if retired[entry.adapter] then reason='adapter_retired'
            elseif not figure or figure.died_year>=0 then reason='participant_no_longer_alive'
            elseif site and site.id~=entry.site then reason='participant_moved'
            elseif day>=entry.expires then reason='verification_expired' end
            if reason then
                entry.status,entry.checked,entry.details.reason='closed',now,reason
                data.pending[key]=nil
                save_bucket(ref.cycle)
                changed=true
                checked=checked+1
            elseif site and site.id==site_id
                    and (ref.local_day~=day or revision and ref.last_signal~=revision) then
                local adapter=adapters[entry.adapter]
                if adapter and adapter.revisit then
                    local context=context_for(data,entry,now,adv,local_site)
                    context.clue=signal and signal.clue
                    local result=invoke(entry.adapter,adapter.revisit,figure,site,context,entry)
                    if result then apply_result(entry,result,now) else entry.checked=now end
                    ref.last_signal,ref.local_day=revision,day
                    if not pending(entry) then data.pending[key]=nil end
                    save_bucket(ref.cycle)
                    changed=true
                    checked=checked+1
                end
            end
        else
            data.pending[key]=nil
            changed=true
            checked=checked+1
        end
        if checked>=4 then break end
    end
    last_visit=checked<4 and {site=site_id,now=now,revision=revision} or nil
    return changed
end

function signal(site_id,adapter_id,clue)
    if not state or not valid_site(site_id) then return end
    local key=tostring(site_id)
    local now=df.global.cur_year*403200+df.global.cur_year_tick
    local previous=state.signals[key]
    if previous and previous.tick==now and previous.adapter==adapter_id and previous.clue==clue then return end
    state.revision=(state.revision or 0)+1
    state.signals[key]={revision=state.revision,tick=now,adapter=adapter_id,clue=clue}
    dfhack.persistent.saveWorldData(root,state)
    return state.revision
end

local function nearby_bookcases(world,site,p)
    local signature=0
    for _,case in ipairs(world.buildings.other.BOOKCASE) do
        if case.z==p.z and math.max(math.abs(case.centerx-p.x),math.abs(case.centery-p.y))<=12
                and case:getBuildStage()==case:getMaxBuildStage() then
            local pos={x=case.centerx,y=case.centery,z=case.z}
            if dfhack.maps.isTileVisible(pos) then
                for _,zone in ipairs(dfhack.buildings.findCivzonesAt(pos) or {}) do
                    if zone.site_id==site.id and zone.location_id>=0 then
                        signature=signature ~ hash(('l/%d/%d'):format(case.id,zone.location_id))
                    end
                end
                for _,shelf in ipairs(case.contained_items) do
                    local item=shelf.item
                    if item and not (item.flags.in_job or item.flags.forbid or item.flags.hidden or item.flags.removed) then
                        signature=signature ~ hash(('b/%d/%d'):format(case.id,item.id))
                    end
                end
            end
        end
    end
    return signature
end

-- Watch the loaded scene on a short game-time cadence. A pause or reload
-- supplies a baseline, so an unchanged scene cannot generate another draw.
local function observe(adv,site,now)
    if not adv or not site or not dfhack.maps then observed=nil;return end
    if observed and observed.site==site.id and now-observed.tick<4 then return end
    local signature=0
    local p=adv.pos
    local world=df.global.world
    local nearby=dfhack.units.getUnitsInBox({x=p.x-12,y=p.y-12,z=p.z},{x=p.x+12,y=p.y+12,z=p.z})
    for _,unit in ipairs(nearby) do
        if unit.hist_figure_id>=0 then
            signature=signature ~ hash('u/'..unit.hist_figure_id)
            for _,part in ipairs(unit.inventory) do
                if part.item then
                    signature=signature ~ hash(('i/%d/%d/%d'):format(unit.id,part.item.id,part.item:getStackSize()))
                end
            end
        end
    end
    for x=p.x//16-1,p.x//16+1 do
        for y=p.y//16-1,p.y//16+1 do
            local block=dfhack.maps.getTileBlock(x*16,y*16,p.z)
            for _,id in ipairs(block and block.items or {}) do
                local item=df.item.find(id)
                if item then signature=signature ~ hash(('g/%d/%d'):format(id,item:getStackSize())) end
            end
        end
    end
    signature=signature ~ nearby_bookcases(world,site,p)
    if observed and observed.site==site.id and observed.signature~=signature then
        signal(site.id,nil,'local_presence_or_stock_changed')
    end
    observed={site=site.id,tick=now,signature=signature}
end

local function scan_local(data,cycle,now,day,adv,site,party)
    if not adv or not site or not room(cycle) then return false end
    local key=tostring(site.id)
    local request=active_signal(data,site.id)
    local retry=data.local_retry[key]
    local due=retry and now>=retry
    local dirty=false
    local continuing=local_scan and local_scan.site==site.id and local_scan.day==day
    if data.checks['local'][key]==day and (not request or request.scanned) and not due and not continuing then return false end
    local units=df.global.world.units.active
    if not continuing or due then
        local size=#units
        local pivot=size>0 and hash(data.seed..'/local/'..site.id..'/'..day)%size or 0
        local_scan={site=site.id,day=day,cursor=0,pivot=pivot,size=size,request=request}
    end
    if due then data.local_retry[key],dirty=nil,true end
    local scan=local_scan
    local selected=false
    local limit=layers['local']
    local sites=reqscript('internal/resident-contracts/world_sites')
    for _=1,limit.batch do
        if scan.cursor>=scan.size or #units==0 then break end
        local unit=units[(scan.cursor+scan.pivot)%#units]
        scan.cursor=scan.cursor+1
        local id=unit.hist_figure_id
        local current=id>=0 and not party[id] and df.historical_figure.find(id)
        if current and current.died_year<0 and sites.local_position(site,unit.pos.x,unit.pos.y) then
            local ready
            selected,ready=try_candidate(data,cycle,current,site,'local',day,now,adv,site)
            if ready and ready<(data.local_retry[key] or math.huge) then
                data.local_retry[key],dirty=ready,true
            end
            if selected then break end
        end
    end
    if scan.cursor>=scan.size or #units==0 then
        data.checks['local'][key]=day
        if scan.request then scan.request.scanned=true end
        local_scan=nil
        return true
    end
    return selected or dirty
end

local function near_sites(data,anchor,day)
    local sites=df.global.world.world_data.sites
    if site_count~=#sites then
        site_grid,site_count={},#sites
        for _,site in ipairs(sites) do
            local p=site.pos
            local key=p.x..'/'..p.y
            local at=site_grid[key] or {}
            at[#at+1]=site.id
            site_grid[key]=at
        end
    end
    local result={}
    local p,radius=anchor.pos,layers.near.radius
    for x=p.x-radius,p.x+radius do
        for y=p.y-radius,p.y+radius do
            for _,id in ipairs(site_grid[x..'/'..y] or {}) do
                local previous=data.checks.near[tostring(id)]
                if id~=anchor.id and (not previous or day-previous>=layers.near.interval) then
                    result[#result+1]=id
                end
            end
        end
    end
    table.sort(result,function(a,b)
        local ha,hb=hash(data.seed..'/near/'..day..'/'..a),hash(data.seed..'/near/'..day..'/'..b)
        return ha<hb or ha==hb and a<b
    end)
    return result
end

local function scan_near(data,cycle,now,day,adv,anchor,local_site,party)
    if not anchor or not room(cycle) then return false end
    local limit=layers.near
    if not near_scan or near_scan.anchor~=anchor.id or near_scan.day~=day then
        near_scan={anchor=anchor.id,day=day,sites=near_sites(data,anchor,day),cursor=1,member=0}
    end
    local scan=near_scan
    local dirty=false
    for _=1,limit.batch do
        local id=scan.sites[scan.cursor]
        if not id then break end
        local site=valid_site(id)
        local roster=site and site.populace.nemesis
        if not roster or scan.member>=#roster then
            data.checks.near[tostring(id)]=day
            scan.cursor,scan.member=scan.cursor+1,0
            dirty=true
        else
            local nemesis=df.nemesis_record.find(roster[scan.member])
            scan.member=scan.member+1
            local figure=nemesis and nemesis.figure
            local where=figure and location(figure)
            if where and where.id==id and not party[figure.id]
                    and try_candidate(data,cycle,figure,site,'near',day,now,adv,local_site) then return true end
        end
    end
    return dirty
end

local function scan_far(data,cycle,list,now,day,adv,anchor,local_site,party)
    if cycle.finished then return false end
    local limit=layers.far
    local index=first_after(list,cycle.cursor)
    local dirty=false
    for _=1,limit.batch do
        local scheduled=cycle.day+math.min(days_per_cycle-1,cycle.scanned*days_per_cycle//cycle.size)
        if scheduled>day then break end
        local figure=index<#list and list[index] or nil
        if not cycle.wrapped and (not figure or figure.id>cycle.upper) then
            cycle.wrapped,index=true,0
            figure=list[index]
        end
        if not figure or figure.id>cycle.upper or cycle.wrapped and figure.id>=cycle.pivot then
            cycle.finished=true
            return true
        end
        index=index+1
        cycle.cursor,cycle.scanned=figure.id,cycle.scanned+1
        dirty=true
        local site=not party[figure.id] and location(figure)
        if site then
            cycle.eligible=cycle.eligible+1
            local key=('evolution/%d/%d'):format(cycle.day,figure.id)
            if layer_for(site,anchor)=='far' and room(cycle) and random(data.seed..'/'..key,'opportunity')<limit.rate
                    and try_candidate(data,cycle,figure,site,'far',scheduled,now,adv,local_site) then
                return true
            end
        end
    end
    return dirty
end

function advance(adv,local_site)
    local list=figures()
    if not list or #list==0 or not next(adapters) then return end
    local now=df.global.cur_year*403200+df.global.cur_year_tick
    local day=now//ticks_per_day
    local data=load_state(list,now,adv)
    if not data then return end
    local cycle=data.cycle
    observe(adv,local_site,now)
    local dirty=revisit(data,now,adv,local_site)
    if local_site and data.anchor_id~=local_site.id then
        data.anchor_id=local_site.id
        dirty=true
    end
    local anchor=local_site or valid_site(data.anchor_id)
    local calendar_cycle=data.origin+((day-data.origin)//days_per_cycle)*days_per_cycle
    if day>=cycle.day+days_per_cycle then
        begin_cycle(data,list,calendar_cycle)
        cycle=data.cycle
        for id,ready in pairs(data.actor_ready) do
            if now>=ready then data.actor_ready[id]=nil end
        end
        local_scan,near_scan=nil,nil
        dirty=true
    end
    local party=adv and reqscript('internal/resident-contracts/world_sites').party(adv) or {}
    if scan_local(data,cycle,now,day,adv,local_site,party) then dirty=true end
    local request=active_signal(data,local_site and local_site.id)
    if request and (request.scanned or not room(cycle)) and last_visit
            and last_visit.revision==request.revision then
        request.consumed=true
        dirty=true
    end
    if scan_near(data,cycle,now,day,adv,anchor,local_site,party) then dirty=true end
    if scan_far(data,cycle,list,now,day,adv,anchor,local_site,party) then dirty=true end
    if dirty then dfhack.persistent.saveWorldData(root,data) end
end

function result(key)
    local day=key and (key:match('^evolution/(%d+)/%d+$') or key:match('^evolution/(%d+)/%d+/%d+$'))
    return day and bucket(tonumber(day))[key]
end

function status()
    local data=state or dfhack.persistent.getWorldData(root)
    if not data then return end
    local cycle=data.cycle
    return {day=cycle.day,figures=cycle.size,scanned=cycle.scanned,eligible=cycle.eligible,
        selected=cycle.selected,budget=budget,finished=cycle.finished,layers=cycle.used,
        pending=(function() local n=0;for _ in pairs(data.pending) do n=n+1 end;return n end)()}
end

function reset()
    state,buckets,last_visit=nil,nil,nil
    local_scan,near_scan,observed,site_grid,site_count=nil,nil,nil,nil,nil
end
