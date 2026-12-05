--@ module=true
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local quality=reqscript('internal/resident-contracts/living_realms_quality')
local DAY=ledger.DAY
local WEEK=ledger.WEEK
local function contracts()
    return reqscript('internal/resident-contracts/trade_contracts')
end

local function cargo_keys(cargo)
    local names={}
    for key,amount in pairs(cargo) do
        if amount>1e-9 then names[#names+1]=key end
    end
    table.sort(names)
    return names
end

local function participant(t, ok)
    if not t then return end
    for _,id in ipairs(t.carriers or {}) do if not ok or ok(id) then return id end end
    if t.carrier and (not ok or ok(t.carrier)) then return t.carrier end
    if t.issuer and (not ok or ok(t.issuer)) then return t.issuer end
end

local function uses_carrier(state, carrier)
    if not carrier or ledger.active(state,carrier) then return true end
    for _,l in ipairs(state.letters) do
        if l.contract_id and l.phase=='travelling' and l.courier==carrier then return true end
    end
    for _,s in pairs(state.shipments) do
        for _,member in ipairs(s.members) do
            if member==carrier then return true end
        end
    end
    return false
end

local function go(state, kind, link, from, to, carrier, now, rows, balance)
    local shipment={
        id=ledger.number(state), kind=kind, source=from, dest=to, cargo={}, goods={},
        phase='outbound', left=now, at=now+link.ticks, ticks=link.ticks, distance=link.distance,
        members={carrier}, cash=balance or 0,
    }
    for _,row in ipairs(rows) do
        shipment.cargo[row.good]=row.count
        shipment.goods[row.good]={base=row.base,quality=row.quality}
    end
    state.shipments[tostring(shipment.id)]=shipment
    return shipment
end

local function graded_price(town,key,base,levels,amount)
    if not levels or amount<=0 then return ledger.price(town,key,0,base) end
    local value=0
    for grade=0,5 do
        local units=quality.units(levels,amount,grade)
        if units>0 then value=value+units*ledger.price(town,key,grade,base) end
    end
    return value/amount
end

local function cargo_price(town,shipment,key)
    local facts=shipment.goods[key] or {}
    if not shipment.cargo_levels then return ledger.price(town,key,facts.quality,facts.base) end
    return graded_price(town,key,facts.base,shipment.cargo_levels[key],shipment.cargo[key] or 0)
end

local function dispatch_caravan(state, from, to, link, carrier, now, options)
    local ok=options.available
    local demand=reqscript('internal/resident-contracts/trade_demand')
    local rows,candidates,forecasts={}, {},{}
    local capacity=link.capacity or 40
    local purchasing_power=ledger.balance(to)
    local profit=0
    for _,good in ipairs(cargo_keys(from.stock)) do
        local facts=from.goods[good]
        local base=facts and facts.base
        local held=ledger.quantity(from,good)
        local levels=from.stock_levels and from.stock_levels[good]
        local here,there=graded_price(from,good,base,levels,held),graded_price(to,good,base,levels,held)
        local available=math.max(0,math.floor(held-from.demand/3))
        local purpose=demand.group(good)
        local wanted=math.max(0,math.ceil(to.demand-ledger.available_stock(to,good)))
        if purpose then
            if not forecasts[purpose] then
                forecasts[purpose]=demand.forecast(state,to,purpose,good,now,now+link.ticks+WEEK).shortage
            end
            wanted=forecasts[purpose]
        end
        if there>here and available>=1 and wanted>0 and
                (not options.trade_good or options.trade_good(to.site,good)) then
            candidates[#candidates+1]={good=good,base=base,price=there,margin=there-here,
                available=available,wanted=wanted,purpose=purpose}
        end
    end
    table.sort(candidates,function(a,b) return a.margin>b.margin or a.margin==b.margin and a.good<b.good end)
    for _,v in ipairs(candidates) do
        local count=math.min(10,capacity,v.available,v.purpose and forecasts[v.purpose] or v.wanted,
            math.floor(purchasing_power/v.price))
        if count>0 then
            rows[#rows+1]={good=v.good,count=count,quality=0,base=v.base}
            if v.purpose then forecasts[v.purpose]=forecasts[v.purpose]-count end
            profit,capacity=profit+count*v.margin,capacity-count
            purchasing_power=purchasing_power-count*v.price
            if #rows==4 or capacity==0 then break end
        end
    end
    local cost=2*(link.cost or 0)
    if #rows==0 or profit<=cost or ledger.balance(from)<cost then return end
    local standing=ledger.strength(from)
    local cash=math.min(math.max(2,from.demand*3+standing.work_capacity),math.floor((ledger.balance(from)-(link.cost or 0)*2)/3))
    local shipment=go(state,'caravan',link,from.site,to.site,carrier,now,rows,cash)
    shipment.cargo_levels=from.stock_levels and {} or nil
    local guards_max=math.min(2,standing.military)
    for _,guard in ipairs(from.escorts or {}) do
        if #shipment.members-1>=guards_max then break end
        if not uses_carrier(state,guard) and (not ok or ok(guard)) then
            shipment.members[#shipment.members+1]=guard
        end
    end
    ledger.adjust_funds(from,-cash-(link.cost or 0)*2)
    shipment.road_cost=(link.cost or 0)*2
    from.households=(from.households or 0)+shipment.road_cost
    for _,row in ipairs(rows) do
        local _,_,levels=ledger.adjust_stock(from,row.good,-row.count)
        if shipment.cargo_levels then quality.merge(shipment.cargo_levels,row.good,levels) end
        ledger.note_trade(from,row.good,row.count,now)
    end
    local wanted=math.max(1,#shipment.members*link.ticks/DAY)
    shipment.rations={}
    for _,good in ipairs(cargo_keys(from.stock)) do
        if demand.group(good)=='food' then
            local used=math.min(wanted,from.stock[good])
            ledger.adjust_stock(from,good,-used)
            ledger.note_trade(from,good,used,now)
            shipment.rations[good]=used
            wanted=wanted-used
            if wanted<=0 then break end
        end
    end
    return shipment
end

local function carrier_payment(state,carrier,amount)
    state.carrier_funds=state.carrier_funds or {}
    local id=tostring(carrier)
    state.carrier_funds[id]=(state.carrier_funds[id] or 0)+amount
end

local function dispatch_freight(state, from, to, link, carrier, now, options)
    local ok=options.available
    local terms=options.freight_stops and options.freight_stops(from,to) or nil
    if options.freight_stops and not terms then return end
    terms=terms or {issuer=from.issuer,receiver=to.issuer}
    if terms.issuer==carrier or terms.receiver==carrier or (ok and (not ok(terms.issuer) or not ok(terms.receiver))) then
        return
    end
    if options.confirm_departure and not options.confirm_departure(carrier,terms.issuer,from.site,
            terms.dock and terms.dock.pickup) then return end
    terms.allowed=options.trade_good and function(good) return options.trade_good(to.site,good) end
    local offer
    terms.now=now
    for _,agreement in ipairs(contracts().open(state,from.site)) do
        if agreement.dest==to.site and agreement.terms[tostring(agreement.period)].opened<now then
            offer=contracts().quote(state,agreement,carrier,terms)
            if offer then break end
        end
    end
    if not offer then return end
    local job=ledger.sign(state,offer,carrier,{now=now,allowed=terms.allowed})
    if not job then return end
    carrier_payment(state,carrier,job.source_fee)
    local shipment=go(state,'freight',link,from.site,to.site,carrier,now,job.rows)
    shipment.job_id=job.id
    return shipment
end

local function dispatch(state, t, now, options,freight_due)
    local free_trade=now>=(state.next_dispatch[tostring(t.site)] or 0) and (now//DAY)%7==t.site%7
    if not (freight_due or free_trade) then return end
    local ok=options.available
    local carrier=participant(t,function(id) return not uses_carrier(state,id) and (not ok or ok(id)) end)
    if not carrier then return end
    local routes=ledger.routes(state,t.site)
    table.sort(routes,function(a,b)
        local ah,bh=t.relations[tostring(a.site)] or 0,t.relations[tostring(b.site)] or 0
        if ah~=bh then return ah>bh end
        if a.ticks~=b.ticks then return a.ticks<b.ticks end
        return a.site<b.site
    end)
    local standing=ledger.strength(t)
    for _,link in ipairs(routes) do
        local dest=state.towns[tostring(link.site)]
        if dest and dest.people>0 and (t.relations[tostring(link.site)] or 0)>-65 and
                (not options.trade_route or options.trade_route(t.site,dest.site,carrier)) then
            local passage=reqscript('internal/resident-contracts/trade_demand').passage(state,t.site,dest.site,now)
            local trip
            if passage and not passage.closed then
                if freight_due then trip=dispatch_freight(state,t,dest,passage,carrier,now,options) end
                if not trip and options.consignment_allowed and state.consignments and passage.capacity>0 then
                    local ranks=t.portage and t.portage.carriers or {}
                    local shippers={}
                    for key,load in pairs(ranks) do
                        local who=tonumber(key)
                        if not uses_carrier(state,who) and (not ok or ok(who))
                                and (not options.trade_route or options.trade_route(t.site,dest.site,who)) then
                            shippers[#shippers+1]={id=who,kg=load.kg}
                        end
                    end
                    table.sort(shippers,function(a,b) return a.kg>b.kg or a.kg==b.kg and a.id<b.id end)
                    for _,shipper in ipairs(shippers) do
                        trip=reqscript('internal/resident-contracts/consignment_sales').dispatch(
                            state,t,dest,passage,shipper.id,now,options)
                        if trip then break end
                    end
                end
                if not trip and free_trade and passage.capacity>0 then
                    trip=dispatch_caravan(state,t,dest,passage,carrier,now,options)
                end
            end
            if trip then
                state.next_dispatch[tostring(t.site)]=now+2*WEEK-math.min(standing.renown,5)*DAY
                return
            end
        end
    end
    if free_trade then state.next_dispatch[tostring(t.site)]=now+WEEK end
end

local function unload_home(state, shipment, now)
    local home=state.towns[tostring(shipment.source)]
    if not home then return end
    local market_value=0
    for key,amount in pairs(shipment.cargo) do
        local facts=shipment.goods[key] or {}
        local levels=shipment.cargo_levels
        market_value=market_value+cargo_price(home,shipment,key)*amount
        ledger.adjust_stock(home,key,amount,{base=facts.base,quality=not levels and facts.quality or 0,
            levels=levels and levels[key]})
        ledger.note_trade(home,key,-amount,now)
    end
    if shipment.lr_id and state.bridge.owner=='adventure' then
        local paid=math.min(market_value,math.max(0,(home.lr_treasury or 0)-(home.contract_treasury_reserved or 0)))
        if home.lr_treasury then home.lr_treasury=home.lr_treasury-paid end
        shipment.cash=shipment.cash+paid
        local site=tostring(shipment.source)
        local row=state.bridge.settled_cargo[site] or {}
        state.bridge.settled_levels=state.bridge.settled_levels or {}
        local levels=state.bridge.settled_levels[site] or {}
        for key,count in pairs(shipment.foreign_cargo or {}) do
            row[key]=(row[key] or 0)+count
            quality.merge(levels,key,shipment.foreign_levels and shipment.foreign_levels[key])
            ledger.note_trade(home,key,-count,now,true)
        end
        for key,count in pairs(shipment.lr_food or {}) do
            local native=shipment.lr_food_keys and shipment.lr_food_keys[key]
            if native then
                ledger.adjust_stock(home,native,count)
                ledger.note_trade(home,native,-count,now)
            else
                row[key]=(row[key] or 0)+count
                ledger.note_trade(home,key,-count,now,true)
            end
        end
        state.bridge.settled_cargo[site]=row
        state.bridge.settled_levels[site]=next(levels) and levels or nil
        state.bridge.finished_convoys[tostring(shipment.lr_id)]=shipment.source
    end
    if shipment.kind=='freight' then
        if shipment.cash>0 then carrier_payment(state,shipment.members[1],shipment.cash) end
    else
        ledger.adjust_funds(home,shipment.cash)
    end
end

local function assess(state, shipment, at, exchange, options)
    local home=state.towns[tostring(shipment.source)]
    local town=state.towns[tostring(shipment.dest)]
    if not home or not town then return end
    local public=shipment.lr_id and town.lr_treasury~=nil
    local function budget()
        return public and math.max(0,town.lr_treasury-(town.contract_treasury_reserved or 0)) or ledger.balance(town)
    end
    local function pay(delta)
        if public then town.lr_treasury=town.lr_treasury+delta
        else ledger.adjust_funds(town,delta) end
    end
    local changes=shipment.assessment or {}
    for _,key in ipairs(cargo_keys(shipment.cargo)) do
        local facts=shipment.goods[key] or {}
        local price=cargo_price(town,shipment,key)
        local target=math.max(0,town.demand-ledger.available_stock(town,key))
        local sell=math.min(shipment.cargo[key],target,budget()/price)
        if sell>0 and (price>=cargo_price(home,shipment,key) or shipment.lr_id) and
                (not options.trade_good or options.trade_good(town.site,key)) then
            if exchange then
                local levels=shipment.cargo_levels
                local taken=levels and quality.adjust(levels,key,shipment.cargo[key],-sell)
                ledger.adjust_stock(town,key,sell,{base=facts.base,quality=not levels and facts.quality or 0,levels=taken})
                ledger.note_trade(town,key,-sell,at)
                pay(-sell*price)
                ledger.record_commerce(state,shipment.source,shipment.dest,sell*price)
                shipment.cash=shipment.cash+sell*price
                shipment.cargo[key]=shipment.cargo[key]-sell
            end
            changes[key]={sell=sell,price=price}
        end
    end
    for _,key in ipairs(cargo_keys(town.stock)) do
        local facts=town.goods[key] or {}
        local held=ledger.quantity(town,key)
        local levels=town.stock_levels and town.stock_levels[key]
        local price=graded_price(town,key,facts.base,levels,held)
        local spare=math.max(0,held-town.demand/2)
        local buy=math.min(spare,math.max(0,home.demand-ledger.available_stock(home,key)),shipment.cash/price,12)
        if buy>0 and graded_price(home,key,facts.base,levels,held)>price and
                (not shipment.lr_id or not options.living_good or options.living_good(key)) and
                (not options.trade_good or options.trade_good(home.site,key)) then
            if exchange then
                local _,_,levels=ledger.adjust_stock(town,key,-buy)
                if shipment.cargo_levels then quality.merge(shipment.cargo_levels,key,levels) end
                ledger.note_trade(town,key,buy,at)
                pay(buy*price)
                ledger.record_commerce(state,shipment.source,shipment.dest,buy*price)
                shipment.cash=shipment.cash-buy*price
                shipment.cargo[key]=(shipment.cargo[key] or 0)+buy
                shipment.goods[key]={base=facts.base,quality=not shipment.cargo_levels and facts.quality or nil}
            end
            changes[key]=changes[key] or {}
            changes[key].buy,changes[key].buy_price=buy,price
        end
    end
    shipment.assessment,shipment.last_market=changes,at
end

local function return_leg(shipment, now)
    shipment.phase,shipment.site='returning',nil
    shipment.left,shipment.at=now,now+shipment.ticks
end

local function freight_manifest(s)
    local rows={}
    for _,key in ipairs(cargo_keys(s.cargo)) do
        local facts=s.goods[key] or {}
        rows[#rows+1]={good=key,count=s.cargo[key],quality=facts.quality,base=facts.base}
    end
    return rows
end

local function remote_round(state,s,when,options)
    local order=ledger.job(state,s.job_id)
    if not order then return end
    local receiver,evidence=options.confirm_freight(s,order,when)
    if not receiver then return end
    local candidates={{shipment=s,evidence=evidence}}
    for _,candidate in ipairs(list(state,s.dest)) do
        if candidate~=s and candidate.kind=='freight' then
            local other=ledger.job(state,candidate.job_id)
            if other then
                local official,proof=options.confirm_freight(candidate,other,when)
                if official==receiver and ledger.same_receiving_place(evidence,proof) then
                    candidates[#candidates+1]={shipment=candidate,evidence=proof}
                end
            end
        end
    end
    table.sort(candidates,function(a,b) return a.shipment.id<b.shipment.id end)
    local rows,entries={},{}
    local town=state.towns[tostring(s.dest)]
    for _,candidate in ipairs(candidates) do
        local shipment=candidate.shipment
        local manifest=freight_manifest(shipment)
        local job=ledger.job(state,shipment.job_id)
        if ledger.inspect_rows(job,town,manifest) and report_arrival(state,shipment.id,s.dest,receiver,
                {now=when,evidence=candidate.evidence,
                    authorized=candidate.evidence.building and candidate.evidence.building.keeper==receiver}) then
            entries[#entries+1]={id=job.id,evidence=candidate.evidence}
            for _,row in ipairs(manifest) do rows[#rows+1]=row end
        end
    end
    local result=ledger.inspect_batch(state,entries,receiver,rows,{now=when})
    if result then finish_inspected(state,result,when) end
    return s.phase=='returning'
end

local function wait_for_road(state,s,when)
    if s.phase~='outbound' and s.phase~='returning' or s.bridge_wait or s.home_arrival then return false end
    local r=ledger.route(state,s.source,s.dest)
    if r and (r.high_pass or r.closed or s.blocked_at) then
        local closed=reqscript('internal/resident-contracts/trade_demand').closed(r,when)
        if closed then
            if not s.blocked_at then s.blocked_at,s.travel_due=when,s.at end
            s.at=when+DAY
            return true
        elseif s.blocked_at then
            local delay=when-s.blocked_at
            s.left,s.at=s.left+delay,s.travel_due+delay
            s.blocked_at,s.travel_due=nil,nil
            return s.at>when
        end
    end
    return false
end

local function step(state, s, when, options)
    if wait_for_road(state,s,when) then return end
    local passage=not options.trade_route or options.trade_route(s.source,s.dest,s.members[1])
    if s.phase=='outbound' then
        if options.travel_loss then options.travel_loss(s,s.ticks/DAY) end
        for key,count in pairs(s.rations or {}) do s.rations[key]=count/2 end
        s.phase,s.site,s.arrival='staying',s.dest,when
        if s.kind=='caravan' then
            if s.consignment_id then
                reqscript('internal/resident-contracts/consignment_sales').arrive(state,s,when,options,passage)
            end
            if not passage and not s.physicalized then return return_leg(s,when) end
            if passage and not s.consignment_id then assess(state,s,when,false,options) end
        end
        s.at=when+(s.kind=='caravan' and (s.stay_ticks or (3+s.id%4)*DAY) or s.handling_ticks or DAY)
        if options.crew_stop then options.crew_stop(s) end
    elseif s.phase=='staying' then
        if s.kind=='caravan' then
            if s.physicalized then
                if s.projection and s.projection.pending then s.at=when+DAY;return end
            elseif passage and not s.consignment_id then assess(state,s,when,true,options) end
        else
            if passage and options.confirm_freight and remote_round(state,s,when,options) then return end
            s.at=when+DAY
            return
        end
        return_leg(s,when)
    elseif s.phase=='returning' then
        if not s.crew_home and (s.road_army or s.projection) and options.crew_home then
            s.crew_home=options.crew_home(s)~=false
            if not s.crew_home then
                s.home_arrival=s.home_arrival or when
                s.at=when+DAY
                return
            end
        end
        if s.physicalized then
            s.home_arrival=s.home_arrival or when
            s.at=when+DAY
            return
        end
        if options.travel_loss then options.travel_loss(s,s.ticks/DAY) end
        if s.consignment_id then reqscript('internal/resident-contracts/consignment_sales').home(state,s,when) end
        unload_home(state,s,when)
        state.shipments[tostring(s.id)]=nil
    end
end

local function earlier(a,b)
    if a.at~=b.at then return a.at<b.at end
    return a.id<b.id
end

local function next_due(state, now)
    local due,step_kind
    for _,s in pairs(state.shipments) do
        if s.at<=now and not s.bridge_wait and (not due or earlier(s,due)) then due,step_kind=s,'shipment' end
    end
    for _,l in ipairs(state.letters) do
        if l.phase=='travelling' and l.at<=now and state.towns[tostring(l.to)] and
                (not due or earlier(l,due)) then due,step_kind=l,'letter' end
    end
    if state.next_day<=now and (not due or state.next_day<due.at) then return nil,'day',state.next_day end
    return due,step_kind,due and due.at
end

local function daily(state, when, options)
    for _,s in pairs(state.shipments) do wait_for_road(state,s,when) end
    if options.consignment_day and state.consignments then options.consignment_day(state,when) end
    if options.dispatch~=false then
        local ordered={}
        for _,town in pairs(state.towns) do ordered[#ordered+1]=town end
        table.sort(ordered,function(a,b) return a.site<b.site end)
        for _,town in ipairs(ordered) do ledger.produce(town,when,options.consume_public) end
        if #ordered>0 then contracts().day(state,when,options,ordered) end
        local ready={}
        for _,c in pairs(state.supply_contracts or {}) do
            local term=c.terms and c.terms[tostring(c.period)]
            if c.phase=='confirmed' and not c.lr_owned and term and term.phase=='open' and term.opened<when then
                ready[c.source]=true
            end
        end
        for _,town in ipairs(ordered) do
            if town.market or town.issuer then dispatch(state,town,when,options,ready[town.site]) end
        end
    else
        for _,town in pairs(state.towns) do ledger.produce(town,when,options.consume_public) end
    end
    state.next_day=when+DAY
end

function advance(state, now, options)
    options=options or {}
    if now<state.clock then return false,'clock-behind' end
    local changed,limit=false,options.budget or 64
    for _=1,limit do
        local entry,kind,when=next_due(state,now)
        if not kind then
            state.clock=now
            return changed,true
        end
        if kind=='day' then
            daily(state,when,options)
        elseif kind=='shipment' then
            step(state,entry,when,options)
        else
            if entry.contract_id then contracts().deliver(state,entry,when,options)
            else ledger.deliver_letter(state,entry,when) end
        end
        state.clock=math.max(when,state.clock)
        changed=true
    end
    return changed,false
end

function list(state, site)
    local rows={}
    for _,s in pairs(state.shipments) do
        if not s.bridge_wait and (not site or s.phase=='staying' and s.site==site) then
            rows[#rows+1]=s
        end
    end
    table.sort(rows,function(a,b) return a.id<b.id end)
    return rows
end

local function walking_time(tick)
    return (tick//DAY)*(DAY-90)+math.min(tick%DAY,DAY-90)
end

function resting(s,now)
    return s.blocked_at~=nil or now%DAY>=DAY-90
end

function progress(s,now)
    if s.home_arrival then return 0 end
    local due=s.travel_due or s.at
    local observed=s.blocked_at or now
    local start=walking_time(s.left)
    local duration=walking_time(due)-start
    local fraction=observed>=due and 1 or duration<=0 and 0 or
        math.max(0,math.min(1,(walking_time(observed)-start)/duration))
    return s.phase=='returning' and 1-fraction or fraction
end

function location(state,s,now)
    local home,dest=state.towns[tostring(s.source)],state.towns[tostring(s.dest)]
    if not home or not dest then return end
    if s.phase=='staying' then return dest.x,dest.y end
    local fraction=progress(s,now)
    local route=ledger.route(state,s.source,s.dest)
    local path=s.way or (route and route.way)
    if path and #path>=4 then
        if not s.way and route.way_from~=s.source then fraction=1-fraction end
        local position=fraction*(#path/2-1)
        local pair=math.floor(position)
        local mix=position-pair
        local next_pair=math.min(pair+1,#path/2-1)
        local x,y=path[pair*2+1],path[pair*2+2]
        return x+(path[next_pair*2+1]-x)*mix,y+(path[next_pair*2+2]-y)*mix
    end
    if home.x and dest.x then return home.x+(dest.x-home.x)*fraction,home.y+(dest.y-home.y)*fraction end
end

function hold(state,id,site,physicalized)
    local s=state.shipments[tostring(id)]
    if not s then return nil,'unknown-shipment' end
    if s.bridge_wait then return nil,'living-realms-convoy-obligation' end
    if s.physicalized==true and s.physical_site~=site then return nil,'different-site' end
    s.physicalized=physicalized==true
    if s.physicalized then s.physical_ever=true end
    s.physical_site=s.physicalized and site or nil
    return s
end

function adjust(state,id,site,stock_delta,cash_delta,opts)
    local s=state.shipments[tostring(id)]
    if not s or s.bridge_wait or s.kind~='caravan' then return nil,'not-trading' end
    local packing=opts and opts.packing and s.physicalized and s.physical_site==site
    if not packing and (s.phase~='staying' or s.site~=site) then return nil,'not-trading' end
    local evidence=opts and opts.evidence
    local event=type(evidence)=='table' and evidence.id or evidence
    if s.movements and event and s.movements[tostring(event)] then return s end
    if s.cash+cash_delta<0 then return nil,'insufficient-funds' end
    local outgoing,incoming=opts and opts.outgoing or {},opts and opts.incoming or {}
    local amounts,updated_levels={},{}
    local tracked=s.cargo_levels
    if not tracked and next(incoming) then
        tracked={}
        for key,held in pairs(s.cargo) do
            local grade=s.goods[key] and s.goods[key].quality or 0
            quality.merge(tracked,key,quality.for_grade(math.floor(grade+0.5),held))
        end
    end
    for key,count in pairs(stock_delta) do
        local held=s.cargo[key] or 0
        if held+count < -1e-9 then return nil,'insufficient-stock' end
        amounts[key]=math.max(0,held+count)
        if tracked then
            local prior=tracked[key]
            local copy=prior and {[key]={table.unpack(prior)}} or {}
            local sold,bought=outgoing[key],incoming[key]
            local take,add=math.max(0,-count),math.max(0,count)
            if sold or bought then
                take=sold and sold.count or 0
                add=bought and bought.count or 0
            end
            if math.abs(add-take-count)>1e-9 or take>held+1e-9 then return nil,'insufficient-stock' end
            local _,reason=quality.adjust(copy,key,held,-take,s.cargo_levels and sold and sold.levels or nil)
            if reason then return nil,reason end
            quality.merge(copy,key,bought and bought.levels)
            updated_levels[key]=copy[key] or false
        end
    end
    if tracked then
        for key,levels in pairs(updated_levels) do tracked[key]=levels or nil end
        s.cargo_levels=tracked
    end
    for key,amount in pairs(amounts) do
        s.cargo[key]=amount>0 and amount or nil
        if amount>0 and not s.goods[key] and opts and opts.bases then
            s.goods[key]={base=opts.bases[key]}
        end
    end
    s.cash=s.cash+cash_delta
    if event then
        local market=not packing and state.towns[tostring(site)]
        if market then
            local given,received=math.max(0,-cash_delta),math.max(0,cash_delta)
            for key,row in pairs(outgoing) do given=given+row.count*ledger.price(market,key,0) end
            for key,row in pairs(incoming) do received=received+row.count*ledger.price(market,key,0) end
            ledger.record_commerce(state,s.source,site,math.min(given,received))
        end
        s.movements=s.movements or {}
        s.movements[tostring(event)]=true
    end
    return s
end

function report_arrival(state,id,site,receiver,opts)
    local s=state.shipments[tostring(id)]
    if not s or s.phase~='staying' or s.site~=site or s.kind~='freight' then return nil,'not-hauling' end
    local job=ledger.job(state,s.job_id)
    local evidence=opts.evidence
    if not job or not ledger.valid_evidence(job,receiver,evidence) or evidence.carrier~=job.owner or
            evidence.tick and evidence.tick<(s.arrival or 0) then return nil,'no-witness' end
    local point=evidence.point
    local assigned=job.receiving_point or job.dock and job.dock.delivery and job.dock.delivery.absolute
    if point and assigned and not ledger.same_receiving_place({site=site,point=assigned},evidence) then
        return nil,'wrong-receiving-place'
    end
    if job.phase=='hauling' then
        local result,reason=ledger.report(state,job.id,job.owner,receiver,site,opts)
        if not result then return nil,reason end
        carrier_payment(state,job.owner,result.dest_fee+s.cash)
        s.cash=0
    end
    if job.phase~='reported' then return nil,'not-awaiting-inspection' end
    if point then job.receiving_point={x=point.x,y=point.y,z=point.z} end
    return job
end

function finish_inspected(state,orders,now)
    local settled={}
    for _,job in ipairs(orders) do settled[job.id]=true end
    for _,s in pairs(state.shipments) do
        if s.kind=='freight' and s.phase=='staying' and settled[s.job_id] then
            s.cargo={}
            s.physicalized,s.physical_site=nil,nil
            if s.projection then s.projection.shelf,s.projection.closed=nil,true end
            return_leg(s,now or state.clock)
        end
    end
end

function confirm(state,id,site,receiver,rows,opts)
    local s=state.shipments[tostring(id)]
    local job=s and ledger.job(state,s.job_id)
    local town=state.towns[tostring(site)]
    if not job or not town or not ledger.inspect_rows(job,town,rows) then return nil,'invalid-cargo' end
    local reported,reason=report_arrival(state,id,site,receiver,opts)
    if not reported then return nil,reason end
    local inspected,err=ledger.inspect(state,reported.id,receiver,rows,opts)
    if inspected then finish_inspected(state,{inspected},opts.now) end
    return inspected,err
end
