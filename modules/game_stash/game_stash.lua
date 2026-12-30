local window
local withdrawWindow, itemsContainer, supplyItems
local detailsEvent, refreshEvent
local changedPrices = {}
local activeIds = {}
local protocolRegistered = false
local currentItemData = {}
local currentSizeLeft = 0
local itemInfoCache = {}
local getItemInfo -- Forward declaration for protocol callback
local searchInput
local DOUBLE_CLICK_MS = 200 -- UIWidget::onMousePress uses the same interval.
local clickedEntry, clickedRow, firstPressAt, ctrlPress
local function cancelClick()
    if clickedRow and not clickedRow:isDestroyed() then clickedRow.clickFeedback:hide() end
    clickedEntry, clickedRow, firstPressAt = nil, nil, nil
    ctrlPress = false
end
local OPCODE_SUPPLY_STASH_REQUEST = 0x28
local OPCODE_SUPPLY_STASH_SEND = 0x29
local ITEM_DETAILS_INTERVAL = 350 -- Server cooldown for 0xC7 is 300 ms.
local nextDetailsAt = 0
local SUPPLY_STASH_DETAILS_MARKER = 0x5354
local LEGACY_STASH_DETAILS_MARKER = 0x5353
local SUPPLY_STASH_ITEM_ID = 28750
local ACTION_OPEN = 1
local ACTION_STOW_ALL = 2
local ACTION_WITHDRAW = 3
local ACTION_STOW_ITEM = 4
local ACTION_STOW_CONTAINER = 5
local STOW_ACTION = 'Stow in Stash'
local lastStowRequest = g_clock.millis() % 0x80000000

local CATEGORY_ARMORS = MarketCategory and MarketCategory.Armors or 1
local CATEGORY_AMULETS = MarketCategory and MarketCategory.Amulets or 2
local CATEGORY_BOOTS = MarketCategory and MarketCategory.Boots or 3
local CATEGORY_FOOD = MarketCategory and MarketCategory.Food or 6
local CATEGORY_HELMETS = MarketCategory and MarketCategory.HelmetsHats or 7
local CATEGORY_LEGS = MarketCategory and MarketCategory.Legs or 8
local CATEGORY_POTIONS = MarketCategory and MarketCategory.Potions or 10
local CATEGORY_RUNES = MarketCategory and MarketCategory.Runes or 12
local CATEGORY_SHIELDS = MarketCategory and MarketCategory.Shields or 13
local CATEGORY_AMMUNITION = MarketCategory and MarketCategory.Ammunition or 16
local CATEGORY_AXES = MarketCategory and MarketCategory.Axes or 17
local CATEGORY_CLUBS = MarketCategory and MarketCategory.Clubs or 18
local CATEGORY_DISTANCE = MarketCategory and MarketCategory.DistanceWeapons or 19
local CATEGORY_SWORDS = MarketCategory and MarketCategory.Swords or 20
local CATEGORY_WANDS = MarketCategory and MarketCategory.WandsRods or 21
local CATEGORY_FISTS = 107

local function sendSupplyRequest(action, itemId, count, tier)
	local protocolGame = g_game.getProtocolGame()
	if not protocolGame then
		return
	end

	local msg = OutputMessage.create()
	msg:addU8(OPCODE_SUPPLY_STASH_REQUEST)
	msg:addU8(action)
	if action == ACTION_WITHDRAW then
		if not itemId or not count then
			return
		end

		if not ItemsDatabase.writeItemId(msg, itemId) then return end
		msg:addU32(count)
		msg:addU8(tier or 0)
	end
	protocolGame:send(msg)
end

local function getDraggedItem(widget)
	local item = widget and widget.currentDragThing
	if item and item:isItem() then
		return item
	end

	return nil
end

local isMouseOverSupplyStash

local function showStashDropBlockedMessage()
	if modules.game_textmessage and modules.game_textmessage.displayFailureMessage then
		modules.game_textmessage.displayFailureMessage("Drag an item, a whole stack or a backpack from your inventory or depot box.")
	end
	return true
