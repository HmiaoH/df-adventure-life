-- Per-world drafts and final text use historical figure, medium and work IDs.
-- A native work ID identifies a written edition, including on a copy or codex.
--@ module=true
local key='resident-contracts/manuscript-editions/v1'
local state

local function data()
    if not state then state=dfhack.persistent.getWorldData(key,{drafts={},editions={},compositions={}}) end
    state.drafts=state.drafts or {}
    state.editions=state.editions or {}
    state.compositions=state.compositions or {}
    return state
end

local function save()
    dfhack.persistent.saveWorldData(key,state)
end

function copy(value)
    if type(value)~='table' then return value end
    local result={}
    for key,entry in pairs(value) do result[key]=copy(entry) end
    return result
end

function reset()
    state=nil
end

local function draft_key(author,medium)
    return ('%d/%d'):format(author,medium)
end

function draft(author,medium)
    return data().drafts[draft_key(author,medium)]
end

function save_draft(author,medium,value)
    data().drafts[draft_key(author,medium)]=value
    save()
end

function composition(author,kind,form)
    return data().compositions[draft_key(author,kind)..'/'..form]
end

function save_composition(author,kind,form,value)
    data().compositions[draft_key(author,kind)..'/'..form]=value
    save()
end

function edition(work)
    local value=work and data().editions[tostring(work.id)]
    if value and value.author==work.author and value.native_title==work.title and value.kind==work.type then return value end
end

function saved_editions()
    return pairs(data().editions)
end

function publish(entries)
    for _,entry in ipairs(entries) do
        local work,content=entry.work,entry.content
        data().editions[tostring(work.id)]={author=work.author,native_title=work.title,kind=work.type,content=content}
    end
    save()
end

local genres={
    {id='biography',name='Biography',native='Biography',subject='HistoricalFigure',fields={
        {'scope','Time span'}, {'layout','Biographical approach'}, {'sources','Sources and citations'}}},
    {id='chronicle',name='Chronicle',native='Chronicle',chaptered=true,fields={
        {'scope','Time span'}, {'place','Place or region'}, {'layout','Chronology'}, {'sources','Sources and citations'}}},
    {id='guide',name='Site guide',native='Guide',fields={
        {'scope','Area or topic'}, {'layout','Route or organization'}, {'sources','Sources and citations'}}},
    {id='manual',name='Manual',native='Manual',academic=true,fields={
        {'scope','Skill or topic'}, {'materials','Materials and tools'}, {'layout','Procedure'}, {'sources','Sources and citations'}}},
    {id='culture',name='Cultural history',native='CulturalHistory',subject='Entity',fields={
        {'scope','Time span'}, {'layout','Historical approach'}, {'sources','Sources and citations'}}},
    {id='essay',name='Essay',native='Essay',academic=true,fields={
        {'voice','Point of view'}, {'tone','Tone'}, {'layout','Argument'}, {'ending','Conclusion'}, {'sources','Sources and citations'}}},
    {id='fiction',name='Short story',native='ShortStory',fields={
        {'voice','Point of view'}, {'tone','Tone'}, {'setting','Setting'}, {'layout','Plot'}, {'ending','Ending'}, {'sources','Sources and citations'}}},
    {id='story',name='Oral story',native='ShortStory',fields={
        {'voice','Storyteller'}, {'tone','Tone'}, {'setting','Setting'}, {'layout','Plot'}, {'ending','Ending'}, {'sources','Sources and citations'}}},
    {id='sermon',name='Sermon',native='Essay',fields={
        {'voice','Speaker'}, {'tone','Tone'}, {'setting','Setting'}, {'layout','Argument'}, {'ending','Conclusion'}, {'sources','Sources and citations'}}},
    {id='novel',name='Novel',native='Novel',chaptered=true,fields={
        {'voice','Point of view'}, {'setting','Setting'}, {'layout','Plot'}, {'ending','Ending'}}},
    {id='play',name='Play',native='Play',fields={
        {'voice','Cast'}, {'setting','Setting'}, {'layout','Scenes and acts'}, {'ending','Ending'}}},
    {id='letter',name='Letter',native='Letter',fields={
        {'voice','Sender'}, {'scope','Purpose'}, {'ending','Closing'}}},
    {id='encyclopedia',name='Encyclopedia',native='Encyclopedia',chaptered=true,academic=true,fields={
        {'scope','Area or topic'}, {'layout','Organization'}, {'sources','Sources and citations'}}},
    {id='dictionary',name='Dictionary',native='Dictionary',academic=true,fields={
        {'scope','Language or terminology'}, {'layout','Organization'}, {'sources','Sources and citations'}}},
    {id='atlas',name='Atlas',native='Atlas',academic=true,fields={
        {'place','Place or region'}, {'layout','Route or organization'}, {'sources','Sources and citations'}}},
    {id='free_journal',name='Personal journal',native='Essay',chaptered=true,free=true,fields={}},
}
local variants={
    {'fact','Documented account'}, {'hearsay','Retelling'}, {'fiction','Fiction'},
}
local chapter_fields={{'date','Chapter date'},{'place','Chapter place'},{'citations','Chapter citations'}}

