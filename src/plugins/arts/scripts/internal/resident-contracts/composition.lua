-- DF supplies the available forms, performs the timed composition and creates
-- the work. All personal arrangements are applied to separately owned forms.
--@ module=true
local gui=require('gui')
local picker=reqscript('internal/resident-contracts/performance_menu')
local forms_model=reqscript('internal/resident-contracts/performance_forms')
local arrangement=reqscript('internal/resident-contracts/composition_editor')
local subjects=reqscript('internal/resident-contracts/work_subjects')
local feedback=reqscript('internal/resident-contracts/feedback')
local learning=reqscript('internal/resident-contracts/performance_provenance')
local manuscripts=reqscript('internal/resident-contracts/manuscripts')
local M,W,C=df.performance_menu_mode_type,df.written_content_type,df.performance_menu_choice_type
local pages={
    [M.COMPOSE_POEM]={family='poetic',kind=W.Poem,choice=C.COMPOSE_POETIC_FORM_BY_INDEX,
        subject='Choose a subject for the poem',
        legacy_fields={{'purpose','Purpose'},{'voice','Speaker'},{'tone','Tone'},{'rhyme','Rhyme and meter notes'}}},
    [M.COMPOSE_MUSICAL_COMPOSITION]={family='musical',kind=W.MusicalComposition,choice=C.COMPOSE_MUSICAL_FORM_BY_INDEX,
        subject='Choose a subject for the music',
        legacy_fields={{'purpose','Purpose'},{'section_order','Passage order notes'},{'parts','Voice and instrument notes'}}},
    [M.COMPOSE_CHOREOGRAPHY]={family='dance',kind=W.Choreography,choice=C.COMPOSE_DANCE_FORM_BY_INDEX,
        subject='Choose a subject for the dance',
        legacy_fields={{'purpose','Purpose'},{'casting','Dancers and roles'},{'accompaniment','Accompaniment notes'},
            {'rhythm','Movement and rhythm notes'}}},
}
local session
local function rules(page)
    return reqscript('internal/resident-contracts/'..(page.family=='musical' and 'music_score' or 'verse_dance'))
end
local function perform() return df.global.game.main_interface.adventure.perform end
local function matching_actor(s)
    if not dfhack.isMapLoaded() then return end
    local a=dfhack.world.getAdventurer()
    if a and a.id==s.unit and a.hist_figure_id==s.author and a.pos.x==s.x and a.pos.y==s.y and a.pos.z==s.z then return a end
end

local function actor_for(s)
    if session==s then return matching_actor(s) end
end

function reset()
    local s=session
    session=nil
    if s then
        picker.dismiss(dfhack.isMapLoaded() and perform() or nil,s)
        reqscript('internal/resident-contracts/art_editor').cancel(s)
    end
end

local function leave(s)
    local a=actor_for(s)
    local screen
    if a then
        local p=perform()
        picker.dismiss(p,s)
        if p.un==a and p.mode==s.mode then
            p.open=true
            s.phase='leaving'
            -- Keep this session until DF finishes dispatching the native Back.
            screen=df.global.adventure.dungeon_screen
            gui.simulateInput(screen,'LEAVESCREEN')
        end
    end
    reset()
    return screen
end

local function back_to_performance(s)
    local screen=leave(s)
    if not screen then return end
    -- In DF 53.17, leaving a compose form list closes the whole performance
    -- menu. Open its native parent only after DF has finished that input.
    dfhack.timeout(1,'frames',function()
        if session or not matching_actor(s) or perform().open or dfhack.gui.getCurViewscreen(true)~=screen then return end
        local focus=dfhack.gui.getCurFocus()
        if #focus==1 and focus[1]=='dungeonmode/Default' then gui.simulateInput(screen,'A_PERFORM') end
    end)
end

