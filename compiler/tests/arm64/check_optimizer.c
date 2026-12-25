#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint32_t op,dst; uint64_t a,b,c; } Record;
typedef struct { Record *buf; uint64_t cap,count,regs,blocks; } Context;
typedef struct { unsigned char *code; uint64_t cap,len; uint64_t *labels,lcap,lcount;
                  unsigned char *fix; uint64_t fcap,fcount; } Emitter;
extern int optimize(Context *, void *, uint64_t);
extern int compile_cfg(Context *, Emitter *, void *, uint64_t);
enum { BLOCK=1, CONST, ADD, SUB, JUMP, BRANCH, RETURN, MUL=18, AND, OR, XOR, EQ, ULT, U32 };
#define R(op,dst,a,b,c) {op,dst,a,b,c}
static void check_scalar_folding(void) {
    uint64_t scratch[384];
    const struct { uint32_t op; uint64_t a,b,result; } vectors[] = {
        {MUL,UINT64_MAX,UINT64_MAX,1},
        {MUL,UINT64_C(1)<<63,2,0},
        {AND,0xf0,0x5a,0x50},
        {OR,0xf0,0x5a,0xfa},
        {XOR,0xf0,0x5a,0xaa},
        {EQ,UINT64_MAX,UINT64_MAX,1},
        {EQ,UINT64_MAX,0,0},
        {ULT,0,UINT64_MAX,1},
        {ULT,UINT64_MAX,1,0},
        {ULT,42,42,0},
        {U32,UINT64_C(0xffffffff89abcdef),UINT64_MAX,0x89abcdef},
        {U32,UINT64_C(1)<<32,0,0}
    };
    for (unsigned i=0;i<sizeof vectors/sizeof vectors[0];i++) {
        Record r[] = {R(BLOCK,0,0,0,0),R(CONST,0,vectors[i].a,0,0),
                      R(CONST,1,vectors[i].b,0,0),R(vectors[i].op,0,0,vectors[i].op==U32 ? 0 : 1,0),
                      R(RETURN,0,0,0,0)};
        Context ctx={r,5,5,2,1};
        assert(optimize(&ctx,scratch,sizeof scratch)==0);
        const Record expected[]={R(BLOCK,0,0,0,0),
            R(CONST,0,vectors[i].result,0,0),R(RETURN,0,0,0,0)};
        assert(ctx.count==3 && !memcmp(expected,r,sizeof expected));
    }
    /* Entry definitions are preserved when a conditional folds away a
       path with scalar ops; cross-block propagation is deliberately off. */
    Record r[]={R(BLOCK,0,0,0,0),R(CONST,0,0,0,0),R(CONST,1,7,0,0),
        R(CONST,2,9,0,0),R(MUL,3,1,2,0),R(BRANCH,0,0,1,2),
        R(BLOCK,0,1,0,0),R(MUL,1,1,2,0),R(U32,1,1,0,0),R(RETURN,0,1,0,0),
        R(BLOCK,0,2,0,0),R(RETURN,0,2,0,0)};
    Context ctx={r,12,12,4,3};
    assert(optimize(&ctx,scratch,sizeof scratch)==0);
    const Record expected[]={R(BLOCK,0,0,0,0),R(CONST,1,7,0,0),
        R(CONST,2,9,0,0),R(JUMP,0,2,0,0),
        R(BLOCK,0,1,0,0),R(MUL,1,1,2,0),R(U32,1,1,0,0),R(RETURN,0,1,0,0),
        R(BLOCK,0,2,0,0),R(RETURN,0,2,0,0)};
    assert(ctx.count==10 && !memcmp(expected,r,sizeof expected));
    puts("PASS: scalar folds, unsigned comparisons, low32 zero extension, and cross-block/DCE safety");
}
static void check_effects(void) {
    uint64_t scratch[384];
    enum { PARAM=8, ARG=9, CALL=10, EXTERNAL=11, STORE=34, LOAD=35 };
    Record r[]={R(BLOCK,0,0,0,0),R(PARAM,0,0,0,0),
        R(CONST,1,40,0,0),R(CONST,2,2,0,0),R(ADD,1,1,2,0),
        R(CONST,3,777,0,0),R(ARG,0,1,0,0),R(CALL,1,0,1,0),
        R(CONST,4,9,0,0),R(ADD,5,1,4,0),R(STORE,0,0,5,0),
        R(LOAD,6,0,0,0),R(RETURN,0,6,0,0)};
    Context ctx={r,13,13,7,1};
    assert(optimize(&ctx,scratch,sizeof scratch)==0);
    const Record expected[]={R(BLOCK,0,0,0,0),R(PARAM,0,0,0,0),
        R(CONST,1,42,0,0),R(ARG,0,1,0,0),R(CALL,1,0,1,0),
        R(CONST,4,9,0,0),R(ADD,5,1,4,0),R(STORE,0,0,5,0),
        R(LOAD,6,0,0,0),R(RETURN,0,6,0,0)};
    assert(ctx.count==10 && !memcmp(expected,r,sizeof expected));
    /* External symbol is not a register; a dead call or load must remain. */
    Record ext[]={R(BLOCK,0,0,0,0),R(PARAM,0,0,0,0),
        R(EXTERNAL,1,999,0,0),R(LOAD,1,0,0,0),R(RETURN,0,0,0,0)};
    Context ex={ext,5,5,2,1};
    Record saved[5];memcpy(saved,ext,sizeof ext);
    assert(optimize(&ex,scratch,sizeof scratch)==0);
    assert(ex.count==5 && !memcmp(saved,ext,sizeof ext));

    /* Invalid programs must not become valid merely because a dead CONST
       was removed. Verify parameter-prefix / argument-interruption checks. */
    Record invalid[]={R(BLOCK,0,0,0,0),R(CONST,1,9,0,0),R(PARAM,0,0,0,0),
                     R(RETURN,0,0,0,0)};
    Record old[4];memcpy(old,invalid,sizeof invalid);
    Context bad={invalid,4,4,2,1};
    assert(optimize(&bad,scratch,sizeof scratch)==-1);
    assert(!memcmp(old,invalid,sizeof invalid));
    Record interrupted[]={R(BLOCK,0,0,0,0),R(PARAM,0,0,0,0),R(ARG,0,0,0,0),
                         R(CONST,1,7,0,0),R(CALL,1,0,1,0),R(RETURN,0,1,0,0)};
    Record old2[6];memcpy(old2,interrupted,sizeof interrupted);
    Context bad2={interrupted,6,6,2,1};
    assert(optimize(&bad2,scratch,sizeof scratch)==-1);
    assert(!memcmp(old2,interrupted,sizeof interrupted));
    Record undef[]={R(BLOCK,0,0,0,0),R(ADD,0,1,1,0),R(RETURN,0,0,0,0)};
    Record old3[3];memcpy(old3,undef,sizeof undef);
    Context bad3={undef,3,3,2,1};
    assert(optimize(&bad3,scratch,sizeof scratch)==-1);
    assert(!memcmp(old3,undef,sizeof undef));
    /* HFA call modes 7..10 and contiguous result lane 1..3 use implicit
       ABI return registers; memory args read only their source pointer. */
    enum { CALL_TYPED=15, RESULT_LANE=29, RETURN_LANE=36, RETURN_HFA=37, ARG_MEMORY=38 };
    Record hfa[]={R(BLOCK,0,0,0,0),R(PARAM,0,0,0,0),
        R(CONST,1,0x1234,0,0),R(ARG_MEMORY,0,1,(UINT64_C(8)<<32)|24,4),
        R(CALL_TYPED,1,0,1,8),R(RESULT_LANE,2,1,1,0),
        R(RESULT_LANE,3,2,1,0),R(RESULT_LANE,4,3,1,0),
        R(RETURN_LANE,0,1,1,0),R(RETURN_LANE,0,2,1,1),
        R(RETURN_LANE,0,3,1,2),R(RETURN_LANE,0,4,1,3),
        R(RETURN_HFA,0,4,1,0)};
    Record hfa_saved[13]; memcpy(hfa_saved,hfa,sizeof hfa);
    Context h={hfa,13,13,5,1};
    assert(optimize(&h,scratch,sizeof scratch)==0);
    assert(h.count==13 && !memcmp(hfa_saved,hfa,sizeof hfa));
    hfa[6].a=3; /* missing result lane 2 */
    memcpy(hfa_saved,hfa,sizeof hfa);
    assert(optimize(&h,scratch,sizeof scratch)==-1);
    assert(!memcmp(hfa_saved,hfa,sizeof hfa));
    hfa[6].a=2;
    hfa[9].c=2; /* nonsequential return lane */
    memcpy(hfa_saved,hfa,sizeof hfa);
    assert(optimize(&h,scratch,sizeof scratch)==-1);
    assert(!memcmp(hfa_saved,hfa,sizeof hfa));
    enum { PARAM_MEMORY=39, PARAM_AUTO=40 };
    Record classified[]={R(BLOCK,0,0,0,0),
        R(PARAM_MEMORY,0,0,(UINT64_C(8)<<32)|16,4),
        R(PARAM_AUTO,1,0,0,0),R(LOAD,2,0,0,0),
        R(ADD,2,2,1,0),R(RETURN,0,2,0,0)};
    Record classified_saved[6]; memcpy(classified_saved,classified,sizeof classified);
    Context cl={classified,6,6,3,1};
    assert(optimize(&cl,scratch,sizeof scratch)==0);
    assert(cl.count==6 && !memcmp(classified_saved,classified,sizeof classified));
    classified[2].op=PARAM; /* auto/explicit ABI cursor mix forbidden */
    memcpy(classified_saved,classified,sizeof classified);
    assert(optimize(&cl,scratch,sizeof scratch)==-1);
    assert(!memcmp(classified_saved,classified,sizeof classified));
    enum { RETURN_VECTOR=41, RETURN_VECTOR_REG=42 };
    Record vector[]={R(BLOCK,0,0,0,0),R(PARAM_AUTO,0,0,0,0),
        R(CALL_TYPED,1,0,0,11),R(RESULT_LANE,2,1,3,0),
        R(RETURN_VECTOR_REG,0,1,2,0)};
    Record vector_saved[5]; memcpy(vector_saved,vector,sizeof vector);
    Context ve={vector,5,5,3,1};
    assert(optimize(&ve,scratch,sizeof scratch)==0);
    assert(ve.count==5 && !memcmp(vector_saved,vector,sizeof vector));
    vector[3].b=2; memcpy(vector_saved,vector,sizeof vector);
    assert(optimize(&ve,scratch,sizeof scratch)==-1);
    assert(!memcmp(vector_saved,vector,sizeof vector));
    Record vecmem[]={R(BLOCK,0,0,0,0),R(PARAM_MEMORY,0,0,(UINT64_C(16)<<32)|16,6),
        R(RETURN_VECTOR,0,0,0,0)};
    Record vecmem_saved[3]; memcpy(vecmem_saved,vecmem,sizeof vecmem);
    Context vm={vecmem,3,3,1,1};
    assert(optimize(&vm,scratch,sizeof scratch)==0);
    assert(vm.count==3 && !memcmp(vecmem_saved,vecmem,sizeof vecmem));
    enum { ARG_VAR=43, PARAM_VAR=44 };
    Record var[]={R(BLOCK,0,0,0,0),R(PARAM_AUTO,0,0,0,0),
        R(PARAM_VAR,1,0,0,0),R(PARAM_VAR,2,1,0,0),
        R(ARG_VAR,0,1,0,0),R(ARG_VAR,1,2,1,0),
        R(CALL_TYPED,3,0,2,0),R(RETURN,0,3,0,0)};
    Record var_saved[8]; memcpy(var_saved,var,sizeof var);
    Context va={var,8,8,4,1};
    assert(optimize(&va,scratch,sizeof scratch)==0);
    assert(va.count==8 && !memcmp(var_saved,var,sizeof var));
    var[3].op=PARAM_AUTO; memcpy(var_saved,var,sizeof var);
    assert(optimize(&va,scratch,sizeof scratch)==-1);
    assert(!memcmp(var_saved,var,sizeof var));
    var[3].op=PARAM_VAR; var[5].op=14; /* ARG_TYPED after suffix */
    memcpy(var_saved,var,sizeof var);
    assert(optimize(&va,scratch,sizeof scratch)==-1);
    assert(!memcmp(var_saved,var,sizeof var));
    enum { VA_START=45, VA_ARG=46, VA_END=47 };
    Record dynamic_va[]={R(BLOCK,0,0,0,0),R(PARAM_AUTO,0,0,0,0),
        R(CONST,1,0,0,0),R(VA_START,2,0,0,0),R(ADD,3,2,1,0),
        R(VA_ARG,4,3,0,0),R(VA_END,0,3,0,0),
        R(VA_ARG,4,3,1,0), /* runtime-ended use must still trap */
        R(RETURN,0,0,0,0)};
    Record va_saved[9];memcpy(va_saved,dynamic_va,sizeof dynamic_va);
    Context dyn={dynamic_va,9,9,5,1};
    assert(optimize(&dyn,scratch,sizeof scratch)==0);
    assert(dyn.count==9 && !memcmp(va_saved,dynamic_va,sizeof dynamic_va));
    dynamic_va[3].op=CONST;memcpy(va_saved,dynamic_va,sizeof dynamic_va);
    assert(optimize(&dyn,scratch,sizeof scratch)==-1); /* no VA_START */
    assert(!memcmp(va_saved,dynamic_va,sizeof dynamic_va));
    dynamic_va[3].op=VA_START; dynamic_va[7]= (Record)R(VA_START,4,0,0,0);
    memcpy(va_saved,dynamic_va,sizeof dynamic_va);
    assert(optimize(&dyn,scratch,sizeof scratch)==-1); /* duplicate */
    assert(!memcmp(va_saved,dynamic_va,sizeof dynamic_va));
    enum { RETURN_HVA_MEMORY=48, RESULT_HVA_MEMORY=49 };
    /* Pointer may alias incoming memory; HVA capture writes through it,
       and HVA return reads it. The call's low64 vreg need not be used. */
    Record hva[]={R(BLOCK,0,0,0,0),R(PARAM_AUTO,0,0,0,0),
        R(PARAM_MEMORY,1,0,(UINT64_C(16)<<32)|64,(UINT64_C(4)<<32)|7),
        R(ARG_MEMORY,0,1,(UINT64_C(16)<<32)|64,(UINT64_C(4)<<32)|7),
        R(CALL_TYPED,2,0,1,14),R(RESULT_HVA_MEMORY,0,1,4,0),
        R(RETURN_HVA_MEMORY,0,1,4,0)};
    Record hva_saved[7];memcpy(hva_saved,hva,sizeof hva);
    Context hv={hva,7,7,3,1};
    assert(optimize(&hv,scratch,sizeof scratch)==0);
    assert(hv.count==7 && !memcmp(hva_saved,hva,sizeof hva));
    hva[5].b=3; memcpy(hva_saved,hva,sizeof hva);
    assert(optimize(&hv,scratch,sizeof scratch)==-1);
    assert(!memcmp(hva_saved,hva,sizeof hva));
    Record delayed[]={R(BLOCK,0,0,0,0),R(PARAM_AUTO,0,0,0,0),
        R(PARAM_AUTO,1,0,0,0),R(CALL_TYPED,2,0,0,11),
        R(CONST,2,7,0,0),R(RESULT_HVA_MEMORY,0,1,1,0),R(RETURN_HVA_MEMORY,0,1,1,0)};
    Record delayed_saved[7];memcpy(delayed_saved,delayed,sizeof delayed);
    Context hd={delayed,7,7,3,1};
    assert(optimize(&hd,scratch,sizeof scratch)==-1);
    assert(!memcmp(delayed_saved,delayed,sizeof delayed));
    puts("PASS: effect-aware folding and DCE, ABI/memory order, dominance and malformed sequence safety");
}
int main(int argc, char **argv) {
    check_scalar_folding();
    check_effects();
    uint64_t scratch[384] = {0};
    Record r[] = {
        R(BLOCK,0,0,0,0), R(CONST,0,UINT64_MAX,0,0),
        R(CONST,1,2,0,0), R(ADD,0,0,1,0), /* wraps to 1 */
        R(CONST,2,42,0,0), R(CONST,3,1,0,0), R(SUB,3,3,3,0),
        R(BRANCH,0,3,1,2),
        R(BLOCK,0,1,0,0), R(RETURN,0,0,0,0), /* unreachable: must still compile */
        R(BLOCK,0,2,0,0), R(ADD,2,2,0,0), R(RETURN,0,2,0,0)
    };
    Context ctx={r,sizeof r/sizeof r[0],sizeof r/sizeof r[0],4,3};
    Record before[sizeof r/sizeof r[0]];
    memcpy(before,r,sizeof r);
    assert(optimize(&ctx,scratch,sizeof scratch-1)==-1);
    assert(!memcmp(before,r,sizeof r));
    assert(optimize(&ctx,scratch,sizeof scratch)==0);
    const Record expected[]={
        R(BLOCK,0,0,0,0), R(CONST,0,1,0,0),
        R(CONST,2,42,0,0), R(JUMP,0,2,0,0),
        R(BLOCK,0,1,0,0), R(RETURN,0,0,0,0),
        R(BLOCK,0,2,0,0), R(ADD,2,2,0,0), R(RETURN,0,2,0,0)
    };
    assert(ctx.count==sizeof expected/sizeof expected[0]);
    assert(!memcmp(expected,r,sizeof expected));
    assert(optimize(&ctx,scratch,sizeof scratch)==0); /* idempotent */
    assert(ctx.count==sizeof expected/sizeof expected[0]);
    assert(!memcmp(expected,r,sizeof expected));

    unsigned char code[4096],fix[384],select_scratch[8];
    uint64_t labels[3];
    Emitter e={code,sizeof code,0,labels,3,0,fix,16,0};
    assert(compile_cfg(&ctx,&e,select_scratch,sizeof select_scratch)==0);
    assert(e.len>0);
    assert(argc==2);
    FILE *f=fopen(argv[1],"wb");
    assert(f && fwrite(code,1,e.len,f)==e.len && fclose(f)==0);

    Record bad[]={R(BLOCK,0,0,0,0),R(CONST,0,7,0,0),R(99,0,0,0,0),R(RETURN,0,0,0,0)};
    Record saved[4];
    Context invalid={bad,4,4,1,1};
    const uint32_t rejected[]={0,99}; /* unknown */
    for (unsigned i=0;i<sizeof rejected/sizeof rejected[0];i++) {
        bad[2].op=rejected[i];
        memcpy(saved,bad,sizeof bad);
        assert(optimize(&invalid,scratch,sizeof scratch)==-1);
        assert(invalid.count==4 && !memcmp(saved,bad,sizeof bad));
    }
    puts("PASS: IR constant propagation, wraparound, branch simplification, DCE, conservative CFG, idempotence and malformed input");
    return 0;
}
