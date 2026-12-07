-- private variables
local background
local worldTransition
local WORLD_TRANSITION_DURATION = 360
local bgEffectEvent = nil
local toggleState = true  -- controls which effect  is active
local timeLoopBackgroundEffect = 5000 -- 5 seconds

local function clearWorldTransition()
    if worldTransition then
        g_effects.cancelFade(worldTransition)
        worldTransition:destroy()
        worldTransition = nil
    end
end

-- public functions
function init()
    background = g_ui.displayUI('background')
    background:lower()

    local terminalShortcutButton = background:getChildById('terminalShortcutButton')
    if terminalShortcutButton then
        terminalShortcutButton:raise()
    end
    if modules.client_terminal and modules.client_terminal.syncTerminalShortcutButtons then
        modules.client_terminal.syncTerminalShortcutButtons()
    end

    startBackgroundEffectLoop() -- start the background effect loop
end

function terminate()
    clearWorldTransition()
    if bgEffectEvent then
        removeEvent(bgEffectEvent)
        bgEffectEvent = nil
    end
    background:destroy()

    background = nil
end

function hide()
    background:hide()
    if bgEffectEvent then
        removeEvent(bgEffectEvent)
        bgEffectEvent = nil
    end
end

function show()
    clearWorldTransition()
    background:show()
    local terminalShortcutButton = background:getChildById('terminalShortcutButton')
    if terminalShortcutButton then
        terminalShortcutButton:raise()
    end
    startBackgroundEffectLoop()
end

function fadeIntoWorld()
    if not background:isVisible() then
        return
    end

    worldTransition = g_ui.createWidget('LoginBackgroundImage', background:getParent())
    worldTransition:setPhantom(true)
    hide()
    g_effects.fadeOut(worldTransition, WORLD_TRANSITION_DURATION, nil, clearWorldTransition)
end

function getBackground()
    return background
end

-- 🔄 example of how to use the particles widget
function startBackgroundEffectLoop()
    if bgEffectEvent then
        removeEvent(bgEffectEvent)
        bgEffectEvent = nil
    end

    local function switchEffect()
        if not background then
            return
        end

        local particlesWidget = background:getChildById('particles') -- background is the root widget of the background module
        if not particlesWidget then
            return
        end

        if toggleState then
            particlesWidget:setEffect('background-effect')
        else
            particlesWidget:setEffect('background2-effect')
        end
        toggleState = not toggleState

        -- repeat every 5 seconds (adjust the time you want)
        bgEffectEvent = scheduleEvent(switchEffect, timeLoopBackgroundEffect)
    end

    -- start the first effect change
    switchEffect()
end
