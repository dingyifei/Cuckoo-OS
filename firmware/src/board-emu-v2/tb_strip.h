#ifndef TIO_TB_STRIP_H
#define TIO_TB_STRIP_H
/* EMU-ONLY board, stages 1 and 2 (BUILD-STAGE1.md sections 3 and 5, BUILD-STAGE2.md section 5): the compiled-in default strip, as a static const record in the
 * version 2 layout of DESIGN.md 18.5, and the reader the board draws from, so stage 4 can hand the same reader a stored
 * record instead. Host-tested in tests/board_v2_layout_test.c.
 *
 * Record, little-endian (DESIGN.md 18.5):
 *   header 24: magic "TBC1", version 2, flags, n_left, n_right, beyond_left (kind, arg), beyond_right (kind, arg),
 *              select_ms (u16; reserved, 0: no highlight timer), edge (settle, idle), n_layer2, beyond_l2 (kind, arg), spare, generation (u32)
 *   Main 20:   mode, items (u16), soon_min, clock (style, size, position, format), two 6-byte slot records
 *   then the side pages left-most to right-most, then the second-layer pages: a 4-byte page record (grid, n_blocks, title,
 *   status) and 4 bytes per block (type, cell = row << 4 | col, span = rows << 4 | cols, arg)
 *   crc16 2:   over every byte before it
 * Choices the design leaves open, made here and to be confirmed when stage 4 writes the phone side: the CRC is
 * CRC-16/CCITT-FALSE (poly 0x1021, init 0xffff, no reflection; "123456789" gives 0x29b1); block types are numbered from 0
 * in the catalogue order of section 6 (clock, date, battery, next event, top to-do, to-do list, schedule list, weather,
 * count, shortcut, quick action); clock styles from 1 in the order of section 14's style table (0 = as Main in a block);
 * clock sizes S, M, L, XL from 0; clock positions from 0 in the order of section 14's placement table; titles and app ids
 * index the board's own tables (TB_TITLE_*, TB_APP_*; 0 = none). Stages 1 and 2 set no beyond action (no arrow heads).
 *
 * Stage 3a (BUILD-STAGE3.md A4): the beyond kinds (header bytes 8 to 11, and 17 to 18 for the second layer) are 0 none,
 * 1 the stock app list, 2 an app (arg: its app id), 3 brightness down, 4 brightness up; every arg but kind 2's is 0. An
 * unknown kind, a nonzero arg on another kind, or a kind 2 app that cannot be opened makes tb_strip_check refuse the record.
 * A quick-action block (TB_BLK_ACTION) has arg 1 (brightness down) or 2 (up); any other arg is refused.
 *
 * Stage 2 (BUILD-STAGE2.md section 5): a page record's status byte holds the right label in bits 0 to 1 (0 none, 1 time,
 * 2 battery) and the page's selection mode in bits 2 to 3 (0 the board's default, 1 column, 2 row, 3 item); bits 4 to 7
 * must be zero. The header's flags give the default: bits 0 to 1 the board's mode, bit 2 the two exceptions (a 4x2 page goes
 * by row, a 2x2 page by item). Stage 3a, R1 (TB_MODE_ONE_ENCODING, default 1): the header's bits use the page's encoding,
 * 1 column, 2 row, 3 item, and 0 is the default, column. With the switch at 0 the header keeps stage 2's reading (0 column,
 * 1 row, 2 item, 3 column). The built-in records have header bits 0 and page bits 0, so they read the same either way. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "tb_layout.h"
#include "tb_switches.h"

#define TB_REC_HEADER 24u
#define TB_REC_MAIN 20u
#define TB_REC_PAGE 4u
#define TB_REC_BLOCK 4u
#define TB_REC_CRC 2u
#define TB_REC_MAX 1024u
#define TB_REC_VERSION 2u
#define TB_REC_SIDE_MAX 3u               /* pages on each side */
#define TB_REC_LAYER2_MAX 4u
#define TB_REC_BLOCKS_MAX 16u

