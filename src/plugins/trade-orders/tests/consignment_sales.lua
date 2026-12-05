local modules={}
local function load_module(name)
    local e=setmetatable({reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end},{__index=_G})
    assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',e))()
    modules[name]=e
    return e
end
local function copy(v)
    if type(v)~='table' then return v end
    local out={}
    for k,value in pairs(v) do out[k]=copy(value) end
    return out
end

load_module('living_realms_quality')
local ledger=load_module('freight_ledger')
load_module('trade_demand')
local contracts=load_module('trade_contracts')
local sales=load_module('consignment_sales')
modules.trade={}
modules.trade_policy={}
modules.freight_station={}
local buyers=load_module('consignment_buyers')
local good='BOOK:-1:1:2'
local world=ledger.new(0)
local t=ledger.town(world,{site=10,market=true,people=20,cash=60,issuer=101},0)
local dest=ledger.town(world,{site=20,market=true,people=20,cash=200,issuer=201},0)
dest.projects={['job/3']={worker=200,good=good,count=5,until_tick=ledger.WEEK}}
dest.market_sample={at=0,goods={[good]={price=16}}}
dest.goods[good]={base=4}
local route={distance=2,ticks=ledger.DAY,cost=2,capacity=4}
local entry={id=91,owner=1,broker=2,site=10,mint=55,price=5,count=8,held=8,quality=1,
    listing=1,listed=0,kg=1.2,base=4,good=good,materials={}}
world.consignments={wares={['91']=entry},proceeds={},pending={}}
local opts={consignment_allowed=function() return true end,consignment_yield=function() return 1 end,
    consignment_change=function() return true end}
