--@ module=true
local catalog=reqscript('internal/resident-contracts/catalog')
local affinity=reqscript('internal/resident-contracts/native_affinity')
local facet=affinity.facet
local work_credit
local exchange

function bind_work_credit(fn) work_credit=fn end

local function clamp(value,lo,hi) return math.min(hi,math.max(lo,value)) end

local reactions={ApproveJoke=8,RejectJoke=-5,GeneralCompanionReaffirm=8,PraiseForReturningItem=8,
    DerideFlattery=-10,DismissArgument=-8,ExpressOutrageOverDismissal=-16,
    EmotionalOutburstMajor=-14,EmotionalOutburstBreakingPoint=-20}
local intents={accept=2,decline=0,insist=-4,withdraw=2,direct=-3,thank=2}

local function same_exchange(event)
    return exchange and exchange.activity==event.activity_id and exchange.event==event.event_id
end

function spoken(event,listener,report,intent)
    if not event or not listener or math.type(report)~='integer' or report<0 then return end
    if not same_exchange(event) then
        exchange={activity=event.activity_id,event=event.event_id,lines={}}
    end
    if exchange.last_report and report<=exchange.last_report then return end
    exchange.last_report=report
    local lines=exchange.lines
    lines[#lines+1]={listener=listener.id,turns=#event.turns,change=intents[intent] or 0}
    if #lines>6 then table.remove(lines,1) end
end

function conversation_tone(event,listener)
    if not event then return 0 end
    local tone=0
    if same_exchange(event) then
        for _,line in ipairs(exchange.lines) do
            if line.listener==listener.id and #event.turns-line.turns<6 then tone=tone+line.change end
        end
    end
    for i=#event.turns-1,math.max(0,#event.turns-6),-1 do
        local turn=event.turns[i]
        if turn.speaker==listener.id then tone=tone+(reactions[df.talk_choice_type[turn.type]] or 0) end
    end
    return clamp(tone,-20,12)
end

function reset_conversation() exchange=nil end

function lesson_abandoned(teacher,student)
    local hf=df.historical_figure.find(teacher.hist_figure_id)
    local relationship=affinity.visual_relationship(hf,student.hist_figure_id)
    if relationship and relationship.transient_attitude>-100 then
        relationship.transient_attitude=math.max(-100,relationship.transient_attitude-5)
    end
    local personality=teacher.status.current_soul.personality
    if personality and df.unit_thought_type.Talked and df.emotion_type.ANNOYANCE then
        reqscript('add-thought').addEmotionToUnit(teacher,'Talked','ANNOYANCE',8,8,relationship and relationship.rank or -1)
    end
end

local cheerful={JOY=true,DELIGHT=true,ELATION=true,CONTENTMENT=true,HOPE=true}
local distressed={ANGER=true,ANXIETY=true,ANGUISH=true,DISTRESS=true,FEAR=true,GRIEF=true,MISERY=true,
    AGITATION=true,ANNOYANCE=true,FRUSTRATION=true,IRRITATION=true,DISPLEASURE=true,RESENTMENT=true}
local function mood(personality)
    if not personality then return 0 end
    local stress=personality.stress or 0
    local score=stress>=25000 and -22 or stress>=10000 and -11 or stress<=-25000 and 12 or 0
    local now=df.global.cur_year*403200+df.global.cur_year_tick
    local latest,change,strength=now-1200,0,0
    for _,e in ipairs(personality.emotions or {}) do
        local kind=df.emotion_type[e.type]
        local sign=cheerful[kind] and 1 or distressed[kind] and -1 or 0
        local stamp=e.year*403200+e.year_tick
        if sign~=0 and stamp<=now and (stamp>latest or (stamp==latest and e.strength>strength)) then
            latest,change,strength=stamp,sign*8,e.strength
        end
    end
    return score+change
end

local troubled={Attack=true,Escalation=true,Crime=true,Death=true}
local function local_experience(npc,hf,site)
    if not site then return 0 end
    -- Site occupation is a recorded tie. A report of seeing a local incident
    -- is personal experience even when the resident has never spoken of it.
    local score=0
    for _,link in ipairs(hf and hf.site_links or {}) do
        if link.site==site.id and link:getType()==df.histfig_site_link_type.OCCUPATION then score=8;break end
    end
    for _,witness in ipairs(npc.enemy and npc.enemy.witness_reports or {}) do
        if witness.type==df.witness_type.SAW_ACTUAL_INCIDENT and not witness.flags.FALSE then
            local event=df.incident.find(witness.incident_id)
            if event and event.site==site.id and event.event_year>=df.global.cur_year-1
                    and troubled[df.incident_type[event.type]] then return score-13,true end
        end
    end
    return score,false
end

function profile(npc,adv,site,event)
    local personality=npc.status and npc.status.current_soul and npc.status.current_soul.personality
    local hf=npc.hist_figure_id>=0 and df.historical_figure.find(npc.hist_figure_id)
    local attitude=affinity.relationship(hf,adv.hist_figure_id)
    local experience,seen_trouble=local_experience(npc,hf,site)
    local work,public
    if work_credit then work,public=work_credit(npc,adv,site) end
    return {mood=mood(personality),attitude=attitude,tone=conversation_tone(event,npc),
        experience=experience,seen_trouble=seen_trouble,
        work_credit=work or 0,public_work_credit=public or 0,
        trust=facet(personality,'TRUST'),privacy=facet(personality,'PRIVACY'),greed=facet(personality,'GREED'),
        duty=facet(personality,'DUTIFULNESS'),altruism=facet(personality,'ALTRUISM'),
        confidence=facet(personality,'CONFIDENCE'),care=facet(personality,'PERFECTIONIST')}
end

local function refusal(p,score,minimum,private)
    if p.attitude<=-30 then return 'I would rather keep my distance from you.' end
    if score>=minimum then return end
    if private and p.privacy>=20 then return 'I prefer to keep this matter to myself.' end
    if p.seen_trouble then return 'After what I saw here, I am more cautious about making promises.' end
    if p.mood<=-11 then return 'I have too much on my mind to make a new arrangement today.' end
    return 'I would like to know you better before we make an arrangement.'
end

function quest(p,npc,lead,offer)
    if not lead or lead.topic=='followup' then return true end
    local skill=offer and offer.work_need and offer.work_need.skill
    local rating=skill and catalog.skill(npc,type(skill)=='string' and df.job_skill[skill] or skill) or 0
    local score=p.mood+p.attitude+(p.tone or 0)+p.experience+p.trust//3+p.altruism//4+p.duty//4+math.min(12,rating*2)
    if lead.topic=='work' then score=score+(p.work_credit or 0) end
    if lead.trusted then score=score+20 end
    local private=lead.topic=='personal'
    if private then score=score-math.max(0,p.privacy)//2 end
    local reason=refusal(p,score,private and -15 or -25,private)
    if reason then return false,reason end
    if p.attitude>=20 then return true,'I am glad it is you asking.' end
    if p.mood<=-8 and lead.topic=='work' then return true,'There is one thing holding up my work, if you want to hear it.' end
    if offer and offer.work_need and rating>=5 then return true,'I can put those materials straight to work.' end
    if p.seen_trouble and lead.topic=='civic' then return true,'I have seen trouble here myself. A careful report would help.' end
    if lead.topic=='work' then return true,'There is some work I could use your help with.' end
    if private then return true,'There is something I would like to ask of you.' end
    return true,'There is one thing you could help me with.'
end

local thanks={
    cup='Next time I take a drink, I will have a cup of my own.',
    clothing='That looks like the right size. I can finally change out of these old things.',
    book='Something to read tonight! I wonder what is in it.',
    figurine='Let me have a closer look at the carving. Thank you.',
    meal='A cooked meal! It was good of you to remember.',
    poem='I am glad I stayed to hear that verse.',
    music='That performance was just the change I wanted.',
    story='I had never heard it told that way. Thank you for the story.',
}

function task_reply(p,phase,q,count)
    if phase=='unavailable' then
        if q and q.topic=='work' then return 'I do not have a workshop request for you right now.' end
        if q and q.topic=='civic' then return 'I have heard nothing I can send you to check.' end
        if q and q.subject=='family' then return 'I have no family matter to ask you about at present.' end
        return 'There is nothing I need from you just now.'
    end
    local paid=q.compensation and q.compensation~='favor'
    if phase=='declined' then
        if q.kind=='find' or q.kind=='family_find' or q.kind=='family_message' then
            return 'If you happen to hear word of them, I would still like to know.'
        end
        if q.kind=='recital' then return 'Another evening, perhaps.' end
        if q.work_need and p.mood<=-11 then return 'Then I had better see who else has some to spare.' end
        if p.attitude>=20 then return 'I understand. You have your own affairs to see to.' end
        return 'Very well. I will ask someone else.'
    end
    if phase=='terms' then
        if p.attitude<0 or p.trust<=-25 then return 'I would like to be clear about what we are agreeing to.' end
        if q.work_need and (q.quantity or 1)>1 then return 'If you bring part of it first, I can put that to use.' end
        if (q.kind=='find' or q.kind=='family_find') and p.privacy>=20 then return 'I would rather you asked them quietly.' end
        if not paid and p.attitude>=20 then return 'I would take it as a kindness.' end
        return
    end
    if phase=='accepted' then
        if q.personal_need=='clothing' then return 'Hold it up against mine when you come back. The fit matters.' end
        if q.personal_need=='book' then return 'Bring a volume I can open and read. I have little use for blank pages.' end
        if q.kind=='recital' and p.attitude>=20 then return 'I will listen. It is good to have your company.' end
        if q.work_need and p.mood<=-11 then return 'One less thing to worry about. Come find me when you have it.' end
        if q.kind=='scout' and p.seen_trouble then return 'Tell me what you see with your own eyes. We have had enough rumors.' end
        if q.work_need then return 'Bring what we agreed on and I can get back to work.' end
        if q.kind=='find' or q.kind=='family_find' or q.kind=='family_message' then
            return 'Thank you. I will be here waiting for word.'
        end
        if q.kind=='scout' then return 'Take care on the road. I will wait for your report.' end
        if q.kind=='recital' then return 'I look forward to hearing it.' end
        if paid then return 'It is agreed. I will keep your payment ready.' end
        return 'Thank you for agreeing to help.'
    end
    if phase=='partial' then
        if p.attitude>=20 then return ('You have made a good start. Another %d will see me through.'):format(count) end
        if p.mood<=-11 then return ('That helps. I am still short by %d.'):format(count) end
        return ('I have put those supplies away. The workshop still needs %d.'):format(count)
    end
    if phase=='restocked' then
        if p.attitude>=20 then return 'I have enough here now. Save yours for your next journey.' end
        return 'The workshop has been restocked. Keep your materials.'
    end
    if phase=='completed' then
        if q.investigation then
            return q.investigation.kind=='witness_account' and 'I will remember what the witness told you.'
                or 'I am glad you looked. We may never know what began the quarrel.'
        end
        if q.personal_need then
            local answer=reqscript('internal/resident-contracts/personal_needs').completed(q,p)
            if answer then return answer end
            if thanks[q.personal_need] then return thanks[q.personal_need] end
        end
        if q.work_need and p.mood<=-11 then return 'That is the last of what I was missing. At least I can get on with my work.' end
        if q.work_need and p.attitude>=20 then return 'I knew I could count on you. That is all the material I need.' end
        if q.work_need then return 'That is enough for the work. You have my thanks.' end
        if q.kind=='find' then return 'I am grateful you brought word of them.' end
        if q.kind=='scout' then return 'Now I know what happened there. Thank you for making the journey.' end
        if q.kind=='recital' then return 'Thank you for taking the time to perform.' end
        if paid then return 'You have earned what I promised you.' end
        return 'I will remember that you did this for me.'
    end
end

function commission(p,npc,recipe)
    local rating=catalog.skill(npc,recipe.skill)
    local score=p.mood+p.attitude+(p.tone or 0)+p.experience+p.trust//3+p.confidence//4+p.duty//5+
        math.min(21,rating*3)+(p.work_credit or 0)
    local reason=refusal(p,score,-29,false)
    if reason then return false,reason end
    if (p.public_work_credit or 0)>0 then return true,'I heard about your work for this settlement. I can take this order.' end
    if p.attitude>=20 then return true,'For you, I can make time for this.' end
    if rating>=6 then return true,'I have plenty of practice doing this work.' end
    if p.experience>0 then return true,'I know how to do that work here.' end
    if p.mood<=-11 then return true,'I can take this on if we agree on the terms.' end
    return true,'I can take this order.'
end

function terms(p,rating,next_order,worker,recipe,customer_material)
    -- The ordinal and recipe give a repeatable variation for this order.
    local variation=(next_order*17+worker*7+recipe.type*11+recipe.sub*3)%3-1
    local quality=clamp((rating+p.mood//16+p.care//25+variation)//3,0,5)
    local premium=clamp(19+p.greed//4-p.attitude//3-p.mood//4-p.experience//3+
        math.min(12,rating)-(customer_material and 12 or 0)-(p.work_credit or 0)//2,0,50)
    return quality,premium
end
