local w,h,x,y=189,81,187,79
local tile,graphic,ch=234,true,47
local env=setmetatable({DEFAULT_NIL={},reqscript=function()return {} end,
    require=function()return {} end,defclass=function()return {ATTRS=function()end} end,
    dfhack={screen={
        getWindowSize=function()return w,h end,getMousePos=function()return x,y end,
        inGraphicsMode=function()return graphic end,readTile=function()return {tile=tile,ch=ch} end,
        findGraphicsTile=function(_,a,b)return a+51*b end}},
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/work_ui.lua','t',env))()
assert(env.over_build_button())
x=x-4;assert(not env.over_build_button())
w,h,x,y=85,25,84,24;tile=31+51*5;assert(env.over_build_button())
tile=100;assert(not env.over_build_button())
graphic=false;assert(env.over_build_button());ch=32;assert(not env.over_build_button())
local a={dungeon_control=0}
local book={}
local g={reaction_moment={},menu=0,player_control_state=0,local_working={type=-1}}
local list={open=false}
env.df={global={adventure=g,game={main_interface={adventure={option_list=list}}}},
    ui_advmode_menu={Default=0},adventure_game_loop_type={TAKING_INPUT=0},
    adventure_work_type={NONE=-1},dungeon_control_state={PROMPT=0}}
env.dfhack.isMapLoaded=function()return true end
env.dfhack.world={getAdventurer=function()return a end,isAdventureMode=function()return true end}
env.dfhack.gui={matchFocusString=function()return true end}
env.reqscript=function()return {get_book=function()return book end} end
local opens=0
env.show=function(which)assert(which=='build');opens=opens+1 end
assert(env.Toolbar:onInput{A_CONSTRUCTION=true} and opens==1)
list.open=true;assert(not env.Toolbar:onInput{A_CONSTRUCTION=true});list.open=false
book.fort_job={state='active'}
assert(not env.Toolbar:onInput{A_CONSTRUCTION=true,OPTION2=true} and opens==1)
graphic=true;tile=31+51*5;assert(env.Toolbar:onInput{_MOUSE_L=true} and opens==2)
print('Native Build hotspot follows resize; b preserves the work prompt and native option shortcuts.')
