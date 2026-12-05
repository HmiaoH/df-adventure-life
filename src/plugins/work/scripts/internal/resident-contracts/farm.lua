--@ module=true
local buildings=require('dfhack.buildings')
local trade=reqscript('internal/resident-contracts/trade')
local calendar=reqscript('internal/resident-contracts/calendar')
local crops=reqscript('internal/resident-contracts/crop_calendar')
local positions=reqscript('internal/resident-contracts/map_position')
local ok_feedback,feedback=pcall(reqscript,'internal/resident-contracts/feedback')
if not ok_feedback or not feedback or not feedback.show then feedback={show=function()end} end
local ok_ledger,ledger=pcall(reqscript,'internal/resident-contracts/structure_ledger')
if not ok_ledger or not ledger or not ledger.record_farm then
    ledger={record_farm=function()end,begin=function()end,observe=function()end,capture=function()end,
        complete=function()end,cancel=function()end}
end
local B,I,M=df.building_type,df.item_type,df.tiletype_material
local floor=df.tiletype_shape.FLOOR
local permanent=df.building_item_role_type.PERM
local ticks_per_season,ticks_per_growth_unit=calendar.TICKS_PER_SEASON,calendar.TICKS_PER_GROWTH
local now,season_at,growable=calendar.now,crops.season_at,crops.raw_for_seed
local state_key='resident-contracts/farms/v1'
local state,last_clock,last_region

local function same(a,b)
    return a.x==b.x and a.y==b.y and a.z==b.z
end

local function local_actor(adv)
    return adv and dfhack.isMapLoaded() and dfhack.maps.getTileBlock(adv.pos)
end

local function terrain(pos)
    local t=dfhack.maps.getTileType(pos)
    local des,occ=dfhack.maps.getTileFlags(pos)
    local attr=t and df.tiletype.attrs[t]
    if not attr or not des or attr.shape~=floor or des.hidden or des.flow_size>0 then return end
    local mat=attr.material
    if mat==M.SOIL or mat==M.GRASS_LIGHT or mat==M.GRASS_DARK or mat==M.GRASS_DRY or mat==M.GRASS_DEAD then
        return des,occ
    end
    local mud=dfhack.matinfo.find('MUD')
    local block=mud and dfhack.maps.getTileBlock(pos)
    for _,event in ipairs(block and block.block_events or {}) do
        if df.block_square_event_material_spatterst:is_instance(event) and event.mat_type==mud.type and
                event.mat_index==mud.index and event.amount[pos.x%16][pos.y%16]>0 then
            return des,occ
        end
    end
end

function validate_site(adv,pos,w,h,own_plot)
    if not local_actor(adv) then return nil,'Return to the local map first.' end
    if not pos or pos.z~=adv.pos.z then return nil,'Choose a building site on your current level.' end
    w,h=w or 1,h or 1
    if math.type(w)~='integer' or math.type(h)~='integer' or w<1 or h<1 or w>31 or h>31 then
        return nil,'Choose a farm plot no larger than 31 by 31 tiles.'
    end
    for x=pos.x,pos.x+w-1 do
        for y=pos.y,pos.y+h-1 do
            local p={x=x,y=y,z=pos.z}
            local designation=terrain(p)
            if not designation then return nil,'Farm plots need uncovered soil or a muddy floor.' end
            local existing=dfhack.buildings.findAtTile(p)
            if existing and existing~=own_plot then
                return nil,'Clear the building area and stand beside it.'
            end
        end
    end
    return true
end

local function plot_matches(plot,pos,w,h)
    return plot and plot:getType()==B.FarmPlot and plot.z==pos.z and plot.x1==pos.x and plot.y1==pos.y and
        plot.x2==pos.x+(w or 1)-1 and plot.y2==pos.y+(h or 1)-1
end

-- Place the native plot without letting DF run its ConstructBuilding job.
-- The returned plot stays at stage 0 so the plugin's own work can drive it.
local function place_plot(pos,w,h)
    local plot=buildings.constructBuilding{type=B.FarmPlot,pos=pos,width=w,height=h,items={},full_rectangle=true}
    if not plot then return nil,'Could not place the farm plot.' end
    local job=plot.jobs[0]
    if not job or not dfhack.job.removeJob(job) then
        dfhack.buildings.deconstruct(plot)
        return nil,'Could not complete the farm plot.'
    end
    for season=0,3 do plot.plant_id[season]=-1 end
    plot:setBuildStage(0)
    return plot
