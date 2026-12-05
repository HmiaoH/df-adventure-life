-- Let the native x menu draw and select real items for a workshop job.
--@ module=true
local modes=df.adventure_interface_create_mode_type
local types=df.item_type
local active

local function create()
    return df.global.game.main_interface.adventure.create
end

local function raws()
    return df.global.world.raws.reactions.reactions
end

local function make_reagent(code,kind,count,preserve)
    local reagent=df.reaction_reagent_itemst:new()
    reagent.code,reagent.item_type,reagent.quantity=code,kind,count
    reagent.item_subtype,reagent.mat_type,reagent.mat_index=-1,-1,-1
    reagent.has_tool_use,reagent.metal_ore,reagent.dye_color=-1,-1,-1
    reagent.flags.PRESERVE_REAGENT=preserve
    return reagent
end

local function unused_item_type(items)
    local used={}
    for _,item in ipairs(items) do used[item:getType()]=true end
    for kind=0,types._last_item do if not used[kind] then return kind end end
end

local function detach(s)
    active=nil
    if not dfhack.isWorldLoaded() then return end
    local ui=create()
    if ui.selected_reaction==s.reaction then
        ui.open,ui.mode,ui.scrolling=false,modes.MAIN_LIST,false
        ui.selected_reaction=s.prior_reaction
        ui.current_reaction_category,ui.scroll_position=s.category,s.scroll
        ui.reagent_index,ui.number_left=0,0
        ui.valid_item_list:resize(0)
        ui.current_reagent_list:resize(0)
        ui.current_reagent_index:resize(0)
        ui.total_item_list:resize(0)
        for _,id in ipairs(s.total) do
            local item=df.item.find(id)
            if item then ui.total_item_list:insert('#',item) end
        end
    end
    local reactions=raws()
    if s.reaction.index==#reactions-1 and reactions[s.reaction.index]==s.reaction then
        reactions:erase(s.reaction.index)
        s.reaction.reagents:resize(0)
        for _,reagent in ipairs(s.reagents) do reagent:delete() end
        s.reaction:delete()
    end
end

function dismiss(owner)
    if active and active.owner==owner then detach(active) end
end

function is_active(owner)
    return active~=nil and active.owner==owner
end

function sync()
    local s=active
    if not s then return end
    if not dfhack.isMapLoaded() or not s.still_at() then
        detach(s)
        s.cancel()
        return
    end
    local ui=create()
    if ui.selected_reaction~=s.reaction then
        detach(s)
        s.cancel()
    elseif #ui.current_reagent_list>0 then
        -- The native click or shortcut selected this exact item. The
        -- workshop planner consumes it only after the whole job is confirmed.
        local item=ui.current_reagent_list[0]
        local id=item and item.id
        detach(s)
        if id and s.allowed[id] then s.choose(id) else s.cancel() end
    elseif not ui.open or ui.mode~=modes.CHOOSE_REACTION_REAGENT then
        detach(s)
        s.back()
    end
end

function input(keys)
    if active and keys.LEAVESCREEN then
        local s=active
        detach(s)
        s.back()
        return true
    end
    return false
end

function open(owner,plan,recipe_name,choose,back,cancel,still_at)
    local ui=create()
    if active or ui.open or ui.mode~=modes.MAIN_LIST then return false end
    local missing_kind=unused_item_type(plan.options)
    if not missing_kind then return false end
    local reactions=raws()
    local reaction=df.reaction:new()
    reaction.code,reaction.name,reaction.index='RESIDENT_CONTRACTS_WORKSHOP_REAGENT',recipe_name,#reactions
    -- DF records an item selection before it spends any reagents. This
    -- display reaction cannot complete: the second slot has no candidates
    -- in the temporary list, and no product is ever defined.
    local use=math.max(1,math.ceil(plan.remaining_count or 1))
    local first=make_reagent(plan.name,types.NONE,use,not not plan.preserve)
    local guard=make_reagent('Pending workshop input',missing_kind,1000000,true)
    guard.min_dimension=1000000
    reaction.reagents:insert('#',first)
    reaction.reagents:insert('#',guard)
    reactions:insert('#',reaction)
    local s={owner=owner,reaction=reaction,reagents={first,guard},total={},allowed={},
        prior_reaction=ui.selected_reaction,category=ui.current_reaction_category,scroll=ui.scroll_position,
        back=back,choose=choose,cancel=cancel,still_at=still_at}
    active=s
    for _,item in ipairs(ui.total_item_list) do s.total[#s.total+1]=item.id end
    ui.total_item_list:resize(0)
    ui.valid_item_list:resize(0)
    ui.current_reagent_list:resize(0)
    ui.current_reagent_index:resize(0)
    for _,item in ipairs(plan.options) do
        s.allowed[item.id]=true
        ui.total_item_list:insert('#',item)
        ui.valid_item_list:insert('#',item)
    end
    ui.reagent_index,ui.number_left,ui.selected_reaction=0,use,reaction
    ui.scroll_position,ui.scrolling=0,false
    ui.mode,ui.open=modes.CHOOSE_REACTION_REAGENT,true
    return true
end
