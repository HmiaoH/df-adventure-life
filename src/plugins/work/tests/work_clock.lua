local world = {frame_counter=20, map={region_x=1, region_y=2, region_z=3}}
local native = {menu=0, wait_timer=0, player_control_state=0,
    offload_timer=0, sleeping=0, reaction_moment={open=false}}
local adv = {id=10, pos={x=20,y=20,z=5}, actions={}, flags1={}, flags2={},
    reports={log={[0]={}}},
    body={components={body_part_status={}}},
    counters={unconscious=0,stunned=0,suffocation=0,webbed=0}}
local main_screen = {}
local screen, focus, time, loaded, inputs, vicinity, credits, tile, ignore_input
local expected_input = 'A_SHORT_WAIT'
local gui = {simulateInput=function(target,key)
    assert(target == main_screen and key == expected_input)
    assert(native.player_control_state == 0 and native.wait_timer == 0)
    inputs[#inputs+1] = time
    if not ignore_input then
        native.player_control_state, native.wait_timer = 1, key == 'A_WAIT' and 10 or 1
    end
end}
local env = setmetatable({
    require=function(name) assert(name == 'gui'); return gui end,
    df={global={world=world,adventure=native,pause_state=true},
        viewscreen_dungeonmodest={is_instance=function(_,view) return view == main_screen end},
        ui_advmode_menu={Default=0}, adventure_game_loop_type={TAKING_INPUT=0,ENTER=1,
            INITIAL_PROCESSING=2,SUBSEQUENT_PROCESSING=3,MOVE_UNIT_PROCESSING=4,FINAL_PROCESSING=5},
        unit_report_type={Combat=0}, unit_action_type={Attack=2}},
    dfhack={
        isMapLoaded=function() return loaded end,
        world={isAdventureMode=function() return true end},
        getTickCount=function() return time end,
        gui={getCurViewscreen=function() return screen end,
            getFocusStrings=function() return focus end},
        maps={getTileFlags=function() return tile end},
        units={
            isDead=function(unit) return unit.dead end,
            isDanger=function(unit) return unit.danger end,
            isVisible=function(unit) return not unit.hidden end,
            getUnitsInBox=function(_,_,_,_,_,_,filter)
                local found = {}
                for _, unit in ipairs(vicinity) do
                    if filter(unit) then found[#found+1] = unit end
                end
                return found
            end,
        },
    },
}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/work_clock.lua','t',env))()

local function reset()
    env.stop()
    loaded, screen, focus, time = true, main_screen, {'dungeonmode/Default'}, 1000
    world.frame_counter, world.map.region_x = 20, 1
    native.player_control_state, native.wait_timer = 0, 0
    adv.pos.x, adv.counters.stunned = 20, 0
    adv.reports.log[0] = {}
    inputs, vicinity, credits, tile = {}, {}, {}, {flow_size=0}
    ignore_input = false
    assert(env.start(adv) and env.is_active())
end

local function poll(at, working)
    time = at
    env.update(adv, working ~= false, function(ticks)
        assert(native.player_control_state == 0)
        credits[#credits+1] = ticks
    end)
end

local function finish()
    world.frame_counter = world.frame_counter + 1
    native.player_control_state, native.wait_timer = 0, 0
end

reset()
poll(1124)
assert(#inputs == 0 and #credits == 0)
poll(1125)
assert(#inputs == 1 and world.frame_counter == 20)
poll(1135)
native.wait_timer, world.frame_counter = 0, 21
poll(1145)
assert(#credits == 0, 'engine has yet to return to player input')
native.player_control_state = 0
poll(1155)
poll(1249)
assert(#credits == 1 and credits[1] == 1 and #inputs == 1)
poll(1250)
finish()
poll(1280)
assert(#credits == 2 and credits[2] == 1 and #inputs == 2)

poll(5000)
assert(#inputs == 3, 'many missed intervals must send just one native command')
poll(5001)
assert(#inputs == 3, 'never overlap pending turns')
finish()
poll(5400)
poll(5401)
poll(5524)
assert(#inputs == 3, 'overrunning the interval must not cause an immediate turn')
poll(5525)
assert(#inputs == 4 and #credits == 3)

local function interrupted(change)
    reset()
    poll(1125)
    change()
    poll(1135)
    assert(not env.is_active() and #inputs == 1 and #credits == 0)
    finish()
    screen, focus = main_screen, {'dungeonmode/Default'}
    poll(3000)
    assert(#inputs == 1 and #credits == 0, 'interrupted work must wait for explicit resume')
end

interrupted(function() focus = {'dungeonmode/Inventory'} end)
interrupted(function() screen = {} end)
interrupted(function() loaded = false end)
interrupted(function() adv.pos.x = 23 end)
interrupted(function() world.map.region_x = 3 end)
interrupted(function() adv.counters.stunned = 1 end)
interrupted(function() adv.reports.log[0] = {[0]=21, [1]=22} end)
interrupted(function() env.stop() end)
interrupted(function() env.update(adv, false, error) end)
interrupted(function() env.update({id=99}, true, error) end)

reset()
world.frame_counter = 23
poll(1125)
assert(not env.is_active() and #inputs == 0, 'manual turns must not enter work progress')
assert(env.start(adv))
poll(1249)
assert(#inputs == 0)
poll(1250)
assert(#inputs == 1)

reset()
vicinity = {{id=18, danger=true, flags1={}, actions={}}}
poll(1125)
assert(not env.is_active() and #inputs == 0, 'visible nearby threat must block a turn')

reset()
tile = {flow_size=1, liquid_type=true}
poll(1125)
assert(not env.is_active() and #inputs == 0, 'lava must block a turn')

reset()
poll(1125)
vicinity = {{id=18, flags1={}, actions={{type=2,data={attack={target_unit_id=adv.id}}}}}}
finish()
poll(1150)
assert(not env.is_active() and #credits == 0, 'an incoming attack interrupts work')

reset()
ignore_input = true
poll(1125)
poll(1130)
assert(not env.is_active() and #credits == 0, 'ignored command must fail closed')

reset()
poll(1125)
poll(4500)
assert(not env.is_active() and #credits == 0, 'stalled native command must fail closed')

reset()
assert(env.start(adv,true))
poll(1125)
world.frame_counter,native.wait_timer,native.player_control_state = 30,0,3
poll(1130)
assert(env.is_active() and #credits==0,'continuous work waits for ambient native processing')
native.player_control_state=0
poll(1140)
assert(env.is_active() and #credits==1 and credits[1]==1,'ambient turns do not count toward the current task')

reset()
time, world.frame_counter = 0xffffff80, 0x7fffffff
assert(env.start(adv))
poll(122)
assert(#inputs == 1, 'real clock rollover must preserve the step interval')
finish()
world.frame_counter = -0x80000000
poll(130)
assert(#credits == 1, 'native counter rollover must preserve a one-tick delta')

local long = env.instance('A_WAIT',10)
local function start_long()
    long.stop()
    reset()
    env.stop()
    expected_input = 'A_WAIT'
    assert(long.start(adv))
end
local function poll_long(at)
    time = at
    long.update(adv,true,function(ticks) credits[#credits+1] = ticks end)
end

start_long()
poll_long(1125)
poll_long(1135)
world.frame_counter,native.wait_timer,native.player_control_state = 31,0,3
poll_long(1145)
assert(long.is_active() and #credits == 0, 'a completed countdown must wait for native processing')
world.frame_counter,native.player_control_state = 33,4
poll_long(1146)
assert(long.is_active() and #credits == 0, 'native processing may continue before returning control')
native.player_control_state = 5
poll_long(1147)
assert(long.is_active() and #credits == 0)
native.player_control_state = 0
poll_long(1150)
assert(long.is_active() and #credits == 1 and credits[1] == 13)
poll_long(1275)
assert(#inputs == 2, 'a finished full wait must schedule the next native command')

start_long()
ignore_input = true
poll_long(1125)
world.frame_counter = 31
poll_long(1135)
assert(not long.is_active() and #credits == 0, 'extra frames without an observed native wait must interrupt')

start_long()
poll_long(1125)
poll_long(1135)
world.frame_counter,native.wait_timer = 32,0
poll_long(1145)
assert(not long.is_active() and #credits == 0, 'an unrelated control state cannot claim extra wait frames')

start_long()
poll_long(1125)
world.frame_counter,native.wait_timer,native.player_control_state = 33,0,3
poll_long(4125)
assert(not long.is_active() and #credits == 0, 'a stalled native finish must remain bounded')

start_long()
poll_long(1125)
world.frame_counter,native.wait_timer,native.player_control_state = 33,0,3
poll_long(1145)
vicinity = {{id=18, danger=true, flags1={}, actions={}}}
native.player_control_state = 0
poll_long(1150)
assert(not long.is_active() and #credits == 0, 'a native finish cannot carry an adventurer through a new threat')

print('Adventure work clock: native turns, fixed pacing, interruptions, and clock rollover passed.')
