-- A saved world resolves reaction codes before DFHack gets its load callback.
-- Keep these identifiers and the native material/tool contracts stable.
local file=assert(io.open('raws/reaction_resident_contracts_field_wood.txt'))
local raw=file:read('*a')
file:close()
local expected={
    RC_CARVE_WOODEN_CUP='GOBLET:NONE',
    RC_CARVE_WOODEN_BOWL='TOOL:ITEM_TOOL_BOWL',
    RC_CARVE_WOODEN_FIGURINE='FIGURINE:NONE',
}
local blocks={}
for marker,code,start in raw:gmatch('()%[REACTION:([^%]]+)%]()') do
    blocks[#blocks+1]={code=code,start=start,marker=marker}
end
assert(#blocks==3)
for i,block in ipairs(blocks) do
    local body=raw:sub(block.start,blocks[i+1] and blocks[i+1].marker-1 or #raw)
    local output=assert(expected[block.code])
    expected[block.code]=nil
    for _,token in ipairs({'[REAGENT:wood:1:WOOD:NONE:NONE:NONE]',
            '[ANY_PLANT_MATERIAL]','[REAGENT:tool:1:NONE:NONE:NONE:NONE]','[PRESERVE_REAGENT][HAS_EDGE]',
            '[PRODUCT:100:1:'..output..':GET_MATERIAL_FROM_REAGENT:wood:NONE]',
            '[CATEGORY:RESIDENT_CONTRACTS_FIELD_WOOD]','[SKILL:WOODCRAFT]'}) do
        assert(body:find(token,1,true),block.code..': '..token)
    end
    assert(not body:find('[BUILDING:',1,true) and not body:find('[ADVENTURE_MODE_ENABLED]',1,true))
end
assert(next(expected)==nil)
print('Native field crafting raws: three stable codes, no workshop, material inheritance and retained blade passed.')

local function reaction(code)
    return {code=code,flags={ADVENTURE_MODE_ENABLED=true}}
end
local raws={reaction('RC_CARVE_WOODEN_CUP'),reaction('RC_CARVE_WOODEN_BOWL'),
    reaction('RC_CARVE_WOODEN_FIGURINE'),reaction('VANILLA')}
local adventure=false
local env=setmetatable({
    dfhack={isWorldLoaded=function()return true end,world={isAdventureMode=function()return adventure end}},
    df={global={world={raws={reactions={reactions=raws}}}}},
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/field_crafts.lua','t',env))()
env.hooks.map_loaded()
assert(raws[1].flags.ADVENTURE_MODE_ENABLED)
adventure=true
env.hooks.map_loaded()
env.hooks.map_loaded()
for i,r in ipairs(raws) do assert(r.flags.ADVENTURE_MODE_ENABLED==(i==4)) end
print('Adventure hides only the three legacy woodcarving reactions.')
