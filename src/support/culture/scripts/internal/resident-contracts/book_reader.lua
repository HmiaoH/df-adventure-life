-- A read-only overview of work and chapters on the selected physical copy.
-- It never calls the native reader, moves items or grants receipts.
--@ module=true
local gui=require('gui')
local widgets=require('gui.widgets')
local overlay=require('plugins.overlay')
local utils=require('utils')
local books=reqscript('internal/resident-contracts/books')
local manuscripts=reqscript('internal/resident-contracts/manuscripts')
local choice=reqscript('internal/resident-contracts/book_inventory_choice')
local native_rows=reqscript('internal/resident-contracts/native_conversation')
local feedback=reqscript('internal/resident-contracts/feedback')
local arts=reqscript('internal/resident-contracts/components').enabled('arts')
local simple=arts and reqscript('internal/resident-contracts/book_simple')
local ok_health,health=pcall(reqscript,'internal/resident-contracts/book_health')
if not ok_health or not health or not health.summary then
    health={summary=function() end,safe=function() return true end,has_chapters=function() return false end}
end

local Reader=defclass(Reader,gui.Screen)
Reader.ATTRS{focus_path='resident-contracts/reader',summary=DEFAULT_NIL}
local BookLines=defclass(BookLines,widgets.Panel)
BookLines.ATTRS{source=''}

function BookLines:init()
    self.rows,self.labels,self.top={},{},1
    for i=1,30 do
        self.labels[i]=widgets.Panel{visible=false,frame={l=0,t=i-1,r=2,h=1},subviews={
            widgets.WrappedLabel{view_id='rc_reader_line',frame={l=0,r=0,t=0,h=1},
                auto_height=false,scroll_keys={}},
        }}
    end
    self:addviews(self.labels)
    self:addviews{widgets.Scrollbar{view_id='scrollbar',frame={r=0},
        on_scroll=function(direction) self:scroll(direction) end}}
end

