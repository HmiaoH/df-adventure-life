-- Protect a private journal even when it is packed inside another barter good.
--@ module=true
local overlay=require('plugins.overlay')
local books=reqscript('internal/resident-contracts/books')
local native=reqscript('internal/resident-contracts/native_conversation')
local feedback=reqscript('internal/resident-contracts/feedback')
local journals_message='Personal journals cannot be sold or exchanged.'

function protected_good(item,seen)
    if not item or seen[item.id] then return false end
    seen[item.id]=true
    if books.is_personal_journal(item) then return true end
    for _,child in ipairs(dfhack.items.getContainedItems(item)) do
        if protected_good(child,seen) then return true end
    end
    return false
end

-- Recheck the goods on both sides in this input event. The native Mark all
-- action leaves zero amounts on selected rows, and closed containers can
-- carry goods that are not exposed as selected rows.
function blocked_offer(barter)
    if not barter.good or not barter.goodflag then return end
    local seen={}
    for side=0,1 do
        for index,item in ipairs(barter.good[side]) do
            local flag=barter.goodflag[side][index]
            if flag and flag.selected and protected_good(item,seen) then return journals_message end
        end
    end
end

Guard=defclass(Guard,overlay.OverlayWidget)
Guard.ATTRS{desc='Keep private journals out of native barter',default_enabled=true,
    viewscreens='dungeonmode',frame={w=0,h=0}}

function Guard:onInput(keys)
    local barter=df.global.game.main_interface.adventure.barter
    if not native.barter_submit(barter,keys) then return end
    local restriction=blocked_offer(barter)
    if restriction then feedback.show(restriction);return true end
end
