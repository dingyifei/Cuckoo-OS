/* Host test of the TMG23 boot guard's state machine (src/board-emu-v2/tb_guard.h): the record codec, bank choice, corrupt
 * banks, failing I/O, a power cut between banks, the K count and its clear, probation, the identity reset, setting a stored
 * layout aside, and the same storage under this code and TMG28's (tmg28_guard.h). The I/O is two in-memory banks with
 * switches for a missing file, a failed read, a failed write and a write cut short. */
#include <stdio.h>
#include <stdlib.h>
#include "board-emu-v2/tb_guard.h"
#include "tmg28_guard.h"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); failures++; } } while (0)

enum { F_NONE = 0, F_REFUSE, F_GARBLE, F_CUT_KEEP, F_CUT_TORN, F_KINDS };   /* one write's fault, see fake_write */
typedef struct {
  uint8_t data[2][64];
  int len[2];            /* -1 = no file */
  bool read_fail[2], write_fail[2];
  bool fail_once[2];     /* the next read of this bank fails, later ones do not */
  bool heal[2];          /* a write to this bank ends its read failures (a rewrite on fresh blocks) */
  int cut[2];            /* >= 0: the next write to this bank stores only this many bytes and fails (a power cut) */
  unsigned writes;
  unsigned fault[3], wn; /* the faults of this start's first and second write (index 1, 2), and its writes so far */
  bool lost;             /* the power went during a write: nothing more reaches the storage on this start */
} Fake;
static int fake_read(void *ctx, unsigned b, uint8_t *p, size_t cap) {
  Fake *f = ctx;
  if (f->fail_once[b]) { f->fail_once[b] = false; return -1; }
  if (f->read_fail[b]) return -1;
  if (f->len[b] < 0) return 0;
  if (!f->len[b]) { p[0] = 0; return 1; }   /* an empty file reads as one byte, as tbg_file_read does */
  size_t n = (size_t)f->len[b] < cap ? (size_t)f->len[b] : cap;
  memcpy(p, f->data[b], n);
  return (int)n;
}
static bool fake_write(void *ctx, unsigned b, const uint8_t *p, size_t n) {
  Fake *f = ctx;
  f->writes++;
  unsigned k = ++f->wn < 3 ? f->fault[f->wn] : F_NONE;
  if (f->lost || f->write_fail[b] || k == F_REFUSE) return false;
  if (k == F_CUT_KEEP) { f->lost = true; return false; }                                                  /* the old file stays */
  if (k == F_CUT_TORN) { f->lost = true; memcpy(f->data[b], p, 10); f->len[b] = 10; return false; }       /* a part of the new one */
  if (k == F_GARBLE) { memcpy(f->data[b], p, n); f->data[b][n - 1] ^= 0x5a; f->len[b] = (int)n; return true; }   /* reads back bad */
  if (f->heal[b]) f->read_fail[b] = false;
  if (f->cut[b] >= 0) { memcpy(f->data[b], p, (size_t)f->cut[b]); f->len[b] = f->cut[b]; f->cut[b] = -1; return false; }
  memcpy(f->data[b], p, n);
  f->len[b] = (int)n;
  return true;
}
static void fake_init(Fake *f) { memset(f, 0, sizeof *f); f->len[0] = f->len[1] = -1; f->cut[0] = f->cut[1] = -1; }
static TBGIO io_of(Fake *f) { TBGIO io = {f, fake_read, fake_write}; return io; }

static const uint8_t ID_A[TBG_ID_BYTES] = {1, 2, 3, 4, 5, 6, 7};
static const uint8_t ID_B[TBG_ID_BYTES] = {9, 9, 9, 9, 9, 9, 9};
#define N 900000u
#define L 180000u

/* One boot: the decision; then, if clean, the clear after N with the link up (and link time L). */
static unsigned boot(Fake *f, const uint8_t *id, bool clean, bool link, TBGRecord *out) {
  TBGIO io = io_of(f);
  TBGRecord r;
  TBGStored s;
  unsigned load;
  unsigned d = tbg_boot(&io, true, id, &r, &s, &load);
  if (clean) {
    CHECK(tbg_clear(&io, d, &r, &s, N - 1, link ? L : 0, N, L) == (tbg_on(d) || ((d == TBG_OFF_TRIPPED || d == TBG_OFF_STAYS) && r.off && r.clean_off < TBG_CLEAN_OFF) ? 0 : 1));
    (void)tbg_clear(&io, d, &r, &s, N, link ? L : 0, N, L);
  }
  if (out) *out = r;
  return d;
}
static TBGRecord stored(Fake *f) {
  TBGIO io = io_of(f);
  TBGRecord r;
  memset(&r, 0, sizeof r);
  TBGStored s;
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_GOOD);
  return r;
}

static void test_codec(void) {
  TBGRecord r, back;
  tbg_fresh(&r, ID_A);
  CHECK(r.layout == TBG_LAY_NONE);
  r.count = 2; r.off = 1; r.clean_off = 3; r.retries = 2; r.layout = TBG_LAY_USED;
  uint8_t p[TBG_BYTES];
  uint32_t g = 0;
  tbg_encode(p, &r, 7);
  CHECK(sizeof r == 12 && p[22] == ID_A[6] && p[23] == TBG_LAY_USED);   /* the layout stands after the identity's 7 bytes */
  CHECK(tbg_decode(p, TBG_BYTES, &back, &g) && g == 7 && !memcmp(&back, &r, sizeof r));
  for (unsigned v = 0; v < 256; v++) {   /* in an older build's record byte 23 is a part of the identity: any value decodes, as it is */
    r.layout = (uint8_t)v;
    uint8_t q[TBG_BYTES];
    tbg_encode(q, &r, 7);
    CHECK(tbg_decode(q, TBG_BYTES, &back, &g) && back.layout == v && !memcmp(back.id, ID_A, TBG_ID_BYTES));
  }
  r.layout = TBG_LAY_USED;
  CHECK(!tbg_decode(p, TBG_BYTES - 1, &back, &g));
  CHECK(!tbg_decode(p, TBG_BYTES + 1, &back, &g));
  for (unsigned i = 0; i < TBG_BYTES; i++) {   /* every single-bit flip is refused */
    for (unsigned bit = 0; bit < 8; bit++) {
      uint8_t q[TBG_BYTES];
      memcpy(q, p, sizeof q);
      q[i] ^= (uint8_t)(1u << bit);
      CHECK(!tbg_decode(q, TBG_BYTES, &back, &g));
    }
  }
  struct { unsigned off; uint8_t v; } bad[] = {{5, TBG_K + 1}, {6, TBG_OFF_ERROR + 1}, {7, TBG_CLEAN_OFF + 1}, {8, TBG_RETRIES + 1}, {9, 1}, {4, 2}};
  for (unsigned i = 0; i < sizeof bad / sizeof bad[0]; i++) {   /* out-of-range fields with a right CRC */
    uint8_t q[TBG_BYTES];
    memcpy(q, p, sizeof q);
    q[bad[i].off] = bad[i].v;
    tbg_put32(q + 24, tbg_crc(q, 24));
    CHECK(!tbg_decode(q, TBG_BYTES, &back, &g));
  }
  tbg_encode(p, &r, 0);   /* generation 0 is never written */
  CHECK(!tbg_decode(p, TBG_BYTES, &back, &g));
}

static void put(Fake *f, unsigned b, const TBGRecord *r, uint32_t gen) { tbg_encode(f->data[b], r, gen); f->len[b] = TBG_BYTES; }

static void test_banks(void) {
  Fake f;
  TBGIO io;
  TBGRecord a, b, r;
  TBGStored s;
  tbg_fresh(&a, ID_A); a.count = 1;
  tbg_fresh(&b, ID_A); b.count = 2;
  fake_init(&f); io = io_of(&f);
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_NONE);
  put(&f, 0, &a, 5); put(&f, 1, &b, 6);
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_GOOD && r.count == 2 && s.bank == 1 && s.generation == 6);
  put(&f, 0, &a, 0xffffffffu); put(&f, 1, &b, 1);   /* generation wrap: 1 is newer than 0xffffffff */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_GOOD && r.count == 2 && s.bank == 1);
  s = (TBGStored){0xffffffffu, 0};                   /* and a write after 0xffffffff is number 1: no record has number 0 */
  CHECK(tbg_store(&io, &s, &b) && s.generation == 1 && s.bank == 1);
  put(&f, 0, &a, 9); put(&f, 1, &b, 9);              /* equal generations, different records */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_DAMAGED);
  put(&f, 0, &a, 1); put(&f, 1, &b, 0x80000001u);    /* half the range apart: no order */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_DAMAGED);
  put(&f, 0, &a, 9); put(&f, 1, &a, 9);              /* equal and the same: fine */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_GOOD && r.count == 1);
  put(&f, 0, &a, 3); put(&f, 1, &b, 4); f.data[1][20] ^= 1;   /* the newer bank corrupt: the older is used */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_GOOD && r.count == 1 && s.bank == 0);
  f.len[0] = -1;                                      /* one bank missing, the other corrupt */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_DAMAGED);
  f.len[1] = 0;                                       /* an empty file is damaged, not missing */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_DAMAGED);
  put(&f, 0, &a, 3); f.read_fail[1] = true;           /* one read fails, the other bank good: UNREADABLE with that bank */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_UNREADABLE && r.count == 1 && s.bank == 0 && s.generation == 3);
  f.read_fail[0] = true;                              /* both reads fail */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_ERROR);
  f.read_fail[0] = false; f.data[0][3] ^= 1;          /* one read fails, the other bank corrupt: an error, not damage */
  CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_ERROR);
}

