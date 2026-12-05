-- Live resident participants and stable identities for Adventure conversations.
--@ module=true
local sites=reqscript('internal/resident-contracts/world_sites')
local local_site,party=sites.local_site,sites.party

local function lives_here(hf, site)
    local w = hf.info and hf.info.whereabouts
    if w and w.state == df.whereabouts_type.visitor then return false end
    if w and w.site_id == site.id and w.state == df.whereabouts_type.settler then return true end
    for _, link in ipairs(hf.site_links) do
        if link.site == site.id then
            local kind = df.histfig_site_link_type[link:getType()]
            if kind and kind:match('^HOME_SITE_') then return true end
        end
    end
    if hf.nemesis_id >= 0 then
        for _, id in ipairs(site.populace.nemesis) do
            if id == hf.nemesis_id then return true end
        end
    end
    return false
end

local function belongs_here(u, hf, site, book)
    if hf then
        local known = book and book.origins and book.origins[tostring(hf.id)]
        if known == site.id then return true end
        local w = hf.info and hf.info.whereabouts
        if w and (w.state == df.whereabouts_type.visitor or w.army_id >= 0
            or (w.state == df.whereabouts_type.settler and w.site_id >= 0 and w.site_id ~= site.id)) then
            return false
        end
        if lives_here(hf, site) then return true end
    end
    for _, zone in ipairs(u.owned_buildings) do
        if zone.type == df.civzone_type.Home and (zone.site_id == site.id or
            (zone.site_id < 0 and sites.local_position(site, zone.centerx, zone.centery))) then return true end
    end
    -- Procedural towns also have adult residents with no personal home or
    -- historical record. The caller has checked for visiting/invading units
    -- and requires this participant to be physically inside the site.
    if u.civ_id < 0 then return false end
    if u.civ_id == site.cur_owner_id then return true end
    local government = df.historical_entity.find(site.cur_owner_id)
    if government then
        local has_parent = false
        for _, link in ipairs(government.entity_links) do
            if link.type == df.entity_entity_link_type.PARENT then
                has_parent = true
                if link.target == u.civ_id then return true end
            end
        end
        if has_parent then return false end
    end
    return u.civ_id == site.civ_id
end

function partners(adv, book)
    local people = {}
    local c = df.global.game.main_interface.adventure.conversation
    if not adv or not c.open or c.selecting_conversation or not c.conv_actce then return people end
    local site = local_site(adv)
    if not site then return people end
    local excluded, seen = party(adv), {}
    for _, p in ipairs(c.conv_actce.participants) do
        local u
        if p.unit_id >= 0 then
            u = df.unit.find(p.unit_id)
        elseif p.histfig_id >= 0 then
            local hf = df.historical_figure.find(p.histfig_id)
            if hf and hf.unit_id >= 0 then u = df.unit.find(hf.unit_id) end
        end
        if u and u.id ~= adv.id and not seen[u.id] and not excluded[u.hist_figure_id]
            and (p.histfig_id < 0 or p.histfig_id == u.hist_figure_id)
            and dfhack.units.isActive(u) and not dfhack.units.isDead(u)
            and not dfhack.units.isChild(u) and not dfhack.units.isBaby(u)
            and not dfhack.units.isInvader(u) and not dfhack.units.isVisiting(u)
            and sites.local_position(site, u.pos.x, u.pos.y) then
            local hf = u.hist_figure_id >= 0 and df.historical_figure.find(u.hist_figure_id)
            if belongs_here(u, hf, site, book) then
                people[#people+1] = u
                seen[u.id] = true
            end
        end
    end
    return people
end

-- Use after a player selects a specific participant in a live conversation.
function identify_speaker(u)
    if u.hist_figure_id<0 then
        local nem=dfhack.units.getNemesis(u)
        if not nem then
            nem=u:create_nemesis(1,1,false)
            if nem and nem.figure then nem.figure.flags.never_cull=true end
        end
        assert(nem and nem.figure and nem.figure.id==u.hist_figure_id,'This resident has no confirmed identity yet.')
    end
    return assert(df.historical_figure.find(u.hist_figure_id),'This resident has no confirmed identity yet.')
end

function select_partner(adv, book, unit_id)
    for _, u in ipairs(partners(adv, book)) do
        if u.id == unit_id then
            local site = local_site(adv)
            -- Native promotion writes the complete nemesis/figure and unit-save
            -- relationships. Do it only for the resident explicitly selected.
            local hf=identify_speaker(u)
            book.origins = book.origins or {}
            book.origins[tostring(hf.id)] = site.id
            return hf.id
        end
    end
    error('Your conversation partner has changed.')
end
