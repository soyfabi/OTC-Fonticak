local npcColor = dofile("npc_name_color")
local options = dofile("data_options")
options.npcNameColor = { value = npcColor.default, normalize = npcColor.normalize, action = npcColor.apply }
for k, obj in pairs(options) do
    if type(obj) ~= "table" then
        options[k] = { value = obj }
    end
end
local autoSwitchPresetEvent = nil
local turnModifierIds = { 'turnModifierCtrl', 'turnModifierShift', 'turnModifierAlt' }

panels = {
    generalPanel = nil,
    graphicsPanel = nil,
    soundPanel = nil,
    gameMapPanel = nil,
    graphicsEffectsPanel = nil,
    graphicsAnimationPanel = nil,
    interfaceHUD = nil,
    interfaceGameWindow = nil,
    interface = nil,
    misc = nil,
    miscGameplay = nil,
    miscScreenshot = nil,
    miscHelp = nil,
    recordingsPanel = nil,
    minimapPanel = nil,
    keybindsPanel = nil,
    customHotkeys = nil,
    battleSoundsPanel = nil,
    iuSoundPanel = nil,
}

local GAME_WINDOW_MESSAGE_CHILDREN = {
    'showPrivateMessagesOnScreen',
    'potionSoundEffect',
    'showSpells',
    'spellsOthers',
    'showHotkeyMessagesInConsole',
    'showLootMessagesOnScreen',
    'showBoostedMessagesInConsole',
    'trainingProgress',
    'storeNotification'
}
local showMessagesCascadeLock = false

local GRAPHICS_ENGINE_DISPLAY_NAMES = {
    [0] = 'DirectX 12',
    'DirectX 12',
    'OpenGL',
    'Vulkan (experimental)'
}

local GRAPHICS_ENGINE_HELP_BODY = tr(
    'In general, the client will automatically select the best graphics\nengine for you. Select the graphics engine of your choice from the\ndrop-down menu if you should experience problems with the\npre-selected one. Note that a restart of the client is necessary for\nthis change to take effect.')

-- Nil = selection untouched since last confirm. Backend is written only on Ok/close.
pendingRenderBackendFrom = nil

function updateGraphicsEngineHelpTooltip(panelsArg, engineValue)
    local p = panelsArg or panels
    if not p or not p.graphicsPanel then
        return
    end

    local help = p.graphicsPanel:recursiveGetChildById('graphicsEngineHelp')
    if not help then
        return
    end

    local engineName = GRAPHICS_ENGINE_DISPLAY_NAMES[engineValue] or GRAPHICS_ENGINE_DISPLAY_NAMES[0]
    help:setTooltip(tr('Your current graphics engine is %s.\n\n%s', engineName, GRAPHICS_ENGINE_HELP_BODY))
end

local function commitRenderBackendChange()
    local from = pendingRenderBackendFrom
    pendingRenderBackendFrom = nil

    if from == nil then
        return
    end

    local to = getOption('graphicsEngine')
    if from == to or not g_configs.setRenderBackend then
        return
    end

    -- 3 = Vulkan; everything else uses the existing GL/DX path ("gl").
    g_configs.setRenderBackend(to == 3 and 'vulkan' or 'gl')

    local function doRestart()
        if g_app and g_app.restart then
            g_app.restart()
        end
    end

    if g_game.isOnline() then
        displayGeneralBox(tr('Restart required'),
            tr('Changing the graphics engine requires a client restart.\nYou are currently logged in - restart now?'), {
                { text = tr('Restart'), callback = doRestart },
                { text = tr('Later'), callback = function() end }
            }, doRestart, function() end)
    else
        scheduleEvent(doRestart, 200)
    end
end

-- Hook into application exit to ensure settings are saved
local function onAppExit()
    g_settings.save()
end

-- Register the exit hook when the module is loaded
connect(g_app, { onExit = onAppExit })

-- LuaFormatter off
local buttons = { {

    text = "Controls",
    icon = "/images/icons/icon_controls",
    open = "generalPanel",
    subCategories = { {
        text = "General Hotk...",
        open = "keybindsPanel"
    }, {
        text = "Custom Hotk...",
        open = "customHotkeys"
    } }
}, {
    text = "Interface",
    icon = "/images/icons/icon_interface",
    open = "interface",
    subCategories = { {
        text = "HUD",
        open = "interfaceHUD"
    }, {
        text = "Game Window",
        open = "interfaceGameWindow"
    }, {
        text = "Console",
        open = "interfaceConsole"
    }, {
        text = "Action Bars",
        open = "actionbars"
    } }
}, {
    text = "Graphics",
    icon = "/images/icons/icon_graphics",
    open = "graphicsPanel",
    subCategories = { {
        text = "Effects",
        open = "graphicsEffectsPanel"
    }, {
        text = "Animations",
        open = "graphicsAnimationPanel",
        -- Lazy-load: do NOT create this panel during client boot.
        callbackFunc = function()
            if modules.client_options and modules.client_options.ensureGraphicsAnimationPanel then
                modules.client_options.ensureGraphicsAnimationPanel()
            end
        end
    } }
}, {
    text = "Sound",
    icon = "/images/icons/icon_sound",
    open = "soundPanel",
    subCategories = {{
        text = "Battle Sounds",
        open = "battleSoundsPanel"
    }, {
        text = "UI Sounds",
        open = "iuSoundPanel"
    }} 
}, {
    text = "Minimap",
    icon = "/images/topbuttons/minimap",
    open = "minimapPanel"
}, {
    text = "Recordings",
    icon = "/images/icons/icon_recordings",
    open = "recordingsPanel"
}, {
    text = "Misc.",
    icon = "/images/icons/icon_misc",
    open = "misc",
    subCategories = { {
        text = "Gameplay",
        open = "miscGameplay"
    }, {
        text = "Screenshots",
        open = "miscScreenshot",
        -- Lazy-load: do NOT create this panel during client boot.
        callbackFunc = function()
            if modules.game_notifications and modules.game_notifications.ensureScreenshotOptionsPanel then
                modules.game_notifications.ensureScreenshotOptionsPanel()
            end
        end
    }, {
        text = "Help",
        open = "miscHelp"
    } }
} }

-- LuaFormatter on
local recordingStatusEvent
local recordingIndicator
local recordingPulseEvent

local function updateRecordingIndicator()
    if not g_app.isClipRecording then
        return
    end
    if not g_game.isOnline() or not g_app.isClipRecording() then
        if recordingIndicator then
            recordingIndicator:hide()
        end
        return
    end
    if not recordingIndicator then
        recordingIndicator = g_ui.loadUI('styles/recording_indicator', modules.game_interface.getRootPanel())
    end
    if not recordingIndicator then
        return
    end
    if not recordingIndicator:isExplicitlyVisible() then
        recordingIndicator:show()
        recordingIndicator:raise()
    end
    local diameter = math.floor(13 - 3 * math.cos(g_clock.millis() * math.pi / 450) + 0.5)
    local dot = recordingIndicator.light.dot
    if dot:getWidth() ~= diameter then
        dot:setSize({width = diameter, height = diameter})
    end
end

local recordingChoices = {
    clipRecordingFps = {
        { '15 FPS', 15 }, { '20 FPS', 20 }, { '24 FPS', 24 },
        { '30 FPS', 30 }, { '60 FPS', 60 }, { '80 FPS', 80 }
    },
    clipRecordingMinutes = { { '3 minutes', 3 }, { '10 minutes', 10 } },
    clipRecordingResolution = { { 'Native', 0 }, { 'Up to 1080p', 1080 }, { 'Up to 720p', 720 } },
    clipRecordingQuality = {
        { 'Very Low', 3 }, { 'Low', 4 }, { 'Medium', 0 }, { 'Good', 1 }, { 'High', 2 }, { 'Best', 5 }
    },
    clipRecordingEncoder = { { 'Automatic', 0 }, { 'Software (CPU)', 1 } },
    clipRecordingFormat = { { 'MP4', 0 }, { 'MKV', 1 }, { 'AVI', 2 } }
}

local function configureClipRecording(disable)
    if g_app.configureClipRecording then
        g_app.configureClipRecording(not disable and g_game.isOnline() and getOption('clipRecordingEnabled') == true,
            getOption('clipRecordingFps'), getOption('clipRecordingMinutes'),
            getOption('clipRecordingResolution'), getOption('clipRecordingQuality'), getOption('clipRecordingEncoder') == 0)
    end
end

function saveRecordingClip()
    if g_app.saveClip then
        g_app.saveClip(getOption('clipRecordingFormat'))
    end
end

function openRecordingFolder()
    local writeDir = g_resources.getWriteDir() or ''
    if writeDir ~= '' and g_resources.makeDir('recordings') then
        local directory = writeDir:gsub('[/\\]+$', '') .. '/recordings'
        directory = directory:gsub('[/\\]+', '\\')
        if g_platform.openDir('"' .. directory .. '"', true) then
            return
        end
    end
    displayErrorBox(tr('Open Clips Folder'), tr('Could not open the recordings folder.'))
end

function autoDetectRecordingEncoder()
    setOption('clipRecordingEncoder', 0, true)
end

local function setupClipRecording(panel)
    for key, choices in pairs(recordingChoices) do
        local combo = panel:recursiveGetChildById(key)
        for _, choice in ipairs(choices) do
            combo:addOption(tr(choice[1]), choice[2])
        end
        combo:setCurrentOptionByData(g_settings.getNumber(key, getOption(key)), true)
        combo.onOptionChange = function(_, _, data) setOption(key, data) end
        combo:setEnabled(g_app.configureClipRecording ~= nil)
    end

    local status = panel:recursiveGetChildById('clipRecordingStatus')
    local save = panel:recursiveGetChildById('saveRecordingClip')
    if not g_app.configureClipRecording then
        panel:recursiveGetChildById('clipRecordingEnabled'):setEnabled(false)
        panel:recursiveGetChildById('autoDetectRecordingEncoder'):setEnabled(false)
        save:setEnabled(false)
        panel:recursiveGetChildById('openRecordingFolder'):setEnabled(false)
        panel:recursiveGetChildById('setRecordingHotkey'):setEnabled(false)
        status:setText(tr('Clip recording is available on Windows.'))
        return
    end

    Keybind.new("UI", "Save Recording Clip", "Ctrl+Shift+F10", "")
    Keybind.bind("UI", "Save Recording Clip", {{type = KEY_DOWN, callback = saveRecordingClip}})
    recordingPulseEvent = cycleEvent(updateRecordingIndicator, 40)
    local shortcut = panel:recursiveGetChildById('clipRecordingShortcut')
    local lastStatus
    recordingStatusEvent = cycleEvent(function()
        local message = g_app.getClipRecordingStatus()
        if message ~= lastStatus then
            lastStatus = message
            local textMessage = modules.game_textmessage
            if textMessage and g_game.isOnline()
                and (message:match('^Saved ') or message:match('^Could not ') or message:match('^Recording failed')) then
                textMessage.displayStatusMessage(message)
            end
        end
        if panel:isVisible() then
            status:setText(message)
            local keys = Keybind.getKeybindKeys("UI", "Save Recording Clip")
            local key = keys.primary ~= "" and keys.primary or keys.secondary
            shortcut:setText(key ~= "" and key or tr('Unassigned'))
        end
    end, 500)
