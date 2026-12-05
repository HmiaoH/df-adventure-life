--@ module=true
local gui=require('gui')
local sites=reqscript('internal/resident-contracts/world_sites')

local function site_for(here,entity)
    if here then return here end
    for _,link in ipairs(entity.site_links) do
        local site=df.world_site.find(link.target)
        if site and (site.civ_id==entity.id or site.cur_owner_id==entity.id) then return site end
    end
end

local function copy_page(page)
    local result={}
    for _,button in ipairs(page.bb_button) do
        result[#result+1]={
            label=dfhack.df2utf(button.str), texpos=button.texpos, hotkey=button.hotkey,
            group=button.category>=0 and button.category or nil,
            type=button.type, sub=button.subtype, custom=button.custom_building_id,
        }
    end
    return result
end

function context(adv)
    if dfhack.getDFVersion()~='v0.53.17 win64 STEAM' or dfhack.getDFHackVersion()~='53.17-r1' then return end
    local here=sites.local_site(adv)
    local entity=df.historical_entity.find(adv.civ_id) or here and df.historical_entity.find(here.civ_id)
    return entity,entity and site_for(here,entity)
end

-- The Adventure renderer omits the fortress construction interface. Ask a
-- temporary fortress view to populate its own buttons, then copy their data
-- and close the native interface before showing the Adventure palette.
-- This view must never be attached, run its logic, or render the fortress HUD.
function read_page(adv,path)
    local entity,site=context(adv)
    if not entity or not site then return end
    local g=df.global
    local ui,plot=g.game.main_interface,g.plotinfo
    local construction=ui.construction
    local modes=df.main_bottom_mode_type
    if ui.bottom_mode_selected~=modes.NONE then return end
    local req=g.buildreq
    if #req.requirements>0 or #req.choices>0 then return end
    local old_mode,old_type=g.gamemode,g.gametype
    local old_entity,old_site=plot.main.fortress_entity,plot.main.fortress_site
    local old_rebuild=construction.must_update_buttons
    local old_x,old_y,old_z=g.window_x,g.window_y,g.window_z
    local view=df.viewscreen_dwarfmodest:new()
    local function press(key)
        gui.simulateInput(view,key)
    end
    return dfhack.with_finalize(function()
        g.gamemode,g.gametype=old_mode,old_type
        ui.bottom_mode_selected=modes.NONE
        plot.main.fortress_entity,plot.main.fortress_site=old_entity,old_site
        construction.must_update_buttons=old_rebuild
        g.window_x,g.window_y,g.window_z=old_x,old_y,old_z
        view:delete()
    end,function()
        g.gamemode,g.gametype=df.game_mode.DWARF,df.game_type.DWARF_MAIN
        plot.main.fortress_entity,plot.main.fortress_site=entity,site
        -- Esc keeps the engine's previous page cache alive. D_BUILDING
        -- rebuilds it when requested, as when reopening in Fortress Mode.
        construction.must_update_buttons=true
        press('D_BUILDING')
        for _,entry in ipairs(path) do
            if ui.bottom_mode_selected~=modes.BUILDING then return end
            press(entry.hotkey)
            local page=construction.page[#construction.page-1]
            if not page or page.category~=entry.group then return end
        end
        local page=construction.page[#construction.page-1]
        if ui.bottom_mode_selected==modes.BUILDING and page then
            local buttons=copy_page(page)
            press('LEAVESCREEN')
            return buttons
        end
    end)
end
