#include <stdint.h>
#include <stddef.h>
#include <assert.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>
extern uint64_t void_a64_neon_sum_u64(const uint64_t*,uint64_t);
extern uint32_t void_a64_neon_min_u32(const uint32_t*,uint64_t);
extern uint32_t void_a64_neon_max_u32(const uint32_t*,uint64_t);
static uint32_t seed=123456789;
static uint32_t random_u32(void) {
    seed^=seed<<13; seed^=seed>>17; seed^=seed<<5;
    return seed;
}
int main(void) {
    assert(void_a64_neon_sum_u64(NULL,0)==0);
    assert(void_a64_neon_min_u32(NULL,0)==UINT32_MAX);
    assert(void_a64_neon_max_u32(NULL,0)==0);
    size_t page=(size_t)sysconf(_SC_PAGESIZE);
    char *region=mmap(NULL,page*2,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);
    assert(region!=MAP_FAILED);
    assert(mprotect(region+page,page,PROT_NONE)==0);
    for(size_t n=1;n<256;n++) {
        uint32_t *words=(uint32_t *)(region+page)-n;
        for(unsigned rep=0;rep<4;rep++) {
            uint32_t lo=UINT32_MAX,hi=0;
            for(size_t i=0;i<n;i++) {
                uint32_t x=rep==0?0:rep==1?UINT32_MAX:rep==2?i:random_u32();
                words[i]=x;
                if(x<lo)lo=x;
                if(x>hi)hi=x;
            }
            assert(void_a64_neon_min_u32(words,n)==lo);
            assert(void_a64_neon_max_u32(words,n)==hi);
        }
        uint64_t *wide=(uint64_t *)(region+page)-n, sum=0;
        for(size_t i=0;i<n;i++) {
            wide[i]=((uint64_t)random_u32()<<32)|random_u32();
            sum+=wide[i];
        }
        assert(void_a64_neon_sum_u64(wide,n)==sum);
    }
    assert(munmap(region,page*2)==0);
    puts("PASS: generated reduction kernels executed randomized, extreme and guard-page cases");
    return 0;
}
