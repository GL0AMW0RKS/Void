// Time identical inputs at three reuse distances. The tuned version computes
// one term per run and accounts for the final, potentially shorter run.
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <vector>

using Word = int64_t;
extern "C" Word sample(Word count, Word period);

static constexpr Word transform(Word n) {
    Word value = 1;
    for (Word step = 0; step < n; ++step)
        value = (value * 13 + step) % 100003;
    return value + 7;
}

__attribute__((noinline)) Word tuned(Word count, Word period) {
    Word total = 0;
    for (Word i = 0; i < count; i += period)
        total += transform(2000 + i / period) * std::min(period, count - i);
    return total;
}

// Same prefix reuse as the compiler, plus run-length aggregation.
__attribute__((noinline)) Word prefix(Word count, Word period) {
    Word total = 0, value = 1, step = 0;
    for (Word end = 2000, i = 0; i < count; i += period, ++end) {
        for (; step < end; ++step)
            value = (value * 13 + step) % 100003;
        total += (value + 7) * std::min(period, count - i);
    }
    return total;
}

// Also peel the initial prefix to avoid an inner-loop branch per run.
template<bool Precompute>
__attribute__((noinline)) Word peeled(Word count, Word period) {
    if (count <= 0) return 0;
    constexpr Word seed = transform(2000) - 7;
    Word value = Precompute ? seed : transform(2000) - 7;
    Word total = (value + 7) * std::min(count, period);
    for (Word step = 2000, i = period; i < count; i += period, ++step) {
        value = (value * 13 + step) % 100003;
        total += (value + 7) * std::min(period, count - i);
    }
    return total;
}

constexpr auto totals() {
    std::array<Word,4097> result{};
    Word value = transform(2000) - 7;
    for (Word i = 0; i < 4096; ++i) {
        result[i+1] = result[i] + value + 7;
        value = (value * 13 + 2000+i) % 100003;
    }
    return result;
}

static constexpr auto values = totals();

__attribute__((noinline)) Word table(Word count, Word period) {
    if (count <= 0) return 0;
    Word q = count / period, r = count % period;
    if (q >= 4096) return peeled<true>(count, period);
    return values[q]*period + (values[q+1]-values[q])*r;
}

// The same narrow division guard as the generated SysV entry.
__attribute__((noinline)) Word narrow(Word count, Word period) {
    if (uint64_t(count | period) > UINT32_MAX || !period) return table(count, period);
    uint32_t q = uint32_t(count) / uint32_t(period);
    uint32_t r = uint32_t(count) % uint32_t(period);
    if (q >= 4096) return peeled<true>(count, period);
    return values[q]*period + (values[q+1]-values[q])*r;
}

using Kernel = Word (*)(Word, Word);
__attribute__((noinline)) double measure(Kernel kernel, Word count, Word period, Word expected) {
    // Short results can be only one or two clock ticks. Measure a batch
    // lasting >=100 us. A volatile function pointer forces a call each time.
    Kernel volatile invoke = kernel;
    for (int reps = 1; ; reps *= 2) {
        Word mismatch = 0;
        auto start = std::chrono::steady_clock::now();
        for (int j = 0; j < reps; ++j)
            mismatch |= invoke(count, period) ^ expected;
        auto elapsed = std::chrono::steady_clock::now() - start;
        if (mismatch) std::abort();
        double us = std::chrono::duration<double, std::micro>(elapsed).count();
        if (us >= 100 || reps >= 65536) return us / reps;
    }
}

