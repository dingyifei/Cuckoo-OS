#ifndef TIO_TB_MAINLAY_H
#define TIO_TB_MAINLAY_H
/* EMU-ONLY board, stage 4c (BUILD-STAGE4.md Part C, sections C3, C5 and C6): the automatic Main's layout, pure. It turns
 * (the record, what is relevant now, the clock's measured box) into rectangles: the clock, the 12-hour mark, the date, the
 * lines in the four text rows, the chips in the status row and the two slots. No stock call, no LVGL, nothing allocates;
 * host-tested in tests/board_v2_mainlay_test.c against tables generated from the design script
 * (design/make_main_and_clock.py main_slots and assign, private notes) with C3's three exceptions applied.
 *
 * The rules, from the design script where Part C defers to it:
 * - Rows: text rows at y 62, 100, 138, 176 (28 px boxes, 38 px pitch); a full row is x 40..500, a half row 224 px (x 40..264
 *   or x 276..500). Each clock position leaves a list of rows, from the highest priority's place to the lowest (C3 table).
 * - Lines, highest priority first: next turn, timer, event countdown, next event, top to-do, now playing. One per row while
 *   they fit; then full rows split into halves, starting with the row of the lowest priority; what still does not fit is
 *   dropped, lowest priority first (design assign()). Stage 3b's code wins for the bottom band with an XL clock or an
 *   analogue face: its one row holds the highest-priority line and nothing splits (BUILD.md, differences).
 * - Chips, highest first: timer (only with no line row at all, C5), countdown chip, turn chip (C5's other two chip forms),
 *   glasses battery, recording, link lost, notification count, weather, phone battery, do-not-disturb. From x 500 inward,
 *   14 px apart, in a 150 px budget (a top-band clock and 14 px come off it first); a chip that does not fit at the right
 *   goes after the date and 14 px when it ends by x 190, else it is dropped and the next is tried.
 * - The corners (fix round, S1): a row half the clock's box itself meets is taken out of the corner's list (only an analogue
 *   face's box meets one; every digit clock keeps the design's list), and Beside clock (7) is the clock's half of the rows
 *   it leaves of its two.
 * - Slots (C5): the clock, then the filled slots, then the lines flow into the rows and half rows no slot covers. A slot id
 *   the position does not have, a block that does not fit its region, a block type that only stage 4b draws: ignored (and
 *   traced by the caller), costing nothing.
 * - The date under the clock (format bit 2) is laid out after the slots: where it would meet a drawn slot it stays in the
 *   status row (fix round, S2; traced), as where there is no room under the clock.
 * - The route rule (header flags bit 3): while the turn line is relevant only the turn line and the clock's own parts are
 *   drawn; the other lines and the slot blocks hide, chips stay.
 * - The clock hidden (items bit 14): no clock, four full rows, the whole chip budget, slots 8 and 9.
 * C6: tb_auto_stops and tb_rect_groups are the two names stage 4b's click and selection use on the automatic Main. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "tb_layout.h"
#include "tb_strip.h"
#include "tb_select.h"
#include "tb_clock.h"
#include "tb_check.h"

#define TB_ML_ROWS 4u
#define TB_ML_ROW_Y0 62
#define TB_ML_PITCH 38
#define TB_ML_HALF 224
#define TB_ML_RIGHT_X (TB_CORE_X1 - TB_ML_HALF)          /* 276: a right half row */
#define TB_ML_LEFT_END (TB_CORE_X0 + TB_ML_HALF)          /* 264: a left half row's end */
#define TB_ML_CENTRE_X 270                               /* the bottom band and the centre: the clock centred on x 270 */
#define TB_ML_CENTRE_Y 135                               /* the centre and the left column: centred on y 135 */
#define TB_ML_LOW_INK 204                                /* the bottom positions: the clock's lowest ink */
#define TB_ML_CORNER_TOP 66                              /* the top corners: the clock's top */
#define TB_ML_COLUMN_DATE_UP 16                          /* the left column: 16 px higher with the date under it */
#define TB_ML_TOP_CLOCK_Y 22                             /* the top band: the S clock's top (design main_auto) */
#define TB_ML_CENTRE_PAD 6                               /* the centre: a row the box plus 6 px reaches into is removed */
#define TB_ML_DATE_UNDER_DY 10                           /* the date under the clock: 10 px below its box ... */
#define TB_ML_DATE_UNDER_W 220                           /* ... centred on it, in a 220 px box */
#define TB_ML_MARK_GAP 8                                 /* the 12-hour mark: 8 px right of the clock's box ... */
#define TB_ML_ASCENT 20                                  /* ... its baseline on the lowest ink: lat24's line 24 - base 4 */
#define TB_ML_MARK_LIMIT 532                             /* a mark right of the box must end by x 532 (lens 540 - 8) */
#define TB_ML_SLOT_GUT 12                                /* slot tiles: 12 px gutters; the centre's side slots: 12 px off the box */
#define TB_ML_CENTRE_SLOT_Y 102                          /* the centre's side slots: y 102 to 168 */
#define TB_ML_CENTRE_SLOT_H 66
#define TB_ML_TILE_MIN_W 106                             /* a tile needs 106 x 28; a region narrower than 106 px holds nothing */
#define TB_ML_TILE_MIN_H 28
#define TB_ML_STOPS_MAX 8u                               /* two slots of at most four tiles */
#define TB_ML_SLOTS 2u
static inline int tb_ml_row_y(unsigned r) { return TB_ML_ROW_Y0 + TB_ML_PITCH * (int)r; }

/* Main's item switches past stage 1's four (tb_strip.h TB_ITEM_*), one bit each (C4). Bits 11 to 13 have no source yet. */
enum { TB_ITEM_TURN = 1u << 4, TB_ITEM_TIMER = 1u << 5, TB_ITEM_SOON = 1u << 6, TB_ITEM_LINK = 1u << 7, TB_ITEM_REC = 1u << 8,
       TB_ITEM_PLAY = 1u << 9, TB_ITEM_WEATHER = 1u << 10, TB_ITEM_NOTIF = 1u << 11, TB_ITEM_PHONE = 1u << 12,
       TB_ITEM_DND = 1u << 13 };
