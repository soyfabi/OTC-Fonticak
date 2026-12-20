local Locations = {}
local catalog
local aliases = {
    Bank = 'banco banker',
    Depot = 'dp deposito depósito locker',
    Temple = 'templo city ciudad',
    Boat = 'barco puerto ship travel viaje',
    Travel = 'viaje transporte',
    Shop = 'tienda trade',
    Potions = 'shop tienda pociones potion'
}

local function loadCatalog()
    local entries = {}
    local path = '/game_cyclopedia/tab/map/global860.txt'
    if not g_resources.fileExists(path) then return entries end
    local pattern = '([^|\r\n]+)|(%a+)|([^|]*)|(%d+)|(%d+)|(%d+)|([%d,]*)'
    for name, kind, town, x, y, z, appearance in g_resources.readFileContents(path):gmatch(pattern) do
        local npc = kind ~= 'Depot' and kind ~= 'Temple'
        local terms = table.concat({name, kind, town, aliases[kind] or '', npc and 'npc' or ''}, ' ')
        entries[#entries + 1] = {
            name = name, kind = kind, town = town, key = name:lower(), terms = terms:lower(),
            pos = { x = tonumber(x), y = tonumber(y), z = tonumber(z) }, appearance = appearance
        }
    end
    return entries
end

function Locations.search(query, add)
    if g_game.getClientVersion() ~= 860 or #query < 2 then return end
    catalog = catalog or loadCatalog()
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
    Bank = 3031, Depot = 3497, Temple = 3077,
    Boat = 2994, Shop = 21411, Potions = 266
}

local function showItem(widget, id)
    widget:setVisible(id ~= nil)
    if not id then return end
    widget:setItemId(id)
    widget:setItemCount(id == serviceItems.Bank and 100 or 1)
    widget:setDisplayCount(0)
end

local function prepareOutfit(mark)
    local values = {}
    for value in mark.appearance:gmatch('%d+') do values[#values + 1] = tonumber(value) end
    mark.outfit = { type = values[1], head = values[2], body = values[3], legs = values[4],
        feet = values[5], addons = values[6], mount = values[7] }
    local thing = g_things.getThingType(mark.outfit.type, ThingCategoryCreature)
    local size = thing and thing:getRealSize() or 32
    -- UICreature draws into a two-tile frame. Keep the portrait within 28 px.
    mark.drawSize = math.floor(28 * 64 / math.max(32, size))
end

local function showSymbol(symbol, mark, icon)
    if symbol.entry == mark then return end
    symbol.entry = mark.kind and mark or nil
    symbol:setIcon(icon or '')
    local appearance = mark.appearance or ''
    local item = tonumber(appearance)
    local service = serviceItems[mark.kind]
    local npc = appearance ~= ''
    local creature = npc and item == nil
    symbol.portrait:setVisible(creature)
    if creature then
        if not mark.outfit then prepareOutfit(mark) end
        symbol.portrait:setCreatureSize(mark.drawSize)
        symbol.portrait:setOutfit(mark.outfit)
    end
    if not npc then
        item, service = service, nil
    end
    showItem(symbol.object, item)
    showItem(symbol.service, service)
end

local function describe(mark)
    if mark.kind then
        local detail = mark.kind
        if mark.town ~= '' then
            detail = mark.kind == 'Depot' and mark.town or detail .. ' - ' .. mark.town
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
