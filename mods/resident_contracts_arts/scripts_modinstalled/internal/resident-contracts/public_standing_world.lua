-- Native jurisdiction, residency and visible identity at the time of evidence.
--@ module=true
local sites=reqscript('internal/resident-contracts/world_sites')

local function valid(id) return math.type(id)=='integer' and id>=0 end

function scope(site_id)
    local site=valid(site_id) and df.world_site.find(site_id)
    if not site then return end
    local government=valid(site.cur_owner_id) and df.historical_entity.find(site.cur_owner_id)
    local civilization=valid(site.civ_id) and df.historical_entity.find(site.civ_id)
    local culture
    for _,identity in ipairs(df.global.world.cultural_identities.all) do
        if identity.site_id==site.id and (not civilization or identity.civ_id==civilization.id) then
            if culture then culture=nil; break end
            culture=identity.id
        end
    end
    return {site=site.id,government=government and government.id or nil,
        civilization=civilization and civilization.id or nil,culture=culture}
end

function home(figure)
    local whereabouts=figure and figure.info and figure.info.whereabouts
    if whereabouts and whereabouts.state==df.whereabouts_type.visitor then return end
    if whereabouts and whereabouts.state==df.whereabouts_type.settler and valid(whereabouts.site_id) then
        return whereabouts.site_id
    end
    local site
    for _,link in ipairs(figure and figure.site_links or {}) do
        local kind=df.histfig_site_link_type[link:getType()]
        if valid(link.site) and kind and kind:match('^HOME_SITE_') then
            if site and site~=link.site then return end
            site=link.site
        end
    end
    return site
end

function resident(hfid,site_id)
    local figure=valid(hfid) and df.historical_figure.find(hfid)
    if not figure or figure.died_year>=0 or home(figure)~=site_id then return end
    local person=valid(figure.unit_id) and df.unit.find(figure.unit_id)
    if not person or not dfhack.units.isActive(person) or not dfhack.units.isAlive(person) or
            person.hist_figure_id~=hfid then return end
    local actual=sites.local_site(person)
    if actual and actual.id==site_id then return scope(site_id) end
end

local function identity_owner(identity,person,profile)
    local tag=df.identity_type.attrs[identity.type].id_tag
    if tag=='nemesis_id' then
        if not profile then return false end
        local listed=profile.cur_identity==identity.id
        for _,id in ipairs(profile.all_identities) do
            if id==identity.id then listed=true; break end
        end
        if not listed then return false end
        local record=df.nemesis_record.find(identity.nemesis_id)
        if record and record.figure and record.figure.id==person.id and identity.nemesis_id==person.nemesis_id then
            return true
        end
        -- This union also stores the originator HF in some native FalseIdentity rows.
        return identity.histfig_id==person.id
    end
    return tag=='histfig_id' and identity.histfig_id==person.id
end

function subject(hfid,claimed)
    local person=valid(hfid) and df.historical_figure.find(hfid)
    if not person then return end
    local profile=person.info and person.info.reputation
    local active=profile and valid(profile.cur_identity) and profile.cur_identity or nil
    local id
    if claimed==nil then id=active elseif valid(claimed) then id=claimed
    elseif claimed~=-1 then return end
    local label
    if id then
        local identity=df.identity.find(id)
        if not identity or not identity_owner(identity,person,profile) then return end
        label=identity.name
        if identity.type==df.identity_type.Impersonating then
            local represented=df.historical_figure.find(identity.impersonated_hf)
            label=represented and represented.name
        end
    else
        label=person.name
    end
    if not label or not label.has_name then return end
    local text=dfhack.df2utf(dfhack.translation.translateName(label,true))
    if text~='' then return {id=id,label=text} end
end

function dialogue(account)
    local key=account.turn_id
    local activity,event,report=key:match('^(%d+)/(%d+)/report/(%d+)$')
    local turn
    if not activity then activity,event,turn=key:match('^(%d+)/(%d+)/(%d+)$') end
    local act=activity and df.activity_entry.find(tonumber(activity))
    if not act or act.type~=df.activity_entry_type.Conversation then return false end
    for _,meeting in ipairs(act.events) do
        if df.activity_event_conversationst:is_instance(meeting) and meeting.event_id==tonumber(event)
                and #meeting.participants==2 then
            local speaker,listener
            for _,participant in ipairs(meeting.participants) do
                local unit=valid(participant.unit_id) and df.unit.find(participant.unit_id)
                local person=unit and unit.hist_figure_id or participant.histfig_id
                if person==account.speaker then speaker=participant.unit_id end
                if person==account.listener then listener=participant.unit_id end
            end
            if not speaker or not listener then return false end
            if turn then
                local row=meeting.turns[tonumber(turn)]
                return row and (row.speaker_hfid==account.speaker or row.speaker==speaker)
            end
            local reports=df.global.world.status.reports
            for i=#reports-1,0,-1 do
                local row=reports[i]
                if row.id==tonumber(report) then
                    return row.type==df.announcement_type.REGULAR_CONVERSATION and row.activity_id==act.id
                        and row.activity_event_id==meeting.event_id and row.speaker_id==speaker
                end
                if row.id<tonumber(report) then return false end
            end
        end
    end
    return false
end