end

local function sendStowRequest(item, source, slot)
	local protocol = g_game.getProtocolGame()
	if not protocol then return true end
	local msg = OutputMessage.create()
	msg:addU8(OPCODE_SUPPLY_STASH_REQUEST)
	msg:addU8(item:isContainer() and ACTION_STOW_CONTAINER or ACTION_STOW_ITEM)
	msg:addU8(source)
	msg:addU8(slot)
	if not ItemsDatabase.writeItemId(msg, item:getId()) then
		return showStashDropBlockedMessage()
	end
	msg:addU8(item:getTier() or 0)
	-- Stash drops always transfer the whole source stack, never a split count.
	msg:addU16(item:getCount())
	msg:addU8(window:isVisible() and 1 or 0)
	lastStowRequest = lastStowRequest + 1
	msg:addU32(lastStowRequest)
	protocol:send(msg)
	return true
end

-- Always consume the drop to prevent a normal move into the physical locker.
function stowDraggedItem(item)
    local pos = item:getPosition()
    if not pos or pos.x ~= 0xffff
        or (item:isContainer() and (not item:isPickupable() or item:isNotMoveable())) then
        return showStashDropBlockedMessage()
    end
    if pos.y >= 1 and pos.y <= 10 and not item:isContainer() and not item:isStackable() then
        modules.game_textmessage.displayFailureMessage(tr('Move equipped gear into a backpack before stowing it.'))
        return true
    end
    return sendStowRequest(item, pos.y, pos.z)
end

local function stashAvailable()
    if not window or not g_game.isOnline() or StashSelection.busy() or withdrawWindow:isVisible() then
        return false
    end
    if window:isVisible() then return true end
    -- Inspect the displayed slots, including when the locker has been sorted.
    for _, container in pairs(g_game.getContainers()) do
        local panel = container.itemsPanel
        if panel and not panel:isDestroyed() and panel:isVisible() and not container:isClosed()
            and container:getName():lower() == 'locker' then
            for _, slot in ipairs(panel:getChildren()) do
                if slot.getItemId and slot:getItemId() == SUPPLY_STASH_ITEM_ID and slot:isVisible()
                    and panel:containsPoint(slot:getCenter()) then
                    return true
                end
            end
        end
    end
    return false
end

function openContainerStowMenu(container, mousePos)
    local item = container:getContainerItem()
    if not item or not item:isContainer() or not item:isPickupable() or item:isNotMoveable()
        or container:getName():lower() == 'browse field'
        or container:isClosed() or not stashAvailable() then return false end

    local menu = g_ui.createWidget('PopupMenu')
    menu:addOption(tr('Stow All'), function()
        if not container:isClosed() and container.window and stashAvailable() then
            -- Source zero identifies the open container itself, not a slot inside it.
            sendStowRequest(item, 0, container:getId())
        end
    end)
    menu:display(mousePos)
    return true
end

local function canStow(item)
    if not item or not item:isItem() or not item:isPickupable()
        or item:isNotMoveable() then return false end
    local pos = item:getPosition()
    return pos and pos.x == 0xffff and ((pos.y >= 1 and pos.y <= 10 and (item:isContainer() or item:isStackable()))
        or (pos.y >= 64 and pos.y < 80 and item:getParentContainer() ~= nil)) and stashAvailable()
end

local function inventoryItemAt(pos)
    local root = g_ui.getRootWidget()
    local widget = root and root:recursiveGetChildByPos(pos, false)
    while widget and widget ~= root do
        -- Inventory slot decorations can be above the actual item.
        local slot = widget:getClassName() == 'UIItem' and widget or widget:getChildById('item')
        if slot and slot:getClassName() == 'UIItem' and slot:containsPoint(pos) then
            if slot:isVirtual() or not slot:isVisible() then return nil end
            local item = slot:getItem()
            if canStow(item) then return item end
            return nil
        end
        widget = widget:getParent()
    end
end

