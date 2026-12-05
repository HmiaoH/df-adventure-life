--@ module=true
-- A workshop click has already inserted a real job. Keep it suspended while
-- the adventurer chooses its reagents, or release it when its picker closes.
local jobs=reqscript('internal/resident-contracts/fort_jobs')
local picker=reqscript('internal/resident-contracts/map_menu')
local feedback=reqscript('internal/resident-contracts/feedback')
local pending

local function editor()
    return reqscript('internal/resident-contracts/art_editor')
end

local function reagents()
    return reqscript('internal/resident-contracts/workshop_reagents')
end

local function actor_for(s)
    if not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return end
    local a=dfhack.world.getAdventurer()
    if not a or a.id~=s.actor or a.hist_figure_id~=s.owner then return end
    local b=dfhack.buildings.findAtTile(a.pos)
    if b and b.id==s.building then return a,b end
end

local function cancel(s,going_back)
    if pending~=s then return end
    pending=nil
    if s.return_to then reagents().dismiss(s) end
    if s.design_menu then s.design_menu.dismiss() end
    if dfhack.isMapLoaded() then picker.dismiss_choices(s) end
    if s.editing then editor().cancel(s) end
    jobs.cancel_native_workshop(s.handle)
    if s.on_close and not going_back then s.on_close() end
end

function reset()
    if pending then cancel(pending) end
end

function awaiting_picker()
    return pending~=nil and pending.page==0
end

local select_material,choose_handoff,choose_image,reopen_workshop
local function watch(s)
    if pending~=s then return end
    if not actor_for(s) then cancel(s);return end
    if s.return_to then reagents().sync() end
    if pending~=s then return end
    if not (s.return_to and reagents().is_active(s) or s.design_menu and s.design_menu.active() or
            picker.choices_active(s) or s.editing and editor().active(s)) then
        if s.return_to and not s.editing then reopen_workshop(s) else cancel(s) end
        return
    end
    dfhack.timeout(1,'frames',function() watch(s) end)
end

reopen_workshop=function(s)
    local adv,shop=actor_for(s)
    cancel(s,adv~=nil)
    if adv then
        if s.return_to then s.return_to();return end
        local _,why=reqscript('internal/resident-contracts/native_workshop').open(adv,shop)
        if why then feedback.show(why) end
    end
end

local function commit(s,a,leave_ready)
    local main=reqscript('resident-contracts')
    local adopt=leave_ready and jobs.prepare_companion_workshop or jobs.adopt_native_workshop
    local job,why=adopt(main.get_book(a),a,s.handle,s.picks)
    if not job then
        feedback.show(why)
        if s.return_to then reopen_workshop(s) else cancel(s) end
        return
    end
    pending=nil
    if s.on_close then s.on_close() end
    main.save()
    if leave_ready then
        feedback.show('Workshop job prepared. Ask a companion to take it in conversation.')
    else
        main.begin_timed_work(a)
    end
end

