--@ module=true

-- Reject a missing later ingredient or an overcommitted shared stack before
-- enumerating combinations of otherwise interchangeable items in earlier slots.
local function enough_supply(slots,items)
    local seen,capacity,needed={},0,0
    for _,slot in ipairs(slots) do
        local eligible=0
        for _,candidate in ipairs(slot.items) do
            local id=candidate.item.id
            local count=items[id].count
            if count>=candidate.minimum then
                local amount=count*candidate.unit
                eligible=eligible+amount
                local previous=seen[id] or 0
                if amount>previous then
                    -- Different slots can count the same bar as one piece
                    -- or in metal units. This quick bound must be optimistic.
                    capacity=capacity+amount-previous
                    seen[id]=amount
                end
            end
        end
        if eligible<slot.amount then return false end
        needed=needed+slot.amount
    end
    return capacity>=needed
end

local function search(slots,items,picks)
    local counts,chosen={},{}
    for id,entry in pairs(items) do counts[id]=entry.count end
    local function disjoint(id,tool)
        local parents=items[id].parents
        for _,earlier in ipairs(chosen) do
            local other=earlier.item.id
            if id==other and (tool or earlier.tool) then return false end
            local other_parents=items[other].parents
            if parents and parents[other] or other_parents and other_parents[id] then return false end
        end
        return true
    end

    local solve
    solve=function(index,remaining,first,selected)
        local slot=slots[index]
        if not slot then return #chosen>=#picks end
        if remaining<=0 then
            local next_slot=slots[index+1]
            return solve(index+1,next_slot and next_slot.amount or 0,1,{})
        end
        local pick=picks[#chosen+1]
        if pick and pick.slot~=slot.id then return false end
        local total=0
        for i=first,#slot.items do
            local entry=slot.items[i]
            if not selected[entry.item.id] then total=total+counts[entry.item.id]*entry.unit end
        end
        if total<remaining then return false end

        for i=first,#slot.items do
            local entry=slot.items[i]
            local id=entry.item.id
            if not selected[id] and (not pick or pick.id==id) and disjoint(id,slot.tool)
                    and (not slot.accepts or slot.accepts(entry.item,chosen)) then
                local needed=math.ceil(remaining/entry.unit)
                local exact=remaining//entry.unit
                local maximum=math.min(counts[id],slot.count and exact or math.max(entry.minimum,needed))
                for count=maximum,entry.minimum,-1 do
                    counts[id]=counts[id]-count
                    selected[id]=true
                    chosen[#chosen+1]={slot=slot.id,item=entry.item,count=count,remaining=remaining,
                        tool=slot.tool,pieces=count*(entry.pieces or 1)}
                    if solve(index,remaining-count*entry.unit,pick and 1 or i+1,selected) then return true end
                    chosen[#chosen]=nil
                    selected[id]=nil
                    counts[id]=counts[id]+count
                end
            end
        end
        return false
    end
    if #slots>0 and solve(1,slots[1].amount,1,{}) then return chosen end
end

-- Picks are a prefix of a complete assignment. Offer only choices that
-- leave enough supply for every remaining slot, even when filters overlap.
function plan(slots,items,picks,availability_only)
    if not enough_supply(slots,items) then
        if availability_only then return false end
        return
    end
    local solution=search(slots,items,picks)
    if availability_only then return solution~=nil end
    if not solution then return end
    local next_choice=solution[#picks+1]
    if not next_choice then return {complete=true,attached=solution} end

    local slot
    for _,entry in ipairs(slots) do
        if entry.id==next_choice.slot then slot=entry;break end
    end
    local options={}
    local proposed={table.unpack(picks)}
    for _,entry in ipairs(slot.items) do
        proposed[#picks+1]={slot=slot.id,id=entry.item.id}
        if search(slots,items,proposed) then options[#options+1]=entry.item end
    end
    return {name=slot.name,slot=slot.id,remaining=next_choice.remaining,tool=slot.tool,
        remaining_count=next_choice.remaining/(slot.dimension or 1),options=options}
end
