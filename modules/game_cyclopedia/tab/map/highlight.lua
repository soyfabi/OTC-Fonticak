-- One surface mask per region. Both map renderers use the same minimap projection.
local Highlight = {}

function Highlight.resize(map)
    local layer = map.areaHighlight
    if not layer then return end
    local scale = map:getScale()
    local bounds = layer.bounds
    -- Position anchors track tile centers. The image starts at the tile edge.
    local offset = -math.floor(scale / 2)
    layer:setMarginLeft(offset)
    layer:setMarginTop(offset)
    layer:setSize({
        width = math.max(1, math.floor(bounds.width * scale + 0.5)),
        height = math.max(1, math.floor(bounds.height * scale + 0.5))
    })
end

function Highlight.show(map, selection, region, pos)
    if map.areaHighlight then
        map.areaHighlight:destroy()
        map.areaHighlight = nil
    end
    if not pos or g_game.getClientVersion() ~= 860 then return end

    local path = '/game_cyclopedia/tab/map/global860/' .. region.id .. '.png'
    if not g_resources.fileExists(path) then return end
    local bounds, origin = selection.bounds, region.bounds
    local layer = g_ui.createWidget('UIWidget', map)
    map.areaHighlight = layer
    layer.bounds = bounds
    layer:setPhantom(true)
    layer:setFocusable(false)
    layer:setImageSource(path)
    layer:setImageClip(string.format('%d %d %d %d', bounds.x - origin.x, bounds.y - origin.y,
        bounds.width, bounds.height))
    layer:setImageSmooth(true)
    layer:setImageColor('#ffdb12')
    layer:lower()
    Highlight.resize(map)
    map:anchorPosition(layer, AnchorLeft, pos, AnchorHorizontalCenter)
    map:anchorPosition(layer, AnchorTop, pos, AnchorVerticalCenter)

    local event
    local function stop()
        removeEvent(event)
        event = nil
    end
    layer.onDestroy = stop
    layer.onVisibilityChange = function(_, visible)
        stop()
        if not visible then return end
        local start = g_clock.millis()
        layer:setOpacity(0.65)
        event = cycleEvent(function()
            local phase = (g_clock.millis() - start) % 1400 / 1400
            layer:setOpacity(0.43 + 0.22 * math.cos(phase * 2 * math.pi))
        end, 16)
    end
    layer.onVisibilityChange(layer, layer:isVisible())
end

return Highlight