end

local extraWidgets = {
    audioButton = nil,
    optionsButton = nil,
    logoutButton = nil,
    optionsButtons = nil
}

local protocolSoundSettingsKeys = {
    battleSoundOwnBattle = true,
    battleSoundOtherPlayers = true,
    battleSoundCreature = true,
    battleSoundOwnBattleSubChannelsAttack = true,
    battleSoundOwnBattleSoundSubChannelsHealing = true,
    battleSoundOwnBattleSoundSubChannelsSupport = true,
    battleSoundOwnBattleSoundSubChannelsWeapons = true,
    battleSoundOtherPlayersSubChannelsAttack = true,
    battleSoundOtherPlayersSubChannelsHealing = true,
    battleSoundOtherPlayersSubChannelsSupport = true,
    battleSoundOtherPlayersSubChannelsWeapons = true,
    battleSoundCreatureSubChannelsNoises = true,
    battleSoundCreatureSubChannelsNoisesDeath = true,
    battleSoundCreatureSubChannelsAttacksAndSpells = true,
    soundItems = true,
    soundFoodAndBeverages = true,
    soundMoveItem = true,
    soundEventVolume = true,
    soundAmbience = true,
    soundUI = true,
    soundUIsubChannelsInteractions = true,
    soundUIsubChannelsJoinLeaveParty = true,
    soundUIsubChannelsVipLoginLogout = true,
    soundNotificationConsoleMessages = true,
    soundNotificationUIInteractions = true,
    soundNotificationsubChannelsParty = true,
    soundNotificationsubChannelsGuild = true,
    soundNotificationsubChannelsLocalChat = true,
    soundNotificationsubChannelsPrivateMessages = true,
    soundNotificationsubChannelsNPC = true,
    soundNotificationsubChannelsGlobal = true,
    soundNotificationsubChannelsTeamFinder = true,
    soundNotificationsubChannelsRaidAnnouncements = true,
    soundNotificationsubChannelsSystemAnnouncements = true,
}

local function syncProtocolSoundSettings(key)
    if key and not protocolSoundSettingsKeys[key] then
        return
    end

    if g_sounds and g_sounds.refreshProtocolSoundSettings then
        g_sounds.refreshProtocolSoundSettings()
    end
end

local function toggleDisplays()
    local manaKey = options['showOwnMana'] and 'showOwnMana' or 'displayMana'
    if options['displayNames'].value and options['displayHealth'].value and options[manaKey].value and options['displayHarmony'].value then
        setOption('displayNames', false)
    elseif options['displayHealth'].value then
        setOption('displayHealth', false)
        setOption(manaKey, false)
        setOption('displayHarmony', false)
    else
        if not options['displayNames'].value and not options['displayHealth'].value then
            setOption('displayNames', true)
        else
            setOption('displayHealth', true)
            setOption(manaKey, true)
            setOption('displayHarmony', true)
        end
    end
end

local function toggleOption(key)
    setOption(key, not getOption(key))
end

local function syncControlModeComboboxes()
    local mouseControlModeCombobox = panels.generalPanel:recursiveGetChildById('mouseControlMode')
    local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')

    if mouseControlModeCombobox then
        mouseControlModeCombobox:setCurrentOptionByData(options.mouseControlMode.value)
    end
    if lootControlModeCombobox then
        lootControlModeCombobox:setCurrentOptionByData(options.lootControlMode.value)
        lootControlModeCombobox:setVisible(options.mouseControlMode.value == 1)
    end

    local soundDeviceCombobox = panels.soundPanel and panels.soundPanel:recursiveGetChildById('soundDevice')
    if soundDeviceCombobox and options.soundDevice and options.soundDevice.value then
        soundDeviceCombobox:setCurrentOptionByData(options.soundDevice.value, true)
    end
end

-- Toggles mute without discarding the user's previously saved master volume
local function toggleMute()
    local current = getOption('soundMaster')
    if current <= 1 then
        local restoreVolume = g_settings.getNumber('soundMasterLastVolume', options.soundMaster.lastVolume or 25)
        if not restoreVolume or restoreVolume <= 1 then
            restoreVolume = 25
        end
        setOption('soundMaster', restoreVolume)
    else
        options.soundMaster.lastVolume = current
        g_settings.set('soundMasterLastVolume', current)
        setOption('soundMaster', 1)
    end
end

local function setupComboBox()
    npcColor.setup(panels.interfaceHUD)
    local minimapLineColor = panels.minimapPanel:recursiveGetChildById('minimapLineColor')
    local lineColors = {
        { 'Turquoise', '#3ae4eb' },
        { 'Red', '#ff6969' },
        { 'Blue', '#72b8ff' },
        { 'Gray', '#b8b8b8' },
        { 'Yellow', '#ffdf54' },
        { 'Violet', '#ca91ff' },
        { 'Green', '#78e56b' },
        { 'Orange', '#ffa64d' },
        { 'White', '#ffffff' }
    }
    for _, choice in ipairs(lineColors) do
        minimapLineColor:addOption(tr(choice[1]), choice[2])
    end
    minimapLineColor.onOptionChange = function(_, _, color)
        setOption('minimapLineColor', color)
    end

    local crosshairCombo = panels.interface:recursiveGetChildById('crosshair')
    local graphicsEngineCombobox = panels.graphicsPanel:recursiveGetChildById('graphicsEngine')
    local antialiasingModeCombobox = panels.graphicsPanel:recursiveGetChildById('antialiasingMode')
    local hdScaleCombobox = panels.graphicsPanel:recursiveGetChildById('hdScale')
    local floorViewModeCombobox = panels.graphicsEffectsPanel:recursiveGetChildById('floorViewMode')
    local framesRarityCombobox = panels.interface:recursiveGetChildById('frames')
    local listKeybindsPanel = panels.keybindsPanel:recursiveGetChildById('list')
    local mouseControlModeCombobox = panels.generalPanel:recursiveGetChildById('mouseControlMode')
    local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')

    for _, v in ipairs({ { 'Disabled', 'disabled' }, { 'Default', 'default' }, { 'Full', 'full' }, { 'Animation', 'animation' } }) do
        crosshairCombo:addOption(v[1], v[2])
    end

    crosshairCombo.onPopupOptionCreate = function(_, row, value)
        if value ~= 'disabled' then
            row:getChildById('preview'):setImageSource('/images/game/crosshair/' .. value)
        end
    end

    crosshairCombo.onOptionChange = function(_, _, value)
        setOption('crosshair', value)
    end

    mouseControlModeCombobox:addOption('Regular Controls', 0)
    mouseControlModeCombobox:addOption('Classic Controls', 1)
    mouseControlModeCombobox:addOption('Left Smart-Click', 2)

    lootControlModeCombobox:addOption('Loot: Right', 0)
    lootControlModeCombobox:addOption('Loot: SHIFT+Right', 1)
    lootControlModeCombobox:addOption('Loot: Left', 2)
    
    lootControlModeCombobox.onOptionChange = function(comboBox, option)
        setOption('lootControlMode', comboBox:getCurrentOption().data)
    end

    mouseControlModeCombobox.onOptionChange = function(comboBox, option)
        local selectedOption = comboBox:getCurrentOption().data
        setOption('mouseControlMode', selectedOption)
        
        -- The mouseControlMode action handler will take care of updating
        -- classicControl and smartLeftClick, and their UI visibility
    end

    if graphicsEngineCombobox then
        for k, t in ipairs({
            '(auto-select)',
            'DirectX 12',
            'OpenGL',
            'Vulkan (experimental)'
        }) do
            graphicsEngineCombobox:addOption(t, k - 1)
        end

        graphicsEngineCombobox.onOptionChange = function(comboBox, option)
            local data = comboBox:getCurrentOption().data
            if pendingRenderBackendFrom == nil then
                pendingRenderBackendFrom = getOption('graphicsEngine')
            end
            setOption('graphicsEngine', data)
        end

        updateGraphicsEngineHelpTooltip(panels, getOption('graphicsEngine'))
    end

    for k, t in pairs({ 'None', 'Antialiasing', 'Smooth Retro' }) do
        antialiasingModeCombobox:addOption(t, k - 1)
    end

    antialiasingModeCombobox.onOptionChange = function(comboBox, option)
        setOption('antialiasingMode', comboBox:getCurrentOption().data)
    end

    hdScaleCombobox:addOption(tr('2x'), 2)
    hdScaleCombobox:addOption(tr('3x'), 3)
    hdScaleCombobox:addOption(tr('4x (Ultra HD)'), 4)
    hdScaleCombobox.onOptionChange = function(_comboBox, _text, scale)
        setOption('hdScale', scale)
    end

    local sizeBox = panels.interfaceHUD and panels.interfaceHUD:recursiveGetChildById('sizeBox')
    if sizeBox then
        sizeBox:addOption(tr('Small Size'), 1)
        sizeBox:addOption(tr('Default Size'), 2)
        sizeBox:addOption(tr('Large Size'), 3)
        sizeBox.onOptionChange = function(_, _, value)
            setOption('sizeBox', value)
        end
    end

    local markTargetBox = panels.interfaceGameWindow and panels.interfaceGameWindow:recursiveGetChildById('markTargetVisually')
    if markTargetBox then
        markTargetBox:addOption(tr('Frame & Highlight'), 1)
        markTargetBox:addOption(tr('Frame Only'), 2)
        markTargetBox:addOption(tr('Highlight Only'), 3)
        markTargetBox:addOption(tr('None'), 4)
        markTargetBox.onOptionChange = function(comboBox, option)
            setOption('markTargetVisually', comboBox.currentIndex)
        end
    end


    for k, t in pairs({ 'Normal', 'Fade', 'Locked', 'Always', 'Always with transparency' }) do
        floorViewModeCombobox:addOption(t, k - 1)
    end

    floorViewModeCombobox.onOptionChange = function(comboBox, option)
        setOption('floorViewMode', comboBox:getCurrentOption().data)
    end

    for _, v in ipairs({ { 'None', 'none' }, { 'Frames', 'frames' }, { 'Corners', 'corners' } }) do
        framesRarityCombobox:addOption(v[1], v[2])
    end

    local lootPreviewImages = {
        none = '/images/ui/item',
        frames = '/images/ui/rarity_frames',
        corners = '/images/ui/containerslot-coloredges'
    }
    framesRarityCombobox.onPopupOptionCreate = function(_, row, value)
        local preview = row:getChildById('preview')
        if value ~= 'none' then
            -- Use the same blue rarity for both marking styles.
            preview:setImageClip(torect('64 0 32 32'))
        end
        preview:setImageSource(lootPreviewImages[value])
    end

    framesRarityCombobox.onOptionChange = function(_, _, value)
        setOption('framesRarity', value)
    end

    local profileCombobox = panels.misc:recursiveGetChildById('profile')

    for i = 1, 10 do
        profileCombobox:addOption(tostring(i), i)
    end

    profileCombobox.onOptionChange = function(comboBox, option)
        setOption('profile', comboBox:getCurrentOption().data)
    end

    local soundDeviceCombobox = panels.soundPanel:recursiveGetChildById('soundDevice')
    if soundDeviceCombobox then
        soundDeviceCombobox:clearOptions()
        soundDeviceCombobox:addOption(tr('(auto-select)'), '(auto-select)')
        if g_sounds and g_sounds.getAudioDevices then
            local devices = g_sounds.getAudioDevices()
            for _, device in ipairs(devices) do
                local displayName = device:gsub('^OpenAL Soft on%s*', '')
                soundDeviceCombobox:addOption(displayName, device)
            end
        end

        soundDeviceCombobox.onOptionChange = function(comboBox, option)
            local current = comboBox:getCurrentOption()
            if current then
                setOption('soundDevice', current.data)
            end
        end

        local currentDevice = '(auto-select)'
        if options.soundDevice and options.soundDevice.value and options.soundDevice.value ~= '' then
            currentDevice = options.soundDevice.value
        end
        soundDeviceCombobox:setCurrentOptionByData(currentDevice, true)
    end

    for _, preset in ipairs(Keybind.presets) do
        listKeybindsPanel:addOption(preset)
    end
    listKeybindsPanel.onOptionChange = function(comboBox, option)
        setOption('listKeybindsPanel', option)
    end
    panels.keybindsPanel.presets.list:setCurrentOption(Keybind.currentPreset)
