/* ---- stage 4 combined (board6: stage 4b with stage 4c replayed on it, BUILD-STAGE4.md C6), at module level. Included by
 * board_v2_test.c after board_v2_test_4b.inc and board_v2_test_4c.inc (their helpers: key, label_in, text_obj, log_has,
 * back_to_board, probe_run, c4_use, c4_default, slot2, c4_weather, c4_render). stage4m() runs after stage4c() and leaves the
 * board on Main with the built-in record, as stage 4c left it.
 *   C6.1  the click rule on the automatic Main asks tb_auto_stops: with a drawn slot stop the click selects it;
 *   C6.2  selection from rectangles (tb_rect_groups) in the header's mode: column, row, item; the last stop in the status row;
 *         the date and the left chips hidden while Main is in selection; an open from a stop; 4a difference 9;
 *   C6.3  stage 4b's block kinds drawn in Main's slots, their stops, and their upkeep (data, battery, day, next event);
 *   C6.4  stage 4b's weather block reads stage 4c's weather copy. ---- */

/* The caret of a tile drawn in rectangle r. */
static bool m4_tile_caret(TBRect r) { TBRect k = tb_tile_shape(r).caret; return full_box_at(k.x, k.y, k.w, k.h); }
/* A label whose text is s and which sits left of the pager (a hidden chip leaves none with text). */
static int m4_left_labels(void) {
  int n = 0;
  for (uint16_t i = 0; i < view()->n; i++) {
    Obj *o = view()->kids[i];
    if (o->kind == K_LABEL && o->y < 40 && o->x < 190 && o->text[0]) n++;   /* left of the pager zone (x 190..350) */
  }
  return n;
}

