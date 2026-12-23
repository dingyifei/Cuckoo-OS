/* The board: the full checker, tb_record_check (src/board-emu-v2/
 * tb_check.h). Host only: no device, no stock bytes, run by board_v2_rules_host_test.py.
 *   - every rule of A3, old and new, with one record that breaks only that rule, and the code and offset it gives;
 *   - the built-in record of the build passes with TB_CHECK_BUILTIN (run once per switch variant: default, -DTB_TEST_STRIP=1,
 *     -DTB_TEST_CLOCKS=1, -DTB_TEST_CLOCKS=2); the TB_TEST_STRIP record is refused without the flag;
 *   - the 794-byte largest record passes, a 1,025-byte record fails; items bit 14 and beyond kind 5 pass;
 *   - fuzz: 100,000 records made by flipping bytes of valid ones, the CRC repaired; under AddressSanitizer the checker never
 *     reads outside the buffer (each record sits at the very end of a heap block of its exact size), and every accepted
 *     record walks with tb_strip_side to its last page and passes tb_strip_check.
 * With "--records DIR FILE..." it prints code and offset for each record file instead (the run folder's records README).
 *   cc -std=c11 -Wall -Wextra -Werror -g -fsanitize=address,undefined -I firmware/src firmware/tests/board_v2_check_test.c -o <scratch>/chk */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include "board-emu-v2/tb_check.h"

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

