--@ module=true
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local native=reqscript('internal/resident-contracts/adventure_economy_world')
local store=reqscript('internal/resident-contracts/living_realms_store')
local funds=reqscript('internal/resident-contracts/living_realms_funds')
local sales_rules=reqscript('internal/resident-contracts/living_realms_sales')
local quality=reqscript('internal/resident-contracts/living_realms_quality')

local releases={['0.4.0']=4,['0.5.0']=6,['0.5.1']=7}
local layouts={stocks=1,houses=2,money=2,routes=1,convoys=13,coin=1,
    savings=1,road_stretches=1,news_carried=1,news_dangers_noted=1}
local supplemental={savings=true,road_stretches=true,news_carried=true,news_dangers_noted=true}
local new_layouts={stocks=2,money=3,convoys=14}
local transfer_key='resident-contracts-handoff'
local goods_rules
local quality_goods
local default_quality_goods={anvils=true,picks=true,weapons=true,armour=true,ammunition=true,
    furniture=true,barrels=true,cloth=true,clothing=true,leather_goods=true,crafts=true,pottery=true}
local converted={
    bars={'BAR'}, anvils={'ANVIL'}, ammunition={'AMMO','ITEM_AMMO_BOLTS'},
    picks={'WEAPON','ITEM_WEAPON_PICK'}, weapons={'WEAPON'}, armour={'ARMOR'},
    ore={'BOULDER'}, coal={'BOULDER'},
}
local simple={
    WOOD='wood', BLOCKS='blocks', SKIN_TANNED='leather', CLOTH='cloth', MEAT='meat',
    CHEESE='cheese', CHAIR='furniture', TABLE='furniture', CABINET='furniture', BED='furniture',
    BIN='barrels', BARREL='barrels', THREAD='thread', PLANT_GROWTH='fruit', DRINK='drink',
    FISH='fish', FISH_RAW='fish', EGG='eggs', FOOD='meals',
}
local specials={AMMO='ammunition',BAR='bars',ANVIL='anvils',WEAPON='weapons',ARMOR='armour',
    HELM='armour',PANTS='armour',GLOVES='armour',SHOES='armour',SHIELD='armour'}

local function deep_copy(v)
    if type(v)~='table' then return v end
    local out={}
    for k,s in pairs(v) do out[k]=deep_copy(s) end
    return out
end

function installed()
    local ok,manager=pcall(require,'script-manager')
    if not ok then return false end
    for _,mod in ipairs(manager.get_active_mods()) do
        if mod.id=='living_realms' then return true end
    end
    return false
end

function available()
    local ok,manager=pcall(require,'script-manager')
    if not ok then return false end
    for _,mod in ipairs(manager.get_active_mods()) do
        if mod.id=='living_realms' then
            local release=releases[mod.version]
            if not release or release~=mod.numeric_version then return false,'unsupported-version:'..tostring(mod.version) end
            local settings,why=store.document('core',1)
            if not settings then return false,why,release end
            local switches=settings.data.modules or {}
            return settings.data.enabled~=false and switches.economy~=false and switches.logistics~=false,
                nil,release,settings.data
        end
    end
    return false
end

local function subtype(kind, token)
    local type_id=df.item_type[kind]
    local count=dfhack.items.getSubtypeCount(type_id)
    for i=0,count-1 do
        local raw=dfhack.items.getSubtypeDef(type_id,i)
        if raw and raw.id==token then return i end
    end
    return count>0 and 0 or -1
end

local function map_good(key)
    local type_id,sub,mt,mi=native.decode_good(key)
    if not type_id then return end
    local kind=df.item_type[type_id]
    if simple[kind] then return simple[kind] end
    local mat=dfhack.matinfo.decode(mt,mi)
    if not mat then return end
    if specials[kind]=='armour' and kind~='SHIELD' and sub>=0 then
        local def=dfhack.items.getSubtypeDef(type_id,sub)
        if def and def.armorlevel==0 then return 'clothing' end
    end
    if kind=='PLANT' and mat.plant then
        if mat.plant.flags.THREAD then return 'fibre' end
        if mat.plant.flags.MILL then return 'grain' end
        return 'crops'
    elseif kind=='POWDER_MISC' then
        if mat.material.powder_dye~=-1 then return 'dye' end
        if mat.material.flags.EDIBLE_COOKED then return 'flour' end
    elseif kind=='BOULDER' then
        if not mat.inorganic then return end
        local token=mat.inorganic.id
        if token=='COAL_BITUMINOUS' or token=='LIGNITE' then return 'coal:'..token end
        if #mat.inorganic.metal_ore.mat_index>0 then return 'ore:'..token end
        if mat.material.flags.IS_STONE then return 'stone' end
    elseif specials[kind] and mat.inorganic and mat.material.flags.IS_METAL then
        local name=specials[kind]
        if kind=='WEAPON' then
            local raw=dfhack.items.getSubtypeDef(type_id,sub)
            if raw and raw.id=='ITEM_WEAPON_PICK' then name='picks' end
        end
        return name..':'..mat.inorganic.id
    end
end

