/* The board: the pure geometry of src/board-emu-v2/tb_layout.h and the compiled-in strip of tb_strip.h, and the
 * record reader; the
 * six-page strip, its CRC, the status byte's mode bits accepted and bits 4 to 7 refused. Host only: no device, no stock bytes.
 *
 * The grid figures below (cell width, cell height, grid top) are the design's, copied by hand.
 *
 * Run from the repository root:
 *   cc -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined -g -I firmware/src firmware/tests/board_v2_layout_test.c \
 *      -o <scratch>/board_v2_layout_test && <scratch>/board_v2_layout_test */
#include <stdio.h>
#include <string.h>
#include "board-emu-v2/tb_layout.h"
#include "board-emu-v2/tb_strip.h"

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)
static int rect_is(TBRect r, int x, int y, int w, int h) { return r.x == x && r.y == y && r.w == w && r.h == h; }

static void grids(void)
{
  /* metrics.json "grids": [cell w, cell h, grid top] by name; ids in the record's order. */
  static const struct { const char *name; int w, h, y0, rows, cols; } want[TB_GRID_COUNT] = {
    {"1x2", 224, 156, 56, 1, 2}, {"2x1", 460, 74, 56, 2, 1}, {"2x2", 224, 74, 56, 2, 2}, {"2x4", 106, 74, 56, 2, 4},
    {"4x2", 224, 40, 28, 4, 2},  {"3x3", 144, 56, 28, 3, 3}, {"4x4", 106, 36, 44, 4, 4},
  };
  for (unsigned g = 0; g < TB_GRID_COUNT; g++) {
    int w, h, y0;
    TBGridDef d;
    CHECK(tb_cell_size(g, &w, &h, &y0) && tb_grid_def(g, &d));
    CHECK(w == want[g].w && h == want[g].h && y0 == want[g].y0);
    CHECK(d.rows == want[g].rows && d.cols == want[g].cols);
    /* The whole grid fills the core x 40..500 and ends at y 212. */
    TBRect all;
    CHECK(tb_span(g, 0, 0, d.rows, d.cols, &all) && rect_is(all, 40, y0, 460, 212 - y0));
    /* The last cell ends at the right and bottom edges. */
    TBRect last;
    CHECK(tb_span(g, d.rows - 1u, d.cols - 1u, 1, 1, &last) && last.x + last.w == 500 && last.y + last.h == 212);
    /* Out of the grid. */
    TBRect r;
    CHECK(!tb_span(g, d.rows, 0, 1, 1, &r) && !tb_span(g, 0, d.cols, 1, 1, &r) && !tb_span(g, 0, 0, 0, 1, &r));
    CHECK(!tb_span(g, 0, 1, 1, d.cols, &r));
  }
  int w, h, y0;
  CHECK(!tb_cell_size(TB_GRID_COUNT, &w, &h, &y0));
  /* Section 6 cells: Right 1 (1x2) and Left 1 (2x4: 106 x 74 at x = 40 + 118 c, y = 56 + 82 r). */
  TBRect r;
  CHECK(tb_span(TB_GRID_1X2, 0, 0, 1, 1, &r) && rect_is(r, 40, 56, 224, 156));
  CHECK(tb_span(TB_GRID_1X2, 0, 1, 1, 1, &r) && rect_is(r, 276, 56, 224, 156));
  for (int row = 0; row < 2; row++)
    for (int col = 0; col < 4; col++) CHECK(tb_span(TB_GRID_2X4, row, col, 1, 1, &r) && rect_is(r, 40 + 118 * col, 56 + 82 * row, 106, 74));
  /* Spans of the pictures: a clock over two cells in 2x2 and in 3x3, over 2x2 cells in 2x4 and 4x4, a list over four rows of 4x2. */
  CHECK(tb_span(TB_GRID_2X2, 1, 0, 1, 2, &r) && rect_is(r, 40, 138, 460, 74));
  CHECK(tb_span(TB_GRID_3X3, 0, 1, 1, 2, &r) && rect_is(r, 198, 28, 302, 56));
  CHECK(tb_span(TB_GRID_2X4, 0, 0, 2, 2, &r) && rect_is(r, 40, 56, 224, 156));
  CHECK(tb_span(TB_GRID_4X4, 0, 0, 2, 2, &r) && rect_is(r, 40, 44, 224, 80));
  CHECK(tb_span(TB_GRID_4X2, 0, 1, 4, 1, &r) && rect_is(r, 276, 28, 224, 184));
  /* Tile: icon at (x+41, y+7), label box (x, y+37, 106, 28). */
  CHECK(tb_span(TB_GRID_2X4, 1, 3, 1, 1, &r));
  CHECK(rect_is(tb_tile_icon(r), r.x + 41, r.y + 7, 24, 24) && rect_is(tb_tile_label(r), r.x, r.y + 37, 106, 28));
}

