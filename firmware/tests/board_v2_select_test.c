/* EMU-ONLY board system, stage 2 (src/board-emu-v2/tb_select.h and the stage 2 parts of tb_layout.h), host only: no device,
 * no stock bytes. Spec: BUILD-STAGE2.md section 11, items 1 (groups), 2 (the state machine, pure part), 5 (geometry), 6
 * (levels), 7 (the launch table's kinds; the package names against the stock table are tests/board_v2_launch_names_test.py)
 * and 8 (the probe's decision, pure part). The module-level parts (keys, the click hook, probe timers, back to the board,
 * brightness, leaks) are in tests/board_v2_test.c.
 *
 * Run from the repository root:
 *   cc -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined -g -I firmware/src \
 *      firmware/tests/board_v2_select_test.c -o <scratch>/board_v2_select_test && <scratch>/board_v2_select_test */
#include <stdio.h>
#include <string.h>
#include "board-emu-v2/tb_select.h"

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

static const uint8_t *strip;
static size_t strip_n;
static TBPage page(int pos) { TBPage pg; memset(&pg, 0, sizeof pg); CHECK(tb_strip_side(strip, pos, &pg)); return pg; }
/* The groups as a string: "0,4|1,5" (block indices, groups split by '|'). */
static const char *groups_text(const TBPage *pg, unsigned mode, TBGroups *g)
{
  static char out[128];
  size_t k = 0;
  tb_groups(pg, mode, g);
  out[0] = 0;
  for (unsigned i = 0; i < g->n; i++) {
    if (i) out[k++] = '|';
    for (unsigned j = g->start[i]; j < g->start[i + 1]; j++) k += (size_t)snprintf(out + k, sizeof out - k, j > g->start[i] ? ",%u" : "%u", g->block[j]);
  }
  out[k] = 0;
  return out;
}
static bool is(const char *got, const char *want) { if (strcmp(got, want)) printf("  groups \"%s\", want \"%s\"\n", got, want); return !strcmp(got, want); }

static void modes(void)
{
  TBPage pg;
  /* The built-in record: flags 0x0c = column, with the two exceptions. */
  CHECK(strip[TB_REC_FLAGS] == 0x0c);
  pg = page(-2); CHECK(tb_page_mode(0x0c, &pg) == TB_SEL_ITEM);     /* 2x2 */
  pg = page(-1); CHECK(tb_page_mode(0x0c, &pg) == TB_SEL_COLUMN);   /* 2x4 */
  pg = page(1);  CHECK(tb_page_mode(0x0c, &pg) == TB_SEL_COLUMN);   /* 1x2 */
  pg = page(2);  CHECK(tb_page_mode(0x0c, &pg) == TB_SEL_ROW);      /* 4x2 */
  pg = page(3);  CHECK(tb_page_mode(0x0c, &pg) == TB_SEL_COLUMN);   /* 4x4 */
  /* Without the exceptions bit the board's mode applies to every grid; mode 3 reads as column. */
  pg = page(-2); CHECK(tb_page_mode(0x08, &pg) == TB_SEL_COLUMN && tb_page_mode(0x01, &pg) == TB_SEL_ROW && tb_page_mode(0x02, &pg) == TB_SEL_ITEM && tb_page_mode(0x03, &pg) == TB_SEL_COLUMN);
  pg = page(2);  CHECK(tb_page_mode(0x00, &pg) == TB_SEL_COLUMN && tb_page_mode(0x06, &pg) == TB_SEL_ROW);
  /* A page's own bits win over the default and the exceptions. */
  pg = page(2); pg.status = TB_STATUS_NONE | (TB_SEL_COLUMN << 2); CHECK(tb_page_mode(0x0c, &pg) == TB_SEL_COLUMN);
  pg = page(-2); pg.status = TB_STATUS_TIME | (TB_SEL_ROW << 2); CHECK(tb_page_mode(0x0c, &pg) == TB_SEL_ROW && TB_STATUS_LABEL(pg.status) == TB_STATUS_TIME);
  pg = page(3); pg.status = TB_STATUS_TIME | (TB_SEL_ITEM << 2); CHECK(tb_page_mode(0x0c, &pg) == TB_SEL_ITEM);
}