/* Header and Main record fields (byte offsets inside the record, from the layout above). */
enum {
  TB_REC_MAGIC = 0, TB_REC_VER = 4, TB_REC_FLAGS = 5, TB_REC_NLEFT = 6, TB_REC_NRIGHT = 7, TB_REC_BEYOND_L = 8,
  TB_REC_BEYOND_R = 10, TB_REC_SELECT_MS = 12, TB_REC_EDGE = 14, TB_REC_NLAYER2 = 16, TB_REC_BEYOND_L2 = 17,
  TB_REC_GENERATION = 20,
  TB_REC_MAIN_MODE = 24, TB_REC_MAIN_ITEMS = 25, TB_REC_MAIN_SOON = 27, TB_REC_MAIN_CLOCK = 28, TB_REC_MAIN_CLOCK_SIZE = 29,
  TB_REC_MAIN_SLOTS = 32,
};
/* Main's item switches (DESIGN.md section 13), one bit each. Stage 1 draws the first four; stage 4c the rest (tb_mainlay.h
 * names bits 4 to 13). Stage 4c (BUILD-STAGE4.md C1): the built-in default's items are the owner's M1 set, bits 0 to 8
 * (date, battery, next event, top to-do, next turn, timer, event countdown, link lost, recording), in both built-in
 * variants (plain and TB_TEST_STRIP); the TB_TEST_CLOCKS records keep their four. */
enum { TB_ITEM_DATE = 1u << 0, TB_ITEM_BATTERY = 1u << 1, TB_ITEM_EVENT = 1u << 2, TB_ITEM_TODO = 1u << 3 };
#define TB_ITEMS_M1 0x01ffu
enum { TB_STYLE_MAIN, TB_STYLE_SOLID, TB_STYLE_THIN, TB_STYLE_HOLLOW, TB_STYLE_PIXEL, TB_STYLE_SEGMENT, TB_STYLE_DOTS,
       TB_STYLE_ANALOGUE };
enum { TB_SIZE_S, TB_SIZE_M, TB_SIZE_L, TB_SIZE_XL };
enum { TB_POS_BOTTOM, TB_POS_CENTRE, TB_POS_LEFT, TB_POS_TOP_LEFT, TB_POS_TOP_RIGHT, TB_POS_BOTTOM_LEFT,
       TB_POS_BOTTOM_RIGHT, TB_POS_TOP };
enum { TB_FMT_12H = 1u << 0, TB_FMT_SECONDS = 1u << 1, TB_FMT_DATE_UNDER = 1u << 2, TB_FMT_NO_DATE = 1u << 3 };
enum { TB_BLK_CLOCK, TB_BLK_DATE, TB_BLK_BATTERY, TB_BLK_EVENT, TB_BLK_TODO1, TB_BLK_TODO_LIST, TB_BLK_SCHED_LIST,
       TB_BLK_WEATHER, TB_BLK_COUNT, TB_BLK_SHORTCUT, TB_BLK_ACTION, TB_BLK_KINDS };
enum { TB_STATUS_NONE, TB_STATUS_TIME, TB_STATUS_BATTERY };
#define TB_STATUS_LABEL(s) ((unsigned)(s) & 3u)          /* the right label of a status byte */
#define TB_STATUS_MODE(s) (((unsigned)(s) >> 2) & 3u)    /* the page's selection mode: 0 the default */
#define TB_STATUS_MUST_BE_ZERO 0xf0u
#define TB_FLAG_MODE_MASK 3u                             /* header flags: the board's selection mode */
#define TB_FLAG_EXCEPTIONS 4u                            /* header flags: 4x2 by row, 2x2 by item */
/* Stage 4b (BUILD-STAGE4.md B8a; 4a ruling 3): the table grows to the eight names of the pictures, so rule 30 accepts 0 to 8. */
enum { TB_TITLE_NONE, TB_TITLE_TOOLS, TB_TITLE_TODAY, TB_TITLE_QUICK, TB_TITLE_APPS, TB_TITLE_MEDIA, TB_TITLE_WORK, TB_TITLE_HOME,
       TB_TITLE_MORE, TB_TITLES };
