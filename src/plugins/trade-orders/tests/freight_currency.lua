local function realm(id, metals)
    local length=#metals+1
    return {id=id,entity_raw={currency_value=setmetatable(metals,{__len=function() return length end})}}
end
local elf=realm(271,{[0]=5,1,2})
local dwarf=realm(267,{[0]=5,1,2})
local goblin=realm(279,{[0]=5,1,2})
local friendly=realm(281,{[0]=5,1,2})
local site,governor={id=78},{id=272}
local groups={[267]=dwarf,[271]=elf,[279]=goblin,[281]=friendly}
local banned={[279]=true}
local function mint(entity,material,index)
    return {entity=entity,mat_type=material,mat_index=index}
end
local batch={mint(267,0,0),mint(279,0,1),mint(281,0,1)}
local modules={freight_ledger={},resources={},freight_station={},trade_policy={
    civilization=function(group) return group end,
    jurisdiction=function(s) assert(s==site);return governor,elf end,
    enemy_entities=function(a,b) return a and b and banned[b.id] end,
}}
local env=setmetatable({df={global={world={coin_batches={all=batch}}},
    world_site={find=function(id) if id==site.id then return site end end},
    historical_entity={find=function(id) return groups[id] end}},
    reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/adventure_economy_world.lua','t',env))()

assert(not env.coin_unit(elf,true) and env.coin_unit(dwarf,true)==5)
local issuer,denomination=env.currency(site.id)
assert(issuer==friendly.id and denomination==1)
banned[friendly.id]=true
issuer,denomination=env.currency(site.id)
assert(issuer==dwarf.id and denomination==5)
banned[dwarf.id]=true
assert(not env.currency(site.id))
batch[#batch+1]=mint(elf.id,0,2)
issuer,denomination=env.currency(site.id)
assert(issuer==elf.id and denomination==2)

local clerk,carrier={hist_figure_id=90},{hist_figure_id=91}
local demands=nil
modules.trade={reward_coins=function(source,value,proof)
    assert(source.civ_id==267 and proof)
    demands[#demands+1]=value
    local result={}
    local silver,copper=value//5,value%5
    if silver>0 then result[#result+1]={batch=2,stack=silver} end
    if copper>0 then result[#result+1]={batch=1,stack=copper} end
    return result
end,produce=function(receiver,coin,maker,owner)
    assert(receiver==carrier and owner==carrier and maker==clerk.hist_figure_id and coin.system==2)
    return {{batch=coin.batch,stack=coin.stack}}
end}
modules.adventure_economy={}
modules.freight_custody={}
modules.freight_animals={}
modules.living_realms_quality={}
local goods=setmetatable({}, {__index=env})
assert(loadfile('scripts/internal/resident-contracts/freight_goods.lua','t',goods))()
local bill={procurement=true,purchase_budget=19,source_fee=9,rows={{unit_price=8,count=2},{unit_price=3,count=1}}}
demands={}
local coins=assert(goods.disburse(clerk,carrier,28,267,bill))
assert(table.concat(demands,',')=='8,3,9' and #coins==2)
local purse={}
for _,coin in ipairs(coins) do purse[coin.batch]=coin.stack end
assert(purse[2]==3 and purse[1]==13 and 5*purse[2]+purse[1]==28)
for _,price in ipairs{8,3,8,9} do
    purse[2]=purse[2]-price//5
    purse[1]=purse[1]-price%5
    assert(purse[2]>=0 and purse[1]>=0)
end
assert(purse[2]==0 and purse[1]==0)
assert(not goods.disburse(clerk,carrier,27,267,bill))
bill.purchase_budget=18
assert(not goods.disburse(clerk,carrier,27,267,bill))
print('Freight currency chooses actual accepted mint batches and makes exact change for each item from an empty wallet.')

local balance,calls,logs,created=79,{},{},{}
local mintage,face=267,1
local econ=modules.adventure_economy
econ.balance=function() return balance end
econ.currency=function() return mintage,face end
econ.funds=function(_,delta)
    calls[#calls+1]=delta
    balance=balance+delta
    return balance
end
goods.print=function(line) logs[#logs+1]=line end
goods.dfhack={printerr=goods.print,items={
    setOwner=function(item,owner) item.owner=owner end,
    remove=function(item) item.flags.removed=true;return true end,
}}
local fail_on
modules.trade.produce=function(person,coin)
    assert(person==clerk)
    if #created+1==fail_on then error('test coin creation failure') end
    local item={flags={},owner=clerk}
    created[#created+1]=item
    return {item}
end
mintage=nil
assert(not goods.fund_purse(clerk,site,8) and balance==79 and #calls==0 and #created==0)
assert(logs[#logs]:find('requested=8 issued=0 refund=0',1,true))
mintage,fail_on=267,2
assert(not goods.fund_purse(clerk,site,8) and balance==79 and #calls==2 and created[1].flags.removed)
assert(calls[1]==-8 and calls[2]==8 and logs[#logs]:find('requested=8 issued=0 refund=8',1,true))
fail_on,face=nil,5
assert(#goods.fund_purse(clerk,site,8)==1 and balance==74 and calls[3]==-5)
assert(logs[#logs]:find('requested=8 issued=5 refund=0',1,true))
print('Market purse has no unfunded coin on failure and restores its public debit when issuing change stops.')
