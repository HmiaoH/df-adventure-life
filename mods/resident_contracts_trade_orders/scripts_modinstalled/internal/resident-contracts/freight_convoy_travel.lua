--@ module=true
local overlay=require('plugins.overlay')
local economy=reqscript('internal/resident-contracts/adventure_economy')
local route=reqscript('internal/resident-contracts/freight_convoy_route')
local manifest=reqscript('internal/resident-contracts/freight_manifest')
local tracker=reqscript('internal/resident-contracts/tracker')
local time=reqscript('internal/resident-contracts/world_time')
local feedback=reqscript('internal/resident-contracts/feedback')

-- DF 53.17 travel tiles are square. DFHack accepts little-endian SDL RGBA32.
local purple,white=0xffdf4dac,0xffffffff
local handles={}
local directions={{1,0},{1,1},{0,1},{-1,1},{-1,0},{-1,-1},{0,-1},{1,-1}}

local function texture(kind)
    if not handles[kind] then
        local pixels={}
        for y=0,15 do
            for x=0,15 do
                local dx,dy=x-7.5,y-7.5
                local color=0
                if kind=='convoy' then
                    local r=dx*dx+dy*dy
                    if r<=36 then color=r<=23 and purple or white end
                elseif kind=='destination' then
                    if math.max(math.abs(dx),math.abs(dy))>=6.5 then color=purple end
                else
                    local vx,vy=table.unpack(directions[kind])
                    local scale=math.sqrt(vx*vx+vy*vy)
                    local along=(dx*vx+dy*vy)/scale
                    local across=math.abs(dx*vy-dy*vx)/scale
                    if along>=-6 and along<=6 and (across<=1.5 or along>=0 and across<=6-along) then color=purple end
                end
                pixels[#pixels+1]=color
            end
        end
        handles[kind]=dfhack.textures.createTile(pixels,16,16)
    end
    return dfhack.textures.getTexposByHandle(handles[kind])
end

local function on_map(port,x,y)
    return x and x>=0 and y>=0 and x<port.dim_x and y<port.dim_y and
        x>=port.clipx[0] and x<=port.clipx[1] and y>=port.clipy[0] and y<=port.clipy[1]
end

function marker(port,x,y)
    if on_map(port,x,y) then return {x=x,y=y} end
    local left,right=math.max(0,port.clipx[0]),math.min(port.dim_x-1,port.clipx[1])
    local top,bottom=math.max(0,port.clipy[0]),math.min(port.dim_y-1,port.clipy[1])
    if left>right or top>bottom then return end
    local cx=math.max(left,math.min(right,port.screen_x))
    local cy=math.max(top,math.min(bottom,port.screen_y))
    local dx,dy=x-cx,y-cy
    local scale=1
    if dx~=0 then scale=math.min(scale,((dx>0 and right or left)-cx)/dx) end
    if dy~=0 then scale=math.min(scale,((dy>0 and bottom or top)-cy)/dy) end
    local direction=math.floor(math.atan(dy,dx)/(math.pi/4)+0.5)%8+1
    return {x=math.floor(cx+dx*scale+0.5),y=math.floor(cy+dy*scale+0.5),edge=direction}
end

function delivery_point(job)
    local dock=job.dock.delivery
    local point=dock.absolute or dock
    if point.x and point.y and point.x>=0 and point.y>=0 then
        return {x=point.x//16,y=point.y//16}
    end
    local center=tracker.site_place(job.dest)
    if center and dock.building then
        local site=center.site
        for _,building in ipairs(site.realization and site.realization.buildings or {}) do
            if building.id==dock.building and building.min_x>=0 and building.min_y>=0
                    and building.max_x>=building.min_x and building.max_y>=building.min_y then
                return {x=site.global_min_x*3+(building.min_x+building.max_x)//32,
                    y=site.global_min_y*3+(building.min_y+building.max_y)//32}
            end
        end
    end
    return center
end

local function put(port,drawn,field,index,tile)
    local layer=port[field]
    if layer and layer[index]==0 and tile and tile>0 then
        layer[index]=tile
        drawn[#drawn+1]={field=field,index=index,tile=tile}
        return true
    end
end

local function clear_previous(self,port,world)
    -- Re-read this frame's buffers. DF can replace them on zoom, resize or load.
    if self.world==world and self.port==port and self.width==port.dim_x and self.height==port.dim_y then
        for _,mark in ipairs(self.drawn or {}) do
            local layer=port[mark.field]
            if layer and layer[mark.index]==mark.tile then layer[mark.index]=0 end
        end
    end
    self.drawn={}
    self.port,self.width,self.height=port,port.dim_x,port.dim_y
    if self.world~=world then self.world,self.last_notice=world,nil end
end

Travel=defclass(Travel,overlay.OverlayWidget)
Travel.ATTRS{desc='Show visible caravans and the current freight delivery on the travel map',default_enabled=true,
    viewscreens='dungeonmode/Travel',fullscreen=true,frame={l=0,t=0,r=0,b=0}}

function Travel:preUpdateLayout(parent)
    self.frame={l=0,t=0,w=parent.width,h=parent.height}
end

function Travel:onRenderBody()
    if not dfhack.isWorldLoaded() or not dfhack.world.isAdventureMode() or not dfhack.screen.inGraphicsMode() then return end
    local a=df.global.adventure
    if not tracker.travelling(a) or not dfhack.gui.matchFocusString('dungeonmode/Travel') then return end
    local port=df.global.gps.main_map_port
    if not port or not port.flag.active then return end
    clear_previous(self,port,df.global.world.world_data)
    local x,y=tracker.player_position(a)
    if not x then return end

    local now,nearby,nearest_distance=time.now()
    for _,ship in ipairs(economy.shipments()) do
        local ax,ay,native=route.position(ship,now)
        if ax and ay then
            local point={x=math.floor(ax/16),y=math.floor(ay/16)}
            local tx,ty=tracker.travel_marker(port,a,x,y,point)
            if on_map(port,tx,ty) then
                local index=ty*port.dim_x+tx
                local region=dfhack.maps.getRegionBiome(point.x//48,point.y//48)
                if region and region.flags.discovered and port.screentexpos_base and port.screentexpos_base[index]>0 then
                    -- paintMapPortTile targets the interface layer. The army layer
                    -- is below it and already holds native friendly/hostile forces.
                    local tile=texture('convoy')
                    if not put(port,self.drawn,'screentexpos_army',index,tile) and (native or ship.road_army) then
                        put(port,self.drawn,'screentexpos_interface',index,tile)
                    end
                    local dx,dy=point.x-x,point.y-y
                    local distance=dx*dx+dy*dy
                    if route.near_block(ax,ay,x,y) and (not nearest_distance or distance<nearest_distance) then
                        nearby,nearest_distance=ship.id,distance
                    end
                end
            end
        end
    end

    local book,owner=reqscript('resident-contracts').current_book()
    local job=manifest.selected_job(book,owner)
    local delivery=job and delivery_point(job)
    if delivery then
        local mark=marker(port,tracker.travel_marker(port,a,x,y,delivery,true))
        if mark then
            local index=mark.y*port.dim_x+mark.x
            local tile=texture(mark.edge or 'destination')
            -- Use a transparent border around any force occupying the delivery cell.
            if not put(port,self.drawn,'screentexpos_interface',index,tile) then
                put(port,self.drawn,'screentexpos_army',index,tile)
            end
        end
    end
    if nearby and nearby~=self.last_notice then
        local actor=dfhack.world.getAdventurer()
        if actor then feedback.notify(actor,'A company is nearby. Leave travel mode to meet them on the road.') end
    end
    self.last_notice=nearby
end

function Travel:onInput(keys)
    if keys.A_END_TRAVEL or keys.LEAVESCREEN or keys._MOUSE_L then
        reqscript('internal/resident-contracts/freight_convoy_army').update()
    end
    return false
end
