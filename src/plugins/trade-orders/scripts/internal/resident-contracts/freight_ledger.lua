--@ module=true
-- Freight commitments, town balances and receipts. World ticks and trade value
-- are independent of when a stack is represented by physical items.
local grades=reqscript('internal/resident-contracts/living_realms_quality')
DAY = 1200
WEEK = 7*DAY
local YEAR = 336*DAY

local function clamp(n, low, high)
    return math.max(low, math.min(high, n))
end

local function valid_id(id)
    return math.type(id)=='integer' and id>=0
end

local function finite(n)
    return type(n)=='number' and n==n and n<math.huge and n>-math.huge
end

local function copy(value)
    if type(value)~='table' then return value end
    local out={}
    for key,item in pairs(value) do out[key]=copy(item) end
    return out
end

function new(now)
    return {
        version=1, clock=now, next_day=now+DAY, next_id=1, towns={}, routes={},
        jobs={}, active_jobs={}, shipments={}, letters={}, bridge={}, next_dispatch={}, carrier_funds={},
    }
end

-- Older builds could open an empty ledger before DF restored the year at
-- the mode picker. Require both the year-zero clock and a settlement that
-- was already initialized from the actual calendar before correcting it.
function repair_start_clock(state, now)
    if state.clock>=YEAR or now-state.clock<2*YEAR or state.bridge.owner then return end
    local mixed_calendar=false
    for _,town in pairs(state.towns) do
        if town.last and math.abs(now-town.last)<YEAR then
            mixed_calendar=true
            break
        end
    end
    if not mixed_calendar then
        if next(state.towns) or next(state.jobs) or next(state.shipments) or #state.letters>0 then return end
        state.clock,state.next_day=now,now+DAY
        return true
    end
    local offset=now-state.clock
    local function shift(value)
        if type(value)=='number' and value<2*YEAR then return value+offset end
        return value
    end
    state.clock,state.next_day=now,shift(state.next_day)
    for id,tick in pairs(state.next_dispatch) do state.next_dispatch[id]=shift(tick) end
    for _,town in pairs(state.towns) do town.last=shift(town.last) end
    for _,trip in pairs(state.shipments) do
        trip.left,trip.at,trip.arrival=shift(trip.left),shift(trip.at),shift(trip.arrival)
        trip.blocked_at,trip.travel_due,trip.home_arrival=shift(trip.blocked_at),shift(trip.travel_due),shift(trip.home_arrival)
        trip.last_market=shift(trip.last_market)
    end
    for _,order in pairs(state.jobs) do
        order.signed,order.reported,order.inspected=shift(order.signed),shift(order.reported),shift(order.inspected)
        local evidence=order.evidence
        if evidence then
            evidence.tick,evidence.arrived,evidence.arrival=shift(evidence.tick),shift(evidence.arrived),shift(evidence.arrival)
        end
    end
    for _,letter in ipairs(state.letters) do
        letter.at,letter.delivered=shift(letter.at),shift(letter.delivered)
    end
    return true
end

function number(state)
    local id=state.next_id
    state.next_id=id+1
    return id
end

function town(state, profile, now)
    local id=tostring(profile.site)
    if state.towns[id] then return state.towns[id] end
    local people=profile.people or 0
    local demand=clamp(2+math.floor(math.sqrt(people)),2,120)
    local t={
        site=profile.site, x=profile.x, y=profile.y, holder=profile.holder, civ=profile.civ,
        market=profile.market==true, people=people, demand=demand, stock=copy(profile.stock or {}),
        supply=copy(profile.supply or {}), goods=copy(profile.goods or {}),
        industries=copy(profile.industries), projects=copy(profile.projects),carriers=copy(profile.carriers),
        profile_season=now//100800,
        stock_levels=state.bridge and state.bridge.stock_quality and {} or nil,
        lr_sales=state.bridge and state.bridge.sales_enabled and {at=now,lines={}} or nil,
        cash=profile.cash or (profile.market and demand*28 or demand*12), households=demand*30,
        coin_unit=profile.coin_unit or 1, reserved=0, freight_reserved=0,
        issuer=profile.issuer, carrier=profile.carrier, personality=copy(profile.personality),
        escorts=copy(profile.escorts or {}),
        credit={}, relations={}, seen={}, receipts=0, shelf={}, shelf_totals={}, shelf_value=0,
        last=now-(profile.site%7)*DAY,
    }
    state.towns[id]=t
    return t
end

function quantity(t, good)
    return t.stock[good] or 0
end

function available_stock(t, good)
    return quantity(t,good)+(t.shelf_totals and t.shelf_totals[good] or 0)
end

