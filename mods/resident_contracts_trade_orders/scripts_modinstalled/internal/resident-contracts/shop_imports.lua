-- A shop commission can draw a named batch from a trading partner's public stock.
-- Native items already in someone's custody never enter this catalogue.
--@ module=true
local economy=reqscript('internal/resident-contracts/adventure_economy')
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local grades=reqscript('internal/resident-contracts/living_realms_quality')
local goods=reqscript('internal/resident-contracts/freight_goods')
local network=reqscript('internal/resident-contracts/shop_trade_network')
local policy=reqscript('internal/resident-contracts/trade_policy')
local trade=reqscript('internal/resident-contracts/trade')
local calendar=reqscript('internal/resident-contracts/calendar')
local sites=reqscript('internal/resident-contracts/world_sites')
local native=reqscript('internal/resident-contracts/workshop_builtins')
local recipes=reqscript('internal/resident-contracts/order_recipes')

local function source_grade(town,good,count)
    local held=ledger.quantity(town,good)
    if held<count then return end
    if not town.stock_levels then return math.floor((town.goods[good] or {}).quality or 0) end
    for quality=0,5 do
        if grades.units(town.stock_levels[good],held,quality)>=count then return quality end
    end
end

local function matching_input(recipe,slot,typ,sub,mt,mi)
    if slot.primary and recipe.smithy and (mt~=recipe.material_type or mi~=recipe.material_index) then return end
    local material=dfhack.matinfo.decode(mt,mi)
    if not material or slot.primary and recipe.policy.material and material:getToken()~=recipe.policy.material then return end
    if not native.accepts_commodity(slot,typ,sub,mt,mi) then return end
    return math.max(1,math.ceil(slot.quantity/math.max(1,slot.dimension)))
end

local function supplier(town,site)
    local hf=town.issuer and df.historical_figure.find(town.issuer)
    if hf and hf.died_year<0 and policy.actor_trade(hf,site) then return hf.id end
end

