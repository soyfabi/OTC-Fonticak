#include "minibot.h"

#include "container.h"
#include "game.h"
#include "item.h"
#include "localplayer.h"
#include "map.h"
#include <framework/core/clock.h>
#include <framework/luaengine/luainterface.h>
#include <algorithm>
#include <cctype>
#include <sstream>
#include <stdexcept>
#include <tuple>

MiniBot g_minibot;

namespace {
enum GroupAction { NoHeal, TargetSpell, TargetItem, AreaSpell, TargetAndAreaSpell, TargetAndAreaItem };

void requireBotArgs(LuaInterface* lua, int count)
{
    if (lua->getTop() < count)
        throw std::invalid_argument("Missing MiniBot configuration arguments");
}

int64_t botTime() { return g_clock.millis(); }

int botPercent(const int value) { return std::clamp(value, 0, 100); }

int botItemId(const int id) { return id >= 100 && id <= 65535 ? id : 0; }

double botHealth()
{
    const auto player = g_game.getLocalPlayer();
    return player->getMaxHealth() ? 100.0 * player->getHealth() / player->getMaxHealth() : 100.0;
}

double botMana()
{
    const auto player = g_game.getLocalPlayer();
    return player->getMaxMana() ? 100.0 * player->getMana() / player->getMaxMana() : 100.0;
}

std::string botName(std::string name)
{
    for (char& c : name)
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return name;
}

std::string spellWords(LuaInterface* lua, int index)
{
    if (!lua->isTable(index))
        return lua->isString(index) ? lua->toString(index) : std::string{};
    lua->getField("words", index);
    auto words = lua->isString() ? lua->toString() : std::string{};
    lua->pop();
    return words;
}

ItemPtr botFindItem(int id)
{
    if (!id) return nullptr;
    if (auto item = g_game.findItemInContainers(id, -1, 0)) return item;
    const auto player = g_game.getLocalPlayer();
    for (int i = Otc::InventorySlotHead; i < Otc::LastInventorySlot; ++i) {
        auto item = player->getInventoryItem(static_cast<Otc::InventorySlot>(i));
        if (item && item->getId() == static_cast<uint32_t>(id)) return item;
    }
    return nullptr;
}
} // namespace

void MiniBot::reset()
{
    *this = MiniBot{};
}

void MiniBot::resetEvents()
{
    m_nextAction = m_nextFood = 0;
    m_nextIdle = botTime() + m_idleSeconds * 1000;
}

bool MiniBot::ready() const
{
    return m_enabled && g_game.canPerformGameAction() && g_game.getLocalPlayer()->getHealth() > 0
        && botTime() >= m_nextAction;
}

bool MiniBot::cast(std::string words)
{
    if (words.empty()) return false;
    m_nextAction = botTime() + 1000;
    g_lua.getGlobalField("g_minibot", "onSpellWords");
    const bool callback = g_lua.isFunction();
    g_lua.pop();
    if (callback)
        g_lua.callGlobalField("g_minibot", "onSpellWords", words);
    else
        g_game.talk(words);
    return true;
}

bool MiniBot::useItem(int id)
{
    const auto item = botFindItem(id);
    if (!item) return false;
    m_nextAction = botTime() + 1000;
    g_game.useWith(item, g_game.getLocalPlayer());
    return true;
}

bool MiniBot::heal(const Rule& rule)
{
    if (!ready() || botHealth() > rule.hp || botMana() > rule.mp) return false;
    return rule.item ? useItem(rule.item) : cast(rule.words);
}

bool MiniBot::support(bool paralyze)
{
    if (!ready()) return false;
    const auto player = g_game.getLocalPlayer();
    if (paralyze ? !player->isParalyzed() : (player->getStates() & Otc::IconHaste) != 0)
        return false;
    const auto& rule = paralyze ? m_paralyze : m_haste;
    return botHealth() >= rule.hp && botMana() >= rule.mp && cast(rule.words);
}

bool MiniBot::checkEat()
{
    if (!ready() || !m_eat || botTime() < m_nextFood) return false;
    const auto item = botFindItem(m_foodId);
    if (!item) return false;
    m_nextFood = botTime() + m_foodSeconds * 1000;
    m_nextAction = botTime() + 1000;
    g_game.use(item);
    return true;
}

