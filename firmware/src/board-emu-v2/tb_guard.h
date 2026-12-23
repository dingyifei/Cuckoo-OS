#ifndef TIO_TB_GUARD_H
#define TIO_TB_GUARD_H
/* The board's boot guard. Pure: no stock call, no LVGL, nothing
 * allocates; host-tested in tests/board_guard_test.c. tb_guard.c is the glue (files, timer, link state, the decision line).
 *
 * The record: two banks, /mnt/nand_data/turbo_board_guard_v1_{0,1}.cfg, generation-numbered and CRC'd as the lock record is.
 * Before the board arms, a boot writes count+1 (the mark). A boot that stays up TBG_N_MS since the arm writes count 0 (the
 * clear). A boot that finds count >= TBG_K (K boots in a row that set the mark and never cleared it) writes off = 1 and the
 * board stays plain stock. While off, a boot that stays up TBG_N_MS with the phone link up for TBG_LINK_MS in all adds one to
 * clean_off; at TBG_CLEAN_OFF, while retries < TBG_RETRIES, the next boot is a probation boot: the board runs with count
 * TBG_K - 1, so one unclean boot trips it again. A boot that finds one bank unreadable and the other good trips from the
 * good record at the worst case of the one step the unreadable bank may hold, written to the unreadable bank
 * (see tbg_boot): an error trip, whose probation uses no retry, only from a readable record with no strike at
 * all. Another build's identity starts a fresh record, on that path too, before the trip.
 *
 * A change of stock base is another build: the identity (build.py build_input_identity) covers stockBase, stockZIP and
 * stockAP. The first boot of a 1.0.7.22 build over records a 1.0.6.11 build wrote therefore drops that build's count,
 * trip and retries and starts at count 1, on (or, from a damaged bank, at count TBG_K: one unclean boot trips it). The
 * record format and paths are unchanged.
 *
 * The record also says whether a layout from the phone is in use (layout: TBG_LAY_NONE, _USED or _SUSPENDED). A stored layout
 * is checked and drawn only while the record says USED. A boot that finds count >= TBG_K with it USED does not trip: one
 * write sets the layout aside (SUSPENDED) and marks the boot with count TBG_K, and the board runs with the built-in layout.
 * If that boot is unclean too, the next one trips. Within a build only the phone ends SUSPENDED: by storing a layout (USED)
 * or by a RESET (NONE). In both the layout file is written first and this record second, so a power cut between them never
 * puts a layout back into use that was set aside. The byte is the one after the identity's first 7. Builds up to TMG28 keep
 * the identity's eighth byte there: they read such a record as another build's, and this code reads theirs as another
 * build's. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>

#define TBG_K 3u              /* marks found set in a row before the board stays off */
#define TBG_RETRIES 2u        /* probation boots per build identity */
#define TBG_CLEAN_OFF 3u      /* clean off boots before a probation boot */
/* The record's off byte: 0 on, 1 off after K unclean boots (a crash trip), 2 off after a storage error (one bank
 * unreadable, TBG_LOAD_UNREADABLE). An error trip's probation does not use one of the TBG_RETRIES, because no unclean boot
 * was seen; a crash trip stays a crash trip when a storage error follows it. */
#define TBG_OFF_CRASH 1u
#define TBG_OFF_ERROR 2u
#define TBG_ID_BYTES 7u       /* the first bytes of the build identity (TMG4_INPUT_SHA_BYTES) */
#define TBG_BYTES 28u
#define TBG_N_MS_RELEASE (15u * 60u * 1000u)
#define TBG_LINK_MS_RELEASE (3u * 60u * 1000u)

/* What the boot decided. OFF_STAYS, OFF_UNMOUNTED, OFF_NOTIMER and the both-banks OFF_READ write nothing; OFF_WRITE and
 * the repair path's OFF_READ each made one write attempt that did not hold. */
