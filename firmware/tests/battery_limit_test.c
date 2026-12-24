/* Host test for the automatic charge limit (src/battery-v1/battery_limit.c) and its LIMIT records in the shared codec:
 * the thresholds of every target against stock's displayed-level formula, the LIMIT command and reply, and every way
 * the limit holds a chip or lets stock feed it (level and hysteresis, each side on its own, insertion, full charge
 * once, the case path, Config2, failed and out-of-range reads, the VCell floor, the clock, a zeroed state), the level
 * byte for the charging case, and the service (gate, UNSAFE, status words).
 * Pure code: linked with no stock symbol. Ticks are 100 us; one keep-alive period is TBH_PERIOD_TICKS (500 ms). */
#include "battery-v1/battery_limit.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#define P TBH_PERIOD_TICKS
static void crc_fix(uint8_t *raw){uint32_t c=tba_crc(raw,28);for(unsigned i=0;i<4;i++)raw[28+i]=(uint8_t)(c>>(8*i));}
/* Stock's displayed level: 1 + 99 x avg / 0x5f00, 100 from 0x5f00 up. */
static unsigned shown(unsigned raw){return raw>=0x5f00u?100u:1u+99u*raw/0x5f00u;}

/* A scripted pair of chips. */
typedef struct {uint16_t soc,vcell,cfg2;int fail_soc,fail_vcell,fail_cfg2;unsigned reads,cfg2_reads;} Chip;
static Chip chips[2];
static int chip_read(void *ctx,unsigned c,uint16_t reg,uint16_t *out){
 assert(ctx==chips&&c<2);Chip *k=&chips[c];k->reads++;
 if(reg==TBH_CONFIG2){k->cfg2_reads++;if(k->fail_cfg2)return k->fail_cfg2;*out=k->cfg2;return 0;}
 if(reg==TBL_REG_REPSOC){if(k->fail_soc)return k->fail_soc;*out=k->soc;return 0;}
 if(reg==TBL_REG_VCELL){if(k->fail_vcell)return k->fail_vcell;*out=k->vcell;return 0;}
 assert(!"the limit reads only Config2, RepSOC and VCell");return -1;
}
static void chips_reset(uint16_t soc){memset(chips,0,sizeof chips);for(int c=0;c<2;c++){chips[c].soc=soc;chips[c].vcell=53000;chips[c].cfg2=0x3640;}}
static unsigned source=TBL_SOURCE_USB;
/* Feeds both chips once per period for n periods; returns the skips per chip in s[2]. */
static void run(TBHold *h,uint64_t *t,unsigned n,unsigned s[2]){
 if(s)s[0]=s[1]=0;
 for(unsigned i=0;i<n;i++){*t+=P;bool a=tbl_keepalive(h,0,*t,source,chip_read,chips,NULL),b=tbl_keepalive(h,1,*t+7,source,chip_read,chips,NULL);if(s){s[0]+=a;s[1]+=b;}}
}
/* The work queue as it runs on the glasses: two keep-alive works, each re-queued 500 ms after it ends, run one at a
   time; a good read takes 2 ms, a failed one fail_ticks, stock's keep-alive write 10 ms, or fail_ticks too on a chip
   that does not answer at all (fail_cfg2 set): then every call of that chip is a new insertion, as in stock, and only
   the kept back-off bounds the limit's reads. simnow is the clock. */
#define GAP_TICKS_TEST (TBH_GAP_PERIODS*TBH_PERIOD_TICKS)
static uint64_t simnow;static unsigned fail_ticks,fails[2];
static uint64_t simclock(void){return simnow;}
static int slow_read(void *ctx,unsigned c,uint16_t reg,uint16_t *out){
 int rc=chip_read(ctx,c,reg,out);if(rc){simnow+=fail_ticks;fails[c]++;}else simnow+=20;return rc;
}
static unsigned new_runs[2];   /* calls the hook takes as a new run (tbh_step's own test, read before the call) */
static void sim(TBHold *h,uint64_t span,unsigned skips[2],unsigned calls[2]){
 uint64_t due[2]={simnow,simnow+P/2},end=simnow+span;skips[0]=skips[1]=calls[0]=calls[1]=0;new_runs[0]=new_runs[1]=0;
 for(;;){int c=due[0]<=due[1]?0:1;if(due[c]>end)break;if(simnow<due[c])simnow=due[c];
  {uint32_t prev=h->last[c];if(!prev||(uint32_t)simnow-prev>GAP_TICKS_TEST)new_runs[c]++;}
  bool skip=tbl_keepalive(h,c,simnow,source,slow_read,chips,simclock);calls[c]++;skips[c]+=skip;
  if(!skip)simnow+=chips[c].fail_cfg2?fail_ticks:100u;
  due[c]=simnow+P;}
}
static bool held_after(TBHold *h,uint64_t *t,unsigned n,int c){unsigned s[2];run(h,t,n,s);return h->limit.held[c]&&s[c]>0;}
static TBAReply svc(TBHold *h,uint8_t target,uint8_t flags,bool allowed,bool safe,uint64_t now){
 TBQCommand q={.request=0x4243,.op=TBQ_OP_LIMIT,.target=target,.flags=flags};TBAReply r;tbl_service(&q,allowed,safe,h,now,&r);
 uint8_t raw[32];TBAReply e;tba_encode(raw,&r);assert(tba_decode(raw,32,&e)&&!memcmp(&e,&r,sizeof r));   /* every reply is valid on the wire */
 return r;
}
static void arm(TBHold *h,uint8_t target,uint8_t flags,uint64_t t){assert(svc(h,target,flags,true,true,t).result==TBA_R_OK);}

