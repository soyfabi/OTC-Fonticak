local window, button, body, footer
local state, scheduler, profileEvent
local storageKey, saved, draft, openedAt
local selectedTab = 1
local rows = {}

local tabs = {
  { 'Healing', 266 }, { 'Support', 268 }, { 'Combat', 3264 },
  { 'CaveBOT', 3457 }, { 'Others', 2854 }, { 'Presets', 2815 }
}

local function defaults()
  local config = { route = {}, walk = false, rules = {} }
  local function add(kind, action, threshold, priority)
    table.insert(config.rules, {
      kind = kind, action = action, threshold = threshold, priority = priority, active = false
    })
  end
  for i, words in ipairs({ 'exura vita', 'exura gran', 'exura' }) do
    add('spell', words, i * 25, i)
  end
  for _, kind in ipairs({ 'potion', 'rune' }) do
    for i = 1, 3 do add(kind, '', i * 25, i + 3) end
  end
  add('mana', '', 50, 4)
  add('haste', 'utani hur', 30, 6)
  add('attack', '', 40, 5)
  add('food', '', 60, 9)
  return config
end

local function status(text)
  footer.status:setText(text)
  footer.status:setTooltip(text)
end

local function setPower(on)
  footer.botToggleButton:setText(on and 'BOT ON' or 'BOT OFF')
  footer.botToggleButton:setColor(on and '#94e782' or '#ff9184')
end

local function stop()
  removeEvent(scheduler)
  scheduler = nil
  MiniBotScheduler.stop()
  local player = g_game.getLocalPlayer()
  if state and state.walking and player and player:isAutoWalking() then
    player:stopAutoWalk()
  end
  state = nil
  setPower(false)
end

local function updateProfile()
  local p = g_game.getLocalPlayer()
  if not p then return end
  local profile = window.profilePanel
  profile.profileName:setText(p:getName())
  profile.profileVocation:setText(p:getVocationNameByClientId())
  profile.profileLevel:setText('Level ' .. p:getLevel())
  profile.vitals:setText(string.format('HP %d%%   MP %d%%', p:getHealthPercent(),
    100 * p:getMana() / math.max(1, p:getMaxMana())))
  local seconds = math.floor((g_clock.millis() - openedAt) / 1000)
  profile.elapsed:setText(string.format('%s:%02d', formatTimeBySeconds(seconds), seconds % 60))
  profile.presetLabel:setText('Preset ' .. saved.slot)
end

local function collect()
  for index, row in pairs(rows) do
    local rule = draft.rules[index]
    rule.active = row.active:isChecked()
    rule.action = row.action:getText():trim()
    rule.threshold = row.threshold:getValue()
    rule.priority = row.priority:getValue()
  end
end

local function addRow(index, label, column)
  local rule = draft.rules[index]
  local row = g_ui.createWidget(column and 'MiniBotHealSlot' or 'MiniBotRow', column or body)
  rows[index] = row
  row.active:setText(label)
  row.active:setChecked(rule.active)
  row.action:setText(rule.action)
  row.threshold:setValue(rule.threshold)
  row.priority:setValue(rule.priority)
  row.priority:setTooltip('Priority from 1 (first) to 9 (last)')
  if column then
    row.active:setTooltip('Enable rule ' .. index)
    row.action:setTooltip(rule.kind == 'spell' and 'Spell words' or 'Item ID')
    row.threshold:setTooltip('Use at or below this HP percentage')
    local function preview()
      local action = row.action:getText():trim()
      if rule.kind == 'spell' then
        local spell = Spells.getSpellDataByWords(action:lower())
        row.spell:setVisible(spell ~= nil)
        if spell then
          row.spell:setImageSource(SpelllistSettings.Default.iconFile)
          row.spell:setImageClip(Spells.getSpellImageClip(spell, 'Default'))
        end
      else
        local id = tonumber(action)
        row.item:setItemId(id and id >= 100 and id <= 65535 and id % 1 == 0 and id or 0)
      end
    end
    row.action.onTextChange = preview
    preview()
  end
end

local function note(text)
  local label = g_ui.createWidget('MiniBotNote', body)
  label:setText(text)
  return label
end

local function tool(parent, text, fn)
  local control = g_ui.createWidget('MiniBotTool', parent)
  control:setText(text)
  control.onClick = fn
  return control
end

