-- private variables
local topMenu
local rightButtonsPanel
local leftButtonsPanel
local rightGameButtonsPanel
local topLeftTogglesPanel
local topLeftButtonsPanel
local topLeftOnlinePlayersLabel

local discordOnlineLabel
local topLeftYoutubeViewersLabel
local topLeftYoutubeStreamersLabel
local fpsLabel
local pingLabel
local topLeftYoutubeLink
local topLeftDiscordLink
local url_youtube = ""
local discordPresenceRequest
local discordPresenceEvent
local lastSyncValue = -1
local fpsEvent = nil
local fpsMin = -1;
local fpsMax = -1;
local pingPanel
local MainPingPanel
local mainFpsPanel
local fpsPanel2
local fpsImg
local PingWidget
local pingImg

local zoomInButton = nil
local zoomOutButton = nil
local zoomLevel = 2

local managerAccountsButton = nil

-- Playable tile rect inside the map panel (padding + letterbox).
-- Returns left, top, right, bottom offsets from the map widget edges.
local function getPlayableMapInsets(map)
    local padLeft = map:getPaddingLeft() or 0
    local padTop = map:getPaddingTop() or 0
    local padRight = map:getPaddingRight() or 0
    local padBottom = map:getPaddingBottom() or 0
    local cw = math.max(1, map:getWidth() - padLeft - padRight - 2)
    local ch = math.max(1, map:getHeight() - padTop - padBottom - 2)
    local clipX = padLeft + 1
    local clipY = padTop + 1

    local mapW, mapH = cw, ch
    if map.isKeepAspectRatioEnabled and map:isKeepAspectRatioEnabled() then
        local zoom = map.getZoom and map:getZoom() or 11
        local dim = map.getVisibleDimension and map:getVisibleDimension() or nil
        local aspect = 15 / 11
        if dim and dim.width and dim.height and dim.height > 0 then
            aspect = dim.width / dim.height
        end
        local srcW = aspect * zoom
        local srcH = zoom
        if srcW < 1 then srcW = 1 end
        if srcH < 1 then srcH = 1 end
        local scale = math.min(cw / srcW, ch / srcH)
        mapW = srcW * scale
        mapH = srcH * scale
    end

    local inset = 2
    local left = math.floor(clipX + (cw - mapW) / 2) + inset
    local top = math.floor(clipY + (ch - mapH) / 2) + inset
    local right = math.floor(map:getWidth() - (clipX + (cw - mapW) / 2 + mapW)) + inset
    local bottom = math.floor(map:getHeight() - (clipY + (ch - mapH) / 2 + mapH)) + inset
    return left, top, right, bottom
end

local function getPingCorner(override)
    if override ~= nil then
        return math.min(4, math.max(1, tonumber(override) or 1))
    end
    local corner = 1
    if modules.client_options and modules.client_options.getOption then
        corner = modules.client_options.getOption('showPingPosition') or 1
    end
    return math.min(4, math.max(1, tonumber(corner) or 1))
end

