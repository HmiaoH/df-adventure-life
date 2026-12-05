local function vector()
    local values,size={},0
    return setmetatable({
        insert=function(_,index,value) assert(index=='#');values[size]=value;size=size+1 end,
        erase=function(_,index)
            for i=index,size-2 do values[i]=values[i+1] end
            size=size-1;values[size]=nil
        end,
    },{
        __len=function() return size end,
        __index=function(_,index) return values[index] end,
        __ipairs=function() return function(_,i)
            if i+1<size then return i+1,values[i+1] end
        end,nil,-1 end,
    })
end

local function owned()
    return {delete=function(self) assert(not self.deleted);self.deleted=true end}
end

local create={open=true,mode=0,current_reaction_category='',scroll_position=0,
    reaction_list=vector(),reaction_category=vector()}
local categories=vector()
local native=owned()
native.id='NATIVE';native.name='Native';native.parent=''
categories:insert('#',native)
local token=owned()
token.value=native.id
create.reaction_list:insert('#',nil)
create.reaction_category:insert('#',token)
local actor={id=15,pos={x=2,y=2,z=2}}
local wet,opener,callbacks=false,0,{}
local modules={fort_jobs={fishing_available=function(a) assert(a==actor);return wet end},
    work_ui={show_fishing=function(a) assert(a==actor and not create.open);opener=opener+1 end},
    workshop_reagents={sync=function()end}}
local env=setmetatable({defclass=function()return {ATTRS=function()end}end,
    require=function()return {}end,reqscript=function(name)return modules[name:match('[^/]+$')] or {} end,
    df={new=owned,reaction_category={new=owned},interface_key={NONE=0},building_type={},
        adventure_interface_create_mode_type={MAIN_LIST=0},
        global={game={main_interface={adventure={create=create}}},world={raws={reactions={reaction_categories=categories}}}}},
    dfhack={isMapLoaded=function()return true end,isWorldLoaded=function()return true end,
        buildings={findAtTile=function()end},gui={matchFocusString=function()return true end},
        world={isAdventureMode=function()return true end,getAdventurer=function()return actor end},
        timeout=function(_,_,fn) callbacks[#callbacks+1]=fn end},
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/workshop_crafting.lua','t',env))()
local function render() env.Crafting:render() end
render()
assert(#create.reaction_list==1 and #categories==1)
wet=true
render();render()
assert(#create.reaction_list==2 and #categories==2 and create.reaction_category[0]==token)
local fishing=categories[1]
assert(fishing.name=='Go fishing' and fishing.parent=='' and create.reaction_category[1].value==fishing.id)
create.open=false
render()
assert(#create.reaction_list==1 and #categories==1 and fishing.deleted and #callbacks==0)
create.open=true
render()
create.current_reaction_category=categories[1].id
render();render()
assert(#callbacks==1 and not create.open and opener==0)
callbacks[1]()
assert(opener==1 and #create.reaction_list==1 and #categories==1 and not token.deleted)
create.open=true
render()
create.current_reaction_category=categories[1].id
render()
actor.pos.x=actor.pos.x+1
callbacks[2]()
assert(opener==1 and #create.reaction_list==1 and #categories==1)
print('The native x menu adds fishing at the bank, cleans up its row, and opens the cursor once.')
