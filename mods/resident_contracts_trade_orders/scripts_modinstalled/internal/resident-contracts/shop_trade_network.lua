-- Established commercial links, distinct from the world's potential roads.
--@ module=true
local demand=reqscript('internal/resident-contracts/trade_demand')
local policy=reqscript('internal/resident-contracts/trade_policy')
local ledger=reqscript('internal/resident-contracts/freight_ledger')

local function key(a,b)
    return math.min(a,b)..'/'..math.max(a,b)
end

local function evidence(state)
    local known={}
    for pair,value in pairs(state.trade_volume or {}) do if value>0 then known[pair]=true end end
    for _,contract in pairs(state.supply_contracts or {}) do
        if contract.phase=='confirmed' or (contract.delivered or 0)>0 then
            known[key(contract.source,contract.dest)]=true
        end
    end
    -- Older journals have individual delivery receipts but no turnover index.
    for _,job in pairs(state.jobs or {}) do
        if job.phase=='settled' and (job.worth or 0)>0 then known[key(job.source,job.dest)]=true end
    end
    return known
end

local function leg(state,known,a,b,who,good,now,count,own)
    if not known[key(a,b)] or not policy.route(a,b,who) then return end
    if good and (not policy.good(a,good) or not policy.good(b,good)) then return end
    local r=demand.passage(state,a,b,now,own)
    if not r or r.closed or count and r.capacity<count then return end
    return {from=a,to=b,ticks=r.ticks,fee=math.max(1,r.cost),distance=r.distance or 1}
end

local function shortest(adjacent,origin,available)
    local found={[origin]={site=origin,ticks=0,freight=0,legs={}}}
    local visited={}
    while true do
        local best
        for id,row in pairs(found) do
            if not visited[id] and (not best or row.ticks<best.ticks or row.ticks==best.ticks and id<best.site) then best=row end
        end
        if not best then break end
        visited[best.site]=true
        for _,other in ipairs(adjacent[best.site] or {}) do
            local l=not visited[other] and available(best.site,other)
            if l then
                local ticks,fee=best.ticks+l.ticks,best.freight+l.fee
                local old=found[other]
                if not old or ticks<old.ticks or ticks==old.ticks and fee<old.freight then
                    local legs={table.unpack(best.legs)}
                    legs[#legs+1]=l
                    found[other]={site=other,ticks=ticks,freight=fee,legs=legs}
                end
            end
        end
    end
    found[origin]=nil
    return found
end

-- One conversation can quote dozens of materials. Diplomacy, aggregate road
-- capacity and site ethics are sampled once per relevant edge/site and good.
function search(state,origin,who,now,own,materials)
    local known=evidence(state)
    local adjacent,links,markets,answers={},{},{},{}
    for _,r in pairs(state.routes) do
        if known[key(r.a,r.b)] then
            adjacent[r.a]=adjacent[r.a] or {}
            adjacent[r.b]=adjacent[r.b] or {}
            table.insert(adjacent[r.a],r.b)
            table.insert(adjacent[r.b],r.a)
        end
    end
    return function(good,count)
        local query=(good or '')..'/'..(count or 0)
        if answers[query] then return answers[query] end
        local function sells(site)
            if not good then return true end
            markets[good]=markets[good] or {}
            local m=markets[good]
            if m[site]==nil then
                m[site]=policy.good(site,good)==true and (not materials or policy.materials_allowed(site,materials))
            end
            return m[site]
        end
        answers[query]=shortest(adjacent,origin,function(a,b)
            local pair=key(a,b)
            if links[pair]==nil then
                links[pair]=policy.route(a,b,who) and demand.passage(state,a,b,now,own) or false
            end
            local r=links[pair]
            if r and not r.closed and (not count or r.capacity>=count) and sells(a) and sells(b) then
                return {from=a,to=b,ticks=r.ticks,fee=math.max(1,r.cost),distance=r.distance or 1}
            end
        end)
        return answers[query]
    end
end

function routes(state,origin,who,now,good,count,own,materials)
    return search(state,origin,who,now,own,materials)(good,count)
end

function same(a,b)
    if not a or not b or #a.legs~=#b.legs or a.ticks~=b.ticks or a.freight~=b.freight then return false end
    for i,l in ipairs(a.legs) do
        local r=b.legs[i]
        if l.from~=r.from or l.to~=r.to or l.ticks~=r.ticks or l.fee~=r.fee then return false end
    end
    return true
end

function open_leg(state,l,who,good,now)
    local pair=key(l.from,l.to)
    local known=state.trade_volume
    if not known or (known[pair] or 0)<=0 then known=evidence(state) end
    return leg(state,known,l.from,l.to,who,good,now)
end

-- Each intermediary carries one leg. Goods are sold once by the supplier,
-- while every completed leg gets its own freight charge and traffic evidence.
function settle(state,route,price,supplier)
    local source=assert(state.towns[tostring(route.site)])
    if supplier then
        source.workshop_dues=source.workshop_dues or {}
        local owner=tostring(supplier)
        source.workshop_dues[owner]=(source.workshop_dues[owner] or 0)+price
    else ledger.adjust_funds(source,price) end
    for i,l in ipairs(route.legs) do
        local carrier=assert(state.towns[tostring(l.to)])
        ledger.adjust_funds(carrier,l.fee)
        ledger.record_commerce(state,l.from,l.to,l.fee+(i==#route.legs and price or 0))
    end
end
