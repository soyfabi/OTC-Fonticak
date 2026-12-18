-- Actions 1 and 2 used U32 prices. Distinct actions prevent mixed-version decoding.
local OPCODE, LIST, BUY, ERROR = 0x4D, 4, 5, 3
local VISIBLE_ROWS = 6
local UI, confirmation, timeout, pending
local refreshAfter, needsRefresh = 0, false
local houses, filtered, incoming = {}, {}, {}
local selected, preview, refreshPreview

function refreshHousePreview()
    if selected and refreshPreview then refreshPreview() end
end

local function closeConfirmation()
    if confirmation and not confirmation:isDestroyed() then confirmation:destroy() end
    confirmation = nil
end

local function finishRequest()
    removeEvent(timeout)
    timeout, pending = nil, nil
    incoming = {}
    if UI then UI.refresh:setEnabled(true) end
end

function Cyclopedia.clearHousesUI()
    closeConfirmation()
    finishRequest()
    if UI and not UI:isDestroyed() then UI:destroy() end
    UI, selected, preview, refreshPreview = nil, nil, nil, nil
    refreshAfter, needsRefresh = 0, false
    houses, filtered = {}, {}
end

-- LuaJIT numbers lose integer precision above 2^53. Keep the little-endian
-- U64 words intact for confirmation and split the display into decimal groups.
local function readPrice(msg)
    local low = msg:getU32()
    local high = msg:getU32()
    local group, word = 1000000, 4294967296
    local tail = (high % group) * word + low
    local head = math.floor(high / group) * word + math.floor(tail / group)
    local digits = head == 0 and tostring(tail) or string.format('%.0f%06d', head, tail % group)
    return {low = low, high = high, text = comma_value(digits)}
end

local function priceText(house)
    return house.price and house.price.text or '-'
end

local function canBuy(house)
    return house ~= nil and not pending and not needsRefresh and not house.occupied and house.price ~= nil
end

local function selectHouse(house)
    selected = house
    local detail = UI.detail
    for _, row in ipairs(UI.listing.rows:getChildren()) do
        row:setOn(row.house == house)
    end
    detail.buy:setEnabled(canBuy(house))
    detail.locate:setEnabled(house ~= nil)
    detail:setVisible(house ~= nil)
    preview(house)
    if not house then return end
    detail.title:setText(house.name)
    detail.locate:setTooltip(string.format('Entrance: %d, %d, %d', house.pos.x, house.pos.y, house.pos.z))
    detail.location:setText(house.town .. (house.guildhall and '  -  Guildhall' or '  -  House'))
    detail.owner:setText(house.occupied and ('Owner: ' .. (house.owner ~= '' and house.owner or 'Unknown')) or 'Available')
    detail.owner:setColor(house.occupied and '#c0c0c0' or '#9cdb8b')
    detail.cost:setText(house.price and 'Price: ' .. priceText(house) .. ' gold' or 'Purchases disabled')
    detail.buy:setText(house.occupied and 'Occupied' or (house.guildhall and 'Buy guildhall' or 'Buy house'))
end

-- Reuse six rows even when browsing all cities.
local function renderRows()
    local list = UI.listing
    local offset = list.scroll:getValue()
    for i, row in ipairs(list.rows:getChildren()) do
        local house = filtered[offset + i]
        row.house = house
        row:setVisible(house ~= nil)
        if house then
            row:setOn(house == selected)
            row.name:setText(house.name)
            row.sizeLabel:setText('Size: ' .. house.size .. ' sqm')
            row.beds:setText('Max. Beds: ' .. house.beds)
            row.price:setText('Price: ' .. priceText(house))
            row.coin:setVisible(house.price ~= nil)
            local owner = house.owner ~= '' and ' by ' .. house.owner or ''
            row.status:setText(house.occupied and 'Occupied' .. owner or 'Available')
            row.status:setColor(house.occupied and '#cccccc' or '#8be879')
            row.occupiedCheck:setVisible(house.occupied)
            row.status:setTextOffset({ x = house.occupied and 16 or 0, y = 0 })
            row:setTooltip(house.name .. ' - ' .. house.town)
        end
    end
end

