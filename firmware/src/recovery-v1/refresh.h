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
/* Is a firmware update under way? For a gate that must refuse during one (the BT shell). App task only, as for
 * br_copy_question: the task that bound the block (the update dispatcher's and the LVGL timers'). Both answer true with no
 * read at all when there is no block, the block has no update service object, or the caller is on another task; so a
 * boot whose slot could not be reached answers true for the whole boot. Neither changes refresh state, a counter, a file
 * or a log, and neither asks the task table.
 *   cheap: stock's busy words only, as the refresh's sample reads them: the mode byte (+4), the eleven other busy fields
 *          and the pending reply word (hooks.h BR_OTA_BUSY, BR_OTA_PENDING_REPLY). No record read, no stock log line.
 *          Doesn't see the boot of a new image until its confirm (the record is PEND there and the busy words are 0).
 *   full:  cheap, or less than 2000 ms since this boot's PEND -> idle confirm (stock's cleanup after it; 1999 ms busy,
 *          2000 ms not), or a boot record that is neither positively idle (magic OTAV, state idle) nor fully erased
 *          (both words 0xffffffff: never written, which stock's own reader calls idle): a failed read of either word,
 *          another magic, PEND, ADOP or any other state, an erased magic with a state that isn't erased. The record read
 *          is last and only when the rest says idle; stock's reader writes log lines per read (two reads for an idle or
 *          erased record), so ask once per admitted command, not on a timer. No window after a confirm that failed, came from
 *          ADOP, or ran on another task (the record answers then). The window recurs for 2 s every 2^32 ms of uptime. */
bool br_update_busy_cheap(void);
bool br_update_busy(void);
#endif
