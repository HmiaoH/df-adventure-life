-- Shared geometry and view state for the two arts editors.
--@ module=true
local widgets=require('gui.widgets')

function metrics(width)
    local left=math.max(24,(width-3)*32//100)
    return {left=left,divider=left+1,right=left+3}
end

function apply(window,directory,divider,content)
    local columns=metrics(window.frame_body.width)
    directory.frame.w=columns.left
    divider.frame.l=columns.divider
    content.frame.l=columns.right
    return columns
end

Window=defclass(Window,widgets.Window)
Window.ATTRS{draggable=true,resizable=true,split_left='directory',split_right='settings',split_divider='editor_divider'}

function Window:postComputeFrame()
    local views=self.subviews
    apply(self,views[self.split_left],views[self.split_divider],views[self.split_right])
end

function capture(state,window,directory,content)
    local frame={}
    for key,value in pairs(window.frame) do frame[key]=value end
    state.frame=frame
    state.left_scroll,state.right_scroll=directory.page_top,content.page_top
    state.left_row,state.right_row=directory:getSelected(),content:getSelected()
    state.focus=content.focus and 'right' or 'left'
end

function restore(state,directory,content)
    if state.left_scroll then directory:on_scrollbar(state.left_scroll) end
    if state.right_scroll then content:on_scrollbar(state.right_scroll) end
    local target=state.focus=='right' and content or directory
    target:setFocus(true)
end

Directory=defclass(Directory,widgets.List)
Directory.ATTRS{row_height=2,marker_width=0}

local Marker=defclass(nil,widgets.WrappedLabel)

function Marker:getWrappedText()
    -- This one-line slot uses its full width for a fixed status marker.
    return {self.text_to_wrap or ''}
end

function Directory:init()
    self.labels={}
end

function Directory:postComputeFrame(body)
    for i=#self.labels+1,body.height//2 do
        local title=widgets.WrappedLabel{view_id='rc_text',frame={t=0,h=1},auto_height=false}
        local value=widgets.WrappedLabel{view_id='rc_text',frame={t=1,h=1},auto_height=false}
        local y=(i-1)*2
        local panel=widgets.Panel{frame={l=2,r=3,t=y,h=2},subviews={title,value}}
        self:addviews{panel}
        local labels={panel=panel,title=title,value=value}
        if self.marker_width>0 then
            local marker=Marker{view_id='rc_text',frame={t=0,h=1},auto_height=false}
            local slot=widgets.Panel{frame={r=2,w=self.marker_width,t=y,h=1},visible=false,subviews={marker}}
            self:addviews{slot}
            labels.marker,labels.marker_slot=marker,slot
        end
        self.labels[i]=labels
    end
end

function Directory:marker_under_mouse()
    local x,y=self:getMousePos()
    if not x or y%2~=0 then return end
    local marker_x=self.frame_body.width-self.marker_width-2
    if x<marker_x or x>=self.frame_body.width-2 then return end
    local index=self:getIdxUnderMouse()
    local choice=index and index<self.page_top+self.page_size and self.choices[index]
    if choice and choice.marker and x<marker_x+#choice.marker then return choice end
end

local function set_label(label,value,pen)
    label.text_pen=pen
    if label.text_to_wrap~=value then
        label.text_to_wrap=value
        label:updateLayout()
    end
end

local marker_colors={['[+]']=COLOR_LIGHTGREEN,['[-]']=COLOR_YELLOW,
    ['[Del?]']=COLOR_LIGHTRED,['[Lock]']=COLOR_DARKGREY}

function Directory:onRenderBody(dc)
    local hover=self:getIdxUnderMouse()
    for i,labels in ipairs(self.labels) do
        local index=self.page_top+i-1
        local choice=i<=self.page_size and self.choices[index]
        labels.panel.visible=choice~=nil and choice~=false
        if labels.marker_slot then labels.marker_slot.visible=false end
        if choice then
            local marker=choice.marker
            local inset=marker and self.marker_width or 0
            if labels.title.frame.r~=inset then
                labels.title.frame.r=inset
                labels.title:updateLayout()
            end
            local selected=index==self.selected
            set_label(labels.title,choice.text,(selected or index==hover) and COLOR_LIGHTCYAN or COLOR_WHITE)
            local value=choice.value
            if type(value)=='function' then value=value() end
            set_label(labels.value,value or '',COLOR_GREY)
            local y=(i-1)*2
            if selected then dc:seek(0,y):pen(COLOR_LIGHTCYAN):string('>') end
            if marker and labels.marker then
                set_label(labels.marker,marker,marker_colors[marker])
                labels.marker_slot.visible=true
            end
        end
    end
end