static void groups(void)
{
  TBGroups g;
  TBPage pg;
  /* Each of the six pages in each mode (item 1). Main has no side page record. */
  CHECK(!tb_strip_side(strip, 0, &pg));
  pg = page(-2);   /* Left 2: Recorder Captions / To-do Music */
  CHECK(is(groups_text(&pg, TB_SEL_ITEM, &g), "0|1|2|3") && g.total == 4);
  CHECK(is(groups_text(&pg, TB_SEL_COLUMN, &g), "0,2|1,3"));
  CHECK(is(groups_text(&pg, TB_SEL_ROW, &g), "0,1|2,3"));
  pg = page(-1);   /* Left 1: 2x4 */
  CHECK(is(groups_text(&pg, TB_SEL_COLUMN, &g), "0,4|1,5|2,6|3,7") && g.n == 4 && g.total == 8);
  CHECK(is(groups_text(&pg, TB_SEL_ROW, &g), "0,1,2,3|4,5,6,7"));
  CHECK(is(groups_text(&pg, TB_SEL_ITEM, &g), "0|1|2|3|4|5|6|7"));
  pg = page(1);    /* Right 1: only the to-do list is selectable */
  CHECK(is(groups_text(&pg, TB_SEL_COLUMN, &g), "0") && g.total == 1);
  CHECK(is(groups_text(&pg, TB_SEL_ROW, &g), "0") && is(groups_text(&pg, TB_SEL_ITEM, &g), "0"));
  pg = page(2);    /* Right 2: 4x2 */
  CHECK(is(groups_text(&pg, TB_SEL_ROW, &g), "0,1|2,3|4,5|6,7"));
  CHECK(is(groups_text(&pg, TB_SEL_COLUMN, &g), "0,2,4,6|1,3,5,7"));
  CHECK(is(groups_text(&pg, TB_SEL_ITEM, &g), "0|1|2|3|4|5|6|7"));
  pg = page(3);    /* Right 3: 4x4, row 3 empty */
  CHECK(is(groups_text(&pg, TB_SEL_COLUMN, &g), "0,4,8|1,5,9|2,6,10|3,7,11") && g.total == 12);
  CHECK(is(groups_text(&pg, TB_SEL_ROW, &g), "0,1,2,3|4,5,6,7|8,9,10,11"));
  CHECK(is(groups_text(&pg, TB_SEL_ITEM, &g), "0|1|2|3|4|5|6|7|8|9|10|11"));
  /* Hand-made pages: a block spanning two rows belongs to its top-left cell's column and row; an empty column and a column
   * holding only a schedule list make no group; record order does not matter (blocks listed out of reading order). */
  static const uint8_t span[] = {
    TB_BLK_SHORTCUT, 0x12, 0x11, TB_APP_MUSIC,       /* block 0: row 1, col 2 */
    TB_BLK_SHORTCUT, 0x00, 0x21, TB_APP_RECORDER,    /* block 1: rows 0-1, col 0 */
    TB_BLK_SCHED_LIST, 0x03, 0x21, 0,                /* block 2: col 3, not selectable */
    TB_BLK_SHORTCUT, 0x01, 0x11, TB_APP_FOCUS,       /* block 3: row 0, col 1 */
    TB_BLK_SHORTCUT, 0x11, 0x11, TB_APP_NONE,        /* block 4: a tile with no app: not selectable */
  };
  TBPage h = {TB_GRID_2X4, 5, TB_TITLE_NONE, TB_STATUS_NONE, span};
  CHECK(is(groups_text(&h, TB_SEL_COLUMN, &g), "1|3|0") && g.total == 3);
  CHECK(is(groups_text(&h, TB_SEL_ROW, &g), "1,3|0"));
  CHECK(is(groups_text(&h, TB_SEL_ITEM, &g), "1|3|0"));
  /* One group: two tiles in one column. One selectable block. None. */
  static const uint8_t one_group[] = {TB_BLK_SHORTCUT, 0x01, 0x11, TB_APP_FOCUS, TB_BLK_SHORTCUT, 0x11, 0x11, TB_APP_MUSIC};
  TBPage og = {TB_GRID_2X4, 2, 0, 0, one_group};
  CHECK(is(groups_text(&og, TB_SEL_COLUMN, &g), "0,1") && g.n == 1 && g.total == 2);
  static const uint8_t none[] = {TB_BLK_SCHED_LIST, 0x00, 0x12, 0};
  TBPage nn = {TB_GRID_1X2, 1, 0, 0, none};
  CHECK(is(groups_text(&nn, TB_SEL_COLUMN, &g), "") && g.n == 0 && g.total == 0);
  /* Selectable: shortcut tiles with an app and the to-do list; nothing else. */
  for (unsigned k = 0; k < TB_BLK_KINDS; k++) {
    TBBlock b = {(uint8_t)k, 0, 0, 1, 1, TB_APP_MUSIC};
    CHECK(tb_selectable(&b) == (k == TB_BLK_SHORTCUT || k == TB_BLK_TODO_LIST));
  }
  TBBlock bad = {TB_BLK_SHORTCUT, 0, 0, 1, 1, TB_APPS};
  CHECK(!tb_selectable(&bad));
}

