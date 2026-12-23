#ifndef TIO_TB_LAYOUT_H
#define TIO_TB_LAYOUT_H
/* Board: pure geometry of the lens pages, in lens pixels. No stock
 * address or stock offset lives here; everything is the design's own grid and is host-tested in
 * tests/board_v2_layout_test.c. Tables are function-local so a file that includes this header and uses none of them
 * carries none of them. */
#include <stdint.h>
#include <stdbool.h>

/* The lens and its bands. */
#define TB_W 540
#define TB_H 220
#define TB_CORE_X0 40                    /* lens-core-x: blocks live in x 40..500 */
#define TB_CORE_X1 500
#define TB_CORE_W (TB_CORE_X1-TB_CORE_X0)
#define TB_GRID_Y_END 212                /* y 212..220 stays empty */
#define TB_VGUT 8                        /* gutter between grid rows */

/* Text: every text is the 24 px pixel table (lat24/cjk24): 12 px per Latin letter, 24 px per hanzi or icon, 28 px box. */
#define TB_TEXT_SIZE 24
#define TB_TEXT_H 28
#define TB_COL_PX 12                     /* one column: a Latin letter; a hanzi or an icon is two */
#define TB_ICON_PX 24                    /* a 12x12 icon doubled (tbi24, the board's 24 px icon font) */

/* Status row (pages with one or two grid rows) and the pager. */
#define TB_STATUS_Y 18                   /* text box top */
#define TB_TITLE_W 180                   /* a side page's title, at most */
#define TB_DATE_W 190                    /* Main's date, at most */
#define TB_TIME_W 60                     /* "13:47" */
#define TB_PAGER_Y 30                    /* the pager marks: y 30..34 */
#define TB_PAGER_DOT 4                   /* a side page: 4x4 */
#define TB_PAGER_BAR 12                  /* Main: 12x4 */
#define TB_PAGER_STEP 12                 /* one dot to the next */
#define TB_PAGER_BAR_STEP 20             /* the bar to the next mark */
#define TB_PAGER_MID 270                 /* the marks are centred on x 270 */

/* Chips in the status row: packed from x 500 inward in a 150 px zone, 14 px apart; a chip
 * that does not fit there goes after the date if it ends by x 190, else it is dropped. */
#define TB_CHIP_ZONE 150
#define TB_CHIP_GAP 14
#define TB_CHIP_LEFT_END 190
#define TB_CHIP_ICON_GAP 4               /* icon (24) + 4 px + value */
#define TB_BATT_CHIP_W (TB_ICON_PX+TB_CHIP_ICON_GAP+3*TB_COL_PX) /* "80%": 64, for every value of up to three columns */
#define TB_CHIP_ICON_DY 2                /* the icon's 24x24 box top sits 2 px below the text box top (y 20) */

/* Main: two text rows above the clock. */
#define TB_MAIN_ROW_A 62
#define TB_MAIN_ROW_B 100
#define TB_TODO_MARK 4                   /* the to-do square: 4x4, at (44, row + 12) */
#define TB_TODO_MARK_DX 4
#define TB_TODO_MARK_DY 12
#define TB_MAIN_TODO_X 60                /* the to-do title, at most 440 px */
#define TB_MAIN_TIME_X 40                /* the event's start time, 60 px */
#define TB_MAIN_EVENT_X 112              /* the event's title, at most 388 px */
/* The clock: the ink of "13:47" in the 6x digit table is 174 x 48 with its top-left at (183, 156). */
#define TB_CLOCK_INK_X 183
#define TB_CLOCK_INK_Y 156
#define TB_CLOCK_DIGIT_H 48
#define TB_CLOCK_ADV 36
#define TB_CLOCK_W (5*TB_CLOCK_ADV)      /* the label: five advances */
/* The fallback clock: the stock 48 px font ("solid, M"), its label at (219, 170), level full. */
#define TB_CLOCK_FB_X 219
#define TB_CLOCK_FB_Y 170
#define TB_CLOCK_FB_W 120
#define TB_CLOCK_FB_H 56
#define TB_CLOCK_FB_SIZE 48

/* List block (1x2 cell and up): title at y+4, rows at y+44, y+80, y+116; only the rows whose text box ends before the
 * next grid row begins (two on 3x3 at two cells and on 4x4 at three). */
#define TB_LIST_TITLE_DY 4
#define TB_LIST_ROW0_DY 44
#define TB_LIST_PITCH 36
#define TB_LIST_ROWS 3
#define TB_LIST_MARK_DX 2                /* to-do rows: square at (x+2, row+12), title at x+16 */
#define TB_LIST_TODO_DX 16
#define TB_LIST_TIME_W 60                /* schedule rows: time at x (60 px), title at x+72 */
#define TB_LIST_EVENT_DX 72

