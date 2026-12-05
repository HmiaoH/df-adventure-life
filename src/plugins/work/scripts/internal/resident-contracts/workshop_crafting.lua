-- Project real workshop jobs into the native Adventure creation list.
--@ module=true
local overlay=require('plugins.overlay')
local builtins=reqscript('internal/resident-contracts/workshop_builtins')
local reactions=reqscript('internal/resident-contracts/workshop_reactions')
local rules=reqscript('internal/resident-contracts/workshop_rules')
local stations=reqscript('internal/resident-contracts/workshop_stations')
local jobs=reqscript('internal/resident-contracts/fort_jobs')
local selection=reqscript('internal/resident-contracts/workshop_selection')
local reagents=reqscript('internal/resident-contracts/workshop_reagents')
local feedback=reqscript('internal/resident-contracts/feedback')
local hands=reqscript('internal/resident-contracts/hands')
local work_ui=reqscript('internal/resident-contracts/work_ui')
local prefix='RESIDENT_CONTRACTS_CRAFT_'
local unavailable='The native workshop job is unavailable.'
local session

local function adventure()
    return df.global.game.main_interface.adventure
end

local function raw_tables()
    return df.global.world.raws.reactions
end

local function current_actor()
    if not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() then return end
    return dfhack.world.getAdventurer()
end

local function at_workshop(adv)
    adv=adv or current_actor()
    local b=adv and dfhack.buildings.findAtTile(adv.pos)
    local kind=b and b:getType()
    if b and (kind==df.building_type.Workshop or kind==df.building_type.Furnace)
            and b:getBuildStage()==b:getMaxBuildStage() and not dfhack.buildings.markedForRemoval(b) then
        return adv,b
    end
end

local function actor_for(s)
    local adv,b=at_workshop()
    if adv and adv.id==s.actor and b.id==s.building then return adv,b end
end

local function remove_design(s)
    local design=s.design
    s.design=nil
    if not design or not dfhack.isWorldLoaded() then return end
    local create=adventure().create
    local page=create.current_reaction_category
    if page==design.parent or design.actions[page] or not create.open and page==s.defs[design.parent].parent then
        create.open,create.scrolling=false,false
        create.current_reaction_category=design.parent
    end
    if #create.reaction_list==#create.reaction_category then
        for i=#create.reaction_category-1,0,-1 do
            local token=create.reaction_category[i]
            if token and design.actions[token.value] and not create.reaction_list[i] then
                create.reaction_category:erase(i)
                create.reaction_list:erase(i)
                token:delete()
            end
        end
    end
    local categories=raw_tables().reaction_categories
    for i=#categories-1,0,-1 do
        local entry=categories[i]
        if design.actions[entry.id] and s.defs[entry.id]==entry then
            s.defs[entry.id]=nil
            categories:erase(i)
            entry:delete()
        end
    end
end

function reset()
    local s=session
    session=nil
    if not s or not dfhack.isWorldLoaded() then return end
    remove_design(s)
    local create=adventure().create
    if s.defs[create.current_reaction_category] then create.open=false;create.current_reaction_category='' end
    if #create.reaction_list==#create.reaction_category then
        for i=#create.reaction_category-1,0,-1 do
            local token=create.reaction_category[i]
            if token and s.defs[token.value] and not create.reaction_list[i] then
                create.reaction_category:erase(i)
                create.reaction_list:erase(i)
                token:delete()
            end
        end
    end
    local categories=raw_tables().reaction_categories
    for i=#categories-1,0,-1 do
        local entry=categories[i]
        if s.defs[entry.id]==entry then
            categories:erase(i)
            entry:delete()
        end
    end
end

local function append(create,raw,category)
    local token=df.new('string')
    token.value=category or ''
    create.reaction_list:insert('#',raw)
    create.reaction_category:insert('#',token)
end

local function define(s,parent,name,description)
    s.serial=s.serial+1
    local id=prefix..s.serial
    local entry=df.reaction_category:new()
    entry.id,entry.name,entry.description,entry.parent,entry.key=id,name,description,parent,df.interface_key.NONE
    raw_tables().reaction_categories:insert('#',entry)
    s.defs[id]=entry
    return id
end

local function native_category(label,preferred)
    local matching_name
    for _,entry in ipairs(raw_tables().reaction_categories) do
        if entry.parent=='' then
            if entry.id==preferred then return entry.id end
            if entry.name:lower()==label:lower() then matching_name=entry.id end
        end
    end
    return matching_name
end

