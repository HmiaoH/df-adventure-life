-- Buildings and farm plots remembered across map reloads. The ledger never
-- guesses: it claims a native building that still exists, reports a verified
-- loss once, and only replays a build when the original item is still there.
--@ module=true
local positions=reqscript('internal/resident-contracts/map_position')
local feedback=reqscript('internal/resident-contracts/feedback')
local buildings=require('dfhack.buildings')
local B=df.building_type
local key='resident-contracts/structures/v1'
local MAX_RECORDS=256
local LOST_TICKS=28*1200
local CANCELLED_TICKS=7*1200
local cache

local NOTICES={
    lost='A building you completed here is no longer standing.',
    unfinished='An unfinished building here is gone.',
    conflict='Something else now occupies a place you built on.',
    restore_failed='Your lost building could not be restored.',
}

local function data()
    if not cache then
        cache=dfhack.persistent.getWorldData(key,{version=1,records={},notices={}})
        cache.records=cache.records or {}
        cache.notices=cache.notices or {}
    end
    return cache
end

local function save()
    dfhack.persistent.saveWorldData(key,cache)
end

function reset()
    cache=nil
end

local function clock()
    return {year=df.global.cur_year,tick=df.global.cur_year_tick}
end

local function ticks(stamp)
    return (stamp and stamp.year or 0)*403200+(stamp and stamp.tick or 0)
end

local function site_id()
    local site=dfhack.world.getCurrentSite and dfhack.world.getCurrentSite()
    return site and site.id or -1
end

local function kind_of(type_)
    if type_==B.FarmPlot then return 'farm' end
    if type_==B.Workshop then return 'workshop' end
    if type_==B.Furnace then return 'furnace' end
    if type_==B.Construction then return 'construction' end
    if type_==B.Hive then return 'hive' end
    if type_==B.NestBox then return 'nestbox' end
    if type_==B.Bookcase then return 'bookcase' end
    if type_==B.Trap then return 'trap' end
    return 'furniture'
end

local function record_id(kind,abs)
    return ('%s/%d/%d/%d'):format(kind,abs.x,abs.y,abs.z)
end

local function item_material(id)
    local item=id and df.item.find(id)
    if not item then return end
    local owner=dfhack.items.getOwner(item)
    return {item=id,mt=item:getActualMaterial(),mi=item:getActualMaterialIndex(),count=item:getStackSize(),
        type=item:getType(),subtype=item:getSubtype(),owner=owner and owner.id or -1}
end

local function within(pos,origin,w,h)
    return pos.z==origin.z and pos.x>=origin.x and pos.x<origin.x+w and
        pos.y>=origin.y and pos.y<origin.y+h
end

function capture(pos,w,h,original_construction)
    local tiles={}
    local m=df.tiletype_material
    for x=pos.x,pos.x+w-1 do
        for y=pos.y,pos.y+h-1 do
            local p={x=x,y=y,z=pos.z}
            local tt=dfhack.maps.getTileType(p)
            if original_construction then
                local tile=dfhack.constructions.findAtTile(p)
                if tile then tt=tile.original_tile end
            end
            local attr=tt and df.tiletype.attrs[tt]
            local des=dfhack.maps.getTileFlags(p)
            if not attr or not des then return end
            local material=attr.material
            if material==m.GRASS_LIGHT or material==m.GRASS_DARK or material==m.GRASS_DRY or material==m.GRASS_DEAD then
                material='grass'
            end
            tiles[#tiles+1]=('%s/%s/%s/%s/%s'):format(material,attr.shape,des.flow_size,
                des.subterranean and 1 or 0,des.geolayer_index or -1)
        end
    end
    return table.concat(tiles,':')
end

-- Ordinary creatures are allowed at the site. Check the native occupancy
-- of the actual building only when it is about to block a tile.
function completion_clear(bld)
    for x=bld.x1,bld.x2 do
        for y=bld.y1,bld.y2 do
            local _,occ=dfhack.maps.getTileFlags{x=x,y=y,z=bld.z}
            if occ and (occ.unit or occ.unit_grounded) and
                    (bld:getType()==B.Construction and bld:getSubtype()==df.construction_type.Wall
                    or bld.isImpassableAtCreation and bld:isImpassableAtCreation()
                    or bld.isImpassableTile and bld:isImpassableTile(x,y)) then
                return false
            end
        end
    end
    return true
end

local function matches(b,record)
    if not b then return false end
    if b:getType()~=record.type then return false end
    if record.subtype>=0 and b:getSubtype()~=record.subtype then return false end
    if record.custom and b:getCustomType()~=record.custom then return false end
    local pos=positions.localize(record.abs)
    return pos and b.x1==pos.x and b.y1==pos.y and b.z==pos.z
        and b.x2==pos.x+(record.w or 1)-1 and b.y2==pos.y+(record.h or 1)-1
