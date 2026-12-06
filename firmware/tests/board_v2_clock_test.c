/* EMU-ONLY board, stage 3b: the pure clock rules of src/board-emu-v2/tb_clock.h and the clock tables of
 * src/font-v1/font_tables.inc (BUILD-STAGE3.md B8, items 1 to 4 and 6). Host only: no device, no stock bytes, not in any gate.
 *
 *   1. Sizing: every style (and style 0 with every Main style) in a single cell of each of the seven grids, against a table
 *      worked out by hand from B5's rule and sizes with the widest time kept inside the cell; the refusals and fallbacks; B5's worked examples (printed: four of them
 *      do not follow from B5's own rule and sizes, see the report); the compiled-in strip (TB_TEST_CLOCKS 0, 1 or 2) passes
 *      the record check and each clock block's size is printed.
 *   2. Tables: the "13:47" ink of every pixel, segment and dot-matrix table, decoded from font_tables.inc by fmt_txt rules,
 *      equals tb_clock_dims (the design's sizes), and the box over every digit at each place equals tb_clock_box_dims; the
 *      pixel tables at 2x, 4x, 6x and 8x all have the plain zero (clk72 too since stage 3a: the generator's
 *      CLOCK_PLAIN_ZERO, on by default; this test pins the default). (The glyph-by-glyph check against clock-digits.txt and
 *      clock-tables.txt, with the switch either way, is tests/font_tables_test.py.)
 *   3. Analogue: the faces for 12:00, 3:00, 6:30, 9:45 and 10:10 at 84 and 112 px against stored digests of reference grids
 *      (the grids were made by this test's first run, written with an output directory argument as text and PGM, and
 *      checked by eye); every lit pixel inside the ring, the ink exactly rows and columns 1 .. d - 2 (TB_AN_INSET); the hour hand moves with the minutes; a minute change changes only
 *      pixels near the hands; the stride is honoured (bytes past the face's width stay 0).
 *   4. Hollow: nine copies, the eight directions at the outline width (2 px at L, 3 px at XL), the black one last at (0, 0).
 *   6. Levels: B4's table.
 *
 * Run from the repository root (three switch variants):
 *   for v in 0 1 2; do cc -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined -g -DTB_TEST_CLOCKS=$v \
 *     -I firmware/src firmware/tests/board_v2_clock_test.c -o <scratch>/board_v2_clock_test$v && \
 *     <scratch>/board_v2_clock_test$v [<scratch>/faces]; done */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "board-emu-v2/tb_clock.h"
#include "font-v1/font_abi.h"
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-const-variable"
#pragma clang diagnostic ignored "-Wunused-variable"
#include "font-v1/font_tables.inc"
#pragma clang diagnostic pop

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)
static const char *const style_name[8] = {"main", "solid", "thin", "hollow", "pixel", "segment", "dots", "analogue"};
static const char *const size_name[4] = {"S", "M", "L", "XL"};

