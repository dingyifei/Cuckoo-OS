/* The board's stored layout: the board message family's codec, the session rules, the
 * store of two A/B files and the getter (src/board-emu-v2/tb_cfg.h), against a fake file layer, and the store against the boot
 * guard's record (board_v2_cfg_guard.inc). Host only: no device, no stock bytes, run by board_v2_rules_host_test.py. Run under
 * AddressSanitizer; every scratch buffer is counted (allocated = freed).
 *
 *   cc -std=c11 -Wall -Wextra -Werror -g -fsanitize=address,undefined -I firmware/src firmware/tests/board_v2_cfg_test.c -o <scratch>/cfg
 *   <scratch>/cfg                         the tests
 *   <scratch>/cfg --replay DIR [SEED]     runs DIR/frames.bin (written by tools/board_record.py frames) through the codec and
 *                                         the session with the test token, against a fresh fake partition or one seeded
 *                                         from SEED/turbo_board_v1_{0,1}.cfg; prints one trace line per packet as the
 *                                         firmware does and compares each result with DIR/expect.tsv (OK or refused).
 *   <scratch>/cfg --load BANK0 BANK1      loads two given bank files as the firmware does with a layout in use ("-": no such
 *                                         file) and prints one line: each bank's state (0 absent, 1 unreadable, 2 not sound,
 *                                         3 sound), which one is in use, and its generation, length and CRC-32. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
/* Every call of the record checker in tb_cfg.h goes through here, so the tests can count the records checked. */
#include "board-emu-v2/tb_check.h"
static unsigned records_checked;
static void (*on_check)(void);
static unsigned counted_check(const uint8_t *p, size_t n, unsigned flags, size_t *offset)
{
  records_checked++;
  if (on_check) on_check();
  return tb_record_check(p, n, flags, offset);
}
#define tb_record_check counted_check
#include "board-emu-v2/tb_cfg.h"
#undef tb_record_check

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

/* ---- the fake file layer ---- */
enum { W_OK, W_TORN, W_CORRUPT, W_FAIL_OPEN, W_READBACK_ERR, W_NO_TRUNCATE };
typedef struct {
  uint8_t data[2][2048];
  int len[2];                   /* -1: absent */
  bool unreadable[2];
  int unreadable_at[2];         /* the bank fails at this read of it, counted from 1; 0: never */
  int write_mode[2];            /* W_* for the next write of that bank */
  bool kill_fails;
  int allocs, frees, live, max_live, writes[2], kills[2], reads[2];
  bool readback_err_once[2];
} Fake;
static Fake fk;
/* The writes to storage in their order: L a layout file, K a layout file's magic zeroed, G the guard's record. The power can go
 * at one of them (cut_at, counted from 1): before it, in the middle of it, or right after it. From then on nothing is read or
 * written. */
enum { CUT_NONE, CUT_BEFORE, CUT_TORN, CUT_AFTER };
static struct { char order[16]; unsigned n, cut_at, cut; bool gone; } power;
static unsigned next_write(char what)
{
  if (power.gone) return CUT_BEFORE;
  if (power.n < sizeof power.order - 1) power.order[power.n++] = what;
  if (!power.cut || power.n != power.cut_at) return CUT_NONE;
  power.gone = true;
  return power.cut;
}
static int f_read(void *ctx, unsigned bank, uint8_t *p, size_t cap)
{
  Fake *f = ctx;
  CHECK(bank < 2 && cap == TB_FILE_READ);
  f->reads[bank]++;
  if (power.gone || f->unreadable[bank] || (f->unreadable_at[bank] && f->reads[bank] == f->unreadable_at[bank])) return TB_IO_ERROR;
  if (f->readback_err_once[bank]) { f->readback_err_once[bank] = false; return TB_IO_ERROR; }
  if (f->len[bank] < 0) return TB_IO_ABSENT;
  size_t n = (size_t)f->len[bank] < cap ? (size_t)f->len[bank] : cap;
  memcpy(p, f->data[bank], n);
  return (int)n;
}
static bool f_write(void *ctx, unsigned bank, const uint8_t *p, size_t n)
{
  Fake *f = ctx;
  CHECK(bank < 2 && n >= 16 && n <= TB_FILE_MAX);
  f->writes[bank]++;
  unsigned cut = next_write('L');
  if (cut == CUT_BEFORE) return false;
  int m = cut == CUT_TORN ? W_TORN : f->write_mode[bank];
  f->write_mode[bank] = W_OK;
  if (m == W_FAIL_OPEN) return false;
  if (m == W_TORN) { memcpy(f->data[bank], p, n / 2); f->len[bank] = (int)(n / 2); return false; }
  memcpy(f->data[bank], p, n);
  if (m == W_NO_TRUNCATE && f->len[bank] > (int)n) return true;   /* an old longer file's tail stays: the read-back is longer */
  f->len[bank] = (int)n;
  if (m == W_CORRUPT) f->data[bank][n - 5] ^= 0x20;   /* the write "succeeds", the read-back differs */
  if (m == W_READBACK_ERR) f->readback_err_once[bank] = true;
  return true;
}
static bool f_kill(void *ctx, unsigned bank)
{
  Fake *f = ctx;
  f->kills[bank]++;
  if (f->kill_fails) return false;
  if (f->len[bank] < 0) return true;
  unsigned cut = next_write('K');
  if (cut == CUT_BEFORE) return false;
  for (int i = 0; i < (cut == CUT_TORN ? 2 : 4) && i < f->len[bank]; i++) f->data[bank][i] = 0;
  return true;
}
static void *f_alloc(void *ctx, size_t n) { Fake *f = ctx; f->allocs++; f->live++; if (f->live > f->max_live) f->max_live = f->live; CHECK(n == TB_FILE_READ); return malloc(n); }
static void f_release(void *ctx, void *p) { Fake *f = ctx; f->frees++; f->live--; free(p); }
static const TBCfgIO io = {&fk, f_read, f_write, f_kill, f_alloc, f_release};
static void fake_reset(void) { memset(&fk, 0, sizeof fk); fk.len[0] = fk.len[1] = -1; }

/* ---- records ---- */
typedef struct { uint8_t b[TB_REC_MAX + 8]; size_t n; } Rec;
/* A valid record of 46 + 4k bytes: k units spread over right, left, second-layer pages (and a hand-made Main page after
 * those), each page one unit plus up to 16 shortcut tiles on a 4x4 grid. gen goes into the record's own field. */
