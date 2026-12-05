-- Project travelling economy shipments onto native units and their actual inventories.
--@ module=true
local utils=require('utils')
local economy=reqscript('internal/resident-contracts/adventure_economy')
local route=reqscript('internal/resident-contracts/freight_convoy_route')
local traffic=reqscript('internal/resident-contracts/adventure_economy_traffic')
local goods=reqscript('internal/resident-contracts/freight_goods')
local sale=reqscript('internal/resident-contracts/freight_convoy_sale')
local bridge=reqscript('internal/resident-contracts/living_realms_bridge')
local quality=reqscript('internal/resident-contracts/living_realms_quality')
local custody=reqscript('internal/resident-contracts/freight_custody')
local station=reqscript('internal/resident-contracts/freight_station')
local trade=reqscript('internal/resident-contracts/trade')
local access=reqscript('internal/resident-contracts/livestock_access')
local sites=reqscript('internal/resident-contracts/world_sites')
local tracker=reqscript('internal/resident-contracts/tracker')
local coords=reqscript('internal/resident-contracts/map_position')
local gate=reqscript('internal/resident-contracts/social_gate')
local time=reqscript('internal/resident-contracts/world_time')
local feedback=reqscript('internal/resident-contracts/feedback')
local travel=reqscript('internal/resident-contracts/freight_convoy_travel')
local armies=reqscript('internal/resident-contracts/freight_convoy_army')
local policy=reqscript('internal/resident-contracts/trade_policy')
local last_step,recheck
local moved={}
local encountered={}
local populations=setmetatable({},{__mode='k'})

local function usable(unit)
    return unit and not dfhack.units.isDead(unit) and not unit.flags1.caged and not unit.flags1.projectile and
        not dfhack.units.isChild(unit) and not dfhack.units.isBaby(unit) and not dfhack.units.isInvader(unit)
end

local function active(unit)
    return usable(unit) and dfhack.units.isActive(unit) and dfhack.maps.getTileBlock(unit.pos)
end

local function unit_for(hfid)
    local hf=hfid and df.historical_figure.find(hfid)
    local unit=hf and hf.unit_id>=0 and df.unit.find(hf.unit_id)
    if hf and (not unit or unit.hist_figure_id~=hfid) and hf.nemesis_id>=0 then
        local nem=df.nemesis_record.find(hf.nemesis_id)
        unit=nem and nem.figure==hf and nem.unit
    end
    return unit and unit.hist_figure_id==hfid and unit or nil
end

local function stop(s,adv,site)
    if s.phase~='staying' or not site or s.site~=site.id then return end
    local job=s.kind=='freight' and economy.job(s.job_id)
    s.dock=job and job.dock and job.dock.delivery or s.dock or station.dock(site)
    local p=station.locate(s.dock,adv)
    if p or not s.dock or s.dock.keeper or s.dock.counter or s.dock.depot then return p end
    -- Some public halls and courtyards have an SRB footprint but no native
    -- civzone. Bind a reachable floor inside that exact building when loaded.
    local area=route.dock_bounds(s.dock,site)
    if not area then return end
    local m=df.global.world.map
    local x1,x2=math.max(0,area.x1-m.region_x*48),math.min(m.x_count-1,area.x2-m.region_x*48)
    local y1,y2=math.max(0,area.y1-m.region_y*48),math.min(m.y_count-1,area.y2-m.region_y*48)
    local z=area.z and area.z-m.region_z or adv.pos.z
    if x1>x2 or y1>y2 or z<0 or z>=m.z_count then return end
    local center=route.stop_point(s,site)
    local best,distance
    for y=y1,y2 do
        for x=x1,x2 do
            local tile={x=x,y=y,z=z}
            local dx,dy=x+m.region_x*48-center.x,y+m.region_y*48-center.y
            local d=dx*dx+dy*dy
            if (not distance or d<distance) and access.walkable(tile) and dfhack.maps.canWalkBetween(adv.pos,tile) then
                best,distance=tile,d
            end
        end
    end
    if best then s.dock.absolute=coords.absolute(best);economy.save() end
    return best
