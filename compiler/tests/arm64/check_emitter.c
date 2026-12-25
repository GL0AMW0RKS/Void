#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
struct fix { uint64_t offset, label; uint32_t kind, opcode; };
struct ctx { uint32_t *buf; uint64_t cap,len; uint64_t *labels, lcap,lcount; struct fix *fix; uint64_t fcap,fcount; };
extern int emit_word(struct ctx*,uint32_t);
extern int emit_rrr(struct ctx*,unsigned,unsigned,unsigned,unsigned);
extern int emit_imm64(struct ctx*,unsigned,uint64_t);
extern int64_t new_label(struct ctx*);
extern int bind_label(struct ctx*,uint64_t);
extern int emit_branch(struct ctx*,uint64_t,unsigned,unsigned);
extern int resolve_branches(struct ctx*);
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x); return 1; } } while(0)
int main(void) {
 uint32_t buf[64]={0}; uint64_t labels[4]; struct fix fixes[8];
 struct ctx c={buf,sizeof buf,0,labels,4,0,fixes,8,0};
 CHECK(new_label(&c)==0); CHECK(new_label(&c)==1);
 CHECK(bind_label(&c,0)==0); CHECK(bind_label(&c,0)==-1);
 CHECK(emit_branch(&c,1,0,0)==0);
 CHECK(emit_rrr(&c,2,3,4,0x8b000000)==0); CHECK(buf[1]==0x8b040062);
 CHECK(emit_rrr(&c,32,0,0,0x8b000000)==-1);
 CHECK(emit_imm64(&c,7,UINT64_C(0x123456789abcdef0))==0);
 CHECK(buf[2]==0xd29bde07); CHECK(buf[3]==0xf2b35787); CHECK(buf[4]==0xf2cacf07); CHECK(buf[5]==0xf2e24687);
 CHECK(emit_branch(&c,0,2,1)==0);
 CHECK(resolve_branches(&c)==-1); CHECK(buf[0]==0x14000000); CHECK(buf[6]==0x54000001);
 CHECK(bind_label(&c,1)==0); CHECK(emit_word(&c,0xd65f03c0)==0);
 CHECK(resolve_branches(&c)==0); CHECK(buf[0]==0x14000007); CHECK(buf[6]==0x54ffff41);
 CHECK(resolve_branches(&c)==0);
 c.cap=c.len; CHECK(emit_word(&c,0)==-1); CHECK(emit_imm64(&c,0,0)==-1);
 CHECK(emit_branch(&c,0,1,0)==-1); CHECK(c.fcount==2);
 puts("PASS: dynamic emission, forward/backward branches, atomic failure and capacity checks");
 return 0;
}