/* App ids. TB_APP_LIST is the stock app list; TB_APP_MYAPPS is TurboIO's own app shelf. The two test ids exist only in the
 * test strip build (TB_TEST_STRIP): Missing opens a package name no stock table holds, Late opens Prompter 2 s after the
 * click. There is no Display id: the display test cannot be opened and closed cleanly from the board (MODULE-REPORT,
 * stage 3a deviations), so its cell on Right 3 is empty. TB_ACT_DIMMER and TB_ACT_BRIGHTER are not app ids: they are what
 * tb_block_app returns for a quick-action block (arg 1 and 2), so the selection, the drawing and the name tables treat a
 * quick action as one more target; a shortcut's arg must stay below TB_APPS. */
enum { TB_APP_NONE, TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_ASSIST, TB_APP_PROMPTER, TB_APP_FOCUS, TB_APP_NAVIGATE,
       TB_APP_MUSIC, TB_APP_CAMERA, TB_APP_TODO, TB_APP_MEMORY, TB_APP_MAPS, TB_APP_MYAPPS, TB_APP_LIST,
#if TB_TEST_STRIP
       TB_APP_TEST_MISSING, TB_APP_TEST_LATE,
#endif
       TB_APPS };
/* Stage 4b (B3): TB_ACT_SCHEDULE opens the schedule's own list (B7). Like the two quick actions it is a target, never an app
 * id: it is not below TB_APPS, so a shortcut's or a beyond action's arg can never name it. */
enum { TB_ACT_DIMMER = TB_APPS, TB_ACT_BRIGHTER, TB_ACT_SCHEDULE, TB_TARGETS };
/* Beyond kinds (stage 3a, A4). */
/* Stage 4a (BUILD-STAGE4.md A3): kind 5, the brightness dial (arg 0), is accepted on the strip's two ends and refused for
 * the second layer (tb_check.h rule 12). Stage 4b (B4): the dial is a brightness stop whose direction comes from its side:
 * down at the left end, up at the right end (tb_select.h tb_stop_type, tb_bright_dir). */
enum { TB_BEYOND_NONE, TB_BEYOND_LIST, TB_BEYOND_APP, TB_BEYOND_DOWN, TB_BEYOND_UP, TB_BEYOND_DIAL, TB_BEYOND_KINDS };
enum { TB_ACTION_DOWN = 1, TB_ACTION_UP = 2 };

/* The compiled-in strip (stage 2, section 5; stage 3a, A4), a test strip of six pages: Left 2 = 2x2 four wide tiles
 * ("Quick"), Left 1 = 2x4 tools, Main = automatic (stage 4c: the M1 items 0x01ff; pixel clock, L, bottom band,
 * 24-hour), Right 1 = 1x2 to-do list and schedule list, Right 2 = 4x2 eight row tiles (full frame), Right 3 = 4x4 "Apps":
 * twelve app tiles, My apps, an empty cell (Display, see the app ids) and the Dimmer and Brighter quick actions. Beyond:
 * brightness down at the left end, up at the right end (owner's decision B1). Every page uses the default selection mode
 * (status bits 2 to 3 zero); flags 0x0c give column, with the two exceptions, so Left 2 goes by item, Left 1 and Right 3
 * by column and Right 2 by row. 214 bytes.
 *
 * The test strip (TB_TEST_STRIP 1, A4) differs in three ways: beyond left = (2, Recorder), a click-only stop; beyond
 * right = (1, 0), an open stop for the app list; Left 2 holds Recorder, Captions, Missing and Late. 214 bytes.
 *
 * Stage 3b (BUILD-STAGE3.md B6): the clock test strips, compiled in instead of the strip above only when TB_TEST_CLOCKS
 * (tb_switches.h) is 1 or 2, each built as its own ZIP under its own label. 1: Main hollow XL and six pages of clock blocks
 * (B6's table); 2: Main solid L; a 2x1 page (thin, segment: L); a 3x3 page with a dot-matrix clock over two cells (L) and
 * an analogue one in a cell (falls back); a 3x3 page of eight clocks at M (every style, the two refusals and style 0); a 2x4
 * page with two-row blocks (analogue L, segment, dot matrix) and a pixel cell (S); a 4x4 page with one clock in one cell
 * (S). Record 2 departs from B6's second record where B5's rule would not give the size B6 names (a 2x1 cell gives dot
 * matrix XL and no analogue face). No titles; the status row shows the time. Their beyond bytes are 0 (none) on both sides,
 * so a clock test build has no edge stop and no pager arrow heads. TB_TEST_STRIP and TB_TEST_CLOCKS each replace this one
 * record, so tb_switches.h refuses both on at once. */
