-- Give DF's Adventure encounter loader the original offloaded nemeses and their unit chunks.
--@ module=true
local utils=require('utils')
local economy=reqscript('internal/resident-contracts/adventure_economy')
local route=reqscript('internal/resident-contracts/freight_convoy_route')
local tracker=reqscript('internal/resident-contracts/tracker')
local sites=reqscript('internal/resident-contracts/world_sites')
local station=reqscript('internal/resident-contracts/freight_station')
local time=reqscript('internal/resident-contracts/world_time')

local function block(pos)
    local world=df.global.world.world_data
    local x,y=pos.x//768,pos.y//768 -- sixteen world squares of 48 SMM blocks each
    if x<0 or y<0 or x>=(world.world_width+15)//16 or y>=(world.world_height+15)//16
            or pos.z<0 or pos.z>5 then return end
    local plane=world.region_block[pos.z]
    local column=plane and plane[x]
    return column and column:_displace(y)
end

local function contains(army,nemid)
    for _,member in ipairs(army.members) do
        if member.nemesis_id==nemid then return true end
    end
end

local function roster(s)
    local ids={}
    for i,hfid in ipairs(s.members) do ids[i]=hfid end
    local record=s.projection
    if record then
        if ids[1] and ids[1]~=record.hfid then ids[0]=ids[1] end
        ids[1]=record.hfid
        for i,row in pairs(record.crew or {}) do ids[tonumber(i)]=row.hfid end
    end
    return ids
end

local function offloaded(hfid,source,dest)
    local figure=df.historical_figure.find(hfid)
    local nem=figure and figure.died_year<0 and df.nemesis_record.find(figure.nemesis_id)
    local state=figure and figure.info and figure.info.whereabouts
    if not nem or nem.figure~=figure or nem.unit or nem.save_file_id<0 or nem.member_idx<0 then return end
    if state then
        local army=state.army_id>=0 and df.army.find(state.army_id)
        if army and contains(army,nem.id) then return end
        if state.site_id>=0 and state.site_id~=source and state.site_id~=dest then return end
    end
    return nem
end

local function add_army(pos,region)
    local army=df.army:new()
    army.id=df.global.army_next_id
    df.global.army_next_id=army.id+1
    army.controller_id,army.current_army_tracking_info_id=-1,-1
    army.hidden_sr_ind,army.hidden_fl_ind=-1,-1
    army.travel_rate=16
    army.pos:assign(pos)
    army.last_pos:assign(pos)
    df.global.world.armies.all:insert('#',army)
    region.army:insert('#',army)
    return army
end

local function add_member(army,nem)
    local hf=nem.figure
    if not hf.info then hf.info=df.historical_figure_info:new() end
    if not hf.info.whereabouts then hf.info.whereabouts=df.state_profilest:new() end
    local state=hf.info.whereabouts
    local site=state.site_id>=0 and df.world_site.find(state.site_id)
    if site then utils.erase_sorted(site.populace.nemesis,nem.id) end
    army.members:insert('#',{new=df.army_nemesisst,nemesis_id=nem.id,mount_nemid=-1,
        section_master_acid=-1,section_index=-1,travel_rate=16})
    state.state=df.whereabouts_type.army_died -- IN_ARMY in DF's symbols
    state.army_id,state.site_id=army.id,-1
    state.abs_smm_x,state.abs_smm_y=army.pos.x,army.pos.y
    state.flags.XY_LOCATION_SMM_LEVEL=true
    state.year,state.year_tick=df.global.cur_year,df.global.cur_year_tick
end

local function move(army,pos,destination)
    if army.pos.x==pos.x and army.pos.y==pos.y and army.pos.z==pos.z then return end
    local old=block(army.pos)
    if not old then return end
    if old~=destination then
        for i,a in ipairs(old.army) do
            if a.id==army.id then old.army:erase(i);break end
        end
        destination.army:insert('#',army)
    end
    army.last_pos:assign(army.pos)
    army.pos:assign(pos)
    for _,member in ipairs(army.members) do
        local nem=df.nemesis_record.find(member.nemesis_id)
        local w=nem and nem.figure and nem.figure.info and nem.figure.info.whereabouts
        if w and w.army_id==army.id then w.abs_smm_x,w.abs_smm_y=pos.x,pos.y end
    end
end

