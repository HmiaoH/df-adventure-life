-- Trade accounts belong to the people who took part or received word.
--@ module=true
local economy=reqscript('internal/resident-contracts/adventure_economy')
local knowledge=reqscript('internal/resident-contracts/npc_knowledge')
local sites=reqscript('internal/resident-contracts/world_sites')
local station=reqscript('internal/resident-contracts/freight_station')
local goods=reqscript('internal/resident-contracts/freight_goods')
local visited,last_tick,activities={},nil,{}

function reset()
    visited,last_tick,activities={},nil,{}
    knowledge.reset()
end

local function name(person)
    local figure=person and df.historical_figure.find(person)
    return figure and dfhack.df2utf(dfhack.translation.translateName(figure.name,true))
end

local function place(id)
    local site=id and df.world_site.find(id)
    return site and dfhack.df2utf(sites.name(site))
end

local function quantity(value)
    return math.tointeger(value or 0) or value
end

local function event_line(event)
    local destination,source=place(event.dest),place(event.source)
    if not destination or not source or not event.good then return end
    local good=goods.label(event.good)
    if event.kind=='contract_confirmed' then
        return ('%s has asked %s to send %s.'):format(destination,source,good)
    end
    if event.kind=='delivery_counted' or event.kind=='receipt_received' then
        return ('%s took in %s of %s. The house still owes %s.'):format(
            destination,quantity(event.count),good,quantity(event.remaining))
    end
    if event.kind=='period_closed' and (event.remaining or 0)>0 then
        return ('%s is still waiting for %s of %s.'):format(destination,quantity(event.remaining),good)
    end
end

local function firsthand(fact,person,event)
    if type(person)~='number' or person<0 or knowledge.account(fact,person) then return end
    knowledge.learn(fact,person,{mode='experienced',tick=event.at,site=event.witness_site or event.dest})
end

function record(event,site)
    if not event.id or not event.at then return end
    local line=event_line(event)
    if not line then return end
    local roles={}
    if event.kind=='contract_confirmed' then
        roles.buyer=event.buyer
    elseif event.kind=='delivery_counted' or event.kind=='receipt_received' then
        roles.clerk=event.clerk or event.receiver
    elseif event.kind=='period_closed' then
        roles.buyer=event.buyer
    end
    local fact=knowledge.publish{key='freight-commerce/'..(event.news_key or event.receipt_id or event.id),
        kind='freight_commerce',topic='trade',title=line,line=line,
        source={origin='extension',id=event.id,trade_story=true,contract=event.contract_id,period=event.period},
        site=event.dest,tick=event.at,
        privacy='public',roles=roles,salience=3}
    if not fact then return end
    local witness=roles.clerk or roles.buyer
    if event.kind~='receipt_received' then firsthand(fact,witness,event) end
    if event.recipient and event.heard_at and site.id==event.heard_at then
        local at=event.arrived or event.at
        local source=witness or event.issuer
        for _,person in ipairs{event.recipient,event.messenger} do
            if person>=0 and source and not knowledge.account(fact,person) then
                knowledge.learn(fact,person,{mode='reported',channel='extension_record',speaker=source,
                    tick=at,site=site.id,key='merchant-letter/'..event.id..'/'..person})
            end
        end
    end
end

local function tavern(person,site)
    local kind=df.abstract_building_type and df.abstract_building_type.INN_TAVERN
    if not kind or not dfhack.buildings.findCivzonesAt then return end
    for _,zone in ipairs(dfhack.buildings.findCivzonesAt(person.pos) or {}) do
        if zone.site_id==site.id and zone.location_id>=0 then
            for _,room in ipairs(site.buildings) do
                if room.id==zone.location_id and room:getType()==kind and not (room.flags.DOES_NOT_EXIST
                        or room.flags.WG_RUINED or room.flags.PWG_RUINED) then return room.id end
            end
        end
    end
end