function addStowOption(menu, item)
    if not canStow(item) then return end
    menu:addSeparator()
    local label = item:isContainer() and tr('Stow All') or tr(STOW_ACTION)
    menu:addOption(label, function()
        if canStow(item) then stowDraggedItem(item) end
    end, Keybind.formatActionShortcut('Loot', STOW_ACTION))
end

local function stowUnderCursor()
    if not g_game.isOnline() or g_ui.isMouseGrabbed() or g_ui.getDraggingWidget() then return false end
    if not stashAvailable() then
        modules.game_textmessage.displayFailureMessage(tr('Open the locker to access the supply stash.'))
        return true
    end
    local item = inventoryItemAt(g_window.getMousePosition())
    if item then
        cancelClick()
        stowDraggedItem(item)
    else
        modules.game_textmessage.displayFailureMessage(tr('Point at an item in your inventory or depot box.'))
    end
    return true
end

local function markSupplyStashDropBlocked(widget)
	if widget then
		widget.supplyStashDropBlocked = true
	end
end

local function isSupplyStashWidget(widget)
	while widget do
		if widget == window or widget == itemsContainer or widget == supplyItems or widget.supplyStashDropBlocked then
			return true
		end

		if not widget.getParent then
			break
		end
		widget = widget:getParent()
	end
	return false
end

local function isSupplyStashItemWidget(widget)
	local item = widget and widget.getItem and widget:getItem()
	return item and item:isItem() and item:getId() == SUPPLY_STASH_ITEM_ID
end

function shouldBlockItemDrop(targetWidget, draggedWidget, mousePos)
	if not window or not window:isVisible() then
		return isSupplyStashItemWidget(targetWidget) and getDraggedItem(draggedWidget) ~= nil and showStashDropBlockedMessage()
	end

	local item = getDraggedItem(draggedWidget)
	if not item then
		return false
	end

	if targetWidget and targetWidget.setBorderWidth then
		targetWidget:setBorderWidth(0)
	end

	if isSupplyStashItemWidget(targetWidget) or isSupplyStashWidget(targetWidget) or isMouseOverSupplyStash(mousePos) then
		return showStashDropBlockedMessage()
	end
	return false
end

local function onSupplyDrop(self, widget, mousePos)
	local item = getDraggedItem(widget)
	if item and itemsContainer:containsPoint(mousePos) then
		return stowDraggedItem(item)
	end
	return shouldBlockItemDrop(self, widget, mousePos)
end

function blockItemDrop(self, widget, mousePos)
	return shouldBlockItemDrop(self, widget, mousePos)
end

isMouseOverSupplyStash = function(mousePos)
	if not window or not window:isVisible() or not mousePos then
		return false
	end

	if supplyItems and supplyItems:containsPoint(mousePos) then
		return true
	end
	if itemsContainer and itemsContainer:containsPoint(mousePos) then
		return true
	end
	return window:containsPoint(mousePos)
end

function handleItemDragLeave(draggedWidget, droppedWidget, mousePos)
	if droppedWidget then
		return false
	end
	if not isMouseOverSupplyStash(mousePos) then
		return false
	end

	local item = getDraggedItem(draggedWidget)
	if not item then
		return false
	end

	return showStashDropBlockedMessage()
end

local function requestOpen()
	sendSupplyRequest(ACTION_OPEN)
end

