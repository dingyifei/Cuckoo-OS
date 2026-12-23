/* The board: selection (src/board-emu-v2/tb_select.h and its parts of tb_layout.h), host only: no device,
 * no stock bytes. It checks the groups, the state machine's pure part, the geometry, the
 * levels, the launch table's kinds (the package names against the stock table are tests/board_v2_launch_names_test.py)
 * and the pure part of the probe's decision. The module-level parts (keys, the click hook, probe timers, back to the board,
 * brightness, leaks) are in tests/board_v2_test.c.
 *
 * Run from the repository root:
 *   cc -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined -g -I firmware/src \
 *      firmware/tests/board_v2_select_test.c -o <scratch>/board_v2_select_test && <scratch>/board_v2_select_test */
#include <stdio.h>
#include <string.h>
#include "board-emu-v2/tb_select.h"
#include "board-emu-v2/tb_check.h"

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
  /* Without the exceptions bit the board's mode applies to every grid. With TB_MODE_ONE_ENCODING the header
   * reads as a page does, 1 column, 2 row, 3 item, 0 the default (column). */
#if TB_MODE_ONE_ENCODING
  pg = page(-2); CHECK(tb_page_mode(0x08, &pg) == TB_SEL_COLUMN && tb_page_mode(0x01, &pg) == TB_SEL_COLUMN && tb_page_mode(0x02, &pg) == TB_SEL_ROW && tb_page_mode(0x03, &pg) == TB_SEL_ITEM);
  pg = page(2);  CHECK(tb_page_mode(0x00, &pg) == TB_SEL_COLUMN && tb_page_mode(0x06, &pg) == TB_SEL_ROW && tb_page_mode(0x07, &pg) == TB_SEL_ROW);
  pg = page(3);  CHECK(tb_page_mode(0x04, &pg) == TB_SEL_COLUMN && tb_page_mode(0x05, &pg) == TB_SEL_COLUMN && tb_page_mode(0x06, &pg) == TB_SEL_ROW && tb_page_mode(0x07, &pg) == TB_SEL_ITEM);
  /* the same values in a page's bits read the same (0 the default): one encoding */
  for (unsigned m = 1; m <= 3; m++) { pg = page(3); pg.status = (uint8_t)(TB_STATUS_TIME | m << 2); CHECK(tb_page_mode(0x00, &pg) == m && tb_page_mode((uint8_t)m, &pg) == m); }
  pg = page(-2); pg.status = TB_STATUS_TIME; CHECK(tb_page_mode(0x07, &pg) == TB_SEL_ITEM && tb_page_mode(0x06, &pg) == TB_SEL_ITEM);   /* 2x2 exception */
#else
  pg = page(-2); CHECK(tb_page_mode(0x08, &pg) == TB_SEL_COLUMN && tb_page_mode(0x01, &pg) == TB_SEL_ROW && tb_page_mode(0x02, &pg) == TB_SEL_ITEM && tb_page_mode(0x03, &pg) == TB_SEL_COLUMN);
  pg = page(2);  CHECK(tb_page_mode(0x00, &pg) == TB_SEL_COLUMN && tb_page_mode(0x06, &pg) == TB_SEL_ROW);
