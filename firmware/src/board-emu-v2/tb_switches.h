#ifndef TIO_TB_SWITCHES_H
#define TIO_TB_SWITCHES_H
/* EMU-ONLY board, stages 3a and 3b (BUILD-STAGE3.md Parts A and B): the compile switches of stage 3a and the clock test
 * strip switch of stage 3b, in one place so that board.c, the pure headers (tb_strip.h, tb_select.h, tb_clock.h) and the
 * host tests all see the same defaults. Stage 1 and 2 switches stay in board.h. Each switch below is one #ifndef default:
 * flipping it means changing that one line (build.py has no extra-define input), then a repin build.
 *
 * The rulings R1 to R4 of BUILD-STAGE3.md section A7 are built as the spec's defaults; the owner has not ruled on them yet
 * (OPEN-QUESTIONS.md OQ20 to OQ23). R5 (OQ24) is board.h's TB_TRACE, which stays 1. OQ25 (the plain zero for clock digits
 * only) is the generator's CLOCK_PLAIN_ZERO in tools/font_tables.py. */

/* A4: the test strip, a second built-in record with the Missing and Late test tiles and the open / click-only edge stops.
 * 0 (default): the built-in strip, and neither test id exists. 1: only for the TEST build (label EMU-ONLY-...-TEST). */
#ifndef TB_TEST_STRIP
#define TB_TEST_STRIP 0
#endif

/* Stage 3b, B6: the clock test strips (tb_strip.h). 0 (default): the built-in strip. 1 or 2: only for the clock test builds
 * (labels EMU-ONLY-...TESTC1 / ...TESTC2), Main and six pages of clock blocks, test record 1 or 2 of B6. */
#ifndef TB_TEST_CLOCKS
#define TB_TEST_CLOCKS 0
#endif
/* Both test strips replace the one compiled-in record, so at most one of them can be on. */
#if TB_TEST_STRIP && TB_TEST_CLOCKS
#error "TB_TEST_STRIP and TB_TEST_CLOCKS each replace the compiled-in strip: build at most one test strip"
#endif
#if TB_TEST_CLOCKS != 0 && TB_TEST_CLOCKS != 1 && TB_TEST_CLOCKS != 2
#error "TB_TEST_CLOCKS is 0, 1 or 2"
#endif

/* A6: the auto-brightness hint on the brightness edge stop ("Auto" after the level and "Holds until the light changes").
 * 0 (default): not drawn, and stock's auto-brightness reader is never called. 1: the edge stop reads stock's
 * DisplayMonitor auto-brightness getter (link.ld stock_auto_brightness; no arguments, a preference read of key 0x20 that
 * returns 1 when the read fails) at each build of a brightness stop. */
#ifndef TB_BRIGHT_AUTO_HINT
#define TB_BRIGHT_AUTO_HINT 0
#endif

/* R1 (OQ20): one encoding of the selection mode. 1 (default): header and page both read 1 column, 2 row, 3 item; 0 is
 * "the default" (in the header: column). 0: stage 2's two encodings (header 0 column, 1 row, 2 item, 3 column). */
#ifndef TB_MODE_ONE_ENCODING
#define TB_MODE_ONE_ENCODING 1
#endif

/* R2 (OQ21): on a name-row page, the name row is empty while a column (a group of two or more) is selected and no item.
 * 1 (default): empty. 0: stage 2, the page title stays (the column bar then sits under it: "Apps_"). */
#ifndef TB_NAME_ROW_EMPTY
#define TB_NAME_ROW_EMPTY 1
#endif

/* R3 (OQ22): an app on top that the board did not open keeps the selection. 1 (default): only the board's own launch
 * (tail byte `opened`) returns the board to the page level, at the show that follows or, for a stock app (whose return
 * runs no show), at the probe's "opened" or the tick that sees that app on top. 0: stage 2, the tick clears the selection
 * whenever any app is on top and no launch is watched, and every show clears it. */
#ifndef TB_KEEP_SEL_FOREIGN
#define TB_KEEP_SEL_FOREIGN 1
#endif

/* R4 (OQ23): a screen off-and-on inside one tick keeps the page and the selection. 0 (default): left alone; the tick
 * (1 s) catches the idle screen-off. 1: the other choice, a 250 ms check: the tick itself runs every 250 ms (the probe
 * timer does not run outside a launch, a message or an edge stop, so it cannot carry the check). */
#ifndef TB_SCREEN_OFF_FAST
#define TB_SCREEN_OFF_FAST 0
#endif
#if TB_SCREEN_OFF_FAST && !defined(TB_TICK_MS)
#define TB_TICK_MS 250u
#endif

#endif