enum {
  TBG_ON = 0,          /* the board runs; the mark is written */
  TBG_ON_PROBATION,    /* the board runs on probation; the mark is written with count K */
  TBG_OFF_TRIPPED,     /* count reached K (off = TBG_OFF_CRASH), or one bank unreadable (a trip from the good record, see
                          tbg_boot): written now */
  TBG_OFF_STAYS,       /* off from an earlier boot, no probation due: nothing written */
  TBG_OFF_WRITE,       /* the mark could not be written: off this boot */
  TBG_OFF_READ,        /* a bank could not be read and no trip was stored: both unreadable, one unreadable and the other
                          not good, or the trip's write to the unreadable bank did not read back: off this boot */
  TBG_OFF_UNMOUNTED,   /* storage not shown mounted and no good bank: off this boot */
  TBG_OFF_NOTIMER,     /* tb_guard.c only: no guard timer, so the boot cannot be found again or cleared */
  TBG_ON_BUILTIN,      /* the board runs with the built-in layout, the stored one is set aside; the mark is written with count K */
};
static inline bool tbg_on(unsigned d) { return d == TBG_ON || d == TBG_ON_PROBATION || d == TBG_ON_BUILTIN; }

/* UNREADABLE: one bank could not be read and the other is good; *out holds the good bank's record. */
enum { TBG_LOAD_NONE = 0, TBG_LOAD_GOOD, TBG_LOAD_DAMAGED, TBG_LOAD_ERROR, TBG_LOAD_UNREADABLE };

/* The layout from the phone: none in use, in use (a boot may draw it), or set aside (kept, not used). */
enum { TBG_LAY_NONE = 0, TBG_LAY_USED = 1, TBG_LAY_SUSPENDED = 2 };

typedef struct {
  uint8_t id[TBG_ID_BYTES];
  uint8_t layout;      /* TBG_LAY_* */
  uint8_t count, off, clean_off, retries;
} TBGRecord;
typedef struct { uint32_t generation; unsigned bank; } TBGStored;
/* read: bytes read (> 0), 0 for "no file" (ENOENT only), -1 for any other failure. write: true only after fsync and close. */
typedef struct {
  void *ctx;
  int (*read)(void *, unsigned bank, uint8_t *, size_t cap);
  bool (*write)(void *, unsigned bank, const uint8_t *, size_t);
} TBGIO;

static inline uint32_t tbg_get32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static inline void tbg_put32(uint8_t *p, uint32_t n) { for (unsigned i = 0; i < 4; i++) p[i] = (uint8_t)(n >> (8 * i)); }
static inline uint32_t tbg_crc(const uint8_t *p, size_t n) {
  uint32_t c = ~0u;
  for (size_t i = 0; i < n; i++) { c ^= p[i]; for (unsigned j = 0; j < 8; j++) c = (c >> 1) ^ (0xedb88320u & (0u - (c & 1))); }
  return ~c;
}
/* Layout (little-endian): 0 "TBG1" | 4 version 1 | 5 count | 6 off | 7 clean_off | 8 retries | 9..11 zero | 12 generation
 * (nonzero) | 16 id[7] | 23 layout | 24 CRC-32 of 0..23. Decode takes any value of byte 23: in an older build's record it is
 * the identity's eighth byte. tbg_boot reads its value only once the identity is this build's. */
static inline void tbg_encode(uint8_t *p, const TBGRecord *r, uint32_t generation) {
  memset(p, 0, TBG_BYTES);
  memcpy(p, "TBG1", 4);
  p[4] = 1; p[5] = r->count; p[6] = r->off; p[7] = r->clean_off; p[8] = r->retries;
  tbg_put32(p + 12, generation);
  memcpy(p + 16, r->id, TBG_ID_BYTES);
  p[16 + TBG_ID_BYTES] = r->layout;
  tbg_put32(p + 24, tbg_crc(p, 24));
}
static inline bool tbg_decode(const uint8_t *p, int n, TBGRecord *out, uint32_t *generation) {
  if (!p || !out || !generation || n != (int)TBG_BYTES || memcmp(p, "TBG1", 4) || p[4] != 1) return false;
  if (p[5] > TBG_K || p[6] > TBG_OFF_ERROR || p[7] > TBG_CLEAN_OFF || p[8] > TBG_RETRIES || p[9] || p[10] || p[11] || !tbg_get32(p + 12)) return false;
  if (tbg_get32(p + 24) != tbg_crc(p, 24)) return false;
  TBGRecord r;
  memcpy(r.id, p + 16, TBG_ID_BYTES);
  r.layout = p[16 + TBG_ID_BYTES];
  r.count = p[5]; r.off = p[6]; r.clean_off = p[7]; r.retries = p[8];
  *out = r; *generation = tbg_get32(p + 12);
  return true;
}
/* A read I/O error (other than a missing file): the bank that could not be read may be the newest, so its record is never
 * taken as lower than it is. Both banks unreadable, or one unreadable and the other not good: ERROR. One
 * unreadable and the other good: UNREADABLE, with the good bank's record (tbg_boot trips from it and writes the
 * trip to the unreadable bank). Both banks missing: NONE. A good bank: GOOD (the newer generation; equal generations must
 * hold the same record). No good bank: DAMAGED (a file that exists but does not decode); a CRC failure keeps the
 * bank-choice rule. */