static void main_rows(void)
{
  uint8_t k[2];
  tb_main_rows(true, true, k); CHECK(k[0] == TB_LINE_TODO && k[1] == TB_LINE_EVENT);
  tb_main_rows(true, false, k); CHECK(k[0] == TB_LINE_NONE && k[1] == TB_LINE_TODO);
  tb_main_rows(false, true, k); CHECK(k[0] == TB_LINE_NONE && k[1] == TB_LINE_EVENT);
  tb_main_rows(false, false, k); CHECK(k[0] == TB_LINE_NONE && k[1] == TB_LINE_NONE);
  CHECK(tb_main_row_y(0) == 62 && tb_main_row_y(1) == 100);
  /* Section 6: row A square (44, 74), title x 60 at most 440; row B time x 40 (60), title x 112 at most 388. */
  CHECK(rect_is(tb_main_mark(62), 44, 74, 4, 4) && rect_is(tb_main_todo(62), 60, 62, 440, 28));
  CHECK(rect_is(tb_main_time(100), 40, 100, 60, 28) && rect_is(tb_main_event(100), 112, 100, 388, 28));
  CHECK(rect_is(tb_main_mark(100), 44, 112, 4, 4) && rect_is(tb_main_todo(100), 60, 100, 440, 28));
  /* The clock: five 36 px advances; the ink of "13:47" (174 wide) is centred on the lens. */
  CHECK(TB_CLOCK_W == 180 && TB_CLOCK_INK_X == (540 - 174) / 2 && TB_CLOCK_INK_Y + TB_CLOCK_DIGIT_H == 204);
}

static void chips(void)
{
  int x[8];
  /* The battery chip alone, 64 px, at x 436 (icon at 436, text at 464). */
  int w1[1] = {TB_BATT_CHIP_W};
  CHECK(TB_BATT_CHIP_W == 64 && tb_chips_pack(w1, 1, 108, x) == 1 && x[0] == 436);
  CHECK(x[0] + TB_ICON_PX + TB_CHIP_ICON_GAP == 464);
  /* Two chips with values fit the 150 px zone (64 + 14 + 64 = 142); a third bare icon (24) does not, and goes after the date. */
  int w3[3] = {64, 64, 24};
  CHECK(tb_chips_pack(w3, 3, 108, x) == 3 && x[0] == 436 && x[1] == 358 && x[2] == 40 + 108 + 14);
  /* With a 156 px Chinese date the left room ends at 190: 40 + 156 + 14 + 24 = 234 > 190, so it is dropped. */
  CHECK(tb_chips_pack(w3, 3, 156, x) == 2 && x[2] == -1);
  /* A chip wider than the zone is tried at the left; nothing is placed past x 190. */
  int wide[2] = {152, 64};
  CHECK(tb_chips_pack(wide, 2, 0, x) == 1 && x[0] == -1 && x[1] == 436);   /* 40 + 152 = 192 > 190: dropped */
  /* No date: the left cursor starts at x 40. */
  int w2[2] = {150, 100};
  CHECK(tb_chips_pack(w2, 2, 0, x) == 2 && x[0] == 350 && x[1] == 40);
  for (int n = 0; n < 8; n++) x[n] = 7;
  CHECK(tb_chips_pack(w2, 0, 0, x) == 0 && x[0] == 7);
}

