/* Host test for the battery readout codec and service (src/battery-v1/battery_codec.c, battery_service.c): round trips,
 * CRC and field checks of both records, the carrier, the register table against the read-only allow-list, and the
 * service's gate, paging and failed-read rules. Pure code: linked with no stock symbol. */
#include "battery-v1/battery_service.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

/* Every register the readout may read (MAX17335 datasheet numbers). Typed here, not
 * taken from the table, so a table edit has to change this list too. Never 0x60 (the command register) and nothing
 * that the readout does not need. */
static const uint16_t ALLOWED[]={0x06,0x1a,0x1c,0x1b,0x05,0x10,0x23,0x17,0x35,0x07,0x11,0x20,0x14,0xbe,0x08,0x09,0x0a,
 0x1a4,0x1a5,0x1a8,0x1a9,0x1ab,0x1ac,0x1ad,0x1af,0x1b3,0x1c7,0x1d7,
 /* TMG19 pages 4 and 5: charge control and protection state */
 0x00,0x0b,0x28,0x2a,0x61,0xa3,0xaf,0xd9,0xf1,0xfb,0xdb,0x1d,0x1cc,0x1e4,0x1b5,0x1c1,0xab,
 /* TMG20 page 6: the charge steps' configuration and nRSense */
 0x1c2,0x1c4,0x1c5,0x1ce,0x1cd,0x1cf,0x1cb,0x19c};
static bool allowed(uint16_t r){for(unsigned i=0;i<sizeof ALLOWED/sizeof *ALLOWED;i++)if(ALLOWED[i]==r)return true;return false;}

/* A scripted chip: register r of chip c reads as (c<<12)^r^0x5a5a, except the failing ones. */
typedef struct {int calls;uint16_t seen[64];unsigned chips[64];uint16_t fail_reg;unsigned fail_chip;bool fail_all;} Chip;
static int chip_read(void *ctx,unsigned chip,uint16_t reg,uint16_t *out){
 Chip *c=ctx;assert(c->calls<64);c->seen[c->calls]=reg;c->chips[c->calls++]=chip;
 if(c->fail_all||(c->fail_reg&&reg==c->fail_reg&&chip==c->fail_chip)){*out=0xdead;return -5;}   // writes junk: must not reach the reply
 *out=(uint16_t)((chip<<12)^reg^0x5a5a);return 0;
}
static void crc_fix(uint8_t *raw){uint32_t c=tba_crc(raw,28);for(unsigned i=0;i<4;i++)raw[28+i]=(uint8_t)(c>>(8*i));}

