-- Shared calendar: boundaries, established date text and whole-sentence format.
local clock=77
local globals={}
local env=setmetatable({df={global=globals},
    reqscript=function(name)
        assert(name:match('/world_time$'),name)
        return {now=function() return clock end}
    end,
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/calendar.lua','t',env))()

assert(env.TICKS_PER_HOUR==50 and env.TICKS_PER_DAY==1200 and env.TICKS_PER_SEASON==100800
    and env.TICKS_PER_YEAR==403200 and env.TICKS_PER_GROWTH==100)
assert(env.now()==77,'now delegates to world_time.now')

local function duration(ticks)
    return env.duration(ticks)
end
local function expect(ticks,kind,amount)
    local actual_kind,actual_amount=duration(ticks)
    assert(actual_kind==kind and actual_amount==amount,
        ('duration(%d): %s/%s'):format(ticks,tostring(actual_kind),tostring(actual_amount)))
end
expect(0,'moment',0)
expect(1,'minutes',2)
expect(49,'minutes',59)
expect(50,'hours',1)
expect(1199,'hours',24)
expect(1200,'days',1)
expect(1201,'days',2)
expect(403200,'days',336)

assert(env.date(0)=='0-01-01 00:00')
assert(env.date(1200)=='0-01-02 00:00')
assert(env.date(336*1200)=='1-01-01 00:00')
assert(env.date(25)=='0-01-01 00:30')
assert(env.date(nil)=='Not recorded')

local templates={days='days %d',hours='hours %d',minutes='minutes %d',moment='moment'}
assert(env.format(1200,templates)=='days 1')
assert(env.format(50,templates)=='hours 1')
assert(env.format(1,templates)=='minutes 2')
assert(env.format(0,templates)=='moment')
assert(env.format(1199,templates)=='hours 24')
assert(env.format(1201,templates)=='days 2')
assert(env.format(403200,templates)=='days 336')
-- Values observed on the isolated Adventure save while waiting natively.
globals.cur_year,globals.cur_season,globals.cur_season_tick=100,0,1814
clock=100*403200+120422
assert(env.native_now()==40338140 and env.date(env.native_now())=='100-01-16 02:48')
local local_time,offset=env.from_clock(clock)
assert(local_time==env.native_now() and offset==-102282)
globals.cur_season_tick=1854
clock=clock+400
assert(env.native_now()-local_time==400)
clock=clock+1
assert(env.from_clock(clock,offset)==env.native_now()+1,'a short wait must not shift the saved anchor')
globals.cur_season_tick=1934
assert(env.date(env.native_now())=='100-01-17 02:48')
assert(env.now()==clock,'native formatting must not rewrite the business clock')
print('Calendar boundaries, native Adventurer date, legacy anchors and whole-sentence formatting passed.')
