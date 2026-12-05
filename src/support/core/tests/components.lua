-- The runtime consumes only the per-package manifests present in this installation.
local specs={
    core={id='core',suite_api=1,requires={}},
    work={id='work',suite_api=1,playable=true,requires={'core'},
        entries={{entry='mobility',priority=5},{entry='worksite_plugin',priority=10}}},
    arts={id='arts',suite_api=1,playable=true,entry='arts_plugin',priority=20,requires={'core'}},
    ime={id='ime',suite_api=1,entry='game_ime',priority=60,requires={'core'}},
}
local files={'arts.json','README.txt','core.json','ime.json','work.json'}
local required={}
local function load_registry()
    local api=setmetatable({
        dfhack={getDFPath=function()return '/game' end,filesystem={listdir=function()return files end}},
        reqscript=function(path) required[#required+1]=path;return {} end,
        require=function(name)
            assert(name=='json')
            return {decode_file=function(path)
                return assert(specs[path:match('plugins/([%w-]+)%.json$')])
            end}
        end,
    },{__index=_G})
    assert(loadfile('scripts/internal/resident-contracts/components.lua','t',api))()
    return api
end
local registry=load_registry()
assert(registry.enabled('core') and registry.enabled('work') and not registry.enabled('interaction'))
assert(table.concat(registry.names(),',')=='arts,work')
for _,extension in ipairs(registry.extensions()) do registry.load(extension) end
assert(table.concat(required,',')==
    'internal/resident-contracts/mobility,internal/resident-contracts/worksite_plugin,'..
    'internal/resident-contracts/arts_plugin,internal/resident-contracts/game_ime')
files={'work.json'}
assert(not pcall(load_registry),'A missing dependency was silently accepted')
files={'core.json'}
assert(#load_registry().extensions()==0)
print('Manifest discovery, multi-entry ordering, shared support, and missing dependency checks passed.')
