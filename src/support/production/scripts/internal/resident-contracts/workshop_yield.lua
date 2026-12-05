--@ module=true

local single_products={
    ConstructArmorStand=true, ConstructBed=true, ConstructDoor=true,
    ConstructFloodgate=true, ConstructGrate=true, ConstructHatchCover=true,
    ConstructTable=true, ConstructThrone=true, ConstructWeaponRack=true,
    ConstructSplint=true, ConstructCrutch=true, MakePipeSection=true,
    ConstructBag=true, ForgeAnvil=true, MakeBackpack=true, MakeQuiver=true,
    MakeShield=true, MakeWeapon=true,
}
local invalid_count='The workshop output count must be between 1 and 100.'
local unsupported='This workshop job does not support changing its output count.'
local failed='You finished the job, but the output count could not be changed.'
local unverified='The workshop job ended before its output could be verified.'
local watching,eventful

local function default_count(recipe)
    if recipe.reaction or #recipe.products~=1 then return end
    local name=df.job_type[recipe.button.jobtype]
    if name=='ConstructBlocks' then return 4 end
    if single_products[name] then return 1 end
    if name=='MakeTool' then
        local def=dfhack.items.getSubtypeDef(recipe.products[1],recipe.button.subtype)
        if def and def.id=='ITEM_TOOL_WHEELBARROW' then return 1 end
    end
end

function validate(recipe,count)
    if count==nil then return true end
    if type(count)~='number' or count%1~=0 or count<1 or count>100 then return nil,invalid_count end
    if not default_count(recipe) then return nil,unsupported end
    return true
end

local function material_key(item)
    return item:getActualMaterial()..'/'..item:getActualMaterialIndex()
end

local function stop_watching()
    if eventful then eventful.onJobCompleted.resident_contracts_workshop_yield=nil end
    watching=nil
end

