-- One journey drives the travel map, the encounter loader and the local merchant.
local root='scripts/internal/resident-contracts/'
local now=0
local function vec()
    return {insert=function(self,_,v) self[#self+1]=v end,erase=function(self,i) table.remove(self,i) end}
end
local function pos(x,y,z)
    return {x=x,y=y,z=z,assign=function(self,p) self.x,self.y,self.z=p.x,p.y,p.z end}
end
local world={world_width=129,world_height=129,region_block={[0]={}},constructions={list={}}}
local block={army=vec()}
world.region_block[0][0]={_displace=function(_,y) assert(y==0);return block end}
local army_list=vec()
local units,hfs,nems,items={},{},{},{}
local places={[1]={id=1,x=96,y=96,pos={x=0,y=0},populace={nemesis={1,2}}},
    [2]={id=2,x=312,y=144,pos={x=0,y=0},populace={nemesis={}}}}
places[1].global_min_x,places[1].global_max_x,places[1].global_min_y,places[1].global_max_y=1,2,1,2
local adventure={menu=1,player_army_id=7,travel_not_moved=0,world_debug_army=vec()}
local function by_id(list)
    return function(id) return list[id] end
end
local player={id=7,pos=pos(6,6,0),members={},flags={player=true}}
local df={global={adventure=adventure,cur_year=0,cur_year_tick=0,army_next_id=40,
    world={world_data=world,armies={all=army_list},units={active=vec()},entities={all={}}}},
    army={new=function() return {pos=pos(),last_pos=pos(),members=vec(),flags={},squads={},
        delete=function(self) self.deleted=true end} end,
        find=function(id)
            if id==player.id then return player end
            for _,a in ipairs(army_list) do if a.id==id then return a end end
        end},
    historical_figure={find=by_id(hfs)},nemesis_record={find=by_id(nems)},army_nemesisst={},
    unit={find=by_id(units)},world_site={find=by_id(places)},whereabouts_type={army_died=2,wanderer=1,visitor=3},
    item={find=by_id(items)},unit_path_goal={AdventureMove=1,None=0},profession={MERCHANT=4}}
local actor={id=10,hist_figure_id=99,pos=pos(96,96,0)}
local function adult(id,nemid)
    local w={site_id=1,army_id=-1,flags={},abs_smm_x=0,abs_smm_y=0}
    local hf={id=id,died_year=-1,unit_id=id+100,nemesis_id=nemid,info={whereabouts=w}}
    local nem={id=nemid,figure=hf,save_file_id=9,member_idx=nemid}
    hfs[id],nems[nemid]=hf,nem
    return nem
end
local leader,guard=adult(21,1),adult(22,2)
local s={id=1,source=1,dest=2,kind='caravan',phase='outbound',left=0,at=2400,members={21,22},
    cargo={bars=22},goods={bars={quality=0}},cash=0}
local townstate={towns={['1']={x=0,y=0},['2']={x=0,y=0}}}
local saves,produced=0,0
local mods={freight_ledger={DAY=1200,WEEK=8400,route=function() end},living_realms_quality={},
    shop_roads={site_center=function(site) return {x=site.x,y=site.y} end},
    tracker={travelling=function(a) return a.menu==1 end},world_time={now=function() return now end},
    adventure_economy={shipments=function() return {s} end,get_state=function() return townstate end,
        save=function() saves=saves+1 end,hold_shipment=function(_,_,v) s.physicalized=v;return true end,
        decode_good=function() return 1,-1,0,1 end,currency=function() end},
    trade_policy={actor_trade=function() return true end,has_market=function() return true end},
    freight_station={close=function(a,b,r) return math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))<=r end},
    map_position={absolute=function(p) return p end,same=function(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end,
        copy=function(p) return pos(p.x,p.y,p.z) end,localize=function(p) return p end},
    world_sites={party=function() return {[99]=true} end,local_site=function() end,
        acceptance_position=function(u) return {x=u.pos.x//16,y=u.pos.y//16} end},
    trade={produce=function(unit)
        produced=produced+1
        local it={id=produced,getStackSize=function() return 1 end,holder=unit}
        items[it.id]=it
        return {it}
    end},freight_goods={can_supply=function() return true end,disburse=function() return {} end},
    livestock_access={walkable=function() return true end},social_gate={can_transact=function() return true end},
    freight_convoy_travel={},feedback={},freight_convoy_sale={},living_realms_bridge={},freight_custody={}}
local utils={erase_sorted=function(ids,id)
    for i,v in ipairs(ids) do if v==id then table.remove(ids,i);return end end
end,insert_sorted=function(ids,id)
    for _,v in ipairs(ids) do if v==id then return end end
    ids[#ids+1]=id;table.sort(ids)
end}
local env={df=df,dfhack={isMapLoaded=function() return true end,units={isDead=function() return false end,
    isChild=function() return false end,isBaby=function() return false end,isInvader=function() return false end,
    isActive=function(u) return not u.flags1.inactive end,
    teleport=function(u,p) u.pos:assign(p);return true end,getNemesis=function(u) return nems[hfs[u.hist_figure_id].nemesis_id] end,
    setPathGoal=function() end},maps={getTileBlock=function() return {} end,getTileFlags=function() return {},{} end,
    canWalkBetween=function() return true end}},require=function() return utils end,
    reqscript=function(path) return assert(mods[path:match('[^/]+$')],path) end}
local function loadmod(name)
    local mod=setmetatable({}, {__index=setmetatable(env,{__index=_G})})
    assert(loadfile(root..name..'.lua','t',mod))()
    mods[name]=mod
    return mod
end
local traffic=loadmod('adventure_economy_traffic')
mods.adventure_economy.shipment_position=function(ship,t) return traffic.location(townstate,ship,t) end
local route=loadmod('freight_convoy_route')
local army=loadmod('freight_convoy_army')
local convoys=loadmod('freight_convoys')
local x1,y1=route.position(s,0)
local x2,y2=route.position(s,650)
assert(x1==96 and y1==96 and x2>x1 and y2>y1)
assert(route.position(s,1110)==route.position(s,1199),'night camp drifted')
s.blocked_at,s.travel_due,s.at=500,2400,5000
assert(route.position(s,3200)==route.position(s,900),'closed pass drifted')
s.blocked_at,s.travel_due,s.at=nil,nil,2400
s.phase='returning'
assert(route.position(s,0)==312 and route.position(s,2400)==96)
s.phase='outbound'
army.update()
assert(#army_list==1 and #block.army==1 and #army_list[1].members==2 and s.road_army==40)
assert(hfs[21].info.whereabouts.army_id==40 and hfs[22].info.whereabouts.army_id==40)
army.update()
assert(#army_list==1 and #army_list[1].members==2 and #places[1].populace.nemesis==0)
now=650
army.update()
assert(army_list[1].pos.x==math.floor(x2/16),'its own marker must keep moving')
local other={id=50,pos=pos(33,44,0),members={{nemesis_id=leader.id}}}
army_list:insert('#',other)
hfs[21].info.whereabouts.army_id=50
local ax,ay,id=route.position(s,650)
assert(ax==536 and ay==712 and id==50)
other.members={}
assert(route.position(s,650)==x2,'stale army ID overrode the route')
-- Native map generation loads the two existing unit chunks. The local hook
-- must take these exact units, attach the original shelf and decline road barter.
adventure.menu,now=0,0
for _,nem in ipairs{leader,guard} do
    local h=nem.figure
    h.info.whereabouts.army_id=-1
    local u={id=h.unit_id,hist_figure_id=h.id,pos=pos(141,125,0),job={},flags1={inactive=true},path={goal=0}}
    units[u.id],nem.unit=u,u
end
convoys.hooks.map_tick(actor)
assert(s.projection.hfid==21 and s.projection.crew['2'].hfid==22 and produced==20 and s.physicalized)
assert(convoys.assigned(guard.unit)==s and items[1].holder==leader.unit)
local barter={personal=true,your_trader=actor}
assert(convoys.hooks.barter_pre(barter,actor,nil,{merchant=leader.unit})=='We trade only at our stop.')
assert(convoys.hooks.barter_pre(barter,actor,nil,{merchant=guard.unit})=='We trade only at our stop.')
convoys.hooks.reset()
convoys.hooks.map_tick(actor)
assert(produced==22 and s.projection.shelf['1'] and s.projection.shelf['22'] and s.projection.stock_ready)
local former=adult(31,3)
local delegate={id=131,hist_figure_id=31,pos=pos(97,98,0),job={},flags1={},path={goal=0}}
units[delegate.id],former.unit=delegate,delegate
s.projection.hfid,s.projection.delegate=31,true
df.inv_item_role_type={Hauled=1}
env.dfhack.items={
    getOwner=function(item) return item.owner end,
    getHolderUnit=function(item) return item.holder end,
    getContainer=function() end,
    moveToInventory=function(item,u) item.holder=u;return true end,
    setOwner=function(item,u) item.owner=u;return true end,
}
for _,item in pairs(items) do item.flags={};item.holder,item.owner=delegate,delegate end
convoys.hooks.reset()
convoys.hooks.map_tick(actor)
assert(s.projection.hfid==21 and not s.projection.delegate and produced==22)
assert(items[1].holder==leader.unit and items[2].owner==leader.unit and not convoys.assigned(delegate))
local journey_state={shipments={['1']=s},clock=2400,next_day=10000,letters={},towns={}}
s.phase,s.site,s.at,s.ticks='staying',2,2400,300
traffic.advance(journey_state,2400,{dispatch=false})
assert(s.phase=='returning' and s.at==2700 and s.physicalized)
traffic.advance(journey_state,2700,{dispatch=false})
assert(s.home_arrival==2700 and traffic.progress(s,3000)==0 and s.projection.shelf['1'])
local own=army_list[1]
adventure.world_debug_army:insert('#',own)
df.army_controller_goal_type={MOVE_TO_SITE=12}
own.controller_id=17
own.controller={id=17,goal=12,site_id=1,entity_id=-1,parent_id=-1,master_id=17,master_hf=-1,
    data={goal_move_to_site={goal_hfid=-1,goal_ent_id=-1,goal_epp_id=-1,goal_ab_id=-1,reason=-1,camp_profile={}}},
    commander_hf=-1,origin_task_id=8,origin_plot_id=-1,activity_id={},assigned_squads={},assigned_epp_entity_id={},section_type={}}
assert(not army.home(s) and not own.deleted,'an assigned native task keeps its controller')
own.controller.origin_task_id=-1
assert(army.home(s)==false and not own.deleted,'crew still visibly away from home')
leader.unit,guard.unit=nil,nil
df.whereabouts_type.settler=4
assert(army.home(s) and own.deleted and #block.army==0 and #adventure.world_debug_army==0)
assert(#army_list==1 and army_list[1]==other and not s.road_army)
assert(places[1].populace.nemesis[1]==1 and places[1].populace.nemesis[2]==2)

-- A hall with no loaded civzone can be far from the settlement center.
-- Entering the town alone must not expose its goods before reaching that hall.
local site=places[2]
site.global_min_x,site.global_max_x,site.global_min_y,site.global_max_y=0,10,0,10
site.realization={buildings={{id=0,min_x=48,max_x=60,min_y=90,max_y=98,added_abs_el_z=-1000000,flags={}}}}
s.phase,s.site,s.home_arrival,s.at='staying',2,nil,5500
s.dock={site=2,building=0,zone=-1,label='mead hall'}
army.arrive(s)
local dx,dy=route.position(s,now)
assert(dx==54 and dy==94 and s.docked_crew)
assert(hfs[21].info.whereabouts.site_id==2 and hfs[21].info.whereabouts.abs_smm_x==54//16)
assert(#site.populace.nemesis==2 and #places[1].populace.nemesis==0)
mods.freight_station.locate=function() end
mods.trade_policy.barter_refusal=function() end
mods.world_sites.local_site=function() return site end
mods.world_sites.local_position=function() return true end
df.global.world.map={region_x=0,region_y=0,region_z=0,x_count=160,y_count=160,z_count=3}
df.global.game={main_interface={adventure={barter={}}}}
leader.unit,guard.unit=units[121],units[122]
actor.pos:assign(pos(61,94,0))
convoys.hooks.reset()
convoys.hooks.map_tick(actor)
assert(s.dock.absolute.x==54 and s.dock.absolute.y==94)
barter.currency_trade={[0]=0}
local context={merchant=leader.unit,site=site}
assert(not convoys.hooks.barter_pre(barter,actor,nil,context) and context.convoy==s)
leader.unit.pos:assign(pos(96,96,0))
assert(convoys.hooks.barter_pre(barter,actor,nil,context)=='We trade only at our stop.')
print('Native convoy rosters, original carried items, moving/resting/blocked journeys and roadside barter OK')
