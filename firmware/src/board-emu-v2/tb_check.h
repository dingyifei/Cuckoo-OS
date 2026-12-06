#ifndef TIO_TB_CHECK_H
#define TIO_TB_CHECK_H
/* EMU-ONLY board, stage 4a (BUILD-STAGE4.md A3): the full checker of the version 2 record. Pure: no stock call, no LVGL,
 * nothing allocates; host-tested in tests/board_v2_check_test.c (every rule, the built-in records of every switch variant,
 * and a byte-flip fuzz under AddressSanitizer). Included after tb_select.h, whose tb_open_kind rule 31 uses.
 *
 * A record is accepted whole or refused whole. tb_record_check returns 0 for a good record, else one reason code of the
 * table below, and puts in *offset the byte where it stopped. The store (tb_cfg.h), the message family and the board call
 * it; tb_strip_check (tb_strip.h) keeps its true-or-false result and its stage 3 rules for the stage 1 to 3 tests.
 *
 * Offsets reported: the field's byte for header and Main fields (6, 7 or 16 for rule 4; 8 or 10 for rule 6; the first byte
 * of the slot record for rule 24); length - 2 for the CRC; for a page, the page record's first byte (rule 8 on the page
 * record, rule 9 when a page record or its blocks run past the CRC), the title byte (rule 30), the block's first byte (rule
 * 8 on a block, rule 32) or its arg byte (rule 31); where the walk ended for rule 9 at the end.
 *
 * TB_CHECK_BUILTIN: a compiled-in record is checked with it, a stored or received record never. It changes rule 31 only:
 * without it the two test ids of a TB_TEST_STRIP build are refused as shortcut args. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "tb_layout.h"
#include "tb_switches.h"
#include "tb_strip.h"
#include "tb_select.h"

#define TB_CHECK_BUILTIN 1u

/* The reason codes (A3). Written once, here: the host test and the phone editor of stage 5 share this table. */
enum {
  TB_CHK_OK = 0,
  TB_CHK_LENGTH = 1,      /* length 46 to 1,024 */
  TB_CHK_MAGIC = 2,       /* "TBC1" */
  TB_CHK_VERSION = 3,     /* version 2 */
  TB_CHK_COUNTS = 4,      /* n_left, n_right at most 3; n_layer2 at most 4 */
  TB_CHK_CRC = 5,         /* the CRC-16 at the end */
  TB_CHK_BEYOND = 6,      /* beyond left and right: known kind, arg only on kind 2, kind 2 a stock entry opened by name */
  TB_CHK_EDGE = 7,        /* edge bytes: idle at least 1, the settle lock shorter than idle */
  TB_CHK_PAGE = 8,        /* a page record: grid, blocks, status, block type, inside the grid, no overlap */
  TB_CHK_WALK = 9,        /* the pages end exactly at the CRC */
  TB_CHK_FLAGS = 10,      /* flags bits 6 and 7 zero */
  TB_CHK_RESERVED = 11,   /* select_ms and the spare byte 19 zero */
  TB_CHK_BEYOND_L2 = 12,  /* beyond_l2: none, app list or an app */
  TB_CHK_MAIN_MODE = 20,  /* Main mode 0 or 1 */
  TB_CHK_ITEMS = 21,      /* Main items bit 15 zero */
  TB_CHK_SOON = 22,       /* soon_min 0 to 120 */
  TB_CHK_CLOCK = 23,      /* clock style 1 to 7, size 0 to 3, position 0 to 7, format bits 4 to 7 zero */
  TB_CHK_SLOT = 24,       /* the two slot records */
  TB_CHK_TITLE = 30,      /* page title below TB_TITLES */
  TB_CHK_ARG = 31,        /* block arg */
  TB_CHK_SIZE = 32,       /* a to-do or schedule list needs 224 x 104 px */
};
#define TB_REC_MIN (TB_REC_HEADER + TB_REC_MAIN + TB_REC_CRC)   /* 46: no page at all */
#define TB_REC_SPARE 19u                                         /* the header's spare byte */
#define TB_REC_SLOT_BYTES 6u
#define TB_SLOT_IDS 9u                                           /* 1 Upper .. 9 Right half (DESIGN.md section 16) */
#define TB_SLOT_TILE_ROW 0x80u                                   /* a slot's kind: a row of tiles */
#define TB_ITEM_CLOCK_HIDDEN (1u << 14)                          /* Main items bit 14 (C3); bit 15 must be zero */
#define TB_ITEM_MUST_BE_ZERO (1u << 15)
#define TB_SOON_MAX 120u
#define TB_FLAGS_MUST_BE_ZERO 0xc0u
#define TB_FMT_MUST_BE_ZERO 0xf0u
#define TB_LIST_MIN_W 224
#define TB_LIST_MIN_H 104