/* The route rule: header flags bit 3 (default on). */
#define TB_FLAG_ROUTE 0x08u

/* Lines and chips, each enum in priority order (highest first). */
enum { TB_LN_TURN, TB_LN_TIMER, TB_LN_SOON, TB_LN_EVENT, TB_LN_TODO, TB_LN_PLAY, TB_LINES };
enum { TB_CH_TIMER, TB_CH_SOON, TB_CH_TURN, TB_CH_BATT, TB_CH_REC, TB_CH_LINK, TB_CH_NOTIF, TB_CH_WEATHER, TB_CH_PHONE,
       TB_CH_DND, TB_CHIPS };
/* The tail's live_set (C8): one bit per line and chip placed now, lines first. */
#define TB_ML_LINE_BIT(i) ((uint16_t)(1u << (i)))
#define TB_ML_CHIP_BIT(i) ((uint16_t)(1u << (TB_LINES + (i))))
_Static_assert(TB_LINES + TB_CHIPS == 16, "live_set holds one bit per line and chip");
/* Chip widths (C3): a 24 px icon and, for some, a value 4 px after it. The countdown and turn chips (C5, no width in C3):
 * the calendar icon and up to three columns of minutes; the nav icon and up to six columns of distance. The battery's "100%"
 * extends 12 px into the 14 px gap and is never laid out again (tb_ml_chip_ext, stage 1); the weather value always fits its
 * three columns (tb_live.h tb_wx_text: "-12" and "100" drop the degree sign, fix round S3). */
static inline int tb_ml_chip_w(unsigned c)
{
  static const uint8_t w[TB_CHIPS] = {88, 64, 100, 64, 24, 24, 40, 64, 64, 24};
  return c < TB_CHIPS ? w[c] : 0;
}
#define TB_ML_CHIP_ZONE 150
#define TB_ML_CHIP_GAP 14
#define TB_ML_CHIP_LEFT_END 190
#define TB_ML_CHIP_RIGHT_X0 350                          /* the right zone's left end: x 190..350 is the pager's (C3, C9.3) */

/* Slot ids (DESIGN.md section 16, the record's slot byte 0) and what became of a slot. */
enum { TB_SLOT_NONE, TB_SLOT_UPPER, TB_SLOT_LEFT_OF, TB_SLOT_RIGHT_OF, TB_SLOT_TOP_ROW, TB_SLOT_BOTTOM_ROW, TB_SLOT_SIDE,
       TB_SLOT_BESIDE, TB_SLOT_LEFT_HALF, TB_SLOT_RIGHT_HALF };
enum { TB_SLOT_EMPTY,      /* slot byte 0 */
       TB_SLOT_DRAWN,      /* filled and drawn */
       TB_SLOT_ROUTE,      /* filled, hidden by the route rule */
       TB_SLOT_NO_ID,      /* an id the clock position does not have */
       TB_SLOT_ROW_GONE,   /* the centre's top or bottom row, removed by the clock's box (C5: as an id the position lacks) */
       TB_SLOT_NO_FIT,     /* the block does not fit its region */
       TB_SLOT_LATER };    /* stage 4c alone: a block type that only stage 4b draws (C6.3); with 4b merged, only a kind the board
                              does not know (never in a checked record) */
/* What fell back (C3: each is traced). */
enum { TB_MLT_TOP_S = 1u << 0,        /* a top-band clock asked for another style or size: pixel S */
       TB_MLT_S_TO_M = 1u << 1,       /* S asked for outside the top band: M */
       TB_MLT_RESOLVE = 1u << 2,      /* hollow M or analogue M: pixel M (3b) */
       TB_MLT_STEP = 1u << 3,         /* a column or corner clock wider than 224 px stepped down */
       TB_MLT_CENTRE_ROW = 1u << 4,   /* the centre clock's box removed a row */
       TB_MLT_DATE_STATUS = 1u << 5,  /* "date under the clock" kept in the status row (no room under this position) */
       TB_MLT_DATE_ROW = 1u << 6,     /* the date under the clock removed a row */
       TB_MLT_MARK_LEFT = 1u << 7,    /* the 12-hour mark went left of the box */
       TB_MLT_MARK_NONE = 1u << 8,    /* the 12-hour mark had no room */
       TB_MLT_LINE_DROP = 1u << 9,    /* a relevant line was dropped */
       TB_MLT_CHIP_DROP = 1u << 10,   /* a relevant chip was dropped */
       TB_MLT_LIVE_CHIP = 1u << 11,   /* a live line became its chip (C5: no line row at all) */
       TB_MLT_BOX = 1u << 12,         /* the clock's box could not be had: pixel of the size */
       TB_MLT_CORNER_ROW = 1u << 13,  /* a corner clock's box took a row half (fix round S1: an analogue face) */
       TB_MLT_DATE_SLOT = 1u << 14 }; /* "date under the clock" would meet a drawn slot: kept in the status row (S2) */

/* ---- the clock: which style and size is drawn, and where (C3) ---- */
/* The clock's widest-time box for a drawn pair, w x h px, as the caller measures it; it may change p (a style that cannot be
 * drawn becomes pixel of the size, as tb_clock.c does). False when no box can be had. */
typedef bool (*TBMLBox)(void *ctx, TBClockPick *p, int *w, int *h);
/* The design's sizes (tb_clock_box_dims; an analogue face's ink is d - 2: TB_AN_INSET): the pure tests' box and the stand-in
 * when nothing can be measured. */
