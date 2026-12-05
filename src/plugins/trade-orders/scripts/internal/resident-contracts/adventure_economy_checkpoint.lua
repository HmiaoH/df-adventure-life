--@ module=true
-- DFHack 53.17 can skip its persistent-data flush when an adventurer retires.
-- A checkpoint is eligible only after DF saves that retired timeline.
local json=require('json')
local keys={'resident-contracts/trade-orders/v1/economy','resident-contracts/trade-orders/custody/v1',
    'resident-contracts/npc-knowledge/v1'}
local prefix='/resident-contracts-trade-orders-retired-'
local suffix='.dat'
local timer, draft, pending, recovered, prepare_retirement

local function decoded(bytes)
    if not bytes then return end
    local ok,result=pcall(json.decode,bytes)
    if ok and type(result)=='table' then return result end
end

local function identity(h)
    h=h or df.global.world.cur_savegame.world_header
    return json.encode({h.id1,h.id2,h.world_name,h.timeline_name})
end

local function native_folder(name)
    return type(name)=='string' and name~='' and name~='.' and name~='..' and not name:find('[/\\:]')
end

local function save_path(path)
    if type(path)~='string' or path=='' then return end
    path=path:gsub('\\','/')
    if not path:match('^%a:/') and path:sub(1,1)~='/' then
        local cwd=dfhack.filesystem.getcwd()
        if not cwd or cwd=='' then return end
        cwd=cwd:gsub('\\','/')
        local drive=path:match('^(%a):')
        if drive then
            if cwd:sub(1,2):upper()~=drive:upper()..':' then return end
            path=path:sub(3)
        end
        path=cwd..'/'..path
    end
    local drive=path:match('^(%a):/')
    local head=drive and drive:upper()..':/' or path:match('^//') or path:match('^/') or ''
    local parts={}
    for component in path:sub(#head+1):gmatch('[^/]+') do
        if component~='.' then parts[#parts+1]=component end
    end
    if #parts>0 then return head..table.concat(parts,'/') end
end

local function save_file(path)
    return dfhack.internal.md5File(path..'/dfhack-world.dat') or false
end

local function signature(path)
    return dfhack.internal.md5File(path..'/world.dat')
end

local function hash(bytes)
    return bytes and dfhack.internal.md5(bytes) or false
end

local function collect(path)
    local before=signature(path)
    if not before and not dfhack.filesystem.exists(path..'/world.sav') then return end
    local snapshot={}
    for _,key in ipairs(keys) do snapshot[key]=dfhack.persistent.getWorldDataString(key) end
    if not next(snapshot) then return end
    local candidates={[path]={fingerprint=before}}
    -- The parent is the native save root for this installation. Keep it
    -- while the world is unloaded because getSavePath() then returns nil.
    local root=path:match('^(.*/)[^/]+$') or './'
    for _,name in ipairs(dfhack.filesystem.listdir(root) or {}) do
        local directory=root..name
        if native_folder(name) and name~='current' and directory~=path then
            local fingerprint=signature(directory)
            if fingerprint or dfhack.filesystem.exists(directory..'/world.sav') then
                candidates[directory]={fingerprint=fingerprint,baseline=save_file(directory)}
            end
        end
    end
    draft={identity=identity(),root=root,source=path,source_digest=save_file(path),
        snapshot=snapshot,candidates=candidates}
end

local function poll()
    timer=nil
    if not dfhack.isWorldLoaded() then return end
    local options=df.global.game.main_interface.options
    local context=df.options_context_type
    if options.open and options.context==context.MAIN_ADVENTURE_GAME_OVER_RETIRED and not draft then
        local path=save_path(dfhack.getSavePath())
        if path then
            if prepare_retirement then
                local ok,problem=pcall(prepare_retirement)
                if not ok then dfhack.printerr('Trade & Orders could not pack caravan cargo: '..tostring(problem)) end
            end
            collect(path)
        end
    elseif options.open and (options.context==context.MAIN_ADVENTURE_GAME_OVER_ABANDONED or
            options.adv_quit_without_saving_confirm) then
        draft=nil
    end
    timer=dfhack.timeout(1,'frames',poll)
end

function watch(prepare)
    prepare_retirement=prepare
    if not timer then timer=dfhack.timeout(1,'frames',poll) end
end

local function new_fingerprint(folder,before)
    local time=dfhack.filesystem.mtime(folder..'/world.dat')
    if time<0 or time==before.checked_at then return end
    -- Two different saves can have the same whole-second modification time.
    -- The timestamp only avoids hashing the same file on every title frame.
    local result=signature(folder)
    if not result then return end
    before.checked_at=time
    if result~=before.fingerprint then return result end
end

local function write_checkpoint(path,proof,snapshot)
    if dfhack.filesystem.exists(path) then return true end
    local payload={}
    for _,key in ipairs(keys) do
        local data=snapshot[key]
        if data then
            proof.records[key]={size=#data,digest=hash(data)}
            payload[#payload+1]=data
        end
    end
    local temporary=path..'.tmp'
    local out,problem=io.open(temporary,'wb')
    if out then
        -- Keep the ledger as raw payload. DFHack's Lua JSON string decoder
        -- appends one byte at a time and takes quadratic time on large values.
        local written,write_error=out:write(json.encode(proof,{pretty=false}),'\n',table.unpack(payload))
        local closed,close_error=out:close()
        if written and closed then
            local renamed
            renamed,problem=os.rename(temporary,path)
            if renamed then return true end
        else
            problem=write_error or close_error
        end
        os.remove(temporary)
    end
    dfhack.printerr('Trade & Orders could not record the retirement checkpoint: '..tostring(problem))
end

function complete()
    if not pending or dfhack.isWorldLoaded() then return end
    local screen=dfhack.gui.getCurViewscreen()
    if not screen or not df.viewscreen_titlest:is_instance(screen) then return end
    local input=pending
    input.at_title=true
    local native={}
    for _,headers in ipairs({screen.savegame_header_world,screen.savegame_header}) do
        for _,entry in ipairs(headers) do
            if native_folder(entry.filename_noext) and identity(entry.world_header)==input.identity then
                native[input.root..entry.filename_noext]=true
            end
        end
    end
    local wrote=false
    for folder,before in pairs(input.candidates) do
        local observed=folder==input.source or native[folder]
        local result=observed and new_fingerprint(folder,before)
        local file=folder==input.source and input.source_digest or before.baseline
        if result then
            input.candidates[folder]=nil
            local digest=save_file(folder)
            if digest==file or digest==input.source_digest then
                local path=folder..prefix..result..suffix
                local proof={version=2,path=folder,identity=input.identity,result=result,base=digest,records={}}
                wrote=write_checkpoint(path,proof,input.snapshot) or wrote
            end
        end
    end
    if wrote or not next(input.candidates) then pending=nil end
end

local function finish_frames(iteration)
    complete()
    if pending and iteration<90 and not dfhack.isWorldLoaded() then
        -- Native synchronization can outlast the title screen's polling
        -- window. Only count retries after the save has reached the title.
        local next_iteration=iteration+(pending.at_title and 1 or 0)
        dfhack.timeout(2,'frames',function() finish_frames(next_iteration) end)
    else
        pending=nil
    end
end

function unload()
    if timer then dfhack.timeout_active(timer,nil) end
    timer,recovered,prepare_retirement=nil,nil,nil
    if draft then
        pending=draft
        draft=nil
        finish_frames(0)
    end
end

local function read_checkpoint(filename,path,fingerprint)
    local file=io.open(filename,'rb')
    if not file then return end
    local header=file:read(16384)
    local start=header and header:find('\n',1,true)
    local proof=start and decoded(header:sub(1,start-1))
    if not proof or proof.version~=2 or proof.result~=fingerprint or save_path(proof.path)~=path or
            proof.identity~=identity() or type(proof.records)~='table' or
            (type(proof.base)~='string' and proof.base~=false) then
        file:close()
        return
    end
    local remaining=file:seek('end')-start
    file:seek('set',start)
    local payload={}
    for _,key in ipairs(keys) do
        local row=proof.records[key]
        if row then
            if type(row)~='table' or math.type(row.size)~='integer' or row.size<0 or row.size>remaining then
                file:close()
                return
            end
            local data=row.size==0 and '' or file:read(row.size)
            if not data or #data~=row.size or hash(data)~=row.digest then
                file:close()
                return
            end
            payload[key]=data
            remaining=remaining-row.size
        end
    end
    file:close()
    if remaining==0 then return proof,payload end
end

function restore()
    local path=save_path(dfhack.getSavePath())
    if not path or recovered==path then return end
    recovered=path
    local has_checkpoint=false
    for _,filename in ipairs(dfhack.filesystem.listdir(path) or {}) do
        if filename:sub(1,#prefix-1)==prefix:sub(2) and filename:sub(-#suffix)==suffix then
            has_checkpoint=true
            break
        end
    end
    if not has_checkpoint then return end
    local fingerprint=signature(path)
    if not fingerprint then return end
    local proof,payload=read_checkpoint(path..prefix..fingerprint..suffix,path,fingerprint)
    if not proof then return end
    local writes={}
    local existing_without_base=false
    for key,data in pairs(payload) do
        local current=dfhack.persistent.getWorldDataString(key)
        if current~=data then
            writes[key]=data
            if current~=nil and proof.base==false then existing_without_base=true end
        end
    end
    if not next(writes) then return end
    if existing_without_base or save_file(path)~=proof.base then
        dfhack.printerr('Trade & Orders kept the current ledger because it differs from the retirement checkpoint.')
        return
    end
    for key,value in pairs(writes) do dfhack.persistent.saveWorldDataString(key,value) end
end
