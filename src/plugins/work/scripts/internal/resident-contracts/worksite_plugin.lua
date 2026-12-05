-- On-site work, its native controls, and its single bounded game clock.
--@ module=true
local fort_jobs=reqscript('internal/resident-contracts/fort_jobs')
local work_clock=reqscript('internal/resident-contracts/work_clock')
local work_controls=reqscript('internal/resident-contracts/work_controls')
local work_ui=reqscript('internal/resident-contracts/work_ui')
local native_workshop=reqscript('internal/resident-contracts/native_workshop')
local workshop_selection=reqscript('internal/resident-contracts/workshop_selection')
local workshop_crafting=reqscript('internal/resident-contracts/workshop_crafting')
local art_editor=reqscript('internal/resident-contracts/art_editor')
local felling=reqscript('internal/resident-contracts/felling')
local farm=reqscript('internal/resident-contracts/farm')
local loaded,ledger=pcall(reqscript,'internal/resident-contracts/structure_ledger')
if not loaded or not ledger or not ledger.reconcile then
    ledger={reset=function()end,reconcile=function()end,flush_notices=function()end}
end
local beekeeping=reqscript('internal/resident-contracts/beekeeping')
local components=reqscript('internal/resident-contracts/components')
local workshop_talk=not components.enabled('interaction') and not components.enabled('trade-orders')
    and reqscript('internal/resident-contracts/workshop_talk_overlay')

local feedback=reqscript('internal/resident-contracts/feedback')
local state,save
local work_steps,work_timer
local function bind(host)
    state,save=host.state,host.save
end

function pause_work(adv)
    local book=state()
    work_clock.stop()
    work_steps=nil
    if book and book.fort_job and fort_jobs.pause(book,adv) then save() end
end

local function work_frame()
    work_timer=nil
    local book,owner=state()
    local adv=dfhack.isWorldLoaded() and dfhack.world.isAdventureMode() and dfhack.world.getAdventurer()
    if not work_clock.is_active() then pause_work(adv);return end
    local task=book and book.fort_job
    local working=adv and owner==adv.hist_figure_id and task and task.state=='active'
        and not work_controls.native_action_active(adv)
    local ok,err=pcall(work_clock.update,adv,working,function(elapsed)
        local stage=task.work_stage
        if fort_jobs.advance(book,adv,elapsed) then
            -- Blocked reasons are announced once by fort_jobs.block itself.
            feedback.completion(adv,task,'You finished the job.')
            save()
        end
        -- A completed native wait has already run Adventure's normal local
        -- update. Ask the renderer to repaint the worksite now without
        -- changing exploration or line-of-sight designations.
        if dfhack.screen.invalidate and fort_jobs.is_building(task) and
                (not task.first_work_repaint or stage~=task.work_stage) then
            task.first_work_repaint=true
            dfhack.screen.invalidate()
        end
        if work_steps then work_steps=math.max(0,work_steps-elapsed) end
        if task.state~='active' then work_clock.stop()
        elseif work_steps==0 then
            pause_work(adv)
            if not feedback.completion(adv,task,'You finished the job.') and task.state=='active' then
                feedback.show(fort_jobs.describe_progress(task))
            end
            save()
        end
    end)
    if not ok then work_clock.stop();dfhack.printerr(err) end
    if work_clock.is_active() then work_timer=dfhack.timeout(1,'frames',work_frame)
    else pause_work(adv) end
end

function begin_timed_work(adv,steps)
    if work_controls.native_action_active(adv) then pause_work(adv);return end
    -- Bounded work counts confirmed local game ticks, including native
    -- finishing actions. Continuous work runs until completion or interruption.
    work_steps=steps
    if work_clock.start(adv,steps==nil) and not work_timer then
        work_timer=dfhack.timeout(1,'frames',work_frame)
    end
end


function reset_actor(owner)
    workshop_selection.reset()
    workshop_crafting.reset()
    art_editor.reset()
    fort_jobs.cancel_pending_native_workshops(owner)
    native_workshop.reset()
end

function pause_companion(book,adv)
    if book and book.companion_workshop then fort_jobs.pause_companion_workshop(book,adv) end
end

function restore(book,adv)
    if book.fort_job and book.fort_job.native_id and dfhack.isMapLoaded() and adv.job then
        return fort_jobs.pause(book,adv)
    end
end

function reset()
    reset_actor()
    if workshop_talk then workshop_talk.reset() end
    farm.reset()
    beekeeping.reset()
    ledger.reset()
end

function close()
    work_clock.stop()
    if work_timer then dfhack.timeout_active(work_timer,nil);work_timer=nil end
    work_ui.reset()
end

local reconcile_pending,last_region
function map_loaded()
    reconcile_pending=true
end

function update_map(adv)
    local map=df.global.world.map
    local region=('%d/%d/%d'):format(map.region_x,map.region_y,map.region_z)
    if (reconcile_pending or region~=last_region) and dfhack.maps.getTileBlock(adv.pos) and
            df.global.adventure.offload_timer==0 then
        reconcile_pending=false
        last_region=region
        local book=state()
        local job=book and book.fort_job
        local previous=job and job.structure
        local ok,err=pcall(ledger.reconcile,adv,nil,job)
        if not ok then dfhack.printerr(err)
        elseif job and job.structure~=previous then save() end
    end
    if reconcile_pending or region~=last_region or df.global.adventure.offload_timer~=0 then return end
    farm.update()
    beekeeping.update()
    ledger.flush_notices(adv)
end

function update_companion(book,adv)
    if book.companion_workshop then return fort_jobs.update_companion_workshop(book,adv) end
end

function show()
    work_ui.show('work')
end

overlays={work=work_ui.Toolbar,controls=work_controls.Controls,workshop=native_workshop.Panel,
    crafting=workshop_crafting.Crafting,art_editor=art_editor.Editor,felling=felling.Menu}
if workshop_talk then overlays.conversation=workshop_talk.Conversation end

local function release(book,adv)
    pause_work(adv)
    pause_companion(book,adv)
end

local function update_job(book,adv)
    local changed=feedback.completion(adv,book.fort_job,'You finished the job.')
    if adv then
        local progressed,message,completed=update_companion(book,adv)
        if completed then feedback.notify(adv,message) elseif message then feedback.show(message) end
        changed=progressed or changed
    end
    return changed
end

local function map_actions(rows,adv,book,context)
    for _,module in ipairs({'site_menu','dig_menu','furniture','beekeeping'}) do
        reqscript('internal/resident-contracts/'..module).add_rows(rows,adv,context.pos,context.open,context.back)
    end
end

hooks={pause_work=pause_work,begin_timed_work=begin_timed_work,map_actions=map_actions,bind=bind,actor_changed=reset_actor,restore=restore,release=release,
    map_loaded=map_loaded,map_tick=update_map,update=update_job,reset=reset,closed=close}
commands={work=show}
