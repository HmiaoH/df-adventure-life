local BAR, COIN = 1, 2
local metal = {steel='BAR:-1:0:8', copper='BAR:-1:0:3'}
local seller={id=15,pos={x=1,y=2,z=3}}
local buyer={id=16,pos={x=2,y=2,z=3}}
local objects={}
local restocks=0

local function item(id,kind,mat,n,holder)
    local obj={id=id,kind=kind,mat=mat,count=n,holder=holder,coin_batch=9}
    function obj:getType() return self.kind end
    function obj:getSubtype() return -1 end
    function obj:getActualMaterial() return 0 end
    function obj:getActualMaterialIndex() return self.mat end
    function obj:getQuality() return 0 end
    function obj:getMaker() return -1 end
    function obj:getWear() return 0 end
    function obj:getStackSize() return self.count end
    objects[id]=obj
    return obj
end

local function inventory(unit)
    local result={}
    for _,obj in pairs(objects) do if obj.holder==unit then result[#result+1]=obj end end
    table.sort(result,function(a,b)return a.id<b.id end)
    return result
end

local env=setmetatable({
    df={item_type={[BAR]='BAR',COIN=COIN},item={find=function(id)return objects[id]end},global={item_next_id=700}},
    dfhack={
        matinfo={decode=function()return {}end},
        items={getContainer=function()end,getHolderUnit=function(obj)return obj.holder end,
            getOwner=function(obj)return obj.owner or obj.holder end,getSubtypeCount=function()return 0 end,
            getPosition=function(obj) return obj.pos.x,obj.pos.y,obj.pos.z end,
            getValue=function(obj)return 2*obj.count end},
    },
}, {__index=_G})
local modules={
    adventure_economy={item_key=function(obj)
        return obj.kind==BAR and ('BAR:-1:0:%d'):format(obj.mat) or 'COIN:-1:0:0'
    end,decode_good=function(good)
        if good==metal.copper or good==metal.steel then return BAR,-1,0,tonumber(good:sub(-1)) end
    end},
    trade={inventory=inventory,recognized_coin=function(_,obj)if obj.kind==COIN then return 2 end end,
        restock_barter_remainder=function(obj,owner)obj.holder=owner;restocks=restocks+1 end},
    freight_custody={},freight_animals={},trade_policy={item=function() return true end},
    map_position={absolute=function(p)return p end,
        same=function(a,b)return a.x==b.x and a.y==b.y and a.z==b.z end},
}
env.reqscript=function(path)return assert(modules[path:match('[^/]+$')],path) end
modules.living_realms_quality=setmetatable({}, {__index=env})
assert(loadfile('scripts/internal/resident-contracts/living_realms_quality.lua','t',modules.living_realms_quality))()
modules.freight_goods=setmetatable({}, {__index=env})
assert(loadfile('scripts/internal/resident-contracts/freight_goods.lua','t',modules.freight_goods))()
local convoy=setmetatable({}, {__index=env})
assert(loadfile('scripts/internal/resident-contracts/freight_convoy_sale.lua','t',convoy))()

local steel=item(100,BAR,8,5,seller)
local merges_into=item(110,BAR,3,3,seller)
local copper=item(200,BAR,3,5,buyer)
local sale={currency_trade={[0]=0,[1]=0},good={[0]={steel},[1]={copper}},
    goodflag={[0]={{selected=true}},[1]={{selected=true}}},good_amount={[0]={2},[1]={2}}}
local shelf={['100']={good=metal.steel,count=5}}
local expected=assert(convoy.capture(sale,buyer,seller,{id=7},'native input'))
assert(expected.evidence=='native input' and expected.rows[1].count==2 and expected.rows[2].count==2)
assert(convoy.resolve(expected,shelf,{},seller,buyer)=='unchanged')
steel.count,steel.holder=2,buyer
item(700,BAR,8,3,seller)
env.df.global.item_next_id=701
assert(convoy.resolve(expected,shelf,{},seller,buyer)=='pending')
assert(shelf['100'].count==5 and shelf['700']==nil)
copper.count=3
merges_into.count=5
local outcome,resolved=convoy.resolve(expected,shelf,{},seller,buyer)
assert(outcome=='matched' and resolved.cash==0)
assert(resolved.delta[metal.steel]==-2 and resolved.delta[metal.copper]==2)
assert(not resolved.shelf['100'] and resolved.shelf['700'].count==3 and resolved.shelf['110'].count==2)
assert(merges_into.count==5 and next(resolved.purse)==nil)

local buyer_coin=item(300,COIN,0,3,buyer)
local seller_coin=item(400,COIN,0,2,seller)
local currency_sale={currency_trade={[0]=0,[1]=4},good={[0]={},[1]={}},
    goodflag={[0]={},[1]={}},good_amount={[0]={},[1]={}},your_currency={buyer_coin},merchant_currency={seller_coin}}
local purse={['400']=4}
local money=assert(convoy.capture(currency_sale,buyer,seller,{id=7},'native coin selector'))
assert(money.rows[1].currency and money.buyer_tender==4 and money.seller_tender==0)
assert(convoy.resolve(money,resolved.shelf,purse,seller,buyer)=='unchanged')
buyer_coin.count=1
assert(convoy.resolve(money,resolved.shelf,purse,seller,buyer)=='pending')
seller_coin.count=4
local confirmation,paid=convoy.resolve(money,resolved.shelf,purse,seller,buyer)
assert(confirmation=='matched' and paid.cash==4 and paid.purse['400']==8 and next(paid.delta)==nil)
assert(convoy.resolve(money,resolved.shelf,purse,buyer,seller)=='pending')

local whole=item(800,BAR,8,5,seller)
local detached_offer={currency_trade={[0]=0,[1]=0},good={[0]={whole},[1]={}},
    goodflag={[0]={{selected=true}},[1]={}},good_amount={[0]={2},[1]={}}}
env.df.global.item_next_id=900
local detached=assert(convoy.capture(detached_offer,buyer,seller,{id=7},'native split'))
whole.count,whole.holder=2,buyer
local remainder=item(900,BAR,8,3,nil)
remainder.owner,remainder.pos=seller,seller.pos
env.df.global.item_next_id=901
local tagged={['800']={good=metal.steel,count=5}}
confirmation,paid=convoy.resolve(detached,tagged,{},seller,buyer)
assert(confirmation=='matched' and remainder.holder==seller and restocks==1)
assert(paid.delta[metal.steel]==-2 and paid.shelf['900'].count==3)
convoy.resolve(detached,tagged,{},seller,buyer)
assert(restocks==1)

print('Convoy barter reconciles partial native sales, merged purchases and coin selection after both inventories change.')
