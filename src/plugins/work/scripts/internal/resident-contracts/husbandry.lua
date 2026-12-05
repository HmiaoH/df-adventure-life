-- Collect products from an existing live animal or from its nest box.
--@ module=true
local hand = reqscript('internal/resident-contracts/hands')
local feedback = reqscript('internal/resident-contracts/feedback')
local access = reqscript('internal/resident-contracts/livestock_access')
local tools = reqscript('internal/resident-contracts/workshop_rules')
local I = df.item_type
local MILK_VOLUME=150
local tool_message={
    milk='Hold an empty bucket large enough for the milk.',
    shear='Hold a sharp knife or dagger.',
}

local function same(a,b)
    return a.x==b.x and a.y==b.y and a.z==b.z
end

local function copy(pos)
    return {x=pos.x,y=pos.y,z=pos.z}
end

local function near(a,p)
    return a.z==p.z and math.abs(a.x-p.x)<=1 and math.abs(a.y-p.y)<=1
end

local function passable(pos)
    local des,occ = dfhack.maps.getTileFlags(pos)
    local tile = dfhack.maps.getTileType(pos)
    if not des or des.hidden or not tile or tile<0 then return false end
    local shapes = df.tiletype_shape
    local shape = shapes.attrs[df.tiletype.attrs[tile].shape]
    local building = df.tile_building_occ
    if occ.building==building.Dynamic then
        local door=dfhack.buildings.findAtTile(pos)
        if door and door:getType()==df.building_type.Door and door.door_flags.closed then return false end
    end
    return shape.walkable and occ.building~=building.Impassable and occ.building~=building.Well
end

local function reachable(adv,pos)
    local from=adv.pos
    return near(from,pos) and dfhack.maps.isTileVisible(pos) and
        (from.x==pos.x or from.y==pos.y or passable{x=from.x,y=pos.y,z=pos.z}
            or passable{x=pos.x,y=from.y,z=pos.z})
end

local function safe_actor(adv)
    local game=df.global.adventure
    if not adv or not dfhack.isMapLoaded() or not dfhack.world.isAdventureMode() or not game
            or game.menu~=df.ui_advmode_menu.Default or game.tactical_mode or game.reaction_moment.open
            or game.player_control_state~=df.adventure_game_loop_type.TAKING_INPUT
            or adv.dungeon_control~=df.dungeon_control_state.PROMPT
            or game.local_working.type~=df.adventure_work_type.NONE or adv.job.current_job then
        return nil,'Finish your current action before tending animals.'
    end
    local f,c=adv.flags1,adv.counters
    if dfhack.units.isDead(adv) or f.on_ground or f.caged or f.rider or f.projectile or adv.flags2.swimming
            or c.unconscious>0 or c.stunned>0 or c.webbed>0 or c.suffocation>0
            or adv.status2.limbs_grasp_count<1 then return nil,'You need a working hand and steady footing.' end
    if hand.cart_busy(adv) then return nil,'Let go of the cart first.' end
    local book=reqscript('resident-contracts').get_book(adv)
    if book and book.fort_job and book.fort_job.state=='active' then
        return nil,'Finish your current action before tending animals.'
    end
    return true
end

local function animal_caste(adv,animal)
    if not animal or animal.id==adv.id or not reachable(adv,animal.pos) then return end
    local f=animal.flags1
    if f.inactive or f.left or f.caged or f.chained or f.projectile or f.rider or f.hidden_in_ambush
            or f.active_invader or f.marauder or f.merchant or dfhack.units.isOpposedToLife(animal)
            or not dfhack.units.isAlive(animal) or not dfhack.units.isAdult(animal)
            or dfhack.units.isMarkedForSlaughter(animal) then return end
    local caste=dfhack.units.getCasteRaw(animal)
    if not caste or caste.flags.CAN_LEARN or caste.flags.CAN_SPEAK then return end
    if not dfhack.units.isTame(animal) and (not caste.flags.COMMON_DOMESTIC
            or animal.flags2.roaming_wilderness_population_source) then return end
    return caste
