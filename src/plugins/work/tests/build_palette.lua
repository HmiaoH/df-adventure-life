-- The DFHack widget base already owns a boolean "focus" property.
local picked,focused
local graphics,loads=false,0
local texpos,seq={},0
local function tile(page,x,y)
    local key=('%s/%d/%d'):format(page,x,y)
    if not texpos[key] then seq=seq+1;texpos[key]=seq end
    return texpos[key]
end
local env=setmetatable({COLOR_WHITE=7,COLOR_LIGHTCYAN=11,COLOR_YELLOW=14,
    DEFAULT_NIL={},require=function()return {Panel={},makeButtonLabelText=function(spec)return spec end} end,
    defclass=function()return {ATTRS=function()end} end,
    df={workshop_type={[1]='Carpenters',[2]='Masons',[3]='Craftsdwarfs',[4]='Leatherworks',[5]='Mechanics'},
        building_type={[4]='FarmPlot',[6]='TradeDepot',[48]='NestBox'},
        item_type={[10]='TABLE',[11]='GOBLET',[12]='BOX',[13]='BLOCKS',[14]='BED'}},
    dfhack={screen={inGraphicsMode=function()return graphics end,findGraphicsTile=tile},
        getDFPath=function()return '/native' end,utf2df=function(s)return s end,
        textures={loadTileset=function(path,w,h)
            assert(path:match('/building_icons%.png$') and w==16 and h==16)
            loads=loads+1
            return {1}
        end}}},{__index=_G})
env.reqscript=function(path)
    assert(path=='internal/resident-contracts/workshop_stations')
    local stations=setmetatable({},{__index=env})
    assert(loadfile('scripts/'..path..'.lua','t',stations))()
    return stations
end
assert(loadfile('scripts/internal/resident-contracts/build_palette.lua','t',env))()
local grid=setmetatable({focus=false,cards={},
    on_pick=function(item)picked=item end,on_focus=function(item)focused=item end},{__index=env.Grid})
for i=1,12 do
    grid.cards[i]={subviews={rc_text={frame={}},arrow={},
        icon={frame={},setText=function(self,s)self.text=s end}}}
end
local items={}
for i=1,14 do items[i]={recipe='sample'..i,label='Sample '..i} end
grid:fill(items,'sample13')
assert(grid.page==1 and grid.index==13 and focused==items[13] and grid.cards[2].visible and not grid.cards[3].visible)
grid:onInput{CURSOR_RIGHT=true}
grid:onInput{SELECT=true}
assert(picked==items[14])
grid:turn(-1);assert(grid.index==1 and grid:more())
grid:onInput{CURSOR_DOWN=true};assert(grid.index==5 and grid.cards[5].subviews.arrow.visible)
grid:fill({});assert(not grid.cards[1].visible and not focused)
local groups=env.build_page({})
assert(groups[1].group=='workshops' and groups[6].disabled and not groups[7])
local farm={recipe='farm_plot',category='build',label='Build farm plot'}
local farming=env.build_page({farm},'farming')
assert(farming[1]==farm and farming[2].disabled and not farming[2].group)
local native_root=env.build_page({},nil,{{label='Workshops',group=1,type=-1,hotkey=554},
    {label='Furniture',group=5,type=-1},{label='Trade depot',type=6}})
