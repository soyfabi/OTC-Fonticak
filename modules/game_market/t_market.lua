marketWindow = nil

local marketItems = {}
local categoryList = {}
local depotLockerItems = {}
local buyOffers = {}
local sellOffers = {}
cachedMarketBalance = 0
cachedMarketBalanceKnown = false
cachedCustomMarketItems = nil
local CUSTOM_MARKET_FILTER_DATA_VERSION = 2
local silentMarketEnter = false
local stashSelection

local lastSelectedCategory = nil
local lastSelectedItem = {}

local lastSelectedMySell = nil
local lastSelectedMyBuy = nil

local lastSelectedHistorySell = nil
local lastSelectedHistoryBuy = nil

local showLockerOnly = false
local mainMarket = nil

local lastItemID = 0
local lastItemTier = 0
local currentActionType = 1
local isSearching = false
local isRebuildingCategory = false

local cache = {
    SCROLL_MARKET_ITEMS = {
        listMin = 0,
        listMax = 0,
        listFit = 0,
        listPool = 14,
        listData = {},
        offset = 0,
        scrollDelay = 0
    },

    SCROLL_SELL_OFFERS = {
        listMin = 0,
        listMax = 0,
        listFit = 0,
        listPool = 14,
        listData = {},
        lastSelected = 0
    },

    SCROLL_BUY_OFFERS = {
        listMin = 0,
        listMax = 0,
        listFit = 0,
        listPool = 14,
        listData = {},
        lastSelected = 0
    }
}

local sortButtons = {
    ["levelButton"] = false,
    ["vocButton"] = false,
    ["oneButton"] = false,
    ["twoButton"] = false,
    ["classFilter"] = -1,
    ["tierFilter"] = 0
}

-- Categories that enable hand filter (one-handed/two-handed weapons)
local enableCategories = {17, 18, 19, 20, 21, 27, 32, MarketCategoryWeaponsAxes, MarketCategoryWeaponsClubs,
                          MarketCategoryWeaponsDistance, MarketCategoryWeaponsSwords, MarketCategoryWeaponsWands,
                          MarketCategoryWeaponsAll}
-- Categories that enable classification/tier filters
local enableClassification = {1, 3, 7, 8, 13, 15, 17, 18, 19, 20, 21, 24, 25, 27, 31, 32, MarketCategoryWeaponsAxes,
                              MarketCategoryWeaponsClubs, MarketCategoryWeaponsDistance, MarketCategoryWeaponsSwords,
                              MarketCategoryWeaponsWands, MarketCategoryWeaponsAll}

function onMarketErrorMessage(messageMode, message)
    displayInfoBox("Error", message)
end

function init()
    marketWindow = g_ui.displayUI('t_market')
    mainMarket = marketWindow.contentPanel.mainMarket
    marketWindow.contentPanel.lockerOnly.onCheckChange = function(self, checked)
        toggleShowLockerOnly(self, checked)
    end

    hide()
    mainMarket.createOfferSell:setChecked(true)
    connect(g_game, {
        onResourcesBalanceChange = onResourcesBalanceChange,
        onGameEnd = onMarketGameEnd,
        onGameStart = hide,
        onMarketEnter = onMarketEnter,
        onMarketBrowse = onMarketBrowse,
        onMarketDetail = onMarketDetail,
        onMarketReadOffer = onMarketReadOffer,
        onParseStoreGetCoin = onParseStoreGetCoin,
        onMarketLeave = hide
    })

    -- Register handler for market error messages (mode 40)
    registerMessageMode(40, onMarketErrorMessage)
end

function terminate()
    disconnect(g_game, {
        onResourcesBalanceChange = onResourcesBalanceChange,
        onGameStart = hide,
        onGameEnd = onMarketGameEnd,
        onMarketEnter = onMarketEnter,
        onMarketBrowse = onMarketBrowse,
        onMarketDetail = onMarketDetail,
        onMarketReadOffer = onMarketReadOffer,
        onParseStoreGetCoin = onParseStoreGetCoin,
        onMarketLeave = hide
    })

    -- Unregister market error message handler
    unregisterMessageMode(40, onMarketErrorMessage)

    if marketWindow then
        marketWindow:destroy()
        marketWindow = nil
    end
end

function toggle()
    if marketWindow:isVisible() then
        sendMarketLeave()
        marketWindow:hide()
        marketWindow:unlock()
    else
        marketWindow:show(true)
        marketWindow:lock()
        marketWindow.contentPanel.searchText:focus()
    end
end

function onMarketGameEnd()
    stashSelection = nil
    cachedCustomMarketItems = nil
    hide()
end

function hide()
    if not marketWindow then
        return
    end
    local mainMarket = marketWindow.contentPanel:getChildById('mainMarket')
    local detailsMarket = marketWindow.contentPanel:getChildById('detailsMarket')
    local closeButton = marketWindow.contentPanel:getChildById('closeButton')
    local marketButton = marketWindow.contentPanel:getChildById('marketButton')
    mainMarket:setVisible(true)
    closeButton:setVisible(true)
    detailsMarket:setVisible(false)
    marketButton:setVisible(false)

    onClearMainMarket(true)
    marketWindow:hide()
    marketWindow:unlock()
    onClearSearch()

    lastSelectedItem = {}
    -- Ensure game input is focused after hiding the market (ESC key)
    if modules.game_interface and modules.game_interface.getRootPanel then
        modules.game_interface.getRootPanel():focus()
    end
end

function show()
    marketWindow:lock()
    marketWindow:show(true)
    marketWindow.contentPanel.searchText:focus()
    sortButtons["classFilter"] = -1
    sortButtons["tierFilter"] = 0
end

function buyPoints()
    if Services.getCoinsUrl and Services.getCoinsUrl ~= "" then
        g_platform.openUrl(Services.getCoinsUrl)
    else
        displayInfoBox("Information", "Donation URL not configured. Please contact the server administrator.")
    end
end

function detailsButton()
    local mainMarket = marketWindow.contentPanel:getChildById('mainMarket')
    local detailsMarket = marketWindow.contentPanel:getChildById('detailsMarket')
    local closeButton = marketWindow.contentPanel:getChildById('closeButton')
    local marketButton = marketWindow.contentPanel:getChildById('marketButton')

    if detailsMarket:isVisible() then
        return
    end

    if mainMarket:isVisible() then
        mainMarket:setVisible(false)
        detailsMarket:setVisible(true)
        closeButton:setVisible(false)
        marketButton:setVisible(true)
    else
        detailsMarket:setVisible(false)
        mainMarket:setVisible(true)
        marketButton:setVisible(false)
        closeButton:setVisible(true)
    end
end

function closeMarket()
    if not marketWindow then
        return
    end

    local marketMain = marketWindow:getChildById('contentPanel')
    local marketHistory = marketWindow:getChildById('MarketHistory')

    if marketHistory and marketHistory:isVisible() then
        marketHistory:setVisible(false)
        if marketMain then
            marketMain:setVisible(true)
        end
    end

    marketWindow:setText(tr('Market'))
    marketWindow:hide()
    marketWindow:unlock()

    onClearMainMarket(true)
    onClearSearch()

    lastSelectedItem = {}

    -- Ensure game input is focused so player can walk immediately
    if modules.game_interface and modules.game_interface.getRootPanel then
        modules.game_interface.getRootPanel():focus()
    end
end

function offersButton()
    local mainMarket = marketWindow.contentPanel:getChildById('mainMarket')
    local detailsMarket = marketWindow.contentPanel:getChildById('detailsMarket')
    local closeButton = marketWindow.contentPanel:getChildById('closeButton')
    local marketButton = marketWindow.contentPanel:getChildById('marketButton')
    if not mainMarket:isVisible() then
        detailsMarket:setVisible(false)
        mainMarket:setVisible(true)
        marketButton:setVisible(false)
        closeButton:setVisible(true)
    end
end

function myOffersButton(widget)
    local marketPanel = marketWindow.contentPanel:getChildById('mainMarket')
    local detailsMarket = marketWindow.contentPanel:getChildById('detailsMarket')
    local marketMain = marketWindow:getChildById('contentPanel')
    local marketHistory = marketWindow:getChildById('MarketHistory')
    local currentOffersPanel = marketWindow.MarketHistory.currentOffers
    local offerHistoryPanel = marketWindow.MarketHistory.offerHistory
    local closeButton = marketWindow.contentPanel:getChildById('closeButton')

    MarketOwnOffers.myBuyOffers = {}
    MarketOwnOffers.mySellOffers = {}

    if widget:getId() == 'myOffers' then
        marketMyOffersBuy = {}
        marketMyOffersSell = {}
        sendMarketAction(2)
    elseif widget:getId() == "currentOffers" then
        marketMyOffersBuy = {}
        marketMyOffersSell = {}
        sendMarketAction(2)
    elseif widget:getId() == 'historyButton' then
        marketHistoryBuy = {}
        marketHistorySell = {}
        sendMarketAction(1)
    end

    if widget:getId() ~= 'myOffers' and widget:getId() ~= 'historyButton' then
        if lastItemID and lastItemID > 0 then
            sendMarketAction(3, lastItemID, lastItemTier)
        end
        lastItemID = 0
        lastItemTier = 0
    end

    if marketMain:isVisible() then
        if widget:getId() == 'historyButton' then
            currentOffersPanel:setVisible(false)
            offerHistoryPanel:setVisible(true)
            marketWindow:setText(tr('Offer History'))
        else
            currentOffersPanel.sellSeparator:setVisible(false)
            currentOffersPanel.sellStatusButton:setVisible(false)
            currentOffersPanel.buySeparator:setVisible(false)
            currentOffersPanel.buyStatusButton:setVisible(false)
            currentOffersPanel.sellEndButton:setWidth(220)
            currentOffersPanel.buyEndButton:setWidth(220)
            currentOffersPanel:setVisible(true)
            offerHistoryPanel:setVisible(false)
            marketWindow:setText(tr('My Offers'))
        end
        marketMain:setVisible(false)
        closeButton:setVisible(false)
        marketHistory:setVisible(true)
    elseif marketHistory:isVisible() then
        if widget:getId() == 'historyButton' then
            currentOffersPanel:setVisible(false)
            offerHistoryPanel:setVisible(true)
            marketWindow:setText(tr('Offer History'))
        elseif widget:getId() == 'myOffers' or widget:getId() == 'currentOffers' then
            if currentOffersPanel.sellSeparator then
                currentOffersPanel.sellSeparator:setVisible(false)
            end
            if currentOffersPanel.sellStatusButton then
                currentOffersPanel.sellStatusButton:setVisible(false)
            end
            if currentOffersPanel.buySeparator then
                currentOffersPanel.buySeparator:setVisible(false)
            end
            if currentOffersPanel.buyStatusButton then
                currentOffersPanel.buyStatusButton:setVisible(false)
            end
            if currentOffersPanel.sellEndButton then
                currentOffersPanel.sellEndButton:setWidth(220)
            end
            if currentOffersPanel.buyEndButton then
                currentOffersPanel.buyEndButton:setWidth(220)
            end
            offerHistoryPanel:setVisible(false)
            currentOffersPanel:setVisible(true)
            marketWindow:setText(tr('My Offers'))
        elseif widget:getId() == 'marketButton' then
            lastSelectedMySell = nil
            lastSelectedMyBuy = nil
            lastSelectedHistorySell = nil
            lastSelectedHistoryBuy = nil
            marketHistory:setVisible(false)
            marketMain:setVisible(true)
            detailsMarket:setVisible(false)
            marketPanel:setVisible(true)
            closeButton:setVisible(true)
            marketWindow:setText(tr('Market'))
        end
    else
        lastSelectedMySell = nil
        lastSelectedMyBuy = nil
        lastSelectedHistorySell = nil
        lastSelectedHistoryBuy = nil
        marketHistory:setVisible(false)
        marketMain:setVisible(true)
        detailsMarket:setVisible(false)
        marketPanel:setVisible(true)
        closeButton:setVisible(true)
        marketWindow:setText(tr('Market'))
    end
end

function getDepotItemCount(itemId, tier)
    for _, data in pairs(depotLockerItems) do
        -- Old protocol: data = {itemId, count}
        -- New protocol: data = {itemId, tier, count}
        if #data == 2 then
            -- Old protocol without tier support
            if data[1] == itemId then
                return data[2]
            end
        elseif #data == 3 then
            -- New protocol with tier support
            if data[1] == itemId and data[2] == (tier or 0) then
                return data[3]
            end
        end
    end

    if itemId == 22118 then
        return getTransferableTibiaCoins()
    end

    return 0
end

function updateItemCountLabel(widget, count)
    if widget.itemCount then
        if count and count > 0 then
            widget.itemCount:setText(tostring(count))
            widget.itemCount:setVisible(true)
        else
            widget.itemCount:setVisible(false)
        end
    end
