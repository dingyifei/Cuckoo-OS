#include "tuner_session.h"
static uint32_t get(const uint32_t *p){return __atomic_load_n(p,__ATOMIC_ACQUIRE);}
static void put(uint32_t *p,uint32_t v){__atomic_store_n(p,v,__ATOMIC_RELEASE);}
static bool since(uint32_t now,uint32_t then,uint32_t ms){return (uint32_t)(now-then)>=ms;}
bool tu_session_open(TUSession *s,const TUStock *stock,uint32_t now){
 if(!s)return false;
 volatile uint8_t *b=(volatile uint8_t *)s;for(size_t i=0;i<sizeof *s;i++)b[i]=0;
 if(!stock||!stock->open||!stock->close||!stock->mic_allowed){s->end=TU_END_BROKEN;return false;}
 s->stock=stock;s->opened=s->moved=s->noted=now;tu_pitch_init(&s->pitch);
 if(!stock->mic_allowed()){s->end=TU_END_MIC_OFF;return false;}
 s->running=true;                        /* before open(): its events may come before it returns */
 if(stock->open(TU_MODE,tu_session_event,tu_session_sound,s)){s->running=false;s->end=TU_END_BUSY;return false;}
 return true;
}
static void ask(TUSession *s,uint32_t now){s->asked=now;(void)s->stock->close();}   /* refused or lost: poll asks again */
void tu_session_close(TUSession *s,TUEnd why,uint32_t now){
 if(!s)return;
 if(!s->end)s->end=(uint8_t)(why?why:TU_END_PAGE);
 if(!s->running||s->closing)return;
 put(&s->mute,1);s->closing=true;if(!get(&s->last))ask(s,now);
}
bool tu_session_poll(TUSession *s,uint32_t now){
 if(!s)return false;
 if(!s->running)return true;
 const uint32_t last=get(&s->last);
 if(last){                               /* the reader is joined and stock has let go: wipe on this thread */
  static const uint8_t ends[6]={TU_END_BROKEN,TU_END_PAGE,TU_END_TAKEN,TU_END_BUSY,TU_END_BROKEN,TU_END_BROKEN};
  if(!s->end)s->end=ends[last-1u<6u?last-1u:0u];
  s->running=false;tu_pitch_wipe(&s->pitch);put(&s->word,0);
  volatile uint16_t *b=s->block;for(unsigned i=0;i<TU_BLOCK/2;i++)b[i]=0;
  return true;
 }
 if(s->closing){if(since(now,s->asked,TU_RETRY_MS))ask(s,now);return false;}
 if(!s->stock->mic_allowed()){tu_session_close(s,TU_END_MIC_OFF,now);return false;}
 const uint32_t sound=get(&s->sound);if(sound!=s->seen_sound){s->seen_sound=sound;s->moved=now;}
 if(!get(&s->started)){if(since(now,s->opened,TU_OPEN_MS))tu_session_close(s,TU_END_BROKEN,now);}
 else if(since(now,s->moved,TU_QUIET_MS))tu_session_close(s,TU_END_BROKEN,now);
 else if(since(now,s->noted,TU_IDLE_MS)||since(now,s->opened,TU_LONGEST_MS))tu_session_close(s,TU_END_IDLE,now);
 return false;
}
bool tu_session_reading(TUSession *s,uint32_t *number,TUReading *out){
 if(!s||!number||!out||!s->running||s->closing)return false;
 const uint32_t w=get(&s->word);if(!w||w==*number)return false;
 *number=w;tu_unword(w,out);return true;
}
void tu_session_played(TUSession *s,uint32_t now){if(s)s->noted=now;}
/* Focus thread. A last event is the last time stock uses the session, and the write of `last` the last time this code does. */
void tu_session_event(void *session,int event,int result){
 (void)result;TUSession *s=session;if(!s)return;
 if(event==TU_EV_STARTED)put(&s->started,1);
 else if(event==TU_EV_STUCK)put(&s->stuck,s->stuck+1);   /* stock keeps the session: poll asks again */
 else if(event>0)put(&s->last,1u+(uint32_t)(event<=TU_EV_FAILED?event:TU_EV_FAILED));
}
/* Reader thread, above the UI's priority: one reading costs about 2 ms every 30 ms. */
void tu_session_sound(void *session,const void *bytes,size_t n){
 TUSession *s=session;if(!s||!bytes)return;
 put(&s->sound,s->sound+1);
 if(get(&s->mute))return;
 TUReading r;if(tu_pitch_bytes(&s->pitch,bytes,n,&r)){if(!(++s->readings&31u))s->readings++;put(&s->word,tu_word(s->readings,&r));}   /* number 0 only before the first */
}
int tu_session_read(TUSession *s,const TUPipe *pipe,void *recorder){
 if(!s||!pipe||!recorder)return -22;
 while(!pipe->stopped()){
  const int n=pipe->read(recorder,s->block,TU_BLOCK);
  if(n==-4)continue;
  if(n<=0||n>TU_BLOCK)return pipe->stopped()?0:n<0?n:-32;
  if(pipe->stopped())break;              /* stopped while it waited: what came is thrown away */
  tu_session_sound(s,s->block,(size_t)n);
 }
 return 0;
}
