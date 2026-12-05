local shop_site={id=9,type=1,global_min_x=2,global_max_x=4,global_min_y=1,global_max_y=3}
local keeper={id=101,unit_id=201,died_year=-1,profession=1}
local rival={id=102,unit_id=202,died_year=-1,profession=1}
local building={id=16,z=5,centerx=10,centery=11,site_realization_building_id=30,assigned_unit_id=keeper.unit_id,
    assigned_units={}}
local premises={id=30,type=7,civzone_id=building.id,flags={},building_info={shop=true,name={has_name=true}},role='Armorsmith'}
shop_site.realization={buildings={premises}}
shop_site.property_ownership={{profile=1,owner_hfid=keeper.id}}
local depot={id=17,z=5,centerx=20,centery=21,getBuildStage=function() return 3 end,getMaxBuildStage=function() return 3 end}
function building:getType() return 1 end
local native={TRADE_DEPOT={}}
local holder={id=2,positions={assignments={}}}
local modules={map_position={},livestock_access={},
    world_sites={local_position=function(site,x,y) return site==shop_site and x>=0 and y>=0 end,
        local_site=function() return shop_site end},
    catalog={shop_role=function(rb) return rb.role end,figure_shop=function(hf,site,role,id)
        if hf==keeper and site==shop_site and (not id or id==premises.id) and (not role or premises.role==role) then
            return {realization=30}
        end
    end},
    public_standing_world={home=function() return shop_site.id end},
    trade_policy={open_site=function(site) return site==shop_site end,actor_trade=function() return true end,
        jurisdiction=function() return holder,holder end},
}
local env=setmetatable({reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end,
    df={global={world={buildings={other=native}}},world_site_type={[1]='Town'},profession={[1]='ARMORER'},
        site_building_profile_type={SRB=1},building_type={Civzone=1},
        world_site={find=function(id) if id==shop_site.id then return shop_site end end},
        historical_figure={find=function(id) return id==keeper.id and keeper or id==rival.id and rival or nil end},
        unit={find=function(id) if id==keeper.unit_id then return {hist_figure_id=keeper.id} end end},
        building={find=function(id) if id==building.id then return building end end},
        building_civzonest={is_instance=function(_,b) return b==building end},
        site_realization_building_info_tree_housest={is_instance=function() return false end},
        site_realization_building_info_shop_housest={is_instance=function(_,info) return info.shop end}},
    dfhack={df2utf=function(s)return s end,translation={translateName=function() return 'Bronze Shields' end},
        buildings={containsTile=function(b,x,y) return x==b.centerx and y==b.centery end},
        units={isAlive=function() return true end}},
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/freight_station.lua','t',env))()

local receiving=assert(env.dock(shop_site))
assert(receiving.building==30 and receiving.keeper==keeper.id and receiving.label=='Bronze Shields')
assert(env.receiver(shop_site,receiving)==keeper.id)
assert(env.figure_official(keeper,shop_site,receiving)=='shopkeeper')
assert(not env.figure_official(rival,shop_site,receiving))
assert(not env.figure_official(keeper,shop_site))
assert(env.can_report_figure(keeper,shop_site,receiving)=='shopkeeper')
assert(not env.can_report_figure(rival,shop_site,receiving))
local merchant={hist_figure_id=keeper.id,pos={x=10,y=11,z=5}}
assert(env.arrived(receiving,merchant) and env.shop(shop_site,merchant).building==receiving.building)
merchant.pos.z=4
assert(not env.arrived(receiving,merchant) and not env.shop(shop_site,merchant))
native.TRADE_DEPOT[1]=depot
assert(env.dock(shop_site).depot==depot.id)
native.TRADE_DEPOT[1]=nil
building.assigned_unit_id=rival.unit_id
assert(not env.figure_official(keeper,shop_site,receiving))
shop_site.realization=nil
local ground=assert(env.dock(shop_site))
assert(ground.x==168 and ground.y==120 and ground.label=='central receiving ground')
print('Freight chooses a real depot, otherwise the exact registered local shop and its keeper, then fixed receiving ground.')
