/* The board, stage 4b: the second layer, lists and last-app memory at module level, included by tests/board_v2_test.c after its
 * stage 4a section and run after it (the default and every switch variant but the clock test strips). Host only.
 * Records are built here from the built-in record's header; host_rec and host_serial stand for the getter. */

/* A trace line in the last 64 (TB_TRACE 0 compiles the trace lines out: then every such check passes). */
static bool log_has(const char *s) { if (!TB_TRACE) return true; for (unsigned i = 0; i < 64; i++) if (strstr(log_ring[i], s)) return true; return false; }
static void log_clear(void) { memset(log_ring, 0, sizeof log_ring); }

typedef struct { uint8_t grid, title, status, n; uint8_t b[16][4]; } P4;
static P4 p4(uint8_t grid, uint8_t title, uint8_t status) { P4 p; memset(&p, 0, sizeof p); p.grid = grid; p.title = title; p.status = status; return p; }
static void p4_add(P4 *p, uint8_t type, unsigned row, unsigned col, unsigned rows, unsigned cols, uint8_t arg) {
  uint8_t *b = p->b[p->n++];
  b[0] = type; b[1] = (uint8_t)(row << 4 | col); b[2] = (uint8_t)(rows << 4 | cols); b[3] = arg;
}
/* n tiles in reading order on a grid. */
static P4 p4_tiles(uint8_t grid, uint8_t title, uint8_t status, unsigned n, const uint8_t *apps) {
  TBGridDef g; (void)tb_grid_def(grid, &g);
  P4 p = p4(grid, title, status);
  for (unsigned i = 0; i < n; i++) p4_add(&p, TB_BLK_SHORTCUT, i / g.cols, i % g.cols, 1, 1, apps[i]);
  return p;
}
typedef struct { uint8_t flags, bl, br, b2, b2arg; const P4 *main; const P4 *left; unsigned nl; const P4 *right; unsigned nr; const P4 *l2; unsigned n2; } R4;
static size_t r4_page(uint8_t *r, size_t at, const P4 *p) {
  r[at++] = p->grid; r[at++] = p->n; r[at++] = p->title; r[at++] = p->status;
  memcpy(r + at, p->b, 4u * p->n);
  return at + 4u * p->n;
}
static uint8_t r4_left_app;   /* the app of a left end of kind TB_BEYOND_APP */
static size_t r4_make(uint8_t *r, const R4 *d) {
  size_t dn; const uint8_t *def = tb_strip_default(&dn);
  memcpy(r, def, TB_REC_HEADER + TB_REC_MAIN);
  r[TB_REC_FLAGS] = d->flags; r[TB_REC_NLEFT] = (uint8_t)d->nl; r[TB_REC_NRIGHT] = (uint8_t)d->nr; r[TB_REC_NLAYER2] = (uint8_t)d->n2;
  r[TB_REC_BEYOND_L] = d->bl; r[TB_REC_BEYOND_L + 1] = d->bl == TB_BEYOND_APP ? r4_left_app : 0; r[TB_REC_BEYOND_R] = d->br; r[TB_REC_BEYOND_R + 1] = 0;
  r[TB_REC_BEYOND_L2] = d->b2; r[TB_REC_BEYOND_L2 + 1] = d->b2arg;
  r[TB_REC_MAIN_MODE] = d->main ? 1 : 0;
  size_t at = TB_REC_HEADER + TB_REC_MAIN;
  if (d->main) at = r4_page(r, at, d->main);
  for (unsigned i = 0; i < d->nl; i++) at = r4_page(r, at, &d->left[i]);
  for (unsigned i = 0; i < d->nr; i++) at = r4_page(r, at, &d->right[i]);
  for (unsigned i = 0; i < d->n2; i++) at = r4_page(r, at, &d->l2[i]);
  at += 2; s4_fix(r, at);
  return at;
}
static uint8_t r4buf[2][TB_REC_MAX];
static unsigned r4which;
/* A new record from the getter, checked as the store would, then the tick follows it (Main, nothing selected). */
static void r4_use(const R4 *d) {
  uint8_t *r = r4buf[r4which ^= 1];
  size_t n = r4_make(r, d), off = 0;
  unsigned code = tb_record_check(r, n, 0, &off);
  if (code) printf("  r4 record refused: code %u at %u\n", code, (unsigned)off);
  CHECK(code == TB_CHK_OK);
  host_rec = r; host_rec_len = n; host_serial++;
  run_timer(t->timer);
  CHECK(s4_landed());
}
static bool key(uint8_t *bv, unsigned k) { tick_ms += 1000; return board_key_event(bv, k); }   /* past the page-step lock */
static Obj *text_obj(const char *s) { return find_text(view(), s); }
static bool label_in(const char *s, int x, int y, int w, uint32_t color) {
  Obj *o = text_obj(s);
  if (!o || o->x != x || o->y != y || o->w != w || o->color != color)
    printf("  label \"%s\": %s (%d, %d, w %d) %06x, want (%d, %d, w %d) %06x\n", s, o ? "at" : "missing", o ? o->x : 0, o ? o->y : 0, o ? o->w : 0,
           o ? o->color : 0, x, y, w, color);
  return o && o->x == x && o->y == y && o->w == w && o->color == color;
}
/* The colour of a tile's icon label, by the icon's text. */
static uint32_t icon_color(const char *icon) { Obj *o = text_obj(icon); return o ? o->color : 0xffffffu; }
static double s4b_peak;
static char s4b_peak_name[64];
static void s4b_render(const char *dir, const char *name) {
  double p = render(view(), dir, name);
  if (p > s4b_peak) { s4b_peak = p; snprintf(s4b_peak_name, sizeof s4b_peak_name, "%s", name); }
}
static void probe_run(int n) { for (int i = 0; i < n && t->probe; i++) { tick_ms += 250; run_timer(t->probe); } }
static void back_to_board(uint8_t *bv) { vm_state(0); top_app = "com.rayneo.liteos.launcher"; m8_hook_board_show(bv); probe_run(20); }

/* B11.6: one block drawn alone in a rectangle, at a state: every lit pixel inside the rectangle, the brightness under 0.45. */
static int blk_cases;
static void blk_check(unsigned type, const TBRect *r, unsigned st, unsigned lang, const char *what) {
  TBCtx x;
  context(t, &x);
  x.lang = lang;
  TBBlock b = {(uint8_t)type, 0, 0, 1, 1, 0};
  Obj *scratch = new_obj(NULL, K_BOX);
  TBCur c = scratch_cur(scratch);
  tb_block_draw(&c, &b, r, data_or_empty(t->data), &x, st);
  memset(frame, 0, sizeof frame);
  draw_obj(scratch, 0, 0);
  int x0, y0, x1, y1;
  ink_box(&x0, &y0, &x1, &y1);
  LBMetrics m;
  lb_metrics(&frame[0][0], TB_W, TB_H, &m);
  bool inside = x1 < 0 || (x0 >= r->x && y0 >= r->y && x1 < r->x + r->w && y1 < r->y + r->h);
  if (!c.ok || !inside || m.peak >= 0.45 || x1 < 0)
    printf("  block %u %s st %u lang %u: ok %d ink (%d, %d)-(%d, %d) in (%d, %d, %d, %d) peak %.3f\n", type, what, st, lang, c.ok, x0, y0, x1, y1,
           r->x, r->y, r->w, r->h, m.peak);
  CHECK(c.ok && inside && x1 >= 0 && m.peak < 0.45);
  blk_cases++;
  scratch_done(scratch);
}

