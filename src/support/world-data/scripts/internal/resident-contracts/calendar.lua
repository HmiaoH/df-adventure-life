-- Shared Adventure calendar constants and player-facing time formatting.
--@ module=true
TICKS_PER_HOUR=50
TICKS_PER_DAY=1200
TICKS_PER_SEASON=100800
TICKS_PER_YEAR=403200
TICKS_PER_GROWTH=100
local season_timer_step=10

local world_time=reqscript('internal/resident-contracts/world_time')

function now()
    return world_time.now()
end

function native_now()
    local g=df.global
    local season,tick=g.cur_season,g.cur_season_tick
    if type(season)~='number' or season<0 or season>3 or type(tick)~='number' or tick<0 then
        return now()
    end
    -- Adventure's date follows the seasonal timer. It advances in groups of
    -- ten standard ticks and can have a different offset from cur_year_tick.
    local phase=math.min(tick*season_timer_step,TICKS_PER_SEASON-1)
    return g.cur_year*TICKS_PER_YEAR+season*TICKS_PER_SEASON+phase
end

-- A legacy saved timestamp has no recorded calendar anchor. Use the current
-- offset for display and elapsed intervals, while keeping the saved value.
function from_clock(tick,previous_offset)
    local offset=native_now()-now()
    if previous_offset and math.abs(previous_offset-offset)<season_timer_step then
        offset=previous_offset
    end
    return tick+offset,offset
end

-- Formats a stamp in the native display calendar, including future dates.
function date(tick)
    if not tick then return 'Not recorded' end
    local days=tick//TICKS_PER_DAY
    local minutes=(tick%TICKS_PER_DAY)*1440//TICKS_PER_DAY
    return ('%d-%02d-%02d %02d:%02d'):format(days//336,days//28%12+1,days%28+1,minutes//60,minutes%60)
end

function duration(ticks)
    ticks=tonumber(ticks) or 0
    if ticks>=TICKS_PER_DAY then return 'days',math.ceil(ticks/TICKS_PER_DAY) end
    if ticks>=TICKS_PER_HOUR then return 'hours',math.ceil(ticks/TICKS_PER_HOUR) end
    if ticks>=1 then return 'minutes',math.max(1,math.ceil(ticks*1.2)) end
    return 'moment',0
end

-- The caller supplies whole sentences so DFCN can match them verbatim.
function format(ticks,templates)
    if not templates then return end
    local kind,amount=duration(ticks)
    local template=templates[kind]
    if not template then return end
    if kind=='moment' then return template end
    return template:format(amount)
end
