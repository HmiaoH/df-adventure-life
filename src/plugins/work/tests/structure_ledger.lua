-- Ledger claims native buildings by absolute tile, reports a verified loss
-- once, and restores only when the original item is still present.
local B={Workshop=1,Construction=2,FarmPlot=3,Hive=4,NestBox=5,Bookcase=6,Trap=7,Bed=8}
local map={region_x=10,region_y=20,region_z=5}
local store={}
local shown={}
local site={id=7,type=3}
local grounds,block={}, {items={501}}
local serial=100
local by_id,by_tile={},{}
local function key(p) return ('%d/%d/%d'):format(p.x,p.y,p.z) end
local function tile(x,y,z) return key({x=x,y=y,z=z}) end
local function new_building(type_,sub,x,y,z,w,h)
    serial=serial+1
    local b={id=serial,x1=x,y1=y,z=z,x2=x+(w or 1)-1,y2=y+(h or 1)-1,contained_items={},jobs={[0]={job_type=99}},plant_id={},stage=0,max=3,sub=sub or -1,custom=-1}
    function b:getType() return self.type_ or type_ end
    function b:getSubtype() return self.sub end
    function b:getCustomType() return self.custom end
    function b:getBuildStage() return self.stage end
    function b:setBuildStage(stage) self.stage=stage end
    function b:needsDesign() return false end
    function b:getMaxBuildStage() return self.max end
    by_id[b.id]=b
    for tx=b.x1,b.x2 do
        for ty=b.y1,b.y2 do by_tile[tile(tx,ty,b.z)]=b end
    end
    return b
end
local area=0*48+4
local absx,absy=map.region_x*48+area,map.region_y*48+3
local b1=new_building(B.Workshop,7,area,3,2,3,3)
local function item(id,mt,mi)
    return {id=id,mt=mt,mi=mi,pos={x=area,y=3,z=2},flags={on_ground=true},
        getType=function() return 43 end,getSubtype=function() return -1 end,
        getActualMaterial=function(self) return self.mt end,
        getActualMaterialIndex=function(self) return self.mi end,
        getStackSize=function() return 1 end}
end
local raw=item(501,419,1)
local env=setmetatable({},{__index=_G})
local function pos(p) return {x=p.x,y=p.y,z=p.z} end
env.df={building_type=B,job_type={ConstructBuilding=99},construction_type={Wall=1},
    building_item_role_type={PERM=2,TEMP=1},world_site_type={PlayerFortress=0,Cave=1,Camp=2},
    tiletype_material={SOIL=1},tiletype={attrs={[1]={material=1,shape=1}}},
    global={cur_year=12,cur_year_tick=100,world={map=map}}}
