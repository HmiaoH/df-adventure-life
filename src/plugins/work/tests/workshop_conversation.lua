local path='scripts/internal/resident-contracts/'
local counters={unconscious=0,stunned=0,webbed=0,suffocation=0}
local adv={id=1,hist_figure_id=10,pos={x=0,y=2,z=0}}
local npc={id=2,hist_figure_id=20,pos={x=2,y=2,z=0},status={current_soul={personality={traits={}}}},
    counters=counters,flags1={},military={squad_id=-1},profession=3}
local book={companion_workshop={owner=10,handoff={id=30},state='pending'}}
local offer={id=30,label='Construct bed',skill=1,profession=6,state='pending'}
local c={open=true,conv_act={},conv_actce={participants={{},{}},flags={},menu=1}}
local speech={}
local follower,listener,attitude,skill=npc,npc,0,0
local took,cancelled=0,0
local jobs={
    workshop_worker=function() return follower end,
    workshop_offer=function(_,_,person)
        if person==npc and book.companion_workshop and book.companion_workshop.state=='pending' then return offer end
    end,
    workshop_accept=function(_,_,person,id,delay)
        assert(person==npc and id==offer.id and delay>=0)
        took=took+1
        local task=book.companion_workshop
        task.state,task.worker_hf='agreed',npc.hist_figure_id
        offer.state='agreed'
        return offer
    end,
    workshop_progress=function(_,_,person,id)
        if person==npc and took>0 and cancelled==0 and (not id or id==offer.id) then return offer end
    end,
    workshop_cancel=function(_,_,person,id)
        assert(person==npc and id==offer.id)
        cancelled=cancelled+1
        book.companion_workshop=nil
        return true
    end,
}
local native={partner=function() return listener end,say=function(_,actor,line)
    speech[#speech+1]={actor,line}
end}
local affinity={facet=function() return 0 end,relationship=function() return attitude end}
local deps={native_conversation=native,native_affinity=affinity,fort_jobs=jobs}
local env=setmetatable({
    reqscript=function(name) return assert(deps[name:match('[^/]+$')],name) end,
    df={conversation_state_type={MainMenu=1,RespondGreeting=2},historical_figure={find=function() end}},
    dfhack={world={getAdventurer=function() return adv end},units={
        isBaby=function() return false end,isChild=function() return false end,
        getEffectiveSkill=function() return skill end,
    }},
},{__index=_G})
assert(loadfile(path..'workshop_conversation.lua','t',env))()
assert(env.context(c,adv,book)==npc)
follower=nil
assert(not env.context(c,adv,book))
follower=npc;npc.pos.x=6
assert(not env.context(c,adv,book))
npc.pos.x=2;c.conv_actce.participants[3]={}
assert(not env.context(c,adv,book))
c.conv_actce.participants[3]=nil
local prompt=env.rows(c,adv,book,npc)[1]
assert(prompt.text=='Could you take over "Construct bed" at the workshop?')
c.conv_actce.flags.dismissed=true
prompt.run()
assert(#speech==0 and took==0)
c.conv_actce.flags.dismissed=false
attitude=-40
prompt.run()
assert(#speech==2 and speech[2][1]==npc and speech[2][2]:find('someone else',1,true) and took==0)
attitude=0;offer.busy=true
prompt.run()
assert(speech[4][2]=='Ask me again when I am done here.' and took==0)
npc.profession=6
local delay,line=env.answer(offer,adv,npc)
assert(delay==0 and line:find('I will take it',1,true))
npc.profession=3;skill=6
assert(env.answer(offer,adv,npc)==0)
offer.busy=false;offer.missing_tool=true;offer.tool='Edged tool'
counters.stunned=1
assert(not env.answer(offer,adv,npc))
counters.stunned=0
prompt.run()
assert(speech[6][2]=='I will take it. Please bring a suitable edged tool.' and took==1)
prompt.run()
assert(#speech==6 and took==1)
local rows=env.rows(c,adv,book,npc)
assert(#rows==2 and rows[1].text=='How is "Construct bed" coming along?')
rows[1].run()
assert(speech[8][2]=='I am waiting for a suitable edged tool.')
listener={id=3,hist_figure_id=30,pos=npc.pos}
rows[2].run()
assert(#speech==8 and cancelled==0)
listener=npc
rows[2].run()
rows[2].run()
assert(#speech==10 and cancelled==1 and not env.context(c,adv,book))
print('Companion workshop topics guard addressed party members, bind only on agreement and reject stale inputs.')
