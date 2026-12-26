local BUTTON_ID = 'friendsDialog'
local socialButton, window
local groups = {}
local vocations = { 'Druid', 'Knight', 'Paladin', 'Sorcerer', 'Monk' }
local activities = { 'Boss', 'Hunt', 'Quest', 'Other' }

local state, current, render = {}, 1, {}
local privacyDraft, privacyEvent, privacyKey, lastPrivacySend, privacyInFlight
local searchEvent, searchError
local function cancelSearch()
    if searchEvent then removeEvent(searchEvent) end
    searchEvent = nil
end
local friendGroups = { 'Close Friends', 'Friends', 'Contacts' }

local function request(action, ...)
    local protocol = g_game.getProtocolGame()
    if not protocol or not g_game.isOnline() then return end
    local fields = { action, ... }
    for i, value in ipairs(fields) do
        fields[i] = tostring(value)
        if fields[i]:find('[|%c]') then return end
    end
    local msg = OutputMessage.create()
    msg:addU8(0x4F)
    msg:addString(table.concat(fields, '|'))
    protocol:send(msg)
end

local function sendPrivacy()
    privacyEvent = nil
    privacyInFlight = privacyDraft
    lastPrivacySend = g_clock.millis()
    request('save', 'privacy', privacyInFlight)
end

-- Errors have no request id. Keep one write outstanding and coalesce later edits.
local function queuePrivacy(flags)
    privacyDraft = flags
    if privacyEvent or privacyInFlight then return end
    local delay = lastPrivacySend and lastPrivacySend + 400 - g_clock.millis() or 0
    if delay > 0 then
        privacyEvent = scheduleEvent(sendPrivacy, delay)
    else
        sendPrivacy()
    end
end

local function clearPrivacyDraft()
    privacyDraft = nil
    if privacyKey and g_settings.exists(privacyKey) then
        g_settings.remove(privacyKey)
        g_settings.save()
    end
end

function setAllowInspect(enabled)
    request('allowInspect', enabled and '1' or '0')
end

local pendingInspect
function inspect(name)
    if not name or name == '' then return end
    pendingInspect = name:lower()
    request('inspect', name)
end

local function refresh()
    if current <= 2 then
        request('teams', state.catalogue and 'list' or 'catalogue')
    elseif current <= 4 then
        request('contacts')
    elseif current == 5 then
        cancelSearch()
        local name = window.content.page5:recursiveGetChildById('search'):getText():trim()
        if #name >= 2 then request('search', name) end
    else
        request('settings')
    end
end

local function pendingTab()
    for _, person in ipairs(state.contacts or {}) do
        if person.state == 'received' then return 4 end
    end
    for _, member in ipairs(state.members or {}) do
        if member.status == 'Pending' then return 2 end
    end
end

local function openPendingRequest()
    show(pendingTab())
end

local function updateRequestHighlight()
    if not socialButton or socialButton:isDestroyed() then return end
    local tab = pendingTab()
    local active = not (window and window:isVisible()) and tab ~= nil
    local function overlay(id, image, size)
        local layer = socialButton:getChildById(id)
        if not layer and active then
            layer = g_ui.createWidget('UIWidget', socialButton)
            layer:setId(id)
            layer:setPhantom(true)
            layer:setSize(size)
            layer:setImageSource(image)
            layer:addAnchor(AnchorHorizontalCenter, 'parent', AnchorHorizontalCenter)
            layer:addAnchor(AnchorVerticalCenter, 'parent', AnchorVerticalCenter)
        end
        if layer then layer:setVisible(active) end
    end
    overlay('highlight', '/images/topbuttons/highlight', '22 22')
    overlay('brightButton', '/images/ui/bright-x20', '20 20')
    local label = tab == 4 and 'Social - Friend Invitations' or 'Social - Team Requests'
    modules.game_mainpanel.setButtonAlert(socialButton, active, 1, label, openPendingRequest)
end

