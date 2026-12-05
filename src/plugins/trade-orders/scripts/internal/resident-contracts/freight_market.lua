-- Trade & Orders contributes speech to the actual listener and observes DF's personal barter.
--@ module=true
local econ=reqscript('internal/resident-contracts/adventure_economy')
local station=reqscript('internal/resident-contracts/freight_station')
local goods=reqscript('internal/resident-contracts/freight_goods')
local custody=reqscript('internal/resident-contracts/freight_custody')
local remote=reqscript('internal/resident-contracts/freight_remote')
local sites=reqscript('internal/resident-contracts/world_sites')
local merchandise=reqscript('internal/resident-contracts/freight_shop_merchandise')
local orders=reqscript('internal/resident-contracts/orders')
local retail=reqscript('internal/resident-contracts/freight_retail')
local procurement=reqscript('internal/resident-contracts/freight_procurement')
local policy=reqscript('internal/resident-contracts/trade_policy')
local commercial_news=reqscript('internal/resident-contracts/freight_news')
local consignments=reqscript('internal/resident-contracts/freight_consignments')
local calendar=reqscript('internal/resident-contracts/calendar')

local purposes={
    food='Their people need enough food to eat.',
    drink='Their people need more drink.',
    clothing='Their people need clothing.',
    winter_food='They are laying in food for the winter.',
    metal='Their smiths are waiting for metal to work.',
    smithing='Their smiths are waiting for metal to work.',
    timber='Their carpenters are waiting for timber.',
    stone='Their stoneworkers are waiting for stone.',
    cloth='Their clothiers need more cloth.',
    thread='Their weavers need more thread.',
    leather='Their leatherworkers need more hides.',
    ammunition='Their garrison needs ammunition.',
    project='Their builders need material to finish the work.',
    construction='Their builders need material to finish the work.',
    military='Their garrison needs equipment it can use.',
    livestock='They need supplies to keep their animals.',
    brewing='Their brewers need material for their next batch.',
    milling='Their millers need grain for the mill.',
    papermaking='Their paper makers are waiting for materials.',
    books='Their collection is waiting for these works.',
    art='They commissioned these works.',
    shop='Their shop is running short of wares.',
}

local function describe_buyer(context,terms)
    local buyer=terms.buyer and df.historical_figure.find(terms.buyer)
    if buyer then
        local name=dfhack.df2utf(dfhack.translation.translateName(buyer.name,true))
        if name~='' then context.reply(('%s asked for this load.'):format(name)) end
    end
    local why=purposes[terms.purpose]
    if why then context.reply(why) end
    if terms.due then context.reply(('They need it by %s.'):format(calendar.date(calendar.from_clock(terms.due)):match('^%S+'))) end
end

local function place(id)
    local s=df.world_site.find(id)
    return s and dfhack.df2utf(sites.name(s)) or tostring(id)
end

