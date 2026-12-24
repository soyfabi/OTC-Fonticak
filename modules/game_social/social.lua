local BUTTON_ID = 'friendsDialog'
local socialButton, window
local groups = {}
local vocations = { 'Druid', 'Knight', 'Paladin', 'Sorcerer', 'Monk' }
local activities = { 'Boss', 'Hunt', 'Quest', 'Other' }

-- Coordinates are relative to the section, so anchors follow the window when dragged.
local function place(parent, style, x, y, width, height, id)
    local w = g_ui.createWidget(style, parent)
    if id then w:setId(id) end
    w:setSize({ width = width, height = height })
    w:setMarginLeft(x)
    w:setMarginTop(y)
    w:addAnchor(AnchorLeft, 'parent', AnchorLeft)
    w:addAnchor(AnchorTop, 'parent', AnchorTop)
    return w
end

local function label(parent, text, x, y, width, align)
    local w = place(parent, 'SocialLabel', x, y, width, 15)
    w:setText(text)
    if align then w:setTextAlign(align) end
    return w
end

local function section(parent, title, x, y, width, height)
    local frame = place(parent, 'SocialFrame', x, y, width, height)
    place(frame, 'SocialTitle', 2, 2, width - 4, 15):setText(title)
    return frame
end

local function number(parent, id, x, y, value)
    local edit = place(parent, 'TextEdit', x, y, 50, 16, id)
    edit:setValidCharacters('0123456789')
    edit:setMaxLength(5)
    edit:setPaddingLeft(5)
    if value then edit:setText(tostring(value)) end
    return edit
end

local function search(parent, x, y, width, changed)
    local edit = place(parent, 'TextQtEdit', x, y, width, 20, 'search')
    edit:setPaddingRight(22)
    local hint = label(parent, 'Type to search', x + 5, y + 2, width - 28)
    hint:setColor('#727272')
    edit.onTextChange = function(_, text)
        hint:setVisible(text == '')
        if changed then changed(text) end
    end
    place(parent, 'SocialClear', x + width - 19, y + 1, 18, 18).onClick = function()
        edit:clearText()
        edit:focus()
    end
end

local function check(parent, text, x, y, width, checked)
    local box = place(parent, 'SocialCheck', x, y, width, 12)
    box:setText(text)
    box:setChecked(checked)
    return box
end

local function choices(parent, title, names, x, y, selected)
    label(parent, title, 2, y - 1, x - 7, AlignRight)
    local boxes = {}
    for i, name in ipairs(names) do
        local box = check(parent, name, x + (i - 1) % 2 * 80, y + math.floor((i - 1) / 2) * 15,
            i % 2 == 1 and 78 or 85, selected == true or name == selected)
        boxes[name] = box
    end
    return boxes
end

local function radioGroup()
    local group = UIRadioGroup.create()
    table.insert(groups, group)
    return group
end

local function combo(parent, id, x, y, width, options)
    local box = place(parent, 'QtComboBox', x, y, width, 20, id)
    box:setFont('Verdana Bold-11px')
    box.menuScroll = #options > 8
    box.menuHeight = 156
    box.menuScrollStep = 20
    for _, option in ipairs(options) do box:addOption(option) end
    return box
end