/* Tile block (2x4 cell, 106 x 74): icon box at (x+41, y+7), label centred in (x, y+37, 106, 28). */
#define TB_TILE_ICON_DY 7
#define TB_TILE_LABEL_DY 37

typedef struct { int16_t x, y, w, h; } TBRect;

/* The seven grids, by the record's grid id: 0 1x2, 1 2x1, 2 2x2, 3 2x4, 4 4x2, 5 3x3, 6 4x4. */
enum { TB_GRID_1X2, TB_GRID_2X1, TB_GRID_2X2, TB_GRID_2X4, TB_GRID_4X2, TB_GRID_3X3, TB_GRID_4X4, TB_GRID_COUNT };
/* Frame: 'T' keeps the status row (grid from y 56), 'F' has only the pager (grid from y 28), 'N' keeps a slim name row (y 44). */
enum { TB_FRAME_STATUS, TB_FRAME_FULL, TB_FRAME_NAME };
typedef struct { uint8_t rows, cols, frame, hgut; } TBGridDef;

static inline bool tb_grid_def(unsigned grid, TBGridDef *g)
{
  static const TBGridDef defs[TB_GRID_COUNT] = {
    {1, 2, TB_FRAME_STATUS, 12}, {2, 1, TB_FRAME_STATUS, 0}, {2, 2, TB_FRAME_STATUS, 12}, {2, 4, TB_FRAME_STATUS, 12},
    {4, 2, TB_FRAME_FULL, 12},   {3, 3, TB_FRAME_FULL, 14},  {4, 4, TB_FRAME_NAME, 12},
  };
  if (grid >= TB_GRID_COUNT) return false;
  *g = defs[grid];
  return true;
}
static inline int tb_frame_y0(unsigned frame)
{
  return frame == TB_FRAME_STATUS ? 56 : frame == TB_FRAME_FULL ? 28 : 44;
}
/* One cell: width, height and the grid's top. False for an unknown grid. */
static inline bool tb_cell_size(unsigned grid, int *cw, int *ch, int *y0)
{
  TBGridDef g;
  if (!tb_grid_def(grid, &g)) return false;
  *y0 = tb_frame_y0(g.frame);
  *cw = (TB_CORE_W - g.hgut * (g.cols - 1)) / g.cols;
  *ch = (TB_GRID_Y_END - *y0 - TB_VGUT * (g.rows - 1)) / g.rows;
  return true;
}
/* The rectangle of a block at (row, col) spanning rs x cs cells. False if the grid is unknown or the span leaves it. */
static inline bool tb_span(unsigned grid, unsigned row, unsigned col, unsigned rs, unsigned cs, TBRect *r)
{
  TBGridDef g;
  int cw, ch, y0;
  if (!tb_grid_def(grid, &g) || !tb_cell_size(grid, &cw, &ch, &y0)) return false;
  if (!rs || !cs || row + rs > g.rows || col + cs > g.cols) return false;
  r->x = (int16_t)(TB_CORE_X0 + (int)col * (cw + g.hgut));
  r->y = (int16_t)(y0 + (int)row * (ch + TB_VGUT));
  r->w = (int16_t)(cw * (int)cs + g.hgut * ((int)cs - 1));
  r->h = (int16_t)(ch * (int)rs + TB_VGUT * ((int)rs - 1));
  return true;
}

/* The pager of a strip with nl pages left and nr right of Main: the mark of page p (-nl..nr) as x and width (y 30, 4 high).
 * Dots 12 apart; the Main bar is 12 wide and the next mark starts 20 after it; the row is centred on x 270. */
static inline int tb_pager_x(int nl, int nr, int p, int *w)
{
  int n = nl + 1 + nr, x = TB_PAGER_MID - (TB_PAGER_STEP * (n - 1) + TB_PAGER_BAR) / 2;
  for (int i = -nl; i < p; i++) x += i == 0 ? TB_PAGER_BAR_STEP : TB_PAGER_STEP;
  *w = p == 0 ? TB_PAGER_BAR : TB_PAGER_DOT;
  return x;
}

/* Main's two rows. Row A holds the top to-do, row B the next event; with only one of them present it takes row
 * B; with none, neither row is used. kind: 0 none, 1 to-do, 2 event. */
