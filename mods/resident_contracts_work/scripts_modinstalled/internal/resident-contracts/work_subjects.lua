-- Carry the subject from DF's image creator into native written content.
--@ module=true
local A=df.job_art_specifier_type
local topics={}
local storage='resident-contracts/written-subjects/v1'
local scholarly_fields={'philosophy','philosophy2','math','math2','history','astronomy','naturalist',
    'chemistry','geography','medicine','medicine2','medicine3','engineering','engineering2'}
local writing_roles={
    {'Subject','Subject'}, {'Character','Character'}, {'Recipient','Recipient'},
    {'MoralLesson','Moral lesson'}, {'ValueAgenda','Value agenda'},
}

local function topic(kind,class,field,target,form)
    topics[kind]={ref=class,field=field,target=target,form=form}
end
topic(A.HistoricalFigure,df.general_ref_historical_figurest,'hist_figure_id',df.historical_figure,'Biography')
topic(A.Site,df.general_ref_sitest,'site_id',df.world_site,'Chronicle')
topic(A.Entity,df.general_ref_entity,'entity_id',df.historical_entity,'CulturalHistory')

local function artwork(spec)
    local chunk=df.art_image_chunk.find(spec.id)
    if chunk and spec.subid>=0 and spec.subid<#chunk.images then return chunk.images[spec.subid].art_image end
end

-- Some images only depict shapes. Their exact chunk/member pair still belongs
-- to the work, even when there is no corresponding written-content general_ref.
function describe(spec)
    if not spec or spec.type==A.None then return end
    local entry=topics[spec.type]
    local obj=entry and entry.target.find(spec.id)
    if spec.type==A.ArtImage then obj=artwork(spec) end
    if spec.name and spec.name~='' then return spec.name end
    if obj and obj.name and obj.name.has_name then
        return dfhack.df2utf(dfhack.translation.translateName(obj.name,true))
    end
end

local function references(spec)
    local list={}
    local function add(class,field,id)
        for _,r in ipairs(list) do if r.new==class and r[field]==id then return end end
        list[#list+1]={new=class,[field]=id}
    end
    local entry=topics[spec.type]
    if entry and entry.target.find(spec.id) then
        add(entry.ref,entry.field,spec.id)
    elseif spec.type==A.ArtImage then
        local art=artwork(spec)
        if art then
            if art.event>=0 and df.history_event.find(art.event) then add(df.general_ref_historical_eventst,'event_id',art.event) end
            for _,element in ipairs(art.elements) do
                if df.art_image_element_creaturest:is_instance(element) and element.histfig>=0
                        and df.historical_figure.find(element.histfig) then
                    add(df.general_ref_historical_figurest,'hist_figure_id',element.histfig)
                end
            end
        end
    end
    return list
end

function book_title(spec,kind)
    local entry=topics[spec.type]
    kind=kind or df.written_content_type[entry and entry.form or 'Essay']
    local desc=references(spec)[1]
    if desc then
        local ref=desc.new:new()
        for field,value in pairs(desc) do if field~='new' then ref[field]=value end end
        local out=df.new('string')
        local ok=pcall(ref.generateTitle,ref,kind,out)
        local title=ok and out.value
        ref:delete();out:delete()
        if title and title:find('%S') then return title,kind end
    end
    local name=describe(spec)
    if name then return dfhack.utf2df(name),kind end
end

function attach(work,spec,role)
    role=role or df.writing_role_type.Subject
    local n=#work.refs
    if #work.ref_aux~=n then return false end
    local ok,err=pcall(function()
        for _,r in ipairs(references(spec)) do
            local duplicate=false
            for index,ref in ipairs(work.refs) do
                if work.ref_aux[index]==role and r.new:is_instance(ref) then
                    for field,value in pairs(r) do if field~='new' and ref[field]==value then duplicate=true end end
                end
            end
            if not duplicate then work.refs:insert('#',r);work.ref_aux:insert('#',role) end
        end
    end)
    if not ok then
        while #work.refs>n do local last=#work.refs-1;local ref=work.refs[last];work.refs:erase(last);ref:delete() end
        work.ref_aux:resize(n)
        dfhack.printerr(err)
    end
    return ok
end

function roles()
    return writing_roles
end

local function learned(a)
    local hf=a and df.historical_figure.find(a.hist_figure_id)
    local profile=hf and hf.info and hf.info.known_info
    return profile and profile.knowledge
end

function topic_name(topic)
    return topic and topic.name:gsub('_',' '):lower()
end

function knows_topic(a,topic)
    local knowledge=learned(a)
    local field=topic and scholarly_fields[topic.category+1]
    local flags=knowledge and field and knowledge[field]
    if not flags then return false end
    for key,set in pairs(flags) do
        if key==topic.name then return set==true end
    end
    return false
end

function topics_known(a)
    local choices={}
    local knowledge=learned(a)
    if not knowledge then return choices end
    for i,field in ipairs(scholarly_fields) do
        for name,set in pairs(knowledge[field]) do
            if type(name)=='string' and name~='whole' and set==true then
                choices[#choices+1]={category=i-1,name=name}
            end
        end
    end
    table.sort(choices,function(l,r) return l.name<r.name end)
    return choices
end

function add_scholar(work,topic,role)
    local flags=scholarly_fields[topic.category+1]
    if not flags then return false end
    role=role or df.writing_role_type.Subject
    for index,existing in ipairs(work.refs) do
        if df.general_ref_knowledge_scholar_flagst:is_instance(existing) and work.ref_aux[index]==role
                and existing.knowledge.flag_type==topic.category
                and existing.knowledge.flag_data['flags_'..topic.category][topic.name] then return true end
    end
    local ref=df.general_ref_knowledge_scholar_flagst:new()
    local ok,err=pcall(function()
        ref.knowledge.flag_type=topic.category
        ref.knowledge.flag_data['flags_'..topic.category].whole=0
        ref.knowledge.flag_data['flags_'..topic.category][topic.name]=true
    end)
    if not ok then ref:delete();dfhack.printerr(err);return false end
    work.refs:insert('#',ref)
    work.ref_aux:insert('#',role)
    return true
end

function remember(work,spec)
    local all=dfhack.persistent.getWorldData(storage,{})
    all[tostring(work.id)]={author=work.author,kind=work.type,spec=spec}
    dfhack.persistent.saveWorldData(storage,all)
end

function specification(work)
    local r=dfhack.persistent.getWorldData(storage,{})[tostring(work.id)]
    if r and r.author==work.author and r.kind==work.type then return r.spec end
end

function original_specification(work)
    local selected=specification(work)
    if selected then return selected end
    for i,ref in ipairs(work.refs) do
        if work.ref_aux[i]==df.writing_role_type.Subject then
            for kind,entry in pairs(topics) do
                if entry.ref:is_instance(ref) and entry.target.find(ref[entry.field]) then
                    return {type=kind,id=ref[entry.field],subid=-1}
                end
            end
        end
    end
end

function title(work)
    return describe(specification(work))
end
