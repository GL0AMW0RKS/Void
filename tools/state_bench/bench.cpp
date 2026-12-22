// G5/G8: native representation experiment. Compile with -std=c++17 -O3 -pthread.
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <iostream>
#include <limits>
#include <random>
#include <set>
#include <string>
#include <thread>
#include <vector>

using Word = uint32_t;
constexpr Word units = 100000, ticks = 120, teams = 32, queries = 64;
constexpr Word missing = std::numeric_limits<Word>::max();
#ifdef GENERATED_PLAN
#include "plan.hpp"
#else
struct Unit { Word id, team, hp, x, y, dx, dy; };
#endif

struct Scan {
    void finish(const std::vector<Unit>&) {}
    void add(const Unit&) {}
    void remove(const Unit&) {}
    Word weakest(const std::vector<Unit>& rows, Word team) const {
        std::pair<Word, Word> best{missing, missing};
        for (const auto& u : rows)
            if (u.team == team) best = std::min(best, {u.hp, u.id});
        return best.second;
    }
};

struct Indexed {
    void finish(const std::vector<Unit>&) {}
    std::array<std::set<std::pair<Word, Word>>, teams> by_team;
    void add(const Unit& u) { by_team[u.team].emplace(u.hp, u.id); }
    void remove(const Unit& u) { by_team[u.team].erase({u.hp, u.id}); }
    Word weakest(const std::vector<Unit>&, Word team) const {
        const auto& group = by_team[team];
        return group.empty() ? missing : group.begin()->second;
    }
};


// Same materialized answer and invalidation policy as the generated plan.
struct Cached {
    std::array<uint64_t, teams> best;
    bool dirty = false;
    Cached() { best.fill(UINT64_MAX); }
    static uint64_t key(const Unit& u) { return (uint64_t(u.hp) << 32) | u.id; }
    void add(const Unit& u) { best[u.team] = std::min(best[u.team], key(u)); }
    void remove(const Unit& u) { dirty |= best[u.team] == key(u); }
    void finish(const std::vector<Unit>& rows) {
        if (dirty) {
            best.fill(UINT64_MAX);
            for (const auto& u : rows) add(u);
            dirty = false;
        }
    }
    Word weakest(const std::vector<Unit>&, Word team) const { return Word(best[team]); }
};

struct EagerMotion {
    explicit EagerMotion(size_t) {}
    void advance(std::vector<Unit>& rows) {
        for (auto& u : rows) { u.x += u.dx; u.y += u.dy; }
    }
    void after_replace(Unit&, size_t) {}
    void publish(std::vector<Unit>&) {}
};

// Handwritten elapsed-tick reference for the same optimization.
struct CachedMotion {
    Word tick = 0;
    std::vector<Word> born;
    explicit CachedMotion(size_t n) : born(n) {}
    void advance(std::vector<Unit>&) { ++tick; }
    void after_replace(Unit&, size_t slot) { born[slot] = tick; }
    void publish(std::vector<Unit>& rows) {
        for (size_t i = 0; i < rows.size(); ++i) {
            Word age = tick - born[i];
            rows[i].x += age * rows[i].dx;
            rows[i].y += age * rows[i].dy;
            born[i] = tick;
        }
    }
};

// Independent C++ implementation of the batch-only coordinate representation.
struct BatchMotion {
    Word elapsed = 0;
    explicit BatchMotion(size_t) {}
    void advance(std::vector<Unit>&) { ++elapsed; }
    void after_replace(Unit& u, size_t) {
        u.x -= elapsed * u.dx;
        u.y -= elapsed * u.dy;
    }
    void publish(std::vector<Unit>& rows) {
        if (elapsed == 0) return;
        for (Unit& u : rows) {
            u.x += elapsed * u.dx;
            u.y += elapsed * u.dy;
        }
        elapsed = 0;
    }
};

struct Result {
    std::vector<Word> answers, state;
    std::vector<uint64_t> observations;
    double ms;
};

