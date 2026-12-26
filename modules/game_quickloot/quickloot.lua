QuickLoot = {}
QuickLoot.TOGGLE_LOOT_LIST_ACTION = 'Toggle Loot List Item'
QuickLoot.QUICK_LOOT_AT_CURSOR_ACTION = 'Quick Loot at Cursor'
QuickLoot.QUICK_LOOT_CONTAINER_ACTION = 'Quick Loot Container'
QuickLoot.OPEN_MANAGE_CONTAINERS_ACTION = 'Open Manage Loot Containers'

local function pickQuickLootListItem(lookThing, useThing)
    if lookThing and not lookThing:isCreature() and lookThing:isPickupable() then
        return lookThing
    end
    if useThing and not useThing:isCreature() and useThing:isPickupable() then
        return useThing
    end
    return nil
end

function QuickLoot.isToggleLootListHotkey(mouseButton, keyboardModifiers)
    return Keybind.matchesActionMouseInput('Loot', QuickLoot.TOGGLE_LOOT_LIST_ACTION, mouseButton, keyboardModifiers)
end

function QuickLoot.getToggleLootListHotkeyLabel()
    if g_platform.isMobile() then
        return nil
    end

    local keys = Keybind.getKeybindKeys('Loot', QuickLoot.TOGGLE_LOOT_LIST_ACTION)
    if keys.primary and keys.primary ~= '' then
        return '(' .. Keybind.formatKeyComboForDisplay(keys.primary) .. ')'
    end

    return nil
end

function QuickLoot.resolveGameMapThings(mapWidget, mousePos)
    if not mapWidget or not mousePos then
        return nil, nil
    end

    local autoWalkPos = mapWidget:getPosition(mousePos)
    if not autoWalkPos then
        return nil, nil
    end

    local positionOffset = mapWidget:getPositionOffset(mousePos)
    local localPlayer = g_game.getLocalPlayer()
    local localPlayerPos = localPlayer and localPlayer:getPosition()
    if localPlayerPos and autoWalkPos.z ~= localPlayerPos.z then
        local dz = autoWalkPos.z - localPlayerPos.z
        autoWalkPos.x = autoWalkPos.x + dz
        autoWalkPos.y = autoWalkPos.y + dz
        autoWalkPos.z = localPlayerPos.z
    end

    local lookThing
    local useThing
    local tile = mapWidget:getTile(mousePos)
    if tile then
        lookThing = tile:getTopLookThingEx(positionOffset)
        useThing = tile:getTopUseThing()
    end

    local autoWalkTile = g_map.getTile(autoWalkPos)
    if useThing and autoWalkTile and localPlayerPos and useThing:getPosition().z ~= localPlayerPos.z then
        local autoUseThing = autoWalkTile:getTopUseThing()
        if autoUseThing then
            useThing = autoUseThing
        end
    end

    if lookThing and autoWalkTile and localPlayerPos and lookThing:getPosition().z ~= localPlayerPos.z then
        local autoLookThing = autoWalkTile:getTopLookThingEx(positionOffset)
        if autoLookThing and (not tile or not tile:isWalkable() or not autoLookThing:isGround()) then
            lookThing = autoLookThing
        end
    end

    return lookThing, useThing
end

function QuickLoot.resolveMouseTargetThings()
    if not g_game.isOnline() or not modules.game_interface then
        return nil, nil
    end

    local mousePos = g_window.getMousePosition()
    local rootPanel = modules.game_interface.getRootPanel()
    if not rootPanel then
        return nil, nil
    end

    local clickedWidget = rootPanel:recursiveGetChildByPos(mousePos, false)
    if clickedWidget then
        if clickedWidget:getClassName() == 'UIItem' and not clickedWidget:isVirtual() then
            local item = clickedWidget:getItem()
            if item then
                return item, item
            end
        elseif clickedWidget:getClassName() == 'UIGameMap' then
            return QuickLoot.resolveGameMapThings(clickedWidget, mousePos)
        end
    end

    local map = modules.game_interface.getMapPanel()
    if map and map.containsPoint and map:containsPoint(mousePos) then
        return QuickLoot.resolveGameMapThings(map, mousePos)
    end

    return nil, nil
end

local LOOT_LIST_PULSE_HOLD_MS = 150
local LOOT_LIST_PULSE_FADE_MS = 450
local LOOT_LIST_PULSE_TICK_MS = 33
local LOOT_LIST_PULSE_TOTAL_MS = LOOT_LIST_PULSE_HOLD_MS + LOOT_LIST_PULSE_FADE_MS
local LOOT_LIST_PULSE_MARK_CLEAR = '#ffffffff'
local LOOT_LIST_PULSE_ADD_RGB = { 255, 255, 255 }
local LOOT_LIST_PULSE_REMOVE_RGB = { 255, 70, 70 }

local function easeOutCubic(t)
    t = math.max(0, math.min(1, t))
    local f = t - 1
    return f * f * f + 1
end

local function lootListPulseOpacity(elapsed)
    if elapsed >= LOOT_LIST_PULSE_TOTAL_MS then
        return nil
    end
    if elapsed > LOOT_LIST_PULSE_HOLD_MS then
        return 1 - easeOutCubic((elapsed - LOOT_LIST_PULSE_HOLD_MS) / LOOT_LIST_PULSE_FADE_MS)
    end
    local phase = elapsed / LOOT_LIST_PULSE_HOLD_MS
    return 0.88 + 0.12 * math.sin(phase * math.pi)
end

local function lootListPulseColor(isAdd, opacity)
    local r, g, b
    if isAdd then
        r, g, b = LOOT_LIST_PULSE_ADD_RGB[1], LOOT_LIST_PULSE_ADD_RGB[2], LOOT_LIST_PULSE_ADD_RGB[3]
    else
        r, g, b = LOOT_LIST_PULSE_REMOVE_RGB[1], LOOT_LIST_PULSE_REMOVE_RGB[2], LOOT_LIST_PULSE_REMOVE_RGB[3]
    end
    return string.format('#%02x%02x%02x%02x', r, g, b, math.floor(255 * opacity))
end

local function clearLootListPulseEvent(host)
    if host.lootListPulseEvent then
        removeEvent(host.lootListPulseEvent)
        host.lootListPulseEvent = nil
    end
end

local function runLootListPulse(host, applyOpacity, onFinish)
    clearLootListPulseEvent(host)
    local startedAt = g_clock.millis()

    local function tick()
        if host.isDestroyed and host:isDestroyed() then
            onFinish()
            return
        end

        local opacity = lootListPulseOpacity(g_clock.millis() - startedAt)
        if not opacity then
            onFinish()
            return
        end

        applyOpacity(opacity)
        host.lootListPulseEvent = scheduleEvent(tick, LOOT_LIST_PULSE_TICK_MS)
    end

    tick()
end

local function stopLootListPulseUi(widget)
    if not widget then
        return
    end
    clearLootListPulseEvent(widget)
    widget:setBorderWidth(0)
    widget:setBorderColor('alpha')
end

local function pulseLootListUiItem(widget, isAdd)
    if not widget or widget:isDestroyed() then
        return
    end

    stopLootListPulseUi(widget)
    widget:setBorderWidth(2)

    runLootListPulse(widget, function(opacity)
        widget:setBorderColor(lootListPulseColor(isAdd, opacity))
    end, function()
        stopLootListPulseUi(widget)
    end)
end

local function stopLootListPulseWorld(item)
    if not item then
        return
    end
    clearLootListPulseEvent(item)
    if item.setMarked then
        item:setMarked(LOOT_LIST_PULSE_MARK_CLEAR)
    end
end

local function pulseLootListWorldItem(item, isAdd)
    if not item or not item.setMarked then
        return
    end

    stopLootListPulseWorld(item)

    runLootListPulse(item, function(opacity)
        item:setMarked(lootListPulseColor(isAdd, opacity))
    end, function()
        stopLootListPulseWorld(item)
    end)