static void test_count_and_clear(void) {
  Fake f;
  TBGRecord r;
  fake_init(&f);
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_ON && r.count == 1 && stored(&f).count == 1);
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_ON && stored(&f).count == 2);
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_ON && stored(&f).count == 3);
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_OFF_TRIPPED && stored(&f).off == 1);
  unsigned w = f.writes;
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_OFF_STAYS && f.writes == w);   /* an off boot writes nothing at the start */
  /* a clean boot ends the streak */
  fake_init(&f);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON);
  CHECK(boot(&f, ID_A, true, false, NULL) == TBG_ON && stored(&f).count == 0);   /* the clear needs no phone link */
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON && stored(&f).count == 1);
  /* two writes per clean boot, the mark and the clear */
  fake_init(&f);
  CHECK(boot(&f, ID_A, true, true, NULL) == TBG_ON && f.writes == 2);
  /* the clear is due only at N, from the arm */
  TBGIO io = io_of(&f);
  TBGStored s;
  unsigned d = tbg_boot(&io, true, ID_A, &r, &s, NULL);
  CHECK(tbg_clear(&io, d, &r, &s, 0, 0, N, L) == 0 && tbg_clear(&io, d, &r, &s, N - 1, 0, N, L) == 0);
  CHECK(tbg_clear(&io, d, &r, &s, N, 0, N, L) == 1 && stored(&f).count == 0);
  /* a failed clear is tried again and does not lower the count meanwhile */
  d = tbg_boot(&io, true, ID_A, &r, &s, NULL);
  f.write_fail[0] = f.write_fail[1] = true;
  CHECK(tbg_clear(&io, d, &r, &s, N, 0, N, L) == -1 && stored(&f).count == 1);
  f.write_fail[0] = f.write_fail[1] = false;
  CHECK(tbg_clear(&io, d, &r, &s, N + 60000u, 0, N, L) == 1 && stored(&f).count == 0);
}

static void test_probation(void) {
  Fake f;
  TBGRecord r;
  fake_init(&f);
  for (int i = 0; i < 3; i++) CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED);
  /* off boots: clean without the link do not count; clean with it do; unclean ones neither count nor reset */
  CHECK(boot(&f, ID_A, true, false, &r) == TBG_OFF_STAYS && stored(&f).clean_off == 0);
  CHECK(boot(&f, ID_A, true, true, &r) == TBG_OFF_STAYS && stored(&f).clean_off == 1);
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_OFF_STAYS && stored(&f).clean_off == 1);
  CHECK(boot(&f, ID_A, true, true, &r) == TBG_OFF_STAYS && stored(&f).clean_off == 2);
  CHECK(boot(&f, ID_A, true, true, &r) == TBG_OFF_STAYS && stored(&f).clean_off == 3);
  /* probation 1: count K written, one unclean boot trips again */
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_ON_PROBATION && r.count == TBG_K && r.retries == 1 && stored(&f).count == TBG_K);
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_OFF_TRIPPED && stored(&f).retries == 1 && stored(&f).clean_off == 0);
  for (int i = 0; i < 3; i++) CHECK(boot(&f, ID_A, true, true, NULL) == TBG_OFF_STAYS);
  /* probation 2 fails too: no third */
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_ON_PROBATION && r.retries == 2);
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_OFF_TRIPPED);
  for (int i = 0; i < 3; i++) CHECK(boot(&f, ID_A, true, true, NULL) == TBG_OFF_STAYS);
  unsigned w = f.writes;
  CHECK(boot(&f, ID_A, true, true, &r) == TBG_OFF_STAYS && f.writes == w && stored(&f).clean_off == TBG_CLEAN_OFF);
  /* a probation boot that clears brings the board back, the retries stay counted */
  fake_init(&f);
  for (int i = 0; i < 4; i++) (void)boot(&f, ID_A, false, true, NULL);
  for (int i = 0; i < 3; i++) (void)boot(&f, ID_A, true, true, NULL);
  CHECK(boot(&f, ID_A, true, true, &r) == TBG_ON_PROBATION && stored(&f).count == 0 && stored(&f).retries == 1);
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_ON && r.count == 1);
  /* back to a full K after the clear */
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON && boot(&f, ID_A, false, true, NULL) == TBG_ON);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED);
}

static void test_identity(void) {
  Fake f;
  TBGRecord r, old;
  fake_init(&f);
  /* another build's record, tripped with no retries left: a fresh record for this build */
  tbg_fresh(&old, ID_B); old.count = 3; old.off = 1; old.clean_off = 3; old.retries = 2;
  put(&f, 0, &old, 40);
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_ON && r.count == 1 && r.retries == 0 && !memcmp(stored(&f).id, ID_A, TBG_ID_BYTES));
  /* a TMG23 record met by a later build */
  fake_init(&f);
  for (int i = 0; i < 4; i++) (void)boot(&f, ID_A, false, true, NULL);
  CHECK(stored(&f).off == 1);
  CHECK(boot(&f, ID_B, false, true, &r) == TBG_ON && stored(&f).count == 1 && stored(&f).off == 0);
  /* the record goes on with generation order across the identity change */
  CHECK(boot(&f, ID_B, true, true, &r) == TBG_ON && stored(&f).count == 0);
  /* garbage in both banks: K - 1, so one more unclean boot trips */
  fake_init(&f);
  memset(f.data[0], 0xa5, TBG_BYTES); f.len[0] = TBG_BYTES;
  memset(f.data[1], 0x5a, 17); f.len[1] = 17;
  CHECK(boot(&f, ID_B, false, true, &r) == TBG_ON && r.count == TBG_K && stored(&f).count == TBG_K);
  CHECK(boot(&f, ID_B, false, true, &r) == TBG_OFF_TRIPPED);
  /* garbage, then a clean boot: back to 0 */
  fake_init(&f);
  memset(f.data[0], 0xff, TBG_BYTES); f.len[0] = TBG_BYTES;
  CHECK(boot(&f, ID_A, true, true, &r) == TBG_ON && stored(&f).count == 0);
}

static void test_io_failures(void) {
  Fake f;
  TBGIO io;
  TBGRecord r;
  TBGStored s;
  unsigned load;
  /* both reads fail: off, nothing written */
  fake_init(&f); io = io_of(&f);
  f.read_fail[0] = f.read_fail[1] = true;
  CHECK(tbg_boot(&io, true, ID_A, &r, &s, &load) == TBG_OFF_READ && load == TBG_LOAD_ERROR && f.writes == 0);
  CHECK(tbg_clear(&io, TBG_OFF_READ, &r, &s, N, L, N, L) == 1 && f.writes == 0);
  /* not mounted, no record: off, nothing written; a good record is taken anyway */
  fake_init(&f); io = io_of(&f);
  CHECK(tbg_boot(&io, false, ID_A, &r, &s, &load) == TBG_OFF_UNMOUNTED && f.writes == 0);
  (void)boot(&f, ID_A, false, true, NULL);
  CHECK(tbg_boot(&io, false, ID_A, &r, &s, &load) == TBG_ON && stored(&f).count == 2);
  /* the mark cannot be written (full or failing storage): off this boot, the stored count unchanged */
  fake_init(&f); io = io_of(&f);
  (void)boot(&f, ID_A, false, true, NULL);
  f.write_fail[0] = f.write_fail[1] = true;
  CHECK(tbg_boot(&io, true, ID_A, &r, &s, &load) == TBG_OFF_WRITE && stored(&f).count == 1);
  f.write_fail[0] = f.write_fail[1] = false;
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON && stored(&f).count == 2);
  /* the trip cannot be written: off now, and again next boot (count still K) */
  fake_init(&f); io = io_of(&f);
  for (int i = 0; i < 3; i++) (void)boot(&f, ID_A, false, true, NULL);
  f.write_fail[0] = f.write_fail[1] = true;
  CHECK(tbg_boot(&io, true, ID_A, &r, &s, &load) == TBG_OFF_TRIPPED && stored(&f).count == TBG_K && stored(&f).off == 0);
  f.write_fail[0] = f.write_fail[1] = false;
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED && stored(&f).off == 1);
}

static void test_power_cut(void) {
  Fake f;
  TBGIO io;
  TBGRecord r;
  TBGStored s;
  /* a cut during the mark: off this boot; the older bank (count 1) survives; the next boot counts on from it */
  fake_init(&f); io = io_of(&f);
  (void)boot(&f, ID_A, false, true, NULL);   /* bank 0, count 1 */
  f.cut[1] = 10;
  CHECK(tbg_boot(&io, true, ID_A, &r, &s, NULL) == TBG_OFF_WRITE && stored(&f).count == 1);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON && stored(&f).count == 2);
  /* a cut during the clear: the count is not lowered, and the next boot counts it */
  fake_init(&f); io = io_of(&f);
  (void)boot(&f, ID_A, false, true, NULL);
  unsigned d = tbg_boot(&io, true, ID_A, &r, &s, NULL);   /* count 2 in bank 1 */
  f.cut[0] = 27;
  CHECK(tbg_clear(&io, d, &r, &s, N, 0, N, L) == -1 && stored(&f).count == 2);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON && stored(&f).count == 3);
  /* a cut that leaves zero bytes behind */
  f.cut[1] = 0;   /* count 3 is in bank 0, so the trip goes to bank 1 */
  d = tbg_boot(&io, true, ID_A, &r, &s, NULL);
  CHECK(d == TBG_OFF_TRIPPED && f.len[1] == 0 && stored(&f).count == 3 && stored(&f).off == 0);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED && stored(&f).off == 1);
}


/* Probation's link condition with the link time fed in: an off boot past N counts only with at least L of link time, and
 * the link time adds up across disconnects, one tick at a time. */
