local p={x=1,y=1,z=0}
local clerk={id=3,hist_figure_id=7,pos=p}
local elsewhere={id=4,hist_figure_id=8,pos=p}
local items,owners,holders={}, {}, {}
local piles={}
-- DFHack vectors are zero-based, including both the material table and the
-- selector. The raw plant index (5) differs from the wheat selector (1).
local function vec(a,b)return setmetatable({[0]=a,[1]=b},{__len=function()return 2 end})end
local materials={organic_types={[0]=vec(419,419)},organic_indexes={[0]=vec(22,5)}}
local block={designation={[1]={[1]={pile=true,flow_size=0}}},occupancy={[1]={[1]={item=false}}}}
local modules={
    freight_ledger={set_shelf=function(t,id) assert(math.type(id)=="integer");t.shelf[tostring(id)]=nil end},
    adventure_economy_world={item_key=function(i) return i.good end},
    map_position={absolute=function(pos) return pos end,same=function(a,b)return a.x==b.x and a.y==b.y end},
}
local env=setmetatable({
    df={item_type={[4]='PLANT'},organic_mat_category={Plants=0},item={find=function(id)return items[id]end},
        global={world={raws={mat_table=materials},buildings={other={STOCKPILE=piles}}}}},
    reqscript=function(name)return assert(modules[name:match('[^/]+$')])end,
    dfhack={items={getOwner=function(i)return owners[i]end,getHolderUnit=function(i)return holders[i]end,
        setOwner=function(i,u)owners[i]=u;return true end,getContainedItems=function()return {} end,
        moveToGround=function(i,where)i.pos=where;i.flags.on_ground=true;holders[i]=nil;return true end},
        maps={getTileBlock=function()return block end,canWalkBetween=function()return true end},
        units={isActive=function()return true end},buildings={containsTile=function()return true end}},
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/freight_fortress.lua','t',env))()
local town={shelf={}}
local world={towns={['11']=town}}
local book={fort_receipts={},counted={},orders={},shelves={['7']={}}}
for id=1,3 do
    local i={id=id,good='PLANT:-1:419:5',flags={},world_data_id=-1,specific_refs={},
        getType=function()return 4 end,getMaterial=function()return 419 end,getMaterialIndex=function()return 5 end,
        getQuality=function()return 2 end,getStackSize=function()return 15 end}
    if id<3 then items[id]=i end
    owners[i],holders[i]=id==2 and elsewhere or clerk,id==2 and elsewhere or clerk
    local row={site=11,clerk=7,good='PLANT:-1:419:5',count=15,quality=2,point=p,public=true}
    local k=tostring(id)
    town.shelf[k],book.shelves['7'][k],book.fort_receipts[k],book.counted[k]=row,row,row,81
end
assert(not env.receive(world,book,11) and not items[1].flags.on_ground)
piles[1]={x1=1,y1=1,x2=1,y2=1,z=0,canStoreItem=function()return false end,
    settings={flags={food=true},misc={allow_organic=true},food={plants=vec(true,false)}}}
assert(not env.receive(world,book,11) and not items[1].flags.on_ground)
piles[1].settings.food.plants[1]=true
piles[1].settings.misc.allow_organic=false
assert(not env.receive(world,book,11))
piles[1].settings.misc.allow_organic=true
assert(not env.receive(world,book,10))
assert(env.receive(world,book,11))
assert(items[1].flags.on_ground and not owners[items[1]] and not town.shelf['1'] and not book.fort_receipts['1'])
assert(town.fort_deliveries['1'].count==15 and town.fort_deliveries['1'].job==81)
assert(holders[items[2]]==elsewhere and book.fort_receipts['2'] and book.fort_receipts['3'])
assert(not env.receive(world,book,11))
env.df.item_type[5]='BAR'
local bar={id=4,good='BAR:-1:0:1',flags={},world_data_id=-1,specific_refs={},
    getType=function() return 5 end,getMaterial=function() return 0 end,getMaterialIndex=function() return 1 end,
    getQuality=function() return 0 end,getStackSize=function() return 1 end}
items[4],owners[bar],holders[bar]=bar,clerk,clerk
local bar_receipt={site=11,clerk=7,good=bar.good,count=1,quality=0,point=p,public=true}
town.shelf['4'],book.fort_receipts['4'],book.counted['4']=bar_receipt,bar_receipt,82
local pile=piles[1]
pile.settings.flags.bars_blocks,pile.settings.misc.allow_inorganic=true,true
pile.settings.bars_blocks={bars_mats=vec(true,false)}
assert(not env.receive(world,book,11) and owners[bar]==clerk)
pile.settings.bars_blocks.bars_mats[1]=true
pile.stockpile_flag={use_links_only=true}
assert(not env.receive(world,book,11) and owners[bar]==clerk)
pile.stockpile_flag.use_links_only=false
assert(env.receive(world,book,11) and bar.flags.on_ground and town.fort_deliveries['4'].count==1)
print('Fortress handoff releases the witnessed original once and waits for a suitable native stockpile.')
