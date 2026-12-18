-- Static map geometry only. Prices and ownership always come from the server.
local plans
local function loadPlans()
    local path = '/game_cyclopedia/tab/houses/global860.txt'
    if not g_resources.fileExists(path) then return {} end
    local index = {}
    for id, z, x, y, cells in g_resources.readFileContents(path):gmatch('(%d+)|(%d+)|(%d+)|(%d+)|([^\r\n]+)') do
        id, z = tonumber(id), tonumber(z)
        index[id] = index[id] or {}
        index[id][z] = { x = tonumber(x), y = tonumber(y), cells = cells }
    end
    return index
end

local function drawItem(canvas, id, x, y, z, left, top, scale)
    local thing = g_things.getThingType(id, ThingCategoryItem)
    if not thing then return end
    local w, h = thing:getWidth(), thing:getHeight()
    local nx, ny, nz = thing:getNumPatternX(), thing:getNumPatternY(), thing:getNumPatternZ()
    if nx * ny * nz == 0 then return end
    local sprites = thing:getSprites()
    local count = w * h * thing:getLayers()
    local start = ((z % nz * ny + y % ny) * nx + x % nx) * count
    left = left - math.floor(thing:getDisplacementX() * scale / 32)
    top = top - math.floor(thing:getDisplacementY() * scale / 32)
    for i = 0, count - 1 do
        local sprite = sprites[start + i + 1]
        if sprite and sprite > 0 then
            local part = g_ui.createWidget('HouseSprite', canvas)
            part:setSize({width = scale, height = scale})
            part:setMarginLeft(left - i % w * scale)
            part:setMarginTop(top - math.floor(i / w) % h * scale)
            part:setSpriteId(sprite)
        end
    end
end

-- Fill unexplored house tiles from the item palette without changing the player's minimap.
local function drawClassicTile(canvas, items, x, y, z, left, top, scale)
    local color = g_map.getMinimapColor({x = x, y = y, z = z})
    if color > 0 and color < 216 then return end
    for id in items:gmatch('%d+') do
        local thing = g_things.getThingType(tonumber(id), ThingCategoryItem)
        if thing then
            local value = thing:getMinimapColor()
            if value > 0 and value < 216 then color = value end
        end
    end
    if color <= 0 or color >= 216 then return end
    local tile = g_ui.createWidget('HouseShade', canvas)
    tile:setBackgroundColor(string.format('#%02x%02x%02x',
        math.floor(color / 36) * 51, math.floor(color / 6) % 6 * 51, color % 6 * 51))
    tile:setSize({width = scale, height = scale})
    tile:setMarginLeft(left)
    tile:setMarginTop(top)
end

-- Merge adjacent tiles into horizontal runs, preserving holes and irregular edges.
local function drawFootprint(canvas, pulse, floor, originX, originY, scale, shadeOutside)
    local width, height = canvas:getWidth(), canvas:getHeight()
    -- Reuse the visible strips while dragging instead of rebuilding them for every pixel.
    local used = { [pulse] = 0, [canvas] = 0 }
    local function band(inside, x, y, right, bottom)
        if not inside and not shadeOutside then return end
        x, y = math.max(0, math.floor(x + 0.5)), math.max(0, math.floor(y + 0.5))
        right, bottom = math.min(width, math.floor(right + 0.5)), math.min(height, math.floor(bottom + 0.5))
        if right <= x or bottom <= y then return end
        local parent = inside and pulse or canvas
        used[parent] = used[parent] + 1
        local strip = parent:getChildByIndex(used[parent])
            or g_ui.createWidget(inside and 'HouseHighlight' or 'HouseShade', parent)
        strip:setMarginLeft(x)
        strip:setMarginTop(y)
        strip:setSize({width = right - x, height = bottom - y})
    end

    local row, start, cursor = originY, nil, 0
    band(false, 0, 0, width, row)
    for dx, dy in floor.cells:gmatch('(%d+),(%d+),[^;]*') do
        local left, top = originX + tonumber(dx) * scale, originY + tonumber(dy) * scale
        if not start or top ~= row or math.abs(left - cursor) > 0.5 then
            if start then band(true, start, row, cursor, row + scale) end
            if top ~= row then
                band(false, cursor, row, width, row + scale)
                band(false, 0, row + scale, width, top)
                row, cursor = top, 0
            end
            band(false, cursor, row, left, row + scale)
            start = left
        end
        cursor = left + scale
    end
    if start then band(true, start, row, cursor, row + scale) end
    band(false, cursor, row, width, row + scale)
    band(false, 0, row + scale, width, height)
    for parent, count in pairs(used) do
        for i = parent:getChildCount(), count + 1, -1 do
            parent:getChildByIndex(i):destroy()
        end
    end
