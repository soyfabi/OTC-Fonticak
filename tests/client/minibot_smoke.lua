-- Run after loading game_minibot in an offline client with an isolated write directory.
assert(not g_game.isOnline())
local bot = assert(g_minibot)
local spell = { words = 'exura', id = 1, groups = { 2 } }
bot.reset()
assert(not bot.isSystemEnabled())

local checks = {}
local function configure(name, ...)
  assert(bot['set' .. name], name)(...)
  checks[name] = assert(bot['check' .. name], name)
end

for _, suffix in ipairs({ '', '2', '3', '4' }) do
  configure('HealthSpell' .. suffix, spell, 70)
end
for i = 1, 3 do
  configure('HealthItem' .. (i == 1 and '' or i), 266, 50)
  configure('HealthRune' .. i, 3160, 35)
end
configure('ManaItem', 268, 50)
for _, slot in ipairs({ 'Ring', 'Ring2', 'Amulet', 'Amulet2' }) do
  configure(slot, 3051, 60, 70)
  configure(slot .. 'Unequip', true)
end
configure('Arrows', 3447, 10, 50)
configure('Idle', true)
bot.setIdleIntervalMinutes(5)
bot.setIdleIntervalSeconds(60)
configure('Eat', true)
bot.setFoodId(3577)
bot.setFoodIntervalSeconds(30)
bot.setAutoHaste(true, 10, 20, 1000000, { words = 'utani hur' })
configure('HealParalyze', true, 10, 20, 1000000, spell)
checks.Haste = bot.checkHaste
checks.Invisible = bot.checkInvisible
assert(GroupHealing.AreaHealing == GroupHealing.AreaSpellHealing)
assert(GroupHealing.TargetSpellHealing == 1 and GroupHealing.TargetItemHealing == 2)
bot.setGroupHealing({ words = 'exura sio' }, {}, 0, GroupHealing.TargetSpellHealing, 75)
bot.clearGroups()
bot.addGroup('Example')
bot.setGroupHealSortMode(0)
bot.setGroupHealSecondarySort(2)
bot.setGroupHealUseListOrder(true)
bot.setGroupHealingVocationPriorities('4=1,8=1,1=2')
checks.Group = bot.checkGroup
bot.resetEvents()
bot.setSystemEnabled(true)
assert(bot.isSystemEnabled())
for name, check in pairs(checks) do
  assert(check() == false, name .. ' should not perform offline actions')
end
bot.setSystemEnabled(false)
assert(not bot.isSystemEnabled())

local scheduler = modules.game_minibot.MiniBotScheduler
local config = { rules = {} }
for _, kind in ipairs({ 'spell', 'potion', 'rune', 'mana', 'haste', 'food' }) do
  local count = (kind == 'spell' or kind == 'potion' or kind == 'rune') and 3 or 1
  for i = 1, count do
    table.insert(config.rules, { kind = kind, action = '266', active = true, priority = i, threshold = 60 })
  end
end
local state = scheduler.create(config)
scheduler.start(state)
assert(bot.isSystemEnabled())
for _, entry in ipairs(state.rules) do
  assert(type(entry.check) == 'function' and entry.check() == false)
end
scheduler.stop()
assert(not bot.isSystemEnabled())
print('MiniBot native smoke test passed')