static inline unsigned tbg_load(const TBGIO *io, TBGRecord *out, TBGStored *st) {
  TBGStored s = {0, 1};
  if (st) *st = s;
  if (!io || !io->read || !out) return TBG_LOAD_ERROR;
  TBGRecord rec[2];
  uint32_t gen[2] = {0, 0};
  bool valid[2] = {false, false}, missing[2] = {false, false}, failed = false;
  uint8_t raw[TBG_BYTES + 1];
  for (unsigned b = 0; b < 2; b++) {
    int n = io->read(io->ctx, b, raw, sizeof raw);
    missing[b] = n == 0;
    failed = failed || n < 0;
    valid[b] = n > 0 && tbg_decode(raw, n, &rec[b], &gen[b]);
  }
  if (failed) {
    unsigned good = valid[0] ? 0u : 1u;
    if (!valid[good]) return TBG_LOAD_ERROR;   /* both unreadable, or the readable one not good */
    *out = rec[good];
    if (st) { st->generation = gen[good]; st->bank = good; }
    return TBG_LOAD_UNREADABLE;
  }
  if (missing[0] && missing[1]) return TBG_LOAD_NONE;
  unsigned chosen;
  if (valid[0] && valid[1]) {
    uint32_t d = gen[0] - gen[1];
    if (d == 0) {
      uint8_t a[TBG_BYTES], b[TBG_BYTES];
      tbg_encode(a, &rec[0], gen[0]); tbg_encode(b, &rec[1], gen[1]);
      if (memcmp(a, b, TBG_BYTES)) return TBG_LOAD_DAMAGED;
      chosen = 0;
    } else if (d == 0x80000000u) return TBG_LOAD_DAMAGED;
    else chosen = d < 0x80000000u ? 0 : 1;
  } else if (valid[0]) chosen = 0;
  else if (valid[1]) chosen = 1;
  else return TBG_LOAD_DAMAGED;
  *out = rec[chosen];
  if (st) { st->generation = gen[chosen]; st->bank = chosen; }
  return TBG_LOAD_GOOD;
}
/* Writes the other bank with generation + 1, then reads both back: true only when the newest good bank is the one written
 * and holds the record. On the normal path the bank written is the older one, so a failed write or a power cut leaves the
 * newest state in the other bank. The UNREADABLE trip (tbg_boot) can write the newer bank instead. A failed write does not
 * keep the old file there: stock's open for writing already commits an empty one, which reads as damaged. The older good bank
 * is then in sole charge, and the one step that only the newer bank held is lost. That step can be a layout or a RESET that
 * the phone was told is done; sending it again puts it right. */
static inline bool tbg_store(const TBGIO *io, TBGStored *s, const TBGRecord *r) {
  if (!io || !io->write || !io->read || !s || !r || s->bank > 1) return false;
  uint32_t generation = s->generation + 1;
  if (!generation) generation = 1;
  unsigned bank = s->bank ^ 1u;
  uint8_t raw[TBG_BYTES];
  tbg_encode(raw, r, generation);
  bool wrote = io->write(io->ctx, bank, raw, sizeof raw);
  TBGRecord back;
  TBGStored bs;
  if (tbg_load(io, &back, &bs) != TBG_LOAD_GOOD) return false;
  uint8_t a[TBG_BYTES];
  tbg_encode(a, &back, bs.generation);
  if (!wrote || bs.generation != generation || bs.bank != bank || memcmp(a, raw, TBG_BYTES)) return false;
  *s = bs;
  return true;
}
static inline void tbg_fresh(TBGRecord *r, const uint8_t *id) {
  memset(r, 0, sizeof *r);
  memcpy(r->id, id, TBG_ID_BYTES);
}
/* The boot's decision, once per boot, before the board arms. mounted: the store_mounted test (statfs reports littlefs); a
 * good bank is taken even when it fails (a CRC-good record cannot come from an unmounted path), as the lock does. *load gets
 * the load result; *rec and *st the record now stored (or, for an OFF decision that stored nothing, what was read). */
