/* The text size on the wire and in the menu record. Host only; no device I/O.
 *   wire     only with the peer byte TML_PEER_TEXT: byte 27 of a TMG2 SET, and bits 4 and 5 of byte 27 of the reply
 *   storage  bits 4 and 5 of byte 7 of the TMC2 record in the existing two-bank file, 0 = the default size
 * The form is 1 + the size, 0 = "not said". Built a second time with the other size as TML_TEXT_DEFAULT (ios-addon/test.py): the default is one
 * constant, so both builds pass the same checks. */
#include "../src/menu-grid-v2/menu_config.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
enum { OTHER=TML_TEXT_DEFAULT==TML_TEXT_SMALL?TML_TEXT_MEDIUM:TML_TEXT_SMALL };
typedef struct {uint8_t p[2][32];int n[2];unsigned writes;bool fail,broken[2],breaks;} Disk;   /* broken: a read error on that bank; breaks: every read after the next write fails */
static int read_bank(void *ctx,unsigned bank,uint8_t *p,size_t cap){Disk *d=ctx;assert(bank<2&&d->n[bank]<=(int)cap);if(d->broken[bank])return -1;memcpy(p,d->p[bank],(size_t)d->n[bank]);return d->n[bank];}
static bool write_bank(void *ctx,unsigned bank,const uint8_t *p,size_t n){Disk *d=ctx;assert(bank<2&&n==20);if(d->fail)return false;memcpy(d->p[bank],p,n);d->n[bank]=(int)n;d->writes++;if(d->breaks)d->broken[0]=d->broken[1]=true;return true;}
static void crc(uint8_t *p,unsigned at){uint32_t c=tml_crc(p,at);for(unsigned i=0;i<4;i++)p[at+i]=(uint8_t)(c>>(8*i));}
static unsigned exchange(TMLState *s,const TMLIO *io,TMLCommand q,uint32_t now,uint32_t nonce){uint8_t raw[32];TMLCommand d;tml_encode(raw,&q);return tml_decode(raw,32,&d)?tml_accept(s,&d,now,nonce,true,io):99u;}
/* A query and a SET as the phone sends them. */
static unsigned set(TMLState *s,const TMLIO *io,unsigned rows,unsigned caps,unsigned detent,unsigned text){
 static uint32_t now=1000,nonce=50;now+=10;nonce++;
 assert(exchange(s,io,(TMLCommand){.op=TML_QUERY,.request=1,.client=7,.caps=caps==TML_PEER_TEXT?TML_PEER_TEXT:0},now,nonce)==TML_OK);
 return exchange(s,io,(TMLCommand){.op=TML_SET,.request=2,.client=7,.token=nonce,.generation=s->stored.generation,.rows=(uint8_t)rows,.caps=(uint8_t)caps,.detent=detent,.text=(uint8_t)text},now+1,0);
}
static void wire(void){
 uint8_t raw[32];TMLCommand q;
 for(unsigned rows=0;rows<=4;rows++)for(unsigned detent=0;detent<=650;detent+=25)for(unsigned text=0;text<=4;text++)for(unsigned caps=0;caps<=5;caps++){
  TMLCommand c={.op=TML_SET,.request=2,.client=7,.token=9,.rows=(uint8_t)rows,.caps=(uint8_t)caps,.detent=detent,.text=(uint8_t)text};
  tml_encode(raw,&c);const bool ok=tml_decode(raw,32,&q);
  if(caps!=TML_PEER_TEXT){if(text||caps==5)assert(!ok);continue;}              /* the size rides only with its own peer byte */
  const bool good=rows>=1&&rows<=3&&text<=TML_TEXT_SIZES&&(!detent||tml_detent_valid(detent));
  assert(ok==good);if(good)assert(q.rows==rows&&q.detent==detent&&q.text==text&&q.caps==TML_PEER_TEXT);
 }
 /* a query may carry the peer byte and nothing else */
 TMLCommand ask={.op=TML_QUERY,.request=1,.client=7,.caps=TML_PEER_TEXT};tml_encode(raw,&ask);assert(tml_decode(raw,32,&q)&&q.caps==TML_PEER_TEXT&&!q.text&&!q.detent);
 ask.text=1;tml_encode(raw,&ask);assert(!tml_decode(raw,32,&q));ask.text=0;ask.detent=400;tml_encode(raw,&ask);assert(!tml_decode(raw,32,&q));
 /* the fast-turn setting rides beside it in byte 26, and a level no build knows is refused */
 for(unsigned fast=0;fast<=4;fast++){TMLCommand c={.op=TML_SET,.request=2,.client=7,.token=9,.rows=3,.caps=TML_PEER_TEXT,.detent=400,.fast=(uint8_t)fast,.text=1};tml_encode(raw,&c);assert(raw[26]==fast&&raw[27]==1);
  assert(tml_decode(raw,32,&q)==(fast<=TML_FAST_LEVELS)&&(fast>TML_FAST_LEVELS||(q.fast==fast&&q.text==1&&q.detent==400)));}
}
static void storage(void){
 Disk disk={0};TMLIO io={&disk,read_bank,write_bank};TMLState st={0};TMLStored boot=tml_load(&io);
 assert(tml_text(&boot)==TML_TEXT_DEFAULT&&tml_text(NULL)==TML_TEXT_DEFAULT&&tml_text(&(TMLStored){.text=9})==TML_TEXT_DEFAULT);
 /* a record of an older build reads as the default, and 0 leaves the size alone */
 assert(set(&st,&io,2,TML_PEER_TEXT,500,0)==TML_OK&&disk.writes==1&&!disk.p[0][7]&&tml_text(&st.stored)==TML_TEXT_DEFAULT);
 /* each size alone makes a write, survives a restart with the layout and D beside it, and the same again writes nothing */
 static const unsigned order[]={OTHER,TML_TEXT_DEFAULT,OTHER};
 for(unsigned i=0;i<3;i++){
  const unsigned size=order[i],writes=disk.writes;
  assert(set(&st,&io,2,TML_PEER_TEXT,0,size+1)==TML_OK&&disk.writes==writes+1);
  boot=tml_load(&io);assert(tml_text(&boot)==size&&boot.rows==2&&tml_detent(&boot)==500&&boot.generation==st.stored.generation);
  assert(disk.p[boot.bank][7]==(size==TML_TEXT_DEFAULT?0u:(size+1)<<4)&&disk.n[boot.bank]==20);
  assert(set(&st,&io,2,TML_PEER_TEXT,0,size+1)==TML_OK&&disk.writes==writes+1);
 }
 /* older phones' commands keep the stored size: a D, a grid, a carousel */
 assert(set(&st,&io,2,TML_PEER_TMG9,450,0)==TML_OK&&set(&st,&io,3,0,0,0)==TML_OK&&set(&st,&io,1,TML_PEER_TMG8,0,0)==TML_OK);
 boot=tml_load(&io);assert(tml_text(&boot)==OTHER&&boot.rows==1&&tml_detent(&boot)==450);
 /* a size no build writes, or another bit of byte 7, is no record, even with a good CRC: the bank before it counts */
 uint8_t *p=disk.p[boot.bank];const uint8_t good=p[7];
 for(unsigned i=0;i<3;i++){p[7]=(uint8_t[]){(TML_TEXT_SIZES+1)<<4,0x40,TML_FAST_LEVELS+1}[i];crc(p,16);TMLStored was=tml_load(&io);assert(was.generation==boot.generation-1&&was.readable);}
 p[7]=good;crc(p,16);
 /* a failed write changes nothing that is read back */
 disk.fail=true;assert(set(&st,&io,1,TML_PEER_TEXT,0,TML_TEXT_DEFAULT+1)==TML_STORAGE&&tml_text(&st.stored)==OTHER);disk.fail=false;
 TMLStored s=tml_load(&io);assert(tml_store(&io,&s,3,0)&&tml_text(&s)==OTHER&&s.rows==3&&!tml_store_text(&io,&s,3,0,TML_TEXT_SIZES+1));
}
/* A file that can't be read changes none of the settings in use: they stay as last read, the answer is a storage error and nothing is
 * written until a query has read the record again. Cases 1 to 3: a query while bank 0, bank 1 or both fail. Case 4: a write that goes
 * through, after which nothing can be read back. */
