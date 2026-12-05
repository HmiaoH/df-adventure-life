-- Count abandoned freight only on new native evidence of a registered dock visit.
--@ module=true
local econ=reqscript('internal/resident-contracts/adventure_economy')
local custody=reqscript('internal/resident-contracts/freight_custody')
local station=reqscript('internal/resident-contracts/freight_station')
local coords=reqscript('internal/resident-contracts/map_position')
local policy=reqscript('internal/resident-contracts/trade_policy')
local time=reqscript('internal/resident-contracts/world_time')
local last_step

local function whereabouts(hf)
    return hf and hf.info and hf.info.whereabouts
end

local function healthy(hf)
    if not hf or hf.died_year>=0 then return end
    local unit=hf.unit_id>=0 and df.unit.find(hf.unit_id)
    if unit and (unit.hist_figure_id~=hf.id or not dfhack.units.isAlive(unit)) then return end
    return true
end

local function unit_for(hf)
    local unit=hf and hf.unit_id>=0 and df.unit.find(hf.unit_id)
    if unit and unit.hist_figure_id==hf.id and dfhack.units.isAlive(unit) and dfhack.units.isActive(unit)
            and dfhack.maps.getTileBlock(unit.pos) then return unit end
end

local function currently_official(hf,site,dock)
    if not healthy(hf) then return end
    return station.can_report_figure(hf,site,dock)
end

local function same_receipts(a,b)
    for id,row in pairs(a) do
        local found=b[id]
        if not found or row.good~=found.good or row.count~=found.count or row.quality~=found.quality
                or row.maker~=found.maker or row.wear~=found.wear or row.ground_owner~=found.ground_owner then return false end
    end
    for id in pairs(b) do if not a[id] then return false end end
    return true
end

local function sample(job,record,dock,site,p,now)
    if not record.baseline then return end
    local items=custody.remote_inventory(job,p) or {}
    local building=station.proof(dock,p)
    local proof=record.remote
    if not proof or not same_receipts(proof.items,items) or not building or not proof.building
            or proof.building.chunk~=building.chunk or proof.building.building~=building.building or
            proof.building.keeper~=building.keeper then
        proof={site=site.id,point=coords.absolute(p),items=items,building=building,at=now,notified={}}
        record.remote=proof
    end
    for id in pairs(record.informed) do
        local hf=df.historical_figure.find(tonumber(id))
        local person=unit_for(hf)
        if person and station.can_report(person,site,dock) then proof.notified[id]=true end
    end
    proof.at=now
    custody.save()
end

function capture(job,site,p)
    if not p or not dfhack.isMapLoaded() or not dfhack.maps.getTileBlock(p) then return end
    local record=custody.book().orders[tostring(job.id)]
    local dock=job.dock and job.dock.delivery or station.dock(site)
    if record and dock then sample(job,record,dock,site,p,time.now()) end
end

local function matches(item,row)
    return item and not item.flags.garbage_collect and not item.flags.artifact and not item.flags.in_job
        and econ.item_key(item)==row.good and item:getStackSize()==row.count and item:getQuality()==row.quality
        and item:getMaker()==row.maker and item:getWear()==row.wear
end

