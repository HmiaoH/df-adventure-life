--@ module=true
local gui=require('gui')
local overlay=require('plugins.overlay')
local widgets=require('gui.widgets')
local tracker=reqscript('internal/resident-contracts/tracker')
local world_sites=reqscript('internal/resident-contracts/world_sites')
local components=reqscript('internal/resident-contracts/components')
local quests=components.enabled('interaction') and reqscript('internal/resident-contracts/quests')
local ui=components.enabled('trade-orders') and reqscript('internal/resident-contracts/ui')

local settlements={PlayerFortress=true,DarkFortress=true,MountainHalls=true,
    ForestRetreat=true,Town=true,Fortress=true}
local closed_orders={cancelled=true,collected=true,traded=true}
local icons={
    site={3,0,9,COLOR_GREY},
    destination={5,0,88,COLOR_YELLOW},
    origin={7,0,33,COLOR_LIGHTRED},
    order={2,1,36,COLOR_LIGHTMAGENTA},
}

function known_settlement(site,heard)
    if heard and heard[site.id] then return true end
    if not settlements[df.world_site_type[site.type]] or site.flag.HIDDEN then return false end
    local region=dfhack.maps.getRegionBiome(site.pos.x,site.pos.y)
    return region and region.flags.discovered or false
end

local function add(points,kind,point,record)
    if not point or point.x<0 or point.y<0 then return end
    point.kind,point.record=kind,record
    points[#points+1]=point
end

function collect(book,sites,heard)
    local points={}
    for _,site in ipairs(sites) do
        if known_settlement(site,heard) then
            local point=tracker.site_place(site.id)
            if point then point.heard=heard and heard[site.id] end
            add(points,'site',point)
        end
    end
    for index,quest in ipairs(quests and book.quests or {}) do
        local active=quests.is_active(quest)
        if active or tracker.is_pinned(book,'quest',index,'destination') then
            add(points,'destination',tracker.place('quest',quest,'destination'),quest)
        end
        if active or tracker.is_pinned(book,'quest',index,'origin') then
            add(points,'origin',tracker.place('quest',quest,'origin'),quest)
        end
    end
    for index,order in ipairs(ui and book.orders or {}) do
        if not order.personal and (not closed_orders[order.state] or tracker.is_pinned(book,'order',index,'origin')) then
            add(points,'order',tracker.place('order',order,'origin'),order)
        end
    end
    return points
end

function world_marker(port,map,point)
    -- The journal centers its map on the right half of the full map buffer.
    -- screen_x/screen_y are also used by native drawing and end at the last
    -- cell on some frames, so use the same center calculation as the layout.
    return port.dim_x-port.dim_x//4+point.wx-map.cursor.x,
        port.dim_y//2+point.wy-map.cursor.y
end

function group_points(points,project,clipx,clipy)
    local cells,by_cell={},{}
    for _,point in ipairs(points) do
        local x,y=project(point)
        if x and x>=clipx[0] and x<=clipx[1] and y>=clipy[0] and y<=clipy[1] then
            local key=y*65536+x
            local cell=by_cell[key]
            if not cell then
                cell={x=x,y=y,points={},kinds={}}
                by_cell[key]=cell
                cells[#cells+1]=cell
            end
            cell.points[#cell.points+1]=point
            cell.kinds[point.kind]=true
            if point.kind=='site' and point.heard then cell.heard=true end
        end
    end
    return cells,by_cell
end

function icon_kind(cell,phase,journal)
    local kinds={}
    for _,kind in ipairs{'destination','origin','order'} do
        if cell.kinds[kind] then kinds[#kinds+1]=kind end
    end
    if #kinds>0 then return kinds[phase%#kinds+1] end
    if not journal or cell.heard then return 'site' end
end

local function details(cell)
    local lines={}
    for _,point in ipairs(cell.points) do
        if point.kind=='site' then
            local label=point.heard and 'Heard of: ' or 'Settlement center: '
            lines[#lines+1]=label..dfhack.df2utf(point.name)
        elseif point.kind=='order' then
            lines[#lines+1]='Commission location'
            lines[#lines+1]=point.record.name
            lines[#lines+1]='Order location on map: '..dfhack.df2utf(point.name)
            lines[#lines+1]=ui.order_state(point.record)
        else
            local description=quests.describe(point.record)
            local destination=point.kind=='destination'
            lines[#lines+1]=destination and 'Quest destination' or 'Quest accepted here'
            lines[#lines+1]=description.title
            lines[#lines+1]=(destination and 'Destination on map: ' or 'Accepted at: ')..dfhack.df2utf(point.name)
            lines[#lines+1]=description.status
        end
    end
    return lines
end

local function map_is_exposed(x,y)
    local tile=dfhack.screen.readTile(x,y)
    return tile and tile.ch==0 and not tile.tile
end

Layer=defclass(Layer,widgets.Panel)
-- DFCN uses the title to identify our labels. This unframed panel does not draw it.
Layer.ATTRS{frame={l=0,t=0,r=0,b=0},frame_title='Resident map',journal=DEFAULT_NIL,blocked=DEFAULT_NIL}

function Layer:init()
    self:addviews{
        widgets.Panel{view_id='names',frame={l=0,t=0,r=0,b=0}},
        widgets.Panel{view_id='marker_tip',visible=false,frame={l=0,t=0,w=0,h=0},
            frame_style=gui.FRAME_THIN,frame_background={ch=32,fg=COLOR_BLACK,bg=COLOR_BLACK},frame_inset=0},
    }
end

function Layer:show_tip(cell,sx,sy,gps)
    local tip=self.subviews.marker_tip
    local lines=details(cell)
    local stamp=table.concat(lines,'\n')
    local w=math.min(49,gps.dimx-2)
    local h=2
    local changed=self.tip_stamp~=stamp or tip.frame.w~=w or self.tip_screen_height~=gps.dimy
    if changed then
        tip.subviews={}
        for _,text in ipairs(lines) do
            local label=widgets.WrappedLabel{view_id='rc_text',frame={l=1,r=1,t=0,h=1},
                auto_height=false,text_to_wrap=dfhack.utf2df(text)}
            local lines_high=#label:getWrappedText(w-7)
            if h+lines_high>gps.dimy-2 then break end
            label.frame.h=lines_high
            tip:addviews{widgets.Panel{frame={l=0,r=0,t=h-2,h=lines_high},
                subviews={label}}}
            h=h+lines_high
        end
        self.tip_stamp,self.tip_screen_height=stamp,gps.dimy
    else
        h=tip.frame.h
    end
    local x=math.min(gps.dimx-w-1,(sx+2+w<gps.dimx) and sx+2 or math.max(1,sx-w-1))
    local y=math.max(2,math.min(gps.dimy-h-1,sy+2))
    if changed or x~=tip.frame.l or y~=tip.frame.t or w~=tip.frame.w or h~=tip.frame.h then
        tip.frame={l=x,t=y,w=w,h=h}
        tip:updateLayout()
    end
    tip.visible=true
end

function Layer:paint_names(cells,gps,tile_w,tile_h,port)
    local layer=self.subviews.names
    local shown=0
    local occupied={}
    local function reserve(x,y)
        if x>=0 and x<gps.dimx and y>=0 and y<gps.dimy then
            occupied[y*gps.dimx+x]=true
        end
    end
    local function screen_pos(cell)
        return math.floor((port.top_left_corner_x+cell.x*tile_w)/gps.tile_pixel_x),
            math.floor((port.top_left_corner_y+cell.y*tile_h+tile_h/2)/gps.tile_pixel_y)
    end
    for _,cell in ipairs(cells) do
        local x,y=screen_pos(cell)
        local width=math.ceil(tile_w/gps.tile_pixel_x)
        for i=x-1,x+width do
            for j=y-1,y+1 do reserve(i,j) end
        end
    end
    local function name_fits(x,y,width)
        if x<0 or x+width>gps.dimx-1 or y<2 or y>=gps.dimy-3 then return false end
        for i=x,x+width-1 do
            if occupied[y*gps.dimx+i] or not map_is_exposed(i,y) then return false end
        end
        return true
    end
    for _,cell in ipairs(cells) do
        local city=cell.kinds.site and cell.points[1]
        if city then
            local x,y=screen_pos(cell)
            local right=x+math.ceil(tile_w/gps.tile_pixel_x)+1
            local left=x-#city.name-1
            local start=name_fits(right,y,#city.name) and right or name_fits(left,y,#city.name) and left
            if start then
                shown=shown+1
                local panel=layer.subviews[shown]
                if not panel then
                    panel=widgets.Panel{frame_title='Resident map',subviews={widgets.WrappedLabel{view_id='rc_map_name',
                        frame={l=0,r=0,t=0,h=1},auto_height=false,
                        text_pen={fg=COLOR_WHITE,bg=COLOR_BLACK}}}}
                    layer:addviews{panel}
                end
                panel.visible=true
                local label=panel.subviews.rc_map_name
                local frame=panel.frame
                if not frame or frame.l~=start or frame.t~=y or label.text_to_wrap~=city.name then
                    label.text_to_wrap=city.name
                    panel.frame={l=start,t=y,w=#city.name+3,h=1}
                    panel:updateLayout(layer.frame_body)
                end
                for i=start-1,start+#city.name do reserve(i,y) end
            end
        end
    end
    for i=shown+1,#layer.subviews do layer.subviews[i].visible=false end
end

function Layer:onRenderBody()
    self.subviews.marker_tip.visible=false
    self.subviews.names.visible=false
    local gps,world=df.global.gps,df.global.world.world_data
    local a=df.global.adventure
    if not world or not dfhack.screen.inGraphicsMode() or df.global.game.main_interface.help.open then return end
    local port=gps.main_map_port
    if not port or not port.flag.active then return end
    local log=self.journal
    local project
    if log then
        if log.map_display.hide_map~=0 then return end
        project=function(point) return world_marker(port,log.map_display,point) end
    else
        if not tracker.travelling(a) or not dfhack.gui.matchFocusString('dungeonmode/Travel') then return end
        local x,y=tracker.player_position(a)
        if not x then return end
        project=function(point) return tracker.travel_marker(port,a,x,y,point) end
    end

    local book,owner=reqscript('resident-contracts').current_book()
    if not book then return end
    local tick=dfhack.getTickCount()
    if self.cached_world~=world or self.cached_book~=book or tick>=self.next_refresh
            or self.quest_count~=#(book.quests or {}) or self.order_count~=#(book.orders or {})
            or self.cached_pin~=book.pinned then
        local heard={}
        if ui then
            for _,id in ipairs(world_sites.heard_of_sites(owner) or {}) do heard[id]=true end
        end
        self.points=collect(book,world.sites,heard)
        if log then
            -- The native journal limits cursor travel to its map rectangle.
            -- A named place can lie beyond that rectangle on a first visit.
            local map=log.map_display
            for _,point in ipairs(self.points) do
                if point.heard then
                    map.min.x,map.min.y=math.min(map.min.x,point.wx),math.min(map.min.y,point.wy)
                    map.max.x,map.max.y=math.max(map.max.x,point.wx),math.max(map.max.y,point.wy)
                end
            end
        end
        self.cached_book,self.cached_world,self.cached_pin=book,world,book.pinned
        self.quest_count,self.order_count=#(book.quests or {}),#(book.orders or {})
        self.next_refresh=tick+1000
        if not self.tiles then
            self.tiles={}
            for kind,spec in pairs(icons) do
                self.tiles[kind]=dfhack.screen.findGraphicsTile('WORLD_MAP_INTERFACE',spec[1],spec[2])
            end
        end
    end

    local cells,by_cell=group_points(self.points,project,port.clipx,port.clipy)
    local phase=tick//1150
    for _,cell in ipairs(cells) do
        local kind=icon_kind(cell,phase,log)
        if kind=='site' and ui then
            -- The native settlement sprite takes precedence. A site learned
            -- through speech gets a fallback on the site layer beneath armies.
            local idx=cell.y*port.dim_x+cell.x
            local layer=port.screentexpos_site
            if layer and cell.x>=0 and cell.x<port.dim_x and cell.y>=0 and cell.y<port.dim_y
                    and layer[idx]==0 and self.tiles.site then layer[idx]=self.tiles.site end
        elseif kind then
            local spec=icons[kind]
            dfhack.screen.paintMapPortTile({tile=self.tiles[kind],ch=spec[3],fg=spec[4]},cell.x,cell.y)
        end
    end

    local tile_w,tile_h=16*port.pixel_perc_x/100,16*port.pixel_perc_y/100
    if tile_w<=0 or tile_h<=0 or gps.tile_pixel_x<=0 or gps.tile_pixel_y<=0 then return end
    local min_x=log and math.max(60,gps.dimx//2) or 0
    if not log then
        self.subviews.names.visible=true
        self:paint_names(cells,gps,tile_w,tile_h,port)
    end

    if not df.global.enabler.mouse_focus then return end
    local mx,my=dfhack.screen.getMousePixels()
    if not mx then return end
    local sx,sy=dfhack.screen.getMousePos()
    if not sx or sx<min_x or sy<2 or sy>=gps.dimy-3 or not map_is_exposed(sx,sy) or
            (self.blocked and self.blocked.visible and self.blocked:getMouseFramePos()) then return end
    local x,y=(mx-port.top_left_corner_x)//tile_w,(my-port.top_left_corner_y)//tile_h
    if x<port.clipx[0] or x>port.clipx[1] or y<port.clipy[0] or y>port.clipy[1] then return end
    local cell=by_cell[y*65536+x]
    if cell then self:show_tip(cell,sx,sy,gps) end
end

Travel=defclass(Travel,overlay.OverlayWidget)
Travel.ATTRS{desc='Settlements and resident contracts on the travel map',default_enabled=true,
    viewscreens='dungeonmode/Travel',fullscreen=true,frame={l=0,t=0,r=0,b=0}}

function Travel:init()
    self:addviews{Layer{}}
end

function Travel:preUpdateLayout(parent)
    self.frame={l=0,t=0,w=parent.width,h=parent.height}
end
