-- The broker holds the original goods. Cash from a sale waits for the owner.
--@ module=true
local custody=reqscript('internal/resident-contracts/freight_custody')
local economy=reqscript('internal/resident-contracts/adventure_economy')
local goods=reqscript('internal/resident-contracts/freight_goods')
local trade=reqscript('internal/resident-contracts/trade')
local selection=reqscript('internal/resident-contracts/barter_items')
local policy=reqscript('internal/resident-contracts/trade_policy')
local station=reqscript('internal/resident-contracts/freight_station')

local function records()
    local world=economy.get_state()
    if not world.consignments then
        local old=custody.book()
        world.consignments=old.consignments or {wares={},proceeds={},pending={}}
        if old.consignments then
            -- The economy owns both the funded sale and its stock title.
            -- Persist the new owner before discarding the legacy copy.
            economy.save()
            old.consignments=nil
            custody.save()
        end
    end
    return world.consignments
end

local function sales()
    return reqscript('internal/resident-contracts/consignment_sales')
end

function wares()
    local world=economy.get_state()
    local data=world and (world.consignments or custody.book().consignments)
    return data and data.wares or {},data and data.in_transit or {}
end

function reserved(id)
    local listed,carried=wares()
    return listed[tostring(id)]~=nil or carried[tostring(id)]~=nil
end

local function clear_empty(data,entry)
    if (entry.held or 0)>0 or (entry.sealed_count or 0)>0 then return end
    if entry.carrier then
        if data.in_transit then data.in_transit[tostring(entry.id)]=nil end
    elseif entry.count==0 then data.wares[tostring(entry.id)]=nil end
end

local function verify_original(entry,item,broker)
    return item and dfhack.items.getHolderUnit(item)==broker and dfhack.items.getOwner(item)==broker
        and item:getStackSize()==(entry.held or entry.count) and economy.item_key(item)==entry.good
        and (entry.quality==nil or item:getQuality()==entry.quality)
        and (entry.maker==nil or item:getMaker()==entry.maker)
end

local function same_materials(a,b)
    if not a or not b or #a~=#b then return false end
    for i,x in ipairs(a) do
        local y=b[i]
        if x.kind~=y.kind or x.mt~=y.mt or x.mi~=y.mi or x.grown~=y.grown or x.animal~=y.animal then return false end
    end
    return true
end

local function witness(stock,holder,item)
    local pos=reqscript('internal/resident-contracts/map_position')
    local place=pos.absolute(holder.pos)
    local mark=stock.last_held
    if mark and mark.count==stock.held and mark.holder==holder.hist_figure_id and pos.same(mark.point,place) then return end
    stock.last_held={id=item.id,count=stock.held,holder=holder.hist_figure_id,point=place,signature=goods.signature(item)}
    return true
end

-- DF retirement can detach an entire checked stack at its keeper's feet
-- without retaining its ownership reference. Never reclaim an owned, moved,
-- substituted or differently-sized item on the strength of a commodity name.
local function restore_counter(stock,item,broker,site)
    if not item or stock.id~=item.id or stock.site~=site.id or broker.hist_figure_id~=stock.broker
            or not stock.materials or stock.quality==nil or stock.maker==nil or (stock.held or 0)<=0 then return end
    local f=item.flags
    if not f.on_ground or f.artifact or f.construction or f.in_job or f.trader or f.hostile or f.hidden
            or f.forbid or f.garbage_collect or f.removed or item.world_data_id~=-1 or item.flags2.location_reserved
            or #item.general_refs~=0 or #item.specific_refs~=0 or #dfhack.items.getContainedItems(item)>0
            or dfhack.items.getOwner(item) or dfhack.items.getHolderUnit(item)
            or economy.item_key(item)~=stock.good or item:getStackSize()~=stock.held
            or item:getQuality()~=stock.quality or item:getMaker()~=stock.maker
            or not same_materials(stock.materials,policy.item_materials(item)) then return end
    local pos=reqscript('internal/resident-contracts/map_position')
    local mark=stock.last_held
    if mark then
        if mark.id~=stock.id or mark.count~=stock.held or mark.holder~=stock.broker
                or mark.signature~=goods.signature(item) or not pos.same(mark.point,pos.absolute(item.pos)) then return end
    else
        -- Older receipts lack the tile witness. Require the original official
        -- and the item on the very same tile of the still-operating station.
        local dock=station.dock(site)
        local at=dock and station.locate(dock,broker)
        if not pos.same(item.pos,broker.pos) or not at or not station.close(broker.pos,at,8)
                or not station.official(broker,site) then return end
    end
    local sites=reqscript('internal/resident-contracts/world_sites')
    if not sites.local_position(site,item.pos.x,item.pos.y) or not sites.local_position(site,broker.pos.x,broker.pos.y)
            or not dfhack.units.isActive(broker) or not dfhack.maps.getTileBlock(item.pos)
            or not station.close(item.pos,broker.pos,8) or not dfhack.maps.canWalkBetween(broker.pos,item.pos) then return end
    local floor=pos.copy(item.pos)
    if not dfhack.items.moveToInventory(item,broker,df.inv_item_role_type.Hauled,-1) then return end
    if not dfhack.items.setOwner(item,broker) then dfhack.items.moveToGround(item,floor);return end
    stock.unavailable=nil
    witness(stock,broker,item)
    return true
