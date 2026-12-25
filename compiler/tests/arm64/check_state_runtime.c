#define _POSIX_C_SOURCE 200809L
#include "../../state/arm64/state_runtime.h"
#include <assert.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
enum { CAP=41, FIELDS=5, GROUPS=3, BASE=192+((CAP+15)&~15)+CAP*FIELDS*4, GROUP_CACHE_TAIL=140+32768*8, INDEX_TAIL=GROUP_CACHE_TAIL+32768*8+64+16384+CAP*8 };
static uint32_t rows[CAP][FIELDS];
static unsigned char live[CAP];
static uint32_t rng=246813579;
static uint32_t rand32(void) { rng ^= rng<<13; rng ^= rng>>17; rng ^= rng<<5; return rng; }
static uint32_t answer(unsigned g, int max) {
    uint64_t best=UINT64_MAX;
    for (unsigned i=0;i<CAP;i++) if(live[i] && rows[i][0]==g) {
        uint64_t key=((uint64_t)(rows[i][2]^(max?UINT32_MAX:0))<<32)|rows[i][1];
        if (key<best) best=key;
    }
    return (uint32_t)best;
}
static int compare(void *v, uint32_t slot, const uint32_t *r, uint32_t n) {
    unsigned *next=v;
    while (*next<CAP && !live[*next]) ++*next;
    assert(slot==*next && n==FIELDS && !memcmp(r,rows[slot],n*4));
    ++*next; return 0;
}
static int stop(void *v,uint32_t slot,const uint32_t *r,uint32_t n) {
    (void)v;(void)slot;(void)r;(void)n;return 17;
}
static void test_rng(void) {
    void_a64_state_rng r;
    void_a64_state_seed(&r,5489);
    uint32_t expected[]={3499211612u,581869302u,3890346734u,3586334585u,545404204u};
    for(unsigned i=0;i<5;i++) assert(void_a64_state_rand(&r)==expected[i]);
    uint32_t mt[624]; mt[0]=314;
    for(unsigned i=1;i<624;i++)mt[i]=1812433253u*(mt[i-1]^(mt[i-1]>>30))+i;
    void_a64_state_seed(&r,314);
    for(unsigned i=0;i<4000;i++){
        if(i%624==0)for(unsigned j=0;j<624;j++){
            uint32_t y=(mt[j]&0x80000000u)|(mt[(j+1)%624]&0x7fffffffu);
            mt[j]=mt[(j+397)%624]^(y>>1)^((y&1)?0x9908b0dfu:0);
        }
        uint32_t y=mt[i%624];y^=y>>11;y^=(y<<7)&0x9d2c5680u;y^=(y<<15)&0xefc60000u;y^=y>>18;
        assert(y==void_a64_state_rand(&r));
    }
}
static void test_fold(void) {
    uint64_t keys[3];
    uint32_t vals[]={0,6,5,0,6,2,0,8,4,1,4,1,1,4,3};
    assert(!void_a64_state_fold(keys,3,0,vals,5));
    assert((uint32_t)keys[0]==2 && (uint32_t)keys[1]==1 && keys[2]==UINT64_MAX);
    assert(!void_a64_state_fold(keys,3,1,vals,5));
    assert((uint32_t)keys[0]==4 && (uint32_t)keys[1]==1 && keys[2]==UINT64_MAX);
    assert(void_a64_state_fold(keys,3,0,(uint32_t[]){3,0,0},1)==-1);
    assert(void_a64_state_fold(keys,3,0,(uint32_t[]){0,0,UINT32_MAX},1)==-1);
}
static unsigned cache_control(void *table) {
    uint32_t v;
    memcpy(&v,(const unsigned char *)table+28,sizeof v);
    return v;
}
static void test_cache_and_drift(void) {
    void_a64_state_query_desc q[]={{0,2,1,0,GROUPS},{0,2,1,1,GROUPS}};
    size_t bytes=BASE+GROUP_CACHE_TAIL;
    void *table=malloc(bytes),*legacy=malloc(BASE),*cache_only=malloc(BASE+4);
    assert(table && legacy && cache_only);
    assert(!void_a64_state_init(cache_only,BASE+4,CAP,FIELDS,q,2));
    assert(cache_control(cache_only)==0x80000000u);
    assert(void_a64_state_query(cache_only,0,0)==UINT32_MAX);
    assert(cache_control(cache_only)==0x80010000u);
    assert(void_a64_state_virtualize(cache_only,2,0,0)==-1);
    free(cache_only);
    assert(!void_a64_state_init(legacy,BASE,CAP,FIELDS,q,2));
    assert(cache_control(legacy)==0);
    assert(void_a64_state_query(legacy,0,0)==UINT32_MAX && cache_control(legacy)==0);
    assert(!void_a64_state_init(table,bytes,CAP,FIELDS,q,2));
    assert(cache_control(table)==0xe0000000u);
    assert(void_a64_state_query(table,0,0)==UINT32_MAX);
    assert(cache_control(table)==0xe0010000u);
    /* Actual hit key and value, then exact invalidation of stale answer. */
    assert(void_a64_state_query(table,0,0)==UINT32_MAX);
    assert(!void_a64_state_put(table,0,(uint32_t[]){0,4,1,5,1}));
    assert(cache_control(table)==0xe0000000u);
    assert(void_a64_state_query(table,0,0)==4);
    assert(cache_control(table)==0xe0010000u);
    assert(!void_a64_state_put(table,1,(uint32_t[]){0,7,5,1,0}));
    assert(void_a64_state_query(table,0,0)==4);
    assert(!void_a64_state_update(table,1,2,0));
    assert(void_a64_state_query(table,0,0)==7);
    assert(void_a64_state_query(table,1,0)==4 && cache_control(table)==0xe0011000u);
    assert(!void_a64_state_each(table,2,3));
    assert(cache_control(table)==0xe0000000u);
    assert(void_a64_state_query(table,0,0)==7);
    assert(!void_a64_state_delete(table,1));
    assert(void_a64_state_query(table,0,0)==4);
    assert(void_a64_state_query(table,0,GROUPS)==UINT64_MAX);
    assert(cache_control(table)==0xe0010000u);
    assert(void_a64_state_update(table,1,2,3)==-1);
    assert(cache_control(table)==0xe0010000u);
    assert(void_a64_state_drift(table,0,2,1)==-1);
    assert(void_a64_state_drift(table,0,2,0)==0);
    /* Compare fused drift against repeated each for both alias cases,
       vector lanes, tail, sparse rows, wraparound, and cache invalidation. */
    assert(!void_a64_state_init(table,bytes,CAP,FIELDS,q,2));
    memset(live,0,sizeof live);
    for(unsigned i=0;i<CAP;i++)if(i%3!=1){
        uint32_t vals[]={i%GROUPS,i,rand32(),rand32(),rand32()};
        assert(!void_a64_state_put(table,i,vals));
        assert(!void_a64_state_put(legacy,i,vals));
        memcpy(rows[i],vals,sizeof vals);live[i]=1;
    }
    unsigned counts[]={0,1,2,3,5,17,31,32,33,100};
    for(unsigned alias=0;alias<2;alias++) for(unsigned trial=0;trial<sizeof counts/sizeof counts[0];trial++){
        unsigned n=counts[trial],src=alias?2:3;
        assert(void_a64_state_query(table,0,0)==answer(0,0));
        assert(!void_a64_state_drift(table,2,src,n));
        for(unsigned j=0;j<n;j++){
            assert(!void_a64_state_each(legacy,2,src));
            for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]+=rows[i][src];
        }
        for(unsigned g=0;g<GROUPS;g++)for(unsigned m=0;m<2;m++){
            assert(void_a64_state_query(table,m,g)==answer(g,m));
            assert(void_a64_state_query(table,m,g)==void_a64_state_query(legacy,m,g));
        }
        unsigned next=0;
        assert(!void_a64_state_dump(table,compare,&next));
        next=0;assert(!void_a64_state_dump(legacy,compare,&next));
    }
    /* Huge n: compare modular formula rather than looping billions. */
    assert(!void_a64_state_drift(table,2,3,UINT32_MAX));
    for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]-=rows[i][3];
    unsigned next=0;assert(!void_a64_state_dump(table,compare,&next));
    assert(!void_a64_state_drift(table,2,2,UINT32_MAX));
    for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]=0;
    next=0;assert(!void_a64_state_dump(table,compare,&next));
    free(legacy);free(table);
}
static uint32_t peek_u32(void *table,size_t offset){
    uint32_t v;
    memcpy(&v,(unsigned char *)table+offset,4);
    return v;
}
static void write_u32(void *table,size_t offset,uint32_t value){
    memcpy((unsigned char *)table+offset,&value,4);
}
static uint32_t epoch(void *table){return peek_u32(table,BASE+136);}
static uint32_t stamp(void *table,unsigned q,unsigned group){
    return peek_u32(table,BASE+140+(q*4096+group)*8);
}
static uint32_t saved_answer(void *table,unsigned q,unsigned group){
    return peek_u32(table,BASE+144+(q*4096+group)*8);
}
static void assert_alternating(void *table) {
    uint32_t e=epoch(table);
    for(unsigned m=0;m<2;m++)for(unsigned g=0;g<GROUPS;g++){
        uint32_t expect=answer(g,m);
        assert(void_a64_state_query(table,m,g)==expect);
        assert(stamp(table,m,g)==e && saved_answer(table,m,g)==expect);
    }
    for(unsigned g=GROUPS;g--;)for(unsigned m=2;m--;){
        assert(void_a64_state_query(table,m,g)==answer(g,m));
        assert(stamp(table,m,g)==e);
    }
    assert(epoch(table)==e);
}
static void test_group_cache(void) {
    void_a64_state_query_desc q[]={{0,2,1,0,GROUPS},{0,2,1,1,GROUPS}};
    size_t bytes=BASE+GROUP_CACHE_TAIL;
    void *t=malloc(bytes+16),*old=malloc(BASE+136);
    assert(t&&old);
    memset((unsigned char *)t+bytes,0x6e,16);
    assert(!void_a64_state_init(t,bytes,CAP,FIELDS,q,2));
    assert(!void_a64_state_init(old,BASE+136,CAP,FIELDS,q,2));
    assert(cache_control(old)==0xc0000000u);
    assert(epoch(t)==1);
    memset(live,0,sizeof live);
    for(unsigned i=0;i<8;i++){
        uint32_t v[]={i%GROUPS,i,2*i+7,i+1,0};
        assert(!void_a64_state_put(t,i,v));memcpy(rows[i],v,sizeof v);live[i]=1;
        assert(epoch(t)==i+2);
    }
    assert_alternating(t);
    uint32_t prev=epoch(t);
    uint32_t v[]={1,17,3,8,9};
    assert(!void_a64_state_put(t,3,v));memcpy(rows[3],v,sizeof v);
    assert(epoch(t)==prev+1 && stamp(t,0,0)==prev);
    assert_alternating(t);
    prev=epoch(t);
    assert(!void_a64_state_update(t,3,2,UINT32_MAX));rows[3][2]=UINT32_MAX;
    assert(epoch(t)==prev+1);assert_alternating(t);
    prev=epoch(t);
    assert(!void_a64_state_delete(t,1));live[1]=0;
    assert(epoch(t)==prev+1);assert_alternating(t);
    prev=epoch(t);
    assert(!void_a64_state_each(t,2,3));
    for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]+=rows[i][3];
    assert(epoch(t)==prev+1);assert_alternating(t);
    prev=epoch(t);
    assert(!void_a64_state_drift(t,2,3,9));
    for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]+=9*rows[i][3];
    assert(epoch(t)==prev+1);assert_alternating(t);
    prev=epoch(t);
    assert(!void_a64_state_stream(t,2,(uint32_t[]){0,6,2,8,0,9},3));rows[0][2]=9;rows[2][2]=8;
    assert(epoch(t)==prev+3);assert_alternating(t);
    prev=epoch(t);
    void_a64_state_rng r;
    void_a64_state_seed(&r,345);
    assert(!void_a64_state_scatter(t,2,&r,0,511,17));
    assert(epoch(t)==prev+17);
    void_a64_state_seed(&r,345);
    for(unsigned i=0;i<17;i++){(void)void_a64_state_rand(&r);rows[0][2]=void_a64_state_rand(&r)&511;}
    assert_alternating(t);
    prev=epoch(t);
    assert(void_a64_state_update(t,1,2,5)==-1);
    assert(void_a64_state_delete(t,1)==-1);
    assert(void_a64_state_each(t,0,2)==-1);
    assert(!void_a64_state_drift(t,0,2,0));
    assert(void_a64_state_query(t,8,0)==UINT64_MAX);
    assert(epoch(t)==prev);
    // Simulate last possible generation and an ancient epoch 1 entry.
    // The next mutation must clear all entries before epoch 1 is reused.
    write_u32(t,BASE+136,UINT32_MAX);
    write_u32(t,BASE+140,1);
    write_u32(t,BASE+144,0xdecafbad);
    write_u32(t,28,0xe0000000u);
    assert(!void_a64_state_update(t,0,2,123));rows[0][2]=123;
    assert(epoch(t)==1 && stamp(t,0,0)==0 && stamp(t,1,2)==0);
    assert_alternating(t);
    // Virtual affine columns remain valid across multiple group cache hits.
    assert(!void_a64_state_init(t,bytes,CAP,FIELDS,q,2));
    memset(live,0,sizeof live);
    for(unsigned i=0;i<CAP;i++){
        uint32_t vals[]={1,i,2*i,7*i+1,0};
        assert(!void_a64_state_put(t,i,vals));memcpy(rows[i],vals,sizeof vals);live[i]=1;
    }
    prev=epoch(t);
    for(unsigned f=0;f<4;f++)assert(!void_a64_state_try_virtualize(t,f));
    assert(epoch(t)==prev);
    assert_alternating(t);
    assert(!void_a64_state_drift(t,2,3,11));
    for(unsigned i=0;i<CAP;i++)rows[i][2]+=11*rows[i][3];
    assert(epoch(t)==prev+1);assert_alternating(t);
    for(unsigned i=0;i<16;i++)assert(((unsigned char *)t)[bytes+i]==0x6e);
    free(t);free(old);
    // Last valid query/group index does not exceed the fixed array.
    size_t maxbytes=void_a64_state_size(1,FIELDS);
    size_t maxbase=192+16+FIELDS*4;
    t=malloc(maxbytes+16);assert(t);
    memset((unsigned char *)t+maxbytes,0x3c,16);
    void_a64_state_query_desc all[8];
    for(unsigned i=0;i<8;i++)all[i]=(void_a64_state_query_desc){0,2,1,i%2,4096};
    assert(!void_a64_state_init(t,maxbytes,1,FIELDS,all,8));
    assert(!void_a64_state_put(t,0,(uint32_t[]){4095,9,17,0,0}));
    assert(void_a64_state_query(t,7,4095)==9);
    assert(peek_u32(t,maxbase+140+32767*8)==2);
    assert(peek_u32(t,maxbase+144+32767*8)==9);
    assert(void_a64_state_query(t,0,0)==UINT32_MAX && void_a64_state_query(t,7,4095)==9);
    for(unsigned i=0;i<16;i++)assert(((unsigned char *)t)[maxbytes+i]==0x3c);
    free(t);
}
static void_a64_state_stats stats(void *table) {
    void_a64_state_stats v;
    assert(!void_a64_state_tune_stats(table,&v));
    return v;
}
static void test_indexed_cache(void) {
    void_a64_state_query_desc q[]={{0,2,1,0,GROUPS},{0,2,1,1,GROUPS}};
    size_t bytes=void_a64_state_size(CAP,FIELDS);
    void *t=malloc(bytes+16);assert(t);
    memset((unsigned char *)t+bytes,0x2d,16);
    assert(!void_a64_state_init(t,bytes,CAP,FIELDS,q,2));
    memset(live,0,sizeof live);
    for(unsigned i=0;i<9;i++){
        uint32_t vals[]={i%GROUPS,i,i+20,i+1,0};
        assert(!void_a64_state_put(t,i,vals));memcpy(rows[i],vals,sizeof vals);live[i]=1;
    }
    assert(stats(t).mode==0);
    assert_alternating(t);
    void_a64_state_stats before=stats(t);
    assert(before.mode==1 && before.scans==6 && before.cache_hits>=6);
    uint32_t e=epoch(t);
    // A payload update leaves every cached group current.
    assert(!void_a64_state_update(t,3,4,45));rows[3][4]=45;
    assert(epoch(t)==e);assert_alternating(t);
    assert(stats(t).scans==before.scans);
    // A loser improves to winner for query0, but remains nonwinner for
    // query1: cached keys update without any full-group scan.
    before=stats(t);
    assert(!void_a64_state_update(t,3,2,1));rows[3][2]=1;
    assert(epoch(t)==e && stamp(t,0,0)==e && saved_answer(t,0,0)==3);
    assert(stamp(t,1,0)==e);
    assert_alternating(t);
    assert(stats(t).scans==before.scans && stats(t).improved_winners>before.improved_winners);
    // Remove winner: only the corresponding group entry dirtied.
    before=stats(t);
    assert(!void_a64_state_delete(t,3));live[3]=0;
    assert(epoch(t)==e && stamp(t,0,0)==0);
    assert(stamp(t,1,0)==e && stamp(t,0,1)==e && stamp(t,0,2)==e);
    assert_alternating(t);
    assert(stats(t).scans==before.scans+1 && stats(t).dirty_groups==before.dirty_groups+1);
    // Migrate old group winner to another group and introduce a new best.
    before=stats(t);
    assert(!void_a64_state_update(t,0,0,2));rows[0][0]=2;
    assert(epoch(t)==e && stamp(t,0,0)==0);
    assert(stamp(t,0,2)==e && saved_answer(t,0,2)==0);
    assert(stamp(t,0,1)==e && stamp(t,1,1)==e);
    assert_alternating(t);
    assert(stats(t).scans==before.scans+1);
    // Add to a cached empty group, or grow high-water.
    assert(!void_a64_state_put(t,CAP-1,(uint32_t[]){1,9,0,0,0}));
    memcpy(rows[CAP-1],(uint32_t[]){1,9,0,0,0},sizeof rows[0]);live[CAP-1]=1;
    assert(stamp(t,0,1)==e && saved_answer(t,0,1)==9);
    assert_alternating(t);
    // Bulk each invalidates epoch and selects cold fallback.
    before=stats(t);
    assert(!void_a64_state_each(t,2,3));
    for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]+=rows[i][3];
    assert(epoch(t)==e+1 && stats(t).mode==0 && stats(t).epoch_invalidations==before.epoch_invalidations+1);
    assert_alternating(t);
    assert(stats(t).mode==1 && stats(t).scans==before.scans+6);
    // Randomized deletion, growth, migration, duplicate keys and sparse
    // writes while alternating queries; bulk operations periodically reset.
    for(unsigned step=0;step<10000;step++){
        unsigned slot=rand32()%CAP,op=rand32()%6;
        if(op<2){
            uint32_t v[]={rand32()%GROUPS,rand32()%5,rand32()%31,rand32(),0};
            assert(!void_a64_state_put(t,slot,v));memcpy(rows[slot],v,sizeof v);live[slot]=1;
        }else if(op==2){
            assert(void_a64_state_delete(t,slot)==(live[slot]?0:-1));live[slot]=0;
        }else if(op==3){
            unsigned f=rand32()%4;uint32_t value=rand32();
            if(f==0)value%=GROUPS;
            if(f==1)value%=5;
            assert(void_a64_state_update(t,slot,f,value)==(live[slot]?0:-1));
            if(live[slot])rows[slot][f]=value;
        }else if(op==4 && step%31==0){
            assert(!void_a64_state_each(t,2,3));
            for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]+=rows[i][3];
        }
        // Unlike epoch-only tier, expected some stamps current and others dirty.
        assert_alternating(t);
    }
    // Virtual removal must read coefficients, not stale materialized columns.
    assert(!void_a64_state_init(t,bytes,CAP,FIELDS,q,2));
    memset(live,0,sizeof live);
    for(unsigned i=0;i<CAP;i++){
        uint32_t vals[]={1,i,2*i,7*i+1,0};
        assert(!void_a64_state_put(t,i,vals));memcpy(rows[i],vals,sizeof vals);live[i]=1;
    }
    for(unsigned f=0;f<4;f++)assert(!void_a64_state_try_virtualize(t,f));
    assert(!void_a64_state_drift(t,2,3,5));
    for(unsigned i=0;i<CAP;i++)rows[i][2]+=5*rows[i][3];
    assert_alternating(t);e=epoch(t);
    assert(!void_a64_state_delete(t,CAP-1));live[CAP-1]=0;
    assert(epoch(t)==e && stamp(t,1,1)==0 && stamp(t,0,1)==e);
    assert_alternating(t);
    for(unsigned i=0;i<16;i++)assert(((unsigned char *)t)[bytes+i]==0x2d);
    free(t);
}
enum { MCAP=257, MG=7, MF=5,
       MBASE=192+((MCAP+15)&~15)+MCAP*MF*4,
       MHEAD=MBASE+GROUP_CACHE_TAIL+32768*8+64,
       MNEXT=MHEAD+16384, MPREV=MNEXT+MCAP*4 };