static void tripped(Fake *f, TBGRecord *r, TBGStored *s, unsigned *d) {
  fake_init(f);
  for (int i = 0; i < 4; i++) (void)boot(f, ID_A, false, true, NULL);
  TBGIO io = io_of(f);
  *d = tbg_boot(&io, true, ID_A, r, s, NULL);
}
static void test_link_condition(void) {
  Fake f;
  TBGIO io;
  TBGRecord r;
  TBGStored s;
  unsigned d;
  tripped(&f, &r, &s, &d); io = io_of(&f);
  CHECK(d == TBG_OFF_STAYS && r.off == 1 && r.clean_off == 0);
  CHECK(tbg_clear(&io, d, &r, &s, N, 0, N, L) == 0);                    /* no link */
  CHECK(tbg_clear(&io, d, &r, &s, N, L - 1, N, L) == 0);                /* just below 3 min */
  CHECK(tbg_clear(&io, d, &r, &s, N + 3600000u, L - 1, N, L) == 0);     /* long up, still below: never counts */
  CHECK(stored(&f).clean_off == 0);
  CHECK(tbg_clear(&io, d, &r, &s, N - 1, L, N, L) == 0);                /* enough link, not yet N */
  CHECK(tbg_clear(&io, d, &r, &s, N, L, N, L) == 1 && stored(&f).clean_off == 1);   /* exactly 3 min */
  tripped(&f, &r, &s, &d); io = io_of(&f);
  CHECK(tbg_clear(&io, d, &r, &s, N, L + 1, N, L) == 1 && stored(&f).clean_off == 1);   /* above */
  tripped(&f, &r, &s, &d); io = io_of(&f);
  CHECK(tbg_clear(&io, d, &r, &s, N, 0xffffffffu, N, L) == 1 && stored(&f).clean_off == 1);
  /* accumulation: 1 s ticks, link up for 100 s, down for 600 s, up for 79 s: 179 s, not enough; one more tick: 180 s */
  uint32_t link = 0, up = 0;
  for (int i = 0; i < 100; i++) { link = tbg_link_add(link, 1000, true); up += 1000; }
  for (int i = 0; i < 600; i++) { link = tbg_link_add(link, 1000, false); up += 1000; }
  for (int i = 0; i < 79; i++) { link = tbg_link_add(link, 1000, true); up += 1000; }
  CHECK(link == 179000u && up == 779000u);
  tripped(&f, &r, &s, &d); io = io_of(&f);
  CHECK(tbg_clear(&io, d, &r, &s, N, link, N, L) == 0);
  link = tbg_link_add(link, 1000, true);
  CHECK(link == L && tbg_clear(&io, d, &r, &s, N, link, N, L) == 1 && stored(&f).clean_off == 1);
  /* a long gap between ticks (sleep) adds at most 2 s even with the link up; a disconnect adds nothing */
  CHECK(tbg_link_add(0, 900000u, true) == TBG_LINK_STEP_MAX_MS);
  CHECK(tbg_link_add(5000, 900000u, false) == 5000);
  CHECK(tbg_link_add(0xffffffffu - 10, 1000, true) == 0xffffffffu);
  /* the board-on clear needs no link at all */
  fake_init(&f); io = io_of(&f);
  d = tbg_boot(&io, true, ID_A, &r, &s, NULL);
  CHECK(d == TBG_ON && tbg_clear(&io, d, &r, &s, N, 0, N, L) == 1 && stored(&f).count == 0);
}

/* TMG23: the failure events' latch rule. With this boot's block: one true per bit, bits wrap at 16,
 * and 40 calls of every pair (a 4 Hz storm of 10 s) give one true each. With no block (before the decision): only bit 0
 * (161/1), every time; nothing else, ever. */
static void test_latch(void) {
  uint16_t mask = 0;
  CHECK(tbg_latch(&mask, 3) && !tbg_latch(&mask, 3) && tbg_latch(&mask, 4) && !tbg_latch(&mask, 4));
  CHECK(tbg_latch(&mask, 15) && !tbg_latch(&mask, 31) && mask == ((1u << 3) | (1u << 4) | (1u << 15)));
  mask = 0;
  unsigned trues = 0;
  for (int i = 0; i < 40; i++) for (unsigned b = 0; b < 16; b++) trues += tbg_latch(&mask, b);
  CHECK(trues == 16 && mask == 0xffffu);
  trues = 0;
  for (int i = 0; i < 40; i++) for (unsigned b = 1; b < 16; b++) trues += tbg_latch(NULL, b);
  CHECK(trues == 0 && tbg_latch(NULL, 0) && tbg_latch(NULL, 0) && tbg_latch(NULL, 16));
}

/* One bank unreadable while the other is good. The rule: the boot trips from
 * the good record with off = TBG_OFF_ERROR (a record already off keeps its kind) and clean_off 0, written with generation
 * + 1 to the unreadable bank. Read back good: TRIPPED, then the usual way back, whose probation uses no retry for an error
 * trip. Read back not good (or the write fails): OFF_READ, nothing more written this boot. Both unreadable: OFF_READ, no
 * write. Another build's identity starts fresh once the banks read. */
static bool bank_good(Fake *f, unsigned b, TBGRecord *r) {
  uint32_t g;
  return f->len[b] > 0 && !f->read_fail[b] && tbg_decode(f->data[b], f->len[b], r, &g);
}
static void two_boots(Fake *f, TBGIO *io) {   /* bank 0 count 1 (older), bank 1 count 2 (newest) */
  fake_init(f); *io = io_of(f);
  (void)boot(f, ID_A, false, true, NULL); (void)boot(f, ID_A, false, true, NULL);
}
static unsigned newest_bank(Fake *f) { TBGIO io = io_of(f); TBGRecord r; TBGStored s; CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_GOOD); return s.bank; }
static unsigned older_bank(Fake *f) { return newest_bank(f) ^ 1u; }
/* An error trip: one clean boot (the mark, count 1; then the clear, count 0, newest), then the older bank unreadable once:
 * the good record shows count 0 and no trip, the only case that gives an error trip. */
static void error_trip(Fake *f, TBGIO *io) {
  TBGRecord r; TBGStored s; unsigned load;
  fake_init(f); *io = io_of(f);
  (void)boot(f, ID_A, true, true, NULL);
  f->fail_once[older_bank(f)] = true;
  CHECK(tbg_boot(io, true, ID_A, &r, &s, &load) == TBG_OFF_TRIPPED && load == TBG_LOAD_UNREADABLE && r.off == TBG_OFF_ERROR && r.count == 0);
}
static void test_unreadable(void) {
  Fake f;
  TBGIO io;
  TBGRecord r, g;
  TBGStored s;
  unsigned load;
  /* Bank A (0) unreadable with B (1) good, and B unreadable with A good: a trip from the good record (count 2, resp. 1),
   * one write, to the unreadable bank, repairing it. */
  for (unsigned bad = 0; bad < 2; bad++) {
    two_boots(&f, &io);
    unsigned w = f.writes, want_count = bad == 0 ? 2u : 1u;
    /* a good record with any strike (count > 0) gives a crash trip */
    unsigned want_off = TBG_OFF_CRASH;
    f.read_fail[bad] = true; f.heal[bad] = true;
    CHECK(tbg_boot(&io, true, ID_A, &r, &s, &load) == TBG_OFF_TRIPPED && load == TBG_LOAD_UNREADABLE);
    CHECK(f.writes == w + 1 && s.bank == bad && r.off == want_off && r.clean_off == 0 && r.count == want_count);
    /* The next boot reads two good banks and goes by the newest record: the error trip, off, nothing due yet. */
    CHECK(bank_good(&f, 0, &g) && bank_good(&f, 1, &g));
    CHECK(tbg_load(&io, &g, &s) == TBG_LOAD_GOOD && s.bank == bad && g.off == want_off);
    w = f.writes;
    CHECK(tbg_boot(&io, true, ID_A, &r, &s, &load) == TBG_OFF_STAYS && load == TBG_LOAD_GOOD && f.writes == w);
  }
  /* The repair write itself fails (the write refused, or written but still unreadable): off this boot with one write
   * attempt, and nothing more this boot, even after N with the link up (no retry loop of writes). */
  for (int how = 0; how < 2; how++) {
    two_boots(&f, &io);
    unsigned w = f.writes;
    f.read_fail[1] = true;
    if (how == 0) f.write_fail[1] = true;   /* how 1: the write lands but the bank still cannot be read */
    unsigned d = tbg_boot(&io, true, ID_A, &r, &s, &load);
    CHECK(d == TBG_OFF_READ && load == TBG_LOAD_UNREADABLE && f.writes == w + 1);
    CHECK(tbg_clear(&io, d, &r, &s, N - 1, L, N, L) == 1 && tbg_clear(&io, d, &r, &s, 10 * N, 10 * L, N, L) == 1 && f.writes == w + 1);
  }
  /* Both banks unreadable: off, no write. */
  two_boots(&f, &io);
  {
    unsigned w = f.writes;
    f.read_fail[0] = f.read_fail[1] = true;
    unsigned d = tbg_boot(&io, true, ID_A, &r, &s, &load);
    CHECK(d == TBG_OFF_READ && load == TBG_LOAD_ERROR && f.writes == w && tbg_clear(&io, d, &r, &s, N, L, N, L) == 1 && f.writes == w);
  }
  /* An error trip, then TBG_CLEAN_OFF clean off boots, then probation: retries unchanged. Error trips again and again keep
   * getting their probation (more than TBG_RETRIES of them). */
  for (unsigned cycle = 0; cycle < TBG_RETRIES + 2u; cycle++) {
    /* cycle 0: error_trip; later: the clean probation left the mark (count K, older) and the clear (count 0, newest), and
     * the older bank is unreadable once */
    if (!cycle) error_trip(&f, &io);
    else {
      f.fail_once[older_bank(&f)] = true;
      CHECK(tbg_boot(&io, true, ID_A, &r, &s, &load) == TBG_OFF_TRIPPED && stored(&f).off == TBG_OFF_ERROR);
    }
    for (unsigned c = 1; c <= TBG_CLEAN_OFF; c++)
      CHECK(boot(&f, ID_A, true, true, NULL) == TBG_OFF_STAYS && stored(&f).clean_off == c);
    CHECK(boot(&f, ID_A, true, true, NULL) == TBG_ON_PROBATION && stored(&f).retries == 0 && stored(&f).count == 0);
  }
  /* A crash trip stays a crash trip when a storage error follows it: its probation uses a retry, and with the retries
   * used up it stays off. */
  two_boots(&f, &io);
  (void)boot(&f, ID_A, false, true, NULL);                       /* count 3 */
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED && stored(&f).off == TBG_OFF_CRASH);
  {
    TBGStored s0; CHECK(tbg_load(&io, &g, &s0) == TBG_LOAD_GOOD);
    f.fail_once[s0.bank ^ 1u] = true;   /* the older bank unreadable once */
  }
  CHECK(tbg_boot(&io, true, ID_A, &r, &s, &load) == TBG_OFF_TRIPPED && load == TBG_LOAD_UNREADABLE && stored(&f).off == TBG_OFF_CRASH);
  for (unsigned c = 1; c <= TBG_CLEAN_OFF; c++) (void)boot(&f, ID_A, true, true, NULL);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_PROBATION && stored(&f).retries == 1);
  /* the probation boot crashed; the next boot trips, the second probation uses the last retry, and then it
   * stays off with the retries used up. */
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED && stored(&f).off == TBG_OFF_CRASH);
  for (unsigned c = 1; c <= TBG_CLEAN_OFF; c++) (void)boot(&f, ID_A, true, true, NULL);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_PROBATION && stored(&f).retries == TBG_RETRIES);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED);
  for (unsigned c = 1; c <= TBG_CLEAN_OFF; c++) (void)boot(&f, ID_A, true, true, NULL);
  for (unsigned i = 0; i < 4; i++) CHECK(boot(&f, ID_A, true, true, NULL) == TBG_OFF_STAYS && stored(&f).retries == TBG_RETRIES);
  /* A new identity after an error trip starts fresh: on, count 1, nothing off. */
  error_trip(&f, &io);
  CHECK(stored(&f).off == TBG_OFF_ERROR);
  CHECK(boot(&f, ID_B, false, true, &r) == TBG_ON && r.count == 1 && r.off == 0 && r.clean_off == 0 && r.retries == 0);
}

