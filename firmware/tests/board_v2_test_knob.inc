/* ---- Fast knob turns on the board (common-v1/knob_fast.h, board.c knob_steps). Included by board_v2_test.c after
 * board_v2_test_tmg24.inc; stage_knob_fast() runs after stage_tmg24_tomorrow(), on records of its own, and leaves the board on
 * the page it found it on with the built-in record and the sample data. Stock gives the board one step key per 375 counts and at
 * most one in 120 ms, so 190 ms between keys is a fast turn, 400 ms its slow end (single steps of the same turn) and 500 ms a new
 * turn each time. ---- */
#define KF_FAST 190u
#define KF_LATE 400u
#define KF_SLOW 500u
/* n step keys, `gap` apart; each is the board's. */
static void kf_turn(uint8_t *bv, unsigned k, unsigned n, uint32_t gap) { while (n--) { tick_ms += gap; CHECK(board_key_event(bv, k)); } }

/* The selection helpers on their own: the stops of a level, the edge of a level, and several stops at once. */
static void kf_select(void)
{
  TBGroups g = {.n = 9, .total = 10, .start = {0, 2, 3, 4, 5, 6, 7, 8, 9, 10}};   /* the first group has two items */
  TBSel s = {TB_LV_PAGE, 0, 0};
  CHECK(tb_sel_stops(&s, 0, &g, false) == 0 && !tb_sel_leaves(&s, 0, &g, false, true) && !tb_sel_leaves(&s, 0, &g, false, false));
  tb_sel_more(&s, &g, true, 3); CHECK(s.level == TB_LV_PAGE && s.group == 0 && s.item == 0);
  CHECK(tb_sel_stops(&s, 1, &g, true) == 10 && tb_sel_leaves(&s, 1, &g, true, true) && !tb_sel_leaves(&s, 1, &g, true, false));   /* Main's last stop */
  s = (TBSel){TB_LV_GROUP, 0, 0};
  CHECK(tb_sel_stops(&s, 0, &g, false) == 9 && tb_sel_stops(&s, 0, &g, true) == 10);
  CHECK(tb_sel_leaves(&s, 0, &g, false, false) && tb_sel_leaves(&s, 0, &g, true, false) && !tb_sel_leaves(&s, 0, &g, false, true));
  tb_sel_more(&s, &g, true, 2); CHECK(s.group == 2);
  tb_sel_more(&s, &g, false, 1); CHECK(s.group == 1);
  tb_sel_more(&s, &g, true, 200); CHECK(s.group == 8 && tb_sel_leaves(&s, 0, &g, false, true) && !tb_sel_leaves(&s, 0, &g, true, true));   /* Main has its last stop after it */
  tb_sel_more(&s, &g, false, 200); CHECK(s.group == 0 && s.level == TB_LV_GROUP);
  s = (TBSel){TB_LV_ITEM, 0, 0};
  CHECK(tb_sel_stops(&s, 0, &g, false) == 2 && tb_sel_leaves(&s, 0, &g, false, false) && !tb_sel_leaves(&s, 0, &g, false, true));
  tb_sel_more(&s, &g, true, 9); CHECK(s.item == 1 && s.group == 0 && tb_sel_leaves(&s, 0, &g, false, true));
  s.item = 7; tb_sel_more(&s, &g, true, 1); CHECK(s.item == 7);   /* an invalid selection is left to the state machine */
}