/* Rule 31: a block's arg (or a slot's single block arg) for a block type. */
static inline bool tb_check_arg(unsigned type, unsigned arg, unsigned flags)
{
  switch (type) {
    case TB_BLK_SHORTCUT:
      if (arg <= TB_APP_NONE || arg >= TB_APPS || tb_open_kind(arg) == TB_OPEN_NONE) return false;
#if TB_TEST_STRIP
      if (!(flags & TB_CHECK_BUILTIN) && (arg == TB_APP_TEST_MISSING || arg == TB_APP_TEST_LATE)) return false;
#endif
      (void)flags;
      return true;
    case TB_BLK_ACTION: return arg == TB_ACTION_DOWN || arg == TB_ACTION_UP;
    case TB_BLK_CLOCK: return arg <= TB_STYLE_ANALOGUE;
    default: return arg == 0;
  }
}
/* Rule 32: a to-do list or a schedule list needs at least 224 x 104 px in its page's grid. */
static inline bool tb_check_size(unsigned grid, const TBBlock *b)
{
  TBRect r;
  if (b->type != TB_BLK_TODO_LIST && b->type != TB_BLK_SCHED_LIST) return true;
  return tb_span(grid, b->row, b->col, b->rows, b->cols, &r) && r.w >= TB_LIST_MIN_W && r.h >= TB_LIST_MIN_H;
}
/* Rule 24: one slot record (6 bytes). */
static inline bool tb_check_slot(const uint8_t *s, unsigned flags)
{
  if (!s[0]) return !s[1] && !s[2] && !s[3] && !s[4] && !s[5];
  if (s[0] > TB_SLOT_IDS) return false;
  if (s[1] == TB_SLOT_TILE_ROW) {
    bool seen_zero = false, any = false;
    for (unsigned i = 2; i < TB_REC_SLOT_BYTES; i++) {
      if (!s[i]) { seen_zero = true; continue; }
      if (seen_zero || !tb_check_arg(TB_BLK_SHORTCUT, s[i], flags)) return false;
      any = true;
    }
    return any;
  }
  if (s[1] >= TB_BLK_KINDS || s[3] || s[4] || s[5]) return false;
  return tb_check_arg(s[1], s[2], flags);
}
/* One page record at p, `left` bytes before the CRC, `base` its offset in the record. Returns 0 and its size in *size, or a
 * code with *offset set. */
