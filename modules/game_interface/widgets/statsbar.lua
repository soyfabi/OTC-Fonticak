local statsBarTop
local statsBarBottom

local statsBars = {}
local statsBarDeepInfo = {}

-- If you want to add more placements/dimensions, you'll need to add them here.
-- This is used in getStatsBarMenuOptions(), createStatsBarWidgets(),
--                         hideAll() and destroyAllIcons() functions.
local statsBarsPlacements = {
    "Top",
    "Bottom"
}

-- This is used in constructStatsBar(), getStatsBarMenuOptions(),
--                   reloadCurrentTab(), createStatsBarWidgets(),
--                       hideAll() and destroyALlIcons functions.
local statsBarsDimensions = {
    Large = {
        height = 35
    },
    Default = {
        height = 35
    },
    Parallel = {
        height = 55
    },
    Compact = {
        height = 20
    }
}

local DEFAULT_DIMENSION = "compact"
local DEFAULT_PLACEMENT = "top"

local currentStats = {
    dimension = "hide",
    placement = "hide"
}

StatsBar = {}

local proficiencyHighlightActive = false
local lastProficiencyCache = {}

local function leftHandHasWeaponProficiency()
    local player = g_game.getLocalPlayer()
    if not player or not g_game.isOnline() then
        return false
    end

    local item = player:getInventoryItem(InventorySlotLeft)
    if not item then
        return false
    end

    local proficiency = modules.game_proficiency
    if proficiency and proficiency.canOpenForItem then
        return proficiency.canOpenForItem(item)
    end

    local ok, pid = pcall(function()
        return item:getProficiencyId()
    end)
    if not ok or not pid or pid == 0 then
        return false
    end

    local PD = ProficiencyData
    if not PD and proficiency then
        PD = proficiency.ProficiencyData
    end
    if PD and PD.isValidProfiencyId and PD.content and next(PD.content) ~= nil then
        return PD:isValidProfiencyId(pid)
    end

    return true
end

function StatsBar.applyDefaultTopProficiencyLayout()
    local showPanel = leftHandHasWeaponProficiency()

    for _, statsBar in pairs(statsBars) do
        if statsBar then
            for _, placement in ipairs(statsBarsPlacements) do
                for dimension in pairs(statsBarsDimensions) do
                    local layoutId = tostring(dimension):lower() .. 'On' .. placement
                    local layout = statsBar:getChildById(layoutId)
                    if layout then
                        local panel = layout:recursiveGetChildById('proficiencyPanel')
                        if panel then
                            panel:setVisible(showPanel)
                        end
                        local rowInner = layout:recursiveGetChildById('topBarProficiencyRowInner')
                        if rowInner and rowInner.updateLayout then
                            rowInner:updateLayout()
                        end
                        layout.icons = layout:recursiveGetChildById('icons')
                    end
                end
            end
        end
    end

    if not showPanel then
        proficiencyHighlightActive = false
        StatsBar.setProficiencyHighlight(false)
        lastProficiencyCache = {}
    end

    StatsBar.applyCompactTopProficiencyWeaponButton()
end

function StatsBar.switchCurrentLayout()
    StatsBar.applyDefaultTopProficiencyLayout()
    local perkHighlight = proficiencyHighlightActive
    if modules.game_proficiency and modules.game_proficiency.WeaponProficiency then
        local unused = modules.game_proficiency.WeaponProficiency.hasUnusedPerk
        perkHighlight = unused == true or unused == 1
    elseif lastProficiencyCache.hasHighlight then
        perkHighlight = true
    end

    if modules.game_proficiency and modules.game_proficiency.refreshEquippedProficiencyStatusBar then
        modules.game_proficiency.refreshEquippedProficiencyStatusBar(perkHighlight, false)
    elseif lastProficiencyCache.itemCache and lastProficiencyCache.thingType then
        StatsBar.onUpdateProficiencyData(lastProficiencyCache.itemCache, perkHighlight, lastProficiencyCache.thingType)
    end

    StatsBar.resyncProficiencyPerkHighlightWidgets()
end

function StatsBar.onUpdateProficiencyData(itemCache, hasHighlight, thingType)
    if not itemCache or not thingType then
        lastProficiencyCache = {}
        proficiencyHighlightActive = false
        StatsBar.applyDefaultTopProficiencyLayout()
        StatsBar.setProficiencyHighlight(false)
        if modules.game_proficiency and modules.game_proficiency.refreshProficiencyModuleButtonHighlight then
            modules.game_proficiency.refreshProficiencyModuleButtonHighlight()
        end
        return
    end

    local itemClientId = thingType.getId and thingType:getId() or nil
    lastProficiencyCache = {
        itemCache = itemCache,
        hasHighlight = hasHighlight == true or hasHighlight == 1,
        thingType = thingType,
        itemClientId = itemClientId
    }

    StatsBar.applyDefaultTopProficiencyLayout()

    if modules.game_proficiency and modules.game_proficiency.updateTopBarProficiency then
        modules.game_proficiency.updateTopBarProficiency()
    end

    StatsBar.setProficiencyHighlight(lastProficiencyCache.hasHighlight)
    StatsBar.applyCompactTopProficiencyWeaponButton()
end

local PROFICIENCY_DEFAULT_LAYOUT_IDS = {
    'defaultOnTop',
    'parallelOnTop',
    'defaultOnBottom',
    'parallelOnBottom'
}
local PROFICIENCY_COMPACT_LAYOUT_IDS = {
    'compactOnTop',
    'compactOnBottom'
}
local PROFICIENCY_LARGE_LAYOUT_IDS = {
    'largeOnTop',
    'largeOnBottom'
}

local PROFICIENCY_BUTTON_COMPACT_EQUIPPED = '/images/game/topbar/proficiency-button-compact-equipped'
local PROFICIENCY_BUTTON_COMPACT_UNEQUIPPED = '/images/game/topbar/proficiency-button-compact-unequipped'
local PROFICIENCY_BUTTON_LARGE_EQUIPPED = '/images/game/topbar/proficiency-button-large-equipped'
local PROFICIENCY_BUTTON_LARGE_UNEQUIPPED = '/images/game/topbar/proficiency-button-large-unequipped'

