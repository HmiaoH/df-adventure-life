--@ module=true
local overlay = require('plugins.overlay')
local gui = require('gui')
local widgets = require('gui.widgets')
local native_conversation=reqscript('internal/resident-contracts/native_conversation')
local barter_items=reqscript('internal/resident-contracts/barter_items')
local loaded,gate=pcall(reqscript,'internal/resident-contracts/social_gate')
if not loaded or not gate or not gate.can_transact then
    gate={can_respond=function() return true end,can_offer=function() return true end,
        can_transact=function() return true end,line=function() return '' end}
end
local can_interact=gate.can_interact or gate.can_offer
local feedback=reqscript('internal/resident-contracts/feedback')
local sites=reqscript('internal/resident-contracts/world_sites')
local speakers=reqscript('internal/resident-contracts/resident_speakers')
local disposition=reqscript('internal/resident-contracts/resident_disposition')
local components=reqscript('internal/resident-contracts/components')
local pack_exchange=components.enabled('transport') and reqscript('internal/resident-contracts/pack_exchange')
local interaction=components.enabled('interaction')
local function resident_script(name)
    return interaction and reqscript('internal/resident-contracts/'..name)
end
local quests=resident_script('quests')
local leads=resident_script('conversation_leads')
local rumors=resident_script('rumors')
local npc_residents=resident_script('npc_residents')
local workshop=components.enabled('work') and reqscript('internal/resident-contracts/workshop_conversation')
local books=resident_script('books')
local market=resident_script('book_market')
local bard=resident_script('bard')
local learning=resident_script('learning')
local manuscripts=resident_script('manuscript_learning')
local library=resident_script('library_learning')
local library_reading=resident_script('library_reading')
local reader_history=resident_script('library_reader_history')
local npc_craft=resident_script('npc_craft')
local npc_art=resident_script('npc_art_events')
local memories=resident_script('resident_memories')
local beliefs=resident_script('resident_beliefs')
local introductions=resident_script('family_introductions')
local quest_news=resident_script('quest_news')
local news=resident_script('resident_news')
local native_news=resident_script('native_news')
local volunteering=resident_script('resident_volunteering')
local journeys=resident_script('journeys')
local skills=resident_script('resident_skills')
local lessons=resident_script('skill_lessons')

-- The original UI owns the choice vector and renders these captions and
-- shortcuts. Keep the first vanilla row intact (advtools also monitors it).
local session
local all_event_key
local gated_troupes
local pending_followup
local barter_generation=0
local closing_barter=false
local dispatching_barter,ground_pending
owned = owned or {}
local function main() return reqscript('resident-contracts') end
local function utf(s) return utf8.len(s) and s or dfhack.df2utf(s) end
local function native(s) return dfhack.utf2df(s) end
local addr,free_display=native_conversation.address,native_conversation.free_display
local say,social_partner=native_conversation.say,native_conversation.partner
local function tagged(row) return native_conversation.tagged(row,owned) end
local function discard(c) native_conversation.discard(c,owned) end

notify=reqscript('internal/resident-contracts/feedback').notify

local function conversation_report(c,id)
    if math.type(id)=='integer' then
        return ('%d/%d/report/%d'):format(c.conv_act.id,c.conv_actce.event_id,id)
    end
end

-- While browsing a child menu, keep the original display rows in order.
-- The activity and its real talk choices never move. Restore on Back; if DF
-- rebuilt the menu or ended the conversation, release only the detached views.
local function release_parked(c)
    if not parked then return end
    local saved=parked
    parked=nil
    for _,row in ipairs(saved.rows) do
        if c then c.conv_choice_info:insert('#',row) else free_display(row) end
    end
    if c then
        c.conv_string_filter=saved.parent_filter
        c.choice_scroll_position=saved.parent_scroll
    end
end

