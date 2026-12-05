--@ module=true
local A=df.job_art_specifier_type
local utils=require('utils')

local function artwork(id,subid)
    local chunk=df.art_image_chunk.find(id)
    if chunk and subid>=0 and subid<#chunk.images then return chunk.images[subid].art_image end
end

local function symbol(entity)
    if not entity then return end
    local r=entity.resources
    for i,kind in ipairs(r.art_image_types) do
        if kind==df.entity_art_image_type.MAIN_SYMBOL and r.art_image_ids[i]>=0 and r.art_image_subids[i]>=0 then
            return r.art_image_ids[i],r.art_image_subids[i]
        end
    end
end

local function site_symbol(site)
    local id,subid=symbol(df.historical_entity.find(site.cur_owner_id))
    if id then return id,subid end
    return symbol(df.historical_entity.find(site.civ_id))
end

local function artwork_spec(spec)
    if spec.type==A.ArtImage and spec.id>=0 and spec.subid>=0 then return spec.id,spec.subid end
    if spec.type==A.Entity then return symbol(df.historical_entity.find(spec.id)) end
    local site=spec.type==A.Site and df.world_site.find(spec.id)
    if site then return site_symbol(site) end
end

function available(spec)
    if not spec or spec.type==A.None then return true end
    if spec.type==A.HistoricalFigure then return df.historical_figure.find(spec.id)~=nil end
    if spec.type==A.ArtImage then return artwork(spec.id,spec.subid)~=nil end
    return artwork_spec(spec)~=nil
end

local function portrait(figure,worker)
    -- Follow the engine's chunk and member counters, so the next native
    -- image and a cold save both see this image as an ordinary world entry.
    local world=df.global.world
    local counter=world.worldgen
    local id,subid=counter.next_art_image_chunk_id,counter.next_art_image_chunk_offset
    local chunk=id>=0 and df.art_image_chunk.find(id)
    if not chunk or subid<0 or subid>=#chunk.images or chunk.images[subid].art_image then
        chunk=df.art_image_chunk:new()
        id,subid=df.global.art_image_chunk_next_id,0
        chunk.id=id
        world.art_image_chunks.all:insert('#',chunk)
        df.global.art_image_chunk_next_id=id+1
    end
    local image=df.art_image:new()
    image.id,image.subid,image.artist=id,subid,worker.hist_figure_id
    image.event,image.site,image.mat_type,image.mat_index=-1,-1,-1,-1
    image.spec_ref_type=df.specific_ref_type.NONE
    image.year,image.season_tick=df.global.cur_year,df.global.cur_season_tick
    local person=df.art_image_element_creaturest:new()
    person.race,person.caste,person.histfig,person.count=figure.race,figure.caste,figure.id,1
    image.elements:insert('#',person)
    chunk.images[subid].art_image=image
    counter.next_art_image_chunk_id,counter.next_art_image_chunk_offset=id,subid+1
    return id,subid
end

local function native_name(obj)
    return obj and obj.name.has_name and dfhack.translation.translateName(obj.name,true)
end

function apply(job,ref,worker,item)
    local spec=job.art_spec
    if not spec or spec.type==A.None then return ref.id>=0 and ref.subid>=0 end
    local result=job.workshop_image
    if not result then
        local id,subid=artwork_spec(spec)
        local title=spec.name and dfhack.utf2df(spec.name)
        if spec.type==A.HistoricalFigure then
            local figure=df.historical_figure.find(spec.id)
            if not figure then return false end
            id,subid=portrait(figure,worker)
            title=native_name(figure) or utils.call_with_string(artwork(id,subid).elements[0],'getName',false,true,false)
        elseif spec.type==A.Entity then
            title=native_name(df.historical_entity.find(spec.id))
        elseif spec.type==A.Site then
            title=native_name(df.world_site.find(spec.id))
        end
        if not id then return false end
        result={id=id,subid=subid,title=title and dfhack.df2utf(title)}
        job.workshop_image=result
    end
    ref.id,ref.subid=result.id,result.subid
    if spec.type==A.Site then ref.site_id=spec.id end
    if spec.type==A.Entity then ref.civ_id=spec.id end
    if item then
        local image=artwork(ref.id,ref.subid)
        local element=image and image.elements[0]
        local name=result.title and dfhack.utf2df(result.title)
        item.description=name or (element and utils.call_with_string(element,'getName',false,true,false)) or ''
        if df.item_statuest:is_instance(item) then
            local kind,variant=df.new('int32_t'),df.new('int32_t')
            kind.value,variant.value=-1,-1
            if element then element:getGraphicsInfo(kind,variant) end
            item.art_graphics_type,item.art_graphics_id=kind.value,variant.value
            kind:delete();variant:delete()
        end
    end
    return true
end
