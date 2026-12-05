--@ module=true
local cat = reqscript('internal/resident-contracts/catalog')
local I = df.item_type
local skills = {
    WOOD='CARPENTRY', BOULDER='MASONRY', BAR='METALCRAFT', WEAPON='FORGE_WEAPON',
    SHIELD='FORGE_ARMOR', ARMOR='FORGE_ARMOR', HELM='FORGE_ARMOR', GLOVES='FORGE_ARMOR',
    SHOES='FORGE_ARMOR', PANTS='FORGE_ARMOR', CLOTH='WEAVING', SKIN_TANNED='TANNER',
    ROUGH='CUTGEM', SMALLGEM='CUTGEM', AMULET='METALCRAFT', RING='METALCRAFT',
    BRACELET='METALCRAFT', CROWN='METALCRAFT', SCEPTER='METALCRAFT', EARRING='METALCRAFT',
    FIGURINE='METALCRAFT', GOBLET='METALCRAFT', TOY='METALCRAFT',
}
local thresholds = {0,10,25,50,100,200,500,1000,1500,2000,2500,3000,4000,5000,10000}

local function specialty(unit,it)
    local m = dfhack.matinfo.decode(it)
    local flags=m and m.material.flags
    local typ=it:getType()
    local kind = flags and (flags.WOOD and 'wood' or flags.BONE and 'bone' or
        flags.LEATHER and 'leather' or flags.IS_GEM and 'gem' or
        flags.IS_METAL and 'metal' or flags.IS_STONE and 'stone')
    if kind then
        local known=cat.appraisal_expertise(unit,kind,typ)
        if known then return known end
    end
    local sk=skills[I[typ]]
    if kind=='wood' then
        return math.max(cat.skill(unit,df.job_skill.CARPENTRY),cat.skill(unit,df.job_skill.WOODCRAFT))
    elseif kind=='bone' then sk='BONECARVE'
    elseif kind=='leather' and typ~=I.SKIN_TANNED then sk='LEATHERWORK'
    elseif kind=='stone' then sk=typ==I.BOULDER and 'CUT_STONE' or 'STONECRAFT'
    elseif kind=='gem' then sk='CUTGEM'
    elseif kind=='metal' and not sk then sk='FORGE_FURNITURE' end
    return cat.skill(unit,df.job_skill[sk or 'NONE'])
end