end

-- Instant helper kept for tests and tools. The player-facing path uses
-- advance_plot below and never skips the native stages.
function construct(adv,pos,w,h)
    local valid,reason=validate_site(adv,pos,w,h)
    if not valid then return nil,reason end
    w,h=w or 1,h or 1
    if adv.pos.x<pos.x-1 or adv.pos.x>pos.x+w or adv.pos.y<pos.y-1 or adv.pos.y>pos.y+h then
        return nil,'Stand beside the farm plot to build it.'
    end
    local ground=ledger.capture(pos,w,h)
    local plot,why=place_plot(pos,w,h)
    if not plot then return nil,why end
    plot:setBuildStage(plot:getMaxBuildStage())
    dfhack.buildings.completeBuild(plot)
    ledger.record_farm(adv,plot,pos,w,h,ground)
    return plot
end

function validate_unfinished(job,adv,pos)
    local plot=job and job.structure and df.building.find(job.structure)
    if not plot or not plot_matches(plot,pos,job.w,job.h) or
            plot:getBuildStage()>=plot:getMaxBuildStage() then
        return nil,'The unfinished farm plot is no longer available.'
    end
    return validate_site(adv,pos,job.w,job.h,plot)
end

-- Create the plot once, then map the job's remaining work onto the native
-- build stages. Remaining work is saved in book.fort_job, so stopping and
-- continuing resumes at the same stage instead of restarting the plot.
function advance_plot(job,adv,pos,elapsed)
    local plot=job.structure and df.building.find(job.structure)
    if plot and not plot_matches(plot,pos,job.w,job.h) then plot=nil end
    if not plot then
        if job.structure then return nil,'The unfinished farm plot is no longer available.' end
        local valid,reason=validate_site(adv,pos,job.w,job.h)
        if not valid then return nil,reason end
        local ground=ledger.capture(pos,job.w,job.h)
        plot,reason=place_plot(pos,job.w,job.h)
        if not plot then return nil,reason end
        job.structure=plot.id
        ledger.begin(job,adv,plot,pos,job.w,job.h,ground)
    end
    local maximum=plot:getMaxBuildStage()
    local remaining=math.max(0,(job.remaining or 0)-elapsed)
    local stage=maximum>0 and (job.total-remaining)*maximum//job.total or maximum
    if stage>maximum then stage=maximum end
    if stage>plot:getBuildStage() then
        plot:setBuildStage(stage)
    end
    job.work_stage=stage
    if remaining==0 then
        if plot:getBuildStage()<maximum then plot:setBuildStage(maximum) end
        dfhack.buildings.completeBuild(plot)
        df.global.world.reindex_pathfinding=true
        ledger.complete(job,plot)
        job.structure=nil
    else
        ledger.observe(job,plot)
    end
    job.remaining=remaining
    return true
end

-- Cancel releases the exact plot this job created. A completed plot is left
-- alone; an unfinished one is deconstructed at stage 0 so DF can remove it.
function release_plot(job)
    local plot=job and job.structure and df.building.find(job.structure)
    if not plot then job.structure=nil;return true end
    local local_pos=positions.localize(job.target)
    if not plot_matches(plot,local_pos,job.w,job.h) then return false end
    if plot:getBuildStage()>=plot:getMaxBuildStage() then
        ledger.complete(job,plot)
        job.structure=nil
        return true,'already_completed'
    end
    local stage=plot:getBuildStage()
    plot:setBuildStage(0)
    if not dfhack.buildings.deconstruct(plot) then
        plot:setBuildStage(stage)
        return false
    end
    job.structure=nil
    df.global.world.reindex_pathfinding=true
    return true
end

local function finished(plot)
    return plot and plot:getType()==B.FarmPlot and plot:getBuildStage()==plot:getMaxBuildStage()
end

function at(adv,pos)
    if not local_actor(adv) or not pos or pos.z~=adv.pos.z then return end
    local des=dfhack.maps.getTileFlags(pos)
    if not des or des.hidden then return end
    local plot=dfhack.buildings.findAtTile(pos)
    if finished(plot) and math.abs(pos.x-adv.pos.x)<=1 and math.abs(pos.y-adv.pos.y)<=1 then return plot end
end

local function available(adv,item)
    if not item or item:getStackSize()<1 then return false end
    local f=item.flags
    if f.removed or f.garbage_collect or f.in_job or f.hidden or f.forbid or f.rotten or f.artifact or f.in_building then return false end
    local owner=dfhack.items.getOwner(item)
    return not owner or owner.id==adv.id
