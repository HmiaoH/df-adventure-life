--@ module=true
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local resources=reqscript('internal/resident-contracts/resources')
local policy=reqscript('internal/resident-contracts/trade_policy')
local station=reqscript('internal/resident-contracts/freight_station')

local default_value={
    BAR=5, WOOD=3, BOULDER=3, PLANT=2, PLANT_GROWTH=2, SEEDS=1, CLOTH=7, THREAD=4,
    SKIN_TANNED=5, AMMO=2, WEAPON=10, ARMOR=12, ANVIL=10, MEAT=2, CHEESE=3, TOOL=8,
}
local stocked_types={
    STONE='BOULDER', METAL='BAR', WOOD='WOOD', ANVIL='ANVIL', THREAD='THREAD', CLOTH='CLOTH',
    LEATHER='SKIN_TANNED', QUIVER='QUIVER', BACKPACK='BACKPACK', FLASK='FLASK', BAG='BAG',
    TABLE='TABLE', CABINET='CABINET', CHAIR='CHAIR', BOX='BOX', BED='BED', MEAT='MEAT',
    CHEESE='CHEESE', POWDER='POWDER_MISC', AMMO='AMMO', ARMOR_BODY='ARMOR',
    ARMOR_PANTS='PANTS', ARMOR_GLOVES='GLOVES', ARMOR_BOOTS='SHOES', ARMOR_HELM='HELM',
    WEAPON_MELEE='WEAPON', WEAPON_RANGED='WEAPON', CLOTHING_BODY='ARMOR',
    CLOTHING_PANTS='PANTS', CLOTHING_GLOVES='GLOVES', CLOTHING_BOOTS='SHOES', CLOTHING_HELM='HELM',
}
local subtype_vectors={AMMO='ammo_id',ARMOR='armor_id',PANTS='pants_id',GLOVES='gloves_id',
    SHOES='shoes_id',HELM='helm_id',WEAPON='weapon_id',TOOL='tool_id'}
local merchant={MERCHANT=true,TRADER=true}
local guards={GUARD=true,AXEMAN=true,SWORDSMAN=true,SPEARMAN=true,HAMMERMAN=true,MACEMAN=true,
    CROSSBOWMAN=true,BOWMAN=true,LASHER=true}
local trades={CARPENTER='carpenter',BOWYER='carpenter',WOODCRAFTER='carpenter',MASON='mason',
    STONECRAFTER='mason',STONECUTTER='mason',WEAPONSMITH='smith',ARMORER='smith',METALCRAFTSMITH='smith',
    BLACKSMITH='smith',METALSMITH='smith',CLOTHIER='clothier',WEAVER='weaver',LEATHERWORKER='leatherworker'}
local profile_cache={}
local site_index,event_index=0,0
local minted_count,minted_materials
local traffic_metabolism={
    BAR=true,WOOD=true,BOULDER=true,PLANT=true,PLANT_GROWTH=true,SEEDS=true,THREAD=true,CLOTH=true,
    SKIN_TANNED=true,MEAT=true,CHEESE=true,
}

function good_key(item_type, subtype, mat_type, mat_index)
    if type(item_type)=='number' then item_type=df.item_type[item_type] end
    if type(item_type)~='string' or not df.item_type[item_type] or df.item_type[item_type]<0 or type(mat_type)~='number' or
            type(mat_index)~='number' then return end
    return ('%s:%d:%d:%d'):format(item_type,subtype or -1,mat_type,mat_index)
end

function decode_good(key)
    if type(key)~='string' then return end
    local name,sub,mt,mi=key:match('^([A-Z_]+):(%-?%d+):(%-?%d+):(%-?%d+)$')
    local kind=name and df.item_type[name]
    if kind then return kind,tonumber(sub),tonumber(mt),tonumber(mi) end
end

function item_key(item)
    return good_key(item:getType(),item:getSubtype(),item:getMaterial(),item:getMaterialIndex())
end