function BookLines:show_lines()
    local height=self.height
    if height<1 then return end
    self.top=math.max(1,math.min(self.top,#self.rows-height+1))
    for i,line in ipairs(self.labels) do
        local text=i<=height and self.rows[self.top+i-1]
        line.visible=not not text
        local row=line.subviews.rc_reader_line
        if text and row.text_to_wrap~=text then
            row.text_to_wrap=text
            row:updateLayout(line.frame_body)
        end
    end
    self.subviews.scrollbar:update(self.top,height,math.max(height,#self.rows))
end

function BookLines:postUpdateLayout(frame_body)
    self.height=math.min(frame_body.height,#self.labels)
    self.rows={}
    local width=math.max(1,frame_body.width-5)
    for line in (self.source..'\n'):gmatch('([^\n]*)\n') do
        line=line:gsub('\r$','')
        local encoded=dfhack.utf2df(line)
        if dfhack.df2utf(encoded)==line then
            local wrapped=encoded:wrap(width,{return_as_table=true})
            if #wrapped==0 then self.rows[#self.rows+1]='' end
            for _,chunk in ipairs(wrapped) do self.rows[#self.rows+1]=chunk end
        else
            -- Keep whole UTF-8 codepoints in the source seen by DFCN. The
            -- native byte renderer is constrained to the width of the row.
            local first=1
            for at in utf8.codes(line) do
                if at-first>=math.max(1,width-3) then
                    self.rows[#self.rows+1]=line:sub(first,at-1)
                    first=at
                end
            end
            self.rows[#self.rows+1]=line:sub(first)
        end
    end
    self:show_lines()
end

function BookLines:scroll(direction)
    local half_page=math.ceil(self.height/2)
    if type(direction)=='number' then self.top=direction
    elseif direction=='up_small' then self.top=self.top-1
    elseif direction=='down_small' then self.top=self.top+1
    elseif direction=='up_large' then self.top=self.top-half_page
    elseif direction=='down_large' then self.top=self.top+half_page end
    self:show_lines()
end

function BookLines:onInput(keys)
    if keys.STANDARDSCROLL_UP then self:scroll('up_small');return true end
    if keys.STANDARDSCROLL_DOWN then self:scroll('down_small');return true end
    if keys.STANDARDSCROLL_PAGEUP then self:scroll('up_large');return true end
    if keys.STANDARDSCROLL_PAGEDOWN then self:scroll('down_large');return true end
    return BookLines.super.onInput(self,keys)
end

function Reader:show_page(index)
    if index<0 or index>#self.summary.pages then return end
    self.page=index
    local body=self.subviews.body
    body.source=self.summary.pages[index] or self.summary.text
    body.top=1
    body:updateLayout()
end

function Reader:init()
    self.page=0
    self:addviews{widgets.Window{frame_title=manuscripts.display_string(self.summary.title),frame={w=70,h=30},subviews={
        BookLines{view_id='body',frame={l=1,t=1,r=1,b=3},source=self.summary.text},
        widgets.WrappedLabel{view_id='rc_contents',frame={l=1,b=1,w=11,h=1},auto_height=false,
            text_to_wrap='Contents',visible=function() return self.page>0 end,
            on_click=function() self:show_page(0) end},
        widgets.WrappedLabel{view_id='rc_previous_chapter',frame={l=13,b=1,w=19,h=1},auto_height=false,
            text_to_wrap='Previous chapter',visible=function() return self.page>1 end,
            on_click=function() self:show_page(self.page-1) end},
        widgets.WrappedLabel{view_id='rc_next_chapter',frame={l=32,b=1,w=15,h=1},auto_height=false,
            text_to_wrap='Next chapter',visible=function() return self.page<#self.summary.pages end,
            on_click=function() self:show_page(self.page+1) end},
        widgets.WrappedLabel{view_id='rc_close_reader',frame={r=1,b=1,w=14,h=1},auto_height=false,
            text_to_wrap='Close (Esc)',
            on_click=function() self:close() end},
    }}}
end
function Reader:close()
    self:dismiss()
    if self.summary.back then self.summary.back() end
end

function Reader:onInput(keys)
    if keys.LEAVESCREEN or keys._MOUSE_R then self:close();return true end
    return Reader.super.onInput(self,keys)
end

function Reader:onRender()
    self:renderParent()
    Reader.super.onRender(self)
end

function show_summary(summary)
    Reader{summary=summary}:show()
end

local function can_view(a,id)
    local book=a and reqscript('resident-contracts').get_book(a)
    local readings=book and book.manuscripts and book.manuscripts.readings
    local receipt=readings and readings[('manuscript/%d'):format(id)]
    return function(work)
        return a and (work.author==a.hist_figure_id or receipt and receipt.works[tostring(work.id)])
    end
end

function open(item_id,back)
    local item=type(item_id)=='number' and df.item.find(item_id) or item_id
    if not item then return false end
    local summary=health.summary(item,can_view(dfhack.world.getAdventurer(),item.id))
    if not summary then return false end
    summary.back=back
    show_summary(summary)
    return true
end

local function inventory()
    if not dfhack.world.isAdventureMode() or not dfhack.isMapLoaded() then return end
    local inv=df.global.game.main_interface.adventure.inventory
    local contexts=df.adventure_interface_inventory_context_type
    if inv.open and (inv.context==contexts.INTERACT_LIST or inv.context==contexts.ONE_ITEM_FULL_LIST) then
        return inv
    end
end

local function selected_book(inv)
    local item=inv and inv.context_item
    if item and books.has_text(item) then return item end
end

local function picked_option(inv,keys)
    local offset=inv.scroll_position or 0
    local options=inv.option_current
    local function option_at(index)
        if index>=0 and index<#options then return options[index] end
    end
    for i=1,26 do
        if keys['OPTION'..i] then return option_at(offset+i-1) end
    end
    if not keys._MOUSE_L then return end
    local x,y=dfhack.screen.getMousePos()
    if not x or not y then return end
    local w=dfhack.screen.getWindowSize()
    local line=native_rows.row_text(y,w)
    for key,letter,caption_at in line:gmatch('()%s([a-zA-Z])%s+()') do
        local option=option_at(offset+letter:lower():byte()-97)
        if option and df.adventure_item_interact_readst:is_instance(option) then
            local ok,caption=pcall(utils.call_with_string,option,'getName')
            if ok and caption~='' and line:sub(caption_at,caption_at+#caption-1)==caption
                    and x>=key-2 and x<=caption_at+#caption+4 then return option end
        end
    end
end

-- The native inventory list owns ordinary item actions and builds a fresh
-- option_current when it changes context. These blank slots only live in that
-- derived vector and are intercepted before DF executes an inventory action.
local actions

local function detach(inv)
    local attached=actions
    actions=nil
    if not attached or not inv then return end
    for index=#inv.option_current-1,0,-1 do
        local option=inv.option_current[index]
        for _,row in ipairs(attached.rows) do
            if option==row.slot then
                inv.option_current:erase(index)
                option:delete()
                break
            end
        end
    end
    inv.scroll_position=math.min(inv.scroll_position,math.max(0,#inv.option_current-1))
end

function reset()
    choice.reset()
    if simple then simple.reset() end
    detach(dfhack.isMapLoaded() and df.global.game.main_interface.adventure.inventory)
end

function inventory_actions(a,item)
    if not arts then return {} end
    local rows=reqscript('internal/resident-contracts/manuscript_editor').inventory_actions(a,item.id)
    if selected_book({context_item=item}) then
        local id=item.id
        local _,_,mark=books.writable(a,id)
        local label=(mark or health.has_chapters(item)) and 'Browse chapters' or 'Read manuscript text'
        rows[#rows+1]={label=label,keep_inventory=true,call=function(back) if not open(id,back) then back() end end}
    end
    return rows
end

local function refresh(inv)
    local item=inv and inv.context_item
    local a=item and dfhack.world.getAdventurer()
    if not a then
        if actions then reset() end
        return
    end
    local current=actions
    local options=inv.option_current
    if current and current.item==item.id and current.context==inv.context and current.actor==a.id then
        local first=math.max(0,#options-#current.rows)
        local intact=true
        for n,row in ipairs(current.rows) do
            if first+n-1>=#options or options[first+n-1]~=row.slot then intact=false;break end
            row.index=first+n-1
        end
        if intact then return current end
    end
    if current then detach(inv) end
    local rows=inventory_actions(a,item)
    for _,row in ipairs(rows) do
        row.slot=df.adventure_optionst:new()
        row.index=#options
        options:insert('#',row.slot)
    end
    actions={item=item.id,context=inv.context,actor=a.id,rows=rows}
    return actions
end

local function native_row(line,index,inv)
    for key,letter,at in line:gmatch('()%s([a-zA-Z])%s+()') do
        local i=inv.scroll_position+letter:lower():byte()-97
        if i==index then return key,at end
    end
end

local function native_on_top()
    local screen=dfhack.gui.getCurViewscreen(true)
    return screen and df.viewscreen_dungeonmodest:is_instance(screen)
end

local function redraw()
    df.global.gps.force_full_display_count=math.max(1,df.global.gps.force_full_display_count)
    dfhack.screen.invalidate()
end

local function activate(inv,row)
    local a=dfhack.world.getAdventurer()
    local item=inv.context_item
    local actor_id,item_id,context=a.id,item.id,inv.context
    local scroll=inv.scroll_position
    local from_main=inv.started_from_main
    local parked=not row.keep_inventory
    local none=df.adventure_interface_inventory_context_type.NONE
    detach(inv)
    local editor=row.editor_menu and choice.capture_editor(a,inv)
    if parked then
        inv.open=false
        inv.context,inv.context_item,inv.scrolling=none,nil,false
        redraw()
    end
    local function restore_scroll()
        inv.open=true
        refresh(inv)
        inv.scroll_position=math.min(scroll,math.max(0,#inv.option_current-1))
        redraw()
    end
    local function back(rebuild,on_ready)
        local actor=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
        local selected=actor and actor.id==actor_id and books.inventory_medium(actor,item_id)
        if not selected then return end
        if parked then
            if rebuild then
                choice.reopen_native(selected,from_main,function()
                    restore_scroll()
                    if on_ready then
                        detach(inv)
                        local fresh=choice.capture_editor(actor,inv)
                        inv.open=false
                        inv.context,inv.context_item,inv.scrolling=none,nil,false
                        redraw()
                        on_ready(fresh)
                    end
                end)
                return
            end
            if inv.open or inv.context~=none or inv.context_item then return end
            inv.context,inv.context_item,inv.started_from_main=context,selected,from_main
        elseif inv.context~=context or inv.context_item~=selected then
            return
        end
        restore_scroll()
    end
    row.call(back,scroll,editor)
    return true
end

Guard=defclass(Guard,overlay.OverlayWidget)
Guard.ATTRS{desc='Write, copy and safely read books from the native inventory item actions',
    default_enabled=true,viewscreens='dungeonmode',fullscreen=true,frame={l=0,t=0,r=0,b=0}}

function Guard:preUpdateLayout(parent)
    self.frame={l=0,t=0,w=parent.width,h=parent.height}
end

function Guard:init()
    self.caption=widgets.Window{view_id='inventory_captions',frame_title='Book inventory actions',
        frame_style=false,frame_background=false,frame_inset=0,draggable=false,frame={l=0,t=0,r=0,b=0}}
    self:addviews{self.caption}
    self.heading=widgets.WrappedLabel{view_id='rc_book_action',frame={w=37,h=1},auto_height=false,visible=false}
    self.caption:addviews{self.heading}
    self.labels={}
end

local function place(widget,parent,left,top,width,text)
    widget.visible=true
    if widget.frame.l==left and widget.frame.t==top and widget.frame.w==width
            and widget.text_to_wrap==text then return end
    widget.frame={l=left,t=top,w=width,h=1}
    widget.text_to_wrap=text
    widget:updateLayout(parent)
end

local function locate(inv,rows,w,h)
    local locations={}
    local visible={}
    for _,row in ipairs(rows) do visible[row.index]=true end
    local lines={}
    local function line_at(y)
        if not lines[y] then lines[y]=native_rows.row_text(y,w) end
        return lines[y]
    end
    for y=1,h-2 do
        local line=line_at(y)
        for key,letter in line:gmatch('()%s([a-zA-Z])%s+') do
            local index=inv.scroll_position+letter:lower():byte()-97
            local x=key+1
            if visible[index] and line:sub(x+1,x+12):find('^%s+$') then
                -- Native item rows above and below use the same shortcut
                -- column and have the same three-tile vertical spacing.
                local above=y>2 and native_row(line_at(y-3),index-1,inv)
                local below=y<h-4 and native_row(line_at(y+3),index+1,inv)
                if above==key or below==key then locations[index]={x,y,key} end
            end
        end
    end
    return locations
end

local function locate_editor(page,w,h)
    local shortcuts={}
    local limit=math.min(#page.rows,26)
    for y=1,h-2 do
        local line=native_rows.row_text(y,w)
        local marks={}
        for key,letter in line:gmatch('()%s([a-zA-Z])%s+') do
            if line:sub(key+2,key+13):find('^%s+$') then marks[key]=letter:lower():byte()-96 end
        end
        shortcuts[y]=marks
    end
    local first,column,spacing,visible
    for y=1,h-3 do
        for key,letter in pairs(shortcuts[y]) do
            if letter==1 then
                for next_y=y+1,h-2 do
                    if shortcuts[next_y][key]==2 then
                        local distance=next_y-y
                        local count=2
                        while count<limit and shortcuts[y+distance*count]
                                and shortcuts[y+distance*count][key]==count+1 do
                            count=count+1
                        end
                        if not visible or count>visible then first,column,spacing,visible=y,key,distance,count end
                        if count==limit then break end
                    end
                end
            end
        end
        if visible==limit then break end
    end
    local locations={}
    if not visible then return locations end
    local scroll=choice.fit_editor_scroll(page,visible)
    for offset=0,visible-1 do
        locations[scroll+offset]={column+1,first+offset*spacing,column,(spacing-1)//2}
    end
    return locations
end

function Guard:onRenderBody()
    local w,h=dfhack.screen.getWindowSize()
    self.heading.visible=false
    for _,label in ipairs(self.labels) do label.visible=false end
    -- A DFHack child can render the dungeon as its background. Keep native
    -- placeholders out of the covered menu until it can own input again.
    if not native_on_top() then
        if actions then detach(df.global.game.main_interface.adventure.inventory) end
        return
    end
    local writing=simple and simple.rows()
    if writing then
        for i,row in ipairs(writing) do
            local action=self.labels[i]
            if not action then
                action=widgets.WrappedLabel{view_id='rc_book_action',frame={w=49,h=1},auto_height=false}
                self.caption:addviews{action}
                self.labels[i]=action
            end
            place(action,self.caption.frame_body,row.x,row.y,row.w,row.text)
        end
        return
    end
    if choice.active() then
        local title,x,y=choice.heading()
        if title then place(self.heading,self.caption.frame_body,x,y,math.min(37,w-x),title) end
        return
    end
    local editor=choice.editor_actions()
    local inv=inventory()
    local session=editor or refresh(inv)
    if not session then return end
    local signature=('%d/%d/%d/%d/%s'):format(w,h,inv.scroll_position,#inv.option_current,
        tostring(dfhack.screen.inGraphicsMode()))
    if session.signature~=signature then
        session.signature,session.find_attempts,session.locations=signature,0,{}
    end
    if #session.rows>0 and session.find_attempts<2 then
        session.find_attempts=session.find_attempts+1
        session.locations=editor and locate_editor(editor,w,h) or locate(inv,session.rows,w,h)
    end
    for i,row in ipairs(session.rows) do
        row.mouse_y,row.mouse_l,row.mouse_r=nil,nil,nil
        local location=session.locations[row.index]
        if location then
            local x,y,key,slop=table.unpack(location)
            local action=self.labels[i]
            if not action then
                action=widgets.WrappedLabel{view_id='rc_book_action',frame={w=49,h=1},auto_height=false}
                self.caption:addviews{action}
                self.labels[i]=action
            end
            place(action,self.caption.frame_body,x,y,math.min(w-x,49),row.label)
            if row.icon and key>=4 then
                dfhack.screen.paintTile({tile=row.icon.tile,ch=row.icon.ch,fg=COLOR_WHITE},key-4,y)
            end
            row.mouse_y,row.mouse_l,row.mouse_r=y,math.max(0,key-(row.icon and 4 or 1)),x+math.min(w-x,49)-1
            row.mouse_slop=slop or 1
        end
    end
end

function Guard:onInput(keys)
    if not native_on_top() then return false end
    if simple and simple.input(keys) then return true end
    if choice.active() then return choice.input(keys) end
    local editor=choice.editor_actions()
    local inv=inventory()
    if not inv then return false end
    local session=editor or refresh(inv)
    if editor and choice.editor_cancel_key(keys) then return choice.cancel_editor() end
    if arts and not editor and keys.CUSTOM_CTRL_R then
        local item=selected_book(inv)
        if item then
            return activate(inv,{keep_inventory=true,call=function(back) if not open(item,back) then back() end end})
        end
    end
    local shortcut_limit=editor and (editor.visible or 0) or 26
    for _,row in ipairs(session and session.rows or {}) do
        local letter=row.index-inv.scroll_position+1
        if letter>=1 and letter<=shortcut_limit and keys['OPTION'..letter] then
            if editor then return choice.choose_editor(row) end
            return activate(inv,row)
        end
        if keys._MOUSE_L then
            local x,y=dfhack.screen.getMousePos()
            if x and row.mouse_y and math.abs(y-row.mouse_y)<=row.mouse_slop and x>=row.mouse_l and x<=row.mouse_r then
                if editor then return choice.choose_editor(row) end
                return activate(inv,row)
            end
        end
    end
    if editor then
        if keys._MOUSE_L and choice.editor_done_at_mouse() then return choice.cancel_editor() end
        return not choice.editor_native_input(keys)
    end
    if self:inputToSubviews(keys) then return true end
    local option=picked_option(inv,keys)
    if not option or not df.adventure_item_interact_readst:is_instance(option) then
        if keys.LEAVESCREEN or keys._MOUSE_R or keys._MOUSE_L or option then detach(inv) end
        return false
    end
    local item=option.item
    if not item or health.safe(item) then detach(inv);return false end
    health.log(item,'inventory')
    return activate(inv,{keep_inventory=true,call=function(back)
        if not open(item,back) then feedback.show('That copy cannot be opened just now.');back() end
    end})
end
