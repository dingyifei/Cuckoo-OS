/* EMU ONLY: the backup refresh's fault knob, for the emulator's "failed" job. One file on the data volume, put there by the
 * test, makes the worker's first file write never return ("stall") or fail ("error"). The file is read once per boot, on
 * the worker, at that first write, and stays, so the next boot meets the same fault. The app task's own writes (the
 * attempt counter) are never touched. A candidate tree doesn't have this file; build.py refuse_emu_code checks its image. */
#include "hooks.h"
#include "fault.h"
#include <string.h>
#if !defined(TIO_EMU_ONLY) || !TIO_EMU_ONLY
#error The backup refresh fault knob is only for emulator images
#endif
#define BR_FAULT_PATH "/mnt/nand_data/turbo_br.fault"
enum { FAULT_UNREAD, FAULT_NONE, FAULT_STALL, FAULT_ERROR };

static uint8_t read_knob(BRTarget *t,const RSVfs *v){
 char text[5];int n=v->size(t,BR_FAULT_PATH);
 if(n<(int)sizeof text||n>(int)sizeof text+1||v->read_at(t,BR_FAULT_PATH,0,text,sizeof text)!=(int)sizeof text)return FAULT_NONE;
 return !memcmp(text,"stall",sizeof text)?FAULT_STALL:!memcmp(text,"error",sizeof text)?FAULT_ERROR:FAULT_NONE;
}
int br_fault_write(void *ctx,int fd,const void *src,unsigned bytes){
 BRTarget *t=ctx;BRHooks *h=t->service;
 if(td_gettid()==h->app_tid)return h->write(ctx,fd,src,bytes);
 if(h->fault==FAULT_UNREAD){
  h->fault=read_knob(t,&h->vfs);
  if(h->fault!=FAULT_NONE)native_log(1,0,0,0,"[BRF] fault ms=%u tid=%d knob=%s",stream_tick(),td_gettid(),h->fault==FAULT_STALL?"stall":"error");
 }
 while(h->fault==FAULT_STALL)brt_sleep_ms(ctx,1000);   /* never returns, whatever the poll asks: the thread stays in the task table */
 return h->fault==FAULT_ERROR?-RS_IO:h->write(ctx,fd,src,bytes);
}