static void stage4m(uint8_t *bv, uint8_t *vm, const char *dir)
{
  (void)vm;
  uint8_t r[12];
  int blocks0 = heap_blocks, timers0 = live_timers, fonts0 = live_fonts;
  c4_default();
  sample_data(false, true);
  (void)m8_hook_board_apply(r, vm, 0, 0, 2);

  /* C6.1: no slot stop: the click is rule 3 (stock's app list), as in 4b and 4c. */
  {
    int sc = set_state_calls;
    CHECK(!click() && set_state_calls == sc + 1 && t->sel_level == TB_LV_PAGE && !t->stop);
    vm_state(0); m8_hook_board_show(bv);
  }

  /* C6.1, C6.2 column mode (the default): four tiles in Upper are four groups of one, then the last stop. */
  {
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c,
           slot2(TB_SLOT_UPPER, TB_SLOT_TILE_ROW, TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_FOCUS, TB_APP_NAVIGATE, 0, 0, 0, 0, 0, 0));
    TBRect tile[4];
    CHECK(tb_ml_tiles((TBRect){40, 62, 460, 66}, 4, tile));
    CHECK(text_obj("Fri 4 Dec") && !text_obj("Apps") && full_boxes() == 0);
    int sc = set_state_calls, oc = open_calls;
    CHECK(click() && t->sel_level == TB_LV_GROUP && t->sel_group == 0 && !t->stop && set_state_calls == sc && open_calls == oc);
    CHECK(!text_obj("Fri 4 Dec") && label_in(TB_ICON_APPS_U8, 40, 18, 24, TIO_LENS_MID) && label_in("Apps", 70, 18, 150, TIO_LENS_MID));
    CHECK(m4_tile_caret(tile[0]) && full_boxes() == 1);   /* a group of one: its caret */
    CHECK(icon_color(TB_ICON_CAPTIONS_U8) == TIO_LENS_MID);   /* the other stops dim */
    c4_render(dir, "m4-col-sel-en");
    CHECK(key(bv, TB_KEY_NEXT) && t->sel_group == 1 && m4_tile_caret(tile[1]));
    CHECK(key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && t->sel_group == 3 && m4_tile_caret(tile[3]));
    CHECK(key(bv, TB_KEY_NEXT) && t->stop && t->sel_level == TB_LV_PAGE);
    CHECK(label_in("Apps", 70, 18, 150, TIO_LENS_FULL) && full_box_at(70, 44, 24, 3) && full_boxes() == 1);
    CHECK(icon_color(TB_ICON_MIC_U8) == TIO_LENS_MID && icon_color(TB_ICON_NAVIGATE_U8) == TIO_LENS_MID);   /* all dim */
    c4_render(dir, "m4-col-last-en");
    CHECK(key(bv, TB_KEY_PREV) && !t->stop && t->sel_group == 3);
    CHECK(key(bv, TB_KEY_NEXT) && t->stop && key(bv, TB_KEY_NEXT) && !t->stop && t->sel_level == TB_LV_PAGE && !text_obj("Apps") &&
          text_obj("Fri 4 Dec"));
    /* The hold in a selection: back to the page level. */
    CHECK(click() && t->sel_level == TB_LV_GROUP && board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE);
    /* The last stop's click: rule 3 through the board's own setState (no second layer); the return is at the page level. */
    CHECK(click() && key(bv, TB_KEY_PREV) && t->sel_level == TB_LV_PAGE && !t->stop);   /* back from the first group */
    CHECK(click() && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && t->stop);
    log_clear();
    sc = set_state_calls;
    (void)click();
    CHECK(set_state_calls == sc + 1 && last_state == 1 && t->opened && log_has("launch kind=3 app=13"));
    back_to_board(bv);
    CHECK(!t->stop && t->sel_level == TB_LV_PAGE && t->page == 0);
    /* A stop's click opens its target (Recorder), with the watch: a click on Main is then consumed (4a difference 9). */
    oc = open_calls;
    CHECK(click() && click() && open_calls == oc + 1 && t->launch_ms);
    log_clear();
    CHECK(click() && open_calls == oc + 1 && log_has("launch busy app=main"));
    top_app = "com.rayneo.liteos.recorder"; probe_run(20);
    back_to_board(bv);
    CHECK(t->sel_level == TB_LV_PAGE && !t->launch_ms);
  }

  /* C6.2 row mode (header bits 2): the four tiles are one group of four: the bar at x 30, then the items. */
  {
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c | TB_SEL_ROW,
           slot2(TB_SLOT_UPPER, TB_SLOT_TILE_ROW, TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_FOCUS, TB_APP_NAVIGATE, 0, 0, 0, 0, 0, 0));
    TBRect tile[4];
    CHECK(tb_ml_tiles((TBRect){40, 62, 460, 66}, 4, tile));
    TBRect bar = tb_row_bar(tile[0]);
    CHECK(click() && t->sel_level == TB_LV_GROUP && full_box_at(bar.x, bar.y, bar.w, bar.h) && full_boxes() == 1);
    CHECK(icon_color(TB_ICON_MIC_U8) == TIO_LENS_HIGH && icon_color(TB_ICON_NAVIGATE_U8) == TIO_LENS_HIGH);   /* the group */
    c4_render(dir, "m4-row-group-en");
    CHECK(click() && t->sel_level == TB_LV_ITEM && t->sel_item == 0 && m4_tile_caret(tile[0]));
    CHECK(key(bv, TB_KEY_NEXT) && t->sel_item == 1 && m4_tile_caret(tile[1]));
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_GROUP);   /* back one level: the group */
    CHECK(key(bv, TB_KEY_NEXT) && t->stop);   /* one group, then the last stop */
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->stop && t->sel_level == TB_LV_PAGE);
  }

  /* C6.2 item mode (header bits 3) and the column groups of a top band: a to-do list in the left half and four tiles 2 x 2 in
   * the right half. Column mode: "0|13|24" (C9.14); item mode: five groups in reading order. The to-do list is a stop
   * (TB_APP_TODO): its caret under its label. */
  {
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_S, TB_POS_TOP, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0,
                 TB_SLOT_RIGHT_HALF, TB_SLOT_TILE_ROW, TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_FOCUS, TB_APP_NAVIGATE));
    CHECK(click() && t->sel_group == 0 && full_box_at(40, 62 + TB_LIST_TITLE_DY + TB_TEXT_H, TB_CARET_W, TB_CARET_H));
    CHECK(key(bv, TB_KEY_NEXT) && t->sel_group == 1 && full_boxes() == 1);   /* a column of two: its bar */
    TBRect bar = tb_column_bar((TBRect){276, 62, 106, 65});
    CHECK(full_box_at(bar.x, bar.y, bar.w, bar.h));
    CHECK(click() && t->sel_level == TB_LV_ITEM && m4_tile_caret((TBRect){276, 62, 106, 65}));
    CHECK(key(bv, TB_KEY_NEXT) && t->sel_item == 1 && m4_tile_caret((TBRect){276, 139, 106, 65}));
    CHECK(board_key_event(bv, TB_KEY_HOLD) && board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE);
    c4_render(dir, "m4-top-lists-en");
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_S, TB_POS_TOP, TB_FMT_NO_DATE, 0x0c | TB_SEL_ITEM,
           slot2(TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0,
                 TB_SLOT_RIGHT_HALF, TB_SLOT_TILE_ROW, TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_FOCUS, TB_APP_NAVIGATE));
    CHECK(click() && t->sel_group == 0);
    CHECK(key(bv, TB_KEY_NEXT) && t->sel_group == 1 && m4_tile_caret((TBRect){276, 62, 106, 65}));
    CHECK(key(bv, TB_KEY_NEXT) && t->sel_group == 2 && m4_tile_caret((TBRect){394, 62, 106, 65}));
    CHECK(key(bv, TB_KEY_NEXT) && key(bv, TB_KEY_NEXT) && t->sel_group == 4 && key(bv, TB_KEY_NEXT) && t->stop);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->stop);
  }

  /* C6.2: the date in the status row and every chip left of the pager are hidden while Main is in selection; the chips do
   * not move, the right ones stay, and the walk still finds its objects (a live change walks, a timer counts). */
  {
    host_live.phone = false;   /* the link-lost chip */
    c4_weather("Shanghai", 18, 101, 7);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    c4_use((uint16_t)(c4_m1 | TB_ITEM_WEATHER), 15, TB_STYLE_PIXEL, TB_SIZE_S, TB_POS_TOP, 0, 0x0c,
           slot2(TB_SLOT_LEFT_HALF, TB_SLOT_TILE_ROW, TB_APP_RECORDER, 0, 0, 0, 0, 0, 0, 0, 0, 0));
    int left = m4_left_labels();
    CHECK(left >= 2 && text_obj("Fri 4 Dec"));   /* the date and at least one chip at the left */
    Obj *right = text_obj(TB_ICON_LINK_LOST_U8);
    int rx = right ? right->x : -1;
    c4_render(dir, "m4-chips-en");
    CHECK(click() && t->sel_level == TB_LV_GROUP);
    CHECK(!text_obj("Fri 4 Dec") && m4_left_labels() == 2 && text_obj("Apps"));   /* the last stop's icon and name only */
    right = text_obj(TB_ICON_LINK_LOST_U8);
    CHECK(!right || right->x == rx);
    c4_render(dir, "m4-chips-sel-en");
    void *root = t->root;
    host_live.pomodoro = true; host_live.pomodoro_ms = 600000u; c4_tick();   /* a new chip: Main is rebuilt, the selection kept */
    CHECK(t->sel_level == TB_LV_GROUP && !text_obj("Fri 4 Dec") && m4_left_labels() == 2 && t->root != root);
    host_live.pomodoro_ms -= 1000u; c4_tick();
    CHECK(t->sel_level == TB_LV_GROUP && m4_left_labels() == 2);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE && text_obj("Fri 4 Dec") && m4_left_labels() >= left);
    host_live = (TSLive){.phone = true};
    c4_weather("", 0, 0, 8);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    snap_wx = 0; snap_wx_gen = 0;
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
  }

  /* C6.2: a timer chip at the left (top band S clock: the right budget is 78 px, the chip 88 px; no date; both halves filled,
   * so no line row) is hidden in selection: the running second never writes into it, and it shows again on leaving. */
  {
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_S, TB_POS_TOP, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_HALF, TB_SLOT_TILE_ROW, TB_APP_RECORDER, 0, 0, 0, TB_SLOT_RIGHT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0));
    host_live.pomodoro = true; host_live.pomodoro_ms = 600000u; c4_tick();
    Obj *tm = text_obj("10:00");
    CHECK(tm && tm->x < 190 && (t->live_set & TB_ML_CHIP_BIT(TB_CH_TIMER)));
    /* board6(7): its exact place, packed left from x 40 (no date): the icon at (40, 20), the time 4 px after it at (68, 18). */
    CHECK(label_at(TB_ICON_FOCUS_U8, 40, 20, TIO_LENS_HIGH) && label_at("10:00", 40 + TB_ICON_PX + TB_CHIP_ICON_GAP, 18, TIO_LENS_HIGH));
    c4_render(dir, "m4-timer-left-en");
    CHECK(click() && t->sel_level == TB_LV_GROUP && !text_obj("10:00") && text_obj("Apps"));
    c4_render(dir, "m4-timer-left-sel-en");   /* board6(7): the selected state, the chip hidden */
    host_live.pomodoro_ms -= 1000u; c4_tick();
    CHECK(t->sel_level == TB_LV_GROUP && !text_obj("09:59") && !text_obj("10:00"));
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE && text_obj("09:59"));
    host_live.pomodoro_ms -= 1000u; c4_tick();
    CHECK(text_obj("09:58"));
    host_live = (TSLive){.phone = true};
    c4_tick();
  }

  /* board6(7), C6.2: a timer chip at the right while Main is in selection (the clock hidden, both halves filled, no date:
   * stage 4c's timer-over-full-slots case, whose two lists are stops with 4b merged): the chip is not hidden, stays at the
   * icon (412, 20) and the time (440, 18), counts each second with one label set, and nothing is rebuilt. */
  {
    c4_use((uint16_t)(c4_m1 | TB_ITEM_CLOCK_HIDDEN), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_TOP, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0, TB_SLOT_RIGHT_HALF, TB_BLK_SCHED_LIST, 0, 0, 0, 0));
    host_live.pomodoro = true; host_live.pomodoro_ms = 600000u; c4_tick();
    CHECK((t->live_set & TB_ML_CHIP_BIT(TB_CH_TIMER)) && label_at(TB_ICON_FOCUS_U8, 412, 20, TIO_LENS_HIGH) &&
          label_at("10:00", 440, 18, TIO_LENS_HIGH));
    CHECK(click() && t->sel_level == TB_LV_GROUP && t->sel_group == 0 && text_obj("Apps"));
    CHECK(label_at(TB_ICON_FOCUS_U8, 412, 20, TIO_LENS_HIGH) && label_at("10:00", 440, 18, TIO_LENS_HIGH));
    c4_render(dir, "m4-timer-right-sel-en");
    void *root = t->root;
    int s0 = sets_total(view());
    host_live.pomodoro_ms -= 1000u; c4_tick();
    CHECK(t->sel_level == TB_LV_GROUP && t->root == root && label_at("09:59", 440, 18, TIO_LENS_HIGH) && sets_total(view()) == s0 + 1);
    CHECK(key(bv, TB_KEY_NEXT) && t->sel_group == 1 && label_at(TB_ICON_FOCUS_U8, 412, 20, TIO_LENS_HIGH) && text_obj("09:59"));
    host_live.pomodoro_ms -= 1000u; c4_tick();
    CHECK(t->sel_group == 1 && label_at("09:58", 440, 18, TIO_LENS_HIGH));
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE && label_at("09:58", 440, 18, TIO_LENS_HIGH));
    host_live = (TSLive){.phone = true};
    c4_tick();
  }

  /* C6.2: the route rule hides the slot blocks: the selection is dropped at the build and the click is rule 3 again. */
  {
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c | TB_FLAG_ROUTE,
           slot2(TB_SLOT_UPPER, TB_SLOT_TILE_ROW, TB_APP_RECORDER, TB_APP_CAPTIONS, 0, 0, 0, 0, 0, 0, 0, 0));
    CHECK(click() && t->sel_level == TB_LV_GROUP);
    host_live.nav_active = true; host_live.nav_turn = true; host_live.nav_turn_m = 300; c4_tick();
    CHECK(t->sel_level == TB_LV_PAGE && !text_obj("Recorder"));
    int sc = set_state_calls;
    CHECK(!click() && set_state_calls == sc + 1);
    vm_state(0); m8_hook_board_show(bv);
    host_live = (TSLive){.phone = true};
    c4_tick();
  }

  /* C6.3: stage 4b's kinds in Main's slots: the top to-do and the next event are stops; the date and the battery are not.
   * Centre clock, Left of clock: top to-do; Right of clock: next event; Top row and Bottom row: date, battery. */
  {
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_M, TB_POS_CENTRE, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_OF, TB_BLK_TODO1, 0, 0, 0, 0, TB_SLOT_RIGHT_OF, TB_BLK_EVENT, 0, 0, 0, 0));
    CHECK(text_obj("Prepare slides for Monday's review") && text_obj("14:30"));
    c4_render(dir, "m4-blocks-en");
    CHECK(click() && t->sel_group == 0 && key(bv, TB_KEY_NEXT) && t->sel_group == 1 && key(bv, TB_KEY_NEXT) && t->stop);
    CHECK(key(bv, TB_KEY_PREV) && t->sel_group == 1);
    /* The next event opens the schedule's own list (B7); its hold goes back to Main with the block still selected. */
    CHECK(click() && t->list == 1 && text_obj("Schedule 3"));
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->list && t->page == 0 && t->sel_level == TB_LV_GROUP && t->sel_group == 1);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE);
    /* A data change rebuilds Main for a drawn data slot block (never walked). */
    void *root = t->root;
    static const char *const td2[2] = {"Water the plants", "Call the bank"};
    make_todos(1000, 4000, td2, 2);
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && t->root != root && text_obj("Water the plants"));
    sample_data(false, true);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    /* The date and the battery: no stops (the click is rule 3); the battery's level and the day rebuild Main (slot_sig). */
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_M, TB_POS_CENTRE, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_OF, TB_BLK_DATE, 0, 0, 0, 0, TB_SLOT_RIGHT_OF, TB_BLK_BATTERY, 0, 0, 0, 0));
    CHECK(text_obj("80%") && (text_obj("Fri 4 Dec") || text_obj("4 Dec")));
    c4_render(dir, "m4-date-batt-en");
    root = t->root;
    c4_tick();
    CHECK(t->root == root);   /* nothing changed: no rebuild */
    batt_value = 64; c4_tick();
    CHECK(t->root != root && text_obj("64%"));
    batt_value = 80; c4_tick();
    int sc = set_state_calls;
    CHECK(!click() && set_state_calls == sc + 1);
    vm_state(0); m8_hook_board_show(bv);
    /* A count block draws its bell and "--"; a weather block "--" with no weather (C6.4 below). */
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_M, TB_POS_CENTRE, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_OF, TB_BLK_COUNT, 0, 0, 0, 0, TB_SLOT_RIGHT_OF, TB_BLK_WEATHER, 0, 0, 0, 0));
    CHECK(text_obj(TB_ICON_BELL_U8) && c4_count(view(), "--") == 2);
  }

  /* C6.4: the weather block reads the weather copy: "--" without weather, the icon and "18°" with it, Fahrenheit by the
   * unit, and a clear back to "--"; the same two labels throughout (a side page walks it). */
  {
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_M, TB_POS_CENTRE, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_OF, TB_BLK_WEATHER, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0));
    int n0 = view()->n;
    CHECK(text_obj("--") && !text_obj("18\xc2\xb0"));
    c4_weather("Shanghai", 18, 101, 9);
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && text_obj("18\xc2\xb0") && text_obj(tb_wx_icon(101)) && view()->n == n0);
    c4_render(dir, "m4-weather-block-en");
    host_unit = 2;
    c4_weather("Shanghai", 18, 101, 10);
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && text_obj("64\xc2\xb0"));
    host_unit = 1;
    c4_weather("", 0, 0, 11);   /* stage 4c's clear */
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && text_obj("--") && !text_obj("64\xc2\xb0") && view()->n == n0);
    snap_wx = 0; snap_wx_gen = 0;
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    /* Directly, as a side page draws it, both forms have two labels. */
    TBCtx x;
    context(t, &x);
    TBBlock b = {TB_BLK_WEATHER, 0, 0, 1, 1, 0};
    TBRect rr = {276, 62, 224, 66};
    TBData *wd = calloc(1, sizeof *wd);
    for (int have = 0; have < 2; have++) {
      wd->wx_have = (uint8_t)have; wd->wx_temp = -3; wd->wx_icon = 302; wd->wx_unit = 1;
      Obj *scratch = new_obj(NULL, K_BOX);
      TBCur c = scratch_cur(scratch);
      tb_block_draw(&c, &b, &rr, wd, &x, TB_ST_REST);
      CHECK(c.ok && scratch->n == 2 && (have ? !strcmp(scratch->kids[1]->text, "-3\xc2\xb0") : !strcmp(scratch->kids[1]->text, "--")));
      scratch_done(scratch);
    }
    free(wd);
  }

  /* 4c L-Q2 (board6(2)): with the weather item on and no weather frame ever sent, stock's weather is its reset (place "",
   * temperature 0, icon -1) and stock's has_data is 0: no weather chip and no "0°" on Main, "--" in a weather block. A real
   * frame then shows it; stock's reset again (an error push) hides it. */
  {
    c4_weather("", 0, -1, 0);
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && !t->data->wx_have);
    c4_use((uint16_t)(c4_m1 | TB_ITEM_WEATHER), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL);
    CHECK(!(t->live_set & TB_ML_CHIP_BIT(TB_CH_WEATHER)) && !text_obj("0\xc2\xb0") && !text_obj(tb_wx_icon(-1)));
    c4_render(dir, "m4-weather-none-en");
    c4_weather("Shanghai", 18, 101, 1);
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && t->data->wx_have && (t->live_set & TB_ML_CHIP_BIT(TB_CH_WEATHER)) &&
          text_obj("18\xc2\xb0"));
    c4_weather("", 0, -1, 2);
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && !t->data->wx_have && !(t->live_set & TB_ML_CHIP_BIT(TB_CH_WEATHER)) &&
          !text_obj("18\xc2\xb0") && !text_obj("0\xc2\xb0"));
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_M, TB_POS_CENTRE, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_OF, TB_BLK_WEATHER, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0));
    CHECK(text_obj("--") && !text_obj("0\xc2\xb0"));
    snap_wx = 0; snap_wx_gen = 0;
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
  }

  /* Back to the built-in record, Left 1, as stage 4c left it. */
  host_live = (TSLive){.phone = true};
  now_value = local(2026, 12, 4, 13, 47) + 5;
  sample_data(false, false);
  s4_new(-1);
  m8_hook_board_show(bv);
  go_page(bv, -1);
  CHECK(t->page == -1 && t->sel_level == 0 && !t->stop && heap_blocks == blocks0 && live_timers == timers0 && live_fonts == fonts0);
  printf("stage 4 combined (board6): object pool at %d\n", npool);
}