/* ---- 1. sizing ---- */
static void sizing(void)
{
  /* The single cell of each grid (tb_layout.h), and what B5's rule (the largest size whose "13:47" fits with 8 px to spare
   * each way, design sizes) gives for styles 1..7, as "style size" pairs worked out by hand, with the widest time (the box
   * over every digit) inside the cell: segment M ("00:00" 108 px) does not fit a 106 px cell and gets S. */
  static const struct { const char *grid; unsigned id; int w, h; uint8_t want[7][2]; } cells[] = {
    {"1x2", TB_GRID_1X2, 224, 156, {{1, 3}, {2, 3}, {3, 2}, {4, 2}, {5, 3}, {6, 3}, {7, 3}}},
    {"2x1", TB_GRID_2X1, 460, 74, {{1, 2}, {2, 2}, {3, 2}, {4, 3}, {5, 2}, {6, 3}, {4, 1}}},
    {"2x2", TB_GRID_2X2, 224, 74, {{1, 2}, {2, 2}, {3, 2}, {4, 2}, {5, 2}, {6, 3}, {4, 1}}},
    {"2x4", TB_GRID_2X4, 106, 74, {{4, 0}, {2, 1}, {4, 0}, {4, 0}, {4, 0}, {6, 1}, {4, 0}}},
    {"4x2", TB_GRID_4X2, 224, 40, {{4, 0}, {4, 0}, {4, 1}, {4, 1}, {4, 0}, {6, 1}, {4, 1}}},
    {"3x3", TB_GRID_3X3, 144, 56, {{1, 1}, {2, 1}, {4, 1}, {4, 1}, {5, 1}, {6, 1}, {4, 1}}},
    {"4x4", TB_GRID_4X4, 106, 36, {{4, 0}, {4, 0}, {4, 0}, {4, 0}, {4, 0}, {6, 1}, {4, 0}}},
  };
  for (unsigned g = 0; g < sizeof cells / sizeof cells[0]; g++) {
    int cw, ch, y0;
    CHECK(tb_cell_size(cells[g].id, &cw, &ch, &y0) && cw == cells[g].w && ch == cells[g].h);
    printf("cell %s %dx%d:", cells[g].grid, cw, ch);
    for (unsigned s = TB_STYLE_SOLID; s <= TB_STYLE_ANALOGUE; s++) {
      TBClockPick p = tb_clock_fit(s, cw, ch);
      printf(" %s=%s%s", style_name[s], p.style == s ? "" : "pixel ", size_name[p.size]);
      CHECK(p.style == cells[g].want[s - 1][0] && p.size == cells[g].want[s - 1][1]);
      /* Style 0 is Main's style. */
      for (unsigned m = TB_STYLE_SOLID; m <= TB_STYLE_ANALOGUE; m++) {
        TBClockPick a = tb_clock_fit(tb_clock_block_style(TB_STYLE_MAIN, m), cw, ch), b = tb_clock_fit(m, cw, ch);
        CHECK(a.style == b.style && a.size == b.size);
      }
      CHECK(tb_clock_block_style(s, TB_STYLE_HOLLOW) == s);
      /* What is drawn always fits ("13:47" with the spare, the widest time inside), except S, which is the floor. */
      int w, h, bw, bh;
      CHECK(tb_clock_dims(p, &w, &h) && tb_clock_box_dims(p, &bw, &bh) && bw >= w && bh == h);
      CHECK(p.size == TB_SIZE_S || (tb_clock_fits(w, h, cw, ch) && tb_clock_box_fits(bw, bh, cw, ch)));
      CHECK(p.size == TB_SIZE_S || tb_clock_pair_fits(p, cw, ch));
      /* Never a larger size that also fits. */
      for (unsigned z = p.size + 1u; z <= TB_SIZE_XL; z++) {
        TBClockPick q = tb_clock_resolve(s, z);
        CHECK(!tb_clock_pair_fits(q, cw, ch));
      }
    }
    printf("\n");
  }
  /* Refusals and fallbacks (B3). */
  TBClockPick p;
  p = tb_clock_resolve(TB_STYLE_SOLID, TB_SIZE_S); CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_S);
  p = tb_clock_resolve(TB_STYLE_HOLLOW, TB_SIZE_M); CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_M);
  p = tb_clock_resolve(TB_STYLE_ANALOGUE, TB_SIZE_M); CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_M);
  p = tb_clock_resolve(TB_STYLE_HOLLOW, TB_SIZE_L); CHECK(p.style == TB_STYLE_HOLLOW && p.size == TB_SIZE_L);
  p = tb_clock_resolve(TB_STYLE_ANALOGUE, TB_SIZE_XL); CHECK(p.style == TB_STYLE_ANALOGUE && p.size == TB_SIZE_XL);
  p = tb_clock_resolve(TB_STYLE_MAIN, TB_SIZE_L); CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_L);
  p = tb_clock_resolve(9, 7); CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_XL);
  for (unsigned s = 0; s <= TB_STYLE_ANALOGUE; s++) {
    int w, h;
    TBClockPick q = {(uint8_t)s, TB_SIZE_M};
    CHECK(tb_clock_dims(q, &w, &h) == (s != TB_STYLE_MAIN && s != TB_STYLE_HOLLOW && s != TB_STYLE_ANALOGUE));
    q.size = TB_SIZE_S;
    CHECK(tb_clock_dims(q, &w, &h) == (s == TB_STYLE_PIXEL));
  }
  {
    int w, h;
    TBClockPick q = {TB_STYLE_PIXEL, TB_SIZE_S};
    CHECK(tb_clock_dims(q, &w, &h) && w == 58 && h == 16);
  }
  /* The analogue face needs a block more than 100 px high (DESIGN 14): 84 + 8. */
  p = tb_clock_fit(TB_STYLE_ANALOGUE, 224, 91); CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_M);
  p = tb_clock_fit(TB_STYLE_ANALOGUE, 224, 92); CHECK(p.style == TB_STYLE_ANALOGUE && p.size == TB_SIZE_L);
  p = tb_clock_fit(TB_STYLE_ANALOGUE, 120, 120); CHECK(p.style == TB_STYLE_ANALOGUE && p.size == TB_SIZE_XL);
  /* The widest time: segment M fits 108 px but not 107 (its "13:47", 93 + 8, would fit both); dot matrix XL 222. */
  p = tb_clock_fit(TB_STYLE_SEGMENT, 108, 74); CHECK(p.style == TB_STYLE_SEGMENT && p.size == TB_SIZE_M);
  p = tb_clock_fit(TB_STYLE_SEGMENT, 107, 74); CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_S);
  p = tb_clock_fit(TB_STYLE_DOTS, 222, 74); CHECK(p.style == TB_STYLE_DOTS && p.size == TB_SIZE_XL);
  p = tb_clock_fit(TB_STYLE_DOTS, 221, 74); CHECK(p.style == TB_STYLE_DOTS && p.size == TB_SIZE_L);
  /* Main's text rows: an XL clock or an analogue face (L or XL) leaves one; analogue M is pixel M (two rows); no record:
   * pixel L, two rows. */
  {
    static const struct { uint8_t style, size; bool one; } mr[] = {
      {TB_STYLE_ANALOGUE, TB_SIZE_L, true}, {TB_STYLE_ANALOGUE, TB_SIZE_XL, true}, {TB_STYLE_ANALOGUE, TB_SIZE_M, false},
      {TB_STYLE_HOLLOW, TB_SIZE_L, false}, {TB_STYLE_HOLLOW, TB_SIZE_XL, true}, {TB_STYLE_SOLID, TB_SIZE_XL, true},
      {TB_STYLE_PIXEL, TB_SIZE_L, false}, {TB_STYLE_DOTS, TB_SIZE_L, false},
    };
    uint8_t rec[TB_REC_MAIN_CLOCK_SIZE + 1] = {0};
    for (unsigned i = 0; i < sizeof mr / sizeof mr[0]; i++) {
      rec[TB_REC_MAIN_CLOCK] = mr[i].style;
      rec[TB_REC_MAIN_CLOCK_SIZE] = mr[i].size;
      CHECK(tb_clock_main_one_row(rec) == mr[i].one);
    }
    CHECK(!tb_clock_main_one_row(NULL));
  }
  /* fit_from: the measured step down starts below the size that did not fit. */
  p = tb_clock_fit_from(TB_STYLE_SOLID, 224, 156, TB_SIZE_L); CHECK(p.style == TB_STYLE_SOLID && p.size == TB_SIZE_L);
  p = tb_clock_fit_from(TB_STYLE_HOLLOW, 224, 156, TB_SIZE_M); CHECK(p.style == TB_STYLE_PIXEL && p.size == TB_SIZE_M);
  /* B5's worked examples, as written: printed with what the rule gives. */
  static const struct { int w, h; unsigned style, size; const char *text; } ex[] = {
    {106, 36, TB_STYLE_SOLID, TB_SIZE_S, "106 x 36 gets S"},
    {224, 74, TB_STYLE_SOLID, TB_SIZE_M, "224 x 74 gets M (solid)"},
    {224, 74, TB_STYLE_PIXEL, TB_SIZE_M, "224 x 74 gets M (pixel)"},
    {460, 74, TB_STYLE_SOLID, TB_SIZE_L, "460 x 74 gets L (solid)"},
    {460, 74, TB_STYLE_PIXEL, TB_SIZE_L, "460 x 74 gets L (pixel, B6 Left 3)"},
    {224, 156, TB_STYLE_SOLID, TB_SIZE_XL, "224 x 156 XL for solid"}, {224, 156, TB_STYLE_THIN, TB_SIZE_XL, "... thin"},
    {224, 156, TB_STYLE_SEGMENT, TB_SIZE_XL, "... segment"}, {224, 156, TB_STYLE_DOTS, TB_SIZE_XL, "... dot matrix"},
    {224, 156, TB_STYLE_ANALOGUE, TB_SIZE_XL, "... analogue"}, {224, 156, TB_STYLE_PIXEL, TB_SIZE_L, "... L for pixel"},
    {224, 156, TB_STYLE_HOLLOW, TB_SIZE_L, "... and hollow"},
  };
  int differ = 0;
  for (unsigned i = 0; i < sizeof ex / sizeof ex[0]; i++) {
    p = tb_clock_fit(ex[i].style, ex[i].w, ex[i].h);
    bool same = p.size == ex[i].size;
    differ += !same;
    printf("B5 example %-34s rule: %s%s %s\n", ex[i].text, p.style == ex[i].style ? "" : "pixel ", size_name[p.size],
           same ? "same" : "DIFFERS");
  }
  printf("B5 examples: %d of %u differ from B5's rule and sizes\n", differ, (unsigned)(sizeof ex / sizeof ex[0]));
  CHECK(differ == 3);   /* 224 x 74 solid and pixel get L, 460 x 74 pixel gets XL (the rule as written) */
}