static void make_rec(Rec *r, unsigned k, uint32_t gen, unsigned variant)
{
  static const uint8_t head[TB_REC_HEADER + TB_REC_MAIN] = {
    'T', 'B', 'C', '1', 2, 0x0c, 0, 0, TB_BEYOND_DOWN, 0, TB_BEYOND_UP, 0, 0, 0, 50, 30, 0, TB_BEYOND_LIST, 0, 0, 0, 0, 0, 0,
    0, 0x0f, 0, 15, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
  memcpy(r->b, head, sizeof head);
  tb_cfg_wr32(r->b + TB_REC_GENERATION, gen);
  r->b[TB_REC_MAIN_CLOCK] = (uint8_t)(1 + variant % 7);
  unsigned sizes[11], np = 0;
  while (k && np < 11) { unsigned s = k > 17 ? 17 : k; sizes[np++] = s; k -= s; }
  if (k) { printf("make_rec: too long\n"); exit(2); }
  unsigned nr = np < 3 ? np : 3, nl = np - nr < 3 ? np - nr : 3, nl2 = np - nr - nl < 4 ? np - nr - nl : 4, main_page = np - nr - nl - nl2;
  r->b[TB_REC_NLEFT] = (uint8_t)nl; r->b[TB_REC_NRIGHT] = (uint8_t)nr; r->b[TB_REC_NLAYER2] = (uint8_t)nl2; r->b[TB_REC_MAIN_MODE] = (uint8_t)main_page;
  r->n = sizeof head;
  /* page order in the record: Main's page, left, right, layer 2 */
  unsigned order[11], o = 0;
  if (main_page) order[o++] = np - 1;
  for (unsigned i = 0; i < nl; i++) order[o++] = nr + i;
  for (unsigned i = 0; i < nr; i++) order[o++] = i;
  for (unsigned i = 0; i < nl2; i++) order[o++] = nr + nl + i;
  for (unsigned p = 0; p < np; p++) {
    unsigned n = sizes[order[p]] - 1;
    r->b[r->n++] = TB_GRID_4X4; r->b[r->n++] = (uint8_t)n; r->b[r->n++] = TB_TITLE_APPS; r->b[r->n++] = TB_STATUS_TIME;
    for (unsigned i = 0; i < n; i++) {
      r->b[r->n++] = TB_BLK_SHORTCUT; r->b[r->n++] = (uint8_t)((i / 4) << 4 | (i % 4)); r->b[r->n++] = 0x11;
      r->b[r->n++] = (uint8_t)(1 + (i + variant) % 13);
    }
  }
  uint16_t c = tb_crc16(r->b, r->n);
  r->b[r->n++] = (uint8_t)c; r->b[r->n++] = (uint8_t)(c >> 8);
  if (tb_record_check(r->b, r->n, 0, NULL)) { printf("make_rec: not valid\n"); exit(2); }
}
static void rec_of_len(Rec *r, size_t len, uint32_t gen, unsigned variant) { make_rec(r, (unsigned)((len - TB_REC_MIN) / 4), gen, variant); }
/* Any bytes of length n (not a valid record unless by chance), to exercise transfers of lengths no record can have. */
static void junk(Rec *r, size_t n, unsigned seed) { for (size_t i = 0; i < n; i++) r->b[i] = (uint8_t)(i * 7 + seed); r->n = n; }

/* A sound file for a bank of the fake. */
static void seed_bank(unsigned bank, const uint8_t *rec, size_t n, uint32_t gen)
{
  uint8_t *f = fk.data[bank];
  if (n) memcpy(f + TB_FILE_HEAD, rec, n);
  fk.len[bank] = (int)tb_file_seal(f, gen, n);
}

/* The guard of the tests that are not about it: the board runs, and the stored layout is in use whatever happens. */
static unsigned used_layout(void *ctx) { (void)ctx; return TBG_LAY_USED; }
static bool used_put(void *ctx, unsigned lay) { (void)ctx; (void)lay; return true; }
static bool used_reset(void *ctx) { (void)ctx; return true; }
static const TBCfgGuard in_use = {NULL, true, true, 0, used_layout, used_put, used_reset};
static const TBCfgGuard *guard = &in_use;
static const TBCfgGuard *real_guard(void);   /* board_v2_cfg_guard.inc: the start's own, as it stands now */

/* ---- the session driver ---- */
static TBCfgBlock *blk;
static uint32_t now_ms = 1000, seq_no = 1, client_id = 42;
static bool gate = true, ota;
static uint32_t random_token = 0x1234;
static TBCfgPacket reply;
/* Through the codec both ways: the request is packed, wrapped, unwrapped and decoded, the reply likewise. */
static unsigned op(unsigned o, uint32_t sid, uint32_t a, uint32_t b, uint32_t c, const uint8_t *data, size_t n)
{
  TBCfgPacket q = {(uint8_t)o, 0, sid, seq_no++, a, b, c, data, n}, d;
  uint8_t raw[TB_CFG_RAW_MAX], wire[TB_CFG_WIRE_MAX], back[TB_CFG_RAW_MAX];
  size_t k = tb_cfg_packet(raw, sizeof raw, &q, false);
  CHECK(k == TB_CFG_HEAD + n);
  size_t w = tb_cfg_wrap(wire, sizeof wire, raw, k, false);
  CHECK(w >= TB_CFG_WIRE_MIN && w <= TB_CFG_WIRE_MAX);
  size_t u = tb_cfg_unwrap(wire, w, back, sizeof back, false);
  CHECK(u == k && tb_cfg_decode(back, u, &d, false));
  if (guard != &in_use) guard = real_guard();   /* new for each message */
  TBCfgEnv e = {now_ms, o == TB_OP_QUERY ? random_token : 0, gate, ota, guard};
  /* The getter's record must not change under a CHUNK. */
  size_t gl; uint32_t gs; size_t dl; const uint8_t *def = tb_strip_default(&dl);
  const uint8_t *gp = tb_cfg_record(blk, &gl, &gs, def, dl);
  static uint8_t before[TB_REC_MAX]; memcpy(before, gp, gl);
  tb_cfg_handle(blk, &d, &e, &io, &reply);
  /* b of every good QUERY answer: the stored length, the guard's three bits and bit 19 (this firmware shows the song on Main),
   * nothing else; of a refused one: nothing. */
  if (o == TB_OP_QUERY) CHECK(reply.b == (reply.result ? 0u : (uint32_t)tb_cfg_active_len(blk) | (guard->report & 7u << 16) | 1u << 19));
  if (o == TB_OP_CHUNK) {
    size_t gl2; uint32_t gs2; const uint8_t *gp2 = tb_cfg_record(blk, &gl2, &gs2, def, dl);
    CHECK(gp2 == gp && gl2 == gl && gs2 == gs && !memcmp(gp2, before, gl));
    if (blk->session.state == TB_SS_TRANSFER) CHECK(blk->session.bank != blk->active);
  }
  /* The reply through the codec. */
  uint8_t rr[TB_CFG_RAW_MAX], rw[TB_CFG_WIRE_MAX], rb[TB_CFG_RAW_MAX];
  size_t rk = tb_cfg_packet(rr, sizeof rr, &reply, true);
  CHECK(rk == TB_CFG_HEAD + reply.length);
  size_t rww = tb_cfg_wrap(rw, sizeof rw, rr, rk, true);
  TBCfgPacket rd;
  CHECK(tb_cfg_unwrap(rw, rww, rb, sizeof rb, true) == rk && tb_cfg_decode(rb, rk, &rd, true) && rd.result == reply.result &&
        rd.seq == q.seq && rd.op == o);
  return reply.result;
}
static uint32_t token(void) { return blk->session.token; }
static unsigned query(void) { return op(TB_OP_QUERY, 0, 0, 0, client_id, NULL, 0); }
/* QUERY, BEGIN, chunks of `chunk` bytes, COMMIT. Returns COMMIT's result. */
static unsigned transfer(const Rec *r, size_t chunk)
{
  if (query() != TB_R_OK) return 100;
  uint32_t gen = reply.a, sid = reply.sid, crc = tb_cfg_crc32(r->b, r->n);
  if (op(TB_OP_BEGIN, sid, (uint32_t)r->n, crc, gen, NULL, 0) != TB_R_OK) return 101;
  for (size_t off = 0; off < r->n; off += chunk) {
    size_t k = r->n - off < chunk ? r->n - off : chunk;
    if (op(TB_OP_CHUNK, sid, (uint32_t)off, 0, 0, r->b + off, k) != TB_R_OK || reply.a != off + k) return 102;
  }
  return op(TB_OP_COMMIT, sid, (uint32_t)r->n, crc, 0, NULL, 0);
}
static void fresh(void)
{
  if (blk) free(blk);
  blk = malloc(sizeof *blk);
  tb_cfg_init(blk);
  (void)tb_cfg_load(blk, &io, NULL);
}
static const uint8_t *getter(size_t *n, uint32_t *serial) { size_t dl; const uint8_t *d = tb_strip_default(&dl); return tb_cfg_record(blk, n, serial, d, dl); }
static bool serving(const Rec *r) { size_t n; uint32_t s; const uint8_t *p = getter(&n, &s); return n == r->n && !memcmp(p, r->b, n); }
static bool serving_default(void) { size_t n, dn; uint32_t s; const uint8_t *p = getter(&n, &s); return p == tb_strip_default(&dn) && n == dn; }

/* ---- 3: the codec ---- */
/* The CRC of a packet made right again after a byte of it was changed, so the refusal is that byte's. */
static const uint8_t *refit(uint8_t *t, size_t k)
{
  tb_cfg_wr32(t + 28, ~tb_cfg_crc_step(tb_cfg_crc_step(~0u, t, 28), t + TB_CFG_HEAD, k - TB_CFG_HEAD));
  return t;
}
/* The messages as bytes, and their numbers. The glasses and the phone are built from one header, so a number changed there
 * fits everywhere, except at a phone or on glasses that keep an older build. */
static void on_the_wire(void)
{
  _Static_assert(TB_OP_QUERY == 0 && TB_OP_BEGIN == 1 && TB_OP_CHUNK == 2 && TB_OP_COMMIT == 3 && TB_OP_ABORT == 4 && TB_OP_GET == 5 &&
                 TB_OP_RESET == 6, "the operations on the wire");
  _Static_assert(TB_R_OK == 0 && TB_R_INVALID == 1 && TB_R_SESSION == 2 && TB_R_BUSY == 3 && TB_R_ORDER == 4 && TB_R_CRC == 5 &&
                 TB_R_RECORD == 6 && TB_R_STORAGE == 7 && TB_R_BLOCKED == 8, "the results on the wire");
  static const char query_wire[] = "\x08\x01\x10\x7f\x1a\x44" "TBS:"
    "5442533101000000000000000403020100000000000000002a0000002eb14fe9";
  static const char storage_wire[] = "\x08\x01\x10\x7f\x1a\x44" "TBR:"
    "5442523101030700443322110d0c0b0a090000000200000000000000a7eee1e8";
  uint8_t raw[TB_CFG_RAW_MAX], wire[TB_CFG_WIRE_MAX];
  TBCfgPacket d;
  CHECK(tb_cfg_unwrap((const uint8_t *)query_wire, 74, raw, sizeof raw, false) == 32 && tb_cfg_decode(raw, 32, &d, false));
  CHECK(d.op == TB_OP_QUERY && !d.result && !d.sid && d.seq == 0x01020304u && !d.a && !d.b && d.c == 42 && !d.length);
  CHECK(tb_cfg_packet(raw, sizeof raw, &d, false) == 32 && tb_cfg_wrap(wire, sizeof wire, raw, 32, false) == 74 && !memcmp(wire, query_wire, 74));
  CHECK(tb_cfg_unwrap((const uint8_t *)storage_wire, 74, raw, sizeof raw, true) == 32 && tb_cfg_decode(raw, 32, &d, true));
  CHECK(d.op == TB_OP_COMMIT && d.result == TB_R_STORAGE && d.sid == 0x11223344u && d.seq == 0x0a0b0c0du && d.a == 9 && d.b == 2 && !d.c && !d.length);
  CHECK(tb_cfg_packet(raw, sizeof raw, &d, true) == 32 && tb_cfg_wrap(wire, sizeof wire, raw, 32, true) == 74 && !memcmp(wire, storage_wire, 74));
  /* A shorter message, also one whose length byte fits it: refused, and nothing past its end is read. */
  for (unsigned n = 0; n < 74; n++)
    for (unsigned fits = 0; fits < 2; fits++) {
      uint8_t *t = malloc(n ? n : 1);
      memcpy(t, query_wire, n);
      if (fits && n > 6) t[5] = (uint8_t)(n - 6);
      CHECK(!tb_cfg_unwrap(n ? t : t + 1, n, raw, sizeof raw, false));
      free(t);
    }
  /* each of the five bytes before the length */
  for (unsigned i = 0; i < 5; i++) { memcpy(wire, query_wire, 74); wire[i] ^= 1; CHECK(!tb_cfg_unwrap(wire, 74, raw, sizeof raw, false)); }
}
static void codec(void)
{
  uint8_t raw[TB_CFG_RAW_MAX], wire[TB_CFG_WIRE_MAX], back[TB_CFG_RAW_MAX], data[TB_CFG_DATA_MAX];
  for (unsigned i = 0; i < sizeof data; i++) data[i] = (uint8_t)(i * 13);
  for (unsigned reply = 0; reply < 2; reply++)
    for (unsigned o = 0; o < TB_OPS; o++)
      for (unsigned r = 0; r < TB_RESULTS; r++) {
        if (!reply && r) continue;
        bool carries = reply ? o == TB_OP_GET : o == TB_OP_CHUNK;
        size_t n = carries ? (o * 37 + r) % (TB_CFG_DATA_MAX + 1) : 0;
        TBCfgPacket q = {(uint8_t)o, (uint8_t)r, 0x11223344u, 7 + o, 1, 2, 3, data, n}, d;
        size_t k = tb_cfg_packet(raw, sizeof raw, &q, reply);
        CHECK(k == TB_CFG_HEAD + n);
        size_t w = tb_cfg_wrap(wire, sizeof wire, raw, k, reply);
        CHECK(w == (4 + 2 * k < 128 ? 6 : 7) + 4 + 2 * k);
        size_t u = tb_cfg_unwrap(wire, w, back, sizeof back, reply);
        CHECK(u == k && tb_cfg_decode(back, u, &d, reply));
        CHECK(d.op == o && d.result == r && d.sid == q.sid && d.seq == q.seq && d.a == 1 && d.b == 2 && d.c == 3 && d.length == n &&
              (!n || !memcmp(d.data, data, n)));
        CHECK(!tb_cfg_unwrap(wire, w, back, sizeof back, !reply));                 /* the other tag */
        CHECK(!tb_cfg_decode(back, u, &d, !reply));                                /* the other magic */
        /* data where the family carries none */
        TBCfgPacket bad = q; bad.length = 4; bad.data = data;
        if (!carries) CHECK(!tb_cfg_packet(raw, sizeof raw, &bad, reply));
      }
  /* each wrong kind refused */
  TBCfgPacket q = {TB_OP_CHUNK, 0, 5, 9, 0, 0, 0, data, 100}, d;
  size_t k = tb_cfg_packet(raw, sizeof raw, &q, false), w = tb_cfg_wrap(wire, sizeof wire, raw, k, false);
  CHECK(tb_cfg_unwrap(wire, w, back, sizeof back, false) == k && tb_cfg_decode(back, k, &d, false));
  { uint8_t t[TB_CFG_RAW_MAX]; memcpy(t, raw, k); t[0] = 'X'; CHECK(!tb_cfg_decode(refit(t, k), k, &d, false)); }       /* magic */
  { uint8_t t[TB_CFG_RAW_MAX]; memcpy(t, raw, k); t[4] = 2; CHECK(!tb_cfg_decode(refit(t, k), k, &d, false)); }         /* version */
  { uint8_t t[TB_CFG_RAW_MAX]; memcpy(t, raw, k); t[40] ^= 1; CHECK(!tb_cfg_decode(t, k, &d, false)); }       /* CRC */
  { uint8_t t[TB_CFG_RAW_MAX]; memcpy(t, raw, k); t[7] = 1; CHECK(!tb_cfg_decode(refit(t, k), k, &d, false)); }         /* the zero byte */
  for (unsigned o = 0; o < TB_OPS; o++) {   /* data on an operation that carries none */
    uint8_t t[TB_CFG_RAW_MAX]; memcpy(t, raw, k); t[5] = (uint8_t)o;
    CHECK(tb_cfg_decode(refit(t, k), k, &d, false) == (o == TB_OP_CHUNK));
    memcpy(t, "TBR1", 4);
    CHECK(tb_cfg_decode(refit(t, k), k, &d, true) == (o == TB_OP_GET));
  }
  CHECK(!tb_cfg_decode(raw, TB_CFG_HEAD - 1, &d, false) && !tb_cfg_decode(raw, k - 1, &d, false));          /* length */
  { uint8_t t[TB_CFG_RAW_MAX]; memcpy(t, raw, k); t[12] = t[13] = t[14] = t[15] = 0; tb_cfg_wr32(t + 28, ~tb_cfg_crc_step(tb_cfg_crc_step(~0u, t, 28), t + 32, k - 32));
    CHECK(!tb_cfg_decode(t, k, &d, false)); }                                                                  /* seq 0 */
  { TBCfgPacket o7 = q; o7.op = TB_OPS; CHECK(!tb_cfg_packet(raw, sizeof raw, &o7, false));
    uint8_t t[TB_CFG_RAW_MAX]; memcpy(t, raw, k); tb_cfg_packet(t, sizeof t, &q, false); t[5] = TB_OPS;
    tb_cfg_wr32(t + 28, ~tb_cfg_crc_step(tb_cfg_crc_step(~0u, t, 28), t + 32, k - 32)); CHECK(!tb_cfg_decode(t, k, &d, false)); }   /* op 7 */
  { TBCfgPacket r9 = q; r9.op = TB_OP_GET; r9.result = TB_RESULTS; CHECK(!tb_cfg_packet(raw, sizeof raw, &r9, true));
    uint8_t t[TB_CFG_RAW_MAX]; TBCfgPacket g = {TB_OP_GET, TB_R_BLOCKED, 1, 1, 0, 0, 0, NULL, 0}; size_t gk = tb_cfg_packet(t, sizeof t, &g, true);
    CHECK(gk && tb_cfg_decode(t, gk, &d, true) && d.result == TB_R_BLOCKED);
    t[6] = TB_RESULTS; tb_cfg_wr32(t + 28, ~tb_cfg_crc_step(~0u, t, 28)); CHECK(!tb_cfg_decode(t, gk, &d, true)); }                  /* result 9 */
  { uint8_t t[TB_CFG_RAW_MAX]; size_t tk = tb_cfg_packet(t, sizeof t, &q, false); t[6] = 1; tb_cfg_wr32(t + 28, ~tb_cfg_crc_step(tb_cfg_crc_step(~0u, t, 28), t + 32, tk - 32));
    CHECK(!tb_cfg_decode(t, tk, &d, false)); }                                                                 /* a result in a request */
  { uint8_t t[TB_CFG_WIRE_MAX]; memcpy(t, wire, w); t[20] = 'G'; CHECK(!tb_cfg_unwrap(t, w, back, sizeof back, false)); }   /* hex digit */
  { uint8_t t[TB_CFG_WIRE_MAX]; memcpy(t, wire, w); t[20] = 'A'; CHECK(!tb_cfg_unwrap(t, w, back, sizeof back, false)); }   /* upper case */
  { uint8_t t[TB_CFG_WIRE_MAX]; memcpy(t, wire, w); t[8] = 'X'; CHECK(!tb_cfg_unwrap(t, w, back, sizeof back, false)); }    /* tag */
  CHECK(!tb_cfg_unwrap(wire, w - 1, back, sizeof back, false));                                                  /* length */
  CHECK(!tb_cfg_unwrap(wire, TB_CFG_WIRE_MAX + 1, back, sizeof back, false));
  /* A camera packet (TCM:) and a settings carrier are not ours; a QUERY is 74 bytes on the wire. */
  { uint8_t t[TB_CFG_WIRE_MAX]; memcpy(t, wire, w); memcpy(t + 7, "TCM:", 4); CHECK(!tb_cfg_unwrap(t, w, back, sizeof back, false)); }
  { TBCfgPacket qq = {TB_OP_QUERY, 0, 0, 1, 0, 0, 42, NULL, 0}; size_t qk = tb_cfg_packet(raw, sizeof raw, &qq, false);
    CHECK(tb_cfg_wrap(wire, sizeof wire, raw, qk, false) == 74); }
  /* The largest: 32 + 208 bytes is 491 on the wire (7 + 4 + 480), inside the 492-byte cap. */
  { TBCfgPacket big = {TB_OP_CHUNK, 0, 1, 1, 0, 0, 0, data, TB_CFG_DATA_MAX}; size_t bk = tb_cfg_packet(raw, sizeof raw, &big, false);
    size_t bw = tb_cfg_wrap(wire, sizeof wire, raw, bk, false);
    CHECK(bw == 491 && tb_cfg_unwrap(wire, bw, back, sizeof back, false) == bk);
    CHECK(!tb_cfg_wrap(wire, 490, raw, bk, false)); }
  /* The test token: fixed, nonzero, the tool's formula. */
  CHECK(tb_cfg_test_token(1) == tb_cfg_test_token(1) && tb_cfg_test_token(1) != tb_cfg_test_token(2));
  for (uint32_t c = 0; c < 100000; c++) CHECK(tb_cfg_test_token(c) != 0);
  printf("test token of client 1: %08x\n", tb_cfg_test_token(1));
}

/* ---- 4: the session ---- */
static void session(void)
{
  Rec r, r2;
  fake_reset(); fresh();
  CHECK(blk->loaded && blk->ready && blk->active == TB_BANK_NONE && blk->serial == 1 && blk->file_gen == 0);
  /* full transfers: 46, 206 (one chunk), 210 (two), 302, 794 (four) */
  size_t lens[] = {46, 206, 210, 302, 794};
  uint32_t serial = blk->serial;
  for (unsigned i = 0; i < 5; i++) {
    rec_of_len(&r, lens[i], 100 + i, i);
    CHECK(transfer(&r, TB_CFG_DATA_MAX) == TB_R_OK);
    CHECK(reply.a == i + 1u && blk->file_gen == i + 1u && blk->serial == serial + 1u && serving(&r));
    serial = blk->serial;
  }
  /* 208, 209 and 1,024 bytes: no record has those lengths (46 + 4k, at most 794), so each is received whole and COMMIT
   * answers RECORD; the stored record stays. */
  rec_of_len(&r2, 794, 7, 3);
  for (unsigned i = 0; i < 3; i++) {
    size_t n = i == 0 ? 208 : i == 1 ? 209 : 1024;
    junk(&r, n, i);
    memcpy(r.b, r2.b, 24);   /* a real header, so the refusal is the walk or the CRC */
    uint32_t gen = blk->file_gen;
    unsigned res = transfer(&r, TB_CFG_DATA_MAX);
    CHECK(res == TB_R_RECORD && reply.a != 0 && blk->file_gen == gen && blk->serial == serial);
    CHECK(blk->session.received == n);
  }
  /* a repeated chunk, an out-of-order chunk, no data, past the total */
  rec_of_len(&r, 794, 9, 5);
  uint32_t crc = tb_cfg_crc32(r.b, r.n);
  CHECK(query() == TB_R_OK);
  uint32_t sid = reply.sid, gen = reply.a;
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r.n, crc, gen, NULL, 0) == TB_R_OK && reply.a == r.n);
  CHECK(op(TB_OP_CHUNK, sid, 0, 0, 0, r.b, 208) == TB_R_OK && reply.a == 208);
  CHECK(op(TB_OP_CHUNK, sid, 0, 0, 0, r.b, 208) == TB_R_OK && reply.a == 208);          /* repeat: OK, not stored twice */
  CHECK(blk->session.received == 208);
  CHECK(op(TB_OP_CHUNK, sid, 416, 0, 0, r.b + 416, 208) == TB_R_ORDER && reply.a == 208);
  CHECK(op(TB_OP_CHUNK, sid, 100, 0, 0, r.b + 100, 50) == TB_R_ORDER && reply.a == 208);
  CHECK(op(TB_OP_CHUNK, sid, 208, 0, 0, NULL, 0) == TB_R_INVALID);
  CHECK(op(TB_OP_CHUNK, sid, 208, 0, 0, r.b + 208, 208) == TB_R_OK && reply.a == 416);
  CHECK(op(TB_OP_CHUNK, sid, 416, 0, 0, r.b + 416, 208) == TB_R_OK && reply.a == 624);
  CHECK(op(TB_OP_CHUNK, sid, 624, 0, 0, r.b + 624, 171) == TB_R_ORDER && reply.a == 624);   /* one past the total */
  CHECK(op(TB_OP_CHUNK, sid, 624, 0, 0, r.b + 624, 170) == TB_R_OK && reply.a == 794);
  CHECK(op(TB_OP_CHUNK, sid, 794, 0, 0, r.b, 1) == TB_R_ORDER && reply.a == 794);
  CHECK(op(TB_OP_COMMIT, sid, (uint32_t)r.n, crc, 0, NULL, 0) == TB_R_OK && serving(&r));
  uint32_t good_gen = reply.a, good_seq = seq_no - 1;
  /* a repeated COMMIT after a good one: OK with the same generation, nothing written */
  int w0 = fk.writes[0] + fk.writes[1];
  { TBCfgPacket q = {TB_OP_COMMIT, 0, sid, good_seq, (uint32_t)r.n, crc, 0, NULL, 0}; TBCfgEnv e = {now_ms, 0, true, false, guard};
    tb_cfg_handle(blk, &q, &e, &io, &reply); CHECK(reply.result == TB_R_OK && reply.a == good_gen && fk.writes[0] + fk.writes[1] == w0); }
  /* another seq is not a repeat: no transfer, ORDER */
  CHECK(op(TB_OP_COMMIT, sid, (uint32_t)r.n, crc, 0, NULL, 0) == TB_R_ORDER);
  /* a QUERY from a second client during a transfer: BUSY, the transfer goes on; from the same client: dropped */
  rec_of_len(&r2, 302, 11, 1);
  crc = tb_cfg_crc32(r2.b, r2.n);
  CHECK(query() == TB_R_OK); sid = reply.sid; gen = reply.a;
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen, NULL, 0) == TB_R_OK);
  CHECK(op(TB_OP_CHUNK, sid, 0, 0, 0, r2.b, 208) == TB_R_OK);
  CHECK(op(TB_OP_QUERY, 0, 0, 0, 77, NULL, 0) == TB_R_BUSY && token() == sid);
  CHECK(op(TB_OP_CHUNK, sid, 208, 0, 0, r2.b + 208, 94) == TB_R_OK && reply.a == 302);
  random_token = 0x5678;
  CHECK(query() == TB_R_OK && reply.sid == 0x5678 && blk->session.state == TB_SS_IDLE);
  CHECK(op(TB_OP_COMMIT, sid, (uint32_t)r2.n, crc, 0, NULL, 0) == TB_R_SESSION);          /* the old token */
  CHECK(op(TB_OP_COMMIT, 0x5678, (uint32_t)r2.n, crc, 0, NULL, 0) == TB_R_ORDER);         /* no transfer any more */
  CHECK(serving(&r));
  /* a QUERY from another client with no transfer live: a new token for it */
  random_token = 0x9abc;
  CHECK(op(TB_OP_QUERY, 0, 0, 0, 77, NULL, 0) == TB_R_OK && blk->session.client == 77 && token() == 0x9abc);
  CHECK(op(TB_OP_GET, 0x5678, 0, 0, 0, NULL, 0) == TB_R_SESSION);
  random_token = 0x1234;
  /* an expired token (120 s), BEGIN with an old generation, RESET with an old generation */
  CHECK(query() == TB_R_OK); sid = reply.sid; gen = reply.a;
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen, NULL, 0) == TB_R_OK);
  now_ms += TB_CFG_TOKEN_MS - 1;
  CHECK(op(TB_OP_CHUNK, sid, 0, 0, 0, r2.b, 208) == TB_R_OK);
  now_ms += 1;
  CHECK(op(TB_OP_CHUNK, sid, 208, 0, 0, r2.b + 208, 94) == TB_R_SESSION && blk->session.state == TB_SS_IDLE && !token());
  /* the controller's timer drops an expired transfer */
  CHECK(query() == TB_R_OK); sid = reply.sid;
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen, NULL, 0) == TB_R_OK);
  now_ms += TB_CFG_TOKEN_MS; tb_cfg_expire(blk, now_ms);
  CHECK(blk->session.state == TB_SS_IDLE && !token());
  CHECK(query() == TB_R_OK); sid = reply.sid;
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen - 1, NULL, 0) == TB_R_SESSION && blk->session.state == TB_SS_IDLE);
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen + 1, NULL, 0) == TB_R_SESSION);
  CHECK(op(TB_OP_RESET, sid, 0, 0, gen - 1, NULL, 0) == TB_R_SESSION && serving(&r));
  CHECK(op(TB_OP_BEGIN, sid, 45, crc, gen, NULL, 0) == TB_R_INVALID && op(TB_OP_BEGIN, sid, 1025, crc, gen, NULL, 0) == TB_R_INVALID);
  CHECK(op(TB_OP_BEGIN, sid, 0xffffffffu, crc, gen, NULL, 0) == TB_R_INVALID);
  /* COMMIT with a wrong CRC; with a short transfer; of a record the checker refuses (code and offset) */
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen, NULL, 0) == TB_R_OK);
  CHECK(op(TB_OP_CHUNK, sid, 0, 0, 0, r2.b, 208) == TB_R_OK && op(TB_OP_CHUNK, sid, 208, 0, 0, r2.b + 208, 94) == TB_R_OK);
  CHECK(op(TB_OP_COMMIT, sid, (uint32_t)r2.n, crc ^ 1, 0, NULL, 0) == TB_R_CRC && serving(&r) && blk->session.state == TB_SS_IDLE);
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen, NULL, 0) == TB_R_OK && op(TB_OP_CHUNK, sid, 0, 0, 0, r2.b, 208) == TB_R_OK);
  CHECK(op(TB_OP_COMMIT, sid, (uint32_t)r2.n, crc, 0, NULL, 0) == TB_R_CRC && serving(&r));                 /* 94 bytes missing */
  { Rec bad = r2; bad.b[TB_REC_MAIN_SOON] = 200; uint16_t c = tb_crc16(bad.b, bad.n - 2); bad.b[bad.n - 2] = (uint8_t)c; bad.b[bad.n - 1] = (uint8_t)(c >> 8);
    CHECK(transfer(&bad, TB_CFG_DATA_MAX) == TB_R_RECORD && reply.a == TB_CHK_SOON && reply.b == TB_REC_MAIN_SOON && serving(&r)); }
  { Rec bad = r2; bad.b[bad.n - 1] ^= 1;   /* the record's own CRC-16: the checker's code 5 at length - 2 */
    CHECK(transfer(&bad, TB_CFG_DATA_MAX) == TB_R_RECORD && reply.a == TB_CHK_CRC && reply.b == bad.n - 2 && serving(&r)); }
  /* ABORT; RESET during a transfer */
  CHECK(query() == TB_R_OK); sid = reply.sid; gen = reply.a;
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen, NULL, 0) == TB_R_OK && op(TB_OP_ABORT, sid, 0, 0, 0, NULL, 0) == TB_R_OK);
  CHECK(op(TB_OP_CHUNK, sid, 0, 0, 0, r2.b, 208) == TB_R_ORDER && reply.a == 0);
  CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen, NULL, 0) == TB_R_OK && op(TB_OP_CHUNK, sid, 0, 0, 0, r2.b, 208) == TB_R_OK);
  serial = blk->serial;
  CHECK(op(TB_OP_RESET, sid, 0, 0, gen, NULL, 0) == TB_R_OK && reply.a == gen + 1 && serving_default() && blk->serial == serial + 1);
  CHECK(blk->session.state == TB_SS_IDLE && op(TB_OP_CHUNK, sid, 208, 0, 0, r2.b + 208, 94) == TB_R_ORDER);
  /* GET with the default in use: b = 0, no data; offset 1 is past the length */
  CHECK(op(TB_OP_GET, sid, 0, 0, 0, NULL, 0) == TB_R_OK && reply.b == 0 && !reply.length);
  CHECK(op(TB_OP_GET, sid, 1, 0, 0, NULL, 0) == TB_R_INVALID);
  CHECK(query() == TB_R_OK && reply.b == TB_CFG_SONG && reply.a == blk->file_gen && reply.c == (1024u | 2u << 16));
  /* GET at every offset, at the length, past it */
  CHECK(transfer(&r, TB_CFG_DATA_MAX) == TB_R_OK);
  sid = token();
  for (uint32_t off = 0; off <= r.n; off++) {
    CHECK(op(TB_OP_GET, sid, off, 0, 0, NULL, 0) == TB_R_OK && reply.b == r.n);
    size_t want = r.n - off < TB_CFG_DATA_MAX ? r.n - off : TB_CFG_DATA_MAX;
    CHECK(reply.length == want && (!want || !memcmp(reply.data, r.b + off, want)));
  }
  CHECK(op(TB_OP_GET, sid, (uint32_t)r.n + 1, 0, 0, NULL, 0) == TB_R_INVALID);
  CHECK(op(TB_OP_GET, sid, 0xffffff00u, 0, 0, NULL, 0) == TB_R_INVALID);
  CHECK(op(TB_OP_GET, sid, 0xffffffffu, 0, 0, NULL, 0) == TB_R_INVALID);
  /* BEGIN, COMMIT and RESET with the OTA byte set, with the gate on and off; QUERY, CHUNK, GET and ABORT are not OTA-blocked */
  for (unsigned g = 0; g < 2; g++) {
    CHECK(query() == TB_R_OK); sid = reply.sid; gen = reply.a;
    CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen, NULL, 0) == TB_R_OK);
    CHECK(op(TB_OP_CHUNK, sid, 0, 0, 0, r2.b, 208) == TB_R_OK && op(TB_OP_CHUNK, sid, 208, 0, 0, r2.b + 208, 94) == TB_R_OK);
    ota = true; gate = g == 0;
    CHECK(op(TB_OP_COMMIT, sid, (uint32_t)r2.n, crc, 0, NULL, 0) == TB_R_BLOCKED);
    CHECK(op(TB_OP_BEGIN, sid, (uint32_t)r2.n, crc, gen, NULL, 0) == TB_R_BLOCKED);
    CHECK(op(TB_OP_RESET, sid, 0, 0, gen, NULL, 0) == TB_R_BLOCKED);
    if (g == 0) CHECK(op(TB_OP_GET, sid, 0, 0, 0, NULL, 0) == TB_R_OK);
    else CHECK(op(TB_OP_GET, sid, 0, 0, 0, NULL, 0) == TB_R_BLOCKED && query() == TB_R_BLOCKED);   /* the gate shut: every op */
    CHECK(serving(&r) && blk->file_gen == gen);
    ota = false; gate = true;
    CHECK(op(TB_OP_COMMIT, sid, (uint32_t)r2.n, crc, 0, NULL, 0) == TB_R_OK && serving(&r2));   /* the transfer survived */
    CHECK(transfer(&r, TB_CFG_DATA_MAX) == TB_R_OK);
  }
  /* the gate shut: BLOCKED for every op, nothing changes */
  gate = false;
  for (unsigned o = 0; o < TB_OPS; o++) CHECK(op(o, token(), 0, 0, blk->file_gen, o == TB_OP_CHUNK ? r.b : NULL, o == TB_OP_CHUNK ? 4 : 0) == TB_R_BLOCKED);
  gate = true;
  CHECK(serving(&r));
  /* a QUERY with a nonzero sid is refused; ops without a token answer SESSION */
  CHECK(op(TB_OP_QUERY, 5, 0, 0, client_id, NULL, 0) == TB_R_INVALID);
  CHECK(op(TB_OP_BEGIN, 0, (uint32_t)r.n, 0, 0, NULL, 0) == TB_R_SESSION);
  /* chunk sizes other than 208 */
  rec_of_len(&r2, 794, 12, 6);
  CHECK(transfer(&r2, 1) == TB_R_OK && serving(&r2));
  CHECK(transfer(&r, 97) == TB_R_OK && serving(&r));
  free(blk); blk = NULL;
  CHECK(fk.live == 0 && fk.allocs == fk.frees && fk.max_live == 1);
}

