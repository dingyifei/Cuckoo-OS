/* EMU-ONLY custom board (src/board-emu-v1/board.c), host model. Host only: no device, no stock bytes, not in any gate.
 *
 * The whole of board.c is compiled into this file against the stubs below (a tiny LVGL model: objects with a child list
 * where LVGL 9 keeps it, a HIDDEN flag, DELETE callbacks; timers with the user word where stock keeps it). It checks:
 * the P3e data readers (port of dirty/emu/patched/p3-test/test_board_data.c); the tail fill, constructor check and
 * arming, with a constructor that overruns; the five-word constructor forwarding; the show build and the cover (skipping
 * children already hidden); the tick; the wheel rule (no wrap, consumed at both ends, other keys to stock); that the
 * applyDashboardUpdate wrapper returns stock's pointer and leaves stock's result record exactly as stock wrote it, success
 * or failure; that our root and tick die with the stock root; that a dead board gets only stock behaviour; the default
 * vm-chain entry declines. port_stock_new mallocs exactly what it is asked for and the snapshot stub writes the last of
 * the TB_STOCK_SNAPSHOT_BYTES bytes (0xf8 on 1.0.6.11, 0x15c on 1.0.7.22), so AddressSanitizer catches a short allocation or a short snapshot buffer.
 *
 * Run from the repository root (host clang, AddressSanitizer; not -fsanitize=alignment: board.c reads guest words):
 *   cc -std=c11 -Wall -Wextra -Werror -fsanitize=address -g $(python3 -I firmware/tests/host_layout.py --flags) \
 *      -DTIO_EMU_ONLY=1 -DTIO_RELEASE_LABEL='"EMU-ONLY-TEST"' -I firmware/src firmware/tests/board_emu_test.c -o <scratch>/board_emu_test
 *   <scratch>/board_emu_test */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
static uint8_t arena[65536];
#define BOARD_PTR(x) (arena + (uint32_t)(x))
#include "board-emu-v1/board.c"

static int fails;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

