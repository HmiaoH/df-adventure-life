local base='scripts/internal/resident-contracts/'
local adventure={menu=1,site_level_zoom=1,travel_not_moved=1,player_army_id=-1,
    travel_origin_x=100,travel_origin_y=100}
local port={flag={active=true},dim_x=41,dim_y=31,screen_x=20,screen_y=15,
    clipx={[0]=2,38},clipy={[0]=3,26}}
for _,field in ipairs{'screentexpos_base','screentexpos_army','screentexpos_interface'} do
    port[field]={}
    for i=0,41*31-1 do port[field][i]=field=='screentexpos_base' and 9 or 0 end
end
local function idx(x,y) return y*port.dim_x+x end
local sites={[2]={name='Eastgate',pos={x=2,y=2},global_min_x=35,global_max_x=35,global_min_y=33,global_max_y=33}}
local actor,book={hist_figure_id=7},{freight_journal={51,52,53}}
local function job(id,owner,x,y)
    return {id=id,owner=owner,phase='hauling',dest=2,dock={delivery={site=2,absolute={x=x*16,y=y*16}}}}
end
local state={jobs={['51']=job(51,7,105,99),['52']=job(52,7,142,190),['53']=job(53,8,102,99)}}
local shipments={{id=1,kind='caravan',x=105,y=99},{id=2,kind='freight',x=101,y=101},
    {id=3,kind='caravan',x=142,y=190},{id=4,kind='freight',x=93,y=99}}
local notices,textures={},{}
local modules={
    components={enabled=function() return false end},journal_outliner={},freight_goods={},freight_station={},
    world_sites={name=function(site) return site.name end},
    adventure_economy={shipments=function() return shipments end,get_state=function() return state end},
    freight_convoy_route={position=function(ship) return ship.x*16,ship.y*16 end,
        near_block=function(ax,ay,x,y) return math.max(math.abs(ax//16-x),math.abs(ay//16-y))<=2 end},
    world_time={now=function() return 100 end},feedback={notify=function(_,message) notices[#notices+1]=message end},
    ['resident-contracts']={current_book=function() return book,actor.hist_figure_id end},
}
local env=setmetatable({
    df={global={adventure=adventure,gps={main_map_port=port},world={world_data={}}},
        ui_advmode_menu={Default=0,Travel=1,TravelSleep=2},world_site={find=function(id) return sites[id] end}},
    dfhack={isWorldLoaded=function() return true end,
        world={isAdventureMode=function() return true end,getAdventurer=function() return actor end},
        gui={matchFocusString=function(pattern) return pattern=='dungeonmode/Travel' end},
        maps={getRegionBiome=function(x) return {flags={discovered=x~=1}} end},
        textures={createTile=function(pixels,w,h)
            assert(w==16 and h==16 and #pixels==256)
            textures[#textures+1]=pixels
            return #textures
        end,getTexposByHandle=function(handle) return handle end},
        screen={inGraphicsMode=function() return true end}},
    defclass=function() return {ATTRS=function() end} end,require=function() return {} end,
}, {__index=_G})
env.reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end
local function load(name)
    local module=setmetatable({}, {__index=env})
    assert(loadfile(base..name..'.lua','t',module))()
    modules[name]=module
    return module
end
local tracker=load('tracker')
local manifest=load('freight_manifest')
local travel=load('freight_convoy_travel')
local overlay=setmetatable({}, {__index=travel.Travel})
overlay:preUpdateLayout{width=120,height=50}
assert(overlay.frame.w==120 and overlay.frame.h==50)
overlay:onRenderBody()
local convoy=port.screentexpos_army[idx(25,14)]
assert(convoy>0 and port.screentexpos_army[idx(21,16)]==convoy)
assert(port.screentexpos_army[idx(13,14)]==0,'undiscovered region')
assert(port.screentexpos_army[idx(25,26)]==0,'no offscreen NPC arrow')
assert(port.screentexpos_interface[idx(25,14)]>0 and #notices==1)
local pixels=textures[convoy]
assert(pixels[1]==0 and pixels[2*16+8]==0xffffffff and pixels[7*16+8]==0xffdf4dac)
local border=textures[port.screentexpos_interface[idx(25,14)]]
assert(border[1]~=0 and border[7*16+8]==0,'transparent delivery outline')
assert(manifest.selected_job(book,7).id==51)
local sheets=manifest.sheets(book,actor)
assert(#sheets==2)
local card={visible=true,getMouseFramePos=function() return 0 end}
local widget={book=book,owner=7,page=1,sheets=sheets,subviews={manifest=card}}
assert(manifest.Manifest.onInput(widget,{_MOUSE_WHEEL_DOWN=true}))
assert(manifest.selected_job(book,7).id==52)
port.screentexpos_army[idx(21,16)]=378
shipments[1].x=106
overlay:onRenderBody()
assert(port.screentexpos_army[idx(25,14)]==0 and port.screentexpos_army[idx(26,14)]==convoy)
assert(port.screentexpos_army[idx(21,16)]==378,'preserve a native force')
assert(port.screentexpos_interface[idx(25,14)]==0 and port.screentexpos_interface[idx(25,26)]>0)
assert(#notices==1)
local edge=travel.marker(port,-20,-5)
assert(edge.x==2 and edge.y==6 and edge.edge==6)
edge=travel.marker(port,45,15)
assert(edge.x==38 and edge.y==15 and edge.edge==1)
adventure.site_level_zoom=0
local px,py=tracker.travel_marker(port,adventure,100,100,{x=142,y=190},true)
assert(px==34 and py==45)
adventure.site_level_zoom=1
state.jobs['52'].phase='reported'
assert(manifest.selected_job(book,7).id==51)
state.jobs['51'].phase='reported'
overlay:onRenderBody()
assert(not manifest.selected_job(book,7) and port.screentexpos_interface[idx(25,26)]==0)
local former=book
actor,book={hist_figure_id=8},{freight_journal={53}}
assert(manifest.selected_job(book,8).id==53 and not manifest.selected_job(book,7))
port.screentexpos_base[idx(26,14)]=0
overlay:onRenderBody()
assert(port.screentexpos_army[idx(26,14)]==0 and port.screentexpos_interface[idx(22,14)]>0)
assert(not manifest.selected_job(former,7))
local center=travel.delivery_point{dest=2,dock={delivery={site=2}}}
assert(center.x==106 and center.y==100)
print('Visible convoy layer, native force priority, manifest destination, edge directions and actor changes OK')
