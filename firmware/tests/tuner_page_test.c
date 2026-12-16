/* The tuner's microphone session (tuner_session.c) against a model of stock's, and what the page shows (tuner_show.c). */
#include "../src/tuner-v1/tuner_session.h"
#include "../src/tuner-v1/tuner_show.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
/* Stock's algo record session as read in 1.0.7.22 (docs/tuner-design.md): one at a time; open and close only post a
 * message; the focus thread handles them in order; a last event clears the callbacks and comes after the reader ended. */
typedef struct {
 bool active,closing,reading,allowed,other,stuck_once,lost_close;int queue[8];unsigned queued,opens,closes,lasts;unsigned mode;
 TUEventFn event;TUSoundFn sound;void *ctx;bool wake_word,wake_word_waits;
} Stock;
static Stock k;
static void post(int m){assert(k.queued<8);k.queue[k.queued++]=m;}
static int st_open(unsigned mode,TUEventFn e,TUSoundFn d,void *ctx){k.opens++;if(mode>8||mode==7)return -22;   /* stock has a format text for the other modes only */
 if(k.active)return -16;k.active=true;k.closing=false;k.mode=mode;k.event=e;k.sound=d;k.ctx=ctx;post(23);return 0;}
static int st_close(void){k.closes++;if(k.lost_close){k.lost_close=false;return -11;}if(k.active&&!k.closing){k.closing=true;post(24);}return 0;}
static bool st_allowed(void){return k.allowed;}
static const TUStock stock={st_open,st_close,st_allowed};
static void last(int event,int result){assert(k.active&&!k.reading);TUEventFn e=k.event;void *c=k.ctx;k.active=k.closing=false;k.event=NULL;k.sound=NULL;k.ctx=NULL;k.lasts++;if(k.wake_word_waits&&!k.other){k.wake_word=true;k.wake_word_waits=false;}e(c,event,result);}
static void stop(int event,int result){if(k.stuck_once){k.stuck_once=false;k.closing=false;k.event(k.ctx,TU_EV_STUCK,-5);return;}k.reading=false;last(event,result);}
static void focus(void){   /* the focus thread runs until its queue is empty */
 while(k.queued){const int m=k.queue[0];memmove(k.queue,k.queue+1,--k.queued*sizeof *k.queue);if(!k.active)continue;
  if(m==23){if(k.closing)last(TU_EV_CLOSED,0);else if(k.other)last(TU_EV_REFUSED,-16);else {if(k.wake_word){k.wake_word=false;k.wake_word_waits=true;}k.reading=true;k.event(k.ctx,TU_EV_STARTED,0);}}
  else if(m==24)stop(TU_EV_CLOSED,0);}
}
static void taken(void){k.other=true;if(k.active&&k.reading)stop(TU_EV_TAKEN,0);}
static uint32_t phase;
static void sound(double hertz,unsigned ms){   /* what the reader thread gives: 15 ms blocks */
 int16_t b[240];for(unsigned t=0;t<ms;t+=15){for(unsigned i=0;i<240;i++){phase+=(uint32_t)(hertz*4294967296.0/TU_RATE);b[i]=(int16_t)(3000*sin(phase*6.283185307179586/4294967296.0));}if(k.reading)k.sound(k.ctx,b,sizeof b);}
}
static TUSession *fresh(void){k=(Stock){.allowed=true,.wake_word=true};TUSession *s=malloc(sizeof *s);assert(s);memset(s,0xa5,sizeof *s);return s;}
/* The page is gone; its timer goes on until poll gives the memory back. Nothing may touch the session after that: freeing it
 * here lets the address sanitizer watch. Returns the time it took. */
