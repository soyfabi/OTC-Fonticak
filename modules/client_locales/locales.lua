dofile 'neededtranslations'

-- private variables
local defaultLocaleName = 'en'
local installedLocales
local currentLocale
local localesWindow

function sendLocale(localeName)
    local protocolGame = g_game.getProtocolGame()
    if protocolGame then
        protocolGame:sendExtendedOpcode(ExtendedIds.Locale, localeName)
        return true
    end
    return false
end

function closeWindow()
    if localesWindow then
        localesWindow:destroy()
    end
end

local function setupLanguageButton(button, locale)
    local active = locale == currentLocale
    button.flag:setImageSource('/images/flags/' .. locale.name)
    button.caption:setText(locale.languageName)
    button.selected:setVisible(active)

    local progress = 0
    local function updateHover(value)
        progress = value
        local size = 68 + 2 * math.floor(value * 5 + 0.5)
        button.flag:setSize({ width = size, height = size })
        button.flag:setMarginTop(9 - math.floor(value * 7 + 0.5))
        button.highlight:setOpacity(active and 0.55 + value * 0.45 or value)
    end

    local function updateColors(hovered)
        button:setBorderColor(hovered and '#ffe19a' or active and '#dca743' or '#514b41')
        button.caption:setColor(hovered and '#ffffff' or active and '#ffda85' or '#dedbd4')
    end

    updateColors(false)
    updateHover(0)
    button.onHoverChange = function(_, hovered)
        updateColors(hovered)
        g_effects.animateValue(button, progress, hovered and 1 or 0, 160, updateHover)
    end
    button.onClick = function()
        selectFirstLocale(locale.name)
    end
    button.onDestroy = g_effects.cancelValue
end

