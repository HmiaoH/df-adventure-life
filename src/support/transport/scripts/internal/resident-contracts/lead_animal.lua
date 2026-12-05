-- Right-click access to DF's native Adventure animal-leading actions.
--@ module=true
local gui=require('gui')
local feedback=reqscript('internal/resident-contracts/feedback')
local hand=reqscript('internal/resident-contracts/hands')
local positions=reqscript('internal/resident-contracts/map_position')
local relation=df.unit_relationship_type
local pending,last

local NO_HAND='You need a free hand to lead an animal.'
local CART='Let go of the cart before leading an animal.'
local NOT_READY='Finish your current action before handling an animal.'
local TARGET='Choose a tame animal next to you.'
local CANNOT_START='You could not start leading the %s.'
local CANNOT_STOP='You could not let go of the %s.'
local LOST='You lost your hold on the %s.'

local same,copy=positions.same,positions.copy

local function animal_type(unit)
    local caste=unit and dfhack.units.getCasteRaw(unit)
    return caste and not (caste.flags.CAN_SPEAK or caste.flags.CAN_LEARN)
end

local function available(unit)
    if not unit then return false end
    local f=unit.flags1
    return not (f.left or f.inactive or f.caged or f.chained or f.projectile or f.rider or f.ridden
            or f.active_invader or f.marauder or f.merchant or f.hidden_in_ambush)
        and dfhack.units.isAlive(unit) and not dfhack.units.isOpposedToLife(unit)
end

local function eligible(unit,adv)
    if not animal_type(unit) or not available(unit) or not dfhack.units.isTame(unit) then return false end
    local owner=unit.relationship_ids[relation.PetOwner]
    return unit.id~=adv.id and (owner<0 or owner==adv.id)
end

local function in_reach(adv,p)
    return same(adv.pos,p) or positions.adjacent(adv.pos,p)
end

local function local_actor(adv)
    return adv and dfhack.isMapLoaded() and dfhack.maps.getTileBlock(adv.pos)
end

local function stable(adv)
    local f,c=adv.flags1,adv.counters
    return dfhack.units.isAlive(adv) and not (f.rider or f.on_ground or f.projectile or f.caged or adv.flags2.swimming
        or c.unconscious>0 or c.stunned>0 or c.webbed>0 or adv.relationship_ids[relation.RiderMount]>=0)
end

local function ready(adv)
    if not local_actor(adv) then return false end
    local g=df.global.adventure
    return g.menu==df.ui_advmode_menu.Default and not g.tactical_mode and not g.reaction_moment.open
        and g.player_control_state==df.adventure_game_loop_type.TAKING_INPUT
        and adv.dungeon_control==df.dungeon_control_state.PROMPT and g.dungeon_screen
        and not adv.job.current_job and g.local_working.type==df.adventure_work_type.NONE
end

local function draggee(adv)
    return adv and df.unit.find(adv.relationship_ids[relation.Draggee])
end

local function linked(adv,unit)
    return unit and adv.relationship_ids[relation.Draggee]==unit.id
        and unit.relationship_ids[relation.Dragger]==adv.id
end

function current(adv)
    if not local_actor(adv) then return end
    local unit=draggee(adv)
    if linked(adv,unit) and animal_type(unit) and available(unit) then return unit end
end

function release_message(unit)
    return ('Stop leading the %s first.'):format(dfhack.units.getReadableName(unit))
end

local function remove_link(adv,unit,id)
    if adv.relationship_ids[relation.Draggee]==id then adv.relationship_ids[relation.Draggee]=-1 end
    if unit and unit.relationship_ids[relation.Dragger]==adv.id then unit.relationship_ids[relation.Dragger]=-1 end
end

function finish_at_restraint(adv,unit)
    if pending or not linked(adv,unit) then return false end
    remove_link(adv,unit,unit.id)
    last=nil
    return true
end

function reset()
    pending,last=nil,nil
end

function update(adv)
    if not local_actor(adv) then
        if last and dfhack.isMapLoaded() then
            local previous=df.unit.find(last.actor)
            if previous and not dfhack.units.isAlive(previous) then
                remove_link(previous,df.unit.find(last.id),last.id)
                reset()
            end
        end
        return
    end
    if pending and pending.actor~=adv.id then pending=nil end
    if last and last.actor~=adv.id then last=nil end
    if pending then
        local target=df.unit.find(pending.id)
        local established=linked(adv,target) or false
        local expecting=pending.starting
        if established==expecting then
            feedback.show((expecting and 'You lead the %s.' or 'You stop leading the %s.'):format(pending.name))
            if not expecting then remove_link(adv,target,pending.id) end
            pending=nil
            if not expecting then last=nil end
        elseif ready(adv) and dfhack.getTickCount()-pending.time>=500 then
            feedback.show((expecting and CANNOT_START or CANNOT_STOP):format(pending.name))
            pending=nil
        end
    end
    local unit=current(adv)
    if unit and stable(adv) and hand.free_hands(adv)>0 and dfhack.maps.getTileBlock(unit.pos) then
        if not last or last.id~=unit.id then last={actor=adv.id,id=unit.id,name=dfhack.units.getReadableName(unit)} end
        return unit
    end
    local suspect=unit or draggee(adv)
    if not pending and (last or animal_type(suspect)) then
        local id=last and last.id or suspect.id
        remove_link(adv,df.unit.find(id),id)
        feedback.show(LOST:format(last and last.name or dfhack.units.getReadableName(suspect)))
        last=nil
    elseif not pending and not suspect and adv.relationship_ids[relation.Draggee]>=0 and ready(adv) then
        -- The local map is ready, but the stored partner is absent.
        adv.relationship_ids[relation.Draggee]=-1
        feedback.show('You lost your hold on the animal.')
    end
