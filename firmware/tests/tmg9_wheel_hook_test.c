/* TMG9 knob: the REAL m8_hook_wheel body (sliced from menu10.c by tmg9_wheel_host_test.py into wheel_hook.inc) and the REAL tio_menu_wheel_step
 * (menu_wheel.h) against a stock model transcribed from nuttx_ap.bin, and the REAL FMView for the view side. The menu fields and the motion
 * base are stock_layout.h names (the driver compiles this file with tests/host_layout.py flags).
 *   stock wheel (edit target m8_hook_wheel) -> a motion helper -> the motion step: position += delta/600, rubber band, round at .5, snap on change
 *   native_snap (link.ld): re-seats the carousel from app[TIO_STOCK_MENU_SELECTED] (through the motion set-index, which clamps and zeroes the
 *            motion flags) unless nothing moved and the shown frame (app[TIO_STOCK_MENU_FRAME]) already is the one for app[TIO_STOCK_MENU_SELECTED]
 *   edit targets m8_hook_frame / m8_hook_label_frame: models of menu10.c m8_hook_frame / m8_hook_label_frame (they keep their state writes,
 *            TIO_STOCK_MENU_FRAME and TIO_STOCK_MENU_LABEL_INDEX) that end in fm_sync: the FMView selects app[TIO_STOCK_MENU_SELECTED] (focus_menu_native.c fm_sync).
 * The hook owns the stepping: one item per live D raw counts through app[TIO_STOCK_MENU_SELECTED] + app[TIO_STOCK_MENU_FRAME] + native_snap, a step
 * past either end is the wrap, and the stock wheel (its 600-count rounding) never receives a delta while the menu has a controller. A hook that only
 * moves the scroll position (TMG8) or that still feeds stock a scaled delta fails this test: the driver proves it for both. */
#include "common-v1/menu_wheel.h"
#include "common-v1/knob_fast.h"
#include "music-runtime-v1/menu_tiles.h"
#include "focus-v1/focus_menu.h"
#include "common-v1/tio_text.h"
#include "navigation-runtime-v1/menu9.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
static int FAILS;
#define CHECK(c) do{if(!(c)){FAILS++;if(FAILS<=12)fprintf(stderr,"FAIL line %d: %s (%s)\n",__LINE__,#c,CASE);}}while(0)
static char CASE[160];
/* ---- the view side: a real FMView over a no-op renderer that rejects unaligned canvas buffers ---- */
static bool f_idle(void *c){(void)c;return true;}
static void *f_create(void *c,void *p){(void)p;static uintptr_t n;(void)c;return (void *)++n;}
static void *f_label(void *c,void *p,unsigned font){(void)font;return f_create(c,p);}
static void f_place(void *c,void *o,int x,int y,int w,int h){(void)c;(void)o;(void)x;(void)y;(void)w;(void)h;}
static void f_buffer(void *c,void *o,const uint8_t *p,unsigned w,unsigned h){(void)c;(void)o;(void)w;(void)h;assert(p&&((uintptr_t)p&63)==0);}
static void f_text(void *c,void *o,const char *s){(void)c;(void)o;(void)s;}
static void f_visible(void *c,void *o,bool v){(void)c;(void)o;(void)v;}
static void f_destroy(void *c,void *o){(void)c;(void)o;}
static bool f_attach(void *o,void *w){return o&&w;}
unsigned tio_lang(void){return 0;}
static FMView VIEW;static unsigned ROWS;
/* ---- the stock model ---- */
_Alignas(16) static uint8_t A[TIO_TAIL_END];   /* the stock menu object plus the module tail, as port_allocate_menu allocates it */static int COUNT;static uint32_t NOW;static TIOMenuStep STEP;static unsigned DET=400;static bool NOCTRL;static int STOCK_CALLS,STOCK_LAST;static int DIRFLAG;static bool ELIGIBLE;static int SNAPS;
static uint32_t *word(void *app,unsigned off){return (uint32_t *)((uint8_t *)app+off);}
/* The carousel motion state embedded in the menu object. Only its count and position have header names; the other motion internals
 * (CB(8), CB(9), CB(0xa), CB(0xb), CB(0xc), CB(0xd), CI(4), CF(0x14), CF(0x18)) stay as offsets. motion internals: reset, init and the step are
 * byte-identical between the bases. */
