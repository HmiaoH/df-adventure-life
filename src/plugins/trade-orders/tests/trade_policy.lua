local groups, sites, figures = {}, {}, {}
local function lookup(records)
    return {find=function(id) return records[id] end}
end

local CIV, GOV, PARENT, MEMBER, ENEMY, WAR, SKIRMISH = 1, 2, 4, 5, 6, 7, 8
local PLANT, ANIMAL, TROPHY, EAT = 0, 1, 2, 3
groups[10] = {id=10,type=CIV,resources={ethic={[PLANT]=1,[ANIMAL]=2,[TROPHY]=1,[EAT]=1}}}
groups[20] = {id=20,type=CIV,relations={diplomacy={state={}}}}
groups[30] = {id=30,type=CIV}
for id,civ in pairs{[11]=10,[21]=20,[31]=30} do
    groups[id] = {id=id,type=GOV,entity_links={{type=PARENT,target=civ}}}
end
sites[1] = {type=1,cur_owner_id=11,flag={SETTLED=true}}
sites[2] = {type=2,cur_owner_id=21,flag={SETTLED=true}}
sites[3] = {type=3,cur_owner_id=31,flag={SETTLED=true}}
sites[4] = {type=2,cur_owner_id=21,flag={SETTLED=true,RUINED=true}}
sites[5] = {type=1,cur_owner_id=11,flag={SETTLED=true},active_insurrection={{}}}
local function link(kind,id)
    return {entity_id=id,getType=function() return kind end}
end
figures[50]={civ_id=30,entity_links={link(MEMBER,31)}}
figures[51]={civ_id=30,entity_links={link(ENEMY,21)}}
figures[52]={civ_id=10,entity_links={link(MEMBER,11)}}

local metal={mode='inorganic',material={flags={IS_METAL=true}}}
local tree={mode='plant',material={flags={WOOD=true,STRUCTURAL_PLANT_MAT=true}}}
local leather={mode='creature',material={flags={LEATHER=true}}}
local remains={mode='creature',material={flags={BONE=true}},creature={caste={{flags={CAN_SPEAK=true,CAN_LEARN=true}}}}}
local materials={[0]=metal,[1]=tree,[2]=leather,[3]=remains}
local function obj(id,kind,material,grown,children,decorations)
    return {id=id,flags2={grown=grown},children=children,improvements=decorations,
        getType=function() return kind end,getActualMaterial=function() return material end,
        getActualMaterialIndex=function() return 0 end,hasImprovements=function() return decorations~=nil end}
end
local policy=setmetatable({df={historical_entity_type={Civilization=CIV,SiteGovernment=GOV},
    entity_entity_link_type={PARENT=PARENT},histfig_entity_link_type={MEMBER=MEMBER,ENEMY=ENEMY},
    diplomacy_state_type={TotalWar=WAR,Skirmishing=SKIRMISH},world_site_type={'ForestRetreat','DarkFortress','Town'},
    historical_entity=lookup(groups),historical_figure=lookup(figures),world_site=lookup(sites),
    ethic_type={KILL_PLANT=PLANT,KILL_ANIMAL=ANIMAL,MAKE_TROPHY_SAPIENT=TROPHY,EAT_SAPIENT_OTHER=EAT},
    ethic_response={[1]='UNTHINKABLE',[2]='JUSTIFIED_IF_SELF_DEFENSE'},item_type={'WOOD','ARMOR','BOX','PLANT','CORPSEPIECE'}},
    dfhack={matinfo={decode=function(mt) return materials[mt] end},
        items={getContainedItems=function(item) return item.children or {} end}}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/trade_policy.lua','t',policy))()

assert(policy.open_site(1) and policy.open_site(2) and policy.open_site(3))
assert(not policy.open_site(4) and not policy.open_site(5))
assert(policy.route(3,2,50))
local ok,why=policy.route(3,2,51)
assert(not ok and why=='enemy')
groups[20].relations.diplomacy.state={{group_id=31,relation=WAR}}
ok,why=policy.route(3,2,50)
assert(not ok and why=='war')
assert(not policy.route(2,3))
groups[20].relations.diplomacy.state={{group_id=30,relation=SKIRMISH}}
assert(not policy.route(3,2))
groups[20].relations.diplomacy.state={}
assert(policy.route(3,2,50))

local timber=obj(1,1,1)
local grown=obj(2,2,1,true)
local armour=obj(3,2,0)
local animal=obj(4,2,2)
local nested=obj(5,3,0,nil,{animal})
local decorated=obj(6,2,0,nil,nil,{{mat_type=1,mat_index=0}})
local edible=obj(7,4,1)
local bone=obj(8,5,3)
assert(policy.item(1,grown) and policy.item(1,armour) and policy.item(1,edible))
ok,why=policy.item(1,timber)
assert(not ok and why=='felled-wood')
ok,why=policy.item(1,nested)
assert(not ok and why=='animal-product')
ok,why=policy.item(1,decorated)
assert(not ok and why=='felled-wood')
ok,why=policy.item(1,bone)
assert(not ok and why=='sapient-remains')
assert(policy.good(3,'ARMOR:2:0:0') and not policy.good(1,'WOOD:-1:1:0'))
assert(policy.item(2,timber) and policy.item(2,nested))
assert(not policy.item(1,timber,50) and policy.item(1,edible,50))

local barter={good={[1]={timber,armour}},goodflag={[1]={{selected=false},{selected=true}}}}
assert(policy.barter_refusal(barter,50,52,1)==nil)
barter.goodflag[1][1].selected=true
assert(policy.barter_refusal(barter,50,52,1)=='We will take no goods made from felled trees.')
assert(policy.barter_refusal(barter,50,50,1)=='We will take no goods made from felled trees.')
assert(policy.barter_refusal(barter,51,nil,2)=='I will not bargain with an enemy of this settlement.')
print('Native trade policy recognizes open forest retreats and dark fortresses, two-way hostility and real item ethics.')
