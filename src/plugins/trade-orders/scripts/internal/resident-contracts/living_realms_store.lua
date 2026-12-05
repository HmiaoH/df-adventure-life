--@ module=true
-- Living Realms persistent record layouts. All writes use an expected
-- byte-for-byte baseline and a retryable journal before LR opens its stores.
local json=require('json')
local quality=reqscript('internal/resident-contracts/living_realms_quality')
local prefix='living-realms/'
local journal='resident-contracts/trade-orders/living-realms-pending'

function read(name)
    return dfhack.persistent.getWorldDataString(prefix..name)
end

local function decode(raw)
    if not raw then return end
    local ok,value=pcall(json.decode,raw)
    if ok then return value end
end

function document(name,version)
    local raw=read(name)
    local value=decode(raw)
    if raw and (type(value)~='table' or value.version~=version or type(value.data)~='table') then
        return nil,'layout:'..name
    end
    return {raw=raw,data=value and value.data or {}}
end

function records(name,version,previous,older)
    local raw=read(name)
    local value=decode(raw)
    if raw and (type(value)~='table' or type(value.version)~='number' or
            (value.version~=version and value.version~=previous and value.version~=older) or type(value.ids)~='table') then
        return nil,'layout:'..name
    end
    local result={name=name,version=value and value.version or version,raw=raw,rows={},ids=value and value.ids or {}}
    local length=0
    for index in pairs(result.ids) do
        if math.type(index)~='integer' or index<1 then return nil,'layout:'..name end
        length=length+1
    end
    local id_type=type(result.ids[1])
    for index=1,length do
        local id=result.ids[index]
        if type(id)~=id_type or (type(id)~='string' and math.type(id)~='integer')
                or result.rows[tostring(id)]~=nil then return nil,'layout:'..name end
        local record=read(name..'/'..id)
        if not record then return nil,'missing-record:'..name..'/'..id end
        result.rows[tostring(id)]=record
    end
    return result
end

