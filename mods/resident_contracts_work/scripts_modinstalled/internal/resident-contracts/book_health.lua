-- Inspect the written-content graph before the native reader touches it, and
-- repair only surplus role entries on a known original. References shared
-- with other physical copies are retained for recovery.
--@ module=true
local ok_written,written=pcall(reqscript,'internal/resident-contracts/written_items')
if not ok_written or not written or not written.medium then
    written={medium=function()end,content_ids=function() return {} end}
end
local key='resident-contracts/book-diagnostics/v1'
local books_key='resident-contracts/books/v1'
local BLOCKING={
    missing_root=true,dangling_content=true,dangling_ref=true,chapter_cycle=true,
    ref_aux_mismatch=true,negative_page_on_pages=true,multi_content_scroll=true,page_order=true,
}
local cache

local function data()
    if not cache then
        cache=dfhack.persistent.getWorldData(key,{entries={},migrated={}})
        cache.entries=cache.entries or {}
        cache.migrated=cache.migrated or {}
    end
    return cache
end

local function save()
    dfhack.persistent.saveWorldData(key,cache)
end

function reset()
    cache=nil
end

local function raw_contents(item)
    local ids={}
    for _,improvement in ipairs(item.improvements or {}) do
        if df.itemimprovement_writingst:is_instance(improvement) or
                df.itemimprovement_pagesst:is_instance(improvement) then
            for _,id in ipairs(improvement.contents) do ids[#ids+1]=id end
        end
    end
    return ids
end

local function chapter_edge(work,index)
    local refs,roles=work.refs,work.ref_aux
    if not refs or not roles or index<0 or index>=#refs or index>=#roles then return end
    local ref=refs[index]
    if ref and df.general_ref_written_contentst:is_instance(ref) and roles[index]==df.writing_role_type.Chapter then
        return ref.written_content_id
    end
end

local function graph(contents)
    local nodes,order={},{}
    for _,id in ipairs(contents) do
        if not nodes[id] then nodes[id]=true;order[#order+1]=id end
    end
    for _,id in ipairs(order) do
        local work=df.written_content.find(id)
        for index=0,#(work and work.refs or {})-1 do
            local child=chapter_edge(work,index)
            if child and not nodes[child] then nodes[child]=true;order[#order+1]=child end
        end
    end
    return order
end

local function cycles(contents)
    local color,cycles={},{}
    local stack={}
    local function push(id)
        color[id]=1
        local work=df.written_content.find(id)
        stack[#stack+1]={id=id,work=work,next=0,count=#(work and work.refs or {})}
    end
    for _,id in ipairs(contents) do
        if not color[id] then push(id) end
        while #stack>0 do
            local top=stack[#stack]
            if top.next==top.count then
                color[top.id]=2
                stack[#stack]=nil
            else
                local index=top.next
                top.next=index+1
                local child=chapter_edge(top.work,index)
                if child and color[child]==1 then
                    cycles[#cycles+1]={from=top.id,to=child}
                elseif child and not color[child] then
                    push(child)
                end
            end
        end
    end
    return cycles
end

local function page_overlap(contents)
    local ranges={}
    for _,id in ipairs(graph(contents)) do
        local work=df.written_content.find(id)
        if work and work.chapter_number>0 and work.page_start<=work.page_end then
            ranges[#ranges+1]={id=id,first=work.page_start,last=work.page_end}
        end
    end
    table.sort(ranges,function(a,b) return a.first<b.first end)
    for i=2,#ranges do
        if ranges[i].first<=ranges[i-1].last then return true end
    end
    return false
end

local function issue(issues,code,id,detail)
    issues[#issues+1]={code=code,work=id,detail=detail}
end

function inspect(item)
    local issues={}
    local kind=written.medium(item)
    if not kind then return issues end
    local contents=raw_contents(item)
    if #contents==0 then return issues end
    if kind=='scroll' and #contents>1 then issue(issues,'multi_content_scroll',contents[1]) end
    local first
    local physical={}
    for _,id in ipairs(contents) do physical[id]=true end
    for _,id in ipairs(graph(contents)) do
        local work=df.written_content.find(id)
        if not work and physical[id] then
            issue(issues,'dangling_content',id)
        elseif work then
            first=first or work
            if #work.refs~=#work.ref_aux then issue(issues,'ref_aux_mismatch',id) end
            if work.page_start>work.page_end then issue(issues,'page_order',id) end
            if kind~='scroll' and work.page_start<1 then issue(issues,'negative_page_on_pages',id) end
            for ref_index=0,#work.refs-1 do
                local child=chapter_edge(work,ref_index)
                if child and not df.written_content.find(child) then
                    issue(issues,'dangling_ref',id,ref_index)
                end
            end
        end
    end
    if not first then issue(issues,'missing_root',contents[1]) end
    if first and kind~='scroll' and first.chapter_number>0 then issue(issues,'root_mismatch',first.id) end
    if page_overlap(contents) then issue(issues,'page_overlap',contents[1]) end
    for _,cycle in ipairs(cycles(contents)) do issue(issues,'chapter_cycle',cycle.from,cycle.to) end
    return issues
end

function blocking(issues)
    for _,entry in ipairs(issues or {}) do
        if BLOCKING[entry.code] then return true end
    end
    return false
end

function safe(item)
    return not blocking(inspect(item))
end

function log(item,source)
    if not item then return end
    local issues=inspect(item)
    if #issues==0 then return end
    local d=data()
    local codes={}
    for _,entry in ipairs(issues) do codes[#codes+1]=entry.code end
    d.entries[#d.entries+1]={item=item.id,source=source or 'read',codes=codes,
        year=df.global.cur_year,tick=df.global.cur_year_tick}
    if #d.entries>50 then table.remove(d.entries,1) end
    save()
end

local function author_name(id)
    local hf=id and id>=0 and df.historical_figure.find(id)
    if hf then return dfhack.df2utf(dfhack.translation.translateName(hf.name,true)) end
end

function has_chapters(item)
    if not item or not written.medium(item) then return false end
    local ids=raw_contents(item)
    local root=ids[1] and df.written_content.find(ids[1])
    for index=0,#(root and root.refs or {})-1 do
        if chapter_edge(root,index) then return true end
    end
    return false
end

function has_editorial_text(item)
    if not item or not written.medium(item) then return false end
    local editions=reqscript('internal/resident-contracts/manuscripts')
    for _,id in ipairs(raw_contents(item)) do
        if editions.edition(df.written_content.find(id)) then return true end
    end
    return false
end

function summary(item,can_view_text)
    if not item then return end
    local kind=written.medium(item)
    if not kind then return end
    local lines={}
    local contents=raw_contents(item)
    local root=contents[1] and df.written_content.find(contents[1])
    local sections=reqscript('internal/resident-contracts/manuscripts')
    local title=sections.work_title(root)
    if not title or title=='' then title='Written work' end
    lines[#lines+1]=title
    local pages={}
    for _,id in ipairs(graph(contents)) do
        local work=df.written_content.find(id)
        if work then
            local author=author_name(work.author)
            local heading=sections.work_title(work)
            local recorded=sections.edition(work)
            local edition=can_view_text and can_view_text(work) and recorded
            local range='Pages not recorded'
            if work.page_start>=0 and work.page_end>=work.page_start then
                range=('Pages %d to %d'):format(work.page_start,work.page_end)
            end
            if heading~='' and (work~=root or heading~=title) then lines[#lines+1]=heading end
            lines[#lines+1]=range
            if author then lines[#lines+1]=('Author: %s'):format(author) end
            lines[#lines+1]=''
            if work~=root or edition then
                local detail={heading,range}
                if author then detail[#detail+1]=('Author: %s'):format(author) end
                local subject=reqscript('internal/resident-contracts/work_subjects').title(work)
                if subject then detail[#detail+1]=('Subject: %s'):format(subject) end
                if edition then
                    detail[#detail+1]=''
                    for _,line in ipairs(sections.description(edition.content)) do detail[#detail+1]=line end
                end
                if work~=root then pages[#pages+1]=table.concat(detail,'\n')
                elseif edition then
                    lines[#lines+1]=''
                    for _,line in ipairs(sections.description(edition.content)) do lines[#lines+1]=line end
                    lines[#lines+1]=''
                end
            end
            if work==root and not recorded and not has_chapters(item) then
                lines[#lines+1]='The game did not record the full text of this work.'
            end
        else
            lines[#lines+1]=('Missing text #%d'):format(id)
        end
    end
    local issues=inspect(item)
    if blocking(issues) then
        lines[#lines+1]=''
        lines[#lines+1]='This copy has a damaged layout. The native reader is disabled for this copy.'
    end
    return {title=title,text=table.concat(lines,'\n'),pages=pages,issues=issues}
end

local function repair_roles(item,mark)
    if not mark or raw_contents(item)[1]~=mark.first then return false end
    local work=df.written_content.find(mark.first)
    if not work or work.author~=mark.author then return false end
    local changed=false
    while #work.ref_aux>#work.refs do
        work.ref_aux:erase(#work.ref_aux-1)
        changed=true
    end
    return changed
end

function migrate(book)
    local d=data()
    local seen={}
    local function consider(item,mark)
        if not item or seen[item.id] or not written.medium(item) then return end
        seen[item.id]=true
        local issues=inspect(item)
        if #issues==0 then return end
        local codes={}
        for _,entry in ipairs(issues) do codes[#codes+1]=entry.code end
        local signature=table.concat(codes,',')
        if d.migrated[tostring(item.id)]==signature then return end
        local before={}
        for _,id in ipairs(raw_contents(item)) do before[#before+1]=id end
        local ok,changed=pcall(repair_roles,item,mark)
        local after=inspect(item)
        d.entries[#d.entries+1]={item=item.id,source='migrate',codes=codes,before=before,
            after=#after,changed=ok and changed or false,year=df.global.cur_year,tick=df.global.cur_year_tick}
        if #d.entries>50 then table.remove(d.entries,1) end
        d.migrated[tostring(item.id)]=signature
        if not ok then dfhack.printerr('Could not repair book '..tostring(item.id)) end
    end
    local ledger=dfhack.persistent.getWorldData(books_key,{})
    for id,mark in pairs(ledger.drafts or {}) do consider(df.item.find(tonumber(id)),mark) end
    for id in pairs(ledger.copies or {}) do consider(df.item.find(tonumber(id))) end
    for id in pairs(book and book.library_donations or {}) do consider(df.item.find(tonumber(id))) end
    save()
end