static inline bool tb_ml_design_box(void *ctx, TBClockPick *p, int *w, int *h)
{
  (void)ctx;
  if (p->style == TB_STYLE_ANALOGUE) { int d = tb_analog_px(p->size); *w = *h = d - 2 * TB_AN_INSET; return d > 0; }
  return tb_clock_box_dims(*p, w, h);
}
static inline bool tb_ml_column(unsigned pos)
{
  return pos == TB_POS_LEFT || pos == TB_POS_TOP_LEFT || pos == TB_POS_TOP_RIGHT || pos == TB_POS_BOTTOM_LEFT ||
         pos == TB_POS_BOTTOM_RIGHT;
}
/* The clock Main draws for a record and its box (*w x *h): the top band draws pixel S; S elsewhere draws M; 3b's rules
 * (tb_clock_resolve); in a column or a corner a box wider than 224 px steps down a size until it fits. */
static inline TBClockPick tb_ml_clock(const uint8_t *rec, TBMLBox box, void *ctx, int *w, int *h, uint16_t *trace)
{
  unsigned style = rec ? rec[TB_REC_MAIN_CLOCK] : TB_STYLE_PIXEL, size = rec ? rec[TB_REC_MAIN_CLOCK_SIZE] : TB_SIZE_L;
  unsigned pos = rec ? rec[TB_REC_MAIN_CLOCK + 2] : TB_POS_BOTTOM;
  TBClockPick p;
  *w = *h = 0;
  if (pos == TB_POS_TOP) {
    if (style != TB_STYLE_PIXEL || size != TB_SIZE_S) *trace |= TB_MLT_TOP_S;
    p = tb_clock_resolve(TB_STYLE_PIXEL, TB_SIZE_S);
    if (!box(ctx, &p, w, h)) { *trace |= TB_MLT_BOX; (void)tb_ml_design_box(ctx, &p, w, h); }
    return p;
  }
  if (size == TB_SIZE_S) { size = TB_SIZE_M; *trace |= TB_MLT_S_TO_M; }
  p = tb_clock_resolve(style, size);
  if (p.style != style && style >= TB_STYLE_SOLID && style <= TB_STYLE_ANALOGUE) *trace |= TB_MLT_RESOLVE;
  for (;;) {
    TBClockPick asked = p;
    if (!box(ctx, &p, w, h)) {
      *trace |= TB_MLT_BOX;
      p = tb_clock_resolve(TB_STYLE_PIXEL, asked.size);
      if (!box(ctx, &p, w, h)) (void)tb_ml_design_box(ctx, &p, w, h);
    }
    if (!tb_ml_column(pos) || *w <= TB_ML_HALF || p.size <= TB_SIZE_M) break;
    *trace |= TB_MLT_STEP;
    p = tb_clock_resolve(style, p.size - 1u);
  }
  return p;
}
/* The top-left of the clock's box (w x h) for a position (design main_slots; the bottom band keeps 3b's lowest ink y 204). */
static inline TBRect tb_ml_clock_at(unsigned pos, int w, int h, bool date_under)
{
  TBRect r = {0, 0, (int16_t)w, (int16_t)h};
  switch (pos) {
    case TB_POS_CENTRE: r.x = (int16_t)((TB_W - w) / 2); r.y = (int16_t)(TB_ML_CENTRE_Y - h / 2); break;
    case TB_POS_LEFT:
      r.x = (int16_t)(TB_CORE_X0 + (TB_ML_HALF - w) / 2);
      r.y = (int16_t)(TB_ML_CENTRE_Y - h / 2 - (date_under ? TB_ML_COLUMN_DATE_UP : 0));
      break;
    case TB_POS_TOP_LEFT: r.x = TB_CORE_X0; r.y = TB_ML_CORNER_TOP; break;
    case TB_POS_TOP_RIGHT: r.x = (int16_t)(TB_CORE_X1 - w); r.y = TB_ML_CORNER_TOP; break;
    case TB_POS_BOTTOM_LEFT: r.x = TB_CORE_X0; r.y = (int16_t)(TB_ML_LOW_INK - h); break;
    case TB_POS_BOTTOM_RIGHT: r.x = (int16_t)(TB_CORE_X1 - w); r.y = (int16_t)(TB_ML_LOW_INK - h); break;
    case TB_POS_TOP: r.x = (int16_t)(TB_CORE_X1 - w); r.y = TB_ML_TOP_CLOCK_Y; break;
    default: r.x = (int16_t)((TB_W - w) / 2); r.y = (int16_t)(TB_ML_LOW_INK - h); break;   /* the bottom band */
  }
  return r;
}

/* ---- rows ---- */
/* A row of the list: its index and which halves it holds (bit 0 left, bit 1 right; 3 = a full row, which may split). */
typedef struct { uint8_t r, halves; } TBMLRow;
#define TB_ML_FULL 3u
#define TB_ML_LEFT 1u
#define TB_ML_RIGHT 2u
/* The rows a position leaves (C3 table), from the highest priority's place to the lowest. one_row: the bottom band with an
 * XL clock or an analogue face (3b). Returns the count. */
static inline unsigned tb_ml_rows(unsigned pos, bool hidden, bool one_row, TBMLRow *out)
{
  static const uint8_t def[8][4][2] = {
    {{1, 3}, {0, 3}, {0, 0}, {0, 0}},   /* bottom band (two rows) */
    {{3, 3}, {0, 3}, {0, 0}, {0, 0}},   /* centre */
    {{3, 2}, {2, 2}, {1, 2}, {0, 2}},   /* left column: right half rows 3, 2, 1, 0 */
    {{3, 3}, {2, 3}, {1, 2}, {0, 2}},   /* top-left */
    {{3, 3}, {2, 3}, {1, 1}, {0, 1}},   /* top-right */
    {{3, 2}, {2, 2}, {1, 3}, {0, 3}},   /* bottom-left */
    {{3, 1}, {2, 1}, {1, 3}, {0, 3}},   /* bottom-right */
    {{3, 3}, {2, 3}, {1, 3}, {0, 3}},   /* top band */
  };
  unsigned p = hidden ? TB_POS_TOP : pos > TB_POS_TOP ? TB_POS_BOTTOM : pos, n = 0;
  if (p == TB_POS_BOTTOM && one_row) { out[0].r = 0; out[0].halves = TB_ML_FULL; return 1; }
  for (unsigned i = 0; i < TB_ML_ROWS; i++) {
    if (!def[p][i][1]) break;
    out[n].r = def[p][i][0]; out[n].halves = def[p][i][1]; n++;
  }
  return n;
}
static inline TBRect tb_ml_half_rect(unsigned r, unsigned halves)
{
  TBRect x = {TB_CORE_X0, (int16_t)tb_ml_row_y(r), TB_CORE_W, TB_TEXT_H};
  if (halves == TB_ML_LEFT) x.w = TB_ML_HALF;
  else if (halves == TB_ML_RIGHT) { x.x = TB_ML_RIGHT_X; x.w = TB_ML_HALF; }
  return x;
}
static inline bool tb_ml_overlap(TBRect a, TBRect b)
{
  return a.w > 0 && b.w > 0 && a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}
