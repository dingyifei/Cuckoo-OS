/* Battery readout: the stock bindings (docs/battery-design.md). One TBQ: command reads one page of registers from one
 * MAX17335 and answers at once, on the UI thread (LauncherThreadMsgHandler, through tgr_native_message). Reads only,
 * on request only: no timer, no stored state, no globals. */
#include "battery_service.h"
#include "../battery_stock.h"
#include <stddef.h>
extern void *nav_monitors(void),*nav_link(void *),*fm_system(void *);
extern unsigned tgr_ota_status(void *);
extern bool nav_bonded(void *);
extern int nav_connection(unsigned),tdp_rnlink_send(unsigned,const uint8_t *,unsigned,void *);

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
 TBAReply r;tba_service(&q,tba_allowed(),tba_read,NULL,&r);
 uint8_t out[74];tba_encode(raw,&r);tba_carrier(out,raw,true);(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,sizeof out,NULL);
 return true;
}
