#include <stdint.h>
#include <stddef.h>
#include <assert.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>
#include <string.h>
extern uint64_t dense_key(const uint32_t *, const uint32_t *, const uint32_t *,
                          uint32_t, uint32_t, uint32_t, uint32_t);
static uint64_t scalar(const uint32_t *g,const uint32_t *s,const uint32_t *t,
                       uint32_t n,uint32_t target,uint32_t mx) {
    uint64_t key=UINT64_MAX;
    for (uint32_t i=0;i<n;i++) if(g[i]==target) {
        uint64_t v=((uint64_t)(s[i]^(0u-mx))<<32)|t[i];
        if(v<key) key=v;
    }
    return key;
}
static uint32_t rng=0xbeefcafe;
static uint32_t next(void) {
    rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
    return rng;
}
int main(void) {
    size_t page=(size_t)sysconf(_SC_PAGESIZE);
    char *mem[3];
    for (unsigned j=0;j<3;j++) {
        mem[j]=mmap(NULL,page*2,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);
        assert(mem[j]!=MAP_FAILED);
        assert(mprotect(mem[j]+page,page,PROT_NONE)==0);
    }
    for(uint32_t n=4;n<200;n++) {
        // Arrays end directly at the inaccessible guard page, including tails.
        uint32_t *g=(uint32_t *)(mem[0]+page)-n;
        uint32_t *s=(uint32_t *)(mem[1]+page)-n;
        uint32_t *t=(uint32_t *)(mem[2]+page)-n;
        for(unsigned rep=0;rep<5;rep++) {
            for(uint32_t i=0;i<n;i++) {
                g[i]=next()%5;
                s[i]=rep==0?0:rep==1?UINT32_MAX:rep==2?next()%4:next();
                t[i]=rep==3?UINT32_MAX:next();
            }
            for(uint32_t gr=0;gr<6;gr++) for(uint32_t mx=0;mx<2;mx++)
                assert(dense_key(g,s,t,n,gr,mx,n)==scalar(g,s,t,n,gr,mx));
        }
    }
    for(unsigned j=0;j<3;j++) assert(munmap(mem[j],page*2)==0);
    uint32_t a[4]={1,1,1,1};
    assert(dense_key(a,a,a,3,1,0,3)==42);
    assert(dense_key(a,a,a,4,1,0,3)==42);
    assert(dense_key(a,(void *)((uintptr_t)a|1),a,4,1,0,4)==42);
    puts("PASS: native dense NEON packed min/max keys, mixed groups, ties, tails and guard rejection");
    return 0;
}
