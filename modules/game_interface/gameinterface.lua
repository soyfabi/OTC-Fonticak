gameRootPanel = nil
gameMapPanel = nil
gameMainRightPanel = nil
gameRightPanel = nil
gameRightExtraPanel = nil
gameLeftPanel = nil
gameLeftExtraPanel = nil
gameLeftTopPanel = nil
gameRightTopPanel = nil
gameSelectedPanel = nil
panelsList = {}
panelsRadioGroup = nil
gameTopPanel = nil
gameBottomStatsBarPanel = nil
gameBottomPanel = nil
showTopMenuButton = nil
logoutButton = nil
logOutMainButton = nil
mouseGrabberWidget = nil
selectedThing = nil
selectedType = nil
countWindow = nil
logoutWindow = nil
exitWindow = nil
bottomSplitter = nil
DEFAULT_BOTTOM_CHAT_MARGIN = 98
local mapScaleIndicator
local draggingMapSplitter = false
local indicatorHideEvent, resizeEvent, initialSizeEvent
local paneSizes
-- The icon identifies the pane which absorbs a change in available height.
local resizeModes = {
    map = { next = 'chat', image = 'resize_map', clip = '11 28 14 14', tooltip = 'Resize the map and keep the chat height fixed' },
    chat = { next = 'both', image = 'map_scale', clip = '45 63 14 14', tooltip = 'Resize the chat and keep the map height fixed' },
    both = { next = 'map', image = 'resize_both', clip = '10 23 14 14', tooltip = 'Resize the map and chat proportionally' }
}
local resizeMode = 'map'

local function rememberPaneSizes()
    if currentViewMode ~= 0 then return end
    local map = gameMapPanel:getHeight()
    local chat = gameBottomPanel:getHeight()
    if map > 0 and chat > 0 then
        paneSizes = { map = map, chat = chat }
    end
end

local function scheduleInitialPaneSizes(mode)
    if mode ~= 0 then
        removeEvent(initialSizeEvent)
        initialSizeEvent = nil
        return
    end
    if paneSizes or initialSizeEvent then return end

    -- Let the sidebar and action bar anchors settle before the first capture.
    initialSizeEvent = scheduleEvent(function()
        initialSizeEvent = nil
        if currentViewMode == 0 and not paneSizes and not draggingMapSplitter then
            rememberPaneSizes()
        end
    end, 150)
end

local function updateResizeIcon()
    local mode = resizeModes[resizeMode]
    local button = mapScaleIndicator.resizeIcon
    button.glyph:setImageSource('/images/ui/actionbar/' .. mode.image)
    button.glyph:setImageClip(torect(mode.clip))
    button:setTooltip(tr(mode.tooltip))
end

-- Coalesce anchor changes from the window, stats, cooldowns and action bars.
-- Keep the original sizes across clamping so expanding restores the selection.
function schedulePaneResize()
    if not paneSizes or draggingMapSplitter or currentViewMode ~= 0 or
        modules.client_options.getOption('dontStretchShrink') then
        return false
    end
    if not resizeEvent then
        resizeEvent = addEvent(function()
            resizeEvent = nil
            if not paneSizes or draggingMapSplitter or currentViewMode ~= 0 or
                modules.client_options.getOption('dontStretchShrink') then return end
            local chat = gameBottomPanel:getHeight()
            local available = gameMapPanel:getHeight() + chat
            local target = paneSizes.chat
            if resizeMode == 'chat' then
                target = available - paneSizes.map
            elseif resizeMode == 'both' then
                target = math.floor(available * paneSizes.chat / (paneSizes.map + paneSizes.chat) + 0.5)
            end
            local margin = bottomSplitter:getMarginBottom()
            local adjusted = bottomSplitterCanUpdateMargin(bottomSplitter, margin + target - chat)
            if adjusted ~= margin then
                bottomSplitter:setMarginBottom(adjusted)
            end
        end)
    end
    return true
end

local function updateMapScaleLabel()
    if not mapScaleIndicator or mapScaleIndicator:isDestroyed() or not mapScaleIndicator:isExplicitlyVisible() then
        return
    end

    -- UIMap::updateMapSize reserves a one-pixel border on each side.
    local rect = gameMapPanel:getPaddingRect()
    local tiles = gameMapPanel:getVisibleDimension()
    if tiles.width <= 0 or tiles.height <= 0 or rect.width <= 2 or rect.height <= 2 then
        return
    end
    -- The normal view fits the map inside the panel. MapView crops the
    -- framebuffer to fill the panel when the aspect ratio is unlocked.
    local tileWidth = (rect.width - 2) / tiles.width
    local tileHeight = (rect.height - 2) / tiles.height
    local tileSize = gameMapPanel:isKeepAspectRatioEnabled() and math.min(tileWidth, tileHeight)
        or math.max(tileWidth, tileHeight)
    -- The reference scale is 32 screen pixels per tile, even with HD sprites.
    local percent = math.floor(tileSize * g_window.getDisplayDensity() * 100 / 32 + 0.5)
    mapScaleIndicator.percent:setText(string.format('%d%%', percent))
end

local function positionMapScaleIndicator(mousePos)
    local left = mousePos.x - bottomSplitter:getX() - mapScaleIndicator:getWidth() / 2
    mapScaleIndicator:setMarginLeft(math.max(0, math.min(left, bottomSplitter:getWidth() - mapScaleIndicator:getWidth())))
end

local function keepIndicatorVisible()
    removeEvent(indicatorHideEvent)
    indicatorHideEvent = nil
    g_effects.cancelFade(mapScaleIndicator)
    mapScaleIndicator:setOpacity(1)
end

local function dismissIndicatorLater()
    removeEvent(indicatorHideEvent)
    indicatorHideEvent = scheduleEvent(function()
        indicatorHideEvent = nil
        local button = mapScaleIndicator.resizeIcon
        if not draggingMapSplitter and not button:isHovered() and not button:isPressed() then
            button:setPhantom(true)
            g_effects.fadeOut(mapScaleIndicator, 320, 0, function() mapScaleIndicator:hide() end)
        end
    end, 1500)
end

local function hookMapScaleIndicator()
    local saved = g_settings.getString('gameWindowResizingMode')
    resizeMode = resizeModes[saved] and saved or 'map'
    updateResizeIcon()
    local button = mapScaleIndicator.resizeIcon
    button.onHoverChange = function(_, hovered)
        if hovered then
            keepIndicatorVisible()
        elseif not draggingMapSplitter and mapScaleIndicator:isExplicitlyVisible() and not button:isPhantom() then
            dismissIndicatorLater()
        end
    end
    button.onClick = function()
        resizeMode = resizeModes[resizeMode].next
        rememberPaneSizes()
        updateResizeIcon()
        g_settings.set('gameWindowResizingMode', resizeMode)
        g_settings.save()
        keepIndicatorVisible()
        dismissIndicatorLater()
        return true
    end
    button.onMouseRelease = function()
        if not button:isHovered() then dismissIndicatorLater() end
    end
    connect(gameMapPanel, {
        onZoomChange = updateMapScaleLabel,
        onGeometryChange = function()
            updateMapScaleLabel()
            schedulePaneResize()
        end
    })
    connect(gameBottomPanel, { onGeometryChange = function() schedulePaneResize() end })
    bottomSplitter.onMousePress = function(widget, mousePos, mouseButton)
        if mouseButton == MouseLeftButton then
            draggingMapSplitter = true
            keepIndicatorVisible()
            button:setPhantom(false)
            positionMapScaleIndicator(mousePos)
            mapScaleIndicator:raise()
            mapScaleIndicator:show()
            updateMapScaleLabel()
        end
    end
    bottomSplitter.onMouseMove = function(widget, mousePos, mouseMoved)
        if draggingMapSplitter then
            positionMapScaleIndicator(mousePos)
        end
        return UISplitter.onMouseMove(widget, mousePos, mouseMoved)
    end
    bottomSplitter.onMouseRelease = function(widget, mousePos, mouseButton)
        if draggingMapSplitter and mouseButton == MouseLeftButton then
            -- UISplitter queues the last move. Apply it while automatic resizing
            -- is suspended so the parent layout updates before we read heights.
            if widget.event and not widget.event:isExecuted() then
                removeEvent(widget.event)
                widget.event = nil
                widget:setMarginBottom(widget.newMargin)
            end
            draggingMapSplitter = false
            positionMapScaleIndicator(mousePos)
            rememberPaneSizes()
            dismissIndicatorLater()
        end
        UISplitter.onMouseRelease(widget, mousePos, mouseButton)
    end
end

limitedZoom = false
currentViewMode = 0
leftIncreaseSidePanels = nil
leftDecreaseSidePanels = nil
rightIncreaseSidePanels = nil
rightDecreaseSidePanels = nil

gameBottomActionPanel = nil
gameLeftActionPanel = nil
gameRightActionPanel = nil
gameBottomLockPanel = nil
gameRightLockPanel = nil
gameLeftLockPanel = nil

hookedMenuOptions = {}
focusReason = {}
lastManualWalk = 0 -- updated by game_walk; used by game_bot panels
local lastStopAction = 0

local function getQuickLootVariant()
    if modules.client_options and modules.client_options.getOption('quickAllCorpses') then
        return 1
    end
    return 0
end
local mobileConfig = {
    mobileWidthJoystick = 0,
    mobileWidthShortcuts = 0,
    mobileHeightJoystick = 0,
    mobileHeightShortcuts = 0
}
local isExtendedViewActive = false

function onOptionsLoaded()
    updateSidePanelButtons()
end

local function applyMobileMargins()
    if g_platform.isMobile() then
        gameRightPanel:setMarginBottom(mobileConfig.mobileHeightShortcuts)
        gameLeftPanel:setMarginBottom(mobileConfig.mobileHeightJoystick)
    end
end