bool MiniBot::checkIdle()
{
    if (!ready() || !m_idle || botTime() < m_nextIdle) return false;
    const auto player = g_game.getLocalPlayer();
    if (player->isWalking() || player->isAutoWalking()) return false;
    m_nextIdle = botTime() + m_idleSeconds * 1000;
    g_game.turn(player->getDirection() == Otc::North ? Otc::South : Otc::North);
    return true;
}

bool MiniBot::checkEquipment(size_t index, bool remove)
{
    const auto& rule = m_equipment[index];
    if (!ready() || !rule.item) return false;
    const auto slot = index < 2 ? Otc::InventorySlotRing : Otc::InventorySlotNecklace;
    const auto current = g_game.getLocalPlayer()->getInventoryItem(slot);
    const bool worn = current && current->getId() == static_cast<uint32_t>(rule.item);
    const bool needed = botHealth() <= rule.hp && botMana() <= rule.mp;
    if (remove) {
        if (!rule.unequip || needed || !worn) return false;
        for (const auto& [id, container] : g_game.getContainers()) {
            if (container && container->getItemsCount() < container->getCapacity()) {
                m_nextAction = botTime() + 500;
                g_game.move(current, container->getSlotPosition(container->getItemsCount()), 1);
                return true;
            }
        }
        return false;
    }
    if (!needed || worn) return false;
    const auto item = g_game.findItemInContainers(rule.item, -1, 0);
    if (!item) return false;
    m_nextAction = botTime() + 500;
    g_game.move(item, Position(0xffff, slot, 0), 1);
    return true;
}

bool MiniBot::checkArrows()
{
    if (!ready() || !m_arrowId || !m_refill) return false;
    const auto current = g_game.getLocalPlayer()->getInventoryItem(Otc::InventorySlotAmmo);
    if (current && (current->getId() != static_cast<uint32_t>(m_arrowId) || current->getCount() >= m_minArrows))
        return false;
    const auto item = g_game.findItemInContainers(m_arrowId, -1, 0);
    if (!item) return false;
    m_nextAction = botTime() + 500;
    g_game.move(item, Position(0xffff, Otc::InventorySlotAmmo, 0), std::min(item->getCount(), m_refill));
    return true;
}

void MiniBot::setPriorities(const std::string& text)
{
    m_priorities.fill(0);
    std::istringstream input(text);
    int vocation, priority;
    char separator;
    while (input >> vocation >> separator >> priority && separator == '=') {
        if (vocation >= 0 && vocation < 256 && priority > 0)
            m_priorities[vocation] = priority;
        if (!(input >> separator) || separator != ',') break;
    }
}

bool MiniBot::checkGroup()
{
    if (!ready() || !m_groupType) return false;
    const auto player = g_game.getLocalPlayer();
    const auto pos = player->getPosition();
    CreaturePtr target;
    std::tuple<size_t, int, double, int, uint32_t> best;
    int injured = 0;
    for (const auto& candidate : g_map.getSpectators(pos, false)) {
        if (!candidate || candidate == player || !candidate->isPlayer() || candidate->isDead()
            || candidate->getHealthPercent() > m_group.hp || !player->hasSight(candidate->getPosition()))
            continue;
        const auto shield = candidate->getShield();
        const auto it = std::find(m_names.begin(), m_names.end(), botName(candidate->getName()));
        if ((m_groupMode == 0 && it == m_names.end())
            || (m_groupMode == 2 && candidate->getEmblem() != Otc::EmblemGreen && candidate->getEmblem() != Otc::EmblemMember)
            || (m_groupMode == 3 && (shield < Otc::ShieldBlue || shield > Otc::ShieldYellowNoSharedExp)))
            continue;
        if (!g_map.isSightClear(pos, candidate->getPosition())) continue;
        ++injured;
        const int priority = m_priorities[candidate->getVocation()];
        const auto hp = candidate->getHealthPercent();
        // Remote players do not expose a level on 8.60. Break ties by HP and creature ID.
        const auto rank = std::make_tuple(m_listOrder ? static_cast<size_t>(it - m_names.begin()) : 0,
            priority ? priority : 1000, m_secondary == 2 ? pos.distance(candidate->getPosition()) : double(hp),
            int(hp), candidate->getId());
        if (!target || rank < best) {
            target = candidate;
            best = rank;
        }
    }
    if (!target) return false;
    if (m_groupType == AreaSpell || (injured > 1 && !m_areaWords.empty() &&
        (m_groupType == TargetAndAreaSpell || m_groupType == TargetAndAreaItem)))
        return cast(m_areaWords);
    if (m_groupType == TargetItem || m_groupType == TargetAndAreaItem) {
        const auto item = botFindItem(m_group.item);
        if (!item) return false;
        m_nextAction = botTime() + 1000;
        g_game.useWith(item, target);
        return true;
    }
    return !m_group.words.empty() && cast(m_group.words + " \"" + target->getName() + "\"");
}

