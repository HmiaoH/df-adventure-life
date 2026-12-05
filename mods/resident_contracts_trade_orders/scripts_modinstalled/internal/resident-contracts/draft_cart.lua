-- An animal pulls a native wheelbarrow along the local map.
--@ module=true
local TICK_MASK = 0xffffffff
local FORWARD_LIMIT = 0.18
local TURN_LIMIT = 0.12
local STOP_TICKS = 12
local TETHER_LENGTH = 3
local samples = setmetatable({}, {__mode='k'})

local function copy_pos(pos)
    return {x=pos.x, y=pos.y, z=pos.z}
end

local function absolute(pos, map)
    return {x=pos.x + 48 * map.region_x, y=pos.y + 48 * map.region_y, z=pos.z + map.region_z}
end

local function local_pos(pos, map)
    return {x=pos.x - 48 * map.region_x, y=pos.y - 48 * map.region_y, z=pos.z - map.region_z}
end

local function same_pos(a, b)
    return a.x == b.x and a.y == b.y and a.z == b.z
end

local function distance(a, b)
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y), math.abs(a.z - b.z))
end

local function local_map(adv)
    if adv and dfhack.isMapLoaded() and dfhack.world.isAdventureMode()
            and dfhack.maps.getTileBlock(adv.pos) then
        return df.global.world.map
    end
end

local function legacy_map_matches(record, map)
    return record.region_x == map.region_x and record.region_y == map.region_y
        and record.region_z == map.region_z
end

local function nearby(adv, pos)
    return adv.pos.z == pos.z and distance(adv.pos, pos) <= 1
end

local function usable_animal(unit)
    local flags = unit.flags1
    if flags.inactive or flags.left or flags.caged or flags.chained or flags.projectile
            or flags.active_invader or flags.marauder or flags.merchant or flags.hidden_in_ambush
            or dfhack.units.isDead(unit) or dfhack.units.isOpposedToLife(unit) then return false end

    local caste = dfhack.units.getCasteRaw(unit)
    if not caste or caste.flags.CAN_LEARN or caste.flags.CAN_SPEAK then return false end
    local domesticated = caste.flags.COMMON_DOMESTIC and not unit.flags2.roaming_wilderness_population_source
    if not domesticated and not dfhack.units.isTame(unit) then return false end

    -- Vanilla cattle have COMMON_DOMESTIC but lack the two caravan flags.
    return caste.flags.PACK_ANIMAL or caste.flags.WAGON_PULLER or dfhack.units.getRaceName(unit) == 'COW'
end

local function ground_cart(item)
    if not item or item:getType() ~= df.item_type.TOOL or not item.subtype then return false end
    local f = item.flags
    return (item.subtype.id == 'ITEM_TOOL_WHEELBARROW' or item:hasToolUse(df.tool_uses.HEAVY_OBJECT_HAULING))
        and f.on_ground and not f.in_inventory and not f.in_building and not f.in_job
        and not f.removed and not f.garbage_collect
end

local function carts_at(pos)
    local block = dfhack.maps.getTileBlock(pos)
    return block and block.items or {}
end

function nearby_animals(adv)
    if not local_map(adv) then return {} end
    local p = adv.pos
    local animals = dfhack.units.getUnitsInBox(p.x - 1, p.y - 1, p.z, p.x + 1, p.y + 1, p.z,
        function(unit)
            return unit.id ~= adv.id and nearby(adv, unit.pos) and not same_pos(adv.pos, unit.pos)
                and usable_animal(unit)
        end)
    table.sort(animals, function(a, b) return a.id < b.id end)
    return animals
end