function init()
    g_ui.importStyle('styles/countwindow')
    g_ui.importStyle('styles/countStashWindow')

    connect(g_game, {
        onGameStart = onGameStart,
        onGameEnd = onGameEnd,
        onLoginAdvice = onLoginAdvice,
        onInspectionState = onInspectionState
    }, true)

    -- Call load AFTER game window has been created and
    -- resized to a stable state, otherwise the saved
    -- settings can get overridden by false onGeometryChange
    -- events
    if g_app.hasUpdater() then
        connect(g_app, {
            onUpdateFinished = load,
        })
    else
        connect(g_app, {
            onRun = load,
        })
    end

    connect(g_app, {
        onExit = save
    })

    gameRootPanel = g_ui.displayUI('gameinterface')
    gameRootPanel:hide()
    gameRootPanel:lower()
    gameRootPanel.onGeometryChange = updateStretchShrink

    mouseGrabberWidget = gameRootPanel:getChildById('mouseGrabber')
    mouseGrabberWidget.onMouseRelease = onMouseGrabberRelease

    bottomSplitter = gameRootPanel:getChildById('bottomSplitter')
    mapScaleIndicator = gameRootPanel:getChildById('mapScaleIndicator')
    gameMapPanel = gameRootPanel:getChildById('gameMapPanel')
    gameMainRightPanel = gameRootPanel:getChildById('gameMainRightPanel')
    gameRightPanel = gameRootPanel:getChildById('gameRightPanel')
    gameRightExtraPanel = gameRootPanel:getChildById('gameRightExtraPanel')
    gameLeftExtraPanel = gameRootPanel:getChildById('gameLeftExtraPanel')
    gameLeftPanel = gameRootPanel:getChildById('gameLeftPanel')
    gameLeftTopPanel = gameRootPanel:getChildById('gameLeftTopPanel')
    gameRightTopPanel = gameRootPanel:getChildById('gameRightTopPanel')
    gameBottomPanel = gameRootPanel:getChildById('gameBottomPanel')
    gameTopPanel = gameRootPanel:getChildById('gameTopPanel')
    gameBottomStatsBarPanel = gameRootPanel:getChildById('gameBottomStatsBarPanel')

    leftIncreaseSidePanels = gameRootPanel:getChildById('leftIncreaseSidePanels')
    leftDecreaseSidePanels = gameRootPanel:getChildById('leftDecreaseSidePanels')
    rightIncreaseSidePanels = gameRootPanel:getChildById('rightIncreaseSidePanels')
    rightDecreaseSidePanels = gameRootPanel:getChildById('rightDecreaseSidePanels')

    gameBottomActionPanel = gameRootPanel:getChildById('gameBottomActionPanel')
    gameRightActionPanel = gameRootPanel:getChildById('gameRightActionPanel')
    gameLeftActionPanel = gameRootPanel:getChildById('gameLeftActionPanel')
    gameBottomLockPanel = gameRootPanel:recursiveGetChildById('bottomLock')
    gameRightLockPanel = gameRootPanel:recursiveGetChildById('rightLock')
    gameLeftLockPanel = gameRootPanel:recursiveGetChildById('leftLock')

    initSidebarColumns()
    if modules.client_terminal and modules.client_terminal.syncTerminalShortcutButtons then
        modules.client_terminal.syncTerminalShortcutButtons()
    end
    updateSidePanelButtons()
    applyMobileMargins()

    panelsList = { {
        panel = gameRightPanel,
        checkbox = gameRootPanel:getChildById('gameSelectRightColumn')
    }, {
        panel = gameRightExtraPanel,
        checkbox = gameRootPanel:getChildById('gameSelectRightExtraColumn')
    }, {
        panel = gameLeftPanel,
        checkbox = gameRootPanel:getChildById('gameSelectLeftColumn')
    }, {
        panel = gameLeftExtraPanel,
        checkbox = gameRootPanel:getChildById('gameSelectLeftExtraColumn')
    } }

    panelsRadioGroup = UIRadioGroup.create()
    for k, v in pairs(panelsList) do
        panelsRadioGroup:addWidget(v.checkbox)
        connect(v.checkbox, {
            onCheckChange = onSelectPanel
        })
    end
    panelsRadioGroup:selectWidget(panelsList[1].checkbox)

    logoutButton = modules.client_topmenu.addTopRightToggleButton('logoutButton', tr('Exit'), '/images/topbuttons/logout',
        tryLogout, true)

    gameMapPanel.onClick = toggleInternalFocus
    gameRightPanel.onClick = toggleInternalFocus
    gameRightExtraPanel.onClick = toggleInternalFocus
    gameLeftExtraPanel.onClick = toggleInternalFocus
    gameLeftPanel.onClick = toggleInternalFocus
    gameBottomPanel.onClick = toggleInternalFocus

    showTopMenuButton = gameMapPanel:getChildById('showTopMenuButton')
    showTopMenuButton.onClick = function()
        modules.client_topmenu.toggle()
    end

    bindKeys()

    if g_game.isOnline() then
        show()
    end

    hookMapScaleIndicator()
    StatsBar.init()
end

local function inspectItemThing(item)
    if not item or item:getId() <= 0 then
        return false
    end

    local pos = item.getPosition and item:getPosition()
    if pos then
        g_game.inspectionNormalObject(pos)
        return true
    end

    local itemId = item:getId()
    local count = 1
    if item.getCountOrSubType then
        count = math.max(1, item:getCountOrSubType())
    elseif item.getCount then
        count = math.max(1, item:getCount())
    end
    g_game.inspectionObject(InspectObjectTypes.INSPECT_CYCLOPEDIA, itemId, count)
    return true
end

local function resolveItemUnderMouseWidget(widget)
    if not widget or widget:isDestroyed() then
        return nil
    end

    local current = widget
    for _ = 1, 12 do
        if not current or current:isDestroyed() then
            break
        end

        if current.getClassName and current:getClassName() == 'UIItem' and current.getItem then
            if not current.isVirtual or not current:isVirtual() then
                local item = current:getItem()
                if item and item:getId() > 0 then
                    return item
                end
            end
        end

        if current.getChildById then
            local itemSlot = current:getChildById('item')
            if itemSlot and not itemSlot:isDestroyed() and itemSlot.getItem then
                local item = itemSlot:getItem()
                if item and item:getId() > 0 then
                    return item
                end
            end
        end

        current = current:getParent()
    end

    return nil
end

local function inspectObjectUnderCursor()
    if not g_game.isOnline() or not modules.game_inspect then
        return
    end

    local mousePos = g_window.getMousePosition()

    local rootWidget = g_ui.getRootWidget()
    if rootWidget then
        local clickedWidget = rootWidget:recursiveGetChildByPos(mousePos, false)
        if not clickedWidget then
            clickedWidget = rootWidget:recursiveGetChildByPos(mousePos, true)
        end

        if clickedWidget then
            local item = resolveItemUnderMouseWidget(clickedWidget)
            if item and inspectItemThing(item) then
                return
            end

            if clickedWidget:getClassName() == 'UIGameMap' then
                local tile = clickedWidget:getTile(mousePos)
                if tile then
                    local positionOffset = clickedWidget:getPositionOffset(mousePos)
                    local lookThing = tile:getTopLookThingEx(positionOffset)
                    if lookThing and lookThing:isItem() and not lookThing:isNotMoveable() then
                        g_game.inspectionNormalObject(lookThing:getPosition())
                        return
                    end
                end
            end
        end
    end

    local map = gameMapPanel or getMapPanel()
    if not map or map:isDestroyed() then
        return
    end

    if map.containsPoint and not map:containsPoint(mousePos) then
        return
    end

    local tile = map:getTile(mousePos)
    if not tile then
        return
    end

    local positionOffset = map:getPositionOffset(mousePos)
    local lookThing = tile:getTopLookThingEx(positionOffset)
    if lookThing and lookThing:isItem() and not lookThing:isNotMoveable() then
        g_game.inspectionNormalObject(lookThing:getPosition())
    end
end

function bindKeys()
    if type(applyKeyboardDelay) == 'function' then
        applyKeyboardDelay()
    else
        gameRootPanel:setAutoRepeatDelay(50)
    end

    Keybind.new("UI", "Map zoom in", "Ctrl+=", "")
    Keybind.bind("UI", "Map zoom in", {
        {
            type = KEY_PRESS,
            callback = function()
                if gameMapPanel then
                    gameMapPanel:zoomIn()
                end
            end,
        }
    }, gameRootPanel)

    Keybind.new("UI", "Map zoom out", "Ctrl+-", "")
    Keybind.bind("UI", "Map zoom out", {
        {
            type = KEY_PRESS,
            callback = function()
                if gameMapPanel then
                    gameMapPanel:zoomOut()
                end
            end,
        }
    }, gameRootPanel)

    Keybind.new("Movement", "Stop All Actions", "Escape", "", true)
    Keybind.bind("Movement", "Stop All Actions", {
        {
            type = KEY_PRESS,
            callback = function()
                if lastStopAction + 50 > g_clock.millis() then return end
                lastStopAction = g_clock.millis()
                cancelMouseTarget()
                g_game.cancelAttackAndFollow()
            end,
        }
    }, gameRootPanel)

    Keybind.new("Misc", "Logout", "Ctrl+L", "Ctrl+Q")
    Keybind.bind("Misc", "Logout", {
        {
            type = KEY_PRESS,
            callback = function() tryLogout(false) end,
        }
    }, gameRootPanel)

    Keybind.new("UI", "Clear All Texts", "Ctrl+W", "")
    Keybind.bind("UI", "Clear All Texts", {
        {
            type = KEY_DOWN,
            callback = function()
                g_map.cleanTexts()
                modules.game_textmessage.clearMessages()
            end,
        }
    }, gameRootPanel)

    Keybind.new("Misc", "Clear oldest message from Game Window", "Alt+W", "")
    Keybind.bind("Misc", "Clear oldest message from Game Window", {
        {
            type = KEY_DOWN,
            callback = function()
                if modules.game_textmessage and modules.game_textmessage.clearOldestMessage then
                    modules.game_textmessage.clearOldestMessage()
                end
            end,
        }
    }, gameRootPanel)

    Keybind.new("UI", "Next map view mode", "Ctrl+.", "")
    Keybind.bind("UI", "Next map view mode", {
        {
            type = KEY_DOWN,
            callback = nextViewMode,
        }
    }, gameRootPanel)

    Keybind.new("UI", "Inspect object under cursor", "Ctrl+I", "")
    Keybind.bind("UI", "Inspect object under cursor", {
        {
            type = KEY_DOWN,
            callback = inspectObjectUnderCursor,
        }
    })
end

function terminate()
    StatsBar.terminate()

    hide()
    if g_app.hasUpdater() then
        disconnect(g_app, {
            onUpdateFinished = load,
        })
    else
        disconnect(g_app, {
            onRun = load,
        })
    end
    disconnect(g_app, {
        onExit = save,
    })

    hookedMenuOptions = {}

    disconnect(g_game, {
        onGameStart = onGameStart,
        onGameEnd = onGameEnd,
        onLoginAdvice = onLoginAdvice,
        onInspectionState = onInspectionState
    })

    for k, v in pairs(panelsList) do
        disconnect(v.checkbox, {
            onCheckChange = onSelectPanel
        })
    end

    terminateSidebarColumns()
    logoutButton:destroy()
    gameRootPanel:destroy()
    Keybind.delete("Movement", "Stop All Actions")
    Keybind.delete("Misc", "Logout")
    Keybind.delete("UI", "Clear All Texts")
    Keybind.delete("Misc", "Clear oldest message from Game Window")
    Keybind.delete("UI", "Map zoom in")
    Keybind.delete("UI", "Map zoom out")
    Keybind.delete("UI", "Next map view mode")
    Keybind.delete("UI", "Inspect object under cursor")
end

function onGameStart()
    show()
    restoreSidebarColumnCounts()
    updateSidePanelButtons()
    applyMobileMargins()
end

function onGameEnd()
    setMinimapDragging(false)
    hide()
end

function show()
    connect(g_app, {
        onClose = tryExit
    })
    gameRootPanel:show()
    modules.client_background.fadeIntoWorld()
    gameRootPanel:focus()
    gameMapPanel:followCreature(g_game.getLocalPlayer())

    updateStretchShrink()
    logoutButton:setTooltip(tr('Logout'))

    if g_platform.isMobile() then
        mobileConfig.mobileWidthJoystick = modules.game_joystick.getPanel():getWidth()
        mobileConfig.mobileWidthShortcuts = modules.game_shortcuts.getPanel():getWidth()
        mobileConfig.mobileHeightJoystick = modules.game_joystick.getPanel():getHeight()
        mobileConfig.mobileHeightShortcuts = modules.game_shortcuts.getPanel():getHeight()
    end

    setupViewMode(0)
    if g_platform.isMobile() or g_gameConfig.isExtendedViewUI() then
        setupViewMode(1)
        setupViewMode(2)
    end

    addEvent(function()
        if not limitedZoom or g_game.isGM() then
            gameMapPanel:setMaxZoomOut(513)
            gameMapPanel:setLimitVisibleRange(false)
        else
            gameMapPanel:setMaxZoomOut(11)
            gameMapPanel:setLimitVisibleRange(true)
        end
    end)
end

function hide()
    setupViewMode(0)
    draggingMapSplitter = false
    paneSizes = nil
    removeEvent(initialSizeEvent)
    removeEvent(resizeEvent)
    removeEvent(indicatorHideEvent)
    initialSizeEvent, resizeEvent, indicatorHideEvent = nil, nil, nil
    g_effects.cancelFade(mapScaleIndicator)
    mapScaleIndicator:hide()

    disconnect(g_app, {
        onClose = tryExit
    })
    logoutButton:setTooltip(tr('Exit'))

    if logoutWindow then
        logoutWindow:destroy()
        logoutWindow = nil
    end
    if exitWindow then
        exitWindow:destroy()
        exitWindow = nil
    end
    if countWindow then
        countWindow:destroy()
        countWindow = nil
    end
    gameRootPanel:hide()
    modules.client_background.show()
end

function save()
    saveSidebarColumnCounts()
end

function load()
    local settings = g_settings.getNode('game_interface')
    if settings then
        if settings.splitterMarginBottom then
            bottomSplitter:setMarginBottom(settings.splitterMarginBottom)
        end
    end
end

function onLoginAdvice(message)
    displayInfoBox(tr('For Your Information'), message)
end