static void pager(void)
{
  int w;
  /* Three pages: a 4x4 square at x 252, the 12x4 Main bar at x 264, a 4x4 square at x 284. */
  CHECK(tb_pager_x(1, 1, -1, &w) == 252 && w == 4);
  CHECK(tb_pager_x(1, 1, 0, &w) == 264 && w == 12);
  CHECK(tb_pager_x(1, 1, 1, &w) == 284 && w == 4);
  /* The design's 5-page pager (reference pictures): 240, 252, 264 bar, 284, 296. */
  CHECK(tb_pager_x(2, 2, -2, &w) == 240 && tb_pager_x(2, 2, -1, &w) == 252 && tb_pager_x(2, 2, 0, &w) == 264);
  CHECK(tb_pager_x(2, 2, 1, &w) == 284 && tb_pager_x(2, 2, 2, &w) == 296);
}

/* The compiled-in strip: six pages. Byte offsets: header 24,
 * Main 20, Left 2 at 44 (4 blocks), Left 1 at 64, Right 1 at 100, Right 2 at 112, Right 3 at 148, CRC at 200. */
static void strip(void)
{
  size_t n;
  const uint8_t *p = tb_strip_default(&n);
  TBPage pg;
  CHECK(n == 214 && tb_strip_check(p, n));
  CHECK(tb_crc16((const uint8_t *)"123456789", 9) == 0x29b1);
  CHECK(tb_crc16(p, n - 2) == tb_rd16(p + n - 2));
  CHECK(p[TB_REC_NLEFT] == 2 && p[TB_REC_NRIGHT] == 3 && p[TB_REC_NLAYER2] == 0 && p[TB_REC_MAIN_MODE] == 0);
  CHECK(p[TB_REC_FLAGS] == 0x0c && tb_rd16(p + TB_REC_SELECT_MS) == 0);
#if TB_TEST_STRIP   /* the test strip's click-only Recorder on the left and the app list on the right */
  CHECK(p[TB_REC_BEYOND_L] == TB_BEYOND_APP && p[TB_REC_BEYOND_L + 1] == TB_APP_RECORDER && p[TB_REC_BEYOND_R] == TB_BEYOND_LIST &&
        p[TB_REC_BEYOND_R + 1] == 0 && n == 214 && tb_rd16(p + n - 2) == 0xbb66);
#else              /* brightness down at the left end, up at the right end */
  CHECK(p[TB_REC_BEYOND_L] == TB_BEYOND_DOWN && p[TB_REC_BEYOND_L + 1] == 0 && p[TB_REC_BEYOND_R] == TB_BEYOND_UP &&
        p[TB_REC_BEYOND_R + 1] == 0 && tb_rd16(p + n - 2) == 0xd52a);
#endif
  CHECK(p[TB_REC_BEYOND_L2] == TB_BEYOND_LIST && p[TB_REC_BEYOND_L2 + 1] == 0 && p[TB_REC_EDGE] == 50 && p[TB_REC_EDGE + 1] == 30);
  CHECK(tb_strip_items(p) == 0x01ffu);   /* the M1 set, bits 0 to 8 */
  CHECK(p[TB_REC_MAIN_CLOCK] == TB_STYLE_PIXEL && p[TB_REC_MAIN_CLOCK + 1] == TB_SIZE_L && p[TB_REC_MAIN_CLOCK + 2] == TB_POS_BOTTOM &&
        p[TB_REC_MAIN_CLOCK + 3] == 0);
  static const uint8_t l1[8] = {TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_ASSIST, TB_APP_PROMPTER, TB_APP_FOCUS, TB_APP_NAVIGATE,
                                TB_APP_MUSIC, TB_APP_CAMERA};
  /* Left 2: 2x2, four wide tiles, "Quick", time. */
#if TB_TEST_STRIP
  static const uint8_t l2[4] = {TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_TEST_MISSING, TB_APP_TEST_LATE};
#else
  static const uint8_t l2[4] = {TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_TODO, TB_APP_MUSIC};
#endif
  CHECK(tb_strip_side(p, -2, &pg) && pg.grid == TB_GRID_2X2 && pg.n == 4 && pg.title == TB_TITLE_QUICK && pg.status == TB_STATUS_TIME);
  for (unsigned i = 0; i < 4; i++) {
    TBBlock b = tb_block(&pg, i);
    CHECK(b.type == TB_BLK_SHORTCUT && b.row == i / 2 && b.col == i % 2 && b.rows == 1 && b.cols == 1 && b.arg == l2[i]);
  }
  /* Left 1: 2x4, eight tiles in reading order. */
  CHECK(tb_strip_side(p, -1, &pg) && pg.grid == TB_GRID_2X4 && pg.n == 8 && pg.title == TB_TITLE_TOOLS && pg.status == TB_STATUS_TIME);
  for (unsigned i = 0; i < 8; i++) {
    TBBlock b = tb_block(&pg, i);
    CHECK(b.type == TB_BLK_SHORTCUT && b.row == i / 4 && b.col == i % 4 && b.rows == 1 && b.cols == 1 && b.arg == l1[i]);
  }
  /* Right 1: 1x2, to-do list then schedule list. */
  CHECK(tb_strip_side(p, 1, &pg) && pg.grid == TB_GRID_1X2 && pg.n == 2 && pg.title == TB_TITLE_TODAY && pg.status == TB_STATUS_TIME);
  TBBlock a = tb_block(&pg, 0), b = tb_block(&pg, 1);
  CHECK(a.type == TB_BLK_TODO_LIST && a.row == 0 && a.col == 0 && b.type == TB_BLK_SCHED_LIST && b.col == 1);
  /* Right 2: 4x2, full frame (no title, no right label), the eight of Left 1 in reading order. */
  CHECK(tb_strip_side(p, 2, &pg) && pg.grid == TB_GRID_4X2 && pg.n == 8 && pg.title == TB_TITLE_NONE && pg.status == TB_STATUS_NONE);
  for (unsigned i = 0; i < 8; i++) {
    TBBlock k = tb_block(&pg, i);
    CHECK(k.type == TB_BLK_SHORTCUT && k.row == i / 2 && k.col == i % 2 && k.arg == l1[i]);
  }
  /* Right 3: 4x4, twelve icon tiles, then row 3: My apps, an empty cell (Display, not built), Dimmer, Brighter. */
  static const uint8_t r3[12] = {TB_APP_RECORDER, TB_APP_CAPTIONS, TB_APP_ASSIST, TB_APP_PROMPTER, TB_APP_FOCUS, TB_APP_NAVIGATE,
                                 TB_APP_MUSIC, TB_APP_CAMERA, TB_APP_TODO, TB_APP_MEMORY, TB_APP_MAPS, TB_APP_LIST};
  CHECK(tb_strip_side(p, 3, &pg) && pg.grid == TB_GRID_4X4 && pg.n == 15 && pg.title == TB_TITLE_APPS && pg.status == TB_STATUS_TIME);
  {
    TBBlock m = tb_block(&pg, 12), d = tb_block(&pg, 13), u = tb_block(&pg, 14);
    CHECK(m.type == TB_BLK_SHORTCUT && m.row == 3 && m.col == 0 && m.arg == TB_APP_MYAPPS);
    CHECK(d.type == TB_BLK_ACTION && d.row == 3 && d.col == 2 && d.arg == TB_ACTION_DOWN);
    CHECK(u.type == TB_BLK_ACTION && u.row == 3 && u.col == 3 && u.arg == TB_ACTION_UP);
  }
  for (unsigned i = 0; i < 12; i++) {
    TBBlock k = tb_block(&pg, i);
    CHECK(k.type == TB_BLK_SHORTCUT && k.row == i / 4 && k.col == i % 4 && k.arg == r3[i]);
  }
  CHECK(!tb_strip_side(p, 0, &pg) && !tb_strip_side(p, 4, &pg) && !tb_strip_side(p, -3, &pg));
  /* A bad record is refused whole: each damage below on a copy. */
  uint8_t c[TB_REC_MAX];
  memcpy(c, p, n); c[0] = 'X'; CHECK(!tb_strip_check(c, n));
  memcpy(c, p, n); c[TB_REC_VER] = 1; CHECK(!tb_strip_check(c, n));
  memcpy(c, p, n); c[50] ^= 1; CHECK(!tb_strip_check(c, n));                       /* CRC */
  CHECK(!tb_strip_check(p, n - 1) && !tb_strip_check(NULL, n) && !tb_strip_check(p, 10));
  /* Damage with a fixed CRC: grid id, overlap, a block out of its grid, an unknown type, too many pages, status bits 4 to 7,
   * a right label beyond battery. */
  struct { size_t at; uint8_t v; } bad[] = {
    {64, 7},                      /* Left 1 grid 7 */
    {68 + 4 + 1, 0x00},           /* Left 1 tile 2 on tile 1's cell */
    {68 + 4 * 7 + 1, 0x14},       /* Left 1 tile 8 at column 4 */
    {68 + 4 * 7 + 2, 0x21},       /* Left 1 tile 8 two rows high from row 1 */
    {68, TB_BLK_KINDS},           /* unknown block type */
    {TB_REC_NRIGHT, 4},           /* more than three a side */
    {TB_REC_NLEFT, 3},            /* a third left page that is not there */
    {TB_REC_MAIN_MODE, 2},
    {64 + 3, TB_STATUS_TIME | 0x10},   /* status bit 4 */
    {64 + 3, TB_STATUS_TIME | 0x80},   /* status bit 7 */
    {148 + 3, 3},                 /* right label 3 */
    {152 + 4 * 11 + 1, 0x44},     /* Right 3 tile 12 at row 4 */
  };
  for (unsigned i = 0; i < sizeof bad / sizeof bad[0]; i++) {
    memcpy(c, p, n);
    c[bad[i].at] = bad[i].v;
    uint16_t crc = tb_crc16(c, n - 2);
    c[n - 2] = (uint8_t)crc; c[n - 1] = (uint8_t)(crc >> 8);
    if (tb_strip_check(c, n)) { printf("FAIL: damage %u accepted\n", i); fails++; }
    checks++;
  }
  /* The selection mode bits (2 to 3) are accepted, with every right label: an overridden page passes the check. */
  for (unsigned m = 0; m < 4; m++) {
    memcpy(c, p, n);
    c[64 + 3] = (uint8_t)(TB_STATUS_TIME | m << 2);
    c[100 + 3] = (uint8_t)(TB_STATUS_BATTERY | m << 2);
    uint16_t crc = tb_crc16(c, n - 2);
    c[n - 2] = (uint8_t)crc; c[n - 1] = (uint8_t)(crc >> 8);
    CHECK(tb_strip_check(c, n) && tb_strip_side(c, -1, &pg) && TB_STATUS_MODE(pg.status) == m && TB_STATUS_LABEL(pg.status) == TB_STATUS_TIME);
  }
  /* A stored record of the same shape with another layout is read the same way. */
  memcpy(c, p, n);
  c[64] = TB_GRID_4X2;             /* Left 1 becomes 4x2: eight cells, rows 0..3, columns 0..1 */
  for (unsigned i = 0; i < 8; i++) c[68 + 4 * i + 1] = (uint8_t)((i / 2) << 4 | (i % 2));
  uint16_t crc = tb_crc16(c, n - 2);
  c[n - 2] = (uint8_t)crc; c[n - 1] = (uint8_t)(crc >> 8);
  CHECK(tb_strip_check(c, n) && tb_strip_side(c, -1, &pg) && pg.grid == TB_GRID_4X2);
}