function stocks(raw,layout)
    if raw=='[]' then return {},{} end
    if type(raw)~='string' then return end
    local amounts,levels,length={},{},0
    for key,value in raw:gmatch('%[([^%]]-):([^:%]]*)%]') do
        local amount,parts=value:match('^([^|]*)|(.*)$')
        local number=tonumber(amount or value)
        if not number or number<0 or number~=number or number==math.huge or amounts[key] then return end
        if parts then
            if layout==1 then return end
            local vector={}
            for part in (parts..','):gmatch('([^,]*),') do
                local count=tonumber(part)
                if not count then return end
                vector[#vector+1]=count
            end
            if not quality.valid_vector(vector,number) then return end
            levels[key]=vector
        end
        amounts[key]=number
        length=length+#key+#value+3
    end
    if length>0 and length==#raw then return amounts,levels end
end

function encode_stocks(stock,levels)
    local keys,rows={},{}
    for key in pairs(stock) do keys[#keys+1]=key end
    table.sort(keys)
    for _,key in ipairs(keys) do
        local vector=levels and levels[key]
        local amount=number_text(stock[key])
        if vector then
            local parts={}
            for grade,count in ipairs(vector) do parts[grade]=number_text(count) end
            amount=amount..'|'..table.concat(parts,',')
        end
        rows[#rows+1]='['..key..':'..amount..']'
    end
    return #rows>0 and table.concat(rows) or '[]'
end

-- LR 0.5 uses a point in saved numbers even when Lua formats with a comma.
local decimal_mark=('%.1f'):format(0.5):sub(2,-2)
function number_text(value)
    local raw=('%.17g'):format(value)
    if decimal_mark~='.' then
        local first,last=raw:find(decimal_mark,1,true)
        if first then return raw:sub(1,first-1)..'.'..raw:sub(last+1) end
    end
    return raw
end

local function finite_number(s)
    local n=tonumber(s)
    return n and n==n and math.abs(n)<math.huge and n or nil
end

function account(raw,version)
    local a,b,c,d=raw:match('^(%S+) (%S+) (%S+) (%S+)$')
    if not a then a,b,c=raw:match('^(%S+) (%S+) (%S+)$') end
    if not a or version and (version==3)~=(d~=nil) then return end
    a,b=finite_number(a),finite_number(b)
    if not (a and b and finite_number(c) and (not d or finite_number(d))) then return end
    -- The LR wage and running mean of daily upkeep are opaque to our economy.
    return a,b,tonumber(c),d and tonumber(d),c..(d and ' '..d or '')
end

function decode_record(raw)
    local data=decode(raw)
    return type(data)=='table' and data or nil
end

-- Emit finite numbers at full precision, including quantities nested in a
-- convoy. Empty native arrays decode as empty tables in LR and back.
local function quoted_string(value, scalars)
    local quoted=scalars[value]
    if not quoted then
        quoted=json.encode(value)
        scalars[value]=quoted
    end
    return quoted
end

local function encode_value(v, scalars)
    local kind=type(v)
    if kind=='number' then
        if v==0 then return 1/v<0 and '-0' or '0' end
        -- %g first converts to a double. Within its exact integer range,
        -- tostring emits the identical decimal representation.
        if math.type(v)=='integer' and v>=-9007199254740992 and v<=9007199254740992 then return tostring(v) end
        local formatted=scalars[v]
        if not formatted then
            formatted=number_text(v)
            if v==v then scalars[v]=formatted end
        end
        return formatted
    end
    if kind=='string' then return quoted_string(v,scalars) end
    if kind=='boolean' then return v and 'true' or 'false' end
    if kind~='table' then return json.encode(v) end
    local parts={}
    if #v>0 then
        for i,value in ipairs(v) do parts[i]=encode_value(value,scalars) end
        return '['..table.concat(parts,',')..']'
    end
    for key in pairs(v) do parts[#parts+1]=key end
    table.sort(parts)
    for i,key in ipairs(parts) do parts[i]=quoted_string(tostring(key),scalars)..':'..encode_value(v[key],scalars) end
    return '{'..table.concat(parts,',')..'}'
end

function encode_record(v)
    return encode_value(v,{})
end

function change(changes,key,old,new)
    if old~=new then changes[#changes+1]={key=key,old=old or false,new=new or false} end
end

function change_records(changes,records,replacements,output_version)
    local present={}
    for _,id in ipairs(records.ids) do present[tostring(id)]=id end
    local added_or_removed=false
    for key,replacement in pairs(replacements) do
        local id=tostring(key)
        if not present[id] and replacement then
            present[id]=tonumber(id) or id
            added_or_removed=true
        elseif present[id] and replacement==false then
            present[id]=nil
            added_or_removed=true
        end
        change(changes,records.name..'/'..id,records.rows[id],replacement)
    end
    if added_or_removed or output_version and output_version~=records.version then
        local ids={}
        for _,id in pairs(present) do ids[#ids+1]=id end
        table.sort(ids)
        change(changes,records.name,records.raw,encode_record({version=output_version or records.version,ids=ids}))
    end
end

local function apply(changes,resuming)
    for _,row in ipairs(changes) do
        local current=read(row.key) or false
        if current~=row.old and (not resuming or current~=row.new) then
            return nil,'changed:'..row.key
        end
    end
    for _,row in ipairs(changes) do
        if row.new then
            dfhack.persistent.saveWorldDataString(prefix..row.key,row.new)
        else
            dfhack.persistent.deleteWorldData(prefix..row.key)
        end
    end
    dfhack.persistent.deleteWorldData(journal)
    return true
end

function recover()
    local raw=dfhack.persistent.getWorldDataString(journal)
    if not raw then return true end
    local pending=decode(raw)
    if type(pending)~='table' or pending.version~=1 or type(pending.changes)~='table' then
        return nil,'bad-handoff-journal'
    end
    return apply(pending.changes,true)
end

function write(changes)
    for _,row in ipairs(changes) do
        if (read(row.key) or false)~=row.old then return nil,'changed:'..row.key end
    end
    dfhack.persistent.saveWorldDataString(journal,json.encode({version=1,changes=changes}))
    return apply(changes,false)
end
