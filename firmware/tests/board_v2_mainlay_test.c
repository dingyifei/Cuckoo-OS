/* The board: the automatic Main's
 * layout (tb_mainlay.h) and the live items' rules (tb_live.h). Host only: no device, no emulator, no stock call.
 *
 *   cc -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined -I firmware/src firmware/tests/board_v2_mainlay_test.c
 *
 * The expected table (board_v2_mainlay_cases.h) is generated from the design, with the exceptions that file lists. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "board-emu-v2/tb_mainlay.h"
#include "board-emu-v2/tb_live.h"
#include "board_v2_mainlay_cases.h"

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { fails++; fprintf(stderr, "%s:%d: CHECK(%s)\n", __FILE__, __LINE__, #c); } } while (0)

/* ---- a record: only the bytes tb_main_layout reads ---- */
static uint8_t rec[64];
static void rec_new(unsigned pos, unsigned style, unsigned size, unsigned fmt, uint16_t items, unsigned flags)
{
  memset(rec, 0, sizeof rec);
  rec[TB_REC_FLAGS] = (uint8_t)flags;
  rec[TB_REC_MAIN_ITEMS] = (uint8_t)items; rec[TB_REC_MAIN_ITEMS + 1] = (uint8_t)(items >> 8);
  rec[TB_REC_MAIN_SOON] = 15;
  rec[TB_REC_MAIN_CLOCK] = (uint8_t)style; rec[TB_REC_MAIN_CLOCK_SIZE] = (uint8_t)size;
  rec[TB_REC_MAIN_CLOCK + 2] = (uint8_t)pos; rec[TB_REC_MAIN_CLOCK + 3] = (uint8_t)fmt;
}
static void rec_slot(unsigned i, unsigned id, unsigned kind, unsigned a0, unsigned a1, unsigned a2, unsigned a3)
{
  uint8_t *s = rec + TB_REC_MAIN_SLOTS + TB_REC_SLOT_BYTES * i;
  s[0] = (uint8_t)id; s[1] = (uint8_t)kind; s[2] = (uint8_t)a0; s[3] = (uint8_t)a1; s[4] = (uint8_t)a2; s[5] = (uint8_t)a3;
}
/* The layout with the clock as tb_ml_clock picks it by the design's box. */
static void lay(unsigned lines, unsigned chips, bool date, int date_w, TBMainLay *L)
{
  TBMLIn in;
  uint16_t trace = 0;
  int w = 0, h = 0;
  memset(&in, 0, sizeof in);
  in.lines = (uint8_t)lines; in.chips = (uint16_t)chips; in.date = date; in.date_w = (int16_t)date_w; in.mark_w = 24;
  in.pick = tb_ml_clock(rec, tb_ml_design_box, NULL, &w, &h, &trace);
  in.box_w = (int16_t)w; in.box_h = (int16_t)h;
  tb_main_layout(rec, &in, L);
  L->trace |= trace;
}
static bool rect_eq(TBRect r, int x, int y, int w, int h) { return r.x == x && r.y == y && r.w == w && r.h == h; }
#define ITEMS_ALL ((uint16_t)0x07ffu)
#define LN(k) (1u << (k))
#define CH(k) (1u << (k))

/* ---- C9.1: the layout against the design ---- */
static void c91(void)
{
  unsigned bad = 0;
  for (size_t i = 0; i < TB_ML_CASES; i++) {
    const TBMLCase *c = &tb_ml_cases[i];
    TBMLIn in;
    TBMainLay L;
    rec_new(c->pos, c->style, c->size, c->under ? TB_FMT_DATE_UNDER : 0, (uint16_t)(ITEMS_ALL | (c->hidden ? TB_ITEM_CLOCK_HIDDEN : 0)), 0);
    memset(&in, 0, sizeof in);
    in.lines = (uint8_t)((1u << c->n) - 1u); in.date = true; in.date_w = 100; in.mark_w = 24;
    in.pick.style = c->style; in.pick.size = c->size; in.box_w = c->w; in.box_h = c->h;
    tb_main_layout(rec, &in, &L);
    bool ok = c->hidden ? L.clock.w == 0 : (L.clock.x == c->cx && L.clock.y == c->cy && L.clock.w == c->w && L.clock.h == c->h);
    for (unsigned k = 0; k < c->n; k++) {
      if (k < c->nr) ok = ok && L.line[k].x == c->r[k][0] && L.line[k].y == c->r[k][1] && L.line[k].w == c->r[k][2] && L.line[k].h == TB_TEXT_H;
      else ok = ok && L.line[k].w == 0 && (L.trace & TB_MLT_LINE_DROP);
    }
    for (unsigned k = c->n; k < TB_LINES; k++) ok = ok && L.line[k].w == 0;
    if (!ok && bad++ < 8)
      fprintf(stderr, "  case %zu: pos %u style %u size %u n %u hidden %u: clock %d,%d lines %d,%d,%d %d,%d,%d\n", i, c->pos, c->style,
              c->size, c->n, c->hidden, L.clock.x, L.clock.y, L.line[0].x, L.line[0].y, L.line[0].w, L.line[1].x, L.line[1].y, L.line[1].w);
    CHECK(ok);
  }
  printf("C9.1: %u cases against the design table, %u differ\n", (unsigned)TB_ML_CASES, bad);
}

/* ---- C9.2: size fallbacks ---- */
static void c92(void)
{
  unsigned n = 0;
  for (unsigned pos = TB_POS_BOTTOM; pos <= TB_POS_TOP; pos++)
    for (unsigned style = TB_STYLE_SOLID; style <= TB_STYLE_ANALOGUE; style++)
      for (unsigned size = TB_SIZE_S; size <= TB_SIZE_XL; size++) {
        uint16_t trace = 0;
        int w = 0, h = 0;
        rec_new(pos, style, size, 0, ITEMS_ALL, 0);
        TBClockPick p = tb_ml_clock(rec, tb_ml_design_box, NULL, &w, &h, &trace);
        if (pos == TB_POS_TOP) {
          CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_S);
          CHECK(!!(trace & TB_MLT_TOP_S) == (style != TB_STYLE_PIXEL || size != TB_SIZE_S));
        } else {
          CHECK(p.size >= TB_SIZE_M);
          CHECK(!!(trace & TB_MLT_S_TO_M) == (size == TB_SIZE_S));
          if (tb_ml_column(pos)) CHECK(w <= TB_ML_HALF);
          else CHECK(w <= TB_CORE_W);
          TBClockPick want = tb_clock_resolve(style, size == TB_SIZE_S ? TB_SIZE_M : size);
          if (!tb_ml_column(pos)) CHECK(p.style == want.style && p.size == want.size);
          else CHECK(p.size <= want.size && (p.size == want.size) == !(trace & TB_MLT_STEP));
        }
        int bw = 0, bh = 0;
        TBClockPick q = p;
        CHECK(tb_ml_design_box(NULL, &q, &bw, &bh) && bw == w && bh == h);
        TBRect r = tb_ml_clock_at(pos, w, h, false);
        CHECK(r.x >= TB_CORE_X0 && r.x + r.w <= TB_CORE_X1 && r.y >= TB_STATUS_Y && r.y + r.h <= TB_GRID_Y_END);
        if (tb_ml_column(pos)) CHECK(pos == TB_POS_LEFT ? (r.x >= TB_CORE_X0 && r.x + r.w <= TB_ML_LEFT_END) :
                                     (pos == TB_POS_TOP_LEFT || pos == TB_POS_BOTTOM_LEFT) ? r.x + r.w <= TB_ML_LEFT_END : r.x >= TB_ML_RIGHT_X);
        n++;
      }
  /* The named ones: hollow XL and pixel XL in a corner draw L; S at the bottom draws M; hollow M draws pixel M. */
  uint16_t trace = 0; int w, h;
  rec_new(TB_POS_TOP_LEFT, TB_STYLE_HOLLOW, TB_SIZE_XL, 0, ITEMS_ALL, 0);
  TBClockPick p = tb_ml_clock(rec, tb_ml_design_box, NULL, &w, &h, &trace);
  CHECK(p.style == TB_STYLE_HOLLOW && p.size == TB_SIZE_L && (trace & TB_MLT_STEP));
  trace = 0; rec_new(TB_POS_BOTTOM_RIGHT, TB_STYLE_PIXEL, TB_SIZE_XL, 0, ITEMS_ALL, 0);
  p = tb_ml_clock(rec, tb_ml_design_box, NULL, &w, &h, &trace);
  CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_L && (trace & TB_MLT_STEP));
  trace = 0; rec_new(TB_POS_BOTTOM, TB_STYLE_PIXEL, TB_SIZE_S, 0, ITEMS_ALL, 0);
  p = tb_ml_clock(rec, tb_ml_design_box, NULL, &w, &h, &trace);
  CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_M && trace == TB_MLT_S_TO_M);
  trace = 0; rec_new(TB_POS_CENTRE, TB_STYLE_HOLLOW, TB_SIZE_M, 0, ITEMS_ALL, 0);
  p = tb_ml_clock(rec, tb_ml_design_box, NULL, &w, &h, &trace);
  CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_M && (trace & TB_MLT_RESOLVE));
  printf("C9.2: %u position, style and size cases\n", n);
}