#endif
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
  pg = page(1);    /* Right 1: the to-do list and the schedule list are both selectable */
  CHECK(is(groups_text(&pg, TB_SEL_COLUMN, &g), "0|1") && g.total == 2);
  CHECK(is(groups_text(&pg, TB_SEL_ROW, &g), "0,1") && is(groups_text(&pg, TB_SEL_ITEM, &g), "0|1"));
  pg = page(2);    /* Right 2: 4x2 */
  CHECK(is(groups_text(&pg, TB_SEL_ROW, &g), "0,1|2,3|4,5|6,7"));
  CHECK(is(groups_text(&pg, TB_SEL_COLUMN, &g), "0,2,4,6|1,3,5,7"));
  CHECK(is(groups_text(&pg, TB_SEL_ITEM, &g), "0|1|2|3|4|5|6|7"));
  pg = page(3);    /* Right 3: 4x4; row 3: My apps (12), an empty cell, Dimmer (13), Brighter (14) */
  CHECK(is(groups_text(&pg, TB_SEL_COLUMN, &g), "0,4,8,12|1,5,9|2,6,10,13|3,7,11,14") && g.total == 15);
  CHECK(is(groups_text(&pg, TB_SEL_ROW, &g), "0,1,2,3|4,5,6,7|8,9,10,11|12,13,14"));
  CHECK(is(groups_text(&pg, TB_SEL_ITEM, &g), "0|1|2|3|4|5|6|7|8|9|10|11|12|13|14"));
  /* Hand-made pages: a block spanning two rows belongs to its top-left cell's column and row; an empty column and a column
   * holding only a schedule list make no group; record order does not matter (blocks listed out of reading order). */
  static const uint8_t span[] = {
    TB_BLK_SHORTCUT, 0x12, 0x11, TB_APP_MUSIC,       /* block 0: row 1, col 2 */
    TB_BLK_SHORTCUT, 0x00, 0x21, TB_APP_RECORDER,    /* block 1: rows 0-1, col 0 */
    TB_BLK_DATE, 0x03, 0x21, 0,                      /* block 2: col 3, not selectable (a date; a schedule list is) */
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
  static const uint8_t none[] = {TB_BLK_DATE, 0x00, 0x12, 0};   /* a date block (a lone schedule list is selectable) */
  TBPage nn = {TB_GRID_1X2, 1, 0, 0, none};
  CHECK(is(groups_text(&nn, TB_SEL_COLUMN, &g), "") && g.n == 0 && g.total == 0);
  /* Selectable (with the loop's arg TB_APP_MUSIC): shortcut, to-do list, top to-do, schedule list and next event; a
   * quick action only with arg 1 or 2, as built. */
  for (unsigned k = 0; k < TB_BLK_KINDS; k++) {
    TBBlock b = {(uint8_t)k, 0, 0, 1, 1, TB_APP_MUSIC};
    CHECK(tb_selectable(&b) == (k == TB_BLK_SHORTCUT || k == TB_BLK_TODO_LIST || k == TB_BLK_TODO1 || k == TB_BLK_SCHED_LIST || k == TB_BLK_EVENT));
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
  /* Right 1: two groups of one; the first click selects the to-do list, the second opens it. */
  pg = page(1); tb_groups(&pg, TB_SEL_COLUMN, &g);
  s = (TBSel){0};
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_REDRAW, TB_LV_GROUP, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_GROUP, 0, 0, 0));
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_GROUP, 1, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_GROUP, 1, 0, 1));          /* the schedule list */
  CHECK(step(&s, &g, false, TB_KEY_HOLD, TB_DO_REDRAW, TB_LV_PAGE, 0, 0, -1));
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
  /* the column's fourth item is Brighter (block 14), a quick action */
  CHECK(step(&s, &g, false, TB_KEY_NEXT, TB_DO_REDRAW, TB_LV_ITEM, 3, 3, -1));
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_ITEM, 3, 3, 14));        /* Brighter: the selection stays */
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
  static const uint8_t none[] = {TB_BLK_DATE, 0x00, 0x12, 0};   /* a date block */
  TBPage nn = {TB_GRID_1X2, 1, 0, 0, none};
  tb_groups(&nn, TB_SEL_COLUMN, &g);
  s = (TBSel){0};
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_NOTHING, TB_LV_PAGE, 0, 0, -1));
  CHECK(step(&s, &g, false, TB_KEY_HOLD, TB_DO_MAIN, TB_LV_PAGE, 0, 0, -1));
  /* A lone schedule list opens on the first click. */
  static const uint8_t lone[] = {TB_BLK_SCHED_LIST, 0x00, 0x12, 0};
  TBPage ln = {TB_GRID_1X2, 1, 0, 0, lone};
  tb_groups(&ln, TB_SEL_COLUMN, &g);
  s = (TBSel){0};
  CHECK(step(&s, &g, false, TB_KEY_CLICK, TB_DO_OPEN, TB_LV_PAGE, 0, 0, 0));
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
}

