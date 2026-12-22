// Same observable rows and answers as shapes.void. Fuse score updates
// with a reduction. In the split case, use a second pass for ties only.
#include <algorithm>
#include <charconv>
#include <cstdint>
#include <cstdio>
#include <string_view>
#include <smmintrin.h>

constexpr unsigned count = 32768;
alignas(64) static uint32_t score[count], delta[count], id[count];
static char output[2*1024*1024];
static char *cursor = output;

static void line(uint32_t n) {
    cursor = std::to_chars(cursor,output+sizeof output,n).ptr;
    *cursor++ = '\n';
}

template<bool split> static void tick() {
    if constexpr (split) {
        uint32_t low = UINT32_MAX, tie = UINT32_MAX;
        for (unsigned i=0; i<count; ++i)
            low = std::min(low,score[i] += delta[i]);
        for (unsigned i=0; i<count; ++i)
            if (score[i]==low) tie = std::min(tie,id[i]);
        line(tie);
    } else {
        uint64_t key = UINT64_MAX;
        for (unsigned i=0; i<count; ++i) {
            score[i] += delta[i];
            key = std::min(key,(uint64_t(score[i])<<32)|id[i]);
        }
        line(uint32_t(key));
    }
}

// Same SIMD feature level as the Void vector candidate. All ids except
// slot 1023 increase with the index, so only one override can beat the
// first occurrence. This control knows the exact workload in advance.
__attribute__((target("sse4.1")))
static void sparse() {
    __m128i best[4];
    for (auto &v : best) v = _mm_set1_epi32(-1);
    for (unsigned i=0; i<count; i+=16) {
        for (unsigned j=0; j<4; ++j) {
            auto *s = reinterpret_cast<__m128i*>(score+i+4*j);
            auto *d = reinterpret_cast<__m128i*>(delta+i+4*j);
            const auto next = _mm_add_epi32(_mm_load_si128(s),_mm_load_si128(d));
            _mm_store_si128(s,next);
            best[j] = _mm_min_epu32(best[j],next);
        }
    }
    auto low = _mm_min_epu32(_mm_min_epu32(best[0],best[1]),_mm_min_epu32(best[2],best[3]));
    low = _mm_min_epu32(low,_mm_shuffle_epi32(low,0x4e));
    low = _mm_min_epu32(low,_mm_shuffle_epi32(low,0xb1));
    if (id[1023]==1 && score[1023]==uint32_t(_mm_cvtsi128_si32(low))) {
        line(1);
        return;
    }
    for (unsigned i=0; i<count; i+=16) {
        const auto *s = reinterpret_cast<const __m128i*>(score+i);
        const auto a = _mm_packs_epi32(_mm_cmpeq_epi32(low,s[0]),_mm_cmpeq_epi32(low,s[1]));
        const auto b = _mm_packs_epi32(_mm_cmpeq_epi32(low,s[2]),_mm_cmpeq_epi32(low,s[3]));
        const unsigned mask = _mm_movemask_epi8(_mm_packs_epi16(a,b));
        if (mask) { line(i+__builtin_ctz(mask)+13); return; }
    }
}

template<void (*step)()> static void run() {
    for (unsigned i=0; i<count; ++i) {
        score[i] = i*2654435761u;
        delta[i] = i*123457u+991u;
        id[i] = i+13;
    }
    for (unsigned epoch=0; epoch<16; ++epoch) {
        for (unsigned j=0; j<12; ++j) step();
        id[1023] = 1;
        for (unsigned j=0; j<12; ++j) step();
        id[1023] = 1036;
    }
    for (unsigned i=0; i<count; ++i) {
        line(0); line(id[i]); line(score[i]); line(delta[i]);
    }
    std::fwrite(output,1,cursor-output,stdout);
}

// The reduced progression has half the previous modulus after reversal.
static uint32_t minimum_residue(uint64_t n,uint64_t a,uint64_t b,uint64_t m) {
    if (a > m/2) {
        b = (b+a*(n-1))%m;
        a = m-a;
    }
    auto wraps = (b+a*(n-1))/m;
    if (!wraps || !b) return b;
    return std::min(uint32_t(b),minimum_residue(wraps,(a-m%a)%a,(a-(m-b)%a)%a,a));
}

// Give the formula control the same table-based decimal strategy as
// Void. Both tables are constant data, with no runtime construction.
#include "decimal_tables.hpp"
static inline void prefix(unsigned n) {
    __builtin_memcpy(cursor,decimal.leading[n],4);
    cursor+=decimal.leading[n][4];
}
static inline void table_line(uint32_t n) {
    if (n>=1000000) {
        prefix(n/1000000);
        __builtin_memcpy(cursor,decimal.padded[n/1000%1000],4);
        cursor+=3;
    } else if (n>=1000) {
        prefix(n/1000);
    } else {
        prefix(n);
        *cursor++='\n';
        return;
    }
    __builtin_memcpy(cursor,decimal.padded[n%1000],4);
    cursor+=4;
}

template<void (*emit)(uint32_t)> static void analytic() {
    uint32_t slope=2654435761u, offset=0;
    for (unsigned tick=1; tick<=384; ++tick) {
        slope += 123457u;
        offset += 991u;
        uint32_t low = minimum_residue(count,slope,offset,1ull<<32);
        const bool altered = ((tick-1)/12)%2;
        if (altered && slope*1023u+offset==low) {
            emit(1);
        } else if (!slope) {
            emit(13);
        } else {
            unsigned shift = __builtin_ctz(slope);
            uint32_t odd = slope>>shift;
            uint32_t inv = (3*odd)^2u;
            for (int j=0;j<3;++j) inv *= 2-odd*inv;
            uint32_t first = (((low-offset)>>shift)*inv)&(UINT32_MAX>>shift);
            emit(first+13);
        }
    }
    for (unsigned i=0;i<count;++i) {
        emit(0); emit(i+13); emit(i*slope+offset); emit(i*123457u+991u);
    }
    std::fwrite(output,1,cursor-output,stdout);
}

#ifndef VOID_IN_PROCESS
int main(int argc,char** argv) {
    if (argc==2 && std::string_view(argv[1])=="analytic") { analytic<line>(); return 0; }
    if (argc==2 && std::string_view(argv[1])=="table") { analytic<table_line>(); return 0; }
    if (argc==2 && std::string_view(argv[1])=="split") run<tick<true>>();
    else if (argc==2 && std::string_view(argv[1])=="sparse" && __builtin_cpu_supports("sse4.1"))
        run<sparse>();
    else run<tick<false>>();
}
#endif
