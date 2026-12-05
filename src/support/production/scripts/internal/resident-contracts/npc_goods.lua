-- Exact-object custody changes and native tanning on behalf of a resident.
--@ module=true
local catalog=reqscript('internal/resident-contracts/catalog')
local station=reqscript('internal/resident-contracts/world_station')
local mode=df.inv_item_role_type

local function available(item)
    if not item then return false end
    local f=item.flags
    return not (f.forbid or f.hidden or f.in_job or f.removed or f.garbage_collect or f.rotten or
        f.artifact or f.artifact_mood or f.trader or item:getMagic() or #item.specific_refs>0)
end

function carries(unit,item)
    if not unit or not item then return false end
    for _,entry in ipairs(unit.inventory) do
        if entry.item.id==item.id then return true end
    end
    return false
end

function transferable(unit,item)
    if not available(item) or item.flags.in_building or item.world_data_id>=0 or
            #dfhack.items.getContainedItems(item)>0 then return false end
    local seen={}
    while item do
        if seen[item.id] or not available(item) then return false end
        seen[item.id]=true
        local owner=dfhack.items.getOwner(item)
        if owner and owner.id~=unit.id then return false end
        if carries(unit,item) then return true end
        item=dfhack.items.getContainer(item)
    end
    return false
end

local function take_custody(item,unit,owner)
    if owner~=unit and not dfhack.items.setOwner(item,unit) then return false end
    if dfhack.items.moveToInventory(item,unit,mode.Hauled,-1) then return true end
    if owner~=unit then dfhack.items.setOwner(item,owner) end
    return false
end

function received(item,unit)
    local owner=item and not item.flags.removed and not item.flags.garbage_collect and dfhack.items.getOwner(item)
    return owner and owner.id==unit.id and carries(unit,item) or false
end

-- This operation moves the original object. The caller holds the WorldData
-- receipt and can check received() before attempting an interrupted transfer.
function transfer(item,from,to)
    if not transferable(from,item) then return false end
    return take_custody(item,to,dfhack.items.getOwner(item))
end

local function at(pos,other)
    return pos.x==other.x and pos.y==other.y and pos.z==other.z
end

local function tanning_raw(worker)
    local civ=df.historical_entity.find(worker.civ_id)
    for _,index in ipairs(civ and civ.entity_raw and civ.entity_raw.workshops.permitted_reaction_id or {}) do
        local raw=df.global.world.raws.reactions.reactions[index]
        if raw and raw.code=='TAN_A_HIDE' and raw.flags.AUTOMATIC and #raw.reagents==1 and #raw.products==1 then
            local product=raw.products[0]
            local reagent=raw.reagents[0]
            if raw.skill==df.job_skill.TANNER and df.reaction_reagent_itemst:is_instance(reagent) and reagent.quantity==1 and
                    not reagent.flags.PRESERVE_REAGENT and reagent.flags1.unrotten and reagent.flags2.body_part and
                    reagent.has_material_reaction_product=='TAN_MAT' and
                    df.reaction_product_itemst:is_instance(product) and product.item_type==df.item_type.SKIN_TANNED and
                    product.probability==100 and product.count==1 and product.flags.GET_MATERIAL_PRODUCT and
                    product.get_material.product_code=='TAN_MAT' and product.get_material.reagent_code==reagent.code then
                return raw
            end
        end
    end
end

function schedule_work(worker,job,work)
    for _,action in ipairs(worker.actions) do
        if action.type==df.unit_action_type.Job or action.type==df.unit_action_type.JobRecover then return end
    end
    if job.completion_timer>1 then job.completion_timer=1 end
    worker.path.dest:assign(worker.pos)
    local pos=worker.pos
    work.action=worker.next_action_id
    worker.actions:insert('#',{new=true,type=df.unit_action_type.Job,id=work.action,
        data={job={x=pos.x,y=pos.y,z=pos.z,timer=1}}})
    worker.next_action_id=worker.next_action_id+1
end

local function same_job(job,worker,building,work)
    return job and worker and building and job.id==work.job_id and worker.id==work.unit and
        worker.hist_figure_id==work.actor and building.id==work.building and job.job_type==df.job_type.CustomReaction and
        job.reaction_name=='TAN_A_HIDE' and dfhack.job.getWorker(job)==worker and dfhack.job.getHolder(job)==building
end

local function added_reagent(job,work)
    local bound=false
    for _,ref in ipairs(job.items) do
        if ref.role==df.job_role_type.Reagent then
            if bound or ref.item and ref.item.id~=work.item_id then return true end
            bound=true
        end
    end
    return false
end

function start_tanning(worker,building,pos,item,tick)
    if not at(worker.pos,pos) or worker.job.current_job or building:getType()~=df.building_type.Workshop or
            building:getSubtype()~=df.workshop_type.Tanners or building:getBuildStage()~=building:getMaxBuildStage() or
            #building.jobs>0 or not dfhack.buildings.containsTile(building,pos.x,pos.y) or
            not catalog.can_make(worker,{skill=df.job_skill.TANNER}) or
            not transferable(worker,item) or item:getStackSize()~=1 then return end
    local profile=building:getWorkshopProfile()
    if profile then
        local level=catalog.skill(worker,df.job_skill.TANNER)
        if level<profile.min_level or level>profile.max_level then return end
        local allowed=#profile.permitted_workers==0
        for _,id in ipairs(profile.permitted_workers) do
            if id==worker.id then allowed=true end
        end
        if not allowed then return end
    end
    local raw=tanning_raw(worker)
    local mat=raw and catalog.tanned_material(item)
    if not mat or not raw.reagents[0]:matchesRoot(item,raw.index) then return end
    -- Adventure reaction inputs are staged on the operating tile. In
    -- particular the engine can drop a hauled hide when its worker begins.
    if not dfhack.items.moveToGround(item,pos) then return end
    local work={actor=worker.hist_figure_id,worker_hf=worker.hist_figure_id,unit=worker.id,building=building.id,item_id=item.id,
        first=df.global.item_next_id,mt=mat.type,mi=mat.index,started_tick=tick}
    local native=df.job:new()
    local linked=false
    local ok=pcall(function()
        native.job_type,native.reaction_name=df.job_type.CustomReaction,raw.code
        native.flags.special,native.flags.working=true,true
        native.completion_timer=-1
        native.pos:assign(pos)
        native.general_refs:insert('#',{new=df.general_ref_building_holderst,building_id=building.id})
        raw.reagents[0]:contribute_to_job_req(native.job_items,0,raw.index)
        assert(dfhack.job.addWorker(native,worker))
        assert(dfhack.job.linkIntoWorld(native,true))
        linked=true
        building.jobs:insert('#',native)
        assert(dfhack.job.attachJobItem(native,item,df.job_role_type.Reagent,0,-1))
        work.job_id=native.id
        station.station_worker(work,worker,pos)
        schedule_work(worker,native,work)
    end)
    if ok then return work end
    station.release_station(work)
    if worker.job.current_job==native then worker.job.current_job=nil end
    if linked then dfhack.job.removeJob(native) else native:delete() end
end

function update_tanning(worker,building,work,stop)
    local native=worker.job.current_job
    if not same_job(native,worker,building,work) then
        station.release_station(work)
        return false
    end
    if stop or added_reagent(native,work) then
        for index=#worker.actions-1,0,-1 do
            local action=worker.actions[index]
            if action.id==work.action and action.type==df.unit_action_type.Job then worker.actions:erase(index) end
        end
        worker.job.current_job=nil
        dfhack.job.removeJob(native)
        station.release_station(work)
        return stop==true
    elseif at(worker.pos,native.pos) then
        schedule_work(worker,native,work)
    end
    return true
end

function release_tanning(work)
    station.release_station(work)
end

function recover_input(item,worker,pos)
    if received(item,worker) then return true end
    local owner=item and dfhack.items.getOwner(item)
    if not available(item) or not owner or owner.id~=worker.id or not item.flags.on_ground or not at(item.pos,pos)
            or not at(worker.pos,pos) then return false end
    return take_custody(item,worker,owner)
end

function tanning_output(job,worker,building,work)
    if not same_job(job,worker,building,work) or added_reagent(job,work) then return end
    local source=df.item.find(work.item_id)
    if source and not source.flags.removed and not source.flags.garbage_collect then return end
    local result
    for _,slot in ipairs(building.contained_items) do
        local item=slot.item
        if slot.use_mode==df.building_item_role_type.TEMP and item and item.id>=work.first and
                item:getType()==df.item_type.SKIN_TANNED and item:getActualMaterial()==work.mt and
                item:getActualMaterialIndex()==work.mi then
            local maker=item:getMaker()
            if (maker>=0 and maker~=work.actor) or result then return end
            result=item
        end
    end
    return result
end

-- Use only on the exact output proven by a tracked native job completion.
function claim_output(item,unit)
    if received(item,unit) then return true end
    local owner=item and dfhack.items.getOwner(item)
    if not available(item) or (owner and owner.id~=unit.id) then return false end
    return take_custody(item,unit,owner)
end

function retry_output_claim(item,unit,building)
    if received(item,unit) then return true end
    if not item or not building then return false end
    for _,slot in ipairs(building.contained_items) do
        if slot.use_mode==df.building_item_role_type.TEMP and slot.item==item then
            return claim_output(item,unit)
        end
    end
    return false
end