/* The UNREADABLE trip is taken at the worst case of the one step the
 * unreadable bank may hold. */
static unsigned trip_on_error(Fake *f, unsigned bank, const uint8_t *id, TBGRecord *out) {
  TBGIO io = io_of(f); TBGRecord r; TBGStored s; unsigned load;
  f->fail_once[bank] = true;
  unsigned d = tbg_boot(&io, true, id, &r, &s, &load);
  CHECK(load == TBG_LOAD_UNREADABLE);
  if (out) *out = r;
  return d;
}
static void clean_offs(Fake *f, const uint8_t *id) {
  for (unsigned c = 1; c <= TBG_CLEAN_OFF; c++) CHECK(boot(f, id, true, true, NULL) == TBG_OFF_STAYS && stored(f).clean_off == c);
}
/* Crash trips with probations, all crashing, until the retries are used up: off = crash, retries = TBG_RETRIES. */
static void used_up(Fake *f, const uint8_t *id) {
  for (unsigned i = 0; i <= TBG_K; i++) (void)boot(f, id, false, true, NULL);
  for (unsigned p = 0; p < TBG_RETRIES; p++) {
    CHECK(stored(f).off == TBG_OFF_CRASH);
    clean_offs(f, id);
    CHECK(boot(f, id, false, true, NULL) == TBG_ON_PROBATION);
    CHECK(boot(f, id, false, true, NULL) == TBG_OFF_TRIPPED);
  }
  TBGRecord r = stored(f);
  CHECK(r.off == TBG_OFF_CRASH && r.retries == TBG_RETRIES && r.clean_off == 0);
}
static void test_round3(void) {
  Fake f;
  TBGIO io;
  TBGRecord r;
  /* B1 (attack.c A1): build A ran; build B's first boot crashes (mark 1, id B); the next boot finds B's bank unreadable
   * once and the good bank holds A's record. The trip carries B's identity, so the following boot goes by it: off. */
  fake_init(&f);
  (void)boot(&f, ID_A, true, true, NULL); (void)boot(&f, ID_A, true, true, NULL);
  CHECK(boot(&f, ID_B, false, true, &r) == TBG_ON && r.count == 1);
  CHECK(trip_on_error(&f, newest_bank(&f), ID_B, &r) == TBG_OFF_TRIPPED && !memcmp(r.id, ID_B, TBG_ID_BYTES) && r.off == TBG_OFF_ERROR);
  CHECK(!memcmp(stored(&f).id, ID_B, TBG_ID_BYTES));
  CHECK(boot(&f, ID_B, false, true, &r) == TBG_OFF_STAYS && r.off);
  /* A1b: the newest bank fails on every second boot, every boot crashes: the board is on no more than (1 + retries) * K
   * times (here it trips at the first error and stays off: no clean boot ever comes). */
  fake_init(&f);
  (void)boot(&f, ID_A, true, true, NULL); (void)boot(&f, ID_A, true, true, NULL);
  {
    unsigned on = 0;
    for (int i = 0; i < 40; i++) {
      if (i % 2) f.fail_once[newest_bank(&f)] = true;
      on += tbg_on(boot(&f, ID_B, false, true, NULL));
    }
    CHECK(on <= TBG_K * (1u + TBG_RETRIES) && on == 1);
  }
  /* S1, form 1 (attack.c A2): the newer bank holds a crash trip with the retries used up; it is unreadable once. The good
   * older record (off 0, count K) becomes a crash trip, not an error trip, and it stays off for good. */
  fake_init(&f);
  used_up(&f, ID_A);
  for (unsigned cyc = 0; cyc < 3; cyc++) {
    /* cycle 0: the newest bank (the crash trip) unreadable; later cycles: the older one, so the good record has
     * clean_off TBG_CLEAN_OFF (probation due) and the retry it would spend stays capped at TBG_RETRIES */
    CHECK(trip_on_error(&f, cyc ? older_bank(&f) : newest_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.off == TBG_OFF_CRASH && r.retries == TBG_RETRIES);
    clean_offs(&f, ID_A);
    for (unsigned i = 0; i < 3; i++) CHECK(boot(&f, ID_A, true, true, NULL) == TBG_OFF_STAYS);
  }
  /* S1, form 2: the older good record is at count K-1 and the newer bank (the K-th mark) is unreadable: a crash trip, whose
   * probation then uses a retry. */
  fake_init(&f);
  for (unsigned i = 0; i < TBG_K; i++) (void)boot(&f, ID_A, false, true, NULL);   /* counts 1..K, the board on each time */
  CHECK(stored(&f).count == TBG_K && stored(&f).off == 0);
  CHECK(trip_on_error(&f, newest_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.count == TBG_K - 1 && r.off == TBG_OFF_CRASH);
  clean_offs(&f, ID_A);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_PROBATION && stored(&f).retries == 1);
  /* S2 (attack.c A3): a probation boot crashes and its mark (retries + 1) is unreadable on the next boot. The good record
   * is the probation-due crash trip: the retry is spent anyway, so there are TBG_RETRIES probations in all, then off. */
  fake_init(&f);
  for (unsigned i = 0; i <= TBG_K; i++) (void)boot(&f, ID_A, false, true, NULL);
  {
    unsigned probations = 0;
    for (unsigned cyc = 0; cyc < TBG_RETRIES + 3u; cyc++) {
      clean_offs(&f, ID_A);
      unsigned d = boot(&f, ID_A, false, true, NULL);
      if (d == TBG_OFF_STAYS) break;
      CHECK(d == TBG_ON_PROBATION);
      probations++;
      CHECK(trip_on_error(&f, newest_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.off == TBG_OFF_CRASH && r.retries == probations);
    }
    CHECK(probations == TBG_RETRIES && stored(&f).retries == TBG_RETRIES && stored(&f).off == TBG_OFF_CRASH);
    for (unsigned i = 0; i < 3; i++) CHECK(boot(&f, ID_A, true, true, NULL) == TBG_OFF_STAYS);
  }
  /* S3a: clean_off is 0 after an UNREADABLE trip: an error trip with 2 clean off boots, its older bank unreadable. */
  error_trip(&f, &io);
  (void)boot(&f, ID_A, true, true, NULL); (void)boot(&f, ID_A, true, true, NULL);
  CHECK(stored(&f).clean_off == 2);
  CHECK(trip_on_error(&f, older_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.clean_off == 0 && stored(&f).clean_off == 0);
  /* S3b: retries are kept when no probation was due: an on record with retries 1, and a crash trip with retries 1 and
   * clean_off below TBG_CLEAN_OFF. */
  fake_init(&f);
  for (unsigned i = 0; i <= TBG_K; i++) (void)boot(&f, ID_A, false, true, NULL);
  clean_offs(&f, ID_A);
  CHECK(boot(&f, ID_A, true, true, NULL) == TBG_ON_PROBATION && stored(&f).retries == 1 && stored(&f).count == 0);
  /* the older bank (the probation mark, count K) unreadable; the good newest is the clear (count 0, retries 1) */
  CHECK(trip_on_error(&f, older_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.off == TBG_OFF_ERROR && r.retries == 1);
  fake_init(&f);
  for (unsigned i = 0; i <= TBG_K; i++) (void)boot(&f, ID_A, false, true, NULL);
  clean_offs(&f, ID_A);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_PROBATION && boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED);
  (void)boot(&f, ID_A, true, true, NULL); (void)boot(&f, ID_A, true, true, NULL);
  CHECK(stored(&f).off == TBG_OFF_CRASH && stored(&f).retries == 1 && stored(&f).clean_off == 2);
  CHECK(trip_on_error(&f, older_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.off == TBG_OFF_CRASH && r.retries == 1);
  /* An error trip whose probation was due becomes a crash trip (the free probation's mark may be lost), with no retry
   * spent now; its next probation spends one. */
  error_trip(&f, &io);
  clean_offs(&f, ID_A);
  CHECK(trip_on_error(&f, older_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.off == TBG_OFF_CRASH && r.retries == 0 && r.clean_off == 0);
  clean_offs(&f, ID_A);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_PROBATION && stored(&f).retries == 1);
  /* An error trip not due, older bank unreadable: still an error trip (count 0, not a crash trip, not due). */
  error_trip(&f, &io);
  (void)boot(&f, ID_A, true, true, NULL);
  CHECK(trip_on_error(&f, older_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.off == TBG_OFF_ERROR && r.count == 0);
  /* An on record with count 0 (after a clear) but another build's identity: fresh, so an error trip with this build's id;
   * another build's record with count 2: fresh (count 0), an error trip too. */
  fake_init(&f);
  (void)boot(&f, ID_B, false, true, NULL); (void)boot(&f, ID_B, false, true, NULL);
  CHECK(trip_on_error(&f, newest_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.off == TBG_OFF_ERROR && r.count == 0 && !memcmp(r.id, ID_A, TBG_ID_BYTES));
  /* S3c: an error trip comes back on probation with the retries already at TBG_RETRIES. */
  fake_init(&f);
  for (unsigned p = 0; p < TBG_RETRIES; p++) {   /* crash until the trip, then a clean probation: retries + 1 */
    unsigned d, n = 0;
    while ((d = boot(&f, ID_A, false, true, NULL)) != TBG_OFF_TRIPPED && n++ < 2 * TBG_K) {}
    CHECK(d == TBG_OFF_TRIPPED);
    clean_offs(&f, ID_A);
    CHECK(boot(&f, ID_A, true, true, NULL) == TBG_ON_PROBATION);
  }
  CHECK(stored(&f).retries == TBG_RETRIES && stored(&f).off == 0 && stored(&f).count == 0);
  CHECK(trip_on_error(&f, older_bank(&f), ID_A, &r) == TBG_OFF_TRIPPED && r.off == TBG_OFF_ERROR && r.retries == TBG_RETRIES);
  clean_offs(&f, ID_A);
  CHECK(boot(&f, ID_A, true, true, NULL) == TBG_ON_PROBATION && stored(&f).retries == TBG_RETRIES);
}

/* TMG24: the first TMG24 boot over every state another build may have left in the guard record ("another build's record
 * becomes a fresh TMG24 record"). The two identities are the real ones: TMG23's build (identity fe7eaaea2f6977bb..., the
 * TMG23 candidate ZIP's identity.sha256) and TMG24's (833417f5328574ab..., the TMG24 candidate's); the guard compares
 * their first TBG_ID_BYTES. TMG23 wrote eight of them: the eighth (ID8_TMG23) stands where this code has the layout. For
 * each state: the decision, the bytes of every bank afterwards (byte for byte against tbg_encode of the expected record and
 * generation), the record returned, and no crash (the runner builds with ASan and UBSan). tb_guard.c's glue reads a bank of
 * 29 bytes at most (TBG_BYTES + 1); the fake does the same. */
static const uint8_t ID_TMG23[TBG_ID_BYTES] = {0xfe, 0x7e, 0xaa, 0xea, 0x2f, 0x69, 0x77}, ID8_TMG23 = 0xbb;
static const uint8_t ID_TMG24[TBG_ID_BYTES] = {0x83, 0x34, 0x17, 0xf5, 0x32, 0x85, 0x74};
static void put_rec(Fake *f, unsigned b, const TBGRecord *r, uint32_t gen) { tbg_encode(f->data[b], r, gen); f->len[b] = TBG_BYTES; }
static TBGRecord rec_lay(const uint8_t *id, unsigned count, unsigned off, unsigned clean_off, unsigned retries, unsigned layout) {
  TBGRecord r; memcpy(r.id, id, TBG_ID_BYTES); r.layout = (uint8_t)layout; r.count = (uint8_t)count; r.off = (uint8_t)off; r.clean_off = (uint8_t)clean_off; r.retries = (uint8_t)retries; return r;
}
static TBGRecord rec_of(const uint8_t *id, unsigned count, unsigned off, unsigned clean_off, unsigned retries) { return rec_lay(id, count, off, clean_off, retries, TBG_LAY_NONE); }
/* A record as TMG23's build wrote it, all eight identity bytes. */
static TBGRecord rec_tmg23(unsigned count, unsigned off, unsigned clean_off, unsigned retries) { return rec_lay(ID_TMG23, count, off, clean_off, retries, ID8_TMG23); }
static bool bank_is(const Fake *f, unsigned b, const TBGRecord *r, uint32_t gen) {
  uint8_t want[TBG_BYTES]; tbg_encode(want, r, gen);
  return f->len[b] == (int)TBG_BYTES && !memcmp(f->data[b], want, TBG_BYTES);
}
static bool rec_eq(const TBGRecord *a, const TBGRecord *b) {
  return !memcmp(a->id, b->id, TBG_ID_BYTES) && a->layout == b->layout && a->count == b->count && a->off == b->off && a->clean_off == b->clean_off && a->retries == b->retries;
}
static unsigned first_tmg24_boot(Fake *f, bool mounted, TBGRecord *r, TBGStored *s, unsigned *load) {
  TBGIO io = io_of(f);
  return tbg_boot(&io, mounted, ID_TMG24, r, s, load);
}
static void test_tmg23_to_tmg24(void) {
  const TBGRecord fresh_on = rec_of(ID_TMG24, 1, 0, 0, 0);          /* a fresh record with this boot's mark */
  const TBGRecord fresh_damaged = rec_of(ID_TMG24, TBG_K, 0, 0, 0);  /* a damaged store: fresh with K - 1 strikes, plus the mark */
  unsigned cases = 0;
  /* 1. no record at all (TMG22 and older have no guard): fresh, on, generation 1 in bank 0 */
  { Fake f; fake_init(&f); TBGRecord r; TBGStored s; unsigned load;
    CHECK(first_tmg24_boot(&f, true, &r, &s, &load) == TBG_ON && load == TBG_LOAD_NONE);
    CHECK(rec_eq(&r, &fresh_on) && s.bank == 0 && s.generation == 1 && bank_is(&f, 0, &fresh_on, 1) && f.len[1] == -1); cases++; }
  /* 2. every good record TMG23's build can write: count 0..K, off 0 (on), 1 (crash trip) and 2 (error trip), every clean_off
   *    and every retries value, in either bank or in both (the newer one chosen). Identity first: each becomes TMG24's fresh
   *    record, on, with count 1, written to the other bank with generation + 1; the bank read is left as it was. A TMG23
   *    trip or count never carries into TMG24 (the new build gets its own K strikes and retries). Also with storage not
   *    shown mounted: a good bank is taken either way. */
  for (unsigned count = 0; count <= TBG_K; count++)
    for (unsigned off = 0; off <= TBG_OFF_ERROR; off++)
      for (unsigned clean = 0; clean <= TBG_CLEAN_OFF; clean++)
        for (unsigned retries = 0; retries <= TBG_RETRIES; retries++)
          for (unsigned layout = 0; layout < 3; layout++)     /* 0: bank 0 only, 1: bank 1 only, 2: both (bank 1 newer) */
            for (int mounted = 0; mounted < 2; mounted++) {
              Fake f; fake_init(&f);
              const TBGRecord old = rec_tmg23(count, off, clean, retries), older = rec_tmg23(0, 0, 0, 0);
              unsigned newest = layout == 0 ? 0u : 1u;
              uint32_t gen = 41;
              if (layout == 2) { put_rec(&f, 0, &older, gen - 1); put_rec(&f, 1, &old, gen); }
              else put_rec(&f, newest, &old, gen);
              uint8_t kept[TBG_BYTES]; memcpy(kept, f.data[newest], TBG_BYTES);
              TBGRecord r; TBGStored s; unsigned load;
              unsigned d = first_tmg24_boot(&f, mounted != 0, &r, &s, &load);
              CHECK(d == TBG_ON && load == TBG_LOAD_GOOD && rec_eq(&r, &fresh_on));
              CHECK(s.bank == (newest ^ 1u) && s.generation == gen + 1 && bank_is(&f, newest ^ 1u, &fresh_on, gen + 1));
              CHECK(!memcmp(f.data[newest], kept, TBG_BYTES) && f.writes == 1);
              cases++;
            }
  /* 3. a TMG23 record that does not decode, alone in bank 0 (bank 1 missing): a bad CRC, a short file (27 bytes, and
   *    empty), a long one (29 bytes read: the 28-byte record plus one), a wrong magic, version 2, a count, off, clean_off
   *    or retries past their range, a nonzero padding byte and generation 0. Each is DAMAGED: no good bank, so TMG24 takes
   *    the damaged rule, a fresh record with K - 1 strikes plus this boot's mark (count K: one unclean boot trips it), on,
   *    written over bank 0 with generation 1. Unmounted with nothing good: off this boot, nothing written. */
  for (unsigned kind = 0; kind < 13; kind++)
    for (int mounted = 0; mounted < 2; mounted++) {
      Fake f; fake_init(&f);
      const TBGRecord old = rec_tmg23(1, 0, 0, 0);
      put_rec(&f, 0, &old, 9);
      uint8_t *p = f.data[0];
      switch (kind) {
        case 0: p[24] ^= 0x01; break;                                   /* bad CRC */
        case 1: f.len[0] = TBG_BYTES - 1; break;                        /* short */
        case 2: f.len[0] = 0; break;                                    /* empty file */
        case 3: p[TBG_BYTES] = 0x5a; f.len[0] = TBG_BYTES + 1; break;  /* long (the reader's cap) */
        case 4: p[0] = 'X'; tbg_put32(p + 24, tbg_crc(p, 24)); break;   /* wrong magic, CRC fixed */
        case 5: p[4] = 2; tbg_put32(p + 24, tbg_crc(p, 24)); break;     /* version 2, CRC fixed */
        case 6: p[5] = TBG_K + 1; tbg_put32(p + 24, tbg_crc(p, 24)); break;
        case 7: p[6] = TBG_OFF_ERROR + 1; tbg_put32(p + 24, tbg_crc(p, 24)); break;
        case 8: p[7] = TBG_CLEAN_OFF + 1; tbg_put32(p + 24, tbg_crc(p, 24)); break;
        case 9: p[8] = TBG_RETRIES + 1; tbg_put32(p + 24, tbg_crc(p, 24)); break;
        case 10: p[10] = 1; tbg_put32(p + 24, tbg_crc(p, 24)); break;  /* padding */
        case 11: tbg_put32(p + 12, 0); tbg_put32(p + 24, tbg_crc(p, 24)); break;   /* generation 0 */
        case 12: memset(p, 0xff, TBG_BYTES); break;                     /* erased flash */
      }
      uint8_t before[TBG_BYTES + 1]; memcpy(before, p, sizeof before); int len_before = f.len[0];
      TBGRecord r; TBGStored s; unsigned load;
      unsigned d = first_tmg24_boot(&f, mounted != 0, &r, &s, &load);
      CHECK(load == TBG_LOAD_DAMAGED);
      if (mounted) {
        CHECK(d == TBG_ON && rec_eq(&r, &fresh_damaged) && s.bank == 0 && s.generation == 1 && bank_is(&f, 0, &fresh_damaged, 1) && f.len[1] == -1);
      } else {
        CHECK(d == TBG_OFF_UNMOUNTED && f.writes == 0 && f.len[0] == len_before && !memcmp(f.data[0], before, sizeof before));
      }
      cases++;
    }
  /* 4. a good TMG23 record in bank 1 next to a damaged bank 0: the good one is taken, so the identity rule gives the
   *    fresh record (count 1, not the damaged rule's K), written over the damaged bank 0 with generation + 1 */
  { Fake f; fake_init(&f); const TBGRecord old = rec_tmg23(2, TBG_OFF_CRASH, 1, 1);
    put_rec(&f, 1, &old, 77); memset(f.data[0], 0, TBG_BYTES); f.len[0] = 13;
    TBGRecord r; TBGStored s; unsigned load;
    CHECK(first_tmg24_boot(&f, true, &r, &s, &load) == TBG_ON && load == TBG_LOAD_GOOD && rec_eq(&r, &fresh_on));
    CHECK(s.bank == 0 && s.generation == 78 && bank_is(&f, 0, &fresh_on, 78) && bank_is(&f, 1, &old, 77)); cases++; }
  /* 5. both banks TMG23's at the same generation with different contents (CRC-good but conflicting; TMG23 never writes
   *    that, so only corruption gives it): DAMAGED, the fresh record with K is written to bank 0 with generation 1, but the
   *    read-back then finds bank 1's generation 5 newer, so the store does not hold: OFF_WRITE this boot (off, toward
   *    stock). The next boot reads bank 1's TMG23 record as the newest good one and takes the identity rule: on, count 1,
   *    generation 6 in bank 0. Asserted as the code behaves (two boots, then normal). */
  { Fake f; fake_init(&f); const TBGRecord a = rec_tmg23(1, 0, 0, 0), b = rec_tmg23(2, 0, 0, 0);
    put_rec(&f, 0, &a, 5); put_rec(&f, 1, &b, 5);
    TBGRecord r; TBGStored s; unsigned load;
    CHECK(first_tmg24_boot(&f, true, &r, &s, &load) == TBG_OFF_WRITE && load == TBG_LOAD_DAMAGED && rec_eq(&r, &fresh_damaged));
    CHECK(bank_is(&f, 0, &fresh_damaged, 1) && bank_is(&f, 1, &b, 5) && f.writes == 1);
    CHECK(first_tmg24_boot(&f, true, &r, &s, &load) == TBG_ON && load == TBG_LOAD_GOOD && rec_eq(&r, &fresh_on));
    CHECK(s.bank == 0 && s.generation == 6 && bank_is(&f, 0, &fresh_on, 6) && bank_is(&f, 1, &b, 5)); cases++; }
  /* 6. one bank unreadable (an I/O error) and the other a good TMG23 record, for each TMG23 state: the identity rule first
   *    (a fresh TMG24 record, count 0, not off), then the trip from it: an error trip (off 2, clean_off 0, count 0, retries
   *    0), written to the unreadable bank with generation + 1. If that rewrite reads back (heal), TRIPPED; if the bank
   *    still cannot be read, OFF_READ, and the good TMG23 bank is untouched. Never on, whatever TMG23 left. */
  for (unsigned count = 0; count <= TBG_K; count++)
    for (unsigned off = 0; off <= TBG_OFF_ERROR; off++)
      for (unsigned bad = 0; bad < 2; bad++)
        for (int heal = 0; heal < 2; heal++) {
          Fake f; fake_init(&f);
          const TBGRecord old = rec_tmg23(count, off, off ? TBG_CLEAN_OFF : 0, 1);
          put_rec(&f, bad ^ 1u, &old, 30);
          f.read_fail[bad] = true; f.heal[bad] = heal != 0;
          TBGRecord r; TBGStored s; unsigned load;
          unsigned d = first_tmg24_boot(&f, true, &r, &s, &load);
          const TBGRecord trip = rec_of(ID_TMG24, 0, TBG_OFF_ERROR, 0, 0);
          CHECK(load == TBG_LOAD_UNREADABLE && rec_eq(&r, &trip) && f.writes == 1 && bank_is(&f, bad ^ 1u, &old, 30));
          if (heal) CHECK(d == TBG_OFF_TRIPPED && s.bank == bad && s.generation == 31 && bank_is(&f, bad, &trip, 31));
          else CHECK(d == TBG_OFF_READ);
          cases++;
        }
  /* 7. both banks unreadable: OFF_READ, nothing written */
  { Fake f; fake_init(&f); f.read_fail[0] = f.read_fail[1] = true; TBGRecord r; TBGStored s; unsigned load;
    CHECK(first_tmg24_boot(&f, true, &r, &s, &load) == TBG_OFF_READ && load == TBG_LOAD_ERROR && f.writes == 0); cases++; }
  /* 8. the mark cannot be written over a TMG23 record: OFF_WRITE this boot, the TMG23 bank untouched */
  { Fake f; fake_init(&f); const TBGRecord old = rec_tmg23(0, 0, 0, 0); put_rec(&f, 0, &old, 3); f.write_fail[1] = true;
    TBGRecord r; TBGStored s; unsigned load;
    CHECK(first_tmg24_boot(&f, true, &r, &s, &load) == TBG_OFF_WRITE && bank_is(&f, 0, &old, 3)); cases++; }
  /* 9. after the first TMG24 boot the record is TMG24's: a second, clean boot clears it, and a later TMG23 record cannot
   *    reappear through the guard (it only ever writes this build's identity) */
  { Fake f; fake_init(&f); const TBGRecord old = rec_tmg23(TBG_K, TBG_OFF_CRASH, 0, TBG_RETRIES); put_rec(&f, 0, &old, 12);
    TBGRecord r;
    CHECK(boot(&f, ID_TMG24, true, true, &r) == TBG_ON && r.count == 0 && !memcmp(r.id, ID_TMG24, TBG_ID_BYTES));
    CHECK(boot(&f, ID_TMG24, false, false, &r) == TBG_ON && r.count == 1 && !memcmp(r.id, ID_TMG24, TBG_ID_BYTES)); cases++; }
  CHECK(cases == 1 + 4 * 3 * 4 * 3 * 3 * 2 + 13 * 2 + 1 + 1 + 4 * 3 * 2 * 2 + 1 + 1 + 1);
  printf("tmg23->tmg24: %u record states, each with its decision and bank bytes\n", cases);
}

/* ---- a stored layout ---- */
/* This build's record with a layout, the only bank there is. */
static void with_layout(Fake *f, unsigned count, unsigned off, unsigned clean_off, unsigned retries, unsigned layout) {
  const TBGRecord r = rec_lay(ID_A, count, off, clean_off, retries, layout);
  fake_init(f); put_rec(f, 0, &r, 5);
}
static bool stored_is(Fake *f, unsigned count, unsigned off, unsigned clean_off, unsigned retries, unsigned layout) {
  const TBGRecord want = rec_lay(ID_A, count, off, clean_off, retries, layout), got = stored(f);
  return rec_eq(&got, &want);
}
static void test_set_aside(void) {
  Fake f; TBGIO io; TBGRecord r; TBGStored s;
  /* three starts that crash with the layout in use; the fourth sets it aside and marks itself in one write */
  with_layout(&f, 0, 0, 0, 0, TBG_LAY_USED);
  for (unsigned k = 1; k <= TBG_K; k++) CHECK(boot(&f, ID_A, false, true, &r) == TBG_ON && r.layout == TBG_LAY_USED && stored_is(&f, k, 0, 0, 0, TBG_LAY_USED));
  unsigned w = f.writes;
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_ON_BUILTIN && f.writes == w + 1);
  CHECK(r.layout == TBG_LAY_SUSPENDED && r.count == TBG_K && stored_is(&f, TBG_K, 0, 0, 0, TBG_LAY_SUSPENDED));
  /* it crashes too: the board goes off, as without a layout, and the way back is the usual one, with the layout still set aside */
  CHECK(boot(&f, ID_A, false, true, &r) == TBG_OFF_TRIPPED && stored_is(&f, TBG_K, TBG_OFF_CRASH, 0, 0, TBG_LAY_SUSPENDED));
  for (unsigned c = 1; c <= TBG_CLEAN_OFF; c++) CHECK(boot(&f, ID_A, true, true, NULL) == TBG_OFF_STAYS && stored_is(&f, TBG_K, TBG_OFF_CRASH, c, 0, TBG_LAY_SUSPENDED));
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_PROBATION && stored_is(&f, TBG_K, 0, 0, 1, TBG_LAY_SUSPENDED));
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED && stored_is(&f, TBG_K, TBG_OFF_CRASH, 0, 1, TBG_LAY_SUSPENDED));

  /* the fourth start stays up: the count is cleared, the layout stays set aside, and three more crashes trip: no second try */
  with_layout(&f, 0, 0, 0, 0, TBG_LAY_USED);
  for (unsigned k = 1; k <= TBG_K; k++) CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON);
  CHECK(boot(&f, ID_A, true, false, NULL) == TBG_ON_BUILTIN && stored_is(&f, 0, 0, 0, 0, TBG_LAY_SUSPENDED));
  for (unsigned k = 1; k <= TBG_K; k++) CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON && stored_is(&f, k, 0, 0, 0, TBG_LAY_SUSPENDED));
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED && stored_is(&f, TBG_K, TBG_OFF_CRASH, 0, 0, TBG_LAY_SUSPENDED));

  /* the one write is refused, or cut: the board is off on this start, and the next one tries again */
  for (unsigned k = F_REFUSE; k < F_KINDS; k++) {
    with_layout(&f, TBG_K, 0, 0, 0, TBG_LAY_USED); f.fault[1] = k; f.wn = 0;
    CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_WRITE && stored_is(&f, TBG_K, 0, 0, 0, TBG_LAY_USED));
    f.fault[1] = F_NONE; f.lost = false;
    CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_BUILTIN && stored_is(&f, TBG_K, 0, 0, 0, TBG_LAY_SUSPENDED));
  }
  /* the probation after a storage error keeps the layout in use; when it crashes, the built-in layout gets its start */
  with_layout(&f, 0, TBG_OFF_ERROR, TBG_CLEAN_OFF, 0, TBG_LAY_USED);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_PROBATION && stored_is(&f, TBG_K, 0, 0, 0, TBG_LAY_USED));
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_BUILTIN && stored_is(&f, TBG_K, 0, 0, 0, TBG_LAY_SUSPENDED));
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED);
  /* the phone sends a layout on the built-in start: in use again with the count as it is, so a crash sets that one aside */
  with_layout(&f, TBG_K, 0, 0, 0, TBG_LAY_USED); io = io_of(&f);
  unsigned d = tbg_boot(&io, true, ID_A, &r, &s, NULL);
  CHECK(d == TBG_ON_BUILTIN && tbg_layout_put(&io, d, &r, &s, TBG_LAY_USED) && stored_is(&f, TBG_K, 0, 0, 0, TBG_LAY_USED));
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON_BUILTIN && boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED);
}
/* One bank unreadable, the other good, with each state of the layout: a crash trip sets the layout aside, because the lost
 * record may have said so; an error trip keeps it. Every other field as without a layout. */
