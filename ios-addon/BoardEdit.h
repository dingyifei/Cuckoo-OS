#import <Foundation/Foundation.h>
#include "BoardRecord.h"
/* The rules by which the Dashboard pages change a layout: which blocks fit where and how much room they take, what happens to them when a
 * page gets another grid, which clocks can be chosen, and what the switches of Main mean. Pure functions on the layout of BoardRecord.h;
 * the glasses' own headers decide what is allowed. An edit that is refused changes nothing, and a layout that encodes still does after
 * every edit. Parts that no page of the app shows are never touched. */

#pragma mark Blocks of a page

/* The least height of a list: its title and three rows, 144 px. The glasses take one of 104 px too (TB_LIST_MIN_H) and draw as many rows as
 * end before the next grid row, so a smaller one is kept where a layout has it, and not offered. */
#define TIO_BOARD_LIST_H (TB_LIST_ROW0_DY + TB_LIST_PITCH * (TB_LIST_ROWS - 1) + TB_TEXT_H)
/* The kinds a page offers besides apps and actions, in the order of the list. The count of notifications has nothing to show yet and is
 * not among them. */
enum { TIO_BOARD_INFO_KINDS = 8 };
extern const uint8_t tio_board_info_kinds[TIO_BOARD_INFO_KINDS];
/* An information block may cover several cells; an app and an action take one. */
bool tio_board_is_info(unsigned type);
/* The least rows and columns a kind needs in a grid. */
void tio_board_need(unsigned grid, unsigned type, unsigned *rows, unsigned *cols);
/* The index of the block that covers a cell, -1 for an empty cell. */
int tio_board_block_at(const TIOBoardPage *page, unsigned row, unsigned col);
/* Where a block of this kind goes when it is chosen for a cell: the smallest place that covers the cell and meets no block but the one
 * with the index `replace` (-1 for none). Of a size's places the one that reaches up least, then left least. False: no room. */
bool tio_board_fit(const TIOBoardPage *page, unsigned row, unsigned col, int replace, unsigned type, unsigned arg, TBBlock *out);
/* Chooses a block for a cell, in the place of the one that covers it. The same block again stays as it is, a clock with its style. */
bool tio_board_choose(TIOBoardPage *page, unsigned row, unsigned col, unsigned type, unsigned arg);
/* The sizes an information block can take here, one place for each, smallest first; its own size and place are always among them.
 * Returns how many; 1 for an app or an action. */
unsigned tio_board_sizes(const TIOBoardPage *page, int i, TBBlock out[TB_REC_BLOCKS_MAX]);
bool tio_board_resize(TIOBoardPage *page, int i, unsigned rows, unsigned cols);
/* Whether the clock block with this index shows the style, TB_STYLE_MAIN being "as Main": else the glasses draw another one, for lack of
 * room. */
bool tio_board_block_clock_ok(const TIOBoardPage *page, int i, unsigned style);
bool tio_board_block_clock_set(TIOBoardPage *page, int i, unsigned style);

#pragma mark Pages

/* The page with another grid, in *to (not the same page). A block keeps its top left cell and its size where it can; the others take the first
 * free place, in reading order, with the least they need if their size has none. Only when a block would be lost that way: information blocks
 * take the least they need from the start, then also choose before the tiles, as long as fewer blocks are lost, and one whose own size still
 * fits in the end has it again. Blocks that all have room in the new grid all stay. Returns how many found no place and are gone. Name, label
 * and selection stay, but a page without a label shows the time once it goes from a grid without a row for it to one that has the row. */
unsigned tio_board_regrid(const TIOBoardPage *page, unsigned grid, TIOBoardPage *to);
/* Takes a page to another place, also across Main; `to` is its index afterwards. Refused when the other side is full. */
bool tio_board_page_place(TIOBoardLayout *l, int side, int from, int toSide, int to);
/* One step to the left (-1) or right (1) as the glasses show the pages, across Main at the inner end. *side and *i follow the page. */
bool tio_board_page_step(TIOBoardLayout *l, int *side, int *i, int by);

#pragma mark Main

/* The clock's size as drawn: a small clock exists only at the top, elsewhere it is a medium one. */
unsigned tio_board_clock_size(const TIOBoardLayout *l);
/* Whether the glasses draw this style and size at a position. */
typedef enum { TIO_BOARD_CLOCK_OK, TIO_BOARD_CLOCK_NO_SIZE /* the style does not come in this size */, TIO_BOARD_CLOCK_TOO_WIDE } TIOBoardClockFit;
TIOBoardClockFit tio_board_clock_fit(unsigned style, unsigned size, unsigned pos);
/* False: refused. *resized: the size changed too, because the new style or position does not take the old one. At the top the glasses draw
 * a small pixel clock whatever the style and size are: these two stay as they are for the next position, and cannot be set there. */
bool tio_board_set_clock_style(TIOBoardLayout *l, unsigned style, bool *resized);
bool tio_board_set_clock_size(TIOBoardLayout *l, unsigned size);
bool tio_board_set_clock_position(TIOBoardLayout *l, unsigned pos, bool *resized);
bool tio_board_clock_shown(const TIOBoardLayout *l);
void tio_board_set_clock_shown(TIOBoardLayout *l, bool on);
bool tio_board_clock_24h(const TIOBoardLayout *l);
void tio_board_set_clock_24h(TIOBoardLayout *l, bool on);
/* One of Main's switches, TB_ITEM_*. The date is on only when no other setting of the layout hides it, as the glasses draw it. */
bool tio_board_item(const TIOBoardLayout *l, unsigned item);
void tio_board_set_item(TIOBoardLayout *l, unsigned item, bool on);
/* The minutes before an event at which the countdown starts, 0 for off. Off keeps the minutes in the layout. */
unsigned tio_board_countdown(const TIOBoardLayout *l);
bool tio_board_set_countdown(TIOBoardLayout *l, unsigned minutes);

#pragma mark Controls

/* What can lie past the last page of a side: TB_BEYOND_* and the app, in the order of the list. */
enum { TIO_BOARD_ENDS = 11 };
extern const uint8_t tio_board_ends[TIO_BOARD_ENDS][2];
bool tio_board_set_end(TIOBoardLayout *l, int side, unsigned kind, unsigned arg);
/* A long press goes back to the last app; else to Main. */
bool tio_board_hold_last_app(const TIOBoardLayout *l);
void tio_board_set_hold_last_app(TIOBoardLayout *l, bool on);

/* A click on Main opens the second layer's pages; else the app list. Only a layout that has such pages can choose. */
bool tio_board_click_more(const TIOBoardLayout *l);
bool tio_board_set_click_more(TIOBoardLayout *l, bool on);

/* Parts that this app keeps and does not change: a second layer, blocks on Main, a Main arranged by hand. */
bool tio_board_has_kept_parts(const TIOBoardLayout *l);