static uint32_t finish(TUSession *s,uint32_t now,TUEnd want){
 const uint32_t from=now;while(!tu_session_poll(s,now)){focus();now+=50;assert(now-from<20000);}
 assert(s->end==want&&!s->running);for(size_t i=0;i<sizeof s->pitch;i++)assert(!((uint8_t *)&s->pitch)[i]);
 for(unsigned i=0;i<TU_BLOCK/2;i++)assert(!s->block[i]);
 assert(!s->word&&!k.reading&&!k.active);free(s);focus();return now-from;
}
static void listening(TUSession *s,uint32_t now){assert(tu_session_open(s,&stock,now)&&k.mode==TU_MODE&&!tu_session_poll(s,now));focus();assert(k.reading&&!k.wake_word);sound(110,150);assert(!tu_session_poll(s,now+150));}
static void every_end(void){
 TUSession *s;uint32_t n=0;TUReading r;
 /* the page ends while it listens; the wake word is back at once */
 s=fresh();listening(s,1000);assert(tu_session_reading(s,&n,&r)&&r.kind==TU_PITCH_OK&&!tu_session_reading(s,&n,&r));tu_session_close(s,TU_END_PAGE,1200);assert(!tu_session_reading(s,&n,&r));
 {const uint32_t w=s->word;sound(220,300);assert(s->word==w);}   /* sound that still comes is thrown away */
 tu_session_close(s,TU_END_PAGE,1200);finish(s,1200,TU_END_PAGE);assert(k.wake_word&&k.closes==1&&k.lasts==1);
 /* before the focus thread has looked at the request: the microphone never opens */
 s=fresh();assert(tu_session_open(s,&stock,0));tu_session_close(s,TU_END_PAGE,1);finish(s,1,TU_END_PAGE);assert(k.wake_word&&k.lasts==1);
 /* between the request and the first sample */
 s=fresh();assert(tu_session_open(s,&stock,0));focus();tu_session_close(s,TU_END_PAGE,1);finish(s,1,TU_END_PAGE);assert(k.wake_word);
 /* the assistant or a recording takes the microphone; the wake word comes back later, by stock */
 s=fresh();listening(s,0);taken();finish(s,200,TU_END_TAKEN);assert(!k.wake_word&&k.wake_word_waits&&!k.closes);
 /* the page goes away in the same moment */
 s=fresh();listening(s,0);taken();tu_session_close(s,TU_END_PAGE,200);finish(s,200,TU_END_PAGE);assert(k.lasts==1);
 /* something else has it already */
 s=fresh();k.other=true;assert(tu_session_open(s,&stock,0));finish(s,0,TU_END_BUSY);
 /* stock refuses on the spot: nothing to wait for */
 s=fresh();k.active=true;assert(!tu_session_open(s,&stock,0)&&s->end==TU_END_BUSY&&tu_session_poll(s,0));free(s);
 /* the microphone switch is off, or goes off */
 s=fresh();k.allowed=false;assert(!tu_session_open(s,&stock,0)&&s->end==TU_END_MIC_OFF&&!k.opens&&tu_session_poll(s,0));free(s);
 s=fresh();listening(s,0);k.allowed=false;assert(!tu_session_poll(s,200));finish(s,200,TU_END_MIC_OFF);
 /* a read error */
 s=fresh();listening(s,0);stop(TU_EV_FAILED,-104);finish(s,200,TU_END_BROKEN);
 /* samples stop coming; the request is never answered */
 s=fresh();listening(s,0);assert(!tu_session_poll(s,150+TU_QUIET_MS-1));assert(!s->closing&&!tu_session_poll(s,150+TU_QUIET_MS)&&s->closing);finish(s,150+TU_QUIET_MS,TU_END_BROKEN);
 s=fresh();assert(tu_session_open(s,&stock,0)&&!tu_session_poll(s,TU_OPEN_MS)&&s->closing);finish(s,TU_OPEN_MS,TU_END_BROKEN);
 /* nobody plays; somebody plays for too long */
 s=fresh();listening(s,0);uint32_t t=150;for(;t<TU_IDLE_MS;t+=1000){sound(0,15);assert(!tu_session_poll(s,t)&&!s->closing);}t=TU_IDLE_MS;sound(0,15);assert(!tu_session_poll(s,t)&&s->closing);finish(s,t,TU_END_IDLE);
 s=fresh();listening(s,0);for(t=150;t<TU_LONGEST_MS;t+=1000){sound(0,15);tu_session_played(s,t);assert(!tu_session_poll(s,t)&&!s->closing);}t=TU_LONGEST_MS;assert(!tu_session_poll(s,t)&&s->closing);finish(s,t,TU_END_IDLE);
 /* a close that is not accepted, and a stop that fails once: asked again after 0.5 s */
 s=fresh();listening(s,0);k.lost_close=true;tu_session_close(s,TU_END_PAGE,200);assert(finish(s,200,TU_END_PAGE)>=TU_RETRY_MS&&k.closes==2);
 s=fresh();listening(s,0);k.stuck_once=true;tu_session_close(s,TU_END_PAGE,200);finish(s,200,TU_END_PAGE);assert(k.closes==2&&k.lasts==1);
 /* the tick counter wraps */
 s=fresh();listening(s,UINT32_MAX-100);assert(!tu_session_poll(s,5000)&&!s->closing);tu_session_close(s,TU_END_PAGE,5000);finish(s,5000,TU_END_PAGE);
 /* no memory, no stock table */
 assert(!tu_session_open(NULL,&stock,0)&&!tu_session_poll(NULL,0));tu_session_close(NULL,TU_END_PAGE,0);tu_session_event(NULL,0,0);tu_session_sound(NULL,"",1);
 s=fresh();assert(!tu_session_open(s,NULL,0)&&s->end==TU_END_BROKEN&&tu_session_poll(s,0));free(s);
 puts("session: every end frees the microphone, gives the wake word back and wipes the sound");
}
/* The reader thread: what it does with short blocks, an interrupted read, an error, an end and a stop. */
static const int *script;static unsigned stop_after,asked_stop;
static bool r_stopped(void){return ++asked_stop>stop_after;}
static int r_read(void *recorder,void *to,size_t n){assert(recorder==&k&&n==TU_BLOCK);const int v=*script++;if(v>0)memset(to,7,(size_t)(v<=(int)n?v:(int)n));return v;}
static int read_script(const int *steps,unsigned stops,uint32_t *blocks){
 static const TUPipe pipe={r_stopped,r_read};TUSession *s=fresh();assert(tu_session_open(s,&stock,0));focus();script=steps;stop_after=stops;asked_stop=0;
 const int r=tu_session_read(s,&pipe,&k);*blocks=s->sound;tu_session_close(s,TU_END_PAGE,0);finish(s,0,TU_END_PAGE);return r;
}
static void reader(void){
 uint32_t b;assert(read_script((const int[]){480,1,479,-4,480,0},99,&b)==-32&&b==4);assert(read_script((const int[]){480,-11},99,&b)==-11&&b==1);
 assert(read_script((const int[]){481},99,&b)==-32&&b==0);assert(read_script((const int[]){480,480,480},4,&b)==0&&b==2);   /* a stop between two blocks */
 assert(read_script((const int[]){480,480},3,&b)==0&&b==1);assert(read_script((const int[]){-11},1,&b)==0&&b==0);            /* a stop while it waits */
 assert(tu_session_read(NULL,NULL,NULL)==-22);puts("reader: short and interrupted reads, errors, stops");
}
static void words(void){for(uint32_t n=0;n<40;n++)for(unsigned kind=0;kind<4;kind++){TUReading a={.kind=(uint8_t)kind,.period=416u*65536u-n},b;tu_unword(tu_word(n,&a),&b);assert(b.kind==kind&&b.period==a.period);}}

