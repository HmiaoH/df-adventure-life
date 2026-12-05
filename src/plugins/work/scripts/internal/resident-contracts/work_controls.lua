-- Native-styled continuation controls for paced Adventure work.
--@ module=true
local overlay = require('plugins.overlay')
local widgets = require('gui.widgets')
local jobs = reqscript('internal/resident-contracts/fort_jobs')
local clock = reqscript('internal/resident-contracts/work_clock')
local feedback = reqscript('internal/resident-contracts/feedback')
local screen = dfhack.screen

local WIDTH, HEIGHT = 47, 9
local BOTTOM = 7
local choices = {
    {id='step', key='OPTION1', caption='Continue working', row=0},
    {id='pause', key='OPTION2', caption='Stop action', row=3, stop=true, running=true},
    {id='cancel', key='OPTION2', caption='Cancel work', row=3, stop=true},
    {id='finish', key='OPTION3', caption='Finish work', row=6},
}

function native_action_active(adv)
    if not adv then return false end
    local goal = adv.path.goal
    local paths = df.unit_path_goal
    local game = df.global.adventure
    return goal == paths.AdventureAutomove or goal == paths.AdventureAutomoveAcrobatic
        or goal == paths.FollowCommand or adv.dungeon_control ~= df.dungeon_control_state.PROMPT
        or game.local_working.type ~= df.adventure_work_type.NONE
        or game.player_control_state == df.adventure_game_loop_type.TAKING_TOO_LONG_INPUT
end

local function skins()
    local graphics = df.global.gps.graphical_interface
    return graphics.texpos_button_category_rectangle_on,
        graphics.texpos_button_category_rectangle_off,
        graphics.texpos_button_category_rectangle_on_selected,
        graphics.texpos_button_category_rectangle_off_selected
end

local function context()
    if not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return end
    local top = dfhack.gui.getCurViewscreen(true)
    if not top or not df.viewscreen_dungeonmodest:is_instance(top) then return end
    local focus = dfhack.gui.getFocusStrings(top)
    if #focus ~= 1 or focus[1] ~= 'dungeonmode/Default' then return end
    local adv = dfhack.world.getAdventurer()
    if not adv or native_action_active(adv) then return end
    local main = reqscript('resident-contracts')
    local book = main.get_book(adv)
    local job = book and book.fort_job
    if job and (job.state == 'active' or job.state == 'blocked') then return adv, main, book end
end

local function act(spec, adv, main, book)
    if spec.id == 'pause' then
        main.pause_work(adv)
    elseif spec.id == 'cancel' then
        local cancelled, notice = jobs.cancel(book)
        if not cancelled then
            feedback.show('Return to the worksite to cancel this job.')
            return
        end
        local job = book.fort_job
        if job and job.state == 'completed' then
            feedback.completion(adv, job, 'You finished the job.')
        else
            feedback.show(notice or 'Work cancelled.')
        end
        main.save()
    else
        local job, reason = jobs.resume(book, adv)
        if not job then
            feedback.show(reason)
        else
            feedback.completion(adv, job, 'You finished the job.')
            main.save()
            if job.state == 'active' then
                main.begin_timed_work(adv, spec.id == 'step' and 10 or nil)
            end
        end
    end
end

local Button = defclass(nil, widgets.Panel)
Button.ATTRS{caption=DEFAULT_NIL, key=DEFAULT_NIL, stop=false}

function Button:init()
    self:addviews{
        widgets.Label{frame={l=2,t=1,w=2,h=1},auto_height=false,
            text_pen=COLOR_YELLOW,text=self.key and {{text=function()
                return dfhack.screen.getKeyDisplay(df.interface_key[self.key])
            end}} or ''},
        widgets.WrappedLabel{view_id='rc_text',frame={l=4,r=1,t=1,h=1},auto_height=false,
            text_pen=COLOR_WHITE,text_to_wrap=self.caption},
    }
end

local ascii_frame = {{218,196,191},{179,32,179},{192,196,217}}
function Button:onRenderBody(dc)
    local normal, stop, selected, stop_selected = skins()
    local hover = self.key and self:getMouseFramePos()
    local skin = self.stop and (hover and stop_selected or stop) or (hover and selected or normal)
    local fg = self.stop and COLOR_LIGHTRED or COLOR_LIGHTGREEN
    for y = 0, 2 do
        for x = 0, dc.width-1 do
            local column = x == 0 and 0 or x == dc.width-1 and 2 or 1
            local tile = skin[column][y]
            screen.paintTile({tile=tile>0 and tile or nil,fg=fg,ch=ascii_frame[y+1][column+1]},
                dc.x1+x, dc.y1+y)
        end
    end
end

Controls = defclass(nil, overlay.OverlayWidget)
Controls.ATTRS{desc='Continue or stop the current adventure work',
    default_enabled=true,viewscreens='dungeonmode/Default',fullscreen=true,
    frame={l=0,t=0,r=0,b=0}}

function Controls:init()
    local buttons = {}
    for _, spec in ipairs(choices) do
        buttons[#buttons+1] = Button{view_id=spec.id,frame={l=0,r=0,t=spec.row,h=3},
            caption=spec.caption,key=spec.key,stop=spec.stop or false}
    end
    buttons[#buttons+1] = Button{view_id='running',frame={l=0,r=0,t=0,h=3},
        caption='Working',visible=false}
    self:addviews{widgets.Window{view_id='actions',frame_title='Adventure work',
        frame_style=false,frame_background=false,frame_inset=0,draggable=false,visible=false,
        frame={w=WIDTH,h=HEIGHT},subviews=buttons}}
end

function Controls:preUpdateLayout(parent)
    self.frame={l=0,t=0,w=parent.width,h=parent.height}
    local actions = self.subviews.actions
    actions.frame.b = BOTTOM
    actions.frame.l = math.max(0, parent.width//2 - 24)
    actions.frame.w = math.min(WIDTH, parent.width - actions.frame.l)
end

function Controls:onRenderBody()
    local actions = self.subviews.actions
    actions.visible = context() ~= nil
    if not actions.visible then return end
    local running = clock.is_active()
    for _, spec in ipairs(choices) do actions.subviews[spec.id].visible = running == (spec.running == true) end
    actions.subviews.running.visible = running
end

function Controls:onInput(keys)
    local adv, main, book = context()
    if not adv then return false end
    local actions = self.subviews.actions
    local running = clock.is_active()
    for _, spec in ipairs(choices) do
        local key = keys[spec.key]
        if not key and spec.key == 'OPTION2' and keys.A_CONSTRUCTION then
            local codes = df.interface_key
            key = screen.getKeyDisplay(codes.OPTION2) == screen.getKeyDisplay(codes.A_CONSTRUCTION)
        end
        local hit = keys._MOUSE_L and actions.visible and actions.subviews[spec.id].visible
            and actions.subviews[spec.id]:getMouseFramePos()
        if running == (spec.running == true) and (key or hit) then
            act(spec, adv, main, book)
            return true
        end
    end
    return false
end
