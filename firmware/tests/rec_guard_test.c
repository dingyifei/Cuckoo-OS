/* The recorder list guard (src/rec-v1/rec_guard.c) against stand-ins for stock's list load, rename, errno, store maker
 * and log. Prints PASS, or a FAIL line per broken rule and exits 1. tests/rec_guard_host_test.py runs it and checks
 * that a broken copy of the guard fails it for each rule. */
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include "rec-v1/rec_stock.h"

#define LIST "/mnt/nand_data/recordings/recordings_info.json"
#define BAD "/mnt/nand_data/recordings/recordings_info.bad"
#define MAX_LOADS 4

static int answers[MAX_LOADS], loads, renames, rename_rc, errno_value, errno_reads, stores, store_fails, logs, failed;
static void *store_service, *store_made;
static char from[128], to[128], line[256];
static int service_token;   /* stands in for the service: only its address is passed around */

int stock_rec_load(void) { int a = loads < MAX_LOADS ? answers[loads] : 1; loads++; return a; }
int stock_rename(const char *f, const char *t) {
  renames++; snprintf(from, sizeof from, "%s", f); snprintf(to, sizeof to, "%s", t); return rename_rc;
}
int *tap_fs_errno(void) { errno_reads++; return &errno_value; }
void stock_rec_store_new(void *service) { stores++; store_service = service; store_made = store_fails ? NULL : service; }
void native_log(unsigned level, unsigned a, unsigned b, unsigned c, const char *format, ...) {
  (void)level; (void)a; (void)b; (void)c;
  va_list ap; va_start(ap, format); vsnprintf(line, sizeof line, format, ap); va_end(ap); logs++;
}

static void start(int first, int second, int rename_answer, int err) {
  memset(answers, 0, sizeof answers); answers[0] = first; answers[1] = second;
  loads = renames = errno_reads = stores = store_fails = logs = 0; rename_rc = rename_answer; errno_value = err;
  store_service = store_made = NULL; from[0] = to[0] = line[0] = 0;
}
static void check(int ok, const char *rule, const char *what) {
  if (!ok) { failed = 1; fprintf(stderr, "FAIL rule %s: %s\n", rule, what); }
}

int main(void) {
  void *service = &service_token;

  /* 1. A list that loads (or no list): one load, nothing renamed, no store, no log, the loader's answer. */
  start(1, 0, 0, 0);
  int r = rec_load(service);
  check(r == 1, "fine", "answer 1");
  check(loads == 1 && renames == 0 && stores == 0 && errno_reads == 0, "fine", "one load and nothing else");
  check(logs == 0, "log", "no line for a list that loads");

  /* 2. Refused, then accepted after the rename: the list set aside in its own folder, one more load, init goes on. */
  start(0, 1, 0, 0);
  r = rec_load(service);
  check(r == 1, "again", "answer of the second load (1)");
  check(loads == 2, "again", "exactly two loads");
  check(renames == 1 && !strcmp(from, LIST) && !strcmp(to, BAD), "aside", "renamed once, list to recordings_info.bad beside it");
  check(stores == 0, "again", "no store asked for: init makes it");
  check(logs == 1 && strstr(line, "[TurboRec] list refused: rename 0 errno 0, second load 1") != NULL, "log", "one line");

  /* 3. Refused twice: the store is made with the service that came in, and init stops as stock's would (answer 0). */
  start(0, 0, 0, 0);
  r = rec_load(service);
  check(r == 0, "answer", "answer of the second load (0)");
  check(loads == 2, "twice", "exactly two loads, no loop");
  check(stores == 1 && store_service == service && store_made == service, "store", "one store, for this service");
  check(logs == 1 && strstr(line, "second load 0, store asked for") != NULL, "log", "one line that names the store");

  /* 4. The rename fails (read-only storage): its errno is logged, the list is loaded once more all the same. */
  start(0, 0, -1, 30);
  r = rec_load(service);
  check(r == 0 && loads == 2 && renames == 1 && stores == 1 && store_service == service, "rename", "two loads, one store");
  check(errno_reads == 1 && logs == 1 && strstr(line, "rename -1 errno 30, second load 0") != NULL, "errno", "errno in the line");
  start(0, 1, -1, 24);   /* a failure that passes: the second load takes the list after all */
  r = rec_load(service);
  check(r == 1 && loads == 2 && stores == 0 && logs == 1 && strstr(line, "rename -1 errno 24, second load 1"), "rename",
        "second load's answer, no store");

  /* 5. Refused twice and no memory for the store: asked for once, no retry, no third load; stock's word stays 0. */
  start(0, 0, 0, 0); store_fails = 1;
  r = rec_load(service);
  check(r == 0 && stores == 1 && store_made == NULL && loads == 2 && logs == 1, "once", "one store request and nothing more");

  /* 6. Init calls the load again after its own cleanup: each call stands alone. */
  start(1, 1, 0, 0);
  r = rec_load(service);
  r += rec_load(service);
  check(r == 2 && loads == 2 && renames == 0 && logs == 0, "fine", "two calls, each one load");

  if (failed) return 1;
  printf("rec_guard: PASS (6 cases)\n");
  return 0;
}
