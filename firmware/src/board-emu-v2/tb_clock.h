#ifndef TIO_TB_CLOCK_H
#define TIO_TB_CLOCK_H
/* EMU-ONLY board, stage 3b (BUILD-STAGE3.md Part B; DESIGN.md sections 14 and 18.7): the pure rules of the seven clock
 * styles at four sizes. No stock call and no LVGL here (tb_clock.c draws); host-tested in tests/board_v2_clock_test.c.
 *
 * - Which style and size is drawn (B3): S is always pixel digits; hollow and analogue are refused at M and fall back to
 *   pixel digits of that size; a style 0 or an unknown style reads as pixel.
 * - The size from a block's rectangle (B5): the largest size whose "13:47" fits with 8 px to spare in width and in height,
 *   with the design's sizes below (tb_clock_dims), and whose widest time (the box over every digit at each place, which
 *   placement centres: tb_clock_box_dims) fits inside the rectangle itself, so no time draws into the gutter; S when not
 *   even M fits. tb_clock.c measures the stock vector fonts at run time and steps down a size when the measured clock does
 *   not fit (tb_clock_fit_from).
 * - Levels (B4), the hollow overdraw (eight green copies shifted by the outline width, then one black on top) and the
 *   analogue face (B3): a ring, twelve ticks, two hands and a hub drawn into an 8-bit buffer in fixed point, from a table
 *   of 60 sine values; no floating point. Each pixel is sampled at 2 x 2 points (B3's supersampling follow-up, since the
 *   first build's hands were ragged): its gray is the level times the share of points inside. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "tb_strip.h"

#define TB_CLOCK_SPARE 8                 /* a clock block's clock fits its rectangle with this much to spare, each way */
#define TB_CLOCK_LEVEL_FULL 2u           /* tb_clock_level: the lens-full and lens-high levels (TB_LVL_FULL, TB_LVL_HIGH) */
#define TB_CLOCK_LEVEL_HIGH 1u
#define TB_HOLLOW_COPIES 9u              /* eight green copies and the black one, last */

/* A clock as it is drawn: a style (TB_STYLE_SOLID .. TB_STYLE_ANALOGUE) and a size (TB_SIZE_S .. TB_SIZE_XL). */
typedef struct { uint8_t style, size; } TBClockPick;

/* B3: the style and size drawn for a requested pair. */
static inline TBClockPick tb_clock_resolve(unsigned style, unsigned size)
{
  TBClockPick p;
  if (style < TB_STYLE_SOLID || style > TB_STYLE_ANALOGUE) style = TB_STYLE_PIXEL;
  if (size > TB_SIZE_XL) size = TB_SIZE_XL;
  if (size == TB_SIZE_S || (size == TB_SIZE_M && (style == TB_STYLE_HOLLOW || style == TB_STYLE_ANALOGUE))) style = TB_STYLE_PIXEL;
  p.style = (uint8_t)style;
  p.size = (uint8_t)size;
  return p;
}
/* A clock block's style byte: 0 is Main's style. */
static inline unsigned tb_clock_block_style(unsigned arg, unsigned main_style)
{
  return arg == TB_STYLE_MAIN ? main_style : arg;
}
/* Main's clock from its record (style, size); no record: stage 1's pixel L. */
static inline TBClockPick tb_clock_main_pick(const uint8_t *strip)
{
  return tb_clock_resolve(strip ? strip[TB_REC_MAIN_CLOCK] : TB_STYLE_PIXEL, strip ? strip[TB_REC_MAIN_CLOCK_SIZE] : TB_SIZE_L);
}
/* B5: an XL clock on Main leaves one text row (row B is not drawn; row A holds the higher-priority line). So does an
 * analogue face at L: 84 px high with its lowest ink at y 204, its ring reaches y 122, inside row B's 24 px text (y 100 to
 * 124, descenders included). strip: a checked record, or NULL (pixel L: two rows). */