/* One key through the state machine: the action, and the state after. */
static bool step(TBSel *s, const TBGroups *g, bool main, unsigned key, unsigned act, unsigned level, unsigned group, unsigned item, int block)
{
  TBDo d = tb_sel_key(s, g, main, key);
  bool ok = d.act == act && s->level == level && (level == TB_LV_PAGE || s->group == group) && (level != TB_LV_ITEM || s->item == item) &&
            (block < 0 || d.block == block);
  if (!ok) printf("  key %#x: act %u level %u group %u item %u block %u\n", key, d.act, s->level, s->group, s->item, d.block);
  return ok;
}
static void machine(void)
{
  TBGroups g, empty = {0};
  TBSel s = {0};
  TBPage pg;
  /* Main: the wheel steps pages, the click is stock's (the app list), the hold is consumed and does nothing. */
  CHECK(step(&s, &empty, true, TB_KEY_NEXT, TB_DO_PAGE, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &empty, true, TB_KEY_PREV, TB_DO_PAGE, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &empty, true, TB_KEY_CLICK, TB_DO_STOCK, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &empty, true, TB_KEY_HOLD, TB_DO_NOTHING, TB_LV_PAGE, 0, 0, -1));
  /* Left 1, by column (4 groups of 2). */
  pg = page(-1); tb_groups(&pg, TB_SEL_COLUMN, &g);
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_PAGE, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_PREV, TB_DO_PAGE, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_HOLD, TB_DO_MAIN, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_GROUP, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_PREV, TB_DO_REDRAW, TB_LV_PAGE, 0, 0, -1));      /* before the first: PAGE */
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_GROUP, 0, 0, -1));
  for (unsigned i = 1; i < 4; i++) CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, i, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_PAGE, 0, 0, -1));      /* past the last: PAGE, same page */
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_GROUP, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_HOLD, TB_DO_REDRAW, TB_LV_PAGE, 0, 0, -1));      /* hold at GROUP: PAGE */
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_GROUP, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, 1, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_ITEM, 1, 0, -1));      /* enters at the first item */
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_ITEM, 1, 1, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_ITEM, 1, 1, 5));         /* Navigate (block 5); state kept */
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, 1, 0, -1));     /* past the last item: back one level */
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_ITEM, 1, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_PREV, TB_DO_REDRAW, TB_LV_GROUP, 1, 0, -1));     /* before the first item: back */
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_ITEM, 1, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_ITEM, 1, 0, 1));         /* Captions (block 1) */
  CHECK(step(&s, &g, false, TB_KEY_HOLD, TB_DO_REDRAW, TB_LV_GROUP, 1, 0, -1));     /* hold at ITEM: GROUP */
  /* Longer holds, the release, the double press and the rest are stock's at every level. */
  static const unsigned other[] = {TB_KEY_HOLD3, TB_KEY_HOLD5, TB_KEY_HOLD8, TB_KEY_RELEASE, TB_KEY_DOUBLE, 0x46, 0x42, 0x47, 0x48};
  for (unsigned i = 0; i < sizeof other / sizeof other[0]; i++) {
    TBSel a = {TB_LV_PAGE, 0, 0}, b = {TB_LV_GROUP, 2, 0}, c = {TB_LV_ITEM, 3, 1};
    CHECK(tb_sel_key(&a, &g, false, other[i]).act == TB_DO_STOCK && a.level == TB_LV_PAGE);
    CHECK(tb_sel_key(&b, &g, false, other[i]).act == TB_DO_STOCK && b.level == TB_LV_GROUP && b.group == 2);
    CHECK(tb_sel_key(&c, &g, false, other[i]).act == TB_DO_STOCK && c.level == TB_LV_ITEM && c.item == 1);
    TBSel m = {0};
    CHECK(tb_sel_key(&m, &empty, true, other[i]).act == TB_DO_STOCK);
  }
  /* Left 2, by item: every group is one item; a click on a group of one opens it (still GROUP(0) first). */
  pg = page(-2); tb_groups(&pg, TB_SEL_ITEM, &g);
  s = (TBSel){0};
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_GROUP, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, 1, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, 2, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_GROUP, 2, 0, 2));        /* To-do */
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, 3, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_PAGE, 0, 0, -1));
  /* Right 1: one selectable block opens on the first click (N3), never selected. */
  pg = page(1); tb_groups(&pg, TB_SEL_COLUMN, &g);
  s = (TBSel){0};
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_PAGE, 0, 0, 0));
  CHECK(step(&s, &g, false, TB_KEY_HOLD, TB_DO_MAIN, TB_LV_PAGE, 0, 0, -1));
  /* Right 2, by row; Right 3, by column with three items. */
  pg = page(2); tb_groups(&pg, TB_SEL_ROW, &g);
  s = (TBSel){0};
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_GROUP, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, 1, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_ITEM, 1, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_ITEM, 1, 1, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_ITEM, 1, 1, 3));         /* Prompter */
  pg = page(3); tb_groups(&pg, TB_SEL_COLUMN, &g);
  s = (TBSel){0};
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_GROUP, 0, 0, -1));
  for (unsigned i = 1; i < 4; i++) CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, i, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_ITEM, 3, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_ITEM, 3, 1, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_ITEM, 3, 2, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_ITEM, 3, 2, 11));        /* Apps (the stock app list) */
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, 3, 0, -1));
  /* A page with one group: the first click selects its first item; back from ITEM is PAGE. */
  static const uint8_t one_group[] = {TB_BLK_SHORTCUT, 0x01, 0x11, TB_APP_FOCUS, TB_BLK_SHORTCUT, 0x11, 0x11, TB_APP_MUSIC};
  TBPage og = {TB_GRID_2X4, 2, 0, 0, one_group};
  tb_groups(&og, TB_SEL_COLUMN, &g);
  s = (TBSel){0};
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_ITEM, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_HOLD, TB_DO_REDRAW, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_ITEM, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_ITEM, 0, 1, -1));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_ITEM, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_PREV, TB_DO_REDRAW, TB_LV_PAGE, 0, 0, -1));
  /* A page with none: a click is consumed and does nothing. */
  static const uint8_t none[] = {TB_BLK_SCHED_LIST, 0x00, 0x12, 0};
  TBPage nn = {TB_GRID_1X2, 1, 0, 0, none};
  tb_groups(&nn, TB_SEL_COLUMN, &g);
  s = (TBSel){0};
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_NOTHING, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_HOLD, TB_DO_MAIN, TB_LV_PAGE, 0, 0, -1));
  /* A data update that removes the selected group or item: the state is no longer valid and reads as PAGE. */
  pg = page(-1); tb_groups(&pg, TB_SEL_COLUMN, &g);
  s = (TBSel){TB_LV_ITEM, 1, 1};
  CHECK(tb_sel_valid(&s, &g));
  tb_groups(&og, TB_SEL_COLUMN, &g);   /* now one group */
  CHECK(!tb_sel_valid(&s, &g));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_PAGE, TB_LV_PAGE, 0, 0, -1));
  s = (TBSel){TB_LV_ITEM, 0, 2}; CHECK(!tb_sel_valid(&s, &g));
  s = (TBSel){TB_LV_GROUP, 0, 9}; CHECK(tb_sel_valid(&s, &g));
  s = (TBSel){3, 0, 0}; CHECK(!tb_sel_valid(&s, &g));
  /* The highlight drop: after select_ms (5 s) without a key, GROUP and ITEM become PAGE; 0 = never; PAGE stays. */
  s = (TBSel){TB_LV_GROUP, 2, 0}; CHECK(!tb_sel_timeout(&s, 4999, 5000) && s.level == TB_LV_GROUP);
  CHECK(tb_sel_timeout(&s, 5000, 5000) && s.level == TB_LV_PAGE && s.group == 0);
  s = (TBSel){TB_LV_ITEM, 2, 1}; CHECK(tb_sel_timeout(&s, 6000, 5000) && s.level == TB_LV_PAGE);
  s = (TBSel){TB_LV_ITEM, 2, 1}; CHECK(!tb_sel_timeout(&s, 600000, 0) && s.level == TB_LV_ITEM);
  s = (TBSel){0}; CHECK(!tb_sel_timeout(&s, 600000, 5000));
  /* Across the 32-bit wrap: a key at 0xfffffff0, now 10 -> 26 ms; now 5010 -> 5026 ms. */
  s = (TBSel){TB_LV_GROUP, 1, 0}; CHECK(!tb_sel_timeout(&s, (uint32_t)(10u - 0xfffffff0u), 5000) && s.level == TB_LV_GROUP);
  CHECK(tb_sel_timeout(&s, (uint32_t)(5010u - 0xfffffff0u), 5000) && s.level == TB_LV_PAGE);
}

