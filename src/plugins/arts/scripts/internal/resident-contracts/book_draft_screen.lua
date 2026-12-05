-- The native inventory remains parked while this window edits its draft.
--@ module=true
local gui=require('gui')
local widgets=require('gui.widgets')
local dialogs=require('gui.dialogs')
local utils=require('utils')
local lists=reqscript('internal/resident-contracts/translated_list')
local books=reqscript('internal/resident-contracts/books')
local model=reqscript('internal/resident-contracts/manuscripts')
local text_input=reqscript('internal/resident-contracts/manuscript_text')
local subjects=reqscript('internal/resident-contracts/work_subjects')
local naming=reqscript('internal/resident-contracts/native_work_name')
local layout=reqscript('internal/resident-contracts/art_editor_layout')
local feedback=reqscript('internal/resident-contracts/feedback')

local function cleaned(text)
    return type(text)=='string' and text:find('%S') and text or nil
end

local function display(value)
    return model.display_string(value or '')
end

local function summary(value)
    local text=value and value:match('^[^\r\n]*') or ''
    if #text<=38 then return display(text) end
    local last=utf8.len(text) and utf8.offset(text,0,36) or 36
    return display(text:sub(1,last-1)..'...')
end

local function label(frame,text,action,visible)
    return widgets.WrappedLabel{view_id='rc_text',frame=frame,text_to_wrap=text,auto_height=false,
        on_click=action,visible=visible==nil and true or visible,scroll_keys={}}
end

local function set_label(view,value)
    view.text_to_wrap=value
    if view.frame_parent_rect then view:updateLayout() end
end

local function set_text(view,value)
    value=value or ''
    if view:getText()==value then return end
    view:setText(value)
    view:clearHistory()
    if view.frame_body then
        view:setCursor(1)
        view:updateScrollbar(1)
    end
end

local function choice(text,run)
    return {text=text,run=run}
end

local Screen=defclass(Screen,gui.Screen)
Screen.ATTRS{focus_path='resident-contracts/manuscript-editor',state=DEFAULT_NIL}

function Screen:onRender()
    self:renderParent()
    Screen.super.onRender(self)
end

function Screen:active_actor()
    return self.state.actor()
end

function Screen:save(force)
    if not self:active_actor() then return end
    local state=self.state
    if state.dirty or force then
        model.save_draft(state.owner,state.id,model.copy(state.draft))
        state.dirty=false
        state.status='Draft saved'
        if self.subviews.status then set_label(self.subviews.status,state.status) end
    end
    return true
end

function Screen:changed()
    local state=self.state
    if state.dirty then return end
    state.dirty=true
    state.status='Unsaved changes'
    set_label(self.subviews.status,state.status)
end

function Screen:book_title()
    local state=self.state
    if state.lesson and not state.draft.title then return ('Workshop notes: %s'):format(state.lesson.label) end
    return books.manuscript_title(self:active_actor(),state.draft,state.prior)
end

function Screen:form()
    return model.genre(self.state.draft.genre)
end

function Screen:chapter()
    local state=self.state
    local index=state.selected-#state.old
    return state.draft.sections[index],index
end

