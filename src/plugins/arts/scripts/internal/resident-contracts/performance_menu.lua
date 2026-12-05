-- The native performance list owns drawing, scroll state and shortcuts. Its
-- working choice vector borrows the engine's options until an editor page is
-- shown, then temporarily borrows the page's inactive choice records.
--@ module=true
local screen=dfhack.screen
local page
local row_height=3
local caption_width=74

local function replace(vector,slots)
    vector:resize(0)
    for _,slot in ipairs(slots) do vector:insert('#',slot) end
end

local function redraw()
    df.global.gps.force_full_display_count=math.max(1,df.global.gps.force_full_display_count)
    screen.invalidate()
end

function capture(menu)
    local choices={}
    for _,choice in ipairs(menu.choice) do choices[#choices+1]=choice end
    return {actor=menu.un,mode=menu.mode,choices=choices,scroll=menu.scroll_position_choice,
        filter=menu.filter_str,entering_filter=menu.entering_filter}
end

local function matches(menu,original)
    return menu.un==original.actor and menu.mode==original.mode
end

local function owns(menu,slots)
    if #menu.choice~=#slots then return false end
    for i,slot in ipairs(slots) do if menu.choice[i-1]~=slot then return false end end
    return true
end

local function restore(menu,current)
    page=nil
    if not dfhack.isMapLoaded() then return end
    local original=current.original
    if not matches(menu,original) or not owns(menu,current.slots) then return end
    menu.color_box_choice=nil
    replace(menu.choice,original.choices)
    menu.scroll_position_choice=original.scroll
    menu.scrolling_choice=false
    menu.filter_str,menu.entering_filter=original.filter,original.entering_filter
    for _,slot in ipairs(current.slots) do slot:delete() end
    return true
end

function dismiss(menu,owner)
    if page and page.owner==owner then restore(menu,page) end
end

function suspend(menu,owner,original)
    dismiss(menu,owner)
    if matches(menu,original) and owns(menu,original.choices) then
        menu.open=false
        redraw()
        return true
    end
end

local function marker(i) return ('RCP%06dZ'):format(i) end

function show(menu,owner,original,entries,back,scroll)
    if page then
        if page.owner~=owner or not restore(menu,page) then return end
    end
    if not matches(menu,original) or not owns(menu,original.choices) then return end
    local rows,slots={},{}
    for _,entry in ipairs(entries) do rows[#rows+1]=entry end
    if back then rows[#rows+1]={text='Back',run=function(_,position) back(position) end} end
    if #rows==0 then return end
    for i=1,#rows do
        local slot=df.performance_menu_choicest:new()
        -- Synthetic rows must never dispatch the engine's compose operation.
        slot.type=df.performance_menu_choice_type.NONE
        slot.id=-1
        slot.list_name=marker(i)
        slot.print_name,slot.simple_filter_name=slot.list_name,slot.list_name
        slots[i]=slot
    end
    replace(menu.choice,slots)
    menu.color_box_choice=nil
    menu.filter_str,menu.entering_filter='',false
    menu.scrolling_choice=false
    local _,height=screen.getWindowSize()
    local capacity=math.max(original.capacity or 0,math.min(8,math.max(1,height//row_height-4)))
    menu.scroll_position_choice=math.max(0,math.min(scroll or 0,#rows-capacity))
    page={owner=owner,original=original,entries=entries,rows=rows,slots=slots,back=back}
    menu.open=true
    redraw()
    return true
end

function active(menu,owner)
    if page and page.owner==owner and menu.open and matches(menu,page.original) and owns(menu,page.slots) then
        return page
    end
end

local function at(x,y,text)
    for i=1,#text do
        local tile=screen.readTile(x+i-1,y)
        if not tile or tile.ch~=text:byte(i) then return false end
    end
    return true
end

local function shortcut(row)
    local key=df.interface_key['OPTION'..row]
    return key and screen.getKeyDisplay(key):byte()
end

local function shortcut_at(x,y,row)
    local tile=x and screen.readTile(x,y)
    return tile and tile.ch==shortcut(row)
end

local function locate(current,scroll)
    local w,h=screen.getWindowSize()
    local first=marker(scroll+1)
    local b=current.bounds
    -- A newly displayed page or a different screen size needs a fresh anchor.
    if b and b.w==w and b.h==h and (at(b.x,b.y,first) or shortcut_at(b.key_x,b.y,1)) then return b end
    for y=0,h-1 do
        for x=0,w-#first do
            local tile=screen.readTile(x,y)
            if tile and tile.ch==first:byte() and at(x,y,first) then
                b={x=x,y=y,w=w,h=h,right=math.min(x+caption_width,w-1)}
                for column=x-1,math.max(0,x-8),-1 do
                    if shortcut_at(column,y,1) then b.key_x=column;break end
                end
                current.bounds=b
                return b
            end
        end
    end
end

function render_rows(menu,current)
    local scroll=menu.scroll_position_choice
    local b=locate(current,scroll)
    local rendered={}
    current.visible={}
    if not b then return rendered end
    for i=1,20 do
        local index=scroll+i
        local entry=current.rows[index]
        local y=b.y+row_height*(i-1)
        if not entry or y>=b.h then break end
        local label=marker(index)
        if at(b.x,y,label) then
            local fill=screen.readTile(b.x+#label,y) or {bg=COLOR_BLACK}
            screen.fillRect({ch=32,fg=fill.fg,bg=fill.bg},b.x,y,b.x+#label-1,y)
        elseif not shortcut_at(b.key_x,y,i) then
            break
        end
        current.visible[i]=index
        rendered[i]={x=b.x,y=y,w=b.right-b.x,text=entry.text,read_only=entry.read_only}
    end
    local capacity=#rendered
    if capacity>0 and (not current.original.capacity or capacity>current.original.capacity) then
        current.original.capacity=capacity
    end
    return rendered
end

local function native_scroll(keys)
    return keys.STANDARDSCROLL_UP or keys.STANDARDSCROLL_DOWN or keys.STANDARDSCROLL_PAGEUP
        or keys.STANDARDSCROLL_PAGEDOWN or keys.CONTEXT_SCROLL_UP or keys.CONTEXT_SCROLL_DOWN
        or keys.CONTEXT_SCROLL_PAGEUP or keys.CONTEXT_SCROLL_PAGEDOWN or keys.ADVENTURE_LIST_SCROLL_UP
        or keys.ADVENTURE_LIST_SCROLL_DOWN or keys.ADVENTURE_LIST_SCROLL_PAGEUP
        or keys.ADVENTURE_LIST_SCROLL_PAGEDOWN or keys._MOUSE_WHEEL_UP or keys._MOUSE_WHEEL_DOWN
end

local function mouse_target(current)
    local x,y=screen.getMousePos()
    local b=current.bounds
    if not x or not y or not b then return end
    if y>=b.y-5 and y<b.y-1 and x>=b.right-4 and x<=b.right+12 then return 'back' end
    if y>=b.y-1 and x>b.right then return 'scroll' end
    if x<b.x-7 or y<b.y-1 then return end
    return current.visible[(y-b.y+1)//row_height+1]
end

function input(menu,owner,keys)
    local current=active(menu,owner)
    if not current then return false end
    if native_scroll(keys) then return false end
    local scroll=menu.scroll_position_choice
    local target
    if keys.LEAVESCREEN or keys._MOUSE_R or keys.A_PERFORM then
        target='back'
    elseif keys._MOUSE_L or keys._MOUSE_L_DOWN or keys._MOUSE_L_UP then
        local mouse=mouse_target(current)
        if mouse=='scroll' then return false end
        if keys._MOUSE_L then target=mouse end
    else
        for i=1,20 do
            if keys['OPTION'..i] then
                target=scroll+i
                break
            end
        end
    end
    local entry=current.rows[target]
    if target=='back' and current.back then
        if restore(menu,current) then current.back(scroll) end
    elseif entry and not entry.read_only and entry.run then
        if restore(menu,current) then
            entry.run(function() show(menu,owner,current.original,current.entries,current.back,scroll) end,scroll,target)
        end
    end
    return true
end
