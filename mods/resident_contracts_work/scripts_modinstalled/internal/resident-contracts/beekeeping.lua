--@ module=true
local trade=reqscript('internal/resident-contracts/trade')
local ok_feedback,feedback=pcall(reqscript,'internal/resident-contracts/feedback')
if not ok_feedback or not feedback or not feedback.show then feedback={show=function()end} end
local feedback=reqscript('internal/resident-contracts/feedback')
local hand=reqscript('internal/resident-contracts/hands')
local I,B=df.item_type,df.building_type
local PERM,TEMP=df.building_item_role_type.PERM,df.building_item_role_type.TEMP
local season_ticks=100800
local key='resident-contracts/beekeeping/v1'
local saved,last_tick,last_region
local species_cache={}

local function same(a,b)
    return a and b and a.x==b.x and a.y==b.y and a.z==b.z
end

local function near(a,b)
    return a.z==b.z and math.abs(a.x-b.x)<=1 and math.abs(a.y-b.y)<=1
end

local function center(b)
    return {x=b.centerx,y=b.centery,z=b.z}
end

local function now()
    return df.global.cur_year*4*season_ticks+df.global.cur_year_tick
end

local function local_pos(p,direction)
    local m=df.global.world.map
    return {x=p.x+direction*m.region_x*48,y=p.y+direction*m.region_y*48,z=p.z+direction*m.region_z}
end

local function data()
    if not saved then saved=dfhack.persistent.getWorldData(key,{hives={}}) end
    return saved.hives
end

local function save()
    dfhack.persistent.saveWorldData(key,saved)
end

function reset()
    saved,last_tick,last_region=nil,nil,nil
    species_cache={}
end

local function finished(hive)
    return hive and hive:getType()==B.Hive and hive:getBuildStage()==hive:getMaxBuildStage()
        and not dfhack.buildings.markedForRemoval(hive)
end

local function species(race)
    if species_cache[race] then return species_cache[race] end
    local raw=df.global.world.raws.creatures.all[race]
    if not raw or not raw.flags.ARTIFICIAL_HIVEABLE then return end
    local products=raw.hive_product
    if #products.item_type~=2 then return end
    local comb,jelly
    local subtype=dfhack.items.findSubtype('TOOL:ITEM_TOOL_HONEYCOMB')
    for i,typ in ipairs(products.item_type) do
        if products.number[i]~=1 then return end
        local mt,mi=products.material.mat_type[i],products.material.mat_index[i]
        if typ==I.TOOL and subtype>=0 and products.item_subtype[i]==subtype then
            comb={type=typ,subtype=subtype,mt=mt,mi=mi,time=products.time[i]}
        elseif typ==I.LIQUID_MISC then
            local material=dfhack.matinfo.decode(mt,mi)
            if material and material:getToken():match(':ROYAL_JELLY$') then
                jelly={type=typ,mt=mt,mi=mi,time=products.time[i]}
            end
        end
    end
    if comb and jelly and comb.time==jelly.time and comb.time>0 then
        local spec={comb=comb,jelly=jelly,period=comb.time}
        species_cache[race]=spec
        return spec
    end
end

local function is_colony(item)
    return item and item:getType()==I.VERMIN and item.caste<0 and item:getStackSize()>1 and species(item.race)
end

local function colony(hive)
    for _,slot in ipairs(hive.contained_items) do
        if slot.use_mode==PERM and slot.item and not slot.item.flags.removed and is_colony(slot.item) then
            return slot.item
        end
    end
end

local function matches(item,product)
    return item:getType()==product.type and (not product.subtype or item:getSubtype()==product.subtype)
        and item:getMaterial()==product.mt and item:getMaterialIndex()==product.mi
end

local function products(hive,spec)
    local comb,jelly
    for _,slot in ipairs(hive.contained_items) do
        local item=slot.item
        if slot.use_mode==TEMP and item and item.flags.in_building and not item.flags.removed then
            if matches(item,spec.comb) then comb=item end
            if matches(item,spec.jelly) then jelly=item end
        end
    end
    return comb,jelly
end