local function refreshPingWidgetPosition(cornerOverride)
    if not PingWidget or PingWidget:isDestroyed() then
        return
    end

    local map = modules.game_interface and modules.game_interface.getMapPanel and modules.game_interface.getMapPanel()
    if not map then
        return
    end

    if PingWidget:getParent() ~= map then
        PingWidget:setParent(map)
    end

    local left, top, right, bottom = getPlayableMapInsets(map)

    -- Extended view: keep HUD in the visible playable area (not under side panels)
    if modules.game_interface.currentViewMode == 2 then
        local leftPanel = modules.game_interface.getLeftPanel and modules.game_interface.getLeftPanel()
        if leftPanel and leftPanel:isVisible() and leftPanel:getWidth() > 0 then
            local leftEdge = leftPanel:getX() + leftPanel:getWidth() - map:getX()
            left = math.max(left, leftEdge + 2)
        end
        local leftExtra = modules.game_interface.getLeftExtraPanel and modules.game_interface.getLeftExtraPanel()
        if leftExtra and leftExtra:isOn() and leftExtra:isVisible() and leftExtra:getWidth() > 0 then
            local leftEdge = leftExtra:getX() + leftExtra:getWidth() - map:getX()
            left = math.max(left, leftEdge + 2)
        end
        local rightPanel = modules.game_interface.getRightPanel and modules.game_interface.getRightPanel()
        if rightPanel and rightPanel:isVisible() and rightPanel:getWidth() > 0 then
            local rightEdge = map:getX() + map:getWidth() - rightPanel:getX()
            right = math.max(right, rightEdge + 2)
        end
        local topBar = modules.game_interface.getGameTopStatsBar and modules.game_interface.getGameTopStatsBar()
        if topBar and topBar:isVisible() and topBar:getHeight() > 0 then
            local topEdge = topBar:getY() + topBar:getHeight() - map:getY()
            top = math.max(top, topEdge + 2)
        end
    end

    local corner = getPingCorner(cornerOverride)
    local requestIcon = map:getChildById('notificationBell')
    if requestIcon and requestIcon:isExplicitlyVisible() then
        requestIcon:setMarginTop(top)
        requestIcon:setMarginRight(right)
        if corner == 2 then right = right + requestIcon:getWidth() + 2 end
    end
    PingWidget:breakAnchors()
    PingWidget:setMarginLeft(0)
    PingWidget:setMarginTop(0)
    PingWidget:setMarginRight(0)
    PingWidget:setMarginBottom(0)

    if corner == 2 then -- Top Right
        PingWidget:addAnchor(AnchorTop, 'parent', AnchorTop)
        PingWidget:addAnchor(AnchorRight, 'parent', AnchorRight)
        PingWidget:setMarginTop(top)
        PingWidget:setMarginRight(right)
    elseif corner == 3 then -- Bottom Left
        PingWidget:addAnchor(AnchorBottom, 'parent', AnchorBottom)
        PingWidget:addAnchor(AnchorLeft, 'parent', AnchorLeft)
        PingWidget:setMarginBottom(bottom)
        PingWidget:setMarginLeft(left)
    elseif corner == 4 then -- Bottom Right
        PingWidget:addAnchor(AnchorBottom, 'parent', AnchorBottom)
        PingWidget:addAnchor(AnchorRight, 'parent', AnchorRight)
        PingWidget:setMarginBottom(bottom)
        PingWidget:setMarginRight(right)
    else -- Top Left
        PingWidget:addAnchor(AnchorTop, 'parent', AnchorTop)
        PingWidget:addAnchor(AnchorLeft, 'parent', AnchorLeft)
        PingWidget:setMarginTop(top)
        PingWidget:setMarginLeft(left)
    end

    PingWidget:raise()
end

local function hookPingGeometry(widget)
    if not widget or widget._pingFpsGeometryHook then
        return
    end
    widget._pingFpsGeometryHook = true
    -- Prefer connect(): onGeometryChange may already be a function or a table of
    -- handlers from other modules; replacing/calling it as a function breaks.
    connect(widget, {
        onGeometryChange = function()
            refreshPingWidgetPosition()
        end
    })
end

-- private functions
local function addButton(id, description, icon, callback, panel, toggle, front)
    local class
    if toggle then
        class = 'MainToggleButton'
    else
        class = 'Button'
    end

    local button = panel:getChildById(id)
    if not button then
        button = g_ui.createWidget(class)
        if front then
            panel:insertChild(1, button)
        else
            panel:addChild(button)
        end
    end
    button:setId(id)
    button:setTooltip(description)
    if toggle then
        button:setIcon(resolvepath(icon, 3))
    else
        button:setText(description)
    end
    button.onMouseRelease = function(widget, mousePos, mouseButton)
        if widget:containsPoint(mousePos) and mouseButton ~= MouseMidButton then
            callback()
            return true
        end
    end
    return button
end

local function updateZoomButtons()
    if zoomInButton then
        zoomInButton:setEnabled(zoomLevel < 6)
    end
    if zoomOutButton then
        zoomOutButton:setEnabled(zoomLevel > 1.5)
    end
end

local function setZoom(value)
    local oldValue = zoomLevel
    zoomLevel = math.max(1.5, math.min(6, value))
    modules.client_options.setOption('hudScale', zoomLevel)
    updateZoomButtons()
    return oldValue ~= zoomLevel
end

