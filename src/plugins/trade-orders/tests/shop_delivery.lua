local origin={id=350,civ_id=9,cur_owner_id=17,flag={},type=1,resident_count=121}
local source={id=391,civ_id=9,cur_owner_id=31,flag={},type=1,resident_count=0}
source.populace={nemesis={30}}
local camp={id=392,civ_id=9,cur_owner_id=31,flag={},type=2,resident_count=0}
local ruin={id=393,civ_id=9,cur_owner_id=31,flag={[7]=true},type=1,resident_count=0}
local foreign={id=394,civ_id=9,cur_owner_id=32,flag={},type=1,resident_count=0}
local warehousing={id=395,civ_id=9,cur_owner_id=31,flag={},type=2,resident_count=0,
    resource_pile={allotment={{allotment=3,count={1}}}}}
local settlements={[350]=origin,[391]=source}
local actor={id=1,hist_figure_id=10,place=origin,pos={x=5,y=4},inventory={},coins=100}
local merchant={id=2,hist_figure_id=20,civ_id=9,profession=5,place=origin,pos={x=6,y=4},inventory={}}
local carrier={id=3,hist_figure_id=30,civ_id=9,profession=5,place=source,pos={x=30,y=4},inventory={},job={}}
local figures={[10]={unit_id=1},[20]={unit_id=2},[30]={id=30,unit_id=3,profession=5,died_year=-1}}
local units={[1]=actor,[2]=merchant,[3]=carrier}
local stock={}
local original={site=350,role='Armorsmith',realization=13,zone_x=4,zone_y=3}
local route={site=391,owner=31,freight=10,ticks=7012,regions=10,fine=140}
local loaded=false
local fail_payment,fail_cargo

