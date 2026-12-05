-- Each open material picker owns exactly one native queue entry. Replaying
-- an old row, losing the screen or choosing who works cannot commit it twice.
local a={id=11,hist_figure_id=29,pos={}}
local b={id=12}
local adv,station,owner,back,rows,next_frame=a,b
local canceled,adopted,started,reopened,notices=0,0,0,0,{}
local supply=true
local tool_ready=true
local book={}
local native_selection
local art,open_art,confirm_art,cancel_art
local jobs={}
function jobs.native_workshop_materials(actor,handle,picks,materials_only)
    assert(actor==a and handle.id==50)
    if not tool_ready and not materials_only then return {tool='EDGE',reason='Missing workshop tool: Edged tool.'} end
    if #picks==2 then return {complete=true} end
    local n=#picks+1
    local item={id=n,flags={on_ground=n==1}}
    return {slot=n-1,name=n==1 and 'Sheet' or 'Roller',options=supply and {item} or {}}
end
function jobs.prepare_companion_workshop(br,actor,handle,picks)
    assert(br==book and actor==a and handle.id==50 and #picks==2)
    adopted=adopted+1
    return {state='pending'}
end
function jobs.adopt_native_workshop(br,actor,handle,picks)
    assert(br==book and actor==a and #picks==2 and picks[1].id==1 and picks[2].id==2)
    adopted=adopted+1
    if art then assert(handle.art_spec==art) end
    return {native_id=handle.id}
end
function jobs.workshop_artwork_available(spec) return spec==art end
function jobs.cancel_native_workshop(handle)assert(handle.id==50);canceled=canceled+1 end
local modules={
    fort_jobs=jobs, map_menu={
        choices_active=function(s)return owner==s end,
        dismiss_choices=function(s)if s==owner then owner=nil end end,
        open_choices=function(_,r,k,s)owner,back,rows=s,k,r;return true end,
    },
    workshop_reagents={
        dismiss=function(s) if native_selection and native_selection.owner==s then native_selection=nil end end,
        is_active=function(s) return native_selection and native_selection.owner==s end,
        sync=function() end,
        open=function(s,plan,_,choose,back)
            native_selection={owner=s,plan=plan,choose=choose,back=back}
            return true
        end,
    },
    feedback={show=function(msg)notices[#notices+1]=msg end},
    art_editor={
        open_native=function(actor,heading,confirm,cancel,s)
            assert(actor==a and heading=='Specify image')
            open_art,confirm_art,cancel_art=s,confirm,cancel
            return true
        end,
        cancel=function(s) if s==open_art then open_art=nil end end,
        active=function(s) return s==open_art end,
    },
    native_workshop={open=function(actor,shop)assert(actor==a and shop==b);reopened=reopened+1 end},
    ['resident-contracts']={get_book=function()return book end,save=function()end,
        begin_timed_work=function(actor,n)assert(actor==a and n==nil);started=started+1 end},
}
local env=setmetatable({reqscript=function(n)return modules[n:match('[^/]+$')] end,
    dfhack={isMapLoaded=function()return true end,utf2df=function(s)return s end,
        world={getAdventurer=function()return adv end,isAdventureMode=function()return true end},
        buildings={findAtTile=function()return station end},
        units={getReadableName=function()return 'Urist' end},
        items={getReadableDescription=function(i)return 'Material '..i.id end},
        timeout=function(_,_,fn)next_frame=fn end}}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/workshop_selection.lua','t',env))()
local function open(artwork)
    env.open(a,b,{id=50,recipe={artwork=artwork}})
    assert(env.awaiting_picker())
    next_frame()
    assert(not env.awaiting_picker())
end
open();local first=rows[2].run;first();first()
assert(rows[1].text=='Material needed: Roller' and adopted==0)
back();assert(rows[1].text=='Material needed: Sheet')
rows[2].run();local last=rows[2].run;last();last()
assert(rows[2].text=='Do it myself' and rows[3].text=='Leave this job ready for a companion')
local own=rows[2].run;own();own();next_frame()
assert(adopted==1 and started==1 and canceled==0)
open();owner=nil;next_frame();assert(canceled==1)
open();station=nil;next_frame();assert(canceled==2);station=b
open();back();assert(reopened==1 and canceled==3)
supply=false;open();assert(notices[1]=='Missing workshop material: Sheet.' and canceled==4)
tool_ready,supply=false,true
open();rows[2].run();rows[2].run();own=rows[2].run;own();own()
assert(rows[2].text=='Do it myself' and notices[2]=='Missing workshop tool: Edged tool.' and adopted==1)
local prepare=rows[3].run;prepare();prepare();next_frame()
assert(adopted==2 and started==1 and notices[3]=='Workshop job prepared. Ask a companion to take it in conversation.')
tool_ready=true
open();rows[2].run();rows[2].run();rows[2].run();next_frame()
assert(adopted==3 and started==2)
open({choose_style=true});rows[2].run();rows[2].run()
assert(rows[1].text=='Choose a decoration style')
local stale=rows[2].run
owner=nil;stale();assert(open_art)
next_frame();assert(canceled==4)
open_art=nil;cancel_art()
stale();assert(not open_art)
rows[2].run();assert(open_art)
art={type=3,id=72,subid=8}
local confirm=confirm_art
open_art=nil;confirm(art);confirm(art);rows[2].run();next_frame()
assert(adopted==4 and started==3 and canceled==4)
art=nil
local function from_crafting() reopened=reopened+1 end
env.open(a,b,{id=50,recipe={}},from_crafting);next_frame()
local original_native=assert(native_selection)
assert(original_native.plan.name=='Sheet' and original_native.plan.options[1].id==1)
native_selection=nil
original_native.choose(1)
assert(native_selection.plan.name=='Roller')
native_selection.back()
original_native.choose(1)
assert(reopened==2 and canceled==5)
env.open(a,b,{id=50,recipe={}},from_crafting);next_frame()
local function native_choose()
    local selected=assert(native_selection)
    native_selection=nil
    selected.choose(selected.plan.options[1].id)
end
native_choose();native_choose();next_frame()
assert(adopted==5 and started==4 and canceled==5)
tool_ready=false
env.open(a,b,{id=50,recipe={}},from_crafting);next_frame()
assert(canceled==6 and notices[4]=='Missing workshop tool: Edged tool.')
print('Workshop picker: selected inputs before handoff, personal tools, x self-work, and stale choices.')