function section_fields()
    return chapter_fields
end

function forms()
    return genres
end

function genre(id)
    for _,entry in ipairs(genres) do if entry.id==id then return entry end end
end

function genre_for(kind)
    for _,entry in ipairs(genres) do
        if kind~=nil and df.written_content_type[entry.native]==kind then return entry end
    end
    return genre('essay')
end

function sources()
    return variants
end

function source(id)
    for _,entry in ipairs(variants) do if entry[1]==id then return entry[2] end end
end

function default_source(id)
    if id=='free_journal' then return end
    return (id=='fiction' or id=='story') and 'fiction' or 'fact'
end

local function nonempty(value)
    return type(value)=='string' and value:find('%S')~=nil
end

function native_string(value)
    if not valid_title(value) then return end
    local encoded=dfhack.utf2df(value)
    if dfhack.df2utf(encoded)==value then return encoded end
end

function valid_title(value)
    return nonempty(value) and not value:find('[%c]') and utf8.len(value)~=nil
end

function work_title(work)
    if not work then return end
    local rendered=edition(work)
    return rendered and rendered.content.title or dfhack.df2utf(work.title)
end

function display_string(value)
    local encoded=dfhack.utf2df(value)
    return dfhack.df2utf(encoded)==value and encoded or value
end

function subject_matches(form,spec)
    return not spec or not form.subject or spec.type==df.job_art_specifier_type[form.subject]
end

function change_genre(draft,id,kind)
    local form=genre(id)
    if not form or draft.genre==id or draft.base or draft.lesson then return end
    draft.themes=draft.themes or {}
    draft.layouts=draft.layouts or {}
    draft.themes[draft.genre]={spec=draft.spec,event=draft.event,scholar=draft.scholar,source=draft.source}
    draft.layouts[draft.genre]=draft.chaptered or false
    local theme=draft.themes[id]
    if not theme then
        theme=not form.free and {spec=subject_matches(form,draft.spec) and draft.spec or nil,
            event=draft.event,scholar=form.academic and draft.scholar or nil,source=draft.source} or {}
    end
    draft.spec,draft.event,draft.source=theme.spec,theme.event,theme.source or default_source(id)
    draft.scholar=theme.scholar
    draft.genre=id
    local layout=draft.layouts[id]
    if layout==nil then layout=form.chaptered end
    draft.chaptered=kind=='quire' and layout==true
end

function section_count(draft)
    return (draft.chaptered or draft.base) and #draft.sections or math.min(#draft.sections,1)
end

function page_count(draft)
    local pages=0
    for index=1,section_count(draft) do pages=pages+(draft.sections[index].pages or 1) end
    return pages
end

