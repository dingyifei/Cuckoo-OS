#ifndef TIO_BOARD_RECORD_H
#define TIO_BOARD_RECORD_H
/* A layout of the dashboard on the glasses as the phone edits it, and the way from and to the glasses' own record. Pure C,
 * nothing allocates. The rules and the numbers are the glasses' own: the headers in board/ are copies of the firmware's, byte
 * for byte, and tb_record_check in board/tb_check.h is the one checker of both sides.
 *
 * Every byte that a checked record may choose has a field here, also what no page of the app shows, so reading a layout and
 * writing it back gives the same bytes. The rest is derived: magic, version, counts, the reserved zeros and the CRC; the
 * generation (bytes 20 to 23) is an argument of the encoder.
 *
 * Past its counts a layout holds zeros: decode, default and every edit below keep it so, and memcmp compares two of them. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "board/tb_mainlay.h"

typedef struct { uint8_t grid, title, status, n; TBBlock block[TB_REC_BLOCKS_MAX]; } TIOBoardPage;
typedef struct {
  uint16_t items;                                                   /* Main's switches (TB_ITEM_*); first, so that nothing is padded */
  uint8_t flags, beyond_l[2], beyond_r[2], beyond_l2[2], edge[2];   /* the header; each beyond is kind, arg */
  uint8_t main_mode, soon, clock[4], slot[2][TB_REC_SLOT_BYTES];    /* Main; the clock is style, size, position, format */
  uint8_t nl, nr, n2;
  TIOBoardPage left[TB_REC_SIDE_MAX], right[TB_REC_SIDE_MAX];       /* left: left-most first; right: next to Main first */
  TIOBoardPage layer2[TB_REC_LAYER2_MAX], main_page;                /* main_page: only with main_mode 1 */
} TIOBoardLayout;
enum { TIO_SIDE_LEFT, TIO_SIDE_RIGHT };

/* Writes the record and returns its length, 0 when the glasses would refuse it: then *code is the checker's reason (TB_CHK_*),
 * *off the byte it stopped at, and out holds nothing usable. Counts and cells that do not fit their field are refused before a
 * byte is written. The only encoder. code and off may be NULL. */
size_t tio_board_encode(const TIOBoardLayout *l, uint32_t gen, uint8_t out[TB_REC_MAX], unsigned *code, size_t *off);
/* Reads a record that the checker takes; else false, with the reason as above, and *l as it was. */
bool tio_board_decode(const uint8_t *rec, size_t n, TIOBoardLayout *l, unsigned *code, size_t *off);
/* The layout built into the glasses. */
void tio_board_default(TIOBoardLayout *l);
/* The same layout: equal but for the generation and the CRC. */
bool tio_board_same(const uint8_t *a, size_t na, const uint8_t *b, size_t nb);

/* Which part of the layout a byte of its record belongs to, for the offset of a refusal. page counts from 0 in the order of the
 * layout's own array; block -1 is the page itself. For TIO_AT_MAIN_BLOCKS block is the slot, 0 or 1. TIO_AT_LAYOUT: no one part
 * (counts, magic, reserved bytes, Main's mode, the CRC, or an offset outside). */
enum { TIO_AT_LAYOUT, TIO_AT_CONTROLS, TIO_AT_CLOCK, TIO_AT_ITEMS, TIO_AT_MAIN_BLOCKS, TIO_AT_LEFT, TIO_AT_RIGHT, TIO_AT_LAYER2,
       TIO_AT_MAIN_PAGE };
typedef struct { uint8_t at, page; int8_t block; } TIOBoardPlace;
TIOBoardPlace tio_board_place(const uint8_t *rec, size_t n, size_t off);

/* The layout shows calendar events somewhere: the next event, the schedule list or the countdown. */
bool tio_board_uses_schedule(const TIOBoardLayout *l);
/* It shows to-dos somewhere: the to-do list, or the first one. The tile that opens To-do is none of them. */
bool tio_board_uses_todos(const TIOBoardLayout *l);
/* The clock Main draws for the layout. Another one than l->clock names: the glasses do not draw that style
 * and size at that position. The glasses measure solid, thin and hollow themselves; for those it goes by what they measured (BoardClockBox.h). */
TBClockPick tio_board_clock_drawn(const TIOBoardLayout *l);

/* Edits. Each one refuses what the glasses would refuse and then changes nothing, so a layout that encodes still does. side is
 * TIO_SIDE_LEFT or TIO_SIDE_RIGHT, i the index in that side's array. */
/* A new page at the outer end of a side: no blocks, no name, the time as its label. Returns its index, -1 when the side is full
 * or the grid unknown. */
int tio_board_page_add(TIOBoardLayout *l, int side, unsigned grid);
bool tio_board_page_remove(TIOBoardLayout *l, int side, int i);
/* Afterwards the page has the index `to`. */
bool tio_board_page_move(TIOBoardLayout *l, int side, int from, int to);
/* The block may stand on the page: inside the grid, a known kind with a good arg, large enough, room for one more, and on no other
 * block. except: the index of a block that it takes the place of, -1 for none. */
bool tio_board_block_ok(const TIOBoardPage *page, const TBBlock *b, int except);
/* Adds the block (replace -1) or puts it in the place of the block with that index. */
bool tio_board_block_put(TIOBoardPage *page, const TBBlock *b, int replace);
bool tio_board_block_remove(TIOBoardPage *page, int i);
#endif