end

local marketOffersBuy = {}
local marketOffersSell = {}
local marketHistoryBuy = {}
local marketHistorySell = {}
local marketMyOffersBuy = {}
local marketMyOffersSell = {}

function onMarketReadOffer(action, amount, counter, itemId, playerName, price, state, timestamp, var, itemTier)
    local offer = {
        timestamp = timestamp,
        counter = counter,
        action = action,
        itemId = itemId,
        amount = amount,
        price = price,
        holder = playerName,
        state = state,
        var = var,
        tier = itemTier or 0,
        itemTier = itemTier or 0
    }

    if var == 1 then
        if action == 0 then
            table.insert(marketHistoryBuy, offer)
        else
            table.insert(marketHistorySell, offer)
        end
    elseif var == 2 then
        if action == 0 then
            table.insert(marketMyOffersBuy, offer)
        else
            table.insert(marketMyOffersSell, offer)
        end
    else
        if action == 0 then
            table.insert(marketOffersBuy, offer)
        else
            table.insert(marketOffersSell, offer)
        end
    end
end

function onParseStoreGetCoin(coins, transferableCoins)
    if not marketWindow or not marketWindow:isVisible() then
        return
    end

    local coinTooltip = "Total Tibia Coins: " .. comma_value(coins + transferableCoins) ..
                            "\nIncluded transferable Tibia Coins: " .. comma_value(transferableCoins)

    marketWindow.contentPanel.coinPanel.gold:setText(comma_value(transferableCoins))
    marketWindow.contentPanel.coinPanel.gold:setTooltip(coinTooltip)
    marketWindow.MarketHistory.currentOffers.coinPanel.gold:setText(comma_value(transferableCoins))
    marketWindow.MarketHistory.currentOffers.coinPanel.gold:setTooltip(coinTooltip)

    if marketWindow.contentPanel.selectedItem:getItemId() == 22118 then
        marketWindow.contentPanel.selectedItem:setItemCount(transferableCoins)
    end

    local itemList = marketWindow:recursiveGetChildById("itemList")
    if not itemList then
        return
    end

    for _, widget in pairs(itemList:getChildren()) do
        if widget.item:getItemId() == 22118 then
            widget.item:setItemCount(transferableCoins)
            break
        end
    end
end

function onResourcesBalanceChange(value, oldBalance, resourceType)
    if not g_game.isOnline() or not marketWindow or not marketWindow:isVisible() then
        return
    end

    local player = g_game.getLocalPlayer()
    if not player then
        return
    end

    -- Get money from resource balance system
    local playerBank = player:getResourceBalance(ResourceTypes.BANK_BALANCE) or 0
    local playerInventory = player:getResourceBalance(ResourceTypes.GOLD_EQUIPPED) or 0

    if cachedMarketBalanceKnown then
        playerBank = cachedMarketBalance
    end

    local totalMoney = playerBank + playerInventory

    local playerCoins = getTransferableTibiaCoins()
    local moneyTooltip = "Cash: " .. comma_value(playerInventory) .. "\nBank: " .. comma_value(playerBank)

    marketWindow.contentPanel.moneyPanel.gold:setText(comma_value(totalMoney))
    marketWindow.contentPanel.moneyPanel.gold:setTooltip(moneyTooltip)
    marketWindow.contentPanel.coinPanel.gold:setText(comma_value(playerCoins))

    marketWindow.MarketHistory.currentOffers.moneyPanel.gold:setText(comma_value(totalMoney))
    marketWindow.MarketHistory.currentOffers.moneyPanel.gold:setTooltip(moneyTooltip)
    marketWindow.MarketHistory.currentOffers.coinPanel.gold:setText(comma_value(playerCoins))
end

function getCachedCustomMarketItems()
    return cachedCustomMarketItems
end

local function customMarketItemsHaveFilterData(customItems)
    if not customItems or #customItems == 0 then
        return false
    end

    return customItems._filterDataVersion == CUSTOM_MARKET_FILTER_DATA_VERSION
end

function requestMarketItemsForCyclopedia(silent)
    if not g_game.isOnline() then
        return false
    end

    if cachedCustomMarketItems and #cachedCustomMarketItems > 0 then
        if customMarketItemsHaveFilterData(cachedCustomMarketItems) then
            return true
        end
        cachedCustomMarketItems = nil
    end

    silentMarketEnter = silent ~= false
    if sendMarketEnter then
        sendMarketEnter()
    end
    return false
end

local function getMarketItemClassification(itemData)
    if not itemData then
        return 0
    end

    if itemData.marketData and itemData.marketData.classification then
        return itemData.marketData.classification
    end

    if itemData.thingType and itemData.thingType.getClassification then
        return itemData.thingType:getClassification() or 0
    end

    return 0
end

function isCustomMarketItem(itemId)
    if not cachedCustomMarketItems then
        return false
    end

    for i = 1, #cachedCustomMarketItems do
        if cachedCustomMarketItems[i].id == itemId then
            return true
        end
    end

    return false
end

function configureList(customItems)
    marketItems = {}
    if customItems and #customItems > 0 then
        customItems._filterDataVersion = CUSTOM_MARKET_FILTER_DATA_VERSION
        cachedCustomMarketItems = customItems
    end
    -- Initialize all categories from 1 to 31 (including Soul Cores)
    for c = 1, 31 do
        marketItems[c] = {}
    end

    -- Initialize weapon subcategories
    marketItems[MarketCategoryWeaponsAmmo] = {}
    marketItems[MarketCategoryWeaponsAxes] = {}
    marketItems[MarketCategoryWeaponsClubs] = {}
    marketItems[MarketCategoryWeaponsDistance] = {}
    marketItems[MarketCategoryWeaponsSwords] = {}
    marketItems[MarketCategoryWeaponsWands] = {}
    marketItems[MarketCategoryWeaponsAll] = {}
    marketItems[MarketCategoryFistWeapons] = {}

    if customItems and #customItems > 0 then
        local marketItemNames = {}
        for _, entry in ipairs(customItems) do
            local item = Item.create(entry.id)
            local thingType = g_things.getThingType(entry.id, ThingCategoryItem)
            
            if item and thingType and not marketItemNames[entry.id] then
                local classification = tonumber(entry.classification) or thingType:getClassification() or 0
                local marketItem = {
                    displayItem = item,
                    thingType = thingType,
                    marketData = {
                        requiredLevel = tonumber(entry.requiredLevel) or 0,
                        restrictVocation = tonumber(entry.restrictVocation) or 0,
                        name = entry.name,
                        category = entry.category,
                        showAs = entry.id,
                        tradeAs = entry.id,
                        classification = classification
                    }
                }
                
                if marketItems[entry.category] ~= nil then
                    table.insert(marketItems[entry.category], marketItem)
                    marketItemNames[entry.id] = true
                end
            end
        end
    else
        local types = g_things.findThingTypeByAttr(ThingAttrMarket, ThingCategoryItem)
        if not types then
            return
        end

        for _, itemType in pairs(types) do
            if itemType:getId() ~= 49870 and itemType:getId() ~= 14258 then
                local item = Item.create(itemType:getId())
                if item then
                    local marketData = itemType:getMarketData()
                    if not table.empty(marketData) then
                        item:setId(marketData.showAs)
                        local marketItem = {
                            displayItem = item,
                            thingType = itemType,
                            marketData = marketData
                        }
                        if marketItems[marketData.category] ~= nil then
                            table.insert(marketItems[marketData.category], marketItem)
                        end
                    end
                end
            end
        end
    end

    -- Populate weapon subcategories
    if marketItems[MarketCategory.Ammunition] then
        for _, data in pairs(marketItems[MarketCategory.Ammunition]) do
            table.insert(marketItems[MarketCategoryWeaponsAmmo], data)
            table.insert(marketItems[MarketCategoryWeaponsAll], data)
        end
    end

    if marketItems[MarketCategory.Axes] then
        for _, data in pairs(marketItems[MarketCategory.Axes]) do
            table.insert(marketItems[MarketCategoryWeaponsAxes], data)
            table.insert(marketItems[MarketCategoryWeaponsAll], data)
        end
    end

    if marketItems[MarketCategory.Clubs] then
        for _, data in pairs(marketItems[MarketCategory.Clubs]) do
            table.insert(marketItems[MarketCategoryWeaponsClubs], data)
            table.insert(marketItems[MarketCategoryWeaponsAll], data)
        end
    end

    if marketItems[MarketCategory.DistanceWeapons] then
        for _, data in pairs(marketItems[MarketCategory.DistanceWeapons]) do
            table.insert(marketItems[MarketCategoryWeaponsDistance], data)
            table.insert(marketItems[MarketCategoryWeaponsAll], data)
        end
    end

    if marketItems[MarketCategory.Swords] then
        for _, data in pairs(marketItems[MarketCategory.Swords]) do
            table.insert(marketItems[MarketCategoryWeaponsSwords], data)
            table.insert(marketItems[MarketCategoryWeaponsAll], data)
        end
    end

    if marketItems[MarketCategory.WandsRods] then
        for _, data in pairs(marketItems[MarketCategory.WandsRods]) do
            table.insert(marketItems[MarketCategoryWeaponsWands], data)
            table.insert(marketItems[MarketCategoryWeaponsAll], data)
        end
    end

    if marketItems[MarketCategoryFistWeapons] then
        for _, data in pairs(marketItems[MarketCategoryFistWeapons]) do
            table.insert(marketItems[MarketCategoryWeaponsAll], data)
        end
    end

    local function compareMarketItemsByNameCaseInsensitive(a, b)
        local nameA = string.lower(a.marketData.name)
        local nameB = string.lower(b.marketData.name)
        return nameA < nameB
    end

    -- Sort all categories from 1 to 31
    for c = 1, 31 do
        if marketItems[c] then
            table.sort(marketItems[c], compareMarketItemsByNameCaseInsensitive)
        end
    end

    -- Sort weapon subcategories
    for _, c in ipairs({MarketCategoryWeaponsAmmo, MarketCategoryWeaponsAxes, MarketCategoryWeaponsClubs,
                        MarketCategoryWeaponsDistance, MarketCategoryWeaponsSwords, MarketCategoryWeaponsWands,
                        MarketCategoryWeaponsAll}) do
        if marketItems[c] then
            table.sort(marketItems[c], compareMarketItemsByNameCaseInsensitive)
        end
    end

    categoryList = {}
    -- Add all categories from 1 to 31
    for i = 1, 31 do
        -- Skip weapon categories as they will be added as subcategories
        if i >= MarketCategory.Ammunition and i <= MarketCategory.WandsRods then
            -- Skip these, we'll add them as "Weapons: X" format
        else
            local categoryName = getMarketCategoryName(i)
            if categoryName then
                table.insert(categoryList, {i, categoryName})
            end
        end
    end

    -- Add weapon subcategories with proper naming
    table.insert(categoryList, {MarketCategoryWeaponsAmmo, "Weapons: Ammo"})
    table.insert(categoryList, {MarketCategoryWeaponsAxes, "Weapons: Axes"})
    table.insert(categoryList, {MarketCategoryWeaponsClubs, "Weapons: Clubs"})
    table.insert(categoryList, {MarketCategoryWeaponsDistance, "Weapons: Distance"})
    table.insert(categoryList, {MarketCategoryWeaponsSwords, "Weapons: Swords"})
    table.insert(categoryList, {MarketCategoryWeaponsWands, "Weapons: Wands"})
    table.insert(categoryList, {MarketCategoryWeaponsAll, "Weapons: All"})

    table.sort(categoryList, function(a, b)
        return a[2] < b[2]
    end)
end

-- Main Window
function openStashItem(id, tier)
    if not g_game.isOnline() then return end
    local item = Item.create(id)
    if not item then return end
    if marketWindow:isVisible() then
        onShowRedirect(item, tier)
        return
    end
    -- Resolve the selection after the catalogue arrives, including multipart responses.
    stashSelection = {item = item, tier = tier or 0, expires = g_clock.millis() + 10000}
    silentMarketEnter = false
    sendMarketEnter()
end

