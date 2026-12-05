-- Ordinary retailers draw affordable, locally available merchandise for their own trade.
--@ module=true
local goods=reqscript('internal/resident-contracts/freight_goods')
local merchandise=reqscript('internal/resident-contracts/freight_shop_merchandise')
local orders=reqscript('internal/resident-contracts/orders')
local station=reqscript('internal/resident-contracts/freight_station')
local sites=reqscript('internal/resident-contracts/world_sites')
local time=reqscript('internal/resident-contracts/world_time')
local scan,visited

function reset()
    scan,visited=nil,{}
    merchandise.reset()
end

-- A single store can provision its shelves each visit. Scanning is bounded so a
-- large city does not create all its merchants' inventory on the same game frame.
function update(site)
    if not site then scan=nil;return end
    local panels=df.global.game.main_interface.adventure
    if panels.barter.open or panels.conversation.open then return end
    local now=time.now()
    if not scan or scan.site~=site.id or now<scan.at or now-scan.at>=1200 then
        scan={site=site.id,at=now,index=0}
        visited={}
    end
    if scan.tick==now then return end
    scan.tick=now
    local units=df.global.world.units.active
    local last=math.min(#units-1,scan.index+5)
    for index=scan.index,last do
        scan.index=index+1
        local person=units[index]
        if person.hist_figure_id>=0 and not visited[person.hist_figure_id] and dfhack.units.isActive(person)
                and dfhack.units.isAlive(person) and sites.local_position(site,person.pos.x,person.pos.y) then
            local shop=station.shop(site,person)
            if shop then
                visited[person.hist_figure_id]=true
                local reserved=orders.reserved_shop_items()
                merchandise.prepare(person,site,shop,reserved)
                goods.stock_shop(person,site,shop.role=='GeneralImports' or shop.role=='ImportedGoodsMarket',shop.role,true)
                reqscript('internal/resident-contracts/shop_peer_supply').visit(person,site,shop,reserved)
                return
            end
        end
    end
end
