#include "battery_hold.h"
#include <string.h>
#define CAP_TICKS (TBH_CAP_PERIODS*TBH_PERIOD_TICKS)
#define GAP_TICKS (TBH_GAP_PERIODS*TBH_PERIOD_TICKS)
/* Ticks left of a hold whose deadline is `end`, or 0 when it is not running: the deadline is 0, the clock is 0, or the
 * deadline is not within (0, CAP_TICKS] of now (expired, or stale and garbage from a clock step or an earlier run). */
static uint32_t ticks_left(uint32_t end,uint64_t now64){
 if(!end||!now64)return 0;
 uint32_t rem=end-(uint32_t)now64;
 return rem>0&&rem<=CAP_TICKS?rem:0;
}
bool tbh_active(const TBHold *h,uint64_t now){return h&&ticks_left(h->end,now)>0;}
void tbh_end(TBHold *h,uint8_t reason){if(h&&h->end){h->end=0;h->reason=reason;}}
bool tbh_skip(TBHold *h,int chip,uint64_t now64){bool fresh;return tbh_step(h,chip,now64,&fresh);}
bool tbh_step(TBHold *h,int chip,uint64_t now64,bool *fresh_out){
 *fresh_out=true;
 if(!h)return false;
 if(chip!=0&&chip!=1){tbh_end(h,TBH_END_RECORD);return false;}
 uint32_t now=(uint32_t)now64,prev=h->last[chip],gap=now-prev;
 h->last[chip]=now?now:1u;                     /* 0 means "none seen" */
 bool fresh=!prev||!now64||gap>GAP_TICKS;      /* fed again after a pause (or a clock step back): a new run of keep-alives */
 *fresh_out=fresh;
 if(fresh)h->spent[chip]=0;
 uint32_t end=h->end;
 if(!end)return false;
 if(!now64){tbh_end(h,TBH_END_CLOCK);return false;}
 if(fresh){tbh_end(h,TBH_END_UNPLUG);return false;}
 if(!ticks_left(end,now64)){tbh_end(h,(int32_t)(end-now)<=0?TBH_END_TIMEOUT:TBH_END_CLOCK);return false;}
 uint32_t budget=h->budget;
 if(!budget||budget>TBH_CAP_PERIODS||h->skips[chip]>=budget){tbh_end(h,TBH_END_TIMEOUT);return false;}   /* the per-chip call budget */
 if(h->spent[chip]>=TBH_CAP_PERIODS){tbh_end(h,TBH_END_TOTAL);return false;}   /* 10 minutes per run of keep-alives, over all holds */
 h->skips[chip]++;h->spent[chip]++;
 return true;
}
int tbh_start(TBHold *h,unsigned periods,uint64_t now64){
 if(!h||!periods||periods>TBH_CAP_PERIODS||!now64)return -1;
 if(tbh_active(h,now64))return -2;            /* the cap is total: no extension, no replacement */
 if(h->spent[0]>=TBH_CAP_PERIODS||h->spent[1]>=TBH_CAP_PERIODS)return -2;   /* this run's 10 minutes are used up */
 uint32_t span=periods*TBH_PERIOD_TICKS;
 if(span>CAP_TICKS-TBH_PERIOD_TICKS)span=CAP_TICKS-TBH_PERIOD_TICKS;   /* the worker's tick may be a little older than ours */
 uint32_t end=(uint32_t)now64+span;
 h->end=0;h->skips[0]=0;h->skips[1]=0;h->budget=periods;h->reason=TBH_END_NONE;
 h->end=end?end:1u;
 return 0;
}
static void status(const TBHold *h,uint64_t now64,TBAReply *r){
 uint32_t left=ticks_left(h->end,now64),sl=h->skips[0],sr=h->skips[1];
 r->words[TBH_W_ACTIVE]=left>0;
 r->words[TBH_W_LEFT_PERIODS]=(uint16_t)((left+TBH_PERIOD_TICKS-1u)/TBH_PERIOD_TICKS);
 r->words[TBH_W_SKIPS_LEFT]=(uint16_t)(sl>0xffffu?0xffffu:sl);
 r->words[TBH_W_SKIPS_RIGHT]=(uint16_t)(sr>0xffffu?0xffffu:sr);
 r->words[TBH_W_REASON]=h->reason<=TBH_END_LAST?h->reason:TBH_END_NONE;
 r->words[TBH_W_CAP]=TBH_CAP_PERIODS;
 r->valid=TBH_VALID;
}
bool tbh_config2_safe(int rc,uint16_t v){return rc==0&&!(v>>TBH_BLOCKDIS_BIT&1u);}
void tbh_service(const TBQCommand *q,bool allowed,bool safe,TBHold *h,uint64_t now,TBAReply *r){
 memset(r,0,sizeof *r);r->request=(uint16_t)q->request;r->op=q->op==TBQ_OP_HOLD?TBQ_OP_HOLD:TBQ_OP_RELEASE;
 if((q->op!=TBQ_OP_HOLD&&q->op!=TBQ_OP_RELEASE)||q->chip||q->page){r->result=TBA_R_INVALID;return;}
 if(!allowed){tbh_end(h,TBH_END_GATE);r->result=TBA_R_BLOCKED;return;}
 if(!h){r->result=TBA_R_BLOCKED;return;}
 if(q->op==TBQ_OP_HOLD&&!safe){r->result=TBA_R_UNSAFE;return;}
 if(q->op==TBQ_OP_HOLD){int k=tbh_start(h,q->periods,now);if(k){r->result=k==-2?TBA_R_BLOCKED:TBA_R_INVALID;return;}}
 else tbh_end(h,TBH_END_PHONE);
 r->result=TBA_R_OK;status(h,now,r);
}