static inline unsigned tbg_boot(const TBGIO *io, bool mounted, const uint8_t *id, TBGRecord *rec, TBGStored *st, unsigned *load) {
  TBGRecord r;
  TBGStored s;
  unsigned l = tbg_load(io, &r, &s);
  if (load) *load = l;
  if (l == TBG_LOAD_ERROR) { *st = s; return TBG_OFF_READ; }
  /* One bank unreadable, the other good. Banks alternate, so the good bank is the newest or
   * one generation older than the unreadable one, which then holds at most one more step: a mark (count + 1), a trip, a
   * clear, a clean-off write or a probation mark. Off now, decided as a trip from the good record taken at the worst case
   * of that one step:
   * - identity first: another build's good record becomes this build's fresh record, so the trip carries this build's
   *   identity and the next boot goes by it;
   * - due: the good record is off with clean_off >= TBG_CLEAN_OFF, so the unreadable bank may hold the probation mark;
   * - a crash trip stays a crash trip and, when due, spends a retry (never past TBG_RETRIES);
   * - an error trip that was due becomes a crash trip (its free probation's mark may be lost);
   * - a record not off becomes a crash trip on any strike (count > 0: the unreadable bank may hold the K-th mark).
   * So an error trip (whose probation uses no retry) is written ONLY when, after the identity rule, the good record shows
   * count 0, is not a crash trip, and no probation was due. clean_off = 0; count and retries are otherwise kept.
   * It is written with generation + 1, which tbg_store puts in the other bank, the unreadable one. A rewrite is the
   * likeliest repair of that file; if the read-back then passes, the trip stands (it is this build's, so the next boot goes
   * by it) and the usual way back applies: TBG_CLEAN_OFF clean off boots, then probation, which for an error trip uses no
   * retry and for a crash trip uses one. If it fails, the write is lost and this boot is OFF_READ with nothing more written.
   * The next boot goes by the good record, or tries again if the other file still cannot be read. */
  if (l == TBG_LOAD_UNREADABLE) {
    if (memcmp(r.id, id, TBG_ID_BYTES)) tbg_fresh(&r, id);
    else if (r.layout > TBG_LAY_SUSPENDED) r.layout = TBG_LAY_SUSPENDED;   /* not a value of this build: not in use */
    bool due = r.off && r.clean_off >= TBG_CLEAN_OFF;   /* the unreadable bank may hold the probation mark */
    if (r.off == TBG_OFF_CRASH) { if (due && r.retries < TBG_RETRIES) r.retries++; }
    else if (r.off == TBG_OFF_ERROR && due) r.off = TBG_OFF_CRASH;   /* the free probation's mark may be lost */
    /* The READABLE record shows no crash evidence: the only error trip. The unreadable bank may hold one crashed boot's mark,
     * which costs at most one free probation per clean window. */
    else if (r.count == 0) r.off = TBG_OFF_ERROR;
    else r.off = TBG_OFF_CRASH;                                      /* any strike on record */
    r.clean_off = 0;
    if (r.off == TBG_OFF_CRASH) r.layout = TBG_LAY_SUSPENDED;   /* the unreadable bank may have set it aside */
    *rec = r;
    bool stored = tbg_store(io, &s, &r);
    *st = s;
    return stored ? TBG_OFF_TRIPPED : TBG_OFF_READ;
  }
  if (!mounted && l != TBG_LOAD_GOOD) { *st = s; return TBG_OFF_UNMOUNTED; }
  if (l == TBG_LOAD_NONE) tbg_fresh(&r, id);
  else if (l == TBG_LOAD_DAMAGED) { tbg_fresh(&r, id); r.count = TBG_K - 1; }
  else if (memcmp(r.id, id, TBG_ID_BYTES)) tbg_fresh(&r, id);   /* another build: a fresh record */
  else if (r.layout > TBG_LAY_SUSPENDED) r.layout = TBG_LAY_SUSPENDED;   /* as above */
  unsigned d;
  if (r.off) {
    bool crash = r.off != TBG_OFF_ERROR;   /* an error trip's probation uses no retry */
    if (r.clean_off < TBG_CLEAN_OFF || (crash && r.retries >= TBG_RETRIES)) { *rec = r; *st = s; return TBG_OFF_STAYS; }
    if (crash) r.retries++;
    r.off = 0; r.clean_off = 0; r.count = TBG_K - 1;
    d = TBG_ON_PROBATION;
  } else d = TBG_ON;
  /* Three unclean boots with a stored layout in use: set it aside and give the built-in layout one marked boot. */
  if (r.count >= TBG_K && r.layout == TBG_LAY_USED) { r.layout = TBG_LAY_SUSPENDED; r.count = TBG_K - 1; d = TBG_ON_BUILTIN; }
  if (r.count >= TBG_K) {
    r.off = TBG_OFF_CRASH; r.clean_off = 0;
    *rec = r;
    (void)tbg_store(io, &s, &r);   /* off either way; a failed write is met again next boot (count still K) */
    *st = s;
    return TBG_OFF_TRIPPED;
  }
  r.count++;
  *rec = r;
  if (!tbg_store(io, &s, &r)) { *st = s; return TBG_OFF_WRITE; }
  *st = s;
  return d;
}
/* The clear, from the guard tick: decided is the boot's decision, up_ms the time since the arm, link_ms the time the phone
 * link was up since then. Returns 1 when the record now holds the clear (or nothing was due for this kind of boot), 0 when
 * not due yet, -1 when the write failed (the tick tries again later). */
