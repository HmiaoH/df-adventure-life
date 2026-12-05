-- Resolve the same public receiving place after travelling or reloading the map.
--@ module=true
local coords=reqscript('internal/resident-contracts/map_position')
local sites=reqscript('internal/resident-contracts/world_sites')
local access=reqscript('internal/resident-contracts/livestock_access')
local catalog=reqscript('internal/resident-contracts/catalog')
local standing=reqscript('internal/resident-contracts/public_standing_world')
local policy=reqscript('internal/resident-contracts/trade_policy')

local places={market_square={1,'market square'},warehouse={2,'warehouse'},
    counting_house={3,'counting house'},courtyard={4,'public courtyard'},mead_hall={5,'mead hall'},
    castle_courtyard={6,'public courtyard'},meadow={7,'public meadow'}}
local local_trades={MERCHANT=true,TRADER=true,BROKER=true,CLERK=true,BOOKKEEPER=true,MANAGER=true}
local executive={TRADE=true,MANAGE_PRODUCTION=true,RECEIVE_DIPLOMATS=true,LAW_MAKING=true,
    ESTABLISH_COLONY_TRADE_AGREEMENTS=true,MAKE_TOPIC_AGREEMENTS=true}
local clerical={ACCOUNTING=true,RECORD_KEEPING=true}
local imports={GeneralImports=true,ImportedGoodsMarket=true}
local counter_roles={GeneralStore='GeneralImports',CraftsMarket='ImportedGoodsMarket',
    ClothingShop='ClothingImports',ExoticClothingShop='ClothingImports'}
local building_at,arrives_at
local trade_trees={MarketTree=true,ShapingTree=true,CountingHouse=true}

local function intact(rb)
    return not (rb.flags.ruined or rb.flags.abandoned or rb.flags.cz_ruined)
end

local function resident_figures(site)
    local result={}
    for _,id in ipairs(site.populace and site.populace.nemesis or {}) do
        local nem=df.nemesis_record.find(id)
        local hf=nem and nem.figure
        if hf and hf.died_year<0 then result[hf.id]=hf end
    end
    return result
end

local function loaded_zone(site,rb)
    local zone=rb.civzone_id>=0 and df.building.find(rb.civzone_id)
    if zone and df.building_civzonest:is_instance(zone) and zone.site_realization_building_id==rb.id
            and sites.local_position(site,zone.centerx,zone.centery) then return zone end
end

local function assigned_shopkeeper(hf,zone)
    if not zone then return end
    local assigned=false
    for _,b in ipairs(zone.contained_buildings or {}) do
        if df.building_shopst:is_instance(b) and b.owner then
            if b.owner.hist_figure_id==hf.id then return true end
            assigned=true
        end
    end
    if assigned then return false end
    if hf.unit_id>=0 and zone.assigned_unit_id==hf.unit_id then return true end
    for _,id in ipairs(zone.assigned_units or {}) do if id==hf.unit_id then return true end end
    if zone.assigned_unit_id>=0 or #zone.assigned_units>0 then return false end
end

local function recorded_shopkeeper(hf,dock)
    if not dock.chunk then return end
    local chunk=df.world_object_data.find(dock.chunk)
    for _,entry in ipairs(chunk and chunk.offloaded_buildings or {}) do
        local b=entry.building
        if b and b.creation_bld_num==dock.native_building then
            if dock.counter and df.building_shopst:is_instance(b) then
                return b.shop_flags.for_sale and b.owner~=nil and b.owner.hist_figure_id==hf.id
            end
            if df.building_civzonest:is_instance(b) and b.site_realization_building_id==dock.building then
                return assigned_shopkeeper(hf,b)
            end
        end
    end
end

local function open_counter(b,site)
    return b.owner and b.owner.hist_figure_id>=0 and b.shop_flags.for_sale and
        sites.local_position(site,b.centerx,b.centery)
end

