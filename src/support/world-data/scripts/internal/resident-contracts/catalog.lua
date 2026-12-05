--@ module=true
local workshops = require('dfhack.workshops')
local I, B, W = df.item_type, df.building_type, df.workshop_type

wooden_carts = {
    {code='ITEM_TOOL_WHEELBARROW',name='make wooden wheelbarrow',use='HEAVY_OBJECT_HAULING'},
    {code='ITEM_TOOL_MINECART',name='make wooden minecart',use='TRACK_CART'},
}

function wooden_cart_subtype(cart)
    local sub = dfhack.items.findSubtype('TOOL:'..cart.code)
    local def = sub >= 0 and dfhack.items.getSubtypeDef(I.TOOL,sub)
    if not def or not def.flags.WOOD_MAT then return end
    for _,use in ipairs(def.tool_use) do
        if use == df.tool_uses[cart.use] then return sub end
    end
end

function skill(unit, id)
    if not id or id < 0 then return 0 end
    return dfhack.units.getEffectiveSkill(unit, id)
end

local occupation_for_skill={CUT_STONE='STONECUTTER',CARVE_STONE='STONE_CARVER'}

-- A skill affects the work rate and quality. Only a profession authorizes
-- orders, even when world generation gives the resident other trained skills.
local function qualified(current,id)
    if not id or id<0 then return false end
    if not current or current<0 then return false end
    if id==df.job_skill.PLANT and current==df.profession.FARMER then return true end
    local named=occupation_for_skill[df.job_skill[id]]
    if named then return current==df.profession[named] end
    local attrs=df.job_skill.attrs[id]
    return attrs and current==attrs.profession or false
end

local shops = {
    Carpenter={station='Carpenters',profession='CARPENTER',zone='Carpentry'},
    StoneFurniture={station='Masons',profession='STONE_CARVER',also='STONECUTTER',zone='Stoneworking'},
    BoneCarver={station='Craftsdwarfs',profession='BONE_CARVER',zone='BoneCarving'},
    Bowyer={station='Bowyers',profession='BOWYER',zone='Bowmaking'},
    Weaponsmith={station='MetalsmithsForge',profession='WEAPONSMITH',zone='Weaponsmithing'},
    Blacksmith={station='MetalsmithsForge',profession='BLACKSMITH',zone='Blacksmithing'},
    Armorsmith={station='MetalsmithsForge',profession='ARMORER',zone='Armorsmithing'},
    MetalCraft={station='MetalsmithsForge',profession='METALCRAFTER',zone='MetalCrafting'},
    MetalFurniture={station='MetalsmithsForge',profession='BLACKSMITH',zone='Forging'},
    Leather={station='Tanners',profession='TANNER',zone='Tanning'},
    LeatherGoods={station='Leatherworks',profession='LEATHERWORKER',zone='Leatherworking'},
    LeatherClothing={station='Leatherworks',profession='LEATHERWORKER',zone='LeatherClothing'},
    Cloth={station='Loom',profession='WEAVER',zone='Cloth'},
    WovenClothing={station='Clothiers',profession='CLOTHIER',zone='ClothClothing'},
    GemCutter={station='Jewelers',profession='GEM_CUTTER',zone='GemCutting'},
}
local zones={LeatherworkingShop='LeatherGoods'}
for name,spec in pairs(shops) do
    zones[spec.zone..'Workshop'],zones[spec.zone..'Pit']=name,name
end

function map_key()
    local m=df.global.world.map
    return table.concat({m.region_x,m.region_y,m.region_z},'/')
end

local function in_site(b,site)
    if not site then return true end
    local m=df.global.world.map
    local x,y=m.region_x+b.centerx//48,m.region_y+b.centery//48
    return x>=site.global_min_x and x<=site.global_max_x and y>=site.global_min_y and y<=site.global_max_y
end

local function in_zone(zone,b)
    if zone.z==b.z and dfhack.buildings.containsTile(zone,b.centerx,b.centery) then return true end
    for _,member in ipairs(zone.contained_buildings or {}) do
        if member==b then return true end
    end
    return false
end