/* The halves of row r that a rectangle covers. */
static inline unsigned tb_ml_covers(TBRect s, unsigned r)
{
  int y = tb_ml_row_y(r);
  unsigned h = 0;
  if (s.w <= 0 || s.h <= 0 || s.y >= y + TB_TEXT_H || s.y + s.h <= y) return 0;
  if (s.x < TB_ML_LEFT_END && s.x + s.w > TB_CORE_X0) h |= TB_ML_LEFT;
  if (s.x < TB_CORE_X1 && s.x + s.w > TB_ML_RIGHT_X) h |= TB_ML_RIGHT;
  return h;
}
/* Whether row r keeps half h in the list. */
static inline bool tb_ml_has(const TBMLRow *rows, unsigned n, unsigned r, unsigned h)
{
  for (unsigned i = 0; i < n; i++) if (rows[i].r == r) return (rows[i].halves & h) != 0;
  return false;
}
/* Takes the halves a rectangle covers out of the row list; a row left with no half goes. Returns the new count. */
static inline unsigned tb_ml_rows_minus(TBMLRow *rows, unsigned n, TBRect s)
{
  unsigned k = 0;
  for (unsigned i = 0; i < n; i++) {
    unsigned h = rows[i].halves & ~tb_ml_covers(s, rows[i].r);
    if (h) { rows[k].r = rows[i].r; rows[k].halves = (uint8_t)h; k++; }
  }
  return k;
}
/* Design assign(): one item per row while they fit; then full rows split into halves, from the row of the lowest priority;
 * nosplit (the bottom band's one row, 3b) never splits. Writes up to TB_ML_ROWS * 2 rectangles; returns how many. */
static inline unsigned tb_ml_assign(const TBMLRow *rows, unsigned n, unsigned items, bool nosplit, TBRect *out)
{
  bool split[TB_ML_ROWS] = {false, false, false, false};
  unsigned cap = n, k = 0;
  for (int i = (int)n - 1; !nosplit && cap < items && i >= 0; i--)
    if (rows[i].halves == TB_ML_FULL) { split[i] = true; cap++; }
  for (unsigned i = 0; i < n; i++) {
    if (split[i]) { out[k++] = tb_ml_half_rect(rows[i].r, TB_ML_LEFT); out[k++] = tb_ml_half_rect(rows[i].r, TB_ML_RIGHT); }
    else out[k++] = tb_ml_half_rect(rows[i].r, rows[i].halves);
  }
  return k;
}

/* ---- chips ---- */
/* Packs chips (C3): w[i] in priority order (0: not relevant); x[i] gets its left x or -1. right / budget: the right edge and
 * the budget (a top-band clock and 14 px come off both first); left: where a chip after the date starts. Returns the count. */
static inline unsigned tb_ml_pack(const int *w, unsigned n, int right, int budget, int left, int16_t *x)
{
  unsigned placed = 0;
  for (unsigned i = 0; i < n; i++) {
    x[i] = -1;
    if (!w[i]) continue;
    if (w[i] <= budget) {
      right -= w[i]; x[i] = (int16_t)right; right -= TB_ML_CHIP_GAP; budget -= w[i] + TB_ML_CHIP_GAP; placed++;
    } else if (left + w[i] <= TB_ML_CHIP_LEFT_END) {
      x[i] = (int16_t)left; left += w[i] + TB_ML_CHIP_GAP; placed++;
    }
  }
  return placed;
}
/* Where a chip whose value is drawn wider than its layout width (by ext px, at most 12) goes: a chip at the right keeps its
 * right edge (it grows left into the 14 px gap, as stage 1's "100%" battery chip) unless that would start it left of x 350,
 * the pager's zone (fix round, S3: the battery's "100%" after a countdown chip, at x 358): then it keeps its left edge and grows right into the
 * gap after it (12 of its 14 px, so it meets no chip and no top-band clock); a chip after the date grows right while it still
 * ends by x 190, else left. The layout never changes for it. */
static inline int tb_ml_chip_ext(int x, int w, int ext)
{
  if (ext <= 0) return x;
  if (x >= TB_W / 2) return x - ext >= TB_ML_CHIP_RIGHT_X0 ? x - ext : x;
  return x + w + ext <= TB_ML_CHIP_LEFT_END ? x : x - ext;
}

/* ---- slots ---- */
/* Slot types the board draws in a slot in this build: a clock, the two lists, a shortcut or quick-action tile (stage 3), a
 * row of tiles, and (stage 4 combined, C6.3: stage 4b is merged) stage 4b's date, battery, next event, top to-do, weather
 * and count. In stage 4c alone the last six were ignored as TB_SLOT_LATER; with 4b merged no known kind is. */
static inline bool tb_ml_slot_type_drawn(unsigned kind)
{
  return kind == TB_SLOT_TILE_ROW || kind < TB_BLK_KINDS;
}
typedef struct {
  uint8_t id, kind, state, n;        /* the record's id and kind, TB_SLOT_* state, tiles in a tile row (else 1) */
  uint8_t arg[4];                    /* the record's args */
  TBRect r;                          /* the slot's region (when the position has it) */
  TBRect tile[4];                    /* a tile row's tiles */
} TBMLSlot;