local mapped_goods={}
function to_living(key)
    if not key then return end
    if mapped_goods[key]==nil then mapped_goods[key]=map_good(key) or false end
    return mapped_goods[key] or nil
end

local function native_stock_key(key,town)
    local id,mat=key:match('^([^:]+):(.+)$')
    local spec=converted[id]
    if spec then
        local info=dfhack.matinfo.find('INORGANIC:'..mat)
        if not info then return end
        local number=spec[1]=='BAR' or spec[1]=='BOULDER' or spec[1]=='ANVIL'
        local sub=number and -1 or subtype(spec[1],spec[2])
        return native.good_key(spec[1],sub,info.type,info.index)
    end
    local best
    for good in pairs(town and town.goods or {}) do
        if to_living(good)==key and (not best or good<best) then best=good end
    end
    return best
end

function line_bears_quality(key)
    if not quality_goods then
        local ok,content=pcall(function()
            return reqscript('internal/living-realms/host').read_data_file('goods.json')
        end)
        if ok and type(content)=='table' and type(content.goods)=='table' then
            quality_goods={}
            for _,good in ipairs(content.goods) do quality_goods[good.id]=good.quality==true end
        else
            quality_goods=default_quality_goods
        end
    end
    return quality_goods[key:match('^[^:]+')]==true
end

local function stock_key(key,town,levels)
    if levels and not quality.same(levels,nil) and not line_bears_quality(key) then return end
    local good=native_stock_key(key,town)
    if good and to_living(good)==key then return good end
end

local function opening()
    return reqscript('internal/resident-contracts/living_realms_opening')
end

local function agreements()
    return reqscript('internal/resident-contracts/living_realms_contracts')
end

local function load(release,settings)
    local result={release=release}
    for name,layout in pairs(layouts) do
        local latest=release>=6 and new_layouts[name]
        if name=='convoys' and release==7 then latest=15 end
        -- The first 0.5 handoff can precede LR's own in-place migration.
        local rows,why=store.records(name,latest or layout,latest and layout or nil,release==7 and name=='convoys' and 14 or nil)
        if not rows then return nil,why end
        result[name]=rows
    end
    if release>=6 and (settings.switches or {}).quality~=false then
        local host=reqscript('internal/living-realms/host')
        local tuning=host.read_data_file('tuning.json')
        local content=host.read_data_file('goods.json')
        local quality=tuning and tuning.quality
        if not quality or type(quality.sale_seasons)~='number' or type(quality.spoiling_sale_seasons)~='number'
                or not content or type(content.goods)~='table' then return nil,'layout:sales-tuning' end
        if quality.sale_seasons+quality.spoiling_sale_seasons>0 then
            local sales,why=store.records('sales',1)
            if not sales then return nil,why end
            sales_rules.configure(quality,content.goods)
            result.sales=sales
        end
    end
    if release==7 then
        local ok,why=agreements().load(result)
        if not ok then return nil,why end
    end
    local counter,why=store.document('convoy_count',1)
    if not counter then return nil,why end
    result.counter=counter
    local deals,bad_deals=store.document('fort_deals',7)
    if not deals then return nil,bad_deals end
    result.fort_deals=deals
    result.clock=store.read('clock')
    if result.clock and not tonumber(result.clock) then return nil,'layout:clock' end
    return result
end

local function bases(saved)
    local result={clock=saved.clock or false,counter=saved.counter.raw or false,
        fort_deals=saved.fort_deals.raw or false}
    for name in pairs(layouts) do
        local records=saved[name]
        result[name]={raw=records.raw or false,rows=records.rows}
    end
    if saved.agreements then result.agreements=agreements().baseline(saved.agreements) end
    if saved.sales then result.sales={raw=saved.sales.raw or false,rows=saved.sales.rows} end
    return result
end

local function same_baseline(saved,old)
    if not old or old.clock~=(saved.clock or false) or old.counter~=(saved.counter.raw or false) or
            (old.fort_deals~=nil and old.fort_deals~=(saved.fort_deals.raw or false)) then return false end
    local function unchanged(book,base)
        if not base or (book.raw or false)~=base.raw then return false end
        for id,raw in pairs(book.rows) do
            if base.rows[id]~=raw then return false end
        end
        for id in pairs(base.rows) do
            if not book.rows[id] then return false end
        end
        return true
    end
    for name in pairs(layouts) do
        if (old[name] or not supplemental[name]) and not unchanged(saved[name],old[name]) then return false end
    end
    if old.agreements and not agreements().unchanged(saved.agreements,old.agreements,unchanged) then return false end
    if saved.sales and old.sales and not unchanged(saved.sales,old.sales) then return false end
    return true
end

local function add_town(state,id,now)
    if not id then return end
    return native.town(state,id,now)
end

local function import_sales(state,saved,now)
    local rows={}
    for id,raw in pairs(saved.sales and saved.sales.rows or {}) do
        local record=sales_rules.decode(raw)
        if not record then return nil,'layout:sales/'..id end
        rows[id]=record
        add_town(state,tonumber(id),now)
    end
    state.bridge.sales_enabled=saved.sales~=nil
    for id,town in pairs(state.towns) do
        town.lr_sales=saved.sales and (rows[id] or {at=now,lines={}}) or nil
        town.lr_sales_day=now
    end
    return true