local function record(hive,bees,tick)
    local id=tostring(hive.id)
    local current=data()[id]
    if current and current.bees==bees.id then return current end
    local period=species(bees.race).period
    current={at=local_pos(center(hive),1),hive=hive.id,bees=bees.id,
        split_at=hive.hive_flags.ready_split and tick or tick+season_ticks-hive.split_timer,
        product_at=tick+period-hive.activity_timer%period}
    data()[id]=current
    return current
end

local function native_advance(hive)
    -- The same native advance runs for the two actual products and the
    -- split flag. Adventure interacts with these hives explicitly.
    local flags=hive.hive_flags
    local install,gather=flags.do_install,flags.do_gather
    flags.do_install,flags.do_gather=false,false
    local ok,why=pcall(hive.updateAction,hive)
    flags.do_install,flags.do_gather=install,gather
    if not ok then error(why) end
end

local function progress(hive,r,tick,spec)
    local comb,jelly=products(hive,spec)
    local split=tick>=r.split_at
    local due=tick>=r.product_at and not (comb and jelly)
    -- A native adventure turn also advances the building's counters. Keep
    -- the counters safely short of their next event until calendar time
    -- reaches the same raw duration used by Fortress mode.
    local function before_deadline(period,deadline)
        return math.max(0,math.min(period-math.min(1200,period),period-(deadline-tick)))
    end
    if not split then
        hive.hive_flags.ready_split=false
        hive.split_timer=before_deadline(season_ticks,r.split_at)
    end
    local finishing_split=split and not hive.hive_flags.ready_split
    if finishing_split then hive.split_timer=season_ticks-1 end
    hive.activity_timer=due and spec.period-1 or before_deadline(spec.period,r.product_at)
    if due or finishing_split then native_advance(hive) end
    if due then
        r.product_at=r.product_at+((tick-r.product_at)//spec.period+1)*spec.period
        return true
    end
end

function update()
    if not dfhack.isMapLoaded() or not dfhack.world.getAdventurer() then return end
    local m=df.global.world.map
    local region=('%d/%d/%d'):format(m.region_x,m.region_y,m.region_z)
    local tick=now()
    if tick==last_tick and region==last_region then return end
    last_tick,last_region=tick,region
    local changed=false
    local records=data()
    for id,r in pairs(records) do
        local p=local_pos(r.at,-1)
        if dfhack.maps.getTileBlock(p) then
            local hive=dfhack.buildings.findAtTile(p)
            if finished(hive) and hive.id~=r.hive then r.hive=hive.id end
            local bees=finished(hive) and hive.id==r.hive and colony(hive)
            if bees and bees.id==r.bees then
                if progress(hive,r,tick,species(bees.race)) then changed=true end
            elseif r.state~='lost' then
                r.state='lost';r.lost=tick
                if not r.notified then
                    r.notified=true
                    feedback.show('The beehive here is gone.')
                end
                changed=true
            end
        end
    end
    for id,r in pairs(records) do
        if r.state=='lost' and r.lost and tick-r.lost>28*1200 then
            records[id]=nil;changed=true
        end
    end
    if changed then save() end
end

local function wild(pos)
    for _,v in ipairs(df.global.world.event.vermin_colonies) do
        if v.amount>1 and v.flags.is_colony and not v.flags.already_deleting and not v.flags.is_roaming_colony
                and not v.item and same(v.pos,pos) and species(v.race) then return v end
    end
end

local function seen(pos)
    local designation=dfhack.maps.getTileFlags(pos)
    return designation and not designation.hidden and dfhack.maps.isTileVisible(pos)
end

local function ready_actor(a,pos)
    if not a or not near(a.pos,pos) or not seen(pos) or not dfhack.maps.canWalkBetween(a.pos,pos) then
        return nil,'Move next to the hive or colony first.'
    end
    if hand.cart_busy(a) then return nil,'Let go of the cart first.' end
    if dfhack.units.isDead(a) or a.counters.unconscious>0 or a.counters.stunned>0 or a.counters.webbed>0 or
            a.counters.suffocation>0 then return nil,'You cannot work in your current condition.' end
    if a.status2.limbs_grasp_count<=0 then return nil,'You need a working hand.' end
    if a.job.current_job then return nil,'You are already doing another job.' end
    return true
end

local function usable(a,item)
    if not item then return false end
    local f=item.flags
    if f.removed or f.in_building or f.in_job or f.hidden or f.forbid or f.garbage_collect then return false end
    local owner=dfhack.items.getOwner(item)
    return not owner or owner.id==a.id
end

local function supplies(a,predicate)
    local result,known={},{}
    local function visit(item)
        if not usable(a,item) or known[item.id] then return end
        known[item.id]=true
        if predicate(item) then result[#result+1]=item end
        for _,child in ipairs(dfhack.items.getContainedItems(item)) do visit(child) end
    end
    for _,item in ipairs(trade.inventory(a)) do visit(item) end
    local block=dfhack.maps.getTileBlock(a.pos)
    for _,id in ipairs(block and block.items or {}) do
        local item=df.item.find(id)
        if item and item.flags.on_ground and same(item.pos,a.pos) then visit(item) end
    end
    return result
end

local function available_jug(item)
    local id=dfhack.items.findSubtype('TOOL:ITEM_TOOL_JUG')
    return id>=0 and item:getType()==I.TOOL and item:getSubtype()==id and item:getStackSize()==1
        and #dfhack.items.getContainedItems(item)==0
end

local function take(a,race,amount)
    local made=dfhack.items.createItem(a,I.VERMIN,-1,race,-1,true)
    local swarm=made and made[1]
    if not swarm then return end
    -- Keep the live stack in inventory. Dropping live vermin into the map
    -- would release them through the item's native ground placement code.
    swarm.flags.removed=true
    swarm:setStackSize(amount)
    if not dfhack.items.moveToInventory(swarm,a) then dfhack.items.remove(swarm);return end
    return swarm
end

function collect(a,pos)
    local ok,why=ready_actor(a,pos)
    if not ok then return nil,why end
    local source=wild(pos)
    if not source then return nil,'The wild colony is no longer here.' end
    if not take(a,source.race,source.amount) then return nil,'Could not collect the colony.' end
    source.amount,source.visible,source.flags.triggerable=0,false,false
    return true,'You collected a wild bee colony.'
end

local function checked_hive(a,pos,id)
    local ok,why=ready_actor(a,pos)
    if not ok then return nil,why end
    local hive=dfhack.buildings.findAtTile(pos)
    if not finished(hive) or (id and hive.id~=id) then return nil,'The finished hive is no longer here.' end
    if #hive.jobs>0 then return nil,'The hive is busy.' end
    update()
    local bees=colony(hive)
    if bees then
        local existing=data()[tostring(hive.id)]
        if not existing or existing.bees~=bees.id then
            record(hive,bees,now())
            save()
        end
    end
    return hive
end

function install(a,pos,item_id,hive_id)
    local hive,why=checked_hive(a,pos,hive_id)
    if not hive then return nil,why end
    if colony(hive) then return nil,'This hive already has a colony.' end
    for _,item in ipairs(supplies(a,is_colony)) do
        if item.id==item_id then
            if not dfhack.items.moveToBuilding(item,hive,PERM,true) then return nil,'Could not install the colony.' end
            hive.activity_timer,hive.split_timer=0,0
            hive.hive_flags.ready_split=false
            record(hive,item,now())
            save()
            return true,'You installed the bee colony.'
        end
    end
    return nil,'Bring a live colony to install.'
end

local function empty_hive_near(a,source)
    for _,hive in ipairs(df.global.world.buildings.other.HIVE) do
        if hive~=source and finished(hive) and #hive.jobs==0 and not colony(hive) then
            local p=center(hive)
            if dfhack.maps.getTileBlock(p) and dfhack.maps.canWalkBetween(a.pos,p) then return true end
        end
    end
end

function split(a,pos,hive_id)
    local hive,why=checked_hive(a,pos,hive_id)
    if not hive then return nil,why end
    local bees=colony(hive)
    if not bees or not hive.hive_flags.ready_split then return nil,'This colony is still growing.' end
    if not empty_hive_near(a,hive) then return nil,'Place a reachable empty hive before splitting a colony.' end
    if not take(a,bees.race,bees:getStackSize()) then return nil,'Could not collect the colony.' end
    local tick=now()
    record(hive,bees,tick).split_at=tick+season_ticks
    hive.hive_flags.ready_split=false
    hive.split_timer=0
    save()
    return true,'You split the colony. The parent colony remains in its hive.'
end

local function release(item,move)
    local marked=item.flags.in_building
    item.flags.in_building=false
    if move(item) then return true end
    item.flags.in_building=marked
    return false
end

function harvest(a,pos,jug_id,hive_id)
    local hive,why=checked_hive(a,pos,hive_id)
    if not hive then return nil,why end
    local bees=colony(hive)
    if not bees then return nil,'This hive has no colony.' end
    local comb,jelly=products(hive,species(bees.race))
    if not comb or not jelly then return nil,'Honeycomb and royal jelly are still forming.' end
    local jug
    for _,item in ipairs(supplies(a,available_jug)) do if item.id==jug_id then jug=item;break end end
    if not jug then return nil,'Bring an empty jug.' end
    local failed='Could not gather the hive products.'
    if not release(jelly,function(item) return dfhack.items.moveToContainer(item,jug) end) then return nil,failed end
    if not release(comb,function(item) return dfhack.items.moveToGround(item,a.pos) end) then
        dfhack.items.moveToBuilding(jelly,hive,TEMP,true)
        return nil,failed
    end
    if not release(bees,dfhack.items.remove) then
        dfhack.items.moveToBuilding(jelly,hive,TEMP,true)
        dfhack.items.moveToBuilding(comb,hive,TEMP,true)
        return nil,failed
    end
    hive.activity_timer,hive.split_timer=0,0
    hive.hive_flags.ready_split=false
    data()[tostring(hive.id)]=nil
    save()
    return true,'You gathered honeycomb and royal jelly. The colony is spent.'
end

local function row(text,run)
    return {text=text,run=run}
end

local function report(_,message)
    feedback.show(message)
end

local function check_growth(a,pos,id,product)
    local hive,why=checked_hive(a,pos,id)
    if not hive then feedback.show(why);return end
    local bees=colony(hive)
    if not bees then feedback.show('This hive has no colony.');return end
    local r=data()[tostring(hive.id)]
    if product then
        local comb,jelly=products(hive,species(bees.race))
        if comb and jelly then feedback.show('Honeycomb and royal jelly are ready.');return end
    elseif hive.hive_flags.ready_split then feedback.show('This colony is ready to split.');return end
    local deadline=product and r.product_at or r.split_at
    local days=math.max(1,math.ceil((deadline-now())/1200))
    if days==1 then
        feedback.show(product and 'Honeycomb and royal jelly should be ready in about a day.'
            or 'This colony should be ready to split in about a day.')
        return
    end
    feedback.show((product and 'Honeycomb and royal jelly should be ready in about %d days.'
        or 'This colony should be ready to split in about %d days.'):format(days))
end

function add_rows(rows,a,pos,open,back)
    if not near(a.pos,pos) or not seen(pos) then return end
    if wild(pos) then
        rows[#rows+1]=row('Collect wild bee colony',function() report(collect(a,pos)) end)
    end
    local hive=dfhack.buildings.findAtTile(pos)
    if not finished(hive) then return end
    local id=hive.id
    local function tend()
        local current,reason=checked_hive(a,pos,id)
        if not current then feedback.show(reason);return end
        local bees=colony(current)
        local options={}
        local function choose(label,predicate,action,missing)
            options[#options+1]=row(label,function()
                local valid,why=checked_hive(a,pos,id)
                if not valid then feedback.show(why);return end
                local materials={}
                for _,item in ipairs(supplies(a,predicate)) do
                    local item_id=item.id
                    materials[#materials+1]=row(dfhack.items.getReadableDescription(item),function()
                        report(action(a,pos,item_id,id))
                    end)
                end
                if #materials>0 then open(materials,tend) else feedback.show(missing) end
            end)
        end
        if not bees then
            choose('Install bee colony',is_colony,install,'Bring a live colony to install.')
        else
            local comb,jelly=products(current,species(bees.race))
            if comb and jelly then
                choose('Harvest hive products (ends the colony)',available_jug,harvest,'Bring an empty jug.')
            else
                options[#options+1]=row('Check hive products',function() check_growth(a,pos,id,true) end)
            end
            if current.hive_flags.ready_split then
                options[#options+1]=row('Split bee colony',function() report(split(a,pos,id)) end)
            else
                options[#options+1]=row('Check colony growth',function() check_growth(a,pos,id,false) end)
            end
        end
        open(options,back)
    end
    rows[#rows+1]=row('Tend this hive',tend)
end
