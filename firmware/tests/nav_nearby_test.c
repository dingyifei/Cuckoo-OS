/* The map without a route (nearby 1, nav_runtime.h): the byte in a scene, what the page makes of the fields, the ring, the menu's view of it. The
 * real nav_runtime.c (with nav_map.c), nav_visual.c and nav_view.c over counted widgets. */
#include "navigation-runtime-v1/nav_view.h"
#include "navigation-runtime-v1/nav_live.h"
#include "common-v1/tio_ui.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
unsigned tio_lang(void){return 0;}
/* ---- the session */
typedef struct {unsigned enter,render,leave;} Page;
static bool yes(void *p){(void)p;return true;}
static bool enter(void *p,const TNScene *s){(void)s;((Page *)p)->enter++;return true;}
static bool render(void *p,const TNScene *s,bool stale){(void)s;(void)stale;((Page *)p)->render++;return true;}
static bool power(void *p,enum TNPower a){(void)p;(void)a;return true;}
static void leave(void *p){((Page *)p)->leave++;}
static TNScene here(void){TNScene s={.nearby=1,.distance_m=80,.remaining_s=0x1010};strcpy(s.turn,"Cameron Rd");strcpy(s.road,"then Humphreys Ave \xc2\xb7 140 m");return s;}
static TNScene route(void){TNScene s={.icon=TN_RIGHT,.distance_m=80,.remaining_m=1200,.remaining_s=480};strcpy(s.turn,"Turn right");strcpy(s.road,"Market St");return s;}
static TNReply send(TNRuntime *r,Page *g,enum TNOp op,uint32_t seq,const TNScene *s,uint32_t now){
 uint8_t b[512];size_t n=tn_encode(b,sizeof b,op,7,seq,s);assert(n);TNUI u={g,yes,enter,render,power,leave,NULL,NULL};return tn_receive(r,&u,b,n,now,true);
}
static void codec(void){
 uint8_t b[512];TNScene s=here();size_t n=tn_encode(b,sizeof b,TN_START,7,1,&s);assert(n&&b[32+3]==1&&tn_packet_valid(b,n));
 TNRuntime r;tn_init(&r);Page g={0};assert(send(&r,&g,TN_START,1,&s,0).result==TN_OK&&r.scene.nearby==1&&r.scene.remaining_s==0x1010&&!strcmp(r.scene.turn,"Cameron Rd"));
 s=route();n=tn_encode(b,sizeof b,TN_START,7,1,&s);assert(n&&b[32+3]==0);   /* a route's scene is what it always was */
 /* The same session turns into a route and back: the page stays, nothing is entered or left. */
 assert(send(&r,&g,TN_UPDATE,2,&s,1000).result==TN_OK&&!r.scene.nearby&&r.scene.remaining_s==480);
 s=here();assert(send(&r,&g,TN_UPDATE,3,&s,2000).result==TN_OK&&r.scene.nearby&&g.enter==1&&g.render==2&&!g.leave);
 /* Anything but 0 and 1, and fields out of their range, is refused. */
 s=here();s.nearby=2;assert(!tn_encode(b,sizeof b,TN_START,7,1,&s));s=here();s.remaining_m=2;assert(!tn_encode(b,sizeof b,TN_START,7,1,&s));
 s=here();s.remaining_s=2*TN_NEARBY_LOST;assert(!tn_encode(b,sizeof b,TN_START,7,1,&s));s.remaining_s--;assert(tn_encode(b,sizeof b,TN_START,7,1,&s));
}
static void menu(void){
 TNRuntime r;tn_init(&r);Page g={0};TNScene s=here();assert(send(&r,&g,TN_START,1,&s,0).result==TN_OK);
 TSLive l;memset(&l,0,sizeof l);tn_live_fill(&r,100,&l);assert(!l.nav_active&&!l.nav_turn);   /* no trip: no "km to go", no next turn */
 s=route();assert(send(&r,&g,TN_UPDATE,2,&s,200).result==TN_OK);tn_live_fill(&r,300,&l);assert(l.nav_active&&l.nav_turn&&l.nav_remaining_m==1200);
}
/* ---- the page */
enum {Root,Icon,Map,Dist,Turn0,Turn1,Turn2,Two,Road,Trip0,Trip1,Pass0,Pass1,Scale,Wide0,Wide1,Objects};
typedef struct {unsigned n;int object[Objects],box[Objects][4];bool shown[Objects];const char *text[Objects];const uint8_t *pixels[Objects];uint32_t rgb[Objects];unsigned font[Objects];} Lens;
static Lens *lens_of;
static unsigned of(void *o){return (unsigned)((int *)o-lens_of->object);}
static void *create(void *p,void *parent){assert(parent);Lens *l=p;assert(l->n<Objects);return &l->object[l->n++];}
static void *label(void *p,void *parent,unsigned font){void *o=create(p,parent);lens_of->font[of(o)]=font;return o;}
static void place(void *p,void *o,int x,int y,int w,int h){(void)p;int *b=lens_of->box[of(o)];b[0]=x;b[1]=y;b[2]=w;b[3]=h;}
static void buffer(void *p,void *o,const uint8_t *b,unsigned w,unsigned h){(void)p;(void)w;(void)h;lens_of->pixels[of(o)]=b;}
static void text(void *p,void *o,const char *s){(void)p;lens_of->text[of(o)]=s;}
static void visible(void *p,void *o,bool v){(void)p;lens_of->shown[of(o)]=v;}
static void destroy(void *p,void *o){(void)p;assert(o);}
static void color(void *p,void *o,uint32_t rgb){(void)p;lens_of->rgb[of(o)]=rgb;}
static const char *seen(unsigned first,unsigned count){const char *s=NULL;for(unsigned i=first;i<first+count;i++)if(lens_of->shown[i]&&lens_of->text[i][0]){assert(!s);s=lens_of->text[i];}return s?s:"";}
static unsigned lit(const uint8_t *p,unsigned w,int x0,int y0,int x1,int y1){unsigned n=0;for(int y=y0;y<y1;y++)for(int x=x0;x<x1;x++)n+=p[(unsigned)y*w+(unsigned)x]>=60;return n;}
static void page(void){
 static TNView v;Lens l={0};lens_of=&l;TNWidgets a={&l,yes,create,create,label,place,buffer,text,visible,destroy,NULL,color};a.idle=yes;
 TNScene s=here();assert(tn_view_open(&v,&a,&l,&s)&&l.n==Objects);
 /* The next intersection: its sign, 80 m, the street met, the line of the one after it. No trip, no arrival time, and not the road twice. */
 assert(!strcmp(seen(Dist,1),"80 m")&&!strcmp(seen(Turn0,4),"Cameron Rd")&&!strcmp(seen(Trip0,2),"then Humphreys Ave \xc2\xb7 140 m")&&!l.shown[Road]&&!*seen(Wide0,2));
 const uint8_t *i=l.pixels[Icon];   /* ways to the left and right at row 30, the stem below, nothing straight ahead */
 assert(lit(i,64,8,28,28,33)>=40&&lit(i,64,36,28,56,33)>=40&&lit(i,64,30,36,35,54)>=60&&!lit(i,64,0,0,64,26));
 s.remaining_s=1;assert(tn_view_update(&v,&s,false));i=l.pixels[Icon];assert(lit(i,64,30,6,35,26)>=60&&!lit(i,64,0,28,26,33));   /* only ahead */
 /* The clock tick, once a second, leaves the line alone; once the phone is silent it says so, as on a route. */
 assert(tn_view_clock(&v,946684800+3600,946684800+4200,false)&&!strcmp(seen(Trip0,2),"then Humphreys Ave \xc2\xb7 140 m"));
 assert(tn_view_clock(&v,0,0,true)&&!strcmp(seen(Trip0,2),"Nav data stale - check phone"));assert(tn_view_clock(&v,946684800+3600,946684800+4200,false));
 /* A name too wide for its slot beside the number: whole, in the free line under it. */
 s=here();strcpy(s.turn,"Embarcadero North St");assert(tn_view_update(&v,&s,false)&&!*seen(Turn0,4)&&!strcmp(seen(Road,1),"Embarcadero North St")&&!strcmp(seen(Dist,1),"80 m")&&l.box[Road][0]+l.box[Road][2]<=l.box[Map][0]);
 /* Nameless: the number alone. */
 s=here();s.turn[0]=0;assert(tn_view_update(&v,&s,false)&&!strcmp(seen(Dist,1),"80 m")&&!*seen(Turn0,4));
 /* The way is not known: no sign and no number; the street takes the whole width, left of the map. */
 s=(TNScene){.nearby=1,.remaining_s=TN_NEARBY_LOST};strcpy(s.turn,"Nathan Rd");strcpy(s.road,"Walk a few steps for the direction");assert(tn_view_update(&v,&s,false));
 assert(!*seen(Dist,1)&&!*seen(Turn0,4)&&!strcmp(seen(Wide0,2),"Nathan Rd")&&!strcmp(seen(Trip0,2),"Walk a few steps for the direction")&&!lit(l.pixels[Icon],64,0,0,64,56));
 assert(l.shown[Wide0]&&l.box[Wide0][0]==TIO_CORE_X0&&l.box[Wide0][0]+l.box[Wide0][2]<=l.box[Map][0]&&l.rgb[Wide0]==TIO_LENS_FULL);
 strcpy(s.turn,"Open RayNeo AI on the phone");assert(tn_view_update(&v,&s,false)&&l.shown[Wide1]&&!l.shown[Wide0]);   /* too wide for 24 px: 20 px */
 /* The map: a ring where the arrow stands, from the page's word alone, also after a clear, and the arrow again once the way is known. */
 uint8_t scene[32]={1,0,0,0,0x40,0x01,1,0,2,0},pose[12]={1,0,0,0};scene[16]=2;scene[18]=0;scene[24]=0xa0;scene[25]=0x0f;scene[26]=0xa0;scene[27]=0x0f;scene[28]=0xc0;scene[29]=0x0f;scene[30]=0xa0;scene[31]=0x0f;
 assert(tn_view_map(&v,TNR_CLEAR,NULL,0,0)&&tn_view_map(&v,TNR_SCENE,scene,sizeof scene,0)&&tn_view_map(&v,TNR_POSE,pose,sizeof pose,1)&&tn_view_map_tick(&v,2));
 const uint8_t *m=l.pixels[Map];assert(!lit(m,192,94,99,99,104)&&m[101*192+90]==255&&m[101*192+102]==255&&m[95*192+96]==255&&m[107*192+96]==255&&!lit(m,192,94,86,99,91));
 static TNRState kept;assert(tn_view_map_save(&v,&kept));
 s=here();assert(tn_view_update(&v,&s,false));m=l.pixels[Map];assert(lit(m,192,94,86,99,91)>=4&&m[109*192+96]==255&&m[95*192+96]!=255);
 assert(tn_view_map_restore(&v,&kept)&&tn_view_map_tick(&v,40));m=l.pixels[Map];assert(m[109*192+96]==255);   /* a page opened again goes by its own scene */
 /* The route that takes the page over: turn glyph, trip line and road as ever. */
 s=route();assert(tn_view_update(&v,&s,false)&&!strcmp(seen(Turn0,4),"Turn right")&&l.shown[Road]&&!*seen(Wide0,2)&&strstr(seen(Trip0,2),"1.2 km"));
 assert(lit(l.pixels[Icon],64,0,0,64,56)>200);assert(tn_view_close(&v));
}
int main(void){codec();menu();page();puts("PASS nav nearby: the byte, the fields, the sign, the ring, no trip in the menu, and a route in the same session");return 0;}
