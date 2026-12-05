-- Resizable two-column editor. Only values written to the native form appear here.
--@ module=true
local gui=require('gui')
local widgets=require('gui.widgets')
local dialogs=require('gui.dialogs')
local lists=reqscript('internal/resident-contracts/translated_list')
local layout=reqscript('internal/resident-contracts/art_editor_layout')
local manuscripts=reqscript('internal/resident-contracts/manuscripts')
local feedback=reqscript('internal/resident-contracts/feedback')

local function row(label,run)
    return {text=manuscripts.display_string(label),run=run}
end

local function button(frame,text,run)
    return widgets.WrappedLabel{view_id='rc_text',frame=frame,text_to_wrap=text,
        auto_height=false,on_click=run}
end

function normalized_order(order)
    for i,index in ipairs(order) do if index~=i-1 then return order end end
end

function choice_value(group,value)
    if value~='native' and value~=group.current_value then return value end
end

local function value_label(group,value)
    if value==nil or value=='native' then
        return group.current_label and group.current_label~='' and group.current_label or 'Use the original form'
    end
    for _,choice in ipairs(group.options) do if choice.value==value then return choice.label end end
    return 'The form settings are no longer available.'
end

function option_active(group,value,selected)
    selected=choice_value(group,selected)
    return value=='native' and selected==nil or selected~=nil and value==selected
end

local Screen=defclass(Screen,gui.Screen)
Screen.ATTRS{focus_path='resident-contracts/performance-editor',state=DEFAULT_NIL}

function Screen:onRender()
    self:renderParent()
    Screen.super.onRender(self)
end

function Screen:keep_position()
    layout.capture(self.state,self.subviews.window,self.subviews.directory,self.subviews.settings)
end

function Screen:park(operation)
    local state=self.state
    self:keep_position()
    state.save()
    self:dismiss()
    operation(function() if state.actor() then open(state) end end)
end

function Screen:save_exit(force)
    local state=self.state
    self:keep_position()
    if state.actor() then state.save(force) end
    self:dismiss()
    if state.actor() then state.back() end
end

function Screen:discard()
    local state=self.state
    dialogs.showYesNoPrompt('Discard composition draft','Discard your unpublished changes?',COLOR_YELLOW,function()
        if not state.actor() then return end
        state.discard()
        self:dismiss()
        state.back()
    end)
end

function Screen:publish()
    local state=self.state
    local ok,message=state.validate()
    if not ok then feedback.show(message);return end
    dialogs.showYesNoPrompt('Finish composition','Begin composing this work?',COLOR_YELLOW,function()
        if state.actor() then self:park(state.publish) end
    end)
end

