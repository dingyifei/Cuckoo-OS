/* The pages of a given record as pictures, included by board_v2_test.c:
 *
 *   board_v2_test --render-record REC.bin|builtin FACTS.txt OUTDIR
 *
 * The record goes to the board through the getter's stub, as a stored one does, and the board draws it with its own code and
 * the firmware's pixel tables. The pages are reached with the wheel and the click, as on the glasses. OUTDIR gets one
 * 540 x 220 PGM (gray = level) a page: main, l1 to l3 and r1 to r3, s1 to s4 for the second layer (when the click on Main opens
 * it) and s-edge for its edge stop, and main-sel for a Main that has stops, with the first one selected.
 *
 * areas.txt in OUTDIR says what is where, for a comparison with other pictures of the same record:
 *   PAGE block N TYPE X Y W H      the rectangle of block N of the page's record
 *   PAGE vector X Y W H            a label in one of stock's vector fonts. The host has no such font: segment or dot digits
 *                                  stand in, so inside this rectangle only the place counts, not the pixels
 *
 * FACTS.txt, one fact a line, is what the phone and the glasses would have said ('#' starts a comment line):
 *   lang en|zh                     time YYYY-MM-DD HH:MM[:SS] (local)      offset SECONDS (east of UTC)
 *   battery LEVEL [charging]       link up|lost                          unit c|f
 *   weather TEMP ICON PLACE        todo TITLE
 *   event YYYY-MM-DD HH:MM YYYY-MM-DD HH:MM TOMORROW TITLE  (local start and end, TOMORROW 0 or 1)
 *   turn METRES ICON ROAD          music TITLE
 * To-dos and events keep their order. Exit code 0 only when every page was reached and drawn, 2 for bad input. */
enum { RR_ROWS = 16 };
static char rr_text[RR_ROWS * 2 + 3][200];   /* the titles, the place, the song */
static unsigned rr_texts;
static const char *rr_keep(const char *s)
{
  if (rr_texts >= sizeof rr_text / sizeof rr_text[0] || strlen(s) >= sizeof rr_text[0]) return NULL;
  return strcpy(rr_text[rr_texts++], s);
}
static int rr_bad(const char *what, const char *line) { fprintf(stderr, "render-record: %s: %s\n", what, line); return 2; }

