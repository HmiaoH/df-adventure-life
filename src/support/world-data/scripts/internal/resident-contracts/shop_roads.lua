-- Adventure shop routes from the native world construction paths.
--@ module=true
local graph

local function key(x,y) return x..'/'..y end
local function adjacent(a,b)
    return math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))==1
end

function build(constructions,squares_at)
    local nodes,by_world,road_cells={}, {}, {}
    local function cell(x,y)
        local id=key(x,y)
        if not nodes[id] then
            local node={x=x,y=y,id=id,links={}}
            nodes[id]=node
            local region=key(x//16,y//16)
            by_world[region]=by_world[region] or {}
            by_world[region][#by_world[region]+1]=node
        end
        return nodes[id]
    end
    local function link(first,last)
        first.links[last.id]=true
        last.links[first.id]=true
    end
    for _,construction in ipairs(constructions) do
        local kind=construction:getType()
        if kind==df.world_construction_type.ROAD or kind==df.world_construction_type.TUNNEL then
            local cells={}
            road_cells[construction.id]=cells
            local previous
            for _,square in ipairs(construction.square_obj) do
                local region=square.region_pos
                for i,x in ipairs(square.embark_x) do
                    local y=square.embark_y[i]
                    if x>=0 and x<16 and y and y>=0 and y<16 then
                        local next_cell=cell(region.x*16+x,region.y*16+y)
                        cells[next_cell.id]=next_cell
                        if previous and adjacent(previous,next_cell) then link(previous,next_cell) end
                        previous=next_cell
                    else previous=nil end
                end
            end
        end
    end
    for _,construction in ipairs(constructions) do
        if squares_at and construction:getType()==df.world_construction_type.BRIDGE then
            for i,x in ipairs(construction.square_pos.x) do
                local y=construction.square_pos.y[i]
                for _,square in ipairs(y and squares_at(x,y) or {}) do
                    local road=road_cells[square.road_id]
                    if road and square.construction_id==construction.id then
                        for index,local_x in ipairs(square.embark_x) do
                            local local_y=square.embark_y[index]
                            if local_x>=0 and local_x<16 and local_y and local_y>=0 and local_y<16 then
                                local node=cell(x*16+local_x,y*16+local_y)
                                for dx=-1,1 do
                                    for dy=-1,1 do
                                        local neighbor=road[key(node.x+dx,node.y+dy)]
                                        if neighbor and neighbor.id~=node.id then link(node,neighbor) end
                                    end
                                end
                                road[node.id]=node
                            end
                        end
                    end
                end
            end
        end
    end
    return {nodes=nodes,by_world=by_world}
end

local function anchors(network,site)
    local found={}
    for x=site.global_min_x//16,site.global_max_x//16 do
        for y=site.global_min_y//16,site.global_max_y//16 do
            for _,node in ipairs(network.by_world[key(x,y)] or {}) do
                if node.x>=site.global_min_x and node.x<=site.global_max_x and node.y>=site.global_min_y and
                        node.y<=site.global_max_y then found[#found+1]=node end
            end
        end
    end
    table.sort(found,function(a,b) return a.id<b.id end)
    return found
end

-- The world path records one series of points per construction. Follow only
-- neighbouring recorded points or shared intersections between paths.
function departures(network,site)
    local queue,previous={},{}
    for _,node in ipairs(anchors(network,site)) do
        queue[#queue+1]=node
        previous[node.id]=false
    end
    local head=1
    while queue[head] do
        local node=queue[head]
        head=head+1
        local next_ids={}
        for next_id in pairs(node.links) do next_ids[#next_ids+1]=next_id end
        table.sort(next_ids)
        for _,next_id in ipairs(next_ids) do
            if previous[next_id]==nil then
                previous[next_id]=node.id
                queue[#queue+1]=network.nodes[next_id]
            end
        end
    end
    return previous
end

local function town_leg(node,pos)
    return math.abs(node.x*48+24-pos.x)+math.abs(node.y*48+24-pos.y)
end

function measure(network,previous,destination,from,to)
    local best
    for _,target in ipairs(anchors(network,destination)) do
        if previous[target.id]~=nil then
            local end_cell=target
            local fine,regions=0,0
            local node=target
            while previous[node.id] do
                local prior=network.nodes[previous[node.id]]
                if node.x//16~=prior.x//16 or node.y//16~=prior.y//16 then regions=regions+1 end
                fine=fine+1
                node=prior
            end
            local from_leg,to_leg=town_leg(node,from),town_leg(end_cell,to)
            local ticks=fine*50+from_leg+to_leg
            if fine>0 and (not best or ticks<best.ticks) then
                best={fine=fine,regions=regions,from_leg=from_leg,to_leg=to_leg,ticks=ticks}
            end
        end
    end
    return best
end

function reset() graph=nil end

function network()
    if not graph then
        local constructions=df.global.world.world_data.constructions
        graph=build(constructions.list,function(x,y)
            local found={}
            if x>=0 and y>=0 and x<constructions.width and y<constructions.height then
                for _,square in ipairs(constructions.map[x]:_displace(y).square) do
                    if square:getType()==df.world_construction_square_type.BRIDGE then found[#found+1]=square end
                end
            end
            return found
        end)
    end
    return graph
end

function site_center(site)
    return {x=(site.global_min_x+site.global_max_x+1)*24,y=(site.global_min_y+site.global_max_y+1)*24}
end
