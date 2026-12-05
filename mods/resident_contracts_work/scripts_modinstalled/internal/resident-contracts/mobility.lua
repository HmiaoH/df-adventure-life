-- Optional cart integration with the adventure map and world journal.
--@ module=true
local map_menu=reqscript('internal/resident-contracts/map_menu')
local controls=reqscript('internal/resident-contracts/hand_controls')
local cart_menu=reqscript('internal/resident-contracts/cart_menu')
local handcart=reqscript('internal/resident-contracts/handcart')
local draft_cart=reqscript('internal/resident-contracts/draft_cart')
local pack_exchange=reqscript('internal/resident-contracts/pack_exchange')
local draft_timer,tracked_book,tracked_owner,load_book,save_book

function configure(get_book,save)
    load_book,save_book=get_book,save
    handcart.configure(get_book,save,map_menu.owns_option,cart_menu.offer_reverse)
    controls.configure(handcart)
    controls.configure_lead(reqscript('internal/resident-contracts/lead_animal'))
end

-- Only a hitched cart needs a per-frame observer. An animal can move between
-- updates of the other activities in the adventure journal.
local function draft_frame()
    draft_timer=nil
    local adv=dfhack.isWorldLoaded() and dfhack.world.isAdventureMode() and dfhack.isMapLoaded()
        and dfhack.world.getAdventurer()
    local book=tracked_book
    if not adv or tracked_owner~=adv.hist_figure_id or not book or not book.draft_cart then return end
    local changed,message=draft_cart.update(book,adv)
    if changed then save_book();handcart.show_message(message) end
    watch(tracked_book,tracked_owner)
end

function watch(book,owner)
    tracked_book,tracked_owner=book,owner
    if book and book.draft_cart and not draft_timer and dfhack.isMapLoaded() then
        draft_timer=dfhack.timeout(1,'frames',draft_frame)
    end
end

function reset()
    if draft_timer then dfhack.timeout_active(draft_timer,nil);draft_timer=nil end
    tracked_book,tracked_owner=nil,nil
    draft_cart.reset()
    handcart.reset()
    pack_exchange.reset()
end

local function map_loaded()
    local adv=dfhack.world.getAdventurer()
    if adv then load_book(adv) end
end

local function map_actions(rows,adv,book,context)
    cart_menu.add_rows(rows,adv,book,context)
    reqscript('internal/resident-contracts/lead_animal').add_rows(rows,adv,context.pos,context.native_options)
end

hooks={map_actions=map_actions,bind=function(host) configure(host.get_book,host.save) end,
    saved=function(owner,book) watch(book,owner) end,loaded=watch,reset=reset,map_loaded=map_loaded}
overlays={pack_exchange=pack_exchange.Overlay}
