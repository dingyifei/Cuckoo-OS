/* Host test for the battery readout's and charge hold's stock bindings (src/battery-v1/battery_native.c) against a model
 * of the stock calls: the TBQ: path end to end (carrier in, one reply out on business 15), the gate (OTA, bond,
 * connection), the repeated checks of stock's read wrapper (NULL record, ship mode), the left/right record choice, and
 * the hold: HOLD / RELEASE replies, the Config2 check before a HOLD (both chips' 0xab read, BlockDis clear, else
 * UNSAFE) and the keep-alive decision (battery_hold_skip) for both records.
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
typedef struct {uint8_t addr;bool ship;int fail;int good;uint16_t cfg2;} Rec;   /* addr: 0x36 left, 0x76 right; good>0: reads left before fail; cfg2: Config2 */
static Rec left={.addr=0x36,.cfg2=0x3640},right={.addr=0x76,.cfg2=0x7640};static Rec *left_p=&left,*right_p=&right;
static uint8_t log_addr[4];static uint16_t log_reg[4];   /* the last reads, newest at [0] */
/* A register's value in the model: Config2 is the record's (BlockDis is its bit 0), every other register a pattern. */
static uint16_t model(const Rec *r,unsigned reg){return reg==0xab?r->cfg2:(uint16_t)(r->addr<<8^reg);}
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
 memmove(log_addr+1,log_addr,3);memmove(log_reg+1,log_reg,3*sizeof log_reg[0]);log_addr[0]=r->addr;log_reg[0]=(uint16_t)reg;
 if(r->fail&&r->good>0){r->good--;}else if(r->fail)return r->fail;
 *out=model(r,reg);return 0;
}

static uint64_t ticks=1000000;static int tick_calls;
uint64_t gauge_ticks(void){tick_calls++;return ticks;}
#include "../src/battery-v1/battery_hold.h"
static TBHold hold_state;static bool have_hold=true;
TBHold *lock_hold_any(void){return have_hold?&hold_state:NULL;}

#include "../src/battery-v1/battery_native.c"

