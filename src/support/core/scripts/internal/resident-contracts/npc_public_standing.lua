-- Evidence for public recognition lives separately from individual relationships and native reputation.
--@ module=true
local knowledge=reqscript('internal/resident-contracts/npc_knowledge')
local storage='resident-contracts/npc-public-standing/v1'
local kinds={workshop_supply='work',public_rescue='threats',public_default='work',
    library_preservation='arts',public_performance='arts',public_teaching='arts'}
local work={workshop_supply=true,public_default=true}
local producers,inspectors,recognition_sinks={},{},{}
local authority,state,flushing

local function valid(id) return math.type(id)=='integer' and id>=0 end
local function nonempty(value) return type(value)=='string' and value~='' end
local function now() return df.global.cur_year*403200+df.global.cur_year_tick end

local function load()
    state=state or dfhack.persistent.getWorldData(storage,{records={},keys={},by_fact={},actors={},notices={}})
    state.notices=state.notices or {}
    return state
end

local function save()
    dfhack.persistent.saveWorldData(storage,load())
end

function reset()
    state=nil
end

function register_producer(kind,producer)
    assert(kinds[kind] and type(producer)=='function','Invalid public contribution producer.')
    producers[kind]=producer
end

function register_inspector(kind,inspector)
    assert(kinds[kind] and type(inspector)=='function','Invalid public contribution inspector.')
    inspectors[kind]=inspector
end

function add_recognition_sink(id,sink)
    recognition_sinks[id]=sink
end

function find(id)
    return load().records[id]
end

local function add_index(index,key,id)
    index[key]=index[key] or {}
    index[key][id]=true
end

local function same_role(roles,role,actor)
    local named=roles[role]
    if named==actor then return true end
    if type(named)~='table' then return false end
    for _,person in ipairs(named) do
        if person==actor then return true end
    end
    return false
end

local function award_key(kind,id)
    return kind..'/'..id
end

local function recognized(record,notice_entry)
    local complete,changed=true,false
    local done=notice_entry.ack or {}
    notice_entry.ack=done
    for id,sink in pairs(recognition_sinks) do
        if not done[id] then
            local ok,err=pcall(sink,record,notice_entry.award)
            if ok then
                done[id],changed=true,true
            else
                complete=false
                dfhack.printerr(('Public recognition sink %s: %s'):format(id,tostring(err)))
            end
        end
    end
    return complete,changed
end

local descriptions={workshop_supply='The delivery filled a long-standing workshop shortage.',
    library_preservation='The contribution preserved material people could use at the library.',
    public_performance='Local listeners confirmed the public performance.',
    public_teaching='Local residents confirmed a public benefit from the training.'}

local function wording(record,kind)
    if kind=='correction' then
        return 'A public correction',
            ('They withdrew recognition of %s.'):format(record.label)
    elseif record.kind=='public_default' then
        return 'A public warning about workshop work',
            ('%s repeatedly missed commitments that left local workshops short of supplies.'):format(record.label)
    elseif kind=='civilization' then
        return 'A contribution recognized in the civilization',
            ('Two settlements honored %s.'):format(record.label)
    end
    return 'A contribution recognized in the settlement',
        ('The settlement honored %s.'):format(record.label)
end

function dialogue_line(fact)
    if fact.kind=='public_standing' or fact.kind=='public_correction' then
        local record=find(fact.source.contribution_id)
        if record then
            local _,line=wording(record,fact.source.scope)
            return line
        end
    end
    return fact.line
end

local function publish_award(record,award,people)
    local correction=award.kind=='correction'
    local title,line=wording(record,award.kind)
    local fact=knowledge.publish{key=award.fact_key,kind=correction and 'public_correction' or 'public_standing',
        site=award.site,tick=award.tick,source={origin='extension',contribution_id=record.id,scope=award.kind},
        roles={recognizer=people},privacy='public',title=title,line=line,salience=4,topic=kinds[record.kind],
        details=correction and 'A firsthand check led to this correction.' or descriptions[record.kind]}
    if fact then
        for _,person in ipairs(people) do
            knowledge.learn(fact,person,{mode='experienced',tick=award.tick,site=award.site})
        end
    end
    return fact
end

