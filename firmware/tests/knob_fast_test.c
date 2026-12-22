/* The fast-turn rule (common-v1/knob_fast.h) over turn sequences. Host only.
 * The sequences are made up in the shape the menu's knob hook gets them: one sum of raw counts per knob poll, 16 ms apart, with a
 * hand's uneven speed. They are not recordings. The list under the rule is a model of stock 1.0.7.22's app list as read from its
 * code: 0.0017 tiles a count, half of that for the second tile of a turn, the position set to the new tile whenever the tile
 * changes (so a tile is about 294 counts, the second one 588), the remainder dropped after 100 ms of rest, clamped ends. */
#include "../src/common-v1/knob_fast.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
typedef struct {int gap,delta;} Event;
#define N(a) (int)(sizeof a/sizeof *a)
/* One careful notch: about 600 counts in 0.4 s. */
static const Event NOTCH[]={{16,9},{16,14},{16,21},{16,28},{16,33},{16,38},{16,40},{16,41},{16,40},{16,39},{16,37},{16,35},{16,33},{16,30},{16,28},{16,26},{16,24},{16,21},{16,18},{16,15},{16,12},{16,10},{16,6},{16,3}};
/* A steady read through the list: about 1600 counts a second for 1 s. */
static const Event STEADY[]={{16,12},{16,20},{16,26},{16,28},{16,27},{16,29},{16,28},{16,26},{16,27},{16,29},{16,30},{16,28},{16,27},{16,26},{16,28},{16,29},{16,27},{16,28},{16,26},{16,27},{16,29},{16,28},{16,28},{16,27},{16,26},{16,28},{16,30},{16,28},{16,27},{16,29},
 {16,28},{16,26},{16,27},{16,29},{16,30},{16,28},{16,27},{16,26},{16,28},{16,29},{16,27},{16,28},{16,26},{16,27},{16,29},{16,28},{16,28},{16,27},{16,26},{16,28},{16,30},{16,28},{16,27},{16,29},{16,28},{16,24},{16,18},{16,12},{16,8},{16,4}};
/* A flick of the finger: about 1300 counts in 0.3 s. */
static const Event FLICK[]={{16,18},{16,41},{16,66},{16,84},{16,97},{16,104},{16,108},{16,107},{16,104},{16,99},{16,93},{16,85},{16,76},{16,66},{16,55},{16,42},{16,29},{16,17},{16,8}};
/* Three flicks for three apps, the pauses between them set by the test. */
enum {FLICKS=3*N(FLICK)};
/* A spin: about 3900 counts in 0.8 s. */
static const Event SPIN[]={{16,20},{16,48},{16,70},{16,85},{16,94},{16,98},{16,96},{16,99},{16,97},{16,95},{16,98},{16,100},{16,97},{16,96},{16,94},{16,97},{16,99},{16,98},{16,96},{16,95},{16,97},{16,98},{16,96},{16,94},{16,95},{16,97},{16,99},{16,98},{16,96},{16,94},
 {16,97},{16,95},{16,98},{16,97},{16,96},{16,94},{16,92},{16,90},{16,86},{16,80},{16,72},{16,62},{16,50},{16,38},{16,26},{16,15},{16,8},{16,4}};
/* A slow turn while the screen stalls for 300 ms: the waiting samples come as three quick sums. */
static const Event STALL[]={{16,20},{16,21},{16,20},{16,20},{16,19},{16,20},{300,160},{5,160},{5,55},{16,20},{16,21},{16,20},{16,20},{16,18},{16,12},{16,6}};

/* ---- stock's app list ---- */
typedef struct {double at;int index,count,moved;bool flip;} List;
static void list_move(List *l,int delta){
 if(delta>=-1&&delta<=1)return;
 l->at+=(l->flip?-delta:delta)*0.0017*(l->moved==1?.5:1);
 double p=l->at<0?0:l->at>l->count-1?l->count-1:l->at;int i=(int)(p+.5);
 if(i!=l->index){l->moved=l->moved||abs(i-l->index)>1?2:1;l->index=i;l->at=i;}   /* as in stock: the position is the new tile's */
}
static void list_rest(List *l){l->at=l->index;l->moved=0;}
static void feed(TKFast *s,List *l,uint32_t *now,const Event *e,int n,int sign,unsigned level){
 for(int k=0;k<n;k++){
  *now+=(uint32_t)e[k].gap;if(e[k].gap>=100)list_rest(l);
  const int d=sign*e[k].delta,more=tkf_counts(s,d,*now,level,l->index,l->count);
  assert(!more||(more>0)==(d>0));assert(abs(more)<=(int)level*abs(d));   /* the same way, at most three for one */
  list_move(l,d+more);
  if(more)assert(l->at>=-1e-6&&l->at<=l->count-1+1e-6);   /* an event with an extra never passes the end */
  assert(l->index>=0&&l->index<l->count);
 }
}
/* The same turn, once as stock gets it and once with the rule; returns how far the rule got. */
static int go(const Event *e,int n,int sign,unsigned level,int count,int start,bool flip){
 TKFast s={0};List l={.at=start,.index=start,.count=count,.flip=flip};uint32_t now=UINT32_MAX-200;   /* the clock wraps inside the turn */
 feed(&s,&l,&now,e,n,sign,level);return abs(l.index-start);
}

