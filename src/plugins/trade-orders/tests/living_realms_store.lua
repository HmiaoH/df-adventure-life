local persistent, encoded = {}, {}
local transfer_key = 'resident-contracts/trade-orders/living-realms-pending'
local string_encodes = 0
local json = {
    encode=function(value)
        if type(value)=='string' then
            string_encodes=string_encodes+1
            return string.format('%q',value)
        end
        if type(value)=='boolean' then return tostring(value) end
        encoded[#encoded+1]=value
        return 'json/'..#encoded
    end,
    decode=function(text)
        return assert(encoded[tonumber(text:match('^json/(%d+)$'))], 'bad test JSON')
    end,
}
local saving = true
local writes = 0
local quality = setmetatable({}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/living_realms_quality.lua','t',quality))()
local store = setmetatable({
    require=function(name) assert(name=='json');return json end,
    reqscript=function(name)
        assert(name=='internal/resident-contracts/living_realms_quality')
        return quality
    end,
    dfhack={persistent={
        getWorldDataString=function(key) return persistent[key] end,
        saveWorldDataString=function(key,value)
            if not saving and key=='living-realms/convoys/8' then error('simulated interruption') end
            persistent[key]=value
            writes=writes+1
        end,
        deleteWorldData=function(key) persistent[key]=nil end,
    }},
}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/living_realms_store.lua','t',store))()

-- Repeated field names and values share quoted strings within a write. The wire layout stays stable.
local ship={active=true,cargo={1.5,0.25},name='North "Gate"'}
local repeated={ships={ship,ship,ship,ship},version=1}
local entry=[[{"active":true,"cargo":[1.5,0.25],"name":"North \"Gate\""}]]
local expected='{"ships":['..table.concat({entry,entry,entry,entry},',')..'],"version":1}'
local start_encodes=string_encodes
assert(store.encode_record(repeated)==expected)
assert(string_encodes-start_encodes<=6)
ship.cargo[2]=0.125
assert(store.encode_record(repeated)==(expected:gsub('0%.25','0.125')))

-- Keep the legacy decimal spelling on both sides of the exact double-integer range.
local exact_limit=9007199254740992
assert(store.encode_record({exact_limit-1,exact_limit,exact_limit+1,-exact_limit+1,-exact_limit,-exact_limit-1})
    =='[9007199254740991,9007199254740992,9007199254740992,-9007199254740991,-9007199254740992,-9007199254740992]')
assert(store.encode_record({0,-0.0,0.0,-0.0})=='[0,-0,0,-0]')
local legacy_number_text=store.number_text
local format_count=0
store.number_text=function(value)
    format_count=format_count+1
    return legacy_number_text(value)
end
assert(store.encode_record({0.1,{0.1},0.1})=='[0.10000000000000001,[0.10000000000000001],0.10000000000000001]')
store.number_text=legacy_number_text
assert(format_count==1)

local stock = {['bars:STEEL']=11.15149487343251, ['ore:NATIVE_GOLD']=0.6189017258532917}
local raw = store.encode_stocks(stock)
local unpacked = assert(store.stocks(raw))
assert(unpacked['bars:STEEL']==stock['bars:STEEL'] and unpacked['ore:NATIVE_GOLD']==stock['ore:NATIVE_GOLD'])
assert(not store.stocks(raw..'x') and not store.stocks('[bars:STEEL:-1]'))
local empty,empty_levels=store.stocks('[]')
assert(not next(empty) and not next(empty_levels))

local upgraded='[bars:STEEL:11.15149487343251][weapons:IRON:10.25|0.75,1.5,2,1,0.5]'
local amounts,levels=store.stocks(upgraded,2)
assert(amounts['bars:STEEL']==stock['bars:STEEL'] and levels['bars:STEEL']==nil)
assert(amounts['weapons:IRON']==10.25 and quality.units(levels['weapons:IRON'],10.25,0)==4.5)
assert(quality.same(levels['weapons:IRON'],{0.75,1.5,2,1,0.5}))
assert(not store.stocks(upgraded,1))
local ordinary,none=store.stocks('[weapons:IRON:10.25]',1)
assert(ordinary['weapons:IRON']==10.25 and not next(none))
local original_vector={0.6189017258532917,0,0.01,0.02,0}
local extra_key='unconverted:work|token:IRON'
amounts[extra_key],levels[extra_key]=3.75,original_vector
local restored,restored_levels=store.stocks(store.encode_stocks(amounts,levels),2)
assert(restored[extra_key]==3.75 and quality.same(restored_levels[extra_key],original_vector))
assert(quality.same(restored_levels['weapons:IRON'],levels['weapons:IRON']))
for _,invalid in ipairs({
    '[weapons:IRON:2|1,1,0,0]', '[weapons:IRON:2|1,1,0,0,0,0]',
    '[weapons:IRON:2|1,-1,0,0,0]', '[weapons:IRON:2|1,1.01,0,0,0]',
    '[weapons:IRON:2|1,nan,0,0,0]', '[weapons:IRON:2|1,,0,0,0]',
    '[weapons:IRON:2][weapons:IRON:2]',
}) do assert(not store.stocks(invalid,2),invalid) end

persistent['living-realms/stocks']=json.encode({version=1,ids={15}})
persistent['living-realms/stocks/15']=raw
persistent['living-realms/convoys/8']='original convoy'
persistent['living-realms/orders/9']='unrelated native standing order'
assert(store.records('stocks',1).rows['15']==raw)
local missing, reason=store.records('stocks',2)
assert(not missing and reason=='layout:stocks')
local legacy=assert(store.records('stocks',2,1))
assert(legacy.version==1 and legacy.rows['15']==raw)
local untouched={}
store.change_records(untouched,legacy,{['15']=raw})
assert(#untouched==0)
store.change_records(untouched,legacy,{['15']=upgraded},2)
assert(#untouched==2 and untouched[1].key=='stocks/15' and untouched[1].old==raw)
assert(untouched[2].key=='stocks' and untouched[2].new:find('"version":2',1,true))
local old_header=persistent['living-realms/stocks']
persistent['living-realms/stocks']=json.encode({version=3,ids={15}})
missing,reason=store.records('stocks',2,1)
assert(not missing and reason=='layout:stocks')
persistent['living-realms/stocks']=json.encode({version=2,ids={15,16}})
missing,reason=store.records('stocks',2,1)
assert(not missing and reason=='missing-record:stocks/16')
for _,ids in ipairs{{15,15},{15,'16'},{[1]=15,[3]=16},{[0]=15},{15,16.5}} do
    persistent['living-realms/stocks']=json.encode({version=2,ids=ids})
    missing,reason=store.records('stocks',2,1)
    assert(not missing and reason=='layout:stocks')
end
persistent['living-realms/stocks']=old_header

local treasury,purse,wage,keep,suffix=store.account('544.19026813429571 1507.164554402887 0.048650854586396244 0.625',3)
assert(treasury==544.19026813429571 and purse==1507.164554402887 and wage==0.048650854586396244 and keep==0.625)
assert(suffix=='0.048650854586396244 0.625')
local shifted=store.number_text(treasury+7.25)..' '..store.number_text(purse)..' '..suffix
assert(store.account(shifted,3)==treasury+7.25 and select(5,store.account(shifted,3))==suffix)
assert(not store.account(shifted,2) and not store.account('1 2 3',3) and not store.account('1 2 3 1e999',3))
assert(select(5,store.account('1 2 3',2))=='3')

local sales=setmetatable({reqscript=function(name)
    assert(name=='internal/resident-contracts/living_realms_store')
    return store
end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/living_realms_sales.lua','t',sales))()
local season=403200//4
local at=2*season+season//4
local seasonal=('%d[ammunition:STEEL:3,-0.75,2.5,1.5,7][fruit:0.25,8,6,4,2]'):format(at)
local book=assert(sales.decode(seasonal))
sales.configure({sale_seasons=3,spoiling_sale_seasons=1},{{id='ammunition'},{id='fruit',spoils_half_in_days=3}})
assert(sales.demand(book,'ammunition:STEEL',at)==5.875 and sales.demand(book,'fruit',at)==6.25)
assert(not book.changed and sales.encode(book)==seasonal)
sales.note(book,'ammunition:STEEL',1.125,at+season)
sales.note(book,'ammunition:STEEL',-0.5,at+season)
local updated=assert(sales.decode(sales.encode(book)))
local trend=updated.lines['ammunition:STEEL']
assert(updated.at==at+season and book.changed and trend[1]==0.625 and trend[2]==3 and trend[3]==-0.75)
assert(trend[4]==2.5 and trend[5]==1.5 and updated.lines.fruit[2]==0.25)
sales.note(book,'ammunition:STEEL',0.625,at-5*season)
assert(sales.encode(book)==sales.encode(updated))
assert(not sales.decode('234[ammunition:STEEL:1,0,0,0]') and not sales.decode(seasonal..'x'))
assert(not sales.decode('234[ammunition:STEEL:0,0,0,0,0]'))
assert(not sales.decode('234[ammunition:STEEL:-1e-10,0,0,0,0]'))
assert(sales.decode('234[ammunition:STEEL:-1e-9,0,0,0,0]'))

local funds=setmetatable({reqscript=function(name)
    assert(name=='internal/resident-contracts/living_realms_store')
    return store
end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/living_realms_funds.lua','t',funds))()
local purse_id='300000091'
local purse_name='living-realms/coin/'..purse_id
local source_purse='270:GOLD=483 270:COPPER=3|p91=-8,25,p181=4,125'
persistent[purse_name]=source_purse
local currency={coin={name='coin',version=1,ids={300000091},rows={[purse_id]=source_purse}},
    release=6,houses={rows={}},money={rows={}},convoys={rows={}}}
local treasury_ledger={bridge={finished_convoys={}},towns={},shipments={}}
local coin_changes={}
assert(funds.update(coin_changes,treasury_ledger,currency,{}))
assert(#coin_changes==0 and persistent[purse_name]==source_purse)
currency.coin.rows[purse_id]=source_purse..',damaged'
local accepted,currency_reason=funds.update(coin_changes,treasury_ledger,currency,{})
assert(not accepted and currency_reason=='layout:coin/'..purse_id and #coin_changes==0)

local replacements={}
store.change(replacements,'stocks/15',raw,'[bars:STEEL:1]')
store.change(replacements,'convoys/8','original convoy','updated convoy')
store.change(replacements,'resident-contracts-handoff',nil,'resident-contracts-handoff/1')
assert(#replacements==3)

persistent['living-realms/convoys/8']='changed externally'
local before=writes
local ok, why=store.write(replacements)
assert(not ok and why=='changed:convoys/8' and writes==before)
assert(persistent[transfer_key]==nil and persistent['living-realms/stocks/15']==raw)
persistent['living-realms/convoys/8']='original convoy'

saving=false
assert(not pcall(store.write,replacements))
assert(persistent[transfer_key] and persistent['living-realms/stocks/15']=='[bars:STEEL:1]')
assert(persistent['living-realms/convoys/8']=='original convoy')
saving=true
assert(store.recover())
assert(persistent[transfer_key]==nil and persistent['living-realms/convoys/8']=='updated convoy')
assert(persistent['living-realms/resident-contracts-handoff']=='resident-contracts-handoff/1')
assert(persistent['living-realms/orders/9']=='unrelated native standing order')
before=writes
assert(store.recover() and writes==before)

print('Living Realms handoff preserves fractional stock, refuses stale records, and completes interrupted writes once.')
