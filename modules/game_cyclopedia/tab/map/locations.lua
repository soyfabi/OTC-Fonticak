local Locations = {}
local catalog, pending
local aliases = {
    Bank = 'banco banker',
    Boat = 'barco puerto ship travel viaje',
    Travel = 'viaje transporte',
    Shop = 'tienda trade',
    Potions = 'shop tienda pociones potion'
}

local function parseAppearance(text)
    local item = tonumber(text)
    if item then
        if item >= 100 and item <= 65535 then return nil, item end
        return
    end
    local fields = {}
    for field in text:gmatch('[^,]+') do fields[#fields + 1] = tonumber(field) end
    if #fields ~= 7 or fields[1] < 1 or fields[1] > 65535 or fields[7] > 65535 then return end
    for i = 2, 6 do
        if fields[i] > 255 then return end
    end
    return { type = fields[1], head = fields[2], body = fields[3], legs = fields[4],
        feet = fields[5], addons = fields[6], mount = fields[7] }
end

local function parseCatalog(payload)
    local map, data = payload:match('^([^\n]*)\n(.*)$')
    if not map or #map > 100 then return end
    local entries = {}
    for line in data:gmatch('[^\r\n]+') do
        if #line > 400 then return end
        local name, kind, town, x, y, z, appearance =
            line:match('^([^|]+)|(%a+)|([^|]*)|(%d+)|(%d+)|(%d+)|([%d,]*)$')
        if not name then return end
        x, y, z = tonumber(x), tonumber(y), tonumber(z)
        if x >= 65535 or y >= 65535 or z > 15 then return end
        local outfit, item = parseAppearance(appearance)
        if not outfit and not item then return end
        local terms = table.concat({name, kind, town, aliases[kind] or '', 'npc'}, ' ')
        entries[#entries + 1] = {
            name = name, kind = kind, town = town, key = name:lower(), terms = terms:lower(),
            pos = { x = x, y = y, z = z }, outfit = outfit, item = item
        }
    end
    return entries
end

function Locations.reset()
    if pending then removeEvent(pending.timeout) end
    pending, catalog = nil, nil
end

function Locations.status()
    if not catalog then return pending and tr('Loading locations...') or tr('Local marks only') end
    return ''
end

function Locations.request(onComplete)
    local protocol = g_game.getProtocolGame()
    -- ProtocolGame gates sending on the server's extended opcode handshake.
    if catalog or pending or not protocol then return end
    pending = { protocol = protocol, parts = {}, onComplete = onComplete }
    pending.timeout = scheduleEvent(function()
        pending = nil
        onComplete(false)
    end, 10000)
    protocol:sendExtendedOpcode(ExtendedIds.CyclopediaLocations, 'locations:1')
end

function Locations.receive(protocol, _, buffer)
    if not pending or pending.protocol ~= protocol or #buffer > 8192 then return end
    local index, total, part = buffer:match('^L1|(%d+)|(%d+)|(.+)$')
    index, total = tonumber(index), tonumber(total)
    if not total or total > 256 or index ~= #pending.parts + 1 or index > total
        or (pending.total and pending.total ~= total) then return end
    pending.total = total
    pending.parts[index] = part
    if index < total then return end
    local entries = parseCatalog(table.concat(pending.parts))
    if not entries then return end
    local onComplete = pending.onComplete
    Locations.reset()
    catalog = entries
    onComplete(true)
end

function Locations.search(query, add)
    if not catalog or #query < 2 then return end
    local words = {}
    for word in query:gmatch('%S+') do words[#words + 1] = word end
    for _, entry in ipairs(catalog) do
        local matches = true
        for _, word in ipairs(words) do
            if not entry.terms:find(word, 1, true) then
                matches = false
                break
            end
        end
        if matches then
            add(entry, entry.key == query and 0 or entry.key:find(query, 1, true) == 1 and 1 or 3)
        end
    end
end

local serviceItems = {
    Bank = 3031,
    Boat = 2994, Shop = 21411, Potions = 266
}

local function showItem(widget, id)
    widget:setVisible(id ~= nil)
    if not id then return end
    widget:setItemId(id)
    widget:setItemCount(id == serviceItems.Bank and 100 or 1)
    widget:setDisplayCount(0)
end

local function portraitSize(mark)
    local thing = g_things.getThingType(mark.outfit.type, ThingCategoryCreature)
    local size = thing and thing:getRealSize() or 32
    -- UICreature draws into a two-tile frame. Keep the portrait within 28 px.
    return math.floor(28 * 64 / math.max(32, size))
end

local function showSymbol(symbol, mark, icon)
    if symbol.entry == mark then return end
    symbol.entry = mark.kind and mark or nil
    symbol:setIcon(icon or '')
    local item = mark.item
    local service = serviceItems[mark.kind]
    symbol.portrait:setVisible(mark.outfit ~= nil)
    if mark.outfit then
        mark.drawSize = mark.drawSize or portraitSize(mark)
        symbol.portrait:setCreatureSize(mark.drawSize)
        symbol.portrait:setOutfit(mark.outfit)
    end
    showItem(symbol.object, item)
    showItem(symbol.service, service)
end

local function describe(mark)
    if mark.kind then
        local detail = mark.kind
        if mark.town ~= '' then
            detail = detail .. ' - ' .. mark.town
        end
        return mark.name, detail
    end
    if mark.death then return tr('Last Death'), tr('Death'), '/images/game/minimap/flag12' end
    local name = mark.mapText ~= '' and mark.mapText or mark.description
    local kind = mark:getParent():getMarkName(mark.icon)
    return name ~= '' and name or kind, tr('Mark') .. ' - ' .. kind, mark.iconSource
end

local function displayMark(widget, mark)
    local title, detail, icon = describe(mark)
    showSymbol(widget.symbol, mark, icon)
    local p = mark.pos
    widget:setTooltip(string.format('%s\n%s\n%d, %d  -  %s %d', title, detail, p.x, p.y, tr('Floor'), p.z))
    return title, detail
end

-- One temporary pin, independent of the player's saved minimap flags.
function Locations.select(minimap, mark)
    local pin = minimap.locationPin
    if not mark or not mark.kind then
        if pin then
            minimap.locationPin = nil
            pin:destroy()
            minimap:updateMarkerPulse()
        end
        return
    end
    if not pin then
        pin = g_ui.createWidget('CyclopediaLocationPin', minimap)
        if not pin then return end
        minimap.locationPin = pin
    end
    displayMark(pin, mark)
    pin.pos = mark.pos
    minimap:centerInPosition(pin, mark.pos)
    pin:setVisible(minimap:getCameraPosition().z == mark.pos.z)
    pin:raise()
    minimap:updateMarkerPulse()
end

local visibleRows = 4

function Locations.setup(list, setElidedText, selectMark)
    list.setElidedText = setElidedText
    local scroll = list.scroll
    scroll:setMinimum(0)
    scroll:setVisibleItems(visibleRows)
    scroll.onValueChange = function() Locations.render(list) end
    list.onMouseWheel = function(_, _, direction)
        if direction == MouseWheelUp then scroll:decrement() else scroll:increment() end
        return true
    end
    for i = 1, visibleRows do
        local row = g_ui.createWidget('CyclopediaLocationRow', list.rows)
        row.onClick = function(widget) selectMark(widget.mark) end
    end
end

function Locations.render(list)
    if not list.results then return end
    local player = g_game.getLocalPlayer()
    local origin = player and player:getPosition()
    for i, row in ipairs(list.rows:getChildren()) do
        local result = list.results[list.scroll:getValue() + i]
        local mark = result and result.flag
        row.mark = mark
        row:setVisible(mark ~= nil)
        if mark then
            local title, detail = displayMark(row, mark)
            row:setOn(mark == list.selected)
            list.setElidedText(row.title, title)
            list.setElidedText(row.details, detail)
            local distance = origin and string.format('  %.0f sqm', Position.distance(origin, mark.pos)) or ''
            row.position:setText(tr('Floor') .. ' ' .. mark.pos.z .. distance)
            if row.position:getTextSize().width > row.position:getWidth() then
                row.position:setText('Z ' .. mark.pos.z .. distance)
            end
        end
    end
end

function Locations.update(list, results, selected, index)
    list.results = results
    list.selected = selected
    local scroll = list.scroll
    scroll:setVirtualChilds(#results)
    scroll:setMaximum(math.max(0, #results - visibleRows))
    if not index then
        scroll:setValue(0)
    elseif index <= scroll:getValue() or index > scroll:getValue() + visibleRows then
        scroll:setValue(index - 1)
    end
    Locations.render(list)
end

return Locations