local function show(s,rows,back,scroll)
    local adv=actor_for(s)
    if not adv then reset();return end
    s.phase='options'
    if not picker.show(perform(),s,s.original,rows,back,scroll) then leave(s) end
end

local function watch(s)
    if session~=s then return end
    if not actor_for(s) then reset();return end
    if s.phase=='options' and not picker.active(perform(),s) then leave(s);return end
    dfhack.timeout(1,'frames',function() watch(s) end)
end

local function row(label,run) return {text=label,run=run,read_only=not run} end
local function draft(s)
    return {
        changes=manuscripts.copy(s.changes), spec=s.spec, name=s.name, title=s.old_title,
        source_work=s.source_work,arrangement_form=s.arrangement_form,
    }
end

local function save_draft(s,force)
    if not s.dirty and not force then return end
    manuscripts.save_composition(s.author,s.page.kind,s.form,draft(s))
    s.dirty=false
end

local function choices(s)
    local p=perform()
    local forms=p[s.page.family..'_form']
    local out={}
    for i,c in ipairs(s.original.choices) do
        if c.type==s.page.choice and c.index>=0 and c.index<#forms then
            local f=forms[c.index]
            if f then
                local label=c.list_name
                local title=f.name.nickname
                if f.original_author==s.author and title~='' and not label:find(title,1,true) then
                    label=('%s (%s)'):format(label,title)
                end
                out[#out+1]={id=f.id,row=i-1,label=label,form=f}
            end
        end
    end
    return out
end

local function validate(s,form)
    if not form then return nil,'The form settings are no longer available.' end
    if s.source_work then
        local source=df.written_content.find(s.source_work)
        if not source or source.type~=s.page.kind or source.poetic_form~=form.id then
            return nil,'The work selected for adaptation is no longer available.'
        end
    end
    if s.old_title and not s.name and not manuscripts.native_string(s.old_title) then
        return nil,'Use characters supported by the game for the title.'
    end
    local ok,valid,reason=pcall(forms_model.validate,s.page.family,form,rules(s.page),s.changes)
    if not ok then
        dfhack.printerr(valid)
        return nil,'The form settings are no longer available.'
    end
    return valid,reason
end

local function result_since(first,owner,kind,form,result)
    local all=df.global.world.written_contents.all
    for i=#all-1,0,-1 do
        local work=all[i]
        if work.id<first then break end
        if work.author==owner and work.type==kind and (work.poetic_form==form or work.id==result) then return work end
    end
end

local function selected_form(s)
    return df[s.page.family..'_form'].find(s.arrangement_form or s.form)
end

local function is_arranged(s)
    return s.arrangement_form and s.arrangement_form~=s.form or next(s.changes)~=nil
end

local function publish(s,quick)
    local a=actor_for(s)
    if not a then reset();return end
    local p=perform()
    local n
    if p.un==a and p.mode==s.mode then
        for _,entry in ipairs(choices(s)) do if entry.id==s.form then n=entry.row;break end end
    end
    if not n then leave(s);feedback.show('The form settings are no longer available.');return end
    local main=reqscript('resident-contracts')
    local book=main.get_book(a)
    if book.composition then feedback.show('Finish the previous composition first.');return false end
    if not quick then
        local valid,reason=validate(s,selected_form(s))
        if not valid then feedback.show(reason);return false end
    end
    local first=df.global.written_content_next_id
    p.open=true
    s.phase='submitting'
    local offset=math.max(0,n-8)
    p.scroll_position_choice=offset
    gui.simulateInput(df.global.adventure.dungeon_screen,'OPTION'..(n-offset+1))
    local g=df.global.adventure
    local result=result_since(first,s.author,s.page.kind,s.form)
    local composing=g.local_composing_writing_form==s.page.kind and g.local_composing_writing_form_id==s.form
        and (g.offload_timer>0 or g.long_action_duration>0)
    if not p.open and (composing or result) then
        local site=reqscript('internal/resident-contracts/world_sites').local_site(a)
        local source=learning.composition_source(book,s.page.family,s.form) or {}
        if not quick and s.source_work then source.source_work,source.adaptation=s.source_work,true end
        book.composition={owner=s.author,first=first,kind=s.page.kind,family=s.page.family,form=s.form,
            changes=not quick and s.changes or nil,spec=not quick and s.spec or nil,site=site and site.id,source=source,
            title=not quick and s.old_title or nil,name=not quick and s.name or nil,result=result and result.id,
            arrangement_form=not quick and s.arrangement_form or nil,force_variant=not quick and is_arranged(s),
            keep_draft=quick or nil}
        main.save()
    else
        feedback.show('The game could not start this composition.')
        if p.open and p.un==a and p.mode==s.mode then
            p.open=false
            return false
        end
    end
    reset()
end

local forms,design

local function image_subject(s,chosen,back)
    local a=actor_for(s)
    if not a then reset();return end
    s.phase='subject'
    if not picker.suspend(perform(),s,s.original) then leave(s);return end
    local art_editor=reqscript('internal/resident-contracts/art_editor')
    if not art_editor.open_native(a,s.page.subject,chosen,back,s) then back() end
end

local function studied_subjects(a)
    local book=reqscript('resident-contracts').get_book(a)
    return book and reqscript('internal/resident-contracts/engraving_study').subjects(book) or {}
end

local function studied_row(s,studied,chosen,parent)
    if #studied==0 then return row('No studied engraving is available.') end
    return row('Use an engraving I studied',function(_,scroll)
        local rows={}
        for _,spec in ipairs(studied) do
            rows[#rows+1]=row(manuscripts.display_string(spec.name),function() chosen(spec) end)
        end
        show(s,rows,function() parent(scroll) end)
    end)
end

local function set_subject(s,spec)
    s.spec=spec and spec.type~=df.job_art_specifier_type.None and spec or nil
end

local function simple(s,parent,position)
    local actor=actor_for(s)
    if not actor then reset();return end
    local function back(scroll) simple(s,parent,scroll or position) end
    local function start()
        if publish(s)==false then back() end
    end
    local function chosen(spec)
        if not actor_for(s) then return end
        set_subject(s,spec)
        start()
    end
    show(s,{
        row(s.page.subject,function()
            image_subject(s,chosen,back)
        end),
        studied_row(s,studied_subjects(actor),chosen,back),
        row('Let the game choose the subject',function() chosen() end),
    },parent,position)
end

local function detailed(s,parent)
    local form=selected_form(s)
    if not form then feedback.show('The form settings are no longer available.');parent();return end
    local model=rules(s.page)
    local function resume(back)
        if not actor_for(s) then return end
        if not picker.suspend(perform(),s,s.original) then leave(s);return end
        s.phase='details'
        back()
    end
    local state=s.editor
    if not state then
        local family=s.page.family
        local source=s.source_work and df.written_content.find(s.source_work)
        local function details(section)
            local ok,lines=pcall(forms_model.inspect,family,form,model,s.changes,function(candidate)
                if section=='preview' then return model.describe(family,candidate) end
                if section=='overview' then return family=='poetic' and model.poetic_meter(candidate) or model.dance_details(candidate) end
                if section=='ensemble' then return model.dance_ensemble(candidate) end
                local index=section-1
                if family=='musical' then return model.passage_details(candidate.passages[index],index) end
                if family=='poetic' then return model.poetic_part_details(candidate.parts[index],section) end
                return model.dance_section_details(candidate,candidate.sections[index],section)
            end)
            if ok then return lines end
            dfhack.printerr(lines)
            return {'The form settings are no longer available.'}
        end
        state={kind=s.page.family,form=form,model=model,changes=s.changes,
            base_name=dfhack.df2utf(s.form_label),groups=model.settings(s.page.family,form),
            base_details=function()
                local base=df[family..'_form'].find(s.form)
                return base and model.describe(family,base) or {'The form settings are no longer available.'}
            end,
            source_name=source and dfhack.df2utf(source.title) or nil,
            result_is_variant=function() return is_arranged(s) end,
            actor=function() return actor_for(s) end,save=function(force) save_draft(s,force) end,
            changed=function() s.dirty=true end,
            discard=function()
                manuscripts.save_composition(s.author,s.page.kind,s.form,nil)
                s.changes,s.spec,s.name,s.old_title,s.editor,s.source_work,s.arrangement_form={},nil,nil,nil,nil,nil,nil
            end,
            title=function() return s.name and s.name.native or s.old_title,s.name and s.name.translated end,
            clear_name=function() s.name,s.old_title,s.dirty=nil,nil,true end,
            validate=function() return validate(s,form) end,
            subject_text=function() return s.spec and subjects.describe(s.spec) end,
            has_subject=function() return s.spec~=nil end,
            subject_label=s.page.subject,
            studied=function()
                local actor=actor_for(s)
                return actor and studied_subjects(actor) or {}
            end,
            change_subject=function(spec) set_subject(s,spec);s.dirty=true end,
            details=details,
            name=function(back)
                local a=actor_for(s)
                if not a then return end
                local function again() resume(back) end
                local naming=reqscript('internal/resident-contracts/native_work_name')
                if not naming.open(a,s.name,function(name)
                    if not actor_for(s) then return end
                    s.name,s.old_title,s.dirty=name,nil,true
                    save_draft(s)
                    again()
                end,again) then again() end
            end,
            image=function(back)
                local function again() resume(back) end
                image_subject(s,function(spec)
                    if not actor_for(s) then return end
                    set_subject(s,spec)
                    s.dirty=true
                    save_draft(s)
                    again()
                end,again)
            end,
            publish=function(back) if publish(s)==false then resume(back) end end,
        }
        s.editor=state
    end
    state.back=parent
    resume(function() arrangement.open(state) end)
end

local function known_works(s,a)
    local out={}
    local book=reqscript('resident-contracts').get_book(a)
    local person=df.historical_figure.find(s.author)
    local info=person and person.info and person.info.known_info
    local class=df[s.page.family..'_form']
    for _,id in ipairs(info and info.known_written_contents or {}) do
        local work=df.written_content.find(id)
        if work and work.type==s.page.kind then
            local provenance=book and learning.provenance(book,id)
            local same=work.poetic_form==s.form or provenance and provenance.family==s.page.family
                and provenance.source_form==s.form and provenance.result_form==work.poetic_form
            if same and class.find(work.poetic_form) then out[#out+1]=work end
        end
    end
    return out
end

local function restore_draft(s,saved)
    s.dirty=false
    s.changes=manuscripts.copy(saved.changes or {})
    s.spec,s.name,s.old_title,s.editor=saved.spec,saved.name,saved.title,nil
    s.source_work,s.arrangement_form=saved.source_work,saved.arrangement_form
    local form=next(s.changes) and selected_form(s)
    if form then
        for _,group in ipairs(rules(s.page).settings(s.page.family,form)) do
            s.changes[group.key]=arrangement.choice_value(group,s.changes[group.key])
        end
    end
    if s.page.family=='musical' and s.changes.first_group then
        local form=selected_form(s)
        local order=form and rules(s.page).playback_order(form,s.changes)
        if order then
            s.changes.first_group=nil
            s.changes.playback_order=arrangement.normalized_order(order)
        end
    end
end

local function composition_style(s,parent,position)
    local function again(scroll) composition_style(s,parent,scroll or position) end
    show(s,{
        row('Simple composition',function(_,scroll) simple(s,function() again(scroll) end) end),
        row('Detailed composition',function(_,scroll) detailed(s,function() again(scroll) end) end),
    },parent,position)
end

design=function(s,scroll)
    local a=actor_for(s)
    if not a then reset();return end
    local function again(position) design(s,position or scroll) end
    local function back() forms(s,s.form_scroll) end
    local rows={row(('Base form: %s'):format(s.form_label))}
    local saved=manuscripts.composition(s.author,s.page.kind,s.form)
    if saved then
        if selected_form(s) then
            rows[#rows+1]=row('Refine draft',function(_,position) detailed(s,function() again(position) end) end)
        else
            rows[#rows+1]=row('Discard unavailable draft',function(_,position)
                local dialogs=require('gui.dialogs')
                s.phase='confirmation'
                dialogs.showYesNoPrompt('Discard composition draft','Discard your unpublished changes?',COLOR_YELLOW,function()
                    if not actor_for(s) then return end
                    manuscripts.save_composition(s.author,s.page.kind,s.form,nil)
                    restore_draft(s,{})
                    again(position)
                end,function() if actor_for(s) then again(position) end end)
            end)
        end
    else
        rows[#rows+1]=row('Start composition',function(_,position)
            restore_draft(s,{})
            composition_style(s,function() again(position) end)
        end)
        local works=known_works(s,a)
        if #works>0 then
            rows[#rows+1]=row('Adapt a known work',function(_,position)
                local originals={}
                for _,work in ipairs(works) do
                    originals[#originals+1]=row(work.title,function()
                        restore_draft(s,{source_work=work.id,arrangement_form=work.poetic_form,
                            spec=subjects.original_specification(work)})
                        s.dirty=true
                        detailed(s,function() again(position) end)
                    end)
                end
                show(s,originals,function() again(position) end)
            end)
        end
    end
    rows[#rows+1]=row('View base form details',function(_,position)
        local details={}
        local base=df[s.page.family..'_form'].find(s.form)
        for _,line in ipairs(base and rules(s.page).describe(s.page.family,base) or {}) do
            details[#details+1]=row(manuscripts.display_string(line))
        end
        show(s,details,function() again(position) end)
    end)
    rows[#rows+1]=row('Use native quick composition',function(_,position)
        if publish(s,true)==false then again(position) end
    end)
    show(s,rows,back,scroll)
end

forms=function(s,position)
    local rows={}
    local model=rules(s.page)
    for _,entry in ipairs(choices(s)) do
        local summary=model.summary(s.page.family,entry.form)
        local label=('%s | %s'):format(dfhack.df2utf(entry.label),summary)
        if manuscripts.composition(s.author,s.page.kind,entry.id) then label=('%s [Draft]'):format(label) end
        rows[#rows+1]=row(manuscripts.display_string(label),function(_,scroll)
            local saved=manuscripts.composition(s.author,s.page.kind,entry.id) or {}
            s.form,s.form_label,s.form_scroll=entry.id,entry.label,scroll
            restore_draft(s,saved)
            design(s)
        end)
    end
    if #rows==0 then leave(s);return end
    show(s,rows,function() back_to_performance(s) end,position)
end

function ensure(adv,p)
    if session or not adv or not p.open or p.un~=adv or not pages[p.mode] then return end
    local s={unit=adv.id,author=adv.hist_figure_id,x=adv.pos.x,y=adv.pos.y,z=adv.pos.z,
        mode=p.mode,page=pages[p.mode],phase='opening',changes={},original=picker.capture(p)}
    session=s
    dfhack.timeout(1,'frames',function()
        if not actor_for(s) or not p.open or p.un~=adv or p.mode~=s.mode then reset();return end
        forms(s,s.original.scroll)
        if session==s then watch(s) end
    end)
end

function input(adv,p,keys)
    if not session then ensure(adv,p) end
    local s=session
    if not s then return false end
    if s.phase=='opening' then return p.open and not keys.LEAVESCREEN and not keys._MOUSE_R end
    return s.phase=='options' and actor_for(s) and picker.input(p,s,keys) or false
end

function native_page(p)
    return session and picker.active(p,session)
end

function native_rows(p,current)
    return picker.render_rows(p,current)
end

-- A composition already in flight at upgrade keeps its pre-upgrade text.
-- New compositions never submit these legacy fields to the completion hook.
local legacy_sections={
    poetic={'Stanza %d',{'refrain','Written refrain'}},
    musical={'Score passage %d',{'voices','Voice and instrument notes'}},
    dance={'Choreography section %d',{'roles','Dancers and roles'},{'formation','Formation notes'},
        {'path','Route notes'},{'action','Movement and rhythm notes'}},
}
local function legacy_body(p)
    if not p.sections then return p.body end
    local format=legacy_sections[p.family]
    local lines={}
    if p.body then lines[#lines+1]=p.body end
    for i,section in ipairs(p.sections) do
        local body={}
        if section.body then body[#body+1]=section.body end
        for n=2,#format do
            local field=format[n]
            if section[field[1]] then
                body[#body+1]=field[2]
                body[#body+1]=section[field[1]]
            end
        end
        if section.title or #body>0 then
            lines[#lines+1]=section.title or format[1]:format(i)
            for _,line in ipairs(body) do lines[#lines+1]=line end
        end
    end
    return #lines>0 and table.concat(lines,'\n\n') or nil
end

function update(book,adv)
    local p=book.composition
    if not p or p.owner~=adv.hist_figure_id then return end
    local work=result_since(p.first,p.owner,p.kind,p.form,p.result)
    if work then
        if not dfhack.isMapLoaded() then return end
        p.result=work.id
        local title=p.name and dfhack.utf2df(p.name.native) or p.title and manuscripts.native_string(p.title)
        if title then work.title=title end
        if (p.force_variant or p.changes and next(p.changes)) and work.poetic_form==p.form then
            local tag=p.family..'_form'
            local person=df.historical_figure.find(p.owner)
            local info=person and person.info and person.info.known_info
            local known=info and info['known_'..tag..'s']
            local f=df[tag].find(p.arrangement_form or p.form)
            local ok,variant=pcall(forms_model.create_variant,
                p.family,f,rules({family=p.family}),p.owner,known,p.changes or {},work.title,p.name)
            if not ok then
                dfhack.printerr(variant)
                feedback.show('The work is complete, but the arrangement could not be applied.')
            else
                work.poetic_form=variant.id
            end
        end
        if p.spec then
            if subjects.attach(work,p.spec) then subjects.remember(work,p.spec)
            else
                feedback.show('The work is complete, but the subject could not be recorded.')
                p.spec=nil
            end
        end
        learning.remember_composition(book,p,work)
        reqscript('internal/resident-contracts/art_knowledge').authored(adv,work,nil,p.site,'native')
        local notes={}
        for _,page in pairs(pages) do
            if page.kind==p.kind then
                for _,field in ipairs(page.legacy_fields) do
                    local value=p.fields and p.fields[field[1]]
                    if value then notes[#notes+1]={label=field[2],value=value} end
                end
                break
            end
        end
        local body=legacy_body(p)
        if body or #notes>0 then
            local native_form=df[p.family..'_form'].find(work.poetic_form)
            local playable=native_form and rules({family=p.family}).describe(p.family,native_form)
            manuscripts.publish{{work=work,content={body=body,performance_fields=notes,
                performance_sections=p.sections,arrangement=playable}}}
        end
        if not p.keep_draft then manuscripts.save_composition(p.owner,p.kind,p.form,nil) end
        book.composition=nil
        return true
    end
    local a=df.global.adventure
    if dfhack.isMapLoaded() and a.menu==df.ui_advmode_menu.Default and a.offload_timer==0 and a.long_action_duration==0 then
        p.idle_checks=(p.idle_checks or 0)+1
        if p.idle_checks>=12 then book.composition=nil;return true end
    end
end