/* ---- LVGL model ---- */
typedef struct Obj {
  uint8_t head[16];            /* +8: the special attributes pointer (TIO_STOCK_OBJ_SPEC_ATTR) */
  uint8_t spec[48];            /* +0: children array (TIO_STOCK_SPEC_CHILDREN), +0x2c: u16 count (TIO_STOCK_SPEC_CHILD_CNT) */
  struct Obj *kids[24];
  struct Obj *parent;
  uint16_t n;
  uint32_t flags;
  int alive, adds;
  char text[48];
  void (*on_delete)(void *);
  void *on_delete_user;
} Obj;
typedef struct { void *user; unsigned code, key; } FakeEvent;
static Obj pool[512];
static int npool, deletes;
static void obj_sync(Obj *o) {
  void *sp = o->spec, *k = o->kids;
  uint16_t n = o->n;
  memcpy(o->head + TIO_STOCK_OBJ_SPEC_ATTR, &sp, sizeof sp);
  memcpy(o->spec + TIO_STOCK_SPEC_CHILDREN, &k, sizeof k);
  memcpy(o->spec + TIO_STOCK_SPEC_CHILD_CNT, &n, sizeof n);
}
static Obj *new_obj(Obj *parent) {
  if (npool >= (int)(sizeof pool / sizeof pool[0])) { printf("pool exhausted\n"); exit(2); }
  Obj *o = &pool[npool++];
  memset(o, 0, sizeof *o);
  o->alive = 1;
  o->parent = parent;
  if (parent) {
    if (parent->n >= 24) { printf("too many children\n"); exit(2); }
    parent->kids[parent->n++] = o;
    obj_sync(parent);
  }
  obj_sync(o);
  return o;
}
static void del_obj(Obj *o) {
  if (!o->alive) { printf("double delete\n"); fails++; return; }
  if (o->on_delete) { FakeEvent e = {o->on_delete_user, TIO_STOCK_EVENT_DELETE, 0}; o->on_delete(&e); }
  while (o->n) del_obj(o->kids[o->n - 1]);
  o->alive = 0;
  deletes++;
  if (o->parent) {
    Obj *p = o->parent;
    for (uint16_t i = 0; i < p->n; i++)
      if (p->kids[i] == o) { memmove(&p->kids[i], &p->kids[i + 1], (size_t)(p->n - i - 1) * sizeof p->kids[0]); p->n--; break; }
    obj_sync(p);
  }
}
static Obj *find_text(Obj *o, const char *s) {
  if (o->alive && strcmp(o->text, s) == 0) return o;
  for (uint16_t i = 0; i < o->n; i++) { Obj *r = find_text(o->kids[i], s); if (r) return r; }
  return NULL;
}
static int fail_create, fail_add_event;
void *tio_lv_obj_create_ex(void *p, uint32_t f) { (void)f; return fail_create ? NULL : new_obj(p); }
void *native_label_create(void *p) { return new_obj(p); }
void *menu_font(int a, int b) { (void)a; (void)b; return pool; }
void tio_lv_obj_delete(void *o) { del_obj(o); }
void tio_lv_obj_remove_flag(void *o, uint32_t f) { ((Obj *)o)->flags &= ~f; }
void tio_lv_obj_add_flag(void *o, uint32_t f) { ((Obj *)o)->flags |= f; ((Obj *)o)->adds++; }
bool native_has_flag(void *o, uint32_t f) { return (((Obj *)o)->flags & f) == f; }
void tio_lv_obj_set_size(void *a, int b, int c) { (void)a; (void)b; (void)c; }
void native_align(void *a, int b, int c, int d) { (void)a; (void)b; (void)c; (void)d; }
void native_label_text(void *o, const char *s) { snprintf(((Obj *)o)->text, sizeof ((Obj *)o)->text, "%s", s); }
void menu_text_font(void *a, void *b, uint32_t c) { (void)a; (void)b; (void)c; }
void native_text_color(void *a, uint32_t b, uint32_t c) { (void)a; (void)b; (void)c; }
void dc_text_mode(void *a, int b) { (void)a; (void)b; }
void dc_remove_style(void *a) { (void)a; }
void tio_lv_obj_set_style_bg_color(void *a, uint32_t b, uint32_t c) { (void)a; (void)b; (void)c; }
void tio_lv_obj_set_style_bg_opa(void *a, uint8_t b, uint32_t c) { (void)a; (void)b; (void)c; }
void tio_lv_obj_set_style_radius(void *a, int b, uint32_t c) { (void)a; (void)b; (void)c; }
unsigned native_event_code(void *e) { return ((FakeEvent *)e)->code; }
unsigned native_event_key(void *e) { return ((FakeEvent *)e)->key; }
void *stream_event_user(void *e) { return ((FakeEvent *)e)->user; }
void *stream_add_event(void *o, void (*cb)(void *), uint32_t code, void *user) {
  if (fail_add_event) return NULL;
  CHECK(code == TIO_STOCK_EVENT_DELETE);
  ((Obj *)o)->on_delete = cb;
  ((Obj *)o)->on_delete_user = user;
  return o;
}
/* Timers: the handle is buf + 4, so the user word at TIO_STOCK_TIMER_USER sits 8-byte aligned for the host's pointer. */
typedef struct { _Alignas(8) uint8_t buf[48]; void (*cb)(void *); int alive; uint32_t period; } Timer;
static Timer timers[64];
static int ntimers, live_timers;
void *stream_timer_create(void (*cb)(void *), uint32_t period, void *user) {
  Timer *t = &timers[ntimers++];
  memset(t, 0, sizeof *t);
  t->cb = cb; t->alive = 1; t->period = period;
  memcpy(t->buf + 4 + TIO_STOCK_TIMER_USER, &user, sizeof user);
  live_timers++;
  return t->buf + 4;
}
static Timer *timer_of(void *h) { for (int i = 0; i < ntimers; i++) if (timers[i].buf + 4 == (uint8_t *)h) return &timers[i]; return NULL; }
void stream_timer_delete(void *h) { Timer *t = timer_of(h); if (!t || !t->alive) { printf("bad timer delete\n"); fails++; return; } t->alive = 0; live_timers--; }
static void run_timer(void *h) { Timer *t = timer_of(h); CHECK(t && t->alive); if (t && t->alive) t->cb(h); }

