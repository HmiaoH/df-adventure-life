-- Provenance at a physical receiving place. A contract specifies goods, never source item ids.
--@ module=true
local econ=reqscript('internal/resident-contracts/adventure_economy')
local station=reqscript('internal/resident-contracts/freight_station')
local sites=reqscript('internal/resident-contracts/world_sites')
local inventory=reqscript('internal/resident-contracts/world_items').inventory
local positions=reqscript('internal/resident-contracts/map_position')
local policy=reqscript('internal/resident-contracts/trade_policy')
local key='resident-contracts/trade-orders/custody/v1'
local state,refresh_site
local observed={}
local approach={}

function book()
    if not state then
        state=dfhack.persistent.getWorldData(key,{orders={},shelves={},sales={},purses={}})
    end
    state.counted=state.counted or {}
    return state
end

function save()
    if state and dfhack.isWorldLoaded() then dfhack.persistent.saveWorldData(key,state) end
end

function reset()
    state,refresh_site=nil,nil
    observed,approach={},{}
end

local function units_with(actor)
    local group=sites.party(actor)
    local units={actor}
    for _,unit in ipairs(df.global.world.units.active) do
        if unit.id~=actor.id and (group[unit.hist_figure_id] or
                unit.relationship_ids[df.unit_relationship_type.PetOwner]==actor.id) then units[#units+1]=unit end
    end
    return units
end

local function item_row(item)
    local flags=item.flags
    if flags.removed or flags.garbage_collect or flags.in_job or flags.construction or flags.artifact then return end
    local good=econ.item_key(item)
    if not good then return end
    return {good=good,quality=item:getQuality(),count=item:getStackSize()}
end

local function kind(row)
    return row.good..'/'..row.quality
end

local function floor_at(p)
    local floor,totals={},{}
    local block=dfhack.maps.getTileBlock(p)
    for _,id in ipairs(block and block.items or {}) do
        local item=df.item.find(id)
        if item and item.flags.on_ground and positions.same(item.pos,p) then
            local row=item_row(item)
            if row then
                floor[tostring(id)]=row
                local k=kind(row)
                totals[k]=(totals[k] or 0)+row.count
            end
        end
    end
    return floor,totals
end

local function carried(actor)
    local result={}
    for _,u in ipairs(units_with(actor)) do
        for _,item in ipairs(inventory(u)) do
            local row=item_row(item)
            if row then result[tostring(item.id)]=row end
        end
    end
    return result
end

local function record(job)
    local records=book().orders
    local id=tostring(job.id)
    records[id]=records[id] or {lots={},informed={}}
    return records[id]
end

local function record_at(job,p)
    local r=record(job)
    local point=positions.absolute(p)
    if r.point and not positions.same(r.point,point) then
        r.baseline,r.seen_before_report,r.last_floor,r.holdings,r.remote=nil,nil,nil,nil,nil
        r.lots={}
        observed[job.id]=nil
    end
    r.point=point
    return r
end

-- The opening floor count survives area reloads. Moving old goods away and back
-- cannot raise the eligible quantity above the positive net addition.
function observe(job,actor,p)
    local r=record_at(job,p)
    local floor,totals=floor_at(p)
    local holdings=carried(actor)
    if r.baseline and job.phase=='hauling' then r.seen_before_report=true end
    local previous=observed[job.id] or r.holdings or {}
    local changed=false
    for id,row in pairs(holdings) do
        local last=previous[id]
        if not last or row.count~=last.count or kind(row)~=kind(last) then changed=true;break end
    end
    if not changed then
        for id in pairs(previous) do if not holdings[id] then changed=true;break end end
    end
    if not r.baseline then r.baseline=totals; changed=true end
    for id,old in pairs(previous) do
        local current=floor[id]
        if not book().counted[id] and current and current.good==old.good and current.quality==old.quality and not holdings[id] then
            local n=math.min(old.count,current.count)
            local lot=r.lots[id]
            if not lot or lot.count~=n then
                r.lots[id]={good=old.good,quality=old.quality,count=n}
                changed=true
            end
        end
    end
    -- New ids can be produced by a native split. Only follow a directly
    -- witnessed decrease of the same actor-owned stack, capped by quantity.
    local split={}
    for id,old in pairs(previous) do
        local now=holdings[id]
        if now and now.good==old.good and now.quality==old.quality and now.count<old.count then
            local k=kind(old)
            split[k]=(split[k] or 0)+old.count-now.count
        end
    end
    for id,row in pairs(floor) do
        local k=kind(row)
        if not r.lots[id] and not book().counted[id] and not (r.last_floor or {})[id]
                and (split[k] or 0)>=row.count then
            local owner=dfhack.items.getOwner(df.item.find(tonumber(id)))
            if owner and owner.id==actor.id then
                r.lots[id]=row
                split[k]=split[k]-row.count
                changed=true
            end
        end
    end
    r.last_floor=floor
    for id in pairs(r.lots) do
        if not floor[id] then
            r.lots[id]=nil
            changed=true
        end
    end
    observed[job.id]=holdings
    if changed then r.holdings=holdings; save() end
    return r
end

function checkpoint()
    if not state then return end
    for id,holdings in pairs(observed) do
        local r=state.orders[tostring(id)]
        if r then r.holdings=holdings end
    end
    save()
    observed,approach={},{}
end

function tell(job,speaker,site)
    local r=record(job)
    r.informed[tostring(speaker.hist_figure_id)]=true
    -- A living official in earshot of the actual report can later count the load.
    for _,unit in ipairs(df.global.world.units.active) do
        if unit.hist_figure_id>=0 and station.close(unit.pos,speaker.pos,2) and not unit.flags1.inactive
                and unit.counters.unconscious==0 and dfhack.maps.canWalkBetween(unit.pos,speaker.pos)
                and station.can_report(unit,site,job.dock and job.dock.delivery) then
            r.informed[tostring(unit.hist_figure_id)]=true
        end
    end
    save()
end

function begin_unload(job,p)
    local r=record_at(job,p)
    if not r.baseline then
        local _,total=floor_at(p)
        r.baseline=total
    end
end

function record_unload(job,receiver,site,p,items)
    local r=record_at(job,p)
    for _,item in ipairs(items) do
        local row=item_row(item)
        if row then r.lots[tostring(item.id)]=row end
    end
    r.seen_before_report=true
    r.native_unload=true
    tell(job,receiver,site)
end

local function receiving_round(job,receiver,site,p)
    local round={}
    local hf=receiver.hist_figure_id
    local point=positions.absolute(p)
    for id,r in pairs(book().orders) do
        local candidate=tonumber(id)==job.id and job or econ.job(tonumber(id))
        local dock=r.point or candidate and candidate.dock and candidate.dock.delivery and candidate.dock.delivery.absolute
        if candidate and candidate.phase=='reported' and candidate.dest==site.id and r.informed[tostring(hf)]
                and r.baseline and dock and positions.same(point,dock) and policy.route(candidate.source,site.id,candidate.owner)
                and station.can_report(receiver,site,candidate.dock and candidate.dock.delivery) then
            round[#round+1]={job=candidate,record=r}
        end
    end
    table.sort(round,function(a,b) return a.job.id<b.job.id end)
    return round
end

-- Keep the receipt separate from fungible stock. Native barter may consume
-- part of this exact stack before its destination is reclaimed as a fortress.
local function remember_delivery(site,id,clerk,row,point)
    local receipts=book().fort_receipts or {}
    book().fort_receipts=receipts
    receipts[id]={site=site,clerk=clerk,good=row.good,count=row.count,
        quality=row.quality,point=point,maker=row.maker,ground_owner=row.ground_owner}
end

local function count_here(job,receiver,actor,site,p,senior)
    local hf=receiver.hist_figure_id
    local r=record(job)
    local dock=job.dock and job.dock.delivery
    local role=station.can_report(receiver,site,dock)
    if job.phase~='reported' or not r.informed[tostring(hf)] or not role or not r.baseline or
            role=='shopkeeper' and dock and dock.keeper and not station.arrived(dock,receiver) then return end
    local range=senior and 8 or 2
    if not station.close(receiver.pos,p,range) or not dfhack.maps.canWalkBetween(receiver.pos,p) then return end
    local round=receiving_round(job,receiver,site,p)
    if #round==0 then return end
    local participating=false
    local floor,total=floor_at(p)
    local rows,items,candidates,opening,used={},{},{},{},{}
    for _,entry in ipairs(round) do
        if entry.job==job then participating=true end
        for k,n in pairs(total) do
            local baseline=entry.record.baseline[k] or 0
            opening[k]=math.min(opening[k] or n,baseline)
        end
        for id,lot in pairs(entry.record.lots) do
            local found=floor[id]
            local k=kind(lot)
            if not book().counted[id] and found and found.good==lot.good and found.quality==lot.quality
                    and found.count<=lot.count and found.count<=(total[k] or 0)-(entry.record.baseline[k] or 0) then
                candidates[id]=found
            end
        end
    end
    if not participating then return end
    local ids={}
    for id in pairs(candidates) do ids[#ids+1]=tonumber(id) end
    table.sort(ids)
    for _,id in ipairs(ids) do
        local row,item=candidates[tostring(id)],df.item.find(id)
        local k=kind(row)
        if item and policy.item(site,item,receiver) and row.count<=(total[k] or 0)-(opening[k] or 0)-(used[k] or 0)
                and #dfhack.items.getContainedItems(item)==0 and #item.specific_refs==0 then
            rows[#rows+1]={id=id,good=row.good,quality=row.quality,count=row.count,value=dfhack.items.getValue(item)}
            items[#items+1]=item
            used[k]=(used[k] or 0)+row.count
        end
    end
    -- Unexplained additions are not evidence that the carrier brought nothing.
    if #rows==0 then
        for k,n in pairs(total) do if n>(opening[k] or 0) then return end end
        -- An official actually inspecting a bare receiving tile can attest to
        -- zero receipts even when the carrier went straight to report the loss.
        if next(floor) and not r.seen_before_report then return end
    end
    local owners={}
    local moved={}
    local function undo()
        for i,item in ipairs(moved) do
            dfhack.items.setOwner(item,owners[i] and df.unit.find(owners[i]) or nil)
            dfhack.items.moveToGround(item,p)
        end
    end
    for i,item in ipairs(items) do
        local owner=dfhack.items.getOwner(item)
        owners[i]=owner and owner.id
        if not dfhack.items.moveToInventory(item,receiver,df.inv_item_role_type.Hauled,-1) then undo();return end
        moved[i]=item
        if owner~=receiver and not dfhack.items.setOwner(item,receiver) then undo();return end
    end
    local evidence={kind=senior and 'supervised' or 'passage',clerk=hf,site=site.id,
        point=positions.absolute(p),tick=df.global.cur_year*403200+df.global.cur_year_tick}
    local entries={}
    for _,entry in ipairs(round) do entries[#entries+1]={id=entry.job.id,evidence=evidence} end
    local done=econ.inspect_batch(entries,hf,rows,{authorized=true,physical_custody=true})
    if not done then undo();return end
    local shelf=book().shelves[tostring(hf)] or {}
    book().shelves[tostring(hf)]=shelf
    for i,item in ipairs(items) do
        local row=rows[i]
        local id=tostring(item.id)
        book().counted[id]=round[1].job.id
        shelf[id]={good=row.good,count=row.count,site=site.id}
        remember_delivery(site.id,id,hf,row,evidence.point)
        econ.set_shelf(site.id,item.id,row.good,row.count,row.value/row.count,true)
    end
    for _,entry in ipairs(round) do
        entry.record.lots,entry.record.holdings={},{}
        observed[entry.job.id]=nil
    end
    save()
    return true
end

function count(job,receiver,actor,site,p,senior)
    return econ.batch(count_here,job,receiver,actor,site,p,senior)
end

function passing(job,actor,site,p)
    local r=record(job)
    for id in pairs(r.informed) do
        local hf=df.historical_figure.find(tonumber(id))
        local u=hf and hf.unit_id>=0 and df.unit.find(hf.unit_id)
        if u and not u.flags1.inactive and dfhack.units.isAlive(u) then
            local label=job.id..'/'..id
            local near=station.close(u.pos,p,2)
            local was=approach[label]
            approach[label]=near
            if near and was==false and count(job,u,actor,site,p,false) then return true end
        end
    end
end

-- Preserve the last positive floor count before the carrier leaves the dock.
-- Each candidate must have a witnessed inventory-to-ground transfer.
function remote_inventory(job,p)
    local r=record(job)
    if not r.baseline then return end
    local floor,totals=floor_at(p)
    local remaining,items={},{}
    local ids={}
    for id in pairs(r.lots) do ids[#ids+1]=id end
    table.sort(ids)
    for _,id in ipairs(ids) do
        local lot,found=r.lots[id],floor[id]
        local item=found and df.item.find(tonumber(id))
        if item and policy.item(job.dest,item) and not book().counted[id]
                and found.good==lot.good and found.quality==lot.quality
                and found.count<=lot.count and #dfhack.items.getContainedItems(item)==0 and #item.specific_refs==0 then
            local grouping=kind(lot)
            local available=remaining[grouping]
            if not available then available=(totals[grouping] or 0)-(r.baseline[grouping] or 0) end
            if found.count<=available then
                remaining[grouping]=available-found.count
                local owner=dfhack.items.getOwner(item)
                items[id]={ground_owner=owner and owner.hist_figure_id,good=found.good,count=found.count,quality=found.quality,value=dfhack.items.getValue(item),
                    maker=item:getMaker(),wear=item:getWear()}
            end
        end
    end
    return next(items) and items or nil
end

function mark_remote_count(job,items)
    local r=record(job)
    r.lots,r.holdings={},{}
    observed[job.id]=nil
    for id,row in pairs(items) do
        book().counted[id]=job.id
        if job.evidence then
            remember_delivery(job.dest,id,job.evidence.clerk,row,job.evidence.point)
        end
    end
    save()
end

function receive_counted_item(job,receiver,item,row,p)
    if not policy.item(job.dest,item,receiver) then return end
    local id=tostring(item.id)
    local seen=book().counted[id]
    if seen and seen~=job.id then return end
    local already=dfhack.items.getHolderUnit(item)==receiver and dfhack.items.getOwner(item)==receiver
    if not already then
        if not item.flags.on_ground or not positions.same(item.pos,p) or item.world_data_id>=0 then return end
        local old=dfhack.items.getOwner(item)
        if not dfhack.items.moveToInventory(item,receiver,df.inv_item_role_type.Hauled,-1) then return end
        if old~=receiver and not dfhack.items.setOwner(item,receiver) then
            dfhack.items.moveToGround(item,p)
            return
        end
    end
    local shelf=book().shelves[tostring(receiver.hist_figure_id)] or {}
    book().shelves[tostring(receiver.hist_figure_id)]=shelf
    book().counted[id]=job.id
    shelf[id]={good=row.good,count=row.count,site=job.dest}
    econ.set_shelf(job.dest,item.id,row.good,row.count,row.value and row.value/row.count,true)
    save()
    return true
end


-- Older versions kept decorated lots on a receiver's shelf and proved
-- offloaded lots by item ID. Warehouse goods they consumed have no original
-- shelf entry. Upgrade only lots present in both the paid receipt and shelf.
function upgrade_receipts(world)
    local b=book()
    if b.fort_receipts_version==1 then return false end
    b.fort_receipts_version=1
    local ledger=reqscript('internal/resident-contracts/freight_ledger')
    local changed=false
    for id,job_id in pairs(b.counted) do
        local job=(world.jobs or {})[tostring(job_id)]
        local evidence=job and job.phase=='settled' and job.evidence
        local town=evidence and world.towns[tostring(job.dest)]
        local shelf=town and (town.shelf or {})[id]
        if shelf and evidence.clerk and evidence.point and not (town.fort_deliveries or {})[id] then
            local received=(b.shelves[tostring(evidence.clerk)] or {})[id]
            local record=b.orders[tostring(job.id)]
            local floor=record and record.remote and record.remote.items[id]
            local source=floor or received
            if source and source.good==shelf.good and (world.received_items or {})[id]==job.id then
                local receipt=(b.fort_receipts or {})[id]
                if not receipt then
                    remember_delivery(job.dest,id,evidence.clerk,source,evidence.point)
                end
                ledger.set_shelf(town,tonumber(id),shelf.good,shelf.count,shelf.base,true)
                changed=true
            end
        end
    end
    save()
    return changed
end

-- At retirement a clerk may leave the active unit list before the fort
-- is reclaimed. Set its own accepted goods on its witnessed receiving tile
-- while DF can still serialize the native ground objects.
function prepare_retirement(world)
    if not world or not dfhack.isMapLoaded() then return end
    local b=book()
    for id,receipt in pairs(b.fort_receipts or {}) do
        local town=world.towns[tostring(receipt.site)]
        local shelf=town and (town.shelf or {})[id]
        local item=shelf and shelf.public and df.item.find(tonumber(id))
        local holder=item and dfhack.items.getHolderUnit(item)
        local site=holder and dfhack.units.isActive(holder) and sites.local_site(holder)
        if site and site.id==receipt.site and holder.hist_figure_id==receipt.clerk
                and dfhack.items.getOwner(item)==holder and receipt.point and item.world_data_id<0
                and item_row(item) and econ.item_key(item)==receipt.good and item:getStackSize()<=shelf.count
                and #item.specific_refs==0 and #dfhack.items.getContainedItems(item)==0 then
            local point=positions.localize(receipt.point)
            if dfhack.maps.getTileBlock(point) and station.close(holder.pos,point,8)
                    and dfhack.maps.canWalkBetween(holder.pos,point) and dfhack.items.moveToGround(item,point) then
                b.staged=b.staged or {}
                b.staged[id]=receipt.site
            end
        end
    end
    save()
end

function restore_staged(site)
    local b=book()
    if not site or not b.staged or not next(b.staged) then return end
    local options=df.global.game.main_interface.options
    if options.open and options.context==df.options_context_type.MAIN_ADVENTURE_GAME_OVER_RETIRED then return end
    local changed=false
    for id,site_id in pairs(b.staged) do
        if site.id==site_id then
            local receipt=(b.fort_receipts or {})[id]
            local item=receipt and df.item.find(tonumber(id))
            local owner=item and dfhack.items.getOwner(item)
            local hf=receipt and df.historical_figure.find(receipt.clerk)
            local clerk=hf and hf.unit_id>=0 and df.unit.find(hf.unit_id)
            if not receipt or item and owner and owner.hist_figure_id~=receipt.clerk then
                b.staged[id],changed=nil,true
            elseif clerk and dfhack.units.isActive(clerk) and dfhack.units.isAlive(clerk) and item
                    and item.flags.on_ground and item.world_data_id<0 and item_row(item)
                    and econ.item_key(item)==receipt.good and item:getStackSize()<=receipt.count
                    and positions.same(positions.absolute(item.pos),receipt.point)
                    and station.close(clerk.pos,item.pos,8) and dfhack.maps.canWalkBetween(clerk.pos,item.pos) then
                local p=positions.copy(item.pos)
                if dfhack.items.moveToInventory(item,clerk,df.inv_item_role_type.Hauled,-1) then
                    if owner==clerk or dfhack.items.setOwner(item,clerk) then
                        b.staged[id],changed=nil,true
                    else
                        dfhack.items.moveToGround(item,p)
                    end
                end
            end
        end
    end
    if changed then save() end
end

function receive_fortress(world,site)
    if not dfhack.isMapLoaded() then return false end
    local upgraded=upgrade_receipts(world)
    if not book().fort_receipts then return upgraded end
    local receiver=reqscript('internal/resident-contracts/freight_fortress')
    local changed,placed=receiver.receive(world,book(),site)
    if changed then save() end
    if placed then
        local active,_,release=reqscript('internal/resident-contracts/living_realms_bridge').available()
        if active and release==7 then refresh_site=site end
    end
    if refresh_site==site then
        -- This native 0.5.1 spot count walks the actual fort inventory from
        -- the beginning. Its regular full count still owns the saved books.
        local fort=reqscript('internal/living-realms/fort_stock')
        if fort.started() and not fort.spot_counting() then
            fort.spot_count()
            refresh_site=nil
        end
    end
    return upgraded or changed
end