#define TB_S(app, cell) TB_BLK_SHORTCUT, (cell), 0x11, (app)
#define TB_A(arg, cell) TB_BLK_ACTION, (cell), 0x11, (arg)
#define TB_C(style, cell, span) TB_BLK_CLOCK, (cell), (span), (style)
#define TB_TEST_HEADER(nl, nr) 'T', 'B', 'C', '1', TB_REC_VERSION, 0x0c, (nl), (nr), 0, 0, 0, 0, 0, 0, 50, 30, 0, 1, 0, 0, \
  0, 0, 0, 0
#define TB_TEST_MAIN(style, size) 0, TB_ITEM_DATE | TB_ITEM_BATTERY | TB_ITEM_EVENT | TB_ITEM_TODO, 0, 15, (style), (size), \
  TB_POS_BOTTOM, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
static inline const uint8_t *tb_strip_default(size_t *len)
{
#if TB_TEST_CLOCKS == 1
  static const uint8_t rec[] = {                            /* 134 bytes */
    TB_TEST_HEADER(3, 3), TB_TEST_MAIN(TB_STYLE_HOLLOW, TB_SIZE_XL),
    TB_GRID_2X1, 2, TB_TITLE_NONE, TB_STATUS_TIME,          /* Left 3: 460 x 74 */
    TB_C(TB_STYLE_PIXEL, 0x00, 0x11), TB_C(TB_STYLE_HOLLOW, 0x10, 0x11),
    TB_GRID_2X2, 4, TB_TITLE_NONE, TB_STATUS_TIME,          /* Left 2: 224 x 74 */
    TB_C(TB_STYLE_DOTS, 0x00, 0x11), TB_C(TB_STYLE_HOLLOW, 0x01, 0x11), TB_C(TB_STYLE_ANALOGUE, 0x10, 0x11),
    TB_C(TB_STYLE_MAIN, 0x11, 0x11),
    TB_GRID_2X2, 4, TB_TITLE_NONE, TB_STATUS_TIME,          /* Left 1: 224 x 74 */
    TB_C(TB_STYLE_SOLID, 0x00, 0x11), TB_C(TB_STYLE_THIN, 0x01, 0x11), TB_C(TB_STYLE_PIXEL, 0x10, 0x11),
    TB_C(TB_STYLE_SEGMENT, 0x11, 0x11),
    TB_GRID_1X2, 2, TB_TITLE_NONE, TB_STATUS_TIME,          /* Right 1: 224 x 156 */
    TB_C(TB_STYLE_SOLID, 0x00, 0x11), TB_C(TB_STYLE_THIN, 0x01, 0x11),
    TB_GRID_1X2, 2, TB_TITLE_NONE, TB_STATUS_TIME,          /* Right 2 */
    TB_C(TB_STYLE_SEGMENT, 0x00, 0x11), TB_C(TB_STYLE_DOTS, 0x01, 0x11),
    TB_GRID_1X2, 2, TB_TITLE_NONE, TB_STATUS_TIME,          /* Right 3 */
    TB_C(TB_STYLE_ANALOGUE, 0x00, 0x11), TB_C(TB_STYLE_PIXEL, 0x01, 0x11),
    0x95, 0xcc,                                             /* CRC-16/CCITT-FALSE of the 132 bytes above */
  };
#elif TB_TEST_CLOCKS == 2
  static const uint8_t rec[] = {                            /* 134 bytes */
    TB_TEST_HEADER(2, 3), TB_TEST_MAIN(TB_STYLE_SOLID, TB_SIZE_L),
    TB_GRID_2X1, 2, TB_TITLE_NONE, TB_STATUS_TIME,          /* Left 2: 460 x 74 */
    TB_C(TB_STYLE_THIN, 0x00, 0x11), TB_C(TB_STYLE_SEGMENT, 0x10, 0x11),
    TB_GRID_3X3, 2, TB_TITLE_NONE, TB_STATUS_TIME,          /* Left 1: dot matrix over two cells (302 x 56: L) */
    TB_C(TB_STYLE_DOTS, 0x00, 0x12), TB_C(TB_STYLE_ANALOGUE, 0x02, 0x11),
    TB_GRID_3X3, 8, TB_TITLE_NONE, TB_STATUS_TIME,          /* Right 1: 144 x 56, full frame */
    TB_C(TB_STYLE_SOLID, 0x00, 0x11), TB_C(TB_STYLE_THIN, 0x01, 0x11), TB_C(TB_STYLE_HOLLOW, 0x02, 0x11),
    TB_C(TB_STYLE_PIXEL, 0x10, 0x11), TB_C(TB_STYLE_SEGMENT, 0x11, 0x11), TB_C(TB_STYLE_DOTS, 0x12, 0x11),
    TB_C(TB_STYLE_ANALOGUE, 0x20, 0x11), TB_C(TB_STYLE_MAIN, 0x21, 0x11),
    TB_GRID_2X4, 4, TB_TITLE_NONE, TB_STATUS_TIME,          /* Right 2: 106 x 74 cells, 106 x 156 two-row blocks */
    TB_C(TB_STYLE_ANALOGUE, 0x00, 0x21), TB_C(TB_STYLE_PIXEL, 0x01, 0x11), TB_C(TB_STYLE_SEGMENT, 0x02, 0x21),
    TB_C(TB_STYLE_DOTS, 0x03, 0x21),
    TB_GRID_4X4, 1, TB_TITLE_NONE, TB_STATUS_TIME,          /* Right 3: 106 x 36 */
    TB_C(TB_STYLE_SOLID, 0x00, 0x11),
    0xbc, 0x3c,                                             /* CRC-16/CCITT-FALSE of the 132 bytes above */
  };
#else
  static const uint8_t rec[] = {
    'T', 'B', 'C', '1', TB_REC_VERSION, 0x0c, 2, 3,         /* flags: column selection, the two exceptions on, route rule on */
#if TB_TEST_STRIP
    TB_BEYOND_APP, TB_APP_RECORDER, TB_BEYOND_LIST, 0,      /* beyond left: Recorder (click only); right: the app list */
#else
    TB_BEYOND_DOWN, 0, TB_BEYOND_UP, 0,                     /* beyond left: brightness down; right: brightness up */
#endif
    0, 0, 50, 30,                                           /* select_ms reserved (0); settle 500 ms, edge idle 3 s */
    0, TB_BEYOND_LIST, 0, 0,                                /* no second layer; its beyond: the app list; spare */
    0, 0, 0, 0,                                             /* generation 0: the built-in default */
    0, TB_ITEMS_M1 & 0xffu, TB_ITEMS_M1 >> 8, 15,           /* automatic Main, items (stage 4c: M1), countdown 15 min */
    TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0,            /* clock: pixel, L, bottom band, 24-hour, date in the status row */
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,                     /* no slot blocks */
    TB_GRID_2X2, 4, TB_TITLE_QUICK, TB_STATUS_TIME,         /* Left 2 */
#if TB_TEST_STRIP
    TB_S(TB_APP_RECORDER, 0x00), TB_S(TB_APP_CAPTIONS, 0x01), TB_S(TB_APP_TEST_MISSING, 0x10), TB_S(TB_APP_TEST_LATE, 0x11),
#else
    TB_S(TB_APP_RECORDER, 0x00), TB_S(TB_APP_CAPTIONS, 0x01), TB_S(TB_APP_TODO, 0x10), TB_S(TB_APP_MUSIC, 0x11),
#endif
    TB_GRID_2X4, 8, TB_TITLE_TOOLS, TB_STATUS_TIME,         /* Left 1 */
    TB_S(TB_APP_RECORDER, 0x00), TB_S(TB_APP_CAPTIONS, 0x01), TB_S(TB_APP_ASSIST, 0x02), TB_S(TB_APP_PROMPTER, 0x03),
    TB_S(TB_APP_FOCUS, 0x10), TB_S(TB_APP_NAVIGATE, 0x11), TB_S(TB_APP_MUSIC, 0x12), TB_S(TB_APP_CAMERA, 0x13),
    TB_GRID_1X2, 2, TB_TITLE_TODAY, TB_STATUS_TIME,         /* Right 1 */
    TB_BLK_TODO_LIST, 0x00, 0x11, 0, TB_BLK_SCHED_LIST, 0x01, 0x11, 0,
    TB_GRID_4X2, 8, TB_TITLE_NONE, TB_STATUS_NONE,          /* Right 2: full frame, no status row */
    TB_S(TB_APP_RECORDER, 0x00), TB_S(TB_APP_CAPTIONS, 0x01), TB_S(TB_APP_ASSIST, 0x10), TB_S(TB_APP_PROMPTER, 0x11),
    TB_S(TB_APP_FOCUS, 0x20), TB_S(TB_APP_NAVIGATE, 0x21), TB_S(TB_APP_MUSIC, 0x30), TB_S(TB_APP_CAMERA, 0x31),
    TB_GRID_4X4, 15, TB_TITLE_APPS, TB_STATUS_TIME,         /* Right 3: name row; row 3 col 1 (Display) left empty */
    TB_S(TB_APP_RECORDER, 0x00), TB_S(TB_APP_CAPTIONS, 0x01), TB_S(TB_APP_ASSIST, 0x02), TB_S(TB_APP_PROMPTER, 0x03),
    TB_S(TB_APP_FOCUS, 0x10), TB_S(TB_APP_NAVIGATE, 0x11), TB_S(TB_APP_MUSIC, 0x12), TB_S(TB_APP_CAMERA, 0x13),
    TB_S(TB_APP_TODO, 0x20), TB_S(TB_APP_MEMORY, 0x21), TB_S(TB_APP_MAPS, 0x22), TB_S(TB_APP_LIST, 0x23),
    TB_S(TB_APP_MYAPPS, 0x30), TB_A(TB_ACTION_DOWN, 0x32), TB_A(TB_ACTION_UP, 0x33),
#if TB_TEST_STRIP
    0x66, 0xbb,                                             /* CRC-16/CCITT-FALSE of the 212 bytes above (test strip; stage 4c, M1 items) */
#else
    0x2a, 0xd5,                                             /* CRC-16/CCITT-FALSE of the 212 bytes above (stage 4c, M1 items) */
#endif
  };
#endif
  *len = sizeof rec;
  return rec;
}
#undef TB_A
#undef TB_S
#undef TB_C
#undef TB_TEST_HEADER
#undef TB_TEST_MAIN

