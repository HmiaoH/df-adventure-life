-- DFHack reports one key byte, while SDL can commit several UTF-8 characters.
local history={TEXT_BLOCK=1,WHITESPACE_BLOCK=2,BACKSPACE=2,DELETE=3,OTHER=4}
local buffer=setmetatable({},{__len=function() return 32 end})
local env=setmetatable({
    df={global={enabler={last_text_input=buffer}}},
    dfhack={df2utf=function(text) return text end},
    require=function(name)
        assert(name=='gui.widgets.text_area.history_store')
        return {HISTORY_ENTRY=history}
    end,
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/manuscript_text.lua','t',env))()

local view={text='',cursor=1,wrapped_text={update=function() end},history={store=function() end}}
function view:setText(text) self.text=text end
function view:setCursor(index) self.cursor,self.sel_end=index,nil end
function view:hasSelection() return self.sel_end~=nil end
function view:insert(text)
    self:eraseSelection()
    self:setText(self.text:sub(1,self.cursor-1)..text..self.text:sub(self.cursor))
    self:setCursor(self.cursor+#text)
end
local widget={text_area=view,hasFocus=function() return true end}
env.configure(widget)

local function commit(text)
    for index=1,#text do buffer[index-1]=text:byte(index) end
    buffer[#text]=0
    assert(env.input(widget,{_STRING=text:byte(1)}))
    buffer[0]=0
end
commit('东方，')
commit('启程')
assert(view.text=='东方，启程')
assert(env.input(widget,{KEYBOARD_CURSOR_LEFT=true}))
assert(env.input(widget,{_STRING=0}))
assert(view.text=='东方，程')
assert(env.input(widget,{CUSTOM_DELETE=true}))
assert(view.text=='东方，')

view:insert('\n新段。')
view:setCursor(1+#'东方，\n')
assert(env.input(widget,{_STRING=0}))
assert(view.text=='东方，新段。')
view:setCursor(1+#'东方')
view.sel_end=view.cursor+1
commit('。')
assert(view.text=='东方。新段。')
view:insert('\nNext')
view.wrapped_text:update(view.text,7)
assert(table.concat(view.wrapped_text.lines)==view.text)
for _,line in ipairs(view.wrapped_text.lines) do assert(utf8.len(line)) end
print('Manuscript editing keeps full UTF-8 input, newline edits and codepoint boundaries.')
