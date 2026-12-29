local opcode = 154
local account, button, window

-- The progress pair contains basis points within the trained and effective levels.
local function getProgress(id)
	if not account or not account.progress then return end
	if id == 'magiclevel' then return account.progress[8], account.magic end
	local index = tonumber(id:match('^skillId([0-6])$'))
	if index then return account.progress[index + 1], account.skills[index + 1] end
end

function layoutLoyaltySegment(segment)
	if not account or not account.progress or not segment.trained then
		segment:hide()
		return
	end
	local width = segment:getWidth()
	local left = math.max(1, math.round(width * segment.trained / 10000))
	local right = math.min(width - 1, math.round(width * segment.limit / 10000))
	segment:setVisible(right > left)
	if right > left then
		segment:setBackgroundRect({x = left, y = 0, width = right - left, height = segment:getHeight()})
	end
end

function updateLoyaltySegment(bar, id, rawPercent)
	local segment = bar and bar:getChildById('loyaltySegment')
	if not segment then return end
	local pair, levels = getProgress(id)
	if not pair then
		if segment.trained then
			segment.trained = nil
			segment.limit = nil
			segment:hide()
			bar:setPercent(rawPercent or 0)
		end
		return
	end
	-- Keep the green part on the actual training scale. Overflow belongs to a
	-- different level with a different cost, so show it separately in the tooltip.
	local trained, effective = pair[1], pair[2]
	segment.trained = trained
	segment.limit = levels > 0 and 10000 or effective
	g_effects.cancelPercent(bar)
	bar:setPercent(trained / 100)
	layoutLoyaltySegment(segment)
	local text = string.format('Training: %.2f%%', trained / 100)
	if levels > 0 then
		text = text .. string.format('\nLoyalty fills the last %.2f%% of this level.', (10000 - trained) / 100)
		text = text .. string.format('\nProgress at level +%d: %.2f%%', levels, effective / 100)
	else
		text = text .. string.format('\nLoyalty: +%.2f%%', (effective - trained) / 100)
	end
	return text .. string.format('\nRemaining with Loyalty: %.2f%%', (10000 - effective) / 100)
end

function getAccountLoyaltyBonus(id)
	if not account then return nil end
	if id == nil then return account.magic end
	return account.skills[id + 1]
end

local function progress(key, target, goal)
	local complete = goal == 0
	window[key .. 'Target']:setText(target)
	window[key .. 'Count']:setText(complete and tr('Maximum') or string.format('%d / %d', account.points, goal))
	local bar = window[key .. 'Progress']
	bar:setPercent(complete and 100 or math.min(100, 100 * account.points / goal))
	bar:setTooltip(complete and tr('Maximum reached') or tr('%d points remaining', math.max(0, goal - account.points)))
end

local function render()
	local title = window.summary.title
	title:setText(account.title ~= '' and account.title or tr('No title yet'))
	title:setTooltip(title:getTextSize().width > title:getWidth() and account.title or nil)
	window.summary.points:setText(tr('%d points', account.points))
	window.summary.bonus:setText('+' .. account.percent .. '%')
	progress('title', tr('Next title') .. '  ' .. account.nextTitle, account.nextTitlePoints)
	local nextBonus = account.nextPercentPoints > 0 and ('  +' .. account.nextPercent .. '%') or ''
	progress('bonus', tr('Next bonus') .. nextBonus, account.nextPercentPoints)
	for i = 0, 7 do
		local value = i == 0 and account.magic or account.skills[i]
		local label = window['extra' .. i]
		label:setText('+' .. value)
		label:setColor(value > 0 and '#92d575' or '#909090')
	end
end

function showLoyalty()
	if not account then return end
	if not window then window = g_ui.displayUI('loyalty') end
	render()
	window:show()
	window:raise()
	window:focus()
end

function resetLoyalty()
	account = nil
	for _, row in ipairs(button:getParent():getChildren()) do
		local bar = row:getChildById('percent')
		if bar and bar.loyaltySegment then
			bar.loyaltySegment:hide()
		end
	end
	button:hide()
	if window then
		window:destroy()
		window = nil
	end
end

local function refreshBonuses(resize)
	local player = g_game.getLocalPlayer()
	if not player then return end
	onBaseMagicLevelChange(player, player:getBaseMagicLevel())
	for id = 0, 6 do
		onBaseSkillChange(player, id, player:getSkillBaseLevel(id))
	end
	if resize then updateHeight() end
end

local function receive(protocol, _, data)
	if type(data) ~= 'table' or data.v ~= 1 then return end
	if data.offer == true then
		protocol:sendExtendedOpcode(opcode, '1')
		return
	end
	if data.on == false then
		resetLoyalty()
		refreshBonuses(true)
		return
	end
	if data.on ~= true or type(data.skills) ~= 'table' or #data.skills ~= 7 or
		type(data.title) ~= 'string' or type(data.nextTitle) ~= 'string' then return end
	for _, key in ipairs({'points', 'percent', 'nextTitlePoints', 'nextPercent', 'nextPercentPoints', 'magic'}) do
		if type(data[key]) ~= 'number' or data[key] < 0 then return end
	end
	for i = 1, 7 do
		if type(data.skills[i]) ~= 'number' or data.skills[i] < 0 then return end
	end
	if data.progress then
		if type(data.progress) ~= 'table' or #data.progress ~= 8 then return end
		for i = 1, 8 do
			local pair = data.progress[i]
			if type(pair) ~= 'table' or #pair ~= 2 then return end
			for j = 1, 2 do
				if type(pair[j]) ~= 'number' or pair[j] < 0 or pair[j] > 10000 then return end
			end
		end
	end
	local firstUpdate = not account
	account = data
	button:setText(tr('Loyalty') .. '  ' .. data.points .. ' pts')
	button:show()
	if window and window:isVisible() then render() end
	refreshBonuses(firstUpdate)
end

function initLoyalty()
	button = skillsWindow:recursiveGetChildById('loyaltyButton')
	ProtocolGame.registerExtendedJSONOpcode(opcode, receive)
end

function terminateLoyalty()
	ProtocolGame.unregisterExtendedJSONOpcode(opcode)
	resetLoyalty()
	button = nil
end