static uint32_t mrows[MCAP][MF];
static unsigned char mlive[MCAP];
static uint32_t manswer(unsigned group,unsigned max) {
    uint64_t best=UINT64_MAX;
    for(unsigned i=0;i<MCAP;i++)if(mlive[i]&&mrows[i][0]==group){
        uint64_t key=((uint64_t)(mrows[i][2]^(max?UINT32_MAX:0))<<32)|mrows[i][1];
        if(key<best)best=key;
    }
    return (uint32_t)best;
}
static void validate_links(void *table) {
    unsigned char seen[MCAP]={0};
    for(unsigned g=0;g<MG;g++){
        uint32_t prev=0,cur=peek_u32(table,MHEAD+4*g);
        unsigned count=0;
        while(cur){
            assert(cur<=MCAP && ++count<=MCAP);
            unsigned slot=cur-1;
            assert(!seen[slot] && mlive[slot] && mrows[slot][0]==g);
            assert(peek_u32(table,MPREV+4*slot)==prev);
            seen[slot]=1;prev=cur;
            cur=peek_u32(table,MNEXT+4*slot);
        }
    }
    assert(!memcmp(seen,mlive,sizeof seen));
}
static void member_queries(void *table,unsigned max){
    for(unsigned g=0;g<MG;g++)
        assert(void_a64_state_query(table,0,g)==manswer(g,max));
    validate_links(table);
}
static void test_membership(void) {
    size_t bytes=void_a64_state_size(MCAP,MF);
    assert(bytes==MPREV+MCAP*4);
    void *t=malloc(bytes+16);assert(t);
    memset((unsigned char *)t+bytes,0x6d,16);
    for(unsigned max=0;max<2;max++){
        void_a64_state_query_desc q={0,2,1,max,MG};
        assert(!void_a64_state_init(t,bytes,MCAP,MF,&q,1));
        memset(mlive,0,sizeof mlive);
        for(unsigned i=0;i<200;i++){
            uint32_t row[]={i%MG,i%9,rand32(),rand32(),0};
            assert(!void_a64_state_put(t,i,row));
            memcpy(mrows[i],row,sizeof row);mlive[i]=1;
        }
        assert(stats(t).mode==0);
        member_queries(t,max);
        assert(stats(t).mode==2 && stats(t).membership_repairs==MG);
        void_a64_state_stats before=stats(t);
        for(unsigned g=0;g<MG;g++)assert(void_a64_state_query(t,0,g)==manswer(g,max));
        assert(stats(t).membership_repairs==before.membership_repairs);
        // Random repeated mutations with sparse/deleted/migrated/reused nodes.
        for(unsigned step=0;step<9000;step++){
            unsigned slot=rand32()%MCAP, op=rand32()%7;
            if(op<2){
                uint32_t row[]={rand32()%MG,rand32()%17,rand32(),rand32(),0};
                assert(!void_a64_state_put(t,slot,row));
                memcpy(mrows[slot],row,sizeof row);mlive[slot]=1;
            }else if(op==2){
                assert(void_a64_state_delete(t,slot)==(mlive[slot]?0:-1));mlive[slot]=0;
            }else if(op==3||op==4){
                unsigned f=op==3?0:1+rand32()%4;
                uint32_t v=rand32();
                if(f==0)v%=MG;
                if(f==1)v%=17;
                assert(void_a64_state_update(t,slot,f,v)==(mlive[slot]?0:-1));
                if(mlive[slot])mrows[slot][f]=v;
            }else if(op==5 && step%57==0){
                assert(!void_a64_state_each(t,2,3));
                for(unsigned i=0;i<MCAP;i++)if(mlive[i])mrows[i][2]+=mrows[i][3];
                assert(stats(t).mode==2);
                validate_links(t);
            }
            member_queries(t,max);
            assert(stats(t).mode==2);
        }
        assert(stats(t).dirty_groups>0 && stats(t).improved_winners>0 &&
               stats(t).membership_repairs>before.membership_repairs);
    }
    // Virtual group must be read directly even after physical columns
    // are materialized by unrelated writes and bulk policy resets.
    void_a64_state_query_desc q={0,2,1,0,MG};
    assert(!void_a64_state_init(t,bytes,MCAP,MF,&q,1));
    memset(mlive,0,sizeof mlive);
    for(unsigned i=0;i<MCAP;i++){
        uint32_t row[]={1,i,2*i,7*i+1,0};
        assert(!void_a64_state_put(t,i,row));memcpy(mrows[i],row,sizeof row);mlive[i]=1;
    }
    for(unsigned f=0;f<4;f++)assert(!void_a64_state_try_virtualize(t,f));
    member_queries(t,0);assert(stats(t).mode==2);
    assert(!void_a64_state_drift(t,2,3,5));
    for(unsigned i=0;i<MCAP;i++)mrows[i][2]+=5*mrows[i][3];
    member_queries(t,0);
    assert(!void_a64_state_delete(t,0));mlive[0]=0;
    assert(!void_a64_state_update(t,1,0,6));mrows[1][0]=6;
    member_queries(t,0);
    for(unsigned i=0;i<16;i++)assert(((unsigned char *)t)[bytes+i]==0x6d);
    free(t);
}
static unsigned virtual_mask(void *table,size_t bytes){
    assert(bytes==BASE+INDEX_TAIL);
    return peek_u32(table,BASE+4);
}
static void test_virtual(void) {
    void_a64_state_query_desc q[]={{0,2,1,0,GROUPS},{0,2,1,1,GROUPS}};
    size_t bytes=void_a64_state_size(CAP,FIELDS);
    void *t=malloc(bytes),*old=malloc(BASE);
    assert(t&&old);
    assert(!void_a64_state_init(t,bytes,CAP,FIELDS,q,2));
    assert(!void_a64_state_init(old,BASE,CAP,FIELDS,q,2));
    assert(void_a64_state_virtualize(old,2,0,0)==-1);
    memset(live,0,sizeof live);
    const uint32_t sb=0xfffffff6u,sd=0xf0001001u,db=3,dd=7;
    for(unsigned i=0;i<CAP;i++)if(i%5!=3){
        uint32_t v[]={i%GROUPS,i,sb+sd*i,db+dd*i,i*5};
        assert(!void_a64_state_put(t,i,v));memcpy(rows[i],v,sizeof v);live[i]=1;
    }
    assert(void_a64_state_virtualize(t,2,sb+1,sd)==-1);
    assert(!virtual_mask(t,bytes));
    assert(!void_a64_state_virtualize(t,2,sb,sd));
    assert(!void_a64_state_virtualize(t,3,db,dd));
    assert(virtual_mask(t,bytes)==12);
    /* Lazy drift must update coefficients without touching row data. */
    uint64_t col_offset;memcpy(&col_offset,(unsigned char *)t+16,8);
    uint32_t before=peek_u32(t,col_offset+2*CAP*4);
    assert(!void_a64_state_drift(t,2,3,7));
    for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]+=7*rows[i][3];
    assert(virtual_mask(t,bytes)==12 && peek_u32(t,col_offset+2*CAP*4)==before);
    assert(!void_a64_state_drift(t,2,2,33));
    for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]=0;
    assert(virtual_mask(t,bytes)==12 && peek_u32(t,col_offset+2*CAP*4)==before);
    /* Query observes the lazy values directly, preserving representation
       and stale physical contents. A cached repeat is also exact. */
    assert(!void_a64_state_virtualize(t,1,0,1));
    for(unsigned g=0;g<GROUPS;g++)for(unsigned m=0;m<2;m++){
        assert(void_a64_state_query(t,m,g)==answer(g,m));
        assert(void_a64_state_query(t,m,g)==answer(g,m));
    }
    assert(virtual_mask(t,bytes)==14 && peek_u32(t,col_offset+2*CAP*4)==before);
    for(unsigned step=0;step<12;step++){
        assert(!void_a64_state_drift(t,2,3,3));
        for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]+=3*rows[i][3];
        for(unsigned g=0;g<GROUPS;g++)assert(void_a64_state_query(t,0,g)==answer(g,0));
        assert(virtual_mask(t,bytes)==14 && peek_u32(t,col_offset+2*CAP*4)==before);
    }
    /* Reset affine destination before mixed path test below. */
    assert(!void_a64_state_drift(t,2,2,32));
    for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]=0;
    unsigned next=0; assert(!void_a64_state_dump(t,compare,&next));assert(next==CAP);
    assert(!virtual_mask(t,bytes));
    /* Mixed virtual/nonvirtual fallback; dump materializes remaining pairs. */
    assert(!void_a64_state_virtualize(t,2,0,0));
    assert(!void_a64_state_virtualize(t,3,db,dd));
    assert(!void_a64_state_drift(t,3,2,4));
    assert(virtual_mask(t,bytes)==12);
    assert(!void_a64_state_drift(t,2,4,2));
    for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][2]+=2*rows[i][4];
    assert(!virtual_mask(t,bytes));
    assert(!void_a64_state_virtualize(t,2,0,10));
    assert(!void_a64_state_virtualize(t,3,db,dd));
    next=0; assert(!void_a64_state_dump(t,compare,&next));assert(next==CAP);
    assert(!virtual_mask(t,bytes));
    /* Partial writes and deletes preserve every unaffected slot. */
    assert(!void_a64_state_virtualize(t,3,db,dd));
    assert(!void_a64_state_delete(t,0)); live[0]=0;
    assert(virtual_mask(t,bytes)==8);
    assert(!void_a64_state_update(t,1,3,100)); rows[1][3]=100;
    assert(!virtual_mask(t,bytes));
    assert(!void_a64_state_virtualize(t,4,0,5));
    uint32_t newrow[]={0,9,4,5,6};
    assert(!void_a64_state_put(t,0,newrow)); memcpy(rows[0],newrow,sizeof newrow);live[0]=1;
    assert(!virtual_mask(t,bytes));
    next=0;assert(!void_a64_state_dump(t,compare,&next));assert(next==CAP);
    /* A constant group can also be virtual, as can score and tie. */
    assert(!void_a64_state_init(t,bytes,CAP,FIELDS,q,2));
    for(unsigned i=0;i<CAP;i++)assert(!void_a64_state_put(t,i,(uint32_t[]){1,i,2*i,0,0}));
    assert(!void_a64_state_virtualize(t,0,1,0));
    assert(!void_a64_state_virtualize(t,1,0,1));
    assert(!void_a64_state_virtualize(t,2,0,2));
    assert(virtual_mask(t,bytes)==7);
    assert(void_a64_state_query(t,0,0)==UINT32_MAX);
    assert(void_a64_state_query(t,0,1)==0);
    assert(void_a64_state_query(t,1,1)==CAP-1);
    assert(virtual_mask(t,bytes)==7);
    free(t);free(old);
}
static void test_virtual_discovery(void) {
    void_a64_state_query_desc q[]={{0,2,1,0,GROUPS},{0,2,1,1,GROUPS}};
    size_t bytes=void_a64_state_size(CAP,FIELDS);
    void *t=malloc(bytes);
    assert(t);
    assert(!void_a64_state_init(t,bytes,CAP,FIELDS,q,2));
    assert(void_a64_state_try_virtualize(t,2)==-1);
    assert(!void_a64_state_put(t,0,(uint32_t[]){1,0,9,3,0}));
    assert(!void_a64_state_put(t,2,(uint32_t[]){1,2,13,7,10}));
    assert(void_a64_state_try_virtualize(t,2)==-1); // slot 1 not live
    assert(!void_a64_state_put(t,1,(uint32_t[]){1,1,11,5,8}));
    assert(!void_a64_state_try_virtualize(t,2)); // affine, slots 0/1 live
    assert(!void_a64_state_try_virtualize(t,3));
    assert(void_a64_state_try_virtualize(t,4)==-1); // non-affine
    assert(virtual_mask(t,bytes)==12);
    uint64_t col_offset;memcpy(&col_offset,(unsigned char *)t+16,8);
    uint32_t oldscore=peek_u32(t,col_offset+2*CAP*4);
    assert(!void_a64_state_drift(t,2,3,4));
    assert(void_a64_state_query(t,0,1)==0);
    unsigned cache=cache_control(t);
    assert(!void_a64_state_try_virtualize(t,2)); // physical data stale
    assert(cache_control(t)==cache && peek_u32(t,col_offset+2*CAP*4)==oldscore);
    assert(!void_a64_state_delete(t,0));
    assert(!void_a64_state_try_virtualize(t,2)); // already virtual despite missing slot 0
    assert(void_a64_state_query(t,0,1)==1);
    /* Dense endpoint shortcut and fallback for sparse rows, tie wraps,
       score wraps and constant score. */
    assert(!void_a64_state_init(t,bytes,CAP,FIELDS,q,2));
    for(unsigned i=0;i<CAP;i++)assert(!void_a64_state_put(t,i,(uint32_t[]){1,i,2*i,0,0}));
    for(unsigned f=0;f<3;f++)assert(!void_a64_state_try_virtualize(t,f));
    assert(void_a64_state_query(t,0,1)==0 && void_a64_state_query(t,1,1)==CAP-1);
    assert(void_a64_state_query(t,0,0)==UINT32_MAX);
    assert(!void_a64_state_delete(t,0));
    assert(!void_a64_state_delete(t,CAP-1));
    assert(void_a64_state_query(t,0,1)==1 && void_a64_state_query(t,1,1)==CAP-2);
    for(unsigned mode=0;mode<4;mode++){
        assert(!void_a64_state_init(t,bytes,CAP,FIELDS,q,2));
        memset(live,0,sizeof live);
        for(unsigned i=0;i<CAP;i++){
            /* Keep tie != UINT32_MAX while exercising wrapping sequences. */
            uint32_t v[]={1, mode==1?0xfffffffdu+4*i:i*2,
                            mode<2?7:mode==2?0xfffffff0u+31*i:100-i,0,0};
            assert(v[1]!=UINT32_MAX);
            assert(!void_a64_state_put(t,i,v));memcpy(rows[i],v,sizeof v);live[i]=1;
        }
        for(unsigned f=0;f<3;f++)assert(!void_a64_state_try_virtualize(t,f));
        for(unsigned g=0;g<GROUPS;g++)for(unsigned m=0;m<2;m++)
            assert(void_a64_state_query(t,m,g)==answer(g,m));
        assert(virtual_mask(t,bytes)==7);
    }
    free(t);
}
static uint64_t reference_affine(unsigned n,uint32_t a,uint32_t b,
                                 uint32_t ta,uint32_t tb,unsigned max){
    uint64_t best=UINT64_MAX;
    for(unsigned i=0;i<n;i++){
        uint32_t score=b+a*i,tie=tb+ta*i;
        uint64_t key=((uint64_t)(score^(max?UINT32_MAX:0))<<32)|tie;
        if(key<best)best=key;
    }
    return best;
}
static void test_modular_affine(void) {
    uint32_t slopes[]={0,1,2,3,0x40000000u,0x80000000u,0xfffffffdu,UINT32_MAX};
    unsigned counts[]={1,2,3,17,257,1025,131072};
    assert(void_a64_state_affine_key(0,1,2,3,4,0)==UINT64_MAX);
    assert(void_a64_state_affine_key(131073,1,2,3,4,0)==UINT64_MAX);
    assert(void_a64_state_affine_key(1,1,2,3,4,2)==UINT64_MAX);
    for(unsigned k=0;k<sizeof counts/sizeof counts[0];k++)
        for(unsigned i=0;i<sizeof slopes/sizeof slopes[0];i++)
            for(unsigned j=0;j<sizeof slopes/sizeof slopes[0];j++)
                for(unsigned max=0;max<2;max++){
                    uint32_t b=rand32(),tb=rand32();
                    assert(void_a64_state_affine_key(counts[k],slopes[i],b,slopes[j],tb,max)
                           ==reference_affine(counts[k],slopes[i],b,slopes[j],tb,max));
                }
    for(unsigned trial=0;trial<2500;trial++){
        unsigned n=1+rand32()%4096,max=rand32()&1;
        uint32_t a=rand32(),b=rand32(),ta=rand32(),tb=rand32();
        if(trial%3==0)a<<=trial%32;
        if(trial%7==0)a=0;
        assert(void_a64_state_affine_key(n,a,b,ta,tb,max)==reference_affine(n,a,b,ta,tb,max));
    }
    // Exercise guarded query lowering, not only the pure helper.
    enum { N=1025, F=4 };
    size_t bytes=void_a64_state_size(N,F);
    void *t=malloc(bytes);assert(t);
    void_a64_state_query_desc q[]={{0,2,1,0,1},{0,2,1,1,1}};
    assert(!void_a64_state_init(t,bytes,N,F,q,2));
    uint32_t a=0x80000000u,b=0xffe00000u,ta=0x80000002u,tb=6,
             da=0x9e3779b9u,db=0xffffffeeu;
    for(unsigned i=0;i<N;i++)assert(!void_a64_state_put(t,i,(uint32_t[]){0,tb+ta*i,b+a*i,db+da*i}));
    for(unsigned f=0;f<F;f++)assert(!void_a64_state_try_virtualize(t,f));
    for(unsigned step=0;step<50;step++){
        assert(!void_a64_state_drift(t,2,3,step+1));
        a+=da*(step+1);b+=db*(step+1);
        for(unsigned max=0;max<2;max++){
            uint64_t expect=reference_affine(N,a,b,ta,tb,max);
            assert(void_a64_state_query(t,max,0)==(uint32_t)expect);
        }
    }
    free(t);
}
static double seconds(void){
    struct timespec ts;
    assert(!clock_gettime(CLOCK_MONOTONIC,&ts));
    return (double)ts.tv_sec+(double)ts.tv_nsec*1e-9;
}
static uint64_t benchmark_one(int indexed,double *elapsed,void_a64_state_stats *out){
    enum { N=32768, G=64, R=2048, F=3 };
    size_t base=192+N+N*F*4;
    size_t bytes=indexed?void_a64_state_size(N,F):base+GROUP_CACHE_TAIL;
    void *t=malloc(bytes);assert(t);
    void_a64_state_query_desc q={0,2,1,0,G};
    assert(!void_a64_state_init(t,bytes,N,F,&q,1));
    for(unsigned i=0;i<N;i++)assert(!void_a64_state_put(t,i,(uint32_t[]){i%G,i,i}));
    uint64_t checksum=0;
    double start=seconds();
    for(unsigned r=0;r<R;r++){
        unsigned group=r%G;
        uint32_t old=(uint32_t)void_a64_state_query(t,0,group);
        assert(old==r);
        assert(!void_a64_state_update(t,old,2,N+r));
        uint32_t next=(uint32_t)void_a64_state_query(t,0,group);
        assert(next==r+G);
        checksum=checksum*33+next;
    }
    *elapsed=seconds()-start;
    if(indexed)*out=stats(t);
    free(t);
    return checksum;
}
static double median3(double *v){
    if(v[0]>v[1]){double t=v[0];v[0]=v[1];v[1]=t;}
    if(v[1]>v[2]){double t=v[1];v[1]=v[2];v[2]=t;}
    return v[0]>v[1]?v[0]:v[1];
}
static void run_benchmark(void){
    double baseline[3],indexed[3];
    void_a64_state_stats st={0};
    for(unsigned trial=0;trial<3;trial++){
        uint64_t a,b;
        if(trial%2){b=benchmark_one(1,&indexed[trial],&st);a=benchmark_one(0,&baseline[trial],&st);}
        else{a=benchmark_one(0,&baseline[trial],&st);b=benchmark_one(1,&indexed[trial],&st);}
        assert(a==b);
    }
    double a=median3(baseline),b=median3(indexed);
    printf("Grouped winner-update microbenchmark: 32768 rows, 64 groups, 2048 updates+paired queries, median 3 runs; epoch-only %.3f ms, membership %.3f ms, %.2fx; checksums and every winner verified.\n",a*1e3,b*1e3,a/b);
    printf("Membership counters: %llu repairs, %llu dirty groups, %llu cache hits.\n",(unsigned long long)st.membership_repairs,(unsigned long long)st.dirty_groups,(unsigned long long)st.cache_hits);
}
int main(int argc,char **argv) {
    if(argc==2&&!strcmp(argv[1],"--benchmark")){run_benchmark();return 0;}
    test_rng();
    test_fold();
    test_cache_and_drift();
    test_group_cache();
    test_indexed_cache();
    test_membership();
    test_modular_affine();
    test_virtual();
    test_virtual_discovery();
    memset(live,0,sizeof live);
    void_a64_state_query_desc q[]={{0,2,1,0,GROUPS},{0,2,1,1,GROUPS}};
    size_t bytes=void_a64_state_size(CAP,FIELDS);
    assert(bytes && !void_a64_state_size(0,FIELDS) && !void_a64_state_size(CAP,17));
    void *table=malloc(bytes+16); assert(table && !((uintptr_t)table&15));
    memset(table,0xba,bytes+16);
    assert(void_a64_state_init(table,BASE-1,CAP,FIELDS,q,2)==-1);
    assert(!void_a64_state_init(table,bytes,CAP,FIELDS,q,2));
    /* Invalid query and mutation, empty sentinel, capacity edge. */
    assert(void_a64_state_query(table,0,0)==UINT32_MAX);
    assert(void_a64_state_query(table,0,GROUPS)==UINT64_MAX);
    assert(void_a64_state_query(table,2,0)==UINT64_MAX);
    assert(void_a64_state_update(table,0,2,9)==-1);
    assert(void_a64_state_delete(table,0)==-1);
    assert(void_a64_state_each(table,0,2)==-1);
    assert(void_a64_state_each(table,1,2)==-1);
    for(unsigned step=0;step<10000;step++) {
        unsigned slot=rand32()%CAP, op=rand32()%8;
        if(op==0||op==1) {
            uint32_t v[]={rand32()%GROUPS,rand32()%11,rand32()%19,rand32(),rand32()};
            assert(!void_a64_state_put(table,slot,v)); memcpy(rows[slot],v,sizeof v);live[slot]=1;
        } else if(op==2) {
            assert(void_a64_state_delete(table,slot)==(live[slot]?0:-1));live[slot]=0;
        } else if(op==3) {
            unsigned col=rand32()%FIELDS;
            uint32_t val=rand32();
            if(col==0) val%=GROUPS;
            if(col==1 && val==UINT32_MAX) val=0;
            assert(void_a64_state_update(table,slot,col,val)==(live[slot]?0:-1));
            if(live[slot])rows[slot][col]=val;
        } else if(op==4) {
            unsigned dst=2+rand32()%3,src=rand32()%FIELDS;
            assert(!void_a64_state_each(table,dst,src));
            for(unsigned i=0;i<CAP;i++)if(live[i])rows[i][dst]+=rows[i][src];
        } else if(op==5) {
            uint32_t invalid[]={GROUPS,1,2,3,4};
            assert(void_a64_state_put(table,slot,invalid)==-1);
            assert(void_a64_state_update(table,slot,1,UINT32_MAX)==-1);
        } else if(op==6) {
            uint32_t invalid[]={0,UINT32_MAX,2,3,4};
            assert(void_a64_state_put(table,slot,invalid)==-1);
            assert(void_a64_state_put(table,CAP,invalid)==-1);
        }
        for(unsigned g=0;g<GROUPS;g++) for(unsigned m=0;m<2;m++)
            assert(void_a64_state_query(table,m,g)==answer(g,m));
        unsigned next=0;
        assert(!void_a64_state_dump(table,compare,&next));
        while(next<CAP&&!live[next])++next;
        assert(next==CAP);
    }
    /* Source-order stream/scatter and deterministic RNG consumption. */
    memset(live,0,sizeof live);
    assert(!void_a64_state_init(table,bytes,CAP,FIELDS,q,2));
    for(unsigned i=0;i<8;i++) {
        uint32_t v[]={0,i,i,0,0};
        assert(!void_a64_state_put(table,i,v));memcpy(rows[i],v,sizeof v);live[i]=1;
    }
    uint32_t stream[]={0,1,0,2,7,9};
    assert(!void_a64_state_stream(table,2,stream,3)); rows[0][2]=2;rows[7][2]=9;
    assert(void_a64_state_stream(table,2,(uint32_t[]){0,3,8,5,0,6},3)==-1);rows[0][2]=3;
    void_a64_state_rng r,s;
    void_a64_state_seed(&r,314);void_a64_state_seed(&s,314);
    assert(!void_a64_state_scatter(table,2,&r,7,1023,1000));
    for(unsigned i=0;i<1000;i++){
        unsigned slot=void_a64_state_rand(&s)&7;
        rows[slot][2]=void_a64_state_rand(&s)&1023;
    }
    assert(r.index==s.index && !memcmp(r.words,s.words,sizeof r.words));
    unsigned next=0;assert(!void_a64_state_dump(table,compare,&next));
    assert(next==8);
    assert(void_a64_state_query(table,0,0)==answer(0,0));
    assert(void_a64_state_put(table,0,(uint32_t[]){0,0,0,0,0})==0);
    assert(void_a64_state_dump(table,stop,NULL)==17);
    for(unsigned i=0;i<16;i++) assert(((unsigned char *)table)[bytes+i]==0xba);
    free(table);
    puts("PASS: AAPCS64 native state SoA, put/update/delete, min/max grouped queries, each, ordered dump, bounds, epoch and adaptive indexed and membership query/group cache, fused drift, checked/automatic virtual columns and dense and modular affine queries, MT19937, fold, stream, scatter and differential checks");
}
