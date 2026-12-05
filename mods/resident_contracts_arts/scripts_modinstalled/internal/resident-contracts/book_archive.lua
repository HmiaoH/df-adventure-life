-- Preserve the text and attribution of player-authored manuscript editions
-- independently of the physical medium and native written-content objects.
--@ module=true
local books=reqscript('internal/resident-contracts/books')
local manuscripts=reqscript('internal/resident-contracts/manuscripts')
local subjects=reqscript('internal/resident-contracts/work_subjects')
local key='resident-contracts/book-archive/v1'
local editor='player_manuscript_editor'
local state,dirty

local nature_names={fact='有据记述',hearsay='转述',fiction='虚构'}
local section_names={date='日期',place='地点',citations='引用'}
local layout_names={single='独立单篇',chaptered='分章'}
local role_names={Subject='主题',Character='出场人物',Recipient='收信人',MoralLesson='寓意',ValueAgenda='价值主张'}

local function data()
    if not state then
        state=dfhack.persistent.getWorldData(key,{editions={},roots={},titles={},works={},next_id=1})
    end
    return state
end

local function section_key(id)
    return key..'/work/'..id
end

local function save()
    if not dirty then return end
    dfhack.persistent.saveWorldData(key,state)
    dirty=false
end

function reset()
    state,dirty=nil,nil
end

local function named_object(id,target)
    local object=target.find(id)
    if object and object.name then
        local name=dfhack.df2utf(dfhack.translation.translateName(object.name,true))
        if name~='' then return name end
    end
end

local function named_ref(ref,class_name,field,target_type,label)
    if not df[class_name]:is_instance(ref) then return end
    local id=ref[field]
    if id<0 then return end
    local name=named_object(id,df[target_type])
    return ('%s #%d%s'):format(label,id,name and ' · '..name or '')
end

local function reference(ref,role)
    if df.general_ref_written_contentst:is_instance(ref) then
        local id=ref.written_content_id
        if role==df.writing_role_type.Chapter or id<0 then return end
        local title=manuscripts.work_title(df.written_content.find(id))
        return ('作品 #%d%s'):format(id,title and title~='' and ' · '..title or '')
    end
    if df.general_ref_historical_eventst:is_instance(ref) then
        local id=ref.event_id
        if id<0 then return end
        local name=books.event_title(nil,id)
        return ('史事 #%d%s'):format(id,name and ' · '..name or '')
    end
    if df.general_ref_value_levelst and df.general_ref_value_levelst:is_instance(ref) then
        return df.value_type[ref.value]
    end
    return named_ref(ref,'general_ref_historical_figurest','hist_figure_id','historical_figure','人物') or
        named_ref(ref,'general_ref_sitest','site_id','world_site','地点') or
        named_ref(ref,'general_ref_entity','entity_id','historical_entity','团体')
end

