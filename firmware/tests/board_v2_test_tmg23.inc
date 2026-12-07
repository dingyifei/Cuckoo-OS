/* ---- TMG23: the failure events 161 to 166, at most one line per (event, result) per boot. Included by board_v2_test.c
 * after board_v2_test_4m.inc; stage_tmg23_events() runs after stage4m() and leaves the board on Main as it found it.
 * Every emitter goes through tb_fail_event (board.c), whose latch is tb_guard.c's tio_board_log_first (here the
 * host_logged stub over the same rule, tbg_latch, which board_guard_test.c tests on its own). The tick-rate case (a
 * partial Main rebuilt every tick while labels fail) is in board_v2_test_4c.inc. ---- */

static int ev_lines(unsigned e, unsigned r) { return ev_count[e - 160][r]; }

static void stage_tmg23_events(uint8_t *bv, uint8_t *vm)
{
  static const unsigned pairs[][2] = {{161, 1}, {162, 1}, {162, 2}, {162, 3}, {162, 4}, {162, 5}, {163, 1}, {163, 2},
                                      {164, 1}, {164, 2}, {164, 3}, {165, 1}, {166, 1}};
  /* 1. Each pair, asked for 50 times in one boot: one line. The pairs use distinct bits, so each logs its own line. */
  host_logged = 0;
  for (unsigned k = 0; k < sizeof pairs / sizeof pairs[0]; k++) {
    unsigned e = pairs[k][0], r = pairs[k][1];
    int before = ev_lines(e, r);
    for (int i = 0; i < 50; i++) tb_fail_event(e, r);
    CHECK(ev_lines(e, r) == before + 1);
    if (ev_lines(e, r) != before + 1) printf("  event %u result %u: %d lines\n", e, r, ev_lines(e, r) - before);
  }
  CHECK(host_logged == 0x1fffu);   /* thirteen bits, one per pair */
  /* An unknown pair shares the spare bit 15: one line for all of them. */
  int l0 = logs;
  for (int i = 0; i < 20; i++) tb_fail_event(167, 9);
  CHECK(logs == l0 + 1 && (host_logged & 0x8000u));
  /* With no guard block yet (before the guard's decision only the constructor's event 161 can come), 161/1 logs at each
   * construction and every other pair logs nothing: 40 calls of each at the 250 ms rate give no storm. */
  host_log_controller = false;
  l0 = logs;
  for (int i = 0; i < 3; i++) tb_fail_event(161, 1);
  CHECK(logs == l0 + 3);
  l0 = logs; uint16_t mask0 = host_logged;
  for (int i = 0; i < 40; i++) for (unsigned e2 = 162; e2 <= 166; e2++) for (unsigned r2 = 1; r2 <= 5; r2++) tb_fail_event(e2, r2);
  CHECK(logs == l0 && host_logged == mask0);   /* nothing logged, and the mask (the block's) untouched */
  host_log_controller = true;

  /* 2. The real paths, repeated, in one boot (latch cleared first). */
  host_logged = 0;
  uint8_t r[12];
  /* 162 result 1: the root cannot be made, at five shows. */
  int e = ev_lines(162, 1);
  fail_create = 1;
  for (int i = 0; i < 5; i++) m8_hook_board_show(bv);
  fail_create = 0;
  CHECK(ev_lines(162, 1) == e + 1);
  m8_hook_board_show(bv);
  CHECK(t->root);
  /* 162 result 2: the root's delete callback cannot be added, at five shows. */
  e = ev_lines(162, 2);
  fail_add_event = 1;
  for (int i = 0; i < 5; i++) m8_hook_board_show(bv);
  fail_add_event = 0;
  CHECK(ev_lines(162, 2) == e + 1);
  m8_hook_board_show(bv);
  CHECK(t->root);
  /* 163 result 1: no heap for the data copy, at five dashboard pushes. */
  e = ev_lines(163, 1);
  fail_heap = 1;
  for (int i = 0; i < 5; i++) (void)m8_hook_board_apply(r, vm, 0, 0, 2);
  fail_heap = 0;
  CHECK(ev_lines(163, 1) == e + 1);
  (void)m8_hook_board_apply(r, vm, 0, 0, 2);
  m8_hook_board_show(bv);
  CHECK(t->root && t->data);
  /* 161: a damaged fill at three constructions. Before the guard's decision there is no guard block, so each construction
   * logs (once per stock BoardView, never per tick); with the block, one line. */
  ctor_bytes = TB_STOCK_BOARD_BYTES + 4;
  host_log_controller = false;
  e = ev_lines(161, 1);
  for (int i = 0; i < 3; i++) { uint8_t *bad = port_allocate_board(); CHECK(m8_hook_board_ctor(bad, 1, 2, 3, 4) == bad && !tb_tail(bad)); free(bad); }
  CHECK(ev_lines(161, 1) == e + 3);
  host_log_controller = true;
  e = ev_lines(161, 1);
  for (int i = 0; i < 3; i++) { uint8_t *bad = port_allocate_board(); CHECK(m8_hook_board_ctor(bad, 1, 2, 3, 4) == bad && !tb_tail(bad)); free(bad); }
  CHECK(ev_lines(161, 1) == e + 1);
  ctor_bytes = TB_STOCK_BOARD_BYTES;
  host_logged = 0;
  /* 3. The guard's place in the constructor: asked only for an intact fill (a damaged fill never asks it), and a refusal
   * leaves the tail unarmed with no line logged; the stock hooks then pass through. */
  {
    int g0 = host_guard_calls;
    ctor_bytes = TB_STOCK_BOARD_BYTES + 4;
    uint8_t *bad = port_allocate_board(); (void)m8_hook_board_ctor(bad, 1, 2, 3, 4); free(bad);
    ctor_bytes = TB_STOCK_BOARD_BYTES;
    CHECK(host_guard_calls == g0);
    host_guard_allow = false;
    int l1 = logs, timers1 = live_timers, blocks1 = heap_blocks;
    uint8_t *off = port_allocate_board();
    CHECK(m8_hook_board_ctor(off, 1, 2, 3, 4) == off && !tb_tail(off) && host_guard_calls == g0 + 1 && logs == l1);
    Obj *off_root = new_obj(NULL, K_BOX); set_root(off, off_root); set_board_byte(off, TB_STOCK_BOARD_DEAD, 0);
    int objs = npool, shows = show_calls;
    m8_hook_board_show(off);
    CHECK(show_calls == shows + 1 && npool == objs && live_timers == timers1 && heap_blocks == blocks1 && logs == l1);
    free(off);
    host_guard_allow = true;
  }
  /* 4. Round 2 R2-C2: an icon label tb_icon_label cannot find among root's children (its untracked branch) moves to the
   * stock 24 px font with its private-use text cleared first, and the page is partial. */
  {
    int moves = pua_font_moves, hits = untrack_hits;
    untrack_icon_once = 1;
    m8_hook_board_show(bv);
    CHECK(untrack_hits == hits + 1 && !untracked && pua_font_moves == moves);
    untrack_icon_once = 0;
    m8_hook_board_show(bv);
  }
}