static inline bool tb_clock_main_one_row(const uint8_t *strip)
{
  TBClockPick p = tb_clock_main_pick(strip);
  return p.size == TB_SIZE_XL || p.style == TB_STYLE_ANALOGUE;
}
static inline bool tb_clock_vector(unsigned style)
{
  return style == TB_STYLE_SOLID || style == TB_STYLE_THIN || style == TB_STYLE_HOLLOW;
}

/* B5: the design's size of "13:47" (w x h, px) for a drawn pair; the analogue face is square. False for a pair that is
 * never drawn (hollow M, analogue M, any style but pixel at S). The pixel, segment and dot-matrix numbers are the
 * generated tables' own ink (tests/board_v2_clock_test.c checks them against font_tables.inc). */
static inline bool tb_clock_dims(TBClockPick p, int *w, int *h)
{
  static const uint8_t dims[TB_STYLE_ANALOGUE + 1][3][2] = {   /* [style][M, L, XL] = {w, h}; 0: not offered */
    {{0, 0}, {0, 0}, {0, 0}},
    {{102, 34}, {153, 53}, {200, 70}},   /* solid */
    {{97, 34}, {146, 53}, {195, 70}},    /* thin */
    {{0, 0}, {185, 57}, {249, 76}},      /* hollow */
    {{116, 32}, {174, 48}, {232, 64}},   /* pixel */
    {{93, 34}, {143, 51}, {190, 68}},    /* segment */
    {{95, 27}, {166, 47}, {213, 60}},    /* dot matrix */
    {{0, 0}, {84, 84}, {112, 112}},      /* analogue */
  };
  if (p.style > TB_STYLE_ANALOGUE || p.size > TB_SIZE_XL) return false;
  if (p.size == TB_SIZE_S) {
    if (p.style != TB_STYLE_PIXEL) return false;
    *w = 58; *h = 16;
    return true;
  }
  const uint8_t *d = dims[p.style][p.size - TB_SIZE_M];
  if (!d[1]) return false;
  *w = d[0];
  *h = d[1];
  return true;
}
/* The box over every digit at each place of "HH:MM" (the clock's widest time; placement centres this box) for a drawn
 * pair. The segment and dot-matrix "1" sits right in its box, so their "00:00" is wider than "13:47"; the pixel digits
 * all fill their box, so it equals tb_clock_dims (tests/board_v2_clock_test.c checks both against font_tables.inc). For
 * the vector styles the design gives only "13:47"; tb_clock.c measures their box at run time. */
static inline bool tb_clock_box_dims(TBClockPick p, int *w, int *h)
{
  static const uint8_t wide[2][3] = {{108, 166, 220}, {99, 173, 222}};   /* segment, dot matrix: [M, L, XL] */
  if (!tb_clock_dims(p, w, h)) return false;
  if ((p.style == TB_STYLE_SEGMENT || p.style == TB_STYLE_DOTS) && p.size >= TB_SIZE_M)
    *w = wide[p.style - TB_STYLE_SEGMENT][p.size - TB_SIZE_M];
  return true;
}
static inline bool tb_clock_fits(int w, int h, int rw, int rh)
{
  return w + TB_CLOCK_SPARE <= rw && h + TB_CLOCK_SPARE <= rh;
}
/* The widest time stays inside the rectangle (no spare asked: B5's 8 px is for "13:47"). */
static inline bool tb_clock_box_fits(int bw, int bh, int rw, int rh)
{
  return bw <= rw && bh <= rh;
}
/* A drawn pair fits rw x rh by the design's sizes: "13:47" with 8 px to spare, the widest time inside. */
static inline bool tb_clock_pair_fits(TBClockPick p, int rw, int rh)
{
  int w, h, bw, bh;
  return tb_clock_dims(p, &w, &h) && tb_clock_fits(w, h, rw, rh) && tb_clock_box_dims(p, &bw, &bh) &&
         tb_clock_box_fits(bw, bh, rw, rh);
}
/* B5: the largest size from `from` down whose drawn pair fits rw x rh by the design's sizes; S when none does. */
static inline TBClockPick tb_clock_fit_from(unsigned style, int rw, int rh, unsigned from)
{
  for (int size = (int)(from > TB_SIZE_XL ? TB_SIZE_XL : from); size >= TB_SIZE_M; size--) {
    TBClockPick p = tb_clock_resolve(style, (unsigned)size);
    if (tb_clock_pair_fits(p, rw, rh)) return p;
  }
  return tb_clock_resolve(TB_STYLE_PIXEL, TB_SIZE_S);
}
static inline TBClockPick tb_clock_fit(unsigned style, int rw, int rh)
{
  return tb_clock_fit_from(style, rw, rh, TB_SIZE_XL);
}

