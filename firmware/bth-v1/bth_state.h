#ifndef TIO_BTH_STATE_H
#define TIO_BTH_STATE_H
/* The head-motion module's state on the Bluetooth core (nuttx_bth.bin): a u32 enable word, the u64 time of the last
 * "motion seen" and the previous window's latest accel sample (3 x f32). Where it lives depends on the stock base.
 *
 * Stock 1.0.6.11: 24 bytes of BTH RAM, [0x2304e528, 0x2304e540), directly above stock's .bss. No stock code, pool or
 * data word points into it (re/M3-STATIC.md, Block E e2-img.md §2); the next referenced address is 0x2304e540. The
 * build moves stock's .bss clear-end literal from 0x2304e528 to 0x2304e540 (edit "Hook state cleared at boot"), so
 * stock's own reset path zeroes these words at every boot: the hook is off after every boot and nothing is ever
 * stored.
 *
 * Stock 1.0.7.22 (since TMG27, owner decision 1 of 2026-12-16: the worn lock is folded + head motion; build-inputs.json
 * bth block, its two raw edits are the literal moves below). The placement still needs the emulator write watch (no
 * stock writer in either window) and the owner's device check C18; if the watch shows a stock writer, the tree ships
 * without the bth block and the lock stops offering head motion (lock_native.c LOCK_MOTION). Private notes
 * headmotion-1/_SYNTHESIS.md §3 and PORT-BTH-10722.md. The old interval is inside stock's new .bss clear [0x230105b8, 0x2304e8d8), so the state is split:
 *  - the enable word in the 8-byte pad [0x2304e8d8, 0x2304e8e0) between stock's .bss end and trace ring A. The build
 *    moves the .bss clear-end literal from 0x2304e8d8 to 0x2304e8e0, so stock's reset path zeroes it at every boot and
 *    the hook is off after every boot, as on 1.0.6.11;
 *  - the last-send time and the previous sample in [0x2304ea38, 0x2304ea4c), the first 20 of 24 bytes freed at the
 *    head of stock's heap: the build moves the heap-start literal from 0x2304ea38 to 0x2304ea50, so the allocator never
 *    hands these bytes out. Nothing clears them at reset, so the rx hook writes the last-send time (0) and the NaN
 *    previous sample at every "on", before it stores the enable word, and the body runs only while the enable word is
 *    nonzero (bth_motion.S): whatever these bytes hold after a boot is never read. */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define BTH_ON_CLEARS_LAST_SEND 1  /* "on" zeroes the last-send time: nothing else clears it on 1.0.7.22 */
#else
#define BTH_ON_CLEARS_LAST_SEND 0  /* stock's reset path zeroes it on 1.0.6.11 */
#endif
#ifndef BTH_STATE_HOST   /* the host test (tests/bth_motion_test.c) puts the state in its own memory */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define BTH_ENABLE 0x2304e8d8      /* u32: 0 = off (stock behaviour), 1 = on; written only by the rx hook; zeroed at reset */
#define BTH_PAD_END 0x2304e8e0     /* trace ring A starts here (stock literal at file 0x4180); the clear now ends here */
#define BTH_LAST_SEND 0x2304ea38   /* u64: BTH CLOCK_MONOTONIC microseconds of the last "motion seen" sent; 0 = none yet */
#define BTH_PREV 0x2304ea40        /* 3 x f32: the previous window's latest accel sample; NaN = none (set at "on") */
#define BTH_PREV_1 0x2304ea44
#define BTH_PREV_2 0x2304ea48
#define BTH_HEAD_END 0x2304ea50    /* the moved heap start: [0x2304ea38, 0x2304ea50) is ours, 0x2304ea4c.. unused */
#else
#define BTH_STATE_START 0x2304e528
#define BTH_LAST_SEND 0x2304e528   /* u64: BTH CLOCK_MONOTONIC microseconds of the last "motion seen" sent; 0 = none yet */
#define BTH_ENABLE 0x2304e530      /* u32: 0 = off (stock behaviour), 1 = on; written only by the rx hook */
#define BTH_PREV 0x2304e534        /* 3 x f32: the previous window's latest accel sample; NaN = none (set at "on") */
#define BTH_PREV_1 0x2304e538
#define BTH_PREV_2 0x2304e53c
#define BTH_STATE_END 0x2304e540
#endif
#endif
#define BTH_PREV_NAN 0x7fc00000    /* the f32 quiet NaN the rx hook writes into BTH_PREV at every "on" */
#endif
