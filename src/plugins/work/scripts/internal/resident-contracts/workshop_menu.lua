-- Presentation for the native workshop button tree and its concrete products.
--@ module=true
local palette=reqscript('internal/resident-contracts/build_palette')
local tiles
local aliases={BAR='BARS',ROUGH='ROUGH_GEM',FOOD='PREPARED_MEAL',CORPSEPIECE='REMAINS',
    TRAPPARTS='MECHANISMS',POWDER_MISC='POWDER',LIQUID_MISC='LIQUID',SKIN_TANNED='TANNED_SKIN',
    SLAB='SLAB_BLANK',STATUE='STATUE_ITEM',EGG='EGG_SIZE2',COIN='COINS_SINGLE'}

local function graphics_tokens()
    if tiles then return tiles end
    tiles={}
    local path=dfhack.getDFPath()..'/data/vanilla/vanilla_items_graphics/graphics/graphics_items.txt'
    local file=io.open(path,'r')
    if not file then return tiles end
    for line in file:lines() do
        local page,x,y,token=line:match('^%s*%[TILE_GRAPHICS:([A-Z0-9_]+):(%d+):(%d+):([A-Z0-9_]+)')
        if page and not tiles[token] then tiles[token]={page,tonumber(x),tonumber(y)} end
    end
    file:close()
    return tiles
end

local function material_kind(recipe)
    local kind=recipe.material_kind
    if kind then return kind end
    local mat=recipe.button and dfhack.matinfo.decode(recipe.button.material,recipe.button.matgloss)
    local flags=mat and mat.material.flags
    local label=recipe.label:lower()
    if flags and flags.WOOD or label:find('wood',1,true) then return 'wood' end
    if flags and flags.IS_STONE or label:find('rock',1,true) or label:find('stone',1,true) then return 'stone' end
    if flags and flags.IS_METAL then return 'metal' end
    if flags and flags.IS_GLASS then return 'glass' end
    if label:find('leather',1,true) then return 'leather' end
    local subtype=recipe.shop or recipe.station_type==df.building_type.Workshop and recipe.station_subtype
    local shop=subtype and df.workshop_type[subtype]
    return shop=='Carpenters' and 'wood' or shop=='Masons' and 'stone' or shop=='Leatherworks' and 'leather' or nil
end

local function subtype_tile(kind,subtype,material)
    if not subtype or subtype<0 then return end
    local def=dfhack.items.getSubtypeDef(kind,subtype)
    if not def then return end
    local fields={}
    if material then fields={'texpos_'..material,'texpos_item_'..material} end
    if material=='wood' then fields[#fields+1]='texpos_item_wooden' end
    fields[#fields+1]='texpos_item'
    fields[#fields+1]='texpos_item_default'
    for _,field in ipairs(fields) do
        local ok,value=pcall(function()
            local value=def[field]
            return type(value)=='userdata' and value[0] or value
        end)
        if ok and type(value)=='number' and value>0 then return value end
    end
end

function icon(recipe)
    local glyph=recipe.glyph and recipe.glyph>0 and recipe.glyph or 250
    local kind=recipe.product or recipe.products and recipe.products[1]
    if not kind or not dfhack.screen.inGraphicsMode() then return {ch=glyph} end
    local material=material_kind(recipe)
    local tile=subtype_tile(kind,recipe.product_subtype,material) or palette.product_tile(kind,material,recipe.product_code)
    if not tile then
        local name=df.item_type[kind]
        local base='ITEM_'..(aliases[name] or name)
        local sprites=graphics_tokens()
        local spec=material and sprites[base..'_'..material:upper()] or sprites[base]
            or sprites[base..'_WOOD'] or sprites[base..'_STONE'] or sprites[base..'_METAL']
        if spec then tile=dfhack.screen.findGraphicsTile(table.unpack(spec)) end
    end
    return {ch=glyph,tile=tile}
end

function rows(entries,make_recipe,open,back)
    local result={}
    for _,entry in ipairs(entries) do
        if entry.recipe then
            result[#result+1]=make_recipe(entry.recipe,back)
        else
            local children,parent
            local function reopen(return_to)
                parent=return_to or parent or back
                open(children,parent)
            end
            children=rows(entry.entries,make_recipe,open,reopen)
            if #children>0 then
                result[#result+1]={text=entry.label,icon={ch=entry.glyph and entry.glyph>0 and entry.glyph or 26},run=reopen}
            end
        end
    end
    return result
end