static int rr_facts(const char *path)
{
  static const char *todo[RR_ROWS];
  static Ev ev[RR_ROWS];
  unsigned todos = 0, events = 0;
  int32_t offset = 8 * 3600;
  bool have_time = false, have_lang = false;
  char line[400];
  FILE *f = fopen(path, "r");
  if (!f) return rr_bad("cannot read", path);
  int rc = 0;
  while (!rc && fgets(line, sizeof line, f)) {
    line[strcspn(line, "\r\n")] = 0;
    if (!line[0] || line[0] == '#') continue;
    char *rest = strchr(line, ' ');
    if (!rest) { rc = rr_bad("no value", line); break; }
    *rest++ = 0;
    int y, mo, d, h, mi, s = 0, y2, mo2, d2, h2, mi2, tm, at = 0, a, b;
    if (!strcmp(line, "lang")) {
      if (strcmp(rest, "en") && strcmp(rest, "zh")) rc = rr_bad("lang", rest);
      lang_code = !strcmp(rest, "zh") ? "zh-CN" : "en-US";
      have_lang = true;
    } else if (!strcmp(line, "time")) {
      if (sscanf(rest, "%d-%d-%d %d:%d:%d", &y, &mo, &d, &h, &mi, &s) < 5) rc = rr_bad("time", rest);
      else { now_value = local(y, mo, d, h, mi) + s; have_time = true; }
    } else if (!strcmp(line, "offset")) offset = atoi(rest);
    else if (!strcmp(line, "battery")) { batt_value = atoi(rest); charging_value = strstr(rest, " charging") != NULL; }
    else if (!strcmp(line, "link")) host_live.phone = !strcmp(rest, "up");
    else if (!strcmp(line, "unit")) host_unit = !strcmp(rest, "f") ? 2 : 1;
    else if (!strcmp(line, "weather")) {
      const char *place = NULL;
      if (sscanf(rest, "%d %d %n", &a, &b, &at) < 2 || !at || !(place = rr_keep(rest + at))) rc = rr_bad("weather", rest);
      else c4_weather(place, a, b, 1);
    } else if (!strcmp(line, "todo")) {
      if (todos >= RR_ROWS || !(todo[todos++] = rr_keep(rest))) rc = rr_bad("todo", rest);
    } else if (!strcmp(line, "event")) {
      if (events >= RR_ROWS || sscanf(rest, "%d-%d-%d %d:%d %d-%d-%d %d:%d %d %n", &y, &mo, &d, &h, &mi, &y2, &mo2, &d2, &h2, &mi2, &tm, &at) < 11 || !at)
        rc = rr_bad("event", rest);
      else {
        ev[events] = (Ev){rr_keep(rest + at), local(y, mo, d, h, mi), local(y2, mo2, d2, h2, mi2), 0, (uint8_t)(tm != 0)};
        if (!ev[events++].title) rc = rr_bad("event", rest);
      }
    } else if (!strcmp(line, "turn")) {
      if (sscanf(rest, "%d %d %n", &a, &b, &at) < 2 || !at || strlen(rest + at) > TS_ROAD_MAX) rc = rr_bad("turn", rest);
      else {
        host_live.nav_active = host_live.nav_turn = true;
        host_live.nav_turn_m = (uint32_t)a; host_live.nav_icon = (uint8_t)b; strcpy(host_live.nav_road, rest + at);
      }
    } else if (!strcmp(line, "music")) {
      host_live.music_playing = true; host_live.music_age_ms = 1000;
      if (!(host_live.music_title = rr_keep(rest))) rc = rr_bad("music", rest);
    } else rc = rr_bad("unknown fact", line);
  }
  fclose(f);
  if (rc) return rc;
  if (!have_time || !have_lang) return rr_bad("time and lang are needed", path);
  for (unsigned i = 0; i < events; i++) ev[i].offset = offset;
  heap_at = 20000;
  snap_todo = make_todos(1000, 4000, todo, todos);
  snap_sched = make_events(1100, 8000, ev, events);
  return 0;
}

/* Main page, a side page (page < 0 left, > 0 right) or a second-layer page of the record; false when it has no page record
 * (the automatic Main). */
static bool rr_page(const uint8_t *rec, bool layer2, int page, TBPage *pg)
{
  return layer2 ? tb_strip_l2(rec, page, pg) : page ? tb_strip_side(rec, page, pg) : tb_strip_main(rec, pg);
}
static bool rr_vector(const TFTFont *f)
{
  if (!f) return false;
  for (unsigned i = 0; i < 3; i++) if (f == vec_reg[i] || f == vec_light[i] || f == vec_wide[i]) return true;
  return f == &font48;
}
static void rr_draw(const char *dir, FILE *areas, const char *name, const TBPage *pg)
{
  /* Not render(): its limits are for the built-in pages, and a tile's name on a 3x3 page's last row ends below the grid. */
  memset(frame, 0, sizeof frame);
  draw_obj(view(), 0, 0);
  CHECK(write_frame(dir, name));
  TBRect r;
  for (unsigned i = 0; pg && i < pg->n; i++) {
    TBBlock b = tb_block(pg, i);
    CHECK(tb_span(pg->grid, b.row, b.col, b.rows, b.cols, &r));
    fprintf(areas, "%s block %u %u %d %d %d %d\n", name, i, b.type, r.x, r.y, r.w, r.h);
  }
  for (uint16_t i = 0; i < view()->n; i++) {
    const Obj *o = view()->kids[i];
    if (o->alive && o->kind == K_LABEL && !(o->flags & TIO_STOCK_OBJ_FLAG_HIDDEN) && rr_vector(o->font))
      fprintf(areas, "%s vector %d %d %d %d\n", name, o->x, o->y, o->w, o->h);
  }
}
static bool rr_key(uint8_t *bv, unsigned key) { tick_ms += 1000; return board_key_event(bv, key); }

