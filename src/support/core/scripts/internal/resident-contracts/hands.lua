-- Hand availability and native action limits shared by activities that occupy a hand.
--@ module=true
local gui=require('gui')
local feedback=reqscript('internal/resident-contracts/feedback')
local cart,lead
local dispatching,last_message,last_message_ms

function configure_cart(transport)
    cart=transport
end

function configure_lead(animal_leading)
    lead=animal_leading
end

function led_animal(adv)
    return lead and lead.current(adv)
end

function animal_release_message(animal)
    return lead and lead.release_message(animal)
end

function cart_busy(adv)
    return cart and cart.hands_busy(adv) or false
end

function cart_recorded(book)
    return cart and cart.has_grip(book) or false
end

function reset()
    dispatching,last_message,last_message_ms=nil,nil,nil
end

function is_dispatching()
    return dispatching
end

local MAX_ONE_HAND_MASS = 10

local blocked_keys = {
    'A_ATTACK', 'A_WRESTLE', 'A_COMBAT_ATTACK', 'A_THROW', 'A_SHOOT', 'A_NOCK',
    'A_INV_DRAW_WEAPON', 'A_INV_WEAR', 'A_INV_REMOVE', 'A_INTERACT', 'A_ACTION',
    'A_ABILITY', 'A_JUMP', 'A_HOLD', 'A_BUILDING', 'A_CONSTRUCTION',
    'A_PERFORM', 'A_MOVEMENT_SWIM', 'A_STANCE',
}
local blocked_panels = {'attack', 'aim_projectile', 'jump', 'create', 'abilities', 'perform'}
local pickup_classes = {
    adventure_environment_pick_up_ground_itemst=true,
    adventure_environment_pick_up_building_itemst=true,
    adventure_environment_pick_up_building_item_contentsst=true,
    adventure_environment_take_item_from_containerst=true,
    adventure_environment_take_from_pack_animalst=true,
}
local inspect_classes = {
    adventure_option_view_itemst=true,
    adventure_option_view_unitst=true,
    adventure_option_talk_new_conversationst=true,
    adventure_option_talk_existing_conversationst=true,
    adventure_option_start_shoutingst=true,
}

function show_message(message)
    if not message then return end
    local now = dfhack.getTickCount()
    if last_message == message and now-last_message_ms < 1200 then return end
    last_message, last_message_ms = message, now
    feedback.show(message)
end

function free_hands(adv)
    local occupied, seen = 0, {}
    for _,entry in ipairs(adv.inventory) do
        local part = entry.body_part_id
        if part >= 0 and not seen[part] and (entry.mode == df.inv_item_role_type.Weapon
            or entry.mode == df.inv_item_role_type.Hauled) then
            occupied = occupied+1
            seen[part] = true
        end
    end
    return adv.status2.limbs_grasp_count-occupied
end

function held_items(adv)
    local items,seen={},{}
    local parts=adv.body.body_plan.body_parts
    local status=adv.body.components.body_part_status
    for _,entry in ipairs(adv.inventory) do
        local part,item=entry.body_part_id,entry.item
        if item and part>=0 and part<#parts and parts[part].flags.GRASP and not status[part].missing and
                (entry.mode==df.inv_item_role_type.Weapon or entry.mode==df.inv_item_role_type.Hauled) and
                not seen[item.id] then
            seen[item.id]=true
            items[#items+1]=item
        end
    end
    return items
end

function simulate(screen,key)
    dispatching = true
    local ok,err = pcall(gui.simulateInput,screen,key)
    dispatching = nil
    if not ok then error(err) end
end

function travelling()
    local modes = df.ui_advmode_menu
    local menu = df.global.adventure.menu
    return menu == modes.Travel or menu == modes.TravelSleep
end

local function option_is_one_handed(option, spare_hand)
    local class = tostring(option._type):match('^<type: ([%w_]+)>$')
    if inspect_classes[class] then return true end
    if not spare_hand then return false end
    if class == 'adventure_environment_pick_vegetationst' then return true end
    if not pickup_classes[class] then return false end
    return light_pickup(option:getPickupItem())
end

function light_pickup(item)
    if not item or (cart and cart.is_cart(item)) then return false end
    if not item.flags.weight_computed then item:calculateWeight() end
    local mass = item.weight
    return mass.whole < MAX_ONE_HAND_MASS or (mass.whole == MAX_ONE_HAND_MASS and mass.fraction == 0)
end

function guard_panels(adv,message,owns_menu_option,animal,block_inventory)
    local adventure = df.global.adventure
    local modes = df.ui_advmode_menu
    if adventure.menu == modes.Build then
        simulate(adventure.dungeon_screen,'LEAVESCREEN')
        show_message(message)
    end
    local ai = df.global.game.main_interface.adventure
    local options = ai.option_list
    if options.open and not options.doing_pickup_amount then
        -- The map menu also contains extension rows which check their own
        -- requirements. Filter the original DF actions in the same list.
        local hand = free_hands(adv) >= 2
        for i=#options.option-1,0,-1 do
            local option = options.option[i]
            if not (owns_menu_option and owns_menu_option(option)) then
                local release = animal and df.adventure_movement_stop_lead_animalst:is_instance(option)
                    and option.animal == animal
                if not release and not option_is_one_handed(option,hand) then
                    options.option:erase(i)
                    option:delete()
                end
            end
        end
        if #options.option == 0 then
            options.open = false
            show_message(message)
        else
            options.scroll_position=math.min(options.scroll_position or 0,#options.option-1)
        end
    end
    for _,panel in ipairs(blocked_panels) do
        if ai[panel].open then
            ai[panel].open = false
            show_message(message)
        end
    end
    local inventory = ai.inventory
    if inventory.open then
        local context = df.adventure_interface_inventory_context_type[inventory.context]
        local put_in=context=='PUT_IN' or context=='PUT_IN_DESTINATION'
        if block_inventory or (put_in and free_hands(adv)<2) or
                context == 'THROW' or context == 'INTERACT' or context == 'INTERACT_LIST'
            or context == 'WEAR' or context == 'REMOVE' then
            inventory.open = false
            show_message(message)
        end
    end
end

function restrict_input(keys,message,local_map)
    if not local_map then
        if df.global.game.main_interface.adventure.inventory.open and keys.A_INV_DRAW_WEAPON then
            show_message(message)
            return true
        end
        return false
    end
    for _,key in ipairs(blocked_keys) do
        if keys[key] then show_message(message);return true end
    end
    return false
end