static bool rect(TBRect r, int x, int y, int w, int h)
{
  if (r.x != x || r.y != y || r.w != w || r.h != h) printf("  rect (%d, %d, %d, %d), want (%d, %d, %d, %d)\n", r.x, r.y, r.w, r.h, x, y, w, h);
  return r.x == x && r.y == y && r.w == w && r.h == h;
}
static void geometry(void)
{
  TBRect r;
  int cw, ch, y0;
  /* design/metrics.json "grids" (w, h, grid top): 2x2 [224, 74, 56], 4x2 [224, 40, 28], 4x4 [106, 36, 44]; and the cells of
   * section 6: 2x2 x = 40 + 236 c, y = 56 + 82 r; 4x2 x = 40 + 236 c, y = 28 + 48 r; 4x4 x = 40 + 118 c, y = 44 + 44 r. */
  CHECK(tb_cell_size(TB_GRID_2X2, &cw, &ch, &y0) && cw == 224 && ch == 74 && y0 == 56);
  CHECK(tb_cell_size(TB_GRID_4X2, &cw, &ch, &y0) && cw == 224 && ch == 40 && y0 == 28);
  CHECK(tb_cell_size(TB_GRID_4X4, &cw, &ch, &y0) && cw == 106 && ch == 36 && y0 == 44);
  for (unsigned rr = 0; rr < 2; rr++) for (unsigned c = 0; c < 2; c++) CHECK(tb_span(TB_GRID_2X2, rr, c, 1, 1, &r) && rect(r, 40 + 236 * (int)c, 56 + 82 * (int)rr, 224, 74));
  for (unsigned rr = 0; rr < 4; rr++) for (unsigned c = 0; c < 2; c++) CHECK(tb_span(TB_GRID_4X2, rr, c, 1, 1, &r) && rect(r, 40 + 236 * (int)c, 28 + 48 * (int)rr, 224, 40));
  for (unsigned rr = 0; rr < 4; rr++) for (unsigned c = 0; c < 4; c++) CHECK(tb_span(TB_GRID_4X4, rr, c, 1, 1, &r) && rect(r, 40 + 118 * (int)c, 44 + 44 * (int)rr, 106, 36));
  /* The frames: pager y and left/right label y. */
  CHECK(tb_frame_pager_y(TB_FRAME_STATUS) == 30 && tb_frame_pager_y(TB_FRAME_FULL) == 16 && tb_frame_pager_y(TB_FRAME_NAME) == 26);
  CHECK(tb_frame_label_y(TB_FRAME_STATUS) == 18 && tb_frame_label_y(TB_FRAME_FULL) == -1 && tb_frame_label_y(TB_FRAME_NAME) == 14);
  TBGridDef gd;
  CHECK(tb_grid_def(TB_GRID_4X2, &gd) && gd.frame == TB_FRAME_FULL && tb_grid_def(TB_GRID_4X4, &gd) && gd.frame == TB_FRAME_NAME &&
        tb_grid_def(TB_GRID_2X2, &gd) && gd.frame == TB_FRAME_STATUS);
  /* The three tile shapes (section 6 table). */
  TBTileShape s = tb_tile_shape((TBRect){158, 56, 106, 74});   /* 2x4, column 1 */
  CHECK(s.kind == TB_SHAPE_TILE && s.named && s.centred && rect(s.icon, 199, 63, 24, 24) && rect(s.name, 158, 93, 106, 28) && rect(s.caret, 199, 119, 24, 3));
  s = tb_tile_shape((TBRect){276, 138, 224, 74});               /* 2x2, row 1 col 1: iy = 138 + 23 */
  CHECK(s.kind == TB_SHAPE_WIDE && s.named && !s.centred && rect(s.icon, 276, 163, 24, 24) && rect(s.name, 310, 161, 190, 28) && rect(s.caret, 310, 187, 24, 3));
  s = tb_tile_shape((TBRect){40, 76, 224, 40});                 /* 4x2, row 1: iy = 76 + 6 */
  CHECK(s.kind == TB_SHAPE_WIDE && rect(s.icon, 40, 84, 24, 24) && rect(s.name, 74, 82, 190, 28) && rect(s.caret, 74, 108, 24, 3));
  s = tb_tile_shape((TBRect){276, 88, 106, 36});                /* 4x4, row 1 col 2 */
  CHECK(s.kind == TB_SHAPE_ICON && !s.named && rect(s.icon, 317, 91, 24, 24) && rect(s.caret, 317, 118, 24, 3));
  /* Group marks: a column's bar 6 px above its top cell, centred; a row's bar at x 30, centred on the row. */
  CHECK(rect(tb_column_bar((TBRect){158, 56, 106, 74}), 199, 50, 24, 3));
  CHECK(rect(tb_column_bar((TBRect){276, 44, 106, 36}), 317, 38, 24, 3));
  CHECK(rect(tb_row_bar((TBRect){40, 76, 224, 40}), 30, 84, 3, 24));
  CHECK(rect(tb_row_bar((TBRect){40, 138, 106, 74}), 30, 163, 3, 24));
  /* The pager of the six-page strip (2 left, 3 right), centred on x 270: 234, 246, 258 (bar), 278, 290, 302. */
  int w;
  CHECK(tb_pager_x(2, 3, -2, &w) == 234 && w == 4 && tb_pager_x(2, 3, -1, &w) == 246 && tb_pager_x(2, 3, 0, &w) == 258 && w == 12);
  CHECK(tb_pager_x(2, 3, 1, &w) == 278 && tb_pager_x(2, 3, 2, &w) == 290 && tb_pager_x(2, 3, 3, &w) == 302 && w == 4);
}