static void stage4b(uint8_t *bv, uint8_t *vm, const char *dir)
{
  s2_vm = vm;
  vm_state(0);
  top_app = "com.rayneo.liteos.launcher";
  sample_data(false, false);
  now_value = local(2026, 12, 4, 13, 47) + 5;
  host_rec = NULL; host_serial++; run_timer(t->timer);
  int blocks = heap_blocks, timers0 = live_timers;
  static const uint8_t apps8[8] = {TB_APP_PROMPTER, TB_APP_FOCUS, TB_APP_MUSIC, TB_APP_ASSIST, TB_APP_TODO, TB_APP_MEMORY, TB_APP_MAPS, TB_APP_CAMERA};
  static const uint8_t apps4[4] = {TB_APP_PROMPTER, TB_APP_FOCUS, TB_APP_RECORDER, TB_APP_MAPS};
  P4 tools = p4_tiles(TB_GRID_2X4, TB_TITLE_TOOLS, TB_STATUS_TIME, 8, apps8);
  P4 today = p4(TB_GRID_1X2, TB_TITLE_TODAY, TB_STATUS_TIME);
  p4_add(&today, TB_BLK_TODO_LIST, 0, 0, 1, 1, 0); p4_add(&today, TB_BLK_SCHED_LIST, 0, 1, 1, 1, 0);
  P4 l2[4] = {p4_tiles(TB_GRID_2X2, TB_TITLE_MEDIA, TB_STATUS_TIME, 4, apps4), p4_tiles(TB_GRID_2X2, TB_TITLE_WORK, TB_STATUS_TIME, 4, apps4),
              p4_tiles(TB_GRID_2X2, TB_TITLE_HOME, TB_STATUS_TIME, 4, apps4), p4_tiles(TB_GRID_2X2, TB_TITLE_MORE, TB_STATUS_TIME, 4, apps4)};
  const uint8_t F = TB_FLAG_EXCEPTIONS | 0x08;   /* column, the two exceptions, route rule (as the built-in record) */

  /* ---- B11.1: the page readers: 1 to 4 second-layer pages after 0 to 6 side pages, with and without a hand-made Main ---- */
  {
    P4 side[6], mains = p4_tiles(TB_GRID_4X4, TB_TITLE_NONE, TB_STATUS_TIME, 2, apps4);
    for (unsigned i = 0; i < 6; i++) side[i] = p4_tiles(TB_GRID_2X4, TB_TITLE_TOOLS, TB_STATUS_TIME, i + 1, apps8);
    int cases = 0;
    for (unsigned hm = 0; hm < 2; hm++)
      for (unsigned k = 0; k <= 6; k++)
        for (unsigned n = 1; n <= 4; n++) {
          unsigned nl = k > 3 ? 3 : k, nr = k - nl;
          R4 d = {F | TB_FLAG_LAYER2, 0, 0, TB_BEYOND_LIST, 0, hm ? &mains : NULL, side, nl, side + nl, nr, l2, n};
          uint8_t r[TB_REC_MAX];
          size_t len = r4_make(r, &d);
          CHECK(tb_record_check(r, len, 0, NULL) == TB_CHK_OK && tb_strip_l2_count(r) == n && tb_strip_has_l2(r));
          TBPage pg;
          for (unsigned q = 1; q <= n; q++) CHECK(tb_strip_l2(r, (int)q, &pg) && pg.grid == TB_GRID_2X2 && pg.title == TB_TITLE_MEDIA + q - 1 && pg.n == 4);
          CHECK(!tb_strip_l2(r, 0, &pg) && !tb_strip_l2(r, (int)n + 1, &pg));
          CHECK(tb_strip_main(r, &pg) == (hm != 0) && (!hm || (pg.grid == TB_GRID_4X4 && pg.n == 2)));
          for (int p = -(int)nl; p <= (int)nr; p++) if (p) CHECK(tb_strip_side(r, p, &pg) && pg.grid == TB_GRID_2X4 && pg.n == (uint8_t)(p < 0 ? nl + p + 1 : nl + p));
          cases++;
        }
    CHECK(cases == 56);
    uint8_t r[TB_REC_MAX];
    R4 d = {F, 0, 0, TB_BEYOND_LIST, 0, NULL, &tools, 1, &today, 1, l2, 3};
    size_t len = r4_make(r, &d);
    CHECK(!tb_strip_has_l2(r) && tb_strip_l2_count(r) == 3);   /* bit 4 off */
    d.flags |= TB_FLAG_LAYER2; d.n2 = 0; len = r4_make(r, &d);
    CHECK(!tb_strip_has_l2(r) && tb_record_check(r, len, 0, NULL) == TB_CHK_OK);   /* no page */
  }

  /* ---- B11.1, B11.2 rule 2: the second layer, three pages, its edge stop the app list ---- */
  R4 lay = {F | TB_FLAG_LAYER2, TB_BEYOND_DOWN, TB_BEYOND_UP, TB_BEYOND_LIST, 0, NULL, &tools, 1, &today, 1, l2, 3};
  r4_use(&lay);
  {
    int sc = set_state_calls, snaps = snapshot_calls;
    CHECK(click() && set_state_calls == sc && t->layer == 1 && t->page == 1 && t->sel_level == 0 && snapshot_calls == snaps + 1);
    CHECK(log_has("layer enter=click"));
    /* B4's pager: the up arrow head, the double bar (high: the current page), two dots, the right arrow head (beyond_l2 set). */
    CHECK(label_in(TB_MARK_CHEV_UP_U8, 252 - 20, 29, 10, TIO_LENS_TRACK) && label_in(TB_MARK_LAYER_BAR_U8, 252, 29, 12, TIO_LENS_HIGH));
    CHECK(box_at(view()->kids[2], 272, 30, 4, 4, TIO_LENS_TRACK) && box_at(view()->kids[3], 284, 30, 4, 4, TIO_LENS_TRACK));
    CHECK(label_in(TB_MARK_CHEV_RIGHT_U8, 284 + 10, 27, 6, TIO_LENS_TRACK) && !text_obj(TB_MARK_CHEV_LEFT_U8));
    CHECK(label_at("Media", 40, 18, TIO_LENS_MID));
    s4b_render(dir, "4b-l2-p1-en");
    CHECK(key(bv, TB_KEY_NEXT) && t->layer == 1 && t->page == 2 && label_at("Work", 40, 18, TIO_LENS_MID));
    CHECK(label_in(TB_MARK_LAYER_BAR_U8, 252, 29, 12, TIO_LENS_TRACK) && box_at(view()->kids[2], 272, 30, 4, 4, TIO_LENS_HIGH));
    CHECK(key(bv, TB_KEY_NEXT) && t->page == 3 && label_at("Home", 40, 18, TIO_LENS_MID));
    /* Past the last page: the second layer's edge stop (the app list), its arrow head high, no page current. */
    CHECK(key(bv, TB_KEY_NEXT) && t->page == 3 && t->layer == 1 && t->edge == TB_EDGE_RIGHT && t->probe);
    CHECK(text_obj("Turn again to open") && label_in(TB_MARK_CHEV_RIGHT_U8, 294, 27, 6, TIO_LENS_HIGH) && label_in(TB_MARK_LAYER_BAR_U8, 252, 29, 12, TIO_LENS_TRACK));
    s4b_render(dir, "4b-l2-edge-en");
    /* The hold from the stop: back to the last second-layer page. */
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->edge && t->layer == 1 && t->page == 3);
    /* The 3 s idle: back to the last page too. */
    CHECK(key(bv, TB_KEY_NEXT) && t->edge);
    probe_run(14);
    CHECK(!t->edge && t->layer == 1 && t->page == 3 && !t->probe);
    /* A step left from the stop: the last page. */
    CHECK(key(bv, TB_KEY_NEXT) && t->edge && key(bv, TB_KEY_PREV) && !t->edge && t->page == 3 && t->layer == 1);
    probe_run(14);
    /* The step after the settle lock fires the app list (deferred to the probe), as on the strip. */
    CHECK(key(bv, TB_KEY_NEXT) && t->edge);
    sc = set_state_calls;
    CHECK(key(bv, TB_KEY_NEXT) && !t->edge && t->fire == TB_APP_LIST && set_state_calls == sc);
    probe_run(1);
    CHECK(set_state_calls == sc + 1 && last_state == 1 && t->opened);
    back_to_board(bv);
    CHECK(t->layer == 1 && t->page == 3 && t->sel_level == 0 && !t->opened);   /* the return lands on that page */
    /* A click at the stop fires too. */
    CHECK(key(bv, TB_KEY_NEXT) && t->edge);
    sc = set_state_calls;
    (void)click();   /* the board opens the list itself: one setState call (so click() reads it as stock's) */
    CHECK(!t->edge && set_state_calls == sc + 1 && last_state == 1 && t->opened);
    back_to_board(bv);
    /* Steps left: L2(2), L2(1), then Main (no edge stop). */
    CHECK(key(bv, TB_KEY_PREV) && t->page == 2 && key(bv, TB_KEY_PREV) && t->page == 1 && t->layer == 1);
    CHECK(key(bv, TB_KEY_PREV) && t->layer == 0 && t->page == 0 && !t->edge && log_has("layer leave=step"));
    /* The hold at a second-layer page level: Main. */
    CHECK(click() && t->layer == 1 && board_key_event(bv, TB_KEY_HOLD) && t->layer == 0 && t->page == 0);
    /* A selection on the second layer (2x2 by item: the exception), a hold inside it goes back one level and stays. */
    CHECK(click() && t->layer == 1 && click() && t->sel_level == TB_LV_GROUP && board_key_event(bv, TB_KEY_HOLD) && t->sel_level == 0 && t->layer == 1);
    /* B11.4-like: a tile on the second page opens its app; the return lands on that page. */
    CHECK(key(bv, TB_KEY_NEXT) && t->page == 2);
    int oc = open_calls;
    CHECK(click() && click() && open_calls == oc + 1 && !strcmp(last_open, "com.rayneo.liteos.prompter") && t->probe);
    top_app = "com.rayneo.liteos.prompter"; probe_run(1);
    CHECK(host_last_app == TB_APP_PROMPTER);   /* B11.8: a stock entry is remembered at the probe's "opened" */
    back_to_board(bv);
    CHECK(t->layer == 1 && t->page == 2 && t->sel_level == 0);
    /* B11.11-like: screen off on the second layer: wake is on Main, layer 0. */
    screen_on = false; run_timer(t->timer);
    CHECK(t->layer == 0 && t->page == 0 && !t->list);
    screen_on = true; run_timer(t->timer);
    CHECK(t->layer == 0 && t->page == 0);
    /* B11.7: a serial change on the second layer. */
    CHECK(click() && t->layer == 1);
    lay.b2 = TB_BEYOND_NONE; r4_use(&lay);
    /* beyond_l2 none: past the last page nothing, no right arrow head. */
    CHECK(click() && t->layer == 1 && !text_obj(TB_MARK_CHEV_RIGHT_U8));
    CHECK(key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && t->page == 3 && key(bv, TB_KEY_NEXT) && t->page == 3 && !t->edge && !t->probe);
    /* One page: the bar alone, no dot. */
    lay.n2 = 1; r4_use(&lay);
    CHECK(click() && t->layer == 1 && t->page == 1 && label_in(TB_MARK_LAYER_BAR_U8, 264, 29, 12, TIO_LENS_HIGH) && label_in(TB_MARK_CHEV_UP_U8, 244, 29, 10, TIO_LENS_TRACK));
    CHECK(key(bv, TB_KEY_NEXT) && t->page == 1 && key(bv, TB_KEY_PREV) && t->layer == 0);
    /* Four pages. */
    lay.n2 = 4; r4_use(&lay);
    CHECK(click() && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && t->page == 4 && label_at("More", 40, 18, TIO_LENS_MID));
    lay.n2 = 3;
  }
  /* B11.2: Main's click, rules 2 and 3: bit 4 without a second-layer page, and pages without bit 4: the stock app list. */
  {
    R4 d = lay; d.n2 = 0;
    r4_use(&d);
    int sc = set_state_calls;
    CHECK(!click() && set_state_calls == sc + 1 && last_state == 1 && t->layer == 0);
    vm_state(0);
    d = lay; d.flags = F;
    r4_use(&d);
    sc = set_state_calls;
    CHECK(!click() && set_state_calls == sc + 1 && t->layer == 0);
    vm_state(0);
    /* a click on Main while a launch is watched opens nothing, the second layer included (4a's rule) */
    r4_use(&lay);
    go_page(bv, -1);
    CHECK(click() && click() && click() && t->launch_ms);   /* Prompter from Left 1 (column 0, item 0) */
    go_page(bv, 0);   /* the page step ends the watch */
    CHECK(!t->launch_ms && click() && t->layer == 1);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->layer == 0);
  }

  /* ---- B11.2, B11.3, B11.10: the hand-made Main and its last stop ---- */
  {
    P4 hm = p4_tiles(TB_GRID_2X4, TB_TITLE_NONE, TB_STATUS_TIME, 8, apps8);
    R4 d = {F, TB_BEYOND_DOWN, TB_BEYOND_UP, TB_BEYOND_LIST, 0, &hm, NULL, 0, &today, 1, l2, 1};
    r4_use(&d);
    CHECK(!text_obj("Fri 4 Dec") && text_obj(TB_ICON_PROMPTER_U8) && text_obj("Prompter") && t->clock && !strcmp(((Obj *)t->clock)->text, "13:47"));
    CHECK(box_at(view()->kids[0], 258, 30, 12, 4, TIO_LENS_HIGH));   /* its pager at position 0 at its frame's y */
    s4b_render(dir, "4b-hm-en");
    /* By column: four groups of two, then the last stop. */
    CHECK(click() && t->sel_level == TB_LV_GROUP && t->sel_group == 0 && !t->stop);
    CHECK(label_in(TB_ICON_APPS_U8, 40, 18, 24, TIO_LENS_MID) && label_in("Apps", 70, 18, 150, TIO_LENS_MID));   /* in selection: mid */
    CHECK(full_boxes() == 1);   /* the column's bar */
    CHECK(key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && t->sel_group == 3);
    CHECK(key(bv, TB_KEY_NEXT) && t->stop && t->sel_level == 0);
    CHECK(label_in("Apps", 70, 18, 150, TIO_LENS_FULL) && label_in(TB_ICON_APPS_U8, 40, 18, 24, TIO_LENS_FULL) && full_box_at(70, 44, 24, 3) && full_boxes() == 1);
    CHECK(icon_color(TB_ICON_PROMPTER_U8) == TIO_LENS_MID && label_color("Prompter", TIO_LENS_MID));   /* every block dim */
    s4b_render(dir, "4b-hm-last-en");
    /* Back from it: the last group; forward past it: nothing selected. */
    CHECK(key(bv, TB_KEY_PREV) && !t->stop && t->sel_level == TB_LV_GROUP && t->sel_group == 3);
    CHECK(key(bv, TB_KEY_NEXT) && t->stop && key(bv, TB_KEY_NEXT) && !t->stop && t->sel_level == 0 && !text_obj("Apps"));
    /* The hold on the last stop: back one level (nothing selected). */
    CHECK(click() && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && t->stop);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->stop && t->sel_level == 0);
    /* Its click opens the app list (rule 3, no second layer: bit 4 off); the return is at the page level. */
    CHECK(click() && key(bv, TB_KEY_PREV) && !t->stop && t->sel_level == 0);   /* back from the first group: nothing selected */
    t->sel_level = 0; t->stop = 1; rebuild_kept(bv, t);   /* the last stop (reached by steps above) */
    int sc = set_state_calls;
    (void)click();   /* the board's own setState call to the app list */
    CHECK(set_state_calls == sc + 1 && last_state == 1 && t->opened && log_has("launch kind=3 app=13"));
    back_to_board(bv);
    CHECK(!t->stop && t->sel_level == 0 && t->page == 0);
    /* 4a difference 9 on a hand-made Main: a launch watched from a side page, then a new record lands the board on Main with
     * the watch kept; every click on Main is consumed (no selection, no open, no layer, no last stop) until the watch ends. */
    {
      R4 dw = d; dw.flags |= TB_FLAG_LAYER2;
      r4_use(&dw);
      P4 lp = p4_tiles(TB_GRID_2X4, TB_TITLE_TOOLS, TB_STATUS_TIME, 8, apps8);
      R4 dl = dw; dl.left = &lp; dl.nl = 1;
      r4_use(&dl);
      go_page(bv, -1);
      CHECK(click() && click() && click() && t->launch_ms);
      dl.main = &hm; dl.b2 = TB_BEYOND_NONE; r4_use(&dl);   /* a record change: Main, the watch kept */
      CHECK(t->page == 0 && t->launch_ms && !t->layer);
      int oc2 = open_calls, sc2 = set_state_calls;
      log_clear();
      CHECK(click() && t->sel_level == 0 && !t->stop && !t->layer && open_calls == oc2 && set_state_calls == sc2 && log_has("launch busy app=main"));
      /* inside a selection made before (steps still move), and on the last stop: consumed too */
      t->sel_level = TB_LV_GROUP; t->sel_group = 0; rebuild_kept(bv, t);
      CHECK(click() && t->sel_level == TB_LV_GROUP && open_calls == oc2);
      t->sel_level = 0; t->stop = 1; rebuild_kept(bv, t);
      CHECK(click() && t->stop && !t->layer && set_state_calls == sc2 && open_calls == oc2);
      CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->stop);
      top_app = "com.rayneo.liteos.prompter"; probe_run(20);
      back_to_board(bv);
      CHECK(!t->launch_ms && click() && t->sel_level == TB_LV_GROUP);   /* the watch over: the click selects again */
      CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == 0);
      r4_use(&d);
    }
    /* A refused open from the hand-made Main's own tile shows "Did not open" (the selection stays). */
    {
      r4_use(&d);
      CHECK(click() && click() && click() && t->launch_ms && !strcmp(last_open, "com.rayneo.liteos.prompter"));
      probe_run(7);
      CHECK(!t->launch_ms && t->msg_ms && t->sel_level && label_at("Did not open", 40, 18, TIO_LENS_HIGH));
      probe_run(20);
      CHECK(!t->msg_ms && !text_obj("Did not open"));
      CHECK(board_key_event(bv, TB_KEY_HOLD) && board_key_event(bv, TB_KEY_HOLD) && t->sel_level == 0);
      /* ... and after a record change that lands on a hand-made Main with the watch kept. */
      P4 lp = p4_tiles(TB_GRID_2X4, TB_TITLE_TOOLS, TB_STATUS_TIME, 8, apps8);
      R4 dl = d; dl.left = &lp; dl.nl = 1; dl.main = NULL;
      r4_use(&dl);
      go_page(bv, -1);
      CHECK(click() && click() && click() && t->launch_ms);
      dl.main = &hm; r4_use(&dl);
      CHECK(t->page == 0 && t->launch_ms);
      probe_run(7);
      CHECK(!t->launch_ms && t->msg_ms && label_at("Did not open", 40, 18, TIO_LENS_HIGH));
      probe_run(20);
      /* The automatic Main in the same case still draws nothing (4a). */
      dl.main = NULL; r4_use(&dl);
      go_page(bv, -1);
      CHECK(click() && click() && click() && t->launch_ms);
      dl.flags ^= 0x08; r4_use(&dl);   /* any change of record: back on the automatic Main, the watch kept */
      CHECK(t->page == 0 && t->launch_ms);
      log_clear();
      probe_run(7);
      CHECK(!t->launch_ms && !t->msg_ms && !text_obj("Did not open") && log_has("probe refused msg=none page=main"));
      probe_run(20);
      r4_use(&d);
    }
    /* Wake lands on the hand-made Main. */
    go_page(bv, 1);
    screen_on = false; run_timer(t->timer); screen_on = true; run_timer(t->timer);
    CHECK(t->page == 0 && text_obj("Prompter") && !text_obj("Fri 4 Dec"));
    /* With bit 4 and a second-layer page: "More" with the layers icon, and its click enters the second layer. */
    d.flags |= TB_FLAG_LAYER2; r4_use(&d);
    CHECK(click() && label_in("More", 70, 18, 150, TIO_LENS_MID) && label_in(TB_ICON_LAYERS_U8, 40, 18, 24, TIO_LENS_MID));
    t->sel_level = 0; t->stop = 1; rebuild_kept(bv, t);
    CHECK(click() && t->layer == 1 && t->page == 1 && !t->stop);
    CHECK(key(bv, TB_KEY_PREV) && t->layer == 0);
    /* Bit 4 and no second-layer page: "Apps". */
    d.n2 = 0; r4_use(&d);
    CHECK(click() && text_obj("Apps") && !text_obj("More"));
    d.n2 = 1;
    /* Chinese: the name tops out at high. */
    lang_code = "zh-CN"; d.flags &= (uint8_t)~TB_FLAG_LAYER2; r4_use(&d);
    t->sel_level = 0; t->stop = 1; rebuild_kept(bv, t);
    CHECK(label_color("\xe5\xba\x94\xe7\x94\xa8", TIO_LENS_HIGH) && full_box_at(70, 44, 24, 3));
    s4b_render(dir, "4b-hm-last-zh");
    lang_code = "en-US";
    /* By row (page mode 2): two groups, the last stop after the second; by item (3): eight. */
    hm.status = TB_STATUS_TIME | (TB_SEL_ROW << 2); r4_use(&d);
    CHECK(click() && key(bv, TB_KEY_NEXT) && t->sel_group == 1 && key(bv, TB_KEY_NEXT) && t->stop);
    hm.status = TB_STATUS_TIME | (TB_SEL_ITEM << 2); r4_use(&d);
    CHECK(click());
    for (int i = 0; i < 7; i++) CHECK(key(bv, TB_KEY_NEXT));
    CHECK(t->sel_group == 7 && key(bv, TB_KEY_NEXT) && t->stop);
    /* A Main with exactly one selectable block: the click selects it (no N3), the last stop is one step further. */
    P4 one = p4_tiles(TB_GRID_2X4, TB_TITLE_NONE, TB_STATUS_TIME, 1, apps8);
    d.main = &one; r4_use(&d);
    int oc = open_calls;
    CHECK(click() && open_calls == oc && t->sel_level == TB_LV_GROUP && t->sel_group == 0 && full_box_at(40 + 41, 56 + 63, 24, 3));
    CHECK(key(bv, TB_KEY_NEXT) && t->stop && key(bv, TB_KEY_PREV) && t->sel_group == 0 && click() && open_calls == oc + 1);
    probe_run(20);
    /* A hand-made Main with no selectable block: the click is rule 2 or 3 at once. */
    P4 dates = p4(TB_GRID_2X2, TB_TITLE_NONE, TB_STATUS_TIME); p4_add(&dates, TB_BLK_DATE, 0, 0, 1, 1, 0);
    d.main = &dates; r4_use(&d);
    sc = set_state_calls;
    CHECK(!click() && set_state_calls == sc + 1 && !t->stop);
    vm_state(0);
    /* B11.10: the name row (4x4): nothing while in selection, the icon and name (no caret) on the last stop. */
    P4 nr = p4_tiles(TB_GRID_4X4, TB_TITLE_APPS, TB_STATUS_TIME, 8, apps8);
    d.main = &nr; r4_use(&d);
    CHECK(click() && !text_obj(TB_ICON_APPS_U8));   /* in selection: nothing of the last stop */
    CHECK(TB_NAME_ROW_EMPTY ? !text_obj("Apps") : label_at("Apps", 40, 14, TIO_LENS_MID));   /* the name row as built */
    t->sel_level = 0; t->stop = 1; rebuild_kept(bv, t);
    CHECK(label_in("Apps", 70, 14, 150, TIO_LENS_FULL) && label_in(TB_ICON_APPS_U8, 40, 14, 24, TIO_LENS_FULL) && full_boxes() == 0);
    s4b_render(dir, "4b-hm-namerow-last-en");
    /* B11.10: the full frame (4x2, 3x3): the black plate with the icon, name and caret. */
    for (int g = 0; g < 2; g++) {
      P4 ff = p4_tiles(g ? TB_GRID_3X3 : TB_GRID_4X2, TB_TITLE_NONE, TB_STATUS_NONE, g ? 6 : 8, apps8);   /* 3x3: two rows (see the report) */
      d.main = &ff; r4_use(&d);
      t->sel_level = 0; t->stop = 1; rebuild_kept(bv, t);
      int w = 24 + 6 + 48, x0 = 170 + (200 - w) / 2;
      CHECK(box_at(view()->kids[view()->n - 4], 0, 0, TB_W, TB_H, 0) && label_in("Apps", x0 + 30, 96, TB_W - 30, TIO_LENS_FULL) && full_box_at(x0 + 30, 122, 24, 3));
      CHECK(icon_color(TB_ICON_PROMPTER_U8) == TIO_LENS_MID);
      s4b_render(dir, g ? "4b-hm-plate33-en" : "4b-hm-plate42-en");
    }
    /* B11.7: a serial change on the last stop. */
    d.main = &nr;
    t->sel_level = 0; t->stop = 1; rebuild_kept(bv, t);
    r4_use(&d);
  }

  /* ---- B11.4, B11.8, B11.9: the hold setting and the last-app memory ---- */
  {
    R4 d = {F | TB_FLAG_HOLD_APP, TB_BEYOND_DOWN, TB_BEYOND_UP, TB_BEYOND_LIST, 0, NULL, &tools, 1, &today, 1, l2, 1};
    r4_use(&d);
    host_last_app = 0;
    /* Nothing remembered: the hold at a side page's level goes back to Main, as built. */
    go_page(bv, -1);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->page == 0 && !t->hold);
    /* Open Prompter (stock) from Left 1: remembered at the probe's "opened". */
    go_page(bv, -1);
    CHECK(click() && click() && click() && t->launch_ms);
    top_app = "com.rayneo.liteos.prompter"; probe_run(1);
    CHECK(host_last_app == TB_APP_PROMPTER);
    back_to_board(bv);
    /* The hold at the page level arms; the release opens it on the probe's next run, never inside the key handler. */
    int oc = open_calls, ev = event_calls;
    (void)ev;
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->hold == (TB_HOLD_ON_RELEASE ? TB_HOLD_ARMED : TB_HOLD_OPENING) && t->page == -1 && open_calls == oc);
#if TB_HOLD_ON_RELEASE
    tick_ms += 300;
    CHECK(board_key_event(bv, TB_KEY_RELEASE) && t->hold == TB_HOLD_OPENING && t->fire == TB_APP_PROMPTER && t->probe && open_calls == oc && event_calls == ev);
