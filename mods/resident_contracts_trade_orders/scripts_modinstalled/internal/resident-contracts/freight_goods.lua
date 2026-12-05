-- Transfer only whole, representable world stock into the native item economy.
--@ module=true
local economy=reqscript('internal/resident-contracts/adventure_economy')
local trade=reqscript('internal/resident-contracts/trade')
local custody=reqscript('internal/resident-contracts/freight_custody')
local animals=reqscript('internal/resident-contracts/freight_animals')
local policy=reqscript('internal/resident-contracts/trade_policy')
local grades=reqscript('internal/resident-contracts/living_realms_quality')
local physical={BAR=true,WOOD=true,BLOCKS=true,BOULDER=true,CLOTH=true,THREAD=true,SKIN_TANNED=true,
    ROUGH=true,SMALLGEM=true,WEAPON=true,ARMOR=true,PANTS=true,SHOES=true,HELM=true,GLOVES=true,
    SHIELD=true,ANVIL=true,AMMO=true,CHAIR=true,TABLE=true,BED=true,DOOR=true,BOX=true,TOOL=true,
    GOBLET=true,AMULET=true,BRACELET=true,RING=true,CROWN=true,SCEPTER=true,EARRING=true,FIGURINE=true,
    BUCKET=true,TOY=true,MEAT=true,FISH=true,PLANT=true,SEEDS=true,TANNED_HIDE=true,
    BACKPACK=true,QUIVER=true,CABINET=true,BIN=true,BARREL=true}
local function spec(good)
    local typ,sub,mt,mi=economy.decode_good(good)
    if not typ or not physical[df.item_type[typ]] or not dfhack.matinfo.decode(mt,mi) then return end
    if dfhack.items.getSubtypeCount(typ)>0 and (sub<0 or not dfhack.items.getSubtypeDef(typ,sub)) then return end
    return {type=typ,sub=sub,mt=mt,mi=mi,count=1,system=2}
end

function can_supply(good)
    return spec(good)~=nil
end