local function receive(_, _, data)
    -- Requests can arrive before the first time the Social dialog opens.
    if data.contacts or data.members then
        state.contacts = data.contacts or state.contacts
        state.members = data.members or state.members
        updateRequestHighlight()
    end
    -- Map and battle list requests also work before Social opens.
    if data.inspection or data.action == 'inspect' then
        local name = data.inspection and data.inspection.playerName or data.query
        if not name or name:lower() ~= pendingInspect then return end
        pendingInspect = nil
        if data.error then
            displayErrorBox(tr('Inspect'), data.error)
        else
            modules.game_inspect.showSocialCharacter(data.inspection)
        end
        return
    end
    -- A retried save can be acknowledged before Social is opened.
    local privacyError = data.action == 'privacy' and data.error
    if privacyInFlight and (privacyError or data.privacy == privacyInFlight) then
        local sent = privacyInFlight
        privacyInFlight = nil
        if privacyDraft ~= sent then
            queuePrivacy(privacyDraft)
        else
            clearPrivacyDraft()
        end
    end
    if privacyError and not window then return displayErrorBox('Social', data.error) end
    if not window then return end
    if data.profile or data.action == 'search' then
        if current ~= 5 or not window:isVisible() then return end
        local name = window.content.page5:recursiveGetChildById('search'):getText():trim()
        local query = data.profile and data.profile.name or data.query
        if query and query:lower() ~= name:lower() then return end
        state.profile, searchError = data.profile, data.error
        render[5]()
        return
    end
    if data.error then
        if privacyError and not privacyDraft then
            if current == 7 then render[7]() end
            request('settings')
        end
        displayErrorBox('Social', data.error)
        return
    end
    for key, value in pairs(data) do state[key] = value end
    if data.teams then state.updated = data.updated end
    if data.changed and current == 5 and window:isVisible() then
        state.profile = nil
        window.content.page5:recursiveGetChildById('search'):clearText()
        window.tabs.tab4:onClick()
        local index = data.changed == 'invite' and 2 or data.changed == 'block' and 3 or 1
        window.content.page4:recursiveGetChildById('filter' .. index):onClick()
        return
    end
    if (data.teams and current <= 2) or (data.contacts and (current == 3 or current == 4))
        or (data.privacy and current >= 6) then
        render[current]()
    end
end

local function bits(names, boxes)
    local flags = ''
    for _, name in ipairs(names) do
        flags = flags .. (boxes[name]:isChecked() and '1' or '0')
    end
    return flags
end

local function startTimestamp(panel)
    if panel.immediate:isChecked() then return 0 end
    local h, m = tonumber(panel.hour:getText()), tonumber(panel.minute:getText())
    if not h or not m then return end
    local date = os.date('*t')
    date.hour, date.min, date.sec, date.isdst = h, m, 0, nil
    local time = os.time(date)
    if time < os.time() - 60 then
        -- os.time can normalize the date in place, including its DST flag.
        date.day = date.day + 1
        date.hour, date.min, date.sec, date.isdst = h, m, 0, nil
        time = os.time(date)
    end
    return time
end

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

local function search(parent, x, y, width, changed, character)
    local size = character and 20 or 18
    local edit = place(parent, 'SocialSearchEdit', x, y, width, size + 2, 'search')
    local hint = label(parent, 'Type to search', x + 5, y + (character and 3 or 2), width - 28)
    hint:setColor('#727272')
    local clear = place(parent, character and 'SocialSearchClear' or 'SocialClear',
        x + width - size - 1, y + 1, size, size)
    clear:setEnabled(not character)
    edit.onTextChange = function(_, text)
        hint:setVisible(text == '')
        if character then clear:setEnabled(text ~= '') end
        if changed then changed(text) end
    end
    clear.onClick = function()
        edit:clearText()
        edit:focus()
    end
end

local function check(parent, text, x, y, width, checked)
    local box = place(parent, 'SocialCheck', x, y - 1, width, 15)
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
    local now = place(parent, 'SocialRadio', x, y - 1, 112, 15, 'immediate')
    now:setText('Immediately')
    local later = place(parent, 'SocialRadio', x, y + 17, 12, 15, 'scheduled')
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
        if parent.timeChanged then parent.timeChanged() end
        summary:setOpacity(enabled and 1 or 0.5)
        if tolerance then tolerance:setEnabled(enabled) end
        local h, m = hour:getText(), minute:getText()
        summary:setText(h ~= '--' and m ~= '--' and h .. ':' .. m or 'Not selected')
    end
    hour.onOptionChange = updateTime
    minute.onOptionChange = updateTime
    group.onSelectionChange = updateTime
    group:selectWidget(joining and later or now)
    return function(time)
        group:selectWidget(time == 0 and now or later)
        hour:setCurrentOption(time == 0 and '--' or os.date('%H', time))
        minute:setCurrentOption(time == 0 and '--' or os.date('%M', time))
    end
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

    local rows = place(frame, 'SocialScroll', 1, 17, width - 14, height - 18)
    scrollbar:setDefaultScroll()
    scrollbar:setStep(20)
    rows:setVerticalScrollBar(scrollbar)
    frame.clear = function()
        rows:destroyChildren()
        scrollbar:setValue(0)
        if frame.empty then frame.empty:show() end
    end
    frame.add = function(values, options, drawRow)
        if frame.empty then frame.empty:hide() end
        local row = g_ui.createWidget('SocialActivity', rows)
        row:setHeight(20)
        if drawRow then
            drawRow(row)
        else
            local offset = 0
            for i, col in ipairs(columns) do
                local w = col[2] or width - offset - 14
                label(row, tostring(values[i] or ''), offset + 3, 2, w - 4)
                offset = offset + w
            end
        end
        row:setTooltip(table.concat(values, '  '))
        if options and #options > 0 then
            row.onClick = function(_, pos)
                local menu = g_ui.createWidget('PopupMenu')
                for _, option in ipairs(options) do menu:addOption(option[1], option[2]) end
                menu:display(pos or g_window.getMousePosition())
            end
        end
    end
    return frame
