-- Shared safety, copy identity and native reading evidence for art and interaction.
--@ module=true
local books=reqscript('internal/resident-contracts/books')
local components=reqscript('internal/resident-contracts/components')
local function bind()
    reqscript('internal/resident-contracts/workshop_builtins').set_binding_observer(books.record_binding)
end

hooks={bind=bind,reset=books.reset}
overlays={}
if not components.enabled('interaction') then
    overlays.book_privacy=reqscript('internal/resident-contracts/book_privacy').Guard
end
if not (components.enabled('arts') or components.enabled('interaction')) then return end

local reader=reqscript('internal/resident-contracts/book_reader')
local health=reqscript('internal/resident-contracts/book_health')
local manuscripts=reqscript('internal/resident-contracts/manuscripts')
local reading=reqscript('internal/resident-contracts/manuscript_reading')
local migrated

local function restore(book,adv)
    if migrated then return end
    migrated=true
    health.migrate(book,adv)
end

local function reset_actor()
    reader.reset()
    reading.reset()
end

local function reset()
    migrated=false
    reset_actor()
    books.reset()
    health.reset()
    manuscripts.reset()
end

overlays.book_reader=reader.Guard
hooks.restore=restore
hooks.actor_changed=reset_actor
hooks.reset=reset
hooks.map_tick=books.update
hooks.update=reading.update
