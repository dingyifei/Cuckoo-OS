#include "dump_core.h"
#include <string.h>
/* ---------------------------------------------------------------- reading */
static void lost(TDDSegment *x,uint32_t page){if(x->s.lost<TDP_BAD_PAGES)x->s.bad[x->s.lost]=page;x->s.lost++;}
/* [at, at+n) of the open segment into out. count: the pass that counts corrected and lost pages. at and n were checked
 * against s.length, and s.offset and s.length against the region (tdd_range), before this is called; the region's size
 * is checked once more here, so a wrong caller reads nothing. */
static bool dump_read(TDDSegment *x,uint32_t at,uint32_t n,uint8_t *out,bool count){
 if(at>x->s.length||n>x->s.length-at)return false;
 if(x->s.region==TDD_SHOT_REGION){if(!x->list||x->s.length!=TDD_SHOT_FILE_BYTES)return false;memcpy(out,x->list+at,n);return true;}
 if(x->s.region>=TDD_REGIONS)return false;
 const TDDRegion *r=&tdd_regions[x->s.region];
 if(r->kind==TDD_K_INVENTORY){if(!x->list)return false;memcpy(out,x->list+at,n);return true;}
 if(x->s.offset>r->bytes||x->s.length>r->bytes-x->s.offset)return false;
 uint32_t pos=x->s.offset+at;
 while(n){
  uint32_t in,take;
  if(r->kind==TDD_K_NOR){
   take=4096-pos%4096;if(take>n)take=n;
   if(!dump_io_nor(pos,out,take))return false;
  }else{
   uint32_t page=pos/TDD_PAGE;in=pos%TDD_PAGE;take=TDD_PAGE-in;if(take>n)take=n;
   unsigned got=dump_io_nand_page(x->nand,r->first+page/TDD_BLOCK_PAGES,page%TDD_BLOCK_PAGES,r->kind==TDD_K_NAND_LOGICAL,x->page);
   if(got==DUMP_PAGE_LOST){memset(x->page,0,TDD_PAGE);if(count)lost(x,page);}
   else if(got==DUMP_PAGE_CORRECTED&&count)x->s.corrected++;
   memcpy(out,x->page+in,take);
  }
  out+=take;pos+=take;n-=take;
 }
 return true;
}
/* ---------------------------------------------------------------- the segment, control thread */
/* The one way out of a segment and of a screenshot. result OK: the phone closed it, and no END is sent. A screenshot that
 * ends before its answer gets the reason as the answer. */
