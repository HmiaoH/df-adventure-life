-- World facts and individual accounts have separate keys and lifetimes.
--@ module=true
local storage='resident-contracts/npc-knowledge/v1'
local origins={native=true,extension=true,unverified=true}
local privacy={public=true,participants=true,confidential=true}
local channels={native_dialogue=true,native_turn=true,extension_encounter=true}
local strength={experienced=5,witnessed=5,reported=3,simulated=2,inferred=1,invented=0}
local defaults={experienced=100,witnessed=100,reported=65,simulated=70,inferred=40,invented=25}
local data
local account_sinks={}

local function id(value)
    return math.type(value)=='integer' and value>=0
end

local function stamp()
    return df.global.cur_year*403200+df.global.cur_year_tick
end

local function load()
    data=data or dfhack.persistent.getWorldData(storage,{facts={},people={}})
    return data
end

local function save()
    dfhack.persistent.saveWorldData(storage,load())
end

function reset()
    data=nil
end

function find(key)
    return load().facts[key]
end

local function collect_people(roles,allow)
    local people={}
    local function add(hfid)
        if id(hfid) then people[tostring(hfid)]=true end
    end
    for _,value in pairs(roles) do
        if type(value)=='table' then
            for _,hfid in ipairs(value) do add(hfid) end
        else add(value) end
    end
    for _,hfid in ipairs(allow or {}) do add(hfid) end
    return people
end

function publish(spec)
    if type(spec)~='table' or type(spec.key)~='string' or spec.key=='' or type(spec.kind)~='string' or
            type(spec.roles)~='table' or type(spec.source)~='table' or not origins[spec.source.origin] or
            not privacy[spec.privacy] or type(spec.title)~='string' or type(spec.line)~='string' then return end
    local source=spec.source
    local key=source.origin=='native' and id(source.history_event_id) and ('history/'..source.history_event_id) or spec.key
    local previous=find(key)
    if previous then return previous,false end
    local fact={key=key,kind=spec.kind,tick=spec.tick or stamp(),site=spec.site,roles=spec.roles,source=source,
        privacy=spec.privacy,allowed=collect_people(spec.roles,spec.allow),salience=spec.salience or 1,
        topic=spec.topic,title=spec.title,line=spec.line,details=spec.details,details_owner=spec.details_owner,
        claim=spec.claim}
    load().facts[key]=fact
    save()
    return fact,true
end

local function page(fact,hfid,create)
    local key=tostring(hfid)
    local people=load().people
    if not people[key] and create then people[key]={} end
    local records=people[key]
    if records and not records[fact.key] and create then records[fact.key]={seen={},history={}} end
    return records and records[fact.key]
end

function account(fact,hfid)
    if type(fact)=='string' then fact=find(fact) end
    local record=fact and page(fact,hfid)
    return record and record.current
end

function account_at_turn(fact,hfid,turn)
    if type(fact)=='string' then fact=find(fact) end
    local record=fact and page(fact,hfid)
    if not record or not turn then return end
    for i=#record.history,1,-1 do
        local receipt=record.history[i]
        if receipt.turn_id==turn then return receipt end
    end
end

function add_account_sink(name,sink)
    account_sinks[name]=sink
end

local function known(fact,person)
    return fact.privacy=='public' or fact.allowed[tostring(person)] or account(fact,person)~=nil
end

-- A trusted owner can admit a newly authorized recipient after a real
-- private conversation. Permission alone grants no account or journal line.
function permit(fact,hfid)
    if not fact or not id(hfid) or find(fact.key)~=fact then return false end
    local key=tostring(hfid)
    if fact.allowed[key] then return false end
    fact.allowed[key]=true
    save()
    return true
end

local function compare(account,prior)
    if not prior then return true end
    local after,before=strength[account.mode],strength[prior.mode]
    if account.stance~=prior.stance then
        if after<before or (after==before and account.when<prior.when) then return false end
        if after==before and after<strength.witnessed and account.confidence<=prior.confidence then return false end
        return true
    end
    return after>before or after==before and (account.grounded and not prior.grounded or
        account.confidence>prior.confidence and (not prior.grounded or account.grounded))
end