static TUReading at(double midi){return (TUReading){.kind=TU_PITCH_OK,.period=(uint32_t)(TU_RATE*65536.0/(440*pow(2,(midi-69)/12))+.5)};}
static void show(void){
 TUShow s;TUView v;TUReading r;uint32_t t=1000;tu_show_init(&s);tu_show_view(&s,t,&v);assert(v.state==TU_SHOW_PLAY&&!v.letter);
 r=at(40-.23);assert(tu_show_reading(&s,&r,4400,t));tu_show_view(&s,t,&v);assert(v.state==TU_SHOW_NOTE&&v.letter=='E'&&!v.sharp&&v.octave==2&&v.cents==-23&&v.way==-1&&!v.tuned&&v.dot_x==TU_MID_X-TU_DOT/2-92);
 for(unsigned i=0;i<6;i++){t+=30;r=at(40+.01);tu_show_reading(&s,&r,4400,t);tu_show_view(&s,t,&v);assert(v.tuned==(i>=3));}   /* one until the middle one is in, then three in a row */
 assert(v.cents==1&&v.way==0);
 for(unsigned i=0;i<4;i++){t+=30;r=at(40+.035);tu_show_reading(&s,&r,4400,t);}tu_show_view(&s,t,&v);assert(v.tuned);             /* 3.5 cents: stays in */
 for(unsigned i=0;i<2;i++){t+=30;r=at(40+.06);tu_show_reading(&s,&r,4400,t);}tu_show_view(&s,t,&v);assert(!v.tuned&&v.way==1&&v.cents==6);
 t+=30;r=at(45);assert(!tu_show_reading(&s,&r,4400,t));tu_show_view(&s,t,&v);assert(v.letter=='E');t+=30;assert(tu_show_reading(&s,&r,4400,t));tu_show_view(&s,t,&v);assert(v.letter=='A'&&v.octave==2);
 t+=30;r=at(45.57);tu_show_reading(&s,&r,4400,t);t+=30;tu_show_reading(&s,&r,4400,t);t+=30;tu_show_reading(&s,&r,4400,t);tu_show_view(&s,t,&v);assert(v.letter=='A'&&!v.sharp&&v.cents==50&&v.dot_x==TU_MID_X-TU_DOT/2+200);
 r=at(45.65);t+=30;tu_show_reading(&s,&r,4400,t);t+=30;tu_show_reading(&s,&r,4400,t);tu_show_view(&s,t,&v);assert(v.letter=='A'&&v.sharp&&v.cents==-35);
 tu_show_view(&s,t+TU_FADE_MS-1,&v);assert(v.state==TU_SHOW_NOTE);tu_show_view(&s,t+TU_FADE_MS,&v);assert(v.state==TU_SHOW_HELD&&v.letter=='A'&&v.cents==-35);
 tu_show_view(&s,t+TU_HOLD_MS,&v);assert(v.state==TU_SHOW_PLAY);
 r=(TUReading){.kind=TU_MIXED,.period=100u<<16};for(unsigned i=0;i<10;i++){t+=30;assert(!tu_show_reading(&s,&r,4400,t));tu_show_view(&s,t,&v);assert(v.state==TU_SHOW_PLAY);}t+=30;tu_show_reading(&s,&r,4400,t);tu_show_view(&s,t,&v);assert(v.state==TU_SHOW_TWO&&!v.letter);
 r=at(59);t+=30;assert(tu_show_reading(&s,&r,4400,t));tu_show_view(&s,t,&v);assert(v.state==TU_SHOW_NOTE&&v.letter=='B'&&v.octave==3);
 r=at(59);tu_show_init(&s);assert(tu_show_reading(&s,&r,4420,t));tu_show_view(&s,t,&v);assert(v.cents==-8);
 r=(TUReading){.kind=TU_PITCH_OK,.period=5};assert(!tu_show_reading(&s,&r,4400,t)&&!tu_show_reading(NULL,&r,4400,t)&&!tu_show_reading(&s,NULL,4400,t));
 const TIORect w=tu_words_rect(),l=tu_line_rect(),n=tu_note_rect();
 assert(tio_rect_in_band(TIO_SURFACE_PAGE,TIO_BAND_T,w)&&tio_rect_in_band(TIO_SURFACE_PAGE,TIO_BAND_M,l)&&tio_rect_in_band(TIO_SURFACE_PAGE,TIO_BAND_B,n)&&tio_rect_in_core(w)&&tio_rect_in_core(l)&&tio_rect_in_core(n));
 assert(TU_MID_X-TU_DOT/2-50*TU_PX_CENT>=TIO_CORE_X0&&TU_MID_X+TU_DOT/2+50*TU_PX_CENT<=TIO_CORE_X1);
 puts("page: names, cents, in tune, held, two strings, bands");
}
/* Six strings plucked one after another from low to high, none of them muted, from sound to page. fade: seconds to 1/e.
 * named: every string's name is there within 130 ms of its pluck, and stays. Otherwise the others ring too loud: at most 0.5 s after
 * the pluck the old name is gone, and "Mute the other strings" is there until the next one. */
