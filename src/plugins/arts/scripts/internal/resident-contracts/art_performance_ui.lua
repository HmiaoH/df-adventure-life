-- Native performance conditions and the player-facing composition overlay.
--@ module=true
local overlay=require('plugins.overlay')
local widgets=require('gui.widgets')
local lists=reqscript('internal/resident-contracts/translated_list')
local sites=reqscript('internal/resident-contracts/world_sites')
local instrument_recipes=reqscript('internal/resident-contracts/instrument_recipes')
local components=reqscript('internal/resident-contracts/components')
local learning=components.enabled('interaction') and reqscript('internal/resident-contracts/performance_learning')

local function utf(value)
    return utf8.len(value) and value or dfhack.df2utf(value)
end

local T,M=df.performance_menu_choice_type,df.performance_menu_mode_type
local menu_forms={[T.MUSIC_FORM]='musical_form',[T.POETRY_FORM]='poetic_form',[T.DANCE_FORM]='dance_form'}
local pieces={[T.MUSIC_COMPOSITION]='musical_form',[T.POETRY_COMPOSITION]='poetic_form',[T.DANCE_COMPOSITION]='dance_form'}
local modes={[M.START]=true,[M.MUSIC_FORMS_PIECES]=true,[M.MUSIC_ROLES]=true,
    [M.POETRY_FORMS_PIECES]=true,[M.DANCE_FORMS_PIECES]=true,[M.STORY_EVENTS]=true}

local function selected_form(menu)
    if menu.mode==M.MUSIC_ROLES then return menu.relevant_choice,menu.relevant_id end
    local choice=menu.color_box_choice
    if choice then
        for _,current in ipairs(menu.choice) do
            if current==choice then return current.type,current.id,current.print_name end
        end
        choice=nil
    end
    if not choice and menu.scroll_position_choice>=0 and menu.scroll_position_choice<#menu.choice then
        choice=menu.choice[menu.scroll_position_choice]
    end
    if choice then return choice.type,choice.id,choice.print_name end
end

local function obstructed(pos,flags,occupancy)
    local B=df.tile_building_occ
    if occupancy.building==B.Impassable or occupancy.building==B.Well or
            occupancy.building==B.Obstacle or occupancy.vehicle or
            flags.flow_size>=4 or flags.flow_size>0 and flags.liquid_type then return true end
    if occupancy.building==B.Dynamic then
        local door=dfhack.buildings.findAtTile(pos)
        if door and door:getType()==df.building_type.Door and door.door_flags.closed then return true end
    end
    if occupancy.building==B.Floored then return false end
    local tile=dfhack.maps.getTileType(pos)
    return tile and not df.tiletype_shape.attrs[df.tiletype.attrs[tile].shape].walkable
end

