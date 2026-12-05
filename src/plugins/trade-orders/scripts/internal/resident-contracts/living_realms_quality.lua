--@ module=true
-- Living Realms stores five counts above ordinary work, in ascending order.
-- The ordinary count is the remainder of each line's amount.
local trace=1e-9
local highest=5

local function nonnegative(n)
    return type(n)=='number' and n>=0 and n<math.huge
end

local function total(levels)
    local sum=0
    for grade=1,highest do sum=sum+levels[grade] end
    return sum
end

function valid_vector(levels,amount)
    if not nonnegative(amount) or type(levels)~='table' then return false end
    local size=0
    for grade,count in pairs(levels) do
        if math.type(grade)~='integer' or grade<1 or grade>highest or not nonnegative(count) then
            return false
        end
        size=size+1
    end
    return size==highest and total(levels)<=amount+trace
end

function valid(levels,amounts)
    if levels==nil then return true end
    if type(levels)~='table' or type(amounts)~='table' then return false end
    for key,vector in pairs(levels) do
        if type(key)~='string' or not valid_vector(vector,amounts[key]) then return false end
    end
    return true
end

function same(left,right)
    for grade=1,highest do
        if (left and left[grade] or 0)~=(right and right[grade] or 0) then return false end
    end
    return true
end

function for_grade(grade,amount)
    if not nonnegative(grade) or grade%1~=0 or grade>highest then return end
    local vector={0,0,0,0,0}
    if grade>0 then vector[grade]=amount end
    return vector
end

function units(levels,amount,grade)
    if grade>0 then return levels and levels[grade] or 0 end
    return levels and math.max(0,amount-total(levels)) or amount
end

function mean(levels,amount)
    if not levels or amount<=0 then return 0 end
    local weighted=0
    for grade=1,highest do weighted=weighted+grade*levels[grade] end
    return math.min(highest,weighted/amount)
end

function merge(by_key,key,given)
    if not given or total(given)==0 then return end
    local kept=by_key[key] or {0,0,0,0,0}
    for grade=1,highest do kept[grade]=kept[grade]+given[grade] end
    by_key[key]=kept
end

-- With no explicit split, withdrawal takes the same share of every grade.
-- A physical transfer may instead name the exact whole items that moved.
function adjust(by_key,key,held,delta,given)
    if given and not valid_vector(given,math.abs(delta)) then return nil,'invalid-stock-quality' end
    if delta>=0 then
        merge(by_key,key,given)
        return
    end
    local kept=by_key[key]
    local amount=math.min(-delta,held)
    local taken={0,0,0,0,0}
    if given then
        if amount-total(given)>units(kept,held,0)+trace then return nil,'insufficient-stock-quality' end
        for grade=1,highest do
            local available=units(kept,held,grade)
            if given[grade]>available+trace then return nil,'insufficient-stock-quality' end
            taken[grade]=math.min(given[grade],available)
        end
    elseif kept and amount>0 then
        for grade=1,highest do taken[grade]=kept[grade]*(amount/held) end
    end
    if kept then
        for grade=1,highest do kept[grade]=kept[grade]-taken[grade] end
        if amount==held or total(kept)==0 then by_key[key]=nil end
    end
    if total(taken)>0 then return taken end
end