/* The compiled-in strip: the record check, and each clock block's size. */
static void strip(void)
{
  size_t n;
  const uint8_t *p = tb_strip_default(&n);
  CHECK(tb_strip_check(p, n));
  TBClockPick m = tb_clock_main_pick(p);
  printf("strip TB_TEST_CLOCKS=%d: %zu bytes, Main %s %s%s\n", TB_TEST_CLOCKS, n, style_name[m.style], size_name[m.size],
         tb_clock_main_one_row(p) ? " (one row)" : "");
#if TB_TEST_CLOCKS == 1
  CHECK(n == 134 && m.style == TB_STYLE_HOLLOW && m.size == TB_SIZE_XL && tb_clock_main_one_row(p));
#elif TB_TEST_CLOCKS == 2
  CHECK(n == 134 && m.style == TB_STYLE_SOLID && m.size == TB_SIZE_L && !tb_clock_main_one_row(p));
#else
  CHECK(n == 214 && m.style == TB_STYLE_PIXEL && m.size == TB_SIZE_L && !tb_clock_main_one_row(p));   /* stage 3a's strip */
#endif
  int clocks = 0;
  for (int pos = -(int)p[TB_REC_NLEFT]; pos <= (int)p[TB_REC_NRIGHT]; pos++) {
    TBPage pg;
    if (!tb_strip_side(p, pos, &pg)) continue;
    for (unsigned i = 0; i < pg.n; i++) {
      TBBlock b = tb_block(&pg, i);
      TBRect r;
      if (b.type != TB_BLK_CLOCK) continue;
      CHECK(tb_span(pg.grid, b.row, b.col, b.rows, b.cols, &r));
      TBClockPick q = tb_clock_fit(tb_clock_block_style(b.arg, p[TB_REC_MAIN_CLOCK]), r.w, r.h);
      printf("  page %+d block %u: %s in %dx%d -> %s %s (level %s)\n", pos, i, style_name[b.arg], r.w, r.h, style_name[q.style],
             size_name[q.size], tb_clock_level(q) == TB_CLOCK_LEVEL_FULL ? "full" : "high");
      clocks++;
    }
  }
#if TB_TEST_CLOCKS
  CHECK(clocks == (TB_TEST_CLOCKS == 1 ? 16 : 17));
#else
  CHECK(clocks == 0);
#endif
}

