-- chunkname: @/corelib/ui/uimodalmanager.lua

g_modalManager = g_modalManager or {}

local DEFAULT_OVERLAY_COLOR = "#00000080"
local TRANSPARENT_COLOR = "#00000000"
local BLOCKER_ID = "modalBlocker"
local MAX_BLOCKER_POOL = 8
local modalStack = {}
local blockerPool = {}
local blockerParents = {}
local MODAL_HOTKEY_BLOCK_SOURCE = "g_modal_manager"
local modalHotkeyBlockId
local modalHotkeysPaused = false
local pruneOrphanEvent = nil

local function acquireModalHotkeyBlock()
	if modalHotkeysPaused then
		return
	end
	modalHotkeysPaused = true
	local hotkeys = modules.game_hotkeys
	if hotkeys and hotkeys.disableHotkeys then
		modalHotkeyBlockId = hotkeys.disableHotkeys(MODAL_HOTKEY_BLOCK_SOURCE)
	end

	if modules.game_actionbar and modules.game_actionbar.pauseHotkeys then
		modules.game_actionbar.pauseHotkeys()
	end
end

local function releaseModalHotkeyBlock()
	if not modalHotkeysPaused then
		return
	end
	modalHotkeysPaused = false
	local hotkeys = modules.game_hotkeys
	if modalHotkeyBlockId and hotkeys and hotkeys.enableHotkeys then
		hotkeys.enableHotkeys(modalHotkeyBlockId)
	end

	modalHotkeyBlockId = nil

	if modules.game_actionbar and modules.game_actionbar.resumeHotkeys then
		modules.game_actionbar.resumeHotkeys()
	end
end

local function pruneStack()
	for i = #modalStack, 1, -1 do
		local entry = modalStack[i]

		if not isWidgetAlive(entry.widget) then
			if entry.blocker and isWidgetAlive(entry.blocker) then
				entry.blocker:destroy()
			end

			table.remove(modalStack, i)
		end
	end
end

local function findIndex(widget)
	for i = #modalStack, 1, -1 do
		if modalStack[i].widget == widget then
			return i
		end
	end

	return nil
end

local function trackBlockerParent(parent)
	if parent then
		blockerParents[parent] = true
	end
end

local function releaseBlockerToPool(blocker)
	if not isWidgetAlive(blocker) then
		return
	end

	if #blockerPool >= MAX_BLOCKER_POOL then
		pcall(function()
			blocker:destroy()
		end)

		return
	end

	blocker:hide()
	table.insert(blockerPool, blocker)
end

local function takeBlockerFromPool(parent)
	while #blockerPool > 0 do
		local blocker = table.remove(blockerPool)

		if isWidgetAlive(blocker) then
			if blocker:getParent() ~= parent then
				blocker:setParent(parent)
			end

			return blocker
		end
	end

	return nil
end

local function applyBlockerStyle(blocker, opts)
	if opts.darken then
		blocker:setBackgroundColor(opts.color or DEFAULT_OVERLAY_COLOR)
	else
		blocker:setBackgroundColor(TRANSPARENT_COLOR)
	end
end

local function createBlocker(widget, opts)
	local parent = widget:getParent() or rootWidget

	trackBlockerParent(parent)

	local blocker = takeBlockerFromPool(parent)

	if not blocker then
		blocker = g_ui.createWidget("UIWidget", parent)

		blocker:setId(BLOCKER_ID)
		blocker:fill("parent")
		blocker:setPhantom(false)
		blocker:setFocusable(false)
	end

	blocker:fill("parent")
	blocker:show()
	applyBlockerStyle(blocker, opts)

	return blocker
end