enum { TB_LINE_NONE, TB_LINE_TODO, TB_LINE_EVENT };
static inline void tb_main_rows(bool todo, bool event, uint8_t kind[2])
{
  kind[0] = kind[1] = TB_LINE_NONE;
  if (todo && event) { kind[0] = TB_LINE_TODO; kind[1] = TB_LINE_EVENT; }
  else if (todo) kind[1] = TB_LINE_TODO;
  else if (event) kind[1] = TB_LINE_EVENT;
}
static inline int tb_main_row_y(unsigned row) { return row ? TB_MAIN_ROW_B : TB_MAIN_ROW_A; }
/* Within a row at y: the to-do square, the to-do title, the event time and the event title. */
static inline TBRect tb_main_mark(int y) { TBRect r = {TB_CORE_X0 + TB_TODO_MARK_DX, (int16_t)(y + TB_TODO_MARK_DY), TB_TODO_MARK, TB_TODO_MARK}; return r; }
static inline TBRect tb_main_todo(int y) { TBRect r = {TB_MAIN_TODO_X, (int16_t)y, TB_CORE_X1 - TB_MAIN_TODO_X, TB_TEXT_H}; return r; }
static inline TBRect tb_main_time(int y) { TBRect r = {TB_MAIN_TIME_X, (int16_t)y, TB_TIME_W, TB_TEXT_H}; return r; }
static inline TBRect tb_main_event(int y) { TBRect r = {TB_MAIN_EVENT_X, (int16_t)y, TB_CORE_X1 - TB_MAIN_EVENT_X, TB_TEXT_H}; return r; }

/* Chips: widths in priority order (highest first). Each gets its left x, or -1 when dropped. date_w is the drawn width of
 * the date at the left (0 when the date is off). Returns how many were placed. */
static inline unsigned tb_chips_pack(const int *w, unsigned n, int date_w, int *x)
{
  int right = TB_CORE_X1, budget = TB_CHIP_ZONE, left = TB_CORE_X0 + (date_w > 0 ? date_w + TB_CHIP_GAP : 0);
  unsigned placed = 0;
  for (unsigned i = 0; i < n; i++) {
    x[i] = -1;
    if (w[i] <= budget) {
      right -= w[i];
      x[i] = right;
      right -= TB_CHIP_GAP;
      budget -= w[i] + TB_CHIP_GAP;
      placed++;
    } else if (left + w[i] <= TB_CHIP_LEFT_END) {
      x[i] = left;
      left += w[i] + TB_CHIP_GAP;
      placed++;
    }
  }
  return placed;
}

/* Tile (icon over label) in a 2x4 cell. */
static inline TBRect tb_tile_icon(TBRect c) { TBRect r = {(int16_t)(c.x + (c.w - TB_ICON_PX) / 2), (int16_t)(c.y + TB_TILE_ICON_DY), TB_ICON_PX, TB_ICON_PX}; return r; }
static inline TBRect tb_tile_label(TBRect c) { TBRect r = {c.x, (int16_t)(c.y + TB_TILE_LABEL_DY), c.w, TB_TEXT_H}; return r; }

/* The frames: where the left label (title or name), the right label and the pager go. A full-frame page has no status row
 * (its title and right label are not drawn: -1). */
#define TB_NAME_Y 14                     /* name row: title / item name and the right label */
#define TB_PAGER_Y_FULL 16
#define TB_PAGER_Y_NAME 26
static inline int tb_frame_pager_y(unsigned frame)
{
  return frame == TB_FRAME_FULL ? TB_PAGER_Y_FULL : frame == TB_FRAME_NAME ? TB_PAGER_Y_NAME : TB_PAGER_Y;
}
static inline int tb_frame_label_y(unsigned frame)
{
  return frame == TB_FRAME_FULL ? -1 : frame == TB_FRAME_NAME ? TB_NAME_Y : TB_STATUS_Y;
}
/* Tile shapes, by cell size. 106 x 74 (2x4): the plain tile, name centred under the icon. 224 wide (2x2, 4x2): icon at
 * the left, name after it, both centred in the cell's height. 144 x 56 (3x3): the plain tile, tighter. 106 x 65 or 66
 * (Main's slots): the plain tile as in 2x4. 106 x 36 (4x4): the icon only (the name goes to the name row). The caret
 * (24 x 3) sits under the name, or under the icon when there is no name. */
