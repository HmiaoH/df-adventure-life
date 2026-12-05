--@ module=true
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local demand=reqscript('internal/resident-contracts/trade_demand')
local grades=reqscript('internal/resident-contracts/living_realms_quality')
local DAY,WEEK,SEASON=ledger.DAY,ledger.WEEK,demand.SEASON

local function towns(state,c)
    return state.towns[tostring(c.source)],state.towns[tostring(c.dest)]
end

local function term_for(c)
    return c.terms and c.terms[tostring(c.period)]
end

local function event(state,c,kind,site,now,extras)
    local e={id=ledger.number(state),kind=kind,at=now,heard_at=site,witness_site=site,
        contract_id=c.id,period=c.period,periods=c.periods,source=c.source,dest=c.dest,
        buyer=c.buyer,issuer=c.issuer,good=c.good,purpose=c.purpose,count=c.count,
        remaining=math.max(0,c.count-(c.delivered or 0))}
    for key,value in pairs(extras or {}) do e[key]=value end
    state.contract_events=state.contract_events or {}
    state.contract_events[#state.contract_events+1]=e
end

local function ordered_contracts(state)
    local result={}
    for _,c in pairs(state.supply_contracts or {}) do
        if not c.lr_owned then result[#result+1]=c end
    end
    table.sort(result,function(a,b) return a.due<b.due or a.due==b.due and a.id<b.id end)
    return result
end

local function courier(state,from,options)
    local t=state.towns[tostring(from)]
    if not t then return end
    for _,id in ipairs(t.carriers or (t.carrier and {t.carrier} or {})) do
        if (not options or not options.available or options.available(id)) and not ledger.active(state,id) then
            local away=false
            for _,l in ipairs(state.letters) do
                if l.phase=='travelling' and l.courier==id then away=true;break end
            end
            for _,s in pairs(state.shipments) do
                for _,member in ipairs(s.members or {}) do if member==id then away=true;break end end
            end
            if not away then return id end
        end
    end
end

local function send(state,c,kind,from,to,recipient,now,ticks,options)
    state.letters[#state.letters+1]={id=ledger.number(state),contract_id=c.id,period=c.period,kind=kind,
        source=from,dest=to,to=to,recipient=recipient,courier=courier(state,from,options),phase='travelling',at=now+ticks}
end

local function buyer_money(t,c)
    if c and c.lr_shared then
        local treasury=t.lr_treasury
        if treasury==nil then
            treasury=t.cash-(t.reserved or 0)-(t.freight_reserved or 0)-(t.contract_reserved or 0)
        else
            treasury=treasury-(t.contract_treasury_reserved or 0)
        end
        return math.max(0,treasury+(t.households or 0))
    end
    return t.lr_treasury and math.max(0,t.lr_treasury-(t.contract_treasury_reserved or 0)) or ledger.balance(t)
end

local function pay_buyer(t,delta,c)
    if t.lr_treasury~=nil then t.lr_treasury=t.lr_treasury+delta
    elseif c and c.lr_shared then t.cash=t.cash+delta
    else ledger.adjust_funds(t,delta) end
end

local function reserve_buyer(t,delta)
    local field=t.lr_treasury and 'contract_treasury_reserved' or 'contract_reserved'
    t[field]=math.max(0,(t[field] or 0)+delta)
end

local function unlock_source(a,term)
    if term.stock and term.stock>0 then
        ledger.adjust_stock(a,term.good,term.stock,{base=term.base,quality=term.quality,levels=term.levels})
        term.stock,term.levels=0,nil
    end
    if (term.capital or 0)>0 then
        a.contract_reserved=math.max(0,(a.contract_reserved or 0)-term.capital)
        term.capital=0
    end
    if (term.shop_units or 0)>0 then
        local held=a.contract_shelves or {}
        held[term.good]=math.max(0,(held[term.good] or 0)-term.shop_units)
        term.shop_units=0
    end
end

function release(state,c)
    local term=term_for(c)
    if not term or term.phase~='open' then return end
    local a,b=towns(state,c)
    unlock_source(a,term)
    reserve_buyer(b,-(term.goods_hold or 0))
    term.goods_hold=0
    b.contract_reserved=math.max(0,(b.contract_reserved or 0)-(term.fee_hold or 0))
    term.fee_hold=0
    c.terms[tostring(c.period)]=nil
end

local function shopping_reservations(state,site,good)
    local total,by_lot=0,{}
    for _,job in pairs(state.jobs) do
        if job.phase=='hauling' and job.source==site and job.procurement then
            for i,row in ipairs(job.rows) do
                if row.good==good and row.shop then
                    local key=table.concat({row.shop.holder,row.shop.building or ('counter/'..row.shop.counter),
                        row.good,row.quality,row.base},'/')
                    local n=math.max(0,row.count-((job.procured or {})[tostring(i)] or 0))
                    by_lot[key]=(by_lot[key] or 0)+n
                    total=total+n
                end
            end
        end
    end
    return total,by_lot
end

local function free_shop_list(state,c,stock)
    local _,reserved=shopping_reservations(state,c.source,c.good)
    local result={}
    for _,lot in ipairs(stock) do
        if lot.good==c.good and lot.shop and lot.shop.holder and (lot.shop.building or lot.shop.counter) then
            local key=table.concat({lot.shop.holder,lot.shop.building or ('counter/'..lot.shop.counter),
                lot.good,lot.quality,lot.base},'/')
            local used=math.min(reserved[key] or 0,lot.count)
            reserved[key]=math.max(0,(reserved[key] or 0)-used)
            if used<lot.count then
                local row={}
                for field,value in pairs(lot) do row[field]=value end
                row.count=lot.count-used
                result[#result+1]=row
            end
        end
    end
    return result
end

local function available_shop(state,a,good,now)
    local sample=a.market_sample
    if not sample or now<sample.at or now-sample.at>WEEK then return 0 end
    local count=(sample.goods[good] or {}).count or 0
    if count<=0 then return 0 end
    return math.max(0,count-((a.contract_shelves or {})[good] or 0)-shopping_reservations(state,a.site,good))
end

local function lots(a,good)
    local held=ledger.quantity(a,good)
    if not a.stock_levels then
        return math.floor((a.goods[good] or {}).quality or 0),math.floor(held)
    end
    local grade,units=0,0
    for i=0,5 do
        local n=math.floor(grades.units(a.stock_levels[good],held,i))
        if n>units then grade,units=i,n end
    end
    return grade,units
end

local function committed(c)
    local n=c.consignment_due or 0
    for _,lot in pairs(c.portions or {}) do
        if lot.phase=='claimed' and lot.period==c.period then n=n+lot.count end
    end
    return n
end

function uncovered(c)
    local term=term_for(c)
    local open=term and term.phase=='open' and term.count or 0
    return math.max(0,c.count-(c.delivered or 0)-committed(c)-open)
end

local function active_route(options,a,b,c)
    return (not options.trade_route or options.trade_route(a.site,b.site))
        and (not options.trade_good or options.trade_good(b.site,c.good))
end

local function prepare(state,c,now,options)
    if c.phase~='confirmed' or c.due<=now or term_for(c) then return end
    local a,b=towns(state,c)
    local route=demand.passage(state,c.source,c.dest,now)
    if not a or not b or not route or route.closed or not active_route(options,a,b,c) or now+route.ticks>c.due then return end
    local stops=options.freight_stops and options.freight_stops(a,b)
    if options.freight_stops and not stops then return end
    stops=stops or {issuer=a.issuer,receiver=b.issuer}
    if not stops.issuer or not stops.receiver or c.issuer and c.issuer~=stops.issuer
            or c.receiver and c.receiver~=stops.receiver then return end
    if options.available and (not options.available(stops.issuer) or not options.available(stops.receiver)) then return end
    c.issuer,c.receiver=stops.issuer,stops.receiver
    c.buyer=c.buyer or c.requester or c.receiver
    local grade,held=lots(a,c.good)
    local shop=available_shop(state,a,c.good,now)
    local remaining=c.count-(c.delivered or 0)-committed(c)
    if remaining<=0 or c.periods>1 and now<c.due-SEASON then return end
    c.lr_worked=true
    c.lr_short=buyer_money(b,c)+1e-9<remaining*c.unit_price
    local count=math.min(math.floor(remaining),math.max(held,shop),route.capacity,10)
    if count<=0 then return end
    local base=(a.goods[c.good] or {}).base or ((a.market_sample or {}).goods or {})[c.good] and
        a.market_sample.goods[c.good].base or 1
    local shop_only=shop>held
    local ask=shop_only and a.market_sample.goods[c.good].price or 0
    local term={good=c.good,base=base,quality=grade,phase='open',opened=now,dock=stops.dock}
    local money=ledger.balance(a)
    while count>=1 do
        local rows={{good=c.good,quality=grade,count=count,base=base}}
        term.capital=ledger.fee_ceiling(a,rows,route.ticks)+count*ask
        term.goods_hold=count*c.unit_price
        local receiving_fee=ledger.fee_ceiling(b,rows,route.ticks)
        term.fee_hold=receiving_fee
        local shared_fee=b.lr_treasury==nil and receiving_fee or 0
        if term.capital<=money and term.goods_hold+shared_fee<=buyer_money(b,c)
                and receiving_fee<=ledger.balance(b) then break end
        count=count-1
    end
    if count<1 then return end
    term.count=count
    term.id=ledger.number(state)
    if shop_only then
        a.contract_shelves=a.contract_shelves or {}
        a.contract_shelves[c.good]=(a.contract_shelves[c.good] or 0)+count
        term.shop_units=count
    else
        local levels=a.stock_levels and grades.for_grade(grade,count)
        local amount,_,taken=ledger.adjust_stock(a,c.good,-count,levels and {levels=levels})
        if not amount then return end
        term.stock,term.levels=count,taken
    end
    a.contract_reserved=(a.contract_reserved or 0)+term.capital
    reserve_buyer(b,term.goods_hold)
    b.contract_reserved=(b.contract_reserved or 0)+term.fee_hold
    c.terms=c.terms or {}
    c.terms[tostring(c.period)]=term
    return term
end

local function debt(c,amount)
    if amount>0 then c.debt=(c.debt or 0)+amount end
end

local close_period

local function settle_goods(state,c,term,accepted,now)
    local a,b=towns(state,c)
    local value=accepted*c.unit_price
    reserve_buyer(b,-(term.goods_hold or 0))
    term.goods_hold=0
    local paid=math.min(value,buyer_money(b,c))
    pay_buyer(b,-paid,c)
    ledger.adjust_funds(a,paid)
    ledger.record_commerce(state,c.source,c.dest,paid)
    debt(c,value-paid)
    term.accepted,term.goods_value,term.goods_paid,term.debt=accepted,value,paid,value-paid
    term.phase,term.settled='settled',now
    return paid
end

function receive(state,order,rows,clerk,now)
    local c=(state.supply_contracts or {})[order.contract_id]
    local term=c and (c.portions or {})[tostring(order.id)] or c and (c.terms or {})[tostring(order.term_id)]
    if not term or term.phase~='claimed' or term.job_id~=order.id then return end
    -- inspect_batch apportions each grade amongst competing bills before this
    -- callback. A more valuable substitute only affects appraisal, never units.
    local accepted=math.min(term.count,term.count*(order.matched or 0)/100)
    if math.abs(accepted-math.floor(accepted+0.5))<1e-9 then accepted=math.floor(accepted+0.5) end
    settle_goods(state,c,term,accepted,now)
    if c.period==order.term_id then c.delivered=(c.delivered or 0)+accepted end
    order.goods_received,order.goods_paid,order.goods_debt=accepted,term.goods_paid,term.debt
    event(state,c,'delivery_counted',c.dest,now,{period=order.term_id,count=accepted,carrier=order.owner,
        clerk=clerk,recipient=clerk,job_id=order.id,receipt_id=order.id,goods_value=term.goods_value,goods_paid=term.goods_paid})
    local route=ledger.route(state,c.source,c.dest)
    if route then
        send(state,c,'goods_receipt',c.dest,c.source,c.issuer,now,route.ticks)
        local l=state.letters[#state.letters]
        l.count,l.period,l.job_id,l.clerk,l.remaining=accepted,order.term_id,order.id,clerk,math.max(0,c.count-(c.delivered or 0))
        l.inspected_at=now
    end
    if c.phase=='confirmed' and c.period==order.term_id and c.delivered>=c.count-1e-9 then
        close_period(state,c,now)
    elseif term_for(c)==term and c.phase=='confirmed' and c.period==order.term_id and now<c.due
            and (c.delivered or 0)<c.count then
        c.portions=c.portions or {}
        c.portions[tostring(order.id)]=term
        c.terms[tostring(c.period)]=nil
    end
end

function close_period(state,c,now)
    local a,b=towns(state,c)
    local term=term_for(c)
    if term and term.phase=='open' then release(state,c) end
    local missing=math.max(0,c.count-(c.delivered or 0))
    local owed=c.lr_worked and not c.paused_overdue and not c.blocked and missing*(c.penalty or 0) or 0
    local paid=0
    if c.lr_short then
        paid=math.min(buyer_money(b,c),owed)
        pay_buyer(b,-paid,c)
        ledger.adjust_funds(a,paid)
        debt(c,owed-paid)
    elseif owed>0 then
        paid=math.min(ledger.balance(a),owed)
        ledger.adjust_funds(a,-paid)
        pay_buyer(b,paid,c)
    end
    c.short=(c.short or 0)+missing
    c.penalties_paid=(c.penalties_paid or 0)+paid
    c.terms=c.terms or {}
    c.terms[tostring(c.period)]=term or {good=c.good,count=c.count}
    local entry=c.terms[tostring(c.period)]
    entry.missing,entry.penalty_paid,entry.closed=missing,paid,now
    if entry.phase~='claimed' then entry.phase='closed' end
    event(state,c,'period_closed',c.dest,now,{recipient=c.buyer,count=c.delivered or 0,remaining=missing})
    if missing>0 and c.lr_worked and not c.paused_overdue and not c.blocked then
        c.phase='defaulted'
        c.default_side=c.lr_short and 'buyer' or 'supplier'
    elseif c.period>=c.periods then
        c.phase=missing>0 and 'expired' or 'complete'
    else
        c.period,c.delivered,c.due=c.period+1,0,c.due+SEASON
        c.consignment_due=nil
        c.lr_worked,c.lr_short,c.blocked,c.paused_overdue=false,false,nil,nil
    end
end

function receive_consignment(state,c,sale,now)
    local receipt=sale.resale
    c.delivered=(c.delivered or 0)+receipt.count
    event(state,c,'delivery_counted',c.dest,now,{count=receipt.count,carrier=sale.buyer,clerk=receipt.receiver,
        recipient=receipt.receiver,consignment_id=sale.id,goods_value=receipt.paid,goods_paid=receipt.paid})
    if c.delivered>=c.count then close_period(state,c,now) end
end

local function eligible(options,a,b,c)
    return (not options.trade_route or options.trade_route(a.site,b.site)) and
        (not options.trade_good or options.trade_good(b.site,c.good)) and
        (not options.available or options.available(c.issuer) and options.available(c.buyer) and options.available(c.receiver or c.buyer))
end

local function unassigned_need(state,b,purpose,project,due,forecast,except)
    local authorized=0
    for _,other in pairs(state.supply_contracts or {}) do
        if other~=except and not other.lr_owned and other.dest==b.site and other.purpose==purpose and other.project==project
                and other.due<=due and (other.phase=='accepted' or other.phase=='confirmed') then
            authorized=authorized+math.max(0,other.count-(other.delivered or 0))
        end
    end
    return math.max(0,forecast.shortage-math.max(0,authorized-(forecast.contract_imports or 0)))
end

function deliver(state,l,now,options)
    options=options or {}
    local c=(state.supply_contracts or {})[l.contract_id]
    if l.phase~='travelling' or l.at>now then return false end
    if not c or c.lr_owned then l.phase='expired';return true end
    local a,b=towns(state,c)
    local route=demand.passage(state,c.source,c.dest,now)
    if not a or not b or not route then l.phase='expired';return true end
    if not eligible(options,a,b,c) or route.closed or l.courier and options.available and not options.available(l.courier) then
        l.at=now+DAY
        if l.kind~='goods_receipt' and l.at>=c.due then
            l.phase='expired'
            c.phase='cancelled'
        end
        return true
    end
    l.phase,l.delivered='delivered',now
    if l.kind=='goods_receipt' then
        event(state,c,'receipt_received',c.source,now,{period=l.period,recipient=c.issuer,clerk=l.clerk,
            count=l.count,remaining=l.remaining,job_id=l.job_id,receipt_id=l.job_id,messenger=l.courier,
            inspected_at=l.inspected_at,witness_site=c.dest})
    elseif now>=c.due then
        c.phase='cancelled'
    elseif l.kind=='request' and c.phase=='proposed' then
        local _,held=lots(a,c.good)
        if math.max(held,available_shop(state,a,c.good,now))<1 then c.phase='cancelled';return true end
        c.phase='reply'
        send(state,c,'supplier_bid',c.source,c.dest,c.buyer,now,route.ticks,options)
    elseif l.kind=='supplier_bid' and c.phase=='reply' then
        local project=c.project and (b.projects or {})[c.project]
        local forecast=demand.forecast(state,b,c.purpose,c.good,now,c.due,project)
        local unassigned=unassigned_need(state,b,c.purpose,c.project,c.due,forecast,c)
        if c.project and (not project or (project.until_tick or 0)<now) or unassigned<=0 or buyer_money(b)<c.unit_price then
            c.phase='cancelled'
            return true
        end
        c.count=math.min(c.count,unassigned)
        c.phase='accepted'
        event(state,c,'proposal_received',c.dest,now,{recipient=c.buyer,messenger=l.courier})
        send(state,c,'buyer_confirmation',c.dest,c.source,c.issuer,now,route.ticks,options)
    elseif l.kind=='buyer_confirmation' and c.phase=='accepted' then
        c.phase='confirmed'
        event(state,c,'contract_confirmed',c.source,now,{recipient=c.issuer,messenger=l.courier})
        prepare(state,c,now,options)
    end
    return true
end

local function propose(state,b,now,options)
    if not b.issuer or (b.people or 0)<=0 then return end
    local active={}
    for _,c in pairs(state.supply_contracts or {}) do
        if not c.lr_owned and c.dest==b.site and (c.phase=='confirmed' or c.phase=='proposed' or c.phase=='reply' or c.phase=='accepted') then
            active[c.source..'/'..(c.project or c.purpose)]=true
        end
    end
    local candidates,forecasts={},{}
    for _,edge in ipairs(ledger.routes(state,b.site)) do
        local a=state.towns[tostring(edge.site)]
        local route=a and demand.passage(state,a.site,b.site,now)
        if a and a.issuer and route and not route.closed and route.capacity>0 and
                (not options.trade_route or options.trade_route(a.site,b.site)) then
            local due=now+SEASON
            local catalogue={}
            for good,n in pairs(a.stock) do if n>=1 then catalogue[good]=true end end
            for good in pairs(a.market_sample and a.market_sample.goods or {}) do
                if available_shop(state,a,good,now)>0 then catalogue[good]=true end
            end
            local function consider(good,purpose,key,project)
                if not purpose or active[a.site..'/'..key] or not project and demand.weekly_use(b,purpose)<=0 then return end
                if options.trade_good and not options.trade_good(b.site,good) then return end
                local deadline=project and now+4*route.ticks+2*WEEK or due
                if now+4*route.ticks>deadline then return end
                local lookup=key..'/'..deadline
                local f=forecasts[lookup] or demand.forecast(state,b,purpose,good,now,deadline,project)
                forecasts[lookup]=f
                local _,held=lots(a,good)
                local uncovered=unassigned_need(state,b,purpose,project and key or nil,deadline,f)
                local units=math.min(uncovered,route.capacity,math.max(held,available_shop(state,a,good,now)))
                local sample=a.market_sample and a.market_sample.goods[good]
                local base=(a.goods[good] or {}).base or sample and sample.base or 1
                local ask=math.max(ledger.price(a,good,0,base),held<1 and sample and sample.price or 0)
                local bid=ledger.price(b,good,0,base)
                if bid<ask or units<1 then return end
                local count=math.min(units,math.floor(buyer_money(b)/bid),24)
                if count<1 then return end
                local repeated=not project and f.consumption>f.production
                -- A temporary opportunity in a merchant's shop cannot underwrite a year of output.
                if repeated then
                    local home=demand.forecast(state,a,purpose,good,now,now+SEASON*4)
                    local supply=held+(a.supply[good] or 0)*SEASON*4/WEEK
                    local needs=math.max(0,home.consumption+home.exports-home.imports)
                    repeated=supply>=4*count+needs
                end
                local score=math.min(1,f.shortage/math.max(1,f.consumption))+math.min(1,count/f.shortage)
                local candidate={source=a.site,dest=b.site,good=good,purpose=purpose,
                    project=project and key or nil,count=count,unit_price=bid,penalty=math.max(1,math.floor(bid/4)),
                    made=now,due=deadline,period=1,periods=repeated and 4 or 1,delivered=0,
                    phase='proposed',ticks=route.ticks,score=score,terms={},forecast=f,
                    site_population=b.people,requester=project and project.worker or demand.worker(b,purpose),
                    required_at=project and project.building,government=b.holder}
                local house_key=a.site..'/'..key
                local old=candidates[house_key]
                if not old or score>old.score or score==old.score and (candidate.ticks<old.ticks
                        or candidate.ticks==old.ticks and (a.site<old.source or a.site==old.source and good<old.good)) then
                    candidates[house_key]=candidate
                end
            end
            for good in pairs(catalogue) do
                local purpose=demand.group(good)
                consider(good,purpose,purpose)
                for key,p in pairs(b.projects or {}) do
                    if (p.good==good or p.goods and p.goods[good]) and p.until_tick and p.until_tick>=now then
                        consider(good,p.purpose or 'project',key,p)
                    end
                end
            end
        end
    end
    local ranked={}
    for _,c in pairs(candidates) do ranked[#ranked+1]=c end
    table.sort(ranked,function(left,right)
        if left.score~=right.score then return left.score>right.score end
        if left.ticks~=right.ticks then return left.ticks<right.ticks end
        if left.source~=right.source then return left.source<right.source end
        return (left.project or left.purpose)<(right.project or right.purpose)
    end)
    local asked,first=0,nil
    for _,chosen in ipairs(ranked) do
        local key=chosen.project or chosen.purpose
        if not first or first==key then
            local a=state.towns[tostring(chosen.source)]
            local stops=options.freight_stops and options.freight_stops(a,b)
            if stops or not options.freight_stops then
                chosen.issuer=stops and stops.issuer or a.issuer
                chosen.receiver=stops and stops.receiver or b.issuer
                chosen.buyer=chosen.requester or chosen.receiver
                if chosen.issuer and chosen.buyer and chosen.receiver and eligible(options,a,b,chosen) then
                    first,asked=key,asked+1
                    chosen.id='adventure/'..ledger.number(state)
                    chosen.score=nil
                    state.supply_contracts=state.supply_contracts or {}
                    state.supply_contracts[chosen.id]=chosen
                    send(state,chosen,'request',b.site,a.site,chosen.issuer,now,chosen.ticks,options)
                    if asked>=3 then break end
                end
            end
        end
    end
end

function day(state,when,options,towns_in_order)
    for _,c in ipairs(ordered_contracts(state)) do
        if c.phase=='confirmed' then
            local a,b=towns(state,c)
            local route=a and b and demand.passage(state,c.source,c.dest,when)
            c.blocked=not route or route.closed or not active_route(options,a,b,c) or nil
            if when>=c.due then close_period(state,c,when) end
            if c.phase=='confirmed' then prepare(state,c,when,options) end
        end
    end
    for _,town in ipairs(towns_in_order) do
        if (when//DAY)%7==town.site%7 then propose(state,town,when,options) end
    end
end

local function can_carry(t,state,who)
    local id=tostring(who)
    return math.type(who)=='integer' and who>=0 and not ledger.active(state,who,t.site)
        and ledger.reputation(t,who)>-60 and ((t.awaiting_count or {})[id] or 0)==0
        and not (t.loss_notices or {})[id]
end

function quote(state,c,carrier,opts)
    opts=opts or {}
    local now=opts.now or state.clock
    local term=term_for(c)
    if c.lr_owned or c.phase~='confirmed' or not term or term.phase~='open' then return nil,'contract-unavailable' end
    local a,b=towns(state,c)
    if not a or not b or not can_carry(a,state,carrier) or carrier==c.issuer or carrier==c.buyer or carrier==c.receiver or
            opts.issuer and c.issuer~=opts.issuer or opts.receiver and c.receiver~=opts.receiver then return nil,'unavailable-carrier' end
    if opts.allowed and not opts.allowed(c.good) then return nil,'restricted-cargo' end
    local link=demand.passage(state,a.site,b.site,now,term)
    if not link or link.closed or link.capacity<term.count or now+link.ticks>c.due then return nil,'route-unavailable' end
    local rows
    local capital=ledger.balance(a)+(term.capital or 0)
    local from_unit=opts.issuer_coin_unit or a.coin_unit
    if opts.stock_list then
        local stock=opts.checked_stock or free_shop_list(state,c,opts.stock_list)
        rows=ledger.shopping_list(a,b,term.count,{stock_list=stock,
            purchasing_power=capital,issuer_coin_unit=from_unit,requested={[c.good]=term.count}})
        local n=0
        for _,r in ipairs(rows) do n=n+r.count end
        if n~=term.count then return nil,'shop-stock-unavailable' end
    elseif (term.stock or 0)>=term.count then
        rows={{good=c.good,count=term.count,quality=term.quality,base=term.base}}
    else
        return nil,'shop-purchase-required'
    end
    local dest_unit=opts.receiver_coin_unit or b.coin_unit
    local outgoing=ledger.freight_fee(a,carrier,rows,link.ticks,opts.issuer_personality,from_unit)
    local incoming=ledger.freight_fee(b,carrier,rows,link.ticks,opts.receiver_personality,dest_unit)
    local hold=ledger.fee_ceiling(b,rows,link.ticks,dest_unit)
    local budget=opts.stock_list and ledger.shopping_cost(rows) or nil
    if outgoing+(budget or 0)>capital or hold>ledger.balance(b)+(term.fee_hold or 0) then return nil,'insufficient-funds' end
    return {source=c.source,dest=c.dest,buyer=c.buyer,buyer_site=c.dest,issuer=c.issuer,receiver=c.receiver,
        purpose=c.purpose,project=c.project,requester=c.requester,required_at=c.required_at,government=c.government,contract_id=c.id,term_id=c.period,lot_id=term.id,period=c.period,periods=c.periods,
        due=c.due,claim_deadline=c.due-link.ticks,goods_value=term.count*c.unit_price,carrier=carrier,
        rows=rows,ticks=link.ticks,dock=term.dock,source_fee=outgoing,dest_fee=incoming,reserve_fee=hold,
        procurement=opts.stock_list and true or nil,purchase_budget=budget,purchase_mint=opts.purchase_mint,
        issuer_coin_unit=from_unit,receiver_coin_unit=dest_unit,issuer_personality=opts.issuer_personality,
        receiver_personality=opts.receiver_personality}
end

function open(state,site)
    local rows={}
    for _,c in ipairs(ordered_contracts(state)) do
        if c.source==site and c.phase=='confirmed' and term_for(c) and term_for(c).phase=='open' then rows[#rows+1]=c end
    end
    return rows
end

function claim(state,quoted,carrier,opts)
    local c=(state.supply_contracts or {})[quoted.contract_id]
    if not c or c.period~=quoted.term_id or not term_for(c) or term_for(c).id~=quoted.lot_id or carrier~=quoted.carrier then return nil,'changed-offer' end
    local terms={}
    for _,field in ipairs{'issuer','receiver','purchase_mint','issuer_coin_unit','receiver_coin_unit',
            'issuer_personality','receiver_personality'} do terms[field]=quoted[field] end
    terms.now,terms.allowed=opts.now or state.clock,opts.allowed
    if quoted.procurement then
        terms.stock_list=opts.stock_list and ledger.confirmed_stock(quoted,free_shop_list(state,c,opts.stock_list))
        terms.checked_stock=terms.stock_list
        if not terms.stock_list then return nil,'shop-stock-unavailable' end
    end
    local fresh,reason=quote(state,c,carrier,terms)
    if not fresh or not ledger.equal_terms(quoted,fresh) then return nil,reason or 'changed-offer' end
    local now,term=terms.now,term_for(c)
    local a,b=towns(state,c)
    fresh.owner,fresh.phase,fresh.signed,fresh.id=carrier,'hauling',now,state.next_id
    local pay=fresh.source_fee+(fresh.purchase_budget or 0)
    if opts.transfer and not opts.transfer(pay,fresh) then return nil,'payment-failed' end
    ledger.number(state)
    if not fresh.procurement then
        term.stock,term.levels=0,nil
        ledger.note_trade(a,c.good,term.count,now)
    end
    unlock_source(a,term)
    ledger.adjust_funds(a,-pay)
    b.contract_reserved=math.max(0,(b.contract_reserved or 0)-(term.fee_hold or 0))
    term.fee_hold=0
    b.freight_reserved=(b.freight_reserved or 0)+fresh.reserve_fee
    state.jobs[tostring(fresh.id)]=fresh
    local who=tostring(carrier)
    state.active_jobs[who]=state.active_jobs[who] or {}
    state.active_jobs[who][tostring(a.site)]=fresh.id
    term.job_id,term.phase,term.period=fresh.id,'claimed',c.period
    c.portions=c.portions or {}
    c.portions[tostring(fresh.id)]=term
    c.terms[tostring(c.period)]=nil
    prepare(state,c,now,{freight_stops=function()
        return {issuer=c.issuer,receiver=c.receiver,dock=term.dock}
    end})
    event(state,c,'freight_claimed',c.source,now,{recipient=c.issuer,carrier=carrier,job_id=fresh.id})
    return fresh
end

function resume(state,now,paused_duration)
    if not paused_duration or paused_duration<=0 then return end
    for _,c in pairs(state.supply_contracts or {}) do
        if not c.lr_owned and c.phase=='confirmed' and c.due<=now and c.due>=now-paused_duration then
            c.overdue_since,c.paused_overdue=c.due,true
        end
    end
    for _,letter in ipairs(state.letters or {}) do
        if letter.contract_id and letter.phase=='travelling' then
            letter.at=math.max(now,letter.at+paused_duration)
        end
    end
end
