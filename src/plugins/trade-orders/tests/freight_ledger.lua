local quality = setmetatable({}, {__index = _G})
assert(loadfile('scripts/internal/resident-contracts/living_realms_quality.lua','t',quality))()
local ledger = setmetatable({reqscript=function(name)
    assert(name=='internal/resident-contracts/living_realms_quality')
    return quality
end}, {__index = _G})
assert(loadfile('scripts/internal/resident-contracts/freight_ledger.lua', 't', ledger))()

local start = 2400
local carrier, issuer, receiver = 60, 10, 20
local iron, copper, food = 'BAR:-1:0:0', 'BAR:-1:0:1', 'PLANT:-1:419:0'

local function fixture()
    local state = ledger.new(start)
    local origin = ledger.town(state, {site=1, people=100, issuer=issuer, cash=500,
        stock={[iron]=120, [food]=20}, goods={[iron]={base=18}, [food]={base=2}}}, start)
    local destination = ledger.town(state, {site=2, people=100, issuer=receiver, cash=500}, start)
    local neighbor = ledger.town(state, {site=3, people=100, issuer=30, cash=500}, start)
    ledger.route(state, 1, 2, {ticks=ledger.DAY})
    ledger.route(state, 1, 3, {ticks=2*ledger.DAY})
    return state, origin, destination, neighbor
end

local function refusal(expected, action, ...)
    local result, reason = action(...)
    assert(result == nil and reason == expected, tostring(reason))
end

