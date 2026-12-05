-- A resident can leave a funded order with the factor before the daily sale.
-- Its coins, project and quantity stay bound to the named purchaser.
--@ module=true
local trade=reqscript('internal/resident-contracts/trade')
local policy=reqscript('internal/resident-contracts/trade_policy')
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local demand=reqscript('internal/resident-contracts/trade_demand')
local sales=reqscript('internal/resident-contracts/consignment_sales')
local station=reqscript('internal/resident-contracts/freight_station')

local function resolve(id)
    local hf=df.historical_figure.find(id)
    local u=hf and hf.unit_id>=0 and df.unit.find(hf.unit_id)
    if not u and hf and hf.nemesis_id>=0 then
        local nem=df.nemesis_record.find(hf.nemesis_id)
        u=nem and nem.figure==hf and nem.unit
    end
    if u and u.hist_figure_id==id and dfhack.units.isAlive(u) then return u end
end

local function accepts(project,good)
    return project.good==good or project.goods and project.goods[good]
end

local function project_need(town,unit,entry,now,inventory)
    local ids={}
    for id,project in pairs(town.projects or {}) do
        if project.worker==unit.hist_figure_id and project.until_tick>=now and accepts(project,entry.good) then
            ids[#ids+1]=id
        end
    end
    table.sort(ids)
    for _,id in ipairs(ids) do
        local p=town.projects[id]
        local held=0
        for _,row in ipairs(inventory) do if accepts(p,row.good) then held=held+row.count end end
        local missing=math.max(0,p.count-held)
        if missing>0 then return id,missing,p.until_tick,p.building end
    end
    local purpose=demand.group(entry.good)
    local counters=unit.counters2
    if counters and (purpose=='food' and counters.hunger_timer>=172800
            or purpose=='drink' and counters.thirst_timer>=115200) then
        for _,row in ipairs(inventory) do if demand.group(row.good)==purpose then return end end
        return purpose,1,now+ledger.DAY
    end
end

local function purse(buyer,broker,mint)
    local ids,total={},0
    for _,it in ipairs(trade.inventory(buyer)) do
        if dfhack.items.getOwner(it)==buyer then
            local face,issuer=trade.spendable_coin(broker,buyer,it,mint)
            if face and issuer==mint then
                ids[it.id]=it:getStackSize()
                total=total+face*ids[it.id]
            end
        end
    end
    return ids,total
end

-- Only a named shop owner can authorize payment from that counter's
-- temporary coin stock. A workshop assignment alone confers no cash rights.
local function till(site,buyer,broker,mint,building,need)
    if not building then return end
    local shop=station.shop(site,buyer)
    if not shop then return end
    for _,counter in ipairs(station.counters(site,buyer,shop)) do
        if counter.owner==buyer and (counter.id==building or need:match('^shop/') and shop.building==building) then
            local items,balances,total={},{},0
            for _,slot in ipairs(counter.contained_items) do
                local item=slot.item
                if item and slot.use_mode==df.building_item_role_type.TEMP and item:getType()==df.item_type.COIN then
                    local holder=dfhack.items.getGeneralRef(item,df.general_ref_type.BUILDING_HOLDER)
                    local face,issuer=trade.spendable_coin(broker,buyer,item,mint)
                    if holder and holder.building_id==counter.id and face and issuer==mint then
                        items[#items+1]=item
                        balances[item.id]=item:getStackSize()
                        total=total+face*balances[item.id]
                    end
                end
            end
            if total>0 then return balances,total,items,counter end
        end
    end
end

local function seal(bid,buyer,plan,counter)
    local moved={}
    local ok=pcall(function()
        if counter then
            for _,part in ipairs(plan) do
                local item=df.item.find(part.id)
                assert(item and dfhack.items.moveToInventory(item,buyer,df.inv_item_role_type.Hauled,-1))
                moved[#moved+1]=item
            end
        end
        trade.deposit(buyer,plan,bid.coins)
    end)
    for _,item in ipairs(moved) do
        if dfhack.items.getHolderUnit(item)==buyer then
            dfhack.items.moveToBuilding(item,counter,df.building_item_role_type.TEMP)
        end
    end
    return ok
end

local function holdings(buyer)
    local inventory={}
    local native=reqscript('internal/resident-contracts/adventure_economy_world')
    for _,it in ipairs(trade.inventory(buyer)) do
        local good=native.item_key(it)
        if good then inventory[#inventory+1]={good=good,count=it:getStackSize()} end
    end
    return inventory
end

local function fund(data,world,town,site,buyer,party,now)
    if party[buyer.hist_figure_id] then return end
    local inventory=holdings(buyer)
    data.buyers=data.buyers or {}
    data.buyers[tostring(buyer.hist_figure_id)]={site=site.id,at=now,inventory=inventory}
    local bids=data.bids
    local candidates={}
    for _,entry in pairs(data.wares) do
        if entry.site==site.id and entry.owner~=buyer.hist_figure_id and entry.broker~=buyer.hist_figure_id
                and entry.count>0 and entry.mint then candidates[#candidates+1]=entry end
    end
    table.sort(candidates,function(a,b) return a.price<b.price or a.price==b.price and a.id<b.id end)
    for _,entry in ipairs(candidates) do
        local broker=resolve(entry.broker)
        local item=df.item.find(entry.id)
        if broker and item and dfhack.items.getHolderUnit(item)==broker and dfhack.items.getOwner(item)==broker
                and policy.actor_trade(buyer,site,broker) and policy.item(site,item,buyer)
                and station.close(buyer.pos,broker.pos,32) and dfhack.maps.canWalkBetween(buyer.pos,broker.pos)
                and reqscript('internal/resident-contracts/social_gate').can_interact(buyer,broker)
                and entry.price<=ledger.price(town,entry.good,entry.quality,entry.base) then
            local need,missing,expiry,building=project_need(town,buyer,entry,now,inventory)
            local key=need and table.concat({site.id,buyer.hist_figure_id,need},'/')
            if key and not bids[key] and (data.filled[key] or -1)<now then
                local balances,budget,available,counter=till(site,buyer,broker,entry.mint,building,need)
                if not balances then balances,budget=purse(buyer,broker,entry.mint) end
                local count=math.floor(math.min(missing,entry.count,budget/entry.price))
                -- Check exact change at each affordable quantity.
                while count>0 do
                    local amount=count*entry.price
                    local coins=trade.exact_coin_payment(broker,buyer,amount,entry.mint,balances,available)
                    if coins then
                        local bid={buyer=buyer.hist_figure_id,site=site.id,owner=entry.owner,broker=entry.broker,
                            original=entry.id,listing=entry.listing,need=need,building=building,till=counter and counter.id,count=count,
                            value=amount,price=entry.price,at=now,expires=expiry,coins={}}
                        bids[key]=bid
                        local ok=seal(bid,buyer,coins,counter)
                        if not ok then bid.refund=true end
                        -- The denomination, material and original batch are all on the receipt.
                        for _,coin in ipairs(bid.coins) do coin.original_only=nil end
                        return true
                    end
                    count=count-1
                end
            end
        end
    end
end

function observe(world,site,actor,now)
    local data=world.consignments
    local town=site and world.towns[tostring(site.id)]
    if not data or not town or not actor then return end
    data.bids=data.bids or {}
    data.filled=data.filled or {}
    local listed=false
    for _,e in pairs(data.wares) do if e.site==site.id and e.count>0 then listed=true;break end end
    if not listed and not next(data.bids) then return end
    local day=now//ledger.DAY
    if data.last_observed and data.last_observed[tostring(site.id)]==day then return end
    data.last_observed=data.last_observed or {}
    data.last_observed[tostring(site.id)]=day
    local party=reqscript('internal/resident-contracts/world_sites').party(actor)
    for _,id in ipairs(site.populace.nemesis) do
        local nem=df.nemesis_record.find(id)
        local hf=nem and nem.figure
        local unit=hf and resolve(hf.id)
        if unit and dfhack.units.isActive(unit) and dfhack.maps.getTileBlock(unit.pos)
                and reqscript('internal/resident-contracts/world_sites').local_position(site,unit.pos.x,unit.pos.y) then
            for key,bid in pairs(data.bids) do
                if bid.refund and bid.buyer==hf.id then
                    local till=bid.till and df.building.find(bid.till)
                    if (not bid.till or till and df.building_shopst:is_instance(till) and till.owner==unit)
                            and pcall(trade.deliver_deposit,bid.coins,unit,true) then
                        local done=true
                        for _,row in ipairs(bid.coins) do
                            if till and not row.in_till then
                                local it=df.item.find(row.id)
                                if it and dfhack.items.getHolderUnit(it)==unit and
                                        dfhack.items.moveToBuilding(it,till,df.building_item_role_type.TEMP) then row.in_till=true
                                else done=false end
                            end
                        end
                        if done then data.bids[key]=nil end
                    end
                end
            end
            if listed then fund(data,world,town,site,unit,party,now) end
        end
    end
    return true
end

function day(world,now,allowed)
    local data=world.consignments
    for key,expires in pairs(data.filled or {}) do if expires<now then data.filled[key]=nil end end
    for who,sample in pairs(data.buyers or {}) do
        if now-sample.at>ledger.WEEK then data.buyers[who]=nil end
    end
    local keys={}
    for key in pairs(data.bids or {}) do keys[#keys+1]=key end
    table.sort(keys)
    for _,key in ipairs(keys) do
        local bid=data.bids[key]
        if not bid.refund and bid.at<now then
            local entry=data.wares[tostring(bid.original)]
            local town=world.towns[tostring(bid.site)]
            local project=town and (town.projects or {})[bid.need]
            local valid_need=bid.need=='food' or bid.need=='drink' or project and project.worker==bid.buyer
                and accepts(project,entry and entry.good) and project.count>=bid.count
            if now<=bid.expires and entry and entry.count>=bid.count and entry.listing==bid.listing
                    and entry.site==bid.site and entry.owner==bid.owner and entry.broker==bid.broker
                    and entry.price*bid.count==bid.value and valid_need and allowed(entry,bid.site,bid.buyer) then
                local payee=table.concat({bid.site,bid.broker,bid.owner},'/')
                local cash=data.proceeds[payee] or {}
                data.proceeds[payee]=cash
                local payment={kind=bid.till and 'workshop' or 'resident',till=bid.till,value=bid.value,coins={},need=bid.need,building=bid.building}
                for _,coin in ipairs(bid.coins) do
                    cash[#cash+1]=coin
                    payment.coins[#payment.coins+1]={id=coin.id,count=coin.amount,batch=coin.batch}
                end
                local sale=sales.issue(data,entry,bid.count,bid.buyer,payment,now)
                sale.claims={{owner=bid.buyer,count=bid.count,site=bid.site}}
                data.bids[key]=nil
                data.filled[key]=bid.expires
                ledger.note_trade(town,entry.good,bid.count,now)
            else bid.refund=true end
        end
    end
end

local function at_town(id,site,now)
    local hf=df.historical_figure.find(id)
    local loc=hf and hf.info and hf.info.whereabouts
    return hf and hf.died_year<0 and loc and loc.site_id==site and loc.army_id<0 and loc.year>=0 and loc.year_tick>=0
        and loc.year*403200+loc.year_tick<=now and
        (loc.state==df.whereabouts_type.settler or loc.state==df.whereabouts_type.visitor)
end

local function native_buyer(world,town,who,entry,now)
    if not at_town(who,town.site,now) or not at_town(entry.broker,town.site,now) then return end
    local u=resolve(who)
    local sample=(world.consignments.buyers or {})[tostring(who)]
    local inventory=u and holdings(u) or sample and sample.site==town.site and sample.at<=now
        and now-sample.at<=ledger.WEEK and sample.inventory
    if not inventory then return end
    return {unit=u or {hist_figure_id=who},inventory=inventory,physical=u,broker=resolve(entry.broker)}
end

local function personal_payment(world,entry,who,count,info)
    local credit=world.carrier_funds or {}
    local id=tostring(who)
    local earnings=credit[id] or 0
    local u,broker=info.physical,info.broker
    local balances,total={},0
    if u and broker then balances,total=purse(u,broker,entry.mint) end
    count=math.min(count,math.floor(math.max(total,earnings)/entry.price))
    while count>0 do
        local value=count*entry.price
        if value<=earnings and trade.reward_coins({civ_id=entry.mint},value,true) then
            credit[id]=earnings-value
            return count,{kind='earnings',value=value,mint=entry.mint,available_before=earnings}
        elseif value<=total then
            local coins=trade.exact_coin_payment(broker,u,value,entry.mint,balances)
            if coins then
                local held={}
                local ok=pcall(trade.deposit,u,coins,held)
                if ok then
                    local proof={kind='resident',value=value,coins={}}
                    local key=table.concat({entry.site,entry.broker,entry.owner},'/')
                    local proceeds=world.consignments.proceeds
                    proceeds[key]=proceeds[key] or {}
                    for _,coin in ipairs(held) do
                        coin.original_only=nil
                        proceeds[key][#proceeds[key]+1]=coin
                        proof.coins[#proof.coins+1]={id=coin.id,batch=coin.batch,count=coin.amount}
                    end
                    return count,proof
                end
                -- An unresolved rollback stays with its original payer.
                local data=world.consignments
                local key='refund/'..who..'/'..entry.id
                data.bids[key]={buyer=who,site=entry.site,coins=held,refund=true}
                return
            end
        end
        count=count-1
    end
end

-- New off-map demand may arise after the adventurer leaves. Every debit uses
-- actual accessible purse coins or named earnings already on the world ledger.
-- A remembered purse balance alone can never pay for a sale.
function remote(world,now,local_site,available,allowed,read_buyer,pay)
    local data=world.consignments
    data.filled=data.filled or {}
    data.bids=data.bids or {}
    local lots={}
    for _,e in pairs(data.wares) do
        if e.site~=local_site and e.mint and not e.unavailable and e.count>0 and (e.listed or 0)<=now then lots[#lots+1]=e end
    end
    table.sort(lots,function(a,b) return a.price<b.price or a.price==b.price and a.id<b.id end)
    for _,e in ipairs(lots) do
        local town=world.towns[tostring(e.site)]
        if town and e.price<=ledger.price(town,e.good,e.quality,e.base) then
            local people,ordered={},{}
            for h,sample in pairs(data.buyers or {}) do
                if sample.site==e.site and sample.at<=now and now-sample.at<=ledger.WEEK then people[tonumber(h)]=true end
            end
            for _,p in pairs(town.projects or {}) do
                if p.worker and p.until_tick>=now and accepts(p,e.good) then people[p.worker]=true end
            end
            local purpose=demand.group(e.good)
            local worker=purpose and demand.worker(town,purpose)
            if worker then people[worker]=true end
            for who in pairs(people) do ordered[#ordered+1]=who end
            table.sort(ordered)
            for _,who in ipairs(ordered) do
                if e.count==0 then break end
                if who~=e.owner and who~=e.broker and available(who) and allowed(e,e.site,who) then
                    local info=(read_buyer or native_buyer)(world,town,who,e,now)
                    if info then
                        local supply={}
                        for _,row in ipairs(info.inventory) do supply[#supply+1]=row end
                        for id in pairs(sales.open_deliveries(data)) do
                            local sale=data.sales[id]
                            for _,claim in ipairs(sale.claims) do
                                if claim.owner==who and not claim.delivered then
                                    supply[#supply+1]={good=sale.good,count=claim.count}
                                end
                            end
                        end
                        local need,missing,expires,building=project_need(town,info.unit,e,now,supply)
                        if not need and worker==who then
                            local shortage=demand.forecast(world,town,purpose,e.good,now,now+ledger.WEEK).shortage
                            local held=0
                            for _,r in ipairs(supply) do if demand.group(r.good)==purpose then held=held+r.count end end
                            missing=math.min(shortage,1-held)
                            if missing>0 then need,expires='work/'..purpose,now+ledger.WEEK end
                        end
                        local key=need and table.concat({e.site,who,need},'/')
                        if key and not data.bids[key] and (data.filled[key] or -1)<now then
                            local count,proof=(pay or personal_payment)(world,e,who,math.min(missing,e.count),info)
                            if count then
                                proof.need,proof.building,proof.off_map=need,building,true
                                local sale=sales.issue(data,e,count,who,proof,now)
                                sale.claims={{owner=who,count=count,site=e.site}}
                                data.filled[key]=expires
                                ledger.note_trade(town,e.good,count,now)
                            end
                        end
                    end
                end
            end
        end
    end
end
