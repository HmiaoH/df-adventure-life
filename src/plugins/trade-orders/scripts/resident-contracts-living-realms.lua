--@ module=true
local patched=setmetatable({},{__mode='k'})
local last_problem,fort_timer

local function installed()
    local ok,components=pcall(reqscript,'internal/resident-contracts/components')
    return ok and components.enabled('trade-orders')
end

local function handoff()
    local economy=reqscript('internal/resident-contracts/adventure_economy')
    local ok,reason=economy.enter_world()
    if not ok and reason and reason~=last_problem then
        dfhack.printerr('Trade & Orders: '..reason)
    end
    last_problem=reason
    return ok,reason
end

-- A timeline can load at the mode picker. LR starts its world model only
-- once the fortress is actually playable. This call occurs before its
-- stocks, houses or convoy stores have opened, even from the mode picker.
local function attach()
    local bridge=reqscript('internal/resident-contracts/living_realms_bridge')
    local _,_,release=bridge.available()
    if not release then return end
    local ok,model=pcall(reqscript,'internal/living-realms/world')
    if not ok or type(model.start)~='function' or patched[model]==model.start then return end
    local start=model.start
    model.start=function(...)
        if installed() then
            local ready,reason=handoff()
            -- LR's safe_start catches this and keeps both stores intact.
            -- Letting it migrate or tick after a conflict invalidates our baseline.
            if not ready and reason then error('Trade & Orders handoff: '..reason,0) end
        end
        return start(...)
    end
    patched[model]=model.start
end

-- The stockpile may be designated after reclaim, or an accepted stack
-- may still be in native offloaded storage when the map first appears.
local function watch_fortress()
    if fort_timer or not dfhack.isMapLoaded() or not dfhack.world.isFortressMode() then return end
    fort_timer=dfhack.timeout(120,'ticks',function()
        fort_timer=nil
        if installed() and dfhack.isMapLoaded() and dfhack.world.isFortressMode() then
            handoff()
            watch_fortress()
        end
    end)
end

local function begin()
    if not installed() then return end
    attach()
    handoff()
    watch_fortress()
end

dfhack.onStateChange.resident_contracts_living_realms=function(event)
    if event==SC_WORLD_LOADED then
        begin()
    elseif event==SC_WORLD_UNLOADED and installed() then
        if fort_timer then dfhack.timeout_active(fort_timer,nil) end
        last_problem,fort_timer=nil,nil
        reqscript('internal/resident-contracts/freight_custody').reset()
        reqscript('internal/resident-contracts/adventure_economy_checkpoint').unload()
        reqscript('internal/resident-contracts/adventure_economy').world_unloaded()
    elseif event==SC_MAP_LOADED and installed() then
        watch_fortress()
    elseif event==SC_MAP_UNLOADED then
        if fort_timer then dfhack.timeout_active(fort_timer,nil);fort_timer=nil end
    elseif event==SC_VIEWSCREEN_CHANGED and installed() then
        reqscript('internal/resident-contracts/adventure_economy_checkpoint').complete()
        watch_fortress()
    end
end

-- The installer invokes this in DFHack's onLoad stage to cover a world
-- loaded before the installed script registry was enumerated.
if not dfhack_flags.module and dfhack.isWorldLoaded() then begin() end
