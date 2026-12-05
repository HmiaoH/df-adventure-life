--@ module=true
local widgets=require('gui.widgets')
local stations=reqscript('internal/resident-contracts/workshop_stations')

-- Coordinates from vanilla_interface/graphics/graphics_building_icons.txt.
-- Slice each 32px native icon into four UI cells for the construction palette.
local art={
    farm_plot={5,3,'Farm plot'},
    hive={7,4,'Hive'},
    nest_box={6,4,'Nest box'},
    quern={4,4,'Quern'},
    wall={7,6,'Wall'}, floor={0,7,'Floor'}, bed={0,5,'Bed'}, table={2,5,'Table'},
    chair={1,5,'Chair'}, throne={1,5,'Throne'}, door={5,6,'Door'}, box={3,5,'Storage box'},
    carpenter={1,1,'Carpentry'}, stoneworker={2,1,'Stonework'}, craftsdwarf={5,1,'Crafts'},
    mechanic={2,2,'Mechanics'}, leatherworks={1,3,'Leather'}, jeweler={6,1,'Jewelcraft'},
    still={6,3,'Still'}, screw_press={1,12,'Screw press'},
    farmer={3,4,"Farmer's Workshop"},
    cabinet={4,5,'Cabinet'}, coffin={5,5,'Coffin'}, statue={7,5,'Statue'}, slab={6,5,'Slab'},
    floodgate={2,9,'Floodgate'}, hatch={6,6,'Hatch cover'}, wall_grate={7,7,'Wall grate'},
    floor_grate={0,8,'Floor grate'}, wall_bars={1,8,'Vertical bars'}, floor_bars={2,8,'Floor bars'},
    window={3,8,'Glass window'}, traction_bench={0,6,'Traction bench'}, cage={4,10,'Cage'},
    restraint={3,10,'Restraint'}, animal_trap={5,10,'Animal trap'}, offering_place={3,6,'Altar'},
    bookcase={1,6,'Bookcase'}, display={2,6,'Display furniture'}, instrument={4,6,'Stationary instrument'},
    weaponrack={4,11,'Weapon rack'}, armorstand={5,11,'Armor stand'},
    workshops={0,0,'Workshops'}, furniture={1,0,'Furniture'}, doors_hatches={2,0,'Doors and Hatches'},
    walls_floors={3,0,'Constructions'}, machines_fluids={4,0,'Machines and Fluids'}, cages_restraints={5,0,'Cages and Restraints'},
    traps={6,0,'Traps'}, military={7,0,'Military'}, trade_depot={0,1,'Trade Depot'},
    metalsmith={3,1,"Metalsmith's Forge"}, furnaces={4,1,'Furnaces'}, clothing={7,1,'Clothing and Leather'},
    farming={0,2,'Farming'}, bowyer={1,2,"Bowyer's Workshop"}, siege={3,2,'Siege Workshop'}, ashery={4,2,'Ashery'},
    wood_furnace={5,2,'Wood Furnace'}, smelter={6,2,'Smelter'}, glass_furnace={7,2,'Glass Furnace'}, kiln={0,3,'Kiln'},
    loom={2,3,'Loom'}, clothier={3,3,"Clothier's Shop"}, dyer={4,3,"Dyer's Shop"},
    butcher={7,3,"Butcher's Shop"}, tanner={0,4,"Tanner's Shop"}, fishery={1,4,'Fishery'}, kitchen={2,4,'Kitchen'},
    kennel={5,4,'Kennel'}, millstone={1,10,'Millstone'}, soap_maker={2,12,"Soap Maker's Workshop"},
    ramp={1,7,'Ramp'}, stairs={2,7,'Stairs'}, bridge={3,7,'Bridge'}, paved_road={4,7,'Paved Road'},
    dirt_road={5,7,'Dirt Road'}, fortification={6,7,'Fortification'}, gem_window={4,8,'Gem Window'},
    support={5,8,'Support'}, track={6,8,'Track'}, track_stop={7,8,'Track Stop'}, lever={0,9,'Lever'},
    well={1,9,'Well'}, pump={3,9,'Screw Pump'}, water_wheel={4,9,'Water Wheel'}, windmill={5,9,'Windmill'},
    gear_assembly={6,9,'Gear Assembly'}, horizontal_axle={7,9,'Horizontal Axle'}, vertical_axle={0,10,'Vertical Axle'},
    rollers={2,10,'Rollers'}, pressure_plate={6,10,'Pressure Plate'}, stone_trap={7,10,'Stone-Fall Trap'},
    weapon_trap={0,11,'Weapon Trap'}, cage_trap={1,11,'Cage Trap'}, upright_weapon={2,11,'Upright Weapon'},
    archery_target={3,11,'Archery Target'}, ballista={6,11,'Ballista'}, catapult={7,11,'Catapult'},
    bolt_thrower={3,12,'Bolt Thrower'},
}

