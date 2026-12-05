local function vec(values)
    return setmetatable({values=values or {}},{
        __len=function(t) return #t.values end,
        __index=function(t,k)
            if type(k)=='number' then return t.values[k+1] end
            if k=='insert' then return function(self,_,v) self.values[#self.values+1]=v end end
            if k=='resize' then return function(self,n) self.values={};for i=1,n do self.values[i]={} end end end
            if k=='assign' then return function(self,source) self.values={table.unpack(source.values)} end end
        end,
        __newindex=function(t,k,v) t.values[k+1]=v end,
        __ipairs=function(t)
            return function(v,i) i=i+1;if v[i]~=nil then return i,v[i] end end,t,-1
        end,
    })
end
local function p(x,y,z) return {x=x,y=y,z=z or 1} end
local function at(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end
local I={BUCKET='bucket',TOOL='tool',WEAPON='weapon',EGG='egg',CORPSEPIECE='fiber',LIQUID_MISC='milk'}
local actor={id=1,pos=p(5,5),flags1={},flags2={},dungeon_control='prompt',job={},items={},
    counters={unconscious=0,stunned=0,webbed=0,suffocation=0},status2={limbs_grasp_count=2}}
local function item(id,kind,name)
    return {id=id,kind=kind,name=name,flags={},specific_refs={},contents={},world_data_id=-1,
        getType=function(self) return self.kind end,getSubtype=function(self) return self.subtype or 0 end,
        getSharpness=function(self) return self.sharpness or 5000 end,getVolume=function() return 150 end}
end
local animal={id=2,pos=p(6,5),race=1,caste=0,flags1={},flags2={},relationship_ids={owner=-1},adult=true,tame=true,milkable=true,
    appearance={bp_modifiers=vec{300,299}},body={components={body_part_status=vec{{},{}}}}}
local other={id=3,pos=p(6,5),race=1,caste=0,flags1={},flags2={},relationship_ids={owner=-1},adult=true,tame=true,milkable=true}
local stock={hair={type=21,index=1,material={flags={YARN=true}}},milk={type=22,index=1,material={flags={}}}}
local body={body_parts=vec{{relsize=30,layers=vec{{tissue_id=0,layer_id=0}}},{relsize=40,layers=vec{{tissue_id=0,layer_id=1}}}},layer_part=vec{0,1}}
local caste={flags={COMMON_DOMESTIC=true},misc={milkable=20000},extracts={milkable_mat=22,milkable_matidx=1},body_info=body,
    shearable_tissue_layer=vec{{length=300,bp_modifiers_idx=vec{0,1},part_idx=vec{0,1},layer_idx=vec{0,0}}}}
local raw={tissue=vec{{mat_type=21,mat_index=1}}}
local nestbox={id=8,pos=p(5,6),contained_items={},getType=function() return 'nest' end,
    getBuildStage=function() return 1 end,getMaxBuildStage=function() return 1 end}
local book={}
local env=setmetatable({},{__index=_G})
local animal_items,made,messages={}, {}, {}
local fail_container,holding=false,false
local held,leading,free={},nil,2
local state={menu='local',player_control_state='input',reaction_moment={},local_working={type='none'}}
env.df={item_type=I,global={adventure=state},misc_trait_type={MilkCounter='milk'},unit_relationship_type={PetOwner='owner'},
    dungeon_control_state={PROMPT='prompt'},ui_advmode_menu={Default='local'},adventure_game_loop_type={TAKING_INPUT='input'},
    adventure_work_type={NONE='none'},building_type={NestBox='nest',Door='door'},building_item_role_type={TEMP=1},
    tile_building_occ={Dynamic=1,Impassable=2,Well=3},tiletype={attrs={[0]={shape=0}}},tiletype_shape={attrs={[0]={walkable=true}}},
    creature_raw={find=function() return raw end},corpse_material_type={HairWool='hair',Yarn='yarn'},
    item={find=function(id) return animal_items[id] end},unit={find=function(id) return id==animal.id and animal or id==other.id and other end}}

env.dfhack={isMapLoaded=function() return true end,world={isAdventureMode=function() return true end},printerr=function() end,
    matinfo={decode=function(kind) if kind==21 then return stock.hair elseif kind==22 then return stock.milk end end},
    maps={getTileBlock=function() return {items={}} end,isTileVisible=function() return true end,
        getTileFlags=function() return {},{building=0} end,getTileType=function() return 0 end},
    buildings={findAtTile=function(pos) if at(pos,nestbox.pos) then return nestbox end end,markedForRemoval=function() return false end},
    units={isDead=function(u) return u.dead end,isAlive=function(u) return not u.dead end,isAdult=function(u) return u.adult end,
        isMilkable=function(u) return u.milkable end,isPet=function(u) return u.relationship_ids.owner>=0 end,
        isTame=function(u) return u.tame end,isMarkedForSlaughter=function(u) return u.slaughter end,
        isOpposedToLife=function() return false end,getCasteRaw=function() return caste end,getReadableName=function() return 'ewe' end,
        getUnitsInBox=function(x,y,z,_,_,_,predicate)
            local result={};for _,u in ipairs{animal,other} do if at(u.pos,p(x,y,z)) and predicate(u) then result[#result+1]=u end end
            return result
        end,
        getMiscTrait=function(u,_,create) if create and not u.trait then u.trait={value=0} end;return u.trait end},
    items={getOwner=function(it) return it.owner end,getReadableDescription=function(it) return it.name end,
        getContainedItems=function(it) return it.contents end,getCapacity=function(it) return it.capacity or 6000 end,
        getSubtypeDef=function(_,subtype)
            local id=subtype==3 and 'ITEM_TOOL_SWORD_SHORT' or 'ITEM_TOOL_KNIFE_CARVING'
            return {id=id,skill_melee=1,skill_ranged=-1,attacks=vec{{edged=true}}}
        end,
        createItem=function(u,kind,_,mt,mi)
            local it=item(100+#made,kind,kind);made[#made+1]=it
            it.pos=u.pos;it.flags.on_ground=true;it.mt,it.mi=mt,mi
            it.material_amount,it.corpse_flags,it.largest_tissue,it.largest_unrottable_tissue={},{},{},{}
            it.body={body_part_relsize=vec(),bp_modifiers=vec(),components={body_part_status=vec(),layer_status=vec()}}
            it.categorize=function(self,state) self.categorized=state end
            return {it}
        end,
        moveToGround=function(it,pos)
            for i,entry in ipairs(nestbox.contained_items) do
                if entry.item==it then table.remove(nestbox.contained_items,i);break end
            end
            it.pos,it.flags.on_ground=pos,true
            return true
        end,
        moveToContainer=function(it,bucket)
            if fail_container then return false end
            bucket.contents[#bucket.contents+1]=it;it.flags.on_ground=false;return true
        end,
        remove=function(it) it.flags.removed=true;return true end},
}
env.reqscript=function(name)
    if name:find('hands') then return {cart_busy=function() return holding end,
        free_hands=function() return free end,led_animal=function() return leading end,
        held_items=function() return held end} end
    if name:find('feedback') then return {show=function(text) messages[#messages+1]=text end} end
    if name:find('world_items') then return {inventory=function(u) return u.items end} end
    if name:find('map_position') then return {} end
    if name:find('workshop_artwork') then return {} end
    if name:find('workshop_rules') or name:find('livestock_access') then
        local module=setmetatable({},{__index=env})
        assert(loadfile('scripts/'..name..'.lua','t',module))()
        return module
    end
    return {get_book=function() return book end}
end
env.require=function(name) assert(name=='json');return {} end
env.df.job_skill={}
assert(loadfile('scripts/internal/resident-contracts/husbandry.lua','t',env))()

local bucket,knife=item(31,I.BUCKET,'oak bucket'),item(32,I.TOOL,'iron carving knife')
actor.items={bucket,knife}
local choices
local function offered()
    local rows={}
    env.add_rows(rows,actor,animal.pos,function(options) choices=options end,function() end)
    return rows
end
assert(#offered()==0,'stored tools do not qualify until held')
bucket.flags.on_ground=true
assert(#offered()==0,'an empty bucket on the ground does not qualify')
bucket.flags.on_ground=false
held={bucket,knife}
bucket.capacity=149
local rows=offered()
assert(#rows==2 and rows[1].text=='Shear the ewe #2')
bucket.capacity=150
bucket.contents={item(33,I.LIQUID_MISC,'water')}
assert(#offered()==2 and not env.milk(actor,animal,bucket.id))
bucket.contents={}
knife.subtype=3
assert(#offered()==2 and not env.shear(actor,animal,knife.id),'a sword is not a knife or dagger')
knife.subtype=0
knife.sharpness=0
assert(#offered()==2 and not env.shear(actor,animal,knife.id))
knife.sharpness=nil
leading,free=animal,0
assert(#offered()==0)
leading,free=nil,0
rows=offered()
assert(#rows==4 and rows[1].text=='Milk the ewe #2' and rows[4].text=='Shear the ewe #3')
rows[1].run()
assert(#choices==1 and choices[1].text=='oak bucket')
held={knife}
choices[1].run()
assert(#made==0 and messages[#messages]=='Hold an empty bucket large enough for the milk.')
held={bucket,knife}
animal.relationship_ids.owner=9
assert(not env.milk(actor,animal,bucket.id))
animal.relationship_ids.owner=actor.id
fail_container=true
assert(not env.milk(actor,animal,bucket.id) and not animal.trait and made[1].flags.removed)
fail_container=false
assert(env.milk(actor,animal,bucket.id) and animal.trait.value==20000)
assert(bucket.contents[1]==made[2] and made[2].mt==22 and #bucket.contents==1)
assert(not env.milk(actor,animal,bucket.id))

holding=true
assert(not env.shear(actor,animal,knife.id))
holding=false
assert(env.shear(actor,animal,knife.id) and not knife.flags.removed and animal.appearance.bp_modifiers[0]==0)
local wool=made[3]
assert(wool.mt==21 and wool.flags.on_ground and wool.corpse_flags.hair_wool and wool.corpse_flags.yarn)
assert(not wool.body.components.body_part_status[0].missing and wool.body.components.body_part_status[1].missing)
assert(not wool.body.components.layer_status[0].gone and wool.body.components.layer_status[1].gone)
assert(not env.shear(actor,animal,knife.id) and animal.appearance.bp_modifiers[1]==299)
animal.pos=p(6,5,2)
assert(not env.shear(actor,animal,knife.id))

local egg=item(42,I.EGG,'hen eggs [3]')
nestbox.contained_items[1]={item=egg,use_mode=1}
assert(env.collect_eggs(actor,nestbox.pos,nestbox.id,egg.id) and egg.flags.on_ground and at(egg.pos,actor.pos))
assert(not env.collect_eggs(actor,nestbox.pos,nestbox.id,egg.id))
print('Live sheep anatomy, owned stock, gear, native cooldown, rollback and existing egg transfer passed.')