function shop_role(rb)
    local info=rb and rb.building_info
    if not info then return end
    if df.site_realization_building_info_shop_housest:is_instance(info) then
        return df.site_shop_type[info.type]
    end
    if df.site_realization_building_info_market_squarest and
            df.site_realization_building_info_market_squarest:is_instance(info) then
        return df.site_shop_type[info.type]
    end
    if df.site_realization_building_info_tree_housest:is_instance(info) and
            (info.type==df.tree_house_type.ShapingTree or info.type==df.tree_house_type.MarketTree) then
        return df.site_shop_type[info.shop_type]
    end
end

local function intact(rb)
    return not (rb.flags and (rb.flags.abandoned or rb.flags.ruined or rb.flags.cz_ruined))
end

function figure_shop(figure,site,role,building_id)
    if not figure or not site or not df.histfig_site_link_type then return end
    for _,link in ipairs(figure.site_links or {}) do
        if link.site==site.id and link:getType()==df.histfig_site_link_type.HOME_SITE_REALIZATION_BUILDING then
            for _,rb in ipairs(site.realization and site.realization.buildings or {}) do
                local kind=shop_role(rb)
                if rb.id==link.sub_id and (not building_id or rb.id==building_id) and intact(rb) and
                        kind and kind~='NONE' and (not role or kind==role) then return rb.id end
            end
        end
    end
    if not df.site_building_profile_type then return end
    for _,property in ipairs(site.property_ownership or {}) do
        if property.profile==df.site_building_profile_type.SRB and property.owner_hfid==figure.id then
            for _,rb in ipairs(site.realization and site.realization.buildings or {}) do
                local kind=shop_role(rb)
                if rb.id==property.property_index and (not building_id or rb.id==building_id) and intact(rb) and
                        kind and kind~='NONE' and (not role or kind==role) then return rb.id end
            end
        end
    end
end

function has_shop(site,role)
    for _,rb in ipairs(site.realization and site.realization.buildings or {}) do
        if intact(rb) and shop_role(rb)==role then return true end
    end
    return false
end

local function profession_allowed(unit,spec)
    local name=df.profession[dfhack.units.getProfession(unit)]
    return name==spec.profession or spec.also and name==spec.also
end

function smith_profession(profession)
    local name=df.profession[profession]
    return name=='ARMORER' or name=='WEAPONSMITH' or name=='BLACKSMITH' or name=='METALCRAFTER'
end

local function shop_owner(unit,zone,counters)
    if zone.assigned_unit_id==unit.id then return true,true end
    for _,id in ipairs(zone.assigned_units or {}) do if id==unit.id then return true,true end end
    local has_owner=(zone.assigned_unit_id or -1)>=0 or #(zone.assigned_units or {})>0
    for _,counter in ipairs(counters) do
        if counter.owner and in_zone(zone,counter) then
            if counter.owner.id==unit.id then return true,true end
            has_owner=true
        end
    end
    return not has_owner
end