/* ---- C9.3: chips against main_auto's loop (written out here from the design script) ---- */
static const int design_w[8] = {88, 64, 24, 24, 40, 64, 64, 24};          /* CHIP_ORDER: timer batt rec link notif weather phone dnd */
static const unsigned to_fw[8] = {TB_CH_TIMER, TB_CH_BATT, TB_CH_REC, TB_CH_LINK, TB_CH_NOTIF, TB_CH_WEATHER, TB_CH_PHONE, TB_CH_DND};
static void design_chips(unsigned set, int date_w, bool top, int top_w, int *x)
{
  int lx = TB_CORE_X0 + (date_w > 0 ? date_w + 14 : 0), rx = TB_CORE_X1, budget = 150;
  if (top) { rx -= top_w + 14; budget -= top_w + 14; }
  for (unsigned i = 0; i < 8; i++) {
    x[i] = -1;
    if (!(set & (1u << i))) continue;
    int w = design_w[i];
    if (w > budget) { if (lx + w <= 190) { x[i] = lx; lx += w + 14; } continue; }
    rx -= w; x[i] = rx; rx -= 14; budget -= w + 14;
  }
}
static void c93(void)
{
  const char *dates[2] = {"Fri 4 Dec", "12\xe6\x9c\x88" "4\xe6\x97\xa5 \xe5\x91\xa8\xe4\xba\x94"};   /* the design's two date texts */
  unsigned n = 0;
  for (unsigned lang = 0; lang < 2; lang++)
    for (unsigned withdate = 0; withdate < 2; withdate++)
      for (unsigned top = 0; top < 2; top++)
        for (unsigned set = 0; set < 256u; set++) {
          int dw = withdate ? tb_text_px(dates[lang]) : 0, want[8], w[TB_CHIPS];
          int16_t got[TB_CHIPS];
          int tw = 0, th = 0;
          TBClockPick s = tb_clock_resolve(TB_STYLE_PIXEL, TB_SIZE_S);
          (void)tb_ml_design_box(NULL, &s, &tw, &th);
          design_chips(set, dw, top, tw, want);
          for (unsigned c = 0; c < TB_CHIPS; c++) w[c] = 0;
          for (unsigned i = 0; i < 8; i++) if (set & (1u << i)) w[to_fw[i]] = design_w[i];
          (void)tb_ml_pack(w, TB_CHIPS, TB_CORE_X1 - (top ? tw + 14 : 0), 150 - (top ? tw + 14 : 0), TB_CORE_X0 + (dw ? dw + 14 : 0), got);
          for (unsigned i = 0; i < 8; i++) CHECK(got[to_fw[i]] == want[i]);
          /* Nothing in the pager's zone (x 190 to 350), nothing overlapping, nothing over the date. */
          for (unsigned i = 0; i < TB_CHIPS; i++) {
            if (got[i] < 0) continue;
            int x0 = got[i], x1 = got[i] + tb_ml_chip_w(i);
            CHECK(x1 <= TB_ML_CHIP_LEFT_END || x0 >= 350);
            CHECK(x0 >= TB_CORE_X0 + (dw ? dw + 14 : 0) || x0 >= 350);
            CHECK(x1 <= TB_CORE_X1 - (top ? tw + 14 : 0) || x1 <= 190);
            for (unsigned j = i + 1; j < TB_CHIPS; j++)
              if (got[j] >= 0) CHECK(x1 <= got[j] || got[j] + tb_ml_chip_w(j) <= x0);
          }
          /* The same set through the whole layout (the timer chip is the layout's own: left out), at the bottom or the top band. */
          if (!(set & 1u)) {
            TBMainLay L;
            unsigned chips = 0;
            for (unsigned i = 1; i < 8; i++) if (set & (1u << i)) chips |= CH(to_fw[i]);
            rec_new(top ? TB_POS_TOP : TB_POS_BOTTOM, TB_STYLE_PIXEL, TB_SIZE_L, 0, ITEMS_ALL, 0);
            lay(0, chips, withdate, dw, &L);
            for (unsigned i = 1; i < 8; i++) CHECK(L.chip_x[to_fw[i]] == want[i]);
            for (unsigned i = 1; i < 8; i++) CHECK(!!(L.live_set & TB_ML_CHIP_BIT(to_fw[i])) == (want[i] >= 0));
          }
          n++;
        }
  /* A value wider than its chip's columns ("100%"): the chip keeps its right edge, or grows right only while it ends by 190.
   * A right-side chip that would start left of x 350 keeps its left edge instead ("-12°" in the weather chip
   * after the battery chip at 358; "100%" after a countdown chip). */
  CHECK(tb_ml_chip_ext(436, 64, 12) == 424 && tb_ml_chip_ext(54, 64, 12) == 54 && tb_ml_chip_ext(120, 64, 12) == 108);
  CHECK(tb_ml_chip_ext(358, 64, 12) == 358 && tb_ml_chip_ext(360, 64, 12) == 360 && tb_ml_chip_ext(362, 64, 12) == 350);

  /* Every set with the battery's value at its widest ("100%": 12 px more; no other chip's value grows: the weather value fits
   * three columns, C9.6): no chip drawn in x 190..350, none over another, the date, x 500 or (top band) the clock's 14 px gap
   * but 2 px. */
  for (unsigned top = 0; top < 2; top++)
    for (unsigned set = 0; set < 1024u; set++) {
      int w[TB_CHIPS], x0[TB_CHIPS], x1[TB_CHIPS], tw = 0, th = 0, dw = 100;
      int16_t got[TB_CHIPS];
      TBClockPick s = tb_clock_resolve(TB_STYLE_PIXEL, TB_SIZE_S);
      (void)tb_ml_design_box(NULL, &s, &tw, &th);
      for (unsigned c = 0; c < TB_CHIPS; c++) w[c] = set & (1u << c) ? tb_ml_chip_w(c) : 0;
      int right = TB_CORE_X1 - (top ? tw + 14 : 0);
      (void)tb_ml_pack(w, TB_CHIPS, right, 150 - (top ? tw + 14 : 0), TB_CORE_X0 + dw + 14, got);
      for (unsigned c = 0; c < TB_CHIPS; c++) {
        x0[c] = x1[c] = -1;
        if (got[c] < 0) continue;
        int ext = c == TB_CH_BATT ? 12 : 0;
        x0[c] = tb_ml_chip_ext(got[c], w[c], ext); x1[c] = x0[c] + w[c] + ext;
        CHECK(x1[c] <= TB_ML_CHIP_LEFT_END || x0[c] >= TB_ML_CHIP_RIGHT_X0);
        CHECK(x0[c] >= TB_CORE_X0 + dw + 2 && x1[c] <= right + 12);
      }
      for (unsigned c = 0; c < TB_CHIPS; c++)
        for (unsigned d = c + 1; d < TB_CHIPS; d++)
          if (x0[c] >= 0 && x0[d] >= 0) CHECK(x1[c] <= x0[d] || x1[d] <= x0[c]);
    }
  printf("C9.3: %u chip sets\n", n);
}

