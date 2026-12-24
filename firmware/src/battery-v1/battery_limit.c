#include "battery_limit.h"
#include <string.h>
#define PERIOD TBH_PERIOD_TICKS
#define GAP_TICKS (TBH_GAP_PERIODS*TBH_PERIOD_TICKS)
uint16_t tbl_stop_raw(unsigned t){return (uint16_t)(((t-1u)*0x5f00u+98u)/99u);}   /* ceil((t - 1) x 0x5f00 / 99) */
uint16_t tbl_resume_raw(unsigned t){return tbl_stop_raw(t-TBL_TARGET_STEP);}
static unsigned target_of(const TBLimit *l){uint32_t t=l->target;return t<=TBL_TARGET_MAX&&tbl_target_valid(t)?t:0;}
/* The chip was fed within the gap: its held flag describes now, not a run that already ended. A last call up to a gap
 * after `now` also counts: another thread read its tick just before the work queue stored a newer one. */
static bool fed(const TBHold *h,int c,uint64_t now){uint32_t last=h->last[c];return last&&now&&(uint32_t)now-last+GAP_TICKS<=2u*GAP_TICKS;}
static bool not_held(TBLimit *l,int c,uint8_t why){l->held[c]=0;l->why[c]=why;return false;}
/* One read through the stock path, counted (tbl_keepalive moves the chip's last-call tick past the reads it made). */
static int rd(TBLimit *l,TBARead read,void *ctx,int c,uint16_t reg,uint16_t *out){l->reads++;return read(ctx,(unsigned)c,reg,out);}
bool tbl_step(TBHold *h,int c,uint64_t now64,bool fresh,unsigned source,TBARead read,void *ctx){
 if(!h||(c!=0&&c!=1))return false;
 TBLimit *l=&h->limit;
 uint32_t now=(uint32_t)now64?(uint32_t)now64:1u;
 /* A full-charge request (or a cancel) from the phone is taken up once per chip. */
 uint32_t req=l->fo_req;
 if(req!=l->fo_seen[c]){l->fo_seen[c]=req;l->fo_active[c]=(uint8_t)(req&1u);l->fo_ran[c]=0;}
 if(fresh){
  /* A new insertion: judged afresh against the stop threshold, read at once. retry_at is kept. */
  l->held[c]=0;l->next_read[c]=0;l->level_ok[c]=0;l->sticky[c]=0;l->floor_wait[c]=0;
  if(l->fo_active[c]&&l->fo_ran[c]){l->fo_active[c]=0;l->fo_ran[c]=0;}   /* the insertion it was asked for has ended */
 }
 if(l->fo_active[c])l->fo_ran[c]=1;
 l->source=(uint8_t)(source<=TBL_SOURCE_BOX?source:TBL_SOURCE_NONE);
 if(!now64)return not_held(l,c,TBL_WHY_NO_LEVEL);
 unsigned target=target_of(l);
 if(!target)return not_held(l,c,TBL_WHY_OFF);
 if(l->fo_active[c])return not_held(l,c,TBL_WHY_FULL_ONCE);
 if(!read)return not_held(l,c,TBL_WHY_NO_LEVEL);
 if(l->sticky[c])return not_held(l,c,l->sticky[c]);
 /* After a failed read none is made until retry_at (unless it lies further ahead than a back-off can: the clock
    stepped). Otherwise due: never read this insertion, the time has come, or the due tick lies further ahead than any
    schedule puts it (the clock went back). */
 uint32_t retry=l->retry_at[c],next=l->next_read[c];
 bool waiting=retry&&(int32_t)(now-retry)<0&&retry-now<=TBL_RETRY_PERIODS*PERIOD;
 if(!waiting&&(!next||(int32_t)(now-next)>=0||next-now>TBL_RETRY_PERIODS*PERIOD)){
  /* Config2, RepSOC and VCell, in that order, stopping at the first failure. */
  uint16_t cfg=0,soc=0,mv=0;int rc=rd(l,read,ctx,c,TBH_CONFIG2,&cfg);
  if(rc==0&&!tbh_config2_safe(0,cfg)){l->sticky[c]=TBL_WHY_UNSAFE;l->level_ok[c]=0;l->retry_at[c]=0;return not_held(l,c,TBL_WHY_UNSAFE);}
  if(rc==0)rc=rd(l,read,ctx,c,TBL_REG_REPSOC,&soc);
  if(rc==0&&soc<=TBL_LEVEL_MAX)rc=rd(l,read,ctx,c,TBL_REG_VCELL,&mv);
  bool ok=rc==0&&soc<=TBL_LEVEL_MAX;
  l->level_ok[c]=ok;
  if(ok){l->level[c]=soc;l->vcell[c]=mv;l->level_at[c]=now;}
  if(rc==0){l->retry_at[c]=0;next=now+TBL_READ_PERIODS*PERIOD;}
  else{next=now+TBL_RETRY_PERIODS*PERIOD;if(!next)next=1u;l->retry_at[c]=next;}
  l->next_read[c]=next?next:1u;
 }
 if(!l->level_ok[c]||now-l->level_at[c]>TBL_STALE_PERIODS*PERIOD)return not_held(l,c,TBL_WHY_NO_LEVEL);
 uint16_t level=l->level[c];
 bool held=l->held[c]?level>=tbl_resume_raw(target):level>=tbl_stop_raw(target);
 /* The VCell floor, judged at the last read: it releases a held side and keeps a side from starting a hold, never
    more. Once a read shows the level at the stop threshold with VCell at or above the floor, the hold starts.
    After a release by the floor, a new hold on this side in this insertion also needs VCell at the floor
    + 100 mV (charging raises it there; a held cell that rests under the floor would else alternate at each read).
    The hysteresis can only keep a side charging, as stock does: it never holds more. */
 uint32_t floor=TBL_VCELL_FLOOR_RAW;
 if(l->floor_wait[c]&&!l->held[c]){if(l->vcell[c]>=TBL_VCELL_FLOOR_RAW+TBL_VCELL_HYST_RAW)l->floor_wait[c]=0;else floor+=TBL_VCELL_HYST_RAW;}
 if(held&&l->vcell[c]<floor){if(l->held[c])l->floor_wait[c]=1;return not_held(l,c,TBL_WHY_LOW_VCELL);}
 l->held[c]=held;l->why[c]=held?TBL_WHY_HELD:TBL_WHY_CHARGING;
 return held;
}
bool tbl_keepalive(TBHold *h,int chip,uint64_t now,unsigned source,TBARead read,void *ctx,uint64_t (*clock)(void)){
 if(!h)return false;
 bool fresh=true,manual=tbh_step(h,chip,now,&fresh);
 if(chip!=0&&chip!=1)return manual;
 uint32_t before=h->limit.reads;
 bool limit=tbl_step(h,chip,now,fresh,source,read,ctx);
 /* Reads made: the last call of this chip, and of the other chip if it was fed within the gap, is when they ended, so
    the time a read took (about 1 s when it fails) does not make the next call of either chip look like a new
    insertion (the other chip's work waits behind this one on the same work queue). Only a later tick within
    TBL_STALE_PERIODS is taken. A chip not fed within the gap keeps its tick, so its own pause still ends its run. */
 if(h->limit.reads!=before&&clock){uint32_t t=(uint32_t)clock(),d=t-(uint32_t)now;
  if(t&&d<=TBL_STALE_PERIODS*PERIOD)for(int c=0;c<2;c++){uint32_t last=h->last[c];if(c==chip||(last&&(uint32_t)now-last<=GAP_TICKS))h->last[c]=t;}}
 return manual||limit;
}
/* Held by the limit now: armed, no full charge, fed within the gap, and its last decision was "held". */
static bool held_now(const TBHold *h,int c,uint64_t now){
 const TBLimit *l=&h->limit;
 return target_of(l)&&!l->fo_active[c]&&fed(h,c,now)&&l->held[c]&&l->why[c]==TBL_WHY_HELD;
}
uint8_t tbl_report_level(const TBHold *h,uint64_t now,uint8_t real){
 if(!h||!now||!h->limit.report_on)return real;
 if((h->limit.fo_req&1u)&&(h->limit.fo_req!=h->limit.fo_seen[0]||h->limit.fo_req!=h->limit.fo_seen[1]))return real;   /* a full charge just asked for */
 return held_now(h,0,now)&&held_now(h,1,now)?100:real;
}
uint8_t tbl_report(TBHold *h,uint64_t now,uint8_t real){
 if(!h)return real;
 uint8_t b=tbl_report_level(h,now,real);
 h->limit.report_byte=b;h->limit.report_at=(uint32_t)now?(uint32_t)now:1u;
 return b;
}
void tbl_disarm(TBHold *h){if(h)h->limit.target=0;}
#define TICKS_PER_SECOND 10000u   /* the 100 us tick */
static void status(const TBHold *h,uint64_t now,TBAReply *r){
 const TBLimit *l=&h->limit;uint32_t req=l->fo_req;
 bool fo=(req&1u)&&(req!=l->fo_seen[0]||req!=l->fo_seen[1]);   /* asked for, not taken up yet */
 unsigned held=0,any=0,target=target_of(l);
 for(int c=0;c<2;c++){
  bool f=fed(h,c,now);any|=f;
  if(l->fo_active[c]&&(f||!l->fo_ran[c]))fo=true;   /* in force; once used it ends with its insertion, though tbl_step clears it only at the next one */
  if(held_now(h,c,now))held|=1u<<c;
  r->words[TBL_W_LEVEL_LEFT+c]=l->level_ok[c]?l->level[c]:TBL_LEVEL_NONE;
  r->words[TBL_W_WHY_LEFT+c]=!target?TBL_WHY_OFF:!f?TBL_WHY_NO_SOURCE:l->why[c]<=TBL_WHY_LAST?l->why[c]:TBL_WHY_OFF;
 }
 if(tbl_report_level(h,now,0)==100)held|=4u;
 uint32_t at=l->report_at,answer=l->report_byte,asked=TBL_ASKED_NEVER;
 if(at){uint32_t s=((uint32_t)now-at)/TICKS_PER_SECOND;asked=s<TBL_ASKED_LONG?s:TBL_ASKED_LONG;}
 r->words[TBL_W_TARGET]=(uint16_t)target;
 r->words[TBL_W_FLAGS]=(uint16_t)((l->report_on?1u:0u)|(fo?2u:0u));
 r->words[TBL_W_HELD]=(uint16_t)(held|asked<<8);
 r->words[TBL_W_SOURCE]=(uint16_t)((any&&l->source<=TBL_SOURCE_BOX?l->source:TBL_SOURCE_NONE)|(at&&answer<=100u?answer:TBL_ANSWER_NONE)<<8);
 r->valid=TBL_VALID;
}
void tbl_service(const TBQCommand *q,bool allowed,bool safe,TBHold *h,uint64_t now,TBAReply *r){
 memset(r,0,sizeof *r);r->request=(uint16_t)q->request;r->op=TBQ_OP_LIMIT;
 if(q->op!=TBQ_OP_LIMIT||q->chip||q->page||!tbl_target_valid(q->target)||q->flags&~TBL_F_ALL||
    (q->flags&TBL_F_FULL_SET&&q->flags&TBL_F_FULL_CLEAR)||(q->flags&TBL_F_QUERY&&(q->flags!=TBL_F_QUERY||q->target))){
  r->result=TBA_R_INVALID;return;}
 if(!allowed){tbl_disarm(h);r->result=TBA_R_BLOCKED;return;}
 if(!h){r->result=TBA_R_BLOCKED;return;}
 if(q->flags&TBL_F_QUERY){r->result=TBA_R_OK;status(h,now,r);return;}
 if(q->target&&!safe){r->result=TBA_R_UNSAFE;return;}
 TBLimit *l=&h->limit;
 l->report_on=(q->flags&TBL_F_REPORT)?1u:0u;
 uint32_t req=l->fo_req;
 if(q->flags&TBL_F_FULL_SET)l->fo_req=req+((req&1u)?2u:1u);   /* odd: a new request, even while one is in force */
 else if(q->flags&TBL_F_FULL_CLEAR&&(req&1u))l->fo_req=req+1u;
 l->target=q->target;
 r->result=TBA_R_OK;status(h,now,r);
}
