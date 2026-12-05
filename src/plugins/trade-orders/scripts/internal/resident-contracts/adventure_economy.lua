--@ module=true
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local native=reqscript('internal/resident-contracts/adventure_economy_world')
local traffic=reqscript('internal/resident-contracts/adventure_economy_traffic')
local bridge=reqscript('internal/resident-contracts/living_realms_bridge')
local store=reqscript('internal/resident-contracts/living_realms_store')
local world_time=reqscript('internal/resident-contracts/world_time')
local key='resident-contracts/trade-orders/v1/economy'
local WARMUP_DAYS=14
local checkpoint=reqscript('internal/resident-contracts/adventure_economy_checkpoint')
local policy=reqscript('internal/resident-contracts/trade_policy')
local station=reqscript('internal/resident-contracts/freight_station')
local state,last_save,survey_done,adv_prepared,local_site,exception
local batch_depth,save_pending=0,false
local last_advanced,background_dirty,active_book
local news_events,news_by_site,news_index

good_key=native.good_key
decode_good=native.decode_good
item_key=native.item_key
native_price=native.base

local function town_clock(world,now)
    return world and world.warmup and world.warmup.start or now
end

local function loaded(create)
    if not dfhack.isWorldLoaded() then return end
    local created=false
    if not state then
        checkpoint.restore()
        state=dfhack.persistent.getWorldData(key)
        if not state and create then
            state=ledger.new(world_time.now())
            created=true
        end
        if not state then return end
        last_save=state.clock
        for carrier,active in pairs(state.active_jobs or {}) do
            if type(active)=='number' then
                local job=ledger.job(state,active)
                state.active_jobs[carrier]=job and {[tostring(job.source)]=active} or nil
            end
        end
        for _,town in pairs(state.towns or {}) do
            town.reserved,town.freight_reserved=town.lr_reserve or 0,0
            town.awaiting_count={}
        end
        for _,job in pairs(state.jobs or {}) do
            local town=state.towns[tostring(job.dest)]
            if town and job.phase=='reported' then
                local who=tostring(job.owner)
                town.awaiting_count[who]=(town.awaiting_count[who] or 0)+1
                local active=state.active_jobs[who]
                if active and active[tostring(job.source)]==job.id then active[tostring(job.source)]=nil end
            end
            if town and job.phase=='hauling' then
                town.freight_reserved=town.freight_reserved+(job.reserve_fee or 0)
            end
        end
        local handoff=state.bridge
        if handoff and handoff.owner=='adventure' then
            handoff.finished_convoys=handoff.finished_convoys or {}
        end
    end
    if state.version~=1 then return nil,'unsupported-world-ledger-version' end
    return state,nil,created
end

function save()
    if batch_depth>0 then
        save_pending=true
        return true
    end
    if state and state.version==1 and dfhack.isWorldLoaded() then
        dfhack.persistent.saveWorldDataString(key,store.encode_record(state))
        last_save=state.clock
        background_dirty=false
        return true
    end
end

function batch(fn,...)
    batch_depth=batch_depth+1
    local result=table.pack(pcall(fn,...))
    batch_depth=batch_depth-1
    if batch_depth==0 and save_pending then
        save_pending=false
        save()
    end
    if not result[1] then error(result[2],0) end
    return table.unpack(result,2,result.n)
end

