-- Coordinates shared by local map interactions.
--@ module=true

function copy(pos)
    return {x=pos.x,y=pos.y,z=pos.z}
end

function same(a,b)
    return a and b and a.x==b.x and a.y==b.y and a.z==b.z
end

function adjacent(a,b)
    return a.z==b.z and not same(a,b)
        and math.abs(a.x-b.x)<=1 and math.abs(a.y-b.y)<=1
end

-- Absolute local-tile coordinates stay the same when the same place is loaded
-- from a different map anchor. Region tiles are 48 by 48 local tiles.
function absolute(pos)
    local m=df.global.world.map
    return {x=m.region_x*48+pos.x,y=m.region_y*48+pos.y,z=m.region_z+pos.z}
end

function localize(abs)
    local m=df.global.world.map
    return {x=abs.x-m.region_x*48,y=abs.y-m.region_y*48,z=abs.z-m.region_z}
end

function footprint(building)
    if not building then return end
    return {x=building.x1,y=building.y1,z=building.z,
        w=building.x2-building.x1+1,h=building.y2-building.y1+1}
end