/* B4: the level of a drawn pair (TB_CLOCK_LEVEL_FULL or TB_CLOCK_LEVEL_HIGH). S is full. */
static inline unsigned tb_clock_level(TBClockPick p)
{
  static const uint8_t full[TB_STYLE_ANALOGUE + 1] = {   /* bit (size - M) set: full; clear: high */
    0, 1u, 3u, 7u, 1u, 0u, 7u, 7u,                        /* solid M; thin M, L; hollow; pixel M; segment none; dots; analogue */
  };
  if (p.size == TB_SIZE_S) return TB_CLOCK_LEVEL_FULL;
  if (p.style > TB_STYLE_ANALOGUE || p.size > TB_SIZE_XL) return TB_CLOCK_LEVEL_HIGH;
  return full[p.style] >> (p.size - TB_SIZE_M) & 1u ? TB_CLOCK_LEVEL_FULL : TB_CLOCK_LEVEL_HIGH;
}

/* B3: the stock vector font size of a vector style (solid, thin, hollow): 48, 72 and 96 px for M, L and XL. */
static inline int tb_clock_font_px(unsigned size)
{
  return size == TB_SIZE_M ? 48 : size == TB_SIZE_L ? 72 : size == TB_SIZE_XL ? 96 : 0;
}
/* The hollow outline width: 2 px at L, 3 px at XL (M is refused, S is pixel). */
static inline int tb_hollow_width(unsigned size)
{
  return size == TB_SIZE_L ? 2 : size == TB_SIZE_XL ? 3 : 0;
}
/* Copy i of a hollow clock (0..8): the shift of the eight green copies, in the eight directions, and (0, 0) for copy 8,
 * the black one, which is made last. */
static inline void tb_hollow_shift(unsigned i, int o, int *dx, int *dy)
{
  static const int8_t d[TB_HOLLOW_COPIES][2] = {{-1, -1}, {0, -1}, {1, -1}, {-1, 0}, {1, 0}, {-1, 1}, {0, 1}, {1, 1}, {0, 0}};
  if (i >= TB_HOLLOW_COPIES) i = TB_HOLLOW_COPIES - 1u;
  *dx = d[i][0] * o;
  *dy = d[i][1] * o;
}

/* ---- the analogue face (B3) ---- */
/* The face's side: 84 px at L, 112 px at XL (M is refused, S is pixel). */
static inline int tb_analog_px(unsigned size)
{
  return size == TB_SIZE_L ? 84 : size == TB_SIZE_XL ? 112 : 0;
}
#define TB_AN_INSET 1                    /* the ring's outer edge is 1 px inside the face: the face's ink is rows and
                                            columns 1 .. d - 2 (tests/board_v2_clock_test.c) */