end

local function joinTeam(page)
    local filters = section(page, 'Filter Teams', 0, 0, 721, 134)
    local player = g_game.getLocalPlayer()
    local vocation = player and player:getVocationNameByClientId():match('(%a+)$')
    label(filters, 'Level:', 2, 22, 95, AlignRight)
    number(filters, 'level', 102, 22, player and player:getLevel())
    local roles = choices(filters, 'Vocations:', vocations, 102, 43, vocation)
    local types = choices(filters, 'Activity Type:', activities, 102, 99, true)
    label(filters, 'Team Size:', 260, 22, 79, AlignRight)
    number(filters, 'minimumSize', 344, 22)
    label(filters, '-', 395, 22, 8, AlignCenter)
    number(filters, 'maximumSize', 404, 22)
    startTime(filters, 344, 40, true)
    label(filters, 'Search:', 267, 110, 72)
    search(filters, 344, 107, 370, function() render[1]() end)
    local results = list(page, 144, 721, 276, {
        { 'Activity', 212 }, { 'Level', 80 }, { 'Size', 65 }, { 'Vocations', 100 },
        { 'Start Time', 80 }, { 'Leader', 100 }, { 'Status' }
    }, 'Currently no one is assembling a team. Assemble your own team!')

    render[1] = function()
        results.clear()
        local level = tonumber(filters.level:getText())
        local min = tonumber(filters.minimumSize:getText()) or 0
        local max = tonumber(filters.maximumSize:getText()) or 99999
        local query = filters.search:getText():lower()
        local start = startTimestamp(filters)
        local tolerance = filters.tolerance:getText()
        local seconds = tonumber(tolerance:match('%d+')) * (tolerance:find('h') and 3600 or 60)
        local selected = bits(vocations, roles)
        for _, t in ipairs(state.teams or {}) do
            local names, matches = {}, selected == '00000'
            for i, name in ipairs(vocations) do
                if t.mask:sub(i, i) == '1' then
                    names[#names+1] = name:sub(1, 1)
                    matches = matches or roles[name]:isChecked()
                end
            end
            local title = t.kind .. ': ' .. t.activity
            local immediate = t.time <= os.time()
            local timeMatch = not start or (start == 0 and immediate)
                or (start > 0 and t.time >= start and t.time <= start + seconds)
            if t.status ~= '' or (matches and types[t.kind]:isChecked() and timeMatch
                and (not level or (level >= t.min and level <= t.max)) and t.size >= min and t.size <= max
                and (title .. ' ' .. t.name):lower():find(query, 1, true)) then
                local options = {}
                if t.status ~= '' then
                    if t.status == 'Accepted' then
                        options[1] = {'Join party', function()
                            g_game.partyJoin(t.id)
                            request('teams', 'list')
                        end}
                    end
                    options[#options+1] = {t.status == 'Leader' and 'Stop assembling' or 'Leave listing', function() request('leave') end}
                elseif t.free > 0 then
                    options[1] = {'Apply to team', function() request('apply', t.id) end}
                end
                results.add({title, t.min .. '-' .. t.max, (t.size - t.free) .. '/' .. t.size,
                    table.concat(names, ' '), immediate and 'Now' or os.date('%H:%M', t.time), t.name,
                    t.status ~= '' and t.status or (t.free > 0 and 'Open' or 'Full')}, options)
            end
        end
        results.empty:setText(not state.teams and 'Waiting for server...' or
            (#state.teams == 0 and 'Currently no one is assembling a team. Assemble your own team!' or 'No matching teams.'))
    end
    for _, boxes in ipairs({roles, types}) do
        for _, box in pairs(boxes) do box.onCheckChange = render[1] end
    end
    for _, field in ipairs({filters.level, filters.minimumSize, filters.maximumSize}) do
        field.onTextChange = render[1]
    end
    filters.tolerance.onOptionChange = render[1]
    filters.timeChanged = render[1]
end

local function activityPicker(parent)
    local types = choices(parent, 'Activity Type:', activities, 102, 5, true)
    local frame = place(parent, 'SocialList', 7, 63, 344, 127)
    local rowHeight, viewHeight = 16, 125
    local rows = place(frame, 'ScrollablePanel', 1, 1, 330, viewHeight, 'activityRows')
    -- One full-height child preserves native wheel, slider and pixel scrolling.
    local content = place(rows, 'Panel', 0, 0, 330, viewHeight)
    local bar = place(frame, 'VerticalScrollBar', 331, 1, 12, 125)
    bar:setDefaultScroll()
    bar:setStep(rowHeight)
    rows:setVerticalScrollBar(bar)
    local entries, matches, pool = {}, {}, {}
    local poolSize = math.ceil(viewHeight / rowHeight) + 1
    local function selectActivity(row)
        parent.selectedActivity = row.activity
        for _, item in ipairs(pool) do
            item:setOn(item.activity == row.activity)
        end
    end
    local function draw(offset)
        local first = math.floor(offset / rowHeight)
        for i = first, first + poolSize - 1 do
            -- Recycling by absolute index keeps overlapping rows in place.
            local row = pool[i % poolSize + 1]
            local entry = matches[i + 1]
            if entry then
                if row.activity ~= entry then
                    row.activity = entry
                    row:setColoredText({ entry.kind .. ': ', '#ffffff', entry.name, '#c0c0c0' })
                end
                row:setMarginTop(i * rowHeight)
                row:setChecked(i % 2 == 0)
                row:setOn(entry == parent.selectedActivity)
                row:show()
            else
                row.activity = nil
                row:hide()
            end
        end
    end
    for i = 1, poolSize do
        local row = place(content, 'SocialActivity', 0, (i - 1) * rowHeight, 330, rowHeight)
        row.onClick = selectActivity
        row:hide()
        pool[i] = row
    end
    rows.onScrollChange = function(_, offset) draw(offset.y) end
    local function filter()
        local query = parent.search:getText():lower()
        local enabled = {}
        for kind, box in pairs(types) do enabled[kind] = box:isChecked() end
        matches = {}
        for _, entry in ipairs(entries) do
            if enabled[entry.kind] and entry.text:find(query, 1, true) then
                matches[#matches + 1] = entry
            elseif entry == parent.selectedActivity then
                parent.selectedActivity = nil
            end
        end
        bar:setValue(0)
        content:setHeight(math.max(viewHeight, #matches * rowHeight))
        draw(0)
    end
    label(parent, 'Search:', 8, 40, 89, AlignRight)
    search(parent, 102, 38, 249, filter)
    for _, box in pairs(types) do box.onCheckChange = filter end
    local loaded = false
    return function(catalogue)
        if loaded then return end
        loaded = true
        for _, kind in ipairs(activities) do
            for index, name in ipairs(catalogue[kind]) do
                entries[#entries + 1] = { kind = kind, index = index, name = name, text = (kind .. ': ' .. name):lower() }
            end
        end
        filter()
    end
end

local function assembleTeam(page)
    local settings = section(page, 'Team Settings', 0, 0, 358, 420)
    label(settings, 'Level Range:', 2, 22, 95, AlignRight)
    number(settings, 'minimumLevel', 102, 22)
    label(settings, '-', 153, 22, 8, AlignCenter)
    number(settings, 'maximumLevel', 162, 22)
    place(settings, 'SocialSharedExperience', 217, 22, 16, 16, 'sharedExperience')
    settings.sharedExperience.tooltipAboveCursor = true
    settings.sharedExperience.onClick = function()
        local level = g_game.getLocalPlayer():getLevel()
        settings.minimumLevel:setText(tostring(math.ceil(level * 2 / 3)))
        settings.maximumLevel:setText(tostring(math.floor(level * 1.5)))
    end
    local roles = choices(settings, 'Vocations:', vocations, 102, 43)
    label(settings, 'Team Size:', 2, 97, 95, AlignRight)
    number(settings, 'teamSize', 102, 96)
    label(settings, 'Free Slots:', 2, 117, 95, AlignRight)
    number(settings, 'freeSlots', 102, 116)
    place(settings, 'HorizontalSeparator', 7, 138, 344, 2)
    local setStartTime = startTime(settings, 102, 146, false)
    local picker = place(settings, 'Panel', 0, 180, 358, 240)
    local populate = activityPicker(picker)
    local party = check(picker, 'Accept current party members to team', 7, 195, 341, false)
    local start = place(picker, 'SocialButton', 223, 213, 128, 20)
    start:setText('Start Assembling Team')
    start:disable()

    local management = place(settings, 'Panel', 0, 180, 358, 96)
    label(management, 'Activity:', 2, 5, 95, AlignRight)
    local activity = label(management, '', 102, 5, 249)
    local update = place(management, 'SocialButton', 223, 23, 128, 20)
    update:setText('Update Team Settings')
    local unlist = place(management, 'SocialButton', 223, 48, 128, 20)
    unlist:setText('Unlist Team')
    unlist.onClick = function() request('leave') end
    local info = section(page, 'Info', 0, 287, 358, 133)
    local lines = {
        'Teams will be automatically unlisted:',
        '\149 when the team leader is offline',
        '\149 30 minutes after start time (not for Immediately)',
        '',
        "The team's size will be automatically adjusted if the",
        'number of currently accepted team members plus',
        'the number of free spots exceeds the entered team',
        'size.'
    }
    for i, line in ipairs(lines) do label(info, line, 7, 19 + (i - 1) * 13, 344) end

    local team = section(page, 'Team', 363, 0, 358, 420)
    local composition, counters = {}, {}
    label(team, 'Composition:', 6, 21, 105, AlignRight)
    for i, name in ipairs(vocations) do
        composition[name] = label(team, '0 x ' .. name, 132 + (i - 1) % 2 * 94, 21 + math.floor((i - 1) / 2) * 18, 100)
    end
    label(team, 'Team Status:', 6, 75, 105, AlignRight)
    -- Keep the four symbols at their native pixel sizes, separate from the live counters.
    local symbols = {
        { x = 23,  y = 19, width = 12, height = 9 },
        { x = 55,  y = 17, width = 11, height = 13 },
        { x = 86,  y = 17, width = 9,  height = 13 },
        { x = 114, y = 19, width = 12, height = 9 }
    }
    local statusNames = { 'Accepted', 'Invited', 'Pending', 'Rejected' }
    for i, clip in ipairs(symbols) do
        local x = 140 + clip.x
        local width = i == 1 and 46 or 16
        counters[i] = label(team, '0', x - width - 3, 75, width, AlignRight)
        local icon = place(team, 'UIWidget', x, 59 + clip.y, clip.width, clip.height)
        icon:setImageSource('/modules/game_social/team-status')
        icon:setImageClip(clip)
        icon:setTooltip(tr(statusNames[i]))
        icon.tooltipAboveCursor = true
    end
    local members = list(team, 94, 344, 319, {
        { 'Name', 140 }, { 'Level', 50 }, { 'Vocation', 80 }, { 'Status' }
    }, 'No team members yet.\nStart to assemble a team!')
    members:setMarginLeft(7)

    local listed
    local function submit()
        local row = picker.selectedActivity
        if not listed and not row then return displayErrorBox('Social', 'Select an activity.') end
        local time = startTimestamp(settings)
        if not time then return displayErrorBox('Social', 'Select a start time.') end
        if listed and listed.time > 0 and settings.scheduled:isChecked()
            and os.date('%H:%M', listed.time) == os.date('%H:%M', time) then time = listed.time end
        local mask = bits(vocations, roles)
        request(listed and 'update' or 'create', settings.teamSize:getText(), settings.freeSlots:getText(),
            tonumber(settings.minimumLevel:getText()) or 1, tonumber(settings.maximumLevel:getText()) or 99999,
            mask == '00000' and '11111' or mask, row and row.kind or '', row and row.index or '', time,
            party:isChecked() and 1 or 0)
    end
    start.onClick = submit
    update.onClick = submit
    -- The server marks an application Accepted when it sends the party invitation.
    local statusIndex = { Leader = 1, Party = 1, Joined = 1, Accepted = 2, Invited = 2, Pending = 3, Rejected = 4 }
    render[2] = function()
        if state.catalogue then populate(state.catalogue) end
        start:setEnabled(state.teams ~= nil)
        local previous = listed
        listed = nil
        for _, t in ipairs(state.teams or {}) do
            if t.status == 'Leader' then listed = t break end
        end
        picker:setVisible(not listed)
        management:setVisible(listed ~= nil)
        info:setVisible(listed ~= nil)
        settings:setHeight(listed and 282 or 420)
        window.refreshButton:setVisible(not listed)
        if listed then
            activity:setText(listed.kind .. ': ' .. listed.activity)
            -- Incoming applications must not overwrite edits in progress.
            if not previous or state.updated then
                settings.minimumLevel:setText(tostring(listed.min))
                settings.maximumLevel:setText(tostring(listed.max))
                settings.teamSize:setText(listed.autoSize and '' or tostring(listed.size))
                settings.freeSlots:setText(listed.autoSlots and '' or tostring(listed.free))
                for i, name in ipairs(vocations) do roles[name]:setChecked(listed.mask:sub(i,i) == '1') end
                setStartTime(listed.time)
                state.updated = nil
            elseif not listed.autoSlots and settings.freeSlots:getText() == tostring(previous.free) then
                settings.freeSlots:setText(tostring(listed.free))
            end
        end
        members.clear()
        local counts, totals = {}, {0, 0, 0, 0}
        for _, member in ipairs(state.members or {}) do
            local status = member.status
            local index = statusIndex[status]
            if index then totals[index] = totals[index] + 1 end
            if index == 1 or index == 2 then counts[member.vocation] = (counts[member.vocation] or 0) + 1 end
            local options = {}
            if status == 'Pending' then
                options = {
                    {'Accept and invite to party', function() request('decide', member.id, 'accept') end},
                    {'Decline', function() request('decide', member.id, 'decline') end}
                }
            end
            members.add({member.name, member.level, member.vocation, status}, options, function(row)
                row:setHeight(17)
                row:setChecked(true)
                local name = label(row, member.name, 3, 0, status == 'Leader' and 124 or 132)
                if status == 'Leader' then
                    local x = math.min(128, name:getTextSize().width + 3)
                    local mark = place(row, 'SocialLeader', x, 1, 10, 14)
                    mark.tooltipAboveCursor = true
                end
                label(row, tostring(member.level), 142, 0, 46, AlignRight)
                label(row, member.vocation, 193, 0, 76)
                for _, x in ipairs({139,189,269}) do
                    place(row, 'UIWidget', x, 0, 1, 17):setBackgroundColor('#292929')
                end
                local clip = symbols[index]
                if clip then
                    local icon = place(row, 'UIWidget', 300 - math.floor(clip.width / 2),
                        8 - math.floor(clip.height / 2), clip.width, clip.height)
                    icon:setImageSource('/modules/game_social/team-status')
                    icon:setImageClip(clip)
                    icon:setPhantom(true)
                end
            end)
        end
        for name, field in pairs(composition) do field:setText((counts[name] or 0) .. ' x ' .. name) end
        for i, field in ipairs(counters) do field:setText(tostring(totals[i])) end
        if listed and (not listed.autoSize or not listed.autoSlots) then
            counters[1]:setText(totals[1] .. '/' .. listed.size)
        end
    end

end

local function filterList(page, options, columns)
    local frame = place(page, 'SocialFrame', 0, 0, 721, 36)
    local group = radioGroup()
    local radios = {}
    local width = 0
    for _, option in ipairs(options) do width = width + option[2] end
    local x = math.floor((721 - width) / 2)
    for i, option in ipairs(options) do
        local radio = place(frame, 'SocialRadio', x, 11, option[2], 15, 'filter' .. i)
        radio.index, radio.title = i, option[1]
        radios[i] = radio
        radio:setText(option[1])
        group:addWidget(radio)
        if i == 1 then group:selectWidget(radio) end
        x = x + option[2]
    end
    return list(page, 41, 721, 379, columns, 'No entries.'), group, radios
end

local function link(person, action, group)
    return function() request('link', person.id, action, group or 0) end
end

local function friends(page)
    local rows, group = filterList(page, {
        { 'Show all', 90 }, { 'Close Friends', 123 }, { 'Friends', 85 }, { 'Contacts', 85 }
    }, {
        { 'Character', 317 }, { 'Level', 50 }, { 'Vocation', 100 }, { 'World', 100 }, { 'Friend Group' }
    })
    render[3] = function()
        rows.clear()
        local filter = group:getSelectedWidget().index - 1
        for _, person in ipairs(state.contacts or {}) do
            if person.state == 'friends' and (filter == 0 or person.group == filter) then
                local options = {}
                if person.canInspect then
                    options[#options+1] = {'Inspect', function() inspect(person.name) end}
                end
                for i, name in ipairs(friendGroups) do
                    if i ~= person.group then table.insert(options, {'Move to ' .. name, link(person, 'group', i)}) end
                end
                table.insert(options, {'Remove friend', link(person, 'remove')})
                table.insert(options, {'Block', link(person, 'block')})
                rows.add({person.name, person.level, person.vocation, state.world, friendGroups[person.group]}, options)
            end
        end
    end
    group.onSelectionChange = render[3]
end

local function invitations(page)
    local rows, group, radios = filterList(page, {
        { 'Received Invitations', 194 }, { 'Sent Invitations', 164 }, { 'Blacklist', 130 }
    }, { { 'Character', 290 }, { 'Invited By', 260 }, { 'Date' } })
    local keys = {'received', 'sent', 'blocked'}
    render[4] = function()
        rows.clear()
        local counts = {received = 0, sent = 0, blocked = 0}
        for _, p in ipairs(state.contacts or {}) do
            if counts[p.state] then counts[p.state] = counts[p.state] + 1 end
            if p.state == keys[group:getSelectedWidget().index] then
                local options, sender
                if p.state == 'received' then
                    sender = p.name
                    options = {{'Accept', link(p, 'accept')}, {'Decline', link(p, 'remove')}, {'Block', link(p, 'block')}}
                elseif p.state == 'sent' then
                    sender = state.name
                    options = {{'Cancel invitation', link(p, 'remove')}}
                else
                    sender = '-'
                    options = {{'Unblock', link(p, 'unblock')}}
                end
                rows.add({p.name, sender, os.date('%Y-%m-%d', p.date)}, options)
            end
        end
        for i, radio in ipairs(radios) do radio:setText(radio.title .. ' (' .. counts[keys[i]] .. ')') end
    end
    group.onSelectionChange = render[4]
end

local function characterSearch(page)
    local frame = place(page, 'SocialFrame', 0, 0, 721, 42)
    label(frame, 'Search Character:', 10, 13, 304, AlignRight)
    local result = place(page, 'SocialSearchResults', 0, 47, 721, 373)
    render[5] = function()
        result:destroyChildren()
        local p = state.profile
        if not p or p.name:lower() ~= frame.search:getText():trim():lower() then
            label(result, searchError or "Type in a character name to learn more about this character's account.",
                0, 179, 721, AlignCenter)
            return
        end
        label(result, p.name, 0, 40, 721, AlignCenter)
        label(result, p.level and ('Level ' .. p.level .. ' - ' .. p.vocation) or 'Character information is private.',
            0, 70, 721, AlignCenter)
        if p.characters then label(result, 'Characters on this world: ' .. p.characters, 0, 96, 721, AlignCenter) end
        if p.badges then label(result, table.concat(p.badges, '   '), 0, 120, 721, AlignCenter) end
        if p.canInspect then
            local button = place(result, 'SocialButton', 310, 155, 100, 22)
            button:setText('Inspect')
            button.onClick = function() inspect(p.name) end
        end
        if not p.self then
            local action = place(result, 'SocialButton', 242, 301, 120, 22)
            action:setText(p.friend and 'Remove Friend' or 'Invite Friend')
            action.onClick = link(p, p.friend and 'remove' or 'invite')
            local block = place(result, 'SocialButton', 370, 301, 90, 22)
            block:setText('Block')
            block.onClick = link(p, 'block')
        end
    end
    search(frame, 324, 10, 200, function(text)
        cancelSearch()
        state.profile, searchError = nil, nil
        render[5]()
        if #text:trim() >= 2 then searchEvent = scheduleEvent(refresh, 450) end
    end, true)
    frame.search:setMaxLength(32)
    frame.search.onEnter = refresh
end

local function badges(page)
    local rows, group = filterList(page, {
        { 'All', 52 }, { 'Locked', 81 }, { 'Unlocked', 96 }, { 'Displayed', 99 }, { 'Hidden', 68 }
    }, { { 'Badge', 270 }, { 'Description', 280 }, { 'Displayed' } })
    render[6] = function()
        rows.clear()
        local filter = group:getSelectedWidget().index
        for i, b in ipairs(state.badges or {}) do
            local matches = {true, not b.unlocked, b.unlocked, b.visible, b.unlocked and not b.visible}
            if matches[filter] then
                local function change()
                    local flags = ''
                    for j, item in ipairs(state.badges) do
                        flags = flags .. ((item.visible ~= (j == i)) and '1' or '0')
                    end
                    request('save', 'badges', flags)
                end
                rows.add({'Level ' .. b.level, 'Reach level ' .. b.level, b.unlocked and (b.visible and 'Yes' or 'No') or 'Locked'},
                    b.unlocked and {{b.visible and 'Hide badge' or 'Display badge', change}} or nil)
            end
        end
    end
    group.onSelectionChange = render[6]
end

local function friendsConfig(page)
    local boxes = {}
    local loading = false
    local function changed()
        if loading or not state.privacy then return end
        local flags = {}
        for i, box in ipairs(boxes) do flags[i] = box:isChecked() and '1' or '0' end
        queuePrivacy(table.concat(flags))
    end
    for i, name in ipairs({ 'Close Friends', 'Friends', 'Contacts', 'Others' }) do
        local frame = section(page, name, 0, (i - 1) * 88, 721, 78)
        for j, text in ipairs({ 'Show Character Info', 'Show Account Info', 'Allow Inspect' }) do
            local box = check(frame, text, 9, 22 + (j - 1) * 18, 180, false)
            box.onCheckChange = changed
            box:setTooltip(({'Level, vocation and displayed badges', 'Character count on this world', 'View equipped items and their attributes while online'})[j])
            boxes[#boxes + 1] = box
        end
    end
    render[7] = function()
        loading = true
        local flags = privacyDraft or state.privacy
        for i, box in ipairs(boxes) do
            box:setEnabled(flags ~= nil)
            box:setChecked(flags ~= nil and flags:sub(i, i) == '1')
        end
        loading = false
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
    cancelSearch()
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
    current = index
    window.refreshButton:setVisible(index <= 4)
    render[index]()
    if window:isVisible() then refresh() end
end

local function createWindow()
    window = g_ui.loadUI('/modules/game_social/social', g_ui.getRootWidget())
    for i, tab in ipairs(tabs) do
        local button = place(window.tabs, 'SocialTab', 0, 1, 34, 34, 'tab' .. i)
        button.symbol:setImageClip({ x = (i - 1) * 32, y = 0, width = 32, height = 32 })
        button:setTooltip(tab[1])
        button.onClick = function() selectTab(i) end
    end
    window.refreshButton.onClick = refresh
    window:hide()
    selectTab(1)
end

local function onGameStart()
    local world, name = g_game.getWorldName(), g_game.getCharacterName()
    if world and world ~= '' and name and name ~= '' then
        privacyKey = 'social-privacy-' .. #world .. '-' .. world .. '-' .. name
        local saved = g_settings.get(privacyKey)
        if saved and #saved == 12 and saved:match('^[01]+$') then
            queuePrivacy(saved)
        end
    end
    setAllowInspect(modules.client_options.getOption('allowInspect') == true)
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
    -- Friend invitations persist while the recipient is offline.
    request('contacts')
end

local function onGameEnd()
    pendingInspect = nil
    cancelSearch()
    searchError = nil
    if privacyEvent then removeEvent(privacyEvent) end
    -- onGameEnd runs after disconnect. Retry only for this character on this world.
    if privacyKey and privacyDraft then
        g_settings.set(privacyKey, privacyDraft)
        g_settings.save()
    end
    privacyKey, lastPrivacySend = nil, nil
    privacyEvent, privacyDraft, privacyInFlight = nil, nil, nil
    state, current, render = {}, 1, {}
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
    ProtocolGame.registerExtendedJSONOpcode(149, receive)
    connect(g_game, {
        onGameStart = onGameStart,
        onGameEnd = onGameEnd
    })

    if g_game.isOnline() then
        onGameStart()
    end
end

function terminate()
    ProtocolGame.unregisterExtendedJSONOpcode(149)
    disconnect(g_game, {
        onGameStart = onGameStart,
        onGameEnd = onGameEnd
    })

    onGameEnd()
end

function show(tab)
    if not window then createWindow() end
    if tab == 4 or tab == 2 then
        selectTab(tab)
        if tab == 4 then window.content.page4:recursiveGetChildById('filter1'):onClick() end
    end
    window:show()
    updateRequestHighlight()
    window:raise()
    window:focus()
    refresh()
    if socialButton then socialButton:setOn(true) end
end

function hide()
    cancelSearch()
    if window then window:hide() end
    updateRequestHighlight()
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