#define TB_CARET_W 24
#define TB_CARET_H 3
#define TB_WIDE_MIN 200                  /* a cell this wide takes the wide shape */
#define TB_WIDE_NAME_DX 34
#define TB_WIDE_NAME_W 190
#define TB_ICON_ONLY_MAX_H 40            /* a cell this low (and narrow) is drawn as an icon only */
#define TB_ICON_ONLY_DY 3
#define TB_ICON_ONLY_CARET_DY 30
#define TB_TILE_CARET_DY 63
#define TB_TILE_LOW_H 65                 /* a named tile in a cell lower than this (3x3: 56 px; Main's are 65 or more) is drawn tighter: */
#define TB_TILE_LOW_ICON_UP 6            /* its icon this much higher, */
#define TB_TILE_LOW_NAME_UP 11           /* its name and its caret this much */
#define TB_GROUP_BAR_DY 6                /* a column's bar: 6 px above its top cell */
#define TB_ROW_BAR_X 30                  /* a row's bar: at x 30 */
enum { TB_SHAPE_TILE, TB_SHAPE_WIDE, TB_SHAPE_ICON };
typedef struct { uint8_t kind; bool centred, named; TBRect icon, name, caret; } TBTileShape;
static inline TBTileShape tb_tile_shape(TBRect c)
{
  TBTileShape s;
  if (c.w >= TB_WIDE_MIN) {
    int iy = c.y + (c.h - TB_TEXT_H) / 2;
    s.kind = TB_SHAPE_WIDE; s.centred = false; s.named = true;
    s.icon = (TBRect){c.x, (int16_t)(iy + 2), TB_ICON_PX, TB_ICON_PX};
    s.name = (TBRect){(int16_t)(c.x + TB_WIDE_NAME_DX), (int16_t)iy, TB_WIDE_NAME_W, TB_TEXT_H};
    s.caret = (TBRect){(int16_t)(c.x + TB_WIDE_NAME_DX), (int16_t)(iy + 26), TB_CARET_W, TB_CARET_H};
  } else if (c.h <= TB_ICON_ONLY_MAX_H) {
    int ix = c.x + (c.w - TB_ICON_PX) / 2;
    s.kind = TB_SHAPE_ICON; s.centred = false; s.named = false;
    s.icon = (TBRect){(int16_t)ix, (int16_t)(c.y + TB_ICON_ONLY_DY), TB_ICON_PX, TB_ICON_PX};
    s.name = (TBRect){0, 0, 0, 0};
    s.caret = (TBRect){(int16_t)ix, (int16_t)(c.y + TB_ICON_ONLY_CARET_DY), TB_CARET_W, TB_CARET_H};
  } else {
    s.kind = TB_SHAPE_TILE; s.centred = true; s.named = true;
    TBRect ic = c, nc = c;
    if (c.h < TB_TILE_LOW_H) { ic.y = (int16_t)(c.y - TB_TILE_LOW_ICON_UP); nc.y = (int16_t)(c.y - TB_TILE_LOW_NAME_UP); }
    s.icon = tb_tile_icon(ic);
    s.name = tb_tile_label(nc);
    s.caret = (TBRect){(int16_t)(c.x + (c.w - TB_CARET_W) / 2), (int16_t)(nc.y + TB_TILE_CARET_DY), TB_CARET_W, TB_CARET_H};
  }
  return s;
}
/* The group mark of a column (24 x 3, centred over the column's top cell, 6 px above it) or of a row (3 x 24 at x 30,
 * centred on the row's cell). */
static inline TBRect tb_column_bar(TBRect top_cell)
{
  TBRect r = {(int16_t)(top_cell.x + (top_cell.w - TB_CARET_W) / 2), (int16_t)(top_cell.y - TB_GROUP_BAR_DY), TB_CARET_W, TB_CARET_H};
  return r;
}
static inline TBRect tb_row_bar(TBRect cell)
{
  TBRect r = {TB_ROW_BAR_X, (int16_t)(cell.y + (cell.h - TB_CARET_W) / 2), TB_CARET_H, TB_CARET_W};
  return r;
}

/* Pager arrow heads: the chev-left / chev-right mark (3x5 doubled, 6x10). Left: its box at (x of the first mark - 14,
 * pager y - 3); right: at (x of the last mark + 10, pager y - 3). */
#define TB_CHEV_W 6
#define TB_CHEV_H 10
#define TB_CHEV_LEFT_DX 14
#define TB_CHEV_RIGHT_DX 10
#define TB_CHEV_DY 3
static inline int tb_chev_left_x(int nl, int nr) { int w; return tb_pager_x(nl, nr, -nl, &w) - TB_CHEV_LEFT_DX; }
/* The head's distance of 10 px is from a 4 px dot's x; when the last mark is Main's 12 px bar (no page on the right) the head goes the
 * same 6 px past the bar's end instead of into it. */
