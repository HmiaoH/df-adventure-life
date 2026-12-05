-- Look at merchandise where its actual shopkeeper can sell it.
--@ module=true
local economy=reqscript('internal/resident-contracts/adventure_economy')
local merchandise=reqscript('internal/resident-contracts/freight_shop_merchandise')
local station=reqscript('internal/resident-contracts/freight_station')
local sites=reqscript('internal/resident-contracts/world_sites')
local orders=reqscript('internal/resident-contracts/orders')
local policy=reqscript('internal/resident-contracts/trade_policy')
local basket=reqscript('internal/resident-contracts/barter_items')
local trade=reqscript('internal/resident-contracts/trade')

local function sale_item(item,keeper,reserved,listed,carried)
    local f=item.flags
    if reserved[item.id] or listed[tostring(item.id)] or carried[tostring(item.id)] or f.artifact or f.artifact_mood or f.in_job or f.construction or f.garbage_collect
            or f.removed or item.flags2.location_reserved or f.hidden or f.forbid or f.rotten or f.on_fire or f.hostile or item:getMagic()
            or #item.specific_refs>0 or item:getType()==df.item_type.COIN then return end
    local owner=dfhack.items.getOwner(item)
    if owner and owner.id~=keeper.id then return end
    if #dfhack.items.getContainedItems(item)>0 then return end
    for _,ref in ipairs(item.general_refs) do
        if ref:getType()==df.general_ref_type.CONTAINS_UNIT then return end
    end
    return economy.item_key(item)
end

