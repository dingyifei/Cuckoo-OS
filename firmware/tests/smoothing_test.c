#include "navigation-runtime-v1/nav_map.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
static void put16(uint8_t *p,int v){p[0]=(uint8_t)v;p[1]=(uint8_t)(v>>8);}
static void scene(TNRState *s){uint8_t b[44]={1,0,0,0,64,1,1,0,2,0};b[16]=2;b[18]=6;put16(b+24,-300);put16(b+26,-200);put16(b+28,-300);put16(b+30,400);b[32]=1;assert(tnr_receive(s,TNR_SCENE2,b,44,0));}
static void pose(TNRState *s,int x,int y,unsigned heading,unsigned speed,uint32_t now){uint8_t b[14]={1};put16(b+4,x);put16(b+6,y);put16(b+8,heading);put16(b+12,speed);assert(tnr_receive(s,TNR_POSE2,b,14,now));}
static TNRPose at(TNRState *s,uint32_t now){TNRPose p;assert(tnr_position(s,now,&p));return p;}
static bool same(TNRPose a,TNRPose b){return a.fine_x==b.fine_x&&a.fine_y==b.fine_y&&a.heading==b.heading&&a.rotated_x==b.rotated_x&&a.rotated_y==b.rotated_y;}
/* The page's tick every `step` ms from a position at `from` until the next one, drawing when a draw is due; `busy` ms in which the display takes no picture.
 * Returns the number of pictures; the last one drawn must show where the arrow stands from then on. */
static unsigned pictures(TNRState *s,uint32_t from,uint32_t until,uint32_t step,uint32_t busy){
 unsigned n=0;TNRPose last={0};
 for(uint32_t t=from;(int32_t)(until-t)>0;t+=step)if((uint32_t)(t-from)>=busy&&tnr_needs_draw(s,t)){last=at(s,t);tnr_presented(s,t);n++;}
 assert(n&&same(last,at(s,until)));return n;}
/* Standing still, with a position every 2.5 s: the map is drawn while the arrow still moves or turns, and then not again before the next position. */
static void standing(void){
 for(unsigned wrap=0;wrap<2;wrap++){uint32_t t=wrap?UINT32_MAX-4000:1000;TNRState s={.smooth=true};scene(&s);pose(&s,0,0,90,0,t);
  for(unsigned i=0;i<4;i++,t+=2500){if(i)pose(&s,0,0,90,0,t);assert(pictures(&s,t,t+2500,33,0)<=32);}             /* the same place: a second at most, not 75 */
  pose(&s,0,0,270,0,t);{unsigned n=pictures(&s,t,t+2500,33,0);assert(n>=55&&n<=62);}t+=2500;                       /* half a turn: two seconds */
  pose(&s,-60,0,270,0,t);assert(s.blend_ms>3000);assert(pictures(&s,t,t+4900,33,0)>90);t+=4900;   /* a long correction to its end */
  pose(&s,-60,0,0,0,t);assert(pictures(&s,t,t+2500,33,1500)==1);t+=2500;                                          /* a display busy past the end still gets the last picture */
  pose(&s,-60,0,0,0,t);assert(pictures(&s,t,t+2500,900,0)==3);t+=2500;                                            /* late ticks */
  tnr_presented(&s,t);assert(!tnr_needs_draw(&s,t+100)&&tnr_needs_draw(&s,t+2600));                                /* no position for 5 s: old, drawn once */
  pose(&s,-60,0,0,6,t+2600);tnr_presented(&s,t+2600);tnr_presented(&s,t+6000);assert(tnr_needs_draw(&s,t+6033));}  /* walking again: every tick, as before */
}
/* A phone that doesn't ask for the smooth map: a normal step glides from where the arrow stood; a jump of more than 400 is shown at once. */
static void plain(void){
 TNRState s={0};scene(&s);pose(&s,0,0,90,0,1000);pose(&s,100,40,90,0,2000);
 assert(at(&s,2000).p.x==0&&at(&s,2000).p.y==0);
 {TNRPoint p=at(&s,2000+TNR_BLEND_MS/2).p;assert(p.x==50&&p.y==20);}
 {TNRPoint p=at(&s,2000+TNR_BLEND_MS).p;assert(p.x==100&&p.y==40);}
 pose(&s,300,240,90,0,3000);assert(at(&s,3000).p.x==100&&at(&s,3000).p.y==40);   /* 400 in all: still a step */
 pose(&s,501,440,90,0,4000);assert(at(&s,4000).p.x==501&&at(&s,4000).p.y==440);
}
int main(void){
 standing();plain();
 TNRState s={.smooth=true};scene(&s);uint8_t raster[TNR_W*TNR_H];tnr_draw(&s,200,raster);unsigned width=0;for(unsigned x=20;x<80;x++)if(raster[60*TNR_W+x])width++;assert(width==5);
 pose(&s,0,0,90,6,1000);int last=at(&s,5000).p.x;pose(&s,8,0,90,6,5000);assert(at(&s,5000).p.x==last);
 for(uint32_t t=5000;t<=13000;t+=50){int x=at(&s,t).p.x;assert(x>=last);assert(x-last<=2);last=x;}
 pose(&s,1000,0,90,6,13000);int before=at(&s,13000).p.x;assert(before==last);assert(at(&s,13180).p.x-before<=5);assert(at(&s,14000).p.x-before<=23);
 assert(at(&s,21000).p.x==at(&s,22000).p.x);assert(at(&s,22000).p.x<=8192);
 pose(&s,at(&s,22000).p.x,0,180,6,22000);assert(at(&s,22180).heading<120&&at(&s,23000).heading==180);
 // Repeated corrections and uint32 timer wrap preserve monotonic movement.
 memset(&s,0,sizeof s);s.smooth=true;scene(&s);pose(&s,0,0,90,6,UINT32_MAX-3000);last=at(&s,500).p.x;pose(&s,5,0,90,6,500);for(unsigned t=500;t<2500;t+=50){int x=at(&s,t).p.x;assert(x>=last);last=x;}
 assert(tnr_receive(&s,TNR_CLEAR,NULL,0,3000)&&s.smooth&&!s.valid);
 // TMG4 mirror mode remains the legacy codec/math for a caps3 peer.
 memset(&s,0,sizeof s);scene(&s);pose(&s,0,0,90,6,1000);last=at(&s,5000).p.x;pose(&s,8,0,90,6,5000);assert(at(&s,5180).p.x<last);
 memset(&s,0,sizeof s);s.smooth=true;scene(&s);pose(&s,-8192,-8192,0,0,0);pose(&s,8192,8192,180,0,1000);tnr_presented(&s,1500);assert(tnr_needs_draw(&s,2000));for(unsigned t=1000;t<=9000;t+=33){TNRPose p=at(&s,t);assert(p.p.x>=-8192&&p.p.x<=8192&&p.p.y>=-8192&&p.p.y<=8192);}
 puts("PASS bounded smoothing: no reverse, bounded forward, heading, 8s/position clamps, wrap, caps3 legacy and vertical stroke; standing still draws until the arrow rests, then no more; without the smooth map a step glides from the old place and a jump does not");return 0;
}
