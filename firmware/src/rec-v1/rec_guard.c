/* The recorder list guard (1.0.7.22). Stock's RecorderService::init stops when the recordings list is refused, before it
 * makes its store, and the first "is a recording running?" after that reads through the missing store: a crash about
 * 22 s after every start. Stock writes the list in place, so a power cut while it writes leaves such a list behind.
 *
 * Init's call of the list load comes here (trampolines.S rec_hook_load). A list that loads is left as it is and nothing
 * else happens. A refused list is renamed to recordings_info.bad in its folder (the rename replaces an older .bad) and
 * the list is loaded once more, which then finds no list and starts empty, as stock does with none; init goes on as
 * usual. If the second load fails too, the service's store is made all the same, so the question answers "not
 * recording" and the start survives; init then stops as stock's would. At most two loads, no loop, no file deleted, and
 * the recordings themselves are never touched. One log line, only when the list was refused. */
#include "rec_stock.h"

#define REC_LIST "/mnt/nand_data/recordings/recordings_info.json"
#define REC_BAD "/mnt/nand_data/recordings/recordings_info.bad"

int rec_load(void *service) {
  if (stock_rec_load()) return 1;
  int moved = stock_rename(REC_LIST, REC_BAD);
  int err = moved ? *tap_fs_errno() : 0;
  int ok = stock_rec_load() ? 1 : 0;
  if (!ok) stock_rec_store_new(service);
  native_log(1, 0, 0, 0, "[TurboRec] list refused: rename %d errno %d, second load %d%s", moved, err, ok,
             ok ? "" : ", store asked for, init stops");
  return ok;
}
