-- Receipts for original items. The broker's physical stack backs all outstanding
-- claims, including goods carried on a company's books while a site is unloaded.
--@ module=true
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local demand=reqscript('internal/resident-contracts/trade_demand')

function undelivered(sale)
    local count=sale.count-(sale.lost or 0)
    for _,claim in ipairs(sale.claims) do if claim.delivered then count=count-claim.count end end
    return count
end

function open_deliveries(data)
    if not data.open_deliveries then
        data.open_deliveries={}
        for id,sale in pairs(data.sales or {}) do
            if undelivered(sale)>0 then data.open_deliveries[id]=true end
        end
    end
    return data.open_deliveries
end

function issue(data,entry,count,buyer,payment,now)
    assert(count>=1 and count%1==0 and count<=entry.count and payment.value==count*entry.price)
    data.sales=data.sales or {}
    data.next_sale=(data.next_sale or 0)+1
    local sale={id=data.next_sale,original=entry.id,site=entry.site,broker=entry.broker,owner=entry.owner,
        listing=entry.listing,good=entry.good,quality=entry.quality,count=count,price=entry.price,buyer=buyer,
        payment=payment,at=now,claims={}}
    if payment.kind~='native' then open_deliveries(data)[tostring(sale.id)]=true end
    data.sales[tostring(sale.id)]=sale
    entry.count=entry.count-count
    return sale
end

local function open_contract(state,source,dest,good,eta)
    local best,needed
    for _,c in pairs(state.supply_contracts or {}) do
        if c.source==source and c.dest==dest and c.good==good and c.phase=='confirmed' and not c.lr_owned
                and c.due>=eta and c.buyer and c.receiver then
            local free=reqscript('internal/resident-contracts/trade_contracts').uncovered(c)
            if free>0 and (not best or c.due<best.due or c.due==best.due and tostring(c.id)<tostring(best.id)) then
                best,needed=c,free
            end
        end
    end
    return best,needed
end

local function market_need(state,town,entry,now,eta,arriving)
    local purpose=demand.group(entry.good)
    local ordinary=purpose and demand.forecast(state,town,purpose,entry.good,now,eta+ledger.WEEK).shortage or 0
    local projects=0
    for _,p in pairs(town.projects or {}) do
        if (p.until_tick or 0)>=eta and (p.good==entry.good or p.goods and p.goods[entry.good]) then
            projects=projects+demand.forecast(state,town,p.purpose,entry.good,now,eta,p).shortage
        end
    end
    -- These original items never enter the fungible stock table. Include
    -- outstanding arrivals and recent actual purchases when sizing another bid.
    local covered=0
    for _,s in pairs(state.shipments) do
        if s.consignment_id and s~=arriving and s.dest==town.site and s.phase=='outbound' and s.at<=eta+ledger.WEEK then
            local purchase=state.consignments.sales[tostring(s.consignment_id)]
            if purchase and purchase.good==entry.good then covered=covered+math.floor(s.consignment_count*s.retention+1e-9) end
        end
    end
    for _,sale in pairs(state.consignments.sales or {}) do
        local r=sale.resale
        if r and r.site==town.site and r.at<=now and r.at>=now-ledger.WEEK and sale.good==entry.good then covered=covered+r.count end
    end
    return math.max(0,math.max(projects,ordinary)-covered)
end

