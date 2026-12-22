// G10 axis E. Rasterize triangles once, then replay precisely the same
// fragments. Timings cover the depth test and visibility IDs, not shading.
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <unistd.h>
#include <vector>
#include "decimal_tables.hpp"
using U=uint32_t;
using K=uint64_t;
using Words=std::vector<U>;
using Clock=std::chrono::steady_clock;
constexpr unsigned W=64,H=32;
extern "C" int void_feed_fragments(int,const U*,size_t);
extern "C" size_t void_bytes_fragments();
extern "C" int void_work_fragments(int,const U*,size_t,void*,size_t);
static std::vector<unsigned char> scratch;
static int reuse(int fd,const U* data,size_t size) {
    return void_work_fragments(fd,data,size,scratch.data(),scratch.size());
}
extern "C" int void_feed_material(int,const U*,size_t);

static Words raster(U seed,U triangles) {
    auto draw=[&]() {
        seed^=seed<<13; seed^=seed>>17; seed^=seed<<5;
        return seed;
    };
    struct Point { int x,y; U z; };
    auto point=[&]() {
        return Point{2*(int(draw()%80)-8),2*(int(draw()%48)-8),draw()%65536};
    };
    auto edge=[](Point a,Point b,int x,int y) {
        return (b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x);
    };
    Words words{0};
    for(U id=0;id<triangles;++id) {
        Point a=point(),b=point(),c=point();
        int area=edge(a,b,c.x,c.y);
        if(!area) continue;
        if(area<0) { Point t=b;b=c;c=t;area=-area; }
        for(unsigned y=0;y<H;++y) for(unsigned x=0;x<W;++x) {
            int u=edge(b,c,2*x+1,2*y+1),v=edge(c,a,2*x+1,2*y+1),w=area-u-v;
            if(u<0||v<0||w<0) continue;
            U depth=(K(u)*a.z+K(v)*b.z+K(w)*c.z)/area;
            words.push_back(y*W+x); words.push_back(depth); words.push_back(id);
            if(++words[0]>131072) std::abort();
        }
    }
    return words;
}
struct Writer {
    char out[W*H*11+4];
    U cursor=0;
    void prefix(U n) {
        std::memcpy(out+cursor,decimal.leading[n],4);
        cursor+=decimal.leading[n][4];
    }
    void line(U n) {
        if(n>=1000000) {
            prefix(n/1000000);
            std::memcpy(out+cursor,decimal.padded[n/1000%1000],4);
            cursor+=3;
        } else if(n>=1000) prefix(n/1000);
        else { prefix(n); out[cursor++]='\n'; return; }
        std::memcpy(out+cursor,decimal.padded[n%1000],4);
        cursor+=4;
    }
    int flush(int fd) {
        for(U i=0;i<cursor;) {
            auto n=write(fd,out+i,cursor-i);
            if(n<=0) return 1;
            i+=n;
        }
        return 0;
    }
};
template<bool Branch,bool Unroll=false> static int depth(int fd,const U* data,size_t length) {
    if(!length||*data>131072||length<1+size_t(*data)*3) return 1;
    alignas(64) K best[W*H];
    std::memset(best,255,sizeof(best));
    const U* end=data+1+*data*3;
    auto fragment=[&](const U* p) -> bool {
        U pixel=p[0],z=p[1],id=p[2];
        if(pixel>=W*H||id==UINT32_MAX) return false;
        K key=K(z)<<32|id;
        if constexpr(Branch) {
            if(key<best[pixel]) best[pixel]=key;
        } else best[pixel]=key<best[pixel]?key:best[pixel];
        return true;
    };
    const U* p=data+1;
    if constexpr(Unroll) {
        while(end-p>=12) {
            if(!fragment(p)||!fragment(p+3)||!fragment(p+6)||!fragment(p+9)) return 1;
            p+=12;
        }
    }
    for(;p!=end;p+=3) if(!fragment(p)) return 1;
    Writer writer;
    for(auto winner:best) writer.line(U(winner));
    return writer.flush(fd);
}
static int (*const tasks[])(int,const U*,size_t)={
    depth<true>,depth<false>,depth<false,true>,void_feed_fragments,void_feed_material,reuse};
static const char* names[]={"branch","select","unroll","Void","material","reuse"};
int main(int argc,char** argv) {
    if(argc!=5) return 2;
    U n=std::atoi(argv[2]),seed=std::strtoul(argv[3],nullptr,10),rounds=std::atoi(argv[4]);
    if(n>512||!seed||rounds<1||rounds>10000) return 2;
    auto words=raster(seed,n);
    if(!std::strcmp(argv[1],"trace"))
        return std::fwrite(words.data(),4,words.size(),stdout)!=words.size();
    bool verify=!std::strcmp(argv[1],"verify");
    scratch.assign(void_bytes_fragments(),0xa5);
    if(verify) {
        if(void_work_fragments(1,words.data(),words.size(),scratch.data(),scratch.size()-1)!=1) return 3;
        if(reuse(1,nullptr,0)!=1 || reuse(-1,words.data(),words.size())!=1) return 4;
    }
    constexpr U cases=sizeof(tasks)/sizeof(*tasks);
    static_assert(sizeof(names)/sizeof(*names)==cases);
    for(U r=0;r<=(verify?0:rounds);++r) {
        for(U k=0;k<cases;++k) {
            U i=(k+r)%cases;
            auto begin=Clock::now();
            if(tasks[i](1,words.data(),words.size())) return 1;
            double ms=std::chrono::duration<double,std::milli>(Clock::now()-begin).count();
            if(r) std::fprintf(stderr,"%s %.6f\n",names[i],ms);
        }
    }
}
