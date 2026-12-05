local modules={}
local function load_module(name)
    local e=setmetatable({reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end},{__index=_G})
    assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',e))()
    modules[name]=e
    return e
end
load_module('living_realms_quality')
local ledger=load_module('freight_ledger')
local demand=load_module('trade_demand')
local contracts=load_module('trade_contracts')
local good='PLANT:-1:419:7'
local function market()
    local state=ledger.new(0)
    local a=ledger.town(state,{site=10,people=4,issuer=101,cash=10000,stock={[good]=300},
        supply={[good]=10},goods={[good]={base=6}},industries={}},0)
    local b=ledger.town(state,{site=20,people=60,issuer=201,cash=10000,industries={}},0)
    ledger.route(state,10,20,{ticks=ledger.DAY,high_pass=true,capacity=24})
    return state,a,b
end

local state,a,b=market()
local tick=6*ledger.DAY
contracts.day(state,tick,{}, {b})
local _,c=next(state.supply_contracts)
assert(c and c.phase=='proposed' and c.purpose=='food' and c.periods==4)
assert(#contracts.open(state,10)==0 and a.stock[good]==300)
for i=1,3 do
    tick=tick+ledger.DAY
    local l=state.letters[i]
    assert(not contracts.deliver(state,l,tick-1,{}))
    assert(contracts.deliver(state,l,tick,{}))
    assert(not contracts.deliver(state,l,tick,{}))
    if i<3 then assert(#contracts.open(state,10)==0) end
end
local open=assert(contracts.open(state,10)[1])
assert(open==c and c.terms['1'].count==10 and a.stock[good]==290)
assert(a.contract_reserved>0 and b.contract_reserved>0)
local qa=assert(contracts.quote(state,c,301,{now=tick}))
local rival=assert(contracts.quote(state,c,302,{now=tick}))
local held=a.contract_reserved
local no,reason=ledger.sign(state,qa,301,{now=tick,transfer=function() return false end})
assert(not no and reason=='payment-failed' and a.contract_reserved==held and not ledger.active(state,301))
local first=assert(ledger.sign(state,qa,301,{now=tick}))
assert(not ledger.sign(state,rival,302,{now=tick}))
local second=assert(ledger.sign(state,assert(contracts.quote(state,c,302,{now=tick})),302,{now=tick}))
local third=assert(ledger.sign(state,assert(contracts.quote(state,c,303,{now=tick})),303,{now=tick}))
assert(first.rows[1].count+second.rows[1].count+third.rows[1].count==c.count)
assert(#contracts.open(state,10)==0 and a.stock[good]==300-c.count)
local width=demand.passage(state,10,20,tick)
assert(width.capacity==0)
local witness={site=20,clerk=201,point={x=14,y=12,z=1}}
for _,order in ipairs{first,second} do assert(ledger.report(state,order.id,order.owner,201,20,{now=tick})) end
local cash=a.cash
local result=assert(ledger.inspect_batch(state,{{id=first.id,evidence=witness},{id=second.id,evidence=witness}},
    201,{{good=good,count=8,quality=0,base=6}},{now=tick}))
assert(#result==2 and c.delivered==8 and b.stock[good]==8)
assert(first.goods_received==4 and second.goods_received==4 and a.cash==cash+8*c.unit_price)
assert(not ledger.inspect(state,first.id,201,{{good=good,count=8}},{now=tick,evidence=witness}))
local receipt
for _,letter in ipairs(state.letters) do
    if letter.kind=='goods_receipt' and letter.job_id==first.id then receipt=letter end
end
assert(receipt and not contracts.deliver(state,receipt,tick))
assert(contracts.deliver(state,receipt,receipt.at))
local news=state.contract_events[#state.contract_events]
assert(news.kind=='receipt_received' and news.receipt_id==first.id and news.clerk==201 and news.heard_at==10)

-- Only actual public shelf stock covers consumption and claims in transit cover
-- the requested horizon when their scheduled arrival falls inside it.
local before=demand.forecast(state,b,'food',good,tick,tick)
ledger.set_shelf(b,412,good,5,6)
assert(demand.forecast(state,b,'food',good,tick,tick).available==before.available)
ledger.set_shelf(b,412,good,5,6,true)
assert(demand.forecast(state,b,'food',good,tick,tick).available==before.available+5)
assert(demand.forecast(state,b,'food',good,tick,tick+2*ledger.DAY).imports==third.rows[1].count)
assert(demand.passage(state,10,20,3*demand.SEASON).closed)

-- A one-time native job can request a material its residents do not routinely
-- consume. A completed local project cancels the exchange of proposals.
local projects,source,dest=market()
dest.people=1
source.stock[good]=0
local stone='BOULDER:-1:0:5'
ledger.adjust_stock(source,stone,22,{base=5})
dest.projects={['job/82/0']={good=stone,count=3,building=72,worker=220,until_tick=tick+ledger.WEEK}}
contracts.day(projects,6*ledger.DAY,{}, {dest})
local _,request=next(projects.supply_contracts)
assert(request.project=='job/82/0' and request.periods==1 and request.requester==220 and request.required_at==72)
assert(contracts.deliver(projects,projects.letters[1],7*ledger.DAY))
dest.projects={}
assert(contracts.deliver(projects,projects.letters[2],8*ledger.DAY) and request.phase=='cancelled')

-- One claimed shopping list ties up the unsold portion at that named keeper.
local shop_state,origin,buyer=market()
local sc={id='shop',source=10,dest=20,buyer=201,issuer=101,good=good,count=15,unit_price=12,
    purpose='food',due=demand.SEASON,period=1,periods=1,phase='confirmed'}
shop_state.supply_contracts={shop=sc}
contracts.day(shop_state,ledger.DAY,{}, {})
local pieces={{good=good,quality=0,count=10,base=6,unit_price=7,shop={site=10,building=1,holder=501}}}
local bill=assert(contracts.quote(shop_state,sc,301,{now=ledger.DAY,stock_list=pieces}))
local shop_job=assert(ledger.sign(shop_state,bill,301,{now=ledger.DAY,stock_list=pieces}))
assert(shop_job.purchase_budget==70 and not contracts.quote(shop_state,sc,302,{now=ledger.DAY,stock_list=pieces}))
pieces[1].count=15
assert(contracts.quote(shop_state,sc,302,{now=ledger.DAY,stock_list=pieces}))
assert(not contracts.quote(shop_state,sc,301,{now=ledger.DAY,stock_list=pieces}))
contracts.release(shop_state,sc)
assert(origin.stock[good]==300 and origin.contract_reserved==0)

-- A buyer's failure stays in the correct accounts; a closed road prevents
-- charging either side for a season in which the route is unusable.
local default,house,site=market()
site.lr_treasury,site.households=2,3
local order={id='lr/7',source=10,dest=20,buyer=201,issuer=101,good=good,purpose='food',count=5,
    unit_price=12,penalty=2,period=1,periods=4,phase='confirmed',due=2*ledger.DAY,
    lr_shared=true,lr_worked=true,lr_short=true}
default.supply_contracts={['lr/7']=order}
contracts.day(default,order.due,{}, {})
assert(order.phase=='defaulted' and order.default_side=='buyer' and order.debt==5)
assert(site.lr_treasury==-3 and site.households==3 and house.cash==10005)
print('Autonomous trade negotiates, reserves, apportions, inspects and accounts for the same finite contracts.')

local competition,s1,customer=market()
s1.stock[good]=8
customer.people=20
local s2=ledger.town(competition,{site=30,people=10,issuer=304,cash=10000,stock={[good]=10},
    goods={[good]={base=6}}},tick)
ledger.route(competition,s2.site,customer.site,{ticks=ledger.DAY})
contracts.day(competition,6*ledger.DAY,{}, {customer})
local houses={}
for _,candidate in pairs(competition.supply_contracts) do houses[candidate.source]=true end
assert(houses[10] and houses[30])
for d=7,9 do
    for _,l in ipairs(competition.letters) do contracts.deliver(competition,l,d*ledger.DAY) end
end
local committed=0
for _,candidate in pairs(competition.supply_contracts) do
    assert(candidate.phase=='confirmed' and candidate.buyer==201 and candidate.receiver==201)
    committed=committed+candidate.count
end
assert(committed==13)

ledger.dfhack={matinfo={decode=function(mt,mi)
    return {material={flags={EDIBLE_COOKED=mt==420 and mi==7}}}
end}}
assert(demand.group('PLANT:-1:419:7')==nil)
assert(demand.group('POWDER_MISC:-1:420:7')=='food')
assert(demand.group('POWDER_MISC:-1:419:7')==nil)
ledger.dfhack=nil
