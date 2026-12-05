-- Player controls for editing a draft and working on an inventory item.
--@ module=true
local gui=require('gui')
local dialogs=require('gui.dialogs')
local books=reqscript('internal/resident-contracts/books')
local model=reqscript('internal/resident-contracts/manuscripts')
local inventory_choice=reqscript('internal/resident-contracts/book_inventory_choice')
local feedback=reqscript('internal/resident-contracts/feedback')

local function row(text,run)
    return {text=text,run=run}
end

local function fields(editor,rows,back,scroll)
    return inventory_choice.open_editor_page(editor,rows,back,scroll)
end

local function schedule(a,job)
    local ok,message=books.start_writing(a,job)
    if not ok and message then feedback.show(message) end
    return ok==true
end

local function guard_actor(a)
    local unit,hf=a.id,a.hist_figure_id
    local x,y,z=a.pos.x,a.pos.y,a.pos.z
    return function()
        local current=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
        return current and current.id==unit and current.hist_figure_id==hf
            and current.pos.x==x and current.pos.y==y and current.pos.z==z and current
    end
end

local function writing_icon(kind)
    if not dfhack.screen.inGraphicsMode() then return {ch=240} end
    local x,y=0,3
    if kind=='scroll' then x,y=1,4 end
    local tile=dfhack.screen.findGraphicsTile('ITEM_SCRIBE',x,y)
    return tile and tile>=0 and {tile=tile} or {ch=240}
end

local function note(label,icon)
    return {text=label,read_only=true,icon=icon}
end

local function book_draft(a,id,kind,mark,back,genre,lesson)
    local actor=guard_actor(a)
    local active=actor()
    if not active then return end
    local owner=a.hist_figure_id
    local saved=model.draft(owner,id)
    local prior=mark and df.written_content.find(mark.first)
    if mark and not prior or saved and saved.base~=(prior and prior.id or nil) then
        feedback.show('The selected writing medium has changed.')
        back()
        return
    end
    local previous=prior and model.edition(prior)
    local content=previous and previous.content
    local form=model.genre(saved and saved.genre or content and content.genre or
        prior and model.genre_for(prior.type).id or genre or 'essay')
    if not form then back();return end
    local draft=saved and model.copy(saved) or {
        genre=form.id,base=prior and prior.id,chaptered=prior~=nil or kind=='quire' and form.chaptered==true,
        title=content and content.title,native_name=content and model.copy(content.native_name),
        fields=model.copy(content and content.fields or {}),spec=content and model.copy(content.spec),
        event=content and content.event,source=content and content.source or model.default_source(form.id),
        scholar=content and model.copy(content.scholar),references=content and model.copy(content.references),
        style=content and model.copy(content.style),
        sections={{pages=1}},genre_explicit=prior and form.id,
        source_explicit=content and content.source,layout_explicit=prior and true,
    }
    if saved and not saved.editor then
        for _,section in ipairs(draft.sections) do
            if section.body and section.body:find('%S') then section.body_authored=true end
        end
    end
    draft.fields=draft.fields or {}
    draft.editor='player_manuscript_editor'
    if form.free then draft.journal_style='travel' end
    if draft.lesson then
        draft.chaptered,draft.layout_explicit=false,true
        draft.genre_explicit=draft.genre
    end
    reqscript('internal/resident-contracts/book_draft_screen').open{
        actor=actor,owner=owner,id=id,kind=kind,prior=prior,back=back,draft=draft,
        journal=form.free or false,lesson=lesson,old=prior and books.previous_chapters(active,id) or {},
    }
end

local function native_performance_choice(perform,kind,predicate,index,label)
    local selected
    for i,entry in ipairs(perform.choice) do
        if entry.type==kind and (not predicate or predicate(entry)) then selected=i;break end
    end
    if not selected then
        -- DF owns base_choice entries. choice is the current view of those
        -- same rows, as when the native filter or list is empty.
        local entry=df.performance_menu_choicest:new()
        entry.type,entry.index,entry.iden=kind,index,nil
        entry.print_name,entry.list_name,entry.simple_filter_name=label,label,label:lower()
        perform.base_choice:insert(0,entry)
        perform.choice:insert(0,entry)
    elseif selected>0 then
        local choices=perform.choice
        choices[0],choices[selected]=choices[selected],choices[0]
    end
    perform.scroll_position_choice=0
    dfhack.screen.invalidate()
end

local function vector_index(vector,item)
    for index,entry in ipairs(vector) do
        if entry==item then return index end
    end
