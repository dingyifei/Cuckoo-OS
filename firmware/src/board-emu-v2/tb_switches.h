#ifndef TIO_TB_SWITCHES_H
#define TIO_TB_SWITCHES_H
/* EMU-ONLY board, stages 3a and 3b (BUILD-STAGE3.md Parts A and B): the compile switches of stage 3a and the clock test
 * strip switch of stage 3b, in one place so that board.c, the pure headers (tb_strip.h, tb_select.h, tb_clock.h) and the
 * host tests all see the same defaults. Stage 1 and 2 switches stay in board.h. Each switch below is one #ifndef default:
 * flipping it means changing that one line (build.py's only extra-define input is --inject-twin, for TB_INJECT below), then
 * a repin build.
 *
 * The rulings R1 to R4 of BUILD-STAGE3.md section A7 are built as the spec's defaults; the owner has not ruled on them yet
 * (OPEN-QUESTIONS.md OQ20 to OQ23). R5 (OQ24) is board.h's TB_TRACE: 1 in an emuOnly tree, 0 in a device tree. OQ25 (the plain zero for clock digits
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
/* The test strips are part of the stored-record system (TIO_BOARD_STORE, firmware_profile.h): a device tree draws the
 * built-in strip only. */
#if (TB_TEST_STRIP || TB_TEST_CLOCKS) && !TIO_EMU_ONLY
#error "TB_TEST_STRIP and TB_TEST_CLOCKS are for an EMU-ONLY tree only: a device tree draws the built-in strip"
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
/* TMG23: link.ld no longer carries stock_auto_brightness (the default never calls it, and a release tree carries only the
 * stock addresses it uses, each with its rebase row). Turning the hint on needs that row back first. */
#if TB_BRIGHT_AUTO_HINT && !defined(TB_HOST_TEST)
#error "TB_BRIGHT_AUTO_HINT 1 needs link.ld stock_auto_brightness, which TMG23 does not carry"
#endif

/* TMG23 fault injection, for the acceptance lane only (manager's condition on the failure events 161 to 166: each reached
 * once in fault injection on a twin of the release image that differs only by this switch). 0 (default, the release):
 * nothing injected. N in 1..13: the failure behind pair N of board.c tb_fail_bit's order happens at its site, every time:
 *   1 161/1 the tail fill reads damaged (board stays stock)   2 162/1 the root box is not made   3 162/2 its delete callback
 *   4 162/3 the tick timer is not made   5 162/4 no strip   6 162/5 the page reads partial   7 163/1 no data copy
 *   8 163/2 no list copy (schedule list open)   9 164/1 an update on Main reads partial   10 164/2 a side update reads partial
 *   11 164/3 Main's walk reads partial   12 165/1 the stock 24 px font is missing at a root's death   13 166/1 the probe timer
 *   is not made (an open from the board).
 * Round 4 (the manager's ruling): a nonzero TB_INJECT compiles only in an emuOnly tree (TIO_EMU_ONLY, which build.py
 * defines from build-inputs.json emuOnly, the field the label rule uses) or in an explicit twin build: build.py
 * --inject-twin N passes -DTB_INJECT=N -DTB_INJECT_TWIN=N and gives the ZIP an INJECT name, never a release name, and
 * never on a repin. Anything else is refused twice: here, and at every site, where TB_INJ(k) carries a negative-size
 * array whenever the switch is not allowed at that point (so a TB_INJECT defined or changed after this header is refused
 * too). tests/board_release_switches_test.py checks in the gate that the committed tree preprocesses to 0 with build()'s
 * own flags in the pinned toolchain, and that every TB_INJ site carries the guard. */
#ifndef TB_INJECT
#define TB_INJECT 0
#endif
#if TB_INJECT < 0 || TB_INJECT > 13
#error "TB_INJECT is 0 (release) or 1..13"
#endif
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY
#define TB_INJ_EMU 1
#else
#define TB_INJ_EMU 0
#endif
#ifdef TB_INJECT_TWIN
#define TB_INJ_TWIN_N (TB_INJECT_TWIN)
#else
#define TB_INJ_TWIN_N 0
#endif
/* Allowed: nothing injected, an emuOnly tree, or the twin build of exactly this N. */
#define TB_INJ_ALLOWED (TB_INJECT == 0 || TB_INJ_EMU || TB_INJECT == TB_INJ_TWIN_N)
#if !TB_INJ_ALLOWED
#error "TB_INJECT is nonzero in a tree that is not emuOnly and not a build.py --inject-twin build of that N"
#endif
#define TB_INJ(k) ((TB_INJECT == (k)) + 0 * (int)sizeof(char[TB_INJ_ALLOWED ? 1 : -1]))

