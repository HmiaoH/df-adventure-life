-- Reuse the native inventory for physical media and manuscript choices.
-- The visible vector borrows the underlying native item options. The editor
-- temporarily owns its own blank slots and restores the borrowed pointers
-- before opening another stock inventory page or a text editor.
--@ module=true
local gui=require('gui')
local utils=require('utils')
local native_rows=reqscript('internal/resident-contracts/native_conversation')
local feedback=reqscript('internal/resident-contracts/feedback')

local session,editor_page
local contexts=df.adventure_interface_inventory_context_type
local lists=df.adventure_inventory_option_list_type

local function inventory()
    return df.global.game.main_interface.adventure.inventory
end

local function intact(s)
    local inv=inventory()
    if not inv.open or inv.context~=contexts.MAIN or inv.context_item or #inv.option_current~=#s.items then return false end
    for i,entry in ipairs(s.items) do
        if inv.option_current[i-1]~=entry.slot then return false end
    end
    return true
end

local function replace(target,options)
    target:resize(0)
    for _,option in ipairs(options) do target:insert('#',option) end
end

local function invalidate()
    df.global.gps.force_full_display_count=math.max(1,df.global.gps.force_full_display_count)
    dfhack.screen.invalidate()
end

local function park(inv)
    inv.open=false
    inv.context,inv.context_item,inv.scrolling=contexts.NONE,nil,false
    invalidate()
end

