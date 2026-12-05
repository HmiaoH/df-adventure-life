local site={id=11}
local owner={id=20,hist_figure_id=200}
local broker={id=30,hist_figure_id=300,civ_id=400,pos={x=1,y=1,z=0}}
local buyer={id=40,hist_figure_id=401}
local original={id=101,count=2,owner=owner,flags={},good='iron'}
local private={id=102,count=1,owner=buyer,flags={}}
local coin={id=103,count=8,owner=buyer,flags={}}
local items={[101]=original,[102]=private,[103]=coin}
for _,item in pairs(items) do item.getStackSize=function(self) return self.count end end
original.getQuality=function() return 0 end
original.getMaker=function() return 1 end
original.getStackSize=function(self) return self.count end
original.calculateWeight=function() original.weight={whole=1,fraction=0};original.flags.weight_computed=true end

local book,trade,voice,options={},{},{},{}
local notes={}
local world={clock=10}
local modules={
    world_time={now=function() return 10 end},map_position={absolute=function(p) return p end,same=function(a,b) return a==b end},
    freight_ledger={},trade_demand={},
    freight_custody={book=function() return book end,save=function() end},
    adventure_economy={
        get_state=function() return world end,save=function() end,native_price=function() return 4 end,
        item_key=function(item) return item.good or 'other' end,
        price=function() return 8 end,
        currency=function() return 400,1 end,
        note_trade=function(_,good,count) notes[good]=(notes[good] or 0)+count end,
    },
    freight_goods={can_supply=function() return true end,signature=function(it) return it.good end},
    trade=trade,
    trade_policy={item=function() return true end,item_materials=function() return {} end},
    freight_station={},
    barter_items={selected=function(barter,side) return barter.selected[side] end},
}
trade.transferable_original=function(item,unit) return item.owner==unit end
trade.inventory=function(unit) return unit==owner and {original,private} or {} end
trade.exact_coin_payment=function(merchant,customer,amount,mint,balances)
    assert(merchant==broker and customer==buyer and mint==400 and balances[coin.id]==8)
    assert(amount==8)
    return {{id=coin.id,n=8}}
