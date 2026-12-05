-- Native personality traits and historical-figure relationships.
--@ module=true
local function clamp(value,lo,hi) return math.min(hi,math.max(lo,value)) end

function facet(personality,name)
    local index=df.personality_facet_type and df.personality_facet_type[name]
    return (index and personality and personality.traits[index] or 50)-50
end

local close={MOTHER=true,FATHER=true,CHILD=true,SPOUSE=true,LOVER=true,COMPANION=true,
    MASTER=true,APPRENTICE=true}
local good_reputation={Friendly=true,TradePartner=true,Comrade=true,Hero=true}
local bad_reputation={Murderer=true,Bully=true,Brigand=true,Thief=true,Psycho=true,EnemyFighter=true}

local function reputation(record)
    local score=0
    for _,kind in ipairs(record.attitude or {}) do
        local name=df.reputation_type[kind]
        if good_reputation[name] then score=score+5 end
        if bad_reputation[name] then score=score-12 end
    end
    return clamp(score,-24,15)
end

function visual_relationship(hf,other)
    local records=hf and hf.info and hf.info.relationships
    for _,record in ipairs(records and records.hf_visual or {}) do
        if record.histfig_id==other then return record end
    end
end

function relationship(hf,other)
    if not hf or not other or other<0 then return 0 end
    local records=hf.info and hf.info.relationships
    local score=0
    for _,link in ipairs(hf.histfig_links or {}) do
        if link.target_hf==other and close[df.histfig_hf_link_type[link:getType()]] then score=25;break end
    end
    if not records then return score end
    local function standing(r)
        return clamp((r.core.trust*3+r.core.love*2+r.core.respect-r.core.fear)//15,-40,40)+reputation(r)
    end
    local visual=visual_relationship(hf,other)
    if visual then return clamp(score+standing(visual)+clamp(visual.transient_attitude//5,-20,20),-70,70) end
    for _,r in ipairs(records.hf_historical) do
        if r.histfig_id==other then return clamp(score+standing(r),-70,70) end
    end
    return score
end
