-- Vehicle actions contributed to the adventure map option list.
--@ module=true
local hand=reqscript('internal/resident-contracts/handcart')
local draft=reqscript('internal/resident-contracts/draft_cart')
local cargo=reqscript('internal/resident-contracts/cart_cargo')
local hands=reqscript('internal/resident-contracts/hands')
local map_menu=reqscript('internal/resident-contracts/map_menu')
local positions=reqscript('internal/resident-contracts/map_position')
local function main() return reqscript('resident-contracts') end
local same,adjacent=positions.same,positions.adjacent
local function row(text,run) return {text=text,run=run} end

local function cart_at(pos,id)
    local cart=df.item.find(id)
    return hand.is_ground_cart(cart) and same(cart.pos,pos) and cart or nil
end

local function outcome(ok,message)
    if message then hand.show_message(message) end
    return ok
end

local function cart_actions(context,a,book,cart,back)
    local pos=context.pos
    local id=cart.id
    local held=hand.current(a)
    local rows={}
    local name=dfhack.items.getReadableDescription(cart)
    local function add(text,action)
        rows[#rows+1]=row(text:format(name),function()
            local actor,target=context.current(),cart_at(pos,id)
            if actor and target then action(actor,target) end
        end)
    end
    local tied=book.draft_cart and book.draft_cart.item_id==id
    if held and held.id==id then
        add('Let go of the %s',function(actor) outcome(hand.release(actor)) end)
        if hand.can_reverse(a) then add('Reverse the %s one step',function(actor) outcome(hand.reverse(actor)) end) end
    elseif not held then
        if hand.grip_adjacent(a.pos,cart.pos) and not tied then
            add('Take hold of the %s',function(actor,target)
                if not (book.draft_cart and book.draft_cart.item_id==id) then
                    main().pause_work(actor);outcome(hand.start(actor,target))
                end
            end)
        end
        if #cargo.take_rows(a,cart)>0 then
            add('Take items out of the %s',function(actor,target)
                local contents=cargo.take_rows(actor,target)
                if #contents>0 then return context.open(contents,back) end
                hand.show_message(('There is nothing you can take from the %s.'):format(name))
            end)
        end
        if tied then add('Unhitch the %s',function(actor)
            if not (book.draft_cart and book.draft_cart.item_id==id) then return end
            local ok,why=draft.detach(book,actor)
            if ok then main().save() end
            outcome(ok,why)
        end) end
    end
    return rows
end

function add_rows(rows,a,book,context)
    local pos,back=context.pos,context.back
    local held=hand.current(a)
    local vehicles={}
    local in_reach=same(a.pos,pos) or adjacent(a.pos,pos)
    if held and same(a.pos,pos) and not hand.is_ground_cart(held) then
        rows[#rows+1]=row(('Let go of the %s'):format(dfhack.items.getReadableDescription(held)),
            function() outcome(hand.release(a)) end)
    end
    local block=dfhack.maps.getTileBlock(pos)
    for _,id in ipairs(block and block.items or {}) do
        local item=df.item.find(id)
        if item and item.flags.on_ground and not item.flags.hidden and not item.flags.removed
                and same(item.pos,pos) and (hand.is_cart(item) or item:isTrackCart()) then
            -- The engine renders the actual item icon/name and opens its native inspection sheet.
            rows[#rows+1]={view_item=id}
            if hand.is_ground_cart(item) and (not held or held.id==id) and
                    (in_reach or hand.grip_adjacent(a.pos,item.pos)) then vehicles[#vehicles+1]=item end
        end
    end
    for _,cart in ipairs(vehicles) do
        if #vehicles==1 then
            for _,action in ipairs(cart_actions(context,a,book,cart,back)) do rows[#rows+1]=action end
        else
            local id=cart.id
            local function open_cart()
                local actor,target=context.current(),cart_at(pos,id)
                if actor and target then context.open(cart_actions(context,actor,book,target,open_cart),back) end
            end
            rows[#rows+1]=row(dfhack.items.getReadableDescription(cart)..' #'..id,open_cart)
        end
    end
    if in_reach and held and not book.draft_cart then
        local animals={}
        for _,animal in ipairs(draft.nearby_animals(a)) do
            if same(animal.pos,pos) then animals[#animals+1]=animal end
        end
        local name=dfhack.items.getReadableDescription(held)
        for _,animal in ipairs(animals) do
            local animal_id,cart_id=animal.id,held.id
            local label=#animals==1 and ('Hitch the %s to this animal'):format(name)
                or ('Hitch the %s to %s'):format(name,dfhack.units.getReadableName(animal))
            rows[#rows+1]=row(label,function()
                local actor=context.current()
                local cart=actor and hand.current(actor)
                local unit=df.unit.find(animal_id)
                if cart and cart.id==cart_id and unit and same(unit.pos,pos) then
                    local ok,why=draft.hitch(book,actor,unit,cart)
                    if ok then book.handcart=nil;hand.reset();main().save() end
                    outcome(ok,why)
                end
            end)
        end
    elseif in_reach and book.draft_cart then
        local tether=book.draft_cart
        local animal,cart=df.unit.find(tether.animal_id),df.item.find(tether.item_id)
        if animal and hand.is_ground_cart(cart) and same(animal.pos,pos) then
            rows[#rows+1]=row(('Unhitch the %s'):format(dfhack.items.getReadableDescription(cart)),function()
                local actor=context.current()
                if actor and book.draft_cart==tether then
                    local ok,why=draft.detach(book,actor)
                    if ok then main().save() end
                    outcome(ok,why)
                end
            end)
        end
    end

end

function offer_reverse(a)
    local cart=hand.current(a)
    if not cart or not hand.can_reverse(a) then return end
    local id,pos=cart.id,positions.copy(cart.pos)
    return map_menu.open_choices(a,{row(('Reverse the %s one step'):format(dfhack.items.getReadableDescription(cart)),function()
        if cart_at(pos,id) then outcome(hand.reverse(a)) end
    end)},nil,nil,pos)
end
