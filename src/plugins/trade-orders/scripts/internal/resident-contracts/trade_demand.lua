--@ module=true
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local DAY,WEEK=ledger.DAY,ledger.WEEK
SEASON=84*DAY

local groups={FOOD='food',PLANT='food',PLANT_GROWTH='food',MEAT='food',FISH='food',CHEESE='food',
    EGG='food',DRINK='drink',CLOTH='cloth',THREAD='thread',SKIN_TANNED='leather',BAR='metal',
    WOOD='timber',BOULDER='stone',SHOES='clothing',PANTS='clothing',GLOVES='clothing',
    AMMO='ammunition',ANVIL='anvil',WEAPON='weapon'}
local inputs={metal='smith',timber='carpenter',stone='mason',cloth='clothier',thread='weaver',
    leather='leatherworker',ammunition='guard'}

function group(good)
    local edible=ledger.edible_plant(good)
    if edible~=nil then return edible and 'food' or nil end
    return groups[good:match('^[^:]+')]
end

function worker(t,purpose)
    local industry=(t.industries or {})[inputs[purpose]]
    return industry and industry.worker
end

function weekly_use(t,purpose)
    if purpose=='food' or purpose=='drink' then return (t.people or 0)/20 end
    if purpose=='clothing' then return (t.people or 0)/180 end
    local workers=(t.industries or {})[inputs[purpose]]
    return workers and workers.count or 0
end

local function matches(good,purpose,exact)
    return type(exact)=='table' and exact[good] or exact and good==exact or not exact and group(good)==purpose
end

-- Different materials serving the same need are substitutes. Promises arriving
-- after the requested date cannot cover it. Freight already represented by a
-- supply contract is counted only once.
function forecast(state,town,purpose,good,now,due,project)
    local exact=project and (project.goods or good)
    local stock,inbound,outbound,production=0,0,0,0
    for key,n in pairs(town.stock) do if matches(key,purpose,exact) then stock=stock+n end end
    for _,lot in pairs(town.shelf or {}) do
        if lot.public and matches(lot.good,purpose,exact) then stock=stock+lot.count end
    end
    local weeks=math.max(0,due-now)/WEEK
    local standing=ledger.strength(town)
    local welfare=0.35+0.65*standing.welfare
    local industry=0.5+0.5*math.min(1,standing.work_capacity/town.demand)
    for key,n in pairs(town.supply) do
        if matches(key,purpose,exact) then
            local factor=group(key)=='food' and welfare or welfare*industry
            production=production+math.min(weeks*n*factor,math.max(0,town.demand*6-ledger.quantity(town,key)))
        end
    end
    for _,c in pairs(state.supply_contracts or {}) do
        if not c.lr_owned and matches(c.good,purpose,exact) and (c.dest==town.site or c.source==town.site) then
            local assigned=0
            for _,lot in pairs(c.portions or {}) do
                if lot.phase=='claimed' then
                    if lot.period==c.period then assigned=assigned+lot.count end
                    local job=ledger.job(state,lot.job_id)
                    local eta=job and (job.reported or job.signed+job.ticks)
                    if c.dest==town.site and eta and eta<=due and job.phase~='settled' then
                        inbound=inbound+lot.count
                    end
                end
            end
            if c.phase=='confirmed' then
                local term=(c.terms or {})[tostring(c.period)]
                local link=passage(state,c.source,c.dest,now,term)
                local feasible=link and not link.closed and now+link.ticks<=math.min(due,c.due)
                local held=term and term.phase=='open' and term.count or 0
                if c.dest==town.site and feasible then inbound=inbound+math.min(held,link.capacity) end
                if c.source==town.site and c.due<=due then
                    outbound=outbound+math.max(0,c.count-(c.delivered or 0)-assigned-(term and term.stock or 0))
                end
            end
        end
    end
    local contract_imports=inbound
    for _,s in pairs(state.shipments or {}) do
        local job=s.job_id and ledger.job(state,s.job_id)
        if s.dest==town.site and s.kind=='freight' and not (job and job.contract_id)
                and s.phase~='returning' and s.at<=due then
            for key,n in pairs(s.cargo or {}) do if matches(key,purpose,exact) then inbound=inbound+n end end
        end
    end
    local use=project and project.count or weeks*weekly_use(town,purpose)
    local buffer=project and 0 or weekly_use(town,purpose)
    local net=stock+production+inbound-outbound-use
    return {available=stock,production=production,imports=inbound,exports=outbound,consumption=use,
        contract_imports=contract_imports,target=buffer,expected=net,shortage=math.max(0,math.ceil(buffer-net-1e-9))}
