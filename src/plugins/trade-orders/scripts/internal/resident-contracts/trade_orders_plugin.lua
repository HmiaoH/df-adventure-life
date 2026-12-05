-- Player commissions, shipment pickup and native barter settlement.
--@ module=true
local orders=reqscript('internal/resident-contracts/orders')
local order_conversation=reqscript('internal/resident-contracts/order_conversation')
local deliveries=reqscript('internal/resident-contracts/shop_delivery')
local wait=reqscript('internal/resident-contracts/order_wait')
local ui=reqscript('internal/resident-contracts/ui')
local trade=reqscript('internal/resident-contracts/trade')
local feedback=reqscript('internal/resident-contracts/feedback')

-- Earlier journals stored some display tokens in the language of the running game.
local legacy_cup = '\u{96d5}\u{523b}\u{6728}\u{676f}'
local legacy_reason = {
    ['\u{5de5}\u{574a}\u{4e0d}\u{53ef}\u{8fbe}\u{ff0c}\u{53ef}\u{7b49}\u{5019}\u{6216}\u{9000}\u{6b3e}'] = 'Workshop unreachable. Wait or request a refund.',
    ['\u{8ba2}\u{5355}\u{4e2d}\u{65ad}\u{ff0c}\u{8bf7}\u{5728}\u{65e5}\u{5fd7}\u{53d6}\u{56de}\u{94b1}\u{6599}'] = 'Order interrupted. Recover your deposit from the journal.',
    ['\u{7b49}\u{5f85}\u{5de5}\u{5320}\u{8fd4}\u{56de}'] = 'Waiting for the craftsperson to return',
    ['\u{7b49}\u{5f85}\u{5de5}\u{5320}\u{7ed3}\u{675f}\u{5f53}\u{524d}\u{5de5}\u{4f5c}'] = 'Waiting for the craftsperson to finish another job',
    ['\u{6b63}\u{5728}\u{524d}\u{5f80}\u{5de5}\u{574a}'] = 'Walking to the workshop',
    ['\u{6b63}\u{5728}\u{5de5}\u{574a}\u{5236}\u{4f5c}'] = 'Working at the workshop',
    ['\u{5236}\u{4f5c}\u{4e2d}'] = 'Crafting',
    ['\u{5de5}\u{5320}\u{5df2}\u{6545}\u{ff0c}\u{53ef}\u{5728}\u{65e5}\u{5fd7}\u{9000}\u{6b3e}'] = 'Craftsperson deceased. Claim a refund from the journal.',
    ['\u{9700}\u{8981}\u{5229}\u{5668}\u{624d}\u{80fd}\u{7ee7}\u{7eed}'] = 'An edged tool is needed to continue.',
    ['\u{79bb}\u{573a}\u{5236}\u{4f5c}\u{4e2d}'] = 'Work continues while you are away',
    ['\u{9000}\u{6b3e}\u{5c1a}\u{672a}\u{5b8c}\u{6210}\u{ff0c}\u{53ef}\u{7ee7}\u{7eed}\u{53d6}\u{56de}\u{94b1}\u{6599}'] = 'Refund incomplete. Collect the rest of your deposit.',
}

local function normalize_name(record, field)
    local value = record[field]
    if value and not utf8.len(value) then record[field] = dfhack.df2utf(value) end
end

local function restore(b,adv)
    b.orders=b.orders or {}
    orders.track_book(adv.hist_figure_id,b,true)
    for _,order in ipairs(b.orders) do orders.learn_locations(b,adv,order) end
    if b.orders_text_version then return false end
    for _,o in ipairs(b.orders) do
        if o.name == legacy_cup and o.type == df.item_type.GOBLET and o.sub == -1 and
                o.count == 1 and o.edge and not o.station then
            o.name = 'carve wooden cup'
        end
        o.reason = legacy_reason[o.reason] or o.reason
        normalize_name(o, 'worker_name')
    end
    b.orders_text_version=1
    return true
end

local function settle(book,adv,site)
    local changed=false
    for _,order in ipairs(book.orders) do
        if (adv or not order.personal) and orders.update(order,adv,site) then changed=true end
        if feedback.completion(adv,order,'Your commission for %s is ready.') then changed=true end
    end
    return changed
end

local function start()
    if eventful then return end
    eventful=require('plugins.eventful')
    eventful.onJobCompleted.resident_contracts_commissions=function(job)
        if not dfhack.isWorldLoaded() or not dfhack.world.isAdventureMode() then return end
        local worker=dfhack.job.getWorker(job)
        if worker and worker.hist_figure_id>=0 then orders.observe_native_job(job,worker) end
    end
    eventful.enableEvent(eventful.eventType.JOB_COMPLETED,0)
end

local function barter_pre(barter,actor,book,context)
    local restriction=orders.reserved_shipment_offer(barter,actor,context)
    if restriction then return restriction end
    if context.remote_checkout then return end
    local due,offered,partial,reason=trade.commission_offer(barter,book.orders,actor)
    if not due then return end
    if offered<due then
        return ('I would need at least %d for everything you selected. You offered %d.'):format(due,offered)
    end
    if reason then return reason end
    for _,split in ipairs(partial) do if trade.pending_split(split.order) then return true end end
    context.commission_splits=partial
end

local function barter_commit(_,actor,_,context)
    local checkout=context.remote_checkout
    local coins=checkout and checkout.pending.selected_coins
    if not coins then return end
    local done,reason=deliveries.checkout(checkout.order,actor,context.merchant,coins)
    context.save()
    return {completed=done,message=done and 'Here are the original goods.' or reason}
end

local function barter_before(barter,actor,book,context)
    if context.remote_checkout then
        local checkout=context.remote_checkout
        checkout.order.remote.native_pending=checkout.pending
        context.save()
        return checkout
    end
    if context.commission_splits then
        trade.watch_commission_split(context.commission_splits,barter.merchant,actor,context.save)
    end
    orders.watch_delivery(barter,actor,book,context.save)
end

local function barter_after(checkout,_,actor,_,context)
    local order,pending=checkout.order,checkout.pending
    if deliveries.confirm_barter(order,actor,context.merchant) then context.save();return end
    dfhack.timeout(12,'frames',function()
        if not dfhack.isMapLoaded() or order.remote.native_pending~=pending then return end
        local customer=dfhack.world.getAdventurer()
        local merchant=df.unit.find(pending.merchant)
        if customer and customer.id==pending.actor and merchant and
                deliveries.observe_barter(order,customer,merchant) then context.save() end
    end)
end

local function reset()
    wait.stop()
    deliveries.stop_showing()
end

local function conversation_input(keys)
    if keys.LEAVESCREEN or keys._MOUSE_R then return wait.input(keys) end
end

local function status(book)
    print(('Orders: %d'):format(#book.orders))
end

hooks={restore=restore,saved=orders.track_book,background=orders.update_other_books,start=start,settle=settle,
    release=orders.release_local,world_release=orders.release_local,reset=reset,world_unloaded=orders.reset_world,
    map_tick=deliveries.update_barter,
    status=status,dialogue_options=order_conversation.dialogue_options,journal_rows=ui.journal_rows,
    barter_pre=barter_pre,barter_commit=barter_commit,barter_before=barter_before,barter_after=barter_after,
    conversation_input=conversation_input}
commands={orders=ui.show_orders}
