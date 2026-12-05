local function vector(values)
    return setmetatable({}, {__len=function() return #values end,__index=function(_,i) return values[i+1] end,
        __ipairs=function()
            return function(_,i) i=i+1; if values[i+1] then return i,values[i+1] end end,nil,-1
        end})
end

local I={INSTRUMENT=1,TOOL=2,BAR=3,THREAD=4,CLOTH=5,POWDER_MISC=6,WOOD=7,BOULDER=8}
local B={Workshop=1,Furnace=2}
local instruments={
    [3]={name='bells',pieces=vector{{index=25},{index=26}}},
    [4]={name='flute',pieces=vector{}},
    [5]={name='lost design',pieces=vector{}},
}
local function reaction(index,product_type,subtype,kind,stations,items,fuel)
    local kinds,custom={},{}
    for i in ipairs(stations) do kinds[i],custom[i]=kind,-1 end
    return {index=index,products=vector{{item_type=product_type,item_subtype=subtype,probability=100}},
        building={type=vector(kinds),subtype=vector(stations),custom=vector(custom)},
        reagents=vector(items),flags={FUEL=fuel}}
end

local function ingredient(kind,quantity,name,subtype)
    return {item_type=kind,item_subtype=subtype or -1,quantity=quantity,name=name,flags={},contains=vector{}}
end

local sand=ingredient(I.POWDER_MISC,150,'Sand powder')
sand.flags.IN_CONTAINER=true
local bag=ingredient(-1,1,'Sand-containing item')
bag.flags.PRESERVE_REAGENT=true
bag.contains=vector{0}

local reactions=vector{
    reaction(10,I.INSTRUMENT,3,B.Workshop,{0},{ingredient(I.TOOL,1,'Bell body',25),
        ingredient(I.TOOL,2,'Bell handle',26)}),
    reaction(11,I.TOOL,25,B.Workshop,{1,2},{ingredient(I.BAR,300,'Copper bars')},true),
    reaction(12,I.TOOL,25,B.Furnace,{0},{ingredient(I.BOULDER,1,'Clay boulders')},true),
    reaction(13,I.TOOL,26,B.Workshop,{3},{ingredient(I.WOOD,1,'Logs')}),
    reaction(14,I.INSTRUMENT,4,B.Workshop,{0},{ingredient(I.WOOD,1,'Logs')}),
    reaction(15,I.INSTRUMENT,4,B.Furnace,{0},{sand,bag},true),
}
local env=setmetatable({require=function()
    return {call_with_string=function(ingredient,method,index)
        assert(method=='getDescription' and index>=10)
        return ingredient.name
    end}
end,
df={
    item_type=I,building_type=B,
    workshop_type={[0]='Craftsdwarfs',[1]='MetalsmithsForge',[2]='MagmaForge',[3]='Carpenters',
        attrs={[0]={name="Craftsdwarf's Workshop"},[1]={name="Metalsmith's Forge"},
            [2]={name='Magma Forge'},[3]={name="Carpenter's Workshop"}}},
    furnace_type={[0]='Kiln',attrs={[0]={name='Kiln'}}},
    reaction_reagent_itemst={is_instance=function(_,r) return r.item_type~=nil end},
    reaction_product_itemst={is_instance=function(_,r) return r.item_type~=nil end},
    global={world={raws={reactions={reactions=reactions}}}},
},
dfhack={items={getSubtypeDef=function(kind,subtype)
    assert(kind==I.INSTRUMENT)
    return instruments[subtype]
end}}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/instrument_recipes.lua','t',env))()

local function flatten(rows)
    local result={}
    for i,row in ipairs(rows) do result[i]=(' '):rep(row.indent)..row.text end
    return table.concat(result,'\n')
end

assert(flatten(env.describe(3))==[[
Instrument recipe: bells
Assemble at
  Craftsdwarf's Workshop
  1 x Bell body
    Make at
      Metalsmith's Forge
      Magma Forge
      2 x Copper bars
      Fuel at non-magma furnaces.
    Or make at
      Kiln
      1 x Clay boulders
      Fuel required.
  2 x Bell handle
    Make at
      Carpenter's Workshop
      1 x Logs]])
assert(flatten(env.describe(4))==[[
Instrument recipe: flute
Make at
  Craftsdwarf's Workshop
  1 x Logs
Or make at
  Kiln
  Required container: Sand-containing item
    1 x Sand powder
  Fuel required.]])
assert(flatten(env.describe(5))=='Instrument recipe: lost design\nInstrument recipe unavailable.')
print('Instrument recipes retain native products, component nesting, alternatives and material amounts.')