local applyProficiencyPerkHighlightToBars

local function applyCompactProficiencyWeaponButtonToRoot(root, equipped)
    if not root then
        return
    end

    local srcCompact = equipped and PROFICIENCY_BUTTON_COMPACT_EQUIPPED or PROFICIENCY_BUTTON_COMPACT_UNEQUIPPED
    local srcLarge = equipped and PROFICIENCY_BUTTON_LARGE_EQUIPPED or PROFICIENCY_BUTTON_LARGE_UNEQUIPPED

    local compactButton = root:recursiveGetChildById('proficiencyButtonCompact')
    if compactButton and compactButton.setImageSource then
        compactButton:setImageSource(srcCompact)
    end

    local largeButton = root:recursiveGetChildById('proficiencyButtonLarge')
    if largeButton and largeButton.setImageSource then
        largeButton:setImageSource(srcLarge)
    end
end

function StatsBar.applyCompactTopProficiencyWeaponButton()
    local equipped = leftHandHasWeaponProficiency()

    for _, bar in pairs(statsBars) do
        if bar then
            for _, layoutId in ipairs(PROFICIENCY_COMPACT_LAYOUT_IDS) do
                applyCompactProficiencyWeaponButtonToRoot(bar:getChildById(layoutId), equipped)
            end

            for _, layoutId in ipairs(PROFICIENCY_LARGE_LAYOUT_IDS) do
                applyCompactProficiencyWeaponButtonToRoot(bar:getChildById(layoutId), equipped)
            end
        end
    end
end

applyProficiencyPerkHighlightToBars = function(visible)
    for _, bar in pairs(statsBars) do
        if not bar then
            goto proficiency_highlight_next_bar
        end

        for _, layoutId in ipairs(PROFICIENCY_DEFAULT_LAYOUT_IDS) do
            local root = bar:getChildById(layoutId)
            if root then
                local highlight = root:recursiveGetChildById('highlightProficiencyButton')
                if highlight then
                    highlight:setVisible(visible)
                end

                local icon = root:recursiveGetChildById('proficiencyIcon')
                if icon then
                    icon:setOn(visible)
                end
            end
        end

        for _, layoutId in ipairs(PROFICIENCY_COMPACT_LAYOUT_IDS) do
            local root = bar:getChildById(layoutId)
            if root then
                local highlight = root:recursiveGetChildById('highlightProficiencyButtonCompact')
                if highlight then
                    highlight:setVisible(visible)
                end

                local icon = root:recursiveGetChildById('proficiencyIcon')
                if icon then
                    icon:setOn(visible)
                end
            end
        end

        for _, layoutId in ipairs(PROFICIENCY_LARGE_LAYOUT_IDS) do
            local root = bar:getChildById(layoutId)
            if root then
                local highlight = root:recursiveGetChildById('highlightProficiencyButtonLarge')
                if highlight then
                    highlight:setVisible(visible)
                end

                local icon = root:recursiveGetChildById('proficiencyIcon')
                if icon then
                    icon:setOn(visible)
                end
            end
        end

        ::proficiency_highlight_next_bar::
    end
end

function StatsBar.resyncProficiencyPerkHighlightWidgets()
    StatsBar.applyCompactTopProficiencyWeaponButton()

    local show = leftHandHasWeaponProficiency() and
        (proficiencyHighlightActive or lastProficiencyCache.hasHighlight == true)

    applyProficiencyPerkHighlightToBars(show)

    if modules.game_proficiency and modules.game_proficiency.refreshProficiencyModuleButtonHighlight then
        modules.game_proficiency.refreshProficiencyModuleButtonHighlight()
    end
end

local function setProficiencyButtonHighlight(button, visible)
    applyProficiencyPerkHighlightToBars(visible)
end

local function createStatsBarProficiencyButtons(statsBar)
    if not statsBar then
        return
    end

    for _, placement in ipairs(statsBarsPlacements) do
        for dimension in pairs(statsBarsDimensions) do
            local layoutId = tostring(dimension):lower() .. 'On' .. placement
            local layout = statsBar:getChildById(layoutId)
            local row = layout and layout:getChildById('topBarProficiencyRow')
            local created = false
            if layout and not row then
                local embeddedProficiency = layout:getChildById('compactTopCenterRow')
                    or layout:getChildById('largeTopCenterRow')
                    or layout:recursiveGetChildById('topBarProficiencyRowInner')
                if not embeddedProficiency then
                    row = g_ui.createWidget('StatsBarProficiencyWidget', layout)
                    created = true
                end
            end
            if row and created then
                local progressPanel = row:recursiveGetChildById('proficiencyPanel')
                if progressPanel then
                    progressPanel:setVisible(false)
                end
            end
            if row then
                setProficiencyButtonHighlight(row, proficiencyHighlightActive)
            end
        end
    end
end

function StatsBar.setProficiencyHighlight(visible)
    proficiencyHighlightActive = visible == true or visible == 1
    for _, statsBar in pairs(statsBars) do
        if statsBar then
            createStatsBarProficiencyButtons(statsBar)
        end
    end
    applyProficiencyPerkHighlightToBars(proficiencyHighlightActive)
end

local skillsLineHeight = 20

local function hasStatsBarActiveXpBoost()
    if modules.game_skills and modules.game_skills.hasActiveXpBoost then
        return modules.game_skills.hasActiveXpBoost()
    end

    if modules.game_skills and modules.game_skills.getExpRating then
        if (modules.game_skills.getExpRating(ExperienceRate.XP_BOOST) or 0) > 0 then
            return true
        end
    end

    local localPlayer = g_game.getLocalPlayer()
    return localPlayer and localPlayer.getStoreExpBoostTime and (localPlayer:getStoreExpBoostTime() or 0) > 0
