local function vector(items)
    local state={items=items or {}}
    return setmetatable(state,{
        __len=function(self) return #self.items end,
        __index=function(self,key)
            if type(key)=='number' then return self.items[key+1] end
            if key=='insert' then return function(v,_,item) table.insert(v.items,item) end end
            if key=='resize' then return function(v,n) assert(n==0);v.items={} end end
            if key=='erase' then return function(v,index) table.remove(v.items,index+1) end end
        end,
        __ipairs=function(self)
            return function(v,i) i=i+1;local item=v[i];if item then return i,item end end,self,-1
        end,
    })
end

local function button(class,name,subtype)
    return {kind=class,name=name,jobtype=1,mstring='',itemtype=8,subtype=subtype or -1,
        material=-1,matgloss=-1,add_building_location=true,art_specifier=-1,art_specifier_id1=-1,art_specifier_id2=-1,
        list_priority=0,specflag={whole=0},specdata={hist_figure_id=-1},job_item_flag={whole=0},
        tile=function() return 249 end,
        prepare_tool_tip=function(_,box)
            for _,line in ipairs{'Produces:','One finished item','','Requires:','first kind','second kind'} do
                box.text:insert('#',{value=line,delete=function() end})
            end
        end,
        delete=function(self) assert(not self.deleted);self.deleted=true end}
end
local function button_type(kind)
    return {is_instance=function(_,value) return value.kind==kind end}
end
local civ={id=20,race=7}
local original=button('otherwise','Unrelated original native UI')
local menu={category=7,material=8,matgloss=9,job=10,color_index=11,current_custom_category_token='old',
    job_item_flag={whole=12},selected=99,current_tool_tip_address=35,
    button=vector{original},press_button=vector{original},filtered_button=vector{original}}
local plot={civ_id=19,group_id=17,site_id=15,race_id=13,main={fortress_entity={id=19}}}
local adv={id=80,civ_id=20,job={},pos={x=7,y=9,z=20}}
local building={id=9,x1=6,x2=8,y1=8,y2=10,z=20,jobs=vector(),contained_items=vector(),
    getType=function() return 1 end,getSubtype=function() return 2 end,getCustomType=function() return -1 end}
local function filter(kind,count)
    return {item_type=kind,item_subtype=-1,mat_type=-1,mat_index=-1,quantity=count,
        flags1={},flags2={},min_dimension=-1,metal_ore=-1,has_tool_use=-1,reagent_index=-1}
end
local called,cleared=0,0
local function clone_button()
    local b=button('new','')
    function b:press()
        assert(plot.civ_id==20 and self.bd==building and not self.show_help_instead)
        local job={job_type=self.jobtype,flags={},pos={assign=function(self,p) self.value=p end},items={},
            job_items={elements=vector{filter(2,1),filter(3,3)}}}
        building.jobs:insert('#',job)
    end
    return b
