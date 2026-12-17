/* Is the refresh worker in the task table? Stock 1.0.7.22's walker (re-gaps/work/TASK-TABLE.md, read): it saves the
 * handler and its argument, raises BASEPRI to 0x80, takes the scheduler lock, reads the live slot count on every
 * iteration, skips empty slots and calls handler(task record, argument) for each other one, then unlocks and restores
 * BASEPRI. The walk cannot be stopped early. pthread_create stores the user's entry, unmodified and with its Thumb bit,
 * at task record +0x3c. Interrupts above the mask still run, so the handler only loads one word, compares it and sets
 * a flag: no call, no log, no allocation, no retained pointer. A record can be in its slot before +0x3c is written;
 * that is why creation and every question run on the same serialized app task (DESIGN.md "Launch and admission"). */
#include "target.h"

enum { ENTRY_AT=0x3c };
extern void re_task_walk(void (*handler)(void *task,void *arg),void *arg);

typedef struct { uintptr_t want; bool found; } Seen;
static void seen(void *task,void *arg){
    Seen *s=arg;
    if(*(const volatile uintptr_t *)((const uint8_t *)task+ENTRY_AT)==s->want)s->found=true;
}
void brt_walk(void *ctx,RWVisit visit,void *out){
    (void)ctx;
    Seen s={(uintptr_t)rw_worker_entry,false};
    re_task_walk(seen,&s);
    if(s.found)visit(rw_worker_entry,out);   /* after the walk, unmasked */
}
bool brt_worker_present(void){return rw_present(brt_walk,NULL);}