static inline int tbg_clear(const TBGIO *io, unsigned decided, TBGRecord *rec, TBGStored *st, uint32_t up_ms, uint32_t link_ms,
                            uint32_t n_ms, uint32_t need_link_ms) {
  if (tbg_on(decided)) {
    if (up_ms < n_ms) return 0;
    TBGRecord r = *rec;
    r.count = 0;
    if (!tbg_store(io, st, &r)) return -1;
    *rec = r;
    return 1;
  }
  if (decided == TBG_OFF_TRIPPED || decided == TBG_OFF_STAYS) {
    if (!rec->off || rec->clean_off >= TBG_CLEAN_OFF) return 1;   /* nothing to count (or a trip write that failed) */
    if (up_ms < n_ms || link_ms < need_link_ms) return 0;
    TBGRecord r = *rec;
    r.clean_off++;
    if (!tbg_store(io, st, &r)) return -1;
    *rec = r;
    return 1;
  }
  return 1;   /* an ERROR boot writes nothing */
}
/* This boot's record is known and may be written: the board runs, or the guard has it off. */
static inline bool tbg_known(unsigned d) { return tbg_on(d) || d == TBG_OFF_TRIPPED || d == TBG_OFF_STAYS; }
/* A stored layout comes into use (lay USED, after its file is stored), or the one in use is gone (NONE, only from USED:
 * SUSPENDED ends by USED or by tbg_reset). Only with the board on. Count and off never change: storing a layout gives a
 * failing board no fresh boots. true: the record holds it; false: refused, or the write failed and nothing changed. */
static inline bool tbg_layout_put(const TBGIO *io, unsigned decided, TBGRecord *rec, TBGStored *st, unsigned lay) {
  if (!tbg_on(decided) || (lay != TBG_LAY_USED && lay != TBG_LAY_NONE)) return false;
  if (rec->layout == lay) return true;
  if (lay == TBG_LAY_NONE && rec->layout != TBG_LAY_USED) return false;
  TBGRecord r = *rec;
  r.layout = (uint8_t)lay;
  if (!tbg_store(io, st, &r)) return false;
  *rec = r;
  return true;
}
/* The phone's RESET, after the reset file is stored: no layout in use. An off record becomes one marked try at the next boot
 * (count K - 1, so its mark is K), with no retry spent. true and false as above. */