end

local function near_tile(origin,actor,radius,site)
    for r=0,radius do
        for dy=-r,r do
            for dx=-r,r do
                if math.max(math.abs(dx),math.abs(dy))==r then
                    local p={x=origin.x+dx,y=origin.y+dy,z=origin.z}
                    if (not site or sites.local_position(site,p.x,p.y)) and access.walkable(p) then
                        local _,occ=dfhack.maps.getTileFlags(p)
                        if not occ.unit and not occ.unit_grounded and not coords.same(p,actor.pos) then
                            -- Fresh Adventure terrain can have no walkability-group index yet.
                            -- A free cardinal neighbour is reachable directly from the actor.
                            if dfhack.maps.canWalkBetween(p,actor.pos) or p.z==actor.pos.z and
                                    math.abs(p.x-actor.pos.x)+math.abs(p.y-actor.pos.y)==1 then return p end
                        end
                    end
                end
            end
        end
    end
end

local function approach(s,adv,site,now)
    if s.phase=='staying' then
        local dock=stop(s,adv,site)
        if dock then return dock end
        if not s.dock and s.kind=='caravan' and site and site.id==s.site and policy.has_market(site) then
            if s.market_tile then
                local p=coords.localize(s.market_tile)
                if access.walkable(p) and sites.local_position(site,p.x,p.y) then return p end
            end
            local p=near_tile({x=adv.pos.x+5,y=adv.pos.y,z=adv.pos.z},adv,8,site)
            if p then s.market_tile=coords.absolute(p);economy.save();return p end
        end
        return
    end
    local x,y=route.position(s,now)
    if not x then return end
    local at=coords.absolute(adv.pos)
    if not route.near_block(x,y,at.x//16,at.y//16) then return end
    -- The map icon covers a block of sixteen tiles. Roads on slopes, in a
    -- river, or at a loaded map edge need a reachable landing on this side.
    local dx,dy=x-at.x,y-at.y
    local scale=math.max(1,math.abs(dx)/6,math.abs(dy)/6)
    local origin={x=adv.pos.x+math.floor(dx/scale),y=adv.pos.y+math.floor(dy/scale),z=adv.pos.z}
    return near_tile(origin,adv,8)
end

local function projection(s)
    return s.projection
end

local function tag_site(unit,record,site)
    local nem=dfhack.units.getNemesis(unit)
    if not nem or not nem.figure then return end
    local site_id=site and site.id
    local state=nem.figure.info and nem.figure.info.whereabouts
    if state and state.army_id>=0 then return end
    local pos=sites.acceptance_position(unit)
    if state and state.site_id==(site_id or -1) and state.abs_smm_x==pos.x and state.abs_smm_y==pos.y then return end
    local old_site=record.site or state and state.site_id
    local previous=old_site and old_site>=0 and df.world_site.find(old_site)
    if previous and previous.id~=site_id then utils.erase_sorted(previous.populace.nemesis,nem.id) end
    if site then utils.insert_sorted(site.populace.nemesis,nem.id) end
    record.site=site_id
    local hf=nem.figure
    if not hf.info then hf.info=df.historical_figure_info:new() end
    if not hf.info.whereabouts then hf.info.whereabouts=df.state_profilest:new() end
    state=hf.info.whereabouts
    state.state=site and df.whereabouts_type.visitor or df.whereabouts_type.wanderer
    state.site_id,state.army_id=site_id or -1,-1
    state.abs_smm_x,state.abs_smm_y=pos.x,pos.y
    state.flags.XY_LOCATION_SMM_LEVEL=true
    state.year,state.year_tick=df.global.cur_year,df.global.cur_year_tick
    economy.save()
end

local function place_delegate(unit,pos)
    -- Teleport requires a valid source tile even for a newly constructed unit.
    local old=coords.copy(unit.pos)
    if not dfhack.units.isActive(unit) or not dfhack.maps.getTileBlock(unit.pos) then
        unit.pos:assign(pos)
    end
    if not dfhack.units.teleport(unit,pos) then
        unit.pos:assign(old)
        return false
    end
    unit.flags1.inactive=false
    local units=df.global.world.units.active
    for _,present in ipairs(units) do if present.id==unit.id then return true end end
    units:insert('#',unit)
    return true
end

-- Living Realms supplies population counts, whereas Adventure dispatches use
-- historical IDs. Only unrepresented population slots receive a new identity.
local function manifest_races(s)
    if populations[s] then return populations[s] end
    local people=s.manifest and s.manifest.people or {}
    local races={}
    for race,raw in ipairs(df.global.world.raws.creatures.all) do
        for _=1,math.floor(people[raw.creature_id] or 0) do races[#races+1]=race end
    end
    populations[s]=races
    return races
end

local function delegate(s,index,seat,race)
    local world=economy.get_state()
    world.convoy_delegates=world.convoy_delegates or {}
    local legacy=s.members[1] and ('carrier/'..s.members[1]) or ('shipment/'..s.id)
    local key=index==1 and legacy or ('shipment/%d/member/%d'):format(s.id,index)
    local known=world.convoy_delegates[key]
    if known then return known end
    local _,civ=policy.jurisdiction(df.world_site.find(s.source))
    race=race or civ and civ.race
    local raw=race and race>=0 and dfhack.units.getCasteRaw(race,0)
    if not raw or not raw.flags.CAN_SPEAK or not raw.flags.CAN_LEARN then return end
    local unit=dfhack.units.create(race,0)
    if not unit then return end
    unit.civ_id=civ and civ.id or -1
    unit.profession=df.profession.MERCHANT
    unit.profession2=df.profession.MERCHANT
    place_delegate(unit,seat)
    local nem=unit:create_nemesis(1,1,false)
    if not nem or not nem.figure then return end
    nem.flags.DO_NOT_CULL=true
    nem.figure.flags.never_cull=true
    world.convoy_delegates[key]=nem.figure.id
    economy.save()
    return nem.figure.id
end

local function member(s,index,adv,p,site,party,race)
    local record=index==1 and projection(s) or s.projection and s.projection.crew and
        s.projection.crew[tostring(index)]
    local hfid=record and record.hfid or s.members[index]
    local seat
    if not hfid and s.kind=='caravan' then
        seat=near_tile(p,adv,5,site)
        if seat then hfid=delegate(s,index,seat,race) end
    end
    if not hfid or party[hfid] then return end
    local unit=unit_for(hfid)
    if not usable(unit) or unit.job.current_job then return end
    if not active(unit) or not encountered[hfid] and not station.close(unit.pos,p,8) then
        seat=seat or near_tile(p,adv,5,site)
        if not seat or not place_delegate(unit,seat) then return end
    end
    if not active(unit) then return end
    encountered[hfid]=true
    if not record then
        record={hfid=hfid,delegate=not s.members[index] or nil}
        if index==1 then s.projection=record
        else
            s.projection.crew=s.projection.crew or {}
            s.projection.crew[tostring(index)]=record
        end
        economy.save()
    end
    tag_site(unit,record,sites.local_site(unit))
    return unit
end

local function followers(s,adv,p,site,party)
    local races=s.manifest and manifest_races(s) or {}
    for index=2,math.max(#s.members,#races) do
        local escort=member(s,index,adv,p,site,party,races[index])
        if escort and not station.close(escort.pos,p,5) and dfhack.maps.canWalkBetween(escort.pos,p) then
            dfhack.units.setPathGoal(escort,p,df.unit_path_goal.AdventureMove)
        end
    end
end

local function in_inventory(item,npc)
    if not item or not npc or item.flags.garbage_collect then return false end
    local owner=dfhack.items.getOwner(item)
    if not owner or owner.id~=npc.id then return false end
    local object=item
    local holder=dfhack.items.getHolderUnit(object)
    while not holder do
        object=dfhack.items.getContainer(object)
        if not object then return false end
        holder=dfhack.items.getHolderUnit(object)
    end
    return holder and holder.id==npc.id
end

-- Older saves used a separate delegate even for a named carrier. Transfer
-- only that shipment's identifiable merchandise and tender to its real owner.
local function reunite(s,party)
    local record=s.projection
    local named=s.members[1]
    if not record or not record.delegate or not named or named==record.hfid or record.pending or party[named] then return end
    local original=unit_for(named)
    if not active(original) or original.job.current_job then return end
    local former=unit_for(record.hfid)
    if next(record.shelf or {}) or next(record.purse or {}) then
        if not active(former) or party[record.hfid] then return end
        local transfer={}
        for _,stock in ipairs{record.shelf or {},record.purse or {}} do
            for id,row in pairs(stock) do
                local item=df.item.find(tonumber(id))
                if in_inventory(item,former) then
                    local n=item:getStackSize()
                    if type(row)=='table' and n>row.count or type(row)=='number' and
                            n*sale.coin_unit(former,item,record.mint)>row then return end
                    transfer[#transfer+1]=item
                end
            end
        end
        for _,item in ipairs(transfer) do
            if not dfhack.items.moveToInventory(item,original,df.inv_item_role_type.Hauled,-1) then return end
            if not dfhack.items.setOwner(item,original) then
                dfhack.items.moveToInventory(item,former,df.inv_item_role_type.Hauled,-1)
                return
            end
        end
    end
    record.hfid,record.delegate,record.site=named,nil,nil
    economy.save()
end

local function remove_stock(item)
    local owner=dfhack.items.getOwner(item)
    dfhack.items.setOwner(item,nil)
    if dfhack.items.remove(item) then return true end
    if owner then dfhack.items.setOwner(item,owner) end
end

local function remove_units(item,npc,count)
    if count==item:getStackSize() then return remove_stock(item) end
    local held={}
    local ok=pcall(function()
        trade.deposit(npc,{{id=item.id,n=count,role='raw',original_only=true}},held)
        trade.settle(held,npc)
    end)
    if not ok then trade.rollback_deposit(npc,held) end
    return ok
end

local function materialize_lot(record,npc,key,amount,grade)
    local typ,sub,mt,mi=economy.decode_good(key)
    local recipe={system=2,type=typ,sub=sub,mt=mt,mi=mi,quality=grade,count=1}
    for _=1,20 do
        if amount<1 then break end
        local ok,items=pcall(trade.produce,npc,recipe,npc.hist_figure_id,npc)
        if not ok then break end
        local produced=0
        for _,item in ipairs(items) do produced=produced+item:getStackSize() end
        if produced<1 or produced>amount then
            for _,item in ipairs(items) do remove_stock(item) end
            break
        end
        for _,item in ipairs(items) do
            record.shelf[tostring(item.id)]={good=key,count=item:getStackSize(),quality=grade}
        end
        amount=amount-produced
    end
    return amount
end

local function physical_stock(s,npc)
    if s.consignment_id then return end
    local record=projection(s)
    if record.stock_ready or record.pending then return true end
    local first=not record.shelf
    if first then
        if not economy.hold_shipment(s.id,s.dest,true) then return end
        record.shelf,record.purse={},{}
    end
    local recorded={}
    for _,row in pairs(record.shelf) do
        local grades=recorded[row.good] or {}
        local grade=row.quality or 0
        grades[grade]=(grades[grade] or 0)+row.count
        recorded[row.good]=grades
    end
    local ready,changed=true,first
    local function fill(key,amount,grade)
        local held=recorded[key] and recorded[key][grade] or 0
        local missing=math.floor(amount)-held
        if missing<=0 then return end
        local left=materialize_lot(record,npc,key,missing,grade)
        if left>0 then ready=false end
        if left<missing then changed=true end
    end
    local keys={}
    for key,amount in pairs(s.cargo) do
        if amount>=1 and goods.can_supply(key) then keys[#keys+1]=key end
    end
    table.sort(keys)
    for _,key in ipairs(keys) do
        if s.cargo_levels then
            for grade=0,5 do
                local amount=quality.units(s.cargo_levels[key],s.cargo[key],grade)
                fill(key,amount,grade)
            end
        else
            local grade=s.goods[key] and s.goods[key].quality or 0
            fill(key,s.cargo[key],math.floor(grade+0.5))
        end
    end
    if first and s.kind=='caravan' then
        local civ,face=economy.currency(s.source)
        record.mint=civ
        local budget=face and math.floor(s.cash/face)*face or 0
        for _,it in ipairs(goods.disburse(npc,npc,budget,civ) or {}) do
            record.purse[tostring(it.id)]=sale.coin_unit(npc,it,civ)*it:getStackSize()
        end
    end
    if ready then record.stock_ready=true end
    if changed or ready then economy.save() end
    return ready
end

local function finish_visit(s,npc,packing)
    local record=projection(s)
    if record.pending then return end
    for id,row in pairs(record.shelf or {}) do
        local item=df.item.find(tonumber(id))
        local count=in_inventory(item,npc) and math.min(row.count,item:getStackSize()) or 0
        local shortage=row.count-count
        local grade=row.quality or item and item:getQuality()
        local outgoing={[row.good]={count=shortage,levels=quality.for_grade(grade,shortage)}}
        if shortage>0 and not economy.adjust_shipment(s.id,s.dest,{[row.good]=-shortage},0,
                {evidence='unrecovered-item/'..id,outgoing=outgoing,packing=packing}) then return end
        if count==0 or remove_units(item,npc,count) then record.shelf[id]=nil end
    end
    for id,value in pairs(record.purse or {}) do
        local item=df.item.find(tonumber(id))
        local face=item and sale.coin_unit(npc,item,record.mint) or 0
        local held=in_inventory(item,npc) and item:getStackSize() or 0
        local units=face>0 and math.min(held,math.floor(value/face)) or 0
        local shortage=math.min(s.cash,math.max(0,value-units*face))
        if shortage>0 and not economy.adjust_shipment(s.id,s.dest,{},-shortage,
                {evidence='unrecovered-coin/'..id,packing=packing}) then return end
        if units==0 or remove_units(item,npc,units) then record.purse[id]=nil end
    end
    if next(record.shelf or {}) or next(record.purse or {}) then economy.save();return end
    record.shelf,record.purse,record.pending,record.stock_ready=nil,nil,nil,nil
    record.closed=s.phase=='staying' or nil
    if s.home_arrival then s.at=time.now() end
    return economy.hold_shipment(s.id,s.dest,false)
end

function assigned(unit)
    if not unit or unit.hist_figure_id<0 then return end
    for _,s in ipairs(economy.shipments()) do
        local record=projection(s)
        if record and record.hfid==unit.hist_figure_id then return s end
        for _,escort in pairs(record and record.crew or {}) do
            if escort.hfid==unit.hist_figure_id then return s end
        end
    end
end

local function counter(s,npc,site)
    local record=projection(s)
    if not record or not npc or record.hfid~=npc.hist_figure_id or record.closed or s.kind~='caravan'
            or s.phase~='staying' or not site or site.id~=s.site then return end
    local p=s.dock and s.dock.absolute or s.market_tile
    if not p or not station.close(npc.pos,coords.localize(p),8) then return end
    local area=route.dock_bounds(s.dock,site)
    if area then
        local at=coords.absolute(npc.pos)
        if at.x<area.x1 or at.x>area.x2 or at.y<area.y1 or at.y>area.y2 then return end
    end
    for _,stock in ipairs{record.shelf or {},record.purse or {}} do
        for id in pairs(stock) do
            if in_inventory(df.item.find(tonumber(id)),npc) then return record end
        end
    end
end

local refusals={ICannotAfford=true,YouCannotAfford=true,WeightMoney=true,Money=true,Weight=true,
    NoGoods=true,FortNone=true,TraderNone=true,Haggle=true,CounterOffer=true,LiveAnimalReject=true,
    NoMoreTradeHaggleFailure=true}

local function native_finished(pending)
    local barter=df.global.game.main_interface.adventure.barter
    if not (barter.open and barter.merchant and barter.merchant.id==(pending.seller or pending.merchant) and barter.your_trader
            and barter.your_trader.id==pending.buyer) then return true end
    return refusals[df.talk_line_type[barter.talkline]]
end

local function commit_sale(s,record,pending,result)
    local bases={}
    for good in pairs(result.incoming or {}) do bases[good]=economy.native_price(good) end
    if not economy.adjust_shipment(s.id,pending.site,result.delta,result.cash,
            {evidence=pending.evidence,outgoing=result.outgoing,incoming=result.incoming,bases=bases}) then return end
    record.shelf,record.purse,record.pending=result.shelf,result.purse,nil
    economy.save()
    return true
end

local function refresh_sale(s,record,npc,actor,check_refusal)
    local pending=record.pending
    if not pending or not actor or pending.buyer~=actor.id or (pending.seller or pending.merchant)~=npc.id then return end
    local status,result=sale.resolve(pending,record.shelf,record.purse,npc,actor)
    if status=='matched' then
        return economy.batch(commit_sale,s,record,pending,result)
    end
    if status=='unchanged' and check_refusal and native_finished(pending) then
        record.pending=nil
        economy.save()
        return true
    end
end

local function barter_pre(barter,actor,_,context)
    if not barter.personal or barter.demand_only or not barter.your_trader or barter.your_trader.id~=actor.id then return end
    local s=assigned(context.merchant)
    if not s then return end
    local record=counter(s,context.merchant,context.site)
    if not record or not record.shelf then return 'We trade only at our stop.' end
    local refusal=policy.barter_refusal(barter,actor,context.merchant,context.site,s.source)
    if refusal then return refusal end
    if record.pending then
        refresh_sale(s,record,context.merchant,actor,true)
        if record.pending then return 'I am still checking our previous trade.' end
    end
    if barter.currency_trade[0]>s.cash then return 'There is not enough change in the caravan purse.' end
    if s.lr_id then
        for i,item in ipairs(barter.good[1]) do
            local good=barter.goodflag[1][i].selected and economy.item_key(item)
            if good and goods.can_supply(good) and not bridge.to_living(good) then
                return 'Our company has no market for those goods.'
            end
        end
    end
    context.convoy=s
end

local function barter_before(barter,actor,_,context)
    local s=context.convoy
    if not s then return end
    local record=projection(s)
    local number=(record.offers or 0)+1
    local pending=sale.capture(barter,actor,context.merchant,context.site,('caravan/%d/offer/%d'):format(s.id,number),record.mint)
    if not pending then return end
    record.offers,record.pending=number,pending
    if context.place_on_ground then context.ground_pending=function() return record.pending==pending end end
    economy.save()
    return {id=s.id}
end

local function barter_after(snap,_,actor,_,context)
    local npc=context.merchant
    local s=assigned(npc)
    if not s or s.id~=snap.id then return end
    local record=projection(s)
    local pending=record.pending
    if not pending or refresh_sale(s,record,npc,actor,false) then return end
    dfhack.timeout(12,'frames',function()
        if not dfhack.isMapLoaded() or record.pending~=pending then return end
        local buyer=dfhack.world.getAdventurer()
        local seller=unit_for(record.hfid)
        if buyer and seller then refresh_sale(s,record,seller,buyer,true) end
    end)
end

local function caravan_dialogue(_,actor,_,npc,context)
    local s=assigned(npc)
    if not s then return end
    local record=counter(s,npc,context.site)
    if record and record.shelf then
        if not policy.actor_trade(actor,context.site,npc) then return end
        context.add(context.open_barter('May I see the caravan goods?',function()
            local a,_,seller=context.check()
            return counter(s,seller,sites.local_site(a))~=nil
        end,'caravan trade barter'))
    else
        context.add(context.choice('Where is your company headed?','caravan road travel',function()
            local _,_,speaker=context.check()
            local live=assigned(speaker)
            if live then
                local at=df.world_site.find(live.phase=='returning' and live.source or live.dest)
                if at then
                    local rest=traffic.resting(live,time.now())
                    local line=rest and 'We are resting before we take the road again to %s.'
                        or 'We are on the road to %s.'
                    context.reply(line:format(dfhack.df2utf(sites.name(at)))..' We trade at our stop.')
                end
            end
            context.finish()
        end))
    end
end

-- The registered carrier and named receiving officer must actually be at
-- the same loaded dock. Report the real inventory transfer before crediting
-- the destination stock and accepting the return trip.
local function unload_freight(s,record,npc,adv,site,p,now)
    if record.closed or not dfhack.units.isVisible(npc) then return end
    local job=economy.job(s.job_id)
    local dock=job and job.dock and job.dock.delivery or s.dock
    local receiver=job and unit_for(dock and (dock.keeper or dock.holder) or job.receiver)
    if not (active(receiver) and station.close(receiver.pos,p,8) and station.close(npc.pos,receiver.pos,4)
            and dfhack.units.isVisible(receiver) and dfhack.maps.canWalkBetween(npc.pos,receiver.pos)
            and gate.can_interact(npc,receiver) and station.official(receiver,site,dock)) then return end
    if job.phase=='reported' and record.unloaded then return job,receiver end
    if job.phase~='hauling' or not physical_stock(s,npc) then return end
    local items,counts,ids={},{},{}
    for key,row in pairs(record.shelf) do
        local item=df.item.find(tonumber(key))
        if not in_inventory(item,npc) or item:getStackSize()~=row.count or not policy.item(site,item,receiver) then return end
        counts[row.good]=(counts[row.good] or 0)+row.count
        ids[#ids+1]=item.id
        items[#items+1]=item
    end
    if #items==0 then return end
    for key,count in pairs(s.cargo) do
        if count~=(counts[key] or 0) then return end
    end
    custody.begin_unload(job,p)
    local moved_items={}
    local function rollback()
        for _,item in ipairs(moved_items) do
            dfhack.items.setOwner(item,npc)
            dfhack.items.moveToInventory(item,npc,df.inv_item_role_type.Hauled,-1)
        end
    end
    for _,item in ipairs(items) do
        if not dfhack.items.moveToGround(item,p) then rollback();return end
        moved_items[#moved_items+1]=item
        if not item.flags.on_ground or not coords.same(item.pos,p) then rollback();return end
    end
    local evidence={kind='observed-unload',carrier=npc.hist_figure_id,recipient=receiver.hist_figure_id,
        witness=adv.hist_figure_id,site=site.id,point=coords.absolute(p),arrival=s.arrival,tick=now,items=ids}
    if not economy.report_shipment(s.id,site.id,receiver.hist_figure_id,evidence) then
        rollback()
        return
    end
    custody.record_unload(job,receiver,site,p,items)
    reqscript('internal/resident-contracts/freight_remote').capture(job,site,p)
    record.unloaded=true
    economy.save()
    return job,receiver
end

local function load_consignment(s)
    if not s.consignment_id or not s.members[1] then return end
    local carrier=unit_for(s.members[1])
    if active(carrier) then
        reqscript('internal/resident-contracts/freight_consignments').load_carrier(economy.get_state(),s,carrier)
    end
end

local function tick(adv)
    if tracker.travelling(df.global.adventure) then
        last_step=nil
        encountered={}
        return
    end
    if not adv or not dfhack.isMapLoaded() or not dfhack.maps.getTileBlock(adv.pos) then return end
    local now=time.now()
    local absolute=coords.absolute(adv.pos)
    local signature=table.concat({now,absolute.x,absolute.y,absolute.z},'/')
    -- Native map generation can activate the nemeses and their inventory
    -- after the first map callback, even while the adventurer is standing still.
    if signature==last_step and recheck>0 then recheck=recheck-1;return end
    last_step,recheck=signature,5
    local site=sites.local_site(adv)
    local party=sites.party(adv)
    local unloading={}
    for _,s in ipairs(economy.shipments()) do
        if s.phase=='staying' and not s.docked_crew and site and s.site==site.id then armies.arrive(s) end
        local p=approach(s,adv,site,now)
        if p then
            reunite(s,party)
            local local_stop=s.phase=='staying' and site or nil
            local race=s.manifest and not s.members[1] and manifest_races(s)[1]
            local npc=member(s,1,adv,p,local_stop,party,race)
            local record=projection(s)
            if npc and record and not party[npc.hist_figure_id] and not npc.job.current_job then
                local npc_site=sites.local_site(npc)
                followers(s,adv,p,local_stop,party)
                local close=station.close(npc.pos,p,8)
                local resting=s.phase~='staying' and traffic.resting(s,now)
                if s.home_arrival and close and npc_site and npc_site.id==s.source and record.shelf then
                    finish_visit(s,npc,true)
                elseif close and s.phase~='staying' and not record.closed and not s.home_arrival then
                    physical_stock(s,npc)
                end
                if resting and close then
                    if npc.path.goal==df.unit_path_goal.AdventureMove and moved[npc.id] then
                        dfhack.units.setPathGoal(npc,npc.pos,df.unit_path_goal.None)
                    end
                elseif not close and dfhack.maps.canWalkBetween(npc.pos,p) and gate.can_transact(npc,adv) then
                    dfhack.units.setPathGoal(npc,p,df.unit_path_goal.AdventureMove)
                    moved[npc.id]=true
                end
                if s.kind=='caravan' and s.phase=='staying' and close and npc_site and npc_site.id==s.site then
                    if not record.closed and physical_stock(s,npc) then
                        if record.pending then refresh_sale(s,record,npc,adv,true) end
                        local view=df.global.game.main_interface.adventure.barter
                        if now>=s.at-9 and not (view.open and view.merchant==npc) then finish_visit(s,npc) end
                    end
                elseif s.kind=='freight' and s.phase=='staying' and close and npc_site and npc_site.id==s.site then
                    local job,receiver=unload_freight(s,record,npc,adv,npc_site,p,now)
                    if job then unloading[#unloading+1]={job=job,receiver=receiver,site=npc_site,point=p} end
                end
            end
        end
        load_consignment(s)
    end
    for _,delivery in ipairs(unloading) do
        if custody.count(delivery.job,delivery.receiver,adv,delivery.site,delivery.point,true) then
            feedback.notify(adv,'The freight carrier handed the load over to the receiving officer.')
        end
    end
end

local function reset()
    encountered={}
    last_step=nil
    moved={}
end

local function travel_input(keys)
    if not keys.A_TRAVEL or not dfhack.isMapLoaded() or tracker.travelling(df.global.adventure) then return end
    local actor=dfhack.world.getAdventurer()
    local site=actor and sites.local_site(actor)
    for _,s in ipairs(economy.shipments()) do
        load_consignment(s)
        local record=projection(s)
        local unit=record and unit_for(record.hfid)
        if s.kind=='caravan' and record and record.shelf and active(unit) and counter(s,unit,site) and time.now()>=s.at-9 then
            if record.pending then refresh_sale(s,record,unit,actor,true) end
            finish_visit(s,unit,true)
        end
    end
end

function prepare_retirement()
    for _,s in ipairs(economy.shipments()) do
        local record=projection(s)
        local unit=record and unit_for(record.hfid)
        if s.lr_id and s.kind=='caravan' and s.physicalized and active(unit) then
            if record.pending then
                local buyer=df.unit.find(record.pending.buyer)
                if buyer then refresh_sale(s,record,unit,buyer,true) end
            end
            finish_visit(s,unit,true)
        end
    end
end

hooks={map_tick=tick,background=armies.update,reset=reset,dialogue_options=caravan_dialogue,
    barter_pre=barter_pre,barter_before=barter_before,barter_after=barter_after,conversation_input=travel_input,
    world_unloaded=route.reset}
overlays={convoys=travel.Travel}
