#include "lock_service.h"
#include <string.h>
void tlk_service_boot(TLKService *s,const TLRIO *io){
 memset(s,0,sizeof *s);TLKRecord r;TLKLoad load=tlr_load(io,&r,&s->stored);tlk_boot(&s->lock,load,load==TLK_LOAD_GOOD?&r:NULL);
}
bool tlk_service_persist(TLKService *s,const TLRIO *io){
 if(!s->lock.dirty)return true;if(!tlr_store(io,&s->stored,&s->lock.rec))return false;s->lock.dirty=false;return true;
}
static unsigned apply(TLKService *s,const TLKCommand *q,uint32_t now_s,uint32_t now_ms,const uint8_t salt[TLK_SALT_LEN]){
 TLK *t=&s->lock;
 switch(q->op){
 case TLK_OP_QUERY:return TLK_R_OK;
 case TLK_OP_UNLOCK:return tlk_phone_unlock(t,now_s,now_ms)?TLK_R_OK:TLK_R_REFUSED;
 case TLK_OP_LOCK_NOW:return tlk_phone_lock(t)?TLK_R_OK:TLK_R_REFUSED;
 case TLK_OP_SET_PIN:return tlk_phone_set_pin(t,q->pin,salt,now_s)?TLK_R_OK:TLK_R_INVALID;
 case TLK_OP_SET_TIME:return tlk_phone_set_time(t,q->fold_min,q->idle_min)?TLK_R_OK:TLK_R_REFUSED;
 case TLK_OP_DISABLE:return tlk_phone_disable(t)?TLK_R_OK:TLK_R_REFUSED;
 case TLK_OP_ACK_FAILURES:return tlk_phone_ack(t)?TLK_R_OK:TLK_R_REFUSED;
 case TLK_OP_MOTION_ON:if(!s->motion_supported||t->state==TLK_OFF||(s->motion_start&&!s->motion_start()))return TLK_R_REFUSED;s->motion_on=true;return TLK_R_OK;
 default:return TLK_R_INVALID;
 }
}
void tlk_log_motion(TLKMotionLog *g,uint32_t now_ms,uint32_t now_s){g->seen=true;g->ms=now_ms;g->s=now_s;}
void tlk_log_tick(TLKMotionLog *g,uint32_t now_ms,uint32_t now_s){g->tick_ms=now_ms;g->tick_s=now_s;}
static uint32_t since(uint32_t ms,uint32_t s,uint32_t now_ms,uint32_t now_s){   // the longer of the two clocks
 uint32_t tick=(now_ms-ms)/1000u,pmu=s&&now_s>s?now_s-s:0;return tick>pmu?tick:pmu;
}
static uint32_t motion_age(const TLKMotionLog *g,uint32_t now_ms,uint32_t now_s){
 return g->seen?since(g->ms,g->s,now_ms,now_s):TLK_DIAG_NONE;
}
void tlk_log_lock(TLKMotionLog *g,uint32_t now_ms,uint32_t now_s,bool waiting){
 uint32_t a=motion_age(g,now_ms,now_s);
 g->lock=(uint8_t)(TLK_DIAG_LOCKED|(waiting?TLK_DIAG_WAITING:0)|(since(g->tick_ms,g->tick_s,now_ms,now_s)>=TLK_DIAG_LATE_S?TLK_DIAG_LATE:0))&7u;
 g->lock_age=(uint16_t)(a==TLK_DIAG_NONE?TLK_DIAG_NO_LOCK_AGE:a<0xfffeu?a:0xfffeu);
}
static uint8_t flags(const TLKService *s){
 const TLK *t=&s->lock;
 return (uint8_t)((t->rec.enabled?TLK_F_ENABLED:0)|(tlk_locked(t)?TLK_F_LOCKED:0)|(t->damaged?TLK_F_DAMAGED:0)|(s->motion_on?TLK_F_MOTION:0)|(s->motion_supported?TLK_F_MOTION_SUPPORTED:0));
}
/* DIAG reads and changes nothing: no token, no delay restart, no record write. */
static unsigned diag(const TLKService *s,const TLKCommand *q,TLKReply *out,uint32_t now_ms,uint32_t now_s,bool allowed){
 const TLKMotionLog *g=&s->log;
 TLKDiag d={.age=motion_age(g,now_ms,now_s),.lock_age=g->lock?g->lock_age:TLK_DIAG_NO_LOCK_AGE,.motion=g->motion,.lock=g->lock};
 *out=(TLKReply){.request=q->request,.client=q->client,.op=q->op,.result=!allowed?TLK_R_BLOCKED:g->unsure?TLK_R_UNAVAILABLE:TLK_R_OK,.flags=flags(s)};
 tlk_diag_put(out,&d);return out->result;
}
unsigned tlk_service_command(TLKService *s,const TLKCommand *q,TLKReply *out,uint32_t now_ms,uint32_t now_s,uint32_t nonce,const uint8_t salt[TLK_SALT_LEN],bool allowed,const TLRIO *io){
 if(q->op==TLK_OP_DIAG)return diag(s,q,out,now_ms,now_s,allowed);
 unsigned r;
 if(!allowed){s->session.token=0;r=TLK_R_BLOCKED;}
 else if((r=tlk_session(&s->session,q,now_ms,nonce))==TLK_R_OK){r=apply(s,q,now_s,now_ms,salt);if(!tlk_service_persist(s,io)&&r==TLK_R_OK)r=TLK_R_STORAGE;}
 if(q->op==TLK_OP_MOTION_ON)s->log.motion=(uint8_t)(r+1);   // every one, also refused by the gate or the session
 TLK *t=&s->lock;uint32_t left=tlk_delay_left(t,now_s);
 if(t->dirty)tlk_service_persist(s,io);   // a delay restarted by the read above
 *out=(TLKReply){.request=q->request,.client=q->client,.op=q->op,.result=(uint8_t)r,.delay_left=left,
  .token=q->op==TLK_OP_QUERY&&r==TLK_R_OK?s->session.token:0,
  .flags=flags(s),
  .fold_min=t->rec.fold_min,.idle_min=t->rec.idle_min,.wrong=t->rec.wrong,.unacked=t->rec.unacked};
 return r;
}