-- The base categories and their child pages match the fortress building icons.
local groups={
    root={'workshops','walls_floors','machines_fluids','traps','military','trade_depot'},
    workshops={'carpenter','stoneworker','metalsmith','furnaces','craftsdwarf','jeweler','clothing','farming',
        'bowyer','mechanic','siege','ashery','soap_maker','screw_press'},
    furnaces={'wood_furnace','smelter','glass_furnace','kiln'},
    clothing={'leatherworks','loom','clothier','dyer','tanner'},
    farming={'farm_plot','still','butcher','fishery','kitchen','farmer','quern','millstone','kennel'},
    walls_floors={'wall','floor','ramp','stairs','bridge','paved_road','dirt_road','fortification','support','track'},
    machines_fluids={'well','pump','water_wheel','windmill','gear_assembly','horizontal_axle','vertical_axle','rollers','track_stop'},
    traps={'lever','pressure_plate','stone_trap','weapon_trap','cage_trap','upright_weapon'},
    military={'archery_target','ballista','catapult','bolt_thrower'},
}

local group_ids={[1]='workshops',[2]='furnaces',[3]='clothing',[4]='farming',
    [7]='walls_floors',[8]='machines_fluids',[10]='traps',[11]='military'}
local installed_item={Armorstand=true,Weaponrack=true,NestBox=true,Hive=true}

