-- Reusable single-line list for DFCN prose and native English rendering.
--@ module=true
local widgets=require('gui.widgets')

local function prose(id, frame, text)
    local line = widgets.WrappedLabel{view_id='rc_text', frame={h=frame.h or 1},
        auto_height=false, text_to_wrap=text or ''}
    return widgets.Panel{view_id=id, frame=frame, subviews={line}}, line
end

local function set_line(line, text)
    if line.text_to_wrap == text then return end
    line.text_to_wrap = text
    if line.frame_parent_rect then line:updateLayout() end
end

List = defclass(List, widgets.List)
function List:init()
    self.lines = {}
end
function List:postComputeFrame(body)
    for i=#self.lines+1,body.height do
        local panel, line = prose(nil, {t=i-1,l=2,r=3,h=1})
        self:addviews{panel}
        self.lines[i] = line
    end
end
function List:onRenderBody(dc)
    local hover = self:getIdxUnderMouse()
    for i,line in ipairs(self.lines) do
        local index = self.page_top + i - 1
        local choice = self.choices[index]
        local visible = i <= self.page_size and choice ~= nil
        line.parent_view.visible = visible
        if visible then
            local selected = index == self.selected
            line.text_pen = (selected or index == hover) and COLOR_LIGHTCYAN or COLOR_WHITE
            set_line(line, choice.text)
            if selected then dc:seek(0,i-1):pen(COLOR_LIGHTCYAN):string('>') end
        end
    end
end
