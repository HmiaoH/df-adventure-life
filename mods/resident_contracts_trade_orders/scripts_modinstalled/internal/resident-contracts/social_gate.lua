-- One shared judgement for whether a unit can answer, offer or settle talk.
-- Native interactions keep their own permissions; this gate only stops the
-- extension's daily replies, orders, deliveries and trades.
--@ module=true

local LINES={
    missing='That person is no longer here.',
    dead='They are dead.',
    inactive='They are not here right now.',
    asleep='They are asleep. Wake them first.',
    unconscious='They are unconscious and cannot answer.',
    stunned='They cannot talk in their current state.',
    webbed='They cannot talk in their current state.',
    suffocating='They cannot talk in their current state.',
    caged='They cannot talk in their current state.',
    combat='They are in the middle of a fight.',
    hostile='They will not talk to you now.',
    speech='They cannot communicate here.',
}

local function dead(unit)
    return not unit or dfhack.units.isDead(unit)
end

local function asleep(unit)
    local status=unit.status
    if status and status.adv_sleep_timer and status.adv_sleep_timer>0 then return true end
    local job=unit.job and unit.job.current_job
    return job~=nil and job.job_type==df.job_type.Sleep or false
end

local function fighting(unit)
    for _,action in ipairs(unit.actions or {}) do
        local kind=df.unit_action_type[action.type]
        if kind=='Attack' or kind=='Dodge' or kind=='Block' or kind=='Parry' then return true end
    end
    return false
end

local function attacked_by(unit,id)
    if not id or id<0 or not unit.status then return false end
    for _,other in ipairs(unit.status.attacker_ids or {}) do
        if other==id then return true end
    end
    return false
end

local function attacking(unit,id)
    if not id or id<0 then return false end
    for _,action in ipairs(unit.actions or {}) do
        if action.type==df.unit_action_type.Attack and action.data and action.data.attack
                and action.data.attack.target_unit_id==id then return true end
    end
    return false
end

-- Only evidence the engine already exposes is used here. The enemy status
-- cache and relationship ids are left out until a live world confirms their
-- semantics for Adventure Mode.
function hostile(unit,adv)
    local flags=unit.flags1
    if flags and (flags.active_invader or flags.marauder) then return true end
    local id=adv and adv.id or -1
    if not id or id<0 then return false end
    return attacked_by(unit,id) or (adv.status and attacked_by(adv,unit.id)) or attacking(unit,id)
end

function reason(unit,adv)
    if not unit then return 'missing' end
    if dead(unit) then return 'dead' end
    if unit.flags1.inactive then return 'inactive' end
    if asleep(unit) then return 'asleep' end
    local counters=unit.counters
    if counters then
        if counters.unconscious and counters.unconscious>0 then return 'unconscious' end
        if counters.stunned and counters.stunned>0 then return 'stunned' end
        if counters.webbed and counters.webbed>0 then return 'webbed' end
        if counters.suffocation and counters.suffocation>0 then return 'suffocating' end
    end
    if unit.flags1.caged or unit.flags1.projectile then return 'caged' end
    if hostile(unit,adv) then return 'hostile' end
    if fighting(unit) then return 'combat' end
end

-- Responding covers the ability to take part in the conversation at all.
function can_respond(unit,adv)
    local state=reason(unit,adv)
    if state=='combat' or state=='hostile' then return true,nil end
    return state==nil,state
end

-- Offering covers the extension's daily replies, orders, deliveries and trades.
function can_offer(unit,adv)
    local state=reason(unit,adv)
    return state==nil,state
end

function can_transact(unit,adv)
    return can_offer(unit,adv)
end

-- Use for a local encounter between two actors, independent of the active
-- adventurer. Callers validate the site and the reach of their interaction.
function can_interact(first,second)
    if not first or not second or first.id==second.id then return false,'missing' end
    for _,unit in ipairs{first,second} do
        local counterpart=unit==first and second or first
        local allowed,state=can_transact(unit,counterpart)
        if not allowed then return false,state end
        local world=df.global and df.global.world
        local raws=world and world.raws
        local species=raws and unit.race and raws.creatures.all[unit.race]
        local caste=species and species.caste[unit.caste]
        if caste and not caste.flags.CAN_SPEAK then return false,'speech' end
    end
    return true
end

function line(code)
    return LINES[code or 'missing'] or LINES.missing
end
