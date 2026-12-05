--@ module=true
local copy_pos=reqscript('internal/resident-contracts/map_position').copy

function distance(a,b)
    return math.abs(a.x-b.x)+math.abs(a.y-b.y)+math.abs(a.z-b.z)*4
end

function origin()
    local m=df.global.world.map
    return {x=m.region_x*48,y=m.region_y*48,z=m.region_z}
end

function localize(pos,old_origin)
    if pos.x<0 or pos.y<0 or pos.z<0 then return pos end
    local m=origin()
    return {x=pos.x+old_origin.x-m.x,y=pos.y+old_origin.y-m.y,z=pos.z+old_origin.z-m.z}
end

function release_station(work)
    local h=work.hold
    if not h or not dfhack.isMapLoaded() then return end
    local u=df.unit.find(h.unit)
    local figure=work.worker_hf or work.worker
    if not u or u.hist_figure_id~=figure or not dfhack.units.isActive(u) then
        local hf=df.historical_figure.find(figure)
        if not hf or hf.died_year>=0 or (hf.unit_id>=0 and hf.unit_id~=h.unit)
            or (u and u.hist_figure_id~=figure) then work.hold=nil end
        return
    end
    local goal=localize(h.goal,h.origin)
    if u.idle_area_type==df.unit_station_type.Commander and distance(u.idle_area,goal)==0 then
        u.idle_area:assign(localize(h.idle,h.origin))
        u.idle_area_type=h.kind
        u.idle_area_threshold=h.threshold
    end
    if u.path.goal==df.unit_path_goal.SeekStation and distance(u.path.dest,goal)==0 then
        dfhack.units.setPathGoal(u,u.pos,df.unit_path_goal.None)
    end
    work.hold=nil
end

function station_worker(work,u,pos)
    -- Adventure companion orders set the idle station as well as the path.
    -- The next native AI update can overwrite a path goal on its own.
    if work.hold and work.hold.unit~=u.id then
        release_station(work)
        work.hold=nil
    end
    if not work.hold then
        work.hold={unit=u.id,kind=u.idle_area_type,threshold=u.idle_area_threshold,
            idle=copy_pos(u.idle_area),goal=copy_pos(pos),origin=origin()}
    end
    u.idle_area:assign(pos)
    u.idle_area_type=df.unit_station_type.Commander
    u.idle_area_threshold=0
    if distance(u.pos,pos)>0 and (u.path.goal~=df.unit_path_goal.SeekStation or distance(u.path.dest,pos)>0) then
        dfhack.units.setPathGoal(u,pos,df.unit_path_goal.SeekStation)
    end
end
