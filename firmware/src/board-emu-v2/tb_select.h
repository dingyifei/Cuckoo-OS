#ifndef TIO_TB_SELECT_H
#define TIO_TB_SELECT_H
/* EMU-ONLY board, stage 2 (BUILD-STAGE2.md sections 4, 5, 6 and 7): pure selection logic, host-tested in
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
  return m == 1u ? TB_SEL_ROW : m == 2u ? TB_SEL_ITEM : TB_SEL_COLUMN;
}

/* The app a selectable block opens (TB_APP_NONE: not selectable). The to-do list block opens To-do. */
static inline unsigned tb_block_app(const TBBlock *b)
{
  if (b->type == TB_BLK_SHORTCUT) return b->arg > TB_APP_NONE && b->arg < TB_APPS ? b->arg : TB_APP_NONE;
  if (b->type == TB_BLK_TODO_LIST) return TB_APP_TODO;
  return TB_APP_NONE;
}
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
       TB_DO_STOCK };   /* not ours: stock handles it (a click on Main, any other key) */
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
/* The highlight drop (no key for select_ms; 0 = never): GROUP and ITEM fall back to PAGE. True when it changed. elapsed is
 * a wrap-safe difference of stream_tick() values. */
static inline bool tb_sel_timeout(TBSel *s, uint32_t elapsed, uint32_t select_ms)
{
  if (s->level == TB_LV_PAGE || !select_ms || elapsed < select_ms) return false;
  s->level = TB_LV_PAGE; s->group = s->item = 0;
  return true;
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
enum { TB_OPEN_NONE, TB_OPEN_STOCK, TB_OPEN_TURBO, TB_OPEN_LIST };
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
    default: return NULL;
  }
}
static inline unsigned tb_open_kind(unsigned app)
{
  if (tb_open_package(app)) return TB_OPEN_STOCK;
  switch (app) {
    case TB_APP_FOCUS: case TB_APP_NAVIGATE: case TB_APP_MUSIC: case TB_APP_CAMERA: case TB_APP_MYAPPS: return TB_OPEN_TURBO;
    case TB_APP_LIST: return TB_OPEN_LIST;
    default: return TB_OPEN_NONE;
  }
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
#endif
