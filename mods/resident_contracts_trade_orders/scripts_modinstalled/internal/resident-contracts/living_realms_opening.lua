-- An Adventure-first world has no Living Realms books yet. Let 0.5.1
-- generate each site's native stock and open its legitimate accounts.
-- Overlay shared goods/balances before it strikes the first coin.
--@ module=true
local mounted,original,wrapper,events
local active
local versions={stocks=2,money=3,houses=2}

function empty(saved,marker)
    local store=reqscript('internal/resident-contracts/living_realms_store')
    for _,name in ipairs({'world','people','sites','civilizations','works','fort_stock','inherited'}) do
        if store.read(name) then return false end
    end
    if marker or saved.counter.raw or saved.fort_deals.raw or saved.agreements.counter.raw then return false end
    for _,book in pairs(saved) do
        if type(book)=='table' and book.ids and (#book.ids>0 or book.raw) then return false end
    end
    for _,name in ipairs({'contracts','contracts_broken','loans'}) do
        if saved.agreements[name].raw then return false end
    end
    return true
end

-- These are the same native inputs used by LR loans.plan_houses and
-- money.keeps_accounts. No account is created for a site by the bridge.
function plan(state,saved,fort_site,to_living,prior)
    local game=reqscript('internal/living-realms/game')
    local companies=game.merchant_companies()
    local home={}
    for _,company in ipairs(companies) do if company.home then home[company.home]=true end end
    local sites,views={},{}
    for k,v in pairs(saved) do views[k]=v end
    views.houses,views.money={rows={}},{rows={}}
    for id,row in pairs(saved.houses.rows) do views.houses.rows[id]=row end
    for id,row in pairs(saved.money.rows) do views.money.rows[id]=row end
    for id,town in pairs(state.towns) do
        local site=game.site(town.site)
        if site and site.holder and (not prior or prior[id]) then
            local keeps=town.site~=fort_site and site.civilization and game.uses_coin(site.civilization)==true
            local house=keeps and (home[town.site] or #companies==0 or site.market) or false
            if house then views.houses.rows[id]=views.houses.rows[id] or true end
            if keeps then views.money.rows[id]=views.money.rows[id] or true end
            local stock,levels={},{}
            if town.site~=fort_site then
                for good in pairs(town.goods or {}) do
                    local key=to_living(good)
                    if key then stock[key]=0 end
                end
                local quality=reqscript('internal/resident-contracts/living_realms_quality')
                for good,count in pairs(town.stock) do
                    local key=to_living(good)
                    if key then
                        stock[key]=(stock[key] or 0)+count
                        quality.merge(levels,key,(town.stock_levels or {})[good])
                    end
                end
            end
            sites[id]={stock=stock,levels=levels,money=keeps or nil,house=house or nil,opens_house=house or nil,
                cash=town.cash-(town.freight_reserved or 0)-(town.contract_reserved or 0),
                households=town.households,treasury=town.lr_treasury and (town.lr_treasury-(town.contract_treasury_reserved or 0))}
            local pending=sites[id]
            if town.site==fort_site then pending.stock,pending.levels=nil,nil end
            if saved.stocks.rows[id] or prior and not prior[id].stock then pending.stock,pending.levels=nil,nil end
            if saved.houses.rows[id] or prior and not prior[id].house then pending.house=nil end
            if saved.money.rows[id] or prior and not prior[id].money then pending.money=nil end
            if not pending.house and not pending.money and not pending.stock then sites[id]=nil end
        end
    end
    return sites,views
end

local function convert(name,site,row)
    if name=='stocks' and site.stock then
        for key,count in pairs(site.stock) do row[key]=count>0 and count or nil end
        site.first_goods,site.stock=site.stock,nil
    elseif name=='houses' and site.house then
        row.capital=site.cash
        site.house=nil
    elseif name=='money' and site.money then
        if site.treasury~=nil then row.treasury=site.treasury
        elseif not site.opens_house then row.treasury=site.cash end
        row.purse=site.households
        site.money=nil
    end
end

function mount(sites)
    if not sites then return end
    active=sites
    if wrapper then return end
    mounted=reqscript('internal/living-realms/store')
    original=mounted.records
    wrapper=function(name,spec)
        local records,reason=original(name,spec)
        if not records or not versions[name] or not active then return records,reason end
        if spec.version~=versions[name] then error('Trade & Orders: layout:'..name,0) end
        local field=({stocks='stock',houses='house',money='money'})[name]
        for _,id in ipairs(records:ids()) do
            local site=active[tostring(id)]
            if site then site[field]=nil end
        end
        local put=records.put
        records.put=function(self,id,row)
            local site=active and active[tostring(id)]
            if site and self:get(id)==nil then convert(name,site,row) end
            return put(self,id,row)
        end
        return records
    end
    mounted.records=wrapper
    events=reqscript('internal/living-realms/events')
    events.on('site_stocked','resident-contracts-first-stock',function(id)
        local site=active and active[tostring(id)]
        if not site or not site.first_goods then return end
        local stocks=reqscript('internal/living-realms/stocks')
        for key in pairs(site.first_goods) do
            local amount=stocks.amount(id,key)
            if amount>0 then
                stocks.take(id,key,amount)
                stocks.add(id,key,amount,site.levels and site.levels[key])
            end
        end
        site.first_goods,site.levels=nil,nil
    end)
end

function finish()
    if mounted and mounted.records==wrapper then mounted.records=original end
    if events then events.off('site_stocked','resident-contracts-first-stock') end
    mounted,original,wrapper,events,active=nil,nil,nil,nil,nil
end
