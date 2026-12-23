/* ---- stage 4c. Included by board_v2_test.c after stage 4a; stage4c() runs after stage4a() and leaves the
 * board as stage 4a left it (Left 1, the built-in record). The pure parts are in board_v2_mainlay_test.c. ---- */
#include "navigation-runtime-v1/nav_runtime.h"

static uint8_t c4_buf[2][TB_REC_MAX];
static unsigned c4_at;
static const uint16_t c4_m1 = TB_ITEMS_M1;
/* A record from the built-in one with Main's bytes changed (slots: two 6-byte slot records, or NULL), its CRC repaired and
 * checked; the getter's serial moves on and the tick lands the board on Main with it. */
static void c4_use(uint16_t items, unsigned soon, unsigned style, unsigned size, unsigned pos, unsigned fmt, unsigned flags,
                   const uint8_t *slots)
{
  size_t dn;
  const uint8_t *def = tb_strip_default(&dn);
  uint8_t *r = c4_buf[c4_at ^= 1u];
  memcpy(r, def, dn);
  r[TB_REC_FLAGS] = (uint8_t)flags;
  r[TB_REC_GENERATION] = (uint8_t)(60u + c4_at);
  r[TB_REC_MAIN_ITEMS] = (uint8_t)items; r[TB_REC_MAIN_ITEMS + 1] = (uint8_t)(items >> 8);
  r[TB_REC_MAIN_SOON] = (uint8_t)soon;
  r[TB_REC_MAIN_CLOCK] = (uint8_t)style; r[TB_REC_MAIN_CLOCK_SIZE] = (uint8_t)size;
  r[TB_REC_MAIN_CLOCK + 2] = (uint8_t)pos; r[TB_REC_MAIN_CLOCK + 3] = (uint8_t)fmt;
  memset(r + TB_REC_MAIN_SLOTS, 0, 2 * TB_REC_SLOT_BYTES);
  if (slots) memcpy(r + TB_REC_MAIN_SLOTS, slots, 2 * TB_REC_SLOT_BYTES);
  s4_fix(r, dn);
  size_t off = 0;
  unsigned ck = tb_record_check(r, dn, TB_TEST_STRIP ? TB_CHECK_BUILTIN : 0u, &off);   /* the test strip's test-only apps */
  if (ck != TB_CHK_OK) printf("  c4 record refused: %u at %zu\n", ck, off);
  CHECK(ck == TB_CHK_OK);
  host_rec = r; host_rec_len = dn; host_serial++;
  run_timer(t->timer);
  CHECK(t->page == 0 && t->serial == host_serial && t->root);
}
static void c4_default(void) { c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL); }
static void c4_tick(void) { run_timer(t->timer); }
static uint8_t c4_frame[TB_H][TB_W];
static double c4_peak;
static char c4_peak_name[48];
static int c4_not_clock;
/* A render of the page: under 0.45 (C9.8); with a clock, where the peak is (the design's expectation: the clock). */
static void c4_render(const char *dir, const char *name)
{
  double p = render(view(), dir, name);
  LBMetrics m;
  lb_metrics(&frame[0][0], TB_W, TB_H, &m);
  CHECK(p <= 0.45);
  if (p > c4_peak) { c4_peak = p; snprintf(c4_peak_name, sizeof c4_peak_name, "%s", name); }
  if (t->clocks && t->clocks->main_set) {
    Obj *c = (Obj *)t->clock;
    for (unsigned i = 0; !c && i < t->clocks->n; i++) if (t->clocks->clk[i].buf) c = (Obj *)t->clocks->clk[i].obj[0];   /* a face */
    bool in = c && m.peak_x >= c->x && m.peak_x < c->x + c->w && m.peak_y >= c->y && m.peak_y < c->y + c->h;
    if (!in) { c4_not_clock++; printf("  %s: peak at (%d, %d), not in the clock label\n", name, m.peak_x, m.peak_y); }
  }
}
static int c4_count(Obj *o, const char *s)
{
  int n = o->alive && o->kind == K_LABEL && !strcmp(o->text, s);
  for (uint16_t i = 0; i < o->n; i++) n += c4_count(o->kids[i], s);
  return n;
}
static int alive_objs(void) { int n = 0; for (int i = 0; i < npool; i++) n += pool[i].alive; return n; }
static uint8_t c4_slots[12];
static const uint8_t *slot2(unsigned id0, unsigned k0, unsigned a0, unsigned b0, unsigned c0, unsigned d0,
                            unsigned id1, unsigned k1, unsigned a1, unsigned b1, unsigned c1, unsigned d1)
{
  uint8_t s[12] = {(uint8_t)id0, (uint8_t)k0, (uint8_t)a0, (uint8_t)b0, (uint8_t)c0, (uint8_t)d0,
                   (uint8_t)id1, (uint8_t)k1, (uint8_t)a1, (uint8_t)b1, (uint8_t)c1, (uint8_t)d1};
  memcpy(c4_slots, s, sizeof s);
  return c4_slots;
}
static uint32_t snap_wx_at;
static void c4_weather(const char *place, int32_t temp, int32_t icon, uint32_t gen)
{
  snap_wx_at = 30000;
  memset(arena + snap_wx_at, 0, 0x20);
  put_str(snap_wx_at + TB_STOCK_WX_PLACE, place);
  put32(snap_wx_at + TB_STOCK_WX_TEMP, (uint32_t)temp);
  put32(snap_wx_at + TB_STOCK_WX_ICON, (uint32_t)icon);
  snap_wx = snap_wx_at; snap_wx_gen = gen;
}

