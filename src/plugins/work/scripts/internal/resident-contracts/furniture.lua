--@ module=true
local jobs=reqscript('internal/resident-contracts/fort_jobs')
local ok_ledger,ledger=pcall(reqscript,'internal/resident-contracts/structure_ledger')
if not ok_ledger or not ledger or not ledger.forget then ledger={forget=function()end} end
local hand=reqscript('internal/resident-contracts/hands')
local feedback=reqscript('internal/resident-contracts/feedback')
local function main() return reqscript('resident-contracts') end

local function adjacent(a,p)
    return a.pos.z==p.z and math.abs(a.pos.x-p.x)<=1 and math.abs(a.pos.y-p.y)<=1
end

local function free_hand(a)
    return not hand.cart_busy(a) and hand.free_hands(a)>(hand.led_animal(a) and 1 or 0)
end

local function fitting(b)
    if not b or not df.building_actual:is_instance(b) or b:getBuildStage()~=b:getMaxBuildStage() then return end
    for _,slot in ipairs(b.contained_items) do
        if slot.use_mode==df.building_item_role_type.PERM and slot.item and jobs.is_furniture(b,slot.item) then
            return slot.item
        end
    end
end

local function remove(a,pos,bid,id)
    if not adjacent(a,pos) or not free_hand(a) then return nil,'Free a hand to remove furniture.' end
    local b=dfhack.buildings.findAtTile(pos)
    local item=fitting(b)
    if not item or b.id~=bid or item.id~=id then return nil,'The furniture is no longer here.' end
    local kind=b:getType()
    local users=b:getUsers()
    if #b.contained_items~=1 or #b.jobs>0 or (users and #users.unit>0)
            or (kind==df.building_type.Chain and (b.chained or b.assigned))
            or (kind==df.building_type.Cage and (#b.assigned_units>0 or #dfhack.buildings.getCageOccupants(b)>0))
            or (kind==df.building_type.DisplayFurniture and #b.displayed_items>0)
            or #dfhack.items.getContainedItems(item)>0 or dfhack.items.getGeneralRef(item,df.general_ref_type.CONTAINS_UNIT) then
        return nil,'Empty the furniture and finish using it first.'
    end
    local name=dfhack.items.getReadableDescription(item)
    -- Move the actual component before dismantling the shell. If DF refuses
    -- to detach a linked or historical item the intact building keeps it.
    local installed=item.flags.in_building
    item.flags.in_building=false
    if not dfhack.items.moveToGround(item,a.pos) then
        item.flags.in_building=installed
        return nil,'The furniture could not be detached.'
    end
    local stage=b:getBuildStage()
    b:setBuildStage(0)
    if not dfhack.buildings.deconstruct(b) then
        b:setBuildStage(stage)
        dfhack.items.moveToBuilding(item,b,df.building_item_role_type.PERM,true)
        return nil,'The furniture could not be detached.'
    end
    df.global.world.reindex_pathfinding=true
    ledger.forget(pos)
    return true,('You set the %s down at your feet.'):format(name)
end

local function place(a,pos,recipe,id)
    for _,choice in ipairs(jobs.placement_choices(a,pos)) do
        if choice.recipe==recipe and choice.material_id==id then
            local job,why=jobs.begin(main().get_book(a),a,choice)
            -- Placing a finished item runs on until it finishes, blocks or is stopped.
            if job then main().save();main().begin_timed_work(a) else feedback.show(why) end
            return
        end
    end
    feedback.show('The selected item or site is no longer available.')
end

function add_rows(rows,a,pos,open,back)
    if not adjacent(a,pos) then return end
    local b=dfhack.buildings.findAtTile(pos)
    if b then
        local item=fitting(b)
        if item and free_hand(a) then
            local id,bid=item.id,b.id
            rows[#rows+1]={text=('Remove the %s'):format(dfhack.items.getReadableDescription(item)),run=function()
                local _,msg=remove(a,pos,bid,id)
                feedback.show(msg)
            end}
        end
        return
    end
    local choices=jobs.placement_choices(a,pos)
    if #choices==0 then return end
    local function items_for(recipe)
        local entries,counts={},{}
        for _,choice in ipairs(choices) do
            local id=choice.material_id
            if choice.recipe==recipe then
                local item=df.item.find(id)
                if item then
                    local name=dfhack.items.getReadableDescription(item)
                    counts[name]=(counts[name] or 0)+1
                    entries[#entries+1]={item=item,id=id,name=name}
                end
            end
        end
        local items={}
        for _,entry in ipairs(entries) do
            -- Identical descriptions need the physical item id to stay distinct.
            local label=counts[entry.name]>1 and ('%s #%d'):format(entry.name,entry.id) or entry.name
            local source=entry.item.flags.on_ground and ' (On the ground)' or ' (In hand)'
            items[#items+1]={text=label..source,run=function() place(a,pos,recipe,entry.id) end}
        end
        return items
    end
    local kinds,seen={},{}
    local function kinds_menu() open(kinds,back) end
    for _,choice in ipairs(choices) do
        local recipe=choice.recipe
        if not seen[recipe] then
            seen[recipe]=true
            kinds[#kinds+1]={text=choice.label,run=function()
                local items=items_for(recipe)
                if #items==1 then items[1].run()
                elseif #items>1 then open(items,#kinds>1 and kinds_menu or back)
                else feedback.show('The selected item or site is no longer available.') end
            end}
        end
    end
    rows[#rows+1]=#kinds==1 and kinds[1] or {text='Place an item here',run=kinds_menu}
end