function createWindow()
    if localesWindow then
        localesWindow:raise()
        localesWindow:focus()
        return
    end

    local locales = {}
    for _, locale in pairs(installedLocales) do
        table.insert(locales, locale)
    end
    table.sort(locales, function(a, b)
        return a.languageName < b.languageName
    end)
    if #locales == 0 then
        return
    end

    local window = g_ui.displayUI('locales')
    localesWindow = window
    local dialog = window.dialog
    local panel = dialog.localesPanel
    local gap = 10
    local width, height
    local columns = math.min(#locales, 3)

    for index, locale in ipairs(locales) do
        local button = g_ui.createWidget('LocalesButton', panel)
        if index == 1 then
            width, height = button:getWidth(), button:getHeight()
        end
        local row = math.floor((index - 1) / columns)
        local column = (index - 1) % columns
        local rowCount = math.min(columns, #locales - row * columns)
        button:setMarginLeft((column + (columns - rowCount) / 2) * (width + gap))
        button:setMarginTop(row * (height + gap))
        setupLanguageButton(button, locale)
    end

    local panelWidth = columns * (width + gap) - gap
    local panelHeight = math.ceil(#locales / columns) * (height + gap) - gap
    panel:setSize({ width = panelWidth, height = panelHeight })
    dialog:setSize({ width = math.max(320, panelWidth + 36), height = panelHeight + 77 })

    window.onDestroy = function()
        g_effects.cancelValue(window)
        if localesWindow == window then
            localesWindow = nil
        end
    end
    window:raise()
    window:focus()
    g_effects.animateValue(window, 0, 1, 230, function(progress)
        window:setOpacity(progress)
        dialog:setMarginTop(math.floor(24 * (1 - progress)))
    end)
end

function selectFirstLocale(name)
    closeWindow()
    if setLocale(name) then
        g_modules.reloadModules()
    end
end

-- hooked functions
function onGameStart()
    sendLocale(currentLocale.name)
end

function onExtendedLocales(protocol, opcode, buffer)
    local locale = installedLocales[buffer]
    if locale and setLocale(locale.name) then
        g_modules.reloadModules()
    end
end

-- public functions
function init()
    installedLocales = {}

    installLocales('/locales')

    local userLocaleName = g_settings.get('locale', 'false')
    if userLocaleName ~= 'false' and setLocale(userLocaleName) then
        pdebug('Using configured locale: ' .. userLocaleName)
    else
        setLocale(defaultLocaleName)
        if g_app.hasUpdater() then
            connect(g_app, {
                onUpdateFinished = createWindow,
            })
        else
            connect(g_app, {
                onRun = createWindow,
            })
        end
    end

    ProtocolGame.registerExtendedOpcode(ExtendedIds.Locale, onExtendedLocales)
    connect(g_game, {
        onGameStart = onGameStart
    })
end

function terminate()
    closeWindow()
    installedLocales = nil
    currentLocale = nil

    ProtocolGame.unregisterExtendedOpcode(ExtendedIds.Locale)
    if g_app.hasUpdater() then
        disconnect(g_app, {
            onUpdateFinished = createWindow,
        })
    else
        disconnect(g_app, {
            onRun = createWindow,
        })
    end
    disconnect(g_game, {
        onGameStart = onGameStart
    })
end

function generateNewTranslationTable(localename)
    local locale = installedLocales[localename]
    for _i, k in pairs(neededTranslations) do
        local trans = locale.translation[k]
        k = k:gsub('\n', '\\n')
        k = k:gsub('\t', '\\t')
        k = k:gsub('\"', '\\\"')
        if trans then
            trans = trans:gsub('\n', '\\n')
            trans = trans:gsub('\t', '\\t')
            trans = trans:gsub('\"', '\\\"')
        end
        if not trans then
            print('    ["' .. k .. '"]' .. ' = false,')
        else
            print('    ["' .. k .. '"]' .. ' = "' .. trans .. '",')
        end
    end
end

function installLocale(locale)
    if not locale or not locale.name then
        error('Unable to install locale.')
    end

    if _G.allowedLocales and not _G.allowedLocales[locale.name] then
        return
    end

    if locale.name ~= defaultLocaleName then
        local updatesNamesMissing = {}
        for _, k in pairs(neededTranslations) do
            if locale.translation[k] == nil then
                updatesNamesMissing[#updatesNamesMissing + 1] = k
            end
        end

        if #updatesNamesMissing > 0 then
            pdebug('Locale \'' .. locale.name .. '\' is missing ' .. #updatesNamesMissing .. ' translations.')
            for _, name in pairs(updatesNamesMissing) do
                pdebug('["' .. name .. '"] = \"\",')
            end
        end
    end

    local installedLocale = installedLocales[locale.name]
    if installedLocale then
        for word, translation in pairs(locale.translation) do
            installedLocale.translation[word] = translation
        end
    else
        installedLocales[locale.name] = locale
    end
end

function installLocales(directory)
    dofiles(directory)
end

function setLocale(name)
    local locale = installedLocales[name]
    if locale == currentLocale then
        g_settings.set('locale', name)
        return
    end
    if not locale then
        pwarning('Locale ' .. name .. ' does not exist.')
        return false
    end
    if currentLocale then
        sendLocale(locale.name)
    end
    currentLocale = locale
    g_settings.set('locale', name)
    if onLocaleChanged then
        onLocaleChanged(name)
    end
    return true
end

function getInstalledLocales()
    return installedLocales
end

function getCurrentLocale()
    return currentLocale
end

-- global function used to translate texts
function _G.tr(text, ...)
    if currentLocale then
        if tonumber(text) and currentLocale.formatNumbers then
            local number = tostring(text):split('.')
            local out = ''
            local reverseNumber = number[1]:reverse()
            for i = 1, #reverseNumber do
                out = out .. reverseNumber:sub(i, i)
                if i % 3 == 0 and i ~= #number then
                    out = out .. currentLocale.thousandsSeperator
                end
            end

            if number[2] then
                out = number[2] .. currentLocale.decimalSeperator .. out
            end
            return out:reverse()
        elseif tostring(text) then
            local translation = currentLocale.translation[text]
            if not translation then
                if translation == nil then
                    if currentLocale.name ~= defaultLocaleName then
                        pdebug('Unable to translate: \"' .. text .. '\"')
                    end
                end
                translation = text
            end
            return string.format(translation, ...)
        end
    end
    return text
end