static inline uint16_t tb_crc16(const uint8_t *p, size_t n)
{
  uint16_t c = 0xffffu;
  for (size_t i = 0; i < n; i++) {
    c ^= (uint16_t)(p[i] << 8);
    for (unsigned b = 0; b < 8; b++) c = (uint16_t)(c & 0x8000u ? (c << 1) ^ 0x1021u : c << 1);
  }
  return c;
}
static inline uint16_t tb_rd16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }

typedef struct { uint8_t grid, n, title, status; const uint8_t *blocks; } TBPage;
typedef struct { uint8_t type, row, col, rows, cols, arg; } TBBlock;
static inline TBBlock tb_block(const TBPage *pg, unsigned i)
{
  const uint8_t *b = pg->blocks + TB_REC_BLOCK * i;
  TBBlock k = {b[0], (uint8_t)(b[1] >> 4), (uint8_t)(b[1] & 15u), (uint8_t)(b[2] >> 4), (uint8_t)(b[2] & 15u), b[3]};
  return k;
}
/* One page record at p (n bytes left): its grid, blocks inside the grid and not overlapping, types known. Returns its size,
 * 0 when it is bad. */
static inline size_t tb_page_check(const uint8_t *p, size_t n)
{
  TBGridDef g;
  uint32_t used = 0;
  if (n < TB_REC_PAGE || !tb_grid_def(p[0], &g) || p[1] > TB_REC_BLOCKS_MAX || p[2] >= TB_TITLES ||
      TB_STATUS_LABEL(p[3]) > TB_STATUS_BATTERY || (p[3] & TB_STATUS_MUST_BE_ZERO))
    return 0;
  size_t size = TB_REC_PAGE + TB_REC_BLOCK * (size_t)p[1];
  if (size > n) return 0;
  TBPage pg = {p[0], p[1], p[2], p[3], p + TB_REC_PAGE};
  for (unsigned i = 0; i < pg.n; i++) {
    TBBlock b = tb_block(&pg, i);
    if (b.type >= TB_BLK_KINDS || !b.rows || !b.cols || b.row + b.rows > g.rows || b.col + b.cols > g.cols) return 0;
    if (b.type == TB_BLK_ACTION && b.arg != TB_ACTION_DOWN && b.arg != TB_ACTION_UP) return 0;   /* stage 3a */
    for (unsigned r = b.row; r < b.row + b.rows; r++)
      for (unsigned c = b.col; c < b.col + b.cols; c++) {
        uint32_t bit = 1u << (r * 4u + c);
        if (used & bit) return 0;
        used |= bit;
      }
  }
  return size;
}
/* A beyond action (kind, arg), stage 3a: a known kind; the other kinds carry arg 0. Kind 2 (fix round 1, REVIEW-1 S3):
 * only the stock list entries the board opens by name (the open the spec's stops name: an app like Recorder or Live
 * captions; tests/board_v2_select_test.c checks this set against tb_open_kind's TB_OPEN_STOCK). A TurboIO page, the app
 * list (that is kind 1), a quick action and the test ids are refused: their open from an edge stop has never run. */