local function registerProtocol()
	if protocolRegistered then
		return
	end
	ProtocolGame.unregisterOpcode(OPCODE_SUPPLY_STASH_SEND)
	ProtocolGame.registerOpcode(OPCODE_SUPPLY_STASH_SEND,
        function(protocol, msg)
			local ok, err = pcall(function()
				local itemData = {}
				local count = msg:getU16()
				for i = 1, count do
					local id = ItemsDatabase.readItemId(msg)
					if not id or msg:getUnreadSize() < 7 then return end
					table.insert(itemData, {
						itemId = id,
						amount = msg:getU32(),
						tier = msg:getU8()
					})
				end

				if msg:getUnreadSize() < 2 then return end
				local sizeLeft = msg:getU16()
				local refreshOnly = sizeLeft >= 0x8000
				if refreshOnly then sizeLeft = sizeLeft - 0x8000 end

				-- Optional metadata must not prevent rendering the complete stash rows.
				if msg:getUnreadSize() >= 2 then
					local marker = msg:peekU16()
					local hasPrice = marker == SUPPLY_STASH_DETAILS_MARKER
					local detailCount = 0
					if hasPrice or marker == LEGACY_STASH_DETAILS_MARKER or marker == 0x0053 or marker == 0x5300 then
						msg:getU16()
						if msg:getUnreadSize() >= 2 then detailCount = msg:getU16() end
					elseif marker == count and count > 0 then
						detailCount = msg:getU16()
					end
					local tailSize = hasPrice and 7 or 3
					for i = 1, math.min(detailCount, count) do
						local id = ItemsDatabase.readItemId(msg)
						if not id or msg:getUnreadSize() < 2
								or msg:getUnreadSize() < 2 + msg:peekU16() + tailSize then break end
						local name = msg:getString()
						local cat = msg:getU16()
						local stack = msg:getU8()
						-- 0x5354 carries ItemType:getDefaultPrice(). The market average arrives in 0xC7.
						local defaultPrice = hasPrice and msg:getU32() or 0
						if defaultPrice > 0 and ItemsDatabase.getItemValue(id) == 0 then
							ItemsDatabase.registerServerItemValue(id, defaultPrice)
						end
						-- The custom stash uses 25 for fists and can classify priced potions as valuables.
						if cat == 25 then
							cat = CATEGORY_FISTS
						elseif cat == MarketCategory.Valuables and name:lower():find("potion", 1, true) then
							cat = CATEGORY_POTIONS
						end
						getItemInfo(id, {name = name, category = cat, stackable = stack == 1})
					end
				end

				if not refreshOnly or window:isVisible() then setup(itemData, sizeLeft) end
			end)
			if not ok then g_logger.error("Stash: " .. tostring(err)) end
			return true
        end
    )
	protocolRegistered = true
end

local function unregisterProtocol()
	if not protocolRegistered then
		return
	end

	ProtocolGame.unregisterOpcode(OPCODE_SUPPLY_STASH_SEND)
	protocolRegistered = false
end

local function inferCategoryFromName(name)
	name = (name or ""):lower()
	if name == "" then
		return nil
	end

	if name:find("sword", 1, true) or name:find("blade", 1, true) or name:find("sabre", 1, true) or name:find("katana", 1, true) then
		return CATEGORY_SWORDS
	end
	if name:find("fist", 1, true) or name:find("claw", 1, true) or name:find("knuckle", 1, true) then
		return CATEGORY_FISTS
	end
	if name:find("axe", 1, true) or name:find("hatchet", 1, true) then
		return CATEGORY_AXES
	end
	if name:find("club", 1, true) or name:find("mace", 1, true) or name:find("hammer", 1, true) then
		return CATEGORY_CLUBS
	end
	if name:find("bow", 1, true) or name:find("crossbow", 1, true) or name:find("spear", 1, true) then
		return CATEGORY_DISTANCE
	end
	if name:find("wand", 1, true) or name:find("rod", 1, true) then
		return CATEGORY_WANDS
	end
	if name:find("arrow", 1, true) or name:find("bolt", 1, true) then
		return CATEGORY_AMMUNITION
	end
	if name:find("helmet", 1, true) or name:find("hat", 1, true) then
		return CATEGORY_HELMETS
	end
	if name:find("armor", 1, true) or name:find("mail", 1, true) or name:find("plate", 1, true) then
		return CATEGORY_ARMORS
	end
	if name:find("legs", 1, true) then
		return CATEGORY_LEGS
	end
	if name:find("boots", 1, true) then
		return CATEGORY_BOOTS
	end
	if name:find("shield", 1, true) then
		return CATEGORY_SHIELDS
	end
	if name:find("amulet", 1, true) or name:find("necklace", 1, true) then
		return CATEGORY_AMULETS
	end
	if name:find("potion", 1, true) or name:find("fluid", 1, true) then
		return CATEGORY_POTIONS
	end
	if name:find("rune", 1, true) then
		return CATEGORY_RUNES
	end
	if name:find("ring", 1, true) then
		return MarketCategory and MarketCategory.Rings or 11
	end
	if name:find("food", 1, true) or name:find("ham", 1, true) or name:find("meat", 1, true) or name:find("fish", 1, true) or name:find("bread", 1, true) then
		return CATEGORY_FOOD
	end
	return nil
