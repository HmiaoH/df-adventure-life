--@ module=true
local overlay=require('plugins.overlay')
local talk=reqscript('internal/resident-contracts/native_conversation')
local cargo=reqscript('internal/resident-contracts/pack_cargo')
local items=reqscript('internal/resident-contracts/barter_items')
local feedback=reqscript('internal/resident-contracts/feedback')
local role=df.inv_item_role_type
local exchange
local injected_choices,added_targets={},{}

local function interface()
    return df.global.game.main_interface.adventure
end

local function adventurer()
    return dfhack.isMapLoaded() and dfhack.world.isAdventureMode() and dfhack.world.getAdventurer()
end

local function partner(c,actor)
    if not actor or not c.open or c.selecting_conversation or not c.conv_act or not c.conv_actce then return end
    local animal=talk.partner(c,actor)
    if cargo.reachable(actor,animal) then return animal end
end

function conversation(c,actor)
    return partner(c,actor)~=nil
end

local function movable(item,actor,animal)
    if not item then return false end
    local owner=dfhack.items.getOwner(item)
    local f=item.flags
    return not (f.hidden or f.forbid or f.artifact or f.artifact_mood or f.in_job or f.removed or
        f.garbage_collect or f.in_building or owner and owner.id~=actor.id and owner.id~=animal.id)
        and #item.specific_refs==0
end

