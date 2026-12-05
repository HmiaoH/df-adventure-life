-- The forecast and farm progress must agree on growth at season boundaries.
local day,season=1200,100800
local open_ground='BIOME_GRASSLAND_TEMPERATE'
local under_ground='BIOME_SUBTERRANEAN_WATER'
local turnip={growdur=12,flags={SPRING=true,[open_ground]=true},
    material_defs={type={seed=420,basic_mat=421},idx={seed=0,basic_mat=0}}}
local mushroom={growdur=18,flags={AUTUMN=true,WINTER=true,[under_ground]=true},
    material_defs={type={seed=420,basic_mat=421},idx={seed=1,basic_mat=1}}}
local raws={[0]=turnip,[1]=mushroom}
local SEEDS=4
local item={getType=function() return SEEDS end,mt=420,mi=1}
local env=setmetatable({df={item_type={SEEDS=SEEDS},
    plant_raw_flags={_last_item=1,[0]=open_ground,[1]=under_ground}},
    dfhack={matinfo={decode=function(mt,mi)
        if type(mt)=='table' then mt,mi=mt.mt,mt.mi end
        return {type=mt,index=mi,plant=raws[mi]}
    end}},
    reqscript=function() return {TICKS_PER_SEASON=season,TICKS_PER_GROWTH=100} end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/crop_calendar.lua','t',env))()
local crops=env
assert(crops.raw_for_seed(item)==mushroom)
assert(crops.raw_for_material(420,0)==turnip and crops.raw_for_material(421,0)==nil)
local ground={subterranean=false}
local cave={subterranean=true}
assert(crops.can_sow(turnip,ground,0) and not crops.can_sow(turnip,cave,0))
assert(not crops.can_sow(turnip,ground,1) and crops.can_sow(mushroom,cave,3))

local spring=crops.forecast(turnip,season-day)
assert(spring.above and not spring.below and #spring.seasons==1 and spring.seasons[1]=='Spring')
assert(spring.sow==season-day and spring.mature==season)
local age,spoiled,finish=crops.progress(turnip,spring.sow,spring.mature)
assert(age==12 and not spoiled and finish==spring.mature)

local too_late=crops.forecast(turnip,season-day+1)
assert(too_late.sow==4*season and too_late.mature==4*season+day)
local _,withered=crops.progress(turnip,season-day+1,season+1)
assert(withered,'reaching the season boundary before maturing kills a spring-only crop')
local autumn=crops.forecast(mushroom,3*season-60)
assert(not autumn.above and autumn.below and table.concat(autumn.seasons,',')=='Autumn,Winter')
assert(autumn.sow==3*season-60 and autumn.mature==3*season-60+1800)
local _,survives=crops.progress(mushroom,autumn.sow,autumn.mature)
assert(not survives,'growth can span two allowed seasons')
print('Crop calendar aligns real seed materials, growing conditions and seasonal harvest forecasts.')