end

getItemInfo = function(itemId, rowData)
	itemId = tonumber(itemId) or 0
	local cachedInfo = itemInfoCache[itemId]
	if rowData then
		local serverName = rowData.name or rowData.itemName
		local serverCategory = tonumber(rowData.category or rowData.itemCategory)
		local serverStackable = rowData.stackable
		if (serverName and serverName ~= "") or (serverCategory and serverCategory > 0) or serverStackable ~= nil then
			local info = cachedInfo or {
				name = nil,
				category = nil,
				stackable = false
			}
			if serverName and serverName ~= "" then
				info.name = serverName
			end
			if serverCategory and serverCategory > 0 then
				info.category = serverCategory
			end
			if serverStackable ~= nil then
				info.stackable = serverStackable and true or false
			end
			info.name = info.name or ("Item " .. tostring(itemId))
			if not info.category or info.category == 0 then
				info.category = inferCategoryFromName(info.name)
			end
			itemInfoCache[itemId] = info

			return info
		end
	end
	if cachedInfo then
		return itemInfoCache[itemId]
	end

	local info = {
		name = nil,
		category = nil,
		stackable = false
	}

	if Item and Item.create then
		local okItem, item = pcall(function()
			return Item.create(itemId)
		end)
		if okItem and item then
			if item.isStackable then
				local okStackable, stackable = pcall(function()
					return item:isStackable()
				end)
				info.stackable = okStackable and stackable or false
			end

			local okMarket, marketData = pcall(function()
				return item:getMarketData()
			end)
			if okMarket and marketData then
				if marketData.name and marketData.name ~= "" then
					info.name = marketData.name
				end
				info.category = marketData.category
			end

			if not info.name and item.getName then
				local okName, itemName = pcall(function()
					return item:getName()
				end)
				if okName and itemName and itemName ~= "" then
					info.name = itemName
				end
			end
		end
	end

	info.name = info.name or ("Item " .. tostring(itemId))
	if not info.category or info.category == 0 then
		info.category = inferCategoryFromName(info.name)
	end
	itemInfoCache[itemId] = info

	return info
end


local function cancelDetails()
    if detailsEvent then removeEvent(detailsEvent) end
    if refreshEvent then removeEvent(refreshEvent) end
    detailsEvent, refreshEvent = nil, nil
    changedPrices = {}
end

local function hideWindow(keepSelection)
    cancelClick()
    if keepSelection == true then
        StashSelection.suspend()
    else
        StashSelection.clear()
    end
    StashFilters.pauseCatalog()
    cancelDetails()
    window:hide()
end

local function showWindow()
    window:show()
    window:raise()
    window:focus()
    searchInput:focus()
    StashFilters.resumeCatalog(window)
end

local function onDetails(id)
    if not activeIds[id] or not (window:isVisible() or withdrawWindow:isVisible()) then return end
    changedPrices[id] = true
    if refreshEvent or not window:isVisible() then return end
    refreshEvent = scheduleEvent(function()
        refreshEvent = nil
        if not window:isVisible() then return end
        if StashFilters.updatePrices(window, currentItemData, changedPrices) then
            refreshItemList(true)
        end
        changedPrices = {}
    end, 250)
end

