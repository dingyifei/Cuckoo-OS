/* Host test of G, the card features' off switch (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, section 7.1,
 * cases 1-5): the real src/notif-v1/notif_card_up.c over the real src/board-emu-v2/tb_guard.c (this file includes the
 * guard's host copy, so its timer callback and state type are the shipped ones). Built by notif_paging_host_test.py with
 * the host stock_layout.h (doubled pointer offsets) and the glue test's small board.h (TB_TRACE 0).
 *
 * Every file, allocation, timer-create, log and link stub of the guard aborts when called; stream_timer_next serves a test
 * list. Case 6 (the hold's caller with the guard off, TLK_OFF and TLK_UNLOCKED) is tests/wheel_hold_test.c's real-predicate
 * form, built by tests/wheel_hold_host_test.py over the same real tb_guard.c. */
#define WORLD_REAL_GUARD 1
#include "notif_paging_world.h"
#include "notif-v1/notif_card_up.h"
#include "board-emu-v2/tb_guard.c"

#define NEVER(name) do { printf("FAIL %s called\n", name); abort(); } while (0)
void *tap_fs_fopen(const char *p, const char *m) { (void)p; (void)m; NEVER("tap_fs_fopen"); }
size_t tap_fs_fread(void *p, size_t a, size_t b, void *f) { (void)p; (void)a; (void)b; (void)f; NEVER("tap_fs_fread"); }
size_t tap_fs_fwrite(const void *p, size_t a, size_t b, void *f) { (void)p; (void)a; (void)b; (void)f; NEVER("tap_fs_fwrite"); }
int tap_fs_ferror(void *f) { (void)f; NEVER("tap_fs_ferror"); }
int tap_fs_feof(void *f) { (void)f; NEVER("tap_fs_feof"); }
int tap_fs_fflush(void *f) { (void)f; NEVER("tap_fs_fflush"); }
int tap_fs_fileno(void *f) { (void)f; NEVER("tap_fs_fileno"); }
int tap_fs_fclose(void *f) { (void)f; NEVER("tap_fs_fclose"); }
int tap_fs_fsync(int fd) { (void)fd; NEVER("tap_fs_fsync"); }
int *tap_fs_errno(void) { NEVER("tap_fs_errno"); }
int tap_fs_statfs(const char *p, void *w) { (void)p; (void)w; NEVER("tap_fs_statfs"); }
void *stream_memalign(size_t a, size_t n) { (void)a; (void)n; NEVER("stream_memalign"); }
void stream_free(void *p) { (void)p; NEVER("stream_free"); }
void *stream_timer_create(void (*cb)(void *), uint32_t per, void *u) { (void)cb; (void)per; (void)u; NEVER("stream_timer_create"); }
void stream_timer_period(void *t, uint32_t p) { (void)t; (void)p; NEVER("stream_timer_period"); }
uint32_t stream_tick(void) { NEVER("stream_tick"); }
void native_log(unsigned a, unsigned b, unsigned c, unsigned d, const char *f, ...) { (void)a; (void)b; (void)c; (void)d; (void)f; NEVER("native_log"); }
void *nav_link(void *m) { (void)m; NEVER("nav_link"); }
bool nav_bonded(void *l) { (void)l; NEVER("nav_bonded"); }
int nav_connection(unsigned s) { (void)s; NEVER("nav_connection"); }

/* The host LVGL timer list (the glue test's layout: callback and user at the host offsets). */
typedef struct T { uint8_t pad[16]; void (*cb)(void *); void *user; struct T *next; } T;
_Static_assert(offsetof(T, cb) == TIO_STOCK_TIMER_CB && offsetof(T, user) == TIO_STOCK_TIMER_USER, "the host timer layout");
static T nodes[600];
static T *head;
static int n_timer_next;
static void other_tick(void *t) { (void)t; }
void *stream_timer_next(void *t) { n_timer_next++; return t ? ((T *)t)->next : head; }
static void list_of(unsigned n, int circular)
{
  memset(nodes, 0, sizeof nodes);
  for (unsigned i = 0; i < n; i++) {
    nodes[i].cb = other_tick;
    nodes[i].next = i + 1 < n ? &nodes[i + 1] : circular ? &nodes[0] : NULL;
  }
  head = n ? &nodes[0] : NULL;
}
static TBGState guard_block;
static void guard_at(unsigned i, unsigned decided)
{
  memset(&guard_block, 0, sizeof guard_block);
  guard_block.magic = TBG_MAGIC;
  guard_block.timer = &nodes[i];
  guard_block.decided = (uint8_t)decided;
  nodes[i].cb = tbg_tick;
  nodes[i].user = &guard_block;
}

