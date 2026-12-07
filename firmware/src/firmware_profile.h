#ifndef TIO_FIRMWARE_PROFILE_H
#define TIO_FIRMWARE_PROFILE_H
/* Seen by every firmware compile (build.py force-includes this file). Stock layout facts live in stock_layout.h. */
#include "stock_layout.h"
/* The board system (src/board-emu-v2: the dashboard board with its built-in layout, its live items, selection, the edge
 * stops, the clock and the last-app hold, and its glue in nav_service.c, focus-v1, menu10.c, remote_native.c and
 * trampolines.S). 1: compiled, in a device tree and in an emuOnly tree alike. Setting it to 0 does not make a board-free
 * image: build-inputs.json still lists the board sources (which refuse to compile without it) and the board's patch sites;
 * a board-free build would need those removed too (round 1 N3). */
#ifndef TIO_BOARD
#define TIO_BOARD 1
#endif
/* The board's stored record: the TBS:/TBR: message family, the bank files (turbo_board_v1_0/1.cfg), their load and save,
 * the session token, and the test strips and test clocks. Only an emuOnly tree has it (build.py defines TIO_EMU_ONLY=1
 * only there); a device tree draws the built-in layout only, and a TBS: message gets no answer. */
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY && TIO_BOARD
#define TIO_BOARD_STORE 1
#else
#define TIO_BOARD_STORE 0
#endif
/* Stock launcher page object pointer (the page that holds the launcher ViewManager), a RAM global named in link.ld
 * (rebase table linkld row). */
#ifndef __ASSEMBLER__
extern void *tio_launcher_global;
#endif
#endif