/* ---- 2. tables ---- */
static const uint32_t *glyph_dsc(const TFTFont *f, uint32_t cp)
{
  const TFTDsc *d = f->dsc;
  const TFTCmap *c = &d->cmaps[0];
  if (cp < c->range_start || cp >= c->range_start + c->range_length) return NULL;
  return d->glyph_dsc + 2 * (c->glyph_id_start + cp - c->range_start);
}
/* The ink of s in f (fmt_txt rules), width and height. */
static void ink(const TFTFont *f, const char *s, int *w, int *h)
{
  int pen = 0, x0 = 1 << 20, x1 = -(1 << 20), y0 = 1 << 20, y1 = -(1 << 20), asc = (int)(f->line_height - f->base_line);
  for (; *s; s++) {
    const uint32_t *g = glyph_dsc(f, (uint8_t)*s);
    int adv = (int)((g[0] >> 20) + 8) / 16, bw = (int)(g[1] & 255u), bh = (int)(g[1] >> 8 & 255u);
    int ox = (int8_t)(g[1] >> 16), oy = (int8_t)(g[1] >> 24), top = asc - bh - oy;
    if (bw && bh) {
      if (pen + ox < x0) x0 = pen + ox;
      if (pen + ox + bw > x1) x1 = pen + ox + bw;
      if (top < y0) y0 = top;
      if (top + bh > y1) y1 = top + bh;
    }
    pen += adv;
  }
  *w = x1 - x0;
  *h = y1 - y0;
}
/* The box over every digit at each place of "HH:MM" in f (fmt_txt rules; the board's measure_ink with box true). */
static void box_all(const TFTFont *f, int *w, int *h)
{
  int pen = 0, x0 = 1 << 20, x1 = -(1 << 20), y0 = 1 << 20, y1 = -(1 << 20), asc = (int)(f->line_height - f->base_line);
  for (unsigned i = 0; i < 5u; i++) {
    const char *set = i == 2u ? ":" : "0123456789";
    int adv = 0;
    for (const char *c = set; *c; c++) {
      const uint32_t *g = glyph_dsc(f, (uint8_t)*c);
      int a = (int)((g[0] >> 20) + 8) / 16, bw = (int)(g[1] & 255u), bh = (int)(g[1] >> 8 & 255u);
      int ox = (int8_t)(g[1] >> 16), oy = (int8_t)(g[1] >> 24), top = asc - bh - oy;
      if (bw && bh) {
        if (pen + ox < x0) x0 = pen + ox;
        if (pen + ox + bw > x1) x1 = pen + ox + bw;
        if (top < y0) y0 = top;
        if (top + bh > y1) y1 = top + bh;
      }
      if (a > adv) adv = a;
    }
    pen += adv;
  }
  *w = x1 - x0;
  *h = y1 - y0;
}
/* Pixel (x, y) of glyph cp, x and y inside its ink box. */
static int pix(const TFTFont *f, uint32_t cp, int x, int y)
{
  const uint32_t *g = glyph_dsc(f, cp);
  int bw = (int)(g[1] & 255u);
  unsigned k = (unsigned)(y * bw + x);
  uint32_t index = g[0] & 0xfffffu;
  const uint8_t *bits = (const uint8_t *)((const TFTDsc *)f->dsc)->glyph_bitmap + index;
  return bits[k / 8] >> (7 - k % 8) & 1;
}
static void tables(void)
{
  static const struct { const TFTFont *f; unsigned style, size; } t[] = {
    {&tft_clk24_font, TB_STYLE_PIXEL, TB_SIZE_S}, {&tft_clk48_font, TB_STYLE_PIXEL, TB_SIZE_M},
    {&tft_clk72_font, TB_STYLE_PIXEL, TB_SIZE_L}, {&tft_clk96_font, TB_STYLE_PIXEL, TB_SIZE_XL},
    {&tft_seg34_font, TB_STYLE_SEGMENT, TB_SIZE_M}, {&tft_seg51_font, TB_STYLE_SEGMENT, TB_SIZE_L},
    {&tft_seg68_font, TB_STYLE_SEGMENT, TB_SIZE_XL}, {&tft_dot28_font, TB_STYLE_DOTS, TB_SIZE_M},
    {&tft_dot49_font, TB_STYLE_DOTS, TB_SIZE_L}, {&tft_dot63_font, TB_STYLE_DOTS, TB_SIZE_XL},
  };
  for (unsigned i = 0; i < sizeof t / sizeof t[0]; i++) {
    int w, h, dw = 0, dh = 0;
    TBClockPick p = {(uint8_t)t[i].style, (uint8_t)t[i].size};
    ink(t[i].f, "13:47", &w, &h);
    CHECK(tb_clock_dims(p, &dw, &dh) && w == dw && h == dh);
    int bw, bh, dbw = 0, dbh = 0;
    box_all(t[i].f, &bw, &bh);
    CHECK(tb_clock_box_dims(p, &dbw, &dbh) && bw == dbw && bh == dbh);
    printf("table %s %s: \"13:47\" ink %d x %d (design %d x %d), every time %d x %d\n", style_name[p.style], size_name[p.size],
           w, h, dw, dh, bw, bh);
  }
  /* The plain zero: the font's zero has a mark inside (its middle rows hold more than the two sides); every pixel clock
   * table, clk72 included (stage 3a's plain zero at 6x), has the ring only (rows 1..6 of the 5x8 grid: the two side columns
   * only). */
  static const struct { const TFTFont *f; int n; bool plain; } z[] = {
    {&tft_clk24_font, 2, true}, {&tft_clk48_font, 4, true}, {&tft_clk72_font, 6, true}, {&tft_clk96_font, 8, true},
  };
  for (unsigned i = 0; i < 4; i++) {
    int inner = 0;
    for (int r = 1; r < 7; r++)
      for (int c = 1; c < 4; c++) inner += pix(z[i].f, '0', c * z[i].n, r * z[i].n);
    CHECK(z[i].plain ? inner == 0 : inner > 0);
    for (int r = 1; r < 7; r++) CHECK(pix(z[i].f, '0', 0, r * z[i].n) && pix(z[i].f, '0', 4 * z[i].n, r * z[i].n));
  }
}