/* ---- C9.4: lines ---- */
static void rep(char *out, const char *unit, unsigned n) { out[0] = 0; for (unsigned i = 0; i < n; i++) strcat(out, unit); }
static void c94(void)
{
  char s[256], f[256];
  const char *han = "\xe6\x96\xb9";   /* one hanzi, 24 px */
  struct { int px; unsigned latin, hanzi; } cut[] = {{TB_CORE_W, 38, 19}, {TB_ML_HALF, 18, 9}};
  for (unsigned i = 0; i < 2; i++) {
    rep(s, "a", cut[i].latin); CHECK(tb_fit(s, cut[i].px, f, sizeof f) == 12 * (int)cut[i].latin && !strcmp(f, s));
    rep(s, "a", cut[i].latin + 1); CHECK(tb_fit(s, cut[i].px, f, sizeof f) <= cut[i].px && strstr(f, TB_ELLIPSIS) && strlen(f) == cut[i].latin - 1 + strlen(TB_ELLIPSIS));
    rep(s, han, cut[i].hanzi); CHECK(tb_fit(s, cut[i].px, f, sizeof f) == 24 * (int)cut[i].hanzi && !strcmp(f, s));
    rep(s, han, cut[i].hanzi + 1); CHECK(tb_fit(s, cut[i].px, f, sizeof f) <= cut[i].px && strstr(f, TB_ELLIPSIS));
  }
  /* Levels: Latin text full, text with hanzi high (tb_main.c level_of; the paused timer high; the event time and music icon mid). */
  CHECK(!tb_has_hanzi("300 m  Nanjing Rd") && tb_has_hanzi("300 \xe7\xb1\xb3 \xe5\x8d\x97\xe4\xba\xac\xe8\xb7\xaf"));
  /* The countdown: 0 < start - now < soon x 60; absent at exactly soon minutes ahead, present one second later; off at 0 min
   * and at the start. */
  int64_t start = 1000000;
  CHECK(!tb_soon(start, start - 15 * 60, 15) && tb_soon(start, start - 15 * 60 + 1, 15));
  CHECK(tb_soon(start, start - 1, 15) && !tb_soon(start, start, 15) && !tb_soon(start, start + 1, 15));
  CHECK(!tb_soon(start, start - 60, 0));
  CHECK(tb_soon_minutes(start, start - 12 * 60) == 12 && tb_soon_minutes(start, start - 12 * 60 + 1) == 12 &&
        tb_soon_minutes(start, start - 12 * 60 - 1) == 13 && tb_soon_minutes(start, start - 1) == 1);
  /* Which event counts down: the earliest that has not started and is near enough, also while another one runs. */
  {
    const int64_t nine = 9 * 3600;
    TBEventTime e[4] = {{9 * 3600, 10 * 3600, 0, 0}, {10 * 3600, 11 * 3600, 0, 0}};
    CHECK(tb_next_event(e, 2, nine + 45 * 60 + 1) == 0 && tb_soon_event(e, 2, nine + 45 * 60, 15) == -1);
    CHECK(tb_soon_event(e, 2, nine + 45 * 60 + 1, 15) == 1 && tb_soon_minutes(e[1].start, nine + 45 * 60 + 1) == 15);
    CHECK(tb_soon_event(e, 2, nine + 59 * 60, 15) == 1 && tb_soon_minutes(e[1].start, nine + 59 * 60) == 1);
    CHECK(tb_soon_event(e, 2, 10 * 3600, 15) == -1 && tb_soon_event(e, 2, 10 * 3600 + 1, 15) == -1);   /* started */
    CHECK(tb_soon_event(e, 2, nine + 50 * 60, 0) == -1 && tb_soon_event(e, 0, nine + 50 * 60, 15) == -1);
    CHECK(tb_soon_event(e, 2, nine - 600, 15) == 0 && tb_soon_event(e, 1, nine - 600, 15) == 0);       /* nothing runs yet */
    e[0] = (TBEventTime){0, 24 * 3600, 0, 0}; e[1] = (TBEventTime){14 * 3600, 15 * 3600, 0, 0};          /* a whole-day event */
    CHECK(tb_soon_event(e, 2, 14 * 3600 - 600, 15) == 1 && tb_soon_minutes(e[1].start, 14 * 3600 - 600) == 10);
    /* Two in reach: the earlier start, wherever it stands in the list; the first one on a tie. The offset counts. */
    e[0] = (TBEventTime){10 * 3600 + 300, 11 * 3600, 0, 0}; e[1] = (TBEventTime){10 * 3600, 11 * 3600, 0, 0};
    e[2] = (TBEventTime){10 * 3600, 12 * 3600, 0, 0}; e[3] = (TBEventTime){2 * 3600 - 60, 3 * 3600, 8 * 3600, 0};
    CHECK(tb_soon_event(e, 3, 10 * 3600 - 300, 15) == 1 && tb_soon_event(e, 4, 10 * 3600 - 300, 15) == 3);
  }
  CHECK(tb_fmt_n(s, sizeof s, "in {n} min", 12) == 9 && !strcmp(s, "in 12 min"));
  CHECK(tb_fmt_n(s, sizeof s, "{n} \xe5\x88\x86\xe9\x92\x9f\xe5\x90\x8e", 3) && !strcmp(s, "3 \xe5\x88\x86\xe9\x92\x9f\xe5\x90\x8e"));
  /* The timer: MM:SS, seconds rounded up. */
  tb_timer_text(s, 18 * 60000 + 24000); CHECK(!strcmp(s, "18:24"));
  tb_timer_text(s, 18 * 60000 + 23001); CHECK(!strcmp(s, "18:24"));
  tb_timer_text(s, 0); CHECK(!strcmp(s, "00:00"));
  tb_timer_text(s, 200u * 60000u); CHECK(!strcmp(s, "99:59"));
  /* The next turn: 10 m steps under 950 m, else km with one decimal; two spaces before a Latin road, one before hanzi. */
  CHECK(tb_turn_text(s, sizeof s, 300, "Nanjing Rd", "{n} m", "{n} km") && !strcmp(s, "300 m  Nanjing Rd"));
  CHECK(tb_turn_text(s, sizeof s, 296, "\xe5\x8d\x97\xe4\xba\xac\xe8\xb7\xaf", "{n} \xe7\xb1\xb3", "{n} \xe5\x85\xac\xe9\x87\x8c") &&
        !strcmp(s, "300 \xe7\xb1\xb3 \xe5\x8d\x97\xe4\xba\xac\xe8\xb7\xaf"));
  CHECK(tb_turn_text(s, sizeof s, 1234, "", "{n} m", "{n} km") && !strcmp(s, "1.2 km"));
  CHECK(tb_turn_value(s, sizeof s, 949, "{n} m", "{n} km") && !strcmp(s, "950 m"));
  CHECK(tb_turn_value(s, sizeof s, 950, "{n} m", "{n} km") && !strcmp(s, "1.0 km"));
  /* The countdown replaces its event's line in the layout's input (tb_main.c relevant): the layout places what it is given;
   * here the countdown line takes the event's place. */
  TBMainLay L;
  rec_new(TB_POS_BOTTOM, TB_STYLE_PIXEL, TB_SIZE_L, 0, ITEMS_ALL, 0);
  lay(LN(TB_LN_SOON) | LN(TB_LN_TODO), 0, true, 100, &L);
  CHECK(rect_eq(L.line[TB_LN_SOON], 40, 100, 460, 28) && rect_eq(L.line[TB_LN_TODO], 40, 62, 460, 28) && !L.line[TB_LN_EVENT].w);
  printf("C9.4: lines\n");
}