#define TB_AN_Q 16                       /* coordinates in 1/16 px */
#define TB_AN_ONE 16384                  /* the sine table's 1.0 */
/* sin(6 k degrees) for k = 0..59, times TB_AN_ONE, rounded. */
static inline int32_t tb_an_sin(unsigned k)
{
  static const int16_t s[60] = {
    0, 1713, 3406, 5063, 6664, 8192, 9630, 10963, 12176, 13255, 14189, 14968, 15582, 16026, 16294,
    16384, 16294, 16026, 15582, 14968, 14189, 13255, 12176, 10963, 9630, 8192, 6664, 5063, 3406, 1713,
    0, -1713, -3406, -5063, -6664, -8192, -9630, -10963, -12176, -13255, -14189, -14968, -15582, -16026, -16294,
    -16384, -16294, -16026, -15582, -14968, -14189, -13255, -12176, -10963, -9630, -8192, -6664, -5063, -3406, -1713,
  };
  return s[k % 60u];
}
/* The face's geometry for a side of d px, all in 1/16 px from the face's top-left. The ring is 2 px wide, 1 px inside the
 * edge; the twelve ticks are 2 px wide and run inward from the ring's inner edge, 9 px for 12, 3, 6 and 9 and 6 px for the
 * others at 112 px, scaled with the face; the minute hand is 3 px wide and reaches to 12 px from the edge (scaled); the
 * hour hand is 4 px wide and 55 % of the radius long; the hub has a radius of 3 px. */
typedef struct { int32_t c, ring_out, ring_in, tick_major, tick_minor, minute_r, hour_r, hub; } TBAnGeom;
static inline TBAnGeom tb_an_geom(int d)
{
  TBAnGeom g;
  g.c = d * TB_AN_Q / 2;
  g.ring_out = g.c - TB_AN_Q;
  g.ring_in = g.ring_out - 2 * TB_AN_Q;
  g.tick_major = (9 * d * TB_AN_Q + 56) / 112;
  g.tick_minor = (6 * d * TB_AN_Q + 56) / 112;
  g.minute_r = g.c - (12 * d * TB_AN_Q + 56) / 112;
  g.hour_r = 55 * g.c / 100;
  g.hub = 3 * TB_AN_Q;
  return g;
}
/* 2 x 2 supersampling: the four sample points of a pixel, at a quarter and three quarters of its side (1/16 px), and the
 * gray of a pixel with n of them inside at level v (all four: v; never darker than what the pixel already holds). */
#define TB_AN_SUB_LO (TB_AN_Q / 4)
#define TB_AN_SUB_HI (3 * TB_AN_Q / 4)
static inline void tb_an_put(uint8_t *px, unsigned n, uint8_t v)
{
  uint8_t g = (uint8_t)((unsigned)v * n / 4u);   /* n <= 4: a shift, no division helper */
  if (g > *px) *px = g;
}
/* Whether the point (px, py) lies within hw of the segment a..b (a capsule). Integer only and no division (the module
 * links no 64-bit division helper): beyond an end the distance is to that end; between the ends, dist^2 * |b - a|^2 =
 * cross^2. */
