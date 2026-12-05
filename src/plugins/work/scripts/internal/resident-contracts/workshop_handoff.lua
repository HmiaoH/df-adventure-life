--@ module=true
local pending={}
local unavailable='The native workshop job is unavailable.'

function resolve(record)
    local building=record and df.building.find(record.building)
    if not building then return end
    for _,job in ipairs(building.jobs) do
        if job.id==record.id and job.job_type==record.job_type and job.item_subtype==record.subtype
                and job.reaction_name==record.reaction and dfhack.job.getHolder(job)==building then
            return job,building
        end
    end
end

function prepare(adv,building,native)
    if not adv or not building or not native or native.id<0 or pending[native.id] then return nil,unavailable end
    local record={id=native.id,building=building.id,owner=adv.hist_figure_id,unit=adv.id,
        job_type=native.job_type,subtype=native.item_subtype,reaction=native.reaction_name,
        x=native.pos.x,y=native.pos.y,z=native.pos.z}
    if resolve(record)~=native or dfhack.job.getWorker(native) or #native.items>0
            or native.flags.special or native.flags.suspend or native.flags['repeat'] then return nil,unavailable end
    native.flags.suspend=true
    pending[native.id]=record
    return record
end

function selection(adv,handle)
    if handle and pending[handle.id]==handle and adv and adv.id==handle.unit and adv.hist_figure_id==handle.owner then
        return resolve(handle)
    end
end

function confirm(handle,worker)
    if pending[handle.id]~=handle then return end
    pending[handle.id]=nil
    return {id=handle.id,building=handle.building,owner=handle.owner,unit=handle.unit,worker=worker,job_type=handle.job_type,
        subtype=handle.subtype,reaction=handle.reaction,x=handle.x,y=handle.y,z=handle.z}
end

function unassigned(record)
    local native,building=resolve(record)
    if native and native.flags.suspend and not native.flags.special and not native.flags['repeat']
            and not dfhack.job.getWorker(native) and #native.items==0 then
        return native,building
    end
end

function remove(record)
    local native=resolve(record)
    if not native then return true end
    local worker=dfhack.job.getWorker(native)
    if worker and worker.id~=(record.worker or record.unit) then return false end
    return dfhack.job.removeJob(native)
end

function cancel(handle)
    if not handle or pending[handle.id]~=handle then return false end
    local removed=remove(handle)
    if removed then pending[handle.id]=nil end
    return removed
end

function cancel_pending(owner)
    for _,handle in pairs(pending) do
        if not owner or handle.owner==owner then cancel(handle) end
    end
end

function park(record)
    local native=resolve(record)
    if not native then return true end
    local worker=dfhack.job.getWorker(native)
    if worker then
        if worker.id~=(record.worker or record.unit) or worker.job.current_job~=native then return false end
        local special=native.flags.special
        native.flags.special=false
        if not dfhack.job.removeWorker(native,0) then native.flags.special=special;return false end
    end
    for i=#native.items-1,0,-1 do
        local link=native.items[i]
        dfhack.job.disconnectJobItem(native,link)
        native.items:erase(i)
        link:delete()
    end
    native.pos:assign{x=record.x,y=record.y,z=record.z}
    native.flags.suspend,native.flags.working,native.flags.special=true,false,false
    native.completion_timer=-1
    return true
end
