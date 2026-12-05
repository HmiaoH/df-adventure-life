-- Art sources publish facts once; credit and personal knowledge remain separate.
--@ module=true
local function script(name) return reqscript('internal/resident-contracts/'..name) end
local function shared() return script('npc_knowledge') end
local function valid(id) return math.type(id)=='integer' and id>=0 end
local function hx(unit) return unit and valid(unit.hist_figure_id) and unit.hist_figure_id or nil end
local function stamp(year,tick) return year*403200+tick end
local function here(actor)
    local site=script('world_sites').local_site(actor)
    return site and site.id
end

function disclosed(listener,speaker,kind)
    local rows={}
    for _,row in ipairs(shared().for_actor(listener)) do
        if row.fact.kind==kind and row.fact.roles.speaker==speaker and row.account.grounded and
                row.account.stance=='occurred' then rows[#rows+1]=row.fact end
    end
    return rows
end

local function publish(spec,experienced,witnesses,mode)
    spec.topic='arts'
    spec.salience=spec.salience or 2
    spec.privacy=spec.privacy or 'public'
    local api=shared()
    local fact=api.publish(spec)
    if not fact then return end
    for _,hfid in ipairs(experienced or {}) do api.learn(fact,hfid,{mode=mode or 'experienced'}) end
    for _,hfid in ipairs(witnesses or {}) do api.learn(fact,hfid,{mode='witnessed'}) end
    return fact
end

local function caption(work)
    return work.title~='' and dfhack.df2utf(work.title) or 'Written work'
end

function authored(actor,work,item,site,origin)
    local id=hx(actor)
    if not id or not work or work.author~=id or not valid(work.id) then return end
    local title=caption(work)
    if not site and origin~='native' then site=here(actor) end
    return publish({key='art/work/'..work.id,kind='art_work',site=site,roles={author=id},
        source={origin=origin or 'extension',work_id=work.id,item_id=item and item.id,form_id=work.poetic_form},
        title=title,line=('The work %s was written.'):format(title)}, {id})
end

function copied(actor,item,contents,source_item)
    local id=hx(actor)
    if not (id and item and valid(item.id)) then return end
    for _,work_id in ipairs(contents) do
        local work=df.written_content.find(work_id)
        if work then
            local title=caption(work)
            publish({key=('art/copy/%d/%d'):format(item.id,work.id),kind='art_copy',site=here(actor),
                roles={author=valid(work.author) and work.author or nil,scribe=id},
                source={origin='extension',work_id=work.id,item_id=item.id,source_item=source_item},
                title=title,line=('A physical copy of %s was transcribed.'):format(title)}, {id})
        end
    end
end

function performance_key(activity,event)
    return ('art/performance/%d/%d'):format(activity,event)
end

function performance(native,performers,listeners)
    local kinds=df.performance_event_type
    local story=native.kind==kinds.STORYTELLING_EVENT
    local family,i
    if native.kind==kinds.POETRY_RECITAL then family,i='poetic',1
    elseif native.kind==kinds.MUSIC_RECITAL then family,i='musical',2
    elseif native.kind==kinds.DANCE then family,i='dance',3 end
    if not story and not family then return end
    local ids,by_id,bypart={},{},{}
    local types=df.performance_participant_type
    local role_names=types and {[types.POEM_RECITER]='poet',[types.MUSICAL_VOICE]='musician',
        [types.DANCER]='dancer',[types.STORYTELLER]='storyteller'} or {}
    for _,entry in ipairs(performers) do
        if not by_id[entry.figure] then
            ids[#ids+1]=entry.figure
            by_id[entry.figure]=true
        end
        local name=role_names[entry.type]
        if name then
            bypart[name]=bypart[name] or {}
            local known=false
            for _,id in ipairs(bypart[name]) do if id==entry.figure then known=true;break end end
            if not known then bypart[name][#bypart[name]+1]=entry.figure end
        end
    end
    if #ids==0 then return end
    table.sort(ids)
    local title=native.title
    local work=valid(native.piece) and df.written_content.find(native.piece)
    local form_id=family and native.forms and native.forms[i]
    if not valid(form_id) and family then form_id=work and valid(work.poetic_form) and work.poetic_form or native.form end
    local original=story and valid(native.form) and df.history_event.find(native.form)
    local line=(story and 'Someone told %s.' or 'There was a performance of %s.'):format(title)
    local public_identities
    if valid(native.public_venue) then
        local subjects,names={},{}
        local world=script('public_standing_world')
        for _,id in ipairs(ids) do
            local actor=world.subject(id)
            if actor then subjects[tostring(id)]=actor.id or -1;names[#names+1]=actor.label end
        end
        if #names==#ids then
            public_identities=subjects
            line=('%s performed %s at the tavern.'):format(table.concat(names,', '),title)
        end
    end
    return publish({key=performance_key(native.activity,native.event),kind=story and 'art_story' or 'art_performance',
        site=native.site,tick=stamp(native.completed_year,native.completed_tick),salience=3,
        roles={author=work and valid(work.author) and work.author or nil,performers=ids,audience=listeners,
            poet=bypart.poet,musician=bypart.musician,dancer=bypart.dancer,
            storyteller=story and ids[1] or nil},
        source={origin='native',activity_id=native.activity,native_event_id=native.event,
            incident_id=native.incident,depicted_event_id=original and original.id or nil,work_id=work and work.id or nil,
            form_family=family,form_id=valid(form_id) and form_id or nil,public_identities=public_identities},
        title=title,line=line},ids,listeners)
end

function reading_key(id,receipt)
    if valid(receipt.activity) and valid(receipt.event) then
        return ('art/read/%d/%d/%d/activity/%d/%d'):format(id,receipt.item,receipt.work,receipt.activity,receipt.event)
    elseif valid(receipt.report) then
        return ('art/read/%d/%d/%d/report/%d/%d'):format(id,receipt.item,receipt.work,receipt.report,stamp(receipt.year,receipt.tick))
    end
end

function read(actor,receipt,copy,observer)
    local id=hx(actor)
    if not (id and valid(receipt.item) and valid(receipt.work)) then return end
    local key=reading_key(id,receipt)
    local work=key and df.written_content.find(receipt.work)
    if not work then return end
    local title=caption(work)
    local verified_observer=copy and copy.donor==observer and receipt.checkout and receipt.checkout.observer==observer and observer
    return publish({key=key,kind='art_reading',site=receipt.site,tick=stamp(receipt.year,receipt.tick),
        roles={reader=id,author=valid(work.author) and work.author or nil,scribe=copy and copy.scribe},
        source={origin='native',item_id=receipt.item,work_id=receipt.work,activity_id=receipt.activity,
            native_event_id=receipt.event,report_id=receipt.report,library_id=receipt.library,
            bookcase_id=receipt.checkout and receipt.checkout.bookcase or nil},
        title=title,line=('Someone read a copy of %s.'):format(title)}, {id}, {verified_observer})
end

function donation(actor,copy,shelved)
    local id=hx(actor)
    if not id or copy.donor~=id or not valid(copy.item) then return end
    local fact=publish({key='art/donation/'..copy.item,kind='art_donation',site=copy.site,tick=stamp(copy.year,copy.tick),
        roles={donor=id,author=copy.author,scribe=copy.scribe},
        source={origin='extension',item_id=copy.item,library_id=copy.library,bookcase_id=copy.bookcase,source_item=copy.source},
        title=copy.title,line=('A copy of %s was given to the library.'):format(copy.title)}, {id})
    if shelved then script('npc_evolution').signal(copy.site,'arts-reading','new_library_copy') end
    return fact
end

local function native_talk()
    local g=df.global.game
    local conversation=g and g.main_interface.adventure.conversation
    local act=conversation and conversation.conv_act
    return act and act.id
end

function disclose(actor,reader,copy)
    local fact=donation(actor,copy)
    if fact and hx(reader) then
        shared().tell(fact,hx(actor),hx(reader),{channel='native_dialogue',site=here(actor),turn_id=native_talk()})
    end
    return fact
end

function tell_performance(actor,listener,native)
    local speaker,recipient=hx(actor),hx(listener)
    local fact=speaker and recipient and shared().find(performance_key(native.activity,native.event))
    if fact then return shared().tell(fact,speaker,recipient,{channel='native_dialogue',site=here(actor),turn_id=native_talk()}) end
end

function thanked(actor,reader,copy,staff,goodwill)
    local donor=hx(actor)
    local recipient=hx(reader)
    local api=shared()
    local placement=api.find('art/donation/'..copy.item)
    if not (donor and recipient and placement and api.account(placement,recipient)) then return end
    return publish({key=('art/donation/%d/thanks/%d'):format(copy.item,recipient),
        kind='art_library_thanks',site=here(actor),privacy=staff and 'public' or 'participants',
        roles={donor=donor,reader=recipient,librarian=staff and recipient or nil},
        source={origin='extension',item_id=copy.item,library_id=copy.library,credit=not staff and goodwill or nil},
        title=copy.title,line=('A reader thanked the donor of %s.'):format(copy.title)}, {donor,recipient})
end

local loan_lines={
    borrow='A copy of %s was borrowed.', set_loan_date='A return date was agreed for %s.',
    extend_loan='The lender allowed more time to return %s.', grace='The lender reminded the borrower about %s.',
    overdue='The lender raised the missed return date for %s.',
    report_loss='The borrower reported that they could not produce %s.',
    return_current='The original copy of %s was returned on time.',
    return_open='The original copy of %s was returned.', return_grace='The original copy of %s was returned during the grace period.',
    return_late='The original copy of %s was returned late.',
    give_replacement='The lender accepted a replacement copy for %s.',
    give_compensation='The lender accepted goods as compensation for %s.',
}

function loan(actor,lender,record,index,phase,site,original_status)
    local borrower,owner=hx(actor),hx(lender)
    if not (borrower and owner and owner==record.lender and valid(record.item) and loan_lines[phase]) then return end
    local settled=record.returned or record.settled or {}
    local key=('art/loan/%d/%d/%d/%d/%s'):format(borrower,owner,record.item,index,phase)
    if (phase=='grace' or phase=='overdue') and record.due then key=key..'/'..record.due end
    local exchanged=phase=='borrow' or phase:match('^return_') or phase:match('^give_')
    return publish({key=key,kind='book_loan_'..phase,site=site,privacy='confidential',
        roles={borrower=borrower,lender=owner},allow={borrower,owner},
        source={origin='extension',item_id=record.item,loan_index=index,
            due_tick=record.due,grace_until=record.grace_until,settlement_item=settled.item,credit=settled.credit,
            status=original_status},
        title=record.title,line=loan_lines[phase]:format(record.title)}, {borrower,owner},nil,exchanged and 'experienced' or 'simulated')
end

function tell_memory(npc,listener,memory)
    local speaker,recipient=hx(npc),hx(listener)
    if not (speaker and recipient and memory) then return end
    local key=memory.episode
    if key and key:match('^performance/%d+/%d+$') then key='art/'..key end
    local fact=key and shared().find(key)
    if not fact and memory.kind=='reading' then
        for _,entry in ipairs(shared().for_actor(speaker)) do
            local f=entry.fact
            if f.kind=='art_reading' and f.roles.reader==speaker and f.source.work_id==memory.work
                    and f.source.item_id==memory.object and f.tick==memory.time then
                if fact then return end
                fact=f
            end
        end
    end
    if fact then return shared().tell(fact,speaker,recipient,{channel='native_dialogue',site=here(npc),turn_id=native_talk()}) end
end

-- Old NPC arts receipts are usable at the moment a participant speaks.
-- Rebuild only that episode and only from its original native evidence.
function from_spoken_receipt(record,npc)
    local actor=hx(npc)
    local payload=record.payload
    if record.kind=='performance' then
        if shared().find(performance_key(payload.activity,payload.event)) then return end
        local roles,heard,found={},{},false
        for _,proof in ipairs(record.evidence) do
            if proof.mode=='witnessed' and proof.activity_id==payload.activity then
                if proof.kind=='performed' then roles[#roles+1]={figure=proof.actor}
                elseif proof.kind=='attended_performance' then heard[#heard+1]=proof.actor end
                found=found or proof.actor==actor
            end
        end
        if found then
            return performance({activity=payload.activity,event=payload.event,kind=payload.performance_kind,piece=payload.work,
                form=payload.form,title=payload.title or 'a performance',incident=payload.incident,site=record.site,
                completed_year=record.created_tick//403200,completed_tick=record.created_tick%403200},roles,heard)
        end
    elseif record.kind=='reading' then
        for _,proof in ipairs(record.evidence) do
            if proof.kind=='read_physical_copy' and proof.mode=='witnessed' and proof.actor==actor then
                local receipt={item=payload.item,work=payload.work,site=record.site,library=payload.library,
                    year=proof.tick//403200,tick=proof.tick%403200,activity=proof.activity_id,event=proof.event_id}
                if not shared().find(reading_key(actor,receipt)) then return read(npc,receipt,{scribe=payload.scribe}) end
                break
            end
        end
    end
end

function performed_for(listener,performer_id)
    local out={}
    if not valid(listener) or not valid(performer_id) then return out end
    for _,entry in ipairs(shared().for_actor(listener)) do
        local fact=entry.fact
        if fact.kind=='art_performance' and entry.account.mode=='reported' then
            for _,id in ipairs(fact.roles.performers or {}) do
                if id==performer_id then out[#out+1]=fact;break end
            end
        end
    end
    return out
end