static inline bool tb_an_in_capsule(int64_t px, int64_t py, int32_t ax, int32_t ay, int32_t dx, int32_t dy, int64_t l2, int64_t r2)
{
  int64_t t = (px - ax) * dx + (py - ay) * dy;
  if (t <= 0 || !l2) return (px - ax) * (px - ax) + (py - ay) * (py - ay) <= r2;
  if (t >= l2) return (px - ax - dx) * (px - ax - dx) + (py - ay - dy) * (py - ay - dy) <= r2;
  int64_t cr = (px - ax) * dy - (py - ay) * dx;
  return cr * cr <= r2 * l2;
}
/* The capsule of width w px around the segment a..b drawn at v into the d x d face, each pixel by its share of points. */
static inline void tb_an_line(uint8_t *buf, int stride, int d, int32_t ax, int32_t ay, int32_t bx, int32_t by, int w, uint8_t v)
{
  int32_t hw = w * TB_AN_Q / 2, dx = bx - ax, dy = by - ay;
  int64_t l2 = (int64_t)dx * dx + (int64_t)dy * dy, r2 = (int64_t)hw * hw;
  int32_t lo_x = (ax < bx ? ax : bx) - hw, hi_x = (ax > bx ? ax : bx) + hw;
  int32_t lo_y = (ay < by ? ay : by) - hw, hi_y = (ay > by ? ay : by) + hw;
  int x0 = lo_x / TB_AN_Q - 1, x1 = hi_x / TB_AN_Q + 1, y0 = lo_y / TB_AN_Q - 1, y1 = hi_y / TB_AN_Q + 1;
  if (x0 < 0) x0 = 0;
  if (y0 < 0) y0 = 0;
  if (x1 > d - 1) x1 = d - 1;
  if (y1 > d - 1) y1 = d - 1;
  for (int y = y0; y <= y1; y++)
    for (int x = x0; x <= x1; x++) {
      unsigned n = 0;
      for (unsigned s = 0; s < 4u; s++) {
        int64_t px = x * TB_AN_Q + (s & 1u ? TB_AN_SUB_HI : TB_AN_SUB_LO), py = y * TB_AN_Q + (s & 2u ? TB_AN_SUB_HI : TB_AN_SUB_LO);
        n += tb_an_in_capsule(px, py, ax, ay, dx, dy, l2, r2);
      }
      if (n) tb_an_put(&buf[y * stride + x], n, v);
    }
}
/* The point at radius r (1/16 px) from the centre in minute direction k (0 = 12 o'clock, clockwise). */
static inline void tb_an_point(const TBAnGeom *g, unsigned k, int32_t r, int32_t *x, int32_t *y)
{
  *x = g->c + r * tb_an_sin(k) / TB_AN_ONE;              /* |r * sin| < 2^31: r is at most 56 px in 1/16 px */
  *y = g->c - r * tb_an_sin(k + 15u) / TB_AN_ONE;
}
/* The hour hand's direction: hour x 5 + minute / 12, in minutes of the dial. */
static inline unsigned tb_an_hour_k(unsigned hour, unsigned minute) { return (hour % 12u) * 5u + (minute % 60u) / 12u; }
/* The face for hour:minute into a d x d buffer with rows of stride bytes: cleared to 0, then everything drawn at v. */
static inline void tb_analog_draw(uint8_t *buf, int stride, int d, unsigned hour, unsigned minute, uint8_t v)
{
  TBAnGeom g = tb_an_geom(d);
  int64_t out2 = (int64_t)g.ring_out * g.ring_out, in2 = (int64_t)g.ring_in * g.ring_in, hub2 = (int64_t)g.hub * g.hub;
  for (int y = 0; y < d; y++)
    for (int x = 0; x < stride; x++) buf[y * stride + x] = 0;
  for (int y = 0; y < d; y++)
    for (int x = 0; x < d; x++) {
      unsigned n = 0;
      for (unsigned s = 0; s < 4u; s++) {
        int64_t ex = x * TB_AN_Q + (s & 1u ? TB_AN_SUB_HI : TB_AN_SUB_LO) - g.c;
        int64_t ey = y * TB_AN_Q + (s & 2u ? TB_AN_SUB_HI : TB_AN_SUB_LO) - g.c, r2 = ex * ex + ey * ey;
        n += (r2 >= in2 && r2 < out2) || r2 <= hub2;
      }
      if (n) tb_an_put(&buf[y * stride + x], n, v);
    }
  for (unsigned k = 0; k < 60u; k += 5u) {
    int32_t ax, ay, bx, by, len = k % 15u ? g.tick_minor : g.tick_major;
    tb_an_point(&g, k, g.ring_in - len + TB_AN_Q, &ax, &ay);   /* the capsule's round end reaches len px in */
    tb_an_point(&g, k, g.ring_in, &bx, &by);
    tb_an_line(buf, stride, d, ax, ay, bx, by, 2, v);
  }
  int32_t hx, hy, mx, my;
  tb_an_point(&g, tb_an_hour_k(hour, minute), g.hour_r - 2 * TB_AN_Q, &hx, &hy);       /* 4 px wide: tip at hour_r */
  tb_an_line(buf, stride, d, g.c, g.c, hx, hy, 4, v);
  tb_an_point(&g, minute % 60u, g.minute_r - 3 * TB_AN_Q / 2, &mx, &my);              /* 3 px wide: tip at minute_r */
  tb_an_line(buf, stride, d, g.c, g.c, mx, my, 3, v);
}
#endif
