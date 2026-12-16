#ifndef TIO_BATTERY_STOCK_H
#define TIO_BATTERY_STOCK_H
/* Stock functions the battery readout, the charge hold and the charge limit (battery-v1) call: the MAX17335 gauge
   driver's read path, the system tick, the charger type and the displayed level, nothing else. On 1.0.6.11 and
   1.0.7.22 they have the same instructions but for branch targets and literal words.
   The hold also has one entry trampoline, on the driver's keep-alive (trampolines.S hold_hook_keepalive); it never calls
   the keep-alive except through that trampoline's stock_keepalive.
   Each name is a link.ld symbol that entered the tree through the rebase table (REVIEWED_UNIVERSE_CHANGES addLinkld in
   tools/rebase_derive.py, addedCode in tests/rebase_independent_test.py). Static evidence only (decomp
   batt/READOUT-THREAD.md); nothing here was checked on a device.

   No write primitive, write-protect toggle or setter of this driver is bound, and tests/battery_readonly_test.py fails
   the build tree if a battery object references any stock symbol outside its allow-list.

   Thread: the read primitive takes no driver lock; its one write-then-read goes through i2c_writeread to the bes_i2c
   transfer, which holds the bus semaphore for the whole transfer. So a read from the UI thread cannot interleave with
   the gauge work queue's transfers. */
#include <stdbool.h>
#include <stdint.h>

/* The two device records the registrar filled (left: address 0x36 / 0x0b, right: 0x76 / 0x4b); NULL when that chip
   was not registered. */
extern void *gauge_dev_left(void);
extern void *gauge_dev_right(void);

/* False in ship mode (record byte 0x58 set) and for NULL. Stock's checked read wrapper refuses with -108 when this is
   false and reads otherwise; the module does the same. */
extern bool gauge_awake(void *dev);

/* max17335_read_reg: one write-then-read of register `reg`, 0x000..0x1ff (0x100..0x1ff go to the chip's second address), into
   *out, 2 bytes little-endian. 0 on success; negative errno otherwise (-22 for NULL arguments), *out untouched. */
extern int gauge_read_raw(void *dev,unsigned reg,uint16_t *out);

/* TMG19 charge hold: NuttX clock_systime_ticks, the system tick (100 us) as 64 bits in r0:r1; 0 when the timer is missing.
   No arguments, no lock; the gauge work-queue worker calls it itself. */
extern uint64_t gauge_ticks(void);

/* TMG20 charge limit: SetChargerType's word (charge block +0x118) through stock's getter: 0 no source, 1 USB, 2 box.
   No arguments, read under BASEPRI, no lock (decomp batt CHARGE-LIMIT-RE-ANSWERS.md R2). Every insertion stores 1; it
   becomes 2 at the first frame on the charger link, from the charging case or the TypeC charging clip alike (R8), and
   stays 2 until the next plug-out. Reported to the phone only; the limit never acts on it. */
extern int gauge_charger_type(void);

/* TMG20 charge limit: the displayed level (0..100) as the charger link sends it, byte +0x14 of stock's battery topic
   (no arguments; R5.1). Called only from battery_report_batt, which replaces stock's call of it at
   the opcode-1 Batt Report (edit "Call site batt_report"). */
extern int batt_shown_level(void);
#endif