#else
    CHECK(t->hold == TB_HOLD_OPENING && t->fire == TB_APP_PROMPTER && t->probe && open_calls == oc);   /* opens at 1 s (B11.9) */
#endif
    probe_run(1);
    CHECK(open_calls == oc + 1 && !strcmp(last_open, "com.rayneo.liteos.prompter") && t->launch_ms && t->hold == TB_HOLD_OPENING);
    top_app = "com.rayneo.liteos.prompter"; probe_run(1);
    CHECK(!t->hold && host_last_app == TB_APP_PROMPTER);
    back_to_board(bv);
#if TB_HOLD_ON_RELEASE
    /* TMG23 R4a: a rebuild (the tick's language change) between the release and the probe drops the fire; the hold goes
     * back to idle, nothing opens, the memory stays. */
    {
      const char *lc = lang_code;
      oc = open_calls;
      CHECK(board_key_event(bv, TB_KEY_HOLD) && t->hold == TB_HOLD_ARMED);
      tick_ms += 300;
      CHECK(board_key_event(bv, TB_KEY_RELEASE) && t->hold == TB_HOLD_OPENING && t->fire == TB_APP_PROMPTER);
      void *root0 = t->root;
      lang_code = "zh-CN"; run_timer(t->timer);
      CHECK(t->root != root0 && !t->fire && t->hold == TB_HOLD_IDLE);
      lang_code = lc; run_timer(t->timer);
      probe_run(20);
      CHECK(open_calls == oc && t->hold == TB_HOLD_IDLE && host_last_app == TB_APP_PROMPTER);
      back_to_board(bv);
    }
    /* TMG23 R4b: a stock page pushed over the launcher, or the screen off, between the release and the probe: dropped. */
    for (int k = 0; k < 2; k++) {
      oc = open_calls;
      CHECK(board_key_event(bv, TB_KEY_HOLD) && t->hold == TB_HOLD_ARMED);
      tick_ms += 300;
      CHECK(board_key_event(bv, TB_KEY_RELEASE) && t->hold == TB_HOLD_OPENING && t->fire == TB_APP_PROMPTER);
      if (k == 0) top_app = "com.rayneo.liteos.ota"; else screen_on = false;
      probe_run(1);
      CHECK(open_calls == oc && !t->fire && t->hold == TB_HOLD_IDLE && host_last_app == TB_APP_PROMPTER);
      screen_on = true;
      back_to_board(bv);
    }
