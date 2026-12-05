local actor={id=1,hist_figure_id=11,pos={x=1,y=1,z=0},flags1={},counters={unconscious=0}}
local clerk={id=2,hist_figure_id=22,pos={x=1,y=2,z=0},flags1={},counters={unconscious=0},role='clerk'}
local stranger={id=3,hist_figure_id=33,pos={x=1,y=2,z=0},flags1={},counters={unconscious=0}}
local site={id=4}
local dock={x=1,y=1,z=0}
local elsewhere={x=11,y=2,z=0}
local good='BAR:-1:0:8'
local units={[1]=actor,[2]=clerk,[3]=stranger}
local records={[22]={unit_id=2}}
local block={items={}}
local objects,persisted,receipt,writes={},nil,{},0
local rounds,accounted={},0
local other_jobs={}
local fail_move

local function item(id,count,holder,ground)
    local value={id=id,pos=dock,count=count,owner=holder,holder=ground and nil or holder,
        flags={on_ground=ground},specific_refs={},world_data_id=-1}
    function value:getQuality() return 0 end
    function value:getStackSize() return self.count end
    objects[id]=value
    block.items[#block.items+1]=id
    return value
end

local function same(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end
local env=setmetatable({
    df={item={find=function(id) return objects[id] end},unit={find=function(id) return units[id] end},
        historical_figure={find=function(id) return records[id] end},
        inv_item_role_type={Hauled=1},unit_relationship_type={PetOwner=1},
        global={cur_year=100,cur_year_tick=10,world={units={active={actor,clerk,stranger}}}}},
    dfhack={
        isWorldLoaded=function()return true end,
        persistent={getWorldData=function(_,default)return persisted or default end,
            saveWorldData=function(_,data) persisted=data;writes=writes+1 end},
        maps={getTileBlock=function()return block end,canWalkBetween=function()return true end},
        units={isAlive=function()return true end},
        items={
            getOwner=function(value)return value.owner end,getValue=function(value)return 12*value.count end,
            getContainedItems=function()return {} end,
            setOwner=function(value,owner)value.owner=owner;return true end,
            moveToGround=function(value,p)value.pos,value.holder,value.flags.on_ground=p,nil,true;return true end,
            moveToInventory=function(value,u)
                if value==fail_move then return false end
                value.holder,value.flags.on_ground=u,false;return true
            end,
            remove=function(value)value.flags.removed=true;value.flags.on_ground=false;return true end,
        },
    },
}, {__index=_G})
local job={id=1,source=9,dest=site.id,owner=actor.hist_figure_id,phase='hauling'}
local economy={
    item_key=function()return good end,
    batch=function(fn,...)return fn(...) end,
    set_shelf=function(site_id,id,item_good,count)
        assert(site_id==site.id and item_good==good)
        accounted=accounted+count
    end,
    job=function(id)return other_jobs[id] end,
    inspect_batch=function(entries,receiver,rows,opts)
        assert(receiver==clerk.hist_figure_id and opts.physical_custody)
        local ids={}
        for _,entry in ipairs(entries) do
            local reported=entry.id==job.id and job or other_jobs[entry.id]
            local evidence=entry.evidence
            assert(reported and reported.phase=='reported')
            assert(evidence.clerk==receiver and evidence.site==site.id and same(evidence.point,dock))
            reported.phase='settled'
            ids[#ids+1]=reported.id
        end
        rounds[#rounds+1]=ids
        receipt[#receipt+1]=rows
        return true
    end,
}
local modules={
    adventure_economy=economy,
    freight_station={can_report=function(unit,s) assert(s==site);return unit.role end,
        close=function(a,b,r)return a.z==b.z and math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))<=r end},
    trade_policy={route=function() return true end,item=function() return true end},
    world_sites={party=function()return {} end},
    world_items={inventory=function(unit)
        local out={}
        for _,value in pairs(objects) do if value.holder==unit and not value.flags.on_ground then out[#out+1]=value end end
        return out
    end},
    map_position={absolute=function(p)return p end,same=same},
    trade={saleable=function()return true end},
}
actor.relationship_ids,clerk.relationship_ids,stranger.relationship_ids={},{},{}
env.reqscript=function(path)return assert(modules[path:match('[^/]+$')],path) end
assert(loadfile('scripts/internal/resident-contracts/freight_custody.lua','t',env))()

local baseline=item(501,5,clerk,true)
local carry=item(601,5,actor,false)
local observed=env.observe(job,actor,dock)
assert(observed.baseline[good..'/0']==5 and next(observed.lots)==nil)
carry.count=3
local split=item(602,2,actor,true)
local bystander=item(701,1,stranger,true)
observed=env.observe(job,actor,dock)
assert(observed.lots['602'].count==2 and not observed.lots['501'] and not observed.lots['701'])
assert(not env.count(job,stranger,actor,site,dock,false) and #receipt==0)
assert(not env.count(job,clerk,actor,site,dock,false) and #receipt==0)

job.phase='reported'
env.tell(job,clerk,site)
env.checkpoint()
env.reset()
assert(env.book().orders['1'].lots['602'].count==2)
clerk.pos=elsewhere
assert(not env.passing(job,actor,site,dock) and #receipt==0)
clerk.pos={x=1,y=2,z=0}
assert(env.passing(job,actor,site,dock))
assert(#receipt==1 and #receipt[1]==1 and receipt[1][1].count==2 and receipt[1][1].value==24)
assert(not split.flags.removed and split.holder==clerk and split.owner==clerk)
assert(not baseline.flags.removed and not bystander.flags.removed)
assert(env.book().fort_receipts['602'].site==site.id and env.book().fort_receipts['602'].clerk==clerk.hist_figure_id)
assert(env.book().counted['602']==job.id and carry.count==3 and carry.owner==actor)
assert(not env.passing(job,actor,site,dock) and #receipt==1 and accounted==2)

job={id=2,dest=site.id,owner=actor.hist_figure_id,phase='hauling'}
carry.flags.removed,carry.holder=true,nil
env.observe(job,actor,dock)
env.observe(job,actor,dock)
assert(not env.count(job,clerk,actor,site,dock,true) and #receipt==1)
job.phase='reported'
env.tell(job,clerk,site)
local later_item=item(702,1,stranger,true)
assert(not env.count(job,clerk,actor,site,dock,true) and #receipt==1)
later_item.pos=elsewhere
assert(env.count(job,clerk,actor,site,dock,true) and #receipt==2 and #receipt[2]==0)
assert(not env.count(job,clerk,actor,site,dock,true) and #receipt==2 and writes>0)

job={id=3,dest=site.id,owner=actor.hist_figure_id,phase='hauling'}
local first=item(801,1,actor,false)
local second=item(802,1,actor,false)
env.observe(job,actor,dock)
for _,value in ipairs({first,second}) do env.dfhack.items.moveToGround(value,dock) end
env.observe(job,actor,dock)
job.phase='reported'
env.tell(job,clerk,site)
fail_move=second
assert(not env.count(job,clerk,actor,site,dock,true))
assert(first.flags.on_ground and first.owner==actor and second.flags.on_ground and second.owner==actor)
assert(#receipt==2 and job.phase=='reported')
fail_move=nil
assert(env.count(job,clerk,actor,site,dock,true) and #receipt==3 and #receipt[3]==2)

local west={id=4,source=6,dest=site.id,owner=actor.hist_figure_id,phase='hauling'}
local east={id=5,source=7,dest=site.id,owner=stranger.hist_figure_id,phase='hauling'}
local lost={id=6,source=8,dest=site.id,owner=actor.hist_figure_id,phase='hauling'}
other_jobs={[4]=west,[5]=east,[6]=lost}
local shared=item(901,1,actor,false)
env.observe(west,actor,dock)
env.begin_unload(east,dock)
env.observe(lost,actor,elsewhere)
env.dfhack.items.moveToGround(shared,dock)
local a=env.observe(west,actor,dock)
env.record_unload(east,clerk,site,dock,{shared})
local b=env.book().orders[tostring(east.id)]
assert(a.lots['901'] and b.lots['901'])
west.phase,east.phase,lost.phase='reported','reported','reported'
env.tell(west,clerk,site)
env.tell(lost,clerk,site)
job=east
assert(env.count(east,clerk,actor,site,dock,true) and #receipt==4)
assert(#receipt[4]==1 and receipt[4][1].id==shared.id and receipt[4][1].count==1 and accounted==5)
assert(#rounds[4]==2 and rounds[4][1]==west.id and rounds[4][2]==east.id)
assert(env.book().counted['901']==west.id and east.phase=='settled' and lost.phase=='reported')
job=west
assert(not env.count(west,clerk,actor,site,dock,true) and #receipt==4 and accounted==5)

print('Freight custody tracks owned drops and native splits, preserves unrelated goods, and counts a witnessed batch once.')