local function refreshDiscordPresence()
    if discordPresenceRequest or not g_http or not g_http.get then
        return
    end

    local url = 'https://discord.com/api/v10/invites/' .. Services.discordInvite .. '?with_counts=true'
    discordPresenceRequest = HTTP.getJSON(url, function(data, err)
        discordPresenceRequest = nil
        local count = not err and type(data) == 'table' and data.approximate_presence_count
        if type(count) == 'number' and count >= 0 and count % 1 == 0 then
            discordOnlineLabel:setText(tr('%d players', count))
            discordOnlineLabel:setTooltip(tr('Members online on Discord (approximate)'))
        else
            discordOnlineLabel:setText('-')
            discordOnlineLabel:setTooltip(tr('Discord online count unavailable'))
        end
    end, 8)
end

local function startDiscordPresence()
    if not Services.discordInvite or Services.discordInvite == '' or discordPresenceEvent then
        return
    end

    refreshDiscordPresence()
    discordPresenceEvent = cycleEvent(refreshDiscordPresence, 60 * 1000)
end

local function stopDiscordPresence()
    if discordPresenceEvent then
        discordPresenceEvent:cancel()
        discordPresenceEvent = nil
    end
    if discordPresenceRequest then
        HTTP.cancel(discordPresenceRequest)
        discordPresenceRequest = nil
    end
end

-- public functions
function init()
    connect(g_game, {
        onGameStart = online,
        onGameEnd = offline,
        onPingBack = updatePing
    })
    connect(g_app, {
        onFps = updateFps
    })

    topMenu = g_ui.displayUI('topmenu')

    topLeftButtonsPanel = topMenu:getChildById('topLeftButtonsPanel')
    topLeftTogglesPanel = topMenu:getChildById('topLeftTogglesPanel')
    rightButtonsPanel = topMenu:getChildById('rightButtonsPanel')
    leftButtonsPanel = topMenu:getChildById('leftButtonsPanel')
    rightGameButtonsPanel = topMenu:getChildById('rightGameButtonsPanel')
    pingLabel = topMenu:getChildById('pingLabel')
    fpsLabel = topMenu:getChildById('fpsLabel')

    -- Profiles can keep client_options loaded while the top menu is rebuilt.
    if modules.client_options and modules.client_options.setupTopMenuButtons then
        modules.client_options.setupTopMenuButtons()
    end

    topLeftOnlinePlayersLabel = topMenu:recursiveGetChildById('topLeftOnlinePlayersLabel')

    discordOnlineLabel = topMenu:recursiveGetChildById('discordOnlineLabel')
    topLeftYoutubeViewersLabel = topMenu:recursiveGetChildById('topLeftYoutubeViewersLabel')
    topLeftYoutubeStreamersLabel = topMenu:recursiveGetChildById('topLeftYoutubeStreamersLabel')

    topLeftYoutubeLink = topMenu:recursiveGetChildById('youtubeIcon')
    topLeftDiscordLink = topMenu:recursiveGetChildById('discordIcon')
    if Services.discordInvite and Services.discordInvite ~= '' then
        setLinkDiscord('https://discord.com/invite/' .. Services.discordInvite)
    end

    Keybind.new("UI", "Toggle Top Menu", "Ctrl+Shift+T", "")
    Keybind.bind("UI", "Toggle Top Menu", {
      {
        type = KEY_DOWN,
        callback = toggle,
      }
    })
    if Services.websites and not managerAccountsButton then
        managerAccountsButton = modules.client_topmenu.addTopRightRegularButton('hotkeysButton', tr('Manage Account'),
            nil, openManagerAccounts)
    end
    if g_platform.isMobile() then
        zoomInButton = modules.client_topmenu.addLeftToggleButton('zoomInButton', 'Zoom In',
            '/images/topbuttons/zoomin', function()
                setZoom(zoomLevel + 0.5)
            end)

        zoomOutButton = modules.client_topmenu.addLeftToggleButton('zoomOutButton', 'Zoom Out',
            '/images/topbuttons/zoomout', function()
                setZoom(zoomLevel - 0.5)
            end)
        updateZoomButtons()
    end
    if g_game.isOnline() then
        online()
    else
        startDiscordPresence()
    end
end

