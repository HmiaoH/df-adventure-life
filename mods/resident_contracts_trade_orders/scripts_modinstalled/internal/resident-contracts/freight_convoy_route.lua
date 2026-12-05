-- Translate world-region journeys into the same absolute tiles the local map and fast travel use.
--@ module=true
local economy=reqscript('internal/resident-contracts/adventure_economy')
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local traffic=reqscript('internal/resident-contracts/adventure_economy_traffic')
local roads=reqscript('internal/resident-contracts/shop_roads')
local REGION=16*48
local paths,buildings={},nil

function near_block(x,y,player_x,player_y)
    return math.max(math.abs(math.floor(x/16)-player_x),math.abs(math.floor(y/16)-player_y))<=2
end

local function distance(a,b)
    local x,y=math.abs(a.x-b.x),math.abs(a.y-b.y)
    return math.max(x,y)+0.41421356237*math.min(x,y)
end

local function line(parts)
    local spans,total={},0
    for i=2,#parts do
        local length=distance(parts[i-1],parts[i])
        if length>0 then
            spans[#spans+1]={from=parts[i-1],to=parts[i],start=total,finish=total+length}
            total=total+length
        end
    end
    return {spans=spans,length=total}
end

local function native_construction(id)
    if not buildings then
        buildings={}
        for _,building in ipairs(df.global.world.world_data.constructions.list) do buildings[building.id]=building end
    end
    return buildings[id]
end

local function fine_path(link,home,dest)
    local building=link and link.construction and native_construction(link.construction)
    if not building then return end
    local points={}
    for _,square in ipairs(building.square_obj) do
        for i,x in ipairs(square.embark_x) do
            local y=square.embark_y[i]
            if x>=0 and x<16 and y and y>=0 and y<16 then
                local next_point={x=(square.region_pos.x*16+x)*48+24,y=(square.region_pos.y*16+y)*48+24}
                local last=points[#points]
                if not last or distance(last,next_point)>0 then
                    if last and math.max(math.abs(last.x-next_point.x),math.abs(last.y-next_point.y))>48 then return end
                    points[#points+1]=next_point
                end
            end
        end
    end
    if #points<2 then return end
    if distance(home,points[1])+distance(dest,points[#points])>
            distance(home,points[#points])+distance(dest,points[1]) then
        local reverse={}
        for i=#points,1,-1 do reverse[#reverse+1]=points[i] end
        points=reverse
    end
    table.insert(points,1,home)
    points[#points+1]=dest
    return line(points)
end

local function journey(s,home,dest)
    if s.lr_id then return end
    local world=economy.get_state()
    local link=world and ledger.route(world,s.source,s.dest)
    if not link or not link.construction then return end
    local key=('%d/%d/%d'):format(s.source,s.dest,link.construction)
    if paths[key]==nil then paths[key]=fine_path(link,home,dest) or false end
    return paths[key]
end

-- An army ID in historical whereabouts can outlive the army or its member.
-- Confirm the nemesis in the native roster before using its block coordinate.
local function native_army(shipment)
    local hfid=shipment.members and shipment.members[1] or shipment.projection and shipment.projection.hfid
    local hf=hfid and df.historical_figure.find(hfid)
    local w=hf and hf.info and hf.info.whereabouts
    local army=w and w.army_id>=0 and df.army.find(w.army_id)
    if not army or army.id==shipment.road_army or army.id==df.global.adventure.player_army_id or
            army.pos.x<0 or army.pos.y<0 then return end
    for _,member in ipairs(army.members) do
        if member.nemesis_id==hf.nemesis_id then return army end
    end
end

function dock_bounds(dock,site)
    if not dock or not dock.building or not site then return end
    for _,b in ipairs(site.realization and site.realization.buildings or {}) do
        if b.id==dock.building and not (b.flags.abandoned or b.flags.ruined or b.flags.cz_ruined) and
                b.min_x>=0 and b.min_y>=0 and b.max_x>=b.min_x and b.max_y>=b.min_y and
                b.max_x<(site.global_max_x-site.global_min_x+1)*48 and b.max_y<(site.global_max_y-site.global_min_y+1)*48 then
            local x,y=site.global_min_x*48,site.global_min_y*48
            return {x1=x+b.min_x,y1=y+b.min_y,x2=x+b.max_x,y2=y+b.max_y,
                z=b.added_abs_el_z>-1000000 and b.added_abs_el_z or nil}
        end
    end
end

function stop_point(s,site)
    local dock=s.dock
    if dock and dock.absolute then return dock.absolute end
    local area=dock_bounds(dock,site)
    if area then return {x=(area.x1+area.x2)//2,y=(area.y1+area.y2)//2,z=area.z} end
    if dock and dock.x and dock.y then return dock end
    return s.market_tile or roads.site_center(site)
end

function position(shipment,now)
    local source,destination=df.world_site.find(shipment.source),df.world_site.find(shipment.dest)
    if not source or not destination then return end
    local home,dest=roads.site_center(source),roads.site_center(destination)
    if shipment.home_arrival then return home.x,home.y end
    if shipment.phase=='staying' then
        local anchor=stop_point(shipment,destination)
        return anchor.x,anchor.y
    end
    local army=native_army(shipment)
    if army then return army.pos.x*16+8,army.pos.y*16+8,army.id end
    local fraction=traffic.progress(shipment,now)
    if fraction==0 then return home.x,home.y end
    if fraction==1 then return dest.x,dest.y end
    local precise=journey(shipment,home,dest)
    if precise and precise.length>0 then
        local point=fraction*precise.length
        for _,span in ipairs(precise.spans) do
            if point<=span.finish then
                local portion=(point-span.start)/(span.finish-span.start)
                return span.from.x+(span.to.x-span.from.x)*portion,span.from.y+(span.to.y-span.from.y)*portion
            end
        end
    end
    local wx,wy=economy.shipment_position(shipment,now)
    if not wx then return end
    -- The economy's coarse waypoints are world-region indices. Correct the
    -- regional center offset continuously so routes begin/end at real sites.
    local function coord(axis,region)
        local from=home[axis]-(source.pos[axis]+0.5)*REGION
        local to=dest[axis]-(destination.pos[axis]+0.5)*REGION
        return (region+0.5)*REGION+from+(to-from)*fraction
    end
    return coord('x',wx),coord('y',wy)
end

function reset()
    paths,buildings={},nil
end
