// G5/G8. Same observable decimal stream as world.void, including final positions.
#include <algorithm>
#include <array>
#include <charconv>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif
#include <random>
#include <string_view>
#include <vector>

using Word = uint32_t;
struct Unit { Word id, team, hp, x, y, dx, dy; };

struct Output {
    std::array<char,65536> buf;
    size_t size = 0;
    void flush() {
        if (std::fwrite(buf.data(), 1, size, stdout) != size) std::exit(1);
        size = 0;
    }
    void line(Word v) {
        if (size + 11 > buf.size()) flush();
        char* end = std::to_chars(buf.data()+size, buf.data()+buf.size(), v).ptr;
        *end++ = '\n';
        size = end - buf.data();
    }
};

template<bool indexed>
void world() {
    Output output;
    std::mt19937 rng(20261211);
    Word id = 0;
    auto spawn = [&]() -> Unit {
        return {id++, Word(rng()%32), Word(rng()%1000), Word(rng()),
                Word(rng()), Word(rng()%9), Word(rng()%9)};
    };
    auto key = [](const Unit& u) { return (uint64_t(u.hp)<<32) | u.id; };
    std::array<uint64_t,32> best;
    best.fill(UINT64_MAX);
    auto add = [&](const Unit& u) {
        if constexpr (indexed) best[u.team] = std::min(best[u.team], key(u));
    };
    std::vector<Unit> rows(100000);
    for (auto& u : rows) { u = spawn(); add(u); }
    for (Word tick=1; tick<=120; ++tick) {
        if constexpr (!indexed)
            for (auto& u : rows) { u.x += u.dx; u.y += u.dy; }
        bool dirty = false;
        for (int i=0; i<48; ++i) {
            auto& u = rows[rng()%rows.size()];
            if constexpr (indexed) dirty |= best[u.team] == key(u);
            if (i<32) u.hp = rng()%1000;
            else {
                u = spawn();
                if constexpr (indexed) { u.x -= tick*u.dx; u.y -= tick*u.dy; }
            }
            add(u);
        }
        if (dirty) { best.fill(UINT64_MAX); for (auto& u : rows) add(u); }
        for (int q=0; q<64; ++q) {
            Word team = rng()%32;
            uint64_t winner = best[team];
            if constexpr (!indexed)
                for (auto& u : rows) if (u.team==team) winner = std::min(winner,key(u));
            output.line(Word(winner));
        }
    }
    for (auto& u : rows) {
        if constexpr (indexed) { u.x += 120*u.dx; u.y += 120*u.dy; }
        output.line(u.id); output.line(u.team); output.line(u.hp); output.line(u.x);
        output.line(u.y); output.line(u.dx); output.line(u.dy);
    }
    output.flush();
}

int main(int argc,char** argv) {
#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    if (argc==2 && std::string_view(argv[1])=="scan") world<false>();
    else if (argc==2 && std::string_view(argv[1])=="indexed") world<true>();
    else return 2;
}
