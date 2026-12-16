#ifndef TIO_TB_SELECT_H
#define TIO_TB_SELECT_H
/* Board, stage 2 (BUILD-STAGE2.md sections 4, 5, 6 and 7): pure selection logic, host-tested in
 * tests/board_v2_select_test.c. No stock call and no LVGL here: the keys, the page's selection mode, its groups and items,
 * the state machine, the brightness level of each part of a tile, and the launch table. Nothing allocates.
 *
 * Groups (section 5): only shortcut tiles and the to-do list block are selectable. By column, a group is a grid column
 * holding at least one selectable block, left to right, and its items run top to bottom; by row the same with rows, top to
 * bottom, items left to right; by item every selectable block is its own group, in reading order. A block that spans cells
 * belongs to the column and row of its top-left cell. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "tb_layout.h"
#include "tb_switches.h"
#include "tb_strip.h"
#include "tb_text.h"

/* Key codes as the stock key handlers read them (feasibility/keys.md). */
#define TB_KEY_NEXT 0x13u                /* encoder step +1 */
#define TB_KEY_PREV 0x14u                /* encoder step -1 */
#define TB_KEY_CLICK 0x3au               /* a click (stock's confirm key) */
#define TB_KEY_HOLD 0x3bu                /* the 1 s hold (stock's back key); a longer hold sends it first */
#define TB_KEY_HOLD3 0x43u               /* 3 s, 5 s and 8 s holds: never taken */
#define TB_KEY_HOLD5 0x44u
#define TB_KEY_HOLD8 0x3cu
#define TB_KEY_DOUBLE 0x45u              /* double press: stock's quick launch; never taken */
#define TB_KEY_RELEASE 0x49u             /* the release event: logged only (OQ15) */

enum { TB_SEL_DEFAULT, TB_SEL_COLUMN, TB_SEL_ROW, TB_SEL_ITEM };
/* The selection mode of a side page: its own status bits, else the header's default with the two exceptions. */
static inline unsigned tb_page_mode(uint8_t flags, const TBPage *pg)
{
  unsigned m = TB_STATUS_MODE(pg->status);
  if (m) return m;
  if (flags & TB_FLAG_EXCEPTIONS) {
    if (pg->grid == TB_GRID_4X2) return TB_SEL_ROW;
    if (pg->grid == TB_GRID_2X2) return TB_SEL_ITEM;
  }
  m = flags & TB_FLAG_MODE_MASK;
  return m ? m : TB_SEL_COLUMN;                    /* R1: 1 column, 2 row, 3 item, as a page's bits; 0 the default. Stage 4a:
                                                      the only encoding (TB_MODE_ONE_ENCODING 0 is an #error) */
}

/* The target a selectable block opens (TB_APP_NONE: not selectable). The to-do list block opens To-do; a quick-action block
 * (stage 3a) is TB_ACT_DIMMER or TB_ACT_BRIGHTER. */
/* Stage 4b (B3): a top to-do opens To-do; a schedule list and a next event open the schedule's own list (TB_ACT_SCHEDULE).
 * The three return their target whatever the arg (the checker refuses a nonzero arg on them). */
static inline unsigned tb_block_app(const TBBlock *b)
{
  if (b->type == TB_BLK_SHORTCUT) return b->arg > TB_APP_NONE && b->arg < TB_APPS ? b->arg : TB_APP_NONE;
  if (b->type == TB_BLK_TODO_LIST || b->type == TB_BLK_TODO1) return TB_APP_TODO;
  if (b->type == TB_BLK_SCHED_LIST || b->type == TB_BLK_EVENT) return TB_ACT_SCHEDULE;
  if (b->type == TB_BLK_ACTION) return b->arg == TB_ACTION_DOWN ? TB_ACT_DIMMER : b->arg == TB_ACTION_UP ? TB_ACT_BRIGHTER : TB_APP_NONE;
  return TB_APP_NONE;
}
/* A tile: drawn with an icon (and a name where the cell has room) and marked with the caret. */
static inline bool tb_is_tile(unsigned type) { return type == TB_BLK_SHORTCUT || type == TB_BLK_ACTION; }
static inline bool tb_selectable(const TBBlock *b) { return tb_block_app(b) != TB_APP_NONE; }

