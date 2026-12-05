-- Signing a trade agreement discloses the named places only to its parties.
local figures={[11]={},[12]={}}
local sites={}
for id=1,9 do sites[id]={id=id,pos={x=id,y=1},flag={}} end
local df={world_site={find=function(id) return sites[id] end},
    historical_figure={find=function(id) return figures[id] end},
    historical_figure_info={new=function() return {} end},
    knowledge_profilest={new=function() return {heard_of_stid={}} end}}
local utils={insert_sorted=function(list,id)
    for i,existing in ipairs(list) do
        if existing==id then return false end
        if existing>id then table.insert(list,i,id);return true end
    end
    list[#list+1]=id
    return true
end}
local modules=setmetatable({}, {__index=function(t,k) t[k]={};return t[k] end})
local function load(name)
    local module=setmetatable({df=df,dfhack={},require=function(dep) assert(dep=='utils');return utils end,
        reqscript=function(path) return modules[path:match('[^/]+$')] end}, {__index=_G})
    assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',module))()
    modules[name]=module
    return module
end
local knowledge=load('world_sites')
local me,other={hist_figure_id=11},{hist_figure_id=12}
knowledge.learn_site(me,99)
assert(not figures[11].info)
local orders=load('orders')
orders.track_book=function() end
local book={orders_text_version=1,orders={
    {owner=11,site=3,remote={route={site=2,way={8,9}},source_shop={site=9}}},
    {site=4},{owner=12,site=7},{personal=true,site=7},{shared=true,site=9}},quests={{site=8}}}
local trade=load('trade_orders_plugin')
trade.hooks.restore(book,me)
assert(table.concat(knowledge.heard_of_sites(11),',')=='2,3,4')
assert(not knowledge.heard_of_sites(12))
local ledger={jobs={
    ['21']={id=21,owner=11,source=1,dest=4,procurement=true,dock={delivery={site=4}},
        rows={{shop={site=5}}},way={8,9}},
    ['22']={id=22,owner=11,source=1,dest=4,dock={delivery={site=4},pickup={site=6}}},
    ['23']={id=23,owner=12,source=7,dest=8,dock={delivery={site=8},pickup={site=7}}},
}}
modules.adventure_economy.get_state=function() return ledger end
local freight=load('freight_market')
book.freight_journal={21}
assert(freight.hooks.restore(book,me))
assert(table.concat(book.freight_journal,',')=='21,22')
assert(table.concat(knowledge.heard_of_sites(11),',')=='1,2,3,4,5,6')
assert(not freight.hooks.restore(book,me))
assert(not figures[12].info)
freight.hooks.restore({},other)
assert(table.concat(knowledge.heard_of_sites(12),',')=='7,8')
assert(table.concat(knowledge.heard_of_sites(11),',')=='1,2,3,4,5,6')
print('Legacy and restored signed freight and artisan locations are actor-specific, sorted and idempotent')
