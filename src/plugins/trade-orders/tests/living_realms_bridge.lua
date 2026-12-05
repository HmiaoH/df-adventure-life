local records, objects = {}, {}
local changes = 0
local json = {
    encode=function(value)
        if type(value)=='string' then return string.format('%q',value) end
        objects[#objects+1]=value
        return 'test-json/'..#objects
    end,
    decode=function(raw) return assert(objects[tonumber(raw:match('^test%-json/(%d+)$'))]) end,
}
local mod={id='living_realms',version='0.5.0',numeric_version=6}
local kind={AMMO=2,[2]='AMMO'}
local native_ammo='AMMO:0:0:8'
local lr_ammo='ammunition:STEEL'
local material={type=0,index=8,inorganic={id='STEEL'},material={flags={IS_METAL=true}}}
local modules={}
local env=setmetatable({
    df={item_type=kind},
    dfhack={
        persistent={
            getWorldDataString=function(key)return records[key]end,
            saveWorldDataString=function(key,text)records[key]=text;changes=changes+1 end,
            deleteWorldData=function(key)records[key]=nil end,
        },
        matinfo={find=function(key)if key=='INORGANIC:STEEL' then return material end end,
            decode=function(mt,mi)if mt==0 and mi==8 then return material end end},
        items={getSubtypeCount=function(t)assert(t==2);return 1 end,
            getSubtypeDef=function(_,sub)if sub==0 then return {id='ITEM_AMMO_BOLTS'} end end},
    },
    reqscript=function(name)return assert(modules[name:match('[^/]+$')],name) end,
    require=function(name)
        if name=='json' then return json end
        assert(name=='script-manager')
        return {get_active_mods=function()return {mod} end}
    end,
},{__index=_G})
local function load_module(name)
    local scope=setmetatable({}, {__index=env})
    assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',scope))()
    modules[name]=scope
    return scope
end
local quality=load_module('living_realms_quality')
local ledger=load_module('freight_ledger')
local store=load_module('living_realms_store')
load_module('living_realms_sales')
load_module('living_realms_contracts')
load_module('living_realms_opening')
load_module('adventure_economy_traffic')
modules.living_realms_funds={reserve=function()return {} end,update=function()return true end}
modules.host={read_data_file=function(filename)
    if filename=='tuning.json' then return {quality={sale_seasons=3,spoiling_sale_seasons=1}} end
    if filename=='works.json' then return {needs={{id='food',goods={'meat'}}}} end
    assert(filename=='goods.json')
    return {goods={{id='ammunition',quality=true}}}
end}
modules.adventure_economy_world={
    decode_good=function(key)if key==native_ammo then return 2,0,0,8 end end,
    good_key=function(item,sub,mt,mi)assert(item=='AMMO' and sub==0 and mt==0 and mi==8);return native_ammo end,
    base=function()return 20 end,
    town=function(state,id,now)return ledger.town(state,{site=id,people=12,x=id,y=0},now)end,
}
local bridge=load_module('living_realms_bridge')
local native_test_decode=modules.adventure_economy_world.decode_good
local decode_mat=env.dfhack.matinfo.decode
kind[3],kind[4]='PLANT','POWDER_MISC'
modules.adventure_economy_world.decode_good=function(key)
    if key=='wheat' or key=='thread plant' or key=='other plant' then return 3,-1,419,key end
    if key=='flour' then return 4,-1,419,key end
    return native_test_decode(key)
end
env.dfhack.matinfo.decode=function(mt,mi)
    if mt==419 then return {plant={flags={MILL=mi=='wheat',THREAD=mi=='thread plant'}},
        material={powder_dye=-1,flags={EDIBLE_COOKED=mi=='flour'}}} end
    return decode_mat(mt,mi)
end
assert(bridge.to_living('wheat')=='grain' and bridge.to_living('thread plant')=='fibre')
assert(bridge.to_living('other plant')=='crops' and bridge.to_living('flour')=='flour')
local site='91'
local untouched='[unmapped|craft:STEEL:3.75|0.1,0.2,0,0.5,0]'
local stock='[ammunition:STEEL:10.25|0.75,1.5,2,1,0.5]'..untouched
local function setup(stock_version,money_version,stock_row)
    records={
        ['living-realms/core']=json.encode({version=1,data={enabled=true}}),
        ['living-realms/clock']='200',
        ['living-realms/stocks']=json.encode({version=stock_version,ids={91}}),
        ['living-realms/stocks/'..site]=stock_row,
        ['living-realms/money']=json.encode({version=money_version,ids={91}}),
        ['living-realms/money/'..site]=money_version==3 and '100.5 12 03.2500 07.12500' or '100.5 12 03.2500',
        ['living-realms/sales']=json.encode({version=1,ids={91}}),
        ['living-realms/sales/'..site]='200[ammunition:STEEL:0.25,0,0,0,0]',
        ['living-realms/unrelated']='value outside the bridge',
    }
    changes=0
end
setup(2,3,stock)
local original_sales=records['living-realms/sales/'..site]
local world=assert(bridge.enter_adventure(ledger.new(200),200))
local town=world.towns[site]
assert(world.bridge.owner=='adventure' and world.bridge.release==6 and world.bridge.sales_enabled)
assert(ledger.quantity(town,native_ammo)==10.25 and quality.same(town.stock_levels[native_ammo],{0.75,1.5,2,1,0.5}))
assert(town.cash==100.5 and town.households==12 and town.lr_sales.lines[lr_ammo][1]==0.25)
assert(changes==0 and records['living-realms/stocks/'..site]==stock)
assert(ledger.adjust_stock(town,native_ammo,1.125,{base=20,quality=4})==11.375)
assert(ledger.adjust_funds(town,7.25)==107.75)
local saves=0
local function save()saves=saves+1 end
assert(bridge.enter_fortress(world,645,save))
local after,levels=store.stocks(records['living-realms/stocks/'..site],2)
assert(after[lr_ammo]==11.375 and quality.same(levels[lr_ammo],{0.75,1.5,2,2.125,0.5}))
assert(after['unmapped|craft:STEEL']==3.75 and quality.same(levels['unmapped|craft:STEEL'],{0.1,0.2,0,0.5,0}))
assert(records['living-realms/money/'..site]=='107.75 12 03.2500 07.12500')
assert(records['living-realms/sales/'..site]==original_sales and records['living-realms/unrelated']=='value outside the bridge')
assert(records['living-realms/resident-contracts-handoff']=='resident-contracts-handoff/1')
local before,prior_saves=changes,saves
assert(bridge.enter_fortress(world,645,save) and changes==before and saves==prior_saves)

setup(1,2,'[ammunition:STEEL:10.25]')
world=assert(bridge.enter_adventure(ledger.new(200),200))
assert(world.bridge.release==6 and not next(world.towns[site].stock_levels))
assert(bridge.enter_fortress(world,645,save))
assert(store.records('stocks',2,1).version==1 and records['living-realms/money/'..site]=='100.5 12 03.2500')
mod.version,mod.numeric_version='0.4.0',4
world=assert(bridge.enter_adventure(world,200))
assert(world.bridge.release==4 and not world.bridge.sales_enabled)
assert(records['living-realms/sales/'..site]==original_sales)

-- Upgrade an existing 0.4 Adventure handoff before LR has changed its bytes.
assert(ledger.adjust_stock(world.towns[site],native_ammo,1.25)==11.5)
mod.version,mod.numeric_version='0.5.0',6
assert(bridge.enter_adventure(world,200))
assert(world.bridge.owner=='adventure' and world.bridge.release==6 and world.bridge.sales_enabled)
assert(ledger.quantity(world.towns[site],native_ammo)==11.5)
assert(ledger.adjust_stock(world.towns[site],native_ammo,1,{base=20,quality=3})==12.5)
assert(bridge.enter_fortress(world,645,save))
assert(records['living-realms/stocks']:find('"version":2',1,true))
local after_upgrade,quality_upgrade=store.stocks(records['living-realms/stocks/'..site],2)
assert(after_upgrade[lr_ammo]==12.5 and quality.same(quality_upgrade[lr_ammo],{0,0,1,0,0}))
assert(records['living-realms/sales/'..site]==original_sales)

setup(2,3,stock)
records['living-realms/core']=json.encode({version=1,data={enabled=true,switches={quality=false}}})
world=assert(bridge.enter_adventure(ledger.new(200),200))
assert(world.bridge.stock_quality and not world.bridge.sales_enabled and world.towns[site].lr_sales==nil)
assert(quality.same(world.towns[site].stock_levels[native_ammo],{0.75,1.5,2,1,0.5}))
assert(bridge.enter_fortress(world,645,save))
assert(records['living-realms/sales/'..site]==original_sales and records['living-realms/stocks/'..site]==stock)

setup(2,3,stock)
world=assert(bridge.enter_adventure(ledger.new(200),200))
local newest_record='[ammunition:STEEL:30]'
records['living-realms/stocks/'..site]=newest_record
local moved,conflict=bridge.enter_fortress(world,645,save)
assert(not moved and conflict=='living-realms-state-changed' and changes==0)
assert(world.bridge.owner=='adventure' and records['living-realms/stocks/'..site]==newest_record)

records,changes={},0
local fresh=ledger.new(200)
assert(bridge.enter_adventure(fresh,200) and not fresh.bridge.owner and changes==0)
assert(bridge.enter_fortress(fresh,645,save) and not fresh.bridge.owner and changes==0)

setup(2,3,'[ammunition:STEEL:10|3,3,3,3,0]')
local missing,reason=bridge.enter_adventure(ledger.new(200),200)
assert(not missing and reason=='layout:stocks/91' and changes==0)
mod.version,mod.numeric_version='0.6.0',7
world=ledger.new(200)
assert(bridge.enter_adventure(world,200) and world.bridge.problem=='unsupported-version:0.6.0' and changes==0)
print('Living Realms bridge keeps legacy layouts, 0.5 stock levels and account suffixes, and writes a handoff only once.')


mod.version,mod.numeric_version='0.5.1',7
setup(2,3,stock)
records['living-realms/convoys']=json.encode({version=15,ids={}})
world=assert(bridge.enter_adventure(ledger.new(200),200))
assert(world.bridge.release==7 and world.bridge.stock_quality)
assert(ledger.quantity(world.towns[site],native_ammo)==10.25 and world.towns[site].cash==100.5)
assert(bridge.enter_fortress(world,645,save))
assert(records['living-realms/stocks/'..site]==stock)
records['living-realms/convoys']=json.encode({version=16,ids={}})
local failed,problem=bridge.enter_adventure(world,200)
assert(not failed and problem=='layout:convoys' and world.bridge.owner=='fortress')
records={}
local first=assert(bridge.enter_adventure(ledger.new(200),200))
assert(first.bridge.first_start and first.bridge.owner=='adventure' and first.bridge.release==7)
records['living-realms/world']='existing survey'
local blocked,why=bridge.enter_adventure(first,200)
assert(not blocked and why=='living-realms-clock-missing')
print('Living Realms 0.5.1 recognizes fresh Adventure-first worlds, reads convoy schema 15 and rejects a damaged timeline.')
