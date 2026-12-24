#include "dump_core.h"
#include <string.h>
/* A screenshot of what the glasses draw (docs/screenshot-design.md): a copy of the buffer that stock's display controller sends to the panels, 4 bits
 * per pixel. UI thread only. It reads the display's memory and writes none of it; stock's display thread is never held.
 *
 * The buffer is always a whole picture, but the display thread can interrupt this one and compose the next frame in the middle
 * of the copy. So each try looks before and after: nothing waiting, no redraw owed, nothing being sent, and the same clock
 * reading of the last compose. A frame counts as waiting from its hand-over until the panels have it, so a compose that
 * began before the copy shows in the first look, and one that began during it in the second. */
_Static_assert(TDD_SHOT_WIDTH==2*TDD_SHOT_ROW,"two pixels in a byte");
/* Stock's selector: how the controller sends the last frame. */
enum {LCD_WHOLE=0,LCD_PART,LCD_EACH_FROM_MAIN,LCD_EACH};
static int limited(int v,int most){return v>most?most:v<-most?-most:v;}
/* The first byte of the picture that the eye gets, as the controller works it out. Its two eye buffers, which alone hold
 * overlays with depth, count only with the last selector and their flag; every other way sends the main one to both. */
static const uint8_t *picture(const TDDScreen *s,unsigned eye){
 const uint8_t *from=s->selector==LCD_EACH&&s->eyes?(eye==TDD_EYE_RIGHT?s->right:s->left):s->main;
 int shift=s->selector==LCD_EACH_FROM_MAIN||s->selector==LCD_EACH?(eye==TDD_EYE_RIGHT?s->shift_right:s->shift_left):0;
 return from+s->margin-limited(shift,s->margin);
}
static uint8_t panel_row(const TDDScreen *s){return (s->selector==LCD_PART||s->selector==LCD_EACH)&&s->panel_row>0?(uint8_t)s->panel_row:0;}
static bool still(const TDDScreen *s){return s->panel&&!s->waiting&&!s->refresh&&!s->busy;}
static bool take(TDDState *d){
 TDDScreen a,b;uint8_t *out=d->x.list;
 if(!dump_io_screen(&a)||!still(&a)||!dump_io_uncovered())return false;
 const uint8_t *from=picture(&a,d->shot_eye);
 for(unsigned y=0;y<TDD_SHOT_HEIGHT;y++)memcpy(out+TDD_SHOT_HEAD+y*TDD_SHOT_ROW,from+y*a.stride,TDD_SHOT_ROW);
 if(!dump_io_screen(&b)||!still(&b)||b.compose!=a.compose||b.frame!=a.frame||picture(&b,d->shot_eye)!=from||panel_row(&b)!=panel_row(&a))return false;
 TDDShotHead h;memset(&h,0,sizeof h);
 h.compose=a.compose;h.uptime=dump_io_ms();h.eye=d->shot_eye;h.selector=a.selector;h.eyes=a.eyes;h.panel_row=panel_row(&a);h.tries=d->shot_tries;
 h.shift_left=a.shift_left;h.shift_right=a.shift_right;dump_io_build(h.build);
 tsc_encode(out,&h);return true;
}
unsigned dump_shot_command(TDDState **state,const TDDCommand *q){
 unsigned gate=dump_io_shot_gate();if(gate!=TDD_R_OK)return gate;
 TDDState *d=*state;TDDScreen s;
 if(d&&(d->session||__atomic_load_n(&d->open,__ATOMIC_ACQUIRE)))return TDD_R_BUSY;   /* a screenshot, a flash copy or the installer check */
 if(!dump_io_screen(&s)||!s.panel)return TDD_R_SCREEN_OFF;
 if(!d){d=dump_io_alloc(8,sizeof *d);if(!d)return TDD_R_MEMORY;memset(d,0,sizeof *d);dump_publish(state,d);}
 uint32_t id=dump_io_random();
 d->shot_session=id?id:1;d->shot_eye=q->region;d->shot_tries=0;d->ready=0;
 d->shot_ms=d->active_ms=d->poke_ms=dump_io_ms();d->shot=TDD_SHOT_TAKING;d->open=1;
 TDDJob j={.session=d->shot_session,.sequence=q->sequence,.region=q->region};
 if(dump_io_post(DUMP_JOB_SHOT,&j))return TDD_R_OK;
 d->shot=TDD_SHOT_NONE;d->open=0;return TDD_R_MEMORY;
}
/* The control thread frees and answers. If the job is lost, the idle check of dump_tick ends it. */
static void stop(TDDState *d,unsigned why){TDDJob j={.region=(uint8_t)why};d->shot=TDD_SHOT_HANDED;(void)dump_io_post(DUMP_JOB_STOP,&j);}
void dump_shot_tick(TDDState *d){
 unsigned gate=dump_io_shot_gate();if(gate!=TDD_R_OK){stop(d,gate);return;}
 if(!__atomic_load_n(&d->ready,__ATOMIC_ACQUIRE)){if((uint32_t)(dump_io_ms()-d->shot_ms)>=TDD_SHOT_WAIT_MS)stop(d,TDD_R_STOCK_BUSY);return;}
 TDDScreen s;if(dump_io_screen(&s)&&!s.panel){stop(d,TDD_R_SCREEN_OFF);return;}
 d->shot_tries++;
 if(take(d)){
  TDDJob j={.id=d->shot_tries};d->shot=TDD_SHOT_HANDED;d->poke_ms=dump_io_ms();
  if(!dump_io_post(DUMP_JOB_TAKEN,&j))stop(d,TDD_R_MEMORY);
 }else if(d->shot_tries>=TDD_SHOT_TRIES)stop(d,TDD_R_SCREEN_BUSY);
}
