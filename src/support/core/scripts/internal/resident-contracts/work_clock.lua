-- Work advances through real local Adventure turns.
--@ module=true
local gui = require('gui')
local STEP_MS = 125
local STEP_TIMEOUT_MS = 3000
local TICK_MASK = 0xffffffff
local THREAT_RANGE = 12
local active_clock

local function elapsed(now, before)
    return (now - before) & TICK_MASK
end

local function local_map()
    if not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return end
    local screen = dfhack.gui.getCurViewscreen(true)
    if not screen or not df.viewscreen_dungeonmodest:is_instance(screen) then return end
    local focus = dfhack.gui.getFocusStrings(screen)
    local adventure = df.global.adventure
    if #focus == 1 and focus[1] == 'dungeonmode/Default'
            and adventure.menu == df.ui_advmode_menu.Default
            and not adventure.tactical_mode and not adventure.reaction_moment.open
            and adventure.offload_timer == 0 and adventure.sleeping == 0 then
        return screen, adventure
    end
end

local function ready(adventure)
    -- Adventure sets the global pause flag even while the map accepts input.
    return adventure.player_control_state == df.adventure_game_loop_type.TAKING_INPUT
        and adventure.wait_timer == 0
end

local function finishing_native_wait(adventure)
    local control=df.adventure_game_loop_type
    local state=adventure.player_control_state
    return adventure.wait_timer == 0 and (state == control.TAKING_INPUT
        or state == control.INITIAL_PROCESSING or state == control.SUBSEQUENT_PROCESSING
        or state == control.MOVE_UNIT_PROCESSING or state == control.FINAL_PROCESSING)
end

local function incapacitated(adv)
    return dfhack.units.isDead(adv) or adv.flags1.inactive or adv.flags1.caged
        or adv.flags1.projectile or adv.flags1.drowning or adv.flags2.swimming
        or adv.counters.unconscious > 0 or adv.counters.stunned > 0
        or adv.counters.suffocation > 0 or adv.counters.webbed > 0
end

local function combat_report(adv)
    local reports = adv.reports.log[df.unit_report_type.Combat]
    return #reports > 0 and reports[#reports - 1]
end

local function threatened(adv)
    local x, y, z = adv.pos.x, adv.pos.y, adv.pos.z
    local designation = dfhack.maps.getTileFlags(adv.pos)
    if designation and designation.flow_size > 0 and designation.liquid_type then return true end
    for _, part in ipairs(adv.body.components.body_part_status) do
        if part.on_fire then return true end
    end
    local attack = df.unit_action_type.Attack
    for _, action in ipairs(adv.actions) do
        if action.type == attack then return true end
    end
    local units = dfhack.units
    return #units.getUnitsInBox(x - THREAT_RANGE, y - THREAT_RANGE, z - 1,
        x + THREAT_RANGE, y + THREAT_RANGE, z + 1, function(unit)
            if unit.id == adv.id or units.isDead(unit) then return false end
            for _, action in ipairs(unit.actions) do
                if action.type == attack and action.data.attack.target_unit_id == adv.id then
                    return true
                end
            end
            return not unit.flags1.hidden_in_ambush and units.isDanger(unit) and units.isVisible(unit)
        end) > 0
end

function instance(input,turns)
    local job
    local clock={}
    input,turns=input or 'A_SHORT_WAIT',turns or 1
    local full_wait=input == 'A_WAIT'

    function clock.stop()
        job = nil
        if active_clock==clock then active_clock=nil end
    end

    function clock.is_active()
        return job ~= nil
    end

    function clock.start(adv,allow_ambient)
        clock.stop()
        if active_clock then return false end
        if not adv or not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return false end
        local map = df.global.world.map
        job = {
            unit = adv.id,
            x = adv.pos.x, y = adv.pos.y, z = adv.pos.z,
            region_x = map.region_x, region_y = map.region_y, region_z = map.region_z,
            combat = combat_report(adv),
            frame = df.global.world.frame_counter,
            step_ms = dfhack.getTickCount(),
            allow_ambient = allow_ambient,
        }
        active_clock=clock
        return true
    end

    -- advance is called once per completed native wait with the observed game ticks.
    function clock.update(adv, working, advance)
        if not job then return end
        if not working or not adv or adv.id ~= job.unit then return clock.stop() end
        local screen, adventure = local_map()
        if not screen then return clock.stop() end
        local world = df.global.world
        local map, pos = world.map, adv.pos
        if pos.x ~= job.x or pos.y ~= job.y or pos.z ~= job.z
                or map.region_x ~= job.region_x or map.region_y ~= job.region_y or map.region_z ~= job.region_z
                or incapacitated(adv) or combat_report(adv) ~= job.combat then
            return clock.stop()
        end

        local now = dfhack.getTickCount()
        local since_step = elapsed(now, job.step_ms)
        local frames = elapsed(world.frame_counter, job.frame)
        if job.waiting then
            if adventure.wait_timer > 0 then job.observed_wait = true end
            -- A countdown may end before DF finishes processing nearby units.
            local native_tail = (full_wait or job.allow_ambient) and job.observed_wait
                and finishing_native_wait(adventure)
            if since_step >= STEP_TIMEOUT_MS or frames > turns and not native_tail then return clock.stop() end
            if not ready(adventure) then return end
            if frames < 1 or threatened(adv) then return clock.stop() end
            job.waiting = false
            job.frame = world.frame_counter
            if since_step > STEP_MS then job.step_ms = now end
            advance(job.allow_ambient and math.min(frames,turns) or frames)
            return
        end

        -- Unexpected turns belong to native input, so require an explicit resume.
        if frames ~= 0 or not ready(adventure) then return clock.stop() end
        if since_step < STEP_MS then return end
        if threatened(adv) then return clock.stop() end

        job.waiting = true
        job.observed_wait = false
        job.step_ms = now
        local issued = job
        gui.simulateInput(screen,input)
        if job == issued and adventure.wait_timer > 0 then job.observed_wait = true end
    end
    return clock
end

local player=instance()
start,stop,is_active,update=player.start,player.stop,player.is_active,player.update
