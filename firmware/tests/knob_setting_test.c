/* The fast-turn setting (common-v1/knob_fast.h) on the wire and in the menu record. Host only; no device I/O.
 *   wire     only with the peer byte TML_PEER_FAST: the high half of the u32 at 24 of a TMG2 SET, and byte 27 of the reply
 *   storage  byte 7 of the TMC2 record in the existing two-bank file, 0 = the default level
 * The form is 1 + the level, 0 = "not said". Older glasses and older phones are stood in for by what they require of those bytes. */
#include "../src/menu-grid-v2/menu_config.h"
#include "../src/common-v1/knob_fast.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
_Static_assert((int)TML_FAST_OFF==(int)TKF_OFF&&(int)TML_FAST_NORMAL==(int)TKF_NORMAL&&(int)TML_FAST_STRONG==(int)TKF_STRONG&&(int)TML_FAST_LEVELS==(int)TKF_LEVELS&&(int)TML_FAST_DEFAULT==(int)TKF_LEVEL_DEFAULT,"one set of levels");
typedef struct {uint8_t p[2][32];int n[2];unsigned writes;bool fail;} Disk;
static int read_bank(void *ctx,unsigned bank,uint8_t *p,size_t cap){Disk *d=ctx;assert(bank<2&&d->n[bank]<=(int)cap);memcpy(p,d->p[bank],(size_t)d->n[bank]);return d->n[bank];}
static bool write_bank(void *ctx,unsigned bank,const uint8_t *p,size_t n){Disk *d=ctx;assert(bank<2&&n==20);if(d->fail)return false;memcpy(d->p[bank],p,n);d->n[bank]=(int)n;d->writes++;return true;}
static uint32_t u32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static void crc(uint8_t *p,unsigned at){uint32_t c=tml_crc(p,at);for(unsigned i=0;i<4;i++)p[at+i]=(uint8_t)(c>>(8*i));}
static unsigned exchange(TMLState *s,const TMLIO *io,TMLCommand q,uint32_t now,uint32_t nonce){uint8_t raw[32];TMLCommand d;tml_encode(raw,&q);return tml_decode(raw,32,&d)?tml_accept(s,&d,now,nonce,true,io):99u;}
/* A query and a SET as the phone sends them. */
static unsigned set(TMLState *s,const TMLIO *io,unsigned rows,unsigned caps,unsigned detent,unsigned fast){
 static uint32_t now=1000,nonce=50;now+=10;nonce++;
 assert(exchange(s,io,(TMLCommand){.op=TML_QUERY,.request=1,.client=7,.caps=caps==TML_PEER_FAST?TML_PEER_FAST:0},now,nonce)==TML_OK);
 return exchange(s,io,(TMLCommand){.op=TML_SET,.request=2,.client=7,.token=nonce,.generation=s->stored.generation,.rows=(uint8_t)rows,.caps=(uint8_t)caps,.detent=detent,.fast=(uint8_t)fast},now+1,0);
}
static void wire(void){
 uint8_t raw[32];TMLCommand q;
 for(unsigned rows=0;rows<=4;rows++)for(unsigned detent=0;detent<=650;detent+=25)for(unsigned fast=0;fast<=5;fast++)for(unsigned caps=0;caps<=4;caps++){
  TMLCommand c={.op=TML_SET,.request=2,.client=7,.token=9,.rows=(uint8_t)rows,.caps=(uint8_t)caps,.detent=detent,.fast=(uint8_t)fast};
  tml_encode(raw,&c);const bool ok=tml_decode(raw,32,&q);
  if(caps<TML_PEER_FAST){if(fast)assert(!ok);continue;}                       /* the setting rides only with its own peer byte and the newer one of the text size */
  const bool good=rows>=1&&rows<=3&&fast<=TML_FAST_LEVELS&&(!detent||tml_detent_valid(detent));
  assert(ok==good);if(good)assert(q.rows==rows&&q.detent==detent&&q.fast==fast&&q.caps==caps);
  if(good)assert(raw[7]>TML_PEER_TMG9);                                          /* TMG26 and older glasses refuse every peer byte above 2 */
 }
 /* a query may carry the peer byte and nothing else */
 TMLCommand ask={.op=TML_QUERY,.request=1,.client=7,.caps=TML_PEER_FAST};tml_encode(raw,&ask);assert(tml_decode(raw,32,&q)&&q.caps==TML_PEER_FAST&&!q.fast&&!q.detent);
 ask.fast=2;tml_encode(raw,&ask);assert(!tml_decode(raw,32,&q));ask.fast=0;ask.detent=400;tml_encode(raw,&ask);assert(!tml_decode(raw,32,&q));
 for(unsigned caps=TML_PEER_TMG8;caps<=5;caps++)if(caps!=TML_PEER_FAST&&caps!=TML_PEER_TEXT){ask=(TMLCommand){.op=TML_QUERY,.request=1,.client=7,.caps=(uint8_t)caps};tml_encode(raw,&ask);assert(!tml_decode(raw,32,&q));}
 /* bits above the two halves' values are refused, not ignored */
 TMLCommand c={.op=TML_SET,.request=2,.client=7,.token=9,.rows=3,.caps=TML_PEER_FAST,.detent=400,.fast=1};tml_encode(raw,&c);raw[27]=1;crc(raw,28);assert(!tml_decode(raw,32,&q));
}
static void storage(void){
 Disk disk={0};TMLIO io={&disk,read_bank,write_bank};TMLState st={0};TMLStored boot=tml_load(&io);
 assert(tml_fast(&boot)==TML_FAST_DEFAULT&&tml_fast(NULL)==TML_FAST_DEFAULT&&tml_fast(&(TMLStored){.fast=9})==TML_FAST_DEFAULT);
 /* every level goes through the file with the layout and D beside it, and 0 leaves it alone */
 static const unsigned order[]={TML_FAST_STRONG,TML_FAST_OFF,TML_FAST_NORMAL,TML_FAST_OFF};
 assert(set(&st,&io,2,TML_PEER_FAST,500,0)==TML_OK&&disk.writes==1&&disk.p[0][7]==0);
 for(unsigned i=0;i<4;i++){
  const unsigned level=order[i],writes=disk.writes;
  assert(set(&st,&io,2,TML_PEER_FAST,0,level+1)==TML_OK&&disk.writes==writes+1);
  boot=tml_load(&io);assert(tml_fast(&boot)==level&&boot.rows==2&&tml_detent(&boot)==500&&boot.generation==st.stored.generation);
  assert(disk.p[boot.bank][7]==(level==TML_FAST_DEFAULT?0:level+1)&&disk.n[boot.bank]==20);
  assert(set(&st,&io,2,TML_PEER_FAST,0,level+1)==TML_OK&&disk.writes==writes+1);   /* the same again: no flash write */
 }
 /* older phones' commands keep the stored level: a D, a grid, a carousel */
 assert(set(&st,&io,2,TML_PEER_TMG9,450,0)==TML_OK&&set(&st,&io,3,0,0,0)==TML_OK&&set(&st,&io,1,TML_PEER_TMG8,0,0)==TML_OK);
 boot=tml_load(&io);assert(tml_fast(&boot)==TML_FAST_OFF&&boot.rows==1&&tml_detent(&boot)==450);
 /* a level no build writes is no record, even with a good CRC: the bank before it counts */
 uint8_t *p=disk.p[boot.bank];p[7]=TML_FAST_LEVELS+1;crc(p,16);TMLStored was=tml_load(&io);assert(was.generation==boot.generation-1&&was.readable);p[7]=1;crc(p,16);
 /* a failed write changes nothing that is read back */
 disk.fail=true;assert(set(&st,&io,1,TML_PEER_FAST,0,3)==TML_STORAGE&&tml_fast(&st.stored)==TML_FAST_OFF);disk.fail=false;
 /* the plain store keeps the level, the wider one refuses an unknown one */
 TMLStored s=tml_load(&io);assert(tml_store(&io,&s,3,0)&&tml_fast(&s)==TML_FAST_OFF&&s.rows==3&&!tml_store_knob(&io,&s,3,0,TML_FAST_LEVELS+1));
 /* going back to firmware that wants byte 7 = 0: with the default level the newest record is one it reads */
 assert(tml_store_knob(&io,&s,3,TML_DETENT_DEFAULT,TML_FAST_DEFAULT+1)&&!disk.p[s.bank][6]&&!disk.p[s.bank][7]);
}
static void reply(void){
 uint8_t raw[32];TMLState st={.stored={.rows=3,.generation=1}};
 for(unsigned level=0;level<TML_FAST_LEVELS;level++)for(unsigned op=TML_QUERY;op<=TML_SET;op++)for(unsigned caps=0;caps<=TML_PEER_FAST;caps++){
  st.stored.fast=(uint8_t)(level+1);TMLCommand q={.op=(uint8_t)op,.request=5,.client=7,.caps=(uint8_t)caps};tml_reply(raw,&st,&q,TML_OK);
  assert(raw[27]==(caps==TML_PEER_FAST?level+1:0)&&raw[24]==28&&raw[25]==2&&raw[26]==220&&u32(raw+28)==tml_crc(raw,28));   /* 0 for every phone that does not ask */
 }
 st.stored.fast=0;TMLCommand q={.op=TML_QUERY,.request=5,.client=7,.caps=TML_PEER_FAST};tml_reply(raw,&st,&q,TML_OK);assert(raw[27]==TML_FAST_DEFAULT+1);
}
int main(void){wire();storage();reply();puts("PASS knob setting: the fast-turn level rides only with its own peer byte, survives in byte 7 across banks and older commands, and older phones see byte 27 = 0");return 0;}