end

local function applyStatsBarXpBoostSlot(widget, skillKey)
    if not widget then
        return
    end

    local xpSlot = widget:recursiveGetChildById('statsbarXpBoostSlot')
    local xpBtn = widget:recursiveGetChildById('statsbarXpBoostButton')
    if not xpSlot or not xpBtn then
        return
    end

    if skillKey == 'experience' and g_game.getFeature(GameExperienceBonus) and not hasStatsBarActiveXpBoost() then
        xpBtn:show()
        local buttonWidth = xpBtn:getWidth()
        xpSlot:setWidth(buttonWidth > 0 and buttonWidth or 76)
    else
        xpSlot:setWidth(0)
        xpBtn:hide()
    end
end

function StatsBar.updateXpBoostDisplay()
    for _, barElement in ipairs(StatsBar.getAllStatsBarWithPosition()) do
        local widget = barElement:recursiveGetChildById('statsbar_skill_experience')
        if widget then
            applyStatsBarXpBoostSlot(widget, 'experience')
        end
    end
end

local skillsTuples = {
    { skill = nil,             key = 'experience', icon = '/images/icons/icon_experience', placement = 'center', order = 0, name = "Level" },
    { skill = nil,             key = 'magic',      icon = '/images/icons/icon_magic',      placement = 'left',   order = 1, name = "Magic Level" },
    { skill = Skill.Axe,       key = 'axe',        icon = '/images/icons/icon_axe',        placement = 'right',  order = 1, name = "Axe Fighting Skill" },
    { skill = Skill.Club,      key = 'club',       icon = '/images/icons/icon_club',       placement = 'left',   order = 2, name = "Club Fighting Skill" },
    { skill = Skill.Distance,  key = 'distance',   icon = '/images/icons/icon_distance',   placement = 'right',  order = 2, name = "Distance Fighting Skill" },
    { skill = Skill.Fist,      key = 'fist',       icon = '/images/icons/icon_fist',       placement = 'left',   order = 3, name = "Fist Fighting Skill" },
    { skill = Skill.Shielding, key = 'shielding',  icon = '/images/icons/icon_shielding',  placement = 'right',  order = 3, name = "Shielding Fighting Skill" },
    { skill = Skill.Sword,     key = 'sword',      icon = '/images/icons/icon_sword',      placement = 'left',   order = 4, name = "Sword Fighting Skill" },
    { skill = Skill.Fishing,   key = 'fishing',    icon = '/images/icons/icon_fishing',    placement = 'right',  order = 4, name = "Fishing Fighting Skill" },
}

function getConfigurations()
    -- This method will return all the stats bar configurations.
    local configs = {}
    for _, statsBar in pairs(statsBars) do
        for _, placement in ipairs(statsBarsPlacements) do
            for dimension, _ in pairs(statsBarsDimensions) do
                local dimensionOnPlacement = tostring(dimension):lower() .. "On" .. placement
                local key = "statsBar" .. placement:gsub("^%l", string.upper)
                if statsBar[key] then
                    table.insert(configs, statsBar[key][dimensionOnPlacement])
                end
            end
        end
    end
    return configs
end