end
local thrown_button
local adventure
local configured
function building:fillSidebarMenu()
    assert(plot.civ_id==20 and plot.group_id==21 and plot.site_id==23 and plot.main.fortress_entity==civ)
    assert(menu.button[0]~=original)
    for _,item in ipairs(menu.button) do item:delete() end
    menu.button:resize(0)
    if menu.material==-1 then
        local selector=button('material','Choose steel')
        selector.material,selector.matgloss=0,51
        menu.button:insert('#',selector)
    end
    local b=button('new','Same caption',menu.material==-1 and 4 or 5)
    menu.button:insert('#',b)
    if thrown_button then thrown_button[#thrown_button+1]=b;error('synthetic menu error') end
    if menu.material==-1 then
        local disabled=button('new','No valid location')
        disabled.show_help_instead,disabled.objection=true,'[Select a location]'
        menu.button:insert('#',disabled)
        local missing=button('new','Needs materials')
        missing.show_help_instead,missing.objection=true,'[Requires ore, fuel]'
        menu.button:insert('#',missing)
    end
end

local env=setmetatable({},{__index=_G})
env.df={building_type={Workshop=1,Furnace=2},item_type={BAR=5,BOOK=11,attrs={[2]={caption='first kind'},[3]={caption='second kind'}}},
    workshop_type={[2]='Carpenters'},
    curses_text_boxst={new=function() return {text=vector(),delete=function(self) assert(#self.text==0) end} end},
    historical_entity={find=function(id) if id==20 then return civ end end},interface_category_building={NONE=-1,SELECT_MEMORIAL_UNIT=7},
    interface_button_building_new_jobst=button_type('new'),interface_button_building_material_selectorst=button_type('material'),
    interface_button_building_category_selectorst=button_type('category'),interface_button_building_color_selectorst=button_type('color'),
    global={plotinfo=plot,game={main_interface={building=menu}}},job_type={CustomReaction=2,attrs={[1]={item=8}}},
    job_type_class={Gathering=2,Improvement=3},job_role_type={Reagent=14},job_item_vector_id={ANY_MELT_DESIGNATED=20},
    building_item_role_type={TEMP=1},builtin_mats={COAL=7}}
env.df.interface_button_building_new_jobst.new=clone_button
env.dfhack={items={getOwner=function(item) return item.owner end,getContainer=function() end,getSubtypeCount=function() return -1 end,
    moveToGround=function(item,p) item.grounded=p;return true end},
    job={isSuitableItem=function(filter,kind) return filter.item_type==kind end,
        isSuitableMaterial=function() return true end,
        attachJobItem=function(native,item,_,slot)
            if item.attach_error then return false end
            called=called+1;native.items[#native.items+1]={item=item,slot=slot};item.flags.in_job=true;return true
        end,
        removeJob=function(native)
            local index
            for i,job in ipairs(building.jobs) do if job==native then index=i;break end end
            assert(index)
            for _,entry in ipairs(native.items) do entry.item.flags.in_job=false end
            building.jobs:erase(index);cleared=cleared+1;return true
        end,
        addWorker=function(native,unit) unit.job.current_job=native;return true end},
    maps={getTileBlock=function() return {items={}} end},
}
env.require=function() return {call_with_string=function(obj) return obj.name end} end
local modules={}
env.reqscript=function(path)
    local name=path:match('[^/]+$')
    if name=='components' then return {enabled=function()return false end} end
    if name=='hands' then return {held_items=function(actor) return actor.held or {} end} end
    if name=='books' then error('The arts component is absent.') end
    if name=='written_items' or name=='workshop_book_recipes' then
        if not modules[name] then
            local module=setmetatable({},{__index=env})
            assert(loadfile('scripts/internal/resident-contracts/'..name..'.lua','t',module))()
            modules[name]=module
        end
        return modules[name]
    end
    if path=='internal/resident-contracts/workshop_allocation' then
        local module=setmetatable({},{__index=_G})
        assert(loadfile('scripts/internal/resident-contracts/workshop_allocation.lua','t',module))()
        return module
    end
    if path:match('/workshop_reactions$') then return {for_code=function(code)
        if adventure and adventure.code==code then return adventure end
    end,material_kind=function(kind) return kind==2 and 'wood' end} end
    if path:match('/workshop_rules$') then return {
        for_recipe=function() return configured end,
        matches_tool=function(tool,item) return tool=='EDGE' and item.sharp end,
        tool_label=function() return 'Edged item' end,
    } end
    if name=='workshop_artwork' then return {profile=function() end} end
    if path:match('/apiary_workshops$') then
        return {input_name=function() end,products=function()end,container_product=function()end}
    end
    if name=='world_sites' then return {local_site=function() return {id=23,civ_id=20,cur_owner_id=21} end} end
    assert(name=='workshop_yield',path)
    return {}
end
assert(loadfile('scripts/internal/resident-contracts/workshop_builtins.lua','t',env))()

local function restored()
    assert(plot.civ_id==19 and plot.group_id==17 and plot.site_id==15 and plot.race_id==13 and plot.main.fortress_entity.id==19)
    assert(menu.category==7 and menu.material==8 and menu.matgloss==9 and menu.job==10 and menu.color_index==11
        and menu.current_custom_category_token=='old' and menu.job_item_flag.whole==12
        and menu.selected==99 and menu.current_tool_tip_address==35)
    assert(menu.button[0]==original and menu.press_button[0]==original and menu.filtered_button[0]==original and not original.deleted)
end
local variants=env.list(adv,building)
assert(#variants==3 and variants[1].label==variants[3].label and variants[1].id~=variants[3].id)
assert(variants[2].label=='Needs materials')
restored()
thrown_button={}
assert(not pcall(env.list,adv,building) and thrown_button[1].deleted)
restored()
thrown_button=nil

local function item(id,kind,dimension,subtype)
    return {id=id,flags={},specific_refs={},getType=function() return kind end,
        getSubtype=function() return subtype or -1 end,getTotalDimension=function() return dimension end,
        getActualMaterial=function() return 0 end,getActualMaterialIndex=function() return 1 end}
end
local a,b,c=item(71,2,1),item(72,3,2),item(73,3,1)
local recipes,materials=variants[1],{a,b,c}
local picks={{slot=0,id=a.id},{slot=1,id=b.id}}
local plan=env.plan(adv,building,recipes,materials,picks)
assert(plan.remaining==1 and plan.slot==1 and #plan.options==1 and plan.options[1]==c and #building.jobs==0)
picks[#picks+1]={slot=1,id=b.id}
assert(env.plan(adv,building,recipes,materials,picks).reason and #building.jobs==0)
picks[#picks].id=c.id
assert(env.plan(adv,building,recipes,materials,picks).complete and #building.jobs==0)
restored()

c.attach_error=true
assert(not pcall(env.start,adv,building,recipes,materials,picks,adv.pos))
assert(#building.jobs==0 and not a.flags.in_job and not b.flags.in_job and not c.flags.in_job)
c.attach_error=nil
local native=env.start(adv,building,recipes,materials,picks,adv.pos)
assert(native.flags.special and native.flags.working and adv.job.current_job==native and called==5 and cleared==4)
assert(native.items[1].slot==0 and native.items[2].slot==1 and native.items[3].slot==1)
restored()

local old,output,unrelated=item(99,8,1,4),item(100,8,1,4),item(101,8,1,5)
for _,it in ipairs{old,output,unrelated} do building.contained_items:insert('#',{use_mode=1,item=it}) end
assert(env.finish(recipes,{builtin_first=100},building,adv.pos))
assert(output.grounded==adv.pos and not old.grounded and not unrelated.grounded)
assert(env.dfhack.job.removeJob(native))
local catalog=env.menu(adv,building)
assert(#catalog.entries==3 and #catalog.recipes==3)
local group=catalog.entries[1]
assert(group.label=='Choose steel' and #group.entries==1 and group.entries[1].recipe.button.subtype==5)
assert(catalog.entries[2].recipe.button.subtype==4 and catalog.entries[2].recipe.glyph==249)
local tooltip=env.requirements(adv,building,catalog.entries[2].recipe)
assert(tooltip[1]=='1 x first kind' and tooltip[2]=='3 x second kind' and #building.jobs==0)
local peer={id=17,items={}}
building.jobs:insert('#',peer)
assert(env.available(adv,building,recipes,materials))
assert(not env.available(adv,building,recipes,{a,b}))
assert(env.available(adv,building,recipes,{a,b},{{worker=adv,items=materials}}))
assert(not env.available(adv,building,recipes,{a,b},{{worker=adv,items={c}}}))
assert(#building.jobs==1 and building.jobs[0]==peer)
restored()
print('Native workshop groups, material tooltips, variants, job cleanup, context restoration and output filtering passed.')

env.df.workshop_type={[2]='Carpenters'}
env.dfhack.items.getSubtypeCount=function() return -1 end
env.df.reaction_product_itemst={is_instance=function() return true end}
env.df.reaction_reagent_itemst={is_instance=function() return true end}
local original_bed=button('new','Make bed')
local log,edge=item(200,2,1),item(201,5,1)
edge.sharp=true
local raw={code='MAKE WOODEN BED',index=0,products=vector{{item_type=8,item_subtype=-1,
    flags={GET_MATERIAL_SAME=true},get_material={reagent_code='LOG'}}},reagents=vector{
    {code='LOG',item_type=2,name='Logs',matchesRoot=function(_,i) return i:getType()==2 end},
    {code='tool',name='Edged tool',flags={PRESERVE_REAGENT=true},flags3={edged=true},
        matchesRoot=function(_,i) return i.sharp end},
}}
env.df.global.world={raws={reactions={reactions=vector{raw}}}}
adventure={code=raw.code,index=raw.index}
assert(env.adventure_product_key(adventure)==env.button_product_key(original_bed,building))
original_bed.job_item_flag.leather=true
assert(env.adventure_product_key(adventure)~=env.button_product_key(original_bed,building))
env.dfhack.items.getSubtypeCount=function() return 2 end
assert(env.adventure_product_key(adventure)~=env.button_product_key(button('new','Make bed',1),building))

local logs,tool=filter(2,1),filter(-1,1)
logs.reagent_index,tool.reagent_index=0,1
local reaction_job={job_type=env.df.job_type.CustomReaction,reaction_name=raw.code,
    job_items={elements=vector{logs,tool}}}
assert(env.native_plan(reaction_job,adv,{log,edge},{},true))
local held_recipe={held_tools=true}
log.flags.on_ground=true
local missing=env.native_plan(reaction_job,adv,{log,edge},{},false,held_recipe)
assert(missing.reason=='Hold the required workshop tool: Edged tool.')
adv.held={edge}
assert(env.native_plan(reaction_job,adv,{log,edge},{},true,held_recipe),
    'a ground material remains usable with the required tool in hand')
assert(env.native_plan(reaction_job,adv,{log,edge},{},true,held_recipe,true),
    'a workshop can reserve consumables without assigning the hand tool')
adv.held=nil
log.flags.on_ground=false
edge.flags.forbid=true
assert(not env.native_plan(reaction_job,adv,{log,edge},{},true))
edge.flags.forbid=false
log.sharp=true
assert(not env.native_plan(reaction_job,adv,{log},{},true))
local need_edge=env.native_plan(reaction_job,adv,{log,edge},{{slot=0,id=log.id}})
assert(need_edge.slot==1 and need_edge.name=='Edged tool' and #need_edge.options==1 and need_edge.options[1]==edge)
log.sharp=false
local missing_edge=env.native_plan(reaction_job,adv,{log},{})
assert(missing_edge.tool and missing_edge.reason=='Missing workshop tool: Edged tool.')
assert(env.native_plan(reaction_job,adv,{log},{{slot=0,id=log.id}},false,nil,true).complete)
assert(env.is_workshop_tool(reaction_job,1) and not env.is_workshop_tool(reaction_job,0))
print('Native workshop adventure reactions: product matching and distinct raw-validated reagents passed.')

configured={tools={'EDGE'},materials={['1']={count=2,material='PLANT_MAT:OAK:WOOD'}}}
env.dfhack.matinfo={find=function(token)
    if token=='PLANT_MAT:OAK:WOOD' then return {type=0,index=1,toString=function() return 'oak wood' end} end
end}
env.dfhack.items.getContainer=function(it) return it.container end
local oak,other,coal=item(220,2,3),item(221,2,2),item(222,3,3)
oak.sharp=true
oak.getStackSize=function(self) return self.stack end
oak.stack=3
other.getActualMaterialIndex=function() return 2 end
local split
function oak:splitStack(count)
    self.stack=self.stack-count
    split=item(223,2,count)
    split.getStackSize=function() return count end
    split.categorize=function() end
    return split
end
local bag=item(225,12,1)
edge.container=bag
env.df.item={find=function(id)
    if id==edge.id then return edge end
    if split and id==split.id then return split end
end}
env.dfhack.items.remove=function(it) it.flags.removed=true;return true end
local recipe=env.button_recipe(original_bed,building)
assert(recipe.rules==configured)
local requirement=env.requirements(adv,building,recipe)
assert(requirement[1]=='2 x oak wood first kind' and requirement[2]=='3 x second kind'
    and requirement[3]=='Edged item (kept)')
assert(not env.available(adv,building,recipe,{oak,coal})) -- The same stack cannot supply the tool.
assert(not env.available(adv,building,recipe,{other,coal,edge})) -- Only the defined material can fill slot 1.
bag.flags.forbid=true
assert(not env.available(adv,building,recipe,{oak,coal,edge}))
bag.flags.forbid=false
local inputs={oak,coal,edge}
assert(env.available(adv,building,recipe,inputs))
local selected={{slot=0,id=oak.id},{slot=1,id=coal.id}}
local picker=env.plan(adv,building,recipe,inputs,selected)
assert(picker.slot==2 and picker.tool=='EDGE' and #picker.options==1 and picker.options[1]==edge)
selected[3]={slot=2,id=edge.id}
local splits={}
local custom,attachment=env.start(adv,building,recipe,inputs,selected,adv.pos,splits)
assert(#custom.items==2 and custom.items[1].item==split and #splits==1 and oak.stack==1)
assert(custom.job_items.elements[0].quantity==2 and custom.job_items.elements[1].quantity==3)
assert(edge.flags.in_job and env.tools_available(adv,inputs,attachment))
assert(not env.tools_available(adv,{oak,coal},attachment))
bag.flags.forbid=true
assert(not env.tools_available(adv,inputs,attachment))
bag.flags.forbid=false
env.release_attachment(custom,attachment)
assert(custom.job_items.elements[0].quantity==1 and not edge.flags.in_job)
assert(not env.settle_inputs(attachment) and not split.flags.removed)
assert(env.dfhack.job.removeJob(custom))
assert(env.settle_inputs(attachment) and split.flags.removed and env.settle_inputs(attachment))
assert(oak.stack==1 and not oak.flags.removed and not edge.flags.removed)
restored()

local indivisible=item(226,2,3)
indivisible.getStackSize=function() return 2 end
local precise=env.button_recipe(original_bed,building)
precise.rules={materials={['1']=1}}
assert(not env.available(adv,building,precise,{indivisible,coal}))
precise.rules.materials['1']=2
assert(env.available(adv,building,precise,{indivisible,coal}))
precise.rules.materials['7']=1
assert(not env.available(adv,building,precise,{indivisible,coal}))
assert(env.requirements(adv,building,precise)[1]=='Configured workshop material slot 7 is unavailable.')
print('Configured workshop inputs: material, count, nested and exclusive tools, and restored native requirements passed.')

local bind=button('new','Bind book')
bind.jobtype,bind.mstring=env.df.job_type.CustomReaction,'BIND_BOOK'
env.df.improvement_type={PAGES=7}
env.df.reaction_product_item_improvementst=button_type('improvement')
env.df.itemimprovement_pagesst=button_type('pages')
env.df.written_content={find=function(id) if id==81 then return {page_end=16} end end}
env.df.global.world.raws.reactions.reactions:insert('#',{
    code='BIND_BOOK',reagents=vector{{code='QUIRE'}},products=vector{
        {count=1,item_type=11,probability=100},
        {kind='improvement',improvement_type=7,probability=100},
    },
})
local recipe=assert(env.button_recipe(bind,building))
local volume=item(450,11,1)
volume.hasWriting=function() return true end
local pages={kind='pages',count=1,contents={81}}
volume.improvements={pages}
building.contained_items:insert('#',{use_mode=1,item=volume})
local complete,_,outputs=env.finish(recipe,{builtin_first=450},building,adv.pos)
assert(complete and outputs[1]==volume and volume.grounded==adv.pos and pages.count==16)
print('Native book binding still delivers the pages of a book when the arts scripts are absent.')