end

local function queue_notice(record,code)
    local d=data()
    for _,notice in ipairs(d.notices) do
        if notice.id==record.id and notice.code==code and not notice.shown then return end
    end
    d.notices[#d.notices+1]={id=record.id,code=code,label=record.recipe or record.kind,shown=false}
    if #d.notices>8 then table.remove(d.notices,1) end
end

local function prune()
    local d=data()
    local now=ticks(clock())
    local remove={}
    for id,record in pairs(d.records) do
        local stamp=record.state=='cancelled' and record.cancelled or record.state=='lost' and record.lost
        local life=record.state=='cancelled' and CANCELLED_TICKS or LOST_TICKS
        if stamp and now-ticks(stamp)>life then remove[#remove+1]=id end
    end
    for _,id in ipairs(remove) do d.records[id]=nil end
    local count=0
    for _ in pairs(d.records) do count=count+1 end
    if count>MAX_RECORDS then
        local rows={}
        for id,record in pairs(d.records) do
            if record.state=='cancelled' or record.state=='lost' then rows[#rows+1]={id=id,record=record} end
        end
        table.sort(rows,function(a,b) return ticks(a.record.lost or a.record.cancelled) < ticks(b.record.lost or b.record.cancelled) end)
        for _,row in ipairs(rows) do
            if count<=MAX_RECORDS then break end
            d.records[row.id]=nil;count=count-1
        end
    end
end

-- Called when a construction first places its native building.
function begin(job,adv,bld,pos,w,h,ground)
    if not job or not bld or not pos then return end
    local abs=positions.absolute(pos)
    local type_=bld:getType()
    local kind=kind_of(type_)
    local first,second=item_material(job.build_item),item_material(job.second_material)
    local record={
        id=record_id(kind,abs),kind=kind,recipe=job.recipe,type=type_,subtype=bld:getSubtype(),
        custom=(bld:getCustomType()>=0) and bld:getCustomType() or nil,
        w=w or (bld.x2-bld.x1+1),h=h or (bld.y2-bld.y1+1),site=site_id(),owner=adv and adv.hist_figure_id or job.owner,
        abs=abs,local_snapshot=positions.localize(abs),anchor=job.anchor,ground=ground,job=job.id,
        state='building',build={id=bld.id,stage=bld:getBuildStage(),max=bld:getMaxBuildStage()},
        material=first,materials={first,second},material_count=job.second_material and 2 or (first and 1 or 0),
        items={},last_seen=clock(),
    }
    data().records[record.id]=record
    save()
    return record
end

local function find_by_job(job)
    if not job or not job.target then return end
    local d=data()
    for _,record in pairs(d.records) do
        if record.type and job.recipe==record.recipe and job.owner==record.owner and
                (not record.job or record.job==job.id) and
                record.abs.x==job.target.x and record.abs.y==job.target.y and record.abs.z==job.target.z then
            return record
        end
    end
end

function observe(job,bld)
    local record=find_by_job(job)
    if not record or not bld then return end
    record.build={id=bld.id,stage=bld:getBuildStage(),max=bld:getMaxBuildStage()}
    record.last_seen=clock()
    save()
end

function complete(job,bld)
    local record=find_by_job(job)
    if not record then return end
    record.state,record.completed='completed',clock()
    record.last_seen=clock()
    record.build={id=bld and bld.id or record.build.id,stage=bld and bld:getBuildStage() or record.build.stage,
        max=bld and bld:getMaxBuildStage() or record.build.max}
    for _,slot in ipairs(bld and bld.contained_items or {}) do
        if slot.item then record.items[tostring(slot.item.id)]=true end
    end
    save()
end

function cancel(job,reason)
    local record=find_by_job(job)
    if not record then return end
    record.state='cancelled'
    record.cancelled=clock()
    record.loss={year=df.global.cur_year,tick=df.global.cur_year_tick,reason=reason or 'cancelled'}
    save()
end

function forget(pos)
    local abs=positions.absolute(pos)
    local d=data()
    for _,record in pairs(d.records) do
        if record.abs.x==abs.x and record.abs.y==abs.y and record.abs.z==abs.z and
                record.state~='cancelled' then
            record.state='cancelled';record.cancelled=clock()
            record.loss={year=df.global.cur_year,tick=df.global.cur_year_tick,reason='removed'}
            save()
            return true
        end
    end
end

function record_farm(adv,plot,pos,w,h,ground)
    if not plot or not pos then return end
    local abs=positions.absolute(pos)
    local x1,y1=plot.x1 or pos.x,plot.y1 or pos.y
    local x2,y2=plot.x2 or x1+(w or 1)-1,plot.y2 or y1+(h or 1)-1
    local record={
        id=record_id('farm',abs),kind='farm',recipe='farm_plot',type=plot:getType(),subtype=-1,
        w=w or (x2-x1+1),h=h or (y2-y1+1),site=site_id(),
        owner=adv and adv.hist_figure_id or -1,abs=abs,local_snapshot=positions.localize(abs),ground=ground,
        state='completed',build={id=plot.id,stage=plot:getBuildStage(),max=plot:getMaxBuildStage()},
        items={},completed=clock(),last_seen=clock(),
    }
    data().records[record.id]=record
    save()
    return record
end

local function remember_id(record,id)
    record.prior_ids=record.prior_ids or {}
    record.prior_ids[tostring(id)]=true
end

local function installed(bld,materials)
    for _,part in ipairs(materials) do
        local found=false
        for _,slot in ipairs(bld.contained_items or {}) do
            if slot.item and slot.item.id==part.item then found=true;break end
        end
        if not found then return false end
    end
    return true
end

local function refresh_legacy(record,bld,pos)
    if record.ground then return end
    local part=record.material
    if record.kind~='farm' and (not part or not installed(bld,{part})) then return end
    local name=record.recipe
    local exact=item_material(part and part.item)
    if name=='screw_press' then return end
    record.ground=capture(pos,record.w,record.h,record.kind=='construction' and record.completed~=nil)
    record.material,record.materials=exact,{exact}
    record.material_count=exact and 1 or 0
end

-- Match a rebuilt building by its actual original components. A different
-- farm at the same coordinates is never an alias of the recorded field.
function claim(record)
    local pos=positions.localize(record.abs)
    if not pos or not dfhack.maps.getTileBlock(pos) then return nil,'offscreen' end
    local last={x=pos.x+record.w-1,y=pos.y+record.h-1,z=pos.z}
    if not dfhack.maps.getTileBlock(last) then return nil,'offscreen' end
    local b=dfhack.buildings.findAtTile(pos)
    if not b then return nil,'missing' end
    if not matches(b,record) then return nil,'conflict' end
    if b.id~=record.build.id then
        local materials=record.materials or {record.material}
        if #materials==0 or not installed(b,materials) then return nil,'conflict' end
        remember_id(record,record.build.id)
        record.build={id=b.id,stage=b:getBuildStage(),max=b:getMaxBuildStage()}
    else
        record.build.stage,record.build.max=b:getBuildStage(),b:getMaxBuildStage()
        refresh_legacy(record,b,pos)
    end
    record.last_seen=clock()
    return b
end

function recognizes_farm(old_id,plot)
    local abs=positions.absolute{x=plot.x1,y=plot.y1,z=plot.z}
    local record=data().records[record_id('farm',abs)]
    return record and record.build.id==plot.id and record.prior_ids and record.prior_ids[tostring(old_id)]
        and matches(plot,record)
end

function loaded_farms()
    local farms={}
    for _,record in pairs(data().records) do
        if record.kind=='farm' and record.completed and record.state~='cancelled' then
            local plot=df.building.find(record.build.id)
            if matches(plot,record) and plot:getBuildStage()==plot:getMaxBuildStage() then farms[#farms+1]=plot end
        end
    end
    return farms
end

local function ground_material(part,pos,record)
    local item=df.item.find(part.item)
    if not item then return end
    local f=item.flags
    if not f.on_ground or f.removed or f.garbage_collect or f.in_building or f.in_job or f.forbid or f.hidden or
            not within(item.pos,pos,record.w,record.h) or
            item:getActualMaterial()~=part.mt or item:getActualMaterialIndex()~=part.mi or
            item:getStackSize()~=part.count or item:getType()~=part.type or item:getSubtype()~=part.subtype then return end
    local owner=dfhack.items.getOwner(item)
    if (owner and owner.id or -1)~=part.owner then return end
    return item
end

local function may_rebuild(site)
    if not site then return true end
    local t=df.world_site_type
    return t and site.type~=t.PlayerFortress and site.type~=t.Cave and site.type~=t.Camp
end

local function restore(record,job,site)
    local working=job and job.owner==record.owner and job.id==record.job and job.structure==record.build.id
        and (job.state=='active' or job.state=='blocked')
    if not record.completed and not working or not record.ground or not may_rebuild(site) then return false end
    local pos=positions.localize(record.abs)
    if not pos or record.ground~=capture(pos,record.w,record.h) then return false end
    local parts,inside={},{}
    local materials=record.materials or {record.material}
    if record.kind~='farm' and #materials==0 then return false end
    if record.material_count and #materials~=record.material_count then return false end
    for _,part in ipairs(materials) do
        local item=ground_material(part,pos,record)
        if not item then return false end
        parts[#parts+1]=item
        inside[item.id]=positions.copy(item.pos)
    end
    if not dfhack.buildings.checkFreeTiles(pos,{x=record.w,y=record.h}) then return false end
    for x=pos.x,pos.x+record.w-1 do
        for y=pos.y,pos.y+record.h-1 do
            local at={x=x,y=y,z=pos.z}
            if dfhack.buildings.findAtTile(at) then return false end
            local block=dfhack.maps.getTileBlock(at)
            for _,id in ipairs(block.items) do
                if not inside[id] then
                    local item=df.item.find(id)
                    if item and item.flags.on_ground and positions.same(item.pos,at) and
                            (record.kind~='farm' or item:getType()~=df.item_type.SEEDS and
                                item:getType()~=df.item_type.PLANT) then return false end
                end
            end
        end
    end
    local b,occupied_completion
    local ok,err=pcall(function()
        b=assert(buildings.constructBuilding{type=record.type,subtype=record.subtype,
            custom=record.custom or -1,pos=pos,width=record.w,height=record.h,items=parts,
            full_rectangle=record.kind=='farm'},'Could not restore the building.')
        local native=b.jobs[0]
        assert(native and dfhack.job.removeJob(native),'Could not release the construction job.')
        local role=record.kind=='construction' and df.building_item_role_type.TEMP
            or df.building_item_role_type.PERM
        for _,part in ipairs(parts) do
            assert(dfhack.items.moveToBuilding(part,b,role,true),'Could not reinstall the original material.')
        end
        if record.kind=='farm' then for season=0,3 do b.plant_id[season]=-1 end end
        assert(matches(b,record) and dfhack.buildings.findAtTile(pos)==b,'The restored building did not verify.')
        if record.completed then
            occupied_completion=not completion_clear(b)
            assert(not occupied_completion,'The original building site is occupied.')
            if b:needsDesign() and b.design then
                b.design.flags.built=true
                b.design.hitpoints,b.design.max_hitpoints=80640,80640
            end
            b:setBuildStage(b:getMaxBuildStage())
            dfhack.buildings.completeBuild(b)
        else
            b:setBuildStage(math.min(record.build.stage,b:getMaxBuildStage()-1))
            job.structure=b.id
        end
        df.global.world.reindex_pathfinding=true
        remember_id(record,record.build.id)
        record.build={id=b.id,stage=b:getBuildStage(),max=b:getMaxBuildStage()}
        record.state=record.completed and 'restored' or 'building'
        record.loss,record.error=nil,nil
        record.restored=clock()
        record.last_seen=clock()
        save()
    end)
    if not ok then
        if b then
            b:setBuildStage(0)
            dfhack.buildings.deconstruct(b)
        end
        for _,part in ipairs(parts) do
            if not part.flags.in_building then dfhack.items.moveToGround(part,inside[part.id]) end
        end
        if not occupied_completion then
            record.state='restore_failed'
            record.lost=clock()
            record.error=tostring(err)
            if err then dfhack.printerr(err) end
            queue_notice(record,'restore_failed')
            save()
        end
    end
    return ok
end

function reconcile(adv,site,job)
    local d=data()
    local changed=false
    local site=site or (dfhack.world.getCurrentSite and dfhack.world.getCurrentSite())
    for _,record in pairs(d.records) do
        local here=record.site<0 or site and record.site==site.id
        if here and (record.state=='building' or record.state=='completed' or record.state=='restored'
                or record.state=='lost' or record.state=='conflict') then
            local b,why=claim(record)
            if b then
                if job and job.id==record.job and job.owner==record.owner and job.structure and
                        record.prior_ids and record.prior_ids[tostring(job.structure)] then job.structure=b.id end
                if record.state=='lost' or record.state=='conflict' then
                    record.state=record.completed and 'completed' or 'building'
                    record.loss=nil
                end
                changed=true
            elseif why=='missing' and restore(record,job,site) then
                changed=true
            elseif record.state~='restore_failed' and (why=='missing' or why=='conflict') then
                local previous=record.state
                local state=why=='conflict' and 'conflict' or 'lost'
                if previous~=state then
                    record.state=state
                    record.lost=clock()
                    record.loss={year=df.global.cur_year,tick=df.global.cur_year_tick,reason=why}
                    queue_notice(record,why=='conflict' and 'conflict' or
                        (record.completed and 'lost' or 'unfinished'))
                    changed=true
                end
            end
        end
    end
    if changed then prune();save() end
    return changed
end

function flush_notices(adv)
    local d=data()
    for _,notice in ipairs(d.notices) do
        if not notice.shown then
            notice.shown=true
            save()
            local line=NOTICES[notice.code] or NOTICES.lost
            feedback.show(line)
            return true
        end
    end
    return false
end

function count()
    local total=0
    for _ in pairs(data().records) do total=total+1 end
    return total
end
