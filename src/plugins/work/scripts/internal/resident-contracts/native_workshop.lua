-- Adventure owns one local native building sheet at a time.
--@ module=true
local gui=require('gui')
local overlay=require('plugins.overlay')
local widgets=require('gui.widgets')
local jobs=reqscript('internal/resident-contracts/fort_jobs')
local builtins=reqscript('internal/resident-contracts/workshop_builtins')
local reactions=reqscript('internal/resident-contracts/workshop_reactions')
local rules=reqscript('internal/resident-contracts/workshop_rules')
local sites=reqscript('internal/resident-contracts/world_sites')
local feedback=reqscript('internal/resident-contracts/feedback')
local entry_fields={'open','context','active_sheet','active_id','viewing_bldid','viewing_x','viewing_y','viewing_z',
    'active_sub_tab','scroll_position','scrolling','scroll_position_building_job','scrolling_building_job',
    'building_job_filter_str','entering_building_job_filter'}
local menu_fields={'category','material','matgloss','job','color_index','current_custom_category_token',
    'selected','current_tool_tip_address'}
local button_vectors={'button','press_button','filtered_button'}
local civ_fields={'civ_id','group_id','site_id','race_id'}
local session,filter_enabled,replaying,material_picker
local sync_editor

local function interface()
    local ui=df.global.game.main_interface
    return ui.view_sheets,ui.building,ui.unit_selector
end

local function copy_fields(source,fields)
    local values={}
    for _,key in ipairs(fields) do values[key]=source[key] end
    return values
end

local function restore_fields(target,fields,values)
    for _,key in ipairs(fields) do target[key]=values[key] end
end

