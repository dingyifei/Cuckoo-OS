#ifndef TIO_BTH_PROFILE_H
#define TIO_BTH_PROFILE_H
/* The stock-build facts the head-motion module's code depends on, one block per stock base. build.py passes the
 * TD_STOCK_* defines (stock_defines) to every BTH compile; a host test passes none and gets the 1.0.6.11 block.
 * The stock function addresses are in the base's link script (bth_link.ld, bth_link-1.0.7.22.ld), the state RAM in
 * bth_state.h. */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* Stock 1.0.7.22 (nuttx_bth.bin sha256 81ef7a3216f91e3e52450c8bf397fda9f1c1d746fe2fddc4e69c8b2935525392).
 * Neck rx switch at 0x0c0ac80c: ldrb r2,[r4]; cmp r2,#0x48; bhi to the unsupported log at 0x0c0ac860; tbb with 73
 * entries (0x38-0x47 unsupported, 0x48 is a new stock case; 0x08 is unsupported as on 1.0.6.11). Neck-monitor loop
 * 0x0c0c4eb8: both batch-reader calls pass the 0xd8-byte batch at sp + 0xf8 (0x0c0c5286, 0x0c0c57c2) and both reach
 * the clock_gettime BL at 0x0c0c52a8 in the same frame. The batch writer 0x0c0c3bc4 accesses the batch with the same
 * offsets as 1.0.6.11's 0x0c0be69c. */
#define BTH_RX_BOUND 0x48
#define BTH_BATCH 0xf8
#else
/* Stock 1.0.6.11: cmp r2,#0x37 at 0x0c0aa95a; the batch at the loop's sp + 0xf0 (0x0c0bfe0e, 0x0c0c034a). */
#define BTH_RX_BOUND 0x37
#define BTH_BATCH 0xf0
#endif
#endif
