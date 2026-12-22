// All implementations use the same non-inlined x86-64 C ABI.
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <vector>

using Word = uint64_t;
extern "C" Word paths(Word);
extern "C" Word weighted(Word);

__attribute__((noinline)) Word doubling(Word n) {
    if (n < 2) return n;
    Word a = 1, b = 1;
    for (int bit = 62 - __builtin_clzll(n); bit >= 0; --bit) {
        Word even = a * (2*b - a);
        Word odd = a*a + b*b;
        bool set = (n >> bit) & 1;
        a = set ? odd : even;
        b = set ? even + odd : odd;
    }
    return a;
}

// Independent implementation of the same reduced-polynomial formula.
__attribute__((noinline)) Word polynomial(Word n) {
    if (n < 2) return n;
    unsigned leading = __builtin_clzll(n);
    Word bits = n << leading;
    Word u = 0, v = 1;
    for (unsigned left = 63-leading; left; --left) {
        bits <<= 1;
        Word p = u*u + v*v;
        Word q = v*(2*u+v);
        bool set = bits >> 63;
        u = set ? q : p;
        v = set ? p+q : q;
    }
    return v;
}

struct Pair { Word u, v; };
constexpr auto seeds = [] {
    std::array<Pair, 512> table{};
    Pair value{1, 0};
    for (auto& pair : table) {
        pair = value;
        value = {value.v, value.u + value.v};
    }
    return table;
}();

__attribute__((noinline)) Word seeded(Word n) {
    if (n < seeds.size()) return seeds[n].v;
    unsigned leading = __builtin_clzll(n);
    Word bits = n << leading;
    auto [u, v] = seeds[bits >> 55];
    bits <<= 8;
    for (unsigned left = 55-leading; left; --left) {
        bits <<= 1;
        Word p = u*u + v*v;
        Word q = v*(2*u+v);
        bool set = bits >> 63;
        u = set ? q : p;
        v = set ? p+q : q;
    }
    return v;
}

constexpr Pair combine(Pair a, Pair b) {
    return {a.u*b.u + a.v*b.v, a.v*b.u + (a.u+a.v)*b.v};
}

constexpr auto powers = [] {
    std::array<std::array<Pair, 256>, 8> digits{};
    Pair step{0, 1};
    for (auto& table : digits) {
        Pair value{1, 0};
        for (auto& pair : table) {
            pair = value;
            value = combine(value, step);
        }
        step = value;
    }
    return digits;
}();

__attribute__((noinline)) Word bytewise(Word n) {
    Pair value = powers[0][n & 255];
    for (unsigned i = 1; (n >>= 8); ++i)
        value = combine(value, powers[i][n & 255]);
    return value.v;
}

using Kernel = Word (*)(Word);
static volatile Word sink;

__attribute__((noinline)) double measure(Kernel kernel, const std::vector<Word>& inputs) {
    auto start = std::chrono::steady_clock::now();
    Word sum = 0;
    for (Word n : inputs) sum += kernel(n);
    sink = sum;
    auto elapsed = std::chrono::steady_clock::now() - start;
    return std::chrono::duration<double, std::nano>(elapsed).count() / inputs.size();
}

int main() {
    Word previous = 3, current = 3;
    for (Word i = 0; i < 10000; ++i) {
        if (weighted(i) != previous) return 1;
        Word next = 5*current - 2*previous;
        previous = current;
        current = next;
    }
    for (Word n = 0; n < 1025; ++n)
        if (paths(n) != doubling(n) || paths(n) != seeded(n)) return 3;
    for (unsigned bit = 1; bit <= 63; ++bit) {
        Word n = (Word(1) << bit) - 1;
        if (paths(n) != doubling(n) || paths(n) != bytewise(n)) return 4;
    }
    std::vector<Word> inputs(65536);
    Word seed = 20261211;
    for (auto& n : inputs) {
        seed = seed*6364136223846793005ULL + 1;
        n = (seed >> 32) % 1000000001;
        if (paths(n) != doubling(n) || paths(n) != polynomial(n) || paths(n) != seeded(n) || paths(n) != bytewise(n)) return 2;
    }
    Kernel kernels[] = {doubling, polynomial, seeded, bytewise, paths};
    const char* labels[] = {"doubling", "polynomial", "seeded", "bytewise"};
    std::vector<double> samples[5];
    unsigned wins[4] = {};
    int order[] = {0, 1, 2, 3, 4};
    for (unsigned round = 0; round < 120; ++round) {
        for (int index : order)
            samples[index].push_back(measure(kernels[index], inputs));
        for (int i = 0; i < 4; ++i)
            wins[i] += samples[4].back() < samples[i].back();
        std::next_permutation(order, order + 5);
    }
    auto median = [](std::vector<double>& times) {
        std::sort(times.begin(), times.end());
        return (times[59] + times[60])/2;
    };
    double actual = median(samples[4]);
    std::printf("Void %.3f ns/call\n", actual);
    for (int i = 0; i < 4; ++i) {
        double reference = median(samples[i]);
        std::printf("C++ %s %.3f ns/call, Void %.3fx, wins %u/120\n",
                    labels[i], reference, reference/actual, wins[i]);
    }
}