local function ordered(data)
    local ids={}
    for id,row in pairs(data.wares) do if row.count>0 then ids[#ids+1]=id end end
    table.sort(ids,function(a,b) return tonumber(a)<tonumber(b) end)
    return ids
end

local function house(state,town)
    local bridge=state.bridge or {}
    if bridge.owner=='adventure' and not bridge.first_start then
        return town.lr_reserve~=nil or town.lr_treasury~=nil
    end
    return town.market or town.carrier~=nil or town.carriers and #town.carriers>0
end

local function spendable(t,contract)
    return contract and t.lr_treasury~=nil and math.max(0,t.lr_treasury-(t.contract_treasury_reserved or 0)) or ledger.balance(t)
end

-- Quote without reserving stock or capital. The originating house covers the
-- round trip even if the destination cannot buy a single item on arrival.
function quote(state,from,to,route,carrier,now,options)
    local data=state.consignments
    if not data or not data.wares or not house(state,from) or route.closed or not to.issuer or route.capacity<1 then return end
    local proof=from.portage
    local loads=proof and proof.at<=now and now-proof.at<=ledger.WEEK and proof.carriers[tostring(carrier)]
    if not loads or loads.kg<=0 then return end
    local cost=2*(route.cost or 0)
    local eta=now+route.ticks
    local best
    for _,id in ipairs(ordered(data)) do
        local entry=data.wares[id]
        if entry.site==from.site and entry.owner~=carrier and entry.mint
                and (not entry.listed or entry.listed<=now) and options.consignment_allowed(entry,to.site,carrier)
                and options.consignment_allowed(entry,from.site,carrier) then
            local c,needed=open_contract(state,from.site,to.site,entry.good,eta)
            local sample=to.market_sample
            local observed=sample and sample.at<=now and now-sample.at<=ledger.WEEK and sample.goods[entry.good]
            local expected=c and c.unit_price or observed and observed.price
            if expected and expected>0 and (c or house(state,to)) then
                needed=needed or market_need(state,to,entry,now,eta)
                local count=math.floor(math.min(entry.count,route.capacity,loads.kg/math.max(entry.kg or math.huge,0.001),needed,
                    (ledger.balance(from)-cost)/entry.price,spendable(to,c)/expected))
                if count>0 then
                    local keep=options.consignment_yield(entry.good,route.ticks)
                    local profit=math.floor(count*keep+1e-9)*expected-count*entry.price-cost
                    if (c or profit>0) and math.floor(count*keep+1e-9)>0 and options.consignment_change(entry.mint,count*entry.price)
                            and (not best or c and not best.contract or (c~=nil)==(best.contract~=nil) and profit>best.profit) then
                        best={entry=entry,count=count,cost=cost,expected=expected,profit=profit,
                            contract=c,carrier=carrier,retention=keep,capacity_kg=loads.kg,animals=loads.animals}
                    end
                end
            end
        end
    end
    return best
end

function dispatch(state,from,to,route,carrier,now,options)
    local plan=quote(state,from,to,route,carrier,now,options)
    if not plan then return end
    local entry=plan.entry
    local paid=plan.count*entry.price
    local before=ledger.balance(from)
    if not ledger.adjust_funds(from,-paid-plan.cost) then return end
    local sale=issue(state.consignments,entry,plan.count,carrier,{kind='house',site=from.site,
        mint=entry.mint,value=paid,available_before=before,road_cost=plan.cost},now)
    local c=plan.contract
    if c then
        c.consignment_due=(c.consignment_due or 0)+plan.count
        sale.contract,sale.period=c.id,c.period
    end
    local s={id=ledger.number(state),source=from.site,dest=to.site,phase='outbound',kind='caravan',
        at=now+route.ticks,left=now,ticks=route.ticks,distance=route.distance,
        members={carrier},goods={},cargo={},cash=0,consignment_id=sale.id,consignment_count=plan.count,
        expected_price=plan.expected,retention=plan.retention,road_cost=plan.cost,capacity_kg=plan.capacity_kg,pack_animals=plan.animals}
    sale.shipment=s.id
    from.households=(from.households or 0)+plan.cost
    state.shipments[tostring(s.id)]=s
    ledger.note_trade(from,entry.good,plan.count,now)
    if options.consignment_load then options.consignment_load(state,s) end
    return s
end

-- Distinct final owners may claim parts of one original. Settlement never
-- credits fungible stock as well as promising the same piece to a receiver.
function arrive(state,s,now,options,passage)
    local data=state.consignments
    local sale=data.sales[tostring(s.consignment_id)]
    if sale.arrived then return end
    local t=state.towns[tostring(s.dest)]
    local entry=sale.transport or data.wares[tostring(sale.original)]
    local c=sale.contract and (state.supply_contracts or {})[tostring(sale.contract)]
    local current=c and c.period==sale.period
    if current then c.consignment_due=math.max(0,(c.consignment_due or 0)-sale.count) end
    local contract=current and c.phase=='confirmed' and c.due>=now and c
    local cargo,rotten=sale.count,false
    if sale.transport and options.consignment_onboard then cargo,rotten=options.consignment_onboard(sale) end
    local left=rotten and 0 or math.min(cargo,math.floor(sale.count*s.retention+1e-9))
    sale.lost=sale.count-cargo
    if sale.transport then
        sale.transport.held=cargo
        if cargo==0 and data.in_transit then data.in_transit[tostring(sale.transport.id)]=nil end
    end
    local sold,price=0,0
    local receiver=contract and contract.receiver or t and house(state,t) and (t.carrier or t.issuer)
    if passage and t and entry and receiver and options.consignment_allowed(entry,t.site,receiver) then
        price=contract and contract.unit_price or ledger.price(t,sale.good,sale.quality,entry.base)
        local wanted=contract and reqscript('internal/resident-contracts/trade_contracts').uncovered(contract)
            or market_need(state,t,entry,now,now,s)
        local budget=spendable(t,contract)
        sold=math.max(0,math.floor(math.min(left,wanted,budget/price)))
        if sold>0 then
            local paid=sold*price
            if contract and t.lr_treasury~=nil then t.lr_treasury=t.lr_treasury-paid else ledger.adjust_funds(t,-paid) end
            s.cash=s.cash+paid
            sale.claims[#sale.claims+1]={owner=receiver,count=sold,site=t.site}
            sale.resale={paid=paid,count=sold,unit_price=price,buyer=contract and contract.buyer or receiver,
                receiver=receiver,site=t.site,at=now,available_before=budget,account=contract and 'contract' or 'house'}
            ledger.note_trade(t,sale.good,-sold,now)
            ledger.record_commerce(state,s.source,s.dest,paid)
            if contract then
                reqscript('internal/resident-contracts/trade_contracts').receive_consignment(state,contract,sale,now)
            end
        end
    end
    sale.arrived=now
    sale.unsold=left-sold
    sale.spoiled=cargo-left
    s.consignment_count=sale.unsold
end

function home(state,s,now)
    local sale=state.consignments.sales[tostring(s.consignment_id)]
    if sale.returned then return end
    if (sale.unsold or 0)>0 then
        sale.claims[#sale.claims+1]={owner=sale.buyer,count=sale.unsold,site=s.source}
    end
    if (sale.spoiled or 0)>0 then
        sale.claims[#sale.claims+1]={owner=sale.buyer,count=sale.spoiled,site=s.source,spoiled=true}
    end
    sale.returned=now
end