function terminate()
    stopDiscordPresence()
    disconnect(g_game, {
        onGameStart = online,
        onGameEnd = offline,
        onPingBack = updatePing
    })
    disconnect(g_app, {
        onFps = updateFps
    })

    topMenu:destroy()
    if PingWidget and not PingWidget:isDestroyed() then
        PingWidget:destroy()
        PingWidget = nil
    end
    if managerAccountsButton and not managerAccountsButton:isDestroyed() then
        managerAccountsButton:destroy()
        managerAccountsButton = nil
    end
    if g_platform.isMobile() then
        if zoomInButton and not zoomOutButton:isDestroyed() then
            zoomInButton:destroy()
            zoomInButton= nil
        end
        if zoomOutButton and not zoomOutButton:isDestroyed() then
            zoomOutButton:destroy()
            zoomOutButton= nil
        end
    end

    Keybind.delete("UI", "Toggle Top Menu")
end

function hide()
    topMenu:hide()
    modules.game_interface.getRootPanel():addAnchor(AnchorTop, 'parent', AnchorTop)
end

function show()
    topMenu:show()
    topMenu:raise()
    -- Don't steal keyboard focus from the character list after logout/re-login;
    -- otherwise Up/Down arrows won't move between characters until the user clicks.
    if not (modules.client_entergame and CharacterList and CharacterList.isVisible and CharacterList.isVisible()) then
        topMenu:focus()
    end
    if modules.game_interface.currentViewMode == 2 then
        modules.game_interface.getRootPanel():addAnchor(AnchorTop, 'topMenu', AnchorBottom)
    end
end

function online()
    stopDiscordPresence()
    showGameButtons()

    addEvent(function()
        if modules.game_interface.currentViewMode ~= 2 and g_game.isOnline() then
            hide()
        end
        local showPing = modules.client_options.getOption('showPing')
        local pingFeatureAvailable = g_game.getFeature(GameClientPing) or g_game.getFeature(GameExtendedClientPing)
        
        if not PingWidget then
            local mapPanel = modules.game_interface.getMapPanel()
            PingWidget = g_ui.loadUI("pingFps", mapPanel)
            MainPingPanel = g_ui.createWidget("testPingPanel", PingWidget:getChildByIndex(1))
            MainPingPanel:setId("ping")
            
            pingImg = MainPingPanel:getChildByIndex(1)
            pingPanel = MainPingPanel:getChildByIndex(2)
            
            mainFpsPanel = g_ui.createWidget("testPingPanel", PingWidget:getChildByIndex(2))
            mainFpsPanel:setId("fps")
            fpsImg = mainFpsPanel:getChildByIndex(1)
            fpsPanel2 = mainFpsPanel:getChildByIndex(2)
            if fpsImg then
                fpsImg:setImageSource('/images/ui/icon-yes')
                fpsImg:setWidth(12)
                fpsImg:setHeight(9)
                fpsImg:setMarginTop(4)
                fpsImg:setMarginLeft(1)
                fpsImg:setMarginRight(6)
            end

            hookPingGeometry(mapPanel)
            if not mapPanel._hudZoomHook then
                mapPanel._hudZoomHook = true
                connect(mapPanel, { onZoomChange = function() refreshPingWidgetPosition() end })
            end
            hookPingGeometry(modules.game_interface.getRightPanel())
            hookPingGeometry(modules.game_interface.getLeftPanel and modules.game_interface.getLeftPanel())
            hookPingGeometry(modules.game_interface.getLeftExtraPanel and modules.game_interface.getLeftExtraPanel())
            hookPingGeometry(modules.game_interface.getGameTopStatsBar and modules.game_interface.getGameTopStatsBar())
        end

        if showPing and pingFeatureAvailable then
            pingLabel:show()
            if pingPanel then
                pingPanel:show()
                pingImg:show()
            end
        else
            pingLabel:hide()
            if pingPanel then
                pingPanel:hide()
                pingImg:hide()
            end
        end

        pingImg:setVisible(showPing)
        pingPanel:setVisible(showPing)
        
        local showFps = modules.client_options.getOption('showFps')
        fpsPanel2:setVisible(showFps)
        if fpsImg then
            fpsImg:setVisible(showFps)
        end
        refreshPingWidgetPosition()
    end)
end

