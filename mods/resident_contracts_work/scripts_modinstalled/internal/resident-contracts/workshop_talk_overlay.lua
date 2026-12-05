-- Standalone conversation provider when the residents plugin is absent.
--@ module=true
local overlay=require('plugins.overlay')
local native=reqscript('internal/resident-contracts/native_conversation')
local workshop=reqscript('internal/resident-contracts/workshop_conversation')
local session
local owned={}

local function host() return reqscript('resident-contracts') end

local function ui()
    return df.global.game.main_interface.adventure.conversation
end

function reset()
    if next(owned) and dfhack.isWorldLoaded() then native.discard(ui(),owned) end
    session,owned=nil,{}
end

local function sync(force)
    if not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return end
    local c=ui()
    if not c.open or c.selecting_conversation or not c.conv_actce then reset();return end
    if c.selecting_tact or c.entering_conv_string_filter then return end
    local first=c.conv_choice_info[0]
    if not first then reset();return end
    local adv=dfhack.world.getAdventurer()
    local book=adv and host().get_book(adv)
    local npc,key
    if book then npc,key=workshop.context(c,adv,book) end
    local signature=table.concat({native.address(c.conv_actce),c.conv_actce.menu,
        native.address(first),#c.conv_actce.turns,key or ''},'/')
    if not force and session==signature and
            (not next(owned) or c.conv_choice_info[1] and native.tagged(c.conv_choice_info[1],owned)) then return end
    native.discard(c,owned)
    session=signature
    if not npc then return end
    local base=native.base_row(c.conv_choice_info)
    if base then native.inject(c,base,workshop.rows(c,adv,book,npc),c.conv_choice_info,owned) end
end

Conversation=defclass(nil,overlay.OverlayWidget)
Conversation.ATTRS{desc='Companion workshop work in native conversations',default_enabled=true,
    viewscreens='dungeonmode',frame={w=0,h=0}}

function Conversation:render()
    sync()
end

function Conversation:onInput(keys)
    if not next(owned) then return false end
    local c=ui()
    if not c.open or c.selecting_conversation or c.selecting_tact or
            c.entering_conv_string_filter and not keys._MOUSE_L then return false end
    local action=native.action_at_input(c,keys,owned)
    if not action then return false end
    local ok,err=pcall(action.run)
    host().save()
    if not ok then dfhack.printerr(err) end
    c.choice_scroll_position=0
    sync(true)
    return true
end

Conversation.overlay_ondisable=reset
