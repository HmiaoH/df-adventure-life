-- Keep a trained animal's existing unit in DF's native world and site records.
--@ module=true
local utils=require('utils')
local sites=reqscript('internal/resident-contracts/world_sites')

function adopt(unit,adv)
    local nemesis=dfhack.units.getNemesis(unit) or unit:create_nemesis(1,1,false)
    if not nemesis or nemesis.unit_id~=unit.id or not nemesis.figure then return end
    local figure=nemesis.figure
    local owned
    for _,link in ipairs(figure.histfig_links) do
        if df.histfig_hf_link_pet_ownerst:is_instance(link) then
            if link.target_hf~=adv.hist_figure_id then return end
            owned=true
        end
    end
    if not owned then
        figure.histfig_links:insert('#',{new=df.histfig_hf_link_pet_ownerst,target_hf=adv.hist_figure_id,link_strength=100})
    end
    nemesis.flags.DO_NOT_CULL=true
    figure.flags.never_cull=true
    return figure.id
end

function place(unit,record)
    local nemesis=record.figure and dfhack.units.getNemesis(unit)
    local figure=nemesis and nemesis.figure
    if not figure or figure.id~=record.figure or nemesis.unit_id~=unit.id then return end
    local x,y,z=dfhack.units.getPosition(unit)
    if not x then return end
    local location={pos={x=x,y=y,z=z}}
    if not dfhack.maps.getTileBlock(location.pos) then return end
    local site=sites.local_site(location)
    local previous=record.site and df.world_site.find(record.site)
    if previous and previous~=site then utils.erase_sorted(previous.populace.nemesis,nemesis.id) end
    if site then utils.insert_sorted(site.populace.nemesis,nemesis.id) end
    if not figure.info then figure.info=df.historical_figure_info:new() end
    if not figure.info.whereabouts then figure.info.whereabouts=df.state_profilest:new() end
    local state=figure.info.whereabouts
    local p=sites.acceptance_position(location)
    state.state=site and df.whereabouts_type.settler or df.whereabouts_type.wanderer
    state.site_id=site and site.id or -1
    state.army_id=-1
    state.abs_smm_x,state.abs_smm_y=p.x,p.y
    state.flags.XY_LOCATION_SMM_LEVEL=true
    state.year,state.year_tick=df.global.cur_year,df.global.cur_year_tick
    record.site=site and site.id or nil
end
