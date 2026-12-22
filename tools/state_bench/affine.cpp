// Same non-inlined ABI and input stream. All transitions use unsigned wrap.
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>

using U = uint64_t;
using Fn = U(*)(U);
extern "C" U wrapped(U);
extern "C" U series(U);
struct Block { U a,b,c,len; };

constexpr Block join(Block x, Block y) {
    return {x.a*y.a,x.b*y.a+y.b,x.c*y.a+y.b*x.len+y.c,x.len+y.len};
}

template<unsigned bits> constexpr auto blocks() {
    constexpr unsigned width = 1 << bits;
    std::array<Block,width*(64/bits)> out{};
    Block unit{13,5,U(-7),1};
    for (unsigned i=0;i<out.size();i+=width) {
        out[i] = {1,0,0,0};
        for (unsigned j=1;j<width;++j) out[i+j]=join(out[i+j-1],unit);
        unit=join(out[i+width-1],unit);
    }
    return out;
}

__attribute__((noinline)) U bits(U n) {
    static constexpr auto table=blocks<1>();
    U v=17,k=0;
    while (n) {
        auto& t=table[2*__builtin_ctzll(n)+1];
        v=t.a*v+t.b*k+t.c;
        k+=t.len;
        n&=n-1;
    }
    return v+27;
}

template<unsigned width> __attribute__((noinline)) U digits(U n) {
    static constexpr auto table=blocks<width>();
    U v=17,k=0;
    for (unsigned i=0;n;i+=1u<<width,n>>=width) {
        auto& t=table[i+(n&((1u<<width)-1))];
        v=t.a*v+t.b*k+t.c;
        k+=t.len;
    }
    return v+27;
}

__attribute__((noinline)) U closed(U n) {
    return 9+3*U((__uint128_t(n)*(n-1))>>1)-15*n;
}

volatile U sink;
struct Case { const char* name; Fn fn; std::vector<double> times; };
bool run(const char* label, const std::vector<U>& input, std::vector<Case> cases) {
    for (auto x:input) {
        U ref=cases[1].fn(x);
        for (auto& c:cases) if (c.fn(x)!=ref) {
            std::fprintf(stderr,"wrong answer %s at %llu\n",c.name,(unsigned long long)x);
            std::exit(2);
        }
    }
    for (size_t r=0;r<24;++r) {
        for (size_t i=0;i<cases.size();++i) {
            auto& c=cases[(i+r)%cases.size()];
            auto f=c.fn;
            auto start=std::chrono::steady_clock::now();
            U sum=0;
            for (U x:input) sum+=f(x);
            sink=sum;
            auto end=std::chrono::steady_clock::now();
            c.times.push_back(std::chrono::duration<double,std::nano>(end-start).count()/input.size());
        }
    }
    double best=1e100, generated=0;
    for (auto& c:cases) {
        std::sort(c.times.begin(),c.times.end());
        double ns=(c.times[11]+c.times[12])/2;
        std::printf("%s %s %.3f ns/call\n",label,c.name,ns);
        if (&c==&cases[0]) generated=ns;
        else best=std::min(best,ns);
    }
    std::printf("%s best C++ / Void %.3fx\n",label,best/generated);
    return best>=10*generated;
}

int main(int argc,char**) {
    std::vector<U> large,small;
    U x=0xa0761d6478bd642fULL;
    for (unsigned i=0;i<65536;++i) {
        x^=x<<13; x^=x>>7; x^=x<<17;
        large.push_back(x>>1);
        small.push_back(x&4095);
    }
    for (U n=0,v=17;n<4096;++n,v=v*13+(n-1)*5-7)
        if (wrapped(n)!=v+27) return 2;
    std::vector<Case> checks={{"Void",wrapped,{}},{"C++ bits",bits,{}},
        {"C++ radix16",digits<4>,{}},{"C++ radix256",digits<8>,{}}};
    bool pass=run("12-bit",small,checks);
    pass &= run("63-bit",large,checks);
    pass &= run("series",large,{{"Void",series,{}},{"C++ formula",closed,{}}});
    return argc>1 && !pass ? 1 : 0;
}