/* ---- C9.5: slots ---- */
static bool has_slot(unsigned pos, unsigned id)
{
  switch (pos) {
    case TB_POS_BOTTOM: return id == TB_SLOT_UPPER;
    case TB_POS_CENTRE: return id >= TB_SLOT_LEFT_OF && id <= TB_SLOT_BOTTOM_ROW;
    case TB_POS_LEFT: return id == TB_SLOT_SIDE;
    case TB_POS_TOP: return id == TB_SLOT_LEFT_HALF || id == TB_SLOT_RIGHT_HALF;
    default: return id == TB_SLOT_SIDE || id == TB_SLOT_BESIDE;
  }
}
/* The C5 table, written out (pixel L at the corners and the centre, by the design box). */
static TBRect want_region(unsigned pos, unsigned id, TBRect clock)
{
  bool lc = pos == TB_POS_TOP_LEFT || pos == TB_POS_BOTTOM_LEFT, top = pos == TB_POS_TOP_LEFT || pos == TB_POS_TOP_RIGHT;
  switch (id) {
    case TB_SLOT_UPPER: return (TBRect){40, 62, 460, 66};
    case TB_SLOT_LEFT_OF: return (TBRect){40, 102, (int16_t)(clock.x - 12 - 40), 66};
    case TB_SLOT_RIGHT_OF: return (TBRect){(int16_t)(clock.x + clock.w + 12), 102, (int16_t)(500 - clock.x - clock.w - 12), 66};
    case TB_SLOT_TOP_ROW: return (TBRect){40, 62, 460, 28};
    case TB_SLOT_BOTTOM_ROW: return (TBRect){40, 176, 460, 28};
    case TB_SLOT_SIDE: return pos == TB_POS_LEFT || lc ? (TBRect){276, 62, 224, 142} : (TBRect){40, 62, 224, 142};
    case TB_SLOT_BESIDE: return (TBRect){(int16_t)(lc ? 40 : 276), (int16_t)(top ? 138 : 62), 224, 66};
    case TB_SLOT_LEFT_HALF: return (TBRect){40, 62, 224, 142};
    default: return (TBRect){276, 62, 224, 142};
  }
}
static void c95(void)
{
  unsigned n = 0;
  for (unsigned pos = TB_POS_BOTTOM; pos <= TB_POS_TOP; pos++)
    for (unsigned id = TB_SLOT_UPPER; id <= TB_SLOT_RIGHT_HALF; id++) {
      for (unsigned kind = 0; kind <= TB_BLK_ACTION + 1; kind++) {
        unsigned k = kind == TB_BLK_ACTION + 1 ? TB_SLOT_TILE_ROW : kind;
        for (unsigned tiles = 1; tiles <= (k == TB_SLOT_TILE_ROW ? 4u : 1u); tiles++) {
          TBMainLay L;
          rec_new(pos, TB_STYLE_PIXEL, TB_SIZE_L, 0, ITEMS_ALL, 0);
          if (k == TB_SLOT_TILE_ROW) rec_slot(0, id, k, 1, tiles > 1 ? 2 : 0, tiles > 2 ? 3 : 0, tiles > 3 ? 4 : 0);
          else rec_slot(0, id, k, TB_APP_FOCUS, 0, 0, 0);
          lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO), 0, true, 100, &L);
          const TBMLSlot *s = &L.slot[0];
          if (!has_slot(pos, id)) { CHECK(s->state == TB_SLOT_NO_ID); n++; continue; }
          TBRect want = want_region(pos, id, L.clock);
          CHECK(rect_eq(s->r, want.x, want.y, want.w, want.h));
          bool fits = k == TB_SLOT_TILE_ROW ? tb_ml_tiles(want, tiles, (TBRect[4]){{0}}) : tb_ml_block_fits(k, want);
          unsigned st = !fits && (k == TB_SLOT_TILE_ROW || tb_ml_slot_type_drawn(k)) ? TB_SLOT_NO_FIT :
                        k != TB_SLOT_TILE_ROW && !tb_ml_slot_type_drawn(k) ? TB_SLOT_LATER : TB_SLOT_DRAWN;
          CHECK(s->state == st);
          /* An ignored slot costs nothing; a drawn one keeps every line out of its region. */
          for (unsigned l = 0; l < TB_LINES; l++)
            if (s->state == TB_SLOT_DRAWN) CHECK(!tb_ml_overlap(L.line[l], s->r));
          if (s->state == TB_SLOT_DRAWN && k == TB_SLOT_TILE_ROW) {
            CHECK(s->n == tiles);
            for (unsigned t = 0; t < tiles; t++) {
              CHECK(s->tile[t].w >= TB_ML_TILE_MIN_W && s->tile[t].h >= TB_ML_TILE_MIN_H);
              CHECK(s->tile[t].x >= s->r.x && s->tile[t].x + s->tile[t].w <= s->r.x + s->r.w && s->tile[t].y + s->tile[t].h <= s->r.y + s->r.h);
              for (unsigned u = t + 1; u < tiles; u++) CHECK(!tb_ml_overlap(s->tile[t], s->tile[u]));
            }
          }
          n++;
        }
      }
    }
  /* The centre's top and bottom rows go with an analogue L face (C3): those slots are ignored as rows the position lacks. */
  {
    TBMainLay L;
    rec_new(TB_POS_CENTRE, TB_STYLE_ANALOGUE, TB_SIZE_L, 0, ITEMS_ALL, 0);
    rec_slot(0, TB_SLOT_TOP_ROW, TB_SLOT_TILE_ROW, 1, 2, 0, 0);
    rec_slot(1, TB_SLOT_BOTTOM_ROW, TB_SLOT_TILE_ROW, 1, 2, 0, 0);
    lay(LN(TB_LN_EVENT), 0, true, 100, &L);
    CHECK(L.slot[0].state == TB_SLOT_ROW_GONE && L.slot[1].state == TB_SLOT_ROW_GONE && (L.trace & TB_MLT_CENTRE_ROW));
  }
  /* A list in less than 224 x 104 (the bottom band's Upper, 66 px high) is ignored, and the lines keep both rows. */
  {
    TBMainLay L;
    rec_new(TB_POS_BOTTOM, TB_STYLE_PIXEL, TB_SIZE_L, 0, ITEMS_ALL, 0);
    rec_slot(0, TB_SLOT_UPPER, TB_BLK_TODO_LIST, 0, 0, 0, 0);
    lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO), 0, true, 100, &L);
    CHECK(L.slot[0].state == TB_SLOT_NO_FIT && rect_eq(L.line[TB_LN_EVENT], 40, 100, 460, 28) && rect_eq(L.line[TB_LN_TODO], 40, 62, 460, 28));
  }
  /* A live line takes the row of the lowest-priority line: top-left, the side column filled, two left half rows. */
  {
    TBMainLay L;
    rec_new(TB_POS_TOP_LEFT, TB_STYLE_PIXEL, TB_SIZE_L, 0, ITEMS_ALL, 0);
    rec_slot(0, TB_SLOT_SIDE, TB_BLK_TODO_LIST, 0, 0, 0, 0);
    lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO), 0, true, 100, &L);
    CHECK(L.slot[0].state == TB_SLOT_DRAWN && rect_eq(L.line[TB_LN_EVENT], 40, 176, 224, 28) && rect_eq(L.line[TB_LN_TODO], 40, 138, 224, 28));
    lay(LN(TB_LN_TIMER) | LN(TB_LN_EVENT) | LN(TB_LN_TODO), 0, true, 100, &L);
    CHECK(rect_eq(L.line[TB_LN_TIMER], 40, 176, 224, 28) && rect_eq(L.line[TB_LN_EVENT], 40, 138, 224, 28) && !L.line[TB_LN_TODO].w);
    CHECK((L.trace & TB_MLT_LINE_DROP) && rect_eq(L.slot[0].r, 276, 62, 224, 142));
  }
  /* No line row at all (the clock hidden, a list in each half): the timer, the countdown and (route rule off) the turn become
   * chips, here with the battery chip (at the left when the right has no room left); the blocks never move. With the route
   * rule on the blocks hide and the turn line takes a row; chips stay. */
  {
    TBMainLay L;
    struct { unsigned line, chip; } form[3] = {{TB_LN_TIMER, TB_CH_TIMER}, {TB_LN_SOON, TB_CH_SOON}, {TB_LN_TURN, TB_CH_TURN}};
    for (unsigned f = 0; f < 3; f++) {
      rec_new(TB_POS_TOP, TB_STYLE_PIXEL, TB_SIZE_S, 0, (uint16_t)(ITEMS_ALL | TB_ITEM_CLOCK_HIDDEN), 0);
      rec_slot(0, TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0);
      rec_slot(1, TB_SLOT_RIGHT_HALF, TB_BLK_SCHED_LIST, 0, 0, 0, 0);
      lay(LN(form[f].line) | LN(TB_LN_EVENT), CH(TB_CH_BATT), false, 0, &L);
      CHECK(L.slot[0].state == TB_SLOT_DRAWN && L.slot[1].state == TB_SLOT_DRAWN);
      CHECK(!L.line[form[f].line].w && L.chip_x[form[f].chip] >= 0 && (L.trace & TB_MLT_LIVE_CHIP));
      CHECK(L.chip_x[TB_CH_BATT] >= 0 && !L.line[TB_LN_EVENT].w);
      CHECK(rect_eq(L.slot[0].r, 40, 62, 224, 142) && rect_eq(L.slot[1].r, 276, 62, 224, 142));
    }
    rec_new(TB_POS_TOP, TB_STYLE_PIXEL, TB_SIZE_S, 0, ITEMS_ALL, TB_FLAG_ROUTE);
    rec_slot(0, TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0);
    rec_slot(1, TB_SLOT_RIGHT_HALF, TB_BLK_SCHED_LIST, 0, 0, 0, 0);
    lay(LN(TB_LN_TURN) | LN(TB_LN_TIMER) | LN(TB_LN_EVENT), CH(TB_CH_BATT) | CH(TB_CH_LINK), true, 100, &L);
    CHECK(L.route && L.slot[0].state == TB_SLOT_ROUTE && L.slot[1].state == TB_SLOT_ROUTE);
    CHECK(rect_eq(L.line[TB_LN_TURN], 40, 176, 460, 28) && !L.line[TB_LN_TIMER].w && !L.line[TB_LN_EVENT].w);
    CHECK(L.chip_x[TB_CH_BATT] >= 0 && L.chip_x[TB_CH_LINK] >= 0 && L.chip_x[TB_CH_TIMER] < 0);
  }
  printf("C9.5: %u slot cases\n", n);
}

