/* The camera page for tests/page_fonts_test.c: the real camera_native.c, opened as from the menu and drawn in every phase, on stubbed stock. */
#include "camera-v1/camera_native.c"
#include <assert.h>
#include <stdlib.h>
static _Alignas(16) uint8_t vm[1024],app[0x400];static uint32_t clock_ms=1000;static TNNavSlot nav;
void *volatile tio_view_manager_global=vm;
void *stream_memalign(size_t a,size_t n){void *p;return posix_memalign(&p,a<16?16:a,n)?NULL:p;}
void stream_free(void *p){free(p);}
void *stream_timer_create(void (*f)(void *),uint32_t ms,void *u){(void)f;(void)ms;(void)u;return vm;}
void stream_timer_delete(void *t){(void)t;}
void *stream_event_user(void *e){return e;}
void *stream_add_event(void *o,void (*f)(void *),uint32_t k,void *u){(void)o;(void)f;(void)k;(void)u;return vm;}
uint32_t stream_tick(void){return clock_ms;}
void *nav_monitors(void){return vm;}
void *nav_link(void *m){return m;}
void *nav_input(void *m){return m;}
void *nav_ensure_menu(void *m){(void)m;return app;}
const char *nav_top_app(void){return "com.rayneo.liteos.launcher";}
bool nav_bonded(void *l){(void)l;return true;}
bool nav_folded(void *i){(void)i;return false;}
bool ce_extension_idle(void){return true;}
bool focus_screen_on(void){return true;}
int nav_connection(unsigned k){(void)k;return 1;}
int tdp_rnlink_send(unsigned k,const uint8_t *p,unsigned n,void *u){(void)k;(void)p;(void)n;(void)u;return 0;}
void nav_set_state(void *m,unsigned s){(void)m;(void)s;}
void nav_stop_event(void *e){(void)e;}
void native_report_activity(void){}
unsigned native_event_code(void *e){(void)e;return 0;}
unsigned native_event_key(void *e){(void)e;return 0;}
bool tap_service_visible(void *a){(void)a;return false;}
bool tn_slot_visible(TNNavSlot *n){(void)n;return false;}
bool tm_slot_visible(TMMusicSlot *m){(void)m;return false;}
bool tf_slot_visible(TFSlot *f){(void)f;return false;}
bool tu_service_visible(void *a){(void)a;return false;}
void fm_sync(void *a){(void)a;}
void *volatile tio_focus_manager;
bool native_has_flag(void *o,uint32_t f){(void)o;(void)f;return false;}
unsigned tio_knob_detent(void){return 400;}
void camera_page(void *parent,void (*each)(const char *)){
 void *p=app;memcpy(vm+TIO_STOCK_MANAGER_MENU,&p,sizeof p);memcpy(app+TIO_STOCK_MENU_ROOT,&parent,sizeof parent);
 M8NativeTail *t=m8_tail_at(app);memset(t,0,sizeof *t);t->canary=m8_tail_key(app);t->navigation=&nav;
 TCSlot *s=nav.camera=tc_slot_create(app);assert(s&&tc_slot_open(s));TCControl *c=s->control;each("camera-set-up");
 c->sid=1;c->remaining=3000;tio_hint_enter(&c->th,clock_ms);
 static const char *const names[]={"camera-wait","camera-live","camera-countdown","camera-taking","camera-saved","camera-error"};
 for(c->phase=TC_WAIT;c->phase<=TC_ERROR;c->phase++){c->zoom=c->phase==TC_LIVE?100:10000;render_status(c);each(names[c->phase]);}
 void *root=c->root;c->root=NULL;tn_lvgl_widgets().destroy(NULL,root);stream_free(c->frame);c->frame=NULL;stream_free(c);stream_free(s);nav.camera=NULL;
}