local function remember(fact,hfid,entry,key)
    local record=page(fact,hfid,true)
    if record.seen[key] then return record.current,false end
    record.seen[key]=true
    if not record.first_known then
        record.first_known=entry.tick
        for _,receipt in ipairs(record.history) do record.first_known=math.min(record.first_known,receipt.tick) end
    elseif entry.tick<record.first_known then record.first_known=entry.tick end
    local prior=record.current
    if compare(entry,prior) then
        if prior and prior.stance~=entry.stance then
            entry.corrected=prior.mode
            entry.surprised=prior.confidence>=50 and strength[entry.mode]>=strength.witnessed or nil
        end
        record.current=entry
    elseif prior and prior.stance~=entry.stance then entry.disputed=true end
    record.history[#record.history+1]=entry
    if #record.history>12 then table.remove(record.history,1) end
    save()
    for name,sink in pairs(account_sinks) do
        local ok,err=pcall(sink,fact,hfid,entry)
        if not ok then dfhack.printerr(('NPC account sink %s: %s'):format(name,tostring(err))) end
    end
    return entry,true
end

function learn(fact,hfid,proof)
    if not fact or find(fact.key)~=fact or not id(hfid) or type(proof)~='table' then return end
    local mode=proof.mode
    if not strength[mode] or (mode=='invented' and fact.source.origin~='unverified') or
            (mode=='reported' and proof.channel~='native_rumor' and proof.channel~='extension_record') or
            (mode=='simulated' and fact.source.origin~='extension') then return end
    if mode=='experienced' and not fact.allowed[tostring(hfid)] then return end
    if (mode=='inferred' or mode=='simulated' or mode=='reported') and not known(fact,hfid) then return end
    local when=proof.when or fact.tick
    local stance=proof.stance or 'occurred'
    if stance~='occurred' and stance~='denied' then return end
    local source=mode=='reported' and proof.speaker or nil
    local reported=mode=='reported'
    local entry={mode=mode,stance=stance,when=when,tick=proof.tick or stamp(),site=proof.site or fact.site,
        confidence=math.min(100,math.max(0,proof.confidence or defaults[mode])),
        origin=not reported and hfid or source, speaker=source,hop=reported and 1 or 0,
        channel=proof.channel,turn_id=proof.turn_id,listener=hfid,path={hfid}}
    -- A native rumor can tell us someone knows it without identifying who told them.
    return remember(fact,hfid,entry,proof.key or table.concat({mode,stance,when,source or '-'},'/'))
end

local function actual_contact(contact)
    local turn=contact and contact.turn_id
    return type(turn)=='string' and (contact.channel=='native_turn' and turn:match('^%d+/%d+/%d+$') or
        contact.channel=='native_dialogue' and turn:match('^%d+/%d+/report/%d+$')) or false
end

local function firsthand_line(account)
    return account.mode=='experienced' or account.mode=='witnessed' or account.grounded==true
end

function can_tell(fact,speaker,listener,contact)
    if not fact or not id(speaker) or not id(listener) or speaker==listener or not known(fact,listener) then return false end
    local source=account(fact,speaker)
    if not source or source.hop>=5 or source.confidence<25 then return false end
    for _,person in ipairs(source.path) do if person==listener then return false end end
    local prior=account(fact,listener)
    if prior and prior.stance==source.stance and (prior.origin==source.origin or strength[prior.mode]>=strength.witnessed) then
        return prior.mode=='reported' and not prior.grounded and firsthand_line(source) and
            actual_contact(contact)~=false
    end
    return true
end

function tell(fact,speaker,listener,contact)
    if not contact or not channels[contact.channel] or
            (contact.channel=='native_turn' and contact.turn_id==nil) or not can_tell(fact,speaker,listener,contact) then return end
    local source=account(fact,speaker)
    local path={table.unpack(source.path)}
    path[#path+1]=listener
    local entry={mode='reported',stance=source.stance,when=source.when,tick=contact.tick or stamp(),site=contact.site,
        confidence=math.min(source.confidence-12,contact.confidence or 85),origin=source.origin,
        speaker=speaker,listener=listener,hop=source.hop+1,path=path,channel=contact.channel,turn_id=contact.turn_id,
        grounded=actual_contact(contact) and firsthand_line(source) or nil,
        speaker_label=type(contact.speaker_label)=='string' and contact.speaker_label or nil}
    local key=table.concat({entry.grounded and 'verified-report' or 'report',speaker,source.origin or '-',entry.stance,entry.when},'/')
    return remember(fact,listener,entry,key)
end

function for_actor(hfid)
    local rows={}
    for key,record in pairs(load().people[tostring(hfid)] or {}) do
        local fact=find(key)
        if fact and record.current then
            local learned=record.first_known
            if not learned then
                learned=record.current.tick
                for _,receipt in ipairs(record.history or {}) do learned=math.min(learned,receipt.tick) end
            end
            rows[#rows+1]={fact=fact,account=record.current,learned=learned}
        end
    end
    table.sort(rows,function(a,b)
        if a.account.tick~=b.account.tick then return a.account.tick>b.account.tick end
        return a.fact.key<b.fact.key
    end)
    return rows
end
