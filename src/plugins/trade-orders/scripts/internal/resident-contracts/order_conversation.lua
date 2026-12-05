-- Commission discussions inside the native Adventure talk menu.
--@ module=true
local orders=reqscript('internal/resident-contracts/orders')
local calendar=reqscript('internal/resident-contracts/calendar')
local crops=reqscript('internal/resident-contracts/crop_calendar')
local catalog=reqscript('internal/resident-contracts/catalog')
local trade=reqscript('internal/resident-contracts/trade')
local wait=reqscript('internal/resident-contracts/order_wait')
local sites=reqscript('internal/resident-contracts/world_sites')
local function utf(text) return utf8.len(text) and text or dfhack.df2utf(text) end

local batch_templates={
    days='Making one batch takes about %d days.',
    hours='Making one batch takes about %d hours.',
    minutes='Making one batch takes about %d minutes.',
    moment='Making one batch takes a moment.',
}
local gather_templates={
    days='Gathering the first batch takes about %d days.',
    hours='Gathering the first batch takes about %d hours.',
    minutes='Gathering the first batch takes about %d minutes.',
    moment='Gathering the first batch takes a moment.',
}
local remaining_work={
    days='About %d days of work remain.',
    hours='About %d hours of work remain.',
    minutes='About %d minutes of work remain.',
    moment='Only a moment of work remains.',
}

local function seed_forecast(r,tick)
    if r.type~=df.item_type.SEEDS then return end
    local raw=crops.raw_for_material(r.mt,r.mi)
    return raw and crops.forecast(raw,tick or calendar.native_now())
end

local function seed_hint(forecast)
    if not forecast then return end
    local seasons=table.concat(forecast.seasons,', ')
    if forecast.mature then
        return ('Sow in %s. With the right ground, sow on %s for a harvest around %s.'):format(
            seasons,calendar.date(forecast.sow),calendar.date(forecast.mature))
    end
    if #forecast.seasons>0 then
        return ('Sow in %s. There is no full growing window under these conditions.'):format(seasons)
    end
end

