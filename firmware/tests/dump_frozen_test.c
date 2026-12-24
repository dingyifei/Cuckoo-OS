/* The flash copy and the installer check go on working between any phone build and any firmware only while the records, the
 * region table and the range rule stay exactly as they were in C42 + TMG28. This test makes them all, as they were before the
 * screenshot's operation 6, and compares one MD5 per part with the one the codec of that release gave. The screenshot's own
 * records are left out: operation 6, and an END of region 99 with one of the results 19 to 21, which that codec refused.
 * A new operation or result must leave the four sums alone. Never write a new sum here to make a change pass.
 * `dump_frozen_test print` shows the sums of the codec it was built with. */
#include "dump_codec.h"
#include "dump_md5.h"
#include <stdio.h>
#include <string.h>
static TDDHash Sum;static unsigned Bad;
static void u8(unsigned v){uint8_t b=(uint8_t)v;tdd_md5_add(&Sum,&b,1);}
static void u32(uint32_t v){for(unsigned i=0;i<4;i++)u8(v>>(8*i));}
static void part(const char *name,const char *want,int print){
 uint8_t o[16];char t[33];tdd_md5_end(&Sum,o);for(unsigned i=0;i<16;i++)snprintf(t+2*i,3,"%02x",o[i]);
 if(print)printf("%s %s\n",name,t);else if(strcmp(t,want)){fprintf(stderr,"FAIL dump-frozen: the %s are not those of C42 + TMG28 (%s, not %s)\n",name,t,want);Bad++;}
 tdd_md5_start(&Sum);
}
static uint32_t crc(const uint8_t *p,size_t n){uint32_t c=~0u;for(size_t i=0;i<n;i++){c^=p[i];for(unsigned b=0;b<8;b++)c=(c>>1)^(0xedb88320u&(0u-(c&1)));}return ~c;}
static void seal(uint8_t *raw){uint32_t c=crc(raw,28);for(unsigned i=0;i<4;i++)raw[28+i]=(uint8_t)(c>>(8*i));}
int main(int argc,char **argv){
 const int print=argc>1&&!strcmp(argv[1],"print");uint8_t raw[32],wire[74],back[32];tdd_md5_start(&Sum);
 /* The table as the REGION answers carry it, and the numbers both sides use. */
 u32(TDD_REGIONS);u32(TDD_SEGMENT_MAX);u32(TDD_CHUNK_MAX);u32(TDD_INVENTORY_MAX);u32(TDD_NAND_BYTES);u32(TDD_NOR_BYTES);u32(TDD_F_CONFIRM);
 for(unsigned i=0;i<TDD_REGIONS;i++){const TDDRegion *r=&tdd_regions[i];u32(r->bytes);u32(r->align);u32(r->first);u8(r->kind);u8(r->flags);}
 part("region table","1a158c68a507a5c22daef50b09826e3d",print);
 static const uint32_t word[]={0,1,512,2048,0x1ff800,0x200000,0x200800,0x7fffffff,0xffffffff};enum {W=sizeof word/sizeof *word};
 for(unsigned r=0;r<=12;r++)for(unsigned o=0;o<W;o++)for(unsigned n=0;n<W;n++)for(unsigned f=0;f<4;f++)u8(tdd_range(r,word[o],word[n],f));
 part("range answers","3bbb6c51703779e09fae95db9e14bf2d",print);
 /* Every command byte by byte: what is encoded, what is taken, and what comes out of it. */
 static const uint8_t region[]={0,1,7,9,10,98,99,255};
 for(unsigned op=0;op<256;op++)for(unsigned g=0;g<sizeof region;g++)for(unsigned m=0;m<256;m++){
  if(op==6)continue;
  TDDCommand q={.op=(uint8_t)op,.region=region[g],.flags=(uint8_t)((m&3)==3?128:m&3),.session=m&4?0x81020304u:0,.sequence=m&8?0xa1b2c3d4u:0,.offset=m&16?0x180000u:0,.length=m&32?0x200u:0},c;
  memset(&c,0,sizeof c);tdq_encode(raw,&q);if(m&64)raw[24+(m&3)]=1;if(m&128)raw[4]=2;seal(raw);tdd_md5_add(&Sum,raw,32);
  bool ok=tdq_decode(raw,32,&c);u8(ok);if(ok){u32(c.session);u32(c.sequence);u32(c.offset);u32(c.length);u8(c.op);u8(c.region);u8(c.flags);}
 }
 part("commands","2ad847adc3463117cf06df17cb2eaa61",print);
 for(unsigned op=0;op<256;op=op<8||op==255?op+1:255)for(unsigned result=0;result<256;result++)for(unsigned g=0;g<sizeof region;g++)for(unsigned m=0;m<64;m++){
  if(op==6||(op==5&&region[g]==99&&result>=19&&result<=21))continue;
  TDDReply r={.op=(uint8_t)op,.result=(uint8_t)result,.region=region[g],.session=m&1?0x81020304u:0,.sequence=m&2?0xa1b2c3d4u:0,.a=m&4?0x180000u:0,.b=m&8?0x200u:0,.c=m&16?3u:0},v;
  memset(&v,0,sizeof v);tdr_encode(raw,&r);if(m&32)raw[4]=2;seal(raw);tdd_md5_add(&Sum,raw,32);
  bool ok=tdr_decode(raw,32,&v);u8(ok);if(ok){u32(v.session);u32(v.sequence);u32(v.a);u32(v.b);u32(v.c);u8(v.result);u8(v.op);u8(v.region);}
  if(!(m&31)||m==31)for(unsigned way=0;way<2;way++){u32((uint32_t)tdd_carrier(wire,raw,way));tdd_md5_add(&Sum,wire,74);u8(tdd_uncarrier(wire,74,back,way));u8(tdd_uncarrier(wire,74,back,!way));}
 }
 part("replies","a1628366513f977e46ed1836cee76d7c",print);
 if(!Bad&&!print)puts("dump-frozen: PASS (region table, range answers, commands and replies as in C42 + TMG28)");
 return Bad!=0;
}