/* The groups of a page: block[] holds the selectable blocks' indices, group by group, item by item; group g is
 * block[start[g]] .. block[start[g + 1] - 1]. */
typedef struct {
  uint8_t n;                             /* groups */
  uint8_t total;                         /* selectable blocks */
  uint8_t start[TB_REC_BLOCKS_MAX + 1];
  uint8_t block[TB_REC_BLOCKS_MAX];
} TBGroups;
static inline void tb_groups(const TBPage *pg, unsigned mode, TBGroups *g)
{
  uint8_t key[TB_REC_BLOCKS_MAX], gid[TB_REC_BLOCKS_MAX];
  unsigned n = 0;
  for (unsigned i = 0; i < pg->n && i < TB_REC_BLOCKS_MAX; i++) {
    TBBlock b = tb_block(pg, i);
    if (!tb_selectable(&b)) continue;
    uint8_t k = mode == TB_SEL_COLUMN ? (uint8_t)(b.col << 4 | b.row) : (uint8_t)(b.row << 4 | b.col);
    unsigned at = n;
    while (at && key[at - 1] > k) { key[at] = key[at - 1]; g->block[at] = g->block[at - 1]; at--; }   /* stable */
    key[at] = k;
    g->block[at] = (uint8_t)i;
    n++;
  }
  g->total = (uint8_t)n;
  g->n = 0;
  for (unsigned i = 0; i < n; i++) {
    gid[i] = mode == TB_SEL_ITEM ? (uint8_t)i : (uint8_t)(key[i] >> 4);
    if (!i || gid[i] != gid[i - 1]) g->start[g->n++] = (uint8_t)i;
  }
  g->start[g->n] = (uint8_t)n;
}
static inline unsigned tb_group_size(const TBGroups *g, unsigned i) { return i < g->n ? (unsigned)(g->start[i + 1] - g->start[i]) : 0u; }

/* The state: PAGE (nothing selected), GROUP(g), ITEM(g, k). */
enum { TB_LV_PAGE, TB_LV_GROUP, TB_LV_ITEM };
typedef struct { uint8_t level, group, item; } TBSel;
static inline bool tb_sel_valid(const TBSel *s, const TBGroups *g)
{
  if (s->level == TB_LV_PAGE) return true;
  if (s->level > TB_LV_ITEM || s->group >= g->n) return false;
  return s->level == TB_LV_GROUP || s->item < tb_group_size(g, s->group);
}
/* What a key does. */
enum { TB_DO_NOTHING,   /* consumed, nothing changes */
       TB_DO_REDRAW,    /* consumed, the selection changed */
       TB_DO_OPEN,      /* consumed, open the block in .block */
       TB_DO_PAGE,      /* a page step (wheel at the page level) */
       TB_DO_MAIN,      /* back to Main (hold on a side page at the page level) */
       TB_DO_STOCK,     /* not ours: stock handles it (any key the board does not take) */
       TB_DO_LAST };    /* stage 4b (B5): the click of a Main without selectable blocks, or of its last stop: the second layer
                           (rule 2) or the app list (rule 3), the caller decides */
