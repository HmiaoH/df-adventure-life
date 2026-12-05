-- A menu stays bound to the exact workshop or field that was clicked.
local actor={pos={x=4,y=3,z=1}}
local building_type={Workshop=1,Furnace=2,FarmPlot=3,Bookcase=4}
local function site(id,kind)
    return {id=id,z=1,x1=4,x2=6,y1=3,y2=5,stage=3,current_fertilization=0,max_fertilization=2,jobs={},contained_items={{item={id=71}}},getType=function()return kind end,
        getMaxBuildStage=function()return 3 end,getBuildStage=function(b)return b.stage end}
end
local shop,field=site(11,1),site(12,3)
local standing,clicked,message,occupied,opened,action_taken=shop,shop
local book={}
local env=setmetatable({
    defclass=function()return {ATTRS=function()end} end,
    require=function()return {} end,
    df={building_type=building_type,building={find=function(id)
        return clicked and clicked.id==id and clicked or nil
    end}},
    dfhack={utf2df=function(s)return s end,buildings={getName=function()return "Carpenter's Workshop" end,
        findAtTile=function(p)return p==actor.pos and standing or clicked end}},
    reqscript=function(name)
        if name:match('/library_') then error('The arts component is absent.') end
        if name=='resident-contracts' then return {get_book=function()return book end,save=function()end} end
        if name:match('/fort_jobs$') then return {cancel_workshop_preparation=function(b,a,id)
            assert(a==actor and b==book and id==81);b.companion_workshop=nil;return true
        end} end
        if name:match('/farm$') then return {
            actions=function()
                return clicked==field and field.stage==3 and {
                    {id='plant',label='Plant seeds'},{id='fertilize',label='Fertilize farm plot'},
                    {id='uproot',label='Uproot crop'},
                } or {}
            end,
            at=function() return clicked==field and field.stage==3 and field or nil end,
            choices=function(a,p,action)
                assert(a==actor and p.x==5 and (action=='plant' or action=='fertilize'))
                return {{id=71,label='Material'}}
            end,
            perform=function(a,p,action,id)
                assert(a==actor and p.x==5 and (action=='uproot' and id==nil or id==71))
                action_taken=action;return true,'Applied farm action.'
            end,
        } end
        if name:match('/feedback$') then return {show=function(text)message=text end} end
        if name:match('/hands$') then return {cart_busy=function()return occupied end} end
        if name:match('/native_workshop$') then return {open=function(a,b)assert(a==actor);opened=b;return true end} end
        if name:match('/components$') then return {enabled=function() return false end} end
        return {}
    end,
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/site_menu.lua','t',env))()
local details
local function rows()
    local list={}
    env.add_rows(list,actor,{x=5,y=3,z=1},function(entries)details=entries end,function()end)
    return list
end
local menu=rows()
assert(#menu==1 and menu[1].text=='Craft at this workshop')
menu[1].run()
assert(opened==shop)
book.companion_workshop={building=shop.id,label='Make bed',state='pending',handoff={id=81}}
local management=rows()
assert(management[1].text=='Cancel prepared workshop job')
management[1].run()
assert(details[1].text=='Make bed' and details[1].read_only and details[2].text==management[1].text)
local confirm=details[2].run
book.companion_workshop.state='agreed'
assert(#rows()==1 and rows()[1].text=='Craft at this workshop')
book.companion_workshop.state='pending'
confirm()
assert(not book.companion_workshop and #rows()==1)
standing=field
assert(#rows()==0)
menu[1].run()
assert(message=='Stand inside the worksite first.')
clicked,standing=field,field
menu=rows()
assert(#menu==3 and menu[1].text=='Plant seeds' and menu[2].text=='Fertilize farm plot'
    and menu[3].text=='Uproot crop')
menu[1].run()
assert(#details==1 and details[1].text=='Material')
details[1].run()
assert(action_taken=='plant' and message=='Applied farm action.')
menu[3].run()
assert(action_taken=='uproot')
occupied=true
menu[1].run()
details[1].run()
assert(message=='Let go of the cart first.')
occupied=false
field.stage=1
assert(#rows()==0)
menu[3].run()
assert(message=='The worksite is no longer here.')
clicked=nil
menu[3].run()
assert(message=='The worksite is no longer here.')
clicked=site(14,building_type.Bookcase)
assert(#rows()==0)
print('Workshop and farm actions follow the clicked building, position and build stage.')