static inline int tb_chev_right_x(int nl, int nr) { int w, x = tb_pager_x(nl, nr, nr, &w); return x + w - TB_PAGER_DOT + TB_CHEV_RIGHT_DX; }
/* The edge stops. Every stop: no status row, the pager at y 30, a hint centred in x 40..500 with its text box top at y 60,
 * and the large arrow head (edge-left / edge-right doubled, 16x32) at (20, 108) on the left, (504, 108) on the right. */
#define TB_EDGE_HINT_Y 60
#define TB_EDGE_ARROW_W 16
#define TB_EDGE_ARROW_H 32
#define TB_EDGE_ARROW_Y 108
#define TB_EDGE_ARROW_LX 20
#define TB_EDGE_ARROW_RX 504
#define TB_ICON48 48                     /* the 4x icon table: a 12x12 icon four times */
/* Brightness: the sun at (150, 108); "Brightness" at (212, 104); the level 12 px after it; the 178x4 bar at (212, 144),
 * radius 2; the auto hint (optional) 12 px after the level and one line centred at y 164. */
#define TB_EDGE_SUN_X 150
#define TB_EDGE_SUN_Y 108
#define TB_EDGE_LABEL_X 212
#define TB_EDGE_LABEL_Y 104
#define TB_EDGE_GAP 12
#define TB_EDGE_BAR_Y 144
#define TB_EDGE_BAR_H 4
#define TB_EDGE_BAR_R 2
#define TB_EDGE_AUTO_Y 164
/* Open: the icon at (246, 100), the name centred at y 160. Click only: the icon at (246, 96), the name at y 152. */
#define TB_EDGE_ICON_X 246
#define TB_EDGE_OPEN_ICON_Y 100
#define TB_EDGE_OPEN_NAME_Y 160
#define TB_EDGE_CLICK_ICON_Y 96
#define TB_EDGE_CLICK_NAME_Y 152

/* The second layer's pager: the first page a double bar (layer-bar, 6x3 doubled: 12x6) at y - 1, the up arrow head
 * (chev-up, 5x3 doubled: 10x6) with its box at (x of the first mark - 20, y - 1), at track. */
#define TB_LAYER_BAR_W 12
#define TB_LAYER_BAR_H 6
#define TB_LAYER_BAR_DY 1
#define TB_CHEV_UP_W 10
#define TB_CHEV_UP_H 6
#define TB_CHEV_UP_DX 20
#define TB_CHEV_UP_DY 1
/* Main's last stop: its 24 px icon at x 40 and its name at x 70 (at most 150 px, to the 180 px left label's end); the
 * caret 24x3 under the name; on a full-frame page a black plate over the whole board, with the stop
 * (or "Did not open") in its middle: a smaller plate cuts through a tile's name or icon on one grid or another. */
#define TB_LAST_ICON_X 40
#define TB_LAST_NAME_X 70
#define TB_LAST_NAME_W 150
#define TB_LAST_GAP (TB_LAST_NAME_X-TB_LAST_ICON_X-TB_ICON_PX)   /* 6 px from the icon's cell to the name */
#define TB_CARET_UNDER 26                /* a caret's top under a text box's top (as the wide tile's) */
#define TB_PLATE_W TB_W
#define TB_PLATE_H TB_H
#define TB_PLATE_X ((TB_W-TB_PLATE_W)/2)
#define TB_PLATE_Y ((TB_H-TB_PLATE_H)/2)
/* The schedule list: "Schedule n" in the status row, four rows from y 62 at a 38 px pitch, the time in a 60 px column at
 * x 40, the title from x 112 to x 500, and with more than four events a 3 px track bar at x 506 from y 62 to 204. */
#define TB_SLIST_ROWS 4
#define TB_SLIST_Y0 62
#define TB_SLIST_PITCH 38
#define TB_SLIST_TITLE_X 112
#define TB_SLIST_BAR_X 506
#define TB_SLIST_BAR_W 3
#define TB_SLIST_BAR_Y0 62
#define TB_SLIST_BAR_Y1 204
#define TB_SLIST_THUMB_MIN 8
/* A selected data block's caret: 4 px under its label's 24 px line, so at the label's text box top + 28. */
#define TB_DATA_CARET_DY 28
/* Two-line and row blocks: a two-line block (label, then the line) needs 224 x 74 ("M and wider"); a row form needs 200 px; the
 * line of a two-line block sits at y + 40. */
#define TB_TWO_LINE_W 200
#define TB_TWO_LINE_H 70
#define TB_BLOCK_LINE_DY 40
/* The x that centres a text w px wide in the core (x 40..500). */
static inline int tb_core_centre_x(int w) { return TB_CORE_X0 + (TB_CORE_W - w) / 2; }
#endif