/* ---- 5: the store ---- */
static void store(void)
{
  Rec a, b, c;
  rec_of_len(&a, 302, 1, 1); rec_of_len(&b, 794, 2, 2); rec_of_len(&c, 210, 3, 3);
  uint8_t st[2];
  /* load picks the usable bank with the higher generation */
  fake_reset(); seed_bank(0, a.b, a.n, 5); seed_bank(1, b.b, b.n, 6);
  fresh(); CHECK(blk->active == 1 && blk->newest == 1 && blk->file_gen == 6 && serving(&b));
  fake_reset(); seed_bank(0, a.b, a.n, 9); seed_bank(1, b.b, b.n, 6);
  fresh(); CHECK(blk->active == 0 && serving(&a));
  /* a reset file with a higher generation: the default; a record above it: the record */
  fake_reset(); seed_bank(0, a.b, a.n, 4); seed_bank(1, NULL, 0, 5);
  fresh(); CHECK(blk->active == TB_BANK_NONE && blk->newest == 1 && serving_default() && blk->file_gen == 5);
  fake_reset(); seed_bank(0, a.b, a.n, 6); seed_bank(1, NULL, 0, 5);
  fresh(); CHECK(blk->active == 0 && serving(&a));
  /* an oversize file (1,041 bytes and more) in either bank is bad, and the block's other fields are untouched */
  for (unsigned bank = 0; bank < 2; bank++)
    for (unsigned extra = 1; extra <= 3; extra++) {
      fake_reset(); seed_bank(bank ^ 1, a.b, a.n, 3); seed_bank(bank, b.b, b.n, 8);
      fk.len[bank] = TB_FILE_MAX + (int)extra;   /* trailing bytes after a sound 810-byte file */
      memset(fk.data[bank] + 810, 0xee, (size_t)fk.len[bank] - 810);
      blk = blk ? blk : malloc(sizeof *blk);
      tb_cfg_init(blk);
      memset(blk->slot[bank], 0x5a, TB_FILE_MAX);
      CHECK(tb_cfg_load(blk, &io, st));
      CHECK(st[bank] == TB_BANK_BAD && st[bank ^ 1] == TB_BANK_SOUND && blk->active == (bank ^ 1) && blk->newest == (bank ^ 1) && serving(&a));
      CHECK(blk->file_gen == 3 && blk->ready);
      bool untouched = true;
      for (unsigned i = 0; i < TB_FILE_MAX; i++) if (blk->slot[bank][i] != 0x5a) untouched = false;
      CHECK(untouched);
    }
  /* a file of exactly 1,040 bytes (a 1,024-byte record) that is otherwise sound is read whole and refused by the checker */
  { Rec j; junk(&j, 1024, 1); fake_reset(); seed_bank(0, j.b, j.n, 4); seed_bank(1, a.b, a.n, 2); fresh();
    CHECK(fk.len[0] == TB_FILE_MAX && blk->active == 1 && blk->newest == 0 && blk->file_gen == 4); }
  /* what a file's CRC-32 can't tell: the two zero bytes, and bytes after its end */
  {
    uint32_t gen; size_t len, n = TB_FILE_HEAD + a.n + TB_FILE_CRC; uint8_t f[TB_FILE_MAX] = {0};
    memcpy(f + TB_FILE_HEAD, a.b, a.n);
    CHECK(tb_file_seal(f, 7, a.n) == n && tb_file_sound(f, n, &gen, &len) && gen == 7 && len == a.n);
    CHECK(!tb_file_sound(f, n + 1, &gen, &len) && !tb_file_sound(f, n + 200, &gen, &len));
    for (unsigned i = 0; i < 2; i++) {
      tb_file_seal(f, 7, a.n); f[TB_FILE_ZERO + i] = 1; tb_cfg_wr32(f + TB_FILE_HEAD + a.n, tb_cfg_crc32(f, TB_FILE_HEAD + a.n));
      CHECK(!tb_file_sound(f, n, &gen, &len));
    }
  }
  /* torn or damaged banks: the other is used; both broken: the default */
  for (unsigned bank = 0; bank < 2; bank++)
    for (unsigned how = 0; how < 5; how++) {
      fake_reset(); seed_bank(bank ^ 1, a.b, a.n, 3); seed_bank(bank, b.b, b.n, 4);
      if (how == 0) fk.len[bank] = 400;                     /* cut short */
      if (how == 1) fk.data[bank][100] ^= 1;                /* CRC-32 */
      if (how == 2) fk.data[bank][0] = 0;                   /* magic */
      if (how == 3) fk.data[bank][TB_FILE_LEN] ^= 4;        /* length field */
      if (how == 4) fk.len[bank] = 10;                      /* shorter than a head */
      fresh(); CHECK(blk->active == (bank ^ 1) && serving(&a) && blk->ready);
    }
  fake_reset(); seed_bank(0, a.b, a.n, 3); seed_bank(1, b.b, b.n, 4); fk.len[0] = 200; fk.data[1][50] ^= 1;
  fresh(); CHECK(blk->active == TB_BANK_NONE && blk->newest == TB_BANK_NONE && serving_default() && blk->ready && blk->file_gen == 0);
  /* a torn write of either bank leaves the other in use; the read-back failing after a good write: the bank is made bad and
   * a fresh load returns the old record */
  for (unsigned mode = W_TORN; mode <= W_READBACK_ERR; mode++) {
    fake_reset(); seed_bank(0, a.b, a.n, 10);
    fresh(); CHECK(blk->active == 0 && serving(&a));
    fk.write_mode[1] = (int)mode;
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_STORAGE && reply.b == 0);
    CHECK(serving(&a) && blk->active == 0 && blk->file_gen == 10 && blk->ready);
    CHECK(mode == W_FAIL_OPEN || fk.kills[1] == 1);
    fresh(); CHECK(blk->active == 0 && serving(&a));
    /* and then a good save goes to bank 1 */
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == 1 && serving(&b) && blk->file_gen == 11);
    fresh(); CHECK(blk->active == 1 && serving(&b));
  }
  /* the kill fails too: STORAGE with b = 1, ready 0, the next QUERY reloads */
  fake_reset(); seed_bank(0, a.b, a.n, 10); fresh();
  fk.write_mode[1] = W_CORRUPT; fk.kill_fails = true;
  CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_STORAGE && reply.b == 1 && !blk->ready && serving(&a));
  fk.kill_fails = false;
  { uint32_t sid = token(); CHECK(op(TB_OP_BEGIN, sid, (uint32_t)b.n, 0, blk->file_gen, NULL, 0) == TB_R_STORAGE); }
  int reads = fk.reads[0];
  CHECK(query() == TB_R_OK && blk->ready && fk.reads[0] == reads + 1 && serving(&a) && blk->active == 0);
  /* QUERY never reloads while ready */
  reads = fk.reads[0];
  CHECK(query() == TB_R_OK && fk.reads[0] == reads);
  /* RESET, then a torn save: a fresh load still gives the default */
  fake_reset(); seed_bank(0, a.b, a.n, 10); fresh();
  CHECK(query() == TB_R_OK && op(TB_OP_RESET, reply.sid, 0, 0, reply.a, NULL, 0) == TB_R_OK && serving_default());
  CHECK(blk->newest == 1 && blk->active == TB_BANK_NONE);
  fk.write_mode[0] = W_TORN;
  CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_STORAGE && serving_default());
  fresh(); CHECK(serving_default() && blk->active == TB_BANK_NONE);
  /* an unreadable bank: not ready, the getter serves what it has, STORAGE for QUERY, BEGIN, COMMIT and RESET, the retry */
  fake_reset(); seed_bank(0, a.b, a.n, 10); seed_bank(1, b.b, b.n, 11); fk.unreadable[1] = true;
  fresh(); CHECK(!blk->ready && blk->active == 0 && serving(&a));
  CHECK(query() == TB_R_STORAGE);
  blk->session.token = 0x99; blk->session.issued = now_ms;   /* a token from before the bank became unreadable */
  CHECK(op(TB_OP_BEGIN, 0x99, (uint32_t)a.n, 0, blk->file_gen, NULL, 0) == TB_R_STORAGE);
  CHECK(op(TB_OP_COMMIT, 0x99, (uint32_t)a.n, 0, 0, NULL, 0) == TB_R_STORAGE);
  CHECK(op(TB_OP_RESET, 0x99, 0, 0, blk->file_gen, NULL, 0) == TB_R_STORAGE);
  CHECK(op(TB_OP_GET, 0x99, 0, 0, 0, NULL, 0) == TB_R_OK && reply.b == a.n);
  uint32_t serial = blk->serial;
  fk.unreadable[1] = false;
  CHECK(query() == TB_R_OK && blk->ready && blk->active == 1 && serving(&b) && blk->serial == serial + 1);   /* the retry swaps */
  /* a sound bank whose record the checker refuses (a version 3 record, generation 50) beside an older usable bank
   * (generation 10): the older one is active and is served during the whole transfer; the save writes the version 3
   * bank with generation 51; a torn write there leaves the old record in use */
  {
    Rec v3 = c; v3.b[TB_REC_VER] = 3; uint16_t cc = tb_crc16(v3.b, v3.n - 2); v3.b[v3.n - 2] = (uint8_t)cc; v3.b[v3.n - 1] = (uint8_t)(cc >> 8);
    fake_reset(); seed_bank(0, a.b, a.n, 10); seed_bank(1, v3.b, v3.n, 50);
    fresh(); CHECK(blk->active == 0 && blk->newest == 1 && blk->file_gen == 50 && serving(&a));
    CHECK(query() == TB_R_OK && reply.a == 50);
    fk.write_mode[1] = W_TORN;
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_STORAGE && serving(&a) && fk.writes[0] == 0 && fk.writes[1] == 1);
    CHECK(tb_cfg_rd32(blk->slot[1] + TB_FILE_GEN) == 51);
    /* The torn bank was made bad, so a fresh block sees generation 10 only; its save is 11, into bank 1 again. */
    fresh(); CHECK(blk->active == 0 && serving(&a) && blk->file_gen == 10);
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == 1 && blk->file_gen == 11 && serving(&b) && fk.writes[0] == 0);
    fresh(); CHECK(blk->active == 1 && serving(&b) && blk->file_gen == 11);
    /* Without the tear: the version 3 bank (generation 50) is overwritten with 51, the old record on disk until then. */
    fake_reset(); seed_bank(0, a.b, a.n, 10); seed_bank(1, v3.b, v3.n, 50); fresh();
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == 1 && blk->file_gen == 51 && fk.writes[0] == 0);
    fresh(); CHECK(blk->active == 1 && serving(&b) && blk->file_gen == 51);
  }
  /* the banks alternate over 10 saves, and the serial never repeats over COMMIT, RESET, COMMIT */
  fake_reset(); fresh();
  uint32_t seen[32]; unsigned ns = 0; seen[ns++] = blk->serial;
  for (unsigned i = 0; i < 10; i++) {
    Rec r; rec_of_len(&r, 46 + 4 * (i * 7 % 180), i, i);
    unsigned want = blk->active < 2 ? blk->active ^ 1u : blk->newest < 2 ? blk->newest ^ 1u : 0u;
    CHECK(transfer(&r, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == want && blk->active == (i & 1) && serving(&r));
    for (unsigned k = 0; k < ns; k++) CHECK(seen[k] != blk->serial);
    seen[ns++] = blk->serial;
    if (i == 4) {
      CHECK(query() == TB_R_OK && op(TB_OP_RESET, reply.sid, 0, 0, reply.a, NULL, 0) == TB_R_OK && serving_default());
      for (unsigned k = 0; k < ns; k++) CHECK(seen[k] != blk->serial);
      seen[ns++] = blk->serial;
      i++;   /* the reset took bank 1's turn */
      Rec r2; rec_of_len(&r2, 98, 77, 2);
      CHECK(transfer(&r2, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == 0);
      for (unsigned k = 0; k < ns; k++) CHECK(seen[k] != blk->serial);
      seen[ns++] = blk->serial;
      i++;
    }
  }
  CHECK(fk.writes[0] + fk.writes[1] == 10 && fk.writes[0] == 5 && fk.writes[1] == 5);   /* 9 commits and 1 reset */
  /* scratch accounting: one buffer at a time, every one freed */
  free(blk); blk = NULL;
  CHECK(fk.live == 0 && fk.allocs == fk.frees && fk.max_live == 1);
}
/* The alloc failing (a separate interface whose alloc returns NULL). */
static void *no_alloc(void *ctx, size_t n) { (void)ctx; (void)n; return NULL; }
static void store_no_heap(void)
{
  TBCfgIO none = io; none.alloc = no_alloc;
  Rec a; rec_of_len(&a, 302, 1, 1);
  fake_reset(); seed_bank(0, a.b, a.n, 4);
  TBCfgBlock *b = malloc(sizeof *b); tb_cfg_init(b);
  CHECK(tb_cfg_load(b, &none, NULL) && b->loaded && !b->ready && b->active == TB_BANK_NONE && b->serial == 1);
  CHECK(!tb_cfg_load(b, &none, NULL) && b->serial == 1);
  CHECK(tb_cfg_load(b, &io, NULL) && b->ready && b->active == 0 && b->serial == 2);
  bool unknown = true;
  memcpy(b->slot[1] + TB_FILE_HEAD, a.b, a.n);
  int w = fk.writes[1];
  CHECK(tb_cfg_save(b, &none, 1, a.n, &unknown) == TB_R_STORAGE && !unknown && fk.writes[1] == w && b->active == 0);
  CHECK(tb_cfg_save(b, &io, 0, a.n, &unknown) == TB_R_STORAGE && fk.writes[0] == 0);   /* never the active bank */
  free(b);
}

/* ---- more cases ---- */
static void fixes(void)
{
  Rec a, b, c;
  rec_of_len(&a, 302, 1, 1); rec_of_len(&b, 794, 2, 2); rec_of_len(&c, 210, 3, 3);
  /* M1 / S1: a reload keeps the active bank when it is unreadable, unless a newer usable bank was read. */
  for (unsigned both = 0; both < 2; both++) {
    fake_reset(); seed_bank(0, a.b, a.n, 10); fresh();
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == 1 && blk->file_gen == 11);
    fk.write_mode[0] = W_CORRUPT; fk.kill_fails = true;   /* the save's result is unknown: STORAGE b = 1, not ready */
    CHECK(transfer(&c, TB_CFG_DATA_MAX) == TB_R_STORAGE && reply.b == 1 && !blk->ready);
    fk.kill_fails = false;
    uint32_t serial = blk->serial;
    fk.unreadable[1] = true; fk.unreadable[0] = both;
    CHECK(!tb_cfg_load(blk, &io, NULL) && !blk->ready && blk->active == 1 && serving(&b) && blk->serial == serial);   /* the 10 s retry */
    CHECK(query() == TB_R_STORAGE && blk->active == 1 && serving(&b) && blk->serial == serial);                        /* QUERY's reload */
    fk.unreadable[0] = fk.unreadable[1] = false;
    CHECK(!tb_cfg_load(blk, &io, NULL) && blk->ready && blk->active == 1 && serving(&b) && blk->serial == serial);    /* bank 0 is bad */
  }
  /* Only the active bank unreadable, the older usable record readable in the other bank: still the active one. */
  fake_reset(); seed_bank(0, a.b, a.n, 10); fresh();
  CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == 1);
  fk.write_mode[0] = W_FAIL_OPEN; fk.kill_fails = true;   /* nothing reached bank 0, but the kill failed: unknown */
  CHECK(transfer(&c, TB_CFG_DATA_MAX) == TB_R_STORAGE && reply.b == 1 && !blk->ready);
  fk.kill_fails = false;
  { uint32_t serial = blk->serial; fk.unreadable[1] = true;
    CHECK(!tb_cfg_load(blk, &io, NULL) && blk->active == 1 && serving(&b) && blk->serial == serial && !blk->ready);
    fk.unreadable[1] = false;
    CHECK(!tb_cfg_load(blk, &io, NULL) && blk->ready && blk->active == 1 && serving(&b) && blk->serial == serial); }
  /* A newer usable bank read during the reload replaces the unreadable active one (the unknown save had landed). */
  fake_reset(); seed_bank(0, a.b, a.n, 10); fresh();
  CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == 1);
  fk.write_mode[0] = W_READBACK_ERR; fk.kill_fails = true;
  CHECK(transfer(&c, TB_CFG_DATA_MAX) == TB_R_STORAGE && reply.b == 1 && !blk->ready);
  fk.kill_fails = false;
  { uint32_t serial = blk->serial; fk.unreadable[1] = true;
    CHECK(tb_cfg_load(blk, &io, NULL) && blk->active == 0 && serving(&c) && blk->file_gen == 12 && blk->serial == serial + 1 && !blk->ready); }
  /* A first load with the only stored bank unreadable still serves the default (nothing to have). */
  fake_reset(); seed_bank(1, b.b, b.n, 3); fk.unreadable[1] = true;
  fresh(); CHECK(!blk->ready && blk->active == TB_BANK_NONE && serving_default());

  /* S1: generations wrap. A bank at 0xffffffff loses to the next save (generation 1, 0 skipped). */
  fake_reset(); seed_bank(0, a.b, a.n, 0xffffffffu); fresh();
  CHECK(blk->active == 0 && blk->file_gen == 0xffffffffu && query() == TB_R_OK && reply.a == 0xffffffffu);
  CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == 1 && blk->file_gen == 1 && reply.a == 1);
  CHECK(tb_cfg_rd32(fk.data[1] + TB_FILE_GEN) == 1);
  fresh(); CHECK(blk->active == 1 && serving(&b) && blk->file_gen == 1 && blk->newest == 1);
  CHECK(transfer(&c, TB_CFG_DATA_MAX) == TB_R_OK && blk->active == 0 && blk->file_gen == 2);
  fresh(); CHECK(blk->active == 0 && serving(&c) && blk->file_gen == 2);
  /* seeded pairs across the wrap, both orders */
  static const uint32_t pair[][2] = {{0xffffffffu, 1}, {0xfffffffeu, 0xffffffffu}, {0xffffffffu, 0}, {5, 4}, {7, 7}};
  static const unsigned win[] = {1, 1, 1, 0, 0};
  for (unsigned k = 0; k < 5; k++) for (unsigned swap = 0; swap < 2; swap++) {
    fake_reset(); seed_bank(swap, a.b, a.n, pair[k][0]); seed_bank(swap ^ 1, b.b, b.n, pair[k][1]);
    fresh();
    unsigned w = k == 4 ? 0 : (win[k] ^ swap);   /* a tie goes to bank 0 */
    CHECK(blk->active == w && blk->newest == w && blk->file_gen == pair[k][w ^ swap]);
  }
  /* a reload never moves file_gen back: a newer save, then a reload that sees only the older bank */
  fake_reset(); seed_bank(0, a.b, a.n, 0xfffffffeu); fresh();
  CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && blk->file_gen == 0xffffffffu);
  fk.len[1] = 40; blk->ready = 0;   /* bank 1 cut: the reload sees bank 0 (0xfffffffe) only */
  (void)tb_cfg_load(blk, &io, NULL);
  CHECK(blk->active == 0 && blk->file_gen == 0xffffffffu);

  /* S2: BEGIN and COMMIT agree on a CRC-32 that is not the received bytes' (a valid record of the same length): CRC. */
  {
    Rec x, y; rec_of_len(&x, 302, 30, 4); rec_of_len(&y, 302, 31, 5);
    CHECK(x.n == y.n && memcmp(x.b, y.b, x.n));
    fake_reset(); seed_bank(0, a.b, a.n, 10); fresh();
    CHECK(query() == TB_R_OK);
    uint32_t sid = reply.sid, crc = tb_cfg_crc32(y.b, y.n);
    CHECK(op(TB_OP_BEGIN, sid, (uint32_t)x.n, crc, blk->file_gen, NULL, 0) == TB_R_OK);
    for (size_t off = 0; off < x.n; off += TB_CFG_DATA_MAX) {
      size_t k = x.n - off < TB_CFG_DATA_MAX ? x.n - off : TB_CFG_DATA_MAX;
      CHECK(op(TB_OP_CHUNK, sid, (uint32_t)off, 0, 0, x.b + off, k) == TB_R_OK);
    }
    CHECK(op(TB_OP_COMMIT, sid, (uint32_t)x.n, crc, 0, NULL, 0) == TB_R_CRC && serving(&a) && fk.writes[1] == 0);
  }
  /* N3: the read-back must be exactly the bytes written (an old longer file whose tail a write did not cut). */
  {
    fake_reset(); seed_bank(0, a.b, a.n, 10); seed_bank(1, b.b, b.n, 3); fk.data[1][100] ^= 1;   /* bank 1: 810 bad bytes */
    fresh(); CHECK(blk->active == 0);
    Rec s302; rec_of_len(&s302, 302, 40, 6);
    fk.write_mode[1] = W_NO_TRUNCATE;
    CHECK(transfer(&s302, TB_CFG_DATA_MAX) == TB_R_STORAGE && reply.b == 0 && serving(&a) && fk.kills[1] == 1 && blk->active == 0);
  }
  /* N1 (store): a scratch failure on a reload restarts the 10 s count. */
  {
    TBCfgIO none = io; none.alloc = no_alloc;
    fake_reset(); seed_bank(0, a.b, a.n, 4); fresh();
    blk->retry = 10;
    CHECK(!tb_cfg_load(blk, &none, NULL) && blk->retry == 0 && !blk->ready && serving(&a));
  }
  /* N5: a late copy of the last good COMMIT after the next BEGIN gets the old answer and leaves the new transfer alone. */
  {
    fake_reset(); fresh();
    CHECK(transfer(&a, TB_CFG_DATA_MAX) == TB_R_OK && reply.a == 1);
    uint32_t sid = token(), cseq = seq_no - 1, crc = tb_cfg_crc32(b.b, b.n);
    CHECK(op(TB_OP_BEGIN, sid, (uint32_t)b.n, crc, blk->file_gen, NULL, 0) == TB_R_OK);
    CHECK(op(TB_OP_CHUNK, sid, 0, 0, 0, b.b, TB_CFG_DATA_MAX) == TB_R_OK);
    uint32_t keep = seq_no; seq_no = cseq;
    CHECK(op(TB_OP_COMMIT, sid, (uint32_t)a.n, tb_cfg_crc32(a.b, a.n), 0, NULL, 0) == TB_R_OK && reply.a == 1 && blk->session.state == TB_SS_TRANSFER);
    seq_no = keep;
    for (size_t off = TB_CFG_DATA_MAX; off < b.n; off += TB_CFG_DATA_MAX) {
      size_t k = b.n - off < TB_CFG_DATA_MAX ? b.n - off : TB_CFG_DATA_MAX;
      CHECK(op(TB_OP_CHUNK, sid, (uint32_t)off, 0, 0, b.b + off, k) == TB_R_OK);
    }
    CHECK(op(TB_OP_COMMIT, sid, (uint32_t)b.n, crc, 0, NULL, 0) == TB_R_OK && reply.a == 2 && serving(&b));
    /* no COMMIT yet: a COMMIT with sid and seq 0 is not taken as a repeat */
    fake_reset(); fresh();
    CHECK(query() == TB_R_OK && blk->session.commit_sid == 0);
  }
  /* A second transfer under a new QUERY whose COMMIT reuses the first one's seq is saved (the
   * test token makes the two tokens equal, as random_token does here). */
  {
    Rec x; rec_of_len(&x, 302, 50, 7);
    CHECK(x.n == a.n && memcmp(x.b, a.b, a.n));
    fake_reset(); fresh();
    seq_no = 1; CHECK(transfer(&a, TB_CFG_DATA_MAX) == TB_R_OK && reply.a == 1 && reply.seq == 5);
    uint32_t t1 = token();
    seq_no = 1; CHECK(transfer(&x, TB_CFG_DATA_MAX) == TB_R_OK && reply.a == 2 && reply.seq == 5 && token() == t1);
    CHECK(serving(&x) && blk->file_gen == 2 && blk->session.state == TB_SS_COMMITTED);
    /* After a RESET, a late copy of the COMMIT before it is not a repeat (no transfer: ORDER) */
    CHECK(op(TB_OP_RESET, t1, 0, 0, blk->file_gen, NULL, 0) == TB_R_OK && serving_default() && blk->session.commit_sid == 0);
    uint32_t keep = seq_no; seq_no = 5;
    CHECK(op(TB_OP_COMMIT, t1, (uint32_t)x.n, tb_cfg_crc32(x.b, x.n), 0, NULL, 0) == TB_R_ORDER && serving_default());
    seq_no = keep;
  }
  /* The default in use because of a reset file in the newest bank; that bank
   * unreadable at a not-ready reload keeps the default (the older record in the other bank does not become active). */
  {
    fake_reset(); seed_bank(0, a.b, a.n, 5); seed_bank(1, NULL, 0, 6); fresh();
    CHECK(blk->active == TB_BANK_NONE && blk->newest == 1 && serving_default());
    uint32_t serial = blk->serial;
    fk.unreadable[1] = true; blk->ready = 0;
    CHECK(!tb_cfg_load(blk, &io, NULL) && blk->active == TB_BANK_NONE && serving_default() && blk->serial == serial && !blk->ready);
    fk.unreadable[1] = false;
    CHECK(!tb_cfg_load(blk, &io, NULL) && blk->ready && blk->active == TB_BANK_NONE && blk->serial == serial);
    /* reached through the store: RESET, then a COMMIT to bank 0 whose open and kill fail (unknown), then the retry */
    fake_reset(); seed_bank(0, a.b, a.n, 5); fresh();
    CHECK(query() == TB_R_OK && op(TB_OP_RESET, reply.sid, 0, 0, reply.a, NULL, 0) == TB_R_OK && serving_default() && blk->newest == 1);
    fk.write_mode[0] = W_FAIL_OPEN; fk.kill_fails = true;
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_STORAGE && reply.b == 1 && !blk->ready);
    fk.kill_fails = false; fk.unreadable[1] = true; serial = blk->serial;
    CHECK(!tb_cfg_load(blk, &io, NULL) && serving_default() && blk->serial == serial);
    /* a newest bank that is sound but unusable is never kept: here the older record is active anyway */
    Rec v3 = c; v3.b[TB_REC_VER] = 3; uint16_t cc = tb_crc16(v3.b, v3.n - 2); v3.b[v3.n - 2] = (uint8_t)cc; v3.b[v3.n - 1] = (uint8_t)(cc >> 8);
    fake_reset(); seed_bank(0, a.b, a.n, 5); seed_bank(1, v3.b, v3.n, 6); fresh();
    CHECK(blk->active == 0 && blk->newest == 1 && serving(&a));
    /* the default in use with no usable bank, the newest bank sound but unusable and its slot stale with a sealed record
     * (a staged save): unreadable at a reload, it is not kept (only a reset file is) */
    fake_reset(); seed_bank(0, a.b, a.n, 5); fk.data[0][60] ^= 1; seed_bank(1, v3.b, v3.n, 6); fresh();
    CHECK(blk->active == TB_BANK_NONE && blk->newest == 1 && serving_default());
    memcpy(blk->slot[1] + TB_FILE_HEAD, b.b, b.n); (void)tb_file_seal(blk->slot[1], 6, b.n);
    serial = blk->serial; fk.unreadable[1] = true; blk->ready = 0;
    CHECK(!tb_cfg_load(blk, &io, NULL) && blk->active == TB_BANK_NONE && serving_default() && blk->serial == serial);
    /* A never-written slot (all zeros: no TBF1 magic, length 0, generation 0) is not a reset file and is
     * not kept. Bank 0 bad and bank 1 sound but unusable at the first load (slot 1 never copied); at the reload bank 0 now
     * reads as a usable record at generation 0xfffffff0 and bank 1 is unreadable. The zero slot's generation 0 would be
     * "newer" than 0xfffffff0 (wrap-aware), so keeping it would leave the default in use; the record must be served. */
    fake_reset(); seed_bank(0, a.b, a.n, 0xfffffff0u); fk.data[0][60] ^= 1; seed_bank(1, v3.b, v3.n, 6); fresh();
    CHECK(blk->active == TB_BANK_NONE && blk->newest == 1 && serving_default() && memcmp(blk->slot[1], "TBF1", 4));
    seed_bank(0, a.b, a.n, 0xfffffff0u); fk.unreadable[1] = true; blk->ready = 0;
    CHECK(tb_cfg_load(blk, &io, NULL) && blk->active == 0 && serving(&a) && !blk->ready);
  }
  /* N2: one hex character too many (an odd hex length) is refused, though the bytes before it decode. */
  {
    uint8_t raw[TB_CFG_RAW_MAX], wire[TB_CFG_WIRE_MAX + 2], back[TB_CFG_RAW_MAX];
    TBCfgPacket q = {TB_OP_QUERY, 0, 0, 1, 0, 0, 42, NULL, 0};
    size_t k = tb_cfg_packet(raw, sizeof raw, &q, false), w = tb_cfg_wrap(wire, sizeof wire, raw, k, false);
    CHECK(w == 74 && wire[5] == 68 && tb_cfg_unwrap(wire, w, back, sizeof back, false) == k);
    wire[w] = '0'; wire[5] = 69;
    CHECK(!tb_cfg_unwrap(wire, w + 1, back, sizeof back, false));
  }
  free(blk); blk = NULL;
}

