#ifndef TIO_RECOVERY_REFRESH_H
#define TIO_RECOVERY_REFRESH_H
/* The backup refresh as the rest of the module sees it (hooks.c): the lock's tick, the status record and the flash copy's
 * gate call these. Nothing here starts, admits or refuses an update. */
#include <stdbool.h>
#include "../diagnostics-v1/backup_probe.h"

/* lock-v1/lock_native.c: the block's one slot, in LockCtl. The slot is found through the anchor head only (any thread);
 * NULL before the lock exists and while the anchor is displaced. The update service's init binds a block into it once;
 * nothing ever frees one. */
void **lock_refresh_slot(void);
void *lock_refresh_any(void);

/* UI thread, from the lock's tick (every tick; it acts at most once a second): the dispatcher's poll on the LVGL timer,
 * and the task-table question while a worker may be in it. state is the slot's value (NULL: returns at once). */
void br_hook_tick(void *state);
/* The worker's state for the status record, a TDBackupRefresh value (diagnostics-v1/diagnostics.h, bits 10 to 12): running or
 * stalled while a worker is in the task table; not complete for the rest of a start whose worker ended without a verified set;
 * else not known, and only then the light check below says it. */
unsigned br_refresh_status(void);
/* The light check, on the app task at a status query: is the running build's published set still there, with the manifest and
 * the sizes that its receipt names? It shares the status probe's one pass and adds one read, the receipt. The pass lives in
 * this feature's block (NULL without one, or on another task) and is dropped when a worker starts or has ended, when a
 * transfer starts and at the confirm. */
TDBackupPass *br_light_pass(void);
bool br_light_known(void *ctx,const char *name,size_t n,const uint8_t *data,uint64_t bytes);   /* TDBackupIO.known */
/* The state for a word of this pass: verified, not complete, or not known (not done yet, something could not be checked, an
 * adopt is owed, no pass). */
unsigned br_light_state(const TDBackupPass *pass,const TDBackupWord *word);
/* The log line of one status query, with the word as it is sent and the ms the query has held the app task so far. The same
 * state and counts again are logged every tenth time only: the phone asks often while its page is open. */
void br_query_log(const TDBackupWord *word,uint32_t ms);
/* The flash copy's gate (dump-v1/dump_native.c dump_io_gate): is the refresh worker in the task table? A yes is logged. */
bool br_copy_question(void);
#endif