end

local function setup()
    panels.gameMapPanel = modules.game_interface.getMapPanel()

    setupComboBox()

    -- The hdGraphics action needs the saved scale before it is applied.
    options.hdScale.value = g_settings.getNumber('hdScale', options.hdScale.value)

    -- load options
    for k, obj in pairs(options) do
        -- an option may either be a bare value or a table with an 'action'
        -- an "and/or" chain cannot be used here: a default of 'false' would
        -- fall through to the table and the option would never be loaded
        local v
        if type(obj) == 'table' then
            v = obj.value
        else
            v = obj
        end

        if k ~= 'classicControl' and k ~= 'smartLeftClick' and k ~= 'mouseControlMode' and k ~= 'showHealthManaCircle'
            and k ~= 'hdScale' then
            if type(v) == 'boolean' then
                local value = g_settings.getBoolean(k, v)
                setOption(k, value, true)
            elseif type(v) == 'number' then
                local value = g_settings.getNumber(k, v)
                setOption(k, value, true)
            elseif type(v) == 'string' then
                local value = g_settings.getString(k, v)
                setOption(k, value, true)
            end
        end
    end

    -- Sync arc master checkbox from individual HP/MP without forcing arcs off/on.
    if options.showHealthManaCircle and options.healthCheckBox and options.manaCheckBox then
        local bothOn = options.healthCheckBox.value and options.manaCheckBox.value
        options.showHealthManaCircle.value = bothOn
        g_settings.set('showHealthManaCircle', bothOn)
        local hud = panels.interfaceHUD
        local master = hud and hud:recursiveGetChildById('showHealthManaCircle')
        if master then
            master:setChecked(bothOn)
        end
    end

    -- Every persisted option has been applied, so widgets that mirror option
    -- values outside of the options panels (e.g. the game_interface top bar
    -- arrows) can now sync themselves with the loaded state.
    if modules.game_interface and modules.game_interface.onOptionsLoaded then
        modules.game_interface.onOptionsLoaded()
    end
    
    -- Special handling for mouseControlMode to ensure it's in sync with the underlying options
    local classicControl = g_settings.getBoolean('classicControl')
    local smartLeftClick = g_settings.getBoolean('smartLeftClick')
    local mouseControlMode = 0
    if classicControl then
        mouseControlMode = 1
    elseif smartLeftClick then
        mouseControlMode = 2
    end
    setOption('mouseControlMode', mouseControlMode, true)

    -- Keep only one turn modifier selected (Ctrl / Shift / Alt).
    local selectedTurn = nil
    for _, id in ipairs(turnModifierIds) do
        if options[id] and options[id].value then
            if selectedTurn then
                setOption(id, false, true)
            else
                selectedTurn = id
            end
        end
    end
    if not selectedTurn then
        setOption('turnModifierCtrl', true, true)
    end
    
    scheduleEvent(syncControlModeComboboxes, 100)

    -- Source of truth for the engine combo is config.ini (renderBackend).
    if g_configs.getRenderBackend then
        local backend = g_configs.getRenderBackend()
        local engine = getOption('graphicsEngine')
        if backend == 'vulkan' and engine ~= 3 then
            setOption('graphicsEngine', 3)
        elseif backend ~= 'vulkan' and engine == 3 then
            setOption('graphicsEngine', 2)
        end
    end

    local talkOnRightClick = panels.miscGameplay and panels.miscGameplay:recursiveGetChildById('talkOnRightClick')
    if talkOnRightClick then
        local parent = talkOnRightClick:getParent()
        if g_game.getClientVersion() > 1511 then
            parent:setVisible(false)
            parent:setHeight(0)
            parent:setMarginTop(0)
        end
    end

end


controller = Controller:new()
controller:setUI('options')

function setupTopMenuButtons()
    local topMenu = modules.client_topmenu
    local audioIcon = getOption('soundMaster') <= 1 and '/images/topbuttons/button_mute_pressed'
        or '/images/topbuttons/button_mute_up'
    extraWidgets.audioButton = topMenu.addTopRightToggleButton('audioButton', tr('Audio'), audioIcon, toggleMute)
    extraWidgets.optionsButton = topMenu.addTopRightToggleButton('optionsButton', tr('Options'),
        '/images/topbuttons/button_options', toggle)
    extraWidgets.logoutButton = topMenu.addTopRightToggleButton('logoutButton', tr('Exit'),
        '/images/topbuttons/logout', toggle)

    extraWidgets.optionsButton:setOn(controller.ui:isVisible())
    if Keybind.applyControlButtonTooltip then
        Keybind.applyControlButtonTooltip(extraWidgets.optionsButton, 'optionsButton')
    end
end

function controller:onInit()
    for k, obj in pairs(options) do
        if type(obj) ~= "table" then
            obj = { value = obj }
            options[k] = obj
        end
        g_settings.setDefault(k, obj.value)
    end

    panels.generalPanel = g_ui.loadUI('styles/controls/general', controller.ui.optionsTabContent)
    panels.keybindsPanel = g_ui.loadUI('styles/controls/keybinds', controller.ui.optionsTabContent)
    panels.customHotkeys = g_ui.loadUI('styles/controls/custom_hotkeys', controller.ui.optionsTabContent)

    panels.graphicsPanel = g_ui.loadUI('styles/graphics/graphics', controller.ui.optionsTabContent)
    panels.graphicsEffectsPanel = g_ui.loadUI('styles/graphics/effects', controller.ui.optionsTabContent)
    -- graphicsAnimationPanel is lazy-loaded on first use (ensureGraphicsAnimationPanel)

    panels.interface = g_ui.loadUI('styles/interface/interface', controller.ui.optionsTabContent)
    panels.interfaceConsole = g_ui.loadUI('styles/interface/console', controller.ui.optionsTabContent)
    panels.interfaceHUD = g_ui.loadUI('styles/interface/HUD', controller.ui.optionsTabContent)
    panels.interfaceGameWindow = g_ui.loadUI('styles/interface/gameWindow', controller.ui.optionsTabContent)
    panels.actionbars = g_ui.loadUI('styles/interface/actionbars', controller.ui.optionsTabContent)

    panels.soundPanel = g_ui.loadUI('styles/sound/sound', controller.ui.optionsTabContent)
    panels.battleSoundsPanel = g_ui.loadUI('styles/sound/battleSounds', controller.ui.optionsTabContent)
    panels.iuSoundPanel = g_ui.loadUI('styles/sound/uiSounds', controller.ui.optionsTabContent)

    panels.misc = g_ui.loadUI('styles/misc/misc', controller.ui.optionsTabContent)
    panels.recordingsPanel = g_ui.loadUI('styles/recordings', controller.ui.optionsTabContent)
    panels.miscGameplay = g_ui.loadUI('styles/misc/gameplay', controller.ui.optionsTabContent)
    panels.miscHelp = g_ui.loadUI('styles/misc/help', controller.ui.optionsTabContent)
    panels.minimapPanel = g_ui.loadUI('styles/minimap/minimap', controller.ui.optionsTabContent)
    initMinimapAnimationDownload(panels.minimapPanel)

    self.ui:hide()

    configureCharacterCategories()
    addEvent(setup)
    g_game.shouldShowLootHighlightEffect = shouldShowLootHighlightEffect
    g_game.shouldShowCombatFrames = shouldShowCombatFrames
    g_game.shouldShowPvpFrames = shouldShowPvpFrames
    
    init_binds()
    init_custom_hotkeys()
    setupClipRecording(panels.recordingsPanel)

    Keybind.new("UI", "Toggle Fullscreen", "Ctrl+Shift+F", "")
    Keybind.bind("UI", "Toggle Fullscreen", {
        {
            type = KEY_DOWN,
            callback = function() toggleOption('fullscreen') end,
        }
    })
    Keybind.new("UI", "Show/hide FPS / lag indicator", "", "")
    Keybind.bind("UI", "Show/hide FPS / lag indicator", { {
        type = KEY_DOWN,
        callback = function()
            toggleOption('showPing')
            toggleOption('showFps')
        end
    } })
    Keybind.new("UI", "Show/hide connection ping", "Shift+R", "")
    Keybind.bind("UI", "Show/hide connection ping", { {
        type = KEY_DOWN,
        callback = function() toggleOption('showPing') end
    } })

    Keybind.new("UI", "Show/hide Creature Names and Bars", "Ctrl+N", "")
    Keybind.bind("UI", "Show/hide Creature Names and Bars", {
        {
            type = KEY_DOWN,
            callback = toggleDisplays,
        }
    })

    Keybind.new("Sound", "Mute/unmute music", "", "")
    Keybind.bind("Sound", "Mute/unmute music", {
        {
            type = KEY_DOWN,
            callback = toggleMute,
        }
    })

    Keybind.new("UI", "Open Custom Hotkeys", "Ctrl+K", "")
    Keybind.bind("UI", "Open Custom Hotkeys", {
        {
            type = KEY_DOWN,
            callback = function()
                openOptionsCategory('Controls', 'Custom Hotk...')
            end,
        }
    })

    Keybind.new("UI", "Switch Hotkey Preset", "Ctrl+J", "")
    Keybind.bind("UI", "Switch Hotkey Preset", {
        {
            type = KEY_DOWN,
            callback = cycleHotkeyPreset,
        }
    })

    Keybind.new("UI", "Open Options", "Ctrl+X", "")
    Keybind.bind("UI", "Open Options", {
        {
            type = KEY_DOWN,
            callback = toggle,
        }
    })
    Keybind.registerControlButtonHotkey('optionsMainButton', 'UI', 'Open Options')
    Keybind.registerControlButtonHotkey('optionsButton', 'UI', 'Open Options')
    setupTopMenuButtons()

    Keybind.new("UI", "Manage Control Buttons", "Ctrl+Shift+M", "")
    Keybind.bind("UI", "Manage Control Buttons", {
        {
            type = KEY_DOWN,
            callback = openManageControlButtonsPage,
        }
    })
    Keybind.registerControlButtonHotkey('manageControlButtons', 'UI', 'Manage Control Buttons')

    Keybind.new("UI", "Open General Hotkeys", "", "")
    Keybind.bind("UI", "Open General Hotkeys", {
        {
            type = KEY_DOWN,
            callback = function()
                openOptionsCategory('Controls', 'General Hotk...')
            end,
        }
    })

    Keybind.new("UI", "Open Options Action Bars", "", "")
    Keybind.bind("UI", "Open Options Action Bars", {
        {
            type = KEY_DOWN,
            callback = function()
                openOptionsCategory('Interface', 'Action Bars')
            end,
        }
    })

    Keybind.new("UI", "Toggle Action Bars", "", "")
    Keybind.bind("UI", "Toggle Action Bars", {
        {
            type = KEY_DOWN,
            callback = function()
                if modules.game_actionbar and modules.game_actionbar.toggleAllActionBars then
                    modules.game_actionbar.toggleAllActionBars()
                end
            end,
        }
    })

    Keybind.new("UI", "Toggle Minimap Fullscreen", "", "")
    Keybind.bind("UI", "Toggle Minimap Fullscreen", {
        {
            type = KEY_DOWN,
            callback = function()
                if not g_game.isOnline() then
                    return
                end
                if modules.game_minimap and modules.game_minimap.fullscreen then
                    modules.game_minimap.fullscreen()
                end
            end,
        }
    })