/* ---- a record builder ---- */
typedef struct { uint8_t b[TB_REC_MAX + 64]; size_t n; } Rec;
static void rec_head(Rec *r, unsigned nl, unsigned nr, unsigned nl2)
{
  static const uint8_t head[TB_REC_HEADER + TB_REC_MAIN] = {
    'T', 'B', 'C', '1', 2, 0x0c, 0, 0, TB_BEYOND_DOWN, 0, TB_BEYOND_UP, 0, 0, 0, 50, 30, 0, TB_BEYOND_LIST, 0, 0, 7, 0, 0, 0,
    0, 0x0f, 0, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
  memcpy(r->b, head, sizeof head);
  r->b[TB_REC_NLEFT] = (uint8_t)nl; r->b[TB_REC_NRIGHT] = (uint8_t)nr; r->b[TB_REC_NLAYER2] = (uint8_t)nl2;
  r->n = sizeof head;
}
static size_t rec_page(Rec *r, unsigned grid, unsigned title, unsigned status, unsigned n, const uint8_t *blocks)
{
  size_t at = r->n;
  r->b[r->n++] = (uint8_t)grid; r->b[r->n++] = (uint8_t)n; r->b[r->n++] = (uint8_t)title; r->b[r->n++] = (uint8_t)status;
  memcpy(r->b + r->n, blocks, 4u * n);
  r->n += 4u * n;
  return at;
}
static void rec_crc(Rec *r) { uint16_t c = tb_crc16(r->b, r->n); r->b[r->n++] = (uint8_t)c; r->b[r->n++] = (uint8_t)(c >> 8); }
static void rec_fix(uint8_t *p, size_t n) { uint16_t c = tb_crc16(p, n - 2); p[n - 2] = (uint8_t)c; p[n - 1] = (uint8_t)(c >> 8); }
/* A page of n shortcut tiles on a 4x4 grid. */
static size_t rec_tiles(Rec *r, unsigned n)
{
  uint8_t bl[64];
  for (unsigned i = 0; i < n; i++) { bl[4 * i] = TB_BLK_SHORTCUT; bl[4 * i + 1] = (uint8_t)((i / 4) << 4 | (i % 4)); bl[4 * i + 2] = 0x11; bl[4 * i + 3] = (uint8_t)(1 + i % 13); }
  return rec_page(r, TB_GRID_4X4, TB_TITLE_APPS, TB_STATUS_TIME, n, bl);
}
/* The base record of the rule cases: Left 1 = 2x4 shortcuts; Right 1 = 1x2 to-do and schedule lists; Right 2 = 3x3 with a
 * clock, a date, a quick action, a shortcut and a battery. Offsets of its pages are kept for the cases. */
static size_t off_l1, off_r1, off_r2;
static void base(Rec *r)
{
  static const uint8_t l1[] = {TB_BLK_SHORTCUT, 0x00, 0x11, TB_APP_RECORDER, TB_BLK_SHORTCUT, 0x01, 0x11, TB_APP_FOCUS,
                               TB_BLK_SHORTCUT, 0x12, 0x11, TB_APP_LIST, TB_BLK_SHORTCUT, 0x13, 0x11, TB_APP_MYAPPS};
  static const uint8_t r1[] = {TB_BLK_TODO_LIST, 0x00, 0x11, 0, TB_BLK_SCHED_LIST, 0x01, 0x11, 0};
  static const uint8_t r2[] = {TB_BLK_CLOCK, 0x00, 0x11, TB_STYLE_SEGMENT, TB_BLK_DATE, 0x01, 0x11, 0, TB_BLK_ACTION, 0x02, 0x11, TB_ACTION_UP,
                               TB_BLK_SHORTCUT, 0x10, 0x11, TB_APP_MAPS, TB_BLK_BATTERY, 0x11, 0x12, 0};
  rec_head(r, 1, 2, 0);
  off_l1 = rec_page(r, TB_GRID_2X4, TB_TITLE_TOOLS, TB_STATUS_TIME, 4, l1);
  off_r1 = rec_page(r, TB_GRID_1X2, TB_TITLE_TODAY, TB_STATUS_TIME, 2, r1);
  off_r2 = rec_page(r, TB_GRID_3X3, TB_TITLE_NONE, TB_STATUS_NONE, 5, r2);
  rec_crc(r);
}
/* The largest record: hand-made Main, three pages a side, four second-layer pages, 16 blocks each: 794 bytes. */
static void largest(Rec *r)
{
  rec_head(r, 3, 3, 4);
  r->b[TB_REC_MAIN_MODE] = 1;
  for (unsigned i = 0; i < 11; i++) rec_tiles(r, 16);
  rec_crc(r);
}

/* Checks a copy at the end of an exact-size heap block (ASan catches a read past it). */
static unsigned run(const uint8_t *p, size_t n, unsigned flags, size_t *off)
{
  uint8_t *h = malloc(n ? n : 1);
  memcpy(h, p, n);
  unsigned r = tb_record_check(h, n, flags, off);
  free(h);
  return r;
}
static int case_line;
static void expect(const Rec *r, unsigned code, size_t off, int line)
{
  size_t o = 12345;
  unsigned got = run(r->b, r->n, 0, &o);
  checks++;
  if (got != code || (code && o != off)) { printf("FAIL line %d: code %u offset %zu, wanted %u at %zu\n", line, got, o, code, off); fails++; }
  case_line++;
}
#define EXPECT(r, code, off) expect(r, code, off, __LINE__)
/* Mutate a copy of the base at byte i to v, repair the CRC, expect code at off. */
static void poke(const Rec *b, size_t i, uint8_t v, unsigned code, size_t off, int line)
{
  Rec r = *b;
  r.b[i] = v;
  rec_fix(r.b, r.n);
  expect(&r, code, off, line);
}
#define POKE(i, v, code, off) poke(&b, i, v, code, off, __LINE__)

static void rules(void)
{
  Rec b, r;
  base(&b);
  EXPECT(&b, TB_CHK_OK, 0);
  /* 1 length */
  r = b; r.n = TB_REC_MIN - 1; EXPECT(&r, TB_CHK_LENGTH, 0);
  { size_t o = 1; CHECK(tb_record_check(NULL, 100, 0, &o) == TB_CHK_LENGTH && o == 0); }
  { static uint8_t big[TB_REC_MAX + 1]; memcpy(big, b.b, b.n); CHECK(run(big, sizeof big, 0, NULL) == TB_CHK_LENGTH); }
  /* 2 magic, 3 version, 4 counts (the CRC is repaired: each code comes before the CRC check anyway) */
  POKE(3, '2', TB_CHK_MAGIC, 0);
  POKE(TB_REC_VER, 3, TB_CHK_VERSION, 4);
  POKE(TB_REC_NLEFT, 4, TB_CHK_COUNTS, 6);
  POKE(TB_REC_NRIGHT, 4, TB_CHK_COUNTS, 7);
  POKE(TB_REC_NLAYER2, 5, TB_CHK_COUNTS, 16);
  /* 5 CRC */
  r = b; r.b[r.n - 1] ^= 1; EXPECT(&r, TB_CHK_CRC, r.n - 2);
  r = b; r.b[30] ^= 0x40; EXPECT(&r, TB_CHK_CRC, r.n - 2);
  /* 6 beyond left / right */
  POKE(TB_REC_BEYOND_L, TB_BEYOND_KINDS, TB_CHK_BEYOND, 8);
  POKE(TB_REC_BEYOND_R + 1, 1, TB_CHK_BEYOND, 10);                       /* an arg on kind 4 */
  { Rec c = b; c.b[TB_REC_BEYOND_L] = TB_BEYOND_APP; c.b[TB_REC_BEYOND_L + 1] = TB_APP_FOCUS; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_BEYOND, 8); }
  { Rec c = b; c.b[TB_REC_BEYOND_R] = TB_BEYOND_APP; c.b[TB_REC_BEYOND_R + 1] = TB_APP_MEMORY; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0); }
  { Rec c = b; c.b[TB_REC_BEYOND_L] = TB_BEYOND_DIAL; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0);              /* kind 5 passes */
    c.b[TB_REC_BEYOND_L + 1] = 1; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_BEYOND, 8); }
  { Rec c = b; c.b[TB_REC_BEYOND_R] = TB_BEYOND_DIAL; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0); }
  CHECK(tb_stop_type(TB_BEYOND_DIAL, 0) == TB_STOP_BRIGHT && tb_beyond_ok(TB_BEYOND_DIAL, 0) && !tb_beyond_ok(TB_BEYOND_DIAL, 1));
  /* 7 edge */
  POKE(TB_REC_EDGE + 1, 0, TB_CHK_EDGE, 14);
  { Rec c = b; c.b[TB_REC_EDGE] = 30; c.b[TB_REC_EDGE + 1] = 3; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_EDGE, 14);     /* 300 = 300 ms */
    c.b[TB_REC_EDGE] = 29; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0); }
  /* 8 page record and blocks */
  POKE(off_r1, TB_GRID_COUNT, TB_CHK_PAGE, off_r1);
  POKE(off_r1 + 3, TB_STATUS_BATTERY + 1, TB_CHK_PAGE, off_r1);
  POKE(off_r1 + 3, 0x10, TB_CHK_PAGE, off_r1);
  POKE(off_r2 + 4, TB_BLK_KINDS, TB_CHK_PAGE, off_r2 + 4);               /* an unknown block type */
  POKE(off_r2 + 4 + 2, 0x14, TB_CHK_PAGE, off_r2 + 4);                   /* a clock 1x4 on a 3x3 grid */
  POKE(off_r2 + 4 + 2, 0x10, TB_CHK_PAGE, off_r2 + 4);                   /* zero columns */
  POKE(off_r2 + 4 + 4 + 1, 0x00, TB_CHK_PAGE, off_r2 + 8);               /* the date on the clock's cell */
  POKE(off_r2 + 4 * 5 + 1, 0x01, TB_CHK_PAGE, off_r2 + 4 * 5);           /* the battery (2 wide) over the date */
  { Rec c; rec_head(&c, 0, 1, 0); uint8_t bl[17 * 4]; for (unsigned i = 0; i < 17; i++) { bl[4 * i] = TB_BLK_DATE; bl[4 * i + 1] = 0; bl[4 * i + 2] = 0x11; bl[4 * i + 3] = 0; }
    size_t at = rec_page(&c, TB_GRID_4X4, 0, 0, 17, bl); rec_crc(&c); EXPECT(&c, TB_CHK_PAGE, at); }
  /* 9 the walk */
  { Rec c; rec_head(&c, 0, 1, 0); rec_tiles(&c, 3); size_t end = c.n; c.n += 4; memset(c.b + end, 0, 4); rec_crc(&c); EXPECT(&c, TB_CHK_WALK, end); }
  { Rec c; rec_head(&c, 0, 2, 0); size_t at = c.n; rec_tiles(&c, 3); size_t end = c.n; rec_crc(&c); EXPECT(&c, TB_CHK_WALK, end); (void)at; }
  { Rec c; rec_head(&c, 0, 1, 0); size_t at = rec_tiles(&c, 3); c.b[at + 1] = 4; rec_crc(&c); EXPECT(&c, TB_CHK_WALK, at); }     /* blocks past the CRC */
  { Rec c; rec_head(&c, 0, 1, 0); c.b[c.n++] = TB_GRID_4X4; c.b[c.n++] = 0; rec_crc(&c); EXPECT(&c, TB_CHK_WALK, TB_REC_HEADER + TB_REC_MAIN); }
  /* 10 flags; 11 select_ms and the spare byte */
  POKE(TB_REC_FLAGS, 0x4c, TB_CHK_FLAGS, 5);
  POKE(TB_REC_FLAGS, 0x8c, TB_CHK_FLAGS, 5);
  { Rec c = b; c.b[TB_REC_FLAGS] = 0x3f; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0); }
  POKE(TB_REC_SELECT_MS, 1, TB_CHK_RESERVED, 12);
  POKE(TB_REC_SELECT_MS + 1, 1, TB_CHK_RESERVED, 12);
  POKE(TB_REC_SPARE, 1, TB_CHK_RESERVED, 19);
  /* 12 beyond_l2 */
  POKE(TB_REC_BEYOND_L2, TB_BEYOND_DOWN, TB_CHK_BEYOND_L2, 17);
  POKE(TB_REC_BEYOND_L2, TB_BEYOND_DIAL, TB_CHK_BEYOND_L2, 17);
  POKE(TB_REC_BEYOND_L2 + 1, 3, TB_CHK_BEYOND_L2, 17);                   /* an arg on the list */
  { Rec c = b; c.b[TB_REC_BEYOND_L2] = TB_BEYOND_APP; c.b[TB_REC_BEYOND_L2 + 1] = TB_APP_RECORDER; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0);
    c.b[TB_REC_BEYOND_L2] = TB_BEYOND_NONE; c.b[TB_REC_BEYOND_L2 + 1] = 0; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0); }
  /* 20 to 24, Main */
  POKE(TB_REC_MAIN_MODE, 2, TB_CHK_MAIN_MODE, 24);
  POKE(TB_REC_MAIN_ITEMS + 1, 0x80, TB_CHK_ITEMS, 25);
  { Rec c = b; c.b[TB_REC_MAIN_ITEMS + 1] = 0x40; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0); }      /* bit 14: clock hidden */
  POKE(TB_REC_MAIN_SOON, TB_SOON_MAX + 1, TB_CHK_SOON, 27);
  { Rec c = b; c.b[TB_REC_MAIN_SOON] = TB_SOON_MAX; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0); }
  POKE(TB_REC_MAIN_CLOCK, 0, TB_CHK_CLOCK, 28);
  POKE(TB_REC_MAIN_CLOCK, 8, TB_CHK_CLOCK, 28);
  POKE(TB_REC_MAIN_CLOCK + 1, 4, TB_CHK_CLOCK, 29);
  POKE(TB_REC_MAIN_CLOCK + 2, 8, TB_CHK_CLOCK, 30);
  POKE(TB_REC_MAIN_CLOCK + 3, 0x10, TB_CHK_CLOCK, 31);
  { Rec c = b; c.b[TB_REC_MAIN_CLOCK] = TB_STYLE_ANALOGUE; c.b[TB_REC_MAIN_CLOCK + 1] = TB_SIZE_XL; c.b[TB_REC_MAIN_CLOCK + 2] = TB_POS_TOP;
    c.b[TB_REC_MAIN_CLOCK + 3] = 0x0f; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_OK, 0); }
  /* 24 slots */
  {
    const size_t s0 = TB_REC_MAIN_SLOTS, s1 = s0 + 6;
    struct { uint8_t a[6], b[6]; unsigned code; size_t off; } t[] = {
      {{0, 0, 0, 0, 0, 1}, {0}, TB_CHK_SLOT, s0},                                   /* empty slot with a nonzero byte */
      {{0, 0, 0, 0, 1, 0}, {0}, TB_CHK_SLOT, s0}, {{0, 0, 0, 1, 0, 0}, {0}, TB_CHK_SLOT, s0}, {{0, 0, 1, 0, 0, 0}, {0}, TB_CHK_SLOT, s0},
      {{0, TB_BLK_DATE, 0, 0, 0, 0}, {0}, TB_CHK_SLOT, s0},                         /* a block without a slot */
      {{10, TB_BLK_DATE, 0, 0, 0, 0}, {0}, TB_CHK_SLOT, s0},                        /* slot id 10 */
      {{1, TB_BLK_KINDS, 0, 0, 0, 0}, {0}, TB_CHK_SLOT, s0},                        /* unknown kind */
      {{4, TB_SLOT_TILE_ROW, 0, 0, 0, 0}, {0}, TB_CHK_SLOT, s0},                    /* a tile row with no tile */
      {{4, TB_SLOT_TILE_ROW, 0, TB_APP_MUSIC, 0, 0}, {0}, TB_CHK_SLOT, s0},         /* a zero before a nonzero */
      {{4, TB_SLOT_TILE_ROW, TB_APP_MUSIC, TB_APPS, 0, 0}, {0}, TB_CHK_SLOT, s0},   /* a bad app */
      {{2, TB_BLK_CLOCK, 3, 1, 0, 0}, {0}, TB_CHK_SLOT, s0},                        /* a single block with arg 2 */
      {{2, TB_BLK_CLOCK, 8, 0, 0, 0}, {0}, TB_CHK_SLOT, s0},                        /* its arg against rule 31 */
      {{0}, {9, TB_BLK_ACTION, 3, 0, 0, 0}, TB_CHK_SLOT, s1},
      {{5, TB_BLK_WEATHER, 0, 0, 0, 0}, {5, TB_BLK_DATE, 0, 0, 0, 0}, TB_CHK_SLOT, s1},   /* the same slot twice */
      {{4, TB_SLOT_TILE_ROW, TB_APP_MUSIC, TB_APP_FOCUS, TB_APP_LIST, TB_APP_RECORDER}, {1, TB_BLK_CLOCK, TB_STYLE_DOTS, 0, 0, 0}, TB_CHK_OK, 0},
      {{4, TB_SLOT_TILE_ROW, TB_APP_MUSIC, 0, 0, 0}, {9, TB_BLK_ACTION, 1, 0, 0, 0}, TB_CHK_OK, 0},
    };
    for (unsigned i = 0; i < sizeof t / sizeof t[0]; i++) {
      Rec c = b;
      memcpy(c.b + s0, t[i].a, 6); memcpy(c.b + s1, t[i].b, 6); rec_fix(c.b, c.n);
      expect(&c, t[i].code, t[i].off, __LINE__ * 1000 + (int)i);
    }
  }
  /* 30 title; 31 arg; 32 size */
  POKE(off_l1 + 2, TB_TITLES, TB_CHK_TITLE, off_l1 + 2);
  /* Titles 5 to 8 pass; 9 (TB_TITLES, above) is refused at the title byte. */
  CHECK(TB_TITLES == 9 && TB_TITLE_MEDIA == 5 && TB_TITLE_WORK == 6 && TB_TITLE_HOME == 7 && TB_TITLE_MORE == 8);
  for (unsigned ti = TB_TITLE_MEDIA; ti <= TB_TITLE_MORE; ti++) POKE(off_l1 + 2, ti, TB_CHK_OK, 0);
  POKE(off_l1 + 2, 9, TB_CHK_TITLE, off_l1 + 2);
  POKE(off_l1 + 4 + 3, TB_APP_NONE, TB_CHK_ARG, off_l1 + 7);
  POKE(off_l1 + 4 + 3, TB_APPS, TB_CHK_ARG, off_l1 + 7);
  /* The schedule list's target is never a shortcut's arg, nor a beyond action's, nor beyond_l2's. */
  POKE(off_l1 + 4 + 3, TB_ACT_SCHEDULE, TB_CHK_ARG, off_l1 + 7);
  { Rec c = b; c.b[TB_REC_BEYOND_L] = TB_BEYOND_APP; c.b[TB_REC_BEYOND_L + 1] = TB_ACT_SCHEDULE; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_BEYOND, 8); }
  { Rec c = b; c.b[TB_REC_BEYOND_L2] = TB_BEYOND_APP; c.b[TB_REC_BEYOND_L2 + 1] = TB_ACT_SCHEDULE; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_BEYOND_L2, 17); }
  CHECK(!tb_app_rememberable(TB_ACT_SCHEDULE) && tb_open_kind(TB_ACT_SCHEDULE) == TB_OPEN_SCHEDULE && !tb_open_package(TB_ACT_SCHEDULE));
  POKE(off_r2 + 4 + 3, TB_STYLE_ANALOGUE + 1, TB_CHK_ARG, off_r2 + 7);    /* a clock style 8 */
  POKE(off_r2 + 8 + 3, 1, TB_CHK_ARG, off_r2 + 11);                       /* a date with an arg */
  POKE(off_r2 + 12 + 3, 3, TB_CHK_ARG, off_r2 + 15);                      /* a quick action 3 */
  POKE(off_r2 + 12 + 3, 0, TB_CHK_ARG, off_r2 + 15);
  POKE(off_r1 + 4 + 3, 1, TB_CHK_ARG, off_r1 + 7);                        /* a to-do list with an arg */
  {
    struct { unsigned grid, cell, span; unsigned code; } t[] = {
      {TB_GRID_2X2, 0x00, 0x11, TB_CHK_SIZE},  /* 224 x 74 */
      {TB_GRID_2X1, 0x00, 0x11, TB_CHK_SIZE},  /* 460 x 74 */
      {TB_GRID_3X3, 0x00, 0x22, TB_CHK_OK},    /* 302 x 120 */
      {TB_GRID_3X3, 0x00, 0x12, TB_CHK_SIZE},  /* 302 x 56 */
      {TB_GRID_2X2, 0x00, 0x21, TB_CHK_OK},    /* 224 x 156 */
      {TB_GRID_4X4, 0x00, 0x32, TB_CHK_OK},    /* 224 x ... */
      {TB_GRID_4X2, 0x00, 0x31, TB_CHK_OK},
      {TB_GRID_4X2, 0x00, 0x21, TB_CHK_SIZE},
    };
    for (unsigned k = 0; k < 2; k++)
      for (unsigned i = 0; i < sizeof t / sizeof t[0]; i++) {
        Rec c; rec_head(&c, 0, 1, 0);
        uint8_t bl[4] = {(uint8_t)(k ? TB_BLK_SCHED_LIST : TB_BLK_TODO_LIST), (uint8_t)t[i].cell, (uint8_t)t[i].span, 0};
        size_t at = rec_page(&c, t[i].grid, 0, 0, 1, bl); rec_crc(&c);
        TBRect rr; bool in = tb_span(t[i].grid, 0, 0, t[i].span >> 4, t[i].span & 15, &rr);
        unsigned want = in && rr.w >= 224 && rr.h >= 104 ? TB_CHK_OK : TB_CHK_SIZE;
        CHECK(want == t[i].code);
        expect(&c, t[i].code, at + 4, __LINE__ * 1000 + (int)i);
      }
  }
  /* A hand-made Main's page is checked like a side page and comes first. */
  {
    Rec c; rec_head(&c, 0, 1, 0); c.b[TB_REC_MAIN_MODE] = 1; size_t m = rec_tiles(&c, 2); rec_tiles(&c, 3); rec_crc(&c); EXPECT(&c, TB_CHK_OK, 0);
    c.b[m + 4 + 3] = 0; rec_fix(c.b, c.n); EXPECT(&c, TB_CHK_ARG, m + 7);
    Rec d; rec_head(&d, 0, 1, 0); d.b[TB_REC_MAIN_MODE] = 1; rec_tiles(&d, 2); rec_crc(&d); EXPECT(&d, TB_CHK_WALK, d.n - 2);   /* one page short */
  }
  /* The minimum record (no page) and the largest. */
  { Rec c; rec_head(&c, 0, 0, 0); rec_crc(&c); CHECK(c.n == 46); EXPECT(&c, TB_CHK_OK, 0); }
  { Rec c; largest(&c); CHECK(c.n == 794); EXPECT(&c, TB_CHK_OK, 0); CHECK(tb_strip_check(c.b, c.n)); }
  /* tb_strip_check is unchanged: it still refuses the old cases and accepts the dial on the ends (tb_beyond_ok). */
  CHECK(tb_strip_check(b.b, b.n));
}