assert(not sales.quote(world,t,dest,route,101,0,opts))
t.portage={at=0,carriers={['101']={kg=4,animals={42}}}}
local plan=assert(sales.quote(world,t,dest,route,101,0,opts))
assert(plan.count==3 and plan.cost==4 and entry.count==8 and t.cash==60)
t.contract_reserved=56
assert(not sales.quote(world,t,dest,route,101,0,opts))
t.contract_reserved=0
opts.consignment_yield=function() return 0.2 end
assert(not sales.quote(world,t,dest,route,101,0,opts))
opts.consignment_yield=function() return 1 end
local trip=assert(sales.dispatch(world,t,dest,route,101,0,opts))
local first=world.consignments.sales[tostring(trip.consignment_id)]
assert(entry.count==5 and entry.held==8 and first.payment.value==15 and first.payment.available_before==60)
assert(t.cash==41 and first.payment.mint==55 and trip.pack_animals[1]==42 and not next(trip.cargo))
dest.cash=11
sales.arrive(world,trip,ledger.DAY,opts,true)
assert(first.resale.count==1 and first.resale.buyer==201 and first.resale.unit_price==10)
assert(first.resale.paid==10 and dest.cash==1 and trip.cash==10 and first.unsold==2)
local cold=copy(world)
local restored=cold.shipments[tostring(trip.id)]
sales.arrive(cold,restored,2*ledger.DAY,opts,true)
sales.home(cold,restored,3*ledger.DAY)
sales.home(cold,restored,3*ledger.DAY)
local spent=cold.consignments.sales[tostring(restored.consignment_id)]
assert(spent.payment.value==15 and #spent.claims==2 and spent.claims[2].count==2 and spent.claims[2].owner==101)
assert(cold.towns['20'].cash==1 and cold.towns['20'].stock[good]==nil)

-- Contract purchases cover only the unclaimed quantity. Sale at the destination
-- settles the signed price even after the posted spot price drops.
local c={id=80,phase='confirmed',source=10,dest=20,good=good,count=3,due=10*ledger.DAY,period=1,periods=1,
    terms={},buyer=210,receiver=201,issuer=101,unit_price=14,delivered=0}
world.supply_contracts={['80']=c}
dest.cash=200
dest.market_sample=nil
c.unit_price=4
local loss=assert(sales.quote(world,t,dest,route,101,1,opts))
assert(loss.contract==c and loss.profit<0 and entry.count==5)
c.unit_price=14
local committed=assert(sales.dispatch(world,t,dest,route,101,1,opts))
assert(c.consignment_due==3 and contracts.uncovered(c)==0)
sales.arrive(world,committed,ledger.DAY+1,opts,true)
assert(c.phase=='complete' and c.delivered==3 and committed.cash==42 and c.consignment_due==0)

-- A funded named project buys from off-map custody; another resident without
-- an active need receives a refund. Duplicate daily passes leave the same sale.
local data=world.consignments
t.projects={['job/7']={worker=75,good=good,count=1,building=17,until_tick=8000}}
local bid={buyer=75,broker=2,owner=1,site=10,original=91,listing=1,need='job/7',building=17,count=1,
    value=5,price=5,at=1,expires=8000,coins={{id=81,amount=5,batch=6}}}
data.bids={yes=bid,no=copy(bid)}
data.bids.no.buyer=76
data.filled={}
local previous=entry.count
buyers.day(world,3000,opts.consignment_allowed)
assert(entry.count==previous-1 and entry.held==8 and data.bids.no.refund and data.bids.yes==nil)
local cash=data.proceeds['10/2/1']
assert(#cash==1 and cash[1].id==81)
local last=data.sales[tostring(data.next_sale)]
assert(last.buyer==75 and last.original==91 and last.payment.need=='job/7' and last.claims[1].count==1)
buyers.day(world,3000,opts.consignment_allowed)
assert(#cash==1 and entry.count==previous-1)
print('Funded consignment bids and company trips retain the original, fixed seller proceeds, budgets, capacity and cold receipts.')

-- A new named demand appears *after* departure. This buyer did not previously
-- bid or leave money at the counter; a later freight wage is spendable by them.
t.projects['job/99']={worker=88,good=good,count=1,building=51,until_tick=9000}
local read=function(_,_,who) return {unit={hist_figure_id=who},inventory={}} end
local available=function(who) return who==88 end
modules.trade.reward_coins=function(issuer,value,minted)
    assert(issuer.civ_id==55 and value==5 and minted)
    return {{batch=5,stack=1}}
end
local before=entry.count
buyers.remote(world,4000,20,available,opts.consignment_allowed,read)
assert(entry.count==before and not data.bids['10/88/job/99'])
world.carrier_funds['88']=6
buyers.remote(world,4200,20,available,opts.consignment_allowed,read)
local later=data.sales[tostring(data.next_sale)]
assert(entry.count==before-1 and later.buyer==88 and later.payment.off_map and later.payment.kind=='earnings')
assert(later.payment.available_before==6 and world.carrier_funds['88']==1 and later.payment.building==51)
buyers.remote(world,5500,20,available,opts.consignment_allowed,read)
assert(world.carrier_funds['88']==1 and later.claims[1].owner==88)
print('A new off-map project spends its named buyer’s actual earned balance after departure.')

-- The source listing can disappear after a complete physical pickup. At the
-- destination only the surviving unit on the moving receipt can be resold.
local shipment_world=ledger.new(0)
local origin=ledger.town(shipment_world,{site=10,market=true,people=20,cash=60,issuer=101},0)
local market=ledger.town(shipment_world,{site=20,market=true,people=20,cash=200,issuer=201},0)
origin.portage={at=0,carriers={['101']={kg=12,animals={}}}}
market.projects={['job/1']={good=good,count=3,until_tick=ledger.WEEK}}
market.market_sample={at=0,goods={[good]={price=16}}}
local stock=copy(entry)
stock.count,stock.held=2,2
shipment_world.consignments={wares={['91']=stock}}
local calls=0
local movement=copy(opts)
movement.consignment_load=function(w,s)
    calls=calls+1
    local sale=w.consignments.sales[tostring(s.consignment_id)]
    sale.transport={id=21,original=91,listing=stock.listing,good=stock.good,base=4,quality=1,
        held=2,count=2,carrier=s.members[1]}
    w.consignments.in_transit={['21']=sale.id}
    w.consignments.wares['91']=nil
end
movement.consignment_onboard=function(sale)
    assert(sale.transport.id==21 and sale.transport.carrier==101)
    return 1,false
end
local loaded=assert(sales.dispatch(shipment_world,origin,market,route,101,0,movement))
local receipt=shipment_world.consignments.sales[tostring(loaded.consignment_id)]
assert(calls==1 and not shipment_world.consignments.wares['91'] and receipt.payment.value==10)
sales.arrive(shipment_world,loaded,ledger.DAY,movement,true)
sales.arrive(shipment_world,loaded,ledger.DAY,movement,true)
assert(receipt.lost==1 and receipt.resale.count==1 and #receipt.claims==1 and receipt.claims[1].owner==201)
assert(origin.cash==46 and market.cash==200-receipt.resale.paid and receipt.payment.value==10)
print('Destination settlement uses the carrier’s surviving tracked original even after the source listing is exhausted.')
