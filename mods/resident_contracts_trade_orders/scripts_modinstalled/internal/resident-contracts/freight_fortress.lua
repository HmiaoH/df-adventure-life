-- Original, accepted freight becomes fortress property on a stockpile tile.
-- There is no reconstruction of an offloaded, sold, consumed or moved item.
--@ module=true
local ledger=reqscript('internal/resident-contracts/freight_ledger')
local native=reqscript('internal/resident-contracts/adventure_economy_world')
local coords=reqscript('internal/resident-contracts/map_position')

local function free_tile(pile)
    for y=pile.y1,pile.y2 do
        for x=pile.x1,pile.x2 do
            local p={x=x,y=y,z=pile.z}
            local block=dfhack.maps.getTileBlock(p)
            if block and dfhack.buildings.containsTile(pile,x,y) then
                local tile=block.designation[x%16][y%16]
                local occupied=block.occupancy[x%16][y%16]
                if tile.pile and not tile.hidden and tile.flow_size==0 and not occupied.item then return p end
            end
        end
    end
end

-- 53.17 stockpiles store each organic selector at its index in the
-- world's category-specific material vector (DFHack OrganicMatLookup).
-- building.canStoreItem is a capacity method and may return false even for
-- the native contents of a food stockpile.
local food_selectors={
    PLANT={{'Plants','plants'}}, PLANT_GROWTH={{'PlantGrowth','leaves'}},
    SEEDS={{'Seed','seeds'}}, MEAT={{'Meat','meat'}}, FISH={{'Fish','fish'}},
    FISH_RAW={{'UnpreparedFish','unprepared_fish'}}, EGG={{'Eggs','egg'}},
    DRINK={{'PlantDrink','drink_plant'},{'CreatureDrink','drink_animal'}},
    CHEESE={{'PlantCheese','cheese_plant'},{'CreatureCheese','cheese_animal'}},
    POWDER_MISC={{'PlantPowder','powder_plant'},{'CreaturePowder','powder_creature'}},
}

local function selected(values,i)
    return i>=0 and i<#values and (values[i]==true or values[i]==1)
end

local function organic(item,settings,selectors)
    local materials=df.global.world.raws.mat_table
    local mat,index=item:getMaterial(),item:getMaterialIndex()
    for _,selector in ipairs(selectors) do
        local category=df.organic_mat_category[selector[1]]
        local types,indices=materials.organic_types[category],materials.organic_indexes[category]
        local allowed=settings[selector[2]]
        for i=0,math.min(#types,#indices,#allowed)-1 do
            if types[i]==mat and indices[i]==index and selected(allowed,i) then return true end
        end
    end
    return false
end

local function accepts(pile,item)
    if pile.stockpile_flag and pile.stockpile_flag.use_links_only then return false end
    local settings=pile.settings
    if not settings then return pile:canStoreItem(item,true) end
    local kind=df.item_type[item:getType()]
    if food_selectors[kind] or kind=='FOOD' then
        if not settings.flags.food or not settings.misc.allow_organic then return false end
        if kind=='FOOD' then return settings.food.prepared_meals end
        return organic(item,settings.food,food_selectors[kind])
    end
    if kind=='WOOD' then
        local mat=dfhack.matinfo.decode(item)
        if mat and mat.mode=='plant' then
            return settings.flags.wood and settings.misc.allow_organic and selected(settings.wood.mats,mat.index)
        end
    end
    if item:getMaterial()==0 and item:getMaterialIndex()>=0 then
        local index=item:getMaterialIndex()
        if kind=='BOULDER' then
            return settings.flags.stone and settings.misc.allow_inorganic and selected(settings.stone.mats,index)
        end
        if kind=='BAR' or kind=='BLOCKS' then
            local materials=kind=='BAR' and settings.bars_blocks.bars_mats or settings.bars_blocks.blocks_mats
            return settings.flags.bars_blocks and settings.misc.allow_inorganic and selected(materials,index)
        end
    end
    return pile:canStoreItem(item,true)
end

local function destination(item,origin)
    for _,pile in ipairs(df.global.world.buildings.other.STOCKPILE) do
        if item.flags.on_ground and origin.z==pile.z and dfhack.buildings.containsTile(pile,origin.x,origin.y) then
            return origin
        end
        if accepts(pile,item) then
            local p=free_tile(pile)
            if p and dfhack.maps.canWalkBetween(origin,p) then return p end
        end
    end
end

local function place(item,receipt,remaining)
    local flags=item and item.flags
    if not flags or flags.garbage_collect or flags.removed or flags.in_job or flags.trader
            or flags.construction or flags.in_building or flags.artifact or item.world_data_id>=0
            or #item.specific_refs>0 or #dfhack.items.getContainedItems(item)>0
            or item:getStackSize()>remaining or item:getStackSize()<=0 or native.item_key(item)~=receipt.good
            or receipt.quality~=nil and item:getQuality()~=receipt.quality or receipt.maker and item:getMaker()~=receipt.maker then return end
    local owner=dfhack.items.getOwner(item)
    local holder=dfhack.items.getHolderUnit(item)
    local origin
    if holder and holder.hist_figure_id==receipt.clerk and owner==holder and dfhack.units.isActive(holder) then
        origin=holder.pos
    elseif flags.on_ground and (not owner or owner.hist_figure_id==receipt.clerk or receipt.ground_owner==owner.hist_figure_id)
            and receipt.point and coords.same(coords.absolute(item.pos),receipt.point) then
        origin=item.pos
    end
    if not origin or not dfhack.maps.getTileBlock(origin) then return end
    local target=destination(item,origin)
    if not target then return end
    if owner and not dfhack.items.setOwner(item,nil) then return end
    if not (flags.on_ground and coords.same(item.pos,target)) and not dfhack.items.moveToGround(item,target) then
        if owner then dfhack.items.setOwner(item,owner) end
        return
    end
    flags.forbid=false
    return true
end

function receive(world,book,site)
    local town=world.towns[tostring(site)]
    if not town then return false end
    local changed,placed=false,false
    for id,receipt in pairs(book.fort_receipts) do
        if receipt.site==site then
            local available=(town.shelf or {})[id]
            if not available or not available.public or available.good~=receipt.good then
                if book.staged then book.staged[id]=nil end
                book.fort_receipts[id]=nil
                changed=true
            elseif place(df.item.find(tonumber(id)),receipt,math.min(receipt.count,available.count)) then
                ledger.set_shelf(town,tonumber(id),nil,0)
                placed=true
                town.fort_deliveries=town.fort_deliveries or {}
                town.fort_deliveries[id]={job=book.counted[id],good=receipt.good,count=df.item.find(tonumber(id)):getStackSize()}
                local shelf=book.shelves[tostring(receipt.clerk)]
                if shelf then shelf[id]=nil end
                local order=book.orders[tostring(book.counted[id])]
                if order and order.remote then order.remote.items[id]=nil end
                if book.staged then book.staged[id]=nil end
                book.fort_receipts[id]=nil
                changed=true
            end
        end
    end
    return changed,placed
end
