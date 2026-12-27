local bottomMenu
local calendarWindow
local activeScheduleEvent
local upcomingScheduleEvent
local scheduleTimer
local boundaryTimer
local calendarCurrentMonth
local calendarPrevButton
local calendarNextButton
local calendarCurrentDate
local showOffWindow

local boostedWindow
local creaturePanel
local bossPanel
local creatureHitArea
local bossHitArea
local monsterOutfit
local monsterImage
local bossOutfit
local bossImage
local pendingBoostedData
local BOOSTED_WALK_SPEED = 1000

local gameTips = {
    "Hover over the boosted creature and boss to see their names before choosing where to hunt.",
    "Mark the entrance to a new cave on your minimap. A second marker at the exit can save you a long walk back.",
    "Assign a hotkey to your healing spell and another to your potions. Try both before your next hunt.",
    "Check your free capacity before leaving town. Deposit heavy loot so you have room for supplies.",
    "When several monsters approach, retreat into a narrow passage to limit how many can reach you at once.",
    "Keep your potions and runes in a separate backpack so they are easy to find when your loot bag fills up.",
}
local tipIndex
local showOffWidget

local function showRandomTip()
    local index = math.random(#gameTips - (tipIndex and 1 or 0))
    if tipIndex and index >= tipIndex then
        index = index + 1
    end
    tipIndex = index
    showOffWindow.title:setText(tr('Game Tip'))
    showOffWidget.description:setText(tr(gameTips[index]))
end

function init()
    bottomMenu = g_ui.displayUI('bottommenu')

    showOffWindow = bottomMenu:recursiveGetChildById('showOffWindow')
    showOffWindow.title = showOffWindow:recursiveGetChildById('showOffWindowText')
    activeScheduleEvent = bottomMenu:recursiveGetChildById('activeScheduleEvent')
    upcomingScheduleEvent = bottomMenu:recursiveGetChildById('upcomingScheduleEvent')
    upcomingScheduleEvent:recursiveGetChildById('fill'):setOn(false)
    scheduleTimer = cycleEvent(tickSchedule, 60000)

    boostedWindow = bottomMenu:recursiveGetChildById('boostedWindow')
    creaturePanel = boostedWindow:recursiveGetChildById('creaturePanel')
    bossPanel = boostedWindow:recursiveGetChildById('bossPanel')
    creatureHitArea = boostedWindow:recursiveGetChildById('creatureHitArea')
    bossHitArea = boostedWindow:recursiveGetChildById('bossHitArea')
    monsterOutfit = boostedWindow:recursiveGetChildById('creature')
    bossOutfit = boostedWindow:recursiveGetChildById('boss')

    monsterImage = boostedWindow:recursiveGetChildById('monsterImage')
    bossImage = boostedWindow:recursiveGetChildById('bossImage')

    showOffWidget = g_ui.createWidget('ShowOffWidget', showOffWindow.contentsPanel)
    showOffWidget.image:setImageSource('images/randomhint')
    math.randomseed(os.time())
    showRandomTip()

    if g_game.isOnline() then
        hide()
    end
end

function terminate()
    removeEvent(scheduleTimer)
    if boundaryTimer then removeEvent(boundaryTimer) end
    bottomMenu:destroy()
    if calendarWindow then
        onClickCloseCalendar()
        calendarWindow:destroy()
        calendarWindow = nil
    end
end

function hide()
    bottomMenu:hide()
    bottomMenu:lower()

    if calendarWindow and not calendarWindow:isHidden() then
        onClickCloseCalendar()
    end
end

function show()
    if boundaryTimer then
        removeEvent(boundaryTimer)
        boundaryTimer = nil
    end
    if tipIndex and bottomMenu:isHidden() then
        showRandomTip()
    end
    bottomMenu:show()
    bottomMenu:raise()
    bottomMenu:focus()
    tickSchedule()
end

-- @ Store showoff
function setShowOffData(data)
    if not data or not data.description or data.description == '' then
        return
    end

    tipIndex = nil
    showOffWindow.title:setText(data.title or '')
    showOffWidget.description:setText(data.description)
    local height = math.max(64, showOffWidget.description:getTextTotalSize().height + 2)
    showOffWidget.description:setHeight(height)
    showOffWidget:setHeight(height)
    local image = showOffWidget.image
    image.pendingUrl = nil
    if data.image and data.image:sub(1, 4):lower() == "http" then
        image:setImageSource('')
        image.pendingUrl = data.image
        HTTP.downloadImage(data.image, function(path, err)
            if err then
                g_logger.warning("HTTP error: " .. err .. " - " .. data.image)
            elseif not image:isDestroyed() and image.pendingUrl == data.image then
                image:setImageSource(path)
            end
        end)
    else
        image:setImageSource(data.image or '')
    end
end

-- Use civil dates for comparisons. Noon avoids DST transitions when normalizing
-- the leading and trailing days of each six-week page.
local palette = {
    green = {'#317500', '#245500'}, orange = {'#ce4b00', '#913400'},
    gold = {'#987000', '#715200'}, red = {'#d92e00', '#942000'},
    blue = {'#216191', '#18456a'}
}
local events = {}
local monthOffset = 0
local serverOffsetMs
local lastDay
local function now()
    if serverOffsetMs then return os.date('!*t', math.floor((g_clock.millis() + serverOffsetMs) / 1000)) end
    return os.date('*t')
end

local function dateAt(year, month, day)
    return os.date('*t', os.time{year = year, month = month, day = day, hour = 12})
end

local function key(date)
    return date.year * 10000 + date.month * 100 + date.day
end

local function parseDay(value)
    if type(value) == 'number' and value >= 0 and value <= 4294967295 then
        return key(os.date('*t', value))
    end
    if type(value) ~= 'string' then return end
    local y, m, d = value:match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$')
    if not y then return end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if y < 1971 or y > 2099 or m < 1 or m > 12 or d < 1 or d > 31 then return end
    local date = dateAt(y, m, d)
    if date.day == d then return key(date) end
end

local function color(value, fallback)
    local hex = type(value) == 'string' and value:match('^#?(%x%x%x%x%x%x)$')
    return hex and '#' .. hex or fallback
end

local function fillDay(widget, date, active, summary)
    widget:clearEvents()
    widget:recursiveGetChildById('fill'):setOn(active)
    if not summary then
        widget:recursiveGetChildById('dayAndSeason'):setOn(true)
        local label = widget:recursiveGetChildById('day')
        label:setOn(true)
        label:setWidth(24)
        label:setText(tostring(date.day))
    end
    local id = key(date)
    local matches = {}
    for _, event in ipairs(events) do
        if event.start <= id and event.finish >= id then
            matches[#matches + 1] = event
        end
    end
    for i, event in ipairs(matches) do
        if i == 3 and #matches > 3 then
            local names = {}
            for j = i, #matches do names[#names + 1] = matches[j].name end
            event = {name = '+' .. #names .. ' more', description = table.concat(names, '\n'),
                     active = '#585858', inactive = '#505050'}
        end
        widget:addScheduleEvent(event, active, summary and onClickOnCalendar or nil,
                                not event.daily and (id == event.start or id == event.finish))
        if i == 3 then break end
    end
end

local function refreshSummary(today)
    lastDay = key(today)
    fillDay(activeScheduleEvent, today, true, true)
    fillDay(upcomingScheduleEvent, dateAt(today.year, today.month, today.day + 1), false, true)
end

local function updateClock(today)
    calendarCurrentDate:setText(string.format('%04d-%02d-%02d, %02d:%02d %s',
        today.year, today.month, today.day, today.hour, today.min, serverOffsetMs and 'Server' or 'Local'))
end

function reloadEventsSchedulerCurrentPage()
    local today = now()
    local first = dateAt(today.year, today.month + monthOffset, 1)
    local leading = (first.wday + 5) % 7
    for i = 0, 41 do
        local date = dateAt(first.year, first.month, 1 + i - leading)
        local column = calendarWindow:recursiveGetChildById('row' .. ((i + 1) % 7))
        local cell = column:getChildById('line' .. math.floor(i / 7))
        fillDay(cell, date, date.month == first.month, false)
    end
    calendarCurrentMonth:setText(os.date('%B %Y', os.time(first)))
    calendarPrevButton:setEnabled(monthOffset > -1)
    calendarNextButton:setEnabled(monthOffset < 11)
    updateClock(today)
end

function onClickOnPreviousCalendar()
    monthOffset = math.max(-1, monthOffset - 1)
    reloadEventsSchedulerCurrentPage()
end

function onClickOnNextCalendar()
    monthOffset = math.min(11, monthOffset + 1)
    reloadEventsSchedulerCurrentPage()
end

function onClickOnCalendar()
    if not calendarWindow then
        g_ui.importStyle('calendar')
        calendarWindow = g_ui.createWidget('CalendarGrid', rootWidget)
        calendarCurrentMonth = calendarWindow.calendarCurrentMonth
        calendarCurrentDate = calendarWindow.calendarCurrentDate
        calendarPrevButton = calendarWindow.calendarPrevButton
        calendarNextButton = calendarWindow.calendarNextButton
    elseif calendarWindow:isVisible() then
        calendarWindow:raise()
        return
    end
    monthOffset = 0
    calendarWindow:show()
    calendarWindow:raise()
    calendarWindow:centerIn('parent')
    calendarWindow:removeAnchor(AnchorHorizontalCenter)
    calendarWindow:removeAnchor(AnchorVerticalCenter)
    reloadEventsSchedulerCurrentPage()
    g_keyboard.bindKeyPress('Escape', onClickCloseCalendar)
    if EnterGame then EnterGame.requestSchedule() end
end

function onClickCloseCalendar()
    if not calendarWindow or calendarWindow:isHidden() then return end
    calendarWindow:hide()
    calendarWindow:lower()
    g_keyboard.unbindKeyPress('Escape', onClickCloseCalendar)
end

function updateScheduleHighlight()
    if boundaryTimer then
        removeEvent(boundaryTimer)
        boundaryTimer = nil
    end
    if not g_game.isOnline() then return end
    local panel = modules.game_mainpanel
    local button = panel and panel.getButton and panel.getButton('eventScheduleButton')
    if not button then return end

    local clockMs = serverOffsetMs and g_clock.millis() + serverOffsetMs or os.time() * 1000
    local clock = math.floor(clockMs / 1000)
    local active = false
    local nextChange
    for _, event in ipairs(events) do
        if not event.daily then
            if event.startClock and event.endClock then
                if clock >= event.startClock and clock < event.endClock then active = true end
                local boundary = clock < event.startClock and event.startClock or event.endClock
                if boundary > clock and (not nextChange or boundary < nextChange) then
                    nextChange = boundary
                end
            else
                -- Legacy EVT1 only provides dates. Its default server save is 10:00.
                local day = serverOffsetMs and key(os.date('!*t', clock - 10 * 3600)) or key(now())
                if day >= event.start and (day < event.finish or day == event.start) then active = true end
            end
        end
    end
    button:getChildById('highlight'):setVisible(active)
    button:getChildById('brightButton'):setVisible(active)
    -- The regular calendar tick handles later boundaries and XML reloads.
    if nextChange and nextChange * 1000 - clockMs <= 60000 then
        boundaryTimer = scheduleEvent(function()
            boundaryTimer = nil
            updateScheduleHighlight()
        end, nextChange * 1000 - clockMs)
    end
end

function tickSchedule()
    if bottomMenu:isHidden() and not g_game.isOnline() then return end
    updateScheduleHighlight()
    local today = now()
    if lastDay ~= key(today) then
        refreshSummary(today)
        if calendarWindow and calendarWindow:isVisible() then reloadEventsSchedulerCurrentPage() end
    elseif calendarWindow and calendarWindow:isVisible() then
        updateClock(today)
    end
    if EnterGame then EnterGame.requestSchedule() end
end

function setServerSchedule(clock, rows, boosted)
    -- Use the same monotonic clock as scheduleEvent, independent of local clock changes.
    serverOffsetMs = clock and clock * 1000 - g_clock.millis() or nil
    events = {}
    local today = now()
    for index, row in ipairs(rows or {}) do
        local start, finish = parseDay(row.startdate), parseDay(row.enddate)
        if start and finish and finish >= start and type(row.name) == 'string' then
            local colors = palette[row.color] or palette.green
            events[#events + 1] = {
                start = start, finish = finish, name = row.name, description = row.description or '',
                startClock = row.startClock, endClock = row.endClock,
                active = color(row.colorlight, colors[1]), inactive = color(row.colordark, colors[2]),
                priority = tonumber(row.displaypriority) or 100, index = index, season = row.isseasonal
            }
        end
    end
    table.sort(events, function(a, b)
        if a.priority == b.priority then return a.index < b.index end
        return a.priority < b.priority
    end)
    if boosted and pendingBoostedData then
        for _, kind in ipairs({'creature', 'boss'}) do
            local entry = pendingBoostedData[kind]
            if entry and entry.name then
                local colors = kind == 'boss' and palette.gold or palette.green
                events[#events + 1] = {start = key(today), finish = key(today), daily = true,
                    name = entry.name, description = 'Boosted ' .. kind .. ' of the day.',
                    active = colors[1], inactive = colors[2]}
            end
        end
    end
    refreshSummary(today)
    updateScheduleHighlight()
    if calendarWindow and calendarWindow:isVisible() then reloadEventsSchedulerCurrentPage() end
end


local function normalizeBoostedData(data)
    if not data then
        return nil
    end

    local creature = data.creature
    local boss = data.boss

    return {
        creatureRaceId = data.creatureraceid or data.raceid or (creature and (creature.raceId or creature.raceid)),
        bossRaceId = data.bossraceid or (boss and (boss.raceId or boss.raceid)),
        creatureLookType = data.creaturelooktype or data.creatureLookType or (creature and creature.type),
        bossLookType = data.bosslooktype or data.bossLookType or (boss and boss.type),
        creatureOutfit = creature and creature.outfit,
        bossOutfit = boss and boss.outfit,
    }
end

local function resolveBoostedOutfit(raceId, lookType)
    if raceId and raceId > 0 then
        local raceData = g_things.getRaceData(raceId)
        if raceData and raceData.raceId ~= 0 and raceData.outfit and raceData.outfit.type and raceData.outfit.type > 0 then
            return raceData.outfit
        end
    end

    if lookType and lookType > 0 then
        return { type = lookType }
    end

    return nil
end

local function clearBoostedTooltip(panel)
    if not panel then
        return
    end

    if panel.removeTooltip then
        panel:removeTooltip()
    else
        panel:setTooltip('')
    end
end

local function resolveBoostedName(entry, raceId, lookType)
    if entry and entry.name and entry.name ~= '' then
        return entry.name
    end

    if raceId and raceId > 0 then
        local raceData = g_things.getRaceData(raceId)
        if raceData and raceData.name and raceData.name ~= '' then
            return raceData.name
        end
    end

    return nil
end

local function applyBoostedTooltip(hitArea, titleLine, bodyLine)
    if not hitArea then
        return
    end

    if titleLine and bodyLine and titleLine ~= '' and bodyLine ~= '' then
        hitArea:setSpecialToolTip({
            { header = titleLine, info = bodyLine }
        })
        hitArea:setTooltipDelay(0)
    else
        clearBoostedTooltip(hitArea)
    end
end

local function setBoostedCreatureTooltip(name)
    if name and name ~= '' then
        applyBoostedTooltip(
            creatureHitArea,
            tr("Today's boosted creature: %s", name),
            tr('Boosted creatures yield more experience points, carry more loot than usual and respawn at a faster rate.')
        )
    else
        applyBoostedTooltip(creatureHitArea, nil, nil)
    end
end

local function setBoostedBossTooltip(name)
    if name and name ~= '' then
        applyBoostedTooltip(
            bossHitArea,
            tr("Today's boosted boss: %s", name),
            tr('Boosted boss contain more loot and count more kills for your bosstiary.')
        )
    else
        applyBoostedTooltip(bossHitArea, nil, nil)
    end
end

local function updateBoostedTooltips(data)
    if not data then
        setBoostedCreatureTooltip(nil)
        setBoostedBossTooltip(nil)
        return
    end

    local creature = data.creature
    local boss = data.boss
    local normalized = normalizeBoostedData(data)

    setBoostedCreatureTooltip(resolveBoostedName(creature, normalized and normalized.creatureRaceId, normalized and normalized.creatureLookType))
    setBoostedBossTooltip(resolveBoostedName(boss, normalized and normalized.bossRaceId, normalized and normalized.bossLookType))
end

local function startBoostedAnimation(outfitWidget)
    local creature = outfitWidget and outfitWidget.getCreature and outfitWidget:getCreature()
    if not creature then
        return
    end

    creature:setAnimate(true)
    creature:setStaticWalking(BOOSTED_WALK_SPEED)
end

-- (internal) set creature/boss to boosted slot
local function applyToBoostedSlot(raceId, lookType, outfitData, outfitWidget, imageWidget, label)
    if not outfitWidget or not imageWidget then
        return false
    end

    local outfit = outfitData
    if not outfit or not outfit.type or outfit.type <= 0 then
        outfit = resolveBoostedOutfit(raceId, lookType)
    end
    if not outfit then
        if raceId or lookType then
            g_logger.warning(string.format('[bottommenu] Boosted %s not found (raceId=%s, lookType=%s).',
                label or 'creature', tostring(raceId), tostring(lookType)))
        end
        return false
    end

    outfitWidget:setOutfit(outfit)
    outfitWidget:setVisible(true)
    imageWidget:setVisible(false)
    startBoostedAnimation(outfitWidget)

    local hitArea = outfitWidget == monsterOutfit and creatureHitArea or (outfitWidget == bossOutfit and bossHitArea or nil)
    if hitArea and hitArea.raise then
        hitArea:raise()
    end

    return true
end

local function tryApplyBoostedData(data)
    if not data or not monsterOutfit or not bossOutfit then
        return false
    end

    if not modules.game_things or not modules.game_things.isLoaded or not modules.game_things.isLoaded() then
        return false
    end

    local normalized = normalizeBoostedData(data)
    if not normalized then
        return false
    end

    applyToBoostedSlot(normalized.creatureRaceId, normalized.creatureLookType, normalized.creatureOutfit, monsterOutfit, monsterImage, 'creature')
    applyToBoostedSlot(normalized.bossRaceId, normalized.bossLookType, normalized.bossOutfit, bossOutfit, bossImage, 'boss')
    return true
end

function onThingsLoaded()
    if pendingBoostedData then
        tryApplyBoostedData(pendingBoostedData)
    end
end

function setBoostedCreatureAndBoss(data)
    pendingBoostedData = data
    updateBoostedTooltips(data)
    if not tryApplyBoostedData(data) then
        scheduleEvent(function()
            tryApplyBoostedData(pendingBoostedData)
        end, 250)
    end
end

function applyConfiguredBoostedCreatures()
    if BoostedCreatures then
        setBoostedCreatureAndBoss(BoostedCreatures)
    end
end
