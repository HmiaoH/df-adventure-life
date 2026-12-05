-- A wheelbarrow publishes native pickup options without moving its cargo.
local function pos(x,y,z)
    local p={x=x,y=y,z=z or 1}
    function p:assign(value) self.x,self.y,self.z=value.x,value.y,value.z end
    return p
end
local function same(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end
local function adjacent(a,b)
    return a.z==b.z and math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))==1
end
local adv={pos=pos(3,4)}
local busy,leading,free=false,false,2
local created,objects=0,{}
local function item(id,location,owner,flags)
    local result={id=id,pos=location,parent=owner,flags=flags or {},contents={}}
    objects[id]=result
    return result
end
local cart=item(1,pos(4,4),nil,{on_ground=true})
local light=item(2,nil,cart)
local heavy=item(3,nil,cart)
local in_job=item(4,nil,cart,{in_job=true})
local nested=item(5,nil,light)
local elsewhere=item(6,nil,nil)
cart.contents={light,heavy,in_job,nested,elsewhere}
light.contents={nested}
local libs={
    handcart={is_ground_cart=function(value) return value==cart and value.flags.on_ground end,
        hands_busy=function() return busy end},
    hands={free_hands=function() return free end,led_animal=function() return leading end,
        light_pickup=function(value) return value==light end},
    map_position={same=same,adjacent=adjacent,copy=function(value) return pos(value.x,value.y,value.z) end},
}
local env=setmetatable({df={item={find=function(id) return objects[id] end},
    adventure_environment_take_item_from_containerst={new=function()
        created=created+1
        return {player_pos=pos(),target_pos=pos()}
    end}},
    dfhack={items={getContainedItems=function(value) return value.contents end,
        getContainer=function(value) return value.parent end}},
    reqscript=function(path) return assert(libs[path:match('[^/]+$')],path) end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/cart_cargo.lua','t',env))()
local rows=env.take_rows(adv,cart)
assert(#rows==2 and created==0)
local light_row=assert(rows[1].native_slot(adv))
local heavy_row=assert(rows[2].native_slot(adv))
assert(created==2 and light_row.item==light and heavy_row.item==heavy)
assert(light_row.container==cart and same(light_row.player_pos,adv.pos) and same(light_row.target_pos,cart.pos))
assert(rows[1].native_slot(adv,light_row) and not rows[1].native_slot(adv,heavy_row))
assert(light.parent==cart and #cart.contents==5 and nested.parent==light)

busy=true
assert(#env.take_rows(adv,cart)==0 and not rows[1].native_slot(adv,light_row))
busy=false
leading=true
assert(#env.take_rows(adv,cart)==1 and not rows[2].native_slot(adv,heavy_row))
free=1
assert(#env.take_rows(adv,cart)==0 and not rows[1].native_slot(adv,light_row))
leading=false
assert(#env.take_rows(adv,cart)==2)
adv.pos=pos(7,9)
assert(#env.take_rows(adv,cart)==0 and not rows[1].native_slot(adv,light_row))
adv.pos=pos(4,4)
cart.pos=pos(4,3)
assert(not rows[1].native_slot(adv,light_row))
cart.pos=pos(4,4)
light.parent=nil
assert(#env.take_rows(adv,cart)==1 and not rows[1].native_slot(adv,light_row))
objects[heavy.id]=nil
assert(not rows[2].native_slot(adv,heavy_row))
print('Wheelbarrow native pickup checks direct cargo, hand use, location and stale rows.')