static void after_each_other(double fade,unsigned gap,bool named){
 static const double hertz[6]={82.4069,110,146.8324,195.9977,246.9417,329.6276},mix[4][8]={{1,.5,.3,.2,.1},{.2,1,.8,.6,.4,.3,.2,.1},{.05,1,.9,.7,.5,.4,.3,.3},{.3,.4,1,.6,.3,.2}};
 static const uint8_t midi[6]={40,45,50,55,59,64};static TUPitch p;int worst=0;
 for(unsigned m=0;m<4;m++){
  TUShow s;TUView v;TUReading r;tu_pitch_init(&p);tu_show_init(&s);double power=0;uint32_t seed=3;for(unsigned h=0;h<8;h++)power+=mix[m][h]*mix[m][h]/2;
  for(unsigned b=0;b<6*gap/30;b++){
   int16_t x[TU_HOP];const unsigned n=b*30/gap;
   for(unsigned i=0;i<TU_HOP;i++){
    double y=0;for(unsigned k=0;k<=n;k++){const double t=(b*(double)TU_HOP+i)/TU_RATE-k*(gap/1000.0);if(t<0)continue;
     for(unsigned h=0;h<8;h++)if(mix[m][h]>0)y+=mix[m][h]*sin(6.283185307179586*hertz[k]*(h+1)*t+h+k)*exp(-t/fade*(1+.15*h))*(1-exp(-t/.002));}
    seed=seed*1664525u+1013904223u;x[i]=(int16_t)floor(2000/sqrt(power)*y+((double)(seed>>16)/32768-1)*17+.5);
   }
   const uint32_t now=(b+1)*30,past=now-n*gap;assert(tu_pitch_push(&p,x,TU_HOP,&r)==1);tu_show_reading(&s,&r,4400,now);tu_show_view(&s,now,&v);
   const bool right=v.letter&&s.midi==midi[n];
   if(named){if(past>130){if(!right){fprintf(stderr,"fade %.1f s, mixture %u, string %u, %u ms after its pluck: state %u, note %u\n",fade,m,n,past,v.state,s.midi);abort();}if(abs(v.cents)>worst)worst=abs(v.cents);}}
   else if(n&&past>500)assert(right||v.state==TU_SHOW_TWO);
  }
 }
 if(named)printf("one after another, fade %.1f s, every %u ms: all named, at most %d cents off\n",fade,gap,worst);
 else printf("one after another, fade %.1f s, every %u ms: no old name after 0.5 s, \"Mute the other strings\"\n",fade,gap);
 assert(worst<=4);
}
int main(void){words();every_end();reader();show();after_each_other(1.2,1980,true);after_each_other(2.5,3990,true);after_each_other(2.5,1980,false);puts("PASS tuner page and session");}
