-- Board a track cart through Adventure mode's native ride action.
--@ module=true
local directions = {
    {dx=0, dy=-1, exit='N', entry='S'},
    {dx=1, dy=0, exit='E', entry='W'},
    {dx=0, dy=1, exit='S', entry='N'},
    {dx=-1, dy=0, exit='W', entry='E'},
    {dx=1, dy=-1, exit='NE', entry='SW'},
    {dx=1, dy=1, exit='SE', entry='NW'},
    {dx=-1, dy=1, exit='SW', entry='NE'},
    {dx=-1, dy=-1, exit='NW', entry='SE'},
}

local function offset(pos, dx, dy, dz)
    return {x=pos.x+dx, y=pos.y+dy, z=pos.z+dz}
end

local function same_pos(a, b)
    return a.x == b.x and a.y == b.y and a.z == b.z
end

local function can_board(adv, pos)
    if not adv or not pos or not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode()
            or adv ~= dfhack.world.getAdventurer() then return false end
    local a = df.global.adventure
    local flags, counters = adv.flags1, adv.counters
    return a.menu == df.ui_advmode_menu.Default and a.wait_timer == 0 and a.offload_timer == 0
        and not a.tactical_mode and not a.reaction_moment.open
        and a.player_control_state == df.adventure_game_loop_type.TAKING_INPUT
        and adv.dungeon_control == df.dungeon_control_state.PROMPT
        and not (flags.inactive or flags.caged or flags.chained or flags.rider or flags.projectile
            or flags.drowning or adv.flags2.swimming or adv.flags3.exit_vehicle1
            or counters.unconscious > 0 or counters.stunned > 0 or dfhack.units.isDead(adv))
        and adv.pos.z == pos.z and math.max(math.abs(adv.pos.x-pos.x), math.abs(adv.pos.y-pos.y)) == 1
end

local function ground_cart(item, pos)
    if not item or not same_pos(item.pos, pos) then return false end
    local f = item.flags
    return f.on_ground and not (f.in_inventory or f.in_building or f.removed or f.hidden or f.garbage_collect)
        and item:isTrackCart()
end

local function carts_at(pos)
    local block = dfhack.maps.getTileBlock(pos)
    return block and block.items or {}
end

local function rider(item)
    return dfhack.items.getGeneralRef(item, df.general_ref_type.UNIT_RIDER)
end

local function available(item, pos)
    if not ground_cart(item, pos) or item.flags.in_job or rider(item) then return false end
    local vehicle = df.vehicle.find(item:getVehicleID())
    return vehicle and vehicle.item_id == item.id and vehicle.speed_x == 0 and vehicle.speed_y == 0
        and vehicle.speed_z == 0 and vehicle.offset_z == 0
end

local function tile(pos)
    local tt = dfhack.maps.getTileType(pos)
    return tt and df.tiletype.attrs[tt]
end

local function track(attr, exits)
    if not attr or attr.special ~= df.tiletype_special.TRACK then return false end
    for exit in (exits or ''):gmatch('.') do
        if not attr.direction:find(exit, 1, true) then return false end
    end
    return true
end

local function clear_tile(pos)
    local des, occ = dfhack.maps.getTileFlags(pos)
    if not des or not occ or des.hidden or des.flow_size >= 4
            or (des.flow_size > 0 and des.liquid_type) then return false end
    local b = df.tile_building_occ
    if occ.building == b.Impassable or occ.building == b.Obstacle or occ.building == b.Well then return false end
    if occ.building == b.Dynamic then
        local building = dfhack.buildings.findAtTile(pos)
        if not building then return false end
        local t = building:getType()
        local types = df.building_type
        if t == types.Door or t == types.Hatch then return not building.door_flags.closed end
        if t == types.Floodgate or t == types.GrateWall or t == types.BarsVertical then
            return not building.gate_flags.closed and not building.gate_flags.closing
        end
    end
    return true
end