end

function controller:onTerminate()
    npcColor.close()
    removeEvent(recordingStatusEvent)
    removeEvent(recordingPulseEvent)
    if recordingIndicator then
        recordingIndicator:destroy()
        recordingIndicator = nil
    end
    if g_app.configureClipRecording then
        configureClipRecording(true)
        Keybind.delete("UI", "Save Recording Clip")
    end
    terminateMinimapAnimationDownload()
    if autoSwitchPresetEvent then
        removeEvent(autoSwitchPresetEvent)
        autoSwitchPresetEvent = nil
    end

    cancelCategoryAnimations()

    -- Make sure all settings are saved before terminating
    g_settings.save()

    g_game.shouldShowLootHighlightEffect = nil
    g_game.shouldShowCombatFrames = nil
    g_game.shouldShowPvpFrames = nil
    
    -- Disconnect from app exit
    disconnect(g_app, { onExit = onAppExit })
    
    for _, id in ipairs({ 'optionsButton', 'audioButton', 'logoutButton' }) do
        local button = extraWidgets[id]
        if button and not button:isDestroyed() then
            button:destroy()
        end
    end
    panels = {}
    extraWidgets = {}
    buttons = {}
    Keybind.delete("UI", "Toggle Fullscreen")
    Keybind.delete("UI", "Show/hide Creature Names and Bars")
    Keybind.delete("UI", "Show/hide FPS / lag indicator")
    Keybind.delete("Sound", "Mute/unmute music")
    Keybind.delete("UI", "Open Custom Hotkeys")
    Keybind.delete("UI", "Switch Hotkey Preset")
    Keybind.delete("UI", "Open Options")
    Keybind.delete("UI", "Manage Control Buttons")
    Keybind.delete("UI", "Open General Hotkeys")
    Keybind.delete("UI", "Open Options Action Bars")
    Keybind.delete("UI", "Toggle Action Bars")
    Keybind.delete("UI", "Toggle Minimap Fullscreen")

    terminate_binds()
    terminate_custom_hotkeys()
end

local function findPresetIgnoringCase(name)
    if not name or name == '' then
        return nil
    end

    local normalizedName = name:lower()
    for _, preset in ipairs(Keybind.presets) do
        if preset:lower() == normalizedName then
            return preset
        end
    end

    return nil
end

local function getCharacterVocationPreset(player)
    local vocationNames = {
        { name = 'Druid', check = 'isDruid' },
        { name = 'Knight', check = 'isKnight' },
        { name = 'Paladin', check = 'isPaladin' },
        { name = 'Sorcerer', check = 'isSorcerer' },
        { name = 'Monk', check = 'isMonk' }
    }

    for _, vocation in ipairs(vocationNames) do
        local check = player[vocation.check]
        if check and check(player) then
            return findPresetIgnoringCase(vocation.name)
        end
    end

    return nil
end

local function getAutomaticPreset(player)
    -- Character-specific presets take priority. The vocation fallback makes
    -- the default Druid/Knight/Paladin/Sorcerer/Monk presets useful as-is.
    return findPresetIgnoringCase(player:getName()) or getCharacterVocationPreset(player)
end

local function updatePresetWidgets(preset)
    if panels.keybindsPanel and panels.keybindsPanel.presets then
        panels.keybindsPanel.presets.list:setCurrentOption(preset, true)
        updateKeybinds()
    end

    if panels.customHotkeys and panels.customHotkeys.presets then
        panels.customHotkeys.presets.list:setCurrentOption(preset, true)
        updateCustomHotkeys()
    end
end

local function applyAutomaticPreset(attempt)
    autoSwitchPresetEvent = nil

    if not g_game.isOnline() or not g_settings.getBoolean("autoSwitchPreset") then
        return
    end

    local player = g_game.getLocalPlayer()
    if not player or not player:getName() or player:getName() == '' then
        if attempt < 25 then
            autoSwitchPresetEvent = scheduleEvent(function()
                applyAutomaticPreset(attempt + 1)
            end, 200)
        end
        return
    end

    local preset = getAutomaticPreset(player)
    if not preset then
        -- The character name is available before vocation information on
        -- some protocols. Keep waiting so the vocation fallback can resolve.
        if attempt < 25 then
            autoSwitchPresetEvent = scheduleEvent(function()
                applyAutomaticPreset(attempt + 1)
            end, 200)
        else
            g_logger.warning(string.format(
                "[client_options] Auto-switch found no preset for character '%s' (vocation %s).",
                player:getName(), tostring(player:getVocation())))
        end
        return
    end

    if preset and (Keybind.currentPreset == preset or Keybind.selectPreset(preset)) then
        updatePresetWidgets(preset)
        g_settings.setValue("controls-preset-current", preset)

        if modules.game_actionbar and modules.game_actionbar.selectHotkeySet then
            if not modules.game_actionbar.selectHotkeySet(preset) then
                g_logger.warning(string.format("[client_options] Failed to sync action bar hotkey set '%s' on startup.", preset))
            end
        end
    end
end

function syncChatModePanels(chatMode)
    if syncKeybindsPanelChatMode then
        syncKeybindsPanelChatMode(chatMode)
    end
    if syncCustomHotkeysPanelChatMode then
        syncCustomHotkeysPanelChatMode(chatMode)
    end
end

function controller:onGameStart()
    configureClipRecording()
    if autoSwitchPresetEvent then
        removeEvent(autoSwitchPresetEvent)
    end

    -- onGameStart may fire while g_game still exposes the previous character
    -- name. Wait for the new local player object before resolving the preset.
    autoSwitchPresetEvent = scheduleEvent(function()
        applyAutomaticPreset(1)
    end, 100)

    -- When entering the game, the login screen buttons may have left 'pointerbutton'
    -- entries in the mouse cursor stack (from UIButton:onHoverChange). This makes
    -- g_mouse.isCursorChanged() return true, which blocks mapview.cpp from changing
    -- the animated cursor. We drain the stack here so cursor animations work immediately.
    if options.showAnimatedCursor.value then
        -- Pop any leftover cursors from the login screen buttons.
        -- We do this in a loop because multiple buttons could have been hovered.
        for _ = 1, 20 do
            if not g_mouse.isCursorChanged() then break end
            g_mouse.popCursor('pointerbutton')
            g_mouse.popCursor('window')
        end
    end

    -- Re-apply setCursorAnimations to ensure the map panel has the correct value.
    local gameMapPanel = modules.game_interface and modules.game_interface.getMapPanel()
    if gameMapPanel then
        gameMapPanel:setCursorAnimations(options.showAnimatedCursor.value)
    end

    if options.optimiseConnectionStability then
        setOption('optimiseConnectionStability', options.optimiseConnectionStability.value, true)
    end
    if type(applyAsyncTextureLoading) == 'function' then
        applyAsyncTextureLoading()
    end

    if applyOwnHUD then
        applyOwnHUD()
    end
    if applyOtherHUD then
        applyOtherHUD()
    end
end

function controller:onGameEnd()
    if recordingIndicator then
        recordingIndicator:hide()
    end
    configureClipRecording(true)
    if autoSwitchPresetEvent then
        removeEvent(autoSwitchPresetEvent)
        autoSwitchPresetEvent = nil
    end
end

function onTurnModifierCheckChange(widget)
    if not widget or widget._turnModifierLock then
        return
    end

    local parent = widget:getParent()
    if not parent then
        return
    end

    -- Radio-style: keep exactly one modifier selected.
    if not widget:isChecked() then
        local anyOther = false
        for _, id in ipairs(turnModifierIds) do
            if id ~= widget:getId() then
                local other = parent:getChildById(id)
                if other and other:isChecked() then
                    anyOther = true
                    break
                end
            end
        end
        if not anyOther then
            widget._turnModifierLock = true
            widget:setChecked(true)
            widget._turnModifierLock = false
            return
        end
        setOption(widget:getId(), false)
        return
    end

    for _, id in ipairs(turnModifierIds) do
        if id ~= widget:getId() then
            local other = parent:getChildById(id)
            if other then
                other._turnModifierLock = true
                if other:isChecked() then
                    other:setChecked(false)
                end
                other._turnModifierLock = false
            end
            setOption(id, false)
        end
    end

    setOption(widget:getId(), true)
end