// Vary both arguments and traverse the entire materialized range. Generate
// expected answers once with a direct recurrence (no blocked sums).
double mixed() {
    struct Input { Word count, period, expected; };
    std::vector<Input> inputs;
    uint32_t state = 0x617b2ac3;
    auto next = [&]() {
        state ^= state << 13;
        state ^= state >> 17;
        return state ^= state << 5;
    };
    std::array<Word,4096> terms{};
    Word v = transform(2000)-7;
    for (Word j = 0; j < 4096; ++j) {
        terms[j] = v+7;
        v = (v*13 + 2000+j) % 100003;
    }
    // Validate every adjacent pair of table entries independently of timing.
    Word sum = 0;
    for (Word q = 0; q < 4096; ++q) {
        for (Word r = 0; r < 4; ++r)
            if (sample(q*4+r,4) != 4*sum+r*terms[q]) std::abort();
        sum += terms[q];
    }
    for (int j = 0; j < 65536; ++j) {
        Word p = 1+next()%100, q = next()%4096, r = next()%p;
        Word expected = r*terms[q];
        for (Word k = 0; k < q; ++k) expected += p*terms[k];
        inputs.push_back({p*q+r,p,expected});
    }
    std::vector<double> times[3];
    Kernel kernels[] = {sample,table,narrow};
    for (int round = 0; round < 30; ++round) {
        for (int k = 0; k < 3; ++k) {
            int i = (round+k)%3;
            Kernel volatile invoke = kernels[i];
            Word mismatch = 0;
            auto begin = std::chrono::steady_clock::now();
            for (auto x : inputs)
                mismatch |= invoke(x.count,x.period)^x.expected;
            auto elapsed = std::chrono::steady_clock::now()-begin;
            if (mismatch) std::abort();
            times[i].push_back(std::chrono::duration<double,std::nano>(elapsed).count()/inputs.size());
        }
    }
    for (auto& values : times) std::sort(values.begin(),values.end());
    auto median = [&](int i) { return (times[i][14]+times[i][15])/2; };
    std::printf("mixed 65536: Void %.3f ns table %.3f ns narrow %.3f ns best %.3fx\n",
                median(0), median(1), median(2), std::min(median(1),median(2))/median(0));
    return std::min(median(1),median(2))/median(0);
}

int main(int argc, char**) {
    double worst = argc > 1 ? mixed() : 0;
    // Exercise direct export, table boundary, signed and 64-bit fallback.
    for (Word count : {1, 7, 4095, 4096, 4097, 8191, 8193}) {
        for (Word period : std::array<Word,4>{1, 2, 17, Word(1)<<40}) {
            Word ref = prefix(count, period);
            if (sample(count, period) != ref || table(count, period) != ref || narrow(count, period) != ref) std::abort();
        }
    }
    if (sample(0, 0) || sample(-1, 0) ||
        sample(3, -2) != transform(2000)*2 + transform(1999)) std::abort();
    constexpr Word count = 2003;
    for (Word period : {1, 10, 100}) {
        Word expected = 0;
        for (Word i = 0; i < count; ++i)
            expected += transform(2000 + i / period);
        std::vector<double> times[7];
        Kernel kernels[] = {sample, tuned, prefix, peeled<false>, peeled<true>, table, narrow};
        for (int round = 0; round < 28; ++round) {
            for (int k = 0; k < 7; ++k) {
                int i = (round + k) % 7;
                times[i].push_back(measure(kernels[i], count, period, expected));
            }
        }
        for (auto& values : times) std::sort(values.begin(), values.end());
        auto median = [&](int i) { return (times[i][13]+times[i][14])/2; };
        double generated = median(0);
        worst = std::min(worst, std::min(median(5),median(6))/generated);
        std::printf("period %lld: Void %.6f us grouped %.3f us (%.3fx) prefix %.3f us (%.3fx) peeled %.3f us (%.3fx) constexpr %.3f us (%.3fx) table %.6f us narrow %.6f us best %.3fx\n",
                    (long long)period, generated, median(1), median(1)/generated,
                    median(2), median(2)/generated, median(3), median(3)/generated,
                    median(4), median(4)/generated, median(5), median(6),
                    std::min(median(5),median(6))/generated);
    }
    if (argc > 2 && worst < 10) {
        std::fprintf(stderr, "10x hand-tuned target missed. Worst case %.3fx\n", worst);
        return 1;
    }
}