local function gather(job)
    local watch=watching
    if not watch or job.id~=watch.native_id or job.job_type~=watch.kind then return end
    local state=watch.state
    local worker,building=dfhack.job.getWorker(job),dfhack.job.getHolder(job)
    if not worker or worker.id~=watch.unit or not building or building.id~=watch.building then return end
    stop_watching()
    state.completed=true
    local delta=(df.global.world.frame_counter-watch.frame)&0xffffffff
    if delta>1 or watch.other_worker then return end

    local ids={}
    for _,slot in ipairs(building.contained_items) do
        local item=slot.item
        if slot.use_mode==df.building_item_role_type.TEMP and item and item.id>=watch.first
                and item:getType()==watch.product and item:getSubtype()==watch.subtype
                and watch.materials[material_key(item)] then
            local maker=item:getMaker()
            if maker==watch.owner or maker==-1 and watch.product==df.item_type.BLOCKS then
                ids[#ids+1]=item.id
            end
        end
    end
    if #ids~=state.original then return end
    table.sort(ids)
    state.ids=ids
end

-- Capture only the live completion window of this job. DF creates the output
-- in its workshop's temporary slots before emitting JOB_COMPLETED. Other
-- game turns, stored items and jobs with a different worker cannot qualify.
function watch(record,native,unit,building)
    local recipe=record.builtin
    local count=recipe and recipe.rules and recipe.rules.output_count
    if not count or not building or not dfhack.world.isAdventureMode() then return end
    local original=default_count(recipe)
    if count==original then return end
    if not record.builtin_yield then
        assert(validate(recipe,count))
        record.builtin_yield={original=original,count=count}
    end
    if record.builtin_yield.completed then return end
    if not watching then
        eventful=require('plugins.eventful')
        eventful.onJobCompleted.resident_contracts_workshop_yield=gather
        eventful.enableEvent(eventful.eventType.JOB_COMPLETED,0)
    end
    local materials={}
    for _,ref in ipairs(native.items) do
        if ref.role==df.job_role_type.Reagent and ref.item then materials[material_key(ref.item)]=true end
    end
    local other_worker=false
    for _,peer in ipairs(building.jobs) do
        if peer~=native and (peer.flags.working or dfhack.job.getWorker(peer)) then other_worker=true;break end
    end
    local subtype=recipe.button.subtype
    if dfhack.items.getSubtypeCount(recipe.products[1])<0 then subtype=-1 end
    watching={state=record.builtin_yield,native_id=native.id,kind=native.job_type,unit=unit.id,
        owner=unit.hist_figure_id,building=building.id,product=recipe.products[1],subtype=subtype,
        materials=materials,other_worker=other_worker,frame=df.global.world.frame_counter,first=df.global.item_next_id}
end

function clear(record)
    if watching and watching.state==record.builtin_yield then stop_watching() end
    record.builtin_yield=nil
end

dfhack.onStateChange.resident_contracts_workshop_yield=function(code)
    if code==SC_MAP_UNLOADED or code==SC_WORLD_UNLOADED then stop_watching() end
end

local function detached(item)
    return not item or item.flags.garbage_collect or item.flags.removed
end

local function plain(item)
    return not item.flags.artifact and not item.flags.in_job and not item.flags.owned
        and item:getStackSize()==1 and item:getVehicleID()<0
        and #dfhack.items.getContainedItems(item)==0
        and (not df.item_crafted:is_instance(item) or item.masterpiece_event<0)
        and (not df.item_constructed:is_instance(item) or #item.improvements==0)
end

local function extra_items(unit,template,count,destination)
    local made={}
    local ok=pcall(function()
        for _=1,count do
            local batch=dfhack.items.createItem(unit,template:getType(),template:getSubtype(),
                template:getActualMaterial(),template:getActualMaterialIndex())
            for _,item in ipairs(batch or {}) do made[#made+1]=item end
            assert(batch and #batch==1 and plain(batch[1]))
            local item=batch[1]
            item:setQuality(template:getQuality())
            item:setMaker(template:getMaker())
            item:setMakerRace(template:getMakerRace())
            if df.item_crafted:is_instance(template) then item.skill_rating=template.skill_rating end
            if df.item_weaponst:is_instance(template) or df.item_toolst:is_instance(template) then
                item.sharpness=template.sharpness
            end
            assert(dfhack.items.moveToGround(item,destination))
        end
    end)
    if not ok then
        for _,item in ipairs(made) do dfhack.items.remove(item) end
    end
    return ok
end

function finish(record,building,destination,unit,settle_inputs)
    local state=record.builtin_yield
    if not state then return false end
    if state.done then return true,state.notice end
    if not state.completed then
        for _,native in ipairs(building and building.jobs or {}) do
            if native.id==record.native_id then return false end
        end
        state.done,state.notice=true,unverified
        return true,state.notice
    end
    if not settle_inputs(record.builtin_attachment) then return false end
    if not state.ids or not building or not unit then
        state.done,state.notice=true,failed
        return true,state.notice
    end

    local keep=math.min(state.original,state.count)
    local items={}
    local temporary={}
    for _,slot in ipairs(building.contained_items) do
        if slot.use_mode==df.building_item_role_type.TEMP and slot.item then temporary[slot.item.id]=true end
    end
    for i,id in ipairs(state.ids) do
        local item=df.item.find(id)
        if temporary[id] and not detached(item) then
            items[i]=item
            if not plain(item) then state.notice=failed end
        elseif i<=keep and state.delivered and state.delivered[tostring(id)] and not detached(item) then
            items[i]=item
        elseif i<=keep or not detached(item) then
            state.notice=failed
        end
    end

    state.delivered=state.delivered or {}
    for i=1,state.notice and state.original or keep do
        local item=items[i]
        if item and not state.delivered[tostring(item.id)] then
            if not dfhack.items.moveToGround(item,destination) then return false end
            state.delivered[tostring(item.id)]=true
        end
    end
    if not state.notice then
        for i=keep+1,state.original do
            if items[i] and not dfhack.items.remove(items[i]) then return false end
        end
        if state.count>state.original and not extra_items(unit,items[1],state.count-state.original,destination) then
            state.notice=failed
        end
    end
    state.done=true
    local outputs={}
    for i=1,state.notice and state.original or keep do
        local item=items[i]
        if item and state.delivered[tostring(item.id)] then outputs[#outputs+1]=item end
    end
    return true,state.notice,outputs
end