local function accounts_of(person)
    local entries,contracts={},{}
    for _,entry in ipairs(knowledge.for_actor(person.hist_figure_id)) do
        local source=entry.fact.source
        local key=source.contract and tostring(source.contract)..'/'..tostring(source.period)
        if entry.fact.kind=='freight_commerce' and source.trade_story and entry.account.stance=='occurred'
                and not (key and contracts[key]) then
            entries[#entries+1]=entry
            if key then contracts[key]=true end
            if #entries==3 then break end
        end
    end
    return entries
end

local function participant(entry)
    local unit=entry.unit_id>=0 and df.unit.find(entry.unit_id) or nil
    if not unit and entry.histfig_id>=0 then
        local figure=df.historical_figure.find(entry.histfig_id)
        unit=figure and df.unit.find(figure.unit_id)
    end
    if unit and unit.hist_figure_id>=0 and (entry.histfig_id<0 or unit.hist_figure_id==entry.histfig_id)
            and dfhack.units.isActive(unit) and dfhack.units.isAlive(unit) then return unit end
end

local function relay(event,site,actor,key,now)
    if #event.participants~=2 or event.flags.dismissed or event.spec_flag.monologue or event.spec_flag.shouting then return end
    local a,b=participant(event.participants[0]),participant(event.participants[1])
    if not (a and b and a.id~=actor.id and b.id~=actor.id and station.close(a.pos,b.pos,6)
            and dfhack.maps.canWalkBetween(a.pos,b.pos)) then return end
    local room=tavern(a,site)
    if not room or tavern(b,site)~=room then return end
    local current=#event.turns
    local cursor=activities[key] or {index=0}
    activities[key]=cursor
    for index=cursor.index,current-1 do
        local turn=event.turns[index]
        if turn.type~=df.talk_choice_type.NONE then
            if a.id==turn.speaker or a.hist_figure_id==turn.speaker_hfid then cursor.speaker_a=true end
            if b.id==turn.speaker or b.hist_figure_id==turn.speaker_hfid then cursor.speaker_b=true end
        end
    end
    cursor.index=current
    if cursor.shared or not cursor.speaker_a or not cursor.speaker_b then return end
    for _,speaker in ipairs{a,b} do
        local listener=speaker==a and b or a
        for _,entry in ipairs(accounts_of(speaker)) do
            if entry.learned<=now and knowledge.tell(entry.fact,speaker.hist_figure_id,listener.hist_figure_id,
                    {channel='extension_encounter',site=site.id,tick=now,turn_id=key..'/'..(current-1)}) then
                cursor.shared=true
                return
            end
        end
    end
end

local function wave(event,site)
    if not event.contract_id then return end
    if event.kind=='delivery_counted' or event.kind=='receipt_received' then
        return table.concat({event.kind,event.contract_id,event.period or 1,event.inspected_at or event.at,
            event.clerk or '-',site.id},'/')
    end
end

local function remember_site_reports(site)
    local reports=economy.contract_news(site.id)
    local i=visited[site.id] or 0
    if i>#reports then i=0 end
    local touched={}
    for at=i+1,#reports do
        local event=reports[at]
        local key=wave(event,site)
        if key then touched[key]=true else record(event,site) end
    end
    if next(touched) then
        local groups={}
        for _,event in ipairs(reports) do
            local key=wave(event,site)
            if key and touched[key] then
                local group=groups[key]
                if not group then
                    group={}
                    for k,value in pairs(event) do group[k]=value end
                    group.count=0
                    groups[key]=group
                end
                group.count=group.count+(event.count or 0)
                group.remaining=math.min(group.remaining or math.huge,event.remaining or 0)
                group.id,group.at=event.id,math.max(group.at,event.at)
            end
        end
        for key,group in pairs(groups) do
            group.news_key=key..'/'..group.id
            record(group,site)
        end
    end
    visited[site.id]=#reports
    return #reports>0
end

function observe(actor,site)
    if not (site and actor) then activities={};return end
    local now=df.global.cur_year*403200+df.global.cur_year_tick
    if last_tick==now then return end
    last_tick=now
    if not remember_site_reports(site) then return end
    local alive={}
    for _,activity in ipairs(df.global.world.activities.all) do
        if activity.type==df.activity_entry_type.Conversation then
            for _,event in ipairs(activity.events) do
                if df.activity_event_conversationst:is_instance(event) then
                    local key=('%d/%d'):format(activity.id,event.event_id)
                    alive[key]=true
                    relay(event,site,actor,key,now)
                end
            end
        end
    end
    for key in pairs(activities) do if not alive[key] then activities[key]=nil end end
end

function dialogue(actor,person,site,context)
    if not (actor.hist_figure_id>=0 and person.hist_figure_id>=0) then return end
    local room=tavern(person,site)
    if not station.official(person,site) and not (room and tavern(actor,site)==room) then return end
    remember_site_reports(site)
    local accounts=accounts_of(person)
    if #accounts==0 then return end
    context.add(context.navigation('What trade have you heard about lately?','trade news',function()
        local choices={}
        for _,entry in ipairs(accounts) do
            choices[#choices+1]=context.choice(entry.fact.title,'merchant news',function()
                local listener,_,speaker,c=context.check()
                local source=entry.account.mode=='reported' and name(entry.account.speaker)
                if source and source~='' then
                    context.reply(('I heard it from %s.'):format(source))
                elseif entry.account.mode=='experienced' and entry.fact.roles.clerk==speaker.hist_figure_id then
                    context.reply('I took the count myself.')
                end
                local receipt=context.reply(entry.fact.line)
                if math.type(receipt)=='integer' then
                    knowledge.tell(entry.fact,speaker.hist_figure_id,listener.hist_figure_id,{
                        channel='native_dialogue',site=site.id,
                        turn_id=('%d/%d/report/%d'):format(c.conv_act.id,c.conv_actce.event_id,receipt),
                    })
                end
                context.finish()
            end)
        end
        context.page(choices,context.finish)
    end))
end