/* ---- stock and system model ---- */
static int64_t now_value = 3 * 3600 + 7 * 60 + 9;
static int batt_value = 80;
static uint8_t dummy[16];
void *nav_monitors(void) { return dummy; }
void *fm_system(void *a) { (void)a; return dummy; }
void *fm_battery_monitor(void *a) { (void)a; return dummy; }
int64_t fm_local_time(void *a) { (void)a; return now_value; }
int fm_battery_level(void *a) { (void)a; return batt_value; }
static uint32_t snap_todo, snap_sched;
void *dashboard_manager(void) { return dummy; }
int dashboard_snapshot(void *m, void *buf) {
  uint32_t *w = buf;
  CHECK(m == dummy);
  for (unsigned i = 0; i < TB_STOCK_SNAPSHOT_BYTES / 4u; i++) w[i] = 0;   /* stock clears all TB_STOCK_SNAPSHOT_BYTES */
  w[TB_STOCK_SNAPSHOT_TODO] = snap_todo;
  w[TB_STOCK_SNAPSHOT_SCHEDULE] = snap_sched;
  return 1;
}
static int logs;
void native_log(unsigned a, unsigned b, unsigned c, unsigned d, const char *f, ...) { (void)a; (void)b; (void)c; (void)d; (void)f; logs++; }
static size_t last_new;
void *port_stock_new(size_t n) { last_new = n; return malloc(n); }
static uint32_t ctor_bytes = TB_STOCK_BOARD_BYTES, ctor_args[4];
void stock_board_ctor(void *bv, uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
  memset(bv, 0, ctor_bytes);
  ctor_args[0] = a; ctor_args[1] = b; ctor_args[2] = c; ctor_args[3] = d;
}
static int show_calls, event_calls, apply_calls;
static Obj *ai_widget_parent;   /* set: stock show opens a pending AI widget (a new stock child) */
void stock_board_show(void *bv) {
  show_calls++;
  Obj *root = ptr(bv, TB_STOCK_BOARD_ROOT);
  if (root) root->flags &= ~(uint32_t)TIO_STOCK_OBJ_FLAG_HIDDEN;
  if (ai_widget_parent) { (void)new_obj(ai_widget_parent); ai_widget_parent = NULL; }
}
static bool event_result;
bool stock_board_event(void *bv, void *e) { (void)bv; (void)e; event_calls++; return event_result; }
static uint8_t apply_ok = 1;
static void *apply_vm;
static uint32_t apply_args[3];
static Obj *apply_new_child_parent;
void *stock_board_apply(void *out, void *vm, uint32_t dirty, uint32_t layout, uint32_t data) {
  uint8_t *o = out;
  uint32_t l = apply_ok ? 0 : layout, d = apply_ok ? 0 : data;
  apply_calls++; apply_vm = vm; apply_args[0] = dirty; apply_args[1] = layout; apply_args[2] = data;
  memset(o, 0xee, 12);
  o[0] = apply_ok; o[1] = apply_ok ? 0 : (uint8_t)dirty;
  memcpy(o + 4, &l, 4); memcpy(o + 8, &d, 4);
  if (apply_new_child_parent) { (void)new_obj(apply_new_child_parent); apply_new_child_parent = NULL; }
  return out;
}

/* ---- arena data (libc++ strings, stock vectors) ---- */
static void put32(uint32_t at, uint32_t v) { memcpy(arena + at, &v, 4); }
static void short_str(uint32_t at, const char *s) { size_t n = strlen(s); arena[at] = (uint8_t)(n << 1); memcpy(arena + at + 1, s, n + 1); }
static void long_str(uint32_t at, uint32_t data, const char *s) { size_t n = strlen(s); put32(at, (uint32_t)((n + 1) | 1u)); put32(at + 4, (uint32_t)n); put32(at + 8, data); memcpy(arena + data, s, n + 1); }
static void set_board_byte(uint8_t *bv, uint32_t off, uint8_t v) { bv[off] = v; }
static void set_root(uint8_t *bv, Obj *root) { void *r = root; memcpy(bv + TB_STOCK_BOARD_ROOT, &r, sizeof r); }
static FakeEvent key_event(void *user, unsigned key) { FakeEvent e = {user, TIO_STOCK_EVENT_KEY, key}; return e; }