#endif
#if TB_HOLD_ON_RELEASE
    /* A longer hold cancels the arm: stock keeps the 3 s key; the release then does nothing. */
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->hold == TB_HOLD_ARMED);
    ev = event_calls; oc = open_calls;
    CHECK(!board_key_event(bv, TB_KEY_HOLD3) && event_calls == ev + 1 && !t->hold);
    CHECK(!board_key_event(bv, TB_KEY_RELEASE) && !t->fire && open_calls == oc);
    /* No release within 10 s: cleared, nothing opens. */
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->hold == TB_HOLD_ARMED);
    tick_ms += 10001; run_timer(t->timer);
    CHECK(!t->hold && !board_key_event(bv, TB_KEY_RELEASE) && !t->fire && open_calls == oc);
    /* B11.7: a serial change with a hold armed. */
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->hold == TB_HOLD_ARMED);
    r4_use(&d);
    CHECK(!board_key_event(bv, TB_KEY_RELEASE) && !t->fire);
    go_page(bv, -1);
#endif
    /* Inside a selection the hold goes back one level and arms nothing. */
    CHECK(click() && t->sel_level && board_key_event(bv, TB_KEY_HOLD) && !t->hold && t->sel_level == 0 && t->page == -1);
    /* Recorder is never remembered: the app before it stays. */
    P4 rec = p4_tiles(TB_GRID_2X4, TB_TITLE_TOOLS, TB_STATUS_TIME, 1, (const uint8_t[]){TB_APP_RECORDER});
    R4 dr = d; dr.left = &rec; r4_use(&dr);
    go_page(bv, -1);
    CHECK(click() && t->launch_ms);
    top_app = "com.rayneo.liteos.recorder"; probe_run(1);
    CHECK(host_last_app == TB_APP_PROMPTER);
    back_to_board(bv);
    /* Lifelog is switched the moment its tile opens, and Assist asks for a session. As the left end's app each needs a click: a
     * further turn after the settle time opens nothing. Opened so, or from the app list, it is not the last app. */
    static const uint8_t starts[] = {TB_APP_MEMORY, TB_APP_ASSIST};
    for (unsigned i = 0; i < sizeof starts; i++) {
      R4 de = d; de.bl = TB_BEYOND_APP; r4_left_app = starts[i]; r4_use(&de);
      go_page(bv, -1);
      CHECK(key(bv, TB_KEY_PREV) && t->edge == TB_EDGE_LEFT && label_obj(tb_str(TT_BOARD_EDGE_CLICK, 0)));
      oc = open_calls;
      CHECK(key(bv, TB_KEY_PREV) && !t->fire && t->edge == TB_EDGE_LEFT);
      probe_run(1);
      CHECK(open_calls == oc && !t->launch_ms);
      CHECK(click() && open_calls == oc + 1 && !strcmp(last_open, tb_open_package(starts[i])) && t->launch_ms);
      top_app = tb_open_package(starts[i]); probe_run(1);
      CHECK(!t->launch_ms && host_last_app == TB_APP_PROMPTER);
      CHECK(tb_note_app(tb_open_package(starts[i])) == starts[i] && host_last_app == TB_APP_PROMPTER);   /* the app list's launch */
      back_to_board(bv);
    }
    r4_use(&d);
    /* An app the name map does not know (Do Not Disturb, the stock list's focusmode row) leaves the memory as it
     * was: a launch whose probe sees it on top ("opened"), and a slow open after "Did not open" (the late branch). */
    go_page(bv, -1);
    CHECK(click() && click() && click() && t->launch_ms);
    top_app = "com.rayneo.liteos.focusmode"; probe_run(1);
    CHECK(!t->launch_ms && host_last_app == TB_APP_PROMPTER);
    back_to_board(bv);
    go_page(bv, -1);
    CHECK(click() && click() && click() && t->launch_ms);
    probe_run(7);
    CHECK(!t->launch_ms && t->msg_ms && t->opened && host_last_app == TB_APP_PROMPTER);
    top_app = "com.rayneo.liteos.focusmode"; probe_run(1);
    CHECK(!t->opened && host_last_app == TB_APP_PROMPTER);
    back_to_board(bv);
    r4_use(&d);
    /* "Did not open" on a side page clears the memory: the remembered app's open refused. */
    go_page(bv, -1);
    CHECK(board_key_event(bv, TB_KEY_HOLD));