#define CB(o) (A[TIO_STOCK_MENU_MOTION+(o)])
#define CI(o) (*(int32_t *)(A+TIO_STOCK_MENU_MOTION+(o)))
#define CF(o) (*(float *)(A+TIO_STOCK_MENU_MOTION+(o)))
/* The hook reaches the module tail through tail(): an armed tail here, or NULL for an unarmed menu (UNARMED). */
static M8NativeTail T;static bool UNARMED;static M8NativeTail *tail(void *a){(void)a;return UNARMED?NULL:&T;}
static void *slot(void *a){(void)a;return NULL;}static void *focus(void *a){(void)a;return NULL;}static void *music(void *a){(void)a;return NULL;}
static void tgr_knob_observe(void *a,int d,uint32_t n){(void)a;(void)d;(void)n;}
static bool tc_native_visible(void *a){(void)a;return false;}static void tc_native_wheel(void *a,int d){(void)a;(void)d;}
static bool tap_service_visible(void *a){(void)a;return false;}static void tap_service_wheel(void *a,int d){(void)a;(void)d;}
static bool tf_slot_visible(void *a){(void)a;return false;}static void tf_slot_wheel(void *a,int d){(void)a;(void)d;}
static bool tm_slot_visible(void *a){(void)a;return false;}static void tm_slot_wheel(void *a,int d){(void)a;(void)d;}
static bool tn_slot_visible(void *a){(void)a;return false;}
static void *KNOB_PAGE;static int KNOB_DELTA;static void m8_page_knob(void *page,int32_t delta,bool press){KNOB_PAGE=page;if(!press)KNOB_DELTA+=delta;}
static bool eligible(void *a){(void)a;return ELIGIBLE;}
static unsigned fm_tile_count(void){return (unsigned)COUNT;}
static uint32_t stream_tick(void){return NOW;}
unsigned tio_knob_detent(void){return DET;}
int fm_wheel_step(void *app,int index,int count,int delta,uint32_t now){(void)app;return NOCTRL?FM_STEP_NO_CONTROL:tio_menu_wheel_step(&STEP,index,count,delta,now,tio_knob_detent());}
void fm_sync(void *app){int i=(int)*word(app,TIO_STOCK_MENU_SELECTED);if(i>=0&&i<COUNT)(void)fm_view_update(&VIEW,i,0,0,NOW);}
bool m8_hook_frame(void *app,int frame){if(frame<0||frame>30*COUNT-1)return false;if((int)*word(app,TIO_STOCK_MENU_FRAME)==frame)return false;*word(app,TIO_STOCK_MENU_FRAME)=(uint32_t)frame;fm_sync(app);return true;}
void m8_hook_label_frame(void *app,int frame){frame=tio_clampi(frame,0,30*COUNT-1);*word(app,TIO_STOCK_MENU_LABEL_INDEX)=(uint32_t)tio_frame_index(frame);fm_sync(app);}
void m8_hook_label_index(void *app,int index){m8_hook_label_frame(app,tio_frame_start(index));}
static float rb(float x){return 4.4f*x/(8.f+0.55f*x);}                                                       /* the motion rubber band */
static void set_index(int idx){float f=(float)idx;int n=CI(TIO_STOCK_MOTION_COUNT);int v=f<0?0:(f>(float)(n-1)?n-1:idx);CI(4)=v;CB(0xb)=0;CF(TIO_STOCK_MOTION_POSITION)=CF(0x14)=CF(0x18)=(float)v;CB(0xc)=0;CB(0xd)=0;}   /* the motion set-index */
static void native_snap(void *app){                                                                          /* native_snap */
 SNAPS++;
 if(!CB(0xb)&&!CB(0xc)&&*word(app,TIO_STOCK_MENU_FRAME)==(uint32_t)tio_frame_start((int)*word(app,TIO_STOCK_MENU_SELECTED)))return;
 set_index((int)*word(app,TIO_STOCK_MENU_SELECTED));(void)m8_hook_frame(app,tio_frame_start((int)*word(app,TIO_STOCK_MENU_SELECTED)));m8_hook_label_frame(app,(int)*word(app,TIO_STOCK_MENU_FRAME));
}
static void stock_wheel(void *app,int delta){                                                                /* m8_hook_wheel edit target -> motion helper -> motion step */
 STOCK_CALLS++;STOCK_LAST=delta;
 CB(0xa)=(uint8_t)DIRFLAG;if((uint32_t)delta+1u<=2u)return;
 int d=CB(0xa)?delta:-delta;float gain=CB(0xd)==1?0.8f:1.f;float s10=CF(0x14)+(float)d*(1.f/600.f)*gain,s12=(float)(CI(TIO_STOCK_MOTION_COUNT)-1),s11;
 if(s10<0)s11=-rb(-s10);else if(s10>s12)s11=rb(s10-s12)+s12;else s11=s10;                                    /* ctrl[8]=ctrl[9]=1: rubber band */
 float s15=s11<0?0.f:(s11>s12?s12:s11);int ni=(int)(s15+0.5f);
 if(ni!=CI(4)){int diff=abs(ni-CI(4));CB(0xd)=CB(0xd)?2:(diff==1?1:2);CI(4)=ni;s10=(float)ni;*word(app,TIO_STOCK_MENU_SELECTED)=(uint32_t)ni;fm_sync(app);}   /* snap on change: the frame hooks end in fm_sync */
 CF(0x14)=s10;CB(0xb)=1;CB(0xc)=1;
}
#include "wheel_hook.inc"
static void reset(unsigned rows,int count,int start,int dir){
 TTConfig config;TTVisible tiles;assert(tt_unrank(0,((1u<<(TT_ITEMS-count))-1u)<<TT_STOCK,&config)&&tt_compact(&config,&tiles)&&(int)tiles.count==count);
 memset(&VIEW,0,sizeof VIEW);
 TNWidgets api={NULL,f_idle,f_create,f_create,f_label,f_place,f_buffer,f_text,f_visible,f_destroy,NULL,NULL,NULL};
 assert(fm_view_open(&VIEW,&api,NULL,f_attach,&VIEW));assert(fm_view_tiles(&VIEW,&tiles)&&fm_view_rows(&VIEW,rows));
 ROWS=rows;memset(A,0,sizeof A);COUNT=count;DIRFLAG=dir;ELIGIBLE=true;SNAPS=0;NOCTRL=false;UNARMED=false;STOCK_CALLS=0;STOCK_LAST=0;
 CI(TIO_STOCK_MOTION_COUNT)=count;CB(8)=1;CB(9)=1;*word(A,TIO_STOCK_MENU_SELECTED)=(uint32_t)start;set_index(start);*word(A,TIO_STOCK_MENU_FRAME)=(uint32_t)tio_frame_start(start);*word(A,TIO_STOCK_MENU_LABEL_INDEX)=(uint32_t)start;
 STEP=(TIOMenuStep){0};NOW=1000;assert(fm_view_update(&VIEW,start,0,0,NOW));
}
static void turn(int raw){wheel_hook(A,raw);NOW+=5;}
static void settled(int target){   /* the three places the focus lives all agree */
 CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==target);CHECK(CI(4)==target);CHECK(VIEW.selected==target);
 CHECK((int)*word(A,TIO_STOCK_MENU_LABEL_INDEX)==target);CHECK((int)*word(A,TIO_STOCK_MENU_FRAME)==tio_frame_start(target));
}
static bool loop_ok(const int *seen,int start){for(int i=0;i<TT_ITEMS;i++)if(seen[i]!=(i==start?2:1))return false;return true;}
static int mod(long v,int n){v%=n;return (int)(v<0?v+n:v);}
/* Where the focus must be after `counts` raw counts of one gesture (never paused 250 ms) at detent D: one item per D, the sign is the direction. */
static int expect(int start,int sign,long counts,int count,unsigned d){return mod(start+sign*(long)(counts/(long)d),count);}
static void in_step(void){CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==CI(4)&&VIEW.selected==(int)*word(A,TIO_STOCK_MENU_SELECTED)&&(int)*word(A,TIO_STOCK_MENU_SELECTED)>=0&&(int)*word(A,TIO_STOCK_MENU_SELECTED)<COUNT);}
int main(void){
 const unsigned details[]={300,350,400,450,500,550,600};
 /* 1. One item per D, however the counts are cut: after every event the focus is exactly start + floor(counts so far / D) items, modulo the item
  * count (the step past the last item is the wrap). Carousel and 2 / 3 rows, every visible count of the model, both signs, D = 300..600,
  * TT_ITEMS+1 D of counts (a full loop and one more), and the stock wheel never receives a delta. */
 for(unsigned di=0;di<sizeof details/sizeof *details;di++)for(unsigned rows=1;rows<=3;rows++)for(int count=TT_MIN_VISIBLE;count<=TT_ITEMS;count++)for(int sign=-1;sign<=1;sign+=2)
  for(int cut=0;cut<5;cut++){
   unsigned d=details[di];int chunk=cut==0?50:cut==1?25:cut==2?(int)d:cut==3?(int)d/2+7:(int)d+(int)d/2;   /* 50, 25, exactly D, an odd cut below D, one and a half D */
   for(int start=0;start<count;start+=count/3+1){
    snprintf(CASE,sizeof CASE,"D=%u rows=%u count=%d sign=%d chunk=%d start=%d",d,rows,count,sign,chunk,start);
    reset(rows,count,start,1);DET=d;long total=0;
    for(int e=0;e<(int)((TT_ITEMS+1)*d)/chunk;e++){turn(sign*chunk);total+=chunk;CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==expect(start,sign,total,count,d));in_step();}
    CHECK(STOCK_CALLS==0);
   }
  }
 /* 2. A full loop of TT_ITEMS items is TT_ITEMS * D counts: every item is visited once, in order, and the focus is back where it started. Both signs, every start, D = 300 / 400 / 600
  * (and the rest), 50-count events 5 ms apart. */
 for(unsigned di=0;di<sizeof details/sizeof *details;di++)for(int sign=-1;sign<=1;sign+=2)for(int start=0;start<TT_ITEMS;start++){
  unsigned d=details[di];snprintf(CASE,sizeof CASE,"loop D=%u sign=%d start=%d",d,sign,start);
  reset(2,TT_ITEMS,start,1);DET=d;int seen[TT_ITEMS]={0},moves=0,last=start;seen[start]=1;long total=0;
  while(total<(long)TT_ITEMS*(long)d){int chunk=(int)d-(int)total%(int)d<50?(int)d-(int)total%(int)d:50;turn(sign*chunk);total+=chunk;
   int at=(int)*word(A,TIO_STOCK_MENU_SELECTED);if(at!=last){moves++;CHECK(mod(last+sign,TT_ITEMS)==at);seen[at]++;last=at;}in_step();}
  CHECK(moves==TT_ITEMS&&loop_ok(seen,start)&&last==start&&(int)*word(A,TIO_STOCK_MENU_SELECTED)==start);CHECK(STOCK_CALLS==0&&SNAPS==TT_ITEMS);
 }
 /* 3. Wrap at both ends: the step past the last item goes to the first, past the first to the last, and the three places the focus lives agree. */
 for(unsigned di=0;di<sizeof details/sizeof *details;di++)for(unsigned rows=1;rows<=3;rows++)for(int count=TT_MIN_VISIBLE;count<=TT_ITEMS;count++)for(int sign=-1;sign<=1;sign+=2){
  unsigned d=details[di];int start=sign<0?0:count-1,target=sign<0?count-1:0;
  snprintf(CASE,sizeof CASE,"wrap D=%u rows=%u count=%d sign=%d",d,rows,count,sign);
  reset(rows,count,start,1);DET=d;
  int events=0;while(events<40&&(int)*word(A,TIO_STOCK_MENU_SELECTED)==start){turn(sign*50);events++;}
  CHECK(events==(int)((d+49)/50));settled(target);CHECK(SNAPS==1&&STOCK_CALLS==0);
  /* one burst of exactly D does the same, and 2 D from the end lands one item past the wrap */
  reset(rows,count,start,1);DET=d;turn(sign*(int)d);settled(target);
  reset(rows,count,start,1);DET=d;turn(sign*2*(int)d);settled(sign<0?count-2:1);
  /* Ping-pong: back the other way after a pause, the same wrap in reverse. */
  reset(rows,count,start,1);DET=d;for(unsigned i=0;i<(d+49)/50;i++)turn(sign*50);settled(target);NOW+=400;
  for(unsigned i=0;i<(d+49)/50;i++)turn(-sign*50);settled(start);
 }
 /* 4. A gesture is a run of counts: a pause over 250 ms or a reversal drops the remainder; jitter (8 counts or fewer) neither counts nor breaks the gesture. */
 for(unsigned di=0;di<sizeof details/sizeof *details;di++){
  unsigned d=details[di];int half=(int)d-50;snprintf(CASE,sizeof CASE,"gesture D=%u",d);
  reset(2,TT_ITEMS,5,1);DET=d;turn(half);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==5);NOW+=300;turn(50);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==5);                      /* idle reset */
  reset(2,TT_ITEMS,5,1);DET=d;turn(half);turn(-8);turn(8);turn(5);turn(0);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==5);turn(50);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==6);   /* jitter ignored, kept */
  reset(2,TT_ITEMS,5,1);DET=d;turn(half);turn(-60);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==5);turn(60);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==5);                  /* reversal reset: -60 started a fresh backward run, +60 a fresh forward one */
  reset(2,TT_ITEMS,5,1);DET=d;turn(half);turn(-60);turn(-(int)d);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==4);                                          /* the fresh backward run steps at D */
  reset(2,TT_ITEMS,5,1);DET=d;turn((int)d+(int)d/2);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==6);turn((int)d/2);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==7);          /* the remainder is carried into the next event */
  reset(2,TT_ITEMS,5,1);DET=d;turn(INT_MAX);in_step();CHECK(STOCK_CALLS==0);reset(2,TT_ITEMS,5,1);DET=d;turn(INT_MIN);in_step();CHECK(STOCK_CALLS==0);
  CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)>=0);
 }
 /* 5. D is read at every event: the same gesture steps at the new value after the phone changed it. */
 reset(2,TT_ITEMS,5,1);DET=300;turn(250);DET=600;turn(250);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==5);turn(100);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==6);   /* 600 now: 600 counts in one gesture */
 reset(2,TT_ITEMS,5,1);DET=600;turn(550);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==5);DET=300;turn(60);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==7);                  /* 610 counts at 300: two items, 10 left */
 /* 6. Not eligible (stock state not safe to re-seat): nothing happens, nothing builds up: the hook writes no index, snaps nothing, and hands stock no delta. */
 for(int sign=-1;sign<=1;sign+=2){
  snprintf(CASE,sizeof CASE,"not eligible sign=%d",sign);
  reset(2,TT_ITEMS,sign<0?0:TT_ITEMS-1,1);DET=400;ELIGIBLE=false;
  for(int i=0;i<30;i++)turn(sign*50);                                                                                           /* 1500 counts: 3.75 items if they were kept */
  CHECK(SNAPS==0&&STOCK_CALLS==0&&(int)*word(A,TIO_STOCK_MENU_SELECTED)==(sign<0?0:TT_ITEMS-1));
  ELIGIBLE=true;turn(sign*100);CHECK(SNAPS==0&&(int)*word(A,TIO_STOCK_MENU_SELECTED)==(sign<0?0:TT_ITEMS-1));                                              /* eligible() runs before the remainder builds: 1500 + 100 would be 4 items */
 }
 /* 7. No menu controller at all (allocation failed): the stock menu keeps its own rate, so the delta goes to stock UNSCALED (never 2x) and the hook steps nothing. */
 for(int sign=-1;sign<=1;sign+=2)for(int delta=100;delta<=900;delta+=400){
  snprintf(CASE,sizeof CASE,"no controller sign=%d delta=%d",sign,delta);
  reset(2,TT_ITEMS,5,1);NOCTRL=true;turn(sign*delta);CHECK(STOCK_CALLS==1&&STOCK_LAST==sign*delta&&SNAPS==0);
 }
 /* 8. The stock direction setting (0x24, ctrl[0xa]) does not reach the menu: the raw sign decides, whatever stock would have done with it. */
 for(unsigned di=0;di<sizeof details/sizeof *details;di++)for(int dir=0;dir<=1;dir++)for(int sign=-1;sign<=1;sign+=2){
  unsigned d=details[di];snprintf(CASE,sizeof CASE,"dir=%d D=%u sign=%d",dir,d,sign);
  reset(3,TT_ITEMS,6,dir);DET=d;turn(sign*(int)d);CHECK((int)*word(A,TIO_STOCK_MENU_SELECTED)==6+sign&&STOCK_CALLS==0);settled(6+sign);
 }
 /* 9. Remote: one injected step is D counts in the launcher (remote_native.c inject_counts): one item every time, either direction, at every D and every position. */
 for(unsigned di=0;di<sizeof details/sizeof *details;di++)for(int sign=-1;sign<=1;sign+=2)for(int start=0;start<TT_ITEMS;start++){
  unsigned d=details[di];snprintf(CASE,sizeof CASE,"remote D=%u sign=%d start=%d",d,sign,start);
  reset(1,TT_ITEMS,start,1);DET=d;turn(sign*(int)d);settled(mod(start+sign,TT_ITEMS));turn(sign*(int)d);settled(mod(start+2*sign,TT_ITEMS));turn(-sign*(int)d);settled(mod(start+sign,TT_ITEMS));CHECK(STOCK_CALLS==0);
 }
 /* 10. The slide direction of a page change on a wrap (grid): last -> first slides forward, first -> last backward, plain steps by order. */
 for(unsigned rows=2;rows<=3;rows++){
  unsigned per=rows*3;
  snprintf(CASE,sizeof CASE,"slide rows=%u",rows);
  reset(rows,TT_ITEMS,TT_ITEMS-1,1);NOW=5000;CHECK(fm_view_update(&VIEW,0,0,0,NOW));CHECK(VIEW.page_motion&&VIEW.page_offset==10);   /* wrap forward */
  reset(rows,TT_ITEMS,0,1);NOW=5000;CHECK(fm_view_update(&VIEW,TT_ITEMS-1,0,0,NOW));CHECK(VIEW.page_motion&&VIEW.page_offset==-10);  /* wrap backward */
  reset(rows,TT_ITEMS,(int)per-1,1);NOW=5000;CHECK(fm_view_update(&VIEW,(int)per,0,0,NOW));CHECK(VIEW.page_motion&&VIEW.page_offset==10);
  reset(rows,TT_ITEMS,(int)per,1);NOW=5000;CHECK(fm_view_update(&VIEW,(int)per-1,0,0,NOW));CHECK(VIEW.page_motion&&VIEW.page_offset==-10);
  reset(rows,TT_ITEMS,0,1);NOW=5000;CHECK(fm_view_update(&VIEW,1,0,0,NOW));CHECK(!VIEW.page_motion&&VIEW.page_offset==0);   /* same page: no slide */
  /* One event can wrap by more than one item: the slide still goes the way the knob turned (the short way round). */
  reset(rows,TT_ITEMS,TT_ITEMS-1,1);NOW=5000;CHECK(fm_view_update(&VIEW,1,0,0,NOW));CHECK(VIEW.page_motion&&VIEW.page_offset==10);    /* last -> 1, two items forward */
  reset(rows,TT_ITEMS,TT_ITEMS-2,1);NOW=5000;CHECK(fm_view_update(&VIEW,0,0,0,NOW));CHECK(VIEW.page_motion&&VIEW.page_offset==10);    /* second last -> 0, two items forward */
  reset(rows,TT_ITEMS,0,1);NOW=5000;CHECK(fm_view_update(&VIEW,TT_ITEMS-2,0,0,NOW));CHECK(VIEW.page_motion&&VIEW.page_offset==-10);   /* 0 -> second last, two items backward */
  reset(rows,TT_ITEMS,1,1);NOW=5000;CHECK(fm_view_update(&VIEW,TT_ITEMS-1,0,0,NOW));CHECK(VIEW.page_motion&&VIEW.page_offset==-10);   /* 1 -> last, two items backward */
 }
 if(FAILS){fprintf(stderr,"%d check(s) failed\n",FAILS);return 1;}
 /* TMG11: with a page open the wheel goes to that page and never to the stock wheel. */
 reset(3,TT_ITEMS,0,1);T.page=(void *)A;{int before=STOCK_CALLS;wheel_hook(A,250);assert(KNOB_PAGE==A&&KNOB_DELTA==250&&STOCK_CALLS==before);}T.page=NULL;
 /* F4: an unarmed menu (tail() is NULL) is stepped by stock alone: one stock_wheel call with the unscaled delta, and the hook writes neither the
  * selected index nor the frame and snaps nothing. */
 for(int sign=-1;sign<=1;sign+=2){
  reset(2,TT_ITEMS,5,1);UNARMED=true;uint32_t frame=*word(A,TIO_STOCK_MENU_FRAME);KNOB_PAGE=NULL;
  turn(sign*250);assert(STOCK_CALLS==1&&STOCK_LAST==sign*250&&SNAPS==0&&KNOB_PAGE==NULL);
  assert(*word(A,TIO_STOCK_MENU_SELECTED)==5&&*word(A,TIO_STOCK_MENU_FRAME)==frame);
 }
 printf("PASS tmg9 wheel hook: one item per D (300..600) through app[TIO_STOCK_MENU_SELECTED] + native_snap, %d items in %d D, wrap at both ends, remote step = D, ctrl.idx/view.selected/label/frame agree for carousel and 2/3 rows, the stock wheel never sees a delta, and an open page gets the wheel\n",(int)TT_ITEMS,(int)TT_ITEMS);
 return 0;
}
#else
/* ---- 1.0.7.22: the knob is stock's ------------------------------------------------------
 * tmg9_wheel_host_test.py slices menu10.c's m8_hook_knob (the entry of stock's knob listener), m8_hook_wheel (the calibration observer
 * and the page routing) and m8_page_up, unchanged, into wheel_hook.inc. The rules: with no module page up, stock's knob step gets the
 * raw count unscaled (stock's own rate; no D stepping on 1.0.7.22), plus the extra of the fast-turn rule when the setting is on and the
 * turn is fast (cases 1 to 6 run with the setting off, case 7 with it on). When that step takes stock's running sum half a tile past an end,
 * and the turn did not come there fast, the list goes on at the other end: one jump to the tile next to it and one stock step back onto it.
 * fm_sync runs last in the same event, so the grid's focus is the selection stock stored; with a page up the page gets the delta and stock's
 * list does not move; an unarmed menu, or a motion state that is not this menu's, is stock's alone. The hook never writes the selected index.
 * The stock model works on the motion state at TIO_STOCK_MENU_MOTION, whose user word (TIO_STOCK_MOTION_USER) is the menu, with stock's own
 * numbers: 0.0017 tiles a count, half of that after the first single step of a turn, a running sum that is set to the tile at every change of
 * tile and runs on past the ends, an index that stays at them, and 100 ms of rest that put the sum back on the tile. Like stock with its
 * spring on, a step never writes the position the row is drawn at: the 16 ms tick does, and there is none here. */