local function filter(reset)
    local query = UI.search:getText():lower():trim()
    local town = UI.town:getCurrentOption().data
    local occupancy = UI.occupancy:getCurrentIndex()
    local sort = UI.sort:getCurrentIndex()
    filtered = {}
    for _, house in ipairs(houses) do
        if (not town or house.town == town)
            and (UI.all:isChecked() or house.guildhall == UI.halls:isChecked())
            and (occupancy == 1 or house.occupied == (occupancy == 3))
            and house.search:find(query, 1, true) then
            filtered[#filtered + 1] = house
        end
    end
    table.sort(filtered, function(a, b)
        if sort == 2 and a.size ~= b.size then return a.size > b.size end
        if sort == 3 then
            if not a.price or not b.price then
                if a.price ~= b.price then return a.price ~= nil end
            elseif a.price.high ~= b.price.high then
                return a.price.high < b.price.high
            elseif a.price.low ~= b.price.low then
                return a.price.low < b.price.low
            end
        end
        if a.sortName ~= b.sortName then return a.sortName < b.sortName end
        return a.id < b.id
    end)
    local list = UI.listing
    list.scroll:setStep(not town and #filtered > VISIBLE_ROWS * 2 and 3 or 1)
    list.scroll:setVirtualChilds(#filtered)
    list.scroll:setMaximum(math.max(0, #filtered - VISIBLE_ROWS))
    if reset then list.scroll:setValue(0) end
    if not pending then
        list.notice:setText(#filtered == 0 and 'No matching properties' or '')
        list.notice:setVisible(#filtered == 0)
    end
    UI.refresh:setTooltip(#filtered .. ' properties')
    local choice = filtered[list.scroll:getValue() + 1]
    if selected and not reset then
        for _, house in ipairs(filtered) do
            if house.id == selected.id then choice = house break end
        end
    end
    renderRows()
    selectHouse(choice)
end

local function updateTowns()
    local current = UI.town:getCurrentOption().text
    local towns, seen = {}, {}
    for _, house in ipairs(houses) do
        if not seen[house.town] then
            towns[#towns + 1] = house.town
            seen[house.town] = true
        end
    end
    table.sort(towns)
    UI.town.onOptionChange = nil
    UI.town:clearOptions()
    UI.town:addOption('All cities')
    for _, name in ipairs(towns) do UI.town:addOption(name, name) end
    UI.town:setCurrentOption(current, true)
    UI.town.onOptionChange = function() filter(true) end
end

local function request(action, house)
    if pending then return end
    local protocol = g_game.getProtocolGame()
    if not protocol or not g_game.isOnline() then return end
    local msg = OutputMessage.create()
    msg:addU8(OPCODE)
    msg:addU8(action)
    if action == BUY then
        msg:addU32(house.id)
        msg:addU8(house.guildhall and 1 or 0)
        msg:addU32(house.price.low)
        msg:addU32(house.price.high)
    end
    pending = action
    UI.refresh:disable()
    UI.detail.buy:disable()
    UI.listing.notice:show()
    UI.listing.notice:setText(action == BUY and 'Confirming purchase...' or 'Loading houses...')
    timeout = scheduleEvent(function()
        finishRequest()
        needsRefresh = true
        UI.listing.notice:setText('No response. Refresh to retry.')
        if action == BUY then
            displayInfoBox('Houses', 'Purchase status unknown. Refresh and verify ownership before trying again.')
        end
    end, 8000)
    protocol:send(msg)
end

local function confirmPurchase()
    local house = selected
    if confirmation or not canBuy(house) then return end
    local source = house.guildhall and 'The guild bank pays first. If it cannot cover the price,\nyour personal funds will be used.'
        or 'Payment will come from your inventory and bank.'
    local text = string.format('Buy %s in %s for %s gold?\n\n%s', house.name, house.town, priceText(house), source)
    local function buy()
        closeConfirmation()
        if UI and UI:isVisible() and selected == house and canBuy(house) then request(BUY, house) end
    end
    confirmation = displayGeneralBox('Confirm purchase', text, {
        { text = 'Buy', callback = buy }, { text = 'Cancel', callback = closeConfirmation }
    }, closeConfirmation, closeConfirmation)
end

local function readHouse(msg)
    local h = {}
    h.id = msg:getU32()
    h.name = msg:getString()
    h.sortName = h.name:lower():gsub('%d+', function(n) return string.format('%06d', tonumber(n)) end)
    h.town = msg:getString()
    h.guildhall = msg:getU8() == 1
    h.occupied = msg:getU8() == 1
    h.owner = msg:getString()
    h.size = msg:getU16()
    h.beds = msg:getU16()
    if msg:getU8() == 1 then h.price = readPrice(msg) end
    h.pos = { x = msg:getU16(), y = msg:getU16(), z = msg:getU8() }
    h.search = (h.name .. ' ' .. h.town .. ' ' .. h.owner):lower()
    return h
end

local function receive(_, msg)
    local action = msg:getU8()
    if action == LIST then
        local last = msg:getU8() == 1
        for i = 1, msg:getU8() do
            local h = readHouse(msg)
            if UI and pending == LIST then incoming[#incoming + 1] = h end
        end
        if not last or not UI or pending ~= LIST then return end
        houses = incoming
        finishRequest()
        refreshAfter = g_clock.millis() + 1500
        needsRefresh = false
        updateTowns()
        filter(false)
    elseif action == BUY then
        local success = msg:getU8() == 1
        local message = msg:getString()
        local updated = readHouse(msg)
        if not UI then return end
        if pending == BUY then finishRequest() end
        for i, h in ipairs(houses) do
            if h.id == updated.id then houses[i] = updated break end
        end
        filter(false)
        displayInfoBox(success and 'Purchase complete' or 'Purchase failed', message)
    elseif action == ERROR then
        local message = msg:getString()
        if not UI then return end
        finishRequest()
        filter(false)
        displayInfoBox('Houses', message)
    end
end

function Cyclopedia.initHousesProtocol()
    ProtocolGame.registerOpcode(OPCODE, receive)
end

function Cyclopedia.terminateHousesProtocol()
    ProtocolGame.unregisterOpcode(OPCODE)
end

function showHouses()
    if not UI then
        UI = g_ui.loadUI('houses', getContentContainer())
        local function options(combo, labels)
            for _, label in ipairs(labels) do combo:addOption(label) end
            combo.onOptionChange = function() filter(true) end
        end
        options(UI.town, { 'All cities' })
        local types = { UI.all, UI.homes, UI.halls }
        UI.all:setChecked(true)
        for _, button in ipairs(types) do
            button.onClick = function(clicked)
                for _, option in ipairs(types) do option:setChecked(option == clicked) end
                filter(true)
            end
        end
        options(UI.occupancy, { 'All states', 'Available', 'Occupied' })
        options(UI.sort, { 'Sort by name', 'Sort by size', 'Sort by price' })
        UI.search.onTextChange = function() filter(true) end
        local list = UI.listing
        list.scroll:setVisibleItems(VISIBLE_ROWS)
        list.scroll.onValueChange = renderRows
        list.onMouseWheel = function(_, _, direction)
            if direction == MouseWheelUp then
                list.scroll:decrement()
            else
                list.scroll:increment()
            end
            return true
        end
        for i = 1, VISIBLE_ROWS do
            local row = g_ui.createWidget('HouseRow', list.rows)
            row.onClick = function(widget) selectHouse(widget.house) end
        end
        preview, refreshPreview = Cyclopedia.createHousePreview(UI.detail)
        UI.detail.buy.onClick = confirmPurchase
        UI.detail.locate.onClick = function()
            if not selected then return end
            local pos = selected.pos
            toggleWindow('map')
            if Cyclopedia.centerMapAtPosition(pos, 2) then
                local map = Cyclopedia.getMapMinimapWidget()
                local marker = g_ui.createWidget('UIWidget', map)
                marker:setSize('16 16')
                marker:setImageSource('/game_cyclopedia/images/icon-map-house')
                marker:setTooltip(selected.name)
                map:centerInPosition(marker, pos)
            end
        end
        UI.refresh.onClick = function() request(LIST) end
        UI.onVisibilityChange = function(_, visible)
            if not visible then closeConfirmation() end
        end
        filter(true)
    end
    UI:show()
    if needsRefresh or g_clock.millis() >= refreshAfter then request(LIST) end
end
