-- Use the same native input hooks for activities that occupy a hand.
--@ module=true
local overlay=require('plugins.overlay')
local hands=reqscript('internal/resident-contracts/hands')
local map_menu=reqscript('internal/resident-contracts/map_menu')
local cart,lead

function configure(transport)
    cart=transport
    hands.configure_cart(transport)
end

function configure_lead(animal_leading)
    lead=animal_leading
    hands.configure_lead(animal_leading)
end

function reset()
    hands.reset()
    if lead then lead.reset() end
end

Controls=defclass(Controls,overlay.OverlayWidget)
Controls.ATTRS{
    desc='Move and handle items while pulling a cart',
    default_enabled=true,viewscreens='dungeonmode',frame={w=0,h=0},
    overlay_onupdate_max_freq_seconds=0,
}

local function adventurer()
    if dfhack.world.isAdventureMode() then return dfhack.world.getAdventurer() end
end

function Controls:onInput(keys)
    if hands.is_dispatching() then return false end
    local adv=adventurer()
    local vehicle=cart and cart.current(adv)
    if vehicle then return cart.on_input(adv,keys,vehicle) end
    local animal=hands.led_animal(adv)
    if not animal or hands.travelling() then return false end
    local message=hands.animal_release_message(animal)
    hands.guard_panels(adv,message,map_menu.owns_option,animal)
    return hands.restrict_input(keys,message,dfhack.gui.matchFocusString('dungeonmode/Default'))
end

function Controls:overlay_onupdate()
    local adv=adventurer()
    local animal=lead and lead.update(adv)
    local vehicle=cart and cart.update(adv)
    if not (vehicle or animal) or hands.travelling() then return end
    if vehicle then
        cart.guard_panels(adv,vehicle,animal)
    else
        hands.guard_panels(adv,hands.animal_release_message(animal),map_menu.owns_option,animal)
    end
end
