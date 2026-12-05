-- Local game turns for a specifically accepted short commission.
--@ module=true
local gui=require('gui')
local orders=reqscript('internal/resident-contracts/orders')
-- Adventure's ordinary wait advances ten real local turns. This reaches
-- calendar ticks promptly even though they are coarser than local turns.
local clock=reqscript('internal/resident-contracts/work_clock').instance('A_WAIT',10)
local pending

local function close_wait()
    clock.stop()
    if pending then orders.set_wait(pending.order,false) end
    pending=nil
end

function stop()
    local stopped=pending~=nil
    close_wait()
    return stopped
end

function input(keys)
    if pending and not pending.closing and (keys.LEAVESCREEN or keys._MOUSE_R) then return stop() end
    return false
end

local function frame(run)
    if pending~=run then return end
    local adv=dfhack.world.getAdventurer()
    if not adv or adv.id~=run.adv or not dfhack.isMapLoaded() then return close_wait() end
    local main=reqscript('resident-contracts')
    local c=df.global.game.main_interface.adventure.conversation
    local npc=df.unit.find(run.npc)
    if not run.started then
        if c.open and not run.closed then
            run.closed=true
            run.closing=true
            gui.simulateInput(dfhack.gui.getCurViewscreen(true),'LEAVESCREEN')
            run.closing=nil
        elseif c.open or not npc or not orders.wait_here(run.order,adv,npc) or not clock.start(adv) then
            return close_wait()
        else
            run.started=true
            orders.set_wait(run.order,true)
        end
    else
        local o=run.order
        if o.state~='active' then
            local adventure=df.global.adventure
            if o.state~='stocked' or not npc or c.open or adventure.menu~=df.ui_advmode_menu.Default or
                    (run.finish_frames or 0)>=120 then return close_wait() end
            -- The native wait may still be settling when the order stocks.
            -- Keep the ordinary talk picker responsible for choosing the merchant.
            if not run.finish_frames then clock.stop();orders.set_wait(o,false) end
            run.finish_frames=(run.finish_frames or 0)+1
            if run.finish_frames%12==0 and adventure.wait_timer==0 and
                    adventure.player_control_state==df.adventure_game_loop_type.TAKING_INPUT then
                gui.simulateInput(dfhack.gui.getCurViewscreen(true),'A_TALK')
            end
        else
            if not npc or not orders.wait_here(o,adv,npc) or o.phase=='stalled' then return close_wait() end
            clock.update(adv,true,function() main.update() end)
            if not clock.is_active() and o.state=='active' then return close_wait() end
        end
    end
    dfhack.timeout(1,'frames',function() frame(run) end)
end

function start(order,adv,npc)
    if pending or not orders.wait_here(order,adv,npc) then return false end
    pending={order=order,adv=adv.id,npc=npc.id}
    local run=pending
    dfhack.timeout(1,'frames',function() frame(run) end)
    return true
end