local function values(vector)
    local result={}
    for _,value in ipairs(vector) do result[#result+1]=value end
    return result
end

local function replace(vector,list)
    vector:resize(0)
    for _,value in ipairs(list) do vector:insert('#',value) end
end

local function same_list(a,b)
    if #a~=#b then return false end
    for i,value in ipairs(a) do if value~=b[i] then return false end end
    return true
end

-- DF owns the strings in the native workshop hover card. Keep existing
-- allocations where possible and hand any additional lines back to DF.
local function tip_lines(box)
    local lines={}
    for _,line in ipairs(box.text) do lines[#lines+1]=line.value end
    return lines
end

local function set_tip_lines(box,lines)
    local text=box.text
    for i,line in ipairs(lines) do
        if i<=#text then text[i-1].value=line
        else
            local value=df.new('string')
            value.value=line
            text:insert('#',value)
        end
    end
    for i=#text-1,#lines,-1 do
        local value=text[i]
        text:erase(i)
        value:delete()
    end
end

local function is_workshop(building)
    local kind=building and building:getType()
    return kind==df.building_type.Workshop or kind==df.building_type.Furnace
end

local function tracked(s)
    local sheet=interface()
    return sheet.active_sheet==df.view_sheet_type.BUILDING and sheet.active_id==s.building
        and sheet.viewing_bldid==s.building
end

local function context(s)
    local actor=dfhack.world.getAdventurer()
    local building=df.building.find(s.building)
    if actor and actor.id==s.actor and is_workshop(building)
        and dfhack.buildings.findAtTile(actor.pos)==building then return actor,building end
end

local function matches_job(job,expected)
    return job.job_type==expected.jobtype
        and (job.job_type~=df.job_type.CustomReaction or job.reaction_name==expected.mstring)
        and (expected.subtype<0 or job.item_subtype==expected.subtype)
        and (expected.material<0 or job.mat_type==expected.material)
        and (expected.matgloss<0 or job.mat_index==expected.matgloss)
end

local function stop_editor(s)
    local editor=s.editor
    s.editor=nil
    if editor and editor:isActive() then editor:dismiss() end
end

local function close_worker_selector(s,workers)
    if workers.flag.VISIBILITY_ACTIVE and workers.context==df.unit_selector_context_type.WORKER_ASSIGNMENT
            and workers.bld_id==s.building then
        workers.flag.VISIBILITY_ACTIVE=false
        workers.context,workers.bld_id=s.worker_context,s.worker_building
    end
end

local function close(finish_search_input)
    local s=session
    session=nil
    if not s then return end
    -- Let the outgoing search screen absorb the rest of the native click
    -- before the map regains input. Its next idle callback dismisses it.
    if not finish_search_input then stop_editor(s) end
    if not dfhack.isMapLoaded() then return end
    local sheet,menu,workers=interface()
    -- The worker picker can outlive its building sheet and keep map focus.
    close_worker_selector(s,workers)
    if tracked(s) or not sheet.open then
        sheet.open=false
        local owned=values(menu.button)
        for _,key in ipairs(button_vectors) do replace(menu[key],s.buttons[key]) end
        for _,button in ipairs(owned) do button:delete() end
        restore_fields(menu,menu_fields,s.menu)
        if s.old_tip then set_tip_lines(menu.current_tool_tip,s.old_tip) end
        menu.job_item_flag.whole=s.material_flags
        replace(sheet.tab,s.tabs)
        replace(sheet.tab_id,s.tab_ids)
        restore_fields(sheet,entry_fields,s.sheet)
    end
    local plot=df.global.plotinfo
    for _,key in ipairs(civ_fields) do
        if plot[key]==s.civ[key] then plot[key]=s.old_civ[key] end
    end
    if plot.main.fortress_entity==s.entity then plot.main.fortress_entity=s.old_entity end
end

function reset()
    close()
    filter_enabled=nil
end

function is_open()
    return session~=nil and dfhack.isMapLoaded() and tracked(session) and interface().open
end

local function watch(s)
    dfhack.timeout(1,'frames',function()
        if session~=s then return end
        update()
        if session==s then watch(s) end
    end)
end

function open(adv,building)
    local config=overlay.get_state().config['resident-contracts.workshop']
    if not config or not config.enabled then return end
    if not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() or not adv or not is_workshop(building)
        or dfhack.buildings.findAtTile(adv.pos)~=building then return end
    if session then close() end
    local sheet,menu,workers=interface()
    if sheet.open or workers.flag.VISIBILITY_ACTIVE then return end
    local loaded,reason=rules.reload()
    if not loaded then return nil,reason end
    local site=sites.local_site(adv)
    local entity=site and df.historical_entity.find(site.civ_id) or df.historical_entity.find(adv.civ_id)
    if not entity then return end
    local plot=df.global.plotinfo
    local civ={civ_id=entity.id,group_id=site and site.cur_owner_id or -1,
        site_id=site and site.id or -1,race_id=entity.race}
    local s={actor=adv.id,building=building.id,entity=entity,old_entity=plot.main.fortress_entity,
        civ=civ,old_civ=copy_fields(plot,civ_fields),sheet=copy_fields(sheet,entry_fields),
        tabs=values(sheet.tab),tab_ids=values(sheet.tab_id),menu=copy_fields(menu,menu_fields),
        material_flags=menu.job_item_flag.whole,buttons={},worker_context=workers.context,worker_building=workers.bld_id}
    local has_buttons=#menu.button>0
    local blocks=rules.for_recipe({button={jobtype=df.job_type.ConstructBlocks}},building)
    local batch=blocks and blocks.output_count
    if batch and batch<=100 and batch~=4 then s.block_count=batch end
    if menu.current_tool_tip then s.old_tip=tip_lines(menu.current_tool_tip) end
    for _,key in ipairs(button_vectors) do
        if has_buttons then
            local ok,snapshot=pcall(values,menu[key])
            if not ok then return end
            s.buttons[key]=snapshot
        else s.buttons[key]={} end
    end
    for _,key in ipairs(button_vectors) do menu[key]:resize(0) end
    restore_fields(plot,civ_fields,civ)
    plot.main.fortress_entity=entity
    menu.category,menu.material,menu.matgloss,menu.job,menu.color_index=df.interface_category_building.NONE,-1,-1,-1,-1
    menu.current_custom_category_token,menu.current_tool_tip_address,menu.selected='',0,0
    menu.job_item_flag.whole=0
    local kind=df.view_sheet_type.BUILDING
    sheet.context=df.view_sheets_context_type.REGULAR_PLAY
    sheet.active_sheet,sheet.active_id,sheet.viewing_bldid=kind,building.id,building.id
    sheet.viewing_x,sheet.viewing_y,sheet.viewing_z=building.centerx,building.centery,building.z
    sheet.active_sub_tab,sheet.scroll_position,sheet.scrolling=0,0,false
    sheet.scroll_position_building_job,sheet.scrolling_building_job=0,false
    sheet.building_job_filter_str,sheet.entering_building_job_filter='',false
    replace(sheet.tab,{kind})
    replace(sheet.tab_id,{building.id})
    session=s
    sheet.open=true
    watch(s)
    return true
end

local function selector(sheet,menu)
    return table.concat({menu.category,menu.material,menu.matgloss,menu.job,menu.color_index,
        menu.job_item_flag.whole,menu.current_custom_category_token,sheet.building_job_filter_str},'\0')
end

local function batch_caption(name,count)
    local noun=count and name:match('^[Mm]ake four (.+)$')
    if not noun then return name end
    if count==1 then noun=noun:gsub('blocks$','block') end
    return ('Make %d %s'):format(count,noun)
end

local function master_index(menu)
    local buttons,indices,signatures=values(menu.button),{},{}
    for index,button in ipairs(buttons) do
        local address=tostring(button)
        indices[address]=index
        if session.block_count and df.interface_button_building_new_jobst:is_instance(button)
                and button.jobtype==df.job_type.ConstructBlocks then
            local original=button.filter_str
            if not original:find(' | ',1,true) then
                local alias=batch_caption(original,session.block_count):lower()
                if alias~=original:lower() then button.filter_str=original..' | '..alias end
            end
        end
        local signature=address..'/'..tostring(button.filter_str)..'/'..tostring(button.alpha_order)
        if df.interface_button_building_new_jobst:is_instance(button) then
            signature=signature..'/'..table.concat({button.jobtype,button.mstring,button.itemtype,button.subtype,
                button.material,button.matgloss,button.specflag.whole,button.specdata.hist_figure_id,
                button.job_item_flag.whole,button.art_specifier,button.art_specifier_id1,button.art_specifier_id2},'/')
        end
        signatures[index]=signature
    end
    local current={}
    for _,button in ipairs(menu.filtered_button) do
        local index=indices[tostring(button)]
        if not index then return end
        current[#current+1]=index
    end
    return buttons,signatures,current
end

local function project_indices(vector,buttons,indices)
    local selected={}
    for _,index in ipairs(indices) do selected[#selected+1]=buttons[index] end
    replace(vector,selected)
end

local function adventure_recipes(s,building)
    if s.recipes then return s.recipes end
    local entries,seen={},{}
    for _,recipe in ipairs(reactions.native_list()) do
        if reactions.matches_building(recipe,building) then
            local key=builtins.adventure_product_key(recipe)
            local identity=key or recipe.code
            if not seen[identity] then
                seen[identity]=true
                entries[#entries+1]={key=key,recipe=recipe}
            end
        end
    end
    s.recipes=entries
    return entries
end

local function reaction_button(building,recipe,original)
    local button=df.interface_button_building_new_jobst:new()
    button.bd,button.jobtype,button.mstring=building,df.job_type.CustomReaction,recipe.code
    button.itemtype,button.subtype,button.material,button.matgloss=-1,-1,-1,-1
    button.specflag.whole,button.specdata.hist_figure_id,button.job_item_flag.whole=0,-1,0
    button.art_specifier,button.art_specifier_id1,button.art_specifier_id2=-1,-1,-1
    button.hotkey,button.flag.whole,button.leave_button=df.interface_key.NONE,0,false
    button.add_building_location,button.show_help_instead=false,false
    button.alpha_order=original and original.alpha_order or 0
    button.list_priority=original and original.list_priority or 0
    local original_text=original and original.filter_str or ''
    button.filter_str=(recipe.label..' '..original_text):lower()
    return button
end

local function merged_indices(indices,replace_with,extra)
    local result,seen={},{}
    for _,index in ipairs(indices) do
        local selected=replace_with[index] or index
        if not seen[selected] then result[#result+1]=selected;seen[selected]=true end
    end
    for _,index in ipairs(extra or {}) do
        if not seen[index] then result[#result+1]=index;seen[index]=true end
    end
    return result
end

local function merge_directory(s,sheet,menu,building,buttons,signatures,indices)
    local recipes=adventure_recipes(s,building)
    if #recipes==0 then return buttons,signatures,indices end
    local previous=s.directory
    if previous and same_list(signatures,previous.signatures) then
        return buttons,signatures,merged_indices(indices,previous.replacements)
    end
    local root=menu.category==df.interface_category_building.NONE and menu.material<0
        and menu.job<0 and menu.current_custom_category_token==''
    local by_key,by_code,index_by_button,replacements,added,visible={}, {}, {}, {}, {}, {}
    for index,button in ipairs(buttons) do
        index_by_button[tostring(button)]=index
        if df.interface_button_building_new_jobst:is_instance(button) then
            if button.jobtype==df.job_type.CustomReaction then by_code[button.mstring]=index end
            local key=builtins.button_product_key(button,building)
            if key then
                by_key[key]=by_key[key] or {}
                table.insert(by_key[key],index)
            end
        end
    end
    for _,entry in ipairs(recipes) do
        local recipe,duplicates=entry.recipe,by_key[entry.key]
        local index=by_code[recipe.code]
        if not index and (duplicates or root) then
            local original=duplicates and buttons[duplicates[1]]
            local button=reaction_button(building,recipe,original)
            menu.button:insert('#',button)
            index=#buttons+1
            buttons[index]=button
            added[#added+1]=index
            local query=sheet.building_job_filter_str:lower()
            if button.filter_str:find(query,1,true) then visible[#visible+1]=index end
        end
        if index and duplicates then
            for _,duplicate in ipairs(duplicates) do replacements[duplicate]=index end
        end
    end
    local press={}
    for _,button in ipairs(menu.press_button) do
        local index=index_by_button[tostring(button)]
        if index then press[#press+1]=index end
    end
    project_indices(menu.press_button,buttons,merged_indices(press,replacements,added))
    buttons,signatures=master_index(menu)
    s.directory={signatures=signatures,replacements=replacements}
    return buttons,signatures,merged_indices(indices,replacements,visible)
end

local function project(s,adv,building)
    local sheet,menu=interface()
    local previous=s.projection
    if #menu.button==0 then s.projection,s.directory=nil,nil;return end
    if not filter_enabled and not previous and not s.block_count and #adventure_recipes(s,building)==0 then return end
    local buttons,signatures,indices=master_index(menu)
    if not buttons then s.projection=nil;return end
    if sheet.active_sub_tab==0 then
        local unmerged=indices
        buttons,signatures,indices=merge_directory(s,sheet,menu,building,buttons,signatures,indices)
        if not same_list(indices,unmerged) then
            project_indices(menu.filtered_button,buttons,indices)
        end
    end
    local current=selector(sheet,menu)
    local projected=previous and previous.selector==current and same_list(signatures,previous.signatures)
        and same_list(indices,previous.shown)
    if not filter_enabled or sheet.active_sub_tab~=0 then
        if projected then project_indices(menu.filtered_button,buttons,previous.raw) end
        s.projection=nil
        return
    end
    local supply=jobs.native_workshop_material_signature(adv,building)..'/'..#building.jobs
    if not s.material_filter or supply~=s.supply then
        s.supply=supply
        s.material_filter=jobs.native_workshop_filter(adv,building)
    elseif projected then return end
    local raw,shown=projected and previous.raw or indices,{}
    local old_top=sheet.scroll_position_building_job
    if projected then
        local first=previous.shown[old_top+1]
        for position,index in ipairs(raw) do if index==first then old_top=position-1;break end end
    end
    local new_top=0
    for position,index in ipairs(raw) do
        local button=buttons[index]
        if not df.interface_button_building_new_jobst:is_instance(button) or s.material_filter(button) then
            if position<=old_top then new_top=new_top+1 end
            shown[#shown+1]=index
        end
    end
    project_indices(menu.filtered_button,buttons,shown)
    s.projection={selector=current,signatures=signatures,raw=raw,shown=shown}
    local max=math.max(0,#shown-1)
    sheet.scroll_position_building_job=math.min(new_top,max)
    menu.selected=math.min(menu.selected,max)
    if #shown<#raw then menu.current_tool_tip_address=0 end
end

local function receipt(building,buttons)
    local before={}
    for _,job in ipairs(building.jobs) do before[job.id]=true end
    local expected={}
    local utils=require('utils')
    for _,button in ipairs(buttons) do
        if df.interface_button_building_new_jobst:is_instance(button) then
            local choice=copy_fields(button,{'jobtype','mstring','subtype','material','matgloss'})
            choice.label=utils.call_with_string(button,'text')
            if session and button.jobtype==df.job_type.ConstructBlocks then
                choice.label=batch_caption(choice.label,session.block_count)
            end
            expected[#expected+1]=choice
        end
    end
    return {before=before,expected=expected,first_id=df.global.job_next_id}
end

local function added_jobs(building,pick)
    local added,label={},nil
    for _,job in ipairs(building.jobs) do
        if job.id>=pick.first_id and not pick.before[job.id] then
            for _,choice in ipairs(pick.expected) do
                if matches_job(job,choice) then added[#added+1]=job;label=choice.label;break end
            end
        end
    end
    return added,label
end

local function select_job(building,buttons,keys)
    local pick=receipt(building,buttons)
    local candidate=#buttons==1 and buttons[1]
    local stock_help=candidate and candidate.show_help_instead and candidate.objection:match('^%[Requires .+%]$')
    if stock_help then candidate.show_help_instead=false end
    replaying=true
    local ok,message=pcall(gui.simulateInput,dfhack.gui.getCurViewscreen(true),keys)
    replaying=false
    if stock_help then
        local _,menu=interface()
        for _,button in ipairs(menu.button) do
            if button==candidate then button.show_help_instead=true;break end
        end
    end
    if not ok then dfhack.printerr(message);return {} end
    return added_jobs(building,pick)
end

local function take_job(adv,building,added,label)
    if #added==0 then return end
    if #added~=1 then
        feedback.show('Several workshop jobs were added. Choose a single task again.')
        return true
    end
    local native=added[1]
    local id=native.id
    local ok,handle,reason=pcall(jobs.prepare_native_workshop,adv,building,native,label)
    close(true)
    if not ok or not handle then
        if not ok then dfhack.printerr(handle) end
        for _,remaining in ipairs(building.jobs) do
            if remaining.id==id then dfhack.job.removeJob(remaining);break end
        end
        feedback.show(reason or 'The native workshop job is unavailable.')
        return true
    end
    material_picker=reqscript('internal/resident-contracts/workshop_selection')
    material_picker.open(adv,building,handle)
    return true
end

local function update_tip(s,actor,building,menu)
    local address=menu.current_tool_tip_address
    if not address or address==0 or #menu.button==0 then s.tip=nil;return end
    local box=menu.current_tool_tip
    if not box or #box.text==0 then return end
    local lines=tip_lines(box)
    if s.tip and s.tip.address==address and same_list(lines,s.tip.lines) then return end
    s.tip={address=address,lines=lines}
    local button
    for _,candidate in ipairs(menu.filtered_button) do
        local _,addr=df.sizeof(candidate)
        if addr==address then button=candidate;break end
    end
    if not button then return end
    local recipe=builtins.button_recipe(button,building)
    if not recipe or not recipe.rules then return end
    local required
    for i,line in ipairs(lines) do if line=='Requires:' then required=i;break end end
    if not required then return end
    -- Cache plain strings only. DF can rebuild and free the button vectors
    -- whenever search, the current category or the selected workshop changes.
    s.requirements=s.requirements or {}
    local effective=s.requirements[recipe.id]
    if not effective then
        recipe.requirements={}
        for i=required+1,#lines do recipe.requirements[#recipe.requirements+1]=lines[i] end
        if recipe.rules_issue then
            effective={recipe.rules_issue}
        elseif next(recipe.rules.materials) then
            effective=builtins.requirements(actor,building,recipe)
        else
            effective=recipe.requirements
            for _,tool in ipairs(recipe.rules.tools) do
                effective[#effective+1]=rules.tool_label(tool)..' (kept)'
            end
        end
        s.requirements[recipe.id]=effective
    end
    local card={}
    for i=1,required do card[i]=lines[i] end
    if not recipe.rules_issue and recipe.rules.output_count and card[1]=='Produces:' and card[2] then
        card[2]=('%d %s'):format(recipe.rules.output_count,card[2]:gsub('^%d+%s+[xX]%s+',''))
    end
    for _,line in ipairs(effective) do
        local description=line:gsub('^(%d+) x ','%1 ')
        for _,row in ipairs(description:wrap(29,{return_as_table=true})) do card[#card+1]=row end
    end
    set_tip_lines(box,card)
    s.tip.lines=card
end

function update()
    local s=session
    if not s then return end
    if not dfhack.isMapLoaded() then session=nil;return end
    local actor,building=context(s)
    if not actor or not is_open() then close();return end
    local sheet,menu,workers=interface()
    close_worker_selector(s,workers)
    if sheet.active_sub_tab==2 then sheet.active_sub_tab=0 end
    if s.search_pick and #menu.button==0 then
        local pick=s.search_pick
        s.search_pick=nil
        local added,label=added_jobs(building,pick)
        if take_job(actor,building,added,label) then return true end
    end
    project(s,actor,building)
    if sheet.active_sub_tab==0 then update_tip(s,actor,building,menu) end
    -- Native text editing can finish a mouse selection before the overlay
    -- receives input. Keep only the displayed choices' value signatures.
    if sheet.active_sub_tab==0 and sheet.entering_building_job_filter and #menu.button>0 then
        s.search_pick=receipt(building,values(menu.filtered_button))
    elseif not sheet.entering_building_job_filter then
        s.search_pick=nil
    end
    sync_editor(s,sheet.active_sub_tab==0 and sheet.entering_building_job_filter and #menu.button>0)
end

local function graphics_tabs(w,h)
    if not dfhack.screen.inGraphicsMode() then return end
    local g=df.global.gps.graphical_interface
    local a,b=g.texpos_short_tab,g.texpos_short_tab_selected
    local start={[a[0][0]]=true,[b[0][0]]=true}
    local finish={[a[4][0]]=true,[b[4][0]]=true}
    for y=0,math.min(h-2,24) do
        local tabs,left={},nil
        for x=0,w-1 do
            local p=dfhack.screen.readTile(x,y)
            if p and start[p.tile] then left=x
            elseif p and finish[p.tile] and left then
                local last=tabs[#tabs]
                if last and last[2]+1~=left then tabs={} end
                tabs[#tabs+1]={left,x}
                if #tabs==3 and tabs[1][2]-tabs[1][1]==8 and tabs[2][2]-tabs[2][1]==10 and x-left==14 then
                    return {x=left,y=y,last=x,content=tabs[1][1],w=w,h=h}
                end
                left=nil
            end
        end
    end
end

local function locate(w,h)
    local native=graphics_tabs(w,h)
    if native then return native end
    for y=0,math.min(h-1,24) do
        local chars={}
        for x=0,w-1 do
            local p=dfhack.screen.readTile(x,y)
            local ch=p and p.ch or 0
            chars[x+1]=ch>=32 and ch<=126 and string.char(ch) or ' '
        end
        local text=table.concat(chars)
        local tasks,workers,orders=text:find('Tasks',1,true),text:find('Workers',1,true),text:find('Work orders',1,true)
        if tasks and workers and orders and tasks<workers and workers<orders then
            return {x=orders-3,y=y,last=orders+11,content=tasks-3,w=w,h=h}
        end
    end
end

local function layout(s)
    local w,h=dfhack.screen.getWindowSize()
    if not s.layout or s.layout.w~=w or s.layout.h~=h then s.layout=locate(w,h) end
    return s.layout
end

local function toggle(s)
    filter_enabled=not filter_enabled
    if filter_enabled then s.material_filter=nil end
    update()
end

local function toggle_at(rect,x,y)
    return rect and x and y>=rect.y-1 and y<=rect.y+1 and x>=rect.x and x<=math.max(rect.last,rect.x+24)
end

-- The Adventure sheet renders the original editor, but its input loop
-- does not run the fortress textbox's feed. This transparent screen owns
-- committed SDL text during just that edit and leaves rendering to the sheet.
local SearchInput=defclass(nil,gui.Screen)
SearchInput.ATTRS{focus_path='resident-contracts/workshop-search',owner=DEFAULT_NIL}

function SearchInput:onRender()
    self:renderParent()
end

function SearchInput:onDestroy()
    if self.owner.editor==self then self.owner.editor=nil end
    if self.fort then self.fort:delete();self.fort=nil end
end

function SearchInput:feedEditor(key)
    local _,menu=interface()
    if not is_open() or not interface().entering_building_job_filter or #menu.button==0 then return end
    gui.simulateInput(self.fort,key)
    update()
end

function SearchInput:onIdle()
    if session~=self.owner or not is_open() then self:dismiss();return end
    if df.global.enabler.last_text_input[0]~=0 then self:feedEditor() end
end

function SearchInput:onInput(keys)
    local s=self.owner
    if session~=s or not is_open() then return true end
    if keys.LEAVESCREEN or keys.SELECT then
        interface().entering_building_job_filter=false
        stop_editor(s)
    elseif keys.CUSTOM_CTRL_M then
        toggle(s)
    elseif keys.STRING_A000 then
        self:feedEditor('STRING_A000')
    elseif keys._MOUSE_L or keys._MOUSE_R or keys.CONTEXT_SCROLL_UP or keys.CONTEXT_SCROLL_DOWN
        or keys.CONTEXT_SCROLL_PAGEUP or keys.CONTEXT_SCROLL_PAGEDOWN or keys.STANDARDSCROLL_UP or keys.STANDARDSCROLL_DOWN
        or keys.STANDARDSCROLL_PAGEUP or keys.STANDARDSCROLL_PAGEDOWN then
        local x,y=dfhack.screen.getMousePos()
        if keys._MOUSE_L and toggle_at(layout(s),x,y) then toggle(s)
        else self:sendInputToParent(keys);update() end
    elseif df.global.enabler.last_text_input[0]~=0 then
        self:feedEditor()
    end
    return true
end

sync_editor=function(s,editing)
    if not editing then stop_editor(s);return end
    if s.editor or not df.viewscreen_dwarfmodest then return end
    local editor=SearchInput{owner=s}
    editor.fort=df.viewscreen_dwarfmodest:new()
    if not editor.fort then return end
    s.editor=editor
    editor:show()
    -- Request SDL text before the first keystroke, including IME composition.
    editor:feedEditor()
end

Panel=defclass(Panel,overlay.OverlayWidget)
Panel.ATTRS{desc='Adventure workshop task panel',default_enabled=true,fullscreen=true,
    viewscreens={'dungeonmode/Default','dungeonmode/ViewSheets'},frame={l=0,t=0,r=0,b=0}}

function Panel:preUpdateLayout(parent)
    self.frame={l=0,t=0,w=parent.width,h=parent.height}
end

function Panel:init()
    self:addviews{widgets.Panel{view_id='toggle',frame_title='Adventure workshop',visible=false,
        frame_style=false,frame_background=false,frame_inset=0,draggable=false,frame={l=0,t=0,w=25,h=1},
        subviews={widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,t=0,h=1},auto_height=false}}}}
end

local personnel_states={pending='Waiting for a companion',agreed='Preparing to start',walking='Walking to the workshop',
    working='Working at the workshop',blocked='Waiting to work'}

function Panel:show_personnel(s,rect)
    local actor,building=context(s)
    local book=reqscript('resident-contracts').get_book(actor)
    local worker=jobs.workshop_personnel(book,actor,building.id)
    local lines={'No workshop workers.'}
    if worker then
        lines={worker.name and dfhack.utf2df(worker.name),dfhack.utf2df(worker.label),
            personnel_states[worker.state],worker.reason or nil}
        lines[1]=lines[1] or personnel_states.pending
        if worker.state=='pending' then lines[3]=nil end
    end
    local x,y=rect.content+1,rect.y+2
    local width=math.min(57,rect.w-x)
    local pen=dfhack.pen.parse{ch=32,fg=COLOR_WHITE,bg=COLOR_BLACK}
    dfhack.screen.fillRect(pen,x,y,x+width-1,rect.h-5)
    for i,text in ipairs(lines) do
        local row=self.subviews['personnel'..i]
        if not row then
            row=widgets.Panel{view_id='personnel'..i,frame_title='Adventure workshop',frame_style=false,
                frame_inset=0,frame_background=false,draggable=false,frame={l=0,t=0,w=1,h=2},
                subviews={widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,t=0,h=2},auto_height=false}}}
            self:addviews{row}
        end
        self.personnel_labels=i
        row.visible=true
        local top=y+i*2-1
        local label=row.subviews.rc_text
        if row.frame.l~=x+1 or row.frame.t~=top or row.frame.w~=width-2 or label.text_to_wrap~=text then
            row.frame={l=x+1,t=top,w=width-2,h=2}
            label.text_to_wrap=text
            row:updateLayout(self.frame_body)
        end
    end
end

-- DF writes the original quantity into the block button's caption. Relabel
-- just those text cells when the configured batch changes; the button still
-- owns its icon, hover, scroll position, search and input.
function Panel:show_batch_captions(s,rect)
    local sheet,menu=interface()
    local shown=0
    for index=sheet.scroll_position_building_job,#menu.filtered_button-1 do
        local start_y=rect.y+6+3*(index-sheet.scroll_position_building_job)
        if start_y>=rect.h then break end
        local button=menu.filtered_button[index]
        if df.interface_button_building_new_jobst:is_instance(button) and button.jobtype==df.job_type.ConstructBlocks then
            local original=require('utils').call_with_string(button,'text')
            local caption=batch_caption(original,s.block_count)
            if caption~=original then
                for y=start_y-1,math.min(start_y+1,rect.h-1) do
                    local bytes={}
                    for x=rect.content,math.min(rect.content+#original+8,rect.w-1) do
                        local pen=dfhack.screen.readTile(x,y)
                        bytes[#bytes+1]=string.char(pen and pen.ch and pen.ch%256 or 32)
                    end
                    local i=table.concat(bytes):find(original,1,true)
                    if i then
                        local x=rect.content+i-1
                        local first=dfhack.screen.readTile(x,y)
                        local fill=dfhack.screen.readTile(x-1,y)
                        if fill then dfhack.screen.fillRect(fill,x,y,x+#original-1,y) end
                        shown=shown+1
                        local row=self.subviews['batch'..shown]
                        if not row then
                            row=widgets.Panel{view_id='batch'..shown,frame_title='Adventure workshop',frame={l=x,t=y,w=#caption+3,h=1},
                                subviews={widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,t=0,h=1},auto_height=false}}}
                            self:addviews{row}
                        end
                        row.visible=true
                        local label=row.subviews.rc_text
                        if row.frame.l~=x or row.frame.t~=y or label.text_to_wrap~=caption then
                            row.frame={l=x,t=y,w=#caption+3,h=1}
                            label.text_to_wrap=caption
                            row:updateLayout(self.frame_body)
                        end
                        label.text_pen=dfhack.pen.parse{fg=first.fg,bg=first.bg,bold=first.bold}
                        break
                    end
                end
            end
        end
    end
    self.batch_labels=shown
end

function Panel:onRenderBody()
    local widget=self.subviews.toggle
    widget.visible=false
    for i=1,self.batch_labels or 0 do self.subviews['batch'..i].visible=false end
    for i=1,self.personnel_labels or 0 do self.subviews['personnel'..i].visible=false end
    self.batch_labels=0
    self.personnel_labels=0
    update()
    local s=session
    if not s then return end
    local rect=layout(s)
    if not rect then return end
    -- In graphics mode the tab cap starts one row above its text-cell hitbox.
    for y=rect.y-1,rect.y+1 do
        local pen=dfhack.screen.readTile(rect.last+1,y)
        if pen then dfhack.screen.fillRect(pen,rect.x,y,rect.last,y) end
    end
    if interface().active_sub_tab==1 then self:show_personnel(s,rect);return end
    if s.block_count then self:show_batch_captions(s,rect) end
    local label=widget.subviews.rc_text
    local text=filter_enabled and '[x] Materials ready only' or '[ ] Materials ready only'
    if widget.frame.l~=rect.x+1 or widget.frame.t~=rect.y+1 or label.text_to_wrap~=text then
        widget.frame={l=rect.x+1,t=rect.y+1,w=27,h=1}
        label.text_to_wrap=text
        widget:updateLayout(self.frame_body)
    end
    widget.visible=true
end

local function selected_button(sheet,menu,rect,keys)
    if #menu.filtered_button==0 or sheet.entering_building_job_filter and not keys._MOUSE_L then return end
    local index=menu.selected
    if keys._MOUSE_L then
        local x,y=dfhack.screen.getMousePos()
        if not rect or not x or x<rect.content or x>rect.last+32 or y<rect.y+6 then return end
        index=(y-rect.y-6)//3+sheet.scroll_position_building_job
    elseif not keys.SELECT then return end
    if index>=0 and index<#menu.filtered_button then
        local button=menu.filtered_button[index]
        if df.interface_button_building_new_jobst:is_instance(button) then return button end
    end
end

function Panel:onInput(keys)
    if replaying then return false end
    if update() then return true end
    local s=session
    if not s then
        -- The map is exposed for one frame between the native sheet and
        -- reagent selection. A second click here would order the actor to walk.
        return (keys._MOUSE_L or keys.SELECT) and material_picker and material_picker.awaiting_picker() or false
    end
    local sheet,menu=interface()
    if keys.D_ORDERS and not sheet.entering_building_job_filter then return true end
    if (keys.CHANGETAB or keys.SEC_CHANGETAB) and not sheet.entering_building_job_filter then
        sheet.active_sub_tab=sheet.active_sub_tab==0 and 1 or 0
        update()
        return true
    end
    local task_tab=sheet.active_sub_tab==0
    local rect=layout(s)
    if not task_tab then
        if keys.LEAVESCREEN or keys._MOUSE_R then close();return true end
        if keys._MOUSE_L and rect then
            local x,y=dfhack.screen.getMousePos()
            if x and x>=rect.content and x<rect.content+9 and math.abs(y-rect.y)<=1 then
                sheet.active_sub_tab=0
                update()
            end
        end
        -- Personnel is a read-only view. No native worker assignment keys or
        -- clicks reach the underlying building tab.
        return true
    end
    if keys.CUSTOM_CTRL_M then toggle(s);return true end
    if keys._MOUSE_L then
        local x,y=dfhack.screen.getMousePos()
        if toggle_at(rect,x,y) then
            if task_tab then toggle(s) end
            return true
        end
        if task_tab and rect and y==rect.y+4 and #menu.button>0 then
            local _,building=context(s)
            s.search_pick=receipt(building,values(menu.filtered_button))
        end
    end
    local button=task_tab and #menu.button>0 and selected_button(sheet,menu,rect,keys)
    local candidates=button and {button} or {}
    if not rect and keys._MOUSE_L and task_tab and #menu.button>0 then
        for _,candidate in ipairs(menu.filtered_button) do
            if df.interface_button_building_new_jobst:is_instance(candidate) then candidates[#candidates+1]=candidate end
        end
    end
    if #candidates>0 then
        local actor,building=context(s)
        local added,label=select_job(building,candidates,keys)
        take_job(actor,building,added,label)
        return true
    end
    return false
end

Panel.overlay_ondisable=reset