local function counter_dock(site,hf,at)
    local best
    for _,b in ipairs(df.global.world.buildings.other.SHOP or {}) do
        if open_counter(b,site) and (not hf or b.owner.hist_figure_id==hf.id) and
                (not at or b.z==at.z and dfhack.buildings.containsTile(b,at.x,at.y)) and
                policy.actor_trade(b.owner,site) and (not best or b.id<best.id) then best=b end
    end
    if best then
        local holder=best.owner.hist_figure_id
        local role=counter_roles[df.shop_type[best.type]]
        return {site=site.id,counter=best.id,zone=best.id,label=role and 'shop counter' or 'market stall',
            counter_chunk=best.world_data_id>=0 and best.world_data_id or nil,
            counter_building=best.creation_bld_num>=0 and best.creation_bld_num or nil,
            role=role,shop=role,keeper=holder,holder=holder}
    end
end

local function registered_shop(hf,site,rb,role)
    local assigned=assigned_shopkeeper(hf,loaded_zone(site,rb))
    if assigned~=nil then return assigned end
    return catalog.figure_shop(hf,site,role,rb.id)~=nil
end

local function shop_name(rb,role)
    local info=rb.building_info
    local tree=df.site_realization_building_info_tree_housest:is_instance(info)
    local house=df.site_realization_building_info_shop_housest:is_instance(info)
    if (tree or house) and info.name.has_name then return dfhack.df2utf(dfhack.translation.translateName(info.name,true)) end
    if tree then return imports[role] and 'market tree' or 'shaping tree' end
    if imports[role] then return 'import shop' end
    return house and 'shop' or 'market stall'
end

local function add_live_holders(figures,zone)
    if not zone then return end
    local function add(unit)
        local hf=unit and df.historical_figure.find(unit.hist_figure_id)
        if hf and hf.died_year<0 then figures[hf.id]=hf end
    end
    for _,b in ipairs(zone.contained_buildings or {}) do
        if df.building_shopst:is_instance(b) then add(b.owner) end
    end
    if zone.assigned_unit_id>=0 then add(df.unit.find(zone.assigned_unit_id)) end
    for _,id in ipairs(zone.assigned_units) do add(df.unit.find(id)) end
end

local function shop_dock(site,preferred,at)
    local figures=preferred and {[preferred.id]=preferred} or resident_figures(site)
    if not preferred then
        for _,property in ipairs(site.property_ownership or {}) do
            if property.profile==df.site_building_profile_type.SRB and property.owner_hfid>=0 then
                local hf=df.historical_figure.find(property.owner_hfid)
                if hf and hf.died_year<0 then figures[hf.id]=hf end
            end
        end
    end
    local best,rank
    for _,rb in ipairs(site.realization and site.realization.buildings or {}) do
        local role=intact(rb) and catalog.shop_role(rb)
        if role and role~='NONE' then
            if not preferred then add_live_holders(figures,loaded_zone(site,rb)) end
            local score=imports[role] and 0 or 1
            for _,hf in pairs(figures) do
                if registered_shop(hf,site,rb,role) and policy.actor_trade(hf,site) and
                        (not rank or score<rank or score==rank and
                        (rb.id<best.building or rb.id==best.building and hf.id<best.holder)) then
                    local d={site=site.id,building=rb.id,zone=rb.civzone_id,label=shop_name(rb,role),
                        role=role,shop=role,keeper=hf.id,holder=hf.id}
                    if not at or arrives_at(d,at) then best,rank=d,score end
                end
            end
        end
    end
    return best
end

local function assigned_role(entity,hf,site,local_holder)
    local positions=entity and entity.positions
    for _,post in ipairs(positions and positions.assignments or {}) do
        if post.flags.active and post.histfig==hf.id and (post.st_id==site.id or post.st_id<0 and
                (local_holder or standing.home(hf)==site.id)) then
            for _,position in ipairs(positions.own) do
                if position.id==post.position_id then
                    for _,family in ipairs{executive,clerical} do
                        for name in pairs(family) do
                            local key=df.entity_position_responsibility[name]
                            if key and position.responsibilities[key] then return family==executive and 'manager' or 'clerk' end
                        end
                    end
                end
            end
        end
    end
end

