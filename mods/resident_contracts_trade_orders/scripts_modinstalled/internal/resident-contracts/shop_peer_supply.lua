-- What a registered artisan last had on the counter or could make from real inputs.
--@ module=true
local economy=reqscript('internal/resident-contracts/adventure_economy')
local recipes=reqscript('internal/resident-contracts/order_recipes')
local goods=reqscript('internal/resident-contracts/freight_goods')
local custody=reqscript('internal/resident-contracts/npc_goods')
local policy=reqscript('internal/resident-contracts/trade_policy')
local network=reqscript('internal/resident-contracts/shop_trade_network')
local sites=reqscript('internal/resident-contracts/world_sites')
local time=reqscript('internal/resident-contracts/world_time')
local ledger=reqscript('internal/resident-contracts/freight_ledger')

function observe(unit,site,shop,rows,reserved)
    local t=economy.get_town(site.id)
    if not t then return end
    local seller=tostring(unit.hist_figure_id)
    t.workshop_offers=t.workshop_offers or {}
    local products={}
    local consignments=reqscript('internal/resident-contracts/freight_consignments').wares()
    for _,entry in ipairs(unit.inventory) do
        local it=entry.item
        if entry.mode==df.inv_item_role_type.Hauled and not reserved[it.id] and not consignments[tostring(it.id)]
            and not (t.shelf or {})[tostring(it.id)] and custody.received(it,unit)
            and custody.transferable(unit,it) and policy.item(site,it) then
            local good=economy.good_key(it:getType(),it:getSubtype(),it:getActualMaterial(),it:getActualMaterialIndex())
            if good and goods.shop_carries(shop.role,good) then
                local size=it:getStackSize()
                local key=good..'/'..size
                if not products[key] or not products[key].item or it.id<products[key].item then
                    products[key]={item=it.id,good=good,count=size,price=math.max(1,dfhack.items.getValue(it)),
                        materials=policy.item_materials(it)}
                end
            end
        end
    end
    for _,r in ipairs(rows or {}) do
        local plan=r.inputs and recipes.plan(r,unit)
        if plan then
            local good=economy.good_key(r.type,r.sub,plan.mt,plan.mi)
            local count=(r.batch_output or r.count)*(r.stack or 1)
            if good and goods.shop_carries(shop.role,good) then
                local key=good..'/'..count
                products[key]=products[key] or {good=good,count=count,recipe=r,
                    price=math.max(1,dfhack.items.getItemBaseValue(r.type,r.sub,plan.mt,plan.mi)*count)}
            end
        end
    end
    t.workshop_offers[seller]={site=site.id,owner=site.cur_owner_id,role=shop.role,shop=shop,
        profession=dfhack.units.getProfession(unit),at=time.now(),products=products}
    economy.save()
end

function visit(unit,site,dock,reserved)
    local state=economy.get_state()
    local t=state and state.towns[tostring(site.id)]
    if not t then return end
    local seller=tostring(unit.hist_figure_id)
    local due=(t.workshop_dues or {})[seller]
    if due and due>0 then
        local mint=economy.currency(site.id)
        if mint and goods.disburse(unit,unit,due,mint) then
            t.workshop_dues[seller]=nil
            economy.save()
        end
    end
    for _,r in pairs(state.shop_imports or {}) do
        if r.supplier==unit.hist_figure_id and r.source==site.id and r.stage=='cancelled' and not r.restored then
            local originals=r.returns or r.originals
            if not originals or pcall(reqscript('internal/resident-contracts/trade').deliver_deposit,originals,unit) then
                r.restored=true
                if originals then
                    for _,entry in ipairs(originals) do
                        local it=df.item.find(entry.id)
                        if it and dfhack.items.getOwner(it)==unit then it.flags.hidden,it.flags.forbid=false,false end
                    end
                end
                economy.save()
            end
        end
    end
    local cat=reqscript('internal/resident-contracts/catalog')
    local policies=reqscript('internal/resident-contracts/resident_order_rules').for_profession(dfhack.units.getProfession(unit))
    if #policies==0 then return end
    local shop=cat.registered_shop(unit,site,dock.role)
    if not shop or not cat.near_shop(unit,site,shop) then return end
    observe(unit,site,shop,recipes.list(unit,site,cat.stations(unit,site),policies),reserved)