function offline()
    startDiscordPresence()
    hideGameButtons()
    pingLabel:hide()
    if pingPanel then
        pingPanel:hide()
        pingImg:hide()
    end
    if fpsImg then
        fpsImg:hide()
    end
    if fpsPanel2 then
        fpsPanel2:hide()
    end
    fpsMin = -1
end

function updateFps(fps)
    if fpsLabel:isVisible() then -- for the time being retained for the extended view
        local text = 'FPS ' .. fps
        if g_game.isOnline() then
            local vsync = modules.client_options.getOption('vsync')
            if fpsEvent == nil and lastSyncValue ~= vsync then
                fpsEvent = scheduleEvent(function()
                    fpsMin = -1
                    lastSyncValue = vsync
                    fpsEvent = nil
                end, 2000)
            end

            if fpsMin == -1 then
                fpsMin = fps
                fpsMax = fps
            end

            if fps > fpsMax then
                fpsMax = fps
            end

            if fps < fpsMin then
                fpsMin = fps
            end

            local midFps = math.floor((fpsMin + fpsMax) / 2)
            fpsLabel:setTooltip('Min: ' .. fpsMin .. '\nMid: ' .. midFps .. '\nMax: ' .. fpsMax)
        else
            fpsLabel:removeTooltip()
        end
        fpsLabel:setText(text)
    end

    local color
    if fps >= 80 then
        color = '#60d394'
    elseif fps >= 30 then
        color = '#f0a04b'
    else
        color = '#f05a5a'
    end
    if fpsPanel2 and fpsPanel2:isVisible() then
        if g_game.isOnline() then
            fpsPanel2:setColoredText(string.format('{%d, %s}{ fps, #ffffff}', fps, color))
        end
    end

end

function updatePing(ping)
    if pingLabel:isVisible() then -- for the time being retained for the extended view

        local text = 'Ping: '
        local color
        if ping < 0 then
            text = text .. '??'
            color = 'yellow'
        else
            text = text .. ping .. ' ms'
            if ping >= 500 then
                color = 'red'
            elseif ping >= 250 then
                color = 'yellow'
            else
                color = 'green'
            end
        end
        pingLabel:setColor(color)
        pingLabel:setText(text)
    end
    if pingPanel and pingPanel:isVisible() then

        local text
        local imagen
        if ping < 0 then
            text = 'High lag (??)'
            imagen = nil
        elseif ping >= 500 then
            text = string.format('High lag ({%d ms, #f05a5a})', ping)
            imagen = '/images/ui/high_ping'
        elseif ping >= 250 then
            text = string.format('Medium lag ({%d ms, #f0a04b})', ping)
            imagen = '/images/ui/medium_ping'
        else
            text = string.format('Low lag ({%d ms, #60d394})', ping)
            imagen = '/images/ui/low_ping'
        end

        pingImg:setImageSource(imagen)
        if ping >= 0 then
            pingPanel:setColoredText(text)
        else
            pingPanel:setText(text)
        end
    end
end

function setPingVisible(enable)
    pingLabel:setVisible(enable)
    if pingPanel then
        pingPanel:setVisible(enable)
        pingImg:setVisible(enable)
    end
    refreshPingWidgetPosition()
end

function updatePingWidgetPosition(cornerOverride)
    refreshPingWidgetPosition(cornerOverride)
end

function setFpsVisible(enable)
    fpsLabel:setVisible(enable)
    if fpsPanel2 then
        fpsPanel2:setVisible(enable)
    end
    if fpsImg then
        fpsImg:setVisible(enable)
    end
end

function setPlayersOnline(value)
    topLeftOnlinePlayersLabel:setText(value .. " " .. tr('players online'))
end
function setDiscordStreams(value)
    discordOnlineLabel:setText(value)
end

function setYoutubeStreams(value)
    topLeftYoutubeStreamersLabel:setText(value)
end
function setYoutubeViewers(value)
    topLeftYoutubeViewersLabel:setText(value)
end

function setLinkYoutube(value)

    url_youtube = value
    topLeftYoutubeLink.onClick = function()
        if url_youtube then
            g_platform.openUrl(url_youtube)
        end
    end

end

function setLinkDiscord(value)
    topLeftDiscordLink.onClick = function()
        if value and value ~= '' then
            g_platform.openUrl(value)
        end
    end
end

function addLeftButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, leftButtonsPanel, false, front)
end

function addLeftToggleButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, leftButtonsPanel, true, front)
end

function addRightButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, topLeftTogglesPanel, false, front)
end

function addRightToggleButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, rightButtonsPanel, true, front)
end

function addLeftGameButton(id, description, icon, callback, front, index)
    if not g_modules.getModule("game_mainpanel"):isLoaded() then
        -- Temp fix. game_mainpanel is not loaded if called from a client_XXX.
        scheduleEvent(function()
            return modules.game_mainpanel.addSpecialToggleButton(id, description, icon, callback, front, index)
        end, 100)
    else
        return modules.game_mainpanel.addSpecialToggleButton(id, description, icon, callback, front, index)

    end
end

function addLeftGameToggleButton(id, description, icon, callback, front, index)
    if not g_modules.getModule("game_mainpanel"):isLoaded() then
        -- Temp fix. game_mainpanel is not loaded if called from a client_XXX.
        scheduleEvent(function()
            return modules.game_mainpanel.addSpecialToggleButton(id, description, icon, callback, front, index)
        end, 100)
    else
        return modules.game_mainpanel.addSpecialToggleButton(id, description, icon, callback, front, index)

    end
end

function addRightGameButton(id, description, icon, callback, front, index)
    if not g_modules.getModule("game_mainpanel"):isLoaded() then
        -- Temp fix. game_mainpanel is not loaded if called from a client_XXX.
        scheduleEvent(function()
            return modules.game_mainpanel.addToggleButton(id, description, icon, callback, front, index)
        end, 100)
    else
        return modules.game_mainpanel.addToggleButton(id, description, icon, callback, front, index)

    end
end

function addRightGameToggleButton(id, description, icon, callback, front, index)
    if not g_modules.getModule("game_mainpanel"):isLoaded() then
        -- Temp fix. game_mainpanel is not loaded if called from a client_XXX.
        scheduleEvent(function()
            return modules.game_mainpanel.addToggleButton(id, description, icon, callback, front, index)
        end, 100)
    else
        return modules.game_mainpanel.addToggleButton(id, description, icon, callback, front, index)

    end

end

function addTopRightRegularButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, topLeftButtonsPanel, false, front)
end

function addTopRightToggleButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, topLeftTogglesPanel, true, front)
end

function showGameButtons()

    rightGameButtonsPanel:show()
end

function hideGameButtons()

    rightGameButtonsPanel:hide()
end

function getButton(id)
    return topMenu:recursiveGetChildById(id)
end

function getTopMenu()
    return topMenu
end

function getRightGameButtonsPanel()
    return topLeftTogglesPanel
end

function toggle()
    if not topMenu then
        return
    end

    if topMenu:isVisible() then
        hide()
    else
        show()
    end
end

function openManagerAccounts()
    if Services.websites then
        g_platform.openUrl(Services.websites)
    end

end

function extendedView(extendedView)
    if not topMenu then
        return
    end
    topMenu:breakAnchors()
    topMenu:setOn(extendedView)
    if extendedView then
        topMenu:show()
        topMenu:addAnchor(AnchorLeft, 'parent', AnchorLeft)
        topMenu:addAnchor(AnchorRight, 'parent', AnchorRight)
        modules.game_interface.getRootPanel():addAnchor(AnchorTop, 'topMenu', AnchorBottom)
        pingLabel:setVisible(false)
        fpsLabel:setVisible(false)
        topMenu.topLeftOnlinePlayers:hide()
        topMenu.topLeftDiscord:setWidth(0)
        topMenu.topLeftYoutube:setWidth(0)
        topMenu.topLeftDiscord:hide()
        topMenu.topLeftYoutube:hide()
    else
        if g_game.isOnline() then
            topMenu:hide()
        end
        topMenu:addAnchor(AnchorHorizontalCenter, 'parent', AnchorHorizontalCenter)
        modules.game_interface.getRootPanel():addAnchor(AnchorTop, 'parent', AnchorTop)
        topMenu:setWidth(1020)
        topMenu.topLeftDiscord:setWidth(120)
        topMenu.topLeftYoutube:setWidth(100)
        topMenu.topLeftOnlinePlayers:show()
        topMenu.topLeftDiscord:show()
        topMenu.topLeftYoutube:show()
    end
end