/* ---- 6: the getter ---- */
static void getter_rules(void)
{
  size_t n, dn; uint32_t s = 99;
  const uint8_t *d = tb_strip_default(&dn);
  CHECK(tb_cfg_record(NULL, &n, &s, d, dn) == d && n == dn && s == 0);          /* no block */
  TBCfgBlock *b = malloc(sizeof *b); tb_cfg_init(b);
  b->serial = 5; b->active = 0;                                                    /* not loaded: the default, serial 0 */
  CHECK(tb_cfg_record(b, &n, &s, d, dn) == d && s == 0);
  Rec a; rec_of_len(&a, 302, 1, 1);
  fake_reset(); seed_bank(1, a.b, a.n, 3);
  tb_cfg_init(b); CHECK(tb_cfg_load(b, &io, NULL));
  const uint8_t *p = tb_cfg_record(b, &n, &s, d, dn);
  CHECK(p == b->slot[1] + TB_FILE_HEAD && n == a.n && s == b->serial && s != 0 && !memcmp(p, a.b, n));
  fake_reset(); tb_cfg_init(b); CHECK(tb_cfg_load(b, &io, NULL));                  /* loaded, none active: the default with the serial */
  CHECK(tb_cfg_record(b, &n, &s, d, dn) == d && s == b->serial && s == 1);
  /* the serial never 0 after the first load, even across a wrap */
  b->serial = 0xffffffffu; tb_cfg_bump(b); CHECK(b->serial == 1);
  free(b);
}

