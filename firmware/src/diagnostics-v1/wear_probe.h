#ifndef TURBO_WEAR_PROBE_H
#define TURBO_WEAR_PROBE_H
/* The read-only wear-chip probe (TMG27 diagnostic; private study wear-sensor-20261216 FINDINGS sections B and H).
 * Stock 1.0.7.22 has a complete wear pipeline but no driver for its capacitive sensor; whether a chip is fitted is unknown.
 * This pass asks, once per boot, whether anything answers at the 7-bit addresses 0x28..0x2F (where Semtech's SX92xx parts
 * sit) on AP I2C ports 0, 1 and 2, reading only register 0xFA (WhoAmI) and register 0xFE (revision). Three chips the stock
 * drivers already read are the positive controls, read with the stock drivers' own register, before and after the pass.
 *
 * Read only by construction: every transfer is the stock drivers' register read (a 1-byte register-pointer write without a
 * stop, then a 1-byte read after a repeated start), and the glue refuses any (address, register) pair outside TW_ALLOWED.
 * Never register 0x00 of a probe address (a Semtech part clears its interrupt on that read), never 0x9F (its reset),
 * never a data byte, never the Bluetooth core's bus (this is the AP's bus driver). Nothing here publishes the stock
 * sensor_cap topic or feeds the stock wear pipeline. */
#include "diagnostics.h"
#define TW_FIRST 0x28u
#define TW_LAST 0x2fu
#define TW_PORTS 3u
#define TW_REG_WHO 0xfau
#define TW_REG_REV 0xfeu
#define TW_BUDGET_MS 500u      /* no address is read once the pass has run this long (TW_S_TIME); the controls after it still are */
#define TW_SETTLE_MS 20000u    /* the probe runs at the first status query this long after the start, when the stock drivers have run */
/* The positive controls: the stock drivers' chip-id reads on 1.0.7.22, each tried on port 0, then port 1 (their order). */
#define TW_AW_ADDR 0x30u       /* AW21104 checkChipID: register 0x00 = 0x40 */
#define TW_AW_REG 0x00u
#define TW_LIGHT_ADDR 0x48u    /* W1160/W1161 w1160_checkid: register 0x3e = 0xe6 */
#define TW_LIGHT_REG 0x3eu
#define TW_OTS_ADDR 0x74u      /* Mixo OTS knob: register 0x1b = 0xa1, 0xb1 or 0xc1 */
#define TW_OTS_REG 0x1bu
/* The only (address, register) pairs any transfer of this file may name. */
#define TW_ALLOWED(a,r) ((((a)>=TW_FIRST&&(a)<=TW_LAST)&&((r)==TW_REG_WHO||(r)==TW_REG_REV))||((a)==TW_AW_ADDR&&(r)==TW_AW_REG)|| \
                         ((a)==TW_LIGHT_ADDR&&(r)==TW_LIGHT_REG)||((a)==TW_OTS_ADDR&&(r)==TW_OTS_REG))
typedef struct {
 void *(*open)(void *ctx,unsigned port);    /* the port's bus, or NULL */
 void (*close)(void *ctx,void *bus);        /* gives back what open returned */
 /* One register read: 0 and *out when acknowledged and read, anything else when not (a NACK included). */
 int (*read)(void *ctx,void *bus,uint8_t addr,uint8_t reg,uint8_t *out);
 uint32_t (*clock)(void *ctx);              /* ms */
 void *ctx;
} TWIO;
/* One pass: opens the three buses, reads the controls, the 48 probe registers within TW_BUDGET_MS, the controls again,
 * closes the buses and fills *out (diagnostics.h TW_S_* and TW_W_*). */
void tw_probe(const TWIO *io,TDWearWord *out);
/* The glasses: the word for an explicit status query (diagnostics_service.c), launcher UI thread only. The first call of a
 * boot TW_SETTLE_MS or more after the start runs the pass and keeps its word for the rest of the boot (a heap block hung on
 * the lock state, lock_wear_slot); later calls return that word. False, and no pass, before that time, without the lock
 * state, or when the block cannot be allocated. */
bool tw_status(TDWearWord *out);
#endif