/* A hand-made Main, by column: two groups of two, and the last stop after them. */
static bool main_step(TBSel *s, uint8_t *stop, const TBGroups *g, unsigned key, unsigned act, unsigned stopped, unsigned level, unsigned group, unsigned item, int block)
{
  TBDo d = tb_main_key(s, stop, g, key);
  bool ok = d.act == act && *stop == stopped && s->level == level && s->group == group && s->item == item && (block < 0 || d.block == block);
  if (!ok) printf("  Main, key %#x: act %u stop %u level %u group %u item %u block %u\n", key, d.act, *stop, s->level, s->group, s->item, d.block);
  return ok;
}
static void main_items(void)
{
  static const uint8_t four[] = {TB_BLK_SHORTCUT, 0x00, 0x11, TB_APP_FOCUS, TB_BLK_SHORTCUT, 0x10, 0x11, TB_APP_MUSIC,
                                 TB_BLK_SHORTCUT, 0x01, 0x11, TB_APP_CAPTIONS, TB_BLK_SHORTCUT, 0x11, 0x11, TB_APP_NAVIGATE};
  TBPage p = {TB_GRID_2X4, 4, 0, 0, four};
  TBGroups g;
  TBSel s = {0};
  uint8_t stop = 0;
  tb_groups(&p, TB_SEL_COLUMN, &g);
  CHECK(g.n == 2 && g.total == 4);
  CHECK(main_step(&s, &stop, &g, TB_KEY_CLICK, TB_DO_REDRAW, 0, TB_LV_GROUP, 0, 0, -1));
  CHECK(main_step(&s, &stop, &g, TB_KEY_CLICK, TB_DO_REDRAW, 0, TB_LV_ITEM, 0, 0, -1));
  CHECK(main_step(&s, &stop, &g, TB_KEY_NEXT, TB_DO_REDRAW, 0, TB_LV_ITEM, 0, 1, -1));
  CHECK(main_step(&s, &stop, &g, TB_KEY_CLICK, TB_DO_OPEN, 0, TB_LV_ITEM, 0, 1, 1));
  CHECK(main_step(&s, &stop, &g, TB_KEY_NEXT, TB_DO_REDRAW, 0, TB_LV_GROUP, 0, 0, -1));   /* past the last item: its group, not the next group's block */
  CHECK(main_step(&s, &stop, &g, TB_KEY_CLICK, TB_DO_REDRAW, 0, TB_LV_ITEM, 0, 0, -1));
  CHECK(main_step(&s, &stop, &g, TB_KEY_PREV, TB_DO_REDRAW, 0, TB_LV_GROUP, 0, 0, -1));   /* before the first item: its group */
  CHECK(main_step(&s, &stop, &g, TB_KEY_NEXT, TB_DO_REDRAW, 0, TB_LV_GROUP, 1, 0, -1));
  CHECK(main_step(&s, &stop, &g, TB_KEY_CLICK, TB_DO_REDRAW, 0, TB_LV_ITEM, 1, 0, -1));
  CHECK(main_step(&s, &stop, &g, TB_KEY_HOLD, TB_DO_REDRAW, 0, TB_LV_GROUP, 1, 0, -1));
  CHECK(main_step(&s, &stop, &g, TB_KEY_NEXT, TB_DO_REDRAW, 1, TB_LV_PAGE, 0, 0, -1));    /* the last stop: no block; a click goes on */
  CHECK(main_step(&s, &stop, &g, TB_KEY_CLICK, TB_DO_LAST, 1, TB_LV_PAGE, 0, 0, -1));
  CHECK(main_step(&s, &stop, &g, TB_KEY_PREV, TB_DO_REDRAW, 0, TB_LV_GROUP, 1, 0, -1));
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
  /* the design's grids (w, h, grid top): 2x2 [224, 74, 56], 4x2 [224, 40, 28], 4x4 [106, 36, 44]; and the cells:
   * 2x2 x = 40 + 236 c, y = 56 + 82 r; 4x2 x = 40 + 236 c, y = 28 + 48 r; 4x4 x = 40 + 118 c, y = 44 + 44 r. */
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
  /* The three tile shapes. */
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
#if TB_TEST_STRIP
    {TB_APP_TEST_MISSING, TB_OPEN_STOCK, "com.rayneo.liteos.tb_missing"},
    {TB_APP_TEST_LATE, TB_OPEN_LATE, NULL},
#endif
  };
  CHECK(sizeof want / sizeof want[0] == TB_APPS);
  unsigned stock = 0;
  for (unsigned i = 0; i < sizeof want / sizeof want[0]; i++) {
    const char *p = tb_open_package(want[i].app);
    CHECK(tb_open_kind(want[i].app) == want[i].kind);
    CHECK(want[i].pkg ? p && !strcmp(p, want[i].pkg) : p == NULL);
    if (p) { stock++; CHECK(!strstr(p, "focusmode")); }
  }
  CHECK(stock == 7u + (TB_TEST_STRIP ? 1u : 0u) && tb_open_kind(TB_TARGETS) == TB_OPEN_NONE && tb_open_kind(200) == TB_OPEN_NONE);
  CHECK(tb_open_kind(TB_ACT_DIMMER) == TB_OPEN_ACTION && tb_open_kind(TB_ACT_BRIGHTER) == TB_OPEN_ACTION && !tb_open_package(TB_ACT_DIMMER));
  /* Block -> app: a tile's own app, the to-do list opens To-do, everything else nothing. */
  TBBlock b = {TB_BLK_TODO_LIST, 0, 0, 1, 1, 0}; CHECK(tb_block_app(&b) == TB_APP_TODO);
  b.type = TB_BLK_SCHED_LIST; CHECK(tb_block_app(&b) == TB_ACT_SCHEDULE);   /* a schedule list */
  b.type = TB_BLK_EVENT; CHECK(tb_block_app(&b) == TB_ACT_SCHEDULE);
  b.type = TB_BLK_TODO1; CHECK(tb_block_app(&b) == TB_APP_TODO);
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

