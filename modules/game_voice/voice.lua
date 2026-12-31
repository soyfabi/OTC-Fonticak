local window, button, timer, held
local joined, muted = false, false
local action = 'Push to Talk'
local group, lastStatus, nextRefresh, ready = {}, nil, 0, false
local function request(action, name)
    local protocol = g_game.getProtocolGame()
    if not ready or not protocol or not g_game.isOnline() then return end
    local msg = OutputMessage.create()
    msg:addU8(0x4E)
    msg:addString(action .. ':' .. (name or ''))
    protocol:send(msg)
end
local labels = {
    [-3] = 'Audio device unavailable', [-2] = 'No voice ticket', [-1] = 'Voice unavailable',
    [0] = 'Offline', [1] = 'Connecting...', [2] = 'Connected', [3] = 'Talking', [4] = 'Reconnecting...'
}

local function release()
    held = nil
    if g_voice then g_voice.talk(false) end
end

local function press(_, key)
    if not joined or muted or not g_window.hasFocus() or not key then return false end
    if g_voice.status() ~= 2 then return false end
    held = key
    g_voice.talk(true)
    return true
end

local function update()
    local status = joined and g_voice.status() or 0
    if held then
        if not g_window.hasFocus() or not g_keyboard.isKeyPressed(held) or muted
            or (status ~= 2 and status ~= 3) then
            release()
        else
            g_voice.talk(true)
        end
    end
    if not window:isVisible() then return end
    if lastStatus == status and g_clock.millis() < nextRefresh then return end
    lastStatus, nextRefresh = status, g_clock.millis() + 500
    local shortcut = Keybind.formatActionShortcut('UI', action)
    window.channel.status:setText(tr(labels[status] or 'Offline'))
    window.channel.status:setColor(status == 3 and '#68ef85' or status == 2 and '#98d7f7' or '#edbd87')
    window.hint:setText(muted and tr('Microphone muted') or
        (shortcut and tr('Hold %s to talk', shortcut) or tr('Assign a hotkey')))
    window.indicator:setImageSource(muted and '/images/topbuttons/audio_mute' or '/images/topbuttons/audio')
    window.muteButton:setText(muted and tr('Unmute') or tr('Mute mic'))
    window.joinButton:setText(joined and tr('Leave') or tr('Join'))
    window.info:setText(status == -2 and tr('Waiting for authorization from the voice server.') or
        tr('Change Push to Talk in General Hotkeys.'))
end

local function displayGroup()
    local private = group.owner and group.owner ~= ''
    local player = g_game.getLocalPlayer()
    local leader = private and player and player:getName() == group.owner
    local invited = group.invite and group.invite ~= ''
    window.channel.title:setText(private and tr('Private room') or tr('Server room'))
    window.groupButton:setText(private and tr('Leave group') or tr('Create group'))
    window.groupButton:setEnabled(not invited)
    window.invite:setEnabled(leader == true)
    window.kick:setEnabled(leader == true)
    window.target:setEnabled(leader == true)
    window.members:setText(private and table.concat(group.members, '   /   ') or tr('No private group'))
    window.notice:setText(invited and tr('Invitation from %s', group.invite) or
        (group.message and group.message ~= '' and group.message or
        (private and tr('Leader: %s', group.owner) or tr('Create a group to invite a character.'))))
    window.accept:setVisible(invited == true)
    window.reject:setVisible(invited == true)
end

local function onGroup(_, _, payload)
    local ok, data = pcall(json.decode, payload)
    if not ok or type(data) ~= 'table' then return end
    if data.ready then
        ready = true
        if joined then request('join') end
        return
    end
    group = data
    if data.joined == false and joined then
        release()
        joined = false
        g_voice.stop()
    elseif data.joined == true and not joined then
        joined = true
        g_voice.start()
    end
    displayGroup()
    if data.invite and data.invite ~= '' and not window:isVisible() then toggle() end
end

local function join()
    release()
    joined = true
    g_voice.start()
    request('join')
    lastStatus = nil
    update()
end

local function leave()
    release()
    joined = false
    g_voice.stop()
    lastStatus = nil
    update()
end

function toggle()
    if window:isVisible() then
        window:hide()
    else
        window:show()
        window:raise()
        window:focus()
        lastStatus = nil
        displayGroup()
        update()
    end
end

local function login()
    if timer then removeEvent(timer) end
    join()
    timer = cycleEvent(update, 50)
end

local function logout()
    if timer then removeEvent(timer) timer = nil end
    window:hide()
    group, ready = {}, false
    leave()
end

function init()
    if not g_voice then return end
    window = g_ui.displayUI('voice')
    muted = g_settings.getBoolean('voiceMicMuted')
    window.closeButton.onClick = toggle
    window.joinButton.onClick = function()
        if joined then request('stop') leave() else join() end
    end
    window.muteButton.onClick = function()
        release()
        muted = not muted
        lastStatus = nil
        g_settings.set('voiceMicMuted', muted)
        update()
    end
    window.groupButton.onClick = function()
        request(group.owner and group.owner ~= '' and 'leave' or 'create')
    end
    window.invite.onClick = function() request('invite', window.target:getText():trim()) end
    window.kick.onClick = function() request('kick', window.target:getText():trim()) end
    window.accept.onClick = function() request('accept') end
    window.reject.onClick = function() request('reject') end
    ProtocolGame.registerExtendedOpcode(154, onGroup)
    button = modules.client_topmenu.addLeftGameButton('voiceChatButton', tr('Voice Chat'),
        '/images/topbuttons/audio', toggle)
    Keybind.new('UI', action, 'Insert', '')
    Keybind.bind('UI', action, {
        {type = KEY_DOWN, callback = press}, {type = KEY_UP, callback = release}
    }, g_ui.getRootWidget())
    connect(g_game, {onGameStart = login, onGameEnd = logout})
    if g_game.isOnline() then login() end
end

function terminate()
    if not window then return end
    disconnect(g_game, {onGameStart = login, onGameEnd = logout})
    ProtocolGame.unregisterExtendedOpcode(154)
    logout()
    Keybind.delete('UI', action)
    if button then button:destroy() end
    window:destroy()
end