static void levels(void)
{
  static const char zh_rec[] = "\xe5\xbd\x95\xe9\x9f\xb3";   /* 录音 */
  /* Latin: rest icon mid / name high; dim mid / mid; group high / high; item full / full. */
  CHECK(tb_icon_level(TB_ST_REST) == TB_LVL_MID && tb_name_level(TB_ST_REST, "Recorder") == TB_LVL_HIGH);
  CHECK(tb_icon_level(TB_ST_DIM) == TB_LVL_MID && tb_name_level(TB_ST_DIM, "Recorder") == TB_LVL_MID);
  CHECK(tb_icon_level(TB_ST_GROUP) == TB_LVL_HIGH && tb_name_level(TB_ST_GROUP, "Recorder") == TB_LVL_HIGH);
  CHECK(tb_icon_level(TB_ST_ITEM) == TB_LVL_FULL && tb_name_level(TB_ST_ITEM, "Recorder") == TB_LVL_FULL);
  /* Hanzi: never full; the item's name tops out at high (its icon stays full). */
  CHECK(tb_name_level(TB_ST_REST, zh_rec) == TB_LVL_HIGH && tb_name_level(TB_ST_DIM, zh_rec) == TB_LVL_MID);
  CHECK(tb_name_level(TB_ST_GROUP, zh_rec) == TB_LVL_HIGH && tb_name_level(TB_ST_ITEM, zh_rec) == TB_LVL_HIGH);
  CHECK(tb_name_level(TB_ST_ITEM, "Did not open") == TB_LVL_FULL && tb_name_level(TB_ST_ITEM, "a\xe4\xb8\xad") == TB_LVL_HIGH);
  CHECK(!tb_has_hanzi("\xee\x80\x80") && !tb_has_hanzi("My apps") && !tb_has_hanzi("") && !tb_has_hanzi(NULL) && tb_has_hanzi(zh_rec));
  CHECK(tb_is_hanzi(0x4e00) && tb_is_hanzi(0x9fff) && tb_is_hanzi(0x3400) && !tb_is_hanzi(0x3001) && !tb_is_hanzi(0xe000) && !tb_is_hanzi('A'));
  /* States of the blocks of Left 1 (by column) under each selection. */
  TBGroups g;
  TBPage pg = page(-1);
  tb_groups(&pg, TB_SEL_COLUMN, &g);
  TBSel s = {TB_LV_PAGE, 0, 0};
  for (unsigned b = 0; b < 8; b++) CHECK(tb_block_state(&s, &g, b) == TB_ST_REST);
  CHECK(tb_block_state(&s, NULL, 0) == TB_ST_REST);
  s = (TBSel){TB_LV_GROUP, 1, 0};
  for (unsigned b = 0; b < 8; b++) CHECK(tb_block_state(&s, &g, b) == (b == 1 || b == 5 ? TB_ST_GROUP : TB_ST_DIM));
  CHECK(tb_sel_group_mark(&s, &g) && tb_sel_item_pos(&s, &g) < 0);
  s = (TBSel){TB_LV_ITEM, 1, 1};
  for (unsigned b = 0; b < 8; b++) CHECK(tb_block_state(&s, &g, b) == (b == 5 ? TB_ST_ITEM : b == 1 ? TB_ST_GROUP : TB_ST_DIM));
  CHECK(!tb_sel_group_mark(&s, &g) && g.block[tb_sel_item_pos(&s, &g)] == 5);
  /* A selected group of one (by item) is drawn as its item: full, the caret, no bar. */
  pg = page(-2);
  tb_groups(&pg, TB_SEL_ITEM, &g);
  s = (TBSel){TB_LV_GROUP, 2, 0};
  for (unsigned b = 0; b < 4; b++) CHECK(tb_block_state(&s, &g, b) == (b == 2 ? TB_ST_ITEM : TB_ST_DIM));
  CHECK(!tb_sel_group_mark(&s, &g) && g.block[tb_sel_item_pos(&s, &g)] == 2);
}