function setOption(key, value, force)
    if not modules.game_interface then
        return
    end

    -- Ignore checkbox events fired while visually syncing Show Messages children.
    if showMessagesCascadeLock then
        return
    end

    local option = options[key]
    if option == nil then
        g_logger.warning(string.format("[client_options] Attempted to set unknown option: '%s'", key))
        return
    end

    if type(option) ~= 'table' then
        option = { value = option }
        options[key] = option
    end

    if option.normalize then value = option.normalize(value) end
    if not force and option.value == value then
        return
    end

    -- Update value before action so helpers like applyOwnHUD/applyOtherHUD
    -- read the new state (otherwise toggles apply inverted / stale values).
    option.value = value

    if option.action then
        option.action(value, options, controller, panels, extraWidgets, force)
    end


    -- Sync checkbox/scrollbar widgets across panels that share the same option id.
    -- Do not touch ComboBoxes here: setCurrentIndex/setCurrentOption retriggers
    -- onOptionChange and can freeze (e.g. mouseControlMode).
    for _, panel in pairs(panels) do
        if panel and not panel:isDestroyed() then
            local widget = panel:recursiveGetChildById(key)
            if widget then
                local styleClass = widget:getStyle().__class
                if styleClass == 'UICheckBox' or styleClass == 'QtCheckBox' then
                    -- Keep Show Messages children visually unchecked while master is off
                    -- (only in Game Window panel; Console shares some option ids).
                    if panel == panels.interfaceGameWindow
                        and key ~= 'showMessages'
                        and table.contains(GAME_WINDOW_MESSAGE_CHILDREN, key)
                        and options.showMessages and not options.showMessages.value then
                        widget:setChecked(false)
                        widget:setEnabled(false)
                        widget:setOpacity(0.5)
                    else
                        widget:setChecked(value)
                    end
                elseif styleClass == 'UIScrollBar' then
                    widget:setValue(value)
                elseif widget:recursiveGetChildById('valueBar') then
                    widget:recursiveGetChildById('valueBar'):setValue(value)
                end
            end
        end
    end

    g_settings.set(key, value)
    local recordingsPanel = panels.recordingsPanel
    if recordingsPanel and recordingChoices[key] then
        recordingsPanel:recursiveGetChildById(key):setCurrentOptionByData(value, true)
    end
    if key == 'clipRecordingEnabled' or (recordingChoices[key] and key ~= 'clipRecordingFormat') then
        configureClipRecording()
    end
    syncProtocolSoundSettings(key)
end

function openManageControlButtonsPage()
    if not controller.ui:isVisible() then
        show()
    end

    openOptionsCategory('Interface', 'Control Butt...')

    if modules.game_mainpanel and modules.game_mainpanel.initControlButtons then
        modules.game_mainpanel.initControlButtons()
    end
end

function setupOptionsMainButton()
    if not extraWidgets.optionsButtons then
        extraWidgets.optionsButtons = modules.game_mainpanel.addSpecialToggleButton('optionsMainButton', tr('Options'),
            '/images/options/button_options', toggle, true)
    end
    if extraWidgets.optionsButtons and Keybind.applyControlButtonTooltip then
        Keybind.applyControlButtonTooltip(extraWidgets.optionsButtons, 'optionsMainButton')
    end

    if not extraWidgets.manageControlButtonsButton then
        extraWidgets.manageControlButtonsButton = modules.game_mainpanel.addToggleButton(
            'manageControlButtons',
            tr('Manage Control Buttons'),
            '/images/options/button_control',
            openManageControlButtonsPage,
            false,
            9999
        )
        extraWidgets.manageControlButtonsButton:setOn(false)
        Keybind.applyControlButtonTooltip(extraWidgets.manageControlButtonsButton, 'manageControlButtons')
    end
end

function getOption(key)
    local option = options[key]
    if option == nil then
        g_logger.warning(string.format("[client_options] Attempted to get unknown option: '%s'", key))
        return nil
    end

    -- an option may either be a bare value or a table with an 'action'
    -- a plain "and/or" chain cannot be used here: a stored 'false' would fall
    -- through to 'option' and make every caller see a truthy table
    if type(option) == 'table' then
        return option.value
    end

    return option
end

function hasOption(key)
    return options[key] ~= nil
end

function getOptionKeys()
    local keys = {}
    for key in pairs(options) do
        table.insert(keys, key)
    end
    table.sort(keys)
    return keys
end

-- Safe boolean read for modules that must not treat nil as "on".
function getBoolOption(key, defaultValue)
    local value = getOption(key)
    if value == nil then
        if defaultValue == nil then
            return false
        end
        return defaultValue and true or false
    end
    return value and true or false
end

-- UI bar / arc animations only. Spell unlock animation is independent.
local ANIMATION_BAR_CHILDREN = {
    'showAnimationSkillBar',
    'showAnimationLevelBar',
    'showAnimationHealthBar',
    'showAnimationManaBar',
    'showAnimationHudHealthBar',
    'showAnimationHudManaBar',
    'showAnimationArcs',
    'uiBarAnimationSpeed',
}

local OUTFIT_ANIMATION_CHILDREN = {
    'showOutfitAnimationFloor',
    'showOutfitAnimationOutfit',
    'showOutfitAnimationAddon',
    'showOutfitAnimationMount',
    'showOutfitAnimationFamiliar',
    'outfitAnimationSpeed',
}

local SLIDE_ANIMATION_CHILDREN = {
    'showOptionsAnimation',
    'showStoreAnimation',
    'slideAnimationSpeed',
}

function isBarAnimationEnabled(optionKey)
    if not getBoolOption('showAnimationMaster', true) then
        return false
    end
    if optionKey then
        return getBoolOption(optionKey, true)
    end
    return true
end

function isOutfitAnimationEnabled(optionKey)
    if not getBoolOption('showOutfitAnimationMaster', true) then
        return false
    end
    if optionKey then
        return getBoolOption(optionKey, true)
    end
    return true
end

function isSlideAnimationEnabled(optionKey)
    if not getBoolOption('showSlideAnimationMaster', true) then
        return false
    end
    if optionKey then
        return getBoolOption(optionKey, true)
    end
    return true
end

function getOutfitAnimationDuration(baseMs)
    local speed = tonumber(getOption('outfitAnimationSpeed')) or 100
    if speed <= 0 then
        speed = 100
    end
    return math.max(80, math.floor((baseMs or 280) * (100 / speed) + 0.5))
end

function getSlideAnimationDuration(baseMs)
    local speed = tonumber(getOption('slideAnimationSpeed')) or 100
    if speed <= 0 then
        speed = 100
    end
    return math.max(80, math.floor((baseMs or 240) * (100 / speed) + 0.5))
end

function syncNameplateBarAnimation()
    if not g_gameConfig or not g_gameConfig.setAnimateNameplateHealth then
        return
    end
    g_gameConfig.setAnimateNameplateHealth(isBarAnimationEnabled('showAnimationHudHealthBar'))
    g_gameConfig.setAnimateNameplateMana(isBarAnimationEnabled('showAnimationHudManaBar'))
    if g_gameConfig.setUiBarAnimationSpeed then
        g_gameConfig.setUiBarAnimationSpeed(tonumber(getOption('uiBarAnimationSpeed')) or 100)
    end
end

-- Loaded on demand: parsing animation.otui (~375 lines) during boot is wasted
-- work for players that never open the panel.
function ensureGraphicsAnimationPanel()
    local panel = panels.graphicsAnimationPanel
    if panel and not panel:isDestroyed() then
        return panel
    end

    panel = g_ui.loadUI('styles/graphics/animation', controller.ui.optionsTabContent)
    if not panel then
        return nil
    end
    panel:hide()
    panels.graphicsAnimationPanel = panel

    -- setup() ran before this panel existed: sync its widgets with the
    -- current option values and re-apply the master enable states.
    for key, option in pairs(options) do
        local widget = panel:recursiveGetChildById(key)
        if widget then
            local styleClass = widget:getStyle().__class
            if styleClass == 'UICheckBox' or styleClass == 'QtCheckBox' then
                widget:setChecked(option.value and true or false)
            elseif styleClass == 'UIScrollBar' then
                widget:setValue(option.value)
            else
                local valueBar = widget:recursiveGetChildById('valueBar')
                if valueBar then
                    valueBar:setValue(option.value)
                end
            end
        end
    end
    applyAnimationMaster(getBoolOption('showAnimationMaster', true))
    applyOutfitAnimationMaster(getBoolOption('showOutfitAnimationMaster', true))
    applySlideAnimationMaster(getBoolOption('showSlideAnimationMaster', true))
    return panel
end

function applyAnimationMaster(enabled)
    local panel = panels.graphicsAnimationPanel
    if panel then
        for _, id in ipairs(ANIMATION_BAR_CHILDREN) do
            local widget = panel:recursiveGetChildById(id)
            if widget then
                widget:setEnabled(enabled and true or false)
            end
        end
    end
    syncNameplateBarAnimation()
end

function applyOutfitAnimationMaster(enabled)
    local panel = panels.graphicsAnimationPanel
    if panel then
        for _, id in ipairs(OUTFIT_ANIMATION_CHILDREN) do
            local widget = panel:recursiveGetChildById(id)
            if widget then
                widget:setEnabled(enabled and true or false)
            end
        end
    end
end

function applySlideAnimationMaster(enabled)
    local panel = panels.graphicsAnimationPanel
    if panel then
        for _, id in ipairs(SLIDE_ANIMATION_CHILDREN) do
            local widget = panel:recursiveGetChildById(id)
            if widget then
                widget:setEnabled(enabled and true or false)
            end
        end
    end
end

function applyOwnHUD(opts, panelTable)
    opts = opts or options
    panelTable = panelTable or panels
    local map = panelTable.gameMapPanel
    if not map then
        return
    end

    local ownEnabled = opts.ownHUDCharacter and opts.ownHUDCharacter.value
    if not ownEnabled then
        if map.setDrawPlayerBars then map:setDrawPlayerBars(false) end
        if map.setDrawPlayerNames then map:setDrawPlayerNames(false) end
        map:setDrawManaBar(false)
        map:setDrawOwnHarmonyBar(false)
        if g_gameConfig.isDrawingInformationByWidget() and modules.game_creatureinformation then
            modules.game_creatureinformation.toggleInformation()
        end
        return
    end

    local showBars = opts.showOwnBars and opts.showOwnBars.value
    local showHealth = opts.showOwnHealth and opts.showOwnHealth.value
    local showName = opts.showOwnName and opts.showOwnName.value
    local showMana = opts.showOwnMana and opts.showOwnMana.value
    local showHarmony = opts.displayHarmony and opts.displayHarmony.value

    -- Each of Health / Mana / Harmony is independent.
    -- Show Bars is only a master switch for those three.
    if not showBars then
        if map.setDrawPlayerBars then map:setDrawPlayerBars(false) end
        map:setDrawManaBar(false)
    else
        if map.setDrawPlayerBars then
            map:setDrawPlayerBars(showHealth)
        end
        map:setDrawManaBar(showMana)
    end
    if map.setDrawPlayerNames then
        map:setDrawPlayerNames(showName)
    end
    map:setDrawOwnHarmonyBar(showHarmony)

    -- Keep legacy displayMana key in sync.
    if opts.displayMana then
        opts.displayMana.value = showMana
        g_settings.set('displayMana', showMana)
    end

    if g_gameConfig.isDrawingInformationByWidget() and modules.game_creatureinformation then
        modules.game_creatureinformation.toggleInformation()
    end
