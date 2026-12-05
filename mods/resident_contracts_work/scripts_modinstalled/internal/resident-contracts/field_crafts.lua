--@ module=true
-- Legacy reaction identifiers stay resolvable by the native save loader.
local legacy = {RC_CARVE_WOODEN_CUP=true,RC_CARVE_WOODEN_BOWL=true,RC_CARVE_WOODEN_FIGURINE=true}

local function hide_legacy_recipes()
    if not dfhack.isWorldLoaded() or not dfhack.world.isAdventureMode() then return end
    for _,reaction in ipairs(df.global.world.raws.reactions.reactions) do
        if legacy[reaction.code] then reaction.flags.ADVENTURE_MODE_ENABLED=false end
    end
end

hooks={map_loaded=hide_legacy_recipes}
