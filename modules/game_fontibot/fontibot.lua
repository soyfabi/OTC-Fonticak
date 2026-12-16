local window
local updateEvent
local startTime, startExperience

local function updateBar(bar, value, maximum)
  bar:setPercent(maximum > 0 and value * 100 / maximum or 0)
  bar:setText(comma_value(value) .. ' / ' .. comma_value(maximum))
end

local function update()
  local player = g_game.getLocalPlayer()
  if not player then return end

  local profile = window.profile
  profile.characterName:setText(player:getName())
  profile.vocation:setText(player:getVocationNameByClientId())
  profile.level:setText(tr('Level') .. ' ' .. player:getLevel())
  profile.world:setText(g_game.getWorldName())

  local stats = window.stats
  updateBar(stats.health, player:getHealth(), player:getMaxHealth())
  updateBar(stats.mana, player:getMana(), player:getMaxMana())
  stats.progress:setPercent(player:getLevelPercent())
  stats.progress:setText(player:getLevelPercent() .. '%')

  local seconds = math.floor((g_clock.millis() - startTime) / 1000)
  local gained = player:getExperience() - startExperience
  local session = window.session
  session.elapsed:setText(string.format('%s:%02d', formatTimeBySeconds(seconds), seconds % 60))
  session.gained:setText(comma_value(gained))
  session.rate:setText(seconds > 0 and comma_value(math.floor(gained * 3600 / seconds)) or '0')

  local config, enabled, running = modules.game_bot.getConfigState()
  window.config:setText(config or tr('None'))
  window.power:setEnabled(config ~= nil)
  window.power:setOn(enabled)
  window.power:setText(enabled and 'BOT ON' or 'BOT OFF')
  window.power:setColor(running and '#82df85' or enabled and '#ffce73' or '#ff8979')
  window.power:setTooltip(enabled and not running and tr('Check Bot Hub for loading status or errors.') or '')
end

function resetSession()
  local player = g_game.getLocalPlayer()
  if not player then return end
  startTime = g_clock.millis()
  startExperience = player:getExperience()
  update()
end

function show()
  local player = g_game.getLocalPlayer()
  if not player then return end
  window.profile.portrait:setOutfit(player:getOutfit())
  if startTime then update() else resetSession() end
  window:show()
  window:raise()
  window:focus()
  if not updateEvent then
    updateEvent = cycleEvent(update, 1000)
  end
end

function hide()
  removeEvent(updateEvent)
  updateEvent = nil
  window:hide()
end

local function endSession()
  hide()
  startTime, startExperience = nil, nil
end

function init()
  window = g_ui.loadUI('fontibot', rootWidget)
  window.power.onClick = function()
    modules.game_bot.toggleEnabled()
    update()
  end
  connect(g_game, { onGameEnd = endSession, onGameStart = endSession })
end

function terminate()
  disconnect(g_game, { onGameEnd = endSession, onGameStart = endSession })
  endSession()
  window:destroy()
end
