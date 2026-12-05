--@ module=true
local store=reqscript('internal/resident-contracts/living_realms_store')
local span=100000000
local kind={money=1,households=2,houses=3,convoys=4,depot=5}
local letters={money='t',households='p',houses='h',convoys='c',depot='d'}
local by_letter={}
for name,letter in pairs(letters) do by_letter[letter]=name end

local function holder_id(name,id)
    return tostring(kind[name]*span+id)
end

local function purse(raw,release)
    local coins,claims=raw:match('^([^|]+)|(.*)$')
    if not coins then return end
    local out={}
    if coins~='-' then
        for coin in coins:gmatch('%S+') do
            local key,count=coin:match('^(%d+:[%w_]+)=(%d+)$')
            if not key then return end
            out[key]=tonumber(count)
        end
    end
    local owed={}
    if release and release>=6 then
        -- A legacy decimal comma in a claim is followed by digits rather
        -- than the letter and '=' that introduce the next holder.
        claims=claims:gsub('(%d),(%d+)', '%1.%2')
    end
    for item in claims:gmatch('[^,]+') do
        local who,amount=item:match('^([tphcd]%d+)=(%S+)$')
        local number=tonumber(amount)
        if not who or not number or number~=number or math.abs(number)==math.huge or owed[who] then return end
        owed[who]=number
    end
    return {coins=out,claims=owed}
end

