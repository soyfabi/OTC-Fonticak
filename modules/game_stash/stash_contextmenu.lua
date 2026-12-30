StashMenu = {}

function StashMenu.open(pos, entry, retrieve, hide)
    local id = entry.itemId
    local menu = g_ui.createWidget('PopupMenu')
    menu:addOption(tr('Retrieve'), retrieve)
    local cyc = modules.game_cyclopedia and modules.game_cyclopedia.Cyclopedia
    if cyc and cyc.openItem then
        menu:addSeparator()
        menu:addOption(tr('Cyclopedia'), function()
            hide()
            cyc.openItem(id)
        end)
    end
    local market = modules.game_market
    if market and market.openStashItem then
        menu:addSeparator()
        menu:addOption(tr('Show in Market'), function()
            hide()
            market.openStashItem(id, entry.tier)
        end)
    end
    local loot = modules.game_quickloot and modules.game_quickloot.QuickLoot
    if loot and loot.lootExists then
        local listed = loot.lootExists(id)
        menu:addSeparator()
        menu:addOption(tr(listed and 'Remove from Loot List' or 'Add to Loot List'), function()
            if listed then
                loot.removeLootList(id)
            else
                loot.addLootList(id)
            end
        end)
    end
    menu:display(pos)
end