function forceExit()
    g_game.cancelLogin()
    scheduleEvent(exit, 10)
    return true
end

function tryExit()
    if exitWindow then
        return true
    end

    local exitFunc = function()
        g_game.safeLogout()
        forceExit()
    end
    local logoutFunc = function()
        g_game.safeLogout()
        exitWindow:destroy()
        exitWindow = nil
    end
    local cancelFunc = function()
        exitWindow:destroy()
        exitWindow = nil
    end

    exitWindow = displayGeneralBox(tr('Exit'), tr(
            'If you shut down the program, your character might stay in the game.\nClick on \'Logout\' to ensure that you character leaves the game properly.\nClick on \'Exit\' if you want to exit the program without logging out your character.'),
        {
            {
                text = tr('Cancel'),
                callback = cancelFunc
            },
            {
                text = tr('Logout'),
                callback = logoutFunc
            },
            {
                text = tr('Force Exit'),
                callback = exitFunc
            },
            anchor = AnchorHorizontalCenter
        }, logoutFunc, cancelFunc)

    return true
end

function tryLogout(prompt)
    if type(prompt) ~= 'boolean' then
        prompt = true
    end
    if not g_game.isOnline() then
        exit()
        return
    end

    if logoutWindow then
        return
    end

    local msg, yesCallback
    if not g_game.isConnectionOk() then
        msg =
        'Your connection is failing, if you logout now your character will be still online, do you want to force logout?'

        yesCallback = function()
            g_game.forceLogout()
            if logoutWindow then
                logoutWindow:destroy()
                logoutWindow = nil
            end
        end
    else
        msg = 'Are you sure you want to logout?'

        yesCallback = function()
            g_game.safeLogout()
            if logoutWindow then
                logoutWindow:destroy()
                logoutWindow = nil
            end
        end
    end

    local noCallback = function()
        logoutWindow:destroy()
        logoutWindow = nil
    end

    if prompt then
        logoutWindow = displayGeneralBox(tr('Logout'), tr(msg), {
            {
                text = tr('No'),
                callback = noCallback
            },
            {
                text = tr('Yes'),
                callback = yesCallback
            },
            anchor = AnchorHorizontalCenter
        }, yesCallback, noCallback)
    else
        yesCallback()
    end
end

function updateStretchShrink()
    if modules.client_options.getOption('dontStretchShrink') and not alternativeView then
        gameMapPanel:setVisibleDimension({
            width = 15,
            height = 11
        })

        -- Set gameMapPanel size to height = 11 * 32 + 2
        bottomSplitter:setMarginBottom(bottomSplitter:getMarginBottom() + (gameMapPanel:getHeight() - 32 * 11) - 10)
    end
    -- Update action bar layout when window geometry changes
    if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
        addEvent(function()
            modules.game_actionbar.updateVisibleWidgetsExternal()
        end)
    end
end

function cancelMouseTarget()
    local wasActive = selectedThing ~= nil or (mouseGrabberWidget and g_ui.isMouseGrabbed())
    if not wasActive then
        return false
    end

    selectedThing = nil
    selectedType = nil

    if mouseGrabberWidget and g_ui.isMouseGrabbed() then
        mouseGrabberWidget:ungrabMouse()
    end

    if modules.client_options and modules.client_options.getOption('nativeCursor') then
        g_window.restoreMouseCursor()
    else
        g_mouse.popCursor('target')
    end

    return true
end

function onMouseGrabberRelease(self, mousePosition, mouseButton)
    if selectedThing == nil then
        return false
    end
    if mouseButton == MouseLeftButton then
        local clickedWidget = gameRootPanel:recursiveGetChildByPos(mousePosition, false)
        if clickedWidget then
            if selectedType == 'use' then
                onUseWith(clickedWidget, mousePosition)
            elseif selectedType == 'trade' then
                onTradeWith(clickedWidget, mousePosition)
            end
        end
    end

    selectedThing = nil
    -- Restore cursor
    if modules.client_options and modules.client_options.getOption('nativeCursor') then
        g_window.restoreMouseCursor()
    else
        g_mouse.popCursor('target')
    end
    self:ungrabMouse()
    return true
end

function onUseWith(clickedWidget, mousePosition)
    if clickedWidget:getClassName() == 'UIGameMap' then
        local tile = clickedWidget:getTile(mousePosition)
        if tile then
            if selectedThing:isFluidContainer() or selectedThing:isMultiUse() then
                g_game.useWith(selectedThing, tile:getTopMultiUseThing())
            else
                g_game.useWith(selectedThing, tile:getTopUseThing())
            end
        end
    elseif clickedWidget:getClassName() == 'UIItem' and not clickedWidget:isVirtual() then
        g_game.useWith(selectedThing, clickedWidget:getItem())
    elseif clickedWidget:getClassName() == 'UICreatureButton' then
        local creature = clickedWidget:getCreature()
        if creature then
            g_game.useWith(selectedThing, creature)
        end
    end
end

function onTradeWith(clickedWidget, mousePosition)
    if clickedWidget:getClassName() == 'UIGameMap' then
        local tile = clickedWidget:getTile(mousePosition)
        if tile then
            g_game.requestTrade(selectedThing, tile:getTopCreature())
        end
    elseif clickedWidget:getClassName() == 'UICreatureButton' then
        local creature = clickedWidget:getCreature()
        if creature then
            g_game.requestTrade(selectedThing, creature)
        end
    end
end

function startUseWith(thing)
    if not thing then
        return
    end
    if g_ui.isMouseGrabbed() then
        if selectedThing then
            selectedThing = thing
            selectedType = 'use'
        end
        return
    end
    selectedType = 'use'
    selectedThing = thing
    mouseGrabberWidget:grabMouse()
    -- Use native cursor when enabled, otherwise use custom cursor
    if modules.client_options and modules.client_options.getOption('nativeCursor') then
        g_window.setSystemCursor('cross')
    else
        g_mouse.pushCursor('target')
    end
end

function startTradeWith(thing)
    if not thing then
        return
    end
    if g_ui.isMouseGrabbed() then
        if selectedThing then
            selectedThing = thing
            selectedType = 'trade'
        end
        return
    end
    selectedType = 'trade'
    selectedThing = thing
    mouseGrabberWidget:grabMouse()
    -- Use native cursor when enabled, otherwise use custom cursor
    if modules.client_options and modules.client_options.getOption('nativeCursor') then
        g_window.setSystemCursor('cross')
    else
        g_mouse.pushCursor('target')
    end
end

function isMenuHookCategoryEmpty(category)
    if category then
        for _, opt in pairs(category) do
            if opt then
                return false
            end
        end
    end
    return true
end

function addMenuHook(category, name, callback, condition, shortcut)
    if not hookedMenuOptions[category] then
        hookedMenuOptions[category] = {}
    end
    hookedMenuOptions[category][name] = {
        callback = callback,
        condition = condition,
        shortcut = shortcut
    }
end

function removeMenuHook(category, name)
    if not name then
        hookedMenuOptions[category] = {}
    else
        hookedMenuOptions[category][name] = nil
    end
end

local function normalizeInspectionFlag(flag)
    flag = flag or 0

    if flag == 2 or flag == 3 then
        return InspectionFlags and InspectionFlags.AskAndRevoke or 1
    end

    if flag == 6 or flag == 7 then
        return InspectionFlags and InspectionFlags.InspectAndRevoke or 5
    end

    if flag >= 9 and flag <= 11 then
        return InspectionFlags and InspectionFlags.AskAndAllow or 8
    end

    if flag >= 13 then
        return flag % 13
    end

    return flag
end

local function canInspectPlayer(flag)
    return flag == 4 or flag == 5 or flag == 12
end

local function canRevokeInspectMe(flag)
    return flag == 1 or flag == 5 or flag == 12
end

local function canAllowInspectMe(flag)
    return flag == (InspectionFlags and InspectionFlags.AskAndAllow or 8)
end

local function isLocalAllowAllInspectEnabled()
    if not modules.client_options or not modules.client_options.getOption then
        return false
    end

    return modules.client_options.getOption('allowInspect') == true
end

local creatureInspectionFlags = {}

local function syncCreatureInspectionFlag(creatureId, flag)
    creatureInspectionFlags[creatureId] = flag

    local creature = g_map.getCreatureById(creatureId)

    if creature and creature.setInspectionFlag then
        creature:setInspectionFlag(flag)
    end
end

local function getCreatureInspectionFlag(creatureThing)
    local creatureId = creatureThing:getId()

    if creatureInspectionFlags[creatureId] ~= nil then
        return creatureInspectionFlags[creatureId]
    end

    if creatureThing.getInspectionFlag then
        return creatureThing:getInspectionFlag()
    end

    return 0
end

local function predictInspectionFlagAfterAction(currentFlag, actionType)
    currentFlag = normalizeInspectionFlag(currentFlag)

    local inviteFlag = InspectionParseFlags and InspectionParseFlags.Invite or 1
    local revokeFlag = InspectionParseFlags and InspectionParseFlags.Revoke or 5
    local askFlag = InspectionParseFlags and InspectionParseFlags.Ask or 2
    local allowFlag = InspectionParseFlags and InspectionParseFlags.Allow or 3

    if actionType == inviteFlag then
        if canInspectPlayer(currentFlag) then
            return InspectionFlags and InspectionFlags.InspectAndRevoke or 5
        end

        return InspectionFlags and InspectionFlags.AskAndRevoke or 1
    end

    if actionType == revokeFlag then
        if canInspectPlayer(currentFlag) then
            return InspectionFlags and InspectionFlags.InspectAndInvite or 4
        end

        return InspectionFlags and InspectionFlags.AskAndInvite or 0
    end

    if actionType == askFlag then
        return currentFlag
    end

    if actionType == allowFlag then
        if canInspectPlayer(currentFlag) then
            return InspectionFlags and InspectionFlags.InspectAndRevoke or 5
        end

        return InspectionFlags and InspectionFlags.AskAndRevoke or 1
    end

    return currentFlag
end

local function sendInspectionPlayerAction(actionType, creatureThing, creatureName)
    if not g_game.inspectPlayer then
        g_logger.warning('[game_interface] g_game.inspectPlayer unavailable - recompile the client.')
        return
    end

    local creatureId = creatureThing:getId()

    if not creatureId or creatureId == 0 then
        g_logger.warning('[game_interface] invalid creature id for inspect action on %s', creatureName or '?')
        return
    end

    local currentFlag = normalizeInspectionFlag(getCreatureInspectionFlag(creatureThing))

    g_game.inspectPlayer(actionType, creatureId)
    syncCreatureInspectionFlag(creatureId, predictInspectionFlagAfterAction(currentFlag, actionType))
end

function onInspectionState(creatureId, state)
    if not creatureId or creatureId == 0 then
        return
    end

    local creature = g_map.getCreatureById(creatureId)
    local previousFlag = creatureInspectionFlags[creatureId]

    if previousFlag == nil and creature and creature.getInspectionFlag then
        previousFlag = creature:getInspectionFlag()
    end

    syncCreatureInspectionFlag(creatureId, state)

    local creatureName = creature and creature:getName() or tr('a player')
    local normalized = normalizeInspectionFlag(state)
    local previousNormalized = normalizeInspectionFlag(previousFlag or 0)

    if previousNormalized == normalized then
        return
    end

    if canInspectPlayer(normalized) and not canInspectPlayer(previousNormalized) then
        if modules.game_textmessage and modules.game_textmessage.displayGameMessage then
            modules.game_textmessage.displayGameMessage(tr('%s has granted you permission to inspect their character.', creatureName))
        end
    elseif canAllowInspectMe(normalized) and not canAllowInspectMe(previousNormalized) and modules.game_textmessage and modules.game_textmessage.displayGameMessage then
        modules.game_textmessage.displayGameMessage(tr('%s asked for permission to inspect your character.', creatureName))
    end
end

