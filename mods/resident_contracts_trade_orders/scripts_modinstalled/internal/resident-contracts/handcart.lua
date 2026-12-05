--@ module=true

local hands = reqscript('internal/resident-contracts/hands')
local positions = reqscript('internal/resident-contracts/map_position')
local same = positions.same
adjacent, free_hands, show_message = positions.adjacent, hands.free_hands, hands.show_message
local simulate, travelling = hands.simulate, hands.travelling

local CART_BLOCKED = 'The %s cannot pass.'
local CART_HELD = 'Let go of the %s first.'
local CART_LOST = 'You lost your grip on the %s.'
local CART_REVERSE = 'Reverse the %s one step.'
local NO_CART = 'You are not pulling a cart.'
local NOT_READY = 'Wait until you can take a step with the %s.'
local CART_TRAVEL_BLOCKED = 'The %s cannot enter fast travel.'
local CART_LANDING_BLOCKED = 'Move to clear ground to set down the %s.'
local directions = {
    {'N',0,-1}, {'S',0,1}, {'E',1,0}, {'W',-1,0},
    {'NE',1,-1}, {'NW',-1,-1}, {'SE',1,1}, {'SW',-1,1},
}
local book_for, save_book, owns_menu_option, offer_reverse
local pending, landing_warned

function configure(get_book, save, menu_owns_option, show_reverse_menu)
    book_for, save_book, owns_menu_option, offer_reverse = get_book, save, menu_owns_option, show_reverse_menu
end

function reset()
    pending,landing_warned = nil,nil
    hands.reset()
end

local function point(x,y,z)
    return {x=x,y=y,z=z}
end

local function shift(pos, dx, dy, dz)
    return point(pos.x+dx,pos.y+dy,pos.z+(dz or 0))
end

local function absolute(pos)
    local map = df.global.world.map
    return point(pos.x+48*map.region_x,pos.y+48*map.region_y,pos.z+map.region_z)
end

local function local_pos(pos)
    local map = df.global.world.map
    return point(pos.x-48*map.region_x,pos.y-48*map.region_y,pos.z-map.region_z)
end

function is_cart(item)
    return item and item:getType() == df.item_type.TOOL
        and item:hasToolUse(df.tool_uses.HEAVY_OBJECT_HAULING)
end

local function cart_message(template, cart)
    return template:format(dfhack.items.getReadableDescription(cart))
end

function is_ground_cart(item)
    if not is_cart(item) then return false end
    local flags = item.flags
    return flags.on_ground and not (flags.in_inventory or flags.in_building or flags.in_job
        or flags.hidden or flags.removed or flags.garbage_collect)
end

