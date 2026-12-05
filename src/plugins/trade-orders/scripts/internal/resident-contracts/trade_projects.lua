--@ module=true
local sites=reqscript('internal/resident-contracts/world_sites')
local ledger=reqscript('internal/resident-contracts/freight_ledger')

-- These reactions depend on commodity properties which a material line can
-- retain across map unloads. Identity-bearing inputs (e.g. a written quire)
-- must still go through their own commission and physical-item checks.
local reactions={
    BREW_DRINK_FROM_PLANT={purpose='brewing',inputs={plant=true}},
    BREW_DRINK_FROM_PLANT_GROWTH={purpose='brewing',inputs={plant=true}},
    MAKE_SLURRY_FROM_PLANT={purpose='papermaking',inputs={plant=true}},
    MAKE_SHEET_FROM_PLANT={purpose='papermaking',inputs={plant=true}},
    MAKE_QUIRE={purpose='books',inputs={sheet=true}},
    MAKE_SCROLL={purpose='books',inputs={sheet=true,['scroll rollers']=true}},
    BIND_BOOK={purpose='books',inputs={binding=true,thread=true}},
}
local native_jobs={MillPlants='milling',ConstructBuilding='construction',MilkCreature='livestock',ShearCreature='livestock',
    MakeStatue='art',ConstructStatue='art',MakeFigurine='art',MakeTotem='art',MakeCrafts='art',
    MakeWindow='construction',MakeBallistaArrowHead='military'}
local dimensions={THREAD=15000,CLOTH=10000,SHEET=10000,BAR=150,LIQUID_MISC=150,DRINK=150,POWDER_MISC=150}

local function has_string(vector,value)
    if value==nil or value=='' then return true end
    for _,v in ipairs(vector or {}) do if v==value or type(v)~='string' and v.value==value then return true end end
    return false
end

local function eligible(filter,kind,sub,mt,mi)
    if filter.item_type>=0 and filter.item_type~=kind or filter.item_subtype>=0 and filter.item_subtype~=sub
            or filter.mat_type>=0 and filter.mat_type~=mt or filter.mat_index>=0 and filter.mat_index~=mi then return false end
    local info=dfhack.matinfo.decode(mt,mi)
    if not info or not has_string(info.material.reaction_class,filter.reaction_class)
            or not has_string(info.material.reaction_product.id,filter.has_material_reaction_product) then return false end
    return dfhack.job.isSuitableMaterial(filter,mt,mi,kind) and dfhack.job.isSuitableItem(filter,kind,sub)
end

local function nearby_goods(state,town)
    local all={}
    local function add(t)
        if not t then return end
        for g,count in pairs(t.stock) do if count>=1 then all[g]=true end end
        for g in pairs(t.market_sample and t.market_sample.goods or {}) do all[g]=true end
        for _,row in pairs(t.shelf or {}) do if row.public then all[row.good]=true end end
    end
    add(town)
    for _,entry in pairs(state.consignments and state.consignments.wares or {}) do
        if entry.count>0 and entry.site==town.site then all[entry.good]=true end
    end
    for _,edge in ipairs(ledger.routes(state,town.site)) do add(state.towns[tostring(edge.site)]) end
    return all
end

function observe(state,t,site,now,book,adapter)
    local projects={}
    local goods=nearby_goods(state,t)
    local raws={}
    for _,r in ipairs(df.global.world.raws.reactions.reactions) do
        if reactions[r.code] then raws[r.code]=r end
    end
    for _,building in ipairs(df.global.world.buildings.all) do
        if #building.jobs>0 and sites.local_position(site,building.centerx,building.centery) then
            for _,job in ipairs(building.jobs) do
                local code=job.reaction_name
                local raw=raws[code]
                local kind=df.job_type[job.job_type]
                local rule=raw and reactions[code]
                local purpose=rule and rule.purpose or native_jobs[kind] or 'project'
                local worker=dfhack.job.getWorker(job)
                if job.job_items and not job.flags.suspend then
                    for slot,input in ipairs(job.job_items.elements) do
                        local reagent=raw and input.reagent_index>=0 and raw.reagents[input.reagent_index]
                        local generic=native_jobs[kind] and not raw
                        local exact=input.item_type>=0 and input.mat_type>=0 and input.mat_index>=0
                        if input.quantity>0 and (rule and reagent and rule.inputs[reagent.code]
                                or not rule and (exact or generic and input.item_type>=0)) then
                            local accepted={}
                            if exact then
                                local key=adapter.good_key(input.item_type,input.item_subtype,input.mat_type,input.mat_index)
                                if key then goods[key]=true end
                            end
                            for g in pairs(goods) do
                                local it,sub,mt,mi=adapter.decode_good(g)
                                if it and eligible(input,it,sub,mt,mi) then accepted[g]=true end
                            end
                            if next(accepted) then
                                local dim=input.reagent_index>=0 or input.min_dimension>0
                                local units=dim and dimensions[df.item_type[input.item_type]] or 1
                                local id=('job/%d/%d'):format(job.id,slot)
                                projects[id]={goods=accepted,count=math.ceil(input.quantity/(units or 1)),
                                    purpose=purpose,building=building.id,job_id=job.id,reaction=code,
                                    worker=worker and worker.hist_figure_id>=0 and worker.hist_figure_id or nil,
                                    until_tick=now+ledger.WEEK}
                            end
                        end
                    end
                end
            end
        end
    end
    for i,o in ipairs(book and book.orders or {}) do
        if o.site==site.id and o.await_materials and o.state=='active' then
            for slot,row in ipairs(o.missing_trade_inputs or {}) do
                local key=adapter.good_key(row.type,row.sub,row.mt,row.mi)
                if key then
                    local id=('commission/%s/%s/%d/%d'):format(o.owner,o.placed_at,i,slot)
                    projects[id]={good=key,count=row.count,purpose='smithing',worker=o.worker,
                        building=o.station and o.station.id,until_tick=now+ledger.WEEK}
                end
            end
        end
    end
    return projects
end