end

local function perform_has_focus(screen)
    if dfhack.gui.getCurViewscreen(true)~=screen then return false end
    for _,focus in ipairs(dfhack.gui.getFocusStrings(screen)) do
        if focus=='dungeonmode/Perform' then return true end
    end
    return false
end

local function close_native_writing(actor,screen,back,attempt)
    local active=actor()
    if not active then return end
    local p=df.global.game.main_interface.adventure.perform
    if not p.open then
        dfhack.timeout(1,'frames',back)
        return
    end
    if p.un~=active then return end
    if attempt==8 then
        p.open=false
        dfhack.timeout(1,'frames',back)
        return
    end
    if perform_has_focus(screen) then gui.simulateInput(screen,'LEAVESCREEN') end
    dfhack.timeout(1,'frames',function() close_native_writing(actor,screen,back,attempt+1) end)
end

local function await_writing_mode(actor,screen,mode,ready,failed,attempt)
    dfhack.timeout(1,'frames',function()
        local active=actor()
        if not active then return end
        local p=df.global.game.main_interface.adventure.perform
        if p.open and p.un==active and p.mode==mode and perform_has_focus(screen) then
            ready(p)
        elseif attempt<8 and (not p.open or p.un==active) then
            await_writing_mode(actor,screen,mode,ready,failed,attempt+1)
        else
            failed()
        end
    end)
end

local function activate_first_choice(actor,screen,mode,kind,predicate,ready,failed)
    await_writing_mode(actor,screen,mode,function(p)
        local row=#p.choice>0 and p.choice[0]
        if not row or row.type~=kind or predicate and not predicate(row) then
            failed()
            return
        end
        gui.simulateInput(screen,'OPTION1')
        ready()
    end,failed,1)
end

local function native_menu(a,id,medium,back)
    local actor=guard_actor(a)
    dfhack.timeout(1,'frames',function()
        local active=actor()
        if not active then return end
        local item,reason=books.native_writing_medium(active,id)
        if not item or not dfhack.gui.matchFocusString('dungeonmode/Default') then
            if reason then feedback.show(reason) end
            back()
            return
        end
        local screen=df.global.adventure.dungeon_screen
        gui.simulateInput(screen,'A_PERFORM')
        local kind,mode=df.performance_menu_choice_type,df.performance_menu_mode_type
        local function restore() back(true) end
        local function leave()
            close_native_writing(actor,screen,restore,1)
        end
        local function failed()
            feedback.show('That medium is unavailable for native writing right now.')
            leave()
        end
        local function found_form(perform)
            if perform.write_object~=item or not reqscript('internal/resident-contracts/book_simple').open(
                    active,id,medium,leave) then failed() end
        end
        local function choose_target(perform)
            local index=vector_index(perform.write_target,item)
            if not index then
                index=#perform.write_target
                perform.write_target:insert('#',item)
            end
            local function is_target(entry)
                return entry.index==index and index<#perform.write_target and perform.write_target[index]==item
            end
            native_performance_choice(perform,kind.WRITE_TARGET,is_target,index,dfhack.items.getReadableDescription(item))
            activate_first_choice(actor,screen,mode.WRITE_TARGET,kind.WRITE_TARGET,is_target,function()
                await_writing_mode(actor,screen,mode.WRITE_FORM_OR_WC,found_form,failed,1)
            end,failed)
        end
        await_writing_mode(actor,screen,mode.START,function(perform)
            if not vector_index(perform.total_item_list,item) then perform.total_item_list:insert('#',item) end
            native_performance_choice(perform,kind.WRITE,nil,-1,'Write')
            activate_first_choice(actor,screen,mode.START,kind.WRITE,nil,function()
                await_writing_mode(actor,screen,mode.WRITE_TARGET,choose_target,failed,1)
            end,failed)
        end,failed,1)
    end)
end

local function writing_methods(a,id,kind,back,editor,scroll)
    local function return_to_methods(rebuild)
        if rebuild then
            back(true,function(fresh) writing_methods(a,id,kind,back,fresh,scroll) end)
        else
            writing_methods(a,id,kind,back,editor,scroll)
        end
    end
    local rows={note('Choose a writing method'),
        row('Simple writing',function(position)
            scroll=position
            native_menu(a,id,kind,return_to_methods)
        end),
        row('Detailed manuscript',function() book_draft(a,id,kind,nil,back) end)}
    if not fields(editor,rows,back,scroll) then back() end
end