static void exact_when_slow(void){
 for(unsigned level=0;level<TKF_LEVELS;level++)for(int sign=-1;sign<=1;sign+=2){
  const int start=sign>0?0:18;
  assert(go(NOTCH,N(NOTCH),sign,level,19,start,false)==go(NOTCH,N(NOTCH),sign,TKF_OFF,19,start,false));
  assert(go(STEADY,N(STEADY),sign,level,19,start,false)==go(STEADY,N(STEADY),sign,TKF_OFF,19,start,false));
 }
 /* and not one count is added to a slow turn, at any constant speed up to 2300 counts a second */
 for(int per=10;per<=36;per++){TKFast s={0};uint32_t now=5000;int travelled=0;
  for(int k=0;k<200;k++){now+=16;travelled+=per;assert(!tkf_counts(&s,per,now,TKF_STRONG,travelled/294%40,64));}}
}
static void further_when_fast(void){
 /* tiles moved from the first of 40: Off, Normal, Strong (worked out with a separate model of the rule and the list, in Python) */
 const int flick[]={3,3,3},spin[]={9,15,16};   /* a quick flick moves as far as today, at every level */
 for(unsigned level=0;level<TKF_LEVELS;level++){
  assert(go(FLICK,N(FLICK),1,level,40,0,false)==flick[level]);assert(go(SPIN,N(SPIN),1,level,40,0,false)==spin[level]);
  assert(go(SPIN,N(SPIN),-1,level,40,39,false)==spin[level]);                /* the other way: the same */
  assert(go(SPIN,N(SPIN),-1,level,40,0,true)==spin[level]);                  /* stock reverses the knob: the same */
 }
 /* The flick at any size up to 1.3 times this one, about 1700 counts: as today. */
 for(int size=20;size<=130;size++){
  Event e[N(FLICK)];for(int k=0;k<N(FLICK);k++){e[k]=FLICK[k];e[k].delta=e[k].delta*size/100;}
  for(unsigned level=1;level<TKF_LEVELS;level++)assert(go(e,N(FLICK),1,level,40,0,false)==go(e,N(FLICK),1,TKF_OFF,40,0,false));
 }
 /* Three flicks with a rest stock sees between them: each starts stock's turn over, so each is exact here too. */
 for(int rest=TKF_PAUSE_MS+1;rest<=400;rest++){
  Event e[FLICKS];for(int k=0;k<FLICKS;k++){e[k]=FLICK[k%N(FLICK)];if(k&&k%N(FLICK)==0)e[k].gap=rest;}
  for(unsigned level=0;level<TKF_LEVELS;level++)assert(go(e,FLICKS,1,level,40,0,false)==9);
 }
}
static void never_past_the_end(void){
 for(int count=TKF_LONG;count<=64;count++)for(unsigned level=1;level<TKF_LEVELS;level++)for(int start=0;start<count;start++){
  int far=go(SPIN,N(SPIN),1,level,count,start,false),near=go(SPIN,N(SPIN),-1,level,count,start,false);
  assert(far<=count-1-start&&near<=start);                                   /* feed() checks each event; the list clamps */
 }
 /* at the last item, and half an item before it, nothing is added */
 TKFast s={0};uint32_t now=100;for(int i=0;i<30;i++){now+=16;(void)tkf_counts(&s,90,now,TKF_STRONG,i<10?10:11,20);}
 assert(s.gear==3&&s.way==1);now+=16;assert(tkf_counts(&s,90,now,TKF_STRONG,18,20)==180);   /* one to go: 588/2-90 = 204 left */
 now+=16;assert(tkf_counts(&s,150,now,TKF_STRONG,18,20)==144);                /* cut to what is left */
 now+=16;assert(tkf_counts(&s,90,now,TKF_STRONG,19,20)==0);
}
static void turning_back(void){
 for(unsigned level=1;level<TKF_LEVELS;level++){
  TKFast s={0};List l={.at=20,.index=20,.count=40};uint32_t now=1;feed(&s,&l,&now,SPIN,36,1,level);assert(s.gear>1);
  now+=16;assert(tkf_counts(&s,-95,now,level,l.index,l.count)==0&&s.gear==1&&!s.way&&s.turn==-1);   /* the first event back is exact */
  /* and stays so until the list has moved TKF_EXACT items that way */
  for(int k=0;k<20;k++){now+=16;assert(tkf_counts(&s,-95,now,level,l.index,l.count)==0);}
  for(int k=1;k<TKF_EXACT;k++){now+=16;assert(tkf_counts(&s,-95,now,level,l.index-k,l.count)==0);}
  now+=16;assert(tkf_counts(&s,-95,now,level,l.index-TKF_EXACT,l.count)<0);
  /* a small twitch back is jitter: it neither adds nor ends the turn */
  const TKFast was=s;now+=16;assert(tkf_counts(&s,8,now,level,l.index-TKF_EXACT,l.count)==0&&s.on&&s.at==was.at&&s.speed==was.speed&&s.gear==was.gear&&s.turn==was.turn&&s.way==was.way&&s.moved==was.moved);
 }
}
static void pauses(void){
 TKFast s={0};List l={.count=40};uint32_t now=1;feed(&s,&l,&now,SPIN,30,1,TKF_STRONG);assert(s.gear>1);
 TKFast kept=s;uint32_t t=now+TKF_PAUSE_MS;(void)tkf_counts(&kept,90,t,TKF_STRONG,l.index,40);assert(kept.gear==1&&kept.moved==TKF_EXACT);   /* slowed down, the same turn */
 kept=s;t=now+TKF_PAUSE_MS+1;assert(!tkf_counts(&kept,90,t,TKF_STRONG,l.index,40)&&!kept.way&&!kept.moved&&!kept.speed);                    /* a new turn */
 tkf_stop(&s);assert(!s.on);now+=16;assert(!tkf_counts(&s,90,now,TKF_STRONG,l.index,40)&&!s.way);                              /* a press */
 tkf_stop(NULL);
}
static void exact_callers(void){
 /* off, a short list, an impossible index, a huge delta, no state: nothing is added and the turn is forgotten */
 const struct {int delta;unsigned level;int index,count;} odd[]={{90,TKF_OFF,5,40},{90,TKF_LEVELS,5,40},{90,TKF_STRONG,5,TKF_LONG-1},{90,TKF_STRONG,-1,40},{90,TKF_STRONG,40,40},
  {90,TKF_STRONG,5,0},{TKF_COUNT_MAX+1,TKF_STRONG,5,40},{INT32_MAX,TKF_STRONG,5,40},{INT32_MIN,TKF_STRONG,5,40}};
 for(int k=0;k<N(odd);k++){
  TKFast s={0};List l={.count=40};uint32_t now=1;feed(&s,&l,&now,SPIN,30,1,TKF_STRONG);assert(s.on&&s.gear>1);
  assert(!tkf_counts(&s,odd[k].delta,now+16,odd[k].level,odd[k].index,odd[k].count)&&!s.on);
 }
 assert(!tkf_counts(NULL,90,1,TKF_STRONG,5,40)&&tkf_steps(NULL,true,1,TKF_STRONG,40)==1);
 /* one big event (the phone remote sends a whole step at once) starts a turn and adds nothing */
 TKFast s={0};for(uint32_t now=1000;now<9000;now+=400)assert(!tkf_counts(&s,400,now,TKF_STRONG,5,40));
 /* the stall: at most one tile more than stock, whatever the level */
 for(unsigned level=1;level<TKF_LEVELS;level++)assert(go(STALL,N(STALL),1,level,40,0,false)<=go(STALL,N(STALL),1,TKF_OFF,40,0,false)+1);
 /* an endless list does not overflow the bound */
 TKFast e={0};uint32_t now=1;for(int k=0;k<100;k++){now+=16;int m=tkf_counts(&e,TKF_COUNT_MAX,now,TKF_STRONG,k,INT32_MAX);assert(m>=0&&m<=2*TKF_COUNT_MAX);}
}
/* ---- a list whose ends are joined ----
 * What menu10.c m8_hook_knob does over stock's step, for the rule alone (the hook itself runs in tmg9_wheel_hook_test.c). Stock's sum runs on past
 * an end while the index stays, so half a tile past it is where stock would take the next tile. */