static void test_unreadable_layout(void) {
  for (unsigned i = 0; i < 4 * 3 * 4 * 3 * 3; i++)
    for (unsigned bad = 0; bad < 2; bad++)
      for (int how = 0; how < 3; how++) {   /* the rewrite repairs the bank; it is refused; it lands and the bank still can't be read */
        const unsigned count = i % 4, off = i / 4 % 3, clean_off = i / 12 % 4, retries = i / 48 % 3, layout = i / 144;
        const TBGRecord good = rec_lay(ID_A, count, off, clean_off, retries, layout);
        Fake f; fake_init(&f); put_rec(&f, bad ^ 1u, &good, 30);
        f.read_fail[bad] = true; f.heal[bad] = how == 0; f.write_fail[bad] = how == 1;
        const bool due = off && clean_off == TBG_CLEAN_OFF, crash = off == TBG_OFF_CRASH || due || count;   /* as test_round3 */
        const TBGRecord want = rec_lay(ID_A, count, crash ? TBG_OFF_CRASH : TBG_OFF_ERROR, 0,
                                       off == TBG_OFF_CRASH && due && retries < TBG_RETRIES ? retries + 1 : retries, crash ? TBG_LAY_SUSPENDED : layout);
        TBGIO io = io_of(&f); TBGRecord r; TBGStored s;
        CHECK(tbg_boot(&io, true, ID_A, &r, &s, NULL) == (how ? TBG_OFF_READ : TBG_OFF_TRIPPED) && rec_eq(&r, &want) && f.writes == 1);
        CHECK(bank_is(&f, bad ^ 1u, &good, 30) && (how == 1 ? f.len[bad] == -1 : bank_is(&f, bad, &want, 31)));
      }
}
/* The phone's two writes, on every decision (9 is none) and every record. A layout stored: in use, only with the board on.
 * None stored any more: only from in use. A RESET: none, and an off record becomes one marked try at the next start. The count
 * never goes down but for that try. Refused, or a write that fails: the record stays as it was, in memory and stored. */