end

local function milk_material(adv,animal,caste)
    local extracts=caste.extracts
    if not dfhack.units.isMilkable(animal) or caste.misc.milkable<=0 then return end
    if dfhack.units.isPet(animal) and animal.relationship_ids[df.unit_relationship_type.PetOwner]~=adv.id then return end
    return dfhack.matinfo.decode(extracts.milkable_mat,extracts.milkable_matidx)
end

local function milk_ready(animal)
    local trait=dfhack.units.getMiscTrait(animal,df.misc_trait_type.MilkCounter,false)
    return not trait or trait.value<=0
end

local function shear_layers(animal,caste)
    local raw=df.creature_raw.find(animal.race)
    local status=animal.body.components.body_part_status
    local lengths=animal.appearance.bp_modifiers
    local batches,grouped={},{}
    for _,entry in ipairs(caste.shearable_tissue_layer) do
        if entry.length>0 then
            for slot,modifier in ipairs(entry.bp_modifiers_idx) do
                local part,layer=entry.part_idx[slot],entry.layer_idx[slot]
                if part and part>=0 and layer and layer>=0 and status[part] and not status[part].missing and not status[part].on_fire
                        and lengths[modifier] and lengths[modifier]>=entry.length then
                    local part_raw=caste.body_info.body_parts[part]
                    local tissue_layer=part_raw and part_raw.layers[layer]
                    local tissue=tissue_layer and raw.tissue[tissue_layer.tissue_id]
                    local mat=tissue and dfhack.matinfo.decode(tissue.mat_type,tissue.mat_index)
                    if mat then
                        local key=('%d/%d'):format(mat.type,mat.index)
                        local batch=grouped[key]
                        if not batch then
                            batch={mat=mat,modifiers={},parts={},layers={}}
                            grouped[key]=batch
                            batches[#batches+1]=batch
                        end
                        batch.modifiers[modifier]=true
                        batch.parts[part]=true
                        batch.layers[tissue_layer.layer_id]=true
                    end
                end
            end
        end
    end
    return batches
end

local function equipment(adv,kind,id)
    local found={}
    if hand.cart_busy(adv) or hand.free_hands(adv)<(hand.led_animal(adv) and 1 or 0) then return found end
    local function accepts(item)
        if id and item.id~=id or not access.movable(item,adv) or #dfhack.items.getContainedItems(item)>0 then return false end
        if kind=='milk' then
            return item:getType()==I.BUCKET and dfhack.items.getCapacity(item)>=MILK_VOLUME
        end
        if not tools.matches_tool('EDGE',item) then return false end
        local def=dfhack.items.getSubtypeDef(item:getType(),item:getSubtype())
        return def.id:find('KNIFE',1,true) or def.id:find('DAGGER',1,true)
    end
    for _,item in ipairs(hand.held_items(adv)) do
        if accepts(item) then found[#found+1]=item end
    end
    return found
end

local function rollback(items)
    for _,item in ipairs(items) do dfhack.items.remove(item) end
end

-- MilkCreature and ShearCreature are fortress workshop jobs. Local adventure
-- collection uses their raw material/length rules and real game items with
-- the same MilkCounter and growth fields, without queuing a fortress job.
function milk(adv,animal,bucket_id)
    local ready,why=safe_actor(adv)
    if not ready then return false,why end
    local caste=animal_caste(adv,animal)
    local material=caste and milk_material(adv,animal,caste)
    if not material then return false,'This animal cannot be milked here.' end
    if not milk_ready(animal) then return false,'This animal has not produced more milk yet.' end
    local bucket=equipment(adv,'milk',bucket_id)[1]
    if not bucket then return false,tool_message.milk end
    local made={}
    local ok,err=pcall(function()
        made=dfhack.items.createItem(adv,I.LIQUID_MISC,-1,material.type,material.index) or {}
        assert(#made==1 and made[1]:getVolume()<=dfhack.items.getCapacity(bucket),'The milk does not fit in the bucket.')
        assert(dfhack.items.moveToContainer(made[1],bucket),'Could not fill the bucket.')
        local trait=dfhack.units.getMiscTrait(animal,df.misc_trait_type.MilkCounter,true)
        assert(trait,"Could not set the animal's milking cooldown.")
        trait.value=caste.misc.milkable
    end)
    if not ok then rollback(made);dfhack.printerr(err);return false,'Could not collect the milk.' end
    return true,('You milk the %s.'):format(dfhack.units.getReadableName(animal))
end

local function make_wool(adv,animal,caste,batch,made)
    local material=batch.mat
    local items=dfhack.items.createItem(adv,I.CORPSEPIECE,-1,material.type,material.index) or {}
    for _,item in ipairs(items) do made[#made+1]=item end
    assert(#items==1,'Could not make the shorn fiber.')
    local item=items[1]
    item:categorize(false)
    item.race,item.sex=animal.race,animal.sex
    item.normal_race,item.normal_caste=animal.race,animal.caste
    item.unit_id,item.unit_id2,item.hist_figure_id,item.hist_figure_id2=-1,-1,-1,-1
    item.undead_unit_id=-1
    item.largest_tissue.mat_type,item.largest_tissue.mat_index=material.type,material.index
    item.largest_unrottable_tissue.mat_type,item.largest_unrottable_tissue.mat_index=material.type,material.index
    item.corpse_flags.hair_wool=true
    item.material_amount[df.corpse_material_type.HairWool]=1
    if material.material.flags.YARN then
        item.corpse_flags.yarn=true
        item.material_amount[df.corpse_material_type.Yarn]=1
    end
    local body=caste.body_info
    local components=item.body.components
    components.body_part_status:resize(#body.body_parts)
    components.layer_status:resize(#body.layer_part)
    for index,part in ipairs(body.body_parts) do
        item.body.body_part_relsize:insert('#',part.relsize)
        components.body_part_status[index].missing=not batch.parts[index]
    end
    for index in ipairs(body.layer_part) do components.layer_status[index].gone=not batch.layers[index] end
    item.body.bp_modifiers:assign(animal.appearance.bp_modifiers)
    -- Native body-component readers index the anatomy as soon as caste is set.
    item.caste=animal.caste
    item:categorize(true)
    assert(item.flags.on_ground and same(item.pos,adv.pos),'Could not put the shorn fiber on the ground.')
end

function shear(adv,animal,knife_id)
    local ready,why=safe_actor(adv)
    if not ready then return false,why end
    local caste=animal_caste(adv,animal)
    if not caste or #caste.shearable_tissue_layer==0 then return false,'This animal cannot be shorn here.' end
    local batches=shear_layers(animal,caste)
    if #batches==0 then return false,"The animal's coat needs more time to grow." end
    if not equipment(adv,'shear',knife_id)[1] then return false,tool_message.shear end
    local made={}
    local ok,err=pcall(function()
        for _,batch in ipairs(batches) do make_wool(adv,animal,caste,batch,made) end
    end)
    if not ok then rollback(made);dfhack.printerr(err);return false,'Could not collect the shorn fiber.' end
    for _,batch in ipairs(batches) do
        for modifier in pairs(batch.modifiers) do animal.appearance.bp_modifiers[modifier]=0 end
    end
    return true,('You shear the %s.'):format(dfhack.units.getReadableName(animal))
end

local function nestbox(pos)
    local b=dfhack.buildings.findAtTile(pos)
    if b and b:getType()==df.building_type.NestBox and b:getBuildStage()==b:getMaxBuildStage()
            and not dfhack.buildings.markedForRemoval(b) then return b end
end

local function eggs(adv,b)
    local entries={}
    for _,entry in ipairs(b.contained_items) do
        local item=entry.item
        if entry.use_mode==df.building_item_role_type.TEMP and item and item:getType()==I.EGG
                and access.movable(item,adv,true) then entries[#entries+1]=item end
    end
    return entries
end

function collect_eggs(adv,pos,building_id,item_id)
    local ready,why=safe_actor(adv)
    if not ready then return false,why end
    local b=reachable(adv,pos) and nestbox(pos)
    if not b or b.id~=building_id then return false,'The nest box is no longer within reach.' end
    for _,item in ipairs(eggs(adv,b)) do
        if item.id==item_id and dfhack.items.moveToGround(item,adv.pos) then
            return true,('You collect the %s.'):format(dfhack.items.getReadableDescription(item))
        end
    end
    return false,'The eggs are no longer available.'
end

local function outcome(_,message)
    feedback.show(message)
end

local function row(text,run)
    return {text=text,run=run}
end

function add_rows(rows,adv,pos,open,back)
    if not adv or not pos or not reachable(adv,pos) then return end
    local b=nestbox(pos)
    if b then
        for _,item in ipairs(eggs(adv,b)) do
            local building_id,item_id,origin=b.id,item.id,copy(pos)
            rows[#rows+1]=row(('Collect %s from the nest box'):format(dfhack.items.getReadableDescription(item)),function()
                outcome(collect_eggs(adv,origin,building_id,item_id))
            end)
        end
    end
    local units=dfhack.units.getUnitsInBox(pos.x,pos.y,pos.z,pos.x,pos.y,pos.z, function(unit)
        return animal_caste(adv,unit)~=nil
    end)
    local names={}
    for _,animal in ipairs(units) do
        local name=dfhack.units.getReadableName(animal)
        names[name]=(names[name] or 0)+1
    end
    for _,animal in ipairs(units) do
        local caste=animal_caste(adv,animal)
        local id,name,origin=animal.id,dfhack.units.getReadableName(animal),copy(pos)
        if names[name]>1 then name=('%s #%d'):format(name,id) end
        local function choose(kind)
            local target=df.unit.find(id)
            if not target or not same(target.pos,origin) or not animal_caste(adv,target) then
                feedback.show('The animal is no longer within reach.');return
            end
            if kind=='milk' and not milk_ready(target) then
                feedback.show('This animal has not produced more milk yet.');return
            elseif kind=='shear' and #shear_layers(target,dfhack.units.getCasteRaw(target))==0 then
                feedback.show("The animal's coat needs more time to grow.");return
            end
            local options={}
            for _,tool in ipairs(equipment(adv,kind)) do
                local tool_id=tool.id
                options[#options+1]=row(dfhack.items.getReadableDescription(tool),function()
                    local current=df.unit.find(id)
                    if not current or not same(current.pos,origin) then
                        feedback.show('The animal is no longer within reach.');return
                    end
                    outcome((kind=='milk' and milk or shear)(adv,current,tool_id))
                end)
            end
            if #options>0 then open(options,back) else feedback.show(tool_message[kind]) end
        end
        if milk_material(adv,animal,caste) and equipment(adv,'milk')[1] then
            rows[#rows+1]=row(('Milk the %s'):format(name),function() choose('milk') end)
        end
        if #caste.shearable_tissue_layer>0 and equipment(adv,'shear')[1] then
            rows[#rows+1]=row(('Shear the %s'):format(name),function() choose('shear') end)
        end
    end
end

local livestock_modules={'livestock_trap','livestock_training','livestock_pen'}

local function livestock_module(name)
    return reqscript('internal/resident-contracts/'..name)
end

local function map_actions(rows,adv,book,context)
    add_rows(rows,adv,context.pos,context.open,context.back)
    for _,name in ipairs(livestock_modules) do
        livestock_module(name).add_rows(rows,adv,book,context.pos,context.open,context.back)
    end
end

local function update(book,adv)
    local changed
    for _,name in ipairs(livestock_modules) do changed=livestock_module(name).update(book,adv) or changed end
    return changed
end

local function reset()
    for _,name in ipairs(livestock_modules) do livestock_module(name).reset() end
end

hooks={map_actions=map_actions,update=update,reset=reset,actor_changed=reset,map_loaded=function()
    livestock_module('livestock_pen').map_loaded()
end}