static inline unsigned tb_check_page(const uint8_t *p, size_t left, size_t base, unsigned flags, size_t *size, size_t *offset)
{
  TBGridDef g;
  uint32_t used = 0;
  if (left < TB_REC_PAGE) { *offset = base; return TB_CHK_WALK; }
  if (!tb_grid_def(p[0], &g) || p[1] > TB_REC_BLOCKS_MAX || TB_STATUS_LABEL(p[3]) > TB_STATUS_BATTERY ||
      (p[3] & TB_STATUS_MUST_BE_ZERO)) { *offset = base; return TB_CHK_PAGE; }
  if (p[2] >= TB_TITLES) { *offset = base + 2; return TB_CHK_TITLE; }
  size_t s = TB_REC_PAGE + TB_REC_BLOCK * (size_t)p[1];
  if (s > left) { *offset = base; return TB_CHK_WALK; }
  TBPage pg = {p[0], p[1], p[2], p[3], p + TB_REC_PAGE};
  for (unsigned i = 0; i < pg.n; i++) {
    TBBlock b = tb_block(&pg, i);
    size_t at = base + TB_REC_PAGE + TB_REC_BLOCK * (size_t)i;
    if (b.type >= TB_BLK_KINDS || !b.rows || !b.cols || b.row + b.rows > g.rows || b.col + b.cols > g.cols) {
      *offset = at; return TB_CHK_PAGE;
    }
    for (unsigned r = b.row; r < b.row + b.rows; r++)
      for (unsigned c = b.col; c < b.col + b.cols; c++) {
        uint32_t bit = 1u << (r * 4u + c);
        if (used & bit) { *offset = at; return TB_CHK_PAGE; }
        used |= bit;
      }
    if (!tb_check_arg(b.type, b.arg, flags)) { *offset = at + 3; return TB_CHK_ARG; }
    if (!tb_check_size(pg.grid, &b)) { *offset = at; return TB_CHK_SIZE; }
  }
  *size = s;
  return TB_CHK_OK;
}
/* The whole record. 0 = good. offset may be NULL. */
static inline unsigned tb_record_check(const uint8_t *p, size_t n, unsigned flags, size_t *offset)
{
  size_t off = 0, sink;
  unsigned r = TB_CHK_OK;
  if (!offset) offset = &sink;
  *offset = 0;
  if (!p || n < TB_REC_MIN || n > TB_REC_MAX) return TB_CHK_LENGTH;
  if (p[0] != 'T' || p[1] != 'B' || p[2] != 'C' || p[3] != '1') return TB_CHK_MAGIC;
  if (p[TB_REC_VER] != TB_REC_VERSION) { *offset = TB_REC_VER; return TB_CHK_VERSION; }
  if (p[TB_REC_NLEFT] > TB_REC_SIDE_MAX) { *offset = TB_REC_NLEFT; return TB_CHK_COUNTS; }
  if (p[TB_REC_NRIGHT] > TB_REC_SIDE_MAX) { *offset = TB_REC_NRIGHT; return TB_CHK_COUNTS; }
  if (p[TB_REC_NLAYER2] > TB_REC_LAYER2_MAX) { *offset = TB_REC_NLAYER2; return TB_CHK_COUNTS; }
  if (tb_crc16(p, n - TB_REC_CRC) != tb_rd16(p + n - TB_REC_CRC)) { *offset = n - TB_REC_CRC; return TB_CHK_CRC; }
  if (p[TB_REC_FLAGS] & TB_FLAGS_MUST_BE_ZERO) { *offset = TB_REC_FLAGS; return TB_CHK_FLAGS; }
  if (p[TB_REC_SELECT_MS] || p[TB_REC_SELECT_MS + 1]) { *offset = TB_REC_SELECT_MS; return TB_CHK_RESERVED; }
  if (p[TB_REC_SPARE]) { *offset = TB_REC_SPARE; return TB_CHK_RESERVED; }
  if (!tb_beyond_ok(p[TB_REC_BEYOND_L], p[TB_REC_BEYOND_L + 1])) { *offset = TB_REC_BEYOND_L; return TB_CHK_BEYOND; }
  if (!tb_beyond_ok(p[TB_REC_BEYOND_R], p[TB_REC_BEYOND_R + 1])) { *offset = TB_REC_BEYOND_R; return TB_CHK_BEYOND; }
  if (p[TB_REC_BEYOND_L2] > TB_BEYOND_APP || !tb_beyond_ok(p[TB_REC_BEYOND_L2], p[TB_REC_BEYOND_L2 + 1])) {
    *offset = TB_REC_BEYOND_L2; return TB_CHK_BEYOND_L2;
  }
  if (!tb_edge_ok(p[TB_REC_EDGE], p[TB_REC_EDGE + 1])) { *offset = TB_REC_EDGE; return TB_CHK_EDGE; }
  if (p[TB_REC_MAIN_MODE] > 1) { *offset = TB_REC_MAIN_MODE; return TB_CHK_MAIN_MODE; }
  if (tb_rd16(p + TB_REC_MAIN_ITEMS) & TB_ITEM_MUST_BE_ZERO) { *offset = TB_REC_MAIN_ITEMS; return TB_CHK_ITEMS; }
  if (p[TB_REC_MAIN_SOON] > TB_SOON_MAX) { *offset = TB_REC_MAIN_SOON; return TB_CHK_SOON; }
  {
    const uint8_t *k = p + TB_REC_MAIN_CLOCK;
    if (k[0] < TB_STYLE_SOLID || k[0] > TB_STYLE_ANALOGUE) { *offset = TB_REC_MAIN_CLOCK; return TB_CHK_CLOCK; }
    if (k[1] > TB_SIZE_XL) { *offset = TB_REC_MAIN_CLOCK + 1; return TB_CHK_CLOCK; }
    if (k[2] > TB_POS_TOP) { *offset = TB_REC_MAIN_CLOCK + 2; return TB_CHK_CLOCK; }
    if (k[3] & TB_FMT_MUST_BE_ZERO) { *offset = TB_REC_MAIN_CLOCK + 3; return TB_CHK_CLOCK; }
  }
  for (unsigned i = 0; i < 2; i++) {
    const uint8_t *s = p + TB_REC_MAIN_SLOTS + TB_REC_SLOT_BYTES * i;
    if (!tb_check_slot(s, flags) || (i == 1 && s[0] && s[0] == p[TB_REC_MAIN_SLOTS])) {
      *offset = TB_REC_MAIN_SLOTS + TB_REC_SLOT_BYTES * i; return TB_CHK_SLOT;
    }
  }
  unsigned pages = p[TB_REC_NLEFT] + p[TB_REC_NRIGHT] + p[TB_REC_NLAYER2] + (p[TB_REC_MAIN_MODE] ? 1u : 0u);
  size_t end = n - TB_REC_CRC;
  off = TB_REC_HEADER + TB_REC_MAIN;
  for (unsigned i = 0; i < pages; i++) {
    size_t s = 0;
    r = tb_check_page(p + off, end - off, off, flags, &s, offset);
    if (r) return r;
    off += s;
  }
  if (off != end) { *offset = off; return TB_CHK_WALK; }
  return TB_CHK_OK;
}
#endif