typedef struct { uint8_t act, block; } TBDo;
static inline TBDo tb_do(unsigned act, unsigned block) { TBDo d = {(uint8_t)act, (uint8_t)block}; return d; }
/* "Back one level" from ITEM: GROUP(g), or PAGE on a page with one group. */
static inline void tb_sel_back(TBSel *s, const TBGroups *g)
{
  if (s->level == TB_LV_ITEM && g->n > 1) { s->level = TB_LV_GROUP; s->item = 0; return; }
  s->level = TB_LV_PAGE; s->group = s->item = 0;
}
/* The state machine of section 5 for one key. main: the page is Main (no selection there). */
static inline TBDo tb_sel_key(TBSel *s, const TBGroups *g, bool main, unsigned key)
{
  bool step = key == TB_KEY_NEXT || key == TB_KEY_PREV, fwd = key == TB_KEY_NEXT;
  if (main) {
    s->level = TB_LV_PAGE; s->group = s->item = 0;
    if (step) return tb_do(TB_DO_PAGE, 0);
    if (key == TB_KEY_HOLD) return tb_do(TB_DO_NOTHING, 0);
    return tb_do(TB_DO_STOCK, 0);
  }
  if (!tb_sel_valid(s, g)) { s->level = TB_LV_PAGE; s->group = s->item = 0; }
  if (s->level == TB_LV_PAGE) {
    if (step) return tb_do(TB_DO_PAGE, 0);
    if (key == TB_KEY_HOLD) return tb_do(TB_DO_MAIN, 0);
    if (key != TB_KEY_CLICK) return tb_do(TB_DO_STOCK, 0);
    if (!g->total) return tb_do(TB_DO_NOTHING, 0);
    if (g->total == 1) return tb_do(TB_DO_OPEN, g->block[0]);     /* N3: one selectable block opens at once */
    s->group = 0; s->item = 0;
    s->level = g->n == 1 ? TB_LV_ITEM : TB_LV_GROUP;              /* one group: the group level is skipped */
    return tb_do(TB_DO_REDRAW, 0);
  }
  unsigned m = tb_group_size(g, s->group);
  if (s->level == TB_LV_GROUP) {
    if (step) {
      if (fwd && s->group + 1u < g->n) s->group++;
      else if (!fwd && s->group > 0) s->group--;
      else { s->level = TB_LV_PAGE; s->group = 0; }
      return tb_do(TB_DO_REDRAW, 0);
    }
    if (key == TB_KEY_HOLD) { s->level = TB_LV_PAGE; s->group = s->item = 0; return tb_do(TB_DO_REDRAW, 0); }
    if (key != TB_KEY_CLICK) return tb_do(TB_DO_STOCK, 0);
    if (m == 1) return tb_do(TB_DO_OPEN, g->block[g->start[s->group]]);   /* a group of one is an item */
    s->level = TB_LV_ITEM; s->item = 0;
    return tb_do(TB_DO_REDRAW, 0);
  }
  /* ITEM(g, k) */
  if (step) {
    if (fwd && s->item + 1u < m) s->item++;
    else if (!fwd && s->item > 0) s->item--;
    else tb_sel_back(s, g);
    return tb_do(TB_DO_REDRAW, 0);
  }
  if (key == TB_KEY_HOLD) { tb_sel_back(s, g); return tb_do(TB_DO_REDRAW, 0); }
  if (key != TB_KEY_CLICK) return tb_do(TB_DO_STOCK, 0);
  return tb_do(TB_DO_OPEN, g->block[g->start[s->group] + s->item]);
}
/* Stage 4b (B5): one key on Main. With no selectable block (every automatic Main in 4b): a step is a page step, the hold
 * does nothing and the click is TB_DO_LAST. With selectable blocks (a hand-made Main) the side-page rules apply, with two
 * differences: the last stop counts as one more group after the last one (*stop = 1 while it is selected; the selection
 * itself is then at the page level), and neither N3 (one selectable block opens at once) nor the skip of the group level
 * applies. One step past the last stop drops the selection, one step left from it selects the last group; a click on it
 * is TB_DO_LAST; it has no item level. "Back one level" from an item is its group (Main always has two groups or more). */
