StashRetrieve = {}

function StashRetrieve.open(dialog, entry, onCancel, onConfirm)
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
        digits = ''
        display(value)
    end

    local function finish(confirmed)
        if not dialog:isVisible() then return end
        dialog:unlock()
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
            digits = input == '' and '' or tostring(count)
        end
        return true
    end
    dialog:show()
    dialog:raise()
    dialog:lock()
    dialog:focus()
end
