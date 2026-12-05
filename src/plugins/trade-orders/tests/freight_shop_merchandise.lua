local keeper={id=41,hist_figure_id=140,inventory={}}
local other={id=42,hist_figure_id=141}
local site,shop={id=350},{building=32}
local counter={id=80,owner=keeper,contained_items={}}
local book,objects,saves={},{},0
local function ware(id,owner,container,reserved)
    local item={id=id,owner=owner,container=container,flags={},flags2={location_reserved=reserved},specific_refs={},
        getMagic=function() return false end}
    objects[id]=item
    counter.contained_items[#counter.contained_items+1]={item=item,use_mode=1}
    return item
end
local shown=ware(10,keeper,80)
local returned=ware(11,nil,80)
local foreign=ware(12,other,80)
local unregistered=ware(13,keeper,99)
local agreement=ware(14,keeper,80)
local reserved_for_location=ware(15,nil,80,true)
local df={global={game={main_interface={adventure={}}}},building_item_role_type={TEMP=1},inv_item_role_type={Hauled=2},
    general_ref_type={BUILDING_HOLDER=1,CONTAINS_UNIT=2},item={find=function(id) return objects[id] end},
    building={find=function(id) if id==counter.id then return counter end end},
    building_shopst={is_instance=function(_,b) return b==counter end}}
local modules={freight_station={counters=function(s,u,d)
        assert(s==site and u==keeper and d==shop)
        return {counter}
    end},freight_goods={can_supply=function() return true end},
    adventure_economy={item_key=function() return 'BAR:-1:0:8' end},trade_policy={item=function() return true end},
    freight_custody={book=function() return book end,save=function() saves=saves+1 end},
}
local env=setmetatable({df=df,reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end,
    dfhack={items={getOwner=function(i) return i.owner end,getHolderUnit=function(i) return i.holder end,
        getContainedItems=function() return {} end,
        getGeneralRef=function(i,kind) if kind==1 and i.container then return {building_id=i.container} end end,
        moveToInventory=function(i,u,mode)
            assert(u==keeper and mode==2)
            i.holder,i.container=u,nil
            u.inventory[#u.inventory+1]={item=i,mode=mode}
            for k,slot in ipairs(counter.contained_items) do
                if slot.item==i then table.remove(counter.contained_items,k);break end
            end
            return true
        end,
        moveToBuilding=function(i,b,mode)
            assert(b==counter and mode==1)
            i.holder,i.container=nil,b.id
            b.contained_items[#b.contained_items+1]={item=i,use_mode=mode}
            for k,entry in ipairs(keeper.inventory) do
                if entry.item==i then table.remove(keeper.inventory,k);break end
            end
            return true
        end,
        setOwner=function(i,u) i.owner=u;return true end}},
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/freight_shop_merchandise.lua','t',env))()

assert(env.prepare(keeper,site,shop,{[agreement.id]=true})==2)
assert(shown.holder==keeper and returned.holder==keeper and returned.owner==keeper and saves==1)
assert(foreign.owner==other and not foreign.holder and unregistered.container==99)
assert(agreement.container==80 and reserved_for_location.container==80)
local panel={open=true,personal=true,merchant=keeper,good={[0]={shown}},buildlists=1}
env.observe(panel)
assert(book.counters.staged['11'] and saves==1)
env.reset()
panel.buildlists=0
env.observe(panel)
assert(next(book.counters.staged)==nil and returned.container==80 and not returned.holder and not returned.owner)
assert(book.counters.excluded['11']==keeper.hist_figure_id and saves==2)
assert(env.prepare(keeper,site,shop,{[agreement.id]=true})==0 and saves==2)
local seen={}
env.visit(keeper,function(i) seen[#seen+1]=i.id end)
assert(#seen==1 and seen[1]==shown.id)
print('Native sales counters retain original merchandise, exclude reserved goods, and restore wares rejected by the engine list.')
