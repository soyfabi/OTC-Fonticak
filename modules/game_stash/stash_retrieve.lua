StashRetrieve = {}

local quickTarget, expiry

function StashRetrieve.cancelQuickClick()
    if expiry then removeEvent(expiry) end
    if quickTarget then quickTarget:destroy() end
    quickTarget, expiry = nil, nil
end

-- The stash is hidden after the first release. Keep just the original
-- click point active for the rest of the double-click interval.
local function armQuickClick(dialog, click, confirm)
    if not click then return end
    local remaining = click.deadline - g_clock.millis()
    if remaining <= 0 then return end
    local target = g_ui.createWidget('UIWidget', dialog:getParent())
    quickTarget = target
    target:setFocusable(false)
    target:setRect({x = click.x - 6, y = click.y - 6, width = 13, height = 13})
    target:raise()
    expiry = scheduleEvent(StashRetrieve.cancelQuickClick, remaining)
    target.onMousePress = function(_, _, button)
        if button ~= MouseLeftButton or g_keyboard.isCtrlPressed()
            or g_clock.millis() > click.deadline then return true end
        removeEvent(expiry)
        expiry = scheduleEvent(StashRetrieve.cancelQuickClick, 1000)
        target.onMouseRelease = function(self, pos, released)
            local valid = released == MouseLeftButton and self:containsPoint(pos)
                and dialog:isVisible() and not g_keyboard.isCtrlPressed()
            StashRetrieve.cancelQuickClick()
            if valid and StashSelection.canQuickRetrieve() then confirm(true) end
            return true
        end
        return true
    end
end

function StashRetrieve.open(dialog, entry, onCancel, onConfirm, secondClick)
    StashRetrieve.cancelQuickClick()
    local bar = dialog.amountScrollBar
    local icon = dialog.item
    local digits = ''
    icon:setItemId(entry.itemId)
    ItemsDatabase.setTier(icon, entry.tier)
    local function display(value)
        icon.itemCountLabel:setText(tostring(value))
        icon:setItemCount(math.min(value, 100))
    end

    bar.onValueChange = nil
    bar:setMinimum(1)
    bar:setMaximum(entry.amount)
    bar:setValue(entry.amount)
    display(entry.amount)
    bar.onValueChange = function(_, value)
        StashRetrieve.cancelQuickClick()
        digits = ''
        display(value)
    end

    local function finish(confirmed)
        if not dialog:isVisible() then return end
        StashRetrieve.cancelQuickClick()
        g_modalManager.hide(dialog)
        dialog:hide()
        if confirmed then
            onConfirm(bar:getValue())
        else
            onCancel()
        end
    end

    dialog.buttonCancel.onClick = function() finish(false) end
    dialog.buttonOk.onClick = function() finish(true) end
    dialog.onKeyPress = function(_, key, modifiers)
        StashRetrieve.cancelQuickClick()
        if modifiers ~= KeyboardNoModifier then return false end
        if key == KeyEscape then
            finish(false)
        elseif key == KeyEnter then
            finish(true)
        elseif key == KeyLeft or key == KeyRight then
            digits = ''
            bar:setValue(bar:getValue() + (key == KeyLeft and -1 or 1))
        else
            local input = digits
            if key >= Key0 and key <= Key9 then
                input = input .. tostring(key - Key0)
            elseif key >= KeyNumpad0 and key <= KeyNumpad9 then
                input = input .. tostring(key - KeyNumpad0)
            elseif key == KeyBackspace then
                input = input:sub(1, -2)
            else
                return false
            end
            local count = math.max(1, math.min(entry.amount, tonumber(input) or 1))
            bar:setValue(count)
            -- The slider clamps 0 to 1. Keep the typed buffer independent of it.
            digits = input
        end
        return true
    end
    -- Keep the second-click area away from the slider and confirmation buttons.
    dialog:setMarginTop(0)
    dialog:show()
    if secondClick and secondClick.x >= dialog:getX() - 6
        and secondClick.x <= dialog:getX() + dialog:getWidth() + 6
        and secondClick.y >= dialog:getY() - 6
        and secondClick.y <= dialog:getY() + dialog:getHeight() + 6 then
        dialog:setMarginTop(secondClick.y - dialog:getY() + 12)
    end
    g_modalManager.show(dialog, {onClose = StashRetrieve.cancelQuickClick})
    armQuickClick(dialog, secondClick, finish)
end