static void test_layout_put_and_reset(void) {
  for (unsigned d = 0; d <= 9; d++)
    for (unsigned i = 0; i < 4 * 3 * 4 * 3 * 3; i++)
      for (unsigned what = 0; what < 5; what++)   /* put 0 to 3, reset */
        for (int broken = 0; broken < 2; broken++) {
          const TBGRecord was = rec_lay(ID_A, i % 4, i / 4 % 3, i / 12 % 4, i / 48 % 3, i / 144);
          const bool on = d == 0 || d == 1 || d == 8, known = on || d == 2 || d == 3;
          Fake f; fake_init(&f); put_rec(&f, 1, &was, 8); f.write_fail[0] = broken;
          TBGIO io = io_of(&f); TBGRecord r = was, want = was; TBGStored s = {8, 1};
          bool allowed, ok;
          if (what == 4) {
            allowed = known;
            want.layout = TBG_LAY_NONE;
            if (was.off) { want.off = 0; want.clean_off = 0; want.count = 2; }
            ok = tbg_reset(&io, d, &r, &s);
          } else {
            allowed = on && (what == TBG_LAY_USED || (what == TBG_LAY_NONE && was.layout != TBG_LAY_SUSPENDED));
            want.layout = (uint8_t)what;
            ok = tbg_layout_put(&io, d, &r, &s, what);
          }
          const bool write = allowed && !rec_eq(&want, &was);
          CHECK(ok == (allowed && !(write && broken)) && f.writes == (write ? 1u : 0u));
          if (write && !broken) CHECK(rec_eq(&r, &want) && s.bank == 0 && s.generation == 9 && bank_is(&f, 0, &want, 9));
          else CHECK(rec_eq(&r, &was) && s.bank == 1 && s.generation == 8 && f.len[0] == -1);
          CHECK(bank_is(&f, 1, &was, 8) && (r.count >= was.count || (what == 4 && was.off && was.count == 3 && r.count == 2)));
        }
  /* a RESET on an off start: the clean start is not counted into it afterwards, and the next start is the one try */
  Fake f; TBGRecord r; TBGStored s;
  with_layout(&f, TBG_K, TBG_OFF_CRASH, 1, TBG_RETRIES, TBG_LAY_SUSPENDED);
  TBGIO io = io_of(&f);
  unsigned d = tbg_boot(&io, true, ID_A, &r, &s, NULL);
  CHECK(d == TBG_OFF_STAYS && tbg_reset(&io, d, &r, &s) && stored_is(&f, TBG_K - 1, 0, 0, TBG_RETRIES, TBG_LAY_NONE));
  unsigned w = f.writes;
  CHECK(tbg_clear(&io, d, &r, &s, N, L, N, L) == 1 && f.writes == w);
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_ON && stored_is(&f, TBG_K, 0, 0, TBG_RETRIES, TBG_LAY_NONE));
  CHECK(boot(&f, ID_A, false, true, NULL) == TBG_OFF_TRIPPED && stored(&f).retries == TBG_RETRIES);
}
/* What the phone reads: bit 16 set aside, 17 the board doesn't run, 18 not known; bits 24-25 off, 26-27 count, 28-29
 * clean_off, 30-31 retries. The numbers are written out here, because the phone has them too. */