/* ---- the layout ---- */
enum { TB_ML_DATE_NONE, TB_ML_DATE_STATUS, TB_ML_DATE_UNDER };
typedef struct {
  uint8_t lines;                     /* TB_LN_* bits switched on and relevant now (the countdown already replaces its event) */
  uint16_t chips;                    /* TB_CH_* bits switched on (or overriding) and relevant now; the timer, countdown and
                                        turn chips are not inputs: the layout makes them (C5) */
  bool date;                         /* the date shows (its item on, format bit 3 clear) */
  int16_t date_w;                    /* its drawn width in the status row (at most 190) */
  int16_t mark_w;                    /* the 12-hour mark's width ("PM" 24, "下午" 48) */
  TBClockPick pick;                  /* the clock as drawn and its box (tb_ml_clock); ignored when the clock is hidden */
  int16_t box_w, box_h;
} TBMLIn;
typedef struct {
  uint8_t pos;                       /* the record's clock position */
  bool hidden, one_row, route, h12;  /* the clock hidden; the bottom band's one row; the route rule acting; 12-hour */
  TBClockPick pick;
  TBRect clock;                      /* the clock's box (w 0: none) */
  TBRect mark;                       /* the 12-hour mark's text box (w 0: none) */
  uint8_t date_at;                   /* TB_ML_DATE_* */
  TBRect date;                       /* the date's text box (status row: x 40, its width; under the clock: the 220 px box) */
  TBRect line[TB_LINES];             /* each line's rectangle (w 0: not placed) */
  int16_t chip_x[TB_CHIPS];          /* each chip's left x (-1: not placed); its width is tb_ml_chip_w */
  TBMLSlot slot[TB_ML_SLOTS];
  uint16_t live_set;                 /* placed lines and chips (TB_ML_LINE_BIT, TB_ML_CHIP_BIT) */
  uint16_t trace;                    /* TB_MLT_* bits (the caller adds the clock's from tb_ml_clock) */
} TBMainLay;

/* A slot's region for a position (C5 table); false when the position has no such slot (*gone: the centre's top or bottom
 * row, or a corner's Beside rows, were removed by the clock's box). rows: the rows the clock leaves. */
static inline bool tb_ml_slot_region(const TBMainLay *L, const TBMLRow *rows, unsigned nrows, unsigned id, TBRect *r, bool *gone)
{
  unsigned pos = L->hidden ? TB_POS_TOP : L->pos;
  const TBRect c = L->clock;
  *gone = false;
  r->x = r->y = r->w = r->h = 0;
  switch (pos) {
    case TB_POS_BOTTOM:
      if (id != TB_SLOT_UPPER) return false;
      *r = (TBRect){TB_CORE_X0, TB_ML_ROW_Y0, TB_CORE_W, (int16_t)(L->one_row ? TB_TEXT_H : TB_ML_PITCH + TB_TEXT_H)};
      return true;
    case TB_POS_CENTRE:
      if (id == TB_SLOT_LEFT_OF) { *r = (TBRect){TB_CORE_X0, TB_ML_CENTRE_SLOT_Y, (int16_t)(c.x - TB_ML_SLOT_GUT - TB_CORE_X0), TB_ML_CENTRE_SLOT_H}; return true; }
      if (id == TB_SLOT_RIGHT_OF) {
        int x = c.x + c.w + TB_ML_SLOT_GUT;
        *r = (TBRect){(int16_t)x, TB_ML_CENTRE_SLOT_Y, (int16_t)(TB_CORE_X1 - x), TB_ML_CENTRE_SLOT_H};
        return true;
      }
      if (id == TB_SLOT_TOP_ROW || id == TB_SLOT_BOTTOM_ROW) {
        unsigned want = id == TB_SLOT_TOP_ROW ? 0u : 3u;
        for (unsigned i = 0; i < nrows; i++)
          if (rows[i].r == want) { *r = tb_ml_half_rect(want, TB_ML_FULL); return true; }
        *gone = true;
        return false;
      }
      return false;
    case TB_POS_LEFT:
      if (id != TB_SLOT_SIDE) return false;
      *r = (TBRect){TB_ML_RIGHT_X, TB_ML_ROW_Y0, TB_ML_HALF, (int16_t)(3 * TB_ML_PITCH + TB_TEXT_H)};
      return true;
    case TB_POS_TOP_LEFT: case TB_POS_TOP_RIGHT: case TB_POS_BOTTOM_LEFT: case TB_POS_BOTTOM_RIGHT: {
      bool left_clock = pos == TB_POS_TOP_LEFT || pos == TB_POS_BOTTOM_LEFT, top = pos == TB_POS_TOP_LEFT || pos == TB_POS_TOP_RIGHT;
      if (id == TB_SLOT_SIDE) {
        *r = (TBRect){(int16_t)(left_clock ? TB_ML_RIGHT_X : TB_CORE_X0), TB_ML_ROW_Y0, TB_ML_HALF, (int16_t)(3 * TB_ML_PITCH + TB_TEXT_H)};
        return true;
      }
      if (id == TB_SLOT_BESIDE) {
        /* The clock's half of its two rows (2 and 3 at the top, 0 and 1 at the bottom) that the clock's box left (S1): from
         * the row away from the clock (3 or 0) toward it; none left: as a row the position lacks. */
        unsigned half = left_clock ? TB_ML_LEFT : TB_ML_RIGHT, far = top ? 3u : 0u, near = top ? 2u : 1u;
        if (!tb_ml_has(rows, nrows, far, half)) { *gone = true; return false; }
        unsigned lo = far, hi = far;
        if (tb_ml_has(rows, nrows, near, half)) { if (top) lo = near; else hi = near; }
        *r = (TBRect){(int16_t)(left_clock ? TB_CORE_X0 : TB_ML_RIGHT_X), (int16_t)tb_ml_row_y(lo), TB_ML_HALF,
                      (int16_t)(tb_ml_row_y(hi) - tb_ml_row_y(lo) + TB_TEXT_H)};
        return true;
      }
      return false;
    }
    default:   /* the top band, or the clock hidden */
      if (id != TB_SLOT_LEFT_HALF && id != TB_SLOT_RIGHT_HALF) return false;
      *r = (TBRect){(int16_t)(id == TB_SLOT_LEFT_HALF ? TB_CORE_X0 : TB_ML_RIGHT_X), TB_ML_ROW_Y0, TB_ML_HALF,
                    (int16_t)(3 * TB_ML_PITCH + TB_TEXT_H)};
      return true;
  }
}
/* A tile row's tiles in a region: equal columns with 12 px gutters; in a half-width region taller than one row, three or
 * four tiles sit two by two (12 px between the rows). False when a tile would be smaller than 106 x 28. */
