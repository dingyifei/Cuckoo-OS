/* The word of the retired wear-chip check, which glasses with TMG27 up to 1.0.7.22.1 send in their status: what the phone
 * reads from it (ios-addon/wear_word.c) and what the wire takes (ios-addon/diagnostics.c). Later firmware sends no word
 * (native_status_test.c). Host only. */
#include "wear_word.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

#define CAPS_WITH_CHECK (TD_CAPS_SENT|TD_CAP_WEAR_PROBE)
static TDSample sample(TDWearWord word){
 TDSample s;memset(&s,0,sizeof s);s.build=TD_BUILD_TMG6;s.kind=TD_STATUS;s.session=7;s.sequence=1;s.caps=CAPS_WITH_CHECK;s.detent=TK_DETENT_DEFAULT;
 s.extension_valid=TD_EXT_WEAR;s.wear=word;return s;
}
static TDSample roundtrip(TDWearWord word){
 TDSample s=sample(word),d;uint8_t wire[TD_WIRE_BYTES];assert(td_encode(&s,wire,sizeof wire));
 uint32_t at108=wire[108]|wire[109]<<8|wire[110]<<16|(uint32_t)wire[111]<<24;assert(at108==word.word&&wire[251]==word.status);
 assert(td_decode(wire,sizeof wire,&d)&&d.wear.word==word.word&&d.wear.status==word.status&&!d.values[TD_RESERVED]&&!(d.valid>>TD_RESERVED));
 return d;
}
static enum TDWearVerdict verdict(uint32_t word,uint32_t status,enum TDWearReason *r){TDSample d=roundtrip((TDWearWord){word,(uint8_t)status});return td_wear_verdict(&d,r);}
static bool encodes(TDSample s){uint8_t wire[TD_WIRE_BYTES];return td_encode(&s,wire,sizeof wire);}
static void reseal(uint8_t *wire){uint32_t c=td_crc(wire,252);for(unsigned i=0;i<4;i++)wire[252+i]=(uint8_t)(c>>(8*i));}

int main(void){
 enum TDWearReason r;const uint32_t whole=TW_S_AFTER|TW_S_CONTROLS|TW_S_BUSES;
 /* 1. The verdicts. An SX9210-like chip: WhoAmI 0x20, revision 0x22, the first of two hits, on port 1 at 0x2c. */
 const uint32_t hit=2u|1u<<5|4u<<7|TW_W_WHO_OK|TW_W_REV_OK|0x20u<<16|0x22u<<24;
 assert(TW_W_HITS(hit)==2&&TW_W_PORT(hit)==1&&TW_W_ADDR(hit)==0x2c&&TW_W_WHO(hit)==0x20&&TW_W_REV(hit)==0x22);
 assert(verdict(0,whole,&r)==TD_WEAR_NONE&&r==TD_WR_NONE);
 assert(verdict(0,whole&~TW_S_AFTER,&r)==TD_WEAR_NONE&&r==TD_WR_NONE);                     /* whether the bus recovered is no verdict */
 assert(verdict(hit,whole,&r)==TD_WEAR_FOUND&&r==TD_WR_NONE);
 assert(verdict(0,TW_S_AW|TW_S_LIGHT|TW_S_BUSES,&r)==TD_WEAR_NOT_COUNTED&&r==TD_WR_CONTROLS);
 assert(verdict(0,0,&r)==TD_WEAR_NOT_COUNTED&&r==TD_WR_CONTROLS);
 assert(verdict(0,whole&~(TW_S_BUS0<<2),&r)==TD_WEAR_NOT_COUNTED&&r==TD_WR_BUS);
 assert(verdict(hit,whole&~(TW_S_BUS0<<2),&r)==TD_WEAR_FOUND);                             /* a chip on an opened port still counts */
 assert(verdict(0,whole|TW_S_TIME,&r)==TD_WEAR_NOT_COUNTED&&r==TD_WR_TIME);
 assert(verdict(hit,whole|TW_S_TIME,&r)==TD_WEAR_FOUND);                                   /* found before the time ran out */
 /* 2. What the codec refuses. */
 TDSample s=sample((TDWearWord){hit,(uint8_t)whole}),b;assert(encodes(s));
 b=s;b.caps&=~TD_CAP_WEAR_PROBE;assert(!encodes(b));                                       /* the word needs bit 21 */
 b=s;b.kind=TD_SAMPLE;assert(!encodes(b));                                                 /* only in a status reply */
 b=s;b.extension_valid=0;assert(!encodes(b));b.wear=(TDWearWord){0,0};assert(encodes(b));  /* no word: both places zero */
 b=s;b.wear.word|=1u<<12;assert(!encodes(b));                                              /* reserved bits */
 b=s;b.wear.word=(b.wear.word&~31u)|25u;assert(!encodes(b));                               /* more hits than slots */
 b=s;b.wear.status&=(uint8_t)~(TW_S_BUS0<<1);assert(!encodes(b));                          /* a hit on a port not opened */
 b=s;b.wear.status=TW_S_AFTER|TW_S_AW|TW_S_BUSES;assert(!encodes(b));                      /* AFTER without every control */
 b=s;b.wear.status=(uint8_t)(TW_S_CONTROLS|TW_S_BUS0<<2);b.wear.word=0;assert(!encodes(b)); /* a control answered with neither port 0 nor 1 open */
 b=s;b.wear.word&=~TW_W_WHO_OK;assert(!encodes(b));                                        /* a byte without its bit */
 b=s;b.wear.word&=~(TW_W_WHO_OK|TW_W_REV_OK|0xffff0000u);assert(!encodes(b));              /* a hit with no read acknowledged */
 b=s;b.wear.word=1u<<5;assert(!encodes(b));                                                /* no hit: the whole word zero */
 b=s;b.extension_valid|=64u;assert(!encodes(b));                                           /* the next extension bit stays unknown */
 b=s;b.values[TD_RESERVED]=1;assert(!encodes(b));                                          /* the reserved metric stays zero */
 b=s;b.caps=TD_BITS_KNOWN|1u<<25;assert(!encodes(b));                                    /* the first bit past the list stays unknown */
 assert(TD_BITS_KNOWN+1u==1u<<25);                                                         /* bits 0..24 are taken, the retired 21 among them */
 /* 3. A status without the word. */
 uint8_t wire[TD_WIRE_BYTES];TDSample d;
 b=s;b.extension_valid=0;b.wear=(TDWearWord){0,0};assert(td_encode(&b,wire,sizeof wire));wire[251]=TW_S_BUS0;reseal(wire);assert(!td_decode(wire,sizeof wire,&d));   /* byte 251 without the word */
 assert(td_encode(&b,wire,sizeof wire));wire[108]=1;reseal(wire);assert(!td_decode(wire,sizeof wire,&d));                                                             /* bytes 108..111 without the word */
 assert(td_encode(&b,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d)&&td_wear_verdict(&d,&r)==TD_WEAR_NOT_REPORTED&&r==TD_WR_PENDING);   /* bit 21, no word yet */
 const uint32_t none[]={TD_CAPS_SENT,TD_CAPS_TMG24|TD_CAP_FLASH_DUMP|TD_CAP_BACKUP_STATUS};   /* later firmware, and TMG26 */
 for(unsigned i=0;i<2;i++){b.caps=none[i];assert(td_encode(&b,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d)&&td_wear_verdict(&d,&r)==TD_WEAR_NOT_REPORTED&&r==TD_WR_OLD_GLASSES);}
 puts("wear word PASS: every verdict and reason, the wire's refusals, and no word from firmware without the check");
 return 0;
}