static void readers(void) {
  char rows[TB_ROWS][TB_TXT], out[TB_TXT];
  short_str(100, "buy milk");
  board_copy_string(arena + 100, out, TB_TXT); CHECK(strcmp(out, "buy milk") == 0);
  long_str(200, 3000, "a title that is longer than the short form holds");
  board_copy_string(arena + 200, out, TB_TXT); CHECK(strlen(out) == TB_TXT - 1 && strncmp(out, "a title that is longer", 22) == 0);
  char tiny[8]; board_copy_string(arena + 200, tiny, sizeof tiny); CHECK(strlen(tiny) == 7);
  long_str(300, 3200, "ab\xe4\xb8\xad\xe6\x96\x87");
  char u[6]; board_copy_string(arena + 300, u, sizeof u); CHECK(strcmp(u, "ab\xe4\xb8\xad") == 0);
  char u2[5]; board_copy_string(arena + 300, u2, sizeof u2); CHECK(strcmp(u2, "ab") == 0);   /* never cut inside a sequence */
  short_str(400, "a\tb"); board_copy_string(arena + 400, out, TB_TXT); CHECK(strcmp(out, "a b") == 0);
  board_copy_string(NULL, out, TB_TXT); CHECK(out[0] == 0);
  put32(1000, 5000); put32(1004, 5000 + 2 * TB_STOCK_TODO_STRIDE); put32(1008, 5000 + 4 * TB_STOCK_TODO_STRIDE);
  short_str(5000 + 8, "todo one"); long_str(5000 + TB_STOCK_TODO_STRIDE + 8, 6000, "todo two is a long long todo title for the board view");
  CHECK(board_vec_count(arena + 1000, TB_STOCK_TODO_STRIDE) == 2);
  board_read_rows(arena + 1000, TB_STOCK_TODO_STRIDE, 2, rows);
  CHECK(strcmp(rows[0], "todo one") == 0); CHECK(strncmp(rows[1], "todo two", 8) == 0); CHECK(rows[2][0] == 0);
  put32(1100, 0); put32(1104, 0); CHECK(board_vec_count(arena + 1100, TB_STOCK_TODO_STRIDE) == 0);
  put32(1200, 5000); put32(1204, 4000); CHECK(board_vec_count(arena + 1200, TB_STOCK_TODO_STRIDE) == 0);
  put32(1300, 5000); put32(1304, 5000 + 100000); CHECK(board_vec_count(arena + 1300, TB_STOCK_SCHEDULE_STRIDE) == 64);
  CHECK(board_vec_count(NULL, TB_STOCK_TODO_STRIDE) == 0); CHECK(board_vec_count(arena + 1000, 0) == 0);
  put32(1400, 7000); put32(1404, 7000 + TB_STOCK_SCHEDULE_STRIDE); put32(1408, 7000 + TB_STOCK_SCHEDULE_STRIDE);
  short_str(7000 + 8, "standup"); board_read_rows(arena + 1400, TB_STOCK_SCHEDULE_STRIDE, 1, rows); CHECK(strcmp(rows[0], "standup") == 0);
  char b[16];
  board_batt_text(b, 80); CHECK(strcmp(b, "80%") == 0); board_batt_text(b, 5); CHECK(strcmp(b, "5%") == 0);
  board_batt_text(b, 100); CHECK(strcmp(b, "100%") == 0); board_batt_text(b, -1); CHECK(strcmp(b, "--") == 0);
  board_batt_text(b, 101); CHECK(strcmp(b, "--") == 0);
  board_clock_text(b, 3 * 3600 + 7 * 60 + 9); CHECK(strcmp(b, "03:07:09") == 0); board_clock_text(b, 86399); CHECK(strcmp(b, "23:59:59") == 0);
  { char n[TB_TXT]; uint32_t k = board_put_count(n, 0, "TODO", 3); (void)board_put_count(n, k, "   SCHEDULE", 12); CHECK(strcmp(n, "TODO 3   SCHEDULE 12") == 0); }
  TBData d1, d2; memset(&d1, 0, sizeof d1); memset(&d2, 0, sizeof d2);
  CHECK(board_data_sig(&d1) == board_data_sig(&d2)); strcpy(d2.todo[0], "x"); CHECK(board_data_sig(&d1) != board_data_sig(&d2));
}

