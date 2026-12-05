--@ module=true
local gui=require('gui')
local construction=reqscript('internal/resident-contracts/native_construction')

local function position(p)
    return {x=p.x,y=p.y,z=p.z}
end

local function bounds()
    local w,h=dfhack.screen.getWindowSize()
    if not dfhack.screen.inGraphicsMode() or w<120 or h<24 then return end
    return {l=w-107,r=w-29,t=4,b=h-4,w=w,h=h}
end

local Picker=defclass(nil,gui.Screen)
Picker.ATTRS{focus_path='resident-contracts/build-materials',
    blueprint=DEFAULT_NIL,input=DEFAULT_NIL,worksite=DEFAULT_NIL,
    on_pick=DEFAULT_NIL,on_back=DEFAULT_NIL,on_fallback=DEFAULT_NIL,validate=DEFAULT_NIL}

function Picker:init()
    self.view=df.viewscreen_dwarfmodest:new()
    self.filter,self.index,self.top='',1,1
    self:set_inputs(self.input)
end

function Picker:free_inputs()
    for _,button in ipairs(self.choices or {}) do button:delete() end
    if self.slot then self.slot:delete() end
end

function Picker:set_inputs(input)
    self:free_inputs()
    local slot=df.ui_build_item_req:new()
    self.slot=slot
    slot.count_required,slot.count_max=1,1
    self.choices,self.ids={},{}
    for _,entry in ipairs(input) do
        local item=df.item.find(entry.id)
        if item then
            local i=#self.choices
            slot.candidates:insert('#',item)
            slot.candidate_selected:insert('#',0)
            slot.candidate_enabled:insert('#',1)
            slot.level_map:insert('#',0)
            local button=df.build_req_choice_specst:new()
            button.candidate,button.candidate_id,button.on=item,i,true
            button.compstr=dfhack.utf2df(entry.label:lower())
            self.choices[i+1]=button
            self.ids[i+1]=entry.id
        end
    end
    self:update_rows()
end

function Picker:refresh()
    local actor,items=self.validate()
    if not actor or #items==0 then return end
    local changed=#self.ids~=#items
    for i,entry in ipairs(items) do
        if self.ids[i]~=entry.id or not self.choices[i] or self.choices[i].candidate~=df.item.find(entry.id) then
            changed=true
            break
        end
    end
    if changed then self:set_inputs(items) end
    return actor,changed
end

