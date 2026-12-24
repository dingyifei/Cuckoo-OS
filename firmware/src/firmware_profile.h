#ifndef TIO_FIRMWARE_PROFILE_H
#define TIO_FIRMWARE_PROFILE_H
/* Seen by every firmware compile (build.py force-includes this file). Stock layout facts live in stock_layout.h. */
#include "stock_layout.h"
/* The board system (src/board-emu-v2: the dashboard board with its built-in layout, its live items, selection, the edge
 * stops, the clock and the last-app hold, and its glue in nav_service.c, focus-v1, menu10.c, remote_native.c and
 * trampolines.S). 1: compiled, in a device tree and in an emuOnly tree alike. Setting it to 0 does not make a board-free
 * image: build-inputs.json still lists the board sources (which refuse to compile without it) and the board's patch sites;
 * a board-free build would need those removed too. */
#ifndef TIO_BOARD
#define TIO_BOARD 1
#endif
/* The 16 px font of RayNeo's own pages at text size Medium (src/font-v1/font_test.c tft_text_size). 1: our 16 px font, as at 18 and
 * 20 px. 0: RayNeo's own. Small has the 12 px font there in both. */
#ifndef TIO_STOCK16_PIXEL
#define TIO_STOCK16_PIXEL 1
#endif
/* The tuner page (src/tuner-v1) and its menu tile. It needs the microphone session of stock 1.0.7.22, so only that base has
 * it; menu-grid-v2/tile_config.h takes its tile model from this. */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TIO_TUNER 1
#else
#define TIO_TUNER 0
#endif
/* The board's stored record: the TBS:/TBR: message family, the bank files (turbo_board_v1_0/1.cfg), their load and save and
 * the session token. In every build that has the board. The test token, the open gate, the test strips and the trace lines
 * are for an emuOnly tree only (tb_switches.h refuses them elsewhere). */
#if TIO_BOARD
#define TIO_BOARD_STORE 1
#else
#define TIO_BOARD_STORE 0
#endif
/* The launcher's ViewManager for every module user, through tio_view_manager(): the stock ViewManager
 * singleton (link.ld tio_view_manager_global, a table row on 1.0.6.11 and 1.0.7.22 alike), on every base. 1.0.7.22 keeps
 * no Launcher global, so no base reads one. */
#ifndef __ASSEMBLER__
extern void *volatile tio_view_manager_global;
static inline void *tio_view_manager(void){return tio_view_manager_global;}
#endif
#endif
