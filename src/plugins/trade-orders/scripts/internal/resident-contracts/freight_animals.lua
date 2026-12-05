-- Sell existing pack animals and their actual cages through PersonalBarter.
--@ module=true
local utils=require('utils')
local custody=reqscript('internal/resident-contracts/freight_custody')
local pack=reqscript('internal/resident-contracts/pack_cargo')
local identity=reqscript('internal/resident-contracts/livestock_identity')
local access=reqscript('internal/resident-contracts/livestock_access')
local coords=reqscript('internal/resident-contracts/map_position')
local sites=reqscript('internal/resident-contracts/world_sites')
local station=reqscript('internal/resident-contracts/freight_station')
local trade=reqscript('internal/resident-contracts/trade')
local gate=reqscript('internal/resident-contracts/social_gate')
local pet=df.unit_relationship_type.PetOwner
local opening={}

local function records()
    local b=custody.book()
    b.animal_offers=b.animal_offers or {}
    b.animal_releases=b.animal_releases or {}
    b.animal_sales=b.animal_sales or {}
    return b.animal_offers,b.animal_releases,b.animal_sales
end

local function represented(unit,seller)
    local fig=unit.hist_figure_id>=0 and df.historical_figure.find(unit.hist_figure_id)
    for _,link in ipairs(fig and fig.histfig_links or {}) do
        if df.histfig_hf_link_pet_ownerst:is_instance(link) and link.target_hf~=seller.hist_figure_id then return end
    end
    return true
end