end

local function committed(state,seller)
    for _,r in pairs(state.shop_imports or {}) do
        if r.supplier==seller and r.stage=='packing' then return true end
    end
end

function allowed(path,materials)
    if not path then return false end
    if materials then
        for _,l in ipairs(path.legs) do
            if not policy.materials_allowed(l.from,materials) or not policy.materials_allowed(l.to,materials) then return false end
        end
    end
    return true
end

function catalogue(merchant,site,shop,rows,search)
    local state=economy.get_state()
    if not state then return {} end
    local now=time.now()
    local local_stock={}
    for _,r in ipairs(rows or {}) do
        local p=r.inputs and recipes.plan(r,merchant)
        if p then local_stock[economy.good_key(r.type,r.sub,p.mt,p.mi)]=true end
    end
    local found,results={},{}
    search=search or network.search(state,site.id,merchant.hist_figure_id,now)
    local paths=search()
    for id in pairs(paths) do
        local town=state.towns[tostring(id)]
        local source=df.world_site.find(id)
        for seller,s in pairs(town and town.workshop_offers or {}) do
            local hf=df.historical_figure.find(tonumber(seller))
            if s.role==shop.role and source and s.owner==source.cur_owner_id and hf and hf.died_year<0
                and hf.profession==s.profession and policy.actor_trade(hf,source) and now>=s.at
                and now-s.at<=ledger.WEEK and not committed(state,hf.id) then
                for k,p in pairs(s.products) do
                    local path=not local_stock[p.good] and search(p.good,p.count)[id]
                    if path and not allowed(path,p.materials) then
                        path=network.routes(state,site.id,merchant.hist_figure_id,now,p.good,p.count,nil,p.materials)[id]
                    end
                    if path then
                        local route={site=id,legs=path.legs,ticks=path.ticks,freight=path.freight}
                        local row=found[k]
                        if not row then
                            local typ,sub,mt,mi=economy.decode_good(p.good)
                            row={good=p.good,units=p.count,count=p.count,type=typ,sub=sub,mt=mt,mi=mi,
                                shop=shop,description=goods.label(p.good),routes={}}
                            results[#results+1]=row
                            found[k]=row
                        end
                        route.name,route.owner,route.supplier=dfhack.df2utf(sites.name(source)),s.owner,hf.id
                        route.price,route.peer_key=p.price,k
                        route.seller_name=dfhack.df2utf(dfhack.translation.translateName(hf.name,true))
                        row.routes[#row.routes+1]=route
                    end
                end
            end
        end
    end
    for _,row in ipairs(results) do
        table.sort(row.routes,function(a,b) return a.ticks<b.ticks or a.ticks==b.ticks and a.supplier<b.supplier end)
    end
    table.sort(results,function(a,b) return a.description<b.description or
        a.description==b.description and a.count<b.count end)
    return results
end

function inspect(state,order,route)
    local town=state.towns[tostring(route.site)]
    local s=town and (town.workshop_offers or {})[tostring(route.supplier)]
    local hf=df.historical_figure.find(route.supplier)
    local site=df.world_site.find(route.site)
    if not s or not hf or hf.died_year>=0 or hf.profession~=s.profession or not site or s.owner~=site.cur_owner_id
        or not policy.actor_trade(hf,site) or time.now()-s.at>ledger.WEEK or s.role~=order.remote.shop.role
        or committed(state,route.supplier) then return end
    local p=s.products[route.peer_key]
    if p and allowed(route,p.materials) then return p end
end