-- Pace custom 8.60 requests. Native clients use their local item data.
local function requestDetails()
    cancelDetails()
    local queue = {}
    for id in pairs(activeIds) do
        if ItemsDatabase.serverMarketPrices[id] == nil then
            table.insert(queue, id)
        end
    end
    local index = 1
    local function nextDetail()
        detailsEvent = nil
        local id = queue[index]
        if not id or not window:isVisible() then return end
        local delay = nextDetailsAt - g_clock.millis()
        if delay > 0 then
            detailsEvent = scheduleEvent(nextDetail, delay)
            return
        end
        index = index + 1
        if ItemsDatabase.requestServerItemDetails(id) then
            nextDetailsAt = g_clock.millis() + ITEM_DETAILS_INTERVAL
            if queue[index] then
                detailsEvent = scheduleEvent(nextDetail, ITEM_DETAILS_INTERVAL)
            end
        end
    end
    nextDetail()
end

local function retrieve(entry, secondClick)
    if StashSelection.busy() then return end
    local pending = changedPrices
    hideWindow(true)
    changedPrices = pending
    StashRetrieve.open(withdrawWindow, entry, function()
        showWindow()
        StashSelection.sync(currentItemData)
        if next(changedPrices) and StashFilters.updatePrices(window, currentItemData, changedPrices) then
            refreshItemList(true)
        end
        requestDetails()
    end, function(count)
        StashSelection.noteWithdrawal()
        sendSupplyRequest(ACTION_WITHDRAW, entry.itemId, count, entry.tier)
    end, secondClick)
end

local function onRowPress(row, pos, button)
    cancelClick()
    if button ~= MouseLeftButton or StashSelection.busy() then return false end
    clickedRow, clickedEntry, firstPressAt = row, row.stashEntry, g_clock.millis()
    ctrlPress = g_keyboard.isCtrlPressed()
    row.clickFeedback:show()
    return true
end

local function onRowRelease(row, pos, button)
    if button == MouseLeftButton and (clickedRow ~= row or clickedEntry ~= row.stashEntry
        or not row:containsPoint(pos)) then
        cancelClick()
        return true
    end
    if not row:containsPoint(pos) then return false end
    if StashSelection.busy() then return true end
    local entry = row.stashEntry
    if button == MouseRightButton then
        cancelClick()
        StashMenu.open(pos, entry, function() retrieve(entry) end, hideWindow)
    elseif button == MouseLeftButton then
        if ctrlPress or g_keyboard.isCtrlPressed() then
            StashSelection.toggle(entry)
        else
            -- Open immediately. The dialog handles a second click at the original point.
            retrieve(entry, {x = pos.x, y = pos.y, deadline = firstPressAt + DOUBLE_CLICK_MS})
        end
    else
        return false
    end
    return true
end

function refreshItemList(keepScroll)
    local scroll = itemsContainer.scrollList
    local offset = keepScroll == true and scroll:getValue() or 0
    local entries = StashFilters.list(window, currentItemData)
    local rows = supplyItems:getChildren()
    if #entries ~= #rows then supplyItems:disableUpdateTemporarily() end
    for i, entry in ipairs(entries) do
        local row = rows[i]
        if not row then
            row = g_ui.createWidget('StashItem', supplyItems)
            row.onDrop = onSupplyDrop
            row.onMousePress = onRowPress
            row.onMouseRelease = onRowRelease
        end
        local old = row.stashEntry
        row.stashEntry = entry
        if not old or old.itemId ~= entry.itemId then
            row:setItemId(entry.itemId)
        end
        StashSelection.mark(row)
        if not old or old.itemId ~= entry.itemId or old.amount ~= entry.amount then
            row:setItemCount(math.min(entry.amount, 100))
            row.itemCountLabel:setText(tostring(entry.amount))
        end
        if not old or old.tier ~= entry.tier then
            ItemsDatabase.setTier(row, entry.tier)
        end
        if not old or old.displayName ~= entry.displayName then
            row:setTooltip(entry.displayName)
        end
    end
    for i = #rows, #entries + 1, -1 do rows[i]:destroy() end
    scroll:setValue(offset)
end

