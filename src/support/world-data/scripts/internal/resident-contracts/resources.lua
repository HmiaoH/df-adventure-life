--@ module=true
-- Site evidence for production. The regional population is a range, while a
-- plant actually loaded inside the site's bounds also proves local presence.
local function mat_pair(mt,mi) return {mt=mt,mi=mi} end

local function plant_entry(env,index,observed)
    local p=df.global.world.raws.plants.all[index]
    if not p then return end
    local defs=p.material_defs
    if observed then env.stands[index]=(env.stands[index] or 0)+1 end
    if p.flags.TREE then
        if defs.type.tree>=0 then
            env.trees[index]={name=p.name,mt=defs.type.tree,mi=defs.idx.tree}
            env.wood=env.wood or env.trees[index]
        end
        return
    end
    if env.crops[index] or defs.type.seed<0 or defs.idx.seed<0 or p.seed_plural=='' then return end
    if not (p.flags.SPRING or p.flags.SUMMER or p.flags.AUTUMN or p.flags.WINTER) then return end
    env.crops[index]={name=p.name,seeds=p.seed_plural,mt=defs.type.seed,mi=defs.idx.seed}
    local food=dfhack.matinfo.decode(defs.type.basic_mat,defs.idx.basic_mat)
    if food and (food.material.flags.EDIBLE_RAW or food.material.flags.EDIBLE_COOKED) then
        env.ingredients[#env.ingredients+1]={name=p.name,type=df.item_type.PLANT,sub=-1,mt=food.type,mi=food.index}
    else
        local seed=dfhack.matinfo.decode(defs.type.seed,defs.idx.seed)
        if seed and seed.material.flags.EDIBLE_COOKED then
            env.ingredients[#env.ingredients+1]={name=p.seed_plural,type=df.item_type.SEEDS,sub=-1,mt=seed.type,mi=seed.index}
        end
    end
end

local function geology(env,tile)
    local geo=df.global.world.world_data.geo_biomes[tile.geo_index]
    if not geo then return end
    local function cheapest(table_,index,value)
        table_[index]=math.min(table_[index] or math.huge,value)
    end
    local function inspect(index,effort)
        local raw=df.inorganic_raw.find(index)
        if not raw then return end
        local flags=raw.material.flags
        cheapest(env.mineral_cost,index,effort)
        if not env.stone and flags.IS_STONE and not raw.flags.SOIL_ANY and not flags.IS_GEM then env.stone=mat_pair(0,index) end
        if flags.IS_GEM and not env.gem then env.gem=mat_pair(0,index) end
        for i,metal in ipairs(raw.metal_ore.mat_index) do
            if raw.metal_ore.probability[i]>0 then
                env.metals[metal]=true
                cheapest(env.metal_cost,metal,effort+0.5+1-raw.metal_ore.probability[i]/100)
                env.ores[index]={name=raw.material.state_name.Solid,mt=0,mi=index}
            end
        end
    end
    local surface
    for _,layer in ipairs(geo.layers) do
        surface=surface or layer.top_height
        local depth=math.max(0,surface-layer.top_height)
        local effort=1+math.min(120,depth)/75
        inspect(layer.mat_index,effort)
        for _,vein in ipairs(layer.vein_mat) do inspect(vein,effort+0.6) end
    end
end

function at(site)
    local env={crops={},fish={},ingredients={},metals={},ores={},trees={},stands={},mineral_cost={},metal_cost={},water_tiles=0,vegetation=0,relief=0,water=false,animals=false}
    if not site then return env end
    local wd=df.global.world.world_data
    local seen_regions,seen_geo={},{}
    local low,high,n=math.huge,-math.huge,0
    for x=site.global_min_x//16,site.global_max_x//16 do
        for y=site.global_min_y//16,site.global_max_y//16 do
            local tile=dfhack.maps.getRegionBiome(x,y)
            if tile then
                env.vegetation=env.vegetation+tile.vegetation; n=n+1
                low,high=math.min(low,tile.elevation),math.max(high,tile.elevation)
                if tile.flags.has_river or tile.flags.new_lake or tile.elevation<100 then
                    env.water=true
                    env.water_tiles=env.water_tiles+1
                end
                if tile.geo_index>=0 and not seen_geo[tile.geo_index] then
                    seen_geo[tile.geo_index]=true; geology(env,tile)
                end
                local region=tile.region_id>=0 and wd.regions[tile.region_id]
                if region and not seen_regions[tile.region_id] then
                    seen_regions[tile.region_id]=true
                    for _,p in ipairs(region.population) do
                        local kind=df.world_population_type[p.type]
                        if p.count_max>0 then
                            if kind=='Bush' or kind=='Tree' then plant_entry(env,p.plant)
                            elseif kind=='Animal' then
                                local animal=df.global.world.raws.creatures.all[p.race]
                                local caste=animal and animal.caste[0]
                                if caste and not (caste.flags.CAN_LEARN or caste.flags.CAN_SPEAK) then
                                    env.animals=true
                                    for _,material in ipairs({'bone','leather'}) do
                                        if not env[material] then
                                            local m=dfhack.matinfo.find('CREATURE_MAT:'..animal.creature_id..':'..material:upper())
                                            if m then env[material]=mat_pair(m.type,m.index) end
                                        end
                                    end
                                end
                            elseif kind=='Vermin' or kind=='VerminInnumerable' then
                                local race=df.global.world.raws.creatures.all[p.race]
                                if race and race.flags.VERMIN_FISH then
                                    for ci,caste in ipairs(race.caste) do
                                        if caste.flags.FISHITEM then env.fish[p.race]={name=race.name[0],mt=p.race,mi=ci}; break end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    env.water_coverage=n>0 and env.water_tiles/n or 0
    env.vegetation=n>0 and math.floor(env.vegetation/n) or 0
    env.relief=n>0 and math.max(0,high-145)+high-low or 0
    local map=df.global.world.map
    for _,p in ipairs(df.global.world.plants.all) do
        local x,y=map.region_x+p.pos.x//48,map.region_y+p.pos.y//48
        if p.pos.x>=0 and x>=site.global_min_x and x<=site.global_max_x
            and y>=site.global_min_y and y<=site.global_max_y then plant_entry(env,p.material,true) end
    end
    if not env.water then env.fish={} end
    for _,fish in pairs(env.fish) do
        env.ingredients[#env.ingredients+1]={name=fish.name,type=df.item_type.FISH,sub=-1,mt=fish.mt,mi=fish.mi}
    end
    table.sort(env.ingredients,function(a,b) return a.name<b.name end)
    return env
end

-- Estimates are plugin game balance in fortress ticks (50 per game hour).
-- The regional measurements above are game data. Scarcity changes labor time;
-- it never invents a fish species, cultivable seed, or smeltable metal.
function gathering_ticks(env,kind,production,recipe)
    local factor=1
    local mi=recipe and recipe.mi
    if kind=='wood' or kind=='crop' or kind=='forage' or kind=='meal' then
        factor=1+(100-env.vegetation)/60
        if kind~='meal' and mi then
            -- A crop known only in the broader region takes longer to find
            -- than a stand of that exact species observed at the settlement.
            factor=factor*(1+0.7/(1+(env.stands[mi] or 0)))
        end
    elseif kind=='fish' then factor=1+(1-env.water_coverage)*1.5
    elseif kind=='metal' then factor=env.metal_cost[mi] or 3
    elseif kind=='stone' or kind=='gem' or kind=='ore' then factor=env.mineral_cost[mi] or 2.5
    elseif kind=='bone' or kind=='leather' then factor=env.animals and 1.3 or 3 end
    return math.ceil((production*3+15)*factor*(1+math.min(env.relief,100)/100))
end
