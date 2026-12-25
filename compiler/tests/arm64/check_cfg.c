#include <stdint.h>
#include <stdio.h>
#include <string.h>
typedef struct { uint32_t op,dst; uint64_t a,b,c; } Record;
typedef struct { Record *buf; uint64_t cap,count,regs,blocks; } IR;
typedef struct { uint32_t *buf; uint64_t cap,len; int64_t *labels; uint64_t lcap,lcount; void *fix; uint64_t fcap,fcount; } Emitter;
extern int compile_cfg(IR *, Emitter *, uint8_t *, uint64_t);
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL line %d\n",__LINE__); return 1; } } while(0)
int main(void) {
 Record r[]={{1,0,0,0,0},{2,0,3,0,0},{2,1,1,0,0},{5,0,1,0,0},{1,0,1,0,0},{4,0,0,1,0},{6,0,0,1,2},{1,0,2,0,0},{7,0,0,0,0}};
 uint32_t code[128]={0}; uint8_t scratch[4]; int64_t labels[3]; uint64_t fix[24];
 IR ir={r,9,9,2,3}; Emitter e={code,sizeof code,0,labels,3,0,fix,8,0};
 CHECK(compile_cfg(&ir,&e,scratch,sizeof scratch)==0);
 CHECK(e.lcount==3 && e.fcount==3 && labels[0]==4);
 uint32_t cond=code[labels[2]/4-2];
 int64_t delta=(labels[1]-(labels[2]-8))/4;
 CHECK(cond==(0x54000001u | (((uint32_t)delta & 0x7ffffu)<<5)));
 CHECK(code[labels[2]/4-1]==0x14000001u);
 CHECK(code[e.len/4-1]==0xd65f03c0u);
 e.len=e.lcount=e.fcount=0; r[6].c=0;
 CHECK(compile_cfg(&ir,&e,scratch,sizeof scratch)!=0);
 CHECK(e.len==0 && e.lcount==0 && e.fcount==0);
 r[6].c=2; r[7].a=1;
 CHECK(compile_cfg(&ir,&e,scratch,sizeof scratch)!=0 && e.len==0);
 puts("PASS: multi-block CFG emission, backward branch and rejection checks");
 return 0;
}