#if TB_HOLD_ON_RELEASE
    CHECK(board_key_event(bv, TB_KEY_RELEASE));
#endif
    probe_run(1);
    CHECK(t->launch_ms && t->hold == TB_HOLD_OPENING);
    probe_run(7);
    CHECK(!t->launch_ms && t->msg_ms && host_last_app == 0 && !t->hold && label_at("Did not open", 40, 18, TIO_LENS_HIGH));
    probe_run(20);
    /* Nothing remembered now: the hold goes back to Main. */
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->page == 0);
    /* On Main a refused open clears it too, with nothing drawn. */
    host_last_app = TB_APP_PROMPTER;
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->hold == (TB_HOLD_ON_RELEASE ? TB_HOLD_ARMED : TB_HOLD_OPENING));
#if TB_HOLD_ON_RELEASE
    CHECK(board_key_event(bv, TB_KEY_RELEASE));
#endif
    probe_run(8);
    CHECK(host_last_app == 0 && !t->msg_ms && log_has("probe refused msg=none page=main"));
    probe_run(20);
    /* A TurboIO page: remembered when tn_board_open is true and the view left the board; refused, the memory cleared. */
    go_page(bv, -1);
    CHECK(click() && key(bv, TB_KEY_NEXT) && t->sel_group == 1 && click() && click() && last_board_open == TB_APP_FOCUS && host_last_app == TB_APP_FOCUS);
    back_to_board(bv);
    int bo = board_open_calls;
    CHECK(board_key_event(bv, TB_KEY_HOLD));
#if TB_HOLD_ON_RELEASE
    CHECK(board_key_event(bv, TB_KEY_RELEASE));
#endif
    probe_run(1);
    CHECK(board_open_calls == bo + 1 && last_board_open == TB_APP_FOCUS && !t->hold && host_last_app == TB_APP_FOCUS);
    back_to_board(bv);
    board_open_result = false;
    CHECK(board_key_event(bv, TB_KEY_HOLD));
#if TB_HOLD_ON_RELEASE
    CHECK(board_key_event(bv, TB_KEY_RELEASE));
