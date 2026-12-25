#include <stdint.h>
#include <assert.h>
#include <stdio.h>
typedef struct {uint32_t op,dst; uint64_t a,b,c;} Record;
typedef struct {Record *buf; uint64_t cap,count,regs,blocks;} IR;
extern int64_t ir_reg(IR*),ir_block(IR*),ir_append(IR*,const Record*);
typedef struct {uint32_t *buf; uint64_t cap,len,rest[6];} Emitter;
extern int emit_mem(Emitter*,unsigned,unsigned,uint64_t,unsigned);
extern int emit_addsub(Emitter*,unsigned,unsigned,unsigned,unsigned);
int main(void){
 Record buf[6]={0}; IR ir={buf,6,0,0,0};
 assert(ir_reg(&ir)==0 && ir_reg(&ir)==1 && ir_block(&ir)==0);
 Record r={1,0,0,0,0}; assert(ir_append(&ir,&r)==0);
 r=(Record){2,0,42,0,0}; assert(ir_append(&ir,&r)==0);
 r=(Record){3,1,0,2,0}; assert(ir_append(&ir,&r)==-1 && ir.count==2);
 r.b=0; assert(ir_append(&ir,&r)==0);
 r=(Record){5,0,1,0,0}; assert(ir_append(&ir,&r)==-1);
 r=(Record){7,0,1,0,0}; assert(ir_append(&ir,&r)==0);
 assert(buf[1].a==42 && buf[2].dst==1);
 ir.cap=ir.count; assert(ir_append(&ir,&r)==-1);
 uint32_t words[4]={0}; Emitter e={words,sizeof words,0,{0}};
 assert(emit_addsub(&e,2,3,4095,0x91000000)==0);
 assert(words[0]==0x913ffc62);
 assert(emit_mem(&e,0,1,8,0xf9400000)==0 && words[1]==0xf9400420);
 assert(emit_mem(&e,0,1,7,0xf9400000)==-1 && e.len==8);
 assert(emit_addsub(&e,2,3,4096,0x91000000)==-1 && e.len==8);
 assert(emit_mem(&e,0,1,32768,0xf9400000)==-1 && e.len==8);
 puts("PASS: IR record builder and dynamic operands");
}