function capture_editor(a,inv)
    if not inv.open or not inv.context_item then return end
    local actions={}
    for _,slot in ipairs(inv.option_current) do actions[#actions+1]=slot end
    return {actor=a.id,context=inv.context,item=inv.context_item,item_id=inv.context_item.id,
        started_from_main=inv.started_from_main,actions=actions}
end

local function inventory_has_focus(screen)
    if dfhack.gui.getCurViewscreen(true)~=screen then return false end
    for _,focus in ipairs(dfhack.gui.getFocusStrings(screen)) do
        if focus=='dungeonmode/Inventory' then return true end
    end
    return false
end

local function native_item_index(inv,item)
    for index,option in ipairs(inv.option_current) do
        if option:getItem()==item then return index end
    end
end

local function painted_inventory_shortcut(slot,shortcut)
    local ok,name=pcall(utils.call_with_string,slot,'getName')
    if not ok or not name or name=='' then return false end
    name=name:gsub('^%s+',''):sub(1,14):lower()
    if name=='' then return false end
    local w,h=dfhack.screen.getWindowSize()
    for y=0,h-1 do
        local line=native_rows.row_text(y,w)
        for letter,start in line:gmatch('%s([a-tA-T])%s+()') do
            if letter:lower():byte()-96==shortcut and line:sub(start,start+#name-1):lower()==name then
                return true
            end
        end
    end
    return false
end

function reopen_native(item,from_main,on_ready)
    local a=dfhack.world.getAdventurer()
    local screen=df.global.adventure.dungeon_screen
    if not a or not screen then return end
    local actor_id,item_id=a.id,item.id
    local context=from_main and contexts.MAIN or contexts.INTERACT
    local width,height=dfhack.screen.getWindowSize()
    local graphics=dfhack.screen.inGraphicsMode()

    local function current_inventory()
        local actor=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
        if actor and actor.id==actor_id and df.item.find(item_id)==item and
                dfhack.gui.getCurViewscreen(true)==screen then return inventory() end
    end
    local function verify_selection(opened)
        local inv=current_inventory()
        if not inv or not inv.open or
                (inv.context~=contexts.ONE_ITEM_FULL_LIST and inv.context~=contexts.INTERACT_LIST) then return end
        if inv.context_item==item and #inv.option_current>0 then
            on_ready()
        elseif opened and opened~=item and inv.context_item==opened and inventory_has_focus(screen) then
            -- Only unwind an unexpected child opened by our own shortcut.
            gui.simulateInput(screen,'LEAVESCREEN')
        end
    end
    local function locate(attempt,visible_count,previous)
        local inv=current_inventory()
        if not inv or inv.context_item or inv.open and inv.context~=context then return end
        local w,h=dfhack.screen.getWindowSize()
        if w~=width or h~=height or dfhack.screen.inGraphicsMode()~=graphics then return end
        if not inv.open or not inventory_has_focus(screen) then
            if attempt<8 then
                dfhack.timeout(1,'frames',function() locate(attempt+1,visible_count,previous) end)
            end
            return
        end
        local index=native_item_index(inv,item)
        if not index then return end
        local scroll=inv.scroll_position
        -- Native paging keeps this offset in its real range. An offset set
        -- directly can disagree with the offset used by the shortcut handler.
        local stride=previous and math.abs(scroll-previous) or 0
        visible_count=math.max(visible_count,stride)
        local shortcut=index-scroll+1
        if shortcut>=1 and shortcut<=20 and
                (shortcut<=visible_count or painted_inventory_shortcut(inv.option_current[index],shortcut)) then
            gui.simulateInput(screen,'OPTION'..shortcut)
            local opened=inv.context_item
            dfhack.timeout(1,'frames',function() verify_selection(opened) end)
            return
        end
        if previous==scroll or attempt>#inv.option_current+2 then return end
        local key=index<scroll and 'ADVENTURE_LIST_SCROLL_PAGEUP' or 'ADVENTURE_LIST_SCROLL_PAGEDOWN'
        gui.simulateInput(screen,key)
        dfhack.timeout(1,'frames',function() locate(attempt+1,visible_count,scroll) end)
    end
    if not inventory().open then
        gui.simulateInput(screen,from_main and 'A_INV_LOOK' or 'A_INTERACT')
    end
    dfhack.timeout(1,'frames',function() locate(1,0) end)
end

local function owns_editor_rows(page,inv)
    if #inv.option_current~=#page.rows then return false end
    for _,row in ipairs(page.rows) do
        if inv.option_current[row.index]~=row.slot then return false end
    end
    return true
end

local function close_editor(page)
    editor_page=nil
    if not dfhack.isMapLoaded() then return end
    local inv=inventory()
    local editor=page.editor
    local same_item=inv.context==editor.context and inv.context_item==editor.item
    if (not same_item and (inv.open or inv.context_item)) or not owns_editor_rows(page,inv) then return end
    replace(inv.option_current,editor.actions)
    for _,row in ipairs(page.rows) do row.slot:delete() end
    park(inv)
    return true
end

local function inventory_view()
    local w,h=dfhack.screen.getWindowSize()
    return ('%d/%d/%s'):format(w,h,tostring(dfhack.screen.inGraphicsMode()))
end

local function visible_scroll(count,visible,scroll,focus)
    if focus then
        focus=math.max(0,math.min(focus,count-1))
        scroll=math.max(focus-visible+1,math.min(scroll,focus))
    end
    return math.max(0,math.min(scroll,count-visible))
end

function open_editor_page(editor,entries,back,scroll,focus)
    local a=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
    if not editor or not a or a.id~=editor.actor or session or editor_page then return false end
    local inv=inventory()
    if inv.open or inv.context~=contexts.NONE or inv.context_item or df.item.find(editor.item_id)~=editor.item then return false end
    local rows,slots={},{}
    local function add(entry)
        local slot=df.adventure_optionst:new()
        rows[#rows+1]={label=entry.text,run=entry.run,read_only=entry.read_only,icon=entry.icon,slot=slot,index=#rows}
        slots[#slots+1]=slot
    end
    for _,entry in ipairs(entries) do add(entry) end
    add{text='Back',run=back}
    replace(inv.option_current,slots)
    local view=inventory_view()
    editor_page={editor=editor,rows=rows,back=back,requested_scroll=scroll or 0,focus=focus,view=view}
    inv.context,inv.context_item,inv.started_from_main=editor.context,editor.item,editor.started_from_main
    inv.scrolling=false
    local viewport=editor.viewport
    inv.scroll_position=viewport and viewport.view==view
        and visible_scroll(#rows,viewport.visible,scroll or 0,focus) or 0
    if viewport and viewport.view==view then editor_page.visible=math.min(#rows,viewport.visible) end
    inv.open=true
    invalidate()
    return true
end

-- The native structure exposes the scroll offset but no viewport length.
-- Use the row count painted by the inventory rather than setting a top row
-- past the position native Page Down would choose.
function fit_editor_scroll(page,visible)
    local view=inventory_view()
    if visible<#page.rows then page.editor.viewport={view=view,visible=visible} end
    local inv=inventory()
    local same_view=page.view==view
    local requested=same_view and page.requested_scroll or inv.scroll_position
    local focus=same_view and page.requested_scroll~=nil and page.focus or nil
    local scroll=visible_scroll(#page.rows,visible,requested,focus)
    page.view,page.requested_scroll=view,nil
    page.visible=visible
    if inv.scroll_position~=scroll then inv.scroll_position=scroll;invalidate() end
    return scroll
end

function editor_actions()
    local page=editor_page
    if not page then return end
    local inv=inventory()
    local editor=page.editor
    local a=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
    if not a or a.id~=editor.actor then close_editor(page);return end
    if not inv.open or inv.context~=editor.context or inv.context_item~=editor.item or not owns_editor_rows(page,inv) then
        if close_editor(page) then page.back() end
        return editor_page
    end
    return page
end

function choose_editor(row)
    local page=editor_actions()
    if not page or page.rows[row.index+1]~=row then return false end
    if row.read_only or not row.run then return true end
    local scroll=inventory().scroll_position
    if close_editor(page) then row.run(scroll,row.index) end
    return true
end

function cancel_editor()
    local page=editor_actions()
    if not page then return false end
    if close_editor(page) then page.back() end
    return true
end

local function done_at(x,y)
    if not x or not y then return false end
    local w,h=dfhack.screen.getWindowSize()
    if x<0 or x>=w or y<0 or y>=h then return false end
    local line=native_rows.row_text(y,w)
    local done=line:find('Done',1,true)
    return done and x>=done-4 and x<=done+6
end

function editor_cancel_key(keys)
    return keys.LEAVESCREEN or keys._MOUSE_R or keys.A_INV_LOOK
end

function editor_done_at_mouse()
    return done_at(dfhack.screen.getMousePos())
end

local function scroll_keys(keys)
    for _,name in ipairs{'STANDARDSCROLL_UP','STANDARDSCROLL_DOWN','STANDARDSCROLL_PAGEUP','STANDARDSCROLL_PAGEDOWN',
            'ADVENTURE_LIST_SCROLL_UP','ADVENTURE_LIST_SCROLL_DOWN','ADVENTURE_LIST_SCROLL_PAGEUP','ADVENTURE_LIST_SCROLL_PAGEDOWN',
            'CONTEXT_SCROLL_UP','CONTEXT_SCROLL_DOWN','CONTEXT_SCROLL_PAGEUP','CONTEXT_SCROLL_PAGEDOWN','_MOUSE_WHEEL_UP','_MOUSE_WHEEL_DOWN'} do
        if keys[name] and not keys._MOUSE_L then return true end
    end
    return false
end

function editor_native_input(keys)
    return keys._MOUSE_L or keys._MOUSE_L_DOWN or keys._MOUSE_L_UP or scroll_keys(keys)
end

local function close(s,reopen)
    session=nil
    if not s or not dfhack.isMapLoaded() or not intact(s) then return end
    local inv=inventory()
    replace(inv.option_current,s.actions)
    inv.context,inv.context_item,inv.started_from_main=s.context,s.item,s.started_from_main
    inv.scrolling=false
    inv.scroll_position=math.min(s.scroll,math.max(0,#inv.option_current-1))
    if reopen then s.back() end
    return inv
end

function reset()
    close(session)
    if editor_page then close_editor(editor_page) end
end

function active()
    if session and not intact(session) then session=nil end
    return session~=nil
end

function start(a,candidates,title,chosen,scroll,back,picker_scroll)
    local inv=inventory()
    if session or editor_page or not inv.open or not inv.context_item then return false end
    local ids={}
    for _,entry in ipairs(candidates) do ids[entry.id]=true end
    local items={}
    for _,slot in ipairs(inv.option[lists.MAIN]) do
        local item=slot:getItem()
        if item and ids[item.id] then
            local ok,name=pcall(utils.call_with_string,slot,'getName')
            items[#items+1]={slot=slot,id=item.id,name=ok and name or ''}
            ids[item.id]=nil
        end
    end
    if #items==0 then
        feedback.show('Open the main inventory to choose a carried book or blank medium.')
        return false
    end
    local actions={}
    for _,slot in ipairs(inv.option_current) do actions[#actions+1]=slot end
    session={actor=a.id,context=inv.context,item=inv.context_item,started_from_main=inv.started_from_main,
        scroll=scroll or inv.scroll_position,actions=actions,items=items,label=title,chosen=chosen,back=back}
    local options={}
    for _,entry in ipairs(items) do options[#options+1]=entry.slot end
    replace(inv.option_current,options)
    inv.context,inv.context_item,inv.scrolling,inv.scroll_position=contexts.MAIN,nil,false,
        math.min(picker_scroll or 0,#items-1)
    return true
end

local function key_row(s,line,offset)
    for key,letter,start in line:gmatch('()%s([a-zA-Z])%s+()') do
        local entry=s.items[offset+letter:lower():byte()-96]
        if entry and entry.name~='' then
            -- Native names can be clipped by the display width. Match the
            -- same row and shortcut before treating the left item area as a click.
            local n=math.min(#entry.name,14)
            if line:sub(start,start+n-1):lower()==entry.name:sub(1,n):lower() then
                return entry,key,start
            end
        end
    end
end

local function visible_row(s,x,y)
    local w,h=dfhack.screen.getWindowSize()
    for d=-1,1 do
        local row=y+d
        if row>=0 and row<h then
            local entry,key,start=key_row(s,native_rows.row_text(row,w),inventory().scroll_position)
            if entry and x>=key-8 and x<=start+55 then return entry end
        end
    end
end

function heading()
    if not active() then return end
    local inv=inventory()
    local w,h=dfhack.screen.getWindowSize()
    local s=session
    local signature=('%d/%d/%d'):format(w,h,inv.scroll_position)
    if s.signature~=signature then s.signature,s.left,s.top,s.attempts=signature,nil,nil,0 end
    if not s.left and s.attempts<2 then
        s.attempts=s.attempts+1
        for y=0,h-1 do
            local entry,key=key_row(s,native_rows.row_text(y,w),inv.scroll_position)
            if entry then
                s.left=math.max(0,key+10)
                s.top=math.max(0,y-4)
                break
            end
        end
    end
    return s.label,s.left or math.max(0,w//2-24),s.top or math.max(0,h//2-8)
end

function input(keys)
    if not active() then return false end
    local s=session
    local a=dfhack.world.getAdventurer()
    if not a or a.id~=s.actor or keys.LEAVESCREEN or keys._MOUSE_R or keys.A_INV_LOOK then
        close(s,true)
        return true
    end
    local inv=inventory()
    local entry
    for i=1,26 do
        if keys['OPTION'..i] then entry=s.items[inv.scroll_position+i];break end
    end
    if keys._MOUSE_L then
        local x,y=dfhack.screen.getMousePos()
        entry=x and y and visible_row(s,x,y)
        if not entry and x and y then
            local w,h=dfhack.screen.getWindowSize()
            if x<0 or x>=w or y<0 or y>=h then return true end
            if done_at(x,y) then close(s,true);return true end
        end
    end
    if entry then
        local picker_scroll=inv.scroll_position
        local restored=close(s)
        if restored then
            local editor=capture_editor(a,restored)
            park(restored)
            local function return_to_picker()
                local actor=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
                if not actor or actor.id~=s.actor or restored.open or restored.context~=contexts.NONE or
                        restored.context_item or df.item.find(editor.item_id)~=s.item then return end
                restored.context,restored.context_item,restored.started_from_main=s.context,s.item,s.started_from_main
                restored.open=true
                if not start(actor,s.items,s.label,s.chosen,s.scroll,s.back,picker_scroll) then s.back() end
                invalidate()
            end
            if s.chosen(entry.id,return_to_picker,editor)==false then return_to_picker() end
        end
        return true
    end
    return not scroll_keys(keys)
end