static void stage4c(uint8_t *bv, uint8_t *vm, const char *dir)
{
  s2_vm = vm;
  vm_state(0);
  top_app = "com.rayneo.liteos.launcher";
  int timers0 = live_timers, blocks0 = heap_blocks, fonts0 = live_fonts;
  printf("stage 4c: object pool at %d\n", npool);
  /* The turn icons follow nav_runtime.h's TNIcon order (tb_main.c turn_icon). */
  CHECK(!strcmp(turn_icon(TN_UNKNOWN), TB_ICON_NAVIGATE_U8) && !strcmp(turn_icon(TN_LEFT), TB_ICON_TURN_LEFT_U8) &&
        !strcmp(turn_icon(TN_SHARP_RIGHT), TB_ICON_SHARP_RIGHT_U8) && !strcmp(turn_icon(TN_ARRIVE), TB_ICON_ARRIVE_U8) &&
        !strcmp(turn_icon(TN_ICON_COUNT), TB_ICON_NAVIGATE_U8));
  /* Main with the design's data, 13:47:05 (Design review at 14:30: 43 minutes ahead, no countdown). */
  now_value = local(2026, 12, 4, 13, 47) + 5;
  sample_data(false, true);
  host_live = (TSLive){.phone = true};
  host_recorder = 0; host_unit = 1;
  t->page = 0; m8_hook_board_show(bv);
  CHECK(t->page == 0 && t->root && t->data);

  /* The default record (items M1), while nothing live is relevant, draws the same
   * render as a record with only the date, battery, event and to-do items. */
  {
    CHECK(tb_strip_items(strip_get()) == TB_ITEMS_M1 && view()->n == 18);
    CHECK(label_at("Fri 4 Dec", 40, 18, TIO_LENS_MID) && label_at("80%", 464, 18, TIO_LENS_MID) &&
          label_at("Prepare slides for Monday's review", 60, 62, TIO_LENS_HIGH) && label_at("14:30", 40, 100, TIO_LENS_MID) &&
          label_at("Design review", 112, 100, TIO_LENS_HIGH) && label_at("13:47", 183, 144, TIO_LENS_HIGH));
    c4_render(dir, "c4-m1-default-en");
    memcpy(c4_frame, frame, sizeof frame);
    c4_use(TB_ITEM_DATE | TB_ITEM_BATTERY | TB_ITEM_EVENT | TB_ITEM_TODO, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL);
    (void)render(view(), NULL, "c4-stage3-items");
    CHECK(!memcmp(c4_frame, frame, sizeof frame) && view()->n == 18);
    c4_default();
    (void)render(view(), NULL, "c4-m1-again");
    CHECK(!memcmp(c4_frame, frame, sizeof frame));
    int s0 = sets_total(view()), calls = host_recorder_calls;
    for (int i = 0; i < 5; i++) { now_value += 1; c4_tick(); }
    CHECK(sets_total(view()) == s0 && host_recorder_calls == calls + 5 && host_units_calls == 0);   /* recording on: once a second */
    /* At most once a second, also when the tick comes more often (TB_SCREEN_OFF_FAST: 250 ms). */
    calls = host_recorder_calls;
    for (int i = 0; i < 4; i++) c4_tick();
    CHECK(host_recorder_calls == calls);
    now_value += 1; c4_tick(); c4_tick();
    CHECK(host_recorder_calls == calls + 1);
    /* C4: a build never calls the recorder (it uses the tick's last reading). */
    calls = host_recorder_calls;
    m8_hook_board_show(bv);
    CHECK(host_recorder_calls == calls && t->page == 0 && view()->n == 18);
    /* TMG23 R6: no recorder lookup while the screen is off; the first tick after the wake reads it again. */
    screen_on = false;
    calls = host_recorder_calls;
    for (int i = 0; i < 30; i++) { now_value += 1; c4_tick(); }
    CHECK(host_recorder_calls == calls);
    screen_on = true;
    now_value += 1; c4_tick(); now_value += 1; c4_tick();
    CHECK(host_recorder_calls >= calls + 1 && t->page == 0);
    /* TMG23 R6 (full fix): no registry, no RecorderService node, and a node whose state store is NULL each read as "not
     * recording" (the chip off), with no fault; the registry back gives the real state again. */
    host_recorder = 1;
    for (int k = 0; k < 3; k++) {
      host_registry_absent = k == 0; host_service_absent = k == 1; host_store_null = k == 2;
      now_value += 1; c4_tick();
      CHECK(!find_text(view(), TB_ICON_MIC_U8));
    }
    host_registry_absent = host_service_absent = host_store_null = false;
    now_value += 1; c4_tick();
    CHECK(find_text(view(), TB_ICON_MIC_U8));
    host_recorder = 0; now_value += 1; c4_tick();
  }

  /* C9.11: the overrides; C9.7: link lost. */
  {
    host_live.phone = false; c4_tick();
    CHECK(label_at(TB_ICON_LINK_LOST_U8, 398, 20, TIO_LENS_HIGH) && label_at("80%", 464, 18, TIO_LENS_MID));
    c4_render(dir, "c4-link-lost-en");
    c4_use((uint16_t)(c4_m1 & ~TB_ITEM_LINK), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL);
    CHECK(label_at(TB_ICON_LINK_LOST_U8, 398, 20, TIO_LENS_HIGH));          /* its switch off: still shown */
    c4_use((uint16_t)(c4_m1 & ~(TB_ITEM_LINK | TB_ITEM_BATTERY)), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL);
    CHECK(!find_text(view(), "80%") && label_at(TB_ICON_LINK_LOST_U8, 476, 20, TIO_LENS_HIGH));
    batt_value = 20; c4_tick();                                             /* 20 %: the battery chip with its switch off */
    CHECK(label_at("20%", 464, 18, TIO_LENS_HIGH) && label_at(TB_ICON_LINK_LOST_U8, 398, 20, TIO_LENS_HIGH));
    batt_value = 21; c4_tick();
    CHECK(!find_text(view(), "21%") && label_at(TB_ICON_LINK_LOST_U8, 476, 20, TIO_LENS_HIGH));
    batt_value = 80; host_live.phone = true; c4_tick();
    CHECK(!find_text(view(), TB_ICON_LINK_LOST_U8) && !find_text(view(), "80%"));
    c4_default();
    CHECK(view()->n == 18 && !find_text(view(), TB_ICON_LINK_LOST_U8));
  }

  /* C9.7: the recorder: 0, 1, 2, 3 and 255; called only while its item is on. */
  {
    static const int v[5] = {0, 1, 2, 3, 255};
    for (int i = 0; i < 5; i++) {
      host_recorder = v[i]; now_value += 1; c4_tick();
      bool on = v[i] == 1 || v[i] == 2;
      CHECK(on == (find_text(view(), TB_ICON_MIC_U8) != NULL));
      if (on) CHECK(label_at(TB_ICON_MIC_U8, 398, 20, TIO_LENS_HIGH));
    }
    host_recorder = 1; now_value += 1; c4_tick(); CHECK(find_text(view(), TB_ICON_MIC_U8));
    /* The chip stays through a build, which reads the tick's last reading (the tail's live_set), not the recorder. */
    m8_hook_board_show(bv); CHECK(label_at(TB_ICON_MIC_U8, 398, 20, TIO_LENS_HIGH));
    c4_use((uint16_t)(c4_m1 & ~TB_ITEM_REC), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL);
    int calls = host_recorder_calls;
    for (int i = 0; i < 3; i++) c4_tick();
    CHECK(host_recorder_calls == calls && !find_text(view(), TB_ICON_MIC_U8));
    host_recorder = 0;
    c4_default();
  }

  /* C9.7: the focus timer: the line appears, one label a second and nothing else, pause and resume change the level. */
  {
    host_live.pomodoro = true; host_live.pomodoro_ms = 18u * 60000u + 24000u; c4_tick();
    CHECK(label_at(TB_ICON_FOCUS_U8, 40, 102, TIO_LENS_FULL) && label_at("18:24", 72, 100, TIO_LENS_FULL) &&
          label_at("Focus", 144, 100, TIO_LENS_FULL));
    CHECK(label_at("14:30", 40, 62, TIO_LENS_MID) && box_at(kid(t->dyn + 3), 280, 74, 4, 4, TIO_LENS_MID));   /* split row 0 */
    CHECK(t->timer_child != TB_TIMER_CHILD_NONE && kid(t->timer_child) == find_text(view(), "18:24"));
    c4_render(dir, "c4-timer-en");
    for (int i = 0; i < 3; i++) {
      int s0 = sets_total(view()), objs = npool;
      host_live.pomodoro_ms -= 1000u; now_value += 1; c4_tick();
      CHECK(sets_total(view()) == s0 + 1 && npool == objs);
    }
    CHECK(label_at("18:21", 72, 100, TIO_LENS_FULL));
    int objs = npool;
    host_live.pomodoro_paused = true; c4_tick();
    CHECK(label_at("18:21", 72, 100, TIO_LENS_HIGH) && label_at("Focus", 144, 100, TIO_LENS_HIGH) &&
          label_at(TB_ICON_FOCUS_U8, 40, 102, TIO_LENS_HIGH) && npool == objs);
    int s0 = sets_total(view());
    now_value += 1; c4_tick(); now_value += 1; c4_tick();
    CHECK(sets_total(view()) == s0);                                         /* paused: the time stands still */
    c4_render(dir, "c4-timer-paused-en");
    host_live.pomodoro_paused = false; host_live.pomodoro_ms -= 1000u; c4_tick();
    CHECK(label_at("18:20", 72, 100, TIO_LENS_FULL) && label_at("Focus", 144, 100, TIO_LENS_FULL) && npool == objs);
    /* A partial page is never walked, so with the timer running it is rebuilt (the time does not stand still). */
    void *root = t->root;
    t->dyn = TB_DYN_PARTIAL;
    host_live.pomodoro_ms -= 1000u; now_value += 1; c4_tick();
    CHECK(t->root != root && t->dyn != TB_DYN_PARTIAL && label_at("18:19", 72, 100, TIO_LENS_FULL));
    /* TMG23: the same rebuild with every label failing (the heap out): each tick (40, at the 250 ms rate of
     * TB_SCREEN_OFF_FAST or the 1 s default alike) rebuilds a partial page, and event 162 result 5 is logged once, not once a
     * tick. The time and the timer are put back, and one tick with labels rebuilds the whole page. */
    {
      int64_t now0 = now_value; uint32_t pm0 = host_live.pomodoro_ms;
      host_logged = 0; int e5 = ev_count[2][5], rebuilt = 0;
      fail_label = 1;
      t->dyn = TB_DYN_PARTIAL;   /* as above: the first tick rebuilds, and every rebuild without labels is partial again */
      for (int i = 0; i < 40; i++) { void *r0 = t->root; c4_tick(); if (t->root != r0) rebuilt++; }
      CHECK(t->dyn == TB_DYN_PARTIAL && rebuilt >= 39 && ev_count[2][5] == e5 + 1);
      printf("  tmg23 storm: dyn partial %d rebuilt %d lines %d\n", t->dyn == TB_DYN_PARTIAL, rebuilt, ev_count[2][5] - e5);
      fail_label = 0; now_value = now0; host_live.pomodoro_ms = pm0; c4_tick();
      CHECK(t->dyn != TB_DYN_PARTIAL && label_at("18:19", 72, 100, TIO_LENS_FULL));
    }
    host_live.pomodoro = false; c4_tick();
    CHECK(!find_text(view(), "18:19") && label_at("14:30", 40, 100, TIO_LENS_MID) && view()->n == 18 && t->timer_child == TB_TIMER_CHILD_NONE);
    /* Chinese: the word at high. */
    lang_code = "zh-CN"; sample_data(true, true);
    { uint8_t r[12]; (void)m8_hook_board_apply(r, vm, 0, 0, 2); }
    m8_hook_board_show(bv);
    host_live.pomodoro = true; host_live.pomodoro_ms = 5u * 60000u; c4_tick();
    CHECK(label_at("05:00", 72, 100, TIO_LENS_FULL) && label_at("\xe4\xb8\x93\xe6\xb3\xa8", 144, 100, TIO_LENS_HIGH));
    c4_render(dir, "c4-timer-zh");
    host_live.pomodoro = false;
    lang_code = "en-US"; sample_data(false, true);
    { uint8_t r[12]; (void)m8_hook_board_apply(r, vm, 0, 0, 2); }
    m8_hook_board_show(bv);
    CHECK(t->lang == TLG_EN && view()->n == 18);
  }

  /* C9.7: the next turn under the route rule (on in the built-in flags): the turn line and the clock alone; a new distance is
   * a walk; stale removes it. C9.15: the rule off, the turn takes its priority place. */
  {
    host_live.nav_turn = host_live.nav_active = true; host_live.nav_stale = false;
    host_live.nav_turn_m = 300; host_live.nav_icon = TN_LEFT; strcpy(host_live.nav_road, "Nanjing Rd");
    c4_tick();
    CHECK(label_at(TB_ICON_TURN_LEFT_U8, 40, 102, TIO_LENS_FULL) && label_at("300 m  Nanjing Rd", 72, 100, TIO_LENS_FULL));
    CHECK(!find_text(view(), "14:30") && !find_text(view(), "Prepare slides for Monday's review") && find_text(view(), "80%"));
    c4_render(dir, "c4-turn-route-en");
    int objs = npool;
    host_live.nav_turn_m = 250; c4_tick();
    CHECK(label_at("250 m  Nanjing Rd", 72, 100, TIO_LENS_FULL) && npool == objs);
    host_live.nav_turn_m = 1234; c4_tick();
    CHECK(label_at("1.2 km  Nanjing Rd", 72, 100, TIO_LENS_FULL) && npool == objs);
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x04, NULL);   /* route rule off */
    CHECK(label_at("1.2 km  Nanjing Rd", 72, 100, TIO_LENS_FULL) && label_at("14:30", 40, 62, TIO_LENS_MID) &&
          label_at("Design revi" TB_ELLIPSIS, 112, 62, TIO_LENS_HIGH) && box_at(kid(t->dyn + 3), 280, 74, 4, 4, TIO_LENS_MID));
    c4_render(dir, "c4-turn-shared-en");
    host_live.nav_stale = true; c4_tick();
    CHECK(!find_text(view(), "1.2 km  Nanjing Rd") && label_at("14:30", 40, 100, TIO_LENS_MID));
    host_live = (TSLive){.phone = true};
    c4_default();
  }

  /* C9.7: now playing (its item is not in M1): the lowest line, the row of the lowest priority split. It stays for as
   * long as the song plays, a new title changes in place, and it goes with one rebuild. */
  {
    c4_use((uint16_t)(c4_m1 | TB_ITEM_PLAY), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL);
    host_live.music_playing = true; host_live.music_title = "Blue in Green"; c4_tick();
    CHECK(label_at(TB_ICON_MUSIC_U8, 276, 64, TIO_LENS_MID) && label_at("Blue in Green", 308, 62, TIO_LENS_HIGH) &&
          label_at("14:30", 40, 100, TIO_LENS_MID) && box_at(kid(t->dyn), 44, 74, 4, 4, TIO_LENS_MID));
    c4_render(dir, "c4-music-en");
    /* The song comes from the iPhone itself, so it stays while the phone app's link is lost, beside that mark. */
    host_live.phone = false; c4_tick();
    CHECK(label_at(TB_ICON_LINK_LOST_U8, 398, 20, TIO_LENS_HIGH) && label_at(TB_ICON_MUSIC_U8, 276, 64, TIO_LENS_MID) &&
          label_at("Blue in Green", 308, 62, TIO_LENS_HIGH));
    host_live.phone = true; c4_tick();
    CHECK(!find_text(view(), TB_ICON_LINK_LOST_U8) && label_at("Blue in Green", 308, 62, TIO_LENS_HIGH));
    { void *root = t->root; int objs = npool, s0 = sets_total(view());
      for (int i = 0; i < 600; i++) { tick_ms += 1000; c4_tick(); }   /* ten minutes without a word from the iPhone */
      CHECK(label_at("Blue in Green", 308, 62, TIO_LENS_HIGH) && t->root == root && npool == objs && sets_total(view()) == s0);
      host_live.music_title = "So What"; c4_tick();
      CHECK(label_at("So What", 308, 62, TIO_LENS_HIGH) && !find_text(view(), "Blue in Green") && t->root == root && npool == objs);
      /* A title may fill all its 96 bytes; the row shows what fits, whole characters only. */
      static char full[97]; for (int i = 0; i < 32; i++) memcpy(full + 3 * i, "\xe7\x95\x8c", 3);
      host_live.music_title = full; c4_tick();
      Obj *row = NULL; for (int i = 0; i < view()->n; i++) if (kid(i)->x == 308 && kid(i)->y == 62) row = kid(i);
      CHECK(row && !strncmp(row->text, full, 9) && strlen(row->text) % 3 == 0 && t->root == root && npool == objs);
      host_live.music_playing = false; host_live.music_title = NULL; c4_tick();
      CHECK(t->root != root && !find_text(view(), TB_ICON_MUSIC_U8) && view()->n == 18);
      root = t->root; objs = npool; c4_tick(); c4_tick();
      CHECK(t->root == root && npool == objs); }
    host_live = (TSLive){.phone = true};
    c4_default();
  }

  /* C9.4 at module level: the countdown replaces the next event's line; absent at exactly 15 minutes ahead, present a
   * second later; counts down each minute; gone at the start; never with soon 0. */
  {
    now_value = local(2026, 12, 4, 14, 15); c4_tick();
    CHECK(!find_text(view(), "in 15 min") && label_at("14:30", 40, 100, TIO_LENS_MID));
    now_value += 1; c4_tick();
    CHECK(label_at("in 15 min", 40, 100, TIO_LENS_FULL) && label_at("Design review", 160, 100, TIO_LENS_HIGH) && !find_text(view(), "14:30"));
    now_value = local(2026, 12, 4, 14, 18); c4_tick();
    CHECK(label_at("in 12 min", 40, 100, TIO_LENS_FULL));
    c4_render(dir, "c4-countdown-en");
    int objs = npool;
    now_value = local(2026, 12, 4, 14, 19); c4_tick();
    CHECK(label_at("in 11 min", 40, 100, TIO_LENS_FULL) && npool == objs);
    now_value = local(2026, 12, 4, 14, 30); c4_tick();
    CHECK(!find_text(view(), "in 0 min") && !find_text(view(), "in 1 min") && label_at("14:30", 40, 100, TIO_LENS_MID) &&
          label_at("Design review", 112, 100, TIO_LENS_HIGH));                /* started: the event line again, until it ends */
    now_value = local(2026, 12, 4, 14, 18);
    c4_use(c4_m1, 0, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL);
    CHECK(!find_text(view(), "in 12 min") && label_at("14:30", 40, 100, TIO_LENS_MID));
    /* The countdown as a chip (C5): no line row at all (the top band, a list in each half). */
    c4_use((uint16_t)(c4_m1 | TB_ITEM_CLOCK_HIDDEN), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_TOP, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0, TB_SLOT_RIGHT_HALF, TB_BLK_SCHED_LIST, 0, 0, 0, 0));
    /* The countdown chip ranks after the timer chip and before the battery. */
    CHECK(label_at(TB_ICON_CALENDAR_U8, 436, 20, TIO_LENS_HIGH) && label_at("12", 464, 18, TIO_LENS_HIGH) &&
          label_at("80%", 386, 18, TIO_LENS_MID));
    c4_render(dir, "c4-countdown-chip-en");
    now_value = local(2026, 12, 4, 13, 47) + 5;
    c4_default();
  }

  /* Two adjoining meetings: the one that runs keeps its line until 15 minutes before the next, which then counts down; at its
   * start it has its own line. The same as a chip, and beside a whole-day event. */
  {
    Ev e[2] = {{"Standup", local(2026, 12, 4, 9, 0), local(2026, 12, 4, 10, 0), 8 * 3600, 0},
               {"Design review", local(2026, 12, 4, 10, 0), local(2026, 12, 4, 11, 0), 8 * 3600, 0}};
    uint8_t r[12];
    now_value = local(2026, 12, 4, 9, 45);
    heap_at = 20000; snap_sched = make_events(1100, 8000, e, 2);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2); c4_tick();
    CHECK(label_at("09:00", 40, 100, TIO_LENS_MID) && label_at("Standup", 112, 100, TIO_LENS_HIGH) && !find_text(view(), "in 15 min"));
    now_value += 1; c4_tick();
    CHECK(label_at("in 15 min", 40, 100, TIO_LENS_FULL) && label_at("Design review", 160, 100, TIO_LENS_HIGH) &&
          !find_text(view(), "Standup") && !find_text(view(), "09:00"));
    { void *root = t->root; int objs = npool, s0 = sets_total(view());
      for (int i = 0; i < 5; i++) { now_value += 1; c4_tick(); }
      CHECK(t->root == root && npool == objs && sets_total(view()) == s0);
      now_value = local(2026, 12, 4, 9, 59); c4_tick();
      CHECK(label_at("in 1 min", 40, 100, TIO_LENS_FULL) && t->root == root && npool == objs); }
    now_value = local(2026, 12, 4, 10, 0); c4_tick();
    CHECK(label_at("10:00", 40, 100, TIO_LENS_MID) && label_at("Design review", 112, 100, TIO_LENS_HIGH) && !find_text(view(), "in 1 min"));
    now_value = local(2026, 12, 4, 9, 48);
    const uint8_t *lists = slot2(TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0, TB_SLOT_RIGHT_HALF, TB_BLK_SCHED_LIST, 0, 0, 0, 0);
    c4_use((uint16_t)(c4_m1 | TB_ITEM_CLOCK_HIDDEN), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_TOP, TB_FMT_NO_DATE, 0x0c, lists);
    CHECK(label_at(TB_ICON_CALENDAR_U8, 436, 20, TIO_LENS_HIGH) && label_at("12", 464, 18, TIO_LENS_HIGH));
    e[0] = (Ev){"Holiday", local(2026, 12, 4, 0, 0), local(2026, 12, 5, 0, 0), 8 * 3600, 0};
    e[1].local_start = local(2026, 12, 4, 14, 0); e[1].local_end = local(2026, 12, 4, 15, 0);
    now_value = local(2026, 12, 4, 13, 50);
    heap_at = 20000; snap_sched = make_events(1100, 8000, e, 2);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    c4_default();
    CHECK(label_at("in 10 min", 40, 100, TIO_LENS_FULL) && label_at("Design review", 160, 100, TIO_LENS_HIGH) && !find_text(view(), "Holiday"));
    now_value = local(2026, 12, 4, 13, 47) + 5;
    sample_data(false, true);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    c4_default();
    CHECK(label_at("14:30", 40, 100, TIO_LENS_MID) && view()->n == 18);
  }

  /* C9.6 at module level: the weather copy (the apply hook and a build), the unit with it, never from the tick. */
  {
    c4_use((uint16_t)(c4_m1 | TB_ITEM_WEATHER), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL);
    CHECK(!find_text(view(), "18\xc2\xb0") && !t->data->wx_have);
    CHECK(!(t->live_set & TB_ML_CHIP_BIT(TB_CH_WEATHER)) && view()->n == 18);   /* the item on, no weather: no chip */
    c4_weather("Shanghai", 18, 101, 7);
    int uc = host_units_calls;
    uint8_t r[12];
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && t->data->wx_have && t->data->wx_gen == 7 && !strcmp(t->data->wx_place, "Shanghai"));
    CHECK(label_at(TB_ICON_PARTLY_CLOUDY_U8, 358, 20, TIO_LENS_MID) && label_at("18\xc2\xb0", 386, 18, TIO_LENS_MID));
    CHECK(host_units_calls > uc);
    c4_render(dir, "c4-weather-en");
    uc = host_units_calls;
    for (int i = 0; i < 3; i++) c4_tick();
    CHECK(host_units_calls == uc);                                           /* never from the tick */
    host_unit = 2;
    c4_tick(); CHECK(find_text(view(), "18\xc2\xb0"));                      /* a changed unit waits for a build or a push */
    /* A build alone (the tick's rebuild for a new line keeps the data copy: nothing reads the unit but the build) reads it. */
    void *root = t->root;
    host_live.pomodoro = true; host_live.pomodoro_ms = 60000u; c4_tick();
    CHECK(t->root != root && label_at("64\xc2\xb0", 386, 18, TIO_LENS_MID) && host_units_calls > uc && t->data->wx_unit == 2);
    host_live.pomodoro = false; c4_tick();
    host_unit = 1; m8_hook_board_show(bv); CHECK(label_at("18\xc2\xb0", 386, 18, TIO_LENS_MID));
    host_unit = 2; uc = host_units_calls;
    m8_hook_board_show(bv);
    CHECK(label_at("64\xc2\xb0", 386, 18, TIO_LENS_MID) && host_units_calls > uc);
    c4_weather("Shanghai", -3, 302, 8);
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && label_at("27\xc2\xb0", 386, 18, TIO_LENS_MID) && label_at(TB_ICON_THUNDER_U8, 358, 20, TIO_LENS_MID));
    host_unit = 1;
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && label_at("-3\xc2\xb0", 386, 18, TIO_LENS_MID));
    /* A three-column number drops the degree sign, so the chip after the battery stays at x 358..422. */
    c4_weather("Shanghai", -12, 101, 10);
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && label_at(TB_ICON_PARTLY_CLOUDY_U8, 358, 20, TIO_LENS_MID) && label_at("-12", 386, 18, TIO_LENS_MID));
    c4_render(dir, "c4-weather-minus12-en");
    host_unit = 2; c4_weather("Shanghai", 38, 100, 11);
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && label_at(TB_ICON_SUN_U8, 358, 20, TIO_LENS_MID) && label_at("100", 386, 18, TIO_LENS_MID));
    host_unit = 1;
    c4_weather("", 0, 0, 9);                                                 /* stock's error push: no weather */
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && !t->data->wx_have && !find_text(view(), TB_ICON_THUNDER_U8) &&
          !(t->live_set & TB_ML_CHIP_BIT(TB_CH_WEATHER)));
    snap_wx = 0; snap_wx_gen = 0;
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    c4_default();
  }

  /* C9.12: the clock's format. */
  {
    static const struct { int h, m; const char *txt, *mark; } c12[3] = {{0, 5, "12:05", "AM"}, {12, 5, "12:05", "PM"}, {13, 47, "1:47", "PM"}};
    for (int i = 0; i < 3; i++) {
      now_value = local(2026, 12, 4, c12[i].h, c12[i].m);
      c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, TB_FMT_12H, 0x0c, NULL);
      Obj *c = find_text(view(), c12[i].txt), *m = find_text(view(), c12[i].mark);
      CHECK(c && c == t->clock && m && m->color == TIO_LENS_MID && m->x > c->x + 100 && m->y > 140 && m->y < 190);
      char name[32]; snprintf(name, sizeof name, "c4-12h-%02d%02d-en", c12[i].h, c12[i].m);
      c4_render(dir, name);
    }
    /* The minute moves "12:59" to "1:00" (one digit: re-placed) and the mark from AM to PM at noon. */
    now_value = local(2026, 12, 4, 11, 59); c4_tick();
    CHECK(find_text(view(), "11:59") && find_text(view(), "AM"));
    now_value = local(2026, 12, 4, 12, 0); c4_tick();
    CHECK(find_text(view(), "12:00") && find_text(view(), "PM") && !find_text(view(), "AM"));
    Obj *two = find_text(view(), "12:00");
    int x2 = two ? two->x : -1000;
    now_value = local(2026, 12, 4, 13, 0); c4_tick();
    CHECK(find_text(view(), "1:00") && find_text(view(), "PM"));
    /* The one-digit hour moves right by one digit's advance, so the minutes stay where they were (and back at 10:00). */
    {
      Obj *one = find_text(view(), "1:00");
      const TBClockObj *co = NULL;
      for (unsigned i = 0; t->clocks && i < t->clocks->n; i++)
        if (t->clocks->clk[i].n && t->clocks->clk[i].obj[t->clocks->clk[i].n - 1u] == t->clock) co = &t->clocks->clk[i];
      CHECK(one && one == t->clock && co && co->h12 && co->one && co->adv1 > 0 && one->x == x2 + co->adv1);
      int x1 = one ? one->x : 0;
      now_value = local(2026, 12, 4, 22, 0); c4_tick();
      Obj *ten = find_text(view(), "10:00");
      CHECK(ten && ten->x == x2 && co && !co->one);
      now_value = local(2026, 12, 4, 13, 47);
      c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, TB_FMT_12H, 0x0c, NULL);   /* a build at 1:47: the same place */
      Obj *b = find_text(view(), "1:47");
      CHECK(b && b->x == x1);
    }
    /* No mark in the top band; the top band's S clock is 12-hour too. */
    now_value = local(2026, 12, 4, 13, 47) + 5;
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_TOP, TB_FMT_12H, 0x0c, NULL);
    CHECK(find_text(view(), "1:47") && !find_text(view(), "PM") && !find_text(view(), "AM"));
    c4_render(dir, "c4-12h-top-en");
    /* Clock blocks follow the 12-hour bit, with no mark: a pixel clock block in the top band's left half. */
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_TOP, TB_FMT_12H, 0x0c,
           slot2(TB_SLOT_LEFT_HALF, TB_BLK_CLOCK, TB_STYLE_PIXEL, 0, 0, 0, 0, 0, 0, 0, 0, 0));
    CHECK(c4_count(view(), "1:47") == 2 && !find_text(view(), "PM") && !find_text(view(), "AM"));
    c4_render(dir, "c4-12h-block-en");
    /* The date off by format bit 3, and by its item switch; the date under the clock (centre). */
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, TB_FMT_NO_DATE, 0x0c, NULL);
    CHECK(!find_text(view(), "Fri 4 Dec") && !t->date && label_at("80%", 464, 18, TIO_LENS_MID));
    c4_use((uint16_t)(c4_m1 & ~TB_ITEM_DATE), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c, NULL);
    CHECK(!find_text(view(), "Fri 4 Dec") && !t->date);
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_CENTRE, TB_FMT_DATE_UNDER, 0x0c, NULL);
    Obj *d = find_text(view(), "Fri 4 Dec");
    CHECK(d && d == t->date && d->y > 150 && d->color == TIO_LENS_MID && t->clock && d->y > ((Obj *)t->clock)->y);
    c4_render(dir, "c4-date-under-en");
    c4_default();
  }

  /* The 12-hour mark's place follows Main's lines: an extra-large clock at the bottom left has room for "PM" only while no
   * event's line stands beside it. A data push moves it as a fresh build does, both ways, and the ticks after it rebuild
   * nothing. */
  {
    Ev e = {ev_en[1], local(2026, 12, 4, 16, 0), local(2026, 12, 4, 17, 0), 8 * 3600, 0};
    uint8_t r[12];
    heap_at = 20000; snap_todo = make_todos(1000, 4000, main_todo_en, 0); snap_sched = make_events(1100, 8000, &e, 0);
    c4_use(c4_m1, 15, TB_STYLE_SEGMENT, TB_SIZE_XL, TB_POS_BOTTOM_LEFT, TB_FMT_12H, 0x0c, NULL);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    for (int i = 0; i < 4; i++) {
      bool event = i % 2 != 0;
      if (i) { snap_sched = make_events(1100, 8000, &e, event); (void)m8_hook_board_apply(r, vm, 0, 0, 2); }
      CHECK((find_text(view(), "16:00") != NULL) == event && (find_text(view(), "PM") != NULL) == !event);
      (void)render(view(), NULL, "c4-mark-pushed");
      memcpy(c4_frame, frame, sizeof frame);
      void *root0 = t->root;
      for (int k = 0; k < 3; k++) { now_value += 1; c4_tick(); }
      CHECK(t->root == root0);
      m8_hook_board_show(bv);
      (void)render(view(), NULL, "c4-mark-fresh");
      CHECK(t->root != root0 && !memcmp(c4_frame, frame, sizeof frame));
    }
    sample_data(false, true);
    c4_default();
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
  }

  /* C9.13: the clock hidden: no clock object, no clock font, four full rows, slots 8 and 9. */
  {
    int fonts = live_fonts, made = fonts_made;
    c4_use((uint16_t)(c4_m1 | TB_ITEM_CLOCK_HIDDEN), 15, TB_STYLE_HOLLOW, TB_SIZE_XL, TB_POS_CENTRE, TB_FMT_12H, 0x0c, NULL);
    CHECK(!t->clock && (!t->clocks || !t->clocks->n) && !find_text(view(), "13:47") && !find_text(view(), "PM"));
    CHECK(fonts_made == made && live_fonts <= fonts);
    CHECK(label_at("14:30", 40, 176, TIO_LENS_MID) && label_at("Prepare slides for Monday's review", 60, 138, TIO_LENS_HIGH));
    c4_render(dir, "c4-hidden-en");
    c4_use((uint16_t)(c4_m1 | TB_ITEM_CLOCK_HIDDEN), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c,
           slot2(TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0, TB_SLOT_RIGHT_HALF, TB_BLK_SCHED_LIST, 0, 0, 0, 0));
    CHECK(find_text(view(), "To-do 1") && find_text(view(), "Schedule 3") && !t->clock && !find_text(view(), "13:47"));
    c4_render(dir, "c4-hidden-lists-en");
    c4_default();
  }

  /* Slots. A tile row in Upper; a list slot is rebuilt on a data change.
   * The slot tiles are stops, so the click selects the first one, and a weather
   * block is drawn in its slot. board_v2_test_4m.inc has the rest. */
  {
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c,
           slot2(TB_SLOT_UPPER, TB_SLOT_TILE_ROW, TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_FOCUS, TB_APP_NAVIGATE, 0, 0, 0, 0, 0, 0));
    CHECK(find_text(view(), "Recorder") && find_text(view(), "Navigate") && !find_text(view(), "14:30") &&
          !find_text(view(), "Prepare slides for Monday's review"));
    c4_render(dir, "c4-slot-tiles-en");
    int sc = set_state_calls, oc = open_calls;
    CHECK(click() && set_state_calls == sc && open_calls == oc && t->sel_level == TB_LV_GROUP && t->sel_group == 0);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE);
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0x0c,
           slot2(TB_SLOT_UPPER, TB_BLK_WEATHER, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0));
    CHECK(find_text(view(), "--") && !find_text(view(), "14:30") && !find_text(view(), "Prepare slides for Monday's review"));
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_TOP_LEFT, 0, 0x0c,
           slot2(TB_SLOT_SIDE, TB_BLK_TODO_LIST, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0));
    CHECK(find_text(view(), "To-do 1") && label_at("14:30", 40, 176, TIO_LENS_MID));
    c4_render(dir, "c4-corner-list-en");
    void *before = t->root;
    static const char *const td2[2] = {"Water the plants", "Call the bank"};
    make_todos(1000, 4000, td2, 2);
    uint8_t r[12];
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && t->root != before && find_text(view(), "To-do 2"));
    sample_data(false, true);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    /* A timer over full slots: no line row, the timer is its chip, no block moves. */
    c4_use((uint16_t)(c4_m1 | TB_ITEM_CLOCK_HIDDEN), 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_TOP, TB_FMT_NO_DATE, 0x0c,
           slot2(TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0, TB_SLOT_RIGHT_HALF, TB_BLK_SCHED_LIST, 0, 0, 0, 0));
    Obj *list = find_text(view(), "To-do 1");
    int lx = list ? list->x : -1, ly = list ? list->y : -1;
    host_live.pomodoro = true; host_live.pomodoro_ms = 600000u; c4_tick();
    list = find_text(view(), "To-do 1");
    CHECK(label_at(TB_ICON_FOCUS_U8, 412, 20, TIO_LENS_HIGH) && label_at("10:00", 440, 18, TIO_LENS_HIGH) && list && list->x == lx && list->y == ly);
    int s0 = sets_total(view());
    host_live.pomodoro_ms -= 1000u; c4_tick();
    CHECK(label_at("09:59", 440, 18, TIO_LENS_HIGH) && sets_total(view()) == s0 + 1);
    c4_render(dir, "c4-timer-chip-en");
    host_live = (TSLive){.phone = true};
    c4_default();
  }

  /* An analogue face at the top left with two tiles beside it: the face takes row 2's left
   * half, Beside clock is row 3's left half, the next event row 3's right half and the to-do row 2's right half; no label
   * meets the face. N3: while the route rule hides a list slot, a data push does not rebuild Main. */
  {
    c4_use(c4_m1, 15, TB_STYLE_ANALOGUE, TB_SIZE_L, TB_POS_TOP_LEFT, 0, 0x04,
           slot2(TB_SLOT_BESIDE, TB_SLOT_TILE_ROW, TB_APP_FOCUS, TB_APP_NAVIGATE, 0, 0, 0, 0, 0, 0, 0, 0));
    Obj *face = NULL;
    for (unsigned i = 0; t->clocks && i < t->clocks->n; i++) if (t->clocks->clk[i].buf) face = (Obj *)t->clocks->clk[i].obj[0];
    CHECK(face && face->x + TB_AN_INSET == 40 && face->y + TB_AN_INSET == 66);   /* the canvas; its ink 1 px inside */
    int icons = 0;   /* a 28 px tile shows its icon alone: two icons in row 3's left half (x 40..264) */
    for (uint16_t i = 0; i < view()->n; i++) { Obj *o = view()->kids[i]; icons += o->alive && o->kind == K_LABEL && o->y >= 176 && o->y < 204 && o->x >= 40 && o->x + o->w <= 264; }
    CHECK(icons == 2);
    CHECK(label_at("14:30", 276, 176, TIO_LENS_MID) && box_at(kid(t->dyn), 280, 150, 4, 4, TIO_LENS_MID));
    int met = 0;
    for (uint16_t i = 0; face && i < view()->n; i++) {
      Obj *o = view()->kids[i];
      if (o == face || !o->alive || o->kind != K_LABEL || !o->text[0]) continue;
      if (o->x < face->x + face->w && face->x < o->x + o->w && o->y < face->y + face->h && face->y < o->y + o->h) { met++; printf("  over the face: %s at %d,%d\n", o->text, o->x, o->y); }
    }
    CHECK(met == 0);
    c4_render(dir, "c4-corner-face-en");
    c4_use(c4_m1, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_TOP_LEFT, 0, 0x0c,
           slot2(TB_SLOT_SIDE, TB_BLK_TODO_LIST, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0));
    host_live.nav_turn = host_live.nav_active = true; host_live.nav_stale = false;
    host_live.nav_turn_m = 300; host_live.nav_icon = TN_LEFT; strcpy(host_live.nav_road, "Nanjing Rd");
    c4_tick();
    CHECK(!find_text(view(), "To-do 1") && find_text(view(), "300 m  Nanjing Rd"));
    void *root = t->root;
    uint32_t sig = t->sig;
    static const char *const td3[2] = {"Water the plants", "Call the bank"};
    make_todos(1000, 4000, td3, 2);                                          /* new data for the hidden list */
    uint8_t r[12];
    CHECK(m8_hook_board_apply(r, vm, 0, 0, 2) == r && t->sig != sig && t->root == root);
    host_live = (TSLive){.phone = true};
    c4_tick();
    CHECK(find_text(view(), "To-do 2") && t->root != root);
    sample_data(false, true);
    (void)m8_hook_board_apply(r, vm, 0, 0, 2);
    c4_default();
  }

  /* The click rule on the automatic Main with slot tiles: a launch watched (Recorder from Left 1), then a new
   * record whose Main has a tile row: a click on Main is consumed and opens nothing; after the watch it opens the app list. */
  {
    go_page(bv, -1);
    int oc = open_calls;
    CHECK(click() && click() && click() && open_calls == oc + 1 && t->launch_ms && t->probe);
    void *pr = t->probe;
    size_t dn;
    const uint8_t *def = tb_strip_default(&dn);
    uint8_t *rr = c4_buf[c4_at ^= 1u];
    memcpy(rr, def, dn);
    rr[TB_REC_GENERATION] = 77;
    memcpy(rr + TB_REC_MAIN_SLOTS, slot2(TB_SLOT_UPPER, TB_SLOT_TILE_ROW, TB_APP_RECORDER, TB_APP_FOCUS, 0, 0, 0, 0, 0, 0, 0, 0), 12);
    s4_fix(rr, dn);
    CHECK(tb_record_check(rr, dn, TB_TEST_STRIP ? TB_CHECK_BUILTIN : 0u, NULL) == TB_CHK_OK);
    host_rec = rr; host_rec_len = dn; host_serial++;
    tick_ms += 250; run_timer(pr);
    CHECK(t->page == 0 && t->launch_ms && t->probe == pr && find_text(view(), "Focus"));
    int sc = set_state_calls;
    CHECK(click() && set_state_calls == sc && open_calls == oc + 1);   /* "launch busy" on Main with slot tiles */
    CHECK(click() && set_state_calls == sc && open_calls == oc + 1);
    for (int i = 0; i < 8 && t->probe; i++) { tick_ms += 250; run_timer(pr); }
    CHECK(!t->launch_ms && !t->probe && t->page == 0);
    tick_ms += 1000; run_timer(t->timer);
    CHECK(click() && set_state_calls == sc && open_calls == oc + 1 && t->sel_level == TB_LV_GROUP);   /* a selection */
    CHECK(board_key_event(bv, TB_KEY_HOLD) && t->sel_level == TB_LV_PAGE);
    c4_default();
  }

  /* C9.9: 100 rounds of live items appearing and leaving: objects, heap blocks, timers and fonts flat. */
  {
    c4_default();
    int objs = alive_objs(), blocks = heap_blocks, timers = live_timers, fonts = live_fonts;
    for (int i = 0; i < 100; i++) {
      host_live.pomodoro = i % 2 == 0; host_live.pomodoro_ms = 60000u * (unsigned)(i + 1);
      host_live.phone = i % 3 != 0;
      host_recorder = i % 5 == 0 ? 1 : 0;
      host_live.nav_turn = host_live.nav_active = i % 7 == 3; host_live.nav_turn_m = 100u * (unsigned)i; strcpy(host_live.nav_road, "Ring Rd");
      batt_value = i % 11 == 0 ? 15 : 80;
      now_value += 1; c4_tick();
      if (i % 25 == 24) m8_hook_board_show(bv);
    }
    host_live = (TSLive){.phone = true}; host_recorder = 0; batt_value = 80; c4_tick();
    CHECK(alive_objs() == objs && heap_blocks == blocks && live_timers == timers && live_fonts == fonts && view()->n == 18);
    printf("stage 4c lifetime: %d objects, %d heap blocks, %d timers, %d fonts after 100 rounds\n", alive_objs(), heap_blocks, live_timers, live_fonts);
  }

  printf("stage 4c brightness: highest peak %.3f (%s), limit 0.45; %d render(s) with the peak outside the clock label\n", c4_peak, c4_peak_name, c4_not_clock);
  /* Back to the built-in record, Left 1, as stage 4a left it. */
  host_live = (TSLive){.phone = true};
  now_value = local(2026, 12, 4, 13, 47) + 5;
  sample_data(false, false);
  s4_new(-1);
  m8_hook_board_show(bv);
  go_page(bv, -1);
  CHECK(t->page == -1 && t->sel_level == 0 && heap_blocks == blocks0 && live_timers == timers0 && live_fonts == fonts0);
  printf("stage 4c: object pool at %d\n", npool);
}
