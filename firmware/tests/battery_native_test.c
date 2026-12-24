/* Host test for the battery readout's and charge hold's stock bindings (src/battery-v1/battery_native.c) against a model
 * of the stock calls: the TBQ: path end to end (carrier in, one reply out on business 15), the gate (OTA, bond,
 * connection), the repeated checks of stock's read wrapper (NULL record, ship mode), the left/right record choice, and
 * the hold: HOLD / RELEASE replies, the Config2 check before a HOLD (both chips' 0xab read, BlockDis clear, else
 * UNSAFE) and the keep-alive decision (battery_hold_skip) for both records.
 * The model is what the static RE says the stock calls do; it is not hardware evidence. */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

/* ------------------------------------------------------------------ stock model */
static bool ota,connected=true,bonded=true,have_monitors=true;
static int replies,reads,awake_calls;static uint8_t last_reply[74];
typedef struct {uint8_t addr;bool ship;int fail;int good;uint16_t cfg2,soc,vcell;} Rec;   /* addr: 0x36 left, 0x76 right; good>0: reads left before fail; cfg2: Config2; soc, vcell: RepSOC and VCell when nonzero */
static Rec left={.addr=0x36,.cfg2=0x3640},right={.addr=0x76,.cfg2=0x7640};static Rec *left_p=&left,*right_p=&right;
static uint8_t log_addr[4];static uint16_t log_reg[4];   /* the last reads, newest at [0] */
/* A register's value in the model: Config2 is the record's (BlockDis is its bit 0), every other register a pattern. */
static uint16_t model(const Rec *r,unsigned reg){return reg==0xab?r->cfg2:reg==0x06&&r->soc?r->soc:reg==0x1a&&r->vcell?r->vcell:(uint16_t)(r->addr<<8^reg);}
static uint64_t ticks=1000000;static unsigned read_ticks;   /* the system tick, and what one register read adds to it */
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
 Rec *r=dev;assert(r&&out&&(r==&left||r==&right)&&!r->ship);reads++;ticks+=read_ticks;
 memmove(log_addr+1,log_addr,3);memmove(log_reg+1,log_reg,3*sizeof log_reg[0]);log_addr[0]=r->addr;log_reg[0]=(uint16_t)reg;
 if(r->fail&&r->good>0){r->good--;}else if(r->fail)return r->fail;
 *out=model(r,reg);return 0;
}

static int tick_calls;
uint64_t gauge_ticks(void){tick_calls++;return ticks;}
static int charger_type=1,type_calls;
int gauge_charger_type(void){type_calls++;return charger_type;}
static int shown_level=82,shown_calls;
int batt_shown_level(void){shown_calls++;return shown_level;}
#include "../src/battery-v1/battery_hold.h"
static TBHold hold_state;static bool have_hold=true;
TBHold *lock_hold_any(void){return have_hold?&hold_state:NULL;}

#include "../src/battery-v1/battery_native.c"

