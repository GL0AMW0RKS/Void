// Same trace as phases.void. The leaves are also the canonical packed rows,
// so dropping an index is free. Rebuilding it is timed.
#include <algorithm>
#include <array>
#include <charconv>
#ifdef PHASE_PROFILE
#include <chrono>
using Clock = std::chrono::steady_clock;
#endif
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <string_view>

// Same MT19937 stream as Void. Separate the two contiguous twist ranges
// and temper whole batches so -O3 can vectorize them independently.
struct Generator {
    uint32_t words[624], ready[624];
    unsigned next=624;
    explicit Generator(uint32_t seed) {
        words[0]=seed;
        for (unsigned i=1;i<624;++i)
            words[i]=1812433253u*(words[i-1]^(words[i-1]>>30))+i;
    }
    static uint32_t twist(uint32_t a,uint32_t b) {
        uint32_t x=(a&0x80000000u)|(b&0x7fffffffu);
        return (x>>1)^((0u-(x&1))&0x9908b0dfu);
    }
    void refill() {
        for (unsigned i=0;i<227;++i) words[i]=words[i+397]^twist(words[i],words[i+1]);
        for (unsigned i=227;i<623;++i) words[i]=words[i-227]^twist(words[i],words[i+1]);
        words[623]=words[396]^twist(words[623],words[0]);
        for (unsigned i=0;i<624;++i) {
            uint32_t x=words[i];
            x^=x>>11;
            x^=(x<<7)&0x9d2c5680u;
            x^=(x<<15)&0xefc60000u;
            ready[i]=x^(x>>18);
        }
        next=0;
    }
    uint32_t operator()() {
        if (next==624) refill();
        return ready[next++];
    }
};

using Key = uint64_t;
constexpr unsigned N = 16384, B = 128;
enum Plan { Scan, Tree, Blocks };
static Key nodes[2*N], *const rows = nodes+N;
static Key summaries[2*(N/B)];
static uint32_t pending[N/B];
static bool queued[N/B];
static unsigned used;
static char output[1<<20];
static char* cursor = output;

static void line(uint32_t x) {
    cursor = std::to_chars(cursor,output+sizeof output,x).ptr;
    *cursor++ = '\n';
}
static Key minimum(const Key* start, unsigned size) {
    Key best = UINT64_MAX;
    for (unsigned i=0;i<size;++i) best = std::min(best,start[i]);
    return best;
}
static void repair(Key* tree, unsigned i) {
    while ((i >>= 1)) {
        Key best = std::min(tree[i*2],tree[i*2+1]);
        if (tree[i] == best) break;
        tree[i] = best;
    }
}
template<Plan P> static void build() {
    if constexpr (P == Tree)
        for (unsigned i=N-1;i;--i) nodes[i]=std::min(nodes[2*i],nodes[2*i+1]);
    if constexpr (P == Blocks) {
        for (unsigned j=0;j<N/B;++j) summaries[N/B+j]=minimum(rows+j*B,B);
        for (unsigned i=N/B-1;i;--i) summaries[i]=std::min(summaries[2*i],summaries[2*i+1]);
        // Both phases always end with a query, so no repairs are outstanding.
    }
}
template<Plan P> static void update(unsigned id, uint32_t priority) {
    rows[id]=(Key(priority)<<32)|id;
    if constexpr (P == Tree) repair(nodes,N+id);
    if constexpr (P == Blocks) {
        unsigned j=id/B;
        if (!queued[j]) { queued[j]=true; pending[used++]=j; }
    }
}
template<Plan P> static uint32_t front() {
    if constexpr (P == Scan) return uint32_t(minimum(rows,N));
    if constexpr (P == Tree) return uint32_t(nodes[1]);
    while (used) {
        unsigned j=pending[--used];
        queued[j]=false;
        summaries[N/B+j]=minimum(rows+j*B,B);
        repair(summaries,N/B+j);
    }
    return uint32_t(summaries[1]);
}
// This stream always consumes complete pairs. Pull whole runs from the
// generator, keeping the same pair order even for repeated destinations.
static void write_burst(Generator& rng) {
    unsigned left = 65536;
    while (left) {
        if (rng.next == 624) rng.refill();
        unsigned count = std::min(left,(624-rng.next)/2);
        auto* p = rng.ready + rng.next;
        for (unsigned i=0;i<count;++i) {
            unsigned slot = p[2*i] % N;
            rows[slot]=(Key(p[2*i+1]&0x7fffffff)<<32)|slot;
        }
        rng.next += 2*count;
        left -= count;
    }
}
template<Plan Writes, Plan Reads, bool Burst=false> static int run() {
    Generator rng(20261212);
    for (unsigned i=0;i<N;++i) rows[i]=(Key(i)<<32)|i;
    build<Writes>();
#ifdef PHASE_PROFILE
    Clock::duration dense{},sparse{};
#endif
    for (unsigned cycle=0;cycle<8;++cycle) {
#ifdef PHASE_PROFILE
        auto begin=Clock::now();
#endif
        if constexpr (Writes != Reads) if (cycle) build<Writes>();
        if constexpr (Burst) {
            static_assert(Writes==Scan);
            write_burst(rng);
        } else for (unsigned w=0;w<65536;++w) {
            unsigned slot=rng()%N;
            update<Writes>(slot,rng() & 0x7fffffff);
        }
        // The phase boundary is known in advance. Build once and use
        // the new root directly for the first post-burst observation.
        if constexpr (Burst) build<Reads>();
        uint32_t id=Burst ? front<Reads>() : front<Writes>();
        line(id);
#ifdef PHASE_PROFILE
        auto middle=Clock::now();
#endif
        if constexpr (Writes != Reads && !Burst) build<Reads>();
        for (unsigned tick=0;tick<256;++tick) {
            update<Reads>(id,0x80000000u+tick);
            id=front<Reads>();
            line(id);
        }
#ifdef PHASE_PROFILE
        dense+=middle-begin;
        sparse+=Clock::now()-middle;
#endif
    }
#ifdef PHASE_PROFILE
    std::fprintf(stderr,"%.6f %.6f\n",std::chrono::duration<double,std::milli>(dense).count(),
                 std::chrono::duration<double,std::milli>(sparse).count());
#endif
    for (unsigned i=0;i<N;++i) {
        line(0); line(i); line(rows[i]>>32);
    }
    size_t bytes=cursor-output;
    return std::fwrite(output,1,bytes,stdout)!=bytes;
}
int main(int argc,char** argv) {
    if (argc!=3) return 2;
    if (std::string_view(argv[1])=="burst") {
        if (std::string_view(argv[2])=="tree") return run<Scan,Tree,true>();
        if (std::string_view(argv[2])=="blocks") return run<Scan,Blocks,true>();
    }
    using Fn=int(*)();
    constexpr Fn plans[][3]={{run<Scan,Scan>,run<Scan,Tree>,run<Scan,Blocks>},
                             {run<Tree,Scan>,run<Tree,Tree>,run<Tree,Blocks>},
                             {run<Blocks,Scan>,run<Blocks,Tree>,run<Blocks,Blocks>}};
    constexpr std::array<std::string_view,3> names={"scan","tree","blocks"};
    for (unsigned i=0;i<3;++i) for (unsigned j=0;j<3;++j)
        if (names[i]==argv[1] && names[j]==argv[2]) return plans[i][j]();
    return 2;
}
