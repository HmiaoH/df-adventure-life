-- Keep the native TextArea's editor and cursor usable with complete SDL text commits.
--@ module=true
local HISTORY=require('gui.widgets.text_area.history_store').HISTORY_ENTRY

function import_file()
    local file=io.open(dfhack.getDFPath()..'/dfhack-config/resident-contracts-manuscript.txt','rb')
    if not file then
        return nil,'Save the text as UTF-8 in dfhack-config/resident-contracts-manuscript.txt first.'
    end
    local content=(file:read(65540) or ''):gsub('^\239\187\191','')
    file:close()
    if #content>65536 or not utf8.len(content) or content:find('%z') then
        return nil,'Choose a valid UTF-8 text file of up to 64 KiB.'
    end
    return content
end

local function scalar_start(text,index)
    return utf8.offset(text,0,math.max(1,math.min(index,#text+1)))
end

local function scalar_after(text,index)
    return utf8.offset(text,2,scalar_start(text,index)) or #text+1
end

local function range(view)
    local first=math.min(view.cursor,view.sel_end)
    local last=math.max(view.cursor,view.sel_end)
    return scalar_start(view.text,first),scalar_after(view.text,last)
end

local function wrap_utf8(wrapped,text,width)
    local lines={}
    local start=1
    width=math.max(4,width)
    for at,codepoint in utf8.codes(text) do
        if codepoint==10 then
            lines[#lines+1]=text:sub(start,at)
            start=at+1
        elseif at>start and scalar_after(text,at)-start>width then
            lines[#lines+1]=text:sub(start,at-1)
            start=at
        end
    end
    lines[#lines+1]=text:sub(start)
    wrapped.lines=lines
end

function configure(widget)
    local view=widget.text_area
    local set_cursor,insert=view.setCursor,view.insert
    function view:setCursor(index)
        return set_cursor(self,scalar_start(self.text,index))
    end
    function view:insert(text)
        if not utf8.len(text) then text=dfhack.df2utf(text) end
        if self.one_line_mode then text=text:gsub('[\r\n]',' ') end
        return insert(self,text)
    end
    function view:eraseSelection()
        if not self:hasSelection() then return end
        local first,last=range(self)
        self:setText(self.text:sub(1,first-1)..self.text:sub(last))
        self:setCursor(first)
    end
    if not widget.one_line_mode then
        local wrap=view.wrapped_text.update
        function view.wrapped_text:update(text,width)
            if width and text:find('[\128-\255]') then wrap_utf8(self,text,width)
            else wrap(self,text,width) end
        end
    end
end

local function committed_text(byte)
    -- DFHack exposes the first byte for a key binding. The complete text from
    -- SDL/DFCN still lives in the enabler until a focused screen handles it.
    local input=df.global.enabler and df.global.enabler.last_text_input
    if not input or input[0]~=byte then return end
    local bytes={}
    for index=0,#input-1 do
        local value=input[index]
        if value==0 then break end
        bytes[#bytes+1]=string.char(value)
    end
    local text=table.concat(bytes)
    if utf8.len(text) then return text end
end

function input(widget,keys)
    if not widget:hasFocus() then return false end
    local view=widget.text_area
    local byte=keys._STRING
    local cursor,text=view.cursor,view.text
    if not cursor then return false end
    if byte and byte>0 then
        local value=committed_text(byte) or dfhack.df2utf(string.char(byte))
        local kind=view:hasSelection() and HISTORY.OTHER or value==' ' and HISTORY.WHITESPACE_BLOCK or HISTORY.TEXT_BLOCK
        view.history:store(kind,text,cursor)
        view:insert(value)
        return true
    end
    if not view:hasSelection() then
        if byte==0 or keys.CUSTOM_DELETE then
            local first=byte==0 and (utf8.offset(text,-1,cursor) or cursor) or cursor
            local last=byte==0 and cursor or scalar_after(text,cursor)
            if first~=last then
                view.history:store(byte==0 and HISTORY.BACKSPACE or HISTORY.DELETE,text,cursor)
                view:setText(text:sub(1,first-1)..text:sub(last))
                view:setCursor(first)
            end
            return true
        end
        if keys.KEYBOARD_CURSOR_LEFT or keys.KEYBOARD_CURSOR_RIGHT then
            local next_offset=keys.KEYBOARD_CURSOR_LEFT and (utf8.offset(text,-1,cursor) or cursor)
                or scalar_after(text,cursor)
            view:setCursor(next_offset)
            return true
        end
    end
    return false
end
