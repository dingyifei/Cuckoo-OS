#ifndef TIO_BTC_FALLBACK_H
#define TIO_BTC_FALLBACK_H
/* The Bluetooth controller file of stock 1.0.6.11, carried inside the AP and used only when stock's own load of
 * /mnt/nand_resource/bt_controller.bin fails. Stock's AP accepts exactly one controller file; after a failed update to another
 * version the resource slots can hold that version's file, and stock then asserts 0.7 s after every start, for ever.
 *
 * The hook is the loader's error log call ('Call site btc_load_failed'). The loader reaches it only after one of its own
 * checks has failed, with the file closed and its semaphore still held, so a start with a good file runs no instruction of
 * this module (tests/btc_image_test.py proves it on the stock AP and on the built one). Nothing here allocates, opens a file
 * or writes storage.
 *
 * build.py links the file from the pinned stock ZIP (embedded_controller); its bytes are never in the tree. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#if !defined(BTCFB_HOST) && !TD_STOCK_10611
#error "the embedded controller file belongs to stock 1.0.6.11"
#endif

/* What stock's loader requires of the file: its size, the CRC-32 without the final inversion, and the last four words. */
#define BTCFB_BYTES 0x9a640u
#define BTCFB_CRC 0x8e553ee2u
#define BTCFB_TAIL {0x68400000u, 0x6849a640u, 0x60487c19u, 0x6800c2d0u}

/* The embedded file (build.py's btc-file.S, BTCFB_BYTES long, 64-byte aligned). */
#ifdef BTCFB_HOST
extern uint8_t btcfb_file[];   /* the host test damages it */
#else
extern const uint8_t btcfb_file[];
#endif

/* Stock. The log call the hook replaces (level, format, ...); crc32part (data, bytes, start value); and two LDR.W (literal)
 * instructions of the loader, data only: one loads the address of its "already loaded" byte, one its buffer's address (the
 * non-cached view of PSRAM, so no cache maintenance is due: stock does none after its own read). */
extern int btc_stock_trace(unsigned level, const char *format, ...);
extern uint32_t btc_stock_crc32(const void *data, size_t bytes, uint32_t start);
extern const uint8_t btc_stock_loaded_ldr[], btc_stock_buffer_ldr[];

/* The literal an LDR.W (literal, forward) at ins loads; 0 when the instruction is not one. */
uint32_t btcfb_literal(const uint8_t *ins);

/* Stock's checks on size bytes at data: 0, -22 (size or fixed words) or -74 (CRC), as stock's loader returns them. */
int btcfb_check(const uint8_t *data, uint32_t bytes);

/* From btc_fallback_thunk.S, in the loader's task with its semaphore held, after stock's own error line. error is the
 * loader's; buffer and words are its two outputs. Returns 0 with both set when the embedded file is in the loader's buffer
 * and passed the checks; else returns error and leaves both alone, and stock goes on to fail as it always did. */
int btcfb_load_failed(int error, uint8_t **buffer, uint32_t *words);

/* True when this start runs on the embedded file. Meaningful only once Bluetooth is up, which it is whenever a phone asks:
 * stock's loader sets its "already loaded" byte only after its own file passed, and this module never writes it. */
bool btcfb_in_use(void);

/* The two stock addresses, from the literals (host tests supply their own). NULL when the literal is out of range. */
uint8_t *btcfb_buffer(void);
const volatile uint8_t *btcfb_loaded(void);
#endif
