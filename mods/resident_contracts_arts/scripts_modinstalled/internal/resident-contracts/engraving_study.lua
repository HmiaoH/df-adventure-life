-- Inspect an actual engraving and keep the source tile and artist with its design.
--@ module=true
local jobs=reqscript('internal/resident-contracts/fort_jobs')
local sites=reqscript('internal/resident-contracts/world_sites')

local function local_record(adv,pos)
    local p=adv.pos
    if p.z~=pos.z or math.max(math.abs(p.x-pos.x),math.abs(p.y-pos.y))>1 then return end
    local location=jobs.craft_location(pos)
    local record=jobs.craft_engraving(location)
    if record and not record.flags.hidden then return record,location end
end

local function image(id,member)
    local chunk=df.art_image_chunk.find(id)
    if chunk and member>=0 and member<#chunk.images then return chunk.images[member].art_image end
end

local function utf(s) return dfhack.df2utf(s) end
local function name(hf) return utf(dfhack.translation.translateName(hf.name,true)) end

function add_rows(rows,adv,pos,open,back)
    local record=local_record(adv,pos)
    if not record then return end
    local art,member=record.art_id,record.art_subid
    rows[#rows+1]={text='Study this engraving',run=function()
        local main=reqscript('resident-contracts')
        local book=main.get_book(adv)
        local real,at=local_record(adv,pos)
        local design=image(art,member)
        if not book or not design or not real or real.art_id~=art or real.art_subid~=member then return end
        local title=design.name.has_name and name(design)
        if not title and #design.elements>0 then title=utf(require('utils').call_with_string(design.elements[0],'getName',false,true,false)) end
        if not title or title=='' then title=('Engraved image #%d/%d'):format(art,member) end
        local artist=real.artist>=0 and df.historical_figure.find(real.artist)
        local details={('Image: %s'):format(title)}
        if artist then details[#details+1]=('Carved by %s.'):format(name(artist)) end
        local seen,people={},{}
        for _,e in ipairs(design.elements) do
            if df.art_image_element_creaturest:is_instance(e) and e.histfig>=0 and not seen[e.histfig] then
                local person=df.historical_figure.find(e.histfig)
                if person and person.name.has_name then
                    details[#details+1]=('Depicts %s.'):format(name(person))
                    seen[e.histfig]=true
                    people[#people+1]=e.histfig
                end
            end
        end
        local site=sites.local_site(adv)
        local id=('%d/%d/%d/%d/%d'):format(at.x,at.y,at.z,art,member)
        book.studied_engravings=book.studied_engravings or {}
        if not book.studied_engravings[id] then
            book.studied_engravings[id]={title=title,artist=real.artist,id=art,subid=member,
                place=at,people=people,event=design.event,site=site and site.id,year=df.global.cur_year,tick=df.global.cur_year_tick,details=details}
            main.save()
        end
        local info={}
        for _,line in ipairs(details) do info[#info+1]={text=dfhack.utf2df(line),read_only=true} end
        open(info,back)
    end}
end

function subjects(book)
    local rows,seen={},{}
    for _,r in pairs(book.studied_engravings or {}) do
        local id=r.id..'/'..r.subid
        if not seen[id] and image(r.id,r.subid) then
            seen[id]=true
            rows[#rows+1]={name=r.title,type=df.job_art_specifier_type.ArtImage,id=r.id,subid=r.subid}
        end
    end
    table.sort(rows,function(a,b)return a.id<b.id or a.id==b.id and a.subid<b.subid end)
    return rows
end

local family_links={MOTHER=true,FATHER=true,CHILD=true,SPOUSE=true}
local function connection(r,npc)
    if npc.hist_figure_id==r.artist then return 'artist' end
    for _,person in ipairs(r.people or {}) do
        if person==npc.hist_figure_id then return 'subject',person end
    end
    local hf=df.historical_figure.find(npc.hist_figure_id)
    for _,link in ipairs(hf and hf.histfig_links or {}) do
        if family_links[df.histfig_hf_link_type[link:getType()]] then
            for _,person in ipairs(r.people or {}) do if person==link.target_hf then return 'family',person end end
        end
    end
end

function topics(book,npc)
    local result={}
    for key,r in pairs(book.studied_engravings or {}) do
        if not (r.discussed and r.discussed[tostring(npc.hist_figure_id)]) and connection(r,npc) then
            result[#result+1]={id=key,label=('Does the engraving %s mean anything to you?'):format(r.title)}
        end
    end
    table.sort(result,function(a,b)return a.id<b.id end)
    return result
end

function discuss(book,npc,id)
    local r=book.studied_engravings and book.studied_engravings[id]
    local who=tostring(npc.hist_figure_id)
    if not r or r.discussed and r.discussed[who] then return end
    local relation,person=connection(r,npc)
    local reply
    if relation=='artist' then reply='That is my work. I remember cutting those lines.'
    elseif relation=='subject' then reply='Yes. It is me you saw in the carving.'
    elseif relation=='family' then
        local hf=df.historical_figure.find(person)
        if hf then reply=('I know the figure you saw. %s is family.'):format(name(hf)) end
    end
    if not reply then return end
    r.discussed=r.discussed or {}
    r.discussed[who]=true
    r.details[#r.details+1]=('Discussed the engraving with %s.'):format(name(df.historical_figure.find(npc.hist_figure_id)))
    return {reply}
end
