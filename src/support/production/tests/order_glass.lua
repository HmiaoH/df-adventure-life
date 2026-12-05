local B,F,I,J={Furnace=1,Workshop=2},{GlassFurnace=1,MagmaGlassFurnace=2},
    {BAR=0,BAG=31,BOX=29,POWDER_MISC=69},{MakeFlask=121,MakeGoblet=122,MakeRawGlass=81}
local function furnace(sub)
    return {id=sub,getType=function()return B.Furnace end,getSubtype=function()return sub end,
        getBuildStage=function()return 3 end,getMaxBuildStage=function()return 3 end}
end
local ordinary,magma=furnace(F.GlassFurnace),furnace(F.MagmaGlassFurnace)
local function material(index,job)
    return {button={material=index,matgloss=-1,jobtype=job or J.MakeGoblet}}
end
local bearing,deleted=1<<23,false
local env=setmetatable({df={building_type=B,furnace_type=F,item_type=I,job_type=J,builtin_mats={COAL=7},
    building={find=function(id) return ({ordinary,magma})[id] end},job_item={new=function()
        return {flags1={whole=bearing},delete=function(self) assert(self.flags1.sand_bearing);deleted=true end}
    end}},dfhack={matinfo={find=function(s) assert(s=='GLASS_GREEN');return {type=3,index=-1} end,
        decode=function(item) return item.material end},items={getOwner=function(item)return item.owner end,
        getContainer=function(item)return item.container end,getContainedItems=function(item)return item.contents end}}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/order_glass.lua','t',env))()
assert(deleted)
local function inputs()
    return { {quantity=1,flags1=bearing}, {quantity=1,flags1=0,item_type=I.BAR,mat_type=7} }
end
local normal,green=assert(env.template(nil,ordinary,material(3),inputs()))
assert(normal[1].primary and normal[1].sand and normal[2].fuel and green.mt==3 and green.mi==-1 and green.count==3)
assert(not env.template(nil,ordinary,material(4),inputs()))
assert(not env.template(nil,ordinary,material(3,J.MakeRawGlass),inputs()))
assert(not env.template(nil,magma,material(3),inputs()))
assert(not env.template(nil,furnace(F.GlassFurnace),material(3),inputs()))
local magma_inputs,more=assert(env.template(nil,magma,material(3,J.MakeFlask),{inputs()[1]}))
assert(#magma_inputs==1 and magma_inputs[1].sand and not magma_inputs[1].fuel and more.count==3)
local wrong_fuel=inputs()
wrong_fuel[2].mat_type=0
assert(not env.template(nil,ordinary,material(3),wrong_fuel) and not wrong_fuel[1].sand)

local player,other={id=1},{id=2}
local function item(id,typ,n,sand)
    return {id=id,flags={},world_data_id=-1,specific_refs={},contents={},
        getType=function()return typ end,getStackSize=function()return n end,getTotalDimension=function()return n*150 end,
        isSandBearing=function()return sand end,getMagic=function()end,
        material={inorganic={flags={SOIL_SAND=sand}}}}
end
local bag=item(10,I.BAG,1,true)
local tan,yellow=item(11,I.POWDER_MISC,2,true),item(12,I.POWDER_MISC,1,true)
bag.contents={tan,yellow}
tan.container,yellow.container=bag,bag
local parts=assert(env.sand_parts(normal[1],bag,player))
assert(#parts==2 and parts[1].id==tan.id and parts[1].n==2 and parts[2].id==yellow.id and parts[2].n==1)
assert(parts[1].container==bag.id and parts[2].container==bag.id and parts[1].role=='raw' and parts[2].role=='raw')
assert(#bag.contents==2 and tan.container==bag and yellow.container==bag)
assert(not env.sand_parts(normal[1],item(13,I.BAG,1,false),player))
assert(not env.sand_parts(normal[1],item(14,I.BOX,1,true),player))
yellow.flags.in_job=true
assert(not env.sand_parts(normal[1],bag,player) and #bag.contents==2 and tan.container==bag)
yellow.flags.in_job=false
local backpack=item(15,I.BAG,1,false)
bag.container=backpack
backpack.owner=other
assert(not env.sand_parts(normal[1],bag,player))
backpack.owner=player
assert(env.sand_parts(normal[1],bag,player))
bag.contents={tan,tan}
assert(not env.sand_parts(normal[1],bag,player))
bag.contents={tan,yellow}
yellow.material.inorganic.flags.SOIL_SAND=false
assert(not env.sand_parts(normal[1],bag,player))
print('Green glass orders match native furnace fuel and keep every real sand stack separate from the original bag.')
