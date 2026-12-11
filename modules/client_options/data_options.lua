local ownBattleSubChannelsSaved = nil
local otherPlayersSubChannelsSaved = nil
local consoleMessagesSubChannelsSaved = nil

local function applyHdGraphics(_value, options, _controller, panels)
    local enabled = options.hdGraphics.value
    local scale = options.hdScale.value
    if scale ~= 3 and scale ~= 4 then
        scale = 2
    end

    local combo = panels.graphicsPanel and panels.graphicsPanel:recursiveGetChildById('hdScale')
    if combo then
        combo:setCurrentOptionByData(scale, true)
        combo:setEnabled(enabled)
    end

    local spriteScale = enabled and scale or 1
    if g_sprites and g_sprites.setScaleFactor
        and (not g_sprites.getScaleFactor or g_sprites.getScaleFactor() ~= spriteScale) then
        g_sprites.setScaleFactor(spriteScale)
        if panels.gameMapPanel then
            panels.gameMapPanel:setAntiAliasingMode(options.antialiasingMode.value)
        end
    end
end

local function refreshMinimapPreferences()
    local minimap = modules.game_minimap
    if minimap and minimap.refreshMinimapPreferences then
        minimap.refreshMinimapPreferences()
    end

    local cyclopedia = modules.game_cyclopedia
    if cyclopedia and cyclopedia.refreshMapMinimapPreferences then
        cyclopedia.refreshMapMinimapPreferences()
    end
end

local function refreshNearbyMinimapPlayers(_value, options, _controller, panels)
    local panel = panels.minimapPanel
    local limit = panel and panel:recursiveGetChildById('nearbyMinimapPlayerLimit')
    if limit then
        limit:setText(tr('Nearby Player Limit: %s', options.nearbyMinimapPlayerLimit.value))
        limit:setEnabled(options.showNearbyMinimapPlayers.value)
    end

    local minimap = modules.game_minimap
    if minimap and minimap.refreshMinimapPartyPins then
        minimap.refreshMinimapPartyPins()
    end
end

local function applyMinimapLineColor(value, _options, _controller, panels)
    local combo = panels.minimapPanel and panels.minimapPanel:recursiveGetChildById('minimapLineColor')
    if combo then
        combo:setCurrentOptionByData(value, true)
    end
    UIMinimap.refreshAutoWalkRoutePreferences()
end

local function syncMinimapFlyToMark(disabled)
    local cyclopedia = modules.game_cyclopedia and modules.game_cyclopedia.Cyclopedia
    if cyclopedia and cyclopedia.syncFlyToMarkOption then
        cyclopedia.syncFlyToMarkOption(disabled)
    end
end

local function updateFlyToMarkSpeedLabel(value, _options, _controller, panels)
    local panel = panels.minimapPanel
    local speed = panel and panel:recursiveGetChildById('flyToMarkDuration')
    if speed then
        speed:setText(tr('Fly to Mark Speed: %s ms', value))
    end
end