static inline bool tb_beyond_ok(unsigned kind, unsigned arg)
{
  if (kind >= TB_BEYOND_KINDS) return false;
  if (kind != TB_BEYOND_APP) return arg == 0;
  switch (arg) {
    case TB_APP_RECORDER: case TB_APP_CAPTIONS: case TB_APP_ASSIST: case TB_APP_PROMPTER: case TB_APP_TODO:
    case TB_APP_MEMORY: case TB_APP_MAPS: return true;
    default: return false;
  }
}
/* The record's edge bytes (fix round 1, REVIEW-1 N4): idle (100 ms units) at least 1, and the settle lock (10 ms units)
 * shorter than idle, so a stop can always be stepped before it returns. */
static inline bool tb_edge_ok(unsigned settle, unsigned idle) { return idle > 0 && 10u * settle < 100u * idle; }
/* The whole record: magic, version, page counts, the beyond actions, every page, the exact length and the CRC. A bad record
 * is refused whole. */
static inline bool tb_strip_check(const uint8_t *p, size_t n)
{
  if (!p || n < TB_REC_HEADER + TB_REC_MAIN + TB_REC_CRC || n > TB_REC_MAX) return false;
  if (p[0] != 'T' || p[1] != 'B' || p[2] != 'C' || p[3] != '1' || p[TB_REC_VER] != TB_REC_VERSION) return false;
  if (p[TB_REC_NLEFT] > TB_REC_SIDE_MAX || p[TB_REC_NRIGHT] > TB_REC_SIDE_MAX || p[TB_REC_NLAYER2] > TB_REC_LAYER2_MAX) return false;
  if (tb_crc16(p, n - TB_REC_CRC) != tb_rd16(p + n - TB_REC_CRC)) return false;
  if (!tb_beyond_ok(p[TB_REC_BEYOND_L], p[TB_REC_BEYOND_L + 1]) || !tb_beyond_ok(p[TB_REC_BEYOND_R], p[TB_REC_BEYOND_R + 1]) ||
      !tb_beyond_ok(p[TB_REC_BEYOND_L2], p[TB_REC_BEYOND_L2 + 1]) || !tb_edge_ok(p[TB_REC_EDGE], p[TB_REC_EDGE + 1]))
    return false;
  size_t at = TB_REC_HEADER + TB_REC_MAIN, end = n - TB_REC_CRC;
  unsigned pages = p[TB_REC_NLEFT] + p[TB_REC_NRIGHT] + p[TB_REC_NLAYER2] + (p[TB_REC_MAIN_MODE] ? 1u : 0u);
  if (p[TB_REC_MAIN_MODE] > 1) return false;
  for (unsigned i = 0; i < pages; i++) {
    size_t s = tb_page_check(p + at, end - at);
    if (!s) return false;
    at += s;
  }
  return at == end;
}
/* Side page `pos` of a checked record: -n_left..-1 left of Main (-1 next to it), 1..n_right right of it. A hand-made Main's
 * page record, when present, comes first and is skipped. False for Main (0) or a page the record does not have. */
