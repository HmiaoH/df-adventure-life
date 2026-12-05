-- The native Perform list supplies eligible forms and executes the writing.
--@ module=true
local gui=require('gui')
local picker=reqscript('internal/resident-contracts/performance_menu')
local books=reqscript('internal/resident-contracts/books')
local model=reqscript('internal/resident-contracts/manuscripts')
local subjects=reqscript('internal/resident-contracts/work_subjects')
local feedback=reqscript('internal/resident-contracts/feedback')
local M,C,W=df.performance_menu_mode_type,df.performance_menu_choice_type,df.written_content_type
local session

local function menu()
    return df.global.game.main_interface.adventure.perform
end

local function actor(s)
    local a=session==s and dfhack.isMapLoaded() and dfhack.world.getAdventurer()
    if a and a.id==s.actor and a.hist_figure_id==s.author then return a end
end

local function bound_menu(s)
    local a=actor(s)
    local p=menu()
    if a and p.un==a and p.mode==M.WRITE_FORM_OR_WC and p.write_object==df.item.find(s.item) then return p end
end

local function show(s,entries,back,scroll)
    local p=bound_menu(s)
    if p then return picker.show(p,s,s.original,entries,back,scroll) end
end

function reset()
    local s=session
    if not s then return end
    session=nil
    picker.dismiss(dfhack.isMapLoaded() and menu() or nil,s)
    reqscript('internal/resident-contracts/art_editor').cancel(s)
end

local function leave(s)
    if session~=s then return end
    session=nil
    s.back()
end

local function observe(s)
    local a=actor(s)
    if not a then return end
    local item=df.item.find(s.item)
    local adv=df.global.adventure
    if item==s.item_ptr and item:hasWriting() then
        session=nil
        return
    end
    if not item or item.flags.removed or item.flags.garbage_collect then session=nil;return end
    local ui=df.global.game.main_interface
    if ui.image_creator.open or ui.name_creator.open or adv.menu~=df.ui_advmode_menu.Default or
            adv.wait_timer>0 or adv.player_control_state~=df.adventure_game_loop_type.TAKING_INPUT then
        s.quiet=nil
        dfhack.timeout(1,'frames',function() observe(s) end)
        return
    end
    s.quiet=(s.quiet or 0)+1
    if s.quiet<4 then
        dfhack.timeout(1,'frames',function() observe(s) end)
        return
    end
    leave(s)
end

local function launch(s,entry,subject,reopen)
    local p=bound_menu(s)
    local a=actor(s)
    if not p or not a then leave(s);return end
    local item,problem=books.native_writing_medium(a,s.item)
    if not item then
        feedback.show(problem or 'That medium is unavailable for native writing right now.')
        reopen()
        return
    end
    local main=reqscript('resident-contracts')
    local book=main.get_book(a)
    if not book then leave(s);return end
    if book.native_book_write then
        if books.update_native_write(book,a) then main.save() end
        if book.native_book_write then
            feedback.show('Finish the previous native writing first.')
            reopen()
            return
        end
    end
    local selected
    for index,record in ipairs(p.choice) do
        if record.type==entry.type and record.index==entry.index then selected=index;break end
    end
    if not selected then reopen();return end
    local row,first=p.choice[selected],p.choice[0]
    if selected>0 then p.choice[0],p.choice[selected]=row,first end
    p.scroll_position_choice=0
    p.open=true
    s.phase='dispatch'
    local screen=df.global.adventure.dungeon_screen
    dfhack.screen.invalidate()
    dfhack.timeout(1,'frames',function()
        local current=bound_menu(s)
        if not current then leave(s);return end
        if #current.choice<1 or current.choice[0]~=row then
            s.original=picker.capture(current)
            s.phase=nil
            reopen()
            return
        end
        local pending=(entry.kind or entry.inscription)
            and books.native_write_snapshot(a,item,entry.kind,subject,entry.inscription)
        local function remember_dispatch()
            if menu().open or not books.native_write_started(pending) then return false end
            book.native_book_write=pending
            main.save()
            session=nil
            return true
        end
        s.dispatching=true
        gui.simulateInput(screen,'OPTION1')
        s.dispatching=nil
        if remember_dispatch() then return end
        dfhack.timeout(1,'frames',function()
            if session~=s then return end
            if remember_dispatch() then return end
            current=bound_menu(s)
            if current and current.open and not df.global.game.main_interface.image_creator.open then
                if selected>0 and #current.choice>selected and current.choice[0]==row and current.choice[selected]==first then
                    current.choice[0],current.choice[selected]=first,row
                end
                current.scroll_position_choice=s.original.scroll
                s.original=picker.capture(current)
                s.phase=nil
                feedback.show('That writing form could not be started.')
                reopen()
            else
                s.phase='writing'
                observe(s)
            end
        end)
    end)
