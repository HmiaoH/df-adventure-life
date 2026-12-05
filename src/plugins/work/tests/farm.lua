local function pos(x,y,z) return {x=x,y=y,z=z or 2} end
local function key(p) return ('%d/%d/%d'):format(p.x,p.y,p.z) end
local function item_pos(p)
    local v=pos(p.x,p.y,p.z)
    function v:assign(q) self.x,self.y,self.z=q.x,q.y,q.z end
    return v
end
local function copy(t)
    if type(t)~='table' then return t end
    local clone={}
    for k,v in pairs(t) do clone[k]=copy(v) end
    return clone
end

local map={region_x=100,region_y=50,region_z=40}
local globals={cur_year=12,cur_year_tick=100,world={map=map}}
local actor={id=91,pos=pos(1,1),counters={stunned=0,unconscious=0,webbed=0,suffocation=0},
    status2={limbs_grasp_count=2},job={},inventory={}}
local mob
local tiles,plots,plots_by_id,items,serial={}, {}, {}, {}, 0
local state,unremovable
local block={items={},block_events={}}
local soil,stone,wall=1,2,3
local SEEDS,PLANT,BAR,BOULDER=0,1,2,3
local FARM,POTASH,MUD=0,7,8
local function add_tile(p,kind,subterranean)
    tiles[key(p)]={kind=kind,designation={flow_size=0,subterranean=subterranean},occupancy={}}
    return tiles[key(p)]
end
local area=add_tile(pos(1,1),soil)
area.occupancy.unit=true
add_tile(pos(2,1),soil)
add_tile(pos(3,1),soil)
add_tile(pos(2,2),stone)
add_tile(pos(3,2),wall)
add_tile(pos(4,1),soil,true)
add_tile(pos(5,1),soil)
add_tile(pos(6,1),soil)
add_tile(pos(7,1),soil)

local function raw(index,flags)
    return {index=index,growdur=3,flags=flags,material_defs={type={seed=422,basic_mat=419},idx={seed=index,basic_mat=index}}}