local function snapshot(work,content)
    local fields={}
    local function add(label,value)
        if value~=nil and value~='' then fields[#fields+1]={label=label,value=value} end
    end
    local name=named_object(work.author,df.historical_figure)
    local genre=content and manuscripts.genre(content.genre)
    add('作品 ID',work.id)
    add('作者',name and ('%s（#%d）'):format(name,work.author) or ('#%d'):format(work.author))
    add('体裁',genre and (genre.free and (content.journal_style=='travel' and '旅行日志' or '自撰日志')
        or genre.name) or df.written_content_type[work.type])
    if work.page_start>=1 and work.page_end>=work.page_start then
        add('页码',('%d–%d'):format(work.page_start,work.page_end))
    end
    if work.chapter_number>0 then add('章序',work.chapter_number) end
    if work.section_number>0 then add('节序',work.section_number) end
    add('题材',content and subjects.describe(content.spec) or subjects.title(work))
    if content then
        add('体例',layout_names[content.layout])
        add('来源性质',nature_names[content.source] or manuscripts.source(content.source))
        add('章节性质',nature_names[content.nature] or manuscripts.source(content.nature))
        add('前版作品 ID',content.previous)
        local names=content.native_name
        if names then
            add('原语言书名',names.native)
            add('译名',names.translated)
        end
        if content.style then
            add('原生文风',('%s · %s · %s'):format(content.style.name,content.style.strength,content.style.skill))
        end
        if content.scholar then add('学术主题',subjects.topic_name(content.scholar)) end
        local style=content.fields and content.fields.tone
        for _,field in ipairs(genre and genre.fields or {}) do
            add(field[2],content.fields and content.fields[field[1]])
            if field[1]=='tone' then style=nil end
        end
        if genre and not genre.free then add('文风',style) end
        for _,field in ipairs(manuscripts.section_fields()) do
            add(section_names[field[1]] or field[2],content.section_fields and content.section_fields[field[1]])
        end
    end
    for index,ref in ipairs(work.refs) do
        local role=work.ref_aux[index]
        add(role_names[df.writing_role_type[role]] or '关联来源',reference(ref,role))
    end
    return {title=manuscripts.work_title(work),section_title=content and content.section_title,
        fields=fields,body=content and content.body}
end

local function player_text(content,legacy)
    if not content or type(content.body)~='string' or not content.body:find('%S') then return false end
    if content.origin==editor then return true end
    -- Old manuscript and lesson-note editions stored genre, source and body
    -- together after the editor finalized them. Performance notes have no
    -- manuscript genre and never authorize an archival book edition.
    return legacy and not content.editor and not content.performance_fields and
        manuscripts.genre(content.genre) and manuscripts.source(content.source)~=nil
end

local function register(item,root,legacy)
    if not root or root.author<0 then return end
    local root_edition=manuscripts.edition(root)
    if not root_edition then return end
    local ledger=data()
    if ledger.roots[tostring(root.id)] then return end
    local physical=item and books.physical_contents(item) or {root.id}
    if physical[1]~=root.id then return end

    local ids,captured={},{}
    local has_text=false
    local incomplete=books.visit_volume(item,function(work)
        if not work or work.author~=root.author then return true end
        local record=manuscripts.edition(work)
        local content=record and record.content
        has_text=has_text or player_text(content,legacy or work.id~=root.id)
        local id=tostring(work.id)
        ids[#ids+1]=id
        if not ledger.works[id] then captured[id]={work=work,content=content} end
    end,physical)
    if incomplete or not has_text then return end

    local folder=dfhack.getSavePath()
    local id=ledger.next_id
    local title=manuscripts.work_title(root)
    local entry={id=id,title=title,root=root.id,
        item=item and item.id,author=root.author,author_name=named_object(root.author,df.historical_figure),
        previous=root_edition.content.previous,works=ids,
        world=folder and folder:match('([^/\\]+)[/\\]*$')}
    -- Write new work snapshots first. The catalog is small and can be saved
    -- independently. A retry can reuse keys left by an interrupted publish.
    for work_id,capture in pairs(captured) do
        local work_key=section_key(work_id)
        if not dfhack.persistent.getWorldDataString(work_key) then
            dfhack.persistent.saveWorldData(work_key,snapshot(capture.work,capture.content))
        end
        ledger.works[work_id]=true
    end
    ledger.editions[tostring(id)]=entry
    ledger.titles[title]=ledger.titles[title] or {}
    table.insert(ledger.titles[title],id)
    ledger.roots[tostring(root.id)]=id
    ledger.next_id=id+1
    dirty=true
end

function record(item,root)
    local ok,err=pcall(function()
        register(item,root,false)
        save()
    end)
    if not ok then dfhack.printerr('Could not archive finished manuscript: '..tostring(err)) end
end

local function migrate()
    local ledger=data()
    if not ledger.migrated then
        local roots={}
        for id,entry in manuscripts.saved_editions() do
            if manuscripts.genre(entry.content.genre) then roots[#roots+1]=tonumber(id) end
        end
        table.sort(roots)
        for _,id in ipairs(roots) do
            local work=df.written_content.find(id)
            if work and work.chapter_number<1 and work.poetic_form<0 and manuscripts.edition(work) then
                register(nil,work,true)
            end
        end
        ledger.migrated=true
        dirty=true
    end
    save()
    return ledger
end

function edition(id)
    return migrate().editions[tostring(id)]
end

function named(title)
    local ledger=migrate()
    local matches={}
    for _,id in ipairs(ledger.titles[title] or {}) do
        matches[#matches+1]=ledger.editions[tostring(id)]
    end
    return matches
end

function sections(entry)
    local result={}
    for _,id in ipairs(entry.works) do
        result[#result+1]=assert(dfhack.persistent.getWorldData(section_key(id)),'Missing archived chapter '..id)
    end
    return result
end
