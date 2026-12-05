--@ module=true
-- LR's sales table counts net exports in the current season and the four before it.
local store=reqscript('internal/resident-contracts/living_realms_store')
local season=403200//4
local seasons=5
local epsilon=1e-9
local windows

function configure(tuning,goods)
    windows=nil
    if not tuning or not goods then return end
    windows={}
    for _,good in ipairs(goods) do
        windows[good.id]=good.spoils_half_in_days and tuning.spoiling_sale_seasons or tuning.sale_seasons
    end
end

function decode(raw)
    local clock,body=raw:match('^(%d+)(%[.*)$')
    local at=clock and math.tointeger(tonumber(clock))
    if not at then return end
    local record={at=at,lines={}}
    local length=0
    for key,values in body:gmatch('%[([^%[%]]+):([^:%[%]]*)%]') do
        if record.lines[key] then return end
        local line={}
        local any=false
        for part in (values..','):gmatch('([^,]*),') do
            local n=tonumber(part)
            if not n or n~=n or math.abs(n)==math.huge then return end
            line[#line+1]=n
            if math.abs(n)>=epsilon then any=true end
        end
        if #line~=seasons or not any then return end
        record.lines[key]=line
        length=length+#key+#values+3
    end
    if length==#body then return record end
end

function encode(record)
    if not next(record.lines) then return false end
    local keys={}
    for key in pairs(record.lines) do keys[#keys+1]=key end
    table.sort(keys)
    local parts={tostring(record.at)}
    for _,key in ipairs(keys) do
        local values={}
        for i,n in ipairs(record.lines[key]) do values[i]=store.number_text(n) end
        parts[#parts+1]='['..key..':'..table.concat(values,',')..']'
    end
    return table.concat(parts)
end

local function empty(line)
    for _,n in ipairs(line) do if math.abs(n)>=epsilon then return false end end
    return true
end

function note(record,key,quantity,now)
    if not key or math.abs(quantity)<epsilon then return end
    local later=math.max(record.at,now)
    local age=(later//season)-(now//season)
    if age>=seasons then return end
    local shift=(later//season)-(record.at//season)
    if shift>0 then
        for name,line in pairs(record.lines) do
            for i=seasons,1,-1 do line[i]=line[i-shift] or 0 end
            if empty(line) then record.lines[name]=nil end
        end
    end
    local line=record.lines[key] or {0,0,0,0,0}
    line[age+1]=line[age+1]+quantity
    record.lines[key]=not empty(line) and line or nil
    record.at,record.changed=later,true
end

function demand(record,key,now)
    local line=key and record.lines[key]
    local window=line and windows and windows[key:match('^[^:]+')]
    if not window or window<=0 then return 0 end
    local at=math.max(record.at,now or record.at)
    local shift=(at//season)-(record.at//season)
    local total=0
    for i=1,seasons do
        local age=i-1+shift
        if age>window then break end
        total=total+line[i]*(age==window and 1-(at%season)/season or 1)
    end
    return math.max(0,total)
end
