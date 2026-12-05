-- Named Adventure crafting categories and buildable native station types.
--@ module=true
local W,F,B=df.workshop_type,df.furnace_type or {},df.building_type

local workshops={
    Carpenters={'Carpentry',"Use logs and an edged tool at the carpenter's workshop.",'ADV_CARPENTRY'},
    Masons={'Stoneworking',"Shape stone at the stoneworker's workshop."},
    Craftsdwarfs={'Craftworking',"Make crafts at the craftsdwarf's workshop."},
    Mechanics={'Mechanics',"Make mechanisms at the mechanic's workshop."},
    Leatherworks={'Leatherworking','Make goods from leather at this workshop.'},
    Jewelers={'Jewelcraft','Cut and work gems at this workshop.'},
    Farmers={'Plant processing',"Process crops at the farmer's workshop."},
    Still={'Brewing','Brew or process plants at the still.'},
    Quern={'Milling','Grind usable ingredients in the quern.'},
    Millstone={'Milling','Grind usable ingredients in the powered mill.'},
    Kitchen={'Cooking','Make meals from suitable ingredients at the kitchen.'},
    Butchers={'Butchery',"Process animal products at the butcher's shop."},
    Fishery={'Fish processing','Process fish at this fishery.'},
    Tanners={'Tanning',"Work hides at the tanner's shop."},
    Bowyers={'Bowmaking',"Make wooden and bone weapons at the bowyer's workshop."},
    Loom={'Weaving','Weave suitable threads at the loom.'},
    Clothiers={'Clothesmaking',"Make cloth goods at the clothier's shop."},
    Dyers={'Dyeing',"Dye textiles at the dyer's shop."},
    MetalsmithsForge={'Metalsmithing','Work metal at the forge using tools and fuel.'},
    MagmaForge={'Metalsmithing','Work metal at the magma forge.'},
    Siege={'Siege engineering','Construct siege equipment in this workshop.'},
    Ashery={'Ash processing','Process ash and lye at the ashery.'},
}

local furnaces={
    WoodFurnace={'Wood firing','Fire wood to make ash or charcoal.'},
    Smelter={'Smelting','Smelt or melt eligible metal using fuel.'},
    MagmaSmelter={'Smelting','Smelt or melt eligible metal at the magma furnace.'},
    GlassFurnace={'Glassmaking','Work glass using suitable ingredients and fuel.'},
    MagmaGlassFurnace={'Glassmaking','Work glass at the magma glass furnace.'},
    Kiln={'Pottery','Fire ceramic ingredients at the kiln.'},
    MagmaKiln={'Pottery','Fire ceramic ingredients at the magma kiln.'},
}

function category(building)
    local kind=building:getType()
    local subtype=building:getSubtype()
    local row=kind==B.Workshop and workshops[W[subtype]] or kind==B.Furnace and furnaces[F[subtype]]
    if row then return row[1],row[2],row[3] end
    return dfhack.buildings.getName(building),'Use the recipes available at this workshop.'
end

local construction={
    {'kitchen','Kitchen','Build kitchen'},
    {'butcher','Butchers',"Build butcher's shop"},
    {'fishery','Fishery','Build fishery'},
    {'tanner','Tanners',"Build tanner's shop"},
    {'bowyer','Bowyers',"Build bowyer's workshop"},
    {'loom','Loom','Build loom'},
    {'clothier','Clothiers',"Build clothier's shop"},
    {'metalsmith','MetalsmithsForge',"Build metalsmith's forge",'fireproof','anvil'},
    {'wood_furnace','WoodFurnace','Build wood furnace','fireproof'},
    {'smelter','Smelter','Build smelter','fireproof'},
    {'glass_furnace','GlassFurnace','Build glass furnace','fireproof'},
    {'kiln','Kiln','Build kiln','fireproof'},
}

function build_recipes()
    local rows={}
    for _,definition in ipairs(construction) do
        local id,key,label,input,second=table.unpack(definition)
        local subtype=W[key] or F[key]
        local kind=W[key] and B.Workshop or B.Furnace
        if type(subtype)=='number' and subtype>=0 then
            local text=input=='fireproof' and 'One fire-safe building material.' or 'One log, stone boulder, or block.'
            if second then text='One fire-safe building material and one fire-safe anvil.' end
            rows[#rows+1]={id=id,label=label,type=kind,sub=subtype,input=input or 'structural',second_input=second,
                pair=second~=nil,detail=text,effort=76}
        end
    end
    return rows
end

local missing={
    Dyers='Requires an empty barrel and a suitable bucket. Building this workshop is not yet supported.',
    Ashery='Requires a block, an empty barrel and a suitable bucket. Building this workshop is not yet supported.',
    Millstone='Requires a millstone, a mechanism and a source of power.',
    Siege='Requires three building materials. Building this workshop is not yet supported.',
    MagmaForge='Requires magma beneath the open work tile, a magma-safe anvil and magma-safe building material.',
    MagmaSmelter='Requires magma beneath the open work tile and magma-safe building material.',
    MagmaGlassFurnace='Requires magma beneath the open work tile and magma-safe building material.',
    MagmaKiln='Requires magma beneath the open work tile and magma-safe building material.',
}

local unavailable_ids={dyer='Dyers',ashery='Ashery',millstone='Millstone',siege='Siege'}

function construction_limit(kind,subtype)
    local key=kind==B.Workshop and W[subtype] or kind==B.Furnace and F[subtype] or not kind and unavailable_ids[subtype]
    return key and missing[key]
end
