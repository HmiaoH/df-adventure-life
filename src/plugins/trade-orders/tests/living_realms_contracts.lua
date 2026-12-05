local held={contracts={['17']='4 8 food meat 15 2 1 0 4 1 2.5 201600 1 0',
    ['20']='4 9 food rare%20meat 10 4 1 0 4 0 0 100800 0 0'},
    loans={['8']='T1 P0.8[t:h4:2:3:8][p:g7:9:0:3]{g1:2}'},contracts_broken={}}
local counter={raw='counter',data={last=20}}
local store={
    records=function(name)
        local ids={}
        for id in pairs(held[name]) do ids[#ids+1]=tonumber(id) end
        return {name=name,ids=ids,rows=held[name],raw=name}
    end,
    document=function()return counter end,
    number_text=function(n)return ('%.17g'):format(n)end,
    encode_record=function(o)return tostring(o.data.last)end,
    change_records=function(changes,records,rows)for id,v in pairs(rows) do changes[records.name..'/'..id]=v end end,
    change=function(changes,k,_,v)changes[k]=v end,
}
local host={read_data_file=function()return {needs={{id='food',goods={'meat'}}}}end}
local releases=0
local mods={living_realms_store=store,host=host,trade_contracts={release=function()releases=releases+1 end}}
local env=setmetatable({reqscript=function(path)return assert(mods[path:match('[^/]+$')]) end},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/living_realms_contracts.lua','t',env))()
local function read()
    local saved={houses={rows={['4']='house'}},money={rows={['8']='money',['9']='money'}}}
    assert(env.load(saved))
    return saved
end
local function town(state,id)
    local key=tostring(id)
    state.towns[key]=state.towns[key] or {}
    return state.towns[key]
end
local function native_key(key)if key=='meat' then return 'MEAT:-1:1:7' end end
local function lr_key(key)if key=='MEAT:-1:1:7' then return 'meat' end end
local world={towns={}}
assert(env.import(world,read(),1,native_key,town))
local c=world.supply_contracts['lr/17']
assert(c.count==15 and c.period==2 and c.due==201600 and c.delivered==2.5 and c.lr_worked)
assert(not world.supply_contracts['lr/20'] and world.towns['8'].lr_contract_loans['4']==5)
c.delivered,c.debt=6.5,2
local held_at_fort={}
local kept=assert(env.export(held_at_fort,world,read(),lr_key,8))
assert(held_at_fort['contracts/17']==false and not held_at_fort['loans/8'] and not kept[c.id].owned)
assert(c.phase=='confirmed' and c.delivered==6.5 and c.debt==2 and c.due==201600)
local changes={}
local marks=assert(env.export(changes,world,read(),lr_key))
assert(changes['contracts/17']=='4 8 food meat 15 2 1 0 4 1 6.5 201600 1 0')
assert(changes['loans/8']=='T1 P0.8[t:h4:2:5:8][p:g7:9:0:3]{g1:2}')
assert(changes['contracts/20']==nil and not changes.contract_count)
env.committed(world,marks)
assert(c.lr_owned and releases==1)
held.contracts['17'],held.loans['8']=changes['contracts/17'],changes['loans/8']
held.contracts['17']='4 8 food meat 15 2 1 0 4 2 3 302400 1 1'
assert(env.import(world,read(),200,native_key,town))
assert(c.period==3 and c.delivered==3 and c.due==302400 and c.lr_short and not c.lr_owned)
assert(c.lr_posted_debt==2 and world.towns['8'].lr_contract_loans['4']==7)
changes={}
assert(env.export(changes,world,read(),lr_key))
assert(next(changes)==nil)
c.portions={['100']={phase='claimed'}}
marks=assert(env.export(changes,world,read(),lr_key))
assert(changes['contracts/17']==false and not marks['lr/17'].owned)
env.committed(world,marks)
held.contracts['17']=nil
assert(env.import(world,read(),200,native_key,town))
assert(c.phase=='confirmed' and not c.lr_owned)
c.portions=nil
changes={}
marks=assert(env.export(changes,world,read(),lr_key))
assert(env.decode(changes['contracts/17']).period==3 and not changes.contract_count)
env.committed(world,marks)
assert(env.import(world,read(),200,native_key,town))
assert(c.phase=='cancelled' and c.closed_by=='living-realms')
local bad=read()
held.loans['8']='T1 P1[junk]'
assert(not env.load(bad))
print('Living Realms standing orders share period, partial goods and debt by stable ID. Claimed cargo keeps one owner.')