static int FAILS;
#define CHECK(c) do{if(!(c)){FAILS++;if(FAILS<=12)fprintf(stderr,"FAIL line %d: %s (%s)\n",__LINE__,#c,CASE);}}while(0)
static char CASE[160];
_Alignas(16) static uint8_t A[TIO_STOCK_MENU_BYTES],B[TIO_STOCK_MENU_BYTES];   /* the menu object; another object whose motion state uses the same listener */
static uint8_t *const MOTION=A+TIO_STOCK_MENU_MOTION;   /* this menu's motion state */
static uint32_t *word(void *app,unsigned off){return (uint32_t *)(void *)((uint8_t *)app+off);}
static float *real(unsigned off){return (float *)(void *)(MOTION+off);}
static int selected(void){return (int)*word(A,TIO_STOCK_MENU_SELECTED);}
static void *ptr(void *p,unsigned off){void *v;memcpy(&v,(uint8_t *)p+off,sizeof v);return v;}
static void put(void *p,unsigned off,void *v){memcpy((uint8_t *)p+off,&v,sizeof v);}
static M8NativeTail T;static bool UNARMED;static M8NativeTail *tail(void *a){return a==A&&!UNARMED?&T:NULL;}
static int SLOT,FOCUS,MUSIC;static void *slot(void *a){(void)a;return &SLOT;}static void *focus(void *a){(void)a;return &FOCUS;}static void *music(void *a){(void)a;return &MUSIC;}
static bool CAMERA_UP,APPS_UP,FOCUS_UP,MUSIC_UP,NAV_UP,TUNER_UP;static int PAGE_DELTA[6],PAGE_CALLS[6];
static bool tc_native_visible(void *a){assert(a==A);return CAMERA_UP;}static void tc_native_wheel(void *a,int d){assert(a==A);PAGE_DELTA[0]+=d;PAGE_CALLS[0]++;}
static bool tap_service_visible(void *a){assert(a==A);return APPS_UP;}static void tap_service_wheel(void *a,int d){assert(a==A);PAGE_DELTA[1]+=d;PAGE_CALLS[1]++;}
bool tu_service_visible(void *a){assert(a==A);return TUNER_UP;}void tu_service_wheel(void *a,int d){assert(a==A);PAGE_DELTA[5]+=d;PAGE_CALLS[5]++;}
static bool tf_slot_visible(void *a){assert(a==&FOCUS);return FOCUS_UP;}static void tf_slot_wheel(void *a,int d){assert(a==&FOCUS);PAGE_DELTA[2]+=d;PAGE_CALLS[2]++;}
static bool tm_slot_visible(void *a){assert(a==&MUSIC);return MUSIC_UP;}static void tm_slot_wheel(void *a,int d){assert(a==&MUSIC);PAGE_DELTA[3]+=d;PAGE_CALLS[3]++;}
static bool tn_slot_visible(void *a){assert(a==&SLOT);return NAV_UP;}
static void m8_page_knob(void *page,int32_t delta,bool press){assert(page==T.page&&!press);PAGE_DELTA[4]+=delta;PAGE_CALLS[4]++;}
static uint32_t NOW=1000;static uint32_t stream_tick(void){return NOW;}
static int OBSERVED,OBSERVES;static void tgr_knob_observe(void *a,int d,uint32_t n){assert(a==A&&n==NOW);OBSERVED=d;OBSERVES++;}   /* the calibration observer */
static unsigned DETENTS;unsigned tio_knob_detent(void){DETENTS++;return 400;}   /* the hook-owned D of 1.0.6.11: never read on 1.0.7.22 */
unsigned tio_lang(void){return 0;}   /* focus_menu.o reads the module language */
/* stock's knob listener (link.ld stock_knob) and its jump to a tile (stock_motion_jump), as the model above. INDEX and STEP are fields of
 * the motion state that only stock uses. GATE: stock takes input; DIR: its direction byte; LATE: its rest timer has not run yet. */