end

-- Bounded route throughput is shared by carriers in both directions.
function closed(r,now)
    return r and (r.closed or now//SEASON%4==3 and r.high_pass and not r.road and r.kind~='tunnel') or false
end

function passage(state,a,b,now,own_lot)
    local r=ledger.route(state,a,b)
    if not r then return end
    local winter=now//SEASON%4==3
    local exposed=winter and r.kind~='tunnel' and (r.cold or r.high_pass)
    local halted=closed(r,now)
    local days=math.max(1,math.ceil(r.ticks/DAY))
    local capacity=r.capacity or (r.road and 48 or 24)
    if exposed then capacity=math.max(1,capacity//2) end
    local used=0
    for _,c in pairs(state.supply_contracts or {}) do
        local term=c.terms and c.terms[tostring(c.period)]
        if c.phase=='confirmed' and not c.lr_owned and term and term~=own_lot and term.phase=='open'
                and (c.source==a and c.dest==b or c.source==b and c.dest==a) then used=used+term.count end
    end
    for _,order in pairs(state.jobs or {}) do
        if order.phase=='hauling' and (order.source==a and order.dest==b or order.source==b and order.dest==a) then
            for _,line in ipairs(order.rows) do used=used+line.count end
        end
    end
    for _,s in pairs(state.shipments or {}) do
        if s.kind=='caravan' and s.phase~='staying' and
                (s.source==a and s.dest==b or s.source==b and s.dest==a) then
            used=used+(s.consignment_count or 0)
            for _,n in pairs(s.cargo or {}) do used=used+n end
        end
    end
    for _,r in pairs(state.shop_imports or {}) do
        if r~=own_lot and (r.stage=='travelling' or r.stage=='packing') then
            for i=1,r.step do
                local l=r.route.legs[i]
                if l.from==a and l.to==b or l.to==a and l.from==b then used=used+r.count;break end
            end
        end
    end
    return {closed=halted,capacity=math.max(0,math.floor(capacity-used)),
        ticks=math.ceil(r.ticks*(exposed and 1.5 or 1)),cost=days*(exposed and 2 or 1),
        distance=r.distance,road=r.road}
end

function consume(town,weeks,consume_public,now)
    local keys={}
    for key in pairs(town.stock) do keys[#keys+1]=key end
    table.sort(keys,function(a,b)
        if town.stock[a]~=town.stock[b] then return town.stock[a]>town.stock[b] end
        return a<b
    end)
    local remaining,food={},0
    for _,key in ipairs(keys) do
        local purpose=group(key)
        if purpose then
            local wanted=remaining[purpose] or weekly_use(town,purpose)*weeks
            local used=math.min(wanted,ledger.quantity(town,key))
            if used>0 then ledger.adjust_stock(town,key,-used) end
            remaining[purpose]=wanted-used
            if purpose=='food' or purpose=='drink' then food=food+used end
        end
    end
    if consume_public then
        local public={}
        for _,lot in pairs(town.shelf or {}) do if lot.public then public[lot.good]=true end end
        local ordered={}
        for key in pairs(public) do ordered[#ordered+1]=key end
        table.sort(ordered)
        for _,key in ipairs(ordered) do
            local purpose=group(key)
            if purpose then
                local wanted=remaining[purpose] or weekly_use(town,purpose)*weeks
                town.fractional_use=town.fractional_use or {}
                local value=wanted+(town.fractional_use[purpose] or 0)
                local whole=math.floor(value)
                local used=whole>0 and consume_public(town,key,whole,now) or 0
                town.fractional_use[purpose]=value-whole
                remaining[purpose]=whole-used
                if purpose=='food' or purpose=='drink' then food=food+used end
            end
        end
    end
    return food
end