assert(#native_root==2 and native_root[1].group=='workshops' and native_root[1].hotkey==554 and native_root[2].disabled)
farm.type,farm.sub,farm.custom=4,-1,-1
local native_farm=env.build_page({farm},'farming',{{label='Farm plot',type=4,sub=-1,custom=-1,texpos=125134},
    {label='Nest box',type=48,sub=-1,custom=-1}})
assert(#native_farm==1 and native_farm[1].recipe=='farm_plot' and native_farm[1].texpos==125134)
grid.limit,grid.columns=6,3
grid:fill(items,'sample9')
assert(grid.page==1 and grid.cards[6].visible and not grid.cards[7].visible)
grid.limit,grid.columns=nil,nil

graphics=true
local jobs={
    {category='fell',recipe='fell_tree',id='oak',label='Fell tree'},
    {category='fell',recipe='fell_tree',id='birch',label='Fell tree'},
    {category='dig',recipe='dig_wall',label='Mine wall'},
    {category='work',recipe='Carpenters/ConstructTable',label='Construct table',product=10,shop=1},
    {category='work',recipe='Masons/ConstructTable',label='Construct table',product=10,shop=2},
    {category='work',recipe='wood_cup',label='Make wooden cups',product=11,shop=3,material_kind='wood'},
    {category='work',recipe='stone_cup',label='Make stone cups',product=11,shop=3,material_kind='stone'},
    {category='work',recipe='Leatherworks/ConstructChest',label='Construct leather bag',product=12,shop=4},
    {category='work',recipe='Masons/ConstructBlocks',label='Construct blocks',product=13,shop=2},
    {category='work',recipe='Carpenters/ConstructBed',label='Construct bed',product=14,shop=1},
    {category='work',product_code='ITEM_TOOL_WHEELBARROW',shop=1,label='Make wooden wheelbarrow'},
    {category='work',product_code='ITEM_TOOL_MINECART',shop=1,label='Make wooden minecart'},
}
grid:fill(jobs,'birch')
assert(grid.index==2 and focused==jobs[2])
local function card(n,label)
    local views=grid.cards[n].subviews
    assert(views.rc_text.text_to_wrap==label,(views.rc_text.text_to_wrap or '')..' ~= '..label)
    return views.icon.text,views
end
local felling,views=card(1,'Fell tree')
assert(felling.asset.page=='INTERFACE_BITS' and felling.asset.y==52 and #felling.chars==3)
assert(views.icon.frame.w==4 and views.rc_text.frame.l==6)
assert(card(3,'Mine wall').asset.y==22)
assert(card(4,'Wood table').tiles_override[1][1]==tile('ITEM_TABLE',0,0))
assert(card(5,'Stone table').tiles_override[1][1]==tile('ITEM_TABLE',0,1))
assert(card(6,'Wood cups').tiles_override[1][1]==tile('ITEM_CRAFTS',1,7))
assert(card(7,'Stone cups').tiles_override[1][1]==tile('ITEM_CRAFTS',0,7))
assert(card(8,'Leather bag').tiles_override[1][1]==tile('CONTAINERS',0,0))
assert(card(9,'Stone blocks').tiles_override[1][2]==tile('BOULDERS',0,1))
assert(card(10,'Bed').tiles_override[1][1]==tile('ITEM_BED',0,0))
assert(card(11,'Wheelbarrow').tiles_override[1][1]==tile('TOOLS',1,15))
assert(card(12,'Minecart').tiles_override[1][1]==tile('TOOLS',1,14))
assert(loads==0,'activity icons use the tiles already loaded by the game')

env.dfhack.screen.findGraphicsTile=function()return -1 end
grid:fill({{category='build',recipe='wall',label='Build wall'},
    {category='work',recipe='Mechanics/Custom',label='Custom mechanism',shop=5,product=20},
    jobs[10]})
assert(card(1,'Wall').tileset_offset==207)
assert(card(2,'Custom mechanism').tileset_offset==69)
assert(card(3,'Bed').tileset_offset==35 and loads==1,'missing product tile uses its workshop')
graphics=false
grid:fill({jobs[1],jobs[4]})
assert(not card(1,'Fell tree').asset and card(2,'Wood table')[1].text=='Ca')
env.dfhack.screen.findGraphicsTile=function(page,x,y)
    if page=='BUILDING_ICONS' then return 100+y*8+x,200+y*8+x end
end
assert(env.menu_icon({texpos=129,disabled=true})==229 and env.menu_icon({texpos=129})==129)
print('Action palette: native art, material variants, workshop fallback, paging, and keyboard selection passed.')
