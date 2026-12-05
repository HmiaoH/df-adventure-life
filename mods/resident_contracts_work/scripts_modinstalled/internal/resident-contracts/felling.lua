-- Start a continuous worksite job from Adventure's tree option.
--@ module=true
local hands=reqscript('internal/resident-contracts/hands')
local gui=require('gui')
local overlay=require('plugins.overlay')
local jobs=reqscript('internal/resident-contracts/fort_jobs')
local feedback=reqscript('internal/resident-contracts/feedback')

local function same(a,b)
    return a.x==b.x and a.y==b.y and a.z==b.z
end

local function blank(tile)
    return tile and (tile.ch==0 or tile.ch==32)
end

local function mouse_row(list)
    local screen=dfhack.screen
    local mx,my=screen.getMousePos()
    if not mx then return end
    local w,h=screen.getWindowSize()
    local graphics=screen.inGraphicsMode()
    local letters={}
    for row=1,math.min(20,#list.option-list.scroll_position) do
        local letter=screen.getKeyDisplay(df.interface_key['OPTION'..row]):byte()
        if letter then letters[letter]=row end
    end

    -- A native choice is three rows tall. Its shortcut sits seven cells
    -- inside the middle row, between blanks, on the button's fill tile.
    for y=math.max(0,my-1),math.min(h-1,my+1) do
        for x=math.max(7,mx-60),math.min(w-2,mx+7) do
            local key=screen.readTile(x,y)
            local row=key and letters[key.ch]
            if row and blank(screen.readTile(x-1,y)) and blank(screen.readTile(x+1,y)) then
                if graphics then
                    local left,fill=screen.readTile(x-7,y),screen.readTile(x-6,y)
                    if left and fill and fill.tile and left.tile~=fill.tile and key.tile==fill.tile then
                        local right=x+1
                        while right<w do
                            local tile=screen.readTile(right,y)
                            if not tile or tile.tile~=fill.tile then break end
                            right=right+1
                        end
                        if mx<=right then return row end
                    end
                elseif math.abs(x-(list.context_tmx+12))<=64 then
                    local caption=screen.readTile(x+2,y)
                    if caption and not blank(caption) then return row end
                end
            end
        end
    end
end

local function selected(list,keys)
    for row=1,math.min(20,#list.option-list.scroll_position) do
        if keys['OPTION'..row] then return list.option[list.scroll_position+row-1] end
    end
    local row=keys._MOUSE_L and mouse_row(list)
    if row then return list.option[list.scroll_position+row-1] end
end

local function ready(adv)
    local state=df.global.adventure
    return adv.dungeon_control==df.dungeon_control_state.PROMPT and state.wait_timer==0 and
        state.player_control_state==df.adventure_game_loop_type.TAKING_INPUT
end

Menu=defclass(Menu,overlay.OverlayWidget)
Menu.ATTRS{desc='Fell trees from the native adventure menu',default_enabled=true,
    viewscreens={'dungeonmode/OptionList'},fullscreen=true,frame={l=0,t=0,r=0,b=0}}

function Menu:onInput(keys)
    local list=df.global.game.main_interface.adventure.option_list
    if not list.open or list.doing_pickup_amount then return false end
    local option=selected(list,keys)
    if not option or not df.adventure_environment_pickup_chop_treest:is_instance(option) then return false end

    local adv=dfhack.world.getAdventurer()
    local screen=dfhack.gui.getCurViewscreen(true)
    local origin={x=option:getPlayerPosX(),y=option:getPlayerPosY(),z=option:getPlayerPosZ()}
    local target={x=option:getTargetPosX(),y=option:getTargetPosY(),z=option:getTargetPosZ()}
    if not adv or not same(adv.pos,origin) or not ready(adv) then return true end
    local main=reqscript('resident-contracts')
    local book=main.get_book(adv)
    if not book then return true end
    local tree,reason,tool=jobs.felling_tree(adv,target)
    if hands.cart_recorded(book) then tree,reason=nil,'Let go of the cart first.' end
    if not tree then
        gui.simulateInput(screen,'LEAVESCREEN')
        feedback.show(reason)
        return true
    end
    if adv.job.current_job then
        gui.simulateInput(screen,'LEAVESCREEN')
        feedback.show('You are already doing another job.')
        return true
    end

    gui.simulateInput(screen,'LEAVESCREEN')
    if list.open then return true end
    local job,why=jobs.begin_felling(book,adv,tree,tool)
    if not job then feedback.show(why);return true end
    main.save()
    if job.state=='active' then
        main.begin_timed_work(adv)
    end
    return true
end