return {
    showMinimapLine = { value = true, action = UIMinimap.refreshAutoWalkRoutePreferences },
    minimapLineColor = { value = '#3ae4eb', action = applyMinimapLineColor },
    disableMinimapAnimations = { value = false, action = refreshMinimapPreferences },
    disableMinimapFloorItems = { value = false, action = refreshMinimapPreferences },
    disableMinimapHd = { value = false, action = refreshMinimapPreferences },
    disableMinimapHoverZoom = { value = false, action = refreshMinimapPreferences },
    disableMinimapSmoothZoom = { value = false, action = refreshMinimapPreferences },
    disableFlyToMark = { value = false, action = syncMinimapFlyToMark },
    showMarksInGame = { value = true, action = function(enabled)
        local minimap = modules.game_minimap
        if minimap and minimap.refreshWorldMarks then
            minimap.refreshWorldMarks(enabled)
        end
    end },
    flyToMarkDuration = { value = 500, action = updateFlyToMarkSpeedLabel },
    showNearbyMinimapPlayers = { value = true, action = refreshNearbyMinimapPlayers },
    nearbyMinimapPlayerLimit = { value = 8, action = refreshNearbyMinimapPlayers },
    vsync                             = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            g_window.setVerticalSync(value)
            if value then
                -- Let the driver pace frames; fall back to a software cap if vsync did not apply.
                g_app.setMaxFps(0)
                scheduleEvent(function()
                    if not modules.client_options.getOption('vsync') then
                        return
                    end
                    if g_window.hasVerticalSyncApplied and not g_window.hasVerticalSyncApplied() then
                        g_app.setMaxFps(100)
                    end
                end, 150)
            else
                local maxFps = options.backgroundFrameRate and options.backgroundFrameRate.value or 100
                local v = maxFps
                if maxFps <= 0 or maxFps >= 501 then
                    v = 0
                end
                g_app.setMaxFps(v)
            end
        end
    },
    showFps                           = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            modules.client_topmenu.setFpsVisible(value)
        end
    },
    showPing                          = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets, force)
            modules.client_topmenu.setPingVisible(value)
            local hud = panels.interfaceHUD
            local panel = hud and hud:recursiveGetChildById('showPingPositionPanel')
            if panel then
                panel:setVisible(value)
                if value then
                    panel:setHeight(22)
                else
                    panel:setHeight(0)
                end
            end
            -- When enabling from the UI, nudge scrollbar. Skip bootstrap (force).
            if value and hud and not force then
                addEvent(function()
                    local scroll = hud:recursiveGetChildById('hudScrollBar')
                    local area = hud:recursiveGetChildById('hudScrollArea')
                    if area then
                        area:updateLayout()
                    end
                    if panel and area and area.ensureChildVisible then
                        area:ensureChildVisible(panel)
                    elseif scroll then
                        local step = 29 -- panel height 22 + margin 7
                        scroll:setValue(math.min(scroll:getMaximum(), scroll:getValue() + step))
                    end
                end)
            end
        end
    },
    showPingPosition                  = {
        value = 1,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_topmenu and modules.client_topmenu.updatePingWidgetPosition then
                -- Pass value: setOption saves option.value AFTER this action runs
                modules.client_topmenu.updatePingWidgetPosition(value)
            end
            local labels = {
                [1] = 'Top Left',
                [2] = 'Top Right',
                [3] = 'Bottom Left',
                [4] = 'Bottom Right'
            }
            local widget = panels.interfaceHUD and panels.interfaceHUD:recursiveGetChildById('showPingPosition')
            if widget then
                widget:setText(tr('Position Show Ping: %s', labels[value] or 'Top Left'))
            end
        end
    },
    fullscreen                        = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            g_window.setFullscreen(value)
        end
    },
    classicControl                    = {
        value = g_platform.isMobile() and true or false,
        action = function(value, options, controller, panels, extraWidgets)
            -- Update the mouseControlMode based on this option
            -- 0 = Regular Controls, 1 = Classic Controls, 2 = Left Smart-Click
            local mouseControlMode = 0
            if value == true then
                mouseControlMode = 1 -- Classic Controls
            elseif options.smartLeftClick.value == true then
                mouseControlMode = 2 -- Left Smart-Click
            else
                mouseControlMode = 0 -- Regular Controls
            end
            
            -- Update the value in options table first
            options.mouseControlMode.value = mouseControlMode
            
            -- Then update settings
            g_settings.set('mouseControlMode', mouseControlMode)
            
            -- Update loot control visibility (only visible for Classic Controls)
            local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')
            if lootControlModeCombobox then
                lootControlModeCombobox:setVisible(mouseControlMode == 1)
            end
            
            -- Update the combobox UI
            local mouseControlModeCombobox = panels.generalPanel:recursiveGetChildById('mouseControlMode')
            if mouseControlModeCombobox then
                mouseControlModeCombobox:setCurrentOptionByData(mouseControlMode, true)
            end
        end
    },
    smartLeftClick                    = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            -- Update the mouseControlMode based on this option
            -- 0 = Regular Controls, 1 = Classic Controls, 2 = Left Smart-Click
            local mouseControlMode = 0
            if options.classicControl.value == true then
                mouseControlMode = 1 -- Classic Controls
            elseif value == true then
                mouseControlMode = 2 -- Left Smart-Click
            else
                mouseControlMode = 0 -- Regular Controls
            end
            
            -- Update the value in options table first
            options.mouseControlMode.value = mouseControlMode
            
            -- Then update settings
            g_settings.set('mouseControlMode', mouseControlMode)
            
            -- Update loot control visibility (only visible for Classic Controls)
            local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')
            if lootControlModeCombobox then
                lootControlModeCombobox:setVisible(mouseControlMode == 1)
            end
            
            -- Update the combobox UI
            local mouseControlModeCombobox = panels.generalPanel:recursiveGetChildById('mouseControlMode')
            if mouseControlModeCombobox then
                mouseControlModeCombobox:setCurrentOptionByData(mouseControlMode, true)
            end
        end
    },
    mouseControlMode                  = {
        value = 0, -- Default to "Regular Controls"
        action = function(value, options, controller, panels, extraWidgets)
            -- Update the underlying options values first
            -- 0 = Regular Controls, 1 = Classic Controls, 2 = Left Smart-Click
            if value == 0 then
                options.classicControl.value = false
                options.smartLeftClick.value = false
                g_settings.set('classicControl', false)
                g_settings.set('smartLeftClick', false)
            elseif value == 1 then
                options.classicControl.value = true
                options.smartLeftClick.value = false
                g_settings.set('classicControl', true)
                g_settings.set('smartLeftClick', false)
            elseif value == 2 then
                options.classicControl.value = false
                options.smartLeftClick.value = true
                g_settings.set('classicControl', false)
                g_settings.set('smartLeftClick', true)
            end
            
            -- Schedule UI updates to ensure they happen after value updates
            scheduleEvent(function()
                -- Update the mouseControlMode combobox
                local mouseControlModeCombobox = panels.generalPanel:recursiveGetChildById('mouseControlMode')
                if mouseControlModeCombobox then
                    -- Force the combobox to select the right option
                    for i = 0, 2 do
                        if i == value then
                            mouseControlModeCombobox:setCurrentOptionByData(i)
                            break
                        end
                    end
                end
                
                -- Update loot control mode visibility (only visible for Classic Controls)
                local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')
                if lootControlModeCombobox then
                    lootControlModeCombobox:setVisible(value == 1)
                end
            end, 50)
        end
    },
    lootControlMode                   = {
        value = 0, -- Default to "Loot: Right"
        action = function(value, options, controller, panels, extraWidgets)
            -- We need a small delay to ensure the UI updates correctly
            scheduleEvent(function()
                -- Update the lootControlMode combobox - get it fresh each time
                local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')
                if lootControlModeCombobox then
                    -- Force the combobox to select the right option
                    for i = 0, 2 do
                        if i == value then
                            lootControlModeCombobox:setCurrentOptionByData(i)
                            break
                        end
                    end
                end
            end, 50)
        end
    },
    smartWalk                         = false,
    dashWalk                          = true,
    preciseControl = {
        value = false,
        action = function(value)
            g_game.setScheduleLastWalk(not value)
        end
    },
    alwaysTurnTowardsMoveDirection    = true,
    allowInspect                      = {
        value = false,
        action = function(value)
            if not g_game.isOnline() or not g_game.inspectPlayer then
                return
            end

            local flag = value and InspectionParseFlags.AllowAll or InspectionParseFlags.DismissAll
            g_game.inspectPlayer(flag)
        end
    },
    autoChaseOverride                 = true,
    clipRecordingEnabled             = false,
    clipRecordingFps                 = 30,
    clipRecordingMinutes             = 3,
    clipRecordingResolution          = 0,
    clipRecordingQuality             = 1,
    clipRecordingEncoder             = 0,
    clipRecordingFormat              = 0,
    talkOnRightClick                  = false,
    quickAllCorpses                   = false,
    storeAskBeforeBuyingProducts      = true,
    stowContainer                     = true,
    stayLoggedInforSession            = {
        value = false,
        action = function(value)
            g_settings.set('staylogged', value and true or false)
            if EnterGame and EnterGame.setStayLoggedChecked then
                EnterGame.setStayLoggedChecked(value and true or false)
            elseif modules.client_entergame and modules.client_entergame.setStayLoggedChecked then
                modules.client_entergame.setStayLoggedChecked(value and true or false)
            end
        end
    },
    optimiseConnectionStability       = {
        value = true,
        action = function(value)
            if g_game and g_game.setConnectionStabilityOptimisation then
                g_game.setConnectionStabilityOptimisation(value and true or false)
            elseif g_game and g_game.setPingDelay then
                -- Fallback before C++ rebuild: keep-alive ping interval only.
                g_game.setPingDelay(value and 1000 or 5000)
                if g_game.setNewPingDelay then
                    g_game.setNewPingDelay(value and 250 or 2000)
                end
            end
        end
    },
    quickLogin                        = {
        value = true,
        action = function()
            if type(applyAsyncTextureLoading) == 'function' then
                applyAsyncTextureLoading()
            elseif modules.client_options and modules.client_options.applyAsyncTextureLoading then
                modules.client_options.applyAsyncTextureLoading()
            end
        end
    },
    -- Unchecked (default): hold Ctrl to move the full stack.
    -- Checked: move the full stack without holding Ctrl.
    moveStack                         = false,
    -- Allow mini-windows to float over the game area instead of dock-only.
    freeWindowPlacement               = {
        value = true,
        action = function(value)
            if not value and UIMiniWindow and UIMiniWindow.dockAllFloating then
                UIMiniWindow.dockAllFloating()
            end
        end
    },
    useDefaultKeyboardDelay           = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            local delay = value and 250 or (options.keyboardDelay and options.keyboardDelay.value or 120)
            if type(applyKeyboardDelay) == 'function' then
                applyKeyboardDelay(delay)
            elseif modules.game_interface and modules.game_interface.getRootPanel then
                local panel = modules.game_interface.getRootPanel()
                if panel then
                    panel:setAutoRepeatDelay(delay)
                end
            end
            local delayWidget = panels.generalPanel and panels.generalPanel:recursiveGetChildById('keyboardDelay')
            if delayWidget then
                -- Keep the label enabled so $disabled does not override text color.
                local valueBar = delayWidget:recursiveGetChildById('valueBar')
                if valueBar then
                    valueBar:setEnabled(not value)
                end
                delayWidget:setEnabled(true)
                delayWidget:setOpacity(1.0)
                delayWidget:setColor(modules.client_options.getKeyboardDelayTextColor(delay, value))
            end
        end
    },
    keyboardDelay                     = {
        value = 120,
        action = function(value, options, controller, panels, extraWidgets)
            panels.generalPanel:recursiveGetChildById('keyboardDelay'):setText(
                tr('Keyboard Delay: %s ms', value))
            local delayWidget = panels.generalPanel:recursiveGetChildById('keyboardDelay')
            if delayWidget then
                local useDefault = options.useDefaultKeyboardDelay and options.useDefaultKeyboardDelay.value
                delayWidget:setColor(modules.client_options.getKeyboardDelayTextColor(value, useDefault))
            end
            if options.useDefaultKeyboardDelay and options.useDefaultKeyboardDelay.value then
                return
            end
            if type(applyKeyboardDelay) == 'function' then
                applyKeyboardDelay(value)
            elseif modules.game_interface and modules.game_interface.getRootPanel then
                local panel = modules.game_interface.getRootPanel()
                if panel then
                    panel:setAutoRepeatDelay(value)
                end
            end
        end
    },
    turnModifierCtrl                  = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            -- Rebind after option.value is updated by setOption.
            scheduleEvent(function()
                if type(rebindTurnKeys) == 'function' then
                    rebindTurnKeys()
                end
            end, 1)
        end
    },
    turnModifierShift                 = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            scheduleEvent(function()
                if type(rebindTurnKeys) == 'function' then
                    rebindTurnKeys()
                end
            end, 1)
        end
    },
    turnModifierAlt                   = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            scheduleEvent(function()
                if type(rebindTurnKeys) == 'function' then
                    rebindTurnKeys()
                end
            end, 1)
        end
    },
    showStatusMessagesInConsole       = true,
    showEventMessagesInConsole        = true,
    showInfoMessagesInConsole         = true,
    showTimestampsInConsole           = true,
    showLevelsInConsole               = true,
    showPrivateMessagesInConsole      = true,
    showOthersStatusMessagesInConsole = true,
    showPrivateMessagesOnScreen       = {
        value = true
    },
    showLootMessagesOnScreen          = {
        value = true
    },
    showMessages                      = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_options and modules.client_options.applyShowMessagesCascade then
                modules.client_options.applyShowMessagesCascade(value)
            end
        end
    },
    potionSoundEffect                 = {
        value = true
    },
    showSpells                        = {
        value = true
    },
    spellsOthers                      = {
        value = true
    },
    showHotkeyMessagesInConsole       = {
        value = true
    },
    showBoostedMessagesInConsole      = {
        value = true
    },
    trainingProgress                  = {
        value = true
    },
    storeNotification                 = {
        value = true
    },
    lootHighlight                     = {
        value = true,
        action = function()
            if g_game.resetLootHighlightVisibilityCache then
                g_game.resetLootHighlightVisibilityCache()
            end
        end
    },
    combatFrames                      = {
        value = true
    },
    pvpFrames                         = {
        value = true
    },
    markTargetVisually                = {
        value = 1,
        action = function(value, options, controller, panels, extraWidgets)
            local index = tonumber(value) or 1
            if index < 1 then index = 1 end
            if index > 4 then index = 4 end
            local box = panels.interfaceGameWindow and panels.interfaceGameWindow:recursiveGetChildById('markTargetVisually')
            if box and box.setCurrentIndex then
                box:setCurrentIndex(index, true)
            end
            if modules.game_battle and modules.game_battle.refreshTargetMark then
                modules.game_battle.refreshTargetMark()
            end
        end
    },
    enableChatHistory                 = true,
    showHighlightedUnderline          = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            local settings = g_settings.getNode('game_console') or {}
            settings.showHighlightedUnderline = value
            g_settings.setNode('game_console', settings)
            if modules and modules.game_console and modules.game_console.setShowHighlightedUnderline then
                modules.game_console.setShowHighlightedUnderline(value)
            end
        end
    },
    showOutfitsOnList                 = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            CharacterList.updateCharactersAppearances(value)
        end
    },
    openMinimized                     = false,
    backgroundFrameRate               = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            local text, v = value, value
            if value <= 0 or value >= 501 then
                text = 'max'
                v = 0
            end

            panels.graphicsPanel:recursiveGetChildById('backgroundFrameRate'):setText(tr('Game framerate limit: %s', text))

            -- VSync already paces rendering; do not fight it with an unlimited software loop.
            if options.vsync and options.vsync.value then
                g_app.setMaxFps(0)
                return
            end

            g_app.setMaxFps(v)
        end
    },
    -- Kept only so g_sounds.setAudioEnabled has a persisted default at client startup;
    -- muting/unmuting at runtime is handled by the master volume slider (see soundMaster below).
    enableAudio                       = true,
    enableLights                      = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setDrawLights(value and options.ambientLight.value < 100)
            panels.graphicsEffectsPanel:recursiveGetChildById('ambientLight'):setEnabled(value)
        end
    },
    limitVisibleDimension             = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setLimitVisibleDimension(value)
        end
    },
    floatingEffect                    = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            g_map.setFloatingEffect(value)
        end
    },
    ambientLight                      = {
        value = 0,
        action = function(value, options, controller, panels, extraWidgets)
            panels.graphicsEffectsPanel:recursiveGetChildById('ambientLight'):setText(string.format(
                'Ambient light: %s%%', value))
            panels.gameMapPanel:setMinimumAmbientLight(value / 100)
            panels.gameMapPanel:setDrawLights(options.enableLights.value)
        end
    },
    ownHUDCharacter                   = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            local hud = panels.interfaceHUD
            local children = { 'showOwnBars', 'showOwnName', 'showOwnHealth', 'showOwnMana', 'displayHarmony' }
            if hud then
                for _, id in ipairs(children) do
                    local w = hud:recursiveGetChildById(id)
                    if w then
                        w:setEnabled(value)
                    end
                end
            end
            if modules.client_options and modules.client_options.applyOwnHUD then
                modules.client_options.applyOwnHUD(options, panels)
            end
        end
    },
    showOwnBars                       = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_options and modules.client_options.applyOwnHUD then
                modules.client_options.applyOwnHUD(options, panels)
            end
        end
    },
    showOwnName                       = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_options and modules.client_options.applyOwnHUD then
                modules.client_options.applyOwnHUD(options, panels)
            end
        end
    },
    showOwnHealth                     = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_options and modules.client_options.applyOwnHUD then
                modules.client_options.applyOwnHUD(options, panels)
            end
        end
    },
    showOwnMana                       = {
        value = (function()
            if g_settings.exists('showOwnMana') then
                return g_settings.getBoolean('showOwnMana')
            end
            if g_settings.exists('displayMana') then
                return g_settings.getBoolean('displayMana')
            end
            return true
        end)(),
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_options and modules.client_options.applyOwnHUD then
                modules.client_options.applyOwnHUD(options, panels)
            end
            if g_gameConfig.isDrawingInformationByWidget() then
                modules.game_creatureinformation.toggleInformation()
            end
        end
    },
    otherHUDCreatures                 = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            local hud = panels.interfaceHUD
            local children = { 'displayNames', 'displayHealth', 'displayOtherMana' }
            if hud then
                for _, id in ipairs(children) do
                    local w = hud:recursiveGetChildById(id)
                    if w then
                        w:setEnabled(value)
                    end
                end
            end
            if modules.client_options and modules.client_options.applyOtherHUD then
                modules.client_options.applyOtherHUD(options, panels)
            end
        end
    },
    displayNames                      = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_options and modules.client_options.applyOtherHUD then
                modules.client_options.applyOtherHUD(options, panels)
            else
                panels.gameMapPanel:setDrawNames(value)
            end

            if g_gameConfig.isDrawingInformationByWidget() then
                modules.game_creatureinformation.toggleInformation()
            end
        end
    },
    displayHealth                     = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_options and modules.client_options.applyOtherHUD then
                modules.client_options.applyOtherHUD(options, panels)
            else
                panels.gameMapPanel:setDrawHealthBars(value)
            end

            if g_gameConfig.isDrawingInformationByWidget() then
                modules.game_creatureinformation.toggleInformation()
            end
        end
    },
    displayOtherMana                  = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_options and modules.client_options.applyOtherHUD then
                modules.client_options.applyOtherHUD(options, panels)
            elseif panels.gameMapPanel.setDrawPartyManaBar then
                panels.gameMapPanel:setDrawPartyManaBar(value)
            end

            if g_gameConfig.isDrawingInformationByWidget() then
                modules.game_creatureinformation.toggleInformation()
            end
        end
    },
    displayMana                       = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            -- Legacy key: keep in sync with showOwnMana / own HUD.
            if options.showOwnMana then
                options.showOwnMana.value = value
            end
            if modules.client_options and modules.client_options.applyOwnHUD then
                modules.client_options.applyOwnHUD(options, panels)
            else
                panels.gameMapPanel:setDrawManaBar(value)
            end

            if g_gameConfig.isDrawingInformationByWidget() then
                modules.game_creatureinformation.toggleInformation()
            end
        end
    },
    displayHarmony                     = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            g_settings.set('displayHarmony', value)
            if options.harmonyCheckBox then
                options.harmonyCheckBox.value = value
                local hud = panels.interfaceHUD
                local harmonyBox = hud and hud:recursiveGetChildById('harmonyCheckBox')
                if harmonyBox and harmonyBox:isChecked() ~= value then
                    harmonyBox:setChecked(value)
                end
            end
            if modules.game_healthcircle then
                modules.game_healthcircle.setHarmonyCircle(value)
            end
            if modules.game_interface and modules.game_interface.StatsBar then
                modules.game_interface.StatsBar.setHarmonyVisible(value)
            end
            if modules.client_options and modules.client_options.applyOwnHUD then
                modules.client_options.applyOwnHUD(options, panels)
            else
                panels.gameMapPanel:setDrawOwnHarmonyBar(value)
            end
        end
    },
    showHealthManaCircle              = {
        value = not g_settings.getBoolean('healthcircle_hpcircle') and not g_settings.getBoolean('healthcircle_mpcircle'),
        action = function(value, options, controller, panels, extraWidgets)
            -- Convenience master: toggles both health and mana arcs together.
            modules.client_options.setOption('healthCheckBox', value and true or false, true)
            modules.client_options.setOption('manaCheckBox', value and true or false, true)
        end
    },
    healthCheckBox                    = {
        value = not g_settings.getBoolean('healthcircle_hpcircle'),
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_healthcircle then
                modules.game_healthcircle.setHealthCircle(value)
            end
            if options.showHealthManaCircle and options.manaCheckBox then
                local bothOn = value and options.manaCheckBox.value
                options.showHealthManaCircle.value = bothOn
                g_settings.set('showHealthManaCircle', bothOn)
                local hud = panels.interfaceHUD
                local master = hud and hud:recursiveGetChildById('showHealthManaCircle')
                if master then
                    master:setChecked(bothOn)
                end
            end
        end
    },
    manaCheckBox                      = {
        value = not g_settings.getBoolean('healthcircle_mpcircle'),
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_healthcircle then
                modules.game_healthcircle.setManaCircle(value)
            end
            if options.showHealthManaCircle and options.healthCheckBox then
                local bothOn = options.healthCheckBox.value and value
                options.showHealthManaCircle.value = bothOn
                g_settings.set('showHealthManaCircle', bothOn)
                local hud = panels.interfaceHUD
                local master = hud and hud:recursiveGetChildById('showHealthManaCircle')
                if master then
                    master:setChecked(bothOn)
                end
            end
        end
    },
    harmonyCheckBox                   = {
        value = (function()
            if g_settings.exists('displayHarmony') then
                return g_settings.getBoolean('displayHarmony')
            end
            if g_settings.exists('healthcircle_harmony') then
                return g_settings.getBoolean('healthcircle_harmony')
            end
            return true
        end)(),
        action = function(value, options, controller, panels, extraWidgets)
            modules.client_options.setOption('displayHarmony', value, true)
        end
    },
    experienceCheckBox                = {
        value = g_settings.getBoolean('healthcircle_expcircle'),
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_healthcircle then
                modules.game_healthcircle.setExpCircle(value)
            end
        end
    },
    skillCheckBox                     = {
        value = g_settings.getBoolean('healthcircle_skillcircle'),
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_healthcircle then
                modules.game_healthcircle.setSkillCircle(value)
            end
        end
    },
    sizeBox                           = {
        value = (function()
            if g_settings.exists('sizeBox') then
                local v = g_settings.getNumber('sizeBox')
                if v >= 1 and v <= 3 then
                    return v
                end
            end
            if g_settings.exists('healthcircle_style') then
                return math.max(1, math.min(3, g_settings.getNumber('healthcircle_style') + 1))
            end
            return 2
        end)(),
        action = function(value, options, controller, panels, extraWidgets)
            local index = tonumber(value) or 2
            if index < 1 then index = 1 end
            if index > 3 then index = 3 end
            if modules.game_healthcircle and modules.game_healthcircle.setArcStyle then
                modules.game_healthcircle.setArcStyle(index - 1)
            end
            local hud = panels.interfaceHUD
            local box = hud and hud:recursiveGetChildById('sizeBox')
            if box then
                box:setCurrentOptionByData(index, true)
            end
        end
    },
    displayText                       = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.setDrawTexts(value)
        end
    },
    walkTurnDelay                     = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.generalPanel:recursiveGetChildById('walkTurnDelay'):setText(
                tr('Walk delay after turn: %s ms', value))
        end
    },
    walkFirstStepDelay                = {
        value = 80,
        action = function(value, options, controller, panels, extraWidgets)
            panels.generalPanel:recursiveGetChildById('walkFirstStepDelay'):setText(
                tr('Walk delay after first step: %s ms', value))
        end
    },
    walkCtrlTurnDelay                 = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.generalPanel:recursiveGetChildById('walkCtrlTurnDelay'):setText(
                tr('Walk delay after ctrl turn: %s ms', value))
        end
    },
    walkTeleportDelay                 = {
        value = 200,
        action = function(value, options, controller, panels, extraWidgets)
            panels.generalPanel:recursiveGetChildById('walkTeleportDelay'):setText(
                tr('Walk delay after teleport: %s ms', value))
        end
    },
    walkStairsDelay                   = {
        value = 200,
        action = function(value, options, controller, panels, extraWidgets)
            panels.generalPanel:recursiveGetChildById('walkStairsDelay'):setText(
                tr('Walk delay after floor change: %s ms', value))
        end
    },
    crosshair                         = {
        value = 'default',
        action = function(value, options, controller, panels, extraWidgets)
            local texture = value and value ~= 'disabled' and '/images/game/crosshair/' .. value or nil
            panels.gameMapPanel:setCrosshairTexture(texture)
            panels.interface:recursiveGetChildById('crosshair'):setCurrentOptionByData(value, true)
        end
    },
    nativeCursor = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if value then
                -- Disable animated cursor when native cursor is enabled
                if options.showAnimatedCursor.value then
                    options.showAnimatedCursor.value = false
                    g_settings.set('showAnimatedCursor', false)
                    panels.gameMapPanel:setCursorAnimations(false)
                    -- Update the UI checkbox
                    local widget = panels.interface:recursiveGetChildById('showAnimatedCursor')
                    if widget then
                        widget:setChecked(false)
                    end
                end
                -- Set native cursor mode flag
                g_mouse.setUseNativeCursor(true)
                -- Push cursor to mark as changed (prevents game from overriding)
                g_mouse.pushCursor('window')
                -- Then restore to native Windows cursor
                g_window.restoreMouseCursor()
            else
                g_mouse.setUseNativeCursor(false)
                g_mouse.popCursor('window')
            end
        end
    },
    enableHighlightMouseTarget        = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setDrawHighlightTarget(value)
        end
    },
    showAnimatedCursor = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if value then
                -- Disable native cursor when animated cursor is enabled
                if options.nativeCursor.value then
                    options.nativeCursor.value = false
                    g_settings.set('nativeCursor', false)
                    g_mouse.popCursor('window')
                    -- Update the UI checkbox
                    local widget = panels.interface:recursiveGetChildById('nativeCursor')
                    if widget then
                        widget:setChecked(false)
                    end
                end
            end
            panels.gameMapPanel:setCursorAnimations(value)
        end
    },
    showDragIcon        = {
        value = true,
    },
    antialiasingMode                  = {
        value = 2, -- Smooth Retro
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setAntiAliasingMode(value)
            panels.graphicsPanel:recursiveGetChildById('antialiasingMode'):setCurrentOptionByData(value, true)
        end
    },
    graphicsEngine                    = {
        -- 0 = auto, 1 = DirectX 12 (UI label), 2 = OpenGL, 3 = Vulkan
        -- Persistencia real en config.ini: solo "gl" o "vulkan" (3).
        value = 0,
        action = function(value, options, controller, panels, extraWidgets)
            if not panels or not panels.graphicsPanel then
                return
            end

            local combo = panels.graphicsPanel:recursiveGetChildById('graphicsEngine')
            if combo then
                combo:setCurrentOptionByData(value, true)
            end

            if modules.client_options and modules.client_options.updateGraphicsEngineHelpTooltip then
                modules.client_options.updateGraphicsEngineHelpTooltip(panels, value)
            end
        end
    },
    hdGraphics                        = {
        value = false,
        action = applyHdGraphics
    },
    hdScale                           = {
        value = 2,
        action = applyHdGraphics
    },
    shadowFloorIntensity              = {
        value = 30,
        action = function(value, options, controller, panels, extraWidgets)
            panels.graphicsEffectsPanel:recursiveGetChildById('shadowFloorIntensity'):setText(string.format(
                'Shadow floor Intensity: %s%%', value))
            panels.gameMapPanel:setShadowFloorIntensity(1 - (value / 100))
        end
    },
    optimizeFps                       = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.optimize(value)
        end
    },
    forceEffectOptimization           = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.forceEffectOptimization(value)
        end
    },
    drawEffectOnTop                   = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.setDrawEffectOnTop(value)
        end
    },
    floorViewMode                     = {
        value = 1,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setFloorViewMode(value)
            panels.graphicsEffectsPanel:recursiveGetChildById('floorViewMode'):setCurrentOptionByData(value, true)

            local fadeMode = value == 1
            panels.graphicsEffectsPanel:recursiveGetChildById('floorFading'):setEnabled(fadeMode)
        end
    },
    floorFading                       = {
        value = 500,
        action = function(value, options, controller, panels, extraWidgets)
            panels.graphicsEffectsPanel:recursiveGetChildById('floorFading'):setText(string.format('Floor Fading: %s ms',
                value))
            panels.gameMapPanel:setFloorFading(tonumber(value))
        end
    },
    asyncTxtLoading                   = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if g_game.isUsingProtobuf() then
                value = true
                options.asyncTxtLoading.value = true
            elseif g_app.isEncrypted() then
                local asyncWidget = panels.graphicsPanel:recursiveGetChildById('asyncTxtLoading')
                if asyncWidget then
                    asyncWidget:setEnabled(false)
                    asyncWidget:setChecked(false)
                end
                options.asyncTxtLoading.value = false
            end

            if type(applyAsyncTextureLoading) == 'function' then
                applyAsyncTextureLoading()
            elseif modules.client_options and modules.client_options.applyAsyncTextureLoading then
                modules.client_options.applyAsyncTextureLoading()
            else
                g_app.setLoadingAsyncTexture(value)
            end
        end
    },
    hudScale                          = {
        event = nil,
        value = g_platform.isMobile() and 2 or 0,
        action = function(value, options, controller, panels, extraWidgets)
            value = value / 2

            if options.hudScale.event ~= nil then
                removeEvent(options.hudScale.event)
            end

            options.hudScale.event = scheduleEvent(function()
                g_app.setHUDScale(math.max(value + 0.5, 1))
                options.hudScale.event = nil
            end, 250)

            local hudWidget = panels.interfaceHUD:recursiveGetChildById('hudScale')
            hudWidget:setText(string.format('HUD Scale: %sx', math.max(value + 0.5, 1)))
        end
    },
    creatureInformationScale          = {
        value = g_platform.isMobile() and 2 or 0,
        action = function(value, options, controller, panels, extraWidgets)
            if value == 0 then
                value = g_window.getDisplayDensity() - 0.5
            else
                value = value / 2
            end
            g_app.setCreatureInformationScale(math.max(value + 0.5, 1))
            panels.interfaceHUD:recursiveGetChildById('creatureInformationScale'):setText(string.format(
                'Creature Information Scale: %sx', math.max(value + 0.5, 1)))
        end
    },
    staticTextScale                   = {
        value = g_platform.isMobile() and 2 or 0,
        action = function(value, options, controller, panels, extraWidgets)
            if value == 0 then
                value = g_window.getDisplayDensity() - 0.5
            else
                value = value / 2
            end
            g_app.setStaticTextScale(math.max(value + 0.5, 1))
            panels.interfaceHUD:recursiveGetChildById('staticTextScale'):setText(string.format('Message Scale: %sx',
                math.max(value + 0.5, 1)))
        end
    },
    animatedTextScale                 = {
        value = g_platform.isMobile() and 2 or 0,
        action = function(value, options, controller, panels, extraWidgets)
            if value == 0 then
                value = g_window.getDisplayDensity() - 0.5
            else
                value = value / 2
            end
            g_app.setAnimatedTextScale(math.max(value + 0.5, 1))
            panels.interfaceHUD:recursiveGetChildById('animatedTextScale'):setText(
                tr('Animated Message Scale: %sx', math.max(value + 0.5, 1)))
        end
    },
    conditionIconSize                 = {
        value = 2,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_healthcircle and modules.game_healthcircle.ConditionsHUD then
                modules.game_healthcircle.ConditionsHUD.setIconSize(value)
            end
            local labels = {[1] = 'Small', [2] = 'Medium', [3] = 'Large'}
            panels.interfaceHUD:recursiveGetChildById('conditionIconSize'):setText(
                tr('Condition Icon Size: %s', labels[value] or 'Medium'))
        end
    },
    showConditionInfo                 = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            -- Pass the new value explicitly: setOption updates option.value AFTER this action.
            if modules.game_healthcircle and modules.game_healthcircle.StatusIconBar then
                modules.game_healthcircle.StatusIconBar.refreshIcons(value)
            end
        end
    },
    showLeftExtraPanel                = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_interface.setExtraPanelsFromOption then
                modules.game_interface.setExtraPanelsFromOption('left', value)
            else
                modules.game_interface.getLeftExtraPanel():setOn(value)
            end
            if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
                addEvent(function()
                    modules.game_actionbar.updateVisibleWidgetsExternal()
                end)
            end
        end
    },
    showLeftPanel                     = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            modules.game_interface.getLeftPanel():setOn(value)
            if modules.game_interface.scheduleSidebarLayoutUpdate then
                modules.game_interface.scheduleSidebarLayoutUpdate()
            end
            if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
                addEvent(function()
                    modules.game_actionbar.updateVisibleWidgetsExternal()
                end)
            end
        end
    },
    showRightExtraPanel               = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_interface.setExtraPanelsFromOption then
                modules.game_interface.setExtraPanelsFromOption('right', value)
            else
                modules.game_interface.getRightExtraPanel():setOn(value)
            end
            if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
                addEvent(function()
                    modules.game_actionbar.updateVisibleWidgetsExternal()
                end)
            end
        end
    },
    showSpellGroupCooldowns           = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            modules.game_cooldown.setSpellGroupCooldownsVisible(value)
        end
    },
    dontStretchShrink                 = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            addEvent(function()
                modules.game_interface.updateStretchShrink()
            end)
        end
    },
    setEffectAlphaScroll              = {
        -- Removed from Effects UI; keep full opacity (Own Spell Effects replaces it).
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            g_client.setEffectAlpha(1)
        end
    },
    setMissileAlphaScroll             = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            if value < 10 then value = 10 end
            if g_client and g_client.setMissileAlpha then
                g_client.setMissileAlpha(value / 100)
            end
            local panel = panels and panels.graphicsEffectsPanel
            local widget = panel and panel:recursiveGetChildById('setMissileAlphaScroll')
            if widget then
                widget:setText(tr('Opacity Missile: %s%%', value))
            end
        end
    },
    setOwnSpellEffectAlphaScroll = {
        value = 90,
        action = function(value, options, controller, panels, extraWidgets)
            if value < 10 then value = 10 end
            if g_client and g_client.setOwnSpellEffectAlpha then
                g_client.setOwnSpellEffectAlpha(value / 100)
            end
            local panel = panels and panels.graphicsEffectsPanel
            local widget = panel and panel:recursiveGetChildById('setOwnSpellEffectAlphaScroll')
            if widget then
                widget:setText(tr('Own Spell Effects: %s%%', value))
            end
        end
    },
    setOtherPlayerSpellEffectAlphaScroll = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            if value < 10 then value = 10 end
            if g_client and g_client.setOtherPlayerSpellEffectAlpha then
                g_client.setOtherPlayerSpellEffectAlpha(value / 100)
            end
            local panel = panels and panels.graphicsEffectsPanel
            local widget = panel and panel:recursiveGetChildById('setOtherPlayerSpellEffectAlphaScroll')
            if widget then
                widget:setText(tr("Other Players' Effects: %s%%", value))
            end
        end
    },
    setCreatureSpellEffectAlphaScroll = {
        value = 60,
        action = function(value, options, controller, panels, extraWidgets)
            if value < 10 then value = 10 end
            if g_client and g_client.setCreatureSpellEffectAlpha then
                g_client.setCreatureSpellEffectAlpha(value / 100)
            end
            local panel = panels and panels.graphicsEffectsPanel
            local widget = panel and panel:recursiveGetChildById('setCreatureSpellEffectAlphaScroll')
            if widget then
                widget:setText(tr('Creature Spell Effects: %s%%', value))
            end
        end
    },
    setBossAreaCreatureEffectAlphaScroll = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            if value < 10 then value = 10 end
            if g_client and g_client.setBossAreaCreatureEffectAlpha then
                g_client.setBossAreaCreatureEffectAlpha(value / 100)
            end
            local panel = panels and panels.graphicsEffectsPanel
            local widget = panel and panel:recursiveGetChildById('setBossAreaCreatureEffectAlphaScroll')
            if widget then
                widget:setText(tr('Boss Area Creature Spell Effects: %s%%', value))
            end
        end
    },
    distFromCenScrollbar              = {
        value = (function()
            if g_settings.exists('distFromCenScrollbar') then
                return g_settings.getNumber('distFromCenScrollbar')
            end
            if g_settings.exists('healthcircle_distfromcenter') then
                return g_settings.getNumber('healthcircle_distfromcenter')
            end
            return 0
        end)(),
        action = function(value, options, controller, panels, extraWidgets)
            local hud = panels.interfaceHUD
            local bar = hud and hud:recursiveGetChildById('distFromCenScrollbar')
            if bar then
                bar:setText(tr('Distance: %s', value))
            end
            if modules.game_healthcircle then
                modules.game_healthcircle.setDistanceFromCenter(value)
            end
        end
    },
    opacityScrollbar                  = {
        value = (function()
            if g_settings.exists('opacityScrollbar') then
                return g_settings.getNumber('opacityScrollbar')
            end
            if g_settings.exists('healthcircle_opacity') then
                return math.floor(g_settings.getNumber('healthcircle_opacity') * 100)
            end
            return 35
        end)(),
        action = function(value, options, controller, panels, extraWidgets)
            local hud = panels.interfaceHUD
            local bar = hud and hud:recursiveGetChildById('opacityScrollbar')
            if bar then
                bar:setText(tr('Opacity: %s', value / 100))
            end
            if modules.game_healthcircle then
                modules.game_healthcircle.setCircleOpacity(value / 100)
            end
        end
    },
    profile                           = {
        value = 1,
    },
    rightJoystick                     = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if not g_platform.isMobile() then return end
            if value == true then
                modules.game_shortcuts.getPanel():breakAnchors()
                modules.game_shortcuts.getPanel():addAnchor(AnchorBottom, "parent", AnchorBottom)
                modules.game_shortcuts.getPanel():addAnchor(AnchorLeft, "parent", AnchorLeft)

                modules.game_joystick.getPanel():breakAnchors()
                modules.game_joystick.getPanel():addAnchor(AnchorBottom, "parent", AnchorBottom)
                modules.game_joystick.getPanel():addAnchor(AnchorRight, "parent", AnchorRight)
            else
                modules.game_joystick.getPanel():breakAnchors()
                modules.game_joystick.getPanel():addAnchor(AnchorBottom, "parent", AnchorBottom)
                modules.game_joystick.getPanel():addAnchor(AnchorLeft, "parent", AnchorLeft)

                modules.game_shortcuts.getPanel():breakAnchors()
                modules.game_shortcuts.getPanel():addAnchor(AnchorBottom, "parent", AnchorBottom)
                modules.game_shortcuts.getPanel():addAnchor(AnchorRight, "parent", AnchorRight)
            end
        end
    },
    showExpiryInInvetory              = {
        value = true,
        event = nil,
        action = function(value, options, controller, panels, extraWidgets)
            if options.showExpiryInInvetory.event ~= nil then
                removeEvent(options.showExpiryInInvetory.event)
            end
            options.showExpiryInInvetory.event = scheduleEvent(function()
                if modules.game_inventory and modules.game_inventory.reloadInventory then
                    modules.game_inventory.reloadInventory()
                end
                options.showExpiryInInvetory.event = nil
            end, 100)
        end
    },
    showBlessingInventoryHighlight    = {
        value = false,
        action = function()
            if modules.game_inventory and modules.game_inventory.refreshBlessingInventoryHighlight then
                modules.game_inventory.refreshBlessingInventoryHighlight()
            end
        end
    },
    showExpiryInContainers            = {
        value = true,
        event = nil,
        action = function(value, options, controller, panels, extraWidgets)
            if options.showExpiryInContainers.event ~= nil then
                removeEvent(options.showExpiryInContainers.event)
            end
            options.showExpiryInContainers.event = scheduleEvent(function()
                modules.game_containers.reloadContainers()
                options.showExpiryInContainers.event = nil
            end, 100)
        end
    },
    showExpiryOnUnusedItems           = true,
    framesRarity                      = {
        value = 'frames',
        event = nil,
        action = function(value, options, controller, panels, extraWidgets)
            local newValue = value
            if newValue == 'None' then
                newValue = nil
            end
            panels.interface:recursiveGetChildById('frames'):setCurrentOptionByData(newValue, true)
            if ItemsDatabase and ItemsDatabase.refreshAllItemRarity then
                ItemsDatabase.refreshAllItemRarity()
            end
            if options.framesRarity.event ~= nil then
                removeEvent(options.framesRarity.event)
            end
            options.framesRarity.event = scheduleEvent(function()
                modules.game_containers.reloadContainers()
                options.framesRarity.event = nil
            end, 100)
        end
    },
    autoSwitchPreset                  = {
        value = false,
        action = function(value, options, controller, panels)
            -- Both hotkey pages expose this setting. Synchronize them after
            -- setOption stores the new value to avoid recursive change events.
            scheduleEvent(function()
                for _, panel in ipairs({ panels.keybindsPanel, panels.customHotkeys }) do
                    if panel and panel.presets then
                        local widget = panel.presets.autoSwitchPreset
                        if widget and widget:isChecked() ~= value then
                            widget:setChecked(value)
                        end
                    end
                end
            end)
        end
    },
    listKeybindsPanel                 = {
        action = function(value, options, controller, panels, extraWidgets)
            listKeybindsComboBox(value)
        end
    },
    -- Sound routing is handled by C++ SoundManager (protocol + filters).
     battleSoundOwnBattlesubChannelsSpells              = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            local panel = panels.battleSoundsPanel:recursiveGetChildById("panelOwnBattleSubChannels")
            if value then
                panel:enable()
                if ownBattleSubChannelsSaved then
                    setOption('battleSoundOwnBattleSubChannelsAttack', ownBattleSubChannelsSaved.attack, true)
                    setOption('battleSoundOwnBattleSoundSubChannelsHealing', ownBattleSubChannelsSaved.healing, true)
                    setOption('battleSoundOwnBattleSoundSubChannelsSupport', ownBattleSubChannelsSaved.support, true)
                    ownBattleSubChannelsSaved = nil
                end
            else
                ownBattleSubChannelsSaved = {
                    attack = getOption('battleSoundOwnBattleSubChannelsAttack'),
                    healing = getOption('battleSoundOwnBattleSoundSubChannelsHealing'),
                    support = getOption('battleSoundOwnBattleSoundSubChannelsSupport')
                }
                setOption('battleSoundOwnBattleSubChannelsAttack', false, true)
                setOption('battleSoundOwnBattleSoundSubChannelsHealing', false, true)
                setOption('battleSoundOwnBattleSoundSubChannelsSupport', false, true)
                panel:disable()
            end
        end
    },
    battleSoundOwnBattleSubChannelsAttack = true,
    battleSoundOwnBattleSoundSubChannelsHealing = true,
    battleSoundOwnBattleSoundSubChannelsSupport = true,
    battleSoundOwnBattleSoundSubChannelsWeapons = true,
    battleSoundOtherPlayersSubChannelsSpells              = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            local panel = panels.battleSoundsPanel:recursiveGetChildById("panelOtherPlayersSubChannels")
            if value then
                panel:enable()
                if otherPlayersSubChannelsSaved then
                    setOption('battleSoundOtherPlayersSubChannelsAttack', otherPlayersSubChannelsSaved.attack, true)
                    setOption('battleSoundOtherPlayersSubChannelsHealing', otherPlayersSubChannelsSaved.healing, true)
                    setOption('battleSoundOtherPlayersSubChannelsSupport', otherPlayersSubChannelsSaved.support, true)
                    otherPlayersSubChannelsSaved = nil
                end
            else
                otherPlayersSubChannelsSaved = {
                    attack = getOption('battleSoundOtherPlayersSubChannelsAttack'),
                    healing = getOption('battleSoundOtherPlayersSubChannelsHealing'),
                    support = getOption('battleSoundOtherPlayersSubChannelsSupport')
                }
                setOption('battleSoundOtherPlayersSubChannelsAttack', false, true)
                setOption('battleSoundOtherPlayersSubChannelsHealing', false, true)
                setOption('battleSoundOtherPlayersSubChannelsSupport', false, true)
                panel:disable()
            end
        end
    },
    battleSoundOtherPlayersSubChannelsAttack = true,
    battleSoundOtherPlayersSubChannelsHealing = true,
    battleSoundOtherPlayersSubChannelsSupport = true,
    battleSoundOtherPlayersSubChannelsWeapons = true,
    battleSoundCreatureSubChannelsNoises = true,
    battleSoundCreatureSubChannelsNoisesDeath = true,
    battleSoundCreatureSubChannelsAttacksAndSpells = true,
    soundAnthem = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client and modules.client.reloadMusic then
                modules.client.reloadMusic()
            end
        end
    },
    soundFoodAndBeverages = true,
    soundMoveItem = true,
    soundUIsubChannelsInteractions = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if not g_sounds then
                return
            end

            local uiChannel = g_sounds.getChannel(SoundChannels.SoundUI)
            if not uiChannel then
                return
            end

            uiChannel:setEnabled(value)
        end
    },
    soundUIsubChannelsJoinLeaveParty = true,
    soundUIsubChannelsVipLoginLogout = true,
    soundNotificationUIInteractions = true,
    soundNotificationConsoleMessages = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            local panel = panels.iuSoundPanel:recursiveGetChildById("soundNotification")
            if not panel then
                return
            end

            if value then
                panel:enable()
                if consoleMessagesSubChannelsSaved then
                    setOption('soundNotificationsubChannelsParty', consoleMessagesSubChannelsSaved.party, true)
                    setOption('soundNotificationsubChannelsGuild', consoleMessagesSubChannelsSaved.guild, true)
                    setOption('soundNotificationsubChannelsLocalChat', consoleMessagesSubChannelsSaved.localChat, true)
                    setOption('soundNotificationsubChannelsPrivateMessages', consoleMessagesSubChannelsSaved.privateMessages, true)
                    setOption('soundNotificationsubChannelsNPC', consoleMessagesSubChannelsSaved.npc, true)
                    setOption('soundNotificationsubChannelsGlobal', consoleMessagesSubChannelsSaved.global, true)
                    setOption('soundNotificationsubChannelsTeamFinder', consoleMessagesSubChannelsSaved.teamFinder, true)
                    setOption('soundNotificationsubChannelsRaidAnnouncements', consoleMessagesSubChannelsSaved.raidAnnouncements, true)
                    setOption('soundNotificationsubChannelsSystemAnnouncements', consoleMessagesSubChannelsSaved.systemAnnouncements, true)
                    consoleMessagesSubChannelsSaved = nil
                end
            else
                consoleMessagesSubChannelsSaved = {
                    party = getOption('soundNotificationsubChannelsParty'),
                    guild = getOption('soundNotificationsubChannelsGuild'),
                    localChat = getOption('soundNotificationsubChannelsLocalChat'),
                    privateMessages = getOption('soundNotificationsubChannelsPrivateMessages'),
                    npc = getOption('soundNotificationsubChannelsNPC'),
                    global = getOption('soundNotificationsubChannelsGlobal'),
                    teamFinder = getOption('soundNotificationsubChannelsTeamFinder'),
                    raidAnnouncements = getOption('soundNotificationsubChannelsRaidAnnouncements'),
                    systemAnnouncements = getOption('soundNotificationsubChannelsSystemAnnouncements')
                }
                setOption('soundNotificationsubChannelsParty', false, true)
                setOption('soundNotificationsubChannelsGuild', false, true)
                setOption('soundNotificationsubChannelsLocalChat', false, true)
                setOption('soundNotificationsubChannelsPrivateMessages', false, true)
                setOption('soundNotificationsubChannelsNPC', false, true)
                setOption('soundNotificationsubChannelsGlobal', false, true)
                setOption('soundNotificationsubChannelsTeamFinder', false, true)
                setOption('soundNotificationsubChannelsRaidAnnouncements', false, true)
                setOption('soundNotificationsubChannelsSystemAnnouncements', false, true)
                panel:disable()
            end
        end
    },
    soundNotificationsubChannelsParty = true,
    soundNotificationsubChannelsGuild = true,
    soundNotificationsubChannelsLocalChat = true,
    soundNotificationsubChannelsPrivateMessages = true,
    soundNotificationsubChannelsNPC = true,
    soundNotificationsubChannelsGlobal = true,
    soundNotificationsubChannelsTeamFinder = true,
    soundNotificationsubChannelsRaidAnnouncements = true,
    soundNotificationsubChannelsSystemAnnouncements = true,
    battleSoundOwnBattle = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.battleSoundsPanel:recursiveGetChildById('battleSoundOwnBattle'):setText(tr(
                'Own Battle Sounds: %d %%', value))
        end
    },
    battleSoundOtherPlayers = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.battleSoundsPanel:recursiveGetChildById('battleSoundOtherPlayers'):setText(tr(
                'Others Players: %d %%', value))
        end
    },
    battleSoundCreature = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.battleSoundsPanel:recursiveGetChildById('battleSoundCreature'):setText(tr('Creature: %d %%', value))
        end
    },
    soundUI = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.iuSoundPanel:recursiveGetChildById('soundUI'):setText(tr('UI Volume: %d %%', value))
            if not g_sounds then
                return
            end

            local uiChannel = g_sounds.getChannel(SoundChannels.SoundUI)
            if not uiChannel then
                return
            end

            local masterVolume = (options.soundMaster.value or 100) / 100
            uiChannel:setGain(value / 100 * masterVolume)
        end
    },
    soundDevice = {
        value = '(auto-select)',
        action = function(value, options, controller, panels, extraWidgets)
            if not g_sounds or not g_sounds.setAudioDevice then
                return
            end
            g_sounds.setAudioDevice(value)
            local soundDeviceCombobox = panels.soundPanel:recursiveGetChildById('soundDevice')
            if soundDeviceCombobox then
                soundDeviceCombobox:setCurrentOptionByData(value, true)
            end
        end
    },
    soundMaster = {
        value = 25,
        aux = true,
        lastVolume = 25,
        action = function(value, options, controller, panels, extraWidgets)
            if not g_sounds then
                return
            end
            local soundMasterWidget = panels.soundPanel:recursiveGetChildById('soundMaster')
            soundMasterWidget:setText(string.format('Master Volume: %d %%', value))
            local channelVolumes = {
                Music = options.soundMusic.value,
                Ambient = options.soundAmbience.value,
                Item = options.soundItems.value,
                Event = options.soundEventVolume.value,
                SoundUI = options.soundUI.value,
            }
            for channelName, channelId in pairs(SoundChannels) do
                local channel = g_sounds.getChannel(channelId)
                if channel then
                    local channelVolume = channelVolumes[channelName] or 100
                    channel:setGain(channelVolume / 100 * value / 100)
                end
            end
            local shouldDisable = value <= 1
            local hasChanged = shouldDisable ~= (options.soundMaster.aux or false)
            if not hasChanged then
                return
            end
            options.soundMaster.aux = shouldDisable
            if shouldDisable then
                g_sounds.setAudioEnabled(false)
                extraWidgets.audioButton:setIcon('/images/topbuttons/button_mute_pressed')
            else
                g_sounds.setAudioEnabled(true)
                extraWidgets.audioButton:setIcon('/images/topbuttons/button_mute_up')
            end
            local function togglePanel(panel)
                if not panel then
                    return
                end
                local infoPanel = panel:recursiveGetChildById('info')
                local children = panel:getChildren()
                for _, widget in ipairs(children) do
                    if widget:getStyle().__class ~= "UILabel" then
                        widget:setEnabled(not shouldDisable)
                    end
                end
                infoPanel:setVisible(shouldDisable)
                infoPanel:setHeight(shouldDisable and 30 or 0)
            end
            togglePanel(panels.battleSoundsPanel)
            togglePanel(panels.iuSoundPanel)
        end
        },
    soundMusic = {
        value = 100,
        aux = true,
        event = nil,
        action = function(value, options, controller, panels, extraWidgets)
            panels.soundPanel:recursiveGetChildById('soundMusic'):setText(tr('Music Volume: %d %%', value))
            if not g_sounds then
                return
            end
            local musicChannel = g_sounds.getChannel(SoundChannels.Music)
            if musicChannel then
                local masterVolume = (options.soundMaster.value or 100) / 100
                musicChannel:setGain(value / 100 * masterVolume)
            end
            local shouldBeDisabled = value <= 1
            if shouldBeDisabled ~= (not options.soundMusic.aux) then
                options.soundMusic.aux = not shouldBeDisabled
                if options.soundMusic.event ~= nil then
                    removeEvent(options.soundMusic.event)
                end
                options.soundMusic.event = scheduleEvent(function()
                    if shouldBeDisabled then
                        local channel = g_sounds.getChannel(SoundChannels.Music)
                        if channel then
                            channel:setEnabled(false)
                        end
                    else
                        local channel = g_sounds.getChannel(SoundChannels.Music)
                        if channel then
                            channel:setEnabled(true)
                        end
                    end
                end, 100)  
            end
        end
    },
    soundAmbience = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.soundPanel:recursiveGetChildById('soundAmbience'):setText(tr('Ambience Volume: %d %%', value))
            if g_sounds then
                local channel = g_sounds.getChannel(SoundChannels.Ambient)
                if channel then
                    local masterVolume = (options.soundMaster.value or 100) / 100
                    channel:setGain(value / 100 * masterVolume)
                end
            end
        end
    },
    soundItems = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.soundPanel:recursiveGetChildById('soundItems'):setText(tr('Item Volume: %d %%', value))
            if g_sounds then
                local channel = g_sounds.getChannel(SoundChannels.Item)
                if channel then
                    local masterVolume = (options.soundMaster.value or 100) / 100
                    channel:setGain(value / 100 * masterVolume)
                end
            end
        end
    },
    soundEventVolume = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.soundPanel:recursiveGetChildById('soundEventVolume'):setText(tr('Event Volume: %d %%', value))
            if g_sounds then
                local channel = g_sounds.getChannel(SoundChannels.Event)
                if channel then
                    local masterVolume = (options.soundMaster.value or 100) / 100
                    channel:setGain(value / 100 * masterVolume)
                end
            end
        end
    },
    graphicalCooldown = {
        value = true,
        action = function(value)
            modules.game_actionbar.toggleCooldownOption()
        end,
    },
    cooldownSecond = {
        value = true,
        action = function(value)
            modules.game_actionbar.toggleCooldownOption()
        end,
    },
    showSpellAnimation = {
        value = true,
    },
    showActionBarMaster = {
        value = true,
    },
    showAnimationDrag = {
        value = true,
    },
    showOptionsFrameAnimation = {
        value = true,
        action = function(value)
            if modules.client_options.applyOptionsFrameAnimation then
                modules.client_options.applyOptionsFrameAnimation(value ~= false)
            end
        end
    },
    autoAssignSpell = {
        value = true,
    },
    actionBarShowBottom1 = {
        value = true,
        action = function(value)
            local allBox = modules.client_options.getOption("allActionBar13") or false
            modules.game_actionbar.configureActionBar('actionBarShowBottom1', allBox and value)
        end,
    },
    actionBarShowBottom2 = {
        value = false,
        action = function(value)
            local allBox = modules.client_options.getOption("allActionBar13") or false
            modules.game_actionbar.configureActionBar('actionBarShowBottom2', allBox and value)
        end,
    },
    actionBarShowBottom3 = {
        value = false,
        action = function(value)
            local allBox = modules.client_options.getOption("allActionBar13") or false
            modules.game_actionbar.configureActionBar('actionBarShowBottom3', allBox and value)
        end,
    },
    actionBarShowLeft1 = {
        value = false,
        action = function(value)
            local allBox = modules.client_options.getOption("allActionBar46") or false
            modules.game_actionbar.configureActionBar('actionBarShowLeft1', allBox and value)
        end,
    },
    actionBarShowLeft2 = {
        value = false,
        action = function(value)
            local allBox = modules.client_options.getOption("allActionBar46") or false
            modules.game_actionbar.configureActionBar('actionBarShowLeft2', allBox and value)
        end,
    },
    actionBarShowLeft3 = {
        value = false,
        action = function(value)
            local allBox = modules.client_options.getOption("allActionBar46") or false
            modules.game_actionbar.configureActionBar('actionBarShowLeft3', allBox and value)
        end,
    },
    actionBarShowRight1 = {
        value = false,
        action = function(value)
            local allBox = modules.client_options.getOption("allActionBar79") or false
            modules.game_actionbar.configureActionBar('actionBarShowRight1', allBox and value)
            return true
        end,
    },
    actionBarShowRight2 = {
        value = false,
        action = function(value)
            local allBox = modules.client_options.getOption("allActionBar79") or false
            modules.game_actionbar.configureActionBar('actionBarShowRight2', allBox and value)
        end,
    },
    actionBarShowRight3 = {
        value = false,
        action = function(value)
            local allBox = modules.client_options.getOption("allActionBar79") or false
            modules.game_actionbar.configureActionBar('actionBarShowRight3', allBox and value)
        end,
    },
    allActionBar46 = {
        value = false,
        action = function(value)
            local huds = {"actionBarShowLeft1", "actionBarShowLeft2", "actionBarShowLeft3"}
            for _, actionBar in pairs(huds) do
                local hud =  panels.actionbars:recursiveGetChildById(actionBar)
                if value then
                    hud:enable()
                else
                    hud:disable()
                end
                modules.game_actionbar.configureActionBar(actionBar, (value and hud:isChecked()))
            end
        end,
    },
    allActionBar13 = {
        value = true,
        action = function(value)
            local huds = {"actionBarShowBottom1", "actionBarShowBottom2", "actionBarShowBottom3"}
            for _, actionBar in pairs(huds) do
                local hud =  panels.actionbars:recursiveGetChildById(actionBar)
                if value then
                    hud:enable()
                else
                    hud:disable()
                end
                modules.game_actionbar.configureActionBar(actionBar, (value and hud:isChecked()))
            end
        end,
    },
    allActionBar79 = {
        value = false,
        action = function(value)
            local huds = {"actionBarShowRight1", "actionBarShowRight2", "actionBarShowRight3"}
            for _, actionBar in pairs(huds) do
                local hud = panels.actionbars:recursiveGetChildById(actionBar)
                if value then
                    hud:enable()
                else
                    hud:disable()
                end
                modules.game_actionbar.configureActionBar(actionBar, (value and hud:isChecked()))
            end
        end,
    },
    actionTooltip = {
        value = true,
        action = function(value)
            modules.game_actionbar.updateVisibleOptions('tooltip', value)
        end,
    },
    showSpellParameters = {
        value = true,
        action = function(value)
            modules.game_actionbar.updateVisibleOptions('parameter', value)
        end,
    },
    showHKObjectsBars = {
        value = true,
        action = function(value)
            modules.game_actionbar.updateVisibleOptions('amount', value)
        end,
    },
    showAssignedHKButton = {
        value = true,
        action = function(value)
            modules.game_actionbar.updateVisibleOptions('hotkey', value)
        end,
    },
    freeActionBarPlacement = {
        value = false,
        action = function(value)
            if modules.game_actionbar and modules.game_actionbar.setFreeActionBarPlacement then
                modules.game_actionbar.setFreeActionBarPlacement(value)
            end
        end,
    },
    freePartyVitalsPlacement = {
        value = false,
        action = function(value)
            if modules.game_party and modules.game_party.setFreePartyVitalsPlacement then
                modules.game_party.setFreePartyVitalsPlacement(value)
            end
        end,
    },
    actionBarBottomLocked = false,
    actionBarLeftLocked = false,
    actionBarRightLocked = false,
    showCustomisableStatusBars = {
        value = (g_settings.getString("statsbar_dimension") ~= "" and g_settings.getString("statsbar_dimension") or "compact") ~= "hide",
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_healthcircle then
                local currentPlacement = g_settings.getString("statsbar_placement")
                if currentPlacement == "" then currentPlacement = "top" end
                local newDimension = "hide"
                if value then
                    newDimension = g_settings.getString("statsbar_dimension")
                    if newDimension == "" or newDimension == "hide" then
                        newDimension = "compact"
                    end
                end
                modules.game_healthcircle.setStatsBarOption(newDimension, currentPlacement)
                modules.game_healthcircle.updateStatsBar()
            end
        end
    },
    showStatusBars = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_healthinfo and modules.game_healthinfo.healthManaController and modules.game_healthinfo.healthManaController.ui then
                if value then
                    modules.game_healthinfo.healthManaController.ui:show()
                else
                    modules.game_healthinfo.healthManaController.ui:hide()
                end
                if modules.game_healthinfo.iconTopMenu then
                    modules.game_healthinfo.iconTopMenu:setOn(value)
                end
            end
        end
    },
    showInfoBanner = true,

    showAnimationMaster = {
        value = true,
        action = function(value)
            if modules.client_options and modules.client_options.applyAnimationMaster then
                modules.client_options.applyAnimationMaster(value ~= false)
            end
        end
    },
    showDeathAnimation = {
        value = true,
        action = function(value)
            if g_gameConfig and g_gameConfig.setShowDeathAnimation then
                g_gameConfig.setShowDeathAnimation(value ~= false)
            end
        end
    },
    showCreatureShadows = {
        value = true,
        action = function(value)
            if g_gameConfig and g_gameConfig.setShowCreatureShadows then
                g_gameConfig.setShowCreatureShadows(value ~= false)
            end
        end
    },
    showAnimationSkillBar = {
        value = true
    },
    showAnimationLevelBar = {
        value = true
    },
    showAnimationHealthBar = {
        value = true
    },
    showAnimationManaBar = {
        value = true
    },
    showAnimationHudHealthBar = {
        value = true,
        action = function()
            if modules.client_options and modules.client_options.syncNameplateBarAnimation then
                modules.client_options.syncNameplateBarAnimation()
            end
        end
    },
    showAnimationHudManaBar = {
        value = true,
        action = function()
            if modules.client_options and modules.client_options.syncNameplateBarAnimation then
                modules.client_options.syncNameplateBarAnimation()
            end
        end
    },
    showAnimationArcs = {
        value = true
    },
    uiBarAnimationSpeed = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.client_options and modules.client_options.syncNameplateBarAnimation then
                modules.client_options.syncNameplateBarAnimation()
            elseif g_gameConfig and g_gameConfig.setUiBarAnimationSpeed then
                g_gameConfig.setUiBarAnimationSpeed(tonumber(value) or 100)
            end
            local widget = panels.graphicsAnimationPanel and
                panels.graphicsAnimationPanel:recursiveGetChildById('uiBarAnimationSpeed')
            if widget then
                widget:setText(tr('Animation Speed: %s%%', value))
            end
        end
    },

    showOutfitAnimationMaster = {
        value = true,
        action = function(value)
            if modules.client_options and modules.client_options.applyOutfitAnimationMaster then
                modules.client_options.applyOutfitAnimationMaster(value ~= false)
            end
        end
    },
    showOutfitAnimationFloor = {
        value = true
    },
    showOutfitAnimationOutfit = {
        value = true
    },
    showOutfitAnimationAddon = {
        value = true
    },
    showOutfitAnimationMount = {
        value = true
    },
    showOutfitAnimationFamiliar = {
        value = true
    },
    outfitAnimationSpeed = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            local widget = panels.graphicsAnimationPanel and
                panels.graphicsAnimationPanel:recursiveGetChildById('outfitAnimationSpeed')
            if widget then
                widget:setText(tr('Animation Speed: %s%%', value))
            end
        end
    },

    showSlideAnimationMaster = {
        value = true,
        action = function(value)
            if modules.client_options and modules.client_options.applySlideAnimationMaster then
                modules.client_options.applySlideAnimationMaster(value ~= false)
            end
        end
    },
    showOptionsAnimation = {
        value = true
    },
    showStoreAnimation = {
        value = true
    },
    slideAnimationSpeed = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            local widget = panels.graphicsAnimationPanel and
                panels.graphicsAnimationPanel:recursiveGetChildById('slideAnimationSpeed')
            if widget then
                widget:setText(tr('Animation Speed: %s%%', value))
            end
        end
    },
}
