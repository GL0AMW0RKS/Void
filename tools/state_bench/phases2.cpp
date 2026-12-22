// G10. Handwritten controls. Each timed entry owns its arena and output
// buffer. The two online implementations never receive the segment labels.
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <new>
#include <sys/mman.h>
#include <unistd.h>
#include <vector>
#include "decimal_tables.hpp"
using U=uint32_t;
using Key=uint64_t;
using Clock=std::chrono::steady_clock;
constexpr U N=65536;
extern "C" int void_feed_jobs(int,const U*,size_t);
#ifdef ABLATE
extern "C" int void_feed_scalar(int,const U*,size_t);
extern "C" int void_feed_staticjit(int,const U*,size_t);
extern "C" int void_feed_flat(int,const U*,size_t);
extern "C" int void_feed_blocked(int,const U*,size_t);
extern "C" int void_feed_singlepair(int,const U*,size_t);
extern "C" int void_feed_nolocal(int,const U*,size_t);
#endif
enum Plan {Scan,Tree,Small,Medium,Large,Adaptive,Oracle,Void,Scalar,StaticJit,Flat,Blocked,SinglePair,NoLocal};
static const char* names[]={"scan","tree","b16","b128","b512","adaptive","oracle","Void",
                            "scalar","staticjit","flat","blocked","singlepair","nolocal"};