local function addOtherPlayerInspectOptions(menu, creatureThing, creatureName)
    if modules.game_social and modules.game_social.inspect then
        menu:addOption(tr('Inspect %s', creatureName), function()
            modules.game_social.inspect(creatureName)
        end)
        return
    end
    local creatureId = creatureThing:getId()
    local flag = normalizeInspectionFlag(getCreatureInspectionFlag(creatureThing))
    local askFlag = InspectionParseFlags and InspectionParseFlags.Ask or 2
    local inspectFlag = InspectionParseFlags and InspectionParseFlags.Inspect or 4
    local inviteFlag = InspectionParseFlags and InspectionParseFlags.Invite or 1
    local revokeFlag = InspectionParseFlags and InspectionParseFlags.Revoke or 5
    local allowFlag = InspectionParseFlags and InspectionParseFlags.Allow or 3

    if canInspectPlayer(flag) then
        menu:addOption(tr('Inspect %s', creatureName), function()
            if modules.game_inspect and modules.game_inspect.beginCharacterInspectRequest then
                modules.game_inspect.beginCharacterInspectRequest(creatureId)
            end

            sendInspectionPlayerAction(inspectFlag, creatureThing, creatureName)
        end)
    else
        menu:addOption(tr('Ask to inspect %s', creatureName), function()
            sendInspectionPlayerAction(askFlag, creatureThing, creatureName)
        end)
    end

    if isLocalAllowAllInspectEnabled() then
        return
    end

    if canAllowInspectMe(flag) then
        menu:addOption(tr('Allow %s to inspect me', creatureName), function()
            sendInspectionPlayerAction(allowFlag, creatureThing, creatureName)
        end)
    elseif canRevokeInspectMe(flag) then
        menu:addOption(tr("Revoke %s's allowance to inspect me", creatureName), function()
            sendInspectionPlayerAction(revokeFlag, creatureThing, creatureName)
        end)
    else
        menu:addOption(tr('Invite %s to inspect me', creatureName), function()
            sendInspectionPlayerAction(inviteFlag, creatureThing, creatureName)
        end)
    end
end

local function addOtherPlayerVipOption(menu, localPlayer, creatureName)
    if not localPlayer:hasVip(creatureName) then
        menu:addOption(tr('Add %s to VIP list', creatureName), function()
            g_game.addVip(creatureName)
        end)
    end
end

local function addExuraSioOption(menu, localPlayer, creatureName)
    if not localPlayer or not creatureName or creatureName == '' then
        return
    end

    if not localPlayer.isDruid or not localPlayer:isDruid() then
        return
    end

    menu:addOption(tr('Exura Sio'), function()
        g_game.talk(string.format('exura sio "%s"', creatureName))
    end)
end

local function addOtherPlayerPartyOption(menu, localPlayer, creatureThing, creatureName)
    local localPlayerShield = localPlayer:getShield()
    local creatureShield = creatureThing:getShield()

    if localPlayerShield == ShieldNone or localPlayerShield == ShieldWhiteBlue then
        if creatureShield == ShieldWhiteYellow then
            menu:addOption(tr("Join %s's Party", creatureName), function()
                g_game.partyJoin(creatureThing:getId())
            end)
        else
            menu:addOption(tr('Invite %s to Party', creatureName), function()
                g_game.partyInvite(creatureThing:getId())
            end)
        end
    elseif localPlayerShield == ShieldWhiteYellow then
        if creatureShield == ShieldWhiteBlue then
            menu:addOption(tr("Revoke %s's Invitation", creatureName), function()
                g_game.partyRevokeInvitation(creatureThing:getId())
            end)
        end
    elseif localPlayerShield == ShieldYellow or localPlayerShield == ShieldYellowSharedExp or
        localPlayerShield == ShieldYellowNoSharedExpBlink or localPlayerShield == ShieldYellowNoSharedExp then
        if creatureShield == ShieldWhiteBlue then
            menu:addOption(tr("Revoke %s's Invitation", creatureName), function()
                g_game.partyRevokeInvitation(creatureThing:getId())
            end)
        elseif creatureShield == ShieldBlue or creatureShield == ShieldBlueSharedExp or creatureShield ==
            ShieldBlueNoSharedExpBlink or creatureShield == ShieldBlueNoSharedExp then
            menu:addOption(tr('Pass Leadership to %s', creatureName), function()
                g_game.partyPassLeadership(creatureThing:getId())
            end)
        else
            menu:addOption(tr('Invite %s to Party', creatureName), function()
                g_game.partyInvite(creatureThing:getId())
            end)
        end
    end

    addExuraSioOption(menu, localPlayer, creatureName)
    addOtherPlayerInspectOptions(menu, creatureThing, creatureName)
end

function createBattleListCreatureMenu(menuPosition, creature)
    if not g_game.isOnline() or not creature or creature:isLocalPlayer() then
        return
    end

    local localPlayer = g_game.getLocalPlayer()

    if not localPlayer then
        return
    end

    local menu = g_ui.createWidget('PopupMenu')

    menu:setGameMenu(true)

    local shortcut = g_platform.isMobile() and nil or '(Alt)'
    local localPosition = localPlayer:getPosition()
    local creatureName = creature:getName()
    local creaturePos = creature:getPosition()
    local sameFloor = creaturePos and localPosition and creaturePos.z == localPosition.z

    if sameFloor then
        if creature:isNpc() then
            menu:addOption(tr('Talk'), function()
                g_game.attack(creature)
            end)
        elseif g_game.getAttackingCreature() ~= creature then
            menu:addOption(tr('Attack'), function()
                g_game.attack(creature)
            end, shortcut)
        else
            menu:addOption(tr('Stop Attack'), function()
                g_game.cancelAttack()
            end, shortcut)
        end

        if g_game.getFollowingCreature() ~= creature then
            menu:addOption(tr('Follow'), function()
                g_game.follow(creature)
            end)
        else
            menu:addOption(tr('Stop Follow'), function()
                g_game.cancelFollow()
            end)
        end
    end

    menu:addOption(tr('Look'), function()
        g_game.look(creature, true)
    end, g_platform.isMobile() and nil or '(Shift)')

    if creature:isPlayer() then
        menu:addSeparator()
        menu:addOption(tr('Message to %s', creatureName), function()
            g_game.openPrivateChannel(creatureName)
        end)
        addOtherPlayerVipOption(menu, localPlayer, creatureName)

        if modules.game_console.isIgnored(creatureName) then
            menu:addOption(tr('Unignore %s', creatureName), function()
                modules.game_console.removeIgnoredPlayer(creatureName)
            end)
        else
            menu:addOption(tr('Ignore %s', creatureName), function()
                modules.game_console.addIgnoredPlayer(creatureName)
            end)
        end

        addOtherPlayerPartyOption(menu, localPlayer, creature, creatureName)
        menu:addSeparator()
        menu:addOption(tr('Report Name'), function()
            modules.game_ruleviolation.openNameReport(creatureName)
        end)
        menu:addOption(tr('Report Bot/Macro'), function()
            modules.game_ruleviolation.openBotMacroReport(creatureName)
        end)
    end

    menu:addSeparator()
    menu:addOption(tr('Copy Name'), function()
        g_window.setClipboardText(creatureName)
    end)
    menu:display(menuPosition)
end

local DEPOT_CONTAINER_IDS = { 3497, 3498, 3499, 3500, 3502, 12902 }

local function isThingOnMap(thing)
    local pos = thing:getPosition()
    if not pos then
        return false
    end
    return pos.x ~= 65535 and pos.x ~= 0xffff
end

local function isDepotContainer(thing)
    return thing and table.find(DEPOT_CONTAINER_IDS, thing:getId()) ~= nil
end

local function isCorpseThing(thing)
    if not thing then
        return false
    end
    -- Item 5967 is missing the lying-corpse flag in this client's item data.
    if thing:isLyingCorpse() or thing:getId() == 5967 then
        return true
    end
    -- Some 8.60 DATs omit DatLyingCorpse; corpses are non-pickupable containers on the map.
    if thing:isContainer() and not thing:isPickupable() and isThingOnMap(thing) and not isDepotContainer(thing) then
        return true
    end
    return false
end

local function isContainerOrCorpse(thing)
    return thing and (isCorpseThing(thing) or thing:isContainer() or thing:isLyingCorpse())
end

local function openContainer(useThing)
    if isCorpseThing(useThing) then
        g_game.open(useThing)
        return
    end

    local parentContainer = useThing:getParentContainer()
    if parentContainer then
        g_game.open(useThing, parentContainer)
    else
        g_game.open(useThing)
    end
end