env.df.building={find=function(id) return by_id[id] end}
env.dfhack={
    printerr=function(...) print('ERR',...) end,
    persistent={getWorldData=function(k,default) return store[k] or default end,
        saveWorldData=function(k,v) store[k]=v end},
    world={getCurrentSite=function() return site end},
    maps={getTileBlock=function(p) return p.x>=0 and p.x<48 and p.y>=0 and p.y<48 and block end,
        getTileType=function() return 1 end,
        getTileFlags=function(p) return {flow_size=0,geolayer_index=0},grounds[key(p)] or {} end},
    buildings={findAtTile=function(p) return by_tile[key(p)] end,
        checkFreeTiles=function() return true end,
        completeBuild=function(b) b.stage=b.max end},
    items={getOwner=function(it) return it.owner end,
        moveToBuilding=function(it,b)
            b.contained_items[#b.contained_items+1]={item=it}
            it.flags.in_building,it.flags.on_ground=true,false
            return true
        end},
    job={removeJob=function() return true end},
}
env.require=function(name)
    assert(name=='dfhack.buildings')
    return {constructBuilding=function(spec)
        return new_building(spec.type,spec.subtype,spec.pos.x,spec.pos.y,spec.pos.z,spec.width,spec.height)
    end}
end
env.feedback={show=function(text) shown[#shown+1]=text end}
env.positions={absolute=function(p) return {x=map.region_x*48+p.x,y=map.region_y*48+p.y,z=map.region_z+p.z} end,
    copy=pos,same=function(a,b) return a and b and key(a)==key(b) end,
    localize=function(a) return {x=a.x-map.region_x*48,y=a.y-map.region_y*48,z=a.z-map.region_z} end}
env.reqscript=function(name)
    local short=name:match('[^/]+$')
    if short=='map_position' then return env.positions end
    if short=='feedback' then return env.feedback end
    return {}
end
assert(loadfile('scripts/internal/resident-contracts/structure_ledger.lua','t',env))()
local ledger=env

env.df.item={find=function(id) return id==raw.id and raw or nil end}
local job={owner=11,recipe='carpenter',target={x=absx,y=absy,z=map.region_z+2},build_item=raw.id,anchor={x=1,y=2,z=3}}
local footprint={x=area,y=3,z=2}
ledger.begin(job,{hist_figure_id=11},b1,footprint,3,3,ledger.capture(footprint,3,3))
local record=store['resident-contracts/structures/v1'].records['workshop/'..absx..'/'..absy..'/'..(map.region_z+2)]
assert(record and record.state=='building' and record.build.id==b1.id and record.material.item==raw.id)
assert(record.abs.x==absx and record.local_snapshot.x==area)

b1.stage=1
ledger.observe(job,b1)
assert(record.build.stage==1 and record.state=='building')
b1.stage=3
ledger.complete(job,b1)
assert(record.state=='completed' and record.completed)

-- A rebuilt map keeps the absolute place but may hand out a new building id.
local b2=new_building(B.Workshop,7,area,3,2,3,3)
b2.stage=3
b2.contained_items={{item=raw}}
by_tile[tile(area,3,2)]=b2
local claimed=ledger.claim(record)
assert(claimed and claimed.id==b2.id and record.build.id==b2.id and record.state=='completed')

-- A missing building is reported once, not deleted. No material is available yet.
for tx=area,area+2 do for ty=3,5 do by_tile[tile(tx,ty,2)]=nil end end
env.df.item={find=function() return nil end}
assert(ledger.reconcile({hist_figure_id=11},site))
assert(record.state=='lost' and record.loss.reason=='missing')
assert(ledger.flush_notices({hist_figure_id=11}))
assert(#shown==1)
assert(not ledger.flush_notices({hist_figure_id=11}))
assert(not ledger.reconcile({hist_figure_id=11},site))
assert(not ledger.flush_notices({hist_figure_id=11}),'a missing building is reported once')

-- The original material is still present, so the lost building is restored.
env.df.item={find=function(id) return id==raw.id and raw or nil end}
env.df.building_item_role_type={PERM=2,TEMP=1}
raw.owner={id=71}
assert(not ledger.reconcile({hist_figure_id=11},site) and record.state=='lost')
raw.owner=nil
local restored=ledger.reconcile({hist_figure_id=11},site)
assert(restored and record.state=='restored','the same material restores the building')
local restored_bld=assert(by_tile[tile(area,3,2)],'the restored building exists')
assert(restored_bld.contained_items[1].item==raw and #restored_bld.contained_items==1)
assert(not ledger.reconcile({hist_figure_id=11},site) or record.state=='restored')

-- Cancelling a job keeps a terminal record.
local job2={owner=11,recipe='carpenter',target={x=absx,y=absy,z=map.region_z+2},build_item=nil}
ledger.begin(job2,{hist_figure_id=11},new_building(B.Workshop,7,area,3,2,3,3),{x=area,y=3,z=2},3,3)
ledger.cancel(job2,'cancelled')
assert(store['resident-contracts/structures/v1'].records['workshop/'..absx..'/'..absy..'/'..(map.region_z+2)].state=='cancelled')

-- Farm records use the same absolute identity.
local plot=new_building(B.FarmPlot,-1,area,3,2,4,2)
plot.stage=plot.max
ledger.record_farm({hist_figure_id=11},plot,{x=area,y=3,z=2},4,2)
assert(store['resident-contracts/structures/v1'].records['farm/'..absx..'/'..absy..'/'..(map.region_z+2)].state=='completed')
print('structure ledger regressions passed')
