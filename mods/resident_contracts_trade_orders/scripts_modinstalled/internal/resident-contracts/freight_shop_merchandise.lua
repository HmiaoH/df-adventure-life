-- A shopkeeper presents original wares already held by their native counter.
--@ module=true
local station=reqscript('internal/resident-contracts/freight_station')
local goods=reqscript('internal/resident-contracts/freight_goods')
local economy=reqscript('internal/resident-contracts/adventure_economy')
local policy=reqscript('internal/resident-contracts/trade_policy')
local custody=reqscript('internal/resident-contracts/freight_custody')

local counter_book

local function evidence()
    if not counter_book then
        local book=custody.book()
        book.counters=book.counters or {staged={},excluded={}}
        counter_book=book.counters
    end
    return counter_book
end

local function sale_slot(slot,counter,keeper,site,reserved)
    local item=slot.item
    if not item or slot.use_mode~=df.building_item_role_type.TEMP or reserved[item.id] then return end
    local f=item.flags
    if f.artifact or f.artifact_mood or f.in_job or f.construction or f.garbage_collect or f.removed or
            f.hidden or f.forbid or f.rotten or f.on_fire or f.hostile or item.flags2.location_reserved or
            item:getMagic() or #item.specific_refs>0 or #dfhack.items.getContainedItems(item)>0 or
            dfhack.items.getGeneralRef(item,df.general_ref_type.CONTAINS_UNIT) then return end
    local owning=dfhack.items.getOwner(item)
    if owning and owning.id~=keeper.id then return end
    local registered=dfhack.items.getGeneralRef(item,df.general_ref_type.BUILDING_HOLDER)
    local good=economy.item_key(item)
    if not registered or registered.building_id~=counter.id or not good or not goods.can_supply(good) or
            not policy.item(site,item,keeper) then return end
    return item,owning
end

local function presenting(keeper)
    local interface=df.global.game.main_interface.adventure
    local view=interface and interface.barter
    return view and view.open and view.merchant and view.merchant.id==keeper.id
end

function prepare(keeper,site,shop,reserved)
    if presenting(keeper) then return 0 end
    local proof=evidence()
    local hfid=keeper.hist_figure_id
    local total=0
    for _,counter in ipairs(station.counters(site,keeper,shop)) do
        local lots={}
        for _,slot in ipairs(counter.contained_items) do
            local item,owner=sale_slot(slot,counter,keeper,site,reserved or {})
            if item and proof.excluded[tostring(item.id)]~=hfid then lots[#lots+1]={item=item,owner=owner} end
        end
        for _,lot in ipairs(lots) do
            if total>=12 then break end
            local item=lot.item
            if dfhack.items.moveToInventory(item,keeper,df.inv_item_role_type.Hauled,-1) then
                local holder=dfhack.items.getHolderUnit(item)
                local owner=dfhack.items.getOwner(item)
                if holder and holder.id==keeper.id and (owner and owner.id==keeper.id or dfhack.items.setOwner(item,keeper)) then
                    proof.staged[tostring(item.id)]={keeper=hfid,counter=counter.id,unowned=not lot.owner}
                    total=total+1
                else
                    dfhack.items.moveToBuilding(item,counter,df.building_item_role_type.TEMP)
                end
            end
        end
        if total>=12 then break end
    end
    if total>0 then custody.save() end
    return total
end

function observe(barter)
    if not (barter and barter.open and barter.personal and not barter.demand_only and barter.merchant)
            or barter.buildlists~=0 then return end
    local keeper=barter.merchant
    local proof=evidence()
    if not next(proof.staged) then return end
    local visible={}
    for _,item in ipairs(barter.good[0]) do visible[tostring(item.id)]=true end
    -- The engine supplies the seller's list. A staged object absent from it
    -- remains the shop's and cannot support a procurement quote.
    local changed=false
    for id,entry in pairs(proof.staged) do
        if entry.keeper==keeper.hist_figure_id then
            if not visible[id] then
                local item,counter=df.item.find(tonumber(id)),df.building.find(entry.counter)
                if item and dfhack.items.getHolderUnit(item)==keeper then
                    proof.excluded[id]=keeper.hist_figure_id
                    if counter and df.building_shopst:is_instance(counter) and counter.owner==keeper and
                            dfhack.items.moveToBuilding(item,counter,df.building_item_role_type.TEMP) and entry.unowned then
                        dfhack.items.setOwner(item,nil)
                    end
                end
            end
            proof.staged[id]=nil
            changed=true
        end
    end
    if changed then custody.save() end
end

function visit(keeper,callback)
    local seen={}
    local excluded=evidence().excluded
    local function scan(item,stock)
        if not item or seen[item.id] then return end
        seen[item.id]=true
        if stock and excluded[tostring(item.id)]~=keeper.hist_figure_id then callback(item) end
        for _,child in ipairs(dfhack.items.getContainedItems(item)) do scan(child,true) end
    end
    for _,entry in ipairs(keeper.inventory) do
        if entry.mode==df.inv_item_role_type.Hauled then scan(entry.item,true)
        elseif entry.mode==df.inv_item_role_type.Worn or entry.mode==df.inv_item_role_type.Strapped then
            scan(entry.item,false)
        end
    end
end

function reset()
    counter_book=nil
end
