/* near_roads.c over drawn street corners. Metres, x east, y north; the wearer is at (0,5), 5 m beside Main (y=0). */
#include "../near_roads.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
enum {MAIN=1,OAK,ELM,PARK,HIGH};
static NRPoint points[1024];static NRRoad roads[32];static NRMap map;
static void clear(void){memset(roads,0,sizeof roads);map=(NRMap){points,roads,0,0,1000};}
static NRRoad *line(const double *xy,uint32_t n,uint32_t name,uint8_t flags){
 assert(map.road_count<32&&map.point_count+n<=1024);NRRoad *r=&roads[map.road_count++];*r=(NRRoad){map.point_count,n,name,4,flags,0};
 for(uint32_t i=0;i<n;i++)points[map.point_count++]=(NRPoint){xy[2*i],xy[2*i+1]};return r;
}
static NRRoad *seg(double x,double y,double xx,double yy,uint32_t name,uint8_t flags){return line((double[]){x,y,xx,yy},2,name,flags);}
static NRRoad *mainst(void){return seg(-200,0,200,0,MAIN,0);}
static NRRoad *cross(double x,uint32_t name,uint8_t flags){return seg(x,-100,x,100,name,flags);}
static NRView look(NRTrack *k,double x,double y,double heading){
 NRTrack once={0};NRView v;NRFix f={{x,y},5,heading};assert(nr_look(&map,k?k:&once,&f,&v));return v;
}
static bool near(double a,double b){return fabs(a-b)<0.2;}
#define AHEAD(v,n,m,name,mask) assert((v).state==NR_AHEAD&&(v).count>(n)&&near((v).next[n].metres,m)&&(v).next[n].cross==(name)&&(v).next[n].arms==(mask))
/* ways on: 0x1 ahead, 0x10 right, 0x1000 left */
static void shapes(void){
 clear();mainst();cross(50,OAK,0);NRView v=look(NULL,0,5,90);AHEAD(v,0,50,OAK,0x1011);
 assert(v.street==MAIN&&near(v.offset,5)&&near(v.way,90)&&!v.next[0].ends&&v.count==1&&v.path_count==2);
 v=look(NULL,0,5,270);assert(v.state==NR_DEAD_END&&near(v.end_metres,200)&&!v.count);
 map.edge=0;v=look(NULL,0,5,270);assert(v.state==NR_CLEAR&&v.end_metres<0); /* half a map: the end may only be missing */
 v=look(NULL,50,4,90);AHEAD(v,0,0,OAK,0x1011);
 clear();mainst();seg(50,-1.5,50,-100,OAK,0);v=look(NULL,0,5,90);AHEAD(v,0,50,OAK,0x11); /* a side street drawn 1.5 m short */
 clear();seg(-200,0,48.5,0,MAIN,0);cross(50,OAK,0);v=look(NULL,0,5,90);AHEAD(v,0,48.5,OAK,0x1010);assert(v.next[0].ends);
 clear();seg(-100,0,40,0,MAIN,0);seg(40,0,140,40,MAIN,0);seg(40,0,140,-40,OAK,0);v=look(NULL,0,5,90);AHEAD(v,0,40,OAK,0x8002);assert(!v.next[0].ends);
 clear();seg(-200,0,80,0,MAIN,0);v=look(NULL,0,5,90);assert(v.state==NR_DEAD_END&&near(v.end_metres,80));
 clear();mainst();seg(50,0,50,100,OAK,0);seg(50,0,50,-100,ELM,0)->cls=2;v=look(NULL,0,5,90);AHEAD(v,0,50,ELM,0x1011);assert(v.next[0].cross_other==OAK);
 clear();line((double[]){-100,0,50,0,50,90},3,MAIN,0);seg(50,0,120,0,0,0);v=look(NULL,0,5,90);AHEAD(v,0,50,0,0x1001);assert(!v.next[0].ends); /* Main turns left, an unnamed street goes on */
}
static void pieces(void){
 /* Two pieces with a bend are no intersection, and the distance runs round the bend. */
 clear();seg(-200,0,30,0,MAIN,0);line((double[]){30,0,60,-30,160,-30},3,MAIN,0);seg(100,-100,100,100,OAK,0);
 NRView v=look(NULL,0,5,90);assert(v.count==1);AHEAD(v,0,112.4,OAK,0x1011);assert(v.path_count==4);
 /* The same piece again from the next tile, a little off. */
 clear();mainst();seg(-20,0.6,120,0.6,MAIN,0);seg(-20,-0.5,80,-0.4,MAIN,0);cross(50,OAK,0);v=look(NULL,0,5,90);assert(v.count==1);AHEAD(v,0,50,OAK,0x1011);
 /* A round of twelve points: the street ends at it, left and right are the two ways round. */
 double ring[26];for(int i=0;i<13;i++){double a=(i%12)*30*3.14159265358979/180;ring[2*i]=60+15*sin(a);ring[2*i+1]=15*cos(a);}
 clear();seg(-200,0,45,0,MAIN,0);line(ring,13,PARK,0);seg(75,0,200,0,MAIN,0);seg(60,15,60,100,OAK,0);
 v=look(NULL,0,5,90);assert(v.state==NR_AHEAD&&near(v.next[0].metres,45)&&v.next[0].cross==PARK&&v.next[0].ends&&v.next[0].arms==0x2008);
}
static void levels(void){
 clear();mainst();cross(50,OAK,NR_BRIDGE);cross(120,ELM,0);NRView v=look(NULL,0,5,90);AHEAD(v,0,120,ELM,0x1011);
 clear();mainst();cross(50,OAK,0)->layer=-1;cross(120,ELM,0);v=look(NULL,0,5,90);AHEAD(v,0,120,ELM,0x1011);
 clear();mainst();cross(50,OAK,NR_TUNNEL);cross(120,ELM,0);v=look(NULL,0,5,90);AHEAD(v,0,120,ELM,0x1011);
 clear();mainst();seg(50,0,50,100,OAK,NR_BRIDGE);v=look(NULL,0,5,90);AHEAD(v,0,50,OAK,0x1001); /* a bridge that starts here does meet it */
}
static void kinds(void){
 clear();mainst();cross(50,OAK,NR_MINOR);cross(120,ELM,0);NRView v=look(NULL,0,5,90);assert(v.count==1);AHEAD(v,0,120,ELM,0x1011);
 clear();seg(-200,0,200,0,0,NR_MINOR);cross(50,0,NR_MINOR);cross(120,ELM,0);v=look(NULL,0,5,90);assert(!v.street&&v.count==1);AHEAD(v,0,120,ELM,0x1011);
 clear();mainst();cross(50,OAK,NR_BARRED);seg(-200,6,200,6,HIGH,NR_BARRED);v=look(NULL,0,5,90);assert(v.street==MAIN&&v.state==NR_DEAD_END);
 /* On the pavement, drawn as its own line, the wearer is on the street; on a path 30 m away they are not. */
 clear();mainst();seg(-200,7,200,7,0,NR_MINOR);seg(-200,30,200,30,0,NR_MINOR);v=look(NULL,0,7,90);assert(v.street==MAIN&&near(v.offset,7));v=look(NULL,0,30,90);assert(!v.street&&near(v.offset,0));
 /* Tiles name a road by a second line lying over it. */
 clear();seg(-200,0,200,0,0,0);cross(50,0,0);seg(-200,1,200,1,MAIN,NR_NAME_ONLY);seg(49,-100,49,100,OAK,NR_NAME_ONLY);
 v=look(NULL,0,5,90);assert(v.street==MAIN);AHEAD(v,0,50,OAK,0x1011);
}
static void direction(void){
 clear();mainst();cross(50,OAK,0);NRView v=look(NULL,0,5,-1);assert(v.state==NR_ON_ROAD&&v.street==MAIN&&v.way<0&&!v.count&&!v.path_count);
 v=look(NULL,0,5,0);assert(v.state==NR_ON_ROAD); /* facing a wall: neither way along the street */
 NRTrack k={0};v=look(&k,0,5,90);v=look(&k,3,5,-1);AHEAD(v,0,47,OAK,0x1011);v=look(&k,4,5,0);AHEAD(v,0,46,OAK,0x1011); /* stopped, then looked aside: still that way */
 v=look(&k,4,5,265);assert(v.state==NR_DEAD_END&&near(v.way,270));
}
static void steady(void){
 /* A parallel street 24 m off must win three fixes running. */
 clear();mainst();seg(-200,24,200,24,PARK,0);cross(60,OAK,0);NRTrack k={0};
 assert(look(&k,0,2,90).street==MAIN);assert(look(&k,0,16,90).street==MAIN);assert(look(&k,0,16,90).street==MAIN);assert(look(&k,0,16,90).street==PARK);
 memset(&k,0,sizeof k);look(&k,0,2,90);look(&k,0,16,90);look(&k,0,2,90);look(&k,0,16,90);assert(look(&k,0,16,90).street==MAIN); /* one good fix starts the count again */
 /* Round the corner: no wait when the old street is far worse. */
 clear();mainst();cross(50,OAK,0);memset(&k,0,sizeof k);assert(look(&k,40,3,90).street==MAIN);assert(look(&k,48,4,60).street==MAIN);NRView v=look(&k,49,12,10);assert(v.street==OAK&&near(v.way,0));
 /* A divided street: its second half is not the next intersection. */
 clear();mainst();cross(50,OAK,0);cross(68,OAK,0);cross(150,ELM,0);memset(&k,0,sizeof k);
 v=look(&k,0,5,90);AHEAD(v,0,50,OAK,0x1011);v=look(&k,45,5,90);AHEAD(v,0,5,OAK,0x1011);v=look(&k,52,5,90);assert(v.count==1);AHEAD(v,0,98,ELM,0x1011);
 nr_shift(&k,60,0);for(uint32_t i=0;i<map.point_count;i++)points[i].x-=60; /* the map is drawn again around a new origin */
 v=look(&k,0,5,90);assert(v.count==1);AHEAD(v,0,90,ELM,0x1011);
}
static void halves(void){
 /* Main in two halves 20 m apart. Oak ends at the far half, Park meets both halves, Elm crosses both. */
 clear();mainst();seg(-200,-20,200,-20,MAIN,0);seg(50,-20,50,-100,OAK,0);seg(90,0,90,100,PARK,0);seg(90,-20,90,-100,PARK,0);cross(140,ELM,0);
 NRView v=look(NULL,0,5,90);assert(v.count==3);AHEAD(v,0,50,OAK,0x11);AHEAD(v,1,90,PARK,0x1011);AHEAD(v,2,140,ELM,0x1011);
 v=look(NULL,0,5,270);assert(v.state==NR_DEAD_END);
 /* A side street that leaves the far half at a slant is still one way to the right. */
 clear();mainst();seg(-200,-20,200,-20,MAIN,0);seg(50,0,50,-20,PARK,0);seg(50,-20,30,-70,PARK,0);v=look(NULL,0,5,90);assert(v.count==1);AHEAD(v,0,50,PARK,0x11);
 /* A link between the halves is met once and leads over to the other half, nowhere else. */
 clear();mainst();seg(-200,-20,200,-20,MAIN,0);seg(70,0,70,-20,0,0);v=look(NULL,0,5,90);assert(v.count==1);AHEAD(v,0,70,0,0x11);
 /* Another street as near and as parallel is not the other half. */
 clear();mainst();seg(-200,-20,200,-20,HIGH,0);seg(50,-20,50,-100,OAK,0);v=look(NULL,0,5,90);assert(v.state==NR_DEAD_END);
}
static void refusals(void){
 NRView v;NRTrack k={0};NRFix f={{0,5},5,90};clear();assert(nr_look(&map,&k,&f,&v)&&v.state==NR_NO_ROADS);
 cross(0,OAK,NR_NAME_ONLY);assert(look(NULL,0,5,90).state==NR_NO_ROADS);
 clear();mainst();assert(look(NULL,0,60,90).state==NR_OFF_ROAD);
 look(&k,0,5,90);f.accuracy=80;assert(nr_look(&map,&k,&f,&v)&&v.state==NR_WEAK&&k.valid);f.accuracy=-1;assert(nr_look(&map,&k,&f,&v)&&v.state==NR_WEAK);
 f=(NRFix){{NAN,0},5,90};assert(!nr_look(&map,&k,&f,&v)&&!v.count);f=(NRFix){{0,5},5,90};
 assert(!nr_look(NULL,&k,&f,&v)&&!nr_look(&map,NULL,&f,&v)&&!nr_look(&map,&k,NULL,&v)&&!nr_look(&map,&k,&f,NULL));
 roads[0].count=3;assert(!nr_map_ok(&map));roads[0].count=1;assert(!nr_map_ok(&map));roads[0].count=2;roads[0].first=UINT32_MAX;assert(!nr_map_ok(&map));roads[0].first=0;assert(nr_map_ok(&map));
 map.edge=-1;assert(!nr_map_ok(&map));map.edge=0;points[1].y=INFINITY;assert(!nr_map_ok(&map));
 /* Lines of no length, and more crossings than are kept. */
 clear();mainst();seg(10,0,10,0,OAK,0);for(int i=0;i<8;i++)cross(40+20*i,ELM,0);v=look(NULL,0,5,90);assert(v.count==NR_JUNCTIONS&&near(v.next[2].metres,80));
}
static void headings(void){
 NRHeading h={0};assert(nr_heading(&h,0,0,-1,-1,-1,-1)<0&&h.source==NR_HEAD_NONE);
 assert(nr_heading(&h,1,1.4,350,10,-1,-1)==350&&h.source==NR_HEAD_MOVING);assert(near(nr_heading(&h,2,1.4,10,10,-1,-1),0)||near(h.degrees,360)); /* over north, not round by south */
 assert(near(nr_heading(&h,3,1.4,90,10,-1,-1),90));                 /* a turn at a corner counts at once */
 assert(near(nr_heading(&h,4,0.2,200,10,-1,-1),90)&&h.source==NR_HEAD_HELD); /* standing: a course is noise */
 assert(near(nr_heading(&h,5,1.4,200,60,-1,-1),90));assert(near(nr_heading(&h,6,1.4,200,-1,-1,-1),90));
 assert(near(nr_heading(&h,7,0,-1,-1,180,10),180)&&h.source==NR_HEAD_COMPASS);assert(near(nr_heading(&h,8,0,-1,-1,0,40),180)&&h.source==NR_HEAD_HELD);
 assert(nr_heading(&h,7+NR_HOLD_S+1,0,-1,-1,-1,-1)<0&&h.source==NR_HEAD_NONE);
}
int main(void){shapes();pieces();levels();kinds();direction();steady();halves();refusals();headings();puts("near-roads: PASS");return 0;}