end

local function supplies(adv)
    local all,seen={},{}
    local function add(item)
        if not available(adv,item) or seen[item.id] then return end
        seen[item.id]=true
        all[#all+1]=item
        return true
    end
    local function ground(item)
        if not add(item) then return end
        for _,child in ipairs(dfhack.items.getContainedItems(item)) do ground(child) end
    end
    for _,item in ipairs(trade.inventory(adv)) do add(item) end
    local block=dfhack.maps.getTileBlock(adv.pos)
    for _,id in ipairs(block.items) do
        local item=df.item.find(id)
        if item and item.flags.on_ground and same(item.pos,adv.pos) then ground(item) end
    end
    return all
end

local function data()
    if not state then state=dfhack.persistent.getWorldData(state_key,{seeds={},fertilized={}}) end
    return state
end

local function save()
    dfhack.persistent.saveWorldData(state_key,state)
end

function reset()
    state,last_clock,last_region=nil,nil,nil
end

local function crop_at(plot,pos)
    for _,contained in ipairs(plot.contained_items) do
        local item=contained.item
        if item and not item.flags.removed and same(pos,item.pos) and
                (item:getType()==I.SEEDS or item:getType()==I.PLANT) then return item end
    end
end

local function stored_seed(plot,record,pos)
    local seed=df.item.find(record.seed)
    if not seed or seed.flags.removed or seed.flags.garbage_collect or seed:getType()~=I.SEEDS or
            seed.mat_index~=record.crop or seed:getStackSize()~=1 then return end
    for _,contained in ipairs(plot.contained_items) do
        if contained.item==seed and same(seed.pos,pos) then return seed end
    end
    if record.restored_plot==plot.id and seed.flags.on_ground and not seed.flags.in_building and
            not seed.flags.in_job and not seed.flags.forbid and not seed.flags.hidden and
            (same(seed.pos,pos) or seed.pos.z==plot.z and seed.pos.x==plot.centerx and seed.pos.y==plot.centery) and
            not crop_at(plot,pos) then
        local owner=dfhack.items.getOwner(seed)
        if (owner and owner.id or -1)==(record.owner or -1) and
                dfhack.items.moveToBuilding(seed,plot,permanent) then
            seed.pos:assign(pos)
            return seed
        end
    end
end

local function detach_crop(crop,destination)
    -- Farm crops use the permanent role for display. DFHack treats the
    -- in_building flag as construction material until it is cleared.
    local fixed=crop.flags.in_building
    crop.flags.in_building=false
    local ok
    if destination then ok=dfhack.items.moveToGround(crop,destination)
    else ok=dfhack.items.remove(crop) end
    if not ok then crop.flags.in_building=fixed end
    return ok
end

local function release_legacy_crops(plot)
    local ripe={}
    for _,slot in ipairs(plot.contained_items) do
        local item=slot.item
        if item and item:getType()==I.PLANT and not item.flags.in_job and not item.flags.removed and
                item.pos.z==plot.z and item.pos.x>=plot.x1 and item.pos.x<=plot.x2 and
                item.pos.y>=plot.y1 and item.pos.y<=plot.y2 then
            ripe[#ripe+1]=item
        end
    end
    for _,item in ipairs(ripe) do detach_crop(item,positions.copy(item.pos)) end
end

local function discard(items)
    for _,item in ipairs(items) do dfhack.items.remove(item) end
end

local function mature(adv,pos,seed,raw,fertilizer)
    local defs=raw.material_defs
    local made=dfhack.items.createItem(adv,I.PLANT,-1,defs.type.basic_mat,defs.idx.basic_mat)
    if #made~=1 then discard(made); return false end
    local plant=made[1]
    local count=1+math.min(4,math.max(0,seed.planting_skill//3))
    count=count+fertilizer
    plant:setStackSize(count)
    if not dfhack.items.moveToGround(plant,pos) or not detach_crop(seed) then discard(made);return end
    return plant
end

local function local_position(record)
    local map=df.global.world.map
    return {x=record.x-map.region_x*48,y=record.y-map.region_y*48,z=record.z-map.region_z}
end

local function record_position(record,pos)
    local map=df.global.world.map
    record.x,record.y,record.z=pos.x+map.region_x*48,pos.y+map.region_y*48,pos.z+map.region_z
end

local function checked_position(record)
    local pos=local_position(record)
    if dfhack.maps.getTileBlock(pos) then return pos end
end

local function lost(record,text)
    if record.state~='lost' then
        record.state='lost'
        record.lost=now()
        if not record.notified then
            record.notified=true
            feedback.show(text)
        end
    end
end

local function claim_plot(record)
    local pos=checked_position(record)
    if not pos then return end
    local plot=dfhack.buildings.findAtTile(pos)
    if finished(plot) and plot.id==record.plot then return plot end
    if finished(plot) and ledger.recognizes_farm and ledger.recognizes_farm(record.plot,plot) then
        record.restored_plot=plot.id
        record.plot=plot.id
        local m=df.global.world.map
        record.plot_x,record.plot_y,record.plot_z=plot.x1+m.region_x*48,plot.y1+m.region_y*48,plot.z+m.region_z
        return plot,true
    end
end

local function fertilizer_season(record,tick)
    if record.season_native then return record.season_native,false end
    local current=tick//ticks_per_season
    local first=calendar.from_clock(record.season*ticks_per_season)//ticks_per_season
    local last=calendar.from_clock((record.season+1)*ticks_per_season-1)//ticks_per_season
    -- Legacy fertilizer stored an entire season in the internal clock. If
    -- that interval includes the current native season, keep verified work.
    return math.max(first,math.min(current,last)),true
end

local function expire_fertilizer(tick,ledger)
    local changed=false
    local season=tick//ticks_per_season
    for id,record in pairs(ledger.fertilized) do
        local plot,reclaimed=claim_plot(record)
        if plot then
            local applied,migrated=fertilizer_season(record,tick)
            if migrated then record.season_native=applied end
            changed=changed or migrated or reclaimed
            if season>applied then
                plot.current_fertilization=0
                ledger.fertilized[id]=nil
                changed=true
            elseif reclaimed and record.amount then
                plot.current_fertilization=math.min(record.amount,plot.max_fertilization)
                plot.last_season=season_at(tick)
            elseif migrated then
                plot.last_season=applied%4
            end
        end
    end
    return changed
end

local function ready_at(record,pos)
    local plant=df.item.find(record.produce)
    return plant and plant:getType()==I.PLANT and not plant.flags.removed and not plant.flags.garbage_collect
        and plant.flags.on_ground and same(plant.pos,pos) and plant:getStackSize()>0
end

local function fertility(records,plot,finish,tick)
    local season=(finish-1)//ticks_per_season
    for _,record in pairs(records.fertilized) do
        if record.plot==plot.id or ledger.recognizes_farm and ledger.recognizes_farm(record.plot,plot) then
            if fertilizer_season(record,tick)~=season then return 0 end
            local maximum=plot.max_fertilization
            local amount=record.amount or plot.current_fertilization
            return maximum>0 and math.min(2,2*amount//maximum) or 0
        end
    end
    return season==tick//ticks_per_season and plot.max_fertilization>0
        and math.min(2,2*plot.current_fertilization//plot.max_fertilization) or 0
end

local function crop_timing(record,seed,raw,pos,tick)
    local invalid=record.sown_native~=nil and (type(record.sown_native)~='number' or record.sown_native<0)
    local changed=invalid
    if invalid then
        -- An earlier migration could persist the clock offset as a date.
        -- The recorded internal sowing stamp is still available.
        record.sown_native,record.migration_credit=nil,nil
    end
    if not record.sown_native then
        if not record.migration_credit then
            local civil=calendar.from_clock(record.sown)
            local projected=math.max(0,math.min(tick,civil))
            local _,spoiled=crops.progress(raw,projected,tick)
            if not spoiled then
                record.sown_native=projected
            else
                local observed=math.max(0,seed.grow_counter)
                if invalid then observed=math.min(observed,(tick-projected)//ticks_per_growth_unit) end
                record.migration_credit=math.min(raw.growdur,observed)
            end
            changed=true
        end
        if not record.sown_native then
            -- The old clock could have allowed this planting in the wrong
            -- season. Keep only the progress the physical seed has made.
            local des=terrain(pos)
            if not des or not crops.can_sow(raw,des,season_at(tick)) then return nil,nil,nil,changed end
            record.sown_native=tick
            changed=true
        end
    end
    local credit=record.migration_credit or 0
    local growth=credit>0 and {growdur=raw.growdur-credit,flags=raw.flags} or raw
    local age,spoiled,finish=crops.progress(growth,record.sown_native,tick)
    return age+credit,spoiled,finish,changed
end

function update()
    if not dfhack.isMapLoaded() then return end
    local adv=dfhack.world.getAdventurer()
    if not local_actor(adv) then return end
    local map=df.global.world.map
    local region=('%d/%d/%d'):format(map.region_x,map.region_y,map.region_z)
    local tick=now()
    if last_region==region and last_clock and tick>=last_clock and tick-last_clock<ticks_per_growth_unit then return end
    local native_tick=calendar.native_now()
    if last_region~=region and ledger.loaded_farms then
        for _,plot in ipairs(ledger.loaded_farms()) do release_legacy_crops(plot) end
    end
    last_region,last_clock=region,tick
    local ledger=data()
    local changed=false
    for id,record in pairs(ledger.seeds) do
        local pos=checked_position(record)
        if pos and record.state=='ready' then
            if not ready_at(record,pos) then ledger.seeds[id]=nil;changed=true end
        elseif pos then
            local plot,reclaimed=claim_plot(record)
            if reclaimed then changed=true end
            local seed=plot and stored_seed(plot,record,pos)
            if not plot or not seed then
                changed=changed or record.state~='lost'
                lost(record,'The planted crop here is gone.')
            else
                if record.state=='lost' then
                    record.state,record.lost,record.notified='sown',nil,nil
                    changed=true
                end
                local raw=growable(seed)
                if raw then
                    local age,spoiled,finish,migrated=crop_timing(record,seed,raw,pos,native_tick)
                    changed=changed or migrated
                    if spoiled then
                        if detach_crop(seed) then
                            ledger.seeds[id]=nil
                            changed=true
                            feedback.show('A crop withered as the season changed.')
                        end
                    elseif age then
                        -- Use the world calendar so time spent traveling and sleeping
                        -- counts even though Adventure does not run fortress farm jobs.
                        -- The engine can also change the item's counter
                        -- during travel or reload. Keep the plant display
                        -- aligned with the same calendar used by forecasts.
                        seed.grow_counter=math.min(age,raw.growdur)
                        if age>=raw.growdur then
                            local plant=mature(adv,pos,seed,raw,fertility(ledger,plot,finish,native_tick))
                            if plant then
                                record.state,record.produce='ready',plant.id
                                changed=true
                                feedback.show('A crop has ripened and is ready to pick up.')
                            end
                        end
                    end
                end
            end
        end
    end
    for id,record in pairs(ledger.seeds) do
        if record.state=='lost' and record.lost and tick-record.lost>28*1200 then
            ledger.seeds[id]=nil;changed=true
        end
    end
    if expire_fertilizer(native_tick,ledger) or changed then save() end
end

local function potash(item)
    if item:getType()~=I.BAR then return false end
    local mat=dfhack.matinfo.find('POTASH')
    return mat and item:getActualMaterial()==mat.type and item:getActualMaterialIndex()==mat.index
end

local function working_plot(adv,pos)
    local plot=at(adv,pos)
    if not plot then return nil,'Stand on or beside the selected farm tile.' end
    if dfhack.units.isDead(adv) or adv.counters.stunned>0 or adv.counters.unconscious>0 or
            adv.counters.webbed>0 or adv.counters.suffocation>0 then
        return nil,'You cannot work in your current condition.'
    end
    if adv.status2.limbs_grasp_count<=0 then return nil,'You need a working hand.' end
    if adv.job.current_job then return nil,'You are already doing another job.' end
    return plot
end

local function planting_conditions(plot,pos)
    if crop_at(plot,pos) then return nil,'This tile already has a crop.' end
    for _,record in pairs(data().seeds) do
        if record.state=='ready' and ready_at(record,pos) then
            return nil,'Pick up the ripe crop before sowing here again.'
        end
    end
    local des=terrain(pos)
    if not des then return nil,'Farm plots need uncovered soil or a muddy floor.' end
    return des,season_at(calendar.native_now())
end

local function options_for(adv,plot,pos,action)
    local predicate,missing
    if action=='plant' then
        local des,season=planting_conditions(plot,pos)
        if not des then return {},season end
        predicate=function(item)
            local raw=growable(item)
            return raw and crops.can_sow(raw,des,season)
        end
        missing='Bring seeds that grow here in this season.'
    elseif action=='fertilize' then
        if plot.max_fertilization<=0 or plot.current_fertilization>=plot.max_fertilization then
            return {},'This farm plot is already fully fertilized.'
        end
        predicate=potash
        missing='Bring a bar of potash.'
    else
        return {},'Select a farm action.'
    end
    local list={}
    for _,item in ipairs(supplies(adv)) do
        if predicate(item) then list[#list+1]=item end
    end
    return list,#list==0 and missing or nil
end

function actions(adv,pos)
    local plot=at(adv,pos)
    if not plot then return {} end
    update()
    local crop=crop_at(plot,pos)
    local rows={}
    if crop and crop:getType()==I.SEEDS then
        rows[#rows+1]={id='uproot',label='Uproot crop'}
    elseif planting_conditions(plot,pos) then
        rows[#rows+1]={id='plant',label='Plant seeds'}
    end
    if plot.current_fertilization<plot.max_fertilization then
        rows[#rows+1]={id='fertilize',label='Fertilize farm plot'}
    end
    return rows
end

function choices(adv,pos,action)
    local plot,why=working_plot(adv,pos)
    if not plot then return {},why end
    update()
    local items,reason=options_for(adv,plot,pos,action)
    local choices={}
    for _,item in ipairs(items) do
        choices[#choices+1]={id=item.id,label=dfhack.items.getReadableDescription(item)}
    end
    return choices,reason
end

local function sow(adv,plot,pos,item)
    local count=item:getStackSize()
    local seed=item
    if count>1 then
        seed=item:splitStack(1,true)
        if not seed then return nil,'Could not separate a seed from the stack.' end
        seed:categorize(true)
    end
    if not dfhack.items.moveToBuilding(seed,plot,permanent) then
        if seed~=item then dfhack.items.remove(seed);item:setStackSize(count) end
        return nil,'Could not plant the selected seed.'
    end
    seed.pos:assign(pos)
    seed.grow_counter=0
    seed.planting_skill=dfhack.units.getEffectiveSkill(adv,df.job_skill.PLANT)
    local tick=now()
    local native_tick=calendar.native_now()
    local raw=growable(seed)
    plot.plant_id[season_at(native_tick)]=raw.index
    local m=df.global.world.map
    local x1,y1=plot.x1 or pos.x,plot.y1 or pos.y
    local x2,y2=plot.x2 or x1,plot.y2 or y1
    local record={seed=seed.id,plot=plot.id,crop=raw.index,sown=tick,sown_native=native_tick,state='sown',
        plot_x=x1+m.region_x*48,plot_y=y1+m.region_y*48,plot_z=(plot.z or pos.z)+m.region_z,
        w=x2-x1+1,h=y2-y1+1,owner=(dfhack.items.getOwner(seed) or {}).id or -1}
    record_position(record,pos)
    data().seeds[tostring(seed.id)]=record
    save()
    return true,'You planted a seed.'
end

local function fertilize(plot,pos,item)
    local count=item:getStackSize()
    if count>1 then item:setStackSize(count-1)
    elseif not dfhack.items.remove(item) then return nil,'Could not use the selected potash.' end
    plot.current_fertilization=plot.current_fertilization+1
    local tick=now()
    local native_tick=calendar.native_now()
    plot.last_season=season_at(native_tick)
    local record={plot=plot.id,season=tick//ticks_per_season,season_native=native_tick//ticks_per_season,
        amount=plot.current_fertilization}
    record_position(record,pos)
    local records=data().fertilized
    for id,old in pairs(records) do if old.plot==plot.id then records[id]=nil end end
    records[tostring(plot.id)]=record
    save()
    return true,'You fertilized the farm plot with potash.'
end

function perform(adv,pos,action,item_id)
    local plot,why=working_plot(adv,pos)
    if not plot then return nil,why end
    update()
    if action=='uproot' then
        local crop=crop_at(plot,pos)
        if not crop or crop:getType()~=I.SEEDS then return nil,'There is no growing crop on this tile.' end
        local id=crop.id
        if not detach_crop(crop) then return nil,'Could not uproot the crop.' end
        data().seeds[tostring(id)]=nil
        save()
        return true,'You uprooted the crop.'
    end
    local items,reason=options_for(adv,plot,pos,action)
    for _,item in ipairs(items) do
        if item.id==item_id then
            if action=='plant' then return sow(adv,plot,pos,item) end
            return fertilize(plot,pos,item)
        end
    end
    return nil,reason or 'The selected material is no longer available.'
end