end

local function offered(item,owner,site,broker)
    local who=dfhack.items.getOwner(item)
    local good=economy.item_key(item)
    return who and who.id==owner.id and trade.transferable_original(item,owner) and good
        and (goods.can_supply(good) or good:match('^BOOK:')) and policy.item(site,item,broker) and good
end

local function recover_transfer(id,rows,source,target)
    if trade.reclaim_deposit(rows,source,target) then return end
    local data=records()
    data.recoveries=data.recoveries or {}
    data.recoveries[tostring(id)]={source=source.hist_figure_id,target=target.hist_figure_id,rows=rows}
    local entry=data.wares[tostring(id)]
    if entry then entry.unavailable=true end
    economy.save()
end

local function kilograms(item)
    if not item.flags.weight_computed then item:calculateWeight() end
    return item.weight.whole+item.weight.fraction/1000000
end

local function commit_listing(item,owner,broker,site)
    local good=offered(item,owner,site,broker)
    if not good or reserved(item.id) or (records().recoveries or {})[tostring(item.id)] then return end
    local amount=math.max(1,economy.price(site.id,good,item:getQuality()) or 0)
    local count=item:getStackSize()
    local world=economy.get_state()
    local data=records()
    local serial=(data.next_listing or 0)+1
    local entry={id=item.id,owner=owner.hist_figure_id,broker=broker.hist_figure_id,site=site.id,good=good,
        held=count,count=count,kg=kilograms(item)/count,price=amount,mint=economy.currency(site.id),quality=item:getQuality(),
        maker=item:getMaker(),materials=policy.item_materials(item),base=economy.native_price(good),
        listing=serial,listed=reqscript('internal/resident-contracts/world_time').now()}
    local rows={}
    local ok=pcall(function()
        trade.deposit(owner,{{id=item.id,n=count,role='raw',original_only=true}},rows)
        trade.deliver_deposit(rows,broker,true)
    end)
    if not ok then recover_transfer(item.id,rows,owner,broker);return end
    witness(entry,broker,item)
    data.wares[tostring(item.id)],data.next_listing=entry,serial
    if data.last_observed then data.last_observed[tostring(site.id)]=nil end
    local town=world.towns and world.towns[tostring(site.id)]
    if town then town.market_sample=nil end
    economy.save()
    return amount
end

local function counter_key(site,broker,owner)
    return table.concat({site.id,broker.hist_figure_id,owner.hist_figure_id},'/')
end

local function return_goods(entry,broker,owner,site)
    local item=df.item.find(entry.id)
    if not verify_original(entry,item,broker) then restore_counter(entry,item,broker,site) end
    if not verify_original(entry,item,broker) or entry.count<=0 then return end
    local rows={}
    local ok=pcall(function()
        trade.deposit(broker,{{id=entry.id,n=entry.count,role='raw',original_only=true}},rows)
        trade.deliver_deposit(rows,owner)
    end)
    if not ok then recover_transfer(entry.id,rows,broker,owner);return end
    entry.held=(entry.held or entry.count)-entry.count
    entry.count=0
    if entry.held>0 and entry.last_held then witness(entry,broker,item) end
    clear_empty(records(),entry)
    economy.save()
    return true
