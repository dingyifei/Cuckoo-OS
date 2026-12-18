#ifndef TIO_RECOVERY_OBSERVE_H
#define TIO_RECOVERY_OBSERVE_H
#include <stdbool.h>
#include <stdint.h>
typedef struct {
    int boot_tid;
    uint32_t previous_ms;
    bool tick_seen,previous_head;
} REObservation;
const REObservation *lock_recovery_head(void);
void re_observe_boot(REObservation *);
void re_observe_tick(REObservation *,bool);
void re_init_log(unsigned,unsigned,unsigned,unsigned,const char *);
void re_confirm_log(unsigned,unsigned,unsigned,unsigned,const char *);
void re_dispatch_log(unsigned,unsigned,unsigned,unsigned,const char *,unsigned long,int);
uint32_t re_observe_idle(void);
#endif
