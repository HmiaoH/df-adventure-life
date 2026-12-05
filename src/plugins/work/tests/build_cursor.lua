local start = {x=21, y=23, z=3}
local globals = {window_x=18, window_y=20, window_z=3}
local dims = {map_x1=0, map_x2=7, map_y1=0, map_y2=5}
local mouse_x, mouse_y, mouse_pos = 106, 205, {x=21,y=23,z=3}
local tiles = {}
local graphics = true

local env = setmetatable({
    COLOR_LIGHTGREEN=10, COLOR_LIGHTRED=12,
    df={global=globals},
    dfhack={
        gui={
            getDwarfmodeViewDims=function() return dims end,
            getMousePos=function() return mouse_pos end,
        },
        maps={isValidTilePos=function(x,y,z)
            return x >= 0 and x <= 25 and y >= 0 and y <= 25 and z == 3
        end},
        screen={
            getMousePixels=function() return mouse_x, mouse_y end,
            inGraphicsMode=function() return graphics end,
            findGraphicsTile=function(page,x,y)
                assert(page == 'CURSORS' and y == 0)
                return 100 + x
            end,
            readTile=function(x,y,map)
                assert(map)
                return {ch=x==1 and 32 or 46,bg=1}
            end,
            paintTile=function(pen,x,y,_,_,map)
                assert(map)
                tiles[#tiles+1] = {x=x,y=y,pen=pen}
            end,
        },
    },
}, {__index=_G})
assert(loadfile('scripts/internal/resident-contracts/build_cursor.lua','t',env))()

local cursor = env.new(start,3,3)
assert(not env.hover(cursor), 'a stationary mouse must not take the initial cursor')
assert(env.move(cursor,{A_MOVE_NW=true,A_MOVE_N=true}))
assert(cursor.pos.x == 20 and cursor.pos.y == 22 and start.x == 21 and start.y == 23)
assert(not env.hover(cursor) and cursor.pos.x == 20)
assert(env.move(cursor,{CURSOR_RIGHT_FAST=true}) and cursor.pos.x == 21)
assert(not env.move(cursor,{SELECT=true}))

mouse_x, mouse_pos = 107, {x=22,y=23,z=3}
assert(env.hover(cursor) and cursor.pos.x == 22, 'use DFHack map coordinates at active zoom')
assert(env.move(cursor,{A_MOVE_S=true}) and cursor.pos.y == 24)
assert(not env.hover(cursor) and cursor.pos.y == 24)
assert(env.hover(cursor,nil,nil,true) and cursor.pos.y == 23, 'a map click claims its tile')

mouse_y, mouse_pos = 206, {x=26,y=23,z=3}
assert(not env.hover(cursor) and cursor.pos.x == 22, 'ignore clicks beyond the visible map')
mouse_y, mouse_pos = 207, {x=22,y=23,z=2}
assert(not env.hover(cursor) and cursor.pos.z == 3, 'placement is on its original z-level')
mouse_y, mouse_pos = 208, {x=23,y=22,z=3}
assert(env.hover(cursor,mouse_x,mouse_y) and cursor.pos.x == 23 and cursor.pos.y == 22)
mouse_y, mouse_pos = -1, nil
assert(not env.hover(cursor,nil,nil,true))

env.draw(cursor,true)
assert(#tiles == 9 and tiles[1].x == 4 and tiles[1].y == 1)
assert(tiles[5].x == 5 and tiles[5].y == 2 and tiles[9].x == 6 and tiles[9].y == 3)
assert(tiles[1].pen.tile == 102 and tiles[1].pen.fg == 10)

cursor.corner={x=21,y=24,z=3}
tiles={}
env.draw(cursor,true)
assert(#tiles==9 and tiles[1].x==3 and tiles[1].y==2 and tiles[9].x==5 and tiles[9].y==4)
cursor.corner=nil

globals.window_x = 23
globals.window_y = 22
tiles = {}
env.draw(cursor,false)
assert(#tiles == 4 and tiles[1].x == 0 and tiles[1].y == 0 and tiles[4].x == 1 and tiles[4].y == 1)
assert(tiles[1].pen.tile == 103 and tiles[1].pen.fg == 12)

globals.window_z = 4
tiles = {}
env.draw(cursor,true)
assert(#tiles == 0)
globals.window_z = 3
local point = env.new({x=25,y=24,z=3},1,1)
assert(env.move(point,{CURSOR_RIGHT=true}) and point.pos.x == 25, 'consume movement at the map edge')
env.draw(point,true)
assert(#tiles == 1 and tiles[1].x == 2 and tiles[1].y == 2)
assert(env.move(point,{A_MOVE_W=true}) and env.move(point,{A_MOVE_W=true}) and point.pos.x == 23)
assert(env.move(point,{A_MOVE_W=true}) and point.pos.x == 23, 'keep keyboard placement in the visible map')

graphics, tiles = false, {}
env.draw(cursor,true)
assert(tiles[1].pen.ch == 46 and tiles[1].pen.bg == 1 and tiles[2].pen.ch == '+' and tiles[1].pen.tile == nil,
    'text mode retains terrain glyphs where possible')

print('Building cursor: keyboard, mouse, zoom-aware map coordinates, centered and clipped overlays passed.')