function nearby_carts(adv)
    if not local_map(adv) then return {} end
    local p, carts, seen = adv.pos, {}, {}
    for x = p.x - 1, p.x + 1 do
        for y = p.y - 1, p.y + 1 do
            for _, id in ipairs(carts_at({x=x, y=y, z=p.z})) do
                if not seen[id] then
                    seen[id] = true
                    local item = df.item.find(id)
                    if ground_cart(item) and nearby(adv, item.pos) then carts[#carts + 1] = item end
                end
            end
        end
    end
    table.sort(carts, function(a, b) return a.id < b.id end)
    return carts
end

local function wheel_tile(pos, swept)
    local tile = dfhack.maps.getTileType(pos)
    if not tile or tile < 0 then return false end
    local shape_id = df.tiletype.attrs[tile].shape
    local shape = df.tiletype_shape.attrs[shape_id]
    if not shape.walkable then return false end
    local designation, occupancy = dfhack.maps.getTileFlags(pos)
    if not designation or not occupancy or designation.flow_size >= 4
            or (designation.flow_size > 0 and designation.liquid_type) then return false end
    if swept and (shape.basic_shape ~= df.tiletype_shape_basic.Floor or shape_id == df.tiletype_shape.BOULDER
            or designation.hidden or designation.flow_size >= 2
            or occupancy.unit or occupancy.unit_grounded or occupancy.vehicle) then return false end
    local building = df.tile_building_occ
    return occupancy.building ~= building.Impassable and occupancy.building ~= building.Obstacle
        and occupancy.building ~= building.Well
end

local function wheel_step(from, to)
    local maps = dfhack.maps
    if distance(from, to) > 1 or not wheel_tile(to) then return false end
    if same_pos(from, to) then return true end
    if from.z ~= to.z then
        local lower = from.z < to.z and from or to
        local tile = maps.getTileType(lower)
        if not tile or df.tiletype.attrs[tile].shape ~= df.tiletype_shape.RAMP
                or (from.x == to.x and from.y == to.y) then return false end
    elseif from.x ~= to.x and from.y ~= to.y then
        -- A diagonal wheelbarrow step sweeps both bordering cardinal tiles.
        if not wheel_tile({x=from.x, y=to.y, z=from.z}, true)
                or not wheel_tile({x=to.x, y=from.y, z=from.z}, true) then return false end
    end
    return maps.canWalkBetween(from, to)
end

local function sample(record)
    local now = df.global.world.frame_counter
    samples[record] = {frame=now,
        animal={frame=now, vx=0, vy=0}, cart={frame=now, vx=0, vy=0}}
end

local function cart_message(template, cart, fallback)
    return cart and template:format(dfhack.items.getReadableDescription(cart)) or fallback
end

function hitch(book, adv, animal, item)
    local map = local_map(adv)
    if not map then return false, 'The local map is unavailable.' end
    if not book then return false, 'You cannot hitch a cart here.' end
    if book.draft_cart then
        return false, cart_message('An animal is already hitched to the %s.',df.item.find(book.draft_cart.item_id),
            'An animal is already hitched to a wheelbarrow.')
    end
    if not animal or animal.id == adv.id or not nearby(adv, animal.pos) or same_pos(adv.pos, animal.pos)
            or not usable_animal(animal) then
        return false, 'Choose a suitable pack animal next to you.'
    end
    if not ground_cart(item) or not nearby(adv, item.pos) then
        return false, cart_message('Bring the %s next to the animal.',item,'Bring a wheelbarrow next to the animal.')
    end

    local pos = item.pos
    if distance(pos, animal.pos) > 1 or not wheel_step(pos, animal.pos) then
        -- The player can stand between the cart and animal at hitch time.
        -- The player's tile is reachable in one step from both of them.
        if not wheel_step(pos, adv.pos) or not wheel_step(adv.pos, animal.pos)
                or not dfhack.items.moveToGround(item, adv.pos) then
            return false, cart_message('The %s cannot reach the animal.',item)
        end
    end

    local record = {animal_id=animal.id, item_id=item.id,
        animal_pos=absolute(animal.pos, map), cart_pos=absolute(item.pos, map)}
    book.draft_cart = record
    sample(record)
    return true, cart_message('You hitch the %s to the animal.',item)
end

local function release(book, message)
    samples[book.draft_cart] = nil
    book.draft_cart = nil
    return true, message
end

function detach(book, adv)
    local record = book and book.draft_cart
    if not record then return false, 'No animal is hitched.' end
    local cart = df.item.find(record.item_id)
    local map = local_map(adv)
    local animal = df.unit.find(record.animal_id)
    if not map or not animal or not nearby(adv, animal.pos) or not ground_cart(cart) or distance(animal.pos, cart.pos) > TETHER_LENGTH
            or (record.cart_pos and not same_pos(record.cart_pos, absolute(cart.pos, map)))
            or (not record.cart_pos and not legacy_map_matches(record, map)) then
        return false, cart_message('The animal hitched to the %s is out of reach.',cart,'The hitched animal is out of reach.')
    end
    return release(book, cart_message('You unhitch the %s.',cart))
end

function reset()
    samples = setmetatable({}, {__mode='k'})
end

local function frightened(animal)
    local goal = animal.path.goal
    local goals = df.unit_path_goal
    if goal == goals.FleeFromOpponent or goal == goals.FleeFromOpponentClimb or goal == goals.FleeTerrain then
        return true
    end
    for _, part in ipairs(animal.body.components.body_part_status) do
        if part.on_fire then return true end
    end
    -- A windup is already a reason to startle even if the animal hasn't fled yet.
    local p = animal.pos
    return #dfhack.units.getUnitsInBox(p.x - 4, p.y - 4, p.z - 1, p.x + 4, p.y + 4, p.z + 1, function(unit)
        for _, action in ipairs(unit.actions) do
            if action.type == df.unit_action_type.Attack and action.data.attack.target_unit_id == animal.id then
                return true
            end
        end
        return false
    end) > 0
