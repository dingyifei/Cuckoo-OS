#ifndef DND_UP_H
#define DND_UP_H
/* Whether stock focus mode's full-screen overlay ("Do Not Disturb") covers the lens now: manager -> overlay -> LVGL root, and
 * the root not hidden. The same test as stock's own visible check of the overlay. UI thread only. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
extern void *volatile tio_focus_manager;
extern bool native_has_flag(void *,uint32_t);
static inline void *dnd_field(void *p,unsigned off){void *v=NULL;if(p)__builtin_memcpy(&v,(uint8_t *)p+off,sizeof v);return v;}   /* one ldr on the target; any host alignment */
static inline bool dnd_overlay_up(void){
  void *r=dnd_field(dnd_field(tio_focus_manager,TIO_STOCK_FOCUS_MGR_OVERLAY),TIO_STOCK_FOCUS_OVERLAY_ROOT);
  return r&&!native_has_flag(r,TIO_STOCK_OBJ_FLAG_HIDDEN);
}
#endif