function createThingMenu(menuPosition, lookThing, useThing, creatureThing)
    if not g_game.isOnline() then
        return
    end

    local menu = g_ui.createWidget('PopupMenu')
    menu:setGameMenu(true)

    local classic = modules.client_options.getOption('classicControl')
    local smartLeftClick = modules.client_options.getOption('smartLeftClick')
    local mobile = g_platform.isMobile()
    local shortcut = nil

    if not mobile then
        shortcut = '(Shift)'
    else
        shortcut = nil
    end
    if lookThing then
        menu:addOption(tr('Look'), function()
            g_game.look(lookThing)
        end, shortcut)
        local clientVersion = g_game.getClientVersion()
        local canInspectItem = lookThing:isItem() and not lookThing:isNotMoveable()
        if modules.game_inspect and canInspectItem then
            menu:addOption(tr('Inspect'), function()
                g_game.inspectionNormalObject(lookThing:getPosition())
            end, Keybind.formatActionShortcut('UI', 'Inspect object under cursor'))
        end
        if lookThing:isItem() and lookThing:isPickupable() and not lookThing:isNotMoveable()
            and modules.game_cyclopedia
            and modules.game_cyclopedia.Cyclopedia
            and modules.game_cyclopedia.Cyclopedia.canShowInItemsTab
            and modules.game_cyclopedia.Cyclopedia.canShowInItemsTab(lookThing) then
            menu:addOption(tr('Open Cyclopedia'), function()
                modules.game_cyclopedia.Cyclopedia.openItem(lookThing:getId())
            end)
        end
        local proficiency = modules.game_proficiency
        local canOpenProficiency = proficiency and proficiency.canOpenForItem and
            proficiency.canOpenForItem(lookThing) or false
        if canOpenProficiency then
            menu:addOption(tr("Open Weapon Proficiency"), function()
                modules.game_proficiency.requestOpenWindow(lookThing)
            end)
        end
    end

    if not mobile then
        shortcut = '(Ctrl)'
    else
        shortcut = nil
    end
    if useThing then
        if isCorpseThing(useThing) then
            menu:addOption(tr('Open'), function()
                openContainer(useThing)
            end, shortcut)
        elseif useThing:isContainer() then
            menu:addOption(tr('Open'), function()
                openContainer(useThing)
            end, shortcut)
            menu:addOption(tr('Open in new window'), function()
                g_game.open(useThing)
            end)
        else
            if useThing:isMultiUse() then
                menu:addOption(tr('Use with ...'), function()
                    startUseWith(useThing)
                end, shortcut)
            else
                menu:addOption(tr('Use'), function()
                    g_game.use(useThing)
                end, shortcut)
            end
        end

        if useThing:isRotateable() then
            menu:addOption(tr('Rotate'), function()
                g_game.rotate(useThing)
            end)
        end

        local onWrapItem = function()
            g_game.wrap(useThing)
        end
        if useThing:isWrapable() then
            menu:addOption(tr('Wrap'), onWrapItem)
        end
        if useThing:isUnwrapable() then
            menu:addOption(tr('Unwrap'), onWrapItem)
        end

        if g_game.getFeature(GameBrowseField) and useThing and useThing:getPosition() and useThing:getPosition().x ~= 0xffff then
            menu:addOption(tr('Browse Field'), function()
                g_game.browseField(useThing:getPosition())
            end)
        end
        if isCorpseThing(useThing) and g_game.isQuickLootEnabled() and modules.game_quickloot and isThingOnMap(useThing) then
            local lootCorpseShortcut = Keybind.formatActionShortcut('Loot', 'Quick Loot at Cursor')
                or Keybind.formatActionShortcut('Loot', 'Quick Loot Container')
            menu.addOption(menu, tr("Loot corpse"), function()
                g_game.sendQuickLoot(getQuickLootVariant(), useThing)
            end, lootCorpseShortcut)
        end
    end

    if lookThing and not lookThing:isCreature() and not lookThing:isNotMoveable() and lookThing:isPickupable() then
        menu:addSeparator()
        menu:addOption(tr('Trade with ...'), function()
            startTradeWith(lookThing)
        end)
    end

    if lookThing then
        local parentContainer = lookThing:getParentContainer()
        if parentContainer and parentContainer:hasParent() then
            menu:addOption(tr('Move up'), function()
                g_game.moveToParentContainer(lookThing, lookThing:getCount())
            end)
        end
    end

    if creatureThing then
        local localPlayer = g_game.getLocalPlayer()
        menu:addSeparator()

        if creatureThing:isLocalPlayer() then
            if modules.game_social and modules.game_social.inspect then
                menu:addOption(tr('Inspect'), function()
                    modules.game_social.inspect(localPlayer:getName())
                end)
            end
            menu:addOption(tr("Customise Character"), function()
                g_game.requestOutfit()
            end)

            if g_game.getFeature(GamePrey) then
                menu:addOption(tr('Open Prey Dialog'), function()
                    modules.game_prey.show()
                end, Keybind.formatActionShortcut('Dialogs', 'Open Prey Dialog'))
            end

            if g_game.getFeature(GamePlayerMounts) then
                if not localPlayer:isMounted() then
                    menu:addOption(tr('Mount'), function()
                        localPlayer:mount()
                    end, not mobile and '(Ctrl+R)' or nil)
                else
                    menu:addOption(tr('Dismount'), function()
                        localPlayer:dismount()
                    end, not mobile and '(Ctrl+R)' or nil)
                end
            end

            if creatureThing:isPartyMember() then
                if creatureThing:isPartyLeader() then
                    if creatureThing:isPartySharedExperienceActive() then
                        menu:addOption(tr('Disable Shared Experience'), function()
                            g_game.partyShareExperience(false)
                        end)
                    else
                        menu:addOption(tr('Enable Shared Experience'), function()
                            g_game.partyShareExperience(true)
                        end)
                    end
                end
                menu:addOption(tr('Leave Party'), function()
                    g_game.partyLeave()
                end)
            end
        else
            local localPosition = localPlayer:getPosition()
            if not mobile then
                shortcut = '(Alt)'
            else
                shortcut = nil
            end
            if creatureThing:getPosition().z == localPosition.z then
                if creatureThing:isNpc() and g_game.getClientVersion() < 1511 then
                    menu:addOption(tr('Talk'), function()
                        g_game.talk("hi")
                    end)
                end

                if g_game.getAttackingCreature() ~= creatureThing then
                    menu:addOption(tr('Attack'), function()
                        g_game.attack(creatureThing)
                    end, shortcut)
                else
                    menu:addOption(tr('Stop Attack'), function()
                        g_game.cancelAttack()
                    end, shortcut)
                end

                if g_game.getFollowingCreature() ~= creatureThing then
                    menu:addOption(tr('Follow'), function()
                        g_game.follow(creatureThing)
                    end)
                else
                    menu:addOption(tr('Stop Follow'), function()
                        g_game.cancelFollow()
                    end)
                end
            end

            if creatureThing:isPlayer() then
                menu:addSeparator()
                local creatureName = creatureThing:getName()
                menu:addOption(tr('Message to %s', creatureName), function()
                    g_game.openPrivateChannel(creatureName)
                end)
                addOtherPlayerVipOption(menu, localPlayer, creatureName)

                if modules.game_console.isIgnored(creatureName) then
                    menu:addOption(tr('Unignore %s', creatureName), function()
                        modules.game_console.removeIgnoredPlayer(creatureName)
                    end)
                else
                    menu:addOption(tr('Ignore %s', creatureName), function()
                        modules.game_console.addIgnoredPlayer(creatureName)
                    end)
                end

                addOtherPlayerPartyOption(menu, localPlayer, creatureThing, creatureName)
                menu:addSeparator()
                menu:addOption(tr('Report Name'), function()
                    modules.game_ruleviolation.openNameReport(creatureName)
                end)
                menu:addOption(tr('Report Bot/Macro'), function()
                    modules.game_ruleviolation.openBotMacroReport(creatureName)
                end)
                menu:addSeparator()
                menu:addOption(tr('Copy Name'), function()
                    g_window.setClipboardText(creatureName)
                end)
            else
                menu:addSeparator()
                local cyclopedia = modules.game_cyclopedia
                local cyc = cyclopedia and cyclopedia.Cyclopedia
                local isUnlocked = cyclopedia and cyclopedia.isBestiaryCreatureUnlocked
                    and cyclopedia.isBestiaryCreatureUnlocked(creatureThing)
                if not isUnlocked and cyclopedia and cyclopedia.ensureBestiaryCreatureLookup then
                    cyclopedia.ensureBestiaryCreatureLookup(creatureThing)
                    isUnlocked = cyclopedia.isBestiaryCreatureUnlocked(creatureThing)
                end
                if isUnlocked then
                    menu:addOption(tr('Open Bestiary'), function()
                        if cyclopedia.openBestiaryCreature then
                            cyclopedia.openBestiaryCreature(creatureThing)
                        elseif cyc and cyc.openBestiaryCreature then
                            cyc.openBestiaryCreature(creatureThing)
                        end
                    end)
                end
                menu:addOption(tr('Copy Name'), function()
                    g_window.setClipboardText(creatureThing:getName())
                end)
            end
        end

        if modules.game_ruleviolation.hasWindowAccess() and creatureThing:isPlayer() then
            menu:addSeparator()
            menu:addOption(tr('Rule Violation'), function()
                modules.game_ruleviolation.show(creatureThing:getName())
            end)
        end
    end

    -- hooked menu options
    for _, category in pairs(hookedMenuOptions) do
        if not isMenuHookCategoryEmpty(category) then
            menu:addSeparator()
            for name, opt in pairs(category) do
                if opt and opt.condition(menuPosition, lookThing, useThing, creatureThing) then
                    menu:addOption(name, function()
                        opt.callback(menuPosition, lookThing, useThing, creatureThing)
                    end, opt.shortcut)
                end
            end
        end
    end

    if modules.game_bot and useThing and useThing:isItem() then
        menu:addSeparator()
        local useThingId = useThing:getId()
        menu:addOption("ID: " .. useThingId, function() g_window.setClipboardText(useThingId) end)
    end

    local stash = modules.game_stash
    if stash and stash.addStowOption then
        stash.addStowOption(menu, lookThing)
    end

    if g_game.isQuickLootEnabled() and modules.game_quickloot and lookThing and not lookThing:isCreature() and lookThing:isPickupable() then
        local quickLoot = modules.game_quickloot.QuickLoot
        menu.addSeparator(menu)

        if lookThing:isContainer() then
            menu.addOption(menu, tr("Manage Loot Containers"), function()
                quickLoot.toggle()
            end, Keybind.formatActionShortcut('Loot', 'Open Manage Loot Containers'))
        end

        local lootExists = quickLoot.lootExists(lookThing:getId())
        local optionText = lootExists and "Remove from" or "Add to"

        local lootListShortcut = modules.game_quickloot and modules.game_quickloot.QuickLoot.getToggleLootListHotkeyLabel()
        menu:addOption(tr(optionText .. " loot list"), function()
            if lootExists then
                quickLoot.removeLootList(lookThing:getId())
                quickLoot.showLootListPulseVisual(lookThing, false)
            else
                quickLoot.addLootList(lookThing:getId())
                quickLoot.showLootListPulseVisual(lookThing, true)
            end
        end, lootListShortcut)
    end

    if g_game.getClientVersion() >= 1410 then
        if lookThing and not lookThing:isCreature() and not lookThing:isNotMoveable() and lookThing:isPickupable() then
            local player = g_game.getLocalPlayer()
            if player and player:isSupplyStashAvailable() then
                local itemTier = lookThing:getTier() or 0
                if itemTier <= 0 then
                    menu:addSeparator()
                    menu:addOption(tr("Stow"), function()
                        stashItem(lookThing)
                    end)
                    menu:addOption(tr("Stow all items of this type"), function()
                        g_game.stashStowItem(lookThing:getPosition(), lookThing:getId(), 0,
                            lookThing:getStackPos(), 2)
                    end)

                    local isContainer = lookThing:isContainer()
                    if isContainer then
                        menu:addOption(tr('Stow container\'s content'), function()
                            local function doStow()
                                g_game.stashStowItem(lookThing:getPosition(), lookThing:getId(), 0,
                                    lookThing:getStackPos(), 1)
                            end

                            if modules.client_options.getOption('stowContainer') then
                                local confirmWindow
                                confirmWindow = displayGeneralBox(tr('Confirmation of Stowing Container\'s Content'),
                                    tr('Do you really want to stow this container\'s content?'), {
                                        {
                                            text = tr('Yes'),
                                            callback = function()
                                                confirmWindow:destroy()
                                                doStow()
                                            end
                                        },
                                        {
                                            text = tr('No'),
                                            callback = function()
                                                confirmWindow:destroy()
                                            end
                                        }
                                    })
                            else
                                doStow()
                            end
                        end)
                    end
                end
            end
        end
    end

    menu:display(menuPosition)
end

local function autoWalkFromMouse(player, position)
    modules.game_walk.stopChasingWhenMoving()
    player:autoWalk(position)
end

