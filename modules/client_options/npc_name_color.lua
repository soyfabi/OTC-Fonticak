local Color = { default = '#00bc00' }
local presets = {
    { 'Green', Color.default }, { 'Red', '#ff5252' }, { 'Blue', '#499aff' },
    { 'Violet', '#bb83ff' }, { 'Yellow', '#ffdf44' }, { 'Orange', '#ff9933' },
    { 'White', '#ffffff' }, { 'Cyan', '#39eeee' }, { 'Pink', '#ff80bf' }
}
local panel, dialog

local function parse(text)
    local rgb = type(text) == 'string' and text:match('^#?(%x%x%x%x%x%x)$')
    return rgb and '#' .. rgb:lower()
end

function Color.normalize(value)
    return parse(value) or Color.default
end

local function sync(value)
    local choice = 'custom'
    for _, preset in ipairs(presets) do
        if preset[2] == value then
            choice = value
            break
        end
    end
    panel.npcNameColor:setCurrentOptionByData(choice, true)
    panel.preview:setColor(value)
    panel.preview:setTooltip(value:upper())
end

function Color.apply(value)
    if panel then sync(value) end
    if g_gameConfig.setNpcNameColor then g_gameConfig.setNpcNameColor(value) end
    local info = modules.game_creatureinformation
    if info and info.refreshNpcNameColor then
        info.refreshNpcNameColor()
    end
end

function Color.setEnabled(enabled)
    if panel then panel:setEnabled(enabled) end
end

function Color.close()
    if dialog then
        dialog:destroy()
        dialog = nil
    end
end

local function edit()
    if dialog then return end
    dialog = g_ui.displayUI('styles/interface/npc_color')
    local channels = { dialog.red, dialog.green, dialog.blue }
    local updating = false

    local function refresh()
        if updating then return end
        local value = parse(dialog.hex:getText())
        dialog.ok:setEnabled(value ~= nil)
        if not value then return end
        updating = true
        dialog.preview:setColor(value)
        dialog.swatch:setBackgroundColor(value)
        for i, row in ipairs(channels) do
            local n = tonumber(value:sub(2 * i, 2 * i + 1), 16)
            row.slider:setValue(n)
            row.amount:setText(n)
        end
        updating = false
    end

    local function slide()
        if not updating then
            dialog.hex:setText(string.format('#%02X%02X%02X', dialog.red.slider:getValue(),
                dialog.green.slider:getValue(), dialog.blue.slider:getValue()))
        end
    end
    for _, row in ipairs(channels) do
        row.slider:setMinimum(0)
        row.slider:setMaximum(255)
        row.slider:setDefaultScroll()
        row.slider.onValueChange = slide
    end
    dialog.hex.onTextChange = refresh
    dialog.hex:setText(getOption('npcNameColor'):upper())
    dialog.ok.onClick = function()
        local value = parse(dialog.hex:getText())
        if value then
            setOption('npcNameColor', value)
            Color.close()
        end
    end
    dialog.onEnter = dialog.ok.onClick
    dialog.cancel.onClick = Color.close
    dialog.onEscape = Color.close
    dialog:lock()
    dialog.hex:focus()
    dialog.hex:selectAll()
end

function Color.setup(hud)
    panel = hud:recursiveGetChildById('npcColorPanel')
    local combo = panel.npcNameColor
    for _, preset in ipairs(presets) do
        combo:addOption(tr(preset[1]), preset[2])
    end
    combo:addOption(tr('Custom Color'), 'custom')
    combo.onPopupOptionCreate = function(_, row, value)
        local sample = g_ui.createWidget('NpcColorSwatch', row)
        sample:setBackgroundColor(value == 'custom' and getOption('npcNameColor') or value)
        -- Selecting the active combo entry normally emits no change event.
        if value == 'custom' and combo:getCurrentOption().data == value then
            row.onClick = function()
                row:getParent():destroy()
                edit()
            end
        end
    end
    combo.onOptionChange = function(_, _, value)
        if value == 'custom' then
            sync(getOption('npcNameColor'))
            edit()
        else
            setOption('npcNameColor', value)
        end
    end
    panel.editColor.onClick = edit
end

return Color