local function resume_standalone(world,now)
    if not world.fortress_paused then return end
    local delay=math.max(0,now-world.fortress_paused)
    world.clock,world.next_day=now,(now//ledger.DAY+1)*ledger.DAY
    for _,town in pairs(world.towns) do town.last=now end
    local function delay_trip(tick) return tick and tick+delay end
    for id,tick in pairs(world.next_dispatch) do world.next_dispatch[id]=delay_trip(tick) end
    for _,ship in pairs(world.shipments) do
        ship.left,ship.at=delay_trip(ship.left),delay_trip(ship.at)
        ship.arrival,ship.last_market=delay_trip(ship.arrival),delay_trip(ship.last_market)
    end
    for _,letter in ipairs(world.letters) do
        if letter.phase=='travelling' and not letter.contract_id then letter.at=delay_trip(letter.at) end
    end
    reqscript('internal/resident-contracts/trade_contracts').resume(world,now,delay)
    world.warmup=nil
    world.fortress_paused=nil
end

function enter_world()
    local fortress=dfhack.world.isFortressMode()
    local ready=dfhack.world.isAdventureMode() and
        (adv_prepared or dfhack.isMapLoaded() and dfhack.world.getAdventurer()~=nil)
    local current,reason,created=loaded(ready)
    if not current and not reason and fortress then return true end
    if not current then return nil,reason end
    if fortress then
        local fort=df.global.plotinfo.site_id
        if fort<0 then return true end
        if next(current.shop_imports or {}) and not current.shop_imports_paused then
            current.shop_imports_paused=current.clock
            save()
        end
        if dfhack.isMapLoaded() and
                reqscript('internal/resident-contracts/freight_custody').receive_fortress(current,fort) then save() end
        if current.consignments and dfhack.isMapLoaded() and
                reqscript('internal/resident-contracts/freight_consignments').reconcile(current,fort) then save() end
        if current.consignments and reqscript('internal/resident-contracts/freight_consignments').checkpoint(current) then save() end
        local ok,error_text=bridge.enter_fortress(current,fort,save)
        if not ok then
            current.bridge.problem=error_text
            save()
        elseif not current.bridge.owner and not current.fortress_paused then
            current.fortress_paused=current.clock
            save()
        end
        return ok,error_text
    end
    if not ready then return end
    if adv_prepared then return true end
    local now=world_time.now()
    ledger.repair_start_clock(current,now)
    resume_standalone(current,now)
    local result,problem=bridge.enter_adventure(current,now)
    if not result then
        current.bridge.problem=problem
        save()
        return nil,problem
    end
    if type(result)=='table' then state=result end
    if created and not state.bridge.owner and not (bridge.installed and bridge.installed()) and now>0 then
        local start_tick=math.max(0,now-WARMUP_DAYS*ledger.DAY)
        if start_tick<now then
            state.clock=start_tick
            state.next_day=start_tick+ledger.DAY
            state.warmup={start=start_tick,target=now}
            last_save=start_tick
        end
    end
    if state.shop_imports_paused then
        local elapsed=math.max(0,now-state.shop_imports_paused)
        for _,r in pairs(state.shop_imports or {}) do
            if r.stage=='travelling' then
                r.due=r.due+elapsed
                if r.blocked then r.blocked=r.blocked+elapsed end
            end
        end
        state.shop_imports_paused=nil
    end
    reqscript('internal/resident-contracts/freight_custody').upgrade_receipts(state)
    adv_prepared=true
    checkpoint.watch(function()
        reqscript('internal/resident-contracts/freight_custody').prepare_retirement(state)
        reqscript('internal/resident-contracts/freight_convoys').prepare_retirement()
        if state.consignments and reqscript('internal/resident-contracts/freight_consignments').checkpoint(state) then save() end
        if background_dirty then save() end
    end)
    save()
    return true
end

function get_state()
    local ok,reason=enter_world()
    if not ok then return nil,reason end
    return state
end

function get_town(site_id)
    local world=get_state()
    if world and math.type(site_id)=='integer' and site_id>=0 then
        return native.town(world,site_id,town_clock(world,world_time.now()))
    end
end

function quantity(site_id,good)
    local town=get_town(site_id)
    return town and ledger.quantity(town,good) or 0
end

function balance(site_id)
    local town=get_town(site_id)
    return town and ledger.balance(town) or 0
end

function stock(site_id,good,delta,quality)
    local town=get_town(site_id)
    if not town or not decode_good(good) then return nil,'invalid-stock' end
    local facts={base=native.base(good)}
    if type(quality)=='table' then facts.levels=quality else facts.quality=quality end
    local value,reason,taken=ledger.adjust_stock(town,good,delta,facts)
    if value then save() end
    return value,reason,taken
end

function note_trade(site_id,good,outgoing,seller)
    local town=get_town(site_id)
    if not town then return end
    local now=world_time.now()
    if town.lr_sales then ledger.note_trade(town,good,outgoing,now) end
    if seller and seller>=0 and outgoing>0 then
        town.retail_sales=town.retail_sales or {}
        local key=tostring(seller)..'/'..good
        local record=town.retail_sales[key]
        if not record or now-record.since>=ledger.WEEK then
            record={seller=seller,good=good,count=0,since=now}
            town.retail_sales[key]=record
        end
        record.count=record.count+outgoing
        town.market_sample=nil
    end
    if town.lr_sales or seller and seller>=0 and outgoing>0 then save() end
end

function set_shelf(site_id,item_id,good,count,base,public)
    local town=get_town(site_id)
    if not town or count~=0 and not decode_good(good) then return nil,'invalid-shelf-item' end
    local ok,changed=ledger.set_shelf(town,item_id,good,count,count~=0 and (base or native.base(good)),public)
    if ok and changed then save() end
    return ok,not ok and changed or nil
end

function funds(site_id,delta)
    local town=get_town(site_id)
    if not town then return nil,'unknown-town' end
    local amount,reason=ledger.adjust_funds(town,delta)
    if amount then save() end
    return amount,reason
end

function strength(site_id)
    local town=get_town(site_id)
    return town and ledger.strength(town)
end

function price(site_id,good,quality)
    local town=get_town(site_id)
    if not town or not decode_good(good) then return end
    return ledger.price(town,good,quality,native.base(good))
end

function reputation(site_id,carrier)
    local town=get_town(site_id)
    return town and ledger.reputation(town,carrier) or 0
end

function currency(site_id)
    return native.currency(site_id)
end

local function role_traits(id,site_id)
    local hf=id and df.historical_figure.find(id)
    local _,face=currency(site_id)
    return native.personality(hf),face
end

function routes(site_id,carrier)
    local world=get_state()
    if not world then return {} end
    native.local_routes(world,site_id,town_clock(world,world_time.now()))
    local rows={}
    for _,edge in ipairs(ledger.routes(world,site_id)) do
        if policy.route(site_id,edge.site,carrier) then rows[#rows+1]=edge end
    end
    return rows
end

local function cargo_allowed(destination,allowed,physical_catalogue)
    return function(good,row)
        return (physical_catalogue or policy.good(destination,good)) and (not allowed or allowed(good,row))
    end
end

function contract_offers(source_id,carrier,opts)
    opts=opts or {}
    local world=get_state()
    if not world then return {} end
    local contracts=reqscript('internal/resident-contracts/trade_contracts')
    local result={}
    for _,c in ipairs(contracts.open(world,source_id)) do
        if (not opts.dest or c.dest==opts.dest) and (not opts.issuer or c.issuer==opts.issuer)
                and policy.route(c.source,c.dest,carrier) then
            local issuer_traits,from_unit=role_traits(c.issuer,c.source)
            local buyer_traits,to_unit=role_traits(c.receiver or c.buyer,c.dest)
            local terms={issuer=opts.issuer,receiver=opts.receiver,now=world_time.now(),
                issuer_personality=opts.issuer_personality or issuer_traits,
                receiver_personality=opts.receiver_personality or buyer_traits,
                issuer_coin_unit=opts.issuer_coin_unit or from_unit,receiver_coin_unit=opts.receiver_coin_unit or to_unit,
                allowed=cargo_allowed(c.dest,opts.allowed,opts.stock_list~=nil)}
            if opts.stock_list then
                terms.purchase_mint=currency(source_id)
                terms.stock_list=opts.for_destination and opts.for_destination(opts.stock_list,c.dest,c.receiver or c.buyer) or opts.stock_list
            end
            if opts.requires_coin==false or terms.issuer_coin_unit and terms.receiver_coin_unit then
                local q=contracts.quote(world,c,carrier,terms)
                if q then result[#result+1]=q end
            end
        end
    end
    return result
end

function offer(source_id,dest_id,carrier,opts)
    local query={}
    for k,v in pairs(opts or {}) do query[k]=v end
    query.dest=dest_id
    local result=contract_offers(source_id,carrier,query)
    return result[1],#result==0 and 'no-cargo' or nil
end

function contract_news(site_id)
    local world=get_state()
    local events=world and world.contract_events
    if not events then return {} end
    if events~=news_events or #events<news_index then
        news_events,news_by_site,news_index=events,{},0
    end
    for i=news_index+1,#events do
        local event=events[i]
        local site=event.heard_at
        if site then
            local rows=news_by_site[site] or {}
            news_by_site[site]=rows
            rows[#rows+1]=event
        end
    end
    news_index=#events
    return news_by_site[site_id] or {}
end

function sign(quoted,carrier,opts)
    local world,reason=get_state()
    if not world then return nil,reason end
    if type(quoted)~='table' or not quoted.contract_id then return nil,'invalid-offer' end
    local allowed,why=policy.route(quoted.source,quoted.dest,carrier)
    if not allowed then return nil,why end
    local issuer=quoted.issuer and df.historical_figure.find(quoted.issuer)
    local receiver=quoted.receiver and df.historical_figure.find(quoted.receiver)
    local docks=quoted.dock or {}
    if not station.figure_official(issuer,df.world_site.find(quoted.source),docks.pickup) or
            not station.figure_official(receiver,df.world_site.find(quoted.dest),docks.delivery) then
        return nil,'no-trade-officer'
    end
    opts=opts or {}
    opts.now=world_time.now()
    if quoted.procurement and quoted.purchase_mint and currency(quoted.source)~=quoted.purchase_mint then
        return nil,'changed-offer'
    end
    opts.allowed=cargo_allowed(quoted.dest,opts.allowed,quoted.procurement==true or opts.stock_list~=nil)
    local result,err=ledger.sign(world,quoted,carrier,opts)
    if result then save() end
    return result,err
end

function report(id,carrier,receiver,site_id,opts)
    local world,reason=get_state()
    if not world then return nil,reason end
    local order=ledger.job(world,id)
    if not order or order.dest~=site_id then return nil,'wrong-destination' end
    local allowed,why=policy.route(order.source,site_id,carrier)
    if not allowed then return nil,why end
    local site=df.world_site.find(site_id)
    local official=receiver and df.historical_figure.find(receiver)
    if not station.can_report_figure(official,site,order.dock and order.dock.delivery) then
        return nil,'wrong-recipient'
    end
    opts=opts or {}
    opts.now=world_time.now()
    local traits,unit=role_traits(receiver,site_id)
    opts.receiver_personality=opts.receiver_personality or traits
    opts.receiver_coin_unit=opts.receiver_coin_unit or unit
    local result,err=ledger.report(world,id,carrier,receiver,site_id,opts)
    if result then save() end
    return result,err
end

function inspect(id,receiver,rows,opts)
    local world,reason=get_state()
    if not world then return nil,reason end
    opts=opts or {}
    opts.now=world_time.now()
    local result,err=ledger.inspect(world,id,receiver,rows,opts)
    if result then save() end
    return result,err
end

function inspect_batch(entries,receiver,rows,opts)
    local world,reason=get_state()
    if not world then return nil,reason end
    opts=opts or {}
    opts.now=world_time.now()
    local result,err=ledger.inspect_batch(world,entries,receiver,rows,opts)
    if result then
        traffic.finish_inspected(world,result,opts.now)
        save()
    end
    return result,err
end

function job(id)
    local world=get_state()
    return world and ledger.job(world,id)
end

function jobs(carrier)
    local world=get_state()
    return world and ledger.jobs(world,carrier) or {}
end

function active(carrier,source)
    local world=get_state()
    return world and ledger.active(world,carrier,source)
end

function messages(site_id,carrier)
    local world=get_state()
    local messages={}
    for _,letter in ipairs(world and world.letters or {}) do
        if letter.to==site_id and (not carrier or letter.actor==carrier) then messages[#messages+1]=letter end
    end
    return messages
end

function shipments_at(site_id)
    local world=get_state()
    return world and not world.warmup and traffic.list(world,site_id) or {}
end

function shipments()
    local world=get_state()
    return world and not world.warmup and traffic.list(world) or {}
end

function shipment_position(shipment,now)
    local world=get_state()
    if world then return traffic.location(world,shipment,now or world_time.now()) end
end

function adjust_shipment(id,site_id,stock_delta,cash_delta,opts)
    local world,reason=get_state()
    if not world then return nil,reason end
    local result,err=traffic.adjust(world,id,site_id,stock_delta,cash_delta,opts)
    if result then save() end
    return result,err
end

function hold_shipment(id,site_id,physicalized)
    local world,reason=get_state()
    if not world then return nil,reason end
    local result,err=traffic.hold(world,id,site_id,physicalized)
    if result then save() end
    return result,err
end

function confirm_shipment(id,site_id,receiver,rows,opts)
    local world,reason=get_state()
    if not world then return nil,reason end
    opts=opts or {}
    opts.now=world_time.now()
    local traits,unit=role_traits(receiver,site_id)
    opts.receiver_personality=opts.receiver_personality or traits
    opts.receiver_coin_unit=opts.receiver_coin_unit or unit
    local result,err=traffic.confirm(world,id,site_id,receiver,rows,opts)
    if result then save() end
    return result,err
end

function report_shipment(id,site_id,receiver,evidence)
    local world,reason=get_state()
    if not world then return nil,reason end
    local shipment=world.shipments[tostring(id)]
    local job=shipment and ledger.job(world,shipment.job_id)
    local site=df.world_site.find(site_id)
    local dock=job and job.dock and job.dock.delivery
    local allowed=job and policy.route(job.source,job.dest,job.owner) and
        station.figure_official(receiver and df.historical_figure.find(receiver),site,dock)
    if not allowed then return nil,'wrong-recipient' end
    local traits,unit=role_traits(receiver,site_id)
    local result,err=traffic.report_arrival(world,id,site_id,receiver,{now=world_time.now(),evidence=evidence,
        receiver_personality=traits,receiver_coin_unit=unit,authorized=true})
    if result then save() end
    return result,err
end

function start()
    if dfhack.world.isAdventureMode() then
        local ok,reason=enter_world()
        if not ok and reason~=exception then
            exception=reason
            dfhack.printerr('Trade & Orders: '..tostring(reason))
        end
    end
end

local function player_party(adv)
    if not adv then return {} end
    local site_module=reqscript('internal/resident-contracts/world_sites')
    return site_module.party(adv)
end

function background(_,adv,site)
    local world=get_state()
    if not world then return end
    local now=world_time.now()
    local warmup=world.warmup
    local town_now=town_clock(world,now)
    if site and site.id~=local_site then
        local_site=site.id
        native.local_routes(world,local_site,town_now)
    elseif not site then local_site=nil end
    if not warmup then
        if site and native.observe_market and native.observe_market(world,adv,site,now,active_book and active_book()) then background_dirty=true end
        if site and adv and reqscript('internal/resident-contracts/freight_consignments').observe(world,adv,site,now) then
            background_dirty=true
        end
    end
    if not survey_done or native.survey_pending and native.survey_pending() then
        survey_done=native.survey(world,town_now)
        if survey_done then background_dirty=true end
    end
    if warmup and not survey_done then return end
    if warmup or now~=last_advanced then
        local party=player_party(adv)
        local target=warmup and math.max(now,warmup.target) or now
        local options={
            budget=24,
            consignment_yield=bridge.consignment_yield,
            travel_loss=bridge.travel_loss,living_good=bridge.to_living,
            confirm_departure=native.freight_departure,
            trade_route=policy.route,trade_good=policy.good,freight_stops=native.freight_stops,
            available=function(id) return id and not party[id] and native.living(id) end,
        }
        if not warmup then
            options.consume_public=function(town,good,wanted)
                if town.site~=local_site then return 0 end
                return reqscript('internal/resident-contracts/freight_goods').consume_public(town,good,wanted)
            end
            options.consignment_allowed=function(entry,id,buyer)
                return reqscript('internal/resident-contracts/freight_consignments').allowed(entry,id,buyer)
            end
            options.consignment_day=function(w,tick)
                local consigned=reqscript('internal/resident-contracts/freight_consignments')
                local buyers=reqscript('internal/resident-contracts/consignment_buyers')
                buyers.day(w,tick,consigned.allowed)
                buyers.remote(w,tick,local_site,function(id) return not party[id] and native.living(id) end,consigned.allowed)
            end
            options.consignment_change=function(mint,amount)
                return reqscript('internal/resident-contracts/trade').reward_coins({civ_id=mint},amount,true)~=nil
            end
            options.consignment_load=function(w,s)
                reqscript('internal/resident-contracts/freight_consignments').load_carrier(w,s,nil,true)
            end
            options.consignment_onboard=function(sale)
                return reqscript('internal/resident-contracts/freight_consignments').onboard(sale)
            end
            options.crew_home=function(s) return reqscript('internal/resident-contracts/freight_convoy_army').home(s) end
            options.crew_stop=function(s) reqscript('internal/resident-contracts/freight_convoy_army').arrive(s) end
            options.confirm_freight=function(shipment,job,tick) return native.remote_freight(shipment,job,tick,local_site) end
        end
        local changed,caught_up=traffic.advance(world,target,options)
        if changed then background_dirty=true end
        -- Checkpoint the complete catch-up once. The intermediate steps
        -- only change the economy, and their due dates are replayable.
        if caught_up~=true then return end
        if warmup then
            world.warmup=nil
            background_dirty=true
        end
        last_advanced=now
    end
    if background_dirty or world.clock-last_save>=ledger.DAY then save() end
end

function world_unloaded()
    state,last_save,survey_done,adv_prepared,local_site,exception=nil,nil,nil,nil,nil,nil
    batch_depth,save_pending=0,false
    last_advanced,background_dirty=nil,false
    news_events,news_by_site,news_index=nil,nil,nil
    native.reset()
    bridge.reset()
end

hooks={bind=function(core) active_book=core.state end,start=start,background=background,world_unloaded=world_unloaded,closed=save}