static inline bool tb_ml_tiles(TBRect r, unsigned n, TBRect *t)
{
  if (!n || n > 4) return false;
  unsigned cols = n, rows = 1;
  if (r.w <= TB_ML_HALF && r.h > TB_TEXT_H && n > 2) { cols = 2; rows = 2; }
  int tw = (r.w - TB_ML_SLOT_GUT * ((int)cols - 1)) / (int)cols, th = rows == 1 ? r.h : (r.h - TB_ML_SLOT_GUT) / 2;
  if (tw < TB_ML_TILE_MIN_W || th < TB_ML_TILE_MIN_H) return false;
  for (unsigned i = 0; i < n; i++) {
    unsigned col = i % cols, row = i / cols;
    t[i] = (TBRect){(int16_t)(r.x + (int)col * (tw + TB_ML_SLOT_GUT)), (int16_t)(r.y + (int)row * (th + TB_ML_SLOT_GUT)),
                    (int16_t)tw, (int16_t)th};
  }
  return true;
}
/* Whether one block fits a region (C5): nothing in a region narrower than 106 px; a list needs 224 x 104; a tile 106 x 28. */
static inline bool tb_ml_block_fits(unsigned type, TBRect r)
{
  if (r.w < TB_ML_TILE_MIN_W || r.h < TB_ML_TILE_MIN_H) return false;
  if (type == TB_BLK_TODO_LIST || type == TB_BLK_SCHED_LIST) return r.w >= TB_LIST_MIN_W && r.h >= TB_LIST_MIN_H;
  return true;
}

