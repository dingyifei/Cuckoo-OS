// media_stock.c's GATT client calls against host stubs that touch exactly the bytes the stock stubs touch
// (media_stock.h): find_by_uuid copies the whole 28-byte record into the caller's buffer on a hit and on a miss (the
// stub copies before it reads the server status; on a miss the bytes are the reply's leftovers) and reads 20 UUID bytes,
// discover reads 20 UUID bytes, write reads len bytes. Built with AddressSanitizer, a caller buffer shorter than the
// record (the TMG24 out[24]) fails here as a stack-buffer-overflow. Host only.
#include "media-v1/media_stock.h"
#include "media-v1/media_ams.h"
#include "media-v1/media_hooks.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static unsigned checks;
#define CHECK(x) do { checks++; if (!(x)) { fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); abort(); } } while (0)

// The stock world.
const uint8_t stock_ancs_cbtab_ldr[2], stock_ancs_slots_ldr[2], stock_ancs_dev_ldr[2], stock_ancs_mutex_ldr[2];
// TMG25: the control-queue post and the mutex, recorded.
static void (*post_fn)(uint8_t, void *); static uint8_t post_code, post_ctx; static void *post_arg = (void *)1; static int post_len = -1;
int stock_ctl_post(void (*fn)(uint8_t, void *), uint8_t code, void *arg, int len, uint8_t ctx) { post_fn = fn; post_code = code; post_arg = arg; post_len = len; post_ctx = ctx; return 0; }
static void *locked, *unlocked; static int lock_ret;
int stock_mutex_lock(void *m) { locked = m; return lock_ret; }
int stock_mutex_unlock(void *m) { unlocked = m; return 0; }
void tmh_rc_run(uint8_t code, void *arg) { (void)code; (void)arg; }
void notif_gone_link_down(void) {}   // notif-v1/notif_gone.c, tested by media_ams_test.c
void notif_gone_link_unseen(void) {}
void stock_ancs_on_disconnect(void *c, const void *a) { (void)c; (void)a; }
void stock_ancs_on_discover(void *c, uint8_t s, const uint8_t *u, uint16_t a, uint16_t b) { (void)c; (void)s; (void)u; (void)a; (void)b; }
void stock_ancs_on_write(void *c, uint8_t s, uint16_t h) { (void)c; (void)s; (void)h; }
void stock_ancs_on_subscribe(void *c, uint8_t s, uint16_t h, bool e) { (void)c; (void)s; (void)h; (void)e; }
void stock_ancs_on_notify(void *c, uint16_t h, const uint8_t *d, uint16_t n) { (void)c; (void)h; (void)d; (void)n; }
void tmh_disconnect(void *c, const void *a) { (void)c; (void)a; }
void tmh_discover(void *c, uint8_t s, const uint8_t *u, uint16_t a, uint16_t b) { (void)c; (void)s; (void)u; (void)a; (void)b; }
void tmh_write(void *c, uint8_t s, uint16_t h) { (void)c; (void)s; (void)h; }
void tmh_subscribe(void *c, uint8_t s, uint16_t h, bool e) { (void)c; (void)s; (void)h; (void)e; }
void tmh_notify(void *c, uint16_t h, const uint8_t *d, uint16_t n) { (void)c; (void)h; (void)d; (void)n; }
uint32_t stream_tick(void) { return 0; }

static uint8_t find_status; static uint16_t find_handle = 0x002a; static uint8_t uuid_sum;
static uint8_t sum(const uint8_t *p, size_t n) { uint8_t s = 0; for (size_t i = 0; i < n; i++) s += p[i]; return s; }
uint8_t stock_gattc_discover(void *conn, const uint8_t *u) { if (!conn) return 7; if (u) uuid_sum = sum(u, TMA_UUID_BYTES); return 0; }
uint8_t stock_gattc_find_by_uuid(void *conn, uint16_t a, uint16_t b, const uint8_t *u, uint8_t *out) {
  if (!conn) return 7;
  (void)a; (void)b; uuid_sum = sum(u, TMA_UUID_BYTES);
  uint8_t rec[TMA_FIND_RECORD_BYTES]; memset(rec, 0xa5, sizeof rec);
  if (!find_status) { rec[0] = 2; rec[2] = (uint8_t)find_handle; rec[3] = (uint8_t)(find_handle >> 8); memcpy(rec + 4, u, TMA_UUID_BYTES); }
  for (unsigned i = 0; i < TMA_FIND_RECORD_BYTES; i++) out[i] = rec[i];   // byte by byte, as the stub's whole copy, hit or miss
  return find_status;
}
static uint8_t write_sum;
uint8_t stock_gattc_write(void *conn, uint16_t h, const void *d, uint16_t n) { (void)h; if (!conn || n > 0x202) return 7; write_sum = sum(d, n); return 0; }
uint8_t stock_gattc_subscribe(void *conn, uint16_t h, uint16_t ccc) { (void)h; (void)ccc; return conn ? 0 : 7; }

#include "media-v1/media_stock.c"

int main(void) {
  const TMAStock *s = tmh_stock(); int conn = 1; uint16_t h = 0;
  CHECK(s->find_char(NULL, &conn, 1, 0xffff, tma_eu_uuid, &h) == 0 && h == 0x002a);
  CHECK(uuid_sum == sum(tma_eu_uuid, TMA_UUID_BYTES));
  find_handle = 0x1234; h = 0;
  CHECK(s->find_char(NULL, &conn, 1, 0xffff, tma_eu_uuid, &h) == 0 && h == 0x1234);
  find_status = 0x33; h = 7;
  CHECK(s->find_char(NULL, &conn, 1, 0xffff, tma_eu_uuid, &h) == 0x33 && h == 7);   // a miss leaves the handle
  CHECK(s->find_char(NULL, NULL, 1, 0xffff, tma_eu_uuid, &h) == 7);
  CHECK(s->discover(NULL, &conn, tma_ams_uuid) == 0 && uuid_sum == sum(tma_ams_uuid, TMA_UUID_BYTES));
  const uint8_t d[5] = {1, 2, 3, 4, 5};
  CHECK(s->write(NULL, &conn, 9, d, sizeof d) == 0 && write_sum == 15);
  CHECK(s->subscribe(NULL, &conn, 9, 1) == 0);
  // TMG25: the post goes to ctx 0 (the control queue) with arg NULL and len 0 and the given code; the lock and unlock take
  // the decoded mutex address, and with no address the lock fails and nothing is called.
  CHECK(tma_ctl_post(0x5a) == 0 && post_fn == tmh_rc_run && post_code == 0x5a && post_arg == NULL && post_len == 0 && post_ctx == 0);
  static uint32_t fake_mutex[4]; TMAAddr a = {.mutex = (uint32_t)(uintptr_t)fake_mutex};
  if ((uintptr_t)fake_mutex <= 0xffffffffu) {   // the 32-bit address field holds a host pointer only below 4 GiB
    CHECK(s->lock(&a) == 0 && locked == fake_mutex); s->unlock(&a); CHECK(unlocked == fake_mutex);
    lock_ret = 22; CHECK(s->lock(&a) == 22); lock_ret = 0; }
  TMAAddr none = {0}; locked = unlocked = NULL; CHECK(s->lock(&none) != 0 && !locked); s->unlock(&none); CHECK(!unlocked);
  CHECK(s->lock(NULL) != 0);
  printf("media_stock_test: PASS (%u checks)\n", checks);
  return 0;
}
