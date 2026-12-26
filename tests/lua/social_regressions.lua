-- From the repository root: TZ=America/New_York lua5.1 tests/lua/social_regressions.lua
-- Give each client script a private environment, exposing locals only to tests.
local function noop() end
local function loadModule(path, exports, env)
    local file = assert(io.open('modules/' .. path .. '.lua'))
    local source = file:read('*a')
    file:close()
    local chunk = assert(loadstring(source .. '\n' .. (exports or ''), '@' .. path))
    env = setmetatable(env or {}, {__index = _G})
    setfenv(chunk, env)()
    return env
end

local function connect(widget, hooks)
    for event, fn in pairs(hooks) do
        assert(not widget[event], 'duplicate connection: ' .. event)
        widget[event] = fn
    end
end
local function disconnect(widget, hooks)
    for event, fn in pairs(hooks) do
        if widget[event] == fn then widget[event] = nil end
    end
end
local function widget()
    return setmetatable({
        isDestroyed = function() return false end,
        setVisible = function(self, visible) self.visible = visible end,
        getChildById = function(self) return self end
    }, {__index = function(_, key)
        if not key:match('^on') then return noop end
    end})
end

local now, sent, settings = 0, {}, {}
local timer
local protocol = {send = function(_, msg) sent[#sent + 1] = msg.text end}
local game = {
    isOnline = function() return true end,
    getProtocolGame = function() return protocol end,
    getWorldName = function() return 'Test' end,
    getCharacterName = function() return 'Alice' end
}
local social = loadModule('game_social/social', [[
    start, finish, save, reply, timestamp = onGameStart, onGameEnd, queuePrivacy, receive, startTimestamp
]], {
    g_game = game, g_clock = { millis = function() return now end },
    scheduleEvent = function(callback, delay)
        timer = {callback = callback, delay = delay}
        return timer
    end,
    removeEvent = function(event) assert(timer == event) timer = nil end,
    modules = {client_options = {getOption = noop}}, displayErrorBox = noop,
    OutputMessage = {create = function()
        return {addU8 = noop, addString = function(self, text) self.text = text end}
    end},
    g_settings = {get = function(k) return settings[k] end, exists = function(k) return settings[k] ~= nil end,
        set = function(k,v) settings[k] = v end, remove = function(k) settings[k] = nil end, save = noop}
})
local a, b = '101010101010', '010101010101'
social.start()
social.save(a)
now = 500
social.save(b)
assert(sent[#sent] == 'save|privacy|' .. a)
social.reply(nil, nil, {action = 'privacy', error = 'First write failed'})
assert(sent[#sent] == 'save|privacy|' .. b)
social.finish()
assert(settings['social-privacy-4-Test-Alice'] == b)
social.start()
social.reply(nil, nil, {privacy = b})
social.finish()
assert(not next(settings))

-- An early acknowledgement must still respect the cooldown. Only send the
-- most recent edit and recover it after disconnecting before the timer fires.
social.start()
social.save(a)
now = now + 100
social.save(b)
social.reply(nil, nil, {privacy = a})
assert(timer and timer.delay == 300)
social.save('111111111111')
social.finish()
assert(not timer and settings['social-privacy-4-Test-Alice'] == '111111111111')
social.start()
assert(sent[#sent - 1] == 'save|privacy|111111111111')
social.reply(nil, nil, {privacy = '111111111111'})
social.finish()
assert(not next(settings))

-- Both transitions must retain the chosen wall-clock hour.
for _, day in ipairs({{3, 7}, {10, 31}}) do
    local today = os.time({year = 2026, month = day[1], day = day[2], hour = 18})
    social.os = {date = function() return os.date('*t', today) end,
        time = function(date) return date and os.time(date) or today end}
    local stamp = social.timestamp({immediate = {isChecked = function() return false end},
        hour = {getText = function() return '12' end}, minute = {getText = function() return '30' end}})
    assert(stamp == os.time({year = 2026, month = day[1], day = day[2] + 1, hour = 12, min = 30}))
end

local button, bell = widget(), widget()
function bell:isExplicitlyVisible() return self.visible end
local showBell, swinging = true, false
local menu, opened = {}, false
function bell:containsPoint() return true end
function menu:addOption(label, callback)
    assert(label == 'Disable Notification Bell')
    self.disable = callback
end
function menu:display(pos) self.pos = pos end
local alerts = loadModule('game_mainpanel/notifications', nil, {
    g_game = game, g_clock = {millis = function() return 0 end}, connect = connect, disconnect = disconnect,
    MouseLeftButton = 1, MouseRightButton = 2,
    g_ui = {createWidget = function(style) return style == 'PopupMenu' and menu or bell end}, tr = string.format,
    removeEvent = function() swinging = false end,
    scheduleEvent = function() swinging = true return 1 end,
    modules = {game_interface = {getMapPanel = noop}, client_topmenu = {updatePingWidgetPosition = noop},
        client_options = {getOption = function(key) assert(key == 'showNotificationBell') return showBell end}}
})
alerts.modules.client_options.setOption = function(key, value)
    assert(key == 'showNotificationBell')
    showBell = value
    alerts.refreshNotificationBell()
end
alerts.setButtonAlert(button, true, 1, 'Social', function() opened = true end)
assert(bell.visible and swinging)
local pos = {x = 10, y = 12}
assert(bell:onMouseRelease(pos, alerts.MouseRightButton))
assert(menu.pos == pos and not opened and showBell)
menu.disable()
assert(not bell.visible and not swinging and button.onDestroy)
alerts.modules.client_options.setOption('showNotificationBell', true)
assert(bell:onMouseRelease(pos, alerts.MouseLeftButton) and opened)
alerts.modules.client_options.setOption('showNotificationBell', false)
alerts.setButtonAlert(button, false)
alerts.setButtonAlert(button, true, 2, 'Reward Wall', noop)
assert(not bell.visible and not swinging)
showBell = true
alerts.refreshNotificationBell()
assert(bell.visible and swinging)
alerts.clearButtonAlerts()
for i = 1, 2 do
    alerts.setButtonAlert(button, true, 1, 'Social', noop)
    assert(button.onDestroy and bell.visible)
    alerts.clearButtonAlerts()
    assert(not button.onDestroy)
end
alerts.setButtonAlert(button, true, 1, 'Social', noop)
button.onDestroy(button)
assert(not bell.visible)

local map = widget()
for i = 1, 2 do
    local menu = loadModule('client_topmenu/topmenu', 'hook = hookPingGeometry; topMenu = mockMenu', {
        mockMenu = widget(), connect = connect, disconnect = disconnect, g_game = {}, g_app = {},
        g_platform = {isMobile = noop}, Keybind = {delete = noop}
    })
    menu.hook(map, true)
    assert(map.onZoomChange and map.onGeometryChange)
    menu.terminate()
    assert(not map.onZoomChange and not map.onGeometryChange)
end

local proficiency = loadModule('game_proficiency/proficiency', 'highlight = setProficiencyModuleButtonAttention',
    {modules = {}})
proficiency.WeaponProficiency.button = button
proficiency.highlight(true)
assert(button.visible)
proficiency.modules.game_mainpanel = {}
proficiency.highlight(false)
assert(not button.visible)

local active
local compendium = loadModule('game_compendium/game_compendium', nil, {
    Controller = {new = function() return {} end}, g_game = game, tr = string.format,
    g_settings = {getNode = function() return {['Test/Alice'] = true} end},
    modules = {game_mainpanel = {addToggleButton = function() return button end,
        setButtonAlert = function(_, value) active = value end}}
})
compendium.compendiumController:onGameStart()
assert(active == false)
game.getCharacterName = function() return 'Bob' end
compendium.compendiumController:onGameStart()
assert(active == true)
print('Social regression tests passed')
