--@ module=true
local cat=reqscript('internal/resident-contracts/catalog')
local calendar=reqscript('internal/resident-contracts/calendar')
local trade=reqscript('internal/resident-contracts/trade')
local sites=reqscript('internal/resident-contracts/world_sites')
local station=reqscript('internal/resident-contracts/world_station')
local copy_pos=reqscript('internal/resident-contracts/map_position').copy
local disposition=reqscript('internal/resident-contracts/resident_disposition')
local loaded,gate=pcall(reqscript,'internal/resident-contracts/social_gate')
if not loaded or not gate or not gate.can_transact then
    gate={can_respond=function() return true end,can_offer=function() return true end,
        can_transact=function() return true end,line=function() return '' end}
end
local function recipe_support() return reqscript('internal/resident-contracts/order_recipes') end
local function smithies() return reqscript('internal/resident-contracts/shop_order_work') end
local delivery_module
local function deliveries()
    delivery_module=delivery_module or reqscript('internal/resident-contracts/shop_delivery')
    return delivery_module
end
local observing={}
local waiting={}
local obligation,shared_busy,memories
local distance=station.distance
now=reqscript('internal/resident-contracts/world_time').now
release_station=station.release_station
station_worker=station.station_worker

function work_ticks(worker, recipe)
    local rating,policy=cat.skill(worker,recipe.skill),recipe.policy
    return math.max(policy and policy.min_ticks or 2,
        (policy and policy.base_ticks or (recipe.station and 14 or 6))-rating//2)
end

function preparation_ticks(recipe,raw,work)
    if raw or recipe.inputs then return 0 end
    return recipe.gather_ticks or work*3+15
end

function native_catalog(...) return recipe_support().list(...) end

function materials(npc,r,raw,customer)
    if r.inputs then return recipe_support().plan(r,npc,raw,customer) end
    local supply=r.policy and r.policy.supply
    local allowed=raw and (not supply or supply.customer) and cat.matches(r,raw) or
        not raw and (not supply or supply.resident) and not r.needs_material
    if allowed then return {} end
end

-- Order contents stay in their owner's journal. Working journals need the
-- simulation tick. Stocked journals are consulted only for personal barter.
local book_prefix = 'resident-contracts/v1/'
local index_key = book_prefix..'working-owners'
local stock_key = book_prefix..'stocked-owners'
local owners, stocked, cached = nil, nil, {}
local function remote_open(o)
    return o.remote and (o.state=='ready' or o.remote.cancel_work or o.remote.return_lot or
        o.remote.import_id and o.remote.paid and not o.remote.cleared)
end

local function needs_worker(b)
    for _,o in ipairs(b.orders) do
        if not o.personal and (o.state=='active' or o.state=='awaiting_stock' or o.hold or o.return_worker or
                remote_open(o)) then return true end
    end
    return false
end

local function has_stock(b)
    for _,o in ipairs(b.orders) do
        if not o.personal and o.system==2 and o.state=='stocked' then return true end
    end
    return false
end

local function read_index(key,includes)
    local index=dfhack.persistent.getWorldData(key)
    if index then return index end
    index={}
    -- A save can predate either index. Commission books belong to present
    -- or formerly playable characters, including retired adventurers.
    for _,nem in ipairs(df.global.world.nemesis.all) do
        if (nem.flags.ADVENTURER or nem.flags.ACTIVE_ADVENTURER) and nem.figure then
            local id=tostring(nem.figure.id)
            local b=cached[id] or dfhack.persistent.getWorldData(book_prefix..id)
            if b and b.orders and includes(b) then index[id],cached[id]=true,b end
        end
    end
    dfhack.persistent.saveWorldData(key,index)
    return index
end

local function owner_index()
    owners=owners or read_index(index_key,needs_worker)
    return owners
end

local function stock_index()
    stocked=stocked or read_index(stock_key,has_stock)
    return stocked
end

function reset_world()
    owners, stocked, cached = nil, nil, {}
    observing={}
    waiting={}
    if delivery_module then delivery_module.reset() end
end

function track_book(owner,b,activated)
    local index = owner_index()
    local stock = stock_index()
    local id = tostring(owner)
    if activated then
        for _,o in ipairs(b.orders) do
            if o.personal and o.state == 'active' then o.last = now() end
        end
    end
    local needed,listed=needs_worker(b) or nil,has_stock(b) or nil
    cached[id] = (needed or listed) and b or nil
    if index[id] ~= needed then
        index[id] = needed
        dfhack.persistent.saveWorldData(index_key, index)
    end
    if stock[id]~=listed then
        stock[id]=listed
        dfhack.persistent.saveWorldData(stock_key,stock)
    end
end

-- Goods already promised to a customer cannot also fund a town freight offer.
function reserved_shop_items()
    local reserved,visited={},{}
    local function read(owner)
        if visited[owner] then return end
        visited[owner]=true
        local book=cached[owner] or dfhack.persistent.getWorldData(book_prefix..owner)
        for _,order in ipairs(book and book.orders or {}) do
            if order.state=='stocked' or order.state=='awaiting_stock' or order.state=='ready' then
                for _,id in ipairs(order.item_ids or {}) do reserved[id]=true end
            end
            local shipment=order.remote
            if shipment and not shipment.paid then
                if shipment.peer and shipment.peer.item and order.state=='active' then reserved[shipment.peer.item]=true end
                for _,lot in ipairs(shipment.lot or {}) do reserved[lot.id]=true end
            end
        end
    end
    for owner in pairs(stock_index()) do read(owner) end
    for owner in pairs(owner_index()) do read(owner) end
    return reserved
end

function bind_memories(provider)
    memories=provider
end

function update_other_books(active_owner,adv,site)
    for id in pairs(owner_index()) do
        if id ~= tostring(active_owner) then
            local b = cached[id] or dfhack.persistent.getWorldData(book_prefix..id, {orders={}})
            local changed = false
            for _,o in ipairs(b.orders) do
                if not o.personal and (o.state=='active' or o.state=='awaiting_stock' or o.hold or o.return_worker or
                        remote_open(o))
                        and update(o,adv,site) then changed=true end
            end
            if changed then dfhack.persistent.saveWorldData(book_prefix..id,b) end
            track_book(id,b)
        end
    end
end

-- Native barter decides whether this offer succeeds. Capture which physical
-- objects the resident offered, then confirm who actually owns those objects.
function watch_delivery(barter,adv,book,on_change)
    if not barter.open or not barter.personal or barter.demand_only or not barter.merchant or not adv
            or not barter.your_trader or barter.your_trader.id~=adv.id then return end
    local merchant=barter.merchant
    if merchant.id==adv.id or merchant.hist_figure_id<0 then return end
    local offered={}
    for i,item in ipairs(barter.good[0]) do
        local flags=barter.goodflag[0][i]
        local amount=barter.good_amount[0][i]
        local size=item:getStackSize()
        local owner=flags and flags.selected and dfhack.items.getOwner(item)
        if owner and owner.id==merchant.id and (not amount or amount<=0 or amount>=size) then offered[item.id]=size end
    end
    if not next(offered) then return end
    local claims={}
    local function inspect(source,owner)
        for _,o in ipairs(source and source.orders or {}) do
            if o.system==2 and not o.personal and o.state=='stocked' and o.worker==merchant.hist_figure_id
                    and not o.split_unresolved and not trade.pending_split(o) and not observing[o]
                    and o.item_ids and #o.item_ids>0 then
                local full=true
                for _,id in ipairs(o.item_ids) do if not offered[id] then full=false; break end end
                if full then
                    claims[#claims+1]={order=o,book=source,owner=owner}
                    observing[o]=true
                end
            end
        end
    end
    local buyer=adv.id
    local buyer_hf=adv.hist_figure_id
    local seller=merchant.id
    inspect(book,tostring(buyer_hf))
    for owner in pairs(stock_index()) do
        if owner~=tostring(buyer_hf) then
            local source=cached[owner] or dfhack.persistent.getWorldData(book_prefix..owner)
            cached[owner]=source
            inspect(source,owner)
        end
    end
    if #claims==0 then return end
    local pending=observing
    local function confirm(frames)
        if observing~=pending then return end
        local customer=dfhack.isMapLoaded() and dfhack.world.getAdventurer()
        local worker=customer and df.unit.find(seller)
        local current=customer and customer.id==buyer and customer.hist_figure_id==buyer_hf and worker
        local waiting=false
        for _,claim in ipairs(claims) do
            local o=claim.order
            if pending[o] then
                local bought=current and worker.hist_figure_id==o.worker and o.state=='stocked'
                for _,id in ipairs(o.item_ids) do
                    if not bought then break end
                    local item=df.item.find(id)
                    local owner=item and dfhack.items.getOwner(item)
                    bought=owner and owner.id==buyer and item:getStackSize()==offered[id] and item:getMaker()==o.worker
                end
                if bought then
                    o.pickup={recipient=buyer_hf>=0 and buyer_hf or nil,unit=buyer,time=now()}
                    o.state='traded'
                    o.reason=o.owner==buyer_hf and '' or 'Someone else purchased the finished goods.'
                    if memories then memories.completed(o,worker,nil,customer,true) end
                    if claim.book==book then
                        if on_change then on_change() end
                    else
                        dfhack.persistent.saveWorldData(book_prefix..claim.owner,claim.book)
                        track_book(claim.owner,claim.book)
                    end
                elseif current and frames>1 then waiting=true end
                if bought or not current or frames==1 then pending[o]=nil end
            end
        end
        if waiting then dfhack.timeout(1,'frames',function() confirm(frames-1) end) end
    end
    dfhack.timeout(1,'frames',function() confirm(12) end)
end

local function available(b,worker)
    for _,o in ipairs(b.orders) do
        local work=o.remote and o.remote.work or o
        if work.worker==worker and (not o.remote or work~=o) and
                (work.state=='active' or work.smithy and work.state=='awaiting_stock' and not work.item_ids) then
            return false
        end
    end
    return true
end

function bind_shared_busy(check)
    shared_busy=check
end

function commission_response(book,adv,npc,r,site)
    local allowed,state=gate.can_transact(npc,adv)
    if not allowed then return false,gate.line(state) end
    if not available(book,npc.hist_figure_id) or shared_busy and shared_busy(npc.hist_figure_id,book.shared) then
        return false,'I am still working on an earlier order.'
    end
    if not cat.can_make(npc,r) then return false,'That is outside my trade.' end
    site=site or sites.local_site(adv)
    if r.smithy then
        local resolved=site and cat.resolve(npc,site,r.station)
        local ready,reason=recipe_support().station_ready(npc,r,resolved and df.building.find(resolved.id))
        if not ready then return false,reason end
    end
    if r.edge and not cat.has_edge(r,trade.inventory(npc)) then
        return false,'The artisan needs an edged tool for this work.'
    end
    if r.tool and not recipe_support().has_tool(r,npc) then
        return false,recipe_support().tool_reason(r)
    end
    return disposition.commission(disposition.profile(npc,adv,site),npc,r)
end

function commission_terms(book,adv,npc,r,raw,site,plan)
    local p=disposition.profile(npc,adv,site or sites.local_site(adv))
    local quality,premium=disposition.terms(p,cat.skill(npc,r.skill),#book.orders+1,npc.hist_figure_id,r,raw~=nil)
    plan=plan or r.inputs and materials(npc,r,raw,adv)
    if r.inputs and not plan then
        assert(r.smithy and not raw,'The materials for a full batch are missing.')
        plan={mt=r.material_type,mi=r.material_index}
    end
    local terms=trade.commission_quote(r,raw,quality,premium,plan)
    terms.premium=premium
    return terms
end

function can_wait(adv,npc,r,raw)
    if not gate.can_transact(npc,adv) or not r.policy or not r.policy.immediate or not raw or not r.station or not materials(npc,r,raw,adv) or
            distance(adv.pos,npc.pos)>8 or not dfhack.units.isActive(npc) or obligation(npc) then return false end
    local site=sites.local_site(adv)
    local found=site and cat.resolve(npc,site,r.station)
    if not found or distance(adv.pos,found.pos)>8 then return false end
    return not r.edge or cat.has_edge(r,trade.inventory(npc))
end

local function deposit_native(order,adv,npc,plan)
    local customer,worker={},{}
    for _,part in ipairs(plan.parts) do
        if order.smithy then part.original_only=true end
        local destination=part.customer and customer or worker
        destination[#destination+1]=part
    end
    order.worker_held={}
    if #customer>0 then trade.deposit(adv,customer,order.held) end
    trade.deposit(npc,worker,order.worker_held)
    if order.smithy then
        for _,pair in ipairs{{order.held,customer,order.owner},{order.worker_held,worker,order.worker}} do
            for i,entry in ipairs(pair[1]) do
                entry.slot,entry.quantity=pair[2][i].slot,pair[2][i].quantity
                entry.owner_hf=entry.owner and pair[3]
            end
        end
    end
end

local function reserve(book,adv,npc,r,raw_id,personal,terms,place,waiting_for_supply)
    assert(adv and npc and npc.hist_figure_id>=0,'Could not identify the parties to this order.')
    if not personal then
        local allowed,state=gate.can_transact(npc,adv)
        assert(allowed,gate.line(state))
    end
    local inv=trade.inventory(adv)
    local raw
    for _,it in ipairs(inv) do if it.id==raw_id then raw=it; break end end
    assert(not raw_id or raw,'The supplied material has changed.')
    local plan,missing
    if r.inputs then
        plan,missing=materials(npc,r,raw,adv)
        assert(plan or waiting_for_supply and r.smithy and not raw and recipe_support().waiting_material(missing),
            missing or 'The materials for a full batch are missing.')
    else
        assert(not raw_id or cat.matches(r,raw),'The supplied material has changed.')
        assert(not r.needs_material or raw,'Bring the material: no local source is known.')
        if r.policy then assert(materials(npc,r,raw),'This material source is unavailable.') end
    end
    if personal then
        assert(npc.id==adv.id and raw and not r.station and cat.has_edge(r,inv),'You need suitable materials and tools.')
    else
        assert(npc.id~=adv.id,'Choose a craftsperson.')
        local willing,reason=commission_response(book,adv,npc,r,place)
        assert(willing,reason)
        terms=terms or commission_terms(book,adv,npc,r,raw,place)
    end
    local site=place or sites.local_site(adv)
    local busy='This craftsperson is working on another order.'
    assert(available(book,npc.hist_figure_id),busy)
    if not personal then
        update_other_books(adv.hist_figure_id,adv,site)
        for id,b in pairs(cached) do
            if id~=tostring(adv.hist_figure_id) then assert(available(b,npc.hist_figure_id),busy) end
        end
    end
    assert(personal or site,'Place this order at a settlement.')
    local station=r.station and cat.resolve(npc,site,r.station)
    assert(not r.station or station,'The workplace is unreachable.')
    local rating=cat.skill(npc,r.skill)
    local work=work_ticks(npc,r)
    if not personal and r.edge then assert(cat.has_edge(r,trade.inventory(npc)),'The artisan needs an edged tool for this work.') end
    if r.inputs then
        assert(recipe_support().station_ready(npc,r,station and df.building.find(station.id)))
    end
    local mt,mi
    if plan then mt,mi=plan.mt,plan.mi
    elseif waiting_for_supply and r.smithy then mt,mi=r.material_type,r.material_index
    else mt,mi=cat.output_material(r,raw) end
    assert(not terms or (mt==terms.mt and mi==terms.mi),'The quoted material has changed. Ask for a new quote.')
    if plan and r.smithy and terms and terms.premium then
        local current=trade.commission_quote(r,raw,terms.quality,terms.premium,plan)
        assert(current.price==terms.price and current.material_credit==terms.material_credit,
            'The quoted material has changed. Ask for a new quote.')
    end
    local o={owner=adv.hist_figure_id,worker=npc.hist_figure_id,worker_name=dfhack.df2utf(dfhack.units.getReadableName(npc)),
        site=site and site.id or -1,name=dfhack.df2utf(r.name),type=r.type,sub=r.sub,count=r.count,
        mt=mt,mi=mi,station=station,quality=math.min(5,rating//3),remaining=work,placed_at=now(),
        placed_on=calendar.native_now(),
        personal=personal,shared=book.shared,edge=r.edge,last=now(),state='active',reason='',held={},
        walk=station and math.ceil(distance(npc.pos,station.pos)/4) or 0}
    if not personal then
        o.system=2
        o.quality,o.price=terms.quality,terms.price
        o.material_credit,o.premium=terms.material_credit,terms.premium
        o.placed_pos=sites.acceptance_position(adv)
        o.gather_remaining=preparation_ticks(r,raw,work)
        o.gather_total=o.gather_remaining
        o.phase=o.gather_remaining>0 and 'gathering' or 'working'
        if r.ingredients then
            o.ingredients={}
            for _,part in ipairs(r.ingredients) do
                o.ingredients[#o.ingredients+1]={type=part.type,sub=part.sub,mt=part.mt,mi=part.mi}
            end
        end
        o.stack=r.stack; o.engraving=r.engraving
        o.batch_ticks=work
        o.batch_output=r.batch_output
        o.dimension=r.dimension
        o.image=r.image
        o.inscription=r.inscription and dfhack.df2utf(r.inscription)
        o.craft_skill=rating
        if r.policy then
            o.immediate=can_wait(adv,npc,r,raw)
            o.native_order=r.inputs~=nil or nil
            o.skill,o.tool=r.skill,r.tool
            o.smithy,o.profession,o.civ=r.smithy,r.profession,r.civ
        end
    end
    if waiting_for_supply and not plan then
        o.await_materials,o.phase,o.reason=true,'supplies',missing
        o.missing_trade_inputs={}
        for _,input in ipairs(r.inputs or {}) do
            if input.primary and input.item_type and input.item_type>=0 then
                o.missing_trade_inputs[#o.missing_trade_inputs+1]={type=input.item_type,sub=input.item_subtype or -1,
                    mt=r.material_type,mi=r.material_index,count=math.ceil(input.quantity/(input.dimension or 1))}
            end
        end
    end
    book.orders[#book.orders+1]=o
    if raw or plan then
        local ok,err=pcall(function()
            if not plan then trade.deposit(adv,{{id=raw.id,n=1,role='raw'}},o.held);return end
            deposit_native(o,adv,npc,plan)
        end)
        if not ok then
            o.state='failed'
            o.reason=o.system==2 and 'Could not yet return the supplied material.' or 'Order interrupted. Recover your deposit from the journal.'
            local returned_customer=trade.rollback_deposit(adv,o.held)
            local returned_worker=not o.worker_held or trade.rollback_deposit(npc,o.worker_held)
            if returned_customer and returned_worker then table.remove(book.orders)
            else
                o.return_worker=not returned_worker or nil
                if not book.shared then
                    if not personal then track_book(adv.hist_figure_id,book) end
                    dfhack.persistent.saveWorldData(book_prefix..adv.hist_figure_id,book)
                end
            end
            error(err)
        end
        if not personal and raw then o.material_supplier=adv.hist_figure_id end
    end
    if not personal and not book.shared then track_book(adv.hist_figure_id,book) end
    learn_locations(book,adv,o)
    return o
end

function learn_locations(book,adv,order)
    if book.shared or order.shared or order.personal or order.owner and order.owner~=adv.hist_figure_id then return end
    -- Ownerless legacy commissions live in the individual adventurer's book.
    sites.learn_site(adv,order.site)
    local route=order.remote and order.remote.route
    if route then
        sites.learn_site(adv,route.site)
        for _,leg in ipairs(route.legs or {}) do sites.learn_site(adv,leg.to) end
    end
end

function commission(book,adv,npc,r,raw_id,terms,waiting_for_supply)
    return reserve(book,adv,npc,r,raw_id,false,terms,nil,waiting_for_supply)
end

function remote_catalog(npc,site,local_goods)
    local shop=site and cat.registered_shop(npc,site)
    if shop and cat.near_shop(npc,site,shop) then return deliveries().catalog_rows(npc,site,shop,local_goods) end
    return {}
end

function remote_quote(spec,route) return deliveries().quote(spec,route) end

function remote_commission(book,adv,npc,spec,route,terms)
    local site=sites.local_site(adv)
    local eligible=not spec.recipe
    for _,local_recipe in ipairs(cat.list(npc,site,false,native_catalog)) do
        local same=local_recipe.inputs and local_recipe.type==spec.type and local_recipe.sub==spec.sub
        local plan=same and materials(npc,local_recipe,nil)
        assert(not (plan and plan.mt==spec.mt and plan.mi==spec.mi),
            'This shop can now make the requested goods locally.')
        if same and spec.recipe and spec.recipe.job==local_recipe.job and
                spec.recipe.station.gx==local_recipe.station.gx and spec.recipe.station.gy==local_recipe.station.gy and
                spec.recipe.station.gz==local_recipe.station.gz and local_recipe.profession==spec.recipe.profession and
                recipe_support().has_tool(local_recipe,npc) then eligible=true end
    end
    assert(eligible,'The workplace is unreachable.')
    local o=deliveries().make_order(adv,npc,site,spec,route,terms)
    book.orders[#book.orders+1]=o
    learn_locations(book,adv,o)
    track_book(adv.hist_figure_id,book)
    return o
end

function remote_checkout(order,adv,npc) return deliveries().checkout(order,adv,npc) end
function show_remote_barter(order,adv,npc) return deliveries().show_for_barter(order,adv,npc) end

function reserved_shipment_offer(barter,actor,context)
    local selected={}
    for side=0,1 do
        for i,item in ipairs(barter.good[side]) do
            if barter.goodflag[side][i].selected then selected[item.id]=true end
        end
    end
    if not next(selected) then return end
    local requested
    for owner in pairs(owner_index()) do
        local book=cached[owner] or dfhack.persistent.getWorldData(book_prefix..owner)
        for _,order in ipairs(book and book.orders or {}) do
            local payload=order.remote
            if payload and not payload.paid then
                if payload.peer and payload.peer.item and selected[payload.peer.item] and order.state=='active' then
                    return 'These goods are held for a cash order at the original shop.'
                end
                for _,receipt in ipairs(payload.lot or {}) do
                    if receipt.stocked and selected[receipt.id] then
                        if not (actor and context and barter.personal and not barter.demand_only
                                and barter.your_trader and barter.your_trader.id==actor.id
                                and order.owner==actor.hist_figure_id) or requested and requested~=order then
                            return 'These goods are held for a cash order at the original shop.'
                        end
                        requested=order
                    end
                end
            end
        end
    end
    if requested then
        local pending,reason=deliveries().validate_barter(requested,barter,actor)
        if not pending then return reason end
        context.remote_checkout={order=requested,pending=pending}
    end
end

-- The owning world agreement supplies this persistent book and keeps its
-- order out of the adventurer journal and personal barter indexes.
function autonomous_commission(book,customer,worker,recipe,terms,site)
    assert(book.shared and recipe.smithy and recipe.inputs)
    return reserve(book,customer,worker,recipe,nil,false,terms,site)
end

-- Existing callers can still start field craft. Old paid contracts already
-- on disk keep their escrow, refund and delivery behavior below.
function book(b,adv,npc,r,raw_id,tender,personal)
    assert(not tender or #tender==0,'Payment is arranged in the native barter screen.')
    return reserve(b,adv,npc,r,raw_id,personal)
end

local function advance(o,elapsed)
    local walking=math.min(o.walk,elapsed)
    o.walk=o.walk-walking
    o.remaining=math.max(0,o.remaining-(elapsed-walking))
    if o.remaining==0 then o.state='ready'; o.reason='' end
end

function release_local(book)
    for _,o in ipairs(book and book.orders or {}) do
        if o.remote then
            deliveries().release(o)
            local work=o.remote.work
            if work then
                if work.smithy_work then
                    local figure=df.historical_figure.find(work.worker)
                    local worker=figure and df.unit.find(figure.unit_id)
                    if worker then smithies().stop(work,worker) end
                end
                release_station(work)
            end
        end
        if o.smithy_work and not o.smithy_unverified then
            local figure=df.historical_figure.find(o.worker)
            local worker=figure and df.unit.find(figure.unit_id)
            if worker then smithies().stop(o,worker) end
        end
        release_station(o)
    end
end

local function workplace_loaded(o,adv,site)
    if not adv or not dfhack.isMapLoaded() then return false end
    local menu=df.global.adventure.menu
    if menu==df.ui_advmode_menu.Travel or menu==df.ui_advmode_menu.TravelSleep then return false end
    local s=o.station
    if not s or not s.gx then return site and site.id==o.site end
    local m=station.origin()
    local pos={x=s.gx-m.x,y=s.gy-m.y,z=s.gz-m.z}
    return dfhack.maps.isValidTilePos(pos) and dfhack.maps.getTileBlock(pos)~=nil
end

local function local_work(o,u,site,elapsed)
    if not u or not dfhack.units.isActive(u) then
        return 'blocked','Waiting for the craftsperson to return'
    end
    if u.job.current_job then return 'blocked','Waiting for the craftsperson to finish another job' end
    if o.station then
        local s=cat.resolve(u,site,o.station)
        if not s then return 'blocked','Workshop unreachable. Wait or request a refund.' end
        if o.native_order then
            local building=df.building.find(s.id)
            local ready,reason=recipe_support().station_ready(u,o,building)
            if not ready then return 'blocked',reason or 'Workshop unreachable. Wait or request a refund.' end
            if o.smithy and #building.jobs>0 then return 'blocked','The forge is occupied by another job.' end
        end
        if o.hold and distance(station.localize(o.hold.goal,o.hold.origin),s.pos)~=0 then release_station(o) end
        o.station=s
        station_worker(o,u,s.pos)
        local steps=distance(u.pos,s.pos)
        o.walk=math.ceil(steps/4)
        if steps>0 then
            -- The walkability cache cannot account for another unit occupying
            -- a tile indefinitely. Keep the native route live so it can recover.
            if not o.walk_sample or o.walk_sample.map~=s.map or distance(o.walk_sample,u.pos)~=0 then
                o.walk_sample=copy_pos(u.pos)
                o.walk_sample.map=s.map
                o.walk_sample.time=now()
            elseif now()-o.walk_sample.time>=12 then
                return 'stalled','Workshop unreachable. Wait or request a refund.'
            end
            return 'walking','Walking to the workshop'
        end
    end
    o.walk_sample=nil
    -- Credit only time spent working at both ends of the sample. A long
    -- wait, a stalled path, or the first arrival must not instantly finish it.
    if o.phase=='working' then advance(o,elapsed) end
    return 'working',o.station and 'Working at the workshop' or 'Crafting'
end

-- Native jobs, combat and bodily needs have priority over voluntary
-- commissions. Even away from the active map we count only two work shifts,
-- leaving eight hours for sleep and eight for meals, family and other labor.
local function shift_total(t)
    local d=t%1200
    return (t//1200)*400 + math.max(0,math.min(200,d-300))
        + math.max(0,math.min(200,d-700))
end

-- Uses the same native calendar and shifts as actual commission progress.
function estimated_completion(stamp,work)
    if work<=0 then return stamp end
    local target=shift_total(stamp)+work
    -- The two shifts total a third of each day, with at most one
    -- additional day's wait before the next full set of shifts.
    local first,last=stamp,stamp+work*3+1200
    while first<last do
        local midpoint=(first+last)//2
        if shift_total(midpoint)<target then first=midpoint+1 else last=midpoint end
    end
    return first
end

local function work_shift(t)
    t=t%1200
    return (t>=300 and t<500) or (t>=700 and t<900)
end

obligation=function(u)
    if u.job.current_job then return 'Attending to another job' end
    local c,c2=u.counters,u.counters2
    if u.flags1.caged or c.unconscious>0 or c.stunned>0 or c2.exhaustion>=2000 or
        u.status.adv_sleep_timer>0 or c2.thirst_timer>=50000 or c2.hunger_timer>=75000 or c2.sleepiness_timer>=100000 then
        return 'Resting or attending to personal needs'
    end
    for _,act in ipairs(u.actions) do
        local kind=df.unit_action_type[act.type]
        if kind=='Attack' or kind=='Dodge' or kind=='Block' or kind=='Parry' then return 'Responding to danger' end
    end
end

function wait_here(o,adv,npc)
    if not gate.can_transact(npc,adv) or o.owner~=adv.hist_figure_id or not o.immediate or o.state~='active' or not o.station or
            o.worker~=npc.hist_figure_id or not dfhack.units.isActive(npc) or obligation(npc) or
            distance(adv.pos,npc.pos)>8 or o.gather_remaining>0 then return false end
    local site=sites.local_site(adv)
    local found=site and site.id==o.site and cat.resolve(npc,site,o.station)
    if not found or distance(adv.pos,found.pos)>8 then return false end
    if o.native_order and (not recipe_support().station_ready(npc,o,df.building.find(found.id)) or
            not recipe_support().has_tool(o,npc)) then return false end
    if o.edge and not cat.has_edge(o,trade.inventory(npc)) then return false end
    return true
end

function set_wait(o,active)
    if active then waiting[o]=true;o.last=now()
    else waiting[o]=nil end
end

local stock_failure='The artisan could not stock the finished goods.'
local function outstanding_material(o)
    local count=0
    for _,r in ipairs(o.held or {}) do
        if r.role=='raw' and not r.released then count=count+1 end
    end
    return count
end

-- Normal commissions are handled in conversation. The journal also lets the
-- owner recover a deposit when the supplier cannot fulfil that commission.
function can_recover_material(o,owner)
    if o.system~=2 or o.owner~=owner or o.delivered or o.item_ids or outstanding_material(o)==0 then return false end
    if o.smithy_work or o.smithy_unverified then return false end
    if o.state=='failed' then return true end
    if o.state=='awaiting_stock' then return o.reason==stock_failure end
    return o.state=='active' and (o.blocked or o.phase=='stalled' or o.reason=='Waiting for the artisan') or false
end

local function stock(o,u,site)
    if not u or not dfhack.isMapLoaded() or not dfhack.units.isActive(u) then
        o.state='awaiting_stock';o.reason='Finished; waiting for the artisan to be present.'
        return
    end
    if o.smithy then
        o.state='awaiting_stock'
        if not o.item_ids then
            local reason=not o.smithy_work and obligation(u)
            o.reason=reason or smithies().progress(o,u,site or df.world_site.find(o.site)) or 'Working at the workshop'
            return
        end
        if not smithies().claim(o,u) then o.reason=stock_failure;return end
    elseif not o.item_ids then
        local ok,made=pcall(trade.produce,u,o,o.worker,u)
        if not ok then o.state='awaiting_stock';o.reason=stock_failure;return end
        o.item_ids={}
        for _,it in ipairs(made) do o.item_ids[#o.item_ids+1]=it.id end
        o.lot_item=o.item_ids[1]
    end
    -- Submitted raw materials remain recoverable until production succeeds.
    o.state='awaiting_stock'
    local settled=pcall(function()
        trade.settle(o.held,u)
        if o.worker_held then trade.settle(o.worker_held,u) end
    end)
    if not settled then o.reason='Waiting for the supplied materials to be available.'; return end
    o.state='stocked';o.phase='finished';o.stocked_at=now()
    o.reason="Finished goods were placed in the artisan's barter inventory."
end

function observe_native_job(job,worker)
    for owner in pairs(owner_index()) do
        local book=cached[owner] or dfhack.persistent.getWorldData(book_prefix..owner)
        for _,o in ipairs(book and book.orders or {}) do
            local work=o.remote and o.remote.work or o
            if work and work.worker==worker.hist_figure_id and work.smithy_work and smithies().observe(work,job,worker) then
                cached[owner]=book
                dfhack.persistent.saveWorldData(book_prefix..owner,book)
                return true
            end
        end
    end
    return false
end

local function worker_materials_returned(o,u)
    if not o.worker_held then return true end
    if o.shared then
        for _,r in ipairs(o.worker_held) do
            if not r.released then
                local item=df.item.find(r.id)
                if not item or r.partial or not item.flags.removed or item.flags.garbage_collect or
                        item:getType()~=r.type or item:getSubtype()~=r.sub or item:getActualMaterial()~=r.mt or
                        item:getActualMaterialIndex()~=r.mi or item:getStackSize()~=r.amount then return false end
            end
        end
    end
    for _,r in ipairs(o.worker_held) do
        if not r.released then
            return u and dfhack.units.isActive(u) and not dfhack.units.isDead(u)
                and pcall(trade.release,u,o.worker_held)
        end
    end
    return true
end

local function pending_recipe(o,npc,site)
    if not site or not o.await_materials then return end
    local resolved=cat.resolve(npc,site,o.station)
    local ready,reason=recipe_support().station_ready(npc,o,resolved and df.building.find(resolved.id))
    if not ready then return nil,reason end
    local rules=reqscript('internal/resident-contracts/resident_order_rules')
    for _,r in ipairs(native_catalog(npc,site,{resolved},rules.for_profession(o.profession))) do
        if r.smithy==o.smithy and r.material_type==o.mt and r.material_index==o.mi then return r end
    end
    return nil,'The smithy can no longer take this recipe.'
end

local function secure_pending(o,adv,npc,plan)
    local ok=pcall(deposit_native,o,adv,npc,plan)
    if not ok then
        local customer_ok=trade.rollback_deposit(adv,o.held)
        local worker_ok=trade.rollback_deposit(npc,o.worker_held or {})
        if worker_ok then o.worker_held=nil else o.return_worker=true end
        if customer_ok then o.held={} end
        if not customer_ok or not worker_ok then o.state='failed';o.await_materials=nil end
        return false
    end
    o.await_materials=nil
    o.phase='working';o.reason='Preparing the goods';o.last=now()
    return true
end

function pending_supply_terms(o,adv,npc,item)
    if o.owner~=adv.hist_figure_id or o.worker~=npc.hist_figure_id or not gate.can_transact(npc,adv) then return end
    local site=sites.local_site(adv)
    local r=site and site.id==o.site and pending_recipe(o,npc,site)
    local plan=r and materials(npc,r,item,adv)
    if not plan then return end
    return trade.commission_quote(r,item,o.quality,o.premium or 0,plan),plan
end

function supply_pending(o,adv,npc,item,quoted)
    local terms,plan=pending_supply_terms(o,adv,npc,item)
    assert(terms and terms.price==quoted.price and terms.material_credit==quoted.material_credit,
        'The quoted material has changed. Ask for a new quote.')
    if not secure_pending(o,adv,npc,plan) then return false end
    o.price,o.material_credit,o.material_supplier=terms.price,terms.material_credit,adv.hist_figure_id
    return true
end

function cancel_autonomous(order,worker)
    if not order or order.state=='cancelled' then return true end
    assert(order.shared)
    if order.item_ids then
        if order.state=='stocked' then return true end
        if order.state~='failed' or outstanding_material(order)~=0 then return false end
        for _,entry in ipairs(order.worker_held or {}) do if not entry.released then return false end end
        return true
    end
    if (order.smithy_work or order.smithy_unverified) and not smithies().stop(order,worker) then return false end
    release_station(order)
    if not worker_materials_returned(order,worker) then return false end
    order.state,order.reason='cancelled',''
    return true
end

local function commission_progress(o,adv,site,u,elapsed,stamp)
    local here=workplace_loaded(o,adv,site)
    local prior=o.phase
    if o.await_materials then
        if here and u and dfhack.units.isActive(u) then
            local r,reason=pending_recipe(o,u,df.world_site.find(o.site))
            local plan
            if r then plan,reason=materials(u,r) end
            if plan and not secure_pending(o,adv,u,plan) then reason='Could not reserve the supplied material.' end
            if reason then o.reason=reason end
        end
        return
    end
    if o.state=='awaiting_stock' then
        if adv and dfhack.isMapLoaded() and u and dfhack.units.isActive(u) and (not o.smithy or here) then
            stock(o,u,site and site.id==o.site and site)
        end
        return
    end
    local reason=here and u and dfhack.units.isActive(u) and obligation(u)
    local wait=waiting[o] and here
    local local_stamp,offset=calendar.from_clock(stamp,o.calendar_shift_offset)
    -- Keep shift accounting smooth while the native season timer rounds
    -- short local advances into one coarse observation.
    o.calendar_shift_offset=offset
    local active=wait and elapsed or shift_total(local_stamp)-shift_total(local_stamp-elapsed)
    if here and (not u or not dfhack.units.isActive(u)) then reason='Waiting for the artisan' end
    if here and not reason and o.native_order and not recipe_support().has_tool(o,u) then
        reason=recipe_support().tool_reason(o)
    end
    if here and not reason and o.edge and not cat.has_edge(o,trade.inventory(u)) then
        reason='The artisan needs an edged tool for this work.'
    end
    if reason then
        release_station(o);o.paused_native=true
        o.phase='paused';o.reason=reason;return
    end
    if here and o.paused_native then active=0 end
    o.paused_native=nil
    if o.gather_remaining>0 then
        local used=math.min(active,o.gather_remaining)
        o.gather_remaining=o.gather_remaining-used
        active=active-used
        o.phase='gathering';o.reason='Gathering local materials'
        if o.gather_remaining>0 then
            if here and not work_shift(local_stamp) then o.phase='paused';o.reason='Off duty' end
            return
        end
    end
    if here and prior=='away' then advance(o,active);active=0 end
    if here and not o.station then
        -- Sorting fish or seeds can follow collection wherever the worker is.
        -- An eight-hour wait may cover both stages inside a single observation.
        advance(o,active)
        if o.state=='ready' then stock(o,u,site)
        elseif work_shift(local_stamp) then o.phase='working';o.reason='Preparing the goods'
        else o.phase='paused';o.reason='Off duty' end
        return
    end
    if here and not wait and not work_shift(local_stamp) then
        -- A long wait can cross an entire shift. Credit verified work done
        -- before closing time, then return the artisan's original station.
        if prior=='working' and (not o.station or distance(u.pos,o.station.pos)==0) then advance(o,active) end
        release_station(o)
        if o.state=='ready' then stock(o,u,site) else o.phase='paused';o.reason='Off duty' end
        return
    end
    if not here then
        release_station(o)
        if not o.blocked then advance(o,active);o.phase='away';o.reason='Making the goods during working hours' end
    else
        if o.state=='active' then
            local source=site and site.id==o.site and site or df.world_site.find(o.site)
            o.phase,o.reason=local_work(o,u,source,active)
            if o.reason=='Workshop unreachable. Wait or request a refund.' then o.reason='The workplace is unreachable.' end
            o.blocked=o.phase=='blocked' or o.phase=='stalled'
            if o.phase=='blocked' then o.walk_sample=nil; release_station(o) end
        end
    end
    if o.state=='ready' then release_station(o);stock(o,here and u or nil,site and site.id==o.site and site) end
end

local function remote_item_unclaimed(id,order)
    for owner in pairs(owner_index()) do
        local book=cached[owner] or dfhack.persistent.getWorldData(book_prefix..owner)
        for _,other in ipairs(book and book.orders or {}) do
            if other~=order and other.remote and (other.state=='active' or other.state=='ready') then
                for _,receipt in ipairs(other.remote.lot or {}) do
                    if receipt.id==id then return false end
                end
                for _,item in ipairs(other.remote.work and other.remote.work.item_ids or {}) do
                    if item==id then return false end
                end
            end
        end
    end
    return true
end

local function source_worker_available(worker)
    if shared_busy and shared_busy(worker.hist_figure_id,false) then return false end
    for owner in pairs(owner_index()) do
        local book=cached[owner] or dfhack.persistent.getWorldData(book_prefix..owner)
        if book and not available(book,worker.hist_figure_id) then return false end
    end
    return true
end

local function prepare_import(order,source,adv,worker,ids)
    local p=order.remote
    local work=p.work
    if work then
        local changed=update(work,adv,source)
        order.reason=work.reason
        if work.state=='stocked' then return work.item_ids,true end
        return nil,changed
    end
    local r=p.recipe or p.peer.recipe
    if worker.job.current_job or not source_worker_available(worker) then
        local reason='Waiting for the artisan to finish another job.'
        local changed=order.reason~=reason
        order.reason=reason
        return nil,changed
    end
    local station=cat.resolve(worker,source,r.station)
    if not station or not recipe_support().station_ready(worker,r,df.building.find(station.id)) then
        local reason='The workplace is unreachable.'
        local changed=order.reason~=reason
        order.reason=reason
        return nil,changed
    end
    local inputs={}
    for _,id in ipairs(ids or {}) do
        local it=df.item.find(id)
        if not it or dfhack.items.getOwner(it)~=worker then return end
        inputs[#inputs+1]=it
    end
    for _,it in ipairs(inputs) do it.flags.hidden,it.flags.forbid=false,false end
    local ok,plan,reason=pcall(recipe_support().plan,r,worker,nil,nil,ids and inputs,p.slot)
    if ok and plan and plan.mt==order.mt and plan.mi==order.mi then
        work={owner=order.owner,worker=worker.hist_figure_id,site=source.id,type=r.type,sub=r.sub,mt=plan.mt,mi=plan.mi,
            count=r.count,stack=r.stack,tool=r.tool,station=station,smithy=r.smithy,profession=r.profession,
            civ=r.civ,skill=r.skill,batch_output=r.batch_output,native_order=true,dimension=r.dimension,
            held={},state='active',phase='working',shared=true,system=2,reason='',last=now(),gather_remaining=0,
            remaining=work_ticks(worker,r),walk=math.ceil(distance(worker.pos,station.pos)/4)}
        p.work=work
        if pcall(deposit_native,work,adv,worker,plan) then
            order.phase,order.reason='source_preparing','The materials have arrived. I can begin the work.'
            return nil,true
        end
        if trade.rollback_deposit(worker,work.worker_held or {}) then p.work=nil
        else work.state,work.return_worker='failed',true end
    end
    for _,it in ipairs(inputs) do it.flags.hidden,it.flags.forbid=true,true end
    if not ok then error(plan,0) end
    reason=reason or 'The materials for a full batch are missing.'
    local changed=order.reason~=reason
    order.reason=reason
    return nil,changed
end

local function prepare_remote(order,source,adv,local_worker,ids)
    if local_worker then return prepare_import(order,source,adv,local_worker,ids) end
    local payload=order.remote
    local work=payload.work
    local worker
    if work then
        local figure=df.historical_figure.find(work.worker)
        worker=figure and df.unit.find(figure.unit_id)
        local changed=update(work,adv,source)
        if work.state=='stocked' and worker then
            local lot=deliveries().prepared_stock(order,worker,work.item_ids)
            if lot then return worker,lot,payload.source_shop,true end
        end
        order.phase='source_preparing'
        order.reason=work.reason~='' and work.reason or 'The other shop is preparing your order.'
        return nil,nil,nil,changed
    end
    local rules=reqscript('internal/resident-contracts/resident_order_rules')
    for _,artisan in ipairs(df.global.world.units.active) do
        local place=artisan.hist_figure_id>=0 and dfhack.units.getProfession(artisan)==df.profession.ARMORER and
            sites.local_site(artisan)
        local shop=place and place.id==source.id and deliveries().home_supply(artisan,source,true)
        if shop and gate.can_offer(artisan) and not artisan.job.current_job and source_worker_available(artisan) then
            local recipes=native_catalog(artisan,source,cat.stations(artisan,source),rules.for_profession(df.profession.ARMORER))
            for _,r in ipairs(recipes) do
                if r.smithy and r.type==order.type and r.sub==order.sub and r.material_type==order.mt and
                        r.material_index==order.mi and (r.batch_output or r.count)==order.count then
                    local building=df.building.find(r.station.id)
                    local plan=#building.jobs==0 and materials(artisan,r,nil)
                    if plan then
                        local total=work_ticks(artisan,r)
                        work={owner=order.worker,worker=artisan.hist_figure_id,site=source.id,
                            type=order.type,sub=order.sub,mt=order.mt,mi=order.mi,count=r.count,
                            tool=r.tool,station=r.station,smithy=r.smithy,batch_output=r.batch_output,
                            profession=r.profession,skill=r.skill,civ=r.civ,native_order=true,
                            shared=true,system=2,held={},state='active',phase='working',reason='',last=now(),
                            remaining=total,gather_remaining=0,walk=math.ceil(distance(artisan.pos,r.station.pos)/4)}
                        payload.work,payload.source_shop=work,shop
                        if not pcall(deposit_native,work,adv,artisan,plan) then
                            work.state='failed'
                            if work.worker_held and not trade.rollback_deposit(artisan,work.worker_held) then
                                work.return_worker=true
                            else payload.work=nil end
                        end
                        order.phase,order.reason='source_preparing','The other shop is preparing your order.'
                        return nil,nil,nil,true
                    end
                end
            end
        end
    end
end

local function update_remote(order,adv)
    local payload=order.remote
    local returned=payload.return_lot and dfhack.isMapLoaded() and deliveries().return_stock(order)
    if not payload.cancel_work then return deliveries().advance(order,adv,remote_item_unclaimed,prepare_remote) or returned end
    local work=payload.work
    local source=df.world_site.find(work.site)
    local figure=df.historical_figure.find(work.worker)
    local worker=figure and df.unit.find(figure.unit_id)
    local place=worker and sites.local_site(worker)
    if work.state=='stocked' or place and source and place.id==source.id and cancel_autonomous(work,worker) then
        payload.cancel_work=nil
        return true
    end
    return returned
end

local function update_order(o,adv,site)
    if o.remote then return update_remote(o,adv) end
    if o.return_worker then
        local hf=df.historical_figure.find(o.worker)
        local u=hf and df.unit.find(hf.unit_id)
        if worker_materials_returned(o,u) then o.return_worker=nil;return true end
    end
    if o.system==2 and not o.shared and o.state=='stocked' and not observing[o] and not o.split_unresolved and not trade.pending_split(o)
            and adv and o.owner==adv.hist_figure_id
            and o.item_ids and #o.item_ids>0 and dfhack.isMapLoaded() then
        -- Personal barter updates ownership through DF, including a purchase
        -- that places the goods inside an adventurer's bag.
        local bought=true
        for _,id in ipairs(o.item_ids) do
            local item=df.item.find(id)
            local owner=item and dfhack.items.getOwner(item)
            if not owner or owner.id~=adv.id then bought=false;break end
        end
        if bought then
            o.state='traded'
            o.reason=''
            local figure=df.historical_figure.find(o.worker)
            local worker=figure and df.unit.find(figure.unit_id)
            if memories and worker then memories.completed(o,worker,site,adv,false) end
            return true
        end
    end
    -- Older journals may have marked the artisan dead between creating the
    -- physical product and consuming the deposit. Finish that settlement too.
    local stock_interrupted=o.system==2 and o.state=='failed' and o.item_ids and outstanding_material(o)>0
    if o.state~='active' and o.state~='awaiting_stock' and not stock_interrupted then
        if o.hold then release_station(o); return not o.hold end
        return false
    end
    local hf=df.historical_figure.find(o.worker)
    local u=hf and df.unit.find(hf.unit_id)
    if stock_interrupted or not hf or hf.died_year>=0 or (u and dfhack.units.isDead(u)) then
        local previous,reason,hold=o.state,o.reason,o.hold
        release_station(o)
        if o.system==2 and o.item_ids then
            -- The product can already have been traded or carried away. Its
            -- recorded creation commits the raw material, even after death.
            local pending=outstanding_material(o)
            o.phase='finished'
            local function consume()
                trade.settle(o.held,nil)
                if o.worker_held then trade.settle(o.worker_held,nil) end
            end
            if (pending>0 or o.worker_held) and (not dfhack.isMapLoaded() or not pcall(consume)) then
                o.state='awaiting_stock';o.reason='The artisan died after making the goods. Material settlement is pending.'
            else
                o.state='failed';o.reason='The artisan died after making the goods.'
            end
            return o.state~=previous or o.reason~=reason or o.hold~=hold or outstanding_material(o)~=pending
        end
        o.reason=o.system==2 and 'The artisan has died.' or 'Craftsperson deceased. Claim a refund from the journal.'
        if o.smithy_work then smithies().stop(o,u) end
        o.state='failed'
        o.return_worker=not o.smithy_work and o.worker_held and not worker_materials_returned(o,u) or nil
        return true
    end
    local stamp=now()
    local elapsed=math.max(0,stamp-o.last)
    local oldphase,oldreason,oldhold=o.phase,o.reason,o.hold
    o.last=stamp
    if o.system==2 then
        local state,gather,offset=o.state,o.gather_remaining,o.calendar_shift_offset
        commission_progress(o,adv,site,u,elapsed,stamp)
        return elapsed>0 or oldphase~=o.phase or oldreason~=o.reason or oldhold~=o.hold or state~=o.state or
            gather~=o.gather_remaining or offset~=o.calendar_shift_offset
    elseif o.personal then
        if o.edge and not cat.has_edge(o,trade.inventory(adv)) then o.phase='blocked'; o.reason='An edged tool is needed to continue.'
        else
            if oldphase~='blocked' then advance(o,elapsed) end
            o.phase='working'; o.reason='Crafting'
        end
    elseif not workplace_loaded(o,adv,site) then
        release_station(o)
        o.walk_sample=nil
        -- A known unreachable shop cannot start producing when its map unloads.
        if not o.blocked then advance(o,elapsed); o.phase='away'; o.reason='Work continues while you are away' end
    else
        if oldphase=='away' then advance(o,elapsed); elapsed=0 end
        if o.state=='active' then
            local workplace_site=site and site.id==o.site and site or df.world_site.find(o.site)
            o.phase,o.reason=local_work(o,u,workplace_site,elapsed)
            o.blocked=o.phase=='blocked' or o.phase=='stalled'
            if o.phase=='blocked' then o.walk_sample=nil; release_station(o) end
        end
    end
    if o.state=='ready' then release_station(o); o.reason='' end
    return elapsed>0 or oldphase~=o.phase or oldreason~=o.reason or oldhold~=o.hold or o.state~='active'
end

function update(o,adv,site)
    local before=o.state
    local changed=update_order(o,adv,site)
    if not o.personal and not o.shared and not o.completion_notice and o.state~=before
            and (o.state=='ready' or o.state=='stocked') then
        o.completion_notice='pending'
        return true
    end
    return changed
end

function collect(o,adv,npc)
    assert(o.system~=2,'Use native barter with the artisan.')
    assert(not o.owner or o.owner==adv.hist_figure_id,'This order belongs to another adventurer.')
    assert(o.state=='ready' and npc.hist_figure_id==o.worker,'Collect the order from the original craftsperson.')
    local allowed,state=gate.can_transact(npc,adv)
    assert(allowed,gate.line(state))
    if not o.delivered then
        local made=trade.produce(adv,o,o.worker)
        o.item_ids={}
        for _,item in ipairs(made) do o.item_ids[#o.item_ids+1]=item.id end
        o.delivered=true
    end
    trade.settle(o.held,npc)
    o.state='collected'
    if memories and not o.personal then memories.completed(o,npc,sites.local_site(adv),adv,true) end
end

function cancel(o,adv,npc)
    if o.remote then return deliveries().cancel(o,adv,npc) end
    assert(not o.owner or o.owner==adv.hist_figure_id,'This order belongs to another adventurer.')
    assert(not o.delivered and not o.item_ids and (o.state=='active' or o.state=='failed' or o.state=='ready' or o.state=='awaiting_stock'),'This order is already settled.')
    if npc then
        local allowed,state=gate.can_transact(npc,adv)
        assert(allowed,gate.line(state))
    end
    if o.smithy_work or o.smithy_unverified then
        assert(smithies().stop(o,npc),'The smithy cannot verify the original materials or the finished goods.')
    end
    local memory=npc and memories
    local site=memory and sites.local_site(adv)
    local failed=o.reason==stock_failure or (o.blocked and o.reason=='The workplace is unreachable.')
    if memory and not o.refund_memory then o.refund_memory=memory.refund_context(o,npc,adv,site,failed) end
    -- A partial refund must never turn back into a collectible product.
    o.state='failed'
    o.reason=o.system==2 and 'Could not yet return the supplied material.' or 'Refund incomplete. Collect the rest of your deposit.'
    release_station(o)
    trade.release(adv,o.held)
    o.return_worker=o.worker_held and not worker_materials_returned(o,npc) or nil
    o.state='cancelled';o.reason=''
    if memory then memory.refunded(o,npc,adv,site) end
    o.refund_memory=nil
end

function recover_material(o,adv)
    assert(can_recover_material(o,adv.hist_figure_id),'There is no supplied material to reclaim here.')
    cancel(o,adv)
end
