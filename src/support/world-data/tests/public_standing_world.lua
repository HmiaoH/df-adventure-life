-- DF 53.17 native FalseIdentity rows observed with both ownership links and a union value.
local function name(text) return {has_name=true,text=text} end
local genuine={id=996,nemesis_id=4161,name=name('Genuine'),info={reputation={cur_identity=176,all_identities={176}}}}
local unrelated={id=7836,nemesis_id=996,name=name('Other'),info={reputation={cur_identity=-1,all_identities={}}}}
local aliases={[176]={id=176,type=1,histfig_id=996,nemesis_id=996,name=name('Local alias')},
    [177]={id=177,type=1,histfig_id=4161,nemesis_id=4161,name=name('Nemesis alias')}}
local function registry(items) return {find=function(id) return items[id] end} end
local env=setmetatable({
    reqscript=function() return {} end,
    df={historical_figure=registry{[996]=genuine,[7836]=unrelated},identity=registry(aliases),
        nemesis_record=registry{[996]={figure=unrelated},[4161]={figure=genuine}},
        identity_type={attrs={[1]={id_tag='nemesis_id'}}}},
    dfhack={df2utf=function(s) return s end,translation={translateName=function(n) return n.text end}},
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/public_standing_world.lua','t',env))()
assert(env.subject(996).id==176 and env.subject(996).label=='Local alias')
assert(env.subject(996,-1).id==nil and env.subject(996,-1).label=='Genuine')
assert(not env.subject(7836,176) and not env.subject(996,177))
genuine.info.reputation.cur_identity=177
assert(env.subject(996).label=='Nemesis alias')
assert(env.subject(996,176).label=='Local alias')
print('Public identity resolves the native figure/nemesis union only with ownership corroboration.')