end
local next_item=103
trade.deposit=function(unit,parts,rows)
    for _,entry in ipairs(parts) do
        local item=items[entry.id]
        assert(item.owner==unit and entry.n<=item.count and entry.original_only)
        if item.count>entry.n then
            next_item=next_item+1
            item.count=item.count-entry.n
            local piece={}
            for k,v in pairs(item) do piece[k]=v end
            piece.flags={}
            for k,v in pairs(item.flags) do piece.flags[k]=v end
            piece.id,piece.count,piece.owner=next_item,entry.n,nil
            items[next_item]=piece
            rows[#rows+1]={id=next_item,amount=entry.n,split_from=entry.id}
        else
            item.owner=nil
            rows[#rows+1]={id=entry.id}
        end
    end
end
trade.deliver_deposit=function(rows,to)
    for _,row in ipairs(rows) do
        assert(not items[row.id].owner)
        items[row.id].owner=to
    end
end
local env=setmetatable({
    reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end,
    df={item={find=function(id) return items[id] end}},
    dfhack={df2utf=function(s) return s end,items={
        getOwner=function(item) return item.owner end,
        getHolderUnit=function(item) return item.owner end,
        getDescription=function() return 'iron bar' end,
    }},
},{__index=_G})
modules.consignment_sales=setmetatable({}, {__index=env})
assert(loadfile('scripts/internal/resident-contracts/consignment_sales.lua','t',modules.consignment_sales))()
assert(loadfile('scripts/internal/resident-contracts/freight_consignments.lua','t',env))()
local context={
    check=function() return owner,book,broker end,
    add=function(choice) options[#options+1]=choice end,
    navigation=function(text,_,fn) return {text=text,run=fn} end,
    choice=function(text,_,fn) return {text=text,run=fn} end,
    reply=function(text) voice[#voice+1]=text end,
    page=function(next_options) options=next_options end,
    finish=function() end,
}
local depot=function() return true end
env.menu(owner,broker,site,context,depot)
assert(#options==1 and original.owner==owner and private.owner==buyer)
options[1].run()
assert(#options==1 and original.owner==owner)
options[1].run()
assert(original.owner==broker and private.owner==buyer and world.consignments.wares['101'].count==2)
local barter={merchant=broker,currency_trade={[0]=0,[1]=7},your_currency={coin},
    selected={[0]={{item=original,count=1}},[1]={}}}
local plan,notice=env.prepare(barter,buyer,site,true)
assert(not plan and notice:find('8',1,true) and coin.owner==buyer)
barter.currency_trade[1]=8
assert(not env.prepare(barter,buyer,site,false))
plan=assert(env.prepare(barter,buyer,site,true))
assert(env.checkout(plan,buyer,broker,site) and coin.owner==nil and notes.iron==1)
assert(items[104].owner==buyer and original.owner==broker and original.count==1)
options={}
env.menu(owner,broker,site,context,depot)
for _,row in ipairs(options) do
    if row.text=='Do you have the coins from my sale?' then row.run() end
end
assert(coin.owner==owner and #voice==2 and not next(world.consignments.proceeds))
for _,row in ipairs(options) do
    if row.text=='I would like my unsold wares back.' then row.run();break end
end
options[1].run()
assert(original.owner==owner and not next(world.consignments.wares))
print('An explicit depot consignment uses the original stock, remits only real sale proceeds and returns unsold goods.')

-- The off-map title to a decorated, written item persists while its buyer is
-- absent. Resolving it twice after a cold read hands over the very same object.
original.owner=broker
original.writing=789
original.decoration=42
original.count=1
local record={id=101,owner=owner.hist_figure_id,broker=broker.hist_figure_id,site=11,
    good='iron',held=1,count=1,quality=0,price=5,listing=2,mint=400}
world.consignments.wares['101']=record
local sale=modules.consignment_sales.issue(world.consignments,record,1,buyer.hist_figure_id,
    {value=5,kind='house',site=11,mint=400},42)
sale.claims={{owner=buyer.hist_figure_id,count=1,site=22}}
local figures={
    [broker.hist_figure_id]={unit_id=broker.id,died_year=-1,nemesis_id=-1},
    [buyer.hist_figure_id]={unit_id=buyer.id,died_year=-1,nemesis_id=-1}}
local available={[broker.id]=broker}
env.df.historical_figure={find=function(id) return figures[id] end}
env.df.unit={find=function(id) return available[id] end}
env.dfhack.units={isAlive=function() return true end}
assert(not env.reconcile(world,11) and original.owner==broker and record.count==0 and record.held==1)
local function clone(v)
    if type(v)~='table' then return v end
    local result={}
    for k,val in pairs(v) do result[k]=clone(val) end
    return result
end
world=clone(world)
available[buyer.id]=buyer
assert(env.reconcile(world,22))
assert(original.owner==buyer and original.writing==789 and original.decoration==42)
assert(not world.consignments.wares['101'] and not env.reconcile(world,22))
local resold=world.consignments.sales[tostring(sale.id)]
assert(resold.claims[1].delivered==101)
local successor={id=34,hist_figure_id=304,civ_id=400}
context.check=function() return owner,book,successor end
local paid=0
modules.freight_goods.disburse=function(official,recipient,value,mint)
    assert(official==successor and recipient==owner and value==5 and mint==400)
    paid=paid+value
    return {{id=309}}
end
for _=1,2 do
    options={}
    env.menu(owner,successor,site,context,depot)
    for _,row in ipairs(options) do if row.text=='Do you have the coins from my sale?' then row.run() end end
end
assert(paid==5 and resold.collected[1]==309)
print('Off-map title transfers the original written and decorated item once; the owner collects at the original station.')

-- A named carrier in reach of the factor takes the paid original once. The
-- surviving merchandise and the damaged return split from that moving stack.
local carrier={id=45,hist_figure_id=405,pos={x=3,y=1,z=0}}
local clerk={id=46,hist_figure_id=406,pos={x=1,y=1,z=0}}
broker.pos={x=1,y=1,z=0}
for _,unit in ipairs{carrier,clerk} do
    figures[unit.hist_figure_id]={unit_id=unit.id,died_year=-1,nemesis_id=-1}
    available[unit.id]=unit
end
modules.world_sites={local_site=function() return site end}
env.dfhack.maps={canWalkBetween=function() return true end}
env.dfhack.units.isActive=function() return true end
original.owner,original.count=broker,12
local consigned={id=101,owner=owner.hist_figure_id,broker=broker.hist_figure_id,site=11,good='iron',
    held=12,count=12,quality=0,maker=1,price=8,listing=3,mint=400,materials={}}
world.consignments.wares['101']=consigned
local shipped=modules.consignment_sales.issue(world.consignments,consigned,4,405,{kind='house',value=32},45)
shipped.shipment=88
local convoy={id=88,phase='outbound',source=11,dest=22,consignment_id=shipped.id,members={405}}
assert(not env.load_carrier(world,convoy,clerk))
assert(env.load_carrier(world,convoy,carrier))
local transported=shipped.transport.id
assert(transported~=101 and items[transported].count==4 and items[transported].owner==carrier)
assert(shipped.transport.split_from==101 and consigned.held==8 and consigned.count==8 and original.count==8)
world=clone(world)
shipped=world.consignments.sales[tostring(convoy.consignment_id)]
assert(not env.load_carrier(world,convoy,carrier) and env.reserved(transported))
assert(env.onboard(shipped)==4)
shipped.arrived=60
shipped.claims={{site=22,owner=406,count=2}}
assert(env.reconcile(world,22))
local accepted=shipped.claims[1].delivered
assert(shipped.claims[1].split_from==transported and items[accepted].owner==clerk and items[accepted].writing==789)
assert(original.count==8 and items[transported].count==2 and items[transported].owner==carrier)
shipped.unsold,shipped.spoiled=1,1
modules.consignment_sales.home(world,convoy,70)
assert(env.reconcile(world,11))
local unsold,spoiled=shipped.claims[2].delivered,shipped.claims[3].delivered
assert(items[unsold].owner==carrier and items[spoiled].owner==carrier and items[spoiled].flags.rotten)
assert(not items[unsold].flags.rotten and items[unsold].decoration==42)
assert(shipped.transport.held==0 and not env.reserved(transported) and original.count==8 and not env.reconcile(world,11))
print('Consigned cargo travels in the named carrier inventory; delivery and damage consume only its recorded child stack.')

-- The mode change detached the known stack at the official's existing
-- counter. Native display counts the whole stack; the owner can take only
-- the unsold part, even when the rest is owed to a different customer.
local source=world.consignments.wares['101']
source.count,source.held,source.last_held=6,8,nil
original.owner=nil
original.flags={on_ground=true}
original.flags2={}
original.general_refs,original.specific_refs={},{}
original.world_data_id=-1
original.pos=broker.pos
modules.world_sites.local_position=function() return true end
modules.freight_station.dock=function() return {site=11,depot=5} end
modules.freight_station.locate=function() return broker.pos end
modules.freight_station.close=function() return true end
modules.freight_station.official=function(u,p) return u==broker and p==site end
modules.trade_policy.item_materials=function() return {} end
modules.map_position.copy=function(p) return p end
env.dfhack.maps.getTileBlock=function() return {} end
env.df.inv_item_role_type={Hauled=0}
env.dfhack.items.getContainedItems=function() return {} end
env.dfhack.items.getDescription=function(it) return 'iron bar ['..it.count..']' end
env.dfhack.items.moveToInventory=function(it,u) it.owner=u;it.flags.on_ground=false;return true end
env.dfhack.items.setOwner=function(it,u) it.owner=u;return true end
context.check=function() return owner,book,broker end
local function ask_back()
    options={}
    env.menu(owner,broker,site,context,depot)
    for _,row in ipairs(options) do
        if row.text=='I would like my unsold wares back.' then row.run();break end
    end
    assert(options[1].text=='Please give me back my iron bar [6].')
    options[1].run()
end
original.owner=clerk
ask_back()
assert(source.held==8 and original.owner==clerk)
original.owner=nil
original.pos={x=19,y=1,z=0}
ask_back()
assert(source.held==8 and not original.owner)
original.pos=broker.pos
ask_back()
assert(source.count==0 and source.held==2 and original.count==2 and original.owner==broker)
assert(items[next_item].owner==owner and items[next_item].count==6)
print('Only an unowned matching stack at the factor’s original station is recovered after a mode change.')