static inline bool tbg_reset(const TBGIO *io, unsigned decided, TBGRecord *rec, TBGStored *st) {
  if (!tbg_known(decided)) return false;
  if (!rec->off && rec->layout == TBG_LAY_NONE) return true;
  TBGRecord r = *rec;
  r.layout = TBG_LAY_NONE;
  if (r.off) { r.off = 0; r.clean_off = 0; r.count = TBG_K - 1; }
  if (!tbg_store(io, st, &r)) return false;
  *rec = r;
  return true;
}
/* The guard's state for the phone: 16 the layout is set aside, 17 the board does not run on this boot, 18 the record is not
 * known (then the rest is 0) | 24-25 off | 26-27 count | 28-29 clean_off | 30-31 retries. */
#define TBG_REP_SUSPENDED (1u << 16)
#define TBG_REP_NOT_ON (1u << 17)
#define TBG_REP_UNKNOWN (1u << 18)
static inline uint32_t tbg_report(unsigned d, const TBGRecord *r) {
  if (!tbg_known(d)) return TBG_REP_NOT_ON | TBG_REP_UNKNOWN;
  return (tbg_on(d) ? 0u : TBG_REP_NOT_ON) | (r->layout == TBG_LAY_SUSPENDED ? TBG_REP_SUSPENDED : 0u) | (uint32_t)r->off << 24 |
         (uint32_t)r->count << 26 | (uint32_t)r->clean_off << 28 | (uint32_t)r->retries << 30;
}
/* The off boots' link time, one tick at a time: a tick with the link up adds the time since the last tick, at most
 * TBG_LINK_STEP_MAX_MS (a longer gap is sleep or a stalled thread, not seen link time); a tick with it down adds nothing, so
 * the time adds up across disconnects. Saturates instead of wrapping. */
#define TBG_LINK_STEP_MAX_MS 2000u
static inline uint32_t tbg_link_add(uint32_t link_ms, uint32_t step_ms, bool up) {
  if (!up) return link_ms;
  uint32_t add = step_ms < TBG_LINK_STEP_MAX_MS ? step_ms : TBG_LINK_STEP_MAX_MS;
  return link_ms > 0xffffffffu - add ? 0xffffffffu : link_ms + add;
}
static inline const char *tbg_name(unsigned d) {
  static const char *const n[] = {"on", "probation", "tripped", "off", "off-write", "off-read", "off-unmounted", "off-notimer",
                                  "builtin"};
  return d < sizeof n / sizeof n[0] ? n[d] : "?";
}
/* The failure events' per-boot latch rule (tio_board_log_first in tb_guard.c). mask is this
 * boot's guard block's mask, or NULL before the guard's decision (no block yet), when only bit 0 (event 161 result 1, the
 * constructor's fill check) is let through. With a mask: true the first time a bit (taken mod 16) is asked for. */
static inline bool tbg_latch(uint16_t *mask, unsigned bit) {
  uint16_t m = (uint16_t)(1u << (bit & 15u));
  if (!mask) return m == 1u;
  if (*mask & m) return false;
  *mask |= m;
  return true;
}
/* tb_guard.c: the boot's decision, from m8_hook_board_ctor before tail_arm; true lets the board arm. */
bool tb_guard_allow(void);
bool tb_guard_on(void);   /* This boot's decision exists and is on; no I/O (tb_guard.c) */
bool tb_guard_off(void);  /* This boot's decision exists and is off; no I/O. Before the decision both are false (tb_guard.c) */
/* The stored layout, for the store in remote_native.c, on the LVGL thread only (tb_guard.c). layout: this boot's TBG_LAY_* with
 * the board on, else SUSPENDED, "don't use the stored layout"; no I/O. layout_put, reset, report: tbg_layout_put, tbg_reset
 * and tbg_report on this boot's record; before the decision false and "not known". */
unsigned tb_guard_layout(void);
bool tb_guard_layout_put(unsigned lay);
bool tb_guard_reset(void);
uint32_t tb_guard_report(void);
#endif