/* ---- C9.15: the route rule off: the turn line takes its priority place, the blocks stay ---- */
static void c915(void)
{
  TBMainLay L;
  rec_new(TB_POS_BOTTOM_LEFT, TB_STYLE_PIXEL, TB_SIZE_L, 0, ITEMS_ALL, 0);
  rec_slot(0, TB_SLOT_SIDE, TB_BLK_TODO_LIST, 0, 0, 0, 0);
  lay(LN(TB_LN_TURN) | LN(TB_LN_EVENT) | LN(TB_LN_TODO), CH(TB_CH_BATT), true, 100, &L);
  CHECK(!L.route && L.slot[0].state == TB_SLOT_DRAWN);
  CHECK(rect_eq(L.line[TB_LN_TURN], 40, 100, 224, 28) && rect_eq(L.line[TB_LN_EVENT], 40, 62, 224, 28) && !L.line[TB_LN_TODO].w);
  rec[TB_REC_FLAGS] = TB_FLAG_ROUTE;
  lay(LN(TB_LN_TURN) | LN(TB_LN_EVENT) | LN(TB_LN_TODO), CH(TB_CH_BATT), true, 100, &L);
  CHECK(L.route && L.slot[0].state == TB_SLOT_ROUTE && L.line[TB_LN_TURN].w && !L.line[TB_LN_EVENT].w && !L.line[TB_LN_TODO].w);
  /* The rule acts only while the turn is relevant. */
  lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO), CH(TB_CH_BATT), true, 100, &L);
  CHECK(!L.route && L.slot[0].state == TB_SLOT_DRAWN && L.line[TB_LN_EVENT].w && L.line[TB_LN_TODO].w);
  printf("C9.15: route rule\n");
}

/* ---- C9.6: weather ---- */
static const int rain_a[] = {300, 301, 305, 306, 307, 309, 314, 315};            /* mask 0xc2e3 */
static const int rain_b[] = {308, 310, 311, 312, 313, 316, 317, 318};            /* mask 0x73d00: stock's heavy rain */
static const int thunder[] = {302, 303, 304};                                     /* mask 0x1c */
static bool in_list(int c, const int *l, size_t n) { for (size_t i = 0; i < n; i++) if (l[i] == c) return true; return false; }
#define IN(c, l) in_list(c, l, sizeof l / sizeof l[0])
static void c96(void)
{
  for (int t = -40; t <= 50; t++) {
    long long v = 9LL * t, r = v >= 0 ? 2 : -2;
    CHECK(tb_wx_temp(t, TB_UNIT_FAHRENHEIT) == (int32_t)((v + r) / 5 + 32));
    CHECK(tb_wx_temp(t, 1) == t && tb_wx_temp(t, 0) == t && tb_wx_temp(t, 3) == t);
  }
  CHECK(tb_wx_temp(0, 2) == 32 && tb_wx_temp(-40, 2) == -40 && tb_wx_temp(18, 2) == 64 && tb_wx_temp(-1, 2) == 30);
  CHECK(tb_wx_temp(INT32_MAX, 2) == INT32_MAX && tb_wx_temp(INT32_MIN, 2) == INT32_MIN);
  for (int c = 0; c <= 600; c++) {
    unsigned want = TB_WX_CLOUD;
    if (c == 100) want = TB_WX_SUN;
    else if (c == 150) want = TB_WX_MOON;
    else if (c == 101) want = TB_WX_PARTLY;
    else if (IN(c, rain_a) || IN(c, rain_b) || c == 350 || c == 351 || c == 399) want = TB_WX_RAIN;
    else if (IN(c, thunder)) want = TB_WX_THUNDER;
    else if ((c >= 400 && c <= 410) || c == 456 || c == 457 || c == 499) want = TB_WX_SNOW;
    else if ((c >= 500 && c <= 504) || (c >= 507 && c <= 515)) want = TB_WX_FOG;
    CHECK(tb_wx_kind(c) == want);
  }
  static const int cloud[] = {99, 105, 200, 319, 349, 352, 411, 455, 458, 498, 505, 506, 999, 102, 104, 151, 153, -1};
  for (size_t i = 0; i < sizeof cloud / sizeof cloud[0]; i++) CHECK(tb_wx_kind(cloud[i]) == TB_WX_CLOUD);
  CHECK(!strcmp(tb_wx_icon(100), TB_ICON_SUN_U8) && !strcmp(tb_wx_icon(302), TB_ICON_THUNDER_U8) && !strcmp(tb_wx_icon(999), TB_ICON_CLOUD_U8));
  char s[32];
  tb_wx_text(s, sizeof s, 18); CHECK(!strcmp(s, "18\xc2\xb0"));
  tb_wx_text(s, sizeof s, -3); CHECK(!strcmp(s, "-3\xc2\xb0"));
  /* Three columns at most ("-12" and "100" drop the sign): the chip never grows. */
  tb_wx_text(s, sizeof s, -12); CHECK(!strcmp(s, "-12"));
  tb_wx_text(s, sizeof s, 100); CHECK(!strcmp(s, "100"));
  tb_wx_text(s, sizeof s, 99); CHECK(!strcmp(s, "99\xc2\xb0"));
  tb_wx_text(s, sizeof s, -9); CHECK(!strcmp(s, "-9\xc2\xb0"));
  for (int c = -40; c <= 50; c++)
    for (unsigned u = 1; u <= 2; u++) { tb_wx_text(s, sizeof s, tb_wx_temp(c, u)); CHECK(tb_text_px(s) <= 3 * TB_COL_PX); }
  /* No weather: no place and icon 0 (stock's error push clears both). */
  CHECK(!tb_wx_have("", 0) && !tb_wx_have(NULL, 0) && tb_wx_have("Shanghai", 0) && tb_wx_have("", 101));
  /* Stock's has_data, the icon not negative; stock's reset (place "", icon -1) has no weather. */
  CHECK(!tb_wx_have("", -1) && !tb_wx_have(NULL, -1) && !tb_wx_have("Shanghai", -1) && !tb_wx_have("Shanghai", INT32_MIN) &&
        tb_wx_have("", 1) && tb_wx_have("Shanghai", 999));
  /* The place copy never reads past 24 bytes (ASan: the source is exactly 24 bytes) and never cuts inside a sequence. */
  char out[TB_WX_PLACE + 1];
  char *src = malloc(TB_WX_PLACE);
  memset(src, 'a', TB_WX_PLACE);
  tb_wx_place(out, src, 40); CHECK(strlen(out) == TB_WX_PLACE);
  memcpy(src + 22, "\xe4\xb8", 2);     /* a hanzi's first two bytes at the end: dropped */
  tb_wx_place(out, src, 24); CHECK(strlen(out) == 22);
  memcpy(src + 21, "\xe4\xb8\x8a", 3); /* a whole hanzi at the end: kept */
  tb_wx_place(out, src, 24); CHECK(strlen(out) == 24 && !memcmp(out + 21, "\xe4\xb8\x8a", 3));
  free(src);
  tb_wx_place(out, "Shanghai", 8); CHECK(!strcmp(out, "Shanghai"));
  tb_wx_place(out, NULL, 0); CHECK(out[0] == 0);
  printf("C9.6: weather\n");
}