function figure_official(hf,site,dock)
    if not hf or hf.died_year>=0 or not site or not policy.open_site(site) or not policy.actor_trade(hf,site) then return end
    if dock and (dock.keeper or dock.holder) then
        if hf.id~=(dock.keeper or dock.holder) then return end
        local recorded=recorded_shopkeeper(hf,dock)
        if recorded~=nil then return recorded and 'shopkeeper' or nil end
        if dock.counter then
            local b=building_at(dock)
            if b and open_counter(b,site) and b.owner.hist_figure_id==hf.id then return 'shopkeeper' end
            return
        end
        for _,rb in ipairs(site.realization and site.realization.buildings or {}) do
            if rb.id==dock.building and intact(rb) and registered_shop(hf,site,rb,dock.role or dock.shop) then
                return 'shopkeeper'
            end
        end
        return
    end
    local holder,civ=policy.jurisdiction(site)
    local capacity=assigned_role(holder,hf,site,not civ or holder~=civ) or
        civ~=holder and assigned_role(civ,hf,site,false)
    if capacity then return capacity end
    if standing.home(hf)==site.id and local_trades[df.profession[hf.profession]] and
            not catalog.figure_shop(hf,site) and not counter_dock(site,hf) then return 'clerk' end
end

function official(unit,site,dock)
    if not unit or not dfhack.units.isAlive(unit) then return end
    return figure_official(df.historical_figure.find(unit.hist_figure_id),site,dock)
end

function can_report_figure(hf,site,dock)
    return figure_official(hf,site) or dock and (dock.keeper or dock.holder) and figure_official(hf,site,dock)
end

function can_report(unit,site,dock)
    if not unit or not dfhack.units.isAlive(unit) then return end
    return can_report_figure(df.historical_figure.find(unit.hist_figure_id),site,dock)
end

function receiver(site,dock)
    if not site or not policy.open_site(site) then return end
    if dock and (dock.keeper or dock.holder) then
        local hf=df.historical_figure.find(dock.keeper or dock.holder)
        if figure_official(hf,site,dock) then return hf.id end
        return
    end
    local figures=resident_figures(site)
    local holder,civ=policy.jurisdiction(site)
    for _,entity in pairs{holder,civ} do
        for _,post in ipairs(entity.positions and entity.positions.assignments or {}) do
            if post.flags.active and post.histfig>=0 and not figures[post.histfig] and
                    (post.st_id==site.id or post.st_id<0 and entity==holder and holder~=civ) then
                local hf=df.historical_figure.find(post.histfig)
                if hf and hf.died_year<0 then figures[hf.id]=hf end
            end
        end
    end
    local best,rank
    for id,hf in pairs(figures) do
        local role=figure_official(hf,site,dock)
        local score=role=='manager' and 1 or role=='clerk' and 2 or role and 3
        if score and (not rank or score<rank or score==rank and id<best) then best,rank=id,score end
    end
    return best
end

