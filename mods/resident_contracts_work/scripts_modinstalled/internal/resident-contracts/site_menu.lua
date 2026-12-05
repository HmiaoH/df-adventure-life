-- Right-click actions tied to one concrete worksite.
--@ module=true
local farm=reqscript('internal/resident-contracts/farm')
local feedback=reqscript('internal/resident-contracts/feedback')
local native_workshop=reqscript('internal/resident-contracts/native_workshop')
local hands=reqscript('internal/resident-contracts/hands')

local function row(text,run) return {text=text,run=run} end

local function supported(b)
    return b and (b:getType()==df.building_type.Workshop or b:getType()==df.building_type.Furnace
        or b:getType()==df.building_type.FarmPlot)
end

local function inside(actor,b)
    return actor.pos.z==b.z and dfhack.buildings.findAtTile(actor.pos)==b
end

local function farm_rows(rows,adv,pos,building,open,back)
    local id=building.id
    for _,action in ipairs(farm.actions(adv,pos)) do
        local function perform(item_id)
            if hands.cart_busy(adv) then feedback.show('Let go of the cart first.');return end
            local plot=farm.at(adv,pos)
            if not plot or plot.id~=id then feedback.show('The worksite is no longer here.');return end
            local _,message=farm.perform(adv,pos,action.id,item_id)
            if message then feedback.show(message) end
        end
        rows[#rows+1]=row(action.label,function()
            if action.id=='uproot' then perform();return end
            local sources,why=farm.choices(adv,pos,action.id)
            if #sources==0 then feedback.show(why);return end
            local materials={}
            for _,source in ipairs(sources) do
                materials[#materials+1]=row(source.label,function() perform(source.id) end)
            end
            open(materials,back)
        end)
    end
end

-- All pages re-resolve the building and the chosen physical item when
-- selected. A page may outlive a changed inventory or a removed building.
function add_rows(rows,adv,pos,open,back)
    local building=dfhack.buildings.findAtTile(pos)
    if not supported(building) then return end
    local id=building.id
    if building:getType()==df.building_type.FarmPlot then
        farm_rows(rows,adv,pos,building,open,back)
        return
    end
    local function resolve(stand)
        local b=df.building.find(id)
        if not b or dfhack.buildings.findAtTile(pos)~=b then
            feedback.show('The worksite is no longer here.');return
        end
        if not stand then return b end
        if not inside(adv,b) then feedback.show('Stand inside the worksite first.');return end
        if hands.cart_busy(adv) then
            feedback.show('Let go of the cart first.');return
        end
        if b:getBuildStage()~=b:getMaxBuildStage() then feedback.show('Finish construction first.');return end
        return b
    end
    if not inside(adv,building) or building:getBuildStage()~=building:getMaxBuildStage() then return end
    local main=reqscript('resident-contracts')
    local book=main.get_book(adv)
    local job=book and book.companion_workshop
    if job and job.building==id and job.state=='pending' and job.handoff then
        rows[#rows+1]=row('Cancel prepared workshop job',function()
            if not resolve(true) or book.companion_workshop~=job then return end
            open({{text=job.label,read_only=true},row('Cancel prepared workshop job',function()
                if not resolve(true) or book.companion_workshop~=job then return end
                local jobs=reqscript('internal/resident-contracts/fort_jobs')
                local cancelled,why=jobs.cancel_workshop_preparation(book,adv,job.handoff.id)
                if cancelled then main.save();feedback.show('The prepared workshop job was cancelled.')
                elseif why then feedback.show(why) end
            end)},back)
        end)
    end
    rows[#rows+1]=row('Craft at this workshop',function()
        local shop=resolve(true)
        if not shop then return end
        local opened,why=native_workshop.open(adv,shop)
        if not opened then feedback.show(why or 'The native workshop panel is unavailable.') end
    end)
end
