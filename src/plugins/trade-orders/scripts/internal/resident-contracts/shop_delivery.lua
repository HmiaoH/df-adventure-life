-- Commissioned deliveries, custody and coin settlement at the ordering shop.
--@ module=true
local catalog=reqscript('internal/resident-contracts/catalog')
local sites=reqscript('internal/resident-contracts/world_sites')
local roads=reqscript('internal/resident-contracts/shop_roads')
local calendar=reqscript('internal/resident-contracts/calendar')
local trade=reqscript('internal/resident-contracts/trade')
local goods=reqscript('internal/resident-contracts/npc_goods')
local gate=reqscript('internal/resident-contracts/social_gate')
local workplace=reqscript('internal/resident-contracts/world_station')
local policy=reqscript('internal/resident-contracts/trade_policy')

local unknown='I am still waiting for confirmation of the goods from the other settlement.'
local transit='The carrier has the original goods. I am waiting for them to reach this shop.'
local missing='I cannot verify the original goods or their carrier yet.'
local arrived='The ordered goods are here. You can pay in coins and collect them.'
local return_pending='The order was cancelled. The shop is holding the original goods for their owner.'
local shown

function reset()
    shown=nil
    roads.reset()
end

local function armorer(unit)
    return unit.hist_figure_id>=0 and dfhack.units.getProfession(unit)==df.profession.ARMORER
end

local function local_occupation(figure,site)
    for _,link in ipairs(figure and figure.site_links or {}) do
        local kind=df.histfig_site_link_type[link:getType()]
        if link.site==site.id and kind and (kind=='OCCUPATION' or kind:match('^HOME_SITE_')) then return true end
    end
end

local function source_supplier(site)
    local result
    for _,id in ipairs(site.populace and site.populace.nemesis or {}) do
        local nem=df.nemesis_record.find(id)
        local figure=nem and nem.figure
        if figure and figure.died_year<0 and figure.profession==df.profession.ARMORER and
                (catalog.figure_shop(figure,site,'Armorsmith') or local_occupation(figure,site)) and
                policy.actor_trade(figure,site) and (not result or figure.id<result) then result=figure.id end
    end
    return result
end

local function fresh_shop(merchant,site,expected)
    local shop=site and catalog.registered_shop(merchant,site,expected and expected.role or 'Armorsmith')
    if shop and catalog.same_shop(expected,shop) and catalog.near_shop(merchant,site,shop) then return shop end
end

local function customer_here(order,customer,merchant)
    local site=sites.local_site(customer)
    return customer.hist_figure_id==order.owner and merchant.hist_figure_id==order.worker and
        site and site.id==order.site and fresh_shop(merchant,site,order.remote.shop) and
        workplace.distance(customer.pos,merchant.pos)<=8 and gate.can_transact(merchant,customer)
end