function set_shelf(t,id,good,count,base,public)
    if not valid_id(id) or not finite(count) or count<0 or
            count>0 and (type(good)~='string' or not finite(base) or base<0) then
        return nil,'invalid-shelf-item'
    end
    local key=tostring(id)
    local previous=t.shelf and t.shelf[key]
    if count==0 and not previous then return true,false end
    if public==nil and previous then public=previous.public end
    if previous and previous.good==good and previous.count==count and previous.base==base and previous.public==public then
        return true,false
    end
    t.shelf,t.shelf_totals=t.shelf or {},t.shelf_totals or {}
    t.shelf_value=t.shelf_value or 0
    if previous then
        local amount=(t.shelf_totals[previous.good] or 0)-previous.count
        t.shelf_totals[previous.good]=amount>0 and amount or nil
        t.shelf_value=t.shelf_value-previous.base*previous.count
    end
    if count>0 then
        t.shelf[key]={good=good,count=count,base=base,public=public}
        t.shelf_totals[good]=(t.shelf_totals[good] or 0)+count
        t.shelf_value=t.shelf_value+base*count
    else
        t.shelf[key]=nil
    end
    return true,true
end

function balance(t)
    return math.max(0,t.cash-(t.reserved or 0)-(t.freight_reserved or 0)-(t.contract_reserved or 0))
end

function adjust_stock(t, good, delta, facts)
    if type(good)~='string' or not finite(delta) then return nil,'invalid-stock' end
    local before=quantity(t,good)
    local amount=before+delta
    if amount < -1e-9 or not finite(amount) then return nil,'insufficient-stock' end
    local taken
    local given=facts and facts.levels
    if t.stock_levels or given then
        local levels=t.stock_levels or {}
        if delta>0 and not given and facts then given=grades.for_grade(facts.quality,delta) end
        local reason
        taken,reason=grades.adjust(levels,good,before,delta,given)
        if reason then return nil,reason end
        t.stock_levels=levels
    end
    t.stock[good]=math.max(0,amount)
    if facts and not t.goods[good] then t.goods[good]={base=facts.base} end
    local info=t.goods[good]
    if t.stock_levels and info then
        info.quality=grades.mean(t.stock_levels[good],amount)
    elseif facts and facts.quality and delta>0 and amount>0 then
        info.quality=((info.quality or 0)*before+facts.quality*delta)/amount
    end
    return t.stock[good],nil,taken
end

function adjust_funds(t, delta)
    if not finite(delta) or not finite(t.cash+delta) then return nil,'invalid-funds' end
    if delta<0 and balance(t)+delta < -1e-9 then return nil,'insufficient-funds' end
    t.cash=t.cash+delta
    return t.cash
end

-- Raw plant bodies, fruits and powders can be brewing, textile, dye or
-- milling inputs. Only an edible material contributes to the food reserve.
function edible_plant(good)
    local kind,mt,mi=good:match('^([^:]+):%-?%d+:(%-?%d+):(%-?%d+)$')
    if kind~='PLANT' and kind~='PLANT_GROWTH' and kind~='POWDER_MISC' and kind~='SEEDS' then return end
    if not dfhack or not dfhack.matinfo then return kind~='POWDER_MISC' end
    local raw=dfhack.matinfo.decode(tonumber(mt),tonumber(mi))
    local flags=raw and raw.material.flags
    return flags and (flags.EDIBLE_RAW or flags.EDIBLE_COOKED) or false
end

local function category(good)
    local kind=good:match('^[^:]+')
    if edible_plant(good) or kind=='FISH' or kind=='MEAT' or kind=='DRINK'
        or kind=='FOOD' or kind=='CHEESE' or kind=='EGG' then return 'food' end
    if kind=='WEAPON' or kind=='ARMOR' or kind=='AMMO' or kind=='SHIELD' or kind=='HELM'
        or kind=='PANTS' or kind=='SHOES' or kind=='GLOVES' then return 'equipment' end
    if kind=='WOOD' or kind=='BAR' or kind=='BOULDER' or kind=='CLOTH' or kind=='SKIN_TANNED'
        or kind=='BLOCKS' or kind=='THREAD' then return 'materials' end
    if kind=='TOOL' or kind=='ANVIL' then return 'tools' end
    return 'goods'
end

function strength(t)
    local shelf_value=t.shelf_value or 0
    local levels={food=0,equipment=0,materials=0,tools=0,goods=0,cash=math.max(0,t.cash-(t.reserved or 0)),
        shelf_value=shelf_value,stock_value=shelf_value}
    for good,count in pairs(t.stock) do
        local kind=category(good)
        local info=t.goods[good]
        levels[kind]=levels[kind]+count
        levels.stock_value=levels.stock_value+count*(info and info.base or 1)
    end
    for good,count in pairs(t.shelf_totals or {}) do
        local kind=category(good)
        levels[kind]=levels[kind]+count
    end
    levels.food_short=levels.food<t.demand
    levels.work_capacity=math.floor(math.min(levels.materials,levels.tools*8+t.demand/4))
    levels.military=math.min(t.people,math.floor(levels.equipment))
    levels.welfare=math.min(1,levels.food/t.demand)
    levels.economy=balance(t)+levels.work_capacity
    levels.renown=t.receipts
    return levels
end

local function base_value(t, good, fallback)
    local info=t.goods[good]
    return info and info.base or fallback or 1
