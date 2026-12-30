StashFilters = {}

local weaponNames = {
    [16] = 'Ammo', [17] = 'Axes', [18] = 'Clubs', [19] = 'Distance',
    [20] = 'Swords', [21] = 'Wands', [107] = 'Fist'
}

local sortOptions = {
    {'Name (A-Z)', 'name'}, {'Name (Z-A)', 'name', true},
    {'Market Value (High to Low)', 'market', true}, {'Market Value (Low to High)', 'market'},
    {'Total Market Value (High to Low)', 'marketTotal', true}, {'Total Market Value (Low to High)', 'marketTotal'},
    {'Sell To Value (High to Low)', 'sell', true}, {'Sell To Value (Low to High)', 'sell'},
    {'Total Sell To Value (High to Low)', 'sellTotal', true}, {'Total Sell To Value (Low to High)', 'sellTotal'},
    {'Quantity (High to Low)', 'amount', true}, {'Quantity (Low to High)', 'amount'}
}

local function selected(combo)
    local option = combo:getCurrentOption()
    return option and option.data
end

local function fill(combo, first, options, last)
    local previous = selected(combo)
    combo.onOptionChange = nil
    combo:clearOptions()
    combo:addOption(first, 'all')
    local keys = {}
    for key in pairs(options) do table.insert(keys, key) end
    table.sort(keys, function(a, b) return options[a] < options[b] end)
    for _, key in ipairs(keys) do combo:addOption(options[key], key) end
    if last then combo:addOption(last, 'weapons') end
    combo:setCurrentOptionByData(previous, true)
    combo.menuScroll = #combo.options > 20
    combo.menuHeight = 400
    combo.menuScrollStep = 17
    combo.onOptionChange = refreshItemList
end

function StashFilters.init(window)
    for i, option in ipairs(sortOptions) do window.sortFilter:addOption(option[1], i) end
    window.sortFilter.fitMenuWidth = true
    window.sortFilter.onOptionChange = refreshItemList
    window.searchInput.onTextChange = refreshItemList
    window.clearSearch.onClick = function()
        window.searchInput:setText('')
        window.searchInput:focus()
    end
end

local traders = {}
local scanEvent, catalog
local cursor = 1
local catalogReady = false

-- Populate the stash first. Read the remaining merchants between frames.
function StashFilters.resumeCatalog(window)
    if catalogReady or scanEvent then return end
    local function scan()
        scanEvent = nil
        if not window:isVisible() then return end
        catalog = catalog or g_things.findThingTypeByAttr(ThingAttrMarket, ThingCategoryItem) or {}
        local deadline = g_clock.millis() + 2
        local last = math.min(#catalog, cursor + 95)
        while cursor <= last do
            local thing = catalog[cursor]
            cursor = cursor + 1
            for _, npc in ipairs(thing:getNpcSaleData() or {}) do
                if (npc.buyPrice or 0) > 0 and npc.name and npc.name ~= '' then
                    traders[npc.name] = 'Sell to ' .. npc.name
                end
            end
            if g_clock.millis() >= deadline then break end
        end
        if cursor <= #catalog then
            scanEvent = scheduleEvent(scan, 16)
        else
            catalogReady, catalog = true, nil
            fill(window.traderFilter, 'No Trader Selected', traders)
        end
    end
    scanEvent = scheduleEvent(scan, 60)
end

function StashFilters.pauseCatalog()
    if scanEvent then removeEvent(scanEvent) end
    scanEvent = nil
end

local function prices(id, names)
    local buyers, best = {}, 0
    for _, npc in ipairs(ItemsDatabase.getNpcSaleData(id) or {}) do
        local price = tonumber(npc.buyPrice) or 0
        if price > 0 and npc.name and npc.name ~= '' then
            names[npc.name] = 'Sell to ' .. npc.name
            buyers[npc.name] = math.max(buyers[npc.name] or 0, price)
            best = math.max(best, price)
        end
    end
    local market = ItemsDatabase.serverMarketPrices[id] or 0
    if market == 0 then
        local thing = g_things.getThingType(id, ThingCategoryItem)
        market = thing and thing:getMeanPrice() or 0
    end
    return buyers, best, market
end

function StashFilters.reset()
    StashFilters.pauseCatalog()
    traders, catalog, cursor, catalogReady = {}, nil, 1, false
end

function StashFilters.updatePrices(window, entries, changed)
    local added = false
    for _, entry in ipairs(entries) do
        if changed[entry.itemId] then
            local names = {}
            entry.buyers, entry.best, entry.market = prices(entry.itemId, names)
            for name, label in pairs(names) do
                if not traders[name] then
                    traders[name] = label
                    added = true
                end
            end
        end
    end
    if added then fill(window.traderFilter, 'No Trader Selected', traders) end
    local field = sortOptions[selected(window.sortFilter) or 1][2]
    return selected(window.traderFilter) ~= 'all' or (field ~= 'name' and field ~= 'amount')
end

function StashFilters.populate(window, entries)
    local categories = {}
    for _, entry in ipairs(entries) do
        local id = entry.category
        if weaponNames[id] then
            categories[id] = 'Show Weapons: ' .. weaponNames[id]
        else
            categories[id] = 'Show ' .. (getMarketCategoryName(id) or 'Others')
        end
        entry.buyers, entry.best, entry.market = prices(entry.itemId, traders)
    end
    fill(window.categoryFilter, 'Show All', categories, 'Show Weapons: All')
    fill(window.traderFilter, 'No Trader Selected', traders)
end

function StashFilters.list(window, entries)
    local category = selected(window.categoryFilter) or 'all'
    local trader = selected(window.traderFilter) or 'all'
    local query = window.searchInput:getText():lower():trim()
    local sort = sortOptions[selected(window.sortFilter) or 1]
    local field, descending = sort[2], sort[3]
    local result = {}
    for _, entry in ipairs(entries) do
        local matches = category == 'all' or category == entry.category
            or (category == 'weapons' and weaponNames[entry.category])
        if matches and (trader == 'all' or entry.buyers[trader])
            and (entry.name:find(query, 1, true) or tostring(entry.itemId):find(query, 1, true)) then
            entry.sell = entry.buyers[trader] or entry.best
            entry.sellTotal = entry.sell * entry.amount
            entry.marketTotal = entry.market * entry.amount
            table.insert(result, entry)
        end
    end
    table.sort(result, function(a, b)
        if a[field] ~= b[field] then
            if descending then return a[field] > b[field] end
            return a[field] < b[field]
        end
        if a.name ~= b.name then return a.name < b.name end
        if a.itemId ~= b.itemId then return a.itemId < b.itemId end
        return a.tier < b.tier
    end)
    return result
end