static void read_error(void){
 const TMLCommand ask={.op=TML_QUERY,.request=1,.client=7};
 const TMLCommand change={.op=TML_SET,.request=2,.client=7,.rows=1,.caps=TML_PEER_TEXT,.detent=600,.fast=TML_FAST_STRONG+1,.text=OTHER+1};
 for(unsigned fault=1;fault<=4;fault++){
  Disk disk={0};TMLIO io={&disk,read_bank,write_bank};TMLState st={0};TMLCommand q=change;
  assert(set(&st,&io,2,TML_PEER_TEXT,500,0)==TML_OK&&exchange(&st,&io,ask,5000,900)==TML_OK);
  q.token=900;q.generation=st.stored.generation;assert(exchange(&st,&io,q,5001,0)==TML_OK&&disk.writes==2&&exchange(&st,&io,ask,5002,901)==TML_OK);
  const TMLStored live=st.stored;
  if(fault<4){disk.broken[0]=fault&1;disk.broken[1]=fault>>1;assert(exchange(&st,&io,ask,5003,902)==TML_STORAGE&&disk.writes==2);}
  else{disk.breaks=true;q.token=901;q.generation=live.generation;q.rows=3;q.detent=300;assert(exchange(&st,&io,q,5003,0)==TML_STORAGE&&disk.writes==3);}
  assert(!st.token&&!st.stored.readable&&st.stored.rows==1&&tml_detent(&st.stored)==600&&tml_fast(&st.stored)==TML_FAST_STRONG&&tml_text(&st.stored)==OTHER&&st.stored.generation==live.generation&&st.stored.bank==live.bank);
  const unsigned writes=disk.writes;assert(!tml_store(&io,&st.stored,2,0)&&disk.writes==writes);
  disk.broken[0]=disk.broken[1]=disk.breaks=false;
  assert(exchange(&st,&io,ask,5004,903)==TML_OK&&st.stored.readable&&st.stored.rows==(fault<4?1u:3u)&&tml_detent(&st.stored)==(fault<4?600u:300u)&&tml_text(&st.stored)==OTHER);
 }
}
/* The two settings share the record's byte and the messages: a change of one keeps the other, whichever peer byte brings it. */
static void beside_the_knob(void){
 Disk disk={0};TMLIO io={&disk,read_bank,write_bank};TMLState st={0};TMLStored boot;
 for(unsigned level=0;level<TML_FAST_LEVELS;level++)for(unsigned size=0;size<TML_TEXT_SIZES;size++)for(unsigned caps=TML_PEER_FAST;caps<=TML_PEER_TEXT;caps++){
  boot=tml_load(&io);assert(tml_store_knob(&io,&boot,2,0,level+1)&&tml_store_text(&io,&boot,2,0,size+1)&&tml_fast(&boot)==level&&tml_text(&boot)==size);
  const unsigned next=(level+1)%TML_FAST_LEVELS,other=1-size;uint8_t raw[32];
  static uint32_t now=9000;now+=10;TMLCommand q={.op=TML_QUERY,.request=1,.client=7,.caps=(uint8_t)caps};assert(exchange(&st,&io,q,now,3)==TML_OK);
  q=(TMLCommand){.op=TML_SET,.request=2,.client=7,.token=3,.generation=st.stored.generation,.rows=2,.caps=(uint8_t)caps,.fast=(uint8_t)(next+1)};assert(exchange(&st,&io,q,now,0)==TML_OK);
  tml_reply(raw,&st,&q,TML_OK);assert(raw[27]==((next+1)|(caps==TML_PEER_TEXT?(size+1)<<4:0)));
  boot=tml_load(&io);assert(tml_fast(&boot)==next&&tml_text(&boot)==size);
  assert(set(&st,&io,2,TML_PEER_TEXT,0,other+1)==TML_OK);
  boot=tml_load(&io);assert(tml_fast(&boot)==next&&tml_text(&boot)==other&&disk.p[boot.bank][7]==((next==TML_FAST_DEFAULT?0:next+1)|(other==TML_TEXT_DEFAULT?0:(other+1)<<4)));
 }
}
static void reply(void){
 uint8_t raw[32];TMLState st={.stored={.rows=3,.generation=1}};
 for(unsigned size=0;size<TML_TEXT_SIZES;size++)for(unsigned op=TML_QUERY;op<=TML_SET;op++)for(unsigned caps=0;caps<=TML_PEER_TEXT;caps++){
  st.stored.text=(uint8_t)(size+1);TMLCommand q={.op=(uint8_t)op,.request=5,.client=7,.caps=(uint8_t)caps};tml_reply(raw,&st,&q,TML_OK);
  assert(raw[27]==(caps==TML_PEER_TEXT?(size+1)<<4|(TML_FAST_DEFAULT+1):caps==TML_PEER_FAST?TML_FAST_DEFAULT+1:0)&&raw[24]==28&&raw[25]==2&&raw[26]==220);   /* 0 for every phone that does not ask */
 }
 st.stored.text=0;TMLCommand q={.op=TML_QUERY,.request=5,.client=7,.caps=TML_PEER_TEXT};tml_reply(raw,&st,&q,TML_OK);assert(raw[27]==((TML_TEXT_DEFAULT+1)<<4|(TML_FAST_DEFAULT+1)));
}
int main(void){wire();storage();read_error();beside_the_knob();reply();printf("PASS text size setting (default %d): the size rides only with its own peer byte, survives a restart in byte 7, is kept by older commands and by a change of the fast-turn level, which it keeps, older phones see byte 27 = 0, and a read error leaves the settings in use as they are\n",TML_TEXT_DEFAULT);return 0;}