function destinations(site,shop,merchant)
    if not policy.open_site(site) then return {} end
    local economy=reqscript('internal/resident-contracts/adventure_economy')
    local network=reqscript('internal/resident-contracts/shop_trade_network')
    local state=economy.get_state()
    if not state then return {} end
    local result={}
    for id,route in pairs(network.routes(state,site.id,merchant and merchant.hist_figure_id,calendar.now())) do
        local other=df.world_site.find(id)
        local supplier=other and source_supplier(other)
        if supplier then
            route.owner,route.supplier,route.hint=policy.jurisdiction(other).id,supplier,'armorer'
            route.name=dfhack.df2utf(sites.name(other))
            result[#result+1]=route
        end
    end
    table.sort(result,function(a,b) return a.ticks<b.ticks or a.ticks==b.ticks and a.site<b.site end)
    return result
end

local function matches(order,item,size)
    return item and item:getType()==order.type and item:getSubtype()==order.sub and
        item:getActualMaterial()==order.mt and item:getActualMaterialIndex()==order.mi and item:getStackSize()==(size or 1)
end

local function imports() return reqscript('internal/resident-contracts/shop_imports') end

local function record_sale(order,merchant)
    local p=order.remote
    if p.import_id then return imports().clear(order,merchant) end
    if not p.route.legs or p.cleared then return end
    local economy=reqscript('internal/resident-contracts/adventure_economy')
    local ledger=reqscript('internal/resident-contracts/freight_ledger')
    local state=economy.get_state()
    for i,l in ipairs(p.route.legs) do
        ledger.record_commerce(state,l.from,l.to,l.fee+(i==#p.route.legs and p.terms.price or 0))
    end
    p.cleared=true
    economy.save()
end

function catalog_rows(merchant,site,shop,local_goods)
    local state=reqscript('internal/resident-contracts/adventure_economy').get_state()
    if not state then return {} end
    local search=reqscript('internal/resident-contracts/shop_trade_network').search(state,site.id,merchant.hist_figure_id,calendar.now())
    local offers=imports().offered(merchant,site,shop,local_goods,search)
    local peer=reqscript('internal/resident-contracts/shop_peer_supply')
    peer.observe(merchant,site,shop,local_goods,reqscript('internal/resident-contracts/orders').reserved_shop_items())
    local finished={}
    for _,row in ipairs(offers) do
        if not row.recipe then finished[row.good..'/'..row.count]=row end
    end
    for _,row in ipairs(peer.catalogue(merchant,site,shop,local_goods,search)) do
        local same=finished[row.good..'/'..row.count]
        if same then
            for _,route in ipairs(row.routes) do same.routes[#same.routes+1]=route end
        else offers[#offers+1]=row end
    end
    if #offers==0 then return offers,'Our trading partners have no shipment I can promise you today.' end
    return offers
end

function quote(spec,route)
    if spec.good then
        local _,face=reqscript('internal/resident-contracts/adventure_economy').currency(spec.shop.site)
        return imports().quote(spec,route,face)
    end
    local base=dfhack.items.getItemBaseValue(spec.type,spec.sub,spec.mt,spec.mi)
    local price=math.max(1,base)*spec.count
    local handling=2
    return {price=price,freight=route.freight,handling=handling,total=price+route.freight+handling,
        earliest=calendar.native_now()+route.ticks}
end

function make_order(customer,merchant,site,spec,route,terms)
    assert(fresh_shop(merchant,site,spec.shop) and gate.can_transact(merchant,customer) and
        policy.actor_trade(customer,site,merchant),
        'Return to the original shop for this order.')
    local current=route
    assert(spec.good and quote(spec,current).total==terms.total,'The route or the quoted price has changed.')
    local order={owner=customer.hist_figure_id,worker=merchant.hist_figure_id,site=site.id,
        worker_name=dfhack.df2utf(dfhack.units.getReadableName(merchant)),name=spec.description,
        type=spec.type,sub=spec.sub,mt=spec.mt,mi=spec.mi,count=spec.count,price=terms.total,
        placed_on=calendar.native_now(),placed_pos=sites.acceptance_position(customer),
        state='active',phase='source_pending',reason=unknown,held={},system=2}
    local _,civ=policy.jurisdiction(site)
    local mint=reqscript('internal/resident-contracts/adventure_economy').currency(site.id)
    order.remote={shop=spec.shop,civ=mint or civ and civ.id or site.civ_id,route=current,terms=terms}
    if spec.good then imports().reserve(spec,current,order) end
    return order
end

local function carried_stock(unit,order,unclaimed)
    local lot={}
    for _,entry in ipairs(unit.inventory) do
        local item=entry.item
        local owner=item and dfhack.items.getOwner(item)
        if entry.mode==df.inv_item_role_type.Hauled and matches(order,item) and owner==unit and
                policy.item(order.site,item) and
                goods.transferable(unit,item) and unclaimed(item.id,order) then
            lot[#lot+1]={id=item.id,maker=item:getMaker(),quality=item:getQuality(),wear=item:getWear()}
        end
    end
    table.sort(lot,function(a,b) return a.id<b.id end)
    if #lot<order.count then return end
    while #lot>order.count do lot[#lot]=nil end
    return lot
end

local function active(unit,hf)
    return unit and unit.hist_figure_id==hf and dfhack.units.isActive(unit) and not dfhack.units.isDead(unit) and
        dfhack.maps.getTileBlock(unit.pos) and unit
end

local function find_unit(hf)
    local figure=hf and df.historical_figure.find(hf)
    return figure and active(df.unit.find(figure.unit_id),hf)
end

function home_supply(unit,source,allow_resident)
    if not armorer(unit) or not policy.actor_trade(unit,source) then return end
    local figure=df.historical_figure.find(unit.hist_figure_id)
    local shop=catalog.figure_shop(figure,source,'Armorsmith')
    if shop then return {realization=shop,site=source.id} end
    local current=sites.local_site(unit)
    if not current or current.id~=source.id then return end
    local locally_registered=catalog.registered_shop(unit,source,'Armorsmith')
    if locally_registered then return locally_registered end
    if allow_resident and local_occupation(figure,source) then
        return {site=source.id,figure=figure.id}
    end
end

local function carrier_for(unit,source,order)
    if not armorer(unit) or unit.hist_figure_id==order.worker then return end
    local station=sites.local_site(unit)
    if station and (station.id==source.id or station.id==order.site) then
        return home_supply(unit,source,false)
    end
end

function find_stock(order,source,unclaimed)
    for _,unit in ipairs(df.global.world.units.active) do
        local registered=active(unit,unit.hist_figure_id) and carrier_for(unit,source,order)
        if registered and gate.can_offer(unit) then
            local lot=carried_stock(unit,order,unclaimed)
            if lot then return unit,lot,registered end
        end
    end
end

function prepared_stock(order,worker,ids)
    local lot={}
    for _,id in ipairs(ids or {}) do
        local item=df.item.find(id)
        if not matches(order,item) or not goods.received(item,worker) or not goods.transferable(worker,item) or
                not policy.item(order.site,item) then return end
        lot[#lot+1]={id=id,maker=item:getMaker(),quality=item:getQuality(),wear=item:getWear()}
    end
    if #lot==order.count then return lot end
end

local function item_verified(order,receipt,holder)
    local item=df.item.find(receipt.id)
    return matches(order,item,receipt.size) and item:getMaker()==receipt.maker and item:getQuality()==receipt.quality and
        item:getWear()==receipt.wear and goods.received(item,holder) and item
end


local function move_custody(order,receipt,from,to,seal)
    local item=from and to and item_verified(order,receipt,from)
    if not item then return false end
    local hidden,forbid=item.flags.hidden,item.flags.forbid
    item.flags.hidden,item.flags.forbid=false,false
    if not goods.transfer(item,from,to) then
        item.flags.hidden,item.flags.forbid=hidden,forbid
        return false
    end
    item.flags.hidden,item.flags.forbid=seal==true,seal==true
    return true
end

local function complete_custody(order,merchant,carrier)
    local complete=true
    for _,receipt in ipairs(order.remote.lot) do
        if receipt.stocked then
            complete=complete and merchant and item_verified(order,receipt,merchant)
        else
            local item=carrier and item_verified(order,receipt,carrier)
            complete=complete and item and goods.transferable(carrier,item)
        end
        if not complete then return false end
    end
    return true
end

local function seal(order,merchant)
    for _,receipt in ipairs(order.remote.lot or {}) do
        local item=receipt.stocked and merchant and item_verified(order,receipt,merchant)
        if item then item.flags.hidden,item.flags.forbid=true,true end
    end
end

function stop_showing()
    if shown and dfhack.isMapLoaded() then
        local merchant=find_unit(shown.order.worker)
        if merchant then seal(shown.order,merchant) end
    end
    shown=nil
end

function show_for_barter(order,customer,merchant)
    if not customer_here(order,customer,merchant) or order.state~='ready' or order.remote.cash
            or order.remote.native_pending or not order.remote.stocked_on or not complete_custody(order,merchant) then return end
    stop_showing()
    for _,receipt in ipairs(order.remote.lot) do
        local item=item_verified(order,receipt,merchant)
        item.flags.hidden,item.flags.forbid=false,false
    end
    local interface=df.global.game and df.global.game.main_interface.adventure
    local conversation=interface and interface.conversation
    shown={order=order,actor=customer.id,merchant=merchant.id,
        conversation=conversation and conversation.conv_act and conversation.conv_act.id,opening_frames=12}
    return true
end

local function coin_total(order,owner,merchant)
    local amount=0
    for _,item in ipairs(trade.inventory(owner)) do
        local face=trade.recognized_coin(merchant,item,order.remote.civ)
        local owns=dfhack.items.getOwner(item)
        if face and (not owns or owns.id==owner.id) then amount=amount+face*item:getStackSize() end
    end
    return amount
end

local function order_coin(order,merchant,customer,item)
    local face,mint=trade.spendable_coin(merchant,customer,item,order.remote.civ)
    if mint==order.remote.civ or mint==merchant.civ_id then return face end
end

local function currency_payment(order,barter,customer,selected)
    local merchant=barter.merchant
    local balances={}
    for _,item in ipairs(barter.your_currency) do
        local face=order_coin(order,merchant,customer,item)
        if not face or face~=trade.recognized_coin(merchant,item) then return end
        local offered=selected[item.id]
        balances[item.id]=item:getStackSize()-(offered and offered.n or 0)
    end
    return trade.exact_coin_payment(merchant,customer,barter.currency_trade[1],order.remote.civ,balances)
end

function validate_barter(order,barter,customer)
    local merchant=barter.merchant
    local native=barter.personal and not barter.demand_only and barter.your_trader and barter.your_trader.id==customer.id
    local presented=shown and shown.order==order and shown.actor==customer.id and merchant and shown.merchant==merchant.id
    -- The native dialogue can rebuild or close its presentation while the
    -- barter sheet stays open. Ownership, original shop and exact tender are
    -- reverified here regardless of which native personal-barter row opened it.
    if not ((native or presented) and merchant and customer_here(order,customer,merchant) and
            order.state=='ready' and complete_custody(order,merchant)) then
        return nil,'These goods are held for a cash order at the original shop.'
    end
    if order.remote.native_pending or order.remote.cash then return nil,true end
    local remaining={}
    for _,receipt in ipairs(order.remote.lot) do remaining[receipt.id]=true end
    local ask=barter.currency_trade[0]
    local currency=barter.currency_trade[1]
    if ask~=0 or currency<0 then return nil,'Select the whole order and offer only the agreed coins.' end
    local held={}
    for _,item in ipairs(trade.inventory(customer)) do held[item.id]=item end
    local coins,selected={},{}
    local tender=currency
    for side=0,1 do
        for i,item in ipairs(barter.good[side]) do
            if barter.goodflag[side][i].selected then
                local size=item:getStackSize()
                local amount=barter.good_amount[side][i]
                local n=amount and amount>0 and amount or size
                if side==0 then
                    if not remaining[item.id] or n~=size then return nil,'Select only the whole order for this price.' end
                    remaining[item.id]=nil
                else
                    local face=held[item.id] and order_coin(order,merchant,customer,item)
                    if not face or selected[item.id] or n<=0 or n>size then
                        return nil,'I can take only the coins recognized here.'
                    end
                    local row={id=item.id,n=n,role='pay',original_only=true}
                    coins[#coins+1],selected[item.id]=row,row
                    tender=tender+face*n
                end
            end
        end
    end
    if next(remaining) then return nil,'Select the whole order and offer only the agreed coins.' end
    local price=order.remote.terms.total
    if tender~=price then return nil,('The whole order comes to exactly %d in coins.'):format(price) end
    local currency_coins=currency>0 and currency_payment(order,barter,customer,selected) or nil
    if currency>0 and not currency_coins then return nil,'You do not have the exact price in coins I recognize.' end
    if #coins>0 then
        for _,row in ipairs(currency_coins or {}) do
            local earlier=selected[row.id]
            if earlier then earlier.n=earlier.n+row.n
            else coins[#coins+1]=row end
        end
        -- DF values coins outside its currency list as goods. Honor the agreed
        -- price for these selected stacks through the original order escrow.
        return {selected_coins=coins}
    end
    return {actor=customer.id,merchant=merchant.id,buyer_coins=coin_total(order,customer,merchant),
        seller_coins=coin_total(order,merchant,merchant)}
end

function confirm_barter(order,customer,merchant)
    local payload=order.remote
    local pending=payload.native_pending
    if not (pending and merchant and customer and merchant.id==pending.merchant and customer.id==pending.actor
            and merchant.hist_figure_id==order.worker and customer.hist_figure_id==order.owner) then return end
    local ids,carried={},{}
    for _,item in ipairs(trade.inventory(customer)) do carried[item.id]=item end
    for _,receipt in ipairs(payload.lot) do
        local item=carried[receipt.id]
        local owner=item and dfhack.items.getOwner(item)
        if not matches(order,item,receipt.size) or not owner or owner.id~=customer.id or item:getMaker()~=receipt.maker
                or item:getQuality()~=receipt.quality or item:getWear()~=receipt.wear then return end
        ids[#ids+1]=receipt.id
    end
    local price=payload.terms.total
    if pending.buyer_coins-coin_total(order,customer,merchant)~=price
            or coin_total(order,merchant,merchant)-pending.seller_coins~=price then return end
    order.item_ids=ids
    order.state,order.phase,order.reason='collected','finished',''
    payload.paid,payload.native_pending=true,nil
    record_sale(order,merchant)
    if shown and shown.order==order then shown=nil end
    return true
end

function observe_barter(order,customer,merchant)
    if confirm_barter(order,customer,merchant) then return true end
    if order.remote.native_pending and merchant and complete_custody(order,merchant) then
        order.remote.native_pending=nil
        return true
    end
end

function update_barter()
    if not shown then return end
    local interface=df.global.game.main_interface.adventure
    local b,c=interface.barter,interface.conversation
    if b.open then
        if b.merchant and b.your_trader then
            if b.merchant.id==shown.merchant and b.your_trader.id==shown.actor then shown.opened=true
            else stop_showing() end
        end
    elseif shown.opened then stop_showing()
    elseif not (shown.conversation and c.open and c.conv_act and c.conv_act.id==shown.conversation) then
        shown.opening_frames=shown.opening_frames-1
        if shown.opening_frames<=0 then stop_showing() end
    end
end

local function stock_at_shop(order,merchant,carrier)
    local changed=false
    for _,receipt in ipairs(order.remote.lot) do
        if not receipt.stocked then
            if not move_custody(order,receipt,carrier,merchant,true) then return false,changed end
            receipt.stocked=true
            changed=true
        end
    end
    return true,changed
end

local function near(merchant,carrier,origin)
    return merchant and carrier and sites.local_position(origin,merchant.pos.x,merchant.pos.y) and
        sites.local_position(origin,carrier.pos.x,carrier.pos.y) and workplace.distance(merchant.pos,carrier.pos)<=4 and
        dfhack.maps.canWalkBetween(carrier.pos,merchant.pos) and gate.can_interact(merchant,carrier)
end

function release(order)
    local route=order.remote and order.remote.walk
    if route then workplace.release_station(route) end
end

local function return_to_shop(order,worker,site,shop)
    if catalog.near_shop(worker,site,shop) then release(order);return true end
    local p=order.remote
    local goal=not worker.job.current_job and gate.can_offer(worker) and catalog.shop_position(worker,site,shop)
    if goal then
        p.walk=p.walk or {worker=worker.hist_figure_id}
        workplace.station_worker(p.walk,worker,goal)
    else release(order) end
    order.reason='The batch is finished. I am taking it back to the shop.'
    return false
end

local function advance_import(order,adv,prepare)
    local p=order.remote
    local r=imports().progress(order)
    if not r or r.stage=='cancelled' then return false end
    local previous=order.reason
    if r.stage=='packing' then
        local worker=find_unit(r.supplier)
        local source=df.world_site.find(r.source)
        local here=worker and sites.local_site(worker)
        local shop=here and here.id==r.source and catalog.registered_shop(worker,source,p.shop.role)
        if not shop or not p.work and not catalog.near_shop(worker,source,shop) then return false end
        local ids=p.peer.item and {p.peer.item}
        if not ids then
            local made,changed=prepare(order,source,adv,worker)
            if not made then return changed end
            ids=made
            if not return_to_shop(order,worker,source,shop) then return order.reason~=previous end
        end
        if imports().pack(r,worker,ids) then
            order.phase,order.reason='in_transit',transit
            return true
        end
        order.reason=missing
        return order.reason~=previous
    end
    if r.stage=='travelling' then
        order.reason=r.blocked and 'The road is closed. I am waiting for word of another way.'
            or 'Our trading partners are bringing the order along the agreed route.'
        return order.reason~=previous
    end
    local shop=df.world_site.find(order.site)
    local keeper=find_unit(order.worker)
    if not keeper or p.stocked_on then return false end
    -- Materials are received at the counter. Work can take the artisan to a
    -- different building within the same settlement.
    if p.work and p.recipe then
        local site=sites.local_site(keeper)
        if not site or site.id~=order.site then return false end
    elseif not fresh_shop(keeper,shop,p.shop) then return false end
    if p.paid then return imports().clear(order,keeper) end
    local ids=imports().unload(r,keeper)
    if not ids then return false end
    if p.recipe and not r.paid and not imports().clear(order,keeper,true) then
        order.reason='The materials are here. I still need the coin to buy them from the carrier.'
        return order.reason~=previous
    end
    if p.recipe then
        local finished,changed=prepare(order,shop,adv,keeper,ids)
        if not finished then return changed end
        ids=finished
    end
    local lot={}
    local count=0
    for _,id in ipairs(ids) do
        local it=df.item.find(id)
        local size=it and it:getStackSize()
        if not matches(order,it,size) or not goods.received(it,keeper) then return false end
        count=count+size
        lot[#lot+1]={id=id,maker=it:getMaker(),quality=it:getQuality(),wear=it:getWear(),size=size,stocked=true}
    end
    if count~=order.count then return false end
    for _,receipt in ipairs(lot) do
        local it=df.item.find(receipt.id)
        it.flags.hidden,it.flags.forbid=true,true
    end
    p.lot=lot
    if p.recipe and not return_to_shop(order,keeper,shop,p.shop) then return order.reason~=previous end
    p.stocked_on=calendar.native_now()
    order.state,order.phase,order.reason='ready','remote_ready',arrived
    return true
end

function advance(order,adv,unclaimed,prepare)
    local payload=order.remote
    if payload.native_pending then
        local merchant=find_unit(order.worker)
        if confirm_barter(order,adv,merchant) then return true end
        if not shown and merchant and complete_custody(order,merchant) then
            payload.native_pending=nil
            seal(order,merchant)
            return true
        end
        return false
    end
    if payload.import_id and payload.paid then
        return not payload.cleared and imports().clear(order,find_unit(order.worker)) or false
    end
    if order.state~='active' and order.state~='ready' or payload.cash then return false end
    if payload.import_id then return advance_import(order,adv,prepare) end
    if not adv or not dfhack.isMapLoaded() or not sites.local_site(adv) then return false end
    local phase,state,reason=order.phase,order.state,order.reason
    local source,origin=df.world_site.find(payload.route.site),df.world_site.find(order.site)
    local holder=policy.jurisdiction(source)
    if not payload.stocked_on and (not holder or holder.id~=payload.route.owner or
            not policy.route(source,origin,order.worker)) then
        release(order)
        order.reason='The other settlement can no longer fill this order.'
        return reason~=order.reason
    end
    if not payload.stocked_on and payload.route.legs then
        local state=reqscript('internal/resident-contracts/adventure_economy').get_state()
        local net=reqscript('internal/resident-contracts/shop_trade_network')
        local key=reqscript('internal/resident-contracts/adventure_economy').good_key(order.type,order.sub,order.mt,order.mi)
        for _,l in ipairs(payload.route.legs) do
            if not net.open_leg(state,l,order.worker,key,calendar.now()) then
                release(order)
                order.reason='The road is closed. I am waiting for word of another way.'
                return reason~=order.reason
            end
        end
    end
    local carrier,work_changed
    if payload.lot then carrier=find_unit(payload.carrier) end
    if not payload.lot then
        local lot,shop
        if not payload.work then carrier,lot,shop=find_stock(order,source,unclaimed) end
        if not lot and prepare then carrier,lot,shop,work_changed=prepare(order,source,adv) end
        if lot then
            payload.lot,payload.carrier,payload.source_shop=lot,carrier.hist_figure_id,shop
            payload.confirmed_on=calendar.native_now()
            order.phase,order.reason='in_transit',transit
        end
    end
    if payload.lot then
        local merchant=find_unit(order.worker)
        if payload.stocked_on and not merchant then
            return work_changed
        elseif not complete_custody(order,merchant,carrier) then
            release(order)
            order.state,order.reason='active',missing
        elseif payload.stocked_on then
            order.state,order.phase,order.reason='ready','remote_ready',arrived
        elseif near(merchant,carrier,origin) and fresh_shop(merchant,origin,payload.shop) then
            local stocked,changed=stock_at_shop(order,merchant,carrier)
            work_changed=work_changed or changed
            if stocked then
                release(order)
                payload.stocked_on=calendar.native_now()
                order.state,order.phase,order.reason='ready','remote_ready',arrived
            else order.reason=missing end
        else
            order.state,order.phase,order.reason='active','in_transit',transit
            if merchant and fresh_shop(merchant,origin,payload.shop) and gate.can_interact(merchant,carrier) and
                    not carrier.job.current_job and dfhack.maps.canWalkBetween(carrier.pos,merchant.pos) then
                -- Across an ordinary map boundary the item stays with its
                -- original, native carrier. Issue a path only on loaded tiles.
                payload.walk=payload.walk or {worker=payload.carrier}
                local hold=payload.walk.hold
                if hold and workplace.distance(workplace.localize(hold.goal,hold.origin),merchant.pos)>0 then release(order) end
                workplace.station_worker(payload.walk,carrier,merchant.pos)
            else release(order) end
        end
    end
    return work_changed or phase~=order.phase or state~=order.state or reason~=order.reason
end

local function release_cash(payload,customer)
    if not trade.rollback_deposit(customer,payload.cash) then payload.refund=true;return false end
    payload.cash,payload.refund=nil,nil
    return true
end

local function rollback_cargo(order,customer,merchant)
    local restored=true
    for i=#order.remote.lot,1,-1 do
        local receipt=order.remote.lot[i]
        if receipt.handed then
            if move_custody(order,receipt,customer,merchant,true) then receipt.handed=nil
            else restored=false end
        end
    end
    if restored then release_cash(order.remote,customer) end
end

function checkout(order,customer,merchant,selected_coins)
    assert(customer_here(order,customer,merchant),'Return to the original shop for this order.')
    local payload=order.remote
    if payload.native_pending or selected_coins and payload.cash then
        return false,'I could not secure the original coins for this order.'
    end
    if not payload.cash then
        if order.state~='ready' or not payload.stocked_on or not complete_custody(order,merchant) then
            return false,missing
        end
        local coins=selected_coins or trade.exact_coin_payment(merchant,customer,payload.terms.total,payload.civ)
        if not coins then return false,'You do not have the exact price in coins I recognize.' end
        payload.cash={}
        if not pcall(trade.deposit,customer,coins,payload.cash) then
            release_cash(payload,customer)
            return false,'I could not secure the original coins for this order.'
        end
    end
    if payload.refund then
        release_cash(payload,customer)
        return false,'I could not secure the original coins for this order.'
    end
    if not payload.paid then
        for _,receipt in ipairs(payload.lot) do
            if not receipt.handed then
                if not move_custody(order,receipt,merchant,customer,false) then
                    rollback_cargo(order,customer,merchant)
                    return false,missing
                end
                receipt.handed=true
            end
        end
        if not pcall(trade.settle,payload.cash,merchant) then
            return false,'The goods changed hands. I still need to settle the original coins.'
        end
        payload.paid=true
        record_sale(order,merchant)
    end
    order.item_ids={}
    for _,receipt in ipairs(payload.lot) do order.item_ids[#order.item_ids+1]=receipt.id end
    order.state,order.phase,order.reason='collected','finished',''
    if shown and shown.order==order then shown=nil end
    return true
end

function return_stock(order)
    local payload=order.remote
    local merchant,carrier=find_unit(order.worker),find_unit(payload.carrier)
    local origin=df.world_site.find(order.site)
    if not origin or not near(merchant,carrier,origin) or not fresh_shop(merchant,origin,payload.shop) then return false end
    local changed=false
    for _,receipt in ipairs(payload.lot) do
        if receipt.stocked then
            if not move_custody(order,receipt,merchant,carrier,false) then return changed end
            receipt.stocked=nil
            changed=true
        end
    end
    payload.return_lot,payload.lot=nil,nil
    order.reason=''
    return true
end

function cancel(order,customer,merchant)
    assert(merchant and customer_here(order,customer,merchant),'Return to the original shop for this order.')
    assert((order.state=='active' or order.state=='ready' or order.state=='failed') and not order.remote.cash and not order.remote.native_pending,
        'This order is already settled.')
    release(order)
    local payload=order.remote
    if payload.import_id then
        if payload.work then
            local worker=find_unit(payload.work.worker)
            if payload.work.worker~=merchant.hist_figure_id and not worker then payload.cancel_work=true
            else
                assert(reqscript('internal/resident-contracts/orders').cancel_autonomous(payload.work,worker),
                    'I cannot account for all of the original goods yet.')
            end
        end
        assert(imports().cancel(order,merchant),'I cannot account for all of the original goods yet.')
        order.state,order.reason='cancelled',''
        return
    end
    for _,receipt in ipairs(payload.lot or {}) do
        if receipt.stocked then payload.return_lot=true;break end
    end
    if not payload.return_lot then payload.lot=nil end
    local work=order.remote.work
    if work and work.state~='stocked' then order.remote.cancel_work=true end
    order.state,order.reason='cancelled',payload.return_lot and return_pending or ''
    if payload.return_lot then return_stock(order) end
end
