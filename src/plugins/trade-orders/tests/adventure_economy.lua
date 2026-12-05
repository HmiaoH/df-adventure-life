local base='scripts/internal/resident-contracts/'
local key='resident-contracts/trade-orders/v1/economy'
local year=403200
local now=100*year+260000
local mode,map_loaded,adventurer='selection',false,nil
local persisted,restored,retirement
local writes,encodes,watched,reported,handoffs=0,0,0,0,0
local party_reads,surveys=0,0

local function copy(value)
    if type(value)~='table' then return value end
    local result={}
    for k,v in pairs(value) do result[k]=copy(v) end
    return result
end

local modules={
    adventure_economy_world={
        survey=function(_,tick) assert(tick==now);surveys=surveys+1;return true end,
        reset=function() end,
    },
    adventure_economy_checkpoint={
        restore=function() if restored then persisted,restored=restored,nil end end,
        watch=function(prepare) watched=watched+1;retirement=prepare end,
    },
    living_realms_bridge={
        enter_adventure=function(_,tick) assert(tick==now);return true end,
        enter_fortress=function(state,site)
            assert(site==645)
            if state.bridge.owner then assert(state.bridge.owner=='adventure' and state.carrier_funds['2']==61.25) end
            handoffs=handoffs+1
            return true
        end,
        reset=function() end,
    },
    living_realms_store={encode_record=function(state) encodes=encodes+1;return copy(state) end},
    world_sites={party=function(actor)
        assert(actor==adventurer)
        party_reads=party_reads+1
        return {}
    end},
    world_time={now=function() return now end},
    trade_policy={},freight_station={},
    freight_convoys={prepare_retirement=function() end},
    freight_custody={upgrade_receipts=function() end,receive_fortress=function() return false end,prepare_retirement=function() end},
}
local env=setmetatable({
    reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end,
    df={global={plotinfo={site_id=645}}},
    dfhack={
        isWorldLoaded=function() return true end,
        isMapLoaded=function() return map_loaded end,
        world={
            isAdventureMode=function() return mode=='adventure' end,
            isFortressMode=function() return mode=='fortress' end,
            getAdventurer=function() return adventurer end,
        },
        persistent={
            getWorldData=function(name) assert(name==key);return copy(persisted) end,
            saveWorldDataString=function(name,state)
                assert(name==key)
                writes=writes+1
                persisted=state
            end,
        },
        printerr=function() reported=reported+1 end,
    },
}, {__index=_G})
local function load_module(name)
    local module=setmetatable({}, {__index=env})
    assert(loadfile(base..name..'.lua','t',module))()
    modules[name]=module
    return module
end
load_module('living_realms_quality')
local ledger=load_module('freight_ledger')
load_module('trade_demand')
load_module('trade_contracts')
load_module('adventure_economy_traffic')
local economy=load_module('adventure_economy')

-- The mode picker can advertise Adventure before its map, adventurer, and year are populated.
local adventure_tick=now
now=0
economy.enter_world()
mode='adventure'
economy.start()
economy.background(nil,nil,nil)
assert(not economy.get_state() and not persisted and writes==0 and watched==0 and reported==0)
map_loaded=true
assert(not economy.get_state() and not persisted and writes==0 and watched==0)
mode,map_loaded='fortress',false
assert(economy.enter_world() and not persisted and writes==0 and handoffs==0)
restored=ledger.new(adventure_tick)
restored.bridge.owner='adventure'
restored.carrier_funds['2']=61.25
assert(economy.enter_world() and handoffs==1 and not restored)
economy.world_unloaded()
persisted=nil
mode,map_loaded,adventurer='adventure',true,{id=1,hist_figure_id=2}
now=adventure_tick
local fresh=assert(economy.get_state())
assert(fresh.clock==now and fresh.next_day==now+ledger.DAY and watched==1)

-- Cold loading restores the checkpoint before decoding the world ledger.
economy.world_unloaded()
restored=ledger.new(now-ledger.DAY)
restored.carrier_funds['2']=74.125
local recovered=assert(economy.get_state())
assert(recovered.clock==now-ledger.DAY and recovered.carrier_funds['2']==74.125 and not restored)

local function damaged_clock()
    local state=ledger.new(8700)
    local town=ledger.town(state,{site=2,cash=107.75,stock={steel=11.375}},now)
    local old_town=ledger.town(state,{site=3},10000)
    state.next_dispatch['2']=14400
    state.shipments['21']={id=21,kind='freight',job_id=20,source=2,dest=3,
        phase='staying',left=6000,arrival=8000,last_market=8100,at=10500,ticks=2000,cargo={steel=0.125}}
    state.jobs['20']={id=20,phase='hauling',source=2,dest=3,owner=10,signed=6000,source_fee=17,reserve_fee=60,
        evidence={tick=6100,arrived=6250,arrival=6300}}
    state.jobs['88']={id=88,phase='settled',owner=2,signed=now-100,reported=now-80,inspected=now-50}
    state.letters[1]={id=22,phase='travelling',at=12000,change=-8}
    state.carrier_funds['10']=17
    return state,town,old_town
end