local function encode(p)
    local keys,rows,claims={}, {}, {}
    for key,count in pairs(p.coins) do
        if count>0 then keys[#keys+1]=key end
    end
    table.sort(keys)
    for _,key in ipairs(keys) do rows[#rows+1]=('%s=%d'):format(key,p.coins[key]) end
    local names={}
    for who in pairs(p.claims) do names[#names+1]=who end
    table.sort(names)
    for _,who in ipairs(names) do claims[#claims+1]=who..'='..store.number_text(p.claims[who]) end
    return (#rows>0 and table.concat(rows,' ') or '-')..'|'..table.concat(claims,',')
end

local function face(civ,key)
    local polity,token=key:match('^(%d+):([%w_]+)$')
    if not civ or tonumber(polity)~=civ.id then return 0 end
    local info=dfhack.matinfo.find('INORGANIC:'..token)
    local values=civ.entity_raw and civ.entity_raw.currency_value
    return info and values and math.max(0,values[info.index] or 0) or 0
end

local function coin_kinds(civ)
    local choices={}
    local values=civ and civ.entity_raw and civ.entity_raw.currency_value
    for index,amount in ipairs(values or {}) do
        local raw=amount>0 and df.inorganic_raw.find(index)
        if raw then choices[#choices+1]={key=civ.id..':'..raw.id,value=amount} end
    end
    table.sort(choices,function(a,b)
        if a.value~=b.value then return a.value>b.value end
        return a.key<b.key
    end)
    return choices
end

-- Keep the existing coin denominations where possible. A sum too small
-- for the locally minted denominations remains in the face-value books.
local function change(p,civ,delta)
    local all=coin_kinds(civ)
    if #all==0 then return delta end
    local smallest=all[#all].value
    if delta>0 then
        for _,kind in ipairs(all) do
            local n=math.floor((delta+1e-9)/kind.value)
            if n>0 then
                p.coins[kind.key]=(p.coins[kind.key] or 0)+n
                delta=delta-n*kind.value
            end
        end
    elseif delta<0 then
        for _,kind in ipairs(all) do
            local held=p.coins[kind.key] or 0
            local n=math.min(held,math.floor((-delta+1e-9)/kind.value))
            if n>0 then
                p.coins[kind.key]=held-n
                delta=delta+n*kind.value
            end
        end
        if delta<=-smallest then
            for index=#all,1,-1 do
                local kind=all[index]
                if (p.coins[kind.key] or 0)>0 then
                    p.coins[kind.key]=p.coins[kind.key]-1
                    return change(p,civ,delta+kind.value)
                end
            end
        end
    end
    return delta
end

function reserve(saved)
    local deposits={}
    for _,text in pairs(saved.savings.rows) do
        local length=0
        for house,amount,due in text:gmatch('%[(%d+):([^:%]]+):([^:%]]+)%]') do
            local n=tonumber(amount)
            if not n or n<0 or not tonumber(due) then return nil,'layout:savings' end
            length=length+#house+#amount+#due+4
            deposits[house]=(deposits[house] or 0)+n
        end
        if length~=#text then return nil,'layout:savings' end
    end
    for id,house in pairs(saved.fort_deals.data.houses or {}) do
        if type(house.left)~='number' or house.left<0 then return nil,'layout:fort_deals' end
        deposits[tostring(id)]=(deposits[tostring(id)] or 0)+house.left
    end
    for id,text in pairs(saved.road_stretches.rows) do
        local stretch=store.decode_record(text)
        if not stretch or type(stretch.prices)~='table' then return nil,'layout:road_stretches' end
        for _,amount in ipairs(stretch.prices) do
            if type(amount)~='number' or amount<0 then return nil,'layout:road_stretches' end
            deposits[id]=(deposits[id] or 0)+amount
        end
    end
    if not next(deposits) then return deposits end
    local loaded,host=pcall(reqscript,'internal/living-realms/host')
    local tuning=loaded and host.read_data_file('tuning.json')
    local percent=tuning and tuning.loans and tuning.loans.savings_reserve_percent
    if type(percent)~='number' or percent<0 or percent>100 then return nil,'layout:reserve-percent' end
    for id,amount in pairs(deposits) do deposits[id]=amount*percent/100 end
    return deposits
end

local function name_of(id)
    local number=tonumber(id)
    if not number then return end
    local order=number//span
    for name,position in pairs(kind) do
        if position==order then return letters[name]..(number%span) end
    end
end

local function id_of(name)
    return holder_id(by_letter[name:sub(1,1)],tonumber(name:sub(2)))
end

local function shift_claims(purses,closed,load_purse)
    local moved={}
    for id,p in pairs(purses) do
        local from=name_of(id)
        for other,amount in pairs(p.claims) do
            if closed[from] or closed[other] then
                moved[#moved+1]={first=closed[from] or from,other=closed[other] or other,amount=amount}
                p.claims[other]=nil
            end
        end
    end
    for _,claim in ipairs(moved) do
        local a,b,amount=claim.first,claim.other,claim.amount
        if a~=b then
            if b<a then a,b,amount=b,a,-amount end
            local p=load_purse(id_of(a),true)
            local updated=(p.claims[b] or 0)+amount
            p.claims[b]=math.abs(updated)>1e-9 and updated or nil
        end
    end
end

function update(changes,state,saved,escrow,treasury_escrow)
    local replacements,purses,residual,originals={}, {}, {}, {}
    local function load_purse(id,create)
        if purses[id] then return purses[id] end
        local raw=saved.coin.rows[id]
        if raw then
            purses[id]=purse(raw,saved.release)
            if purses[id] then originals[id]=encode(purses[id]) end
        elseif create then
            local p={coins={},claims={}}
            purses[id]=p
            local name=name_of(id)
            local town_id=name and name:sub(2)
            local town=town_id and state.towns[town_id]
            local realm=town and town.civ and df.historical_entity.find(town.civ)
            if realm then
                local owns=name:sub(1,1)
                if owns=='h' then
                    local saved_house=saved.houses.rows[town_id]
                    if saved_house then change(p,realm,store.account(saved_house)) end
                elseif owns=='t' or owns=='p' then
                    local saved_account=saved.money.rows[town_id]
                    if saved_account then
                        local treasury,purse=store.account(saved_account)
                        change(p,realm,owns=='t' and treasury or purse)
                    end
                end
            end
        end
        return purses[id]
    end
    local moved,closed={},{}
    for id in pairs(saved.coin.rows) do
        if not name_of(id) or not load_purse(id) then return nil,'layout:coin/'..id end
    end
    for id,home in pairs(state.bridge.finished_convoys) do
        local from=holder_id('convoys',tonumber(id))
        local to=holder_id('houses',home)
        local coins=load_purse(from)
        closed['c'..id]='h'..home
        if coins then
            local town=state.towns[tostring(home)]
            local civ=town and town.civ and df.historical_entity.find(town.civ)
            local target=load_purse(to,true)
            for key,n in pairs(coins.coins) do
                target.coins[key]=(target.coins[key] or 0)+n
                moved[to]=(moved[to] or 0)+n*face(civ,key)
            end
            replacements[from]=false
        end
    end
    shift_claims(purses,closed,load_purse)
    local function write_delta(name,town,delta)
        if math.abs(delta)<=1e-9 then return end
        local record=holder_id(name,town.site)
        local current=load_purse(record)
        if current then
            local civ=town.civ and df.historical_entity.find(town.civ)
            local left=change(current,civ,delta)
            if math.abs(left)>1e-9 then residual[record]=left end
        end
    end
    for id,raw in pairs(saved.houses.rows) do
        local town=state.towns[id]
        if town then
            local record=holder_id('houses',town.site)
            write_delta('houses',town,town.cash-store.account(raw)-(moved[record] or 0)-(escrow[id] or 0))
        end
    end
    for id,raw in pairs(saved.money.rows) do
        local town=state.towns[id]
        if town then
            local treasury,households=store.account(raw)
            local available=town.lr_treasury and (town.lr_treasury-((treasury_escrow or {})[id] or 0)) or (town.cash-(escrow[id] or 0))
            write_delta('money',town,available-treasury)
            write_delta('households',town,(town.households or households)-households)
        end
    end
    for _,s in pairs(state.shipments) do
        if s.lr_id and not s.bridge_wait and not s.physicalized then
            local raw=saved.convoys.rows[tostring(s.lr_id)]
            local record=holder_id('convoys',s.lr_id)
            local p=load_purse(record)
            if raw and p then
                local original=store.decode_record(raw)
                local t=state.towns[tostring(s.source)]
                local civ=t.civ and df.historical_entity.find(t.civ)
                local left=change(p,civ,s.cash-original.coin)
                if math.abs(left)>1e-9 then residual[record]=left end
            end
        end
    end
    for id,p in pairs(purses) do
        if not closed[name_of(id)] then
            local current=encode(p)
            if current~=originals[id] then replacements[id]=current end
        end
    end
    store.change_records(changes,saved.coin,replacements)
    state.bridge.coin_residual=residual
    return true
end