end

local function row(text,run)
    return {text=text,run=run,read_only=not run}
end

local function caption(value)
    return model.display_string(value or '')
end

local show_forms
local scholarly_forms={Essay=true,Manual=true,Encyclopedia=true,Dictionary=true,Atlas=true,
    TreatiseOnTechnologicalEvolution=true,StarChart=true,StarCatalogue=true}
local function show_subjects(s,entry,scroll)
    local a=actor(s)
    if not a then return end
    local function again() show_subjects(s,entry,scroll) end
    local function selected(reference) launch(s,entry,reference,again) end
    local form=model.genre_for(entry.kind)
    local rows={row('Choose what to write about'),row('Let the game choose',function() selected() end),
        row('Choose a subject or image',function()
            local p=bound_menu(s)
            if not p or not picker.suspend(p,s,s.original) then again();return end
            local art=reqscript('internal/resident-contracts/art_editor')
            local opened=art.open_native(a,'Choose a subject for the book',function(spec)
                if not spec or spec.type==df.job_art_specifier_type.None then again()
                elseif not model.subject_matches(form,spec) then
                    feedback.show('Choose a subject appropriate to the writing form.')
                    again()
                else selected{spec=spec} end
            end,again,s)
            if not opened then again() end
        end)}
    local function offer(label,entries,choice_row)
        if #entries==0 then return end
        rows[#rows+1]=row(label,function(_,position)
            scroll=position
            local options={}
            for _,value in ipairs(entries) do options[#options+1]=choice_row(value) end
            show(s,options,again)
        end)
    end
    offer('Choose a known historical event',books.history_topics(a),function(event)
        return row(caption(event.title),function() selected{event=event.id} end)
    end)
    local book=reqscript('resident-contracts').get_book(a)
    if not form.subject and book then
        offer('Use an engraving I studied',reqscript('internal/resident-contracts/engraving_study').subjects(book),function(spec)
            return row(caption(spec.name),function() selected{spec=spec} end)
        end)
    end
    if scholarly_forms[W[entry.kind]] then
        offer('Choose a scholar topic',subjects.topics_known(a),function(topic)
            return row(subjects.topic_name(topic),function() selected{scholar=topic} end)
        end)
    end
    rows[#rows+1]=row('A selected subject is cited in the original work.')
    return show(s,rows,function() show_forms(s,s.form_scroll) end,scroll)
end

local function performance(kind)
    return kind==W.Poem or kind==W.MusicalComposition or kind==W.Choreography
end

show_forms=function(s,scroll)
    local p=bound_menu(s)
    if not p then return end
    local rows={}
    for _,native in ipairs(p.choice) do
        local index=native.index
        if native.type==C.WRITE_FORM_BY_INDEX and index>=0 and index<#p.write_writing_form then
            local kind=p.write_writing_form[index]
            if s.medium=='scroll' or not performance(kind) then
                local entry={type=native.type,index=index,kind=kind}
                rows[#rows+1]=row(native.list_name,function(_,position)
                    s.form_scroll=position
                    show_subjects(s,entry)
                end)
            end
        elseif native.type==C.WRITE_WC_BY_INDEX and index>=0 and index<#p.write_wc then
            local work=p.write_wc[index]
            if work and (s.medium=='scroll' or not performance(work.type)) then
                local entry={type=native.type,index=index,inscription=performance(work.type) and work.id or nil}
                rows[#rows+1]=row(native.list_name,function(_,position)
                    launch(s,entry,nil,function() show_forms(s,position) end)
                end)
            end
        end
    end
    return show(s,rows,function() leave(s) end,scroll)
end

function open(a,id,kind,back)
    if session then return false end
    local p=menu()
    local s={actor=a.id,author=a.hist_figure_id,item=id,item_ptr=p.write_object,
        medium=kind,back=back,original=picker.capture(p)}
    session=s
    if show_forms(s) then return true end
    session=nil
    return false
end

function input(keys)
    local s=session
    if not s or s.dispatching or not bound_menu(s) then return false end
    if s.phase then return menu().open end
    return picker.input(menu(),s,keys)
end

function rows()
    local s=session
    local p=s and bound_menu(s)
    local page=p and picker.active(p,s)
    if page then return picker.render_rows(p,page) end
end
