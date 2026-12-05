--@ module=true
local inventory=reqscript('internal/resident-contracts/world_items').inventory

function selected(barter,side)
    local selected,rows={},{}
    for i,item in ipairs(barter.good[side]) do
        if barter.goodflag[side][i].selected then selected[item.id]=true end
    end
    for i,item in ipairs(barter.good[side]) do
        if selected[item.id] then
            local parent=dfhack.items.getContainer(item)
            while parent and not selected[parent.id] do parent=dfhack.items.getContainer(parent) end
            if not parent then
                local count=item:getStackSize()
                local asked=barter.good_amount[side][i]
                rows[#rows+1]={item=item,count=asked and asked>0 and math.min(asked,count) or count}
            end
        end
    end
    return rows
end

local function signature(item)
    return table.concat({item:getType(),item:getSubtype(),item:getActualMaterial(),item:getActualMaterialIndex(),
        item:getQuality(),item:getWear(),item:getMaker(),item:getMakerRace(),
        item:getType()==df.item_type.COIN and item.coin_batch or -1},'/')
end

local function held_by(item)
    local root=item
    while root do
        local holder=dfhack.items.getHolderUnit(root)
        if holder then return holder.id end
        root=dfhack.items.getContainer(root)
    end
end

local function owner_id(item)
    local owner=dfhack.items.getOwner(item)
    return owner and owner.id
end

function capture(barter,actor)
    local merchant=barter.merchant
    if not barter.your_trader or barter.your_trader.id~=actor.id then return end
    local rows={}
    for _,row in ipairs(selected(barter,0)) do
        local item=row.item
        if owner_id(item)~=actor.id then
            rows[#rows+1]={id=item.id,key=signature(item),before=item:getStackSize(),count=row.count,
                holder=held_by(item)}
        end
    end
    if #rows==0 then return end
    local before={}
    for _,item in ipairs(inventory(actor)) do
        before[item.id]={key=signature(item),count=item:getStackSize()}
    end
    local p=actor.pos
    local s=merchant and merchant.pos or p
    return {actor=actor.id,pos={x=p.x,y=p.y,z=p.z},seller_pos={x=s.x,y=s.y,z=s.z},rows=rows,before=before,
        next_id=df.global.item_next_id}
end

local function mark_detached(item)
    local f=item.flags
    if f.on_ground or f.in_building or f.removed or f.garbage_collect or f.in_job or
            item.world_data_id~=-1 or #item.specific_refs>0 then return end
    for _,ref in ipairs(item.general_refs) do
        if ref:getType()~=df.general_ref_type.UNIT_ITEMOWNER then return end
    end
    f.in_inventory=false
    f.removed=true
end

-- Move a whole object or a genuine split of it. On a failed partial move,
-- restore the original size only after removing the split successfully.
function move(item,count,destination,restore)
    if item.world_data_id~=-1 then return end
    local size=item:getStackSize()
    if count==size then
        if destination(item) then return item end
        if restore then restore(item) end
        return
    end
    if count<1 or count>size or #dfhack.items.getContainedItems(item)>0 then return end
    local piece=item:splitStack(count,true)
    if not piece then return end
    local owner=dfhack.items.getOwner(item)
    piece:categorize(true)
    mark_detached(piece)
    if owner then dfhack.items.setOwner(piece,owner) end
    if destination(piece) then return piece end
    if dfhack.items.remove(piece) then
        dfhack.items.setOwner(piece,nil)
        item:setStackSize(size)
    elseif restore then
        restore(piece)
    end
end

local function acquired(snapshot,actor)
    local items,used={},{}
    for _,item in ipairs(inventory(actor)) do
        if not (item.flags.removed or item.flags.garbage_collect) then
            local owner=owner_id(item)
            if not owner or owner==actor.id then items[item.id]=item end
        end
    end
    local function near(item,p)
        return item.pos.z==p.z and math.abs(item.pos.x-p.x)<=1 and math.abs(item.pos.y-p.y)<=1
    end
    local function received_on_ground(item)
        return item and item.flags.on_ground and not (item.flags.removed or item.flags.garbage_collect)
            and owner_id(item)==actor.id and (near(item,snapshot.seller_pos) or near(item,snapshot.pos))
    end
    for id=snapshot.next_id,df.global.item_next_id-1 do
        local item=not items[id] and df.item.find(id)
        if received_on_ground(item) then items[id]=item end
    end
    local receipts={}
    for _,row in ipairs(snapshot.rows) do
        local original=df.item.find(row.id)
        if received_on_ground(original) then items[row.id]=original end
        local still_with_seller=original and not (original.flags.removed or original.flags.garbage_collect)
            and not items[row.id] and held_by(original)==row.holder
        local count=math.min(row.count,math.max(0,row.before-(still_with_seller and original:getStackSize() or 0)))
        local function match(item)
            if count<=0 or signature(item)~=row.key then return end
            local prior=snapshot.before[item.id]
            local added=item:getStackSize()-(prior and prior.key==row.key and prior.count or 0)-(used[item.id] or 0)
            local received=math.min(count,added)
            if received>0 then
                used[item.id]=(used[item.id] or 0)+received
                count=count-received
                receipts[item.id]=(receipts[item.id] or 0)+received
            end
        end
        if items[row.id] then match(items[row.id]) end
        -- A new partial stack can carry a fresh ID, or DF can append to a
        -- stack already carried. Restrict inference to these two cases.
        for id=snapshot.next_id,df.global.item_next_id-1 do
            if items[id] and id~=row.id then match(items[id]) end
        end
        for id,item in pairs(items) do
            if snapshot.before[id] and id~=row.id then match(item) end
        end
    end
    return receipts,items
end

function observe_ground_transfer(actor)
    reqscript('resident-contracts').visit_hooks('ground_transfer',function(handler) handler(actor) end)
end

local function restore_location(item,actor)
    if item.flags.on_ground then
        local p={x=item.pos.x,y=item.pos.y,z=item.pos.z}
        return function(piece) return dfhack.items.moveToGround(piece,p) end
    end
    local parent=dfhack.items.getContainer(item)
    if parent then return function(piece) return dfhack.items.moveToContainer(piece,parent) end end
    for _,entry in ipairs(actor.inventory) do
        if entry.item==item then
            local mode,part=entry.mode,entry.body_part_id
            return function(piece) return dfhack.items.moveToInventory(piece,actor,mode,part) end
        end
    end
end

function place(snapshot,actor)
    local p=actor.pos
    if snapshot.actor~=actor.id or p.x~=snapshot.pos.x or p.y~=snapshot.pos.y or p.z~=snapshot.pos.z
            or not dfhack.maps.getTileBlock(p) then return end
    local receipts,items=acquired(snapshot,actor)
    if not next(receipts) then return 0,0 end
    observe_ground_transfer(actor)
    local placed,failed,changed=0,0,false
    for id,count in pairs(receipts) do
        local item=items[id]
        if item.flags.on_ground and item.pos.x==p.x and item.pos.y==p.y and item.pos.z==p.z then
            placed=placed+count
        elseif move(item,count,function(piece) return dfhack.items.moveToGround(piece,p) end,restore_location(item,actor)) then
            placed,changed=placed+count,true
        else
            failed=failed+count
        end
    end
    if changed then observe_ground_transfer(actor) end
    return placed,failed
end
