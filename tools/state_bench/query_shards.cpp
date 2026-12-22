// External yardsticks only. Void code and scheduler are linked as native objects.
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <thread>
#include <vector>
using I = int64_t;
extern "C" I count_above(const I*, I, I, I);
extern "C" I sum_divmod(I);
using Clock = std::chrono::steady_clock;
constexpr I rows = 1048579;
constexpr int rounds = 31;
static std::vector<I> data(rows);
static I scan(I threshold,int part,int shards) {
    I n=0;
    for(I i=rows*part/shards;i<rows*(part+1)/shards;i++) n += data[i]>threshold;
    return n;
}
static I parallel(I t) {
    std::array<I,4> counts;
    std::thread workers[3];
    for(int j=1;j<4;++j) workers[j-1]=std::thread([&,j]{counts[j]=scan(t,j,4);});
    counts[0]=scan(t,0,4);
    for(auto& w:workers) w.join();
    return counts[0]+counts[1]+counts[2]+counts[3];
}
static I median(std::vector<I> v) {std::sort(v.begin(),v.end()); return v[v.size()/2];}
__attribute__((noinline)) static I formula(I n) {
    const I q=n/3, r=n%7;
    return 3*q*(q-1)/2+q*(n%3)+21*(n/7)+r*(r-1)/2;
}
__attribute__((noinline)) static I loop(I n) {
    I s=0;
    for (I i=1;i<n;i++) s+=i/3+i%7;
    return s;
}
template<class F> static I time_ns(F f,I want) {
    auto start=Clock::now();
    I v=f();
    auto end=Clock::now();
    if(v!=want) {std::fprintf(stderr,"got %lld expected %lld\n",(long long)v,(long long)want); std::exit(1);}
    return std::chrono::duration_cast<std::chrono::nanoseconds>(end-start).count();
}
int main(){
    uint64_t x=20261213;
    for(auto& v:data) {x=x*6364136223846793005ULL+1; v=I(x>>32);}
    std::vector<I> times[4], folds[3];
    for(int round=-4;round<rounds;round++){
        I t=2147483648LL+round*103123;
        I expected=scan(t,0,1);
        for(int j=0;j<4;j++){
            int id=(j+round+4)%4;
            auto elapsed=time_ns([&]{
                if(id==0) return scan(t,0,1);
                if(id==1) return parallel(t);
                return count_above(data.data(),rows,t,id==2?1:4);
            },expected);
            if(round>=0) times[id].push_back(elapsed);
        }
        constexpr int batch=1024;
        I check=0;
        for(int i=0;i<batch;i++) check+=formula(20000+round+i);
        I (*variants[])(I)={loop,formula,sum_divmod};
        for(int j=0;j<3;j++){
            int id=(j+round+6)%3;
            auto elapsed=time_ns([&]{
                I s=0;
                for(int i=0;i<batch;i++) s+=variants[id](20000+round+i);
                return s;
            },check);
            if(round>=0) folds[id].push_back(elapsed);
        }
    }
    std::printf("31 rounds median ns per query, %lld rows, launch and join included\n",(long long)rows);
    std::printf("C++ 1/4 %lld %lld, Void 1/4 %lld %lld, Void scaling %.3fx, hand/Void 4 %.3fx\n",
        (long long)median(times[0]),(long long)median(times[1]),(long long)median(times[2]),(long long)median(times[3]),
        double(median(times[2]))/median(times[3]),double(median(times[1]))/median(times[3]));
    std::printf("1024 divmod calls median ns, C++ loop %lld formula %lld Void %lld, loop/Void %.3fx hand/Void %.3fx\n",
        (long long)median(folds[0]),(long long)median(folds[1]),(long long)median(folds[2]),
        double(median(folds[0]))/median(folds[2]),double(median(folds[1]))/median(folds[2]));
}