/* R1 (OQ20): one encoding of the selection mode. 1 (default): header and page both read 1 column, 2 row, 3 item; 0 is
 * "the default" (in the header: column). 0: stage 2's two encodings (header 0 column, 1 row, 2 item, 3 column). */
#ifndef TB_MODE_ONE_ENCODING
#define TB_MODE_ONE_ENCODING 1
#endif
/* Stage 4a (BUILD-STAGE4.md A3): once records are stored, their meaning must not depend on a build switch. */
#if !TB_MODE_ONE_ENCODING
#error "TB_MODE_ONE_ENCODING 0 is gone since stage 4a: a stored record has one encoding of the selection mode"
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

/* ---- stage 4a (BUILD-STAGE4.md A0, A5, A7): the stored record and its message family ----
 * The three switches below are read by global-remote-v1/remote_native.c (its store glue, inside #if TIO_BOARD_STORE) and
 * by tb_cfg.h. A device tree compiles no store (firmware_profile.h TIO_BOARD_STORE 0), so they do nothing there. The two
 * test switches are refused outside an EMU-ONLY tree, as the test labels are (build.py defines TIO_EMU_ONLY=1 only for an
 * emuOnly tree). */

/* A0: the replayed transfer. 0 (default): QUERY's token comes from tap_random(). 1: QUERY issues a fixed nonzero token
 * computed from the client id (tb_cfg_test_token), so replay frames written before the run can carry it. */
#ifndef TB_CFG_TEST_TOKEN
#define TB_CFG_TEST_TOKEN 0
#endif
#if TB_CFG_TEST_TOKEN && !TIO_EMU_ONLY
#error "TB_CFG_TEST_TOKEN 1 is for an EMU-ONLY tree only"
#endif

/* A0 item 3: the gate. 1 (default): every op of the board family is gated by tgr_runtime_allowed(), as the settings
 * families are; a refused op answers BLOCKED. 0: no gate (for an emulator run whose replay cannot open it). The OTA rule
 * (BEGIN, COMMIT and RESET answer BLOCKED while stock_pref_force_sync is set) holds either way. */
#ifndef TB_CFG_GATE
#define TB_CFG_GATE 1
#endif
#if !TB_CFG_GATE && !TIO_EMU_ONLY
#error "TB_CFG_GATE 0 is for an EMU-ONLY tree only"
#endif

/* A5, A-Q1: 1 (default): the board's first show creates the settings controller and loads the stored record
 * (tio_board_record_prepare). 0: the show does not; the board draws the default until the first board message (TBS:) makes
 * and loads the block. Difference from the spec (fix round 1, REVIEW-1 S2): the menu never makes the block (its control()
 * makes the controller only, and prepare keeps its two callers), so in the 0 variant a stored record waits for a board
 * message, not for the menu. */
#ifndef TB_CFG_EARLY_CONTROL
#define TB_CFG_EARLY_CONTROL 1
#endif

/* ---- stage 4b (BUILD-STAGE4.md B6) ---- */
/* The hold setting (header flags bit 5): when the remembered app opens. 1 (default): a 1 s hold at the page level arms, and
 * the app opens at the release (0x49). 0: it opens at the 1 s hold itself (OQ15's fallback, for a link where the release
 * event does not arrive). Either way the open is deferred to the probe's next run. Not a test switch: no EMU-ONLY rule. */
#ifndef TB_HOLD_ON_RELEASE
#define TB_HOLD_ON_RELEASE 1
#endif
#if TB_HOLD_ON_RELEASE != 0 && TB_HOLD_ON_RELEASE != 1
#error "TB_HOLD_ON_RELEASE is 0 or 1"
#endif

#endif