end

local function throw_cart(cart, dx, dy)
    local origin = copy_pos(cart.pos)
    local sx = dx > 0 and 1 or dx < 0 and -1 or 0
    local sy = dy > 0 and 1 or dy < 0 and -1 or 0
    local landing = {x=origin.x + sx, y=origin.y + sy, z=origin.z}
    if same_pos(origin, landing) or not wheel_step(origin, landing) then return false end

    local second = {x=landing.x + sx, y=landing.y + sy, z=landing.z}
    if wheel_step(landing, second) then
        landing = second
    end
    local third = {x=second.x + sx, y=second.y + sy, z=second.z}
    -- This arc travels three tiles before landing. Keep it over loaded floor.
    if landing == second and wheel_step(second, third) then
        local projectile = dfhack.items.makeProjectile(cart)
        if projectile then
            projectile.flags.no_impact_destroy = true
            projectile.flags.parabolic = true
            projectile.flags.high_flying = true
            projectile.flags.no_adv_pause = true
            projectile.flags.no_collide = true
            projectile.flags.safe_landing = true
            projectile.speed_x = sx * 42000
            projectile.speed_y = sy * 42000
            projectile.speed_z = 10000
            return true
        end
    end
    return dfhack.items.moveToGround(cart, landing)
end

local function motion(previous, pos, sample, now)
    local dt = math.max(1, (now - sample.frame) & TICK_MASK)
    local vx, vy = (pos.x - previous.x) / dt, (pos.y - previous.y) / dt
    local ax, ay = (vx - sample.vx) / dt, (vy - sample.vy) / dt
    local speed = math.sqrt(sample.vx * sample.vx + sample.vy * sample.vy)
    local forward, sideways = math.sqrt(ax * ax + ay * ay), 0
    if speed > 0 then
        forward = math.abs(sample.vx * ax + sample.vy * ay) / speed
        sideways = math.abs(sample.vx * ay - sample.vy * ax) / speed
    end
    forward, sideways = forward / FORWARD_LIMIT, sideways / TURN_LIMIT
    return vx, vy, math.max(forward, sideways), sideways > forward
end

local function stop_momentum(sample, now)
    if ((now - sample.frame) & TICK_MASK) >= STOP_TICKS then sample.vx, sample.vy = 0, 0 end
end