function nearby(adv)
    local carts, seen = {}, {}
    if not adv or not dfhack.isMapLoaded() then return carts end
    for _,dir in ipairs(directions) do
        local pos = shift(adv.pos,dir[2],dir[3])
        local block_key = ('%d,%d'):format(pos.x//16,pos.y//16)
        if not seen[block_key] then
            seen[block_key] = true
            local block = dfhack.maps.getTileBlock(pos)
            if block then
                for _,id in ipairs(block.items) do
                    local item = df.item.find(id)
                    if is_ground_cart(item) and adjacent(adv.pos,item.pos) then
                        carts[#carts+1] = item
                    end
                end
            end
        end
    end
    table.sort(carts,function(a,b) return a.id < b.id end)
    return carts
end

local function held(adv)
    if not adv or not book_for or not dfhack.isMapLoaded() then return end
    local book = book_for(adv)
    if book then return book.handcart,book end
end

local function end_grip(book)
    book.handcart = nil
    pending,landing_warned = nil,nil
    save_book()
end

local function able_to_hold(adv)
    local flags = adv.flags1
    return not (dfhack.units.isDead(adv) or flags.rider or flags.projectile or flags.on_ground
        or flags.caged or adv.flags2.swimming or adv.counters.unconscious > 0
        or adv.counters.stunned > 0) and hands.free_hands(adv) >= 1
end

local function taking_input()
    local adventure = df.global.adventure
    return adventure.player_control_state == df.adventure_game_loop_type.TAKING_INPUT
        and not adventure.tactical_mode and not adventure.reaction_moment.open
end

local function startable(adv)
    return taking_input() and adv.dungeon_control == df.dungeon_control_state.PROMPT
        and df.global.adventure.local_working.type == df.adventure_work_type.NONE
        and not adv.job.current_job
end

local function tile_flags(pos,cart)
    local des,occ = dfhack.maps.getTileFlags(pos)
    if des and not des.hidden and des.flow_size < (cart and 2 or 4)
            and (des.flow_size == 0 or des.liquid_type ~= df.tile_liquid.Magma) then return occ end
end

local function shape_at(pos)
    local tile = dfhack.maps.getTileType(pos)
    if tile and tile >= 0 then return df.tiletype.attrs[tile].shape end
end

local function usable_surface(pos, cart, allow_door)
    local occ = tile_flags(pos,cart)
    if not occ then return false end
    local building = occ.building
    local buildings = df.tile_building_occ
    if building == buildings.Impassable or building == buildings.Well
        or (cart and building == buildings.Obstacle) then return false end
    if building == buildings.Dynamic then
        local door = dfhack.buildings.findAtTile(pos)
        if door and door:getType() == df.building_type.Door then
            local flags = door.door_flags
            if flags.forbidden or (flags.closed and (flags.operated_by_mechanisms
                or (cart and not allow_door))) then return false end
        end
    end
    if building == buildings.Floored then return true,occ end
    local shape = shape_at(pos)
    if not shape then return false end
    local attrs = df.tiletype_shape.attrs[shape]
    if not attrs.walkable then return false end
    if cart and shape ~= df.tiletype_shape.RAMP and (attrs.basic_shape ~= df.tiletype_shape_basic.Floor
            or shape == df.tiletype_shape.BOULDER) then return false end
    return true,occ
end

local function clear_tile(pos, occupier, cart)
    local ok,occ = usable_surface(pos,cart)
    return ok and (same(pos,occupier) or not (occ.unit or occ.unit_grounded or occ.vehicle))
end

local function ramp_link(low,high)
    if high.z ~= low.z+1 or not adjacent(low,shift(high,0,0,-1)) then return false end
    local shapes = df.tiletype_shape
    if shape_at(low) ~= shapes.RAMP then return false end
    local crest = shift(low,0,0,1)
    if shape_at(crest) ~= shapes.RAMP_TOP then return false end
    local occ = tile_flags(crest,true)
    if not occ or occ.building ~= df.tile_building_occ.None
            or occ.unit or occ.unit_grounded or occ.vehicle then return false end
    for _,dir in ipairs(directions) do
        if shape_at(shift(low,dir[2],dir[3])) == shapes.WALL then return true end
    end
    return false
end

function grip_adjacent(a,b)
    if adjacent(a,b) then return true end
    if a.z < b.z then return ramp_link(a,b) end
    return ramp_link(b,a)
end

local function player_step(from,to)
    return grip_adjacent(from,to) and clear_tile(to,nil,false)
end

local function cart_step(from,to,occupier)
    if not (grip_adjacent(from,to) and clear_tile(from,occupier,true) and clear_tile(to,occupier,true)) then
        return false
    end
    if from.x == to.x or from.y == to.y then return true end
    -- Wheels sweep both cardinal tiles adjoining a diagonal step.
    local low,high = from,to
    if to.z < from.z then low,high = to,from end
    local function clear_corner(x,y)
        if clear_tile(point(x,y,low.z),occupier,true) then return true end
        local crest = point(x,y,high.z)
        return high.z > low.z and ramp_link(low,crest) and clear_tile(crest,occupier,true)
    end
    return clear_corner(from.x,to.y) and clear_corner(to.x,from.y)
end

local function reverse_destination(adv,cart)
    local from, to = adv.pos, cart.pos
    local dx, dy = to.x-from.x, to.y-from.y
    if from.z ~= to.z or math.abs(dx)+math.abs(dy) ~= 1 or not player_step(from,to) then return end
    -- In a single-tile lane the same maneuver can be repeated to back out.
    -- Check the width of the lane rather than who happens to occupy its sides.
    if usable_surface(shift(from,-dy,dx),true) or usable_surface(shift(from,dy,-dx),true) then
        return
    end
    local behind = shift(to,dx,dy)
    if cart_step(to,behind,from) then return behind end
end

local function is_transport(adv,cart)
    if not is_cart(cart) or not cart.flags.in_inventory then return false end
    local holder = dfhack.items.getHolderUnit(cart)
    return holder and holder.id == adv.id
end

local function drop_transport(adv,cart,grip)
    local player_pos = absolute(adv.pos)
    local origin = local_pos(grip.cart_pos)
    local to
    if same(player_pos,grip.player_pos) and grip_adjacent(adv.pos,origin)
            and clear_tile(origin,nil,true) then
        to = origin
    else
        for _,dir in ipairs(directions) do
            local candidate = shift(adv.pos,dir[2],dir[3])
            if clear_tile(candidate,nil,true) then
                to = candidate
                break
            end
        end
    end
    if not to or not dfhack.items.moveToGround(cart,to) then return false end
    grip.travel = nil
    landing_warned = nil
    grip.player_pos,grip.cart_pos = player_pos,absolute(cart.pos)
    save_book()
    return true
end

local function lose_grip(book,cart)
    end_grip(book)
    show_message(is_cart(cart) and cart_message(CART_LOST,cart) or 'You lost your grip.')
end

function update(adv)
    if adv and pending and pending.unit ~= adv.id then pending = nil end
    local grip,book = held(adv)
    if not grip then return end
    local cart = df.item.find(grip.id)
    if hands.led_animal(adv) then
        if not grip.travel then lose_grip(book,cart) end
        return
    end
    local player_pos = absolute(adv.pos)
    if grip.travel then
        if not is_transport(adv,cart) then
            lose_grip(book,cart)
            return
        end
        local adventure = df.global.adventure
        if travelling() or adventure.offload_timer > 0 then return cart end
        if adventure.menu ~= df.ui_advmode_menu.Default or not taking_input() then return cart end
        if not drop_transport(adv,cart,grip) then
            if not landing_warned then
                landing_warned = true
                show_message(cart_message(CART_LANDING_BLOCKED,cart))
            end
            return cart
        end
    end
    if not (is_ground_cart(cart) and same(absolute(cart.pos),grip.cart_pos) and able_to_hold(adv)) then
        lose_grip(book,cart)
        return
    end
    if pending and pending.unit == adv.id and pending.cart == cart.id then
        if same(player_pos,pending.player_to) then
            local to = local_pos(pending.cart_to)
            if not same(to,cart.pos) and (not cart_step(cart.pos,to,adv.pos)
                    or not dfhack.items.moveToGround(cart,to)) then
                lose_grip(book,cart)
                return
            end
            pending = nil
            grip.player_pos,grip.cart_pos = player_pos,absolute(cart.pos)
            save_book()
        elseif taking_input() and dfhack.getTickCount()-pending.time > 100 then
            pending = nil
        end
    end
    if not same(player_pos,grip.player_pos) or not grip_adjacent(adv.pos,cart.pos) then
        lose_grip(book,cart)
        return
    end
    if travelling() then
        local adventure = df.global.adventure
        -- Entering the native map keeps the local map loaded until its first
        -- movement. Carry the original container through that transition.
        if adventure.travel_not_moved ~= 0
                and dfhack.items.moveToInventory(cart,adv,df.inv_item_role_type.Hauled,-1) then
            grip.travel = true
            save_book()
        else
            if adventure.dungeon_screen then simulate(adventure.dungeon_screen,'A_END_TRAVEL') end
            show_message(cart_message(CART_TRAVEL_BLOCKED,cart))
        end
    end
    return cart
end

function current(adv)
    return update(adv)
end

function hands_busy(adv)
    return current(adv) ~= nil
end

function has_grip(book)
    return book and book.handcart ~= nil or false
end

function start(adv,cart)
    local _,book = held(adv)
    if not book or not is_ground_cart(cart) or not grip_adjacent(adv.pos,cart.pos) then
        return false, is_cart(cart) and cart_message('Stand next to the %s on the ground.',cart)
            or 'Stand next to a cart on the ground.'
    end
    local held_cart = current(adv)
    if held_cart then return false,cart_message(CART_HELD,held_cart) end
    local animal = hands.led_animal(adv)
    if animal then return false,hands.animal_release_message(animal) end
    if not able_to_hold(adv) then return false,cart_message('You need a free hand and steady footing to pull the %s.',cart) end
    if not startable(adv) then return false,cart_message(NOT_READY,cart) end
    if not usable_surface(adv.pos,true) or not usable_surface(cart.pos,true) then return false,cart_message(CART_BLOCKED,cart) end
    book.handcart = {id=cart.id,player_pos=absolute(adv.pos),cart_pos=absolute(cart.pos)}
    save_book()
    return true,cart_message('You take hold of the %s.',cart)
end

function release(adv)
    local cart = current(adv)
    if not cart then return false,NO_CART end
    local grip,book = held(adv)
    if grip.travel then
        if travelling() or not clear_tile(adv.pos,adv.pos,true)
                or not dfhack.items.moveToGround(cart,adv.pos) then
            return false,cart_message(CART_LANDING_BLOCKED,cart)
        end
    end
    end_grip(book)
    return true,cart_message('You let go of the %s.',cart)
end

function can_reverse(adv)
    local cart = current(adv)
    if not cart then return false,NO_CART end
    if not is_ground_cart(cart) or not reverse_destination(adv,cart) then return false,cart_message(CART_BLOCKED,cart) end
    return true
end

local function movement_key(dx,dy,dz)
    local suffix = dz < 0 and '_DOWN' or dz > 0 and '_UP' or ''
    for _,dir in ipairs(directions) do
        if dir[2] == dx and dir[3] == dy then return 'A_MOVE_'..dir[1]..suffix end
    end
end

local function walk(adv,cart,to,cart_to,key)
    if pending or not startable(adv) then return false,cart_message(NOT_READY,cart) end
    local screen = df.global.adventure.dungeon_screen
    if not screen then return false,cart_message(NOT_READY,cart) end
    local from = adv.pos
    local path,adventure = adv.path,df.global.adventure
    local old_goal,old_dest = path.goal,point(path.dest.x,path.dest.y,path.dest.z)
    local old_control,old_state = adv.dungeon_control,adventure.player_control_state
    key = key or movement_key(to.x-from.x,to.y-from.y,to.z-from.z)
    pending = {unit=adv.id,cart=cart.id,player_to=absolute(to),cart_to=absolute(cart_to),
        time=dfhack.getTickCount()}
    simulate(screen,key)
    -- Feed submits the destination before the game processes the step. Keep
    -- the native step only if it goes to exactly the tile we checked.
    if df.unit_path_goal[path.goal] == 'AdventureMove' and not same(path.dest,to) then
        path.goal,adv.dungeon_control,adventure.player_control_state = old_goal,old_control,old_state
        path.dest:assign(old_dest)
        pending = nil
        return false,cart_message(CART_BLOCKED,cart)
    end
    update(adv)
    if pending and taking_input() then
        pending = nil
        return false,cart_message(CART_BLOCKED,cart)
    end
    return true
end

function reverse(adv)
    local cart = current(adv)
    if not cart then return false,NO_CART end
    local behind = is_ground_cart(cart) and reverse_destination(adv,cart)
    if not behind then return false,cart_message(CART_BLOCKED,cart) end
    return walk(adv,cart,cart.pos,behind)
end

local function movement_destination(from,dx,dy,dz)
    local to = shift(from,dx,dy,dz)
    if dz == 0 then
        -- Ordinary directional movement follows the native ramp edge at
        -- either end. Explicit directions can also name a different level.
        local shape = shape_at(to)
        if shape == df.tiletype_shape.RAMP_TOP then
            to = shift(to,0,0,-1)
        elseif shape == df.tiletype_shape.WALL and shape_at(from) == df.tiletype_shape.RAMP then
            to = shift(to,0,0,1)
        end
    end
    return to
end

local function follow_destination(cart,from,to)
    if grip_adjacent(cart,to) then return cart end
    if grip_adjacent(cart,from) and grip_adjacent(from,to) then
        if cart_step(cart,from,from) then return from end
        if cart.z == from.z and from.z == to.z then return end
    end
    -- On the slope, a nearby corner can connect the two levels even when
    -- the tile just vacated cannot carry the wheels along the same edge.
    for _,dir in ipairs(directions) do
        for dz=-1,1 do
            local next_pos = shift(cart,dir[2],dir[3],dz)
            if grip_adjacent(next_pos,to) and cart_step(cart,next_pos,from) then return next_pos end
        end
    end
end

local function attempt(adv,cart,dx,dy,dz)
    local from = adv.pos
    local to = movement_destination(from,dx,dy,dz)
    if same(to,cart.pos) then
        if not reverse_destination(adv,cart) then return false,cart_message(CART_BLOCKED,cart) end
        if offer_reverse and offer_reverse(adv) then return true end
        return false,cart_message(CART_REVERSE,cart)
    end
    if not (player_step(from,to) and usable_surface(to,true,true)) then
        return false,cart_message(CART_BLOCKED,cart)
    end
    local cart_to = follow_destination(cart.pos,from,to)
    if not cart_to then return false,cart_message(CART_BLOCKED,cart) end
    return walk(adv,cart,to,cart_to,movement_key(dx,dy,dz))
end

function guard_panels(adv,cart,animal)
    hands.guard_panels(adv,cart_message(CART_HELD,cart),owns_menu_option,animal,not is_ground_cart(cart))
end

local function mouse_step(adv,cart)
    local adventure = df.global.adventure
    if pending or not startable(adv) then return true end
    local mouse = dfhack.gui.getMousePos()
    if mouse and adjacent(adv.pos,mouse) then
        local _,occ = dfhack.maps.getTileFlags(mouse)
        if occ and (occ.unit or occ.unit_grounded) then
            show_message(cart_message(CART_HELD,cart))
            return true
        end
    end
    -- Replay the click to let DF distinguish map movement from its own
    -- buttons. A map click only stages a path during feed. Cancel it
    -- before logic runs and check the first step just like a direction key.
    local path = adv.path
    local old_goal = path.goal
    local old_dest = point(path.dest.x,path.dest.y,path.dest.z)
    local old_control = adv.dungeon_control
    local old_state = adventure.player_control_state
    simulate(adventure.dungeon_screen,'_MOUSE_L')
    local goal = df.unit_path_goal[path.goal]
    if goal and (goal == 'AdventureMove' or goal:match('^AdventureAutomove'))
        and (path.goal ~= old_goal or not same(old_dest,path.dest)) then
        local target = point(path.dest.x,path.dest.y,path.dest.z)
        path.goal, adv.dungeon_control, adventure.player_control_state = old_goal,old_control,old_state
        path.dest:assign(old_dest)
        if not same(target,adv.pos) then
            local dx = math.max(-1, math.min(1, target.x-adv.pos.x))
            local dy = math.max(-1, math.min(1, target.y-adv.pos.y))
            local dz = math.max(-1, math.min(1, target.z-adv.pos.z))
            local _,reason = attempt(adv,cart,dx,dy,dz)
            show_message(reason)
        end
    else
        if travelling() then update(adv) else guard_panels(adv,cart) end
    end
    return true
end

function on_input(adv,keys,cart)
    if hands.is_dispatching() then return false end
    cart = cart or current(adv)
    if not cart then return false end
    if travelling() then
        return not is_transport(adv,cart) and not keys.A_END_TRAVEL and not keys.LEAVESCREEN or false
    end
    guard_panels(adv,cart)
    local local_map = dfhack.gui.matchFocusString('dungeonmode/Default')
    if hands.restrict_input(keys,cart_message(CART_HELD,cart),local_map) then return true end
    if not local_map then return false end
    -- A blocked landing retains the cart in the native inventory until a
    -- subsequent move brings it to a safe tile.
    if not is_ground_cart(cart) then return false end
    -- A map click can dismiss an announcement and stage movement at once.
    if keys._MOUSE_L and df.global.adventure.dungeon_screen then
        return mouse_step(adv,cart)
    end
    for _,dir in ipairs(directions) do
        local name = dir[1]
        local key = 'A_MOVE_'..name
        local dz = keys[key..'_UP'] and 1 or keys[key..'_DOWN'] and -1
        if dz or keys[key] or keys['A_CARE_MOVE_'..name] then
            local _,reason = attempt(adv,cart,dir[2],dir[3],dz or 0)
            show_message(reason)
            return true
        end
    end
    for key,pressed in pairs(keys) do
        if pressed == true and type(key) == 'string' and (key:match('^A_MOVE_.*UP')
            or key:match('^A_MOVE_.*DOWN') or key == 'A_CARE_MOVE_UPDOWN') then
            show_message(cart_message(CART_BLOCKED,cart))
            return true
        end
    end
    return false
end

