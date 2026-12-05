local good='BAR:-1:0:8'
local dock={x=21,y=42,z=7}
local town={id=4,cur_owner_id=-1,civ_id=-1}
local recorder={id=22,unit_id=-1,died_year=-1,profession=1,info={whereabouts={
    site_id=town.id,army_id=-1,cz_id=2,cz_bld_num=3,year=0,year_tick=199}}}
local real={id=901,count=2,pos=dock,flags={on_ground=true}}
function real:getStackSize() return self.count end
function real:getQuality() return 1 end
function real:getMaker() return 5 end
function real:getWear() return 0 end

local whereabouts=recorder.info.whereabouts
local offloaded={global_x=dock.x,global_y=dock.y,global_z=dock.z,container=-1,building=-1,item=real}
local jobs,book={}, {orders={},counted={}}
for id=1,3 do
    jobs[id]={id=id,dest=town.id,owner=id,phase='reported',dock={delivery={site=town.id}}}
    book.orders[tostring(id)]={remote={site=town.id,point=dock,building={chunk=2,building=id==3 and 99 or 3},
        at=200,notified={['22']=true},items={['901']={good=good,count=2,quality=1,value=24,maker=5,wear=0}}}}
end

local now,loaded,actual=210,false,nil
local batches,shelf,marked={}, {}, 0
local modules={
    adventure_economy={
        job=function(id) return jobs[id] end,
        item_key=function() return good end,
        batch=function(fn) return fn() end,
        inspect_batch=function(entries,clerk,rows,opts)
            assert(clerk==recorder.id and opts.authorized and opts.physical_custody)
            assert(#entries==2 and entries[1].id==1 and entries[2].id==2)
            local evidence=entries[1].evidence
            assert(evidence.kind=='offloaded-passage' and evidence.arrived==whereabouts.year_tick)
            assert(#rows==1 and rows[1].id==real.id and rows[1].count==2)
            for _,entry in ipairs(entries) do
                jobs[entry.id].phase,jobs[entry.id].evidence='settled',entry.evidence
            end
            batches[#batches+1]=rows
            return true
        end,
        set_shelf=function(site,id,key,count,base)
            assert(site==town.id and id==real.id and key==good and (count==0 or base==12))
            shelf[#shelf+1]=count
        end,
    },
    freight_custody={restore_staged=function() end,book=function() return book end,save=function() end,
        passing=function(job) assert(job==jobs[3]) end,
        mark_remote_count=function(job,items)
            marked=marked+1
            for id in pairs(items) do book.counted[id]=job.id end
        end},
    freight_station={can_report_figure=function(hf,site) return hf==recorder and site==town end},
    trade_policy={route=function() return true end,item=function() return true end},
    map_position={localize=function(p) return p end,same=function(a,b) return a==b end},
    public_standing_world={home=function(hf) assert(hf==recorder);return town.id end},
    world_time={now=function()return now end},
}
local env=setmetatable({
    reqscript=function(path) return modules[path:match('[^/]+$')] or {} end,
    df={global={world={world_data={object_data={{offloaded_items={offloaded}}}}}},
        historical_figure={find=function(id) if id==recorder.id then return recorder end end},
        historical_entity={find=function()end},world_site={find=function(id) if id==town.id then return town end end},
        profession={[1]='BOOKKEEPER'},item={find=function(id) if id==real.id then return actual end end}},
    dfhack={isMapLoaded=function() return loaded end,maps={getTileBlock=function() return loaded and {} end}},
}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/freight_remote.lua','t',env))()

env.update(nil,nil)
assert(#batches==0 and #shelf==0)
now,whereabouts.year_tick=245,242
offloaded.container=5
env.update(nil,nil)
assert(#batches==0 and #shelf==0)
now,whereabouts.year_tick=280,278
offloaded.container=-1
env.update(nil,nil)
assert(#batches==1 and #shelf==1 and shelf[1]==2)
assert(marked==2 and book.counted['901']==jobs[1].id and jobs[3].phase=='reported')
now=320
env.update(nil,nil)
assert(#batches==1 and #shelf==1)

loaded,actual,real.count,now=true,real,1,360
env.update(nil,town)
assert(#shelf==2 and shelf[2]==1 and book.orders['1'].remote.items['901'].count==1)
now,actual=400,nil
env.update(nil,town)
assert(#shelf==2)
now=440
env.update(nil,town)
assert(#shelf==3 and shelf[3]==0 and book.orders['1'].remote==nil and #batches==1)
print('Offloaded freight requires a later native dock visit, counts original IDs once and reconciles missing shelf stock.')
