-- Removal is committed against the physical item and an empty hand at click time.
local p={x=6,y=8,z=1}
local a={pos={x=5,y=7,z=1}}
local item={id=47,flags={in_building=true}}
local slot={item=item,use_mode=2}
local b={id=321,stage=3,contained_items={slot},jobs={},
    getType=function()return 1 end,getMaxBuildStage=function()return 3 end,
    getBuildStage=function(self)return self.stage end,setBuildStage=function(self,n)self.stage=n end,
    getUsers=function()end}
local hands,success,world_building,leading=1,true,b,false
local log={}
local placed_begin,placed_save,placed_steps=0,0,nil
local mods={fort_jobs={is_furniture=function(_,it)return it==item end},
    hands={cart_busy=function()return false end,free_hands=function()return hands end,
        led_animal=function()return leading end},
    feedback={show=function(s)table.insert(log,s)end},
    ['resident-contracts']={get_book=function()return {} end,
        save=function()placed_save=placed_save+1 end,
        begin_timed_work=function(unit,steps)
            assert(unit==a);placed_begin=placed_begin+1;placed_steps=steps
        end}}
local api={buildings={findAtTile=function()return world_building end,
    deconstruct=function(bl)
        assert(bl==b and bl.stage==0 and item.pos==a.pos and not item.flags.in_building)
        world_building=nil
        return true
    end},items={getReadableDescription=function()return '*oak table*' end,
    getContainedItems=function()return {} end,getGeneralRef=function()end,
    moveToGround=function(it,dest)
        assert(it==item and dest==a.pos and not it.flags.in_building)
        if success then it.pos=dest end
        return success
    end}}
local env=setmetatable({reqscript=function(n)return mods[n:match('[^/]+$')] end,dfhack=api,
    df={global={world={}}, item={find=function(id)return id==item.id and item or nil end},
        building_actual={is_instance=function()return true end},
        building_item_role_type={PERM=2},building_type={Table=1},
        general_ref_type={CONTAINS_UNIT=1}}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/furniture.lua','t',env))()
local function menu(open)
    local r={};env.add_rows(r,a,p,open);return r
end
local removal=assert(menu()[1])
hands=0;assert(#menu()==0);removal.run();assert(log[#log]=='Free a hand to remove furniture.')
hands,leading=1,true;assert(#menu()==0)
hands,leading=2,true;assert(#menu()==1)
leading=false
hands=1;b.jobs={true};removal.run();assert(b.stage==3 and item.flags.in_building)
b.jobs={};success=false;removal.run();assert(b.stage==3 and item.flags.in_building)
success=true;removal.run();assert(not world_building and item.pos==a.pos and not item.flags.in_building)
removal.run();assert(log[#log]=='The furniture is no longer here.')
-- Placing the item starts continuous work after the material is confirmed.
item.flags.on_ground=true
mods.fort_jobs.placement_choices=function()return {{recipe='table',material_id=item.id,label='Table'}} end
mods.fort_jobs.begin=function()return {state='active'} end
local rows=menu()
assert(#rows==1 and rows[1].text=='Table')
rows[1].run()
assert(placed_begin==1 and placed_save==1 and placed_steps==nil)
-- Two identically described items get a stable id so they stay distinct.
local same_item={id=48,flags={on_ground=true}}
env.df.item.find=function(id)
    if id==item.id then return item end
    if id==same_item.id then return same_item end
end
mods.fort_jobs.placement_choices=function()return {
    {recipe='table',material_id=item.id,label='Table'},
    {recipe='table',material_id=same_item.id,label='Table'}} end
local opened
local listed=menu(function(list) opened=list end)
assert(#listed==1)
listed[1].run()
assert(#opened==2 and opened[1].text~=opened[2].text)
assert(opened[1].text:match(' #47$') or opened[1].text:match(' #47 '))
assert(opened[2].text:match(' #48$') or opened[2].text:match(' #48 '))
print('Taking down furniture rechecks the target and hand, preserves occupied fittings, returns the exact item, keeps identical items distinct and starts placement continuously.')