function base(key)
    local kind,_,mt,mi=decode_good(key)
    if not kind then return 1 end
    local info=dfhack.matinfo.decode(mt,mi)
    return (default_value[df.item_type[kind]] or 4)*(info and math.max(1,info.material.material_value) or 1)
end

function personality(figure)
    local profile=figure and figure.info and figure.info.personality
    local traits=profile and profile.personality.traits
    if not traits then return end
    return {greed=traits[df.personality_facet_type.GREED],
        generosity=traits[df.personality_facet_type.ALTRUISM]}
end

function coin_unit(civ, minted)
    local raw=civ and civ.entity_raw
    local values=raw and raw.currency_value
    if not values then return end
    local smallest
    if minted then
        local batches=df.global.world.coin_batches.all
        if minted_count~=#batches then
            minted_count,minted_materials=#batches,{}
            for _,batch in ipairs(batches) do
                if batch.entity>=0 and batch.mat_type==0 and batch.mat_index>=0 then
                    local materials=minted_materials[batch.entity] or {}
                    materials[batch.mat_index]=true
                    minted_materials[batch.entity]=materials
                end
            end
        end
        for idx in pairs(minted_materials[civ.id] or {}) do
            local price=idx<#values and values[idx] or 0
            if price>0 and (not smallest or price<smallest) then smallest=price end
        end
    else
        for _,face in ipairs(values) do
            if face>0 and (not smallest or face<smallest) then smallest=face end
        end
    end
    return smallest
end

function currency(site_id)
    local site=df.world_site.find(site_id)
    if not site then return end
    local holder,civ=policy.jurisdiction(site)
    local local_face=coin_unit(civ,true)
    if local_face then return civ.id,local_face end
    local checked,best,face={}
    for _,batch in ipairs(df.global.world.coin_batches.all) do
        local id=batch.entity
        if id>=0 and not checked[id] then
            checked[id]=true
            local mint=policy.civilization(df.historical_entity.find(id))
            if mint and not policy.enemy_entities(holder,mint) and not policy.enemy_entities(civ,mint) then
                local smallest=coin_unit(mint,true)
                if smallest and (not face or smallest<face or smallest==face and mint.id<best) then
                    best,face=mint.id,smallest
                end
            end
        end
    end
    return best,face
end

