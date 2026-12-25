#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
typedef struct { uint32_t op,dst; uint64_t a,b,c; } Record;
typedef struct { Record *buf; uint64_t cap,count,regs,blocks; } IR;
typedef struct { uint32_t *buf; uint64_t cap,len; int64_t *labels; uint64_t lcap,lcount; void *fix; uint64_t fcap,fcount; } Emitter;
extern int compile_cfg(IR *, Emitter *, uint8_t *, uint64_t);
int main(int argc,char **argv) {
 if(argc!=3) return 1;
 uint64_t n=strtoull(argv[1],NULL,10);
 Record r[]={{1,0,0,0,0},{2,0,n,0,0},{2,1,1,0,0},{2,2,0,0,0},{6,0,0,1,2},{1,0,1,0,0},{3,2,2,0,0},{4,0,0,1,0},{6,0,0,1,2},{1,0,2,0,0},{7,0,2,0,0}};
 uint32_t code[256]; uint8_t scratch[6]; int64_t labels[3]; uint64_t fix[48];
 IR ir={r,11,11,3,3}; Emitter e={code,sizeof code,0,labels,3,0,fix,16,0};
 if(compile_cfg(&ir,&e,scratch,sizeof scratch)) return 2;
 FILE *f=fopen(argv[2],"wb"); if(!f) return 3;
 size_t written=fwrite(code,1,e.len,f); int err=fclose(f);
 return written!=e.len || err;
}
