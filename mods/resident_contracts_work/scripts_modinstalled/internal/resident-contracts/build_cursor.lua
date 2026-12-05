-- A map-layer placement preview with an independent cursor.
--@ module=true
local movements = {
    {'A_MOVE_NW', -1, -1},
    {'A_MOVE_NE',  1, -1},
    {'A_MOVE_SW', -1,  1},
    {'A_MOVE_SE',  1,  1},
    {'A_MOVE_N',   0, -1, 'CURSOR_UP',    'CURSOR_UP_FAST'},
    {'A_MOVE_S',   0,  1, 'CURSOR_DOWN',  'CURSOR_DOWN_FAST'},
    {'A_MOVE_W',  -1,  0, 'CURSOR_LEFT',  'CURSOR_LEFT_FAST'},
    {'A_MOVE_E',   1,  0, 'CURSOR_RIGHT', 'CURSOR_RIGHT_FAST'},
}

function new(start_pos, width, height)
    local mouse_x, mouse_y = dfhack.screen.getMousePixels()
    return {pos={x=start_pos.x, y=start_pos.y, z=start_pos.z},
        width=width, height=height, mouse_x=mouse_x, mouse_y=mouse_y}
end

local function visible(dims, x, y)
    return x >= dims.map_x1 and x <= dims.map_x2 and y >= dims.map_y1 and y <= dims.map_y2
end

local function set_pos(cursor, x, y)
    local pos = cursor.pos
    local dims = dfhack.gui.getDwarfmodeViewDims()
    if pos.z ~= df.global.window_z
            or not visible(dims, x - df.global.window_x, y - df.global.window_y)
            or not dfhack.maps.isValidTilePos(x, y, pos.z) then return false end
    pos.x, pos.y = x, y
    return true
end

-- Consume a placement movement key even at the edge of the map or view.
function move(cursor, keys)
    for _, movement in ipairs(movements) do
        local key, dx, dy, alias, fast_alias = table.unpack(movement)
        if keys[key] or keys[alias] or keys[fast_alias] then
            cursor.mouse_x, cursor.mouse_y = dfhack.screen.getMousePixels()
            set_pos(cursor, cursor.pos.x + dx, cursor.pos.y + dy)
            return true
        end
    end
    return false
end

-- The optional pixel sample detects movement. The game converts the current
-- mouse position to a local map tile using its active graphics zoom.
-- A click can explicitly claim the pointer even after keyboard movement.
function hover(cursor, mouse_x, mouse_y, force)
    if mouse_x == nil or mouse_y == nil then mouse_x, mouse_y = dfhack.screen.getMousePixels() end
    local moved = mouse_x ~= cursor.mouse_x or mouse_y ~= cursor.mouse_y
    cursor.mouse_x, cursor.mouse_y = mouse_x, mouse_y
    if (not moved and not force) or not mouse_x or not mouse_y or mouse_x < 0 or mouse_y < 0 then return false end

    local pos = dfhack.gui.getMousePos()
    if not pos or pos.z ~= cursor.pos.z then return false end
    return set_pos(cursor, pos.x, pos.y)
end

function draw(cursor, valid)
    local pos = cursor.pos
    if pos.z ~= df.global.window_z then return end
    local dims = dfhack.gui.getDwarfmodeViewDims()
    local ox, oy = df.global.window_x, df.global.window_y
    local corner = cursor.corner
    local x1,x2,y1,y2
    if corner then
        x1,x2=math.min(pos.x,corner.x)-ox,math.max(pos.x,corner.x)-ox
        y1,y2=math.min(pos.y,corner.y)-oy,math.max(pos.y,corner.y)-oy
    else
        x1,y1=pos.x-ox-cursor.width//2,pos.y-oy-cursor.height//2
        x2,y2=x1+cursor.width-1,y1+cursor.height-1
    end
    local screen = dfhack.screen
    local graphics = screen.inGraphicsMode()
    -- The local map layer ignores pen tint. Use the native green and red
    -- jump cursors so the footprint remains translucent at any map zoom.
    local tile = graphics and screen.findGraphicsTile('CURSORS', valid and 2 or 3, 0)
    local fg = valid and COLOR_LIGHTGREEN or COLOR_LIGHTRED
    for sy = math.max(y1, dims.map_y1), math.min(y2, dims.map_y2) do
        for sx = math.max(x1, dims.map_x1), math.min(x2, dims.map_x2) do
            if dfhack.maps.isValidTilePos(sx + ox, sy + oy, pos.z) then
                local pen = {fg=fg,ch=valid and '+' or 'X',tile=tile or nil}
                if not graphics then
                    local previous = screen.readTile(sx, sy, true)
                    if previous then
                        pen.bg = previous.bg
                        if previous.ch ~= 0 and previous.ch ~= 32 then pen.ch = previous.ch end
                    end
                end
                screen.paintTile(pen, sx, sy, nil, nil, true)
            end
        end
    end
end