end

-- Resolve after loading the ledger: the bridge itself uses this module.
local sales,bridge
local function sales_for(good,living_key)
    sales=sales or reqscript('internal/resident-contracts/living_realms_sales')
    bridge=bridge or reqscript('internal/resident-contracts/living_realms_bridge')
    return living_key and good or bridge.to_living(good)
end

function note_trade(t,good,outgoing,tick,living_key)
    if not t.lr_sales then return end
    local key=sales_for(good,living_key)
    sales.note(t.lr_sales,key,outgoing,tick)
end

function price(t, good, quality, base)
    local target=category(good)=='food' and t.demand or math.max(2,t.demand*0.45)
    if t.lr_sales and next(t.lr_sales.lines) then
        local key=sales_for(good)
        target=target+sales.demand(t.lr_sales,key,t.lr_sales_day)
    end
    return math.max(1,math.floor(base_value(t,good,base)*(1+(quality or 0)*0.25)*
        clamp(2*target/(target+available_stock(t,good)),0.5,2)+0.5))
end

function produce(t, now, consume_public)
    if t.lr_sales then t.lr_sales_day=now end
    local weeks=(now-t.last)//WEEK
    if weeks<=0 then return false end
    local standing=strength(t)
    local capacity=0.35+0.65*standing.welfare
    local industry=0.5+0.5*clamp(standing.work_capacity/t.demand,0,1)
    local working=0
    for key,rate in pairs(t.supply) do
        local output=category(key)=='food' and capacity or capacity*industry
        local increase=math.min(weeks*rate*output,math.max(0,t.demand*6-quantity(t,key)))
        adjust_stock(t,key,increase)
        working=working+increase
    end
    local food=0
    if t.industries then
        food=reqscript('internal/resident-contracts/trade_demand').consume(t,weeks,consume_public,now)
    else
        for key,count in pairs(t.stock) do
            local kind=category(key)
            local use=kind=='food' and t.demand/10 or math.min(2,t.demand/30)
            local used=math.min(weeks*use,count)
            adjust_stock(t,key,-used)
            if kind=='food' then food=food+used end
        end
    end
    local households=t.households or 0
    local wages=math.min(balance(t)*0.04,working*0.25)
    local sales=math.max(0,math.min(households+wages,food*0.5))
    t.households=households+wages-sales
    t.cash=t.cash-wages+sales
    t.last=t.last+weeks*WEEK
    return true
end

local function route_key(a, b)
    return tostring(math.min(a,b))..'/'..tostring(math.max(a,b))
end

-- A road survives changes in traffic and ownership. Keep the evidence of
-- actual payment separately so rediscovering a road cannot erase it.
function record_commerce(state,a,b,value)
    if not valid_id(a) or not valid_id(b) or a==b or not finite(value) or value<=0 then return end
    state.trade_volume=state.trade_volume or {}
    local key=route_key(a,b)
    state.trade_volume[key]=(state.trade_volume[key] or 0)+value
end

function route(state, a, b, facts)
    if not valid_id(a) or not valid_id(b) or a==b then return end
    local key=route_key(a,b)
    if facts and finite(facts.ticks) and facts.ticks>0 then
        local first,second=math.min(a,b),math.max(a,b)
        state.routes[key]=copy(facts)
        state.routes[key].a,state.routes[key].b=first,second
    end
    return state.routes[key]
end

