-- Shared Adventure journal, native map actions and plugin lifecycle.
--@ module=true
local components=reqscript('internal/resident-contracts/components')
local map_menu=reqscript('internal/resident-contracts/map_menu')
local hand_controls=reqscript('internal/resident-contracts/hand_controls')
local sites=reqscript('internal/resident-contracts/world_sites')
local evolution=reqscript('internal/resident-contracts/npc_evolution')
local gui=require('gui')
local key='resident-contracts/v1'

local function adventure()
    return dfhack.isWorldLoaded() and dfhack.world.isAdventureMode()
end

-- A plugin exposes only the hooks it handles. Registering them once keeps
-- the frame tick independent of how many optional modules are absent.
local listeners,commands,world_commands,command_help={},{},{},{}
local hook_groups={}
OVERLAY_WIDGETS={cart=map_menu.Menu,pulling=hand_controls.Controls}
local function collect(target,entries)
    for name,value in pairs(entries or {}) do
        assert(not target[name],'Duplicate Resident Contracts registration: '..name)
        target[name]=value
    end
end
for _,extension in ipairs(components.extensions()) do
    local plugin=components.load(extension)
    if plugin then
        hook_groups[#hook_groups+1]=plugin.hooks
        for event,handler in pairs(plugin.hooks) do
            listeners[event]=listeners[event] or {}
            table.insert(listeners[event],handler)
        end
        collect(commands,plugin.commands)
        collect(world_commands,plugin.world_commands)
        collect(command_help,plugin.command_help)
        collect(OVERLAY_WIDGETS,plugin.overlays)
    end
end

local function emit(event,...)
    local changed=false
    for _,handler in ipairs(listeners[event] or {}) do
        if handler(...) then changed=true end
    end
    return changed
end

function visit_hooks(event,visit)
    for _,hooks in ipairs(hook_groups) do
        if hooks[event] then
            local result=visit(hooks[event],hooks)
            if result then return result end
        end
    end
end

function save()
    if book and owner and adventure() then
        dfhack.persistent.saveWorldData(key..'/'..owner,book)
        emit('saved',owner,book)
    end
end

function get_book(adv)
    if not adv or adv.hist_figure_id<0 then return end
    if owner~=adv.hist_figure_id or not book then
        if owner and owner~=adv.hist_figure_id then emit('actor_changed',owner) end
        if book then
            local hf=df.historical_figure.find(owner)
            local previous=hf and df.unit.find(hf.unit_id)
            emit('release',book,previous)
            save()
        end
        owner=adv.hist_figure_id
        book=dfhack.persistent.getWorldData(key..'/'..owner,{})
        if emit('restore',book,adv) then
            dfhack.persistent.saveWorldData(key..'/'..owner,book)
        end
    end
    emit('loaded',book,owner)
    return book
end

function current_book()
    if not adventure() then return end
    local a=dfhack.world.getAdventurer()
    if a then return get_book(a),a.hist_figure_id end
    local n=df.nemesis_record.find(df.global.adventure.player_id)
    if n and n.figure then return get_book({hist_figure_id=n.figure.id}),n.figure.id end
    return book,owner
end

-- Existing work callers use these entry points when another action interrupts them.
function pause_work(adv)
    emit('pause_work',adv)
end

function begin_timed_work(adv,steps)
    emit('begin_timed_work',adv,steps)
end

hand_controls.configure_lead(nil)
hand_controls.configure(nil)
map_menu.configure(function(...) emit('map_actions',...) end)
emit('bind',{state=function() return book,owner end,get_book=get_book,save=save})

function update()
    if not adventure() then return end
    local adv=dfhack.world.getAdventurer()
    if adv and not get_book(adv) then return end
    if adv and dfhack.isMapLoaded() then emit('map_tick',adv) end
    local site=sites.local_site(adv)
    evolution.advance(adv,site)
    emit('background',owner,adv,site)
    emit('npc_world',adv,site)
    if book then
        local changed=emit('update',book,adv,site)
        if emit('settle',book,adv,site) or changed then save() end
    end
end

local function tick()
    timer = nil
    if not adventure() then return end
    local ok, err = pcall(update)
    if not ok and err ~= last_error then
        dfhack.printerr(err)
        last_error = err
    elseif ok then
        last_error = nil
    end
    timer = dfhack.timeout(5, 'frames', tick)
end

function start()
    if not adventure() then return end
    emit('start')
    if not timer and (listeners.map_tick or listeners.background or listeners.npc_world or listeners.update
            or listeners.settle or evolution.enabled()) then tick() end
end

dfhack.onStateChange.resident_contracts=function(sc)
    if sc==SC_MAP_UNLOADED or sc==SC_WORLD_UNLOADED then
        emit('reset')
        map_menu.reset()
        hand_controls.reset()
        if sc==SC_MAP_UNLOADED and book then
            emit('release',book,adventure() and dfhack.world.getAdventurer() or nil)
            save()
        elseif sc==SC_WORLD_UNLOADED and book then
            emit('world_release',book)
        end
        emit('closed')
        if sc==SC_WORLD_UNLOADED then
            emit('world_unloaded')
            reqscript('internal/resident-contracts/npc_agreements').reset()
            evolution.reset()
            if timer then dfhack.timeout_active(timer,nil) end
            owner,book,timer,last_error=nil,nil,nil,nil
        end
    elseif sc==SC_WORLD_LOADED or sc==SC_MAP_LOADED then
        if sc==SC_MAP_LOADED and adventure() then emit('map_loaded') end
        start()
    end
end

function show(mode,...)
    if world_commands[mode] then world_commands[mode](...);return end
    if not adventure() then qerror('Resident Contracts requires Adventure mode.') end
    if commands[mode] then commands[mode](...);return end
    local input=({talk='A_TALK',craft='A_ACTION',journal='A_LOG'})[mode]
    if not input then qerror('Unavailable command. Use resident-contracts help.') end
    local screen=dfhack.gui.getViewscreenByType(df.viewscreen_dungeonmodest,0)
    if not screen then qerror('Return to the local map first.') end
    if mode=='craft' then emit('map_loaded') end
    gui.simulateInput(screen,input)
end

if dfhack_flags.module then
    if adventure() and dfhack.isMapLoaded() then emit('map_loaded');start() end
    return
end
local cmd=(...) or 'journal'
if cmd=='help' then
    local names={'talk','journal','craft','status'}
    for name in pairs(commands) do table.insert(names,name) end
    for name in pairs(world_commands) do table.insert(names,name) end
    table.sort(names)
    local topic=select(2,...)
    if command_help[topic] then print(command_help[topic])
    else print('resident-contracts ['..table.concat(names,'|')..']') end
elseif cmd=='status' then
    local names=components.names()
    print('Resident Contracts / '..dfhack.getDFHackVersion()..' / adventure='..tostring(adventure()))
    print('Plugins: '..table.concat(names,', '))
    local census=adventure() and evolution.enabled() and evolution.status()
    if census then print(('NPC evolution: %d/%d scanned, %d eligible, %d/%d opportunities, %d pending'):format(
        census.scanned,census.figures,census.eligible,census.selected,census.budget,census.pending)) end
    if census and census.layers then print(('NPC layer usage: local %d, near %d, far %d'):format(
        census.layers['local'],census.layers.near,census.layers.far)) end
    local b=adventure() and get_book(dfhack.world.getAdventurer())
    if b then emit('status',b) end
else show(cmd,select(2,...)) end