local function inventory(actor,animal,side)
    local holder=side==0 and animal or actor
    local entries,by_id,checked={},{},{}
    local function visit(item,entry,offered)
        if not movable(item,actor,animal) then return false end
        if checked[item.id]~=nil then return checked[item.id] end
        checked[item.id]=false
        local all_movable=true
        for _,child in ipairs(dfhack.items.getContainedItems(item)) do
            if not visit(child,entry,true) then all_movable=false end
        end
        if offered and all_movable and item.world_data_id==-1 then
            local row={item=item,holder=holder,mode=entry.mode,part=entry.body_part_id,
                parent=dfhack.items.getContainer(item)}
            entries[#entries+1]=row
            by_id[item.id]=row
        end
        checked[item.id]=all_movable
        return all_movable
    end
    for _,entry in ipairs(holder.inventory) do
        visit(entry.item,entry,entry.mode==role.Hauled or side==1 and entry.mode==role.Weapon)
    end
    return entries,by_id
end

local vector_fields={'good','goodflag','good_amount','master_type_a_type','master_type_a_subtype','master_type_a_expanded',
    'current_type_a_type','current_type_a_subtype','current_type_a_expanded','current_type_a_on','current_type_a_flag'}

local function reset_sheet(b)
    for side=0,1 do
        for _,field in ipairs(vector_fields) do b[field][side]:resize(0) end
        b.currency_trade[side],b.max_currency[side]=0,0
        b.scroll_position_item[side],b.scrolling_item[side]=0,false
        b.item_filter[side],b.entering_item_filter[side]='',false
    end
    b.your_currency:resize(0)
    b.merchant_currency:resize(0)
    b.entering_amount,b.entering_ask_currency,b.entering_offer_currency=0,0,0
    b.amount_str=''
end

local function fill(b,side,actor,animal)
    local goods=inventory(actor,animal,side)
    table.sort(goods,function(a,b)
        local x,y=a.item,b.item
        if x:getType()~=y:getType() then return x:getType()<y:getType() end
        if x:getSubtype()~=y:getSubtype() then return x:getSubtype()<y:getSubtype() end
        return x.id<y.id
    end)
    local groups,index={},0
    for _,row in ipairs(goods) do
        local item=row.item
        local kind,sub=item:getType(),item:getSubtype()
        local key=kind..'/'..sub
        b.good[side]:insert('#',item)
        b.good_amount[side]:insert('#',0)
        if not groups[key] then
            groups[key]=true
            b.master_type_a_type[side]:insert('#',kind)
            b.master_type_a_subtype[side]:insert('#',sub)
            b.current_type_a_type[side]:insert('#',kind)
            b.current_type_a_subtype[side]:insert('#',sub)
            index=index+1
        end
    end
    b.goodflag[side]:resize(#goods)
    b.current_type_a_flag[side]:resize(index)
    for _,field in ipairs({'master_type_a_expanded','current_type_a_expanded','current_type_a_on'}) do
        local values=b[field][side]
        values:resize(index)
        for i=0,index-1 do values[i]=true end
    end
    for i=0,index-1 do b.current_type_a_flag[side][i].can_do_select=true end
    b.i_height[side]=3*(index+#goods)
end

function active(b)
    local s=exchange
    return s and b.open and b.merchant and b.merchant.id==s.animal
        and b.your_trader and b.your_trader.id==s.actor or false
end

local function valid_exchange(b,actor)
    return actor and actor.id==exchange.actor and b.conv==exchange.event and cargo.reachable(actor,b.merchant)
end

local function close(b)
    if active(b) then
        b.open=false
        reset_sheet(b)
        b.merchant,b.your_trader,b.conv=nil,nil,nil
    end
    exchange=nil
end

function open(c,actor)
    if not actor or actor~=adventurer() then return false end
    local animal=partner(c,actor)
    local b=interface().barter
    if not animal or b.open then return false end
    reset_sheet(b)
    b.merchant,b.your_trader,b.conv=animal,actor,c.conv_actce
    b.personal,b.demand_only,b.strong_affiliation_bonus=true,false,false
    b.zone=nil
    b.buildlists=0
    b.talkline=df.talk_line_type.NONE
    fill(b,0,actor,animal)
    fill(b,1,actor,animal)
    exchange={actor=actor.id,animal=animal.id,event=b.conv}
    b.open=true
    return true
end

local function restore(row,item)
    if row.parent then return dfhack.items.moveToContainer(item,row.parent) end
    return dfhack.items.moveToInventory(item,row.holder,row.mode,row.part)
end

local function undo(row)
    if row.item==row.piece then return restore(row,row.item) end
    if not dfhack.items.remove(row.piece) then return restore(row,row.piece) end
    dfhack.items.setOwner(row.piece,nil)
    row.item:setStackSize(row.size)
    return true
end

function submit(b,actor,on_ground)
    if not active(b) then return false end
    local animal=b.merchant
    if not valid_exchange(b,actor) then
        close(b)
        return false
    end
    local rows={}
    for side=0,1 do
        local _,available=inventory(actor,animal,side)
        for _,selection in ipairs(items.selected(b,side)) do
            local row=available[selection.item.id]
            if not row or row.item~=selection.item or selection.count<1 then
                feedback.show('The selected pack cargo is no longer available.')
                return false
            end
            row.count,row.size=selection.count,row.item:getStackSize()
            row.destination=side==0 and actor or animal
            row.on_ground=side==0 and on_ground
            rows[#rows+1]=row
        end
    end
    if #rows==0 then return false end
    local moved={}
    if on_ground then items.observe_ground_transfer(actor) end
    for _,row in ipairs(rows) do
        row.piece=items.move(row.item,row.count,function(item)
            if row.on_ground then return dfhack.items.moveToGround(item,actor.pos) end
            return dfhack.items.moveToInventory(item,row.destination,role.Hauled,-1)
        end,function(item) return restore(row,item) end)
        if not row.piece then
            for i=#moved,1,-1 do undo(moved[i]) end
            close(b)
            feedback.show('The selected pack cargo could not be moved.')
            return false
        end
        moved[#moved+1]=row
    end
    if on_ground then items.observe_ground_transfer(actor) end
    close(b)
    return true
end

local function release_targets(c)
    for i=#c.select_option-1,0,-1 do
        local option=c.select_option[i]
        local id=added_targets[talk.address(option)]
        if id and df.adventure_option_talk_new_conversationst:is_instance(option) and option.unit_id==id then
            c.select_option:erase(i)
            option:delete()
        end
    end
    added_targets={}
end

local function add_targets(c,actor)
    local class=df.adventure_option_talk_new_conversationst
    local found,kept={},{}
    local first=#c.select_option>0 and c.select_option[0]
    for _,option in ipairs(c.select_option) do
        if class:is_instance(option) then
            found[option.unit_id]=true
            local addr=talk.address(option)
            if added_targets[addr]==option.unit_id then kept[addr]=option.unit_id end
        end
    end
    added_targets=kept
    local p=actor.pos
    for _,animal in ipairs(dfhack.units.getUnitsInBox(p.x-9,p.y-9,p.z,p.x+9,p.y+9,p.z)) do
        if not found[animal.id] and cargo.reachable(actor,animal) and dfhack.maps.isTileVisible(animal.pos) then
            local option=class:new()
            option.unit_id,option.hfid=animal.id,animal.hist_figure_id
            option.option_list_context=first and first.option_list_context or df.adventure_interface_option_list_context_type.NONE
            c.select_option:insert('#',option)
            added_targets[talk.address(option)]=animal.id
        end
    end
end

local function trade_choices(c)
    local types=df.talk_choice_type
    local choices,managed={},{}
    for _,row in ipairs(c.conv_choice_info) do
        local address=talk.address(row)
        local kind=row.choice and row.choice.type
        local added=injected_choices[address]
        if added and talk.tagged(row,injected_choices) then
            managed[address]=added
        elseif (kind==types.Trade or kind==types.PersonalBarter) and #row.title.text>0 then
            choices[address]={ink=row.title.text[0].value}
        end
    end
    injected_choices=managed
    if next(choices) then
        if next(managed) then talk.discard(c,managed) end
        return choices
    end
    if not next(managed) and #c.conv_choice_info>0 and (c.conv_string_filter or '')=='' then
        local base=c.conv_choice_info[0]
        talk.inject(c,base,{{text='Trade',words='trade pack cargo',prominent=true}},c.conv_choice_info,managed)
    end
    return managed
end

Overlay=defclass(Overlay,overlay.OverlayWidget)
Overlay.ATTRS{desc='Exchange cargo with your pack animal in Adventure conversation',default_enabled=true,
    viewscreens='dungeonmode',fullscreen=true,frame={l=0,t=0,r=0,b=0}}
function Overlay:render(dc)
    local actor=adventurer()
    if not actor then return end
    local ui=interface()
    if exchange then
        if not active(ui.barter) or not valid_exchange(ui.barter,actor) then close(ui.barter) end
        return
    end
    local c=ui.conversation
    if c.open and c.selecting_conversation then add_targets(c,actor) end
    if partner(c,actor) and not c.selecting_tact and not c.entering_conv_string_filter then
        trade_choices(c)
    elseif next(injected_choices) then
        talk.discard(c,injected_choices)
    end
end
function Overlay:onInput(keys)
    local actor=adventurer()
    if not actor then return false end
    local ui=interface()
    local b,c=ui.barter,ui.conversation
    if active(b) then
        if not valid_exchange(b,actor) then close(b);return true end
        local editing=b.entering_amount~=0 or b.entering_item_filter[0] or b.entering_item_filter[1]
        if not editing and (keys.LEAVESCREEN or keys._MOUSE_R) then close(b);return true end
        if keys.A_BARTER_CURRENCY_1 or keys.A_BARTER_CURRENCY_2 or keys.A_BARTER_SHOW then return true end
        if not editing and talk.barter_submit(b,keys) then submit(b,actor);return true end
        return false
    end
    if partner(c,actor) and not b.open and not c.selecting_tact and not c.entering_conv_string_filter then
        local choices=trade_choices(c)
        if talk.action_at_input(c,keys,choices,false) then return open(c,actor) end
    end
    return false
end

function reset()
    if dfhack.isMapLoaded() then
        local ui=interface()
        close(ui.barter)
        if next(injected_choices) then talk.discard(ui.conversation,injected_choices) end
        if next(added_targets) then release_targets(ui.conversation) end
    end
    exchange,injected_choices,added_targets=nil,{},{}
end
Overlay.overlay_ondisable=reset
