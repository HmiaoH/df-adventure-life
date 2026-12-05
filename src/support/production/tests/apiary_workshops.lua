local function vector(items)
    return setmetatable({}, {__len=function() return #items end,
        __index=function(_,i) return items[i+1] end})
end

local I={LIQUID_MISC=1,DRINK=2,GLOB=3,TOOL=4,FIGURINE=5,AMULET=6,SCEPTER=7,
    CROWN=8,RING=9,EARRING=10,BRACELET=11}
local items,moves={},{}
local m=setmetatable({df={item_type=I,building_item_role_type={TEMP=1},
    item={find=function(id) return items[id] end},
    reaction_product_itemst={is_instance=function(_,value) return value.item_type~=nil end}},
    dfhack={items={getContainedItems=function(item) return item.contents or {} end,
        moveToGround=function(item,destination)
            moves[#moves+1]={item=item,destination=destination}
            item.flags.on_ground=true
            return true
        end}}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/apiary_workshops.lua','t',m))()

local function product(kind,container,flags)
    return {item_type=kind,product_to_container=container or '',flags=flags or {}}
end
local honey=product(I.LIQUID_MISC,'liquid container')
local cake=product(I.GLOB,nil,{PRESSED=true})
local mead=product(I.DRINK,'barrel/pot')
local wax=product(-1,nil,{CRAFTS=true})
local function products(code,...)
    return m.products{code=code,products=vector{...}}
end
local press=products('PRESS_HONEYCOMB',honey,cake)
assert(#press==2 and press[1]==I.LIQUID_MISC and press[2]==I.GLOB)
assert(not products('PRESS_HONEYCOMB',product(I.LIQUID_MISC),cake))
assert(not products('PRESS_HONEYCOMB',honey,product(I.GLOB)))
assert(products('MAKE_MEAD',mead)[1]==I.DRINK)
assert(not products('MAKE_MEAD',product(I.DRINK)))
assert(#products('MAKE_WAX_CRAFTS',wax)==7)
assert(not products('UNRELATED_PRESS',honey,cake))
assert(m.uses_raw_filter('MAKE_MEAD') and m.uses_raw_filter('MAKE_CLAY_HIVE') and not m.uses_raw_filter('UNRELATED_PRESS'))

local function item(id,kind)
    local value={id=id,flags={},getType=function() return kind end}
    items[id]=value
    return value
end
local jug,wrong_barrel,barrel=item(1,I.TOOL),item(2,I.TOOL),item(3,I.TOOL)
local spot={x=20,y=20,z=1}
local b={contained_items={{item=jug,use_mode=1},{item=barrel,use_mode=0}}}
local job={builtin_first=20,inputs={{id=1}}}
jug.contents={item(19,I.LIQUID_MISC),item(20,I.DRINK)}
wrong_barrel.contents={item(21,I.LIQUID_MISC)}
assert(not m.claim_container(job,b,spot,I.LIQUID_MISC) and #moves==0)
local honey_item=item(22,I.LIQUID_MISC)
jug.contents={honey_item}
assert(m.claim_container(job,b,spot,I.LIQUID_MISC) and #moves==1 and moves[1].item==jug)
assert(jug.contents[1]==honey_item and m.claim_container(job,b,spot,I.LIQUID_MISC) and #moves==1)

job.inputs={{id=1},{id=3}}
local mead_item=item(23,I.DRINK)
barrel.contents={mead_item}
assert(not m.claim_container(job,b,spot,I.DRINK) and #moves==1)
barrel.flags.in_inventory=true
assert(m.claim_container(job,b,spot,I.DRINK) and barrel.contents[1]==mead_item and #moves==1)
assert(m.input_name('MAKE_MEAD','barrel/pot')=='Empty barrel or non-absorbing food pot')
print('Native apiary products keep liquids in the selected vessels and collect only new outputs.')