local function item(id,mt,mi,mode)
    local i={id=id,mt=mt,mi=mi,owner=carrier,flags={},maker=92}
    function i:getType() return 1 end
    function i:getSubtype() return 4 end
    function i:getActualMaterial() return self.mt end
    function i:getActualMaterialIndex() return self.mi end
    function i:getStackSize() return 1 end
    function i:getMaker() return self.maker end
    function i:getQuality() return 2 end
    function i:getWear() return 0 end
    stock[id]=i
    carrier.inventory[#carrier.inventory+1]={item=i,mode=mode}
    return i
end
local first=item(11,0,7,0)
local second=item(12,0,7,0)
item(13,0,8,0)
item(14,0,7,1)

local native={
    item_type={ARMOR=1},profession={ARMORER=5},inv_item_role_type={Hauled=0},site_flag_type={RUINED=7},
    world_site_type={[1]='Town',[2]='Camp'},resource_allotment_specifier_type={[3]='METAL'},
    historical_entity_type={Civilization=0},entity_entity_link_type={PARENT=5},
    historical_figure={find=function(id) return figures[id] end},unit={find=function(id) return units[id] end},
    nemesis_record={find=function(id) return {figure=figures[id]} end},
    historical_entity={find=function(id)
        if id==9 or id==19 then return {type=0} end
        return {type=1,entity_links={{type=5,target=id==32 and 19 or 9}}}
    end},
    world_site={find=function(id) return settlements[id] end},item={find=function(id) return stock[id] end},
    global={world={units={active={merchant,carrier}},world_data={sites={origin,source,camp,ruin,foreign,warehousing}}}},
}
local api={df2utf=function(s) return s end,isMapLoaded=function() return true end,getTickCount=function() return 20 end,
    units={getProfession=function(u) return u.profession end,
    isActive=function(u) return not u.absent end,isDead=function() return false end},
    items={getOwner=function(i) return i.owner end},
    maps={getTileBlock=function()return true end,canWalkBetween=function()return loaded end}}
local modules={
    trade_policy={open_site=function(s) return s==origin or s==source end,
        route=function(a,b) return (a==origin or a==source) and (b==origin or b==source) end,
        jurisdiction=function(s) return {id=s.cur_owner_id},{id=s.civ_id} end,
        actor_trade=function() return true end,item=function() return true end},
    catalog={registered_shop=function(u) return u==merchant and original or u==carrier and {realization=91} end,
        figure_shop=function(hf,site) if hf==figures[30] and site==source then return 91 end end,
        same_shop=function(a,b) return a.site==b.site and a.realization==b.realization end,
        near_shop=function()return true end,has_shop=function(s) return s==origin end},
    world_sites={name=function(s) return 'Site '..s.id end,local_site=function(u) return u.place end,
        local_position=function(site,x) return site==origin and x<10 end},
    shop_roads={network=function() return {} end,departures=function() return {connected=true} end,
        site_center=function() return {x=10,y=10} end,measure=function(_,_,dest)
            return {fine=140,regions=10,from_leg=3,to_leg=9,ticks=7000+dest.id}
        end},
    adventure_economy={get_state=function()return {} end},
    shop_trade_network={routes=function()
        return {[391]={site=391,legs={{from=350,to=391,fee=10,ticks=7012}},ticks=7012,freight=10}}
    end},
    calendar={now=function() return 200 end,native_now=function() return 200 end},resident_order_rules={},
    social_gate={can_transact=function()return true end,can_offer=function()return true end,
        can_interact=function()return true end},
    world_station={distance=function(a,b)return math.abs(a.x-b.x)+math.abs(a.y-b.y)end,
        station_worker=function(task,u,pos) task.goal=pos end,release_station=function(task) task.goal=nil end},
    npc_goods={transferable=function(u,i) return i.owner==u end,received=function(i,u) return i.owner==u end,
        transfer=function(i,from,to)
            if i.owner~=from or i.id==fail_cargo and to==actor then return false end
            i.owner=to
            return true
        end},
    trade={inventory=function(who) return who.wallet or {} end,
        recognized_coin=function(_,coin) return coin.face,coin.mint end,
        spendable_coin=function(_,who,coin)
            if coin.owner==who then return coin.face,coin.mint end
        end,
        exact_coin_payment=function(_,who,amount,_,limits)
            if limits then
                for _,coin in ipairs(who.wallet) do
                    if amount%coin.face==0 and (limits[coin.id] or 0)>=amount//coin.face then
                        return {{id=coin.id,n=amount//coin.face,role='pay',original_only=true}}
                    end
                end
            else
                return who.coins>=amount and {amount}
            end
        end,
        deposit=function(who,coins,cash)
            if type(coins[1])=='table' then
                cash[1]=0
                cash.rows={}
                for _,row in ipairs(coins) do
                    local coin=assert(stock[row.id])
                    assert(coin.owner==who and coin.coin_count>=row.n and row.original_only)
                    coin.coin_count=coin.coin_count-row.n
                    cash.rows[#cash.rows+1]=row
                    cash[1]=cash[1]+row.n*coin.face
                end
            else
                who.coins=who.coins-coins[1]
                cash[1]=coins[1]
            end
        end,
        rollback_deposit=function(who,cash)
            if cash.rows then
                for _,row in ipairs(cash.rows) do
                    stock[row.id].coin_count=stock[row.id].coin_count+row.n
                end
            else
                who.coins=who.coins+cash[1]
            end
            return true
        end,
        settle=function(cash,who)
            if fail_payment then error('temporary payment failure') end
            who.coins=(who.coins or 0)+cash[1]
        end},
}
local env=setmetatable({df=native,dfhack=api,reqscript=function(path)return assert(modules[path:match('[^/]+$')])end},
    {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/shop_delivery.lua','t',env))()
local prospects=env.destinations(origin,original)
assert(#prospects==1 and prospects[1].site==source.id and prospects[1].hint=='armorer')
assert(prospects[1].supplier==figures[30].id and not prospects[1].lot and not source.realization)
local function order()
    return {owner=10,worker=20,site=350,state='active',phase='source_pending',reason='',count=2,type=1,sub=4,mt=0,mi=7,
        remote={shop=original,civ=9,route=route,terms={total=42}}}
end
local function available()return true end
local function copy(value)
    if type(value)~='table' then return value end
    local result={}
    for k,v in pairs(value) do result[k]=copy(v) end
    return result
end

local shipment=order()
carrier.absent=true
assert(not env.advance(shipment,actor,available) and shipment.phase=='source_pending')
carrier.absent=nil
assert(env.advance(shipment,actor,available) and shipment.phase=='in_transit')
assert(shipment.remote.lot[1].id==first.id and shipment.remote.lot[2].id==second.id)
assert(actor.place==origin and actor.coins==100 and first.owner==carrier)

-- Simulate reload of the persistent order while native objects are elsewhere.
shipment=copy(shipment)
carrier.absent=true
assert(env.advance(shipment,actor,available) and shipment.state=='active')
carrier.absent=nil
carrier.place,carrier.pos=origin,{x=7,y=4}
loaded=true
assert(env.advance(shipment,actor,available) and shipment.state=='ready')
assert(first.owner==merchant and second.owner==merchant and first.flags.hidden and second.flags.forbid)
carrier.absent=true
shipment=copy(shipment)
assert(not env.advance(shipment,actor,available) and shipment.state=='ready')

-- A fault during the second handoff rolls back the first item and the coins.
fail_cargo=second.id
assert(not env.checkout(shipment,actor,merchant))
assert(first.owner==merchant and second.owner==merchant and first.flags.hidden and second.flags.forbid)
assert(actor.coins==100 and not shipment.remote.cash)
fail_cargo=nil

-- If the whole lot crossed but tender settlement failed, retry even after
-- the carrier leaves. Cash and the verified objects each change hands once.
fail_payment=true
assert(not env.checkout(shipment,actor,merchant))
assert(first.owner==actor and second.owner==actor and actor.coins==58 and shipment.remote.cash)
assert(not pcall(env.cancel,shipment,actor,merchant))
shipment=copy(shipment)
fail_payment=nil
assert(env.checkout(shipment,actor,merchant) and shipment.state=='collected' and merchant.coins==42)
assert(shipment.item_ids[1]==first.id and shipment.item_ids[2]==second.id)

local another=order()
assert(not pcall(env.cancel,another,actor,carrier))
carrier.absent=nil
local returned_first=item(15,0,7,0)
local returned_second=item(16,0,7,0)
assert(env.advance(another,actor,available) and another.state=='ready')
assert(returned_first.owner==merchant and returned_second.owner==merchant)
carrier.absent=true
env.cancel(another,actor,merchant)
assert(another.state=='cancelled' and another.remote.return_lot and not env.return_stock(another))
carrier.absent=nil
assert(env.return_stock(another) and not another.remote.return_lot)
assert(returned_first.owner==carrier and returned_second.owner==carrier)
assert(not returned_first.flags.hidden and not returned_second.flags.forbid)

local fixed=order()
assert(env.advance(fixed,actor,available) and fixed.state=='ready')
local function coin(id,mint,face,count)
    local c={id=id,mint=mint,face=face,coin_count=count,owner=actor}
    function c:getStackSize() return self.coin_count end
    stock[id]=c
    return c
end
local silver=coin(21,9,2,24)
local third_party=coin(22,89,2,24)
local copper=coin(23,9,1,12)
local purse=coin(24,9,1,42)
actor.wallet={silver,third_party,copper,purse}
local function display(legitimate,quantity,currency,balances)
    return {merchant=merchant,currency_trade={[0]=0,currency},your_currency=balances or {},
        good={[0]={returned_first,returned_second},[1]={legitimate}},
        goodflag={[0]={{selected=true},{selected=true}},[1]={{selected=true}}},
        good_amount={[0]={},[1]={quantity}}}
end
assert(env.show_for_barter(fixed,actor,merchant))
assert(not returned_first.flags.hidden and not returned_second.flags.hidden)
assert(not env.validate_barter(fixed,display(third_party,21,0),actor))
assert(not env.validate_barter(fixed,display(silver,20,0),actor))
assert(not env.validate_barter(fixed,display(silver,15,12),actor))
local mixed=assert(env.validate_barter(fixed,display(silver,15,12,{copper}),actor)).selected_coins
assert(#mixed==2 and mixed[1].id==silver.id and mixed[1].n==15 and mixed[2].id==copper.id and mixed[2].n==12)
local native=display(purse,42,42,{purse})
native.goodflag[1][1].selected=false
local native_pending=assert(env.validate_barter(fixed,native,actor))
assert(native_pending.actor==actor.id and native_pending.merchant==merchant.id and not native_pending.selected_coins)
env.stop_showing()
assert(returned_first.flags.hidden and returned_second.flags.hidden and silver.coin_count==24)
local rebuilt=display(silver,21,0)
rebuilt.personal,rebuilt.your_trader=true,actor
assert(env.validate_barter(fixed,rebuilt,actor).selected_coins[1].n==21)
rebuilt.your_trader=carrier
assert(not env.validate_barter(fixed,rebuilt,actor))
assert(env.show_for_barter(fixed,actor,merchant))
local selection=assert(env.validate_barter(fixed,display(silver,21,0),actor)).selected_coins
assert(#selection==1 and selection[1].id==silver.id and selection[1].n==21)
fail_cargo=returned_second.id
assert(not env.checkout(fixed,actor,merchant,selection))
assert(silver.coin_count==24 and returned_first.owner==merchant and returned_second.owner==merchant)
fail_cargo=nil
assert(env.checkout(fixed,actor,merchant,selection) and fixed.state=='collected')
assert(silver.coin_count==3 and third_party.coin_count==24 and copper.coin_count==12 and purse.coin_count==42)
assert(fixed.item_ids[1]==returned_first.id and fixed.item_ids[2]==returned_second.id and merchant.coins==84)
print('Armor delivery recognizes exact native custody and settles coin payment once from the original shop.')

-- The counter and the actual loom may be in different buildings. Once the
-- thread has been received, the loom can finish the batch before shop pickup.
local woven=order()
woven.count=1
woven.remote.import_id,woven.remote.recipe,woven.remote.work=1,{job='WeaveCloth'},{state='working'}
local fabric=item(90,0,7,0)
fabric.owner=merchant
local at_counter=false
merchant.job={}
modules.catalog.near_shop=function() return at_counter end
modules.catalog.shop_position=function() return {x=5,y=4,z=0} end
modules.shop_imports={progress=function() return {stage='arrived',paid=true} end,
    unload=function()return {80} end}
local rounds=0
local function finish_at_loom(_,site,_,worker,inputs)
    assert(site==origin and worker==merchant and inputs[1]==80)
    rounds=rounds+1
    return {fabric.id},true
end
assert(env.advance(woven,actor,available,finish_at_loom))
assert(rounds==1 and woven.state=='active' and woven.remote.walk.goal.x==5 and fabric.flags.forbid)
at_counter=true
assert(env.advance(woven,actor,available,finish_at_loom))
assert(woven.state=='ready' and woven.remote.lot[1].id==fabric.id and not woven.remote.walk.goal)