function processMouseAction(menuPosition, mouseButton, autoWalkPos, lookThing, useThing, creatureThing, attackCreature)
    local keyboardModifiers = g_keyboard.getModifiers()

    local smartLeftClick = modules.client_options.getOption('smartLeftClick')
    local classicControls = modules.client_options.getOption('classicControl')

    local function markLookCombo()
        local map = gameMapPanel or getMapPanel()
        if map then
            map.blockNextLeftWalk = true
            map.lookComboHandled = true
        end
    end

    local function consumeLookComboLeftRelease()
        local map = gameMapPanel or getMapPanel()
        if not map or not map.blockNextLeftWalk then
            return false
        end
        local alreadyLooked = map.lookComboHandled
        map.blockNextLeftWalk = false
        map.lookComboHandled = false
        return true, alreadyLooked
    end

    -- Left+Right look must win over loot/use/walk. Classic loot modes used to handle
    -- right-click before this check, so the other button's release often auto-walked.
    local bothButtonsLook = keyboardModifiers == KeyboardNoModifier and lookThing and
        ((g_mouse.isPressed(MouseLeftButton) and mouseButton == MouseRightButton) or
         (g_mouse.isPressed(MouseRightButton) and mouseButton == MouseLeftButton))
    if bothButtonsLook then
        markLookCombo()
        g_game.look(lookThing)
        return true
    end

    if mouseButton == MouseRightButton and keyboardModifiers == KeyboardNoModifier
        and modules.game_stash and modules.game_stash.canStow and modules.game_stash.canStow(lookThing) then
        createThingMenu(menuPosition, lookThing, useThing, creatureThing)
        return true
    end

    if mouseButton == MouseRightButton and keyboardModifiers == KeyboardCtrlModifier then
        if lookThing or useThing or creatureThing then
            createThingMenu(menuPosition, lookThing, useThing, creatureThing)
            return true
        end
    end

    if modules.game_quickloot and modules.game_quickloot.QuickLoot.isToggleLootListHotkey(mouseButton, keyboardModifiers) then
        modules.game_quickloot.QuickLoot.toggleLootListAt(lookThing, useThing)
        return true
    end

    -- Leftover left release after a look combo (or fast dual-release race).
    if mouseButton == MouseLeftButton and keyboardModifiers == KeyboardNoModifier then
        local consumed, alreadyLooked = consumeLookComboLeftRelease()
        if consumed then
            if not alreadyLooked and lookThing then
                g_game.look(lookThing)
            end
            return true
        end
    end

    -- Classic controls: right-click on NPC says "hi"
    if creatureThing and creatureThing:isNpc() and mouseButton == MouseRightButton and
    keyboardModifiers == KeyboardNoModifier and
    not g_mouse.isPressed(MouseLeftButton) and
    g_game.getClientVersion() < 1511 then
        -- In classic controls, always allow NPC interaction
        -- In non-classic controls, check the talkOnRightClick option
        if classicControls or modules.client_options.getOption('talkOnRightClick') then
            local player = g_game.getLocalPlayer()
            if player then
                local playerPos = player:getPosition()
                local npcPos = creatureThing:getPosition()
                if playerPos.z == npcPos.z then
                    local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                    if dist <= 3 then
                        g_game.talk("hi")
                        return true
                    end
                end
            end
        end
    end

    if g_platform.isMobile() then
        if mouseButton == MouseRightButton then
            createThingMenu(menuPosition, lookThing, useThing, creatureThing)
            return true
        end
        local shortcut = modules.game_shortcuts.getShortcut()
        if shortcut == "look" then
            if lookThing then
                modules.game_shortcuts.resetShortcuts()
                g_game.look(lookThing)
                return true
            end
            return true
        elseif shortcut == "use" then
            if useThing then
                modules.game_shortcuts.resetShortcuts()
                if useThing:isContainer() then
                    g_game.open(useThing)
                    return true
                elseif useThing:isMultiUse() then
                    startUseWith(useThing)
                    return true
                else
                    g_game.use(useThing)
                    return true
                end
            end
            return true
        elseif shortcut == "attack" then
            if attackCreature and attackCreature ~= player then
                modules.game_shortcuts.resetShortcuts()
                g_game.attack(attackCreature)
                return true
            elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                modules.game_shortcuts.resetShortcuts()
                g_game.attack(creatureThing)
                return true
            end
            return true
        elseif shortcut == "follow" then
            if attackCreature and attackCreature ~= player then
                modules.game_shortcuts.resetShortcuts()
                g_game.follow(attackCreature)
                return true
            elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                modules.game_shortcuts.resetShortcuts()
                g_game.follow(creatureThing)
                return true
            end
            return true
        elseif not autoWalkPos and useThing then
            createThingMenu(menuPosition, lookThing, useThing, creatureThing)
            return true
        end
    elseif not modules.client_options.getOption('classicControl') then
        local smartLeftClick = modules.client_options.getOption('smartLeftClick')

        if smartLeftClick and mouseButton == MouseLeftButton and keyboardModifiers == KeyboardNoModifier then
            local player = g_game.getLocalPlayer()

            -- Handle NPCs first - they should not be attacked
            if creatureThing and creatureThing:isNpc() and g_game.getClientVersion() < 1511 then
                local playerPos = player:getPosition()
                local npcPos = creatureThing:getPosition()
                if playerPos.z == npcPos.z then
                    local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                    if dist <= 3 then
                        g_game.talk("hi")
                        return true
                    end
                end
            end

            -- Handle creature attacks (but not NPCs)
            if attackCreature and attackCreature ~= player and not attackCreature:isNpc() then
                g_game.attack(attackCreature)
                return true
            elseif creatureThing and creatureThing ~= player and not creatureThing:isNpc() and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                g_game.attack(creatureThing)
                return true
            elseif useThing then
                -- Handle interactive items first, without looking at them
                if useThing:isUsable() then
                    -- Only use the item, don't look at it
                    if useThing:isContainer() then
                        g_game.open(useThing)
                        return true
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end

                -- Standard handling for other usable items
                -- For containers (including corpses), only execute quicklooting with Smart Left-Click
                -- Exception: If container has a parent container, open it instead of quicklooting
                if isContainerOrCorpse(useThing) then
                    -- Prioritize containers/corpses even if there are creatures on the same tile
                    if useThing:isPickupable() or useThing:getParentContainer() then
                        -- For containers inside other containers, or pickupable containers: open them
                        g_game.open(useThing)
                        return true
                    elseif g_game.isQuickLootEnabled() and modules.game_quickloot then
                        -- For containers in the world (not inside another container), quickloot
                        g_game.sendQuickLoot(getQuickLootVariant(), useThing)
                        return true
                    end
                elseif useThing:isMultiUse() then
                    startUseWith(useThing)
                    return true
                else
                    local useResult = g_game.use(useThing)

                    if useResult ~= nil then
                        return true
                    end
                end

                -- If we couldn't use the item through any of the above methods,
                -- but it's pickupable, try to pick it up (like in Classic Control mode)
                if useThing:isPickupable() then
                    g_game.move(useThing, useThing:getPosition(), 1)
                    return true
                end

                -- If we couldn't use or pick up the item, try to walk to its position if possible
                local position = useThing:getPosition()
                if position and position.x ~= 0 and autoWalkPos then
                    autoWalkFromMouse(g_game.getLocalPlayer(), autoWalkPos)
                    return true
                end

                return true
            end

            -- Only look at things if no usable item was found
            if lookThing and lookThing ~= useThing then
                local lookPosition = lookThing:getPosition()
                local lookTile = nil

                if lookPosition and lookPosition.x ~= 0 then
                    lookTile = g_map.getTile(lookPosition)
                end

                -- For walkable tiles, we want to walk
                if lookTile and lookTile:isWalkable() and autoWalkPos then
                    autoWalkFromMouse(g_game.getLocalPlayer(), autoWalkPos)
                    return true
                else
                    -- Only look at the thing if we haven't used it already
                    g_game.look(lookThing)
                    return true
                end
            end

            if autoWalkPos then
                autoWalkFromMouse(g_game.getLocalPlayer(), autoWalkPos)
                return true
            end
        end

        if keyboardModifiers == KeyboardNoModifier and mouseButton == MouseRightButton then
            createThingMenu(menuPosition, lookThing, useThing, creatureThing)
            return true
        elseif lookThing and keyboardModifiers == KeyboardShiftModifier and mouseButton == MouseLeftButton then
            g_game.look(lookThing)
            return true
        elseif useThing and keyboardModifiers == KeyboardCtrlModifier and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            local smartLeftClick = modules.client_options.getOption('smartLeftClick')

            if smartLeftClick then
                local player = g_game.getLocalPlayer()
                -- For containers in the world, Ctrl+Left Click opens them even if there's a creature
                if (isContainerOrCorpse(useThing)) and not useThing:getParentContainer() then
                    g_game.open(useThing)
                    return true
                else
                    createThingMenu(menuPosition, lookThing, useThing, creatureThing)
                    return true
                end
            else
                if useThing:isContainer() then
                    g_game.open(useThing)
                    return true
                elseif useThing:isMultiUse() then
                    startUseWith(useThing)
                    return true
                else
                    g_game.use(useThing)
                    return true
                end
            end
            return true
        elseif useThing and useThing:isContainer() and keyboardModifiers == KeyboardCtrlShiftModifier and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.open(useThing)
            return true
        elseif attackCreature and not attackCreature:isNpc() and g_keyboard.isAltPressed() and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.attack(attackCreature)
            return true
        elseif creatureThing and not creatureThing:isNpc() and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z and g_keyboard.isAltPressed() and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.attack(creatureThing)
            return true
        end

        -- classic control
    else
        local lootControlMode = modules.client_options.getOption('lootControlMode')
        local player = g_game.getLocalPlayer()

        -- ###############################
        -- ### MODE 0: LOOT RIGHT CLICK ##
        -- ###############################
        if lootControlMode == 0 then
            -- Right click with no modifiers: main loot functionality
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardNoModifier then
                -- Handle NPCs first - they should not be attacked
                if creatureThing and creatureThing:isNpc() and g_game.getClientVersion() < 1511 then
                    local playerPos = player:getPosition()
                    local npcPos = creatureThing:getPosition()
                    if playerPos.z == npcPos.z then
                        local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                        if dist <= 3 then
                            g_game.talk("hi")
                            return true
                        end
                    end
                end
                
                -- Handle creature attacks (match Smart Left-Click behavior)
                if attackCreature and attackCreature ~= player then
                    g_game.attack(attackCreature)
                    return true
                elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                    g_game.attack(creatureThing)
                    return true
                elseif useThing then
                    -- For containers/corpses
                    if isContainerOrCorpse(useThing) then
                        -- For containers inside other containers or pickupable ones: open them
                        if useThing:getParentContainer() or useThing:isPickupable() then
                            openContainer(useThing)
                            return true
                        elseif isDepotContainer(useThing) then
                            -- For depot chests, lockers, depot boxes, inbox, etc., always open them
                            openContainer(useThing)
                            return true
                        elseif g_game.isQuickLootEnabled() and modules.game_quickloot then
                            -- For containers in the world, quickloot
                            g_game.sendQuickLoot(getQuickLootVariant(), useThing)
                            return true
                        else
                            openContainer(useThing)
                            return true
                        end
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end

                -- Handle pickupable items if no container/corpse was handled
                if lookThing and not lookThing:isCreature() and lookThing:isPickupable() then
                    g_game.move(lookThing, lookThing:getPosition(), 1)
                    return true
                end
            end

            -- SHIFT+Right click: opens containers without quicklooting
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardShiftModifier then
                if useThing then
                    if isContainerOrCorpse(useThing) then
                        openContainer(useThing)
                        return true
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end
            end

            -- #################################
            -- ### MODE 1: LOOT SHIFT+RIGHT  ###
            -- #################################
        elseif lootControlMode == 1 then
            -- Right click with no modifiers: use or open containers
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardNoModifier then
                -- Handle NPCs first - they should not be attacked
                if creatureThing and creatureThing:isNpc() and g_game.getClientVersion() < 1511 then
                    local playerPos = player:getPosition()
                    local npcPos = creatureThing:getPosition()
                    if playerPos.z == npcPos.z then
                        local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                        if dist <= 3 then
                            g_game.talk("hi")
                            return true
                        end
                    end
                end
                
                -- Handle creature attacks
                if attackCreature and attackCreature ~= player then
                    g_game.attack(attackCreature)
                    return true
                elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                    g_game.attack(creatureThing)
                    return true
                elseif useThing then
                    -- For containers
                    if isContainerOrCorpse(useThing) then
                        openContainer(useThing)
                        return true
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end
            end

            -- SHIFT+Right click: quickloot on containers
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardShiftModifier then
                if useThing and (isContainerOrCorpse(useThing)) then
                    if g_game.isQuickLootEnabled() and modules.game_quickloot then
                        g_game.sendQuickLoot(getQuickLootVariant(), useThing)
                        return true
                    end
                end

                -- Handle pickupable items
                if lookThing and not lookThing:isCreature() and lookThing:isPickupable() then
                    g_game.move(lookThing, lookThing:getPosition(), 1)
                    return true
                end
            end

            -- #############################
            -- ### MODE 2: LOOT LEFT     ###
            -- #############################
        elseif lootControlMode == 2 then
            -- Left click with no modifiers: ONLY for loot functionality
            if mouseButton == MouseLeftButton and keyboardModifiers == KeyboardNoModifier then
                -- ONLY for quicklooting and picking up items, NOT for attacking
                if useThing then
                    -- ONLY quickloot containers/corpses in the game world
                    if (isContainerOrCorpse(useThing)) and not useThing:getParentContainer() then
                        -- Only handle containers that are in the game world (not in inventory)
                        if isDepotContainer(useThing) then
                            -- For depot chests, lockers, depot boxes, inbox, etc., always open them
                            g_game.open(useThing)
                            return true
                        elseif g_game.isQuickLootEnabled() and modules.game_quickloot then
                            g_game.sendQuickLoot(getQuickLootVariant(), useThing)
                            return true
                        else
                            g_game.open(useThing)
                            return true
                        end
                    end
                end

                -- Handle pickupable items in the game world
                if lookThing and not lookThing:isCreature() and lookThing:isPickupable() then
                    g_game.move(lookThing, lookThing:getPosition(), 1)
                    return true
                end
            end

            -- Right click for Loot: Left mode - use items instead of showing context menu
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardNoModifier then
                -- Handle NPCs first - they should not be attacked
                if creatureThing and creatureThing:isNpc() and g_game.getClientVersion() < 1511 then
                    local playerPos = player:getPosition()
                    local npcPos = creatureThing:getPosition()
                    if playerPos.z == npcPos.z then
                        local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                        if dist <= 3 then
                            g_game.talk("hi")
                            return true
                        end
                    end
                end
                
                -- Handle creature attacks
                if attackCreature and attackCreature ~= player then
                    g_game.attack(attackCreature)
                    return true
                elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                    g_game.attack(creatureThing)
                    return true
                    -- Use the item if it's a container in inventory or use other items
                elseif useThing then
                    if isContainerOrCorpse(useThing) then
                        openContainer(useThing)
                        return true
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end

                -- Only show context menu when no usable item is present
                if not useThing then
                    createThingMenu(menuPosition, lookThing, useThing, creatureThing)
                    return true
                end
            end
        end

        -- Common key combinations for all Classic Control modes
        if useThing and useThing:isContainer() and keyboardModifiers == KeyboardCtrlShiftModifier and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.open(useThing)
            return true
        elseif lookThing and keyboardModifiers == KeyboardShiftModifier and mouseButton == MouseLeftButton then
            g_game.look(lookThing)
            return true
        elseif useThing and keyboardModifiers == KeyboardCtrlModifier and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            createThingMenu(menuPosition, lookThing, useThing, creatureThing)
            return true
        elseif attackCreature and not attackCreature:isNpc() and g_keyboard.isAltPressed() and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.attack(attackCreature)
            return true
        elseif creatureThing and not creatureThing:isNpc() and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z and g_keyboard.isAltPressed() and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.attack(creatureThing)
            return true
        end
    end

    local player = g_game.getLocalPlayer()
    player:stopAutoWalk()

    if autoWalkPos and keyboardModifiers == KeyboardNoModifier and mouseButton == MouseLeftButton then
        -- Left+right look already consumed; never walk on the leftover left release.
        local map = gameMapPanel or getMapPanel()
        if map and map.blockNextLeftWalk then
            map.blockNextLeftWalk = false
            map.lookComboHandled = false
            return true
        end

        -- In Classic Control with Loot: Left option, we want to avoid walking when trying to loot
        local classicControl = modules.client_options.getOption('classicControl')
        local lootControlMode = modules.client_options.getOption('lootControlMode')

        local lootClick = classicControl and lootControlMode == 2
            and (isContainerOrCorpse(useThing) or (lookThing and not lookThing:isCreature() and lookThing:isPickupable()))
        if not lootClick then
            autoWalkFromMouse(player, autoWalkPos)
        end
        return true
    end

    return false
