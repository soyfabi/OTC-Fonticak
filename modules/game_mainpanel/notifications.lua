local bell
local alerts = {}

local requestSwingEvent
local function stopRequestSwing()
    if requestSwingEvent then
        removeEvent(requestSwingEvent)
        requestSwingEvent = nil
    end
    if bell and not bell:isDestroyed() then bell:setRotation(0) end
end

local function startRequestSwing()
    if requestSwingEvent then return end
    local started = g_clock.millis()
    local function swing()
        if not bell or bell:isDestroyed() or not bell:isExplicitlyVisible() then
            requestSwingEvent = nil
            return
        end
        -- Three quick swings with decreasing amplitude, then sleep until the next alert.
        local elapsed = g_clock.millis() - started
        if elapsed >= 600 then
            bell:setRotation(0)
            requestSwingEvent = scheduleEvent(function()
                requestSwingEvent = nil
                startRequestSwing()
            end, math.max(1, 5000 - elapsed))
            return
        end
        local angle = 18 * (1 - elapsed / 600) * math.sin(elapsed * math.pi / 100)
        bell:setRotation(angle)
        requestSwingEvent = scheduleEvent(swing, 16)
    end
    swing()
end

function refreshNotificationBell()
    -- Hiding the bell leaves pending alerts and their button highlights intact.
    local active = #alerts > 0 and g_game.isOnline() and modules.client_options.getOption('showNotificationBell') ~= false
    if active and not bell then
        bell = g_ui.createWidget('UIWidget', modules.game_interface.getMapPanel())
        bell:setId('notificationBell')
        bell:setSize('34 34')
        bell:setImageSource('/game_mainpanel/request-bell-outline')
        bell:setIcon('/game_mainpanel/request-bell')
        bell:setIconRect({ x = 1, y = 1, width = 32, height = 32 })
        bell:setFocusable(false)
        bell:addAnchor(AnchorTop, 'parent', AnchorTop)
        bell:addAnchor(AnchorRight, 'parent', AnchorRight)
        bell.onMousePress = function() return true end
        bell.onMouseRelease = function(widget, pos, button)
            if not widget:containsPoint(pos) or not alerts[1] then return true end
            if button == MouseRightButton then
                local menu = g_ui.createWidget('PopupMenu')
                menu:addOption(tr('Disable Notification Bell'), function()
                    modules.client_options.setOption('showNotificationBell', false)
                end)
                menu:display(pos)
            elseif button == MouseLeftButton then
                -- Some actions (e.g. claiming a reward) take more than one click.
                -- Keep them queued, but give the other alerts a turn.
                local nextAlert = table.remove(alerts, 1)
                table.insert(alerts, nextAlert)
                refreshNotificationBell()
                nextAlert.open()
            end
            return true
        end
    end
    if not bell or bell:isDestroyed() then return end
    bell:setVisible(active)
    if active then
        local lines = {tr('Click to open %s', alerts[1].label)}
        for i = 2, #alerts do
            lines[i] = i .. '. ' .. alerts[i].label
        end
        bell:updateTooltipText(table.concat(lines, '\n'))
        startRequestSwing()
    else
        stopRequestSwing()
    end
    modules.client_topmenu.updatePingWidgetPosition()
end

local function removeAlert(button, destroying)
    for i, entry in ipairs(alerts) do
        if entry.button == button then
            table.remove(alerts, i)
            if not destroying and not button:isDestroyed() then
                disconnect(button, { onDestroy = entry.onDestroy })
            end
            refreshNotificationBell()
            return
        end
    end
end

function setButtonAlert(button, active, priority, label, open)
    if not active or not g_game.isOnline() then
        removeAlert(button)
        return
    end
    local index = #alerts + 1
    for i, entry in ipairs(alerts) do
        if entry.button == button then
            if entry.label ~= label then
                entry.label = label
                refreshNotificationBell()
            end
            return
        end
        if priority < entry.priority and i < index then index = i end
    end
    local function onDestroy(widget) removeAlert(widget, true) end
    connect(button, { onDestroy = onDestroy })
    table.insert(alerts, index, { button = button, priority = priority, label = label, open = open, onDestroy = onDestroy })
    refreshNotificationBell()
end

function clearButtonAlerts()
    for _, entry in ipairs(alerts) do
        if not entry.button:isDestroyed() then
            disconnect(entry.button, { onDestroy = entry.onDestroy })
        end
    end
    alerts = {}
    stopRequestSwing()
    if bell and not bell:isDestroyed() then bell:destroy() end
    bell = nil
end