local function figures(site)
    local residents,carrier=0
    local issuer=station.receiver(site)
    for _,group in ipairs(site.populace.inhabitants) do residents=residents+math.max(0,group.count) end
    local escorts,industries,carriers={}, {},{}
    for _,id in ipairs(site.populace.nemesis) do
        local nem=df.nemesis_record.find(id)
        local figure=nem and nem.figure
        if figure and figure.died_year<0 then
            residents=residents+1
            local work=df.profession[figure.profession]
            local trade=trades[work] or guards[work] and 'guard'
            if trade then
                local entry=industries[trade] or {count=0,worker=figure.id}
                entry.count=entry.count+1
                industries[trade]=entry
            end
            if guards[work] then escorts[#escorts+1]=figure.id end
            if merchant[work] and figure.id~=issuer and policy.actor_trade(figure,site) then
                carriers[#carriers+1]=figure.id
                if not carrier or figure.id<carrier.id then carrier=figure end
            end
        end
    end
    table.sort(carriers)
    return residents,issuer and df.historical_figure.find(issuer),carrier,escorts,industries,carriers
end

local function stock_row(profile, kind, subtype, mat_type, mat_index, amount, rate)
    local key=good_key(kind,subtype,mat_type,mat_index)
    if not key or not dfhack.matinfo.decode(mat_type,mat_index) then return end
    profile.stock[key]=(profile.stock[key] or 0)+amount
    profile.goods[key]={base=base(key)}
    if rate and rate>0 then profile.supply[key]=(profile.supply[key] or 0)+rate end
end

local function subtype_for(civ, kind, ranged)
    local token=subtype_vectors[kind]
    if not token then return -1 end
    if not civ then return end
    local choices=civ.entity_raw and civ.entity_raw.equipment[token]
    for _,subtype in ipairs(choices or {}) do
        local raw=dfhack.items.getSubtypeDef(df.item_type[kind],subtype)
        if raw and (kind~='WEAPON' or (raw.ranged_ammo~='')==ranged) then return subtype end
    end
end

local function read_stock(profile, site, civ)
    if not site.resource_pile then return end
    for _,allotment in ipairs(site.resource_pile.allotment) do
        local kind=df.resource_allotment_specifier_type[allotment.allotment]
        local item_type=kind and stocked_types[kind]
        if item_type or kind=='CROP' then
            local zone=df.resource_allotment_data.find(allotment.production_zone_index)
            local specs=zone and zone.resource_allotments[allotment.allotment]
            if specs then
                for index=0,math.min(#allotment.count,#specs)-1 do
                    local count,spec=allotment.count[index],specs[index]
                    if count>0 and spec then
                        if kind=='CROP' then
                            local raw=df.global.world.raws.plants.all[spec.plant_type]
                            local defs=raw and raw.material_defs
                            local growth=raw and spec.growth_index>=0 and raw.growths[spec.growth_index]
                            if growth then
                                stock_row(profile,growth.item_type,growth.item_subtype,growth.mat_type,growth.mat_index,
                                    count,math.sqrt(count)/4)
                            elseif defs then
                                stock_row(profile,'PLANT',-1,defs.type.basic_mat,defs.idx.basic_mat,
                                    count,math.sqrt(count)/4)
                            end
                        else
                            local sub=subtype_for(civ,item_type,kind=='WEAPON_RANGED')
                            if sub then
                                local rate=traffic_metabolism[item_type] and math.sqrt(count)/5
                                stock_row(profile,item_type,sub,spec.mat_type,spec.mat_index,count,rate)
                            end
                        end
                    end
                end
            end
        end
    end
end

function profile(site_id)
    if profile_cache[site_id]~=nil then return profile_cache[site_id] or nil end
    local site=df.world_site.find(site_id)
    if not site then return end
    local holder,civ=policy.jurisdiction(site)
    local people,issuer,carrier,escorts,industries,carriers=figures(site)
    people=math.max(people,site.resident_count or 0)
    local market=policy.has_market(site)
    if people==0 and not market then
        profile_cache[site_id]=false
        return
    end
    local info={site=site_id,holder=holder and holder.id,civ=civ and civ.id,x=site.pos.x,y=site.pos.y,
        market=market,people=people,coin_unit=coin_unit(civ),issuer=issuer and issuer.id,carrier=carrier and carrier.id,
        personality=personality(issuer),escorts=escorts,industries=industries,carriers=carriers,stock={},supply={},goods={}}
    read_stock(info,site,civ)
    if next(info.stock)==nil then
        local env=resources.at(site)
        if env.stone then stock_row(info,'BOULDER',-1,env.stone.mt,env.stone.mi,0,0.5) end
        for _,tree in pairs(env.trees) do stock_row(info,'WOOD',-1,tree.mt,tree.mi,0,0.5) end
        for _,ingredient in ipairs(env.ingredients) do
            if ingredient.type~=df.item_type.FISH then
                stock_row(info,ingredient.type,-1,ingredient.mt,ingredient.mi,0,0.75)
            end
        end
    end
    profile_cache[site_id]=info
    return info
end

function town(state, site_id, now)
    local t=state.towns[tostring(site_id)]
    if t then
        local site=df.world_site.find(site_id)
        local holder,civ=policy.jurisdiction(site)
        local current=holder and holder.id
        local realm=civ and civ.id
        if t.holder~=current or t.civ~=realm or not t.industries or not t.carriers or t.profile_season~=now//100800 then
            profile_cache[site_id]=nil
            local info=profile(site_id)
            if info then
                t.holder,t.civ,t.market=current,realm,info.market
                t.issuer,t.carrier,t.escorts,t.personality=info.issuer,info.carrier,info.escorts,info.personality
                t.industries,t.carriers,t.profile_season=info.industries,info.carriers,now//100800
                t.people=info.people
            end
        end
        return t
    end
    local info=profile(site_id)
    if info then return ledger.town(state,info,now) end
end

local function build_link(state, a, b, road, now, way, kind, construction)
    local left,right=town(state,a,now),town(state,b,now)
    if not left or not right or a==b or ledger.route(state,a,b) and not road then return end
    local dx,dy=math.abs(left.x-right.x),math.abs(left.y-right.y)
    local dist=math.max(dx,dy)+0.4*math.min(dx,dy)
    if way and #way>=4 then dist=math.max(dist,#way/2-1) end
    local ticks=math.max(ledger.DAY,math.ceil(dist*(road and 0.6 or 1.2)*ledger.DAY))
    local cold,high_pass=false,false
    for i=1,#(way or {})-1,2 do
        local biome=dfhack.maps.getRegionBiome(way[i],way[i+1])
        if biome then
            local kind=df.biome_type[dfhack.maps.getBiomeType(way[i],way[i+1])]
            cold=cold or kind=='GLACIER' or kind=='TUNDRA'
            high_pass=high_pass or biome.elevation>=150
        end
    end
    ledger.route(state,a,b,{ticks=ticks,distance=dist,road=road,cold=cold,high_pass=high_pass,kind=kind or (road and 'road' or 'local'),
        way=way,way_from=a,construction=construction})
end

local function traversable(a,b)
    local steps=math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))
    local way={a.x,a.y}
    for i=1,steps-1 do
        local x=math.floor(a.x+(b.x-a.x)*i/steps+0.5)
        local y=math.floor(a.y+(b.y-a.y)*i/steps+0.5)
        local tile=dfhack.maps.getRegionBiome(x,y)
        if not tile or tile.elevation<100 then return end
        way[#way+1]=x
        way[#way+1]=y
    end
    way[#way+1]=b.x
    way[#way+1]=b.y
    return way
end

function local_routes(state, site_id, now)
    local local_town=town(state,site_id,now)
    if not local_town or not local_town.x then return end
    local candidates={}
    for _,other in ipairs(df.global.world.world_data.sites) do
        local dx,dy=math.abs(local_town.x-other.pos.x),math.abs(local_town.y-other.pos.y)
        if other.id~=site_id and math.max(dx,dy)<=4 and policy.route(site_id,other) then
            candidates[#candidates+1]={site=other.id,distance=dx+dy}
        end
    end
    table.sort(candidates,function(a,b)
        if a.distance~=b.distance then return a.distance<b.distance end
        return a.site<b.site
    end)
    local count=0
    for _,entry in ipairs(candidates) do
        local other=town(state,entry.site,now)
        if other and other.people>0 then
            local path=traversable(local_town,other)
            if path then
                build_link(state,site_id,other.site,false,now,path)
                count=count+1
                if count>=3 then break end
            end
        end
    end
end

function survey_pending()
    return site_index<#df.global.world.world_data.sites or event_index<#df.global.world.history.events
end

function survey(state,now)
    local wd=df.global.world.world_data
    local native_sites=df.global.world.world_data.sites
    for i=site_index,math.min(site_index+11,#native_sites-1) do
        local site=native_sites[i]
        if site then
            local info=town(state,site.id,now)
            if info and (info.market or info.issuer) then local_routes(state,site.id,now) end
        end
        site_index=i+1
    end
    if site_index<#native_sites then return false end
    local events=df.global.world.history.events
    local road,tunnel=df.world_construction_type.ROAD,df.world_construction_type.TUNNEL
    local constructions=wd.constructions.list
    local kinds
    for i=event_index,math.min(event_index+1799,#events-1) do
        local event=events[i]
        if event and event:getType()==df.history_event_type.TRADE and event.source_site>=0 and event.dest_site>=0
                and event.source_site~=event.dest_site and event.account_shift~=0
                and event.id>(state.last_native_trade or -1) then
            ledger.record_commerce(state,event.source_site,event.dest_site,math.abs(event.account_shift))
            state.last_native_trade=event.id
        end
        if event and event:getType()==df.history_event_type.CREATED_WORLD_CONSTRUCTION and
                event.master_construction<0 and event.site1>=0 and event.site2>=0 then
            if not kinds then
                kinds={}
                for _,construction in ipairs(constructions) do kinds[construction.id]=construction end
            end
            local work=kinds[event.construction]
            local kind=work and work:getType()
            if kind==road or kind==tunnel then
                local path={}
                for _,square in ipairs(work.square_obj) do
                    path[#path+1]=square.region_pos.x
                    path[#path+1]=square.region_pos.y
                end
                local first=df.world_site.find(event.site1)
                if first and #path>=4 then
                    local function distance(x,y) return math.abs(first.pos.x-x)+math.abs(first.pos.y-y) end
                    if distance(path[1],path[2])>distance(path[#path-1],path[#path]) then
                        local reverse={}
                        for i=#path-1,1,-2 do
                            reverse[#reverse+1]=path[i]
                            reverse[#reverse+1]=path[i+1]
                        end
                        path=reverse
                    end
                end
                build_link(state,event.site1,event.site2,true,now,path,kind==tunnel and 'tunnel' or 'road',event.construction)
            end
        end
        event_index=i+1
    end
    return event_index>=#events
end

function living(hfid)
    local hf=hfid and df.historical_figure.find(hfid)
    return hf and hf.died_year<0
end

function reset()
    profile_cache={}
    site_index,event_index=0,0
    minted_count,minted_materials=nil,nil
end

local function market_location(figure,site)
    if not figure or figure.died_year>=0 then return end
    local place=figure.info and figure.info.whereabouts
    if not place or place.site_id~=site.id or place.army_id>=0 or
            place.year<0 or place.year_tick<0 or
            (place.state~=df.whereabouts_type.settler and place.state~=df.whereabouts_type.visitor) then return end
    return place,place.year*403200+place.year_tick
end

local function dock_building(site,place,dock)
    local zone=df.world_object_data.find(place.cz_id)
    if not zone or place.cz_bld_num<0 then return end
    if not dock or not (dock.building or dock.counter) then dock=station.dock(site,dock and dock.receiver_hint) end
    if not dock or not (dock.building or dock.counter) then return end
    for _,entry in ipairs(zone.offloaded_buildings) do
        local b=entry.building
        local still_counter=b and dock.counter and df.building_shopst:is_instance(b) and b.shop_flags.for_sale
            and b.owner and b.owner.hist_figure_id==dock.keeper
        local same_site_building=b and dock.building and df.building_civzonest:is_instance(b)
            and b.site_realization_building_id==dock.building
        if (still_counter or same_site_building) and b.creation_bld_num==place.cz_bld_num and
                entry.global_x//48>=site.global_min_x and entry.global_x//48<=site.global_max_x and
                entry.global_y//48>=site.global_min_y and entry.global_y//48<=site.global_max_y then
            return {chunk=zone.id,building=b.creation_bld_num,realization=dock.building,counter=dock.counter,
                keeper=dock.keeper,role=dock.role}
        end
    end
end

function remote_freight(shipment,job,now,local_site)
    if shipment.physicalized or shipment.physical_ever or local_site==shipment.dest or
            not policy.route(shipment.source,shipment.dest,job.owner) then return end
    local site=df.world_site.find(shipment.dest)
    if not site then return end
    for good,count in pairs(shipment.cargo) do
        if count>0 and not policy.good(site,good) then return end
    end
    local carrier=df.historical_figure.find(job.owner)
    local place,arrived=market_location(carrier,site)
    if not shipment.native_arrival and place and arrived>=shipment.left and arrived<=now then
        local building=dock_building(site,place,job.dock and job.dock.delivery)
        if building then shipment.native_arrival={at=arrived,building=building} end
    end
    local arrival=shipment.native_arrival
    if not arrival then return end
    local receiver=df.historical_figure.find(arrival.building.keeper or job.receiver)
    local presence=market_location(receiver,site)
    if not presence then return end
    local remote=reqscript('internal/resident-contracts/freight_remote')
    local present_at=remote.native_visit(receiver,site,{at=-1,building=arrival.building},now)
    local together=place and place.cz_id==arrival.building.chunk and place.cz_bld_num==arrival.building.building
    if not present_at or not (together or present_at>=arrival.at) then return end
    return receiver.id,{kind=together and 'native-market-together' or 'native-market-followup',
        site=site.id,carrier=job.owner,recipient=receiver.id,arrived=arrival.at,verified=present_at,
        building=arrival.building,tick=now}
end

function freight_departure(carrier_id,officer_id,site_id,dock)
    local site=df.world_site.find(site_id)
    if not site then return false end
    local function present(id,shop)
        local hf=df.historical_figure.find(id)
        if not hf or hf.died_year>=0 then return false end
        local unit=hf.unit_id>=0 and df.unit.find(hf.unit_id)
        if unit and dfhack.units.isActive(unit) and dfhack.maps.getTileBlock(unit.pos) then
            local sites=reqscript('internal/resident-contracts/world_sites')
            local current=sites.local_site(unit)
            if current then return current.id==site_id and (not shop or station.arrived(shop,unit)) end
        end
        local place=market_location(hf,site)
        return place and (not shop or dock_building(site,place,shop))
    end
    local shop=dock and dock.keeper and dock
    if not present(carrier_id,shop) or not present(officer_id,shop) then return false end
    return not not station.can_report_figure(df.historical_figure.find(officer_id),site,dock)
end

function freight_stops(from,to)
    local source,dest=df.world_site.find(from.site),df.world_site.find(to.site)
    local pickup,delivery=station.dock(source,from.issuer),station.dock(dest,to.issuer)
    if not pickup or not delivery then return end
    local issuer,receiver=station.receiver(source,pickup),station.receiver(dest,delivery)
    if not issuer or not receiver then return end
    delivery.receiver_hint=receiver
    return {issuer=issuer,receiver=receiver,dock={pickup=pickup,delivery=delivery}}
end

-- Only live shops and unfilled, precisely identified native job inputs enter
-- the local snapshot. Reloaded sites replace it; an off-map observation ages out.
function observe_market(state,actor,site,now,book)
    local t=state.towns[tostring(site.id)]
    if not actor or not t or t.market_sample and t.market_sample.at//ledger.DAY==now//ledger.DAY then return end
    local goods,shop_stock={},{}
    local procurement=reqscript('internal/resident-contracts/freight_procurement')
    for _,lot in ipairs(procurement.catalogue(actor,site)) do
        local g=goods[lot.good] or {count=0,price=lot.unit_price,base=lot.base}
        g.count=g.count+lot.count
        g.price=math.max(g.price,lot.unit_price)
        goods[lot.good]=g
        local key=lot.shop.holder..'/'..lot.good
        shop_stock[key]=(shop_stock[key] or 0)+lot.count
    end
    t.market_sample={at=now,goods=goods}
    local needs=reqscript('internal/resident-contracts/trade_projects')
    t.projects=needs.observe(state,t,site,now,book,{good_key=good_key,decode_good=decode_good})
    for key,row in pairs(t.retail_sales or {}) do
        if now-row.since>=ledger.WEEK then
            t.retail_sales[key]=nil
        elseif row.count>(shop_stock[key] or 0) then
            local hf=df.historical_figure.find(row.seller)
            local keeper=hf and df.unit.find(hf.unit_id)
            local shop=keeper and dfhack.units.isActive(keeper) and dfhack.units.isAlive(keeper) and station.shop(site,keeper)
            if shop then
                t.projects['shop/'..key]={good=row.good,count=math.ceil(row.count-(shop_stock[key] or 0)),
                    worker=row.seller,building=shop.building or shop.counter,purpose='shop',until_tick=row.since+ledger.WEEK}
            end
        end
    end
    return true
end