#include "board_v2_cfg_guard.inc"

/* ---- --load, --replay ---- */
/* A bank of the fake partition from a file; false when the file is longer than a bank here can be. */
static bool bank_from(unsigned bank, FILE *s)
{
  fk.len[bank] = (int)fread(fk.data[bank], 1, sizeof fk.data[bank], s);
  bool all = fgetc(s) == EOF && !ferror(s);
  fclose(s);
  return all;
}
static int load(char **banks)
{
  fake_reset();
  for (unsigned bank = 0; bank < 2; bank++) {
    if (!strcmp(banks[bank], "-")) continue;
    FILE *s = fopen(banks[bank], "rb");
    if (!s || !bank_from(bank, s)) { printf("load: can't take %s\n", banks[bank]); return 2; }
  }
  blk = malloc(sizeof *blk); tb_cfg_init(blk);
  uint8_t st[2];
  (void)tb_cfg_load(blk, &io, st);
  size_t n, dn; uint32_t s;
  const uint8_t *d = tb_strip_default(&dn), *p = tb_cfg_record(blk, &n, &s, d, dn);
  printf("load: bank0=%u bank1=%u ready=%u active=%u newest=%u fgen=%u len=%u crc32=%08x\n", st[0], st[1], blk->ready, blk->active,
         blk->newest, blk->file_gen, p == d ? 0u : (unsigned)n, p == d ? 0u : tb_cfg_crc32(p, n));
  free(blk);
  return fails ? 1 : 0;
}
static int replay(const char *dir, const char *seed)
{
  char path[1024];
  snprintf(path, sizeof path, "%s/frames.bin", dir);
  FILE *f = fopen(path, "rb");
  if (!f) { printf("no %s\n", path); return 2; }
  static uint8_t buf[1 << 20];
  size_t total = fread(buf, 1, sizeof buf, f);
  fclose(f);
  snprintf(path, sizeof path, "%s/expect.tsv", dir);
  FILE *e = fopen(path, "r");
  char line[512];
  if (e && !fgets(line, sizeof line, e)) { fclose(e); e = NULL; }
  fake_reset();
  if (seed)
    for (unsigned bank = 0; bank < 2; bank++) {
      snprintf(path, sizeof path, "%s/turbo_board_v1_%u.cfg", seed, bank);
      FILE *s = fopen(path, "rb");
      if (s && !bank_from(bank, s)) { printf("%s is too long\n", path); return 2; }
    }
  blk = malloc(sizeof *blk); tb_cfg_init(blk);
  uint8_t st[2];
  (void)tb_cfg_load(blk, &io, st);
  printf("[TurboBoard] store load by=prepare bank0=%u bank1=%u ready=%u active=%u fgen=%u\n", st[0], st[1], blk->ready, blk->active, blk->file_gen);
  size_t at = 0;
  unsigned frames = 0, mism = 0;
  while (at + 10 <= total) {
    if (buf[at] != 0xaa || buf[at + 1] != 0x55) { printf("bad frame at %zu\n", at); return 1; }
    size_t L = (size_t)buf[at + 2] << 8 | buf[at + 3];
    const uint8_t *body = buf + at + 4;
    uint16_t c = 0;
    for (size_t i = 0; i < L; i++) { c ^= (uint16_t)(body[i] << 8); for (int k = 0; k < 8; k++) c = (uint16_t)(c & 0x8000 ? (c << 1) ^ 0x1021 : c << 1); }
    if (((uint16_t)body[L] << 8 | body[L + 1]) != c || body[3] != 15) { printf("bad frame CRC or business at %zu\n", at); return 1; }
    const uint8_t *pl = body + 4;
    size_t pn = L - 4;
    uint8_t raw[TB_CFG_RAW_MAX];
    size_t n = tb_cfg_unwrap(pl, pn, raw, sizeof raw, false);
    TBCfgPacket q, a;
    if (!n || !tb_cfg_decode(raw, n, &q, false)) { printf("frame %u: not a board packet\n", frames); return 1; }
    TBCfgEnv env = {now_ms, q.op == TB_OP_QUERY ? tb_cfg_test_token(q.c) : 0, true, false, guard};
    tb_cfg_handle(blk, &q, &env, &io, &a);
    printf("[TurboBoard] cfg op=%u sid=%08x seq=%u r=%u a=%u b=%u len=%u\n", q.op, a.sid, q.seq, a.result, a.a, a.b, (unsigned)q.length);
    if (a.length) printf("[TurboBoard] cfg get off=%u n=%u crc32=%08x\n", q.a, (unsigned)a.length, tb_cfg_crc32(a.data, a.length));
    if (e && fgets(line, sizeof line, e)) {
      char want[16] = "";
      unsigned idx, sq; char opn[16], sid[24];
      if (sscanf(line, "%u\t%15s\t%u\t%23s\t%15s", &idx, opn, &sq, sid, want) == 5) {
        bool ok = !strcmp(want, "OK") ? a.result == TB_R_OK : a.result != TB_R_OK;
        if (!ok) { printf("  MISMATCH: expected %s\n", want); mism++; }
      }
    }
    now_ms += 100;
    frames++;
    at += 4 + L + 2;
  }
  if (e) fclose(e);
  size_t n, dn; uint32_t s;
  const uint8_t *d = tb_strip_default(&dn), *p = tb_cfg_record(blk, &n, &s, d, dn);
  printf("replay: %u frames, %u mismatches; active=%u len=%zu serial=%u fgen=%u default=%u record_crc32=%08x\n", frames, mism,
         blk->active, n, s, blk->file_gen, p == d, tb_cfg_crc32(p, n));
  for (unsigned bank = 0; bank < 2; bank++) {
    if (fk.len[bank] < 0) continue;
    snprintf(path, sizeof path, "%s/after_bank%u.cfg", dir, bank);
    FILE *o = fopen(path, "wb");
    if (o) { fwrite(fk.data[bank], 1, (size_t)fk.len[bank], o); fclose(o); }
  }
  free(blk);
  return mism ? 1 : 0;
}

int main(int argc, char **argv)
{
  if (argc > 2 && !strcmp(argv[1], "--replay")) return replay(argv[2], argc > 3 ? argv[3] : NULL);
  if (argc == 4 && !strcmp(argv[1], "--load")) return load(argv + 2);
  on_the_wire();
  codec();
  session();
  store();
  store_no_heap();
  getter_rules();
  fixes();
  guard_cases();
  if (fails) { printf("board_v2_cfg_test: %d of %d checks FAILED\n", fails, checks); return 1; }
  printf("board_v2_cfg_test: all %d checks passed\n", checks);
  return 0;
}