/* ---- C9.7 (pure part): the recorder ---- */
static void c97(void)
{
  CHECK(!tb_rec_shows(0) && tb_rec_shows(1) && tb_rec_shows(2) && !tb_rec_shows(3) && !tb_rec_shows(255) && !tb_rec_shows(-1));
}

/* ---- C9.12 and C9.13 (pure parts): the clock's format, the date, the clock hidden ---- */
static int64_t at(unsigned h, unsigned m) { return 1764806400LL + h * 3600 + m * 60; }   /* a day's 00:00 (UTC as local) */
static void c912(void)
{
  char s[8];
  bool one;
  tb_clock_text_fmt(s, at(0, 5), true, &one); CHECK(!strcmp(s, "12:05") && !one && !tb_clock_pm(at(0, 5)));
  tb_clock_text_fmt(s, at(12, 5), true, &one); CHECK(!strcmp(s, "12:05") && !one && tb_clock_pm(at(12, 5)));
  tb_clock_text_fmt(s, at(13, 47), true, &one); CHECK(!strcmp(s, "1:47") && one && tb_clock_pm(at(13, 47)));
  tb_clock_text_fmt(s, at(13, 47), false, &one); CHECK(!strcmp(s, "13:47") && !one);
  tb_clock_text_fmt(s, at(11, 59), true, NULL); CHECK(!strcmp(s, "11:59") && !tb_clock_pm(at(11, 59)));
  /* The mark: 8 px right of the box, its baseline on the lowest ink; none in the top band. */
  TBMainLay L;
  rec_new(TB_POS_BOTTOM, TB_STYLE_PIXEL, TB_SIZE_L, TB_FMT_12H, ITEMS_ALL, 0);
  lay(0, 0, true, 100, &L);
  CHECK(L.h12 && L.mark.w == 24 && L.mark.x == L.clock.x + L.clock.w + 8 && L.mark.y + TB_ML_ASCENT == L.clock.y + L.clock.h);
  rec_new(TB_POS_TOP, TB_STYLE_PIXEL, TB_SIZE_S, TB_FMT_12H, ITEMS_ALL, 0);
  lay(0, 0, true, 100, &L);
  CHECK(L.h12 && L.mark.w == 0);
  /* Bottom-right: right of the box still ends by x 532 (the design draws it there). At the centre with a tile in Right of
   * clock, the mark goes left of the box (traced); "下午" (48 px) past x 532 at the bottom-right goes left too. */
  rec_new(TB_POS_BOTTOM_RIGHT, TB_STYLE_PIXEL, TB_SIZE_L, TB_FMT_12H, ITEMS_ALL, 0);
  lay(0, 0, true, 100, &L);
  CHECK(L.mark.w == 24 && L.mark.x == 508 && !(L.trace & TB_MLT_MARK_LEFT));
  {
    TBMLIn in;
    uint16_t tr = 0;
    int w = 0, h = 0;
    memset(&in, 0, sizeof in);
    in.date = true; in.date_w = 100; in.mark_w = 48;
    in.pick = tb_ml_clock(rec, tb_ml_design_box, NULL, &w, &h, &tr);
    in.box_w = (int16_t)w; in.box_h = (int16_t)h;
    tb_main_layout(rec, &in, &L);
    CHECK(L.mark.w == 48 && L.mark.x + 48 + 8 == L.clock.x && (L.trace & TB_MLT_MARK_LEFT));
  }
  rec_new(TB_POS_CENTRE, TB_STYLE_PIXEL, TB_SIZE_L, TB_FMT_12H, ITEMS_ALL, 0);
  rec_slot(0, TB_SLOT_RIGHT_OF, TB_SLOT_TILE_ROW, TB_APP_FOCUS, 0, 0, 0);
  lay(0, 0, true, 100, &L);
  CHECK(L.slot[0].state == TB_SLOT_DRAWN && L.mark.w == 24 && L.mark.x + L.mark.w + 8 == L.clock.x && (L.trace & TB_MLT_MARK_LEFT));
  rec_slot(1, TB_SLOT_LEFT_OF, TB_SLOT_TILE_ROW, TB_APP_FOCUS, 0, 0, 0);
  lay(0, 0, true, 100, &L);
  CHECK(L.slot[1].state == TB_SLOT_DRAWN && L.mark.w == 0 && (L.trace & TB_MLT_MARK_NONE));
  /* The date under the clock: centred, 10 px below the box, 220 px; kept in the status row at the bottom positions. */
  rec_new(TB_POS_CENTRE, TB_STYLE_PIXEL, TB_SIZE_L, TB_FMT_DATE_UNDER, ITEMS_ALL, 0);
  lay(0, 0, true, 100, &L);
  CHECK(L.date_at == TB_ML_DATE_UNDER && L.date.w == 220 && L.date.y == L.clock.y + L.clock.h + 10 &&
        L.date.x + 110 == L.clock.x + L.clock.w / 2);
  rec_new(TB_POS_LEFT, TB_STYLE_PIXEL, TB_SIZE_L, TB_FMT_DATE_UNDER, ITEMS_ALL, 0);
  lay(0, 0, true, 100, &L);
  CHECK(L.date_at == TB_ML_DATE_UNDER && L.date.x >= TB_CORE_X0 && L.date.x + L.date.w <= TB_ML_LEFT_END + 2);
  /* 4c-Q4: no room under the clock at the three bottom positions and in the top band: the status row, traced. */
  {
    static const unsigned no_room[4] = {TB_POS_BOTTOM, TB_POS_BOTTOM_LEFT, TB_POS_BOTTOM_RIGHT, TB_POS_TOP};
    for (unsigned i = 0; i < 4; i++)
      for (unsigned style = TB_STYLE_SOLID; style <= TB_STYLE_ANALOGUE; style++) {
        rec_new(no_room[i], style, TB_SIZE_L, TB_FMT_DATE_UNDER, ITEMS_ALL, 0);
        lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO), 0, true, 100, &L);
        CHECK(L.date_at == TB_ML_DATE_STATUS && rect_eq(L.date, 40, TB_STATUS_Y, 100, 28) && (L.trace & TB_MLT_DATE_STATUS) &&
              !(L.trace & (TB_MLT_DATE_ROW | TB_MLT_DATE_SLOT)));
      }
  }
  /* The date off (the caller's in.date: format bit 3 or the item switch): no date, and chips after x 40. */
  rec_new(TB_POS_BOTTOM, TB_STYLE_PIXEL, TB_SIZE_L, TB_FMT_NO_DATE, ITEMS_ALL, 0);
  lay(0, CH(TB_CH_BATT), false, 0, &L);
  CHECK(L.date_at == TB_ML_DATE_NONE && L.chip_x[TB_CH_BATT] == 436);
  printf("C9.12: clock format and date\n");
}
static void c913(void)
{
  TBMainLay L;
  rec_new(TB_POS_TOP_LEFT, TB_STYLE_HOLLOW, TB_SIZE_XL, TB_FMT_12H | TB_FMT_DATE_UNDER, (uint16_t)(ITEMS_ALL | TB_ITEM_CLOCK_HIDDEN), 0);
  rec_slot(0, TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0);
  rec_slot(1, TB_SLOT_SIDE, TB_BLK_TODO_LIST, 0, 0, 0, 0);
  lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO) | LN(TB_LN_PLAY) | LN(TB_LN_TIMER), CH(TB_CH_BATT) | CH(TB_CH_REC) | CH(TB_CH_LINK) | CH(TB_CH_WEATHER), true, 100, &L);
  CHECK(L.hidden && L.clock.w == 0 && L.mark.w == 0 && !L.h12 && L.date_at == TB_ML_DATE_STATUS);
  CHECK(L.slot[0].state == TB_SLOT_DRAWN && L.slot[1].state == TB_SLOT_NO_ID);
  CHECK(rect_eq(L.line[TB_LN_TIMER], 276, 176, 224, 28) && rect_eq(L.line[TB_LN_EVENT], 276, 138, 224, 28));
  rec_slot(0, 0, 0, 0, 0, 0, 0); rec_slot(1, 0, 0, 0, 0, 0, 0);
  lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO) | LN(TB_LN_PLAY) | LN(TB_LN_TIMER), CH(TB_CH_BATT) | CH(TB_CH_REC) | CH(TB_CH_LINK) | CH(TB_CH_WEATHER), true, 100, &L);
  CHECK(rect_eq(L.line[TB_LN_TIMER], 40, 176, 460, 28) && rect_eq(L.line[TB_LN_EVENT], 40, 138, 460, 28) &&
        rect_eq(L.line[TB_LN_TODO], 40, 100, 460, 28) && rect_eq(L.line[TB_LN_PLAY], 40, 62, 460, 28));
  /* The whole 150 px budget: battery 64 + recording 24 + link 24 (and two gaps) at the right; weather does not fit after a
   * 100 px date (154 + 64 > 190): dropped and traced. Without the date it goes at x 40. */
  CHECK(L.chip_x[TB_CH_BATT] == 436 && L.chip_x[TB_CH_REC] == 398 && L.chip_x[TB_CH_LINK] == 360 && L.chip_x[TB_CH_WEATHER] < 0 &&
        (L.trace & TB_MLT_CHIP_DROP));
  lay(LN(TB_LN_EVENT), CH(TB_CH_BATT) | CH(TB_CH_REC) | CH(TB_CH_LINK) | CH(TB_CH_WEATHER), false, 0, &L);
  CHECK(L.chip_x[TB_CH_WEATHER] == 40 && L.date_at == TB_ML_DATE_NONE);
  printf("C9.13: clock hidden\n");
}