function routes(state, site)
    local found={}
    for _,r in pairs(state.routes) do
        local other=r.a==site and r.b or r.b==site and r.a
        if other then
            local link=copy(r)
            link.site=other
            found[#found+1]=link
        end
    end
    table.sort(found,function(a,b)
        if a.ticks~=b.ticks then return a.ticks<b.ticks end
        return a.site<b.site
    end)
    return found
end

function reputation(t, actor)
    return t.credit[tostring(actor)] or 0
end

local function fee_base(rows,ticks)
    local units,worth=0,0
    for _,row in ipairs(rows) do
        units=units+row.count
        worth=worth+row.count*(row.base or 1)*(1+(row.quality or 0)*0.25)
    end
    return 3+math.max(1,ticks/DAY)*1.7+units*0.55+worth*0.16
end

function freight_fee(t, actor, rows, ticks, personality, coin_unit)
    local trust=reputation(t,actor)
    local standing=strength(t)
    local traits=personality or t.personality or {}
    local known=1+trust/250
    local character=1+(clamp(traits.generosity or 50,0,100)-clamp(traits.greed or 50,0,100))/250
    local prosperity=0.75+clamp((standing.cash/math.max(1,t.demand*25)+
        standing.food/math.max(1,t.demand))/6,0,0.65)
    local quantum=coin_unit or t.coin_unit or 1
    local fee=fee_base(rows,ticks)*known*character*prosperity
    return math.max(1,math.floor(fee/quantum+0.5))*quantum
end

function fee_ceiling(t,rows,ticks,coin_unit)
    local quantum=coin_unit or t.coin_unit or 1
    return math.max(1,math.ceil(fee_base(rows,ticks)*(1.4^3)/quantum))*quantum
end

local function warehouse_list(a,b,limit,opts)
    local candidates={}
    for good,count in pairs(a.stock) do
        if count<1 or opts.allowed and not opts.allowed(good) then goto next_good end
        local base=base_value(a,good)
        local info=a.goods[good]
        local spare=math.max(0,math.floor(count-a.demand*0.25))
        local need=math.max(0,math.ceil(b.demand-available_stock(b,good)))
        local matched
        local function consider(grade,available)
            local units=math.min(spare,need,available)
            if units<=0 then return end
            local gain=(price(b,good,grade,base)-price(a,good,grade,base))*math.min(units,limit)
            if gain>0 and (not matched or gain>matched.gain) then
                matched={good=good,count=units,quality=grade,base=base,gain=gain}
            end
        end
        if a.stock_levels then
            for grade=5,0,-1 do
                consider(grade,math.floor(grades.units(a.stock_levels[good],count,grade)))
            end
        else
            consider(info and math.floor((info.quality or 0)+0.5) or 0,count)
        end
        if matched then candidates[#candidates+1]=matched end
        ::next_good::
    end
    table.sort(candidates,function(left,right)
        if left.gain~=right.gain then return left.gain>right.gain end
        return left.good<right.good
    end)
    local rows={}
    for _,entry in ipairs(candidates) do
        local count=math.min(limit,entry.count)
        rows[#rows+1]={good=entry.good,count=count,quality=entry.quality,base=entry.base}
        limit=limit-count
        if limit<=0 or #rows>=3 then break end
    end
    return rows
end

-- Quotes use actual saleable stock at named shops. A source with several
-- suppliers can divide the load between them without promising the same unit twice.
local function shop_key(shop)
    if valid_id(shop.building) then return 'site/'..shop.building end
    if valid_id(shop.counter) then return 'counter/'..shop.counter end
end

function shopping_list(source,destination,limit,opts)
    local choices={}
    for _,item in ipairs(opts.stock_list) do
        local shop=item.shop
        if shop and shop.site==source.site and shop_key(shop) and valid_id(shop.holder)
                and type(item.good)=='string' and math.type(item.count)=='integer' and item.count>0
                and math.type(item.quality)=='integer' and item.quality>=0 and item.quality<=5
                and finite(item.base) and item.base>0 and finite(item.unit_price) and item.unit_price>0
                and item.unit_price<=(opts.purchasing_power or balance(source))
                and (not opts.allowed or opts.allowed(item.good)) then
            local need=opts.requested and (opts.requested[item.good] or 0) or math.ceil(destination.demand-available_stock(destination,item.good))
            if need>0 then
                local quantum=opts.issuer_coin_unit or source.coin_unit or 1
                choices[#choices+1]={good=item.good,quality=item.quality,shop=shop,base=item.base,
                    count=math.min(need,item.count),need=need,unit_price=math.ceil(item.unit_price/quantum)*quantum}
            end
        end
    end
    table.sort(choices,function(a,b)
        if a.need~=b.need then return a.need>b.need end
        if a.unit_price~=b.unit_price then return a.unit_price<b.unit_price end
        if a.good~=b.good then return a.good<b.good end
        if a.quality~=b.quality then return a.quality>b.quality end
        local left,right=shop_key(a.shop),shop_key(b.shop)
        if left~=right then return left<right end
        if a.shop.holder~=b.shop.holder then return a.shop.holder<b.shop.holder end
        return a.base<b.base
    end)
    local rows,shops,chosen,needed={}, {},{},{}
    for pass=1,2 do
        for _,lot in ipairs(choices) do
            if limit<=0 or #rows>=3 then break end
            local need=needed[lot.good] or lot.need
            local id=shop_key(lot.shop)
            if need>0 and not chosen[lot] and (pass==2 or not shops[id]) then
                chosen[lot],shops[id]=true,true
                needed[lot.good]=need-1
                rows[#rows+1]={good=lot.good,quality=lot.quality,base=lot.base,unit_price=lot.unit_price,
                    shop=copy(lot.shop),available=lot.count,count=1}
                limit=limit-1
            end
        end
    end
    while limit>0 do
        local issued=0
        for _,row in ipairs(rows) do
            if limit>0 and needed[row.good]>0 and row.count<row.available then
                row.count,limit,issued=row.count+1,limit-1,issued+1
                needed[row.good]=needed[row.good]-1
            end
        end
        if issued==0 then break end
    end
    for _,row in ipairs(rows) do row.available=nil end
    return rows
end

function shopping_cost(rows)
    local total=0
    for _,row in ipairs(rows) do total=total+row.count*row.unit_price end
    return total
end

function offer(state, source_id, dest_id, carrier, opts)
    opts=opts or {}
    local a,b=state.towns[tostring(source_id)],state.towns[tostring(dest_id)]
    local link=route(state,source_id,dest_id)
    if not a or not b or not link then return nil,'no-route' end
    if not valid_id(carrier) then return nil,'invalid-carrier' end
    local signed=state.active_jobs[tostring(carrier)]
    if signed and signed[tostring(source_id)] then return nil,'already-hauling' end
    if a.awaiting_count and (a.awaiting_count[tostring(carrier)] or 0)>0 then return nil,'awaiting-local-count' end
    if a.loss_notices and a.loss_notices[tostring(carrier)] then return nil,'loss-notice-in-transit' end
    local source_trust=reputation(a,carrier)
    if source_trust<=-60 then return nil,'freight-refused' end
    local issuer,receiver=opts.issuer or a.issuer,opts.receiver or b.issuer
    if not valid_id(issuer) or not valid_id(receiver) then return nil,'no-trade-officer' end
    local limit=clamp(10+source_trust//10+a.demand//8,3,32)
    local shopping=opts.stock_list~=nil
    local rows=shopping and shopping_list(a,b,limit,opts) or warehouse_list(a,b,limit,opts)
    if #rows==0 then return nil,'no-cargo' end
    local outgoing,incoming,hold,budget
    while #rows>0 do
        outgoing=freight_fee(a,carrier,rows,link.ticks,opts.issuer_personality,opts.issuer_coin_unit)
        hold=fee_ceiling(b,rows,link.ticks,opts.receiver_coin_unit)
        budget=shopping and shopping_cost(rows) or 0
        if outgoing+budget<=balance(a) and hold<=balance(b) then break end
        local row=rows[#rows]
        row.count=row.count-1
        if row.count==0 then rows[#rows]=nil end
    end
    if #rows==0 then return nil,'insufficient-funds' end
    incoming=freight_fee(b,carrier,rows,link.ticks,opts.receiver_personality,opts.receiver_coin_unit)
    return {source=source_id,dest=dest_id,issuer=issuer,receiver=receiver,carrier=carrier,
        dock=copy(opts.dock),procurement=shopping or nil,purchase_budget=shopping and budget or nil,
        purchase_mint=shopping and opts.purchase_mint or nil,
        rows=rows,ticks=link.ticks,source_fee=outgoing,dest_fee=incoming,reserve_fee=hold,
        issuer_coin_unit=opts.issuer_coin_unit or a.coin_unit,receiver_coin_unit=opts.receiver_coin_unit or b.coin_unit,
        issuer_personality=copy(opts.issuer_personality),receiver_personality=copy(opts.receiver_personality)}
end

function job(state,id)
    return state.jobs[tostring(id)]
end

function jobs(state,carrier)
    local ids={}
    for _,id in pairs(state.active_jobs[tostring(carrier)] or {}) do ids[#ids+1]=id end
    table.sort(ids)
    local result={}
    for _,id in ipairs(ids) do result[#result+1]=job(state,id) end
    return result
end

function active(state,carrier,source)
    local list=state.active_jobs[tostring(carrier)]
    if source then return list and job(state,list[tostring(source)]) end
    return jobs(state,carrier)[1]
end

function equal_terms(left,right)
    if left.source_fee~=right.source_fee or left.purchase_budget~=right.purchase_budget or #left.rows~=#right.rows then
        return false
    end
    for index,row in ipairs(left.rows) do
        local other=right.rows[index]
        if row.good~=other.good or row.count~=other.count or row.quality~=other.quality then return false end
        if left.procurement and (row.base~=other.base or row.unit_price~=other.unit_price or shop_key(row.shop)~=shop_key(other.shop)
                or row.shop.holder~=other.shop.holder) then return false end
    end
    return true
end

-- Additional merchandise arriving while the parties speak does not invalidate
-- the amounts already quoted. Only recheck the stores and lines on this bill.
function confirmed_stock(quoted,stock_list)
    local confirmed={}
    local quantum=quoted.issuer_coin_unit or 1
    for _,row in ipairs(quoted.rows) do
        local available=0
        for _,lot in ipairs(stock_list) do
            if lot.good==row.good and lot.quality==row.quality and lot.base==row.base and lot.shop
                    and lot.shop.site==quoted.source and shop_key(lot.shop)==shop_key(row.shop)
                    and lot.shop.holder==row.shop.holder and finite(lot.unit_price) and lot.unit_price>0
                    and math.ceil(lot.unit_price/quantum)*quantum==row.unit_price and valid_id(lot.count) then
                available=available+lot.count
            end
        end
        if available<row.count then return end
        confirmed[#confirmed+1]=row
    end
    return confirmed
end

function sign(state, quoted, carrier, opts)
    opts=opts or {}
    if type(quoted)~='table' or quoted.carrier~=carrier then return nil,'invalid-offer' end
    if quoted.contract_id then
        return reqscript('internal/resident-contracts/trade_contracts').claim(state,quoted,carrier,opts)
    end
    local terms=copy(quoted)
    terms.allowed=opts.allowed
    if quoted.procurement then
        if not opts.stock_list then return nil,'shop-stock-unavailable' end
        terms.stock_list=confirmed_stock(quoted,opts.stock_list)
        if not terms.stock_list then return nil,'changed-offer' end
    end
    local fresh,reason=offer(state,quoted.source,quoted.dest,carrier,terms)
    if not fresh then return nil,reason end
    if not equal_terms(quoted,fresh) then return nil,'changed-offer' end
    local a,b=state.towns[tostring(fresh.source)],state.towns[tostring(fresh.dest)]
    fresh.owner,fresh.phase,fresh.signed=carrier,'hauling',opts.now or state.clock
    fresh.id=state.next_id
    local payment=fresh.source_fee+(fresh.purchase_budget or 0)
    if opts.transfer and not opts.transfer(payment,fresh) then return nil,'payment-failed' end
    number(state)
    if not fresh.procurement then
        for _,row in ipairs(fresh.rows) do
            local levels=a.stock_levels and grades.for_grade(row.quality,row.count)
            adjust_stock(a,row.good,-row.count,levels and {levels=levels} or nil)
            note_trade(a,row.good,row.count,fresh.signed)
        end
    end
    adjust_funds(a,-payment)
    b.freight_reserved=(b.freight_reserved or 0)+fresh.reserve_fee
    state.jobs[tostring(fresh.id)]=fresh
    local key=tostring(carrier)
    state.active_jobs[key]=state.active_jobs[key] or {}
    state.active_jobs[key][tostring(fresh.source)]=fresh.id
    return fresh
end

function report(state, id, carrier, receiver, site, opts)
    opts=opts or {}
    local order=job(state,id)
    if not order or order.owner~=carrier or order.dest~=site then return nil,'wrong-destination' end
    if order.phase~='hauling' then return nil,'already-reported' end
    if not valid_id(receiver) or (receiver~=order.receiver and opts.authorized~=true) then
        return nil,'wrong-recipient'
    end
    local t=state.towns[tostring(site)]
    if not t then return nil,'wrong-destination' end
    local personality=opts.receiver_personality or order.receiver_personality
    local amount=freight_fee(t,carrier,order.rows,order.ticks,personality,opts.receiver_coin_unit or order.receiver_coin_unit)
    local reserved=order.reserve_fee or 0
    if balance(t)+reserved+1e-9<amount then return nil,'insufficient-funds' end
    if opts.transfer and not opts.transfer(amount,order) then return nil,'payment-failed' end
    t.freight_reserved=math.max(0,(t.freight_reserved or 0)-reserved)
    -- The claim earmarked this fee when signed. A government may since have
    -- spent its treasury on household-backed LR credit; honor its held fee.
    t.cash=t.cash-amount
    order.dest_fee=amount
    local who=tostring(carrier)
    t.awaiting_count=t.awaiting_count or {}
    t.awaiting_count[who]=(t.awaiting_count[who] or 0)+1
    local active=state.active_jobs[who]
    if active and active[tostring(order.source)]==id then
        active[tostring(order.source)]=nil
        if not next(active) then state.active_jobs[who]=nil end
    end
    order.phase,order.reporter,order.reported='reported',receiver,opts.now or state.clock
    order.receiver_personality=copy(opts.receiver_personality or order.receiver_personality)
    if opts.declared_loss then
        inspect(state,id,receiver,{}, {now=order.reported,evidence={
            kind='carrier-declared-loss',clerk=receiver,carrier=carrier,site=site,tick=order.reported}})
    end
    return order
end

local function remember(t, letter, change, other)
    local key=tostring(letter.id)
    if t.seen[key] then return false end
    t.seen[key]=true
    local actor=tostring(letter.actor)
    t.credit[actor]=clamp(reputation(t,letter.actor)+change,-100,100)
    if other then
        local id=tostring(other)
        t.relations[id]=clamp((t.relations[id] or 0)+change,-100,100)
    end
    return true
end

function inspect_rows(order, t, rows)
    if type(rows)~='table' then return end
    local remaining,total,wanted,wanted_value,actual={},0,0,0,0
    for _,row in ipairs(order.rows) do
        local by_grade=remaining[row.good] or {}
        remaining[row.good]=by_grade
        local grade=row.quality or 0
        by_grade[grade]=(by_grade[grade] or 0)+row.count
        wanted=wanted+row.count
        wanted_value=wanted_value+row.count*(row.base or 1)*(1+(row.quality or 0)*0.25)
    end
    for _,row in ipairs(rows) do
        if type(row)~='table' then return end
        local quality=row.quality or 0
        if type(row.good)~='string' or not finite(row.count) or row.count<=0 or
                not finite(quality) or quality<0 or quality>5 or
                row.value~=nil and (not finite(row.value) or row.value<0) then return end
        actual=actual+(row.value or base_value(t,row.good,row.base)*row.count*(1+quality*0.25))
        local by_grade=remaining[row.good]
        if by_grade then
            local available=row.count
            for grade=math.floor(quality),0,-1 do
                local matched=math.min(available,by_grade[grade] or 0)
                by_grade[grade]=(by_grade[grade] or 0)-matched
                total,available=total+matched,available-matched
            end
        end
    end
    return math.min(100,total*100/math.max(1,wanted)),math.min(100,actual*100/math.max(1,wanted_value))
end

function valid_evidence(order,receiver,evidence)
    if type(evidence)~='table' or evidence.site~=order.dest then return false end
    return (evidence.recipient or evidence.clerk or evidence.actor)==receiver
end

local function put_away(t,rows,opts)
    for _,row in ipairs(rows) do
        if not row.physical and not opts.physical_custody then
            local base=row.base or row.value and row.value/row.count/(1+(row.quality or 0)*0.25)
            adjust_stock(t,row.good,row.count,{base=base,quality=row.quality})
        end
    end
end

local function settle_inspection(state,order,t,receiver,rows,matched,worth,opts,evidence)
    local id=order.id
    local now=opts.now or state.clock
    local change=math.floor((matched+worth-115)/7)
    local who=tostring(order.owner)
    if t.awaiting_count and t.awaiting_count[who] then
        local remaining=t.awaiting_count[who]-1
        t.awaiting_count[who]=remaining>0 and remaining or nil
    end
    order.phase,order.inspector,order.inspected='settled',receiver,now
    order.matched,order.worth,order.received,order.evidence=matched,worth,copy(rows),copy(evidence)
    if matched==0 and worth==0 then
        t.loss_notices=t.loss_notices or {}
        local notices=t.loss_notices[who] or {}
        notices[tostring(id)]=true
        t.loss_notices[who]=notices
    end
    local active_ids=state.active_jobs[tostring(order.owner)]
    if active_ids and active_ids[tostring(order.source)]==id then
        active_ids[tostring(order.source)]=nil
        if not next(active_ids) then state.active_jobs[tostring(order.owner)]=nil end
    end
    local letter={id=id,actor=order.owner,source=order.source,dest=order.dest,to=order.source,
        change=change,matched=matched,worth=worth,at=now+order.ticks,issuer=order.issuer,
        inspector=receiver,courier=opts.courier or t.carrier,phase='travelling'}
    remember(t,letter,change,order.source)
    t.receipts=t.receipts+1
    state.letters[#state.letters+1]=letter
    if order.contract_id then
        reqscript('internal/resident-contracts/trade_contracts').receive(state,order,rows,receiver,now)
    end
    return order
end

local function inspectable(state,id,receiver,evidence,opts)
    local order=job(state,id)
    if not order or order.phase~='reported' then return nil,'not-awaiting-inspection' end
    if not valid_id(receiver) or (receiver~=order.reporter and opts.authorized~=true) then return nil,'wrong-recipient' end
    if not valid_evidence(order,receiver,evidence) then return nil,'no-witness' end
    return order
end

function same_receiving_place(a,b)
    if not a or not b or a.site~=b.site then return false end
    if a.point or b.point then
        local p,q=a.point,b.point
        return type(p)=='table' and type(q)=='table' and finite(p.x) and finite(p.y) and finite(p.z)
            and p.x==q.x and p.y==q.y and p.z==q.z
    end
    local p,q=a.building,b.building
    return type(p)=='table' and type(q)=='table' and valid_id(p.chunk) and valid_id(p.building)
        and p.chunk==q.chunk and p.building==q.building and p.realization==q.realization
end

local function cargo_once(state,rows)
    if type(rows)~='table' then return end
    local seen,unique={},{}
    local received=state.received_items or {}
    for _,row in ipairs(rows) do
        if type(row)~='table' then return end
        if row.id~=nil and (not valid_id(row.id) or not finite(row.count) or row.count%1~=0) then return end
        local id=row.id and tostring(row.id)
        if id and received[id] then return end
        local past=id and seen[id]
        if past then
            if past.good~=row.good or past.count~=row.count or past.quality~=row.quality
                    or past.value~=row.value or past.base~=row.base or past.physical~=row.physical then return end
        else
            if id then seen[id]=row end
            unique[#unique+1]=row
        end
    end
    return unique,seen
end

local function apportion(orders,t,rows)
    local scores,requests,supply={},{},{}
    for i,order in ipairs(orders) do
        local score={wanted=0,wanted_value=0,matched=0,matched_value=0,received={}}
        scores[i]=score
        for _,row in ipairs(order.rows) do
            local quality=row.quality or 0
            score.wanted=score.wanted+row.count
            score.wanted_value=score.wanted_value+row.count*(row.base or 1)*(1+quality*0.25)
            local requested=requests[row.good] or {}
            requests[row.good]=requested
            requested[#requested+1]={score=score,quality=quality,left=row.count}
        end
    end
    for _,row in ipairs(rows) do
        local grade=row.quality or 0
        local group=supply[row.good] or {}
        supply[row.good]=group
        local lot=group[grade] or {count=0,value=0}
        group[grade]=lot
        lot.count=lot.count+row.count
        lot.value=lot.value+(row.value or base_value(t,row.good,row.base)*row.count*(1+grade*0.25))
    end
    local goods,surplus={},0
    for good in pairs(supply) do goods[#goods+1]=good end
    table.sort(goods)
    for _,good in ipairs(goods) do
        local group=supply[good]
        local grades={}
        for grade in pairs(group) do grades[#grades+1]=grade end
        table.sort(grades)
        -- Lower-quality receipts can fill fewer requirements. Allocate them
        -- first, then share each grade among eligible outstanding quantities.
        for _,grade in ipairs(grades) do
            local lot=group[grade]
            local needs,total={},0
            for _,r in ipairs(requests[good] or {}) do
                if r.left>0 and r.quality<=grade then needs[#needs+1]=r;total=total+r.left end
            end
            local used=math.min(lot.count,total)
            surplus=surplus+lot.value*(lot.count-used)/lot.count
            for _,r in ipairs(needs) do
                local count=r.left*used/total
                local value=lot.value*count/lot.count
                local score=r.score
                r.left=r.left-count
                score.matched=score.matched+count
                score.matched_value=score.matched_value+value
                score.received[#score.received+1]={good=good,quality=grade,count=count,value=value}
            end
        end
    end
    return scores,surplus/#orders
end

function inspect_batch(state,entries,receiver,rows,opts)
    opts=opts or {}
    if type(entries)~='table' or #entries==0 then return nil,'not-awaiting-inspection' end
    local orders,evidence,seen={}, {},{}
    local venue,town
    for _,entry in ipairs(entries) do
        if type(entry)~='table' then return nil,'not-awaiting-inspection' end
        local witness=entry.evidence or opts.evidence
        local order,reason=inspectable(state,entry.id,receiver,witness,opts)
        if not order or seen[order.id] then return nil,reason or 'duplicate-contract' end
        local dock=order.receiving_point or order.dock and order.dock.delivery and order.dock.delivery.absolute
        if dock and (#entries>1 or witness.point) and not same_receiving_place({site=order.dest,point=dock},witness)
                or venue and not same_receiving_place(venue,witness) then return nil,'wrong-receiving-place' end
        venue,town=witness,state.towns[tostring(order.dest)]
        orders[#orders+1],evidence[#evidence+1],seen[order.id]=order,witness,true
    end
    if not town then return nil,'wrong-destination' end
    local unique,tracked=cargo_once(state,rows)
    if not unique then return nil,'invalid-cargo' end
    local matched,worth=inspect_rows(orders[1],town,unique)
    if not matched then return nil,'invalid-cargo' end
    if #orders==1 then
        put_away(town,unique,opts)
        settle_inspection(state,orders[1],town,receiver,unique,matched,worth,opts,evidence[1])
    else
        local scores,extra=apportion(orders,town,unique)
        put_away(town,unique,opts)
        for i,order in ipairs(orders) do
            local score=scores[i]
            local fulfilled=math.min(100,100*score.matched/math.max(1,score.wanted))
            local assessed=math.min(100,100*(score.matched_value+extra)/math.max(1,score.wanted_value))
            order.matched_value,order.surplus_value=score.matched_value,extra
            settle_inspection(state,order,town,receiver,score.received,fulfilled,assessed,opts,evidence[i])
        end
    end
    state.received_items=state.received_items or {}
    for _,row in ipairs(unique) do note_trade(town,row.good,-row.count,opts.now or state.clock) end
    for id in pairs(tracked) do state.received_items[id]=orders[1].id end
    return orders
end

function inspect(state,id,receiver,rows,opts)
    local orders,reason=inspect_batch(state,{{id=id}},receiver,rows,opts)
    return orders and orders[1],reason
end

function deliver_letter(state, letter, now)
    if letter.phase~='travelling' or letter.at>now then return false end
    if letter.contract_id then
        return reqscript('internal/resident-contracts/trade_contracts').deliver(state,letter,now)
    end
    local t=state.towns[tostring(letter.to)]
    if not t then return false end
    local first=letter.to==letter.source
    letter.phase,letter.delivered='delivered',letter.at
    if not remember(t,letter,letter.change,first and letter.dest or nil) then return true end
    if first then
        local departed=state.towns[tostring(letter.dest)]
        local notices=departed and departed.loss_notices and departed.loss_notices[tostring(letter.actor)]
        if notices then
            notices[tostring(letter.id)]=nil
            if not next(notices) then departed.loss_notices[tostring(letter.actor)]=nil end
        end
        for _,link in ipairs(routes(state,t.site)) do
            if link.site~=letter.dest and not state.towns[tostring(link.site)].seen[tostring(letter.id)] then
                local forwarded=copy(letter)
                forwarded.to,forwarded.change=link.site,math.modf(letter.change/2)
                forwarded.phase,forwarded.at,forwarded.delivered='travelling',letter.at+link.ticks,nil
                forwarded.courier=t.carrier
                state.letters[#state.letters+1]=forwarded
            end
        end
    end
    return true
end