local function routeEditor()
  local walk = g_ui.createWidget('CheckBox', body)
  walk:setText('Loop waypoints while out of combat')
  walk:setChecked(draft.walk)
  walk.onCheckChange = function(_, checked) draft.walk = checked end
  note('Stand on a tile and add it to the route. Use reachable points on the same floor.')
  local controls = g_ui.createWidget('MiniBotTools', body)
  local list = note('')
  list:setHeight(190)
  local function refresh()
    local points = {}
    for i = math.max(1, #draft.route - 8), #draft.route do
      local pos = draft.route[i]
      points[#points + 1] = string.format('%02d      %d, %d, %d', i, pos.x, pos.y, pos.z)
    end
    list:setText(#points == 0 and 'No waypoints' or table.concat(points, '\n'))
  end
  tool(controls, 'Add position', function()
    local pos = g_game.getLocalPlayer():getPosition()
    if draft.route[1] and pos.z ~= draft.route[1].z then return status('Different floor') end
    table.insert(draft.route, { x = pos.x, y = pos.y, z = pos.z })
    refresh()
  end)
  tool(controls, 'Undo last', function()
    if #draft.route > 0 then table.remove(draft.route) end
    refresh()
  end)
  refresh()
end

local render
local function loadSlot(slot)
  draft = table.recursivecopy(saved.slots[tostring(slot)] or defaults())
  draft.slot = slot
end

local function presets()
  note('Load a preset to replace the current draft. Apply & Save makes it active for this character.')
  local controls = g_ui.createWidget('MiniBotTools', body)
  for i = 1, 4 do
    tool(controls, 'Preset ' .. i, function()
      loadSlot(i)
      render()
    end)
  end
  note('Editing preset ' .. draft.slot .. '     /     Saved active preset ' .. saved.slot)
  tool(g_ui.createWidget('MiniBotTools', body), 'Restore defaults', function()
    local slot = draft.slot
    draft = defaults()
    draft.slot = slot
    status('Defaults in draft')
  end)
end

render = function()
  rows = {}
  body:destroyChildren()
  for i, tab in ipairs(window.tabs:getChildren()) do tab:setOn(i == selectedTab) end
  window.mainBackground.title:setText(tabs[selectedTab][1] .. '     /     Preset ' .. draft.slot)
  if selectedTab == 1 then
    local grid = g_ui.createWidget('MiniBotHealTable', body)
    for i, label in ipairs({ 'Spell healing', 'Potion healing', 'Rune healing' }) do
      local column = g_ui.createWidget('MiniBotHealColumn', grid)
      g_ui.createWidget('MiniBotHeading', column):setText(label)
      for j = 1, 3 do addRow((i - 1) * 3 + j, '', column) end
    end
    note('Enter spell words or an item ID. Set HP (%) and priority (1 first), then check the rules to enable.\nItems must be in your inventory or open containers.')
  elseif selectedTab == 2 then
    note('Mana potion ID below the MP threshold. Haste spell above the MP threshold. Priority is on the right.')
    addRow(10, 'Mana potion')
    addRow(11, 'Haste')
  elseif selectedTab == 3 then
    note('Cast a spell on your current monster target. Enter the words, minimum MP (%) and priority.')
    addRow(12, 'Attack spell')
  elseif selectedTab == 4 then
    routeEditor()
  elseif selectedTab == 5 then
    note('Enter the food item ID, interval in seconds and priority.')
    addRow(13, 'Eat food')
  else
    presets()
  end
end

function resetDraft()
  loadSlot(saved.slot)
  render()
  status('Draft restored')
end

function apply()
  collect()
  for i, rule in ipairs(draft.rules) do
    if rule.active then
      local item = rule.kind == 'potion' or rule.kind == 'mana' or rule.kind == 'rune' or rule.kind == 'food'
      local id = tonumber(rule.action)
      if rule.action == '' or (item and (not id or id < 100 or id > 65535 or id % 1 ~= 0)) then
        return status('Invalid ' .. rule.kind .. ' #' .. i)
      end
    end
  end
  if draft.walk and #draft.route < 2 then return status('Add two waypoints') end
  stop()
  saved.slot = draft.slot
  saved.slots[tostring(saved.slot)] = table.recursivecopy(draft)
  g_settings.set(storageKey, json.encode(saved))
  g_settings.save()
  updateProfile()
  render()
  status('Saved - BOT OFF')
end

function togglePower()
  if state then
    stop()
    return status('Stopped')
  end
  local config = saved.slots[tostring(saved.slot)]
  if not config then return status('Apply a preset first') end
  local nextState = MiniBotScheduler.create(config)
  if not nextState.route and #nextState.rules == 0 then return status('No rules enabled') end
  MiniBotScheduler.start(nextState)
  state = nextState
  setPower(true)
  status('Running preset ' .. saved.slot)
  scheduler = cycleEvent(function()
    local player = g_game.getLocalPlayer()
    if not player or player:isDead() then return stop() end
    local ok, err = pcall(MiniBotScheduler.tick, state, player)
    if not ok then
      stop()
      status('Stopped on error')
      g_logger.error('[MiniBot] ' .. tostring(err))
    end
  end, 250)
end

function hide()
  removeEvent(profileEvent)
  profileEvent = nil
  window:hide()
  button:setOn(false)
end

function show()
  local player = g_game.getLocalPlayer()
  if not player or window:isVisible() then return end
  if not saved then
    storageKey = 'miniBotV1_' .. g_game.getWorldName() .. '_' .. player:getName()
    local ok, data = pcall(json.decode, g_settings.getString(storageKey, '{}'))
    saved = ok and type(data) == 'table' and data.slots and data or { slot = 1, slots = {} }
    openedAt = g_clock.millis()
    loadSlot(saved.slot)
    render()
    status('Ready')
  end
  for i, tab in ipairs(window.tabs:getChildren()) do tab.tabIcon:setItemId(tabs[i][2]) end
  window.profilePanel.outfit:setOutfit(player:getOutfit())
  updateProfile()
  profileEvent = cycleEvent(updateProfile, 1000)
  window:show()
  window:raise()
  window:focus()
  button:setOn(true)
end

local function logout()
  stop()
  hide()
  storageKey, saved, draft = nil, nil, nil
  selectedTab = 1
end

function init()
  g_ui.importStyle('widgets.otui')
  window = g_ui.loadUI('minibot', rootWidget)
  body = window.mainBackground.body
  footer = window.footerPanel
  setPower(false)
  button = modules.game_mainpanel.addSpecialToggleButton('miniBotButton', 'MiniBot',
    '/images/options/button_empty', function()
      if window:isVisible() then hide() else show() end
    end)
  button:setText('M')
  button:setFont('Verdana Bold-13px')
  button:setColor('#ffd380')
  for i, def in ipairs(tabs) do
    local tab = g_ui.createWidget('MiniBotTab', window.tabs)
    tab:setText(def[1])
    tab.onClick = function()
      collect()
      selectedTab = i
      render()
    end
  end
  connect(g_game, { onGameEnd = logout, onGameStart = logout })
end

function terminate()
  disconnect(g_game, { onGameEnd = logout, onGameStart = logout })
  logout()
  window:destroy()
  button:destroy()
end