static int hold_reads;   /* chip reads made by the last hold command */
static TBAReply limit_cmd(uint8_t target,uint8_t flags,uint32_t request){
 TBQCommand q={.request=request,.op=TBQ_OP_LIMIT,.target=target,.flags=flags};uint8_t raw[32],wire[74];
 tbq_encode(raw,&q);tba_carrier(wire,raw,false);int before=replies,rd=reads;
 assert(battery_native_message(wire,74)&&replies==before+1);
 hold_reads=reads-rd;assert(target?hold_reads<=2:hold_reads==0);   /* only arming reads, and only Config2 */
 for(int i=0;i<hold_reads;i++)assert(log_reg[i]==0xab);
 TBAReply r;assert(tba_uncarrier(last_reply,74,raw,true)&&tba_decode(raw,32,&r)&&r.request==(uint16_t)request&&r.op==TBQ_OP_LIMIT);
 return r;
}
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
  /* No record at all while the right chip is not registered either: not taken for the right chip. */
  right_p=NULL;assert(battery_hold_skip(NULL)==0&&!hold_state.end&&hold_state.reason==TBH_END_RECORD);right_p=&right;
  r=hold_cmd(TBQ_OP_HOLD,20,0x209);assert(feed_both()==2);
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
 /* The charge limit end to end (TMG20). Off: the keep-alive decision makes no read and does not ask for the charger
    type, exactly as TMG19. */
 {memset(&hold_state,0,sizeof hold_state);left.soc=right.soc=19500;left.vcell=right.vcell=53000;
  int rd=reads,tc=type_calls;for(int i=0;i<20;i++)assert(feed_both()==0);assert(reads==rd&&type_calls==tc);
  /* LIMIT 80: Config2 of both chips, OK; then each chip reads Config2, RepSOC and VCell, and is held. */
  TBAReply r=limit_cmd(80,TBL_F_REPORT,0x300);assert(r.result==TBA_R_OK&&r.words[TBL_W_TARGET]==80&&hold_reads==2);
  rd=reads;assert(feed_both()==2&&reads==rd+6&&type_calls>tc);
  for(int i=0;i<9;i++)assert(feed_both()==2);assert(reads==rd+6);   /* the next read comes 10 calls later */
  assert(feed_both()==2&&reads==rd+12);   /* Config2 again with every level read */
  r=limit_cmd(80,TBL_F_REPORT,0x301);assert((r.words[TBL_W_HELD]&0xff)==7&&r.words[TBL_W_LEVEL_LEFT]==19500&&(r.words[TBL_W_SOURCE]&0xff)==TBL_SOURCE_USB);
  assert(r.words[TBL_W_HELD]>>8==TBL_ASKED_NEVER&&r.words[TBL_W_SOURCE]>>8==TBL_ANSWER_NONE);
  /* The charger's status request (the BL at the Batt Report): stock's getter first, then 100 while both are held and the
     report is on; the request is recorded and shows in the next LIMIT reply. */
  {int sc=shown_calls;assert(battery_report_batt()==100&&shown_calls==sc+1&&hold_state.limit.report_byte==100&&hold_state.limit.report_at==(uint32_t)ticks);
   ticks+=3*10000u;feed_both();r=limit_cmd(80,TBL_F_REPORT,0x3a0);assert(r.words[TBL_W_HELD]>>8==3&&r.words[TBL_W_SOURCE]>>8==100);
   r=limit_cmd(80,0,0x3a1);assert(battery_report_batt()==82&&hold_state.limit.report_byte==82);   /* report off: the real level */
   r=limit_cmd(80,TBL_F_REPORT,0x3a2);
   shown_level=-1;assert(battery_report_batt()==-1&&hold_state.limit.report_byte==82);   /* out of range: passed on, not recorded */
   shown_level=101;assert(battery_report_batt()==101&&hold_state.limit.report_byte==82);shown_level=82;
   shown_level=100;ticks+=10000u;assert(battery_report_batt()==100&&hold_state.limit.report_byte==100&&hold_state.limit.report_at==(uint32_t)ticks);shown_level=82;   /* a real 100 is recorded too */
   have_hold=false;assert(battery_report_batt()==82);have_hold=true;}   /* no hold state: stock's value */
  /* Below the resume threshold on the left: it charges again at its next read, the right stays held. */
  left.soc=18000;for(int i=0;i<10;i++)feed_both();assert(feed_both()==1&&battery_hold_skip(left_p)==0);
  /* On the charger link (BOX: the case or the TypeC clip alike): held exactly as on USB, report off or on. */
  left.soc=19500;charger_type=2;r=limit_cmd(80,0,0x302);assert(r.result==TBA_R_OK);
  for(int i=0;i<10;i++)feed_both();assert(feed_both()==2);   /* the left's last read was 18000: held from its next read */
  r=limit_cmd(80,TBL_F_REPORT,0x303);assert((r.words[TBL_W_SOURCE]&0xff)==TBL_SOURCE_BOX&&feed_both()==2);
  assert(battery_report_batt()==100);charger_type=1;
  /* A QUERY reads the status and changes nothing: no Config2 read, the target and report flag stay. */
  {TBHold before=hold_state;rd=reads;r=limit_cmd(0,TBL_F_QUERY,0x3b0);assert(r.result==TBA_R_OK&&r.words[TBL_W_TARGET]==80&&r.words[TBL_W_FLAGS]==1&&reads==rd);
   assert(!memcmp(&before,&hold_state,sizeof before));}
  /* Off from the phone: no Config2 read, stock feeds on the next call, and the charger is told the real level. */
  r=limit_cmd(0,TBL_F_REPORT,0x304);assert(r.result==TBA_R_OK&&!r.words[TBL_W_TARGET]&&feed_both()==0&&battery_report_batt()==82);
  /* A refused phone turns the limit off (any command); the gate refuses before any read. */
  limit_cmd(80,0,0x305);assert(feed_both()==2);
  connected=false;rd=reads;assert(ask(0,0,0x306).result==TBA_R_BLOCKED&&reads==rd);connected=true;assert(!hold_state.limit.target&&feed_both()==0);
  limit_cmd(80,0,0x307);ota=true;r=limit_cmd(85,0,0x308);assert(r.result==TBA_R_BLOCKED&&!hold_state.limit.target);ota=false;
  /* Arming needs Config2 clear on both chips (UNSAFE otherwise, nothing changes); turning off does not. */
  r=limit_cmd(80,0,0x309);right.cfg2|=1;r=limit_cmd(75,0,0x30a);assert(r.result==TBA_R_UNSAFE&&hold_state.limit.target==80);
  r=limit_cmd(0,0,0x30b);assert(r.result==TBA_R_OK&&!hold_state.limit.target);right.cfg2&=~1u;
  /* A failing read on the work queue: not held, and the next read waits 60 calls. */
  limit_cmd(80,0,0x30c);ticks+=10*TBH_PERIOD_TICKS;left.fail=-5;rd=reads;assert(battery_hold_skip(left_p)==0);
  int after=reads;for(int i=0;i<50;i++)assert(battery_hold_skip(left_p)==0);assert(reads==after&&after<=rd+2);left.fail=0;
  /* A failing read that takes 1.2 s: the tick after it becomes the chip's last call, so the next keep-alive is no new insertion. */
  ticks+=100*TBH_PERIOD_TICKS;left.fail=-5;read_ticks=12000u;assert(battery_hold_skip(left_p)==0&&hold_state.last[0]==(uint32_t)ticks);left.fail=0;read_ticks=0;
  /* No hold state: nothing is read and stock always feeds. */
  have_hold=false;rd=reads;assert(feed_both()==0&&reads==rd);have_hold=true;
  left.soc=right.soc=left.vcell=right.vcell=0;memset(&hold_state,0,sizeof hold_state);}
 puts("battery native PASS: TBQ routing, both records, all pages, gate refusals without bus access, ship mode, NULL record, failed reads end the page; hold commands, keep-alive decision, release, gate, no hold state, clock, Config2 check (BlockDis, failed read, ship mode, no record); limit: no reads while off, arming, level reads every 10 calls, resume, the charger link held as USB, the status reply's byte through the stock getter and its record, QUERY, off, gate, UNSAFE, read back-off");
 return 0;
}
