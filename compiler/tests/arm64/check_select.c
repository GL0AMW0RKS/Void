#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
typedef struct { uint32_t op,dst; uint64_t a,b,c; } Record;
typedef struct { Record *buf; uint64_t cap,count,regs,blocks; } IR;
typedef struct { uint32_t *buf; uint64_t cap,len; void *labels; uint64_t lcap,lcount; void *fix; uint64_t fcap,fcount; } Emitter;
extern int compile_leaf(IR *, Emitter *, uint8_t *, uint64_t);
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL line %d\n",__LINE__); return 1; } } while(0)
int main(void) {
 Record r[]={{1,0,0,0,0},{2,0,42,0,0},{2,1,17,0,0},{3,2,0,1,0},{4,3,2,1,0},{7,0,3,0,0}};
 uint32_t code[128]={0}; uint8_t scratch[4];
 IR ir={r,6,6,4,1}; Emitter e={.buf=code,.cap=sizeof code};
 CHECK(compile_leaf(&ir,&e,scratch,sizeof scratch)==0);
 CHECK(code[0]==0xd10083ff && code[e.len/4-1]==0xd65f03c0);
 CHECK(code[1]==0xd280054b);
 CHECK(code[5]==0xf90003eb);
 CHECK(code[13]==0x8b0a012b);
 CHECK(code[17]==0xcb0a012b);
 CHECK(code[e.len/4-3]==0xf9400fe0);
 e.len=0; r[1].a=99;
 CHECK(compile_leaf(&ir,&e,scratch,sizeof scratch)==0);
 CHECK(code[1]==0xd2800c6b);
 e.len=0; r[3].a=3;
 CHECK(compile_leaf(&ir,&e,scratch,sizeof scratch)!=0 && e.len==0);
 r[3].a=0; e.cap=4;
 CHECK(compile_leaf(&ir,&e,scratch,sizeof scratch)!=0 && e.len==0);
 puts("PASS: dynamic leaf instruction selection and stack homes");
 return 0;
}
