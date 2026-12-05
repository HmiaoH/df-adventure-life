-- Shared physical inventory traversal, including nested containers.
--@ module=true
function inventory(unit)
    local items,seen = {},{}
    local function visit(it)
        if seen[it.id] then return end
        seen[it.id] = true
        items[#items+1] = it
        for _,child in ipairs(dfhack.items.getContainedItems(it)) do visit(child) end
    end
    for _,entry in ipairs(unit.inventory) do visit(entry.item) end
    return items
end