local function startTime(parent, x, y, joining)
    label(parent, 'Start Time:', 2, y - 1, x - 7, AlignRight)
    local group = radioGroup()
    local now = place(parent, 'SocialRadio', x, y, 112, 12, 'immediate')
    now:setText('Immediately')
    local later = place(parent, 'SocialRadio', x, y + 18, 12, 12, 'scheduled')
    group:addWidget(now)
    group:addWidget(later)
    local hours, minutes = { '--' }, { '--' }
    for i = 0, 23 do table.insert(hours, string.format('%02d', i)) end
    for i = 0, 55, 5 do table.insert(minutes, string.format('%02d', i)) end
    local hour = combo(parent, 'hour', x + 21, y + 15, 50, hours)
    label(parent, ':', x + 72, y + 17, 6, AlignCenter)
    local minute = combo(parent, 'minute', x + 79, y + 15, 50, minutes)
    local summary = label(parent, 'Not selected', x + 134, y + 17, 104)
    local info = place(parent, 'UIWidget', x + (joining and 249 or 239), y + 19, 12, 12)
    info:setImageSource('/images/ui/info')
    info:setTooltip('Select the starting time for the activity.')
    local tolerance
    if joining then
        label(parent, 'and up to', x + 21, y + 39, 62)
        tolerance = combo(parent, 'tolerance', x + 83, y + 37, 70,
            { '0min', '5min', '10min', '15min', '30min', '1h', '2h' })
        label(parent, 'later', x + 157, y + 39, 50)
    end
    local function updateTime()
        local enabled = later:isChecked()
        for _, field in ipairs({ hour, minute }) do
            field:setEnabled(enabled)
            if not enabled then field:setImageClip('0 0 91 20') end
            field:setOpacity(enabled and 1 or 0.5)
        end
        summary:setOpacity(enabled and 1 or 0.5)
        if tolerance then tolerance:setEnabled(enabled) end
        local h, m = hour:getText(), minute:getText()
        summary:setText(h ~= '--' and m ~= '--' and h .. ':' .. m or 'Not selected')
    end
    hour.onOptionChange = updateTime
    minute.onOptionChange = updateTime
    group.onSelectionChange = updateTime
    group:selectWidget(joining and later or now)
end

local function list(parent, y, width, height, columns, message)
    local frame = place(parent, 'SocialList', 0, y, width, height, 'results')
    local x = 0
    for _, col in ipairs(columns) do
        local size = col[2] or width - x - 13
        place(frame, 'SocialColumn', x, 1, size, 16):setText(col[1])
        x = x + size
    end
    local scrollbar = place(frame, 'VerticalScrollBar', width - 13, 1, 12, height - 2)
    scrollbar:setMinimum(0)
    scrollbar:setMaximum(0)
    if message then
        local empty = place(frame, 'SocialLabel', 1, 1, width - 2, height - 2, 'empty')
        empty:setTextAlign(AlignCenter)
        empty:setText(message)
    end
    return frame
end

local function joinTeam(page)
    local filters = section(page, 'Filter Teams', 0, 0, 721, 134)
    local player = g_game.getLocalPlayer()
    local vocation = player and player:getVocationNameByClientId():match('(%a+)$')
    label(filters, 'Level:', 2, 22, 95, AlignRight)
    number(filters, 'level', 102, 22, player and player:getLevel())
    choices(filters, 'Vocations:', vocations, 102, 43, vocation)
    choices(filters, 'Activity Type:', activities, 102, 99, true)
    label(filters, 'Team Size:', 260, 22, 79, AlignRight)
    number(filters, 'minimumSize', 344, 22)
    label(filters, '-', 395, 22, 8, AlignCenter)
    number(filters, 'maximumSize', 404, 22)
    startTime(filters, 344, 40, true)
    label(filters, 'Search:', 267, 110, 72)
    search(filters, 344, 107, 370)
    list(page, 144, 721, 276, {
        { 'Activity', 212 }, { 'Level', 80 }, { 'Size', 65 }, { 'Vocations', 100 },
        { 'Start Time', 90 }, { 'Leader', 100 }, { 'Status' }
    }, 'Currently no one is assembling a team. Assemble your own team!')
end

-- Local preview of the activity picker until the server provides its catalogue.
local function activityPicker(parent)
    local types = choices(parent, 'Activity Type:', activities, 102, 185, true)
    local frame = place(parent, 'SocialList', 7, 243, 344, 127)
    local rows = place(frame, 'SocialScroll', 1, 1, 330, 125)
    local bar = place(frame, 'VerticalScrollBar', 331, 1, 12, 125)
    bar:setDefaultScroll()
    bar:setStep(16)
    rows:setVerticalScrollBar(bar)
    local selected
    local function add(kind, name)
        local row = g_ui.createWidget('SocialActivity', rows)
        row.kind = kind
        row:setColoredText({ kind .. ': ', '#ffffff', name, '#c0c0c0' })
        row.onClick = function()
            if selected then selected:setOn(false) end
            selected = row
            row:setOn(true)
        end
    end
    for _, kind in ipairs(activities) do
        add(kind, '-- unspecified --')
        if kind == 'Boss' then
            for _, name in ipairs({ 'A Weak Spot', 'Abyssador', 'Adlerauge', 'Adventurer Group',
                                    'Aftershock', 'Ahau', 'Alptramun' }) do
                add(kind, name)
            end
        end
    end
    local function filter()
        local query = parent.search:getText():lower()
        local count = 0
        for _, row in ipairs(rows:getChildren()) do
            local visible = types[row.kind]:isChecked() and row:getText():lower():find(query, 1, true) ~= nil
            row:setVisible(visible)
            if visible then
                row:setBackgroundColor(count % 2 == 0 and '#484848' or '#414141')
                count = count + 1
            end
        end
        bar:setValue(0)
    end
    label(parent, 'Search:', 8, 220, 89, AlignRight)
    search(parent, 102, 218, 249, filter)
    for _, box in pairs(types) do box.onCheckChange = filter end
    filter()
