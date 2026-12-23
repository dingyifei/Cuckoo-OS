#ifndef TIO_TMG28_GUARD_H
#define TIO_TMG28_GUARD_H
/* The boot guard's rules as the TMG28 build has them, for tests only: board_guard_test.c compares src/board-emu-v2/tb_guard.h
 * with them, and lets them read the records it writes. The code is TMG28's own tb_guard.h up to the clear, without the
 * comments, with TBG renamed to T28 so both fit into one program. It stands for a finished build, so it never changes with
 * tb_guard.h. In its record the identity has 8 bytes; tb_guard.h has the stored layout's state in the place of the eighth. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>
#define T28_K 3u
#define T28_RETRIES 2u
#define T28_CLEAN_OFF 3u
#define T28_OFF_CRASH 1u
#define T28_OFF_ERROR 2u
#define T28_ID_BYTES 8u
#define T28_BYTES 28u
#define T28_N_MS_RELEASE (15u * 60u * 1000u)
#define T28_LINK_MS_RELEASE (3u * 60u * 1000u)
enum {
  T28_ON = 0,
  T28_ON_PROBATION,
  T28_OFF_TRIPPED,
  T28_OFF_STAYS,
  T28_OFF_WRITE,
  T28_OFF_READ,
  T28_OFF_UNMOUNTED,
  T28_OFF_NOTIMER,
};
static inline bool t28_on(unsigned d) { return d == T28_ON || d == T28_ON_PROBATION; }
enum { T28_LOAD_NONE = 0, T28_LOAD_GOOD, T28_LOAD_DAMAGED, T28_LOAD_ERROR, T28_LOAD_UNREADABLE };
typedef struct {
  uint8_t id[T28_ID_BYTES];
  uint8_t count, off, clean_off, retries;
} T28Record;
typedef struct { uint32_t generation; unsigned bank; } T28Stored;
typedef struct {
  void *ctx;
  int (*read)(void *, unsigned bank, uint8_t *, size_t cap);
  bool (*write)(void *, unsigned bank, const uint8_t *, size_t);
} T28IO;
static inline uint32_t t28_get32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static inline void t28_put32(uint8_t *p, uint32_t n) { for (unsigned i = 0; i < 4; i++) p[i] = (uint8_t)(n >> (8 * i)); }
static inline uint32_t t28_crc(const uint8_t *p, size_t n) {
  uint32_t c = ~0u;
  for (size_t i = 0; i < n; i++) { c ^= p[i]; for (unsigned j = 0; j < 8; j++) c = (c >> 1) ^ (0xedb88320u & (0u - (c & 1))); }
  return ~c;
}
static inline void t28_encode(uint8_t *p, const T28Record *r, uint32_t generation) {
  memset(p, 0, T28_BYTES);
  memcpy(p, "TBG1", 4);
  p[4] = 1; p[5] = r->count; p[6] = r->off; p[7] = r->clean_off; p[8] = r->retries;
  t28_put32(p + 12, generation);
  memcpy(p + 16, r->id, T28_ID_BYTES);
  t28_put32(p + 24, t28_crc(p, 24));
}
static inline bool t28_decode(const uint8_t *p, int n, T28Record *out, uint32_t *generation) {
  if (!p || !out || !generation || n != (int)T28_BYTES || memcmp(p, "TBG1", 4) || p[4] != 1) return false;
  if (p[5] > T28_K || p[6] > T28_OFF_ERROR || p[7] > T28_CLEAN_OFF || p[8] > T28_RETRIES || p[9] || p[10] || p[11] || !t28_get32(p + 12)) return false;
  if (t28_get32(p + 24) != t28_crc(p, 24)) return false;
  T28Record r;
  memcpy(r.id, p + 16, T28_ID_BYTES);
  r.count = p[5]; r.off = p[6]; r.clean_off = p[7]; r.retries = p[8];
  *out = r; *generation = t28_get32(p + 12);
  return true;
}
static inline unsigned t28_load(const T28IO *io, T28Record *out, T28Stored *st) {
  T28Stored s = {0, 1};
  if (st) *st = s;
  if (!io || !io->read || !out) return T28_LOAD_ERROR;
  T28Record rec[2];
  uint32_t gen[2] = {0, 0};
  bool valid[2] = {false, false}, missing[2] = {false, false}, failed = false;
  uint8_t raw[T28_BYTES + 1];
  for (unsigned b = 0; b < 2; b++) {
    int n = io->read(io->ctx, b, raw, sizeof raw);
    missing[b] = n == 0;
    failed = failed || n < 0;
    valid[b] = n > 0 && t28_decode(raw, n, &rec[b], &gen[b]);
  }
  if (failed) {
    unsigned good = valid[0] ? 0u : 1u;
    if (!valid[good]) return T28_LOAD_ERROR;
    *out = rec[good];
    if (st) { st->generation = gen[good]; st->bank = good; }
    return T28_LOAD_UNREADABLE;
  }
  if (missing[0] && missing[1]) return T28_LOAD_NONE;
  unsigned chosen;
  if (valid[0] && valid[1]) {
    uint32_t d = gen[0] - gen[1];
    if (d == 0) {
      uint8_t a[T28_BYTES], b[T28_BYTES];
      t28_encode(a, &rec[0], gen[0]); t28_encode(b, &rec[1], gen[1]);
      if (memcmp(a, b, T28_BYTES)) return T28_LOAD_DAMAGED;
      chosen = 0;
    } else if (d == 0x80000000u) return T28_LOAD_DAMAGED;
    else chosen = d < 0x80000000u ? 0 : 1;
  } else if (valid[0]) chosen = 0;
  else if (valid[1]) chosen = 1;
  else return T28_LOAD_DAMAGED;
  *out = rec[chosen];
  if (st) { st->generation = gen[chosen]; st->bank = chosen; }
  return T28_LOAD_GOOD;
}
static inline bool t28_store(const T28IO *io, T28Stored *s, const T28Record *r) {
  if (!io || !io->write || !io->read || !s || !r || s->bank > 1) return false;
  uint32_t generation = s->generation + 1;
  if (!generation) generation = 1;
  unsigned bank = s->bank ^ 1u;
  uint8_t raw[T28_BYTES];
  t28_encode(raw, r, generation);
  bool wrote = io->write(io->ctx, bank, raw, sizeof raw);
  T28Record back;
  T28Stored bs;
  if (t28_load(io, &back, &bs) != T28_LOAD_GOOD) return false;
  uint8_t a[T28_BYTES];
  t28_encode(a, &back, bs.generation);
  if (!wrote || bs.generation != generation || bs.bank != bank || memcmp(a, raw, T28_BYTES)) return false;
  *s = bs;
  return true;
}
static inline void t28_fresh(T28Record *r, const uint8_t *id) {
  memset(r, 0, sizeof *r);
  memcpy(r->id, id, T28_ID_BYTES);
}
static inline unsigned t28_boot(const T28IO *io, bool mounted, const uint8_t *id, T28Record *rec, T28Stored *st, unsigned *load) {
  T28Record r;
  T28Stored s;
  unsigned l = t28_load(io, &r, &s);
  if (load) *load = l;
  if (l == T28_LOAD_ERROR) { *st = s; return T28_OFF_READ; }
  if (l == T28_LOAD_UNREADABLE) {
    if (memcmp(r.id, id, T28_ID_BYTES)) t28_fresh(&r, id);
    bool due = r.off && r.clean_off >= T28_CLEAN_OFF;
    if (r.off == T28_OFF_CRASH) { if (due && r.retries < T28_RETRIES) r.retries++; }
    else if (r.off == T28_OFF_ERROR && due) r.off = T28_OFF_CRASH;
    else if (r.count == 0) r.off = T28_OFF_ERROR;
    else r.off = T28_OFF_CRASH;
    r.clean_off = 0;
    *rec = r;
    bool stored = t28_store(io, &s, &r);
    *st = s;
    return stored ? T28_OFF_TRIPPED : T28_OFF_READ;
  }
  if (!mounted && l != T28_LOAD_GOOD) { *st = s; return T28_OFF_UNMOUNTED; }
  if (l == T28_LOAD_NONE) t28_fresh(&r, id);
  else if (l == T28_LOAD_DAMAGED) { t28_fresh(&r, id); r.count = T28_K - 1; }
  else if (memcmp(r.id, id, T28_ID_BYTES)) t28_fresh(&r, id);
  unsigned d;
  if (r.off) {
    bool crash = r.off != T28_OFF_ERROR;
    if (r.clean_off < T28_CLEAN_OFF || (crash && r.retries >= T28_RETRIES)) { *rec = r; *st = s; return T28_OFF_STAYS; }
    if (crash) r.retries++;
    r.off = 0; r.clean_off = 0; r.count = T28_K - 1;
    d = T28_ON_PROBATION;
  } else d = T28_ON;
  if (r.count >= T28_K) {
    r.off = T28_OFF_CRASH; r.clean_off = 0;
    *rec = r;
    (void)t28_store(io, &s, &r);
    *st = s;
    return T28_OFF_TRIPPED;
  }
  r.count++;
  *rec = r;
  if (!t28_store(io, &s, &r)) { *st = s; return T28_OFF_WRITE; }
  *st = s;
  return d;
}
static inline int t28_clear(const T28IO *io, unsigned decided, T28Record *rec, T28Stored *st, uint32_t up_ms, uint32_t link_ms,
                            uint32_t n_ms, uint32_t need_link_ms) {
  if (t28_on(decided)) {
    if (up_ms < n_ms) return 0;
    T28Record r = *rec;
    r.count = 0;
    if (!t28_store(io, st, &r)) return -1;
    *rec = r;
    return 1;
  }
  if (decided == T28_OFF_TRIPPED || decided == T28_OFF_STAYS) {
    if (!rec->off || rec->clean_off >= T28_CLEAN_OFF) return 1;
    if (up_ms < n_ms || link_ms < need_link_ms) return 0;
    T28Record r = *rec;
    r.clean_off++;
    if (!t28_store(io, st, &r)) return -1;
    *rec = r;
    return 1;
  }
  return 1;
}
#endif
