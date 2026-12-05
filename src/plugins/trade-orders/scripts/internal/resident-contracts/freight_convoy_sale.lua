-- Account for a native barter only after both inventories corroborate the offer.
--@ module=true
local goods=reqscript('internal/resident-contracts/freight_goods')
local trade=reqscript('internal/resident-contracts/trade')
local coords=reqscript('internal/resident-contracts/map_position')

function coin_unit(npc,item,mint)
    return trade.recognized_coin(npc,item,mint) or dfhack.items.getValue(item)/math.max(item:getStackSize(),1)
end

local function wallet(unit,npc,mint)
    local coins,faces,total={},{},0
    for _,item in ipairs(trade.inventory(unit)) do
        local owner=dfhack.items.getOwner(item)
        if item:getType()==df.item_type.COIN and (not owner or owner.id==unit.id) then
            local face=coin_unit(npc,item,mint)
            local value=face*item:getStackSize()
            local id=tostring(item.id)
            coins[id],faces[id]=value,face
            total=total+value
        end
    end
    return total,coins,faces
end

function capture(barter,buyer,seller,site,evidence,mint)
    local snapshot=goods.capture(barter,buyer,seller,site,false)
    if not snapshot then return end
    snapshot.evidence=evidence
    snapshot.mint=mint
    local cash,_,faces=wallet(seller,seller,mint)
    snapshot.seller_cash,snapshot.seller_faces=cash,faces
    snapshot.buyer_cash=wallet(buyer,seller,mint)
    snapshot.seller_tender=barter.currency_trade[0]
    snapshot.buyer_tender=barter.currency_trade[1]
    snapshot.item_next=df.global.item_next_id
    snapshot.seller_position=coords.absolute(seller.pos)
    snapshot.buyer_position=coords.absolute(buyer.pos)
    return snapshot
end

local function unchanged(before,after)
    for id,row in pairs(before) do
        local current=after[id]
        if not current or row.key~=current.key or row.n~=current.n then return false end
    end
    for id in pairs(after) do if not before[id] then return false end end
    return true
end

-- The native split may transfer the old ID and create a detached remainder.
-- Only reattach a uniquely identified, still-owned remainder at its source.
local function reattach(snapshot,row,source,position,sent)
    local remaining=row.before-sent
    if sent==0 or remaining<=0 then return end
    local source_inventory=goods.inventory_snapshot(source)
    local original=source_inventory[tostring(row.id)]
    if original and original.key==row.key and original.n>=remaining then return end
    local match
    for id=snapshot.item_next,math.min(df.global.item_next_id-1,snapshot.item_next+255) do
        local item=df.item.find(id)
        local owner=item and dfhack.items.getOwner(item)
        if owner and owner.id==source.id and not source_inventory[tostring(id)]
                and item:getStackSize()==remaining and goods.signature(item)==row.key then
            local x,y,z=dfhack.items.getPosition(item)
            if x and coords.same(coords.absolute{x=x,y=y,z=z},position) then
                if match then return end
                match=item
            end
        end
    end
    if match then trade.restock_barter_remainder(match,source) end
end

