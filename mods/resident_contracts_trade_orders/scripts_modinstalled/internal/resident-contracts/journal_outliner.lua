--@ module=true

local function rows()
    return df.global.game.main_interface.adventure.journal_outliner.agreement_entry
end

local function identity(row)
    if row.ag or row.sq or row.so then return end
    return row.list_name:match('^Resident pin %[(%d+/%d+)%]$')
end

local function has_native(list,agreement)
    if not agreement then return false end
    for _,row in ipairs(list) do
        if row.ag and row.ag.id==agreement then return true end
    end
    return false
end

function shows_native(agreement)
    return has_native(rows(),agreement)
end

function sync(list, pin)
    if pin and has_native(list,pin.native_agreement) then pin=nil end
    local found
    for i=#list-1,0,-1 do
        local row=list[i]
        local id=identity(row)
        if id then
            if pin and id==pin.id and not found then
                found=row
            else
                list:erase(i)
                row:delete()
            end
        end
    end
    if not pin then return end
    if not found then
        found=df.agreement_entryst:new()
        found.list_name='Resident pin ['..pin.id..']'
        list:insert('#',found)
    end
    if found.p_list_name~=pin.caption then
        found.simple_list_name=pin.caption:lower()
        found.p_list_name=pin.caption
    end
    found.ax,found.ay=pin.x,pin.y
end

function refresh(pin)
    sync(rows(),pin)
end

-- 53.17 draws 31 columns on the right, with a two-column inset for the title.
-- Each entry takes six rows. Match the painted title before using its box.
function painted(list,pin,w,h,read_tile)
    if not pin or w<31 then return end
    local left=w-29
    local caption=pin.caption:sub(1,29)
    for i,row in ipairs(list) do
        if identity(row)==pin.id then
            local title_y=9+6*i
            if title_y>=h then return end
            for offset=1,#caption do
                local tile=read_tile(left+offset-1,title_y)
                if not tile or tile.ch~=caption:byte(offset) then return end
            end
            return left,title_y
        end
    end
end

function hit(list,pin,x,y,w,h,read_tile)
    if not (x and y and x>=w-31 and x<w and y>=8 and y<h) then return end
    local _,title_y=painted(list,pin,w,h,read_tile)
    return title_y and y>=title_y-1 and y<=title_y+4
end

function position(pin)
    local w,h=dfhack.screen.getWindowSize()
    return painted(rows(),pin,w,h,dfhack.screen.readTile)
end

function journal_position(row_text,count)
    local offset=math.max(0,#row_text-13)
    local start,displayed,total
    for position,n,size in row_text:sub(offset+1):gmatch('()(%d+)/(%d+)') do
        start,displayed,total=position+offset,tonumber(n),tonumber(size)
    end
    if not start or total~=count or displayed<1 or displayed>count then return end
    local title=row_text:sub(1,start-1):gsub('%s+$','')
    if title~='' then return title,displayed-1 end
end

function clicked(pin)
    local x,y=dfhack.screen.getMousePos()
    local w,h=dfhack.screen.getWindowSize()
    return hit(rows(),pin,x,y,w,h,dfhack.screen.readTile)
end

function reset()
    refresh(nil)
end

dfhack.onStateChange.resident_contracts_outliner=function(sc)
    if sc==SC_MAP_UNLOADED or sc==SC_WORLD_UNLOADED then reset() end
end
