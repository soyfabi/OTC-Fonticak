-- MiniBot's priority queue adapted to OTC's player and inventory APIs.
-- Each activation owns its timers and route cursor.
MiniBotScheduler = {}

-- Older builds still use the Lua executor. On native builds the same priority
-- queue calls one check per rule, without starting a second timer.
local native = g_minibot
local slots = { spell = 'HealthSpell', potion = 'HealthItem', rune = 'HealthRune', mana = 'ManaItem' }

local function configureNative(rule, index)
  if rule.kind == 'haste' then
    native.setAutoHaste(true, 0, rule.threshold, 1000000, { words = rule.action })
    return native.checkHaste
  elseif rule.kind == 'food' then
    native.setFoodId(tonumber(rule.action))
    native.setFoodIntervalSeconds(rule.threshold)
    native.setEat(true)
    return native.checkEat
  end
  local slot = slots[rule.kind]
  if not slot then return end
  if index > 1 or rule.kind == 'rune' then slot = slot .. index end
  local value = rule.kind == 'spell' and { words = rule.action } or tonumber(rule.action)
  native['set' .. slot](value, rule.threshold)
  return native['check' .. slot]
end

function MiniBotScheduler.start(state)
  if not native then return end
  native.reset()
  local counts = {}
  for _, entry in ipairs(state.rules) do
    local kind = entry.rule.kind
    counts[kind] = (counts[kind] or 0) + 1
    entry.check = configureNative(entry.rule, counts[kind])
  end
  native.setSystemEnabled(true)
end

function MiniBotScheduler.stop()
  if native then native.reset() end
end

local function percent(value, maximum)
  return maximum > 0 and value * 100 / maximum or 100
end

local function eligible(rule, player, hp, mp)
  if rule.kind == 'mana' then
    return mp <= rule.threshold
  elseif rule.kind == 'haste' then
    return mp >= rule.threshold and not player:hasState(PlayerStates.Haste)
  elseif rule.kind == 'attack' then
    local target = g_game.getAttackingCreature()
    return target and target:isMonster() and mp >= rule.threshold
  elseif rule.kind == 'food' then
    return true
  end
  return hp <= rule.threshold
end

local function perform(rule, player)
  if rule.kind == 'spell' or rule.kind == 'haste' or rule.kind == 'attack' then
    g_game.talk(rule.action)
  else
    local item = g_game.findPlayerItem(tonumber(rule.action), -1)
    if not item then return false end
    if rule.kind == 'food' then
      g_game.use(item)
    else
      g_game.useWith(item, player)
    end
  end
  return true
end

local function walkRoute(state, player)
  local route = state.route
  if not route or player:isAutoWalking() or player:isWalking() or g_game.getAttackingCreature() then
    return
  end
  state.walking = false
  local pos = player:getPosition()
  local point = route[state.index]
  if pos.z ~= point.z then return end
  if pos.x == point.x and pos.y == point.y then
    state.index = state.index % #route + 1
    return
  end
  state.walking = player:autoWalk(point)
end

function MiniBotScheduler.create(config)
  local state = { rules = {}, index = 1, nextWalk = 0 }
  for i, rule in ipairs(config.rules) do
    if rule.active then
      table.insert(state.rules, { rule = rule, order = i, ready = 0 })
    end
  end
  table.sort(state.rules, function(a, b)
    if a.rule.priority == b.rule.priority then return a.order < b.order end
    return a.rule.priority < b.rule.priority
  end)
  if config.walk and #config.route > 0 then state.route = config.route end
  return state
end

function MiniBotScheduler.tick(state, player)
  if player:isDead() or player:getHealth() <= 0 then return end
  local now = g_clock.millis()
  local hp = percent(player:getHealth(), player:getMaxHealth())
  local mp = percent(player:getMana(), player:getMaxMana())
  if now >= (state.nextAction or 0) then
    for _, entry in ipairs(state.rules) do
      local rule = entry.rule
      local acted = false
      if now >= entry.ready then
        if entry.check then
          acted = entry.check()
        elseif eligible(rule, player, hp, mp) then
          acted = perform(rule, player)
        end
      end
      if acted then
        entry.ready = now + (rule.kind == 'food' and rule.threshold * 1000 or 2000)
        state.nextAction = now + 1000
        break
      end
    end
  end
  if now >= state.nextWalk then
    state.nextWalk = now + 1000
    walkRoute(state, player)
  end
end