local function payments()
    local amounts = {}
    return amounts, function(amount, job)
        assert(job.owner == carrier)
        amounts[#amounts+1] = amount
        return true
    end
end

local state, origin, destination, neighbor = fixture()
local amounts, pay = payments()
local quote = assert(ledger.offer(state, 1, 2, carrier))
assert(quote.rows[1].good == iron and quote.rows[1].count > 0)
assert(origin.cash == 500 and destination.reserved == 0 and ledger.quantity(origin, iron) == 120)
refusal('no-route', ledger.offer, state, 2, 3, carrier)
refusal('payment-failed', ledger.sign, state, quote, carrier, {transfer=function() return false end})
assert(ledger.active(state, carrier) == nil and state.next_id == 1)
assert(origin.cash == 500 and destination.reserved == 0 and ledger.quantity(origin, iron) == 120)

local delivery = assert(ledger.sign(state, quote, carrier, {transfer=pay}))
assert(#amounts == 1 and amounts[1] == quote.source_fee)
assert(origin.cash == 500 - quote.source_fee and destination.cash == 500)
assert(destination.freight_reserved == quote.reserve_fee and ledger.balance(destination)==500-quote.reserve_fee)
assert(ledger.quantity(origin, iron) == 120 - quote.rows[1].count)
assert(ledger.active(state, carrier) == delivery)
refusal('already-hauling', ledger.sign, state, quote, carrier, {transfer=pay})
refusal('wrong-destination', ledger.report, state, delivery.id, carrier, receiver, 3, {transfer=pay})
refusal('wrong-recipient', ledger.report, state, delivery.id, carrier, 99, 2, {transfer=pay})
refusal('payment-failed', ledger.report, state, delivery.id, carrier, receiver, 2,
    {transfer=function() return false end})
refusal('not-awaiting-inspection', ledger.inspect, state, delivery.id, receiver, {}, {evidence={}})
assert(#amounts == 1 and destination.cash == 500 and destination.freight_reserved == quote.reserve_fee)

assert(ledger.report(state, delivery.id, carrier, receiver, 2, {transfer=pay}))
assert(#amounts == 2 and amounts[2] == quote.dest_fee)
assert(destination.cash == 500 - quote.dest_fee and destination.freight_reserved == 0)
assert(delivery.phase == 'reported' and delivery.received == nil and destination.receipts == 0)
assert(ledger.offer(state, 1, 3, carrier))
assert(ledger.adjust_stock(destination, copper, 100, {base=20}))
ledger.route(state, 2, 3, {ticks=ledger.DAY})
refusal('awaiting-local-count', ledger.offer, state, 2, 3, carrier)
assert(ledger.offer(state, 2, 3, carrier+1))
refusal('already-reported', ledger.report, state, delivery.id, carrier, receiver, 2, {transfer=pay})
refusal('no-witness', ledger.inspect, state, delivery.id, receiver, {}, {now=start+100*ledger.DAY})
refusal('wrong-recipient', ledger.inspect, state, delivery.id, 99, {}, {evidence={}})
assert(#amounts == 2 and #state.letters == 0 and ledger.reputation(destination, carrier) == 0)

local observed = {actor=receiver, site=2, empty=true}
assert(ledger.inspect(state, delivery.id, receiver, {}, {now=start+12, evidence=observed}))
assert(delivery.phase == 'settled' and delivery.matched == 0 and delivery.worth == 0)
assert(delivery.evidence.actor == receiver and delivery.evidence.empty and destination.receipts == 1)
assert(#amounts == 2 and destination.cash == 500 - quote.dest_fee)
assert(ledger.active(state, carrier) == nil and ledger.reputation(destination, carrier) < 0)
assert(ledger.reputation(origin, carrier) == 0 and ledger.reputation(neighbor, carrier) == 0)
refusal('loss-notice-in-transit', ledger.offer, state, 2, 3, carrier)
refusal('not-awaiting-inspection', ledger.inspect, state, delivery.id, receiver, {}, {evidence=observed})

local letter = assert(state.letters[1])
assert(not ledger.deliver_letter(state, letter, letter.at-1))
assert(ledger.deliver_letter(state, letter, letter.at))
assert(ledger.reputation(origin, carrier) == ledger.reputation(destination, carrier))
assert(ledger.offer(state, 2, 3, carrier))
assert(not ledger.deliver_letter(state, letter, letter.at+1))
local forwarded = assert(state.letters[2])
assert(not ledger.deliver_letter(state, forwarded, forwarded.at-1))
assert(ledger.deliver_letter(state, forwarded, forwarded.at))
assert(ledger.reputation(neighbor, carrier) == math.modf(ledger.reputation(origin, carrier)/2))

local procurement, shops_origin, shops_destination = fixture()
local mine = {site=1,building=11,holder=31,label='metal shop'}
local market = {site=1,building=12,holder=32,label='food stall'}
local wares = {
    {good=iron,quality=2,count=2,base=18,unit_price=26,shop=mine},
    {good=food,quality=0,count=3,base=2,unit_price=4,shop=market},
    {good=copper,quality=0,count=100,base=2,unit_price=1,shop={site=3,building=13,holder=33}},
}
refusal('no-cargo', ledger.offer, procurement, 1, 2, carrier, {stock_list={}})
local shopping = assert(ledger.offer(procurement, 1, 2, carrier, {stock_list=wares,issuer_coin_unit=5}))
assert(shopping.procurement and #shopping.rows==2 and shopping.purchase_budget==75)
local suppliers={}
for _,row in ipairs(shopping.rows) do suppliers[row.good]=row end
assert(suppliers[iron].quality==2 and suppliers[iron].count==2 and suppliers[iron].unit_price==30)
assert(suppliers[iron].shop.holder==31 and suppliers[food].shop.building==12)
assert(suppliers[food].count==3 and suppliers[food].unit_price==5)
refusal('shop-stock-unavailable', ledger.sign, procurement, shopping, carrier)
refusal('changed-offer', ledger.sign, procurement, shopping, carrier, {stock_list={}})
wares[1].unit_price=36
refusal('changed-offer', ledger.sign, procurement, shopping, carrier, {stock_list=wares})
wares[1].unit_price=26
mine.holder=34
refusal('changed-offer', ledger.sign, procurement, shopping, carrier, {stock_list=wares})
mine.holder=31
refusal('payment-failed', ledger.sign, procurement, shopping, carrier,
    {stock_list=wares,transfer=function() return false end})
assert(procurement.next_id==1 and shops_origin.cash==500 and shops_destination.freight_reserved==0)
local shopping_payments, shopping_pay = payments()
local shopping_job=assert(ledger.sign(procurement, shopping, carrier, {stock_list=wares,transfer=shopping_pay}))
local payment=shopping.source_fee+shopping.purchase_budget
assert(#shopping_payments==1 and shopping_payments[1]==payment and shops_origin.cash==500-payment)
assert(shops_destination.freight_reserved==shopping.reserve_fee)
assert(ledger.quantity(shops_origin,iron)==120 and ledger.quantity(shops_origin,food)==20)
assert(not shops_origin.sales or next(shops_origin.sales)==nil)
assert(shopping_job.procurement and shopping_job.purchase_budget==75 and ledger.job(procurement,shopping_job.id)==shopping_job)
assert(shopping_job.rows[1].shop and shopping_job.rows[2].shop)
refusal('already-hauling', ledger.sign, procurement, shopping, carrier, {stock_list=wares})
assert(ledger.report(procurement,shopping_job.id,carrier,receiver,2,{transfer=shopping_pay}))
assert(#shopping_payments==2 and shopping_payments[2]==shopping.dest_fee and shopping_job.received==nil)

local function signed_receipt(cargo)
    local sample, _, receiver_town = fixture()
    local quote = assert(ledger.offer(sample, 1, 2, carrier))
    local job = assert(ledger.sign(sample, quote, carrier))
    assert(ledger.report(sample, job.id, carrier, receiver, 2))
    local actual = cargo(quote.rows)
    assert(ledger.inspect(sample, job.id, receiver, actual, {now=start+20, evidence={actor=receiver, site=2}}))
    assert(ledger.balance(receiver_town) == 500 - quote.dest_fee)
    return job, receiver_town
end

local exact, exact_town = signed_receipt(function(rows) return rows end)
assert(exact.matched == 100 and exact.worth == 100 and ledger.reputation(exact_town, carrier) > 0)
for _, row in ipairs(exact.received) do assert(ledger.quantity(exact_town, row.good) == row.count) end
local swapped, swapped_town = signed_receipt(function(rows)
    return {{good=copper, count=rows[1].count, value=0, base=1}}
end)
assert(swapped.matched == 0 and swapped.worth == 0 and ledger.reputation(swapped_town, carrier) < 0)
assert(ledger.quantity(swapped_town, iron) == 0 and ledger.quantity(swapped_town, copper) > 0)

local concurrent, _, receiving, second_source = fixture()
local estimated = assert(ledger.offer(concurrent, 1, 2, carrier))
local first = assert(ledger.sign(concurrent, estimated, carrier))
refusal('already-hauling', ledger.offer, concurrent, 1, 3, carrier)
assert(ledger.adjust_stock(second_source, copper, 100, {base=20}))
ledger.route(concurrent, 3, 2, {ticks=ledger.DAY})
local second = assert(ledger.sign(concurrent, assert(ledger.offer(concurrent, 3, 2, carrier)), carrier))
assert(ledger.active(concurrent, carrier, 1) == first and ledger.active(concurrent, carrier, 3) == second)
assert(#ledger.jobs(concurrent, carrier) == 2)

refusal('insufficient-funds', ledger.adjust_funds, receiving, -500)
assert(first.phase == 'hauling' and receiving.freight_reserved==first.reserve_fee+second.reserve_fee)
assert(ledger.adjust_funds(receiving, 1200))
assert(ledger.adjust_stock(receiving, food, 32, {base=2}))
receiving.credit[tostring(carrier)] = 55
local repriced, transfer = payments()
assert(ledger.report(concurrent, first.id, carrier, 21, 2, {authorized=true, transfer=transfer,
    receiver_personality={generosity=100, greed=0}}))
assert(#repriced == 1 and repriced[1] > estimated.dest_fee)
assert(first.dest_fee == repriced[1] and receiving.cash == 1700 - repriced[1])
assert(first.reporter == 21 and first.received == nil and second.phase == 'hauling')
assert(ledger.adjust_stock(receiving, copper, 100, {base=20}))
ledger.route(concurrent, 2, 3, {ticks=ledger.DAY})
assert(ledger.report(concurrent, second.id, carrier, receiver, 2))
refusal('awaiting-local-count', ledger.offer, concurrent, 2, 3, carrier)
assert(ledger.inspect(concurrent, first.id, 21, {}, {evidence={actor=21, site=2, empty=true}}))
refusal('awaiting-local-count', ledger.offer, concurrent, 2, 3, carrier)

-- A saved report predating the local counting index must still block new work after loading.
receiving.awaiting_count=nil
concurrent.active_jobs[tostring(carrier)]={[tostring(second.source)]=second.id}
local modules={
    freight_ledger=ledger,
    living_realms_bridge={enter_adventure=function()return true end},
    adventure_economy_checkpoint={restore=function()end,watch=function()end},
    living_realms_store={encode_record=function(record)return record end},
    freight_custody={upgrade_receipts=function()end},
    world_time={now=function()return start end},
}
local economy=setmetatable({
    reqscript=function(path)return modules[path:match('[^/]+$')] or {} end,
    dfhack={isWorldLoaded=function()return true end,isMapLoaded=function()return true end,
        world={isFortressMode=function()return false end,isAdventureMode=function()return true end,
            getAdventurer=function()return {} end},
        persistent={getWorldData=function()return concurrent end,
            saveWorldDataString=function(_,record)assert(record==concurrent)end}},
}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/adventure_economy.lua','t',economy))()
assert(economy.get_state()==concurrent)
assert(ledger.active(concurrent, carrier)==nil and receiving.awaiting_count[tostring(carrier)]==1)
refusal('awaiting-local-count', ledger.offer, concurrent, 2, 3, carrier)
assert(ledger.inspect(concurrent, second.id, receiver, {}, {evidence={actor=receiver, site=2, empty=true}}))
refusal('loss-notice-in-transit', ledger.offer, concurrent, 2, 3, carrier)
local first_notice,second_notice=concurrent.letters[1],concurrent.letters[2]
assert(ledger.deliver_letter(concurrent,first_notice,first_notice.at))
refusal('loss-notice-in-transit', ledger.offer, concurrent, 2, 3, carrier)
assert(ledger.deliver_letter(concurrent,second_notice,second_notice.at))
assert(ledger.offer(concurrent, 2, 3, carrier))

local declared, _, declared_town = fixture()
local disclosure_payments, disclosure_transfer = payments()
local declared_quote=assert(ledger.offer(declared,1,2,carrier))
local missing=assert(ledger.sign(declared,declared_quote,carrier,{transfer=disclosure_transfer}))
refusal('wrong-recipient',ledger.report,declared,missing.id,carrier,99,2,{declared_loss=true,transfer=disclosure_transfer})
assert(#disclosure_payments==1 and #declared.letters==0)
assert(ledger.report(declared,missing.id,carrier,receiver,2,{declared_loss=true,transfer=disclosure_transfer}))
assert(#disclosure_payments==2 and disclosure_payments[2]==declared_quote.dest_fee)
assert(missing.phase=='settled' and missing.matched==0 and missing.worth==0 and #missing.received==0)
assert(missing.evidence.kind=='carrier-declared-loss' and missing.evidence.clerk==receiver)
assert(declared_town.receipts==1 and #declared.letters==1 and ledger.reputation(declared_town,carrier)<0)
refusal('already-reported',ledger.report,declared,missing.id,carrier,receiver,2,{declared_loss=true,transfer=disclosure_transfer})
assert(#disclosure_payments==2 and declared_town.receipts==1 and #declared.letters==1)

local pooled, _, pooled_town, pooled_source = fixture()
assert(ledger.adjust_stock(pooled_source, iron, 100, {base=18}))
ledger.route(pooled, 3, 2, {ticks=ledger.DAY})
local small = assert(ledger.sign(pooled, assert(ledger.offer(pooled, 1, 2, carrier)), carrier))
local large = assert(ledger.sign(pooled, assert(ledger.offer(pooled, 3, 2, carrier+1)), carrier+1))
local unrelated = assert(ledger.sign(pooled, assert(ledger.offer(pooled, 1, 2, carrier+2)), carrier+2))
for _, order in ipairs({small,large,unrelated}) do
    assert(ledger.report(pooled, order.id, order.owner, receiver, 2))
end
small.rows={{good=iron,count=4,quality=0,base=18}}
large.rows={{good=iron,count=8,quality=0,base=18}}
local point={x=22,y=4,z=1}
local first_evidence={kind='passage',site=2,clerk=receiver,point=point}
local entries={{id=small.id,evidence=first_evidence},{id=large.id,evidence=first_evidence}}
local iron_lot={id=901,good=iron,count=5,quality=0,value=90}
local rows={iron_lot,iron_lot,{id=902,good=copper,count=2,quality=0,value=24}}
local opts={now=start+21}
assert(not ledger.inspect_batch(pooled, {{id=small.id,evidence=first_evidence},
    {id=unrelated.id,evidence={kind='passage',site=2,clerk=receiver,point={x=23,y=4,z=1}}}}, receiver, rows, opts))
assert(not ledger.inspect_batch(pooled, entries, receiver,
    {iron_lot,{id=iron_lot.id,good=iron,count=6,quality=0,value=108}}, opts))
assert(pooled_town.receipts==0 and #pooled.letters==0 and ledger.quantity(pooled_town,iron)==0)
local counted=assert(ledger.inspect_batch(pooled, entries, receiver, rows, opts))
assert(#counted==2 and small.phase=='settled' and large.phase=='settled' and unrelated.phase=='reported')
local function close(a,b) return math.abs(a-b)<1e-9 end
assert(close(small.matched,500/12) and close(large.matched,500/12))
assert(close(small.received[1].count,5/3) and close(large.received[1].count,10/3))
assert(small.surplus_value==12 and large.surplus_value==12)
assert(close(small.worth,100*(30+12)/72) and close(large.worth,100*(60+12)/144))
assert(ledger.quantity(pooled_town,iron)==5 and ledger.quantity(pooled_town,copper)==2)
assert(pooled_town.receipts==2 and #pooled.letters==2 and ledger.reputation(pooled_town,carrier+2)==0)
local small_reputation=ledger.reputation(pooled_town,carrier)
local large_reputation=ledger.reputation(pooled_town,carrier+1)
assert(not ledger.inspect_batch(pooled, entries, receiver, rows, opts))
assert(pooled_town.receipts==2 and #pooled.letters==2 and ledger.quantity(pooled_town,iron)==5)
assert(ledger.reputation(pooled_town,carrier)==small_reputation and ledger.reputation(pooled_town,carrier+1)==large_reputation)

local traffic=setmetatable({reqscript=function(name)
    local modules={freight_ledger=ledger,living_realms_quality=quality}
    return assert(modules[name:match('[^/]+$')],name)
end}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/adventure_economy_traffic.lua','t',traffic))()
local crews, _, crew_destination, crew_origin = fixture()
assert(ledger.adjust_stock(crew_origin, iron, 100, {base=18}))
ledger.route(crews, 3, 2, {ticks=ledger.DAY})
local function arrival(source,member,wanted,unloaded,next_action)
    local order=assert(ledger.sign(crews,assert(ledger.offer(crews,source,2,member)),member))
    order.rows={{good=iron,count=wanted,quality=0,base=18}}
    local id=ledger.number(crews)
    local shipment={id=id,kind='freight',source=source,dest=2,site=2,phase='staying',
        members={member},cash=0,arrival=start+10,at=next_action,ticks=ledger.DAY,job_id=order.id,
        cargo={[iron]=unloaded},goods={[iron]={base=18,quality=0}}}
    crews.shipments[tostring(id)]=shipment
    return order,shipment
end
local crew_small,near=arrival(1,70,4,2,start+20)
local crew_large,later=arrival(3,71,8,3,start+80)
local crew_elsewhere,other=arrival(1,72,2,2,start+80)
local function witness(shipment,order,at)
    return receiver,{site=2,recipient=receiver,carrier=order.owner,tick=at,
        building={chunk=3,building=shipment==other and 81 or 80}}
end
assert(traffic.advance(crews,start+20,{dispatch=false,confirm_freight=witness}))
assert(crew_small.phase=='settled' and crew_large.phase=='settled' and crew_elsewhere.phase=='hauling')
assert(near.phase=='returning' and later.phase=='returning' and other.phase=='staying')
assert(not next(near.cargo) and not next(later.cargo) and other.cargo[iron]==2)
assert(close(crew_small.received[1].count,5/3) and close(crew_large.received[1].count,10/3))
assert(crew_destination.receipts==2 and ledger.quantity(crew_destination,iron)==5)
assert(crews.carrier_funds['70']==crew_small.dest_fee and crews.carrier_funds['71']==crew_large.dest_fee)
assert(not traffic.advance(crews,start+21,{dispatch=false,confirm_freight=witness}))
assert(crew_destination.receipts==2 and ledger.quantity(crew_destination,iron)==5)

local exchange=ledger.new(start)
local market_visit={id=1,kind='caravan',source=1,dest=2,site=2,phase='staying',cash=30,
    cargo={[iron]=10.25},goods={[iron]={base=18}},cargo_levels={[iron]={0.75,1.5,2,1,0.5}}}
local obligated={id=2,kind='caravan',source=1,dest=2,site=2,phase='staying',cash=30,bridge_wait=true}
exchange.shipments={['1']=market_visit,['2']=obligated}
assert(#traffic.list(exchange)==1 and traffic.list(exchange,2)[1]==market_visit)
refusal('living-realms-convoy-obligation',traffic.hold,exchange,2,2,true)
refusal('not-trading',traffic.adjust,exchange,2,2,{},0)
local physical={outgoing={[iron]={count=1,levels={0,0,1,0,0}}},
    incoming={[iron]={count=1,levels={0,0,0,1,0}}},evidence='native-move/3'}
assert(traffic.adjust(exchange,1,2,{[iron]=0},-2,physical)==market_visit)
assert(market_visit.cargo[iron]==10.25 and market_visit.cash==28)
assert(quality.same(market_visit.cargo_levels[iron],{0.75,1.5,1,2,0.5}))
assert(traffic.adjust(exchange,1,2,{[iron]=0},-2,physical)==market_visit)
assert(market_visit.cash==28 and market_visit.cargo_levels[iron][4]==2)
refusal('insufficient-stock-quality',traffic.adjust,exchange,1,2,{[iron]=-1},0,
    {outgoing={[iron]={count=1,levels={0,0,0,0,1}}}})
assert(market_visit.cargo[iron]==10.25 and market_visit.cargo_levels[iron][5]==0.5)

local migration=ledger.new(start)
migration.bridge.stock_quality=true
local quality_source=ledger.town(migration,{site=1,people=100,issuer=issuer,cash=2000},start)
local quality_destination=ledger.town(migration,{site=2,people=100,issuer=receiver,cash=2000},start)
assert(quality_source.stock_levels and quality_destination.stock_levels)
ledger.route(migration,1,2,{ticks=ledger.DAY})
assert(ledger.adjust_stock(quality_source,iron,24,{base=20,levels={0.5,0,0,18.5,0}})==24)
assert(quality_source.goods[iron].quality==(0.5+74)/24)
local after,reason,taken=ledger.adjust_stock(quality_source,iron,-6)
assert(after==18 and reason==nil and quality.same(taken,{0.125,0,0,4.625,0}))
assert(quality.same(quality_source.stock_levels[iron],{0.375,0,0,13.875,0}))
refusal('insufficient-stock-quality',ledger.adjust_stock,quality_source,iron,-1,{levels={0,0,0,0,1}})
refusal('invalid-stock-quality',ledger.adjust_stock,quality_source,iron,1,{levels={0,0,0,1.5,0}})
assert(ledger.quantity(quality_source,iron)==18 and quality_source.stock_levels[iron][4]==13.875)
local conditioned=assert(ledger.offer(migration,1,2,carrier))
assert(#conditioned.rows==1 and conditioned.rows[1].quality==4)
local shipped=assert(ledger.sign(migration,conditioned,carrier))
local wanted=shipped.rows[1].count
assert(wanted>0 and quality_source.stock_levels[iron][4]==13.875-wanted)
assert(quality_source.stock_levels[iron][1]==0.375 and ledger.quantity(quality_source,iron)==18-wanted)
assert(ledger.report(migration,shipped.id,carrier,receiver,2))
assert(ledger.inspect(migration,shipped.id,receiver,{{good=iron,count=1,quality=5,base=20}},
    {evidence={kind='passage',site=2,clerk=receiver}}))
assert(ledger.quantity(quality_destination,iron)==1)
assert(quality.same(quality_destination.stock_levels[iron],{0,0,0,0,1}))
assert(quality_destination.goods[iron].quality==5)

local protected, _, payer = fixture()
local covered=assert(ledger.sign(protected,assert(ledger.offer(protected,1,2,carrier)),carrier))
assert(ledger.adjust_funds(payer,-ledger.balance(payer)))
assert(ledger.balance(payer)==0 and payer.cash==covered.reserve_fee)
assert(ledger.report(protected,covered.id,carrier,receiver,2))
assert(covered.dest_fee>0 and payer.cash==covered.reserve_fee-covered.dest_fee and payer.freight_reserved==0)

local _, _, market = fixture()
local original_price=ledger.price(market,iron,0,18)
local accepted, changed=ledger.set_shelf(market,105,iron,20,18)
assert(accepted and changed and ledger.quantity(market,iron)==0 and ledger.available_stock(market,iron)==20)
assert(ledger.price(market,iron,0,18)<original_price)
assert(ledger.strength(market).materials==20 and ledger.strength(market).shelf_value==360)
accepted, changed=ledger.set_shelf(market,105,iron,20,18)
assert(accepted and not changed and ledger.available_stock(market,iron)==20)
accepted, changed=ledger.set_shelf(market,105,copper,3,10)
assert(accepted and changed and ledger.available_stock(market,iron)==0 and ledger.available_stock(market,copper)==3)
assert(ledger.strength(market).shelf_value==30 and ledger.price(market,iron,0,18)==original_price)
accepted, changed=ledger.set_shelf(market,105,nil,0)
assert(accepted and changed and ledger.available_stock(market,copper)==0 and ledger.strength(market).shelf_value==0)

print('Freight fees commit at signing and reporting. Witnessed receipts, local reputation and routed letters settle once.')
