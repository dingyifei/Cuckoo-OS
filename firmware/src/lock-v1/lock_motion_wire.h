#ifndef TIO_LOCK_MOTION_WIRE_H
#define TIO_LOCK_MOTION_WIRE_H
/* The two neck-monitor messages the head-motion signal adds (docs/lock-design.md §7). Shared by the AP module
 * (lock-v1) and the Bluetooth-core module (bth-v1). Both ride stock's neck-monitor RPMsg envelope:
 * u16 type at +0, u16 zero at +2, u32 payload length at +4, payload at +8 (stock allocates 0x408 bytes).
 * Stock switches on the low byte of the type only; both types are free in both directions on 1.0.6.11
 * (read in the BTH and the AP rx tables). 1.0.7.22: the AP rx table grew from 0x35 to 0x49 entries and type
 * 0x0002 still takes the default (unsupported) target; the BTH rx switch and its unsupported types are in bth-v1/bth_profile.h.
 *
 * AP to BTH, "motion on": type 0x0008, length 8, payload u32 magic + u32 on (0 or 1). Sent fire-and-forget after
 * the phone's MOTION_ON; the BTH stores on != 0 in its enable word and replies nothing. A message of this type with
 * any other length or magic goes to stock's "unsupported type" path, as it does on stock.
 * BTH to AP, "motion seen": type 0x0002, length 12, payload u64 BTH monotonic microseconds + f32 sigma. At most one
 * per TIO_MOTION_SEEN_GAP_US, only while moving and only while enabled. */
#define TIO_MOTION_ON_TYPE 0x0008
#define TIO_MOTION_ON_LEN 8
#define TIO_MOTION_ON_MAGIC 0x314f4d54   /* "TMO1" */
#define TIO_MOTION_SEEN_TYPE 0x0002
#define TIO_MOTION_SEEN_LEN 12
#define TIO_NECK_MSG_BYTES 0x408         /* stock's envelope allocation */
/* The least time between two "motion seen" messages (bth-v1/bth_motion.c), in BTH monotonic microseconds. The worn
 * lock (lock_core.c tlk_motion) restarts its idle time at each message, so while worn and moving the glasses can lock
 * at most this long before the idle time is really over: the still allowance is idle time minus up to this gap.
 * 5 s keeps that error small (TMG14 to TMG26 used 30 s) at the cost of more messages (link
 * traffic, BTH and AP CPU); nothing else on either core depends on its value. */
#define TIO_MOTION_SEEN_GAP_US 5000000ull
#endif