enum {INDEX=TIO_STOCK_MOTION_COUNT+4,STEP=13,REST_MS=100};
static int COUNT,STOCK_CALLS,JUMPS,FEEDBACKS,SEQ,KNOB_SEQ;static int32_t STOCK_LAST,GOT[2];static void *STOCK_MOTION;
static bool GATE,DIR,LATE;static uint32_t LAST;
static struct {int stock,jumps,feedbacks,syncs,observes,selected;float drawn;} WAS;   /* the state before the last event */
static void stock_knob(int32_t delta,void *motion){
 if(STOCK_CALLS-WAS.stock<2)GOT[STOCK_CALLS-WAS.stock]=delta;
 STOCK_CALLS++;STOCK_LAST=delta;STOCK_MOTION=motion;KNOB_SEQ=++SEQ;
 if(motion!=MOTION||!GATE||(delta>=-1&&delta<=1))return;
 const int at=(int)*word(MOTION,INDEX);LAST=NOW;
 float sum=*real(TIO_STOCK_MOTION_ACCUMULATOR)+(DIR?(float)delta:-(float)delta)*0.0017f*(MOTION[STEP]==1?.5f:1.f);
 const float in=sum<0?0:sum>(float)(COUNT-1)?(float)(COUNT-1):sum;const int to=(int)(in+.5f);
 if(to!=at){*word(MOTION,INDEX)=(uint32_t)to;sum=(float)to;MOTION[STEP]=!MOTION[STEP]&&abs(to-at)==1?1:2;FEEDBACKS++;}
 *word(A,TIO_STOCK_MENU_SELECTED)=(uint32_t)to;*real(TIO_STOCK_MOTION_ACCUMULATOR)=sum;
}
static void stock_motion_jump(void *motion,int to){
 CHECK(motion==MOTION);JUMPS++;SEQ++;to=to<0?0:to>COUNT-1?COUNT-1:to;
 *word(MOTION,INDEX)=(uint32_t)to;*real(TIO_STOCK_MOTION_POSITION)=*real(TIO_STOCK_MOTION_ACCUMULATOR)=(float)to;MOTION[STEP]=0;
}
/* fm_sync (focus_menu_native.c): the grid reads [app+selected]; here it records what it saw and when */
static int SYNCS,SYNC_SEQ,SYNC_SEEN;
void fm_sync(void *app){assert(app==A);SYNCS++;SYNC_SEQ=SEQ;SYNC_SEEN=selected();}
void m8_hook_wheel(void *,int);
/* stock's shortcut chooser: up while its cover word is set */
static uint8_t CHOOSER[TIO_STOCK_CHOOSER_COVER+sizeof(void *)];static void *stock_chooser(void){return CHOOSER;}
static void cover(bool up){put(CHOOSER,TIO_STOCK_CHOOSER_COVER,up?CHOOSER:NULL);}
#include "host_card_layout.h"
#include "notif-v1/notif_card_up.h"   /* the real tio_card_on_screen */
/* stock's notification page: its shown byte and its root, an object of ours that is hidden or not; the item and the reply bar make no difference */
static uint8_t CARD_PAGE[TIO_STOCK_NOTIF_CARD_REPLY+1];static int CARD_ROOT;static bool CARD_HIDDEN;void *volatile tio_notif_page;
bool native_has_flag(void *o,uint32_t flag){assert(o==&CARD_ROOT&&flag==TIO_STOCK_OBJ_FLAG_HIDDEN);return CARD_HIDDEN;}
static void card(int kind,bool reply){
 memset(CARD_PAGE,0,sizeof CARD_PAGE);put(CARD_PAGE,TIO_STOCK_NOTIF_CARD_ROOT,&CARD_ROOT);CARD_HIDDEN=!kind;tio_notif_page=CARD_PAGE;
 CARD_PAGE[TIO_STOCK_NOTIF_CARD_SHOWN]=CARD_PAGE[TIO_STOCK_NOTIF_CARD_VALID]=kind!=0;CARD_PAGE[TIO_STOCK_NOTIF_CARD_KIND]=(uint8_t)kind;CARD_PAGE[TIO_STOCK_NOTIF_CARD_REPLY]=reply;
}
/* remote_native.c tio_knob_counts and tio_knob_wrap, with the real rules, a level the test sets and REMOTE for a step of the phone remote */
static unsigned LEVEL;static TKFast FAST;static TKFEnd END;static bool REMOTE;static int ASKS;static int32_t MORE;
int32_t tio_knob_counts(int32_t delta,int index,int count,uint32_t now){
 ASKS++;CHECK(index==selected()&&count==COUNT&&now==NOW);
 if(REMOTE)tkf_end_stop(&END);else tkf_end_turn(&END,delta,now,index);
 return MORE=tkf_counts(&FAST,delta,now,REMOTE?TKF_OFF:LEVEL,index,count);
}
bool tio_knob_wrap(void){if(tkf_end_held(&END))return false;tkf_stop(&FAST);tkf_end_stop(&END);return true;}
#include "wheel_hook.inc"
static void reset(int count,int start){
 cover(false);tio_notif_page=NULL;
 memset(A,0,sizeof A);memset(B,0,sizeof B);put(A+TIO_STOCK_MENU_MOTION,TIO_STOCK_MOTION_USER,A);put(B+TIO_STOCK_MENU_MOTION,TIO_STOCK_MOTION_USER,B);
 COUNT=count;*word(MOTION,TIO_STOCK_MOTION_COUNT)=(uint32_t)count;*word(MOTION,INDEX)=*word(A,TIO_STOCK_MENU_SELECTED)=(uint32_t)start;
 *real(TIO_STOCK_MOTION_POSITION)=*real(TIO_STOCK_MOTION_ACCUMULATOR)=(float)start;
 memset(&T,0,sizeof T);UNARMED=false;GATE=DIR=true;LATE=REMOTE=false;LAST=NOW;
 CAMERA_UP=APPS_UP=FOCUS_UP=MUSIC_UP=NAV_UP=TUNER_UP=false;memset(PAGE_DELTA,0,sizeof PAGE_DELTA);memset(PAGE_CALLS,0,sizeof PAGE_CALLS);
 STOCK_CALLS=JUMPS=FEEDBACKS=SYNCS=OBSERVES=0;SEQ=KNOB_SEQ=SYNC_SEQ=0;STOCK_LAST=0;STOCK_MOTION=NULL;memset(&WAS,0,sizeof WAS);
 FAST=(TKFast){0};END=(TKFEnd){0};ASKS=0;MORE=0;
}
/* One event, `gap` ms after the one before; stock's rest timer first. */
static void turn(void *menu,uint32_t gap,int32_t raw){
 NOW+=gap;if(NOW-LAST>=REST_MS&&!LATE){*real(TIO_STOCK_MOTION_ACCUMULATOR)=(float)(int)*word(MOTION,INDEX);MOTION[STEP]=0;}
 WAS.stock=STOCK_CALLS;WAS.jumps=JUMPS;WAS.feedbacks=FEEDBACKS;WAS.syncs=SYNCS;WAS.observes=OBSERVES;WAS.selected=selected();WAS.drawn=*real(TIO_STOCK_MOTION_POSITION);
 m8_hook_knob(raw,(uint8_t *)menu+TIO_STOCK_MENU_MOTION);
}
/* After one event of an armed menu with no page up: the observer saw the count first; stock got it once, unscaled, with the rule's extra; fm_sync
 * ran once, after stock's last step, and saw the index stock stored. Over an end there is one jump more, one step back of a tile's counts and
 * one feedback, and before any tick the list stands on the end app with the row half a tile outside it; else the row is not touched. */
