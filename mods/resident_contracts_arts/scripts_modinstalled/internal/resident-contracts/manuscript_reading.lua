-- Record reading from the native report and the exact physical copy.
--@ module=true
local books=reqscript('internal/resident-contracts/books')
local state,library_history

function configure_library(history)
    library_history=history
end

-- The research-project enum and reference union use this same field order.
local scholar_fields={'philosophy','philosophy2','math','math2','history','astronomy','naturalist',
    'chemistry','geography','medicine','medicine2','medicine3','engineering','engineering2'}

function ledger(book)
    return book.manuscripts or {readings={},loans={},commissions={},accounts={}}
end

function profile(id)
    local hf=df.historical_figure.find(id)
    return hf and hf.info and hf.info.known_info
end

function has(vector,id)
    for _,known in ipairs(vector or {}) do if known==id then return true end end
    return false
end

function family(kind,id)
    return df[kind..'_form'].find(id)
end

function forms(work)
    local result,seen={},{}
    local function add(kind,id)
        local key=('%s/%d'):format(kind,id)
        local form=not seen[key] and family(kind,id)
        if form then
            seen[key]=true
            result[#result+1]={kind=kind,id=id}
        end
    end
    local kind,id=books.art_form(work)
    if kind then add(kind,id) end
    for _,ref in ipairs(work.refs) do
        if df.general_ref_poetic_formst:is_instance(ref) then add('poetic',ref.poetic_form_id)
        elseif df.general_ref_musical_formst:is_instance(ref) then add('musical',ref.musical_form_id)
        elseif df.general_ref_dance_formst:is_instance(ref) then add('dance',ref.dance_form_id) end
    end
    return result
end

local function reading_xp(adv)
    return dfhack.units.getExperience(adv,df.job_skill.READING,true)
end

function offer(unit,id,readonly)
    for _,copy in ipairs(books.offers(unit,readonly)) do
        if copy.item_id==id then return copy end
    end
end

local function key_for_item(id)
    return ('manuscript/%d'):format(id)
end

function reset() state=nil end

local function scholarship(known)
    local result={}
    local scholar=known and known.knowledge
    if not scholar then return result end
    for i,field in ipairs(scholar_fields) do
        local flags=scholar[field]
        local topics={}
        for name,set in pairs(flags) do if set then topics[name]=true end end
        result[i-1]={mask=flags.whole,topics=topics}
    end
    return result
end

local function study_references(work,before,after)
    local seen,refs={},{}
    for _,ref in ipairs(work.refs) do
        if df.general_ref_knowledge_scholar_flagst:is_instance(ref) then
            local study=ref.knowledge
            local category=study.flag_type
            if scholar_fields[category+1] then
                local bits=study.flag_data['flags_'..category]
                local previous=before and before.scholar[category]
                local current=after[category]
                local mask=bits.whole
                local was=previous and previous.mask or 0
                local now=current and current.mask or 0
                local gained=before and (now & ~was & mask) or 0
                for name,set in pairs(bits) do
                    if type(name)=='string' and name~='whole' and set and not seen[name] then
                        local known=current and current.topics[name] or false
                        local learned=gained~=0 and known and not (previous and previous.topics[name])
                        refs[#refs+1]={topic=name,known=known,learned=learned,
                            category=category,reference_mask=mask,before_mask=before and was or nil,after_mask=now}
                        seen[name]=true
                    end
                end
            end
        end
    end
    table.sort(refs,function(a,b) return a.topic<b.topic end)
    return refs
end

local function before_reading(adv,id,records)
    local known=profile(adv.hist_figure_id)
    local before={item=id,works={},forms={},scholar=scholarship(known),xp=reading_xp(adv)}
    if library_history and #records==1 then before.emotions=library_history.before(adv,records[1]) end
    for _,work_id in ipairs(records) do
        before.works[work_id]=known and has(known.known_written_contents,work_id)
        local work=df.written_content.find(work_id)
        for _,form in ipairs(forms(work)) do
            local key=('%s/%d'):format(form.kind,form.id)
            before.forms[key]=known and has(known['known_'..form.kind..'_forms'],form.id)
        end
    end
    return before
end

local function reading_report(status,first)
    for index=#status.reports-1,0,-1 do
        local report=status.reports[index]
        if report.id<first then break end
        if report.type==df.announcement_type.YOU_ITEM_INTERACTION and report.text:match('^You read ') then
            local text=report.text
            for part=index+1,#status.reports-1 do
                local line=status.reports[part]
                if not line.flags.continuation then break end
                text=text..' '..line.text
            end
            return report.id,text
        end
    end
end

function update(book,adv,site)
    if not book or not adv or adv.hist_figure_id<0 or not dfhack.isMapLoaded() then return false end
    local ui=df.global.game.main_interface.adventure.inventory
    local status=df.global.world.status
    local next_report=status.next_report_id
    if not state or state.actor~=adv.id or state.next_report>next_report then
        state={actor=adv.id,next_report=next_report}
    end
    local contexts=df.adventure_interface_inventory_context_type
    local reading_menu=ui.context==contexts.INTERACT_LIST or ui.context==contexts.ONE_ITEM_FULL_LIST
    local before=state.before
    if ui.open then
        local selected=reading_menu and ui.context_item
        if selected and (not state.open or not before or before.item~=selected.id) then
            local contents=books.physical_contents(selected)
            state.before=#contents>0 and before_reading(adv,selected.id,contents) or nil
        elseif not selected then
            state.before=nil
        end
    end
    state.open=ui.open
    local first=state.next_report
    state.next_report=next_report
    if first==next_report or not reading_menu then return false end
    local report,message=reading_report(status,first)
    if not report then return false end
    -- DF retains the last exact context item when the Read action closes the
    -- inventory. Only inspect the closed context after a new native report.
    local item=ui.context_item
    local contents=item and books.physical_contents(item)
    if not contents or #contents==0 then return false end
    local title=books.title(item)
    if title=='' or not message:find(title,10,true) then return false end
    local copy=offer(adv,item.id,true)
    local known=copy and profile(adv.hist_figure_id)
    if not known then return false end
    local records=ledger(book)
    local key=key_for_item(item.id)
    local reading=records.readings[key]
    local changed=false
    if not before or before.item~=item.id then before=nil end
    local after=scholarship(known)
    for _,id in ipairs(contents) do
        if has(known.known_written_contents,id) and (not reading or not reading.works[tostring(id)]) then
            if not reading then
                reading={item=item.id,title=copy.title,scribe=copy.copied_by,source=copy.source_id,
                    site=site and site.id,year=df.global.cur_year,tick=df.global.cur_year_tick,report=report,works={},history={}}
                if before then reading.xp=math.max(0,reading_xp(adv)-before.xp) end
                records.readings[key]=reading
            end
            local work=df.written_content.find(id)
            local account={author=work.author,known=before and before.works[id],forms={},
                scholarship=study_references(work,before,after)}
            for _,form in ipairs(forms(work)) do
                local form_key=('%s/%d'):format(form.kind,form.id)
                form.known=has(known['known_'..form.kind..'_forms'],form.id)
                form.learned=form.known and before and before.forms[form_key]==false or nil
                account.forms[#account.forms+1]=form
            end
            reading.works[tostring(id)]=account
            changed=true
        end
    end
    local studied
    if library_history and reading and #contents==1 and before then
        studied=study_references(df.written_content.find(contents[1]),before,after)
    end
    if reading and library_history and library_history.remember(reading,adv,site,contents,report,
            book.library_consultation,studied,before and before.emotions) then
        changed=true
    end
    local read_year,read_tick=df.global.cur_year,df.global.cur_year_tick
    local room
    for _,visit in pairs(reading and reading.library_visits or {}) do
        if visit.report==report and visit.year==read_year and visit.tick==read_tick then room=visit.library;break end
    end
    local knowledge=reqscript('internal/resident-contracts/art_knowledge')
    for _,id in ipairs(contents) do
        if has(known.known_written_contents,id) then
            knowledge.read(adv,{item=item.id,work=id,report=report,year=read_year,tick=read_tick,
                site=site and site.id,library=room},{scribe=copy.copied_by})
        end
    end
    if changed then
        reading.history=reading.history or {}
        for _,id in ipairs(copy.event_ids or {}) do reading.history[tostring(id)]=true end
        book.manuscripts=records
    end
    return changed
end