end

local function handleItemInteraction(item, widget, callback)
    local count = item:getCount()
    widget.hotkeyBlock = modules.game_hotkeys.createHotkeyBlock("stackable_item_dialog")
    local itembox = widget:getChildById('item')
    local scrollbar = widget:getChildById('countScrollBar')
    itembox:setItemId(item:getId())
    itembox:setItemCount(count)
    scrollbar:setMaximum(count)
    scrollbar:setMinimum(1)
    scrollbar:setValue(count)

    local spinbox = widget:getChildById('spinBox')
    spinbox:setMaximum(count)
    spinbox:setMinimum(0)
    spinbox:setValue(0)
    spinbox:hideButtons()
    spinbox:focus()
    spinbox.firstEdit = true

    local spinBoxValueChange = function(self, value)
        spinbox.firstEdit = false
        scrollbar:setValue(value)
    end
    spinbox.onValueChange = spinBoxValueChange

    local check = function()
        if spinbox.firstEdit then
            spinbox:setValue(spinbox:getMaximum())
            spinbox.firstEdit = false
        end
    end
    g_keyboard.bindKeyPress('Up', function()
        check()
        spinbox:upSpin()
    end, spinbox)
    g_keyboard.bindKeyPress('Down', function()
        check()
        spinbox:downSpin()
    end, spinbox)
    g_keyboard.bindKeyPress('Right', function()
        check()
        spinbox:upSpin()
    end, spinbox)
    g_keyboard.bindKeyPress('Left', function()
        check()
        spinbox:downSpin()
    end, spinbox)
    g_keyboard.bindKeyPress('PageUp', function()
        check()
        spinbox:setValue(spinbox:getValue() + 10)
    end, spinbox)
    g_keyboard.bindKeyPress('PageDown', function()
        check()
        spinbox:setValue(spinbox:getValue() - 10)
    end, spinbox)

    scrollbar.onValueChange = function(self, value)
        itembox:setItemCount(value)
        spinbox.onValueChange = nil
        spinbox:setValue(value)
        spinbox.onValueChange = spinBoxValueChange
    end

    local okButton = widget:getChildById('buttonOk')
    local moveFunc = function()
        callback(itembox:getItemCount())
        okButton:getParent():destroy()
        widget = nil
    end
    local cancelButton = widget:getChildById('buttonCancel')
    local cancelFunc = function()
        cancelButton:getParent():destroy()
        countWindow = nil
        widget = nil
    end

    widget.onEnter = moveFunc
    widget.onEscape = cancelFunc

    okButton.onClick = moveFunc
    cancelButton.onClick = cancelFunc
end

function stashItem(item)
    local count = item:getCount()
    if count == 1 then
        g_game.stashStowItem(item:getPosition(), item:getId(), count,
            item:getStackPos(), 0)
        return
    end
    if countWindow then
        if countWindow:isDestroyed() then
            countWindow = nil
        else
            return
        end
    end
    countWindow = g_ui.createWidget('CountStashWindow', rootWidget)

    handleItemInteraction(item, countWindow, function(amount)
        g_game.stashStowItem(item:getPosition(), item:getId(), amount,
            item:getStackPos(), 0)
        countWindow = nil
    end)
end

function moveStackableItem(item, toPos)
    if countWindow then
        if countWindow:isDestroyed() then
            countWindow = nil
        else
            return
        end
    end
    if g_keyboard.isShiftPressed() then
        g_game.move(item, toPos, 1)
        return
    elseif g_keyboard.isCtrlPressed() ~= modules.client_options.getOption('moveStack') then
        g_game.move(item, toPos, item:getCount())
        return
    end

    countWindow = g_ui.createWidget('CountWindow', rootWidget)
    handleItemInteraction(item, countWindow, function(count)
        g_game.move(item, toPos, count)
        countWindow = nil
    end)
end

function onSelectPanel(self, checked)
    if checked then
        for k, v in pairs(panelsList) do
            if v.checkbox == self then
                gameSelectedPanel = v.panel
                break
            end
        end
    end
end

function getRootPanel()
    return gameRootPanel
end

function getMapPanel()
    return gameMapPanel
end

function getRightPanel()
    return gameRightPanel
end

function getMainRightPanel()
    return gameMainRightPanel
end

function getLeftTopPanel()
    return gameLeftTopPanel
end

function getRightTopPanel()
    return gameRightTopPanel
end

function getLeftPanel()
    return gameLeftPanel
end

function getRightExtraPanel()
    if gameRightExtraPanels and gameRightExtraPanels[1] and not gameRightExtraPanels[1]:isDestroyed() then
        return gameRightExtraPanels[1]
    end
    return gameRightExtraPanel
end

function getLeftExtraPanel()
    if gameLeftExtraPanels and gameLeftExtraPanels[1] and not gameLeftExtraPanels[1]:isDestroyed() then
        return gameLeftExtraPanels[1]
    end
    return gameLeftExtraPanel
end

function getSelectedPanel()
    return gameSelectedPanel
end

function getBottomPanel()
    return gameBottomPanel
end

function isBottomStatsBarDockActive()
    return gameBottomStatsBarPanel and not gameBottomStatsBarPanel:isDestroyed() and gameBottomStatsBarPanel:isVisible()
        and gameBottomStatsBarPanel:getHeight() > 0
end

CHAT_MIN_HEIGHT = 98
COOLDOWN_PANEL_HEIGHT = 26
local MIN_GAME_MAP_HEIGHT = 300
local MAP_ASPECT_RATIO_FALLBACK = 15 / 11

local function getMapAspectRatioForSplitter()
    if gameMapPanel and not gameMapPanel:isDestroyed() then
        local dim = gameMapPanel:getVisibleDimension()
        if dim and dim.width and dim.height and dim.height > 0 then
            return dim.width / dim.height
        end
    end
    return MAP_ASPECT_RATIO_FALLBACK
end

local function getMapContentSize()
    if not gameMapPanel or gameMapPanel:isDestroyed() then
        return 0, 0
    end
    local rect = gameMapPanel:getPaddingRect()
    return rect.width, rect.height
end

local function getMinimumMapContentHeight()
    local contentWidth, contentHeight = getMapContentSize()
    if contentWidth <= 0 or contentHeight <= 0 then
        return MIN_GAME_MAP_HEIGHT
    end
    local aspectMinHeight = math.ceil(contentWidth / getMapAspectRatioForSplitter())
    if contentHeight < aspectMinHeight then
        return MIN_GAME_MAP_HEIGHT
    end
    return math.max(MIN_GAME_MAP_HEIGHT, aspectMinHeight)
end

local function getCooldownVisibleExtraHeight()
    local cd = modules.game_cooldown and modules.game_cooldown.cooldownWindow
    if not cd or cd:isDestroyed() or not cd:isVisible() or cd:getHeight() <= 0 then
        return 0
    end
    return COOLDOWN_PANEL_HEIGHT
end

local function getBottomActionBarsDockHeight()
    if not gameBottomActionPanel or gameBottomActionPanel:isDestroyed() then
        return 0
    end
    local height = 0
    for _, child in ipairs(gameBottomActionPanel:getChildren()) do
        if child and not child:isDestroyed() and child:getId() ~= 'cooldownWindow' and child:isVisible() and
            child:getHeight() > 0 then
            height = height + child:getHeight()
        end
    end
    return height
end

local function getBottomStatsBarHeight()
    if not gameBottomStatsBarPanel or gameBottomStatsBarPanel:isDestroyed() then
        return 0
    end
    if g_settings.getString('statsbar_placement') ~= 'bottom' then
        return 0
    end
    if not gameBottomStatsBarPanel:isVisible() then
        return 0
    end
    local h = gameBottomStatsBarPanel:getHeight()
    return h > 0 and h or 0
end

function getBottomSplitterMinMarginBottom()
    local cooldownH = getCooldownVisibleExtraHeight()
    local statsH = getBottomStatsBarHeight()
    local actionH = getBottomActionBarsDockHeight()
    local barCount = 0
    if modules.game_actionbar and modules.game_actionbar.getActiveBottomBars then
        barCount = modules.game_actionbar.getActiveBottomBars()
    end
    local physicalTotal = actionH - barCount
    if cooldownH > 0 then
        physicalTotal = physicalTotal + cooldownH + 1
    end
    if statsH > 0 then
        physicalTotal = physicalTotal + statsH - 3
    end
    if physicalTotal < 0 then
        physicalTotal = 0
    end
    return CHAT_MIN_HEIGHT + physicalTotal
end

function getBottomSplitterMaxMarginBottom(parentH)
    local minM = getBottomSplitterMinMarginBottom()
    if not parentH or parentH <= 0 then
        if bottomSplitter and not bottomSplitter:isDestroyed() then
            local parent = bottomSplitter:getParent()
            if parent and not parent:isDestroyed() then
                parentH = parent:getHeight()
            end
        end
    end
    if not parentH or parentH <= 0 then
        return minM
    end
    return math.max(minM, parentH - getMinimumMapContentHeight())
end

function bottomSplitterCanUpdateMargin(splitter, newMargin)
    if modules.client_options.getOption('dontStretchShrink') then
        return splitter:getMarginBottom()
    end
    local parent = splitter:getParent()
    if not parent then
        return newMargin
    end
    local parentH = parent:getHeight()
    local minM = getBottomSplitterMinMarginBottom()
    local maxM = getBottomSplitterMaxMarginBottom(parentH)
    return math.max(math.min(newMargin, maxM), minM)
end

function bottomSplitterOnGeometryChange(splitter)
    local parent = splitter:getParent()
    if not parent then
        return
    end
    local parentH = parent:getHeight()
    local minM = getBottomSplitterMinMarginBottom()
    local maxM = getBottomSplitterMaxMarginBottom(parentH)
    local m = splitter:getMarginBottom()
    local clamped = math.min(math.max(m, minM), maxM)
    if clamped ~= m then
        splitter:setMarginBottom(clamped)
    end
end

