local m={}
local function load_module(name)
    local e=setmetatable({reqscript=function(path) return assert(m[path:match('[^/]+$')],path) end},{__index=_G})
    assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',e))()
    m[name]=e
    return e
end
local embargo,taboo
m.trade_policy={route=function(a,b) return a~=embargo and b~=embargo end,
    good=function(site) return site~=taboo end}
load_module('living_realms_quality')
local ledger=load_module('freight_ledger')
load_module('trade_demand')
local net=load_module('shop_trade_network')
local state=ledger.new(0)
local function road(a,b,days)
    ledger.route(state,a,b,{ticks=1200*days,road=true,distance=days,capacity=4})
end
for i=1,4 do ledger.town(state,{site=i,people=12,cash=100},0) end
road(1,2,1)
road(2,3,2)
road(1,3,1)
road(1,4,1)
local function paths() return net.routes(state,1,77,0,'THREAD:-1:1:2',2) end
assert(not next(paths()))
ledger.record_commerce(state,1,2,12)
state.supply_contracts={three={source=3,dest=2,phase='proposed'}}
assert(paths()[2] and not paths()[3])
state.supply_contracts.three.phase='confirmed'
local two=assert(paths()[3])
assert(#two.legs==2 and two.legs[1].to==2 and two.legs[2].to==3 and two.ticks==3600)
assert(not paths()[4] and net.same(two,paths()[3]))
embargo=2
assert(not paths()[3])
embargo,taboo=nil,2
assert(not paths()[3])
taboo=nil
ledger.route(state,2,3).closed=true
assert(not paths()[3])
ledger.route(state,2,3).closed=false
state.shop_imports={first={stage='travelling',count=3,step=2,route=two}}
assert(not paths()[3])
state.shop_imports.first.step=1
assert(not paths()[3])
state.shop_imports.first.stage='arrived'
assert(paths()[3])
net.settle(state,two,8)
assert(state.towns['3'].cash==110 and state.towns['2'].cash==101)
assert(state.trade_volume['1/2']==13 and state.trade_volume['2/3']==10 and not state.trade_volume['1/3'])
print('Two trading partners can forward a shipment; proposals, roads, full capacity and embargoes do not authorize one.')