/* ---- a corner face, the date under the clock against the slots, and a census of overlaps ---- */
static void fix_round(void)
{
  TBMainLay L;
  /* S1: an analogue face in a corner takes the row halves its box meets; Beside clock is the clock's half of the rows it
   * leaves (pixel L keeps the design's two rows). The firmware's box for a face is its ink, d - 2 (84 - 2 for L, 112 - 2 for
   * XL): the L face at the top meets row 2, the XL face rows 2 and not 3 (66 + 110 = 176). */
  struct { unsigned pos, size; int bx, by, bh; int line_todo_x, line_todo_y; } face[4] = {
    {TB_POS_TOP_LEFT, TB_SIZE_L, 40, 176, 28, 276, 138}, {TB_POS_TOP_RIGHT, TB_SIZE_L, 276, 176, 28, 40, 138},
    {TB_POS_BOTTOM_LEFT, TB_SIZE_L, 40, 62, 28, 276, 138}, {TB_POS_BOTTOM_RIGHT, TB_SIZE_L, 276, 62, 28, 40, 138}};
  for (unsigned i = 0; i < 4; i++) {
    rec_new(face[i].pos, TB_STYLE_ANALOGUE, face[i].size, 0, ITEMS_ALL, 0);
    rec_slot(0, TB_SLOT_BESIDE, TB_SLOT_TILE_ROW, TB_APP_FOCUS, TB_APP_NAVIGATE, 0, 0);
    lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO), 0, true, 100, &L);
    CHECK((L.trace & TB_MLT_CORNER_ROW) && L.slot[0].state == TB_SLOT_DRAWN);
    CHECK(rect_eq(L.slot[0].r, face[i].bx, face[i].by, 224, face[i].bh) && !tb_ml_overlap(L.slot[0].r, L.clock));
    CHECK(rect_eq(L.line[TB_LN_TODO], face[i].line_todo_x, face[i].line_todo_y, 224, 28));
    for (unsigned l = 0; l < TB_LINES; l++) CHECK(!tb_ml_overlap(L.line[l], L.clock));
    rec_slot(0, TB_SLOT_BESIDE, TB_BLK_TODO_LIST, 0, 0, 0, 0);                  /* a list needs 104 px: no fit */
    lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO), 0, true, 100, &L);
    CHECK(L.slot[0].state == TB_SLOT_NO_FIT);
    rec_new(face[i].pos, TB_STYLE_PIXEL, TB_SIZE_L, 0, ITEMS_ALL, 0);           /* a digit clock: the design's rows */
    rec_slot(0, TB_SLOT_BESIDE, TB_SLOT_TILE_ROW, TB_APP_FOCUS, TB_APP_NAVIGATE, 0, 0);
    lay(LN(TB_LN_EVENT) | LN(TB_LN_TODO), 0, true, 100, &L);
    CHECK(!(L.trace & TB_MLT_CORNER_ROW) && L.slot[0].r.h == 66);
  }
  /* S2: the date under the clock stays in the status row when it would meet a drawn slot: a tile Left of an M clock at the
   * centre; a tile row Beside a top-left pixel L; the centre's Bottom row with a tile row. Without the slot it goes under. */
  struct { unsigned pos, size, id; } dated[3] = {{TB_POS_CENTRE, TB_SIZE_M, TB_SLOT_LEFT_OF}, {TB_POS_TOP_LEFT, TB_SIZE_L, TB_SLOT_BESIDE},
                                                 {TB_POS_CENTRE, TB_SIZE_M, TB_SLOT_BOTTOM_ROW}};
  for (unsigned i = 0; i < 3; i++) {
    rec_new(dated[i].pos, TB_STYLE_PIXEL, dated[i].size, TB_FMT_DATE_UNDER, ITEMS_ALL, 0);
    lay(LN(TB_LN_EVENT), 0, true, 100, &L);
    CHECK(L.date_at == TB_ML_DATE_UNDER);
    rec_slot(0, dated[i].id, TB_SLOT_TILE_ROW, TB_APP_FOCUS, 0, 0, 0);
    lay(LN(TB_LN_EVENT), 0, true, 100, &L);
    CHECK(L.slot[0].state == TB_SLOT_DRAWN && L.date_at == TB_ML_DATE_STATUS && rect_eq(L.date, 40, TB_STATUS_Y, 100, 28) &&
          (L.trace & TB_MLT_DATE_SLOT) && (L.trace & TB_MLT_DATE_STATUS));
  }
  /* The census: every position, style and size, the date under or not, each slot id with a one-tile row (and a list), all six
   * lines and the 12-hour mark: no line meets the clock, a drawn slot, the date or another line; no drawn slot meets the
   * clock or the date; the mark meets nothing. */
  unsigned n = 0;
  for (unsigned pos = TB_POS_BOTTOM; pos <= TB_POS_TOP; pos++)
    for (unsigned style = TB_STYLE_SOLID; style <= TB_STYLE_ANALOGUE; style++)
      for (unsigned size = TB_SIZE_S; size <= TB_SIZE_XL; size++)
        for (unsigned fmt = 0; fmt < 2; fmt++)
          for (unsigned id = TB_SLOT_NONE; id <= TB_SLOT_RIGHT_HALF; id++)
            for (unsigned kind = 0; kind < 2; kind++) {
              rec_new(pos, style, size, TB_FMT_12H | (fmt ? TB_FMT_DATE_UNDER : 0), ITEMS_ALL, 0);
              if (id) { if (kind) rec_slot(0, id, TB_BLK_TODO_LIST, 0, 0, 0, 0); else rec_slot(0, id, TB_SLOT_TILE_ROW, TB_APP_FOCUS, 0, 0, 0); }
              lay(0x3fu & ~LN(TB_LN_TURN), CH(TB_CH_BATT), true, 100, &L);
              TBRect date = L.date_at == TB_ML_DATE_UNDER ? L.date : (TBRect){0, 0, 0, 0};
              bool drawn = L.slot[0].state == TB_SLOT_DRAWN;
              for (unsigned l = 0; l < TB_LINES; l++) {
                if (!L.line[l].w) continue;
                CHECK(!tb_ml_overlap(L.line[l], L.clock) && !tb_ml_overlap(L.line[l], date) && !tb_ml_overlap(L.line[l], L.mark));
                if (drawn) CHECK(!tb_ml_overlap(L.line[l], L.slot[0].r));
                for (unsigned m = l + 1; m < TB_LINES; m++) CHECK(!tb_ml_overlap(L.line[l], L.line[m]));
              }
              if (drawn) CHECK(!tb_ml_overlap(L.slot[0].r, L.clock) && !tb_ml_overlap(L.slot[0].r, date) && !tb_ml_overlap(L.slot[0].r, L.mark));
              CHECK(!tb_ml_overlap(L.mark, L.clock) && !tb_ml_overlap(L.mark, date));
              n++;
            }
  printf("fix round: corner faces, the date against the slots, %u layouts without an overlap\n", n);
}