local function shop_areas(unit,site)
    local list,realization,by_zone,counters={},{},{},{}
    if not site then return list end
    local figure=unit.hist_figure_id and unit.hist_figure_id>=0 and df.historical_figure and df.historical_figure.find(unit.hist_figure_id)
    local figure_shops={}
    for _,rb in ipairs(site.realization and site.realization.buildings or {}) do
        realization[rb.id]=rb
        if rb.civzone_id and rb.civzone_id>=0 then by_zone[rb.civzone_id]=rb end
    end
    for _,b in ipairs(df.global.world.buildings.all) do
        if B.Shop and b:getType()==B.Shop and in_site(b,site) then counters[#counters+1]=b end
    end
    for _,b in ipairs(df.global.world.buildings.all) do
        if b:getType()==B.Civzone and in_site(b,site) then
            local zone_type=df.civzone_type[b.type]
            local named=zones[zone_type]
            -- Generated shop houses can be exposed as Home zones. Only use
            -- a Home when it resolves to this site's native realization.
            local rb=by_zone[b.id] or (named or zone_type=='Shop' or zone_type=='Home') and
                realization[b.site_realization_building_id]
            local realized=shop_role(rb)
            local name=realized or named
            local spec=name and shops[name]
            if spec and (not rb or intact(rb)) then
                local m=df.global.world.map
                local profession=profession_allowed(unit,spec)
                local owner,registered=shop_owner(unit,b,counters)
                if rb and figure then
                    if figure_shops[name]==nil then figure_shops[name]=figure_shop(figure,site,name) or false end
                    if figure_shops[name]==rb.id then owner,registered=true,true end
                end
                -- The actual assignment or deed outranks a resident's civ of
                -- origin, which can remain foreign after migration.
                local allowed=profession and owner and
                    (registered or not site.civ_id or site.civ_id<0 or unit.civ_id==site.civ_id)
                list[#list+1]={zone=b,spec=spec,allowed=allowed,profession=profession,registered=registered,
                    identity={role=name,site=site.id,site_owner=site.cur_owner_id,
                    realization=rb and rb.id,zone_x=m.region_x*48+b.centerx,zone_y=m.region_y*48+b.centery,
                    zone_z=m.region_z+b.z}}
            end
        end
    end
    return list
end

local function accepts_workshop(spec,sub)
    return sub==W[spec.station] or spec.station=='MetalsmithsForge' and sub==W.MagmaForge
end

local function building_kind(b,areas)
    local kind=b:getType()
    if kind==B.Workshop or kind==B.Furnace then
        if b:getBuildStage()~=b:getMaxBuildStage() or dfhack.buildings.markedForRemoval and
                dfhack.buildings.markedForRemoval(b) then return end
        local sub=b:getSubtype()
        local shop,belongs
        for _,area in ipairs(areas) do
            if kind==B.Workshop and accepts_workshop(area.spec,sub) and in_zone(area.zone,b) then
                belongs=true
                if area.allowed and (not shop or area.identity.realization and not shop.realization) then
                    shop=area.identity
                end
            end
        end
        if not belongs or shop then return kind,sub,b:getCustomType(),shop end
    elseif kind==B.Civzone then
        if df.civzone_type[b.type]=='Kitchen' then return B.Workshop,W.Kitchen,-1 end
        for _,area in ipairs(areas) do
            if area.zone==b and area.allowed and area.spec.station~='MetalsmithsForge' then
                -- Legacy area-based work remains available. Exact native jobs
                -- still require the corresponding completed physical workshop.
                return B.Workshop,W[area.spec.station],-1
            end
        end
    end
end

local function work_position(unit,b)
    local center={x=b.centerx,y=b.centery,z=b.z}
    if dfhack.buildings.containsTile(b,center.x,center.y) and dfhack.maps.canWalkBetween(unit.pos,center) then
        return center
    end
    -- For a real workshop DF records its unique operating tile as the center.
    -- A town craft zone represents an entire room, sometimes of irregular shape.
    if b:getType()~=B.Civzone then return end
    for x=b.x1,b.x2 do
        for y=b.y1,b.y2 do
            local pos={x=x,y=y,z=b.z}
            if dfhack.buildings.containsTile(b,x,y) and dfhack.maps.canWalkBetween(unit.pos,pos) then return pos end
        end
    end
end

local function descriptor(unit,b,site,areas)
    local m=df.global.world.map
    if not in_site(b,site) then return end
    local kind,sub,custom,shop=building_kind(b,areas)
    if kind==nil or sub==nil or custom==nil then return end
    local pos=work_position(unit,b)
    if not pos then return end
    return {kind=kind,sub=sub,custom=custom,pos=pos,id=b.id,map=map_key(),shop=shop,
        gx=m.region_x*48+b.centerx, gy=m.region_y*48+b.centery,
        gz=m.region_z+b.z}
end

function stations(unit,site)
    local ret,areas={},shop_areas(unit,site)
    for _,b in ipairs(df.global.world.buildings.all) do
        local s=descriptor(unit,b,site,areas)
        if s then ret[#ret+1]=s end
    end
    local function dist(s)
        return math.abs(s.pos.x-unit.pos.x)+math.abs(s.pos.y-unit.pos.y)+4*math.abs(s.pos.z-unit.pos.z)
    end
    table.sort(ret,function(a,b)
        if (a.shop~=nil)~=(b.shop~=nil) then return a.shop~=nil end
        local da,db=dist(a),dist(b)
        return da<db or (da==db and a.id<b.id)
    end)
    return ret
end

function same_shop(a,b)
    return not a or b and a.role==b.role and a.site==b.site and a.realization==b.realization and
        a.site_owner==b.site_owner and a.zone_x==b.zone_x and a.zone_y==b.zone_y and a.zone_z==b.zone_z
end

function smithy(station)
    return station.kind==B.Workshop and (station.sub==W.MetalsmithsForge or station.sub==W.MagmaForge)
end

function registered_shop(unit,site,role)
    local best,dist
    for _,area in ipairs(shop_areas(unit,site)) do
        if area.allowed and area.registered and (not role or area.identity.role==role) then
            local z,p=area.zone,unit.pos
            local inside=z.z==p.z and dfhack.buildings.containsTile(z,p.x,p.y)
            local d=inside and 0 or math.abs(z.centerx-p.x)+math.abs(z.centery-p.y)+4*math.abs(z.z-p.z)
            if not dist or d<dist then best,dist=area.identity,d end
        end
    end
    return best
end

function near_shop(unit,site,shop)
    for _,area in ipairs(shop_areas(unit,site)) do
        if area.allowed and area.registered and same_shop(shop,area.identity) then
            local b,p=area.zone,unit.pos
            local x=math.max(b.x1,math.min(b.x2,p.x))
            local y=math.max(b.y1,math.min(b.y2,p.y))
            if b.z==p.z and math.abs(x-p.x)+math.abs(y-p.y)<=4 then return true end
        end
    end
    return false
end

function shop_position(unit,site,shop)
    for _,area in ipairs(shop_areas(unit,site)) do
        if area.allowed and area.registered and same_shop(shop,area.identity) then
            return work_position(unit,area.zone)
        end
    end
end

-- Re-resolve an agreed workplace after scrolling or re-entering a procedural
-- site. An unrelated workshop with a recycled building ID cannot fulfill it.
function resolve(unit,site,s)
    local function match(candidate)
        return candidate and candidate.kind==s.kind and candidate.sub==s.sub and candidate.custom==s.custom and
            same_shop(s.shop,candidate.shop) and
            (not s.gx or (candidate.gx==s.gx and candidate.gy==s.gy and candidate.gz==s.gz))
    end
    local b=df.building.find(s.id)
    if b then
        local candidate=descriptor(unit,b,site,shop_areas(unit,site))
        if match(candidate) then return candidate end
    end
    if not s.shop and s.map==map_key() and not b then return end
    for _,candidate in ipairs(stations(unit,site)) do
        if match(candidate) then return candidate end
    end
end

function shop_facilities(station,building)
    if not smithy(station) then return true end
    local anvil=false
    for _,slot in ipairs(building.contained_items) do
        local item=slot.item
        if item and slot.use_mode==df.building_item_role_type.PERM and item:getType()==I.ANVIL and
                not item.flags.removed and not item.flags.garbage_collect then anvil=true;break end
    end
    if not anvil then return nil,'This smithy needs a working forge with an installed anvil.' end
    if station.sub==W.MagmaForge then
        for x=building.x1,building.x2 do
            for y=building.y1,building.y2 do
                if (x~=building.centerx or y~=building.centery) and dfhack.buildings.containsTile(building,x,y) then
                    local des=dfhack.maps.getTileFlags(x,y,building.z-1)
                    if des and des.liquid_type and des.flow_size>=4 then return true end
                end
            end
        end
        return nil,'This smithy needs magma beneath the forge.'
    end
    return true
end

function shop_status(unit,site,reachable)
    local reason,working
    for _,station in ipairs(reachable or stations(unit,site)) do
        if smithy(station) and smith_profession(dfhack.units.getProfession(unit)) then
            local building=df.building.find(station.id)
            if building then
                local ready,missing=shop_facilities(station,building)
                if ready then working=true end
                reason=missing or reason
            end
        end
    end
    if working then return end
    if reason then return reason end
    if dfhack.units.getProfession(unit)==df.profession.WEAVER then
        for _,s in ipairs(reachable or stations(unit,site)) do
            local b=s.sub==W.Loom and df.building.find(s.id)
            if b and b:getType()==B.Workshop then return 'I need suitable thread for a full piece of cloth.' end
        end
        return 'I need a working loom here to weave your cloth.'
    end
    local unauthorized
    for _,area in ipairs(shop_areas(unit,site)) do
        if area.spec.station=='MetalsmithsForge' then
            if area.allowed then
                return 'There is no usable forge for orders at this shop or nearby.'
            end
            local pos=unit.pos
            if pos.z==area.zone.z and dfhack.buildings.containsTile(area.zone,pos.x,pos.y) then
                unauthorized=area.profession and 'I am not authorized to use this smithy.' or
                    'This smithy works in a different trade.'
            end
        end
    end
    return unauthorized
end

local function stock(kind)
    local token=({wood='PLANT_MAT:OAK:WOOD',stone='INORGANIC:GRANITE',bone='CREATURE_MAT:COW:BONE',metal='INORGANIC:IRON',
        leather='CREATURE_MAT:COW:LEATHER',gem='INORGANIC:ROCK_CRYSTAL'})[kind]
    local m=token and dfhack.matinfo.find(token)
    if not m and kind=='wood' then
        for _,p in ipairs(df.global.world.raws.plants.all) do
            m=dfhack.matinfo.find('PLANT_MAT:'..p.id..':WOOD')
            if m then break end
        end
    end
    return m
end

local function add(out,seen,r)
    if not r.mat or r.type < 0 or r.skill < 0 then return end
    r.mt,r.mi=r.mat.type,r.mat.index
    r.mat=nil
    local k=table.concat({r.type,r.sub,r.mt,r.mi,r.station and r.station.sub or -1,r.skill},'/')
    if not seen[k] then seen[k]=true; out[#out+1]=r end
end

local function reaction_row(rx,station)
    if #rx.products~=1 then return end
    local p=rx.products[0]
    if not df.reaction_product_itemst:is_instance(p) or p.probability~=100 or p.count<1 or
        p.item_type<0 or not p.flags.GET_MATERIAL_SAME then return end
    local input,edge,kind
    for i,r in ipairs(rx.reagents) do
        if not df.reaction_reagent_itemst:is_instance(r) or r.quantity~=1 then return end
        if r.flags.PRESERVE_REAGENT and r.flags3.edged then edge=true
        elseif not input and not r.flags.PRESERVE_REAGENT and r.code==p.get_material.reagent_code then
            input=i
            if r.item_type==I.WOOD then kind='wood'
            elseif r.item_type==I.BOULDER then kind='stone'
            elseif r.flags2.bone then kind='bone' end
        else return end
    end
    if not kind then return end
    return {name=rx.name,type=p.item_type,sub=p.item_subtype,count=p.count,skill=rx.skill,
        source='reaction',reaction=rx.index,code=rx.code,reagent=input,kind=kind,edge=edge,station=station,mat=stock(kind)}
end

local function tanning_row(rx,station,unit)
    if rx.skill~=df.job_skill.TANNER or station.sub~=W.Tanners
        or #rx.products~=1 or #rx.reagents~=1 then return end
    local p,r=rx.products[0],rx.reagents[0]
    if not df.reaction_product_itemst:is_instance(p) or not df.reaction_reagent_itemst:is_instance(r)
        or p.item_type~=I.SKIN_TANNED or p.probability~=100 or p.count~=1
        or not p.flags.GET_MATERIAL_PRODUCT or p.get_material.product_code~='TAN_MAT'
        or p.get_material.reagent_code~=r.code or r.quantity~=1 or r.flags.PRESERVE_REAGENT
        or not r.flags1.unrotten or not r.flags2.body_part or r.has_material_reaction_product~='TAN_MAT' then return end
    local civ=df.historical_entity.find(unit.civ_id)
    if not civ or not civ.entity_raw then return end
    -- A customer supplies an actual hide. Its native TAN_MAT linkage determines
    -- the output, including in worlds with different creatures and materials.
    for _,id in ipairs(civ.entity_raw.workshops.permitted_reaction_id) do
        if id==rx.index then
            return {name=rx.name,type=p.item_type,sub=p.item_subtype,count=p.count,skill=rx.skill,kind='tanning',
                source='reaction',reaction=rx.index,code=rx.code,reagent=0,station=station,needs_material=true}
        end
    end
end

-- Read product types from DF's job metadata and inputs from the workshop
-- directory. Several furniture jobs have a shared or missing skill in job_type;
-- the actual operating profession depends on the workshop and material.
local workshop_material={
    Carpenters={kind='wood',skill='CARPENTRY'}, Masons={kind='stone',skill='CARVE_STONE'},
    Mechanics={kind='stone',skill='MECHANICS'}, Leatherworks={kind='leather',skill='LEATHERWORK'},
    Jewelers={kind='gem',skill='CUTGEM'}, Siege={kind='wood',skill='SIEGECRAFT'},
}

local function workshop_skill(sub,attr,spec)
    if sub==W.Masons and attr.skill>=0 then return attr.skill end
    return df.job_skill[spec.skill]
end

local function builtins(out,seen,s,profession)
    if s.kind~=B.Workshop then return end
    local spec=workshop_material[W[s.sub]]
    if not spec then return end
    local carpentry = df.job_skill.CARPENTRY
    if s.sub==W.Carpenters and qualified(profession,carpentry) then
        for _,cart in ipairs(wooden_carts) do
            local sub = wooden_cart_subtype(cart)
            if sub then
                add(out,seen,{name=cart.name,type=I.TOOL,sub=sub,skill=carpentry,kind='wood',
                    material_flag='WOOD',count=1,station=s,mat=stock('wood'),source='fortress',
                    job='MakeTool',subtype_code=cart.code})
            end
        end
    end
    local defs=workshops.jobs_workshop[s.sub] or {}
    for _,entry in ipairs(defs) do
        local f=entry.job_fields
        local attr=f and df.job_type.attrs[f.job_type]
        if attr and attr.item>=0 and #entry.items==1 and dfhack.items.getSubtypeCount(attr.item)<0 then
            local craft_skill=workshop_skill(s.sub,attr,spec)
            local job,product=df.job_type[f.job_type],attr.item
            if s.sub==W.Leatherworks and job=='ConstructChest' and I.BAG then job,product='ConstructBag',I.BAG end
            local count=product==I.BLOCKS and 4 or s.sub==W.Leatherworks and job=='MakeFlask' and 3 or 1
            if qualified(profession,craft_skill) then
                add(out,seen,{name=entry.name,type=product,sub=-1,skill=craft_skill,kind=spec.kind,
                    count=count,station=s,mat=stock(spec.kind),source='fortress',job=job})
            end
        end
    end
end

-- Forge jobs draw their subtypes from the worker's civilization. Unlike
-- furniture, the item type alone cannot identify a finished weapon or armor.
local forge_jobs={
    MakeWeapon='weapon_type', MakeShield='shield_type', MakeArmor='armor_type',
    MakeHelm='helm_type', MakePants='pants_type',
}

-- Item instances do not retain the recipe that produced them. Look up the
-- possible making skills from the same job definitions used by the catalog.
local product_skills={}
function appraisal_expertise(unit,kind,item_type)
    if not product_skills[kind] then
        local by_type={}
        local function record(product,sk)
            if product<0 or not sk or sk<0 then return end
            by_type[product]=by_type[product] or {}
            by_type[product][sk]=true
        end
        for name,spec in pairs(workshop_material) do
            if spec.kind==kind then
                local sub=W[name]
                for _,entry in ipairs(workshops.jobs_workshop[sub] or {}) do
                    if entry.job_fields and #entry.items==1 then
                        local attr=df.job_type.attrs[entry.job_fields.job_type]
                        record(attr.item,workshop_skill(sub,attr,spec))
                    end
                end
            end
        end
        if kind=='metal' then
            for job in pairs(forge_jobs) do
                local attr=df.job_type.attrs[df.job_type[job]]
                record(attr.item,attr.skill_metal)
            end
        end
        product_skills[kind]=by_type
    end
    local candidates=product_skills[kind][item_type]
    if not candidates then return end
    local best=0
    for sk in pairs(candidates) do best=math.max(best,skill(unit,sk)) end
    return best
end

local function profession_products(out,profession,site,env,stations)
    local function add_product(name,typ,sub,mat,sk,kind,job,extra)
        local r={name=name,type=typ,sub=sub,mt=mat.mt,mi=mat.mi,count=1,
            skill=sk,kind=kind,job=job,source='occupation'}
        for key,value in pairs(extra or {}) do r[key]=value end
        out[#out+1]=r
    end
    local kitchen,stonework,fishery
    for _,s in ipairs(stations) do
        if s.kind==B.Workshop then
            if s.sub==W.Kitchen then kitchen=s end
            if s.sub==W.Fishery then fishery=s end
            if s.sub==W.Craftsdwarfs or s.sub==W.Masons then stonework=stonework or s end
        end
    end
    if qualified(profession,df.job_skill.PLANT) then
        for _,crop in pairs(env.crops) do
            add_product('gather '..crop.seeds,I.SEEDS,-1,crop,df.job_skill.PLANT,'crop','PlantSeeds',{stack=5})
        end
    end
    if qualified(profession,df.job_skill.FISH) then
        for _,fish in pairs(env.fish) do
            add_product('catch '..fish.name,I.FISH_RAW,-1,fish,df.job_skill.FISH,'fish','Fish')
        end
    end
    if qualified(profession,df.job_skill.PROCESSFISH) and fishery then
        for _,fish in pairs(env.fish) do
            add_product('clean '..fish.name,I.FISH,-1,fish,df.job_skill.PROCESSFISH,'fish','PrepareRawFish',{station=fishery})
        end
    end
    if qualified(profession,df.job_skill.HERBALISM) then
        for _,plant in ipairs(env.ingredients) do
            if plant.type==I.PLANT then
                add_product('forage for '..plant.name,I.PLANT,-1,plant,df.job_skill.HERBALISM,'forage','GatherPlants')
            end
        end
    end
    if qualified(profession,df.job_skill.WOODCUTTING) then
        for _,tree in pairs(env.trees) do
            add_product('cut '..tree.name..' timber',I.WOOD,-1,tree,df.job_skill.WOODCUTTING,'wood','FellTree')
        end
    end
    if qualified(profession,df.job_skill.MINING) then
        for _,ore in pairs(env.ores) do
            add_product('mine '..ore.name,I.BOULDER,-1,ore,df.job_skill.MINING,'ore','Dig')
        end
    end
    if qualified(profession,df.job_skill.COOK) and kitchen then
        for subtype,def in ipairs(df.global.world.raws.itemdefs.food) do
            local count=def.level
            if count>=2 and count<=#env.ingredients then
                -- Rotate the ingredients between native meal types; the actual
                -- FOOD item will carry this list of distinct edible inputs.
                local ingredients={}
                for i=1,count do ingredients[i]=env.ingredients[(subtype+i-1)%#env.ingredients+1] end
                add_product('prepare '..ingredients[1].name..' '..def.name,I.FOOD,subtype,
                    ingredients[1],df.job_skill.COOK,'meal','PrepareMeal',{ingredients=ingredients,station=kitchen})
            end
        end
    end
    if qualified(profession,df.job_skill.ENGRAVE_STONE) and stonework and env.stone then
        for _,sign in ipairs({{'general market','GeneralImportsSign'},{'carpenter','CarpenterShopSign'},
            {'stone furniture','StoneFurnitureShopSign'}}) do
            local intent=df.slab_engraving_type[sign[2]]
            if intent then
                add_product('engrave a '..sign[1]..' sign',I.SLAB,-1,env.stone,df.job_skill.ENGRAVE_STONE,
                    'stone','EngraveSlab',{engraving=intent,inscription='A '..sign[1]..' sign for '..dfhack.translation.translateName(site.name,true),
                    station=stonework})
            end
        end
    end
end

function list(unit,site,personal,native_rows)
    local out,seen={},{}
    if not personal and not site then return out end
    local profession=not personal and dfhack.units.getProfession(unit)
    local available,kinds,reachable={},{},{}
    if not personal then
        reachable=stations(unit,site)
        for _,s in ipairs(reachable) do
            local k=table.concat({s.kind,s.sub,s.custom},'/')
            if not kinds[k] then kinds[k]=true; available[#available+1]=s end
        end
    end
    local function eligible(sk) return personal or qualified(profession,sk) end
    for _,rx in ipairs(df.global.world.raws.reactions.reactions) do
        if eligible(rx.skill) and rx.skill>=0 then
            local tanning=rx.code=='TAN_A_HIDE'
            if #rx.building.type==0 and rx.flags.ADVENTURE_MODE_ENABLED then
                local r=reaction_row(rx,nil)
                if r then add(out,seen,r) end
            elseif not personal and (rx.flags.ADVENTURE_MODE_ENABLED or rx.flags.FORTRESS_MODE_ENABLED
                or (tanning and rx.flags.AUTOMATIC)) then
                for _,s in ipairs(available) do
                    for k,kind in ipairs(rx.building.type) do
                        if kind==s.kind and rx.building.subtype[k]==s.sub and rx.building.custom[k]==s.custom then
                            if tanning then
                                local r=tanning_row(rx,s,unit)
                                if r then out[#out+1]=r end
                            else
                                local r=reaction_row(rx,s)
                                if r then add(out,seen,r) end
                            end
                        end
                    end
                end
            end
        end
    end
    for _,s in ipairs(available) do
        builtins(out,seen,s,profession)
    end
    local native_reason
    if not personal and site then
        local rules=reqscript('internal/resident-contracts/resident_order_rules')
        local resources=reqscript('internal/resident-contracts/resources')
        local env=resources.at(site)
        -- Regional wood, bedrock and gems replace the generic catalog sample.
        -- Ore-bearing geological layers determine which metals can be smelted.
        for i=#out,1,-1 do
            local r=out[i]
            local mat=env[r.kind]
            if r.kind=='metal' then
                local preferred
                for index in pairs(env.metals) do
                    local metal=df.inorganic_raw.find(index)
                    if metal and (not r.material_flag or metal.material.flags[r.material_flag]) then
                        if index==r.mi then preferred=index; break end
                        if not preferred or index<preferred then preferred=index end
                    end
                end
                if preferred then r.mt,r.mi=0,preferred else r.needs_material=true end
            elseif type(mat)=='table' and mat.mt then r.mt,r.mi=mat.mt,mat.mi
            elseif r.kind=='wood' or r.kind=='gem' or r.kind=='stone' or r.kind=='bone' or r.kind=='leather' then r.needs_material=true end
        end
        profession_products(out,profession,site,env,available)
        local policies=rules.for_profession(profession)
        for index=#out,1,-1 do
            local r=out[index]
            r.policy=rules.policy_for(policies,r)
            if not r.policy then table.remove(out,index)
            else
                local material=r.policy.material and dfhack.matinfo.find(r.policy.material)
                if r.policy.material then
                    if not material then table.remove(out,index)
                    elseif r.mt~=material.type or r.mi~=material.index then r.needs_material=true end
                end
                local work=rules.work_ticks(skill(unit,r.skill),r)
                r.gather_ticks=resources.gathering_ticks(env,r.kind,work,r)
            end
        end
        if native_rows then
            local rows,reason=native_rows(unit,site,reachable,policies)
            native_reason=reason
            for _,r in ipairs(rows) do out[#out+1]=r end
        end
    end
    table.sort(out,function(a,b) return a.name<b.name end)
    return out,not personal and #out==0 and (native_reason or shop_status(unit,site,reachable)) or nil
end

function can_make(unit,r)
    local profession=dfhack.units.getProfession(unit)
    if type(r)=='table' and r.profession then return r.profession==profession end
    return qualified(profession,r.skill)
end

function tanned_material(item)
    if item:getType()~=I.CORPSEPIECE or item.flags.rotten then return end
    local creature=df.global.world.raws.creatures.all[item.race]
    local caste=creature and creature.caste[item.caste]
    if not caste or caste.flags.CAN_LEARN or caste.flags.CAN_SPEAK then return end
    local skin=dfhack.matinfo.decode(item:getActualMaterial(),item:getActualMaterialIndex())
    local products=skin and skin.material.reaction_product
    for i,id in ipairs(products and products.id or {}) do
        if id.value=='TAN_MAT' then
            local m=dfhack.matinfo.decode(products.material.mat_type[i],products.material.mat_index[i])
            if m and m.material.flags.LEATHER then return m end
        end
    end
end

function output_material(r,item)
    if not item then return r.mt,r.mi end
    if r.kind=='tanning' then
        local m=tanned_material(item)
        assert(m,'The supplied material has changed.')
        return m.type,m.index
    end
    return item:getActualMaterial(),item:getActualMaterialIndex()
end

function matches(r,item)
    if r.policy and r.policy.material then
        local mat=dfhack.matinfo.find(r.policy.material)
        if not mat or item:getActualMaterial()~=mat.type or item:getActualMaterialIndex()~=mat.index then return false end
    end
    if r.source=='occupation' and not r.engraving then return false end
    if r.reaction then
        local rx=df.global.world.raws.reactions.reactions[r.reaction]
        if not rx or (r.kind=='tanning' and not tanned_material(item)) then return false end
        return rx.reagents[r.reagent]:matchesRoot(item,rx.index)
    end
    if item:getType()~=({wood=I.WOOD,stone=I.BOULDER,metal=I.BAR,leather=I.SKIN_TANNED,gem=I.ROUGH})[r.kind] then
        return false
    end
    local flag=r.material_flag or ({gem='IS_GEM',stone='IS_STONE',leather='LEATHER'})[r.kind]
    if not flag then return true end
    local mat=dfhack.matinfo.decode(item)
    return mat and mat.material.flags[flag]

end

function has_edge(r,items)
    if not r.edge then return true end
    for _,it in ipairs(items) do
        if it:getSharpness()>0 then return true end
    end
    return false
end