/* The arrow heads for every page count, and the edge stop's fixed places. */
static void arrows(void)
{
  for (int nl = 0; nl <= 3; nl++)
    for (int nr = 0; nr <= 3; nr++) {
      int w0, w1, x0 = tb_pager_x(nl, nr, -nl, &w0), x1 = tb_pager_x(nl, nr, nr, &w1);
      CHECK(tb_chev_left_x(nl, nr) == x0 - 14 && tb_chev_right_x(nl, nr) == x1 + w1 - 4 + 10);   /* +10 from a dot */
      CHECK(tb_chev_left_x(nl, nr) + TB_CHEV_W < x0 && tb_chev_right_x(nl, nr) > x1 + w1);   /* clear of the marks */
      CHECK(tb_chev_left_x(nl, nr) >= TB_CORE_X0 && tb_chev_right_x(nl, nr) + TB_CHEV_W <= TB_CORE_X1);
    }
  CHECK(tb_chev_left_x(2, 3) == 220 && tb_chev_right_x(2, 3) == 312);   /* the six-page strip: marks 234 .. 302 */
  for (unsigned f = 0; f < 3; f++) CHECK(tb_frame_pager_y(f) - TB_CHEV_DY >= 12);   /* never into y 0..12 */
  CHECK(TB_CHEV_W == 6 && TB_CHEV_H == 10 && TB_EDGE_ARROW_W == 16 && TB_EDGE_ARROW_H == 32 && TB_ICON48 == 48);
  CHECK(TB_EDGE_ARROW_RX + TB_EDGE_ARROW_W == 520 && TB_EDGE_ARROW_LX == 20 && TB_EDGE_ARROW_Y + TB_EDGE_ARROW_H <= TB_GRID_Y_END);
  CHECK(TB_EDGE_SUN_X + TB_ICON48 < TB_EDGE_LABEL_X && TB_EDGE_SUN_Y + TB_ICON48 <= TB_GRID_Y_END);
  CHECK(tb_core_centre_x(288) == 126 && tb_core_centre_x(460) == 40);
  CHECK(TB_EDGE_ICON_X + TB_ICON48 / 2 == 270 && TB_EDGE_OPEN_NAME_Y + TB_TEXT_H <= TB_GRID_Y_END);
}

