-- Execute a specialist smithy's agreed batch through the workshop's native job.
--@ module=true
local catalog=reqscript('internal/resident-contracts/catalog')
local recipes=reqscript('internal/resident-contracts/order_recipes')
local native=reqscript('internal/resident-contracts/workshop_builtins')
local goods=reqscript('internal/resident-contracts/npc_goods')
local workplace=reqscript('internal/resident-contracts/world_station')
local cannot_verify='The smithy cannot verify the original materials or the finished goods.'

local function same(a,b)
    return a.x==b.x and a.y==b.y and a.z==b.z
end

local function inputs(order)
    local result={}
    for _,receipts in ipairs{order.held,order.worker_held} do
        for _,entry in ipairs(receipts) do result[#result+1]=entry end
    end
    return result
end

local function exact(entry,item)
    return item and not item.flags.garbage_collect and item:getType()==entry.type and item:getSubtype()==entry.sub and
        item:getActualMaterial()==entry.mt and item:getActualMaterialIndex()==entry.mi and item:getStackSize()==entry.amount
end

local function bound(job,worker,work)
    local building=job and dfhack.job.getHolder(job)
    return work and building and job.id==work.id and job.job_type==work.type and job.item_subtype==work.sub and
        building.id==work.building and worker.hist_figure_id==work.worker and dfhack.job.getWorker(job)==worker
end

local function remove_job(job,worker)
    local assigned=worker.job.current_job==job
    if assigned then worker.job.current_job=nil end
    if dfhack.job.removeJob(job) then return true end
    if assigned then worker.job.current_job=job end
    return false
end

local function recover(order)
    local work=order.smithy_work
    local restored=true
    for _,entry in ipairs(inputs(order)) do
        local item=df.item.find(entry.id)
        if not exact(entry,item) then
            restored=false
        elseif not item.flags.removed then
            if not item.flags.on_ground or #item.specific_refs>0 or not same(item.pos,work.pos) then
                restored=false
            else
                local figure=entry.owner_hf and df.historical_figure.find(entry.owner_hf)
                local original=figure and df.unit.find(figure.unit_id)
                if not dfhack.items.setOwner(item,original) or not dfhack.items.remove(item,true) then restored=false end
            end
        end
    end
    if restored then order.smithy_work,order.smithy_unverified=nil,nil
    else order.smithy_unverified=true end
    workplace.release_station(order)
    return restored
end

function stop(order,worker)
    local work=order.smithy_work
    if not work then return not order.smithy_unverified end
    local job=worker and worker.job.current_job
    if not worker or not dfhack.isMapLoaded() or work.map~=catalog.map_key() then return false end
    if bound(job,worker,work) then
        for index=#worker.actions-1,0,-1 do
            local action=worker.actions[index]
            if action.id==work.action and action.type==df.unit_action_type.Job then worker.actions:erase(index) end
        end
        if not remove_job(job,worker) then return false end
    end
    return recover(order)
end

local function start(order,worker,building,pos)
    if worker.job.current_job or #building.jobs>0 then return 'The forge is occupied by another job.' end
    local recipe=recipes.find_smithy(worker,building,order.smithy)
    if not recipe then return 'The smithy can no longer take this recipe.' end
    local receipts=inputs(order)
    for _,entry in ipairs(receipts) do
        local item=df.item.find(entry.id)
        if not exact(entry,item) or not item.flags.removed then return cannot_verify end
    end
    local job
    local work={building=building.id,worker=worker.hist_figure_id,map=catalog.map_key(),
        first=df.global.item_next_id,pos={x=pos.x,y=pos.y,z=pos.z},type=recipe.button.jobtype,sub=order.sub}
    order.smithy_work=work
    local ok,why=pcall(function()
        job=assert(native.enqueue(worker,building,recipe))
        assert(job.item_subtype==order.sub and job.mat_type==order.mt and job.mat_index==order.mi,
            'The smithy can no longer take this recipe.')
        work.id=job.id
        local filters=job.job_items.elements
        local attached,quantities,slots={},{},{}
        local index=0
        for slot,filter in ipairs(filters) do
            if filter.quantity>0 then slots[index]=slot;index=index+1 end
        end
        assert(index==#receipts,cannot_verify)
        local current=native.input_snapshot(job)
        native.with_input_matcher(function(matches)
            for _,entry in ipairs(receipts) do
                local item=df.item.find(entry.id)
                local slot=assert(slots[entry.slot],cannot_verify)
                local input=current[entry.slot+1]
                assert(not quantities[slot] and input.quantity==entry.quantity and matches(input,item),cannot_verify)
                assert(dfhack.items.moveToGround(item,pos) and dfhack.items.setOwner(item,worker),cannot_verify)
                -- Soft escrow marks the item hidden and forbidden. Restore
                -- its original flags before the native job validates it.
                item.flags.hidden,item.flags.forbid=entry.hidden,entry.forbid
                attached[#attached+1]={item=item,slot=slot,pieces=entry.amount}
                quantities[slot]=filters[slot].quantity
            end
        end)
        native.attach(job,worker,{complete=true,attached=attached,quantities=quantities},pos,{}, {},recipe)
        goods.schedule_work(worker,job,work)
    end)
    if ok then return end
    if job and not remove_job(job,worker) then order.smithy_unverified=true;return cannot_verify end
    recover(order)
    dfhack.printerr(tostring(why))
    return 'The smithy could not start the native job.'
end

function progress(order,worker,site)
    if order.smithy_unverified then return cannot_verify end
    local work=order.smithy_work
    local station=catalog.resolve(worker,site,order.station)
    local building=station and df.building.find(station.id)
    local valid,reason=recipes.station_ready(worker,order,building)
    if not valid or not recipes.has_tool(order,worker) then
        if work and not stop(order,worker) then return cannot_verify end
        return reason or recipes.tool_reason(order)
    end
    if work then
        local job=worker.job.current_job
        if not bound(job,worker,work) then
            if not stop(order,worker) then return cannot_verify end
            return 'The smithy could not start the native job.'
        end
        if same(worker.pos,station.pos) then goods.schedule_work(worker,job,work) end
    else
        if worker.job.current_job then return 'The forge is occupied by another job.' end
        workplace.station_worker(order,worker,station.pos)
        if not same(worker.pos,station.pos) then return 'Walking to the workshop' end
        return start(order,worker,building,station.pos)
    end
end

function observe(order,job,worker)
    local work=order.smithy_work
    if order.item_ids or not bound(job,worker,work) then return false end
    local remaining={}
    for _,entry in ipairs(inputs(order)) do remaining[entry.id]=entry end
    for _,ref in ipairs(job.items) do
        if ref.role==df.job_role_type.Reagent and ref.item and not remaining[ref.item.id] then return false end
    end
    for id in pairs(remaining) do
        local item=df.item.find(id)
        if item and not item.flags.removed and not item.flags.garbage_collect then return false end
    end
    local building=dfhack.job.getHolder(job)
    local ids,seen={},{}
    local function add(item)
        if item and not seen[item.id] and item.id>=work.first and
                item:getType()==order.type and item:getSubtype()==order.sub and item:getMaker()==work.worker and
                item:getActualMaterial()==order.mt and item:getActualMaterialIndex()==order.mi then
            seen[item.id]=true
            ids[#ids+1]=item.id
        end
    end
    for _,slot in ipairs(building.contained_items) do
        if slot.use_mode==df.building_item_role_type.TEMP then add(slot.item) end
    end
    for _,entry in ipairs(worker.inventory) do add(entry.item) end
    local block=dfhack.maps.getTileBlock(work.pos)
    for _,id in ipairs(block and block.items or {}) do
        local item=id>=work.first and df.item.find(id)
        if item and item.flags.on_ground and same(item.pos,work.pos) then add(item) end
    end
    if #ids~=(order.batch_output or order.count) then return false end
    for _,entry in ipairs(inputs(order)) do entry.released=true end
    order.item_ids,order.lot_item,order.smithy_work=ids,ids[1],nil
    order.smithy_evidence={job=job.id,building=building.id,worker=work.worker,pos=work.pos,map=work.map}
    workplace.release_station(order)
    return true
end

function claim(order,worker)
    for _,id in ipairs(order.item_ids) do
        local item=df.item.find(id)
        if not goods.received(item,worker) then
            local proof=order.smithy_evidence
            local building=df.building.find(proof.building)
            local local_ground=item and proof.map==catalog.map_key() and item.flags.on_ground and same(item.pos,proof.pos)
            if not (local_ground and goods.claim_output(item,worker)) and
                    not goods.retry_output_claim(item,worker,building) then return false end
        end
    end
    return true
end