end

function applyOtherHUD(opts, panelTable)
    opts = opts or options
    panelTable = panelTable or panels
    local map = panelTable.gameMapPanel
    if not map then
        return
    end

    local othersEnabled = opts.otherHUDCreatures and opts.otherHUDCreatures.value
    local namesEnabled = othersEnabled and opts.displayNames and opts.displayNames.value or false
    npcColor.setEnabled(namesEnabled)
    map:setDrawNames(namesEnabled)
    map:setDrawHealthBars(othersEnabled and opts.displayHealth and opts.displayHealth.value or false)
    if map.setDrawPartyManaBar then
        map:setDrawPartyManaBar(othersEnabled and opts.displayOtherMana and opts.displayOtherMana.value or false)
    end

    if g_gameConfig.isDrawingInformationByWidget() and modules.game_creatureinformation then
        modules.game_creatureinformation.toggleInformation()
    end
end

function applyShowMessagesCascade(enabled)
    local panel = panels.interfaceGameWindow
    if not panel then
        return
    end

    showMessagesCascadeLock = true
    for _, id in ipairs(GAME_WINDOW_MESSAGE_CHILDREN) do
        local widget = panel:recursiveGetChildById(id)
        if widget then
            widget:setEnabled(enabled)
            if enabled then
                local stored = options[id] and options[id].value
                if stored ~= nil then
                    widget:setChecked(stored and true or false)
                end
                widget:setOpacity(1.0)
            else
                -- Visual only: look unchecked while master is off, keep option.value.
                widget:setChecked(false)
                widget:setOpacity(0.5)
            end
        end
    end
    showMessagesCascadeLock = false
end

function resetGameWindow()
    setOption('displayText', true, true)
    setOption('showMessages', true, true)
    setOption('showPrivateMessagesInConsole', true, true)
    setOption('showPrivateMessagesOnScreen', true, true)
    setOption('potionSoundEffect', true, true)
    setOption('showSpells', true, true)
    setOption('spellsOthers', true, true)
    setOption('showHotkeyMessagesInConsole', true, true)
    setOption('showLootMessagesOnScreen', true, true)
    setOption('lootHighlight', true, true)
    setOption('showBoostedMessagesInConsole', true, true)
    setOption('trainingProgress', true, true)
    setOption('storeNotification', true, true)
    setOption('combatFrames', true, true)
    setOption('pvpFrames', true, true)
    setOption('markTargetVisually', 1, true)
end

function resetConsole()
    setOption('showInfoMessagesInConsole', true, true)
    setOption('showEventMessagesInConsole', true, true)
    setOption('showStatusMessagesInConsole', true, true)
    setOption('showOthersStatusMessagesInConsole', true, true)
    setOption('showTimestampsInConsole', true, true)
    setOption('showLevelsInConsole', true, true)
    setOption('enableChatHistory', true, true)
    setOption('showHighlightedUnderline', false, true)
end

function resetHUD()
    setOption('ownHUDCharacter', true, true)
    setOption('showOwnBars', true, true)
    setOption('showOwnName', true, true)
    setOption('showOwnHealth', true, true)
    setOption('showOwnMana', true, true)
    setOption('displayHarmony', true, true)
    setOption('otherHUDCreatures', true, true)
    setOption('displayNames', true, true)
    setOption('npcNameColor', npcColor.default, true)
    setOption('displayHealth', true, true)
    setOption('displayOtherMana', true, true)

    -- Arcs: Health + Mana on; Experience/Skill off (CIP-like defaults).
    setOption('healthCheckBox', true, true)
    setOption('manaCheckBox', true, true)
    setOption('showHealthManaCircle', true, true)
    setOption('harmonyCheckBox', true, true)
    setOption('experienceCheckBox', false, true)
    setOption('skillCheckBox', false, true)
    setOption('sizeBox', 2, true)
    setOption('distFromCenScrollbar', 0, true)
    setOption('opacityScrollbar', 35, true)

    setOption('showCustomisableStatusBars', true, true)
    setOption('showStatusBars', true, true)
    setOption('displayText', true, true)
    setOption('showNotificationBell', true, true)
    setOption('showPing', false, true)
    setOption('showPingPosition', 1, true)
    setOption('showConditionInfo', true, true)
    setOption('conditionIconSize', 2, true)

    local hudScaleDefault = g_platform.isMobile() and 2 or 0
    setOption('hudScale', hudScaleDefault, true)
    setOption('creatureInformationScale', hudScaleDefault, true)
    setOption('staticTextScale', hudScaleDefault, true)
    setOption('animatedTextScale', hudScaleDefault, true)

    if g_platform.isMobile() then
        setOption('rightJoystick', false, true)
    end
end

function shouldShowLootHighlightEffect()
    if g_settings.exists('lootHighlight') then
        return g_settings.getBoolean('lootHighlight')
    end
    return getBoolOption('lootHighlight', true)
end

function shouldShowCombatFrames()
    if g_settings.exists('combatFrames') then
        return g_settings.getBoolean('combatFrames')
    end
    return getBoolOption('combatFrames', true)
end

function shouldShowPvpFrames()
    if g_settings.exists('pvpFrames') then
        return g_settings.getBoolean('pvpFrames')
    end
    return getBoolOption('pvpFrames', true)
end

function resetGraphics()
    setOption('antialiasingMode', 2, true) -- Smooth Retro
    setOption('fullscreen', false, true)
    setOption('vsync', true, true)
    setOption('showFps', false, true)
    setOption('backgroundFrameRate', 100, true)
    setOption('optimizeFps', true, true)
    setOption('forceEffectOptimization', false, true)
    setOption('asyncTxtLoading', false, true)
    setOption('hdGraphics', false, true)
    setOption('hdScale', 2, true)
    setOption('dontStretchShrink', false, true)
end

function resetEffects()
    setOption('enableLights', true, true)
    setOption('ambientLight', 0, true)
    setOption('shadowFloorIntensity', 30, true)
    setOption('floorFading', 500, true)
    setOption('floorViewMode', 1, true)
    setOption('drawEffectOnTop', false, true)
    setOption('limitVisibleDimension', false, true)
    setOption('floatingEffect', false, true)
    setOption('setMissileAlphaScroll', 100, true)
    setOption('setOwnSpellEffectAlphaScroll', 90, true)
    setOption('setOtherPlayerSpellEffectAlphaScroll', 100, true)
    setOption('setCreatureSpellEffectAlphaScroll', 60, true)
    setOption('setBossAreaCreatureEffectAlphaScroll', 100, true)
end

function resetAnimation()
    setOption('showAnimationMaster', true, true)
    setOption('showDeathAnimation', true, true)
    setOption('showAnimationSkillBar', true, true)
    setOption('showAnimationLevelBar', true, true)
    setOption('showAnimationHealthBar', true, true)
    setOption('showAnimationManaBar', true, true)
    setOption('showAnimationHudHealthBar', true, true)
    setOption('showAnimationHudManaBar', true, true)
    setOption('showAnimationArcs', true, true)
    setOption('showSpellAnimation', true, true)
    setOption('showActionBarMaster', true, true)
    setOption('showAnimationDrag', true, true)
    setOption('showOptionsFrameAnimation', true, true)
    setOption('uiBarAnimationSpeed', 100, true)
    setOption('showOutfitAnimationMaster', true, true)
    setOption('showOutfitAnimationFloor', true, true)
    setOption('showOutfitAnimationOutfit', true, true)
    setOption('showOutfitAnimationAddon', true, true)
    setOption('showOutfitAnimationMount', true, true)
    setOption('showOutfitAnimationFamiliar', true, true)
    setOption('outfitAnimationSpeed', 100, true)
    setOption('showSlideAnimationMaster', true, true)
    setOption('showOptionsAnimation', true, true)
    setOption('showStoreAnimation', true, true)
    setOption('slideAnimationSpeed', 100, true)
end

function resetActionBars()
    setOption('freeActionBarPlacement', false, true)
    setOption('allActionBar13', true, true)
    setOption('actionBarShowBottom1', true, true)
    setOption('actionBarShowBottom2', false, true)
    setOption('actionBarShowBottom3', false, true)
    setOption('allActionBar46', false, true)
    setOption('actionBarShowLeft1', false, true)
    setOption('actionBarShowLeft2', false, true)
    setOption('actionBarShowLeft3', false, true)
    setOption('allActionBar79', false, true)
    setOption('actionBarShowRight1', false, true)
    setOption('actionBarShowRight2', false, true)
    setOption('actionBarShowRight3', false, true)
    setOption('showAssignedHKButton', true, true)
    setOption('showHKObjectsBars', true, true)
    setOption('showSpellParameters', true, true)
    setOption('graphicalCooldown', true, true)
    setOption('cooldownSecond', true, true)
    setOption('showSpellAnimation', true, true)
    setOption('autoAssignSpell', true, true)
    setOption('actionTooltip', true, true)
end

function resetInterface()
    setOption('enableHighlightMouseTarget', true, true)
    setOption('nativeCursor', false, true)
    setOption('showAnimatedCursor', true, true)
    setOption('showDragIcon', true, true)
    setOption('showLeftPanel', true, true)
    setOption('showRightExtraPanel', false, true)
    setOption('showSpellGroupCooldowns', true, true)
    setOption('showInfoBanner', true, true)
    setOption('crosshair', 'animation', true)
    setOption('framesRarity', 'frames', true)
    setOption('showExpiryInInvetory', true, true)
    setOption('showBlessingInventoryHighlight', false, true)
    setOption('showExpiryInContainers', true, true)
    setOption('showExpiryOnUnusedItems', true, true)
end

function resetControls()
    setOption('mouseControlMode', 0, true)
    setOption('lootControlMode', 0, true)
    setOption('alwaysTurnTowardsMoveDirection', true, true)
    setOption('moveStack', false, true)
    setOption('openMinimized', false, true)
    resetWalkAndKeyboardDelays()
end

function resetGameplay()
    setOption('allowInspect', false, true)
    setOption('smartWalk', false, true)
    setOption('dashWalk', true, true)
    setOption('preciseControl', false, true)
    setOption('autoChaseOverride', true, true)
    setOption('talkOnRightClick', false, true)
    setOption('quickAllCorpses', false, true)
end