/* ---- the group table (tb_rect_groups) and tb_auto_stops (with tb_block_app) ---- */
static void groups(const TBRect *r, unsigned n, unsigned mode, const char *want)
{
  TBGroups g;
  char got[64] = "";
  tb_rect_groups(r, n, mode, &g);
  for (unsigned i = 0; i < g.n; i++) {
    if (i) strcat(got, "|");
    for (unsigned k = g.start[i]; k < g.start[i + 1]; k++) { char d[4]; snprintf(d, sizeof d, "%u", g.block[k]); strcat(got, d); }
  }
  if (strcmp(got, want)) fprintf(stderr, "  groups mode %u: got %s want %s\n", mode, got, want);
  CHECK(!strcmp(got, want) && g.total == n);
}
static void c914(void)
{
  TBMainLay L;
  TBRect r[TB_ML_STOPS_MAX];
  uint8_t target[TB_ML_STOPS_MAX];
  /* Bottom band, four tiles in Upper. */
  rec_new(TB_POS_BOTTOM, TB_STYLE_PIXEL, TB_SIZE_L, 0, ITEMS_ALL, 0);
  rec_slot(0, TB_SLOT_UPPER, TB_SLOT_TILE_ROW, TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_FOCUS, TB_APP_NAVIGATE);
  lay(0, 0, true, 100, &L);
  unsigned n = tb_auto_stops(rec, &L, r, target);
  CHECK(n == 4 && target[0] == TB_APP_RECORDER && target[3] == TB_APP_NAVIGATE);
  groups(r, n, TB_SEL_COLUMN, "0|1|2|3"); groups(r, n, TB_SEL_DEFAULT, "0|1|2|3");
  groups(r, n, TB_SEL_ROW, "0123"); groups(r, n, TB_SEL_ITEM, "0|1|2|3");
  /* Top band, a to-do list in the left half and four tiles (2 x 2) in the right half. */
  rec_new(TB_POS_TOP, TB_STYLE_PIXEL, TB_SIZE_S, 0, ITEMS_ALL, 0);
  rec_slot(0, TB_SLOT_LEFT_HALF, TB_BLK_TODO_LIST, 0, 0, 0, 0);
  rec_slot(1, TB_SLOT_RIGHT_HALF, TB_SLOT_TILE_ROW, TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_FOCUS, TB_APP_NAVIGATE);
  lay(0, 0, true, 100, &L);
  n = tb_auto_stops(rec, &L, r, target);
  CHECK(n == 5 && target[0] == TB_APP_TODO && rect_eq(r[0], 40, 62, 224, 142) && rect_eq(r[1], 276, 62, 106, 65) && rect_eq(r[4], 394, 139, 106, 65));
  groups(r, n, TB_SEL_COLUMN, "0|13|24"); groups(r, n, TB_SEL_ROW, "012|34"); groups(r, n, TB_SEL_ITEM, "0|1|2|3|4");
  /* Corner clock, a schedule list in the side column, two tiles side by side beside the clock. The schedule list is a stop
   * (tb_block_app): stop 0, then the tiles. */
  for (unsigned corner = 0; corner < 2; corner++) {
    rec_new(corner ? TB_POS_BOTTOM_LEFT : TB_POS_TOP_LEFT, TB_STYLE_PIXEL, TB_SIZE_L, 0, ITEMS_ALL, 0);
    rec_slot(0, TB_SLOT_SIDE, TB_BLK_SCHED_LIST, 0, 0, 0, 0);
    rec_slot(1, TB_SLOT_BESIDE, TB_SLOT_TILE_ROW, TB_APP_FOCUS, TB_APP_NAVIGATE, 0, 0);
    lay(0, 0, true, 100, &L);
    n = tb_auto_stops(rec, &L, r, target);
    CHECK(n == 3 && L.slot[0].state == TB_SLOT_DRAWN && L.slot[1].state == TB_SLOT_DRAWN && target[0] == TB_ACT_SCHEDULE &&
          target[1] == TB_APP_FOCUS && target[2] == TB_APP_NAVIGATE && rect_eq(r[0], L.slot[0].r.x, L.slot[0].r.y, L.slot[0].r.w, L.slot[0].r.h));
    TBRect all[3] = {r[0], r[1], r[2]};
    CHECK(all[1].y == (corner ? 62 : 138) && all[0].y == 62 && all[1].x == 40 && all[2].x == 40 + 106 + 12);
    groups(all, 3, TB_SEL_COLUMN, "1|2|0");
    groups(all, 3, TB_SEL_ROW, corner ? "120" : "0|12");
    groups(all, 3, TB_SEL_ITEM, corner ? "1|2|0" : "0|1|2");
  }
  /* What is a stop: tiles, quick actions, the to-do list, the schedule list, top to-do and
   * next event; not a clock, a date, a battery, a weather or a count block, nor an empty tile. */
  rec_new(TB_POS_TOP, TB_STYLE_PIXEL, TB_SIZE_S, 0, ITEMS_ALL, 0);
  rec_slot(0, TB_SLOT_LEFT_HALF, TB_BLK_CLOCK, 0, 0, 0, 0);
  rec_slot(1, TB_SLOT_RIGHT_HALF, TB_BLK_SCHED_LIST, 0, 0, 0, 0);
  lay(0, 0, true, 100, &L);
  CHECK(tb_auto_stops(rec, &L, r, target) == 1 && target[0] == TB_ACT_SCHEDULE);
  static const uint8_t kinds[] = {TB_BLK_DATE, TB_BLK_BATTERY, TB_BLK_EVENT, TB_BLK_TODO1, TB_BLK_WEATHER, TB_BLK_COUNT};
  static const uint8_t want[] = {TB_APP_NONE, TB_APP_NONE, TB_ACT_SCHEDULE, TB_APP_TODO, TB_APP_NONE, TB_APP_NONE};
  for (unsigned k = 0; k < sizeof kinds; k++) {
    rec_new(TB_POS_TOP, TB_STYLE_PIXEL, TB_SIZE_S, 0, ITEMS_ALL, 0);
    rec_slot(0, TB_SLOT_LEFT_HALF, kinds[k], 0, 0, 0, 0);
    lay(0, 0, true, 100, &L);
    unsigned m = tb_auto_stops(rec, &L, r, target);
    CHECK(L.slot[0].state == TB_SLOT_DRAWN && m == (want[k] != TB_APP_NONE) && (!m || target[0] == want[k]));   /* C6.3: drawn */
  }
  printf("C9.14: groups\n");
}

int main(void)
{
  c91(); c92(); c93(); c94(); c95(); c915(); c96(); c97(); c912(); c913(); c914(); fix_round();
  if (fails) { printf("board_v2_mainlay_test: %d of %d checks FAILED\n", fails, checks); return 1; }
  printf("board_v2_mainlay_test: all %d checks passed\n", checks);
  return 0;
}
