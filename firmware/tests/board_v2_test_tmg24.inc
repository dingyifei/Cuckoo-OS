/* ---- TMG24: the day marker before a "tomorrow" event's title (tb_text.h tb_day_title, the marker tio_text
 * TT_NAV_TOMORROW). Included by board_v2_test.c after board_v2_test_tmg23.inc; stage_tmg24_tomorrow() runs after
 * stage_tmg23_events() on the built-in record and leaves the board on the page it found it on, in English, with the sample data. The four draw
 * sites: Main's event line (tb_main.c lines_at), a schedule list block (tb_blocks.c sched_list, Right 1 of the built-in
 * record), the next-event block in its two-line and one-line forms (event_block), and the schedule's own list
 * (tb_list_page). Each in both languages: a today event unchanged, a tomorrow one marked and one level dimmer, the time
 * column unchanged, an all-day tomorrow event marked with no time, and a long title cut at its end with the marker kept. ---- */

#define T24_MARK_EN "tmrw "
#define T24_MARK_ZH "\xe6\x98\x8e\xe6\x97\xa5 "
#define T24_DENTIST_ZH "\xe7\x9c\x8b\xe7\x89\x99\xe5\x8c\xbb"   /* 3 hanzi, 72 px */

/* What a site draws for a title in w px: the marked title cut by columns (tb_fit, the board's own rule). */
static const char *t24_fit(const char *mark, const char *title, int w) {
  static char out[TB_TXT + TB_DAY_MARK_MAX + 8];
  char s[TB_TXT + TB_DAY_MARK_MAX];
  snprintf(s, sizeof s, "%s%s", mark, title);
  (void)tb_fit(s, w, out, sizeof out);
  return out;
}
static bool t24_starts(const char *s, const char *mark, const char *title_head) {
  size_t m = strlen(mark);
  return !strncmp(s, mark, m) && !strncmp(s + m, title_head, strlen(title_head));
}