local function show_materials(s)
    if pending~=s then return end
    local a=actor_for(s)
    if not a then cancel(s);return end
    local plan=jobs.native_workshop_materials(a,s.handle,s.picks,not s.self_work)
    if plan.reason then
        if plan.tool and s.self_work and not s.return_to then
            feedback.show(plan.reason)
            choose_handoff(s,a)
        else
            feedback.show(plan.reason)
            if s.return_to then reopen_workshop(s) else cancel(s) end
        end
        return
    end
    if plan.complete then
        local artwork=s.handle.recipe and s.handle.recipe.artwork
        if artwork and not s.image_chosen then choose_image(s,a,artwork);return end
        if s.self_work then commit(s,a,false) else choose_handoff(s,a) end
        return
    end
    if not plan.options or #plan.options==0 then
        feedback.show(('Missing workshop material: %s.'):format(plan.name))
        if s.return_to then reopen_workshop(s) else cancel(s) end
        return
    end
    s.page=s.page+1
    local page,slot=s.page,plan.slot
    local function choose(id)
        if pending~=s or s.page~=page then return end
        s.picks[#s.picks+1]={slot=slot,id=id}
        select_material(s)
    end
    local function back()
        if pending~=s or s.page~=page then return end
        if s.self_work and not s.return_to and #s.picks==s.reagent_count then choose_handoff(s,a);return end
        if #s.picks>0 then table.remove(s.picks);select_material(s);return end
        reopen_workshop(s)
    end
    if s.return_to then
        local function leave()
            if pending==s and s.page==page then reopen_workshop(s) end
        end
        if not reagents().open(s,plan,s.handle.label or s.handle.recipe.label,choose,leave,
                function() cancel(s) end,function() return actor_for(s) end) then
            feedback.show('The native workshop job is unavailable.')
            reopen_workshop(s)
        end
        return
    end
    local heading=('Material needed: %s'):format(plan.name)
    local count=plan.remaining_count
    if plan.tool then heading=('Tool to keep: %s'):format(plan.name)
    elseif count and count>1 and count%1==0 then heading=('Material needed (%d): %s'):format(count,plan.name) end
    local rows={{text=heading,read_only=true}}
    for _,item in ipairs(plan.options) do
        local id=item.id
        local source=' (Carried)'
        if item.flags.on_ground then source=' (On the ground)'
        elseif plan.ground and plan.ground[id] then source=' (At the workshop)' end
        rows[#rows+1]={text=dfhack.items.getReadableDescription(item)..source,run=function() choose(id) end}
    end
    if not picker.open_choices(a,rows,back,s) then cancel(s) end
end

choose_image=function(s,a,artwork)
    s.page=s.page+1
    local page=s.page
    local function retry()
        if pending~=s or s.page~=page then return end
        s.editing=nil
        local actor=actor_for(s)
        if actor then choose_image(s,actor,artwork) else cancel(s) end
    end
    local function finish(spec)
        if pending~=s or s.page~=page then return end
        if spec and not jobs.workshop_artwork_available(spec) then
            feedback.show('No usable image is available for that subject.')
            retry()
            return
        end
        s.editing,s.image_chosen=nil,true
        s.handle.art_spec=spec
        select_material(s)
    end
    local function specify()
        if pending~=s or s.page~=page or s.editing then return end
        s.editing=true
        if not editor().open_native(a,'Specify image',finish,retry,s) then retry() end
    end
    local heading=artwork.choose_style and 'Choose a decoration style' or 'Choose an image for this job'
    local default=artwork.choose_style and 'Use the default decoration style' or 'Let the worker choose the image'
    local rows={{text='Specify image',run=specify},
        {text=default,run=function() if not s.editing then finish() end end}}
    local function back()
        if pending~=s or s.page~=page then return end
        if s.return_to then reopen_workshop(s);return end
        if #s.picks>0 then table.remove(s.picks);select_material(s)
        else reopen_workshop(s) end
    end
    if s.design_menu then
        if not s.design_menu.open(rows,heading,back) then reopen_workshop(s) end
    else
        table.insert(rows,1,{text=heading,read_only=true})
        if not picker.open_choices(a,rows,back,s) then cancel(s) end
    end
end

choose_handoff=function(s,a)
    if s.self_work then
        for i=#s.picks,s.reagent_count+1,-1 do s.picks[i]=nil end
    end
    s.self_work,s.reagent_count=false,#s.picks
    s.page=s.page+1
    local page=s.page
    local rows={{text='The workshop materials are selected.',read_only=true},
        {text='Do it myself',run=function()
            if pending~=s or s.page~=page then return end
            s.self_work=true
            select_material(s)
        end}, {text='Leave this job ready for a companion',run=function()
            if pending~=s or s.page~=page then return end
            local actor=actor_for(s)
            if actor then commit(s,actor,true) else cancel(s) end
        end}}
    local function back()
        if pending~=s or s.page~=page then return end
        if s.image_chosen then
            s.image_chosen=nil
            select_material(s)
        elseif #s.picks>0 then
            table.remove(s.picks)
            select_material(s)
        else reopen_workshop(s) end
    end
    if not picker.open_choices(a,rows,back,s) then cancel(s) end
end

select_material=function(s)
    local ok,err=pcall(show_materials,s)
    if not ok then
        cancel(s)
        dfhack.printerr(err)
        feedback.show('The native workshop job is unavailable.')
    end
end

function open(adv,building,handle,return_to,on_close,design_menu)
    if pending and pending.handle.id==handle.id and pending.building==building.id then return end
    reset()
    local s={actor=adv.id,owner=adv.hist_figure_id,building=building.id,handle=handle,picks={},page=0,
        return_to=return_to,on_close=on_close,design_menu=design_menu,self_work=return_to~=nil}
    pending=s
    -- DF finishes dispatching the old building sheet's mouse events before
    -- the new native option list can receive input through its own overlay.
    dfhack.timeout(1,'frames',function()
        if pending~=s then return end
        select_material(s)
        if pending==s then watch(s) end
    end)
end