-- The middle of the central embark tile is fixed even for a site which has
-- never been realized. Resolve its walkable ground height when the tile loads.
local function receiving_ground(site)
    local label=df.world_site_type[site.type]=='ForestRetreat' and 'central forest clearing' or 'central receiving ground'
    return {site=site.id,label=label,
        x=((site.global_min_x+site.global_max_x)//2)*48+24,
        y=((site.global_min_y+site.global_max_y)//2)*48+24}
end

function dock(site,keeper)
    if not site or not policy.open_site(site) then return end
    for _,b in ipairs(df.global.world.buildings.other.TRADE_DEPOT or {}) do
        if sites.local_position(site,b.centerx,b.centery) and b:getBuildStage()==b:getMaxBuildStage() then
            return {site=site.id,depot=b.id,label='trade depot',zone=b.id}
        end
    end
    local preferred=keeper and df.historical_figure.find(keeper)
    local shop=(preferred and (shop_dock(site,preferred) or counter_dock(site,preferred))) or
        shop_dock(site) or counter_dock(site)
    if shop then return shop end
    local best,rank
    for _,b in ipairs(site.realization and site.realization.buildings or {}) do
        local kind=df.site_realization_building_type[b.type]
        local spec=places[kind]
        if kind=='tree_house' and df.site_realization_building_info_tree_housest:is_instance(b.building_info) then
            local tree=df.tree_house_type[b.building_info.type]
            if tree=='MarketTree' then spec={1,'market tree'} end
            if tree=='CountingHouse' then spec={3,'counting tree'} end
        end
        if spec and intact(b)
                and (not rank or spec[1]<rank or spec[1]==rank and b.id<best.building) then
            best={site=site.id,building=b.id,zone=b.civzone_id,label=spec[2]}
            rank=spec[1]
        end
    end
    return best or receiving_ground(site)
end

-- SRB bounds are local tiles measured from the site's first 48-tile embark
-- square. They already are tiles and must not be multiplied by 16 or 48.
local function tree_bounds(d)
    if not d or not d.building or d.counter then return end
    local site=df.world_site.find(d.site)
    if not site or not site.realization then return end
    for _,rb in ipairs(site.realization.buildings) do
        if rb.id==d.building and intact(rb) and rb.building_info and
                df.site_realization_building_info_tree_housest:is_instance(rb.building_info) and
                trade_trees[df.tree_house_type[rb.building_info.type]] then
            local max_x=(site.global_max_x-site.global_min_x+1)*48-1
            local max_y=(site.global_max_y-site.global_min_y+1)*48-1
            if rb.min_x<0 or rb.max_x<rb.min_x or rb.max_x>max_x or rb.min_y<0 or
                    rb.max_y<rb.min_y or rb.max_y>max_y then return end
            local m=df.global.world.map
            local x,y=(site.global_min_x-m.region_x)*48,(site.global_min_y-m.region_y)*48
            local elevation=rb.added_abs_el_z
            return {site=site.id,building=rb.id,x1=x+rb.min_x,y1=y+rb.min_y,x2=x+rb.max_x,y2=y+rb.max_y,
                z=elevation and elevation>-1000000 and elevation-m.region_z or nil}
        end
    end
end

local function inside_tree_bounds(area,p)
    return p.x>=area.x1 and p.x<=area.x2 and p.y>=area.y1 and p.y<=area.y2
end

local function trade_tree(area,plant)
    return plant and plant.site_id==area.site and plant.srb_id==area.building and plant.tree_info and
        not plant.damage_flags.dead
end

local function tree_floor(area,p)
    if not inside_tree_bounds(area,p) or not dfhack.maps.getTileBlock(p) or not access.walkable(p,true) then return false end
    if area.z then return p.z==area.z end
    local find=dfhack.maps.getPlantAtTile
    if trade_tree(area,find(p)) then return true end
    if p.z>0 and trade_tree(area,find(p.x,p.y,p.z-1)) then return true end
    -- A ground meeting point can stand beside the registered trunk. Only
    -- the root level gets this allowance, not another canopy's platforms.
    for _,neighbor in ipairs(access.neighbors(p)) do
        local plant=find(neighbor)
        if trade_tree(area,plant) and plant.pos.z==p.z then return true end
    end
    return false
end

local function tree_landing(area,d,actor)
    local m=df.global.world.map
    local x1,x2=math.max(0,area.x1),math.min(m.x_count-1,area.x2)
    local y1,y2=math.max(0,area.y1),math.min(m.y_count-1,area.y2)
    if x1>x2 or y1>y2 then return end
    local levels,listed={},{}
    local function add_level(z)
        if z>=0 and z<m.z_count and not listed[z] then
            listed[z]=true
            levels[#levels+1]=z
        end
    end
    if area.z then
        add_level(area.z)
    else
        local hf=d.keeper and df.historical_figure.find(d.keeper)
        local keeper=hf and hf.unit_id>=0 and df.unit.find(hf.unit_id)
        if keeper and keeper.hist_figure_id==d.keeper and tree_floor(area,keeper.pos) then add_level(keeper.pos.z) end
        local plants=df.global.world.plants
        for _,list in ipairs{plants.tree_dry,plants.tree_wet} do
            for _,plant in ipairs(list) do
                if trade_tree(area,plant) then
                    for z=plant.pos.z,plant.pos.z+plant.tree_info.body_height do add_level(z) end
                end
            end
        end
    end
    local center_x,center_y=(area.x1+area.x2)//2,(area.y1+area.y2)//2
    for _,z in ipairs(levels) do
        local best,distance
        for y=y1,y2 do for x=x1,x2 do
            local score=math.abs(x-center_x)+math.abs(y-center_y)
            if not distance or score<distance then
                local p={x=x,y=y,z=z}
                if tree_floor(area,p) and dfhack.maps.canWalkBetween(actor.pos,p) then best,distance=p,score end
            end
        end end
        if best then return best end
    end
end

function arrives_at(d,p)
    local b=d and building_at(d)
    if not p then return false end
    if not b then
        local area=tree_bounds(d)
        if d and d.tree_landing and d.absolute and p.z~=coords.localize(d.absolute).z then return false end
        return area and tree_floor(area,p) or false
    end
    if b.z==p.z and dfhack.buildings.containsTile(b,p.x,p.y) then return true end
    if b:getType()==df.building_type.Civzone then
        for _,member in ipairs(b.contained_buildings or {}) do
            if member.z==p.z and dfhack.buildings.containsTile(member,p.x,p.y) then return true end
        end
    end
    return false
end

function arrived(d,actor)
    local site=actor and sites.local_site(actor)
    if not d or not site or site.id~=d.site then return false end
    if d.building or d.depot or d.counter then return arrives_at(d,actor.pos) end
    local p=locate(d,actor)
    if d.building or d.depot or d.counter then return arrives_at(d,actor.pos) end
    return close(actor.pos,p,2)
end

function shop(site,merchant)
    if not site or not merchant or not policy.actor_trade(merchant,site) then return end
    local at=sites.local_site(merchant)
    if not at or at.id~=site.id then return end
    local hf=df.historical_figure.find(merchant.hist_figure_id)
    if hf and hf.died_year<0 then return shop_dock(site,hf,merchant.pos) or counter_dock(site,hf,merchant.pos) end
end

function building_at(d)
    local site=df.world_site.find(d.site)
    if not site then return end
    local function matches(b)
        if not b or not sites.local_position(site,b.centerx,b.centery) then return false end
        if d.counter then
            return df.building_shopst:is_instance(b) and (b.id==d.counter or d.counter_chunk and d.counter_building and
                b.world_data_id==d.counter_chunk and b.creation_bld_num==d.counter_building)
        end
        if d.building then
            return b:getType()==df.building_type.Civzone and b.site_realization_building_id==d.building
        end
        return b:getType()==df.building_type.TradeDepot and (not d.depot or b.id==d.depot)
    end
    local known=d.zone and d.zone>=0 and df.building.find(d.zone)
    if matches(known) then return known end
    for _,b in ipairs(df.global.world.buildings.all) do
        if matches(b) then return b end
    end
end

function counters(site,keeper,dock)
    local result={}
    if not keeper or not dock or not arrived(dock,keeper) or dock.keeper~=keeper.hist_figure_id then return result end
    for _,b in ipairs(df.global.world.buildings.other.SHOP or {}) do
        if open_counter(b,site) and b.owner.id==keeper.id and
                (b.id==dock.counter or arrives_at(dock,{x=b.centerx,y=b.centery,z=b.z})) then
            result[#result+1]=b
        end
    end
    table.sort(result,function(a,b) return a.id<b.id end)
    return result
end

function proof(dock,p)
    local b=dock and building_at(dock)
    if not b or not p or b.world_data_id<0 or b.creation_bld_num<0 then return end
    local inside=arrives_at(dock,p)
    local at_edge=not dock.keeper and b.z==p.z and p.x>=b.x1-1 and p.x<=b.x2+1 and p.y>=b.y1-1 and p.y<=b.y2+1
    if inside or at_edge then
        return {chunk=b.world_data_id,building=b.creation_bld_num,realization=dock.building,counter=dock.counter,
            keeper=dock.keeper,role=dock.role}
    end
end

-- Choose a reachable floor tile once. Absolute tile coordinates survive local map shifts.
function locate(d,actor)
    if not d or not actor or not dfhack.isMapLoaded() then return end
    local site=sites.local_site(actor)
    if not site or site.id~=d.site then return end
    if d.x and not d.absolute and site.realization then
        local fixed=dock(site,d.receiver_hint)
        if fixed and (fixed.building or fixed.depot or fixed.counter) then
            d.x,d.y=nil,nil
            for key,value in pairs(fixed) do d[key]=value end
        end
    end
    if d.absolute then
        local p=coords.localize(d.absolute)
        return dfhack.maps.getTileBlock(p) and access.walkable(p,true) and
            (not d.tree_landing or arrives_at(d,p)) and p or nil
    end
    if not d.building and not d.depot and not d.counter and not d.x then
        local fixed=receiving_ground(site)
        d.label,d.x,d.y=fixed.label,fixed.x,fixed.y
    end
    if d.x then
        local map=df.global.world.map
        local x,y=d.x-map.region_x*48,d.y-map.region_y*48
        if x<0 or x>=map.x_count or y<0 or y>=map.y_count then return end
        for radius=0,8 do
            for dy=-radius,radius do for dx=-radius,radius do
                if math.max(math.abs(dx),math.abs(dy))==radius then
                    for z=map.z_count-1,0,-1 do
                        local p={x=x+dx,y=y+dy,z=z}
                        if dfhack.maps.getTileBlock(p) and access.walkable(p,true) and
                                dfhack.maps.canWalkBetween(actor.pos,p) then
                            d.absolute=coords.absolute(p)
                            return p
                        end
                    end
                end
            end end
        end
        return
    end
    local b=building_at(d)
    if not b then
        local area=tree_bounds(d)
        local p=area and tree_landing(area,d,actor)
        if p then d.absolute,d.tree_landing=coords.absolute(p),true end
        return p
    end
    local areas={b}
    if d.keeper and df.building_civzonest:is_instance(b) then
        for _,member in ipairs(b.contained_buildings or {}) do
            if member.z~=b.z then areas[#areas+1]=member end
        end
    end
    for _,area in ipairs(areas) do
        for radius=0,math.max(area.x2-area.x1,area.y2-area.y1)+1 do
            for dx=-radius,radius do for dy=-radius,radius do
                if math.abs(dx)==radius or math.abs(dy)==radius then
                    local p={x=area.centerx+dx,y=area.centery+dy,z=area.z}
                    if p.x>=area.x1-1 and p.x<=area.x2+1 and p.y>=area.y1-1 and p.y<=area.y2+1
                            and (not d.keeper or dfhack.buildings.containsTile(area,p.x,p.y))
                            and dfhack.maps.getTileBlock(p) and access.walkable(p,true)
                            and dfhack.maps.canWalkBetween(actor.pos,p) then
                        d.absolute=coords.absolute(p)
                        return p
                    end
                end
            end end
        end
    end
end

function close(a,b,r)
    return a and b and a.z==b.z and math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))<=r
end

function pretty(d)
    local site=df.world_site.find(d.site)
    local label=(d.label or 'receiving ground'):gsub('^[Tt]he ','')
    return ('the %s in %s'):format(label,site and dfhack.df2utf(sites.name(site)) or tostring(d.site))
end

function directions(actor,d)
    local p=locate(d,actor)
    if not p and d.x then
        local site=sites.local_site(actor)
        if site and site.id==d.site then
            local m=df.global.world.map
            p={x=d.x-m.region_x*48,y=d.y-m.region_y*48,z=actor.pos.z}
        end
    end
    if not p then
        local area=tree_bounds(d)
        if area then p={x=(area.x1+area.x2)//2,y=(area.y1+area.y2)//2,z=area.z or actor.pos.z} end
    end
    if not p then return pretty(d) end
    local dx,dy,dz=p.x-actor.pos.x,p.y-actor.pos.y,p.z-actor.pos.z
    local path={}
    if dx~=0 then path[#path+1]=('%d steps %s'):format(math.abs(dx),dx<0 and 'west' or 'east') end
    if dy~=0 then path[#path+1]=('%d steps %s'):format(math.abs(dy),dy<0 and 'north' or 'south') end
    if dz~=0 then path[#path+1]=('%d levels %s'):format(math.abs(dz),dz>0 and 'up' or 'down') end
    return pretty(d)..', '..(#path>0 and table.concat(path,' and ') or 'underfoot')
end

function personality(unit)
    local soul=unit and unit.status.current_soul
    local traits=soul and soul.personality.traits
    local function facet(name)
        local id=df.personality_facet_type[name]
        return traits and id and traits[id] or 50
    end
    return {generosity=facet('ALTRUISM'),greed=facet('GREED')}
end
