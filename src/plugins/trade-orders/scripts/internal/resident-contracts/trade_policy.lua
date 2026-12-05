-- Native jurisdiction and cultural restrictions for Adventure trade.
--@ module=true

local settlements={Town=true,Fortress=true,PlayerFortress=true,DarkFortress=true,
    MountainHalls=true,ForestRetreat=true}
local disapproved={MISGUIDED=true,SHUN=true,APPALLING=true,PUNISH_REPRIMAND=true,
    PUNISH_SERIOUS=true,PUNISH_EXILE=true,PUNISH_CAPITAL=true,UNTHINKABLE=true}
local harvested={PLANT=true,PLANT_GROWTH=true,SEEDS=true,DRINK=true,CHEESE=true,FOOD=true,EGG=true}
local animal_goods={MEAT=true,FISH=true,FISH_RAW=true,SKIN_TANNED=true,CORPSE=true,
    CORPSEPIECE=true,REMAINS=true}
local animal_mats={LEATHER=true,BONE=true,HORN=true,SHELL=true,TOOTH=true}
local refusals={
    ['closed-site']='This place has no open market today.',
    ['war']='There is no trade between our people while this fighting lasts.',
    ['enemy']='I will not bargain with an enemy of this settlement.',
    ['felled-wood']='We will take no goods made from felled trees.',
    ['animal-product']='We will take no goods made by killing animals.',
    ['sapient-remains']='We will not trade in the remains of people.',
}

local function site_of(site)
    if type(site)=='number' then return df.world_site.find(site) end
    return site
end

local function entity(id)
    if type(id)=='number' and id>=0 then return df.historical_entity.find(id) end
end

function civilization(group)
    if not group then return end
    if group.type==df.historical_entity_type.Civilization then return group end
    for _,link in ipairs(group.entity_links or {}) do
        if link.type==df.entity_entity_link_type.PARENT then
            local parent=entity(link.target)
            if parent and parent.type==df.historical_entity_type.Civilization then return parent end
        end
    end
end

function jurisdiction(site)
    site=site_of(site)
    if not site then return end
    local holder=entity(site.cur_owner_id)
    if not holder then
        local government=df.historical_entity_type.SiteGovernment
        for _,link in ipairs(site.entity_links or {}) do
            local group=link.flags.residence and entity(link.entity_id)
            if group and (not holder or group.type==government and holder.type~=government or
                    group.type==holder.type and group.id>holder.id) then holder=group end
        end
    end
    local civ=civilization(holder)
    if not holder and site.flag.SETTLED then civ=civilization(entity(site.civ_id)) end
    return holder or civ,civ
end

local function inhabitants(site)
    local ppl=site.populace
    if (site.resident_count or 0)>0 then return true end
    for _,group in ipairs(ppl and ppl.inhabitants or {}) do if group.count>0 then return true end end
    for _,id in ipairs(ppl and ppl.nemesis or {}) do
        local nem=df.nemesis_record.find(id)
        if nem and nem.figure and nem.figure.died_year<0 then return true end
    end
    return false
end

local function native_market(site)
    if site.flag.HAS_MARKET then return true end
    local kind=df.site_realization_building_type
    for _,b in ipairs(site.realization and site.realization.buildings or {}) do
        if not (b.flags.abandoned or b.flags.ruined or b.flags.cz_ruined) and
                (b.type==kind.shop_house or b.type==kind.market_square or b.type==kind.tree_house and
                df.site_realization_building_info_tree_housest:is_instance(b.building_info) and
                b.building_info.type==df.tree_house_type.MarketTree) then return true end
    end
    local world=df.global and df.global.world
    local counters=world and world.buildings and world.buildings.other.SHOP
    if counters and #counters>0 and dfhack.isMapLoaded() then
        local sites=reqscript('internal/resident-contracts/world_sites')
        for _,b in ipairs(counters) do
            if b.owner and b.shop_flags.for_sale and sites.local_position(site,b.centerx,b.centery) then return true end
        end
    end
    return false
end

function has_market(site)
    site=site_of(site)
    return site and native_market(site) or false
end

function open_site(site)
    site=site_of(site)
    if not site or site.flag.RUINED or site.flag.COMPLETELY_SUPERCEDED or
            #(site.active_site_conquest or {})>0 or #(site.active_insurrection or {})>0 or not jurisdiction(site) then
        return false
    end
    if settlements[df.world_site_type[site.type]] then
        return site.flag.SETTLED or site.flag.HAS_MARKET or inhabitants(site)
    end
    return inhabitants(site) and native_market(site)
end

local function groups(holder,civ)
    local out={}
    if holder then out[holder.id]=holder end
    if civ then out[civ.id]=civ end
    return out
end