static int hold_reads;   /* chip reads made by the last hold command */
static TBAReply hold_cmd(uint8_t op,uint16_t periods,uint32_t request){
 TBQCommand q={.request=request,.op=op,.periods=periods};uint8_t raw[32],wire[74];
 tbq_encode(raw,&q);tba_carrier(wire,raw,false);int before=replies,rd=reads;
 assert(battery_native_message(wire,74)&&replies==before+1);
 hold_reads=reads-rd;assert(op==TBQ_OP_HOLD?hold_reads<=2:hold_reads==0);   /* only a HOLD reads, and only Config2 */
 for(int i=0;i<hold_reads;i++)assert(log_reg[i]==0xab);
 TBAReply r;assert(tba_uncarrier(last_reply,74,raw,true)&&tba_decode(raw,32,&r)&&r.request==(uint16_t)request&&r.op==op);
 return r;
}
/* One keep-alive per chip, as the gauge worker calls it (through hold_hook_keepalive) every period. */
static int feed_both(void){ticks+=TBH_PERIOD_TICKS;return battery_hold_skip(left_p)+battery_hold_skip(right_p);}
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
  for(unsigned i=0;i<TBA_WORDS;i++)if(tba_regs[p][i]!=TBA_NONE)assert(r.words[i]==model(c?&right:&left,tba_regs[p][i]));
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
  for(unsigned i=0;i<3;i++)assert(r.words[i]==model(&left,tba_regs[0][i]));
  for(unsigned i=3;i<TBA_WORDS;i++)assert(!r.words[i]);
  left.fail=0;left.good=0;}
 /* The charge hold end to end: HOLD from the phone, the keep-alive decision for both records, RELEASE, the gate. */
 {feed_both();feed_both();int rd=reads;
  TBAReply r=hold_cmd(TBQ_OP_HOLD,20,0x200);assert(r.result==TBA_R_OK&&r.words[TBH_W_ACTIVE]==1&&r.words[TBH_W_LEFT_PERIODS]==20);
  assert(hold_reads==2&&log_addr[1]==0x36&&log_addr[0]==0x76);rd=reads;   /* Config2, left then right */
  assert(feed_both()==2&&feed_both()==2&&hold_state.skips[0]==2&&hold_state.skips[1]==2&&reads==rd);   /* no bus access */
  /* A record that is neither registered chip's: stock runs and the hold ends. */
  {Rec other={.addr=0x55};assert(battery_hold_skip(&other)==0&&!hold_state.end&&hold_state.reason==TBH_END_RECORD);
   assert(battery_hold_skip(NULL)==0);}
  r=hold_cmd(TBQ_OP_HOLD,20,0x201);assert(feed_both()==2);
  r=hold_cmd(TBQ_OP_RELEASE,0,0x202);assert(r.result==TBA_R_OK&&!r.words[TBH_W_ACTIVE]&&r.words[TBH_W_REASON]==TBH_END_PHONE&&feed_both()==0);
  /* The gate refuses HOLD (BLOCKED, nothing started) and a page request from a refused phone ends a running hold. */
  ota=true;r=hold_cmd(TBQ_OP_HOLD,20,0x203);assert(r.result==TBA_R_BLOCKED&&!r.valid&&!hold_state.end);ota=false;
  r=hold_cmd(TBQ_OP_HOLD,20,0x204);assert(r.result==TBA_R_OK&&feed_both()==2);
  connected=false;assert(ask(0,0,0x205).result==TBA_R_BLOCKED);connected=true;
  assert(!hold_state.end&&hold_state.reason==TBH_END_GATE&&feed_both()==0);
  /* No hold state (the lock not started or its anchor displaced): HOLD is BLOCKED and the keep-alive always runs. */
  have_hold=false;r=hold_cmd(TBQ_OP_HOLD,20,0x206);assert(r.result==TBA_R_BLOCKED);assert(feed_both()==0);have_hold=true;
  /* The anchor came back after a pause: the first keep-alive sees the gap and nothing is held. */
  r=hold_cmd(TBQ_OP_HOLD,20,0x207);assert(r.result==TBA_R_OK);have_hold=false;feed_both();feed_both();feed_both();feed_both();have_hold=true;
  assert(feed_both()==0&&hold_state.reason==TBH_END_UNPLUG);
  /* The Config2 check. BlockDis on the left: UNSAFE after one read (the right is not read), nothing starts. */
  tbh_end(&hold_state,TBH_END_PHONE);hold_state.reason=TBH_END_NONE;
  left.cfg2|=1;r=hold_cmd(TBQ_OP_HOLD,20,0x210);assert(r.result==TBA_R_UNSAFE&&!r.valid&&hold_reads==1&&log_addr[0]==0x36&&!hold_state.end&&feed_both()==0);left.cfg2&=~1u;
  /* BlockDis on the right: both read, UNSAFE. */
  right.cfg2|=1;r=hold_cmd(TBQ_OP_HOLD,20,0x211);assert(r.result==TBA_R_UNSAFE&&hold_reads==2&&!hold_state.end&&feed_both()==0);right.cfg2&=~1u;
  /* A Config2 read that fails (bus error), a chip in ship mode, or a chip with no record: UNSAFE. */
  left.fail=-5;r=hold_cmd(TBQ_OP_HOLD,20,0x212);assert(r.result==TBA_R_UNSAFE&&hold_reads==1&&!hold_state.end);left.fail=0;
  right.fail=-110;r=hold_cmd(TBQ_OP_HOLD,20,0x213);assert(r.result==TBA_R_UNSAFE&&hold_reads==2&&!hold_state.end);right.fail=0;
  right.ship=true;r=hold_cmd(TBQ_OP_HOLD,20,0x214);assert(r.result==TBA_R_UNSAFE&&hold_reads==1&&!hold_state.end);right.ship=false;
  right_p=NULL;r=hold_cmd(TBQ_OP_HOLD,20,0x215);assert(r.result==TBA_R_UNSAFE&&hold_reads==1&&!hold_state.end);right_p=&right;
  /* Other Config2 bits do not matter; the gate refuses before any read. */
  left.cfg2=0xfffe;right.cfg2=0x8000;r=hold_cmd(TBQ_OP_HOLD,20,0x216);assert(r.result==TBA_R_OK&&hold_reads==2&&feed_both()==2);
  r=hold_cmd(TBQ_OP_RELEASE,0,0x217);assert(r.result==TBA_R_OK);left.cfg2=0x3640;right.cfg2=0x7640;
  left.cfg2|=1;ota=true;r=hold_cmd(TBQ_OP_HOLD,20,0x218);assert(r.result==TBA_R_BLOCKED&&hold_reads==0);ota=false;left.cfg2&=~1u;
  /* A dead clock: HOLD is refused, nothing starts. */
  uint64_t keep=ticks;ticks=0;r=hold_cmd(TBQ_OP_HOLD,20,0x208);assert(r.result==TBA_R_INVALID&&!hold_state.end);ticks=keep;}
 puts("battery native PASS: TBQ routing, both records, all pages, gate refusals without bus access, ship mode, NULL record, failed reads end the page; hold commands, keep-alive decision, release, gate, no hold state, clock, Config2 check (BlockDis, failed read, ship mode, no record)");
 return 0;
}