static bool stock_moved(int32_t raw){
 const bool over=JUMPS!=WAS.jumps;
 CHECK(OBSERVES==WAS.observes+1&&OBSERVED==(int)raw);
 CHECK(GOT[0]==raw+MORE&&STOCK_CALLS==WAS.stock+(over?2:1)&&STOCK_MOTION==MOTION);
 CHECK(SYNCS==WAS.syncs+1&&SYNC_SEQ==KNOB_SEQ&&SYNC_SEQ==SEQ&&SYNC_SEEN==selected()&&selected()==(int)*word(MOTION,INDEX));
 if(!over){CHECK(*real(TIO_STOCK_MOTION_POSITION)==WAS.drawn);return false;}
 const int last=COUNT-1,to=WAS.selected==last?0:last;
 CHECK(JUMPS==WAS.jumps+1&&GOT[1]==(raw<0?TKF_TILE_COUNTS:-TKF_TILE_COUNTS)&&FEEDBACKS==WAS.feedbacks+1);
 CHECK((WAS.selected==0||WAS.selected==last)&&WAS.selected!=to&&selected()==to&&*real(TIO_STOCK_MOTION_ACCUMULATOR)==(float)to&&MOTION[STEP]==1);
 CHECK(*real(TIO_STOCK_MOTION_POSITION)==(to?(float)COUNT-.5f:-.5f));
 return true;
}
/* An event of the plain list with its checks; true when the list went over an end. */
static bool go(uint32_t gap,int32_t raw){turn(A,gap,raw);return stock_moved(raw);}
/* A fast turn of 60 events of 100 counts to the end it goes to. */
static void spin(int sign){for(int e=0;e<60;e++)go(16,sign*100);}
/* One careful notch after a rest: 600 counts in small events. */
static void notch(int sign){for(int e=0;e<24;e++)go(e?16:200,sign*25);}
int main(void){
 static const int32_t deltas[]={1,-1,8,-8,25,-25,50,-50,294,-294,295,-295,587,-587,588,-588,600,-600,1000,-1000,1176,-1176,100000,-100000,INT32_MAX,INT32_MIN};
 /* 1. Every count, from every item of every list size the grid can have (1..64 items): stock's step gets it unscaled, then the grid. From
  * the end app outward, 295 counts or more are the app at the other end; from any other app the list stops at the end. */
 for(int count=1;count<=64;count+=count<12?1:13)for(unsigned di=0;di<sizeof deltas/sizeof *deltas;di++)for(int start=0;start<count;start++){
  const int32_t d=deltas[di];snprintf(CASE,sizeof CASE,"count=%d delta=%d start=%d",count,(int)d,start);reset(count,start);
  const bool out=count>1&&(d>=295?start==count-1:d<=-295&&start==0);const double free=start+d*.0017+.5;
  CHECK(go(5,d)==out&&selected()==(out?(start?0:count-1):free<0?0:free>count-1?count-1:(int)free));
 }
 /* 2. A slow gesture twice round the list: the grid's focus is stock's index after every event, app by app at stock's rate, over the end too. */
 for(int sign=-1;sign<=1;sign+=2)for(int slow=0;slow<2;slow++){
  const int count=17,chunk=slow?200:25;snprintf(CASE,sizeof CASE,"gesture sign=%d chunk=%d",sign,chunk);reset(count,8);
  int moves=0,events=0;
  while(JUMPS<2&&events<4000){const int at=selected();go(slow?99:16,sign*chunk);events++;
   if(selected()!=at){CHECK(selected()==(at+sign+count)%count);moves++;}}
  CHECK(JUMPS==2&&moves==count+9&&SYNC_SEEN==selected());
 }
 /* 2b. The counts it takes from rest on either end, with stock's direction byte both ways: as for any app. One event reaches the end or
  * goes over it, never both. */
 for(int dir=0;dir<2;dir++)for(int up=0;up<2;up++){
  const int sign=(up!=0)==(dir!=0)?1:-1,from=up?16:0,to=up?0:16;snprintf(CASE,sizeof CASE,"from rest dir=%d up=%d",dir,up);
  reset(17,from);DIR=dir;CHECK(!go(16,sign*294)&&selected()==from);CHECK(!go(16,sign)&&selected()==from);CHECK(go(16,sign*2)&&selected()==to);
  reset(17,from);DIR=dir;CHECK(go(16,sign*295)&&selected()==to);
  reset(17,up?15:1);DIR=dir;CHECK(!go(16,sign*4000)&&selected()==from);
  /* 2c. one careful notch is one app */
  snprintf(CASE,sizeof CASE,"notch dir=%d up=%d",dir,up);reset(17,from);DIR=dir;notch(sign);CHECK(selected()==to&&JUMPS==1);
  /* 2e. while stock takes no input the turn does not build up, and nothing goes over the end */
  snprintf(CASE,sizeof CASE,"blocked dir=%d up=%d",dir,up);reset(17,from);DIR=dir;GATE=false;for(int e=0;e<30;e++)CHECK(!go(16,sign*50));CHECK(selected()==from);
  GATE=true;CHECK(!go(16,sign*250)&&selected()==from);CHECK(go(16,sign*50)&&selected()==to);
  /* 2f. a step of the phone remote is one event of 300 to 600 counts and one app, after a rest; right after a held turn stock's sum still
   * stands past the end, so that step goes nowhere, as before */
  for(int step=300;step<=600;step+=50){
   snprintf(CASE,sizeof CASE,"remote %d dir=%d up=%d",step,dir,up);reset(17,from);DIR=dir;REMOTE=true;CHECK(go(16,sign*step)&&selected()==to&&JUMPS==1);
   for(int rested=0;rested<2;rested++){reset(17,8);DIR=dir;spin(sign);CHECK(selected()==from&&!JUMPS);REMOTE=true;CHECK(go(rested?100:16,sign*step)==(rested!=0)&&selected()==(rested?to:from));}
  }
 }
 /* 2g. Lists of any length: one app never jumps, two and more go round, one notch an app. */
 for(int count=1;count<=9;count++)for(int sign=-1;sign<=1;sign+=2){
  snprintf(CASE,sizeof CASE,"round count=%d sign=%d",count,sign);reset(count,0);
  for(int k=1;k<=2*count;k++){notch(sign);CHECK(selected()==((sign*k)%count+count)%count);}
  CHECK(JUMPS==(count>1?2:0));
 }
 /* 3. A module page up: the page gets the count and stock's list does not move; no fm_sync. The observer still sees it. */
 {bool *up[]={&CAMERA_UP,&APPS_UP,&FOCUS_UP,&MUSIC_UP,NULL,&TUNER_UP};
  for(unsigned k=0;k<6;k++)for(unsigned di=0;di<sizeof deltas/sizeof *deltas;di+=3){
   snprintf(CASE,sizeof CASE,"page %u delta=%d",k,(int)deltas[di]);reset(17,5);if(k!=4)*up[k]=true;else T.page=(M8Page *)(void *)B;
   turn(A,5,deltas[di]);CHECK(STOCK_CALLS==0&&JUMPS==0&&SYNCS==0&&OBSERVES==1&&ASKS==0&&selected()==5);
   CHECK(PAGE_CALLS[k]==1&&PAGE_DELTA[k]==(int)deltas[di]);for(unsigned j=0;j<6;j++)if(j!=k)CHECK(PAGE_CALLS[j]==0);}}
 /* the navigation page takes the knob for itself: nothing moves */
 snprintf(CASE,sizeof CASE,"navigation page");reset(17,5);NAV_UP=true;turn(A,5,600);CHECK(STOCK_CALLS==0&&JUMPS==0&&SYNCS==0&&OBSERVES==1&&selected()==5);
 for(unsigned j=0;j<6;j++)CHECK(PAGE_CALLS[j]==0);
 /* 3b. Stock's shortcut chooser over an open page: neither the page nor stock's list moves; when it goes, the page has the
  * knob again. Over the plain list the knob stays stock's, as in stock. */
 {bool *up[]={&CAMERA_UP,&APPS_UP,&FOCUS_UP,&MUSIC_UP,&NAV_UP,NULL,&TUNER_UP};
  for(unsigned k=0;k<7;k++){snprintf(CASE,sizeof CASE,"chooser over page %u",k);reset(17,5);if(k!=5)*up[k]=true;else T.page=(M8Page *)(void *)B;
   cover(true);turn(A,5,900);turn(A,5,-900);CHECK(STOCK_CALLS==0&&JUMPS==0&&SYNCS==0&&OBSERVES==2&&selected()==5);
   for(unsigned j=0;j<6;j++)CHECK(PAGE_CALLS[j]==0);
   cover(false);turn(A,5,900);{int calls=0;for(unsigned j=0;j<6;j++)calls+=PAGE_CALLS[j];CHECK(calls==(k==4?0:1)&&STOCK_CALLS==0&&JUMPS==0);}}
  snprintf(CASE,sizeof CASE,"chooser over the list");reset(17,5);cover(true);turn(A,5,900);CHECK(STOCK_CALLS==1&&STOCK_LAST==900&&SYNCS==1&&JUMPS==0);}
 /* 3c. A notification card of any kind over an open page, up to the end of its slide-out: the same. It is gone with its root hidden, also if the
  * shown byte stays set, and then the page has the knob again. Over the plain list the knob stays stock's. */
 {static const struct {int kind;bool reply;} cards[]={{1,true},{2,false},{4,false},{1,false}};
  bool *up[]={&CAMERA_UP,&APPS_UP,&FOCUS_UP,&MUSIC_UP,&NAV_UP,NULL,&TUNER_UP};
  for(unsigned c=0;c<4;c++)for(unsigned k=0;k<7;k++){snprintf(CASE,sizeof CASE,"card kind %d reply %d over page %u",cards[c].kind,cards[c].reply,k);
   reset(17,5);if(k!=5)*up[k]=true;else T.page=(M8Page *)(void *)B;
   card(cards[c].kind,cards[c].reply);turn(A,5,900);turn(A,5,-900);CARD_PAGE[TIO_STOCK_NOTIF_CARD_VALID]=0;turn(A,5,900);
   CHECK(STOCK_CALLS==0&&JUMPS==0&&SYNCS==0&&OBSERVES==3&&selected()==5);for(unsigned j=0;j<6;j++)CHECK(PAGE_CALLS[j]==0);
   CARD_HIDDEN=true;turn(A,5,900);CARD_PAGE[TIO_STOCK_NOTIF_CARD_SHOWN]=0;turn(A,5,900);
   {int calls=0;for(unsigned j=0;j<6;j++)calls+=PAGE_CALLS[j];CHECK(calls==(k==4?0:2)&&STOCK_CALLS==0&&JUMPS==0);}}
  snprintf(CASE,sizeof CASE,"card over the list");reset(17,5);card(2,false);turn(A,5,900);CHECK(STOCK_CALLS==1&&STOCK_LAST==900&&SYNCS==1&&JUMPS==0);}
 /* 4. An unarmed menu: stock's knob alone, unscaled; no observer, no page routing, no fm_sync, and stock's stop at the end. */
 for(int sign=-1;sign<=1;sign+=2){snprintf(CASE,sizeof CASE,"unarmed sign=%d",sign);reset(17,sign>0?16:0);UNARMED=true;CAMERA_UP=true;T.page=(M8Page *)(void *)B;
  turn(A,5,sign*900);CHECK(STOCK_CALLS==1&&JUMPS==0&&ASKS==0&&STOCK_LAST==sign*900&&SYNCS==0&&OBSERVES==0&&PAGE_CALLS[0]==0&&PAGE_CALLS[4]==0&&selected()==(sign>0?16:0));}
 /* 5. A motion state that is not this menu's (its user word names another object): stock's alone. */
 snprintf(CASE,sizeof CASE,"foreign motion");reset(17,5);turn(B,5,600);CHECK(STOCK_CALLS==1&&JUMPS==0&&STOCK_LAST==600&&STOCK_MOTION==B+TIO_STOCK_MENU_MOTION&&SYNCS==0&&OBSERVES==0);
 reset(17,16);put(MOTION,TIO_STOCK_MOTION_USER,B);turn(A,5,600);CHECK(STOCK_CALLS==1&&JUMPS==0&&SYNCS==0&&OBSERVES==0);
 /* 6. m8_hook_wheel alone (the hook the knob calls first) never moves stock's list and never steps by D on 1.0.7.22. */
 snprintf(CASE,sizeof CASE,"wheel hook");reset(17,16);m8_hook_wheel(A,1200);CHECK(STOCK_CALLS==0&&JUMPS==0&&SYNCS==0&&OBSERVES==1&&selected()==16);
 CHECK(DETENTS==0);
 /* 7. Fast turns on. The same turn, slow and fast, with the setting off and on: 24 events of 100 counts from app 3 of 40; the rule adds
  * nothing in the first TKF_EXACT. */
 for(LEVEL=0;LEVEL<TKF_LEVELS;LEVEL++)for(int fast=0;fast<2;fast++){
  static const int far[TKF_LEVELS]={10,11,16};
  snprintf(CASE,sizeof CASE,"level %u fast %d",LEVEL,fast);reset(40,3);
  for(int e=0;e<24;e++){const bool start=selected()<3+TKF_EXACT;go(fast?16:80,100);CHECK(MORE>=0&&MORE<=(int)LEVEL*100&&((fast&&!start)||!MORE));}
  CHECK(selected()==(fast?far[LEVEL]:10));
 }
 /* 7b. A fast turn into either end stops there at every setting; the way back is at stock's rate again from its first event, and a new turn
  * after 100 ms goes on at the other end. */
 for(LEVEL=0;LEVEL<TKF_LEVELS;LEVEL++)for(int sign=-1;sign<=1;sign+=2){
  const int end=sign>0?16:0;snprintf(CASE,sizeof CASE,"fast end level %u sign=%d",LEVEL,sign);
  reset(17,8);spin(sign);CHECK(selected()==end&&!JUMPS);go(16,-sign*100);CHECK(MORE==0);
  reset(17,8);spin(sign);CHECK(!go(100,sign*100)&&!go(16,sign*100)&&selected()==end&&go(16,sign*100)&&selected()==16-end);
  /* 7c. the 100 ms are over but stock's rest timer has not run: the sum still stands past the end, and that is not a new crossing */
  snprintf(CASE,sizeof CASE,"late rest level %u sign=%d",LEVEL,sign);
  reset(17,8);spin(sign);LATE=true;CHECK(!go(100,sign*20)&&selected()==end);
  LATE=false;CHECK(!go(100,sign*100)&&!go(16,sign*100)&&go(16,sign*100)&&selected()==16-end);
 }
 /* a module page takes a fast turn as it is */
 LEVEL=TKF_STRONG;snprintf(CASE,sizeof CASE,"fast page");reset(40,39);MUSIC_UP=true;for(int e=0;e<12;e++)turn(A,16,100);CHECK(PAGE_CALLS[3]==12&&PAGE_DELTA[3]==1200&&ASKS==0&&STOCK_CALLS==0&&JUMPS==0);
 LEVEL=TKF_OFF;
 if(FAILS){fprintf(stderr,"%d check(s) failed\n",FAILS);return 1;}
 printf("PASS tmg9 wheel hook 1.0.7.22: stock's knob step gets every count unscaled (1..64 items, +-1..INT32 extremes) and fm_sync follows it in the same event with stock's index; past either end the list goes on at the other, for stock's own 295 counts, one app a notch, both ways; a fast turn goes further by the setting and stops at the end at every setting until a new turn; blocked input, a module page, stock's shortcut chooser, an unarmed menu and a foreign motion never go over an end; no D stepping\n");
 return 0;
}
#endif
