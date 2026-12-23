/* One page of a dashboard layout as the glasses draw it, in bytes: 540 x 220, one byte per pixel, the green level.
 *
 * BoardLens.c compiles the glasses' own drawing code (firmware/src/board-emu-v2/tb_blocks.c and tb_main.c) over a plain byte
 * canvas, with the glasses' own font tables, so a tile, a line or a chip is where the glasses put it. The data is an example,
 * fixed here; only the time, the battery and the language are the caller's.
 *
 * Three clock styles (solid, thin, hollow) are drawn on the glasses in RayNeo's own font, which the phone does not have. They are
 * not in the picture: the result says where each goes, and the caller draws it. */
#ifndef TIO_BOARDLENS_H
#define TIO_BOARDLENS_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum { TIO_BOARD_LENS_W = 540, TIO_BOARD_LENS_H = 220, TIO_BOARD_LENS_CLOCKS = 16 };
/* What the example shows: nothing going on; an event about to start, the focus timer, music and a recording; a route. */
enum { TIO_BOARD_LENS_IDLE, TIO_BOARD_LENS_BUSY, TIO_BOARD_LENS_ROUTE };

typedef struct {
    int64_t now;                  /* local seconds since 1970 */
    uint8_t zh, scene;            /* 1: the glasses are set to Chinese; TIO_BOARD_LENS_IDLE, _BUSY or _ROUTE */
    uint8_t level, charging;      /* the battery: 0 to 100, more is "not known" */
} TIOBoardLensWant;

/* A clock that the caller draws: the box of the digits, the outline of a hollow one included. */
typedef struct {
    int16_t x, y, w, h;
    char text[6];                 /* "13:47", or "1:47" on a 12-hour clock: that one ends at the box's right edge */
    uint8_t style, size, gray;    /* TB_STYLE_* and TB_SIZE_* of tb_strip.h, and the level to draw it at */
} TIOBoardLensClock;

typedef struct {
    /* Main only, else 0: the lines and chips that are drawn, and those that are switched on and have something to show now. One bit each,
     * TB_ML_LINE_BIT and TB_ML_CHIP_BIT of tb_mainlay.h. A bit in wanted that is not in shown found no room. While the route rule hides
     * the other lines, they are not wanted; a line that is drawn as its chip is wanted as that chip. */
    uint16_t shown, wanted;
    uint8_t clocks;               /* how many of clock[] are filled */
    TIOBoardLensClock clock[TIO_BOARD_LENS_CLOCKS];
    bool ok;                      /* the same as the return value */
} TIOBoardLensResult;

/* Draws page (-3 the left-most to 3 the right-most, 0 Main) of a layout record into gray, black where nothing is. False, and all black,
 * for a record that the glasses would refuse and for a page that it does not have. Main thread only: the example is kept in statics. */
bool tio_board_lens_draw(const uint8_t *record, size_t length, int page, const TIOBoardLensWant *want,
                         uint8_t gray[TIO_BOARD_LENS_H * TIO_BOARD_LENS_W], TIOBoardLensResult *out);
/* The words the glasses draw, in English or Chinese: the name on the tile of a shortcut or an action (type and arg of a block, tb_strip.h), and a
 * page's name (TB_TITLE_*). Empty for anything else. */
const char *tio_board_lens_tile_name(unsigned type, unsigned arg, bool zh);
const char *tio_board_lens_page_name(unsigned title, bool zh);
#endif
