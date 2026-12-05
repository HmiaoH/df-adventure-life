local function pos(x,y,z)
    local p={x=x,y=y,z=z or 4}
    function p:assign(value) self.x,self.y,self.z=value.x,value.y,value.z end
    return p
end
local function vector()
    local values={}
    return setmetatable({}, {
        __len=function() return #values end,
        __index=function(_,i)
            if type(i)=='number' then return assert(values[i+1],'option index out of bounds') end
            if i=='insert' then return function(_,_,item) values[#values+1]=item end end
            if i=='erase' then return function(_,index) table.remove(values,index+1) end end
        end,
    })
end
local function unit(id,x)
    return {id=id,pos=pos(x,10),flags1={},flags2={},counters={unconscious=0,stunned=0,webbed=0},
        dungeon_control='prompt',job={},actions={},next_action_id=12,tame=true,
        relationship_ids={led=-1,leader=-1,owner=-1,mount=-1},caste={flags={}}}
end
local actor,animal,second=unit(1,10),unit(7,11),unit(8,11)
local preserved_follower=unit(12,11)
animal.following=preserved_follower
local units={[1]=actor,[7]=animal,[8]=second}
local opt={context_pos=pos(0,0),option=vector()}
local state={menu='local',player_control_state='input',reaction_moment={},dungeon_screen={},local_working={type='none'}}
local messages={}
local hands,cart,now=2,false,0
local hand={free_hands=function() return hands end,cart_busy=function() return cart end}
local positions=setmetatable({},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/map_position.lua','t',positions))()
local function factory(kind)
    return {new=function()
        return {kind=kind,source=pos(0,0),dest=pos(0,0),delete=function(self) self.deleted=true end}
    end,is_instance=function(_,option) return option.kind==kind end}
end
local env=setmetatable({},{__index=_G})
env.df={global={adventure=state,game={main_interface={adventure={option_list=opt}}}},
    unit_relationship_type={Draggee='led',Dragger='leader',PetOwner='owner',RiderMount='mount'},
    unit={find=function(id) return units[id] end},ui_advmode_menu={Default='local'},
    dungeon_control_state={PROMPT='prompt'},adventure_game_loop_type={TAKING_INPUT='input'},adventure_work_type={NONE='none'},
    adventure_movement_lead_animalst=factory('lead'),adventure_movement_stop_lead_animalst=factory('stop'),
    adventure_interface_option_list_context_type={DIRECT_CLICK='direct'},unit_action_type={LeadAnimal='lead',StopLeadAnimal='stop'}}
env.dfhack={isMapLoaded=function() return true end,getTickCount=function() return now end,printerr=function() end,
    maps={getTileBlock=function(p) return p.x>=0 and {} or nil end,isTileVisible=function(p) return p.x>=0 end},
    units={isAlive=function(u) return not u.dead end,isTame=function(u) return u.tame end,
        isOpposedToLife=function(u) return u.opposed end,getCasteRaw=function(u) return u.caste end,
        getReadableName=function() return 'tame donkey' end,
        getUnitsInBox=function(_,_,_,_,_,_,predicate)
            local list={};for _,u in ipairs{animal,second} do if predicate(u) then list[#list+1]=u end end;return list
        end}}
local refused=false
local skipped
local gui={simulateInput=function(_,key)
    assert(key=='OPTION1' and opt.open and opt.context=='direct' and #opt.option==1)
    local option=opt.option[0]
    assert(option.animal==animal and option.source.x==actor.pos.x and option.dest.x==animal.pos.x)
    if refused then skipped=option;return end
    opt.open=false
    opt.option:erase(0);option:delete()
    local refs={unit_id=animal.id}
    actor.actions[#actor.actions+1]={id=actor.next_action_id,type=option.kind,data={leadanimal=refs,stopleadanimal=refs}}
    actor.next_action_id=actor.next_action_id+1
    state.player_control_state='submitted'
end}
env.require=function() return gui end
env.reqscript=function(name)
    if name:match('/hands$') then return hand end
    if name:match('/map_position$') then return positions end
    return {show=function(message) if message then messages[#messages+1]=message end end}
end
assert(loadfile('scripts/internal/resident-contracts/lead_animal.lua','t',env))()

local rows={}
env.add_rows(rows,actor,animal.pos)
assert(#rows==2 and rows[1].text=='Lead the tame donkey #7' and rows[2].text=='Lead the tame donkey #8')
rows={}
env.add_rows(rows,actor,animal.pos,{{kind='lead',animal=animal}})
assert(#rows==1 and rows[1].text=='Lead the tame donkey #8')
hands=0
assert(not env.start(actor,animal) and #actor.actions==0)
hands,cart=2,true
assert(not env.start(actor,animal) and #actor.actions==0)
cart=false
actor.flags1.rider=true
assert(not env.start(actor,animal) and #actor.actions==0)
actor.flags1.rider=nil
animal.flags1.ridden=true
assert(not env.start(actor,animal))
animal.flags1.ridden=nil
animal.relationship_ids.owner=99
assert(not env.start(actor,animal))
animal.relationship_ids.owner=actor.id
animal.pos.z=actor.pos.z+1
assert(not env.start(actor,animal))
animal.pos.z=actor.pos.z
refused=true
assert(not env.start(actor,animal) and skipped.deleted and #opt.option==0 and not opt.open)
refused=false

hands=1
assert(env.start(actor,animal) and not env.current(actor) and not env.start(actor,animal))
assert(actor.actions[#actor.actions].type=='lead')
actor.relationship_ids.led,animal.relationship_ids.leader=animal.id,actor.id
state.player_control_state='input'
assert(env.update(actor)==animal and messages[#messages]=='You lead the tame donkey.')
assert(animal.following==preserved_follower and animal.pos.x==11 and actor.pos.x==10)
env.reset() -- Current relationships are serialized by the game.
assert(env.current(actor)==animal and env.update(actor)==animal)
rows={}
env.add_rows(rows,actor,animal.pos,{{kind='stop',animal=animal}})
assert(#rows==0)
env.add_rows(rows,actor,animal.pos,{{kind='stop',animal=second},{kind='lead',animal=animal}})
assert(#rows==1 and rows[1].text=='Stop leading the tame donkey')
rows={};env.add_rows(rows,actor,actor.pos)
assert(#rows==1 and rows[1].text=='Stop leading the tame donkey')
rows[1].run()
assert(actor.actions[#actor.actions].type=='stop')
actor.relationship_ids.led,animal.relationship_ids.leader=-1,-1
state.player_control_state='input'
assert(not env.update(actor) and messages[#messages]=='You stop leading the tame donkey.')
assert(animal.following==preserved_follower)

actor.relationship_ids.led,animal.relationship_ids.leader=animal.id,actor.id
assert(env.update(actor)==animal)
animal.dead=true
assert(not env.update(actor) and actor.relationship_ids.led==-1 and animal.relationship_ids.leader==-1)
assert(messages[#messages]=='You lost your hold on the tame donkey.')
animal.dead=false
actor.relationship_ids.led,animal.relationship_ids.leader=animal.id,actor.id
assert(env.update(actor)==animal)
units[animal.id]=nil
assert(not env.update(actor) and actor.relationship_ids.led==-1)
units[animal.id]=animal
env.reset()
actor.relationship_ids.led=999
assert(not env.update(actor) and actor.relationship_ids.led==-1)
print('Native lead/release actions, exact-animal deduplication, hand constraints, and lost/dead cleanup passed.')