local function ordered_ids(rows)
    local ids={}
    for id in pairs(rows) do ids[#ids+1]=id end
    table.sort(ids,function(a,b) return tonumber(a)<tonumber(b) end)
    return ids
end

local function add_goods(lines,good,count,grade)
    if count<=0 then return end
    local line=lines[good] or {count=0,levels={0,0,0,0,0}}
    line.count=line.count+count
    if grade and grade>=1 and grade<=5 then line.levels[grade]=line.levels[grade]+count end
    lines[good]=line
end

local function reconcile_shelf(previous,after,shelf,sold,bought)
    local recorded,missing={},{}
    local function allocate(id,kind,wanted,limit,quality)
        local current=after[id]
        local tracked=recorded[id]
        local available=current and current.n-(tracked and tracked.count or 0) or 0
        local count=math.min(wanted,available,limit or wanted)
        if count>0 then
            recorded[id]={good=kind,count=count+(tracked and tracked.count or 0),quality=quality}
        end
        return wanted-count
    end
    for _,id in ipairs(ordered_ids(shelf)) do
        local row=shelf[id]
        local marked=previous[id]
        local count=row.count-(sold[id] or 0)
        if count>0 then
            if not marked then return end
            if after[id] and after[id].key==marked.key then count=allocate(id,row.good,count,nil,row.quality) end
            if count>0 then missing[#missing+1]={key=marked.key,good=row.good,count=count,quality=row.quality} end
        end
    end
    -- Incoming pieces are proven destination gains, even when DF added them
    -- to a stack with unrelated existing units.
    for id,row in pairs(bought) do
        if allocate(id,row.good,row.count,nil,row.quality)>0 then return end
    end
    local ids=ordered_ids(after)
    local reassigned={}
    for _,row in ipairs(missing) do
        for _,id in ipairs(ids) do
            if row.count==0 then break end
            local current,old,new=after[id],previous[id],bought[id]
            if current.key==row.key then
                local gained=current.n-(old and old.key==current.key and old.n or 0)
                    -(new and new.count or 0)-(reassigned[id] or 0)
                if gained>0 then
                    local rest=allocate(id,row.good,row.count,gained,row.quality)
                    reassigned[id]=(reassigned[id] or 0)+row.count-rest
                    row.count=rest
                end
            end
        end
        if row.count>0 then return end
    end
    return recorded
end

local function reconcile_purse(purse,coins,delta)
    local recorded,total,seen={},delta,0
    for id,value in pairs(purse) do
        total=total+value
        local keep=math.min(value,coins[id] or 0)
        if keep>0 then recorded[id]=keep;seen=seen+keep end
    end
    if total<0 then return end
    -- Reconcile old stacks first, then the actual resulting coin stacks. An
    -- item containing untracked coins keeps only its accounted face amount.
    if seen>total then
        local remaining=total
        for _,id in ipairs(ordered_ids(recorded)) do
            local value=math.min(recorded[id],remaining)
            recorded[id]=value>0 and value or nil
            remaining=remaining-value
        end
        return recorded
    end
    for _,id in ipairs(ordered_ids(coins)) do
        if seen==total then break end
        local old=recorded[id] or 0
        local add=math.min(coins[id]-old,total-seen)
        if add>0 then recorded[id]=old+add;seen=seen+add end
    end
    return seen==total and recorded or nil
end

local function resolve_legacy(snapshot,shelf,purse,seller,buyer)
    local owned={}
    for _,unit in ipairs{seller,buyer} do
        owned[unit.id]={}
        for _,item in ipairs(trade.inventory(unit)) do
            local owner=dfhack.items.getOwner(item)
            if owner and owner.id==unit.id then owned[unit.id][item.id]=item:getStackSize() end
        end
    end
    local delta,next_shelf,outgoing,incoming={},{},{},{}
    for id,row in pairs(shelf) do next_shelf[id]=row end
    local all,none=true,true
    for _,row in ipairs(snapshot.rows or {}) do
        local source,target=row.seller and seller or buyer,row.seller and buyer or seller
        all=all and owned[target.id][row.id]==row.count
        none=none and owned[source.id][row.id]==row.count
        local id=tostring(row.id)
        if row.good then
            local item=df.item.find(row.id)
            local grade=item and item:getQuality() or 0
            if row.seller or grade<=5 then
                delta[row.good]=(delta[row.good] or 0)+(row.seller and -row.count or row.count)
                add_goods(row.seller and outgoing or incoming,row.good,row.count,grade)
                next_shelf[id]=not row.seller and {good=row.good,count=row.count,quality=grade} or nil
            end
        end
    end
    local now,coins=wallet(seller,seller,snapshot.mint)
    local cash=now-(snapshot.cash or now)
    if none and cash==0 then return 'unchanged' end
    local next_purse=reconcile_purse(purse,coins,cash)
    if not all or not next_purse then return 'pending' end
    return 'matched',{delta=delta,cash=cash,shelf=next_shelf,purse=next_purse,
        outgoing=outgoing,incoming=incoming}
end

function resolve(snapshot,shelf,purse,seller,buyer)
    if not snapshot or (snapshot.seller or snapshot.merchant)~=seller.id or snapshot.buyer~=buyer.id then
        return 'pending'
    end
    if not snapshot.prior_seller then return resolve_legacy(snapshot,shelf,purse,seller,buyer) end
    if snapshot.seller_cash==nil or snapshot.buyer_cash==nil or not snapshot.seller_faces then return 'pending' end
    local now_seller,now_buyer=goods.inventory_snapshot(seller),goods.inventory_snapshot(buyer)
    if unchanged(snapshot.prior_seller,now_seller) and unchanged(snapshot.prior_buyer,now_buyer) then
        return 'unchanged'
    end
    local used={[0]={},[1]={}}
    local coin_pieces={[0]=0,[1]=0}
    local sold,bought,delta={},{},{}
    local outgoing_goods,incoming_goods={},{}
    local sold_coins,bought_coins,previous_coins={},{},{}
    local tracked_cash=0
    for id,value in pairs(purse) do
        local face=snapshot.seller_faces[id]
        if not face or face<=0 or value%face~=0 then return 'pending' end
        previous_coins[id]={good=face,count=value//face}
        tracked_cash=tracked_cash+value
    end
    local unconfirmed,moved=0,0
    for _,row in ipairs(snapshot.rows) do
        local outgoing=row.side==0
        local source,destination=outgoing and seller or buyer,outgoing and buyer or seller
        local before=outgoing and snapshot.prior_buyer or snapshot.prior_seller
        local position=outgoing and snapshot.seller_position or snapshot.buyer_position
        local pieces=goods.changed_hands(row,source,destination,before,used[row.side])
        local count=0
        for _,piece in ipairs(pieces) do
            count=count+piece.n
            if not outgoing and row.coin then
                local id=tostring(piece.item.id)
                local prior=bought_coins[id]
                bought_coins[id]={good=coin_unit(seller,piece.item,snapshot.mint),count=(prior and prior.count or 0)+piece.n}
            elseif not outgoing and row.good and goods.can_supply(row.good) and piece.item:getQuality()<=5 then
                local id=tostring(piece.item.id)
                local prior=bought[id]
                local grade=piece.item:getQuality()
                bought[id]={good=row.good,count=(prior and prior.count or 0)+piece.n,quality=grade}
                delta[row.good]=(delta[row.good] or 0)+piece.n
                add_goods(incoming_goods,row.good,piece.n,grade)
            end
        end
        if not row.currency and count~=row.count then unconfirmed=unconfirmed+1 end
        if count>0 then
            if row.coin then coin_pieces[row.side]=coin_pieces[row.side]+count end
            reattach(snapshot,row,source,position,count)
            moved=moved+count
            local id=tostring(row.id)
            local old=outgoing and shelf[id]
            if old then
                sold[id]=math.min(old.count,count)
                delta[old.good]=(delta[old.good] or 0)-sold[id]
                add_goods(outgoing_goods,old.good,sold[id],old.quality or pieces[1].item:getQuality())
            end
            local prior_coin=outgoing and previous_coins[id]
            if prior_coin then sold_coins[id]=math.min(prior_coin.count,count) end
        end
    end
    local after_seller=wallet(seller,seller,snapshot.mint)
    local cash=after_seller-snapshot.seller_cash
    local after_buyer=wallet(buyer,seller,snapshot.mint)
    if unconfirmed>0 or cash~=(snapshot.buyer_cash-after_buyer)
            or (snapshot.seller_tender or 0)>0 and coin_pieces[0]==0
            or (snapshot.buyer_tender or 0)>0 and coin_pieces[1]==0 or moved==0 and cash==0 then return 'pending' end
    now_seller=goods.inventory_snapshot(seller)
    local shelf_after=reconcile_shelf(snapshot.prior_seller,now_seller,shelf,sold,bought)
    local coin_lots=reconcile_shelf(snapshot.prior_seller,now_seller,previous_coins,sold_coins,bought_coins)
    if not shelf_after or not coin_lots then return 'pending' end
    local purse_after,total={},0
    for id,row in pairs(coin_lots) do
        purse_after[id]=row.good*row.count
        total=total+purse_after[id]
    end
    if total~=tracked_cash+cash then return 'pending' end
    return 'matched',{delta=delta,cash=cash,shelf=shelf_after,purse=purse_after,
        outgoing=outgoing_goods,incoming=incoming_goods}
end
