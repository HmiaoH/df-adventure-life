--@ module=true
local utils=require('utils')
local trade=reqscript('internal/resident-contracts/trade')
local feedback=reqscript('internal/resident-contracts/feedback')
local hand=reqscript('internal/resident-contracts/hands')
local written_items=reqscript('internal/resident-contracts/written_items')
local workshop_books=reqscript('internal/resident-contracts/workshop_book_recipes')
local I=df.item_type
local W=df.written_content_type
local key='resident-contracts/books/v1'
local state,story_page,writing_clock,native_idle,native_idle_checks
local function data()
    if not state then
        state=dfhack.persistent.getWorldData(key,{known={},copies={},drafts={}})
        state.known=state.known or {}
        state.copies=state.copies or {}
        state.drafts=state.drafts or {}
        state.notebooks=state.notebooks or {}
        state.writing=state.writing or {}
    end
    return state
end

local function save()
    dfhack.persistent.saveWorldData(key,state)
end

function reset()
    if writing_clock then writing_clock.stop() end
    state,story_page=nil,nil
    native_idle,native_idle_checks=nil,nil
end

local function actor_id(a)
    return a and a.hist_figure_id>=0 and a.hist_figure_id or nil
end

local function knowledge(a)
    local id=actor_id(a)
    if not id then return end
    local d=data()
    local s=tostring(id)
    d.known[s]=d.known[s] or {}
    return d.known[s]
end

local function clean(text)
    return text and text:gsub('[%c]',' '):gsub(' +',' '):match('^%s*(.-)%s*$') or ''
end

local function learn_into(known,id,title)
    local event=type(id)=='number' and id>=0 and df.history_event.find(id)
    if not known or not event then return false end
    local code=tostring(id)
    title=clean(title)
    if known[code] and (known[code]~='' or title=='') then return false end
    known[code]=title
    return true
end

-- External callers supply an actual native knowledge edge. A guessed event
-- number is not a player-facing way to unlock historical information.
function learn(a,id,title)
    if learn_into(knowledge(a),id,title) then save(); return true end
    return false
end