static int render_record(const char *rec_path, const char *facts_path, const char *dir)
{
  static uint8_t rec[TB_REC_MAX + 1];
  size_t n = 0, off = 0;
  if (!strcmp(rec_path, "builtin")) {
    const uint8_t *def = tb_strip_default(&n);
    memcpy(rec, def, n);
  } else {
    FILE *f = fopen(rec_path, "rb");
    if (!f) return rr_bad("cannot read", rec_path);
    n = fread(rec, 1, sizeof rec, f);
    fclose(f);
  }
  unsigned code = tb_record_check(rec, n, 0, &off);
  if (code) { fprintf(stderr, "render-record: the checker refuses %s: %u at %zu\n", rec_path, code, off); return 2; }
  int rc = rr_facts(facts_path);
  if (rc) return rc;
  char path[512];
  snprintf(path, sizeof path, "%s/areas.txt", dir);
  FILE *areas = fopen(path, "w");
  if (!areas) return rr_bad("cannot write", path);
  light_mode = 1;
  host_rec = rec; host_rec_len = n; host_serial = 1;

  /* The board as stock makes it: constructor, a root with two of stock's own children, the first show. */
  uint8_t *bv = port_allocate_board();
  CHECK(m8_hook_board_ctor(bv, 1, 2, 3, 4) == bv);
  t = tb_tail(bv);
  root = new_obj(new_obj(NULL, K_BOX), K_BOX);
  (void)new_obj(root, K_BOX); (void)new_obj(root, K_BOX);
  set_root(bv, root); set_board_byte(bv, TB_STOCK_BOARD_DEAD, 0);
  _Alignas(8) static uint8_t vmbuf[BV2_VM_BYTES];
  s2_vm = vmbuf + 4;
  void *bvp = bv;
  memcpy(s2_vm + TB_STOCK_MANAGER_BOARD, &bvp, sizeof bvp);
  tio_view_manager_global = s2_vm;
  vm_state(0);
  m8_hook_board_show(bv);
  CHECK(t && t->root && t->page == 0);
  if (fails) { fclose(areas); return 1; }
  run_timer(t->timer);   /* the second in which the recorder and the link are read */

  static const char *const side[7] = {"l3", "l2", "l1", "main", "r1", "r2", "r3"};
  int left = rec[TB_REC_NLEFT], right = rec[TB_REC_NRIGHT];
  TBPage pg;
  for (int step = 0; step <= right; step++) {
    if (step) (void)rr_key(bv, TB_KEY_NEXT);
    CHECK(t->page == step && !t->edge && !t->layer);
    rr_draw(dir, areas, side[3 + step], rr_page(rec, false, step, &pg) ? &pg : NULL);
  }
  for (int page = right; page > 0; page--) (void)rr_key(bv, TB_KEY_PREV);
  for (int step = 1; step <= left; step++) {
    (void)rr_key(bv, TB_KEY_PREV);
    CHECK(t->page == -step && !t->edge && !t->layer);
    rr_draw(dir, areas, side[3 - step], rr_page(rec, false, -step, &pg) ? &pg : NULL);
  }
  for (int page = left; page > 0; page--) (void)rr_key(bv, TB_KEY_NEXT);
  CHECK(t->page == 0 && !t->edge && !t->layer);

  tick_ms += 1000;
  (void)click();   /* Main's first stop, the second layer, or stock's app list, which draws nothing here */
  if (t->sel_level) rr_draw(dir, areas, "main-sel", rr_page(rec, false, 0, &pg) ? &pg : NULL);
  else if (t->layer) {
    int pages = (int)tb_strip_l2_count(rec);
    char name[8];
    for (int q = 1; q <= pages; q++) {
      if (q > 1) (void)rr_key(bv, TB_KEY_NEXT);
      CHECK(t->layer == 1 && t->page == q && !t->edge);
      snprintf(name, sizeof name, "s%d", q);
      rr_draw(dir, areas, name, rr_page(rec, true, q, &pg) ? &pg : NULL);
    }
    (void)rr_key(bv, TB_KEY_NEXT);
    if (rec[TB_REC_BEYOND_L2]) { CHECK(t->edge == TB_EDGE_RIGHT); rr_draw(dir, areas, "s-edge", NULL); }
  }
  CHECK(!ferror(areas));
  fclose(areas);
  printf(fails ? "FAILED %d of %d checks\n" : "render-record: all %2$d checks passed\n", fails, checks);
  return fails != 0;
}
