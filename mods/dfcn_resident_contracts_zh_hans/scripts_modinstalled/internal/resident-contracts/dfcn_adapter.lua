-- Auto-detect installed Resident Contracts gameplay plugins and verify DFCN zh-Hans assets.
--@ module=true
local components=reqscript('internal/resident-contracts/components')
local EXTENSION_ID='dfcn_resident_contracts_zh_hans'
local PLAYABLE={'arts','interaction','trade-orders','work'}
local PLUGIN_ASSETS={
    ['trade-orders']={
        'dfcn/translations.tsv',
        'dfcn/rulesets/zh-Hans/resident_contracts.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/words.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/crafts.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/item_name.toml',
    },
    work={
        'dfcn/translations.tsv',
        'dfcn/rulesets/zh-Hans/resident_contracts.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/words.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/crafts.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/animals.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/item_name.toml',
    },
    arts={
        'dfcn/translations.tsv',
        'dfcn/rulesets/zh-Hans/resident_contracts.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/words.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/book_reader.toml',
    },
    interaction={
        'dfcn/translations.tsv',
        'dfcn/rulesets/zh-Hans/resident_contracts.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/words.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/crafts.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/compass.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/book_reader.toml',
        'dfcn/rulesets/zh-Hans/resident_contracts/item_name.toml',
    },
}

local function normalize(path)
    return (path:gsub('\\','/'):gsub('/+$',''))
end

local function read_text(path)
    local handle=io.open(path,'rb')
    if not handle then return nil end
    local body=handle:read('*a')
    handle:close()
    return body
end

local function parse_extension(path)
    local text=read_text(path)
    if not text then return nil end
    local info={}
    for line in text:gmatch('[^\r\n]+') do
        local key,value=line:match('^%s*([%w_]+)%s*=%s*(.-)%s*$')
        if key then
            local quoted=value:match('^"(.*)"$')
            info[key]=quoted or tonumber(value) or value
        end
    end
    if info.id~=EXTENSION_ID then return nil end
    return info
end

local function file_exists(path)
    if dfhack.filesystem and dfhack.filesystem.exists then
        return dfhack.filesystem.exists(path)
    end
    local handle=io.open(path,'rb')
    if not handle then return false end
    handle:close()
    return true
end

local function candidate_roots()
    local roots,seen={},{}
    local function add(dir)
        if type(dir)~='string' or dir=='' then return end
        local clean=normalize(dir)
        if not seen[clean] then
            seen[clean]=true
            roots[#roots+1]=clean
        end
    end
    local script_paths=dfhack.internal and dfhack.internal.getScriptPaths and dfhack.internal.getScriptPaths() or {}
    for _,path in ipairs(script_paths) do
        local clean=normalize(path)
        local parent=clean:match('^(.+)/scripts_modinstalled$') or clean:match('^(.+)/scripts_modactive$')
        if parent then add(parent) end
    end
    local df_root=dfhack.getDFPath and dfhack.getDFPath()
    if df_root then
        add(df_root..'/mods/'..EXTENSION_ID)
        local listdir=dfhack.filesystem and dfhack.filesystem.listdir
        if listdir then
            for _,sub in ipairs({'mods','data/installed_mods'}) do
                local base=normalize(df_root..'/'..sub)
                for _,entry in ipairs(listdir(base) or {}) do
                    add(base..'/'..entry)
                end
            end
        end
    end
    return roots
end

function detected_plugins()
    local active={}
    for _,name in ipairs(PLAYABLE) do
        if components.enabled(name) then
            active[#active+1]=name
        end
    end
    return active
end

function required_assets(plugins)
    local files,seen={},{}
    local targets=#plugins>0 and plugins or PLAYABLE
    for _,name in ipairs(targets) do
        for _,rel in ipairs(PLUGIN_ASSETS[name] or {}) do
            if not seen[rel] then
                seen[rel]=true
                files[#files+1]=rel
            end
        end
    end
    table.sort(files)
    return files
end

function detect()
    local plugins=detected_plugins()
    local root,extension
    for _,dir in ipairs(candidate_roots()) do
        local parsed=parse_extension(dir..'/dfcn-extension.toml')
        if parsed then
            root,extension=dir,parsed
            break
        end
    end
    local expected=required_assets(plugins)
    local missing={}
    if root then
        for _,rel in ipairs(expected) do
            if not file_exists(root..'/'..rel) then
                missing[#missing+1]=rel
            end
        end
    end
    return {
        plugins=plugins,
        mod_root=root,
        extension=extension,
        expected_assets=expected,
        missing_assets=missing,
        ready=root~=nil and #missing==0,
    }
end

local function summary(info)
    local matched=#info.plugins>0 and table.concat(info.plugins,', ') or 'none'
    if not info.mod_root then
        return 'DFCN zh-Hans: extension files not found (matched plugins: '..matched..')'
    end
    local version=info.extension and info.extension.version or '?'
    if #info.missing_assets>0 then
        return ('DFCN zh-Hans: incomplete v%s (%d missing assets; matched plugins: %s)'):format(
            tostring(version),#info.missing_assets,matched)
    end
    return ('DFCN zh-Hans: ready v%s (%d rules/dictionaries matched for: %s)'):format(
        tostring(version),#info.expected_assets,matched)
end

local function print_report()
    local info=detect()
    print(summary(info))
    if info.mod_root then
        print('Extension path: '..info.mod_root)
    end
    if #info.missing_assets>0 then
        print('Missing assets: '..table.concat(info.missing_assets,', '))
    end
end

hooks={
    status=function()
        print(summary(detect()))
    end,
}
world_commands={
    l10n=print_report,
}
command_help={
    l10n='resident-contracts l10n -- inspect detected plugins and DFCN zh-Hans adaptation status',
}