local function detach(list,army)
    local matches={}
    for i,a in ipairs(list) do if a==army then matches[#matches+1]=i end end
    for i=#matches,1,-1 do list:erase(matches[i]) end
end

local function company_travel(army,s)
    if army.flags.player or #army.squads>0 then return false end
    local c=army.controller
    if not c then return true end
    -- DF can give our newly staged, unled group an automatic trip back to
    -- its old site. Real missions carry a commander, task, section or owner.
    if c.goal~=df.army_controller_goal_type.MOVE_TO_SITE or c.site_id~=s.source and c.site_id~=s.dest then return false end
    local visit=c.data.goal_move_to_site
    return visit and visit.goal_hfid<0 and visit.goal_ent_id<0 and visit.goal_epp_id<0 and visit.goal_ab_id<0
        and visit.reason<0 and #visit.camp_profile==0 and c.id==army.controller_id and c.entity_id<0 and c.parent_id<0 and c.master_id==c.id
        and c.master_hf<0 and c.commander_hf<0 and c.origin_task_id<0 and c.origin_plot_id<0
        and #c.activity_id==0 and #c.assigned_squads==0 and #c.assigned_epp_entity_id==0 and #c.section_type==0
end

-- Only retire an encounter army we allocated, still containing precisely
-- this dispatch's people. A native force which took command keeps its roster.
local function register_site(s,site,point,settling)
    local ids=roster(s)
    local army=s.road_army and df.army.find(s.road_army)
    if army then
        if not company_travel(army,s) then return end
        local expected={}
        for _,hfid in pairs(ids) do
            local hf=df.historical_figure.find(hfid)
            if hf then expected[hf.nemesis_id]=true end
        end
        for _,member in ipairs(army.members) do
            if not expected[member.nemesis_id] then return end
        end
    end
    for _,hfid in pairs(ids) do
        local hf=df.historical_figure.find(hfid)
        local nem=hf and df.nemesis_record.find(hf.nemesis_id)
        if nem and nem.unit and dfhack.units.isActive(nem.unit) then
            local at=sites.local_site(nem.unit)
            if not at or at.id~=site.id then return false end
        end
    end
    for _,hfid in pairs(ids) do
        local hf=df.historical_figure.find(hfid)
        local nem=hf and hf.died_year<0 and df.nemesis_record.find(hf.nemesis_id)
        local w=hf and hf.info and hf.info.whereabouts
        if nem and w and (army and w.army_id==army.id or w.army_id<0 and
                (w.site_id<0 or w.site_id==s.source or w.site_id==s.dest)) then
            local old=w.site_id>=0 and df.world_site.find(w.site_id)
            if old and old.id~=site.id then utils.erase_sorted(old.populace.nemesis,nem.id) end
            utils.insert_sorted(site.populace.nemesis,nem.id)
            w.state,w.site_id,w.army_id=settling and df.whereabouts_type.settler or df.whereabouts_type.visitor,site.id,-1
            w.abs_smm_x,w.abs_smm_y=point.x//16,point.y//16
            w.cz_id,w.cz_bld_num=-1,-1
            w.flags.XY_LOCATION_SMM_LEVEL=true
            w.flags.XY_LOCATION_IN_SUL=false
            w.year,w.year_tick=df.global.cur_year,df.global.cur_year_tick
        end
    end
    if army then
        local region=block(army.pos)
        if region then detach(region.army,army) end
        for _,entity in ipairs(df.global.world.entities.all) do detach(entity.armies,army) end
        detach(df.global.adventure.world_debug_army,army)
        detach(df.global.world.armies.all,army)
        -- The native controller has its own lifetime and can be present in
        -- the game's controller registry after this encounter has disbanded.
        army.controller,army.controller_id=nil,-1
        army:delete()
    end
    s.road_army=nil
    return true
end

function home(s)
    if not s.road_army and not s.projection then return end
    local site=df.world_site.find(s.source)
    if site then
        return register_site(s,site,{x=(site.global_min_x+site.global_max_x+1)*24,
            y=(site.global_min_y+site.global_max_y+1)*24},true)
    end
end

function arrive(s)
    if s.docked_crew then return end
    local site=df.world_site.find(s.dest)
    if not site then return end
    if not s.dock then
        local job=s.kind=='freight' and economy.job(s.job_id)
        s.dock=job and job.dock and job.dock.delivery or station.dock(site)
    end
    if register_site(s,site,route.stop_point(s,site),false) then
        s.docked_crew=true
        economy.save()
    end
end

local function stage(s,now,px,py)
    if s.home_arrival and s.crew_home then return end
    if s.phase=='staying' then arrive(s);return end
    local ax,ay,external=route.position(s,now)
    if not ax or external then return end
    local owned=s.road_army and df.army.find(s.road_army)
    if owned and not company_travel(owned,s) then return end
    if not owned and not route.near_block(ax,ay,px,py) then return end
    local pos={x=math.floor(ax/16),y=math.floor(ay/16),z=0}
    local region=block(pos)
    if not region then return end
    if owned then move(owned,pos,region) end
    for _,hfid in pairs(roster(s)) do
        local nem=offloaded(hfid,s.source,s.dest)
        if nem then
            if not owned then
                owned=add_army(pos,region)
                s.road_army=owned.id
            end
            if not contains(owned,nem.id) then add_member(owned,nem) end
            economy.save()
        end
    end
end

function update()
    local a=df.global.adventure
    if not tracker.travelling(a) or a.travel_not_moved~=0 then return end
    local army=df.army.find(a.player_army_id)
    if not army or army.pos.z~=0 then return end
    local now=time.now()
    for _,s in ipairs(economy.shipments()) do stage(s,now,army.pos.x,army.pos.y) end
end