static void launch_table(void)
{
  /* Every app id maps to its kind; the stock entries to their package names; the focus mode entry is never opened. */
  static const struct { unsigned app, kind; const char *pkg; } want[] = {
    {TB_APP_NONE, TB_OPEN_NONE, NULL},
    {TB_APP_RECORDER, TB_OPEN_STOCK, "com.rayneo.liteos.recorder"},
    {TB_APP_CAPTIONS, TB_OPEN_STOCK, "com.rayneo.liteos.aiSubtitle"},
    {TB_APP_ASSIST, TB_OPEN_STOCK, "com.rayneo.liteos.conversationAssist"},
    {TB_APP_PROMPTER, TB_OPEN_STOCK, "com.rayneo.liteos.prompter"},
    {TB_APP_FOCUS, TB_OPEN_TURBO, NULL},
    {TB_APP_NAVIGATE, TB_OPEN_TURBO, NULL},
    {TB_APP_MUSIC, TB_OPEN_TURBO, NULL},
    {TB_APP_CAMERA, TB_OPEN_TURBO, NULL},
    {TB_APP_TODO, TB_OPEN_STOCK, "com.rayneo.liteos.todo"},
    {TB_APP_MEMORY, TB_OPEN_STOCK, "com.rayneo.liteos.ai_memory"},
    {TB_APP_MAPS, TB_OPEN_STOCK, "com.rayneo.liteos.navigation"},
    {TB_APP_MYAPPS, TB_OPEN_TURBO, NULL},
    {TB_APP_LIST, TB_OPEN_LIST, NULL},
  };
  CHECK(sizeof want / sizeof want[0] == TB_APPS);
  unsigned stock = 0;
  for (unsigned i = 0; i < sizeof want / sizeof want[0]; i++) {
    const char *p = tb_open_package(want[i].app);
    CHECK(tb_open_kind(want[i].app) == want[i].kind);
    CHECK(want[i].pkg ? p && !strcmp(p, want[i].pkg) : p == NULL);
    if (p) { stock++; CHECK(!strstr(p, "focusmode")); }
  }
  CHECK(stock == 7 && tb_open_kind(TB_APPS) == TB_OPEN_NONE && tb_open_kind(200) == TB_OPEN_NONE);
  /* Block -> app: a tile's own app, the to-do list opens To-do, everything else nothing. */
  TBBlock b = {TB_BLK_TODO_LIST, 0, 0, 1, 1, 0}; CHECK(tb_block_app(&b) == TB_APP_TODO);
  b.type = TB_BLK_SCHED_LIST; CHECK(tb_block_app(&b) == TB_APP_NONE);
  b.type = TB_BLK_SHORTCUT; b.arg = TB_APP_LIST; CHECK(tb_block_app(&b) == TB_APP_LIST);
}

