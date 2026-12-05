local books={}
local function holder()
    return {rows={},ids=function()return{}end,get=function(b,id)return b.rows[id]end,
        put=function(b,id,row)b.rows[id]=row end}
end
local mods={}
local native_store={records=function(name)
    local b=holder()
    books[name]=b
    return b
end}
local original=native_store.records
local on_stocked
mods['internal/living-realms/store']=native_store
mods['internal/living-realms/events']={on=function(_,_,fn)on_stocked=fn end,off=function()on_stocked=nil end}
mods['internal/living-realms/game']={site=function(id)return {holder=12,civilization=14,market=id==4} end,
    uses_coin=function()return true end,merchant_companies=function()return {{home=4}} end}
mods['internal/resident-contracts/living_realms_store']={read=function()end}
mods['internal/resident-contracts/living_realms_quality']={merge=function()end}
mods['internal/living-realms/stocks']={amount=function(id,k)return books.stocks.rows[id][k]end,
    take=function(id,k,n)books.stocks.rows[id][k]=books.stocks.rows[id][k]-n end,
    add=function(id,k,n)books.stocks.rows[id][k]=books.stocks.rows[id][k]+n end}
local env=setmetatable({reqscript=function(path)return assert(mods[path],path)end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/living_realms_opening.lua','t',env))()
local saved={houses={rows={}},money={rows={}},stocks={rows={}},counter={},fort_deals={},
    agreements={contracts={},contracts_broken={},loans={},counter={}}}
assert(env.empty(saved))
assert(not env.empty(saved,'earlier handoff'))
local world={towns={}}
for _,id in ipairs({3,4,5}) do
    world.towns[tostring(id)]={site=id,goods={meat={}},stock={meat=15},cash=100,households=20,
        contract_reserved=10,freight_reserved=5}
end
local sites,view=env.plan(world,saved,3,function(k)return k end)
assert(not view.money.rows['3'] and view.money.rows['5'] and view.houses.rows['4'] and not view.houses.rows['5'])
env.mount(sites)
local stocks=native_store.records('stocks',{version=2})
stocks:put(4,{meat=2,silk=7})
on_stocked(4)
assert(stocks:get(4).meat==15 and stocks:get(4).silk==7)
stocks:put(4,{meat=8,silk=3})
assert(stocks:get(4).meat==8)
local money=native_store.records('money',{version=3})
money:put(5,{treasury=7,purse=1,wage=3,keep=5})
money:put(4,{treasury=7,purse=1,wage=3,keep=5})
assert(money:get(5).treasury==85 and money:get(4).treasury==7 and money:get(4).purse==20)
local houses=native_store.records('houses',{version=2})
houses:put(4,{capital=40,start=17,most=95})
assert(houses:get(4).capital==85 and houses:get(4).start==17 and houses:get(4).most==95)
env.finish()
assert(native_store.records==original and not on_stocked)
print('A fresh Living Realms world opens its own stores, preserves specialty lines, and adopts the shared opening balance once.')
