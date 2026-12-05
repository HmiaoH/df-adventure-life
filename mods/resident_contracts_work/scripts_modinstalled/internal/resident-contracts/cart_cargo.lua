-- Supply native container pickup rows for a grounded wheelbarrow.
--@ module=true
local carts=reqscript('internal/resident-contracts/handcart')
local hands=reqscript('internal/resident-contracts/hands')
local positions=reqscript('internal/resident-contracts/map_position')

local function reachable(adv,cart)
    return adv and carts.is_ground_cart(cart) and not carts.hands_busy(adv)
        and (positions.same(adv.pos,cart.pos) or positions.adjacent(adv.pos,cart.pos))
end

local function available(item)
    local flags=item.flags
    return not (flags.removed or flags.garbage_collect or flags.in_job or flags.in_building or flags.construction)
end

-- When called with a previously published row, check that it still refers to the
-- same local actor, cart and direct contents before the native handler runs it.
local function take_option(adv,pos,cart_id,item_id,published)
    local cart,item=df.item.find(cart_id),df.item.find(item_id)
    if not reachable(adv,cart) or not positions.same(cart.pos,pos) or not item
            or not available(item) or dfhack.items.getContainer(item)~=cart then return end
    local free=hands.free_hands(adv)
    if free<1 or hands.led_animal(adv) and (free<2 or not hands.light_pickup(item)) then return end
    if published then return published.item==item and published.container==cart end
    local option=df.adventure_environment_take_item_from_containerst:new()
    option.item,option.container=item,cart
    option.player_pos:assign(adv.pos)
    option.target_pos:assign(cart.pos)
    return option
end

function take_rows(adv,cart)
    local rows={}
    if not reachable(adv,cart) then return rows end
    local free,leading=hands.free_hands(adv),hands.led_animal(adv)
    if free<1 or leading and free<2 then return rows end
    local cart_id,pos=cart.id,positions.copy(cart.pos)
    for _,item in ipairs(dfhack.items.getContainedItems(cart)) do
        if available(item) and dfhack.items.getContainer(item)==cart and (not leading or hands.light_pickup(item)) then
            local item_id=item.id
            rows[#rows+1]={native_slot=function(actor,published)
                return take_option(actor,pos,cart_id,item_id,published)
            end}
        end
    end
    return rows
end