end

local function replace_sales(changes,state,saved)
    if not saved.sales then return end
    local replacement={}
    for id,town in pairs(state.towns) do
        if town.lr_sales and town.lr_sales.changed then replacement[id]=sales_rules.encode(town.lr_sales) end
    end
    store.change_records(changes,saved.sales,replacement)
end

local function track_stock_quality(state,release)
    local tracked=release>=6
    state.bridge.stock_quality=tracked or nil
    for _,town in pairs(state.towns) do
        town.stock_levels=tracked and (town.stock_levels or {}) or nil
    end
end

local function import_stock(state,saved,now)
    track_stock_quality(state,saved.release)
    for id,raw in pairs(saved.stocks.rows) do
        local stock,levels=store.stocks(raw,saved.stocks.version)
        if not stock then return nil,'layout:stocks/'..id end
        local town=add_town(state,tonumber(id),now)
        if town then
            for good in pairs(town.stock) do
                if to_living(good) then
                    town.stock[good]=nil
                    if town.stock_levels then
                        town.stock_levels[good]=nil
                        if town.goods[good] then town.goods[good].quality=nil end
                    end
                end
            end
            for key,count in pairs(stock) do
                local good=stock_key(key,town,levels[key])
                if good then
                    town.stock[good]=count
                    local info=town.goods[good] or {base=native.base(good)}
                    town.goods[good]=info
                    if town.stock_levels then
                        town.stock_levels[good]=levels[key]
                        info.quality=quality.mean(levels[key],count)
                    end
                end
            end
        end
    end
    return true
end

local function import_funds(state,saved,now)
    local reserve,problem=funds.reserve(saved)
    if not reserve then return nil,problem end
    for id,raw in pairs(saved.money.rows) do
        local treasury,households=store.account(raw,saved.money.version)
        if not treasury then return nil,'layout:money/'..id end
        local town=add_town(state,tonumber(id),now)
        if town then
            town.households=households
            town.lr_reserve,town.reserved=nil,0
            if saved.houses.rows[id] then
                town.lr_treasury=treasury+((state.bridge.treasury_escrow or {})[id] or 0)
            else
                town.cash,town.lr_treasury=treasury+((state.bridge.escrow or {})[id] or 0),nil
            end
        end
    end
    local escrow=state.bridge.escrow or {}
    for id,raw in pairs(saved.houses.rows) do
        local coin=store.account(raw,saved.houses.version)
        if not coin then return nil,'layout:houses/'..id end
        local town=add_town(state,tonumber(id),now)
        if town then
            town.cash=coin+(escrow[id] or 0)
            town.lr_reserve,town.reserved=reserve[id] or 0,reserve[id] or 0
        end
    end
    return true
end

local function import_routes(state,saved,now)
    for id,raw in pairs(saved.routes.rows) do
        local r=store.decode_record(raw)
        if not r or not r.a or not r.b then return nil,'layout:routes/'..id end
        local a,b=add_town(state,r.a,now),add_town(state,r.b,now)
        if a and b then
            local distance=math.max(1,math.abs(a.x-b.x),math.abs(a.y-b.y))
            if not ledger.route(state,a.site,b.site) then
                ledger.route(state,a.site,b.site,{ticks=math.ceil(distance*0.7*ledger.DAY),
                    distance=distance,road=true,kind=r.kind,lr_id=id})
            end
        end
    end
    return true
end

local function outside_contract(id,convoy,saved)
    if convoy.leg~='out' and convoy.leg~='back' then return true end
    if not saved.houses.rows[tostring(convoy.house)] or saved.news_carried.rows[id] or
            saved.news_dangers_noted.rows[id] then return true end
    for _,field in ipairs({'pay','pay_way','buys','sells','sold','way_in','coming','wants',
            'stage','asked','packing','extras','laid','unlaid','leaving','handed','gain',
            'ordered','collects','sent','owing','sundries','hired','laden'}) do
        if convoy[field]~=nil then return true end
    end
    for _,house in pairs(saved.fort_deals.data.houses or {}) do
        for _,line in ipairs(house.road or {}) do
            if tostring(line.convoy)==id then return true end
        end
    end
    return false
end

local function decode_convoy(raw)
    local c=store.decode_record(raw)
    if not c or not c.house or not c.to or type(c.cargo)~='table' or not c.arrives or not c.left or
            type(c.days)~='number' or type(c.coin)~='number' or not quality.valid(c.levels,c.cargo) then return end
    if type(c.leaving)=='table' and not quality.valid(c.leaving.levels,c.leaving.goods) then return end
    for _,lot in ipairs(type(c.handed)=='table' and c.handed or {}) do
        if type(lot)=='table' and lot.levels~=nil and not quality.valid({lot=lot.levels},{lot=lot.units}) then
            return
        end
    end
    return c
end