/* ---- 3. analogue ---- */
static uint64_t fnv(const uint8_t *p, size_t n)
{
  uint64_t h = 1469598103934665603ull;
  for (size_t i = 0; i < n; i++) h = (h ^ p[i]) * 1099511628211ull;
  return h;
}
static void write_face(const char *dir, const char *name, const uint8_t *buf, int stride, int d)
{
  char path[512];
  snprintf(path, sizeof path, "%s/%s.pgm", dir, name);
  FILE *f = fopen(path, "wb");
  if (f) {
    fprintf(f, "P5\n%d %d\n255\n", d, d);
    for (int y = 0; y < d; y++) fwrite(buf + y * stride, 1, (size_t)d, f);
    fclose(f);
  }
  snprintf(path, sizeof path, "%s/%s.txt", dir, name);
  f = fopen(path, "w");
  if (f) {
    for (int y = 0; y < d; y++) {
      for (int x = 0; x < d; x++) fputc(" .:+#"[buf[y * stride + x] == 255 ? 4 : (buf[y * stride + x] + 32) / 64], f);
      fputc('\n', f);
    }
    fclose(f);
  }
}
static void analogue(const char *dir)
{
  /* Digests (FNV-1a 64 of the d x d face, rows packed) of the reference grids, checked by eye from the PGMs a run with an
   * output directory writes: ring, twelve ticks, hands and hub as B3 says; at 112 px the minute hand and the four long ticks
   * both end 12 px from the edge, so the hand meets the tick it points at. Taken again for board5b(6), the 2 x 2
   * supersampling (the edges of every stroke now take a quarter, a half or three quarters of the level), and checked by
   * eye against the first build's faces at 4x: the same strokes, smoother edges. On a mismatch the .txt grid (" .:+#" for
   * 0, 1/4, 1/2, 3/4, full) of a run with an output directory is the thing to diff. */
  static const struct { unsigned h, m; uint64_t ref84, ref112; } faces[] = {
    {12, 0, 0xa525acdf522cce41ull, 0x59b74ca1876ac747ull}, {3, 0, 0x3392e56ac71a7f41ull, 0x775cacb0e59bb5c7ull},
    {6, 30, 0x7d8de059ef05fa7cull, 0x32b27099ece9857aull}, {9, 45, 0x8c180b86273afbc4ull, 0x083780960b4f30b3ull},
    {10, 10, 0xf6051469ce743e26ull, 0xca56c03163c9aae8ull},
  };
  static const int sizes[2] = {84, 112};
  for (unsigned s = 0; s < 2; s++) {
    int d = sizes[s], stride = d + 12;   /* a stride wider than the face, as stream_stride may give */
    TBAnGeom g = tb_an_geom(d);
    uint8_t *buf = malloc((size_t)stride * (size_t)d), *packed = malloc((size_t)d * (size_t)d);
    CHECK(tb_analog_px(s ? TB_SIZE_XL : TB_SIZE_L) == d);
    for (unsigned i = 0; i < sizeof faces / sizeof faces[0]; i++) {
      memset(buf, 0x5a, (size_t)stride * (size_t)d);
      tb_analog_draw(buf, stride, d, faces[i].h, faces[i].m, 255);
      int lit = 0, outside = 0, pad = 0, partial = 0, ix0 = d, iy0 = d, ix1 = -1, iy1 = -1;
      for (int y = 0; y < d; y++)
        for (int x = 0; x < stride; x++) {
          uint8_t v = buf[y * stride + x];
          if (x >= d) { pad += v != 0; continue; }
          partial += v != 0 && v != 255;
          if (!v) continue;
          lit++;
          if (x < ix0) ix0 = x;
          if (x > ix1) ix1 = x;
          if (y < iy0) iy0 = y;
          if (y > iy1) iy1 = y;
          /* The pixel's sample point nearest the centre lies inside the ring's outer edge. */
          int64_t ex = x * TB_AN_Q + TB_AN_Q / 2 - g.c, ey = y * TB_AN_Q + TB_AN_Q / 2 - g.c;
          int64_t nx = ex < 0 ? -ex - TB_AN_Q / 4 : ex - TB_AN_Q / 4, ny = ey < 0 ? -ey - TB_AN_Q / 4 : ey - TB_AN_Q / 4;
          outside += nx * nx + ny * ny >= (int64_t)g.ring_out * g.ring_out;
        }
      /* Supersampled: edge pixels take a share of the level (1/4, 1/2 or 3/4 of 255). */
      CHECK(lit > 0 && outside == 0 && pad == 0 && partial > 0);
      CHECK(ix0 == TB_AN_INSET && iy0 == TB_AN_INSET && ix1 == d - 1 - TB_AN_INSET && iy1 == d - 1 - TB_AN_INSET);
      for (int y = 0; y < d; y++) memcpy(packed + y * d, buf + y * stride, (size_t)d);
      uint64_t h = fnv(packed, (size_t)d * (size_t)d), want = s ? faces[i].ref112 : faces[i].ref84;
      char name[64];
      snprintf(name, sizeof name, "face-%d-%02u%02u", d, faces[i].h, faces[i].m);
      printf("%s: %d px lit, digest %016llx%s\n", name, lit, (unsigned long long)h, want ? (h == want ? " (reference)" : " DIFFERS") : " (no reference yet)");
      CHECK(want == 0 || h == want);
      if (!want) fails++, checks++;   /* a missing reference fails: the digests above must be filled in */
      if (dir) write_face(dir, name, buf, stride, d);
    }
    /* The hour hand moves with the minutes: 3:00, 3:30 and 3:59 point between 3 and 4. */
    CHECK(tb_an_hour_k(3, 0) == 15 && tb_an_hour_k(3, 30) == 17 && tb_an_hour_k(3, 59) == 19 && tb_an_hour_k(4, 0) == 20);
    CHECK(tb_an_hour_k(15, 12) == 16 && tb_an_hour_k(0, 0) == 0);
    uint8_t *a = malloc((size_t)stride * (size_t)d), *b = malloc((size_t)stride * (size_t)d);
    tb_analog_draw(a, stride, d, 3, 0, 255);
    tb_analog_draw(b, stride, d, 3, 36, 255);   /* hour index 15 -> 18, minute 0 -> 36 */
    CHECK(memcmp(a, b, (size_t)stride * (size_t)d) != 0);
    /* A minute change changes only pixels within reach of the hands (the minute hand's length plus its half width). */
    tb_analog_draw(a, stride, d, 10, 10, 255);
    tb_analog_draw(b, stride, d, 10, 11, 255);
    int changed = 0, far = 0;
    for (int y = 0; y < d; y++)
      for (int x = 0; x < d; x++)
        if (a[y * stride + x] != b[y * stride + x]) {
          int64_t ex = x * TB_AN_Q + TB_AN_Q / 2 - g.c, ey = y * TB_AN_Q + TB_AN_Q / 2 - g.c, r = g.minute_r + 2 * TB_AN_Q;
          changed++;
          far += ex * ex + ey * ey > r * r;
        }
    CHECK(changed > 0 && far == 0);
    /* The level is the gray value: full pixels at it, edge pixels at a quarter, a half or three quarters of it. */
    tb_analog_draw(a, stride, d, 10, 10, 176);
    int bad = 0, full = 0;
    for (int i = 0; i < stride * d; i++) {
      bad += a[i] != 0 && a[i] != 176 && a[i] != 132 && a[i] != 88 && a[i] != 44;
      full += a[i] == 176;
    }
    CHECK(bad == 0 && full > 0);
    /* Geometry at 112: ring 54..56 px... in 1/16 px: outer 55, inner 53, ticks 9 and 6, minute hand to 44, hour 30.8. */
    if (d == 112) CHECK(g.c == 56 * 16 && g.ring_out == 55 * 16 && g.ring_in == 53 * 16 && g.tick_major == 9 * 16 &&
                        g.tick_minor == 6 * 16 && g.minute_r == 44 * 16 && g.hour_r == 492 && g.hub == 48);
    free(a); free(b); free(buf); free(packed);
  }
}