local function add_facts(rows,lines)
    for _,line in ipairs(lines) do rows[#rows+1]=row(line) end
end

function Screen:option_rows(rows,group)
    local state=self.state
    local current=state.changes[group.key]
    for _,option in ipairs(group.options) do
        local selected=option_active(group,option.value,current)
        local label=(selected and '[x] %s' or '[ ] %s'):format(option.label)
        rows[#rows+1]=row(label,not option.disabled and function()
            local value=choice_value(group,option.value)
            if current==value then return end
            state.changes[group.key]=value
            local ok,reason=state.validate()
            if not ok then
                state.changes[group.key]=current
                feedback.show(reason)
                return
            end
            state.changed()
            self:refresh_choice()
        end)
    end
end

function Screen:refresh_choice()
    local list=self.subviews.settings
    self:refresh_right(list:getSelected(),list.page_top)
end

function Screen:add_group(rows,group,always_open)
    local current=self.state.changes[group.key]
    rows[#rows+1]=row(('%s: %s'):format(group.label,value_label(group,current)),not always_open and function()
        self.expanded=self.expanded~=group.key and group.key or nil
        self:refresh_choice()
    end)
    if always_open or self.expanded==group.key then self:option_rows(rows,group) end
end

function Screen:add_groups(rows,accept,always_open)
    for _,group in ipairs(self.state.groups) do
        if accept(group.key) then self:add_group(rows,group,always_open) end
    end
end

function Screen:tracks(rows)
    local state,score=self.state,self.state.model
    local order=score.playback_order(state.form,state.changes)
    if not order then rows[#rows+1]=row('The form settings are no longer available.') end
    for i,index in ipairs(order or {}) do
        local repeats=state.changes['repeats/'..index]
        if repeats=='native' then repeats=nil end
        rows[#rows+1]=row(score.play_group(state.form.play_order[index],repeats,repeats))
        local function move(other)
            order[i],order[other]=order[other],order[i]
            state.changes.first_group=nil
            state.changes.playback_order=normalized_order(order)
            state.changed()
            self:refresh_choice()
        end
        rows[#rows+1]=row('Play group earlier',i>1 and function() move(i-1) end)
        rows[#rows+1]=row('Play group later',i<#order and function() move(i+1) end)
        self:add_group(rows,self.groups['repeats/'..index])
    end
    if state.changes.playback_order or state.changes.first_group then
        rows[#rows+1]=row('Restore native playback order',function()
            state.changes.playback_order,state.changes.first_group=nil,nil
            state.changed()
            self:refresh_right()
        end)
    end
end

function Screen:subject(rows)
    local state=self.state
    rows[#rows+1]=row(('Subject: %s'):format(state.subject_text() or 'Unset'))
    rows[#rows+1]=row(state.subject_label,function() self:park(state.image) end)
    local studied=state.studied()
    rows[#rows+1]=#studied==0 and row('No studied engraving is available.') or row('Use an engraving I studied',function()
        self.subpage=function(entries)
            local function back() self.subpage=nil;self:refresh_right(3) end
            for _,spec in ipairs(studied) do
                entries[#entries+1]=row(spec.name,function() state.change_subject(spec);back() end)
            end
            entries[#entries+1]=row('Back',back)
        end
        self:refresh_right()
    end)
    rows[#rows+1]=row('Clear subject',state.has_subject() and function()
        state.change_subject()
        self:refresh_choice()
    end)
end

function Screen:voices(rows)
    for _,voice in ipairs(self.state.model.voice_rows(self.state.form)) do
        local instrument=voice.instrument
        rows[#rows+1]=row(voice.text,instrument and function()
            local recipes=reqscript('internal/resident-contracts/instrument_recipes').describe(instrument)
            self.subpage=function(entries)
                for _,recipe in ipairs(recipes) do
                    entries[#entries+1]=row((' '):rep(recipe.indent)..recipe.text)
                end
                entries[#entries+1]=row('Back',function() self.subpage=nil;self:refresh_right() end)
            end
            self:refresh_right()
        end or nil)
    end
end

function Screen:effective(key)
    local group=self.groups[key]
    if group then return value_label(group,self.state.changes[key]) end
end

function section_change(kind,index,changes)
    local prefix=(kind=='poetic' and 'part_%d_' or 'section_%d_'):format(index)
    local tempo,rhythm='tempo/'..(index-1),'rhythm/'..(index-1)
    local first
    for key,value in pairs(changes) do
        local matches=kind=='musical' and (key==tempo or key==rhythm)
            or kind~='musical' and key:sub(1,#prefix)==prefix
        if matches and value~='native' and (not first or key<first) then first=key end
    end
    return first
end

function Screen:section_summary(index,base)
    local state=self.state
    local key=section_change(state.kind,index,state.changes)
    local value=key and self:effective(key)
    return value and ('%s / %s'):format(base,value) or base
end

function Screen:title(rows)
    local state=self.state
    local title,translated=state.title()
    rows[#rows+1]=row(('Native-language title: %s'):format(title or 'Native title'))
    if translated and translated~=title then rows[#rows+1]=row(('Translated title: %s'):format(translated)) end
    rows[#rows+1]=row('Choose a name in the game language',function() self:park(state.name) end)
    if title then
        rows[#rows+1]=row('Restore automatic title',function()
            state.clear_name()
            self:refresh_right()
        end)
    end
end

local purpose_keys={musical='purpose',poetic='mood',dance='context'}

function Screen:global(rows)
    local state=self.state
    local kind=state.kind
    self:add_groups(rows,function(key)
        if kind=='musical' then return key=='tempo' or key=='rhythm' or key=='syncopation' end
        if kind=='poetic' then return key:match('^line_meter_') end
        return key~='context' and not key:match('^section_')
    end)
    if kind~='musical' then add_facts(rows,state.details('overview')) end
end

function Screen:preview(rows)
    local state=self.state
    rows[#rows+1]=row(state.result_is_variant() and 'Result: an independent form' or 'Result: use the base form')
    if state.source_name then rows[#rows+1]=row(('Source work: %s'):format(state.source_name)) end
    local title=state.title()
    rows[#rows+1]=row(('Work title: %s'):format(title or 'Native title'))
    rows[#rows+1]=row(('Subject: %s'):format(state.subject_text() or 'Unset'))
    local inherited=0
    for _,group in ipairs(state.groups) do
        local value=state.changes[group.key]
        if value~=nil and value~='native' then
            rows[#rows+1]=row(('Changed: %s: %s'):format(group.label,value_label(group,value)))
        else
            inherited=inherited+1
        end
    end
    rows[#rows+1]=row(('Inherited native settings: %d'):format(inherited))
    if state.changes.playback_order then rows[#rows+1]=row('Changed: playback group order') end
    add_facts(rows,state.details('preview'))
    rows[#rows+1]=row('The game sets the composition time.')
end

function Screen:refresh_right(index,top)
    local rows={}
    local state=self.state
    local section=self.pages[state.selected].section
    if self.subpage then
        self.subpage(rows)
    elseif section=='title' then
        self:title(rows)
    elseif section=='base' then
        rows[#rows+1]=row(('Base form: %s'):format(state.base_name))
        if state.source_name then rows[#rows+1]=row(('Source work: %s'):format(state.source_name)) end
        add_facts(rows,state.base_details())
    elseif section=='subject' then
        self:subject(rows)
    elseif section=='purpose' then
        self:add_groups(rows,function(key) return key==purpose_keys[state.kind] end,true)
    elseif section=='global' then
        self:global(rows)
    elseif section=='preview' then
        self:preview(rows)
    elseif section=='playback' then
        self:tracks(rows)
    elseif section=='voices' then
        self:voices(rows)
    elseif section=='ensemble' then
        add_facts(rows,state.details('ensemble'))
    else
        local i=section-1
        local kind=state.kind
        if kind=='musical' then
            self:add_groups(rows,function(key) return key=='tempo/'..i or key=='rhythm/'..i end)
        elseif kind=='poetic' then
            local prefix=('part_%d_'):format(section)
            self:add_groups(rows,function(key) return key:sub(1,#prefix)==prefix end)
        else
            local prefix=('section_%d_'):format(section)
            self:add_groups(rows,function(key) return key:sub(1,#prefix)==prefix end)
        end
        add_facts(rows,state.details(section))
    end
    local settings=self.subviews.settings
    settings:setChoices(rows,index or 1)
    if top then settings:on_scrollbar(top) end
end

function Screen:select_page(index,focus_right)
    if self.updating or not self.pages[index] then return end
    self.state.selected=index
    self.subpage=nil
    self.expanded=nil
    self:refresh_right()
    if focus_right then self.subviews.settings:setFocus(true) end
end

function Screen:init()
    local state=self.state
    local kind,form=state.kind,state.form
    local function display_value(value)
        if value then return manuscripts.display_string(value) end
    end
    self.groups={}
    for _,group in ipairs(state.groups) do self.groups[group.key]=group end
    local purpose=self.groups[purpose_keys[kind]]
    self.pages={
        {text='Title',section='title',value=function() return display_value(state.title() or 'Native title') end},
        {text='Base form',section='base',value=display_value(state.base_name)},
        {text='Subject',section='subject',value=function() return display_value(state.subject_text() or 'Unset') end},
    }
    local function page(text,section,value)
        self.pages[#self.pages+1]={text=text,section=section,value=value}
    end
    if purpose then
        page(purpose.label,'purpose',function() return display_value(value_label(purpose,state.changes[purpose.key])) end)
    end
    if kind=='musical' then
        page('Global tempo and rhythm','global',function()
            return display_value(('%s / %s'):format(self:effective('tempo') or 'Unset',self:effective('rhythm') or 'Unset'))
        end)
        if #form.play_order>0 then
            page('Playback groups','playback',function()
                local order=state.model.playback_order(form,state.changes)
                if order then return display_value(('First playback group: %d'):format(order[1]+1)) end
            end)
        end
        page('Native voices','voices',display_value(('Voices: %d'):format(#form.instruments)))
    elseif kind=='poetic' then
        page('Global meter','global',function()
            return display_value(self:effective('line_meter_pattern') or self:effective('line_meter_length')
                or (form.flags.tone_patterns and 'Tonal meter' or 'Accent meter'))
        end)
    else
        page('Formation and movements','global',function()
            return display_value(self:effective('formation') or self:effective('path') or 'Use the original form')
        end)
        page('Accompaniment and dancers','ensemble',display_value(state.model.accompaniment(form) or 'No accompaniment'))
    end
    local vector=kind=='musical' and form.passages or kind=='poetic' and form.parts or form.sections
    local pattern=kind=='musical' and '%d. Passage'
        or kind=='poetic' and '%d. Verse part' or '%d. Dance section'
    for i=1,#vector do
        local value=kind=='musical' and state.model.passage_caption(vector[i-1])
            or kind=='poetic' and state.model.stanza_caption(vector[i-1])
            or kind=='dance' and state.model.section_caption(vector[i-1])
        page(pattern:format(i),i,function() return display_value(self:section_summary(i,value)) end)
    end
    page('Preview','preview',function()
        return state.result_is_variant() and 'Independent form' or 'Use the base form'
    end)
    state.selected=math.min(state.selected or 1,#self.pages)
    self:addviews{layout.Window{view_id='window',frame=state.frame or {w=86,h=30},
        resize_min={w=76,h=24},frame_title='Detailed composition',subviews={
        layout.Directory{view_id='directory',frame={l=0,t=0,b=2},
            on_select=function(index) self:select_page(index) end,
            on_submit=function(index) self:select_page(index,true) end},
        widgets.Divider{view_id='editor_divider',frame={w=1,t=0,b=2},frame_style=gui.FRAME_THIN,
            frame_style_t=false,frame_style_b=false},
        lists.List{view_id='settings',frame={t=0,r=0,b=2},
            on_submit=function(_,entry) if entry.run and state.actor() then entry.run() end end},
        button({l=0,b=0,w=18,h=1},'Save and exit',function() self:save_exit(true) end),
        button({l=20,b=0,w=13,h=1},'Discard',function() self:discard() end),
        button({r=0,b=0,w=18,h=1},'Finish composition',function() self:publish() end),
    }}}
    self.updating=true
    self.subviews.directory:setChoices(self.pages,state.selected)
    self.updating=false
    self:refresh_right(state.right_row)
end

function Screen:onShow()
    Screen.super.onShow(self)
    layout.restore(self.state,self.subviews.directory,self.subviews.settings)
end

function Screen:onInput(keys)
    if not self.state.actor() then self:dismiss();return true end
    if keys.LEAVESCREEN or keys._MOUSE_R then
        if self.subpage then self.subpage=nil;self:refresh_right() else self:save_exit() end
        return true
    end
    if keys.CUSTOM_TAB then
        local left,right=self.subviews.directory,self.subviews.settings
        if left.focus then right:setFocus(true) else left:setFocus(true) end
        return true
    end
    if keys.CUSTOM_CTRL_S then self.state.save(true);return true end
    return self:inputToSubviews(keys)
end

function open(state)
    Screen{state=state}:show()
end