function Screen:chapter_title(index)
    local state=self.state
    local work=state.old[index]
    if work then return model.work_title(work),true end
    local section=state.draft.sections[index-#state.old]
    return books.chapter_title(self:active_actor(),state.draft,section,index,df.written_content_type[self:form().native])
end

function Screen:total_chapters()
    local state=self.state
    return #state.old+#state.draft.sections
end

function Screen:can_add()
    local state=self.state
    return state.kind=='quire' and (not state.draft.layout_explicit or state.draft.chaptered)
end

function Screen:can_delete(index)
    return index>#self.state.old and #self.state.draft.sections>1
end

local function reference_text(a,ref)
    return subjects.describe(ref.spec) or books.event_title(a,ref.event) or subjects.topic_name(ref.scholar) or
        ref.value or ref.note
end

local function role_reference(target,role)
    if role=='Subject' and (target.event or target.spec or target.scholar) then return target end
    for _,entry in ipairs(target.references or {}) do
        if entry.role==role then return entry end
    end
end

local function role_name(role)
    for _,entry in ipairs(subjects.roles()) do if entry[1]==role then return entry[2] end end
    return role
end

function Screen:reference_summary(target)
    local ref=role_reference(target,'Subject')
    local count=#(target.references or {})
    if ref then return reference_text(self:active_actor(),ref) end
    return count>0 and ('References (%d)'):format(count) or nil
end

function Screen:layout_value()
    local state=self.state
    if state.kind=='scroll' then return 'Single scroll' end
    return state.draft.chaptered and 'Book with chapters' or 'Single work'
end

function Screen:genre_fields()
    local fields={}
    for _,field in ipairs(self:form().fields) do
        if field[1]~='tone' then fields[#fields+1]=field end
    end
    return fields
end

function Screen:automatic_count()
    local state=self.state
    local draft=state.draft
    local count=draft.title and 0 or 1
    if not state.journal and not state.lesson then
        if not draft.genre_explicit then count=count+1 end
        if not draft.source_explicit then count=count+1 end
        if not draft.style then count=count+1 end
    end
    for index=1,model.section_count(draft) do
        if not draft.sections[index].title then count=count+1 end
    end
    return count
end

function Screen:directory_rows()
    local state=self.state
    local draft=state.draft
    local rows={}
    local function add(page,text,value,marker,index)
        rows[#rows+1]={page=page,text=text,value=value,marker=marker,chapter=index}
    end
    add('book','Book title',draft.title and summary(draft.title) or
        (state.prior or state.lesson) and summary(self:book_title()) or 'Automatic')
    if state.lesson then
        add('genre','Writing form',summary(state.lesson.label))
        add('details','Form details',('Teacher: %s'):format(summary(state.lesson.teacher_name)))
    elseif not state.journal then
        add('genre','Writing form',draft.genre_explicit and self:form().name or 'Automatic')
        add('layout','Layout',self:layout_value())
        add('references','Subject and references',summary(self:reference_summary(draft) or 'Automatic'))
        local style=draft.style
        add('style','Style and tone',style and ('Writing style: %s, %s'):format(style.name,style.strength)
            or summary(draft.fields.tone or 'Automatic'))
        add('source','Source nature',model.source(draft.source))
        local fields,filled=self:genre_fields(),0
        for _,field in ipairs(fields) do
            if cleaned(draft.fields[field[1]]) then filled=filled+1 end
        end
        if #fields>0 then add('details','Form details',('Fields %d/%d'):format(filled,#fields)) end
    end
    add('chapter',('Chapters (%d)'):format(self:total_chapters()),nil,self:can_add() and '[+]' or nil,state.selected)
    for index=1,self:total_chapters() do
        local work=state.old[index]
        local locked=work~=nil
        local marker=locked and '[Lock]' or self:can_delete(index) and
            (state.confirm_remove==index and '[Del?]' or '[-]') or nil
        local details
        if not state.journal then
            local section=draft.sections[index-#state.old]
            local edition=work and model.edition(work)
            local pages=section and section.pages or work and math.max(1,work.page_end-work.page_start+1) or 1
            local body=section and section.body or edition and edition.content.body
            local status=cleaned(body) and 'Text written' or locked and 'Summary only' or 'Text empty'
            if section and index>#state.old+model.section_count(draft) then
                status=cleaned(body) and 'Text retained' or 'Empty retained'
            end
            details=('%d pg, %s'):format(pages,status)
        end
        local title,named=self:chapter_title(index)
        if named then title=('Chapter %d: %s'):format(index,summary(title)) end
        add('chapter',title,details or (locked and 'Published chapter' or 'Draft chapter'),marker,index)
    end
    local preview=not state.journal and ('Time %d, auto %d'):format(6+2*model.page_count(draft),self:automatic_count())
    add('preview','Preview and publish',preview)
    return rows
end

function Screen:refresh_directory(focus_chapter)
    local state,view=self.state,self.subviews.directory
    local top=view.page_top
    local selected=view:getSelected()
    local rows=self:directory_rows()
    if focus_chapter then
        for i=#rows,1,-1 do
            if rows[i].chapter==state.selected then selected=i;break end
        end
    end
    self.updating=true
    view:setChoices(rows,selected)
    if not focus_chapter then view:on_scrollbar(top) end
    self.updating=false
end

function Screen:show_page(page,index,focus_right)
    if self.state.page~=page or index and self.state.selected~=index then self:save() end
    if index then self.state.selected=index end
    if page=='references' then self.state.reference_role='Subject' end
    self.state.page,self.state.confirm_remove=page,nil
    self.state.chapter_references=nil
    self.picker=nil
    self:refresh_directory()
    self:refresh_page(focus_right~=false)
end

function Screen:add_chapter()
    if not self:can_add() then return end
    local draft=self.state.draft
    if not draft.chaptered and not draft.layout_explicit then draft.chaptered=true end
    draft.sections[#draft.sections+1]={pages=1}
    self.state.selected=self:total_chapters()
    self.state.page='chapter'
    self:changed()
    self:refresh_directory(true)
    self:refresh_page(true)
end

function Screen:delete_chapter(index)
    if not self:can_delete(index) then return end
    local state=self.state
    if state.confirm_remove~=index then
        state.confirm_remove=index
        self:refresh_directory()
        self:refresh_delete_action()
        return
    end
    state.confirm_remove=nil
    table.remove(state.draft.sections,index-#state.old)
    state.selected=math.min(index,self:total_chapters())
    state.page='chapter'
    self:changed()
    self:refresh_directory(true)
    self:refresh_page(true)
end

function Screen:refresh_delete_action()
    local state=self.state
    set_label(self.subviews.delete_chapter,
        state.confirm_remove==state.selected and 'Confirm delete' or 'Delete chapter')
end

function Screen:move_chapter(offset)
    local state=self.state
    if state.page~='chapter' then return end
    local section,index=self:chapter()
    local sections=state.draft.sections
    if not section or not sections[index+offset] then return end
    sections[index],sections[index+offset]=sections[index+offset],section
    state.selected=state.selected+offset
    state.confirm_remove=nil
    self:changed()
    self:refresh_directory(true)
    self:refresh_page(true)
end

function Screen:suspend(open_native)
    if not self:save() then return end
    local state,views=self.state,self.subviews
    layout.capture(state,views.window,views.directory,self:right_list())
    state.input_focus=nil
    for _,id in ipairs{'book_title','chapter_title','body'} do
        if views[id]:hasFocus() then
            state.input_focus={id=id,cursor=views[id]:getCursor(),line=views[id].render_start_line_y}
        end
    end
    self:dismiss()
    local function restore()
        if state.actor() then Screen{state=state}:show() end
    end
    dfhack.timeout(1,'frames',function()
        local actor=state.actor()
        if actor and not open_native(actor,restore) then restore() end
    end)
end

function Screen:right_list()
    local views=self.subviews
    return self.picker and views.picker or self.state.page=='book' and views.book_actions
        or self.state.page=='references' and views.references or views.actions
end

function Screen:close_picker()
    local picker=self.picker
    if not picker then return end
    self.picker=nil
    picker.focus:setFocus(true)
end

function Screen:pick(title,rows)
    if #rows==0 then return end
    local views=self.subviews
    local focus=self.focus_group.cur or self:right_list()
    self.picker={focus=focus}
    local entries={choice(title)}
    for _,entry in ipairs(rows) do entries[#entries+1]=entry end
    entries[#entries+1]=choice('Back',function() end)
    views.picker:setChoices(entries,2)
    views.picker:setFocus(true)
end

function Screen:choose_name()
    local state=self.state
    self:suspend(function(actor,restore)
        local opened=naming.open(actor,state.draft.native_name,function(name)
            if not state.actor() then return end
            state.draft.native_name=name
            state.draft.title=cleaned(name.translated) or cleaned(name.native)
            state.status='Draft saved'
            model.save_draft(state.owner,state.id,model.copy(state.draft))
            restore()
        end,restore)
        if not opened then feedback.show('The native name creator is unavailable right now.') end
        return opened
    end)
end

function Screen:set_reference(target,role,reference)
    local prior=role_reference(target,role)
    if not prior and not next(reference) then return end
    if role=='Subject' then
        if target.spec==reference.spec and target.event==reference.event and target.scholar==reference.scholar then return end
        target.spec,target.event,target.scholar=reference.spec,reference.event,reference.scholar
    else
        target.references=target.references or {}
        for index=#target.references,1,-1 do
            if target.references[index].role==role then table.remove(target.references,index) end
        end
        if next(reference) then
            reference.role=role
            target.references[#target.references+1]=reference
        end
    end
    self:changed()
    self:refresh_directory()
    self:refresh_page()
end

function Screen:reference_actions(target,role)
    local state=self.state
    local a=self:active_actor()
    if not a then return {} end
    local function set(ref) self:set_reference(target,role,ref) end
    local function select_image()
        self:suspend(function(actor,restore)
            return reqscript('internal/resident-contracts/art_editor').open_native(actor,
                'Choose a subject for the book',function(spec)
                    if spec and spec.type~=df.job_art_specifier_type.None then
                        local figurative=role=='Character' or role=='Recipient'
                        if figurative and spec.type~=df.job_art_specifier_type.HistoricalFigure or
                                role=='Subject' and target==state.draft and not model.subject_matches(self:form(),spec) then
                            feedback.show('Choose a subject appropriate to the writing form.')
                        else
                            if role=='Subject' then
                                target.spec,target.event,target.scholar=spec,nil,nil
                            else
                                target.references=target.references or {}
                                local prior=role_reference(target,role)
                                if prior then prior.spec,prior.event,prior.value=spec,nil,nil
                                else target.references[#target.references+1]={role=role,spec=spec} end
                            end
                            state.status='Draft saved'
                            model.save_draft(state.owner,state.id,model.copy(state.draft))
                        end
                    end
                    restore()
                end,restore)
        end)
    end
    local function event_choices()
        local rows={}
        for _,event in ipairs(books.history_topics(a)) do
            rows[#rows+1]=choice(display(event.title),function() set{event=event.id} end)
        end
        if #rows>0 then self:pick('Known historical events',rows)
        else feedback.show('Learn a history event from a story or a written work first.') end
    end
    local book=reqscript('resident-contracts').get_book(a)
    local images=book and reqscript('internal/resident-contracts/engraving_study').subjects(book) or {}
    local rows={choice('Choose a subject or image',select_image)}
    if role=='Subject' or role=='MoralLesson' then rows[#rows+1]=choice('Choose a known historical event',event_choices) end
    if role=='Subject' and #images>0 and (target~=state.draft or not self:form().subject) then
        rows[#rows+1]=choice('Use an engraving I studied',function()
            local list={}
            for _,spec in ipairs(images) do
                list[#list+1]=choice(display(spec.name),function() set{spec=spec} end)
            end
            self:pick('Studied engravings',list)
        end)
    end
    if role=='Subject' and self:form().academic then
        local topics=subjects.topics_known(a)
        if #topics>0 then
            rows[#rows+1]=choice('Choose a scholar topic',function()
                local list={}
                for _,topic in ipairs(topics) do
                    list[#list+1]=choice(subjects.topic_name(topic),function() set{scholar=topic} end)
                end
                self:pick('Known scholar topics',list)
            end)
        end
    end
    if role=='ValueAgenda' then
        rows={choice('Choose a value',function()
            local list={}
            for id=0,#df.value_type do
                local value=df.value_type[id]
                if value and value~='NONE' then
                    local name=value:gsub('_',' '):lower()
                    list[#list+1]=choice(name,function() set{value=value} end)
                end
            end
            self:pick('Value agenda',list)
        end)}
    end
    rows[#rows+1]=choice('Clear reference',function() set{} end)
    return rows
end

function Screen:change_genre(id,lesson)
    local state=self.state
    local draft=state.draft
    if state.prior or draft.genre_explicit==id and draft.lesson==(lesson and lesson.id) then return end
    local chaptered,source=draft.chaptered,draft.source
    model.change_genre(draft,id or 'essay',state.kind)
    draft.genre_explicit=id or nil
    if draft.layout_explicit and not state.lesson then draft.chaptered=chaptered end
    if draft.source_explicit and not state.lesson then draft.source=source end
    if state.lesson or lesson then
        draft.layout_explicit=lesson and true or nil
        draft.source_explicit=lesson and 'fact' or nil
    end
    if lesson then
        draft.chaptered,draft.source=false,'fact'
    end
    draft.lesson,state.lesson=lesson and lesson.id,lesson
    self:changed()
    self:refresh_directory()
    self:refresh_page()
end

local style_default={name='Concise',strength='Somewhat',skill='WRITING'}
local style_strengths={'Thorough','Somewhat','Hint'}

function Screen:change_style(key,value)
    if self.updating then return end
    local state=self.state
    local draft=state.draft
    if key=='auto' then
        if not draft.style then return end
        state.last_style,draft.style=draft.style,nil
    else
        if draft.style and (not key or draft.style[key]==value) then return end
        draft.style=draft.style or model.copy(state.last_style or style_default)
        if key then draft.style[key]=value end
    end
    self:changed()
    self:refresh_directory()
    self:refresh_page()
end

function Screen:action_rows()
    local state,draft=self.state,self.state.draft
    local page=state.page
    if page=='genre' then
        if state.prior then return {choice('Published form is fixed'),choice(self:form().name)} end
        local rows={}
        if state.lesson then
            rows[#rows+1]=choice(display(state.lesson.label))
            rows[#rows+1]=choice(('Teacher: %s'):format(summary(state.lesson.teacher_name)))
        end
        rows[#rows+1]=choice('Automatic',function() self:change_genre() end)
        local lessons=#draft.sections==1 and books.notebook_options(self:active_actor()) or {}
        if #lessons>0 then
            rows[#rows+1]=choice('Write a craft lesson notebook',function()
                local entries={}
                for _,lesson in ipairs(lessons) do
                    entries[#entries+1]=choice(display(lesson.label),function()
                        self:change_genre('manual',lesson)
                    end)
                end
                self:pick('Choose a craft lesson reviewed by your teacher',entries)
            end)
        end
        local groups={
            {'History and accounts',{'chronicle','biography','culture'}},
            {'Practical and academic',{'guide','manual','essay','encyclopedia','dictionary','atlas'}},
            {'Literary writing',{'fiction','story','sermon','novel','play','letter'}},
        }
        for _,group in ipairs(groups) do
            rows[#rows+1]=choice(group[1])
            for _,id in ipairs(group[2]) do
                local form=model.genre(id)
                local constraint=form.subject and ('%s (%s)'):format(form.name,form.subject) or form.name
                if df.written_content_type[form.native] then
                    rows[#rows+1]=choice(constraint,function() self:change_genre(id) end)
                end
            end
        end
        return rows
    elseif page=='layout' then
        if state.kind=='scroll' or state.prior then return {choice(self:layout_value()),choice('Published layout is fixed')} end
        local function set(value)
            if draft.layout_explicit and draft.chaptered==value then return end
            draft.chaptered=value
            draft.layout_explicit=true
            self:changed()
            self:refresh_directory()
            self:refresh_page()
        end
        return {choice('Book with chapters',function() set(true) end),
            choice('Single work',function() set(false) end),
            choice('Single work publishes its first section. Other sections stay in the draft.')}
    elseif page=='references' then
        local target=state.chapter_references and self:chapter() or draft
        local active=state.reference_role or 'Subject'
        local editable=not state.prior or state.chapter_references
        local rows={}
        for _,record in ipairs(subjects.roles()) do
            local role,caption=table.unpack(record)
            local current=role_reference(target,role)
            local value=reference_text(self:active_actor(),current or {}) or 'Unset'
            local run
            if editable then
                run=function()
                    state.reference_role=role
                    self:refresh_page()
                end
            end
            rows[#rows+1]={text=caption,value=summary(value),run=run}
        end
        if editable then
            rows[#rows+1]=choice(('Reference role: %s'):format(role_name(active)))
            for _,action in ipairs(self:reference_actions(target,active)) do rows[#rows+1]=action end
        end
        if state.chapter_references then
            rows[#rows+1]=choice('Return to chapter',function() self:show_page('chapter',state.selected) end)
        end
        return rows
    elseif page=='source' then
        local rows={}
        for _,entry in ipairs(model.sources()) do
            local run
            if not state.prior then
                run=function()
                    if draft.source_explicit==entry[1] then return end
                    draft.source,draft.source_explicit=entry[1],entry[1]
                    self:changed()
                    self:refresh_directory()
                    self:refresh_page()
                end
            end
            rows[#rows+1]=choice(entry[2],run)
        end
        return rows
    end
    return {}
end

function Screen:edit_chapter_pages()
    local section=self:chapter()
    if not section then return end
    local rows={}
    for _,pages in ipairs{1,4,12} do
        rows[#rows+1]=choice(('Pages to write: %d'):format(pages),function()
            if section.pages==pages then return end
            section.pages=pages
            self:changed()
            self:refresh_directory()
            self:refresh_page()
        end)
    end
    self:pick('Page count',rows)
end

function Screen:edit_chapter_nature()
    local section=self:chapter()
    if not section then return end
    local function set(value)
        if section.nature==value then return end
        section.nature=value
        self:changed()
        self:refresh_page()
    end
    local rows={choice('Unset',function() set(nil) end)}
    for _,entry in ipairs(model.sources()) do
        rows[#rows+1]=choice(entry[2],function() set(entry[1]) end)
    end
    self:pick('Chapter nature',rows)
end

function Screen:chapter_references()
    self:save()
    self.state.page,self.state.chapter_references='references',true
    self.state.reference_role='Subject'
    self:refresh_page(true)
end

function Screen:review()
    local state,actor=self.state,self:active_actor()
    local pages=model.page_count(state.draft)
    local item,reason,issue=books.manuscript_prerequisite(actor,state.id,state.draft)
    local medium=item or books.inventory_medium(actor,state.id)
    local facts={}
    if medium then facts[#facts+1]=('Writing medium: %s'):format(dfhack.items.getReadableDescription(medium)) end
    facts[#facts+1]=state.kind=='quire' and ('Pages to write: %d'):format(pages) or 'Length: one scroll'
    facts[#facts+1]=('Writing time: %d ticks'):format(6+2*pages)
    facts[#facts+1]=item and 'Ready to write' or reason
    return item,issue,facts
end

function Screen:preview_text()
    local state=self.state
    local lines={self:book_title()}
    local draft=state.draft
    if not draft.title then lines[#lines+1]='The book title will be filled automatically.' end
    if not state.journal and not state.lesson then
        if not draft.genre_explicit then lines[#lines+1]='The writing form will be filled automatically.' end
        if not draft.source_explicit then lines[#lines+1]='The source nature will be filled automatically.' end
        if not draft.style then lines[#lines+1]='Writing uses the default style.' end
        local subject=self:reference_summary(draft)
        if subject then lines[#lines+1]=('Subject: %s'):format(subject) end
        for _,line in ipairs(model.description(draft)) do lines[#lines+1]=line end
    end
    local count=#state.old+model.section_count(draft)
    if count<self:total_chapters() then
        lines[#lines+1]='Single work publishes its first section. Other sections stay in the draft.'
    end
    lines[#lines+1]=''
    for index=1,count do lines[#lines+1]=self:chapter_title(index) end
    for index=1,count do
        local work=state.old[index]
        local edition=work and model.edition(work)
        local section=not work and draft.sections[index-#state.old]
        if section and not section.title then lines[#lines+1]=('Automatic title: %s'):format(self:chapter_title(index)) end
        lines[#lines+1]=''
        lines[#lines+1]=self:chapter_title(index)
        lines[#lines+1]=edition and edition.content.body or section and (section.body or '') or
            'The game did not record the full text of this work.'
    end
    return table.concat(lines,'\n')
end

function Screen:publish()
    local state=self.state
    local actor=self:active_actor()
    if not actor then return end
    local item,issue,facts=self:review()
    if not item then
        if type(issue)=='number' then self:show_page('chapter',#state.old+issue)
        elseif issue=='title' then self:show_page('book')
        elseif issue=='subject' then self:show_page('references')
        elseif issue=='genre' then self:show_page('genre') end
        dialogs.showMessage('Finish writing',facts[#facts],COLOR_YELLOW)
        return
    end
    local duration=6+2*model.page_count(state.draft)
    table.insert(facts,1,display(self:book_title()))
    dialogs.showYesNoPrompt('Finish writing',table.concat(facts,'\n'),COLOR_WHITE,function()
        local current=self:active_actor()
        if not current then return end
        local ready,warning=books.manuscript_prerequisite(current,state.id,state.draft)
        if not ready then feedback.show(warning);return end
        self:save()
        self:dismiss()
        local lesson=state.draft.lesson
        local ok,message=books.start_writing(current,{action=lesson and 'notebook' or 'manuscript',medium=state.id,
            draft=model.copy(state.draft),duration=duration,lesson=lesson,
            pages=lesson and state.kind=='quire' and model.page_count(state.draft) or nil})
        if not ok then
            if message then feedback.show(message) end
            state.back()
        end
    end)
end

function Screen:finish(force)
    self:save(force)
    self:dismiss()
    if self:active_actor() then self.state.back() end
end

function Screen:discard()
    dialogs.showYesNoPrompt('Discard manuscript draft','Discard your unpublished changes?',COLOR_YELLOW,function()
        local state=self.state
        if not self:active_actor() then return end
        if model.draft(state.owner,state.id) then model.save_draft(state.owner,state.id,nil) end
        self:dismiss()
        state.back()
    end)
end

function Screen:import_body()
    if self.state.page~='chapter' or not self:chapter() then return end
    local content,err=text_input.import_file()
    if not content then dialogs.showMessage('Load UTF-8 file',err,COLOR_WHITE);return end
    self.subviews.body:setFocus(true)
    self.subviews.body:setText(content)
    self.subviews.body:setCursor(1)
end

function Screen:focus_right()
    local state,views=self.state,self.subviews
    local page=state.page
    local target=self.picker and views.picker
        or page=='book' and (state.journal and views.book_title or views.book_actions)
        or page=='chapter' and views.body
        or page=='details' and views.detail_1
        or page=='style' and (state.draft.style and views.style_names or views.style_modes)
        or page=='preview' and views.preview_body
        or self:right_list()
    target:setFocus(true)
end

function Screen:refresh_book_actions()
    local views,draft=self.subviews,self.state.draft
    local rows={
        choice('Use the native name creator',self:callback('choose_name')),
        choice('Clear title',function()
            if not draft.title and not draft.native_name then return end
            draft.title,draft.native_name=nil,nil
            self:changed()
            self:refresh_directory()
            self:refresh_page()
        end),
    }
    local name=draft.native_name
    if name and name.native and name.native~=draft.title then
        rows[#rows+1]=choice(('Native title: %s'):format(summary(name.native)))
    end
    views.book_actions:setChoices(rows,views.book_actions:getSelected())
end

function Screen:refresh_page(focus)
    local state,views=self.state,self.subviews
    local draft=state.draft
    local page=state.page
    self.updating=true
    if page=='book' then
        set_text(views.book_title,draft.title)
        set_label(views.title_result,draft.title and summary(draft.title)
            or 'Leave the title blank to name it automatically.')
        self:refresh_book_actions()
    elseif page=='chapter' then
        local section=self:chapter()
        local work=state.old[state.selected]
        local edition=work and model.edition(work)
        set_text(views.chapter_title,section and (section.title or '') or self:chapter_title(state.selected))
        set_text(views.body,section and (section.body or '') or edition and edition.content.body or
            'The game did not record the full text of this work.')
        set_label(views.chapter_state,section and (not section.title and
            ('Automatic title: %s'):format(summary(self:chapter_title(state.selected))) or 'Draft chapter')
            or 'Published chapter')
        local pages=section and section.pages or work and work.page_end-work.page_start+1
        set_label(views.pages,('Page count: %d'):format(pages or 1))
        set_label(views.nature,('Chapter nature: %s'):format(model.source(section and section.nature) or 'Unset'))
        self:refresh_delete_action()
    elseif page=='details' then
        local fields=self:genre_fields()
        for index=1,5 do
            local field=fields[index]
            if field then
                set_label(self.field_labels[index],field[2])
                set_text(views['detail_'..index],draft.fields[field[1]])
            end
        end
    elseif page=='style' then
        local style=draft.style or state.last_style or style_default
        local function style_options(list,values,current)
            local rows,selected={},1
            for index,value in ipairs(values) do
                rows[index]={text=value}
                if current==value then selected=index end
            end
            list:setChoices(rows,selected)
        end
        style_options(views.style_names,model.style_names(),style.name)
        style_options(views.style_strengths,style_strengths,style.strength)
        views.style_modes:setSelected(draft.style and 2 or 1)
        set_label(views.style_skill,('Skill: %s'):format(style.skill))
        set_text(views.tone,draft.fields.tone)
    elseif page=='preview' then
        local _,_,facts=self:review()
        for index,view in ipairs(self.review_labels) do set_label(view,facts[index] or '') end
        set_text(views.preview_body,self:preview_text())
    else
        local same_page=self.actions_page==page
        local list=self:right_list()
        local top=list.page_top
        list:setChoices(self:action_rows(),same_page and list:getSelected() or 1)
        if same_page then list:on_scrollbar(top) end
        self.actions_page=page
    end
    self.updating=false
    if focus then self:focus_right() end
end

local function active_page(state,id)
    return function() return state.page==id end
end

function Screen:init()
    local state=self.state
    local on_book,on_chapter=active_page(state,'book'),active_page(state,'chapter')
    local on_preview,on_details=active_page(state,'preview'),active_page(state,'details')
    local on_style,on_references=active_page(state,'style'),active_page(state,'references')
    local function editable() return on_chapter() and self:chapter()~=nil end
    local function extended_chapter() return editable() and not state.journal end
    local function chapter_pages() return on_chapter() and not state.journal end
    local function on_manual_style() return on_style() and state.draft.style~=nil end
    local function changed_title(value)
        if self.updating then return end
        value=cleaned(value)
        if state.draft.title==value then return end
        local had_name=state.draft.native_name
        state.draft.title,state.draft.native_name=value,nil
        self:changed()
        self:refresh_directory()
        if had_name then self:refresh_book_actions() end
    end
    local directory=layout.Directory{view_id='directory',marker_width=6,frame={l=0,t=0,w=25,b=2},
        on_select=function(_,row)
            if row and not self.updating then self:show_page(row.page,row.chapter,false) end
        end,on_submit=function() self:focus_right() end}
    local function run_action(_,row) if row and row.run then row.run() end end
    local actions=lists.List{view_id='actions',frame={l=0,t=0,r=0,b=0},
        visible=function()
            return not (on_book() or on_chapter() or on_preview() or on_details() or on_style() or on_references())
        end,on_submit=run_action}
    local references=layout.Directory{view_id='references',frame={l=0,t=0,r=0,b=0},
        visible=on_references,on_submit=run_action}
    local title_result=label({l=0,t=1,r=0,h=1},'',nil,function() return on_book() and not state.journal end)
    local chapter_state=label({l=0,t=2,r=0,h=1},'',nil,on_chapter)
    local pages=label({l=0,t=3,w=17,h=1},'',self:callback('edit_chapter_pages'),chapter_pages)
    pages.active=function() return extended_chapter() and state.kind=='quire' end
    local nature=label({l=18,t=3,r=0,h=1},'',self:callback('edit_chapter_nature'),extended_chapter)
    local delete_chapter=label({r=0,t=4,w=19,h=1},'Delete chapter',
        function() self:delete_chapter(state.selected) end,
        function() return extended_chapter() and self:can_delete(state.selected) end)
    local function style_list(id,frame,key)
        local list
        list=lists.List{view_id=id,frame=frame,visible=on_manual_style,on_submit=function(_,row)
            if not row then return end
            list:setFocus(true)
            self:change_style(key,row.text)
        end}
        return list
    end
    local style_modes=lists.List{view_id='style_modes',frame={l=0,t=0,w=22,h=2},visible=on_style,
        on_submit=run_action,choices={
            choice('Automatic',function() self:change_style('auto');self:focus_right() end),
            choice('Manual style',function() self:change_style();self:focus_right() end),
        }}
    local style_skill=label({l=24,b=1,r=0,h=1},'',function()
        local current=state.draft.style or state.last_style or style_default
        self:change_style('skill',current.skill=='WRITING' and 'PROSE' or 'WRITING')
    end,on_manual_style)
    local right={
        actions,references,
        label({l=0,t=0,r=0,h=1},state.journal and 'Handwritten title' or 'Book title',nil,on_book),
        widgets.TextArea{view_id='book_title',frame={l=0,t=1,r=0,h=1},one_line_mode=true,
            visible=function() return on_book() and state.journal end,on_text_change=changed_title},
        lists.List{view_id='book_actions',frame={l=0,t=2,r=0,h=3},visible=on_book,on_submit=run_action},
        title_result,
        label({l=0,t=0,w=16,h=1},'Chapter title',nil,on_chapter),
        label({r=12,t=0,w=10,h=1},'Move up',function() self:move_chapter(-1) end,
            function() local _,i=self:chapter();return editable() and i>1 end),
        label({r=0,t=0,w=12,h=1},'Move down',function() self:move_chapter(1) end,
            function() local _,i=self:chapter();return editable() and i<#state.draft.sections end),
        widgets.TextArea{view_id='chapter_title',frame={l=0,t=1,r=0,h=1},one_line_mode=true,
            visible=on_chapter,active=editable,on_text_change=function(value)
                local section=self:chapter()
                if self.updating or not section then return end
                value=cleaned(value)
                if section.title==value then return end
                section.title=value
                self:changed()
                self:refresh_directory()
                set_label(chapter_state,section.title and 'Draft chapter'
                    or ('Automatic title: %s'):format(summary(self:chapter_title(state.selected))))
            end},
        chapter_state,pages,nature,delete_chapter,
        label({l=0,t=4,w=21,h=1},'Chapter references',self:callback('chapter_references'),extended_chapter),
        label({l=0,t=state.journal and 3 or 5,w=18,h=1},'Body text',nil,on_chapter),
        label({r=0,t=state.journal and 3 or 5,w=20,h=1},'Load UTF-8 file',self:callback('import_body'),editable),
        widgets.TextArea{view_id='body',frame={l=0,t=state.journal and 4 or 6,r=0,b=0},visible=on_chapter,
            on_text_change=function(value)
                local section=self:chapter()
                if self.updating or not section then return end
                value=value~='' and value or nil
                if section.body==value then return end
                local written=cleaned(value)~=nil
                local refresh=written~=(cleaned(section.body)~=nil)
                section.body,section.body_authored=value,written or nil
                self:changed()
                if refresh and not state.journal then self:refresh_directory() end
            end},
        widgets.TextArea{view_id='preview_body',frame={l=0,t=4,r=0,b=0},visible=on_preview},
        style_modes,
        label({l=0,t=2,w=22,h=1},'Writing style',nil,on_manual_style),
        label({l=24,t=2,r=0,h=1},'Strength',nil,on_manual_style),
        style_list('style_names',{l=0,t=3,w=22,b=1},'name'),
        style_list('style_strengths',{l=24,t=3,r=0,h=3},'strength'),
        style_skill,
        label({l=0,b=0,w=8,h=1},'Tone',nil,on_style),
        widgets.TextArea{view_id='tone',frame={l=9,b=0,r=0,h=1},visible=on_style,one_line_mode=true,
            on_text_change=function(value)
                if self.updating then return end
                value=cleaned(value)
                if state.draft.fields.tone==value then return end
                state.draft.fields.tone=value
                self:changed()
                self:refresh_directory()
            end},
    }
    self.review_labels={}
    for index=1,4 do
        local view=label({l=0,t=index-1,r=0,h=1},'',nil,on_preview)
        self.review_labels[index]=view
        right[#right+1]=view
    end
    self.field_labels={}
    for index=1,5 do
        local function visible() return on_details() and self:genre_fields()[index]~=nil end
        local view=label({l=0,t=2*(index-1),r=0,h=1},'',nil,visible)
        self.field_labels[index]=view
        right[#right+1]=view
        right[#right+1]=widgets.TextArea{view_id='detail_'..index,frame={l=0,r=0,t=index*2-1,h=1},
            visible=visible,one_line_mode=true,on_text_change=function(value)
                local field=self:genre_fields()[index]
                if self.updating or not field then return end
                value=cleaned(value)
                local previous=state.draft.fields[field[1]]
                if previous==value then return end
                state.draft.fields[field[1]]=value
                self:changed()
                if (previous==nil)~=(value==nil) then self:refresh_directory() end
            end}
    end
    local status=label({l=36,b=0,r=18,h=1},state.status or 'Editing draft')
    self:addviews{layout.Window{view_id='window',frame=state.frame or {w=94,h=32},
        resize_min={w=76,h=24},split_right='book_content',frame_title=state.journal and 'Travel journal' or 'Custom book',
        subviews={
            directory,
            widgets.Divider{view_id='editor_divider',frame={l=26,w=1,t=0,b=2},
                frame_style=gui.FRAME_THIN,frame_style_t=false,frame_style_b=false},
            widgets.Panel{view_id='book_content',frame={l=28,t=0,r=0,b=2},subviews={
                widgets.Panel{frame={l=0,t=0,r=0,b=0},visible=function() return not self.picker end,subviews=right},
                lists.List{view_id='picker',frame={l=0,t=0,r=0,b=0},
                    visible=function() return self.picker~=nil end,on_submit=function(_,entry)
                        if not entry or not entry.run then return end
                        self:close_picker()
                        entry.run()
                    end},
            }},
            label({l=0,b=0,w=18,h=1},'Save and exit',function() self:finish(true) end),
            label({l=18,b=0,w=17,h=1},'Discard draft',self:callback('discard')),
            status,
            label({r=0,b=0,w=17,h=1},'Begin writing',self:callback('publish')),
        }}}
    local views=self.subviews
    views.status=status
    views.delete_chapter,views.style_skill=delete_chapter,style_skill
    views.title_result,views.chapter_state,views.pages,views.nature=title_result,chapter_state,pages,nature
    for _,id in ipairs{'book_title','chapter_title','body','preview_body','tone',
            'detail_1','detail_2','detail_3','detail_4','detail_5'} do
        text_input.configure(views[id])
    end
    local original=directory.onInput
    local screen=self
    function directory:onInput(keys)
        local row=keys._MOUSE_L and self:marker_under_mouse()
        if row and row.marker=='[+]' then screen:add_chapter();return true end
        if row and (row.marker=='[-]' or row.marker=='[Del?]') then
            screen:delete_chapter(row.chapter)
            return true
        end
        return original(self,keys)
    end
    self:refresh_directory(state.page=='chapter')
    if state.left_row then
        self.updating=true
        directory:setSelected(state.left_row)
        self.updating=false
    end
    self:refresh_page(true)
    if state.right_row then self:right_list():setSelected(state.right_row) end
end

function Screen:onShow()
    Screen.super.onShow(self)
    local state,views=self.state,self.subviews
    if state.left_scroll then
        layout.restore(state,views.directory,self:right_list())
        local input=state.input_focus
        local view=input and views[input.id]
        if view and utils.getval(view.visible) and utils.getval(view.active) then
            view:setFocus(true)
            if input.cursor then view:setCursor(input.cursor) end
            if input.line then view:updateScrollbar(input.line) end
        end
    end
end

function Screen:onInput(keys)
    if not self:active_actor() then self:dismiss();return true end
    if keys.LEAVESCREEN or keys._MOUSE_R then
        if self.picker then self:close_picker() else self:finish() end
        return true
    end
    if keys.CUSTOM_CTRL_S then self:save(true);return true end
    local views=self.subviews
    if keys.CUSTOM_TAB then
        if views.directory.focus then self:focus_right() else views.directory:setFocus(true) end
        return true
    end
    if self.picker then return self:inputToSubviews(keys) end
    local readonly=self.state.page=='preview' and views.preview_body
        or self.state.page=='chapter' and not self:chapter() and views.body
    if readonly then
        local over=readonly:getMousePos()
        local direction=over and (keys._MOUSE_WHEEL_UP and 'up_small' or keys._MOUSE_WHEEL_DOWN and 'down_small')
            or readonly:hasFocus() and (keys.STANDARDSCROLL_UP and 'up_small' or keys.STANDARDSCROLL_DOWN and 'down_small'
                or keys.STANDARDSCROLL_PAGEUP and 'up_large' or keys.STANDARDSCROLL_PAGEDOWN and 'down_large')
        if direction then readonly:onScrollbar(direction);return true end
        if readonly.scrollbar:onInput(keys) then return true end
        if keys._MOUSE_L and over then readonly:setFocus(true);return true end
        if readonly:hasFocus() and not keys._MOUSE_L then return true end
    else
        for _,id in ipairs{'book_title','chapter_title','body','tone','detail_1','detail_2','detail_3','detail_4','detail_5'} do
            local view=views[id]
            if utils.getval(view.visible) and view:hasFocus() and
                    (text_input.input(view,keys) or keys.SELECT and view:onInput(keys)) then return true end
        end
    end
    return self:inputToSubviews(keys)
end

function open(state)
    if #state.old>0 then state.page,state.selected='chapter',#state.old+1
    else state.page,state.selected='book',1 end
    return Screen{state=state}:show()
end