static inline TBDo tb_main_key(TBSel *s, uint8_t *stop, const TBGroups *g, unsigned key)
{
  bool step = key == TB_KEY_NEXT || key == TB_KEY_PREV, fwd = key == TB_KEY_NEXT;
  if (!g->total) *stop = 0;
  if (*stop) {                                     /* the last stop: a group-level stop after the last group */
    s->level = TB_LV_PAGE; s->group = s->item = 0;
    if (step) {
      *stop = 0;
      if (!fwd) { s->level = TB_LV_GROUP; s->group = (uint8_t)(g->n - 1u); }
      return tb_do(TB_DO_REDRAW, 0);
    }
    if (key == TB_KEY_HOLD) { *stop = 0; return tb_do(TB_DO_REDRAW, 0); }
    if (key == TB_KEY_CLICK) return tb_do(TB_DO_LAST, 0);
    return tb_do(TB_DO_STOCK, 0);
  }
  if (!g->total) {
    s->level = TB_LV_PAGE; s->group = s->item = 0;
    if (step) return tb_do(TB_DO_PAGE, 0);
    if (key == TB_KEY_HOLD) return tb_do(TB_DO_NOTHING, 0);
    if (key == TB_KEY_CLICK) return tb_do(TB_DO_LAST, 0);
    return tb_do(TB_DO_STOCK, 0);
  }
  if (!tb_sel_valid(s, g)) { s->level = TB_LV_PAGE; s->group = s->item = 0; }
  if (s->level == TB_LV_PAGE) {
    if (step) return tb_do(TB_DO_PAGE, 0);
    if (key == TB_KEY_HOLD) return tb_do(TB_DO_NOTHING, 0);
    if (key != TB_KEY_CLICK) return tb_do(TB_DO_STOCK, 0);
    s->level = TB_LV_GROUP; s->group = 0; s->item = 0;
    return tb_do(TB_DO_REDRAW, 0);
  }
  unsigned m = tb_group_size(g, s->group);
  if (s->level == TB_LV_GROUP) {
    if (step) {
      if (fwd && s->group + 1u < g->n) s->group++;
      else if (fwd) { s->level = TB_LV_PAGE; s->group = s->item = 0; *stop = 1; }
      else if (s->group > 0) s->group--;
      else { s->level = TB_LV_PAGE; s->group = 0; }
      return tb_do(TB_DO_REDRAW, 0);
    }
    if (key == TB_KEY_HOLD) { s->level = TB_LV_PAGE; s->group = s->item = 0; return tb_do(TB_DO_REDRAW, 0); }
    if (key != TB_KEY_CLICK) return tb_do(TB_DO_STOCK, 0);
    if (m == 1) return tb_do(TB_DO_OPEN, g->block[g->start[s->group]]);
    s->level = TB_LV_ITEM; s->item = 0;
    return tb_do(TB_DO_REDRAW, 0);
  }
  if (step) {
    if (fwd && s->item + 1u < m) s->item++;
    else if (!fwd && s->item > 0) s->item--;
    else { s->level = TB_LV_GROUP; s->item = 0; }
    return tb_do(TB_DO_REDRAW, 0);
  }
  if (key == TB_KEY_HOLD) { s->level = TB_LV_GROUP; s->item = 0; return tb_do(TB_DO_REDRAW, 0); }
  if (key != TB_KEY_CLICK) return tb_do(TB_DO_STOCK, 0);
  return tb_do(TB_DO_OPEN, g->block[g->start[s->group] + s->item]);
}
/* Fast knob turns (common-v1/knob_fast.h). A turn counts only inside a selection: a step at the page level is a page step. */
/* How many stops the selection's level has: the groups (and Main's last stop), or the items of the group. */
static inline unsigned tb_sel_stops(const TBSel *s, unsigned stop, const TBGroups *g, bool main)
{
  if (stop || s->level == TB_LV_GROUP) return g->n + (main ? 1u : 0u);
  return s->level == TB_LV_ITEM ? tb_group_size(g, s->group) : 0u;
}
/* True when one step this way would leave the level the selection is on: a fast turn stops there instead. */
static inline bool tb_sel_leaves(const TBSel *s, unsigned stop, const TBGroups *g, bool main, bool fwd)
{
  if (stop) return fwd;
  if (s->level == TB_LV_PAGE || !tb_sel_valid(s, g)) return false;
  if (s->level == TB_LV_ITEM) return fwd ? s->item + 1u >= tb_group_size(g, s->group) : s->item == 0;
  return fwd ? !main && s->group + 1u >= g->n : s->group == 0;
}
/* Moves the selection up to `more` further stops on its level and stops at the level's last group or item. */
static inline void tb_sel_more(TBSel *s, const TBGroups *g, bool fwd, unsigned more)
{
  if (s->level == TB_LV_PAGE || !tb_sel_valid(s, g)) return;
  uint8_t *at = s->level == TB_LV_ITEM ? &s->item : &s->group;
  const unsigned last = (s->level == TB_LV_ITEM ? tb_group_size(g, s->group) : g->n) - 1u;
  for (; more && (fwd ? *at < last : *at > 0); more--) *at = (uint8_t)(fwd ? *at + 1 : *at - 1);
}
/* How a block is drawn under a selection. A selected group of one is drawn as its item (full, with the caret): a group of
 * one is an item (section 5). */
