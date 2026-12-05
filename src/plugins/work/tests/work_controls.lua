local adv = {id=42,path={goal=-1},dungeon_control=0}
local adventure = {player_control_state=0,local_working={type=-1}}
local book = {fort_job={state='active'}}
local screen = {}
local focus, active, loaded, resume_error, clicks
local paused, saves, starts, shown = 0, 0, {}, {}
local cancelled, completed = 0, 0
local cancel_result, cancel_completed = true, false
local skins = {}
for i, name in ipairs{'on', 'off', 'on_selected', 'off_selected'} do
    skins['texpos_button_category_rectangle_'..name] = {[0]={[0]=i*10},[1]={[0]=i*10+1}}
end
local main = {
    get_book=function(unit) assert(unit == adv); return book end,
    save=function() saves = saves+1 end,
    begin_timed_work=function(unit, steps)
        assert(unit == adv)
        starts[#starts+1] = steps or 'continuous'
        active = true
    end,
    pause_work=function(unit)
        assert(unit == adv)
        paused, active = paused+1, false
    end,
}
local modules = {
    ['resident-contracts']=main,
    ['internal/resident-contracts/feedback']={
        show=function(message) shown[#shown+1] = message end,
        completion=function(unit, record, text)
            assert(unit == adv)
            if record.completion_notice ~= 'pending' then return false end
            assert(text == 'You finished the job.')
            record.completion_notice = 'sent'
            completed = completed+1
        end},
    ['internal/resident-contracts/fort_jobs']={
        resume=function(current_book, unit)
            assert(current_book == book and unit == adv)
            if resume_error then return nil,resume_error end
            book.fort_job.state = 'active'
            return book.fort_job
        end,
        cancel=function(current_book)
            assert(current_book == book)
            cancelled = cancelled+1
            if not cancel_result then return false end
            if cancel_completed then
                book.fort_job.state = 'completed'
                book.fort_job.completion_notice = 'pending'
                return true
            end
            book.fort_job.state = 'cancelled'
            return true,'Cancelled: Build wall.'
        end},
    ['internal/resident-contracts/work_clock']={is_active=function() return not not active end},
}

local env = setmetatable({
    df={global={adventure=adventure,gps={graphical_interface=skins}},
        viewscreen_dungeonmodest={is_instance=function(_,actual) return actual == screen end},
        dungeon_control_state={PROMPT=0},
        adventure_work_type={NONE=-1,CHOP_TREE=0},
        unit_path_goal={AdventureAutomove=1,AdventureAutomoveAcrobatic=2,FollowCommand=3},
        adventure_game_loop_type={TAKING_TOO_LONG_INPUT=6}},
    dfhack={isMapLoaded=function() return loaded end,
        world={isAdventureMode=function() return true end,getAdventurer=function() return adv end},
        gui={getCurViewscreen=function() return screen end,getFocusStrings=function() return focus end},screen={}},
    require=function(name)
        if name == 'gui.widgets' then return {Panel={}} end
        if name == 'plugins.overlay' then return {OverlayWidget={}} end
        error(name)
    end,
    reqscript=function(name) return assert(modules[name],name) end,
    defclass=function() return {ATTRS=function() end} end,
}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/work_controls.lua','t',env))()

local buttons = {}
for _, id in ipairs{'step','pause','finish','cancel','running'} do
    buttons[id] = {visible=id ~= 'running',getMouseFramePos=function() return clicks == id end}
end
local action_panel = {frame={},subviews=buttons}
local controls = setmetatable({subviews={actions=action_panel}}, {__index=env.Controls})
local function render()
    controls:onRenderBody({x1=0,y1=0,height=81})
end
loaded, focus = true, {'dungeonmode/Default'}
controls:preUpdateLayout({width=189,height=81})
assert(action_panel.frame.l == 70 and action_panel.frame.w == 47 and action_panel.frame.b == 7)
render()
assert(action_panel.visible and buttons.step.visible and buttons.cancel.visible and buttons.finish.visible)
assert(not buttons.pause.visible and not buttons.running.visible)
clicks = 'step'
assert(controls:onInput({_MOUSE_L=true}) and starts[1] == 10 and saves == 1 and active)
render()
assert(buttons.running.visible and buttons.pause.visible and not buttons.step.visible
    and not buttons.cancel.visible and not buttons.finish.visible)
assert(not controls:onInput({OPTION3=true}) and #starts == 1)
clicks = 'pause'
assert(controls:onInput({_MOUSE_L=true}) and paused == 1 and cancelled == 0 and not active)
assert(book.fort_job.state == 'active' and saves == 1 and #shown == 0)
render()
assert(controls:onInput({OPTION3=true}) and starts[2] == 'continuous' and saves == 2 and active)
assert(controls:onInput({OPTION2=true}) and paused == 2 and cancelled == 0 and not active)
assert(controls:onInput({OPTION2=true}) and cancelled == 1 and saves == 3)
assert(book.fort_job.state == 'cancelled' and shown[#shown] == 'Cancelled: Build wall.')
render()
assert(not action_panel.visible)

book.fort_job = {state='blocked'}
cancel_result = false
render()
assert(action_panel.visible)
assert(controls:onInput({OPTION2=true}) and cancelled == 2 and saves == 3)
assert(shown[#shown] == 'Return to the worksite to cancel this job.' and book.fort_job.state == 'blocked')

cancel_result, cancel_completed = true, true
local before = #shown
assert(controls:onInput({OPTION2=true}) and cancelled == 3 and completed == 1)
assert(saves == 4 and #shown == before, 'a settled completion is reported once by the completion notice')

book.fort_job = {state='blocked'}
resume_error = 'Return to the worksite.'
render()
assert(controls:onInput({OPTION1=true}) and shown[#shown] == resume_error)
assert(not active and #starts == 2 and saves == 4)

adv.path.goal = env.df.unit_path_goal.AdventureAutomove
render()
assert(not action_panel.visible and not controls:onInput({OPTION1=true}), 'keep native action keys')
adv.path.goal = -1
adventure.local_working.type = env.df.adventure_work_type.CHOP_TREE
render()
assert(not action_panel.visible and not controls:onInput({OPTION1=true}), 'preserve real red/green buttons')
adventure.local_working.type = env.df.adventure_work_type.NONE

focus = {'dungeonmode/Inventory'}
render()
assert(not action_panel.visible and not controls:onInput({OPTION2=true}))
focus = {'dungeonmode/Default'}
book.fort_job.state = 'completed'
render()
assert(not action_panel.visible and not controls:onInput({OPTION1=true}))
book.fort_job = {state='blocked'}
resume_error = nil
render()
assert(controls:onInput({OPTION1=true}) and starts[3] == 10 and saves == 5 and active)
assert(not controls:onInput({A_SHORT_WAIT=true}), 'forward the real wait used by the clock')
print('Adventure work controls distinguish bounded continuation, pause, cancellation and uninterrupted work.')