static bool inside(TBRect a, TBRect c) { return a.x >= c.x && a.y >= c.y && a.x + a.w <= c.x + c.w && a.y + a.h <= c.y + c.h; }
/* Every part of a tile lies inside its cell, on every grid and in every cell. */
static void tile_shapes(void)
{
  for (unsigned grid = 0; grid < TB_GRID_COUNT; grid++) {
    TBGridDef g;
    CHECK(tb_grid_def(grid, &g));
    for (unsigned row = 0; row < g.rows; row++)
      for (unsigned col = 0; col < g.cols; col++) {
        TBRect c;
        CHECK(tb_span(grid, row, col, 1, 1, &c));
        TBTileShape s = tb_tile_shape(c);
        CHECK(inside(s.icon, c) && inside(s.caret, c) && (!s.named || inside(s.name, c)));
        CHECK(!s.named || s.kind != TB_SHAPE_TILE || (s.icon.y + s.icon.h <= s.name.y && s.caret.y == s.name.y + 26));
      }
  }
  /* The 2x4 cell and Main's tiles (66 px in a slot of one row, 65 px two by two) have the same shape, so on Main the names
   * stand level with the text rows beside them; the 3x3 cell has its own. */
  static const int16_t same[] = {74, 66, 65};
  TBRect c = {40, 56, 106, 74};
  for (unsigned i = 0; i < sizeof same / sizeof same[0]; i++) {
    c.h = same[i];
    TBTileShape s = tb_tile_shape(c);
    CHECK(s.icon.y == 63 && s.name.y == 93 && s.caret.y == 119);
  }
  c.h = 56;
  TBTileShape s = tb_tile_shape(c);
  CHECK(s.icon.y == 57 && s.name.y == 82 && s.caret.y == 108);
}

int main(void)
{
  grids();
  tile_shapes();
  main_rows();
  chips();
  pager();
  strip();
  arrows();
  printf(fails ? "FAILED %d of %d checks\n" : "board_v2_layout_test: all %2$d checks passed\n", fails, checks);
  return fails != 0;
}
