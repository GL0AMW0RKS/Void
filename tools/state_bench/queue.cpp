// Independent C++ tournament tree. The index stores (priority,id) as a packed key.
#include <algorithm>
#include <charconv>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <vector>
#include <string_view>

static char buffer[65536];
static size_t used;

void flush() {
    if (std::fwrite(buffer, 1, used, stdout) != used) std::exit(1);
    used = 0;
}

void line(uint32_t value) {
    if (used + 11 > sizeof(buffer)) flush();
    char* end = std::to_chars(buffer + used, buffer + sizeof(buffer), value).ptr;
    *end++ = '\n';
    used = end - buffer;
}

template<unsigned Pools, unsigned Shape = 0> int run() {
    constexpr unsigned n = 65536;
    constexpr unsigned count = n/Pools;
    std::vector<uint64_t> tree(2*n);
    auto leaf = [](unsigned i) { return (i%Pools)*2*count + count + i/Pools; };
    for (unsigned i = 0; i < n; ++i)
        tree[leaf(i)] = (uint64_t(Shape == 2 ? i*i % n : Shape == 1 ? i*40503u % n : i) << 32) | i;
    for (unsigned pool=0;pool<Pools;++pool) {
        auto* base = tree.data()+pool*2*count;
        for (unsigned i=count-1;i;--i)
            base[i]=std::min(base[i*2],base[i*2+1]);
    }
    for (unsigned tick = 0; tick < 4096; ++tick) {
        auto* base = tree.data()+(tick%Pools)*2*count;
        unsigned id = uint32_t(base[1]);
        base[count+id/Pools] = (uint64_t(n+tick) << 32) | id;
        for (unsigned i = (count+id/Pools)/2; i; i /= 2)
            base[i] = std::min(base[i*2], base[i*2+1]);
        line(uint32_t(base[1]));
    }
    for (unsigned i = 0; i < n; ++i) {
        line(i%Pools);
        line(i);
        line(tree[leaf(i)] >> 32);
    }
    flush();
    return 0;
}

// This particular stream only moves a winner behind every original
// item. Each pool is initially ordered by slot, and none wraps around.
// Keep just the next slot per pool and the current priority column.
// Odd multiplier has an inverse mod 2^16. Within one pool the sorted
// priorities advance by 64, so ids advance by inverse*64 mod 65536.
template<bool Permuted = false, unsigned pools = 64> int ordered() {
    constexpr unsigned n = 65536;
    unsigned head[pools];
    std::vector<uint32_t> priority(n);
    for (unsigned p=0;p<pools;++p) head[p]=Permuted ? ((p*40503u % pools)*30599u % n) : p;
    for (unsigned i=0;i<n;++i) priority[i]=Permuted ? i*40503u % n : i;
    for (unsigned tick=0;tick<4096;++tick) {
        auto& first = head[tick%pools];
        priority[first]=n+tick;
        first = (first + pools*(Permuted ? 30599u : 1u)) % n;
        line(first);
    }
    for (unsigned i=0;i<n;++i) {
        line(i%pools);
        line(i);
        line(priority[i]);
    }
    flush();
    return 0;
}

int main(int argc,char** argv) {
    if (argc==1) return run<1>();
    if (argc==2 && std::string_view(argv[1])=="single") return ordered<false,1>();
    if (argc==2 && std::string_view(argv[1])=="ordered") return ordered();
    if (argc==2 && std::string_view(argv[1])=="pools") return run<64>();
    if (argc==2 && std::string_view(argv[1])=="permuted") return run<64,1>();
    if (argc==2 && std::string_view(argv[1])=="inverse") return ordered<true>();
    if (argc==2 && std::string_view(argv[1])=="irregular") return run<64,2>();
    return 2;
}
