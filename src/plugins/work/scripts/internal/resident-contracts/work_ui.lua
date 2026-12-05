--@ module=true
local gui = require('gui')
local widgets = require('gui.widgets')
local feedback = reqscript('internal/resident-contracts/feedback')
local overlay = require('plugins.overlay')
local jobs = reqscript('internal/resident-contracts/fort_jobs')
local cursor = reqscript('internal/resident-contracts/build_cursor')
local palette = reqscript('internal/resident-contracts/build_palette')
local native_construction = reqscript('internal/resident-contracts/native_construction')
local native_materials = reqscript('internal/resident-contracts/native_build_materials')
local construction_layout = reqscript('internal/resident-contracts/construction_layout')

local tools={
    dig={label='Dig',hint='Choose an adjacent wall. Equip a mining pick.'},
    fish={hint='Point toward the water, then click or press Enter to fish.'},
}
local function main() return reqscript('resident-contracts') end
local function ink(s) return utf8.len(s) and dfhack.utf2df(s) or s end
local function actor()
    if dfhack.isMapLoaded() and dfhack.world.isAdventureMode() then return dfhack.world.getAdventurer() end
end
local function open_job(job)
    return job and (job.state=='active' or job.state=='blocked')
end

-- WrappedLabel names match the optional DFCN extension's prose field.
local function prose(id, frame, text, click, color)
    return widgets.Panel{view_id=id,frame=frame,subviews={widgets.WrappedLabel{
        view_id='rc_text',frame={l=0,r=0,t=0,b=0},auto_height=false,
        text_to_wrap=text or '',on_click=click,text_pen=color or COLOR_WHITE}}}
end
local function set_text(panel, text)
    local label=panel.subviews.rc_text
    text=ink(text or '')
    if text~=label.text_to_wrap then
        label.text_to_wrap=text
        if label.frame_parent_rect then label:updateLayout() end
    end
end
local function worksite(choice, adv)
    local p=choice.pos
    if not p then return '' end
    local dx,dy,dz=p.x-adv.pos.x,p.y-adv.pos.y,p.z-adv.pos.z
    if dx==0 and dy==0 and dz==0 then return 'At your feet' end
    local ns=dy<0 and 'north' or dy>0 and 'south' or ''
    local ew=dx<0 and 'west' or dx>0 and 'east' or ''
    local dir=ns..ew
    if dz==0 then return dir end
    return (dir~='' and dir..' ' or '')..(dz>0 and 'above' or 'below')