enum { TB_ST_REST, TB_ST_DIM, TB_ST_GROUP, TB_ST_ITEM };
/* The position in block[] of the item drawn as selected, or -1 (none: page level, or a group of two or more). */
static inline int tb_sel_item_pos(const TBSel *s, const TBGroups *g)
{
  if (!tb_sel_valid(s, g) || s->level == TB_LV_PAGE) return -1;
  if (s->level == TB_LV_ITEM) return g->start[s->group] + s->item;
  return tb_group_size(g, s->group) == 1 ? g->start[s->group] : -1;
}
/* True while the group mark (bar) is drawn: a group of two or more is selected and no item. */
static inline bool tb_sel_group_mark(const TBSel *s, const TBGroups *g)
{
  return tb_sel_valid(s, g) && s->level == TB_LV_GROUP && tb_group_size(g, s->group) > 1;
}
static inline unsigned tb_block_state(const TBSel *s, const TBGroups *g, unsigned block)
{
  if (!g || !tb_sel_valid(s, g) || s->level == TB_LV_PAGE) return TB_ST_REST;
  int item = tb_sel_item_pos(s, g);
  for (unsigned i = g->start[s->group]; i < g->start[s->group + 1]; i++)
    if (g->block[i] == block) return (int)i == item ? TB_ST_ITEM : TB_ST_GROUP;
  return TB_ST_DIM;
}
/* Levels (section 6): rest icon mid, name high; dim both mid; in the group both high; the item both full. A label that
 * holds a hanzi is never drawn at full: it tops out at high. */
enum { TB_LVL_MID, TB_LVL_HIGH, TB_LVL_FULL };
static inline bool tb_is_hanzi(uint32_t c)
{
  return (c >= 0x3400u && c <= 0x4dbfu) || (c >= 0x4e00u && c <= 0x9fffu) || (c >= 0xf900u && c <= 0xfaffu) ||
         (c >= 0x20000u && c <= 0x2ffffu);
}
static inline bool tb_has_hanzi(const char *s)
{
  for (size_t i = 0; s && s[i];) if (tb_is_hanzi(tb_utf8_next(s, &i))) return true;
  return false;
}
static inline unsigned tb_icon_level(unsigned st) { return st == TB_ST_ITEM ? TB_LVL_FULL : st == TB_ST_GROUP ? TB_LVL_HIGH : TB_LVL_MID; }
static inline unsigned tb_name_level(unsigned st, const char *name)
{
  unsigned l = st == TB_ST_ITEM ? TB_LVL_FULL : st == TB_ST_DIM ? TB_LVL_MID : TB_LVL_HIGH;
  return l == TB_LVL_FULL && tb_has_hanzi(name) ? TB_LVL_HIGH : l;
}

/* ---- opening (section 7) ---- */
/* Stage 3a adds TB_OPEN_ACTION (a quick-action tile: one brightness step, nothing opens) and, in the test strip only,
 * TB_OPEN_LATE (the probe starts at the click, the real open of Prompter 2 s later). */
