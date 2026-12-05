-- Commission entries in the native Adventure journal.
--@ module=true
local jobs=reqscript('internal/resident-contracts/orders')
local tracker=reqscript('internal/resident-contracts/tracker')
local calendar=reqscript('internal/resident-contracts/calendar')

local batch_templates={
    days='Making one batch takes about %d days.',
    hours='Making one batch takes about %d hours.',
    minutes='Making one batch takes about %d minutes.',
    moment='Making one batch takes a moment.',
}
local phases={gathering='Gathering materials',walking='Walking to the workshop',working='Making the goods',
    away='Working while you are away',paused='Work paused',blocked='Work paused',stalled='Workshop unreachable',
    finished='Production finished',supplies='Waiting for batch supplies',source_pending='Waiting for source confirmation',
    source_preparing='Preparing the shipment',in_transit='Shipment in transit',remote_ready='Ready for pickup'}
local states={active='In progress',ready='Ready for pickup',failed='Interrupted',cancelled='Cancelled',
    collected='Collected',stocked='Available for trade',awaiting_stock='Production finished',
    traded='Traded',gathering='Gathering materials',producing='Making the item'}

local function display(text)
    return utf8.len(text) and text or dfhack.df2utf(text)
end

function order_state(order)
    return states[order.state] or order.state
end

local function notes(order,owner)
    local placed=order.placed_on or order.placed_at and calendar.from_clock(order.placed_at)
    local date_label=order.placed_at and not order.placed_on and 'Ordered around: ' or 'Ordered on: '
    local lines={date_label..calendar.date(placed)}
    local buyer=df.historical_figure.find(order.owner or owner)
    if buyer then lines[#lines+1]='Customer: '..display(dfhack.translation.translateName(buyer.name,true)) end
    if order.worker_name then lines[#lines+1]='Supplier: '..display(order.worker_name) end
    if order.system==2 then
        lines[#lines+1]=('Quantity: %d'):format((order.batch_output or order.count or 1)*(order.stack or 1))
        if order.remote then
            lines[#lines+1]=('Whole order in coins: %d'):format(order.remote.terms.total)
            lines[#lines+1]=('Source settlement: %s'):format(display(order.remote.route.name))
        elseif type(order.price)=='number' then
            lines[#lines+1]=('Agreed minimum per item: %d'):format(order.price)
        end
        if order.batch_ticks then lines[#lines+1]=calendar.format(order.batch_ticks,batch_templates) end
        local phase=phases[order.phase]
        if phase and (order.state=='active' or order.state=='stocked' or order.phase=='finished'
                or order.remote and order.state=='ready') then lines[#lines+1]='Stage: '..phase end
    end
    if order.reason and order.reason~='' then lines[#lines+1]=display(order.reason) end
    if order.state=='stocked' then lines[#lines+1]='Speak to the supplier and trade for the goods.' end
    return lines
end

local function commission_row(book,owner,index,order)
    local row={id='commission/'..index,title=display(order.name),status=order_state(order),
        lines=notes(order,owner),site=order.site,place=tracker.place('order',order,'origin')}
    local function action(label,execute)
        return {label=label,apply=function()
            local main=reqscript('resident-contracts')
            main.update()
            local current,id=main.current_book()
            local actor=dfhack.world.getAdventurer()
            if current~=book or id~=owner or not actor or actor.hist_figure_id~=id or book.orders[index]~=order then return end
            -- Partial returns are persisted too, so another confirmation can resume them.
            local ok,err=pcall(execute,order,actor)
            main.save()
            if not ok then error(err,0) end
        end}
    end
    if row.place then
        local pinned=tracker.is_pinned(book,'order',index,'origin')
        row.pin=action(pinned and 'Unpin order location' or 'Pin order location',function()
            tracker.toggle(book,'order',index,'origin')
        end)
    end
    if jobs.can_recover_material(order,owner) then
        row.action=action('Cancel and reclaim supplied material',jobs.recover_material)
    elseif order.system~=2 and not order.delivered and not order.item_ids and
            (order.state=='active' or order.state=='failed' or order.state=='ready') then
        row.action=action('Cancel and reclaim payment',jobs.cancel)
    end
    if order.system~=2 and order.personal and order.state=='ready' and order.worker==owner then
        row.collect=action('Collect the finished item',function(o,actor) jobs.collect(o,actor,actor) end)
    end
    return row
end

function journal_rows(book,actor)
    local rows={}
    for i=#(book.orders or {}),1,-1 do
        rows[#rows+1]=commission_row(book,actor.hist_figure_id,i,book.orders[i])
    end
    return rows
end

function show_orders()
    local main=reqscript('resident-contracts')
    local book=main.current_book()
    if not book then return end
    main.start()
    local pin=book.pinned
    local index=pin and pin.kind=='order' and book.orders[pin.index] and pin.index or #(book.orders or {})
    reqscript('internal/resident-contracts/quest_log').open_arrangement(book,'arrangement/commission/'..index)
end