static int past(const List *l){return l->at>=l->count-.5?1:l->at<=-.5?-1:0;}
static void feed_ends(TKFast *s,TKFEnd *e,List *l,uint32_t *now,const Event *ev,int n,int sign,unsigned level,int *wraps){
 for(int k=0;k<n;k++){
  *now+=(uint32_t)ev[k].gap;if(ev[k].gap>=100)list_rest(l);
  const int d=sign*ev[k].delta,was=past(l);
  tkf_end_turn(e,d,*now,l->index);list_move(l,d+tkf_counts(s,d,*now,level,l->index,l->count));
  const int p=past(l);
  if(p&&p!=was&&l->count>1&&!tkf_end_held(e)){l->index=p>0?0:l->count-1;l->at=l->index;l->moved=1;tkf_stop(s);tkf_end_stop(e);++*wraps;}
 }
}
/* One turn from rest over a list of `count`: where it ends; *wraps: how often it went over an end. */
static int round_from(const Event *ev,int n,int sign,unsigned level,int count,int start,bool flip,int *wraps){
 TKFast s={0};TKFEnd e={0};List l={.at=start,.index=start,.count=count,.flip=flip};uint32_t now=UINT32_MAX-200;*wraps=0;
 feed_ends(&s,&e,&l,&now,ev,n,sign,level,wraps);return l.index;
}
/* n events of `size` counts, 16 ms apart, after a first gap of `rest`. */
enum {RUN=400};static Event RUNS[RUN];
static const Event *run_of(int n,int size,int rest){assert(n<=RUN);for(int k=0;k<n;k++)RUNS[k]=(Event){k?16:rest,size};return RUNS;}
#define ROUND(ev,n,sign,level,start,to,times) do{int w_,at_=round_from(ev,n,sign,level,15,start,false,&w_);assert(at_==(to)&&w_==(times));}while(0)
static void joined_ends(void){
 int w;
 for(unsigned level=0;level<TKF_LEVELS;level++){
  /* one careful notch on an end app: the app at the other end, no further */
  ROUND(NOTCH,N(NOTCH),1,level,14,0,1);ROUND(NOTCH,N(NOTCH),-1,level,0,14,1);
  /* a steady slow turn goes on over the end */
  static const int steady[]={0,0,1,3};for(int k=0;k<4;k++)ROUND(STEADY,N(STEADY),1,level,11+k,steady[k],1);
  /* a flick that reaches the end stops there; one that starts on the end app goes over it */
  for(int start=11;start<14;start++)ROUND(FLICK,N(FLICK),1,level,start,14,0);
  ROUND(FLICK,N(FLICK),1,level,14,2,1);
  /* a spin: it stops at the end at every setting, Off too, and goes round once when it starts on the end app */
  static const int spin[]={8,13,14};
  for(int start=0;start<14;start++)ROUND(SPIN,N(SPIN),1,level,start,level||start>4?14:9+start,0);
  ROUND(SPIN,N(SPIN),1,level,14,spin[level],1);
  /* both ways, stock's reversed knob, any length: a notch on the end app is one app, a flick three */
  for(int count=5;count<=64;count++)for(int sign=-1;sign<=1;sign+=2)for(int flip=0;flip<2;flip++){
   const bool up=(sign>0)!=(flip>0);const int from=up?count-1:0;
   assert(round_from(NOTCH,N(NOTCH),sign,level,count,from,flip,&w)==(up?0:count-1)&&w==1);
   assert(round_from(FLICK,N(FLICK),sign,level,count,from,flip,&w)==(up?2:count-3)&&w==1);
  }
  /* the screen stands still for t ms in a spin and the waiting counts come as one sum: still the same turn, so it stops at the end */
  static const int still[]={100,120,150,200,300,400};
  for(int k=0;k<N(still);k++){Event ev[N(SPIN)];for(int j=0;j<N(SPIN);j++)ev[j]=SPIN[j];ev[20]=(Event){still[k],95*still[k]/16};ROUND(ev,N(ev),1,level,10,14,0);}
 }
 /* a turn that never slows down: fast, it stays at the first end it reaches; slow, it goes round and round, app by app */
 ROUND(run_of(RUN,100,16),RUN,1,TKF_NORMAL,3,14,0);ROUND(run_of(RUN,100,16),RUN,1,TKF_NORMAL,14,14,1);
 ROUND(run_of(RUN,30,16),RUN,1,TKF_NORMAL,3,10,2);
 {TKFast s={0};TKFEnd e={0};List l={.at=3,.index=3,.count=15};uint32_t now=1;w=0;const Event *slow=run_of(RUN,30,16);
  for(int k=0;k<RUN;k++){const int was=l.index;feed_ends(&s,&e,&l,&now,slow+k,1,1,TKF_NORMAL,&w);assert(l.index==was||l.index==(was+1)%15);}assert(w==2);}
 /* a fast turn that slows down is held for as long as it lasts */
 {TKFast s={0};TKFEnd e={0};List l={.at=8,.index=8,.count=15};uint32_t now=1;w=0;feed_ends(&s,&e,&l,&now,SPIN,40,1,TKF_NORMAL,&w);feed_ends(&s,&e,&l,&now,run_of(200,20,16),200,1,TKF_NORMAL,&w);assert(l.index==14&&!w&&tkf_end_held(&e));}
 /* the next turn goes on: from 100 ms of rest, not before */
 static const int rests[]={16,50,99,100,101,116,200,400};
 for(int k=0;k<N(rests);k++){TKFast s={0};TKFEnd e={0};List l={.at=8,.index=8,.count=15};uint32_t now=1;w=0;feed_ends(&s,&e,&l,&now,SPIN,N(SPIN),1,TKF_NORMAL,&w);assert(l.index==14&&!w);
  Event ev[N(FLICK)];for(int j=0;j<N(FLICK);j++)ev[j]=FLICK[j];ev[0].gap=rests[k];feed_ends(&s,&e,&l,&now,ev,N(ev),1,TKF_NORMAL,&w);assert(l.index==(rests[k]<100?14:2)&&w==(rests[k]>=100));}
 /* and so does a very slow one, whose events are all within the noise */
 {TKFast s={0};TKFEnd e={0};List l={.at=8,.index=8,.count=15};uint32_t now=1;w=0;feed_ends(&s,&e,&l,&now,SPIN,N(SPIN),1,TKF_NORMAL,&w);feed_ends(&s,&e,&l,&now,run_of(71,5,1000),71,1,TKF_NORMAL,&w);assert(l.index==0&&w==1);}
}
static bool same(const TKFEnd *a,const TKFEnd *b){return a->at==b->at&&a->seen==b->seen&&a->speed==b->speed&&a->turn==b->turn&&a->on==b->on&&a->moved==b->moved&&a->fast==b->fast;}
static void joined_ends_state(void){
 tkf_end_turn(NULL,90,1,0);tkf_end_stop(NULL);assert(!tkf_end_held(NULL));TKFEnd none={0};assert(!tkf_end_held(&none));
 /* a fast turn that moved the list */
 TKFEnd e={0};uint32_t now=1;for(int k=0;k<12;k++){now+=16;tkf_end_turn(&e,90,now,5+k/3);}assert(tkf_end_held(&e));
 TKFEnd was=e;tkf_end_turn(&e,1,now+16,9);tkf_end_turn(&e,-1,now+16,9);tkf_end_turn(&e,0,now+16,9);assert(same(&e,&was));   /* stock drops these */
 e=was;tkf_end_turn(&e,-TKF_NOISE,now+16,8);assert(tkf_end_held(&e)&&e.turn==1&&e.at==now+16);                                /* a twitch back: the same turn, kept alive */
 e=was;tkf_end_turn(&e,-TKF_NOISE-1,now+16,8);assert(!tkf_end_held(&e)&&e.on&&e.turn==-1&&!e.fast&&!e.moved&&!e.speed);         /* a turn back */
 static const int32_t huge[]={INT32_MIN,INT32_MAX,TKF_COUNT_MAX+1,-TKF_COUNT_MAX-1};
 for(int k=0;k<N(huge);k++){e=was;tkf_end_turn(&e,huge[k],now+16,8);assert(!tkf_end_held(&e)&&e.on&&e.turn==(huge[k]<0?-1:1));}
 /* after 100 ms: a rest, unless the event is fast over that gap too */
 e=was;tkf_end_turn(&e,249,now+100,8);assert(!tkf_end_held(&e));e=was;tkf_end_turn(&e,250,now+100,8);assert(tkf_end_held(&e));
 e=was;tkf_end_turn(&e,20,now+TKF_PAUSE_MS,8);assert(tkf_end_held(&e));
 e=was;tkf_end_stop(&e);assert(!tkf_end_held(&e));
 /* fast alone is not enough: a turn that has not moved the list is on the app it started from */
 TKFEnd f={0};for(int k=0;k<12;k++){now+=16;tkf_end_turn(&f,90,now,14);}assert(f.fast&&!f.moved&&!tkf_end_held(&f));
}
static unsigned steps(int gap,int n,unsigned level,unsigned stops,unsigned *last){
 TKFast s={0};unsigned sum=0;uint32_t now=UINT32_MAX-300;for(int k=0;k<n;k++){now+=(uint32_t)gap;*last=tkf_steps(&s,true,now,level,stops);assert(*last>=1&&*last<=level+1u);sum+=*last;if(k<2)assert(*last==1);}return sum;
}
static void ready_made_steps(void){
 unsigned last;
 /* stock's reader gives a step at 120 ms + the time of 375 counts. Six steps: */
 for(int gap=330;gap<=600;gap+=30)for(unsigned level=0;level<TKF_LEVELS;level++){assert(steps(gap,6,level,40,&last)==6);}   /* under 1800 counts a second: exact */
 assert(steps(240,6,TKF_NORMAL,40,&last)==10&&last==2);assert(steps(240,6,TKF_STRONG,40,&last)==10&&last==2);              /* 1 1 2 2 2 2 */
 assert(steps(190,6,TKF_NORMAL,40,&last)==10&&last==2);assert(steps(190,6,TKF_STRONG,40,&last)==13&&last==3);              /* 1 1 2 3 3 3 */
 assert(steps(16,6,TKF_STRONG,40,&last)==13);assert(steps(0,6,TKF_STRONG,40,&last)==13);                                  /* no division by nothing */
 assert(steps(190,6,TKF_OFF,40,&last)==6&&steps(190,6,TKF_STRONG,TKF_LONG-1,&last)==6&&steps(190,6,TKF_LEVELS,40,&last)==6);
 /* turning back, a pause and a press are exact again, for two steps */
 for(int how=0;how<3;how++){
  TKFast s={0};uint32_t now=1000;for(int k=0;k<6;k++){now+=190;(void)tkf_steps(&s,true,now,TKF_STRONG,40);}assert(s.gear==3);
  const bool forward=how!=0;now+=how==1?TKF_STEP_PAUSE_MS+1:190;if(how==2)tkf_stop(&s);
  assert(tkf_steps(&s,forward,now,TKF_STRONG,40)==1&&!tkf_was_fast(&s));now+=190;assert(tkf_steps(&s,forward,now,TKF_STRONG,40)==1);now+=190;assert(tkf_steps(&s,forward,now,TKF_STRONG,40)==2);
 }
 /* slowing down ends it at once, and the turn is still the one that was fast (the board does not let it leave the selection) until it ends */
 TKFast s={0};uint32_t now=1000;for(int k=0;k<6;k++){now+=190;(void)tkf_steps(&s,true,now,TKF_STRONG,40);}
 for(int k=0;k<3;k++){now+=400;assert(tkf_steps(&s,true,now,TKF_STRONG,40)==1&&tkf_was_fast(&s));}
 now+=TKF_STEP_PAUSE_MS+1;assert(tkf_steps(&s,true,now,TKF_STRONG,40)==1&&!tkf_was_fast(&s));
 for(int k=0;k<12;k++){now+=400;assert(tkf_steps(&s,true,now,TKF_STRONG,40)==1&&!tkf_was_fast(&s));}                       /* a turn that never was */
 for(int k=0;k<6;k++){now+=190;(void)tkf_steps(&s,true,now,TKF_STRONG,40);}assert(tkf_was_fast(&s));
 now+=190;assert(tkf_steps(&s,true,now,TKF_OFF,40)==1&&!tkf_was_fast(&s)&&!tkf_was_fast(NULL));
}
int main(void){
 exact_when_slow();further_when_fast();never_past_the_end();turning_back();pauses();exact_callers();joined_ends();joined_ends_state();ready_made_steps();
 puts("PASS knob fast turns: slow turns, the start of a turn, a turn back, a pause, a press, a remote step and short lists are exact; fast turns go further by the setting and never past the end; a list with joined ends goes on from a slow or a new turn and holds a fast one");
 return 0;
}