end

local function findUiItemWidget(root, item)
    if not root or root:isDestroyed() then
        return nil
    end

    if root:getClassName() == 'UIItem' and not root:isVirtual() and root:getItem() == item then
        return root
    end

    for _, child in ipairs(root:getChildren()) do
        local found = findUiItemWidget(child, item)
        if found then
            return found
        end
    end

    return nil
end

-- isAdd: true = white pulse (added), false = red pulse (removed)
function QuickLoot.showLootListPulseVisual(item, isAdd)
    if not item or not item.isItem or not item:isItem() then
        return
    end

    local root = modules.game_interface and modules.game_interface.getRootPanel()
    local widget = root and findUiItemWidget(root, item)
    if widget then
        pulseLootListUiItem(widget, isAdd)
    else
        pulseLootListWorldItem(item, isAdd)
    end
end

function QuickLoot.toggleLootListAt(lookThing, useThing)
    if not g_game.isQuickLootEnabled() or not modules.game_quickloot then
        return
    end

    local item = pickQuickLootListItem(lookThing, useThing)
    if not item then
        return
    end

    local itemId = item:getId()
    if QuickLoot.lootExists(itemId) then
        QuickLoot.removeLootList(itemId)
        QuickLoot.showLootListPulseVisual(item, false)
    else
        QuickLoot.addLootList(itemId)
        QuickLoot.showLootListPulseVisual(item, true)
    end
end

function QuickLoot.toggleLootListUnderMouse()
    local lookThing, useThing = QuickLoot.resolveMouseTargetThings()
    QuickLoot.toggleLootListAt(lookThing, useThing)
end

function QuickLoot.getAreaLootVariant()
    if modules.client_options and modules.client_options.getOption('quickAllCorpses') then
        return 1
    end
    return 0
end

function QuickLoot.canQuickLootGroundThing(thing)
    if not thing or not g_game.isQuickLootEnabled() then
        return false
    end

    local pos = thing.getPosition and thing:getPosition()
    if not pos or pos.x == 0xffff then
        return false
    end

    if thing.getParentContainer and thing:getParentContainer() then
        return false
    end

    if not thing.isContainer or not thing:isContainer() then
        if not thing.isLyingCorpse or not thing:isLyingCorpse() then
            return false
        end
    end

    if thing.isPickupable and thing:isPickupable() and thing.isLyingCorpse and not thing:isLyingCorpse() then
        return false
    end

    return true
end

local function quickLootGroundThing(thing)
    if not QuickLoot.canQuickLootGroundThing(thing) then
        return false
    end

    g_game.sendQuickLoot(QuickLoot.getAreaLootVariant(), thing)
    return true
end

function QuickLoot.quickLootAtCursor()
    if not g_game.isOnline() or not g_game.isQuickLootEnabled() then
        return
    end

    local lookThing, useThing = QuickLoot.resolveMouseTargetThings()
    if useThing and quickLootGroundThing(useThing) then
        return
    end

    if lookThing and lookThing ~= useThing then
        quickLootGroundThing(lookThing)
    end
end

function QuickLoot.quickLootContainerAtCursor()
    if not g_game.isOnline() or not g_game.isQuickLootEnabled() then
        return
    end

    local lookThing, useThing = QuickLoot.resolveMouseTargetThings()
    local target = useThing
    if not target or not target.isContainer or not target:isContainer() then
        target = lookThing
    end

    quickLootGroundThing(target)
end

function QuickLoot.openManageContainers()
    if not g_game.isOnline() then
        return
    end

    if not quickLootController or not quickLootController.ui then
        return
    end

    QuickLoot.ensureManageContainersUi()

    if not QuickLoot.toggle then
        return
    end

    QuickLoot.toggle()
end

local function getLootKeybindWidget()
    if modules.game_interface and modules.game_interface.getRootPanel then
        local panel = modules.game_interface.getRootPanel()
        if panel and not panel:isDestroyed() then
            return panel
        end
    end
    return nil
end

local function quickLootFallbackEnabled(fallback)
    return fallback ~= false
end

function QuickLoot.ensureManageContainersUi()
    if not quickLootController or not quickLootController.ui or not quickLootController.ui.list then
        return false
    end

    if quickLootController.ui.list:getChildCount() > 0 then
        return true
    end

    if not QuickLoot.start then
        return false
    end

    local containers = {}
    if QuickLoot.lootContainers then
        for i, entry in ipairs(QuickLoot.lootContainers) do
            containers[i] = entry
        end
    end

    QuickLoot.start(quickLootFallbackEnabled(QuickLoot.lastQuickLootFallback), containers)
    return true
end

function QuickLoot.bindKeybinds()
    local widget = getLootKeybindWidget()
    local binds = {
        {
            'Quick Loot Nearby Corpses',
            {
                {
                    type = KEY_DOWN,
                    callback = function()
                        g_game.sendQuickLoot(2)
                    end
                }
            }
        },
        {
            QuickLoot.TOGGLE_LOOT_LIST_ACTION,
            {
                {
                    type = KEY_DOWN,
                    callback = function()
                        -- Mouse bindings are handled on release by processMouseAction.
                        -- Toggling here on press and again on release adds then removes the item.
                        if g_mouse.isPressed(MouseLeftButton) or g_mouse.isPressed(MouseRightButton) then
                            return
                        end
                        if not g_game.isOnline() then
                            return
                        end
                        QuickLoot.toggleLootListUnderMouse()
                    end,
                }
            }
        },
        {
            QuickLoot.QUICK_LOOT_AT_CURSOR_ACTION,
            {
                {
                    type = KEY_DOWN,
                    callback = QuickLoot.quickLootAtCursor,
                }
            }
        },
        {
            QuickLoot.QUICK_LOOT_CONTAINER_ACTION,
            {
                {
                    type = KEY_DOWN,
                    callback = QuickLoot.quickLootContainerAtCursor,
                }
            }
        },
        {
            QuickLoot.OPEN_MANAGE_CONTAINERS_ACTION,
            {
                {
                    type = KEY_DOWN,
                    callback = QuickLoot.openManageContainers,
                }
            }
        },
    }

    for _, bind in ipairs(binds) do
        Keybind.unbind('Loot', bind[1])
        Keybind.bind('Loot', bind[1], bind[2], widget)
    end
end

local function showModal(widget)
    if g_modalManager then
        g_modalManager.show(widget)
    end
end

local function hideModal(widget)
    if g_modalManager then
        g_modalManager.hide(widget)
    end
end

local function refreshCyclopediaQuickLootCheck()
    local cyclopedia = modules.game_cyclopedia and modules.game_cyclopedia.Cyclopedia
    if cyclopedia and cyclopedia.refreshQuickLootCheck then
        cyclopedia.refreshQuickLootCheck()
    end
end

local CLEAR_ICON = "/images/ui/button-clear-20x20-up.png"
local CHAINED_CLEAR_ICON = "/modules/game_quickloot/images/button-chain-clear-20x20-up.png"
local GOLD_POUCH_ITEM_ID = 23721
local SET_OBTAIN_CONTAINER_ACTION = 4
local UNASSIGNED_LOOT_CATEGORY = 31

local function getMainLootContainerItemId()
    local player = g_game.getLocalPlayer()
    if not player then
        return 0
    end

    local backpack = player:getInventoryItem(InventorySlotBack)
    if backpack and backpack:isContainer() then
        return backpack:getId()
    end

    return 0
end

local function resolveFallbackDisplayContainerId(categoryId, containerId, fallback)
    if containerId and containerId > 0 then
        return containerId
    end

    if not quickLootFallbackEnabled(fallback) or categoryId ~= UNASSIGNED_LOOT_CATEGORY then
        return 0
    end

    return getMainLootContainerItemId()
