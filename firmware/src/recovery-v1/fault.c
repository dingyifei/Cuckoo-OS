/* EMU ONLY: the backup refresh's fault knob, for the emulator's "failed" job. One file on the data volume, put there by the
 * test, makes the worker's first file write never return ("stall") or fail ("error"), or does the same from the first write
 * of a backup member on ("hangw", "failw"): the old manifest is gone by then. The file is read once per boot, on the
 * worker, at its first write, and stays, so the next boot meets the same fault. The app task's own writes (the
 * attempt counter) are never touched. A candidate tree doesn't have this file; build.py refuse_emu_code checks its image. */
#include "hooks.h"
#include "fault.h"
#include <string.h>
#if !defined(TIO_EMU_ONLY) || !TIO_EMU_ONLY
#error The backup refresh fault knob is only for emulator images
#endif
#define BR_FAULT_PATH "/mnt/nand_data/turbo_br.fault"
enum { FAULT_UNREAD, FAULT_NONE, FAULT_STALL, FAULT_ERROR, FAULT_HANGW, FAULT_FAILW };
static const char words[][6]={"stall","error","hangw","failw"};   /* from FAULT_STALL on */

static uint8_t read_knob(BRTarget *t,const RSVfs *v){
 char text[5];int n=v->size(t,BR_FAULT_PATH);
 if(n<(int)sizeof text||n>(int)sizeof text+1||v->read_at(t,BR_FAULT_PATH,0,text,sizeof text)!=(int)sizeof text)return FAULT_NONE;
 for(unsigned i=0;i<sizeof words/sizeof *words;i++)if(!memcmp(text,words[i],sizeof text))return (uint8_t)(FAULT_STALL+i);
 return FAULT_NONE;
}
int br_fault_write(void *ctx,int fd,const void *src,unsigned bytes){
 BRTarget *t=ctx;BRHooks *h=t->service;
 if(td_gettid()==h->app_tid)return h->write(ctx,fd,src,bytes);
 if(h->fault==FAULT_UNREAD)h->fault=read_knob(t,&h->vfs);
 unsigned file=t->store.file;
 if(h->fault==FAULT_NONE||(h->fault>=FAULT_HANGW&&!h->fired&&(!t->task.exposed||file<BR_DEST||file>=BR_DEST+BR_MANIFEST)))
  return h->write(ctx,fd,src,bytes);
 if(!h->fired){h->fired=true;native_log(1,0,0,0,"[BRF] fault ms=%u tid=%d knob=%s",stream_tick(),td_gettid(),words[h->fault-FAULT_STALL]);}
 while(h->fault==FAULT_STALL||h->fault==FAULT_HANGW)brt_sleep_ms(ctx,1000);   /* never returns, whatever the poll asks: the thread stays in the task table */
 return h->fault==FAULT_ERROR||h->fault==FAULT_FAILW?-RS_IO:h->write(ctx,fd,src,bytes);
}
