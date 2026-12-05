local clock,records=100,{facts={},people={}}
local places={[1]={id=1,name='Valley'},[2]={id=2,name='Mountain'}}
local events={}
local modules={
    adventure_economy={contract_news=function(site) return events[site] or {} end},
    world_sites={name=function(site) return site.name end},
    freight_station={official=function() return true end},
    freight_goods={label=function(good) assert(good=='grain');return 'grain' end},
}
local env=setmetatable({
    reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end,
    df={
        global={cur_year=0,cur_year_tick=clock},
        world_site={find=function(id) return places[id] end},
        historical_figure={find=function(id) return {name='Clerk '..id} end},
    },
    dfhack={
        df2utf=function(s) return s end,translation={translateName=function(s) return s end},
        persistent={getWorldData=function() return records end,saveWorldData=function() end},
    },
},{__index=_G})
local knowledge=setmetatable({}, {__index=env})
assert(loadfile('scripts/internal/resident-contracts/npc_knowledge.lua','t',knowledge))()
modules.npc_knowledge=knowledge
local news=setmetatable({}, {__index=env})
assert(loadfile('scripts/internal/resident-contracts/freight_news.lua','t',news))()

local receipt={id=22,receipt_id=19,kind='delivery_counted',source=1,dest=2,heard_at=2,at=clock,
    count=15,remaining=5,good='grain',clerk=23,recipient=23,buyer=24,carrier=25,issuer=26}
news.record(receipt,places[2])
local fact=knowledge.find('freight-commerce/19')
assert(fact.line=='Mountain took in 15 of grain. The house still owes 5.')
assert(knowledge.account(fact,23).mode=='experienced')
for _,id in ipairs{24,25,26,27} do assert(not knowledge.account(fact,id)) end

local letter={}
for field,value in pairs(receipt) do letter[field]=value end
letter.id,letter.kind,letter.at,letter.heard_at,letter.recipient=28,'receipt_received',120,1,26
news.record(letter,places[1])
assert(knowledge.account(fact,26).mode=='reported' and knowledge.account(fact,26).speaker==23)
assert(not knowledge.account(fact,27))
local options,said={},{}
local actor,speaker={hist_figure_id=27},{hist_figure_id=26}
local function row(text,_,run) return {text=text,run=run} end
local context={
    add=function(choice) options[#options+1]=choice end,
    navigation=row,choice=row,
    check=function() return actor,{},speaker,{conv_act={id=2},conv_actce={event_id=3}} end,
    reply=function(line) said[#said+1]=line;return 70+#said end,
    finish=function() end,
    page=function(rows) options=rows end,
}
news.dialogue(actor,{hist_figure_id=24},places[1],context)
assert(#options==0)
news.dialogue(actor,speaker,places[1],context)
assert(#options==1)
options[1].run()
options[1].run()
assert(said[1]=='I heard it from Clerk 23.' and said[2]==fact.line)
assert(knowledge.account(fact,27).mode=='reported' and knowledge.account(fact,27).speaker==26)
local function portion(id,count,remaining)
    return {id=id,receipt_id=id+30,kind='delivery_counted',contract_id='local/3',period=1,
        source=1,dest=2,heard_at=2,at=200,count=count,remaining=remaining,good='grain',clerk=35,recipient=35}
end
events[2]={portion(40,7.5,12.5),portion(41,7.5,5)}
options={}
speaker={hist_figure_id=35}
news.dialogue(actor,speaker,places[2],context)
options[1].run()
assert(#options==1 and options[1].text=='Mountain took in 15 of grain. The house still owes 5.')
assert(#knowledge.for_actor(35)==1)
print('Trade witnesses and letter recipients learn the same receipt through separate grounded accounts.')