int main(void){
 /* CRC-32 (reflected, 0xedb88320): the standard check value. */
 assert(tba_crc((const uint8_t *)"123456789",9)==0xcbf43926u);
 /* The register table: 53 registers, each allowed exactly once, never 0x60, empty slots only at the end of page 3. */
 unsigned n=0;
 for(unsigned p=0;p<TBA_PAGES;p++)for(unsigned i=0;i<TBA_WORDS;i++){
  uint16_t r=tba_regs[p][i];if(r==TBA_NONE){assert(p==3&&i>=5);continue;}
  assert(r!=0x60&&r<=0x1ff&&allowed(r));n++;
  for(unsigned q=0;q<TBA_PAGES;q++)for(unsigned j=0;j<TBA_WORDS;j++)if(q!=p||j!=i)assert(tba_regs[q][j]!=r);
 }
 assert(n==sizeof ALLOWED/sizeof *ALLOWED&&n==53&&TBA_PAGES==7);
 assert(tba_slots(0)==0xff&&tba_slots(1)==0xff&&tba_slots(2)==0xff&&tba_slots(3)==0x1f&&tba_slots(4)==0xff&&tba_slots(5)==0xff&&tba_slots(6)==0xff&&tba_slots(7)==0);

 /* Command round trip and rejections. */
 uint8_t raw[32],wire[74],back[32];
 TBQCommand q={.request=0x12345678,.op=TBQ_OP_READ_PAGE,.chip=1,.page=3},d;
 tbq_encode(raw,&q);assert(!memcmp(raw,"TBQ1",4)&&raw[4]==1&&raw[5]==1&&raw[6]==1&&raw[7]==3);
 assert(tbq_decode(raw,32,&d)&&d.request==q.request&&d.chip==1&&d.page==3&&d.op==1);
 assert(!tbq_decode(raw,31,&d)&&!tbq_decode(NULL,32,&d));
 {uint8_t b[32];memcpy(b,raw,32);b[0]='X';crc_fix(b);assert(!tbq_decode(b,32,&d));}   // magic
 {uint8_t b[32];memcpy(b,raw,32);b[4]=2;crc_fix(b);assert(!tbq_decode(b,32,&d));}     // version
 {uint8_t b[32];memcpy(b,raw,32);b[5]=2;crc_fix(b);assert(!tbq_decode(b,32,&d));}     // op
 {uint8_t b[32];memcpy(b,raw,32);b[6]=2;crc_fix(b);assert(!tbq_decode(b,32,&d));}     // chip
 {uint8_t b[32];memcpy(b,raw,32);b[7]=6;crc_fix(b);assert(tbq_decode(b,32,&d)&&d.page==6);b[7]=7;crc_fix(b);assert(!tbq_decode(b,32,&d));}   // page 6 (TMG20) yes, 7 no
 {uint8_t b[32];memcpy(b,raw,32);b[12]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));}    // periods on a page request
 {uint8_t b[32];memcpy(b,raw,32);b[8]=b[9]=0;crc_fix(b);assert(!tbq_decode(b,32,&d));}   // request low 16 bits zero
 {uint8_t b[32];memcpy(b,raw,32);b[20]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));}    // reserved byte
 for(unsigned i=14;i<28;i++){uint8_t b[32];memcpy(b,raw,32);b[i]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));}   // every reserved byte, the last one too
 {uint8_t b[32];memcpy(b,raw,32);b[28]^=1;assert(!tbq_decode(b,32,&d));}              // CRC
 /* Carrier: the business-15 frame of the lock family, its own tags, each direction only. */
 assert(tba_carrier(wire,raw,false)==74&&!memcmp(wire+6,"TBQ:",4));
 assert(tba_uncarrier(wire,74,back,false)&&!memcmp(back,raw,32));
 assert(!tba_uncarrier(wire,74,back,true)&&!tba_uncarrier(wire,73,back,false));
 {uint8_t w[74];memcpy(w,wire,74);w[10]='G';assert(!tba_uncarrier(w,74,back,false));}
 for(unsigned i=10;i<74;i++){uint8_t w[74];memcpy(w,wire,74);w[i]='G';assert(!tba_uncarrier(w,74,back,false));}   // each digit, the low one of a byte too
 {uint8_t w[74];memcpy(w,wire,74);memcpy(w+6,"TLK:",4);assert(!tba_uncarrier(w,74,back,false));}

 /* Reply round trip and rejections. */
 TBAReply r={.request=0x5678,.result=TBA_R_OK,.chip=1,.page=3,.valid=0x0b,.words={0x1111,0x2222,0,0x4444}},e;
 tba_encode(raw,&r);assert(tba_decode(raw,32,&e)&&!memcmp(&e,&r,sizeof r));
 tba_carrier(wire,raw,true);assert(!memcmp(wire+6,"TBA:",4)&&tba_uncarrier(wire,74,back,true)&&!memcmp(back,raw,32));
 {TBAReply x=r;x.valid=0x2b;x.words[5]=1;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));}   // valid bit on an empty slot
 {TBAReply x=r;x.words[2]=7;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));}               // unread word not 0
 {TBAReply x=r;x.result=TBA_R_BLOCKED;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));}     // refused with values
 {TBAReply x={.request=1,.result=TBA_R_BLOCKED,.chip=0,.page=0};tba_encode(raw,&x);assert(tba_decode(raw,32,&e)&&e.result==TBA_R_BLOCKED&&!e.valid);}
 {TBAReply x=r;x.result=TBA_R_LAST+1;x.valid=0;memset(x.words,0,sizeof x.words);tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));}
 {TBAReply x=r;x.request=0;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));}
 {tba_encode(raw,&r);raw[11]=1;crc_fix(raw);assert(!tba_decode(raw,32,&e));}
 {tba_encode(raw,&r);raw[30]^=0x80;assert(!tba_decode(raw,32,&e));}

 /* Service: every page of both chips reads exactly its table slots, in order, from the asked chip. */
 for(unsigned c=0;c<TBA_CHIPS;c++)for(unsigned p=0;p<TBA_PAGES;p++){
  Chip chip={0};TBQCommand k={.request=0x10000u+p+1,.op=TBQ_OP_READ_PAGE,.chip=(uint8_t)c,.page=(uint8_t)p};TBAReply out;
  tba_service(&k,true,chip_read,&chip,&out);
  assert(out.result==TBA_R_OK&&out.chip==c&&out.page==p&&out.request==(uint16_t)k.request&&out.valid==tba_slots(p));
  unsigned j=0;for(unsigned i=0;i<TBA_WORDS;i++){
   if(tba_regs[p][i]==TBA_NONE){assert(!out.words[i]);continue;}
   assert(chip.seen[j]==tba_regs[p][i]&&chip.chips[j]==c);j++;
   assert(out.words[i]==(uint16_t)((c<<12)^tba_regs[p][i]^0x5a5a));
  }
  assert(chip.calls==(int)j);
  tba_encode(raw,&out);assert(tba_decode(raw,32,&e)&&!memcmp(&e,&out,sizeof out));
 }
 /* Refused (OTA, not bonded, not connected): no read at all, no value. */
 {Chip chip={0};TBQCommand k={.request=9,.op=1,.chip=0,.page=0};TBAReply out;tba_service(&k,false,chip_read,&chip,&out);
  assert(out.result==TBA_R_BLOCKED&&!out.valid&&chip.calls==0);for(unsigned i=0;i<TBA_WORDS;i++)assert(!out.words[i]);}
 /* A failed read ends the page: the words before it are valid, it and the later ones are invalid and 0 (never the junk
    the reader left) and are not attempted. */
 {Chip chip={.fail_reg=0x1a,.fail_chip=1};TBQCommand k={.request=9,.op=1,.chip=1,.page=0};TBAReply out;tba_service(&k,true,chip_read,&chip,&out);
  assert(out.result==TBA_R_OK&&out.valid==1&&out.words[0]==(uint16_t)((1<<12)^0x06^0x5a5a)&&chip.calls==2);
  for(unsigned i=1;i<TBA_WORDS;i++)assert(!out.words[i]);
  tba_encode(raw,&out);assert(tba_decode(raw,32,&e));}
 /* Every read fails (chip absent): OK with no valid bit, all words 0, one read attempted. A second request after a good
    one keeps nothing. */
 {Chip good={0};TBQCommand k={.request=9,.op=1,.chip=0,.page=1};TBAReply out;tba_service(&k,true,chip_read,&good,&out);assert(out.valid==0xff);
  Chip bad={.fail_all=true};tba_service(&k,true,chip_read,&bad,&out);
  assert(out.result==TBA_R_OK&&!out.valid&&bad.calls==1);for(unsigned i=0;i<TBA_WORDS;i++)assert(!out.words[i]);}
 /* Out-of-range commands built by hand (the decoder refuses them; the service does too) and a missing reader. */
 {Chip chip={0};TBAReply out;TBQCommand k={.request=9,.op=1,.chip=2,.page=0};tba_service(&k,true,chip_read,&chip,&out);assert(out.result==TBA_R_INVALID&&!chip.calls);
  k.chip=0;k.page=7;tba_service(&k,true,chip_read,&chip,&out);assert(out.result==TBA_R_INVALID&&!chip.calls);
  k.page=0;k.op=2;tba_service(&k,true,chip_read,&chip,&out);assert(out.result==TBA_R_INVALID&&!chip.calls);
  k.op=1;tba_service(&k,true,NULL,&chip,&out);assert(out.result==TBA_R_INVALID);}
 puts("battery codec PASS: CRC, both records and the carrier, 53 allowed registers once each, paging, gate, failed reads");
 return 0;
}