function update(a)
    if not actor_id(a) or not dfhack.isMapLoaded() then return end
    local p=df.global.game.main_interface.adventure.perform
    if not p.open or p.un~=a or p.mode~=df.performance_menu_mode_type.STORY_EVENTS then
        story_page=nil
        return
    end
    local first=p.choice[0]
    local page=('%d/%d/%d/%d'):format(a.hist_figure_id,p.relevant_id,#p.choice,first and first.id or -1)
    if page==story_page then return end
    story_page=page
    local known=knowledge(a)
    local changed=false
    for _,choice in ipairs(p.choice) do
        if choice.type==df.performance_menu_choice_type.STORY_EVENT and
                learn_into(known,choice.id,dfhack.df2utf(choice.list_name)) then changed=true end
    end
    if changed then save() end
end

local medium,content_ids,visit_refs=written_items.medium,written_items.content_ids,written_items.visit_refs
has_text=written_items.has_text
contains_philosophy=written_items.contains_philosophy
can_request_philosophy=written_items.can_request_philosophy

function title(item)
    local name=dfhack.items.getBookTitle(item)
    return name~='' and name or dfhack.items.getReadableDescription(item)
end

function physical_contents(item)
    return content_ids(item)
end

-- A revised original gets a new root, while earlier copies keep their own
-- root and chapter references. Bibliographic and previous-edition links do
-- not contribute pages to this volume.
function visit_volume(item,visit,contents)
    local seen={}
    local function inspect(id)
        if seen[id] then return end
        seen[id]=true
        local work=df.written_content.find(id)
        if not work then return visit(nil,id) end
        if visit(work) then return true end
        for index,ref in ipairs(work.refs) do
            if work.ref_aux and index<#work.ref_aux and work.ref_aux[index]==df.writing_role_type.Chapter and
                    df.general_ref_written_contentst:is_instance(ref) and inspect(ref.written_content_id) then
                return true
            end
        end
    end
    for _,id in ipairs(contents or content_ids(item)) do
        if inspect(id) then return true end
    end
    return false
end

function is_personal_journal(item)
    if not item or not medium(item) then return false end
    local model=reqscript('internal/resident-contracts/manuscripts')
    return visit_volume(item,function(work)
        local edition=model.edition(work)
        return edition and edition.content.genre=='free_journal'
    end)
end

function art_form(work)
    if not work or not work.poetic_form or work.poetic_form<0 then return end
    if work.type==W.Poem then return 'poetic',work.poetic_form end
    if work.type==W.MusicalComposition then return 'musical',work.poetic_form end
    if work.type==W.Choreography then return 'dance',work.poetic_form end
end

local function event_ids(contents)
    local found,ids={},{}
    visit_refs(contents,function(ref)
        if df.general_ref_historical_eventst:is_instance(ref) then
            local event=ref.event_id
            if not found[event] and df.history_event.find(event) then ids[#ids+1]=event;found[event]=true end
        end
    end)
    return ids
end

local function usable(a,item,transfer)
    local flags=item.flags
    if flags.removed or flags.garbage_collect or flags.in_job or flags.in_building or flags.hidden or flags.forbid then return false end
    if transfer and (flags.artifact or flags.artifact_mood or #item.specific_refs>0 or item.world_data_id>=0 or
            item:getMagic() or #dfhack.items.getContainedItems(item)>0) then return false end
    if not transfer then return true end
    local owner=dfhack.items.getOwner(item)
    return not owner or owner.id==a.id
end

local function carried(a,id)
    for _,item in ipairs(trade.inventory(a)) do
        if item.id==id then return item end
    end
end

local function same_ids(a,b)
    if #a~=#b then return false end
    for i,id in ipairs(a) do if b[i]~=id then return false end end
    return true
end

function offers(a,include_readonly)
    if not a or not include_readonly and not actor_id(a) then return {} end
    local rows={}
    local copies=data().copies
    for _,item in ipairs(trade.inventory(a)) do
        if medium(item) and usable(a,item,not include_readonly) then
            local contents=content_ids(item)
            if #contents>0 then
                local ids,seen={},{}
                -- Fortress codices can have an explicit volume title. DFHack
                -- reads it first, then follows the native page/writing references.
                local caption=dfhack.df2utf(title(item))
                for _,id in ipairs(contents) do
                    local author=df.written_content.find(id).author
                    if author>=0 and not seen[author] then ids[#ids+1]=author;seen[author]=true end
                end
                local copy=copies[tostring(item.id)]
                local copied_by=copy and same_ids(copy.contents,contents) and copy.scribe or nil
                local author=#ids==1 and ids[1] or nil
                rows[#rows+1]={item_id=item.id,title=caption,content_ids=contents,event_ids=event_ids(contents),
                    transferable=not include_readonly or usable(a,item,true),
                    author_id=author,author_ids=ids,authored=author==a.hist_figure_id and not copied_by,
                    is_copy=copied_by~=nil,copied_by=copied_by,copied_by_actor=copied_by==a.hist_figure_id,
                    source_id=copied_by and copy.source or nil,
                    form=medium(item)}
            end
        end
    end
    return rows
end

local function known_events(a)
    local result={}
    local function add(id,title)
        if not result[id] and df.history_event.find(id) then result[id]=title or '' end
    end
    for id,title in pairs(knowledge(a) or {}) do add(tonumber(id),title) end
    local hf=df.historical_figure.find(a.hist_figure_id)
    local profile=hf and hf.info and hf.info.known_info
    if profile then
        local contents={}
        for _,id in ipairs(profile.known_written_contents) do contents[#contents+1]=id end
        for _,id in ipairs(event_ids(contents)) do add(id) end
    end
    return result
end

local function event_text(event,method)
    local context=df.history_event_context:new()
    local ok,sentence=pcall(utils.call_with_string,event,method,context,true,false)
    context:delete()
    if ok and clean(sentence)~='' then return clean(sentence) end
end

local function title_for(id,title)
    if title and title~='' then return dfhack.utf2df(title) end
    local event=df.history_event.find(id)
    if not event then return end
    local sentence=event_text(event,'getSentence')
    if sentence then return sentence end
    local kind=df.history_event_type[event:getType()]:gsub('_',' '):lower():gsub('^%l',string.upper)
    return ('%s (%d, #%d)'):format(kind,event.year,id)
end

local function default_title(id)
    local ref=df.general_ref_historical_eventst:new()
    ref.event_id=id
    local out=df.new('string')
    local ok=pcall(function() ref:generateTitle(df.written_content_type.Chronicle,out) end)
    local generated=ok and out.value or ''
    out:delete()
    ref:delete()
    if clean(generated)~='' then return generated end
end

function event_title(a,id)
    if type(id)~='number' then return end
    local known=knowledge(a)
    local title=title_for(id,known and known[tostring(id)])
    return title and dfhack.df2utf(title) or nil
end

function history_topics(a)
    local result={}
    for id,title in pairs(known_events(a)) do
        result[#result+1]={id=id,title=dfhack.df2utf(title_for(id,title))}
    end
    table.sort(result,function(l,r) return l.title<r.title or l.title==r.title and l.id<r.id end)
    return result
end

local function working(a)
    if not actor_id(a) or not dfhack.isMapLoaded() or not dfhack.maps.getTileBlock(a.pos) then
        return nil,'Return to the local map first.'
    end
    if hand.cart_busy(a) then return nil,'Let go of the cart first.' end
    if dfhack.units.isDead(a) or a.counters.stunned>0 or a.counters.unconscious>0 or a.counters.webbed>0 then
        return nil,'You cannot work in your current condition.'
    end
    if a.status2.limbs_grasp_count<=0 then return nil,'You need a working hand.' end
    if hand.free_hands and hand.free_hands(a)<1 then return nil,'You need a free hand to write.' end
    local caste=dfhack.units.getCasteRaw and dfhack.units.getCasteRaw(a)
    if caste and not caste.flags.CAN_LEARN then return nil,'You cannot read or write in your current form.' end
    if a.job.current_job then return nil,'You are already doing another job.' end
    return true
end

local function blank(a,item)
    local kind=medium(item)
    return (kind=='quire' or kind=='scroll') and usable(a,item,true) and item:getStackSize()==1 and not item:hasWriting()
end

local function manuscript_pending(a,item)
    return reqscript('internal/resident-contracts/manuscripts').draft(a.hist_figure_id,item.id)~=nil
end

local function original_artifact(a,item)
    if not item.flags.artifact then return end
    local ref=dfhack.items.getGeneralRef(item,df.general_ref_type.IS_ARTIFACT)
    local artifact=ref and df.artifact_record.find(ref.artifact_id)
    if artifact and artifact.item==item and (artifact.owner_hf<0 or artifact.owner_hf==a.hist_figure_id) then
        return artifact.id
    end
end

local function may_continue(a,item,mark)
    if not item.flags.artifact then return usable(a,item,true) end
    local flags=item.flags
    if not dfhack.isMapLoaded() or not usable(a,item,false) or flags.artifact_mood or flags.trader
            or #item.specific_refs>0 or item.world_data_id>=0 or item:getMagic()
            or #dfhack.items.getContainedItems(item)>0 then return false end
    local owner=dfhack.items.getOwner(item)
    if owner and owner.id~=a.id then return false end
    local artifact=original_artifact(a,item)
    local work=df.written_content.find(mark.first)
    -- Prior versions did not store the artifact ID. The already recorded
    -- author, exact physical root and native record must all agree.
    return artifact~=nil and (not mark.artifact or artifact==mark.artifact)
        and work and work.author==a.hist_figure_id
end

local function draft(a,item)
    local mark=item and data().drafts[tostring(item.id)]
    if not mark or mark.author~=a.hist_figure_id or medium(item)~='quire' or not may_continue(a,item,mark) then return end
    for _,improvement in ipairs(item.improvements) do
        if df.itemimprovement_writingst:is_instance(improvement) and #improvement.contents>0
                and improvement.contents[0]==mark.first then
            return improvement,mark
        end
    end
end

local function write_improvement(a,item,contents)
    local improvement=df.itemimprovement_writingst:new()
    local ok,why=pcall(function()
        improvement.mat_type,improvement.mat_index=item:getActualMaterial(),item:getActualMaterialIndex()
        improvement.maker=a.hist_figure_id
        improvement.masterpiece_event=-1
        improvement.skill_rating=math.min(df.skill_rating.Legendary,dfhack.units.getNominalSkill(a,df.job_skill.WRITING))
        for _,id in ipairs(contents) do improvement.contents:insert('#',id) end
        item.improvements:insert('#',improvement)
    end)
    if not ok then improvement:delete();error(why) end
end

local function remember(a,id)
    local hf=df.historical_figure.find(a.hist_figure_id)
    if hf and hf.info then
        if not hf.info.known_info then hf.info.known_info=df.knowledge_profilest:new() end
        utils.insert_sorted(hf.info.known_info.known_written_contents,id)
    end
end

local function next_content_id()
    local all=df.global.world.written_contents.all
    local last=#all>0 and all[#all-1] or nil
    return math.max(df.global.written_content_next_id,last and last.id+1 or 1)
end

local function prepare_text(a,id,title,kind,first,last,chapter)
    local text=df.written_content:new()
    text.id,text.title,text.type=id,title,kind
    text.page_start,text.page_end,text.poetic_form=first,last,-1
    text.chapter_number,text.section_number=chapter or -1,-1
    text.author=a.hist_figure_id
    text.author_roll=dfhack.units.getEffectiveSkill(a,df.job_skill.WRITING)*5
    return text
end

local function link_chapter(volume,id)
    volume.refs:insert('#',{new=df.general_ref_written_contentst,written_content_id=id})
    volume.ref_aux:insert('#',df.writing_role_type.Chapter)
end

local function store_texts(a,item,manuscript,texts,attach,volume,retain_first)
    local all=df.global.world.written_contents.all
    local first=#all
    local previous=manuscript and #manuscript.contents
    local refs=volume and #volume.refs
    local aux=volume and #volume.ref_aux
    local last=texts[#texts]
    local revised=manuscript and volume and texts[1]==volume
    local old_root
    if revised then
        if previous<1 then return nil,'The book has no pages to revise.' end
        old_root=manuscript.contents[0]
    end
    local old_page_end=volume and volume.page_end
    local old_next=df.global.written_content_next_id
    local done,err=pcall(function()
        attach()
        for _,text in ipairs(texts) do all:insert('#',text) end
        if volume then
            for _,text in ipairs(texts) do if text~=volume then link_chapter(volume,text.id) end end
        end
        if manuscript then
            if revised then
                manuscript.contents[0]=volume.id
                if retain_first then manuscript.contents:insert(1,old_root) end
            end
            for i=revised and 2 or 1,#texts do manuscript.contents:insert('#',texts[i].id) end
        else
            local ids={}
            for _,text in ipairs(texts) do ids[#ids+1]=text.id end
            write_improvement(a,item,ids)
        end
        if volume then volume.page_end=last.page_end end
        df.global.written_content_next_id=last.id+1
    end)
    if not done then
        if volume then
            while #volume.ref_aux>aux do volume.ref_aux:erase(#volume.ref_aux-1) end
            while #volume.refs>refs do
                local i=#volume.refs-1
                local ref=volume.refs[i]
                volume.refs:erase(i)
                ref:delete()
            end
            if old_page_end~=nil then volume.page_end=old_page_end end
        end
        if manuscript then
            if retain_first and #manuscript.contents>previous and manuscript.contents[1]==old_root then
                manuscript.contents:erase(1)
            end
            while #manuscript.contents>previous do manuscript.contents:erase(#manuscript.contents-1) end
            if revised and old_root~=nil then manuscript.contents[0]=old_root end
        end
        while #all>first do all:erase(#all-1) end
        for _,text in ipairs(texts) do
            for _,ref in ipairs(text.refs) do ref:delete() end
            text:delete()
        end
        df.global.written_content_next_id=old_next
        if err then dfhack.printerr(err) end
        return nil,'Could not write on the selected item.'
    end
    for _,text in ipairs(texts) do
        local ok=pcall(remember,a,text.id)
        if not ok then dfhack.printerr('Could not remember written content '..tostring(text.id)) end
        local authored,reason=pcall(function()
            reqscript('internal/resident-contracts/art_knowledge').authored(a,text,item)
        end)
        if not authored then dfhack.printerr(reason) end
    end
    return true
end

local function record(a,item,event_id,title,manuscript,subject,kind,pages)
    local page=medium(item)=='scroll' and -1 or 1
    if manuscript then
        for _,id in ipairs(manuscript.contents) do
            local prior=df.written_content.find(id)
            if prior then page=math.max(page,prior.page_end+1) end
        end
    end
    local last=page<0 and page or page+(pages or 1)-1
    local text=prepare_text(a,next_content_id(),title,kind or W.Chronicle,page,last)
    local done,reason=store_texts(a,item,manuscript,{text},function()
        if subject then
            assert(reqscript('internal/resident-contracts/work_subjects').attach(text,subject))
        else
            text.refs:insert('#',{new=df.general_ref_historical_eventst,event_id=event_id})
            text.ref_aux:insert('#',df.writing_role_type.Subject)
        end
    end)
    return done and text or nil,reason
end

local page_lengths={[1]=true,[4]=true,[12]=true}

local function writing_forms(spec)
    local kinds={{name='Essay',id=W.Essay},{name='Short story',id=W.ShortStory}}
    local A=df.job_art_specifier_type
    if spec.type==A.HistoricalFigure then table.insert(kinds,1,{name='Biography',id=W.Biography}) end
    if spec.type==A.Site then
        table.insert(kinds,1,{name='Chronicle',id=W.Chronicle})
        table.insert(kinds,2,{name='Site guide',id=W.Guide})
    end
    if spec.type==A.Entity then table.insert(kinds,1,{name='Cultural history',id=W.CulturalHistory}) end
    return kinds
end

local function accepts_form(spec,kind)
    for _,form in ipairs(writing_forms(spec)) do if form.id==kind then return true end end
    return false
end

local function mark_draft(a,item,text,volume)
    if medium(item)~='quire' then return end
    data().drafts[tostring(item.id)]={author=a.hist_figure_id,first=text.id,volume=volume or nil,
        artifact=original_artifact(a,item)}
    save()
end

local function new_volume(a,item,spec,title,kind,pages)
    local id=next_content_id()
    local volume=prepare_text(a,id,title,kind,1,pages)
    local chapter=prepare_text(a,id+1,('Chapter %d - %s'):format(1,title),kind,1,pages,1)
    local subjects=reqscript('internal/resident-contracts/work_subjects')
    local ok,reason=store_texts(a,item,nil,{volume,chapter},function()
        assert(subjects.attach(volume,spec) and subjects.attach(chapter,spec))
    end,volume)
    if not ok then return nil,reason end
    subjects.remember(volume,spec)
    subjects.remember(chapter,spec)
    mark_draft(a,item,volume,true)
    return true,'You wrote the first chapter of your book.'
end

function write_subject(a,item_id,spec,layout)
    local ok,why=working(a)
    if not ok then return nil,why end
    local item=carried(a,item_id)
    if not item or not blank(a,item) then return nil,'Bring a blank quire or scroll.' end
    layout=layout or {}
    local quire=medium(item)=='quire'
    if not spec or layout.kind and not accepts_form(spec,layout.kind) then return nil,'Choose a writing form for this subject.' end
    if (layout.volume or layout.pages) and not quire then return nil,'Use a quire for pages and chapters.' end
    local pages=layout.pages or 1
    if not page_lengths[pages] then return nil,'Choose an available page count.' end
    local subjects=reqscript('internal/resident-contracts/work_subjects')
    local title,kind=subjects.book_title(spec,layout.kind)
    if not title then return nil,'Choose a subject with a name or an image.' end
    if layout.volume then return new_volume(a,item,spec,title,kind,pages) end
    local text,reason=record(a,item,nil,title,nil,spec,kind,pages)
    if not text then return nil,reason end
    subjects.remember(text,spec)
    mark_draft(a,item,text)
    return true,'You finished writing the work.'
end

function append_chapter(a,item_id,spec,pages)
    local ok,why=working(a)
    if not ok then return nil,why end
    local item=carried(a,item_id)
    local manuscript,mark=draft(a,item)
    local volume=mark and mark.volume and df.written_content.find(mark.first)
    if not volume or volume.author~=a.hist_figure_id then return nil,'Bring your original chaptered quire.' end
    if not page_lengths[pages] then return nil,'Choose an available page count.' end
    local subjects=reqscript('internal/resident-contracts/work_subjects')
    local title
    local event=spec and spec.event
    if event then
        if not known_events(a)[event] then return nil,'You have not learned that historical event.' end
        for _,existing in ipairs(event_ids(content_ids(item))) do
            if event==existing then return nil,'This event is already in the quire.' end
        end
        title=default_title(event) or title_for(event)
    elseif spec then
        title=subjects.book_title(spec,volume.type)
    end
    if not title then return nil,'Choose a subject with a name or an image.' end
    local num,first=#manuscript.contents,volume.page_end+1
    local id=next_content_id()
    local revision,subject
    if mark.copied then
        subject=subjects.specification(volume)
        if not subject then return nil,'The subject of this volume could not be restored.' end
        revision=prepare_text(a,id,volume.title,volume.type,1,volume.page_end)
        revision.author_roll=volume.author_roll
        id=id+1
    end
    local chapter=prepare_text(a,id,('Chapter %d - %s'):format(num,title),
        volume.type,first,first+pages-1,num)
    local texts=revision and {revision,chapter} or {chapter}
    local done,reason=store_texts(a,item,manuscript,texts,function()
        if revision then
            assert(subjects.attach(revision,subject))
            for i=1,#manuscript.contents-1 do link_chapter(revision,manuscript.contents[i]) end
        end
        if event then
            chapter.refs:insert('#',{new=df.general_ref_historical_eventst,event_id=event})
            chapter.ref_aux:insert('#',df.writing_role_type.Subject)
        else
            assert(subjects.attach(chapter,spec))
        end
    end,revision or volume)
    if not done then return nil,reason end
    if revision then
        subjects.remember(revision,subject)
        mark_draft(a,item,revision,true)
    end
    if not event then subjects.remember(chapter,spec) end
    return true,'You added a chapter to your quire.'
end

function write(a,item_id,event_id,utf8_title)
    local ok,reason=working(a)
    if not ok then return nil,reason end
    local item=carried(a,item_id)
    if not item or not blank(a,item) then return nil,'Bring a blank quire or scroll.' end
    if not known_events(a)[event_id] then return nil,'You have not learned that historical event.' end
    local title
    if utf8_title~=nil then
        utf8_title=clean(utf8_title)
        if utf8_title=='' then return nil,'Choose a title for the account.' end
        title=dfhack.utf2df(utf8_title)
        if dfhack.df2utf(title)~=utf8_title then
            return nil,'Use characters supported by the game for the title.'
        end
    end
    title=title or default_title(event_id)
    if not title then return nil,'The game did not generate a title. You can enter a custom title.' end
    local text,why=record(a,item,event_id,title)
    if not text then return nil,why end
    mark_draft(a,item,text)
    return true,'You wrote an account of the historical event.'
end

function append(a,item_id,event_id)
    local ok,reason=working(a)
    if not ok then return nil,reason end
    local item=carried(a,item_id)
    local manuscript,mark=draft(a,item)
    if not manuscript then return nil,'Bring your original unbound quire.' end
    if mark.volume then return append_chapter(a,item_id,{event=event_id},1) end
    if not known_events(a)[event_id] then return nil,'You have not learned that historical event.' end
    for _,id in ipairs(event_ids(content_ids(item))) do
        if id==event_id then return nil,'This event is already in the quire.' end
    end
    local title=default_title(event_id)
    if not title then return nil,'The game did not generate a title for this account.' end
    local text,why=record(a,item,event_id,title,manuscript)
    if not text then return nil,why end
    return true,'You added another account to your quire.'
end

function copy(a,item_id,source_id)
    local ok,reason=working(a)
    if not ok then return nil,reason end
    local item,source=carried(a,item_id),carried(a,source_id)
    if not item or not blank(a,item) then return nil,'Bring a blank quire or scroll.' end
    if manuscript_pending(a,item) then return nil,'Discard the existing draft before copying onto this item.' end
    local contents=source and usable(a,source,false) and content_ids(source)
    if not contents or #contents==0 then return nil,'Bring the original written work.' end
    local kind=medium(item)
    if kind=='scroll' and #contents>1 then return nil,'Use a quire for a work with chapters.' end
    if kind=='quire' then
        for _,id in ipairs(contents) do
            local work=df.written_content.find(id)
            if work and work.page_start and work.page_start<1 then return nil,'Copy this work onto a scroll.' end
        end
    end
    local done=pcall(write_improvement,a,item,contents)
    if not done then return nil,'Could not write on the selected item.' end
    local _,original=draft(a,source)
    if original and original.volume then original.copied=true end
    data().copies[tostring(item.id)]={scribe=a.hist_figure_id,source=source.id,contents=contents}
    save()
    reqscript('internal/resident-contracts/art_knowledge').copied(a,item,contents,source.id)
    return true,'You copied the work and kept its original author.'
end

local function known_performances(a)
    local hf=df.historical_figure.find(a.hist_figure_id)
    local profile=hf and hf.info and hf.info.known_info
    local works={}
    for _,id in ipairs(profile and profile.known_written_contents or {}) do
        local work=df.written_content.find(id)
        if art_form(work) then works[#works+1]=work end
    end
    return works
end

local function record_inscription(a,item,work_id)
    local work=df.written_content.find(work_id)
    if not art_form(work) or medium(item)~='scroll' or not same_ids(content_ids(item),{work_id}) then return end
    if work.author~=a.hist_figure_id then
        data().copies[tostring(item.id)]={scribe=a.hist_figure_id,contents={work_id}}
        save()
    end
    reqscript('internal/resident-contracts/art_knowledge').copied(a,item,{work_id})
    return true
end

function inscribe(a,item_id,work_id)
    local ok,reason=working(a)
    if not ok then return nil,reason end
    local item=carried(a,item_id)
    if not item or not blank(a,item) then return nil,'Bring a blank quire or scroll.' end
    if medium(item)~='scroll' then return nil,'Write performances onto a scroll.' end
    local work
    for _,known in ipairs(known_performances(a)) do if known.id==work_id then work=known;break end end
    if not work then return nil,'Choose a performance you know.' end
    if not pcall(write_improvement,a,item,{work_id}) then return nil,'Could not write on the selected item.' end
    record_inscription(a,item,work_id)
    return true,'You wrote down the performance and kept its original author.'
end

local function lesson_notes(book,a)
    local eligible={}
    for _,lesson in ipairs(book and book.craft_lessons or {}) do
        local proof=lesson.practice
        if lesson.state=='reviewed' and lesson.owner==a.hist_figure_id and type(lesson.skill)=='number'
                and lesson.skill>=0 and proof and proof.worker==lesson.owner
                and (proof.engraving and proof.engraving.artist==lesson.owner or proof.items and #proof.items>0)
                and df.historical_figure.find(lesson.teacher) then
            eligible[#eligible+1]=lesson
        end
    end
    return eligible
end

local function note_proof(proof)
    if not proof then return end
    local items={}
    for _,id in ipairs(proof.items or {}) do items[#items+1]=id end
    return {worker=proof.worker,job=proof.native,time=proof.time,preexisting=proof.preexisting,
        items=items,location=proof.location,engraving=proof.engraving}
end

function notebook(work)
    if not work or work.type~=W.Manual then return end
    local entry=data().notebooks[tostring(work.id)]
    if entry and entry.author==work.author and entry.native_title==work.title then return entry end
end

local function archive_manuscript(item,root,prepared)
    if not prepared or prepared.editor~='player_manuscript_editor' then return end
    local ok,err=pcall(function()
        reqscript('internal/resident-contracts/book_archive').record(item,root)
    end)
    if not ok then dfhack.printerr(err) end
end

function write_notebook(a,book,item_id,lesson_id,pages,prepared)
    local ok,reason=working(a)
    if not ok then return nil,reason end
    local item=carried(a,item_id)
    if not item or not blank(a,item) then return nil,'Bring a blank quire or scroll.' end
    local lesson
    for _,known in ipairs(lesson_notes(book,a)) do if known.id==lesson_id then lesson=known;break end end
    if not lesson then return nil,'Choose a craft lesson reviewed by your teacher.' end
    if pages and medium(item)~='quire' then return nil,'Use a quire for pages and chapters.' end
    if pages and not page_lengths[pages] then return nil,'Choose an available page count.' end
    local attrs=df.job_skill.attrs[lesson.skill]
    local skill=attrs and attrs.caption or df.job_skill[lesson.skill]
    local name=dfhack.utf2df(('Workshop notes: %s'):format(lesson.label or skill))
    if prepared and prepared.title then
        local model=reqscript('internal/resident-contracts/manuscripts')
        if not model.valid_title(prepared.title) then return nil,'Use a single line of text for the title.' end
        name=model.native_string(prepared.title) or name
    end
    local first=medium(item)=='scroll' and -1 or 1
    local text=prepare_text(a,next_content_id(),name,W.Manual,first,first<0 and first or pages or 1)
    local demonstration=lesson.demonstration and lesson.demonstration.worker==lesson.teacher and note_proof(lesson.demonstration)
    local practice=note_proof(lesson.practice)
    local done,why=store_texts(a,item,nil,{text},function()
        local function ref(class,fields)
            fields.new=class
            text.refs:insert('#',fields)
            text.ref_aux:insert('#',df.writing_role_type.Subject)
        end
        ref(df.general_ref_historical_figurest,{hist_figure_id=lesson.teacher})
        if lesson.site and df.world_site.find(lesson.site) then ref(df.general_ref_sitest,{site_id=lesson.site}) end
        local products={}
        for _,proof in ipairs{practice,demonstration or false} do
            for _,id in ipairs(proof and proof.items or {}) do
                local product=df.item.find(id)
                if product and product:getMaker()==proof.worker then
                    local kind,subtype=product:getType(),product:getSubtype()
                    local key=('%d/%d'):format(kind,subtype)
                    if not products[key] then
                        ref(df.general_ref_item_type,{type=kind,subtype=subtype,mat_type=-1,mat_index=-1})
                        products[key]=true
                    end
                end
            end
        end
        -- Native figures and events from the selected engraving are durable
        -- written references. Store the actual image ID/position separately.
        local engraving=practice.engraving or demonstration and demonstration.engraving
        if engraving then
            local subjects=reqscript('internal/resident-contracts/work_subjects')
            assert(subjects.attach(text,{type=df.job_art_specifier_type.ArtImage,id=engraving.id,subid=engraving.subid}))
        end
    end)
    if not done then return nil,why end
    data().notebooks[tostring(text.id)]={author=text.author,native_title=text.title,lesson=lesson.id,
        teacher=lesson.teacher,teacher_name=lesson.teacher_name,site=lesson.site,skill=lesson.skill,skill_name=skill,
        label=lesson.label,reviewed=lesson.reviewed_time,demonstration=demonstration or nil,practice=practice}
    save()
    if prepared then
        local model=reqscript('internal/resident-contracts/manuscripts')
        local section=prepared.sections[1]
        model.publish{{work=text,content={title=prepared.title,genre='manual',layout='single',
            fields=prepared.fields,source='fact',body=section.body,
            nature=section.nature,section_fields=section.fields,editor=prepared.editor,
            origin=section.body_authored and prepared.editor or nil}}}
        model.save_draft(a.hist_figure_id,item_id,nil)
        archive_manuscript(item,text,prepared)
    end
    return true,'You wrote a notebook about your completed craft lesson.'
end

raw_filter=workshop_books.raw_filter
workshop_recipe=workshop_books.workshop_recipe
products_for=workshop_books.products_for
matches_product=workshop_books.matches_product
artifact_input=workshop_books.artifact_input

function record_binding(job,item)
    if item:getType()~=I.BOOK then return end
    local saved=data()
    local contents=content_ids(item)
    local changed=false
    for _,input in ipairs(job.inputs or {}) do
        local id=tostring(input.id)
        local mark=saved.copies[id]
        if mark and same_ids(mark.contents,contents) then
            saved.copies[tostring(item.id)]=mark
            saved.copies[id]=nil
            changed=true
        end
        local original=saved.drafts[id]
        if original and original.first==contents[1] then
            saved.drafts[id]=nil
            changed=true
        end
    end
    if changed then save() end
end

function binding_completed(job,item)
    workshop_books.finish_binding(item)
    record_binding(job,item)
end

local function editions()
    return reqscript('internal/resident-contracts/manuscripts')
end

local function safe_source(item)
    local health=reqscript('internal/resident-contracts/book_health')
    return not health.safe or health.safe(item)
end

function inventory_medium(a,id)
    if not actor_id(a) then return end
    local item=carried(a,id)
    if not item then return end
    local kind=medium(item)
    if not kind or not usable(a,item,false) then return end
    local contents=content_ids(item)
    local _,mark=draft(a,item)
    return item,kind,contents,mark
end

function writable(a,id)
    local item,kind,_,mark=inventory_medium(a,id)
    if item and (blank(a,item) or mark and safe_source(item)) then return item,kind,mark end
end

function native_writing_medium(a,id)
    local item,kind=inventory_medium(a,id)
    if not item or not blank(a,item) or manuscript_pending(a,item) then
        return nil,'Bring a blank quire or scroll.'
    end
    local ok,message=working(a)
    if not ok then return nil,message end
    return item,kind
end

local function compatible(source,kind,contents,strict_layout)
    if #contents==0 or not safe_source(source) then return false end
    local health=reqscript('internal/resident-contracts/book_health')
    local chaptered=#contents>1 or health.has_chapters and health.has_chapters(source)
    if (kind=='scroll' and chaptered) or (strict_layout and not chaptered and kind~='scroll') then return false end
    for _,id in ipairs(contents) do
        local work=df.written_content.find(id)
        if not work or (kind=='quire' and work.page_start and work.page_start<1) then return false end
    end
    return true
end

function copy_materials(a,id,as_source,strict_layout)
    local options={}
    local chosen,kind,contents=inventory_medium(a,id)
    if not chosen or (not as_source and (not blank(a,chosen) or manuscript_pending(a,chosen))) then return options end
    for _,item in ipairs(trade.inventory(a)) do
        local other=medium(item)
        if other and item~=chosen and usable(a,item,false) then
            local allowed=as_source and blank(a,item) and not manuscript_pending(a,item)
                and compatible(chosen,other,contents,strict_layout)
                or not as_source and compatible(item,kind,content_ids(item),strict_layout)
            if allowed then options[#options+1]={id=item.id,label=title(item)} end
        end
    end
    return options
end

function copy_summary(a,source_id,medium_id,strict_layout)
    local source,_,contents=inventory_medium(a,source_id)
    local item,kind=inventory_medium(a,medium_id)
    if not item or not blank(a,item) or manuscript_pending(a,item) then
        return nil,'Bring a blank quire or scroll.'
    end
    if not source or source==item or not compatible(source,kind,contents,strict_layout) then
        return nil,'Bring the original written work.'
    end
    local root=df.written_content.find(contents[1])
    local caption=editions().work_title(root)
    if not caption or caption=='' then caption=dfhack.df2utf(title(source)) end
    local authors,seen,pages={}, {},1
    visit_volume(source,function(work)
        if not work then return end
        pages=math.max(pages,work.page_end or 0)
        if seen[work.author] then return end
        seen[work.author]=true
        local hf=work.author>=0 and df.historical_figure.find(work.author)
        local name=hf and hf.name and dfhack.translation.translateName(hf.name,true)
        if name and name~='' then authors[#authors+1]=name end
    end,contents)
    return {
        title=editions().display_string(caption),authors=table.concat(authors,', '),kind=kind,
        medium=dfhack.items.getReadableDescription(item),pages=pages,duration=6+2*pages,
    }
end

function inscription_options(a)
    return known_performances(a)
end

function notebook_options(a)
    return lesson_notes(reqscript('resident-contracts').get_book(a),a)
end

local function subject_title(a,subject,kind)
    if subject.event and known_events(a)[subject.event] then
        return default_title(subject.event) or title_for(subject.event)
    end
    if subject.spec then
        return reqscript('internal/resident-contracts/work_subjects').book_title(subject.spec,kind)
    end
end

local function add_subject(work,subject,source)
    local subjects=reqscript('internal/resident-contracts/work_subjects')
    local function add(entry)
        local role=df.writing_role_type[entry.role or 'Subject']
        if entry.event and source~='fiction' then
            local known=false
            for index,ref in ipairs(work.refs) do
                if df.general_ref_historical_eventst:is_instance(ref) and ref.event_id==entry.event
                        and work.ref_aux[index]==role then known=true;break end
            end
            if not known then
                work.refs:insert('#',{new=df.general_ref_historical_eventst,event_id=entry.event})
                work.ref_aux:insert('#',role)
            end
        end
        if entry.spec and (source~='fiction' or entry.role) then assert(subjects.attach(work,entry.spec,role)) end
        if entry.scholar then assert(subjects.add_scholar(work,entry.scholar,role)) end
        if entry.value then
            work.refs:insert('#',{new=df.general_ref_value_levelst,value=df.value_type[entry.value],level=entry.level or 50})
            work.ref_aux:insert('#',role)
        end
    end
    add(subject)
    for _,entry in ipairs(subject.references or {}) do add(entry) end
end

function record_native_original(a,item,first,kind,selected,origin)
    if not item or df.item.find(item.id)~=item or item.flags.removed or item.flags.garbage_collect
            or data().copies[tostring(item.id)] then return end
    local carrier=medium(item)
    if carrier~='quire' and carrier~='scroll' then return end
    local pos=item.pos
    local here=pos and pos.x==a.pos.x and pos.y==a.pos.y and pos.z==a.pos.z
    local map=df.global.world.map
    local at_origin=origin and pos and map and map.region_x==origin.region_x and map.region_y==origin.region_y
        and map.region_z==origin.region_z and pos.x==origin.x and pos.y==origin.y and pos.z==origin.z
    if carried(a,item.id)~=item and (not item.flags.on_ground or not (here or at_origin)) then return end
    local contents=content_ids(item)
    local work=#contents==1 and df.written_content.find(contents[1])
    if not work or work.id<first or work.type~=kind or work.author~=a.hist_figure_id then return end
    if selected and #work.refs==#work.ref_aux then
        local subjects=reqscript('internal/resident-contracts/work_subjects')
        local entitled=not selected.event or known_events(a)[selected.event]
        entitled=entitled and (not selected.scholar or subjects.knows_topic(a,selected.scholar))
        if entitled then
            local refs=#work.refs
            local ok,err=pcall(function()
                add_subject(work,selected)
                if selected.spec then subjects.remember(work,selected.spec) end
            end)
            if not ok then
                while #work.refs>refs do
                    local index=#work.refs-1
                    local ref=work.refs[index]
                    work.refs:erase(index)
                    ref:delete()
                end
                work.ref_aux:resize(refs)
                dfhack.printerr(err)
                feedback.show('The work is complete, but the subject could not be recorded.')
            end
        end
    end
    -- Only actual native writing on the selected item reaches this path.
    -- Known works copied through Perform do not acquire an original mark.
    mark_draft(a,item,work)
    reqscript('internal/resident-contracts/art_knowledge').authored(a,work,item,nil,'native')
    return work
end

function native_write_snapshot(a,item,kind,selected,work)
    local map=df.global.world.map
    return {
        unit=a.id,owner=a.hist_figure_id,item=item.id,medium=medium(item),kind=kind,
        mat_type=item:getActualMaterial(),mat_index=item:getActualMaterialIndex(),
        first=next_content_id(),selected=selected,work=work,
        origin={x=a.pos.x,y=a.pos.y,z=a.pos.z,region_x=map and map.region_x,region_y=map and map.region_y,
            region_z=map and map.region_z},
    }
end

local function native_write_bound(pending,adv)
    if adv.local_write_target_itid~=pending.item then return false end
    if pending.work then return adv.local_write_wcid==pending.work end
    return adv.local_write_writing_form==pending.kind and adv.local_write_wcid==-1
end

local function native_action_ongoing(adv)
    return adv.offload_timer>0 or adv.long_action_duration>0 or adv.wait_timer>0
        or adv.menu~=df.ui_advmode_menu.Default
        or adv.player_control_state~=df.adventure_game_loop_type.TAKING_INPUT
end

local function native_written_item(pending)
    local item=df.item.find(pending.item)
    if item and not item.flags.removed and not item.flags.garbage_collect
            and medium(item)==pending.medium and item:getActualMaterial()==pending.mat_type
            and item:getActualMaterialIndex()==pending.mat_index then return item end
end

function native_write_started(pending)
    local adv=df.global.adventure
    if not pending or not native_write_bound(pending,adv) then return false end
    if native_action_ongoing(adv) then return true end
    local item=dfhack.isMapLoaded() and native_written_item(pending)
    return item and item:hasWriting() or false
end

function update_native_write(book,a)
    local pending=book.native_book_write
    if not pending or not a or not dfhack.isMapLoaded() or pending.owner~=a.hist_figure_id then return end
    if pending.unit~=a.id then book.native_book_write=nil;return true end
    local item=native_written_item(pending)
    local completed
    if item then
        if pending.work then
            completed=record_inscription(a,item,pending.work)
        else
            completed=record_native_original(a,item,pending.first,pending.kind,pending.selected,pending.origin)
        end
    end
    if completed then
        book.native_book_write=nil
        native_idle,native_idle_checks=nil,nil
        return true
    end
    local adv=df.global.adventure
    if native_action_ongoing(adv) then
        native_idle,native_idle_checks=nil,nil
        return
    end
    -- Loading the local map can precede native placement of the finished
    -- medium. Recheck the actual item through several quiet update cycles.
    native_idle_checks=native_idle==pending and native_idle_checks+1 or 1
    native_idle=pending
    if native_idle_checks>=12 then
        book.native_book_write=nil
        native_idle,native_idle_checks=nil,nil
        return true
    end
end

function manuscript_title(a,manuscript,prior)
    if manuscript.title then return manuscript.title end
    if prior then
        local title=editions().work_title(prior)
        if title and title~='' then return title end
    end
    local genre=editions().genre(manuscript.genre)
    local title=genre and subject_title(a,manuscript,W[genre.native])
    return title and dfhack.df2utf(title) or genre and genre.free and 'Travel journal' or 'Untitled'
end

function chapter_title(a,manuscript,section,index,kind)
    if section.title then return section.title,true end
    local name=subject_title(a,section,kind)
    if name then return dfhack.df2utf(name),true end
    return ('Chapter %d'):format(index)
end

function previous_chapters(a,id)
    local item,kind,mark=writable(a,id)
    local chapters={}
    if not item or kind~='quire' or not mark then return chapters end
    local improvement=draft(a,item)
    for index=mark.volume and 1 or 0,#improvement.contents-1 do
        local work=df.written_content.find(improvement.contents[index])
        if work then chapters[#chapters+1]=work end
    end
    return chapters
end

local function manuscript_requirements(a,id,prepared)
    local item,kind,mark=writable(a,id)
    if not item or (mark and mark.first or nil)~=prepared.base then
        return nil,'The selected writing medium has changed.'
    end
    local form,reason,field=editions().check(prepared,kind,true)
    if not form then return nil,reason,field end
    if prepared.lesson then
        for _,lesson in ipairs(notebook_options(a)) do
            if lesson.id==prepared.lesson then
                local ok,why=working(a)
                if not ok then return nil,why end
                return item,kind,mark,form
            end
        end
        return nil,'Choose a craft lesson reviewed by your teacher.','genre'
    end
    local known=known_events(a)
    local subjects=reqscript('internal/resident-contracts/work_subjects')
    local function check_reference(entry)
        if entry.role and (not df.writing_role_type[entry.role] or df.writing_role_type[entry.role]<0) then
            return 'Choose an available reference role.'
        end
        if entry.value and (not df.value_type[entry.value] or df.value_type[entry.value]<0) then
            return 'Choose a value.'
        end
        if entry.event and not known[entry.event] then return 'You have not learned that historical event.' end
        if entry.scholar and (not form.academic or not subjects.knows_topic(a,entry.scholar)) then
            return 'Choose a scholar topic you have learned.'
        end
    end
    local function reference_issue(target)
        local issue=check_reference(target)
        if issue then return issue end
        for _,entry in ipairs(target.references or {}) do
            issue=check_reference(entry)
            if issue then return issue end
        end
    end
    if not prepared.base then
        local issue=reference_issue(prepared)
        if issue then return nil,issue,'subject' end
    end
    for index=1,editions().section_count(prepared) do
        local issue=reference_issue(prepared.sections[index])
        if issue then return nil,issue,index end
    end
    local ok,why=working(a)
    if not ok then return nil,why end
    return item,kind,mark,form
end

function manuscript_prerequisite(a,id,prepared)
    if writing_task(a) then return nil,'Finish or cancel the current writing task first.' end
    return manuscript_requirements(a,id,prepared)
end

local function finalize_manuscript(a,id,prepared)
    local item,kind,mark,form=manuscript_requirements(a,id,prepared)
    if not item then return nil,kind end
    local model=editions()
    local subjects=reqscript('internal/resident-contracts/work_subjects')
    local original=mark and df.written_content.find(mark.first)
    local improvement=original and draft(a,item)
    local rebind=improvement and not mark.volume
    local original_edition=original and model.edition(original)
    local root_subject=prepared
    if original then
        root_subject=original_edition and original_edition.content or {
            spec=subjects.specification(original),
        }
    end
    local native_kind=original and original.type or W[form.native]
    local first=next_content_id()
    local page=original and original.page_end+1 or kind=='scroll' and -1 or 1
    local root
    local texts,entries={},{}
    local title=manuscript_title(a,prepared,original)
    local name=model.native_string(title) or original and original.title~='' and original.title
        or ('Manuscript #%d'):format(first)
    if original or prepared.chaptered then
        root=prepare_text(a,first,name,native_kind,1,page)
        if original then
            root.author_roll=original.author_roll
            if not prepared.style then
                for i,style in ipairs(original.styles or {}) do
                    if i<#original.style_strength then
                        root.styles:insert('#',style)
                        root.style_strength:insert('#',original.style_strength[i])
                    end
                end
            end
        end
        texts[1]=root
        entries[1]={work=root,content={title=title,genre=prepared.genre,layout='chaptered',
            spec=root_subject.spec,event=root_subject.event,scholar=root_subject.scholar,references=root_subject.references,
            fields=prepared.fields,source=root_subject.source or prepared.source,
            style=prepared.style,
            native_name=prepared.native_name,journal_style=prepared.journal_style,
            editor=prepared.editor,previous=original and original.id}}
    end
    local count=model.section_count(prepared)
    for offset=1,count do
        local section=prepared.sections[offset]
        local number=(improvement and #improvement.contents-(rebind and 0 or 1) or 0)+offset
        local section_title=root and chapter_title(a,prepared,section,number,native_kind) or title
        local caption=model.native_string(section_title)
        if not caption then caption=('Chapter %d'):format(number) end
        if not root then caption=name end
        local last=page<0 and page or page+section.pages-1
        local work=prepare_text(a,first+#texts,caption,native_kind,page,last,root and number)
        texts[#texts+1]=work
        local refs=section.references
        if not root and prepared.references then
            refs=model.copy(prepared.references)
            for _,ref in ipairs(section.references or {}) do refs[#refs+1]=ref end
        end
        entries[#entries+1]={work=work,content={title=section_title,genre=prepared.genre,
            layout=not root and 'single' or nil,fields=not root and prepared.fields or nil,
            section_title=not root and (section.title or prepared.journal_style and
                chapter_title(a,prepared,section,number,native_kind)) or nil,
            native_name=not root and prepared.native_name or nil,
            journal_style=prepared.journal_style,
            spec=section.spec or not root and prepared.spec, event=section.event or not root and prepared.event,
            scholar=section.scholar or not root and prepared.scholar,
            references=refs,style=prepared.style,
            source=prepared.source,nature=section.nature,section_fields=section.fields,body=section.body,
            editor=prepared.editor,origin=section.body_authored and prepared.editor or nil}}
        page=last+1
    end
    local done,message=store_texts(a,item,improvement,texts,function()
        local style=prepared.style
        if improvement then
            for i=rebind and 0 or 1,#improvement.contents-1 do link_chapter(root,improvement.contents[i]) end
        end
        for _,entry in ipairs(entries) do
            add_subject(entry.work,entry.content,entry.content.nature or entry.content.source)
            if style then
                entry.work.styles:insert('#',df.written_content_style[style.name])
                entry.work.style_strength:insert('#',df.writing_style_modifier_type[style.strength])
                entry.work.author_roll=dfhack.units.getEffectiveSkill(a,df.job_skill[style.skill])*5
            end
        end
    end,root,rebind)
    if not done then return nil,message end
    for _,entry in ipairs(entries) do
        local content=entry.content
        if content.spec and (content.nature or content.source)~='fiction' then subjects.remember(entry.work,content.spec) end
    end
    model.publish(entries)
    mark_draft(a,item,texts[1],root~=nil)
    local remaining
    if count<#prepared.sections then
        remaining=model.copy(prepared)
        remaining.base,remaining.chaptered,remaining.layout_explicit=texts[1].id,true,true
        table.remove(remaining.sections,1)
    end
    model.save_draft(a.hist_figure_id,item.id,remaining)
    archive_manuscript(item,texts[1],prepared)
    return true,original and 'You added a chapter to your quire.' or 'You finished writing the work.'
end

local function physical(a,id)
    local item=carried(a,id)
    return item and content_ids(item) or {}
end

function writing_task(a)
    return data().writing[tostring(a.hist_figure_id)]
end

function cancel_writing(a)
    if writing_clock then writing_clock.stop() end
    data().writing[tostring(a.hist_figure_id)]=nil
    save()
end

local function work_ready(a,job)
    local ok,reason=working(a)
    if not ok then return nil,reason end
    local item=writable(a,job.medium)
    if not item or not same_ids(physical(a,job.medium),job.before) then
        return nil,'The selected writing medium has changed.'
    end
    if job.source then
        local source=carried(a,job.source)
        if not source or not usable(a,source,false) or not safe_source(source)
                or not same_ids(content_ids(source),job.source_works) then
            return nil,'The selected source copy has changed.'
        end
    end
    return true
end

function start_writing(a,job)
    local pending=writing_task(a)
    if job then
        if pending then return nil,'Finish or cancel the current writing task first.' end
        job.before=physical(a,job.medium)
        if job.source then job.source_works=physical(a,job.source) end
        job.elapsed=0
    else job=pending end
    if not job then return nil,'There is no writing task to resume.' end
    local ok,reason=work_ready(a,job)
    if not ok then return nil,reason end
    if not writing_clock then
        writing_clock=reqscript('internal/resident-contracts/work_clock').instance('A_SHORT_WAIT',20)
    end
    data().writing[tostring(a.hist_figure_id)]=job
    save()
    if not writing_clock.start(a) then
        return nil,'Other work is active. Resume this writing task when you are free.'
    end
    return true
end

function pause_writing()
    if writing_clock then writing_clock.stop() end
end

local function finish_writing(a,job)
    if job.action=='manuscript' then return finalize_manuscript(a,job.medium,job.draft) end
    if job.action=='copy' then return copy(a,job.medium,job.source) end
    if job.action=='inscribe' then return inscribe(a,job.medium,job.work) end
    if job.action=='append' then return append(a,job.medium,job.event) end
    if job.action=='notebook' then
        return write_notebook(a,reqscript('resident-contracts').get_book(a),job.medium,job.lesson,job.pages,job.draft)
    end
end

function advance_writing(a)
    if not writing_clock or not writing_clock.is_active() then return end
    local job=writing_task(a)
    writing_clock.update(a,job,function(ticks)
        local ok,reason=work_ready(a,job)
        if not ok then pause_writing();feedback.show(reason);return end
        job.elapsed=math.min(job.duration,job.elapsed+ticks)
        if job.elapsed<job.duration then save();return end
        local completed,message=finish_writing(a,job)
        if completed then cancel_writing(a)
        else pause_writing();save() end
        if message then feedback.show(message) end
    end)
end
