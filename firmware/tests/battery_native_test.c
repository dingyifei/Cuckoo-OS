/* Host test for the battery readout's stock bindings (src/battery-v1/battery_native.c) against a model of the stock
 * calls: the TBQ: path end to end (carrier in, one reply out on business 15), the gate (OTA, bond, connection), the
 * repeated checks of stock's read wrapper (NULL record, ship mode) and the left/right record choice.
 * The model is what the static RE says the stock calls do (decomp batt/READOUT-THREAD.md); it is not hardware evidence. */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

/* ------------------------------------------------------------------ stock model */
static bool ota,connected=true,bonded=true,have_monitors=true;
static int replies,reads,awake_calls;static uint8_t last_reply[74];
typedef struct {uint8_t addr;bool ship;int fail;int good;} Rec;   /* addr: 0x36 left, 0x76 right; good>0: reads left before fail */
static Rec left={.addr=0x36},right={.addr=0x76};static Rec *left_p=&left,*right_p=&right;
static char monitors,link_;
void *nav_monitors(void){return have_monitors?&monitors:NULL;}
void *nav_link(void *m){assert(m==&monitors);return &link_;}
void *fm_system(void *m){assert(m==&monitors);return &monitors;}
unsigned tgr_ota_status(void *s){assert(s==&monitors);return ota?1:0;}
bool nav_bonded(void *l){assert(l==&link_);return bonded;}
int nav_connection(unsigned f){assert(f==TIO_STOCK_LINK_CONNECTED);return connected;}
int tdp_rnlink_send(unsigned b,const uint8_t *p,unsigned n,void *cb){assert(b==TIO_STOCK_RNLINK_BUSINESS&&n==74&&!cb);memcpy(last_reply,p,74);replies++;return 0;}
void *gauge_dev_left(void){return left_p;}
void *gauge_dev_right(void){return right_p;}
bool gauge_awake(void *dev){awake_calls++;return dev&&!((Rec *)dev)->ship;}
int gauge_read_raw(void *dev,unsigned reg,uint16_t *out){
 Rec *r=dev;assert(r&&out&&(r==&left||r==&right)&&!r->ship);reads++;
 if(r->fail&&r->good>0){r->good--;}else if(r->fail)return r->fail;
 *out=(uint16_t)(r->addr<<8^reg);return 0;
}

#include "../src/battery-v1/battery_native.c"

static TBAReply ask(unsigned chip,unsigned page,uint32_t request){
 TBQCommand q={.request=request,.op=TBQ_OP_READ_PAGE,.chip=(uint8_t)chip,.page=(uint8_t)page};uint8_t raw[32],wire[74];
 tbq_encode(raw,&q);tba_carrier(wire,raw,false);int before=replies;
 assert(battery_native_message(wire,74)&&replies==before+1);
 TBAReply r;assert(tba_uncarrier(last_reply,74,raw,true)&&tba_decode(raw,32,&r)&&r.request==(uint16_t)request&&r.chip==chip&&r.page==page);
 return r;
}
int main(void){
 /* Not ours: other families and junk are left for the next handler (false, no reply). */
 {uint8_t raw[32]={0},wire[74];tba_carrier(wire,raw,false);memcpy(wire+6,"TLK:",4);assert(!battery_native_message(wire,74)&&!replies);
  assert(!battery_native_message(wire,73)&&!battery_native_message(NULL,74)&&!replies);}
 /* Ours but malformed (bad CRC): consumed, not answered, nothing read. */
 {TBQCommand q={.request=1,.op=1,.chip=0,.page=0};uint8_t raw[32],wire[74];tbq_encode(raw,&q);raw[28]^=1;tba_carrier(wire,raw,false);
  assert(battery_native_message(wire,74)&&!replies&&!reads);}
 /* Left and right: every page reads from its own record, every value from the model. */
 for(unsigned c=0;c<2;c++)for(unsigned p=0;p<TBA_PAGES;p++){
  int before=reads;TBAReply r=ask(c,p,0x100u+c*8+p);
  assert(r.result==TBA_R_OK&&r.valid==tba_slots(p)&&reads-before==__builtin_popcount(tba_slots(p)));
  for(unsigned i=0;i<TBA_WORDS;i++)if(tba_regs[p][i]!=TBA_NONE)assert(r.words[i]==(uint16_t)((c?0x76:0x36)<<8^tba_regs[p][i]));
 }
 /* The gate: OTA running, not bonded, not connected, no monitors: BLOCKED and no bus access. */
 {int before=reads,aw=awake_calls;
  ota=true;assert(ask(0,0,7).result==TBA_R_BLOCKED);ota=false;
  bonded=false;assert(ask(1,0,7).result==TBA_R_BLOCKED);bonded=true;
  connected=false;assert(ask(0,2,7).result==TBA_R_BLOCKED);connected=true;
  have_monitors=false;assert(ask(0,1,7).result==TBA_R_BLOCKED);have_monitors=true;
  assert(reads==before&&awake_calls==aw);}
 /* Ship mode: stock's wrapper returns -108 without a transfer; the module does the same, so no value and no read. */
 {right.ship=true;int before=reads,aw=awake_calls;TBAReply r=ask(1,0,8);assert(r.result==TBA_R_OK&&!r.valid&&reads==before&&awake_calls==aw+1);
  for(unsigned i=0;i<TBA_WORDS;i++)assert(!r.words[i]);right.ship=false;}
 /* A chip that was not registered (NULL record): no value, the other side still reads. */
 {right_p=NULL;int before=reads,aw=awake_calls;TBAReply r=ask(1,1,9);assert(r.result==TBA_R_OK&&!r.valid&&reads==before&&awake_calls==aw);
  r=ask(0,1,9);assert(r.valid==0xff);right_p=&right;}
 /* Failed transfers (I2C error): the page ends at the first failure, so a failing chip costs exactly one read per
    request; no value, and the next request reads afresh. */
 {left.fail=-5;for(unsigned p=0;p<TBA_PAGES;p++){int before=reads;TBAReply r=ask(0,p,10);assert(r.result==TBA_R_OK&&!r.valid&&reads==before+1);}
  left.fail=0;TBAReply r=ask(0,0,11);assert(r.valid==0xff&&r.words[0]==(uint16_t)(0x36<<8^0x06));}
 /* Failing from mid-page: the first three words stay valid, the fourth read fails, later words are 0, invalid and not
    attempted. */
 {left.fail=-110;left.good=3;int before=reads;TBAReply r=ask(0,0,12);assert(r.result==TBA_R_OK&&r.valid==0x07&&reads==before+4);
  for(unsigned i=0;i<3;i++)assert(r.words[i]==(uint16_t)(0x36<<8^tba_regs[0][i]));
  for(unsigned i=3;i<TBA_WORDS;i++)assert(!r.words[i]);
  left.fail=0;left.good=0;}
 puts("battery native PASS: TBQ routing, both records, all pages, gate refusals without bus access, ship mode, NULL record, failed reads end the page");
 return 0;
}