static void test_report(void) {
  CHECK(TBG_REP_SUSPENDED == 0x10000u && TBG_REP_NOT_ON == 0x20000u && TBG_REP_UNKNOWN == 0x40000u);
  for (unsigned d = 0; d <= 9; d++)
    for (unsigned i = 0; i < 4 * 3 * 4 * 3 * 3; i++) {
      const unsigned count = i % 4, off = i / 4 % 3, clean_off = i / 12 % 4, retries = i / 48 % 3, layout = i / 144;
      const TBGRecord r = rec_lay(ID_A, count, off, clean_off, retries, layout);
      const uint32_t fields = off * 0x1000000u + count * 0x4000000u + clean_off * 0x10000000u + retries * 0x40000000u;
      uint32_t want = 0x60000u;                                                   /* off-write, off-read, off-unmounted, off-notimer */
      if (d == 0 || d == 1 || d == 8) want = fields + (layout == 2 ? 0x10000u : 0u);
      if (d == 2 || d == 3) want = fields + (layout == 2 ? 0x30000u : 0x20000u);
      CHECK(tbg_report(d, &r) == want);
    }
}

/* ---- against TMG28's own code (tmg28_guard.h) ---- */
static const uint8_t ID8_A[T28_ID_BYTES] = {1, 2, 3, 4, 5, 6, 7, 8};       /* the same build as ID_A */
static const uint8_t ID8_B[T28_ID_BYTES] = {9, 9, 9, 9, 9, 9, 9, 9};       /* another one, as ID_B */
_Static_assert(TBG_K == T28_K && TBG_RETRIES == T28_RETRIES && TBG_CLEAN_OFF == T28_CLEAN_OFF && TBG_BYTES == T28_BYTES, "TMG28's limits");
static T28IO io28_of(Fake *f) { T28IO io = {f, fake_read, fake_write}; return io; }
static void put28(Fake *f, unsigned b, const uint8_t *id, unsigned count, unsigned off, unsigned clean_off, unsigned retries, uint32_t gen) {
  T28Record r; memcpy(r.id, id, T28_ID_BYTES); r.count = (uint8_t)count; r.off = (uint8_t)off; r.clean_off = (uint8_t)clean_off; r.retries = (uint8_t)retries;
  t28_encode(f->data[b], &r, gen); f->len[b] = T28_BYTES;
}
/* Without a stored layout every start is TMG28's: the same decision, the same writes, the same bank and the same bytes, apart
 * from byte 23 and the CRC over it. Byte 23 never says that a layout is in use; a crash trip from one unreadable bank says
 * "set aside" all the same. Both codes run side by side, each on its own storage, from no record and from every
 * record another build may have left, through every state they reach. One start: no read fault, one or both banks
 * unreadable once, or one bank unreadable for the whole start; the storage shown mounted or not; any fault on the first
 * write; then a crash, or 15 minutes without the phone, or with it and any fault on the second write. */