local function unit(who)
    return who and type(who)~='number' and df.unit and df.unit.is_instance and df.unit:is_instance(who)
end

local function war(from,to)
    local diplomacy=from.relations and from.relations.diplomacy
    for _,entry in ipairs(diplomacy and diplomacy.state or {}) do
        if entry.group_id==to.id and (entry.relation==df.diplomacy_state_type.TotalWar or
                entry.relation==df.diplomacy_state_type.Skirmishing) then return true end
    end
    return false
end

function enemy_entities(from,to)
    return from and to and from.id~=to.id and (war(from,to) or war(to,from)) or false
end

local function at_war(a,b)
    for _,from in pairs(a) do
        for _,to in pairs(b) do if enemy_entities(from,to) then return true end end
    end
    return false
end

local function figure(who)
    if type(who)=='number' then return who>=0 and df.historical_figure.find(who) or nil end
    if not who then return end
    if unit(who) or type(who)=='table' and who.hist_figure_id then
        return figure(who.hist_figure_id) or {civ_id=who.civ_id}
    end
    return who
end

local function figure_groups(person)
    local out={}
    local civ=person and entity(person.civ_id)
    if civ then out[civ.id]=civ end
    for _,link in ipairs(person and person.entity_links or {}) do
        if link:getType()==df.histfig_entity_link_type.MEMBER then
            local group=entity(link.entity_id)
            if group and (group.type==df.historical_entity_type.SiteGovernment or
                    group.type==df.historical_entity_type.Civilization) then out[group.id]=group end
        end
    end
    return out
end

local function declared_enemy(person,other)
    for _,link in ipairs(person and person.entity_links or {}) do
        if other[link.entity_id] and link:getType()==df.histfig_entity_link_type.ENEMY then return true end
    end
    return false
end

function actor_trade(actor,site,merchant)
    if not open_site(site) then return false,'closed-site' end
    if unit(actor) and unit(merchant) then
        local gate=reqscript('internal/resident-contracts/social_gate')
        if gate.hostile(actor,merchant) or gate.hostile(merchant,actor) then return false,'enemy' end
    end
    local local_groups=groups(jurisdiction(site))
    local person,counterparty=figure(actor),figure(merchant)
    local a,b=figure_groups(person),figure_groups(counterparty)
    if declared_enemy(person,local_groups) or declared_enemy(person,b) or declared_enemy(counterparty,a) then
        return false,'enemy'
    end
    if at_war(a,local_groups) or at_war(a,b) or at_war(b,local_groups) then return false,'war' end
    return true
end

function route(from,to,actor)
    if not open_site(from) or not open_site(to) then return false,'closed-site' end
    if at_war(groups(jurisdiction(from)),groups(jurisdiction(to))) then return false,'war' end
    if actor then
        local ok,why=actor_trade(actor,from)
        if not ok then return ok,why end
        return actor_trade(actor,to)
    end
    return true
end

local function ethic(group,kind)
    local index=df.ethic_type[kind]
    local native=group and group.resources and group.resources.ethic
    local raw=group and group.entity_raw and group.entity_raw.ethic
    local value=index and raw and raw[index]
    local recorded=native and index and native[index]
    if recorded and recorded>=0 and (df.ethic_response[recorded]~='NOT_APPLICABLE' or value==nil) then value=recorded end
    return value and df.ethic_response[value]
end

local function add_customs(rules,group)
    if not group then return end
    local animal=ethic(group,'KILL_ANIMAL')
    rules.wood=rules.wood or disapproved[ethic(group,'KILL_PLANT')]
    rules.animal=rules.animal or disapproved[animal] or animal=='JUSTIFIED_IF_SELF_DEFENSE' or animal=='JUSTIFIED_IF_EXTREME_REASON'
    rules.trophies=rules.trophies or disapproved[ethic(group,'MAKE_TROPHY_SAPIENT')]
    rules.eat=rules.eat or disapproved[ethic(group,'EAT_SAPIENT_OTHER')]
end

local function culture(site,merchant,origin)
    local holder,civ=jurisdiction(site)
    local local_culture=civ or holder
    local rules={}
    add_customs(rules,local_culture)
    local person=figure(merchant)
    local personal=person and entity(person.civ_id)
    if personal~=local_culture then add_customs(rules,personal) end
    if origin then
        local ruler,realm=jurisdiction(origin)
        if (realm or ruler)~=local_culture and (realm or ruler)~=personal then add_customs(rules,realm or ruler) end
    end
    return rules
end

local function sapient(info)
    for _,caste in ipairs(info and info.creature and info.creature.caste or {}) do
        if caste.flags.CAN_SPEAK and caste.flags.CAN_LEARN then return true end
    end
    return false
end