int main(void)
{
  W_card(&W_other);
  W_screen_on = 0;   /* stage 3 stops at its first call: "reached" means focus_screen_on was called once */

  /* 1: before the decision (no guard timer in a 40-node list): false after exactly 41 walk steps, nothing else called. */
  list_of(40, 0);
  W_reset_counts();
  n_timer_next = 0;
  CHECK(!tio_card_up(W_indev[2]));
  CHECK(n_timer_next == 41 && W_calls() == 0);

  /* 2: every off decision and an out-of-range value: false, the same stub set; the two on decisions reach stage 3. */
  const unsigned off[] = {TBG_OFF_TRIPPED, TBG_OFF_STAYS, TBG_OFF_WRITE, TBG_OFF_READ, TBG_OFF_UNMOUNTED, TBG_OFF_NOTIMER, 8u};
  CHECK(TBG_OFF_TRIPPED == 2 && TBG_OFF_NOTIMER == 7);
  for (unsigned k = 0; k < sizeof off / sizeof *off; k++) {
    list_of(40, 0);
    guard_at(17, off[k]);
    W_reset_counts();
    n_timer_next = 0;
    CHECK(!tio_card_up(W_indev[2]));
    CHECK(n_timer_next == 18 && W_calls() == 0);
  }
  const unsigned on[] = {TBG_ON, TBG_ON_PROBATION};
  for (unsigned k = 0; k < 2; k++) {
    list_of(40, 0);
    guard_at(17, on[k]);
    W_reset_counts();
    CHECK(!tio_card_up(W_indev[2]));   /* false only because the screen is off */
    CHECK(n_screen == 1 && W_calls() == 1);
  }
  /* A guard block whose magic or back-pointer is wrong is not the guard: false. */
  list_of(40, 0);
  guard_at(17, TBG_ON);
  guard_block.magic = 0;
  W_reset_counts();
  CHECK(!tio_card_up(W_indev[2]) && W_calls() == 0);
  guard_block.magic = TBG_MAGIC;
  guard_block.timer = &nodes[3];
  W_reset_counts();
  CHECK(!tio_card_up(W_indev[2]) && W_calls() == 0);

  /* 3: a circular 600-node list with no guard: exactly 512 walk steps, false. */
  list_of(600, 1);
  n_timer_next = 0;
  W_reset_counts();
  CHECK(!tio_card_up(W_indev[2]));
  CHECK(n_timer_next == 512 && W_calls() == 0);

  /* 4: stage 1 false in each of its five ways: no walk step at all. */
  list_of(40, 0);
  guard_at(17, TBG_ON);
  for (unsigned way = 0; way < 5; way++) {
    W_card(&W_other);
    if (way == 0) tio_notif_page = NULL;
    if (way == 1) W_page[TIO_STOCK_NOTIF_CARD_VALID] = 0;
    if (way == 2) W_page[TIO_STOCK_NOTIF_CARD_KIND] = 2;
    if (way == 3) W_page[TIO_STOCK_NOTIF_CARD_SHOWN] = 0;
    if (way == 4) W_page[TIO_STOCK_NOTIF_CARD_REPLY] = 1;
    n_timer_next = 0;
    W_reset_counts();
    CHECK(!tio_card_up(W_indev[2]) && !tio_card_up_any());
    CHECK(n_timer_next == 0 && W_calls() == 0);
  }

  /* 5: tio_card_up_any with the guard off: no input-device walk (it comes after G). */
  W_card(&W_other);
  list_of(40, 0);
  guard_at(17, TBG_OFF_TRIPPED);
  W_reset_counts();
  CHECK(!tio_card_up_any());
  CHECK(n_next == 0 && n_type == 0 && W_calls() == 0);
  guard_at(17, TBG_ON);
  W_reset_counts();
  CHECK(tio_card_up_any());   /* the positive control: every input true */
  CHECK(n_next == 3);

  printf("notif_card_up_guard_test: %s\n", failures ? "FAILED" : "PASS");
  free(W_page);
  return failures != 0;
}