local function available_entries(adv,b)
    local ready,reason=rules.reload()
    if not ready then return nil,reason end
    local raw_codes,products={},{}
    for _,raw in ipairs(raw_tables().reactions) do
        if raw.flags.ADVENTURE_MODE_ENABLED then
            local recipe=reactions.for_code(raw.code)
            if recipe and reactions.matches_building(recipe,b) then
                raw_codes[raw.code]=true
                local key=builtins.adventure_product_key(recipe)
                if key then products[key]=true end
            end
        end
    end
    local function filter(entries)
        local kept={}
        for _,entry in ipairs(entries) do
            local recipe=entry.recipe
            if recipe then
                if not recipe.rules_issue and not raw_codes[recipe.reaction or ''] and not products[recipe.product_key or ''] then
                    kept[#kept+1]=entry
                end
            else
                local children=filter(entry.entries)
                if #children==1 then kept[#kept+1]=children[1]
                elseif #children>1 then kept[#kept+1]={label=entry.label,entries=children} end
            end
        end
        return kept
    end
    return filter(builtins.menu(adv,b).entries)
end

local function define_page(s,parent,entries,held)
    local page={}
    s.pages[parent]=page
    for _,entry in ipairs(entries) do
        local recipe=entry.recipe
        local name=recipe and recipe.label or entry.label
        local tip={}
        for _,line in ipairs(recipe and recipe.requirements or {}) do tip[#tip+1]=line end
        for _,tool in ipairs(recipe and recipe.rules and recipe.rules.tools or {}) do
            local usable
            for _,item in ipairs(held) do
                if rules.matches_tool(tool,item) then usable=true;break end
            end
            local name=rules.tool_label(tool)
            if usable then tip[#tip+1]=('%s (kept)'):format(name)
            else table.insert(tip,1,('Hold the required workshop tool: %s.'):format(name)) end
        end
        local label=#tip>0 and table.concat(tip,', ') or recipe and recipe.detail or 'Choose a workshop recipe.'
        local id=define(s,parent,name,label)
        page[#page+1]=id
        if recipe then s.recipes[id]={recipe=recipe,page=parent} else define_page(s,id,entry.entries,held) end
    end
end

local function project_page(s,create,page)
    local list=s.pages[page]
    if not list or #create.reaction_list~=#create.reaction_category then return end
    local native,visible={},{}
    for i,token in ipairs(create.reaction_category) do
        local value=token and token.value or ''
        local raw=create.reaction_list[i]
        if value~='' then visible[value]=true end
        if not s.defs[value] then native[#native+1]={index=raw and raw.index,code=raw and raw.code,value=value} end
    end
    s.history[page]={rows=native,scroll=create.scroll_position}
    for _,id in ipairs(list) do
        if not visible[id] then append(create,nil,id) end
    end
end

local function restore(s,chosen,selected)
    local ui=adventure()
    local create=ui.create
    if s~=session or not actor_for(s) or ui.option_list.open or create.open or create.current_reaction_category~=selected
            or create.mode~=df.adventure_interface_create_mode_type.MAIN_LIST then return false end
    local history=s.history[chosen.page]
    if not history or #create.reaction_list~=#create.reaction_category then return false end
    -- DF either keeps the previous rows or rebuilds the selected leaf's
    -- empty category. Only take back a list whose contents we recognize.
    local has_rows=#create.reaction_list>0
    if has_rows then
        local i=0
        for n,token in ipairs(create.reaction_category) do
            local value=token and token.value or ''
            local raw=create.reaction_list[n]
            if not s.defs[value] then
                i=i+1
                local row=history.rows[i]
                if not row or row.value~=value or row.index~=(raw and raw.index) or row.code~=(raw and raw.code) then
                    return false
                end
            end
        end
        if i~=#history.rows then return false end
    end
    local rows={}
    for _,row in ipairs(history.rows) do
        local raw=row.index and raw_tables().reactions[row.index]
        if row.index and (not raw or raw.code~=row.code) then return false end
        rows[#rows+1]={raw=raw,value=row.value}
    end
    if not has_rows then for _,row in ipairs(rows) do append(create,row.raw,row.value) end end
    create.current_reaction_category,create.scroll_position=chosen.page,history.scroll
    create.scrolling,create.open=false,true
    project_page(s,create,chosen.page)
    return true
end

local function design_menu(s,parent)
    return {
        active=function() return s.design~=nil end,
        dismiss=function() remove_design(s) end,
        open=function(rows,heading,back)
            local ui=adventure()
            local create=ui.create
            if s~=session or not actor_for(s) or s.design or ui.option_list.open or create.open or
                    create.current_reaction_category~=parent or
                    create.mode~=df.adventure_interface_create_mode_type.MAIN_LIST then return false end
            local design={parent=parent,actions={},back=back}
            s.design=design
            -- The closed recipe leaf can still hold its parent's rows. DF
            -- owns the strings in this list and the raw reactions are borrowed.
            for i=#create.reaction_category-1,0,-1 do
                local token=create.reaction_category[i]
                create.reaction_category:erase(i)
                if token then token:delete() end
            end
            create.reaction_list:resize(0)
            for _,row in ipairs(rows) do
                local id=define(s,parent,row.text,heading)
                design.actions[id]=row.run
                append(create,nil,id)
            end
            create.scroll_position,create.scrolling,create.open=0,false,true
            return true
        end,
    }
end

local function choose_design(s,action)
    local design=s.design
    if not design or design.closing then return end
    design.closing=true
    adventure().create.open=false
    -- The editor or previous menu opens after the native choice input returns.
    dfhack.timeout(1,'frames',function()
        if s~=session or s.design~=design then return end
        remove_design(s)
        action()
    end)
end

local function sync_design(s,create)
    local design=s.design
    if not design or design.closing then return end
    local selected=create.current_reaction_category
    if design.actions[selected] then choose_design(s,design.actions[selected])
    elseif not create.open or selected~=design.parent then choose_design(s,design.back) end
end

local function stage(s,chosen,selected)
    if s~=session then return end
    local function back()
        s.picking=false
        if not restore(s,chosen,selected) then reset() end
    end
    local adv,b=actor_for(s)
    if not adv then reset();return end
    if #b.jobs>0 then feedback.show('The workshop is busy.');back();return end
    local recipe=chosen.recipe
    local ok,native=pcall(builtins.enqueue,adv,b,recipe)
    if not ok or not native then
        if not ok then dfhack.printerr(native) end
        feedback.show(unavailable)
        back()
        return
    end
    local id=native.id
    local prepared,handle,reason=pcall(jobs.prepare_native_workshop,adv,b,native,recipe.label)
    if not prepared or not handle then
        for _,job in ipairs(b.jobs) do if job.id==id then dfhack.job.removeJob(job);break end end
        if not prepared then dfhack.printerr(handle) end
        feedback.show(reason or unavailable)
        back()
        return
    end
    handle.recipe.held_tools=true
    selection.open(adv,b,handle,back,function()
        if session==s then reset() end
    end,design_menu(s,selected))
end

local function sync()
    local create=adventure().create
    local s=session
    if s and s.picking then sync_design(s,create);return end
    local adv=current_actor()
    if not adv then reset();return end
    local _,b=at_workshop(adv)
    local building=b and #b.jobs==0 and b.id or nil
    if s and (s.actor~=adv.id or s.building~=building) then reset();return end
    local page=create.current_reaction_category
    if s and s.fishing and s.fishing==page and create.mode==df.adventure_interface_create_mode_type.MAIN_LIST then
        create.open=false
        s.picking=true
        local x,y,z=adv.pos.x,adv.pos.y,adv.pos.z
        dfhack.timeout(1,'frames',function()
            if s~=session then return end
            reset()
            local a=current_actor()
            if a and a.id==s.actor and a.pos.x==x and a.pos.y==y and a.pos.z==z and
                    dfhack.gui.matchFocusString('dungeonmode/Default') then work_ui.show_fishing(a) end
        end)
        return
    end
    if not create.open then reset();return end
    if create.mode~=df.adventure_interface_create_mode_type.MAIN_LIST then return end
    if not s then
        local fishing=jobs.fishing_available(adv)
        if not building and not fishing then return end
        s={actor=adv.id,building=building,serial=0,defs={},pages={},recipes={},history={}}
        session=s
        if building then
            local ok,entries,reason=pcall(available_entries,adv,b)
            if not ok then dfhack.printerr(entries)
            elseif not entries then feedback.show(reason)
            elseif #entries>0 then
                local name,description,preferred=stations.category(b)
                local root=native_category(name,preferred)
                if not root then
                    root=define(s,'',name,description)
                    s.pages['']={root}
                end
                define_page(s,root,entries,hands.held_items(adv))
            end
        end
        if fishing then
            s.fishing=define(s,'','Go fishing','Choose a direction to fish from the bank.')
            s.pages['']=s.pages[''] or {}
            table.insert(s.pages[''],s.fishing)
        end
    end
    local selected=s.recipes[page]
    if selected then
        create.open=false
        s.picking=true
        -- Let the native input dispatch finish before the ingredient picker opens.
        dfhack.timeout(1,'frames',function() stage(s,selected,page) end)
        return
    end
    project_page(s,create,page)
end

Crafting=defclass(nil,overlay.OverlayWidget)
Crafting.ATTRS{desc='Workshops in the native Adventure crafting menu',default_enabled=true,
    viewscreens='dungeonmode',frame={w=0,h=0}}
function Crafting:render() reagents.sync();sync() end
function Crafting:onInput(keys)
    if reagents.input(keys) then return true end
    if session and session.design and keys.LEAVESCREEN then
        choose_design(session,session.design.back)
        return true
    end
    return false
end
function Crafting.overlay_ondisable()
    if session and session.picking then selection.reset() end
    reset()
end