end

local function assembleTeam(page)
    local settings = section(page, 'Team Settings', 0, 0, 358, 420)
    label(settings, 'Level Range:', 2, 22, 95, AlignRight)
    number(settings, 'minimumLevel', 102, 22)
    label(settings, '-', 153, 22, 8, AlignCenter)
    number(settings, 'maximumLevel', 162, 22)
    place(settings, 'SocialSharedExperience', 217, 22, 16, 16, 'sharedExperience')
    choices(settings, 'Vocations:', vocations, 102, 43)
    label(settings, 'Team Size:', 2, 97, 95, AlignRight)
    number(settings, 'teamSize', 102, 96)
    label(settings, 'Free Slots:', 2, 117, 95, AlignRight)
    number(settings, 'freeSlots', 102, 116)
    place(settings, 'HorizontalSeparator', 7, 138, 344, 2)
    startTime(settings, 102, 146, false)
    activityPicker(settings)
    check(settings, 'Accept current party members to team', 7, 375, 341, false):disable()
    local start = place(settings, 'SocialButton', 223, 393, 128, 20)
    start:setText('Start Assembling Team')
    start:disable()

    local team = section(page, 'Team', 363, 0, 358, 420)
    label(team, 'Composition:', 6, 21, 105, AlignRight)
    for i, name in ipairs(vocations) do
        label(team, '0 x ' .. name, 132 + (i - 1) % 2 * 94, 21 + math.floor((i - 1) / 2) * 18, 100)
    end
    label(team, 'Team Status:', 6, 75, 105, AlignRight)
    for i, icon in ipairs({ 'icons/icon-yes', 'game/shields/shield_yellow', 'ui/icon-questionmark', 'icons/icon-no' }) do
        local x = 132 + (i - 1) * 32
        label(team, '0', x, 75, 10)
        place(team, 'UIWidget', x + 10, 76, 12, 12):setImageSource('/images/' .. icon)
    end
    local members = list(team, 94, 344, 319, {
        { 'Name', 140 }, { 'Level', 50 }, { 'Vocation', 80 }, { 'Status' }
    }, 'No team members yet.\nStart to assemble a team!')
    members:setMarginLeft(7)
end

local function filterList(page, options, columns)
    local frame = place(page, 'SocialFrame', 0, 0, 721, 36)
    local group = radioGroup()
    local width = 0
    for _, option in ipairs(options) do width = width + option[2] end
    local x = math.floor((721 - width) / 2)
    for i, option in ipairs(options) do
        local radio = place(frame, 'SocialRadio', x, 12, option[2], 12)
        radio:setText(option[1])
        group:addWidget(radio)
        if i == 1 then group:selectWidget(radio) end
        x = x + option[2]
    end
    list(page, 41, 721, 379, columns)
end

local function friends(page)
    filterList(page, {
        { 'Show all', 90 }, { 'Close Friends', 123 }, { 'Friends', 85 }, { 'Contacts', 85 }
    }, {
        { 'Main Character', 317 }, { 'Level', 50 }, { 'Vocation', 100 }, { 'World', 100 }, { 'Friend Group' }
    })
end

local function invitations(page)
    filterList(page, {
        { 'Received Invitations (0)', 194 }, { 'Sent Invitations (0)', 164 }, { 'Blacklist (0)', 104 }
    }, { { 'Main Character', 290 }, { 'Invited By', 260 }, { 'Date' } })
end

local function characterSearch(page)
    local frame = place(page, 'SocialFrame', 0, 0, 721, 42)
    label(frame, 'Search Character:', 10, 13, 304, AlignRight)
    search(frame, 324, 10, 200)
    local result = place(page, 'SocialInset', 0, 47, 721, 373)
    label(result, "Type in a character name to learn more about this character's account.", 0, 179, 721, AlignCenter)
