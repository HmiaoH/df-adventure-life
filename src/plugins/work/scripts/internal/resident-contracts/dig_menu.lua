--@ module=true
local hands=reqscript('internal/resident-contracts/hands')
local jobs=reqscript('internal/resident-contracts/fort_jobs')
local feedback=reqscript('internal/resident-contracts/feedback')
local interaction=reqscript('internal/resident-contracts/components').enabled('interaction')

local function row(text,run) return {text=text,run=run} end

function add_rows(rows,adv,pos,open,back)
    local choices=jobs.dig_choices(adv,pos)
    for _,choice in ipairs(jobs.surface_choices(adv,pos)) do choices[#choices+1]=choice end
    if #choices==0 then return end
    local function start(choice,id,art)
        local main=reqscript('resident-contracts')
        local book=main.get_book(adv)
        if not book then return end
        choice.tool_id,choice.art_spec=id,art
        local job,reason=jobs.begin(book,adv,choice)
        if not job then feedback.show(reason);return end
        main.save()
        if job.state=='active' then main.begin_timed_work(adv) end
    end
    local function select_tool(choice,id)
        if not choice.engraving then return start(choice,id) end
        local main=reqscript('resident-contracts')
        local book=main.get_book(adv)
        if not book then return end
        local old=book.fort_job
        if old and (old.state=='active' or old.state=='blocked') then
            feedback.show('Finish or cancel your current job first.')
            return
        end
        if hands.cart_recorded(book) then feedback.show('Let go of the cart first.');return end
        local function editor()
            reqscript('internal/resident-contracts/art_editor').open(adv,'Specify image',function(spec)
                start(choice,id,spec)
            end)
        end
        if interaction then
            local craft=reqscript('internal/resident-contracts/craft_learning')
            local spec,label=craft.image_for_surface(book,adv,choice.pos)
            if spec then
                open({row(('Use the lesson subject %s'):format(label),function() start(choice,id,spec) end),
                    row('Specify image',editor)},back)
                return
            end
        end
        editor()
    end
    for _,choice in ipairs(choices) do
        rows[#rows+1]=row(choice.label,function()
            local tools=jobs.tools_for(adv,choice)
            if #tools==0 then
                feedback.show(choice.category=='surface' and 'Hold a small knife to continue.' or 'Wield a pick to continue.')
                return
            end
            if #tools==1 then select_tool(choice,tools[1].id);return end
            local picks={}
            for _,tool in ipairs(tools) do
                picks[#picks+1]=row(('%s #%d'):format(tool.label,tool.id),function() select_tool(choice,tool.id) end)
            end
            open(picks,back)
        end)
    end
end