void MiniBot::registerLuaFunctions()
{
    constexpr auto api = "g_minibot";
    g_lua.registerSingletonClass(api);
    g_lua.newTable();
    const auto groupConstant = [](const char* key, GroupAction action) {
        g_lua.pushInteger(action);
        g_lua.setField(key);
    };
    groupConstant("NoneGroupHealing", NoHeal);
    groupConstant("TargetSpellHealing", TargetSpell);
    groupConstant("TargetItemHealing", TargetItem);
    groupConstant("AreaSpellHealing", AreaSpell);
    groupConstant("AreaHealing", AreaSpell);
    groupConstant("TargetAreaSpellHealing", TargetAndAreaSpell);
    groupConstant("TargetAreaItemHealing", TargetAndAreaItem);
    g_lua.setGlobal("GroupHealing");
    g_lua.bindSingletonFunction(api, "reset", &MiniBot::reset, this);
    g_lua.bindSingletonFunction(api, "resetEvents", &MiniBot::resetEvents, this);
    g_lua.bindClassStaticFunction(api, "setSystemEnabled", [this](bool value) {
        if (value != m_enabled) resetEvents();
        m_enabled = value;
    });
    g_lua.bindClassStaticFunction(api, "isSystemEnabled", [this] { return m_enabled; });

    // Spell arguments are Lua tables containing words and client-specific metadata.
    for (size_t i = 0; i < m_spells.size(); ++i) {
        const std::string suffix = i ? std::to_string(i + 1) : "";
        g_lua.registerClassStaticFunction(api, "setHealthSpell" + suffix, [this, i](LuaInterface* lua) {
            requireBotArgs(lua, 2);
            m_spells[i] = { spellWords(lua, 1), 0, botPercent(lua->toInteger(2)) };
            lua->clearStack();
            return 0;
        });
        g_lua.bindClassStaticFunction(api, "checkHealthSpell" + suffix, [this, i] { return heal(m_spells[i]); });
    }
    const auto bindItem = [this, api](const std::string& name, Rule* rule, bool mana) {
        g_lua.bindClassStaticFunction(api, "set" + name, [rule, mana](int id, int threshold) {
            *rule = {};
            rule->item = botItemId(id);
            (mana ? rule->mp : rule->hp) = botPercent(threshold);
        });
        g_lua.bindClassStaticFunction(api, "check" + name, [this, rule] { return heal(*rule); });
    };
    bindItem("ManaItem", &m_mana, true);
    for (size_t i = 0; i < m_potions.size(); ++i) {
        const auto number = std::to_string(i + 1);
        bindItem(i ? "HealthItem" + number : "HealthItem", &m_potions[i], false);
        bindItem("HealthRune" + number, &m_runes[i], false);
    }
    for (bool paralyze : { false, true }) {
        g_lua.registerClassStaticFunction(api, paralyze ? "setHealParalyze" : "setAutoHaste",
            [this, paralyze](LuaInterface* lua) {
                requireBotArgs(lua, 5);
                auto& rule = paralyze ? m_paralyze : m_haste;
                rule = { lua->toBoolean(1) ? spellWords(lua, 5) : "", 0,
                    botPercent(lua->toInteger(2)), botPercent(lua->toInteger(3)) };
                lua->clearStack();
                return 0;
            });
    }
    g_lua.bindClassStaticFunction(api, "checkHaste", [this] { return support(true) || support(false); });
    g_lua.bindClassStaticFunction(api, "checkHealParalyze", [this] { return support(true); });
    g_lua.bindClassStaticFunction(api, "checkInvisible", [this] {
        return m_enabled && g_game.canPerformGameAction() && g_game.getLocalPlayer()->isInvisible();
    });

    const std::array<std::string, 4> slots = { "Ring", "Ring2", "Amulet", "Amulet2" };
    for (size_t i = 0; i < slots.size(); ++i) {
        g_lua.bindClassStaticFunction(api, "set" + slots[i], [this, i](int id, int hp, int mp) {
            auto& rule = m_equipment[i];
            rule.item = botItemId(id);
            rule.hp = botPercent(hp);
            rule.mp = botPercent(mp);
        });
        g_lua.bindClassStaticFunction(api, "set" + slots[i] + "Unequip", [this, i](bool value) {
            m_equipment[i].unequip = value;
        });
        for (bool remove : { false, true }) {
            g_lua.bindClassStaticFunction(api, "check" + slots[i] + (remove ? "Unequip" : ""),
                [this, i, remove] { return checkEquipment(i, remove); });
        }
    }
    g_lua.bindClassStaticFunction(api, "setArrows", [this](int id, int minimum, int refill) {
        m_arrowId = botItemId(id);
        m_minArrows = std::clamp(minimum, 0, 100);
        m_refill = std::clamp(refill, 0, 100);
    });
    g_lua.bindSingletonFunction(api, "checkArrows", &MiniBot::checkArrows, this);
    g_lua.bindClassStaticFunction(api, "setEat", [this](bool value) { m_eat = value; });
    g_lua.bindClassStaticFunction(api, "setFoodId", [this](int id) { m_foodId = botItemId(id); });
    g_lua.bindClassStaticFunction(api, "setFoodIntervalSeconds", [this](int sec) {
        m_foodSeconds = std::clamp(sec, 1, 3600);
    });
    g_lua.bindSingletonFunction(api, "checkEat", &MiniBot::checkEat, this);
    g_lua.bindClassStaticFunction(api, "setIdle", [this](bool value) { m_idle = value; });
    for (bool minutes : { false, true }) {
        g_lua.bindClassStaticFunction(api, minutes ? "setIdleIntervalMinutes" : "setIdleIntervalSeconds",
            [this, minutes](int interval) {
                const int seconds = minutes ? std::clamp(interval, 1, 1440) * 60 : std::clamp(interval, 1, 86400);
                if (m_idleSeconds != seconds) {
                    m_idleSeconds = seconds;
                    m_nextIdle = botTime() + seconds * 1000;
                }
            });
    }
    g_lua.bindSingletonFunction(api, "checkIdle", &MiniBot::checkIdle, this);

    g_lua.registerClassStaticFunction(api, "setGroupHealing", [this](LuaInterface* lua) {
        requireBotArgs(lua, 5);
        m_group = { spellWords(lua, 1), botItemId(lua->toInteger(3)), botPercent(lua->toInteger(5)) };
        m_areaWords = spellWords(lua, 2);
        m_groupType = lua->toInteger(4);
        if (m_groupType < NoHeal || m_groupType > TargetAndAreaItem) m_groupType = NoHeal;
        lua->clearStack();
        return 0;
    });
    g_lua.bindClassStaticFunction(api, "clearGroups", [this] { m_names.clear(); });
    g_lua.bindClassStaticFunction(api, "addGroup", [this](std::string name) {
        if (!name.empty()) m_names.push_back(botName(name));
    });
    g_lua.bindClassStaticFunction(api, "setGroupHealUseListOrder", [this](bool value) { m_listOrder = value; });
    g_lua.bindClassStaticFunction(api, "setGroupHealSortMode", [this](int mode) {
        m_groupMode = std::clamp(mode, 0, 3);
    });
    g_lua.bindClassStaticFunction(api, "setGroupHealSecondarySort", [this](int mode) { m_secondary = mode; });
    g_lua.bindSingletonFunction(api, "setGroupHealingVocationPriorities", &MiniBot::setPriorities, this);
    g_lua.bindSingletonFunction(api, "checkGroup", &MiniBot::checkGroup, this);
}
