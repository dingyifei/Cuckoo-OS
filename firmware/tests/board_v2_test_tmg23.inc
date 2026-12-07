/* ---- TMG23: the failure events 161 to 166, at most one line per (event, result) per boot. Included by board_v2_test.c
 * after board_v2_test_4m.inc; stage_tmg23_events() runs after stage4m() and leaves the board on the page it found it on.
 * Every emitter goes through tb_fail_event (board.c), whose latch is tb_guard.c's tio_board_log_first (here the
 * host_logged stub over the same rule, tbg_latch, which board_guard_test.c tests on its own). The tick-rate case (a
 * partial Main rebuilt every tick while labels fail) is in board_v2_test_4c.inc. ---- */

static int ev_lines(unsigned e, unsigned r) { return ev_count[e - 160][r]; }
/* Round 3 C3-S2: an in-place walk that runs out of root's children (the list cut short for one apply, then restored), so the
 * walk's cursor fails as it does when a child it expects is gone. */
static Obj *cut_parent;
static uint16_t cut_n;
static void cut_children(Obj *p) { cut_parent = p; cut_n = p->n; p->n = 0; obj_sync(p); }
static void uncut_children(void) { if (cut_parent) { cut_parent->n = cut_n; obj_sync(cut_parent); cut_parent = NULL; } }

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
  /* 2b. Round 3 C3-S2: the other real paths, each repeated in one boot, one line each. The data snapshot is put back
   * after; the cases' own to-dos live at arena 1600/16000, apart from every other stage's data, with short titles (no
   * string heap). */
  uint32_t todo0 = snap_todo, sched0 = snap_sched, heap0 = heap_at;
  int page0 = t->page;
  /* 162 result 3: the tick's timer cannot be made (our root gone, then five shows). */
  del_obj(t->root);
  CHECK(!t->root && !t->timer);
  e = ev_lines(162, 3);
  fail_timer_cb = tick;
  for (int i = 0; i < 5; i++) m8_hook_board_show(bv);
  CHECK(t->root && !t->timer && ev_lines(162, 3) == e + 1);
  fail_timer_cb = NULL;
  m8_hook_board_show(bv);
  CHECK(t->root && t->timer);
  /* 162 result 4: no layout record (the getter gives none), at five shows: nothing drawn under the root. */
  e = ev_lines(162, 4);
  host_rec_none = 1;
  for (int i = 0; i < 5; i++) m8_hook_board_show(bv);
  host_rec_none = 0;
  CHECK(ev_lines(162, 4) == e + 1);
  m8_hook_board_show(bv);
  CHECK(t->root && find_text(view(), "Tools"));
  /* 163 result 2: the schedule list shows and its copy cannot be allocated (the data copy can), at five shows. */
  e = ev_lines(163, 2);
  t->list = 1;
  for (int i = 0; i < 5; i++) { heap_fail_after = 1; m8_hook_board_show(bv); }
  heap_fail_after = -1;
  CHECK(ev_lines(163, 2) == e + 1 && t->data && !t->data->list);
  t->list = 0;
  m8_hook_board_show(bv);
  /* 164 result 2: Right 1 walked in place (the same counts, new titles) with root's children cut short, at five applies,
   * each on a freshly built page. */
  {
    static const char *const td_a[4] = {"One a", "Two a", "Three a", "Four a"}, *const td_b[4] = {"One b", "Two b", "Three b", "Four b"};
    go_page(bv, 1);
    snap_todo = make_todos(1600, 16000, td_a, 4);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    e = ev_lines(164, 2);
    for (int i = 0; i < 5; i++) {
      m8_hook_board_show(bv);
      Obj *r0 = t->root;
      CHECK(t->page == 1 && t->dyn != TB_DYN_PARTIAL);
      snap_todo = make_todos(1600, 16000, i % 2 ? td_a : td_b, 4);
      cut_children(r0);
      (void)m8_hook_board_apply(r, vm, 0, 0, 2);
      uncut_children();
      CHECK(t->root == r0 && t->dyn == TB_DYN_PARTIAL);   /* walked, not rebuilt; then partial */
    }
    CHECK(ev_lines(164, 2) == e + 1);
    m8_hook_board_show(bv);
    go_page(bv, 0);
  }
  /* 164 result 3: Main's lines walked in place with root's children cut short, at five applies, each on a fresh page. The
   * walk leaves Main partial, so the apply also logs 164 result 1 (Main partial after an update), once. */
  {
    static const char *const m_a[1] = {"Water"}, *const m_b[1] = {"Feed cat"};
    m8_hook_board_show(bv);
    snap_todo = make_todos(1600, 16000, m_a, 1);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    e = ev_lines(164, 3);
    int e1 = ev_lines(164, 1);
    for (int i = 0; i < 5; i++) {
      m8_hook_board_show(bv);
      Obj *r0 = t->root;
      CHECK(t->page == 0 && t->dyn != TB_DYN_PARTIAL);
      snap_todo = make_todos(1600, 16000, i % 2 ? m_a : m_b, 1);
      cut_children(r0);
      (void)m8_hook_board_apply(r, vm, 0, 0, 2);
      uncut_children();
      CHECK(t->root == r0 && t->dyn == TB_DYN_PARTIAL);
    }
    CHECK(ev_lines(164, 3) == e + 1 && ev_lines(164, 1) == e1 + 1);
  }
  /* 162 result 5 on the schedule list page and on an edge stop's page (labels cannot be made), one line each with the latch
   * cleared between; the plain page's case is the storm in board_v2_test_4c.inc. */
  host_logged = 0;
  e = ev_lines(162, 5);
  t->list = 1;
  fail_label = 1;
  for (int i = 0; i < 3; i++) m8_hook_board_show(bv);
  fail_label = 0;
  t->list = 0;
  CHECK(ev_lines(162, 5) == e + 1);
  m8_hook_board_show(bv);
  host_logged = 0;
  e = ev_lines(162, 5);
  {
    int at = t->page, guard = 0;
    while (guard++ < 12) {   /* to the last right page, then one step more enters the edge stop with labels failing */
      int before = t->page;
      tick_ms += 1000;
      fail_label = 1;
      CHECK(board_key_event(bv, TB_KEY_NEXT));
      fail_label = 0;
      if (t->edge || t->page == before) break;
      host_logged = 0; e = ev_lines(162, 5);   /* only the stop's build counts */
    }
    CHECK(t->edge == TB_EDGE_RIGHT && ev_lines(162, 5) == e + 1);
    tick_ms += 1000;
    CHECK(board_key_event(bv, TB_KEY_PREV) && !t->edge);
    go_page(bv, at);
  }
  m8_hook_board_show(bv);
  /* 166 result 1: the probe's timer cannot be made at a launch watch, five times. */
  e = ev_lines(166, 1);
  fail_timer_cb = probe_tick;
  for (int i = 0; i < 5; i++) { t->launch_ms = stamp(); probe_start(bv, t); CHECK(!t->probe && !t->launch_ms); }
  fail_timer_cb = NULL;
  CHECK(ev_lines(166, 1) == e + 1);
  snap_todo = todo0; snap_sched = sched0; heap_at = heap0;
  (void)m8_hook_board_apply(r, vm, 0, 0, 2);
  go_page(bv, page0);
  m8_hook_board_show(bv);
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
    CHECK(t->dyn == TB_DYN_PARTIAL);   /* round 3 C3-N1: the branch sets c->ok false, so the page is partial */
    untrack_icon_once = 0;
    m8_hook_board_show(bv);
  }
  /* 4b. Round 4 R4-F1 (the round 4 reviewer's q4): Main's battery icon is the untracked label, the stock 24 px font
   * present. No handle is kept (t->batt_icon NULL), so the battery tick writes no icon text into the stock-font label (the
   * icon-text check in native_label_text would fail on U+E018..E01D outside the board's icon fonts). */
  {
    int at = t->page, hits = untrack_hits, f0 = fails, lv0 = batt_value;
    go_page(bv, 0);
    m8_hook_board_show(bv);
    CHECK(t->batt_icon != NULL);   /* the battery chip is on Main */
    untrack_batt_only = 1; untrack_icon_once = 1;
    m8_hook_board_show(bv);
    untrack_batt_only = 0; untrack_icon_once = 0;
    CHECK(untrack_hits == hits + 1 && !untracked && t->batt_icon == NULL && t->dyn == TB_DYN_PARTIAL);
    batt_value = 15; run_timer(t->timer);
    batt_value = 80; run_timer(t->timer);
    CHECK(fails == f0 && t->batt_icon == NULL);
    batt_value = lv0;
    m8_hook_board_show(bv);
    CHECK(t->batt_icon != NULL);
    go_page(bv, at);
  }
  /* 5. Round 3 C3-N2: the same untracked label with the stock 24 px font missing too. The label keeps the icon font, so the
   * root's fonts are kept at its deletion (the tracked path's rule, event 165 result 1), never freed under the label (the
   * font stub fails on that); the next build frees them, the label long gone. */
  {
    int hits = untrack_hits, e165 = ev_lines(165, 1);
    host_logged = 0;
    untrack_icon_once = 1;
    fail_font24 = 1;
    m8_hook_board_show(bv);
    fail_font24 = 0;
    CHECK(untrack_hits == hits + 1 && t->dyn == TB_DYN_PARTIAL && t->clocks && t->clocks->icon24);
    int icons = live_icon24;
    /* The harness hid the label from root's child list (as a label release cannot find); put it back so the root's deletion
     * deletes it, as LVGL deletes every child. */
    CHECK(untracked && ((Obj *)untracked)->font == (void *)t->clocks->icon24);
    { Obj *o = untracked, *p = o->parent; p->kids[p->n++] = o; obj_sync(p); untracked = NULL; }
    /* Round 4 R4-F2: the latch and the count taken here, after the show (whose old root logged its own 165/1), so the line
     * counted is the keep branch's own. */
    host_logged = 0;
    e165 = ev_lines(165, 1);
    del_obj(t->root);
    CHECK(!t->root && ev_lines(165, 1) == e165 + 1 && t->clocks && t->clocks->orphan && live_icon24 == icons);
    int made = icon24_made;
    m8_hook_board_show(bv);
    /* the kept font freed, one new one made for the new root: the same count, exactly */
    CHECK(t->root && icon24_made == made + 1 && live_icon24 == icons && t->clocks && !t->clocks->orphan);
    host_logged = 0;
  }
}