local function activateTop()
	local top = modalStack[#modalStack]

	if top and isWidgetAlive(top.widget) then
		if top.blocker and isWidgetAlive(top.blocker) then
			top.blocker:raise()
		end

		top.widget:raise()
		top.widget:focus()
		top.widget:grabKeyboard()
	end
end

local function collectActiveBlockers()
	local active = {}

	for _, entry in ipairs(modalStack) do
		if entry.blocker and isWidgetAlive(entry.blocker) then
			active[entry.blocker] = true
		end
	end

	return active
end

local function pruneOrphanBlockersAtParent(parent, activeBlockers, destroyOrphans)
	if not isWidgetAlive(parent) then
		blockerParents[parent] = nil

		return
	end

	local children = parent:getChildren()

	for i = 1, #children do
		local child = children[i]

		if isWidgetAlive(child) and child:getId() == BLOCKER_ID and not activeBlockers[child] then
			if destroyOrphans then
				pcall(function()
					child:destroy()
				end)
			else
				releaseBlockerToPool(child)
			end
		end
	end
end

local function pruneOrphanBlockersInternal()
	if not rootWidget then
		return
	end

	pruneStack()

	local activeBlockers = collectActiveBlockers()

	for parent in pairs(blockerParents) do
		pruneOrphanBlockersAtParent(parent, activeBlockers, true)
	end

	pruneOrphanBlockersAtParent(rootWidget, activeBlockers, true)
end

function g_modalManager.pruneOrphanBlockers(forceImmediate)
	if forceImmediate then
		if pruneOrphanEvent then
			removeEvent(pruneOrphanEvent)
			pruneOrphanEvent = nil
		end

		pruneOrphanBlockersInternal()

		return
	end

	if pruneOrphanEvent then
		return
	end

	pruneOrphanEvent = scheduleEvent(function()
		pruneOrphanEvent = nil
		pruneOrphanBlockersInternal()
	end, 1)
end

local function ensureModalDestroyCleanup(widget)
	if widget._modalManagerCleanupConnected then
		return
	end

	widget._modalManagerCleanupConnected = true

	connect(widget, {
		onDestroy = function(destroyedWidget)
			g_modalManager.hide(destroyedWidget)
			g_modalManager.pruneOrphanBlockers()
		end
	})
end

local function invokeCloseCallback(entry)
	if not entry or not entry.opts then
		return
	end

	local onClose = entry.opts.onClose

	if type(onClose) ~= "function" then
		return
	end

	pcall(onClose, entry.widget)
end

local function releaseModalEntry(entry, hideWidget, runCloseCallback)
	if not entry then
		return
	end

	if runCloseCallback then
		invokeCloseCallback(entry)
	end

	if entry.blocker and isWidgetAlive(entry.blocker) then
		releaseBlockerToPool(entry.blocker)
	end

	if isWidgetAlive(entry.widget) then
		pcall(function()
			entry.widget:ungrabKeyboard()
		end)

		if hideWidget then
			pcall(function()
				entry.widget:hide()
			end)
		end
	end
end

local function suppressModalAutoRaise(widget)
	if widget._modalAutoRaiseSuppressed then
		return
	end

	widget._modalAutoRaiseSuppressed = true

	function widget.onMousePress()
		return false
	end

	function widget.onFocusChange()
		return
	end
end

function g_modalManager.show(widget, opts)
	if not isWidgetAlive(widget) then
		return
	end

	pruneStack()

	if findIndex(widget) then
		activateTop()

		return
	end

	opts = opts or {}

	local ok, blocker = pcall(createBlocker, widget, opts)

	if not ok or not blocker then
		return
	end

	table.insert(modalStack, {
		widget = widget,
		blocker = blocker,
		opts = opts
	})

	if #modalStack == 1 then
		acquireModalHotkeyBlock()
	end

	ensureModalDestroyCleanup(widget)
	suppressModalAutoRaise(widget)
	activateTop()
end

function g_modalManager.hide(widget)
	if not widget then
		return
	end

	local idx = findIndex(widget)

	if not idx then
		pruneStack()

		return
	end

	local entry = table.remove(modalStack, idx)

	releaseModalEntry(entry, false, false)
	pruneStack()

	if #modalStack == 0 then
		releaseModalHotkeyBlock()
	else
		activateTop()
	end

	g_modalManager.pruneOrphanBlockers()
end

function g_modalManager.hideAll()
	pruneStack()

	local entries = {}

	for i = 1, #modalStack do
		entries[i] = modalStack[i]
	end

	modalStack = {}

	releaseModalHotkeyBlock()

	for i = #entries, 1, -1 do
		releaseModalEntry(entries[i], true, true)
	end

	if g_client and g_client.setInputLockWidget then
		pcall(function()
			g_client.setInputLockWidget(nil)
		end)
	end

	g_modalManager.pruneOrphanBlockers()
end

function g_modalManager.isModal(widget)
	return findIndex(widget) ~= nil
end

local ORPHAN_OVERLAY_IDS = {
	storeWindow = true,
	changeNameWindow = true,
	[BLOCKER_ID] = true
}

local function destroyModalWidget(widget)
	if not isWidgetAlive(widget) then
		return
	end

	pcall(function()
		g_modalManager.hide(widget)
	end)
	pcall(function()
		widget:ungrabKeyboard()
	end)
	pcall(function()
		widget:destroy()
	end)
end

local function dismissOrphanOverlays()
	if not rootWidget then
		return
	end

	local children = rootWidget:getChildren()

	for i = #children, 1, -1 do
		local child = children[i]

		if isWidgetAlive(child) and ORPHAN_OVERLAY_IDS[child:getId()] then
			destroyModalWidget(child)
		end
	end
end

function g_modalManager.dismissAll()
	pruneStack()

	local widgetsToClose = {}

	for _, entry in ipairs(modalStack) do
		if isWidgetAlive(entry.widget) then
			table.insert(widgetsToClose, entry.widget)
		end
	end

	while #modalStack > 0 do
		local entry = table.remove(modalStack)

		invokeCloseCallback(entry)

		if entry.blocker and isWidgetAlive(entry.blocker) then
			releaseBlockerToPool(entry.blocker)
		end

		if isWidgetAlive(entry.widget) then
			pcall(function()
				entry.widget:ungrabKeyboard()
			end)
		end
	end

	releaseModalHotkeyBlock()

	for _, widget in ipairs(widgetsToClose) do
		destroyModalWidget(widget)
	end

	if g_client and g_client.setInputLockWidget then
		pcall(function()
			g_client.setInputLockWidget(nil)
		end)
	end

	dismissOrphanOverlays()
	g_modalManager.pruneOrphanBlockers(true)
end

function g_modalManager.clear()
	g_modalManager.dismissAll()
end

local function onGameEndHideModals()
	g_modalManager.hideAll()
end

connect(g_game, {
	onGameEnd = onGameEndHideModals
})