#endif
    probe_run(1);
    CHECK(board_open_calls == bo + 2 && host_last_app == 0 && !t->hold);
    board_open_result = true;
    probe_run(20);
    vm_state(0);
    /* On a hand-made Main's last stop the hold goes back one level (the stop is inside a selection) and arms nothing. */
    {
      P4 hm = p4_tiles(TB_GRID_2X4, TB_TITLE_NONE, TB_STATUS_TIME, 8, apps8);
      R4 dh = d; dh.main = &hm; r4_use(&dh);
      host_last_app = TB_APP_PROMPTER;
      t->sel_level = 0; t->stop = 1; rebuild_kept(bv, t);
      CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->stop && !t->hold && !t->fire);
      r4_use(&d);
    }
    /* No controller block: the getter is 0 and the hold goes back as built. */
    host_block = false; host_last_app = TB_APP_PROMPTER;
    go_page(bv, -1);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->page == 0 && !t->hold);
    host_block = true;
    /* With the setting off nothing changes. */
    d.flags = F; r4_use(&d);
    go_page(bv, -1);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->page == 0 && !t->hold);
    /* The hold on a second-layer page level with the setting on and an app remembered arms. */
    d.flags = F | TB_FLAG_HOLD_APP | TB_FLAG_LAYER2; r4_use(&d);
    CHECK(click() && t->layer == 1 && board_key_event(bv, TB_KEY_HOLD) && t->layer == 1 && t->hold == (TB_HOLD_ON_RELEASE ? TB_HOLD_ARMED : TB_HOLD_OPENING));
    probe_run(20);
    back_to_board(bv);
    host_last_app = 0;
    /* The setter's refusals and the name map (menu10.c remembers list launches through these). */
    host_last_app = TB_APP_MUSIC;
    static const unsigned never[] = {TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_ASSIST, TB_APP_MEMORY, TB_APP_LIST, TB_ACT_DIMMER, TB_ACT_BRIGHTER, TB_ACT_SCHEDULE, TB_TARGETS};
    for (unsigned i = 0; i < sizeof never / sizeof never[0]; i++) { tio_board_last_app_set(never[i]); CHECK(host_last_app == TB_APP_MUSIC); }
    CHECK(tb_app_of_name("com.rayneo.liteos.prompter") == TB_APP_PROMPTER && tb_app_of_name("TurboCamera") == TB_APP_CAMERA &&
          tb_app_of_name("TurboDisplay") == TB_APP_NONE && tb_app_of_name("com.rayneo.liteos.focusmode") == TB_APP_NONE && tb_app_of_name(NULL) == TB_APP_NONE);
    /* The shared guard menu10.c's two list calls and the probe use: an unmapped name writes nothing. */
    CHECK(tb_note_app("com.rayneo.liteos.focusmode") == TB_APP_NONE && host_last_app == TB_APP_MUSIC);
    CHECK(tb_note_app("TurboDisplay") == TB_APP_NONE && tb_note_app("") == TB_APP_NONE && tb_note_app(NULL) == TB_APP_NONE && host_last_app == TB_APP_MUSIC);
    CHECK(tb_note_app("com.rayneo.liteos.prompter") == TB_APP_PROMPTER && host_last_app == TB_APP_PROMPTER);
    CHECK(tb_note_app("com.rayneo.liteos.recorder") == TB_APP_RECORDER && host_last_app == TB_APP_PROMPTER);   /* the setter refuses it */
    tio_board_last_app_set(0); CHECK(host_last_app == 0);
  }

  /* ---- "Did not open" on a full-frame page: there is no status row, so with no tile selected (the page's only tile, or a
   * to-do block) it stands on the black plate in the middle; a selected tile shows it in place of its name. ---- */
  {
    static const uint8_t two_apps[2] = {TB_APP_PROMPTER, TB_APP_TODO};
    P4 one = p4_tiles(TB_GRID_3X3, TB_TITLE_NONE, TB_STATUS_TIME, 1, two_apps), two = p4_tiles(TB_GRID_3X3, TB_TITLE_NONE, TB_STATUS_TIME, 2, two_apps);
    P4 only = p4(TB_GRID_3X3, TB_TITLE_NONE, TB_STATUS_TIME), first = only;
    p4_add(&only, TB_BLK_TODO1, 0, 0, 1, 3, 0);
    p4_add(&first, TB_BLK_TODO1, 0, 0, 1, 3, 0); p4_add(&first, TB_BLK_SHORTCUT, 1, 0, 1, 1, TB_APP_PROMPTER);
    const P4 *const pages[4] = {&one, &two, &only, &first};
    for (unsigned i = 0; i < 4; i++) {
      R4 d = {F, TB_BEYOND_DOWN, TB_BEYOND_UP, TB_BEYOND_LIST, 0, NULL, pages[i], 1, NULL, 0, NULL, 0};
      r4_use(&d);
      go_page(bv, -1);
      int oc = open_calls;
      for (int k = 0; k < 3 && open_calls == oc; k++) CHECK(click());
      CHECK(open_calls == oc + 1 && !strcmp(last_open, i < 2 ? "com.rayneo.liteos.prompter" : "com.rayneo.liteos.todo") && t->launch_ms);
      CHECK(!text_obj("Did not open"));
      probe_run(7);
      CHECK(t->msg_ms && text_obj("Did not open"));
      Obj *plate = NULL;
      for (uint16_t k = 0; k < view()->n; k++)
        if (box_at(view()->kids[k], TB_PLATE_X, TB_PLATE_Y, TB_PLATE_W, TB_PLATE_H, 0)) plate = view()->kids[k];
      CHECK((plate != NULL) == (i != 1));
      if (i != 1) {
        int w = tb_text_px("Did not open");
        CHECK(label_at("Did not open", TB_PLATE_X + (TB_PLATE_W - w) / 2, TB_PLATE_Y + (TB_PLATE_H - TB_TEXT_H) / 2, TIO_LENS_HIGH));
        CHECK(kid(view()->n - 1u) == text_obj("Did not open") && kid(view()->n - 2u) == plate);   /* over the blocks */
      } else CHECK(!text_obj("Prompter"));
      s4b_render(dir, i == 0 ? "4b-3x3-msg-tile" : i == 3 ? "4b-3x3-msg-todo" : "4b-3x3-msg");
      probe_run(9);
      CHECK(!t->msg_ms && !text_obj("Did not open"));
    }
  }

  /* ---- B11.5, B11.12: the schedule's own list ---- */
  {
    R4 d = {F, TB_BEYOND_DOWN, TB_BEYOND_UP, TB_BEYOND_LIST, 0, NULL, &tools, 1, &today, 1, l2, 1};
    static const char *const names[64] = {"E00", "E01", "E02", "E03", "E04", "E05", "E06", "E07", "E08", "E09", "E10", "E11", "E12", "E13", "E14", "E15",
      "E16", "E17", "E18", "E19", "E20", "E21", "E22", "E23", "E24", "E25", "E26", "E27", "E28", "E29", "E30", "E31", "E32", "E33", "E34", "E35",
      "E36", "E37", "E38", "E39", "E40", "E41", "E42", "E43", "E44", "E45", "E46", "E47", "E48", "E49", "E50", "E51", "E52", "E53", "E54", "E55",
      "E56", "E57", "E58", "E59", "E60", "E61", "E62", "E63"};
    static const unsigned counts[5] = {0, 1, 4, 5, 64};
    for (unsigned ci = 0; ci < 5; ci++) {
      unsigned n = counts[ci];
      Ev e[64];
      for (unsigned i = 0; i < n; i++) {
        e[i].title = names[i]; e[i].local_start = local(2026, 12, 4, 14, 0) + 600 * (int64_t)i; e[i].local_end = e[i].local_start + 300;
        e[i].offset = 8 * 3600; e[i].tomorrow = 0;
      }
      heap_at = 20000;
      snap_sched = make_events(1100, 8000, e, n);
      r4_use(&d);
      go_page(bv, 1);
      int hb = heap_blocks;
      CHECK(click() && t->sel_group == 0 && key(bv, TB_KEY_NEXT) && t->sel_group == 1);
      CHECK(click() && t->list == 1 && heap_blocks == hb + 1 && t->data && t->data->list && s4_marks() == 0);
      char title[16]; snprintf(title, sizeof title, "Schedule %u", n);
      CHECK(label_at(title, 40, 18, TIO_LENS_MID) && label_at("13:47", 440, 18, TIO_LENS_MID));
      if (!n) CHECK(label_at("No events", 40, 62, TIO_LENS_MID));
      for (unsigned i = 0; i < n && i < 4; i++) CHECK(label_at(names[i], 112, 62 + 38 * (int)i, TIO_LENS_HIGH));
      bool bar = n > 4;
      CHECK(bar == (find_text(view(), names[0]) && box_at(view()->kids[view()->n - 2], 506, 62, 3, 142, TIO_LENS_TRACK)));
      if (n == 5) s4b_render(dir, "4b-list-en");
      /* Steps scroll one row and stop at both ends. */
      unsigned last = n > 4 ? n - 4 : 0;
      for (unsigned i = 0; i < last + 2; i++) CHECK(key(bv, TB_KEY_NEXT));
      CHECK(t->list == last + 1 && (!n || label_at(names[n - 1], 112, 62 + 38 * (int)(n - 1 - last), TIO_LENS_HIGH)));
      if (bar) { Obj *th = view()->kids[view()->n - 1]; CHECK(th->x == 506 && th->y + th->h == 204 && th->bg == TIO_LENS_MID); }
      for (unsigned i = 0; i < last + 2; i++) CHECK(key(bv, TB_KEY_PREV));
      CHECK(t->list == 1);
      /* A step inside the lock does nothing. */
      if (n > 4) { tick_ms += 1000; CHECK(board_key_event(bv, TB_KEY_NEXT) && t->list == 2 && board_key_event(bv, TB_KEY_NEXT) && t->list == 2); }
      /* A click does nothing; the hold returns to the page with the block still selected, the copy freed. */
      Obj *r0 = t->root;
      CHECK(click() && t->root == r0 && t->list);
      CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->list && t->sel_level == TB_LV_GROUP && t->sel_group == 1 && heap_blocks == hb && !t->data->list);
      CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == 0);
    }
    /* 64 events scrolled to the end, then the phone sends 6: the view clamps (E02..E05) and one step back moves
     * it (E01 in row 0), not 57 steps later. */
    {
      Ev e[64];
      for (unsigned i = 0; i < 64; i++) {
        e[i].title = names[i]; e[i].local_start = local(2026, 12, 4, 14, 0) + 600 * (int64_t)i; e[i].local_end = e[i].local_start + 300;
        e[i].offset = 8 * 3600; e[i].tomorrow = 0;
      }
      heap_at = 20000; snap_sched = make_events(1100, 8000, e, 64);
      r4_use(&d); go_page(bv, 1);
      CHECK(click() && key(bv, TB_KEY_NEXT) && click() && t->list == 1);
      for (unsigned i = 0; i < 62; i++) CHECK(key(bv, TB_KEY_NEXT));
      CHECK(t->list == 61 && label_at("E63", 112, 62 + 38 * 3, TIO_LENS_HIGH));
      uint8_t out[12];
      heap_at = 20000; snap_sched = make_events(1100, 8000, e, 6);
      (void)m8_hook_board_apply(out, vm, 0, 0, 2);
      CHECK(t->list == 3 && label_at("E02", 112, 62, TIO_LENS_HIGH) && label_at("E05", 112, 62 + 38 * 3, TIO_LENS_HIGH));
      CHECK(key(bv, TB_KEY_PREV) && t->list == 2 && label_at("E01", 112, 62, TIO_LENS_HIGH));
      CHECK(key(bv, TB_KEY_NEXT) && t->list == 3 && key(bv, TB_KEY_NEXT) && t->list == 3);   /* the end holds */
      CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->list && board_key_event(bv, TB_KEY_HOLD));
    }
    /* Six events all ended by 13:47; the list open on E02..E05; E04 renamed: the apply
     * renews the copy and the list shows the new title (E04 is neither a first-three row nor a next-event candidate). */
    {
      Ev e[6];
      for (unsigned i = 0; i < 6; i++) {
        e[i].title = names[i]; e[i].local_start = local(2026, 12, 4, 8, 0) + 1800 * (int64_t)i; e[i].local_end = e[i].local_start + 1200;
        e[i].offset = 8 * 3600; e[i].tomorrow = 0;
      }
      heap_at = 20000; snap_sched = make_events(1100, 8000, e, 6);
      r4_use(&d); go_page(bv, 1);
      CHECK(click() && key(bv, TB_KEY_NEXT) && click() && t->list == 1 && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && t->list == 3);
      CHECK(label_at("E04", 112, 62 + 38 * 2, TIO_LENS_HIGH));
      int hb = heap_blocks;
      Obj *r0 = t->root;
      e[4].title = "Renamed";
      uint8_t out[12];
      heap_at = 20000; snap_sched = make_events(1100, 8000, e, 6);
      (void)m8_hook_board_apply(out, vm, 0, 0, 2);
      CHECK(t->root != r0 && t->list == 3 && heap_blocks == hb && label_at("Renamed", 112, 62 + 38 * 2, TIO_LENS_HIGH) && !text_obj("E04"));
      /* The same data again: nothing rebuilt. */
      r0 = t->root;
      heap_at = 20000; snap_sched = make_events(1100, 8000, e, 6);
      (void)m8_hook_board_apply(out, vm, 0, 0, 2);
      CHECK(t->root == r0 && heap_blocks == hb);
      CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->list && heap_blocks == hb - 1 && board_key_event(bv, TB_KEY_HOLD));
      /* The list closed: the same data once more walks or keeps the page, no leak. */
      heap_at = 20000; snap_sched = make_events(1100, 8000, e, 6);
      (void)m8_hook_board_apply(out, vm, 0, 0, 2);
      CHECK(heap_blocks == hb - 1 && !t->list);
    }
    /* Tomorrow's rows: their time kept, the title one level dimmer. */
    {
      Ev e[2] = {{"Today one", local(2026, 12, 4, 20, 0), local(2026, 12, 4, 21, 0), 8 * 3600, 0},
                 {"Tomorrow one", local(2026, 12, 5, 9, 0), local(2026, 12, 5, 10, 0), 8 * 3600, 1}};
      heap_at = 20000; snap_sched = make_events(1100, 8000, e, 2);
      r4_use(&d); go_page(bv, 1);
      CHECK(click() && key(bv, TB_KEY_NEXT) && click() && t->list);
      CHECK(label_at("Today one", 112, 62, TIO_LENS_HIGH) && label_at("tmrw Tomorrow one", 112, 100, TIO_LENS_MID) && label_at("09:00", 40, 100, TIO_LENS_MID));
      /* A data update while it shows, the same signature then a new one: rebuilt (never walked), no leak. */
      int hb = heap_blocks;
      Obj *r0 = t->root;
      uint8_t out[12];
      (void)m8_hook_board_apply(out, vm, 0, 0, 2);
      CHECK(t->root == r0 && heap_blocks == hb && t->list && t->data->list);
      Ev e3[3] = {e[0], e[1], {"Added", local(2026, 12, 4, 22, 0), local(2026, 12, 4, 23, 0), 8 * 3600, 0}};
      heap_at = 20000; snap_sched = make_events(1100, 8000, e3, 3);
      (void)m8_hook_board_apply(out, vm, 0, 0, 2);
      CHECK(t->root != r0 && heap_blocks == hb && t->list && t->data->list && label_at("Added", 112, 138, TIO_LENS_HIGH));
      /* The same count, a title changed: still rebuilt (a side page with only data would be walked in place otherwise). */
      e3[2].title = "Renamed";
      r0 = t->root;
      heap_at = 20000; snap_sched = make_events(1100, 8000, e3, 3);
      (void)m8_hook_board_apply(out, vm, 0, 0, 2);
      CHECK(t->root != r0 && heap_blocks == hb && t->list && label_at("Renamed", 112, 138, TIO_LENS_HIGH) && !text_obj("Added"));
      /* B11.7 and B11.5: a record change while it shows: Main, no list, no leak. */
      r4_use(&d);
      CHECK(!t->list && heap_blocks == hb - 1 && !t->data->list);
      /* B11.12: screen off while it shows: Main, no list. */
      go_page(bv, 1);
      CHECK(click() && key(bv, TB_KEY_NEXT) && click() && t->list && heap_blocks == hb);
      screen_on = false; run_timer(t->timer);
      CHECK(!t->list && t->page == 0 && heap_blocks == hb - 1);
      screen_on = true; run_timer(t->timer);
      /* A root delete while it shows: both copies freed. */
      go_page(bv, 1);
      CHECK(click() && key(bv, TB_KEY_NEXT) && click() && t->list && heap_blocks == hb);
      del_obj(view());
      CHECK(heap_blocks == hb - 2 && !t->data && live_timers == 0);
      CHECK(t->list);   /* the state stays; the show builds the list again with its copy */
      m8_hook_board_show(bv);
      CHECK(t->list && t->data && t->data->list && heap_blocks == hb && live_timers == timers0);
      CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->list && heap_blocks == hb - 1);
    }
    /* N3: a page whose only selectable block is a schedule list opens it on the first click; the hold lands at the page level. */
    {
      P4 lone = p4(TB_GRID_1X2, TB_TITLE_TODAY, TB_STATUS_TIME); p4_add(&lone, TB_BLK_SCHED_LIST, 0, 0, 1, 1, 0); p4_add(&lone, TB_BLK_DATE, 0, 1, 1, 1, 0);
      P4 ev = p4(TB_GRID_2X2, TB_TITLE_TODAY, TB_STATUS_TIME); p4_add(&ev, TB_BLK_EVENT, 0, 0, 1, 1, 0); p4_add(&ev, TB_BLK_TODO1, 0, 1, 1, 1, 0);
      P4 rights[2] = {lone, ev};
      R4 dl = d; dl.right = rights; dl.nr = 2;
      sample_data(false, false);
      r4_use(&dl);
      go_page(bv, 1);
      CHECK(click() && t->list && t->sel_level == 0);
      CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->list && t->sel_level == 0 && t->page == 1);
      /* B12.11a at module level: the next-event block opens the same list; the top to-do block opens To-do. */
      go_page(bv, 2);
      CHECK(click() && t->sel_level && click() && t->list);
      CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->list && t->sel_level);
      int oc = open_calls;
      CHECK(key(bv, TB_KEY_NEXT) && click() && open_calls == oc + 1 && !strcmp(last_open, "com.rayneo.liteos.todo") && !t->list);
      probe_run(20);
    }
    sample_data(false, false);
  }

  /* ---- B11.6: the new blocks in every rectangle class, and the selectable data blocks in each state ---- */
  {
    r4_use(&lay);
    struct { unsigned grid, rows, cols; const char *cls; } rc[] = {
      {TB_GRID_4X4, 1, 1, "XS"}, {TB_GRID_2X4, 1, 1, "S 106x74"}, {TB_GRID_3X3, 1, 1, "S 144x56"}, {TB_GRID_4X2, 1, 1, "Row"},
      {TB_GRID_2X2, 1, 1, "M"}, {TB_GRID_2X1, 1, 1, "Wide"}, {TB_GRID_1X2, 1, 1, "L"}, {TB_GRID_4X2, 4, 1, "L 4 rows"}, {TB_GRID_3X3, 1, 2, "302x56"},
    };
    static const unsigned kinds[6] = {TB_BLK_DATE, TB_BLK_BATTERY, TB_BLK_EVENT, TB_BLK_TODO1, TB_BLK_WEATHER, TB_BLK_COUNT};
    for (unsigned lang = 0; lang < 2; lang++) {
      lang_code = lang ? "zh-CN" : "en-US";
      sample_data(lang != 0, false);
      r4_use(&lay);
      for (unsigned i = 0; i < sizeof rc / sizeof rc[0]; i++) {
        TBRect r;
        CHECK(tb_span(rc[i].grid, 0, 0, rc[i].rows, rc[i].cols, &r));
        for (unsigned k = 0; k < 6; k++)
          for (unsigned st = TB_ST_REST; st <= TB_ST_ITEM; st++) blk_check(kinds[k], &r, st, t->lang, rc[i].cls);
        if (r.w >= TB_LIST_MIN_W && r.h >= TB_LIST_MIN_H)
          for (unsigned st = TB_ST_REST; st <= TB_ST_ITEM; st++) { blk_check(TB_BLK_TODO_LIST, &r, st, t->lang, rc[i].cls); blk_check(TB_BLK_SCHED_LIST, &r, st, t->lang, rc[i].cls); }
      }
    }
    lang_code = "en-US"; sample_data(false, false);
    CHECK(blk_cases == 2 * (9 * 6 * 4 + 2 * 2 * 4));   /* lists in the two classes of 224 x 104 and up */
    /* A list at every place that the checker lets it have: nothing of it stands in the grid row below or beyond the board. */
    unsigned places = 0, two = 0;
    for (unsigned lang = 0; lang < 2; lang++) {
      lang_code = lang ? "zh-CN" : "en-US";
      sample_data(lang != 0, false);
      r4_use(&lay);
      for (unsigned g = 0; g < TB_GRID_COUNT; g++)
        for (unsigned rs = 1; rs <= 4; rs++) for (unsigned cs = 1; cs <= 4; cs++) for (unsigned row = 0; row + rs <= 4; row++) {
          TBRect r;
          if (!tb_span(g, row, 0, rs, cs, &r) || r.w < TB_LIST_MIN_W || r.h < TB_LIST_MIN_H) continue;
          for (unsigned k = 0; k < 2; k++) {
            TBCtx x;
            context(t, &x);
            x.lang = t->lang;
            TBBlock b = {(uint8_t)(k ? TB_BLK_SCHED_LIST : TB_BLK_TODO_LIST), 0, 0, 1, 1, 0};
            Obj *scratch = new_obj(NULL, K_BOX);
            TBCur c = scratch_cur(scratch);
            tb_block_draw(&c, &b, &r, data_or_empty(t->data), &x, TB_ST_REST);
            int bottom = 0;
            unsigned rows = 0;
            for (uint16_t i = 0; i < scratch->n; i++) {
              Obj *o = scratch->kids[i];
              if (o->y + TB_TEXT_H > bottom && o->kind != K_BOX) bottom = o->y + TB_TEXT_H;
              if (o->kind != K_BOX && o->x == r.x + (k ? TB_LIST_EVENT_DX : TB_LIST_TODO_DX)) rows++;
            }
            CHECK(c.ok && bottom <= r.y + r.h + TB_VGUT && bottom <= TB_H);
            CHECK(rows == (g == TB_GRID_3X3 && rs == 2 || g == TB_GRID_4X4 && rs == 3 ? 2u : 3u));
            places++; two += rows == 2;
            scratch_done(scratch);
          }
        }
    }
    CHECK(places && two);
    /* No fixed text is cut: every block kind without data and every tile, in every rectangle the checker lets it have on a page and in
     * every width a slot of Main can have. */
    {
      static const TBData none;
      unsigned drawn = 0, narrow = 0;
      for (unsigned lang = 0; lang < 2; lang++)
        for (unsigned at = 0; at < TB_GRID_COUNT * 16u + (TB_CORE_W - TB_ML_TILE_MIN_W + 1); at++) {
          TBRect r = {TB_CORE_X0, TB_ML_ROW_Y0, 0, TB_TEXT_H};
          bool slot = at >= TB_GRID_COUNT * 16u;
          if (slot) r.w = (int16_t)(TB_ML_TILE_MIN_W + (at - TB_GRID_COUNT * 16u));
          else if (!tb_span(at / 16u, 0, 0, at / 4u % 4u + 1u, at % 4u + 1u, &r)) continue;
          for (unsigned type = 0; type < TB_BLK_KINDS; type++)
            for (unsigned arg = 0; arg < TB_TARGETS; arg++) {
              if (type == TB_BLK_CLOCK || !tb_check_arg(type, arg, 0) || !tb_ml_block_fits(type, r)) continue;
              TBCtx x;
              context(t, &x);
              x.lang = lang;
              TBBlock b = {(uint8_t)type, 0, 0, 1, 1, (uint8_t)arg};
              int objs = npool;
              Obj *scratch = new_obj(NULL, K_BOX);
              TBCur c = scratch_cur(scratch);
              tb_block_draw(&c, &b, &r, &none, &x, TB_ST_REST);
              CHECK(c.ok);
              for (uint16_t i = 0; i < scratch->n; i++) {
                const Obj *o = scratch->kids[i];
                bool cut = o->kind == K_LABEL && strstr(o->text, TB_ELLIPSIS);
                if (cut) printf("  block %u arg %u lang %u, %d px: \"%s\"\n", type, arg, lang, r.w, o->text);
                CHECK(!cut);
              }
              if (type == TB_BLK_EVENT || type == TB_BLK_TODO1) {
                bool less = !lang && r.w < 108, todo = type == TB_BLK_TODO1;
                CHECK(find_text(scratch, lang ? tio_text(todo ? TT_BOARD_NO_TODOS : TT_BOARD_NO_EVENTS, 1) : todo ? less ? "No to-do" : "No to-dos" : less ? "No event" : "No events"));
                narrow += less;
              }
              drawn++;
              scratch_done(scratch);
              npool = objs;   /* nothing holds these any more; the model's objects are counted, never reused by itself */
            }
        }
      CHECK(drawn && narrow);
    }
    lang_code = "en-US"; sample_data(false, false);
    /* Texts: the date's long and short forms, the battery, the event line, the top to-do, weather and count. */
    P4 pm = p4(TB_GRID_2X2, TB_TITLE_NONE, TB_STATUS_TIME);
    p4_add(&pm, TB_BLK_DATE, 0, 0, 1, 1, 0); p4_add(&pm, TB_BLK_BATTERY, 0, 1, 1, 1, 0); p4_add(&pm, TB_BLK_EVENT, 1, 0, 1, 1, 0); p4_add(&pm, TB_BLK_TODO1, 1, 1, 1, 1, 0);
    P4 ps = p4(TB_GRID_2X4, TB_TITLE_NONE, TB_STATUS_TIME);
    for (unsigned k = 0; k < 6; k++) p4_add(&ps, (uint8_t)kinds[k], k / 4, k % 4, 1, 1, 0);
    P4 pr = p4(TB_GRID_4X2, TB_TITLE_NONE, TB_STATUS_NONE);
    for (unsigned k = 0; k < 6; k++) p4_add(&pr, (uint8_t)kinds[k], k / 2, k % 2, 1, 1, 0);
    P4 px = p4(TB_GRID_4X4, TB_TITLE_NONE, TB_STATUS_TIME);
    for (unsigned k = 0; k < 6; k++) p4_add(&px, (uint8_t)kinds[k], k / 4, k % 4, 1, 1, 0);
    P4 p3 = p4(TB_GRID_3X3, TB_TITLE_NONE, TB_STATUS_NONE);
    for (unsigned k = 0; k < 6; k++) p4_add(&p3, (uint8_t)kinds[k], k / 3, k % 3, 1, 1, 0);
    P4 pw = p4(TB_GRID_2X1, TB_TITLE_NONE, TB_STATUS_TIME); p4_add(&pw, TB_BLK_EVENT, 0, 0, 1, 1, 0); p4_add(&pw, TB_BLK_TODO1, 1, 0, 1, 1, 0);
    P4 pages[6] = {pm, ps, pr, px, p3, pw};
    R4 d = {F, TB_BEYOND_DOWN, TB_BEYOND_UP, TB_BEYOND_LIST, 0, NULL, &tools, 1, pages, 3, pages + 3, 3};
    static const char *const shot[6] = {"m", "s", "row", "xs", "s33", "wide"};
    for (unsigned lang = 0; lang < 2; lang++) {
      lang_code = lang ? "zh-CN" : "en-US";
      sample_data(lang != 0, false);
      d.flags = F | TB_FLAG_LAYER2; r4_use(&d);
      for (unsigned p = 0; p < 6; p++) {
        if (p < 3) go_page(bv, (int)p + 1);
        else { if (p == 3) { go_page(bv, 0); CHECK(click() && t->layer == 1); } else CHECK(key(bv, TB_KEY_NEXT)); }
        char name[48]; snprintf(name, sizeof name, "4b-blocks-%s-%s", shot[p], lang ? "zh" : "en");
        s4b_render(dir, name);
      }
      CHECK(key(bv, TB_KEY_PREV) && key(bv, TB_KEY_PREV) && key(bv, TB_KEY_PREV) && t->layer == 0);
    }
    lang_code = "en-US"; sample_data(false, false);
    r4_use(&d);
    go_page(bv, 1);   /* M: the date, battery, next event and top to-do */
    CHECK(label_at("Fri 4 Dec", 40 + (224 - 108) / 2, 56 + (74 - 28) / 2, TIO_LENS_HIGH));
    CHECK(text_obj("80%") && label_color(TB_ICON_BATT_3_U8, TIO_LENS_MID) && label_color("80%", TIO_LENS_HIGH));
    CHECK(label_at("Next", 40, 138 + 4, TIO_LENS_MID) && label_at("14:30", 40, 138 + 40, TIO_LENS_MID) && label_at("Design revi" TB_ELLIPSIS, 112, 178, TIO_LENS_HIGH));   /* 152 px: cut */
    CHECK(label_at("To-do 4", 276, 142, TIO_LENS_MID) && label_at("Prepare slides for Monday's design review", 276 + 16, 178, TIO_LENS_HIGH) == false);   /* cut */
    /* Selectable: the event and the top to-do are two groups of one here (by item, the 2x2 exception). */
    CHECK(click() && t->sel_level == TB_LV_GROUP && label_color("Next", TIO_LENS_HIGH) && label_color("Design revi" TB_ELLIPSIS, TIO_LENS_FULL) && full_box_at(40, 142 + 28, 24, 3));
    CHECK(label_color("To-do 4", TIO_LENS_MID) && label_color("Fri 4 Dec", TIO_LENS_MID));   /* another group: dim */
    s4b_render(dir, "4b-blocks-m-sel-en");
    /* The tick rebuilds a side page when the next event's pick changes, never walking it. */
    Obj *r0 = t->root;
    now_value = local(2026, 12, 4, 15, 31) + 5; run_timer(t->timer);
    CHECK(t->root != r0 && label_at("Dentist", 112, 178, TIO_LENS_FULL) && t->sel_level == TB_LV_GROUP);
    r0 = t->root; now_value += 60; run_timer(t->timer);
    CHECK(t->root == r0);   /* the same pick: nothing */
    batt_value = 50; run_timer(t->timer);
    CHECK(t->root != r0 && text_obj("50%"));   /* the battery block's level */
    batt_value = 80; run_timer(t->timer);
    now_value = local(2026, 12, 4, 13, 47) + 5; run_timer(t->timer);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == 0);
    go_page(bv, 2);   /* S: the short date and the one-line forms */
    CHECK(text_obj("4 Dec") && text_obj("--") && text_obj(TB_ICON_BELL_U8));
    lang_code = "zh-CN"; r4_use(&d); go_page(bv, 2);
    CHECK(text_obj("12/4"));
    lang_code = "en-US";
    {   /* the top to-do's label counts as the list does: 18 rows is all that stock hands over */
      const char *many[18];
      for (unsigned i = 0; i < 18; i++) many[i] = todo_en[i % 4];
      make_todos(1000, 4000, many, 17); r4_use(&d); go_page(bv, 1); CHECK(text_obj("To-do 17"));
      make_todos(1000, 4000, many, 18); r4_use(&d); go_page(bv, 1); CHECK(text_obj("To-do 18+"));
      sample_data(false, false);
    }
    r4_use(&d);
  }

  /* ---- B11.13: the dial (kind 5 at both ends) ---- */
  {
    R4 d = {F, TB_BEYOND_DIAL, TB_BEYOND_DIAL, TB_BEYOND_LIST, 0, NULL, &tools, 1, &today, 1, l2, 1};
    r4_use(&d);
    CHECK(s4_heads() == 2);
    log_clear();
    go_page(bv, -1);
    bright_level = 3; auto_value = true;
    CHECK(key(bv, TB_KEY_PREV) && t->edge == TB_EDGE_LEFT && log_has("dial as=down"));
#if TB_BRIGHT_AUTO_HINT
    CHECK(text_obj("Auto") && text_obj("Holds until the light changes"));
#else
    CHECK(text_obj("Keep turning to dim") && !text_obj("Auto"));
#endif
    s4b_render(dir, "4b-dial-left-en");
    for (int i = 0; i < 4; i++) CHECK(key(bv, TB_KEY_PREV));
    CHECK(bright_level == 1 && t->edge == TB_EDGE_LEFT);   /* down to the limit */
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->edge);
    go_page(bv, 1);
    log_clear();
    bright_level = 15;
    CHECK(key(bv, TB_KEY_NEXT) && t->edge == TB_EDGE_RIGHT && log_has("dial as=up"));