function Picker:update_rows()
    self.visible_rows={}
    local query=self.filter:lower()
    for _,button in ipairs(self.choices) do
        button.on=button.compstr:find(query,1,true)~=nil
        if button.on then self.visible_rows[#self.visible_rows+1]=button end
    end
    self.index,self.top=1,1
end

-- Each renderer/selection invocation borrows these fields for one synchronous
-- call. The modal never runs fortress logic or sends a fortress placement key.
function Picker:borrow(actor,fn)
    local fort_entity,fort_site=construction.context(actor)
    if not fort_entity or not fort_site then return end
    local g=df.global
    local r,ui,plot=g.buildreq,g.game.main_interface,g.plotinfo.main
    local c=ui.construction
    if ui.bottom_mode_selected~=df.main_bottom_mode_type.NONE or #r.requirements>0 or #r.choices>0 then return end
    local mode,kind=g.gamemode,g.gametype
    local entity,site=plot.fortress_entity,plot.fortress_site
    local window={g.window_x,g.window_y,g.window_z}
    local old_pos,old_selection=position(r.pos),position(r.selection_pos)
    local before_req,before_ui={},{}
    local b=self.blueprint
    local active_req={building_type=b.type,building_subtype=b.sub,custom_type=b.custom,
        stage=df.build_req_mode.STAGES,req_index=0,sel_index=self.index-1,general_choices=false,
        first_stage_pass=true,build_after_placement=false,use_closest_material=false,use_same_material=false}
    local active_ui={bb_placement_type=b.type,bb_placement_subtype=b.sub,bb_placement_custom_building_id=b.custom,
        item_filter=self.filter,entering_item_filter=not not self.searching,scroll_position_item=self.top-1,scrolling_item=false}
    for key in pairs(active_req) do before_req[key]=r[key] end
    for key in pairs(active_ui) do before_ui[key]=c[key] end
    return dfhack.with_finalize(function()
        r.requirements:resize(0)
        r.choices:resize(0)
        for key,value in pairs(before_req) do r[key]=value end
        for key,value in pairs(before_ui) do c[key]=value end
        r.pos:assign(old_pos)
        r.selection_pos:assign(old_selection)
        ui.bottom_mode_selected=df.main_bottom_mode_type.NONE
        plot.fortress_entity,plot.fortress_site=entity,site
        g.gamemode,g.gametype=mode,kind
        g.window_x,g.window_y,g.window_z=table.unpack(window)
    end,function()
        g.gamemode,g.gametype=df.game_mode.DWARF,df.game_type.DWARF_MAIN
        plot.fortress_entity,plot.fortress_site=fort_entity,fort_site
        ui.bottom_mode_selected=df.main_bottom_mode_type.BUILDING_PICK_MATERIALS
        r.pos:assign(self.worksite)
        r.selection_pos:assign(self.worksite)
        for key,value in pairs(active_req) do r[key]=value end
        for key,value in pairs(active_ui) do c[key]=value end
        r.requirements:insert('#',self.slot)
        for _,button in ipairs(self.choices) do r.choices:insert('#',button) end
        return fn()
    end)
end

local function mask_outside(rect)
    local gps=df.global.gps
    local pen={tile=gps.black_background_texpos[0],ch=32,fg=COLOR_BLACK,bg=COLOR_BLACK}
    local fill=dfhack.screen.fillRect
    fill(pen,0,0,rect.w-1,rect.t-1)
    fill(pen,0,rect.b+1,rect.w-1,rect.h-1)
    fill(pen,0,rect.t,rect.l-1,rect.b)
    fill(pen,rect.r+1,rect.t,rect.w-1,rect.b)
end

function Picker:onRender()
    local rect=bounds()
    local actor=rect and self:refresh()
    local rendered=actor and self:borrow(actor,function()
        self.view:render(dfhack.getTickCount())
        return true
    end)
    if not rendered then
        self:dismiss()
        dfhack.timeout(1,'frames',self.on_fallback)
        return
    end
    mask_outside(rect)
end

function Picker:submit(actor,button)
    if not button then return end
    local id=self:borrow(actor,function()
        local i=button.candidate_id
        local id=self.ids[i+1]
        if not id or button.candidate~=df.item.find(id) then return end
        button:select()
        if self.slot.count_provided==1 and self.slot.candidate_selected[i]~=0 then return id end
    end)
    if not id then return end
    self:dismiss()
    dfhack.timeout(1,'frames',function() self.on_pick(id) end)
end

function Picker:move(delta,rect)
    local count=#self.visible_rows
    self.index=math.max(1,math.min(count,self.index+delta))
    local n=math.max(1,(rect.b-13)//3)
    self.top=math.min(self.index,math.max(self.top,self.index-n+1))
end

function Picker:onInput(keys)
    local rect=bounds()
    if not rect then return true end
    if keys.LEAVESCREEN or keys._MOUSE_R then
        self:dismiss()
        dfhack.timeout(1,'frames',self.on_back)
        return true
    end
    local actor,changed=self:refresh()
    if not actor or changed then return true end
    if keys._MOUSE_L then
        local x,y=dfhack.screen.getMousePos()
        if x and x>rect.l and x<rect.r and y>=9 and y<=12 then
            self.searching=true
        elseif x and x>rect.l and x<rect.r and y>=13 and y<rect.b then
            self:submit(actor,self.visible_rows[self.top+(y-13)//3])
        end
    elseif self.searching and keys._STRING and keys._STRING>=32 and keys._STRING<256 then
        self.filter=self.filter..string.char(keys._STRING)
        self:update_rows()
    elseif self.searching and (keys._STRING==0 or keys.STRING_A000) then
        self.filter=self.filter:sub(1,-2)
        self:update_rows()
    elseif keys.SELECT then
        if self.searching then self.searching=false else self:submit(actor,self.visible_rows[self.index]) end
    elseif keys.CURSOR_DOWN or keys.CONTEXT_SCROLL_DOWN then
        self:move(1,rect)
    elseif keys.CURSOR_UP or keys.CONTEXT_SCROLL_UP then
        self:move(-1,rect)
    end
    return true
end

function Picker:onDismiss()
    self:free_inputs()
    self.view:delete()
    opened=nil
end

function show(adv,blueprint,site,items,pick,back,fallback,validate)
    if opened or not (blueprint.type and blueprint.sub and blueprint.custom and bounds()) then return false end
    local entity,world_site=construction.context(adv)
    local r=df.global.buildreq
    if not entity or not world_site or #r.requirements>0 or #r.choices>0 or #r.errors>0 then return false end
    opened=Picker{blueprint=blueprint,input=items,worksite=site,
        on_pick=pick,on_back=back,on_fallback=fallback,validate=validate}:show()
    return true
end

function reset()
    if opened and not dfhack.screen.isDismissed(opened._native) then opened:dismiss() end
end