function catalogue(actor,site)
    local list={}
    if not site or not actor then return list end
    local reserved=orders.reserved_shop_items()
    local listed,carried=reqscript('internal/resident-contracts/freight_consignments').wares()
    for _,keeper in ipairs(df.global.world.units.active) do
        if keeper~=actor and keeper.hist_figure_id>=0 and dfhack.units.isActive(keeper) and dfhack.units.isAlive(keeper)
                and sites.local_position(site,keeper.pos.x,keeper.pos.y) then
            local shop=station.shop(site,keeper)
            if shop and (shop.building or shop.counter) and policy.actor_trade(actor,site,keeper) then
                local seller={site=site.id,building=shop.building,counter=shop.counter,holder=keeper.hist_figure_id,label=shop.label,
                    counter_chunk=shop.counter_chunk,counter_building=shop.counter_building,
                    keeper_name=dfhack.df2utf(dfhack.translation.translateName(keeper.name,true))}
                local shelf={}
                merchandise.visit(keeper,function(item)
                    local good=sale_item(item,keeper,reserved,listed,carried)
                    if not good or not policy.item(site,item,keeper) then return end
                    local count,grade=item:getStackSize(),item:getQuality()
                    if count<1 then return end
                    local value=dfhack.items.getValue(item)/count
                    local unit_price=math.max(1,math.ceil(value),economy.price(site.id,good,grade) or 0)
                    local key=table.concat({good,grade,unit_price,value},'/')
                    local lot=shelf[key]
                    if not lot then
                        lot={good=good,quality=grade,count=0,base=math.max(1,value/(1+grade*0.25)),
                            unit_price=unit_price,shop=seller,items={}}
                        list[#list+1]=lot
                        shelf[key]=lot
                    end
                    lot.count=lot.count+count
                    -- Actual material, decoration and contents can affect the destination's ethics.
                    lot.items[#lot.items+1]={id=item.id,count=count}
                end)
            end
        end
    end
    return list
end

function for_destination(list,destination,recipient)
    local result={}
    for _,lot in ipairs(list) do
        local eligible=0
        for _,piece in ipairs(lot.items) do
            local item=df.item.find(piece.id)
            if item and policy.item(destination,item,recipient) then eligible=eligible+piece.count end
        end
        if eligible>0 then
            result[#result+1]={good=lot.good,quality=lot.quality,count=eligible,base=lot.base,
                unit_price=lot.unit_price,shop=lot.shop}
        end
    end
    return result
end

function supplier(row)
    local s=row.shop
    if s.keeper_name and s.keeper_name~='' then return ('%s (%s)'):format(s.label,s.keeper_name) end
    return s.label
end

local function same_shop(quoted,current)
    if not quoted or quoted.site~=current.site or quoted.holder~=current.holder then return false end
    if quoted.building then return quoted.building==current.building end
    return quoted.counter and current.counter and (quoted.counter==current.counter or
        quoted.counter_chunk and quoted.counter_building and quoted.counter_chunk==current.counter_chunk
        and quoted.counter_building==current.counter_building)
end

-- Tie the offer to this adventurer's active bill and the original selling
-- establishment. Check the actual items from DF's current goods list.
function purchase(barter,actor,site)
    local keeper=barter.merchant
    if not (site and keeper and barter.open and barter.personal and not barter.demand_only and
            barter.your_trader and barter.your_trader.id==actor.id) then return end
    local job=economy.active(actor.hist_figure_id,site.id)
    if not (job and job.procurement and job.phase=='hauling' and job.owner==actor.hist_figure_id
            and job.source==site.id and not job.procurement_checkout) then return end
    local shop=station.shop(site,keeper)
    local keeper_site=sites.local_site(keeper)
    local destination=df.world_site.find(job.dest)
    if not keeper_site or keeper_site.id~=site.id or not destination or not policy.route(site,destination,actor) then return end
    local left={}
    for index,row in ipairs(job.rows) do
        local quoted=row.shop
        -- The named keeper may finish an ordinary sale away from the counter.
        -- The agreed foreign-coin price still requires the quoted premises.
        local relevant=shop and same_shop(quoted,shop) or not shop and quoted
            and quoted.site==site.id and quoted.holder==keeper.hist_figure_id
        if relevant then
            local remaining=row.count-((job.procured or {})[tostring(index)] or 0)
            if remaining>0 then left[index]=remaining end
        end
    end
    if not next(left) then return end
    local stock,reserved={},orders.reserved_shop_items()
    local listed,carried=reqscript('internal/resident-contracts/freight_consignments').wares()
    merchandise.visit(keeper,function(item)
        if (job.procurement_items or {})[tostring(item.id)] then return end
        local good=sale_item(item,keeper,reserved,listed,carried)
        if good and policy.item(site,item,keeper) and policy.item(destination,item,job.receiver) then stock[item.id]=good end
    end)
    local selected=basket.selected(barter,0)
    local plan={job=job,rows={},value=0,whole=true,at_shop=shop and station.close(actor.pos,keeper.pos,8)}
    for _,choice in ipairs(selected) do
        local item,count=choice.item,choice.count
        local good,amount=stock[item.id],0
        if good and count>0 then
            local grade=item:getQuality()
            local base=math.max(1,dfhack.items.getValue(item)/item:getStackSize()/(1+grade*0.25))
            for index,row in ipairs(job.rows) do
                if (left[index] or 0)>0 and good==row.good and grade==row.quality and math.abs(row.base-base)<1e-6 then
                    amount=math.min(count,left[index])
                    left[index]=left[index]-amount
                    plan.rows[tostring(item.id)]={line=index,count=amount,id=item.id}
                    plan.value=plan.value+amount*row.unit_price
                    break
                end
            end
        end
        if amount==0 or count~=amount then plan.whole=false end
    end
    if next(plan.rows) then return plan end
end

function tender(barter,actor,plan)
    local mint=plan.job.purchase_mint
    if not (plan.at_shop and plan.whole and mint and barter.currency_trade[0]==0 and barter.currency_trade[1]==0) then return end
    local ordinary={}
    for _,coin in ipairs(barter.your_currency) do ordinary[coin.id]=true end
    local held={}
    for _,item in ipairs(trade.inventory(actor)) do held[item.id]=true end
    local payment,value={},0
    for _,choice in ipairs(basket.selected(barter,1)) do
        local coin=choice.item
        if choice.count<=0 or ordinary[coin.id] or not held[coin.id] then return end
        local face,issuer=trade.spendable_coin(barter.merchant,actor,coin,mint)
        if not face or issuer~=mint then return end
        value=value+face*choice.count
        payment[#payment+1]={id=coin.id,n=choice.count,role='pay',original_only=true,face=face}
    end
    if #payment==0 then return end
    if value~=plan.value then return nil,('These goods come to exactly %d in the coins on your bill.'):format(plan.value) end
    return payment
end

local function undo(job,buyer,seller)
    local checkout=job.procurement_checkout
    local stock=trade.reclaim_deposit(checkout.stock,seller,buyer)
    local complete=stock and trade.reclaim_deposit(checkout.cash,buyer,seller)
    if complete then job.procurement_checkout=nil end
    economy.save()
    return complete
end

function recover(actor,site)
    local job=actor and site and economy.active(actor.hist_figure_id,site.id)
    local pending=job and job.procurement_checkout
    local seller=pending and df.unit.find(pending.seller)
    if pending and (not seller or seller.hist_figure_id~=pending.merchant) then
        local figure=df.historical_figure.find(pending.merchant)
        seller=figure and df.unit.find(figure.unit_id)
    end
    if seller and seller.hist_figure_id==pending.merchant and dfhack.units.isAlive(seller)
            and station.close(actor.pos,seller.pos,8) then return undo(job,actor,seller) end
end

-- Both sides remain the original physical objects, including a true split
-- of a selected stack. The recovery journal is scoped to the active bill.
function checkout(plan,payment,buyer,seller)
    local job=plan.job
    if job.procurement_checkout then return nil,'I still need to return the previous goods or coins.' end
    local goods={}
    for _,row in pairs(plan.rows) do
        goods[#goods+1]={id=row.id,n=row.count,role='raw',original_only=true}
    end
    local pending={seller=seller.id,merchant=seller.hist_figure_id,stock={},cash={}}
    job.procurement_checkout=pending
    local ok=pcall(function()
        trade.deposit(buyer,payment,pending.cash)
        trade.deposit(seller,goods,pending.stock)
        trade.deliver_deposit(pending.stock,buyer)
        trade.settle(pending.cash,seller)
    end)
    if not ok then
        if undo(job,buyer,seller) then return nil,'I could not complete the exchange. Your coins are returned.' end
        return nil,'I still need to return the previous goods or coins.'
    end
    job.procurement_checkout=nil
    return pending
end