local function offloaded(proof,site,receiver)
    local wanted,rows={},{}
    for id in pairs(proof.items) do wanted[id]=true end
    local point=proof.point
    for _,zone in ipairs(df.global.world.world_data.object_data) do
        for _,entry in ipairs(zone.offloaded_items) do
            if entry.global_x==point.x and entry.global_y==point.y and entry.global_z==point.z
                    and entry.container<0 and entry.building<0 and entry.item then
                local id=tostring(entry.item.id)
                local row=proof.items[id]
                if wanted[id] and matches(entry.item,row) and policy.item(site,entry.item,receiver) then
                    rows[#rows+1]={id=entry.item.id,good=row.good,count=row.count,quality=row.quality,value=row.value}
                    wanted[id]=nil
                end
            end
        end
    end
    return not next(wanted) and rows or nil
end

local function visit(hf,site,snapshot,now)
    local w=whereabouts(hf)
    local building=snapshot.building
    local dock=building and {site=site.id,building=building.realization,counter=building.counter,
        keeper=building.keeper,role=building.role,
        chunk=building.chunk,native_building=building.building}
    if not currently_official(hf,site,dock) then return end
    if not (building and w and w.site_id==site.id and w.army_id<0 and w.cz_id==building.chunk
            and w.cz_bld_num==building.building and w.year>=0 and w.year_tick>=0) then return end
    local at=w.year*403200+w.year_tick
    if at>snapshot.at and at<=now then return at end
end

official=currently_official
native_visit=visit

local function queue_inspection(rounds,job,record,site,now)
    local snapshot=record.remote
    if not snapshot or not snapshot.building or snapshot.site~=site.id or now<=snapshot.at or
            not policy.route(job.source,site.id,job.owner) then return end
    for id in pairs(snapshot.notified) do
        local hf=df.historical_figure.find(tonumber(id))
        local arrived=visit(hf,site,snapshot,now)
        if arrived then
            local rows=offloaded(snapshot,site,hf)
            if not rows then return end
            local evidence={kind='offloaded-passage',clerk=hf.id,site=site.id,point=snapshot.point,
                building=snapshot.building,arrived=arrived,tick=now,items={}}
            local p,b=snapshot.point,snapshot.building
            local key=table.concat({site.id,p.x,p.y,p.z,b.chunk,b.building,hf.id,arrived},'/')
            local round=rounds[key] or {clerk=hf.id,entries={}}
            rounds[key]=round
            round.entries[#round.entries+1]={job=job,evidence=evidence,rows=rows,snapshot=snapshot}
        end
    end
end

local function inspect_round(round)
    table.sort(round.entries,function(a,b) return a.job.id<b.job.id end)
    local entries,rows,seen,pending={},{},{},{}
    for _,entry in ipairs(round.entries) do
        if entry.job.phase=='reported' then
            entries[#entries+1]={id=entry.job.id,evidence=entry.evidence}
            local items={}
            pending[#pending+1]={job=entry.job,snapshot=entry.snapshot,items=items}
            for _,row in ipairs(entry.rows) do
                local id=tostring(row.id)
                if not seen[id] and not custody.book().counted[id] then
                    seen[id]=true
                    rows[#rows+1]=row
                    items[id]=entry.snapshot.items[id]
                    entry.evidence.items[#entry.evidence.items+1]=row
                end
            end
        end
    end
    -- An unloaded dock with no verified delivery does not prove total loss.
    -- This is an inventory of identifiable offloaded objects. Count it in
    -- available town stock immediately without producing a second copy.
    if #rows==0 then return end
    local accepted=econ.batch(function()
        local done=econ.inspect_batch(entries,round.clerk,rows,{authorized=true,physical_custody=true})
        if done then
            for _,row in ipairs(rows) do
                econ.set_shelf(round.entries[1].evidence.site,row.id,row.good,row.count,row.value/row.count,true)
            end
        end
        return done
    end)
    if not accepted then return end
    for _,entry in ipairs(pending) do
        entry.snapshot.items,entry.snapshot.counted=entry.items,true
        custody.mark_remote_count(entry.job,entry.items)
    end
end

local function at_receiving_point(item,p,clerk)
    if not item then return false end
    if item.flags.on_ground and coords.same(item.pos,p) then return true end
    local owner=dfhack.items.getOwner(item)
    if not owner or owner.hist_figure_id~=clerk then return false end
    local object=item
    while object do
        local holder=dfhack.items.getHolderUnit(object)
        if holder then return holder.hist_figure_id==clerk end
        object=dfhack.items.getContainer(object)
    end
    return false
end

local function receive(job,record,site)
    local evidence=job.evidence
    local snapshot=record.remote
    if not snapshot or not evidence or evidence.kind~='offloaded-passage' then return end
    local p=coords.localize(snapshot.point)
    if not dfhack.maps.getTileBlock(p) then return end
    local hf=df.historical_figure.find(evidence.clerk)
    local person=unit_for(hf)
    local dock=job.dock and job.dock.delivery
    if person and (not station.close(person.pos,p,8) or not dfhack.maps.canWalkBetween(person.pos,p)
            or not station.can_report(person,site,dock)) then person=nil end
    if not snapshot.counted then
        local physical={}
        for _,row in ipairs(evidence.items or {}) do
            local id=tostring(row.id)
            if snapshot.items[id] then physical[id]=snapshot.items[id] end
        end
        snapshot.items=physical
        snapshot.counted=true
        custody.mark_remote_count(job,snapshot.items)
    end
    snapshot.missing=snapshot.missing or {}
    for id,row in pairs(snapshot.items) do
        local item=df.item.find(tonumber(id))
        local count=item and item:getStackSize()
        local expected={good=row.good,count=count,quality=row.quality,maker=row.maker,wear=row.wear}
        if count and count>0 and count<=row.count and matches(item,expected) and policy.item(site,item,hf) and
                at_receiving_point(item,p,evidence.clerk) then
            if count<row.count then row.value,row.count=row.value*count/row.count,count end
            snapshot.missing[id]=nil
            econ.set_shelf(site.id,item.id,row.good,row.count,row.value/row.count,true)
            if person and custody.receive_counted_item(job,person,item,row,p) then snapshot.items[id]=nil end
        elseif snapshot.missing[id] then
            econ.set_shelf(site.id,tonumber(id),row.good,0)
            snapshot.items[id],snapshot.missing[id]=nil,nil
        else
            snapshot.missing[id]=true
        end
    end
    if not next(snapshot.items) then record.remote=nil end
    custody.save()
end

function update(adv,current)
    local now=time.now()
    if last_step and now>=last_step and now<last_step+30 then return end
    last_step=now
    custody.restore_staged(current)
    local rounds={}
    for id,record in pairs(custody.book().orders) do
        local job=econ.job(tonumber(id))
        local site=job and df.world_site.find(job.dest)
        local dock=job and job.dock and job.dock.delivery or record.native_unload and site and station.dock(site)
        if site and dock then
            if job.phase=='reported' then
                if current and current.id==site.id and adv and (job.owner==adv.hist_figure_id or record.native_unload) then
                    local p=record.native_unload and job.receiving_point and coords.localize(job.receiving_point)
                        or station.locate(dock,adv)
                    if p and dfhack.maps.getTileBlock(p) then sample(job,record,dock,site,p,now) end
                elseif record.remote then
                    local p=coords.localize(record.remote.point)
                    if dfhack.isMapLoaded() and dfhack.maps.getTileBlock(p) then
                        custody.passing(job,adv,site,p)
                    else
                        queue_inspection(rounds,job,record,site,now)
                    end
                end
            elseif job.phase=='settled' and current and current.id==site.id then
                receive(job,record,site)
            end
        end
    end
    local keys={}
    for key in pairs(rounds) do keys[#keys+1]=key end
    table.sort(keys)
    for _,key in ipairs(keys) do inspect_round(rounds[key]) end
end
