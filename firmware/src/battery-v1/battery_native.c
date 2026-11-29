/* Battery readout and charge hold: the stock bindings (docs/battery-design.md). One TBQ: command reads one page of
 * registers from one MAX17335, or starts or ends a charge hold, and answers at once on the UI thread
 * (LauncherThreadMsgHandler, through tgr_native_message). The readout reads only, on request only. The hold's state
 * lives in the PIN lock's heap state (lock_hold_any; the module has no .data or .bss); the gauge work queue reaches it
 * through battery_hold_skip, called by hold_hook_keepalive (trampolines.S) at every keep-alive. */
#include "battery_service.h"
#include "battery_hold.h"
#include "../battery_stock.h"
#include <stddef.h>
extern void *nav_monitors(void),*nav_link(void *),*fm_system(void *);
extern unsigned tgr_ota_status(void *);
extern bool nav_bonded(void *);
extern int nav_connection(unsigned),tdp_rnlink_send(unsigned,const uint8_t *,unsigned,void *);
extern TBHold *lock_hold_any(void);   /* lock-v1/lock_native.c: any thread; NULL before the lock exists or while its anchor is displaced */

/* The lock's TLK: gate (lock_native.c tlk_allowed): no OTA running, bonded, connected. */
static bool tba_allowed(void){
 void *m=nav_monitors(),*l=m?nav_link(m):NULL,*sys=m?fm_system(m):NULL;
 return l&&sys&&tgr_ota_status(sys)==0&&nav_bonded(l)&&nav_connection(TIO_STOCK_LINK_CONNECTED);
}
/* Stock's checked read wrapper, repeated: NULL record or out -> -22, ship mode -> -108, else the read primitive. */
static int tba_read(void *ctx,unsigned chip,uint16_t reg,uint16_t *out){
 (void)ctx;void *dev=chip?gauge_dev_right():gauge_dev_left();
 if(!dev||!out)return -22;
 if(!gauge_awake(dev))return -108;
 return gauge_read_raw(dev,reg,out);
}
/* Returns true when the message was a TBQ: command (answered or dropped). UI thread. */
bool battery_native_message(const uint8_t *data,unsigned bytes){
 uint8_t raw[32];if(!tba_uncarrier(data,bytes,raw,false))return false;
 TBQCommand q;if(!tbq_decode(raw,sizeof raw,&q))return true;
 bool allowed=tba_allowed();TBAReply r;
 if(q.op==TBQ_OP_READ_PAGE){
  if(!allowed)tbh_end(lock_hold_any(),TBH_END_GATE);   /* a phone that fails the gate ends any hold */
  tba_service(&q,allowed,tba_read,NULL,&r);
 }else{
  /* A HOLD needs both chips' Config2 read with BlockDis clear (battery_hold.h). Read only when the gate allows it, and
     the right chip only when the left one passed: the same read path as the readout, no write. */
  bool safe=false;
  if(q.op==TBQ_OP_HOLD&&allowed){
   uint16_t v=0;int rc=tba_read(NULL,0,TBH_CONFIG2,&v);safe=tbh_config2_safe(rc,v);
   if(safe){v=0;rc=tba_read(NULL,1,TBH_CONFIG2,&v);safe=tbh_config2_safe(rc,v);}
  }
  tbh_service(&q,allowed,safe,lock_hold_any(),gauge_ticks(),&r);
 }
 uint8_t out[74];tba_encode(raw,&r);tba_carrier(out,raw,true);(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,sizeof out,NULL);
 return true;
}
/* The keep-alive decision (gauge work-queue thread, from hold_hook_keepalive). Nonzero: skip stock's keep-alive this
 * time. Zero (stock runs) when there is no hold state, when the record is neither chip's, and on every way out of a
 * hold (battery_hold.h). No lock, no wait, no bus access. */
int battery_hold_skip(void *dev){
 TBHold *h=lock_hold_any();if(!h)return 0;
 int chip=!dev?-1:dev==gauge_dev_left()?0:dev==gauge_dev_right()?1:-1;
 return tbh_skip(h,chip,gauge_ticks())?1:0;
}
