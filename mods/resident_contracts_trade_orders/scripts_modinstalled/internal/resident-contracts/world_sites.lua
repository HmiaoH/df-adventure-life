--@ module=true
local function contains(site,x,y)
    return site and x>=site.global_min_x and x<=site.global_max_x
        and y>=site.global_min_y and y<=site.global_max_y
end

local function region_position(x,y)
    local map=df.global.world.map
    return map.region_x+x//48,map.region_y+y//48
end

function local_position(site,x,y)
    return contains(site,region_position(x,y))
end

function acceptance_position(adv)
    local map=df.global.world.map
    return {x=map.region_x*3+adv.pos.x//16,y=map.region_y*3+adv.pos.y//16}
end

function local_site(unit)
    if not unit or not dfhack.isMapLoaded() then return end
    local menu=df.global.adventure.menu
    if menu==df.ui_advmode_menu.Travel or menu==df.ui_advmode_menu.TravelSleep then return end
    if not dfhack.maps.getTileBlock(unit.pos) then return end
    local x,y=region_position(unit.pos.x,unit.pos.y)
    local site=dfhack.world.getCurrentSite()
    if contains(site,x,y) then return site end
    -- A single loaded map can straddle two adjacent sites.
    for _,other in ipairs(df.global.world.world_data.active_site) do
        if contains(other,x,y) then return other end
    end
end

function party(adv)
    local ids={[adv.hist_figure_id]=true}
    local p=df.global.adventure.interactions
    for _,group in ipairs({p.party_core_members,p.party_extra_members,p.party_pets,p.party_extra_pets}) do
        for _,id in ipairs(group) do
            if id>=0 then ids[id]=true end
        end
    end
    return ids
end

function name(site)
    local n=dfhack.translation.translateName(site.name,true)
    return n~='' and n or (df.world_site_type[site.type]..' #'..site.id)
end

-- HF knowledge records keep heard_of_stid in binary-search order.
function heard_of_sites(owner)
    local figure=owner and owner>=0 and df.historical_figure.find(owner)
    local known=figure and figure.info and figure.info.known_info
    return known and known.heard_of_stid
end

function learn_site(actor,id)
    if not actor or not actor.hist_figure_id or actor.hist_figure_id<0
            or math.type(id)~='integer' or id<0 or not df.world_site.find(id) then return end
    local figure=df.historical_figure.find(actor.hist_figure_id)
    if not figure then return end
    if not figure.info then figure.info=df.historical_figure_info:new() end
    if not figure.info.known_info then figure.info.known_info=df.knowledge_profilest:new() end
    return require('utils').insert_sorted(figure.info.known_info.heard_of_stid,id)
end