static inline bool tb_strip_side(const uint8_t *p, int pos, TBPage *out)
{
  int nl = p[TB_REC_NLEFT], nr = p[TB_REC_NRIGHT], index;
  if (pos == 0 || pos < -nl || pos > nr) return false;
  index = pos < 0 ? nl + pos : nl + pos - 1;       /* left-most first */
  size_t at = TB_REC_HEADER + TB_REC_MAIN;
  if (p[TB_REC_MAIN_MODE]) at += TB_REC_PAGE + TB_REC_BLOCK * (size_t)p[at + 1];
  for (int i = 0; i < index; i++) at += TB_REC_PAGE + TB_REC_BLOCK * (size_t)p[at + 1];
  out->grid = p[at]; out->n = p[at + 1]; out->title = p[at + 2]; out->status = p[at + 3]; out->blocks = p + at + TB_REC_PAGE;
  return true;
}
static inline uint16_t tb_strip_items(const uint8_t *p) { return tb_rd16(p + TB_REC_MAIN_ITEMS); }
/* ---- stage 4b (BUILD-STAGE4.md B4 to B6) ---- */
/* Header flags bit 4: the click on Main opens the second layer (when it has a page); bit 5: the 1 s hold at the page level
 * opens the previously opened app (B6). Bit 3 is 4c's route rule; bits 6 and 7 must be zero (tb_check.h rule 10). */