static void stage_tmg24_tomorrow(uint8_t *bv, uint8_t *vm, const char *dir)
{
  int page0 = t->page;
  s2_vm = vm;
  vm_state(0);
  top_app = "com.rayneo.liteos.launcher";
  now_value = local(2026, 12, 4, 13, 47) + 5;
  host_rec = NULL; host_serial++;
  static const char *const long_en = "Quarterly planning review with the whole design team";   /* 52 letters, 624 px */
  static const char *const long_zh =
    "\xe5\xad\xa3\xe5\xba\xa6\xe8\xa7\x84\xe5\x88\x92\xe8\xaf\x84\xe5\xae\xa1\xe4\xbc\x9a\xe8\xae\xae\xe5\x92\x8c\xe8\xae\xbe"
    "\xe8\xae\xa1\xe5\x9b\xa2\xe9\x98\x9f\xe4\xb8\x80\xe8\xb5\xb7";   /* 15 hanzi, 360 px */
  for (unsigned lang = 0; lang < 2; lang++) {
    const char *mark = lang ? T24_MARK_ZH : T24_MARK_EN, *dentist = lang ? T24_DENTIST_ZH : "Dentist", *longt = lang ? long_zh : long_en;
    const char *design = lang ? ev_zh[0] : ev_en[0];
    char name[48];
    lang_code = lang ? "zh-CN" : "en-US";
    run_timer(t->timer);
    CHECK(t->lang == (lang ? TLG_ZH : TLG_EN));
    CHECK(!strcmp(tb_str(TT_NAV_TOMORROW, t->lang), mark));
    go_page(bv, 0);

    /* 1. Main, a tomorrow event only: "11:00" as it was, the title after the marker at mid. */
    Ev one[1] = {{dentist, local(2026, 12, 5, 11, 0), local(2026, 12, 5, 12, 0), 8 * 3600, 1}};
    heap_at = 20000; snap_todo = make_todos(1000, 4000, lang ? todo_zh : main_todo_en, 1); snap_sched = make_events(1100, 8000, one, 1);
    m8_hook_board_show(bv);
    char want[TB_TXT + TB_DAY_MARK_MAX];
    snprintf(want, sizeof want, "%s%s", mark, dentist);
    CHECK(label_at(want, 112, 100, TIO_LENS_MID) && label_at("11:00", 40, 100, TIO_LENS_MID) && !find_text(view(), dentist));
    snprintf(name, sizeof name, "tmg24-main-tomorrow-%s", lang ? "zh" : "en");
    (void)render(view(), dir, name);
    /* The same event today (the byte set, today's date): unchanged, high. */
    one[0].local_start = local(2026, 12, 4, 15, 0); one[0].local_end = local(2026, 12, 4, 16, 0);
    heap_at = 20000; snap_sched = make_events(1100, 8000, one, 1);
    m8_hook_board_show(bv);
    CHECK(label_at(dentist, 112, 100, TIO_LENS_HIGH) && label_at("15:00", 40, 100, TIO_LENS_MID) && !find_text(view(), want));
    snprintf(name, sizeof name, "tmg24-main-today-%s", lang ? "zh" : "en");
    (void)render(view(), dir, name);
    /* Tomorrow, all day: no time, the title marked. */
    one[0].local_start = local(2026, 12, 5, 0, 0); one[0].local_end = local(2026, 12, 6, 0, 0);
    heap_at = 20000; snap_sched = make_events(1100, 8000, one, 1);
    m8_hook_board_show(bv);
    CHECK(label_at(want, 112, 100, TIO_LENS_MID) && kid(t->dyn + 4)->text[0] == 0);
    /* A long title: the marker kept, the end cut to Main's 388 px. */
    one[0].title = longt; one[0].local_start = local(2026, 12, 5, 9, 0); one[0].local_end = local(2026, 12, 5, 10, 0);
    heap_at = 20000; snap_sched = make_events(1100, 8000, one, 1);
    m8_hook_board_show(bv);
    const char *cut = t24_fit(mark, longt, 388);
    CHECK(t24_starts(cut, mark, lang ? "\xe5\xad\xa3" : "Quarterly") && strstr(cut, TB_ELLIPSIS) && label_at(cut, 112, 100, TIO_LENS_MID));

    /* 2. Right 1's schedule list (x 276, 224 px; rows at y 100, 136, 172; the title at x 348, 152 px): today, tomorrow, and a
     * tomorrow all-day one. */
    Ev three[3] = {{design, local(2026, 12, 4, 14, 30), local(2026, 12, 4, 15, 30), 8 * 3600, 0},
                   {dentist, local(2026, 12, 5, 11, 0), local(2026, 12, 5, 12, 0), 8 * 3600, 1},
                   {longt, local(2026, 12, 5, 0, 0), local(2026, 12, 6, 0, 0), 8 * 3600, 1}};
    heap_at = 20000; snap_todo = make_todos(1000, 4000, lang ? todo_zh : todo_en, 4); snap_sched = make_events(1100, 8000, three, 3);
    m8_hook_board_show(bv);
    go_page(bv, 1);
    CHECK(label_at(t24_fit("", design, 152), 348, 100, TIO_LENS_HIGH) && label_at("14:30", 276, 100, TIO_LENS_MID));
    CHECK(label_at(t24_fit(mark, dentist, 152), 348, 136, TIO_LENS_MID) && label_at("11:00", 276, 136, TIO_LENS_MID));
    CHECK(!strcmp(t24_fit(mark, dentist, 152), want));   /* uncut: "tmrw Dentist" 144 px, the Chinese 132 px */
    cut = t24_fit(mark, longt, 152);
    CHECK(t24_starts(cut, mark, lang ? "\xe5\xad\xa3" : "Qu") && strstr(cut, TB_ELLIPSIS) && label_at(cut, 348, 172, TIO_LENS_MID));
    snprintf(name, sizeof name, "tmg24-r1-%s", lang ? "zh" : "en");
    (void)render(view(), dir, name);

    /* 3. The schedule's own list, opened from Right 1 (title at x 112, 388 px; rows at y 62 + 38 n). */
    CHECK(click() && key(bv, TB_KEY_NEXT) && click() && t->list);
    CHECK(label_at(design, 112, 62, TIO_LENS_HIGH) && label_at("14:30", 40, 62, TIO_LENS_MID));
    CHECK(label_at(want, 112, 100, TIO_LENS_MID) && label_at("11:00", 40, 100, TIO_LENS_MID));
    cut = t24_fit(mark, longt, 388);
    CHECK(t24_starts(cut, mark, lang ? "\xe5\xad\xa3" : "Quarterly") && label_at(cut, 112, 138, TIO_LENS_MID));
    snprintf(name, sizeof name, "tmg24-list-%s", lang ? "zh" : "en");
    (void)render(view(), dir, name);
    CHECK(board_key_event(bv, TB_KEY_HOLD) && !t->list);
    go_page(bv, 0);

    /* 4. The next-event block: two-line in a 2x2 cell (title at x 112, y 178, 152 px), one-line in a 2x4 cell ("HH:MM " and
     * the marked title, 106 px). The next event is tomorrow's. */
    P4 pm = p4(TB_GRID_2X2, TB_TITLE_NONE, TB_STATUS_TIME);
    p4_add(&pm, TB_BLK_DATE, 0, 0, 1, 1, 0); p4_add(&pm, TB_BLK_BATTERY, 0, 1, 1, 1, 0); p4_add(&pm, TB_BLK_EVENT, 1, 0, 1, 1, 0); p4_add(&pm, TB_BLK_TODO1, 1, 1, 1, 1, 0);
    P4 ps = p4(TB_GRID_2X4, TB_TITLE_NONE, TB_STATUS_TIME);
    p4_add(&ps, TB_BLK_EVENT, 0, 0, 1, 1, 0); p4_add(&ps, TB_BLK_DATE, 0, 1, 1, 1, 0);
    P4 pages[2] = {pm, ps};
    R4 d = {TB_FLAG_EXCEPTIONS | 0x08, 0, 0, TB_BEYOND_LIST, 0, NULL, NULL, 0, pages, 2, NULL, 0};
    Ev tmw[1] = {{dentist, local(2026, 12, 5, 11, 0), local(2026, 12, 5, 12, 0), 8 * 3600, 1}};
    heap_at = 20000; snap_sched = make_events(1100, 8000, tmw, 1);
    r4_use(&d);
    m8_hook_board_show(bv);
    go_page(bv, 1);
    CHECK(label_at("11:00", 40, 138 + 40, TIO_LENS_MID) && label_at(t24_fit(mark, dentist, 152), 112, 178, TIO_LENS_MID));
    snprintf(name, sizeof name, "tmg24-event2-%s", lang ? "zh" : "en");
    (void)render(view(), dir, name);
    go_page(bv, 2);
    {
      TBRect r;
      CHECK(tb_span(TB_GRID_2X4, 0, 0, 1, 1, &r));
      char line[TB_TXT + TB_DAY_MARK_MAX + 8];
      snprintf(line, sizeof line, "11:00 %s%s", mark, dentist);
      char fit[TB_TXT + TB_DAY_MARK_MAX + 12];
      (void)tb_fit(line, r.w, fit, sizeof fit);
      /* 106 px: "11:00 " takes 72, so only the marker's first letter (English) or nothing (Chinese) shows before the
       * ellipsis; the marked line is cut as any line there. */
      CHECK(!strncmp(fit, "11:00 ", 6) && label_color(fit, TIO_LENS_MID));
      CHECK(!strcmp(fit, lang ? "11:00 " TB_ELLIPSIS : "11:00 t" TB_ELLIPSIS));
    }
    snprintf(name, sizeof name, "tmg24-event1-%s", lang ? "zh" : "en");
    (void)render(view(), dir, name);
    /* The same blocks with a today event: no marker, high. */
    tmw[0].local_start = local(2026, 12, 4, 15, 0); tmw[0].local_end = local(2026, 12, 4, 16, 0);
    heap_at = 20000; snap_sched = make_events(1100, 8000, tmw, 1);
    m8_hook_board_show(bv);
    go_page(bv, 1);
    CHECK(label_at("15:00", 40, 178, TIO_LENS_MID) && label_at(t24_fit("", dentist, 152), 112, 178, TIO_LENS_HIGH) && !find_text(view(), want));
    go_page(bv, 0);
    host_rec = NULL; host_serial++; run_timer(t->timer);
  }
  lang_code = "en-US";
  run_timer(t->timer);
  sample_data(false, false);
  m8_hook_board_show(bv);
  go_page(bv, page0);
  CHECK(t->lang == TLG_EN && t->page == page0 && t->layer == 0 && !t->list);
}