end

local function getQuickLootFilterItemName(itemId)
	itemId = tonumber(itemId)
	if not itemId or itemId <= 0 then
		return ""
	end

	if modules.game_market and modules.game_market.getMarketItemName then
		local marketName = modules.game_market.getMarketItemName(itemId)
		if marketName and marketName ~= "" and marketName ~= tostring(itemId) then
			return marketName:lower()
		end
	end

	if modules.game_market and modules.game_market.getCachedCustomMarketItems then
		local serverItems = modules.game_market.getCachedCustomMarketItems()
		if serverItems then
			for i = 1, #serverItems do
				if serverItems[i].id == itemId and serverItems[i].name and serverItems[i].name ~= "" then
					return serverItems[i].name:lower()
				end
			end
		end
	end

	local thingType = g_things.getThingType(itemId, ThingCategoryItem)
	if thingType then
		local marketData = thingType:getMarketData()
		if marketData and marketData.name and marketData.name ~= "" then
			return marketData.name:lower()
		end

		local name = thingType:getName()
		if name and name ~= "" and name ~= "unnamed" then
			return name:lower()
		end
	end

	if g_things.getCyclopediaItemName then
		local cyclopediaName = g_things.getCyclopediaItemName(itemId)
		if cyclopediaName and cyclopediaName ~= "" then
			return cyclopediaName:lower()
		end
	end

	return ("item #" .. tostring(itemId)):lower()
end

local QUICKLOOT_EXPORT_DIR = '/configs/export/quickloot'
local QUICKLOOT_EXPORT_VERSION = 1
local QUICKLOOT_LOOTS_FORMAT = 2

local function ensureQuickLootExportDir()
	if not g_resources.directoryExists(QUICKLOOT_EXPORT_DIR) then
		g_resources.makeDir(QUICKLOOT_EXPORT_DIR)
	end
end

local function sanitizeQuickLootFileName(name)
	name = name and name:gsub('%.json$', '') or ''
	name = name:gsub('[\\/:*?"<>|]', '_'):gsub('^%s+', ''):gsub('%s+$', '')
	if name == '' then
		return nil
	end
	return name .. '.json'
end

local function defaultQuickLootExportFileName()
	local player = g_game.getLocalPlayer()
	local charName = player and player:getName() or 'quickloot'
	charName = charName:lower():gsub('%s+', '_')
	return string.format('%s_quickloot_%s.json', charName, os.date('%Y%m%d_%H%M%S'))
end

local QUICKLOOT_INPUTBOX_WIDTH = 480

local function finalizeQuickLootInputBox(inputBox)
	if not inputBox then
		return
	end

	inputBox:setWidth(QUICKLOOT_INPUTBOX_WIDTH)
	local contentWidth = QUICKLOOT_INPUTBOX_WIDTH - 20

	for _, child in ipairs(inputBox:getChildren()) do
		local className = child:getClassName()
		if className == 'Label' then
			child:setFixedSize(false)
			child:setTextWrap(true)
			child:setWidth(contentWidth)
			child:setHeight(child:getTextSize().height + 2)
		elseif className == 'TextEdit' or className == 'ComboBox' then
			child:setWidth(contentWidth)
		end
	end
end

local function ensureLootListsStructure()
	QuickLoot.data = QuickLoot.data or {}
	QuickLoot.data.loots = QuickLoot.data.loots or {}
	if type(QuickLoot.data.loots[1]) ~= 'table' then
		QuickLoot.data.loots[1] = {}
	end
	if type(QuickLoot.data.loots[2]) ~= 'table' then
		QuickLoot.data.loots[2] = {}
	end
	QuickLoot.data.lootsFormat = QUICKLOOT_LOOTS_FORMAT
end

local function copyQuickLootIdList(source)
	local copy = {}
	if type(source) ~= 'table' then
		return copy
	end
	for _, itemId in ipairs(source) do
		table.insert(copy, itemId)
	end
	return copy
end

local function getLegacyQuickLootList(loots, index)
	if type(loots) ~= 'table' then
		return nil
	end
	local value = loots[index] or loots[tostring(index)]
	if type(value) == 'table' then
		return value
	end
	return nil
end

local function migrateLegacyQuickLootSettings(data)
	if type(data) ~= 'table' then
		return false
	end

	data.loots = data.loots or {}
	if data.lootsFormat == QUICKLOOT_LOOTS_FORMAT then
		return false
	end

	local legacySkipped = getLegacyQuickLootList(data.loots, 0)
	if not legacySkipped then
		data.lootsFormat = QUICKLOOT_LOOTS_FORMAT
		return false
	end

	local legacyAccepted = getLegacyQuickLootList(data.loots, 1)
	data.loots[1] = copyQuickLootIdList(legacySkipped)
	data.loots[2] = copyQuickLootIdList(legacyAccepted)
	data.loots[0] = nil
	data.loots['0'] = nil
	data.lootsFormat = QUICKLOOT_LOOTS_FORMAT
	return true
end

local function isSafeQuickLootExportFileName(fileName)
	if type(fileName) ~= 'string' or fileName == '' then
		return false
	end
	if fileName:find('%.%.', 1, true) or fileName:find('/', 1, true) or fileName:find('\\', 1, true) then
		return false
	end
	return fileName:match('^[^\\/]+%.json$') ~= nil
end

local function resolveQuickLootImportFileName(fileName, allowedFiles)
	if not isSafeQuickLootExportFileName(fileName) then
		return nil
	end

	for _, allowed in ipairs(allowedFiles or {}) do
		if allowed == fileName then
			return fileName
		end
	end

	return nil
end

local function validateQuickLootImportPayload(payload)
	if type(payload) ~= 'table' then
		return false, tr('Invalid JSON file.')
	end

	if payload.type and payload.type ~= 'quickloot' then
		return false, tr('Incompatible loot file type.')
	end

	local version = tonumber(payload.version)
	if version and version > QUICKLOOT_EXPORT_VERSION then
		return false, tr('Unsupported loot file version.')
	end

	if payload.skipped ~= nil and type(payload.skipped) ~= 'table' then
		return false, tr('Invalid skipped list.')
	end

	if payload.accepted ~= nil and type(payload.accepted) ~= 'table' then
		return false, tr('Invalid accepted list.')
	end

	return true
end

local function buildLootListExportEntries(itemIds)
	local entries = {}
	for _, itemId in ipairs(itemIds or {}) do
		itemId = tonumber(itemId)
		if itemId and itemId > 0 then
			table.insert(entries, {
				id = itemId,
				name = getQuickLootFilterItemName(itemId)
			})
		end
	end
	table.sort(entries, function(a, b)
		return a.id < b.id
	end)
	return entries
end

local function parseLootListImportEntries(entries)
	local itemIds = {}
	local seen = {}
	if type(entries) ~= 'table' then
		return itemIds
	end

	for _, entry in ipairs(entries) do
		local itemId = tonumber(type(entry) == 'table' and entry.id or entry)
		if itemId and itemId > 0 and not seen[itemId] then
			seen[itemId] = true
			table.insert(itemIds, itemId)
		end
	end

	return itemIds
end