function onMarketEnter(items, offerCount, balance, vocation, customItems)
    configureList(customItems)
    depotLockerItems = items

    if modules.game_cyclopedia and modules.game_cyclopedia.Cyclopedia and modules.game_cyclopedia.Cyclopedia.onMarketItemsUpdated then
        modules.game_cyclopedia.Cyclopedia.onMarketItemsUpdated(customItems)
    end

    if modules.game_quickloot and modules.game_quickloot.QuickLoot and modules.game_quickloot.QuickLoot.onMarketItemsUpdated then
        modules.game_quickloot.QuickLoot.onMarketItemsUpdated()
    end

    local selection = stashSelection
    stashSelection = nil
    if selection and selection.expires < g_clock.millis() then selection = nil end
    if silentMarketEnter and not selection then
        silentMarketEnter = false
        if balance and balance >= 0 then
            cachedMarketBalance = balance
            cachedMarketBalanceKnown = true
        end
        return
    end

    if marketWindow:isVisible() then
        -- Update balance and items even if already visible
        if balance and balance >= 0 then
            cachedMarketBalance = balance
            cachedMarketBalanceKnown = true
            onResourcesBalanceChange(0, 0, 0)
        end
        return
    end

    marketWindow.contentPanel.category:destroyChildren()

    for _, pair in pairs(categoryList) do
        local widget = g_ui.createWidget('CategoryItemListLabel', marketWindow.contentPanel.category)
        widget.categoryId = pair[1]
        widget:setId(pair[2])
        widget:setText(pair[2])
    end

    local firstWidget = marketWindow.contentPanel.category:getFirstChild()
    marketWindow.contentPanel.category:moveChildToIndex(firstWidget, 2)

    local lastWidget = marketWindow.contentPanel.category:getChildById('Weapons: All')
    marketWindow.contentPanel.category:moveChildToIndex(lastWidget, marketWindow.contentPanel.category:getChildCount())

    local colorCount = 0
    for _, widget in pairs(marketWindow.contentPanel.category:getChildren()) do
        local color = colorCount % 2 == 0 and '#484848' or '#414141'
        widget.color = color
        widget:setBackgroundColor(color)
        colorCount = colorCount + 1
    end

    marketWindow.contentPanel.classFilter:clearOptions()
    marketWindow.contentPanel.tierFilter:clearOptions()

    local itemListScroll = marketWindow:recursiveGetChildById("itemListScroll")
    itemListScroll:setValue(0)
    itemListScroll:setMinimum(0)
    itemListScroll:setMaximum(0)
    itemListScroll.onValueChange = nil

    -- Disable automatic scrollbar updates for itemList since we use virtual scrolling
    local itemList = marketWindow:recursiveGetChildById("itemList")
    if itemList then
        -- Override updateScrollBars to prevent automatic range calculation
        itemList.updateScrollBars = function()
        end
    end

    show()
    marketWindow:focus()

    -- Cache the balance from the server packet for use as fallback
    if balance and balance >= 0 then
        cachedMarketBalance = balance
        cachedMarketBalanceKnown = true
    end

    -- Refresh all balances (will use cachedMarketBalance as fallback if needed)
    onResourcesBalanceChange(0, 0, 0)
    marketWindow.contentPanel.category.onChildFocusChange = function(self, selected)
        onSelectChildCategory(self, selected)
    end
    if selection then
        silentMarketEnter = false
        onShowRedirect(selection.item, selection.tier)
    end
end