local function material_reason(rules,kind,mt,mi,grown)
    if not (rules.wood or rules.animal or rules.trophies or rules.eat) or mt==nil or mi==nil then return end
    local info=dfhack.matinfo.decode(mt,mi)
    local flags=info and info.material and info.material.flags or {}
    local mats=df.builtin_mats or {}
    local cut_wood=kind=='WOOD' or mt==mats.GLASS_CLEAR or mt==mats.GLASS_CRYSTAL or
        kind=='BAR' and (mt==mats.ASH or mt==mats.POTASH or mt==mats.PEARLASH or mt==mats.COAL and mi==1) or
        kind=='LIQUID_MISC' and mt==mats.LYE or kind=='WEAPON' and info and info.mode=='inorganic' and not flags.IS_METAL or
        (not harvested[kind] and (flags.WOOD or flags.STRUCTURAL_PLANT_MAT))
    if rules.wood and not grown and cut_wood then return 'felled-wood' end
    local animal=animal_goods[kind] or kind=='BAR' and info and info.mode=='creature'
    for token in pairs(animal_mats) do animal=animal or flags[token] end
    if animal and sapient(info) and (rules.trophies or rules.eat and (kind=='MEAT' or kind=='FOOD')) then
        return 'sapient-remains'
    end
    if rules.animal and animal then return 'animal-product' end
end

function good(site,key,merchant)
    if type(key)~='string' then return false,'unknown-goods' end
    local kind,mt,mi=key:match('^([A-Z_]+):%-?%d+:(%-?%d+):(%-?%d+)$')
    if not kind then return false,'unknown-goods' end
    local why=material_reason(culture(site,merchant),kind,tonumber(mt),tonumber(mi))
    return why==nil,why
end

local function item_reason(rules,item,seen)
    if seen[item.id] then return end
    seen[item.id]=true
    local kind=df.item_type[item:getType()]
    local why=material_reason(rules,kind,item:getActualMaterial(),item:getActualMaterialIndex(),
        item.flags2 and item.flags2.grown)
    if why then return why end
    if rules.animal and item.isAnimalProduct and item:isAnimalProduct() then return 'animal-product' end
    if item.hasImprovements and item:hasImprovements() then
        for _,decoration in ipairs(item.improvements) do
            why=material_reason(rules,'decoration',decoration.mat_type,decoration.mat_index)
            if why then return why end
        end
    end
    if kind=='FOOD' then
        for _,ingredient in ipairs(item.ingredients or {}) do
            why=material_reason(rules,df.item_type[ingredient.item_type],ingredient.mat_type,ingredient.mat_index)
            if why then return why end
        end
    end
    for _,child in ipairs(dfhack.items.getContainedItems(item)) do
        why=item_reason(rules,child,seen)
        if why then return why end
    end
end

-- A consigned article can be offered while its map is unloaded. Include the
-- same secondary materials that native barter checks on the physical object.
function item_materials(item)
    local properties={}
    local function add(kind,mt,mi,grown)
        properties[#properties+1]={kind=kind,mt=mt,mi=mi,grown=grown or nil}
    end
    local kind=df.item_type[item:getType()]
    add(kind,item:getActualMaterial(),item:getActualMaterialIndex(),item.flags2 and item.flags2.grown)
    properties[1].animal=item.isAnimalProduct and item:isAnimalProduct() or nil
    if item.hasImprovements and item:hasImprovements() then
        for _,i in ipairs(item.improvements) do add('decoration',i.mat_type,i.mat_index) end
    end
    if kind=='FOOD' then
        for _,i in ipairs(item.ingredients) do add(df.item_type[i.item_type],i.mat_type,i.mat_index) end
    end
    return properties
end

function materials_allowed(site,properties,merchant)
    local rules=culture(site,merchant)
    for _,p in ipairs(properties) do
        if rules.animal and p.animal or material_reason(rules,p.kind,p.mt,p.mi,p.grown) then return false end
    end
    return true
end

function item(site,offered,merchant)
    local rules=culture(site,merchant)
    if not (rules.wood or rules.animal or rules.trophies or rules.eat) then return true end
    local why=item_reason(rules,offered,{})
    return why==nil,why
end

function barter_refusal(barter,actor,merchant,site,merchant_home)
    local ok,why=actor_trade(actor,site,merchant)
    if not ok then return refusals[why] end
    if merchant_home then
        ok,why=route(merchant_home,site,actor)
        if not ok then return refusals[why] end
    end
    local rules=culture(site,merchant,merchant_home)
    if not (rules.wood or rules.animal or rules.trophies or rules.eat) then return end
    local seen={}
    for index,offered in ipairs(barter.good[1]) do
        if barter.goodflag[1][index].selected then
            why=item_reason(rules,offered,seen)
            if why then return refusals[why] end
        end
    end
end