local function syncLootListsWithServer()
	ensureLootListsStructure()
	g_game.requestQuickLootBlackWhiteList(getFilter(1), #QuickLoot.data.loots[1], QuickLoot.data.loots[1])
	g_game.requestQuickLootBlackWhiteList(getFilter(2), #QuickLoot.data.loots[2], QuickLoot.data.loots[2])
end

local function showQuickLootTransferMessage(title, message)
	if displayInfoBox then
		displayInfoBox(title, message)
	else
		g_logger.info("[%s] %s", title, message)
	end
end

local function listQuickLootExportFiles()
	ensureQuickLootExportDir()
	local files = {}
	for _, file in ipairs(g_resources.listDirectoryFiles(QUICKLOOT_EXPORT_DIR)) do
		if file:match('%.json$') then
			table.insert(files, file)
		end
	end
	table.sort(files)
	return files
end

local function getUnassignedLootContainerIds()
	local lootId, obtainId = 0, 0

	for _, container in ipairs(QuickLoot.lootContainers or {}) do
		if container[1] == UNASSIGNED_LOOT_CATEGORY then
			lootId = container[3] or 0
			obtainId = container[2] or 0
			break
		end
	end

	return lootId, obtainId
end

function QuickLoot.getConfiguredLootFlags(itemId)
	if not itemId or itemId <= 0 then
		return 0, 0
	end

	local lootFlags, obtainFlags = 0, 0

	for _, container in ipairs(QuickLoot.lootContainers or {}) do
		local category = container[1]
		local obtainId = container[2]
		local lootId = container[3]
		local bitFlag = bit.lshift(1, category)

		if lootId == itemId then
			lootFlags = bit.bor(lootFlags, bitFlag)
		end

		if obtainId == itemId then
			obtainFlags = bit.bor(obtainFlags, bitFlag)
		end
	end

	if quickLootFallbackEnabled(QuickLoot.lastQuickLootFallback) then
		local mainContainerId = getMainLootContainerItemId()
		if mainContainerId > 0 and itemId == mainContainerId then
			local unassignedLootId, unassignedObtainId = getUnassignedLootContainerIds()
			local unassignedBit = bit.lshift(1, UNASSIGNED_LOOT_CATEGORY)

			if unassignedLootId == 0 then
				lootFlags = bit.bor(lootFlags, unassignedBit)
			end

			if unassignedObtainId == 0 then
				obtainFlags = bit.bor(obtainFlags, unassignedBit)
			end
		end
	end

	return lootFlags, obtainFlags
end

local function itemOccupiesBottomRightCount(item)
	if not item then
		return false
	end

	if item.isQuiver and item:isQuiver() then
		local count = item:getCountOrSubType() or 0
		if item.getQuiverAmmoCount then
			count = math.max(count, item:getQuiverAmmoCount() or 0)
		end
		return count > 0
	end

	if item.isChargeable and item:isChargeable() then
		return (item:getCountOrSubType() or 0) > 0
	end

	if item.isStackable and item:isStackable() then
		return (item:getCount() or 0) > 1
	end

	return false
end

local function applyQuickLootIconAnchors(icon, atTop)
	icon:breakAnchors()
	if atTop then
		icon:addAnchor(AnchorTop, 'parent', AnchorTop)
		icon:addAnchor(AnchorRight, 'parent', AnchorRight)
		icon:setMarginTop(1)
		icon:setMarginBottom(0)
		icon:setMarginRight(1)
	else
		icon:addAnchor(AnchorBottom, 'parent', AnchorBottom)
		icon:addAnchor(AnchorRight, 'parent', AnchorRight)
		icon:setMarginTop(0)
		icon:setMarginBottom(1)
		icon:setMarginRight(1)
	end
end

function QuickLoot.updateQuickLootIconPosition(itemWidget, item, forceTop)
	if not itemWidget then
		return
	end

	local icon = itemWidget.quickloot or itemWidget:getChildById('quickloot')
	if not icon then
		return
	end

	local atTop = forceTop == true or itemOccupiesBottomRightCount(item)
	applyQuickLootIconAnchors(icon, atTop)
end

local function refreshSlotQuickLootIcon(slotWidget, item)
	if not slotWidget then
		return
	end

	local icon = slotWidget.quickloot or slotWidget:getChildById("quickloot")
	if not icon then
		return
	end

	local show = false
	local tooltip = ""

	if item and item:isContainer() then
		local lootFlags, obtainFlags = QuickLoot.getConfiguredLootFlags(item:getId())
		show = lootFlags ~= 0 or obtainFlags ~= 0

		if show and QuickLoot.getQuickLootIconTooltip then
			tooltip = QuickLoot.getQuickLootIconTooltip(lootFlags, obtainFlags)
		end
	end

	icon:setVisible(show)
	icon:setTooltip(tooltip)

	if show then
		QuickLoot.updateQuickLootIconPosition(slotWidget, item)
	end
end

function QuickLoot.refreshAllQuickLootIcons()
	if modules.game_inventory and modules.game_inventory.refreshInventoryQuickLootIcons then
		modules.game_inventory.refreshInventoryQuickLootIcons()
	end

	if modules.game_containers and modules.game_containers.refreshAllContainerQuickLootIcons then
		modules.game_containers.refreshAllContainerQuickLootIcons()
	end
end

local function upsertLootContainerSlot(categoryId, field, value)
	QuickLoot.lootContainers = QuickLoot.lootContainers or {}

	for _, container in ipairs(QuickLoot.lootContainers) do
		if container[1] == categoryId then
			if field == "obtain" then
				container[2] = value
			elseif field == "loot" then
				container[3] = value
			end

			return
		end
	end

	table.insert(QuickLoot.lootContainers, {
		categoryId,
		field == "obtain" and value or 0,
		field == "loot" and value or 0
	})
end

local function refreshManageLootContainerItemIcon(itemWidget)
	if not itemWidget then
		return
	end

	local icon = itemWidget.quickloot or itemWidget:getChildById('quickloot')
	if not icon then
		return
	end

	local item = itemWidget:getItem()
	local itemId = item and item:getId() or 0
	if itemId <= 0 and itemWidget.getItemId then
		itemId = itemWidget:getItemId() or 0
	end

	local show = false
	if itemId > 0 then
		local thingType = g_things.getThingType(itemId, ThingCategoryItem)
		show = thingType and thingType:isContainer()
	end

	icon:setVisible(show)

	if show then
		QuickLoot.updateQuickLootIconPosition(itemWidget, item)
	end
end

local function updateManageContainerRow(parent, actionsId, item)
	if not parent or not item then
		return
	end

	local itemId = item:getId()
	local categoryId = tonumber(parent:getId())

	if actionsId == 0 then
		parent.item2:setItem(item)
		parent.removeBag2:setEnabled(true)
		parent.removeBag2:setIcon(CLEAR_ICON)
		upsertLootContainerSlot(categoryId, "loot", itemId)
	elseif actionsId == SET_OBTAIN_CONTAINER_ACTION then
		parent.item:setItem(item)
		parent.removeBag:setEnabled(true)
		parent.removeBag:setIcon(CLEAR_ICON)
		upsertLootContainerSlot(categoryId, "obtain", itemId)
	end

	refreshManageLootContainerItemIcon(parent.item)
	refreshManageLootContainerItemIcon(parent.item2)
end

local function applyQuickLootFilterSlotVisuals(slotWidget, itemOrId)
    if not slotWidget then
        return
    end

    local itemUi = slotWidget.item

    if not itemUi or itemUi:getClassName() ~= "UIItem" then
        itemUi = slotWidget:getChildById("item")
    end

    if not itemUi then
        return
    end

    local rarityWidget = slotWidget.rarity or slotWidget:getChildById("rarity")

    if type(itemOrId) == "number" then
        if itemOrId > 0 then
            itemUi:setItemId(itemOrId)
        else
            itemUi:setItemId(0)
        end
    elseif itemOrId then
        itemUi:setVirtual(false)
        itemUi:setItem(itemOrId)
    else
        itemUi:setItemId(0)
    end

    local item = itemUi:getItem()

    if rarityWidget then
        if item and item:getId() > 0 then
            ItemsDatabase.setRarityItem(rarityWidget, item)
            ItemsDatabase.syncRarityWidgetVisibility(rarityWidget)
        else
            ItemsDatabase.setRarityItem(rarityWidget, nil)
            rarityWidget:setVisible(false)
        end

        ItemsDatabase.applyContainerRarityStackOrder(slotWidget)
    end
end

local function getFilter(id)
    local filter = {
        [1] = 0,
        [2] = 1
    }

    return filter[id]
end

local QUICKLOOT_CATEGORY_NAMES = {
    "Armors",
    "Amulets",
    "Boots",
    "Containers",
    "Decoration",
    "Food",
    "Helmets\nand Hats",
    "Legs",
    "Others",
    "Potions",
    "Rings",
    "Runes",
    "Shields",
    "Tools",
    "Valuables",
    "Weapons:\nAmmo",
    "Weapons:\nAxes",
    "Weapons:\nClubs",
    "Weapons:\nDistance",
    "Weapons:\nSwords",
    "Weapons:\nWands",
    nil,
    nil,
    "Creature\nProducts",
    "Quivers",
    nil,
    "Weapons:\nFist",
    nil,
    nil,
    "Gold",
    "Unassigned"
}

local function quickLootBuildIconTooltip(lootFlags, obtainFlags)
    lootFlags = lootFlags or 0
    obtainFlags = obtainFlags or 0

    if lootFlags == 0 and obtainFlags == 0 then
        return ""
    end

    local function collectSortedNames(flags)
        local list = {}

        for i = 0, 31 do
            if bit.band(flags, bit.lshift(1, i)) ~= 0 then
                local raw = QUICKLOOT_CATEGORY_NAMES[i]

                if raw then
                    table.insert(list, (raw:gsub("\n", " ")))
                end
            end
        end

        table.sort(list)

        return list
    end

    local lines = {}

    if lootFlags ~= 0 then
        table.insert(lines, (tr("Loot container for:")))

        for _, name in ipairs(collectSortedNames(lootFlags)) do
            table.insert(lines, name)
        end
    end

    if obtainFlags ~= 0 then
        if #lines > 0 then
            table.insert(lines, "")
        end

        table.insert(lines, (tr("Obtain container for:")))

        for _, name in ipairs(collectSortedNames(obtainFlags)) do
            table.insert(lines, name)
        end
    end

    return table.concat(lines, "\n")
end

quickLootController = Controller:new()
local manageContainersButton

local function removeManageContainersButton()
    if manageContainersButton and not manageContainersButton:isDestroyed() then
        manageContainersButton:destroy()
    end
    manageContainersButton = nil
end

quickLootController:setUI("quickloot")

function quickLootController:onInit()
    QuickLoot.Define()

    QuickLoot.data = {
        filter = 1,
        loots = {
            {},
            {}
        }
    }
    QuickLoot.getQuickLootIconTooltip = quickLootBuildIconTooltip

    quickLootController.ui:hide()
    quickLootController:registerEvents(quickLootController.ui, {
        onVisibilityChange = function(_, visible)
            if manageContainersButton and not manageContainersButton:isDestroyed() then
                manageContainersButton:setOn(visible)
                Keybind.applyControlButtonTooltip(manageContainersButton, 'manageContainersButton')
            end
        end
    })
    quickLootController:registerEvents(g_game, {
        onQuickLootContainers = QuickLoot.start
    })
    Keybind.new("Loot", "Quick Loot Nearby Corpses", "Alt+Q", {
        [CHAT_MODE.ON] = "",
        [CHAT_MODE.OFF] = "Space",
    })
    Keybind.new("Loot", QuickLoot.TOGGLE_LOOT_LIST_ACTION, "Shift+MB2", "")
    Keybind.new("Loot", QuickLoot.QUICK_LOOT_AT_CURSOR_ACTION, "", "")
    Keybind.new("Loot", QuickLoot.QUICK_LOOT_CONTAINER_ACTION, "", "")
    Keybind.new("Loot", QuickLoot.OPEN_MANAGE_CONTAINERS_ACTION, "Shift+L", "")

    QuickLoot.bindKeybinds()

    g_game.openContainerQuickLoot(3, nil, {}, nil, nil, true)
end

function quickLootController:onTerminate()
    removeManageContainersButton()
    Keybind.delete("Loot", QuickLoot.TOGGLE_LOOT_LIST_ACTION)
    Keybind.delete("Loot", "Quick Loot Nearby Corpses")
    Keybind.delete("Loot", QuickLoot.QUICK_LOOT_AT_CURSOR_ACTION)
    Keybind.delete("Loot", QuickLoot.QUICK_LOOT_CONTAINER_ACTION)
    Keybind.delete("Loot", QuickLoot.OPEN_MANAGE_CONTAINERS_ACTION)

    if QuickLoot.mouseGrabberWidget then
        QuickLoot.mouseGrabberWidget:destroy()

        QuickLoot.mouseGrabberWidget = nil
    end

    if QuickLoot.invalidLootContainerWindow then
        hideModal(QuickLoot.invalidLootContainerWindow)
        QuickLoot.invalidLootContainerWindow:destroy()

        QuickLoot.invalidLootContainerWindow = nil
    end

    if quickLootController.ui then
        hideModal(quickLootController.ui)
    end

    QuickLoot = {}
    QuickLoot.getQuickLootIconTooltip = quickLootBuildIconTooltip
end

function quickLootController:onGameStart()
    if not g_game.isQuickLootEnabled() then
        return
    end

    local panel = modules.game_mainpanel
    if panel and panel.addToggleButton then
        manageContainersButton = panel.addToggleButton('manageContainersButton', tr('Manage Containers'),
            '/images/options/button_manage_containers', QuickLoot.openManageContainers, false, 24)
    end

    QuickLoot.getQuickLootIconTooltip = quickLootBuildIconTooltip

    if not QuickLoot.mouseGrabberWidget then
        QuickLoot.mouseGrabberWidget = g_ui.createWidget("UIWidget")
    end

    QuickLoot.mouseGrabberWidget:setVisible(false)
    QuickLoot.mouseGrabberWidget:setFocusable(false)

    QuickLoot.mouseGrabberWidget.onMouseRelease = QuickLoot.onChooseItem
    QuickLoot.lastSelectBag = nil

    quickLootController.ui.information.vipPanel.premium:setOn(not g_game.getLocalPlayer():isPremium())
    QuickLoot.load()
    g_game.requestQuickLootBlackWhiteList(getFilter(QuickLoot.data.filter), #QuickLoot.data.loots[QuickLoot.data.filter], QuickLoot.data.loots[QuickLoot.data.filter])
    QuickLoot.bindKeybinds()
    g_game.openContainerQuickLoot(3, nil, {}, nil, nil, quickLootFallbackEnabled(QuickLoot.lastQuickLootFallback))

    scheduleEvent(function()
        QuickLoot.refreshAllQuickLootIcons()
    end, 100)
end

function quickLootController:onGameEnd()
    removeManageContainersButton()
    if not g_game.isQuickLootEnabled() then
        return
    end

    QuickLoot.save()
    QuickLoot.toggle()

    if QuickLoot.invalidLootContainerWindow then
        hideModal(QuickLoot.invalidLootContainerWindow)
        QuickLoot.invalidLootContainerWindow:destroy()

        QuickLoot.invalidLootContainerWindow = nil
    end

    if quickLootController.ui:isVisible() then
        hideModal(quickLootController.ui)
        quickLootController.ui:hide()
    end
end

function QuickLoot.Define()
    function QuickLoot.filter(widget, isChecked)
        widget:setChecked(true)

        isChecked = true

        local accepted = quickLootController.ui.filters.accepted
        local skipped = quickLootController.ui.filters.skipped
        local add_text = string.format("Add to %s Loot List", widget:getId():gsub("^%l", string.upper))
        local clear_text = string.format("Clear %s Loot List", widget:getId():gsub("^%l", string.upper))

        if widget == skipped and isChecked then
            quickLootController.ui.filters.accepted:setChecked(false)
            quickLootController.ui.filters.add:setText(add_text)
            quickLootController.ui.filters.clear:setText(clear_text)

            QuickLoot.data.filter = 1
        end

        if widget == accepted and isChecked then
            quickLootController.ui.filters.skipped:setChecked(false)
            quickLootController.ui.filters.add:setText(add_text)
            quickLootController.ui.filters.clear:setText(clear_text)

            QuickLoot.data.filter = 2
        end

        g_game.requestQuickLootBlackWhiteList(getFilter(QuickLoot.data.filter), #QuickLoot.data.loots[QuickLoot.data.filter], QuickLoot.data.loots[QuickLoot.data.filter])
        QuickLoot.loadFilterItems()
        refreshCyclopediaQuickLootCheck()
    end

    function QuickLoot.lootExists(itemId, filter)
        filter = filter or QuickLoot.data.filter

        return table.contains(QuickLoot.data.loots[filter], itemId)
    end

    function QuickLoot.addLootList(itemId, filter)
        filter = filter or QuickLoot.data.filter

        if table.contains(QuickLoot.data.loots[filter], itemId) then
            return
        end

        table.insert(QuickLoot.data.loots[filter], itemId)
        g_game.requestQuickLootBlackWhiteList(getFilter(filter), #QuickLoot.data.loots[filter], QuickLoot.data.loots[filter])

        if quickLootController.ui:isVisible() then
            QuickLoot.loadFilterItems()
        end

        refreshCyclopediaQuickLootCheck()
    end

    function QuickLoot.clearFilterItems()
        QuickLoot.data.loots[QuickLoot.data.filter] = {}

        g_game.requestQuickLootBlackWhiteList(getFilter(QuickLoot.data.filter), #QuickLoot.data.loots[QuickLoot.data.filter], QuickLoot.data.loots[QuickLoot.data.filter])
        QuickLoot.loadFilterItems()
        refreshCyclopediaQuickLootCheck()
    end

    function QuickLoot.removeLootList(itemId, filter)
        filter = filter or QuickLoot.data.filter

        if not table.contains(QuickLoot.data.loots[filter], itemId) then
            return
        end

        table.removevalue(QuickLoot.data.loots[filter], itemId)
        g_game.requestQuickLootBlackWhiteList(getFilter(filter), #QuickLoot.data.loots[filter], QuickLoot.data.loots[filter])

        if quickLootController.ui:isVisible() then
            QuickLoot.loadFilterItems()
        end

        refreshCyclopediaQuickLootCheck()
    end

    function QuickLoot.load()
        local file = string.format("/settings/%s_containers.json", g_game.getLocalPlayer():getName():lower():gsub("%s+", "_"))

        if g_resources.fileExists(file) then
            local status, result = pcall(function()
                return json.decode(g_resources.readFileContents(file))
            end)

            if not status then
                return g_logger.error("Error while reading containers settings file. " .. result)
            end

            if result == nil then
                QuickLoot.data = {
                    filter = 1,
                    loots = {
                        {},
                        {}
                    }
                }
            else
                QuickLoot.data = result
            end
        else
            QuickLoot.data = {
                filter = 1,
                loots = {
                    {},
                    {}
                }
            }
        end

        local migrated = migrateLegacyQuickLootSettings(QuickLoot.data)
        ensureLootListsStructure()
        if migrated then
            QuickLoot.save()
        end
    end

    function QuickLoot.save()
        local file = string.format("/settings/%s_containers.json", g_game.getLocalPlayer():getName():lower():gsub("%s+", "_"))
        local status, result = pcall(function()
            return json.encode(QuickLoot.data, 2)
        end)

        if not status then
            return g_logger.warning("Error while saving QuickLoot settings. Data won't be saved. Details: " .. result)
        end

        if result:len() > 104857600 then
            return g_logger.error("Something went wrong, file is above 100MB, won't be saved")
        end

        local writeStatus, writeError = pcall(function()
            return g_resources.writeFileContents(file, result)
        end)

        if not writeStatus then
            g_logger.debug("Could not save QuickLoot settings during logout: " .. tostring(writeError))
        end
    end

    function QuickLoot.start(quickLootFallbackToMainContainer, lootContainers)
        local player = g_game.getLocalPlayer()
        local vipPanel = quickLootController.ui.information.vipPanel
        local loots = lootContainers
        local fallback = quickLootFallbackToMainContainer

        QuickLoot.lastQuickLootFallback = fallback
        QuickLoot.lootContainers = {}

        if lootContainers then
            for i, container in ipairs(lootContainers) do
                QuickLoot.lootContainers[i] = {
                    container[1],
                    container[2],
                    container[3]
                }
            end
        end

        QuickLoot.loadFilterItems()

        local filter = {
            [1] = "skipped",
            [2] = "accepted"
        }

        QuickLoot.filter(quickLootController.ui.filters[filter[QuickLoot.data.filter]], true)
        quickLootController.ui.list:getLayout():disableUpdates()
        quickLootController.ui.list:destroyChildren()
        quickLootController.ui.fallbackPanel.checkbox:setChecked(fallback)

        local slotBags = {
            { name = "Unassigned", type = 31, color = "#484848" },
            { name = "Gold", type = 30, color = "#414141" },
            { name = "Armors", type = 1, color = "#484848" },
            { name = "Amulets", type = 2, color = "#414141" },
            { name = "Boots", type = 3, color = "#484848" },
            { name = "Containers", type = 4, color = "#414141" },
            { name = "Creature\nProducts", type = 24, color = "#484848" },
            { name = "Decoration", type = 5, color = "#414141" },
            { name = "Food", type = 6, color = "#484848" },
            { name = "Helmets\nand Hats", type = 7, color = "#414141" },
            { name = "Legs", type = 8, color = "#484848" },
            { name = "Others", type = 9, color = "#414141" },
            { name = "Potions", type = 10, color = "#414141" },
            { name = "Rings", type = 11, color = "#484848" },
            { name = "Runes", type = 12, color = "#414141" },
            { name = "Shields", type = 13, color = "#484848" },
            { name = "Tools", type = 14, color = "#414141" },
            { name = "Valuables", type = 15, color = "#484848" },
            { name = "Weapons:\nAmmo", type = 16, color = "#414141" },
            { name = "Weapons:\nAxes", type = 17, color = "#484848" },
            { name = "Weapons:\nClubs", type = 18, color = "#414141" },
            { name = "Weapons:\nDistance", type = 19, color = "#484848" },
            { name = "Weapons:\nFist", type = 27, color = "#414141" },
            { name = "Weapons:\nSwords", type = 20, color = "#484848" },
            { name = "Weapons:\nWands", type = 21, color = "#414141" },
            { name = "Quivers", type = 25, color = "#484848" }
        }

        for _, slot in ipairs(slotBags) do
            local hasItem = false
            local hasItem2 = false
            local widget = g_ui.createWidget("QuicklootBagLabel", quickLootController.ui.list)
            local id = slot.type and slot.type or 0

            widget:setId(id)
            widget:setBackgroundColor(slot.color)
            widget.label:setText(slot.name)

            local lootContainerId = 0
            local obtainerContainerId = 0

            for _, container in pairs(lootContainers or {}) do
                if container[1] == id then
                    lootContainerId = container[3] or 0
                    obtainerContainerId = container[2] or 0
                    break
                end
            end

            local displayLootId = resolveFallbackDisplayContainerId(id, lootContainerId, fallback)
            local displayObtainId = resolveFallbackDisplayContainerId(id, obtainerContainerId, fallback)

            widget.item2:setItemId(displayLootId)
            widget.item:setItemId(displayObtainId)

            if lootContainerId and lootContainerId > 0 then
                hasItem2 = true
            end

            if obtainerContainerId and obtainerContainerId > 0 then
                hasItem = true
            end

			if not hasItem then
                widget.removeBag:setEnabled(false)
                widget.removeBag:setIcon(CHAINED_CLEAR_ICON)
            else
                widget.removeBag:setEnabled(true)
                widget.removeBag:setIcon(CLEAR_ICON)
            end

            if not hasItem2 then
                widget.removeBag2:setEnabled(false)
                widget.removeBag2:setIcon(CHAINED_CLEAR_ICON)
            else
                widget.removeBag2:setEnabled(true)
                widget.removeBag2:setIcon(CLEAR_ICON)
            end

            refreshManageLootContainerItemIcon(widget.item)
            refreshManageLootContainerItemIcon(widget.item2)
        end

		quickLootController.ui.list:getLayout():enableUpdates()
		quickLootController.ui.list:getLayout():update()

		QuickLoot.refreshAllQuickLootIcons()
	end

    function QuickLoot.loadFilterItems()
        quickLootController.ui.ignoreList:destroyChildren()

        local color = "#484848"

        for _, itemId in ipairs(QuickLoot.data.loots[QuickLoot.data.filter]) do
            local widget = g_ui.createWidget("QuicLootIgnoreItem", quickLootController.ui.ignoreList)

            widget:setId(itemId)
            widget:setBackgroundColor(color)
            widget.label:setText(getQuickLootFilterItemName(itemId))
            applyQuickLootFilterSlotVisuals(widget.itemSlot, itemId)

            color = color == "#484848" and "#414141" or "#484848"
        end
    end

    function QuickLoot.onMarketItemsUpdated()
        if not quickLootController.ui or not quickLootController.ui:isVisible() then
            return
        end

        local searchText = quickLootController.ui.search:getText()
        if searchText and searchText:trim() ~= "" then
            QuickLoot.search(searchText)
        else
            QuickLoot.loadFilterItems()
        end
    end

    function QuickLoot.search(text)
        text = text:lower():trim()

        quickLootController.ui.ignoreList:destroyChildren()

        if text == "" then
            QuickLoot.loadFilterItems()

            return
        end

        local color = "#484848"

        for _, itemId in ipairs(QuickLoot.data.loots[QuickLoot.data.filter]) do
            local itemName = getQuickLootFilterItemName(itemId)

            if itemName:find(text, 1, true) then
                local widget = g_ui.createWidget("QuicLootIgnoreItem", quickLootController.ui.ignoreList)

                widget:setId(itemId)
                widget:setBackgroundColor(color)
                widget.label:setText(itemName)
                applyQuickLootFilterSlotVisuals(widget.itemSlot, itemId)

                color = color == "#484848" and "#414141" or "#484848"
            end
        end
    end

    function QuickLoot.clearSearch()
        local search = quickLootController.ui.search

        search:clearText()
    end

    function QuickLoot.fallback(widget, isChecked)
        g_game.openContainerQuickLoot(3, nil, {}, nil, nil, isChecked)
    end

    function QuickLoot.onContainerSlotClick(slotWidget)
        if not slotWidget or slotWidget:isDestroyed() then
            return
        end

        local itemId = slotWidget:getItemId() or 0
        if itemId <= 0 then
            QuickLoot.chooseItem(slotWidget)
            return
        end

        QuickLoot.openContainer(slotWidget)
    end

    function QuickLoot:chooseItem()
        if g_ui.isMouseGrabbed() then
            return
        end

        QuickLoot.mouseGrabberWidget:grabMouse()
        if modules.client_options and modules.client_options.getOption('nativeCursor') then
            g_window.setSystemCursor('cross')
        else
            g_mouse.pushCursor("target")
        end

        QuickLoot.lastSelectBag = self:getParent()
        QuickLoot.actionsId = self.Select

        hideModal(quickLootController.ui)
        quickLootController.ui:hide()
    end

    function QuickLoot:onChooseItem(mousePosition, mouseButton)
        local item
        local userClickedSomething = false
        local validSelection = false
        local invalidSelectionMessage

        if mouseButton == MouseLeftButton then
            local clickedWidget = modules.game_interface.getRootPanel():recursiveGetChildByPos(mousePosition, false)

            if clickedWidget then
                if clickedWidget:getClassName() == "UIGameMap" then
                    local tile = clickedWidget:getTile(mousePosition)

                    if tile then
                        local thing = tile:getTopMoveThing()

                        if thing then
                            userClickedSomething = true
                        end
                    end
                elseif clickedWidget:getClassName() == "UIItem" and not clickedWidget:isVirtual() then
                    local clickedItem = clickedWidget:getItem()

                    if clickedItem then
                        userClickedSomething = true

                        local pos = clickedItem:getPosition()
                        local inInventory = pos and pos.x == 65535
                        local isGoldPouchForObtain = clickedItem:getId() == GOLD_POUCH_ITEM_ID and QuickLoot.actionsId == SET_OBTAIN_CONTAINER_ACTION

                        if isGoldPouchForObtain then
                            invalidSelectionMessage = tr("You can only set the Gold Pouch as a loot container.")
                        elseif clickedItem:isContainer() and inInventory then
                            item = clickedItem
                            validSelection = true

                            updateManageContainerRow(QuickLoot.lastSelectBag, QuickLoot.actionsId, item)
                            g_game.openContainerQuickLoot(QuickLoot.actionsId, QuickLoot.lastSelectBag:getId(), item:getPosition(), item:getId(), item:getStackPos())
                            QuickLoot.refreshAllQuickLootIcons()
                        end
                    end
                end
            end
        end

        if modules.client_options and modules.client_options.getOption('nativeCursor') then
            g_window.restoreMouseCursor()
        else
            g_mouse.popCursor("target")
        end
        self:ungrabMouse()

        if userClickedSomething and not validSelection then
            QuickLoot.showInvalidLootContainerError(invalidSelectionMessage)
        elseif quickLootController.ui then
            quickLootController.ui:show()
            showModal(quickLootController.ui)
        end

        return true
    end

    function QuickLoot.showInvalidLootContainerError(message)
        if QuickLoot.invalidLootContainerWindow then
            return
        end

        if quickLootController.ui then
            hideModal(quickLootController.ui)
            quickLootController.ui:hide()
        end

        local window = g_ui.createWidget("InvalidLootContainerWindow", rootWidget)

        if message then
            window.errorMessage:setText(message)
        end

        QuickLoot.invalidLootContainerWindow = window

        showModal(window)
    end

    function QuickLoot.hideInvalidLootContainerError()
        local window = QuickLoot.invalidLootContainerWindow

        QuickLoot.invalidLootContainerWindow = nil

        if window then
            hideModal(window)
            window:destroy()
        end

        if quickLootController.ui then
            quickLootController.ui:show()
            showModal(quickLootController.ui)
        end
    end

    function QuickLoot:openContainer()
        for _, container in pairs(g_game.getContainers()) do
            if container:getContainerItem():getId() == self:getItemId() then
                return false
            end
        end

        g_game.openContainerQuickLoot(self.click, self:getParent():getId(), {}, nil, nil, nil)

        return true
    end

	function QuickLoot:clearItem()
		local parent = self:getParent()

		local categoryId = tonumber(parent:getId())

		if self.borrar == 1 then
			parent.item2:setItemId(0)
			parent.removeBag2:setEnabled(false)
			parent.removeBag2:setIcon(CHAINED_CLEAR_ICON)
			upsertLootContainerSlot(categoryId, "loot", 0)
		else
			parent.item:setItemId(0)
			parent.removeBag:setEnabled(false)
			parent.removeBag:setIcon(CHAINED_CLEAR_ICON)
			upsertLootContainerSlot(categoryId, "obtain", 0)
		end

		g_game.openContainerQuickLoot(self.borrar, parent:getId(), {}, nil, nil, nil)
		refreshManageLootContainerItemIcon(parent.item)
		refreshManageLootContainerItemIcon(parent.item2)
		QuickLoot.refreshAllQuickLootIcons()
	end

    function QuickLoot:clearFilterItem()
        local parent = self:getParent()
        local itemUi = parent.itemSlot and parent.itemSlot.item

        if itemUi then
            QuickLoot.removeLootList(itemUi:getItemId())
        end

        QuickLoot.loadFilterItems()
    end

    function QuickLoot.toggle()
        if not quickLootController.ui then
            return
        end

        if quickLootController.ui:isVisible() then
            return QuickLoot.hide()
        end

        QuickLoot.show()
        QuickLoot.loadFilterItems()

        if QuickLoot.data.filter == 2 and not quickLootController.ui.filters.accepted:isChecked() then
            quickLootController.ui.filters.accepted:onClick()
        end
    end

    local function rebuildManageContainersUi()
        if not g_game.isOnline() or not QuickLoot.lootContainers then
            return
        end

        local containers = {}
        for i, entry in ipairs(QuickLoot.lootContainers) do
            containers[i] = { entry[1], entry[2], entry[3] }
        end

        QuickLoot.start(quickLootFallbackEnabled(QuickLoot.lastQuickLootFallback), containers)
    end

    function QuickLoot.show()
        if not quickLootController.ui then
            return
        end

        rebuildManageContainersUi()
        quickLootController.ui:show()
        showModal(quickLootController.ui)
    end

    function QuickLoot.hide()
        if not quickLootController.ui then
            return
        end

        hideModal(quickLootController.ui)
        quickLootController.ui:hide()
    end

    function QuickLoot.applyImportedLootLists(skipped, accepted)
        ensureLootListsStructure()
        QuickLoot.data.loots[1] = skipped or {}
        QuickLoot.data.loots[2] = accepted or {}
        syncLootListsWithServer()
        QuickLoot.save()
        QuickLoot.loadFilterItems()
        refreshCyclopediaQuickLootCheck()
    end

    function QuickLoot.exportLootLists()
        if not g_game.isOnline() then
            return
        end

        ensureLootListsStructure()
        ensureQuickLootExportDir()

        local suggested = defaultQuickLootExportFileName():gsub('%.json$', '')
        local inputBox = displayInputBox(tr('Export Loot'), tr('File name (saved in configs/export/quickloot):'), function(name)
            local fileName = sanitizeQuickLootFileName(name) or defaultQuickLootExportFileName()
            local player = g_game.getLocalPlayer()
            local payload = {
                version = QUICKLOOT_EXPORT_VERSION,
                type = 'quickloot',
                character = player and player:getName() or '',
                exportedAt = os.date('!%Y-%m-%dT%H:%M:%SZ'),
                skipped = buildLootListExportEntries(QuickLoot.data.loots[1]),
                accepted = buildLootListExportEntries(QuickLoot.data.loots[2])
            }

            local ok, encoded = pcall(function()
                return json.encode(payload, 2)
            end)
            if not ok or not encoded then
                showQuickLootTransferMessage(tr('Export Loot'), tr('Could not encode loot list.'))
                return
            end

            local path = QUICKLOOT_EXPORT_DIR .. '/' .. fileName
            local writeOk, writeErr = pcall(function()
                return g_resources.writeFileContents(path, encoded)
            end)
            if writeOk and writeErr then
                showQuickLootTransferMessage(
                    tr('Export Loot'),
                    tr('Exported %d skipped and %d accepted items to:\n%s', #payload.skipped, #payload.accepted, path)
                )
            else
                showQuickLootTransferMessage(tr('Export Loot'), tr('Could not save file:\n%s', tostring(writeErr)))
            end
        end, nil, suggested)
        finalizeQuickLootInputBox(inputBox)
    end

    local function applyImportedLootFile(fileName, allowedFiles)
        local resolvedName = resolveQuickLootImportFileName(fileName, allowedFiles)
        if not resolvedName then
            showQuickLootTransferMessage(tr('Import Loot'), tr('Invalid or unauthorized file name.'))
            return
        end

        local path = QUICKLOOT_EXPORT_DIR .. '/' .. resolvedName
        if not g_resources.fileExists(path) then
            showQuickLootTransferMessage(tr('Import Loot'), tr('File not found.'))
            return
        end

        local status, contents = pcall(function()
            return g_resources.readFileContents(path)
        end)
        if not status or not contents then
            showQuickLootTransferMessage(tr('Import Loot'), tr('Could not read file.'))
            return
        end

        local decodeOk, payload = pcall(function()
            return json.decode(contents)
        end)
        if not decodeOk then
            showQuickLootTransferMessage(tr('Import Loot'), tr('Invalid JSON file.'))
            return
        end

        local validPayload, payloadError = validateQuickLootImportPayload(payload)
        if not validPayload then
            showQuickLootTransferMessage(tr('Import Loot'), payloadError)
            return
        end

        local skipped = parseLootListImportEntries(payload.skipped)
        local accepted = parseLootListImportEntries(payload.accepted)

        QuickLoot.applyImportedLootLists(skipped, accepted)
        showQuickLootTransferMessage(
            tr('Import Loot'),
            tr('Imported %d skipped and %d accepted items.', #skipped, #accepted)
        )
    end

    function QuickLoot.importLootLists()
        if not g_game.isOnline() then
            return
        end

        local files = listQuickLootExportFiles()
        if #files == 0 then
            showQuickLootTransferMessage(tr('Import Loot'), tr('No JSON files found in configs/export/quickloot.'))
            return
        end

        local inputBox = UIInputBox.create(tr('Import Loot'), function(option)
            local fileName = option
            if type(option) == 'table' then
                fileName = option.text or option
            end

            local resolvedName = resolveQuickLootImportFileName(fileName, files)
            if not resolvedName then
                showQuickLootTransferMessage(tr('Import Loot'), tr('Invalid or unauthorized file name.'))
                return
            end

            local skippedCount = 0
            local acceptedCount = 0
            local path = QUICKLOOT_EXPORT_DIR .. '/' .. resolvedName
            if g_resources.fileExists(path) then
                local decodeOk, payload = pcall(function()
                    return json.decode(g_resources.readFileContents(path))
                end)
                if decodeOk then
                    local validPayload = validateQuickLootImportPayload(payload)
                    if validPayload then
                        skippedCount = #parseLootListImportEntries(payload.skipped)
                        acceptedCount = #parseLootListImportEntries(payload.accepted)
                    end
                end
            end

            local function confirmImport()
                applyImportedLootFile(resolvedName, files)
            end

            if displayGeneralBox then
                local box
                local accept = function()
                    if box then
                        box:destroy()
                    end
                    confirmImport()
                end
                local cancel = function()
                    if box then
                        box:destroy()
                    end
                end
                box = displayGeneralBox(
                    tr('Confirm Import'),
                    tr('Import %d skipped and %d accepted items?\n\nThis will replace your current loot lists.', skippedCount, acceptedCount),
                    {
                        { text = tr('Cancel'), callback = cancel },
                        { text = tr('Import'), callback = accept },
                        anchor = AnchorHorizontalCenter,
                    },
                    accept,
                    cancel
                )
            else
                confirmImport()
            end
        end)
        inputBox:addLabel(tr('Choose a JSON file from configs/export/quickloot:'))
        inputBox:addComboBox(nil, unpack(files))
        inputBox:display()
        finalizeQuickLootInputBox(inputBox)
    end

    function QuickLoot.openExportFolder()
        ensureQuickLootExportDir()
        local writeDir = g_resources.getWriteDir() or ''
        if writeDir == '' then
            showQuickLootTransferMessage(tr('Open Folder'), tr('Could not resolve the client data folder.'))
            return
        end
        local directory = (writeDir .. QUICKLOOT_EXPORT_DIR):gsub('[/\\]+', '\\')
        g_platform.openDir(directory)
    end
end
