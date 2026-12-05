local list={open=true,scroll_position=0}
local origin,target={x=10,y=10,z=1},{x=11,y=10,z=1}
local actor={id=1,pos=origin,job={},dungeon_control=1}
local adventure={wait_timer=0,player_control_state=1}
local tree={hitpoints=400000,pos=target,material=0}
local tool=3
local state={}
local messages,inputs,started={},{},0
local function overlay_class()
    local class={}
    function class.ATTRS() end
    return class
end
local function new_option(tree_option)
    return {tree_option=tree_option,getPlayerPosX=function() return origin.x end,getPlayerPosY=function() return origin.y end,
        getPlayerPosZ=function() return origin.z end,getTargetPosX=function() return target.x end,
        getTargetPosY=function() return target.y end,getTargetPosZ=function() return target.z end}
end
local rows={new_option(false),new_option(true)}
list.option=setmetatable({}, {__len=function() return #rows end,__index=function(_,i) return rows[i+1] end})
local gui={simulateInput=function(_,key)
    inputs[#inputs+1]=key
    if key=='LEAVESCREEN' then list.open=false end
end}
local modules={
    ['internal/resident-contracts/hands']={cart_recorded=function() return false end},
    ['internal/resident-contracts/fort_jobs']={felling_tree=function(a,p)
        assert(a==actor and p.x==target.x and p.y==target.y and p.z==target.z)
        if tool then return tree,nil,tool end
        return nil,'Wield an axe to continue.'
    end,begin_felling=function(book,a,p,id)
        assert(book==state and a==actor and p==tree and id==tool)
        started=started+1
        return {state='active'}
    end},
    ['internal/resident-contracts/feedback']={show=function(text) messages[#messages+1]=text end},
    ['resident-contracts']={get_book=function() return state end,
        save=function() assert(started>0) end,begin_timed_work=function(a,ticks) assert(a==actor and not ticks) end},
}
local mx,my=16,14
local function tile(x,y)
    if y==14 and x>=5 and x<=22 then
        return {ch=x==12 and string.byte('b') or 0,tile=(x==5 or x==22) and 11 or 10}
    end
    return {ch=0}
end
local m=setmetatable({defclass=overlay_class,df={global={adventure=adventure,
    game={main_interface={adventure={option_list=list}}}},dungeon_control_state={PROMPT=1},
    adventure_game_loop_type={TAKING_INPUT=1},interface_key={OPTION1=1,OPTION2=2},
    adventure_environment_pickup_chop_treest={is_instance=function(_,o) return o.tree_option end}},
    dfhack={isMapLoaded=function() return true end,world={getAdventurer=function() return actor end},
        gui={getCurViewscreen=function() return {} end},
        screen={getMousePos=function() return mx,my end,getWindowSize=function() return 50,30 end,
            inGraphicsMode=function() return true end,getKeyDisplay=function(id) return string.char(96+id) end,readTile=tile}},
    require=function(name) return name=='gui' and gui or {} end,
    reqscript=function(name) return assert(modules[name]) end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/felling.lua','t',m))()
local function select(keys) list.open=true; return m.Menu:onInput(keys) end
assert(not select{OPTION1=true} and #inputs==0)
assert(select{OPTION2=true} and tree.hitpoints==400000 and #inputs==1 and started==1 and #messages==0)
mx=23
assert(not select{_MOUSE_L=true} and #inputs==1)
mx=16
assert(select{_MOUSE_L=true} and started==2 and #inputs==2)
tool=nil
assert(select{OPTION2=true} and started==2 and messages[#messages]=='Wield an axe to continue.')
assert(tree.hitpoints==400000, 'menu selection must leave tree health to native work')
print('Native felling starts continuous work for the exact tree and only with a usable axe.')