function style_names()
    local options={}
    if df.written_content_style then
        for id=0,17 do
            local name=df.written_content_style[id]
            if name then options[#options+1]=name end
        end
    end
    return options
end

local function enum_has(enum,key)
    return enum and type(key)=='string' and type(enum[key])=='number' and enum[key]>=0
end

function check(draft,medium,writing)
    local form=genre(draft.genre)
    if not form then return nil,'Choose a writing form for this subject.' end
    if not draft.base and not subject_matches(form,draft.spec) then
        return nil,'Choose a subject appropriate to the writing form.','subject'
    end
    if not form.free and not source(draft.source) then return nil,'Choose how to describe the source of this work.' end
    if medium~='quire' and (draft.base or draft.chaptered or #draft.sections>1) then
        return nil,'Use a quire for pages and chapters.'
    end
    if #draft.sections<1 then
        return nil,'Check the manuscript sections before writing.','layout'
    end
    if writing and draft.title and not valid_title(draft.title) then
        return nil,'Use a single line of text for the title.', 'title'
    end
    if draft.scholar and not form.academic then return nil,'Choose an academic form for this topic.','subject' end
    if draft.style and (not enum_has(df.written_content_style,draft.style.name) or
            not enum_has(df.writing_style_modifier_type,draft.style.strength) or
            (draft.style.skill~='WRITING' and draft.style.skill~='PROSE')) then
        return nil,'Choose an available writing style.','style'
    end
    local has_content=not form.free and (draft.lesson or draft.spec or draft.event or draft.scholar or
        next(draft.references or {}) or nonempty(draft.title))
    if not form.free then has_content=has_content or nonempty((draft.fields or {}).tone) end
    for _,field in ipairs(form.fields) do
        has_content=has_content or nonempty((draft.fields or {})[field[1]])
    end
    for index=1,section_count(draft) do
        local section=draft.sections[index]
        if section.pages~=1 and section.pages~=4 and section.pages~=12 then
            return nil,'Choose an available page count.',index
        end
        if writing and section.title and not valid_title(section.title) then
            return nil,'Use a single line of text for the title.',index
        end
        if section.nature and not source(section.nature) then
            return nil,'Choose a chapter nature.',index
        end
        has_content=has_content or nonempty(section.body) or not form.free and
            (section.spec or section.event or section.scholar or next(section.references or {}) or
                nonempty(section.title) or next(section.fields or {}))
    end
    if writing and not has_content then
        return nil,form.free and 'Write a journal entry before finishing.'
            or 'Write some text or choose a subject before finishing.',1
    end
    return form
end

function description(content)
    if not content then return {} end
    local lines={}
    local function add(line)
        if nonempty(line) then lines[#lines+1]=line end
    end
    if content.source then add(source(content.source)) end
    local writing_style=content.style
    if writing_style then
        add(('Writing style: %s, %s'):format(writing_style.name,writing_style.strength))
    end
    if content.section_title then add(('Chapter title: %s'):format(content.section_title)) end
    local name=content.native_name
    if name then
        if nonempty(name.native) then add(('Native title: %s'):format(name.native)) end
        if nonempty(name.translated) then add(('Translated title: %s'):format(name.translated)) end
    end
    local fields=genre(content.genre)
    local style=content.fields and content.fields.tone
    for _,field in ipairs(fields and fields.fields or {}) do
        local value=content.fields and content.fields[field[1]]
        if nonempty(value) then
            add(('%s: %s'):format(field[2],value))
        end
        if field[1]=='tone' then style=nil end
    end
    if fields and not fields.free and nonempty(style) then add(('Style: %s'):format(style)) end
    if content.nature then
        local name=source(content.nature)
        if name then add(('Chapter nature: %s'):format(name)) end
    end
    for _,field in ipairs(chapter_fields) do
        local value=content.section_fields and content.section_fields[field[1]]
        if nonempty(value) then add(('%s: %s'):format(field[2],value)) end
    end
    for _,field in ipairs(content.performance_fields or {}) do
        if nonempty(field.value) then add(('%s: %s'):format(field.label,field.value)) end
    end
    for _,line in ipairs(content.arrangement or {}) do add(line) end
    add(content.body)
    return lines
end