local function notice(record,award,people)
    load().notices[award.fact_key]={id=record.id,award=award,people=people}
end

local function flush_pending()
    local notices=load().notices
    local keys={}
    for key in pairs(notices) do
        keys[#keys+1]=key
        if #keys==8 then break end
    end
    local changed
    for _,key in ipairs(keys) do
        local item=notices[key]
        local record=find(item.id)
        local allowed=record and (record.status~='revoked' or item.award.kind=='correction')
        local handled,acked
        if allowed and publish_award(record,item.award,item.people) then handled,acked=recognized(record,item) end
        if not allowed or handled then
            notices[key]=nil
            changed=true
        elseif acked then changed=true end
    end
    if changed then save() end
end

function flush()
    if flushing then return end
    flushing=true
    local ok,err=pcall(flush_pending)
    flushing=nil
    if not ok then error(err) end
end

local function settle(record,proof)
    local site=proof.scope.site
    local site_key=award_key('site',site)
    if record.awards[site_key] then return end
    local benefit=record.kind=='public_teaching' and record.receipt.benefit_id and find(tostring(record.receipt.benefit_id))
    if record.kind=='public_teaching' and record.receipt.benefit_id and
            (not benefit or benefit.kind~='workshop_supply' or benefit.status~='confirmed' or
                not benefit.awards[site_key]) then return end
    local first,second
    for _,candidate in pairs(record.verifications) do
        if candidate.scope.site==site and candidate.scope.government==proof.scope.government and
                candidate.scope.civilization==proof.scope.civilization and candidate.scope.culture==proof.scope.culture then
            if candidate.direct and (not first or candidate.observer<first.observer) then first=candidate end
        end
    end
    if not first then return end
    for _,candidate in pairs(record.verifications) do
        if candidate.observer~=first.observer and candidate.scope.site==site and
                candidate.scope.government==first.scope.government and candidate.scope.civilization==first.scope.civilization
                and candidate.scope.culture==first.scope.culture and
                (not second or candidate.observer<second.observer) then second=candidate end
    end
    if not second then return end

    local stamp=now()
    local award={kind='site',site=site,scope=proof.scope,tick=stamp,status='confirmed',
        first=first.observer,second=second.observer,fact_key='public-standing/'..record.id..'/'..site_key}
    record.awards[site_key]=award
    record.status='confirmed'
    local scope=proof.scope
    for _,target in ipairs{{kind='government',id=scope.government},{kind='culture',id=scope.culture}} do
        if valid(target.id) then
            local key=award_key(target.kind,target.id)
            record.awards[key]=record.awards[key] or {kind=target.kind,site=site,scope=scope,tick=stamp,status='confirmed'}
        end
    end

    local nation,previous
    if valid(scope.civilization) and record.kind~='public_default' then
        local key=award_key('civilization',scope.civilization)
        if not record.awards[key] then
            for _,candidate in pairs(record.awards) do
                if candidate.kind=='site' and candidate.site~=site and candidate.scope.civilization==scope.civilization
                        and (candidate.site==record.impact.site or site==record.impact.site)
                        and candidate.first~=award.first and candidate.first~=award.second and
                        candidate.second~=award.first and candidate.second~=award.second and
                        (not previous or candidate.site<previous.site) then previous=candidate end
            end
            -- The affected settlement and the independently confirming settlement
            -- must both belong to this civilization at their respective checks.
            if previous and record.impact.civilization==scope.civilization then
                nation={kind='civilization',site=site,scope=scope,tick=stamp,status='confirmed',
                    sites={previous.site,site},fact_key='public-standing/'..record.id..'/'..key}
                record.awards[key]=nation
            end
        end
    end
    notice(record,award,{award.first,award.second})
    if nation then notice(record,nation,{previous.first,previous.second,award.first,award.second}) end
    save()
    flush()
end

function record_contribution(spec)
    local producer=type(spec)=='table' and producers[spec.kind]
    local fact=producer and knowledge.find(spec.fact_key)
    if not authority or not fact or fact.privacy~='public' or fact.source.origin=='unverified' or
            not valid(spec.actor) or type(spec.role)~='string' or not same_role(fact.roles,spec.role,spec.actor) or
            not valid(spec.site) or fact.site~=spec.site or type(spec.receipt)~='table' then return nil,'unqualified_fact' end
    local receipt=producer(fact,spec)
    if type(receipt)~='table' or not nonempty(receipt.key) then return nil,'unverified_contribution' end
    local key=table.concat({spec.kind,spec.actor,spec.role,receipt.key},'/')
    local data=load()
    local id=data.keys[key]
    if id then
        if data.records[id].status~='revoked' then
            add_index(data.by_fact,fact.key,id)
            save()
        end
        return data.records[id]
    end
    local scope=authority.scope(spec.site)
    local identity=authority.subject(spec.actor,spec.public_identity)
    if not scope or not identity or not nonempty(identity.label) then return nil,'unconfirmed_scope_or_identity' end
    data.sequence=(data.sequence or 0)+1
    local record={id=tostring(data.sequence),fact_key=fact.key,kind=spec.kind,role=spec.role,actor=spec.actor,
        identity=identity.id,label=identity.label,receipt=receipt,impact=scope,tick=fact.tick,
        awards={},verifications={},status='pending'}
    data.records[record.id],data.keys[key]=record,record.id
    add_index(data.by_fact,fact.key,record.id)
    add_index(data.actors,tostring(spec.actor),record.id)
    save()
    return record
end

local function mark(record,proof,key,direct,scope)
    local index=table.concat({scope.site,proof.observer,scope.government or '-',scope.civilization or '-',
        scope.culture or '-'},'/')
    local previous=record.verifications[index]
    if previous and (previous.direct or not direct) then return end
    record.verifications[index]={observer=proof.observer,tick=now(),scope=scope,key=key,direct=direct}
    save()
    settle(record,record.verifications[index])
    return record
end

local function account_proof(record,proof,fact)
    local account=proof.turn_id and knowledge.account_at_turn(fact,proof.observer,proof.turn_id) or
        knowledge.account(fact,proof.observer)
    if not account or account.stance~='occurred' or account.site~=proof.site or
            account.tick<record.tick or proof.turn_id and account.turn_id~=proof.turn_id then return end
    if account.mode=='witnessed' or account.mode=='experienced' then
        return 'account/'..fact.key..'/'..account.tick,true
    end
    if account.mode~='reported' or account.confidence<50 or account.speaker==record.actor or not account.grounded then return end
    local turn=account.turn_id
    if type(turn)=='string' and (account.channel=='native_turn' and turn:match('^%d+/%d+/%d+$') or
            account.channel=='native_dialogue' and turn:match('^%d+/%d+/report/%d+$')) and
            authority.dialogue(account) then
        return 'heard/'..turn,false
    end
end

function add_verification(id,proof)
    local record=find(id)
    if not authority or not record or record.status=='revoked' or type(proof)~='table' or
            not valid(proof.observer) or proof.observer==record.actor or not valid(proof.site) then return end
    if record.kind=='public_default' and (proof.site~=record.impact.site or
            not same_role({affected=record.receipt.beneficiaries},'affected',proof.observer)) then return end
    local scope=authority.resident(proof.observer,proof.site)
    if not scope then return end
    local key,direct
    if proof.mode=='account' then
        local fact=knowledge.find(proof.fact_key or record.fact_key)
        if not fact or fact.privacy~='public' or fact.source.origin=='unverified' then return end
        local same=load().by_fact[fact.key]
        if not (same and same[id]) and fact.source.public_contribution_key~=record.receipt.key then return end
        key,direct=account_proof(record,proof,fact)
    elseif proof.mode=='inspection' and inspectors[record.kind] then
        key=inspectors[record.kind](record,proof)
        direct=true
    end
    if not nonempty(key) then return end
    return mark(record,proof,key,direct,scope)
end

local function retract(record,site,observer,when,parent)
    if record.status=='pending' then
        record.status='revoked'
        save()
        return record
    end
    local people={}
    local correction={kind='correction',site=site,tick=now(),observer=observer,parent=parent,
        fact_key='public-standing/'..record.id..'/correction'}
    if not parent or knowledge.account(record.fact_key,observer) then people[1]=observer end
    record.status,record.correction='revoked',correction
    for _,award in pairs(record.awards) do
        award.status='revoked'
    end
    notice(record,correction,people)
    save()
    if not parent then
        for _,award in pairs(record.awards) do
            if award.fact_key then
                local statement=knowledge.find(award.fact_key)
                if statement then
                    knowledge.learn(statement,observer,{mode='witnessed',stance='denied',when=when,
                        tick=correction.tick,site=site,key=correction.fact_key})
                end
            end
        end
    end
    flush()
    return record
end

function correct(id,proof)
    local record=find(id)
    if not authority or not record or record.status=='revoked' or type(proof)~='table' or
            not valid(proof.observer) or proof.observer==record.actor then return end
    local fact=knowledge.find(proof.fact_key or record.fact_key)
    local same=fact and load().by_fact[fact.key]
    local account=fact and knowledge.account(fact,proof.observer)
    if not same or not same[id] or not account or account.stance~='denied' or
            (account.mode~='witnessed' and account.mode~='experienced') or account.when<record.tick or
            not authority.resident(proof.observer,account.site) then return end
    return retract(record,account.site,proof.observer,account.when)
end

function correct_from_parent(child_id,parent_id)
    local child,parent=find(tostring(child_id)),find(tostring(parent_id))
    if not child or child.kind~='public_teaching' or child.status=='revoked' or not child.receipt.benefit_id or
            tostring(child.receipt.benefit_id)~=tostring(parent_id) or not parent or parent.kind~='workshop_supply' or
            parent.status~='revoked' or not parent.correction or child.impact.site~=parent.impact.site then return end
    local proof=parent.correction
    return retract(child,proof.site,proof.observer,proof.tick,parent.id)
end

local function arrived(fact,person,account)
    for id in pairs(load().by_fact[fact.key] or {}) do
        local evidence={observer=person,site=account.site,mode='account',fact_key=fact.key,turn_id=account.turn_id}
        if account.stance=='denied' then correct(id,evidence) else add_verification(id,evidence) end
    end
end

function bind(world_authority)
    authority=world_authority
    knowledge.add_account_sink('npc_public_standing',arrived)
end

function for_actor(hfid)
    local rows={}
    for id in pairs(load().actors[tostring(hfid)] or {}) do rows[#rows+1]=find(id) end
    table.sort(rows,function(a,b) return tonumber(a.id)<tonumber(b.id) end)
    return rows
end

function for_observer(hfid)
    local rows={}
    for _,entry in ipairs(knowledge.for_actor(hfid)) do
        local id=entry.fact.source.contribution_id
        if entry.fact.kind=='public_standing' or entry.fact.kind=='public_correction' then
            local record=find(id)
            if record then rows[#rows+1]={record=record,fact=entry.fact,account=entry.account} end
        end
    end
    return rows
end

function is_public_fact(fact)
    return fact.kind:match('^public_') or fact.kind:match('^art_public_') or load().by_fact[fact.key]~=nil
end

function visible_speaker(fact,hfid)
    local subject=authority and is_public_fact(fact) and authority.subject(hfid)
    return subject and subject.label or nil
end

function public_role(fact,role)
    for id in pairs(load().by_fact[fact.key] or {}) do
        local record=find(id)
        if record and record.role==role and record.status=='confirmed' then return record.label end
    end
end

function knows_withdrawal(fact,hfid)
    local record=fact.kind=='public_standing' and find(fact.source.contribution_id)
    local correction=record and record.correction
    local learned=correction and knowledge.account(correction.fact_key,hfid)
    return learned and learned.stance=='occurred' and learned.confidence>=50 or false
end

function score(observer,actor,site)
    if not authority or observer==actor or not valid(site) then return 0 end
    local identity=authority.subject(actor)
    if not identity then return 0 end
    local score=0
    for _,record in ipairs(for_actor(actor)) do
        local award=record.awards[award_key('site',site)]
        local known=award and knowledge.account(award.fact_key,observer)
        local grounded=known and (known.mode=='witnessed' or known.mode=='experienced' or
            known.mode=='reported' and known.grounded)
        if record.identity==identity.id and record.status=='confirmed' and work[record.kind] and known and
                known.stance=='occurred' and grounded and known.confidence>=50 then
            score=score+(record.kind=='public_default' and -4 or 4)
        end
    end
    return math.max(-8,math.min(8,score))
end