/* Stage 4b (B3): TB_OPEN_SCHEDULE, the schedule's own list inside the board: no probe, no "Did not open", never remembered. */
enum { TB_OPEN_NONE, TB_OPEN_STOCK, TB_OPEN_TURBO, TB_OPEN_LIST, TB_OPEN_ACTION, TB_OPEN_LATE, TB_OPEN_SCHEDULE };
/* The stock list entries the board opens by name (the stock launcher table's package names; tests/
 * board_v2_launch_names_test.py checks each against the table in the pinned AP). The focus mode entry is not here: it
 * switches Do Not Disturb on and is not an app (OQ14). NULL for an app that is not a stock entry. */
static inline const char *tb_open_package(unsigned app)
{
  switch (app) {
    case TB_APP_RECORDER: return "com.rayneo.liteos.recorder";
    case TB_APP_CAPTIONS: return "com.rayneo.liteos.aiSubtitle";
    case TB_APP_ASSIST: return "com.rayneo.liteos.conversationAssist";
    case TB_APP_TODO: return "com.rayneo.liteos.todo";
    case TB_APP_MAPS: return "com.rayneo.liteos.navigation";
    case TB_APP_PROMPTER: return "com.rayneo.liteos.prompter";
    case TB_APP_MEMORY: return "com.rayneo.liteos.ai_memory";
#if TB_TEST_STRIP
    /* Test only (A4): a name in no stock table; stock's open-by-name is expected to refuse it silently (inferred). */
    case TB_APP_TEST_MISSING: return "com.rayneo.liteos.tb_missing";
#endif
    default: return NULL;
  }
}
static inline unsigned tb_open_kind(unsigned app)
{
  if (tb_open_package(app)) return TB_OPEN_STOCK;
  switch (app) {
    case TB_APP_FOCUS: case TB_APP_NAVIGATE: case TB_APP_MUSIC: case TB_APP_CAMERA: case TB_APP_MYAPPS: return TB_OPEN_TURBO;
    case TB_APP_LIST: return TB_OPEN_LIST;
    case TB_ACT_DIMMER: case TB_ACT_BRIGHTER: return TB_OPEN_ACTION;
    case TB_ACT_SCHEDULE: return TB_OPEN_SCHEDULE;
#if TB_TEST_STRIP
    case TB_APP_TEST_LATE: return TB_OPEN_LATE;
#endif
    default: return TB_OPEN_NONE;
  }
}
/* ---- stage 4b: the last-app memory (B6) ---- */
/* What the memory may hold: 0 (nothing: clears it) or an app id that opens an app, but never Recorder or Live captions
 * (opening them starts work), the app list, a quick action, the schedule list or a test id. */
static inline bool tb_app_rememberable(unsigned app)
{
  if (app == TB_APP_NONE) return true;
  if (app >= TB_APPS || app == TB_APP_RECORDER || app == TB_APP_CAPTIONS || app == TB_APP_LIST) return false;
#if TB_TEST_STRIP
  if (app == TB_APP_TEST_MISSING || app == TB_APP_TEST_LATE) return false;
#endif
  return tb_open_kind(app) == TB_OPEN_STOCK || tb_open_kind(app) == TB_OPEN_TURBO;
}
/* The board app id of a name: a stock list entry's package name (tb_open_package; the stock app list's id of a row, and the
 * top app's name, are such names) or one of the menu's own tile ids (menu10.c m8_hook_app_id: TurboNavigation, TurboMusic,
 * TurboFocus, TurboApps, TurboCamera). TB_APP_NONE for anything else (the focus mode entry, TurboDisplay, NULL). */
static inline bool tb_same(const char *a, const char *b)
{
  if (!a || !b) return false;
  while (*a && *a == *b) { a++; b++; }
  return *a == *b;
}
static inline unsigned tb_app_of_name(const char *name)
{
  if (!name || !*name) return TB_APP_NONE;
  for (unsigned app = TB_APP_NONE + 1u; app < TB_APPS; app++) {
#if TB_TEST_STRIP
    if (app == TB_APP_TEST_MISSING) continue;
#endif
    if (tb_open_package(app) && tb_same(tb_open_package(app), name)) return app;
  }
  if (tb_same(name, "TurboNavigation")) return TB_APP_NAVIGATE;
  if (tb_same(name, "TurboMusic")) return TB_APP_MUSIC;
  if (tb_same(name, "TurboFocus")) return TB_APP_FOCUS;
  if (tb_same(name, "TurboApps")) return TB_APP_MYAPPS;
  if (tb_same(name, "TurboCamera")) return TB_APP_CAMERA;
  return TB_APP_NONE;
}
/* Stage 4b (REVIEW-1 S4): an open by name is remembered only when the name maps to a board app. A name the map does not
 * know (Do Not Disturb, Turbo Display, an unexpected package) leaves the memory as it was, as the setter does for Recorder;
 * only the two refusal paths clear it, with an explicit TB_APP_NONE. Returns the mapped id (0: nothing written). The setter
 * lives in global-remote-v1/remote_native.c; this is compiled only where it is called. */
