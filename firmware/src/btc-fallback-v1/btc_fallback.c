/* The embedded Bluetooth controller file: the copy, stock's checks on it, and the status. See btc_fallback.h. */
#include "btc_fallback.h"
#include <string.h>

enum { BTCFB_EINVAL = 22, BTCFB_EBADMSG = 74, BTCFB_TRACE = 0x12 };   /* 0x12: the level of stock's own failure line */

uint32_t btcfb_literal(const uint8_t *ins) {
  uint16_t h[2];
  uint32_t value;
  memcpy(h, ins, sizeof h);
  if (h[0] != 0xf8dfu) return 0;
  const uint8_t *base = (const uint8_t *)(((uintptr_t)ins + 4u) & ~(uintptr_t)3u);
  memcpy(&value, base + (h[1] & 0xfffu), sizeof value);
  return value;
}

#ifndef BTCFB_HOST
/* The rows' pinned bytes already fix both instructions; the range checks are the second line. */
uint8_t *btcfb_buffer(void) {
  uint32_t at = btcfb_literal((const uint8_t *)((uintptr_t)btc_stock_buffer_ldr & ~(uintptr_t)1u));
  return (at >> 24) == 0x39u && !(at & 3u) ? (uint8_t *)(uintptr_t)at : NULL;
}
const volatile uint8_t *btcfb_loaded(void) {
  uint32_t at = btcfb_literal((const uint8_t *)((uintptr_t)btc_stock_loaded_ldr & ~(uintptr_t)1u));
  return (at >> 24) == 0x18u ? (const volatile uint8_t *)(uintptr_t)at : NULL;
}
#endif

int btcfb_check(const uint8_t *data, uint32_t bytes) {
  static const uint32_t want[4] = BTCFB_TAIL;
  uint32_t tail[4];
  if (!data || bytes != BTCFB_BYTES) return -BTCFB_EINVAL;
  if (btc_stock_crc32(data, bytes, 0xffffffffu) != BTCFB_CRC) return -BTCFB_EBADMSG;
  memcpy(tail, data + bytes - sizeof tail, sizeof tail);
  for (unsigned i = 0; i < 4; i++) if (tail[i] != want[i]) return -BTCFB_EINVAL;
  return 0;
}

int btcfb_load_failed(int error, uint8_t **buffer, uint32_t *words) {
  uint8_t *to = btcfb_buffer();
  if (!error || !to || !buffer || !words) return error;
  memcpy(to, btcfb_file, BTCFB_BYTES);
  int own = btcfb_check(to, BTCFB_BYTES);   /* on the copy, as stock checks its buffer: a bad copy is caught too */
  if (own) {
    btc_stock_trace(BTCFB_TRACE, "BTC firmware: embedded file refused, error=%d", own);
    return error;
  }
  *buffer = to;
  *words = BTCFB_BYTES / 4u;
  btc_stock_trace(BTCFB_TRACE, "BTC firmware: embedded file in use, %u bytes at %p, stock error=%d", BTCFB_BYTES, to, error);
  return 0;
}

bool btcfb_in_use(void) {
  const volatile uint8_t *loaded = btcfb_loaded();
  return loaded && !*loaded;
}
