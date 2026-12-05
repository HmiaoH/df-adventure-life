-- A restored tether gets one observer, bound to the active adventurer and map.
local actor={hist_figure_id=32}
local journal={draft_cart={item_id=70}}
local document=journal
local frames,messages={},{}
local enabled=true
local save_calls,changed,reset,next_frame=0,0,0,0
local map_hook,cart_hook,lead_hook
local map={owns_option=function()end,configure=function(fn) map_hook=fn end}
local controls={configure=function(transport) cart_hook=transport end,
    configure_lead=function(lead) lead_hook=lead end}
local cart_menu={add_rows=function(rows) rows[#rows+1]='cart' end,offer_reverse=function()end}
local lead_animal={add_rows=function(rows) rows[#rows+1]='lead' end}
local pack_exchange={Overlay={},reset=function() end}
local handcart={
    show_message=function(message) messages[#messages+1]=message end,
    reset=function() reset=reset+1 end,
}
local draft_cart={
    update=function(book,a)
        assert(book==document and a==actor and book.draft_cart)
        changed=changed+1
        book.draft_cart=nil
        return true,'The cart was released.'
    end,
    reset=function() reset=reset+1 end,
}
local mobility
local function get_book(a)
    assert(a==actor)
    mobility.hooks.loaded(document,actor.hist_figure_id)
    return document
end
local function save()
    save_calls=save_calls+1
    mobility.watch(document,actor.hist_figure_id)
end
handcart.configure=function(get,save_book,is_open,reverse)
    assert(get==get_book and save_book==save and is_open==map.owns_option and reverse==cart_menu.offer_reverse)
end
local modules={map_menu=map,hand_controls=controls,cart_menu=cart_menu,handcart=handcart,draft_cart=draft_cart,
    lead_animal=lead_animal,pack_exchange=pack_exchange}
mobility=setmetatable({
    reqscript=function(path) return assert(modules[path:match('[^/]+$')],path) end,
    dfhack={
        isWorldLoaded=function() return enabled end,isMapLoaded=function() return enabled end,
        world={isAdventureMode=function() return true end,getAdventurer=function() return actor end},
        timeout=function(delay,unit,callback)
            assert(delay==1 and unit=='frames')
            next_frame=next_frame+1
            frames[next_frame]=callback
            return next_frame
        end,
        timeout_active=function(id,callback) frames[id]=callback end,
    },
},{__index=_G})
assert(loadfile('scripts/internal/resident-contracts/mobility.lua','t',mobility))()
mobility.hooks.bind({get_book=get_book,save=save})
assert(cart_hook==handcart and lead_hook==lead_animal)
local rows={}
mobility.hooks.map_actions(rows,actor,journal,{})
assert(table.concat(rows,',')=='cart,lead')
assert(mobility.overlays.pack_exchange==pack_exchange.Overlay)

local function run_frame()
    local id,callback=next(frames)
    assert(id and callback)
    frames[id]=nil
    callback()
end

mobility.hooks.map_loaded()
mobility.watch(journal,actor.hist_figure_id)
run_frame()
assert(not next(frames) and changed==1 and save_calls==1 and messages[#messages]=='The cart was released.')

journal.draft_cart={item_id=70}
mobility.watch(journal,actor.hist_figure_id)
actor.hist_figure_id=33
run_frame()
assert(not next(frames) and changed==1 and journal.draft_cart.item_id==70)

enabled=false
mobility.watch(journal,actor.hist_figure_id)
assert(not next(frames))
enabled=true
document={draft_cart={item_id=71}}
mobility.watch(journal,32)
mobility.watch(document,33)
run_frame()
assert(not next(frames) and changed==2 and journal.draft_cart.item_id==70 and not document.draft_cart)

mobility.watch(journal,32)
mobility.reset()
assert(reset==2 and not next(frames) and journal.draft_cart.item_id==70)
print('Hitched-cart observers follow the active journal and are cancelled on map unload without changing saved tethers.')
