-- Borrow the Adventure name creator with an isolated target.
--@ module=true
local overlay=require('plugins.overlay')
local native_rows=reqscript('internal/resident-contracts/native_conversation')
local session

local function interface()
    return df.global.game.main_interface.name_creator
end

local function invalidate()
    df.global.gps.force_full_display_count=math.max(1,df.global.gps.force_full_display_count)
    dfhack.screen.invalidate()
end

local function clean(s)
    session=nil
    local view=interface()
    if not view.open or view.name==s.target then
        view.open=false
        view.name=nil
        view.namer=nil
        view.context=df.name_creator_context_type.NONE
        view.entering_first_name,view.entering_cull_str=false,false
    end
    s.target:delete()
    invalidate()
end

function reset()
    if session then clean(session) end
end

local function complete(s,accepted)
    local target=s.target
    local chosen
    if accepted then
        chosen={native=dfhack.df2utf(dfhack.translation.translateName(target)),
            translated=dfhack.df2utf(dfhack.translation.translateName(target,true)),
            first_name=dfhack.df2utf(target.first_name),nickname=dfhack.df2utf(target.nickname),
            language=target.language,words={},parts={}}
        for i=0,#target.words-1 do
            chosen.words[i+1],chosen.parts[i+1]=target.words[i],target.parts_of_speech[i]
        end
        if chosen.native=='' and chosen.translated=='' then chosen=nil end
    end
    clean(s)
    if chosen then s.confirm(chosen)
    elseif s.cancel then s.cancel() end
end

local function observe(s)
    if session~=s then return end
    local actor=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
    if not actor or actor.id~=s.actor then clean(s);return end
    local view=interface()
    if not view.open then complete(s,not s.cancel_on_close);return end
    if view.name~=s.target then complete(s,false);return end
    -- An Escape handled within the filter or text field can leave the native
    -- editor open. It must not cancel a later, separate Done action.
    s.cancel_on_close=nil
    dfhack.timeout(1,'frames',function() observe(s) end)
end

function open(actor,previous,on_confirm,on_cancel)
    if not actor or session or not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return false end
    local ui=df.global.game.main_interface
    local view=ui.name_creator
    local raw=df.global.world.raws.language
    if view.open or ui.image_creator.open or #raw.translations==0 then return false end
    local target=df.language_name:new()
    target.type=df.language_name_type.ArtImage
    local civ=df.historical_entity.find(actor.civ_id)
    local language=previous and previous.language or civ and civ.name.language or actor.name.language
    target.language=math.max(0,math.min(language or 0,#raw.translations-1))
    if previous then
        target.first_name,target.nickname=dfhack.utf2df(previous.first_name or ''),dfhack.utf2df(previous.nickname or '')
    end
    for i=0,#target.words-1 do
        target.words[i]=previous and previous.words and previous.words[i+1] or -1
        target.parts_of_speech[i]=previous and previous.parts and previous.parts[i+1] or df.part_of_speech.Noun
    end
    target.has_name=true
    local s={actor=actor.id,target=target,confirm=on_confirm,cancel=on_cancel}
    session=s
    -- Image names use the native word editor without naming an inventory
    -- item, entity or companion. The target belongs only to this session.
    view.context=df.name_creator_context_type.IMAGE_CREATOR_NAME
    view.name,view.namer,view.name_type=target,civ,target.type
    view.cur_name_place,view.cur_word_place=df.language_name_component.NONE,df.language_word_table_index.NONE
    view.word_sel:assign(raw.word_table[0][df.language_name_category.ArtImage])
    view.word_index:resize(0)
    view.word_index_asp:resize(0)
    view.scroll_position_word,view.scrolling_word=0,false
    view.entering_first_name,view.entering_cull_str,view.cull_str=false,false,''
    view.open=true
    invalidate()
    dfhack.timeout(1,'frames',function() observe(s) end)
    return true
end

Guard=defclass(Guard,overlay.OverlayWidget)
Guard.ATTRS{desc='Cancel naming a manuscript or performance without changing the draft',
    default_enabled=true,viewscreens={'dungeonmode/NameCreator'},frame={w=0,h=0}}

local function clicked_cancel(keys)
    if not keys._MOUSE_L then return false end
    local x,y=dfhack.screen.getMousePos()
    local w,h=dfhack.screen.getWindowSize()
    if not x or not y or x<0 or y<0 or x>=w or y>=h then return false end
    local line=native_rows.row_text(y,w)
    for _,label in ipairs{'Cancel','取消'} do
        local first,last=line:find(label,1,true)
        if first and x>=first-2 and x<=last+1 then return true end
    end
    return false
end

function Guard:onInput(keys)
    local s=session
    if not s then return false end
    local view=interface()
    if not view.open or view.name~=s.target then return false end
    if not clicked_cancel(keys) then
        if not keys.LEAVESCREEN and not keys._MOUSE_R then return false end
        if view.entering_first_name or view.entering_cull_str then
            -- Let DF back out of the input field. If DF closes the entire
            -- panel, treat that native close as a cancellation as well.
            s.cancel_on_close=true
            return false
        end
    end
    complete(s,false)
    return true
end