local function nearby_tiles(pos,lines)
    local visible,blocked,occupied=0,0,0
    for dx=-1,1 do
        for dy=-1,1 do
            if dx~=0 or dy~=0 then
                local p={x=pos.x+dx,y=pos.y+dy,z=pos.z}
                local flags,occ=dfhack.maps.getTileFlags(p)
                if flags and occ and not flags.hidden then
                    visible=visible+1
                    if obstructed(p,flags,occ) then blocked=blocked+1 end
                    if occ.unit or occ.unit_grounded then occupied=occupied+1 end
                end
            end
        end
    end
    if blocked>0 then lines[#lines+1]=('Blocked nearby tiles: %d of %d'):format(blocked,visible) end
    if occupied>0 then lines[#lines+1]=('Occupied nearby tiles: %d of %d'):format(occupied,visible) end
    if visible<8 then lines[#lines+1]='Nearby tiles partly out of view.' end
end

local function venue(adv,lines)
    local site=sites.local_site(adv)
    local location
    for _,zone in ipairs(dfhack.buildings.findCivzonesAt(adv.pos) or {}) do
        if site and zone.site_id==site.id and zone.location_id>=0 then
            for _,building in ipairs(site.buildings) do
                if building.id==zone.location_id then location=building;break end
            end
        end
        if location then break end
    end
    if location then
        local name=dfhack.translation.translateName(location.name,true)
        if name~='' then lines[#lines+1]=('Location: %s'):format(utf(name)) end
    elseif site then
        lines[#lines+1]=('Site: %s'):format(utf(dfhack.translation.translateName(site.name,true)))
    end
    local flags=dfhack.maps.getTileFlags(adv.pos)
    if flags and not flags.hidden then
        lines[#lines+1]=flags.outside and 'Outdoors' or 'Indoors or underground'
        if flags.flow_size>0 then lines[#lines+1]='Liquid on the performance tile.' end
    end
    local bld=dfhack.buildings.findAtTile(adv.pos)
    local kind=bld and bld:getType()
    if kind==df.building_type.Workshop or kind==df.building_type.Furnace then
        lines[#lines+1]='Standing in a workshop.'
    end
    nearby_tiles(adv.pos,lines)
end

local function voice_name(voice,instrument)
    if voice.instrument_subtype>=0 then
        return instrument and utf(instrument.name) or 'Instrument'
    end
    local flags=voice.substitutions
    if flags.chanter then return 'Chanting' end
    if flags.speaker then return 'Spoken voice' end
    return flags.singer and 'Singing' or 'Voice'
end

local function instrument_access(adv,menu)
    local access={carried={},uncertain={},on_floor={}}
    for _,entry in ipairs(adv.inventory) do
        local item=entry.item
        if item and item:getType()==df.item_type.INSTRUMENT and not item.flags.removed then
            local id,mode=item:getSubtype(),entry.mode
            if (mode==df.inv_item_role_type.Weapon or mode==df.inv_item_role_type.Hauled) and
                    not item.flags.in_job and not item.flags.forbid then
                access.carried[id]=true
            else
                access.uncertain[id]=true
            end
        end
    end
    for _,item in ipairs(menu.total_item_list) do
        if item:getType()==df.item_type.INSTRUMENT and item.flags.on_ground and not item.flags.removed then
            access.on_floor[item:getSubtype()]=true
        end
    end
    return access
end

local function predicted_role(voice,instrument,access)
    if voice.instrument_subtype<0 then
        local flags=voice.substitutions
        if flags.chanter then return 'Preview: chant.' end
        if flags.speaker then return 'Preview: speak.' end
        if flags.singer then return 'Preview: sing.' end
        return 'Confirm the vocal method in DF.'
    end
    if not instrument then return 'Confirm this voice in DF.' end
    local id=voice.instrument_subtype
    if instrument.flags.PLACED_AS_BUILDING then
        return 'Preview: imitate without it.','Check fixed instrument in DF.'
    end
    -- Portables in direct inventory can be played. DF can list items on
    -- this tile without offering to play them, and skips packed instruments.
    if access.carried[id] then return 'Preview: play instrument.' end
    if access.uncertain[id] then return 'Carried. Play unconfirmed.' end
    return 'Preview: imitate without it.',access.on_floor[id] and 'Pick up the instrument to play.'
end

function preview(adv,menu)
    if not adv or not menu.open or not modes[menu.mode] then return {} end
    local lines,instruments={},{}
    venue(adv,lines)
    local kind,id,caption=selected_form(menu)
    local class=menu_forms[kind] or pieces[kind]
    local piece=pieces[kind] and df.written_content.find(id)
    if piece then
        local subject=reqscript('internal/resident-contracts/work_subjects').title(piece)
        if subject then lines[#lines+1]=('Subject: %s'):format(subject) end
    end
    local form_id=piece and piece.poetic_form or id
    local form=class and form_id>=0 and df[class].find(form_id)
    if form then
        local name=caption or dfhack.translation.translateName(form.name,true)
        if name~='' then lines[#lines+1]=utf(name) end
    end
    local music=class=='musical_form' and form
    if menu.mode==M.DANCE_FORMS_PIECES then
        lines[#lines+1]='The game checks room to dance.'
        if form then
            local score=form.music_written_content_id>=0 and df.written_content.find(form.music_written_content_id)
            local music_id=score and score.poetic_form or form.musical_form_id
            music=music_id>=0 and df.musical_form.find(music_id)
            if music then
                local title=score and score.title or dfhack.translation.translateName(music.name,true)
                if title~='' then lines[#lines+1]=('Accompaniment: %s'):format(utf(title)) end
            end
        end
    end
    if music then
        local access=menu.mode~=M.MUSIC_ROLES and instrument_access(adv,menu)
        local roles={}
        if menu.mode==M.MUSIC_ROLES then
            for _,choice in ipairs(menu.choice) do
                if choice.type==T.MUSIC_ROLE then
                    local options=roles[choice.id] or {}
                    options[#options+1]=utf(choice.print_name)
                    roles[choice.id]=options
                end
            end
        else
            lines[#lines+1]='Game confirms roles and space.'
        end
        for i,voice in ipairs(music.instruments) do
            local instrument=voice.instrument_subtype>=0 and
                dfhack.items.getSubtypeDef(df.item_type.INSTRUMENT,voice.instrument_subtype)
            local name=voice_name(voice,instrument)
            if instrument then
                lines[#lines+1]=('[Recipe] %s'):format(name)
                instruments[#lines]=voice.instrument_subtype
                lines[#lines+1]=('Performers: %d to %d'):format(voice.minimum_required,voice.maximum_permitted)
            else
                lines[#lines+1]=('%s, performers %d to %d'):format(name,voice.minimum_required,voice.maximum_permitted)
            end
            if menu.mode~=M.MUSIC_ROLES then
                local method,hint=predicted_role(voice,instrument,access)
                lines[#lines+1]=method
                if hint then lines[#lines+1]=hint end
            elseif roles[i] then
                for _,choice in ipairs(roles[i]) do lines[#lines+1]=('Choose: %s'):format(choice) end
            else
                lines[#lines+1]='No role shown for this voice.'
            end
        end
    elseif menu.mode==M.START then
        lines[#lines+1]='Choose a performance for details.'
    end
    if piece and form then
        local family=class:gsub('_form$','')
        local model=reqscript('internal/resident-contracts/'..(family=='musical' and 'music_score' or 'verse_dance'))
        for _,line in ipairs(model.describe(family,form)) do lines[#lines+1]=line end
    end
    return lines,instruments
end

local RecipeList=defclass(nil,widgets.List)
RecipeList.ATTRS{row_height=2}
function RecipeList:init()
    self.lines={}
end

function RecipeList:postComputeFrame(body)
    for i=#self.lines+1,body.height//self.row_height do
        local line=widgets.WrappedLabel{view_id='rc_text',frame={l=1,r=2,t=(i-1)*self.row_height,h=self.row_height},
            auto_height=false}
        self:addviews{line}
        self.lines[i]=line
    end
end

function RecipeList:onRenderBody(dc)
    for i,line in ipairs(self.lines) do
        local row=self.choices[self.page_top+i-1]
        line.visible=i<=self.page_size and row~=nil
        if line.visible then
            local indent=math.min(row.indent,math.max(0,self.frame_body.width-10))
            if line.text_to_wrap~=row.text or line.indent~=indent then
                line.text_to_wrap,line.indent=row.text,indent
                line:updateLayout()
            end
        end
    end
end

Perform=defclass(Perform,overlay.OverlayWidget)
Perform.ATTRS{desc='Read native performance conditions and available roles',default_enabled=true,
    viewscreens={'dungeonmode/Perform'},frame={l=1,t=11,w=42,h=17}}

function Perform:preUpdateLayout(parent)
    if self.composing then
        self.frame={l=0,r=0,t=0,b=0}
        return
    end
    local side=(parent.width-96)//2-2
    if side>=22 then
        local top=math.min(10,math.max(0,parent.height-6))
        self.frame={l=1,t=top,w=math.min(42,side),h=math.min(self.recipe_open and 33 or 19,parent.height-top)}
    else
        self.frame={l=1,t=0,w=math.min(45,parent.width-2),h=math.min(self.recipe_open and 25 or 6,parent.height)}
    end
end

function Perform:init()
    self:addviews{widgets.Window{frame_title='Performance conditions',view_id='conditions',
        frame={l=0,t=0,r=0,b=0},draggable=false,subviews={
            lists.List{view_id='facts',frame={l=0,t=0,r=0,b=0}},
            RecipeList{view_id='recipe',frame={l=0,t=0,r=0,b=2},visible=false},
            widgets.WrappedLabel{view_id='rc_text',frame={l=1,b=0,w=14,h=1},visible=false,
                text_to_wrap='Back',text_pen=COLOR_LIGHTCYAN,
                on_click=function() self:showRecipe() end},
        }}}
    local labels={}
    for i=1,20 do
        labels[i]=widgets.Panel{view_id='composition_row_'..i,frame={l=0,t=0,w=1,h=1},visible=false,subviews={
            widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,t=0,h=1},auto_height=false},
        }}
    end
    self:addviews{widgets.Window{view_id='composition_labels',frame_title='Performance composition',
        frame_style=false,frame_background=false,frame_inset=0,draggable=false,
        frame={l=0,r=0,t=0,b=0},visible=false,subviews=labels}}
end

function Perform:showRecipe(instrument)
    local views=self.subviews.conditions.subviews
    self.recipe_open=instrument~=nil
    views.facts.visible=not self.recipe_open
    views.recipe.visible=self.recipe_open
    views.rc_text.visible=self.recipe_open
    self:updateLayout()
    if instrument then
        local rows=instrument_recipes.describe(instrument)
        for _,row in ipairs(rows) do row.text=dfhack.utf2df(row.text) end
        views.recipe:setChoices(rows,1)
    end
end

function Perform:onRenderBody()
    local adv=dfhack.world.getAdventurer()
    local menu=df.global.game.main_interface.adventure.perform
    local composition=reqscript('internal/resident-contracts/composition')
    composition.ensure(adv,menu)
    local panel=self.subviews.conditions
    local page=composition.native_page(menu)
    local composing=page~=nil
    local captions=self.subviews.composition_labels
    captions.visible=composing
    if self.composing~=composing then self.composing=composing;self:updateLayout() end
    if page then
        panel.visible=false
        self.last=nil
        local rows=composition.native_rows(menu,page)
        for i=1,20 do
            local line=captions.subviews['composition_row_'..i]
            local row=rows[i]
            line.visible=row~=nil
            if row then
                local label=line.subviews.rc_text
                if line.frame.l~=row.x or line.frame.t~=row.y or line.frame.w~=row.w or label.text_to_wrap~=row.text then
                    line.frame={l=row.x,t=row.y,w=row.w,h=1}
                    label.text_to_wrap=row.text
                    label.text_pen=row.read_only and COLOR_GREY or COLOR_WHITE
                    line:updateLayout(captions.frame_body)
                end
            end
        end
        return
    end
    panel.visible=adv and menu.open and modes[menu.mode] or false
    if not panel.visible then
        self.last=nil
        if self.recipe_open then self:showRecipe() end
        return
    end
    local kind,id=selected_form(menu)
    local key=table.concat({adv.id,adv.pos.x,adv.pos.y,adv.pos.z,df.global.world.frame_counter,
        menu.mode,kind or -1,id or -1,#menu.choice,#menu.total_item_list,#adv.inventory},'/')
    if self.last==key then return end
    self.last=key
    local rows={}
    local lines,instruments=preview(adv,menu)
    local class=menu_forms[kind] or pieces[kind]
    if learning and class and id and id>=0 then
        local work=pieces[kind] and df.written_content.find(id)
        local book=reqscript('resident-contracts').get_book(adv)
        if book then
            for _,line in ipairs(learning.preview(book,adv,class:gsub('_form$',''),work and work.poetic_form or id)) do
                lines[#lines+1]=line
            end
        end
    end
    for i,line in ipairs(lines) do rows[i]={text=dfhack.utf2df(line),instrument=instruments[i]} end
    panel.subviews.facts:setChoices(rows)
end

function Perform:onInput(keys)
    local panel=self.subviews.conditions
    local menu=df.global.game.main_interface.adventure.perform
    if reqscript('internal/resident-contracts/composition').input(dfhack.world.getAdventurer(),menu,keys) then return true end
    if not panel.visible or not menu.open or not modes[menu.mode] then return false end
    if self.recipe_open then
        if keys.LEAVESCREEN or keys._MOUSE_R then
            self:showRecipe()
        else
            panel:inputToSubviews(keys)
        end
        return true
    end
    local list=panel.subviews.facts
    if keys._MOUSE_L then
        local index=list:getIdxUnderMouse()
        local instrument=index and list.choices[index].instrument
        if instrument then
            self:showRecipe(instrument)
            return true
        end
        if list.scrollbar:getMousePos() then return list:onInput(keys) end
    elseif list:getMousePos() and (keys.STANDARDSCROLL_UP or keys.STANDARDSCROLL_DOWN
            or keys.STANDARDSCROLL_PAGEUP or keys.STANDARDSCROLL_PAGEDOWN
            or keys.CONTEXT_SCROLL_UP or keys.CONTEXT_SCROLL_DOWN
            or keys.CONTEXT_SCROLL_PAGEUP or keys.CONTEXT_SCROLL_PAGEDOWN) then
        return list:onInput(keys)
    end
    return false
end