end

local function badges(page)
    filterList(page, {
        { 'All', 52 }, { 'Locked', 81 }, { 'Unlocked', 96 }, { 'Displayed', 99 }, { 'Hidden', 68 }
    }, { { 'Badge', 270 }, { 'Description', 280 }, { 'Displayed' } })
end

local function friendsConfig(page)
    for i, name in ipairs({ 'Close Friends', 'Friends', 'Contacts', 'Others' }) do
        local frame = section(page, name, 0, (i - 1) * 88, 721, 78)
        for j, text in ipairs({ 'Show Character Info', 'Show Account Info', 'Allow Inspect' }) do
            local box = check(frame, text, 9, 22 + (j - 1) * 18, 180, false)
            box:setTooltip('Preview only. Privacy settings are not connected to the server.')
        end
    end
end

local tabs = {
    { 'Join Team', joinTeam },
    { 'Assemble Team', assembleTeam },
    { 'Friend List', friends },
    { 'Invitations', invitations },
    { 'Search', characterSearch },
    { 'Badges', badges },
    { 'Friends Config', friendsConfig }
}

local function selectTab(index)
    local x = 1
    for i, tab in ipairs(tabs) do
        local active = i == index
        local button = window.tabs:getChildById('tab' .. i)
        button:setMarginLeft(x)
        -- Leave the strip's inset border exposed around the selected tab.
        button:setMarginTop(active and 2 or 1)
        button:setSize({ width = active and 150 or 34, height = active and 32 or 34 })
        button:setOn(active)
        button:setText(active and tab[1] or '')
        button.symbol:setMarginLeft(active and 6 or 1)
        x = x + button:getWidth()
        local page = window.content:getChildById('page' .. i)
        if active and not page then
            page = place(window.content, 'Panel', 0, 0, 721, 420, 'page' .. i)
            tab[2](page)
        end
        if page then page:setVisible(active) end
    end
    window.tabs:setWidth(x + 1)
    window.refreshButton:setVisible(index == 1)
end

local function createWindow()
    window = g_ui.loadUI('/modules/game_social/social', g_ui.getRootWidget())
    for i, tab in ipairs(tabs) do
        local button = place(window.tabs, 'SocialTab', 0, 1, 34, 34, 'tab' .. i)
        button.symbol:setImageClip({ x = (i - 1) * 32, y = 0, width = 32, height = 32 })
        button:setTooltip(tab[1])
        button.onClick = function() selectTab(i) end
    end
    window.refreshButton:setTooltip('Team listings are not connected to the server yet.')
    window.refreshButton:disable()
    selectTab(1)
end

local function onGameStart()
    if socialButton or not modules.game_mainpanel or not modules.game_mainpanel.addToggleButton then
        return
    end

    socialButton = modules.game_mainpanel.addToggleButton(
        BUTTON_ID,
        tr('Open Social Dialog'),
        '/images/options/button_social_dialog',
        toggle,
        false,
        23
    )

    if Keybind and Keybind.syncToggleButtonTooltip then
        Keybind.syncToggleButtonTooltip(socialButton, BUTTON_ID, 'Open Social Dialog', 'Close Social Dialog')
    end
end

local function onGameEnd()
    for _, group in ipairs(groups) do group:destroy() end
    groups = {}
    if window then
        window:destroy()
        window = nil
    end
    if socialButton then
        socialButton:destroy()
        socialButton = nil
    end
end

function init()
    connect(g_game, {
        onGameStart = onGameStart,
        onGameEnd = onGameEnd
    })

    if g_game.isOnline() then
        onGameStart()
    end
end

function terminate()
    disconnect(g_game, {
        onGameStart = onGameStart,
        onGameEnd = onGameEnd
    })

    onGameEnd()
end

function show()
    if not window then createWindow() end
    window:show()
    window:raise()
    window:focus()
    if socialButton then socialButton:setOn(true) end
end

function hide()
    if window then window:hide() end
    if socialButton then socialButton:setOn(false) end
end

function toggle()
    if window and window:isVisible() then
        hide()
    else
        show()
    end
end

function open()
    show()
end
