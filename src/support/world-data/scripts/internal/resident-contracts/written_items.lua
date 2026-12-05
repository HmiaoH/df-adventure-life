-- Physical writing and native content references also support resident deliveries.
--@ module=true
local I=df.item_type

function medium(item)
    local t=item:getType()
    if t==I.BOOK then return 'book' end
    if t~=I.TOOL then return end
    local s=item:getSubtype()
    if s>=0 and s==dfhack.items.findSubtype('TOOL:ITEM_TOOL_SCROLL') then return 'scroll' end
    if s>=0 and s==dfhack.items.findSubtype('TOOL:ITEM_TOOL_QUIRE') then return 'quire' end
end

function content_ids(item)
    local ids,seen={},{}
    if not medium(item) then return ids end
    for _,improvement in ipairs(item.improvements) do
        if df.itemimprovement_writingst:is_instance(improvement) or df.itemimprovement_pagesst:is_instance(improvement) then
            for _,id in ipairs(improvement.contents) do
                if not seen[id] and df.written_content.find(id) then ids[#ids+1]=id;seen[id]=true end
            end
        end
    end
    return ids
end

function has_text(item)
    return #content_ids(item)>0
end

-- Follow chapters of the physical volume. A reference to a source in its
-- bibliography does not put the text of that source on these pages.
function visit_refs(contents,visit)
    local seen={}
    local function inspect(id)
        if seen[id] then return end
        seen[id]=true
        local text=df.written_content.find(id)
        if not text then return end
        for index,ref in ipairs(text.refs) do
            if visit(ref) then return true end
            if df.general_ref_written_contentst:is_instance(ref) and text.ref_aux and index<#text.ref_aux
                    and text.ref_aux[index]==df.writing_role_type.Chapter
                    and inspect(ref.written_content_id) then return true end
        end
    end
    for _,id in ipairs(contents) do if inspect(id) then return true end end
    return false
end

local function philosophy_ref(ref)
    if not df.general_ref_knowledge_scholar_flagst:is_instance(ref) then return false end
    local topic=ref.knowledge
    if topic.flag_type==df.research_project_type.PHILOSOPHY_FLAG then return topic.flag_data.flags_0.whole~=0 end
    if topic.flag_type==df.research_project_type.PHILOSOPHY_FLAG2 then return topic.flag_data.flags_1.whole~=0 end
    return false
end

function contains_philosophy(item)
    return visit_refs(content_ids(item),philosophy_ref)
end

function can_request_philosophy(npc)
    if dfhack.units.getExperience(npc,df.job_skill.READING,true)<=0 then return false end
    for _,work in ipairs(df.global.world.written_contents.all) do
        for _,ref in ipairs(work.refs) do
            if philosophy_ref(ref) then return true end
        end
    end
    return false
end

