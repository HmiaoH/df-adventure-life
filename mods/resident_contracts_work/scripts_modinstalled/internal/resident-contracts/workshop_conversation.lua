--@ module=true
local loaded,gate=pcall(reqscript,'internal/resident-contracts/social_gate')
if not loaded or not gate or not gate.can_transact then
    gate={can_respond=function() return true end,can_offer=function() return true end,
        can_transact=function() return true end,line=function() return '' end}
end
local jobs=reqscript('internal/resident-contracts/fort_jobs')
local affinity=reqscript('internal/resident-contracts/native_affinity')
local native=reqscript('internal/resident-contracts/native_conversation')

local unavailable='That workshop job is no longer available.'

local function current_partner(c,adv)
    if not c.open or c.selecting_conversation or not c.conv_act or not c.conv_actce
            or c.conv_actce.flags.dismissed or #c.conv_actce.participants~=2 then return end
    local menu=c.conv_actce.menu
    if menu~=df.conversation_state_type.MainMenu then return end
    local npc=native.partner(c,adv)
    if not npc or npc.hist_figure_id<0 or npc.pos.z~=adv.pos.z or
            math.abs(npc.pos.x-adv.pos.x)>5 or math.abs(npc.pos.y-adv.pos.y)>5 or
            dfhack.units.isChild(npc) or dfhack.units.isBaby(npc) or
            jobs.workshop_worker(adv,npc.id)~=npc then return end
    return npc
end

function context(c,adv,book)
    local job=book and book.companion_workshop
    if not job or not job.handoff or job.owner~=adv.hist_figure_id then return end
    local npc=current_partner(c,adv)
    if not npc or job.worker_hf and job.worker_hf~=npc.hist_figure_id then return end
    return npc, table.concat({npc.id,job.handoff.id,job.state or '',job.worker_hf or -1},'/')
end

local function work_condition(npc,adv)
    local counters=npc.counters
    if npc.flags1.caged or npc.flags1.projectile or counters.unconscious>0 or
            counters.stunned>0 or counters.webbed>0 or counters.suffocation>0 then
        return true,'I cannot take on workshop work in my current condition.'
    end
    local allowed,state=gate.can_offer(npc,adv)
    return not allowed,state and gate.line(state)
end

function answer(offer,adv,npc)
    local blocked,reason=work_condition(npc,adv)
    if blocked then
        return nil,reason
    end
    local hf=df.historical_figure.find(npc.hist_figure_id)
    local attitude=affinity.relationship(hf,adv.hist_figure_id)
    local soul=npc.status.current_soul
    local personality=soul and soul.personality
    local rating=offer.skill and offer.skill>=0 and dfhack.units.getEffectiveSkill(npc,offer.skill) or 0
    local profession=offer.profession and offer.profession>=0 and
        (npc.profession==offer.profession or npc.profession2==offer.profession)
    local committed=npc.military and npc.military.squad_id>=0
    local score=18+attitude+affinity.facet(personality,'ALTRUISM')//3+
        affinity.facet(personality,'DUTIFULNESS')//4+affinity.facet(personality,'CONFIDENCE')//5+
        math.min(rating,12)*2+(profession and 18 or 0)-(committed and 12 or 0)
    if attitude<=-30 or score<0 then return nil,'I would rather leave that work to someone else.' end
    if offer.busy and score<27 then return nil,'Ask me again when I am done here.' end
    if offer.missing_tool then
        return 0, offer.tool and ('I will take it. Please bring a suitable %s.'):format(offer.tool:lower())
            or 'I will take it. Please bring the tool for this job.'
    end
    if offer.busy or committed and score<40 then
        return offer.busy and 0 or 12,'I will take it and come to the workshop when I am free.'
    end
    return 0,'I will take it. I can head to the workshop now.'
end

local function status(job)
    if job.state=='working' then
        return ('I am working on it. About %d turns remain.'):format(math.max(0,job.remaining or 0))
    end
    if job.state=='walking' then return 'I am on my way to the workshop.' end
    if job.missing_tool then
        return job.tool and ('I am waiting for a suitable %s.'):format(job.tool:lower())
            or 'I am waiting for the tool for this job.'
    end
    if job.busy then return 'I will come to the workshop when I finish my other work.' end
    if job.reason then return job.reason end
    return 'I have agreed to do it and am waiting to start.'
end

local function action(c,adv,book,npc,id,kind,verb,label)
    local caption=verb:format(label)
    local function run()
        if dfhack.world.getAdventurer()~=adv or current_partner(c,adv)~=npc then return end
        local row
        if kind=='offer' then row=jobs.workshop_offer(book,adv,npc)
        else row=jobs.workshop_progress(book,adv,npc,id) end
        if not row or row.id~=id then return end
        native.say(c,adv,caption,true)
        local line
        if kind=='offer' then
            local delay,response=answer(row,adv,npc)
            line=response
            if delay then
                local agreed,reason=jobs.workshop_accept(book,adv,npc,id,delay)
                if not agreed then line=reason or unavailable end
            end
        elseif kind=='cancel' then
            local stopped,reason=jobs.workshop_cancel(book,adv,npc,id)
            line=stopped and 'I have stopped work and left the remaining materials here.' or reason or unavailable
        else
            line=status(row)
        end
        native.say(c,npc,line,false)
    end
    return {text=caption,words='workshop companion '..kind..' '..label,prominent=true,defer_speech=true,run=run}
end

function rows(c,adv,book,npc)
    if not npc or not gate.can_offer(npc,adv) then return {} end
    local offer=jobs.workshop_offer(book,adv,npc)
    if offer then
        return {action(c,adv,book,npc,offer.id,'offer','Could you take over "%s" at the workshop?',offer.label)}
    end
    local work=jobs.workshop_progress(book,adv,npc)
    if not work then return {} end
    return {
        action(c,adv,book,npc,work.id,'progress','How is "%s" coming along?',work.label),
        action(c,adv,book,npc,work.id,'cancel','Please stop working on "%s".',work.label),
    }
end
