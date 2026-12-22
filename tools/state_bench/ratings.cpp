// External FoodRatings example. ID is the lexical rank in the fixed food catalog.
#include "plan.hpp"
#include <iostream>
int main() {
    enum { bulgogi, kimchi, miso, moussaka, ramen, sushi };
    enum { greek, japanese, korean };
    std::vector<Food> rows{{korean,bulgogi,7}, {korean,kimchi,9}, {japanese,miso,12},
                           {greek,moussaka,15}, {japanese,ramen,14}, {japanese,sushi,8}};
    Generated plan;
    for (const auto& row : rows) plan.add(row);
    auto query = [&](uint32_t group) {
        plan.finish(rows);
        return plan.highest(rows, group);
    };
    auto change = [&](uint32_t id, uint32_t rating) {
        plan.remove(rows[id]);
        rows[id].rating = rating;
        plan.add(rows[id]);
    };
    if (query(korean) != kimchi || query(japanese) != ramen) return 1;
    change(sushi, 16);
    if (query(japanese) != sushi) return 1;
    change(ramen, 16);
    if (query(japanese) != ramen) return 1;
    // Force invalidation of the current winner, then empty the collection.
    change(ramen, 1);
    if (query(japanese) != sushi) return 1;
    for (const auto& row : rows) plan.remove(row);
    rows.clear();
    if (query(japanese) != UINT32_MAX) return 1;
    std::cout << "FoodRatings passed\n";
}