end

function menu(actor,broker,site,context,station_check)
    local function current()
        local owner,_,seller=context.check()
        if owner and owner.hist_figure_id==actor.hist_figure_id and seller and seller.hist_figure_id==broker.hist_figure_id
                and station_check(seller,site) then return owner,seller end
    end
    local wares={}
    for _,item in ipairs(trade.inventory(actor)) do
        if offered(item,actor,site,broker) and #wares<8 then wares[#wares+1]=item.id end
    end
    if #wares>0 then
        context.add(context.navigation('Will you sell some of my wares for me?','depot consign goods',function()
            local options={}
            for _,id in ipairs(wares) do
                local item=df.item.find(id)
                if item then
                    local label=dfhack.df2utf(dfhack.items.getDescription(item,0))
                    options[#options+1]=context.choice(('Please offer my %s for sale.'):format(label),'consign',function()
                        local owner,seller=current()
                        local original=df.item.find(id)
                        local price=seller and original and commit_listing(original,owner,seller,site)
                        context.reply(price and ('I will ask %d apiece and keep the coins for you.'):format(price)
                            or 'I could not take those goods.')
                        context.finish()
                    end)
                end
            end
            context.page(options,context.finish)
        end))
    end
    local unsold={}
    for id,entry in pairs(records().wares) do
        if entry.site==site.id and entry.owner==actor.hist_figure_id and entry.broker==broker.hist_figure_id and entry.count>0 then
            unsold[#unsold+1]=id
        end
    end
    if #unsold>0 then
        table.sort(unsold)
        context.add(context.navigation('I would like my unsold wares back.','return consignment',function()
            local options={}
            for _,id in ipairs(unsold) do
                local listed=records().wares[id]
                local item=listed and df.item.find(listed.id)
                if item then
                    local label=dfhack.df2utf(dfhack.items.getDescription(item,0))
                    if listed.count~=item:getStackSize() then
                        label=label:gsub('%s*%[%d+%]$','')..' ['..listed.count..']'
                    end
                    options[#options+1]=context.choice(('Please give me back my %s.'):format(label),'return consignment goods',function()
                        local owner,seller=current()
                        local entry=records().wares[id]
                        local ok=seller and entry==listed and return_goods(entry,seller,owner,site)
                        context.reply(ok and 'Here are your unsold wares.' or 'I could not find those wares.')
                        context.finish()
                    end)
                end
            end
            context.page(options,context.finish)
        end))
    end
    local function owner_purses(data)
        local keys={}
        for key in pairs(data.proceeds) do
            local source,owner=key:match('^(%d+)/%-?%d+/(%d+)$')
            if tonumber(source)==site.id and tonumber(owner)==actor.hist_figure_id then keys[#keys+1]=key end
        end
        table.sort(keys)
        return keys
    end
    local function outstanding(data)
        for _,sale in pairs(data.sales or {}) do
            if sale.owner==actor.hist_figure_id and sale.site==site.id
                    and (sale.payment.kind=='house' or sale.payment.kind=='earnings') and not sale.collected then return true end
        end
    end
    if #owner_purses(records())>0 or outstanding(records()) then
        context.add(context.choice('Do you have the coins from my sale?','consignment coins',function()
            local owner,seller=current()
            if owner and owner.hist_figure_id==actor.hist_figure_id and seller and seller.hist_figure_id==broker.hist_figure_id then
                local data=records()
                local ok=true
                for _,key in ipairs(owner_purses(data)) do
                    if pcall(trade.deliver_deposit,data.proceeds[key],owner) then data.proceeds[key]=nil
                    else ok=false end
                end
                for _,sale in pairs(data.sales or {}) do
                    if sale.owner==owner.hist_figure_id and sale.site==site.id
                            and not sale.collected then
                        if sale.payment.kind=='house' or sale.payment.kind=='earnings' then
                            local paid=goods.disburse(seller,owner,sale.payment.value,sale.payment.mint)
                            if paid then
                                sale.collected={}
                                for _,coin in ipairs(paid) do sale.collected[#sale.collected+1]=coin.id end
                            else ok=false end
                        elseif not data.proceeds[table.concat({sale.site,sale.broker,sale.owner},'/')] then sale.collected=true end
                    end
                end
                economy.save()
                context.reply(ok and 'Here are the coins from your sale.' or 'I still owe you some of the coins.')
            end
            context.finish()
        end))
    end
end

local function undo(pending,buyer,broker)
    local goods_back=trade.reclaim_deposit(pending.stock,broker,buyer)
    return goods_back and trade.reclaim_deposit(pending.cash,buyer,broker)
end

function recover(buyer)
    local key=tostring(buyer.hist_figure_id)
    local pending=records().pending[key]
    local broker=pending and df.unit.find(pending.broker)
    if broker and broker.hist_figure_id==pending.broker_hfid and dfhack.units.isAlive(broker)
            and station.close(buyer.pos,broker.pos,8) and undo(pending,buyer,broker) then
        records().pending[key]=nil
        economy.save()
    end
end

local function checkout_coins(barter,actor,site,amount)
    local broker=barter.merchant
    if barter.currency_trade[0]~=0 then return end
    local mint=economy.currency(site.id)
    if barter.currency_trade[1]>0 then
        if barter.currency_trade[1]~=amount or #selection.selected(barter,1)>0 then return end
        local balances={}
        for _,coin in ipairs(barter.your_currency) do balances[coin.id]=coin:getStackSize() end
        return trade.exact_coin_payment(broker,actor,amount,broker.civ_id,balances)
    end
    if not mint then return end
    local coins,value={},0
    for _,row in ipairs(selection.selected(barter,1)) do
        local face,issuer=trade.spendable_coin(broker,actor,row.item,mint)
        if not face or issuer~=mint then return end
        value=value+face*row.count
        coins[#coins+1]={id=row.item.id,n=row.count,role='pay',original_only=true}
    end
    if value==amount then return coins end
end

function prepare(barter,actor,site,at_depot)
    local broker=barter.merchant
    local wares,owner,amount,other={},nil,0,false
    for _,row in ipairs(selection.selected(barter,0)) do
        local entry=records().wares[tostring(row.item.id)]
        if not entry then
            other=true
        elseif not at_depot or entry.site~=site.id or entry.broker~=broker.hist_figure_id
                or economy.item_key(row.item)~=entry.good or not policy.item(site,row.item,broker)
                or not verify_original(entry,row.item,broker) or row.count>entry.count or row.count<1 or owner and owner~=entry.owner then
            return nil,'The wares must be sold on their own account.'
        else
            owner=entry.owner
            wares[#wares+1]={id=entry.id,n=row.count,role='raw',original_only=true,price=entry.price,listing=entry.listing}
            amount=amount+entry.price*row.count
        end
    end
    if not owner then return end
    if other or owner==actor.hist_figure_id then return nil,'The wares must be sold on their own account.' end
    if records().pending[tostring(actor.hist_figure_id)] then return nil,'I still need to return the previous goods or coins.' end
    local coins=checkout_coins(barter,actor,site,amount)
    if not coins then return nil,('I promised to take %d in coin for those wares.'):format(amount) end
    for _,row in ipairs(coins) do row.original_only=true end
    return {owner=owner,goods=wares,coins=coins}
end

function checkout(plan,buyer,broker,site)
    local data=records()
    local key=tostring(buyer.hist_figure_id)
    if data.pending[key] then return false end
    for _,row in ipairs(plan.goods) do
        local entry=data.wares[tostring(row.id)]
        if not entry or entry.owner~=plan.owner or entry.site~=site.id or entry.broker~=broker.hist_figure_id
                or entry.price~=row.price or entry.listing~=row.listing or row.n<1 or row.n>entry.count or not verify_original(entry,df.item.find(row.id),broker) then return false end
    end
    local pending={broker=broker.id,broker_hfid=broker.hist_figure_id,stock={},cash={}}
    data.pending[key]=pending
    local ok=pcall(function()
        trade.deposit(buyer,plan.coins,pending.cash)
        trade.deposit(broker,plan.goods,pending.stock)
        trade.deliver_deposit(pending.stock,buyer)
    end)
    if not ok then
        if undo(pending,buyer,broker) then data.pending[key]=nil end
        economy.save()
        return false
    end
    local payee=counter_key(site,broker,{hist_figure_id=plan.owner})
    local cash=data.proceeds[payee] or {}
    data.proceeds[payee]=cash
    for _,row in ipairs(pending.cash) do
        -- An issued coin can be replaced from its cleared receipt if the
        -- native save discarded the sealed original while it was off-map.
        row.original_only=nil
        cash[#cash+1]=row
    end
    for i,row in ipairs(plan.goods) do
        local id=tostring(row.id)
        local entry=data.wares[id]
        entry.held=(entry.held or entry.count)-row.n
        local payment={kind='native',value=entry.price*row.n,coins={}}
        for _,coin in ipairs(pending.cash) do payment.coins[#payment.coins+1]={id=coin.id,count=coin.amount} end
        local sale=sales().issue(data,entry,row.n,buyer.hist_figure_id,payment,economy.get_state().clock)
        sale.claims={{owner=buyer.hist_figure_id,count=row.n,delivered=pending.stock[i].id}}
        if entry.held>0 and entry.last_held then witness(entry,broker,df.item.find(entry.id)) end
        clear_empty(data,entry)
        economy.note_trade(site.id,entry.good,row.n)
    end
    data.pending[key]=nil
    economy.save()
    return true
end

local function resident(hfid)
    local figure=df.historical_figure.find(hfid)
    if not figure or figure.died_year>=0 then return end
    local unit=figure.unit_id>=0 and df.unit.find(figure.unit_id)
    if not unit and figure.nemesis_id>=0 then
        local nem=df.nemesis_record.find(figure.nemesis_id)
        unit=nem and nem.figure==figure and nem.unit
    end
    return unit and unit.hist_figure_id==hfid and dfhack.units.isAlive(unit) and unit or nil
end

function allowed(entry,site,buyer)
    if not entry.materials or entry.unavailable or not policy.actor_trade(buyer,site)
            or not policy.materials_allowed(site,entry.materials,buyer) then return false end
    local hf=df.historical_figure.find(buyer)
    local holder=df.historical_figure.find(entry.carrier or entry.broker)
    return hf and hf.died_year<0 and holder and holder.died_year<0
end

-- Move only the recorded piece. A split or a partial rollback remains tied
-- to its source account until the actual recipient inventory confirms it.
local function hand_over(data,stock,from,to,claim)
    local item=df.item.find(stock.id)
    if not from or not to or (data.recoveries or {})[tostring(stock.id)] then return end
    if not claim.sealed then
        if claim.count>(stock.held or stock.count) or not verify_original(stock,item,from) then return end
        if from==to and claim.count==stock.held then
            claim.delivered,stock.held=item.id,0
            if claim.spoiled then item.flags.rotten=true end
            clear_empty(data,stock)
            return true
        end
        local held={}
        local ok=pcall(trade.deposit,from,{{id=stock.id,n=claim.count,role='raw',original_only=true}},held)
        if not ok then
            if #held>0 and not trade.reclaim_deposit(held,from,to) then
                data.recoveries=data.recoveries or {}
                data.recoveries[tostring(stock.id)]={source=from.hist_figure_id,target=to.hist_figure_id,rows=held}
                stock.unavailable=true
                return true
            end
            return
        end
        claim.sealed=held
        stock.sealed_count=(stock.sealed_count or 0)+claim.count
        stock.held=(stock.held or stock.count)-claim.count
    end
    if pcall(trade.deliver_deposit,claim.sealed,to,true) then
        claim.delivered=claim.sealed[1].id
        if not stock.carrier and stock.held>0 and stock.last_held then
            local remaining=df.item.find(stock.id)
            if verify_original(stock,remaining,from) then witness(stock,from,remaining) end
        end
        claim.split_from=claim.sealed[1].split_from
        local piece=df.item.find(claim.delivered)
        if piece and claim.spoiled then piece.flags.rotten=true end
        claim.sealed=nil
        stock.sealed_count=stock.sealed_count-claim.count
        clear_empty(data,stock)
    elseif trade.reclaim_deposit(claim.sealed,from,to) then
        claim.sealed=nil
        stock.sealed_count=stock.sealed_count-claim.count
        stock.held=stock.held+claim.count
    end
    return true
end

local function take_load(data,sale,stock,broker,carrier)
    local pickup=sale.pickup or {count=sale.count}
    if not hand_over(data,stock,broker,carrier,pickup) then return end
    sale.pickup=pickup
    if pickup.delivered then
        local lot={id=pickup.delivered,listing=sale.listing,carrier=carrier.hist_figure_id,broker=sale.broker,
            original=sale.original,count=sale.count,held=sale.count,good=sale.good,site=sale.site,
            maker=stock.maker,quality=sale.quality,base=stock.base,materials=stock.materials,
            split_from=pickup.split_from,shipment=sale.shipment}
        sale.transport=lot
        data.in_transit=data.in_transit or {}
        data.in_transit[tostring(lot.id)]=sale.id
    end
    return true
end

function load_carrier(world,s,carrier,in_daily_step)
    local data=world and world.consignments
    local sale=data and data.sales and data.sales[tostring(s.consignment_id)]
    if not sale or sale.shipment~=s.id or sale.transport or sale.arrived or s.phase~='outbound' then return end
    carrier=carrier or resident(sale.buyer)
    local broker=resident(sale.broker)
    if not carrier or carrier.hist_figure_id~=sale.buyer or s.members[1]~=sale.buyer or not broker
            or not dfhack.units.isActive(carrier) or not dfhack.units.isActive(broker) then return end
    local sites=reqscript('internal/resident-contracts/world_sites')
    local a,b=sites.local_site(carrier),sites.local_site(broker)
    if not a or not b or a.id~=s.source or b.id~=s.source
            or not dfhack.maps.canWalkBetween(broker.pos,carrier.pos) then return end
    local stock=data.wares[tostring(sale.original)]
    if not stock or stock.listing~=sale.listing then return end
    local item=df.item.find(stock.id)
    if not verify_original(stock,item,broker) then restore_counter(stock,item,broker,b) end
    if take_load(data,sale,stock,broker,carrier) and not in_daily_step then economy.save() end
    return sale.transport~=nil
end

-- When the native item is visible, absence from the carrier's actual stock
-- limits collection. Offloaded objects keep their original receipt.
function onboard(sale)
    local stock=sale.transport
    if not stock then return sale.count end
    local item=df.item.find(stock.id)
    local carrier=resident(stock.carrier)
    if not carrier or item and item.world_data_id and item.world_data_id>=0 then return stock.held end
    if not item then return dfhack.units.isActive(carrier) and 0 or stock.held end
    if item.flags.garbage_collect or item.flags.removed or dfhack.items.getHolderUnit(item)~=carrier
            or dfhack.items.getOwner(item)~=carrier or economy.item_key(item)~=stock.good
            or item:getQuality()~=stock.quality or item:getMaker()~=stock.maker then return 0 end
    return math.min(stock.held,item:getStackSize()),item.flags.rotten
end

function reconcile(world,site_id)
    local data=world.consignments
    if not data then return end
    local changed=false
    for id,record in pairs(data.recoveries or {}) do
        local source,target=resident(record.source),resident(record.target)
        if source and target and trade.reclaim_deposit(record.rows,source,target) then
            data.recoveries[id]=nil
            changed=true
        end
    end
    for id in pairs(sales().open_deliveries(data)) do
        local sale=data.sales[id]
        local stock=sale.transport or data.wares[tostring(sale.original)]
        if not sale.transport and sale.pickup and sale.pickup.sealed and stock and stock.listing==sale.listing then
            if take_load(data,sale,stock,resident(sale.broker),resident(sale.buyer)) then
                changed=true
                stock=sale.transport or stock
            end
        end
        if stock and stock.listing==sale.listing and not (sale.pickup and sale.pickup.sealed) then
            for _,claim in ipairs(sale.claims) do
                if not claim.delivered and (sale.site==site_id or claim.site==site_id) then
                    if hand_over(data,stock,resident(stock.carrier or sale.broker),resident(claim.owner),claim) then changed=true end
                end
            end
        end
        if sales().undelivered(sale)==0 then data.open_deliveries[id]=nil end
    end
    return changed
end

-- Called before Adventure retirement and while a reclaimed fort still has
-- its native item holders. Refresh the exact tile after any controlled split.
function checkpoint(world)
    local data=world.consignments
    if not data or not dfhack.isMapLoaded() then return end
    local changed=false
    for _,stock in pairs(data.wares) do
        local broker=resident(stock.broker)
        local it=df.item.find(stock.id)
        if stock.held and broker and dfhack.units.isActive(broker) and dfhack.maps.getTileBlock(broker.pos)
                and verify_original(stock,it,broker) and witness(stock,broker,it) then changed=true end
    end
    return changed
end

-- Porters and beasts reserve one fifth of their current native body mass
-- for freight, less the weight of everything they already carry.
local function spare_mass(unit)
    local remaining=unit.body.size_info.size_cur/5000
    for _,inv in ipairs(unit.inventory) do remaining=remaining-kilograms(inv.item) end
    return math.max(0,remaining)
end

local function weigh_carriers(world,site,now)
    local town=world.towns[tostring(site.id)]
    if not town or town.portage and town.portage.at//1200==now//1200 then return end
    local proof={at=now,carriers={}}
    town.portage=proof
    local eligible={}
    for _,id in ipairs(town.carriers or {}) do eligible[id]=true end
    if town.carrier then eligible[town.carrier]=true end
    if town.issuer then eligible[town.issuer]=true end
    local pack=reqscript('internal/resident-contracts/pack_cargo')
    local here=reqscript('internal/resident-contracts/world_sites')
    local owned={}
    for _,u in ipairs(df.global.world.units.active) do
        local owner=u.relationship_ids[df.unit_relationship_type.PetOwner]
        if owner>=0 and pack.pack_animal(u) then
            owned[owner]=owned[owner] or {}
            table.insert(owned[owner],u)
        end
    end
    for hfid in pairs(eligible) do
        local u=resident(hfid)
        if u and dfhack.units.isActive(u) and here.local_position(site,u.pos.x,u.pos.y) then
            local sample={kg=spare_mass(u),animals={}}
            for _,animal in ipairs(owned[u.id] or {}) do
                if pack.reachable(u,animal) and not animal.flags1.chained and not animal.flags1.ridden
                        and not animal.job.current_job then
                    sample.kg=sample.kg+spare_mass(animal)
                    sample.animals[#sample.animals+1]=animal.id
                end
            end
            proof.carriers[tostring(hfid)]=sample
        end
    end
    return true
end

function observe(world,actor,site,now)
    local data=world.consignments
    if not data and custody.book().consignments then data=records() end
    if not data or not site then return end
    local changed=false
    for _,entry in pairs(data.wares) do
        if entry.site==site.id then
            local broker=resident(entry.broker)
            if broker and dfhack.units.isActive(broker) then
                local item=df.item.find(entry.id)
                if not verify_original(entry,item,broker) and restore_counter(entry,item,broker,site) then changed=true end
                if verify_original(entry,item,broker) and entry.held and witness(entry,broker,item) then changed=true end
                local unavailable=(data.recoveries or {})[tostring(entry.id)]~=nil or not verify_original(entry,item,broker) or nil
                if unavailable~=entry.unavailable then entry.unavailable=unavailable;changed=true end
                if not unavailable and not entry.materials then
                    entry.held=entry.count
                    entry.kg=kilograms(item)/entry.count
                    entry.mint=economy.currency(site.id)
                    entry.quality,entry.maker=item:getQuality(),item:getMaker()
                    entry.materials=policy.item_materials(item)
                    entry.base=economy.native_price(entry.good)
                    data.next_listing=(data.next_listing or 0)+1
                    entry.listing,entry.listed=data.next_listing,now
                    changed=true
                end
            end
        end
    end
    local weighed=false
    for _,entry in pairs(data.wares) do
        if entry.site==site.id and entry.count>0 then weighed=weigh_carriers(world,site,now);break end
    end
    local moved=reconcile(world,site.id)
    local funded=reqscript('internal/resident-contracts/consignment_buyers').observe(world,site,actor,now)
    return changed or moved or funded or weighed
end