function applyAsyncTextureLoading()
    if not g_app or not g_app.setLoadingAsyncTexture then
        return
    end

    -- Quick Login prioritizes entering the world ASAP (async textures).
    -- Graphics "Async texture loading" also requests async. Either one enables it.
    local wantAsync = false
    if options.quickLogin and options.quickLogin.value then
        wantAsync = true
    end
    if options.asyncTxtLoading and options.asyncTxtLoading.value then
        wantAsync = true
    end

    -- Protobuf always forces async; encrypted clients block it (handled in C++).
    if g_game and g_game.isUsingProtobuf and g_game.isUsingProtobuf() then
        wantAsync = true
    elseif g_app.isEncrypted and g_app.isEncrypted() then
        wantAsync = false
        local asyncWidget = panels.graphicsPanel and panels.graphicsPanel:recursiveGetChildById('asyncTxtLoading')
        if asyncWidget then
            asyncWidget:setEnabled(false)
            asyncWidget:setChecked(false)
        end
    end

    g_app.setLoadingAsyncTexture(wantAsync)
end

function resetMisc()
    setOption('storeAskBeforeBuyingProducts', true, true)
    setOption('stowContainer', true, true)
    setOption('stayLoggedInforSession', false, true)
    setOption('optimiseConnectionStability', true, true)
    setOption('quickLogin', true, true)
end

function resetWalkAndKeyboardDelays()
    -- Defaults from data_options.lua (walk delays + keyboard delay only).
    setOption('keyboardDelay', 120, true)
    setOption('useDefaultKeyboardDelay', true, true)
    setOption('walkTurnDelay', 100, true)
    setOption('walkFirstStepDelay', 80, true)
    setOption('walkCtrlTurnDelay', 100, true)
    setOption('walkTeleportDelay', 200, true)
    setOption('walkStairsDelay', 200, true)
end

function getKeyboardDelay()
    if getOption('useDefaultKeyboardDelay') then
        return 250
    end
    return getOption('keyboardDelay') or 120
end

function getKeyboardDelayTextColor(delay, useDefault)
    if useDefault then
        return '#ff4444ff'
    end
    if delay < 50 then
        return '#ff4444ff'
    elseif delay >= 250 then
        return '#ffffffff'
    end
    return '#df9f4fff'
end

function show()
    controller.ui:show()
    controller.ui:raise()
    controller.ui:focus()
end

function showMinimapOptions()
    if not controller.ui then
        return
    end

    show()
    for _, category in ipairs(controller.ui.optionsTabBar:getChildren()) do
        if category.open == 'minimapPanel' and category.Button then
            category.Button:onClick()
            return
        end
    end
end

function showCustomHotkeys()
    if not controller or not controller.ui then
        return
    end

    show()

    scheduleEvent(function()
        local controlsCategory = controller.ui.optionsTabBar:getChildByIndex(1)
        if controlsCategory and controlsCategory.Button then
            controlsCategory.Button:onClick()
            local customHotkeysCategory = controlsCategory:getChildById(2)
            if customHotkeysCategory and customHotkeysCategory.Button then
                customHotkeysCategory.Button:onClick()
            end
        elseif panels.customHotkeys then
            if controller.ui.selectedOption then
                controller.ui.selectedOption:hide()
            end
            panels.customHotkeys:show()
            panels.customHotkeys:setVisible(true)
            controller.ui.selectedOption = panels.customHotkeys
        end

        updateCustomHotkeys()
    end, 1)
end

function hide()
    npcColor.close()
    -- Save all settings when closing the options window
    if cancelGeneralHotkeyInlineEdit then
        cancelGeneralHotkeyInlineEdit()
    end
    if extraWidgets.optionsButton then
        extraWidgets.optionsButton:setOn(false)
    end
    if cancelCustomHotkeyInlineEdit then
        cancelCustomHotkeyInlineEdit()
    end
    commitRenderBackendChange()
    g_settings.save()
    cancelCategoryAnimations()
    controller.ui:hide()
end

function saveOptions()
    commitRenderBackendChange()
    g_settings.save()
end

function toggle()
    if controller.ui:isVisible() then
        hide()
        return
    end
    if not controller.ui.openedCategory then
        local firstCategory = controller.ui.optionsTabBar:getChildByIndex(1)
        controller.ui.openedCategory = firstCategory
        firstCategory.Button:onClick()
        local panelToShow = panels[firstCategory.open]
        if panelToShow then
            panelToShow:show()
            controller.ui.selectedOption = panelToShow
        end
    end
    show()
    if controller.ui.selectedOption == panels.keybindsPanel and updateKeybinds then
        updateKeybinds()
    elseif refreshGeneralHotkeysListIfNeeded then
        refreshGeneralHotkeysListIfNeeded()
    end
    updateCustomHotkeys()
end

function addTab(name, panel, icon)
    -- deprecated: options use addButton categories instead of tabs
end

function removeTab(v)
    -- deprecated: options use addButton categories instead of tabs
end

local CATEGORY_BASE_HEIGHT = 22
local SUBCATEGORY_HEIGHT = 20
local SUBCATEGORY_FIRST_MARGIN = 20
local SUBCATEGORY_GAP = 1

local function getCategoryOpenedSize(subCount)
    if not subCount or subCount <= 0 then
        return CATEGORY_BASE_HEIGHT
    end

    return SUBCATEGORY_FIRST_MARGIN + subCount * SUBCATEGORY_HEIGHT + (subCount - 1) * SUBCATEGORY_GAP
end

local function refreshCategorySizes(parent)
    if not parent or not parent.subCategories then
        return
    end

    local subCount = #parent.subCategories
    parent.subCategoriesSize = subCount
    parent.closedSize = CATEGORY_BASE_HEIGHT
    parent.openedSize = getCategoryOpenedSize(subCount)

    if parent.opened then
        parent:setHeight(parent.openedSize)
    end
end
local CATEGORY_ARROW_CLOSED = "/images/ui/icon-arrow7x7-right"
local CATEGORY_ARROW_OPEN = "/images/ui/icon-arrow7x7-down"
local CATEGORY_ACCORDION_MS = 240
local CATEGORY_SELECTION_GLOW_MS = 450

local function getCategorySelectionGlow(button)
    if not button or button:isDestroyed() then
        return nil
    end
    local glow = button.selectionGlow
    if not glow or glow:isDestroyed() then
        return nil
    end
    return glow
end

local function supportsCategorySelectionGlow(glow)
    return glow and glow.setFrameOnly and glow.setHoldCompleteFrame and glow.setProgressStyle
end

local function stopCategorySelectionGlow(button)
    local glow = getCategorySelectionGlow(button)
    if not glow then
        return
    end

    glow:stop()
    if glow.setHoldCompleteFrame then
        glow:setHoldCompleteFrame(false)
    end
    glow:setPercent(100)
end

local function playCategorySelectionGlow(button)
    if not button or button:isDestroyed() then
        return
    end

    local previous = controller.ui.selectedCategoryButton
    if previous and previous ~= button then
        stopCategorySelectionGlow(previous)
    end
    controller.ui.selectedCategoryButton = button

    if not getBoolOption('showOptionsFrameAnimation', true) then
        stopCategorySelectionGlow(button)
        return
    end

    local glow = getCategorySelectionGlow(button)
    if not supportsCategorySelectionGlow(glow) then
        return
    end

    glow:setFrameOnly(true)
    glow:setHoldCompleteFrame(true)
    glow:setProgressStyle(1)
    glow:showProgress(true)
    glow:showTime(false)
    glow:setDuration(CATEGORY_SELECTION_GLOW_MS)
    glow:start()
end

function applyOptionsFrameAnimation(enabled)
    local button = controller.ui and controller.ui.selectedCategoryButton
    if not button or button:isDestroyed() then
        return
    end

    if enabled and button:isChecked() then
        playCategorySelectionGlow(button)
    else
        stopCategorySelectionGlow(button)
    end
end

local function setCategoryArrow(button, isOpen)
    if not button or not button.Arrow then
        return
    end
    button.Arrow:setVisible(true)
    button.Arrow:setImageSource(isOpen and CATEGORY_ARROW_OPEN or CATEGORY_ARROW_CLOSED)
end

local function ensureCategorySizes(parent)
    refreshCategorySizes(parent)
end

local function setSubCategoriesVisible(parent, isOpen, opacity)
    opacity = opacity == nil and 1 or opacity
    for subId, _ in ipairs(parent.subCategories) do
        local subWidget = parent:getChildById(subId)
        if subWidget and not subWidget:isDestroyed() then
            subWidget:setVisible(isOpen)
            subWidget:setOpacity(opacity)
        end
    end
end

local function toggleSubCategories(parent, isOpen)
    if not parent or not parent.subCategories then
        return
    end

    ensureCategorySizes(parent)
    parent:setClipping(false)
    parent.opened = isOpen
    setCategoryArrow(parent.Button, isOpen)

    local from = parent:getHeight() or parent.closedSize
    local to = isOpen and parent.openedSize or parent.closedSize
    if not from or not to then
        parent:setHeight(isOpen and (parent.openedSize or from) or (parent.closedSize or from))
        setSubCategoriesVisible(parent, isOpen, 1)
        return
    end

    if isOpen then
        setSubCategoriesVisible(parent, true, 0)
    end

    local animated = isSlideAnimationEnabled('showOptionsAnimation')
    local duration = getSlideAnimationDuration(CATEGORY_ACCORDION_MS)

    if not animated or not g_effects or math.abs(to - from) < 1 then
        if g_effects then
            g_effects.cancelValue(parent)
        end
        parent:setHeight(to)
        setSubCategoriesVisible(parent, isOpen, 1)
        return
    end

    g_effects.cancelValue(parent)
    g_effects.animateValue(parent, from, to, duration, function(height)
        if not parent or parent:isDestroyed() then
            return
        end

        parent:setHeight(math.floor(height + 0.5))

        local span = to - from
        local t = math.abs(span) < 0.01 and 1 or ((height - from) / span)
        t = math.max(0, math.min(1, t))

        for subId, _ in ipairs(parent.subCategories) do
            local subWidget = parent:getChildById(subId)
            if subWidget and not subWidget:isDestroyed() then
                subWidget:setOpacity(isOpen and t or (1 - t))
            end
        end

        if math.abs(height - to) < 0.5 then
            if isOpen then
                setSubCategoriesVisible(parent, true, 1)
            else
                setSubCategoriesVisible(parent, false, 1)
            end
        end
    end)
end

-- Stops in-flight category animations (selection glow + accordion tween)
-- so no timers keep ticking while the window is hidden or terminating.
function cancelCategoryAnimations()
    local ui = controller and controller.ui
    if not ui or ui:isDestroyed() then
        return
    end

    local glow = getCategorySelectionGlow(ui.selectedCategoryButton)
    if glow and glow.stop then
        -- Keep holdCompleteFrame so the selection frame is intact on reopen.
        glow:stop()
        if glow.setPercent then
            glow:setPercent(100)
        end
    end

    if not g_effects or not ui.optionsTabBar then
        return
    end
    for _, category in ipairs(ui.optionsTabBar:getChildren()) do
        if category.subCategories and category.valueEvent then
            g_effects.cancelValue(category)
            local target = category.opened and category.openedSize or category.closedSize
            if target then
                category:setHeight(math.floor(target + 0.5))
            end
            setSubCategoriesVisible(category, category.opened and true or false, 1)
        end
    end
