/* Device binding of the AMS core (DESIGN-v2.1.md §1-§3): the stock GATT calls, ANCS's discovery byte and the word
 * stores. Device build only; the host tests use fakes behind the same TMAStock. */
#include "media_stock.h"
#include "media_ams.h"
#include "media_hooks.h"
#include <stddef.h>
#include <string.h>
extern uint32_t stream_tick(void);


/* The 16-bit LDR (literal) at ins: 01001 Rt imm8; the literal is at Align(PC + 4, 4) + imm8 words, PC being the
 * instruction's address. 0 when it is not one, or when the value is not a word-aligned AP RAM address
 * (0x18000000..0x1fffffff). The row's byte pin already proves the instruction; this is the second check. */
static uint32_t literal(const uint8_t *ins_thumb) {
  uintptr_t pc = (uintptr_t)ins_thumb & ~(uintptr_t)1;
  uint16_t ins = *(const volatile uint16_t *)pc;
  if ((ins & 0xf800u) != 0x4800u) return 0;
  uintptr_t base = (pc + sizeof(uint32_t)) & ~(uintptr_t)(sizeof(uint32_t) - 1);
  uintptr_t at = base + (uintptr_t)(ins & 0xffu) * sizeof(uint32_t);
  uint32_t v = *(const volatile uint32_t *)at;
  return (v >> 24) >= 0x18u && (v >> 24) <= 0x1fu && !(v & (sizeof(uint32_t) - 1)) ? v : 0;
}
bool tma_stock_literals(TMAAddr *a) {
  a->table = literal(stock_ancs_cbtab_ldr);
  a->slots = literal(stock_ancs_slots_ldr);
  a->dev = literal(stock_ancs_dev_ldr);
  a->mutex = literal(stock_ancs_mutex_ldr);
  return a->table && a->slots && a->dev && a->mutex;
}

static volatile uint32_t *word(const TMAAddr *a, unsigned off) { return (volatile uint32_t *)(uintptr_t)(a->table + off); }

static int s_discover(void *ctx, void *conn, const uint8_t *u) { (void)ctx; return stock_gattc_discover(conn, u); }
static int s_find(void *ctx, void *conn, uint16_t a, uint16_t b, const uint8_t *u, uint16_t *h) {
  (void)ctx; uint8_t out[TMA_FIND_OUT_BYTES]; memset(out, 0, sizeof out);   /* the stub copies TMA_FIND_RECORD_BYTES */
  _Static_assert(sizeof out >= TMA_FIND_RECORD_BYTES, "find_by_uuid's record must fit");
  uint8_t r = stock_gattc_find_by_uuid(conn, a, b, u, out);
  if (r) return r;
  *h = (uint16_t)(out[2] | out[3] << 8);
  return 0;
}
static int s_sub(void *ctx, void *conn, uint16_t h, uint8_t ccc) { (void)ctx; return stock_gattc_subscribe(conn, h, ccc); }
static int s_write(void *ctx, void *conn, uint16_t h, const uint8_t *d, uint16_t n) { (void)ctx; return stock_gattc_write(conn, h, d, n); }
static int s_busy(void *ctx, void *conn) {
  const TMAAddr *a = ctx;
  if (!a || !a->slots || !a->dev) return -1;
  for (unsigned i = 0; i < TMA_SLOT_COUNT; i++) {
    void *c = *(void *volatile *)(uintptr_t)(a->slots + TMA_SLOT_STRIDE * i + TMA_SLOT_CONN);
    if (c && c == conn) return *(volatile uint8_t *)(uintptr_t)(a->dev + TMA_DEV_STRIDE * i + TMA_DEV_BUSY) ? 1 : 0;
  }
  return -1;
}
/* Restores run only on the client thread (inside a wrapper); plain aligned 32-bit stores. */
static void s_restore(void *ctx, unsigned mask) {
  const TMAAddr *a = ctx;
  if (!a || !a->table) return;
  if (mask & TMA_W_DISCONNECT) *word(a, TMA_OFF_DISCONNECT) = (uint32_t)(uintptr_t)stock_ancs_on_disconnect;
  if (mask & TMA_W_DISCOVER) *word(a, TMA_OFF_DISCOVER) = (uint32_t)(uintptr_t)stock_ancs_on_discover;
  if (mask & TMA_W_WRITE) *word(a, TMA_OFF_WRITE) = (uint32_t)(uintptr_t)stock_ancs_on_write;
  if (mask & TMA_W_SUBSCRIBE) *word(a, TMA_OFF_SUBSCRIBE) = (uint32_t)(uintptr_t)stock_ancs_on_subscribe;
  if (mask & TMA_W_NOTIFY) *word(a, TMA_OFF_NOTIFY) = (uint32_t)(uintptr_t)stock_ancs_on_notify;
}
static uint32_t s_now(void *ctx) { (void)ctx; return stream_tick(); }
/* TMG25, control thread only: ANCS's mutex, the order stock's own Control Point write uses (this mutex, then the client's). */
static int s_lock(void *ctx) { const TMAAddr *a = ctx; return a && a->mutex ? stock_mutex_lock((void *)(uintptr_t)a->mutex) : -1; }
static void s_unlock(void *ctx) { const TMAAddr *a = ctx; if (a && a->mutex) (void)stock_mutex_unlock((void *)(uintptr_t)a->mutex); }

static const TMAStock device_stock = {NULL, s_discover, s_find, s_sub, s_write, s_busy, s_restore, s_now, s_lock, s_unlock};   /* rodata */
const TMAStock *tmh_stock(void) { return &device_stock; }

/* LVGL thread, before the install: the five words still hold stock's originals. */
bool tma_words_stock(const TMAAddr *a) {
  return a && a->table && *word(a, TMA_OFF_DISCONNECT) == (uint32_t)(uintptr_t)stock_ancs_on_disconnect &&
         *word(a, TMA_OFF_DISCOVER) == (uint32_t)(uintptr_t)stock_ancs_on_discover &&
         *word(a, TMA_OFF_WRITE) == (uint32_t)(uintptr_t)stock_ancs_on_write &&
         *word(a, TMA_OFF_SUBSCRIBE) == (uint32_t)(uintptr_t)stock_ancs_on_subscribe &&
         *word(a, TMA_OFF_NOTIFY) == (uint32_t)(uintptr_t)stock_ancs_on_notify;
}
/* C3: called by tma_install after `installed` is published with release ordering. */
void tma_words_publish(void *ctx) {
  const TMAAddr *a = ctx;
  *word(a, TMA_OFF_DISCONNECT) = (uint32_t)(uintptr_t)tmh_disconnect;
  *word(a, TMA_OFF_DISCOVER) = (uint32_t)(uintptr_t)tmh_discover;
  *word(a, TMA_OFF_WRITE) = (uint32_t)(uintptr_t)tmh_write;
  *word(a, TMA_OFF_SUBSCRIBE) = (uint32_t)(uintptr_t)tmh_subscribe;
  *word(a, TMA_OFF_NOTIFY) = (uint32_t)(uintptr_t)tmh_notify;
}

/* TMG25, LVGL thread: arg NULL and len 0, always (the control loop frees a non-NULL arg after the call); ctx 0, the control queue. */
int tma_ctl_post(uint8_t code) { return stock_ctl_post(tmh_rc_run, code, NULL, 0, 0); }
