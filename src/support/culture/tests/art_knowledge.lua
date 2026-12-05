local root='scripts/internal/resident-contracts/'
local stamp={cur_year=100,cur_year_tick=20}
local actor,lender,reader,outsider={hist_figure_id=10},{hist_figure_id=20},{hist_figure_id=30},{hist_figure_id=40}
local work={id=55,author=10,title='Song of Rain',poetic_form=13}
local history={[22]={id=22}}
local storage,modules={},{}
local function clone(value)
    if type(value)~='table' then return value end
    local result={}
    for k,v in pairs(value) do result[k]=clone(v) end
    return result
end
local api={persistent={getWorldData=function(key,default) return clone(storage[key] or default) end,
    saveWorldData=function(key,value) storage[key]=clone(value) end},df2utf=function(s) return s end}
local d={global=stamp,written_content={find=function(id) if id==work.id then return work end end},
    history_event={find=function(id) return history[id] end},performance_event_type={POETRY_RECITAL=1,STORYTELLING_EVENT=2}}
local signals=0
modules.world_sites={local_site=function() return {id=77} end}
modules.npc_evolution={signal=function() signals=signals+1 end}
local function load(name)
    local env=setmetatable({df=d,dfhack=api,reqscript=function(path) return assert(modules[path:match('[^/]+$')]) end},{__index=_G})
    assert(loadfile(root..name..'.lua','t',env))()
    modules[name]=env
    return env
end
local shared=load('npc_knowledge')
local art=load('art_knowledge')
local original={id=300}
local authored=assert(art.authored(actor,work,original))
assert(authored.key=='art/work/55' and shared.account(authored,10).mode=='experienced')
assert(not shared.account(authored,20) and art.authored(actor,work,original)==authored)
art.copied(lender,{id=301},{55},300)
local copy=assert(shared.find('art/copy/301/55'))
assert(copy.roles.author==10 and copy.roles.scribe==20 and copy.source.source_item==300)
assert(shared.account(copy,20).mode=='experienced' and not shared.account(copy,10))

local native={activity=9,event=0,kind=1,title=work.title,piece=55,forms={13},completed_year=100,completed_tick=21,site=77}
local recital=assert(art.performance(native,{{figure=20}},{30}))
assert(recital.key=='art/performance/9/0' and shared.account(recital,20).mode=='experienced')
assert(shared.account(recital,30).mode=='witnessed' and not shared.account(recital,10))
assert(#art.performed_for(40,20)==0 and #art.performed_for(30,20)==0)
assert(art.tell_memory(reader,outsider,{episode='performance/9/0'}).mode=='reported')
assert(art.performed_for(40,20)[1]==recital and #art.performed_for(40,10)==0)
local story={activity=10,event=0,kind=2,title='a story',piece=-1,form=22,completed_year=100,completed_tick=21,site=77}
local tale=assert(art.performance(story,{{figure=20}},{30}))
assert(tale.kind=='art_story' and tale.source.depicted_event_id==22 and not shared.find('history/22'))

local donation={item=301,source=300,title=work.title,contents={55},author=10,scribe=20,donor=40,site=77,library=3,year=100,tick=20}
local given=assert(art.donation(outsider,donation,true))
assert(signals==1 and not shared.account(given,30) and not shared.account(given,10))
local r={item=301,work=55,site=77,library=3,year=100,tick=24,activity=20,event=0,
    checkout={bookcase=60,unit=11,observer=40}}
local reading=assert(art.read(reader,r,donation,40))
assert(reading.roles.reader==30 and reading.roles.scribe==20 and reading.source.bookcase_id==60)
assert(shared.account(reading,30).mode=='experienced' and shared.account(reading,40).mode=='witnessed')
assert(not shared.account(reading,10) and not shared.account(reading,20) and not shared.account(given,30))
assert(not art.thanked(outsider,reader,donation,true,2))
assert(art.disclose(outsider,reader,donation)==given and shared.account(given,30).speaker==40)
local thanks=assert(art.thanked(outsider,reader,donation,true,2))
assert(thanks.roles.librarian==30 and thanks.privacy=='public' and not shared.account(thanks,10))
local inv={item=300,work=55,site=77,year=100,tick=26,report=18}
local own_read=assert(art.read(outsider,inv))
assert(own_read.source.report_id==18 and not shared.account(own_read,10))

local loan={lender=20,item=302,title='The Mountains',due=stamp.cur_year*403200+80,grace_until=stamp.cur_year*403200+120}
local borrowed=assert(art.loan(actor,lender,loan,1,'borrow',77))
local tardy=assert(art.loan(actor,lender,loan,1,'overdue',77,'overdue'))
assert(borrowed.privacy=='confidential' and tardy.kind=='book_loan_overdue')
assert(shared.account(tardy,10).mode=='simulated' and not shared.account(tardy,30))
assert(not shared.tell(tardy,20,30,{channel='native_dialogue'}) and not shared.tell(borrowed,10,40,{channel='extension_encounter'}))
loan.settled={item=330,credit=-2}
local compensated=assert(art.loan(actor,lender,loan,1,'give_compensation',77,'overdue'))
assert(compensated.source.item_id==302 and compensated.source.settlement_item==330)
local legacy={kind='performance',site=77,created_tick=40320001,
    payload={activity=30,event=0,performance_kind=1,work=55,form=13,title=work.title},
    evidence={{kind='performed',mode='witnessed',activity_id=30,actor=20}}}
assert(not art.from_spoken_receipt(legacy,outsider) and not shared.find('art/performance/30/0'))
assert(art.from_spoken_receipt(legacy,lender) and not art.from_spoken_receipt(legacy,lender))
assert(art.tell_memory(lender,outsider,{episode='performance/30/0'}).speaker==20)
shared.reset()
assert(shared.account(tardy.key,20).stance=='occurred' and not shared.account(tardy.key,40))
assert(#art.performed_for(40,20)==2)
print('Art facts preserve exact source identity, witnessed roles, hearsay and confidential loan standing through reload.')