function dialogue_options(_,actor,book,listener,context)
    if not context.is_resident then return end
    local choice,navigation,page=context.choice,context.navigation,context.page
    local check,reply,finish=context.check,context.reply,context.finish
    local merchandise,ask_order
    local function describe_seed(r,tick)
        local forecast=seed_forecast(r,tick)
        if not forecast then return end
        local hint=seed_hint(forecast)
        if hint then reply(hint) end
        if forecast.above and forecast.below then reply('These seeds can grow above or below ground.')
        elseif forecast.above then reply('These seeds grow above ground.')
        elseif forecast.below then reply('These seeds grow below ground.') end
        reply('The harvest estimate starts with sowing. The order has its own collection time.')
    end

    local function discuss_recipe(r)
        local a,b,npc=check()
        local willing,response=orders.commission_response(b,a,npc,r)
        reply(response)
        if not willing then page({},merchandise);return end
        describe_seed(r)
        local function quote(raw,waiting_for_supply)
            local raw_id=raw and raw.id
            local terms=orders.commission_terms(b,a,npc,r,raw)
            reply(('I would ask at least %d per item in barter.'):format(terms.price))
            if terms.material_credit and terms.material_credit>0 then
                reply(('I have taken %d off the batch price for the material I will actually use.'):format(terms.material_credit))
            end
            local work=orders.work_ticks(npc,r)
            local preparation=orders.preparation_ticks(r,raw,work)
            reply(calendar.format(work,batch_templates))
            if preparation>0 then reply(calendar.format(preparation,gather_templates)) end
            local ready=not waiting_for_supply and orders.estimated_completion(calendar.native_now(),work+preparation)
            if ready then reply(('Estimated pickup if work proceeds on schedule: %s.'):format(calendar.date(ready))) end
            describe_seed(r,ready)
            local function accept(wait_here)
                local adv,book,supplier=check()
                local o=orders.commission(book,adv,supplier,r,raw_id,terms,waiting_for_supply)
                context.save()
                if o.await_materials then reply('I will start once I have the materials for this batch.')
                else reply('I will '..utf(o.name)..'. When the goods are ready, we can trade.') end
                if wait_here and not wait.start(o,adv,supplier) then
                    reply('I will keep the order for you to collect later.')
                end
                finish()
            end
            local options={choice('I agree to those terms.','agree order',function() accept(false) end,'accept')}
            if r.policy and orders.can_wait(a,npc,r,raw) then
                reply('I can start while you wait.')
                options[1]=choice('I agree. I will collect it later.','agree order later',function() accept(false) end)
                options[2]=choice('I agree. I will wait here.','agree order wait',function() accept(true) end)
            end
            page(options,function() discuss_recipe(r) end)
        end
        local rows={}
        local function supplied(item)
            if r.policy then return orders.materials(npc,r,item,a) end
            return item and catalog.matches(r,item) or not item and not r.needs_material
        end
        local resident_material,reason=supplied(nil)
        if r.smithy then
            local building=df.building.find(r.station.id)
            if building and #building.jobs>0 then reply('The forge is occupied by another job.') end
        end
        if not resident_material then
            if r.smithy then
                if reason then reply(reason) end
                rows[#rows+1]=choice('Put in the order and wait for the materials.', 'wait for supplies',function() quote(nil,true) end)
            else reply('I cannot source the material here. Can you supply it?') end
        else
            if r.smithy then
                rows[1]=choice('Use your own materials for the batch.', 'use smithy materials',function() quote(nil) end)
            else
                reply('I can do that. Shall I gather the materials?')
                rows[1]=choice('Yes, please gather the materials.', 'gather',function() quote(nil) end)
            end
        end
        for _,it in ipairs(trade.inventory(a)) do
            local accepted,why=supplied(it)
            if accepted then
                local id=it.id
                rows[#rows+1]=choice('Use my '..dfhack.df2utf(dfhack.items.getDescription(it,0))..'.',
                    'supply material',function()
                        local actor=check()
                        for _,material in ipairs(trade.inventory(actor)) do
                            if material.id==id and supplied(material) then quote(material);return end
                        end
                        reply('The supplied material has changed.')
                        discuss_recipe(r)
                    end)
            elseif why and why~='The materials for a full batch are missing.' then reason=why end
        end
        if #rows==0 and reason then reply(reason) end
        page(rows,merchandise)
    end

    local function name_stops(route)
        local names={}
        for i=#route.legs,1,-1 do
            local site=df.world_site.find(route.legs[i].from)
            if site then names[#names+1]=utf(sites.name(site)) end
        end
        return table.concat(names,', ')
    end

    local function discuss_delivery(spec)
        local rows={}
        for _,route in ipairs(spec.routes) do
            local source=route.seller_name and ('Ask %s in %s for supplies.'):format(route.seller_name,route.name)
                or ('Ask for supplies in %s.'):format(route.name)
            rows[#rows+1]=choice(source,'ask for shipment',function()
                local terms=orders.remote_quote(spec,route)
                reply(('Goods %d, road freight %d, handling %d. The whole order is %d in coins.'):
                    format(terms.price,terms.freight,terms.handling,terms.total))
                reply(('The goods will come from %s, then pass through %s.'):format(route.name,name_stops(route)))
                if spec.recipe then
                    reply(('I will use the shipment of %s to make your order here.'):format(
                        reqscript('internal/resident-contracts/freight_goods').label(spec.good)))
                end
                reply(('If the goods left today, the earliest estimate would be %s.'):
                    format(calendar.date(terms.earliest)))
                reply('I will confirm the original goods and their carrier before I promise a pickup date.')
                page({choice('I agree to those terms.','agree shipment',function()
                    local adv,book,merchant=check()
                    local order=orders.remote_commission(book,adv,merchant,spec,route,terms)
                    context.save()
                    reply(utf(order.reason))
                    finish()
                end,'accept')},function() discuss_delivery(spec) end)
            end)
        end
        page(rows,merchandise)
    end

    function merchandise()
        local a,b,npc=check()
        local rows={}
        -- Follow-up questions lead straight to the current work or the native
        -- barter screen. The separate order card holds the customer's history.
        local outstanding, finished, prepaid
        for i=#b.orders,1,-1 do
            local o=b.orders[i]
            if o.worker==npc.hist_figure_id then
                if o.remote then
                    if o.state=='ready' or o.state=='active' or o.state=='failed' then
                        rows[#rows+1]=choice(('How is my shipment of %s?'):format(utf(o.name)),
                            'shipment progress',function() ask_order(o) end)
                    end
                else
                    if o.system~=2 and o.state=='ready' and not prepaid then prepaid=o end
                    if o.state=='stocked' and not finished then finished=o end
                    if (o.state=='active' or o.state=='awaiting_stock' or o.state=='failed') and not outstanding then outstanding=o end
                end
            end
        end
        if prepaid then rows[#rows+1]=choice('May I collect my prepaid order?', 'collect',function() ask_order(prepaid) end) end
        if finished then rows[#rows+1]=choice('May we trade for my finished goods?', 'trade goods',function() ask_order(finished) end) end
        if outstanding then rows[#rows+1]=choice('How is my commission coming along?', 'order progress',function() ask_order(outstanding) end) end
        local site=sites.local_site(a)
        local goods,shop_reason=catalog.list(npc,site,false,orders.native_catalog)
        for _,r in ipairs(goods) do
            local label='Could you '..utf(r.name)..'?'
            local forecast=seed_forecast(r)
            if forecast and #forecast.seasons>0 then
                local seasons=table.concat(forecast.seasons,', ')
                if forecast.mature then
                    label=('Could you %s? Sow in %s. Harvest around %s.'):format(utf(r.name),seasons,calendar.date(forecast.mature))
                else
                    label=('Could you %s? Sow in %s. No full growing window.'):format(utf(r.name),seasons)
                end
            end
            local option=choice(label,'request item '..utf(r.name),function() discuss_recipe(r) end)
            option.speech='Could you '..utf(r.name)..'?'
            rows[#rows+1]=option
        end
        if shop_reason then reply(shop_reason) end
        local deliveries,reason=orders.remote_catalog(npc,site,goods)
        if reason and #goods==0 then reply(reason) end
        if #deliveries>0 then
            rows[#rows+1]=navigation('What can you order through your trading partners?', 'order shipment',function()
                local choices={}
                for _,spec in ipairs(deliveries) do
                    local label=spec.recipe and ('Can you import the material to make %s?'):format(spec.description)
                        or ('Can you bring in %d of %s?'):format(spec.count,spec.description)
                    choices[#choices+1]=choice(label,
                        'select shipment goods',function() discuss_delivery(spec) end)
                end
                page(choices,merchandise)
            end)
        end
        if #goods>0 then reply('This is what I can make or gather here. What do you need?')
        elseif #rows==0 and not shop_reason then reply('I have no suitable work or supplies here.') end
        page(rows,finish)
    end
    function ask_order(o)
        local a,_,npc=check()
        local rows={}
        if o.remote then
            reply(utf(o.reason))
            local terms=o.remote.terms
            reply(('Goods %d, road freight %d, handling %d. The whole order is %d in coins.'):
                format(terms.price,terms.freight,terms.handling,terms.total))
            local imports=o.remote.import_id and reqscript('internal/resident-contracts/shop_imports')
            local other=imports and imports.diversion(o)
            if other then
                rows[#rows+1]=choice('Is there another way to bring it here?', 'ask for a detour',function()
                    reply(('The goods will come from %s, then pass through %s.'):format(o.remote.route.name,name_stops(other)))
                    reply(('By that road the total is %d coins. I would expect the goods around %s.'):format(
                        other.total,calendar.date(other.earliest)))
                    page({choice('I agree to those terms.','accept detour',function()
                        check()
                        imports.reroute(o,other)
                        context.save()
                        finish()
                    end,'accept')},function() ask_order(o) end)
                end)
            end
            if o.remote.cash then
                rows[#rows+1]=choice('Finish settling the coins I already handed over.', 'collect shipment',function()
                    local adv,_,merchant=check()
                    local done,reason=orders.remote_checkout(o,adv,merchant)
                    context.save()
                    if done then reply('Here are the original goods.');finish()
                    else reply(reason);ask_order(o) end
                end,'accept')
            elseif o.state=='ready' and not o.remote.native_pending then
                rows[#rows+1]=context.open_barter('I would like to pay for the shipment.',function()
                    local adv,_,merchant=check()
                    if orders.show_remote_barter(o,adv,merchant) then return true end
                    reply('I cannot lay out the whole shipment for you just now.')
                    return false
                end,'collect shipment trade')
            end
            if not o.remote.cash and not o.remote.native_pending then
                rows[#rows+1]=choice('Let us cancel this order.', 'cancel shipment',function()
                    local adv,_,merchant=check()
                    orders.cancel(o,adv,merchant);context.save();reply('Very well.');finish()
                end)
            end
            rows[#rows+1]=choice('Thank you. That is all.', 'return', finish)
            page(rows,merchandise)
            return
        end
        if o.system==2 and o.state=='stocked' then
            reply('Your order is in my goods. Let us trade.')
            if type(o.price)=='number' then reply(('Our agreed minimum is %d per item.'):format(o.price)) end
            rows[#rows+1]=context.open_barter('May I see your goods?')
        elseif o.system==2 and o.state=='awaiting_stock' and o.smithy and not o.item_ids then
            reply(o.reason and o.reason~='' and utf(o.reason) or 'Working at the workshop')
        elseif o.system==2 and o.state=='awaiting_stock' then
            reply('I have finished the work. Let me set the goods out.')
        elseif o.system~=2 and o.state=='ready' then
            reply('I have kept the item you already paid for.')
            rows[#rows+1]=choice('I am here to collect it.', 'collect',function()
                local actor,_,maker=check()
                orders.collect(o,actor,maker); context.save(); finish()
            end)
        else reply(o.reason and o.reason~='' and utf(o.reason) or 'I am still working on it.') end
        if o.await_materials then
            for _,item in ipairs(trade.inventory(a)) do
                local terms=orders.pending_supply_terms(o,a,npc,item)
                if terms then
                    local id=item.id
                    rows[#rows+1]=choice('Use my '..dfhack.df2utf(dfhack.items.getDescription(item,0))..'.', 'supply pending material',function()
                        reply(('I would ask at least %d per item in barter.'):format(terms.price))
                        if terms.material_credit>0 then
                            reply(('I have taken %d off the batch price for the material I will actually use.'):format(terms.material_credit))
                        end
                        page({choice('I agree to those terms.','agree order supply',function()
                            local fresh,_,smith=check()
                            for _,raw in ipairs(trade.inventory(fresh)) do
                                if raw.id==id and orders.supply_pending(o,fresh,smith,raw,terms) then
                                    context.save();ask_order(o);return
                                end
                            end
                            reply('The supplied material has changed.')
                            context.save();ask_order(o)
                        end,'accept')},function() ask_order(o) end)
                    end)
                end
            end
        elseif o.state=='active' then
            local work=(o.gather_remaining or 0)+(o.remaining or 0)+(o.walk or 0)
            if work>0 then reply(calendar.format(work,remaining_work)) end
            if work>0 and not o.blocked and (o.phase~='paused' or o.reason=='Off duty') then
                local ready=orders.estimated_completion(calendar.native_now(),work)
                reply(('Estimated pickup if work proceeds on schedule: %s.'):format(calendar.date(ready)))
            end
        end
        if o.system==2 and type(o.price)=='number' and o.state~='stocked' then reply(('Our agreed minimum is %d per item.'):format(o.price)) end
        if o.immediate and orders.wait_here(o,a,npc) then
            rows[#rows+1]=choice('I will wait here while you work.','wait order',function()
                local actor,_,maker=check()
                finish()
                wait.start(o,actor,maker)
            end)
        end
        if o.state=='active' or o.state=='failed' or (o.state=='awaiting_stock' and orders.can_recover_material(o,a.hist_figure_id)) then
            rows[#rows+1]=choice('Let us cancel this order.', 'cancel',function()
                local actor,_,maker=check()
                orders.cancel(o,actor,maker); context.save(); reply('Very well.'); finish()
            end)
        end
        rows[#rows+1]=choice('Thank you. That is all.', 'return', finish)
        page(rows,merchandise)
    end

    local root=choice('Order goods (new menu)','order goods',merchandise)
    root.identify_resident=true
    root.speech='What could you make or gather for me?'
    context.add(root)
end