local function restore_troupes(c)
    if not gated_troupes then return end
    for _,entry in ipairs(gated_troupes.rows) do
        if c then c.conv_choice_info:insert(math.min(entry.index,#c.conv_choice_info),entry.row)
        else free_display(entry.row) end
    end
    gated_troupes=nil
end

local function gate_troupes(c,book,adv,npc,event,menu)
    if not learning then return end
    for i=#c.conv_choice_info-1,0,-1 do
        local row=c.conv_choice_info[i]
        local kind=row.choice and row.choice.type
        if kind and (kind==df.talk_choice_type.AskToJoinTroupe or kind==df.talk_choice_type.InviteToJoinTroupe) and
                (not npc or not learning.troupe_known(book,adv,npc,row.choice)) then
            gated_troupes=gated_troupes or {event=event,menu=menu,rows={}}
            table.insert(gated_troupes.rows,1,{index=i,row=row})
            c.conv_choice_info:erase(i)
        end
    end
    if gated_troupes and #c.conv_choice_info>0 then
        gated_troupes.first=addr(c.conv_choice_info[0])
    end
end

local function choice(text, words, run, intent)
    return {text=text,words=words,run=run,intent=intent}
end
local function navigation(text,words,run)
    local row=choice(text,words,run)
    row.navigation=true
    return row
end
local function page(rows, back)
    session.event_root=false
    session.page,session.back=rows,back
    session.new_page=true
    session.dirty=true
end
local function finish()
    session.speaker,session.page,session.back,session.social=nil,nil,nil,nil
    session.help,session.volunteer,session.followup=nil,nil,nil
    session.followup_relay=nil
    session.dirty=true
end

local function interlocutor(a,b)
    local c=df.global.game.main_interface.adventure.conversation
    if not c.open or not c.conv_actce then return end
    local u
    if session.social then u=social_partner(c,a) else u=leads.addressed(c.conv_actce,a,quests.partners(a,b)) end
    if u and u.id==session.unit and u.hist_figure_id==session.speaker then return u end
end
local function check()
    local a = assert(dfhack.world.getAdventurer(),'Return to the local map.')
    local b = assert(main().get_book(a))
    local npc = assert(interlocutor(a,b),'Your conversation partner has changed.')
    local allowed,state=can_interact(npc,a)
    assert(allowed,gate.line(state))
    return a,b,npc,df.global.game.main_interface.adventure.conversation
end
local function reply(text)
    local _,_,npc,c=check()
    return say(c,npc,text,false)
end
local function player_says(c,actor,text,intent,listener)
    local report=say(c,actor,text,true)
    if report then
        listener=listener or session and session.speaker and df.unit.find(session.unit) or social_partner(c,actor)
        disposition.spoken(c.conv_actce,listener,report,intent)
    end
    return report
end
local report, agreements, volunteer_page
local function eligibility(a,b,npc)
    if session.followup then return {topic='followup'} end
    local c=df.global.game.main_interface.adventure.conversation
    if session.volunteer then
        local lead=session.volunteer
        return {topic=lead.source or 'volunteer',id=lead.id,method=lead.method,
            context=lead.ref and {event=c.conv_actce,ref=lead.ref}}
    end
    if session.help then return leads.help(c.conv_actce,a,npc,b) end
    local lead=leads.subject(c.conv_actce,a,npc,b)
    if lead and lead.topic=='personal' then lead.profile=disposition.profile(npc,a,quests.local_site(a),c.conv_actce) end
    return lead
end

local function volunteer_offer(actor,book,npc,site,option,event)
    local lead={topic=option.source or 'volunteer',id=option.id,method=option.method,
        context=option.context and {event=event,ref=option.context}}
    for _,offer in ipairs(quests.offers(site,npc,actor,book,lead)) do
        if offer.action=='accept' then return offer end
    end
end

local function available_volunteer_options(actor,book,npc,site,options,event)
    local rows={}
    for _,option in ipairs(options) do
        if option.type~='proposal' or volunteer_offer(actor,book,npc,site,option,event) then
            rows[#rows+1]=option
        end
    end
    return rows
end

local function known_volunteer_events(actor,book,npc,site)
    local events={}
    for _,fact in ipairs(volunteering.known(actor,site)) do
        local options=volunteering.options(actor,npc,site,fact.id)
        if #available_volunteer_options(actor,book,npc,site,options)>0 then events[#events+1]=fact end
    end
    return events
end

local function ask_offer(offer,back)
    back=back or finish
    if offer.action=='relay' then
        local a,b,npc=check()
        quests.accept(offer,npc,a,b,assert(eligibility(a,b,npc)))
        main().save()
        reply('I have received the message. Take my answer back.')
        finish()
        return
    end
    local terms=quests.help_terms(offer)
    local detail={}
    for _,key in ipairs{'reason','criteria','preferences','deadline','reward','proof'} do
        local part=terms[key]
        if part and part~='' and part~=detail[#detail] then detail[#detail+1]=part end
    end
    if #detail>0 then reply(detail) end
    local options={choice('I will do it.', 'accept work', function()
        local a,b,npc=check()
        local lead=assert(eligibility(a,b,npc),'The subject of the conversation has changed.')
        local c=df.global.game.main_interface.adventure.conversation
        local profile=disposition.profile(npc,a,quests.local_site(a),c.conv_actce)
        local willing,reason=disposition.quest(profile,npc,offer.disclosure or lead,offer)
        if not willing then reply(reason);back();return end
        local q=quests.accept(offer,npc,a,b,lead)
        q.discussion={activity=c.conv_act.id,event=c.conv_actce.event_id,index=#c.conv_actce.turns}
        main().save()
        reply(disposition.task_reply(profile,'accepted',q))
        if q.kind=='supply' then reqscript('internal/resident-contracts/feedback').present() end
        back()
    end,'accept'),choice('I cannot promise that.','decline work',back,'decline')}
    page(options,back)
end
local function offer_rows(offers,back,prepare)
    local rows={}
    for _,offer in ipairs(offers) do
        if offer.action=='accept' then
            local terms=quests.help_terms(offer)
            local caption=terms.question or ('Could we talk about %s?'):format(terms.subject or offer.title)
            local row=choice(caption,'help request '..offer.title,function()
                if not prepare then ask_offer(offer,back);return end
                local fresh=prepare(offer)
                if not fresh then return end
                local actor,_,_,c=check()
                if player_says(c,actor,caption) then ask_offer(fresh,back) end
            end)
            if prepare then row.defer_speech=true end
            rows[#rows+1]=row
        end
    end
    return rows
end
local function help_page(quiet,parent)
    local actor,book,npc=check()
    local lead=eligibility(actor,book,npc)
    local site=quests.local_site(actor)
    parent=parent or finish
    local function leave() session.help=nil;parent() end
    local offers=quests.offers(site,npc,actor,book,lead)
    local function browse() session.help=true;help_page(true,parent) end
    local rows=offer_rows(offers,browse)
    if not quiet then
        local c=df.global.game.main_interface.adventure.conversation
        local profile=disposition.profile(npc,actor,site,c.conv_actce)
        local line=#rows>0 and quests.help_summary(offers) or
            profile.mood+profile.tone<=-11 and 'I have too much on my mind to make a new arrangement today.' or
            'I have nothing to ask of you right now.'
        reply(line)
    end
    if #known_volunteer_events(actor,book,npc,site)>0 then
        rows[#rows+1]=navigation('I would like to help with something I heard.','volunteer known event',function()
            volunteer_page(nil,browse)
        end)
    end
    if #rows>0 then page(rows,leave) else leave() end
end

local function ongoing(a,b,npc,allow_relay)
    local rows={}
    if npc.hist_figure_id<0 then return rows end
    local site=quests.local_site(a)
    for _,q in ipairs(b.quests) do
        local refuge=q.journey and journeys.refuge_question(q,a,npc,site)
        if refuge then
            local site_id=site.id
            local action=choice(refuge,'journey refuge',function()
                local actor,_,partner,c=check()
                local current=quests.local_site(actor)
                local prompt=journeys.refuge_question(q,actor,partner,current)
                if not prompt or not current or current.id~=site_id then agreements();return end
                local asked=player_says(c,actor,prompt,nil,partner)
                if not asked then return end
                local confirmed=asked
                if q.journey.victim~=actor.hist_figure_id then
                    local agreed,answer=journeys.refuge_answer(actor,partner,current)
                    local spoken=answer and reply(answer)
                    confirmed=agreed and spoken
                end
                if confirmed and journeys.confirm_refuge(q,actor,partner,current,conversation_report(c,confirmed)) then
                    main().save()
                end
                agreements()
            end)
            action.defer_speech=true
            rows[#rows+1]=action
        end
        if quests.reportable(q,npc) then
            local caption=not q.native_case and q.contact and ('I spoke with %s at %s.'):format(utf(q.person_name),utf(q.contact_place))
                or ('I have news about '..utf(quests.describe(q).title)..'.')
            local row=choice(caption,'report',function() report(q) end)
            if q.kind=='death_report' or q.native_case or q.journey then
                row.defer_speech=true
            elseif q.contact and q.contact.statement then
                row.speech=('%s told me, "%s"'):format(utf(q.person_name),utf(q.contact.statement))
            end
            rows[#rows+1]=row
        elseif q.journey and q.issuer==npc.hist_figure_id and quests.is_active(q) then
            rows[#rows+1]=choice('How is our journey going?','journey progress',function()
                reply(journeys.progress_line(q));agreements()
            end)
            if not q.journey.native then
                rows[#rows+1]=choice('I cannot continue our journey.','journey cancel',function()
                    local actor,_,partner=check()
                    if journeys.cancel(q,actor,partner) then main().save();reply('Very well.');finish() else agreements() end
                end,'withdraw')
            end
        end
    end
    if allow_relay and #b.quests>0 then
        for _,offer in ipairs(quests.offers(quests.local_site(a),npc,a,b,{topic='followup'})) do
            if offer.action=='relay' then rows[#rows+1]=choice(offer.title,'deliver',function() ask_offer(offer) end) end
        end
    end
    return rows
end
function agreements()
    local a,b,npc=check()
    page(ongoing(a,b,npc,session.followup_relay),finish)
end

local function settle_quest(q,item_id)
    local a,b,npc,c=check()
    local rows={}
    local function reward(kind)
        local turn
        if q.kind=='death_report' or q.native_case or q.journey then
            local line
            if q.native_case or q.journey then
                local cases=q.journey and journeys or reqscript('internal/resident-contracts/native_cases')
                local valid,reason=cases.verify_report(q,npc,a,quests.local_site(a))
                assert(valid,reason)
                line=cases.report_line(q,a)
            else line=volunteering.death_line(q,a) end
            assert(line,'I do not have an account I can share.')
            turn=assert(conversation_report(c,player_says(c,a,line,nil,npc)),'I could not give the account.')
        end
        local result,count=quests.report(q,npc,a,kind,item_id,b,turn)
        main().save()
        local profile=disposition.profile(npc,a,quests.local_site(a),c.conv_actce)
        if result=='partial' then
            reply(disposition.task_reply(profile,'partial',q,count))
            report(q)
            return
        elseif result=='restocked' then
            reply(disposition.task_reply(profile,'restocked',q))
        else
            reply(disposition.task_reply(profile,'completed',q))
        end
        if not quests.is_active(q) and not q.completion_notice then
            local outcome=quests.describe(q)
            if feedback.notify(a,('Agreement settled: %s. %s.'):format(utf(outcome.title),utf(outcome.status))) then
                q.completion_notice=true
                main().save()
            end
        end
        finish()
    end
    if q.work_need or q.kind=='death_report' or q.native_case or q.journey then reward(q.compensation);return end
    local captions={goods='I will take the goods.',coins='I will take the coins.',
        favor='I am glad I could help.',item='I will take what you promised.'}
    for _,kind in ipairs(quests.reward_choices(q,npc)) do
        rows[#rows+1]=choice(captions[kind], 'reward', function() reward(kind) end)
    end
    reply(q.compensation=='favor' and 'You remembered our agreement.' or q.reward_terms or 'You have brought word. How shall I reward you?')
    page(rows,item_id and function() report(q) end or agreements)
end
function report(q)
    if q.kind~='supply' or q.state~='supply' or q.handoff then settle_quest(q); return end
    local a,_,npc=check()
    local rows={}
    local prompts=q.request
    if q.work_need then
        local options,amount,prompt=quests.work_delivery(q,npc,a)
        if amount==0 then settle_quest(q);return end
        prompts=prompt or 'I cannot confirm what the workshop needs right now.'
        for _,option in ipairs(options) do
            local id=option.item.id
            local item=dfhack.df2utf(dfhack.items.getDescription(option.item,1))
            rows[#rows+1]=choice(('I can bring %d x %s.'):format(option.pieces,item),
                'deliver item',function() settle_quest(q,id) end)
        end
    else
        for _,it in ipairs(quests.delivery_items(q,a)) do
            local id=it.id
            rows[#rows+1]=choice('Here is my '..dfhack.df2utf(dfhack.items.getDescription(it,0))..'.',
                'deliver item',function() settle_quest(q,id) end)
        end
    end
    if #rows==0 then
        reply(prompts or 'Come back when you have the goods.')
        reqscript('internal/resident-contracts/feedback').present()
    end
    page(rows,agreements)
end
local function bind_social(npc)
    session.social=true
    session.unit=npc and npc.id
    session.speaker=npc and npc.hist_figure_id
end

local function extension_options(rows,actor,book,c,listener,is_resident)
    local origin=session
    local actor_id,actor_hfid=actor.id,actor.hist_figure_id
    local listener_id,listener_hfid=listener.id,listener.hist_figure_id
    local activity_id=c.conv_act.id
    local function bind(option)
        local fresh=dfhack.world.getAdventurer()
        assert(session==origin and c.open and c.conv_act and c.conv_act.id==activity_id and
            c.conv_actce and addr(c.conv_actce)==origin.event and c.conv_actce.menu==origin.menu and
            fresh and fresh.id==actor_id and fresh.hist_figure_id==actor_hfid,'Your conversation partner has changed.')
        local npc=social_partner(c,fresh)
        assert(npc and npc.id==listener_id and npc.hist_figure_id==listener_hfid,'Your conversation partner has changed.')
        local allowed,state=can_interact(npc,fresh)
        assert(allowed,gate.line(state))
        if option.identify_resident then
            speakers.select_partner(fresh,book,npc.id)
            listener_hfid=npc.hist_figure_id
        end
        bind_social(npc)
    end
    local function open_barter(text,prepare,words)
        local available={}
        for _,row in ipairs(parked and parked.rows or c.conv_choice_info) do
            if row.choice and not tagged(row) then available[row.choice.type]=true end
        end
        local function allow()
            local _,_,npc=check()
            assert(npc.id==listener_id and npc.hist_figure_id==listener_hfid,'Your conversation partner has changed.')
            return true
        end
        if available[df.talk_choice_type.PersonalBarter] then
            return {text=text or 'May I see your goods?',words=words or 'trade barter',
                native_type=df.talk_choice_type.PersonalBarter,prepare=function()
                    return allow() and (not prepare or prepare())
                end}
        end
        if available[df.talk_choice_type.BypassGreeting] then
            return {text='Finish introductions and discuss trade.',words=words or 'trade',
                native_type=df.talk_choice_type.BypassGreeting,prepare=allow}
        end
    end
    local context={choice=choice,navigation=navigation,check=check,reply=reply,page=page,finish=finish,
        open_barter=open_barter,is_resident=is_resident,activity_id=activity_id,site=sites.local_site(actor),
        save=main().save,add=function(row) if row then rows[#rows+1]=row end end}
    local first=#rows+1
    main().visit_hooks('dialogue_options',function(handler) handler(rows,actor,book,listener,context) end)
    for i=first,#rows do
        local row=rows[i]
        row.bind=function() bind(row) end
    end
end

local function open_listener(a,b,c,expected,identify)
    local npc=social_partner(c,a)
    assert(npc and npc.id==expected.id,'Your conversation partner has changed.')
    local allowed,state=can_interact(npc,a)
    assert(allowed,gate.line(state))
    if identify and npc.hist_figure_id<0 then
        local resident=leads.addressed(c.conv_actce,a,quests.partners(a,b))
        if resident==npc then quests.select_partner(a,b,npc.id)
        else quests.identify_speaker(npc) end
    end
    bind_social(npc)
    return npc
end

local function quest_news_page(key,draft)
    local a,b,npc=check()
    local site=quests.local_site(a)
    local entries=key and quest_news.discussion_rows(b,a,npc,site,key,draft) or quest_news.discuss(b,a,npc,site)
    local options={}
    for _,entry in ipairs(entries) do
        local option=choice(entry.label,'news report '..entry.label,function()
            if not key then quest_news_page(entry.id);return end
            local actor,book,speaker,c=check()
            local result=quest_news.discussion_answer(book,actor,speaker,quests.local_site(actor),key,draft,entry)
            if result.speech then
                local intent=entry.id=='insist' and 'insist' or
                    (entry.id=='withdraw' or entry.id=='retract_prior' or entry.id=='downgrade') and 'withdraw'
                player_says(c,actor,result.speech,intent,speaker)
            end
            if result.line then reply(result.line) end
            if result.finished then finish() else quest_news_page(key,result.draft) end
        end)
        option.defer_speech=true
        options[#options+1]=option
    end
    local function back()
        if draft then quest_news_page(key,quest_news.discussion_back(draft))
        elseif key then quest_news_page()
        else finish() end
    end
    if #options>0 then page(options,back) else back() end
end

local function learning_groups()
    local adv,book,npc,c=check()
    local lead=leads.subject(c.conv_actce,adv,npc,book)
    return learning.groups(book,adv,npc,lead)
end

local book_conversation
local function learning_page(keep,parent)
    parent=parent or finish
    local folders={}
    for _,group in ipairs(learning_groups()) do
        local function open_group()
            local options={}
            for _,entry in ipairs(group.rows) do
                local r=choice(entry.label,'study '..entry.label,function()
                    local adv,book,npc,c=check()
                    local lead=leads.subject(c.conv_actce,adv,npc,book)
                    local answers,on_spoken=learning.choose(book,adv,npc,group.key,entry,lead)
                    local report=reply(learning.one_reply(answers) or 'We cannot continue this lesson just now.')
                    local turn=report and conversation_report(c,report)
                    if turn and on_spoken then on_spoken(turn) end
                    if entry.loan_page then book_conversation(true,entry.loan) else learning_page(group.key,parent) end
                end)
                r.speech=entry.speech
                options[#options+1]=r
            end
            page(options,function() learning_page(nil,parent) end)
        end
        if group.key==keep then open_group();return end
        folders[#folders+1]=navigation(group.title,'study learn '..group.key,open_group)
    end
    if #folders==0 then parent() else page(folders,parent) end
end

local function lesson_topics(a,npc,site,offered)
    if offered then return lessons.topics(npc,a,site,true) end
    local recent=session.recent_skills
    return lessons.topics(a,npc,site,false,recent and recent.unit==npc.id and recent.skills)
end

local function lesson_action(entry,offered,next_page)
    local row=choice(entry.label,'teach learn practice '..entry.skill_label,function()
        local a,_,npc,c=check()
        local student,teacher=a,npc
        if offered then student,teacher=npc,a end
        local line,on_spoken=lessons.choose(student,teacher,quests.local_site(a),entry.id,offered,c.conv_actce)
        if not line then next_page();return end
        local intent=entry.id:match('^cancel/') and 'withdraw'
        if not player_says(c,a,entry.speech,intent,npc) then next_page();return end
        local turn=conversation_report(c,reply(line))
        local record=turn and on_spoken and on_spoken(turn)
        if record then finish() else next_page() end
    end)
    row.defer_speech=true
    return row
end

local function lesson_page(offered,category,skill,parent)
    local a,_,npc=check()
    local choices=lesson_topics(a,npc,quests.local_site(a),offered)
    local rows,folders,skills_seen={},{},{}
    local function again() lesson_page(offered,category,skill,parent) end
    local function show_skill(entry)
        if skills_seen[entry.skill] then return end
        skills_seen[entry.skill]=true
        rows[#rows+1]=navigation(entry.skill_label,'teach learn practice '..entry.skill_label,function()
            lesson_page(offered,category,entry.skill,parent)
        end)
    end
    for _,entry in ipairs(choices) do
        if entry.record or entry.skill==skill then
            rows[#rows+1]=lesson_action(entry,offered,again)
        elseif not skill and (category==entry.category or not category and entry.known) then
            show_skill(entry)
        end
    end
    if not skill and not category and not (choices[1] and choices[1].record) then
        for _,entry in ipairs(choices) do
            local name=entry.category
            if not entry.known and not folders[name] then
                folders[name]=true
                rows[#rows+1]=navigation(name,'teach learn '..name,function() lesson_page(offered,name,nil,parent) end)
            end
        end
    end
    local function back()
        if skill then lesson_page(offered,category,nil,parent)
        elseif category then lesson_page(offered,nil,nil,parent)
        else parent() end
    end
    if #rows>0 then page(rows,back) else back() end
end

local function learning_hub(announce_empty)
    local actor,_,npc=check()
    local site=quests.local_site(actor)
    local rows={}
    if #lesson_topics(actor,npc,site,false)>0 then
        rows[#rows+1]=navigation('I would like to learn from you.','learn study apprentice',function()
            lesson_page(false,nil,nil,learning_hub)
        end)
    end
    if #lesson_topics(actor,npc,site,true)>0 then
        rows[#rows+1]=navigation('Could I teach you a skill?','offer teach practice',function()
            lesson_page(true,nil,nil,learning_hub)
        end)
    end
    if learning and #learning_groups()>0 then
        rows[#rows+1]=navigation('Arts, works, and apprenticeships','study arts apprenticeship',function()
            learning_page(nil,learning_hub)
        end)
    end
    if #rows>0 then page(rows,finish)
    else
        if announce_empty then reply('I have no lesson to offer here.') end
        finish()
    end
end

local function native_row(row)
    return {original=row,words='',native_choice=true}
end

local function book_conversation_rows(book,adv,npc,site,about_loan,explanation)
    if not about_loan then return library.topics(book,adv,npc,site) end
    local rows={}
    for _,r in ipairs(manuscripts.topics(book,adv,npc,site)) do
        if r.loan and ((explanation and r.loan==explanation and r.loan_detail) or
                (not explanation and not r.loan_detail)) then rows[#rows+1]=r end
    end
    return rows
end

book_conversation=function(about_loan,explanation)
    local adv,book,npc=check()
    local options={}
    for _,entry in ipairs(book_conversation_rows(book,adv,npc,quests.local_site(adv),about_loan,explanation)) do
        local r=choice(entry.label,'book '..entry.label,function()
            local actor,current,speaker,conversation=check()
            local site=quests.local_site(actor)
            local answers,public_receipt,on_spoken
            if about_loan and entry.enroll then
                local c=df.global.game.main_interface.adventure.conversation
                answers,on_spoken=learning.choose(current,actor,speaker,'books',entry,
                    leads.subject(c.conv_actce,actor,speaker,current))
            elseif about_loan then
                local _,message=manuscripts.choose(current,actor,speaker,entry,site)
                answers=type(message)=='table' and message or {message}
            else
                answers,public_receipt=library.choose(current,actor,speaker,entry,site)
            end
            local line=learning.one_reply(answers)
            local report=line and reply(line)
            local turn=report and conversation_report(conversation,report)
            if turn and on_spoken then on_spoken(turn) end
            if public_receipt and report then
                reqscript('internal/resident-contracts/art_public_standing').library_dialogue(actor,speaker,
                    public_receipt,conversation_report(conversation,report))
            end
            book_conversation(about_loan,(entry.loan_page or entry.loan_detail) and entry.loan or nil)
        end)
        r.speech=entry.speech
        options[#options+1]=r
    end
    local back=explanation and function() book_conversation(true) end or finish
    if #options>0 then page(options,back) else back() end
end

local function hear_memory(id,back)
    local adv,book,npc=check()
    local memory
    for _,entry in ipairs(memories.topics(npc,adv)) do
        if entry.id==id then memory=entry;break end
    end
    if not memory then back();return end
    if not reply(memory.line) then back();return end
    memories.tell(npc,adv,id)
    if npc_art then
        npc_art.tell(npc,adv,memory)
        local lesson=memory.kind=='art_npc_craft_review' and memory.episode and memory.episode:match('^npc%-lesson/(%d+)$')
        if lesson then npc_craft.tell(npc,adv,tonumber(lesson)) end
    end
    if library and memory.kind=='reading' and library.heard_memory(book,adv,npc,memory,quests.local_site(adv)) then
        session.dirty=true
    end
    local function continue(heard_detail,heard_source)
        local options={}
        if memory.followup and not heard_detail then
            options[#options+1]=choice('What do you remember most about it?', 'memory details',function()
                reply(memory.followup);continue(true,heard_source)
            end)
        end
        local source=memories.source_line(memory,adv)
        if source and not heard_source then
            local question=memory.contribution=='informant' and 'Who told you that?' or 'Who helped with that?'
            options[#options+1]=choice(question, 'memory people',function()
                reply(source);continue(heard_detail,true)
            end)
        end
        if #options>0 then page(options,back) else back() end
    end
    continue(false,false)
end

local news_questions={work='Have you heard any news about workshop work?',arts='Have you heard news of art or learning?',
    threats='Have you heard of any threats or notable deeds?',family='Is there any family news you can share?',
    politics='Have you heard any news about local offices?'}

local function resident_news_page(back,filter)
    local adv,_,npc=check()
    back=back or finish
    local rows,unheard={},{}
    if not filter then
        local memory=memories.topics(npc,adv)[1]
        if memory and memory.title then
            rows[#rows+1]=choice(('What do you remember about %s?'):format(memory.title),'news personal experience',
                function() hear_memory(memory.id,function() resident_news_page(back,filter) end) end)
        end
    end
    for _,entry in ipairs(news.topics(npc,adv,quests.local_site(adv),true)) do
        local topic=entry.fact.topic or 'other'
        if (not filter or filter(entry)) and (entry.prior or not unheard[topic]) then
            unheard[topic]=true
            local caption=entry.prior and ('Could we revisit the news about %s?'):format(
                news.event_title({fact=entry.fact,account=entry.prior},adv.hist_figure_id)) or
                news_questions[topic] or 'What have you heard?'
            local fact_key=entry.fact.key
            rows[#rows+1]=choice(caption,'news '..topic,function()
                local listener,book,speaker,c=check()
                local site=quests.local_site(listener)
                for _,current in ipairs(news.topics(speaker,listener,site,true)) do
                    if current.fact.key==fact_key then
                        local report=reply(news.line(current.fact))
                        if not report then break end
                        news.tell(current,speaker,listener,site,c.conv_act.id,#c.conv_actce.turns,
                            conversation_report(c,report))
                        local options={choice('How do you know that?','news source',function()
                            reply(news.source_line(current.account,current.fact));resident_news_page(back,filter)
                        end)}
                        for _,event in ipairs(known_volunteer_events(listener,book,speaker,site)) do
                            if event.id==current.fact.key then
                                options[#options+1]=choice('I would like to help.','volunteer known event',
                                    function() volunteer_page(event.id,function() resident_news_page(back,filter) end) end)
                                break
                            end
                        end
                        local teacher=news.teaching_line(current.fact)
                        if teacher then
                            options[#options+1]=choice('Who could teach me this?','news teacher learning',function()
                                reply(teacher);resident_news_page(back,filter)
                            end)
                        end
                        if current.fact.kind=='public_standing' then
                            local work=reqscript('internal/resident-contracts/resident_public_work')
                            if work.review(current.fact,speaker,site,false) then
                                options[#options+1]=choice('Can we check whether those supplies are still available?',
                                    'check workshop supplies',function()
                                        local hearer,_,checker,session=check()
                                        local place=quests.local_site(hearer)
                                        local fact=work.review(current.fact,checker,place,true)
                                        local receipt=fact and reply(news.line(fact))
                                        if receipt then
                                            news.tell({fact=fact},checker,hearer,place,session.conv_act.id,#session.conv_actce.turns,
                                                conversation_report(session,receipt))
                                        end
                                        finish()
                                    end)
                            end
                        end
                        local owner=current.fact.details_owner
                        if current.fact.details and (owner==speaker.hist_figure_id or not owner and
                                current.account.mode~='reported') then
                            options[#options+1]=choice('What else can you tell me about it?','news details',function()
                                reply(current.fact.details);resident_news_page(back,filter)
                            end)
                        end
                        options[#options+1]=choice('Thank you. That is all.','end news',finish)
                        page(options,function() resident_news_page(back,filter) end)
                        return
                    end
                end
                back()
            end)
        end
    end
    if #rows>0 then page(rows,back) else back() end
end

local function volunteer_action(option,back,bind)
    if option.type=='native' then
        return {text=option.label,words='orders native task',native_type=df.talk_choice_type.AskForSquadTask,
            prepare=function()
                if bind then bind() end
                local a,_,npc,c=check()
                local context=option.context and {event=c.conv_actce,ref=option.context}
                local _,_,state=volunteering.discuss(a,npc,quests.local_site(a),option.id,option.method,context)
                if state~='available' then finish();return false end
                return true
            end}
    end
    local row=choice(option.label,'volunteer '..option.method,function()
        if bind then bind() end
        local a,b,npc,c=check()
        local site=quests.local_site(a)
        local context=option.context and {event=c.conv_actce,ref=option.context}
        if option.type=='share_death' then
            local line=volunteering.share_death(option,a,npc,site,c.conv_actce)
            local turn=line and conversation_report(c,player_says(c,a,line,nil,npc))
            if turn then
                local _,heard=volunteering.share_death(option,a,npc,site,c.conv_actce,turn)
                if heard then reply('I will remember who brought me this word.') end
            end
            back()
            return
        end
        if option.type=='proposal' then
            local offer=volunteer_offer(a,b,npc,site,option,c.conv_actce)
            if not offer then back();return end
            if not player_says(c,a,option.speech or option.label,nil,npc) then return end
            if offer.journey then
                local willing,answer=journeys.willing(offer,a,npc,site)
                if not willing then reply(answer);back();return end
            end
            session.help=nil
            session.volunteer={id=option.id,method=option.method,ref=option.context,source=option.source}
            ask_offer(offer,back)
            return
        end
        if not player_says(c,a,option.speech or option.label,nil,npc) then return end
        local _,line=volunteering.discuss(a,npc,site,option.id,option.method,context)
        if line then reply(line) end
        back()
    end)
    row.defer_speech=true
    return row
end

volunteer_page=function(id,back)
    local actor,book,npc=check()
    local home=quests.local_site(actor)
    session.help=nil
    back=back or finish
    local rows={}
    if not id then
        session.volunteer=nil
        for _,event in ipairs(known_volunteer_events(actor,book,npc,home)) do
            local key=event.id
            rows[#rows+1]=navigation(event.title,'volunteer '..event.title,
                function() volunteer_page(key,back) end)
        end
    else
        local function alternatives() session.volunteer=nil;volunteer_page(id,back) end
        local function leave() volunteer_page(nil,back) end
        local options=volunteering.options(actor,npc,home,id)
        for _,option in ipairs(available_volunteer_options(actor,book,npc,home,options)) do
            rows[#rows+1]=volunteer_action(option,alternatives)
        end
        if #rows>0 then page(rows,leave);return end
        leave()
        return
    end
    if #rows>0 then page(rows,back) else back() end
end

local function contextual_requests(actor,book,npc,site,lead)
    if not lead or npc.hist_figure_id<0 then return {} end
    if lead.topic=='civic' and not (lead.site or lead.event) or lead.subject=='family' and not lead.people then return {} end
    if lead.topic~='work' and lead.topic~='personal' and lead.topic~='civic' then return {} end
    if lead.topic=='personal' then lead.profile=disposition.profile(npc,actor,site) end
    return quests.offers(site,npc,actor,book,lead)
end

local function contextual_news(actor,npc,site,lead,bind)
    if not lead then return end
    local key=lead.event_ref and lead.event_ref.id
    local destination=lead.topic=='place' and lead.site
    if not key and not destination then return end
    local function from_there(entry) return entry.fact.site==destination end
    for _,entry in ipairs(news.topics(npc,actor,site,true)) do
        if entry.fact.key==key and entry.prior then
            return choice('How do you know that?','news source',function()
                bind()
                local a,_,speaker=check()
                for _,fresh in ipairs(news.topics(speaker,a,quests.local_site(a),true)) do
                    if fresh.fact.key==key and fresh.prior then
                        reply(news.source_line(fresh.account,fresh.fact));break
                    end
                end
                finish()
            end)
        end
        local place=destination and from_there(entry) and df.world_site.find(destination)
        if place then
            local title=utf(quests.name(place))
            return choice(('What news have you heard of %s?'):format(title),'site news',function()
                bind()
                resident_news_page(finish,from_there)
            end)
        end
    end
end

local function share_news_rows(adv,npc,site,back)
    local entries=news.topics(adv,npc,site)
    local rows,titles={},{}
    for _,entry in ipairs(entries) do
        local label=news.event_title(entry,adv.hist_figure_id)
        titles[label]=(titles[label] or 0)+1
    end
    for _,entry in ipairs(entries) do
        local key=entry.fact.key
        local label=news.event_title(entry,adv.hist_figure_id)
        local caption=titles[label]>1 and news.line(entry.fact) or ('Tell about %s.'):format(label)
        local action=choice(caption,'share news',function()
            local speaker,_,listener,c=check()
            local site=quests.local_site(speaker)
            for _,current in ipairs(news.topics(speaker,listener,site)) do
                if current.fact.key==key then
                    local report=player_says(c,speaker,news.line(current.fact),nil,listener)
                    if not report then break end
                    local heard,verified=news.tell(current,speaker,listener,site,c.conv_act.id,#c.conv_actce.turns,
                        conversation_report(c,report))
                    if verified then reply('I checked the supplies you pointed out.')
                    elseif heard then reply('Thank you for telling me what you know.') end
                    break
                end
            end
            back()
        end)
        action.defer_speech=true
        rows[#rows+1]={action=action,entry=entry}
    end
    return rows
end

local function known_work(adv,npc,source)
    local out={}
    for _,entry in ipairs(source(adv,npc)) do
        if news.knows_agreement(adv.hist_figure_id,entry) then out[#out+1]=entry end
    end
    return out
end

local function npc_work_page()
    local adv,_,npc=check()
    local rows={}
    local function add_accounts(source,caption,words,tell)
        for _,entry in ipairs(known_work(adv,npc,source)) do
            local id=entry.record.id
            local terms=entry.record.payload
            local subject=terms.offer and terms.offer.title or terms.need and terms.need.label
            local label=subject and ('Tell me about %s.'):format(subject) or caption
            rows[#rows+1]=choice(label,words,function()
                local listener,_,speaker=check()
                for _,current in ipairs(known_work(listener,speaker,source)) do
                    if current.record.id==id and reply(current.reason) then
                        tell(current,listener,speaker)
                        break
                    end
                end
                finish()
            end)
        end
    end
    add_accounts(npc_residents.for_conversation,'Tell me about your workshop agreement.','resident workshop agreement',
        function(entry,listener,speaker) npc_residents.report(entry.record,listener,speaker,entry.evidence) end)
    if npc_craft then
        add_accounts(npc_craft.for_conversation,'Tell me about your craft lesson.','resident craft lesson',
            function(entry,listener,speaker) npc_craft.tell(speaker,listener,entry.record.id) end)
    end
    if #rows>0 then page(rows,finish) else finish() end
end

local function enter_events(a,book,npc,c,originals)
    bind_social(npc)
    -- The native vector itself is reused to paint child pages. Keep only
    -- original row pointers; their lifetime is managed by release_parked.
    local snapshot,native_accounts={},{}
    for _,original in ipairs(originals) do snapshot[#snapshot+1]=original end
    originals=snapshot
    local site=quests.local_site(a)
    local ctx=rumors.context(a,npc,book,site)
    local buckets={mine={},witness={},related={},here={}}
    local recent,share={},{}
    local root
    local learned=native_news.heard_times()
    for _,topic in ipairs(rumors.topic_order) do buckets[topic]={} end
    for _,row in ipairs(originals) do
        local meta=rumors.describe(row.choice,ctx)
        local key,tick=native_news.choice_identity(row.choice,learned,a)
        if meta or key then
            meta=meta or {}
            local fact=native_news.from_choice(a,row.choice,tick)
            if fact then key=native_news.fact_key(fact) end
            local history=meta.event or key and tonumber(key:match('^history/(%d+)$'))
            if history then
                if books then books.learn(a,history) end
                native_accounts[history]=row
            end
            if key then rumors.add_recent(recent,key,tick,native_row(row),true) end
            if meta.mine then table.insert(buckets.mine,native_row(row))
            elseif meta.witness then table.insert(buckets.witness,native_row(row)) end
            if meta.related then table.insert(buckets.related,native_row(row)) end
            if meta.here then table.insert(buckets.here,native_row(row)) end
            if meta.topic then table.insert(buckets[meta.topic],native_row(row)) end
        end
    end
    -- Only exposed native incidents/rumors are classified. A written account
    -- has its own provenance even when DF offers no corresponding rumor.
    local titles={}
    for _,copy in ipairs(books and books.offers(a,true) or {}) do
        for _,eid in ipairs(copy.event_ids) do
            titles[eid]=titles[eid] or {}
            table.insert(titles[eid],copy)
        end
    end
    local written_events
    local function book_row(eid,copies,back,qualified)
        local title=books.event_title(a,eid)
        return navigation(qualified and ('From a book: '..title) or title,'book account '..title,function()
            local variants={}
            local counts={}
            for _,volume in ipairs(copies) do counts[volume.title]=(counts[volume.title] or 0)+1 end
            for _,copy in ipairs(copies) do
                local label=copy.authored and 'My original work: %s' or
                    copy.copied_by_actor and 'My transcription: %s' or 'A book I read: %s'
                local caption=label:format(copy.title)
                if counts[copy.title]>1 then caption=caption..' #'..copy.item_id end
                variants[#variants+1]=choice(caption,'discuss book '..copy.title,function()
                    local actor,b,listener,conv=check()
                    local fresh
                    for _,actual in ipairs(books.offers(actor,true)) do
                        if actual.item_id==copy.item_id then
                            for _,id in ipairs(actual.event_ids) do if id==eid then fresh=true;break end end
                            break
                        end
                    end
                    if not fresh then reply('That account is no longer in the copy you are showing.');page({},back);return end
                    player_says(conv,actor,title,nil,listener)
                    local wants,answer,heard,means=market.discuss(actor,listener,b,copy.item_id,eid,quests.local_site(actor))
                    if heard then reply('I remember you telling me about this.') end
                    reply(answer)
                    if means then reply(means) end
                    local next_rows={}
                    if wants then
                        reply('May I buy that copy?')
                        next_rows[1]={text='Let us discuss trading this copy.',words='buy book barter',
                            native_type=df.talk_choice_type.ReturnToMain,prepare=function()
                                return market.request(actor,listener,copy.item_id,eid,conv.conv_act.id)
                            end}
                    end
                    if native_accounts[eid] then next_rows[#next_rows+1]=native_row(native_accounts[eid]) end
                    page(next_rows,back)
                end)
                variants[#variants].speech=copy.authored and 'I wrote this down. Let me read you the passage.' or
                    copy.copied_by_actor and 'I copied this passage. Let me read it to you.' or 'Let me read you the passage.'
            end
            page(variants,back)
        end)
    end
    written_events=function()
        local rows={}
        for eid,copies in pairs(titles) do rows[#rows+1]=book_row(eid,copies,written_events) end
        table.sort(rows,function(x,y)return x.text<y.text end)
        page(rows,root)
    end
    if npc then
        -- A book can be the only way the adventurer knows this event. Keep
        -- that provenance visible when it also belongs in a local/topic list.
        local ids={}
        for eid in pairs(titles) do ids[#ids+1]=eid end
        table.sort(ids)
        for _,eid in ipairs(ids) do
            local ev=df.history_event.find(eid)
            if ev then
                local entry=book_row(eid,titles[eid],written_events,true)
                if not native_accounts[eid] and rumors.participated(ev,a.hist_figure_id) then
                    table.insert(buckets.mine,entry)
                end
                local related=ctx.quest_events[eid] or npc.hist_figure_id>=0 and ev:isRelatedToHistfigID(npc.hist_figure_id)
                if not related then
                    for id in pairs(ctx.family) do if ev:isRelatedToHistfigID(id) then related=true;break end end
                end
                if related then table.insert(buckets.related,entry) end
                if ctx.site and ev:isRelatedToSiteID(ctx.site) then table.insert(buckets.here,entry) end
                local kind=rumors.history_topic(ev)
                if kind then table.insert(buckets[kind],entry) end
            end
        end
    end
    if npc and #c.conv_actce.participants==2 then
        for _,item in ipairs(share_news_rows(a,npc,site,function() root() end)) do
            share[#share+1]=item.action
            local key=native_news.fact_key(item.entry.fact)
            local tick=item.entry.account.channel=='native_rumor' and learned[key] or
                item.entry.account.channel~='native_rumor' and (item.entry.learned or item.entry.account.tick)
            rumors.add_recent(recent,key,tick,item.action,false)
        end
    end
    for _,entry in ipairs(news.known(a.hist_figure_id)) do
        local key=native_news.fact_key(entry.fact)
        local tick=entry.account.channel=='native_rumor' and learned[key] or
            entry.account.channel~='native_rumor' and (entry.learned or entry.account.tick)
        local text=news.event_title(entry,a.hist_figure_id)
        rumors.add_recent(recent,key,tick,{text=text,words=text,read_only=true,navigation=true},false)
    end
    root=function()
        local rows={}
        local function empty(text) return {text=text,words='',navigation=true,read_only=true} end
        local function folder(label,key,target,none)
            rows[#rows+1]=navigation(label,key,function()page(#target>0 and target or {empty(none)},root)end)
        end
        local personal
        personal=function()
            local mine={}
            if #buckets.mine>0 then mine[#mine+1]=navigation('I took part in this.','participated',function()page(buckets.mine,personal)end) end
            if #buckets.witness>0 then mine[#mine+1]=navigation('I witnessed this.','eyewitness',function()page(buckets.witness,personal)end) end
            if #mine==0 then mine[1]=empty('No confirmed participation or eyewitness account.') end
            page(mine,root)
        end
        folder('Recent events','recent events learned news',rumors.recent_rows(recent),'No dated events are known.')
        rows[#rows+1]=navigation('My deeds and eyewitness accounts','my deeds witnessed',personal)
        folder('Concerning you or your family','family agreement',buckets.related,'No known connection to this listener.')
        folder('What happened here','local site',buckets.here,'No account is tied to this settlement.')
        local by_topic
        by_topic=function()
            local inner={}
            for _,key in ipairs(rumors.topic_order) do
                if #buckets[key]>0 then inner[#inner+1]=navigation(rumors.topics[key][1],rumors.topics[key][2],function()page(buckets[key],by_topic)end) end
            end
            page(inner,root)
        end
        for _,key in ipairs(rumors.topic_order) do
            if #buckets[key]>0 then rows[#rows+1]=navigation('Find an event by subject','find topic',by_topic);break end
        end
        if next(titles) and npc then rows[#rows+1]=navigation('Accounts in my books','book written account',written_events) end
        if #share>0 then folder('News I can share','share resident news',share,'No news is available to share.') end
        if npc and #c.conv_actce.participants==2 and
                (#news.topics(npc,a,site,true)>0 or #memories.topics(npc,a)>0) then
            rows[#rows+1]=navigation('Ask about accounts you can share','ask event source',function()
                open_listener(a,book,c,npc,false)
                resident_news_page(root)
            end)
        end
        if npc and #known_volunteer_events(a,book,npc,site)>0 then
            rows[#rows+1]=navigation('Offer to help with a known event','volunteer known event',function()
                open_listener(a,book,c,npc,true)
                volunteer_page(nil,root)
            end)
        end
        rows[#rows+1]=navigation('All events (search)','all events search',function()
            finish()
            all_event_key=session.event
            session.open_event_search=true
        end)
        for _,r in ipairs(originals) do
            if r.choice.type==df.talk_choice_type.ReturnToMain or r.choice.type==df.talk_choice_type.Nevermind then
                rows[#rows+1]=native_row(r);break
            end
        end
        page(rows,nil)
        session.event_root=true
    end
    root()
end

local function page_matches(option,filter)
    if filter=='' then return true end
    local caption=option.text or ''
    if option.original then
        for _,part in ipairs(option.original.title.text) do caption=caption..' '..utf(part.value) end
        for _,keyword in ipairs(option.original.keywords) do caption=caption..' '..utf(keyword.value) end
    end
    local text=(caption..' '..(option.words or '')):lower()
    for token in utf(filter):lower():gmatch('%S+') do
        if not text:find(token,1,true) then return false end
    end
    return true
end

local function sync()
    if not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then reset();return end
    local c=df.global.game.main_interface.adventure.conversation
    if not c.open or c.selecting_conversation or not c.conv_actce or not c.conv_act then
        reset(pending_followup~=nil)
        return
    end
    if pack_exchange and pack_exchange.conversation(c,dfhack.world.getAdventurer()) then
        if next(owned) then discard(c) end
        return
    end
    local event=addr(c.conv_actce)
    local menu=c.conv_actce.menu
    if menu==df.conversation_state_type.RespondGreeting then
        if next(owned) then discard(c) end
        reset(pending_followup~=nil)
        return
    end
    if menu~=df.conversation_state_type.BringUpIncident then all_event_key=nil end
    if c.selecting_tact or c.entering_conv_string_filter then return end
    local first=#c.conv_choice_info>0 and c.conv_choice_info[0]
    local filter=c.conv_string_filter or ''
    if gated_troupes and (gated_troupes.event~=event or gated_troupes.menu~=menu or
            not first or gated_troupes.first~=addr(first)) then restore_troupes(nil) end
    if parked then
        local same_topic=parked.event==event and parked.menu==menu
        if same_topic and session and session.page and filter~=parked.filter then
            -- Searching can replace the live display vector. The parent
            -- rows are detached, so only the currently active views are freed.
            discard(c)
            for i=#c.conv_choice_info-1,0,-1 do
                local row=c.conv_choice_info[i]
                c.conv_choice_info:erase(i)
                free_display(row)
            end
            parked.filter=filter
            session.dirty=true
            first=parked.rows[1]
        elseif not same_topic or not first or not tagged(first) then
            release_parked(nil)
            session=nil
        elseif not session then
            discard(c)
            release_parked(c)
            first=c.conv_choice_info[0]
        end
    end
    if not first then return end
    if native_conversation.only_hostilities(c.conv_actce,parked and parked.rows or c.conv_choice_info) then
        discard(c)
        release_parked(c)
        restore_troupes(c)
        session=nil
        return
    end
    if not session or session.event~=event or session.menu~=menu or
            (not parked and session.first~=addr(first)) then
        discard(c)
        session={event=event,menu=menu,first=addr(first),dirty=true}
    end
    local turns=#c.conv_actce.turns
    if session.turns~=turns then
        session.turns=turns;session.dirty=true
        if session.page then finish() end
    end
    local events=menu==df.conversation_state_type.BringUpIncident
    if events and not parked and not session.page and filter~='' then all_event_key=event end
    if events and all_event_key==event then
        if parked then discard(c);release_parked(c) end
        session.all_events,session.page,session.dirty=true,nil,false
        if session.open_event_search then
            session.open_event_search=nil
            c.entering_conv_string_filter=true
        end
        return
    end
    local a=dfhack.world.getAdventurer()
    local b=a and main().get_book(a)
    if not a or not b then return end
    local worker,work_state
    if workshop and not session.page then worker,work_state=workshop.context(c,a,b) end
    if work_state~=session.work_state then session.work_state,session.dirty=work_state,true end
    local partner=native_conversation.addressed(c.conv_actce,a,speakers.partners(a,b))
    local common=menu==df.conversation_state_type.MainMenu
    local listener=social_partner(c,a)
    -- A sleeping, incapacitated, fighting or hostile partner loses the
    -- extension's daily options even when no native turn was added.
    if partner and not can_interact(partner,a) then partner=nil end
    if listener and not can_interact(listener,a) then listener=nil end
    local bound=session.unit and df.unit.find(session.unit)
    local partner_id,listener_id=partner and partner.id,listener and listener.id
    if partner_id~=session.partner_id or listener_id~=session.listener_id then
        session.partner_id,session.listener_id=partner_id,listener_id
        session.dirty=true
    end
    if session.page and session.speaker and (not can_interact(bound,a) or not interlocutor(a,b)) then finish() end
    if not session.dirty then return end
    discard(c)
    if not session.page then release_parked(c) end
    restore_troupes(c)
    if not session.page and common then gate_troupes(c,b,a,listener,event,menu) end
    local originals=parked and parked.rows or c.conv_choice_info
    local base=native_conversation.base_row(originals)
    if not base then return end
    local rows={}
    if interaction and events and not session.page and not session.all_events then enter_events(a,b,listener,c,originals) end
    if not session.page then
        session.first=addr(c.conv_choice_info[0])
        if worker then
            for _,row in ipairs(workshop.rows(c,a,b,worker)) do rows[#rows+1]=row end
        end
        if interaction and listener and not events and menu~=df.conversation_state_type.RespondGoodbye and
                menu~=df.conversation_state_type.Bail then
            local lead=leads.subject(c.conv_actce,a,listener,b)
            local site=quests.local_site(a)
            local function bind() open_listener(a,b,c,listener,false) end
            local options=volunteering.context_options(a,listener,site,c.conv_actce,lead)
            local cases=reqscript('internal/resident-contracts/native_cases')
            for _,option in ipairs(cases.options(a,listener,site,c.conv_actce,lead)) do options[#options+1]=option end
            for _,option in ipairs(journeys.options(a,listener,site,c.conv_actce,lead)) do options[#options+1]=option end
            for _,option in ipairs(available_volunteer_options(a,b,listener,site,options,c.conv_actce)) do
                rows[#rows+1]=volunteer_action(option,finish,bind)
            end
            local requests=contextual_requests(a,b,listener,site,lead)
            local direct=offer_rows(requests,finish,function(offer)
                bind()
                local actor,book,npc,conv=check()
                local fresh=leads.subject(conv.conv_actce,actor,npc,book)
                if fresh and fresh.reply_index==lead.reply_index then
                    for _,current in ipairs(contextual_requests(actor,book,npc,quests.local_site(actor),fresh)) do
                        if current.action=='accept' and current.key==offer.key then return current end
                    end
                end
                finish()
            end)
            for _,row in ipairs(direct) do rows[#rows+1]=row end
            local source=contextual_news(a,listener,site,lead,bind)
            if source then rows[#rows+1]=source end
            if not common and lead and lead.topic=='advice' and #quests.offers(site,listener,a,b,leads.help(c.conv_actce,a,listener,b))>0 then
                rows[#rows+1]=choice('Is there anything I can do for you?','help needs request',function()
                    bind();session.help=true;help_page(false)
                end)
            end
        end
        if interaction and listener and common then
            local site=quests.local_site(a)
            local private=#c.conv_actce.participants==2
            local skill_action=choice('What skills have you learned?','skills ask',function()
                local speaker=open_listener(a,b,c,listener,true)
                local site=quests.local_site(a)
                local line,disclosed=skills.describe(a,speaker,site)
                local report=line and reply(line)
                local turn=report and conversation_report(c,report)
                if turn then
                    skills.record_disclosure(a,speaker,site,turn,disclosed)
                    session.recent_skills={unit=speaker.id,skills=disclosed}
                end
                finish()
            end)
            skill_action.before_type=df.talk_choice_type.Profession
            rows[#rows+1]=skill_action
            rows[#rows+1]=choice('Is there anything I can do for you?','help needs request',function()
                open_listener(a,b,c,listener,true)
                session.help=true
                help_page(false)
            end)
            local challenge=private and beliefs.confrontation(listener,a,c.conv_act.id)
            if challenge then say(c,listener,challenge,false) end
            local responses=private and beliefs.answers(listener,a) or {}
            if #responses>0 then
                local label=responses[1].person and ('About what I told you about %s.'):format(responses[1].person)
                    or 'About what I told you before.'
                local r=navigation(label, 'account explain',function()
                    assert(social_partner(c,a)==listener,'Your conversation partner has changed.')
                    bind_social(listener)
                    local replies={}
                    for _,op in ipairs(responses) do
                        replies[#replies+1]=choice(op.label,'explain '..op.id,function()
                            local actor,_,speaker=check()
                            local line=beliefs.answer(speaker,actor,op)
                            if line then reply(line) end
                            finish()
                        end,op.id=='insist' and 'insist' or 'withdraw')
                    end
                    page(replies,finish)
                end)
                r.prominent=true
                rows[#rows+1]=r
            end
            if #quest_news.discuss(b,a,listener,site)>0 then
                local news=choice('Talk about people you asked me about.','news report',function()
                    assert(social_partner(c,a)==listener,'Your conversation partner has changed.')
                    bind_social(listener)
                    quest_news_page()
                end)
                news.prominent=true
                news.defer_speech=true
                rows[#rows+1]=news
            end
            for _,entry in ipairs(introductions.topics(b,a,listener,site)) do
                local offer=choice(entry.label,'family meeting',function()
                    assert(social_partner(c,a)==listener,'Your conversation partner has changed.')
                    bind_social(listener)
                    local actor,book,speaker=check()
                    local _,answer=introductions.choose(book,actor,speaker,entry,quests.local_site(actor))
                    if answer then reply(answer) end
                    finish()
                end)
                offer.prominent=true
                rows[#rows+1]=offer
            end
            if #known_work(a,listener,npc_residents.for_conversation)>0 or
                    npc_craft and #known_work(a,listener,npc_craft.for_conversation)>0 then
                rows[#rows+1]=choice('What work have you arranged with other residents?', 'resident workshop agreement lesson',function()
                    assert(social_partner(c,a)==listener,'Your conversation partner has changed.')
                    bind_social(listener)
                    npc_work_page()
                end)
            end
            if manuscripts and b.manuscripts and #(b.manuscripts.loans or {})>0 then
                local reminder=manuscripts.reminder(b,a,listener,site,c.conv_act.id)
                if reminder then say(c,listener,reminder,false);main().save() end
                for _,loan in ipairs(b.manuscripts.loans) do
                    if loan.lender==listener.hist_figure_id and not loan.returned and not loan.settled then
                        rows[#rows+1]=choice('About the book I borrowed from you.', 'borrowed loan return',function()
                            assert(social_partner(c,a)==listener,'Your conversation partner has changed.')
                            bind_social(listener)
                            book_conversation(true)
                        end)
                        break
                    end
                end
            end
            if library and b.library_donations then
                if reader_history.recall(b,a,listener) then main().save() end
                local reader=listener.hist_figure_id<0 and #library_reading.evidence(b,listener)>0
                if reader or #library.topics(b,a,listener,site)>0 then
                    rows[#rows+1]=choice('May we talk about the library collection?', 'library collection book',function()
                        assert(social_partner(c,a)==listener,'Your conversation partner has changed.')
                        if reader then quests.identify_speaker(listener) end
                        bind_social(listener)
                        book_conversation(false)
                    end)
                end
            end
            local current_lead=leads.subject(c.conv_actce,a,listener,b)
            local arts_topics=learning and #learning.groups(b,a,listener,current_lead)>0
            local witnessed_art=learning and listener.hist_figure_id<0 and learning.witnessed_speaker(b,a,listener)
            local local_teaching=site and (listener.hist_figure_id<0 or #lesson_topics(a,listener,site,false)>0)
            if local_teaching or arts_topics or witnessed_art or #lesson_topics(a,listener,site,true)>0 then
                rows[#rows+1]=navigation('May I ask you about learning?','learn study apprenticeship',function()
                    open_listener(a,b,c,listener,true)
                    learning_hub(true)
                end)
            end
            for _,q in ipairs(quests.family_contacts(a,listener,b)) do
                local message=q.kind=='family_message'
                local issuer=utf(q.issuer_person_name or q.issuer_name)
                local label=message and ('%s sends word that they have been thinking of you.'):format(issuer)
                    or ('May I tell %s how you are doing?'):format(issuer)
                rows[#rows+1]=choice(label,'family message news',function()
                    bind_social(listener)
                    local actor,book,recipient=check()
                    quests.contact_family(q,actor,recipient,book)
                    main().save()
                    reply(message and 'Thank you for giving me the message.' or 'Yes, you can tell them we spoke.')
                    finish()
                end)
            end
            local copy=market and market.interested(a,listener,c.conv_act.id)
            if copy then
                local available={}
                for _,r in ipairs(originals) do if r.choice then available[r.choice.type]=true end end
                if available[df.talk_choice_type.PersonalBarter] then
                    local activity_id=c.conv_act.id
                    rows[#rows+1]={text='Trade the copy we discussed.',words='buy book barter',
                        prominent=true,native_type=df.talk_choice_type.PersonalBarter,prepare=function()
                            local actor=dfhack.world.getAdventurer()
                            return actor and c.conv_act and c.conv_act.id==activity_id and
                                market.interested(actor,listener,activity_id)
                        end}
                elseif available[df.talk_choice_type.BypassGreeting] then
                    rows[#rows+1]={text='Finish introductions and discuss trade.',words='trade',prominent=true,
                        native_type=df.talk_choice_type.BypassGreeting}
                else
                    rows[#rows+1]=choice('About buying that copy.', 'buy book',function()
                        bind_social(listener);reply('We cannot barter here just now.');market.reset();finish()
                    end)
                end
            end
            local topics=bard and bard.topics(b,listener)
            if topics and #topics>0 then
                rows[#rows+1]=choice('About the performance you heard.', 'performance audience',function()
                    bind_social(listener)
                    local options={}
                    for _,topic in ipairs(topics) do
                        options[#options+1]=choice(topic.label,'performance '..topic.label,function()
                            local _,record,who=check()
                            local responses=bard.claim(record,who,topic.id)
                            if responses then
                                main().save()
                                local line=learning.one_reply(responses)
                                if line then reply(line) end
                            end
                            finish()
                        end)
                        options[#options].speech=topic.speech or topic.label
                    end
                    page(options,finish)
                end)
            end
        end
        if interaction and common then
            local speaker=listener or partner
            local relays=speaker and speaker==partner
            if speaker and #ongoing(a,b,speaker,relays)>0 then
                rows[#rows+1]=choice('About our agreement.','report',function()
                    open_listener(a,b,c,speaker,false)
                    local eligible=leads.addressed(c.conv_actce,a,quests.partners(a,b))
                    session.followup,session.followup_relay=true,eligible==speaker
                    agreements()
                end)
            end
        end
        if common and listener then
            extension_options(rows,a,b,c,listener,partner and partner.id==listener.id)
        end
    else
        if not parked then
            local saved={}
            for _,row in ipairs(c.conv_choice_info) do saved[#saved+1]=row end
            c.conv_choice_info:resize(0) -- pointer vector: erase entries, keep their objects alive
            parked={rows=saved,event=event,menu=menu,filter=filter,
                parent_filter=filter,parent_scroll=c.choice_scroll_position or 0}
            originals=saved
        end
        if session.new_page then
            c.conv_string_filter=''
            c.choice_scroll_position=0
            parked.filter=''
            session.new_page=nil
        end
        for _,option in ipairs(session.page) do
            if page_matches(option,parked.filter) then rows[#rows+1]=option end
        end
        if #rows==0 and parked.filter~='' then
            rows[1]={text='No matching choices.',words='no matches',read_only=true}
        end
        if not session.event_root then rows[#rows+1]=choice('Back to the previous topic','back',session.back or finish) end
    end
    if not session.page then
        for _,row in ipairs(rows) do row.prominent=true end
    end
    native_conversation.inject(c,base,rows,originals,owned)
    session.dirty=false
end

local function captured_reply(p,actor,speaker)
    local activity=df.activity_entry.find(p.activity)
    for _,event in ipairs(activity and activity.events or {}) do
        if event.event_id==p.event and df.activity_event_conversationst:is_instance(event) then
            if event.flags.dismissed or event.menu==df.conversation_state_type.RespondGoodbye or
                    event.menu==df.conversation_state_type.Bail then return end
            if leads.continuation(event,actor,speaker,p.turn_count,p.questions) then return event end
        end
    end
end

local function resume_followup(p)
    if pending_followup~=p then return end
    local tick=dfhack.getTickCount()
    local function elapsed(since) return (tick-since)&0xffffffff end
    if elapsed(p.started)>=3000 then pending_followup=nil;return end
    local c=df.global.game.main_interface.adventure.conversation
    local actor=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
    local speaker=actor and df.unit.find(p.speaker)
    if not actor or actor.id~=p.actor or not speaker or speaker.hist_figure_id~=p.speaker_hf then
        pending_followup=nil
        return
    end
    local reply_event=captured_reply(p,actor,speaker)
    if actor.pos.x~=p.x or actor.pos.y~=p.y or actor.pos.z~=p.z or not can_interact(speaker,actor) or
            math.abs(actor.pos.x-speaker.pos.x)>3 or
            math.abs(actor.pos.y-speaker.pos.y)>3 or actor.pos.z~=speaker.pos.z or
            not dfhack.units.isVisible(speaker) or not dfhack.maps.isTileVisible(speaker.pos) then
        pending_followup=nil
        return
    end
    local function await_input()
        dfhack.timeout(1,'frames',function() resume_followup(p) end)
    end
    local function native_input(key)
        p.dispatching=true
        local ok,why=pcall(gui.simulateInput,dfhack.gui.getCurViewscreen(true),key)
        p.dispatching=nil
        if not ok then
            pending_followup=nil
            dfhack.printerr(tostring(why))
        end
        return ok
    end
    local adventure=df.global.adventure
    if not reply_event or adventure.player_control_state~=df.adventure_game_loop_type.TAKING_INPUT then
        p.ready_since,p.default_since=nil,nil
        await_input()
        return
    end
    if c.selecting_conversation and p.picker_started and not p.selected then
        local existing=df.adventure_option_talk_existing_conversationst
        local offset=c.select_scroll_position or 0
        for i,option in ipairs(c.select_option) do
            if existing:is_instance(option) and option.conv_act and option.conv_act.id==p.activity and
                    option.conv_actev==reply_event and i>=offset and i-offset<20 then
                p.selected=true
                if native_input('OPTION'..(i-offset+1)) then await_input() end
                return
            end
        end
        if elapsed(p.picker_started)<250 then await_input();return end
        native_input('LEAVESCREEN')
    elseif c.open and c.conv_act and c.conv_act.id==p.activity and c.conv_actce==reply_event then
        -- Let DF keep its live choice rows after resuming. The normal render
        -- can add follow-ups without parking them during a native rebuild.
        if not c.selecting_conversation and #c.conv_choice_info>0 then
            p.ready_since=p.ready_since or tick
            if elapsed(p.ready_since)<60 then await_input();return end
            pending_followup=nil
            return
        end
        p.ready_since=nil
        await_input()
        return
    elseif not c.open and not c.selecting_conversation then
        p.ready_since=nil
        if not dfhack.gui.matchFocusString('dungeonmode/Default') then pending_followup=nil;return end
        if (adventure.wait_timer or 0)>0 then
            p.default_since=nil
            await_input()
            return
        end
        p.default_since=p.default_since or tick
        if elapsed(p.default_since)<140 then await_input();return end
        -- DF can report TAKING_INPUT while it still ignores the talk key.
        -- Retry only when it left the same default view entirely unchanged.
        if not p.selected and (not p.picker_started or elapsed(p.picker_started)>=220) and (p.attempts or 0)<3 then
            p.picker_started=tick
            p.attempts=(p.attempts or 0)+1
            if not native_input('A_TALK') then return end
        end
        if p.picker_started and elapsed(p.picker_started)<250 then await_input();return end
    elseif c.selecting_conversation and p.selected and elapsed(p.picker_started)<250 then
        await_input()
        return
    end
    pending_followup=nil
end

local function prepare_followup(c,keys,a,action)
    if not interaction then return end
    if not a or not c.conv_act or not c.conv_actce or #c.conv_actce.participants~=2 then return end
    local questions={}
    local function consider(choice_type)
        local question=leads.continuation_question(choice_type)
        if question then questions[question]=true end
    end
    if action then
        local original=action.original and action.original.choice
        consider(original and original.type or action.native_type)
    else
        -- The original button's clickable area can extend beyond its title.
        -- Arm the observer on possible native selections, then require a
        -- new question and its matching answer before acting.
        local char=keys._STRING
        local selecting=keys._MOUSE_L or keys.SELECT or (char and char>=65 and char<=122)
        if not selecting then
            for i=1,20 do if keys['OPTION'..i] then selecting=true;break end end
        end
        if not selecting then return end
        for _,row in ipairs(c.conv_choice_info) do
            if row.choice and not tagged(row) then consider(row.choice.type) end
        end
    end
    if not next(questions) then return end
    local speaker=social_partner(c,a)
    if not speaker then return end
    local book=main().get_book(a)
    if book and journeys.queue_native(book,a,speaker,quests.local_site(a),c.conv_actce,questions) then main().save() end
    if not can_interact(speaker,a) then return end
    local capture={activity=c.conv_act.id,event=c.conv_actce.event_id,actor=a.id,speaker=speaker.id,
        x=a.pos.x,y=a.pos.y,z=a.pos.z,speaker_hf=speaker.hist_figure_id,
        turn_count=#c.conv_actce.turns,questions=questions,started=dfhack.getTickCount()}
    pending_followup=capture
    dfhack.timeout(2,'frames',function() resume_followup(capture) end)
end

local function place_purchases(snapshot,context,generation)
    ground_pending=snapshot
    local function finish(frames)
        if ground_pending~=snapshot then return end
        local actor=generation==barter_generation and dfhack.isMapLoaded() and dfhack.world.isAdventureMode()
            and dfhack.world.getAdventurer()
        local p=actor and actor.pos
        if not actor or actor.id~=context.actor_id or actor.hist_figure_id~=context.actor_hfid
                or p.x~=snapshot.pos.x or p.y~=snapshot.pos.y or p.z~=snapshot.pos.z then
            ground_pending=nil
            return
        end
        local order=context.remote_checkout and context.remote_checkout.order
        local waiting=(order and order.state~='collected') or (context.ground_pending and context.ground_pending())
        local placed,failed
        if not waiting then placed,failed=barter_items.place(snapshot,actor) end
        if failed and failed>0 then feedback.show(native('Some purchases are still where you received them.')) end
        if (placed or 0)+(failed or 0)>0 or frames==1 then
            ground_pending=nil
        else
            dfhack.timeout(1,'frames',function() finish(frames-1) end)
        end
    end
    dfhack.timeout(1,'frames',function() finish(18) end)
end

local function barter_input(keys,ground)
    local adventure=df.global.game.main_interface.adventure
    local barter=adventure.barter
    if dispatching_barter or (pack_exchange and pack_exchange.active(barter)) then return false end
    if not native_conversation.barter_submit(barter,keys) then return false end
    if closing_barter or ground_pending then return true end
    local actor=dfhack.world.getAdventurer()
    local runtime=main()
    local book=actor and runtime.get_book(actor)
    if not book then return false end
    local merchant=barter.merchant
    if merchant then
        local allowed,state=gate.can_transact(merchant,actor)
        if not allowed then feedback.show(native(gate.line(state)));return true end
    end
    local context={merchant=merchant,merchant_id=merchant and merchant.id,merchant_hfid=merchant and merchant.hist_figure_id,
        actor_id=actor.id,actor_hfid=actor.hist_figure_id,site=sites.local_site(actor),save=runtime.save}
    local conversation=adventure.conversation
    context.activity_id=conversation and conversation.conv_act and conversation.conv_act.id
    local reason=runtime.visit_hooks('barter_pre',function(handler)
        return handler(barter,actor,book,context)
    end)
    if reason then
        if type(reason)=='string' then feedback.show(native(reason)) end
        return true
    end
    local snapshot=ground and barter_items.capture(barter,actor)
    if ground and not snapshot then
        feedback.show('Select the goods you want to place on the ground.')
        return true
    end
    context.place_on_ground=ground
    local committed=runtime.visit_hooks('barter_commit',function(handler)
        return handler(barter,actor,book,context)
    end)
    if committed then
        -- The fixed-price exchange changed the items the panel refers to.
        -- Close through the native input on the next frame to discard its lists.
        local generation,event=barter_generation,barter.conv
        closing_barter=true
        dfhack.timeout(1,'frames',function()
            if generation~=barter_generation then return end
            closing_barter=false
            if not dfhack.isMapLoaded() then return end
            local current=df.global.game.main_interface.adventure.barter
            if current.open and current.conv==event and current.merchant and current.merchant.id==context.merchant_id
                    and current.your_trader and current.your_trader.id==context.actor_id then
                gui.simulateInput(df.global.adventure.dungeon_screen,'LEAVESCREEN')
            end
            if committed.message then feedback.show(native(committed.message)) end
            if snapshot and committed.completed then place_purchases(snapshot,context,generation) end
        end)
        return true
    end
    local pending={}
    runtime.visit_hooks('barter_before',function(handler,hooks)
        local snapshot=handler(barter,actor,book,context)
        if snapshot and hooks.barter_after then
            pending[#pending+1]={snapshot=snapshot,callback=hooks.barter_after}
        end
    end)
    if #pending>0 or snapshot then
        local generation=barter_generation
        if snapshot then ground_pending=snapshot end
        dfhack.timeout(1,'frames',function()
            local function stop()
                if snapshot and ground_pending==snapshot then ground_pending=nil end
            end
            if generation~=barter_generation or not dfhack.isWorldLoaded() or not dfhack.world.isAdventureMode() then
                stop()
                return
            end
            local current=dfhack.world.getAdventurer()
            if not current or current.id~=context.actor_id or current.hist_figure_id~=context.actor_hfid then
                stop()
                return
            end
            local latest=runtime.get_book(current)
            if latest~=book then stop();return end
            context.merchant=context.merchant_id and df.unit.find(context.merchant_id)
            if context.merchant and context.merchant.hist_figure_id~=context.merchant_hfid then context.merchant=nil end
            local current_barter=df.global.game.main_interface.adventure.barter
            for _,observer in ipairs(pending) do
                local ok,err=pcall(observer.callback,observer.snapshot,current_barter,current,latest,context)
                if not ok then dfhack.printerr(err) end
            end
            if snapshot then place_purchases(snapshot,context,generation) end
        end)
    end
    return false
end

local ground_label='[Alt+P] Purchase and place on the ground'
local retrieve_label='[Alt+P] Retrieve and place on the ground'
local ground_width=math.max(#ground_label,#retrieve_label)+3

local function ground_available()
    local b=df.global.game.main_interface.adventure.barter
    return b.open and not b.demand_only and b.your_trader and not b.entering_item_filter[0] and not b.entering_item_filter[1]
        and b.entering_amount<=0 and b.entering_ask_currency<=0 and b.entering_offer_currency<=0
end

local function native_trade_button(w,h)
    for y=h-1,1,-1 do
        local line=native_conversation.row_text(y,w)
        local start,stop=line:find('%f[%a]Trade%f[%A]')
        if start and line:find('%f[%a]Show%f[%A]',stop) then
            return (start+stop)//2-1,y,stop
        end
    end
end

local function ground_button(w,h)
    local x=math.max(0,w-ground_width-2)
    local _,y,stop=native_trade_button(w,h)
    if y then
        for _,line_y in ipairs({y,y-1,y+1}) do
            if x>stop and line_y<h then
                local at=native_conversation.row_text(line_y,w):sub(x+1,x+ground_width)
                if at:match('^%s*$') then return x,line_y end
            end
        end
        return x,math.min(y+2,h-1)
    end
    return x,h-2
end

TradeOnGround=defclass(TradeOnGround,overlay.OverlayWidget)
TradeOnGround.ATTRS{desc='Place purchased Adventure goods on the ground',default_enabled=true,
    viewscreens='dungeonmode',fullscreen=true,frame={l=0,t=0,r=0,b=0}}
function TradeOnGround:init()
    self:addviews{widgets.Window{view_id='purchase_button',frame_title='Adventure barter',
        frame_style=false,frame_inset=0,draggable=false,resizable=false,
        frame_background=dfhack.pen.parse{ch=32,fg=COLOR_LIGHTCYAN,bg=COLOR_DARKGREY},
        frame={l=0,t=0,w=ground_width,h=1},subviews={
            widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,t=0,h=1},auto_height=false,
                text_pen=dfhack.pen.parse{fg=COLOR_LIGHTCYAN,bg=COLOR_DARKGREY},text_to_wrap=ground_label}}}}
end
function TradeOnGround:preUpdateLayout(parent) self.frame={l=0,t=0,w=parent.width,h=parent.height} end
function TradeOnGround:render(dc)
    if not ground_available() then
        self.button_x,self.button_y=nil,nil
        return
    end
    local w,h=dfhack.screen.getWindowSize()
    if not self.button_x or self.screen_w~=w or self.screen_h~=h then
        self.button_x,self.button_y=ground_button(w,h)
        self.screen_w,self.screen_h=w,h
        local button=self.subviews.purchase_button
        button.frame={l=self.button_x,t=self.button_y,w=math.min(ground_width,w),h=1}
        button:updateLayout()
    end
    local button=self.subviews.purchase_button
    local label=button.subviews.rc_text
    local pack=pack_exchange and pack_exchange.active(df.global.game.main_interface.adventure.barter)
    local caption=pack and retrieve_label or ground_label
    if label.text_to_wrap~=caption then
        label.text_to_wrap=caption
        label:updateLayout()
    end
    button:render(dc)
end
local function purchase_ground()
    local barter=df.global.game.main_interface.adventure.barter
    if pack_exchange and pack_exchange.active(barter) then
        pack_exchange.submit(barter,dfhack.world.getAdventurer(),true)
        return true
    end
    if not barter_input({A_BARTER_TRADE=true},true) then
        local x,y=native_trade_button(dfhack.screen.getWindowSize())
        local gps=df.global.gps
        local before_x,before_y,before_px,before_py=gps.mouse_x,gps.mouse_y,gps.precise_mouse_x,gps.precise_mouse_y
        local key='A_BARTER_TRADE'
        if x then
            gps.mouse_x,gps.mouse_y=x,y
            gps.precise_mouse_x=x*gps.tile_pixel_x+gps.tile_pixel_x//2
            gps.precise_mouse_y=y*gps.tile_pixel_y+gps.tile_pixel_y//2
            key='_MOUSE_L'
        end
        dispatching_barter=true
        local ok,why=pcall(gui.simulateInput,df.global.adventure.dungeon_screen,key)
        dispatching_barter=nil
        gps.mouse_x,gps.mouse_y,gps.precise_mouse_x,gps.precise_mouse_y=before_x,before_y,before_px,before_py
        if not ok then dfhack.printerr(tostring(why)) end
    end
    return true
end
function TradeOnGround:onInput(keys)
    if dispatching_barter or not ground_available() then return false end
    if not keys.CUSTOM_ALT_P then
        if not self.button_x or not keys._MOUSE_L or not self.subviews.purchase_button:getMouseFramePos() then
            return false
        end
    end
    return purchase_ground()
end

local function action_error(err)
    local message=tostring(err):match(':%d+: (.+)$') or tostring(err)
    feedback.show(native(message))
    finish()
end

local function prepare_personal_barter(c,keys,actor)
    if not (actor and c.conv_act and c.conv_actce) or parked
            or not (keys._MOUSE_L or native_conversation.choosing(keys)) then return end
    local candidates,available={},false
    for _,row in ipairs(c.conv_choice_info) do
        if row.choice and not tagged(row) and #row.title.text>0 then
            candidates[addr(row)]={ink=row.title.text[0].value,kind=row.choice.type}
            if row.choice.type==df.talk_choice_type.PersonalBarter then available=true end
        end
    end
    if not available then return end
    local action=native_conversation.action_at_input(c,keys,candidates,false)
    if not action or action.kind~=df.talk_choice_type.PersonalBarter then return end
    local merchant=social_partner(c,actor)
    if not merchant or not can_interact(merchant,actor) then return end
    local site=sites.local_site(actor)
    main().visit_hooks('prepare_personal_barter',function(handler)
        local ok,problem=pcall(handler,actor,merchant,site)
        if not ok then dfhack.printerr('Trade & Orders could not prepare native barter: '..tostring(problem)) end
    end)
end

function process_input(keys)
    local c=df.global.game.main_interface.adventure.conversation
    if pending_followup and not pending_followup.dispatching and next(keys) then pending_followup=nil end
    if session and session.all_events and c.open and c.conv_actce and
            c.conv_actce.menu==df.conversation_state_type.BringUpIncident and not c.entering_conv_string_filter and
            (keys.LEAVESCREEN or keys._MOUSE_R) then
        c.conv_string_filter=''
        all_event_key=nil;session.all_events=nil;session.dirty=true;c.choice_scroll_position=0;sync();return true
    end
    if not c.open or c.selecting_conversation or c.selecting_tact
        or c.entering_conv_string_filter then return false end
    if pack_exchange and pack_exchange.conversation(c,dfhack.world.getAdventurer()) then return false end
    if not session then
        prepare_personal_barter(c,keys,dfhack.world.getAdventurer())
        if c.conv_actce and c.conv_actce.menu==df.conversation_state_type.RespondGreeting then
            prepare_followup(c,keys,dfhack.world.getAdventurer())
        end
        return false
    end
    if parked and c.conv_actce and native_conversation.only_hostilities(c.conv_actce,parked.rows) then
        sync()
        return false
    end
    if parked and (keys.LEAVESCREEN or keys._MOUSE_R) then
        if session.event_root then
            finish();discard(c);release_parked(c);session=nil
            return false
        end
        (session.back or finish)()
        sync()
        return true
    end
    local action,hit=native_conversation.action_at_input(c,keys,owned,parked~=nil)
    if not action and parked and (hit or native_conversation.choosing(keys)) then return true end
    local a=dfhack.world.getAdventurer()
    prepare_followup(c,keys,a,action)
    if not action then
        prepare_personal_barter(c,keys,a)
        return false
    end
    if action.read_only then return true end
    if action.native_type or action.native_choice then
        if action.bind or action.prepare then
            local ok,allowed=pcall(function()
                if action.bind then action.bind() end
                return not action.prepare or action.prepare()
            end)
            if not ok then action_error(allowed);sync();return true end
            if not allowed then return true end
        end
        return false
    end
    local ok,err=pcall(function()
        if action.bind then action.bind() end
        if session.page and not action.navigation and action.words~='back' then
            local _,_,npc=check()
            local allowed,state=can_interact(npc,a)
            assert(allowed,gate.line(state))
        end
        if not session.page and not action.navigation and not action.defer_speech then
            local allowed,state=can_interact(social_partner(c,a),a)
            assert(allowed,gate.line(state))
        end
        if not action.navigation and not action.defer_speech and action.words~='back' then
            if not player_says(c,a,action.speech or action.text,action.intent) then return end
        end
        action.run()
    end)
    main().save()
    if not ok then action_error(err) end
    sync()
    return true
end
Conversation=defclass(Conversation,overlay.OverlayWidget)
Conversation.ATTRS{desc='Local work and commissions in resident conversations',default_enabled=true,
    viewscreens='dungeonmode', frame={w=0,h=0}}
function Conversation:render() sync() end
function Conversation:onInput(keys)
    if dispatching_barter then return false end
    local runtime=main()
    if runtime.visit_hooks('conversation_input',function(handler) return handler(keys) end) then return true end
    if keys.CUSTOM_ALT_P and ground_available() then return purchase_ground() end
    if barter_input(keys) or process_input(keys) then return true end
    local c=df.global.game.main_interface.adventure.conversation
    if lessons and not c.open and not c.selecting_conversation then lessons.note_movement(dfhack.world.getAdventurer(),keys) end
    return false
end
function Conversation.overlay_ondisable()
    if dfhack.isWorldLoaded() then
        local c=df.global.game.main_interface.adventure.conversation
        if c.open then
            local same=parked and c.conv_actce and parked.event==addr(c.conv_actce)
                and parked.menu==c.conv_actce.menu and #c.conv_choice_info>0 and tagged(c.conv_choice_info[0])
            discard(c)
            release_parked(same and c or nil)
            local first=#c.conv_choice_info>0 and c.conv_choice_info[0]
            restore_troupes(gated_troupes and first and gated_troupes.first==addr(first) and c or nil)
        end
    end
    reset()
end
function reset_world()
    barter_generation=barter_generation+1
    closing_barter=false
    dispatching_barter,ground_pending=nil,nil
    reset()
end
function reset(keep_followup)
    release_parked(nil);restore_troupes(nil);session=nil;all_event_key=nil;owned={}
    if not keep_followup then pending_followup=nil end
end