/* The built-in record of this build (A3): passes with TB_CHECK_BUILTIN; the TB_TEST_STRIP record is refused without it. */
static void builtin(void)
{
  size_t n, off = 99;
  const uint8_t *p = tb_strip_default(&n);
  CHECK(tb_record_check(p, n, TB_CHECK_BUILTIN, &off) == TB_CHK_OK);
  unsigned plain = tb_record_check(p, n, 0, &off);
#if TB_TEST_STRIP
  CHECK(plain == TB_CHK_ARG);
  printf("built-in (TB_TEST_STRIP 1): %zu bytes, BUILTIN ok, without the flag code %u at %zu\n", n, plain, off);
#else
  CHECK(plain == TB_CHK_OK);
  printf("built-in (TB_TEST_CLOCKS %d): %zu bytes, passes with and without TB_CHECK_BUILTIN\n", TB_TEST_CLOCKS, n);
#endif
}

/* Fuzz. */
static uint32_t rng = 0x2545f491u;
static uint32_t rnd(void) { rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5; return rng; }
static void fuzz(void)
{
  Rec seeds[4];
  base(&seeds[0]);
  largest(&seeds[1]);
  { size_t n; const uint8_t *p = tb_strip_default(&n); memcpy(seeds[2].b, p, n); seeds[2].n = n; }
  rec_head(&seeds[3], 2, 1, 1); rec_tiles(&seeds[3], 5); rec_tiles(&seeds[3], 1); rec_tiles(&seeds[3], 16); rec_tiles(&seeds[3], 2); rec_crc(&seeds[3]);
  unsigned accepted = 0, codes[40] = {0};
  for (unsigned it = 0; it < 100000; it++) {
    const Rec *s = &seeds[it % 4];
    uint8_t buf[TB_REC_MAX + 8];
    size_t n = s->n;
    memcpy(buf, s->b, n);
    unsigned flips = 1 + rnd() % 4;
    for (unsigned f = 0; f < flips; f++) {
      uint32_t r = rnd();
      size_t at = r % (n - 2);
      if (r & 0x10000) buf[at] ^= (uint8_t)(1u << ((r >> 8) & 7)); else buf[at] = (uint8_t)(r >> 20);
    }
    if (rnd() % 16 == 0) { size_t cut = 1 + rnd() % 8; n = n > TB_REC_MIN + cut ? n - cut : n; }   /* a shorter record */
    rec_fix(buf, n);
    uint8_t *h = malloc(n);
    memcpy(h, buf, n);
    size_t off = 0;
    unsigned code = tb_record_check(h, n, 0, &off);
    CHECK(off <= n);
    if (code < 40) codes[code]++;
    if (code == TB_CHK_OK) {
      accepted++;
      CHECK(tb_strip_check(h, n));
      int nl = h[TB_REC_NLEFT], nr = h[TB_REC_NRIGHT];
      TBPage pg;
      for (int pos = -nl; pos <= nr; pos++) {
        if (!pos) continue;
        CHECK(tb_strip_side(h, pos, &pg));
        CHECK(pg.blocks + 4u * pg.n <= h + n - 2);
      }
    }
    free(h);
  }
  printf("fuzz: 100000 records, %u accepted; codes:", accepted);
  for (unsigned i = 0; i < 40; i++) if (codes[i]) printf(" %u:%u", i, codes[i]);
  printf("\n");
  CHECK(accepted > 0);
}

static int records(int argc, char **argv)
{
  for (int i = 0; i < argc; i++) {
    FILE *f = fopen(argv[i], "rb");
    if (!f) { printf("%s: cannot open\n", argv[i]); return 1; }
    static uint8_t b[4096];
    size_t n = fread(b, 1, sizeof b, f);
    fclose(f);
    size_t off = 0;
    unsigned code = tb_record_check(b, n, 0, &off);
    const char *s = strrchr(argv[i], '/');
    printf("%s\t%zu bytes\tcode %u\toffset %zu\n", s ? s + 1 : argv[i], n, code, code ? off : 0);
  }
  return 0;
}

int main(int argc, char **argv)
{
  if (argc > 1 && !strcmp(argv[1], "--records")) return records(argc - 2, argv + 2);
  rules();
  builtin();
  fuzz();
  printf("rule cases: %d\n", case_line);
  if (fails) { printf("board_v2_check_test: %d of %d checks FAILED\n", fails, checks); return 1; }
  printf("board_v2_check_test: all %d checks passed\n", checks);
  return 0;
}
