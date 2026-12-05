-- Native papermaking and binding need the same item checks in every Adventure workshop.
--@ module=true
local I=df.item_type
local medium=reqscript('internal/resident-contracts/written_items').medium
local raw_recipes={MAKE_SHEET_FROM_PLANT=true,MAKE_SLURRY_FROM_PLANT=true,PRESS_PLANT_PAPER=true,
    MAKE_QUIRE=true,MAKE_SCROLL=true,BIND_BOOK=true}

function raw_filter(code)
    return raw_recipes[code] or false
end

function workshop_recipe(recipe)
    if raw_filter(recipe.reaction) then return true end
    if recipe.button.jobtype==df.job_type.ProcessPlants and recipe.products[1]==I.THREAD then return true end
    local subtype=recipe.button.subtype
    if subtype<0 or recipe.products[1]~=I.TOOL then return false end
    return subtype==dfhack.items.findSubtype('TOOL:ITEM_TOOL_BOOK_BINDING') or
        subtype==dfhack.items.findSubtype('TOOL:ITEM_TOOL_SCROLL_ROLLERS')
end

function products_for(reaction)
    local code=reaction.code
    if code~='MAKE_SCROLL' and code~='BIND_BOOK' then return end
    local product= #reaction.products==2 and reaction.products[0]
    local improve= #reaction.products==2 and reaction.products[1]
    if not product or not df.reaction_product_itemst:is_instance(product) or
            not df.reaction_product_item_improvementst:is_instance(improve) or product.count~=1 or
            product.probability~=100 or improve.probability~=100 then return end
    if code=='BIND_BOOK' and product.item_type==I.BOOK and improve.improvement_type==df.improvement_type.PAGES then return {I.BOOK} end
    if code=='MAKE_SCROLL' and product.item_type==I.TOOL and product.item_subtype==dfhack.items.findSubtype('TOOL:ITEM_TOOL_SCROLL') and
            improve.improvement_type==df.improvement_type.ITEMSPECIFIC and
            improve.improvement_specific_type==df.itemimprovement_specific_type.ROLLERS then return {I.TOOL} end
end

function matches_product(code,item)
    if code=='MAKE_SCROLL' then return medium(item)=='scroll' end
    if code=='MAKE_QUIRE' then return medium(item)=='quire' end
    if code=='BIND_BOOK' then return item:getType()==I.BOOK and item:hasWriting() end
    return true
end

function artifact_input(code,item)
    return code=='BIND_BOOK' and medium(item)=='quire' and item:hasWriting()
end

function finish_binding(item)
    if item:getType()~=I.BOOK then return end
    for _,improvement in ipairs(item.improvements) do
        if df.itemimprovement_pagesst:is_instance(improvement) then
            for _,id in ipairs(improvement.contents) do
                local text=df.written_content.find(id)
                if text and text.page_end and text.page_end>0 then
                    improvement.count=math.max(improvement.count or 0,text.page_end)
                end
            end
        end
    end
end