#define TB_FLAG_LAYER2 0x10u
#define TB_FLAG_HOLD_APP 0x20u
/* The page record at `at` and the offset after it. */
static inline size_t tb_page_at(const uint8_t *p, size_t at, TBPage *out)
{
  out->grid = p[at]; out->n = p[at + 1]; out->title = p[at + 2]; out->status = p[at + 3]; out->blocks = p + at + TB_REC_PAGE;
  return at + TB_REC_PAGE + TB_REC_BLOCK * (size_t)p[at + 1];
}
/* A hand-made Main's page record (Main mode 1) of a checked record; false for the automatic Main (mode 0). */
static inline bool tb_strip_main(const uint8_t *p, TBPage *out)
{
  if (!p || !p[TB_REC_MAIN_MODE]) return false;
  (void)tb_page_at(p, TB_REC_HEADER + TB_REC_MAIN, out);
  return true;
}
/* The second layer's page count, at most TB_REC_LAYER2_MAX (the checker refuses more). */
static inline unsigned tb_strip_l2_count(const uint8_t *p)
{
  unsigned n = p ? p[TB_REC_NLAYER2] : 0u;
  return n > TB_REC_LAYER2_MAX ? TB_REC_LAYER2_MAX : n;
}
/* Second-layer page q (1..n_layer2) of a checked record: after a hand-made Main's page record and every side page. */
static inline bool tb_strip_l2(const uint8_t *p, int q, TBPage *out)
{
  if (!p || q < 1 || q > (int)tb_strip_l2_count(p)) return false;
  size_t at = TB_REC_HEADER + TB_REC_MAIN;
  unsigned skip = (unsigned)p[TB_REC_NLEFT] + p[TB_REC_NRIGHT] + (unsigned)(q - 1) + (p[TB_REC_MAIN_MODE] ? 1u : 0u);
  for (unsigned i = 0; i < skip; i++) at += TB_REC_PAGE + TB_REC_BLOCK * (size_t)p[at + 1];
  (void)tb_page_at(p, at, out);
  return true;
}
/* The click on Main may enter the second layer (B5 rule 2): flags bit 4 and at least one second-layer page. */
static inline bool tb_strip_has_l2(const uint8_t *p) { return p && (p[TB_REC_FLAGS] & TB_FLAG_LAYER2) && tb_strip_l2_count(p) > 0; }
#endif