struct Segment { U kind, end; };
struct Trace {
    std::vector<U> data{0};
    std::vector<Segment> segments;
    U state;
    U draw() {
        state^=state<<13; state^=state>>17; state^=state<<5;
        return state;
    }
    // Frozen before calibration. Large random edits, winner retirement
    // and local edits. No stream word is a plan or a phase tag.
    Trace(U seed,U cycles):state(seed) {
        for (U c=0;c<cycles;++c) {
            U kinds[]={0,1,2};
            for (U j=2;j;--j) { U k=draw()%(j+1),a=kinds[j]; kinds[j]=kinds[k]; kinds[k]=a; }
            for (U kind:kinds) {
                U base=kind==0?16:kind==1?8192:768;
                U rounds=base*3/4+draw()%(base/2+1);
                U hot=draw()&(N-256);
                for (U i=0;i<rounds;++i) {
                    U count=kind==0?N/2+(draw()&(N-1)):kind==1?0:128+(draw()&255);
                    data.push_back(count);
                    for (U j=0;j<count;++j) {
                        data.push_back(kind==2?hot+(draw()&255):draw()&(N-1));
                        data.push_back(draw()&0x7fffffffu);
                    }
                    data.push_back(0x80000000u|draw());
                    ++data[0];
                }
                segments.push_back({kind,data[0]});
            }
        }
    }
};
struct Reader {
    const U* p;
    const U* end;
    U read() { if(p==end) std::abort(); return *p++; }
};
static inline Key lower(Key a,Key b) { return a<b?a:b; }
static inline Key minimum(const Key* row,U count) {
    Key v=UINT64_MAX;
    for (U i=0;i<count;++i) v=lower(v,row[i]);
    return v;
}
static inline void repair(Key* tree,U i) {
    while ((i>>=1)) {
        Key next=lower(tree[2*i],tree[2*i+1]);
        if (tree[i]==next) break;
        tree[i]=next;
    }
}
struct Arena {
    Key nodes[2*N], blocks[2*(N/16)];
    U queue[N/16],used;
    bool queued[N/16];
    char bytes[65536];
    U filled;
    int fd;
    void flush() {
        U i=0;
        while(i<filled) {
            ssize_t n=write(fd,bytes+i,filled-i);
            if(n<=0) std::abort();
            i+=U(n);
        }
        filled=0;
    }
    void prefix(U x) {
        std::memcpy(bytes+filled,decimal.leading[x],4);
        filled+=decimal.leading[x][4];
    }
    void line(U x) {
        if (filled>sizeof(bytes)-11) flush();
        if (x>=1000000) {
            prefix(x/1000000);
            std::memcpy(bytes+filled,decimal.padded[x/1000%1000],4);
            filled+=3;
        } else if(x>=1000) prefix(x/1000);
        else { prefix(x); bytes[filled++]='\n'; return; }
        std::memcpy(bytes+filled,decimal.padded[x%1000],4);
        filled+=4;
    }
    template<U B> void build() {
        used=0;
        if constexpr (B==1)
            for(U i=N-1;i;--i) nodes[i]=lower(nodes[2*i],nodes[2*i+1]);
        if constexpr (B>1) {
            for(U i=0;i<N/B;++i) {
                queued[i]=false;
                blocks[N/B+i]=minimum(nodes+N+i*B,B);
            }
            for(U i=N/B-1;i;--i) blocks[i]=lower(blocks[2*i],blocks[2*i+1]);
        }
    }
    template<U B> void update(U slot,U score) {
        if(slot>=N) std::abort();
        nodes[N+slot]=(Key(score)<<32)|slot;
        if constexpr (B==1) repair(nodes,N+slot);
        if constexpr (B>1) {
            U i=slot/B;
            if(!queued[i]) {queued[i]=true; queue[used++]=i;}
        }
    }
    template<U B> U winner() {
        if constexpr (B==0) return U(minimum(nodes+N,N));
        else if constexpr (B==1) return U(nodes[1]);
        else {
            while(used) {
                U i=queue[--used];
                queued[i]=false;
                blocks[N/B+i]=minimum(nodes+N+i*B,B);
                repair(blocks,N/B+i);
            }
            return U(blocks[1]);
        }
    }
    template<U B> void event(Reader& in,U count,bool change) {
        // On migration the old leaves are already canonical. Build the new
        // index after applying pending changes, immediately before the read.
        // A fixed tree can rebuild in place on large batches too.
        if constexpr (B>0) change |= count>=N/2;
        for(U i=0;i<count;++i) {
            U slot=in.read(),score=in.read();
            if(change) update<0>(slot,score);
            else update<B>(slot,score);
        }
        if(change) build<B>();
        U id=winner<B>();
        line(id);
        update<B>(id,in.read());
    }
    void run(Reader in,Plan policy,const Segment* bounds,const Plan* schedule,
             double* totals) {
        for(U i=0;i<N;++i) nodes[N+i]=(Key(i*2654435761u)<<32)|i;
        Plan previous=Scan;
        U events=in.read();
        U phase=0;
        auto begin=Clock::now();
        for(U t=0;t<events;++t) {
            U count=in.read();
            Plan p=policy;
            if(policy==Oracle) {
                if(t==bounds[phase].end) ++phase;
                p=schedule[bounds[phase].kind];
            } else if(policy==Adaptive) {
                // Only the current batch header is visible.
                p=count>=N/2?Tree:count<8?Small:Medium;
            }
            bool change=p!=previous;
            switch(p) {
                case Scan:event<0>(in,count,change);break;
                case Tree:event<1>(in,count,change);break;
                case Small:event<16>(in,count,change);break;
                case Medium:event<128>(in,count,change);break;
                case Large:event<512>(in,count,change);break;
                default: std::abort();
            }
            previous=p;
            if(totals && t+1==bounds[phase].end) {
                auto now=Clock::now();
                totals[bounds[phase++].kind]+=std::chrono::duration<double,std::milli>(now-begin).count();
                begin=now;
            }
        }
        if(in.p!=in.end) std::abort();
        for(U i=0;i<N;++i) {line(0);line(i);line(U(nodes[N+i]>>32));}
        flush();
    }
};
static double invoke(int fd,const Trace& trace,Plan p,const Plan* schedule,double* totals=nullptr) {
    const U* data=trace.data.data();
    size_t n=trace.data.size();
    auto start=Clock::now();
    if(p>=Void) {
        static int (*const entries[])(int,const U*,size_t)={void_feed_jobs,
#ifdef ABLATE
            void_feed_scalar,void_feed_staticjit,void_feed_flat,void_feed_blocked,void_feed_singlepair,void_feed_nolocal,
#endif
        };
        if(entries[p-Void](fd,data,n)) std::abort();
    } else {
        void* mem=mmap(nullptr,sizeof(Arena),PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);
        if(mem==MAP_FAILED) std::abort();
        Arena* a=new(mem) Arena;
        a->filled=0; a->fd=fd;
        a->run({data,data+n},p,p==Oracle||totals?trace.segments.data():nullptr,
               p==Oracle?schedule:nullptr,totals);
        a->~Arena();
        if(munmap(mem,sizeof(Arena))) std::abort();
    }
    return std::chrono::duration<double,std::milli>(Clock::now()-start).count();
}
int main(int argc,char** argv) {
    if(argc!=9) return 2;
    U seed=std::strtoul(argv[2],nullptr,10), cycles=std::atoi(argv[3]), rounds=std::atoi(argv[4]);
    if(!seed||!cycles||cycles>32||!rounds||rounds>1000) return 2;
    Plan chosen[4];
    for(int i=0;i<4;++i) {
        U id=std::atoi(argv[5+i]);
        if(id>Large) return 2;
        chosen[i]=Plan(id);
    }
    Trace trace(seed,cycles);
    if(!std::strcmp(argv[1],"choose")) {
        invoke(1,trace,Oracle,chosen+1);
        for(U r=0;r<rounds;++r)
            std::fprintf(stderr,"oracle %.6f\n",invoke(1,trace,Oracle,chosen+1));
        return 0;
    }
    if(!std::strcmp(argv[1],"probe")) {
        invoke(1,trace,Void,nullptr);
        return 0;
    }
    if(!std::strcmp(argv[1],"trace")) {
        return std::fwrite(trace.data.data(),4,trace.data.size(),stdout)!=trace.data.size();
    }
    if(!std::strcmp(argv[1],"calibrate")) {
        for(U r=0;r<rounds;++r) for(U i=0;i<5;++i) {
            Plan p=Plan((i+r)%5);
            double times[3]={};
            double elapsed=invoke(1,trace,p,nullptr,times);
            std::fprintf(stderr,"%s %.6f %.6f %.6f %.6f\n",names[p],times[0],times[1],times[2],elapsed);
        }
        return 0;
    }
    if(!std::strcmp(argv[1],"verify")) {
        for(int p=Scan;p<=Void;++p) invoke(1,trace,Plan(p),chosen+1);
#ifdef ABLATE
        for(int p=Scalar;p<=NoLocal;++p) invoke(1,trace,Plan(p),chosen+1);
#endif
        return 0;
    }
    if(!std::strcmp(argv[1],"empty")) {
        trace.data.resize(1); trace.data[0]=0;
    } else if(std::strcmp(argv[1],"time")) return 2;
    Plan tasks[]={chosen[0],Adaptive,Oracle,Void,
#ifdef ABLATE
        Scalar,StaticJit,Flat,Blocked,SinglePair,NoLocal,
#endif
    };
    constexpr U size=sizeof(tasks)/sizeof(*tasks);
    for(Plan p:tasks) invoke(1,trace,p,chosen+1);
    for(U r=0;r<rounds;++r) {
        double elapsed[size];
        for(U k=0;k<size;++k) {
            U i=(r+(r/size%2?size-k-1:k))%size;
            elapsed[i]=invoke(1,trace,tasks[i],chosen+1);
        }
        for(U i=0;i<size;++i) std::fprintf(stderr,"%s %.6f\n",names[tasks[i]],elapsed[i]);
    }
}