local function cargo(rows)
    local names={}
    for _,r in ipairs(rows) do
        local adjective=({'ordinary','well-crafted','finely-crafted','superior','exceptional','masterwork'})[r.quality+1] or 'ordinary'
        names[#names+1]=('%d %s %s'):format(r.count,adjective,goods.label(r.good))
    end
    return table.concat(names,', ')
end

local function entry(job,actor)
    local d=job.dock
    local note={('At %s I agreed to carry %s to %s.'):format(place(job.source),cargo(job.rows),place(job.dest))}
    if job.due then
        local day=calendar.date(calendar.from_clock(job.due)):match('^%S+')
        note[#note+1]=('They are expecting the goods by %s.'):format(day)
        if job.phase=='hauling' and calendar.now()>job.due then
            note[#note+1]='The day they were expecting me has passed.'
        end
    end
    if job.procurement then
        note[#note+1]=('The factor paid me %d for the road and gave me %d to spend at the shops.'):format(
            job.source_fee,job.purchase_budget)
        for _,row in ipairs(job.rows) do
            note[#note+1]=('At %s: %s, worth %d apiece, %d in all.'):format(procurement.supplier(row),
                cargo({row}),row.unit_price,row.count*row.unit_price)
        end
    else
        note[#note+1]=('The factor put %d in my hand and pointed out the load at %s.'):format(
            job.source_fee,station.pretty(d.pickup))
    end
    note[#note+1]=('I am to lay the goods down at %s and speak to the factor there.'):format(station.directions(actor,d.delivery))
    local receiver=df.historical_figure.find(job.receiver)
    if receiver then
        local name=dfhack.df2utf(dfhack.translation.translateName(receiver.name,true))
        if name~='' then note[#note+1]=('They told me to ask for %s, or a local officer who handles trade.'):format(name) end
    end
    if job.phase~='hauling' then
        note[#note+1]=('I gave my account in %s. They paid me %d for this end of the road.'):format(place(job.dest),job.dest_fee)
    end
    if job.evidence and job.evidence.kind=='carrier-declared-loss' then
        note[#note+1]='I told them I had lost the whole load. The factor sent word home.'
    end
    return {id='freight/'..job.id,title=('A load for %s'):format(place(job.dest)),status='',site=job.dest,lines=note}
end

local function learn_locations(actor,job)
    sites.learn_site(actor,job.source)
    sites.learn_site(actor,job.dest)
    local dock=job.dock
    if dock.pickup then sites.learn_site(actor,dock.pickup.site) end
    if dock.delivery then sites.learn_site(actor,dock.delivery.site) end
    if job.procurement then
        for _,row in ipairs(job.rows or {}) do
            if row.shop then sites.learn_site(actor,row.shop.site) end
        end
    end
end

-- The world ledger owns signed contracts. Recover missing notebook references
-- when a native retirement kept the world handoff but skipped the old notebook flush.
local function restore_journal(book,actor)
    local state=econ.get_state()
    if not state or not actor then return end
    local known,missing={},{}
    for _,id in ipairs(book.freight_journal or {}) do known[id]=true end
    for _,job in pairs(state.jobs) do
        if job.owner==actor.hist_figure_id and job.dock and (job.procurement or job.dock.pickup) then
            learn_locations(actor,job)
            if not known[job.id] then missing[#missing+1]=job.id end
        end
    end
    if #missing==0 then return end
    table.sort(missing)
    book.freight_journal=book.freight_journal or {}
    for _,id in ipairs(missing) do book.freight_journal[#book.freight_journal+1]=id end
    return true
end

function journal_rows(book,actor)
    local entries={}
    for _,id in ipairs(book.freight_journal or {}) do
        local j=econ.job(id)
        if j and j.owner==actor.hist_figure_id and j.dock and (j.procurement or j.dock.pickup) then entries[#entries+1]=entry(j,actor) end
    end
    return entries
end

local function is_convoy(npc)
    local ok,convoys=pcall(reqscript,'internal/resident-contracts/freight_convoys')
    return ok and convoys.assigned(npc)
end

local function native_shop(npc,site)
    local shop=station.shop(site,npc)
    if shop then
        if shop.role=='GeneralImports' or shop.role=='ImportedGoodsMarket' then return 'general' end
        return 'shop'
    end
    if station.official(npc,site) then
        local d=station.dock(site)
        local p=d and (d.depot or d.building and not d.shop and not d.holder) and station.locate(d,npc)
        if p and station.close(npc.pos,p,8) then return 'market' end
    end
end

local function current(context,dock)
    local a,b,n=context.check()
    local site=sites.local_site(a)
    assert(site and site.id==context.site.id and
        (dock and station.can_report(n,site,dock) or not dock and station.official(n,site))
        and policy.actor_trade(a,site,n),'The factor is no longer here.')
    return a,b,n,site
end

local function show_offers(context)
    local actor,_,official,site=current(context)
    local stock=procurement.catalogue(actor,site)
    if #stock==0 then
        context.reply('None of the shops here has a load I can send today.')
        context.finish()
        return
    end
    local options={}
    local offers=econ.contract_offers(site.id,actor.hist_figure_id,{
        issuer=official.hist_figure_id,issuer_personality=station.personality(official),stock_list=stock,
        for_destination=function(list,id,recipient)
            local destination=df.world_site.find(id)
            return destination and procurement.for_destination(list,destination,recipient) or {}
        end,
    })
    for _,terms in ipairs(offers) do
        local destination=df.world_site.find(terms.dest)
        local dock=terms.dock and terms.dock.delivery
        if destination and dock then
            local load=cargo(terms.rows)
            options[#options+1]=context.navigation(('Tell me about the load of %s for %s.'):format(load,place(terms.dest)),'freight road',function()
                describe_buyer(context,terms)
                for _,row in ipairs(terms.rows) do
                    local worth=math.floor(row.count*row.base*(1+row.quality*0.25)+0.5)
                    context.reply(('Buy %s at %s. Allow %d apiece, %d for the lot.'):format(
                        cargo({row}),procurement.supplier(row),row.unit_price,row.count*row.unit_price))
                    if worth~=row.count*row.unit_price then
                        context.reply(('I reckon those goods themselves are worth about %d.'):format(worth))
                    end
                end
                context.reply(('Leave it at %s, then give the factor there your account.'):format(station.pretty(dock)))
                local receiver=df.historical_figure.find(terms.receiver)
                if receiver then
                    local name=dfhack.df2utf(dfhack.translation.translateName(receiver.name,true))
                    if name~='' then context.reply(('Ask for %s about this delivery.'):format(name)) end
                end
                context.reply(('I can give you %d for the purchases, and %d for this end of the road.'):format(
                    terms.purchase_budget,terms.source_fee))
                local function agree()
                    local carrier,book,issuer,s=current(context)
                    if issuer.hist_figure_id~=terms.issuer then return end
                    local fresh=procurement.for_destination(procurement.catalogue(carrier,s),destination,terms.receiver)
                    local order=econ.sign(terms,carrier.hist_figure_id,{stock_list=fresh,transfer=function(total,bill)
                        local currency=bill.purchase_mint
                        return currency and goods.disburse(issuer,carrier,total,currency,bill)~=nil
                    end})
                    if order then
                        book.freight_journal=book.freight_journal or {}
                        book.freight_journal[#book.freight_journal+1]=order.id
                        learn_locations(carrier,order)
                        context.save()
                        context.reply('Here are your road pay and the money for the shops.')
                    else context.reply('Those terms no longer stand. Let me check the shops and my purse again.') end
                    context.finish()
                end
                context.page({context.choice('I will carry it.','agree carry freight',agree),
                    context.choice('I will leave it for someone else.','decline freight',context.finish)},context.finish)
            end)
        end
    end
    if #options==0 then context.reply('I have no load to entrust to you today.');context.finish();return end
    context.page(options,context.finish)
end

local function report(context,id,declared_loss)
    local j=econ.job(id)
    if not j or not j.dock then return end
    local a,_,n,site=current(context,j.dock.delivery)
    if j.owner~=a.hist_figure_id or j.dest~=site.id then return end
    if j.procurement_checkout then
        context.reply('I still need to return the previous goods or coins.')
        context.finish()
        return
    end
    local p=station.locate(j.dock.delivery,a)
    if p then custody.observe(j,a,p) end
    if declared_loss then
        local record=custody.book().orders[tostring(id)]
        if record and (next(record.lots or {}) or record.remote and next(record.remote.items or {})) then
            context.reply('Some goods have reached us. We will count what you brought.')
            declared_loss=false
        end
    end
    local paid=econ.report(id,a.hist_figure_id,n.hist_figure_id,site.id,{authorized=true,
        receiver_personality=station.personality(n),declared_loss=declared_loss,transfer=function(amount)
            local currency=econ.currency(site.id)
            return currency and goods.disburse(n,a,amount,currency)~=nil
        end})
    if paid then
        if paid.phase=='reported' then
            custody.tell(paid,n,site)
            if p then remote.capture(paid,site,p) end
        end
        context.reply(('Here is your pay for the road, %d. You may be on your way.'):format(paid.dest_fee))
        if declared_loss and paid.phase=='settled' then
            context.reply('I will send word that the whole load was lost. I have no more work for you until word gets back.')
        elseif p and station.official(n,site)=='manager' and custody.count(paid,n,a,site,p,true) then
            context.reply('I have seen what came in. I shall send word of it.')
        end
    else context.reply('I cannot settle the carriage here just now.') end
    context.finish()
end

function dialogue_options(_,a,b,n,context)
    local site=context.site
    if not site or not n or not a or is_convoy(n) then return end
    commercial_news.dialogue(a,n,site,context)
    if not policy.actor_trade(a,site,n) then return end
    if station.official(n,site) then
        context.add(context.navigation('Is there a load my company could carry?','caravan load freight',function()
            show_offers(context)
        end))
    end
    do
        local pending={}
        for _,id in ipairs(b.freight_journal or {}) do
            local j=econ.job(id)
            if j and j.phase=='hauling' and j.owner==a.hist_figure_id and j.dest==site.id and j.dock
                    and station.can_report(n,site,j.dock.delivery) then pending[#pending+1]=j end
        end
        if #pending>0 then
            local function choose_load(lost)
                if #pending==1 then report(context,pending[1].id,lost);return end
                local rows={}
                for _,j in ipairs(pending) do
                    rows[#rows+1]=context.choice(('The load from %s.'):format(place(j.source)),'load source',
                        function() report(context,j.id,lost) end)
                end
                context.page(rows,context.finish)
            end
            context.add(context.choice('I have come to report the delivery.','report freight delivery',function()
                choose_load(false)
            end))
            context.add(context.choice('I lost the whole load on the road.','report lost cargo',function()
                choose_load(true)
            end))
        end
    end
    local shop=native_shop(n,site)
    if shop=='market' then
        consignments.menu(a,n,site,context,function(merchant,place) return native_shop(merchant,place)=='market' end)
    end
    local pack_offer=goods.pack_offer(n,site,shop=='market')
    if pack_offer then
        context.add(context.open_barter('May I buy a pack animal?',function()
            local _,_,seller=context.check()
            return goods.prepare_pack(seller,site,native_shop(seller,site)=='market',pack_offer)
        end,'buy pack animal'))
    end
end

local function prepare_personal_barter(actor,merchant,site)
    if not site or is_convoy(merchant) or not policy.actor_trade(actor,site,merchant) then return end
    local kind=native_shop(merchant,site)
    if not kind then return end
    local shop=station.shop(site,merchant)
    if shop then merchandise.prepare(merchant,site,shop,orders.reserved_shop_items()) end
    goods.stock_shop(merchant,site,kind=='general',shop and shop.role)
end

function barter_pre(b,actor,book,context)
    local seller=b.merchant
    local site=context.site
    if site and seller and actor and b.personal and not b.demand_only and not context.pack_cargo and not is_convoy(seller) then
        local reason=policy.barter_refusal(b,actor,seller,site)
        if reason then return reason end
    end
    -- The broker's remaining physical stack also backs paid, uncollected
    -- titles. Other native barter and commission paths cannot bypass it.
    local listed,carried=consignments.wares()
    for side=0,1 do
        for i,it in ipairs(b.good[side]) do
            if b.goodflag[side][i].selected and carried[tostring(it.id)] then
                return 'The wares must be sold on their own account.'
            end
            if b.goodflag[side][i].selected and listed[tostring(it.id)]
                    and (side~=0 or not site or not actor or not seller or not b.personal or b.demand_only
                        or context.remote_checkout or context.pack_cargo or is_convoy(seller)) then
                return 'The wares must be sold on their own account.'
            end
        end
    end
    if context.remote_checkout then return end
    if site and seller and actor and b.personal and not b.demand_only and not context.pack_cargo and not is_convoy(seller) then
        local sale,refusal=consignments.prepare(b,actor,site,native_shop(seller,site)=='market')
        if refusal then return refusal end
        if sale then context.consignment=sale;return end
    end
    if b.personal and not b.demand_only and b.your_trader and b.your_trader.id==actor.id and seller
            and site and not is_convoy(seller) then
        local plan=procurement.purchase(b,actor,site)
        if plan then
            context.procurement=plan
            local payment,refusal=procurement.tender(b,actor,plan)
            if refusal then return refusal end
            if payment then
                context.procurement_payment=payment
                return
            end
        end
        if native_shop(seller,site) or goods.sells_registered_stock(b,seller,site) then
            return goods.insufficient_offer(b,seller,site)
        end
    end
end

function barter_commit(barter,actor,_,context)
    if context.consignment then
        local complete=econ.batch(consignments.checkout,context.consignment,actor,context.merchant,context.site)
        return {completed=complete,message=complete and 'Here are the wares you bought.' or 'I could not complete the exchange.'}
    end
    local payment=context.procurement_payment
    if not payment then return end
    local seller=context.merchant
    local snap=goods.capture(barter,actor,seller,context.site,false)
    if not snap then return end
    local checkout,why=procurement.checkout(context.procurement,payment,actor,seller)
    if not checkout then return {completed=false,message=why} end
    goods.finish_procurement(snap,barter,actor,seller,context.procurement,checkout,payment)
    return {completed=true,message='That settles the goods on your bill.'}
end

function barter_before(b,actor,book,context)
    if context.remote_checkout then return end
    local seller=b.merchant
    local site=actor and sites.local_site(actor)
    if not b.personal or b.demand_only or not site or not seller or is_convoy(seller) or not (context.procurement or native_shop(seller,site)
            or goods.sells_registered_stock(b,seller,site) or goods.pack_offer(seller,site,false))
            or not b.your_trader or b.your_trader.id~=actor.id then return end
    local snapshot=goods.begin_sale(b,actor,seller,site,context.procurement)
    if context.place_on_ground and snapshot then
        context.ground_pending=function() return goods.sale_pending(snapshot) end
    end
    return snapshot
end

function barter_after(snap,b,actor)
    if snap and actor then goods.finish_sale(snap,actor) end
end

local function observe_docks(book,actor,site,transfer)
    for _,id in ipairs(book.freight_journal or {}) do
        local j=econ.job(id)
        if j and j.dock and j.dest==site.id and (j.phase=='hauling' or j.phase=='reported') then
            local p=station.locate(j.dock.delivery,actor)
            if p and (transfer and station.close(actor.pos,p,0) or not transfer and
                    (station.close(actor.pos,p,12) or j.phase=='reported')) then
                custody.observe(j,actor,p)
                if not transfer and j.phase=='reported' then custody.passing(j,actor,site,p) end
            end
        end
    end
end

local function ground_transfer(actor)
    local book=reqscript('resident-contracts').get_book(actor)
    if not (book and book.freight_journal and #book.freight_journal>0) then return end
    local site=sites.local_site(actor)
    if site then observe_docks(book,actor,site,true) end
end

function update(book,actor,site)
    merchandise.observe(df.global.game.main_interface.adventure.barter)
    retail.update(site)
    commercial_news.observe(actor,site)
    if not site then return end
    goods.retry_sale(actor)
    procurement.recover(actor,site)
    consignments.recover(actor)
    observe_docks(book,actor,site,false)
end

hooks={restore=restore_journal,background=function(_,adv,site) remote.update(adv,site) end,dialogue_options=dialogue_options,journal_rows=journal_rows,barter_pre=barter_pre,barter_commit=barter_commit,barter_before=barter_before,
    barter_after=barter_after,prepare_personal_barter=prepare_personal_barter,ground_transfer=ground_transfer,
    update=update,closed=custody.checkpoint,world_unloaded=function()
        retail.reset();custody.reset();commercial_news.reset()
    end}

overlays={manifest=reqscript('internal/resident-contracts/freight_manifest').Manifest}