function caged_stock(cage,seller)
    if not cage or cage:getType()~=df.item_type.CAGE or dfhack.items.getOwner(cage)~=seller then return end
    local found={}
    for _,ref in ipairs(cage.general_refs) do
        if ref:getType()==df.general_ref_type.CONTAINS_UNIT then
            local u=ref:getUnit()
            if not pack.pack_animal(u) or dfhack.units.getContainer(u)~=cage or not dfhack.units.isTame(u)
                    or not represented(u,seller) then return end
            local owner=u.relationship_ids[pet]
            if owner>=0 and owner~=seller.id then return end
            found[#found+1]=u.id
        end
    end
    return #found>0 and found or nil
end

local function under_control(u,seller,site,factor)
    if not pack.pack_animal(u) or not dfhack.units.isTame(u) or u.flags1.inactive or u.flags1.caged or u.flags1.chained
            or u.flags1.ridden or u.flags1.merchant or u.job.current_job or #u.inventory~=0
            or not station.close(u.pos,seller.pos,3) or not represented(u,seller)
            or not dfhack.maps.canWalkBetween(u.pos,seller.pos) then return end
    local owner=u.relationship_ids[pet]
    return owner==seller.id or factor and owner<0 and site.civ_id>=0 and u.civ_id==site.civ_id
        and u.relationship_ids[df.unit_relationship_type.Dragger]<0 and u.relationship_ids[df.unit_relationship_type.Draggee]<0
end

local function resources(seller,site)
    local empty,wood
    local function add(item,floor)
        if not access.movable(item,seller) or item.flags.trader or item.flags.artifact
                or item.flags.artifact_mood or item:getMagic() or item:isImproved() then return end
        local owner=dfhack.items.getOwner(item)
        if not floor and owner~=seller then return end
        if pack.cage_empty(item) and (not empty or item.id<empty.id) then empty=item end
        if item:getType()==df.item_type.WOOD and item:getStackSize()>0 and (not wood or item.id<wood.id) then wood=item end
    end
    for _,item in ipairs(trade.inventory(seller)) do add(item,false) end
    if empty then return empty,wood end
    local blocks={}
    for dx=-3,3 do
        for dy=-3,3 do
            local x,y=seller.pos.x+dx,seller.pos.y+dy
            local p={x=x,y=y,z=seller.pos.z}
            local key=('%d/%d'):format(x//16,y//16)
            if not blocks[key] then
                blocks[key]=true
                local block=dfhack.maps.getTileBlock(p)
                for _,id in ipairs(block and block.items or {}) do
                    local item=df.item.find(id)
                    if item and item.flags.on_ground and station.close(item.pos,seller.pos,3)
                            and sites.local_position(site,item.pos.x,item.pos.y) and access.walkable(item.pos)
                            and dfhack.maps.canWalkBetween(item.pos,seller.pos) then
                        local building=dfhack.buildings.findAtTile(item.pos)
                        local owner=building and dfhack.buildings.getOwner(building)
                        if not owner or owner==seller then add(item,true) end
                    end
                end
            end
        end
    end
    return empty,wood
end

function offer(seller,site,factor)
    if not seller or not site or not dfhack.isMapLoaded() then return end
    for _,cage in ipairs(trade.inventory(seller)) do
        if caged_stock(cage,seller) then return {cage=cage.id} end
    end
    local animal
    for _,u in ipairs(df.global.world.units.active) do
        if under_control(u,seller,site,factor) and (not animal or u.id<animal.id) then animal=u end
    end
    if not animal then return end
    local cage,wood=resources(seller,site)
    if cage then return {cage=cage.id,animal=animal.id} end
    if wood then return {wood=wood.id,animal=animal.id} end
end

local function make_cage(seller,wood)
    local source=wood.flags.on_ground and coords.copy(wood.pos)
    if source and not dfhack.items.moveToInventory(wood,seller,df.inv_item_role_type.Hauled,-1) then return end
    local held={}
    local made
    local ok=pcall(function()
        local mt,mi=wood:getActualMaterial(),wood:getActualMaterialIndex()
        trade.deposit(seller,{{id=wood.id,n=1,role='raw',original_only=true}},held)
        made=trade.produce(seller,{system=2,type=df.item_type.CAGE,sub=-1,mt=mt,mi=mi,count=1},seller.hist_figure_id,seller)
        assert(#made==1 and pack.cage_empty(made[1]),'The craftsperson could not prepare a cage.')
        trade.settle(held,seller)
    end)
    if ok then return made[1] end
    for _,item in ipairs(made or {}) do
        dfhack.items.setOwner(item,nil)
        dfhack.items.remove(item)
    end
    trade.rollback_deposit(seller,held)
    local original=source and df.item.find(wood.id)
    if original and not original.flags.removed and not original.flags.garbage_collect then
        dfhack.items.moveToGround(original,source)
    end
end

local function release_tile(actor,origin,site)
    local choices=access.neighbors(origin)
    choices[#choices+1]=origin
    for _,p in ipairs(choices) do
        if (not site or sites.local_position(site,p.x,p.y)) and access.walkable(p)
                and dfhack.maps.canWalkBetween(actor.pos,p) then
            local _,occ=dfhack.maps.getTileFlags(p)
            if not occ.unit and not occ.unit_grounded or coords.same(actor.pos,p) then return p end
        end
    end
end

local function return_container(cage,row,seller)
    if not row.ground then return true end
    local home=coords.localize(row.ground)
    if not access.walkable(home) then home=coords.copy(seller.pos) end
    if not dfhack.items.moveToGround(cage,home) then return end
    if not row.original_owner then dfhack.items.setOwner(cage,nil) end
    return true
end

function prepare(seller,site,factor,expected)
    local buyer=dfhack.world.getAdventurer()
    if not buyer or not gate.can_interact(buyer,seller) or not station.close(buyer.pos,seller.pos,8) then return false end
    local fresh=offer(seller,site,factor)
    if not fresh or fresh.cage~=expected.cage or fresh.animal~=expected.animal or fresh.wood~=expected.wood then return false end
    if seller.hist_figure_id<0 then
        local speakers=reqscript('internal/resident-contracts/resident_speakers')
        local ok=pcall(speakers.identify_speaker,seller)
        if not ok then return false end
    end
    if not fresh.animal then return true end
    local animal=df.unit.find(fresh.animal)
    local cage=fresh.cage and df.item.find(fresh.cage)
    local row={animal=animal.id,seller=seller.id,seller_hfid=seller.hist_figure_id,buyer=buyer.id,
        buyer_hfid=buyer.hist_figure_id,site=site.id,animal_at=coords.absolute(animal.pos)}
    if cage then
        row.original_owner=dfhack.items.getOwner(cage)~=nil
        if cage.flags.on_ground then
            row.ground=coords.absolute(cage.pos)
            if not dfhack.items.moveToInventory(cage,seller,df.inv_item_role_type.Hauled,-1) then return false end
        end
        if not row.original_owner and not dfhack.items.setOwner(cage,seller) then
            return_container(cage,row,seller)
            return false
        end
    else
        cage=make_cage(seller,df.item.find(fresh.wood))
        if not cage then return false end
    end
    local nem=dfhack.units.getNemesis(animal) or animal:create_nemesis(1,1,false)
    if not nem or not nem.figure or not pack.cage_animal(animal,cage) then
        return_container(cage,row,seller)
        return false
    end
    nem.flags.DO_NOT_CULL=true
    nem.figure.flags.never_cull=true
    row.animal_hfid=nem.figure.id
    local offers=records()
    local id=tostring(cage.id)
    offers[id]=row
    opening[id]=dfhack.getTickCount()+1000
    custody.save()
    return true
end

local function holder(item)
    while item do
        local unit=dfhack.items.getHolderUnit(item)
        if unit then return unit end
        item=dfhack.items.getContainer(item)
    end
end

local function living_unit(hfid,id)
    local figure=df.historical_figure.find(hfid)
    local unit=df.unit.find(figure and figure.unit_id or id)
    if unit and unit.hist_figure_id==hfid then return unit end
end

function watch_sale(cage,buyer,seller,animals)
    local _,_,pending=records()
    local rows={}
    for _,id in ipairs(animals) do rows[tostring(id)]=true end
    pending[tostring(cage)]={buyer=buyer.hist_figure_id,seller=seller.hist_figure_id,
        seller_id=seller.id,animals=rows}
    custody.save()
end

local function release_purchased(row,cage,buyer)
    local animal=living_unit(row.animal_hfid,row.animal)
    if not animal or animal.hist_figure_id~=row.animal_hfid or animal.relationship_ids[pet]~=buyer.id then return end
    if animal.flags1.caged or dfhack.units.getContainer(animal) then
        if not cage or holder(cage)~=buyer or dfhack.items.getOwner(cage)~=buyer then return end
        local target=release_tile(buyer,buyer.pos)
        if not target or not pack.release_cage(animal,cage,target) then return end
    end
    utils.insert_sorted(df.global.adventure.interactions.party_pets,row.animal_hfid)
    return true
end

function transferred(id,cage,buyer,seller)
    local u=df.unit.find(id)
    if not pack.pack_animal(u) or dfhack.units.getContainer(u)~=cage or holder(cage)~=buyer
            or dfhack.items.getOwner(cage)~=buyer or not represented(u,seller) then return end
    local owner=u.relationship_ids[pet]
    if owner>=0 and owner~=seller.id then return end
    local changed={}
    local hf=u.hist_figure_id>=0 and df.historical_figure.find(u.hist_figure_id)
    for _,link in ipairs(hf and hf.histfig_links or {}) do
        if df.histfig_hf_link_pet_ownerst:is_instance(link) and link.target_hf==seller.hist_figure_id then
            changed[#changed+1]=link
            link.target_hf=buyer.hist_figure_id
        end
    end
    local animal_hfid=identity.adopt(u,buyer)
    if not animal_hfid then
        for _,link in ipairs(changed) do link.target_hf=seller.hist_figure_id end
        return
    end
    u.relationship_ids[pet]=buyer.id
    u.civ_id=buyer.civ_id
    local offers,releases,pending=records()
    local key=tostring(cage.id)
    local row={animal=id,animal_hfid=animal_hfid,buyer_hfid=buyer.hist_figure_id}
    if not release_purchased(row,cage,buyer) then releases[tostring(id)]={cage=cage.id,row=row} end
    local sale=pending[key]
    if sale then
        sale.animals[tostring(id)]=nil
        if not next(sale.animals) then pending[key]=nil end
    end
    offers[key],opening[key]=nil,nil
    custody.save()
end

local function close_offer(id,row)
    local seller=living_unit(row.seller_hfid,row.seller)
    local cage=df.item.find(tonumber(id))
    local animal=living_unit(row.animal_hfid,row.animal)
    if not seller or not cage or holder(cage)~=seller or dfhack.items.getOwner(cage)~=seller
            or not animal or animal.hist_figure_id~=row.animal_hfid then return end
    local container=dfhack.units.getContainer(animal)
    if container then
        if container~=cage then return end
        local site=df.world_site.find(row.site)
        local start=coords.localize(row.animal_at)
        local target=release_tile(seller,start,site) or release_tile(seller,seller.pos,site)
        if not target or not pack.release_cage(animal,cage,target) then return end
    end
    return return_container(cage,row,seller)
end

local function tick(buyer)
    if not dfhack.isMapLoaded() or not buyer then return end
    local offers,releases,pending=records()
    local b=df.global.game.main_interface.adventure.barter
    for id,sale in pairs(pending) do
        if buyer.hist_figure_id==sale.buyer then
            local cage=df.item.find(tonumber(id))
            local seller=living_unit(sale.seller,sale.seller_id)
            local current=cage and holder(cage)
            if current==buyer and dfhack.items.getOwner(cage)==buyer then
                local source=seller or {id=sale.seller_id,hist_figure_id=sale.seller}
                for animal in pairs(sale.animals) do transferred(tonumber(animal),cage,buyer,source) end
            elseif seller and current==seller and not b.open then
                pending[id]=nil
                custody.save()
            end
        end
    end
    for id,row in pairs(offers) do
        if b.open and b.merchant and b.merchant.hist_figure_id==row.seller_hfid and b.your_trader
                and b.your_trader.hist_figure_id==row.buyer_hfid then
            opening[id]=nil
        elseif (not opening[id] or dfhack.getTickCount()>=opening[id]) and close_offer(id,row) then
            offers[id],opening[id]=nil,nil
            custody.save()
        end
    end
    for id,hold in pairs(releases) do
        if hold.row.buyer_hfid==buyer.hist_figure_id
                and release_purchased(hold.row,df.item.find(hold.cage),buyer) then
            releases[id]=nil
            custody.save()
        end
    end
end

local function reset()
    opening={}
end

hooks={map_tick=tick,reset=reset}