local function import_convoys(state,saved,now)
    local prior={}
    for id,row in pairs(state.bridge.links or {}) do prior[id]=row end
    for key,s in pairs(state.shipments) do
        if s.lr_id then
            local id=tostring(s.lr_id)
            prior[id]=prior[id] or {id=s.id,members=s.members}
            state.shipments[key]=nil
        end
    end
    for id,raw in pairs(saved.convoys.rows) do
        local c=decode_convoy(raw)
        if not c then return nil,'layout:convoys/'..id end
        local home,dest=add_town(state,c.house,now),add_town(state,c.to,now)
        if home and dest then
            local waiting=outside_contract(id,c,saved)
            local cargo,goods,foreign={}, {}, {}
            local levels,foreign_levels={},{}
            for lrkey,count in pairs(c.cargo) do
                local given=c.levels and c.levels[lrkey]
                local good=stock_key(lrkey,home,given)
                if good then
                    cargo[good]=(cargo[good] or 0)+count
                    goods[good]={base=native.base(good)}
                    quality.merge(levels,good,given)
                else
                    foreign[lrkey]=count
                    quality.merge(foreign_levels,lrkey,given)
                end
            end
            local previous=prior[id]
            local key=previous and previous.id or ledger.number(state)
            local staying=c.leg=='fort' or previous and previous.phase=='staying' and c.leg=='out'
                and c.left==previous.left and c.arrives==previous.at
            local food_keys={}
            for lrkey in pairs(c.food or {}) do food_keys[lrkey]=stock_key(lrkey,home) end
            local members={}
            for _,member in ipairs(previous and previous.members or {}) do
                if native.living(member) then members[#members+1]=member end
            end
            state.shipments[tostring(key)]={
                id=key,lr_id=tonumber(id),kind='caravan',source=c.house,dest=c.to,
                bridge_wait=waiting or nil,phase=staying and 'staying' or c.leg=='back' and 'returning' or 'outbound',
                site=staying and c.to or nil,left=c.left,at=c.arrives,arrival=staying and
                    (previous and previous.arrival or c.left) or nil,
                ticks=math.max(1,math.ceil(c.days*ledger.DAY)),way=deep_copy(c.way),
                members=members,cargo=cargo,goods=goods,foreign_cargo=foreign,cash=c.coin,
                cargo_levels=saved.release>=6 and levels or nil,foreign_levels=next(foreign_levels) and foreign_levels or nil,
                lr_food=deep_copy(c.food or {}),lr_food_keys=food_keys,manifest={people=deep_copy(c.people or {}),
                    animals=deep_copy(c.animals or {}),porters=c.porters,guards=c.guards,wagons=c.wagons,
                    strikes=deep_copy(c.struck or {})},
            }
            local route=ledger.route(state,c.house,c.to)
            if not route or not route.way then
                ledger.route(state,c.house,c.to,{ticks=math.max(1,math.ceil(c.days*ledger.DAY)),
                    distance=math.max(1,#(c.way or {})/2-1),kind='living-realms-route',way=c.way,way_from=c.house})
            end
        end
    end
    return true
end

local function refresh_convoy_contracts(state,saved)
    for id in pairs(state.bridge.finished_convoys or {}) do
        local row=decode_convoy(saved.convoys.rows[id])
        if not row then return nil,'layout:convoys/'..id end
        if outside_contract(id,row,saved) then return nil,'legacy-convoy-obligation:'..id end
        state.bridge.finished_convoys[id]=row.house
    end
    for _,shipment in pairs(state.shipments) do
        local id=shipment.lr_id and tostring(shipment.lr_id)
        if id then
            local row=decode_convoy(saved.convoys.rows[id])
            if not row then return nil,'layout:convoys/'..id end
            local waiting=outside_contract(id,row,saved)
            if waiting and not shipment.bridge_wait and
                    (shipment.physical_ever or shipment.physicalized or shipment.last_market or
                    shipment.left~=row.left or shipment.at~=row.arrives or shipment.cash~=row.coin) then
                return nil,'legacy-convoy-obligation:'..id
            end
            shipment.bridge_wait=waiting or nil
        end
    end
    return true
end

local function update_legacy_snapshot(state,saved)
    local handoff=state.bridge
    if (handoff.release or 4)>saved.release then return nil,'living-realms-release-downgrade' end
    local convoy_ok,convoy_reason=refresh_convoy_contracts(state,saved)
    if not convoy_ok then return nil,convoy_reason end
    if saved.release>=6 and (handoff.release or 4)<6 then
        -- A 0.4 adventure owns its current goods and money. Keep its progress
        -- and begin tracking the new fields from that handoff date.
        for _,shipment in pairs(state.shipments) do
            if shipment.kind=='caravan' then shipment.cargo_levels=shipment.cargo_levels or {} end
        end
        handoff.stock_quality=true
    end
    handoff.release=saved.release
    if (handoff.sales_enabled==true)~=(saved.sales~=nil) then
        local ok,why=import_sales(state,saved,state.clock)
        if not ok then return nil,why end
        handoff.baseline.sales=saved.sales and {raw=saved.sales.raw or false,rows=saved.sales.rows} or nil
    end
    track_stock_quality(state,saved.release)
    if saved.agreements and not handoff.baseline.agreements then
        agreements().import(state,saved,state.clock,stock_key,add_town)
        handoff.baseline.agreements=agreements().baseline(saved.agreements)
    end
    if state.bridge.baseline.savings then return true end
    local reserve,why=funds.reserve(saved)
    if not reserve then return nil,why end
    for id,raw in pairs(saved.money.rows) do
        local town=state.towns[id]
        if town then
            local treasury,households=store.account(raw)
            town.households=households
            if saved.houses.rows[id] then town.lr_treasury=treasury end
        end
    end
    for id in pairs(saved.houses.rows) do
        local town=state.towns[id]
        if town then town.lr_reserve,town.reserved=reserve[id] or 0,reserve[id] or 0 end
    end
    state.bridge.baseline=bases(saved)
    return true
end

function enter_adventure(state,now)
    local enabled,other_version,release,settings=available()
    if not enabled then
        if other_version then
            state.bridge.problem=other_version
            if release or state.bridge.owner=='adventure' then return nil,other_version end
        end
        return true
    end
    local recovered,problem=store.recover()
    if not recovered then return nil,problem end
    local saved,reason=load(release,settings)
    if not saved then return nil,reason end
    local handoff=state.bridge
    if not saved.clock then
        if release~=7 then return true end
        if not opening().empty(saved,store.read(transfer_key)) then return nil,'living-realms-clock-missing' end
        if handoff.owner=='adventure' then
            if not handoff.first_start or not same_baseline(saved,handoff.baseline) then return nil,'living-realms-state-changed' end
            return true
        end
        if handoff.owner then return nil,'living-realms-clock-missing' end
        local candidate=deep_copy(state)
        candidate.bridge={version=1,owner='adventure',release=7,stock_quality=true,
            first_start=true,baseline=bases(saved),settled_cargo={},settled_levels={},finished_convoys={},
            serial=(handoff.serial or 0)+1}
        track_stock_quality(candidate,release)
        import_sales(candidate,saved,now)
        return candidate
    end
    if handoff.owner=='adventure' and (not handoff.pending or store.read(transfer_key)~=handoff.pending) then
        if not same_baseline(saved,handoff.baseline) then return nil,'living-realms-state-changed' end
        local updated,why=update_legacy_snapshot(state,saved)
        if updated then handoff.problem=nil end
        return updated,why
    end
    local candidate=deep_copy(state)
    if handoff.pending and store.read(transfer_key)==handoff.pending then
        local links={}
        for key,row in pairs(handoff.transferred or {}) do
            candidate.shipments[key]=nil
            if type(row)=='table' then links[tostring(row.lr_id)]=row end
        end
        candidate.bridge.links=links
        candidate.bridge.opening=candidate.bridge.pending_opening or candidate.bridge.opening
        candidate.bridge.escrow=candidate.bridge.pending_escrow
        candidate.bridge.treasury_escrow=candidate.bridge.pending_treasury_escrow
        if candidate.bridge.pending_agreements then agreements().committed(candidate,candidate.bridge.pending_agreements) end
    end
    local tick=math.max(candidate.clock,now,tonumber(saved.clock))
    local ok
    for _,reader in ipairs({import_stock,import_funds,import_routes,import_convoys,import_sales}) do
        ok,reason=reader(candidate,saved,tick)
        if not ok then return nil,reason end
    end
    if saved.agreements then agreements().import(candidate,saved,tick,stock_key,add_town) end
    candidate.clock,candidate.next_day=tick,tick+ledger.DAY
    for _,town in pairs(candidate.towns) do town.last=tick-(town.site%7)*ledger.DAY end
    candidate.bridge={version=1,owner='adventure',release=release,stock_quality=release>=6 or nil,
        sales_enabled=saved.sales~=nil,baseline=bases(saved),links=candidate.bridge.links,opening=candidate.bridge.opening,
        coin_residual=handoff.coin_residual,settled_cargo={},settled_levels={},finished_convoys={},serial=(handoff.serial or 0)+1}
    return candidate
end

local function replace_stocks(changes,state,saved,fort_site)
    local replacement={}
    local layout=saved.stocks.version
    for id,town in pairs(state.towns) do
        local pending=(state.bridge.opening or {})[id]
        if town.site~=fort_site and (saved.stocks.rows[id] or not (pending and pending.stock)) then
            local raw=saved.stocks.rows[id]
            local before,before_levels={},{}
            if raw then
                before,before_levels=store.stocks(raw,saved.stocks.version)
                if not before then return nil,'layout:stocks/'..id end
            end
            local stock,levels={},{}
            for key,count in pairs(before) do
                if count==0 or not stock_key(key,town,before_levels[key]) then
                    stock[key],levels[key]=count,before_levels[key]
                    if levels[key] then levels[key]=deep_copy(levels[key]) end
                end
            end
            for good,count in pairs(town.stock) do
                local key=to_living(good)
                if key and count>0 then
                    stock[key]=(stock[key] or 0)+count
                    local vector=town.stock_levels and town.stock_levels[good]
                    if saved.release>=6 and vector and line_bears_quality(key) then
                        quality.merge(levels,key,vector)
                    end
                end
            end
            local settled=(state.bridge.settled_levels or {})[id]
            for key,count in pairs((state.bridge.settled_cargo or {})[id] or {}) do
                stock[key]=(stock[key] or 0)+count
                if saved.release>=6 then quality.merge(levels,key,settled and settled[key]) end
            end
            local changed=false
            for key,count in pairs(stock) do
                if count~=(before[key] or 0) or not quality.same(levels[key],before_levels[key]) then
                    changed=true;break
                end
            end
            for key,count in pairs(before) do
                if not stock[key] and count>0 then changed=true;break end
            end
            if changed then
                if next(levels) then layout=2 end
                replacement[id]=store.encode_stocks(stock,levels)
            end
        end
    end
    store.change_records(changes,saved.stocks,replacement,layout)
    return true
end

local function replace_funds(changes,state,saved,escrow,treasury_escrow)
    for _,name in ipairs({'houses','money'}) do
        local book=saved[name]
        local replacement={}
        for id,raw in pairs(book.rows) do
            local town=state.towns[id]
            if town then
                local a,b,_,_,suffix=store.account(raw,book.version)
                if not a then return nil,'layout:'..name..'/'..id end
                local first,second=town.cash-(escrow[id] or 0),b
                if name=='money' then
                    first,second=town.lr_treasury and (town.lr_treasury-(treasury_escrow[id] or 0)) or first,town.households or b
                end
                if math.abs(first-a)>1e-12 or math.abs(second-b)>1e-12 then
                    replacement[id]=store.number_text(first)..' '..store.number_text(second)..' '..suffix
                end
            end
        end
        store.change_records(changes,book,replacement)
    end
    return true
end

local function replace_routes(changes,state,saved)
    local replacements={}
    for _,route in pairs(state.routes) do
        local id=('%d-%d'):format(route.a,route.b)
        if route.road and not saved.routes.rows[id] then
            replacements[id]=store.encode_record({a=route.a,b=route.b,kind=route.kind,
                built=state.clock//403200,builder=state.towns[tostring(route.a)].civ})
        end
    end
    store.change_records(changes,saved.routes,replacements)
end

local function lr_cargo(s,with_quality)
    local cargo=deep_copy(s.foreign_cargo or {})
    local levels=with_quality and deep_copy(s.foreign_levels or {}) or nil
    for good,count in pairs(s.cargo) do
        if count>0 then
            local key=to_living(good)
            if not key then return nil,good end
            cargo[key]=(cargo[key] or 0)+count
            if levels and line_bears_quality(key) then
                quality.merge(levels,key,s.cargo_levels and s.cargo_levels[good])
            end
        end
    end
    return cargo,levels and next(levels) and levels or nil
end

local function same_amounts(a,b)
    for key,amount in pairs(a or {}) do
        if amount~=(b and b[key] or 0) then return false end
    end
    for key,amount in pairs(b or {}) do
        if amount~=(a and a[key] or 0) then return false end
    end
    return true
end

local function same_levels(a,b)
    for key,vector in pairs(a or {}) do
        if not quality.same(vector,b and b[key]) then return false end
    end
    for key,vector in pairs(b or {}) do
        if not quality.same(vector,a and a[key]) then return false end
    end
    return true
end

local function fresh_convoy(state,s)
    local route=ledger.route(state,s.source,s.dest)
    if not route or not route.way or not s.members[1] or #route.way<4 then return end
    local people={}
    for _,id in ipairs(s.members) do
        local figure=df.historical_figure.find(id)
        local raw=figure and df.creature_raw.find(figure.race)
        if not raw then return end
        people[raw.creature_id]=(people[raw.creature_id] or 0)+1
    end
    local way=route.way
    if route.way_from~=s.source then
        way={}
        for i=#route.way-1,1,-2 do
            way[#way+1]=route.way[i]
            way[#way+1]=route.way[i+1]
        end
    end
    local food={}
    for key,count in pairs(s.rations or {}) do
        local line=to_living(key)
        if line then food[line]=(food[line] or 0)+count end
    end
    return {house=s.source,to=s.dest,days=s.ticks/ledger.DAY,way=way,capacity=15000,
        people=people,animals={},food=food,porters=1,guards=#s.members-1,wagons=0}
end

local function link_convoy(s,id,c)
    return {id=s.id,lr_id=id,phase=s.phase,left=c.left,at=c.arrives,arrival=s.arrival,members=s.members}
end

local function replace_convoys(changes,state,saved)
    local replacements,transferred={},{}
    local last=saved.counter.data.last or 0
    local with_quality=saved.release>=6
    local version=saved.convoys.version
    local existing={}
    for _,s in pairs(state.shipments) do
        if s.lr_id then
            local id=tostring(s.lr_id)
            if not saved.convoys.rows[id] then return nil,'missing-record:convoys/'..id end
            if s.physicalized then return nil,'living-realms-convoy-in-inventory:'..id end
            existing[id]=s
        end
    end
    for id,raw in pairs(saved.convoys.rows) do
        local s=existing[id]
        if not s then
            if state.bridge.finished_convoys[id] then replacements[id]=false end
        elseif not s.bridge_wait then
            local c=decode_convoy(raw)
            if not c then return nil,'layout:convoys/'..id end
            local cargo,levels=lr_cargo(s,with_quality)
            if not cargo then return nil,'living-realms-convoy-unmapped-good:'..id..'/'..levels end
            local leg,left=s.phase=='outbound' and 'out' or 'back',s.left
            if s.phase=='staying' then
                leg,left='out',s.arrival-s.ticks
            end
            local food=s.lr_food or c.food
            if c.leg~=leg or c.left~=left or c.arrives~=s.at or c.coin~=s.cash or
                    not same_amounts(c.cargo,cargo) or not same_amounts(c.food,food) or not same_levels(c.levels,levels) then
                c.leg,c.left,c.arrives,c.coin=leg,left,s.at,s.cash
                c.cargo,c.food,c.levels=cargo,food,levels
                if levels then version=math.max(version,14) end
                replacements[id]=store.encode_record(c)
            end
            transferred[tostring(s.id)]=link_convoy(s,tonumber(id),c)
        end
    end
    for _,s in ipairs(reqscript('internal/resident-contracts/adventure_economy_traffic').list(state)) do
        if s.kind=='caravan' and not s.lr_id and not s.physicalized and not s.consignment_id then
            local c=fresh_convoy(state,s)
            local cargo,levels=lr_cargo(s,with_quality)
            if c and cargo and saved.houses.rows[tostring(s.source)] then
                repeat last=last+1 until not saved.convoys.rows[tostring(last)]
                c.cargo,c.levels,c.coin=cargo,levels,s.cash
                c.leg=s.phase=='returning' and 'back' or 'out'
                c.left,c.arrives=s.left,s.at
                if s.phase=='staying' then c.left=s.arrival-s.ticks end
                if levels then version=math.max(version,14) end
                replacements[tostring(last)]=store.encode_record(c)
                transferred[tostring(s.id)]=link_convoy(s,last,c)
            end
        end
    end
    store.change_records(changes,saved.convoys,replacements,version)
    if last~=(saved.counter.data.last or 0) then
        store.change(changes,'convoy_count',saved.counter.raw,store.encode_record({version=1,data={last=last}}))
    end
    return transferred
end

function enter_fortress(state,fort_site,save)
    local enabled,other_version,release,settings=available()
    if not enabled then
        if other_version then return nil,other_version end
        return true
    end
    local recovered,reason=store.recover()
    if not recovered then return nil,reason end
    local handoff=state.bridge
    if handoff.owner~='adventure' then
        if handoff.opening then opening().mount(handoff.opening) end
        return true
    end
    local marker=transfer_key..'/'..handoff.serial
    if handoff.pending and store.read(transfer_key)==handoff.pending then
        local links={}
        for key,row in pairs(handoff.transferred or {}) do
            state.shipments[key]=nil
            if type(row)=='table' then links[tostring(row.lr_id)]=row end
        end
        if handoff.pending_agreements then agreements().committed(state,handoff.pending_agreements) end
        handoff.pending_agreements=nil
        handoff.treasury_escrow,handoff.pending_treasury_escrow=handoff.pending_treasury_escrow,nil
        handoff.links=links
        handoff.opening=handoff.pending_opening or handoff.opening
        handoff.pending_opening,handoff.first_start=nil,nil
        if handoff.opening then opening().mount(handoff.opening) end
        handoff.escrow,handoff.pending_escrow=handoff.pending_escrow,nil
        handoff.owner,handoff.baseline,handoff.pending,handoff.transferred='fortress',nil,nil,nil
        handoff.problem=nil
        save()
        return true
    end
    local saved,problem=load(release,settings)
    if not saved then return nil,problem end
    if not same_baseline(saved,handoff.baseline) then return nil,'living-realms-state-changed' end
    local upgraded,why=update_legacy_snapshot(state,saved)
    if not upgraded then return nil,why end
    local changes={}
    local outgoing=state
    local marks,initial,views
    if handoff.first_start or handoff.opening then
        initial,views=opening().plan(state,saved,fort_site,to_living,handoff.opening)
    end
    if saved.agreements then
        marks,problem=agreements().export(changes,state,views or saved,to_living,fort_site)
        if not marks then return nil,problem end
        if next(marks) then
            outgoing=deep_copy(state)
            agreements().committed(outgoing,marks)
            if initial then initial,views=opening().plan(outgoing,saved,fort_site,to_living,handoff.opening) end
        end
    end
    local ok
    if not handoff.first_start then
        ok,problem=replace_stocks(changes,outgoing,saved,fort_site)
        if not ok then return nil,problem end
    end
    local escrow,treasury_escrow={},{}
    for id,town in pairs(outgoing.towns) do
        local held=(town.freight_reserved or 0)+(town.contract_reserved or 0)
        if ((views or saved).houses.rows[id] or (views or saved).money.rows[id]) and held>0 then escrow[id]=held end
        if town.lr_treasury and (town.contract_treasury_reserved or 0)>0 then
            treasury_escrow[id]=town.contract_treasury_reserved
        end
    end
    ok,problem=replace_funds(changes,outgoing,saved,escrow,treasury_escrow)
    if not ok then return nil,problem end
    replace_sales(changes,state,saved)
    replace_routes(changes,state,saved)
    local transferred
    transferred,problem=replace_convoys(changes,state,views or saved)
    if not transferred then return nil,problem end
    ok,problem=funds.update(changes,outgoing,saved,escrow,treasury_escrow)
    if outgoing~=state then state.bridge.coin_residual=outgoing.bridge.coin_residual end
    if not ok then return nil,problem end
    store.change(changes,'clock',saved.clock,tostring(math.max(state.clock,tonumber(saved.clock) or 0)))
    store.change(changes,transfer_key,store.read(transfer_key),marker)
    handoff.pending,handoff.transferred=marker,transferred
    handoff.pending_opening=initial
    handoff.pending_escrow,handoff.pending_treasury_escrow,handoff.pending_agreements=escrow,treasury_escrow,marks
    save()
    ok,problem=store.write(changes)
    if not ok then return nil,problem end
    return enter_fortress(state,fort_site,save)
end

-- Reuse the installed release's commodity definitions without starting its
-- scheduler in Adventure. Unknown lines and existing danger records stay
-- intact; this engine accounts for spoilage without creating native deaths.
function travel_loss(shipment,days)
    if not shipment.lr_id or days<=0 then return end
    if goods_rules==nil then
        local ok,host=pcall(reqscript,'internal/living-realms/host')
        local content=ok and host.read_data_file('goods.json')
        local tuning=ok and host.read_data_file('tuning.json')
        if not content or not tuning then goods_rules=false;return end
        goods_rules={kinds={},holds=tuning.works.container_holds,slow=tuning.works.container_slows_spoiling}
        for _,good in ipairs(content.goods) do goods_rules.kinds[good.id]=good end
    end
    if not goods_rules then return end
    local loads={}
    local projected={}
    for _,row in pairs(shipment.physicalized and shipment.projection and shipment.projection.shelf or {}) do
        local grades=projected[row.good] or {}
        local grade=row.quality or 0
        grades[grade]=(grades[grade] or 0)+row.count
        projected[row.good]=grades
    end
    local containers=0
    local function collect(amounts,conversion,levels,food,physical)
        for key,count in pairs(amounts or {}) do
            local line=conversion(key)
            local profile=line and goods_rules.kinds[line:match('^[^:]+')]
            if profile then
                if profile.container and not food then containers=containers+count end
                if profile.spoils_half_in_days and count>0 then
                    loads[#loads+1]={amounts=amounts,key=key,half=profile.spoils_half_in_days,
                        levels=levels,food=food,physical=physical and physical[key]}
                end
            end
        end
    end
    local function identity(key) return key end
    collect(shipment.cargo,to_living,shipment.cargo_levels,nil,projected)
    collect(shipment.foreign_cargo,identity,shipment.foreign_levels)
    collect(shipment.lr_food,identity,nil,true)
    local room=containers*goods_rules.holds
    table.sort(loads,function(a,b)
        if a.half~=b.half then return a.half<b.half end
        return a.key<b.key
    end)
    for _,row in ipairs(loads) do
        local count=row.amounts[row.key]
        local protected,loss_levels=0,nil
        -- A materialized lot can spoil in native inventory. Keep those
        -- units out of the abstract loss so the same stack remains tradable.
        if row.physical then
            if row.levels then
                loss_levels={0,0,0,0,0}
                local grades=row.levels[row.key]
                for grade=0,5 do
                    local held=quality.units(grades,count,grade)
                    local native=math.min(held,row.physical[grade] or 0)
                    protected=protected+native
                    if grade>0 then loss_levels[grade]=held-native end
                end
            else
                for _,units in pairs(row.physical) do protected=protected+units end
            end
        end
        local available=math.max(0,count-protected)
        local covered=row.food and 0 or math.min(available,room)
        room=room-covered
        local loss=(available-covered)*(1-0.5^(days/row.half))
            +covered*(1-0.5^(days/(row.half*goods_rules.slow)))
        if loss_levels and available>0 then
            for grade=1,5 do loss_levels[grade]=loss_levels[grade]*(loss/available) end
        end
        shipment.spoiled=(shipment.spoiled or 0)+loss
        if row.levels then quality.adjust(row.levels,row.key,count,-loss,loss_levels) end
        row.amounts[row.key]=count-loss
    end
end

-- Estimate one unprotected consignment using the release's own spoilage curve.
-- Standalone travel uses a seven-day half-life for fresh food.
function consignment_yield(good,ticks)
    local days=ticks/ledger.DAY
    local sample={lr_id=-1,cargo={[good]=1}}
    travel_loss(sample,days)
    if goods_rules and to_living(good) then return sample.cargo[good] or 0 end
    local kind=good:match('^[^:]+')
    local fresh=kind=='MEAT' or kind=='FISH' or kind=='PLANT_GROWTH'
    return fresh and 0.5^(days/7) or 1
end

function reset()
    opening().finish()
    sales_rules.configure()
    mapped_goods={}
    goods_rules=nil
    quality_goods=nil
end
