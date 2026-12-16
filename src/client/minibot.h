#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

class MiniBot
{
public:
    void registerLuaFunctions();
    void reset();

private:
    struct Rule {
        std::string words;
        int item = 0;
        int hp = 100;
        int mp = 100;
        bool unequip = false;
    };

    void resetEvents();
    bool ready() const;
    bool heal(const Rule& rule);
    bool support(bool paralyze);
    bool checkEquipment(std::size_t index, bool remove);
    bool checkGroup();
    bool checkIdle();
    bool checkEat();
    bool checkArrows();
    bool cast(std::string words);
    bool useItem(int id);
    void setPriorities(const std::string& text);

    bool m_enabled = false;
    std::array<Rule, 4> m_spells;
    std::array<Rule, 3> m_potions;
    std::array<Rule, 3> m_runes;
    std::array<Rule, 4> m_equipment;
    Rule m_mana, m_haste, m_paralyze;
    int m_arrowId = 0, m_minArrows = 0, m_refill = 0;
    bool m_eat = false, m_idle = false;
    int m_foodId = 0, m_idleSeconds = 600, m_foodSeconds = 60;
    int64_t m_nextAction = 0, m_nextIdle = 0, m_nextFood = 0;

    Rule m_group;
    std::string m_areaWords;
    std::vector<std::string> m_names;
    std::array<int, 256> m_priorities{};
    int m_groupMode = 3, m_secondary = 0, m_groupType = 0;
    bool m_listOrder = false;
};

extern MiniBot g_minibot;
