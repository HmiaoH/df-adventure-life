-- The native image creator writes to an adventure reaction's art specification.
--@ module=true
local utils=require('utils')
local gui=require('gui')
local overlay=require('plugins.overlay')
local feedback=reqscript('internal/resident-contracts/feedback')
local arts=reqscript('internal/resident-contracts/components').enabled('arts')
local session

local function interface()
    local game=df.global.game
    return game and game.main_interface
end

local function image_at(id,subid)
    local chunk=id>=0 and df.art_image_chunk.find(id)
    if chunk and subid>=0 and subid<#chunk.images then return chunk.images[subid].art_image end
end

local function result(s)
    local target=s.target
    local spec={type=target.art_specifier,id=target.art_spec_id1,subid=target.art_spec_id2}
    local name=target.name
    if name=='' and spec.type==df.job_art_specifier_type.ArtImage then
        local image=image_at(spec.id,spec.subid)
        if image and image.name.has_name then name=dfhack.translation.translateName(image.name,true) end
        if image and name=='' and image.elements[0] then
            name=utils.call_with_string(image.elements[0],'getName',false,true,false)
        end
    end
    if name~='' then spec.name=dfhack.df2utf(name) end
    return spec
end

local function remember_design(actor,spec)
    if spec.type~=df.job_art_specifier_type.ArtImage or not image_at(spec.id,spec.subid) then return end
    local figure=df.historical_figure.find(actor.hist_figure_id)
    local info=figure and figure.info
    if not info then return end
    if not info.masterpieces then info.masterpieces=df.artistic_profilest:new() end
    local profile=info.masterpieces
    for i,id in ipairs(profile.personal_art_image_chunk) do
        if id==spec.id and profile.personal_art_image_chunk_member[i]==spec.subid then return end
    end
    -- The game's Existing image list follows the adventurer's own saved designs.
    profile.personal_art_image_chunk:insert('#',spec.id)
    profile.personal_art_image_chunk_member:insert('#',spec.subid)
end

local function clear_owned(vec)
    for i=#vec-1,0,-1 do
        local entry=vec[i]
        vec:erase(i)
        if entry then entry:delete() end
    end
end

local function clear_lists(view)
    -- These are borrowed world pointers. DF can keep the editor object alive
    -- across an adventure save/reload, so repopulate the lists with live data.
    for _,key in ipairs{'hf','st','ent','hist_event','art_image','new_image_hf','new_image_artifact'} do
        view[key]:resize(0)
    end
    for _,key in ipairs{'st_master','ent_master','plant_master','tree_master','shape_master',
            'item_master','artifact_master','hf_master','property_master'} do
        clear_owned(view[key])
    end
end

local function clear_preview(view)
    local image=view.new_image
    clear_owned(image.elements)
    clear_owned(image.properties)
    local name=df.language_name:new()
    image.name:assign(name)
    name:delete()
    image.event,image.id,image.subid=-1,-1,-1
end

function reset()
    local s=session
    if not s then return end
    session=nil
    local ui=interface()
    local view=ui and ui.image_creator
    if view and view.ics.adv_art_specifier==s.target then
        local naming=ui.name_creator
        if naming.name==view.new_image.name then
            naming.open=false
            naming.name=nil
        end
        view.open=false
        view.ics.adv_art_specifier,view.ics.exit_flag,view.ics.hf=nil,nil,nil
        clear_lists(view)
        clear_preview(view)
    end
    s.target:delete()
    s.exit:delete()
end

local function observe(s)
    if session~=s then return end
    local actor=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
    local ui=interface()
    local view=ui and ui.image_creator
    if not actor or actor.id~=s.actor or not view or view.ics.adv_art_specifier~=s.target then
        return reset()
    end
    if view.open then
        dfhack.timeout(1,'frames',function() observe(s) end)
        return
    end
    local confirmed=not s.exit.did_not_specify
    local spec=confirmed and result(s)
    if spec and view.current_option==df.image_creator_option_type.NEW_IMAGE then remember_design(actor,spec) end
    reset()
    if confirmed then s.confirm(spec)
    elseif s.cancel then s.cancel() end