static void end(TDDState *d,unsigned result){
 TDDSegment *x=&d->x;bool was=x->phase!=TDD_IDLE;
 TDDReply r={.session=x->s.session,.sequence=x->s.sequence,.a=x->s.offset,.b=x->s.length,.result=(uint8_t)result,.op=TDD_OP_END,.region=x->s.region};
 if(x->phase!=TDD_IDLE&&x->s.region==TDD_SHOT_REGION&&!x->answered)r=(TDDReply){.sequence=x->s.sequence,.result=(uint8_t)result,.op=TDD_OP_SHOT,.region=x->eye};
 if(was)dump_io_note("end",x,result);
 __atomic_store_n(&d->ready,0,__ATOMIC_RELEASE);
 if(x->held){dump_io_hold(false);dump_io_fast(false);}
 if(x->chunk)dump_io_big_free(x->chunk);
 if(x->list)dump_io_big_free(x->list);
 if(x->page)dump_io_free(x->page);
 memset(x,0,sizeof *x);
 if(result!=TDD_R_OK)d->piece=TDD_PIECE_MIN;   /* a piece may have been dropped as too slow */
 __atomic_store_n(&d->open,0,__ATOMIC_RELEASE);
 if(was&&result!=TDD_R_OK)dump_io_reply(&r);
}
static void begin(TDDState *d,const TDDJob *j){
 TDDSegment *x=&d->x;if(x->phase!=TDD_IDLE)return;
 if(d->piece_session!=j->session){d->piece_session=j->session;d->piece=TDD_PIECE_MIN;}
 memset(x,0,sizeof *x);
 x->s=(TDPSegment){.session=j->session,.sequence=j->sequence,.offset=j->offset,.length=j->length,.region=j->region};
 x->began=dump_io_ms();tdp_uuid(x->uuid,j->session,j->sequence);
 /* The UI thread checked the range. This is the thread that reads, so it checks again. */
 bool bad=j->region>=TDD_REGIONS||tdd_range(j->region,j->offset,j->length,TDD_F_CONFIRM)!=TDD_R_OK;
 bool list=!bad&&tdd_regions[j->region].kind==TDD_K_INVENTORY,nor=!bad&&tdd_regions[j->region].kind==TDD_K_NOR;
 x->phase=list?TDD_LIST:TDD_HASH;
 if(bad){x->s.region=0;end(d,TDD_R_RANGE);return;}
 if(!(x->held=dump_io_hold(true))){end(d,TDD_R_STOCK_BUSY);return;}
 dump_io_fast(true);
 if(!nor&&!(x->nand=dump_io_nand())){end(d,TDD_R_STORAGE);return;}
 x->chunk=dump_io_big(TDP_CHUNK_HEAD+TDD_CHUNK_MAX);
 if(!nor&&!list)x->page=dump_io_alloc(32,TDD_PAGE);
 if(list){x->list=dump_io_big(TDD_INVENTORY_MAX);x->s.length=0;}
 if(!x->chunk||(!nor&&!list&&!x->page)||(list&&!x->list)){end(d,TDD_R_MEMORY);return;}
 tdd_md5_start(&x->hash);
 if(!dump_io_post(DUMP_JOB_STEP,NULL))end(d,TDD_R_SEND);
}
/* A screenshot: the memory, taken here like a segment's. The UI thread fills x->list once `ready` is set. */
static void shot(TDDState *d,const TDDJob *j){
 TDDSegment *x=&d->x;if(x->phase!=TDD_IDLE)return;
 memset(x,0,sizeof *x);d->piece_session=j->session;d->piece=TDD_PIECE_MIN;
 x->s=(TDPSegment){.session=j->session,.sequence=j->sequence,.length=TDD_SHOT_FILE_BYTES,.region=TDD_SHOT_REGION};
 x->began=dump_io_ms();tdp_uuid(x->uuid,j->session,j->sequence);x->eye=j->region;x->phase=TDD_PICTURE;
 if(!(x->held=dump_io_hold(true))){end(d,TDD_R_STOCK_BUSY);return;}
 dump_io_fast(true);
 x->chunk=dump_io_big(TDP_CHUNK_HEAD+TDD_CHUNK_MAX);x->list=dump_io_big(TDD_SHOT_FILE_BYTES);
 if(!x->chunk||!x->list){end(d,TDD_R_MEMORY);return;}
 __atomic_store_n(&d->ready,1,__ATOMIC_RELEASE);
}
/* The picture is in the buffer: the answer, then the MD5 pass and the offer as for a segment. */
static void taken(TDDState *d,const TDDJob *j){
 TDDSegment *x=&d->x;if(x->phase!=TDD_PICTURE||!x->list)return;
 TDDReply r={.session=x->s.session,.sequence=x->s.sequence,.a=x->s.length,.b=j->id,.op=TDD_OP_SHOT,.region=x->eye};
 d->active_ms=dump_io_ms();x->phase=TDD_HASH;tdd_md5_start(&x->hash);
 dump_io_reply(&r);x->answered=true;
 if(!dump_io_post(DUMP_JOB_STEP,NULL))end(d,TDD_R_SEND);
}
static void offer(TDDState *d){
 TDDSegment *x=&d->x;uint8_t sum[16],out[TDP_INFO_BYTES];char name[TDP_NAME_BYTES],md5[32];
 tdd_md5_end(&x->hash,sum);
 for(unsigned i=0;i<16;i++){static const char h[]="0123456789ABCDEF";md5[2*i]=h[sum[i]>>4];md5[2*i+1]=h[sum[i]&15];}
 (void)tdp_name(name,&x->s);size_t n=tdp_info(out,x->uuid,name,x->s.length,md5);
 x->phase=TDD_SERVE;dump_io_note("offer",x,dump_io_ms()-x->began);
 if(!n||!dump_io_send(out,n))end(d,TDD_R_SEND);
}
/* One piece of the first pass, then the thread is free for rnlink's other work until the next. */
static void step(TDDState *d){
 TDDSegment *x=&d->x;bool more=false;
 if(x->phase==TDD_LIST){
  more=true;
  if(!dump_list_step(x)){x->s.length=x->text;x->pos=0;x->phase=TDD_HASH;}
 }else if(x->phase==TDD_HASH){
  uint32_t n=x->s.length-x->pos;if(n>TDD_CHUNK_MAX)n=TDD_CHUNK_MAX;
  if(!dump_read(x,x->pos,n,x->chunk,true)){end(d,TDD_R_STORAGE);return;}
  tdd_md5_add(&x->hash,x->chunk,n);x->pos+=n;more=x->pos<x->s.length;
  if(!more){d->active_ms=dump_io_ms();offer(d);return;}
 }
 d->active_ms=dump_io_ms();
 if(more&&!dump_io_post(DUMP_JOB_STEP,NULL))end(d,TDD_R_SEND);
}
static bool ours(const TDDSegment *x,const TDDJob *j){return j&&x->phase==TDD_SERVE&&!memcmp(j->uuid,x->uuid,TDP_UUID_BYTES);}
/* The phone has the last piece: size the next ones so that each takes TDD_PIECE_MS. */
static void pace(TDDState *d){
 TDDSegment *x=&d->x;uint32_t took=dump_io_ms()-x->sent_ms,n;
 if(x->sent>=TDD_PIECE_MIN){   /* a short last piece says little about the link */
  n=x->sent*TDD_PIECE_MS/(took?took:1);n-=n%TDD_PAGE;
  d->piece=n<TDD_PIECE_MIN?TDD_PIECE_MIN:n>TDD_CHUNK_MAX?TDD_CHUNK_MAX:n;
 }
 x->sent=0;
}
static void chunk(TDDState *d,const TDDJob *j){
 TDDSegment *x=&d->x;if(!ours(x,j)||j->offset>=x->s.length||!j->length)return;   /* not for this segment, or nothing to give: the clock ends a phone that only asks so */
 pace(d);
 uint32_t left=x->s.length-j->offset,n=j->length>d->piece?d->piece:j->length,id=j->id;
 if(n>=left){n=left;id++;}   /* stock gives the last chunk the next id */
 uint8_t *data=x->chunk+TDP_CHUNK_HEAD;
 if(!dump_read(x,j->offset,n,data,false)){end(d,TDD_R_STORAGE);return;}
 size_t head=tdp_chunk_head(data,x->uuid,id,j->offset,n);
 if(!dump_io_send(data-head,head+n)){end(d,TDD_R_SEND);return;}
 d->active_ms=x->sent_ms=dump_io_ms();x->sent=n;
}
void dump_job(TDDState *d,uint8_t code,const TDDJob *j){
 if(!d)return;
 if(code==DUMP_JOB_BEGIN){if(j)begin(d,j);}
 else if(code==DUMP_JOB_SHOT){if(j)shot(d,j);}
 else if(code==DUMP_JOB_TAKEN){if(j)taken(d,j);}
 else if(code==DUMP_JOB_STEP)step(d);
 else if(code==DUMP_JOB_CHUNK)chunk(d,j);
 else if(code==DUMP_JOB_STATE){if(ours(&d->x,j)){pace(d);end(d,TDD_R_OK);}}
 /* With no segment these two do nothing: the next BEGIN may already be queued behind them, and `open` is its. */
 else if(code==DUMP_JOB_CANCEL){if(d->x.phase!=TDD_IDLE)end(d,TDD_R_CANCELLED);}
 else if(code==DUMP_JOB_STOP){if(d->x.phase!=TDD_IDLE)end(d,j?j->region:TDD_R_BLOCKED);}
 /* Also the way out when a BEGIN was lost: then there is no segment, and this only clears `open`. */
 else if(code==DUMP_JOB_CHECK&&(uint32_t)(dump_io_ms()-d->active_ms)>=TDD_IDLE_MS)end(d,TDD_R_TIMEOUT);
}
/* ---------------------------------------------------------------- commands and the clock, UI thread */
static unsigned segment(TDDState *d,const TDDCommand *q){
 unsigned r=tdd_range(q->region,q->offset,q->length,q->flags);if(r!=TDD_R_OK)return r;
 if(__atomic_load_n(&d->open,__ATOMIC_ACQUIRE))return TDD_R_BUSY;
 TDDJob j={.session=q->session,.sequence=q->sequence,.offset=q->offset,.length=q->length,.region=q->region};
 d->active_ms=d->poke_ms=d->temp_ms=dump_io_ms();d->shot=TDD_SHOT_NONE;d->open=1;
 if(dump_io_post(DUMP_JOB_BEGIN,&j))return TDD_R_OK;
 d->open=0;return TDD_R_MEMORY;
}
static void answer(TDDState **state,const TDDCommand *q,TDDReply *r){
 TDDState *d=*state;*r=(TDDReply){.session=q->session,.sequence=q->sequence,.op=q->op,.region=q->region};
 if(q->op==TDD_OP_CANCEL){   /* needs no gate: it only ends things */
  if(d&&d->open&&d->shot&&d->shot_session==q->session){d->shot=TDD_SHOT_HANDED;(void)dump_io_post(DUMP_JOB_CANCEL,NULL);return;}
  if(!d||d->session!=q->session){r->result=TDD_R_SESSION;return;}
  d->session=0;if(d->open)(void)dump_io_post(DUMP_JOB_CANCEL,NULL);return;
 }
 unsigned gate=dump_io_gate();if(gate!=TDD_R_OK){r->result=(uint8_t)gate;return;}
 uint32_t now=dump_io_ms();
 if(q->op==TDD_OP_HELLO){
  if(!d){d=dump_io_alloc(8,sizeof *d);if(!d){r->result=TDD_R_MEMORY;return;}memset(d,0,sizeof *d);dump_publish(state,d);}
  if(d->open){if(!d->shot)(void)dump_io_post(DUMP_JOB_CANCEL,NULL);r->result=TDD_R_BUSY;return;}   /* an old segment: ended now, the phone asks again. A screenshot goes on: it is over in seconds */
  uint32_t s=dump_io_random();d->session=s?s:1;d->sequence=q->sequence;d->command_ms=now;
  r->session=d->session;r->a=TDD_REGIONS;r->b=TDD_SEGMENT_MAX;return;
 }
 if(!d||!d->session||d->session!=q->session){r->result=TDD_R_SESSION;return;}
 if(q->sequence<=d->sequence){r->result=TDD_R_SEQUENCE;return;}
 d->sequence=q->sequence;d->command_ms=now;
 if(q->op==TDD_OP_REGION){
  if(q->region>=TDD_REGIONS){r->result=TDD_R_RANGE;return;}
  const TDDRegion *t=&tdd_regions[q->region];r->a=t->bytes;r->b=t->align;r->c=t->flags;return;
 }
 r->result=(uint8_t)segment(d,q);if(r->result==TDD_R_OK){r->a=q->offset;r->b=q->length;}
}
bool dump_command(TDDState **state,const TDDCommand *q,TDDReply *r){
 if(q->op!=TDD_OP_SHOT){answer(state,q,r);return true;}
 *r=(TDDReply){.sequence=q->sequence,.op=q->op,.region=q->region,.result=(uint8_t)dump_shot_command(state,q)};return r->result!=TDD_R_OK;
}
void dump_tick(TDDState *d){
 if(!d||(!d->session&&!d->open))return;
 uint32_t now=dump_io_ms();
 if(!d->open){if((uint32_t)(now-d->command_ms)>=TDD_SESSION_MS)d->session=0;return;}
 if(d->shot==TDD_SHOT_TAKING){dump_shot_tick(d);return;}
 if((uint32_t)(now-d->poke_ms)<TDD_POKE_MS)return;
 d->poke_ms=d->command_ms=now;   /* an open segment keeps the session */
 TDDJob why={.region=(uint8_t)(d->shot?dump_io_shot_gate():dump_io_gate())};
 /* One failed read on the gauges' bus does not end a long segment; a battery that is too warm does, at once. */
 if(why.region==TDD_R_OK)d->temp_ms=now;else if(why.region==TDD_R_NO_TEMP&&(uint32_t)(now-d->temp_ms)<TDD_TEMP_GRACE_MS)why.region=TDD_R_OK;
 if(why.region!=TDD_R_OK){d->session=0;if(dump_io_post(DUMP_JOB_STOP,&why))return;}   /* not posted: the idle check below still ends it */
 if((uint32_t)(now-d->active_ms)>=TDD_IDLE_MS)(void)dump_io_post(DUMP_JOB_CHECK,NULL);
}
