local oak='PLANT_MAT:OAK:WOOD'
local logs={}
local config,exists,adventure=true,true,true
local raws={{code='VANILLA',flags={ADVENTURE_MODE_ENABLED=true,AUTOMATIC=true}},
    {code='TAN_A_HIDE',flags={ADVENTURE_MODE_ENABLED=false}}}
local subtypes={
    {id='ITEM_TOOL_KNIFE_CARVING',skill_melee=3,skill_ranged=-1,attacks={{edged=true},{edged=false}}},
    {skill_melee=1,skill_ranged=-1,attacks={{edged=false}}},
    {skill_melee=1,skill_ranged=8,attacks={{edged=false}}},
    {skill_melee=2,skill_ranged=-1,attacks={{edged=false}}},
    {skill_melee=4,skill_ranged=-1,attacks={{edged=true}}},
    {skill_melee=5,skill_ranged=-1,attacks={{edged=true}}},
    {skill_melee=3,skill_ranged=-1,attacks={{edged=false}}},
}
local settings='/game/dfhack-config/resident-contracts/workshop-recipes.json'
local env=setmetatable({
    df={building_type={Workshop=1,Furnace=2},workshop_type={Carpenters=0,Tanners=1,Custom=3,Masons=4,Clothiers=5},
        furnace_type={Smelter=0,MagmaSmelter=1},item_type={TOOL=1,WEAPON=2},
        job_skill={HAMMER=1,MACE=2,AXE=4,MINING=5},
        job_type={ConstructBlocks=0,CustomReaction=1,SmeltOre=2,ConstructStatue=3,SewImage=4},
        building_def={find=function(id) if id==8 then return {code='MODDED_SHOP'} end end},
        global={world={raws={reactions={reactions=raws}}}}},
    dfhack={getDFPath=function() return '/game' end,
        filesystem={exists=function(path) assert(path==settings);return exists end},
        world={isAdventureMode=function() return adventure end},
        matinfo={find=function(token) if token==oak then return {type=419,index=3} end end},
        items={getSubtypeDef=function(_,subtype) return subtypes[subtype] end},
        printerr=function(message) logs[#logs+1]=message end},
    require=function(name)
        assert(name=='json')
        return {decode_file=function(path)
            assert(path==settings)
            if config==false then error('Malformed JSON') end
            return config
        end}
    end,
},{__index=_G})
env.reqscript=function(path)
    local module=setmetatable({},{__index=env})
    assert(loadfile('scripts/'..path..'.lua','t',module))()
    return module
end
assert(loadfile('scripts/internal/resident-contracts/workshop_rules.lua','t',env))()

local function station(kind,subtype,id)
    return {getType=function() return kind end,getSubtype=function() return subtype end,
        getCustomType=function() return id or -1 end}
end
local function item(kind,subtype,sharpness)
    return {getType=function() return kind end,getSubtype=function() return subtype end,
        getSharpness=function() return sharpness end}
end
local function built_in(job)
    return {button={jobtype=job}}
end
local function raw(code)
    return {button={jobtype=1},reaction=code}
end

local carpenters=station(1,0)
local tanners=station(1,1)
local smelter=station(2,0)
local magma=station(2,1)
local custom=station(1,3,8)
local blocks=built_in(0)
local ore=built_in(2)
local blocks_rule={building='Workshop',subtype='Carpenters',job='ConstructBlocks',
    materials={['1']=2,['2']={material=oak},['3']={material=oak,count=4}},output_count=5}
config={version=1,rules={blocks_rule,
    {building='Workshop',subtype='Carpenters',tools={'EDGE'},materials={['4']=1},output_count=3},
    {building='Workshop',subtype='Carpenters',reaction='OTHER',tools={},materials={}},
    {building='Workshop',subtype='Tanners',reaction='TAN_A_HIDE',tools={'EDGE'}},
    {building='Workshop',subtype='Tanners',reaction='VANILLA',tools={'BLUNT'}},
    {building='Furnace',subtype='Smelter',job='SmeltOre',tools={'BLUNT'}},
    {building='Workshop',subtype='Custom',custom='MODDED_SHOP',job='ConstructBlocks',output_count=2}}}
assert(env.reload())
local rule=assert(env.for_recipe(blocks,carpenters))
assert(rule.tools[1]=='EDGE' and rule.output_count==5 and rule.materials['1']==2)
assert(rule.materials['2'].material==oak and rule.materials['2'].count==nil)
assert(rule.materials['3'].material==oak and rule.materials['3'].count==4 and not rule.materials['4'])
local defaults=env.for_recipe(ore,carpenters)
assert(defaults.tools[1]=='EDGE' and defaults.output_count==3 and defaults.materials['4']==1)
local cleared=env.for_recipe(raw('OTHER'),carpenters)
assert(#cleared.tools==0 and not next(cleared.materials) and cleared.output_count==3)
assert(env.for_recipe(raw('TAN_A_HIDE'),tanners).tools[1]=='EDGE')
assert(not env.for_recipe(raw('VANILLA'),tanners))
assert(not env.for_recipe(built_in(1),tanners))
assert(env.for_recipe(ore,smelter).tools[1]=='BLUNT' and not env.for_recipe(ore,magma))
assert(env.for_recipe(blocks,custom).output_count==2 and not env.for_recipe(blocks,station(1,3,9)))
assert(not env.for_recipe(blocks,tanners))
assert(env.for_recipe(built_in(3),station(1,4)).tools[1]=='HAMMER')
assert(env.for_recipe(built_in(4),station(1,5)).tools[1]=='CARVING_KNIFE')
assert(not env.for_recipe(raw('MAKE_CLAY_STATUE'),station(2,3)))
adventure=false
assert(not env.for_recipe(blocks,carpenters))
adventure=true

assert(env.matches_tool('EDGE',item(1,1,100)))
assert(env.matches_tool('CARVING_KNIFE',item(1,1,100)))
assert(not env.matches_tool('CARVING_KNIFE',item(1,1,0)))
assert(not env.matches_tool('CARVING_KNIFE',item(2,1,100)))
assert(not env.matches_tool('EDGE',item(1,1,0)))
assert(not env.matches_tool('BLUNT',item(2,1,100)))
assert(env.matches_tool('HAMMER',item(2,2,0)) and env.matches_tool('BLUNT',item(2,2,0)))
assert(not env.matches_tool('BLUNT',item(2,3,0)))
assert(env.matches_tool('BLUNT',item(2,4,0)) and not env.matches_tool('HAMMER',item(2,4,0)))
assert(env.matches_tool('AXE',item(2,5,100)) and env.matches_tool('PICK',item(2,6,100)))
assert(not env.matches_tool('BLUNT',item(2,7,0)) and not env.matches_tool('BLUNT',item(3,2,0)))
assert(env.tool_label('BLUNT')=='Blunt tool' and not env.tool_label('UNSUPPORTED'))

config.rules[1].materials['2']={material='MISSING:MATERIAL'}
local ok,message=env.reload()
assert(not ok and message:find(settings,1,true) and message:find('unknown material token'))
assert(not env.for_recipe(blocks,carpenters) and #logs==1)
assert(not env.reload() and #logs==1)
config.rules[1].materials['2']={count=1}
assert(env.reload() and env.for_recipe(blocks,carpenters).materials['2'].count==1)
config.rules={blocks_rule,blocks_rule}
ok,message=env.reload()
assert(not ok and message:find('duplicates an earlier rule'))
config=false
assert(not env.reload() and #logs==3)
exists=false
assert(env.reload() and not env.for_recipe(blocks,carpenters) and #logs==3)
print('Adventure workshop rules scope, material restrictions, tools and reload OK')