/* The whole layout. rec: a checked record (NULL: the built-in default's four items, pixel L, bottom band). */
static inline void tb_main_layout(const uint8_t *rec, const TBMLIn *in, TBMainLay *L)
{
  static const uint8_t no_slots[2 * TB_REC_SLOT_BYTES] = {0};
  const uint8_t *slots = rec ? rec + TB_REC_MAIN_SLOTS : no_slots;
  uint16_t items = rec ? tb_strip_items(rec) : (uint16_t)(TB_ITEM_DATE | TB_ITEM_BATTERY | TB_ITEM_EVENT | TB_ITEM_TODO);
  unsigned fmt = rec ? rec[TB_REC_MAIN_CLOCK + 3] : 0u, flags = rec ? rec[TB_REC_FLAGS] : 0u;
  TBMLRow rows[TB_ML_ROWS];
  TBRect place[2 * TB_ML_ROWS];
  unsigned lines = in->lines, nrows;
  for (size_t i = 0; i < sizeof *L; i++) ((uint8_t *)L)[i] = 0;
  for (unsigned i = 0; i < TB_CHIPS; i++) L->chip_x[i] = -1;
  L->pos = (uint8_t)(rec ? rec[TB_REC_MAIN_CLOCK + 2] : TB_POS_BOTTOM);
  if (L->pos > TB_POS_TOP) L->pos = TB_POS_BOTTOM;
  L->hidden = (items & TB_ITEM_CLOCK_HIDDEN) != 0;
  L->pick = in->pick;
  L->one_row = !L->hidden && L->pos == TB_POS_BOTTOM && (in->pick.size == TB_SIZE_XL || in->pick.style == TB_STYLE_ANALOGUE);
  L->h12 = !L->hidden && (fmt & TB_FMT_12H) != 0;
  bool under = !L->hidden && in->date && (fmt & TB_FMT_DATE_UNDER);
  if (!L->hidden) L->clock = tb_ml_clock_at(L->pos, in->box_w, in->box_h, under && L->pos == TB_POS_LEFT);
  nrows = tb_ml_rows(L->pos, L->hidden, L->one_row, rows);
  /* The centre (C3, centre only): a row the clock's box plus 6 px reaches into goes. */
  if (!L->hidden && L->pos == TB_POS_CENTRE) {
    TBRect pad = {L->clock.x, (int16_t)(L->clock.y - TB_ML_CENTRE_PAD), L->clock.w, (int16_t)(L->clock.h + 2 * TB_ML_CENTRE_PAD)};
    unsigned before = nrows;
    for (unsigned i = 0; i < nrows;) {
      TBRect row = tb_ml_half_rect(rows[i].r, TB_ML_FULL);
      if (pad.y < row.y + row.h && pad.y + pad.h > row.y) { for (unsigned j = i; j + 1 < nrows; j++) rows[j] = rows[j + 1]; nrows--; }
      else i++;
    }
    if (nrows != before) L->trace |= TB_MLT_CENTRE_ROW;
  }
  /* A corner (S1): a row half the clock's box meets goes (only an analogue face's box meets one). */
  if (!L->hidden && L->pos >= TB_POS_TOP_LEFT && L->pos <= TB_POS_BOTTOM_RIGHT) {
    unsigned before = 0, after = 0;
    for (unsigned i = 0; i < nrows; i++) before += rows[i].halves == TB_ML_FULL ? 2u : 1u;
    nrows = tb_ml_rows_minus(rows, nrows, L->clock);
    for (unsigned i = 0; i < nrows; i++) after += rows[i].halves == TB_ML_FULL ? 2u : 1u;
    if (after != before) L->trace |= TB_MLT_CORNER_ROW;
  }
  /* The route rule. */
  L->route = (flags & TB_FLAG_ROUTE) && (lines & (1u << TB_LN_TURN));
  if (L->route) lines = 1u << TB_LN_TURN;
  /* Slots: the clock, then the filled slots; the lines get what they leave. */
  TBMLRow all[TB_ML_ROWS];
  unsigned nall = nrows;
  for (unsigned i = 0; i < nrows; i++) all[i] = rows[i];
  for (unsigned i = 0; i < TB_ML_SLOTS; i++) {
    const uint8_t *s = slots + TB_REC_SLOT_BYTES * i;
    TBMLSlot *o = &L->slot[i];
    bool gone;
    o->id = s[0]; o->kind = s[1]; o->n = 1;
    for (unsigned k = 0; k < 4; k++) o->arg[k] = s[2 + k];
    if (!o->id) continue;
    if (L->route) { o->state = TB_SLOT_ROUTE; continue; }
    if (!tb_ml_slot_region(L, all, nall, o->id, &o->r, &gone)) { o->state = gone ? TB_SLOT_ROW_GONE : TB_SLOT_NO_ID; continue; }
    if (o->kind == TB_SLOT_TILE_ROW) {
      unsigned n = 0;
      while (n < 4 && o->arg[n]) n++;
      o->n = (uint8_t)n;
      if (!tb_ml_tiles(o->r, n, o->tile)) { o->state = TB_SLOT_NO_FIT; continue; }
    } else if (!tb_ml_slot_type_drawn(o->kind)) { o->state = TB_SLOT_LATER; continue; }
    else if (!tb_ml_block_fits(o->kind, o->r)) { o->state = TB_SLOT_NO_FIT; continue; }
    o->state = TB_SLOT_DRAWN;
    nrows = tb_ml_rows_minus(rows, nrows, o->r);
  }
  /* The date: in the status row at x 40; under the clock (format bit 2) where there is room under it (not at the bottom
   * positions, whose lowest ink is y 204, nor in the top band) and it meets no drawn slot (S2); the rows it then touches go. */
  if (in->date) {
    L->date_at = TB_ML_DATE_STATUS;
    L->date = (TBRect){TB_CORE_X0, TB_STATUS_Y, in->date_w, TB_TEXT_H};
    if (under) {
      int dx = L->clock.x + L->clock.w / 2 - TB_ML_DATE_UNDER_W / 2, dy = L->clock.y + L->clock.h + TB_ML_DATE_UNDER_DY;
      if (dx < TB_CORE_X0) dx = TB_CORE_X0;
      if (dx > TB_CORE_X1 - TB_ML_DATE_UNDER_W) dx = TB_CORE_X1 - TB_ML_DATE_UNDER_W;
      bool room = L->pos == TB_POS_CENTRE || L->pos == TB_POS_LEFT || L->pos == TB_POS_TOP_LEFT || L->pos == TB_POS_TOP_RIGHT;
      TBRect d = {(int16_t)dx, (int16_t)dy, TB_ML_DATE_UNDER_W, TB_TEXT_H};
      bool clear = true;
      for (unsigned i = 0; i < TB_ML_SLOTS; i++) if (L->slot[i].state == TB_SLOT_DRAWN && tb_ml_overlap(d, L->slot[i].r)) clear = false;
      if (room && dy + TB_TEXT_H <= TB_GRID_Y_END && clear) {
        L->date_at = TB_ML_DATE_UNDER;
        L->date = d;
        unsigned before = nrows;
        for (unsigned i = 0; i < nrows;) {
          if (tb_ml_covers(L->date, rows[i].r) & rows[i].halves) { for (unsigned j = i; j + 1 < nrows; j++) rows[j] = rows[j + 1]; nrows--; }
          else i++;
        }
        if (nrows != before) L->trace |= TB_MLT_DATE_ROW;
      } else L->trace |= (uint16_t)(TB_MLT_DATE_STATUS | (room && dy + TB_TEXT_H <= TB_GRID_Y_END ? TB_MLT_DATE_SLOT : 0u));
    }
  }
  /* Lines. With no line row at all, the timer and the countdown become chips, and the turn too (C5; under the route rule the
   * blocks are already hidden, so the turn has rows unless the clock took them all). */
  unsigned order[TB_LINES], n = 0, chips = in->chips;
  for (unsigned k = 0; k < TB_LINES; k++) if (lines & (1u << k)) order[n++] = k;
  if (!nrows) {
    if (lines & (1u << TB_LN_TIMER)) chips |= 1u << TB_CH_TIMER;
    if (lines & (1u << TB_LN_SOON)) chips |= 1u << TB_CH_SOON;
    if (lines & (1u << TB_LN_TURN)) chips |= 1u << TB_CH_TURN;
    if (lines & ((1u << TB_LN_TIMER) | (1u << TB_LN_SOON) | (1u << TB_LN_TURN))) L->trace |= TB_MLT_LIVE_CHIP;
    if (n) L->trace |= TB_MLT_LINE_DROP;
  } else {
    unsigned np = tb_ml_assign(rows, nrows, n, L->one_row, place);
    for (unsigned k = 0; k < n; k++) {
      if (k < np) { L->line[order[k]] = place[k]; L->live_set |= TB_ML_LINE_BIT(order[k]); }
      else L->trace |= TB_MLT_LINE_DROP;
    }
  }
  /* Chips. */
  {
    int w[TB_CHIPS], right = TB_CORE_X1, budget = TB_ML_CHIP_ZONE;
    int left = TB_CORE_X0 + (L->date_at == TB_ML_DATE_STATUS && in->date_w > 0 ? in->date_w + TB_ML_CHIP_GAP : 0);
    if (!L->hidden && L->pos == TB_POS_TOP) { right -= L->clock.w + TB_ML_CHIP_GAP; budget -= L->clock.w + TB_ML_CHIP_GAP; }
    for (unsigned c = 0; c < TB_CHIPS; c++) w[c] = chips & (1u << c) ? tb_ml_chip_w(c) : 0;
    (void)tb_ml_pack(w, TB_CHIPS, right, budget, left, L->chip_x);
    for (unsigned c = 0; c < TB_CHIPS; c++) {
      if (L->chip_x[c] >= 0) L->live_set |= TB_ML_CHIP_BIT(c);
      else if (w[c]) L->trace |= TB_MLT_CHIP_DROP;
    }
  }
  /* The 12-hour mark (not in the top band): 8 px right of the box, its baseline on the lowest ink; left of the box when the
   * right side would pass x 532 or touch a line, a slot or the date; else none. */
  if (L->h12 && L->pos != TB_POS_TOP && L->clock.w > 0 && in->mark_w > 0) {
    int y = L->clock.y + L->clock.h - TB_ML_ASCENT;
    TBRect cand[2] = {{(int16_t)(L->clock.x + L->clock.w + TB_ML_MARK_GAP), (int16_t)y, in->mark_w, TB_TEXT_H},
                      {(int16_t)(L->clock.x - TB_ML_MARK_GAP - in->mark_w), (int16_t)y, in->mark_w, TB_TEXT_H}};
    for (unsigned k = 0; k < 2 && !L->mark.w; k++) {
      TBRect m = cand[k];
      bool ok = k ? m.x >= TB_CORE_X0 : m.x + m.w <= TB_ML_MARK_LIMIT;
      for (unsigned i = 0; ok && i < TB_LINES; i++) ok = !tb_ml_overlap(m, L->line[i]);
      for (unsigned i = 0; ok && i < TB_ML_SLOTS; i++) ok = L->slot[i].state != TB_SLOT_DRAWN || !tb_ml_overlap(m, L->slot[i].r);
      if (ok && L->date_at == TB_ML_DATE_UNDER) ok = !tb_ml_overlap(m, L->date);
      if (ok) { L->mark = m; if (k) L->trace |= TB_MLT_MARK_LEFT; }
    }
    if (!L->mark.w) L->trace |= TB_MLT_MARK_NONE;
  }
}

