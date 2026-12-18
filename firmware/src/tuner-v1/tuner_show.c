#include "tuner_show.h"
TIO_PAGES_CHECK;
static bool since(uint32_t now,uint32_t then,uint32_t ms){return (uint32_t)(now-then)>=ms;}
static int size(int v){return v<0?-v:v;}
void tu_show_init(TUShow *s){if(s)*s=(TUShow){0};}
static int middle(const TUShow *s){   /* of the last one, two or three */
 const int a=s->last[0],b=s->last[1],c=s->last[2];
 if(s->n<2)return a;
 if(s->n<3)return (a+b)/2;
 return a<b?(b<c?b:a<c?c:a):(a<c?a:b<c?c:b);
}
static void change(TUShow *s,unsigned midi,int cents){s->midi=(uint8_t)midi;s->last[0]=(int16_t)cents;s->n=1;s->good=0;s->tuned=false;s->next_n=0;}
static void add(TUShow *s,int cents){if(s->n<3)s->n++;s->last[2]=s->last[1];s->last[1]=s->last[0];s->last[0]=(int16_t)cents;}
bool tu_show_reading(TUShow *s,const TUReading *r,unsigned a4,uint32_t now){
 if(!s||!r)return false;
 if(r->kind==TU_MIXED){if(!s->mixing){s->mixing=true;s->mixed=now;}if(since(now,s->mixed,TU_TWO_MS)){s->state=TU_SHOW_TWO;s->n=0;s->tuned=false;s->heard=now;}return false;}
 s->mixing=false;
 TUNote note;if(r->kind!=TU_PITCH_OK||!tu_note(r->period,a4,&note))return false;
 const bool shown=s->state==TU_SHOW_NOTE||s->state==TU_SHOW_HELD;
 const int from=((int)note.midi-(int)s->midi)*25600+note.cents256;   /* from the note shown */
 if(shown&&s->n&&size(from)<=TU_KEEP_NOTE){s->next_n=0;add(s,from);}
 else if(!shown||!s->n)change(s,note.midi,note.cents256);
 else if(s->next_n&&s->next==note.midi)change(s,note.midi,note.cents256);
 else {s->next=note.midi;s->next_n=1;return false;}                  /* once may be a chance; twice is a new note */
 s->state=TU_SHOW_NOTE;s->heard=now;
 const int c=size(middle(s));
 if(c<=TU_IN){if(s->good<TU_IN_READINGS)s->good++;if(s->good>=TU_IN_READINGS)s->tuned=true;}
 else {s->good=0;if(c>TU_OUT)s->tuned=false;}
 return true;
}
void tu_show_view(TUShow *s,uint32_t now,TUView *v){
 if(!s||!v)return;
 if(s->state==TU_SHOW_NOTE&&since(now,s->heard,TU_FADE_MS))s->state=TU_SHOW_HELD;
 if(s->state!=TU_SHOW_PLAY&&since(now,s->heard,TU_HOLD_MS)){const bool mixing=s->mixing;const uint32_t mixed=s->mixed;tu_show_init(s);s->mixing=mixing;s->mixed=mixed;}
 *v=(TUView){.state=s->state,.dot_x=TU_MID_X-TU_DOT/2};
 if(s->state!=TU_SHOW_NOTE&&s->state!=TU_SHOW_HELD)return;
 static const char letters[12]={'C','C','D','D','E','F','F','G','G','A','A','B'};static const uint8_t sharps[12]={0,1,0,1,0,0,1,0,1,0,1,0};
 v->letter=letters[s->midi%12];v->sharp=sharps[s->midi%12]!=0;v->octave=(uint8_t)(s->midi>=12?s->midi/12-1:0);
 int c=middle(s);c=c>TU_EDGE?TU_EDGE:c<-TU_EDGE?-TU_EDGE:c;
 v->cents=(int8_t)((c+(c<0?-128:128))/256);v->tuned=s->tuned;v->way=(int8_t)(s->tuned?0:c<0?-1:1);
 v->dot_x=(int16_t)(TU_MID_X-TU_DOT/2+(c*TU_PX_CENT+(c<0?-128:128))/256);
}