int main(void) {
  readers();
  /* Allocation and constructor check: a constructor that writes one word past the stock object leaves the board unarmed,
   * and an unarmed board is plain stock in every hook. */
  ctor_bytes = TB_STOCK_BOARD_BYTES + 4;
  uint8_t *bad = port_allocate_board();
  CHECK(bad && last_new == TB_TAIL_END);
  CHECK(m8_hook_board_ctor(bad, 1, 2, 3, 4) == bad && !tb_tail(bad));
  Obj *bad_root = new_obj(NULL); set_root(bad, bad_root);
  int objects = npool;
  m8_hook_board_show(bad); CHECK(show_calls == 1 && npool == objects && live_timers == 0);
  free(bad);
  ctor_bytes = TB_STOCK_BOARD_BYTES;

  /* A good board: the five constructor words are forwarded, the tail arms and the notice is logged. */
  int logs0 = logs;
  uint8_t *bv = port_allocate_board();
  CHECK(m8_hook_board_ctor(bv, 11, 22, 33, 44) == bv);
  CHECK(ctor_args[0] == 11 && ctor_args[1] == 22 && ctor_args[2] == 33 && ctor_args[3] == 44);
  TBTail *t = tb_tail(bv);
  CHECK(t && t->root == NULL && t->timer == NULL && t->page == 0 && logs > logs0);
  /* The stock board after init: a page parent, the stock root with two children, one of them already hidden. */
  Obj *page = new_obj(NULL), *root = new_obj(page), *stack = new_obj(root), *indicator = new_obj(root);
  root->flags = TIO_STOCK_OBJ_FLAG_HIDDEN;
  indicator->flags = TIO_STOCK_OBJ_FLAG_HIDDEN;
  set_root(bv, root); set_board_byte(bv, TB_STOCK_BOARD_DEAD, 0);
  _Alignas(8) uint8_t vmbuf[64]; memset(vmbuf, 0, sizeof vmbuf);
  uint8_t *vm = vmbuf + 4;   /* vm + TB_STOCK_MANAGER_BOARD is then 8-byte aligned for the host pointer */
  void *bvp = bv; memcpy(vm + TB_STOCK_MANAGER_BOARD, &bvp, sizeof bvp);

  /* applyDashboardUpdate before the first show (ensureBoardView's call): stock runs, the record is stock's, no view yet. */
  uint8_t rec[12], want[12];
  objects = npool;
  CHECK(m8_hook_board_apply(rec, vm, 1, 0x7d, 0xff) == rec);
  CHECK(apply_calls == 1 && apply_vm == vm && apply_args[0] == 1 && apply_args[1] == 0x7d && apply_args[2] == 0xff);
  CHECK(rec[0] == 1 && npool == objects && t->root == NULL);

  /* show: stock first (unhides the root, opens a pending AI widget), then our root, the last child, covering the rest. */
  ai_widget_parent = root;
  m8_hook_board_show(bv);
  CHECK(show_calls == 2 && !(root->flags & TIO_STOCK_OBJ_FLAG_HIDDEN));
  CHECK(t->root && t->parent == root && root->n == 4 && root->kids[3] == t->root);
  Obj *ai = root->kids[2];
  CHECK((stack->flags & TIO_STOCK_OBJ_FLAG_HIDDEN) && stack->adds == 1);
  CHECK(indicator->adds == 0);                       /* already hidden: not flagged again (no needless invalidate) */
  CHECK((ai->flags & TIO_STOCK_OBJ_FLAG_HIDDEN) != 0);
  CHECK(!(((Obj *)t->root)->flags & TIO_STOCK_OBJ_FLAG_HIDDEN));
  CHECK(live_timers == 1 && t->timer && timer_of(t->timer)->period == TB_TICK_MS);
  CHECK(find_text(t->root, "BOARD 1/3") && find_text(t->root, "03:07:09") && find_text(t->root, "80%"));
  CHECK(find_text(t->root, "TODO 0   SCHEDULE 0"));

  /* The tick: the clock and the battery labels follow; nothing is rebuilt. */
  objects = npool;
  now_value += 1; batt_value = 79;
  run_timer(t->timer);
  CHECK(find_text(t->root, "03:07:10") && find_text(t->root, "79%") && npool == objects);
  /* A timer that is not the board's current one deletes itself. */
  void *stray = stream_timer_create(tick, TB_TICK_MS, bv);
  run_timer(stray); CHECK(!timer_of(stray)->alive && live_timers == 1);

  /* Wheel: 0x14 on page 1 and 0x13 on page 3 are consumed and change nothing (no wrap); 0x13 steps and rebuilds. */
  FakeEvent e = key_event(vm, TB_KEY_PREV);
  void *old_root = t->root;
  CHECK(m8_hook_board_event(bv, &e) && t->page == 0 && t->root == old_root && event_calls == 0);
  e = key_event(vm, TB_KEY_NEXT);
  CHECK(m8_hook_board_event(bv, &e) && t->page == 1 && t->root != old_root && !((Obj *)old_root)->alive);
  CHECK(live_timers == 1 && find_text(t->root, "BOARD 2/3") && find_text(t->root, "no todos") && t->clock == NULL);
  CHECK(m8_hook_board_event(bv, &e) && t->page == 2 && find_text(t->root, "no schedule"));
  old_root = t->root;
  CHECK(m8_hook_board_event(bv, &e) && t->page == 2 && t->root == old_root && event_calls == 0);
  /* Other keys and other event codes go to stock, with stock's answer. */
  e = key_event(vm, TIO_STOCK_KEY_CONFIRM); event_result = true;
  CHECK(m8_hook_board_event(bv, &e) && event_calls == 1);
  e.code = TIO_STOCK_EVENT_KEY + 1; e.key = TB_KEY_NEXT; event_result = false;
  CHECK(!m8_hook_board_event(bv, &e) && event_calls == 2 && t->page == 2);
  CHECK(!m8_hook_board_event(bv, NULL) && event_calls == 3);
  /* The tick on a page without a clock changes nothing. */
  objects = npool; now_value += 1; run_timer(t->timer); CHECK(npool == objects);

  /* applyDashboardUpdate after a push: stock's record untouched (success and failure), a stock child created during the
   * push is covered, unchanged data is not rebuilt, changed data is. */
  e = key_event(vm, TB_KEY_PREV); CHECK(m8_hook_board_event(bv, &e) && t->page == 1);
  old_root = t->root;
  apply_new_child_parent = root;
  CHECK(m8_hook_board_apply(rec, vm, 0, 2, 4) == rec);
  CHECK(rec[0] == 1 && rec[1] == 0 && t->root == old_root && root->n == 5);
  for (uint16_t i = 0; i < root->n; i++) if (root->kids[i] != t->root) CHECK((root->kids[i]->flags & TIO_STOCK_OBJ_FLAG_HIDDEN) != 0);
  apply_ok = 0;
  stock_board_apply(want, vm, 1, 2, 4);
  CHECK(m8_hook_board_apply(rec, vm, 1, 2, 4) == rec && memcmp(rec, want, sizeof rec) == 0 && rec[0] == 0);
  apply_ok = 1;
  put32(1500, 5000); put32(1504, 5000 + 2 * TB_STOCK_TODO_STRIDE); put32(1508, 5000 + 2 * TB_STOCK_TODO_STRIDE);
  snap_todo = 1500;
  CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && rec[0] == 1);
  CHECK(t->root != old_root && !((Obj *)old_root)->alive && t->page == 1);
  CHECK(find_text(t->root, "todo one") && find_text(t->root, "TODO 2") && live_timers == 1);
  old_root = t->root;
  CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && t->root == old_root);   /* same data: cover only */

  /* Leaving and coming back (the view manager hides the stock root, show unhides it): the page is kept. */
  root->flags |= TIO_STOCK_OBJ_FLAG_HIDDEN;
  m8_hook_board_show(bv);
  CHECK(t->page == 1 && t->root != old_root && find_text(t->root, "BOARD 2/3") && live_timers == 1);

  /* A failed root or DELETE registration leaves no root and no tick behind. */
  fail_add_event = 1; m8_hook_board_show(bv); fail_add_event = 0;
  CHECK(t->root == NULL && live_timers == 0);
  fail_create = 1; m8_hook_board_show(bv); fail_create = 0;
  CHECK(t->root == NULL && live_timers == 0);
  m8_hook_board_show(bv); CHECK(t->root && live_timers == 1);

  /* The stock root dies (destructor or page unload): our root and the tick die with it; the stock root's DELETE callback
   * marks the board dead, and from then on every hook is stock only. */
  del_obj(root);
  CHECK(t->root == NULL && t->clock == NULL && live_timers == 0);
  set_board_byte(bv, TB_STOCK_BOARD_DEAD, 1);
  objects = npool;
  m8_hook_board_show(bv); CHECK(npool == objects && live_timers == 0);
  e = key_event(vm, TB_KEY_NEXT); int calls = event_calls;
  CHECK(!m8_hook_board_event(bv, &e) && event_calls == calls + 1);
  CHECK(m8_hook_board_apply(rec, vm, 0, 0, 2) == rec && npool == objects);

  /* The default build leaves the board's keys to the board key hook. */
  e = key_event(vm, TB_KEY_NEXT);
  CHECK(!tb_vm_event(&e));
  free(bv);
  CHECK(live_timers == 0);
  printf(fails ? "FAILED %d\n" : "all checks passed\n", fails);
  return fails != 0;
}