local function reloadSkillsTab(skills, parent)
    -- This method might need some refactoring if you want to add side stats bars.
    local player = g_game.getLocalPlayer()
    if not player then
        return
    end

    local tuples = {}
    for i = 1, #skillsTuples do
        local skillTuple = skillsTuples[i]
        if skillTuple and g_settings.getBoolean('top_statsbar_' .. skillTuple.key) then
            table.insert(tuples, skillTuple)
        end
    end

    local statsBar = StatsBar.getCurrentStatsBar()
    if not statsBar then
        return
    end

    statsBar:setHeight(statsBar:getHeight() - skills:getHeight())

    parent:setHeight(parent:getHeight() - (40 + skills:getHeight()))
    skills:setHeight(0)
    skills:destroyChildren()
    local lines = 0
    local lastPlacement = 'left'
    for i = 1, #tuples do
        local skillTuple = tuples[i]
        local widget = g_ui.createWidget('TopStatsSkillElement', skills)
        widget:setId('statsbar_skill_' .. skillTuple.key)
        widget:addAnchor(AnchorTop, 'parent', AnchorTop)
        if lastPlacement == 'left' then
            widget:setMarginTop(lines * skillsLineHeight)
        else
            widget:setMarginTop((lines - 1) * skillsLineHeight)
        end
        widget.level = widget:getChildById('level')
        widget.icon = widget:getChildById('icon')
        widget.bar = widget:getChildById('bar')

        applyStatsBarXpBoostSlot(widget, skillTuple.key)

        if skillTuple.key == 'experience' then
            local marginRight = widget.bar:getMarginRight()
            widget.bar:setMarginRight((marginRight and marginRight > 0 and marginRight or 2) + 4)
        else
            local marginRight = widget.bar:getMarginRight()
            widget.bar:setMarginRight((marginRight and marginRight > 0 and marginRight or 2) - 1)
        end

        widget.icon:setImageSource(skillTuple.icon)
        widget.icon:setTooltip(skillTuple.name)

        widget.bar.statsGrade = 4
        widget.bar.statsGradeColor = '#070707ff'
        widget.bar:reloadBorder()

        widget.bar.showText = false
        if skillTuple.key == 'experience' then
            widget.bar.statsType = 'experience'
        else
            widget.bar.statsType = 'skill'
        end

        if skillTuple.placement == 'center' or (i == #tuples and lastPlacement == 'left') then
            widget:addAnchor(AnchorLeft, 'parent', AnchorLeft)
            widget:addAnchor(AnchorRight, 'parent', AnchorRight)
            lines = lines + 1
        elseif lastPlacement == 'left' then
            widget:addAnchor(AnchorLeft, 'parent', AnchorLeft)
            widget:addAnchor(AnchorRight, 'parent', AnchorHorizontalCenter)
            lines = lines + 1
            lastPlacement = 'right'
        elseif lastPlacement == 'right' then
            widget:addAnchor(AnchorRight, 'parent', AnchorRight)
            widget:addAnchor(AnchorLeft, 'parent', AnchorHorizontalCenter)
            lastPlacement = 'left'
        end

        if skillTuple.key == 'experience' then
            widget.level:setText(player:getLevel())
            widget.bar:setValue(player:getLevelPercent(), 100)
        elseif skillTuple.key == 'magic' then
            widget.level:setText(player:getMagicLevel())
            widget.bar:setValue(player:getMagicLevelPercent(), 100)
        else
            widget.level:setText(player:getSkillLevel(skillTuple.skill))
            widget.bar:setValue(player:getSkillLevelPercent(skillTuple.skill), 100)
        end
    end

    skills:setHeight((lines * skillsLineHeight) + 5)
    parent:setHeight(40 + skills:getHeight())
    statsBar:setHeight(statsBar:getHeight() + skills:getHeight())
    StatsBar.updateXpBoostDisplay()
end

function StatsBar.getAllStatsBarWithPosition()
    -- This method will return all the stats bars based on their placement and dimension.
    -- i.e statsBarTop.largeOnTop, statsBarTop.parallelOnTop, statsBarTop.defaultOnTop, statsBarTop.compactOnTop [..]
    local statsBarsWithPosition = {}
    for _, statsBar in pairs(statsBars) do
        for _, placement in ipairs(statsBarsPlacements) do
            for dimension, _ in pairs(statsBarsDimensions) do
                local dimensionOnPlacement = tostring(dimension):lower() .. "On" .. placement
                if statsBar[dimensionOnPlacement] then
                    statsBarsWithPosition[#statsBarsWithPosition + 1] = statsBar[dimensionOnPlacement]
                end
            end
        end
    end

    return statsBarsWithPosition
end

function StatsBar.getCurrentStatsBarWithPosition()
    -- This method will return the statsbar based on its placement and dimension.
    -- i.e "largeOnTop" will return statsBarTop.largeOnTop.
    -- It's made this way so we can call the current stats bar without having to use a switch statement.
    -- And if it's necessary to add more stats bars like "largeOnLeft" it will be easier to add them
    -- Without changing this code.
    if currentStats.dimension == 'hide' or currentStats.placement == 'hide' then
        return nil
    end
    -- -- Get full position as a single string.
    -- -- i.e. largeOnTop // parallelOnBottom
    local placement = currentStats.placement:gsub("^%l", string.upper)
    local fullPosition = currentStats.dimension .. "On" .. placement
    local statsBar = StatsBar.getCurrentStatsBar()
    if not statsBar then
        return nil
    end

    if statsBar[fullPosition] then
        -- Return the stats bar based on the full position.
        -- i.e. statsBarTop.largeOnTop
        return statsBar[fullPosition]
    else
        print("No stats bar with position found for:", statsBar)
    end

    return nil
end

function StatsBar.getCurrentStatsBar()
    -- This method will return the statsbar based on its placement.
    -- i.e statsBarTop // statsBarBottom
    if currentStats.dimension == 'hide' or currentStats.placement == 'hide' then
        return nil
    end
    -- -- Get full placement.
    -- -- i.e. Top // Bottom
    local placement = currentStats.placement:gsub("^%l", string.upper)

    -- -- Get the stats bar based on the placement.
    -- -- i.e. statsBarTop // statsBarBottom
    local statsBar = "statsBar" .. placement

    if statsBars[statsBar] then
        return statsBars[statsBar]
    else
        print("No stats bar found for:", statsBar)
    end

    return nil
end

function StatsBar.reloadCurrentStatsBarQuickInfo()
    local player = g_game.getLocalPlayer()
    if not player then
        return
    end

    local bar = StatsBar.getCurrentStatsBarWithPosition()
    if not bar then
        return
    end

    local mana = player:getMana()
    local maxMana = player:getMaxMana()

    bar.health:setValue(player:getHealth(), player:getMaxHealth())

    local manashield = 0
    local maxManaShield = 0
    
    if player.getManaShield then
        manashield = player:getManaShield()
    end
    
    if not bar.mana.defaultHeight then
        bar.mana.defaultHeight = bar.mana:getHeight()
    end

    bar.mana:setValue(mana, maxMana)
    
    if player.getMaxManaShield then
        maxManaShield = player:getMaxManaShield()
    end
    local shouldShowManaShield = bar.manashield and manashield > 0 and maxManaShield > 0
    if shouldShowManaShield then
        local fullHeight = bar.mana.defaultHeight
        local manaHeight = math.floor(fullHeight / 2)
        local shieldHeight = math.max(1, fullHeight - manaHeight)

        bar.mana.showText = false
        if bar.mana.text then
            bar.mana.text:hide()
        end

        bar.mana:setHeight(manaHeight)

        bar.manashield:show()
        bar.manashield:setMarginTop(0)
        bar.manashield:setHeight(shieldHeight)
        bar.manashield:setValue(manashield, maxManaShield)
        if bar.manashield.text then
            bar.manashield.text:setWidth(400)
            local textOffset = math.floor(manaHeight / 2)
            local manaText = string.format('%d/%d (%d/%d)', mana, maxMana, manashield, maxManaShield)
            bar.manashield.text:setMarginTop(-textOffset)
            bar.manashield.text:setMarginBottom(0)
            bar.manashield.text:show()
            bar.manashield.text:raise()
            bar.manashield.showText = true
            bar.manashield.manaShieldText = manaText
        end
    else
        bar.mana.showText = true

        if bar.mana.defaultHeight then
            bar.mana:setHeight(bar.mana.defaultHeight)
        end

        if bar.manashield then
            bar.manashield:setMarginTop(0)
            bar.manashield:setHeight(0)
            bar.manashield:hide()
            bar.manashield.showText = true
            if bar.manashield.text then
                bar.manashield.text:hide()
                bar.manashield.text:setMarginTop(0)
                bar.manashield.text:setMarginBottom(0)
            end
        end
    end

    if not shouldShowManaShield and bar.mana.text then
        bar.mana.text:show()
    end
end

-- Protection and resting arrive in separate packets, in either order.
local statusPriority = { PlayerStates.Pz, PlayerStates.Rewards, PlayerStates.Swords }

local function loadIcon(bitChanged, content, topmenu)
    local icon = g_ui.createWidget('ConditionWidget', content)
    icon:setId(Icons[bitChanged].id)
    icon:setImageSource("/images/game/states/player-state-flags")
    icon:setImageClip(((Icons[bitChanged].clip - 1) * 9) .. ' 0 9 9')
    local tooltip = Icons[bitChanged].tooltip
    if tooltip == "You are GoshnarTaint" then
        tooltip = "Goshnar's Lairs Penalties:\n" ..
            "- 10% chance of creature teleportation to you\n" ..
            "- 0.5% chance of new creature spawn when hitting another\n" ..
            "- 15% increased damage received\n" ..
            "- 10% chance of creature full heal instead of dying\n" ..
            "- Lose 10% of current HP and mana every 10 seconds"
    end
    icon:setTooltip(tooltip)
    icon:setImageSize(tosize("9 9"))
    icon:setMarginRight(-1)
    if topmenu then
        icon:setMarginTop(5)
        icon:setMarginLeft(2)
        icon:setMarginRight(-2)
    end
    local index = 1
    for _, state in ipairs(statusPriority) do
        if state == bitChanged then
            content:moveChildToIndex(icon, index)
            break
        end
        if content:getChildById(Icons[state].id) then
            index = index + 1
        end
    end
    return icon
end

local function getStatsBarsIconContent()
    local iconContents = {}
    local statsBars = StatsBar.getAllStatsBarWithPosition()

    for _, statsBar in ipairs(statsBars) do
        local iconsPanel = statsBar.icons or statsBar:recursiveGetChildById('icons')
        if iconsPanel then
            iconContents[#iconContents + 1] = { content = iconsPanel, loadIconTransparent = true }
        end
    end

    local inventory = modules.game_inventory
    if inventory then
        local iconsPanelOn = inventory.getIconsPanelOn and inventory.getIconsPanelOn()
        local iconsPanelOff = inventory.getIconsPanelOff and inventory.getIconsPanelOff()

        if iconsPanelOn then
            iconContents[#iconContents + 1] = { content = iconsPanelOn, loadIconTransparent = false }
        end

        if iconsPanelOff then
            iconContents[#iconContents + 1] = { content = iconsPanelOff, loadIconTransparent = false }
        end
    end

    return iconContents
end

local function toggleIcon(bitChanged)
    local contents = getStatsBarsIconContent()

    local iconId = Icons[bitChanged]
    if not iconId then
        g_logger.warning(string.format("No icon ID %s (%s)  found. Check Icons array in modules/gamelib/player.lua.",
            tostring(bitChanged), tostring(math.log(bitChanged) / math.log(2))))
        return
    end
    for _, contentData in ipairs(contents) do
        local icon = contentData.content:getChildById(iconId.id)
        if icon then
            icon:destroy()
        else
            loadIcon(bitChanged, contentData.content, contentData.loadIconTransparent)
        end
    end
end

function processIcon(id, action, createIfMissing)
    -- game_rewardwall
    local widgetId = Icons[id] and Icons[id].id or id
    for _, contentData in ipairs(getStatsBarsIconContent()) do
        local icon = contentData.content:getChildById(widgetId)
        if icon then
            action(icon)
        elseif createIfMissing then
            icon = loadIcon(id, contentData.content, contentData.loadIconTransparent)
            action(icon)
        end
    end
end

function StatsBar.reloadCurrentStatsBarQuickInfo_state(localPlayer, now, old)
    local player = g_game.getLocalPlayer()
    if not player then
        return
    end

    if now == old then
        return
    end
    Player.iterateChangedStates(now, old, function(bitChanged)
        if g_game.getFeature(GamePlayerRegenerationTime) and bitChanged == PlayerStates.Hungry then
            StatsBar.refreshHungryIcon()
            return
        end
        toggleIcon(bitChanged)
    end)
end

function StatsBar.reloadCurrentStatsBarDeepInfo()
    local player = g_game.getLocalPlayer()
    if not player then
        return
    end

    local bar = StatsBar.getCurrentStatsBarWithPosition()
    if not bar then
        return
    end

    for _, skillTuple in ipairs(skillsTuples) do
        local widget = bar:recursiveGetChildById('statsbar_skill_' .. skillTuple.key)
        if widget then
            if skillTuple.key == 'experience' then
                widget.level:setText(player:getLevel())
                widget.bar:setValue(player:getLevelPercent(), 100)
            elseif skillTuple.key == 'magic' then
                widget.level:setText(player:getMagicLevel())
                widget.bar:setValue(player:getMagicLevelPercent(), 100)
            else
                widget.level:setText(player:getSkillLevel(skillTuple.skill))
                widget.bar:setValue(player:getSkillLevelPercent(skillTuple.skill), 100)
            end
        end
    end
end

function StatsBar.onHarmonyChange(localPlayer, harmony)
    modules.game_healthcircle.whenMonkHarmonyChange(localPlayer, harmony)
    local statsBars = StatsBar.getAllStatsBarWithPosition()
    for _, barElement in ipairs(statsBars) do
        local harmonies = barElement:recursiveGetChildById('harmonies')
        if harmonies then
            local tooltip = tr('%d/5 Harmony\n\nHarmony is generated by specific abilities of your character.', math.min(5, harmony))
            for i = 1, 5 do
                local child = harmonies:getChildByIndex(i)
                if child then
                    child:setTooltip(tooltip)
                    child:setOn(i <= harmony)
                end
            end
        end
    end
end

function StatsBar.onSereneChange(localPlayer, serene)
    modules.game_healthcircle.whenMonkSereneChange(localPlayer, serene)
    local statsBars = StatsBar.getAllStatsBarWithPosition()
    for _, barElement in ipairs(statsBars) do
        local sereneIcon = barElement:recursiveGetChildById('serene')
        if sereneIcon then
            local tooltip
            if serene then
                tooltip = tr('You are serene.\n\nYou remain serene if no more than 5 monsters or characters are directly beside you,\nand if no party members are within your sight.')
            else
                tooltip = tr('You are not serene.\n\nYou lose serenity if more than 5 monsters or characters are directly beside you,\nor if any party members are visible.')
            end
            sereneIcon:setTooltip(tooltip)
            sereneIcon:setOn(serene)
        end
    end
end

function StatsBar.refreshMonkState(localPlayer)
    if not localPlayer then
        return
    end

    StatsBar.onVocationChange(localPlayer, localPlayer:getVocation())
    StatsBar.onHarmonyChange(localPlayer, localPlayer:getHarmony())
    StatsBar.onSereneChange(localPlayer, localPlayer:isSerene())
end

showHarmonyTopBar = true

function StatsBar.setHarmonyVisible(visible)
    showHarmonyTopBar = visible ~= false
    local player = g_game.getLocalPlayer()
    if player then
        StatsBar.applyMonkStatsVisibility(player)
    end
end

function StatsBar.applyMonkStatsVisibility(localPlayer)
    local isMonk = isMonkPlayer(localPlayer)
    local statsBars = StatsBar.getAllStatsBarWithPosition()
    for _, barElement in ipairs(statsBars) do
        local monkStats = barElement:recursiveGetChildById('monkStats')
        if monkStats then
            if isMonk and showHarmonyTopBar then
                monkStats:enable()
            else
                monkStats:disable()
            end
        end
        local rowInner = barElement:recursiveGetChildById('topBarProficiencyRowInner')
            or barElement:recursiveGetChildById('compactTopCenterRow')
            or barElement:recursiveGetChildById('largeTopCenterRow')
        if rowInner and rowInner.updateLayout then
            rowInner:updateLayout()
        end
    end
end

local function syncStatsBarSelectors()
    if modules.game_healthcircle and modules.game_healthcircle.setStatsBarOption then
        modules.game_healthcircle.setStatsBarOption(currentStats.dimension, currentStats.placement)
    end
end

function StatsBar.onVocationChange(localPlayer, vocation, oldVocation)
    modules.game_healthcircle.checkMonkVocation()
    StatsBar.applyMonkStatsVisibility(localPlayer)
end

function constructStatsBar(dimension, placement)
    local dimensionString = dimension:gsub("^%u", string.lower)
    StatsBar.updateCurrentStats(dimensionString, placement)

    local dimensionOnPlacement = dimensionString:gsub("^%u", string.lower) .. "On" .. placement:gsub("^%l", string.upper)
    local statsBar = statsBars["statsBar" .. placement:gsub("^%l", string.upper)]

    if statsBar[dimensionOnPlacement] then
        statsBar:setHeight(statsBarsDimensions[dimension].height)
        statsBar[dimensionOnPlacement]:setHeight(statsBarsDimensions[dimension].height)
        statsBar[dimensionOnPlacement]:show()
        statsBar[dimensionOnPlacement]:setPhantom(false)
        statsBar[dimensionOnPlacement].health = statsBar[dimensionOnPlacement]:getChildById('health')
        statsBar[dimensionOnPlacement].mana = statsBar[dimensionOnPlacement]:getChildById('mana')
        statsBar[dimensionOnPlacement].manashield = statsBar[dimensionOnPlacement]:getChildById('manashield')
        statsBar[dimensionOnPlacement].skills = statsBar[dimensionOnPlacement]:getChildById('skills')
        statsBar[dimensionOnPlacement].icons = statsBar[dimensionOnPlacement]:recursiveGetChildById('icons')

        reloadSkillsTab(statsBar[dimensionOnPlacement].skills, statsBar[dimensionOnPlacement])
        StatsBar.reloadCurrentStatsBarQuickInfo()

        syncStatsBarSelectors()
        modules.game_healthcircle.setStatsBarOption()
        createStatsBarProficiencyButtons(statsBar)
        StatsBar.switchCurrentLayout()
        scheduleEvent(function()
            StatsBar.resyncProficiencyPerkHighlightWidgets()
        end, 0)
        StatsBar.initProficiencyTopBar()
    else
        print("No stats bar found for:", dimensionOnPlacement .. " on constructStatsBar()")
    end
end

function StatsBar.updateCurrentStats(dimension, placement)
    if dimension then
        currentStats.dimension = dimension
    end

    if placement then
        currentStats.placement = placement
    end

    -- Persist immediately, the in-memory state is never re-read from the
    -- settings on a change request, so it can't be rolled back by a later load.
    StatsBar.saveSettings()
end

function StatsBar.refreshProficiencyStatusBar()
    StatsBar.applyDefaultTopProficiencyLayout()
end

local function openDropMenu(mousePos)
    local menu = g_ui.createWidget('PopupMenu')
    menu:setGameMenu(true)

    local current = StatsBar.getCurrentStatsBarWithPosition()

    local menuOptions = getStatsBarMenuOptions(current)

    -- Add options to the menu based on the current stats bar
    for _, option in ipairs(menuOptions) do
        menu:addOption(tr(option.label), function()
            StatsBar.hideAll()
            constructStatsBar(option.dimension, option.placement)
        end)
    end

    menu:addSeparator()

    local current = StatsBar.getCurrentStatsBarWithPosition()
    if current and current.skills then
        for _, skillTuple in ipairs(skillsTuples) do
            if not g_settings.getBoolean('top_statsbar_' .. skillTuple.key) then
                menu:addOption(tr('Show') .. ' ' .. tr(skillTuple.name), function()
                    g_settings.set('top_statsbar_' .. skillTuple.key, true)
                    reloadSkillsTab(current.skills, current)
                end)
            else
                menu:addOption(tr('Hide') .. ' ' .. tr(skillTuple.name), function()
                    g_settings.set('top_statsbar_' .. skillTuple.key, false)
                    reloadSkillsTab(current.skills, current)
                end)
            end
        end
    end

    menu:addSeparator()
    menu:addOption(tr('Hide Customisable Status Bars'), function()
        if modules.client_options then
            modules.client_options.setOption('showCustomisableStatusBars', false)
        else
            StatsBar.hideAll()
            modules.game_healthcircle.setStatsBarOption("hide")
        end
    end)

    menu:display(mousePos)
end

function shouldAddStatsBarOption(current, placement, style)
    local id = current:getId()
    return string.find(id, placement) and id ~= style
end

function getStatsBarMenuOptions(current)
    local optionsMenu = {}

    -- Create options available based on statsBarsPlacements and statsBarsDimensions tables.
    for _, placement in ipairs(statsBarsPlacements) do
        for dimension, _ in pairs(statsBarsDimensions) do
            local style = tostring(dimension):gsub("^%u", string.lower) .. 'On' .. placement
            if shouldAddStatsBarOption(current, placement, style) then
                optionsMenu[#optionsMenu + 1] = {
                    label = 'Switch to ' .. tostring(dimension) .. ' Style',
                    dimension = dimension,
                    placement = placement:gsub("^%u", string.lower),
                    style = style
                }
            end
        end
    end

    -- Create options available to switch placements keeping the same style
    -- i.e. from bottom to top // from top to bottom
    for _, placement in ipairs(statsBarsPlacements) do
        if not string.find(current:getId(), placement) then
            optionsMenu[#optionsMenu + 1] = {
                label = 'Switch to ' .. placement .. ' Style',
                dimension = currentStats.dimension:gsub("^%l", string.upper),
                placement = placement:gsub("^%u", string.lower),
                construct = constructStatsBar,
                style = current:getId()
            }
        end
    end

    return optionsMenu
end

local function onStatsMousePress(tab, mousePos, mouseButton)
    if mouseButton == MouseRightButton then
        openDropMenu(mousePos)
        return true
    end
end

function StatsBar.reloadCurrentTab()
    if currentStats.dimension == "hide" or currentStats.placement == "hide" then
        return
    end

    local dimension = currentStats.dimension:gsub("^%l", string.upper)

    if statsBarsDimensions[dimension] then
        return constructStatsBar(dimension, currentStats.placement)
    else
        print("No stats bars dimensions found: ", dimension, " on reloadCurrentTab()")
        return
    end
end

-- Applies a dimension/placement request. The in-memory state is the source of
-- truth, it is persisted right away (same behaviour as client_options setOption)
-- and never re-read from the settings, so a change request can't be discarded.
function StatsBar.updateStatsBarOption(dimension, placement)
    if dimension or placement then
        StatsBar.updateCurrentStats(dimension, placement)
    end

    StatsBar.hideAll()

    if currentStats.dimension == "hide" or currentStats.placement == "hide" then
        syncStatsBarSelectors()
        return
    end

    StatsBar.reloadCurrentTab()
end

local function getSettingOrDefault(setting, default)
    local value = g_settings.getString(setting)
    return value ~= "" and value or default
end

local function setSetting(setting, value)
    g_settings.set(setting, value)
end

local function isValidDimension(dimension)
    if dimension == "hide" then
        return true
    end
    return statsBarsDimensions[dimension:gsub("^%l", string.upper)] ~= nil
end

local function isValidPlacement(placement)
    for _, knownPlacement in ipairs(statsBarsPlacements) do
        if placement == knownPlacement:lower() then
            return true
        end
    end
    return false
end

function StatsBar.loadSettings()
    local dimension = getSettingOrDefault('statsbar_dimension', DEFAULT_DIMENSION)
    local placement = getSettingOrDefault('statsbar_placement', DEFAULT_PLACEMENT)

    -- fall back to the defaults when the stored values are not known anymore
    if not isValidDimension(dimension) then
        dimension = DEFAULT_DIMENSION
    end
    if not isValidPlacement(placement) then
        placement = DEFAULT_PLACEMENT
    end

    currentStats = {
        dimension = dimension,
        placement = placement
    }
end

function StatsBar.saveSettings()
    setSetting('statsbar_dimension', currentStats.dimension)
    setSetting('statsbar_placement', currentStats.placement)
end

function StatsBar.OnGameEnd()
    StatsBar.saveSettings()
    lastProficiencyCache = {}
    proficiencyHighlightActive = false
    StatsBar.hideAll()

    local inventory = modules.game_inventory
    if inventory then
        local iconsPanelOn = inventory.getIconsPanelOn and inventory.getIconsPanelOn()
        local iconsPanelOff = inventory.getIconsPanelOff and inventory.getIconsPanelOff()

        if iconsPanelOn then
            iconsPanelOn:destroyChildren()
        end

        if iconsPanelOff then
            iconsPanelOff:destroyChildren()
        end
    end

    StatsBar.destroyAllIcons()
end

function StatsBar.OnGameStart()
    lastProficiencyCache = {}
    proficiencyHighlightActive = false
    StatsBar.loadSettings()
    StatsBar.reloadCurrentTab()
    syncStatsBarSelectors()
    StatsBar.applyDefaultTopProficiencyLayout()
    modules.game_healthcircle.setStatsBarOption()
    StatsBar.setHarmonyVisible(isDisplayHarmonyEnabled())
    StatsBar.refreshMonkState(g_game.getLocalPlayer())
    StatsBar.initProficiencyTopBar()
    scheduleEvent(function()
        if modules.game_proficiency and modules.game_proficiency.refreshEquippedProficiencyStatusBar then
            modules.game_proficiency.refreshEquippedProficiencyStatusBar(nil, true)
        end
    end, 600)
end

-- Initialize proficiency top bar widget
function StatsBar.initProficiencyTopBar()
    if not g_game.getFeature(GameProficiency) then
        return
    end
    local statsBar = StatsBar.getCurrentStatsBarWithPosition()
    if not statsBar then return end

    local profWidget = statsBar:recursiveGetChildById('proficiencyTopBar')
    if profWidget then
        profWidget:setVisible(true)
        modules.game_proficiency.updateTopBarProficiency()
    end
end

function createStatsBarWidgets(statsBar)
    -- This method will create the widgets based on the statsBar, statsBarsPlacements and statsBarsDimensions tables.
    local widget = statsBar
    for _, placement in ipairs(statsBarsPlacements) do
        for dimension, _ in pairs(statsBarsDimensions) do
            local elementName = tostring(dimension):gsub("^%u", string.lower) .. "On" .. placement
            widget[elementName] = statsBar:getChildById(elementName)
        end
    end
    createStatsBarProficiencyButtons(statsBar)
    widget.onMousePress = onStatsMousePress
    return widget
end

function StatsBar.init()
    statsBarTop = modules.game_interface.getGameTopStatsBar()
    statsBarBottom = modules.game_interface.getGameBottomStatsBar()

    statsBars = {
        statsBarTop = statsBarTop,
        statsBarBottom = statsBarBottom
    }

    if not statsBarTop then
        return
    end

    if not statsBarBottom then
        return
    end

    -- Create widgets based on statsBars table.
    for _, statBar in pairs(statsBars) do
        statBar = createStatsBarWidgets(statBar)
    end

    statsBarDeepInfo = {
        onExperienceChange = StatsBar.reloadCurrentStatsBarDeepInfo,
        onLevelChange = StatsBar.reloadCurrentStatsBarDeepInfo,
        onHealthChange = StatsBar.reloadCurrentStatsBarQuickInfo,
        onManaChange = StatsBar.reloadCurrentStatsBarQuickInfo,
        onManaShieldChange = StatsBar.reloadCurrentStatsBarQuickInfo,
        onMagicLevelChange = StatsBar.reloadCurrentStatsBarDeepInfo,
        onBaseMagicLevelChange = StatsBar.reloadCurrentStatsBarDeepInfo,
        onSkillChange = StatsBar.reloadCurrentStatsBarDeepInfo,
        onBaseSkillChange = StatsBar.reloadCurrentStatsBarDeepInfo,
        onStatesChange = StatsBar.reloadCurrentStatsBarQuickInfo_state,
        onHarmonyChange = StatsBar.onHarmonyChange,
        onSereneChange = StatsBar.onSereneChange,
        onVocationChange = StatsBar.onVocationChange,
        onExpBoostChange = StatsBar.updateXpBoostDisplay,
        onExperienceRateChange = StatsBar.updateXpBoostDisplay
    }

    StatsBar.hideAll()
    connect(LocalPlayer, statsBarDeepInfo)
    connect(g_game, {
        onGameStart = StatsBar.OnGameStart,
        onGameEnd = StatsBar.OnGameEnd
    })
end

function StatsBar.hideAll()
    -- This iterates between the tables: statsBar -> statsBarsPlacements -> statsBarsDimensions
    -- And hides all the stats bars based on these tables.
    for _, bar in pairs(statsBars) do
        for _, placement in pairs(statsBarsPlacements) do
            for dimension, _ in pairs(statsBarsDimensions) do
                local key = tostring(dimension):lower() .. "On" .. placement
                if bar[key] and bar[key].skills then
                    bar[key].skills:destroyChildren()
                    bar[key].skills:setHeight(0)
                    bar[key]:setHeight(0)
                    bar[key]:hide()
                end
            end
        end
        bar:setHeight(0)
    end
end

function StatsBar.destroyAllIcons()
    -- This iterates between the tables: statsBar -> statsBarsPlacements -> statsBarsDimensions
    -- And destroy all icons based on these tables.
    for _, bar in pairs(statsBars) do
        for _, placement in pairs(statsBarsPlacements) do
            for dimension, _ in pairs(statsBarsDimensions) do
                local key = tostring(dimension):lower() .. "On" .. placement
                if bar[key] and bar[key].skills then
                    local iconsPanel = bar[key].icons or bar[key]:recursiveGetChildById('icons')
                    if iconsPanel then
                        iconsPanel:destroyChildren()
                    end
                end
            end
        end
        bar:setHeight(0)
    end
end

function StatsBar.terminate()
    StatsBar.saveSettings()

    disconnect(LocalPlayer, statsBarDeepInfo)
    disconnect(g_game, {
        onGameStart = StatsBar.OnGameStart,
        onGameEnd = StatsBar.OnGameEnd
    })

    StatsBar.hideAll()
end

local function applyHungryIconStyle(icon, info, transparent)
    if g_resources.fileExists("/images/game/states/hungry.png") then
        icon:setImageSource("/images/game/states/hungry")
    elseif info.path then
        icon:setImageSource(info.path)
    else
        icon:setImageSource("/images/game/states/player-state-flags")
        icon:setImageClip(((info.clip - 1) * 9) .. ' 0 9 9')
    end

    icon:setTooltip(info.tooltipBar or info.tooltip or tr("You are hungry"))
    icon:setImageSize(tosize("9 9"))

    if transparent then
        icon:setMarginTop(5)
        icon:setMarginLeft(2)
        icon:setMarginRight(-2)
    else
        icon:setMarginRight(-1)
    end
end

function StatsBar.refreshHungryIcon()
    local info = Icons[PlayerStates.Hungry]
    if not info then
        return
    end

    local showHungry = isPlayerHungryConditionActive()
    local contents = getStatsBarsIconContent()

    for _, contentData in ipairs(contents) do
        local icon = contentData.content:getChildById(info.id)

        if showHungry then
            if not icon then
                icon = g_ui.createWidget('ConditionWidget', contentData.content)
                icon:setId(info.id)
                applyHungryIconStyle(icon, info, contentData.loadIconTransparent)
            end
        elseif icon then
            icon:destroy()
        end
    end
end