/* ---- C6: where stage 4b meets the automatic Main ---- */
/* (a) The automatic Main's stops as drawn now, each with its rectangle: every tile of a drawn tile row, and a drawn single
 * block whose target (tb_block_app) is not TB_APP_NONE. target[i] is that target. rect and target hold TB_ML_STOPS_MAX. In
 * 4c alone, tb_block_app knows shortcuts, quick actions and the to-do list; with 4b's it knows the other data blocks too. */
static inline unsigned tb_auto_stops(const uint8_t *rec, const TBMainLay *lay, TBRect *rect, uint8_t *target)
{
  unsigned n = 0;
  (void)rec;
  for (unsigned i = 0; i < TB_ML_SLOTS; i++) {
    const TBMLSlot *s = &lay->slot[i];
    if (s->state != TB_SLOT_DRAWN) continue;
    if (s->kind == TB_SLOT_TILE_ROW) {
      for (unsigned k = 0; k < s->n && n < TB_ML_STOPS_MAX; k++) {
        TBBlock b = {TB_BLK_SHORTCUT, 0, 0, 1, 1, s->arg[k]};
        unsigned app = tb_block_app(&b);
        if (app == TB_APP_NONE) continue;
        rect[n] = s->tile[k]; target[n] = (uint8_t)app; n++;
      }
      continue;
    }
    TBBlock b = {s->kind, 0, 0, 1, 1, s->arg[0]};
    unsigned app = tb_block_app(&b);
    if (app != TB_APP_NONE && n < TB_ML_STOPS_MAX) { rect[n] = s->r; target[n] = (uint8_t)app; n++; }
  }
  return n;
}
/* (b) C6.2's grouping of stops by their rectangles. Column mode (TB_SEL_COLUMN, and the default 0): stops with the same left
 * edge are one group, top to bottom; the groups go left to right. Row mode: the same top edge, left to right; groups top to
 * bottom. Item mode: every stop its own group, by top edge, then left edge. g->block[] holds stop indices. The grid
 * exceptions (header bit 2) never apply here: the caller passes the header's mode as it is. */
static inline void tb_rect_groups(const TBRect *rect, unsigned n, unsigned mode, TBGroups *g)
{
  uint32_t key[TB_REC_BLOCKS_MAX];
  int32_t gkey[TB_REC_BLOCKS_MAX];
  if (n > TB_REC_BLOCKS_MAX) n = TB_REC_BLOCKS_MAX;
  for (unsigned i = 0; i < n; i++) {
    int32_t a = mode == TB_SEL_ROW || mode == TB_SEL_ITEM ? rect[i].y : rect[i].x;
    int32_t b = mode == TB_SEL_ROW || mode == TB_SEL_ITEM ? rect[i].x : rect[i].y;
    uint32_t k = ((uint32_t)(uint16_t)(a + 0x8000) << 16) | (uint16_t)(b + 0x8000);   /* both are int16_t: sorts as signed */
    unsigned at = i;
    while (at && key[at - 1] > k) { key[at] = key[at - 1]; gkey[at] = gkey[at - 1]; g->block[at] = g->block[at - 1]; at--; }   /* stable */
    key[at] = k; gkey[at] = a; g->block[at] = (uint8_t)i;
  }
  g->total = (uint8_t)n;
  g->n = 0;
  for (unsigned i = 0; i < n; i++)
    if (!i || mode == TB_SEL_ITEM || gkey[i] != gkey[i - 1]) g->start[g->n++] = (uint8_t)i;
  g->start[g->n] = (uint8_t)n;
}
#endif
