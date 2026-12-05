-- Installed manifests select the runtime hooks and their execution order.
--@ module=true
local directory=dfhack.getDFPath()..'/dfhack-config/resident-contracts/plugins/'
local json=require('json')
local packages,entries,playable={},{},{}
local known_manifests={'core','world-data','production','native-trade-ui','culture','transport','work','arts','interaction','trade-orders','ime','dfcn'}
local function register(name,spec)
    assert(spec.entry:match('^[a-z][a-z0-9_]*$'),'Invalid plugin entry for '..name)
    entries[#entries+1]={package=name,module=spec.entry,priority=spec.priority or 100}
end
local function add_manifest(name,spec,source)
    if packages[name] then return end
    assert(type(spec)=='table' and spec.id==name and spec.suite_api==1,
        'Incompatible Resident Contracts plugin: '..source)
    packages[name]=spec
    if spec.playable then playable[#playable+1]=name end
    if spec.entry then register(name,spec) end
    for _,entry in ipairs(spec.entries or {}) do register(name,entry) end
end
local listdir=dfhack.filesystem and dfhack.filesystem.listdir
if listdir then
    for _,file in ipairs(listdir(directory) or {}) do
        local name=file:match('^([a-z][a-z0-9-]*)%.json$')
        if name then
            add_manifest(name,json.decode_file(directory..file),file)
        end
    end
end
local script_paths=dfhack.internal and dfhack.internal.getScriptPaths and dfhack.internal.getScriptPaths() or {}
if listdir then
    for _,base in ipairs(script_paths) do
        local dir=base..'/internal/resident-contracts/manifests'
        for _,file in ipairs(listdir(dir) or {}) do
            local name=file:match('^([a-z][a-z0-9-]*)%.lua$')
            if name and not packages[name] then
                local ok,mod=pcall(reqscript,'internal/resident-contracts/manifests/'..name)
                if ok and type(mod)=='table' and type(mod.manifest)=='table' then
                    add_manifest(name,mod.manifest,file)
                end
            end
        end
    end
end
if not next(packages) and #script_paths==0 then
    for _,name in ipairs(known_manifests) do
        if not packages[name] then
            local ok,mod=pcall(reqscript,'internal/resident-contracts/manifests/'..name)
            if ok and type(mod)=='table' and type(mod.manifest)=='table' then
                add_manifest(name,mod.manifest,name..'.lua')
            end
        end
    end
end
assert(packages.core,'Resident Contracts core manifest missing; run the suite installer or enable a Workshop package.')
for name,spec in pairs(packages) do
    for _,dependency in ipairs(spec.requires or {}) do
        assert(packages[dependency],name..' requires '..dependency)
    end
end
table.sort(entries,function(a,b)
    if a.priority==b.priority then return a.module<b.module end
    return a.priority<b.priority
end)
table.sort(playable)

function names()
    return playable
end

function extensions()
    return entries
end

function enabled(name)
    return packages[name]~=nil
end

function load(extension)
    return reqscript('internal/resident-contracts/'..extension.module)
end
