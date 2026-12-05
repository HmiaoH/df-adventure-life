-- Player composition, writing, art study and exports.
--@ module=true
local books=reqscript('internal/resident-contracts/books')
local archive=reqscript('internal/resident-contracts/book_archive')
local export=reqscript('internal/resident-contracts/book_export')
local composition=reqscript('internal/resident-contracts/composition')
local performance=reqscript('internal/resident-contracts/art_performance_ui')
local naming=reqscript('internal/resident-contracts/native_work_name')
local images=reqscript('internal/resident-contracts/art_editor')
local engraving=reqscript('internal/resident-contracts/engraving_study')
local own_image_overlay=not reqscript('internal/resident-contracts/components').enabled('work')

local function reset_actor()
    composition.reset()
    naming.reset()
    books.pause_writing()
    if own_image_overlay then images.reset() end
end

local function reset()
    reset_actor()
    archive.reset()
end

local function update(book,adv)
    if not adv then return end
    local changed=composition.update(book,adv)
    return books.update_native_write(book,adv) or changed
end

local function map_actions(rows,adv,_,context)
    engraving.add_rows(rows,adv,context.pos,context.open,context.back)
end

overlays={bard=performance.Perform,work_name=naming.Guard}
if own_image_overlay then overlays.art_editor=images.Editor end
world_commands={['export-book']=export.run}
command_help={['export-book']=export.USAGE}
hooks={actor_changed=reset_actor,reset=reset,map_tick=books.advance_writing,update=update,map_actions=map_actions}
