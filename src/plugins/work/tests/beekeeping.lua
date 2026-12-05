local function vector(values)
    return setmetatable({}, {__len=function() return #values end,__index=function(_,i) return values[i+1] end,
        __ipairs=function() return function(_,i)
            i=i+1
            if values[i+1] then return i,values[i+1] end
        end,nil,-1 end})
end

local function pos(x,y) return {x=x,y=y,z=5} end
local function key(p) return ('%d/%d/%d'):format(p.x,p.y,p.z) end
local function copy(value)
    if type(value)~='table' then return value end
    local out={}
    for k,v in pairs(value) do out[k]=copy(v) end
    return out
end

local TOOL,VERMIN,LIQUID=1,2,3
local JUG,COMB,HIVE_ITEM=1,2,3
local PERM,TEMP=2,0
local HIVE,BEES,ANTS=20,5,6
local PRODUCT_PERIOD,SPLIT_PERIOD=201600,100800
local material_type,jelly_type=19,20
local items,hives,sites={}, {}, {}
local block={items={}}
local actor={id=12,pos=pos(10,20),inventory={},counters={unconscious=0,stunned=0,webbed=0,suffocation=0},
    status2={limbs_grasp_count=2},job={}}
local wild={race=BEES,pos=pos(11,20),amount=15000,visible=true,flags={is_colony=true,triggerable=true}}
local ant={race=ANTS,pos=pos(10,21),amount=20000,visible=true,flags={is_colony=true,triggerable=true}}
local raws={[BEES]={flags={ARTIFICIAL_HIVEABLE=true},hive_product={
    item_type=vector{TOOL,LIQUID},item_subtype=vector{COMB,-1},number=vector{1,1},time=vector{PRODUCT_PERIOD,PRODUCT_PERIOD},
    material={mat_type=vector{material_type,jelly_type},mat_index=vector{BEES,BEES}}}},[ANTS]={flags={}}}
local globals={cur_year=50,cur_year_tick=5,world={map={region_x=30,region_y=51,region_z=10},
    event={vermin_colonies={wild,ant}},raws={creatures={all=raws}},buildings={other={HIVE=hives}}}}
local state,fail_remove
local serial=0
local function item(typ,sub,mt,mi)
    serial=serial+1
    local it={id=serial,t=typ,sub=sub,mt=mt,mi=mi,count=1,pos=actor.pos,flags={},children={}}
    items[serial]=it
    function it:getType() return self.t end
    function it:getSubtype() return self.sub end
    function it:getMaterial() return self.mt end
    function it:getMaterialIndex() return self.mi end
    function it:getStackSize() return self.count end
    function it:setStackSize(n) self.count=n end
    return it
end

local function erase(list,predicate)
    for i,obj in ipairs(list) do
        if predicate(obj) then table.remove(list,i);return end
    end
end

local function detach(it)
    if it.flags.in_building then return false end
    if it.building then
        erase(it.building.contained_items,function(slot) return slot.item==it end)
        it.building=nil
    end
    if it.container then
        erase(it.container.children,function(child) return child==it end)
        it.container=nil
    end
    erase(actor.inventory,function(inv) return inv==it end)
    it.flags.on_ground,it.flags.removed=false,false
    return true
end

