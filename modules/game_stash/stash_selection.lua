StashSelection = {}

local panel, stash, grid, cancelClick, send
local selected, order = {}, {}
local running, pending, timer
local nextAllowed = 0

local function key(entry)
    return entry.itemId .. ':' .. entry.tier
end

function StashSelection.mark(row)
    local item = row:getItem()
    if item then
        -- Opaque white clears the native sprite pulse; translucent white enables it.
        item:setMarked(selected[key(row.stashEntry)] and '#ffffff80' or '#ffffff')
    end
end

local function stop()
    if timer then removeEvent(timer) end
    timer, pending, running = nil, nil, false
end

local function draw()
    for _, row in ipairs(grid:getChildren()) do StashSelection.mark(row) end
    if #order == 0 then
        panel:hide()
        panel.entries:destroyChildren()
        return
    end
    local rows = panel.entries:getChildren()
    local total = 0
    panel.entries:disableUpdateTemporarily()
    for index, id in ipairs(order) do
        local entry = selected[id]
        total = total + entry.amount
        local row = rows[index] or g_ui.createWidget('StashSelectionRow', panel.entries)
        if row.selectionKey ~= id then
            row.selectionKey = id
            row.icon:setItemId(entry.itemId)
            ItemsDatabase.setTier(row.icon, entry.tier)
            row.itemName:setText(entry.displayName)
            row:setTooltip(entry.displayName)
            row.removeButton.onClick = function() StashSelection.toggle(entry) end
        end
        row.quantity:setText('x ' .. entry.amount .. (entry.tier > 0 and '   Tier ' .. entry.tier or ''))
        row.removeButton:setEnabled(not running)
    end
    for i = #rows, #order + 1, -1 do rows[i]:destroy() end
    panel.summary:setText(running and tr('Retrieving... %d remaining', #order)
        or tr('Selected: %d     Quantity: %d', #order, total))
    panel.retrieveButton:setEnabled(not running)
    if not panel:isVisible() then
        local x = stash:getX() + stash:getWidth() + 6
        if x + panel:getWidth() > stash:getParent():getWidth() then
            x = stash:getX() - panel:getWidth() - 6
            if x < 0 then x = stash:getX() + stash:getWidth() - panel:getWidth() - 18 end
        end
        panel:setPosition({x = x, y = stash:getY() + 60})
        panel:bindRectToParent()
        panel:show()
    end
    panel:raise()
end

function StashSelection.toggle(entry)
    if running then return end
    cancelClick()
    local id = key(entry)
    if selected[id] then
        selected[id] = nil
        for i, value in ipairs(order) do
            if id == value then table.remove(order, i) break end
        end
    else
        selected[id] = entry
        table.insert(order, id)
    end
    draw()
end

function StashSelection.clear()
    cancelClick()
    stop()
    selected, order = {}, {}
    draw()
end

function StashSelection.busy()
    return running
end

function StashSelection.hasItems()
    return #order > 0
end

function StashSelection.suspend()
    stop()
    panel:hide()
end

local function fail(message)
    stop()
    draw()
    modules.game_textmessage.displayFailureMessage(message)
end

-- The server returns a full stash snapshot after each withdrawal, including
-- rejected requests. Advance only when the requested quantity disappeared.
local function dispatch()
    timer = nil
    if not stash:isVisible() or not running then stop() return end
    local delay = nextAllowed - g_clock.millis()
    if delay > 0 then
        timer = scheduleEvent(dispatch, delay)
        return
    end
    pending = selected[order[1]]
    nextAllowed = g_clock.millis() + 600
    timer = scheduleEvent(function()
        timer = nil
        fail(tr('No stash response. Reopen the stash to check the remaining items.'))
    end, 6000)
    send(pending)
end

function StashSelection.sync(entries)
    if #order == 0 then return end
    local available = {}
    for _, entry in ipairs(entries) do available[key(entry)] = entry end
    local rejected = pending and available[key(pending)] ~= nil
    local changed = false
    for i = #order, 1, -1 do
        local id = order[i]
        local entry = available[id]
        if not entry then
            selected[id] = nil
            table.remove(order, i)
        else
            if selected[id].amount ~= entry.amount then changed = true end
            selected[id] = entry
        end
    end
    if #order == 0 then
        stop()
    elseif rejected or (running and changed) then
        stop()
    elseif pending then
        removeEvent(timer)
        pending = nil
        timer = scheduleEvent(dispatch, 1)
    end
    draw()
end

function StashSelection.noteWithdrawal()
    nextAllowed = g_clock.millis() + 600
end

function StashSelection.canQuickRetrieve()
    if g_clock.millis() < nextAllowed then
        modules.game_textmessage.displayFailureMessage(tr('Please wait before retrieving another item.'))
        return false
    end
    return not running
end

function StashSelection.init(window, items, cancelPendingClick, sendEntry)
    stash, grid, cancelClick, send = window, items, cancelPendingClick, sendEntry
    panel = g_ui.displayUI('stash_selection')
    panel.cancelButton.onClick = StashSelection.clear
    panel.retrieveButton.onClick = function()
        if running or #order == 0 then return end
        cancelClick()
        running = true
        draw()
        dispatch()
    end
end

function StashSelection.terminate()
    stop()
    panel:destroy()
end