function applyBottomSplitterLayoutHeight()
    if not bottomSplitter or bottomSplitter:isDestroyed() then
        return
    end
    local minM = getBottomSplitterMinMarginBottom()
    local maxM = getBottomSplitterMaxMarginBottom()
    local margin = bottomSplitter:getMarginBottom()
    if margin > maxM then
        bottomSplitter:setMarginBottom(maxM)
    elseif minM > margin then
        bottomSplitter:setMarginBottom(minM)
    end
    bottomSplitterOnGeometryChange(bottomSplitter)
    schedulePaneResize()
    updateStretchShrink()
end

function getShowTopMenuButton()
    return showTopMenuButton
end

function getGameTopStatsBar()
    return gameTopPanel
end

function getGameBottomStatsBar()
    return gameBottomStatsBarPanel
end

function getGameMapPanel()
    return gameMapPanel
end

function getBottomActionPanel()
    return gameBottomActionPanel
end

function getLeftActionPanel()
    return gameLeftActionPanel
end

function getRightActionPanel()
    return gameRightActionPanel
end

function getBottomLockPanel()
    return gameBottomLockPanel
end

function getRightLockPanel()
    return gameRightLockPanel
end

function getLeftLockPanel()
    return gameLeftLockPanel
end

function getBottomSplitter()
    return bottomSplitter
end

function displayNoSidebarSpaceMessage()
    if modules.game_textmessage and modules.game_textmessage.displayFailureMessage then
        modules.game_textmessage.displayFailureMessage(tr('There is no space in the sidebar column.'))
    end
end

function getMiniWindowContentsInsets(widget)
    local contentsPanel = widget and widget:getChildById('contentsPanel')
    if not contentsPanel then
        return 0
    end
    return contentsPanel:getMarginTop() + contentsPanel:getMarginBottom() +
        contentsPanel:getPaddingTop() + contentsPanel:getPaddingBottom()
end

function normalizeMiniWindowPlacementContentHeight(widget, minContentHeight)
    if minContentHeight ~= nil then
        return minContentHeight
    end
    local minTotal = widget:getMinimumHeight()
    if minTotal <= 0 then
        return 0
    end
    return math.max(0, minTotal - getMiniWindowContentsInsets(widget))
end

local function panelFitsContent(panel, child, minContentHeight)
    return isEligibleSidebarPanel(panel)
        and panel:fits(child, minContentHeight, 0) >= 0
end

function findContentPanelAvailable(child, minContentHeight, requireAvailable)
    if panelFitsContent(gameSelectedPanel, child, minContentHeight) then
        return gameSelectedPanel
    end

    for _, panel in ipairs(getMiniWindowSidebarPanelsInOrder()) do
        if panel ~= gameSelectedPanel and panelFitsContent(panel, child, minContentHeight) then
            return panel
        end
    end

    if requireAvailable then
        return nil
    end

    return gameSelectedPanel or gameRightPanel
end

function ensureMiniWindowSidebarPlacement(widget, minContentHeight, silent)
    if not widget or widget:isDestroyed() then
        return false
    end

    local parent = widget:getParent()
    if parent and parent:getClassName() == 'UIMiniWindowContainer' and widget:isVisible() then
        return true
    end

    minContentHeight = normalizeMiniWindowPlacementContentHeight(widget, minContentHeight)

    if parent and parent:getClassName() == 'UIMiniWindowContainer'
        and panelFitsContent(parent, widget, minContentHeight) then
        return true
    end

    local panel = findContentPanelAvailable(widget, minContentHeight, true)
    if not panel then
        if not silent then
            displayNoSidebarSpaceMessage()
        end
        return false
    end

    if parent ~= panel then
        if parent then
            parent:removeChild(widget)
        end
        panel:addChild(widget)
        widget:saveParent(panel)
    end

    return true
end

function nextViewMode()
    setupViewMode((currentViewMode + 1) % 3)
end

function setupViewMode(mode)
    -- show() can request the default view when it is already selected.
    scheduleInitialPaneSizes(mode)
    if mode == currentViewMode then
        return
    end

    updateSidePanelButtons()

    if currentViewMode == 2 then
        gameMapPanel:addAnchor(AnchorLeft, 'gameLeftPanel', AnchorRight)
        gameMapPanel:addAnchor(AnchorRight, 'gameRightPanel', AnchorLeft)
        gameMapPanel:addAnchor(AnchorBottom, 'bottomSplitter', AnchorTop)
        gameMapPanel:addAnchor(AnchorTop, 'gameTopPanel', AnchorBottom)
        gameRootPanel:addAnchor(AnchorTop, 'parent', AnchorTop)
        gameLeftPanel:setOn(modules.client_options.getOption('showLeftPanel'))
        gameLeftPanel:setImageColor('white')
        gameRightPanel:setImageColor('white')
        gameLeftPanel:setMarginTop(0)
        gameRightPanel:setMarginTop(0)
        gameBottomPanel:setImageColor('white')
        applyExtraPanelsViewMode(false,
            modules.client_options.getOption('showLeftExtraPanel'),
            modules.client_options.getOption('showRightExtraPanel'))
    end

    if mode == 0 then
        gameMapPanel:setKeepAspectRatio(true)
        gameMapPanel:setLimitVisibleRange(false)
        gameMapPanel:setZoom(11)
        gameMapPanel:setVisibleDimension({
            width = 15,
            height = 11
        })
    elseif mode == 1 then
        gameMapPanel:setKeepAspectRatio(false)
        gameMapPanel:setLimitVisibleRange(true)
        gameMapPanel:setZoom(11)
        gameMapPanel:setVisibleDimension({
            width = 15,
            height = 11
        })
    elseif mode == 2 then
        local limit = limitedZoom and not g_game.isGM()
        gameMapPanel:setLimitVisibleRange(limit)
        gameMapPanel:setZoom(11)
        gameMapPanel:setVisibleDimension({
            width = 15,
            height = 11
        })
        gameMapPanel:fill('parent')
        gameRootPanel:fill('parent')
        gameLeftPanel:setImageColor('alpha')
        gameRightPanel:setImageColor('alpha')
        gameLeftPanel:setOn(true)
        gameLeftPanel:setVisible(true)
        gameRightPanel:setOn(true)
        applyExtraPanelsViewMode(true, false, false)
        gameMapPanel:setOn(true)
        gameBottomPanel:setImageColor('#ffffff88')
    end

    applyMobileMargins()
    currentViewMode = mode
    applyExtendedViewLayout(mode == 2)
    updateMapScaleLabel()
    if modules.client_topmenu and modules.client_topmenu.updatePingWidgetPosition then
        addEvent(function()
            modules.client_topmenu.updatePingWidgetPosition()
        end)
    end
end

function limitZoom()
    limitedZoom = true
end

function updateStatsBar(dimension, placement)
    StatsBar.updateStatsBarOption(dimension, placement)
end

function setupOptionsMainButton()
    if logOutMainButton then
        return
    end

    logOutMainButton = modules.game_mainpanel.addSpecialToggleButton('logoutButton', tr('Exit'),
        '/images/options/button_logout',
        tryLogout)
end

function checkAndOpenLeftPanel()
    if not modules.client_options.getOption('showLeftPanel') then
        modules.client_options.setOption('showLeftPanel', true)
    end
end

function applyExtendedViewLayout(extendedView)
    if extendedView == isExtendedViewActive then return end
    isExtendedViewActive = extendedView

    local buttons = { leftIncreaseSidePanels, rightIncreaseSidePanels,
        rightDecreaseSidePanels, leftDecreaseSidePanels }

    if extendedView then
        for _, btn in ipairs(buttons) do
            btn:hide()
        end

        if not g_platform.isMobile() then
            gameBottomPanel:breakAnchors()
            gameBottomPanel:bindRectToParent()
            gameBottomPanel:setDraggable(true)
        else
            gameBottomPanel:setWidth(g_window.getWidth() - mobileConfig.mobileWidthJoystick -
                mobileConfig.mobileWidthShortcuts)
            gameBottomPanel:setPosition({
                x = mobileConfig.mobileWidthJoystick,
                y = gameBottomPanel:getY()
            })
        end
        gameBottomPanel:getChildById('rightResizeBorder'):setMaximum(gameBottomPanel:getWidth())
        gameBottomPanel:getChildById('bottomResizeBorder'):enable()
        gameBottomPanel:getChildById('rightResizeBorder'):enable()
        gameMainRightPanel:setHeight(0)
        gameMainRightPanel:setImageColor('alpha')
        gameBottomPanel:addAnchor(AnchorTop, 'gameBottomActionPanel', AnchorBottom)
        gameBottomPanel:addAnchor(AnchorBottom, 'parent', AnchorBottom)
        gameLeftActionPanel:setImageSource(nil)
        gameRightActionPanel:setImageSource(nil)
        gameLeftActionPanel:setBorderWidthRight(0)
        gameRightActionPanel:setBorderWidthLeft(0)
    else
        -- Reset to normal view
        gameMainRightPanel:setHeight(200)
        gameMainRightPanel:setMarginTop(0)
        gameMainRightPanel:setImageColor('white')
        gameLeftActionPanel:setImageSource('/images/ui/actionbar/actionbar_background-light')
        gameRightActionPanel:setImageSource('/images/ui/actionbar/actionbar_background-light')
        gameLeftActionPanel:setBorderWidthRight(1)
        gameRightActionPanel:setBorderWidthLeft(1)
        for _, btn in ipairs(buttons) do
            btn:setMarginTop(0)
            btn:show()
        end

        -- Reset bottom panel
        gameBottomPanel:setDraggable(false)

        -- Set anchors
        if not g_platform.isMobile() then
            gameBottomPanel:breakAnchors()
            gameBottomPanel:addAnchor(AnchorLeft, 'gameLeftExtraPanel', AnchorRight)
            gameBottomPanel:addAnchor(AnchorRight, 'gameRightExtraPanel', AnchorLeft)
            gameBottomPanel:addAnchor(AnchorTop, 'gameBottomActionPanel', AnchorBottom)
            gameBottomPanel:addAnchor(AnchorBottom, 'parent', AnchorBottom)
        end
        gameBottomPanel:getChildById('bottomResizeBorder'):disable()
        gameBottomPanel:getChildById('rightResizeBorder'):disable()

        -- Move children back to gameMainRightPanel
        local children = gameRightPanel:getChildren()
        for _, child in ipairs(children) do
            if child.moveOnlyToMain then
                child:setParent(gameMainRightPanel)
            end
        end
    end

    addEvent(function()
        if modules.game_console and modules.game_console.setExtendedView then
            modules.game_console.setExtendedView(extendedView)
        end
        if modules.game_minimap and modules.game_minimap.extendedView then
            modules.game_minimap.extendedView(extendedView)
        end
        if modules.game_healthinfo and modules.game_healthinfo.extendedView then
            modules.game_healthinfo.extendedView(extendedView)
        end
        if modules.game_inventory and modules.game_inventory.extendedView then
            modules.game_inventory.extendedView(extendedView)
        end
        if modules.client_topmenu and modules.client_topmenu.extendedView then
            modules.client_topmenu.extendedView(extendedView)
        end
        if modules.game_mainpanel and modules.game_mainpanel.toggleExtendedViewButtons then
            modules.game_mainpanel.toggleExtendedViewButtons(extendedView)
        end
    end)
end

function toggleInternalFocus()
    for reason, _ in pairs(focusReason) do
        if reason == 'bosscooldown' then
            modules.game_analyser.toggleBossCDFocus(false)
        end
    end
end

function isInternalLocked()
    if not focusReason or table.empty(focusReason) then
        return false
    end
    return true
end

function toggleFocus(value, reason)
    if not reason then
        reason = ''
    end
    if not value then
        getBottomPanel():focus()
        if not reason then
            reason = ''
        end

        focusReason[reason] = nil
    else
        focusReason[reason] = true
    end

    if not value and #focusReason ~= 0 then
        return
    end

    gameRightPanel:setFocusable(value)
    gameLeftPanel:setFocusable(value)
    gameRightExtraPanel:setFocusable(value)
    gameLeftExtraPanel:setFocusable(value)
end

function isChatVisible()
    if modules.game_console and modules.game_console.isChatEnabled then
        return modules.game_console.isChatEnabled()
    end
    return false
end
