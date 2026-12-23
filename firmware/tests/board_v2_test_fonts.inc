/* The start puts the module's fonts in after the first picture (font-v1/font_test.c), so a page can stand in stock's smooth letters.
 * Included by board_v2_test.c after the other parts; stage_fonts_late() leaves the board as it found it. fonts_out stands for "not in
 * yet". The next tick after they went in makes the page again, once, and changes nothing else. */
static unsigned text_in(const Obj *o, const TFTFont *f)
{
  unsigned n = o->kind == K_LABEL && o->text[0] && o->font == f;
  for (uint16_t i = 0; i < o->n; i++) n += text_in(o->kids[i], f);
  return n;
}
static bool tick_keeps(void) { Obj *was = view(); tick_ms += 1000; run_timer(t->timer); return view() == was; }

static void stage_fonts_late(uint8_t *bv, uint8_t *vm)
{
  const int page0 = t->page;
  s2_vm = vm;
  stock24 = font24[0];
  /* Main, without the phone: nothing else would make the page again. */
  go_page(bv, 0);
  host_live.phone = false;
  fonts_out = true;
  m8_hook_board_show(bv);
  void *timer = t->timer;
  const unsigned smooth = text_in(view(), &stock24);
  CHECK(smooth >= 2 && !text_in(view(), &font24[0]) && ((Obj *)t->date)->font == &stock24 && ((Obj *)t->batt_text)->font == &stock24);
  for (int i = 0; i < 5; i++) CHECK(tick_keeps());
  /* Not during an update, and not behind an app: the tick after it. */
  fonts_out = false;
  stock_pref_force_sync = 1; CHECK(tick_keeps()); stock_pref_force_sync = 0;
  top_app = "com.rayneo.liteos.ota"; CHECK(tick_keeps()); top_app = "com.rayneo.liteos.launcher";
  const int reports = report_calls;
  CHECK(!tick_keeps() && t->timer == timer && text_in(view(), &font24[0]) == smooth && !text_in(view(), &stock24));
  CHECK(((Obj *)t->date)->font == &font24[0] && ((Obj *)t->batt_text)->font == &font24[0]);
  for (int i = 0; i < 5; i++) CHECK(tick_keeps());   /* once */
  host_live.phone = true;
  run_timer(t->timer);

  /* A side page with a tile selected and "Did not open" up: page, selection, message, its timer and the activity stay. */
  go_page(bv, -1);
  CHECK(click() && t->sel_level != TB_LV_PAGE);
  fonts_out = true;
  t->opened = 1;
  show_refusal(bv, t);
  CHECK(text_in(view(), &stock24) && label_obj("Did not open"));
  const TBSel sel = tail_sel(t);
  const uint32_t msg = t->msg_ms, step = t->step_ms;
  void *probe = t->probe;
  fonts_out = false;
  Obj *was = view();
  tick_ms += 500; run_timer(t->timer);
  CHECK(view() != was && !text_in(view(), &stock24) && label_obj("Did not open") && t->page == -1 && t->opened == 1);
  CHECK(!memcmp(&sel, &(TBSel){t->sel_level, t->sel_group, t->sel_item}, sizeof sel) && t->msg_ms == msg && t->probe == probe && t->step_ms == step);
  CHECK(report_calls == reports);
  probe_run(20);
  CHECK(!t->msg_ms && board_key_event(bv, TB_KEY_HOLD));

  /* The guard has the board off: no view and no timer of ours, before or after. */
  const int timers = live_timers;
  uint8_t *off = port_allocate_board();
  host_guard_allow = false;
  fonts_out = true;
  Obj *page = new_obj(NULL, K_BOX);
  CHECK(m8_hook_board_ctor(off, 0, 0, 0, 0) == off);
  set_root(off, page); set_board_byte(off, TB_STOCK_BOARD_DEAD, 0);
  m8_hook_board_show(off);
  fonts_out = false;
  host_guard_allow = true;
  CHECK(!tb_tail(off) && !page->n && live_timers == timers);
  free(off);

  m8_hook_board_show(bv);
  go_page(bv, page0);
  CHECK(t->page == page0 && t->sel_level == TB_LV_PAGE);
}