function label(good)
    local typ,sub,mt,mi=economy.decode_good(good)
    if not typ then return good end
    local mat=dfhack.matinfo.decode(mt,mi)
    local def=sub>=0 and dfhack.items.getSubtypeDef(typ,sub)
    local name=dfhack.df2utf(def and def.name or df.item_type.attrs[typ].caption or df.item_type[typ])
    if not mat then return name end
    local material=dfhack.df2utf(mat:toString())
    if material:lower()==name:lower() or material:lower():sub(-#name-1)==' '..name:lower() then return material end
    return material..' '..name
end

local function remove_all(items)
    local removed=true
    for _,item in ipairs(items) do
        if not item.flags.removed and not item.flags.garbage_collect then
            dfhack.items.setOwner(item,nil)
            if not dfhack.items.remove(item) then removed=false end
        end
    end
    return removed
end

-- All outputs start from an already funded world ledger. A paired native
-- product can contain more new items than the manifest requests.
local function make_lot(issuer,owner,row,pos_items)
    local recipe=assert(spec(row.good),'These goods cannot be set out here.')
    recipe.quality=row.quality or 0
    recipe.dimension=row.dimension
    local remaining=row.count
    while remaining>0 do
        local batch=trade.produce(issuer,recipe,row.maker or issuer.hist_figure_id,owner)
        local start=#pos_items
        for _,item in ipairs(batch) do pos_items[#pos_items+1]=item end
        for _,item in ipairs(batch) do
            if remaining==0 then
                dfhack.items.setOwner(item,nil)
                assert(dfhack.items.remove(item),'Could not release the surplus output.')
            else
                local count=item:getStackSize()
                if count>remaining then
                    count=remaining
                    item:setStackSize(count)
                end
                remaining=remaining-count
            end
        end
        for i=#pos_items,start+1,-1 do
            if pos_items[i].flags.removed or pos_items[i].flags.garbage_collect then table.remove(pos_items,i) end
        end
    end
end

-- The order already removed these fungible units from its supplier's ledger.
-- Never use this path for native shelf items or player consignments.
function public_order_lot(keeper,good,count,quality)
    local made={}
    local typ=economy.decode_good(good)
    local dimension=({BAR=150,CLOTH=10000,THREAD=15000})[df.item_type[typ]]
    if dimension then
        local r=spec(good)
        r.quality,r.stack,r.dimension=quality,count,dimension
        local ok,items=pcall(trade.produce,keeper,r,-1,keeper)
        if ok then return items end
        return nil,items
    end
    local ok,err=pcall(make_lot,keeper,keeper,{good=good,count=count,quality=quality,
        dimension=dimension,maker=-1},made)
    if not ok then
        remove_all(made)
        return nil,err
    end
    return made
end

-- Make change for each article independently so even an empty purse can pay
-- each named shop, in any order, one item at a time.
local function shopping_coins(mint,amount,bill)
    local stacks,by_batch={},{}
    local total=0
    local function allocate(value,count)
        if value==0 then return true end
        local change=trade.reward_coins(mint,value,true)
        if not change then return false end
        total=total+value*count
        for _,coin in ipairs(change) do
            local stack=by_batch[coin.batch]
            if stack then
                stack.stack=stack.stack+coin.stack*count
            else
                coin.stack=coin.stack*count
                by_batch[coin.batch]=coin
                stacks[#stacks+1]=coin
            end
        end
        return true
    end
    for _,row in ipairs(bill.rows) do
        if not allocate(row.unit_price,row.count) then return end
    end
    if total~=bill.purchase_budget or not allocate(bill.source_fee,1) or total~=amount then return end
    return stacks
end

local function coin_plan(issuer,amount,civ_id,bill)
    local mint=civ_id and {civ_id=civ_id} or issuer
    if type(bill)=='table' and bill.procurement then return shopping_coins(mint,amount,bill) end
    return trade.reward_coins(mint,amount,civ_id~=nil)
end

local function issue_coins(issuer,actor,coins)
    local paid={}
    local ok,problem=pcall(function()
        for _,r in ipairs(coins) do
            r.system=2
            local stack=trade.produce(actor,r,issuer.hist_figure_id,actor)
            for _,item in ipairs(stack) do paid[#paid+1]=item end
            assert(#stack==1,'A coin stack could not be issued.')
        end
    end)
    if not ok then return nil,problem,paid end
    return paid
end

function disburse(issuer,actor,amount,civ_id,bill)
    if amount==0 then return {} end
    local coins=coin_plan(issuer,amount,civ_id,bill)
    if not coins then return end
    local paid,problem,partial=issue_coins(issuer,actor,coins)
    if partial then
        if not remove_all(partial) then dfhack.printerr('Trade & Orders could not reclaim a failed payment: '..tostring(problem)) end
        return
    end
    return paid
end

local function purse_log(site,npc,mint,face,requested,issued,refund,before,after,reason)
    local line=('Trade & Orders market purse: site=%d merchant=%d mint=%s denomination=%s requested=%d issued=%d refund=%d balance=%.9g->%.9g result=%s')
        :format(site.id,npc.hist_figure_id,tostring(mint),tostring(face),requested,issued,refund,before,after,reason)
    if reason=='paid' then print(line) else dfhack.printerr(line) end
end

function fund_purse(npc,site,requested)
    local before=economy.balance(site.id)
    local mint,face=economy.currency(site.id)
    local amount=face and requested//face*face or 0
    local ok,coins=pcall(function()
        if mint and amount>0 then return coin_plan(npc,amount,mint) end
    end)
    if not ok or not coins then
        purse_log(site,npc,mint,face,requested,0,0,before,before,ok and 'no exact minted change' or tostring(coins))
        return
    end
    if not economy.funds(site.id,-amount) then
        purse_log(site,npc,mint,face,requested,0,0,before,economy.balance(site.id),'insufficient funds')
        return
    end
    local paid,problem,partial=issue_coins(npc,npc,coins)
    if paid then
        purse_log(site,npc,mint,face,requested,amount,0,before,economy.balance(site.id),'paid')
        return paid
    end
    local reclaimed=remove_all(partial)
    local issued=0
    if not reclaimed then
        for _,item in ipairs(partial) do
            if not (item.flags.removed or item.flags.garbage_collect) then
                local value=trade.recognized_coin(npc,item,mint)
                issued=issued+(value or 0)*item:getStackSize()
            end
        end
    end
    local refund=math.max(0,amount-issued)
    if refund>0 then economy.funds(site.id,refund) end
    purse_log(site,npc,mint,face,requested,issued,refund,before,economy.balance(site.id),tostring(problem))
end

local function shelf_of(npc)
    local shelves=custody.book().shelves
    local id=tostring(npc.hist_figure_id)
    shelves[id]=shelves[id] or {}
    return shelves[id]
end

local function add_graded_lot(seller,site,key,quantity,grade,levels)
    local made={}
    if not economy.stock(site.id,key,-quantity,levels) then return end
    local ok=pcall(make_lot,seller,seller,{good=key,count=quantity,quality=grade},made)
    if not ok then
        remove_all(made)
        economy.stock(site.id,key,quantity,levels)
        return
    end
    local shelf=shelf_of(seller)
    for _,it in ipairs(made) do
        shelf[tostring(it.id)]={good=key,count=it:getStackSize(),site=site.id}
        economy.set_shelf(site.id,it.id,key,it:getStackSize(),dfhack.items.getValue(it)/it:getStackSize())
    end
    custody.save()
    return true
end

local function add_lot(seller,site,town,key,quantity)
    if not town.stock_levels then return add_graded_lot(seller,site,key,quantity) end
    for grade=5,0,-1 do
        local held=town.stock[key] or 0
        local units=math.min(quantity,math.floor(grades.units(town.stock_levels[key],held,grade)))
        if units>0 and add_graded_lot(seller,site,key,units,grade,grades.for_grade(grade,units)) then
            quantity=quantity-units
            if quantity==0 then return end
        end
    end
end

local function held(item)
    local top=item
    while top do
        local unit=dfhack.items.getHolderUnit(top)
        if unit then return unit end
        top=dfhack.items.getContainer(top)
    end
end

local function cart_recipe(town)
    local tool=df.item_type.TOOL
    local sub
    for i=0,dfhack.items.getSubtypeCount(tool)-1 do
        local raw=dfhack.items.getSubtypeDef(tool,i)
        if raw and raw.id=='ITEM_TOOL_WHEELBARROW' then sub=i;break end
    end
    if not sub then return end
    local choices={}
    for key,n in pairs(town.stock) do
        local typ=economy.decode_good(key)
        if typ==df.item_type.WOOD and n>=1 then choices[#choices+1]=key end
    end
    table.sort(choices)
    if not choices[1] then return end
    local _,_,mt,mi=economy.decode_good(choices[1])
    return choices[1],economy.good_key(tool,sub,mt,mi)
end

local food={MEAT=true,FISH=true,FISH_RAW=true,PLANT=true,PLANT_GROWTH=true,SEEDS=true,CHEESE=true,FOOD=true,DRINK=true,EGG=true}
local clothing={ARMOR=true,PANTS=true,HELM=true,GLOVES=true,SHOES=true}
local furniture={CHAIR=true,TABLE=true,BED=true,DOOR=true,BOX=true,CABINET=true,BARREL=true,BIN=true}
local crafts={GOBLET=true,AMULET=true,BRACELET=true,RING=true,CROWN=true,SCEPTER=true,EARRING=true,FIGURINE=true}
function shop_carries(role,key)
    if not role or role=='GeneralImports' or role=='ImportedGoodsMarket' then return true end
    local typ,_,mt,mi=economy.decode_good(key)
    local kind=typ and df.item_type[typ]
    if not kind then return false end
    if role=='FoodImports' or role=='ImportedFoodMarket' then return food[kind] end
    if role=='MeatMarket' then return kind=='MEAT' or kind=='FISH' or kind=='FISH_RAW' end
    if role=='FruitAndVegetableMarket' then return kind=='PLANT' or kind=='PLANT_GROWTH' end
    if role=='CheeseMarket' then return kind=='CHEESE' end
    if role=='ProcessedGoodsMarket' then return kind=='FOOD' or kind=='DRINK' end
    if role=='ClothingImports' or role=='ImportedClothingMarket' then return clothing[kind] end
    if role=='Cloth' then return kind=='CLOTH' or kind=='THREAD' end
    if role=='Leather' then return kind=='SKIN_TANNED' end
    if role=='GemCutter' then return kind=='ROUGH' or kind=='SMALLGEM' end
    local mat=dfhack.matinfo.decode(mt,mi)
    if not mat then return false end
    local flags=mat.material.flags
    if role=='Armorsmith' then return flags.IS_METAL and (clothing[kind] or kind=='SHIELD') end
    if role=='Weaponsmith' then return flags.IS_METAL and (kind=='WEAPON' or kind=='AMMO') end
    if role=='Bowyer' then return flags.WOOD and (kind=='WEAPON' or kind=='AMMO') end
    if role=='Blacksmith' then return flags.IS_METAL and (kind=='BAR' or kind=='ANVIL' or kind=='TOOL') end
    if role=='WovenClothing' then return clothing[kind] and not flags.IS_METAL and not flags.LEATHER end
    if role=='LeatherClothing' then return flags.LEATHER and clothing[kind] end
    if role=='LeatherGoods' then return flags.LEATHER and (clothing[kind] or kind=='BOX' or kind=='QUIVER' or kind=='BACKPACK') end
    if role=='BoneCarver' then return flags.BONE and (crafts[kind] or kind=='AMMO') end
    if role=='MetalCraft' then return flags.IS_METAL and crafts[kind] end
    if role=='Carpenter' then return flags.WOOD and (furniture[kind] or kind=='WOOD') end
    if role=='StoneFurniture' then return flags.IS_STONE and furniture[kind] end
    return role=='MetalFurniture' and flags.IS_METAL and furniture[kind]
end

local function prepare_shelves(npc,site,general,role,shelves_only)
    local town=economy.get_town(site.id)
    if not town then return end
    local shelf=shelf_of(npc)
    local staged=custody.book().staged or {}
    local existing={}
    for id in pairs(shelf) do
        local item=df.item.find(tonumber(id))
        local holder=item and held(item)
        if holder and holder.id==npc.id then
            local key=economy.item_key(item)
            if key then existing[key]=true end
        elseif staged[id] then
            existing[shelf[id].good]=true
        else
            economy.set_shelf(shelf[id].site,tonumber(id),nil,0)
            shelf[id]=nil
        end
    end
    if general then
        local wood,cart=cart_recipe(town)
        if cart and not policy.good(site,cart,npc) then cart=nil end
        if cart and not existing[cart] and economy.quantity(site.id,cart)<1 and economy.stock(site.id,wood,-1) then
            economy.stock(site.id,cart,1)
        end
        if cart and not existing[cart] and economy.quantity(site.id,cart)>=1 then
            add_lot(npc,site,town,cart,1)
            existing[cart]=true
        end
    end
    local filled=0
    for _ in pairs(existing) do filled=filled+1 end
    local choices={}
    for key,n in pairs(town.stock) do
        if filled<4 and n>=1 and not existing[key] and can_supply(key) and shop_carries(role,key)
                and policy.good(site,key,npc) then choices[#choices+1]=key end
    end
    table.sort(choices,function(a,b)
        if town.stock[a]==town.stock[b] then return a<b end
        return town.stock[a]>town.stock[b]
    end)
    for index=1,math.min(4-filled,#choices) do
        local good=choices[index]
        add_lot(npc,site,town,good,math.min(5,math.floor(economy.quantity(site.id,good))))
    end
    if shelves_only then return end
    -- Convert part of the site's liquid funds to this merchant's real purse.
    local physical_cash=0
    for _,it in ipairs(trade.inventory(npc)) do
        if it:getType()==df.item_type.COIN then physical_cash=physical_cash+trade.appraisal(npc,it) end
    end
    local reserve=math.min(400,math.floor(economy.balance(site.id)/4))
    local n=math.min(reserve-physical_cash,math.floor(economy.balance(site.id)))
    if n>0 then fund_purse(npc,site,n) end
end

function stock_shop(npc,site,general,role,shelves_only)
    return economy.batch(prepare_shelves,npc,site,general,role,shelves_only)
end

-- A physical receipt stays represented by its original stack until somebody
-- uses it. Use neither merchandise nor a location-only forecast as supplies.
function consume_public(town,good,wanted)
    local ledger=reqscript('internal/resident-contracts/freight_ledger')
    local records=custody.book()
    local keys={}
    for id,shelf in pairs(town.shelf or {}) do
        if shelf.public and shelf.good==good then keys[#keys+1]=id end
    end
    table.sort(keys)
    local used=0
    for _,id in ipairs(keys) do
        if wanted-used<1 then break end
        local receipt=records.fort_receipts and records.fort_receipts[id]
        local item=receipt and receipt.site==town.site and df.item.find(tonumber(id))
        local owner=item and dfhack.items.getOwner(item)
        local clerk=item and dfhack.items.getHolderUnit(item)
        local site=clerk and reqscript('internal/resident-contracts/world_sites').local_site(clerk)
        if site and site.id==town.site and owner==clerk and clerk.hist_figure_id==receipt.clerk
                and dfhack.units.isActive(clerk) and dfhack.units.isAlive(clerk) and item.world_data_id<0
                and not (item.flags.in_job or item.flags.removed or item.flags.garbage_collect or item.flags.trader)
                and economy.item_key(item)==good and item:getQuality()==receipt.quality then
            local row=town.shelf[id]
            local have=item:getStackSize()
            local n=math.floor(math.min(wanted-used,have,row.count,receipt.count))
            if n<=0 then goto next_item end
            if n==have then
                if not dfhack.items.remove(item) then goto next_item end
                dfhack.items.setOwner(item,nil)
            else
                item:setStackSize(have-n)
                item.flags.weight_computed=false
            end
            used=used+n
            local remaining=math.min(row.count-n,have-n)
            ledger.set_shelf(town,tonumber(id),good,remaining,row.base,true)
            local shelf=records.shelves[tostring(receipt.clerk)]
            if remaining==0 then
                if shelf then shelf[id]=nil end
                records.fort_receipts[id]=nil
            else
                if shelf and shelf[id] then shelf[id].count=remaining end
                receipt.count=remaining
            end
        end
        ::next_item::
    end
    if used>0 then custody.save() end
    return used
end

-- A keeper can step outside the shop while still carrying its original stock.
-- Its sale must release the same shelf entry even in ordinary personal barter.
function sells_registered_stock(barter,seller,site)
    local shelf=custody.book().shelves[tostring(seller.hist_figure_id)]
    if not shelf then return false end
    for i,item in ipairs(barter.good[0]) do
        local row=shelf[tostring(item.id)]
        if row and row.site==site.id and barter.goodflag[0][i].selected then return true end
    end
    return false
end

-- Use the site's own asking prices for the stock the shop drew from it.
-- Other agreements on this same native barter sheet keep their own pricing.
function insufficient_offer(b,seller,site)
    local shelf=shelf_of(seller)
    local tagged=false
    local totals={[0]=math.max(0,b.currency_trade[0]),[1]=math.max(0,b.currency_trade[1])}
    for side=0,1 do
        local selected={}
        for i,it in ipairs(b.good[side]) do if b.goodflag[side][i].selected then selected[it.id]=true end end
        for i,it in ipairs(b.good[side]) do
            local parent=dfhack.items.getContainer(it)
            if selected[it.id] and not (parent and selected[parent.id]) then
                local size=it:getStackSize()
                local n=b.good_amount[side][i]
                n=n>0 and math.min(n,size) or size
                local value=dfhack.items.getValue(it)/math.max(1,size)
                local good=economy.item_key(it)
                if side==0 and shelf[tostring(it.id)] then
                    tagged=true
                    value=economy.price(site.id,good,it:getQuality()) or value
                elseif side==1 and good and it:getType()~=df.item_type.COIN and not it:isImproved() then
                    value=economy.price(site.id,good,it:getQuality()) or value
                end
                totals[side]=totals[side]+value*n
            end
        end
    end
    if tagged and totals[0]>totals[1] then
        return ('I would need another %d in goods or coin for that load.'):format(math.ceil(totals[0]-totals[1]))
    end
end

function signature(it)
    return table.concat({it:getType(),it:getSubtype(),it:getActualMaterial(),it:getActualMaterialIndex(),
        it:getQuality(),it:getMaker(),it:getWear(),it:getType()==df.item_type.COIN and it.coin_batch or -1},'/')
end

function inventory_snapshot(unit)
    local found={}
    for _,item in ipairs(trade.inventory(unit)) do
        found[tostring(item.id)]={key=signature(item),n=item:getStackSize()}
    end
    return found
end

function capture(barter,buyer,seller,site,include_animals)
    local rows={}
    for side=0,1 do
        local from=side==0 and seller or buyer
        local seen={}
        for i,it in ipairs(barter.good[side]) do
            if barter.goodflag[side][i].selected then seen[it.id]=true end
        end
        for i,it in ipairs(barter.good[side]) do
            local flags=barter.goodflag[side][i]
            if flags.selected then
                local parent=dfhack.items.getContainer(it)
                while parent and not seen[parent.id] do parent=dfhack.items.getContainer(parent) end
                if not parent then
                    local units=barter.good_amount[side][i]
                    rows[#rows+1]={id=it.id,side=side,good=economy.item_key(it),key=signature(it),
                        count=(units and units>0) and math.min(units,it:getStackSize()) or it:getStackSize(),
                        before=it:getStackSize(),coin=it:getType()==df.item_type.COIN,
                        animals=include_animals~=false and side==0 and animals.caged_stock(it,from) or nil}
                end
            end
        end
        -- The native coin selector is separate from the two item lists.
        if barter.currency_trade[side]>0 then
            for _,coin in ipairs(side==0 and barter.merchant_currency or barter.your_currency) do
                if not seen[coin.id] then
                    rows[#rows+1]={id=coin.id,side=side,good=economy.item_key(coin),key=signature(coin),
                        count=coin:getStackSize(),before=coin:getStackSize(),coin=true,currency=true}
                end
            end
        end
    end
    if #rows>0 then
        return {rows=rows,site=site.id,seller=seller.id,buyer=buyer.id,
            prior_buyer=inventory_snapshot(buyer),prior_seller=inventory_snapshot(seller)}
    end
end

function changed_hands(row,source,destination,before,used)
    local original=df.item.find(row.id)
    local origin=original and held(original)
    local left=origin and origin.id==source.id and original:getStackSize() or 0
    local sent=math.min(row.count,math.max(0,row.before-left))
    if sent==0 then return {} end
    local moved={}
    local function include(it)
        if signature(it)==row.key then
            local id=tostring(it.id)
            local prior=before[id]
            local gained=math.max(0,it:getStackSize()-(prior and prior.key==row.key and prior.n or 0)-(used[id] or 0))
            local amount=math.min(gained,sent)
            if amount>0 then
                moved[#moved+1]={item=it,n=amount}
                used[id]=(used[id] or 0)+amount
                sent=sent-amount
            end
        end
    end
    local original_arrived=original and origin and origin.id==destination.id
    if original_arrived then include(original) end
    for _,it in ipairs(trade.inventory(destination)) do
        if sent==0 then break end
        if not original_arrived or it.id~=row.id then include(it) end
    end
    return moved
end

local function moved_pieces(row,source,destination,before,used)
    if not row.received then return changed_hands(row,source,destination,before,used) end
    local item=df.item.find(row.received)
    local owner=item and dfhack.items.getOwner(item)
    if owner and owner.id==destination.id and not (item.flags.removed or item.flags.garbage_collect)
            and item:getStackSize()==row.count and signature(item)==row.key then
        return {{item=item,n=row.count}}
    end
    return {}
end

local function record_procurement(snap,counts,items,buyer)
    local plan=snap.procurement
    local job=plan and next(counts) and economy.job(plan.job)
    if not job or job.owner~=buyer.hist_figure_id then return end
    local token=tostring(snap.token)
    job.procured,job.procurement_sales=job.procured or {},job.procurement_sales or {}
    if job.procurement_sales[token] then return end
    for index,count in pairs(counts) do
        local line=job.rows[index]
        local key=tostring(index)
        job.procured[key]=math.min(line.count,(job.procured[key] or 0)+count)
    end
    job.procurement_items=job.procurement_items or {}
    for id in pairs(items) do job.procurement_items[id]=true end
    job.procurement_sales[token]=true
    economy.save()
end

local function settle_sale(snap,buyer)
    local seller=df.unit.find(snap.seller)
    if not seller or buyer.id~=snap.buyer then return end
    local pending=custody.book().sales[tostring(buyer.id)]
    if not pending or pending.token~=snap.token then return end
    local town=economy.get_town(snap.site)
    local stock_levels=town and town.stock_levels
    local transferred=false
    local used={[0]={},[1]={}}
    local purchases,acquired={},{}
    local purchase_rows=snap.procurement and snap.procurement.rows or {}
    local shelf=shelf_of(seller)
    for _,r in ipairs(snap.rows) do
        local source=r.side==0 and seller or buyer
        local destination=r.side==0 and buyer or seller
        local initial=r.side==0 and snap.prior_buyer or snap.prior_seller
        local purchase=purchase_rows[tostring(r.id)]
        local attributed=0
        for _,piece in ipairs(moved_pieces(r,source,destination,initial,used[r.side])) do
            transferred=true
            local it=piece.item
            if r.good and it:getType()~=df.item_type.COIN then
                economy.note_trade(snap.site,r.good,r.side==0 and piece.n or -piece.n,seller.hist_figure_id)
            end
            if r.side==0 then
                if purchase and attributed<purchase.count then
                    attributed=attributed+piece.n
                    acquired[tostring(it.id)]=true
                end
                local marked=shelf[tostring(r.id)]
                if marked then
                    marked.count=math.max(0,marked.count-piece.n)
                    economy.set_shelf(snap.site,r.id,marked.good,marked.count)
                    if marked.count==0 then shelf[tostring(r.id)]=nil end
                end
                -- A native shop can sell goods already present when the plugin
                -- first surveyed its site. Record those exports against any
                -- matching unallocated stock without charging a funded shelf twice.
                if not marked and r.good and it:getType()~=df.item_type.COIN then
                    local held=economy.quantity(snap.site,r.good)
                    local grade=stock_levels and it:getQuality()
                    local available=grade and grades.units(stock_levels[r.good],held,grade) or held
                    local n=math.min(piece.n,available)
                    if n>0 then
                        economy.stock(snap.site,r.good,-n,grade and grades.for_grade(grade,n))
                    end
                end
                if it.id==r.id then
                    for _,animal in ipairs(r.animals or {}) do animals.transferred(animal,it,buyer,seller) end
                end
            elseif r.good then
                -- A partially received merged stack stays tangible until a later
                -- trade. Never retire goods which the seller held before this offer.
                if piece.n==it:getStackSize() and trade.saleable(it,seller) then
                    local cash=it:getType()==df.item_type.COIN
                    local value=cash and (r.face and r.face*piece.n or trade.appraisal(seller,it))
                    local grade=stock_levels and not cash and it:getQuality() or nil
                    if dfhack.items.remove(it) then
                        if cash then
                            economy.funds(snap.site,value)
                        else
                            economy.stock(snap.site,r.good,piece.n,grade)
                        end
                    end
                else
                    local id=tostring(it.id)
                    local old=shelf[id]
                    local n=math.min(it:getStackSize(),(old and old.count or 0)+piece.n)
                    shelf[id]={good=r.good,count=n,site=snap.site}
                    economy.set_shelf(snap.site,it.id,r.good,n,dfhack.items.getValue(it)/it:getStackSize())
                end
            end
        end
        if attributed>0 then
            purchases[purchase.line]=(purchases[purchase.line] or 0)+math.min(attributed,purchase.count)
        end
    end
    if transferred then
        record_procurement(snap,purchases,acquired,buyer)
        custody.book().sales[tostring(buyer.id)]=nil
        custody.save()
    end
    return transferred
end

local function sale_stamp()
    return df.global.cur_year*403200+df.global.cur_year_tick
end

function finish_sale(snap,buyer)
    return economy.batch(settle_sale,snap,buyer)
end

function sale_pending(snap)
    local pending=custody.book().sales[tostring(snap.buyer)]
    return pending and pending.token==snap.token or false
end

local function register_sale(snap,barter,buyer,seller)
    local records=custody.book()
    local key=tostring(buyer.id)
    local prior=records.sales[key]
    if prior then finish_sale(prior,buyer) end
    for _,row in ipairs(snap.rows) do
        if row.animals then animals.watch_sale(row.id,buyer,seller,row.animals) end
    end
    records.sale_sequence=(records.sale_sequence or 0)+1
    snap.token=records.sale_sequence
    snap.at=sale_stamp()
    snap.activity=barter.conv and barter.conv.activity_id
    records.sales[key]=snap
    custody.save()
    return snap
end

function begin_sale(barter,buyer,seller,site,procurement)
    local snap=capture(barter,buyer,seller,site)
    if not snap then return end
    if procurement then snap.procurement={job=procurement.job.id,rows=procurement.rows} end
    return register_sale(snap,barter,buyer,seller)
end

function finish_procurement(snap,barter,buyer,seller,procurement,checkout,payment)
    local moved,faces={},{}
    for _,row in ipairs(checkout.stock) do moved[row.split_from or row.id]=row.id end
    for _,row in ipairs(checkout.cash) do moved[row.split_from or row.id]=row.id end
    for _,row in ipairs(payment) do faces[row.id]=row.face end
    for _,row in ipairs(snap.rows) do
        row.received=moved[row.id]
        row.face=faces[row.id]
    end
    snap.procurement={job=procurement.job.id,rows=procurement.rows}
    register_sale(snap,barter,buyer,seller)
    return finish_sale(snap,buyer)
end

function retry_sale(buyer)
    if not buyer then return end
    local records=custody.book()
    local key=tostring(buyer.id)
    local pending=records.sales[key]
    if not pending or finish_sale(pending,buyer) then return end
    local ui=df.global.game.main_interface.adventure
    local barter=ui.barter
    local matching_barter=barter.open and barter.merchant and barter.merchant.id==pending.seller
        and barter.your_trader and barter.your_trader.id==buyer.id
        and (not pending.activity or barter.conv and barter.conv.activity_id==pending.activity)
    local conversation=ui.conversation
    local matching_conversation=pending.activity and conversation.open and conversation.conv_act
        and conversation.conv_act.id==pending.activity
    if sale_stamp()>pending.at+20 or not (matching_barter or matching_conversation) then
        records.sales[key]=nil
        custody.save()
    end
end

pack_offer=animals.offer
prepare_pack=animals.prepare