function setup(itemData, sizeLeft)
    cancelClick()
    StashRetrieve.cancelQuickClick()
    if withdrawWindow:isVisible() then
        g_modalManager.hide(withdrawWindow)
        withdrawWindow:hide()
    end
    activeIds, currentItemData = {}, {}
    currentSizeLeft = sizeLeft or 0
    for _, data in ipairs(itemData or {}) do
        local id, amount = data.itemId or data[1], data.amount or data[2]
        if id and id > 0 and amount and amount > 0 then
            local info = getItemInfo(id, data)
            local category = info.category or 0
            if category ~= CATEGORY_FISTS and (category == 0 or not getMarketCategoryName(category)) then
                category = MarketCategory.Others
            end
            activeIds[id] = true
            table.insert(currentItemData, {
                itemId = id, amount = amount, tier = data.tier or 0, stackable = info.stackable,
                name = info.name:lower(), displayName = info.name, category = category
            })
        end
    end
    StashFilters.populate(window, currentItemData)
    if not window:isVisible() then showWindow() end
    refreshItemList(true)
    StashSelection.sync(currentItemData)
    requestDetails()
end

function toggle()
    if window:isVisible() then
        cancelClick()
        if StashSelection.hasItems() then
            StashSelection.clear()
        else
            hideWindow()
        end
    elseif not withdrawWindow:isVisible() then
        requestOpen()
    end
end

function stowAll()
    sendSupplyRequest(ACTION_STOW_ALL)
end

local function onGameEnd()
    cancelClick()
    StashRetrieve.cancelQuickClick()
    StashSelection.clear()
    cancelDetails()
    unregisterProtocol()
    g_modalManager.hide(withdrawWindow)
    withdrawWindow:hide()
    if window:isVisible() then hideWindow() end
    currentItemData, activeIds, itemInfoCache = {}, {}, {}
    StashFilters.reset()
    searchInput:setText('')
    window.categoryFilter:clearOptions()
    window.traderFilter:clearOptions()
    window.sortFilter:setCurrentOptionByData(1, true)
    supplyItems:destroyChildren()
end

local events = {
    onEnterGame = registerProtocol, onPendingGame = registerProtocol,
    onGameStart = registerProtocol, onGameEnd = onGameEnd, onItemDetails = onDetails
}

function init()
    window = g_ui.displayUI('game_stash')
    Keybind.new('Loot', STOW_ACTION, 'Ctrl+Shift+S', '')
    Keybind.bind('Loot', STOW_ACTION, {{type = KEY_DOWN, callback = stowUnderCursor}}, g_ui.getRootWidget())
    withdrawWindow = g_ui.displayUI('withdraw')
    itemsContainer = window.itemsContainer
    supplyItems = itemsContainer.supplyItems
    searchInput = window.searchInput
    StashSelection.init(window, supplyItems, cancelClick, function(entry, count)
        sendSupplyRequest(ACTION_WITHDRAW, entry.itemId, count, entry.tier)
    end)
    window.closeButton.onClick = function() hideWindow() end
    StashFilters.init(window)
    for _, widget in ipairs({window, itemsContainer, supplyItems}) do
        widget.onDrop = onSupplyDrop
        markSupplyStashDropBlocked(widget)
    end
    supplyItems.onMouseRelease = function(_, pos, button)
        if button ~= MouseRightButton then return false end
        local menu = g_ui.createWidget('PopupMenu')
        menu:addOption(tr('Stow All'), stowAll)
        menu:addOption(tr('Free slots: %d', currentSizeLeft), function() end, nil, true)
        menu:display(pos)
        return true
    end
    window.manageContainers.onClick = function()
        local loot = modules.game_quickloot and modules.game_quickloot.QuickLoot
        if loot and loot.openManageContainers then
            hideWindow()
            loot.openManageContainers()
        end
    end
    connect(g_game, events)
    if g_game.isOnline() then registerProtocol() end
end

function terminate()
    Keybind.delete('Loot', STOW_ACTION)
    disconnect(g_game, events)
    onGameEnd()
    StashSelection.terminate()
    window:destroy()
    withdrawWindow:destroy()
end
