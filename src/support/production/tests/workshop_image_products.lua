local A={None=-1,HistoricalFigure=0,Site=1,Entity=2,ArtImage=3}
local symbol={art_image_types={2},art_image_ids={29},art_image_subids={5}}
local entity={name={has_name=true,text='The Silver Gate'},resources=symbol}
local site={name={has_name=true,text='Hearthhall'},cur_owner_id=9,civ_id=14}
local design={elements={[0]={name='a five-pointed star'}}}
local chunk={images={[0]={art_image=design},[1]={}}}
local env=setmetatable({
    df={job_art_specifier_type=A,entity_art_image_type={MAIN_SYMBOL=2},
        art_image_chunk={find=function(id) if id==10 then return chunk end end},
        historical_entity={find=function(id) if id==14 then return entity end end},
        world_site={find=function(id) if id==21 then return site end end},
        item_statuest={is_instance=function() return false end}},
    dfhack={translation={translateName=function(name) return name.text end},
        df2utf=function(s) return s end,utf2df=function(s) return s end},
    require=function() return {call_with_string=function(element)return element.name end} end,
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/workshop_image_products.lua','t',env))()
local function verify(spec,id,subid,label)
    assert(env.available(spec))
    local job={art_spec=spec}
    local ref,item={id=93,subid=3},{}
    assert(env.apply(job,ref,nil,item))
    assert(ref.id==id and ref.subid==subid and item.description==label)
    local saved=job.workshop_image
    assert(env.apply(job,ref,nil,item) and job.workshop_image==saved)
    return ref
end
verify({type=A.ArtImage,id=10,subid=0},10,0,'a five-pointed star')
assert(not env.available({type=A.ArtImage,id=10,subid=1}))
assert(not env.available({type=A.Site,id=42}))
assert(verify({type=A.Entity,id=14},29,5,'The Silver Gate').civ_id==14)
assert(verify({type=A.Site,id=21},29,5,'Hearthhall').site_id==21)
print('Workshop images: exact image references, civilization symbols, site fallback and retry passed.')