local broken,town,old_town=damaged_clock()
local prior,old_clock=town.last,broken.clock
local shift=now-old_clock
assert(ledger.repair_start_clock(broken,now))
assert(broken.clock==now and broken.next_day==old_clock+ledger.DAY+shift)
assert(town.last==prior and old_town.last==6400+shift and broken.next_dispatch['2']==14400+shift)
local shipment=broken.shipments['21']
assert(shipment.left==6000+shift and shipment.arrival==8000+shift and shipment.at==10500+shift)
assert(shipment.last_market==8100+shift and shipment.ticks==2000 and shipment.cargo.steel==0.125)
local relocated=broken.jobs['20']
assert(relocated.signed==6000+shift and relocated.reserve_fee==60)
assert(relocated.evidence.tick==6100+shift and relocated.evidence.arrived==6250+shift and relocated.evidence.arrival==6300+shift)
assert(broken.jobs['88'].signed==now-100 and broken.jobs['88'].reported==now-80 and broken.jobs['88'].inspected==now-50)
assert(broken.letters[1].at==12000+shift and broken.letters[1].change==-8)
assert(town.cash==107.75 and town.stock.steel==11.375 and broken.carrier_funds['10']==17)
assert(not ledger.repair_start_clock(broken,now+ledger.DAY) and shipment.at==10500+shift)

local ordinary=ledger.new(1000)
ledger.town(ordinary,{site=2},1000)
assert(not ledger.repair_start_clock(ordinary,now) and ordinary.clock==1000)
assert(not ledger.repair_start_clock(damaged_clock(),100000) and ordinary.clock==1000)
local empty=ledger.new(0)
assert(ledger.repair_start_clock(empty,now) and empty.clock==now and empty.next_day==now+ledger.DAY)
for _,owner in ipairs{'adventure','fortress'} do
    local linked=damaged_clock()
    linked.bridge.owner=owner
    assert(not ledger.repair_start_clock(linked,now) and linked.clock==old_clock)
end

-- The loaded engine repairs the bad date before simulating elapsed days.
economy.world_unloaded()
persisted=damaged_clock()
local upgraded=assert(economy.get_state())
assert(upgraded.clock==now and upgraded.shipments['21'].at==10500+shift)

-- Keep valid backlog in memory across budget-limited updates. Commit once it catches up.
economy.world_unloaded()
persisted=ledger.new(now-49*ledger.DAY)
local catching_up=assert(economy.get_state())
local before=writes
local before_encode=encodes
economy.background(nil,adventurer,nil)
assert(catching_up.clock==now-25*ledger.DAY and writes==before and encodes==before_encode)
economy.background(nil,adventurer,nil)
assert(catching_up.clock==now-ledger.DAY and writes==before and encodes==before_encode)
economy.background(nil,adventurer,nil)
assert(catching_up.clock==now and persisted.clock==now and writes==before+1 and encodes==before_encode+1)
economy.background(nil,adventurer,nil)
assert(writes==before+1 and encodes==before_encode+1)

-- A player mutation or the native retirement checkpoint may save before the backlog is drained.
now=now+49*ledger.DAY
economy.background(nil,adventurer,nil)
assert(writes==before+1)
catching_up.carrier_funds['2']=81.25
assert(economy.save())
assert(persisted.carrier_funds['2']==81.25 and writes==before+2)
economy.background(nil,adventurer,nil)
assert(writes==before+2)
retirement()
assert(persisted.clock==catching_up.clock and writes==before+3)
assert(party_reads>0 and surveys>0)

-- Fortress only advances the world calendar in standalone play. Advice and
-- freight that were in transit keep their remaining travel time on resumption.
economy.world_unloaded()
persisted=ledger.new(now)
local standby=persisted
local deadline=now+2*ledger.DAY
local trip=now+3*ledger.DAY
local town=ledger.town(standby,{site=645,cash=25,stock={wheat=20}},now)
standby.supply_contracts={['19']={id=19,due=deadline,count=20,delivered=15}}
standby.shipments={['21']={id=21,left=now,at=trip}}
standby.letters={{id=22,phase='travelling',at=trip},{id=23,contract_id='19',phase='travelling',at=trip}}
mode,map_loaded='fortress',true
assert(economy.enter_world() and persisted.fortress_paused==now)
economy.world_unloaded()
now=now+8*ledger.DAY
mode='adventure'
local resumed=assert(economy.get_state())
assert(not resumed.fortress_paused and resumed.clock==now and resumed.next_day>now)
assert(resumed.towns['645'].stock.wheat==town.stock.wheat and resumed.towns['645'].cash==25)
assert(resumed.supply_contracts['19'].due==deadline and resumed.supply_contracts['19'].delivered==15)
assert(resumed.shipments['21'].at==trip+8*ledger.DAY)
assert(resumed.letters[1].at==trip+8*ledger.DAY and resumed.letters[2].at==trip+8*ledger.DAY)

economy.world_unloaded()
persisted,now=nil,0
assert(economy.get_state().clock==0 and persisted.next_day==ledger.DAY)

print('Trade economy initializes on the loaded adventure date, migrates early clocks, and coalesces catch-up persistence.')