end

function open_native(actor,header,on_confirm,on_cancel,owner)
    if not actor or not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return false end
    local ui=interface()
    local view=ui and ui.image_creator
    local figure=df.historical_figure.find(actor.hist_figure_id)
    if session or not view or view.open or ui.name_creator.open or not figure then
        feedback.show('The image editor is unavailable right now.')
        return false
    end
    local target,exit=df.adv_art_specifierst:new(),df.ics_exit_flag:new()
    target.art_specifier,target.art_spec_id1,target.art_spec_id2=df.job_art_specifier_type.None,-1,-1
    local s={actor=actor.id,target=target,exit=exit,confirm=on_confirm,cancel=on_cancel,owner=owner}
    session=s
    view.ics.jb,view.ics.wq,view.ics.location_detail,view.ics.image_ent,view.ics.art_image=nil,nil,nil,nil,nil
    view.ics.adv_art_specifier,view.ics.exit_flag,view.ics.hf=target,exit,figure
    view.ics.flag.whole=0
    view.context=df.image_creator_context_type.ADVENTURER_CREATION
    view.header=header
    view.current_option=df.image_creator_option_type.NONE
    view.scrolling_list,view.scroll_position_list,view.doing_filter,view.filter=false,0,false,''
    view.entering_number,view.number_str=false,'1'
    view.back_out_warn,view.image_back_out_warn,view.must_do_image_back_out_warn=false,false,false
    view.scroll_position_art_box,view.scrolling_art_box=0,false
    view.last_art_box_width,view.last_selected_box_width,view.last_selected_index=-1,-1,-1
    clear_lists(view)
    clear_preview(view)
    view.open=true
    dfhack.timeout(1,'frames',function() observe(s) end)
    return true
end

function active(owner)
    return session and session.owner==owner
end

function cancel(owner)
    if active(owner) then reset() end
end

function open(actor,header,on_confirm,on_cancel)
    if not actor or not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return false end
    if not arts then return open_native(actor,header,on_confirm,on_cancel) end
    local book=reqscript('resident-contracts').get_book(actor)
    local studied=book and reqscript('internal/resident-contracts/engraving_study').subjects(book) or {}
    if #studied==0 then return open_native(actor,header,on_confirm,on_cancel) end
    local picker=reqscript('internal/resident-contracts/map_menu')
    local function original()
        if not open_native(actor,header,on_confirm,on_cancel) and on_cancel then on_cancel() end
    end
    local function select_source()
        local rows={}
        for _,spec in ipairs(studied) do
            rows[#rows+1]={text=dfhack.utf2df(spec.name),run=function()
                if image_at(spec.id,spec.subid) then on_confirm(spec)
                elseif on_cancel then on_cancel() end
            end}
        end
        picker.open_choices(actor,rows,on_cancel or function()end)
    end
    return picker.open_choices(actor,{{text=header,run=original},
        {text='Use an engraving I studied',run=select_source}},on_cancel or function()end)
end

Editor=defclass(Editor,overlay.OverlayWidget)
Editor.ATTRS{desc='Use Escape to go back in the adventure image editor',default_enabled=true,
    viewscreens={'dungeonmode/ImageCreator'},frame={w=0,h=0}}

function Editor:onInput(keys)
    if not session or not keys.LEAVESCREEN then return false end
    local ui=interface()
    if ui.name_creator.open or not ui.image_creator.open or ui.image_creator.ics.adv_art_specifier~=session.target then
        return false
    end
    -- The native adventure handler backs out of the editor on right-click.
    gui.simulateInput(dfhack.gui.getCurViewscreen(true),'_MOUSE_R')
    return true
end
