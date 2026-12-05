local function vector(initial)
    local data=initial or {}
    return setmetatable({resize=function(_,n) assert(n==0);data={} end,erase=function(_,i) table.remove(data,i+1) end,
        insert=function(_,_,v) data[#data+1]=v end}, {
        __len=function() return #data end,
        __index=function(_,k) return data[k+1] end,
        __ipairs=function(self)
            return function(_,i) i=i+1;return data[i+1] and i or nil,data[i+1] end,self,-1
        end,
    })
end
local function refill(v,entries)
    v:resize(0)
    for _,entry in ipairs(entries) do v:insert('#',entry) end
end
local adventure,overlay_enabled=true,true
local old={id=61,job_type=9}
local function shop(id)
    return {id=id,centerx=4,centery=5,z=6,jobs=vector{id==12 and old or nil},getType=function() return 1 end}
end
local first,second=shop(12),shop(13)
local standing=first
local actor={id=8,civ_id=2,pos={x=4,y=5,z=6}}
local civ={id=2,race=9}
local plot={civ_id=0,group_id=0,site_id=0,race_id=0,main={}}
local sheet={open=false,tab=vector{1},tab_id=vector{20},active_id=20,building_job_filter_str='old'}
local menu={button=vector(),press_button=vector(),filtered_button=vector(),job_item_flag={whole=1}}
local workers={flag={VISIBILITY_ACTIVE=false},context=0,bld_id=-1}
local game={main_interface={view_sheets=sheet,building=menu,unit_selector=workers}}
local function button(kind,label,subtype)
    return {jobtype=kind,mstring='',itemtype=4,subtype=subtype,material=-1,matgloss=-1,filter_str=label,
        specflag={whole=0},specdata={hist_figure_id=-1},job_item_flag={whole=0},art_specifier=-1,
        art_specifier_id1=-1,art_specifier_id2=-1,delete=function(self) assert(not self.deleted);self.deleted=true end}
end
local category,bed,door={filter_str='Rock'},button(4,'Make bed',-1),button(5,'Make door',6)
function category:delete() end
local contents,selected,ready,signature={},nil,false,'empty'
local adventure_recipes={}
local settings,preview_count=nil,0
local awaiting_materials=false
local x,y=20,15
local function filter()
    return function(candidate) return ready and candidate~=door end
end
local function fixture(entries)
    refill(menu.button,entries)
    refill(menu.press_button,entries)
    refill(menu.filtered_button,entries)
end
local frame={}
local editor,detached
local screen={show=function(self) self.shown=true;editor=self;return self end,
    isActive=function(self)return self.shown end,
    dismiss=function(self) self.shown=false;editor=nil;self:onDestroy() end}
local function defclass(_,base)
    local class={ATTRS=function()end}
    return setmetatable(class,{__index=base,__call=function(self,args)return setmetatable(args,{__index=self}) end})
end
local enabler={last_text_input={[0]=0}}
local env=setmetatable({df={global={game=game,plotinfo=plot,job_next_id=100,enabler=enabler},
    historical_entity={find=function() return civ end},building_type={Workshop=1,Furnace=2},
    building={find=function(id) return id==first.id and first or second end},
    view_sheet_type={BUILDING=2},view_sheets_context_type={REGULAR_PLAY=0},interface_category_building={NONE=-1},
    unit_selector_context_type={WORKER_ASSIGNMENT=3},
    job_type={CustomReaction=7},interface_key={NONE=0},interface_button_building_new_jobst={
        is_instance=function(_,v) return v.jobtype~=nil end,new=function()
            local b=button(7,'',-1)
            b.flag={whole=0}
            return b
        end}},
    COLOR_BLACK=0,defclass=defclass,
    dfhack={isMapLoaded=function() return true end,world={getAdventurer=function() return actor end,
        isAdventureMode=function() return adventure end},buildings={findAtTile=function() return standing end},
        screen={inGraphicsMode=function()return false end,getWindowSize=function()return 100,45 end,
            getMousePos=function()return x,y end,readTile=function(i,j)
                return {ch=j==8 and ('    Tasks    Workers    Work orders'):byte(i+1) or 32}
            end},gui={getCurViewscreen=function()return {} end},timeout=function(_,_,fn) frame[#frame+1]=fn end,
        job={removeJob=function() error('the panel must not remove unrelated jobs') end},printerr=function(e) error(e) end},
},{__index=_G})
env.reqscript=function(path)
    if path:match('/workshop_rules$') then return {reload=function() return true end,for_recipe=function() return settings end} end
    if path:match('/world_sites$') then return {local_site=function()return {id=10,cur_owner_id=3,civ_id=2}end} end
    if path:match('/workshop_reactions$') then return {native_list=function() return adventure_recipes end,
        matches_building=function(_,b) return b==first end} end
    if path:match('/workshop_builtins$') then return {button_recipe=function(button) return {id=button.filter_str,rules=settings} end,
        requirements=function(a,b,recipe)
            assert(a==actor and b==standing and recipe.requirements[1]=='Logs')
            preview_count=preview_count+1
            return {'2 x oak logs','Edged tool (kept)'}
        end,adventure_product_key=function(r) return r.product end,
        button_product_key=function(b) return b.jobtype==4 and 'BED' or b.jobtype==7 and b.mstring end} end
    if path:match('/fort_jobs$') then return {native_workshop_filter=filter,
        native_workshop_material_signature=function()return signature end,
        prepare_native_workshop=function(a,b,job,label)
            assert(a==actor and b==standing and job.job_type==4 and label=='Make bed')
            return {id=job.id}
        end} end
    if path:match('/workshop_selection$') then return {awaiting_picker=function() return awaiting_materials end,open=function(a,b,handle)
        assert(a==actor and b==standing);selected=handle.id
    end} end
    return {show=function(m) contents[#contents+1]=m end}
end
env.require=function(path)
    if path=='plugins.overlay' then return {get_state=function()return {config={['resident-contracts.workshop']={enabled=overlay_enabled}}} end} end
    if path=='utils' then return {call_with_string=function(b) return b.filter_str end} end
    if path=='gui' then return {Screen=screen,simulateInput=function(target,key)
        if target==detached then
            local query=sheet.building_job_filter_str
            if key=='STRING_A000' then query=query:sub(1,-2)
            elseif enabler.last_text_input[0]~=0 then query=query..string.char(enabler.last_text_input[0]) end
            enabler.last_text_input[0]=0
            sheet.building_job_filter_str=query
            local found={}
            for _,item in ipairs(menu.press_button) do
                if item.filter_str:lower():find(query,1,true) then found[#found+1]=item end
            end
            refill(menu.filtered_button,found)
            return
        end
        assert(not env.Panel:onInput({_MOUSE_L=true}))
        local function add(kind)
            standing.jobs:insert('#',{id=env.df.global.job_next_id,job_type=kind})
            env.df.global.job_next_id=env.df.global.job_next_id+1
        end
        add(4);add(9)
        workers.flag.VISIBILITY_ACTIVE,workers.context,workers.bld_id=true,3,standing.id
        menu.button:resize(0)
    end} end
    return {}
end
assert(loadfile('scripts/internal/resident-contracts/native_workshop.lua','t',env))()
assert(env.open(actor,first) and sheet.open and plot.main.fortress_entity==civ)
fixture{category,bed,door}
assert(env.Panel:onInput({CHANGETAB=true}) and sheet.active_sub_tab==1)
assert(env.Panel:onInput({SELECT=true}) and env.Panel:onInput({_MOUSE_L=true}) and sheet.active_sub_tab==1)
workers.flag.VISIBILITY_ACTIVE,workers.context,workers.bld_id=true,3,first.id
env.update()
assert(not workers.flag.VISIBILITY_ACTIVE,'the adventure workers tab must never expose the native worker selector')
assert(env.Panel:onInput({SEC_CHANGETAB=true}) and sheet.active_sub_tab==0)
assert(env.Panel:onInput({D_ORDERS=true}) and sheet.active_sub_tab==0)
assert(env.Panel:onInput({CUSTOM_CTRL_M=true}) and #menu.filtered_button==1)
assert(menu.filtered_button[0]==category and #menu.press_button==3)
ready,signature=true,'one log'
env.update()
assert(#menu.filtered_button==2 and menu.filtered_button[1]==bed)
sheet.building_job_filter_str='bed'
refill(menu.filtered_button,{bed,door})
env.update()
assert(#menu.filtered_button==1 and menu.filtered_button[0]==bed)
assert(env.Panel:onInput({CUSTOM_CTRL_M=true}) and #menu.filtered_button==2)
assert(sheet.building_job_filter_str=='bed')
assert(env.Panel:onInput({_MOUSE_L=true}) and not sheet.open and selected==100)
awaiting_materials=true
assert(env.Panel:onInput({_MOUSE_L=true}),'double-click must not move the actor in the frame between menus')
awaiting_materials=false
assert(not env.Panel:onInput({_MOUSE_L=true}))
assert(not workers.flag.VISIBILITY_ACTIVE and workers.context==0 and workers.bld_id==-1,
    'the outgoing worker selector must close before material handoff')
assert(#first.jobs==3 and first.jobs[0]==old and first.jobs[2].job_type==9)
assert(plot.main.fortress_entity==nil and plot.civ_id==0 and sheet.tab_id[0]==20)

standing=second
assert(env.open(actor,second) and sheet.viewing_bldid==second.id)
fixture{bed,door}
env.df.viewscreen_dwarfmodest={new=function()
    detached={delete=function(self)self.deleted=true end}
    return detached
end}
sheet.entering_building_job_filter=true
env.update()
assert(editor and not detached.deleted)
enabler.last_text_input[0]=string.byte('b')
editor:onIdle()
assert(sheet.building_job_filter_str=='b' and #menu.filtered_button==1 and menu.filtered_button[0]==bed)
editor:onInput({STRING_A000=true})
assert(sheet.building_job_filter_str=='' and #menu.filtered_button==2)
enabler.last_text_input[0]=string.byte('b')
editor:onIdle()
editor:onInput({LEAVESCREEN=true})
assert(not editor and detached.deleted and sheet.open and not sheet.entering_building_job_filter)
assert(sheet.building_job_filter_str=='b' and #menu.filtered_button==1)
sheet.entering_building_job_filter=true
env.update()
second.jobs:insert('#',{id=102,job_type=4})
second.jobs:insert('#',{id=103,job_type=9})
env.df.global.job_next_id=104
menu.button:resize(0)
assert(env.update() and selected==102 and not sheet.open and #second.jobs==2)
assert(editor:onInput({_MOUSE_L=true}) and editor and #second.jobs==2)
editor:onIdle()
assert(not editor and detached.deleted)
assert(plot.main.fortress_entity==nil and plot.site_id==0)
assert(not env.Panel:onInput({_MOUSE_L=true}))

assert(env.open(actor,second))
workers.flag.VISIBILITY_ACTIVE,workers.context,workers.bld_id=true,3,second.id
sheet.open,sheet.active_id,sheet.viewing_bldid=false,actor.id,-1
env.update()
assert(not workers.flag.VISIBILITY_ACTIVE and not env.is_open())
assert(env.open(actor,second),'the workshop can reopen after the worker selector closes')
workers.flag.VISIBILITY_ACTIVE,workers.context,workers.bld_id=true,3,first.id
env.reset()
assert(workers.flag.VISIBILITY_ACTIVE and not env.open(actor,second),'other worker selectors keep their native state')
workers.flag.VISIBILITY_ACTIVE=false
print('Native workshop: sheet restoration, worker selector, materials, native text editing, tab gating, input replay and search adoption passed.')

standing=first
adventure_recipes={{code='MAKE WOODEN BED',label='Make wooden bed',product='BED'},
    {code='DUPLICATE BED',label='Duplicate bed',product='BED'},
    {code='MAKE WOODEN SHIELD',label='Make wooden shield',product='SHIELD'}}
assert(env.open(actor,first))
local native_bed,native_door=button(4,'Make bed',-1),button(5,'Make door',6)
fixture{category,native_bed,native_door}
env.update()
local wooden_bed,wooden_shield=menu.filtered_button[1],menu.filtered_button[3]
assert(#menu.button==5 and #menu.filtered_button==4 and #menu.press_button==4)
assert(wooden_bed.mstring=='MAKE WOODEN BED' and wooden_shield.mstring=='MAKE WOODEN SHIELD')
assert(menu.filtered_button[2]==native_door and menu.press_button[1]==wooden_bed)
assert(wooden_bed.filter_str:find('make bed',1,true) and wooden_bed.bd==first)
sheet.building_job_filter_str='bed'
refill(menu.filtered_button,{native_bed,wooden_bed})
env.update()
assert(#menu.filtered_button==1 and menu.filtered_button[0]==wooden_bed)
assert(env.Panel:onInput({CUSTOM_CTRL_M=true}) and #menu.filtered_button==1)
ready,signature=false,'no available tool'
env.update()
assert(#menu.filtered_button==0)
assert(env.Panel:onInput({CUSTOM_CTRL_M=true}) and menu.filtered_button[0]==wooden_bed)
for _,b in ipairs(menu.button) do b:delete() end
sheet.building_job_filter_str=''
menu.category=23
local replacement=button(4,'Make bed',-1)
fixture{replacement}
env.update()
assert(#menu.button==2 and #menu.filtered_button==1 and menu.filtered_button[0]~=wooden_bed)
assert(menu.filtered_button[0].mstring=='MAKE WOODEN BED' and wooden_bed.deleted and wooden_shield.deleted)
env.reset()
assert(not sheet.open and replacement.deleted)
print('Native workshop: adventure recipe priority, native-only recipes, search/filter intersection and category rebuild passed.')

-- The native hover card shares the picker requirements and its prior contents
-- are restored when an adventure workshop closes.
standing=first
adventure_recipes={}
settings={tools={'EDGE'},materials={['1']=2},output_count=6}
env.df.job_type.ConstructBlocks=6
local function line(text)return {value=text,delete=function(self) self.deleted=true end} end
env.df.new=function()return line('') end
env.df.sizeof=function(obj)return 8,obj.address end
string.wrap=function(str)return {str} end
local text=vector{line('Original card')}
menu.current_tool_tip={text=text}
assert(env.open(actor,first))
local blocks=button(6,'make four wooden blocks',-1)
blocks.address=30
fixture{blocks}
refill(text,{line('Produces:'),line('Blocks'),line(''),line('Requires:'),line('Logs')})
menu.current_tool_tip_address=30
env.update()
assert(text[1].value=='6 Blocks' and text[4].value=='2 oak logs' and text[5].value=='Edged tool (kept)')
assert(blocks.filter_str:find('make 6 wooden blocks',1,true))
env.update()
assert(preview_count==1 and #text==6)
env.reset()
assert(#text==1 and text[0].value=='Original card')
settings=nil

adventure=false
assert(not env.open(actor,first) and not sheet.open and not env.Panel:onInput({D_ORDERS=true}))
adventure,overlay_enabled=true,false
assert(not env.open(actor,first) and not sheet.open and plot.civ_id==0)