function estimate(value, rating)
    local threshold = thresholds[math.max(0,rating)+1] or math.huge
    if value < threshold then return value, false end
    local base = threshold+50
    local step = value<=base and 10 or (value<=base*3 and 100 or 1000)
    if value>base*30 then return math.ceil(base*30/1000)*1000, true end
    return math.max(step, (value+step//2)//step*step), true
end

local function denomination(civ, mt, mi)
    if mt~=0 or not civ or not civ.entity_raw then return 0 end
    local values = civ.entity_raw.currency_value
    return mi>=0 and mi<#values and math.max(0,values[mi]) or 0
end

local function coin_value(unit,it,civ)
    if it:getType()~=I.COIN then return 0 end
    return denomination(civ or df.historical_entity.find(unit.civ_id),it:getActualMaterial(),it:getActualMaterialIndex())
end

function appraisal(unit,it)
    local face = coin_value(unit,it)
    if face>0 then return face*it:getStackSize(), false end
    local rating = math.max(cat.skill(unit,df.job_skill.APPRAISAL),specialty(unit,it))
    return estimate(dfhack.items.getValue(it),rating)
end

function payment_credit(unit,it,remaining)
    local face = coin_value(unit,it)
    if face>0 then
        local count = math.min(it:getStackSize(), math.ceil(math.max(0,remaining)/face))
        return count*face, count
    end
    return appraisal(unit,it), it:getStackSize()
end

function recognized_coin(unit,item,civ_id)
    local civ=civ_id and df.historical_entity.find(civ_id)
    if civ_id and not civ then return end
    local face=coin_value(unit,item,civ)
    if face<=0 then return end
    local batches=df.global.world.coin_batches.all
    local mint=item.coin_batch or -1
    local batch=mint>=0 and mint<#batches and batches[mint]
    if batch and batch.entity>=0 and batch.mat_type==item:getActualMaterial()
            and batch.mat_index==item:getActualMaterialIndex() then return face,batch.entity end
end

function spendable_coin(merchant,customer,item,civ_id)
    local face,mint=recognized_coin(merchant,item,civ_id)
    local flags=item.flags
    if face and saleable(item,customer) and
            not (flags.hidden or flags.forbid or flags.trader or flags.garbage_collect) then return face,mint end
end

-- The native currency offer can draw only from the balances in its own list.
function exact_coin_payment(merchant,customer,amount,civ_id,balances,available)
    if amount==0 then return {} end
    local plan={[0]=false}
    for _,item in ipairs(available or inventory(customer)) do
        local limit=balances and (balances[item.id] or 0) or item:getStackSize()
        local face=limit>0 and spendable_coin(merchant,customer,item,civ_id)
        if face then
            local left=math.min(item:getStackSize(),limit,amount//face)
            local piece=1
            while left>0 do
                local n=math.min(left,piece)
                local value=n*face
                for total=amount,value,-1 do
                    if plan[total]==nil and plan[total-value]~=nil then
                        plan[total]={prev=plan[total-value],item=item.id,n=n}
                    end
                end
                left=left-n
                piece=piece*2
            end
        end
        if plan[amount] then break end
    end
    if not plan[amount] then return end
    local result,seen={},{}
    local entry=plan[amount]
    while entry do
        local row=seen[entry.item]
        if not row then
            row={id=entry.item,n=0,role='pay',original_only=true}
            seen[entry.item]=row
            result[#result+1]=row
        end
        row.n=row.n+entry.n
        entry=entry.prev
    end
    return result
end

inventory=reqscript('internal/resident-contracts/world_items').inventory

-- Ordinary goods have a reproducible receipt if map unloading discards a
-- detached local item. Decorated, magical and historical items stay with the player.
local goods = {WOOD=true,BAR=true,BOULDER=true,BLOCKS=true,COIN=true,SHIELD=true,
    GOBLET=true,AMULET=true,BRACELET=true,RING=true,CROWN=true,FIGURINE=true,
    SCEPTER=true,EARRING=true,WEAPON=true,ARMOR=true,HELM=true,TOY=true,SMALLGEM=true,
    CHAIR=true,TABLE=true,BED=true,BOX=true,DOOR=true,BUCKET=true,ROUGH=true,SKIN_TANNED=true}

local function transferable(it,unit)
    local owner = dfhack.items.getOwner(it)
    return not (it.flags.artifact or it.flags.in_job or it.flags.removed or
        it.flags.artifact_mood or it:getMagic() or (owner and owner.id~=unit.id))
        and #dfhack.items.getContainedItems(it)==0 and #it.specific_refs==0 and it.world_data_id<0
end

function transferable_original(item,owner)
    return transferable(item,owner) and not (item.flags.artifact_mood or item.flags.garbage_collect
        or item.flags.construction or item.flags.hidden or item.flags.forbid or item.flags.trader)
end

function saleable(it,unit)
    return goods[I[it:getType()]] and not it:isImproved() and transferable(it,unit)
end

function quote(r,raw)
    local mt,mi = cat.output_material(r,raw)
    local m = assert(dfhack.matinfo.decode(mt,mi),'The supplied material is invalid.')
    local material = math.max(1,m.material.material_value)
    local work = math.max(2, math.ceil(dfhack.items.getItemBaseValue(r.type,r.sub,mt,mi)*r.count/5))
    return {mt=mt,mi=mi,work=work,material=material,credit=raw and material or 0,
        due=work+(raw and 0 or material)}
end

function commission_quote(r,raw,quality,premium,materials)
    local mt,mi
    if materials then mt,mi=materials.mt,materials.mi
    else mt,mi=cat.output_material(r,raw) end
    local base=dfhack.items.getItemBaseValue(r.type,r.sub,mt,mi)
    -- The game has the final say on the physical goods. This fixed minimum
    -- reflects the material, expected workmanship and the artisan's terms.
    local quality_scale={1000,1100,1200,1333,1500,2000}
    local quality_bonus={0,3,6,10,15,30}
    local value=base*quality_scale[quality+1]//1000+quality_bonus[quality+1]
    local price=math.max(1,(value*(100+premium)+50)//100)
    local credit=0
    if r.smithy and raw and materials then
        for _,part in ipairs(materials.parts) do
            if part.customer and part.id==raw.id then
                local unit_value=dfhack.items.getItemBaseValue(raw:getType(),raw:getSubtype(),
                    raw:getActualMaterial(),raw:getActualMaterialIndex())
                credit=credit+unit_value*part.n
            end
        end
    end
    -- Native barter quotes a minimum per finished item.
    local count=r.batch_output or r.count or 1
    credit=math.min(credit,(price-1)*count)
    return {price=price-credit//count,quality=quality,mt=mt,mi=mi,material_credit=credit//count*count}
end

local function quantity(item,amount)
    local size=item:getStackSize()
    -- DF's Mark all selects entire stacks and leaves their amounts at zero.
    return amount and amount>0 and math.min(size,amount) or size
end

local function split_signature(item,remaining)
    return table.concat({item:getType(),item:getSubtype(),item:getActualMaterial(),item:getActualMaterialIndex(),
        item:getMaker(),item:getQuality(),item:getWear(),remaining},'/')
end

-- A commission price belongs to its own item IDs. An adventurer can combine
-- a commissioned item with ordinary goods in one offer, but the same
-- payment is only credited once against the whole basket.
function commission_offer(b,orders,adv)
    if not b.open or not b.personal or b.demand_only or not b.merchant
            or not b.your_trader or b.your_trader.id~=adv.id then return end
    local seller,buyer=0,1
    local lots={}
    for _,o in ipairs(orders) do
        if o.system==2 and o.state=='stocked' and o.owner==adv.hist_figure_id
                and o.worker==b.merchant.hist_figure_id and type(o.price)=='number' then
            for _,id in ipairs(o.item_ids or {}) do lots[id]=o end
        end
    end
    if not next(lots) then return end
    local has_order=false
    local partial,signatures={},{}
    local function basket(side)
        local value=math.max(0,b.currency_trade[side])
        for i,item in ipairs(b.good[side]) do
            if b.goodflag[side][i].selected then
                local n=quantity(item,b.good_amount[side][i])
                local order=side==seller and lots[item.id]
                if order then
                    has_order=true
                    value=value+order.price*n
                else
                    value=value+dfhack.items.getValue(item)*n//math.max(1,item:getStackSize())
                end
                if side==seller and n<item:getStackSize() then
                    local expected=split_signature(item,item:getStackSize()-n)
                    signatures[expected]=(signatures[expected] or 0)+1
                    if order then partial[#partial+1]={order=order,id=item.id,bought=n,expected=expected} end
                end
            end
        end
        return value
    end
    local due=basket(seller)
    if not has_order then return end
    local offered=basket(buyer)
    for _,split in ipairs(partial) do
        if signatures[split.expected]>1 then
            return due,offered,nil,'Please buy the matching stacks in separate trades.'
        end
    end
    return due,offered,partial
end

local split_orders={}
function pending_split(order) return split_orders[order] end

local function restock_remainder(item,npc)
    if item.flags.in_inventory then
        for _,held in ipairs(inventory(npc)) do if held.id==item.id then return true end end
        return false
    end
    if item.flags.in_job or item.flags.in_building or item.flags.garbage_collect
            or #item.specific_refs~=0 or item.world_data_id~=-1 or #item.general_refs~=1
            or not df.general_ref_unit_itemownerst:is_instance(item.general_refs[0]) then return false end
    -- DF's split remainder has no physical holder. DFHack's move helper
    -- accepts that detached state when the removed bit is set temporarily.
    item.flags.removed=not item.flags.on_ground
    local ok,moved=pcall(dfhack.items.moveToInventory,item,npc,df.inv_item_role_type.Hauled,-1)
    if not ok or not moved then item.flags.removed=false;return false end
    return true
end

restock_barter_remainder=restock_remainder

-- In DF 53.17 a partial personal barter can give the original ID to the
-- buyer and leave the newly made remainder owned by the seller but detached.
-- Follow that split only when the engine gives us one exact new match.
function watch_commission_split(partial,merchant,adv,on_change)
    if #partial==0 then return end
    local next_id=df.global.item_next_id
    local merchant_id,adv_id=merchant.id,adv.id
    local merchant_x,merchant_y,merchant_z=merchant.pos.x,merchant.pos.y,merchant.pos.z
    for _,s in ipairs(partial) do split_orders[s.order]=true end
    local function confirm(remaining_frames)
        local changed,waiting=false,false
        if dfhack.isMapLoaded() then
            local npc=df.unit.find(merchant_id)
            for _,s in ipairs(partial) do
                local original=df.item.find(s.id)
                local buyer=original and dfhack.items.getOwner(original)
                if not s.done and npc and buyer and buyer.id==adv_id and original:getStackSize()==s.bought then
                    local remainder,count
                    for id=next_id,df.global.item_next_id-1 do
                        local candidate=df.item.find(id)
                        local owner=candidate and dfhack.items.getOwner(candidate)
                        if owner and owner.id==merchant_id and not candidate.flags.removed
                                and split_signature(candidate,candidate:getStackSize())==s.expected then
                            local x,y,z=dfhack.items.getPosition(candidate)
                            if x==merchant_x and y==merchant_y and z==merchant_z then
                                remainder,count=candidate,(count or 0)+1
                            end
                        end
                    end
                    if count==1 and restock_remainder(remainder,npc) then
                        for index,id in ipairs(s.order.item_ids) do
                            if id==s.id then s.order.item_ids[index]=remainder.id; break end
                        end
                        s.done,changed=true,true
                    elseif remaining_frames==1 then
                        -- Keep an uncertain remainder visible in the journal.
                        s.order.split_unresolved=true
                        s.order.reason='Part of the order was traded. The remaining stock needs to be located.'
                        s.done,changed=true,true
                    end
                end
                if not s.done then waiting=true end
            end
        end
        if changed then on_change() end
        if waiting and remaining_frames>1 then
            dfhack.timeout(1,'frames',function() confirm(remaining_frames-1) end)
        else
            for _,s in ipairs(partial) do split_orders[s.order]=nil end
        end
    end
    dfhack.timeout(1,'frames',function() confirm(12) end)
end

local function receipt(it,n,role)
    local owner = dfhack.items.getOwner(it)
    local r = {id=it.id,amount=n,role=role,type=it:getType(),sub=it:getSubtype(),
        mt=it:getActualMaterial(),mi=it:getActualMaterialIndex(),quality=it:getQuality(),
        wear=it:getWear(),age=it.age,
        maker=it:getMaker(),race=it:getMakerRace(),owner=owner and owner.id,
        hidden=it.flags.hidden,forbid=it.flags.forbid}
    if it:getType()==I.COIN then r.batch=it.coin_batch end
    if it:getType()==I.WEAPON then r.sharpness=it.sharpness end
    if it:getType()==I.BAR or I.POWDER_MISC and it:getType()==I.POWDER_MISC then r.dimension=it.dimension end
    if it:getType()==I.SMALLGEM then r.shape=it.shape end
    if df.item_actual:is_instance(it) then
        r.wear_timer=it.wear_timer
        r.original_only=it.history_info~=nil or (it.contaminants and #it.contaminants>0)
            or (it:getType()==I.SKIN_TANNED and it.dye_material>=0)
    end
    return r
end

function give(it,unit)
    if not dfhack.items.moveToInventory(it,unit,df.inv_item_role_type.Hauled,-1) then
        assert(dfhack.items.moveToGround(it,unit.pos),'Item delivery failed.')
    end
end

local function set_owner(it,owner)
    if dfhack.items.getOwner(it) ~= owner then
        assert(dfhack.items.setOwner(it,owner),'Could not transfer ownership of the item.')
    end
end

local function recover_outputs(items)
    for _,it in ipairs(items) do
        dfhack.items.setOwner(it,nil)
        assert(dfhack.items.remove(it),'Could not recover the finished item.')
    end
end

-- Generic reaction-product creation has no input list and is unsuitable for a
-- prepared meal. Fill DF's native meal and every ingredient before registering
-- the item: stock categorization and valuation can inspect ingredient zero.
local function make_meal(r,maker)
    local def=assert(dfhack.items.getSubtypeDef(df.item_type.FOOD,r.sub),'Unknown meal recipe.')
    assert(#r.ingredients==def.level,'The meal needs its full ingredient list.')
    local meal=df.item_foodst:new()
    local ok,err=pcall(function()
        meal:setSubtype(r.sub)
        for _,part in ipairs(r.ingredients) do
            meal.ingredients:insert('#',{new=true,mixtype=df.food_ingredient_type.MINCED,
                item_type=part.type,item_subtype=part.sub,mat_type=part.mt,mat_index=part.mi,
                maker=maker or -1,quality=r.quality or 0,skill_level=r.craft_skill or 0,masterpiece_event=-1})
        end
    end)
    if not ok then meal:delete(); error(err) end
    meal.id=df.global.item_next_id
    df.global.item_next_id=meal.id+1
    meal.flags.removed=true
    df.global.world.items.all:insert('#',meal)
    return {meal}
end

-- Record every item returned by a native production call before processing its
-- first item. A failure in the middle of a pair or batch rolls back all outputs.
function produce(unit,r,maker,owner)
    local made = {}
    if not r.unowned then owner=owner or unit end
    local ok,err = pcall(function()
        for _=1,r.count do
            local batch = r.ingredients and make_meal(r,maker) or dfhack.items.createItem(unit,r.type,r.sub,r.mt,r.mi)
            assert(batch and #batch>0,'Could not make the item.')
            for _,it in ipairs(batch) do made[#made+1]=it end
            for _,it in ipairs(batch) do
                if r.ingredients then it:categorize(true) end
                it:setQuality(r.quality or 0)
                if maker~=nil then it:setMaker(maker) end
                if r.batch~=nil then it.coin_batch=r.batch end
                if r.stack then it:setStackSize(r.stack) end
                if r.age then it.age=r.age end
                if r.wear then it:setWear(r.wear) end
                if r.wear_timer then it.wear_timer=r.wear_timer end
                if r.race then it:setMakerRace(r.race) end
                if r.sharpness then it.sharpness=r.sharpness end
                if r.dimension then it.dimension=r.dimension end
                if r.shape then it.shape=r.shape end
                if r.hidden~=nil then it.flags.hidden=r.hidden end
                if r.forbid~=nil then it.flags.forbid=r.forbid end
                if r.engraving then
                    it.engraving_type=r.engraving
                    it.description=dfhack.utf2df(r.inscription)
                end
                if r.image and it.image.id<0 then dfhack.items.getReadableDescription(it) end
                set_owner(it,owner)
                if r.system==2 then
                    -- Personal barter reads the NPC's actual inventory. Falling
                    -- back to the floor would give the customer free merchandise.
                    assert(dfhack.items.moveToInventory(it,unit,df.inv_item_role_type.Hauled,-1),
                        'The artisan could not carry the finished goods.')
                else give(it,unit) end
            end
        end
    end)
    if not ok then
        recover_outputs(made)
        error(err)
    end
    return made
end

-- The engine can return a freshly split object with no holder or ground
-- location. DFHack's item moves need a location or the detached marker.
local function mark_detached_split(it)
    local flags=it.flags
    if flags.on_ground or flags.in_building or flags.removed or flags.garbage_collect or flags.in_job or
            it.world_data_id~=-1 or #it.specific_refs>0 or not it.general_refs then return end
    for _,ref in ipairs(it.general_refs) do
        if ref:getType()~=df.general_ref_type.UNIT_ITEMOWNER then return end
    end
    flags.in_inventory=false
    flags.removed=true
end

local function split_matches(it,r,count)
    return it and it:getStackSize()==count and it:getType()==r.type and it:getSubtype()==r.sub and
        it:getActualMaterial()==r.mt and it:getActualMaterialIndex()==r.mi and
        (not r.batch or it.coin_batch==r.batch) and (not r.dimension or it.dimension==r.dimension)
end

local function undo_split(unit,r)
    local it,source=df.item.find(r.id),df.item.find(r.split_from)
    if not split_matches(it,r,r.amount) or it.flags.garbage_collect or it.flags.in_job or
            not split_matches(source,r,r.split_size-r.amount) or not transferable(source,unit) then return false end
    for _,held in ipairs(inventory(unit)) do
        if held==source then
            mark_detached_split(it)
            if not dfhack.items.remove(it) then return false end
            source:setStackSize(r.split_size)
            set_owner(it,nil)
            return true
        end
    end
    return false
end

local function restore(unit,r,payment,inventory_only)
    local it = df.item.find(r.id)
    -- The booking check only permits unowned items or the adventurer's own.
    -- Reuse the current unit for refunds even if travel changed its local ID.
    local owner = (payment or r.owner~=nil) and unit or nil
    local function restore_container(material)
        if not r.container then return end
        for _,container in ipairs(inventory(unit)) do
            if container.id==r.container and not container.flags.removed then
                local holder=dfhack.items.getOwner(container)
                if not holder or holder.id==unit.id then dfhack.items.moveToContainer(material,container) end
                return
            end
        end
    end
    if r.deposit_failed and r.split_from then
        if undo_split(unit,r) then r.released=true;return end
        if not r.sealed then
            assert(it,'The original item has changed.')
            for _,held in ipairs(inventory(unit)) do
                if held==it and split_matches(it,r,r.amount) then r.released=true;return end
            end
            mark_detached_split(it)
        end
    end
    if not r.partial and it then
        -- If a different subsystem released or moved the object, do not mint a
        -- second copy. The player can retry once the original is available.
        assert(it.flags.removed and not it.flags.garbage_collect and it:getType()==r.type,'The original item has changed.')
        if r.original_only then
            assert(it:getSubtype()==r.sub and it:getActualMaterial()==r.mt and it:getActualMaterialIndex()==r.mi and
                it:getStackSize()==r.amount and it:getMaker()==r.maker and it:getQuality()==r.quality and
                it:getWear()==r.wear and (r.type~=I.COIN or it.coin_batch==r.batch),'The original item has changed.')
        end
        set_owner(it,owner)
        if inventory_only then
            assert(dfhack.items.moveToInventory(it,unit,df.inv_item_role_type.Hauled,-1),'Could not deliver the original to its owner.')
        else give(it,unit) end
        it.flags.hidden,it.flags.forbid=r.hidden,r.forbid
        restore_container(it)
    else
        local reconstructible=goods[I[r.type]] or r.container and I.POWDER_MISC and r.type==I.POWDER_MISC
        assert(reconstructible and not r.original_only,'Return to the deposit site to recover the original item.')
        local spec = {type=r.type,sub=r.sub,mt=r.mt,mi=r.mi,count=1,batch=r.batch,
            stack=r.amount,quality=r.quality,race=r.race,wear=r.wear,age=r.age,
            wear_timer=r.wear_timer,sharpness=r.sharpness,dimension=r.dimension,
            shape=r.shape,unowned=not owner,
            forbid=r.forbid,hidden=r.hidden}
        for _,material in ipairs(produce(unit,spec,r.maker,owner)) do restore_container(material) end
    end
    r.released=true
end

function release(unit,rows)
    for _,r in ipairs(rows) do
        if not r.released then restore(unit,r,false) end
    end
end

function rollback_deposit(unit,rows,first)
    local complete=true
    for index=#rows,first or 1,-1 do
        local r=rows[index]
        if not r.released then
            r.deposit_failed=true
            if not pcall(restore,unit,r,false) then complete=false end
        end
    end
    return complete
end

-- held belongs to the order before the first mutation so interrupted rollback
-- can be continued through the journal. Validate every input before sealing any.
function deposit(unit,parts,held)
    local available,receipts = {},{}
    for _,it in ipairs(inventory(unit)) do available[it.id]=it end
    for _,part in ipairs(parts) do
        local it=available[part.id]
        assert(it and math.type(part.n)=='integer' and part.n>=1 and it:getStackSize()>=part.n,'The trade items have changed.')
        assert(transferable(it,unit) and (part.role=='raw' or saleable(it,unit)),'This item cannot be handed over.')
        local container=(part.container or it.flags.in_inventory) and dfhack.items.getContainer(it)
        if part.container then assert(container and container.id==part.container,'The supplied material has changed.') end
        available[it.id]=nil
        local entry=receipt(it,part.n,part.role)
        if part.original_only then entry.original_only=true end
        entry.container=container and container.id or nil
        receipts[#receipts+1]=entry
    end
    local first=#held+1
    local ok,err=pcall(function()
        for _,r in ipairs(receipts) do
            local it=df.item.find(r.id)
            local size=it:getStackSize()
            if r.amount<size then
                local split=assert(it:splitStack(r.amount,true),'Could not split this stack.')
                r.split_from,r.split_size,r.id=it.id,size,split.id
                held[#held+1]=r
                split:categorize(true)
                mark_detached_split(split)
                it=split
            end
            assert(dfhack.items.remove(it,true),'This item cannot be handed over.')
            r.sealed=true
            if not r.split_from then held[#held+1]=r end
        end
    end)
    if not ok then
        rollback_deposit(unit,held,first)
        error(err,0)
    end
end

function settle(rows,npc)
    for _,r in ipairs(rows) do
        if not r.released then
            if r.role=='pay' then
                restore(npc,r,true)
            else
                local it=not r.partial and df.item.find(r.id)
                if it then
                    assert(it.flags.removed and not it.flags.garbage_collect,'The deposited material has changed.')
                    set_owner(it,nil)
                    assert(dfhack.items.remove(it),'Could not consume the supplied material.')
                end
                r.released=true
            end
        end
    end
end

-- Hand over escrowed originals and keep the receipts available for rollback.
function deliver_deposit(rows,recipient,inventory_only)
    for _,row in ipairs(rows) do
        if not row.released then restore(recipient,row,true,inventory_only) end
    end
end

function reclaim_deposit(rows,source,recipient)
    local complete,returning=true,{}
    for _,row in ipairs(rows) do
        if row.reclaimed or row.released and row.deposit_failed then goto next_row end
        local item=df.item.find(row.id)
        local owner=item and dfhack.items.getOwner(item)
        local handed=item and not item.flags.removed and owner and owner.id==recipient.id
        if row.released or handed then
            if handed and split_matches(item,row,row.amount) and dfhack.items.remove(item,true) then
                row.released,row.sealed=nil,true
            else
                complete=false
                goto next_row
            end
        end
        returning[#returning+1]=row
        ::next_row::
    end
    if not rollback_deposit(source,returning) then complete=false end
    for _,row in ipairs(returning) do
        if row.released then row.reclaimed=true end
    end
    return complete
end

-- Coin materials and denominations come from this world. Find exact change,
-- including for modded currency systems where greedy selection may fail.
function reward_coins(issuer,amount,require_mint)
    local civ=df.historical_entity.find(issuer.civ_id)
    local batches=df.global.world.coin_batches.all
    local values={}
    for index=0,#batches-1 do
        local batch=batches[index]
        local face=denomination(civ,batch.mat_type,batch.mat_index)
        if face>0 and face<=amount and (not require_mint or batch.entity==issuer.civ_id)
                and (not values[face] or batch.entity==issuer.civ_id) then
            values[face]={face=face,index=index,mt=batch.mat_type,mi=batch.mat_index}
        end
    end

    local counts,choice={[0]=0},{}
    for total=1,amount do
        for face,coin in pairs(values) do
            local earlier=counts[total-face]
            if earlier and earlier+1<(counts[total] or math.huge) then
                counts[total],choice[total]=earlier+1,coin
            end
        end
    end
    if not choice[amount] then return end

    local stacks,by_face={},{}
    while amount>0 do
        local coin=choice[amount]
        local stack=by_face[coin.face]
        if not stack then
            stack={type=I.COIN,sub=-1,mt=coin.mt,mi=coin.mi,count=1,stack=0,batch=coin.index}
            stacks[#stacks+1]=stack
            by_face[coin.face]=stack
        end
        stack.stack=stack.stack+1
        amount=amount-coin.face
    end
    return stacks
end

function reward(unit,amount,kind,issuer)
    if kind=='goods' then
        local mat=assert(dfhack.matinfo.find('INORGANIC:SILVER'),'Silver is unavailable for the reward.')
        return produce(unit,{type=I.RING,sub=-1,mt=mat.type,mi=mat.index,count=1,
            quality=amount>=40 and 2 or 0})
    end
    local stacks=assert(reward_coins(issuer or unit,amount),'No local coinage is available. Choose goods instead.')
    local paid={}
    local ok,err=pcall(function()
        for _,stack in ipairs(stacks) do
            for _,it in ipairs(produce(unit,stack,issuer and issuer.hist_figure_id)) do
                paid[#paid+1]=it
            end
        end
    end)
    if not ok then
        recover_outputs(paid)
        error(err)
    end
    return paid
end