function onMarketBrowse(intOffers, nameOffers, var)
    if var == 1 or (#marketHistoryBuy > 0 or #marketHistorySell > 0) then
        local buyOffersData = marketHistoryBuy
        local sellOffersData = marketHistorySell

        marketHistoryBuy = {}
        marketHistorySell = {}

        MarketHistory.onParseMarketHistory(buyOffersData, sellOffersData)
        return
    end

    if var == 2 or (#marketMyOffersBuy > 0 or #marketMyOffersSell > 0) then
        local buyOffersData = marketMyOffersBuy
        local sellOffersData = marketMyOffersSell

        marketMyOffersBuy = {}
        marketMyOffersSell = {}

        MarketOwnOffers.onParseMyOffers(buyOffersData, sellOffersData)
        return
    end

    if table.empty(lastSelectedItem) then
        return
    end

    local buyOffersData = marketOffersBuy
    local sellOffersData = marketOffersSell

    marketOffersBuy = {}
    marketOffersSell = {}

    local itemID = lastSelectedItem.itemId
    local tier = lastSelectedItem.tier or 0

    if lastItemID == itemID and lastItemTier == tier then
        if #buyOffersData == 1 then
            local updateItem = buyOffersData[1]
            if buyOffers then
                for i, data in pairs(buyOffers) do
                    if data.counter == updateItem.counter and data.timestamp == updateItem.timestamp then
                        if updateItem.amount == 0 then
                            table.remove(buyOffers, i)
                        else
                            buyOffers[i] = updateItem
                        end
                        break
                    end
                end
            end
        end

        if #sellOffersData == 1 then
            local updateItem = sellOffersData[1]
            if sellOffers then
                for i, data in pairs(sellOffers) do
                    if data.counter == updateItem.counter and data.timestamp == updateItem.timestamp then
                        if updateItem.amount == 0 then
                            table.remove(sellOffers, i)
                        else
                            sellOffers[i] = updateItem
                        end
                        break
                    end
                end
            end
        end
    else
        -- Full refresh - replace all offers
        buyOffers = buyOffersData
        sellOffers = sellOffersData
        lastItemID = itemID
        lastItemTier = tier
    end

    cache.SCROLL_BUY_OFFERS.listFit = math.floor(mainMarket.buyOffersList:getHeight() / 16) - 1
    cache.SCROLL_BUY_OFFERS.listMin = 0
    cache.SCROLL_BUY_OFFERS.listPool = {}
    cache.SCROLL_BUY_OFFERS.listData = buyOffers or {}
    cache.SCROLL_BUY_OFFERS.lastSelected = 0

    local colorCount = 0
    mainMarket.buyOffersList:destroyChildren()

    if buyOffers then
        for i, data in ipairs(buyOffers) do
            if i > cache.SCROLL_BUY_OFFERS.listFit then
                break
            end

            local widget = g_ui.createWidget('MarketOfferWidget', mainMarket.buyOffersList)
            local color = colorCount % 2 == 0 and '#484848' or '#414141'
            local holder = data.holder
            widget:setId(color)
            widget.offerId = i
            widget:setBackgroundColor(color)
            widget.name:setText(short_text(data.holder, 15))
            widget.amount:setText(data.amount)
            widget.endAt:setText(os.date("%Y-%m-%d, %H:%M:%S", data.timestamp))

            if #holder >= 15 then
                widget.name:setTooltip(data.holder)
            end

            local totalPrice = data.price * data.amount
            local unitPrice = data.price
            widget.piecePrice:setText(convertGold(unitPrice))
            widget.totalPrice:setText(convertGold(totalPrice))
            colorCount = colorCount + 1

            local count = getDepotItemCount(itemID, tier)
            widget.piecePrice:setColor(count > 0 and "#c0c0c0" or "#808080")
            widget.totalPrice:setColor(count > 0 and "#c0c0c0" or "#808080")
            widget.name:setColor(count > 0 and "#c0c0c0" or "#808080")
            widget.amount:setColor(count > 0 and "#c0c0c0" or "#808080")
            widget.endAt:setColor(count > 0 and "#c0c0c0" or "#808080")
            table.insert(cache.SCROLL_BUY_OFFERS.listPool, widget)
        end
    end

    cache.SCROLL_BUY_OFFERS.listMin = (buyOffers and #buyOffers > 0) and 1 or 0
    cache.SCROLL_BUY_OFFERS.listMax = (buyOffers and #buyOffers or 0) + 1

    local buyListScroll = marketWindow:recursiveGetChildById("buyOffersListScroll")
    buyListScroll:setValue(cache.SCROLL_BUY_OFFERS.listMin)
    buyListScroll:setMinimum(cache.SCROLL_BUY_OFFERS.listMin)
    buyListScroll:setMaximum(#cache.SCROLL_BUY_OFFERS.listPool < 11 and 0 or
                                 math.max(0, cache.SCROLL_BUY_OFFERS.listMax - #cache.SCROLL_BUY_OFFERS.listPool))
    buyListScroll.onValueChange = function(self, value, delta)
        onBuyListValueChange(self, value, delta)
    end

    cache.SCROLL_SELL_OFFERS.listFit = math.floor(mainMarket.sellOffersList:getHeight() / 16) - 1
    cache.SCROLL_SELL_OFFERS.listMin = 0
    cache.SCROLL_SELL_OFFERS.listPool = {}
    cache.SCROLL_SELL_OFFERS.listData = sellOffers or {}
    cache.SCROLL_SELL_OFFERS.lastSelected = 0

    colorCount = 0
    mainMarket.sellOffersList:destroyChildren()

    if sellOffers then
        for i, data in ipairs(sellOffers) do
            if i > cache.SCROLL_SELL_OFFERS.listFit then
                break
            end

            local widget = g_ui.createWidget('MarketOfferWidget', mainMarket.sellOffersList)
            local color = colorCount % 2 == 0 and '#484848' or '#414141'
            local holder = data.holder
            widget:setId(color)
            widget.offerId = i
            widget:setBackgroundColor(color)
            widget.name:setText(short_text(data.holder, 15))
            widget.amount:setText(data.amount)
            widget.endAt:setText(os.date("%Y-%m-%d, %H:%M:%S", data.timestamp))

            local totalPrice = data.price * data.amount
            local unitPrice = data.price
            widget.piecePrice:setText(convertGold(unitPrice))
            widget.totalPrice:setText(convertGold(totalPrice))

            if #holder >= 15 then
                widget.name:setTooltip(data.holder)
            end

            if totalPrice > 99999999 then
                widget.totalPrice:setTooltip(comma_value(totalPrice))
            end

            if unitPrice > 99999999 then
                widget.piecePrice:setTooltip(comma_value(unitPrice))
            end

            local hasMoney = getTotalMoney() >= unitPrice
            widget.piecePrice:setColor(hasMoney and "#c0c0c0" or "#808080")
            widget.totalPrice:setColor(hasMoney and "#c0c0c0" or "#808080")
            widget.name:setColor(hasMoney and "#c0c0c0" or "#808080")
            widget.amount:setColor(hasMoney and "#c0c0c0" or "#808080")
            widget.endAt:setColor(hasMoney and "#c0c0c0" or "#808080")
            colorCount = colorCount + 1
            table.insert(cache.SCROLL_SELL_OFFERS.listPool, widget)
        end
    end

    cache.SCROLL_SELL_OFFERS.listMin = (sellOffers and #sellOffers > 0) and 1 or 0
    cache.SCROLL_SELL_OFFERS.listMax = (sellOffers and #sellOffers or 0) + 1

    local sellListScroll = marketWindow:recursiveGetChildById("sellOffersListScroll")
    sellListScroll:setValue(cache.SCROLL_SELL_OFFERS.listMin)
    sellListScroll:setMinimum(cache.SCROLL_SELL_OFFERS.listMin)
    sellListScroll:setMaximum(#cache.SCROLL_SELL_OFFERS.listPool < 11 and 0 or
                                  math.max(0, cache.SCROLL_SELL_OFFERS.listMax - #cache.SCROLL_SELL_OFFERS.listPool))
    sellListScroll.onValueChange = function(self, value, delta)
        onSellListValueChange(self, value, delta)
    end

    lastItemID = itemID
    lastItemTier = tier
    mainMarket.sellOffersList.onChildFocusChange = function(self, selected, oldFocus)
        onSelectSellOffer(self, selected, oldFocus)
    end
    mainMarket.buyOffersList.onChildFocusChange = function(self, selected, oldFocus)
        onSelectBuyOffer(self, selected, oldFocus)
    end

    onUpdateChildItem(itemID, tier)
    local firstChild = mainMarket.sellOffersList:getChildren()[1]
    if firstChild then
        mainMarket.sellOffersList:focusChild(firstChild)
    end

    firstChild = mainMarket.buyOffersList:getChildren()[1]
    if firstChild then
        mainMarket.buyOffersList:focusChild(firstChild)
    end
end

function onBuyListValueChange(scroll, value, delta)
    local startLabel = math.max(cache.SCROLL_BUY_OFFERS.listMin, value)
    local endLabel = startLabel + #cache.SCROLL_BUY_OFFERS.listPool - 1

    if endLabel > cache.SCROLL_BUY_OFFERS.listMax then
        endLabel = cache.SCROLL_BUY_OFFERS.listMax
        startLabel = endLabel - #cache.SCROLL_BUY_OFFERS.listPool + 1
    end

    for i, widget in ipairs(cache.SCROLL_BUY_OFFERS.listPool) do
        local index = startLabel + i - 1
        local data = cache.SCROLL_BUY_OFFERS.listData[index]

        if data then
            local color = index % 2 == 0 and '#484848' or '#414141'
            local holder = data.holder
            widget:setId(color)
            widget.offerId = index
            widget:setBackgroundColor(color)
            widget.name:setText(short_text(data.holder, 15))
            widget.amount:setText(data.amount)
            widget.endAt:setText(os.date("%Y-%m-%d, %H:%M:%S", data.timestamp))

            if #holder >= 15 then
                widget.name:setTooltip(data.holder)
            end

            local totalPrice = data.price * data.amount
            local unitPrice = data.price
            widget.piecePrice:setText(convertGold(unitPrice))
            widget.totalPrice:setText(convertGold(totalPrice))

            local count = getDepotItemCount(lastItemID, lastItemTier)
            widget.piecePrice:setColor(count > 0 and "#c0c0c0" or "#808080")
            widget.totalPrice:setColor(count > 0 and "#c0c0c0" or "#808080")
            widget.name:setColor(count > 0 and "#c0c0c0" or "#808080")
            widget.amount:setColor(count > 0 and "#c0c0c0" or "#808080")
            widget.endAt:setColor(count > 0 and "#c0c0c0" or "#808080")

            if index == cache.SCROLL_BUY_OFFERS.lastSelected then
                widget:setBackgroundColor('#585858')
                widget.piecePrice:setColor("#f4f4f4")
                widget.totalPrice:setColor("#f4f4f4")
                widget.name:setColor("#f4f4f4")
                widget.amount:setColor("#f4f4f4")
                widget.endAt:setColor("#f4f4f4")
            end
        end
    end
end

function onSellListValueChange(scroll, value, delta)
    local startLabel = math.max(cache.SCROLL_SELL_OFFERS.listMin, value)
    local endLabel = startLabel + #cache.SCROLL_SELL_OFFERS.listPool - 1

    if endLabel > cache.SCROLL_SELL_OFFERS.listMax then
        endLabel = cache.SCROLL_SELL_OFFERS.listMax
        startLabel = endLabel - #cache.SCROLL_SELL_OFFERS.listPool + 1
    end

    for i, widget in ipairs(cache.SCROLL_SELL_OFFERS.listPool) do
        local index = startLabel + i - 1
        local data = cache.SCROLL_SELL_OFFERS.listData[index]

        if data then
            local color = index % 2 == 0 and '#484848' or '#414141'
            local holder = data.holder
            widget:setId(color)
            widget.offerId = index
            widget:setBackgroundColor(color)
            widget.name:setText(short_text(data.holder, 15))
            widget.amount:setText(data.amount)
            widget.endAt:setText(os.date("%Y-%m-%d, %H:%M:%S", data.timestamp))

            local totalPrice = data.price * data.amount
            local unitPrice = data.price
            widget.piecePrice:setText(convertGold(unitPrice))
            widget.totalPrice:setText(convertGold(totalPrice))

            if #holder >= 15 then
                widget.name:setTooltip(data.holder)
            end

            if totalPrice > 99999999 then
                widget.totalPrice:setTooltip(comma_value(totalPrice))
            end

            if unitPrice > 99999999 then
                widget.piecePrice:setTooltip(comma_value(unitPrice))
            end

            local hasMoney = getTotalMoney() >= unitPrice
            widget.piecePrice:setColor(hasMoney and "#c0c0c0" or "#808080")
            widget.totalPrice:setColor(hasMoney and "#c0c0c0" or "#808080")
            widget.name:setColor(hasMoney and "#c0c0c0" or "#808080")
            widget.amount:setColor(hasMoney and "#c0c0c0" or "#808080")
            widget.endAt:setColor(hasMoney and "#c0c0c0" or "#808080")

            if index == cache.SCROLL_SELL_OFFERS.lastSelected then
                widget:setBackgroundColor('#585858')
                widget.piecePrice:setColor("#f4f4f4")
                widget.totalPrice:setColor("#f4f4f4")
                widget.name:setColor("#f4f4f4")
                widget.amount:setColor("#f4f4f4")
                widget.endAt:setColor("#f4f4f4")
            end
        end
    end
end

function onItemListValueChange(scroll, value, delta)
    -- Ensure we have a valid pool
    if #cache.SCROLL_MARKET_ITEMS.listPool == 0 or #cache.SCROLL_MARKET_ITEMS.listData == 0 then
        return
    end

    local startLabel = math.max(1, value)
    local endLabel = startLabel + #cache.SCROLL_MARKET_ITEMS.listPool - 1

    if endLabel > cache.SCROLL_MARKET_ITEMS.listMax then
        endLabel = cache.SCROLL_MARKET_ITEMS.listMax
        startLabel = math.max(1, endLabel - #cache.SCROLL_MARKET_ITEMS.listPool + 1)
    end

    -- Calculate virtual offset for smooth scrolling
    local maxScrollValue = cache.SCROLL_MARKET_ITEMS.listMax - #cache.SCROLL_MARKET_ITEMS.listPool + 1

    if value == 0 or value == 1 then
        cache.SCROLL_MARKET_ITEMS.offset = 0
    elseif value >= maxScrollValue - 1 then
        cache.SCROLL_MARKET_ITEMS.offset = 28
    else
        cache.SCROLL_MARKET_ITEMS.offset = cache.SCROLL_MARKET_ITEMS.offset + ((value % 5) * 2)
        if cache.SCROLL_MARKET_ITEMS.offset > 20 then
            cache.SCROLL_MARKET_ITEMS.offset = 0
        end
    end

    local list = marketWindow:recursiveGetChildById("itemList")
    list:setVirtualOffset({
        x = 0,
        y = cache.SCROLL_MARKET_ITEMS.offset
    })

    for i, widget in ipairs(cache.SCROLL_MARKET_ITEMS.listPool) do
        local index = startLabel + i - 1
        local data = cache.SCROLL_MARKET_ITEMS.listData[index]
        if data and widget.item then

            local isSelected = lastSelectedItem.itemId == data.thingType:getId()
            if data.tier then
                isSelected = lastSelectedItem.itemId == data.thingType:getId() and data.tier == (lastSelectedItem.tier or 0)
            end

            local backgroundColor = isSelected and '#585858' or '#363636'
            widget:setBackgroundColor(backgroundColor)
            if isSelected then
                lastSelectedItem.lastWidget = widget
            end

            local tier = data.tier or sortButtons["tierFilter"] or 0
            local count = getDepotItemCount(data.thingType:getId(), tier)
            widget.item:setItemId(data.thingType:getId())

            widget.name:setTooltip('')
            widget.name:setText(data.marketData.name)
            if widget.name:getText():len() > 15 then
                widget.name:setText(short_text(data.marketData.name, 15))
                widget.name:setTooltip(data.marketData.name)
            end

            widget.item:setItemCount(count)
            widget.item.itemIndex = index -- Store the actual data index, not pool index
            widget.item:setTooltip(tr("%s%s%s%s", comma_value(count), "x", (count > 65000 and "+ " or " "),
                data.marketData.name))

            local itemTier = data.tier and data.tier or tier
            widget.item:getItem():setTier(itemTier)
            ItemsDatabase.setTier(widget.item, itemTier, true)

            -- Apply rarity frame
            ItemsDatabase.setRarityItem(widget.itemBackground, widget.item:getItem())

            if widget.name:getText():len() <= 15 then
                widget.name:setMarginTop(1)
            end

            -- Update opacity based on depot availability
            widget.grayHover:setOpacity(count > 0 and '0.0' or '0.5')
            updateItemCountLabel(widget, count)
        end
    end

    -- Ensure scrollbar range stays correct
    local correctMax = math.max(1, cache.SCROLL_MARKET_ITEMS.listMax - #cache.SCROLL_MARKET_ITEMS.listPool + 1)
    if scroll:getMaximum() ~= correctMax then
        scroll:setMaximum(correctMax)
    end
end

function onSelectChildCategory(widget, selected, keepFilter)
    if isRebuildingCategory then
        return true
    end

    if lastSelectedCategory then
        lastSelectedCategory:setBackgroundColor(lastSelectedCategory.color)
        lastSelectedCategory:setColor('#c0c0c0')
    end

    local itemList = marketWindow:recursiveGetChildById("itemList")
    if not itemList then
        return true
    end

    lastSelectedCategory = selected
    selected:setBackgroundColor('#585858')
    selected:setColor('#f4f4f4')

    isRebuildingCategory = true

    cache.SCROLL_MARKET_ITEMS.listFit = math.floor(itemList:getHeight() / 36) + 1
    cache.SCROLL_MARKET_ITEMS.listMin = 1
    cache.SCROLL_MARKET_ITEMS.listPool = {}
    cache.SCROLL_MARKET_ITEMS.listData = {}

    cache.SCROLL_SELL_OFFERS.lastSelected = 0
    cache.SCROLL_BUY_OFFERS.lastSelected = 0

    itemList:destroyChildren()

    for _, child in ipairs(itemList:getChildren()) do
        child:destroy()
    end

    local clearHands = not lastSelectedCategory or not table.contains(enableCategories, lastSelectedCategory.categoryId)

    lastSelectedItem = {}
    onClearSearch(clearHands)
    onClearMainMarket(true)

    marketWindow.contentPanel.mainMarket.getPotionsButton:setVisible(false)

    if table.contains(enableCategories, selected.categoryId) then
        marketWindow.contentPanel.oneButton:setEnabled(true)
        marketWindow.contentPanel.twoButton:setEnabled(true)
    else
        onClearHandFilter()
    end

    if not keepFilter then
        sortButtons["classFilter"] = -1
        sortButtons["tierFilter"] = 0

        if table.contains(enableClassification, selected.categoryId) then
            marketWindow.contentPanel.classFilter:clearOptions()
            marketWindow.contentPanel.classFilter:addOption("All", nil, true)
            marketWindow.contentPanel.classFilter:addOption("None", nil, true)
            for i = 1, 4 do
                marketWindow.contentPanel.classFilter:addOption("Class " .. i, nil, true)
            end

            marketWindow.contentPanel.tierFilter:clearOptions()
            for i = 0, 10 do
                marketWindow.contentPanel.tierFilter:addOption("Tier " .. i, nil, true)
            end
        else
            marketWindow.contentPanel.classFilter:clearOptions()
            marketWindow.contentPanel.tierFilter:clearOptions()
        end
    end

    marketWindow.contentPanel.selectedItem:setItemId(0)
    itemList.onChildFocusChange = function(self, selected, oldFocus)
        onSelectChildItem(self, selected, oldFocus)
    end

    local tier = sortButtons["tierFilter"] or 0

    if marketItems[selected.categoryId] then
        for i, itemInfo in ipairs(marketItems[selected.categoryId]) do
            if checkSortMarketOptions(itemInfo) and
                not (showLockerOnly and getDepotItemCount(itemInfo.thingType:getId(), tier) == 0) then
                table.insert(cache.SCROLL_MARKET_ITEMS.listData, itemInfo)
            end
        end
    end

    for i, itemInfo in ipairs(cache.SCROLL_MARKET_ITEMS.listData) do
        if #cache.SCROLL_MARKET_ITEMS.listPool >= cache.SCROLL_MARKET_ITEMS.listFit then
            break
        end

        local count = getDepotItemCount(itemInfo.thingType:getId(), tier)

        local widget = g_ui.createWidget('MarketItemList', itemList)

        widget.item:setItemId(itemInfo.thingType:getId())

        widget.name:setText(itemInfo.marketData.name)
        if widget.name:getText():len() > 15 then
            widget.name:setText(short_text(itemInfo.marketData.name, 15))
            widget.name:setTooltip(itemInfo.marketData.name)
        end

        widget:setBackgroundColor('#363636')
        widget.item:setItemCount(count)
        widget.item.itemIndex = i
        widget.item:setTooltip(tr("%s%s%s%s", comma_value(count), "x", (count > 65000 and "+ " or " "),
            itemInfo.marketData.name))

        if tier ~= 0 then
            widget.item:getItem():setTier(tier)
            ItemsDatabase.setTier(widget.item, tier, true)
        end

        -- Apply rarity frame
        ItemsDatabase.setRarityItem(widget.itemBackground, widget.item:getItem())

        if widget.name:getText():len() <= 15 then
            widget.name:setMarginTop(1)
        end

        widget.grayHover:setOpacity(count > 0 and '0.0' or '0.5')
        updateItemCountLabel(widget, count)

        table.insert(cache.SCROLL_MARKET_ITEMS.listPool, widget)
    end

    cache.SCROLL_MARKET_ITEMS.listMin = #cache.SCROLL_MARKET_ITEMS.listData > 0 and 1 or 0
    cache.SCROLL_MARKET_ITEMS.listMax = #cache.SCROLL_MARKET_ITEMS.listData

    local itemListScroll = marketWindow:recursiveGetChildById("itemListScroll")
    itemListScroll:setValue(cache.SCROLL_MARKET_ITEMS.listMin)
    itemListScroll:setMinimum(cache.SCROLL_MARKET_ITEMS.listMin)
    itemListScroll:setMaximum(math.max(cache.SCROLL_MARKET_ITEMS.listMin,
        cache.SCROLL_MARKET_ITEMS.listMax - #cache.SCROLL_MARKET_ITEMS.listPool + 1))
    itemListScroll.onValueChange = function(self, value, delta)
        onItemListValueChange(self, value, delta)
    end

    itemList:setVirtualOffset({
        x = 0,
        y = 0
    })

    if selected.categoryId == 10 then
        marketWindow.contentPanel.mainMarket.getPotionsButton:setVisible(true)
    end

    isRebuildingCategory = false

    -- Force scrollbar range after UI initialization
    scheduleEvent(function()
        local scroll = marketWindow:recursiveGetChildById("itemListScroll")
        if scroll and #cache.SCROLL_MARKET_ITEMS.listData > 0 then
            local correctMin = 1
            local correctMax = math.max(1, cache.SCROLL_MARKET_ITEMS.listMax - #cache.SCROLL_MARKET_ITEMS.listPool + 1)
            scroll:setMinimum(correctMin)
            scroll:setMaximum(correctMax)
        end
    end, 50)
end

function onUpdateChildItem(itemID, tier)
    for _, widget in pairs(marketWindow.contentPanel.itemList:getChildren()) do
        if widget.item:getItem():getId() == itemID and widget.item:getItem():getTier() == tier then
            local count = itemID == 22118 and getTransferableTibiaCoins() or getDepotItemCount(itemID, tier)

            if lastSelectedCategory then
                local itemInfo = marketItems[lastSelectedCategory.categoryId][widget.item.itemIndex]
                widget.item:setTooltip(tr("%s%s%s%s", comma_value(count), "x", (count > 65000 and "+ " or " "),
                    itemInfo.marketData.name))
            end

            widget.item:setItemCount(count)

            widget.grayHover:setOpacity(count > 0 and '0.0' or '0.5')
            updateItemCountLabel(widget, count)
            break
        end
    end
    local firstChild = mainMarket.sellOffersList:getChildren()[1]
    if firstChild then
        mainMarket.sellOffersList:onChildFocusChange(firstChild, nil, KeyboardFocusReason)
    end

    firstChild = mainMarket.buyOffersList:getChildren()[1]
    if firstChild then
        mainMarket.buyOffersList:onChildFocusChange(firstChild, nil, KeyboardFocusReason)
    end
end

function onSelectChildItem(widget, selected, oldFocus)
    if not selected then
        return
    end

    if oldFocus then
        oldFocus:setBackgroundColor('#363636')
    end

    if lastSelectedItem.lastWidget then
        lastSelectedItem.lastWidget:setBackgroundColor('#363636')
    end

    selected:setBackgroundColor('#585858')
    local itemID = selected.item:getItemId()
    local itemTier = selected.item:getItem():getTier()

    if lastSelectedItem.itemId == itemID and (lastSelectedItem.tier or 0) == itemTier then
        return true
    end

    marketWindow.contentPanel.selectedItem:setItemId(itemID)
    marketWindow.contentPanel.selectedItem:getItem():setTier(itemTier)
    marketWindow.contentPanel.selectedItem:setItemCount(getDepotItemCount(itemID, itemTier))

    lastSelectedItem = {
        itemId = itemID,
        tier = itemTier,
        lastWidget = widget
    }
    updateCreateCount(nil, 0)
    onClearMainMarket(false)

    marketOffersBuy = {}
    marketOffersSell = {}

    sendMarketAction(3, itemID, selected.item:getItem():getTier())
end

function onClearMainMarket(cleanList)
    buyOffers = {}
    sellOffers = {}
    MarketOwnOffers.mySellOffers = {}
    MarketOwnOffers.myBuyOffers = {}

    lastItemID = 0
    lastItemTier = 0
    mainMarket.sellAcceptButton:setEnabled(false)
    mainMarket.buyAcceptButton:setEnabled(false)
    mainMarket.sellOffersList:destroyChildren()
    mainMarket.buyOffersList:destroyChildren()
    mainMarket.amountSellScrollBar:setRange(0, 0)
    mainMarket.amountBuyScrollBar:setRange(0, 0)
    mainMarket.piecePriceCreate:clearText()

    marketWindow.contentPanel.detailsMarket.detailsList:destroyChildren()
    marketWindow.contentPanel.detailsMarket.statisticsList:destroyChildren()

    if cleanList then
        updateSellCount(nil, 0)
        updateBuyCount(nil, 0)
        marketWindow.contentPanel.selectedItem:setItemId(0)
        marketWindow.contentPanel.itemList:destroyChildren()
    end

    cache.SCROLL_BUY_OFFERS.listMin = 0
    cache.SCROLL_BUY_OFFERS.listMax = 0
    cache.SCROLL_BUY_OFFERS.listFit = 0
    cache.SCROLL_BUY_OFFERS.listPool = {}
    cache.SCROLL_BUY_OFFERS.listData = {}
    cache.SCROLL_BUY_OFFERS.lastSelected = 0

    cache.SCROLL_SELL_OFFERS.listMin = 0
    cache.SCROLL_SELL_OFFERS.listMax = 0
    cache.SCROLL_SELL_OFFERS.listFit = 0
    cache.SCROLL_SELL_OFFERS.listPool = {}
    cache.SCROLL_SELL_OFFERS.listData = {}
    cache.SCROLL_SELL_OFFERS.lastSelected = 0

    local buyListScroll = marketWindow:recursiveGetChildById("buyOffersListScroll")
    buyListScroll.onValueChange = nil
    buyListScroll:setValue(0)
    buyListScroll:setMinimum(0)
    buyListScroll:setMaximum(0)

    local sellListScroll = marketWindow:recursiveGetChildById("sellOffersListScroll")
    sellListScroll.onValueChange = nil
    sellListScroll:setValue(0)
    sellListScroll:setMinimum(0)
    sellListScroll:setMaximum(0)

    mainMarket.totalValue:setText(0)
    mainMarket.totalSellValue:setText(0)

    mainMarket.grossAmount:setText(0)
    mainMarket.grossAmount.value = 0
end

function toggleShowLockerOnly(widget, checked)
    showLockerOnly = checked
    if not lastSelectedCategory then
        if #marketWindow.contentPanel.searchText:getText() > 0 then
            onSearchItem(marketWindow.contentPanel.searchText)
        end
        return true
    end

    onSelectChildCategory(nil, lastSelectedCategory, true)
end

function onSelectSellOffer(widget, selected, oldFocus)
    if not selected then
        return
    end

    local money = getTotalMoney()
    if oldFocus then
        local offer = sellOffers[cache.SCROLL_SELL_OFFERS.lastSelected]
        local offerPrice = offer and offer.price or 0
        local color = money >= offerPrice and "#c0c0c0" or "#808080"
        oldFocus:setBackgroundColor(oldFocus:getId())
        oldFocus.piecePrice:setColor(color)
        oldFocus.totalPrice:setColor(color)
        oldFocus.name:setColor(color)
        oldFocus.amount:setColor(color)
        oldFocus.endAt:setColor(color)
    end

    selected:setBackgroundColor('#585858')
    selected.piecePrice:setColor("#f4f4f4")
    selected.totalPrice:setColor("#f4f4f4")
    selected.name:setColor("#f4f4f4")
    selected.amount:setColor("#f4f4f4")
    selected.endAt:setColor("#f4f4f4")
    cache.SCROLL_SELL_OFFERS.lastSelected = selected.offerId

    local currentOffer = sellOffers[cache.SCROLL_SELL_OFFERS.lastSelected]
    if money < currentOffer.price then
        mainMarket.sellAcceptButton:setEnabled(false)
        updateSellCount(nil, 0)
        mainMarket.amountSellScrollBar:setRange(0, 0)
        return
    end

    local maxValue = math.min(currentOffer.amount, math.floor(money / currentOffer.price))

    mainMarket.amountSellScrollBar:setRange(1, maxValue)
    mainMarket.amountSellScrollBar:setValue(1)
    mainMarket.amountSellScrollBar:setIncrementStep(1)
    mainMarket.totalValue:setText(comma_value(currentOffer.price))
    mainMarket.sellAcceptButton:setEnabled(true)

    local startValue = 1
    if not table.empty(lastSelectedItem) and lastSelectedItem.itemId == 22118 then
        local sellCount = math.floor(money / (currentOffer.price * 25))
        if sellCount > 0 then
            mainMarket.amountSellScrollBar:setRange(25, math.min(currentOffer.amount, sellCount * 25))
            mainMarket.amountSellScrollBar:setValue(25)
            mainMarket.sellAcceptButton:setEnabled(true)
            mainMarket.amountSellScrollBar:setStep(25)
            mainMarket.amountSellScrollBar:setIncrementStep(25)
            startValue = 25
        else
            mainMarket.amountSellScrollBar:setRange(0, 0)
            mainMarket.amountSellScrollBar:setValue(0)
            mainMarket.sellAcceptButton:setEnabled(false)
            startValue = 0
        end
    end

    updateSellCount(nil, startValue)
    local sellListScroll = marketWindow:recursiveGetChildById("sellOffersListScroll")
    if cache.SCROLL_SELL_OFFERS.listFit > 11 then
        onSellListValueChange(sellListScroll, sellListScroll:getValue(), 0)
    end
end

function onSelectBuyOffer(widget, selected, oldFocus)
    if not selected or table.empty(lastSelectedItem) then
        return
    end

    local count = getDepotItemCount(lastItemID, lastItemTier)
    if oldFocus then
        local color = count > 0 and "#c0c0c0" or "#808080"
        oldFocus:setBackgroundColor(oldFocus:getId())
        oldFocus.piecePrice:setColor(color)
        oldFocus.totalPrice:setColor(color)
        oldFocus.name:setColor(color)
        oldFocus.amount:setColor(color)
        oldFocus.endAt:setColor(color)
    end

    selected:setBackgroundColor('#585858')
    selected.piecePrice:setColor("#f4f4f4")
    selected.totalPrice:setColor("#f4f4f4")
    selected.name:setColor("#f4f4f4")
    selected.amount:setColor("#f4f4f4")
    selected.endAt:setColor("#f4f4f4")
    cache.SCROLL_BUY_OFFERS.lastSelected = selected.offerId

    if count == 0 then
        mainMarket.buyAcceptButton:setEnabled(false)
        mainMarket.amountBuyScrollBar:setRange(0, 0)
        updateBuyCount(nil, 0)
        return
    end

    local currentOffer = buyOffers[cache.SCROLL_BUY_OFFERS.lastSelected]

    mainMarket.amountBuyScrollBar:setRange(1, math.min(count, currentOffer.amount))
    mainMarket.amountBuyScrollBar:setValue(lastSelectedItem.itemId == 22118 and 25 or 1)
    mainMarket.amountBuyScrollBar:setIncrementStep(1)
    mainMarket.totalSellValue:setText(comma_value(currentOffer.price))
    mainMarket.buyAcceptButton:setEnabled(true)

    local steps = getCoinStepValue(lastSelectedItem.itemId)
    mainMarket.amountBuyScrollBar:setStep(steps)

    if lastSelectedItem.itemId == 22118 then
        local startValue = 0
        local coinBalance = getTransferableTibiaCoins()
        local buyCount = math.floor(coinBalance / 25)
        if buyCount > 0 then
            mainMarket.amountBuyScrollBar:setRange(25, math.min(currentOffer.amount, buyCount * 25))
            mainMarket.amountBuyScrollBar:setValue(25)
            mainMarket.buyAcceptButton:setEnabled(true)
            mainMarket.amountBuyScrollBar:setStep(25)
            mainMarket.amountBuyScrollBar:setIncrementStep(25)
            startValue = 25
        else
            mainMarket.amountBuyScrollBar:setRange(0, 0)
            mainMarket.amountBuyScrollBar:setValue(0)
            mainMarket.buyAcceptButton:setEnabled(false)
        end

        updateBuyCount(nil, startValue)
    end

    local buyListScroll = marketWindow:recursiveGetChildById("buyOffersListScroll")
    if cache.SCROLL_BUY_OFFERS.listFit > 11 then
        onBuyListValueChange(buyListScroll, buyListScroll:getValue(), 0)
    end
end

function updateSellCount(widget, value)
    if table.empty(lastSelectedItem) then
        return
    end

    if widget and widget:getIncrementValue() > 1 then
        value = math.cround(value, widget:getIncrementValue())
    end

    if cache.SCROLL_SELL_OFFERS.lastSelected == 0 then
        mainMarket.amountSell:setText(value)
        mainMarket.totalValue:setText(value)
        return
    end

    local steps = getCoinStepValue(lastSelectedItem.itemId)
    mainMarket.amountSellScrollBar:setStep(steps)

    local currentOffer = sellOffers[cache.SCROLL_SELL_OFFERS.lastSelected]
    if currentOffer then
        mainMarket.amountSell:setText(value)
        mainMarket.totalValue:setText(comma_value(currentOffer.price * value))
    end
end

function updateBuyCount(widget, value)
    if widget and widget:getIncrementValue() > 1 then
        value = math.cround(value, widget:getIncrementValue())
    end

    if cache.SCROLL_BUY_OFFERS.lastSelected == 0 then
        mainMarket.amountBuy:setText(value)
        mainMarket.totalSellValue:setText(convertGold(value))
        return
    end

    local currentOffer = buyOffers[cache.SCROLL_BUY_OFFERS.lastSelected]
    if currentOffer then
        mainMarket.amountBuy:setText(value)
        mainMarket.totalSellValue:setText(convertGold(currentOffer.price * value))
    end
end

function onAcceptSellOffer()
    if cache.SCROLL_SELL_OFFERS.lastSelected == 0 then return end
    local currentOffer = sellOffers[cache.SCROLL_SELL_OFFERS.lastSelected]
    if not currentOffer then return end

    local amount = mainMarket.amountSellScrollBar:getValue()
    if not amount or amount <= 0 then
        amount = tonumber(mainMarket.amountSell:getText()) or 1
    end
    if amount <= 0 then return end

    sendMarketAcceptOffer(currentOffer.timestamp, currentOffer.counter, amount)
    
    scheduleEvent(function()
        if lastItemID and lastItemID > 0 then sendMarketAction(3, lastItemID, lastItemTier) end
        sendMarketAction(2)
        sendMarketEnter()
    end, 500)
end

function onAcceptBuyOffer()
    if cache.SCROLL_BUY_OFFERS.lastSelected == 0 then return end
    local currentOffer = buyOffers[cache.SCROLL_BUY_OFFERS.lastSelected]
    if not currentOffer then return end

    local player = g_game.getLocalPlayer()
    if player and currentOffer.holder ~= "Anonymous" and currentOffer.holder == player:getName() then
        displayInfoBox("Error", "You cannot accept your own offer.")
        return
    end

    local amount = mainMarket.amountBuyScrollBar:getValue()
    if not amount or amount <= 0 then
        amount = tonumber(mainMarket.amountBuy:getText()) or 1
    end
    if amount <= 0 then return end

    sendMarketAcceptOffer(currentOffer.timestamp, currentOffer.counter, amount)
    
    scheduleEvent(function()
        if lastItemID and lastItemID > 0 then sendMarketAction(3, lastItemID, lastItemTier) end
        sendMarketAction(2)
        sendMarketEnter()
    end, 500)
end

function updateCreateCount(widget, value)
    if widget and widget:getIncrementValue() > 1 then
        value = math.cround(value, widget:getIncrementValue())
    end

    local text = "Amount: " .. value
    if not table.empty(lastSelectedItem) and currentActionType == 1 then
        local count = lastSelectedItem.itemId == 22118 and getTransferableTibiaCoins() or
                          getDepotItemCount(lastSelectedItem.itemId, lastSelectedItem.tier or 0)
        text = text .. " / " .. count
    end
    mainMarket.createOfferAmount:setText(text)

    -- Revalidate price when amount changes to catch overflow conditions
    if #mainMarket.piecePriceCreate:getText() > 0 then
        onPiecePriceEdit(mainMarket.piecePriceCreate)
    else
        mainMarket.grossAmount:setText("0")
        mainMarket.grossAmount.value = 0
        mainMarket.profitAmount:setText("0")
        mainMarket.feeAmount:setText("0")
    end
end

function onPiecePriceEdit(widget)
    if table.empty(lastSelectedItem) then
        return
    end

    if #widget:getText() == 0 then
        mainMarket.grossAmount.value = 0
        mainMarket.profitAmount:setText(0)
        mainMarket.feeAmount:setText(0)
        mainMarket.createButton:setEnabled(false)
        mainMarket.amountCreateScrollBar:setIncrementStep(25)
        mainMarket.amountCreateScrollBar:setRange(0, 0)
        return
    end

    local currentText = widget:getText():gsub("[^%d]", "")
    widget:setText(currentText)

    if #currentText > 12 then
        currentText = currentText:sub(1, -2)
        widget:setText(currentText)
    end

    local isTibiaCoin = lastSelectedItem.itemId == 22118
    local numericValue = tonumber(currentText)
    if not numericValue then
        return true
    end

    if numericValue >= 999999999999 then
        currentText = "999999999999"
        widget:setText(currentText)
    end

    local amount = mainMarket.amountCreateScrollBar:getValue()
    if mainMarket.amountCreateScrollBar:getIncrementValue() > 1 then
        amount = math.cround(amount, mainMarket.amountCreateScrollBar:getIncrementValue())
    end

    local fee = math.ceil((numericValue / 50) * amount)
    if fee < 20 then
        fee = 20
    elseif fee > 1000000 then
        fee = 1000000
    end

    local thing = g_things.getThingType(lastSelectedItem.itemId, ThingCategoryItem)
    local stackable = thing:isStackable()
    local maxCount = stackable and 64000 or 2000

    local maxValue = 999999999999
    if not isTibiaCoin and numericValue * amount >= maxValue then
        local newAmount = math.floor(maxValue / numericValue)
        amount = newAmount
        maxCount = newAmount
        mainMarket.amountCreateScrollBar:setValue(amount)
    end

    local steps = getCoinStepValue(lastSelectedItem.itemId)
    mainMarket.amountCreateScrollBar:setIncrementStep(1)
    if isTibiaCoin then
        steps = 25
        mainMarket.amountCreateScrollBar:setIncrementStep(25)
    end

    mainMarket.amountCreateScrollBar:setStep(steps)

    if currentActionType == 0 then
        -- Check for safe multiplication before calculating total
        local maxSafeValue = 9007199254740992 -- 2^53, Lua's safe integer limit
        local grossProfit = 0

        if amount > 0 and numericValue > maxSafeValue / amount then
            -- Overflow would occur - disable create button and show warning
            mainMarket.grossAmount:setText("TOO LARGE")
            mainMarket.grossAmount.value = numericValue
            mainMarket.profitAmount:setText("TOO LARGE")
            mainMarket.createButton:setEnabled(false)
            mainMarket.feeAmount:setText(convertGold(fee))
            return
        end

        grossProfit = numericValue * amount
        mainMarket.grossAmount:setText(convertGold(grossProfit, true))
        mainMarket.grossAmount.value = numericValue
        mainMarket.profitAmount:setText(convertGold(grossProfit + fee, true))
        mainMarket.createButton:setEnabled(true)
        mainMarket.feeAmount:setText(convertGold(fee))

        local balance = getTotalMoney()
        local barCount = 0
        if isTibiaCoin then
            barCount = math.floor(balance / (numericValue * 25))
            if mainMarket.amountCreateScrollBar:getValue() <= 1 then
                mainMarket.amountCreateScrollBar:setValue(25)
                mainMarket.amountCreateScrollBar:setStep(25)
                mainMarket.amountCreateScrollBar:setIncrementStep(25)
            end

            if barCount > 0 then
                mainMarket.amountCreateScrollBar:setRange(25, barCount * 25)
            else
                mainMarket.amountCreateScrollBar:setRange(0, 0)
            end
        else
            if getTotalMoney() >= numericValue then
                barCount = math.min(maxCount, getTotalMoney() / numericValue)
            end
            if barCount > 0 then
                mainMarket.amountCreateScrollBar:setRange(1, barCount)
            else
                mainMarket.amountCreateScrollBar:setRange(0, 0)
            end
        end
    else
        local itemCount = isTibiaCoin and getTransferableTibiaCoins() or
                              getDepotItemCount(lastSelectedItem.itemId, lastSelectedItem.tier or 0)
        if itemCount > 0 then
            if isTibiaCoin and itemCount < 25 then
                mainMarket.amountCreateScrollBar:setValue(0)
                mainMarket.amountCreateScrollBar:setStep(25)
                mainMarket.amountCreateScrollBar:setIncrementStep(25)
            else
                mainMarket.amountCreateScrollBar:setRange((isTibiaCoin and 25 or 1), math.min(maxCount, itemCount))
                mainMarket.createButton:setEnabled(true)
            end
        else
            mainMarket.amountCreateScrollBar:setRange(0, 0)
        end

        -- Check for safe multiplication before calculating total
        local maxSafeValue = 9007199254740992 -- 2^53, Lua's safe integer limit
        local grossProfit = 0

        if amount > 0 and numericValue > maxSafeValue / amount then
            -- Overflow would occur - disable create button and show warning
            mainMarket.grossAmount:setText("TOO LARGE")
            mainMarket.grossAmount.value = numericValue
            mainMarket.profitAmount:setText("TOO LARGE")
            mainMarket.createButton:setEnabled(false)
            mainMarket.feeAmount:setText(convertGold(fee))
            return
        end

        grossProfit = numericValue * amount
        mainMarket.grossAmount:setText(convertGold(grossProfit, true))
        mainMarket.grossAmount.value = numericValue
        mainMarket.profitAmount:setText(convertGold(grossProfit - fee, true))
        mainMarket.feeAmount:setText(convertGold(fee))
    end
end

function changeOfferType(widget, primary)
    if widget:isChecked() then
        return
    end

    if primary then
        widget:setChecked(true)
        mainMarket.createOfferBuy:setChecked(false)
        currentActionType = 1
        mainMarket.grossProfit:setText("Gross Profit:")
        mainMarket.profitLabel:setText("Total Profit:")
    else
        widget:setChecked(true)
        mainMarket.createOfferSell:setChecked(false)
        currentActionType = 0
        mainMarket.grossProfit:setText("Price:")
        mainMarket.profitLabel:setText("Total Price:")
    end

    mainMarket.piecePriceCreate:clearText()
    updateCreateCount(nil, mainMarket.amountCreateScrollBar:getValue())
end

function createMarketOffer()
    if table.empty(lastSelectedItem) then
        displayInfoBox("Error", "No item selected.")
        return
    end

    local amount = mainMarket.amountCreateScrollBar:getValue()
    local piecePrice = tonumber(mainMarket.grossAmount.value)

    if not amount or not piecePrice then
        displayInfoBox("Error", "Invalid amount or price.")
        return
    end

    if amount <= 0 or piecePrice <= 0 then
        displayInfoBox("Error", "Amount and price must be greater than zero.")
        return
    end

    -- For buy offers, check if player has enough money for the total order value + fee
    if currentActionType == 0 then
        -- Check for potential overflow before multiplication (Lua safe integer limit is 2^53)
        local maxSafeValue = 9007199254740992 -- 2^53
        if piecePrice > maxSafeValue / amount then
            -- Overflow would occur, reject the offer
            displayInfoBox("Error", "Total order value is too large. Please reduce the amount or piece price.")
            return
        end

        local totalOrderValue = piecePrice * amount

        -- Calculate the fee (same formula as onPiecePriceEdit)
        local fee = math.ceil((piecePrice / 50) * amount)
        if fee < 20 then
            fee = 20
        elseif fee > 1000000 then
            fee = 1000000
        end

        local totalCost = totalOrderValue + fee
        if getTotalMoney() < totalCost then
            displayInfoBox("Error", "Insufficient gold. You need " .. comma_value(totalCost) ..
                " gold to create this buy offer.")
            return
        end
    else
        -- For sell offers, check if player has enough items
        local itemCount = lastSelectedItem.itemId == 22118 and getTransferableTibiaCoins() or
                              getDepotItemCount(lastSelectedItem.itemId, lastSelectedItem.tier or 0)
        if itemCount < amount then
            displayInfoBox("Error",
                "Insufficient items in depot. You have " .. itemCount .. " but need " .. amount .. ".")
            return
        end
    end

    local refreshItemId = lastSelectedItem.itemId
    local refreshItemTier = lastSelectedItem.tier or 0

    mainMarket.amountCreateScrollBar:setRange(0, 0)
    mainMarket.createButton:setEnabled(false)
    mainMarket.amountCreateScrollBar:setValue(0)
    mainMarket.amountCreateScrollBar:setIncrementStep(1)
    mainMarket.grossAmount:setText("0")
    mainMarket.grossAmount.value = 0
    mainMarket.profitAmount:setText("0")
    mainMarket.feeAmount:setText("0")
    mainMarket.piecePriceCreate:clearText()

    lastItemID = 0
    lastItemTier = 0

    sendMarketCreateOffer(currentActionType, refreshItemId, refreshItemTier, amount, piecePrice,
        mainMarket.anonymous:isChecked())

    scheduleEvent(function()
        if refreshItemId and refreshItemId > 0 then
            marketOffersBuy = {}
            marketOffersSell = {}
            sendMarketAction(3, refreshItemId, refreshItemTier)
        end
        marketMyOffersBuy = {}
        marketMyOffersSell = {}
        sendMarketAction(2)
        sendMarketEnter()
    end, 500)
end

function onSearchItem(textField)
    if isSearching then
        return
    end
    isSearching = true

    lastSelectedItem = {}
    if #textField:getText() == 0 then
        onClearSearch()
        isSearching = false
        return
    end

    if lastSelectedCategory then
        local colourCount = 0
        for i, pair in ipairs(categoryList) do
            local colour = colourCount % 2 == 0 and '#484848' or '#414141'
            if pair[2] == lastSelectedCategory:getText() then
                lastSelectedCategory:setBackgroundColor(colour)
                lastSelectedCategory:setColor('#c0c0c0')
            end
            colourCount = colourCount + 1
        end
        lastSelectedCategory = nil
    end

    local itemList = marketWindow:recursiveGetChildById("itemList")
    if not itemList then
        isSearching = false
        return true
    end

    itemList:setVirtualOffset({
        x = 0,
        y = 0
    })

    cache.SCROLL_MARKET_ITEMS.listFit = math.floor(itemList:getHeight() / 36) + 1
    cache.SCROLL_MARKET_ITEMS.listMin = 0
    cache.SCROLL_MARKET_ITEMS.listPool = {}
    cache.SCROLL_MARKET_ITEMS.listData = {}

    itemList:destroyChildren()

    for _, child in ipairs(itemList:getChildren()) do
        child:destroy()
    end

    onClearMainMarket(true)

    marketWindow.contentPanel.mainMarket.getPotionsButton:setVisible(false)
    marketWindow.contentPanel.selectedItem:setItemId(0)

    itemList.onChildFocusChange = function(self, selected, oldFocus)
        onSelectChildItem(self, selected, oldFocus)
    end

    if sortButtons["classFilter"] == -1 then
        marketWindow.contentPanel.classFilter:clearOptions()
        marketWindow.contentPanel.classFilter:addOption("All", nil, true)
        marketWindow.contentPanel.classFilter:addOption("None", nil, true)
        for i = 1, 4 do
            marketWindow.contentPanel.classFilter:addOption("Class " .. i, nil, true)
        end
    end

    if sortButtons["tierFilter"] == 0 then
        marketWindow.contentPanel.tierFilter:clearOptions()
        for i = 0, 10 do
            marketWindow.contentPanel.tierFilter:addOption("Tier " .. i, nil, true)
        end
    end

    local tier = sortButtons["tierFilter"] or 0
    -- Search in all categories from 1 to 31 (includes Soul Cores)
    for c = 1, 31 do
        local marketItem = marketItems[c]
        if marketItem then
            for _, data in ipairs(marketItem) do
                if checkSortMarketOptions(data) and
                    not (showLockerOnly and getDepotItemCount(data.thingType:getId(), tier) == 0) then
                    if matchText(data.marketData.name, textField:getText()) then
                        table.insert(cache.SCROLL_MARKET_ITEMS.listData, data)
                    end
                end
            end
        end
    end

    for i, itemInfo in ipairs(cache.SCROLL_MARKET_ITEMS.listData) do
        if #cache.SCROLL_MARKET_ITEMS.listPool >= cache.SCROLL_MARKET_ITEMS.listFit then
            break
        end

        local count = getDepotItemCount(itemInfo.thingType:getId(), tier)

        local widget = g_ui.createWidget('MarketItemList', itemList)

        widget.item:setItemId(itemInfo.thingType:getId())

        widget.name:setText(itemInfo.marketData.name)
        if widget.name:getText():len() > 15 then
            widget.name:setText(short_text(itemInfo.marketData.name, 15))
            widget.name:setTooltip(itemInfo.marketData.name)
        end

        widget:setBackgroundColor('#363636')
        widget.item:setItemCount(count)
        widget.item.itemIndex = i -- Store item index as property
        widget.item:setTooltip(tr("%s%s%s%s", comma_value(count), "x", (count > 65000 and "+ " or " "),
            itemInfo.marketData.name))

        if tier ~= 0 then
            widget.item:getItem():setTier(tier)
            ItemsDatabase.setTier(widget.item, tier, true)
        end

        -- Apply rarity frame
        ItemsDatabase.setRarityItem(widget.itemBackground, widget.item:getItem())

        if widget.name:getText():len() <= 15 then
            widget.name:setMarginTop(1)
        end

        -- Update opacity based on depot availability
        widget.grayHover:setOpacity(count > 0 and '0.0' or '0.5')
        updateItemCountLabel(widget, count)

        table.insert(cache.SCROLL_MARKET_ITEMS.listPool, widget)
    end

    cache.SCROLL_MARKET_ITEMS.listMin = #cache.SCROLL_MARKET_ITEMS.listData > 0 and 1 or 0
    cache.SCROLL_MARKET_ITEMS.listMax = #cache.SCROLL_MARKET_ITEMS.listData

    local sellScrollbar = marketWindow:recursiveGetChildById("itemListScroll")
    sellScrollbar:setValue(cache.SCROLL_MARKET_ITEMS.listMin)
    sellScrollbar:setMinimum(cache.SCROLL_MARKET_ITEMS.listMin)
    sellScrollbar:setMaximum(math.max(cache.SCROLL_MARKET_ITEMS.listMin,
        cache.SCROLL_MARKET_ITEMS.listMax - #cache.SCROLL_MARKET_ITEMS.listPool + 1))

    sellScrollbar.onValueChange = function(self, value, delta)
        onItemListValueChange(self, value, delta)
    end
    itemList:setVirtualOffset({
        x = 0,
        y = 0
    })

    isSearching = false
end

function onShowRedirect(item, preferredTier)
    lastSelectedItem = {}

    if lastSelectedCategory then
        local colourCount = 0
        for i, pair in ipairs(categoryList) do
            local colour = colourCount % 2 == 0 and '#484848' or '#414141'
            if pair[2] == lastSelectedCategory:getText() then
                lastSelectedCategory:setBackgroundColor(colour)
                lastSelectedCategory:setColor('#c0c0c0')
            end
            colourCount = colourCount + 1
        end
        lastSelectedCategory = nil
    end

    local itemList = marketWindow:recursiveGetChildById("itemList")
    if not itemList then
        return true
    end

    itemList:setVirtualOffset({
        x = 0,
        y = 0
    })

    cache.SCROLL_MARKET_ITEMS.listFit = math.floor(itemList:getHeight() / 36) + 1
    cache.SCROLL_MARKET_ITEMS.listMin = 0
    cache.SCROLL_MARKET_ITEMS.listPool = {}
    cache.SCROLL_MARKET_ITEMS.listData = {}

    itemList:destroyChildren()

    for _, child in ipairs(itemList:getChildren()) do
        child:destroy()
    end

    onClearMainMarket(true)

    marketWindow.contentPanel.mainMarket.getPotionsButton:setVisible(false)
    marketWindow.contentPanel.selectedItem:setItemId(0)

    itemList.onChildFocusChange = function(self, selected, oldFocus)
        onSelectChildItem(self, selected, oldFocus)
    end

    if sortButtons["classFilter"] == -1 then
        marketWindow.contentPanel.classFilter:clearOptions()
        marketWindow.contentPanel.classFilter:addOption("All", nil, true)
        marketWindow.contentPanel.classFilter:addOption("None", nil, true)
        for i = 1, 4 do
            marketWindow.contentPanel.classFilter:addOption("Class " .. i, nil, true)
        end
    end

    if sortButtons["tierFilter"] == 0 then
        marketWindow.contentPanel.tierFilter:clearOptions()
    end

    local itemFound = false
    for _, marketItem in pairs(marketItems) do
        if marketItem and not itemFound then
            for _, data in ipairs(marketItem) do
                if item:getId() == data.thingType:getId() then
                    local tierCount = getMarketItemClassification(data)
                    if tierCount == 4 then
                        tierCount = 10
                    end

                    for i = 0, math.max(tierCount, preferredTier or 0) do
                        local tableCopy = table.copy(data)
                        tableCopy.tier = i
                        table.insert(cache.SCROLL_MARKET_ITEMS.listData, tableCopy)
                    end

                    itemFound = true
                    break
                end
            end
        end
    end

    for i, itemInfo in ipairs(cache.SCROLL_MARKET_ITEMS.listData) do
        if #cache.SCROLL_MARKET_ITEMS.listPool >= cache.SCROLL_MARKET_ITEMS.listFit then
            break
        end

        local count = getDepotItemCount(itemInfo.thingType:getId(), itemInfo.tier or 0)

        local widget = g_ui.createWidget('MarketItemList', itemList)

        widget.item:setItemId(itemInfo.thingType:getId())

        widget.name:setText(itemInfo.marketData.name)
        if widget.name:getText():len() > 15 then
            widget.name:setText(short_text(itemInfo.marketData.name, 15))
            widget.name:setTooltip(itemInfo.marketData.name)
        end

        widget:setBackgroundColor('#363636')
        widget.item:setItemCount(count)
        widget.item.itemIndex = i
        widget.item:setTooltip(tr("%s%s%s%s", comma_value(count), "x", (count > 65000 and "+ " or " "),
            itemInfo.marketData.name))

        local itemTier = itemInfo.tier or 0
        widget.item:getItem():setTier(itemTier)
        ItemsDatabase.setTier(widget.item, itemTier, true)

        -- Apply rarity frame
        ItemsDatabase.setRarityItem(widget.itemBackground, widget.item:getItem())

        if widget.name:getText():len() <= 15 then
            widget.name:setMarginTop(1)
        end

        widget.grayHover:setOpacity(count > 0 and '0.0' or '0.5')
        updateItemCountLabel(widget, count)

        table.insert(cache.SCROLL_MARKET_ITEMS.listPool, widget)
    end

    cache.SCROLL_MARKET_ITEMS.listMin = #cache.SCROLL_MARKET_ITEMS.listData > 0 and 1 or 0
    cache.SCROLL_MARKET_ITEMS.listMax = #cache.SCROLL_MARKET_ITEMS.listData

    local sellScrollbar = marketWindow:recursiveGetChildById("itemListScroll")
    sellScrollbar:setValue(cache.SCROLL_MARKET_ITEMS.listMin)
    sellScrollbar:setMinimum(cache.SCROLL_MARKET_ITEMS.listMin)
    sellScrollbar:setMaximum(math.max(cache.SCROLL_MARKET_ITEMS.listMin,
        cache.SCROLL_MARKET_ITEMS.listMax - #cache.SCROLL_MARKET_ITEMS.listPool + 1))

    sellScrollbar.onValueChange = function(self, value, delta)
        onItemListValueChange(self, value, delta)
    end
    itemList:setVirtualOffset({
        x = 0,
        y = 0
    })

    local pool = cache.SCROLL_MARKET_ITEMS.listPool
    local target = (preferredTier or 0) + 1
    if target > #pool and #pool > 0 then
        sellScrollbar:setValue(target - #pool + 1)
        target = #pool
    end
    local selected = pool[target] or itemList:getFirstChild()
    if selected then
        itemList:focusChild(selected)
    elseif preferredTier ~= nil then
        modules.game_textmessage.displayFailureMessage(tr('This item is not available in the Market.'))
    end
end

function onClearHandFilter()
    marketWindow.contentPanel.oneButton:setEnabled(false)
    marketWindow.contentPanel.oneButton:setChecked(false)
    marketWindow.contentPanel.twoButton:setEnabled(false)
    marketWindow.contentPanel.twoButton:setChecked(false)
    sortButtons["oneButton"] = false
    sortButtons["twoButton"] = false
end

function onClearSearch(clearHands)
    marketWindow.contentPanel.searchText:clearText(true)
    onClearMainMarket(true)
    if clearHands then
        onClearHandFilter()
    end
    marketWindow.contentPanel.itemList:updateScrollBars()
end

function checkSortMarketOptions(itemData)
    local player = g_game.getLocalPlayer()
    if not player then
        return false
    end

    local playerLevel = player:getLevel()
    local playerVocationId = player:getVocation()

    if sortButtons["levelButton"] then
        if itemData.marketData.requiredLevel > playerLevel then
            return false
        end
    end

    if sortButtons["vocButton"] then
        local itemVocation = itemData.marketData.restrictVocation
        if itemVocation > 0 then
            local demotedVoc = playerVocationId > 10 and (playerVocationId - 10) or playerVocationId
            local vocBitMask = Bit.bit(demotedVoc)
            if not Bit.hasBit(itemVocation, vocBitMask) then
                return false
            end
        end
    end

    if sortButtons["oneButton"] then
        if itemData.thingType:getClothSlot() ~= 6 then
            return false
        end
    end

    if sortButtons["twoButton"] then
        if itemData.thingType:getClothSlot() ~= 0 then
            return false
        end
    end

    local itemClassification = getMarketItemClassification(itemData)

    if sortButtons["classFilter"] ~= -1 then
        if itemClassification ~= sortButtons["classFilter"] then
            return false
        end
    end

    if sortButtons["tierFilter"] > 0 and itemClassification == 0 then
        return false
    end

    return true
end

function onSortMarketFields(widget, checked)
    if table.contains({'oneButton', 'twoButton'}, widget:getId()) then
        widget:setChecked(not checked)
        sortButtons[widget:getId()] = not checked
        if widget:getId() == 'oneButton' then
            sortButtons["twoButton"] = false
            marketWindow.contentPanel.twoButton:setChecked(false)
        elseif widget:getId() == 'twoButton' then
            marketWindow.contentPanel.oneButton:setChecked(false)
            sortButtons["oneButton"] = false
        end
    elseif table.contains({'classFilter', 'tierFilter'}, widget:getId()) then
        if widget:getId() == "classFilter" then
            if checked == 1 then
                sortButtons["classFilter"] = -1
            elseif checked == 2 then
                sortButtons["classFilter"] = 0
            else
                sortButtons["classFilter"] = checked - 2
            end
        elseif widget:getId() == "tierFilter" then
            sortButtons["tierFilter"] = checked - 1
        end
    elseif table.contains({'levelButton', 'vocButton'}, widget:getId()) then
        widget:setChecked(not checked)
        sortButtons[widget:getId()] = not checked
    end

    if not lastSelectedCategory then
        if #marketWindow.contentPanel.searchText:getText() > 0 then
            onSearchItem(marketWindow.contentPanel.searchText)
        end
        return true
    end

    local preservedItemId = lastSelectedItem.itemId
    local preservedItemTier = lastSelectedItem.tier

    lastSelectedItem = {}
    onClearMainMarket(true)
    onSelectChildCategory(nil, lastSelectedCategory, true)

    if preservedItemId then
        scheduleEvent(function()
            local itemList = marketWindow:recursiveGetChildById("itemList")
            if itemList then
                for _, widget in pairs(itemList:getChildren()) do
                    if widget.item:getItemId() == preservedItemId and widget.item:getItem():getTier() ==
                        (preservedItemTier or 0) then
                        itemList:focusChild(widget)
                        break
                    end
                end
            end
        end, 50)
    end
end

function onMarketDetail(itemID, details, purchase, sale, tier)
    marketWindow.contentPanel.detailsMarket.detailsList:destroyChildren()
    for i, str in pairs(details) do
        if #str > 0 then
            local widget = g_ui.createWidget('DatailsLabel', marketWindow.contentPanel.detailsMarket.detailsList)
            widget:setText((MarketDetailNames[i] or ("Detail " .. i .. ": ")) .. str)
        end
    end

    marketWindow.contentPanel.detailsMarket.statisticsList:destroyChildren()
    local purchaseWidget = g_ui.createWidget('StatisticWidget', marketWindow.contentPanel.detailsMarket.statisticsList)
    purchaseWidget.header:setText("Buy Offers:")
    if #purchase > 0 then
        local stats = purchase[1]
        local numTransactions = stats[3]
        local totalPrice = stats[4]
        local highestPrice = stats[5]
        local lowestPrice = stats[6]

        local transactionsText = purchaseWidget.transactions:getText():gsub("0", numTransactions)
        purchaseWidget.transactions:setText(transactionsText)

        local highestText = purchaseWidget.highestPrice:getText():gsub("0", comma_value(highestPrice))
        purchaseWidget.highestPrice:setText(highestText)

        local avgText = purchaseWidget.avgPrice:getText():gsub("0",
            comma_value(math.floor(totalPrice / numTransactions)))
        purchaseWidget.avgPrice:setText(avgText)

        local lowText = purchaseWidget.lowPrice:getText():gsub("0", comma_value(lowestPrice))
        purchaseWidget.lowPrice:setText(lowText)
    end

    local saleWidget = g_ui.createWidget('StatisticWidget', marketWindow.contentPanel.detailsMarket.statisticsList)
    saleWidget.header:setText("Sell Offers:")
    if #sale > 0 then
        local stats = sale[1]
        local numTransactions = stats[3]
        local totalPrice = stats[4]
        local highestPrice = stats[5]
        local lowestPrice = stats[6]

        local transactionsText = saleWidget.transactions:getText():gsub("0", numTransactions)
        saleWidget.transactions:setText(transactionsText)

        local highestText = saleWidget.highestPrice:getText():gsub("0", comma_value(highestPrice))
        saleWidget.highestPrice:setText(highestText)

        local avgText = saleWidget.avgPrice:getText():gsub("0", comma_value(math.floor(totalPrice / numTransactions)))
        saleWidget.avgPrice:setText(avgText)

        local lowText = saleWidget.lowPrice:getText():gsub("0", comma_value(lowestPrice))
        saleWidget.lowPrice:setText(lowText)
    end
end

function getMarketItemName(itemId)
    -- Search in all categories from 1 to 31 (includes Soul Cores)
    for c, marketItem in pairs(marketItems) do
        if marketItem then
            for _, data in pairs(marketItem) do
                if data.thingType:getId() == itemId then
                    return data.marketData.name
                end
            end
        end
    end

    local thingType = g_things.getThingType(itemId, ThingCategoryItem)
    if thingType then
        local marketData = thingType:getMarketData()
        if marketData and marketData.name and marketData.name ~= '' then
            return marketData.name
        end
    end

    return tostring(itemId)
end

function onRedirect(item)
    sendMarketAction(3, item:getId(), 0)

    scheduleEvent(function()
        onShowRedirect(item)
    end, 100)
end

function focusPrevItemWidget(list)
    if cache.SCROLL_MARKET_ITEMS.scrollDelay >= g_clock.millis() then
        return
    end

    local c = list:getFocusedChild()
    if not c then
        return
    end
    local cIndex = list:getChildIndex(c)
    local scrollbar = marketWindow:recursiveGetChildById('itemListScroll')
    if scrollbar:getMaximum() > 0 and cIndex == 1 and scrollbar:getValue() == scrollbar:getMinimum() then
        return
    end

    if cIndex > 1 then
        if cIndex < 3 then
            list:setVirtualOffset({
                x = 0,
                y = 0
            })
        end
        list:focusPreviousChild(KeyboardFocusReason)
    else
        scrollbar:setValue(scrollbar:getValue() - 1)
        if cIndex == 1 then
            local a = list:getFocusedChild()
            local nextChild = list:getChildByIndex(cIndex + 1)
            if nextChild then
                list:focusChild(nextChild)
            end
            list:focusChild(a)
            list:setVirtualOffset({
                x = 0,
                y = 0
            })
        end
    end

    cache.SCROLL_MARKET_ITEMS.scrollDelay = g_clock.millis() + 30
end

function focusNextItemWidget(list)
    if cache.SCROLL_MARKET_ITEMS.scrollDelay >= g_clock.millis() then
        return
    end

    local c = list:getFocusedChild()
    local cIndex = list:getChildIndex(c)
    local cCount = list:getChildCount()
    local scrollbar = marketWindow:recursiveGetChildById('itemListScroll')

    -- Force correct scrollbar range
    if #cache.SCROLL_MARKET_ITEMS.listData > 0 and #cache.SCROLL_MARKET_ITEMS.listPool > 0 then
        local correctMax = math.max(1, cache.SCROLL_MARKET_ITEMS.listMax - #cache.SCROLL_MARKET_ITEMS.listPool + 1)
        if scrollbar:getMaximum() ~= correctMax then
            scrollbar:setMaximum(correctMax)
        end
    end

    if scrollbar:getMaximum() > 0 and cIndex == cCount and scrollbar:getValue() == scrollbar:getMaximum() then
        return
    end

    if cIndex < (cCount - 1) then
        list:focusNextChild(KeyboardFocusReason)
    else
        -- Force correct max before incrementing
        local correctMax = math.max(1, cache.SCROLL_MARKET_ITEMS.listMax - #cache.SCROLL_MARKET_ITEMS.listPool + 1)
        scrollbar:setMaximum(correctMax)
        scrollbar:setValue(scrollbar:getValue() + 1)

        if cIndex == (cCount - 1) then
            list:focusNextChild(KeyboardFocusReason)
            if scrollbar:getMaximum() > 0 then
                list:setVirtualOffset({
                    x = 0,
                    y = 28
                })
            end
        elseif cIndex == cCount then
            if scrollbar:getMaximum() > 0 then
                list:setVirtualOffset({
                    x = 0,
                    y = 28
                })
            end

            local prevChild = list:getChildByIndex(cIndex - 1)
            if prevChild then
                list:focusChild(prevChild)
            end
            list:focusChild(c)
        end
    end

    cache.SCROLL_MARKET_ITEMS.scrollDelay = g_clock.millis() + 30
end

function focusPrevSellLabel(list)
    local c = list:getFocusedChild()
    if not c then
        return
    end
    local cIndex = list:getChildIndex(c)

    local scrollbar = list:getParent():recursiveGetChildById('sellOffersListScroll')
    if cache.SCROLL_SELL_OFFERS.lastSelected - 1 > 0 then
        cache.SCROLL_SELL_OFFERS.lastSelected = cache.SCROLL_SELL_OFFERS.lastSelected - 1
    end

    if cIndex > 1 then
        list:focusPreviousChild(KeyboardFocusReason)
    else
        scrollbar:setValue(scrollbar:getValue() - 1)
        list:focusChild(c)
        if cIndex == 1 then
            list:focusPreviousChild(KeyboardFocusReason)
        end
    end

    scrollbar:setValue(scrollbar:getValue())
end

function focusNextSellLabel(list)
    local scrollbar = list:getParent():recursiveGetChildById('sellOffersListScroll')

    local c = list:getFocusedChild()
    local cIndex = list:getChildIndex(c)
    local cCount = list:getChildCount()

    if cIndex < cCount then
        list:focusNextChild(KeyboardFocusReason)
    else
        scrollbar:setValue(scrollbar:getValue() + 1)
        list:focusChild(c)
        if cIndex == cCount then
            list:focusNextChild(KeyboardFocusReason)
        end
    end

    if cache.SCROLL_SELL_OFFERS.lastSelected + 1 < #cache.SCROLL_SELL_OFFERS.listData then
        cache.SCROLL_SELL_OFFERS.lastSelected = cache.SCROLL_SELL_OFFERS.lastSelected + 1
    end
end

function focusPrevBuyLabel(list)
    local c = list:getFocusedChild()
    if not c then
        return
    end
    local cIndex = list:getChildIndex(c)
    local scrollbar = list:getParent():recursiveGetChildById('buyOffersListScroll')

    if cache.SCROLL_BUY_OFFERS.lastSelected - 1 > 0 then
        cache.SCROLL_BUY_OFFERS.lastSelected = cache.SCROLL_BUY_OFFERS.lastSelected - 1
    end

    if cIndex > 1 then
        list:focusPreviousChild(KeyboardFocusReason)
    else
        scrollbar:setValue(scrollbar:getValue() - 1)
        list:focusChild(c)
        if cIndex == 1 then
            list:focusPreviousChild(KeyboardFocusReason)
        end
    end
end

function focusNextBuyLabel(list)
    local c = list:getFocusedChild()
    local cIndex = list:getChildIndex(c)
    local cCount = list:getChildCount()
    local scrollbar = list:getParent():recursiveGetChildById('buyOffersListScroll')

    if cIndex < cCount then
        list:focusNextChild(KeyboardFocusReason)
    else
        scrollbar:setValue(scrollbar:getValue() + 1)
        list:focusChild(c)
        if cIndex == cCount then
            list:focusNextChild(KeyboardFocusReason)
        end
    end

    if cache.SCROLL_BUY_OFFERS.lastSelected + 1 < #cache.SCROLL_BUY_OFFERS.listData then
        cache.SCROLL_BUY_OFFERS.lastSelected = cache.SCROLL_BUY_OFFERS.lastSelected + 1
    end
end

function openStorePotions()
    -- Close market window
    if marketWindow and marketWindow:isVisible() then
        closeMarket()
    end

    -- Open game store
    if not modules.game_store then
        return
    end

    -- Show the store
    modules.game_store.show()

    -- Wait a bit for the store to load categories, then select Consumables > Potions
    scheduleEvent(function()
        if not modules.game_store.getUI then
            return
        end

        local storeUI = modules.game_store.getUI()
        if not storeUI then
            return
        end

        local listCategory = storeUI:recursiveGetChildById('listCategory')
        if not listCategory then
            return
        end

        -- Find and click Consumables category
        local consumablesWidget = listCategory:getChildById('Consumables')
        if consumablesWidget and consumablesWidget.Button then
            consumablesWidget.Button:onClick()

            -- Wait a bit for subcategories to expand, then click Potions
            scheduleEvent(function()
                -- Find Potions subcategory by searching through children
                if consumablesWidget.subCategories then
                    for subId, subData in ipairs(consumablesWidget.subCategories) do
                        if subData.name == "Potions" then
                            local potionsWidget = consumablesWidget:getChildById(subId)
                            if potionsWidget and potionsWidget.Button then
                                potionsWidget.Button:onClick()
                                break
                            end
                        end
                    end
                end
            end, 300)
        end
    end, 500)
end