end

local function setupPulse(pulse)
    local event
    local function stop()
        removeEvent(event)
        event = nil
    end
    pulse.onDestroy = stop
    pulse.onVisibilityChange = function(_, visible)
        stop()
        if not visible then return end
        local started = g_clock.millis()
        pulse:setOpacity(0)
        event = cycleEvent(function()
            local phase = (g_clock.millis() - started) % 2000 / 2000
            pulse:setOpacity(0.21 * (1 - math.cos(phase * 2 * math.pi)))
        end, 16)
    end
end

function Cyclopedia.createHousePreview(detail)
    local frame = detail.mapFrame
    local canvas, map = frame.plan, frame.preview
    local pulse = frame.pulse
    setupPulse(pulse)
    local house, floors, z, scale, centerX, centerY

    local function nextFloor(step)
        for level = z + step, step == 1 and 15 or 0, step do
            if floors[level] then return level end
        end
    end

    local function drawLayer(layer, level)
        local offset = z - level
        layer:setCameraPosition({x = centerX + offset, y = centerY + offset, z = level})
        layer:setScale(scale)
        local satellite, hd, disabled = Cyclopedia.applyMapLayers(layer, false)
        if hd then
            if layer.setHdAnimations then
                layer:setHdAnimations(not modules.client_options.getOption('disableMinimapAnimations'))
            end
            if layer.setShowFloorItems then layer:setShowFloorItems(false) end
        end
        return satellite or hd, disabled
    end

    local detailed, disabled, hasTileWidgets
    local function drawOverlay(scale)
        local floor = floors[z]
        local useSprites = not detailed and not disabled
        canvas:setBackgroundColor(useSprites and '#38312ac2' or '#00000000')
        if hasTileWidgets or not floor then canvas:destroyChildren() end
        hasTileWidgets = not detailed and floor ~= nil
        pulse:setVisible(floor ~= nil)
        if not floor then
            pulse:destroyChildren()
            local point = map:getTilePoint(house.pos)
            frame.marker:setMarginLeft(point.x - map:getX() - frame.marker:getWidth() / 2)
            frame.marker:setMarginTop(point.y - map:getY() - frame.marker:getHeight() / 2)
            return
        end

        local layout = canvas:getLayout()
        layout:disableUpdates()
        local width, height = canvas:getWidth(), canvas:getHeight()
        -- Use the same pixel projection as the map, including partial-tile pans.
        local point = map:getTilePoint({x = floor.x, y = floor.y, z = z})
        local originX = point.x - canvas:getX() + (width % 2 - scale) / 2
        local originY = point.y - canvas:getY() + (height % 2 - scale) / 2
        drawFootprint(canvas, pulse, floor, originX, originY, scale, not useSprites)
        if not detailed then
            for dx, dy, items in floor.cells:gmatch('(%d+),(%d+),([%d,]+)') do
                local x, y = floor.x + tonumber(dx), floor.y + tonumber(dy)
                local left = math.floor(originX + tonumber(dx) * scale + 0.5)
                local top = math.floor(originY + tonumber(dy) * scale + 0.5)
                if left > -scale and top > -scale and left < width + scale and top < height + scale then
                    if disabled then
                        drawClassicTile(canvas, items, x, y, z, left, top, scale)
                    else
                        for id in items:gmatch('%d+') do
                            drawItem(canvas, tonumber(id), x, y, z, left, top, scale)
                        end
                    end
                end
            end
        end
        layout:enableUpdates()
        layout:update()
    end

    local function updateZoomButtons()
        detail.zoomIn:setEnabled(scale < 32)
        detail.zoomOut:setEnabled(scale > 2)
    end

    local function draw()
        map:finishSmoothZoom()
        local floor = floors[z]
        frame.marker:setVisible(not floor)
        detail.up:setEnabled(nextFloor(-1) ~= nil)
        detail.down:setEnabled(nextFloor(1) ~= nil)
        updateZoomButtons()
        detail.floor:setText('Z ' .. z)
        detailed, disabled = drawLayer(map, z)
        local showGround = detailed and z < 7
        frame.ground:setVisible(showGround)
        if showGround then
            drawLayer(frame.ground, 7)
        elseif frame.ground.setHdMode then
            frame.ground:setHdMode(false, false)
        end
        map:setColor(showGround and '#00000000' or z == 7 and '#336699' or '#242424')
        drawOverlay(map:getScale())
    end

    -- The minimap's default wheel zoom uses its own zoom index. Keep the house
    -- controls on one scale and project both overlays at every animation step.
    map.onSmoothZoomScaleChange = function(_, current)
        if not house then return end
        if frame.ground:isExplicitlyVisible() then frame.ground:setScale(current) end
        drawOverlay(current)
    end

    local function zoom(inward)
        local target = inward and math.min(32, math.ceil(scale * 1.3)) or math.max(2, math.floor(scale / 1.3))
        if target == scale then return end
        scale = target
        if detailed and not modules.client_options.getOption('disableMinimapSmoothZoom') then
            updateZoomButtons()
            map:startSmoothZoom(scale)
        else
            draw()
        end
    end

    local function fit(level)
        z = level
        centerX, centerY, scale = house.pos.x, house.pos.y, 5
        local floor = floors[z]
        if floor then
            local w, h = 0, 0
            for dx, dy in floor.cells:gmatch('(%d+),(%d+),[^;]*') do
                w, h = math.max(w, tonumber(dx)), math.max(h, tonumber(dy))
            end
            centerX, centerY = floor.x + math.floor(w / 2), floor.y + math.floor(h / 2)
            scale = math.max(2, math.floor(math.min(32, canvas:getWidth() / (w + 3), canvas:getHeight() / (h + 3))))
        end
        draw()
    end

    local function pan(dx, dy)
        map:panByPixels(dx, dy)
        if frame.ground:isExplicitlyVisible() then frame.ground:panByPixels(dx, dy) end
        local center = map:getCameraPosition()
        centerX, centerY = center.x, center.y
        drawOverlay(map:getScale())
    end

    -- This preview is for inspection only. Suppress walking and map flag menus.
    map.onMouseRelease = function() return true end
    map.onDragEnter = function(widget, pos)
        if not house then return false end
        widget:finishSmoothZoom()
        widget.dragReference = pos
        return true
    end
    map.onDragMove = function(widget, pos)
        if not house then return false end
        pan(pos.x - widget.dragReference.x, pos.y - widget.dragReference.y)
        widget.dragReference = pos
        return true
    end

    detail.rose.onClick = function(widget, pos)
        local point = widget:getPosition()
        local dx, dy = pos.x - point.x - 21, pos.y - point.y - 21
        if math.abs(dx) < 6 and math.abs(dy) < 6 then return fit(z) end
        map:finishSmoothZoom()
        pan(math.abs(dx) < 6 and 0 or (dx > 0 and -scale or scale),
            math.abs(dy) < 6 and 0 or (dy > 0 and -scale or scale))
    end
    detail.up.onClick = function() fit(nextFloor(-1)) end
    detail.down.onClick = function() fit(nextFloor(1)) end
    detail.reset.onClick = function() fit(z) end
    detail.zoomIn.onClick = function() zoom(true) end
    detail.zoomOut.onClick = function() zoom(false) end
    map.onMouseWheel = function(_, _, direction)
        if not house then return true end
        local modifiers = g_keyboard.getModifiers()
        if modifiers == KeyboardNoModifier then
            zoom(direction == MouseWheelUp)
        elseif modifiers == KeyboardCtrlModifier then
            local level = nextFloor(direction == MouseWheelUp and 1 or -1)
            if level then fit(level) end
        end
        return true
    end

    return function(selection)
        if selection == house then return end
        house = selection
        if not house then
            map:finishSmoothZoom()
            pulse:hide()
            pulse:destroyChildren()
            canvas:destroyChildren()
            return
        end
        plans = plans or loadPlans()
        floors = g_game.getClientVersion() == 860 and plans[house.id] or {}
        z = house.pos.z
        fit(floors[z] and z or nextFloor(-1) or nextFloor(1) or z)
    end, draw
end