template<class Plan, class Motion = EagerMotion>
Result run(bool parallel, Word observe_every) {
    auto start = std::chrono::steady_clock::now();
    std::mt19937 rng(20261211);
    Word next_id = 0;
    auto spawn = [&]() -> Unit {
        return {next_id++, Word(rng()%teams), Word(rng()%1000), Word(rng()),
                Word(rng()), Word(rng()%9), Word(rng()%9)};
    };
    Result out;
    out.answers.resize(ticks * queries);
    std::vector<Unit> rows(units);
    Plan plan;
    Motion motion(units);
    for (auto& u : rows) { u = spawn(); plan.add(u); }
    for (Word t = 0; t < ticks; ++t) {
        motion.advance(rows);
        for (Word i = 0; i < 48; ++i) {
            auto slot = rng()%units;
            auto& u = rows[slot];
            plan.remove(u);
            if (i < 32) u.hp = rng()%1000;
            else {
                u = spawn();
                motion.after_replace(u, slot);
            }
            plan.add(u);
        }
        if (observe_every && (t+1) % observe_every == 0) {
            motion.publish(rows);
            uint64_t positions = 0;
            for (const auto& row : rows)
                positions += (uint64_t(row.x) << 32) ^ row.y;
            out.observations.push_back(positions);
        }
        plan.finish(rows);
        std::array<Word, queries> groups;
        for (auto& group : groups) group = rng()%teams;
        auto query = [&](Word lo, Word hi) {
            for (Word i = lo; i < hi; ++i)
                out.answers[t * queries + i] = plan.weakest(rows, groups[i]);
        };
        if (parallel) {
            std::thread worker(query, 0, queries/2);
            query(queries/2, queries);
            worker.join();
        } else query(0, queries);
    }
    motion.publish(rows);
    out.ms = std::chrono::duration<double, std::milli>(
        std::chrono::steady_clock::now() - start).count();
    out.state.reserve(units * 7);
    for (const auto& u : rows)
        out.state.insert(out.state.end(), {u.id,u.team,u.hp,u.x,u.y,u.dx,u.dy});
    return out;
}

#ifdef GENERATED_PLAN
// Observe midway, change a rate, replace another slot, then observe twice.
bool verify_motion() {
    std::vector<Unit> rows{{1, 0, 1, UINT32_MAX, 4, 2, 3},
                           {2, 0, 9, 17, 19, 7, 5}};
    GeneratedMotion motion(rows.size());
    motion.advance(rows);
    motion.materialize(rows[0], 0);
    if (rows[0].x != 1 || rows[0].y != 7) return false;
    rows[0].dx = 5;
    rows[1] = {3, 1, 10, 2, 4, 6, 8};
    motion.replaced(1);
    motion.advance(rows);
    motion.publish(rows);
    motion.publish(rows);
    return rows[0].x == 6 && rows[0].y == 10 && rows[1].x == 8 && rows[1].y == 12;
}
#endif


int main(int argc, char** argv) {
    bool study = argc == 2 && std::string(argv[1]) == "--observe";
    if (argc > 1 && !study) return 2;
#ifdef GENERATED_PLAN
    if (!verify_motion()) {
        std::cerr << "tick materialization mismatch\n";
        return 1;
    }
#endif
    using Runner = Result (*)(bool, Word);
    std::vector<std::pair<std::string, Runner>> plans{
        {"scan", run<Scan>}, {"ordered-set", run<Indexed>}, {"cached-cpp", run<Cached>},
        {"motion-cpp", run<Cached, CachedMotion>}, {"batch-cpp", run<Cached, BatchMotion>}
#ifdef GENERATED_PLAN
        , {"generated", run<Generated>}, {"generated-motion", run<Generated, GeneratedMotion>},
          {"generated-batch", run<Generated, GeneratedBatchMotion>}
#endif
    };
    const std::vector<Word> periods = study ? std::vector<Word>{0, 16, 4, 1} : std::vector<Word>{0};
    for (Word period : periods) {
        Result reference = run<Scan>(false, period);
        for (bool parallel : {false, true}) {
            if (study && parallel) continue;
            std::vector<std::vector<double>> samples(plans.size());
            for (size_t rep = 0; rep < 5; ++rep) {
                for (size_t j = 0; j < plans.size(); ++j) {
                    size_t i = (rep+j) % plans.size();
                    auto r = plans[i].second(parallel, period);
                    if (r.answers != reference.answers || r.state != reference.state ||
                        r.observations != reference.observations) {
                        std::cerr << plans[i].first << " mismatch\n";
                        return 1;
                    }
                    samples[i].push_back(r.ms);
                }
            }
            for (size_t i = 0; i < plans.size(); ++i) {
                auto& v = samples[i];
                std::sort(v.begin(), v.end());
                std::cout << "observe_every=" << period << " " << (parallel ? 2 : 1) << " threads " << plans[i].first
                          << " median_ms=" << v[2] << " range=" << v.front()
                          << ".." << v.back() << " speedup=" << samples[0][2]/v[2] << std::endl;
            }
        }
    }
}