local function first_tile(pos, here, dir)
    local target = offset(pos,dir.dx,dir.dy,0)
    local there = tile(target)
    if track(there, dir.entry) then return target end
    local shape = df.tiletype_shape
    if not there then return end

    -- The native ride action can climb from a ramp or descend onto one on its first step.
    if here.shape == shape.RAMP and there.shape == shape.WALL then
        local above = offset(pos,0,0,1)
        local top = tile(above)
        local landing = offset(target,0,0,1)
        if top and top.shape == shape.RAMP_TOP and clear_tile(above) and track(tile(landing), dir.entry) then
            return landing
        end
    elseif there.shape == shape.RAMP_TOP and clear_tile(target) then
        local support = tile(offset(pos,0,0,-1))
        local landing = offset(target,0,0,-1)
        local ramp = tile(landing)
        if support and support.shape == shape.WALL and track(ramp, dir.entry) and ramp.shape == shape.RAMP then
            return landing
        end
    end
end

local function free_exit(pos, adv)
    if not clear_tile(pos) then return false end
    for _, id in ipairs(carts_at(pos)) do
        if ground_cart(df.item.find(id), pos) then return false end
    end
    return #dfhack.units.getUnitsInBox(pos.x,pos.y,pos.z,pos.x,pos.y,pos.z,
        function(unit) return unit.id ~= adv.id and not dfhack.units.isDead(unit) end) == 0
end

local function jump_direction(dx, dy)
    for _, dir in ipairs(directions) do
        if dir.dx == dx and dir.dy == dy then return dir end
    end
end

function nearby(adv, pos)
    local carts = {}
    if not can_board(adv, pos) or not track(tile(pos)) then return carts end
    for _, id in ipairs(carts_at(pos)) do
        local item = df.item.find(id)
        if available(item, pos) then carts[#carts+1] = item end
    end
    return carts
end

function ride(adv, item_id)
    local item = df.item.find(item_id)
    if not item then return false, 'The minecart is no longer there.' end
    local name = dfhack.items.getReadableDescription(item)
    local pos = item.pos
    if not can_board(adv, pos) or not available(item, pos) then
        return false, ('You need to stand next to the unoccupied, stationary %s.'):format(name)
    end
    local dir = jump_direction(pos.x-adv.pos.x, pos.y-adv.pos.y)
    local here = tile(pos)
    local first = track(here, dir.exit) and clear_tile(pos) and first_tile(pos, here, dir)
    if not first or not free_exit(first, adv) then
        return false, ('The %s has no clear track in your jump direction.'):format(name)
    end

    -- The native action attaches the rider and kicks by 20,000 units on
    -- each nonzero axis of the destination, including on a diagonal.
    local action = df.adventure_movement_item_interact_ridest:new()
    action.item_id = item.id
    action.source:assign(item.pos)
    action.dest:assign(offset(item.pos,dir.dx,dir.dy,0))
    action.option_list_context = df.adventure_interface_option_list_context_type.BUILDING_INTERACT
    action:doRealize()
    action:delete()
    local registered = rider(item)
    if not registered or registered:getUnit() ~= adv then return false, ('You could not board the %s.'):format(name) end
    return true
end

local function map_actions(rows,a,book,context)
    local hand=reqscript('internal/resident-contracts/handcart')
    local hands=reqscript('internal/resident-contracts/hands')
    local same=reqscript('internal/resident-contracts/map_position').same
    local pos,held=context.pos,hand.current(a)
    local function row(text,run) return {text=text,run=run} end
    local function main() return reqscript('resident-contracts') end
    if not held and not hands.led_animal(a) then
        local mines=nearby(a,pos)
        for _,mine in ipairs(mines) do
            local id=mine.id
            local label=('Leap into the %s'):format(dfhack.items.getReadableDescription(mine))
            if #mines>1 then label=label..' #'..id end
            rows[#rows+1]=row(label,function()
                local actor=context.current()
                local cart=df.item.find(id)
                if actor and not hand.hands_busy(actor) and cart and same(cart.pos,pos) then
                    local animal=hands.led_animal(actor)
                    if animal then hand.show_message(hands.animal_release_message(animal));return end
                    local ok,why=ride(actor,id)
                    if ok then main().pause_work(actor) end
                    if why then hand.show_message(why) end
                end
            end)
        end
    end
end

hooks={map_actions=map_actions}