local function native_page(catalog,buttons)
    local result={}
    for _,button in ipairs(buttons) do
        local group=group_ids[button.group]
        if (group or not button.group) and not installed_item[df.building_type[button.type]] then
            local card={recipe=group or button.label,category='build',group=group,disabled=not group,
                reason=not group and (stations.construction_limit(button.type,button.sub)
                    or 'This building is unavailable in Adventure Mode.')}
            for _,item in ipairs(catalog) do
                if button.type==item.type and button.sub==item.sub and button.custom==item.custom then
                    card=item
                    break
                end
            end
            card.display_label,card.texpos,card.hotkey=button.label,button.texpos,button.hotkey
            card.native_group=group and button
            result[#result+1]=card
        end
    end
    return result
end

function build_page(catalog,group,native_buttons)
    local title=group and art[group][3] or 'Construction'
    if native_buttons then return native_page(catalog,native_buttons),title end
    local items={}
    for _,item in ipairs(catalog) do items[item.recipe]=item end
    local page={}
    for _,id in ipairs(groups[group or 'root']) do
        page[#page+1]=items[id] or {recipe=id,category='build',label=art[id][3],group=groups[id] and id,
            disabled=not groups[id],reason=not groups[id] and (stations.construction_limit(nil,id)
                or 'This building is unavailable in Adventure Mode.')}
    end
    return page,title
end

function menu_icon(item)
    local screen=dfhack.screen
    if item.texpos then
        if item.disabled then
            local base=screen.findGraphicsTile('BUILDING_ICONS',0,0)
            local offset=base and item.texpos-base
            if offset and offset>=0 and offset<104 then
                local tile,grey=screen.findGraphicsTile('BUILDING_ICONS',offset%8,offset//8)
                if tile==item.texpos and grey and grey>0 then return grey end
            end
        end
        return item.texpos
    end
    local entry=art[item.recipe]
    if entry then
        local tile,grey=screen.findGraphicsTile('BUILDING_ICONS',entry[1],entry[2])
        return item.disabled and grey and grey>0 and grey or tile
    end
end

local actions={
    fell={page='INTERFACE_BITS',x=0,y=52,glyph='AX'},
    dig={page='INTERFACE_BITS',x=0,y=22,glyph='DG'},
    gather={page='INTERFACE_BITS',x=8,y=52,glyph='GT'},
}
local shops={
    Carpenters={art=art.carpenter,material='wood'},
    Masons={art=art.stoneworker,material='stone'},
    Craftsdwarfs={art=art.craftsdwarf},
    Mechanics={art=art.mechanic,material='stone'},
    Leatherworks={art=art.leatherworks,material='leather'},
    Jewelers={art=art.jeweler,material='gem'},
}

-- The game already loaded these 32px item tiles. Coordinates follow
-- vanilla_items_graphics (and vanilla_descriptors_graphics for cut gems).
-- The alternate coordinates are the stone variant where the game has one.
local products={
    ITEM_TOOL_WHEELBARROW={name='Wheelbarrow',tile={'TOOLS',1,15}},
    ITEM_TOOL_MINECART={name='Minecart',tile={'TOOLS',1,14}},
    ANIMALTRAP={name='Animal trap',tile={'CONTAINERS',4,12}},
    ARMORSTAND={name='Armor stand',tile={'ARMOR_WEAPONRACK',0,0},stone={1,0}},
    BACKPACK={name='Backpack',tile={'ITEM_EQUIPMENT',4,24}},
    BAG={name='Leather bag',tile={'CONTAINERS',0,0}},
    BARREL={name='Barrel',tile={'CONTAINERS',0,2}},
    BED={name='Bed',tile={'ITEM_BED',0,0}},
    BIN={name='Bin',tile={'CONTAINERS',1,4}},
    BLOCKS={name='Blocks',tile={'ITEM_CONSTRUCTION',0,0},shared=true},
    BOX={name='Chest',stone_name='Stone coffer',tile={'ITEM_BOX',0,0},stone={0,1}},
    BUCKET={name='Bucket',tile={'CONTAINERS',0,1}},
    CABINET={name='Cabinet',tile={'ITEM_CABINET',0,0},stone={0,1}},
    CAGE={name='Cage',tile={'CONTAINERS',0,12}},
    CHAIR={name='Chair',stone_name='Stone throne',tile={'ITEM_CHAIR',0,0},stone={0,1}},
    COFFIN={name='Coffin',tile={'ITEM_COFFIN',0,0},stone={0,1}},
    CRUTCH={name='Crutch',tile={'TOOLS',0,18}},
    DOOR={name='Door',tile={'ITEM_DOOR',1,0},stone={1,1}},
    FIGURINE={name='Figurine',tile={'ITEM_CRAFTS',1,0},stone={0,0}},
    FLASK={name='Waterskin',tile={'ITEM_EQUIPMENT',0,23}},
    FLOODGATE={name='Floodgate',tile={'ITEM_FLOODGATE',1,0},stone={1,1}},
    GOBLET={name='Cups',tile={'ITEM_CRAFTS',1,7},stone={0,7}},
    GRATE={name='Grate',tile={'ITEM_GRATE',0,0},stone={0,1}},
    HATCH_COVER={name='Hatch cover',tile={'ITEM_HATCH_COVER',1,0},stone={1,1}},
    MILLSTONE={name='Millstone',tile={'ITEM_MILL',0,0}},
    QUERN={name='Quern',tile={'ITEM_MILL',1,0}},
    QUIVER={name='Quiver',tile={'ITEM_EQUIPMENT',4,23}},
    SHIELD={name='Shield',tile={'ITEM_EQUIPMENT',4,0},wood={4,1}},
    SLAB={name='Slab',tile={'ITEM_SLAB',0,0}},
    SMALLGEM={name='Cut gems',tile={'SMALLGEMS',14,0}},
    SPLINT={name='Splint',tile={'TOOLS',0,17}},
    TABLE={name='Table',tile={'ITEM_TABLE',0,0},stone={0,1}},
    TRAPPARTS={name='Mechanisms',tile={'ITEM_CONSTRUCTION',0,7}},
    WEAPONRACK={name='Weapon rack',tile={'ARMOR_WEAPONRACK',0,1},stone={1,1}},
}
local materials={
    wood={name='Wood',tile={'ITEM_CONSTRUCTION',0,2}},
    stone={name='Stone',tile={'BOULDERS',0,1}},
    leather={tile={'ITEM_CLOTH',0,1}},
    gem={tile={'BOULDERS',0,10}},
}

local columns,per_page=4,12
local function building_icon(entry,disabled)
    if not atlas and dfhack.screen.inGraphicsMode() then
        atlas=dfhack.textures.loadTileset(dfhack.getDFPath()..
            '/data/vanilla/vanilla_interface/graphics/images/building_icons.png',16,16)
    end
    if not atlas or #atlas==0 or not dfhack.screen.inGraphicsMode() then
        return {{text=entry[3]:sub(1,2),pen=disabled and COLOR_DARKGREY or COLOR_YELLOW}}
    end
    local shade=disabled and dfhack.pen.parse{fg=COLOR_DARKGREY,tile_color=true} or COLOR_WHITE
    return widgets.makeButtonLabelText{chars={'  ','  '},pens=shade,
        tileset=atlas,tileset_offset=1+entry[1]*2+entry[2]*32,tileset_stride=16}
end

local function tileset_item(spec,variant)
    local tile=dfhack.screen.findGraphicsTile(spec[1],variant and variant[1] or spec[2],variant and variant[2] or spec[3])
    return tile and tile>0 and tile or nil
end

function product_tile(kind,material,code)
    local product=products[code] or products[df.item_type[kind]]
    if product==products.BOX and material=='leather' then product=products.BAG end
    if not product or not dfhack.screen.inGraphicsMode() then return end
    local variant=material=='stone' and product.stone or material=='wood' and product.wood
    return tileset_item(product.tile,variant)
end

local function product_icon(product,material)
    if not dfhack.screen.inGraphicsMode() then return end
    local variant=material==materials.stone and product.stone or material==materials.wood and product.wood
    local tile=tileset_item(product.tile,variant)
    if not tile then return end
    local input_tile=material and tileset_item(material.tile)
    return widgets.makeButtonLabelText{chars={'  '},pens=COLOR_WHITE,tiles_override={{tile,input_tile}}}
end

local function catalog_card(item)
    if item.category=='build' or (not item.category and art[item.recipe]) then
        local entry=art[item.recipe]
        local label=item.display_label or entry and entry[3] or item.label
        if item.texpos and item.texpos>0 and dfhack.screen.inGraphicsMode() then
            local base=dfhack.screen.findGraphicsTile('BUILDING_ICONS',0,0)
            local offset=base and item.texpos-base
            if offset and offset>=0 and offset<104 then
                local x,y=offset%8,offset//8
                if dfhack.screen.findGraphicsTile('BUILDING_ICONS',x,y)==item.texpos then
                    return label,building_icon({x,y,label},item.disabled)
                end
            end
            local pen=item.disabled and dfhack.pen.parse{fg=COLOR_DARKGREY,tile_color=true} or COLOR_WHITE
            return label,widgets.makeButtonLabelText{chars={' '},pens=pen,tiles_override={{item.texpos}}}
        end
        return label,building_icon(entry or {1,0,label},item.disabled)
    end
    local label=item.card_label or item.label or item.recipe
    local action=actions[item.category]
    if action then
        return label,widgets.makeButtonLabelText{chars={'+--+','|'..action.glyph..'|','+--+'},
            asset=dfhack.screen.inGraphicsMode() and action or nil,pens=COLOR_WHITE},true
    end
    if item.category=='work' then
        local shop=item.shop and shops[df.workshop_type[item.shop]]
        local material=materials[item.material_kind] or (shop and materials[shop.material]) or
            materials[item.recipe and item.recipe:match('^(%a+)_')]
        local product=products[item.product_code] or (item.product and products[df.item_type[item.product]])
        if product==products.BOX and material==materials.leather then product=products.BAG end
        if product and not item.card_label then
            label=product.name
            if material and material.name and (product.stone or product.shared) then
                label=material.name..' '..label:lower()
                if material==materials.stone and product.stone_name then label=product.stone_name end
            end
        end
        local icon=product and product_icon(product,material)
        return label,icon or building_icon(shop and shop.art or art.craftsdwarf)
    end
    return label,{{text=label:sub(1,2),pen=COLOR_YELLOW}}
end

Grid=defclass(Grid,widgets.Panel)
Grid.ATTRS{on_pick=DEFAULT_NIL,on_focus=DEFAULT_NIL}
function Grid:init()
    self.items,self.cards={},{}
    for slot=1,per_page do
        local card=widgets.Panel{visible=false,frame={l=0,t=0,w=17,h=3},subviews={
            widgets.Label{view_id='arrow',auto_height=false,frame={l=0,t=0,w=1,h=1},text='>',text_pen=COLOR_LIGHTCYAN},
            widgets.Label{view_id='icon',auto_height=false,frame={l=1,t=0,w=2,h=2}},
            widgets.WrappedLabel{view_id='rc_text',auto_height=false,frame={l=4,r=1,t=0,h=3},text_to_wrap=''}}}
        self.cards[slot]=card
        self:addviews{card}
    end
end
function Grid:preUpdateLayout(parent)
    local count=self.columns or columns
    local width=math.max(4,parent.width//count)
    for slot,card in ipairs(self.cards) do
        card.frame={l=((slot-1)%count)*width,t=((slot-1)//count)*3,w=width,h=3}
    end
end
function Grid:fill(items,preferred)
    self.items=items
    local selected=1
    if preferred then
        local match
        for i,item in ipairs(items) do
            if item.id==preferred then match=i;break end
            if not match and item.recipe==preferred then match=i end
        end
        selected=match or selected
    end
    self:select_index(selected,true)
end
function Grid:select_index(index,rebuild)
    local limit=self.limit or per_page
    index=math.max(1,math.min(#self.items,index))
    local page=(index-1)//limit
    if rebuild or self.page~=page then
        self.page=page
        for n,card in ipairs(self.cards) do
            local item=n<=limit and self.items[page*limit+n] or nil
            card.visible=item~=nil
            if item then
                local title,icon,wide=catalog_card(item)
                local glyph=card.subviews.icon
                glyph.frame.w,glyph.frame.h=wide and 4 or 2,wide and 3 or 2
                glyph:setText(icon)
                if glyph.frame_parent_rect then glyph:updateLayout() end
                local label=card.subviews.rc_text
                label.frame.l=wide and 6 or 4
                label.text_to_wrap=utf8.len(title) and dfhack.utf2df(title) or title
                if label.frame_parent_rect then label:updateLayout() end
            end
        end
    end
    self.index=index
    for n,card in ipairs(self.cards) do
        local selected=card.visible and page*limit+n==index
        local item=card.visible and self.items[page*limit+n]
        card.subviews.arrow.visible=selected
        card.subviews.rc_text.text_pen=item and item.disabled and COLOR_DARKGREY
            or selected and COLOR_LIGHTCYAN or COLOR_WHITE
    end
    if self.on_focus then self.on_focus(self.items[index]) end
end
function Grid:more()
    return (self.page+1)*(self.limit or per_page) < #self.items
end
function Grid:turn(delta)
    self:select_index((self.page+delta)*(self.limit or per_page)+1)
end
function Grid:onRenderBody()
    local x,y=dfhack.screen.getMousePos()
    if x==self.mx and y==self.my then return end
    self.mx,self.my=x,y
    for slot,card in ipairs(self.cards) do
        if card.visible and card:getMouseFramePos() then self:select_index(self.page*(self.limit or per_page)+slot);return end
    end
end
function Grid:onInput(keys)
    if keys._MOUSE_L then
        for n,c in ipairs(self.cards) do
            if c.visible and c:getMouseFramePos() then self.on_pick(self.items[self.page*(self.limit or per_page)+n]);return true end
        end
    elseif keys.SELECT and self.items[self.index] then self.on_pick(self.items[self.index]);return true
    elseif keys.CURSOR_RIGHT then self:select_index(self.index+1);return true
    elseif keys.CURSOR_LEFT then self:select_index(self.index-1);return true
    elseif keys.CURSOR_UP then self:select_index(self.index-(self.columns or columns));return true
    elseif keys.CURSOR_DOWN then self:select_index(self.index+(self.columns or columns));return true
    elseif keys.STANDARDSCROLL_PAGEDOWN or keys.CONTEXT_SCROLL_DOWN then
        if self:more() then self:turn(1) end;return true
    elseif keys.STANDARDSCROLL_PAGEUP or keys.CONTEXT_SCROLL_UP then
        if self.page>0 then self:turn(-1) end;return true
    end
end