end

local function close(parent)
    if parent.subCategories then
        toggleSubCategories(parent, false)
    end
end

local function open(parent)
    local oldOpen = controller.ui.openedCategory
    if oldOpen and oldOpen ~= parent then
        close(oldOpen)
    end
    toggleSubCategories(parent, true)
    controller.ui.openedCategory = parent
end

function selectCharacterPage()
    local selectedOption = controller.ui.selectedOption
    if selectedOption then
        selectedOption:hide()
    end
    if controller.ui.InfoBase then
        controller.ui.InfoBase:setVisible(true)
        controller.ui.InfoBase:show()
    end
end

local function createSubWidget(parent, subId, subButton)
    local subWidget = g_ui.createWidget("OptionsCategory", parent)
    subWidget:setId(subId)
    subWidget.Button.Icon:setIcon(subButton.icon)
    subWidget.Button.Title:setText(subButton.text)
    subWidget.Button.Title:setFont('Verdana Bold-11px')
    subWidget.Button.Title:setHeight(15)
    subWidget:setImageSource("")
    subWidget:setImageBorder(0)
    subWidget:setHeight(SUBCATEGORY_HEIGHT)
    subWidget.Button:setChecked(false)
    subWidget:setVisible(false)
    subWidget.open = subButton.open
    subWidget.callbackFunc = subButton.callbackFunc

    function subWidget.Button.onClick()
        local selectedOption = controller.ui.selectedOption
        closeCharacterButtons()
        parent.Button:setChecked(false)
        setCategoryArrow(parent.Button, true)
        subWidget.Button:setChecked(true)
        subWidget.Button.Arrow:setVisible(true)
        subWidget.Button.Arrow:setImageSource("/images/ui/icon-arrow7x7-right")
        playCategorySelectionGlow(subWidget.Button)

        if selectedOption then
            selectedOption:hide()
        end

        -- Allow lazy panels (e.g. Screenshots) to create themselves before show.
        if subWidget.callbackFunc then
            subWidget.callbackFunc()
        end

        local panelToShow = panels[subWidget.open]
        if panelToShow then
            panelToShow:show()
            panelToShow:setVisible(true)
            controller.ui.selectedOption = panelToShow
            if subWidget.open == 'keybindsPanel' and updateKeybinds then
                updateKeybinds()
            end
        else
            g_logger.error(string.format('[client_options] Missing options panel for subcategory "%s" (%s)',
                tostring(subWidget.Button.Title:getText()), tostring(subWidget.open)))
        end
    end

    subWidget:addAnchor(AnchorHorizontalCenter, "parent", AnchorHorizontalCenter)
    if subId == 1 then
        subWidget:addAnchor(AnchorTop, "parent", AnchorTop)
        subWidget:setMarginTop(20)
    else
        subWidget:addAnchor(AnchorTop, "prev", AnchorBottom)
        subWidget:setMarginTop(1)
    end

    return subWidget
end

function configureCharacterCategories()
    controller.ui.selectedCategoryButton = nil
    controller.ui.openedCategory = nil
    controller.ui.optionsTabBar:destroyChildren()

    for id, button in ipairs(buttons) do
        local widget = g_ui.createWidget("OptionsCategory", controller.ui.optionsTabBar)
        widget:setId(id)
        widget.Button.Icon:setIcon(button.icon)
        if button.open == "recordingsPanel" then
            widget.Button.Icon:setSize({width = 16, height = 16})
            widget.Button.Icon:setIconSize({width = 16, height = 16})
            widget.Button.Icon:setMarginLeft(6)
            widget.Button.Title:setMarginLeft(25)
            widget.Button.Title:setMarginRight(7)
        end
        widget.Button.Title:setText(button.text)
        widget.open = button.open

        if button.subCategories then
            widget.subCategories = button.subCategories
            widget.subCategoriesSize = #button.subCategories
            setCategoryArrow(widget.Button, false)

            for subId, subButton in ipairs(button.subCategories) do
                local subWidget = createSubWidget(widget, subId, subButton)
                if button.text == "Controls" or subButton.text == "Control Butt..." then
                    -- Leave room for the selection arrow without truncating
                    -- longer labels (General/Custom Hotk..., Control Butt...).
                    subWidget.Button.Title:setMarginLeft(4)
                    subWidget.Button.Title:setMarginRight(16)
                end
            end
        end

        widget:addAnchor(AnchorHorizontalCenter, "parent", AnchorHorizontalCenter)
        if id == 1 then
            widget:addAnchor(AnchorTop, "parent", AnchorTop)
            widget:setMarginTop(10)
        else
            widget:addAnchor(AnchorTop, "prev", AnchorBottom)
            widget:setMarginTop(10)
        end

        function widget.Button.onClick()
            local parent = widget
            local oldOpen = controller.ui.openedCategory

            if oldOpen and oldOpen ~= parent then
                if oldOpen.Button then
                    oldOpen.Button:setChecked(false)
                    setCategoryArrow(oldOpen.Button, false)
                end

                close(oldOpen)
            end

            if parent.subCategories then
                refreshCategorySizes(parent)

                if not parent.opened then
                    open(parent)
                else
                    setCategoryArrow(parent.Button, true)
                end
            end

            widget.Button:setChecked(true)
            if parent.subCategoriesSize then
                setCategoryArrow(widget.Button, true)
            end

            if controller.ui.selectedOption then
                controller.ui.selectedOption:hide()
            end

            local panelToShow = panels[parent.open]
            if panelToShow then
                closeCharacterButtons()
                panelToShow:show()
                panelToShow:setVisible(true)
                controller.ui.selectedOption = panelToShow
            else
                print("Error: panelToShow is nil or does not exist in panels")
            end

            playCategorySelectionGlow(widget.Button)
            controller.ui.openedCategory = parent
        end
    end
end

function closeCharacterButtons()
    for i = 1, controller.ui.optionsTabBar:getChildCount() do
        local widget = controller.ui.optionsTabBar:getChildByIndex(i)
        if widget and widget.subCategories then
            for subId, _ in ipairs(widget.subCategories) do
                local subWidget = widget:getChildById(subId)
                if subWidget and subWidget.Button then
                    stopCategorySelectionGlow(subWidget.Button)
                    if controller.ui.selectedCategoryButton == subWidget.Button then
                        controller.ui.selectedCategoryButton = nil
                    end
                    subWidget.Button:setChecked(false)
                    subWidget.Button.Arrow:setVisible(false)
                end
            end
        end
    end
end

function createCategory(text, icon, openPanel, subCategories)
    local newCategory = {
        text = text,
        icon = icon,
        open = type(openPanel) == "string" and openPanel or getPanelName(openPanel),
        subCategories = subCategories
    }
    table.insert(buttons, newCategory)
    if type(openPanel) ~= "string" then
        panels[getPanelName(openPanel)] = openPanel
    end
    configureCharacterCategories()
end

function removeCategory(categoryText, subcategoryText)
    for i, category in ipairs(buttons) do
        if category.text == categoryText then
            if subcategoryText then
                if category.subCategories then
                    for j, subcategory in ipairs(category.subCategories) do
                        if subcategory.text == subcategoryText then
                            panels[subcategory.open] = nil
                            table.remove(category.subCategories, j)
                            break
                        end
                    end
                end
            else
                panels[category.open] = nil
                if category.subCategories then
                    for _, subcategory in ipairs(category.subCategories) do
                        panels[subcategory.open] = nil
                    end
                end
                table.remove(buttons, i)
            end
            configureCharacterCategories()
            return
        end
    end
end

function removeButton(categoryText, buttonText)
    for _, category in ipairs(buttons) do
        if category.text == categoryText then
            if category.subCategories then
                for i, subcategory in ipairs(category.subCategories) do
                    if subcategory.text == buttonText then
                        panels[subcategory.open] = nil
                        table.remove(category.subCategories, i)
                        configureCharacterCategories()
                        return
                    end
                end
            end
        end
    end
end

function addButton(categoryText, buttonText, openPanel, callback)
    for _, category in ipairs(buttons) do
        if category.text == categoryText then
            if not category.subCategories then
                category.subCategories = {}
            end
            local panelName = type(openPanel) == "string" and openPanel or getPanelName(openPanel)
            table.insert(category.subCategories, {
                text = buttonText,
                open = panelName,
                callbackFunc = callback
            })
            if type(openPanel) ~= "string" then
                panels[panelName] = openPanel
            end
            configureCharacterCategories()
            return
        end
    end
end

function getPanelName(panel)
    for name, p in pairs(panels) do
        if p == panel then
            return name
        end
    end
    return "panel_" .. tostring(panel):match("userdata: 0x(%x+)")
end

function addSubcategoryToCategory(categoryText, newSubcategory)
    addButtonToCategory(categoryText, newSubcategory)
end

function getPanel()
    return controller.ui.optionsTabContent
end

function cycleHotkeyPreset()
    local presets = Keybind and Keybind.presets
    if not presets or #presets == 0 then
        return
    end

    local currentIdx = 1
    for i, preset in ipairs(presets) do
        if preset == Keybind.currentPreset then
            currentIdx = i
            break
        end
    end

    local nextIdx = currentIdx % #presets + 1
    local nextPreset = presets[nextIdx]
    if not nextPreset or nextPreset == Keybind.currentPreset then
        return
    end

    Keybind.selectPreset(nextPreset)
    if panels and panels.keybindsPanel and panels.keybindsPanel.presets and panels.keybindsPanel.presets.list then
        panels.keybindsPanel.presets.list:setCurrentOption(nextPreset, true)
        if updateKeybinds then
            updateKeybinds()
        end
    end
    if panels and panels.customHotkeys and panels.customHotkeys.presets and panels.customHotkeys.presets.list then
        panels.customHotkeys.presets.list:setCurrentOption(nextPreset, true)
        if updateCustomHotkeys then
            updateCustomHotkeys()
        end
    end
    if modules.game_actionbar and modules.game_actionbar.selectHotkeySet then
        modules.game_actionbar.selectHotkeySet(nextPreset)
    end
end

function openOptionsCategory(category, subcategory)
    if not controller.ui:isVisible() then
        show()
    end
    for i = 1, controller.ui.optionsTabBar:getChildCount() do
        local widget = controller.ui.optionsTabBar:getChildByIndex(i)
        if widget and widget.Button.Title:getText() == category then
            widget.Button:onClick()
            if subcategory and widget.subCategories then
                for subId, _ in ipairs(widget.subCategories) do
                    local subWidget = widget:getChildById(subId)
                    if subWidget and subWidget.Button.Title:getText() == subcategory then
                        subWidget.Button:onClick()
                        return true
                    end
                end
            end
            return true
        end
    end
    return false
end