function offered(merchant,site,shop,local_rows,search)
    local state=economy.get_state()
    if not state then return {} end
    local now=calendar.now()
    local who=merchant.hist_figure_id
    search=search or network.search(state,site.id,who,now)
    local accessible=search()
    local output,by_spec={},{}
    local local_made,missing={},{}
    for _,r in ipairs(local_rows or {}) do
        if r.inputs then
            local plan=recipes.plan(r,merchant)
            if plan then
                local k=economy.good_key(r.type,r.sub,plan.mt,plan.mi)
                if k then local_made[k]=true end
            else
                local slot,material=recipes.import_slot(r,merchant)
                if slot then missing[#missing+1]={recipe=r,slot=slot,material=material} end
            end
        elseif r.type and r.mt and not r.needs_material then
            local k=economy.good_key(r.type,r.sub,r.mt,r.mi)
            if k then local_made[k]=true end
        end
    end
    for id in pairs(accessible) do
        local town=state.towns[tostring(id)]
        local source=df.world_site.find(id)
        local seller=town and source and supplier(town,source)
        if seller then
            for good,qty in pairs(town.stock) do
                if qty>=1 and goods.can_supply(good) then
                    local typ,sub,mt,mi=economy.decode_good(good)
                    local function add(recipe,units,slot,material)
                        local grade=source_grade(town,good,units)
                        if not grade then return end
                        local path=search(good,units)[id]
                        if not path then return end
                        local out_mt,out_mi=mt,mi
                        if recipe then
                            material=material or recipes.input_product(recipe,mt,mi)
                            if not material then return end
                            out_mt,out_mi=material.type,material.index
                        end
                        local final=recipe and economy.good_key(recipe.type,recipe.sub,out_mt,out_mi) or good
                        if local_made[final] then return end
                        local key=table.concat({final,recipe and recipe.job or '',good,units},'/')
                        local spec=by_spec[key]
                        if not spec then
                            spec={type=recipe and recipe.type or typ,sub=recipe and recipe.sub or sub,
                                count=recipe and (recipe.batch_output or recipe.count)*(recipe.stack or 1) or units,
                                mt=out_mt,mi=out_mi,good=good,units=units,shop=shop,recipe=recipe,slot=slot,
                                description=goods.label(final),routes={}}
                            by_spec[key]=spec
                            output[#output+1]=spec
                        end
                        local route={site=id,name=dfhack.df2utf(sites.name(source)),supplier=seller,
                            legs=path.legs,ticks=path.ticks,freight=path.freight,grade=grade,
                            price=math.max(1,math.ceil(ledger.price(town,good,grade)*units)),
                            owner=source.cur_owner_id}
                        spec.routes[#spec.routes+1]=route
                    end
                    if goods.shop_carries(shop.role,good) then
                        local pair=typ==df.item_type.GLOVES or typ==df.item_type.SHOES
                        add(nil,pair and 2 or 1)
                    end
                    for _,m in ipairs(missing) do
                        local n=matching_input(m.recipe,m.recipe.inputs[m.slot],typ,sub,mt,mi)
                        if n then add(m.recipe,n,m.slot,m.material) end
                    end
                end
            end
        end
    end
    for _,s in ipairs(output) do
        table.sort(s.routes,function(a,b) return a.ticks<b.ticks or a.ticks==b.ticks and a.site<b.site end)
    end
    table.sort(output,function(a,b)
        if a.description~=b.description then return a.description<b.description end
        if a.good~=b.good then return a.good<b.good end
        return (a.recipe and a.recipe.name or '')<(b.recipe and b.recipe.name or '')
    end)
    return output
end

function quote(spec,route,face)
    local handling=2
    if spec.recipe then handling=handling+math.max(1,math.ceil(dfhack.items.getItemBaseValue(
        spec.type,spec.sub,spec.mt,spec.mi)*spec.count/5)) end
    face=math.max(1,face or 1)
    local total=math.ceil((route.price+route.freight+handling)/face)*face
    return {price=route.price,freight=route.freight,handling=total-route.price-route.freight,total=total,
        earliest=calendar.native_now()+route.ticks}
end

function reserve(spec,route,order)
    local state=economy.get_state()
    local now=calendar.now()
    local town=state.towns[tostring(route.site)]
    local source=df.world_site.find(route.site)
    assert(town and source and source.cur_owner_id==route.owner,
        'The route or the quoted price has changed.')
    local levels,peer
    if route.peer_key then
        peer=reqscript('internal/resident-contracts/shop_peer_supply').inspect(state,order,route)
        assert(peer and peer.good==spec.good and peer.count==spec.units and peer.price==route.price,
            'That batch has already been promised.')
    end
    local current=network.routes(state,order.site,order.worker,now,spec.good,spec.units,nil,peer and peer.materials)[route.site]
    assert(network.same(current,route),'The route or the quoted price has changed.')
    if not peer then
        assert(supplier(town,source)==route.supplier and source_grade(town,spec.good,spec.units)==route.grade
            and math.ceil(ledger.price(town,spec.good,route.grade)*spec.units)==route.price,
            'The route or the quoted price has changed.')
        levels=town.stock_levels and grades.for_grade(route.grade,spec.units)
        assert(ledger.adjust_stock(town,spec.good,-spec.units,{levels=levels}),'That batch has already been promised.')
    end
    local id=ledger.number(state)
    state.shop_imports=state.shop_imports or {}
    state.shop_imports[tostring(id)]={id=id,site=order.site,worker=order.worker,buyer=order.owner,
        source=route.site,good=spec.good,count=spec.units,quality=route.grade,levels=levels,route=route,
        step=#route.legs,due=now+route.legs[#route.legs].ticks,stage=peer and 'packing' or 'travelling',
        supplier=peer and route.supplier,materials=peer and peer.materials,price=route.price}
    order.remote.import_id=id
    order.remote.recipe,order.remote.slot=spec.recipe,spec.slot
    order.remote.peer=peer
    economy.save()
end

function pack(r,keeper,ids)
    if r.originals then
        if not trade.rollback_deposit(keeper,r.originals) then return end
        r.originals=nil
    end
    local parts,n={},0
    for _,id in ipairs(ids) do
        local it=df.item.find(id)
        if not it or dfhack.items.getOwner(it)~=keeper or not trade.transferable_original(it,keeper)
            or economy.item_key(it)~=r.good then return end
        for _,l in ipairs(r.route.legs) do
            if not policy.item(l.from,it) or not policy.item(l.to,it) then return end
        end
        n=n+it:getStackSize()
        parts[#parts+1]={id=id,n=it:getStackSize(),role='raw',original_only=true}
    end
    if n~=r.count then return end
    r.originals={}
    if not pcall(trade.deposit,keeper,parts,r.originals) then economy.save();return end
    r.stage,r.due='travelling',calendar.now()+r.route.legs[r.step].ticks
    economy.save()
    return true
end

local function receipt(order)
    local state=economy.get_state()
    return state,state and (state.shop_imports or {})[tostring(order.remote.import_id)]
end

function progress(order)
    local state,r=receipt(order)
    if not r or r.stage~='travelling' then return r end
    local now=calendar.now()
    while r.step>0 do
        local l=r.route.legs[r.step]
        if not network.open_leg(state,l,r.worker,r.good,now) or r.materials and
                (not policy.materials_allowed(l.from,r.materials) or not policy.materials_allowed(l.to,r.materials)) then
            if not r.blocked then r.blocked=now;economy.save() end
            return r
        end
        if r.blocked then
            r.due=r.due+math.max(0,now-r.blocked)
            r.blocked=nil
            economy.save()
        end
        if now<r.due then return r end
        r.step=r.step-1
        if r.step>0 then r.due=r.due+r.route.legs[r.step].ticks else r.stage='arrived' end
        economy.save()
    end
    return r
end

function diversion(order)
    local state,r=receipt(order)
    if not r or not r.blocked or r.stage~='travelling' then return end
    local waiting=r.route.legs[r.step].to
    local path=network.routes(state,order.site,order.worker,calendar.now(),r.good,r.count,r,r.materials)[waiting]
    if not path then return end
    local legs={table.unpack(path.legs)}
    local fee=path.freight
    for i=r.step+1,#r.route.legs do
        local travelled=r.route.legs[i]
        legs[#legs+1]=travelled
        fee=fee+travelled.fee
    end
    local _,face=economy.currency(order.site)
    face=math.max(1,face or 1)
    local quoted=order.remote.terms
    local total=math.ceil((quoted.price+quoted.handling+fee)/face)*face
    return {site=r.source,legs=legs,ticks=path.ticks,freight=fee,step=#path.legs,total=total,
        earliest=calendar.native_now()+path.ticks}
end

function reroute(order,asked)
    local current=diversion(order)
    assert(current and current.total==asked.total and network.same(current,asked),'The route or the quoted price has changed.')
    local _,r=receipt(order)
    local p=order.remote
    local original=p.route
    for _,k in ipairs{'name','supplier','price','owner','grade'} do current[k]=original[k] end
    r.route,p.route=current,current
    r.step,r.due,r.blocked=current.step,calendar.now()+current.legs[current.step].ticks,nil
    p.terms.total,p.terms.handling=current.total,current.total-current.freight-p.terms.price
    p.terms.freight,p.terms.earliest=current.freight,current.earliest
    order.price=p.terms.total
    economy.save()
end

function unload(r,merchant)
    if r.items then return r.items end
    if r.originals then
        if not pcall(trade.deliver_deposit,r.originals,merchant) then return end
        local ids={}
        for _,row in ipairs(r.originals) do
            local it=df.item.find(row.id)
            if not it or dfhack.items.getOwner(it)~=merchant then return end
            it.flags.hidden,it.flags.forbid=true,true
            ids[#ids+1]=it.id
        end
        r.items=ids
        economy.save()
        return ids
    end
    local items=goods.public_order_lot(merchant,r.good,r.count,r.quality)
    if not items then return end
    r.items={}
    for _,it in ipairs(items) do
        it.flags.hidden,it.flags.forbid=true,true
        r.items[#r.items+1]=it.id
    end
    economy.save()
    return r.items
end

-- A depot supplies on credit. The buyer's actual payment at the counter
-- clears its receivable. Keep the claim if the shop cannot yet make change.
function clear(order,merchant,buy_inputs)
    if not order.remote.import_id or not (order.remote.paid or buy_inputs) then return end
    local state,r=receipt(order)
    if not r or not merchant then return end
    if r.paid then
        order.remote.cleared=true
        return true
    end
    if not r.cash then
        local due=r.price+r.route.freight
        r.change=nil
        local coins=trade.exact_coin_payment(merchant,merchant,due,order.remote.civ)
        if not coins and order.remote.paid then
            coins=trade.exact_coin_payment(merchant,merchant,order.remote.terms.total,order.remote.civ)
            if coins then r.change=order.remote.terms.total-due end
        end
        if not coins then return end
        r.cash={}
        for _,row in ipairs(coins) do row.role='raw' end
        local ok=pcall(trade.deposit,merchant,coins,r.cash)
        if not ok then
            if trade.rollback_deposit(merchant,r.cash) then r.cash=nil else r.refund=true end
            economy.save()
            return
        end
    end
    if r.refund then
        if trade.rollback_deposit(merchant,r.cash) then r.cash,r.refund=nil,nil end
        economy.save()
        return
    end
    if not pcall(trade.settle,r.cash,merchant) then economy.save();return end
    network.settle(state,r.route,r.price,r.supplier)
    if (r.change or 0)>0 then
        local shop=state.towns[tostring(r.site)]
        shop.workshop_dues=shop.workshop_dues or {}
        local owner=tostring(r.worker)
        shop.workshop_dues[owner]=(shop.workshop_dues[owner] or 0)+r.change
    end
    r.paid,order.remote.cleared=true,true
    economy.save()
    return true
end

function cancel(order,merchant)
    local state,r=receipt(order)
    if not r then return end
    if r.stage=='cancelled' then return true end
    if r.cash and not r.paid then
        -- A partial native payment has to finish (or roll back) before its
        -- backing stock can be released to another order.
        if r.refund then
            if not trade.rollback_deposit(merchant,r.cash) then return end
            r.cash,r.refund=nil,nil
        elseif not clear(order,merchant,true) then return end
    end
    if r.supplier and not r.paid then
        if r.items then
            -- The shop will send these same objects back to the supplying artisan.
            local parts={}
            for _,id in ipairs(r.items) do
                local it=df.item.find(id)
                if not it or dfhack.items.getOwner(it)~=merchant then return end
                parts[#parts+1]={id=id,n=it:getStackSize(),role='raw',original_only=true}
            end
            r.returns=r.returns or {}
            if #r.returns==0 then trade.deposit(merchant,parts,r.returns) end
        end
        r.stage='cancelled'
        economy.save()
        return true
    end
    if r.paid then
        for _,id in ipairs((order.remote.work or {}).item_ids or r.items or {}) do
            local it=df.item.find(id)
            if it and dfhack.items.getOwner(it)==merchant and not it.flags.removed then
                it.flags.hidden,it.flags.forbid=false,false
            end
        end
    else
        if r.return_failed then
            assert(trade.rollback_deposit(merchant,r.returned),'I cannot account for all of the original goods yet.')
            r.returned,r.return_failed=nil,nil
        end
        if r.items and not r.returned then
            local parts={}
            for _,id in ipairs(r.items) do
                local it=df.item.find(id)
                assert(it and dfhack.items.getOwner(it)==merchant and not it.flags.removed,
                    'I cannot account for all of the original goods yet.')
                parts[#parts+1]={id=id,n=it:getStackSize(),role='raw',original_only=true}
            end
            r.returned={}
            local ok,err=pcall(trade.deposit,merchant,parts,r.returned)
            if not ok then
                if trade.rollback_deposit(merchant,r.returned) then r.returned=nil else r.return_failed=true end
                economy.save()
                error(err,0)
            end
        end
        if r.returned then trade.settle(r.returned,merchant) end
        local town=state.towns[tostring(r.source)]
        ledger.adjust_stock(town,r.good,r.count,{levels=r.levels,quality=r.quality})
    end
    r.stage='cancelled'
    economy.save()
    return true
end