static void stage_knob_fast(uint8_t *bv, uint8_t *vm)
{
  const int page0 = t->page;
  s2_vm = vm;
  vm_state(0);
  top_app = "com.rayneo.liteos.launcher";
  now_value = local(2026, 12, 4, 13, 47) + 5;
  kf_select();

  static const uint8_t apps[12] = {TB_APP_PROMPTER, TB_APP_FOCUS, TB_APP_MUSIC, TB_APP_ASSIST, TB_APP_TODO, TB_APP_MEMORY, TB_APP_MAPS,
                                   TB_APP_CAMERA, TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_NAVIGATE, TB_APP_MYAPPS};
  P4 items = p4_tiles(TB_GRID_4X4, TB_TITLE_APPS, TB_STATUS_TIME | TB_SEL_ITEM << 2, 12, apps);   /* by item: twelve stops */
  P4 right[2] = {p4_tiles(TB_GRID_4X4, TB_TITLE_APPS, TB_STATUS_TIME, 12, apps),                  /* by column: four */
                 p4(TB_GRID_1X2, TB_TITLE_TODAY, TB_STATUS_TIME)};
  p4_add(&right[1], TB_BLK_TODO_LIST, 0, 0, 1, 1, 0);
  p4_add(&right[1], TB_BLK_SCHED_LIST, 0, 1, 1, 1, 0);
  static const char title[] = "Event";
  Ev e[64];
  for (unsigned i = 0; i < 64; i++) {
    e[i].title = title; e[i].local_start = local(2026, 12, 4, 14, 0) + 300 * (int64_t)i; e[i].local_end = e[i].local_start + 240;
    e[i].offset = 8 * 3600; e[i].tomorrow = 0;
  }
  heap_at = 20000; snap_sched = make_events(1100, 8000, e, 64);
  R4 d = {TB_FLAG_EXCEPTIONS | 0x08, TB_BEYOND_DOWN, TB_BEYOND_UP, TB_BEYOND_LIST, 0, NULL, &items, 1, right, 2, NULL, 0};
  r4_use(&d);

  /* A page by item. far: the group after each of six fast steps, by level. */
  static const uint8_t far[TKF_LEVELS][6] = {{1, 2, 3, 4, 5, 6}, {1, 2, 4, 6, 8, 10}, {1, 2, 4, 7, 10, 11}};
  for (unsigned level = 0; level < TKF_LEVELS; level++) {
    host_fast = level;
    go_page(bv, -1);
    CHECK(click() && t->sel_level == TB_LV_GROUP && t->sel_group == 0);
    tick_ms += 1000;
    for (unsigned i = 0; i < 6; i++) { kf_turn(bv, TB_KEY_NEXT, 1, KF_FAST); CHECK(t->sel_level == TB_LV_GROUP && t->sel_group == far[level][i]); }
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE && t->data && !t->data->knob.on);   /* any other key ends the turn */
    /* a slow turn is one stop a step at every level */
    CHECK(click());
    for (unsigned i = 1; i <= 6; i++) { kf_turn(bv, TB_KEY_NEXT, 1, KF_SLOW); CHECK(t->sel_group == i); }
    /* turning back inside a fast turn: the first two steps are one stop */
    kf_turn(bv, TB_KEY_PREV, 4, KF_FAST);
    CHECK(t->sel_level == TB_LV_GROUP && t->sel_group == (level ? 0 : 2));
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE);
  }
  /* The ends: a fast turn halts there, its slower last steps too, and the next turn leaves as it always did. */
  host_fast = TKF_STRONG;
  CHECK(click());
  tick_ms += 1000;
  kf_turn(bv, TB_KEY_NEXT, 12, KF_FAST);
  CHECK(t->sel_level == TB_LV_GROUP && t->sel_group == 11 && t->page == -1);
  kf_turn(bv, TB_KEY_NEXT, 2, KF_LATE);
  CHECK(t->sel_level == TB_LV_GROUP && t->sel_group == 11 && t->page == -1);
  kf_turn(bv, TB_KEY_NEXT, 1, KF_SLOW);
  CHECK(t->sel_level == TB_LV_PAGE && t->page == -1);
  CHECK(click());
  kf_turn(bv, TB_KEY_NEXT, 3, KF_SLOW);
  kf_turn(bv, TB_KEY_PREV, 9, KF_FAST);
  CHECK(t->sel_level == TB_LV_GROUP && t->sel_group == 0);
  kf_turn(bv, TB_KEY_PREV, 1, KF_LATE);
  CHECK(t->sel_level == TB_LV_GROUP && t->sel_group == 0);
  kf_turn(bv, TB_KEY_PREV, 1, KF_SLOW);
  CHECK(t->sel_level == TB_LV_PAGE && t->page == -1);

  /* A turn that was never fast walks out at the end, without a pause too. */
  CHECK(click());
  tick_ms += 1000;
  kf_turn(bv, TB_KEY_NEXT, 11, KF_LATE);
  CHECK(t->sel_level == TB_LV_GROUP && t->sel_group == 11);
  kf_turn(bv, TB_KEY_NEXT, 1, KF_LATE);
  CHECK(t->sel_level == TB_LV_PAGE && t->page == -1);

  /* By column there are four stops: too short, so a fast turn steps one by one and walks out at the end, with the setting on or off. */
  for (unsigned level = 0; level < TKF_LEVELS; level++) {
    host_fast = level;
    go_page(bv, 1);
    CHECK(click());
    for (unsigned i = 1; i <= 3; i++) { kf_turn(bv, TB_KEY_NEXT, 1, KF_FAST); CHECK(t->sel_level == TB_LV_GROUP && t->sel_group == i); }
    kf_turn(bv, TB_KEY_NEXT, 1, KF_FAST);
    CHECK(t->sel_level == TB_LV_PAGE && t->page == 1);
  }
  /* Page steps never go faster: the 200 ms lock and one page a step. */
  host_fast = TKF_STRONG;
  go_page(bv, 0);
  tick_ms += 1000;
  kf_turn(bv, TB_KEY_NEXT, 1, KF_FAST); CHECK(t->page == 1);
  kf_turn(bv, TB_KEY_NEXT, 1, KF_FAST); CHECK(t->page == 1);
  kf_turn(bv, TB_KEY_NEXT, 1, KF_FAST); CHECK(t->page == 2);

  /* The schedule list, 64 events, four rows shown: 61 positions. */
  static const uint8_t rows[TKF_LEVELS][5] = {{2, 2, 3, 3, 4}, {2, 2, 4, 6, 8}, {2, 2, 4, 7, 10}};   /* the first two steps keep the lock */
  for (unsigned level = 0; level < TKF_LEVELS; level++) {
    host_fast = level;
    CHECK(click() && key(bv, TB_KEY_NEXT) && click() && t->list == 1);
    tick_ms += 1000;
    for (unsigned i = 0; i < 5; i++) { kf_turn(bv, TB_KEY_NEXT, 1, KF_FAST); CHECK(t->list == rows[level][i]); }
    kf_turn(bv, TB_KEY_NEXT, 130, KF_FAST);
    CHECK(t->list == 61);                       /* the last full view, never past it */
    kf_turn(bv, TB_KEY_PREV, 1, KF_SLOW);
    CHECK(t->list == 60);
    kf_turn(bv, TB_KEY_PREV, 130, KF_FAST);
    CHECK(t->list == 1);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->list && board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE);
  }

  host_fast = TKF_OFF;
  sample_data(false, false);
  host_rec = NULL; host_serial++;
  run_timer(t->timer);
  m8_hook_board_show(bv);
  go_page(bv, page0);
  CHECK(t->page == page0 && t->layer == 0 && !t->list && t->sel_level == TB_LV_PAGE);
}