/* ---- stage 3a ---- */
/* Item 1: every cell of the A6 table, for each stop type and each side. */
static void edge_table(void)
{
  static const unsigned stops[3] = {TB_STOP_BRIGHT, TB_STOP_OPEN, TB_STOP_CLICK};
  static const unsigned others[6] = {TB_KEY_HOLD3, TB_KEY_HOLD5, TB_KEY_HOLD8, TB_KEY_DOUBLE, TB_KEY_RELEASE, 0x99u};
  for (unsigned side = 0; side < 2; side++) {
    unsigned out = side ? TB_KEY_NEXT : TB_KEY_PREV, in = side ? TB_KEY_PREV : TB_KEY_NEXT;
    for (unsigned k = 0; k < 3; k++) {
      unsigned st = stops[k];
      /* outward: inside the settle lock dropped (0 and 499 ms); after it (500 ms and later) one level, fire, or dropped */
      CHECK(tb_edge_key(st, out, out, 0, 500) == TB_EG_DROP && tb_edge_key(st, out, out, 499, 500) == TB_EG_DROP);
      unsigned after = st == TB_STOP_BRIGHT ? TB_EG_STEP : st == TB_STOP_OPEN ? TB_EG_FIRE : TB_EG_DROP;
      CHECK(tb_edge_key(st, out, out, 500, 500) == after && tb_edge_key(st, out, out, 100000, 500) == after);
      /* inward: back to the page, inside the lock too */
      CHECK(tb_edge_key(st, in, out, 0, 500) == TB_EG_LEAVE && tb_edge_key(st, in, out, 5000, 500) == TB_EG_LEAVE);
      /* click: back at a brightness stop; fire at an open or click-only stop, inside the settle lock too */
      unsigned clk = st == TB_STOP_BRIGHT ? TB_EG_LEAVE : TB_EG_FIRE;
      CHECK(tb_edge_key(st, TB_KEY_CLICK, out, 0, 500) == clk && tb_edge_key(st, TB_KEY_CLICK, out, 900, 500) == clk);
      /* the 1 s hold: back; every other key: stock's */
      CHECK(tb_edge_key(st, TB_KEY_HOLD, out, 0, 500) == TB_EG_LEAVE && tb_edge_key(st, TB_KEY_HOLD, out, 900, 500) == TB_EG_LEAVE);
      for (unsigned o = 0; o < 6; o++) CHECK(tb_edge_key(st, others[o], out, 900, 500) == TB_EG_STOCK);
      /* settle 0: no lock */
      CHECK(tb_edge_key(st, out, out, 0, 0) == after);
    }
  }
  /* the stop type of each beyond kind; click only follows from the app */
  CHECK(tb_stop_type(TB_BEYOND_NONE, 0) == TB_STOP_NONE && tb_stop_type(TB_BEYOND_DOWN, 0) == TB_STOP_BRIGHT &&
        tb_stop_type(TB_BEYOND_UP, 0) == TB_STOP_BRIGHT && tb_stop_type(TB_BEYOND_LIST, 0) == TB_STOP_OPEN);
  CHECK(tb_stop_type(TB_BEYOND_APP, TB_APP_RECORDER) == TB_STOP_CLICK && tb_stop_type(TB_BEYOND_APP, TB_APP_CAPTIONS) == TB_STOP_CLICK);
  for (unsigned a = TB_APP_ASSIST; a < TB_APPS; a++)
    CHECK(tb_stop_type(TB_BEYOND_APP, a) == (a == TB_APP_ASSIST || a == TB_APP_MEMORY ? TB_STOP_CLICK : TB_STOP_OPEN));
  /* the apps that start work when they open: Lifelog is switched on or off, Assist asks for a session; never the last app either */
  for (unsigned a = 1; a < TB_APPS; a++) {
    bool starts = a == TB_APP_RECORDER || a == TB_APP_CAPTIONS || a == TB_APP_ASSIST || a == TB_APP_MEMORY;
    CHECK(tb_click_only(a) == starts && !(starts && tb_app_rememberable(a)));
  }
  CHECK(tb_app_rememberable(TB_APP_TODO) && tb_app_rememberable(TB_APP_PROMPTER) && tb_app_rememberable(TB_APP_MAPS) &&
        tb_app_rememberable(TB_APP_MYAPPS) && !tb_click_only(TB_APP_NONE) && !tb_click_only(TB_ACT_SCHEDULE));
  CHECK(tb_stop_type(TB_BEYOND_APP, 0) == TB_STOP_NONE && tb_stop_type(TB_BEYOND_APP, TB_APPS) == TB_STOP_NONE && tb_stop_type(9, 0) == TB_STOP_NONE);
  CHECK(tb_beyond_app(TB_BEYOND_LIST, 0) == TB_APP_LIST && tb_beyond_app(TB_BEYOND_APP, TB_APP_MAPS) == TB_APP_MAPS &&
        tb_beyond_app(TB_BEYOND_DOWN, 0) == TB_APP_NONE);
  /* the record's edge bytes: 500 ms and 3,000 ms */
  size_t n;
  const uint8_t *p = tb_strip_default(&n);
  CHECK(tb_edge_settle_ms(p) == 500 && tb_edge_idle_ms(p) == 3000);
}
/* Item 2: the brightness rules against every getter value from -3 to 21 and both directions. */
static void bright_rules(void)
{
  CHECK(tb_bright_next(false, 6, 1) == 7 && tb_bright_next(false, 6, -1) == 5);
  CHECK(tb_bright_next(false, 17, 1) == 0 && tb_bright_next(false, 16, 1) == 17);   /* the clamp at 17: no call */
  CHECK(tb_bright_next(false, 1, -1) == 0 && tb_bright_next(false, 2, -1) == 1);    /* the clamp at 1: never 0 */
  CHECK(tb_bright_next(false, 0, -1) == 0 && tb_bright_next(false, 0, 1) == 2);     /* the getter reads 0: as 1 */
  CHECK(tb_bright_next(false, 18, 1) == 0 && tb_bright_next(false, 18, -1) == 16);  /* the getter reads 18: as 17 */
  for (int got = -3; got <= 21; got++)
    for (int dir = -1; dir <= 1; dir += 2) {
      int r = tb_bright_next(false, got, dir), lv = tb_bright_clamp(got);
      CHECK(r == 0 || (r >= 1 && r <= 17 && r != lv && r == lv + dir));   /* never 0 passed, never the same level */
      CHECK(tb_bright_next(true, got, dir) == 0);                          /* never during an OTA */
    }
  CHECK(tb_bar_fill(1) == 10 && tb_bar_fill(6) == 63 && tb_bar_fill(9) == 94 && tb_bar_fill(17) == 178 && tb_bar_fill(0) == 10);
  char s[24];
  tb_level_text(s, sizeof s, "Brightness", 6, 17); CHECK(!strcmp(s, "Brightness 6/17"));
  tb_level_text(s, sizeof s, "", 17, 17); CHECK(!strcmp(s, "17/17"));
  tb_level_text(s, 5, "Brightness", 6, 17); CHECK(strlen(s) == 4);
}
/* Item 4: the record's beyond kinds and action blocks; a bad kind or app id refused; the built-in CRC. */
static bool with_byte(const uint8_t *src, size_t n, size_t at, uint8_t v)
{
  uint8_t r[TB_REC_MAX];
  memcpy(r, src, n);
  r[at] = v;
  uint16_t c = tb_crc16(r, n - 2);
  r[n - 2] = (uint8_t)c; r[n - 1] = (uint8_t)(c >> 8);
  return tb_strip_check(r, n);
}
static void record(void)
{
  size_t n;
  const uint8_t *p = tb_strip_default(&n);
  CHECK(tb_strip_check(p, n) && n == 214 && tb_crc16(p, n - 2) == tb_rd16(p + n - 2));
  CHECK(tb_rd16(p + n - 2) == (TB_TEST_STRIP ? 0xbb66 : 0xd52a));
  /* every kind with arg 0 but kind 2; kind 2 with every app id; the second layer's byte too */
  static const size_t at[3] = {TB_REC_BEYOND_L, TB_REC_BEYOND_R, TB_REC_BEYOND_L2};
  for (unsigned i = 0; i < 3; i++) {
    for (unsigned k = 0; k < TB_BEYOND_KINDS; k++) {
      uint8_t q[TB_REC_MAX];
      memcpy(q, p, n); q[at[i]] = (uint8_t)k; q[at[i] + 1] = 0;
      uint16_t c = tb_crc16(q, n - 2); q[n - 2] = (uint8_t)c; q[n - 1] = (uint8_t)(c >> 8);
      CHECK(tb_strip_check(q, n) == (k != TB_BEYOND_APP));
    }
    CHECK(!with_byte(p, n, at[i], TB_BEYOND_KINDS) && !with_byte(p, n, at[i], 0xff));   /* an unknown kind */
    /* The one more kind, TB_BEYOND_DIAL, with arg 0: the full checker accepts it on
     * the strip's two ends and refuses it for the second layer (rule 12). On the two ends it is a brightness stop (checked below). */
    {
      uint8_t q[TB_REC_MAX];
      memcpy(q, p, n); q[at[i]] = TB_BEYOND_DIAL; q[at[i] + 1] = 0;
      uint16_t c = tb_crc16(q, n - 2); q[n - 2] = (uint8_t)c; q[n - 1] = (uint8_t)(c >> 8);
      size_t off = 0;
      unsigned code = tb_record_check(q, n, TB_CHECK_BUILTIN, &off);
      CHECK(i < 2 ? code == TB_CHK_OK : code == TB_CHK_BEYOND_L2 && off == TB_REC_BEYOND_L2);
    }
  }
  CHECK(tb_stop_type(TB_BEYOND_DIAL, 0) == TB_STOP_BRIGHT && tb_beyond_app(TB_BEYOND_DIAL, 0) == TB_APP_NONE);   /* 4b: kind 5 is a brightness stop */
  uint8_t r[TB_REC_MAX];
  for (unsigned i = 0; i < 2; i++) {
    for (unsigned a = 0; a < 256; a++) {
      memcpy(r, p, n);
      r[at[i]] = TB_BEYOND_APP; r[at[i] + 1] = (uint8_t)a;
      uint16_t c = tb_crc16(r, n - 2); r[n - 2] = (uint8_t)c; r[n - 1] = (uint8_t)(c >> 8);
      /* kind 2 takes only the stock entries opened by name (not TurboIO pages, the list, the
       * quick actions or the test ids) */
      bool stock_entry = a < TB_APPS && tb_open_kind(a) == TB_OPEN_STOCK && tb_open_package(a) && !strstr(tb_open_package(a), "tb_missing");
      CHECK(tb_strip_check(r, n) == stock_entry && tb_beyond_ok(TB_BEYOND_APP, a) == stock_entry);
    }
    memcpy(r, p, n);
    r[at[i]] = TB_BEYOND_DOWN; r[at[i] + 1] = 1;   /* a nonzero arg on another kind */
    uint16_t c = tb_crc16(r, n - 2); r[n - 2] = (uint8_t)c; r[n - 1] = (uint8_t)(c >> 8);
    CHECK(!tb_strip_check(r, n));
  }
  /* the edge bytes; idle 0 refused, the settle lock shorter than idle */
  CHECK(!with_byte(p, n, TB_REC_EDGE + 1, 0) && with_byte(p, n, TB_REC_EDGE + 1, 1) == false && with_byte(p, n, TB_REC_EDGE + 1, 6));
  CHECK(with_byte(p, n, TB_REC_EDGE, 0) && with_byte(p, n, TB_REC_EDGE, 255));
  CHECK(tb_edge_ok(50, 30) && tb_edge_ok(0, 1) && !tb_edge_ok(10, 1) && tb_edge_ok(9, 1) && !tb_edge_ok(0, 0) && tb_edge_ok(255, 26) && !tb_edge_ok(255, 25));
  /* every app id below TB_APPS can be opened; the quick actions are not app ids */
  for (unsigned a = 1; a < TB_APPS; a++) CHECK(tb_open_kind(a) != TB_OPEN_NONE);
  CHECK(TB_ACT_DIMMER == TB_APPS && TB_ACT_BRIGHTER == TB_APPS + 1 && TB_ACT_SCHEDULE == TB_APPS + 2 && TB_TARGETS == TB_APPS + 3);   /* 4b */
  /* action blocks: arg 1 and 2 only; a quick action is selectable and a tile */
  TBPage pg;
  CHECK(tb_strip_side(p, 3, &pg) && pg.n == 15);
  size_t dimmer = (size_t)(pg.blocks - p) + 13 * TB_REC_BLOCK + 3;
  CHECK(p[dimmer] == TB_ACTION_DOWN && with_byte(p, n, dimmer, TB_ACTION_UP));
  CHECK(!with_byte(p, n, dimmer, 0) && !with_byte(p, n, dimmer, 3) && !with_byte(p, n, dimmer, 0xff));
  TBBlock d = tb_block(&pg, 13), u = tb_block(&pg, 14), m = tb_block(&pg, 12);
  CHECK(tb_block_app(&d) == TB_ACT_DIMMER && tb_block_app(&u) == TB_ACT_BRIGHTER && tb_block_app(&m) == TB_APP_MYAPPS);
  CHECK(tb_selectable(&d) && tb_is_tile(TB_BLK_ACTION) && tb_is_tile(TB_BLK_SHORTCUT) && !tb_is_tile(TB_BLK_TODO_LIST));
  TBBlock bad = {TB_BLK_ACTION, 0, 0, 1, 1, 0}; CHECK(tb_block_app(&bad) == TB_APP_NONE);
  /* a shortcut may not name a quick action */
  size_t myapps = (size_t)(pg.blocks - p) + 12 * TB_REC_BLOCK + 3;
  memcpy(r, p, n); r[myapps] = TB_ACT_DIMMER;
  { TBPage q; uint16_t c = tb_crc16(r, n - 2); r[n - 2] = (uint8_t)c; r[n - 1] = (uint8_t)(c >> 8);
    CHECK(tb_strip_check(r, n) && tb_strip_side(r, 3, &q)); TBBlock k = tb_block(&q, 12); CHECK(tb_block_app(&k) == TB_APP_NONE); }
  /* item 11: the test ids exist only with the switch */
#if TB_TEST_STRIP
  CHECK(TB_APP_TEST_MISSING == TB_APP_LIST + 1 && TB_APP_TEST_LATE == TB_APP_LIST + 2 && TB_APPS == TB_APP_LIST + 3);
  CHECK(tb_open_kind(TB_APP_TEST_MISSING) == TB_OPEN_STOCK && tb_open_kind(TB_APP_TEST_LATE) == TB_OPEN_LATE && TB_LATE_MS == 2000);
  CHECK(tb_strip_side(p, -2, &pg) && tb_block(&pg, 2).arg == TB_APP_TEST_MISSING && tb_block(&pg, 3).arg == TB_APP_TEST_LATE);
  CHECK(p[TB_REC_BEYOND_L] == TB_BEYOND_APP && p[TB_REC_BEYOND_L + 1] == TB_APP_RECORDER && p[TB_REC_BEYOND_R] == TB_BEYOND_LIST);
  CHECK(tb_stop_type(p[TB_REC_BEYOND_L], p[TB_REC_BEYOND_L + 1]) == TB_STOP_CLICK && tb_stop_type(p[TB_REC_BEYOND_R], 0) == TB_STOP_OPEN);
#else
  CHECK(TB_APPS == TB_APP_LIST + 1);
  CHECK(p[TB_REC_BEYOND_L] == TB_BEYOND_DOWN && p[TB_REC_BEYOND_R] == TB_BEYOND_UP);
#endif
}

int main(void)
{
  strip = tb_strip_default(&strip_n);
  CHECK(tb_strip_check(strip, strip_n));
  modes();
  groups();
  machine();
  main_items();
  geometry();
  levels();
  launch_table();
  probe();
  edge_table();
  bright_rules();
  record();
  hold_closed();
  printf(fails ? "FAILED %d of %d checks\n" : "board_v2_select_test: all %2$d checks passed\n", fails, checks);
  return fails != 0;
}
