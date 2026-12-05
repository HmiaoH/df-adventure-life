-- Planting and forecasts use the same world raws and native calendar.
-- Calendar inputs use calendar.native_now(), not saved scheduler timestamps.
--@ module=true
local calendar=reqscript('internal/resident-contracts/calendar')
local flags={'SPRING','SUMMER','AUTUMN','WINTER'}
local names={'Spring','Summer','Autumn','Winter'}
local season_ticks=calendar.TICKS_PER_SEASON
local growth_ticks=calendar.TICKS_PER_GROWTH

local function from_material(mat)
    local raw=mat and mat.plant
    if not raw or raw.growdur<=0 or raw.flags.TREE or raw.flags.GRASS then return end
    local defs=raw.material_defs
    if defs.type.seed==mat.type and defs.idx.seed==mat.index and defs.type.basic_mat>=0 then
        return raw
    end
end

function raw_for_seed(seed)
    if seed and seed:getType()==df.item_type.SEEDS then return from_material(dfhack.matinfo.decode(seed)) end
end

function raw_for_material(mt,mi)
    return from_material(dfhack.matinfo.decode(mt,mi))
end

function season_at(tick)
    return tick//season_ticks%4
end

function environment(raw)
    local f=raw.flags
    local below=f.BIOME_SUBTERRANEAN_WATER or f.BIOME_SUBTERRANEAN_CHASM or f.BIOME_SUBTERRANEAN_LAVA
    local above=false
    for id=0,df.plant_raw_flags._last_item do
        local flag=df.plant_raw_flags[id]
        if flag and flag:match('^BIOME_') and not flag:match('^BIOME_SUBTERRANEAN_') and f[flag] then
            above=true
            break
        end
    end
    return above,below or false
end

function can_sow(raw,designation,season)
    if not raw.flags[flags[season+1]] then return false end
    local above,below=environment(raw)
    if designation.subterranean then return below end
    return above
end

function progress(raw,sown,tick)
    local finish=sown+raw.growdur*growth_ticks
    local through=(math.min(finish-1,tick))//season_ticks
    local first=sown//season_ticks
    -- Beyond one year every seasonal flag has already been checked.
    for season=first,math.min(through,first+3) do
        if not raw.flags[flags[season%4+1]] then
            return math.max(0,tick-sown)//growth_ticks,true,finish
        end
    end
    return math.max(0,tick-sown)//growth_ticks,false,finish
end

function forecast(raw,tick)
    local fields={seasons={}}
    fields.above,fields.below=environment(raw)
    for i,flag in ipairs(flags) do
        if raw.flags[flag] then fields.seasons[#fields.seasons+1]=names[i] end
    end
    if not (fields.above or fields.below) then return fields end
    local season=tick//season_ticks
    for next_season=season,season+4 do
        local sow=math.max(tick,next_season*season_ticks)
        if raw.flags[flags[season_at(sow)+1]] then
            local mature=sow+raw.growdur*growth_ticks
            local _,spoiled=progress(raw,sow,mature)
            if not spoiled then
                fields.sow,fields.mature=sow,mature
                break
            end
        end
    end
    return fields
end