local function transcription(a,id,as_source,materials,scroll,back)
    local label=as_source and 'Choose a blank medium' or 'Choose a work to copy'
    local actor=guard_actor(a)
    inventory_choice.start(a,materials,label,function(selected,return_to_picker,editor)
        local source,dest=id,selected
        if not as_source then source,dest=dest,source end
        local active=actor()
        if not active then return false end
        local summary,why=books.copy_summary(active,source,dest,true)
        if not summary then
            feedback.show(why)
            return false
        end
        local rows={
            note('Confirm transcription'),
            note(('Title: %s'):format(summary.title)),
            note(('Author: %s'):format(summary.authors~='' and summary.authors or 'Unknown author')),
            note(('Writing medium: %s'):format(summary.medium),writing_icon(summary.kind)),
            note(summary.kind=='scroll' and 'Length: one scroll' or ('Pages to write: %d'):format(summary.pages)),
            note(('Writing time: %d ticks'):format(summary.duration)),
            row('Begin transcription',function()
                local current=actor()
                if not current then return end
                local details,reason=books.copy_summary(current,source,dest,true)
                if not details then
                    feedback.show(reason)
                    return_to_picker()
                    return
                end
                if not schedule(current,{action='copy',medium=dest,source=source,duration=details.duration}) then
                    return_to_picker()
                end
            end),
        }
        return fields(editor,rows,return_to_picker)
    end,scroll,back)
end

function inventory_actions(a,id)
    local item,kind,mark=books.writable(a,id)
    local owner=a.hist_figure_id
    local rows={}
    local task=books.writing_task(a)
    local function add(label,call,keep_inventory,editor_menu)
        rows[#rows+1]={label=label,call=call,keep_inventory=keep_inventory,editor_menu=editor_menu}
    end
    if not item then
        local materials=not task and books.copy_materials(a,id,true,true) or {}
        if #materials>0 then
            add('Copy this written work',function(back,scroll) transcription(a,id,true,materials,scroll,back) end,true)
        end
        return rows
    end
    local function add_editor(label,call)
        add(label,call,false,true)
    end
    local guard=guard_actor(a)
    if task then
        if task.medium==id then
            add(('Resume writing (%d of %d ticks)'):format(task.elapsed,task.duration),function(back)
                if not schedule(a) then back() end
            end)
        end
        if task.medium==id or not books.writable(a,task.medium) then
            add('Cancel writing task',function(back)
                dialogs.showYesNoPrompt('Cancel writing task','Stop the current writing task?',COLOR_YELLOW,function()
                    if guard() then books.cancel_writing(a);back() end
                end,back)
            end,true)
        end
    else
        local draft=model.draft(owner,id)
        if draft then
            local lesson
            if draft.lesson then
                for _,entry in ipairs(books.notebook_options(a)) do if entry.id==draft.lesson then lesson=entry;break end end
            end
            local form=model.genre(draft.genre)
            local prior=mark and df.written_content.find(mark.first)
            if (not draft.lesson or lesson) and form and type(draft.sections)=='table'
                    and #draft.sections>0 and (not mark or prior) and draft.base==(prior and prior.id) then
                local label=mark and 'Edit draft (continuation)' or draft.genre=='free_journal'
                    and ('Edit travel journal draft (%d chapters)'):format(#draft.sections)
                    or ('Edit draft (%s, %d chapters)'):format(form.name,#draft.sections)
                add(label,function(back) book_draft(a,id,kind,mark,back,nil,lesson) end)
            else
                add('Discard manuscript draft',function(back)
                    dialogs.showYesNoPrompt('Discard manuscript draft','Discard your unpublished changes?',COLOR_YELLOW,function()
                        if guard() then model.save_draft(owner,id,nil);back() end
                    end,back)
                end,true)
            end
        elseif mark then
            add('Continue with a new chapter',function(back)
                book_draft(a,id,kind,mark,back)
            end)
        else
            add_editor('Start writing',function(back,_,editor)
                writing_methods(a,id,kind,back,editor)
            end)
            local materials=books.copy_materials(a,id,false,true)
            if #materials>0 then
                add('Copy a work',function(back,scroll) transcription(a,id,false,materials,scroll,back) end,true)
            end
            add('Travel journal',function(back)
                book_draft(a,id,kind,nil,back,'free_journal')
            end)
        end
        if mark then
            local media=books.copy_materials(a,id,true,true)
            if #media>0 then
                add('Copy this written work',function(back,scroll) transcription(a,id,true,media,scroll,back) end,true)
            end
        end
    end
    return rows
end
