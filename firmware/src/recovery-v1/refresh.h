#ifndef TIO_RECOVERY_REFRESH_H
#define TIO_RECOVERY_REFRESH_H
/* The backup refresh as the rest of the module sees it (hooks.c): the lock's tick, the status record and the flash copy's
 * gate call these. Nothing here starts, admits or refuses an update. */
#include <stdbool.h>

/* lock-v1/lock_native.c: the block's one slot, in LockCtl. The slot is found through the anchor head only (any thread);
 * NULL before the lock exists and while the anchor is displaced. The update service's init binds a block into it once;
 * nothing ever frees one. */
void **lock_refresh_slot(void);
void *lock_refresh_any(void);

/* UI thread, from the lock's tick (every tick; it acts at most once a second): the dispatcher's poll on the LVGL timer,
 * and the task-table question while a worker may be in it. state is the slot's value (NULL: returns at once). */
void br_hook_tick(void *state);
/* The refresh state for the status record, a TDBackupRefresh value (diagnostics-v1/diagnostics.h, bits 10 to 12): from
 * the block when it is reachable, else from the task table (running) or not known. */
unsigned br_refresh_status(void);
/* The flash copy's gate (dump-v1/dump_native.c dump_io_gate): is the refresh worker in the task table? A yes is logged. */
bool br_copy_question(void);
#endif