end
local summer=raw(9,{SUMMER=true,BIOME_GRASSLAND_TEMPERATE=true})
local spring=raw(10,{SPRING=true,BIOME_GRASSLAND_TEMPERATE=true})
local underground=raw(11,{SPRING=true,BIOME_SUBTERRANEAN_WATER=true,[1]=true})
local plants={[9]=summer,[10]=spring,[11]=underground}
local function new_item(t,mt,mi,count)
    serial=serial+1
    local it={id=serial,t=t,mt=mt,mi=mi,mat_index=mi,grow_counter=0,count=count,pos=item_pos(actor.pos),flags={on_ground=true}}
    items[it.id]=it
    block.items[#block.items+1]=it.id
    function it:getType() return self.t end
    function it:getActualMaterial() return self.mt end
    function it:getActualMaterialIndex() return self.mi end
    function it:getStackSize() return self.count end
    function it:setStackSize(n) self.count=n end
    function it:splitStack(n)
        self.count=self.count-n
        return new_item(self.t,self.mt,self.mi,n)
    end
    function it:categorize() end
    return it
end

local function detach(it)
    if it.flags.in_building then return false end
    if it.plot then
        for i,slot in ipairs(it.plot.contained_items) do
            if slot.item==it then table.remove(it.plot.contained_items,i);break end
        end
        it.plot=nil
    end
    return true
end
local function remove(it)
    if it==unremovable or not detach(it) then return false end
    it.flags.on_ground,it.flags.removed=false,true
    return true
end
local function build(spec)
    assert(#spec.items==0 and spec.full_rectangle)
    serial=serial+1
    local plot={id=serial,z=spec.pos.z,jobs={[0]={}},contained_items={},plant_id={},stage=0,current_fertilization=0,
        x1=spec.pos.x,y1=spec.pos.y,x2=spec.pos.x+spec.width-1,y2=spec.pos.y+spec.height-1}
    plots_by_id[serial]=plot
    function plot:getType() return FARM end
    function plot:getMaxBuildStage() return 3 end
    function plot:getBuildStage() return self.stage end
    function plot:setBuildStage(n) self.stage=n end
    for x=spec.pos.x,spec.pos.x+spec.width-1 do
        for y=spec.pos.y,spec.pos.y+spec.height-1 do plots[key(pos(x,y,spec.pos.z))]=plot end
    end
    return plot
end

local libs={}
local env=setmetatable({
    df={global=globals,building_type={FarmPlot=FARM},item_type={SEEDS=SEEDS,PLANT=PLANT,BAR=BAR},
        tiletype_material={SOIL=soil,STONE=stone},tiletype_shape={FLOOR=1},
        tiletype={attrs={[soil]={material=soil,shape=1},[stone]={material=stone,shape=1},[wall]={material=stone,shape=2}}},
        building_item_role_type={PERM=2},job_skill={PLANT=0},
        plant_raw_flags={[0]='BIOME_GRASSLAND_TEMPERATE',[1]='BIOME_SUBTERRANEAN_WATER',_last_item=1},
        block_square_event_material_spatterst={is_instance=function(_,e) return e.spatter end},
        item={find=function(id) return items[id] end},
        building={find=function(id) return plots_by_id[id] end}},
    dfhack={
        isMapLoaded=function() return true end,
        maps={getTileBlock=function(p) return tiles[key(p)] and block end,
            getTileType=function(p) return tiles[key(p)] and tiles[key(p)].kind end,
            getTileFlags=function(p)
                local t=tiles[key(p)];if t then return t.designation,t.occupancy end
            end},
        world={getAdventurer=function() return actor end},
        matinfo={find=function(s) return {type=s=='MUD' and MUD or POTASH,index=-1} end,
            decode=function(it) return {type=it.mt,index=it.mi,plant=plants[it.mi]} end},
        units={getUnitsInBox=function(_,_,_,_,_,_,filter) return mob and filter(mob) and {mob} or {} end,
            isDead=function() return false end,getEffectiveSkill=function() return 3 end},
        buildings={findAtTile=function(p) return plots[key(p)] end,
            completeBuild=function(plot) plot.max_fertilization=1 end,
            deconstruct=function(plot)
                assert(plot.stage==0)
                for k,p in pairs(plots) do if p==plot then plots[k]=nil end end
                plots_by_id[plot.id]=nil
                return true
            end},
        job={removeJob=function() return true end},
        items={getOwner=function(it) return it.owner end,
            getContainedItems=function(it) return it.contains or {} end,
            getReadableDescription=function(it) return tostring(it.id) end,
            createItem=function(_,t,_,mt,mi) return {new_item(t,mt,mi,1)} end,
            moveToBuilding=function(it,plot,role)
                assert(role==2 and not it.flags.in_building)
                it.plot,it.flags.on_ground,it.flags.in_building=plot,false,true
                table.insert(plot.contained_items,{item=it})
                return true
            end,
            moveToGround=function(it,p)
                if not detach(it) then return false end
                it.pos:assign(p)
                it.flags.on_ground=true
                return true
            end,
            remove=remove},
        persistent={getWorldData=function(_,default) return state and copy(state) or default end,
            saveWorldData=function(_,s) state=copy(s) end}},
    require=function() return {constructBuilding=build} end,
    reqscript=function(name)
        local key=name:match('[^/]+$')
        if key=='trade' then return {inventory=function(a) return a.inventory end} end
        if key=='world_time' then return {now=function() return globals.cur_year*403200+globals.cur_year_tick end} end
        if key=='feedback' or key=='structure_ledger' then return {} end
        return libs[key]
    end,
},{__index=_G})
for _,name in ipairs{'calendar','crop_calendar','map_position'} do
    local lib=setmetatable({},{__index=env})
    assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',lib))()
    libs[name]=lib
end
assert(loadfile('scripts/internal/resident-contracts/farm.lua','t',env))()
local farm=env

local a,b,c,mud=pos(1,1),pos(2,1),pos(3,1),pos(2,2)
assert(farm.validate_site(actor,a), 'the adventurer can construct a farm underfoot')
mob={id=92}
assert(farm.validate_site(actor,a), 'a creature does not block placement of a passable farm plot')
mob=nil
assert(not farm.validate_site(actor,mud) and not farm.validate_site(actor,pos(3,2)))
block.block_events={{spatter=true,mat_type=MUD,mat_index=-1,amount={[2]={[2]=7}}}}
assert(farm.validate_site(actor,mud), 'irrigation on stone qualifies as farmland')
local plot=assert(farm.construct(actor,a,2,1))
assert(plot:getBuildStage()==3 and plot.plant_id[0]==-1)
assert(farm.at(actor,b)==plot and not farm.at(actor,c))
actor.pos=c
assert(farm.at(actor,b)==plot)
actor.pos=pos(4,1)
assert(not farm.at(actor,b))
actor.pos=a

local spring_seed=new_item(SEEDS,422,spring.index,2)
local summer_seed=new_item(SEEDS,422,summer.index,1)
local cave_seed=new_item(SEEDS,422,underground.index,1)
local potash=new_item(BAR,POTASH,-1,2)
local fake=new_item(BOULDER,POTASH,-1,1)
local other=new_item(BAR,POTASH,-1,1)
other.owner={id=92}
local rows=farm.choices(actor,b,'plant')
assert(#rows==1 and rows[1].id==spring_seed.id)
assert(not farm.perform(actor,b,'plant',summer_seed.id) and not farm.perform(actor,b,'plant',cave_seed.id))
assert(farm.perform(actor,b,'plant',spring_seed.id) and spring_seed.count==1)
local seed=plot.contained_items[1].item
assert(seed.pos.x==b.x and seed.flags.in_building and seed.count==1)
assert(not farm.perform(actor,b,'plant',spring_seed.id) and not farm.perform(actor,b,'harvest'))
assert(farm.actions(actor,b)[1].id=='uproot')
assert(not farm.perform(actor,b,'fertilize',fake.id) and not farm.perform(actor,b,'fertilize',other.id))
assert(farm.perform(actor,b,'fertilize',potash.id) and potash.count==1 and plot.current_fertilization==1)
assert(not farm.perform(actor,b,'fertilize',potash.id) and potash.count==1)

farm.reset()
farm.update()
assert(seed.grow_counter==0 and state.seeds[tostring(seed.id)])
globals.cur_year_tick=200
farm.update()
assert(seed.grow_counter==1)
seed.grow_counter=400 -- The engine may advance this while the local map is unloaded.
farm.reset()
farm.update()
assert(seed.grow_counter==1 and state.seeds[tostring(seed.id)].state=='sown'
    and not state.seeds[tostring(seed.id)].produce and plot.contained_items[1].item==seed,
    'a native seed counter ahead of the world calendar cannot create produce early')
state.seeds[tostring(seed.id)].sown_native=-50 -- A previously saved clock offset is not a calendar date.
globals.cur_season,globals.cur_season_tick=0,15
farm.reset()
farm.update()
assert(state.seeds[tostring(seed.id)].sown_native==12*403200+50 and seed.grow_counter==1
    and state.seeds[tostring(seed.id)].state=='sown',
    'migration must restore the projected sowing date without using the second clock result')
globals.cur_season,globals.cur_season_tick=nil,nil
unremovable=seed
globals.cur_year_tick=400
farm.update()
assert(#plot.contained_items==1 and plot.contained_items[1].item==seed and seed.flags.in_building,
    'a failed seed retirement must not leave duplicate produce')
unremovable=nil
globals.cur_year_tick=500
farm.update()
assert(#plot.contained_items==0)
local record=assert(state.seeds[tostring(seed.id)])
local crop=assert(items[record.produce])
assert(record.state=='ready' and crop:getType()==PLANT and crop:getStackSize()==4)
assert(crop.flags.on_ground and key(crop.pos)==key(b))
assert(#farm.actions(actor,b)==0 and not farm.perform(actor,b,'harvest'))
assert(not farm.perform(actor,b,'plant',spring_seed.id))
farm.reset()
farm.update()
assert(state.seeds[tostring(seed.id)].produce==crop.id, 'cold load keeps the same produce')
crop.flags.on_ground=false -- Native get takes the physical item in-game.
globals.cur_year_tick=600
farm.update()
assert(not next(state.seeds) and farm.actions(actor,b)[1].id=='plant')

globals.cur_year_tick=100700
assert(farm.perform(actor,b,'plant',spring_seed.id))
assert(spring_seed.flags.in_building)
globals.cur_year_tick=100800
farm.update()
assert(not next(state.seeds) and not next(state.fertilized) and plot.current_fertilization==0)
assert(spring_seed.flags.removed and #plot.contained_items==0)
assert(farm.perform(actor,b,'plant',summer_seed.id))
assert(farm.actions(actor,b)[1].id=='uproot' and farm.perform(actor,b,'uproot'))
assert(summer_seed.flags.removed and not next(state.seeds) and not farm.perform(actor,b,'uproot'))

do
    -- The player path creates the native plot once and walks stages 0..3.
    local p1,p2=pos(5,1),pos(6,1)
    local job={total=36,remaining=36,w=2,h=1,noticed_stage=-1,state='active',recipe='farm_plot'}
    farm.reset()
    assert(farm.advance_plot(job,actor,p1,12))
    local plot=plots[key(p1)]
    assert(plot and plot.stage==1 and job.structure==plot.id and job.remaining==24)
    assert(farm.advance_plot(job,actor,p1,0) and plot.stage==1,
        'stopping and continuing must not reset the visible stage')
    assert(farm.advance_plot(job,actor,p1,12) and plot.stage==2 and job.remaining==12)
    assert(farm.advance_plot(job,actor,p1,12) and job.remaining==0 and plot.stage==3 and not job.structure)
    assert(plot.max_fertilization==1 and plot.plant_id[0]==-1)
end
do
    -- Cancelling deconstructs the unfinished plot at stage zero.
    local p=pos(7,1)
    local job={total=36,remaining=36,w=1,h=1,noticed_stage=-1,state='active',recipe='farm_plot',
        target=libs.map_position.absolute(p)}
    assert(farm.advance_plot(job,actor,p,12))
    local plot=plots[key(p)]
    assert(plot and plot.stage==1 and job.structure==plot.id)
    assert(farm.release_plot(job) and job.structure==nil and not plots[key(p)] and not plots_by_id[plot.id])
end
print('Farm plots: native placement, real inputs, seasonal growth, fertilization, harvest, retry cleanup, staged construction and cancellation passed.')
