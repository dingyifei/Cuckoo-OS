/* The caps rule for the backup status word (caps bit 17). Built twice by test.py:
 *   EXPECT_BACKUP=1 against this tree's ios-addon/diagnostics.c: a TMG6 status with TD_CAPS_SENT decodes, with or without
 *                   the word (bytes 232..250), and so does a TMG24 status (glasses that do not have the word yet).
 *   EXPECT_BACKUP=0 against the newest phone release before C39 (git show app/cN, N < 39): both bit-17 statuses are refused.
 *                   A phone without this decoder drops every status from glasses that send bit 17, so the phone goes first.
 *   The word also goes out with a refresh state (flag bits 10 to 12, "running"): taken here, refused there.
 * The bytes are made here by hand from a TMG24 status, so the same bytes are fed to both decoders. */
#include "diagnostics.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef EXPECT_BACKUP
#error "build with -DEXPECT_BACKUP=0 or 1"
#endif
#define BIT17 (1u<<17)
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);exit(1);}}while(0)
static void put(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static void crc(uint8_t *p){put(p+252,td_crc(p,252));}
int main(void){
 TDSample s,got;memset(&s,0,sizeof s);s.session=7;s.sequence=1;s.kind=TD_STATUS;s.build=TD_BUILD_TMG6;s.caps=TD_CAPS_TMG24;s.detent=TK_DETENT_DEFAULT;
 uint8_t tmg24[TD_WIRE_BYTES],caps_only[TD_WIRE_BYTES],word[TD_WIRE_BYTES],running[TD_WIRE_BYTES];
 CHECK(td_encode(&s,tmg24,sizeof tmg24)&&td_decode(tmg24,sizeof tmg24,&got));            /* every phone takes TMG24 glasses */
 memcpy(caps_only,tmg24,sizeof caps_only);put(caps_only+160,TD_CAPS_TMG24|BIT17);crc(caps_only);
 /* The word of a complete stock-shaped backup: flags MANIFEST|READ|ARRAY|OTA_LISTED|VOLUME, 16 items, 7 members, all present. */
 memcpy(word,caps_only,sizeof word);put(word+164,16);put(word+232,0x4f);word[236]=16;word[237]=7;word[238]=7;put(word+240,13115972u);
 word[244]=0x00;word[245]=0x16;word[246]=0x00;word[247]=0x48;word[248]=42;crc(word);
 memcpy(running,word,sizeof running);put(running+232,0x4f|1u<<10);crc(running);          /* the same word, state 1 */
#if EXPECT_BACKUP
 const uint32_t old=TD_CAPS_TMG24|TD_CAP_FLASH_DUMP|BIT17;CHECK(TD_CAP_BACKUP_STATUS==BIT17&&(TD_CAPS_SENT&old)==old&&TD_EXT_BACKUP==16);   /* later bits may join them */
 CHECK(td_decode(caps_only,sizeof caps_only,&got)&&got.caps==(TD_CAPS_TMG24|BIT17)&&!got.extension_valid);
 CHECK(td_decode(word,sizeof word,&got)&&(got.extension_valid&TD_EXT_BACKUP)&&got.backup.items==16&&got.backup.members==7&&got.backup.present==7&&got.backup.bytes==13115972u&&got.backup.free_kib==0x1600&&got.backup.total_kib==0x4800&&got.backup.ms==42);
 TDSample mine;memset(&mine,0,sizeof mine);mine=got;uint8_t again[TD_WIRE_BYTES];CHECK(td_encode(&mine,again,sizeof again)&&!memcmp(again,word,sizeof word));
 CHECK(td_decode(running,sizeof running,&got)&&got.caps==(TD_CAPS_TMG24|BIT17)&&td_backup_refresh(&got.backup)==TD_RF_RUNNING);
 puts("backup-caps this tree: PASS (bit-17 statuses accepted, with and without the word; TMG24 status accepted)");
#else
 CHECK(!td_decode(caps_only,sizeof caps_only,&got));CHECK(!td_decode(word,sizeof word,&got));CHECK(!td_decode(running,sizeof running,&got));
 puts("backup-caps released phone: PASS (bit-17 statuses refused, TMG24 status accepted)");
#endif
 return 0;
}