end
local function marked_site(job)
    if not job or job.state~='blocked' or job.anchor or not job.target then return end
    local m=df.global.world.map
    local w,h=job.w or 1,job.h or 1
    return {width=w,height=h,pos={x=job.target.x-m.region_x*48+w//2,
        y=job.target.y-m.region_y*48+h//2,z=job.target.z-m.region_z}}
end

local build_tiles={}
local generation=0
local Desk=defclass(nil,gui.Screen)
Desk.ATTRS{focus_path='resident-contracts/work',category=DEFAULT_NIL,owner=DEFAULT_NIL}
function Desk:init()
    self.groups,self.build_pages,self.display_pages={},{},{}
    local button=function(id,frame,fn)
        return prose(id,frame,'',fn,COLOR_LIGHTCYAN)
    end
    self:addviews{construction_layout.Menu{view_id='construction_menu',frame_title='Adventure work',
        frame_style=false,visible=false,frame={l=0,r=0,t=0,b=0},
        on_pick=function(item,depth) self:pick_blueprint(item,depth) end},
        widgets.Window{view_id='pane',frame_title='Adventure work',
        frame={w=62,h=18,b=5},frame_inset=0,draggable=false,subviews={
            prose('heading',{l=1,t=0,r=0,h=1},'',nil,COLOR_YELLOW),
            prose('instructions',{l=1,t=1,r=1,h=3}),
            palette.Grid{view_id='grid',visible=false,frame={l=1,r=1,t=4,h=9},
                on_pick=function(item) self:pick_blueprint(item) end,
                on_focus=function(item) self:focus_blueprint(item) end},
            prose('detail',{l=1,r=0,b=2,h=2}),
            button('primary',{l=1,w=23,b=0,h=1},function() self:primary() end),
            button('secondary',{l=25,w=19,b=0,h=1},function() self:secondary() end),
            button('back',{r=0,w=12,b=0,h=1},function() self:back() end),
        }}}
end
function Desk:context()
    local adv=actor()
    if not adv or adv.hist_figure_id~=self.owner then self:dismiss();return end
    return adv,main().get_book(adv)
end
function Desk:resize_pane()
    local pane,grid=self.subviews.pane,self.subviews.grid
    local wide,high=dfhack.screen.getWindowSize()
    pane.frame.w=math.min(self.mode=='catalog' and 78 or 62,wide)
    pane.frame.b=4
    pane.frame.h=math.min(10,high-4)
    if self.mode~='catalog' then return end
    local max_cols=self.category=='build' and #self.groups==0 and 3 or 4
    local cols=math.min(max_cols,math.max(1,(pane.frame.w-4)//16))
    local rows=math.min(3,math.max(1,(high-14)//3),math.max(1,math.ceil(self.row_count/cols)))
    local limit=cols*rows
    pane.frame.h=10+3*rows
    grid.frame.h=3*rows
    grid.columns=cols
    if grid.limit~=limit then
        grid.limit=limit
        grid:select_index(grid.index or 1,true)
    end
end
function Desk:onResize(w,h)
    if self.mode then self:resize_pane() end
    Desk.super.onResize(self,w,h)
end
function Desk:layout(mode,title,instructions,primary,secondary,detail)
    self.mode=mode
    local native_menu=mode=='catalog' and self.category=='build'
    self.subviews.pane.visible=not native_menu
    self.subviews.construction_menu.visible=native_menu
    if native_menu then
        if self.frame_body then self:updateLayout() end
        return
    end
    self:resize_pane()
    self.subviews.grid.visible=mode=='catalog'
    set_text(self.subviews.heading,title)
    set_text(self.subviews.instructions,instructions)
    set_text(self.subviews.primary,primary)
    set_text(self.subviews.secondary,secondary)
    set_text(self.subviews.back,'Back')
    set_text(self.subviews.detail,detail)
    if self.frame_body then self:updateLayout() end
end
function Desk:focus_blueprint(item)
    if not item then return end
    local detail=item.reason or item.detail or item.label
    set_text(self.subviews.detail,detail)
    local grid=self.subviews.grid
    set_text(self.subviews.primary,grid:more() and 'Next page' or nil)
    set_text(self.subviews.secondary,grid.page>0 and 'Previous page' or nil)
end
function Desk:catalog(preferred)
    local adv=self:context();if not adv then return end
    local items,title,why
    if self.category=='build' then
        local catalog=jobs.build_catalog(adv,true)
        local group=self.groups[#self.groups]
        local page_id=group and group.id or 'root'
        if self.build_pages[page_id]==nil then
            local path={}
            for _,page in ipairs(self.groups) do
                if not page.native then path=nil;break end
                path[#path+1]=page.native
            end
            self.build_pages[page_id]=path and native_construction.read_page(adv,path) or false
        end
        items,title=palette.build_page(catalog,group and group.id,self.build_pages[page_id])
    else
        items,why=jobs.action_catalog(adv,self.category)
        title=tools[self.category].label
    end
    self.row_count=#items
    local intro=self.category=='build' and 'Choose a category or building.'
        or 'Choose a job, then point to its worksite on the map.'
    self:layout('catalog',title,why or intro)
    if self.category=='build' then
        local depth=#self.groups+1
        self.display_pages[depth]=items
        for i=#self.display_pages,depth+1,-1 do self.display_pages[i]=nil end
        self.subviews.construction_menu:set_pages(self.display_pages,preferred)
    else
        self.subviews.grid:fill(items,preferred)
    end
    if #items==0 then feedback.show(why) end
end
function Desk:pick_blueprint(item,depth)
    if item.disabled then
        if self.category~='build' then self:focus_blueprint(item) end
        return
    end
    if depth then
        for i=#self.groups,depth,-1 do self.groups[i]=nil end
    end
    if item.group then
        self.groups[#self.groups+1]={id=item.group,native=item.native_group}
        self:catalog()
    else
        self:place_blueprint(item)
    end
end
function Desk:place_blueprint(item,keep_cursor)
    local adv=self:context();if not adv then return end
    self.blueprint=item
    if not keep_cursor then self.cursor=cursor.new(adv.pos,item.w,item.h) end
    self.placement_key=nil
    local hint=self.category=='build' and 'Move the cursor with the mouse or direction keys. Click or press Enter to place.'
        or tools[self.category].hint
    if item.recipe=='farm_plot' then
        hint='Choose the first corner. Click the map or press Enter.'
    end
    local confirm=item.recipe=='farm_plot' and 'Select first corner'
        or self.category=='fish' and 'Cast here' or 'Select this site'
    self:layout('place',item.label,hint,confirm,nil)
    self:preview_site(true)
end
function Desk:preview_site(force)
    local p=self.cursor.pos
    local key=('%d/%d/%d'):format(p.x,p.y,p.z)
    if not force and self.placement_key==key then return end
    self.placement_key=key
    local adv=self:context();if not adv then return end
    if self.category=='build' then
        self.choice,self.site_reason=jobs.build_choice(adv,self.blueprint.recipe,p,self.cursor.corner)
    elseif self.category=='fish' then
        self.choice,self.site_reason=jobs.fishing_choice(adv,p)
    else
        self.choice,self.site_reason=jobs.action_choice(adv,self.category,self.blueprint.recipe,p)
    end
    local hint
    if self.choice then
        if self.blueprint.recipe=='farm_plot' then
            if self.cursor.corner then
                hint=self.choice.remote and 'Mark this rectangle, then walk to the farm plot.'
                    or ('Farm plot: %d x %d'):format(self.choice.w,self.choice.h)
            end
        elseif self.choice.remote then
            hint=(self.category=='fell' or self.category=='dig') and 'Mark the worksite, then approach with the selected tool.'
                or 'Walk beside this worksite with the chosen material before starting.'
        elseif self.category=='fish' then hint='Click the water or press Enter to begin fishing.'
        elseif self.category=='build' then hint='Clear footprint. Select this site to choose materials.'
        else hint='Click the target or press Enter to continue.' end
    end
    set_text(self.subviews.detail,self.site_reason or hint)
end
function Desk:choose_site()
    self:preview_site(true)
    if not self.choice then feedback.show(self.site_reason);return end
    local adv,book=self:context();if not adv then return end
    if self.category=='fish' then self:start_job(adv,book);return end
    if self.choice.recipe=='farm_plot' then
        if not self.cursor.corner then
            local p=self.cursor.pos
            self.cursor.corner={x=p.x,y=p.y,z=p.z}
            set_text(self.subviews.instructions,'Choose the opposite corner. Click the map or press Enter.')
            set_text(self.subviews.primary,'Select second corner')
            self:preview_site(true)
        else
            self:start_job(adv,book)
        end
        return
    end
    local identity,owner,map_generation=adv.id,adv.hist_figure_id,generation
    local choice,blueprint,marker,category=self.choice,self.blueprint,self.cursor,self.category
    local groups,build_pages,display_pages=self.groups,self.build_pages,self.display_pages
    local origin={x=adv.pos.x,y=adv.pos.y,z=adv.pos.z}
    local function current()
        local a=actor()
        if map_generation==generation and a and a.id==identity and a.hist_figure_id==owner
                and a.pos.x==origin.x and a.pos.y==origin.y and a.pos.z==origin.z then return a end
    end
    local function restore()
        if not current() then return end
        local desk=Desk{category=category,owner=owner}
        desk.groups,desk.build_pages,desk.display_pages=groups,build_pages,display_pages
        opened=desk:show()
        desk.cursor=marker
        desk:place_blueprint(blueprint,true)
    end
    local function pick(tool,second,adventure_picker)
        local a=current()
        if not a then return end
        local inputs,input_reason
        if tool then
            inputs=jobs.tools_for(a,choice)
        else
            inputs,input_reason=jobs.materials(a,choice)
        end
        local prompt=tool and 'Choose tool' or 'Choose material'
        if choice.second_input=='anvil' then
            prompt=second and 'Choose a fire-safe anvil.' or 'Choose a fire-safe building material.'
        elseif choice.pair then
            prompt=second and 'Choose the second mechanism.' or 'Choose the first mechanism.'
        end
        local function accept(id)
            local a=current()
            if not a then return end
            if tool then choice.tool_id=id
            elseif second then choice.second_material=id
            else
                choice.material_id=id
                if choice.pair then pick(false,true);return end
                if choice.reaction_tool then pick(true,false);return end
            end
            local job,reason=jobs.begin(main().get_book(a),a,choice)
            if job then
                main().save()
                if job.state=='active' then main().begin_timed_work(a) end
            else
                -- Keep the picker available so the player can retry instead of
                -- being dropped back onto the map after one message.
                feedback.show(reason)
                pick(tool,second)
            end
        end
        local function back()
            if second or tool and choice.reaction_tool then
                choice.material_id,choice.second_material,choice.tool_id=nil,nil,nil
                pick(false,false)
            else restore() end
        end
        if #inputs==0 then
            feedback.show(input_reason or choice.detail)
            restore()
            return
        end
        local function validate()
            local a=current()
            if a then return a,jobs.materials(a,choice) end
        end
        if category=='build' and not adventure_picker and native_materials.show(a,blueprint,choice.pos,inputs,
                accept,back,function() pick(tool,second,true) end,validate) then return end
        local rows={{text=prompt,read_only=true}}
        for _,entry in ipairs(inputs) do
            local id=entry.id
            local suffix=entry.source=='ground' and ' (On the ground)' or entry.source=='equipped' and ' (Equipped)' or ' (Carried)'
            rows[#rows+1]={text=ink(entry.label)..suffix,run=function() accept(id) end}
        end
        reqscript('internal/resident-contracts/map_menu').open_choices(a,rows,back)
    end
    self:dismiss()
    dfhack.timeout(1,'frames',function()
        if dfhack.gui.matchFocusString('dungeonmode/Default') then pick(category=='dig' or category=='fell',false) end
    end)
end
function Desk:start_job(adv,book)
    local job,reason=jobs.begin(book,adv,self.choice)
    if not job then feedback.show(reason);return end
    main().save();self:dismiss()
    -- Farm plots now follow the same continuous site-work flow as other
    -- construction so the native plot stages can advance in order.
    if job.state=='active' then main().begin_timed_work(adv) end
end
local function manage(adv,book,notice)
    local job=book.fort_job
    local map_menu=reqscript('internal/resident-contracts/map_menu')
    local function details()
        if book.fort_job~=job then return end
        local rows={{text=ink(job.label),read_only=true}}
        local mark=marked_site(job)
        if mark then rows[#rows+1]={text='Worksite direction: '..worksite(mark,adv),read_only=true} end
        if notice or job.reason then rows[#rows+1]={text=notice or job.reason,read_only=true} end
        if open_job(job) then
            rows[#rows+1]={text='Cancel job',run=function()
                map_menu.open_choices(adv,{{text='Cancel this job?',read_only=true},{text='Cancel job',run=function()
                    if book.fort_job~=job then return end
                    main().pause_work(adv)
                    local cancelled,why=jobs.cancel(book)
                    if cancelled then
                        main().save()
                        if why then feedback.show(why) end
                    else feedback.show('Return to the worksite to cancel this job.') end
                end}},details)
            end}
        end
        map_menu.open_choices(adv,rows)
    end
    details()
end
function Desk:primary()
    if self.mode=='catalog' and self.subviews.grid:more() then self.subviews.grid:turn(1)
    elseif self.mode=='place' then self:choose_site() end
end
function Desk:secondary()
    if self.mode=='catalog' and self.subviews.grid.page>0 then self.subviews.grid:turn(-1) end
end
function Desk:back()
    if self.category=='fish' then self:dismiss()
    elseif self.mode=='place' then
        if self.cursor.corner then
            self.cursor.corner=nil
            self:place_blueprint(self.blueprint,true)
        else
            self:catalog(self.blueprint.recipe)
        end
    elseif self.groups and #self.groups>0 then
        self:catalog(table.remove(self.groups).id)
    else self:dismiss() end
end
function Desk:onInput(keys)
    if keys.LEAVESCREEN or keys._MOUSE_R then self:back();return true end
    if self.mode=='place' then
        if cursor.move(self.cursor,keys) then self:preview_site();return true end
        if keys.SELECT then self:choose_site();return true end
        if keys._MOUSE_L and not self.subviews.pane:getMouseFramePos() then
            if cursor.hover(self.cursor,nil,nil,true) then self:choose_site() end
            return true
        end
    elseif self.category=='build' then
        return self.subviews.construction_menu:onInput(keys)
    end
    if self:inputToSubviews(keys) then return true end
    if keys.SELECT then self:primary() end
    return true
end
function Desk:onRender()
    self.subviews.construction_menu:clear()
    self:renderParent()
    if self.mode=='place' then
        if not self.subviews.pane:getMouseFramePos() and cursor.hover(self.cursor) then self:preview_site() end
        cursor.draw(self.cursor,self.choice~=nil)
    end
    Desk.super.onRender(self)
end
function Desk:onDismiss()
    self.subviews.construction_menu:clear()
    opened=nil
end

function show(category,inspect,reason)
    if opened then return end
    local adv=actor()
    if not adv then return end
    local book=main().get_book(adv)
    if not book then return end
    main().pause_work(adv)
    if category=='work' and not inspect and not open_job(book.fort_job) then
        local site_menu=reqscript('internal/resident-contracts/map_menu')
        if not site_menu.open_workshop(adv) then feedback.show('Stand inside a workshop to make something here.') end
        return
    end
    if book.fort_job and (inspect or open_job(book.fort_job)) then manage(adv,book,reason);return end
    if category~='dig' then category='build' end
    local screen=Desk{category=category,owner=adv.hist_figure_id}
    opened=screen:show()
    screen:catalog()
end

function show_fishing(adv)
    if opened or not jobs.fishing_available(adv) then return end
    local book=main().get_book(adv)
    if not book then return end
    if open_job(book.fort_job) then
        feedback.show('Finish or cancel your current job first.')
        return
    end
    local desk=Desk{category='fish',owner=adv.hist_figure_id}
    opened=desk:show()
    desk:place_blueprint({recipe='fish',label='Go fishing',w=1,h=1})
end

function reset()
    generation=generation+1
    build_tiles={}
    if opened and not dfhack.screen.isDismissed(opened._native) then opened:dismiss() end
    opened=nil
    native_materials.reset()
end
Toolbar=defclass(nil,overlay.OverlayWidget)
Toolbar.ATTRS{desc='Construction at the native adventure build button',default_enabled=true,
    viewscreens='dungeonmode/Default',fullscreen=true,frame={l=0,t=0,r=0,b=0}}
function Toolbar:preUpdateLayout(parent)
    self.frame={l=0,t=0,w=parent.width,h=parent.height}
end
-- The final 4x3 cells are DF's ADVENTURE_BUILD rectangle. Test its actual
-- rendered tile so a modal, another HUD layout, or an overlay keeps its click.
function over_build_button()
    local x,y=dfhack.screen.getMousePos()
    local w,h=dfhack.screen.getWindowSize()
    if not x or x<w-4 or y<h-3 or x>=w or y>=h then return false end
    if not dfhack.screen.inGraphicsMode() then
        local mark=dfhack.screen.readTile(w-3,h-2)
        return mark and mark.ch==string.byte('/')
    end
    local dx,dy=x-w+4,y-h+3
    local index=dy*4+dx
    if not build_tiles[index] then
        build_tiles[index]=dfhack.screen.findGraphicsTile('INTERFACE_BITS_ADVENTURE',28+dx,3+dy)
    end
    local pen=dfhack.screen.readTile(x,y)
    return pen and pen.tile and pen.tile>0 and pen.tile==build_tiles[index]
end
function Toolbar:onRenderBody()
    local adv=actor()
    local book=adv and main().get_book(adv)
    local mark=marked_site(book and book.fort_job)
    if mark then cursor.draw(mark,true) end
end
function Toolbar:onInput(keys)
    if not (keys.A_CONSTRUCTION or keys._MOUSE_L and over_build_button()) then return false end
    local adv=actor()
    local g=df.global.adventure
    if not adv or opened or not dfhack.gui.matchFocusString('dungeonmode/Default') or
            df.global.game.main_interface.adventure.option_list.open or g.reaction_moment.open or
            g.tactical_mode or g.menu~=df.ui_advmode_menu.Default or
            g.player_control_state~=df.adventure_game_loop_type.TAKING_INPUT or
            g.local_working.type~=df.adventure_work_type.NONE or adv.dungeon_control~=df.dungeon_control_state.PROMPT then
        return false
    end
    -- In a work prompt 'b' is the native Stop action shortcut.
    local book=main().get_book(adv)
    if keys.A_CONSTRUCTION and book and open_job(book.fort_job) then return false end
    show('build')
    return true
end
function Toolbar.overlay_ondisable()
    if dfhack.isMapLoaded() then main().pause_work(actor()) end
    reset()
end
