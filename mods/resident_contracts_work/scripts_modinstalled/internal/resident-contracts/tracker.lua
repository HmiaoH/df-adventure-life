--@ module=true
local overlay = require('plugins.overlay')
local gui = require('gui')
local widgets = require('gui.widgets')
local sites=reqscript('internal/resident-contracts/world_sites')
local interaction=reqscript('internal/resident-contracts/components').enabled('interaction')
local quests=interaction and reqscript('internal/resident-contracts/quests')
local outliner = reqscript('internal/resident-contracts/journal_outliner')

function detail_frame(width,height)
    local wide=width>=106
    local left=wide and 61 or 1
    return {l=left,t=wide and 8 or math.max(8,height-22),w=math.min(64,width-left-2),h=20}
end

function site_place(id)
    local site = id and id >= 0 and df.world_site.find(id)
    if not site then return end
    -- One embark tile spans three 16-tile blocks. Both bounds are inclusive.
    return {site=site, name=sites.name(site),
        x=(site.global_min_x+site.global_max_x)*3//2+1,
        y=(site.global_min_y+site.global_max_y)*3//2+1,
        wx=site.pos.x, wy=site.pos.y}
end

local function placed_at(record, site_id, fallback_name)
    local pos = record.placed_pos
    local at = site_place(site_id)
    if not pos or pos.x < 0 or pos.y < 0 then return at end
    return {name=at and at.name or fallback_name, x=pos.x, y=pos.y,
        wx=pos.x//48, wy=pos.y//48}
end

function place(kind, record, location)
    if not record then return end
    if kind == 'quest' then
        if location == 'origin' then return placed_at(record,record.home,'Acceptance location') end
        if location == 'destination' and record.kind ~= 'supply' and record.kind ~= 'recital' then
            if record.journey then return site_place(record.state=='done' and record.last_site or
                record.journey.handoff and record.journey.handoff.site or record.last_site or record.journey.destination_site) end
            if record.native_case then return site_place(record.last_site or record.native_case.destination_site) end
            return site_place(record.last_site) or site_place(record.site)
        end
    elseif kind == 'order' and location == 'origin' then
        return placed_at(record,record.site,'Order location')
    end
end

function preferred_location(record)
    if record.state == 'report' or record.state == 'claim' or record.state == 'supply' or record.state=='recital' then
        return 'origin'
    end
    return place('quest', record, 'destination') and 'destination' or 'origin'
end

function summary_lines(record,location,description,target)
    description=description or quests.describe(record)
    target=target or place('quest',record,location)
    local lines={description.objective}
    if description.status~=description.objective then lines[#lines+1]=description.status end
    if target then
        local label=location=='destination' and 'Destination on map: ' or 'Accepted at: '
        lines[#lines+1]=label..dfhack.df2utf(target.name)
    end
    for i,text in ipairs(lines) do lines[i]=dfhack.utf2df(text) end
    return lines
end

function is_pinned(book, kind, index, location)
    local pinned = book.pinned
    return pinned and pinned.kind == kind and pinned.index == index and
        (not location or pinned.location == location)
end

function pinned_place(book)
    local pin = book.pinned
    if not pin then return end
    local records = ({quest=book.quests, order=book.orders})[pin.kind]
    local record = records and records[pin.index]
    if record and record.journey and record.journey.native and outliner.shows_native(record.journey.native) then return end
    local target = place(pin.kind, record, pin.location)
    if target then return target, pin, record end
end

function toggle(book, kind, index, location)
    if is_pinned(book, kind, index, location) then
        book.pinned = nil
    else
        local records = ({quest=book.quests, order=book.orders})[kind]
        if not records or not place(kind, records[index], location) then return end
        book.pinned = {kind=kind, index=index, location=location}
    end
    return true
end

function direction(x, y, target)
    local s = target.site
    if s and x//3 >= s.global_min_x and x//3 <= s.global_max_x and
            y//3 >= s.global_min_y and y//3 <= s.global_max_y then return 'Here' end
    local dx,dy = target.x-x,target.y-y
    if dx == 0 and dy == 0 then return 'Here' end
    local ax,ay = math.abs(dx),math.abs(dy)
    if ax > ay * (1+math.sqrt(2)) then return dx < 0 and 'West' or 'East' end
    if ay > ax * (1+math.sqrt(2)) then return dy < 0 and 'North' or 'South' end
    if dy < 0 then return dx < 0 and 'Northwest' or 'Northeast' end
    return dx < 0 and 'Southwest' or 'Southeast'
end

function travelling(a)
    return a.menu == df.ui_advmode_menu.Travel or a.menu == df.ui_advmode_menu.TravelSleep
end

function player_position(a)
    if travelling(a) then
        local army = a.player_army_id >= 0 and df.army.find(a.player_army_id)
        if a.travel_not_moved == 0 and army and army.pos.x >= 0 and army.pos.y >= 0 then
            return army.pos.x, army.pos.y
        end
        if a.travel_origin_x >= 0 and a.travel_origin_y >= 0 then
            return a.travel_origin_x, a.travel_origin_y
        end
    end
    local adventurer = dfhack.world.getAdventurer()
    if not adventurer or not dfhack.isMapLoaded() then return end
    local pos = adventurer.pos
    if pos.x < 0 or pos.y < 0 then return end
    local map = df.global.world.map
    return map.region_x*3 + pos.x//16, map.region_y*3 + pos.y//16
end

function center_log(log, target)
    local m = log.map_display
    m.hide_map = 0
    m.cursor.x, m.cursor.y = target.wx, target.wy
end

function show_on_map(target)
    local log = dfhack.gui.getViewscreenByType(df.viewscreen_adventure_logst, 0)
    if not log then
        local screen = dfhack.gui.getViewscreenByType(df.viewscreen_dungeonmodest, 0)
        if not screen then return end
        gui.simulateInput(screen, travelling(df.global.adventure) and 'A_TRAVEL_LOG' or 'A_LOG')
        log = dfhack.gui.getViewscreenByType(df.viewscreen_adventure_logst, 0)
    end
    if log then center_log(log, target) end
end

function travel_marker(port, a, player_x, player_y, target, allow_offscreen)
    -- The travel map's display layer can change independently of its zoom.
    local scale = a.site_level_zoom ~= 0 and 1 or 3
    local px,py,tx,ty = player_x//scale,player_y//scale,target.x//scale,target.y//scale
    local x,y = port.screen_x+tx-px,port.screen_y+ty-py
    if allow_offscreen or (x >= 0 and y >= 0 and x < port.dim_x and y < port.dim_y) then return x,y end
end

local directions = {North=24,South=25,East=26,West=27,Northeast=47,Northwest=92,
    Southeast=92,Southwest=47,Here=4}
Navigation = defclass(Navigation, overlay.OverlayWidget)
Navigation.ATTRS{desc='Show pinned resident requests in the adventure journal outline', default_enabled=true,
    viewscreens='dungeonmode', fullscreen=true, frame={l=0,t=0,r=0,b=0}}

function Navigation:init()
    local summary=widgets.Window{view_id='summary',frame_title='Resident Contracts',frame_style=false,
        frame_background=false,frame_inset=0,draggable=false,frame={w=28,h=3},visible=false}
    for i=1,3 do
        summary:addviews{widgets.Panel{view_id='line'..i,frame={l=0,r=0,t=i-1,h=1},subviews={
            widgets.WrappedLabel{view_id='rc_text',frame={l=0,r=0,h=1},auto_height=false,
                text_pen=dfhack.pen.parse{fg=COLOR_GREY,keep_lower=true},text_to_wrap=''},
        }}}
    end
    self:addviews{
        summary,
        widgets.Panel{view_id='compass',frame={l=1,t=13,w=21,h=1},subviews={
            widgets.Label{frame={l=0,w=1,h=1},text={{pen=COLOR_YELLOW,text=function()
                return string.char(self.arrow or 4)
            end}}},
            widgets.WrappedLabel{view_id='direction',frame={l=2,r=0,h=1},auto_height=false},
        }},
    }
end

function Navigation:preUpdateLayout(parent)
    self.frame={l=0,t=0,w=parent.width,h=parent.height}
end

local journal,main
local function pinned_request(book,owner)
    if not interaction or not book or not owner or not book.pinned or book.pinned.kind~='quest' then return end
    journal=journal or reqscript('internal/resident-contracts/quest_log')
    local pin,q=journal.active_pin(book)
    if not pin then return end
    local native_agreement=q.journey and q.journey.native
    if native_agreement and outliner.shows_native(native_agreement) then return end
    local at=place('quest',q,pin.location)
    local description=quests.describe(q)
    local work=q.work_need and q.work_need.label
    local caption=work and ('Supplies: '..work) or ('Pinned: '..description.title)
    return {id=('%d/%d'):format(owner,pin.index),index=pin.index,native_agreement=native_agreement,
        caption=dfhack.utf2df(caption),
        x=at and at.wx or -1,y=at and at.wy or -1},q,pin.location,description,at
end

function Navigation:onRenderBody()
    local compass=self.subviews.compass
    local summary=self.subviews.summary
    compass.visible,summary.visible=false,false
    if not dfhack.isWorldLoaded() or not dfhack.world.isAdventureMode() then return end
    main=main or reqscript('resident-contracts')
    local book,owner=main.current_book()
    local pin,q,location,description,at=pinned_request(book,owner)
    outliner.refresh(pin)
    local left,top=outliner.position(pin)
    if left then
        local lines=summary_lines(q,location,description,at)
        summary.visible=true
        top=top+1
        local relayout=summary.frame.l~=left or summary.frame.t~=top
        summary.frame.l,summary.frame.t=left,top
        for i=1,3 do
            local label=summary.subviews['line'..i].subviews.rc_text
            local text=lines[i] or ''
            if label.text_to_wrap~=text then
                label.text_to_wrap=text
                relayout=true
            end
        end
        if relayout then summary:updateLayout(self.frame_body) end
    end
    local a=df.global.adventure
    if not travelling(a) and not dfhack.gui.matchFocusString('dungeonmode/Default') then return end
    local target=book and pinned_place(book)
    if not target then return end
    local x,y=player_position(a)
    if not x then return end
    local heading=direction(x,y,target)
    self.arrow=directions[heading]
    compass.visible=true
    local label=compass.subviews.direction
    if label.text_to_wrap~=heading then
        label.text_to_wrap=heading
        label:updateLayout()
    end
end

function Navigation:onInput(keys)
    if not keys._MOUSE_L or not dfhack.gui.matchFocusString('dungeonmode/Default') then return false end
    main=main or reqscript('resident-contracts')
    local book,owner=main.current_book()
    local pin=pinned_request(book,owner)
    if pin and outliner.clicked(pin) then
        journal.open_pinned_request(book,pin.index)
        return true
    end
    return false
end

function Navigation.overlay_ondisable() outliner.reset() end