end

-- Feed a single genuine movement option into DF. DF stages and executes the
-- native unit action, including movement, fatigue and both relationship IDs.
local function submit(adv,animal,starting)
    local m=df.global.game.main_interface.adventure.option_list
    if m.open or #m.option~=0 then return false end
    local old_next=adv.next_action_id
    local class=starting and df.adventure_movement_lead_animalst or df.adventure_movement_stop_lead_animalst
    local item=class:new()
    m.context=df.adventure_interface_option_list_context_type.DIRECT_CLICK
    m.context_pos:assign(animal.pos)
    m.scroll_position,m.scrolling,m.doing_pickup_amount=0,false,false
    item.option_list_context=m.context
    item.source:assign(adv.pos)
    item.dest:assign(animal.pos)
    item.animal=animal
    m.option:insert('#',item)
    m.open=true
    local ok,why=pcall(gui.simulateInput,df.global.adventure.dungeon_screen,'OPTION1')
    if #m.option>0 and m.option[0]==item then
        m.option:erase(0)
        item:delete()
        if #m.option==0 then m.open=false end
    end
    if not ok then dfhack.printerr(why);return false end
    if (linked(adv,animal) or false)==starting then return true end
    local action_type=starting and df.unit_action_type.LeadAnimal or df.unit_action_type.StopLeadAnimal
    for _,action in ipairs(adv.actions) do
        if action.id>=old_next and action.type==action_type then
            local data=starting and action.data.leadanimal or action.data.stopleadanimal
            if data.unit_id==animal.id then return true end
        end
    end
    return false
end

local function request(adv,animal,starting)
    local name=dfhack.units.getReadableName(animal)
    if not submit(adv,animal,starting) then return false,(starting and CANNOT_START or CANNOT_STOP):format(name) end
    pending={actor=adv.id,id=animal.id,name=name,starting=starting,time=dfhack.getTickCount()}
    return true
end

function start(adv,animal)
    if adv and (adv.flags1.rider or adv.relationship_ids[relation.RiderMount]>=0) then
        return false,'Dismount before leading an animal.'
    end
    if pending or not ready(adv) or not stable(adv) then return false,NOT_READY end
    local held=current(adv)
    if held then return false,release_message(held) end
    if hand.cart_busy(adv) then return false,CART end
    if hand.free_hands(adv)<1 then return false,NO_HAND end
    if not eligible(animal,adv) or not in_reach(adv,animal.pos) or not dfhack.maps.isTileVisible(animal.pos) then return false,TARGET end
    if adv.relationship_ids[relation.Draggee]>=0 or adv.relationship_ids[relation.Dragger]>=0
            or animal.relationship_ids[relation.Dragger]>=0 or animal.relationship_ids[relation.Draggee]>=0
            or animal.relationship_ids[relation.RiderMount]>=0 then
        return false,'This animal cannot be led right now.'
    end
    return request(adv,animal,true)
end

function release(adv)
    if pending or not ready(adv) then return false,NOT_READY end
    local unit=current(adv)
    if not unit then return false,'You are not leading an animal.' end
    return request(adv,unit,false)
end

local function row(text,run)
    return {text=text,run=function() local _,why=run();feedback.show(why) end}
end

local function has_native_option(options,class,unit)
    for _,option in ipairs(options or {}) do
        if class:is_instance(option) and option.animal and option.animal.id==unit.id then return true end
    end
end

function add_rows(rows,adv,pos,native_options)
    if not local_actor(adv) or not in_reach(adv,pos) or not dfhack.maps.isTileVisible(pos) then return end
    local unit=current(adv)
    if unit then
        if (same(adv.pos,pos) or same(unit.pos,pos)) and
                not has_native_option(native_options,df.adventure_movement_stop_lead_animalst,unit) then
            rows[#rows+1]=row(('Stop leading the %s'):format(dfhack.units.getReadableName(unit)),function() return release(adv) end)
        end
        return
    end
    local candidates=dfhack.units.getUnitsInBox(pos.x,pos.y,pos.z,pos.x,pos.y,pos.z,function(target)
        return eligible(target,adv)
    end)
    local names={}
    for _,target in ipairs(candidates) do
        local name=dfhack.units.getReadableName(target)
        names[name]=(names[name] or 0)+1
    end
    local origin=copy(pos)
    for _,target in ipairs(candidates) do
        local id,name=target.id,dfhack.units.getReadableName(target)
        if not has_native_option(native_options,df.adventure_movement_lead_animalst,target) then
            if names[name]>1 then name=('%s #%d'):format(name,id) end
            rows[#rows+1]=row(('Lead the %s'):format(name),function()
                local animal=df.unit.find(id)
                if not animal or not same(animal.pos,origin) then return false,TARGET end
                return start(adv,animal)
            end)
        end
    end
end