local function building(it,hive,role,forced)
    if not detach(it) then return false end
    hive.contained_items[#hive.contained_items+1]={item=it,use_mode=role}
    it.building,it.flags.in_building=hive,forced or role==PERM
    return true
end

local function hive(p)
    serial=serial+1
    local b={id=serial,centerx=p.x,centery=p.y,z=p.z,activity_timer=0,split_timer=0,hive_flags={},jobs={},contained_items={}}
    function b:getType() return HIVE end
    function b:getBuildStage() return 1 end
    function b:getMaxBuildStage() return 1 end
    function b:updateAction()
        assert(not self.hive_flags.do_install and not self.hive_flags.do_gather)
        self.activity_timer=self.activity_timer+1
        if not self.hive_flags.ready_split then self.split_timer=self.split_timer+1 end
        if self.split_timer==SPLIT_PERIOD then self.split_timer=0;self.hive_flags.ready_split=true end
        if self.activity_timer==PRODUCT_PERIOD then
            assert(building(item(TOOL,COMB,material_type,BEES),self,TEMP,true))
            assert(building(item(LIQUID,-1,jelly_type,BEES),self,TEMP,true))
        end
    end
    hives[#hives+1],sites[key(p)]=b,b
    building(item(TOOL,HIVE_ITEM,0,1),b,PERM,true)
    return b
end

local parent_pos,child_pos=pos(9,20),pos(9,21)
local parent,child=hive(parent_pos),hive(child_pos)
local messages={}
local env=setmetatable({
    df={global=globals,item_type={TOOL=TOOL,VERMIN=VERMIN,LIQUID_MISC=LIQUID},building_type={Hive=HIVE},
        building_item_role_type={PERM=PERM,TEMP=TEMP},item={find=function(id) return items[id] end}},
    dfhack={
        isMapLoaded=function() return true end,
        maps={getTileFlags=function() return {hidden=false} end,isTileVisible=function() return true end,
            canWalkBetween=function() return true end,getTileBlock=function() return block end},
        world={getAdventurer=function() return actor end},
        matinfo={decode=function(mt) if mt==jelly_type then return {getToken=function() return 'CREATURE:HONEY_BEE:ROYAL_JELLY' end} end end},
        units={isDead=function() return false end},
        buildings={findAtTile=function(p) return sites[key(p)] end,markedForRemoval=function() return false end},
        items={getOwner=function(it) return it.owner end,getContainedItems=function(it) return it.children end,
            findSubtype=function(token) return token=='TOOL:ITEM_TOOL_JUG' and JUG or COMB end,
            getReadableDescription=function(it) return tostring(it.id) end,
            createItem=function(_,typ,sub,race,caste,no_floor)
                assert(typ==VERMIN and no_floor)
                local it=item(typ,sub,race,caste)
                it.race,it.caste=race,caste
                return {it}
            end,moveToBuilding=building,moveToInventory=function(it,a)
                if not detach(it) then return false end
                a.inventory[#a.inventory+1]=it
                return true
            end, moveToContainer=function(it,c)
                if not detach(it) then return false end
                c.children[#c.children+1],it.container=it,c
                return true
            end,moveToGround=function(it,p)
                if not detach(it) then return false end
                it.pos,it.flags.on_ground=p,true
                block.items[#block.items+1]=it.id
                return true
            end,remove=function(it)
                if it==fail_remove or not detach(it) then return false end
                it.flags.removed=true
                return true
            end},persistent={getWorldData=function(_,default) return copy(state or default) end,
            saveWorldData=function(_,value) state=copy(value) end}},
    reqscript=function(path)
        if path:match('/trade$') then return {inventory=function(a) return a.inventory end} end
        if path:match('/hands$') then return {cart_busy=function(a) return a.busy end} end
        return {show=function(msg) messages[#messages+1]=msg end}
    end,
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/beekeeping.lua','t',env))()
local bee=env

assert(not bee.collect(actor,ant.pos))
actor.busy=true
assert(not bee.collect(actor,wild.pos) and wild.amount==15000)
actor.busy=false
assert(bee.collect(actor,wild.pos) and wild.amount==0)
assert(not bee.collect(actor,wild.pos) and #actor.inventory==1)
local parent_bees=actor.inventory[1]
assert(parent_bees:getStackSize()==15000)
local rows,child_page={}
bee.add_rows(rows,actor,parent_pos,function(options) child_page=options end,function() end)
assert(rows[1].text=='Tend this hive')
rows[1].run()
assert(child_page[1].text=='Install bee colony')
child_page[1].run()
child_page[1].run()
assert(messages[#messages]=='You installed the bee colony.' and #parent.contained_items==2 and #actor.inventory==0)
assert(not bee.install(actor,parent_pos,parent_bees.id) and not bee.split(actor,parent_pos))
bee.reset()
bee.update()
globals.cur_year_tick=5+SPLIT_PERIOD-1
bee.update()
assert(not parent.hive_flags.ready_split)
globals.cur_year_tick=5+SPLIT_PERIOD
bee.update()
assert(parent.hive_flags.ready_split and #parent.contained_items==2)
assert(bee.split(actor,parent_pos) and #actor.inventory==1)
local child_bees=actor.inventory[1]
assert(child_bees.id~=parent_bees.id and child_bees.count==parent_bees.count and #parent.contained_items==2)
assert(not bee.split(actor,parent_pos))
assert(bee.install(actor,child_pos,child_bees.id))
globals.cur_year_tick=5+PRODUCT_PERIOD-1
bee.update()
assert(#parent.contained_items==2 and #child.contained_items==2)
globals.cur_year_tick=5+PRODUCT_PERIOD
bee.update()
assert(#parent.contained_items==4 and #child.contained_items==2 and child.hive_flags.ready_split)
local jug=item(TOOL,JUG,-1,0)
actor.inventory[#actor.inventory+1]=jug
local filled=item(TOOL,JUG,-1,0)
filled.children[1]=item(LIQUID,-1,jelly_type,BEES)
actor.inventory[#actor.inventory+1]=filled
assert(not bee.harvest(actor,parent_pos,filled.id))
fail_remove=parent_bees
assert(not bee.harvest(actor,parent_pos,jug.id))
assert(#jug.children==0 and #parent.contained_items==4,'an interrupted harvest must return both native products')
fail_remove=nil
assert(bee.harvest(actor,parent_pos,jug.id) and #jug.children==1 and #parent.contained_items==1)
assert(not bee.harvest(actor,parent_pos,jug.id) and parent_bees.flags.removed)
assert(bee.split(actor,child_pos))
local refill=actor.inventory[#actor.inventory]
assert(bee.install(actor,parent_pos,refill.id) and #parent.contained_items==2 and #child.contained_items==2)
assert(state.hives[tostring(parent.id)].bees==refill.id)
print('Beekeeping: wild collection, native deadlines, split, empty jug harvest, rollback, and repopulation passed.')

local existing_pos=pos(11,21)
local existing=hive(existing_pos)
local native_swarm=item(VERMIN,-1,BEES,-1)
native_swarm.race,native_swarm.caste,native_swarm.count=BEES,-1,14000
building(native_swarm,existing,PERM,true)
existing.activity_timer,existing.split_timer=PRODUCT_PERIOD-2400,SPLIT_PERIOD-1200
rows={}
bee.add_rows(rows,actor,existing_pos,function(options) child_page=options end,function() end)
assert(state.hives[tostring(existing.id)]==nil)
rows[1].run()
assert(state.hives[tostring(existing.id)].bees==native_swarm.id)
assert(child_page[1].text=='Check hive products' and child_page[2].text=='Check colony growth')
child_page[1].run()
assert(messages[#messages]=='Honeycomb and royal jelly should be ready in about 2 days.')
child_page[2].run()
assert(messages[#messages]=='This colony should be ready to split in about a day.')
globals.cur_year_tick=globals.cur_year_tick+1200
bee.update()
assert(existing.hive_flags.ready_split and #existing.contained_items==2)
globals.cur_year_tick=globals.cur_year_tick+1200
bee.update()
assert(#existing.contained_items==4)
print('Beekeeping: native existing colonies register their current timers and report remaining days.')

