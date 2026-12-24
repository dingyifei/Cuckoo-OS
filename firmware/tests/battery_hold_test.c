/* Host test for the charge hold (src/battery-v1/battery_hold.c) and its records in the shared codec: HOLD / RELEASE
 * commands and hold replies, then every way a hold ends (timeout, unplug gap, phone, gate, clock, unknown record,
 * restart), the 10 minute cap, both chips, wraparound of the 32-bit tick, that nothing ever extends a hold, and the
 * Config2 refusal (UNSAFE: BlockDis set or Config2 not read).
 * Pure code: linked with no stock symbol. Ticks are 100 us; one keep-alive period is TBH_PERIOD_TICKS (500 ms). */
#include "battery-v1/battery_hold.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#define P TBH_PERIOD_TICKS
#define CAP_TEST (TBH_CAP_PERIODS*TBH_PERIOD_TICKS+1u)
static void crc_fix(uint8_t *raw){uint32_t c=tba_crc(raw,28);for(unsigned i=0;i<4;i++)raw[28+i]=(uint8_t)(c>>(8*i));}
/* Feeds both chips every period from t for n periods; returns how many keep-alives were skipped. */
static unsigned run(TBHold *h,uint64_t *t,unsigned n){unsigned s=0;for(unsigned i=0;i<n;i++){*t+=P;s+=tbh_skip(h,0,*t);s+=tbh_skip(h,1,*t+7);}return s;}
static TBAReply svc_safe(TBHold *h,uint8_t op,uint16_t periods,bool allowed,bool safe,uint64_t now){
 TBQCommand q={.request=0x4242,.op=op,.periods=periods};TBAReply r;tbh_service(&q,allowed,safe,h,now,&r);
 uint8_t raw[32];TBAReply e;tba_encode(raw,&r);assert(tba_decode(raw,32,&e)&&!memcmp(&e,&r,sizeof r));   /* every reply is valid on the wire */
 return r;
}
static TBAReply svc(TBHold *h,uint8_t op,uint16_t periods,bool allowed,uint64_t now){return svc_safe(h,op,periods,allowed,true,now);}
int main(void){
 assert(P==0x1388u&&TBH_CAP_PERIODS==1200u&&TBH_GAP_PERIODS==3u);
 /* Commands. */
 uint8_t raw[32];TBQCommand d;
 {TBQCommand q={.request=0x10001,.op=TBQ_OP_HOLD,.periods=20};tbq_encode(raw,&q);assert(raw[5]==2&&raw[12]==20&&raw[13]==0);
  assert(tbq_decode(raw,32,&d)&&d.op==TBQ_OP_HOLD&&d.periods==20&&!d.chip&&!d.page);
  uint8_t b[32];
  memcpy(b,raw,32);b[12]=0;crc_fix(b);assert(!tbq_decode(b,32,&d));                  /* no duration */
  memcpy(b,raw,32);b[12]=1200&0xff;b[13]=1200>>8;crc_fix(b);assert(tbq_decode(b,32,&d)&&d.periods==1200);
  memcpy(b,raw,32);b[12]=1201&0xff;b[13]=1201>>8;crc_fix(b);assert(!tbq_decode(b,32,&d));   /* over the cap */
  memcpy(b,raw,32);b[6]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));                    /* a hold names no chip */
  memcpy(b,raw,32);b[7]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));
  memcpy(b,raw,32);b[14]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));
  memcpy(b,raw,32);b[5]=5;crc_fix(b);assert(!tbq_decode(b,32,&d));                    /* no op 5 */
  memcpy(b,raw,32);b[5]=TBQ_OP_LIMIT;crc_fix(b);assert(!tbq_decode(b,32,&d));}         /* a HOLD's bytes are no LIMIT (target 20) */
 {TBQCommand q={.request=3,.op=TBQ_OP_RELEASE};tbq_encode(raw,&q);assert(tbq_decode(raw,32,&d)&&d.op==TBQ_OP_RELEASE);
  uint8_t b[32];memcpy(b,raw,32);b[12]=5;crc_fix(b);assert(!tbq_decode(b,32,&d));
  for(unsigned i=6;i<8;i++){memcpy(b,raw,32);b[i]=1;crc_fix(b);assert(!tbq_decode(b,32,&d));}}   /* a RELEASE names no chip and no page */
 /* Hold replies: all six words or none; sane values only. */
 {TBAReply e,r={.request=1,.result=TBA_R_OK,.op=TBQ_OP_HOLD,.valid=TBH_VALID,.words={1,20,0,0,0,TBH_CAP_PERIODS}};
  tba_encode(raw,&r);assert(raw[11]==2&&tba_decode(raw,32,&e)&&e.op==TBQ_OP_HOLD&&e.words[TBH_W_LEFT_PERIODS]==20);
  TBAReply x=r;x.valid=0x1f;x.words[5]=0;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBH_W_ACTIVE]=2;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBH_W_REASON]=TBH_END_LAST+1;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBH_W_CAP]=600;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.words[TBH_W_ACTIVE]=0;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));          /* time left with no hold */
  x=r;x.chip=1;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=(TBAReply){.request=1,.result=TBA_R_BLOCKED,.op=TBQ_OP_RELEASE};tba_encode(raw,&x);assert(tba_decode(raw,32,&e)&&!e.valid);
  x.op=1;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  /* UNSAFE answers only a HOLD, with no value. */
  x=(TBAReply){.request=1,.result=TBA_R_UNSAFE,.op=TBQ_OP_HOLD};tba_encode(raw,&x);assert(tba_decode(raw,32,&e)&&e.result==TBA_R_UNSAFE&&!e.valid);
  x.op=TBQ_OP_RELEASE;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x.op=0;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));
  x=r;x.result=TBA_R_UNSAFE;tba_encode(raw,&x);assert(!tba_decode(raw,32,&e));}

 TBHold h;uint64_t t=1000000;
 /* No hold: never skips, whatever the chips and the clock do. */
 memset(&h,0,sizeof h);assert(run(&h,&t,10)==0&&!tbh_skip(&h,0,0)&&!tbh_skip(&h,5,t));
 /* A 20-period hold skips both chips for 20 periods, then stock feeds again by itself (timeout). */
 memset(&h,0,sizeof h);run(&h,&t,2);
 {TBAReply r=svc(&h,TBQ_OP_HOLD,20,true,t);assert(r.result==TBA_R_OK&&r.words[TBH_W_ACTIVE]==1&&r.words[TBH_W_LEFT_PERIODS]==20);}
 {unsigned s=run(&h,&t,19);assert(s==38&&h.skips[0]==19&&h.skips[1]==19);
  t+=P;assert(!tbh_skip(&h,0,t)&&h.reason==TBH_END_TIMEOUT&&!h.end&&!tbh_skip(&h,1,t));
  assert(run(&h,&t,50)==0);
  TBAReply r=svc(&h,TBQ_OP_RELEASE,0,true,t);assert(r.result==TBA_R_OK&&!r.words[TBH_W_ACTIVE]&&r.words[TBH_W_REASON]==TBH_END_TIMEOUT&&r.words[TBH_W_SKIPS_LEFT]==19);}
 /* Unplug: stock stops calling for at least the 1.2 s confirm; the first call after a gap over 3 periods ends the hold. */
 memset(&h,0,sizeof h);run(&h,&t,2);assert(!tbh_start(&h,600,t));assert(run(&h,&t,4)==8);
 t+=TBH_GAP_PERIODS*P+1;assert(!tbh_skip(&h,0,t)&&h.reason==TBH_END_UNPLUG&&!h.end);assert(run(&h,&t,10)==0);
 /* A gap of exactly 3 periods (a slow queue) still holds; one tick more does not. */
 memset(&h,0,sizeof h);run(&h,&t,2);assert(!tbh_start(&h,600,t));t+=TBH_GAP_PERIODS*P;assert(tbh_skip(&h,0,t));
 /* A hold asked for while unplugged (no recent call) ends at the first call after the next insertion. */
 memset(&h,0,sizeof h);assert(!tbh_start(&h,600,t));t+=P;assert(!tbh_skip(&h,0,t)&&h.reason==TBH_END_UNPLUG);
 memset(&h,0,sizeof h);run(&h,&t,2);t+=100*P;assert(!tbh_start(&h,600,t));t+=P;assert(!tbh_skip(&h,1,t)&&h.reason==TBH_END_UNPLUG);
 /* Phone RELEASE, and the gate: a refused phone ends the hold and gets BLOCKED. */
 memset(&h,0,sizeof h);run(&h,&t,2);assert(svc(&h,TBQ_OP_HOLD,1200,true,t).words[TBH_W_LEFT_PERIODS]==1199);   /* one period short of the cap */
 {TBAReply r=svc(&h,TBQ_OP_RELEASE,0,true,t+P);assert(r.result==TBA_R_OK&&!r.words[TBH_W_ACTIVE]&&!r.words[TBH_W_LEFT_PERIODS]&&r.words[TBH_W_REASON]==TBH_END_PHONE);
  t+=P;assert(!tbh_skip(&h,0,t));}
 memset(&h,0,sizeof h);run(&h,&t,2);svc(&h,TBQ_OP_HOLD,100,true,t);
 {TBAReply r=svc(&h,TBQ_OP_HOLD,100,false,t);assert(r.result==TBA_R_BLOCKED&&!r.valid&&!h.end&&h.reason==TBH_END_GATE);
  r=svc(&h,TBQ_OP_RELEASE,0,false,t);assert(r.result==TBA_R_BLOCKED);}
 /* No hold state (the lock not started): BLOCKED, nothing to end. */
 {TBAReply r=svc(NULL,TBQ_OP_HOLD,20,true,t);assert(r.result==TBA_R_BLOCKED);assert(!tbh_skip(NULL,0,t));tbh_end(NULL,1);}
 /* The clock: 0 refuses a start and ends a running hold; a deadline further away than the cap (the clock went back)
    ends it too. */
 memset(&h,0,sizeof h);run(&h,&t,2);assert(tbh_start(&h,20,0)==-1&&!h.end);
 assert(svc(&h,TBQ_OP_HOLD,20,true,0).result==TBA_R_INVALID);
 assert(!tbh_start(&h,20,t));assert(!tbh_skip(&h,0,0)&&h.reason==TBH_END_CLOCK);
 memset(&h,0,sizeof h);run(&h,&t,2);assert(!tbh_start(&h,1200,t));
 {uint64_t back=t-2*P;h.last[0]=(uint32_t)(back-P);assert(!tbh_skip(&h,0,back)&&h.reason==TBH_END_CLOCK);}
 /* A record that is neither chip's ends the hold. */
 memset(&h,0,sizeof h);run(&h,&t,2);assert(!tbh_start(&h,20,t));t+=P;assert(!tbh_skip(&h,-1,t)&&h.reason==TBH_END_RECORD);
 /* The cap and bad durations: the service refuses more than 1200 periods (the decoder already does). */
 memset(&h,0,sizeof h);assert(tbh_start(&h,0,t)==-1&&tbh_start(&h,1201,t)==-1&&tbh_start(NULL,20,t)==-1);
 assert(svc(&h,TBQ_OP_HOLD,1201,true,t).result==TBA_R_INVALID&&!h.end);
 /* Nothing extends a hold beyond its deadline: a 1200-period hold ends after at most 1200 periods of feeding. */
 memset(&h,0,sizeof h);run(&h,&t,2);assert(!tbh_start(&h,1200,t));assert(run(&h,&t,1300)==2*1198&&h.reason==TBH_END_TIMEOUT);
 /* The start race: the work queue reads its tick, the UI thread starts a 10-minute hold with a slightly later tick,
    then the work queue loads the new deadline. The deadline is one period short of the cap, so that call still holds
    instead of ending the fresh hold with a clock fault. */
 memset(&h,0,sizeof h);run(&h,&t,2);t+=P;assert(!tbh_start(&h,1200,t+50)&&tbh_skip(&h,0,t)&&tbh_skip(&h,1,t)&&h.end);
 /* The Config2 refusal: BlockDis set, or the word not read, on either chip: UNSAFE and nothing starts or changes. */
 assert(tbh_config2_safe(0,0)&&tbh_config2_safe(0,0xfffe)&&!tbh_config2_safe(0,1)&&!tbh_config2_safe(0,0x0081)&&!tbh_config2_safe(-5,0)&&!tbh_config2_safe(-108,0));
 memset(&h,0,sizeof h);run(&h,&t,2);
 {TBAReply r=svc_safe(&h,TBQ_OP_HOLD,20,true,false,t);assert(r.result==TBA_R_UNSAFE&&!r.valid&&!h.end&&!h.budget&&h.reason==TBH_END_NONE&&run(&h,&t,5)==0);
  /* The gate and missing state come first (BLOCKED); RELEASE ignores the Config2 answer. */
  assert(svc_safe(&h,TBQ_OP_HOLD,20,false,false,t).result==TBA_R_BLOCKED&&svc_safe(NULL,TBQ_OP_HOLD,20,true,false,t).result==TBA_R_BLOCKED);
  assert(!tbh_start(&h,20,t));r=svc_safe(&h,TBQ_OP_RELEASE,0,true,false,t);assert(r.result==TBA_R_OK&&r.words[TBH_W_REASON]==TBH_END_PHONE);
  /* UNSAFE while a hold runs changes nothing (a running hold passed the check when it started). */
  assert(!tbh_start(&h,20,t));uint32_t end=h.end;r=svc_safe(&h,TBQ_OP_HOLD,20,true,false,t);assert(r.result==TBA_R_UNSAFE&&h.end==end);tbh_end(&h,TBH_END_PHONE);}
 /* The 32-bit tick wraps every ~4.97 days: a hold across the wrap still lasts its 20 periods. */
 memset(&h,0,sizeof h);t=0xffffffffull-5*P;run(&h,&t,1);assert(!tbh_start(&h,20,t));assert(run(&h,&t,30)==2*19&&h.reason==TBH_END_TIMEOUT);
 /* A keep-alive at a tick whose low word is 0 is still a call seen: the next one is no new run and the hold goes on. */
 memset(&h,0,sizeof h);t=0x100000000ull-2*P;assert(!tbh_skip(&h,0,t)&&!tbh_start(&h,20,t));
 for(unsigned i=0;i<4;i++){t+=P;assert(tbh_skip(&h,0,t));}
 /* Either side with its 10 minutes used up refuses a new hold, not only the left one. */
 for(unsigned c=0;c<2;c++){memset(&h,0,sizeof h);h.spent[c]=TBH_CAP_PERIODS;assert(tbh_start(&h,20,t)==-2&&!h.end);}
 /* The cap is total: a HOLD while one runs is refused and changes nothing, so resending cannot stretch a hold. After
    it ends (or a RELEASE) a new hold starts afresh. */
 memset(&h,0,sizeof h);t=5000000;run(&h,&t,2);assert(!tbh_start(&h,1200,t));run(&h,&t,5);
 {uint32_t end=h.end;assert(tbh_start(&h,1200,t)==-2&&h.end==end&&h.skips[0]==5&&h.budget==1200);
  TBAReply r=svc(&h,TBQ_OP_HOLD,1200,true,t);assert(r.result==TBA_R_BLOCKED&&h.end==end);
  /* A phone resending every 2 s for an hour: the first hold times out at 1200 periods, the resends after it start new
     holds, and the per-insertion total stops every one of them; each chip is skipped 1200 times in all, never more. */
  unsigned total=10;for(unsigned i=0;i<1800;i++){total+=run(&h,&t,4);svc(&h,TBQ_OP_HOLD,1200,true,t);}
  assert(total==2*1200&&h.spent[0]==1200&&h.spent[1]==1200&&!tbh_active(&h,t)&&run(&h,&t,10)==0);
  assert(tbh_start(&h,20,t)==-2&&svc(&h,TBQ_OP_HOLD,20,true,t).result==TBA_R_BLOCKED);}   /* used up until the next insertion */
 /* An unplug (a pause in feeding of more than 3 periods) starts a new insertion with a new total. */
 t+=10*P;assert(!tbh_skip(&h,0,t)&&!tbh_skip(&h,1,t)&&!h.spent[0]&&!h.spent[1]);
 assert(!tbh_start(&h,10,t)&&!h.skips[0]&&h.reason==TBH_END_NONE&&run(&h,&t,20)==2*9);
 /* The per-chip budget is a second cap: with a tick that runs at a tenth of its speed (the deadline alone would allow
    ten times as many calls) a chip is still skipped at most `periods` times. */
 memset(&h,0,sizeof h);run(&h,&t,2);assert(!tbh_start(&h,20,t));
 {unsigned s=0;for(unsigned i=0;i<100;i++){t+=P/10;s+=tbh_skip(&h,0,t);s+=tbh_skip(&h,1,t+1);}
  assert(s==40&&h.skips[0]==20&&h.skips[1]==20&&!h.end&&h.reason==TBH_END_TIMEOUT);}
 /* A bad budget (state not written by tbh_start) never holds. */
 memset(&h,0,sizeof h);run(&h,&t,2);assert(!tbh_start(&h,20,t));h.budget=0;t+=P;assert(!tbh_skip(&h,0,t)&&!h.end);
 memset(&h,0,sizeof h);run(&h,&t,2);assert(!tbh_start(&h,20,t));h.budget=5000;t+=P;assert(!tbh_skip(&h,0,t)&&!h.end);
 /* Stale state after a restart: a TBHold that kept a deadline and last-call ticks from an earlier run while the tick
    started again from a small value. Every combination ends the hold at the first keep-alive, and stock feeds. */
 {const uint64_t before[]={5000000,0xfffff000ull,0x7fffffffull,123456789};const uint64_t after[]={1,P,100*P,0x7ffffull};
  /* These 16 end through the gap rule: the last-call ticks are stale too. */
  for(unsigned i=0;i<4;i++)for(unsigned j=0;j<4;j++){
   memset(&h,0,sizeof h);uint64_t old=before[i];run(&h,&old,2);assert(!tbh_start(&h,1200,old));   /* left running at the "reset" */
   uint64_t now=after[j];bool skipped=tbh_skip(&h,0,now)||tbh_skip(&h,1,now);
   assert(!skipped&&!h.end&&!tbh_active(&h,now));
   assert(run(&h,&now,5)==0);
  }
  /* The same with only the deadline left over (no last-call ticks), and with a deadline far in the future. */
  memset(&h,0,sizeof h);h.end=0x80000000u;h.budget=1200;assert(!tbh_skip(&h,0,1000)&&!h.end);
  memset(&h,0,sizeof h);h.end=1000+CAP_TEST;h.budget=1200;h.last[0]=1000-P;assert(!tbh_skip(&h,0,1000)&&!h.end&&h.reason==TBH_END_CLOCK);
  /* Through the deadline bound with recent last-call ticks (so the gap rule does not fire): a deadline already passed
     ends as a timeout, one further away than the cap as a clock fault. */
  {const uint32_t now=3000000;const uint32_t ends[]={now-P,now-1,now,now+CAP_TEST,now+0x80000000u,now-0x7fffffffu};
   for(unsigned i=0;i<6;i++){memset(&h,0,sizeof h);h.end=ends[i];h.budget=1200;h.last[0]=h.last[1]=now-P;
    assert(!tbh_skip(&h,0,now)&&!h.end&&h.spent[0]==0);
    assert(h.reason==((int32_t)(ends[i]-now)<=0?TBH_END_TIMEOUT:TBH_END_CLOCK));}}
  /* A stale deadline inside (0, cap] with recent last-call ticks is the one case that holds, and only until that
     deadline: here 10 periods, so 9 skips per chip, then stock feeds. */
  {uint64_t now=3000000;memset(&h,0,sizeof h);h.end=(uint32_t)now+10*P;h.budget=1200;h.last[0]=h.last[1]=(uint32_t)now;
   assert(run(&h,&now,20)==2*9&&!h.end&&h.reason==TBH_END_TIMEOUT);}}
 /* Restart: a zeroed TBHold (the lock state after boot) holds nothing. */
 memset(&h,0,sizeof h);assert(!h.end&&run(&h,&t,5)==0);
 /* Commands the hold service does not take. */
 {TBQCommand q={.request=1,.op=TBQ_OP_READ_PAGE};TBAReply r;tbh_service(&q,true,true,&h,t,&r);assert(r.result==TBA_R_INVALID);
  q.op=TBQ_OP_HOLD;q.periods=5;q.chip=1;tbh_service(&q,true,true,&h,t,&r);assert(r.result==TBA_R_INVALID&&!h.end);}
 /* Not asserted here: that the work-queue side stores only 0 to `end`. That is a property of the compiled code (only
    tbh_end and tbh_start store to it, and tbh_start runs on the UI thread); it was read in the
    built tbh_skip. */
 puts("battery hold PASS: HOLD/RELEASE records, timeout, unplug gap, phone, gate, clock, unknown record, total cap, per-chip budget, wrap, stale state after a restart (gap rule and deadline bound), start race, Config2 refusal");
 return 0;
}
