local function native_vector(values)
    return setmetatable({}, {
        __len=function() return #values end,
        __index=function(_,i) return values[i+1] end,
        __ipairs=function()
            return function(_,i)
                i=i+1
                if values[i+1] then return i,values[i+1] end
            end,nil,-1
        end,
    })
end

local function reaction(code,index)
    local wood={reagent=true,item_type=1,quantity=1,code='log',flags={},flags3={},contains={},min_dimension=-1}
    function wood:matchesRoot(item,i) return i==index and item.type==1 end
    local edge={reagent=true,item_type=-1,quantity=1,code='tool',flags={PRESERVE_REAGENT=true},
        flags3={edged=true},contains={},min_dimension=-1}
    function edge:matchesRoot(item,i) return i==index and item.sharp end
    for _,reagent in ipairs{wood,edge} do
        function reagent:contribute_to_job_req(filters,slot,i)
            assert(i==index)
            filters[slot]=self
        end
    end
    local product={product=true,item_type=7,item_subtype=0,probability=100,count=1,product_to_container='',
        flags={GET_MATERIAL_SAME=true},get_material={reagent_code='log'}}
    return {code=code,name=code:lower(),index=index,skill=4,flags={ADVENTURE_MODE_ENABLED=true},
        building={type=native_vector{10},subtype=native_vector{2},custom=native_vector{-1}},
        products=native_vector{product},reagents=native_vector{wood,edge}}
end

local shield=reaction('MAKE WOODEN SHIELD',0)
local fortress=reaction('FORTRESS ONLY',1)
fortress.flags.ADVENTURE_MODE_ENABLED=false
local field=reaction('FIELD CARVING',2)
field.building.type=native_vector{}
local random=reaction('VARIABLE RESULT',3)
random.products[0].probability=25
local complex=reaction('MATERIAL IN A BAG',4)
complex.reagents[0].contains={1}
local wrong=reaction('UNRESOLVED MATERIAL',5)
wrong.products[0].get_material.reagent_code='missing'
local multi=reaction('MULTI-SLOT WORKSHOP',6)
local fitting={reagent=true,item_type=2,quantity=3,code='stone',flags={},flags3={},contains={},min_dimension=-1}
multi.reagents=native_vector{multi.reagents[0],multi.reagents[1],fitting}
local entries=native_vector{shield,fortress,field,random,complex,wrong,multi}
local world={world_data={},raws={reactions={reactions=entries}}}
local items,moves={},{}
local g=setmetatable({SC_WORLD_UNLOADED=21,
    df={global={world=world},building_type={Workshop=10,Furnace=11},
        item_type={WOOD=1,BOULDER=2,SKIN_TANNED=3,ROUGH=4},job_role_type={Reagent=1},building_item_role_type={TEMP=0},
        reaction_product_itemst={is_instance=function(_,obj) return obj.product end},
        reaction_reagent_itemst={is_instance=function(_,obj) return obj.reagent end},item={find=function(id) return items[id] end}},
    dfhack={onStateChange={},
        job={attachJobItem=function(job,item,role,index,position)
            assert(role==1 and position==-1)
            job.items[index]=item
            return true
        end},items={moveToGround=function(item,pos) moves[item.id]=pos;return true end}}},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/workshop_reactions.lua','t',g))()
local list=g.list()
assert(#list==1 and list[1].label=='Make wooden shield')
assert(g.for_code('MULTI-SLOT WORKSHOP') and not g.get('reaction/MULTI-SLOT WORKSHOP'))
assert(not g.for_code('MATERIAL IN A BAG') and not g.for_code('VARIABLE RESULT') and not g.for_code('UNRESOLVED MATERIAL'))
local recipe=assert(g.get('reaction/MAKE WOODEN SHIELD'))
assert(g.get('old-construction')==nil and g.get('reaction/FORTRESS ONLY')==nil)
local workshop={getType=function() return 10 end,getSubtype=function() return 2 end,contained_items={}}
assert(g.matches_building(recipe,workshop))
assert(not g.matches_building(recipe,{getType=function() return 11 end}))
local raw={id=80,type=1,count=3,flags={},getStackSize=function(self) return self.count end}
items[raw.id]=raw
local blade={id=81,sharp=true}
assert(g.matches_item(recipe,raw,false) and g.matches_item(recipe,blade,true))
assert(not g.matches_item(recipe,{id=82,sharp=false},true))
local native={job_items={},items={}}
g.attach(native,recipe,raw,blade)
assert(native.items[0]==raw and native.items[1]==blade and native.job_items[1]==shield.reagents[1])
local job={material=raw.id,reaction_input={count=3,first=90,mt=420,mi=31}}
local function item(id,mat_index)
    return {id=id,getType=function() return 7 end,getSubtype=function() return 0 end,
        getMaterial=function() return 420 end,getMaterialIndex=function() return mat_index end}
end
local p={x=12,y=15,z=2}
workshop.contained_items={{item=item(89,31),use_mode=0},{item=item(90,30),use_mode=0},
    {item=item(91,31),use_mode=2},{item=item(92,31),use_mode=0}}
assert(not g.finish(recipe,job,workshop,p) and not next(moves))
raw.count=2
assert(g.finish(recipe,job,workshop,p) and moves[92]==p and next(moves)==92 and next(moves,92)==nil)
g.dfhack.onStateChange.resident_contracts_workshop_reactions(g.SC_WORLD_UNLOADED)
world.raws.reactions.reactions=native_vector{fortress}
assert(#g.list()==0)
print('Workshop reactions: active raw recipes, native reagent filters, retained tools, and matching output passed.')