int main(void){
 /* Thresholds: typed from the proposal's table, and each checked against the display formula. */
 {static const uint16_t STOP[8]={14494,15723,16951,18179,19407,20636,21864,23092},RESUME[8]={13266,14494,15723,16951,18179,19407,20636,21864};
  for(unsigned i=0;i<8;i++){unsigned t=60+5*i;assert(tbl_target_valid(t));
   assert(tbl_stop_raw(t)==STOP[i]&&tbl_resume_raw(t)==RESUME[i]);
   assert(shown(STOP[i])==t&&shown(STOP[i]-1u)==t-1&&shown(RESUME[i])==t-5&&shown(RESUME[i]-1u)==t-6);}
  assert(tbl_stop_raw(80)==0x4bcf&&tbl_stop_raw(95)<0x5f00);   /* 80 = 75.8 % chip; 95 stays under stock's 100 */
  assert(tbl_target_valid(0)&&!tbl_target_valid(55)&&!tbl_target_valid(100)&&!tbl_target_valid(82)&&!tbl_target_valid(61)&&!tbl_target_valid(1000));}

 /* LIMIT command records. */
 uint8_t raw[32];TBQCommand d;
 {TBQCommand q={.request=0x10001,.op=TBQ_OP_LIMIT,.target=80,.flags=TBL_F_REPORT|TBL_F_FULL_SET};tbq_encode(raw,&q);
  assert(raw[5]==4&&raw[12]==80&&raw[13]==3&&tbq_decode(raw,32,&d)&&d.op==TBQ_OP_LIMIT&&d.target==80&&d.flags==3&&!d.periods&&!d.chip&&!d.page);
  uint8_t b[32];
  for(unsigned t=0;t<=255;t++){memcpy(b,raw,32);b[12]=(uint8_t)t;crc_fix(b);assert(tbq_decode(b,32,&d)==tbl_target_valid(t));}
  memcpy(b,raw,32);b[13]=TBL_F_FULL_SET|TBL_F_FULL_CLEAR;crc_fix(b);assert(!tbq_decode(b,32,&d));   /* never both */
  memcpy(b,raw,32);b[13]=16;crc_fix(b);assert(!tbq_decode(b,32,&d));
  /* QUERY: alone and with target 0 only */
  memcpy(b,raw,32);b[13]=TBL_F_QUERY;b[12]=0;crc_fix(b);assert(tbq_decode(b,32,&d)&&d.flags==TBL_F_QUERY&&!d.target);
  memcpy(b,raw,32);b[13]=TBL_F_QUERY;crc_fix(b);assert(!tbq_decode(b,32,&d));
  memcpy(b,raw,32);b[13]=TBL_F_QUERY|TBL_F_REPORT;b[12]=0;crc_fix(b);assert(!tbq_decode(b,32,&d));
  memcpy(b,raw,32);b[6]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));
  memcpy(b,raw,32);b[7]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));
  memcpy(b,raw,32);b[14]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));
  memcpy(b,raw,32);b[5]=5;crc_fix(b);assert(!tbq_decode(b,32,&d));                                /* no op 5 */
  q.target=0;q.flags=0;tbq_encode(raw,&q);assert(tbq_decode(raw,32,&d)&&!d.target);}              /* off */
 /* LIMIT replies: all eight words or none; sane values only. */
 {TBAReply e,r={.request=1,.result=TBA_R_OK,.op=TBQ_OP_LIMIT,.valid=TBL_VALID,.words={80,1,7,19407,TBL_LEVEL_NONE,TBL_WHY_HELD,TBL_WHY_NO_SOURCE,TBL_SOURCE_BOX|100u<<8}};
  tba_encode(raw,&r);assert(raw[11]==4&&tba_decode(raw,32,&e)&&e.words[TBL_W_LEVEL_LEFT]==19407);
  TBAReply x=r;x.valid=0x7f;x.words[7]=0;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_TARGET]=82;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_FLAGS]=4;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_HELD]=8;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_HELD]=7|TBL_ASKED_LONG<<8;tba_encode(raw,&x);assert(tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_SOURCE]=TBL_SOURCE_BOX|101u<<8;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));   /* no byte above 100 */
  x=r;x.words[TBL_W_SOURCE]=TBL_SOURCE_BOX|TBL_ANSWER_NONE<<8;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));   /* an answer, never asked */
  x=r;x.words[TBL_W_HELD]=7|TBL_ASKED_NEVER<<8;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_HELD]=7|TBL_ASKED_NEVER<<8;x.words[TBL_W_SOURCE]=TBL_SOURCE_BOX|TBL_ANSWER_NONE<<8;tba_encode(raw,&x);assert(tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_LEVEL_RIGHT]=TBL_LEVEL_MAX+1;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_LEVEL_LEFT]=TBL_LEVEL_MAX+1;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));   /* the left side's words too */
  x=r;x.words[TBL_W_WHY_LEFT]=TBL_WHY_LAST+1;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_WHY_RIGHT]=TBL_WHY_LAST+1;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBL_W_SOURCE]=3|100u<<8;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.chip=1;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=(TBAReply){.request=1,.result=TBA_R_UNSAFE,.op=TBQ_OP_LIMIT};tba_encode(raw,&x);assert(tba_decode(raw,32,&e)&&!e.valid);
  x=r;x.result=TBA_R_UNSAFE;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));}

 TBHold h;uint64_t t=1000000;unsigned s[2];
 /* Off (a zeroed state, as after every boot): never held and not one read. */
 memset(&h,0,sizeof h);chips_reset(0x5000);run(&h,&t,30,s);assert(!s[0]&&!s[1]&&!chips[0].reads&&!chips[1].reads&&h.limit.why[0]==TBL_WHY_OFF);
 /* Armed at 80 below the target: stock feeds; Config2 once per insertion, the level every 10 calls. */
 memset(&h,0,sizeof h);chips_reset(19000);run(&h,&t,2,NULL);arm(&h,80,TBL_F_REPORT,t);run(&h,&t,30,s);
 assert(!s[0]&&!s[1]&&h.limit.why[0]==TBL_WHY_CHARGING&&chips[0].cfg2_reads==3&&chips[0].reads==3*3);   /* Config2 with every level read */
 /* Reaching the stop threshold: held from the next read on (at most 10 calls), then every call skipped. */
 chips[0].soc=19407;run(&h,&t,10,s);assert(h.limit.held[0]&&!h.limit.held[1]&&s[0]>=1&&!s[1]);
 run(&h,&t,40,s);assert(s[0]==40&&!s[1]&&h.limit.why[0]==TBL_WHY_HELD);
 /* Each side on its own: the right side charges until it reaches the target too. */
 chips[1].soc=19406;run(&h,&t,20,s);assert(!s[1]);chips[1].soc=19500;assert(held_after(&h,&t,10,1)&&h.limit.held[0]);
 /* Hysteresis: a held side stays held down to the resume threshold and charges again below it. */
 chips[0].soc=18179;run(&h,&t,20,s);assert(s[0]==20);
 chips[0].soc=18178;run(&h,&t,10,s);assert(!h.limit.held[0]&&h.limit.why[0]==TBL_WHY_CHARGING);run(&h,&t,10,s);assert(!s[0]);
 chips[0].soc=19000;run(&h,&t,20,s);assert(!s[0]);   /* not held again until it reaches the stop threshold */
 chips[0].soc=19407;assert(held_after(&h,&t,10,0));
 /* An insertion (more than 3 periods without a keep-alive) clears the held state and judges against the stop
    threshold: at 78 shown (between resume and stop) it charges up to 80 again. */
 {unsigned cr=chips[0].cfg2_reads;chips[0].soc=chips[1].soc=19000;t+=10*P;run(&h,&t,1,s);assert(!s[0]&&!s[1]&&!h.limit.held[0]&&chips[0].cfg2_reads==cr+1);}
 run(&h,&t,20,s);assert(!s[0]&&!s[1]);
 /* A gap of exactly 3 periods (a slow queue) is not an insertion. */
 chips[0].soc=chips[1].soc=19407;run(&h,&t,10,NULL);assert(h.limit.held[0]&&h.limit.held[1]);
 t+=(TBH_GAP_PERIODS-1)*P;run(&h,&t,1,s);assert(s[0]&&s[1]);

 /* Full charge once, asked for while plugged in: stock feeds for the rest of this insertion, the limit is back at the
    next one. */
 {TBAReply r=svc(&h,80,TBL_F_REPORT|TBL_F_FULL_SET,true,true,t);assert(r.words[TBL_W_FLAGS]==3);
  run(&h,&t,30,s);assert(!s[0]&&!s[1]&&h.limit.why[0]==TBL_WHY_FULL_ONCE);
  t+=10*P;run(&h,&t,12,s);assert(s[0]&&s[1]&&!h.limit.fo_active[0]&&!h.limit.fo_active[1]);
  r=svc(&h,80,TBL_F_REPORT,true,true,t);assert(r.words[TBL_W_FLAGS]==1);}
 /* Asked for while unplugged: it applies to the next insertion, and ends at the one after. */
 t+=100*P;svc(&h,80,TBL_F_REPORT|TBL_F_FULL_SET,true,true,t);run(&h,&t,30,s);assert(!s[0]&&!s[1]);
 t+=10*P;run(&h,&t,30,s);assert(s[0]==30&&s[1]==30);
 /* What the phone reads: in force until the insertion it was used in has ended, not until the next one. A request made while unplugged is in force
    until it has been used; with one side still fed it is in force on that side. */
 svc(&h,80,TBL_F_REPORT|TBL_F_FULL_SET,true,true,t);run(&h,&t,30,s);assert(!s[0]&&!s[1]);
 assert(svc(&h,0,TBL_F_QUERY,true,true,t).words[TBL_W_FLAGS]==3&&svc(&h,0,TBL_F_QUERY,true,true,t+3*P).words[TBL_W_FLAGS]==3);
 {uint64_t gone=t+7200u*10000u;assert(svc(&h,0,TBL_F_QUERY,true,true,t+4*P).words[TBL_W_FLAGS]==1&&svc(&h,0,TBL_F_QUERY,true,true,gone).words[TBL_W_FLAGS]==1);
  for(int one=0;one<2;one++){TBHold k=h;uint64_t u=t;for(unsigned i=0;i<10;i++){u+=P;assert(!tbl_keepalive(&k,one,u,source,chip_read,chips,NULL));}
   assert(svc(&k,0,TBL_F_QUERY,true,true,u).words[TBL_W_FLAGS]==3);}
  t=gone;assert(svc(&h,80,TBL_F_REPORT|TBL_F_FULL_SET,true,true,t).words[TBL_W_FLAGS]==3&&svc(&h,0,TBL_F_QUERY,true,true,t+100*P).words[TBL_W_FLAGS]==3);
  t+=100*P;run(&h,&t,30,s);assert(!s[0]&&!s[1]);
  t+=10*P;assert(svc(&h,0,TBL_F_QUERY,true,true,t).words[TBL_W_FLAGS]==1);run(&h,&t,30,s);assert(s[0]==30&&s[1]==30);}
 /* Cancelled: the limit holds again at once (the next call takes the cancel up). */
 svc(&h,80,TBL_F_REPORT|TBL_F_FULL_SET,true,true,t);run(&h,&t,5,s);assert(!s[0]);
 svc(&h,80,TBL_F_REPORT|TBL_F_FULL_CLEAR,true,true,t);run(&h,&t,12,s);assert(s[0]&&s[1]);
 /* A request while one is in force restarts it: it covers the insertion it was asked in, whole. */
 svc(&h,80,TBL_F_REPORT|TBL_F_FULL_SET,true,true,t);run(&h,&t,2,NULL);t+=10*P;run(&h,&t,2,NULL);
 svc(&h,80,TBL_F_REPORT|TBL_F_FULL_SET,true,true,t);run(&h,&t,20,s);assert(!s[0]&&!s[1]);
 t+=10*P;run(&h,&t,20,s);assert(s[0]&&s[1]);

 /* The charger type decides nothing (R8: the case and the TypeC clip both read BOX): held on BOX with the report off
    or on, exactly as on USB and with no source type at all; the type is recorded. */
 for(unsigned src=TBL_SOURCE_NONE;src<=TBL_SOURCE_BOX;src++){source=src;
  svc(&h,80,0,true,true,t);assert(held_after(&h,&t,12,0)&&h.limit.held[1]&&h.limit.source==src);
  svc(&h,80,TBL_F_REPORT,true,true,t);run(&h,&t,12,s);assert(s[0]==12&&s[1]==12);}
 source=7;run(&h,&t,1,NULL);assert(h.limit.source==TBL_SOURCE_NONE);   /* an unknown type is recorded as none */
 source=TBL_SOURCE_USB;
 /* Config2: BlockDis set, or no reply, at the insertion: not held until the next one. */
 memset(&h,0,sizeof h);chips_reset(20000);run(&h,&t,2,NULL);arm(&h,80,TBL_F_REPORT,t);chips[1].cfg2=0x3641;
 run(&h,&t,20,s);assert(s[0]&&!s[1]&&h.limit.why[1]==TBL_WHY_UNSAFE);chips[1].cfg2=0x3640;run(&h,&t,20,s);assert(!s[1]);
 t+=10*P;assert(held_after(&h,&t,12,1));
 /* BlockDis set during an insertion: seen at the next 5 s read, not held until the next insertion. */
 chips[1].cfg2=0x7641;run(&h,&t,11,s);assert(!h.limit.held[1]&&h.limit.why[1]==TBL_WHY_UNSAFE);chips[1].cfg2=0x7640;run(&h,&t,20,s);assert(!s[1]);t+=10*P;assert(held_after(&h,&t,12,1));
 /* Config2 that cannot be read is a failed read: not held, and the back-off applies. */
 {unsigned cr=chips[0].cfg2_reads;chips[0].fail_cfg2=-5;t+=10*P;run(&h,&t,20,s);assert(!s[0]&&s[1]&&h.limit.why[0]==TBL_WHY_NO_LEVEL&&chips[0].cfg2_reads==cr+1);chips[0].fail_cfg2=0;}
 /* A failed or out-of-range level read: not held; held again after the next good read. */
 memset(&h,0,sizeof h);chips_reset(20000);run(&h,&t,2,NULL);arm(&h,80,0,t);assert(held_after(&h,&t,12,0));
 chips[0].fail_soc=-110;run(&h,&t,10,s);assert(!h.limit.held[0]&&h.limit.why[0]==TBL_WHY_NO_LEVEL);
 /* After a failed read the next one waits 60 calls (30 s): a failing bus stalls the work queue at most once per 30 s. */
 {unsigned before=chips[0].reads;run(&h,&t,TBL_RETRY_PERIODS-2,NULL);assert(chips[0].reads==before);run(&h,&t,2,NULL);assert(chips[0].reads==before+2);}   /* Config2, then RepSOC fails */
 chips[0].fail_soc=0;assert(held_after(&h,&t,TBL_RETRY_PERIODS+1,0));
 /* A level above 100 % is a read that worked but makes no sense: not held, and read again after the normal 10 calls. */
 chips[0].soc=TBL_LEVEL_MAX+1;run(&h,&t,10,NULL);assert(!h.limit.held[0]&&h.limit.why[0]==TBL_WHY_NO_LEVEL);
 chips[0].soc=TBL_LEVEL_MAX;assert(held_after(&h,&t,12,0));
 chips[0].fail_vcell=-5;run(&h,&t,10,NULL);assert(!h.limit.held[0]&&h.limit.why[0]==TBL_WHY_NO_LEVEL);chips[0].fail_vcell=0;
 assert(held_after(&h,&t,TBL_RETRY_PERIODS+1,0));
 /* A due tick further ahead than any schedule (the clock went back) reads at once instead of waiting it out. */
 h.limit.next_read[0]=(uint32_t)t+1000000u;{unsigned before=chips[0].reads;run(&h,&t,1,NULL);assert(chips[0].reads==before+3);}
 /* The same for the back-off after a failed read: one further ahead than 30 s (the clock went back) is not waited out. */
 h.limit.retry_at[0]=h.limit.next_read[0]=(uint32_t)t+1000000u;{unsigned before=chips[0].reads;run(&h,&t,1,NULL);assert(chips[0].reads==before+3);}
 /* A level that stopped being read (the tick jumped) counts as none. */
 chips[0].soc=20000;run(&h,&t,12,NULL);assert(h.limit.held[0]);
 h.limit.level_at[0]=(uint32_t)t-(TBL_STALE_PERIODS+1)*P;h.limit.next_read[0]=(uint32_t)t+5*P;assert(!tbl_step(&h,0,t,false,source,chip_read,chips)&&h.limit.why[0]==TBL_WHY_NO_LEVEL);
 assert(!tbl_step(&h,0,t,false,source,NULL,chips)&&h.limit.why[0]==TBL_WHY_NO_LEVEL);   /* no read function: never held */
 /* The VCell floor releases a held side and keeps a side from starting a hold, judged at each read, and never more: a
    read with VCell back above the floor and the level at the stop threshold holds again, within the same insertion.
    TMG24 N1: after a release by the floor, the floor itself is not enough again: it takes the floor + 100 mV (or a new
    insertion). */
 memset(&h,0,sizeof h);chips_reset(20000);run(&h,&t,2,NULL);arm(&h,80,0,t);assert(held_after(&h,&t,12,0));
 chips[0].vcell=TBL_VCELL_FLOOR_RAW-1;run(&h,&t,10,s);assert(!h.limit.held[0]&&h.limit.why[0]==TBL_WHY_LOW_VCELL&&h.limit.held[1]);
 run(&h,&t,20,s);assert(!s[0]&&s[1]==20);
 chips[0].vcell=TBL_VCELL_FLOOR_RAW;run(&h,&t,20,s);assert(!s[0]&&h.limit.why[0]==TBL_WHY_LOW_VCELL);
 chips[0].vcell=TBL_VCELL_FLOOR_RAW+TBL_VCELL_HYST_RAW-1;run(&h,&t,20,s);assert(!s[0]&&h.limit.why[0]==TBL_WHY_LOW_VCELL);
 chips[0].vcell=TBL_VCELL_FLOOR_RAW+TBL_VCELL_HYST_RAW;assert(held_after(&h,&t,10,0)&&h.limit.why[0]==TBL_WHY_HELD&&!h.limit.floor_wait[0]);
 /* once held again, the plain floor applies: VCell at the floor keeps it held */
 chips[0].vcell=TBL_VCELL_FLOOR_RAW;run(&h,&t,20,s);assert(s[0]==20&&h.limit.held[0]);
 /* a new insertion clears the wait: released by the floor, then replugged, the floor itself holds again */
 chips[0].vcell=TBL_VCELL_FLOOR_RAW-1;run(&h,&t,10,NULL);assert(h.limit.floor_wait[0]&&!h.limit.held[0]);
 t+=4*P;chips[0].vcell=TBL_VCELL_FLOOR_RAW;assert(held_after(&h,&t,12,0)&&!h.limit.floor_wait[0]);
 /* The floor in numbers of its own, not the header's: 3.85 V is 49280 raw, and 3.95 V (50560) after a release by it. */
 memset(&h,0,sizeof h);chips_reset(20000);chips[0].vcell=49279;run(&h,&t,2,NULL);arm(&h,80,0,t);run(&h,&t,12,s);
 assert(!s[0]&&h.limit.why[0]==TBL_WHY_LOW_VCELL&&s[1]);
 chips[0].vcell=49280;assert(held_after(&h,&t,12,0));
 chips[0].vcell=49279;run(&h,&t,12,NULL);assert(!h.limit.held[0]);
 chips[0].vcell=50559;run(&h,&t,12,s);assert(!s[0]&&h.limit.why[0]==TBL_WHY_LOW_VCELL);
 chips[0].vcell=50560;assert(held_after(&h,&t,12,0));
 /* TMG24 N1, the re-check's case: a side at the stop threshold whose cell reads at or above the floor while it charges
    and under it once held. TMG20 alternated held / low_vcell at each 5 s read (119 changes in 600 s); now it is
    released once and charges on, as stock, until VCell reaches the floor + 100 mV. Never more holding than before. */
 memset(&h,0,sizeof h);chips_reset(20000);run(&h,&t,2,NULL);arm(&h,80,0,t);
 {unsigned changes=0;uint8_t was=0;
  for(unsigned i=0;i<1200;i++){chips[0].vcell=h.limit.held[0]?TBL_VCELL_FLOOR_RAW-200:TBL_VCELL_FLOOR_RAW+300;run(&h,&t,1,NULL);
   if(h.limit.held[0]!=was){changes++;was=h.limit.held[0];}}
  assert(changes==2&&!h.limit.held[0]&&h.limit.why[0]==TBL_WHY_LOW_VCELL&&h.limit.held[1]);}
 /* Released by the floor, it needs the stop threshold again (not resume) to hold. */
 chips[0].vcell=TBL_VCELL_FLOOR_RAW-1;run(&h,&t,10,NULL);assert(!h.limit.held[0]);chips[0].vcell=53000;chips[0].soc=19000;run(&h,&t,20,s);assert(!s[0]&&h.limit.why[0]==TBL_WHY_CHARGING);
 chips[0].soc=19407;assert(held_after(&h,&t,10,0));
 /* Plugged in low, armed at 80. 30 % and 3.70 V at the insertion: it charges (CHARGING, not
    LOW_VCELL) and the hold starts once a read shows the stop threshold with VCell above the floor. */
 memset(&h,0,sizeof h);chips_reset(0x1e00);for(int c=0;c<2;c++)chips[c].vcell=47360;   /* 30 %, 3.70 V */
 arm(&h,80,0,t);run(&h,&t,30,s);assert(!s[0]&&!s[1]&&h.limit.why[0]==TBL_WHY_CHARGING&&h.limit.why[1]==TBL_WHY_CHARGING);
 for(uint16_t soc=0x1e00,mv=47360;soc<19407;soc+=1000,mv+=300){for(int c=0;c<2;c++){chips[c].soc=soc;chips[c].vcell=mv;}run(&h,&t,10,s);assert(!s[0]&&!s[1]);}
 for(int c=0;c<2;c++){chips[c].soc=19407;chips[c].vcell=54000;}run(&h,&t,10,NULL);run(&h,&t,20,s);
 assert(h.limit.held[0]&&h.limit.held[1]&&s[0]==20&&s[1]==20);   /* held at 80 in the same insertion */
 /* The same with the level at the target while VCell still reads under the floor: no hold until it does not. */
 memset(&h,0,sizeof h);chips_reset(19500);for(int c=0;c<2;c++)chips[c].vcell=TBL_VCELL_FLOOR_RAW-100;
 arm(&h,80,0,t);run(&h,&t,30,s);assert(!s[0]&&h.limit.why[0]==TBL_WHY_LOW_VCELL);
 for(int c=0;c<2;c++)chips[c].vcell=TBL_VCELL_FLOOR_RAW+500;run(&h,&t,10,NULL);run(&h,&t,10,s);assert(s[0]==10&&s[1]==10);
 /* The clock reads 0, or the record is neither chip's: not held. */
 assert(!tbl_keepalive(&h,0,0,source,chip_read,chips,NULL)&&!tbl_keepalive(&h,2,t,source,chip_read,chips,NULL)&&!tbl_keepalive(NULL,0,t,source,chip_read,chips,NULL));
 /* A target the service never writes (state damage) reads as off. */
 memset(&h,0,sizeof h);chips_reset(25000);run(&h,&t,2,NULL);h.limit.target=82;run(&h,&t,20,s);assert(!s[0]&&h.limit.why[0]==TBL_WHY_OFF);
 h.limit.target=1000;run(&h,&t,20,s);assert(!s[0]);
 /* The 32-bit tick wraps every ~4.97 days: the limit keeps holding across it, and still reads every 10 calls. */
 memset(&h,0,sizeof h);chips_reset(20000);t=0xffffffffull-5*P;run(&h,&t,1,NULL);arm(&h,80,0,t);run(&h,&t,30,s);assert(s[0]>=20&&s[1]>=20&&chips[0].reads<=3*4);
 /* A back-off that would end at tick 0 is still one, also at a new insertion, which reads at once otherwise. */
 memset(&h,0,sizeof h);chips_reset(20000);t=0x100000000ull-TBL_RETRY_PERIODS*P-P;h.limit.target=80;chips[0].fail_soc=-5;run(&h,&t,1,NULL);
 {unsigned before=chips[0].reads;assert(before==2);t+=10*P;run(&h,&t,1,NULL);assert(chips[0].reads==before);}
 /* An insertion while the limit is off counts too: what the one before left behind (a level, BlockDis seen) is gone. */
 memset(&h,0,sizeof h);chips_reset(20000);t=5000000;run(&h,&t,2,NULL);arm(&h,80,0,t);chips[1].cfg2=0x3641;run(&h,&t,12,NULL);
 {TBAReply r=svc(&h,0,TBL_F_QUERY,true,true,t);
  assert(r.words[TBL_W_LEVEL_LEFT]==20000&&r.words[TBL_W_WHY_RIGHT]==TBL_WHY_UNSAFE&&r.words[TBL_W_LEVEL_RIGHT]==TBL_LEVEL_NONE);
  chips[1].cfg2=0x3640;run(&h,&t,11,NULL);
  arm(&h,0,0,t);t+=10*P;run(&h,&t,1,NULL);r=svc(&h,0,TBL_F_QUERY,true,true,t);
  assert(r.words[TBL_W_LEVEL_LEFT]==TBL_LEVEL_NONE&&r.words[TBL_W_LEVEL_RIGHT]==TBL_LEVEL_NONE);
  arm(&h,80,0,t);assert(held_after(&h,&t,2,1)&&h.limit.held[0]);}
 /* A side whose BlockDis shows up after a good level: that level is no longer reported. */
 chips[1].cfg2=0x3641;run(&h,&t,11,NULL);assert(svc(&h,0,TBL_F_QUERY,true,true,t).words[TBL_W_LEVEL_RIGHT]==TBL_LEVEL_NONE);
 /* The manual hold and the limit together: a manual hold skips whatever the limit says; when it ends, the limit decides. */
 memset(&h,0,sizeof h);chips_reset(15000);t=5000000;run(&h,&t,2,NULL);arm(&h,80,0,t);assert(!tbh_start(&h,20,t));
 run(&h,&t,19,s);assert(s[0]==19&&s[1]==19);run(&h,&t,10,s);assert(!s[0]&&!s[1]&&h.reason==TBH_END_TIMEOUT);

 /* A chip that does not answer, each failed read taking 1.0 s or 1.2 s, on the real work-queue
    timing. The pause the failed read causes must not count as a new insertion: at most one failed read per 30 s on
    that chip, and the other chip stays held. */
 for(unsigned k=0;k<2;k++){
  memset(&h,0,sizeof h);chips_reset(20000);simnow=8000000;fail_ticks=k?12000u:10000u;fails[0]=fails[1]=0;
  unsigned sk[2],ca[2];arm(&h,80,0,simnow);sim(&h,5*P,sk,ca);assert(h.limit.held[0]&&h.limit.held[1]);
  chips[0].fail_cfg2=chips[0].fail_soc=chips[0].fail_vcell=-110;fails[0]=0;
  sim(&h,121u*10000u,sk,ca);
  assert(fails[0]>=4&&fails[0]<=5&&!h.limit.held[0]&&h.limit.why[0]==TBL_WHY_NO_LEVEL);
  assert(h.limit.held[1]&&sk[1]==ca[1]);   /* the healthy side held in every call (at 20000 it holds again even after a new run) */
  /* TMG24 N2, what it fixes: with 1.0 s failed reads the healthy chip sees no new run in the 121 s (TMG20: 2 to 4). With
     1.2 s, stock's own keep-alive on the dead chip stalls 1.2 s too, after the hook, and the healthy chip still gets new
     runs (63 counted): the TMG20 limit that N2 does not fix (docs/battery-design.md). Printed, not asserted. */
  if(!k)assert(new_runs[1]==0);
  else printf("battery limit: 1.2 s stalls: %u new runs on the healthy chip in 121 s (known limit)\n",new_runs[1]);
  chips[0].fail_cfg2=chips[0].fail_soc=chips[0].fail_vcell=0;
  /* A transient failure during a manual hold: the hold goes on (the failed read's pause is not a gap in feeding). */
  sim(&h,40u*10000u,sk,ca);assert(h.limit.held[0]);
  {unsigned f0=fails[0];assert(!tbh_start(&h,40,simnow));chips[0].fail_soc=-110;sim(&h,12*P,sk,ca);chips[0].fail_soc=0;
   assert(h.end&&h.reason==TBH_END_NONE&&fails[0]==f0+1);}   /* one read fell due in 6 s and failed; the hold goes on */
  /* A real unplug still ends it: no keep-alive for more than 1.5 s. */
  simnow+=4*P;sim(&h,P,sk,ca);assert(!h.end&&h.reason==TBH_END_UNPLUG);
 }
 /* TMG24 N2, directly: the healthy chip fed at T; the failing chip's work, queued just ahead of it, spends 1.2 s on a
    failed read; the healthy chip's call then comes 1.6 s after its last one. It is not a new insertion (its held state
    and a manual hold on it go on), while a chip that was not fed within the gap keeps its own pause. */
 memset(&h,0,sizeof h);chips_reset(20000);simnow=9000000;fail_ticks=12000u;
 {unsigned sk[2],ca[2];arm(&h,80,0,simnow);sim(&h,5*P,sk,ca);assert(h.limit.held[0]&&h.limit.held[1]);
  uint64_t t1=simnow+P;assert(tbl_keepalive(&h,1,t1,source,slow_read,chips,simclock));   /* chip 1 fed at T */
  assert(!tbh_start(&h,40,t1));
  chips[0].fail_soc=-110;h.limit.next_read[0]=0;simnow=t1+2500;
  (void)tbl_keepalive(&h,0,simnow,source,slow_read,chips,simclock);chips[0].fail_soc=0;   /* the failed read: 1.2 s */
  assert(simnow-t1>=14000u);
  simnow+=2000;assert(simnow-t1>GAP_TICKS_TEST);
  assert(tbl_keepalive(&h,1,simnow,source,slow_read,chips,simclock)&&h.limit.held[1]&&h.end&&h.reason==TBH_END_NONE);
  /* a chip unplugged before the read keeps its pause: chip 1 not fed for 2 s, then chip 0 reads, then chip 1 is back */
  tbh_end(&h,TBH_END_PHONE);uint64_t t2=simnow;simnow+=2*10000u+1;h.limit.next_read[0]=0;
  (void)tbl_keepalive(&h,0,simnow,source,slow_read,chips,simclock);
  assert(h.last[1]==(uint32_t)t2);
  bool fresh=false;(void)tbh_step(&h,1,simnow+10,&fresh);assert(fresh);}

 /* A read that took longer than a level lasts (10 s) is a pause in feeding: the last call stays where it was. */
 memset(&h,0,sizeof h);chips_reset(20000);simnow=10000000;fail_ticks=TBL_STALE_PERIODS*P+1u;
 {unsigned sk[2],ca[2];arm(&h,80,0,simnow);sim(&h,5*P,sk,ca);simnow+=P;uint64_t at=simnow;chips[0].fail_soc=-110;h.limit.next_read[0]=0;
  (void)tbl_keepalive(&h,0,at,source,slow_read,chips,simclock);assert(simnow>at+TBL_STALE_PERIODS*P&&h.last[0]==(uint32_t)at);}

 /* The status reply's level byte: 100 only while both sides are held and fed, the report is on, and no full charge is
    asked for; otherwise the real level. */
 memset(&h,0,sizeof h);chips_reset(20000);t=6000000;run(&h,&t,2,NULL);
 assert(tbl_report_level(&h,t,81)==81);                                   /* off */
 arm(&h,80,TBL_F_REPORT,t);run(&h,&t,12,NULL);assert(tbl_report_level(&h,t,82)==100);
 assert(tbl_report_level(NULL,t,82)==82&&tbl_report_level(&h,0,82)==82);
 chips[1].soc=19000;t+=10*P;run(&h,&t,12,NULL);assert(h.limit.held[0]&&!h.limit.held[1]&&tbl_report_level(&h,t,79)==79);   /* one side charging */
 chips[1].soc=20000;run(&h,&t,12,NULL);assert(tbl_report_level(&h,t,82)==100);
 assert(tbl_report_level(&h,t+TBH_GAP_PERIODS*P+P,82)==82);              /* not fed: stale held flags never count */
 svc(&h,80,0,true,true,t);assert(tbl_report_level(&h,t,82)==82&&h.limit.held[0]&&h.limit.held[1]);   /* report off: still held */
 svc(&h,80,TBL_F_REPORT|TBL_F_FULL_SET,true,true,t);assert(tbl_report_level(&h,t,82)==82);   /* asked for, not yet taken up */
 run(&h,&t,2,NULL);assert(tbl_report_level(&h,t,82)==82);
 svc(&h,80,TBL_F_REPORT|TBL_F_FULL_CLEAR,true,true,t);run(&h,&t,12,NULL);assert(tbl_report_level(&h,t,82)==100);
 /* tbl_report (the RX thread at each status request) answers the same and records when and what; nothing else changes. */
 {TBHold before=h;assert(tbl_report(&h,t,82)==100&&h.limit.report_at==(uint32_t)t&&h.limit.report_byte==100);
  h.limit.report_at=before.limit.report_at;h.limit.report_byte=before.limit.report_byte;assert(!memcmp(&before,&h,sizeof h));}
 assert(tbl_report(NULL,t,82)==82);
 tbl_disarm(&h);assert(tbl_report_level(&h,t,82)==82&&tbl_report(&h,t,82)==82&&h.limit.report_byte==82);run(&h,&t,1,s);assert(!s[0]&&!s[1]);
 assert(tbl_report(&h,0x100000000ull,82)==82&&h.limit.report_at==1);   /* a tick whose low word is 0 still counts as asked */

 /* The service: status words, the gate (turns the limit off), missing state, UNSAFE, bad commands. */
 memset(&h,0,sizeof h);chips_reset(20000);t=7000000;
 {TBAReply r=svc(&h,80,TBL_F_REPORT,true,true,t);assert(r.result==TBA_R_OK&&r.words[TBL_W_TARGET]==80&&r.words[TBL_W_FLAGS]==1&&!(r.words[TBL_W_HELD]&0xff));
  assert(r.words[TBL_W_LEVEL_LEFT]==TBL_LEVEL_NONE&&r.words[TBL_W_WHY_LEFT]==TBL_WHY_NO_SOURCE&&r.words[TBL_W_SOURCE]==(TBL_SOURCE_NONE|TBL_ANSWER_NONE<<8));
  assert(r.words[TBL_W_HELD]>>8==TBL_ASKED_NEVER&&r.words[TBL_W_SOURCE]>>8==TBL_ANSWER_NONE);
  run(&h,&t,12,NULL);r=svc(&h,80,TBL_F_REPORT,true,true,t);
  assert((r.words[TBL_W_HELD]&0xff)==7&&r.words[TBL_W_LEVEL_LEFT]==20000&&r.words[TBL_W_WHY_RIGHT]==TBL_WHY_HELD&&(r.words[TBL_W_SOURCE]&0xff)==TBL_SOURCE_USB);
  /* The last status request: its age in seconds and the byte answered. */
  tbl_report(&h,t,83);t+=7*10000u;run(&h,&t,1,NULL);r=svc(&h,80,TBL_F_REPORT,true,true,t);
  assert(r.words[TBL_W_HELD]>>8==7&&r.words[TBL_W_SOURCE]==(TBL_SOURCE_USB|100u<<8));
  h.limit.report_at=(uint32_t)t-300u*10000u;r=svc(&h,80,TBL_F_REPORT,true,true,t);assert(r.words[TBL_W_HELD]>>8==TBL_ASKED_LONG);
  h.limit.report_at=(uint32_t)t-12u*10000u;h.limit.report_byte=64;
  /* QUERY: the same words, nothing changes (not the target, not the report flag, not a full charge). */
  {TBHold before=h;TBQCommand q={.request=1,.op=TBQ_OP_LIMIT,.flags=TBL_F_QUERY};TBAReply qr;tbl_service(&q,true,false,&h,t,&qr);
   assert(qr.result==TBA_R_OK&&qr.valid==TBL_VALID&&qr.words[TBL_W_TARGET]==80&&qr.words[TBL_W_FLAGS]==1&&qr.words[TBL_W_HELD]==(7|12u<<8)&&qr.words[TBL_W_SOURCE]==(TBL_SOURCE_USB|64u<<8));
   assert(!memcmp(&before,&h,sizeof h));
   q.target=80;tbl_service(&q,true,true,&h,t,&qr);assert(qr.result==TBA_R_INVALID&&!memcmp(&before,&h,sizeof h));
   q.target=0;q.flags=TBL_F_QUERY|TBL_F_FULL_SET;tbl_service(&q,true,true,&h,t,&qr);assert(qr.result==TBA_R_INVALID&&!memcmp(&before,&h,sizeof h));
   q.flags=TBL_F_QUERY;tbl_service(&q,false,true,&h,t,&qr);assert(qr.result==TBA_R_BLOCKED&&!h.limit.target);arm(&h,80,TBL_F_REPORT,t);}
  r=svc(&h,80,TBL_F_REPORT,false,true,t);assert(r.result==TBA_R_BLOCKED&&!r.valid&&!h.limit.target);run(&h,&t,1,s);assert(!s[0]&&!s[1]);
  assert(svc(NULL,80,0,true,true,t).result==TBA_R_BLOCKED);
  arm(&h,80,0,t);r=svc(&h,75,TBL_F_REPORT,true,false,t);assert(r.result==TBA_R_UNSAFE&&!r.valid&&h.limit.target==80&&!h.limit.report_on);
  r=svc(&h,0,0,true,false,t);assert(r.result==TBA_R_OK&&!h.limit.target&&r.words[TBL_W_WHY_LEFT]==TBL_WHY_OFF);   /* off needs no Config2 */
  TBQCommand q={.request=1,.op=TBQ_OP_LIMIT,.target=82};tbl_service(&q,true,true,&h,t,&r);assert(r.result==TBA_R_INVALID&&!h.limit.target);
  q=(TBQCommand){.request=1,.op=TBQ_OP_LIMIT,.target=80,.flags=TBL_F_FULL_SET|TBL_F_FULL_CLEAR};tbl_service(&q,true,true,&h,t,&r);assert(r.result==TBA_R_INVALID&&!h.limit.target&&!h.limit.fo_req);
  q=(TBQCommand){.request=1,.op=TBQ_OP_HOLD,.periods=20};tbl_service(&q,true,true,&h,t,&r);assert(r.result==TBA_R_INVALID);}
 puts("battery limit PASS: thresholds of every target against the display formula, LIMIT records, hysteresis, each side on its own, insertion, full charge once, the charger type deciding nothing, Config2 at every read, failed and out-of-range reads, VCell floor at each read (plugged in at 30 % / 3.70 V and charged through the target), a 1.0 s and 1.2 s failed read on the real work-queue timing, clock, damaged target, wrap, manual hold together, the status reply's level byte and its record, QUERY, service and gate");
 return 0;
}
