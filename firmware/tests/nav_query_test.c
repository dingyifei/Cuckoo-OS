/* The navigation QUERY on a running route: it is answered and nothing else. The phone sends one after every accepted START, also without map
 * data (nav(15a)), to glasses that are out already, so this holds the runtime to it.
 * Two runtimes get the same route at the same times. One also gets QUERYs. After each, its whole state must equal the other's, which only had
 * its regular tick, but for the sequence, digest and last result of the packet itself, and the page and the display must have been asked for
 * the same things. Then both go on: updates, a closed page, silence until the route ends. */
#include "navigation-runtime-v1/nav_runtime.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
typedef struct {char log[4096];unsigned n;} Calls;
static void note(void *c,char k){Calls *l=c;assert(l->n<sizeof l->log-1);l->log[l->n++]=k;}
static bool available(void *c){note(c,'a');return true;}
static bool enter(void *c,const TNScene *s){(void)s;note(c,'e');return true;}
static bool render(void *c,const TNScene *s,bool stale){(void)s;note(c,stale?'S':'r');return true;}
static bool power(void *c,enum TNPower p){note(c,(char)('0'+p));return true;}
static void leave(void *c){note(c,'l');}
static TNRuntime with,without;static Calls a,b;static TNUI ua,ub;static unsigned asked,seq_a,seq_b;
static bool same(void){TNRuntime x=with;x.sequence=without.sequence;x.digest=without.digest;x.last_result=without.last_result;
 return !memcmp(&x,&without,sizeof x)&&a.n==b.n&&!memcmp(a.log,b.log,a.n);}
static TNReply send(TNRuntime *r,TNUI *u,enum TNOp op,uint32_t seq,const TNScene *s,uint32_t now){uint8_t p[TN_PACKET_MAX];size_t n=tn_encode(p,sizeof p,op,50,seq,s);assert(n);return tn_receive(r,u,p,n,now,true);}
static void both(enum TNOp op,const TNScene *s,uint32_t now){TNReply x=send(&with,&ua,op,++seq_a,s,now),y=send(&without,&ub,op,++seq_b,s,now);assert(x.result==y.result&&x.result==TN_OK&&same());}
static void query(uint32_t now){TNReply q=send(&with,&ua,TN_QUERY,++seq_a,NULL,now);tn_tick(&without,&ub,now);asked++;
 assert(q.sid==50&&q.sequence==seq_a&&q.active==without.active&&q.awake==without.awake&&q.stale==without.stale);
 assert(q.result==(without.active?TN_OK:with.active?TN_UI_FAILED:q.result));assert(same());}
static void run(enum TNMode mode,bool close){
 memset(&a,0,sizeof a);memset(&b,0,sizeof b);tn_init(&with);tn_init(&without);ua=(TNUI){.ctx=&a,.available=available,.enter=enter,.render=render,.power=power,.leave=leave};ub=ua;ub.ctx=&b;seq_a=seq_b=0;
 TNScene s;memset(&s,0,sizeof s);s.icon=TN_RIGHT;s.mode=mode;s.distance_m=500;s.remaining_m=1200;strcpy(s.road,"Battery Street");strcpy(s.turn,"Turn right");
 uint32_t now=1000;both(TN_START,&s,now);unsigned before=a.n;
 query(now+300);assert(a.n==before&&with.sid==50&&!memcmp(&with.scene,&s,sizeof s));   /* right after the START: no call at all, the route as sent */
 assert(send(&with,&ua,TN_QUERY,seq_a,NULL,now+350).result==TN_OK&&same());tn_tick(&without,&ub,now+350);   /* the same file twice */
 for(unsigned i=0;i<20;i++){now+=1000;s.distance_m-=10;both(TN_UPDATE,&s,now);query(now+100);}
 if(close){assert(tn_detach(&with,&ua)&&tn_detach(&without,&ub)&&same());query(now+200);assert(with.hidden);now+=1000;s.distance_m-=10;both(TN_UPDATE,&s,now);query(now+100);
  assert(tn_attach(&with,&ua,now+200)&&tn_attach(&without,&ub,now+200)&&same());query(now+300);}
 /* Silence: QUERYs keep neither the link nor the route nor the display. Each of these times has its own event in the twin. */
 bool dark=false;for(uint32_t t=1000;t<=200000&&without.active;t+=1000){query(now+t);dark|=without.active&&!without.awake;}
 assert(with.active==without.active);if(mode==TN_SMART&&without.active)assert(dark&&!with.awake);
}
int main(void){
 run(TN_SMART,false);run(TN_SMART,true);run(TN_ALWAYS,false);run(TN_ALWAYS,true);
 /* The other way round, so that the comparison is known to see something: a heartbeat does move the link timer. */
 TNScene s;memset(&s,0,sizeof s);s.icon=TN_RIGHT;strcpy(s.turn,"x");memset(&a,0,sizeof a);memset(&b,0,sizeof b);tn_init(&with);tn_init(&without);seq_a=seq_b=0;both(TN_START,&s,1000);
 assert(send(&with,&ua,TN_HEARTBEAT,++seq_a,NULL,1300).result==TN_OK);tn_tick(&without,&ub,1300);assert(!same());
 printf("PASS nav query: %u QUERYs on a running, a closed and a silent route; state and page calls equal a twin that got none (but sequence, digest, last result)\n",asked);return 0;}