void tio_board_last_app_set(unsigned app);
static inline unsigned tb_note_app(const char *name)
{
  unsigned app = tb_app_of_name(name);
  if (app != TB_APP_NONE) tio_board_last_app_set(app);
  return app;
}
/* Back to the board (section 7, review fix 1): which TurboIO page handler consumed a 1 s hold, and whether that page closed.
 * Focus, Music and the navigation page close on every hold they consume. The camera does not when the screen was off (it
 * only wakes it) or during a countdown (it cancels it); My apps does not on a sub-page (back one page). For those two the
 * nav service reads the page's "up and not closing" state before and after the handler: closed = up before, not after. */
enum { TB_HOLD_NONE, TB_HOLD_CAMERA, TB_HOLD_APPS, TB_HOLD_FOCUS, TB_HOLD_MUSIC, TB_HOLD_NAV };
static inline bool tb_hold_closed(unsigned by, bool open_before, bool open_after)
{
  if (by == TB_HOLD_CAMERA || by == TB_HOLD_APPS) return open_before && !open_after;
  return by == TB_HOLD_FOCUS || by == TB_HOLD_MUSIC || by == TB_HOLD_NAV;
}

/* The probe of a stock launch (section 7): every 250 ms while watched; after 1.5 s with the launcher still on top and the
 * view manager still in board state, "Did not open". The message stays 2 s. */
#define TB_PROBE_MS 250u
#define TB_PROBE_GIVE_UP_MS 1500u
#define TB_MSG_MS 2000u
enum { TB_PROBE_WAIT, TB_PROBE_OPENED, TB_PROBE_REFUSED, TB_PROBE_GONE };
/* One probe tick: elapsed since the launch (wrap-safe), whether the launcher is still the top app, whether the view
 * manager is still in board state. */
static inline unsigned tb_probe_step(uint32_t elapsed, bool launcher_on_top, bool board_state)
{
  if (!launcher_on_top) return TB_PROBE_OPENED;
  if (elapsed < TB_PROBE_GIVE_UP_MS) return TB_PROBE_WAIT;
  return board_state ? TB_PROBE_REFUSED : TB_PROBE_GONE;
}
#if TB_TEST_STRIP
#define TB_LATE_MS 2000u                 /* the Late test tile: the real open of Prompter, this long after the click */
#endif

/* ---- stage 3a: edge stops and brightness (BUILD-STAGE3.md A5, A6) ---- */
enum { TB_EDGE_OFF, TB_EDGE_LEFT, TB_EDGE_RIGHT };
/* What an edge stop is, from its beyond action: a step (brightness), an open, or an open on a click only (Recorder and
 * Live captions start work the moment they open, section 19.4). TB_STOP_NONE: kind "none", no edge stop. */