typedef struct { Fake was, is; } Twin;   /* the storage under TMG28's code and under this code */
typedef struct { unsigned reads, mounted, w1, end; } Start;
#define TWIN_READS 6u
#define TWIN_ENDS (2u + F_KINDS)
#define TWIN_STATES 4096u
static void twin_faults(Fake *f, const Start *o) {
  for (unsigned b = 0; b < 2; b++) { f->fail_once[b] = o->reads < 4 && (o->reads >> b & 1); f->read_fail[b] = o->reads == 4 + b; }
  f->fault[1] = o->w1; f->fault[2] = o->end >= 2 ? o->end - 2 : F_NONE; f->wn = 0; f->lost = false;
}
static bool twin_same(const Fake *was, const Fake *is) {
  for (unsigned b = 0; b < 2; b++) {
    if (was->len[b] != is->len[b]) return false;
    if (was->len[b] > 0 && memcmp(was->data[b], is->data[b], (size_t)was->len[b] < 23 ? (size_t)was->len[b] : 23)) return false;
    T28Record a; TBGRecord c; uint32_t g;
    bool good = tbg_decode(is->data[b], is->len[b], &c, &g);
    if (good != t28_decode(was->data[b], was->len[b], &a, &g)) return false;
    if (good && !memcmp(c.id, ID_A, TBG_ID_BYTES) && c.layout != TBG_LAY_NONE && c.layout != TBG_LAY_SUSPENDED) return false;
  }
  return was->writes == is->writes && was->lost == is->lost;
}
static bool twin_start(Twin *t, const Start *o) {
  T28IO wio = io28_of(&t->was); TBGIO io = io_of(&t->is);
  T28Record wr; TBGRecord r; T28Stored ws; TBGStored s; unsigned wl, l;
  memset(&wr, 0, sizeof wr); memset(&r, 0, sizeof r);
  twin_faults(&t->was, o); twin_faults(&t->is, o);
  unsigned wd = t28_boot(&wio, o->mounted, ID8_A, &wr, &ws, &wl), d = tbg_boot(&io, o->mounted, ID_A, &r, &s, &l);
  bool same = wd == d && wl == l && ws.bank == s.bank && ws.generation == s.generation && twin_same(&t->was, &t->is);
  t->was.fail_once[0] = t->was.fail_once[1] = t->is.fail_once[0] = t->is.fail_once[1] = false;
  if (o->end && !t->is.lost) {
    uint32_t link = o->end >= 2 ? L : 0;
    same = same && t28_clear(&wio, wd, &wr, &ws, N, link, N, L) == tbg_clear(&io, d, &r, &s, N, link, N, L);
    same = same && ws.bank == s.bank && ws.generation == s.generation && twin_same(&t->was, &t->is);
  }
  return same && !memcmp(wr.id, r.id, TBG_ID_BYTES) && wr.count == r.count && wr.off == r.off && wr.clean_off == r.clean_off && wr.retries == r.retries;
}
/* What tells two states apart for the next start: each bank's record or that it is missing or bad, and which is newer. */
static uint64_t twin_key(const Fake *f) {
  uint64_t k = 0; uint32_t g[2] = {0, 0};
  for (unsigned b = 0; b < 2; b++) {
    TBGRecord r; unsigned v = 1;                       /* 1 bad, 2 missing, else the record */
    if (f->len[b] < 0) v = 2;
    else if (tbg_decode(f->data[b], f->len[b], &r, &g[b]))
      v = 4u | (memcmp(r.id, ID_A, TBG_ID_BYTES) ? 8u : (unsigned)r.layout << 12) | (unsigned)r.count << 4 | (unsigned)r.off << 6 | (unsigned)r.clean_off << 8 | (unsigned)r.retries << 10;
    else g[b] = 0;
    k = k << 16 | v;
  }
  return k << 8 | (g[0] && g[1] ? (uint8_t)(g[0] - g[1]) : 0u);
}
static void test_as_tmg28(void) {
  static Twin todo[TWIN_STATES]; static uint64_t seen[TWIN_STATES * 4]; static const uint64_t empty = 0;
  unsigned n = 0, starts = 0, differ = 0;
  memset(seen, 0, sizeof seen);
#define TWIN_ADD(t) do { \
    uint64_t key = twin_key(&(t).is); unsigned h = (unsigned)(key * 0x9e3779b97f4a7c15u >> 50); \
    while (seen[h] != empty && seen[h] != key) h = (h + 1) % (TWIN_STATES * 4); \
    if (seen[h] == empty) { seen[h] = key; if (n < TWIN_STATES) todo[n] = (t); n++; } } while (0)
  Twin t;
  fake_init(&t.was); fake_init(&t.is); TWIN_ADD(t);
  for (unsigned i = 0; i < 4 * 3 * 4 * 3; i++) {
    fake_init(&t.was);
    put28(&t.was, 0, ID8_B, i % 4, i / 4 % 3, i / 12 % 4, i / 48, 5); put28(&t.was, 1, ID8_B, 0, 0, 0, 0, 4);
    t.is = t.was; TWIN_ADD(t);
  }
  for (unsigned i = 0; i < n && i < TWIN_STATES; i++)
    for (unsigned c = 0; c < TWIN_READS * 2 * F_KINDS * TWIN_ENDS; c++) {
      Start o = {c % TWIN_READS, c / TWIN_READS % 2, c / (TWIN_READS * 2) % F_KINDS, c / (TWIN_READS * 2 * F_KINDS)};
      t = todo[i];
      starts++;
      if (!twin_start(&t, &o)) {
        if (!differ++) printf("  not TMG28's: state %u, reads %u, mounted %u, write %u, end %u\n", i, o.reads, o.mounted, o.w1, o.end);
        continue;
      }
      TWIN_ADD(t);
    }
#undef TWIN_ADD
  CHECK(!differ && n > 500 && n <= TWIN_STATES);
  printf("no layout stored: %u starts over %u states, as TMG28's code but for byte 23 and the CRC\n", starts, n);
}
/* Back to TMG28: it reads every record this code can write, in either bank and beside an older or a newer one, as another
 * build's. So it starts fresh and on, and never finds the storage damaged. */
static void test_back_to_tmg28(void) {
  unsigned cases = 0;
  for (unsigned i = 0; i < 4 * 3 * 4 * 3 * 3; i++)
    for (unsigned where = 0; where < 4; where++) {   /* bank 0 alone, bank 1 alone, bank 0 the newer, bank 1 the newer */
      Fake f; fake_init(&f);
      const TBGRecord r = rec_lay(ID_A, i % 4, i / 4 % 3, i / 12 % 4, i / 48 % 3, i / 144), other = rec_lay(ID_A, 3, 0, 0, 0, TBG_LAY_USED);
      put_rec(&f, where & 1, &r, 60);
      if (where >= 2) put_rec(&f, (where & 1) ^ 1u, &other, 59);
      T28IO io = io28_of(&f); T28Record back; T28Stored s; unsigned load;
      CHECK(t28_boot(&io, true, ID8_B, &back, &s, &load) == T28_ON && load == T28_LOAD_GOOD);
      CHECK(back.count == 1 && !back.off && !back.clean_off && !back.retries && !memcmp(back.id, ID8_B, T28_ID_BYTES));
      CHECK(s.generation == 61 && s.bank == ((where & 1) ^ 1u) && f.writes == 1);
      cases++;
    }
  printf("back to TMG28: %u records of this code, each another build's and none damaged\n", cases);
}
/* From TMG28: its record is another build's whatever its eighth identity byte is, so the start is fresh and no layout is in
 * use, also when one bank can't be read. */
static void test_from_tmg28(void) {
  for (unsigned v = 0; v < 256; v++)
    for (unsigned i = 0; i < 4 * 3 * 4 * 3; i++)
      for (int unreadable = 0; unreadable < 2; unreadable++) {
        Fake f; fake_init(&f);
        uint8_t id[T28_ID_BYTES]; memcpy(id, ID8_B, sizeof id); id[7] = (uint8_t)v;
        put28(&f, 0, id, i % 4, i / 4 % 3, i / 12 % 4, i / 48, 12); put28(&f, 1, id, 0, 0, 0, 0, 11);
        f.fail_once[1] = unreadable;
        TBGIO io = io_of(&f); TBGRecord r; TBGStored s;
        const TBGRecord want = unreadable ? rec_of(ID_A, 0, TBG_OFF_ERROR, 0, 0) : rec_of(ID_A, 1, 0, 0, 0);
        CHECK(tbg_boot(&io, true, ID_A, &r, &s, NULL) == (unreadable ? TBG_OFF_TRIPPED : TBG_ON));
        CHECK(rec_eq(&r, &want) && bank_is(&f, 1, &want, 13));
      }
}
/* A value above 2 with this build's identity, which this build never writes: read as SUSPENDED, the state in which the stored
 * layout stays unused, and everything else as with SUSPENDED. */
static void test_layout_unknown(void) {
  for (unsigned v = TBG_LAY_SUSPENDED + 1; v < 256; v++)
    for (unsigned i = 0; i < 4 * 3 * 4 * 3; i++)
      for (int unreadable = 0; unreadable < 2; unreadable++) {
        Fake f[2]; TBGRecord r[2]; TBGStored s[2]; unsigned d[2];
        for (unsigned k = 0; k < 2; k++) {
          fake_init(&f[k]);
          const TBGRecord rec = rec_lay(ID_A, i % 4, i / 4 % 3, i / 12 % 4, i / 48, k ? TBG_LAY_SUSPENDED : v);
          put_rec(&f[k], 0, &rec, 12);
          f[k].fail_once[1] = unreadable;
          TBGIO io = io_of(&f[k]);
          d[k] = tbg_boot(&io, true, ID_A, &r[k], &s[k], NULL);
        }
        CHECK(r[0].layout == TBG_LAY_SUSPENDED && d[0] == d[1] && rec_eq(&r[0], &r[1]) && f[0].writes == f[1].writes);
        CHECK(f[0].len[1] == f[1].len[1] && !memcmp(f[0].data[1], f[1].data[1], TBG_BYTES));
      }
}

int main(void) {
  test_codec();
  test_banks();
  test_count_and_clear();
  test_probation();
  test_identity();
  test_io_failures();
  test_power_cut();
  test_link_condition();
  test_latch();
  test_unreadable();
  test_round3();
  test_tmg23_to_tmg24();
  test_set_aside();
  test_unreadable_layout();
  test_layout_put_and_reset();
  test_report();
  test_as_tmg28();
  test_back_to_tmg28();
  test_from_tmg28();
  test_layout_unknown();
  CHECK(tbg_on(TBG_ON) && tbg_on(TBG_ON_PROBATION) && tbg_on(TBG_ON_BUILTIN) && !tbg_on(TBG_OFF_TRIPPED) && !tbg_on(TBG_OFF_NOTIMER) && !tbg_on(9));
  CHECK(!strcmp(tbg_name(TBG_OFF_NOTIMER), "off-notimer") && !strcmp(tbg_name(TBG_ON_BUILTIN), "builtin") && !strcmp(tbg_name(9), "?") && !strcmp(tbg_name(99), "?"));
  if (failures) { printf("%d failures\n", failures); return 1; }
  printf("PASS board_guard_test\n");
  return 0;
}
