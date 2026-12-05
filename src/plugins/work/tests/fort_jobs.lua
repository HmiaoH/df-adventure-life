local function coords(x,y,z)
    return {x=x,y=y or 10,z=z or 0,assign=function(self,p) self.x,self.y,self.z=p.x,p.y,p.z end}
end
local function key(p) return ('%d/%d/%d'):format(p.x,p.y,p.z) end
local function vector()
    local values={}
    return setmetatable({insert=function(_,where,value) assert(where=='#'); values[#values+1]=value end,
        erase=function(_,index) table.remove(values,index+1) end},
        {__len=function() return #values end, __index=function(_,i) return values[i+1] end,
            __ipairs=function() return function(_,i) i=i+1; if values[i+1] then return i,values[i+1] end end,nil,-1 end})
end

local I={WOOD=1,BOULDER=2,BLOCKS=3,BED=4,GOBLET=5,FIGURINE=6,STATUE=7,SKIN_TANNED=8,ROUGH=9,CHAIR=10,TABLE=11,DOOR=12,BOX=13,
    CABINET=14,COFFIN=15,SLAB=16,WEAPONRACK=17,ARMORSTAND=18,TOOL=19,TRAPPARTS=20,WEAPON=21,FISH_RAW=22}
local B={Construction=1,Workshop=2,Bed=3,Chair=4,Table=5,Door=6,Box=7,Cabinet=8,Coffin=9,Statue=10,Slab=11,Weaponrack=12,Armorstand=13,FarmPlot=14}
local W={Carpenters=1,Masons=2,Craftsdwarfs=3,Mechanics=4,Leatherworks=5,Jewelers=6,Still=7,Custom=8}
local S={WOODCUTTING=1,AXE=2,CARPENTRY=3,MASONRY=4,MINING=5,STONECRAFT=6,WOODCRAFT=7,CARVE_STONE=8,DAGGER=9}
local global={world={map={region_x=1,region_y=1,region_z=2},raws={plants={all=vector()}},buildings={other={WORKSHOP_ANY={}}}},
    item_next_id=100,window_x=0,window_y=0,window_z=0,cur_year=5,cur_year_tick=100}
local adv={pos=coords(10),hist_figure_id=2,job={},inventory={},actions=vector(),next_action_id=0,
    counters={stunned=0,unconscious=0,webbed=0,suffocation=0},status2={limbs_grasp_count=2},
    status={current_soul={skills={}}},body={body_plan={body_parts=vector()}},path={dest=coords(10)}}
adv.body.body_plan.body_parts:insert('#',{flags={GRASP=true}})
local shops,new_builds,terrain,plants,items = {},{},{},{},{}
local constructions={}
local inventory,blocks_by_tile,hidden,outdoors,liquid,magma = {},{},{},{},{},{}
local cart_defs,vehicles = {},{}
local knife_defs = {
    [54]={id='ITEM_TOOL_KNIFE_CARVING',name='carving knife',size=15},
    [55]={id='ITEM_WEAPON_DAGGER_LARGE',name='dagger',size=20},
    [56]={id='ITEM_WEAPON_SWORD_SHORT',name='short sword',size=30},
    [57]={id='ITEM_TOOL_KNIFE_MEAT_CLEAVER',name='meat cleaver',size=15},
    [58]={id='ITEM_TOOL_FORK_FOOD',name='fork',size=5},
}
local outputs,unavailable,tile_obstructed,is_loaded = 0,false,false,true
local adventure,underground=true,false
local building_occupancy=0
local job_next_id,building_next_id=0,0
local function material(unit,kind,amount)
    local id=global.item_next_id
    global.item_next_id=id+1
    local item={id=id,flags={},pos=coords(unit.pos.x,unit.pos.y,unit.pos.z),
        getType=function() return kind end, getStackSize=function(self) return self.stack end,
        getActualMaterial=function() return 420 end,getActualMaterialIndex=function(self) return self.mat_index end,
        getMaterial=function() return 420 end,getMaterialIndex=function() return 25 end,
        setStackSize=function(self,n) self.stack=n end,stack=amount or 1,mat_index=25,isBuildMat=function() return true end,
        material_flags={WOOD=true},specific_refs={},world_data_id=-1,getMagic=function() end,isImproved=function() return false end,
        splitStack=function(self,n) self.stack=self.stack-n; return material(unit,kind,n) end,categorize=function() end}
    items[id]=item
    return item
end
local function block_at(p)
    local id=key(coords(p.x//16,p.y//16,p.z))
    blocks_by_tile[id]=blocks_by_tile[id] or {items={}}
    return blocks_by_tile[id]
end
local function place(item,pos)
    item.pos,item.flags.on_ground=pos,true
    table.insert(block_at(pos).items,item.id)
end
local function shop(point,kind,subtype,materials)
    building_next_id=building_next_id+1
    local span=kind==B.Workshop and 2 or 0
    local b={id=building_next_id,stage=materials and 0 or 3,sub=subtype,materials=materials,jobs=vector(),contained_items=vector(),
        x1=point.x,x2=point.x+span,y1=point.y,y2=point.y+span,z=point.z,
        getType=function() return kind end,getSubtype=function(self) return self.sub end,
        getBuildStage=function(self) return self.stage end,getMaxBuildStage=function() return 3 end,
        setBuildStage=function(self,n) self.stage=n end,needsDesign=function() return false end}
    if materials then b.jobs:insert('#',{job_type='ConstructBuilding',building=b}) end
    shops[b.id],new_builds[key(point)]=b,b
    if kind==B.Workshop then table.insert(global.world.buildings.other.WORKSHOP_ANY,b) end
    return b
end
local workshops={jobs_workshop={[W.Carpenters]={
    {name='construct bed',items={{}},job_fields={job_type=1}},
    {name='construct blocks',items={{}},job_fields={job_type=2}},
    {name='multi-input',items={{},{}},job_fields={job_type=3}},
    {name='requires an image',items={{}},job_fields={job_type=4}},
},[W.Masons]={{name='construct blocks',items={{}},job_fields={job_type=2}}}}}
local utils={binsearch=function(t,id) for _,s in ipairs(t) do if s.id==id then return s end end end,
    insert_sorted=function(t,s) table.insert(t,s) end}
local d={global=global,item_type=I,building_type=B,workshop_type=W,job_skill=S,
    tool_uses={HEAVY_OBJECT_HAULING=5,TRACK_CART=6},
    construction_type={Wall=1,Floor=2},building_item_role_type={TEMP=0,PERM=2},inv_item_role_type={Weapon=1,Hauled=2},
    unit_action_type={Job=1,JobRecover=2},general_ref_type={PROJECTILE=1},job_art_specifier_type={ArtImage=3},
    tiletype={attrs={{shape='floor',material='soil'},{shape='wall',material='tree'},{shape='wall',material='soil'},
        {shape='wall',material='soil'}, {shape='up',material='soil'}, {shape='down',material='soil'},
        {shape='both',material='soil'}, {shape='ramp',material='soil'}, {shape='empty',material='air'},
        {shape='floor',material='construction'},{shape='ramp_top',material='air'},
        {shape='wall',material=50,special=0}, {shape='wall',material=50,special=1},
        {shape='floor',material=50,special=0}, {shape='floor',material=50,special=1},
        {shape='wall',material='construction',special=1},
        {shape='shrub',material='plant'}, {shape='sapling',material='tree'}, {shape='floor',material='grass'},
        {shape='brook_top',material='river'}}},
    tiletype_shape={FLOOR='floor',WALL='wall',STAIR_UP='up',STAIR_DOWN='down',STAIR_UPDOWN='both',RAMP='ramp',
        EMPTY='empty',RAMP_TOP='ramp_top',BROOK_TOP='brook_top',SHRUB='shrub',SAPLING='sapling'},
    tiletype_material={TREE='tree',SOIL='soil',CONSTRUCTION='construction',STONE=50},
    tiletype_special={NORMAL=0,SMOOTH=1},
    tile_building_occ={Passable=1,Dynamic=3,Impassable=4},
    item={find=function(id) return items[id] end},building={find=function(id) return shops[id] end},
    unit_skill={new=function() return {rating=0,experience=0} end},
    job_type={'ConstructBed','ConstructBlocks','Other','ConstructStatue',attrs={{item=I.BED,skill=-1},
        {item=I.BLOCKS,skill=-1},{item=I.GOBLET,skill=-1},{item=I.STATUE,skill=-1}},
        FellTree='FellTree',Dig='Dig',ConstructBuilding='ConstructBuilding',CarveUpwardStaircase='CarveUpwardStaircase',
        CarveDownwardStaircase='CarveDownwardStaircase',CarveUpDownStaircase='CarveUpDownStaircase',
        CarveRamp='CarveRamp',DigChannel='DigChannel',RemoveConstruction='RemoveConstruction',
        SmoothWall='SmoothWall',SmoothFloor='SmoothFloor',DetailWall='DetailWall',DetailFloor='DetailFloor',Fish='Fish'},
    job={new=function() return {flags={},pos=coords(0),art_spec={},delete=function() end} end}}
local api={df2utf=function(s) return s end,isMapLoaded=function() return is_loaded end,
    world={getAdventurer=function() return adv end,isAdventureMode=function() return adventure end},safecall=function(fn,...) return fn(...) end,
    printerr=function(err) error(err) end,
    gui={getDwarfmodeViewDims=function() return {map_x1=0,map_y1=0,map_x2=29,map_y2=29} end},
    maps={getTileSize=function() return 110,110,10 end,getTileBlock=block_at,getPlantAtTile=function(p) return plants[key(p)] end,
        getTileType=function(p) return terrain[key(p)] or 1 end,
        getTileFlags=function(p) return {flow_size=liquid[key(p)] or 0,liquid_type=magma[key(p)],hidden=hidden[key(p)],outside=outdoors[key(p)],subterranean=underground},
            {unit=tile_obstructed,building=building_occupancy} end},
    matinfo={decode=function(i,mi)
        return {material={flags=type(i)=='number' and {IS_STONE=i==0 and mi==6} or i.material_flags}}
    end},
    constructions={findAtTile=function(p) return constructions[key(p)] end},units={isDead=function() return false end,
        getNominalSkill=function() return 0 end,
        getExperience=function(unit,id)
            local skill=utils.binsearch(unit.status.current_soul.skills,id)
            return skill and skill.experience or 0
        end,
        getEffectiveSkill=function(_,s) return s==S.CARPENTRY and 4 or 0 end},
    buildings={getCorrectSize=function(_,_,kind) if kind==B.Workshop then return false,3,3,1,1 end; return false,1,1,0,0 end,
        findAtTile=function(p) return new_builds[key(p)] end,markedForRemoval=function() return unavailable end,
        containsTile=function(b,x,y) return x>=b.x1 and x<=b.x2 and y>=b.y1 and y<=b.y2 end,
        completeBuild=function(b) assert(b.stage==3 and b.materials[1].flags.in_building) end,
        deconstruct=function(b)
            assert(b.stage==0)
            shops[b.id],new_builds[key(coords(b.x1,b.y1,b.z))]=nil,nil
            local component=b.contained_items[0]
            if component then
                component.item.flags.in_building=false
                place(component.item,coords(b.x1,b.y1,b.z))
            end
            return true
        end},
    items={remove=function(i) assert(not i.flags.removed); i.flags.removed=true; return true end,
        getSubtypeCount=function() return -1 end,setOwner=function() end,getGeneralRef=function(i) return i.projectile end,
        findSubtype=function(token)
            for sub,def in pairs(cart_defs) do if token=='TOOL:'..def.id then return sub end end
            return -1
        end,
        getSubtypeDef=function(kind,sub)
            if knife_defs[sub] and (kind==I.WEAPON or kind==I.TOOL) then return knife_defs[sub] end
            assert(kind==I.TOOL); return cart_defs[sub]
        end,
        getReadableDescription=function(i) return 'wood '..i.mat_index end,
        getOwner=function(i) if i.owned_elsewhere then return {id=3} end end,
        getContainedItems=function(i) return i.contents or (i.contains_goods and {true} or {}) end,
        moveToGround=function(i,p) place(i,p); i.projectile=nil;return true end,
        moveToBuilding=function(i,b,usage)
            assert(b.materials[1]==i)
            i.flags.in_building=true; i.flags.on_ground=false; i.usage=usage
            b.contained_items:insert('#',{item=i})
            return true
        end},
    job={addWorker=function(j,u) u.job.current_job=j; return true end,
        linkIntoWorld=function(j) job_next_id=job_next_id+1;j.id=job_next_id;return true end,
        removeJob=function(j) if j.building then j.building.jobs:erase(0) end; return true end}}
local hammer=material(adv,I.WEAPON)
hammer.getMeleeSkill=function() return -1 end
hammer.getSharpness=function() return 0 end
local carrying_hammer=true
local function hold_hammer(held)
    for i=#adv.inventory,1,-1 do
        if adv.inventory[i].item==hammer then table.remove(adv.inventory,i) end
    end
    if held then
        adv.inventory[#adv.inventory+1]={item=hammer,body_part_id=0,mode=d.inv_item_role_type.Weapon}
    end
end
hold_hammer(true)
local trade={inventory=function()
        local carried={table.unpack(inventory)}
        if carrying_hammer then carried[#carried+1]=hammer end
        return carried
    end,
    saleable=function(i) return not (i.flags.removed or i.flags.in_building or i.owned_elsewhere or i.contains_goods) end,
    produce=function(a,r,maker)
        assert(a==adv and maker==adv.hist_figure_id and r.mt==420 and r.quality==1)
        if r.type==I.TOOL then
            assert(cart_defs[r.sub] and r.count==1)
            vehicles[#vehicles+1]=r
        else
            assert(r.mi==25 and (r.type==I.BED and r.count==1 or r.type==I.BLOCKS and r.count==4))
        end
        outputs=outputs+r.count
        return {{id=200+outputs,getMaker=function() return maker end}}
    end}
local catalog=setmetatable({df=d,dfhack=api,require=function() return workshops end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/catalog.lua','t',catalog))()
local farm={validate_site=function(_,pos,w,h)
    for x=pos.x,pos.x+(w or 1)-1 do
        for y=pos.y,pos.y+(h or 1)-1 do
            local p=coords(x,y,pos.z)
            if terrain[key(p)]~=1 or new_builds[key(p)] then return nil,'Choose soil for your farm plot.' end
        end
    end
    return true
end,construct=function(a,pos,w,h)
    assert(a==adv and not new_builds[key(pos)])
    local plot=shop(pos,B.FarmPlot,-1)
    plot.x2,plot.y2=plot.x1+w-1,plot.y1+h-1
    return plot
end,validate_unfinished=function(job,adv,pos)
    local plot=job.structure and shops[job.structure]
    if not plot or plot:getType()~=B.FarmPlot or plot.stage>=plot:getMaxBuildStage() then
        return nil,'The unfinished farm plot is no longer available.'
    end
    return true
end,advance_plot=function(job,adv,pos,elapsed)
    local plot=new_builds[key(pos)]
    if not plot then
        for x=pos.x,pos.x+(job.w or 1)-1 do
            for y=pos.y,pos.y+(job.h or 1)-1 do
                if terrain[key(coords(x,y,pos.z))]~=1 then return nil,'Choose soil for your farm plot.' end
            end
        end
        plot=shop(pos,B.FarmPlot,-1)
        plot.stage=0
        plot.x2,plot.y2=plot.x1+(job.w or 1)-1,plot.y1+(job.h or 1)-1
        job.structure=plot.id
    end
    local maximum=plot:getMaxBuildStage()
    local remaining=math.max(0,job.remaining-elapsed)
    local stage=(job.total-remaining)*maximum//job.total
    plot.stage=stage
    if remaining==0 then plot.stage=maximum;job.structure=nil end
    job.remaining=remaining
    return true
end,release_plot=function(job)
    local plot=job.structure and shops[job.structure]
    job.structure=nil
    if not plot then return true end
    plot.stage=0
    shops[plot.id]=nil
    new_builds[key(coords(plot.x1,plot.y1,plot.z))]=nil
    return true
end}
local parked_workshop_job
local test_handoffs,test_builtins
local position=setmetatable({},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/map_position.lua','t',position))()
local station_api=setmetatable({df=d,dfhack=api,reqscript=function(path)
    assert(path:match('/map_position$'),path)
    return position
end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/world_station.lua','t',station_api))()
local shown={}
local test_feedback={}
function test_feedback.show(text) shown[#shown+1]=text;return true end
function test_feedback.completion(actor,record,text)
    if record and record.completion_notice=='pending' then
        shown[#shown+1]=(record.completion_text or text):format(record.label or '')
        record.completion_notice='sent'
        return true
    end
    return false
end
local m=setmetatable({df=d,dfhack=api,reqscript=function(path)
    if path:match('/structure_ledger$') then return {
        begin=function()end,observe=function()end,complete=function()end,cancel=function()end,
        capture=function()end,forget=function()end,
        completion_clear=function(building) return not (tile_obstructed and building:getType()==B.Construction
            and building:getSubtype()==d.construction_type.Wall) end,
    } end
    if path:match('/feedback$') then return test_feedback end
    if path:match('/world_station$') then return station_api end
    if path:match('/hands$') then return {cart_recorded=function() return false end} end
    if path:match('/farm$') then return farm end
    if path:match('/workshop_stations$') then
        local stations=setmetatable({df=d,dfhack=api},{__index=_G})
        assert(loadfile('scripts/'..path..'.lua','t',stations))()
        return stations
    end
    if path:match('/workshop_reactions$') then return {get=function() end,list=function() return {} end} end
    if path:match('/workshop_handoff$') then return test_handoffs or {resolve=function() return parked_workshop_job end} end
    if path:match('/workshop_builtins$') then return test_builtins or {matches_building=function(r,b) return r.shop==b:getSubtype() end,
        available_tool=function(_,item,kind) return kind=='BLUNT' and item==hammer and not item.flags.in_job end} end
    if path:match('/catalog$') then return catalog end
    assert(path:match('/trade$'),path)
    return trade
end,require=function(name)
    if name=='utils' then return utils end
    if name=='dfhack.workshops' then return workshops end
    if name=='dfhack.buildings' then return {constructBuilding=function(info) return shop(info.pos,info.type,info.subtype,info.items) end} end
    error(name)
end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/fort_jobs.lua','t',m))()
local function option(category,recipe,p)
    for _,choice in ipairs(m.options(adv,category,p)) do if choice.recipe==recipe then return choice end end
end
local function copy(t)
    local out={}
    for k,v in pairs(t) do out[k]=type(v)=='table' and copy(v) or v end
    return out
end

local site=coords(11)
local choices,why=m.options(adv,'work',coords(12))
assert(#choices==0 and why)
choices,why=m.options(adv,'work',site)
assert(#choices==0 and why)
local book={}
local wall=option('build','wall',site)
assert(wall.reason=='Bring a log, stone boulder, or block.')
assert(not m.begin(book,adv,wall))
local raw=material(adv,I.WOOD)
local matching=material(adv,I.WOOD)
local different=material(adv,I.WOOD)
different.mat_index=28
inventory={raw,matching,matching,different}
local choices=m.materials(adv,wall)
assert(#choices==3 and choices[1].id==raw.id and choices[3].id==different.id and choices[3].label=='wood 28')
assert(choices[3].source=='inventory' and not choices[3].pos)
wall.material_id=different.id
inventory={raw}
local invalid,reason=m.begin(book,adv,wall)
assert(not invalid and reason=='The selected material is no longer available.')
wall.material_id=raw.id
carrying_hammer=false
hold_hammer(false)
local missing='Hold a blunt tool, such as a hammer or mace, for construction.'
assert(select(2,m.begin(book,adv,wall))==missing and not book.fort_job)
for _,entry in ipairs(m.build_catalog(adv,true)) do
    if entry.recipe=='wall' or entry.recipe=='floor' or entry.recipe=='carpenter' then
        assert(entry.disabled and entry.reason==missing)
    end
    if entry.recipe=='farm_plot' then assert(not entry.disabled) end
end
carrying_hammer=true
hold_hammer(true)
assert(m.begin(book,adv,wall),'confirm should revalidate a previously blocked choice')
assert(book.fort_job.id==1 and book.fort_job_seq==1)
local start_marks=#shown
assert(m.resume(book,adv) and #shown==start_marks,'ordinary work starts silently')
local legacy=copy(book)
legacy.fort_job.id,legacy.fort_job.started_notice,legacy.fort_job_seq=nil,nil,nil
assert(m.resume(legacy,adv) and legacy.fort_job.id==1 and legacy.fort_job_seq==1)
assert(m.resume(legacy,adv) and #shown==start_marks,'resuming a saved job is silent')
assert(book.fort_job.anchor.x==58 and book.fort_job.anchor.z==2)
assert(m.advance(book,adv,2) and book.fort_job.remaining==book.fort_job.total-2)
local partial=new_builds[key(site)]
assert(partial:getBuildStage()==0 and raw.flags.in_building and #partial.jobs==0)
carrying_hammer=false
hold_hammer(false)
local remaining=book.fort_job.remaining
assert(m.advance(book,adv,4) and book.fort_job.reason==missing and book.fort_job.remaining==remaining)
assert(shown[#shown]==missing)
local blocked_marks=#shown
assert(not m.advance(book,adv,1) and #shown==blocked_marks)
assert(not m.resume(book,adv))
place(hammer,adv.pos)
assert(not m.resume(book,adv),'a hammer at your feet is not held')
carrying_hammer=true
assert(not m.resume(book,adv),'a hammer in the pack is not held')
hammer.flags.on_ground=false
hold_hammer(true)
assert(m.resume(book,adv) and book.fort_job.remaining==remaining)
assert(not hammer.flags.on_ground and not hammer.flags.in_building)
hold_hammer(false)
assert(m.advance(book,adv,1) and book.fort_job.state=='blocked' and book.fort_job.reason==missing)
assert(#shown==blocked_marks,'the same blocked reason is announced once')
assert(book.fort_job.remaining==remaining)
hold_hammer(true)
assert(m.resume(book,adv) and book.fort_job.remaining==remaining)
book=copy(book)
adv.pos.x=9
assert(m.advance(book,adv,9) and book.fort_job.state=='blocked' and not m.resume(book,adv))
assert(raw.flags.in_building and not raw.flags.removed)
adv.pos.x=12
assert(m.resume(book,adv) and book.fort_job.anchor.x==60 and book.fort_job.state=='active')
assert(m.advance(book,adv,15) and partial:getBuildStage()==1)
assert(book.fort_job.work_stage==1 and m.describe_progress(book.fort_job)=='You work on the wall.')
local stage_marks=#shown
local reloaded=copy(book)
assert(m.advance(reloaded,adv,1) and #shown==stage_marks,'a reloaded job does not repeat the same stage')
adv.pos.x=10
local cancelled,cancel_notice=m.cancel(book)
assert(cancelled and cancel_notice=='You left the wall unfinished.' and book.fort_job.state=='cancelled' and not m.advance(book,adv,90))
assert(not new_builds[key(site)] and not raw.flags.removed)
assert(raw.flags.on_ground and key(raw.pos)==key(site))
assert(m.begin(book,adv,wall) and book.fort_job.id==2 and book.fort_job_seq==2)
tile_obstructed=true
assert(m.advance(book,adv,1) and book.fort_job.state=='active')
assert(new_builds[key(site)]:getBuildStage()==0,'a creature does not block placing an unfinished wall')
assert(m.advance(book,adv,27) and new_builds[key(site)]:getBuildStage()==2)
assert(book.fort_job.work_stage==2)
assert(book.fort_job.state=='active' and not m.pause(book,adv))
book=copy(book)
assert(m.advance(book,adv,book.fort_job.remaining) and book.fort_job.state=='blocked')
assert(shown[#shown]=='Wait for creatures to move clear before completing the building.')
assert(new_builds[key(site)]:getBuildStage()==2)
tile_obstructed=false
assert(m.resume(book,adv) and m.advance(book,adv,book.fort_job.remaining))
assert(book.fort_job.work_stage==3)
assert(book.fort_job.state=='completed' and book.fort_job.completion_text=='You built the wall.'
    and raw.flags.in_building and raw.usage==d.building_item_role_type.TEMP)
assert(new_builds[key(site)]:getBuildStage()==3 and not m.advance(book,adv,45))
local completion_marks=#shown
assert(test_feedback.completion(adv,book.fort_job,'You finished the job.'))
assert(shown[#shown]=='You built the wall.' and book.fort_job.completion_notice=='sent')
assert(not test_feedback.completion(adv,book.fort_job,'You finished the job.') and #shown==completion_marks+1)
print('Building requires an available material and clear tile through confirmation, pause, reload, cancellation and completion.')

do
    adv.pos=coords(74,74)
    local target=coords(75,74)
    local wood=material(adv,I.WOOD)
    inventory={wood}
    local choice=assert(m.build_choice(adv,'wall',target))
    choice.material_id=wood.id
    local lost={}
    assert(m.begin(lost,adv,choice) and m.advance(lost,adv,1))
    wood.flags.removed=true
    local cancelled,notice=m.cancel(lost)
    assert(cancelled and notice=='The building was removed, but its material could not be recovered.')
    assert(lost.fort_job.state=='cancelled')
    inventory={}
    adv.pos=coords(10,10)
end

do
    adv.pos=coords(70,70)
    local target=coords(71,70)
    local function site_reason(recipe)
        local _,why=m.build_choice(adv,recipe,target)
        return why
    end
    terrain[key(target)]=0
    assert(site_reason('wall')=='The ground here cannot hold a building.')
    terrain[key(target)]=2
    assert(site_reason('wall')=='The ground here is not flat enough for a building.')
    terrain[key(target)]=1
    hidden[key(target)]=true
    assert(site_reason('wall')=='Choose a visible tile for the building.')
    hidden[key(target)]=nil
    liquid[key(target)]=5
    assert(site_reason('wall')=='Clear the liquid from the building area.')
    liquid[key(target)]=nil
    inventory={material(adv,I.WOOD)}
    tile_obstructed=true
    assert(site_reason('wall')==nil,site_reason('wall'))
    tile_obstructed=false
    shop(target,B.FarmPlot,-1)
    assert(site_reason('wall')=='Clear the other building from the area.')
    new_builds[key(target)]=nil

    inventory={}
    local choice={recipe='wall',pos=target}
    local items,why=m.materials(adv,choice)
    assert(#items==0 and why=='Bring a log, stone boulder, or block.')
    local forbidden=material(adv,I.WOOD)
    forbidden.flags.forbid=true
    place(forbidden,adv.pos)
    items,why=m.materials(adv,choice)
    assert(#items==0 and why=='The matching material is forbidden, in use, or not yours.')
    local foreign=material(adv,I.WOOD)
    foreign.owned_elsewhere=true
    place(foreign,adv.pos)
    forbidden.flags.on_ground=false
    items,why=m.materials(adv,choice)
    assert(#items==0 and why=='The matching material is forbidden, in use, or not yours.')
    foreign.flags.on_ground=false
    terrain[key(target)]=nil
    adv.pos=coords(10,10)
end

terrain[key(adv.pos)]=1
assert(not m.build_choice(adv,'farm_plot',coords(12)))
local farm_choice=assert(m.build_choice(adv,'farm_plot',adv.pos))
assert(not farm_choice.remote and #m.materials(adv,farm_choice)==0)
assert(m.begin(book,adv,farm_choice) and m.advance(book,adv,36))
assert(book.fort_job.state=='completed' and new_builds[key(adv.pos)]:getType()==B.FarmPlot)
new_builds[key(adv.pos)]=nil
do
    local from,to=coords(adv.pos.x-2,adv.pos.y),adv.pos
    for x=from.x,to.x do terrain[key(coords(x,to.y,to.z))]=1 end
    local rectangle=assert(m.build_choice(adv,'farm_plot',from,to))
    assert(rectangle.w==3 and rectangle.h==1 and rectangle.pos.x==from.x and not rectangle.remote)
    assert(not m.build_choice(adv,'farm_plot',from,coords(to.x,to.y,to.z+1)))
    local prepared=assert(m.begin(book,adv,rectangle))
    assert(prepared.w==3 and prepared.h==1 and prepared.remaining>36)
    terrain[key(to)]=nil
    assert(m.advance(book,adv,1) and prepared.state=='blocked' and not m.resume(book,adv))
    terrain[key(to)]=1
    assert(m.resume(book,adv) and m.advance(book,adv,prepared.remaining))
    local built=new_builds[key(from)]
    assert(prepared.state=='completed' and built:getType()==B.FarmPlot and built.x1==from.x and built.x2==to.x)
    new_builds[key(from)]=nil
end

do
    -- Farm work advances the native stages without restarting after a stop.
    local p=coords(9,9)
    terrain[key(p)]=1
    local choice=assert(m.build_choice(adv,'farm_plot',p))
    local staged=assert(m.begin(book,adv,choice))
    assert(m.advance(book,adv,12))
    local plot=new_builds[key(p)]
    assert(plot and plot.stage==1 and staged.remaining==24,'the first farm stage must be visible')
    assert(m.advance(book,adv,12) and plot.stage==2 and staged.remaining==12)
    assert(m.advance(book,adv,12) and staged.state=='completed' and plot.stage==3 and not staged.structure)
    new_builds[key(p)]=nil;shops[plot.id]=nil;terrain[key(p)]=nil
end
do
    -- Cancelling releases the exact unfinished plot this job created.
    local p=coords(9,11)
    terrain[key(p)]=1
    local choice=assert(m.build_choice(adv,'farm_plot',p))
    local staged=assert(m.begin(book,adv,choice))
    assert(m.advance(book,adv,12))
    local plot=new_builds[key(p)]
    assert(plot and plot.stage==1)
    local cancelled,notice=m.cancel(book)
    assert(cancelled and staged.state=='cancelled' and not new_builds[key(p)] and not shops[plot.id])
    assert(notice=='You left the farm plot unfinished.')
    terrain[key(p)]=nil
end

site=coords(9)
shop(site,B.Workshop,W.Carpenters)
local bed=option('work','Carpenters/ConstructBed',site)
local blocks=option('work','Carpenters/ConstructBlocks',site)
assert(#m.options(adv,'work',site)==2 and bed.reason=='Bring a log.')
raw=material(adv,I.WOOD,2)
inventory={raw}
assert(m.begin(book,adv,bed))
local original_left=book.fort_job.remaining
assert(m.advance(book,adv,1))
inventory={material(adv,I.WOOD)}
assert(m.advance(book,adv,2) and book.fort_job.state=='blocked' and book.fort_job.remaining==original_left-1)
assert(not m.resume(book,adv) and outputs==0)
inventory={raw}
assert(m.resume(book,adv))
book=copy(book)
assert(m.advance(book,adv,90) and book.fort_job.state=='completed' and outputs==1 and raw.stack==1)
local proof=assert(book.fort_job.craft_proof)
assert(proof.worker==adv.hist_figure_id and proof.items[1]==201 and proof.xp_after-proof.xp_before==30)
assert(not m.advance(book,adv,90) and outputs==1)
assert(m.begin(book,adv,blocks))
unavailable=true
assert(m.advance(book,adv,90) and book.fort_job.state=='blocked' and outputs==1 and not raw.flags.removed)
unavailable=false
assert(m.resume(book,adv) and m.advance(book,adv,90))
assert(book.fort_job.state=='completed' and outputs==5 and raw.flags.removed)
print('Workshop uses the original material, the correct quantity and the existing station. Reloads cannot duplicate a finished product.')

terrain[key(coords(11,9))]=2
site=coords(11,9)
d.global.world.raws.plants.all:insert('#',{name='oak',material_defs={type={tree=420},idx={tree=25}}})
plants[key(site)]={pos=site,material=0,tree_info={dim_x=3,dim_y=3,body_height=3}}
local axe={id=65,flags={},getMeleeSkill=function() return S.AXE end,mat_index=26}
adv.inventory={{mode=1,body_part_id=-1,item=axe}}
local fell=option('fell','fell_tree',site)
assert(fell.species=='oak' and fell.reason=='Wield an axe to continue.')
adv.inventory={{mode=1,body_part_id=0,item=axe}}
assert(m.begin(book,adv,fell) and m.advance(book,adv,90))
assert(book.fort_job.native_id and adv.job.current_job and #adv.actions==1)
assert(not m.pause(book,nil) and adv.job.current_job and #adv.actions==1)
assert(m.pause(book,adv) and #adv.actions==0 and not adv.job.current_job and not book.fort_job.native_id)
assert(book.fort_job.state=='active' and book.fort_job.remaining==0 and m.resume(book,adv))
assert(m.advance(book,adv,1) and book.fort_job.native_id)
assert(m.cancel(book) and #adv.actions==0 and not adv.job.current_job and not book.fort_job.native_id)
assert(m.begin(book,adv,fell) and m.advance(book,adv,90))
local interrupted_native=book.fort_job.native_id
local interrupted_action=book.fort_job.action
adv.job.current_job=nil
assert(m.advance(book,adv,1) and book.fort_job.state=='active' and book.fort_job.native_id~=interrupted_native)
assert(#adv.actions==1 and adv.actions[0].id~=interrupted_action,'retry removes the abandoned axe action')
local log=material(adv,I.WOOD)
log.pos=coords(site.x,site.y,site.z+1);log.projectile=true
local unrelated=material(adv,I.WOOD)
unrelated.pos=coords(29,site.y,site.z+1);unrelated.projectile=true
terrain[key(site)],plants[key(site)]=nil,nil
adv.job.current_job=nil
assert(m.advance(book,adv,1) and book.fort_job.state=='completed')
assert(log.flags.on_ground and key(log.pos)==key(site) and unrelated.projectile and not m.advance(book,adv,20))
print('Felling requires a wielded axe, cleans up a cancelled native job and grounds only the native logs from that tree.')

-- Building only sees the current tile, even at map-block boundaries.
adv.pos=coords(15,15)
inventory={}
local cross=material(adv,I.WOOD)
local other_level=material(adv,I.WOOD)
local forbidden=material(adv,I.WOOD); forbidden.flags.forbid=true
local foreign=material(adv,I.WOOD); foreign.owned_elsewhere=true
local hidden_wood=material(adv,I.WOOD)
place(cross,coords(16,16)); place(cross,coords(16,16))
table.insert(block_at(adv.pos).items,cross.id)
place(other_level,coords(15,15,1))
place(forbidden,coords(14,14))
place(foreign,coords(14,15))
place(hidden_wood,coords(15,16)); hidden[key(hidden_wood.pos)]=true
local function catalog_item(id)
    for _,r in ipairs(m.build_catalog(adv)) do if r.recipe==id then return r end end
end
assert(not catalog_item('wall') and #m.materials(adv,{recipe='wall'})==0)
do
    local onsite={}
    for _,r in ipairs(m.build_catalog(adv,true)) do onsite[r.recipe]=r end
    assert(onsite.wall.disabled and onsite.carpenter.disabled and not onsite.farm_plot.disabled)
    assert(not onsite.bed and not onsite.table and not onsite.chair and not onsite.throne)
end
hold_hammer(true)
place(cross,adv.pos)
assert(catalog_item('wall').w==1 and catalog_item('carpenter').w==3 and not catalog_item('bed'))
choices=m.materials(adv,{recipe='wall'})
assert(#choices==1 and choices[1].id==cross.id and choices[1].source=='ground' and key(choices[1].pos)==key(cross.pos))
local target_floor=coords(16,16)
local floor_source=assert(m.build_choice(adv,'floor',target_floor))
assert(not floor_source.remote and m.materials(adv,floor_source)[1].id==cross.id)
local unrelated_item=material(adv,I.GOBLET)
place(unrelated_item,target_floor)
local rejected,reason=m.build_choice(adv,'floor',target_floor)
assert(not rejected and reason=='Clear other loose items from the building footprint.')
assert(unrelated_item.flags.on_ground and not unrelated_item.flags.removed)
unrelated_item.flags.on_ground=false
assert(m.begin(book,adv,floor_source) and m.advance(book,adv,100) and book.fort_job.state=='completed')
assert(cross.flags.in_building and new_builds[key(floor_source.pos)].materials[1]==cross)

-- A workshop can be approached from any edge because the cursor is its center.
raw=material(adv,I.WOOD)
inventory={raw}
adv.pos=coords(27,27)
for _,delta in ipairs{{-2,0},{2,0},{0,-2},{0,2}} do
    local p=coords(adv.pos.x+delta[1],adv.pos.y+delta[2])
    local c=assert(m.build_choice(adv,'carpenter',p))
    assert(not c.remote and c.w==3 and c.h==3 and c.pos.x==p.x-1 and c.pos.y==p.y-1)
end
rejected,reason=m.build_choice(adv,'carpenter',adv.pos)
assert(not rejected and reason=='Stand outside the building footprint.')
rejected,reason=m.build_choice(adv,'carpenter',coords(30,30,1))
assert(not rejected and reason=='Choose a building site on your current level.')

local far,far_reason=m.build_choice(adv,'carpenter',coords(38,30))
assert(not far and far_reason=='Choose a building site beside you.')
adv.pos=coords(36,30)
local c=assert(m.build_choice(adv,'carpenter',coords(38,30)))
local carried=material(adv,I.WOOD)
inventory={carried}
c.material_id=carried.id
local j=assert(m.begin(book,adv,c))
assert(j.state=='active' and j.anchor and j.w==3 and j.h==3)
adv.pos=coords(36,29)
assert(m.advance(book,adv,1) and j.state=='active')
adv.pos=coords(32,30)
assert(m.advance(book,adv,1) and j.state=='blocked' and not m.resume(book,adv))
adv.pos=coords(36,30)
local resumed_marks=#shown
assert(m.resume(book,adv) and m.advance(book,adv,100) and j.state=='completed')
assert(#shown==resumed_marks,'resuming and working continuously is silent')
assert(new_builds[key(c.pos)].materials[1]==carried and not raw.flags.in_building)
print('Construction requires a reachable site, resumes from a different valid edge and keeps material identity.')

do
    adv.pos=coords(44,39)
    local center,grass,sapling=coords(44,41),coords(43,41),coords(45,41)
    local bush={pos=center,material=0}
    local tree={pos=sapling,material=0}
    terrain[key(center)],terrain[key(grass)],terrain[key(sapling)]=17,19,18
    plants[key(center)],plants[key(sapling)]=bush,tree
    local log=material(adv,I.WOOD)
    inventory={log}
    local choice=assert(m.build_choice(adv,'carpenter',center))
    assert(not choice.remote and #m.materials(adv,choice)==1)
    assert(not m.build_choice(adv,'bed',center))
    adventure=false
    assert(not m.build_choice(adv,'carpenter',center))
    adventure,underground=true,true
    assert(not m.build_choice(adv,'carpenter',center))
    underground=false
    terrain[key(sapling)]=2
    assert(not m.build_choice(adv,'carpenter',center))
    terrain[key(sapling)]=18
    tile_obstructed=true
    assert(m.build_choice(adv,'carpenter',center))
    tile_obstructed=false
    local work={}
    choice.material_id=log.id
    assert(m.begin(work,adv,choice) and m.advance(work,adv,1))
    assert(work.fort_job.structure and m.cancel(work) and not new_builds[key(choice.pos)])
    assert(terrain[key(center)]==17 and terrain[key(sapling)]==18 and plants[key(center)]==bush and plants[key(sapling)]==tree)
    inventory={log}
    assert(m.begin(work,adv,choice) and m.advance(work,adv,100) and work.fort_job.state=='completed')
    assert(new_builds[key(choice.pos)].materials[1]==log and terrain[key(grass)]==19)
end
print('Adventure workshop placement accepts surface plants and leaves them intact through preview, cancellation and construction.')

adv.pos=coords(52,52)
local chair=material(adv,I.CHAIR)
local throne=material(adv,I.CHAIR); throne.material_flags={IS_STONE=true}
local table_item=material(adv,I.TABLE)
local door_item=material(adv,I.DOOR)
local box=material(adv,I.BOX)
local bed_item=material(adv,I.BED)
local filled_box=material(adv,I.BOX); filled_box.contains_goods=true
inventory={chair,throne,table_item,door_item,bed_item,filled_box,box}
adv.inventory={}
for _,item in ipairs(inventory) do
    adv.inventory[#adv.inventory+1]={item=item,body_part_id=0,mode=d.inv_item_role_type.Weapon}
end
assert(catalog_item('chair') and catalog_item('throne') and catalog_item('table') and catalog_item('door') and catalog_item('box') and catalog_item('bed'))
assert(m.materials(adv,{recipe='chair'})[1].id==chair.id and m.materials(adv,{recipe='throne'})[1].id==throne.id)
assert(#m.materials(adv,{recipe='box'})==1)
site=coords(51,52)
rejected,reason=m.build_choice(adv,'door',site)
assert(not rejected and reason=='A door needs a wall beside it.')
terrain[key(coords(50,52))]=3
outdoors[key(coords(52,51))]=true
assert(m.build_choice(adv,'bed',coords(52,51)))
assert(m.build_choice(adv,'table',adv.pos) and m.build_choice(adv,'chair',adv.pos))
assert(not m.build_choice(adv,'statue',adv.pos))
local furnishings={{'door',site,B.Door,door_item},{'chair',coords(51,51),B.Chair,chair},
    {'throne',coords(53,51),B.Chair,throne},{'table',coords(51,53),B.Table,table_item},
    {'box',coords(53,53),B.Box,box},{'bed',coords(52,53),B.Bed,bed_item}}
for _,f in ipairs(furnishings) do
    c=assert(m.build_choice(adv,f[1],f[2])); c.material_id=f[4].id
    assert(m.begin(book,adv,c) and m.advance(book,adv,100) and book.fort_job.state=='completed')
    local b=new_builds[key(f[2])]
    assert(b:getType()==f[3] and b.materials[1]==f[4] and f[4].usage==d.building_item_role_type.PERM)
end
print('Furniture installs the specific matching item and native building, including separate chair and throne materials.')

-- A finished fitting is eligible only in a working hand, even if there
-- are identical fittings at the adventurer's feet or inside a backpack.
do
    local old=adv.inventory
    local held=material(adv,I.TABLE)
    local loose=material(adv,I.TABLE)
    local packed=material(adv,I.TABLE)
    adv.pos=coords(60,60)
    inventory={held,packed}
    adv.inventory={{item=held,body_part_id=0,mode=d.inv_item_role_type.Weapon},
        {item=packed,body_part_id=-1,mode=5}}
    place(loose,adv.pos)
    for dx=-1,1 do for dy=-1,1 do
        local rows=m.placement_choices(adv,coords(60+dx,60+dy))
        local ids={}
        for _,r in ipairs(rows) do ids[r.material_id]=true end
        assert((dx==0 and dy==0 or ids[held.id]) and not ids[loose.id] and not ids[packed.id])
    end end
    assert(#m.placement_choices(adv,coords(62,60))==0)
    api.units.getUnitsInBox=function()return {adv,{id=888}}end
    loose.flags.on_ground=false
    tile_obstructed=true
    assert(#m.placement_choices(adv,adv.pos)>0)
    tile_obstructed=false
    adv.inventory=old
end

-- The native job gets the visible water surface, including above a brook bed.
-- Only the native Fish job can produce the catch.
do
    adv.pos=coords(90,90,2)
    local surface=coords(91,90,2)
    local water=coords(91,90,1)
    local outside=coords(92,90,2)
    liquid[key(outside)]=7
    assert(not m.fishing_available(adv) and not m.fishing_choice(adv,outside))
    terrain[key(surface)]=9
    liquid[key(water)]=7
    assert(m.fishing_available(adv) and not m.fishing_choice(adv,adv.pos))
    magma[key(water)]=true
    assert(not m.fishing_available(adv));magma[key(water)]=nil
    hidden[key(water)]=true
    assert(not m.fishing_available(adv));hidden[key(water)]=nil
    terrain[key(surface)]=1
    assert(not m.fishing_available(adv));terrain[key(surface)]=20
    local choice=assert(m.fishing_choice(adv,surface))
    assert(key(choice.pos)==key(surface) and not m.fishing_choice(adv,water))
    local stale={}
    liquid[key(water)]=0
    assert(not m.begin(stale,adv,choice) and not stale.fort_job)
    liquid[key(water)]=7
    local book={}
    local job=assert(m.begin(book,adv,choice))
    local before=global.item_next_id
    assert(m.advance(book,adv,job.total) and adv.job.current_job.job_type=='Fish')
    assert(key(adv.job.current_job.pos)==key(surface) and global.item_next_id==before)
    assert(m.pause(book,adv) and not adv.job.current_job)
    assert(m.resume(book,adv) and m.advance(book,adv,1))
    assert(m.cancel(book) and job.state=='cancelled' and not adv.job.current_job)
    assert(global.item_next_id==before)
    job=assert(m.begin(book,adv,choice))
    assert(m.advance(book,adv,job.total))
    local saved_inventory=adv.inventory
    local fish=material(adv,I.FISH_RAW)
    adv.inventory={{item=fish}}
    adv.job.current_job=nil
    assert(m.advance(book,adv,1) and job.state=='completed' and job.completion_text=='You caught a fish.')
    assert(not m.advance(book,adv,1) and global.item_next_id==before+1)
    job=assert(m.begin(book,adv,choice))
    assert(m.advance(book,adv,job.total))
    adv.job.current_job=nil
    assert(m.advance(book,adv,1) and job.completion_text=='You came away without a catch.')
    adv.inventory=saved_inventory
end

-- The action palette presents one applicable recipe before a target is picked.
adv.pos=coords(63,63)
global.window_x,global.window_y=54,54
local oak_pos,poplar_pos=coords(63,62),coords(64,63)
d.global.world.raws.plants.all:insert('#',{name='poplar',material_defs={type={tree=420},idx={tree=28}}})
for i,pos in ipairs{oak_pos,poplar_pos} do
    terrain[key(pos)]=2
    plants[key(pos)]={pos=pos,material=i-1,tree_info={dim_x=3,dim_y=3,body_height=3}}
end
adv.inventory={}
local actions,why=m.action_catalog(adv,'fell')
assert(#actions==0 and why=='Wield an axe to continue.')
local pick={id=66,flags={},getMeleeSkill=function() return S.MINING end,mat_index=27}
local second_axe={id=67,flags={},getMeleeSkill=function() return S.AXE end,mat_index=28}
adv.body.body_plan.body_parts:insert('#',{flags={GRASP=true}})
local main_hand={mode=1,body_part_id=0,item=axe}
local off_hand={mode=1,body_part_id=1,item=second_axe}
adv.inventory={main_hand,off_hand,off_hand}
actions=m.action_catalog(adv,'fell')
assert(#actions==1 and actions[1].recipe=='fell_tree' and actions[1].tool_skill==S.AXE and actions[1].w==1 and actions[1].h==1)
local target=assert(m.action_choice(adv,'fell','fell_tree',poplar_pos))
assert(target.species=='poplar' and target.tree==1 and key(target.cursor)==key(poplar_pos))
assert(not m.action_choice(adv,'dig','fell_tree',poplar_pos))
assert(not m.action_choice(adv,'fell','fell_tree',coords(80,80)))
local tools=m.tools_for(adv,target)
assert(#tools==2 and tools[1].id==axe.id and tools[2].id==second_axe.id and tools[2].source=='equipped')
target.tool_id=second_axe.id
adv.inventory={main_hand}
assert(not m.begin(book,adv,target))
adv.inventory={main_hand,off_hand}
j=assert(m.begin(book,adv,target))
assert(j.tool==second_axe.id and m.check(book,adv) and m.advance(book,adv,1))
adv.inventory={main_hand}
assert(not m.check(book,adv) and m.advance(book,adv,1) and j.state=='blocked')
assert(j.reason=='Equip the selected tool to continue.' and j.remaining==j.total-1 and not m.resume(book,adv))
adv.inventory={main_hand,off_hand}
assert(m.resume(book,adv) and m.cancel(book))

site=coords(62,63)
terrain[key(site)]=3
adv.inventory={{mode=1,body_part_id=0,item=pick}}
actions=m.action_catalog(adv,'dig')
assert(#actions==1 and actions[1].tool_skill==S.MINING)
local mine=assert(m.action_choice(adv,'dig','dig_wall',site))
assert(#m.tools_for(adv,mine)==1 and not m.action_choice(adv,'dig','dig_wall',oak_pos))
mine.tool_id=pick.id
j=assert(m.begin(book,adv,mine))
assert(j.tool==pick.id and m.cancel(book))
print('Action palettes deduplicate nearby targets and retain the exact wielded axe or pick across progress and resumption.')

-- The clicked surface drives the native job type, and a changed tile must
-- match that particular result before the work is marked complete.
local function dig_choice(pos,recipe)
    for _,c in ipairs(m.dig_choices(adv,pos)) do if c.recipe==recipe then c.tool_id=pick.id;return c end end
end

local function dig_advance(pos,recipe,jobtype,final)
    local c=assert(dig_choice(pos,recipe))
    local b={}
    local j=assert(m.begin(b,adv,c))
    assert(j.tool==pick.id and j.remaining>=16)
    local work=j.remaining
    assert(m.advance(b,adv,10) and j.remaining==work-10 and not adv.job.current_job)
    assert(m.advance(b,adv,j.remaining-1) and j.remaining==1 and not adv.job.current_job)
    assert(m.advance(b,adv,1) and adv.job.current_job.job_type==jobtype)
    if recipe=='dig_stair_up' then
        terrain[key(pos)]=4  -- First blow can wear a wall without changing its shape or material.
        assert(m.advance(b,adv,1) and j.state=='active')
    end
    adv.job.current_job=nil
    terrain[key(pos)]=final
    constructions[key(pos)]=nil
    if recipe=='dig_remove_construction' then new_builds[key(pos)]=nil end
    assert(m.advance(b,adv,1) and j.state=='completed')
    adv.actions=vector()
end

assert(#m.dig_choices(adv,site)==4 and #m.dig_choices(adv,adv.pos)==0)
tile_obstructed=true
assert(#m.dig_choices(adv,site)==0)
tile_obstructed=false
hidden[key(site)]=true
assert(#m.dig_choices(adv,site)==0)
hidden[key(site)]=false
adv.inventory[1].mode=0
assert(#m.dig_choices(adv,site)==0)
adv.inventory[1].mode=1
dig_advance(site,'dig_wall','Dig',1)
terrain[key(site)]=3
dig_advance(site,'dig_stair_up','CarveUpwardStaircase',5)
terrain[key(site)]=1
dig_advance(site,'dig_stair_down','CarveDownwardStaircase',6)
terrain[key(site)]=3
dig_advance(site,'dig_stair_both','CarveUpDownStaircase',7)
terrain[key(site)]=3
dig_advance(site,'dig_ramp','CarveRamp',8)
terrain[key(site)]=1
dig_advance(site,'dig_channel','DigChannel',9)
terrain[key(site)]=1
terrain[key(coords(site.x,site.y,site.z-1))]=8
dig_advance(site,'dig_channel','DigChannel',11)

terrain[key(adv.pos)]=6
local below=coords(adv.pos.x,adv.pos.y,adv.pos.z-1)
terrain[key(below)]=3
assert(dig_choice(below,'dig_stair_up'))
hidden[key(below)]=true
assert(#m.dig_choices(adv,below)==0)
local below_choices=m.dig_choices(adv,adv.pos)
assert(#below_choices==2 and below_choices[1].label=='Carve up stairs below' and key(below_choices[1].pos)==key(below))
local below_job=assert(m.begin({},adv,below_choices[1]))
assert(below_job.recipe=='dig_stair_up' and below_job.state=='active')
hidden[key(below)]=false
terrain[key(adv.pos)]=1
assert(#m.dig_choices(adv,below)==0 and #m.dig_choices(adv,adv.pos)==0)

terrain[key(site)]=10
local construction={flags={top_of_wall=true},original_tile=1,item_type=I.WOOD,item_subtype=-1,mat_type=420,mat_index=25}
constructions[key(site)]=construction
assert(#m.dig_choices(adv,site)==0)
construction.flags.top_of_wall=false
local stale=assert(dig_choice(site,'dig_remove_construction'))
construction.mat_index=30
assert(not m.begin({},adv,stale))
local finished=shop(site,B.Construction,d.construction_type.Floor,nil)
finished.stage=2
assert(#m.dig_choices(adv,site)==0)
finished.stage=3
dig_advance(site,'dig_remove_construction','RemoveConstruction',1)

terrain[key(site)]=3
local interrupted={}
j=assert(m.begin(interrupted,adv,assert(dig_choice(site,'dig_stair_up'))))
for _=1,j.remaining do assert(m.advance(interrupted,adv,1)) end
adv.job.current_job=nil
terrain[key(site)]=8
assert(m.advance(interrupted,adv,1) and j.state=='blocked' and not j.completion_notice)
adv.actions=vector()
print('Excavation filters the clicked surface and verifies each native stair, ramp, channel and construction result.')

global.world.event={engravings=vector()}
local knife={id=99,flags={},kind=I.TOOL,subtype=54,sharpness=400,mat_index=8,
    getType=function(self) return self.kind end,getSubtype=function(self) return self.subtype end,
    getSharpness=function(self) return self.sharpness end,getMeleeSkill=function() return S.DAGGER end}
local held_knife={mode=0,body_part_id=0,item=knife}
adv.inventory={held_knife}
local function surface_job(pos,recipe,native,design)
    local choices=m.surface_choices(adv,pos)
    assert(#choices==1 and choices[1].recipe==recipe)
    local b={}
    choices[1].art_spec=design
    local job=assert(m.begin(b,adv,choices[1]))
    assert(job.tool==knife.id and m.advance(b,adv,100) and adv.job.current_job.job_type==native)
    if design then
        local spec=adv.job.current_job.art_spec
        assert(choices[1].engraving and job.art_spec~=design and job.art_spec.type==3)
        assert(spec.type==design.type and spec.id==design.id and spec.subid==design.subid)
    end
    adv.job.current_job=nil
    adv.actions=vector()
    return b,job
end
terrain[key(site)]=12
assert(#m.surface_choices(adv,site)==0)
held_knife.mode,held_knife.body_part_id=d.inv_item_role_type.Hauled,-1
assert(#m.surface_choices(adv,site)==0)
held_knife.body_part_id=0
assert(#m.surface_choices(adv,site)==1)
held_knife.mode=1
knife.kind,knife.subtype=I.WEAPON,55
assert(#m.surface_choices(adv,site)==1)
knife.subtype=56
assert(#m.surface_choices(adv,site)==0)
knife.kind,knife.subtype=I.TOOL,57
assert(#m.surface_choices(adv,site)==0)
knife.subtype=58
assert(#m.surface_choices(adv,site)==0)
knife.subtype,knife.sharpness=54,0
assert(#m.surface_choices(adv,site)==0)
knife.sharpness=400
local surface_book,surface=surface_job(site,'smooth_wall','SmoothWall')
terrain[key(site)]=13
assert(m.advance(surface_book,adv,1) and surface.state=='completed')
surface_book,surface=surface_job(site,'engrave_wall','DetailWall',{type=3,id=2,subid=4})
local native_engraving={pos=site,artist=adv.hist_figure_id,art_id=2,art_subid=4,flags={floor=false}}
global.world.event.engravings:insert('#',native_engraving)
assert(m.advance(surface_book,adv,1) and surface.state=='completed')
assert(#m.surface_choices(adv,site)==0)
terrain[key(site)]=14
global.world.event.engravings:erase(0)
assert(#m.surface_choices(adv,site)==0)
local prior_position=adv.pos
adv.pos=site
surface_book,surface=surface_job(site,'smooth_floor','SmoothFloor')
terrain[key(site)]=15
assert(m.advance(surface_book,adv,1) and surface.state=='completed')
surface_book,surface=surface_job(site,'engrave_floor','DetailFloor')
native_engraving.flags.floor=true
native_engraving.artist=adv.hist_figure_id+1
global.world.event.engravings:insert('#',native_engraving)
assert(m.advance(surface_book,adv,1) and surface.state=='blocked')
global.world.event.engravings:erase(0)
surface_book,surface=surface_job(site,'engrave_floor','DetailFloor')
native_engraving.artist=adv.hist_figure_id
global.world.event.engravings:insert('#',native_engraving)
assert(m.advance(surface_book,adv,1) and surface.state=='completed')
global.world.event.engravings:erase(0)
terrain[key(site)]=10
d.tiletype.attrs[10].special=d.tiletype_special.SMOOTH
local built={original_tile=1,flags={},item_type=I.BLOCKS,item_subtype=-1,mat_type=420,mat_index=6}
constructions[key(site)]=built
assert(#m.surface_choices(adv,site)==0)
built.mat_type,built.mat_index=0,7
assert(#m.surface_choices(adv,site)==0)
built.mat_index=6
local passable=shop(site,B.FarmPlot,-1,nil)
building_occupancy=d.tile_building_occ.Impassable
assert(#m.surface_choices(adv,site)==0)
building_occupancy=d.tile_building_occ.Dynamic
assert(#m.surface_choices(adv,site)==1)
building_occupancy=d.tile_building_occ.Passable
surface_book,surface=surface_job(site,'engrave_floor','DetailFloor')
global.world.event.engravings:insert('#',native_engraving)
assert(m.advance(surface_book,adv,1) and surface.state=='completed')
assert(new_builds[key(site)]==passable)
global.world.event.engravings:erase(0)
new_builds[key(site)]=nil
adv.pos=prior_position
terrain[key(site)]=16
building_occupancy=0
surface_book,surface=surface_job(site,'engrave_wall','DetailWall')
native_engraving.flags.floor=false
global.world.event.engravings:insert('#',native_engraving)
assert(m.advance(surface_book,adv,1) and surface.state=='completed')
global.world.event.engravings:erase(0)
constructions[key(site)]=nil
print('Native stone finishing requires a held small knife, smooths its surface, and accepts the adventurer\'s matching artwork only.')

-- Workshop recipes retain their adjacent supply area.
local west,east,north=coords(62,63),coords(64,63),coords(63,62)
terrain[key(west)],terrain[key(east)],terrain[key(north)]=nil,nil,nil
local carpenter=shop(west,B.Workshop,W.Carpenters)
local second_carpenter=shop(east,B.Workshop,W.Carpenters)
shop(north,B.Workshop,W.Masons)
local wood_supply=material(adv,I.WOOD)
local another_wood=material(adv,I.WOOD)
local stone_supply=material(adv,I.BOULDER); stone_supply.material_flags={IS_STONE=true}
inventory={another_wood}
place(wood_supply,coords(64,64))
place(stone_supply,coords(62,64))
actions=m.action_catalog(adv,'work')
local indices={}
for _,action in ipairs(actions) do
    assert(not indices[action.recipe])
    indices[action.recipe]=action
end
assert(#actions==3 and indices['Carpenters/ConstructBed'].product==I.BED and indices['Carpenters/ConstructBed'].shop==W.Carpenters)
assert(indices['Carpenters/ConstructBlocks'].material_kind=='wood' and indices['Masons/ConstructBlocks'].material_kind=='stone')
local work=assert(m.action_choice(adv,'work','Carpenters/ConstructBed',east))
assert(work.building==second_carpenter.id and work.building~=carpenter.id)
assert(not m.action_choice(adv,'work','Carpenters/ConstructBed',north))
local materials=m.materials(adv,work)
assert(#materials==2 and materials[1].id==another_wood.id and materials[1].source=='inventory' and
    materials[2].id==wood_supply.id and materials[2].source=='ground' and key(materials[2].pos)==key(wood_supply.pos))
work.material_id=wood_supply.id
j=assert(m.begin(book,adv,work))
assert(j.material==wood_supply.id and m.advance(book,adv,j.remaining) and j.state=='completed')
assert(wood_supply.flags.removed and not another_wood.flags.removed and not stone_supply.flags.removed)
print('Workshop palette keeps separate material variants, picks the concrete shop and consumes only the chosen item from the nine tiles.')

adv.pos=coords(88,88)
global.window_x,global.window_y=83,83
adv.inventory={main_hand,off_hand}
local distant_tree=coords(96,89)
local unseen_pos,offscreen_pos=coords(97,89),coords(82,89)
for _,pos in ipairs{distant_tree,unseen_pos,offscreen_pos} do
    terrain[key(pos)]=2
    plants[key(pos)]={pos=pos,material=0,tree_info={dim_x=3,dim_y=3,body_height=3}}
end
hidden[key(unseen_pos)]=true
hidden[key(distant_tree)]=true
assert(#m.action_catalog(adv,'fell')==0)
assert(not m.action_choice(adv,'fell','fell_tree',unseen_pos))
assert(not m.action_choice(adv,'fell','fell_tree',offscreen_pos))
hidden[key(distant_tree)]=nil
assert(#m.action_catalog(adv,'fell')==1 and #m.options(adv,'fell')==0)
local distant=assert(m.action_choice(adv,'fell','fell_tree',distant_tree))
assert(distant.remote and distant.species=='oak')
distant.tool_id=second_axe.id
j=assert(m.begin(book,adv,distant))
assert(j.state=='blocked' and not j.anchor and j.w==1 and j.h==1 and not m.advance(book,adv,100))
assert(not m.resume(book,adv) and not adv.job.current_job)
book=copy(book)
j=book.fort_job
adv.pos=coords(95,89)
adv.inventory={main_hand}
assert(not m.resume(book,adv) and not j.anchor and not adv.job.current_job)
adv.inventory={main_hand,off_hand}
assert(m.resume(book,adv) and j.anchor.x==143 and j.remaining==j.total and m.advance(book,adv,1))
assert(m.cancel(book))

adv.pos=coords(88,88)
local distant_shop=coords(98,88)
local bld=shop(distant_shop,B.Workshop,W.Carpenters)
inventory={}
raw=material(adv,I.WOOD)
place(raw,coords(89,88))
assert(#m.action_catalog(adv,'work')==2 and #m.options(adv,'work')==0)
distant=assert(m.action_choice(adv,'work','Carpenters/ConstructBlocks',distant_shop))
assert(distant.remote and distant.building==bld.id)
distant.material_id=raw.id
j=assert(m.begin(book,adv,distant))
local old_outputs=outputs
assert(j.state=='blocked' and j.material==raw.id and not m.advance(book,adv,100) and outputs==old_outputs)
adv.pos=coords(97,88)
assert(not m.resume(book,adv) and not j.anchor and not raw.flags.removed)
place(raw,coords(96,88))
assert(m.resume(book,adv) and j.anchor and m.advance(book,adv,j.total) and j.state=='completed')
assert(outputs==old_outputs+4 and raw.flags.removed)
print('Distant non-building plans are constrained to revealed viewport tiles and wait for the original tool or material beside the worksite.')

do
    local next_tile=coords(distant_shop.x+1,distant_shop.y)
    new_builds[key(next_tile)]=bld
    adv.pos=next_tile
    api.job.getWorker=function(native) return native.worker end
    parked_workshop_job={id=42,flags={suspend=true}}
    local origin={x=distant_shop.x+48,y=distant_shop.y+48,z=distant_shop.z+2}
    local handoff={id=42,building=bld.id,owner=adv.hist_figure_id}
    local parked={owner=adv.hist_figure_id,building=bld.id,handoff=handoff,builtin={shop=W.Carpenters},
        state='blocked',target=origin,anchor=origin,inputs={},remaining=14}
    local unfinished={fort_job=parked}
    adv.pos=coords(distant_shop.x-1,distant_shop.y)
    assert(not m.resume(unfinished,adv) and parked.target==origin and parked.state=='blocked')
    adv.pos=next_tile
    assert(m.resume(unfinished,adv)==parked and parked.state=='active' and parked.target==parked.anchor)
    assert(parked.target.x==origin.x+1 and parked.remaining==14 and parked.handoff==handoff and m.check(unfinished,adv))
    adv.pos=coords(97,88)
end

local log_supply=material(adv,I.WOOD,2)
log_supply.mat_index=31
inventory={log_supply}
cart_defs[0]={id='ITEM_TOOL_WHEELBARROW',flags={WOOD_MAT=true},tool_use={d.tool_uses.HEAVY_OBJECT_HAULING}}
cart_defs[11]={id='ITEM_TOOL_MINECART',flags={WOOD_MAT=true},tool_use={d.tool_uses.TRACK_CART}}
for _,sub in ipairs{0,11} do
    local def=cart_defs[sub]
    local recipe='Carpenters/'..def.id
    local choice=assert(m.action_choice(adv,'work',recipe,distant_shop))
    choice.material_id=log_supply.id
    j=assert(m.begin(book,adv,choice))
    def.flags.WOOD_MAT=false
    assert(m.advance(book,adv,j.remaining) and j.state=='blocked' and not log_supply.flags.removed)
    assert(not m.action_choice(adv,'work',recipe,distant_shop))
    def.flags.WOOD_MAT=true
    assert(m.resume(book,adv) and m.advance(book,adv,j.remaining) and j.state=='completed')
    assert(vehicles[#vehicles].sub==sub and vehicles[#vehicles].mi==31)
    assert(not m.advance(book,adv,100))
end
assert(#vehicles==2 and log_supply.stack==1 and log_supply.flags.removed)
print('Wooden cart workshop jobs check the active native subtype and consume only the selected wood.')

-- A custom press requires both selected mechanisms from this world's raw.
do
    local requirements=vector()
    local partspec={item_type=I.TRAPPARTS,item_subtype=-1,mat_type=-1,mat_index=-1,quantity=2}
    requirements:insert('#',partspec)
    global.world.raws.buildings={workshops={{id=12,code='SCREW_PRESS',build_items=requirements}}}
    local previous_size=api.buildings.getCorrectSize
    api.buildings.getCorrectSize=function(w,h,kind,sub,custom,...)
        if sub==W.Custom then assert(custom==12);return false,1,1,0,0 end
        return previous_size(w,h,kind,sub,custom,...)
    end
    hold_hammer(true)
    adv.pos=coords(103,102)
    local target=coords(104,102)
    local one,two=material(adv,I.TRAPPARTS),material(adv,I.TRAPPARTS)
    inventory={one}
    assert(not m.build_choice(adv,'screw_press',target))
    inventory={one,two}
    local choice=assert(m.build_choice(adv,'screw_press',target))
    assert(choice.pair and choice.w==1 and choice.h==1)
    choice.material_id=one.id
    assert(#m.materials(adv,choice)==1 and m.materials(adv,choice)[1].id==two.id)
    choice.second_material=one.id
    assert(not m.begin({},adv,choice))
    choice.second_material=two.id
    local current={}
    assert(m.begin(current,adv,choice))
    assert(current.fort_job.material==one.id and current.fort_job.second_material==two.id)
    inventory={one}
    assert(m.advance(current,adv,1) and current.fort_job.state=='blocked' and not one.flags.in_building)
    partspec.quantity=3
    assert(not m.build_choice(adv,'screw_press',target))
end
print('Screw press validates the active raw, both selected mechanisms and their continued availability.')

-- Stand on the northwest edge. The far corner crosses both 16-tile blocks.
do
    adv.pos=coords(95,95)
    local bench=shop(adv.pos,B.Workshop,W.Carpenters)
    local far=coords(bench.x2,bench.y2)
    local outside=coords(adv.pos.x-1,adv.pos.y)
    local box=material(adv,I.BOX)
    local oak=material(adv,I.WOOD)
    box.contents={oak}
    local excluded=material(adv,I.WOOD)
    place(box,far)
    place(excluded,outside)
    local carried=material(adv,I.WOOD)
    inventory={carried}
    local choice=assert(m.action_choice(adv,'work','Carpenters/ConstructBed',adv.pos))
    local options=m.materials(adv,choice)
    assert(#options==2 and options[1].id==carried.id and options[2].id==oak.id
        and options[2].source=='ground' and key(options[2].pos)==key(far))
    local stored=material(adv,I.WOOD)
    bench.contained_items:insert('#',{item=stored,use_mode=d.building_item_role_type.TEMP})
    assert(#m.materials(adv,choice)==3)
    stored.flags.in_building=true
    assert(#m.materials(adv,choice)==2)
    box.flags.forbid=true
    assert(#m.materials(adv,choice)==1)
    box.flags.forbid=false
    choice.material_id=oak.id
    local current={}
    local job=assert(m.begin(current,adv,choice))
    place(box,outside)
    assert(m.advance(current,adv,1) and job.state=='blocked' and not oak.flags.removed)
    place(box,far)
    assert(m.resume(current,adv) and m.advance(current,adv,job.remaining))
    assert(job.state=='completed' and oak.flags.removed and not carried.flags.removed and not excluded.flags.removed)
end
print('Workshop footprint includes distant materials and container contents, rechecks movement, and excludes outside stock.')

do
    adv.id,adv.pos=1,coords(29,29)
    local bench=shop(adv.pos,B.Workshop,W.Carpenters)
    local log=material(adv,I.WOOD)
    inventory={log}
    local worker={id=3,hist_figure_id=4,pos=coords(30,29),job={},relationship_ids={PetOwner=-1},status2={limbs_grasp_count=2}}
    local stranger={id=5,hist_figure_id=6}
    local native={id=71}
    local handle={id=native.id,building=bench.id,recipe={id='bed',label='Make bed',shop=W.Carpenters,effort=44}}
    local removed,missing,reachable=false,true,true
    local tools={slot=1,tool='EDGE',name='Edged tool',reason='Missing workshop tool: Edged tool.'}
    global.adventure={interactions={party_core_members={adv.hist_figure_id},party_extra_members={worker.hist_figure_id}}}
    d.historical_figure={find=function(id) if id==worker.hist_figure_id then return {unit_id=worker.id} end end}
    d.unit={find=function(id) if id==worker.id then return worker end end}
    S.attrs={[S.CARPENTRY]={profession=54}}
    api.units.isActive=function() return true end
    api.units.getReadableName=function()return 'Urist' end
    test_handoffs={selection=function() return native,bench end,confirm=function(h) return {id=h.id,building=h.building} end,
        resolve=function() if not removed then return native,bench end end,
        unassigned=function() if reachable and not removed then return native,bench end end,
        remove=function() removed=true;return true end}
    test_builtins={matches_building=function()return true end,is_workshop_tool=function(_,slot) return slot==1 end,
        restore_splits=function(splits) assert(not splits) end,
        craft_skill=function()return S.CARPENTRY end,native_plan=function(_,actor,_,picks,_,_,materials_only)
            assert(picks[1].id==log.id and picks[1].slot==0 and #picks==1)
            if actor==worker and not materials_only and missing then return tools end
            return {complete=true}
        end}
    local collection={}
    local picks={{slot=0,id=log.id}}
    assert(m.prepare_companion_workshop(collection,adv,handle,picks).state=='pending')
    assert(not m.prepare_companion_workshop(collection,adv,handle,picks))
    collection=copy(collection)
    local work=collection.companion_workshop
    assert(not work.worker and not m.workshop_offer(collection,adv,stranger))
    local offer=assert(m.workshop_offer(collection,adv,worker))
    assert(offer.skill==S.CARPENTRY and offer.profession==54 and offer.missing_tool and offer.tool=='Edged tool')
    assert(not work.worker and not m.workshop_accept(collection,adv,worker,offer.id-1))
    reachable=false
    assert(not m.workshop_accept(collection,adv,worker,offer.id))
    reachable=true
    local agreed=assert(m.workshop_accept(collection,adv,worker,offer.id,12))
    assert(agreed.worker==worker.id and agreed.delay==12 and agreed.state=='blocked' and agreed.total==36)
    assert(work.handoff.worker==worker.id and not m.workshop_offer(collection,adv,worker))
    assert(not m.workshop_accept(collection,adv,worker,offer.id) and not m.cancel_workshop_preparation(collection,adv,offer.id))
    collection=copy(collection)
    assert(m.workshop_progress(collection,adv,worker).missing_tool and not m.workshop_progress(collection,adv,stranger))
    assert(m.workshop_personnel(collection,adv,bench.id).name=='Urist')
    assert(not m.workshop_cancel(collection,adv,stranger,offer.id))
    assert(m.workshop_cancel(collection,adv,worker,offer.id) and removed and not log.flags.removed)
    assert(not m.workshop_cancel(collection,adv,worker,offer.id) and not m.workshop_personnel(collection,adv,bench.id))
    missing,removed=false,false
    native.id,handle.id=72,72
    assert(m.prepare_companion_workshop(collection,adv,handle,picks))
    local ready=assert(m.workshop_accept(collection,adv,worker,handle.id))
    assert(ready.state=='agreed' and ready.reason==nil and ready.missing_tool==false)
end
print('Companion workshop persists an unassigned native job, validates one agreement, and guards read-only staff and cancellation.')
