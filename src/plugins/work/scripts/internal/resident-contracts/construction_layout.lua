--@ module=true
local widgets=require('gui.widgets')
local palette=reqscript('internal/resident-contracts/build_palette')

local HEIGHT,ICON_WIDTH=3,5
local function calculate(pages,w,h)
    local rows=math.max(1,math.min(9,(h-8)//HEIGHT))
    local width,height=0,0
    local layout={}
    for depth,items in ipairs(pages) do
        local columns=math.max(1,math.ceil(#items/rows))
        local col_width=depth==1 and 22 or 27
        for _,item in ipairs(items) do
            local text=item.display_label or item.label
            col_width=math.max(col_width,math.min(27,7+(utf8.len(text) or #text)))
        end
        local page={items=items,width=col_width,columns=columns,n=math.min(rows,#items)}
        layout[depth]=page
        width=width+columns*col_width
        height=math.max(height,page.n)
    end
    for i=1,#layout-1 do
        if width<=w-4 then break end
        local page=layout[i]
        width=width-page.columns*(page.width-ICON_WIDTH)
        page.width=ICON_WIDTH
    end
    local last=layout[#layout]
    if width>w-4 then
        local room=math.max(6,w-4-(width-last.columns*last.width))
        local width_before=width-last.columns*last.width
        last.width=math.min(last.width,room)
        last.columns=math.max(1,room//last.width)
        width=width_before+last.columns*last.width
    end
    local x,y=math.max(0,(w-width)//2-3),h-3-height*HEIGHT
    for _,page in ipairs(layout) do
        page.x,page.y=x,y
        x=x+page.columns*page.width
    end
    return layout,rows,height
end

-- The fortress building selector uses a three-cell row and a single native
-- anchored icon spanning its five-cell picture box.
local function draw_row(row,graphics,saved)
    local screen,gps=dfhack.screen,df.global.gps
    local texpos=graphics and palette.menu_icon(row.item)
    local art=texpos and texpos>0
    for dy=0,HEIGHT-1 do
        for dx=0,row.w-1 do
            local x,y=row.x+dx,row.y+dy
            local cell=x*gps.dimy+y
            local tile
            if graphics then
                saved[#saved+1]={cell,gps.screentexpos_lower[cell],gps.screentexpos_anchored[cell],
                    gps.screentexpos_anchored_x[cell],gps.screentexpos_anchored_y[cell],gps.screentexpos_flag[cell]}
                if dx<ICON_WIDTH then
                    local group=dx==0 and 0 or dx==ICON_WIDTH-1 and 2 or 1
                    tile=screen.findGraphicsTile('INTERFACE_BITS',group,10+dy)
                else
                    tile=screen.findGraphicsTile('INTERFACE_BITS',dx==row.w-1 and 2 or 1,7+dy)
                end
            end
            screen.paintTile({ch=32,tile=tile,bg=COLOR_BLACK,write_to_lower=true},x,y)
            if art and dx<ICON_WIDTH then
                gps.screentexpos_anchored[cell]=texpos
                gps.screentexpos_anchored_x[cell]=2
                gps.screentexpos_anchored_y[cell]=2
                gps.screentexpos_flag[cell]=(dx==0 and dy==0) and 0 or 4+64*dx+4096*dy
            end
        end
    end
end

Menu=defclass(Menu,widgets.Panel)
Menu.ATTRS{on_pick=DEFAULT_NIL}
function Menu:init()
    self.pages,self.rows,self.labels,self.saved={},{},{},{}
end

function Menu:set_pages(pages,preferred)
    self.pages=pages
    self.items=pages[#pages]
    self.index=1
    for i,item in ipairs(self.items) do
        if item.recipe==preferred then self.index=i;break end
    end
    self:reflow()
end

function Menu:reflow()
    local w,h=dfhack.screen.getWindowSize()
    if #self.pages==0 then return end
    self.w,self.h=w,h
    local layout,rows=calculate(self.pages,w,h)
    self.rows_per_column=rows
    self.rows={}
    local shown=layout[#layout].columns*rows
    local offset=(self.index-1)//shown*shown
    for depth,page in ipairs(layout) do
        local first=depth==#layout and offset or 0
        for n=1,math.min(#page.items-first,page.columns*rows) do
            local item=page.items[first+n]
            local col,line=(n-1)//rows,(n-1)%rows
            self.rows[#self.rows+1]={item=item,index=first+n,depth=depth,w=page.width,
                x=page.x+col*page.width,y=page.y+line*HEIGHT}
        end
    end
    for i,row in ipairs(self.rows) do
        local label=self.labels[i]
        if not label then
            label=widgets.WrappedLabel{view_id='rc_text',auto_height=false,frame={}}
            self.labels[i]=label
            self:addviews{label}
        end
        label.text_to_wrap=dfhack.utf2df(row.item.display_label or row.item.label)
        label.frame={l=row.x+ICON_WIDTH,t=row.y+1,w=math.max(1,row.w-ICON_WIDTH-1),h=2}
        label.visible=row.w>ICON_WIDTH
        if self.frame_body then label:updateLayout(self.frame_body) end
    end
    for i=#self.rows+1,#self.labels do self.labels[i].visible=false end
end

function Menu:select_index(index)
    self.index=math.max(1,math.min(#self.items,index))
    self:reflow()
end

function Menu:hit()
    local x,y=dfhack.screen.getMousePos()
    if not x then return end
    for _,row in ipairs(self.rows) do
        if x>=row.x and x<row.x+row.w and y>=row.y and y<row.y+HEIGHT then return row end
    end
end

function Menu:clear()
    local gps=df.global.gps
    if gps.dimx==self.w and gps.dimy==self.h and dfhack.screen.inGraphicsMode() then
        for _,entry in ipairs(self.saved) do
            local i=entry[1]
            gps.screentexpos_lower[i],gps.screentexpos_anchored[i]=entry[2],entry[3]
            gps.screentexpos_anchored_x[i],gps.screentexpos_anchored_y[i],gps.screentexpos_flag[i]=entry[4],entry[5],entry[6]
        end
    end
    self.saved={}
end

function Menu:onRenderBody(dc)
    local w,h=dfhack.screen.getWindowSize()
    if self.w~=w or self.h~=h then self:reflow() end
    local hover=self:hit()
    local graphics=dfhack.screen.inGraphicsMode()
    for i,row in ipairs(self.rows) do
        draw_row(row,graphics,self.saved)
        if row.w>ICON_WIDTH then
            local label=self.labels[i]
            local active=row==hover or self.keyboard and row.depth==#self.pages and row.index==self.index
            label.text_pen=row.item.disabled and COLOR_DARKGREY or (active or row.item.group) and COLOR_LIGHTCYAN or COLOR_WHITE
        end
    end
    if hover and hover.item.reason then
        local tip=dfhack.utf2df(hover.item.reason)
        local x=math.max(0,math.min(hover.x,self.w-#tip-2))
        local y=math.max(0,self.rows[1].y-2)
        dc:seek(x,y):string(' '..tip..' ',{fg=COLOR_WHITE,bg=COLOR_BLACK})
    end
end

function Menu:onInput(keys)
    if keys._MOUSE_L then
        local hit=self:hit()
        if hit then self.on_pick(hit.item,hit.depth) end
        return true
    end
    for _,item in ipairs(self.items) do
        if item.hotkey and item.hotkey>=0 and keys[df.interface_key[item.hotkey]] then
            self.on_pick(item,#self.pages)
            return true
        end
    end
    if keys.SELECT then
        if self.items[self.index] then self.on_pick(self.items[self.index],#self.pages) end
    elseif keys.CURSOR_UP then self.keyboard=true;self:select_index(self.index-1)
    elseif keys.CURSOR_DOWN then self.keyboard=true;self:select_index(self.index+1)
    elseif keys.CURSOR_LEFT then self.keyboard=true;self:select_index(self.index-self.rows_per_column)
    elseif keys.CURSOR_RIGHT then self.keyboard=true;self:select_index(self.index+self.rows_per_column)
    elseif keys.STANDARDSCROLL_PAGEDOWN or keys.CONTEXT_SCROLL_DOWN then self:select_index(self.index+self.rows_per_column)
    elseif keys.STANDARDSCROLL_PAGEUP or keys.CONTEXT_SCROLL_UP then self:select_index(self.index-self.rows_per_column)
    end
    return true
end
