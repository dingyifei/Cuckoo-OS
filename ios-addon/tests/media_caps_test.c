/* The caps rule for TMG24 (DESIGN-v2.1.md §8 test 7, release order M8). Built twice by test.py:
 *   EXPECT_TMG24=1 against this tree's ios-addon/diagnostics.c (C37): a TMG6 status with caps TD_CAPS_TMG24 decodes, and so
 *                  does TD_CAPS_TMG20 (glasses still on TMG20..TMG23).
 *   EXPECT_TMG24=0 against the newest earlier phone release's diagnostics.c (git show app/cN, N < 37): the same status bytes
 *                  are refused. A phone without C37 drops every status from TMG24 glasses, so C37 goes on the phone first.
 * The TMG24 bytes are the TMG20 status with bit 15 added to the caps word (offset 160) and the CRC (offset 252) redone; with
 * EXPECT_TMG24=1 they must equal td_encode's own TMG24 status. */
#include "diagnostics.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef EXPECT_TMG24
#error "build with -DEXPECT_TMG24=0 or 1"
#endif
#define PHONE_MEDIA (1u<<15)
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);exit(1);}}while(0)
static void put(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static TDSample status(uint32_t caps){
 TDSample s;memset(&s,0,sizeof s);
 s.session=7;s.sequence=1;s.kind=TD_STATUS;s.build=TD_BUILD_TMG6;s.caps=caps;s.detent=TK_DETENT_DEFAULT;
 return s;
}
int main(void){
 uint8_t tmg20[TD_WIRE_BYTES],tmg24[TD_WIRE_BYTES];TDSample got;
 CHECK(td_encode(&(TDSample){0},tmg20,sizeof tmg20)==false);
 TDSample s=status(TD_CAPS_TMG20);CHECK(td_encode(&s,tmg20,sizeof tmg20));
 CHECK(td_decode(tmg20,sizeof tmg20,&got)&&got.caps==TD_CAPS_TMG20);          /* every phone takes TMG20..TMG23 glasses */
 memcpy(tmg24,tmg20,sizeof tmg24);put(tmg24+160,TD_CAPS_TMG20|PHONE_MEDIA);put(tmg24+252,td_crc(tmg24,252));
#if EXPECT_TMG24
 CHECK(TD_CAP_PHONE_MEDIA==PHONE_MEDIA&&TD_CAPS_TMG24==(TD_CAPS_TMG20|PHONE_MEDIA));
 uint8_t encoded[TD_WIRE_BYTES];s=status(TD_CAPS_TMG24);CHECK(td_encode(&s,encoded,sizeof encoded));CHECK(!memcmp(encoded,tmg24,sizeof tmg24));
 CHECK(td_decode(tmg24,sizeof tmg24,&got)&&got.caps==TD_CAPS_TMG24&&(got.caps&TD_CAP_PHONE_MEDIA));
 /* The first bit past the list (firmware/status-bits.json) stays refused. */
 put(tmg24+160,TD_CAPS_TMG24|(TD_BITS_KNOWN+1u));put(tmg24+252,td_crc(tmg24,252));CHECK(!td_decode(tmg24,sizeof tmg24,&got));
 /* The glasses' own sampler reports the newest caps for a TMG6 build: TMG24's, the flash copy's bit 16 and the backup word's bit 17. */
 static TDDiagnostics d;td_init(&d,TD_BUILD_TMG6);CHECK(td_start(&d,9,0,1000));TDSample live;CHECK(td_sample(&d,10,true,NULL,NULL,NULL,&live));CHECK(live.caps==TD_CAPS_SENT&&(live.caps&TD_CAPS_TMG24)==TD_CAPS_TMG24);
 puts("media-caps C37: PASS (TMG24 status accepted, TMG20 status accepted)");
#else
 CHECK(!td_decode(tmg24,sizeof tmg24,&got));
 puts("media-caps earlier phone: PASS (TMG24 status refused, TMG20 status accepted)");
#endif
 return 0;
}