enum { TB_STOP_NONE, TB_STOP_BRIGHT, TB_STOP_OPEN, TB_STOP_CLICK };
static inline unsigned tb_beyond_app(unsigned kind, unsigned arg)
{
  return kind == TB_BEYOND_LIST ? TB_APP_LIST : kind == TB_BEYOND_APP && arg > TB_APP_NONE && arg < TB_APPS ? arg : TB_APP_NONE;
}
static inline bool tb_click_only(unsigned app) { return app == TB_APP_RECORDER || app == TB_APP_CAPTIONS; }
/* Stage 4b (B4): the dial (kind 5) is a brightness stop too. */
static inline unsigned tb_stop_type(unsigned kind, unsigned arg)
{
  if (kind == TB_BEYOND_DOWN || kind == TB_BEYOND_UP || kind == TB_BEYOND_DIAL) return TB_STOP_BRIGHT;
  unsigned app = tb_beyond_app(kind, arg);
  if (app == TB_APP_NONE) return TB_STOP_NONE;
  return tb_click_only(app) ? TB_STOP_CLICK : TB_STOP_OPEN;
}
/* A brightness stop's direction (B4): kind 3 down and kind 4 up, wherever they stand; the dial (kind 5) from its side, down
 * at the left end and up at the right end. -1 or 1. */
static inline int tb_bright_dir(unsigned kind, unsigned side)
{
  if (kind == TB_BEYOND_DOWN) return -1;
  if (kind == TB_BEYOND_UP) return 1;
  return side == TB_EDGE_LEFT ? -1 : 1;
}
/* The record's edge bytes: settle in 10 ms units, idle in 100 ms units. */
static inline uint32_t tb_edge_settle_ms(const uint8_t *strip) { return strip ? 10u * strip[TB_REC_EDGE] : 0u; }
static inline uint32_t tb_edge_idle_ms(const uint8_t *strip) { return strip ? 100u * strip[TB_REC_EDGE + 1] : 0u; }
/* One key at an edge stop (the table of A6). outward: the wheel key that led to the stop (0x13 at the right end, 0x14 at
 * the left); since: ms since the stop appeared; settle: the record's settle lock. */
enum { TB_EG_STOCK,   /* not ours: stock handles it (3, 5, 8 s holds, release, double press, the rest) */
       TB_EG_DROP,    /* consumed, nothing happens (the 3 s count restarts) */
       TB_EG_STEP,    /* one brightness level in the stop's direction */
       TB_EG_FIRE,    /* leave the stop, then open its app */
       TB_EG_LEAVE }; /* back to the page, nothing selected */
static inline unsigned tb_edge_key(unsigned stop, unsigned key, unsigned outward, uint32_t since, uint32_t settle)
{
  bool step = key == TB_KEY_NEXT || key == TB_KEY_PREV;
  if (step && key != outward) return TB_EG_LEAVE;
  if (step) {
    if (stop == TB_STOP_CLICK || since < settle) return TB_EG_DROP;
    return stop == TB_STOP_BRIGHT ? TB_EG_STEP : TB_EG_FIRE;
  }
  if (key == TB_KEY_CLICK) return stop == TB_STOP_BRIGHT ? TB_EG_LEAVE : TB_EG_FIRE;   /* a click is deliberate: no lock */
  if (key == TB_KEY_HOLD) return TB_EG_LEAVE;
  return TB_EG_STOCK;
}
/* The brightness rules (A6): the stock level is 1..17; a value read outside it is clamped; a step never passes 0 (the
 * stock setter accepts it) and makes no call when the level would not change; nothing during an OTA. Returns the level
 * to set, or 0 for "no call". */
#define TB_BRIGHT_MIN 1
#define TB_BRIGHT_MAX 17
#define TB_BRIGHT_TRIGGER 2              /* stock's "other" trigger; it only labels an analytics record */
static inline int tb_bright_clamp(int v) { return v < TB_BRIGHT_MIN ? TB_BRIGHT_MIN : v > TB_BRIGHT_MAX ? TB_BRIGHT_MAX : v; }
static inline int tb_bright_next(bool ota, int got, int dir)
{
  if (ota) return 0;
  int level = tb_bright_clamp(got), next = tb_bright_clamp(level + dir);
  return next == level ? 0 : next;
}
/* The fill of the 178 px bar for a level: round(178 x level / 17). */
#define TB_BAR_W 178
static inline int tb_bar_fill(int level) { return (TB_BAR_W * tb_bright_clamp(level) * 2 + TB_BRIGHT_MAX) / (2 * TB_BRIGHT_MAX); }
#endif