#if !TB_BRIGHT_AUTO_HINT
    CHECK(text_obj("Keep turning to brighten"));
#endif
    for (int i = 0; i < 4; i++) CHECK(key(bv, TB_KEY_NEXT));
    CHECK(bright_level == 17);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->edge);
    probe_run(20);
    bright_level = 6;
  }

  /* ---- B11.15: titles 5 to 8 in both languages ---- */
  {
    P4 tp[3] = {p4_tiles(TB_GRID_2X4, TB_TITLE_MEDIA, TB_STATUS_TIME, 1, apps8), p4_tiles(TB_GRID_2X4, TB_TITLE_WORK, TB_STATUS_TIME, 1, apps8),
                p4_tiles(TB_GRID_2X4, TB_TITLE_HOME, TB_STATUS_TIME, 1, apps8)};
    P4 more = p4_tiles(TB_GRID_2X4, TB_TITLE_MORE, TB_STATUS_TIME, 1, apps8);
    R4 d = {F, TB_BEYOND_DOWN, TB_BEYOND_UP, TB_BEYOND_LIST, 0, NULL, &more, 1, tp, 3, NULL, 0};
    static const char *const en[4] = {"More", "Media", "Work", "Home"};
    static const char *const zh[4] = {"\xe6\x9b\xb4\xe5\xa4\x9a", "\xe5\xaa\x92\xe4\xbd\x93", "\xe5\xb7\xa5\xe4\xbd\x9c", "\xe5\xae\xb6\xe5\xba\xad"};
    for (unsigned lang = 0; lang < 2; lang++) {
      lang_code = lang ? "zh-CN" : "en-US";
      r4_use(&d);
      for (int p = -1; p <= 3; p++) { if (!p) continue; go_page(bv, p); CHECK(label_at(lang ? zh[p < 0 ? 0 : p] : en[p < 0 ? 0 : p], 40, 18, TIO_LENS_MID)); }
    }
    lang_code = "en-US";
  }

  printf("stage 4b: block cases %d, brightness peak %.3f (%s)\n", blk_cases, s4b_peak, s4b_peak_name);
  CHECK(s4b_peak < 0.45);
  /* Back to the built-in record, Left 1, nothing kept. */
  host_rec = NULL; host_serial++;
  m8_hook_board_show(bv);
  go_page(bv, -1);
  CHECK(heap_blocks == blocks && live_timers == timers0 && t->page == -1 && !t->layer && !t->list && !t->hold && !t->stop);
}