local function follow_trail(record, cart, cart_pos, map, sample, now)
    local trail = record.trail
    if not trail then
        stop_momentum(sample, now)
        return false
    end

    local next_pos = trail[1]
    local to = local_pos(next_pos, map)
    if not wheel_step(cart.pos, to) then return nil end
    local vx, vy, excess = motion(cart_pos, next_pos, sample, now)
    if excess > 1 then return false end
    if not dfhack.items.moveToGround(cart, to) then return nil end

    record.cart_pos = absolute(cart.pos, map)
    table.remove(trail, 1)
    if #trail == 0 then record.trail = nil end
    sample.frame, sample.vx, sample.vy = now, vx, vy
    return true
end

function update(book, adv)
    local record = book and book.draft_cart
    local map = record and local_map(adv)
    if not map then return false end
    local cart = df.item.find(record.item_id)
    if (not record.cart_pos and not legacy_map_matches(record, map))
            or (record.cart_pos and not dfhack.maps.getTileBlock(local_pos(record.cart_pos, map))) then
        return release(book, cart_message('The %s was left on the previous map.',cart,'The wheelbarrow was left on the previous map.'))
    end

    local animal = df.unit.find(record.animal_id)
    if not animal or not usable_animal(animal) or not dfhack.maps.getTileBlock(animal.pos)
            or not ground_cart(cart) or not dfhack.maps.getTileBlock(cart.pos) then
        return release(book, cart_message('The %s is no longer hitched.',cart,'The wheelbarrow is no longer hitched.'))
    end

    local pos, cart_pos = absolute(animal.pos, map), absolute(cart.pos, map)
    if record.cart_pos and not same_pos(record.cart_pos, cart_pos) then
        return release(book, cart_message('The %s is no longer hitched.',cart))
    end
    local s = samples[record]
    if not s then
        local reach = record.trail and TETHER_LENGTH or 1
        if distance(pos, cart_pos) > reach or (record.animal_pos and distance(record.animal_pos, pos) > 1) then
            return release(book, cart_message('The %s is no longer hitched.',cart))
        end
        local changed = not record.animal_pos or not same_pos(record.animal_pos, pos)
        record.animal_pos, record.cart_pos = pos, cart_pos
        record.region_x, record.region_y, record.region_z = nil, nil, nil
        sample(record)
        return changed
    end

    local now = df.global.world.frame_counter
    if now == s.frame then return false end
    s.frame = now
    local previous = record.animal_pos
    local moved = not same_pos(previous, pos)
    if moved then
        local from = local_pos(previous, map)
        if not wheel_step(from, animal.pos) then return release(book, cart_message('The animal pulled free of the %s.',cart)) end

        local animal_motion = s.animal
        local vx, vy, excess, turn = motion(previous, pos, animal_motion, now)
        if excess > 1 and frightened(animal) and math.random() < math.min(0.8, 0.15 + 0.3 * (excess - 1)) then
            local throw_x, throw_y = cart_pos.x - pos.x, cart_pos.y - pos.y
            if turn then throw_x, throw_y = animal_motion.vx, animal_motion.vy end
            if throw_cart(cart, throw_x, throw_y) then
                return release(book, cart_message('The startled animal flings the %s away!',cart))
            end
        end
        animal_motion.frame, animal_motion.vx, animal_motion.vy = now, vx, vy
        record.animal_pos = pos

        -- Record the path the animal actually walked. The cart can lag on
        -- tight turns and sharp starts without changing native unit actions.
        local trail = record.trail or {}
        if not same_pos(trail[#trail] or cart_pos, previous) then
            trail[#trail+1] = previous
            record.trail = trail
        end
    else
        stop_momentum(s.animal, now)
    end

    local rolled = follow_trail(record, cart, cart_pos, map, s.cart, now)
    if rolled == nil or distance(pos, record.cart_pos) > TETHER_LENGTH
            or (record.trail and #record.trail >= TETHER_LENGTH) then
        return release(book, cart_message('The animal pulled free of the %s.',cart))
    end
    return moved or rolled
end
