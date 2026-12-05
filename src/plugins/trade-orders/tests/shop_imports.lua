local state,clock,law={},0,true
local item={id=50,flags={}}
local merchant={id=77}
local coins=100
local calls=0
local resolved={id=9,died_year=-1}
local source={id=3,cur_owner_id=8}
local df={historical_figure={find=function()return resolved end},world_site={find=function()return source end},
    item={find=function()return item end}}
local modules={calendar={now=function()return clock end,native_now=function()return clock end},
    adventure_economy={get_state=function()return state end,save=function()end},
    trade_policy={route=function()return law end,good=function()return true end,actor_trade=function()return true end},
    world_sites={},workshop_builtins={},order_recipes={},
    freight_goods={public_order_lot=function(keeper) calls=calls+1;item.owner=keeper;return {item} end},
    trade={exact_coin_payment=function(_,_,amount) if coins>=amount then return {{id=7,n=amount}} end end,
        deposit=function(_,rows,held) held[1]=rows[1];coins=coins-rows[1].n end,settle=function()end}}
local function load_module(name)
    local env=setmetatable({df=df,reqscript=function(path)return assert(modules[path:match('[^/]+$')],path) end},
        {__index=_G})
    assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',env))()
    modules[name]=env
    return env
end
load_module('living_realms_quality')
local ledger=load_module('freight_ledger')
load_module('trade_demand')
local net=load_module('shop_trade_network')
local imp=load_module('shop_imports')
state=ledger.new(0)
local good='THREAD:-1:404:7'
local towns={}
for i=1,3 do
    towns[i]=ledger.town(state,{site=i,people=5,cash=10,issuer=9,stock=i==3 and {[good]=3} or {}},0)
end
for i=1,2 do
    ledger.route(state,i,i+1,{road=true,ticks=1200,capacity=4})
    ledger.record_commerce(state,i,i+1,1)
end
local r=net.routes(state,1,77,clock,good,2)[3]
r.owner,r.supplier,r.grade,r.price=8,9,0,ledger.price(towns[3],good,0)*2
local spec={good=good,units=2}
local o={site=1,worker=77,owner=4,remote={}}
imp.reserve(spec,r,o)
assert(ledger.quantity(towns[3],good)==1)
assert(not pcall(imp.reserve,spec,r,{site=1,worker=77,owner=5,remote={}}))
local rec=imp.progress(o)
assert(rec.step==2 and rec.stage=='travelling' and calls==0)
clock=600
law=false
imp.progress(o)
clock=1800
imp.progress(o)
assert(rec.step==2 and rec.blocked==600 and not imp.diversion(o))
law=true
imp.progress(o)
assert(rec.due==2400)
clock=2400
imp.progress(o)
assert(rec.step==1 and rec.stage=='travelling')
clock=3600
imp.progress(o)
assert(rec.stage=='arrived' and calls==0)
assert(imp.unload(rec,merchant)[1]==50 and imp.unload(rec,merchant)[1]==50 and calls==1)
assert(not imp.clear(o,merchant) and coins==100)
o.remote.paid=true
assert(imp.clear(o,merchant) and imp.clear(o,merchant))
assert(coins==100-r.price-r.freight and towns[3].cash==10+r.price+1 and towns[2].cash==11)
local again={site=1,worker=77,owner=5,remote={}}
local last={good=good,units=1}
r.price=ledger.price(towns[3],good,0)
imp.reserve(last,r,again)
assert(imp.cancel(again) and imp.cancel(again) and towns[3].stock[good]==1)
print('A forwarded order reserves real source stock, waits at a closure and clears each payment once.')

-- A workshop's quoted object travels as the same ID and settles to its owner.
local held={id=83,owner=merchant,flags={},getStackSize=function()return 1 end}
df.item.find=function(id) if id==held.id then return held end end
modules.trade.transferable_original=function(it,u)return it.owner==u end
modules.adventure_economy.item_key=function()return good end
modules.trade_policy.item=function()return true end
modules.shop_peer_supply={inspect=function()return {good=good,count=1,price=7,item=83} end}
local native_deposit=modules.trade.deposit
modules.trade.deposit=function(who,parts,escrow)
    if parts[1].id==83 then
        assert(who==held.owner)
        held.owner=nil
        escrow[1]={id=83,sealed=true}
    else native_deposit(who,parts,escrow) end
end
modules.trade.deliver_deposit=function(escrow,who)
    assert(escrow[1].id==83)
    held.owner,escrow[1].released=who,true
end
-- Add DFHack's native item owner accessor to the module sandbox.
imp.dfhack={items={getOwner=function(it)return it.owner end}}
local peer={site=1,worker=77,owner=5,remote={shop={role='Cloth'}}}
r.price,r.peer_key=7,'thread'
imp.reserve(last,r,peer)
local job=imp.progress(peer)
assert(job.stage=='packing' and towns[3].stock[good]==1 and peer.remote.peer.item==83)
assert(imp.pack(job,merchant,{83}) and held.owner==nil)
clock=clock+3600
assert(imp.progress(peer).stage=='arrived')
local keeper={id=6}
assert(imp.unload(job,keeper)[1]==83 and held.owner==keeper and calls==1)
peer.remote.paid=true
assert(imp.clear(peer,keeper) and towns[3].workshop_dues['9']==7 and towns[3].stock[good]==1)

-- A detour changes the signed price and itinerary only when the customer
-- agrees, and preserves the leg the supplier has already completed.
local planned=net.routes(state,1,77,clock,good,1)[3]
planned.owner,planned.supplier,planned.grade,planned.price=8,9,0,ledger.price(towns[3],good,0)
local terms=imp.quote({good=good},planned,1)
local rerouted={site=1,worker=77,owner=5,price=terms.total,remote={route=planned,terms=terms}}
modules.adventure_economy.currency=function()return 9,1 end
imp.reserve(last,planned,rerouted)
ledger.route(state,1,2).closed=true
clock=clock+1200
local ticket=imp.progress(rerouted)
assert(ticket.step==1 and ticket.blocked and not imp.diversion(rerouted))
ledger.town(state,{site=4,people=5,cash=10},clock)
for _,pair in ipairs{{1,4},{4,2}} do
    ledger.route(state,pair[1],pair[2],{road=true,ticks=2400,capacity=4})
    ledger.record_commerce(state,pair[1],pair[2],1)
end
local other=assert(imp.diversion(rerouted))
assert(ticket.blocked and rerouted.remote.route==planned and other.step==2 and other.total>rerouted.price)
ledger.route(state,4,2).closed=true
assert(not pcall(imp.reroute,rerouted,other) and ticket.blocked and rerouted.remote.route==planned)
ledger.route(state,4,2).closed=false
imp.reroute(rerouted,other)
assert(not ticket.blocked and ticket.step==2 and rerouted.price==other.total)
assert(ticket.route.legs[1].to==4 and ticket.route.legs[2].to==2 and ticket.route.legs[3].to==3)
clock=clock+other.ticks
assert(imp.progress(rerouted).stage=='arrived')
