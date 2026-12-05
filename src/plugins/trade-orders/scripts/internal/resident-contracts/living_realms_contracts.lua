-- Living Realms 0.5.1 site standing orders. Its fortress-depot orders use
-- another store and keep their native owner. The LR journal also commits
-- the debt, counter and broken-order changes belonging to these orders.
--@ module=true
local store=reqscript('internal/resident-contracts/living_realms_store')

local function finite(n)
    return type(n)=='number' and n==n and math.abs(n)<math.huge
end

local function nonnegative(n)
    return finite(n) and n>=0
end

local function whole(n)
    return nonnegative(n) and math.tointeger(n)~=nil
end

local function unescape(text)
    return (text:gsub('%%(%x%x)',function(hex) return string.char(tonumber(hex,16)) end))
end

local function escape(text)
    return (text:gsub('[^A-Za-z0-9_:]',function(c) return ('%%%02X'):format(c:byte()) end))
end

function decode(raw)
    local fields={}
    for field in raw:gmatch('[^ ]+') do fields[#fields+1]=field end
    if #fields~=14 or table.concat(fields,' ')~=raw then return end
    for i in ipairs(fields) do
        if i~=3 and i~=4 then
            fields[i]=tonumber(fields[i])
            if not nonnegative(fields[i]) then return end
        end
    end
    for _,i in ipairs({1,2,8,9,10,12,13,14}) do if not whole(fields[i]) then return end end
    if fields[5]<=0 or fields[9]<=fields[10] or fields[5]<=fields[11] or fields[13]>1 or fields[14]>1 then return end
    return {source=fields[1],dest=fields[2],purpose=unescape(fields[3]),key=unescape(fields[4]),
        count=fields[5],unit_price=fields[6],penalty=fields[7],made=fields[8],periods=fields[9],
        period=fields[10]+1,delivered=fields[11],due=fields[12],lr_worked=fields[13]==1,lr_short=fields[14]==1}
end

local function encode(c,need,key)
    return table.concat({math.tointeger(c.source),math.tointeger(c.dest),escape(need),escape(key),store.number_text(c.count),
        store.number_text(c.unit_price),store.number_text(c.penalty),math.tointeger(c.made),math.tointeger(c.periods),math.tointeger(c.period)-1,
        store.number_text(c.delivered or 0),math.tointeger(c.due),c.lr_worked and 1 or 0,c.lr_short and 1 or 0},' ')
end

-- The native save has one record per debtor. Keep untouched loan slots,
-- credit factors, written-off lenders and principal in their original text.
local function debt_book(raw)
    raw=raw or 'T1 P1'
    local treasury,purse,pos=raw:match('^T(%S+) P([^%[{]+)()')
    if not finite(tonumber(treasury)) or not finite(tonumber(purse)) then return end
    local book={head=raw:sub(1,pos-1),parts={},held={}}
    while pos<=#raw do
        local slot=raw:sub(pos):match('^%[[^%]]+%]') or raw:sub(pos):match('^{[^}]+}')
        if not slot then return end
        if slot:sub(1,1)=='[' then
            local account,lender,p,a,d=slot:match('^%[([tp]):([hg]%d+):([^:]+):([^:]+):([^:]+)%]$')
            if not lender or not nonnegative(tonumber(p)) or not nonnegative(tonumber(a)) or not nonnegative(tonumber(d)) then return end
            if account=='t' and lender:sub(1,1)=='h' then
                if book.held[lender] then return end
                book.held[lender]={index=#book.parts+1,principal=p,arrears=a,days=d}
            end
        elseif not slot:match('^{[hg]%d+:%d+}$') then return end
        book.parts[#book.parts+1]=slot
        pos=pos+#slot
    end
    return book
end

local function add_debt(book,house,delta)
    local lender='h'..house
    local loan=book.held[lender] or {index=#book.parts+1,principal='0',arrears='0',days='0'}
    -- Adventure can prove unpaid goods or penalty, but has no LR income
    -- assessment granting new principal. Such uncovered sums are arrears.
    loan.arrears=store.number_text(tonumber(loan.arrears)+delta)
    book.parts[loan.index]=('[t:%s:%s:%s:%s]'):format(lender,loan.principal,loan.arrears,loan.days)
    book.held[lender]=loan
end

function load(saved)
    saved.agreements={}
    for _,name in ipairs({'contracts','contracts_broken','loans'}) do
        local rows,why=store.records(name,1)
        if not rows then return nil,why end
        for _,id in ipairs(rows.ids) do if not whole(id) then return nil,'layout:'..name end end
        saved.agreements[name]=rows
    end
    local counter,why=store.document('contract_count',1)
    if not counter then return nil,why end
    if counter.raw and not whole(counter.data.last) then return nil,'layout:contract_count' end
    saved.agreements.counter=counter
    local content=reqscript('internal/living-realms/host').read_data_file('works.json')
    if not content or type(content.needs)~='table' then return nil,'layout:contract-needs' end
    local a=saved.agreements
    a.needs,a.orders,a.debts,a.broken={},{},{},{}
    for _,need in ipairs(content.needs) do
        if type(need.id)~='string' or type(need.goods)~='table' then return nil,'layout:contract-needs' end
        for _,key in ipairs(need.goods) do a.needs[key]=need.id end
    end
    for id,raw in pairs(a.contracts.rows) do
        local order=decode(raw)
        if not order or tonumber(id)>(counter.data.last or 0) then return nil,'layout:contracts/'..id end
        a.orders[id]=order
    end
    for id,raw in pairs(a.loans.rows) do
        a.debts[id]=debt_book(raw)
        if not a.debts[id] then return nil,'layout:loans/'..id end
    end
    for id,raw in pairs(a.contracts_broken.rows) do
        local h,s=raw:match('^(%d+) (%d+)$')
        if not whole(tonumber(h)) or not whole(tonumber(s)) then return nil,'layout:contracts_broken/'..id end
        a.broken[id]={house=tonumber(h),site=tonumber(s)}
    end
    return true
end

function baseline(a)
    local base={counter=a.counter.raw or false}
    for _,name in ipairs({'contracts','contracts_broken','loans'}) do
        base[name]={raw=a[name].raw or false,rows=a[name].rows}
    end
    return base
end

function unchanged(a,base,compare)
    if not a or not base or (a.counter.raw or false)~=base.counter then return false end
    for _,name in ipairs({'contracts','contracts_broken','loans'}) do
        if not compare(a[name],base[name]) then return false end
    end
    return true
end

function import(state,saved,now,native_key,town_at)
    local a=saved.agreements
    if not a then return true end
    local contracts=state.supply_contracts or {}
    state.supply_contracts=contracts
    local by_id={}
    for _,c in pairs(contracts) do
        if c.lr_id then by_id[tostring(c.lr_id)]=c end
    end
    for _,town in pairs(state.towns) do town.lr_contract_loans=nil end
    for id,book in pairs(a.debts) do
        local town=town_at(state,tonumber(id),now)
        if town then
            town.lr_contract_loans={}
            for lender,loan in pairs(book.held) do
                town.lr_contract_loans[lender:sub(2)]=tonumber(loan.principal)+tonumber(loan.arrears)
            end
        end
    end
    for id,row in pairs(a.orders) do
        local home=town_at(state,row.source,now)
        local dest=town_at(state,row.dest,now)
        local good=home and (native_key(row.key,home) or (dest and native_key(row.key,dest)))
        if home and dest and good and a.needs[row.key]==row.purpose
                and saved.houses.rows[tostring(row.source)] and saved.money.rows[tostring(row.dest)] then
            local c=by_id[id] or {id='lr/'..id,lr_id=tonumber(id),terms={}}
            if c.lr_owned or not by_id[id] then
                for k,v in pairs(row) do c[k]=v end
                c.phase,c.good,c.lr_owned,c.lr_shared='confirmed',good,nil,true
                contracts[c.id]=c
            end
        end
    end
    for id,c in pairs(by_id) do
        if c.lr_owned and not a.orders[id] then
            -- LR records cease on fulfillment, expiry, default or site loss.
            -- No record identifies which happened to this particular order.
            c.phase,c.lr_owned,c.closed_by='cancelled',nil,'living-realms'
        end
    end
    return true
end

local function claimed(c)
    if (c.consignment_due or 0)>0 then return true end
    for _,part in pairs(c.portions or {}) do if part.phase=='claimed' then return true end end
    for _,term in pairs(c.terms or {}) do if term.phase=='claimed' then return true end end
    return false
end

function export(changes,state,saved,to_living,fort_site)
    local a=saved.agreements
    if not a then return {} end
    local rows,broken,loans,marks,occupied={},{},{},{},{}
    local last=a.counter.data.last or 0
    for id,row in pairs(a.orders) do occupied[row.dest..'/'..row.purpose]=id end
    local ids={}
    for id in pairs(state.supply_contracts or {}) do ids[#ids+1]=id end
    table.sort(ids)
    for _,name in ipairs(ids) do
        local c=state.supply_contracts[name]
        local key=to_living(c.good)
        local need=key and a.needs[key]
        local id=c.lr_id and tostring(c.lr_id)
        local row=id and a.orders[id]
        local enabled=key and need and not c.project and need==c.purpose and saved.houses.rows[tostring(c.source)] and saved.money.rows[tostring(c.dest)]
        local slot=c.dest..'/'..(need or '')
        local debt=(c.debt or 0)+(c.penalty_arrears or 0)
        if fort_site and (c.dest==fort_site or c.source==fort_site) then
            -- The playable fort holds real objects and has a separate legal
            -- account for deals accepted at its depot. Keep this agreement's
            -- original debtor, partials and dates in the Adventure sidecar.
            if row and not c.lr_owned then
                rows[id]=false
                occupied[slot]=nil
                marks[name]={id=c.lr_id,debt=c.lr_posted_debt or 0}
            end
        elseif enabled and (id or c.periods and c.periods>1 and c.phase=='confirmed') and not c.lr_owned then
            local mark={id=c.lr_id,debt=debt}
            if debt>(c.lr_posted_debt or 0) then
                local dest=tostring(c.dest)
                local book=a.debts[dest] or debt_book()
                a.debts[dest]=book
                add_debt(book,c.source,debt-(c.lr_posted_debt or 0))
                loans[dest]=book.head..table.concat(book.parts)
            end
            if c.phase=='defaulted' and not c.lr_broken then
                local pair=tostring(c.source*100000000+c.dest)
                local n=a.broken[pair] or {house=0,site=0}
                local side=c.lr_short and 'site' or 'house'
                n[side]=n[side]+1
                a.broken[pair]=n
                broken[pair]=('%d %d'):format(n.house,n.site)
                mark.broken=true
            end
            if c.phase=='confirmed' and not claimed(c) and (not occupied[slot] or id==occupied[slot]) then
                if not id then last=last+1;id=tostring(last);mark.id=last end
                local raw=encode(c,need,key)
                if not decode(raw) then return nil,'invalid-standing-order:'..name end
                if not row or raw~=encode(row,row.purpose,row.key) then rows[id]=raw end
                occupied[slot],mark.owned=id,true
            elseif row then
                rows[id]=false
                occupied[slot]=nil
            end
            marks[name]=mark
        end
    end
    store.change_records(changes,a.contracts,rows)
    store.change_records(changes,a.loans,loans)
    store.change_records(changes,a.contracts_broken,broken)
    if last~=(a.counter.data.last or 0) then
        store.change(changes,'contract_count',a.counter.raw,store.encode_record({version=1,data={last=last}}))
    end
    return marks
end

function committed(state,marks)
    for name,mark in pairs(marks or {}) do
        local c=state.supply_contracts[name]
        if mark.owned then reqscript('internal/resident-contracts/trade_contracts').release(state,c) end
        c.lr_id,c.lr_owned,c.lr_posted_debt=mark.id,mark.owned,mark.debt
        if mark.id then c.lr_shared=true end
        if mark.broken then c.lr_broken=true end
    end
end