/* ---- 4. hollow, 6. levels ---- */
static void hollow_levels(void)
{
  CHECK(tb_hollow_width(TB_SIZE_L) == 2 && tb_hollow_width(TB_SIZE_XL) == 3 && tb_hollow_width(TB_SIZE_M) == 0);
  for (unsigned size = TB_SIZE_L; size <= TB_SIZE_XL; size++) {
    int o = tb_hollow_width(size), seen = 0;
    for (unsigned i = 0; i < TB_HOLLOW_COPIES; i++) {
      int dx, dy;
      tb_hollow_shift(i, o, &dx, &dy);
      if (i == TB_HOLLOW_COPIES - 1u) { CHECK(dx == 0 && dy == 0); continue; }
      CHECK((dx == 0 || dx == o || dx == -o) && (dy == 0 || dy == o || dy == -o) && (dx || dy));
      seen |= 1 << ((dx / o + 1) * 3 + dy / o + 1);
    }
    CHECK(seen == 0x1ef);   /* all eight directions, not the centre */
  }
  /* B4: [style][M, L, XL], 2 full, 1 high, 0 not drawn (falls back to pixel M: full). */
  static const uint8_t want[8][3] = {
    {0, 0, 0}, {2, 1, 1}, {2, 2, 1}, {0, 2, 2}, {2, 1, 1}, {1, 1, 1}, {2, 2, 2}, {0, 2, 2},
  };
  for (unsigned s = TB_STYLE_SOLID; s <= TB_STYLE_ANALOGUE; s++)
    for (unsigned z = TB_SIZE_M; z <= TB_SIZE_XL; z++) {
      TBClockPick p = tb_clock_resolve(s, z);
      unsigned w = want[s][z - 1] ? want[s][z - 1] : 2u;
      CHECK(tb_clock_level(p) == w);
    }
  for (unsigned s = TB_STYLE_SOLID; s <= TB_STYLE_ANALOGUE; s++) CHECK(tb_clock_level(tb_clock_resolve(s, TB_SIZE_S)) == TB_CLOCK_LEVEL_FULL);
  /* Main's clock today (pixel, L) stays high. */
  CHECK(tb_clock_level(tb_clock_resolve(TB_STYLE_PIXEL, TB_SIZE_L)) == TB_CLOCK_LEVEL_HIGH);
  CHECK(tb_clock_font_px(TB_SIZE_M) == 48 && tb_clock_font_px(TB_SIZE_L) == 72 && tb_clock_font_px(TB_SIZE_XL) == 96);
}

int main(int argc, char **argv)
{
  sizing();
  strip();
  tables();
  analogue(argc > 1 ? argv[1] : NULL);
  hollow_levels();
  printf(fails ? "FAILED %d of %d checks\n" : "board_v2_clock_test: all %2$d checks passed\n", fails, checks);
  return fails != 0;
}
