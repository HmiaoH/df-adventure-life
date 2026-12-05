local enum={ROAD=0,TUNNEL=1,BRIDGE=2}
local env=setmetatable({df={world_construction_type=enum}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/shop_roads.lua','t',env))()

local function site(x,y)
    return {global_min_x=x,global_max_x=x,global_min_y=y,global_max_y=y}
end

local function native_path(id,kind,points)
    local result={id=id,square_obj={},getType=function() return kind end}
    for _,p in ipairs(points) do
        local square=result.square_obj[#result.square_obj]
        if not square or square.region_pos.x~=p.x//16 or square.region_pos.y~=p.y//16 then
            square={region_pos={x=p.x//16,y=p.y//16},embark_x={},embark_y={}}
            result.square_obj[#result.square_obj+1]=square
        end
        square.embark_x[#square.embark_x+1]=p.x%16
        square.embark_y[#square.embark_y+1]=p.y%16
    end
    return result
end

local points={}
for x=15,154 do points[#points+1]={x=x,y=15} end
points[#points+1]={x=154,y=16}
local road=native_path(90,enum.ROAD,points)
local start,finish=site(15,15),site(154,16)
local network=env.build{road}
local path=env.departures(network,start)
local record=assert(env.measure(network,path,finish,env.site_center(start),env.site_center(finish)))
assert(record.fine==140 and record.regions==10 and record.ticks==7000)

local near=site(156,16)
local outlier=native_path(91,enum.ROAD,{{x=156,y=16},{x=157,y=16}})
network=env.build{road,outlier}
assert(not env.measure(network,env.departures(network,start),near,env.site_center(start),env.site_center(near)))

local bridge={id=92,getType=function() return enum.BRIDGE end,square_pos={x={9},y={1}}}
network=env.build({road,outlier,bridge},function(x,y)
    assert(x==9 and y==1)
    return {{road_id=90,construction_id=92,embark_x={155%16},embark_y={0}}}
end)
-- Bridge ownership is tied to its road, not a near crossing on another road.
assert(not env.measure(network,env.departures(network,start),near,env.site_center(start),env.site_center(near)))
local bridged=site(155,16)
assert(env.measure(network,env.departures(network,start),bridged,env.site_center(start),env.site_center(bridged)).fine==140)
print('Shop routes use native fine-path segments, world crossings, and explicitly linked bridges.')