/* Review fix 1: back to the board only for a hold that closed the page. */
static void hold_closed(void)
{
  for (unsigned b = 0; b < 4; b++) {
    bool before = b & 1, after = b & 2;
    CHECK(tb_hold_closed(TB_HOLD_CAMERA, before, after) == (before && !after));   /* camera: wake or countdown cancel keep it */
    CHECK(tb_hold_closed(TB_HOLD_APPS, before, after) == (before && !after));     /* My apps: a sub-page going back keeps it */
    CHECK(tb_hold_closed(TB_HOLD_FOCUS, before, after) && tb_hold_closed(TB_HOLD_MUSIC, before, after) &&
          tb_hold_closed(TB_HOLD_NAV, before, after));                            /* these always close on a hold */
    CHECK(!tb_hold_closed(TB_HOLD_NONE, before, after) && !tb_hold_closed(99, before, after));
  }
}

static void probe(void)
{
  /* Opened (the launcher is no longer on top) at any time; still on top before 1.5 s: wait; at 1.5 s in board state: refused;
   * at 1.5 s out of board state: gone (no message). */
  CHECK(tb_probe_step(0, false, true) == TB_PROBE_OPENED && tb_probe_step(250, false, false) == TB_PROBE_OPENED);
  CHECK(tb_probe_step(1499, false, true) == TB_PROBE_OPENED && tb_probe_step(5000, false, true) == TB_PROBE_OPENED);
  CHECK(tb_probe_step(0, true, true) == TB_PROBE_WAIT && tb_probe_step(1499, true, true) == TB_PROBE_WAIT && tb_probe_step(1499, true, false) == TB_PROBE_WAIT);
  CHECK(tb_probe_step(1500, true, true) == TB_PROBE_REFUSED && tb_probe_step(1750, true, true) == TB_PROBE_REFUSED);
  CHECK(tb_probe_step(1500, true, false) == TB_PROBE_GONE);
  CHECK(TB_PROBE_MS == 250 && TB_PROBE_GIVE_UP_MS == 1500 && TB_MSG_MS == 2000);
}

int main(void)
{
  strip = tb_strip_default(&strip_n);
  CHECK(tb_strip_check(strip, strip_n));
  modes();
  groups();
  machine();
  geometry();
  levels();
  launch_table();
  probe();
  hold_closed();
  printf(fails ? "FAILED %d of %d checks\n" : "board_v2_select_test: all %2$d checks passed\n", fails, checks);
  return fails != 0;
}
