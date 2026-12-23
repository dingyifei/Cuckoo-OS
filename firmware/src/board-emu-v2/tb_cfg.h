#ifndef TIO_TB_CFG_H
#define TIO_TB_CFG_H
/* The board's stored record. Pure: the message codec, the session rules, the
 * file layout, the bank choice, load and save against a file interface, what the boot guard's record says about the stored
 * layout, and the record getter, all on a heap block the settings controller owns. No stock call: the glue in
 * global-remote-v1/remote_native.c (inside #if TIO_BOARD_STORE) gives it the tap_fs_* file calls, the clock, the gate, the
 * OTA byte and the guard. Host-tested in tests/board_v2_cfg_test.c against a fake file layer under AddressSanitizer.
 *
 * Packet (little-endian, before the hex wrap), a copy of camera-v1/camera.c's codec under new tags and magics:
 *   magic 4 "TBS1" (phone to glasses) or "TBR1" (reply), ver 1 = 1, op 1 (0..6), result 1 (0..8; 0 in a request),
 *   zero 1, sid 4 (the session token; 0 in QUERY), seq 4 (never 0; the reply repeats it), a, b, c 4 each,
 *   crc32 4 over the 28 bytes before it and the data, data 0..208 (only a CHUNK request and a GET reply carry data).
 * Wire: the PbMsg {1: 1, 2: 127, 3: "TBS:" or "TBR:" + the packet in lower-case hex}, 74 to 492 bytes, as the camera's.
 *
 * File, little-endian: magic "TBF1" 4, file_gen 4 (counts saves; "the generation" of the messages), length 2 (record
 * bytes 46..1024, or 0 for the reset file), zero 2, the record, crc32 4 over every byte before it. 16 + 1,024 = 1,040 at
 * most; a load reads 1,041 bytes so an oversize file is caught. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>
#include "tb_check.h"
#include "tb_guard.h"

/* ---- codec ---- */
enum { TB_CFG_HEAD = 32, TB_CFG_DATA_MAX = 208, TB_CFG_RAW_MAX = 240, TB_CFG_WIRE_MAX = 492, TB_CFG_WIRE_MIN = 74 };
enum { TB_OP_QUERY, TB_OP_BEGIN, TB_OP_CHUNK, TB_OP_COMMIT, TB_OP_ABORT, TB_OP_GET, TB_OP_RESET, TB_OPS };
enum { TB_R_OK, TB_R_INVALID, TB_R_SESSION, TB_R_BUSY, TB_R_ORDER, TB_R_CRC, TB_R_RECORD, TB_R_STORAGE, TB_R_BLOCKED,
       TB_RESULTS };
#define TB_CFG_CAP TB_REC_MAX                         /* QUERY's c: cap in bits 0..15, record version in bits 16..23 */
/* In b of a good QUERY answer: this firmware shows the iPhone's song on Main (TB_ITEM_PLAY) whether or not the Music page was
 * opened. Older firmware leaves the bit 0, and a phone that does not know it ignores it. */
#define TB_CFG_SONG (1u << 19)
_Static_assert(!(TB_CFG_SONG & (0xffffu | TBG_REP_SUSPENDED | TBG_REP_NOT_ON | TBG_REP_UNKNOWN)), "clear of the length and of the guard's bits");
#define TB_CFG_TOKEN_MS 120000u                       /* a token is valid 120 s from its QUERY */
#define TB_CFG_RETRY_TICKS 10u                        /* the controller's 1 s timer retries a load every 10 ticks */
typedef struct { uint8_t op, result; uint32_t sid, seq, a, b, c; const uint8_t *data; size_t length; } TBCfgPacket;

static inline uint32_t tb_cfg_rd32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static inline void tb_cfg_wr32(uint8_t *p, uint32_t v) { for (unsigned i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (i * 8)); }
static inline uint32_t tb_cfg_crc_step(uint32_t v, const uint8_t *p, size_t n)
{
  for (size_t i = 0; i < n; i++) { v ^= p[i]; for (unsigned j = 0; j < 8; j++) v = (v >> 1) ^ (0xedb88320u & -(v & 1u)); }
  return v;
}
static inline uint32_t tb_cfg_crc32(const uint8_t *p, size_t n) { return ~tb_cfg_crc_step(~0u, p, n); }
/* Data only where the family carries it: a CHUNK request, a GET reply. */
static inline bool tb_cfg_data_ok(unsigned op, bool reply) { return reply ? op == TB_OP_GET : op == TB_OP_CHUNK; }
static inline size_t tb_cfg_packet(uint8_t *out, size_t cap, const TBCfgPacket *q, bool reply)
{
  if (!out || !q || q->op >= TB_OPS || q->result >= TB_RESULTS || (!reply && q->result) || !q->seq || q->length > TB_CFG_DATA_MAX ||
      cap < TB_CFG_HEAD + q->length || (q->length && (!q->data || !tb_cfg_data_ok(q->op, reply))))
    return 0;
  memset(out, 0, TB_CFG_HEAD);
  memcpy(out, reply ? "TBR1" : "TBS1", 4);
  out[4] = 1; out[5] = q->op; out[6] = q->result;
  tb_cfg_wr32(out + 8, q->sid); tb_cfg_wr32(out + 12, q->seq); tb_cfg_wr32(out + 16, q->a); tb_cfg_wr32(out + 20, q->b);
  tb_cfg_wr32(out + 24, q->c);
  if (q->length) memcpy(out + TB_CFG_HEAD, q->data, q->length);
  tb_cfg_wr32(out + 28, ~tb_cfg_crc_step(tb_cfg_crc_step(~0u, out, 28), out + TB_CFG_HEAD, q->length));
  return TB_CFG_HEAD + q->length;
}
static inline bool tb_cfg_decode(const uint8_t *p, size_t n, TBCfgPacket *q, bool reply)
{
  if (!p || !q || n < TB_CFG_HEAD || n > TB_CFG_RAW_MAX || memcmp(p, reply ? "TBR1" : "TBS1", 4) || p[4] != 1 || p[5] >= TB_OPS ||
      p[6] >= TB_RESULTS || p[7] || (!reply && p[6]) || !tb_cfg_rd32(p + 12) ||
      (n > TB_CFG_HEAD && !tb_cfg_data_ok(p[5], reply)) ||
      tb_cfg_rd32(p + 28) != ~tb_cfg_crc_step(tb_cfg_crc_step(~0u, p, 28), p + TB_CFG_HEAD, n - TB_CFG_HEAD))
    return false;
  q->op = p[5]; q->result = p[6]; q->sid = tb_cfg_rd32(p + 8); q->seq = tb_cfg_rd32(p + 12); q->a = tb_cfg_rd32(p + 16);
  q->b = tb_cfg_rd32(p + 20); q->c = tb_cfg_rd32(p + 24); q->data = p + TB_CFG_HEAD; q->length = n - TB_CFG_HEAD;
  return true;
}
static inline size_t tb_cfg_wrap(uint8_t *out, size_t cap, const uint8_t *p, size_t n, bool reply)
{
  static const char hex[] = "0123456789abcdef";
  if (!out || !p || n < TB_CFG_HEAD || n > TB_CFG_RAW_MAX) return 0;
  size_t str = 4 + n * 2, head = str < 128 ? 6 : 7;
  if (cap < head + str) return 0;
  const uint8_t prefix[] = {8, 1, 16, 127, 26};
  memcpy(out, prefix, 5);
  size_t at = 5;
  if (str < 128) out[at++] = (uint8_t)str;
  else { out[at++] = (uint8_t)((str & 127) | 128); out[at++] = (uint8_t)(str >> 7); }
  memcpy(out + at, reply ? "TBR:" : "TBS:", 4);
  at += 4;
  for (size_t i = 0; i < n; i++) { out[at++] = (uint8_t)hex[p[i] >> 4]; out[at++] = (uint8_t)hex[p[i] & 15]; }
  return at;
}
static inline size_t tb_cfg_unwrap(const uint8_t *p, size_t n, uint8_t *out, size_t cap, bool reply)
{
  const uint8_t prefix[] = {8, 1, 16, 127, 26};
  if (!p || !out || n < TB_CFG_WIRE_MIN || n > TB_CFG_WIRE_MAX || memcmp(p, prefix, 5)) return 0;
  size_t at = 5, str = p[at++];
  if (str & 128) { if (at >= n || p[at] & 128) return 0; str = (str & 127) | ((size_t)p[at++] << 7); if (str < 128) return 0; }
  if (str != n - at || str < 68 || (str - 4) % 2 || memcmp(p + at, reply ? "TBR:" : "TBS:", 4)) return 0;
  size_t bytes = (str - 4) / 2;
  if (bytes > TB_CFG_RAW_MAX || bytes > cap) return 0;
  at += 4;
  for (size_t i = 0; i < bytes; i++) {
    unsigned v = 0;
    for (unsigned k = 0; k < 2; k++) {
      unsigned c = p[at++], x = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : 16;
      if (x > 15) return 0;
      v = (v << 4) | x;
    }
    out[i] = (uint8_t)v;
  }
  return bytes;
}
/* The test token (TB_CFG_TEST_TOKEN 1): a fixed nonzero function of the client id, so frames written before a run can
 * carry it. firmware/tools/board_record.py computes the same. */
static inline uint32_t tb_cfg_test_token(uint32_t client)
{
  uint32_t t = (client ^ 0x54425331u) * 0x9e3779b1u;
  t ^= t >> 16;
  return t ? t : 1u;
}

/* ---- the file ---- */
enum { TB_FILE_HEAD = 12, TB_FILE_CRC = 4, TB_FILE_MAX = TB_FILE_HEAD + TB_REC_MAX + TB_FILE_CRC, TB_FILE_READ = TB_FILE_MAX + 1 };
enum { TB_FILE_GEN = 4, TB_FILE_LEN = 8, TB_FILE_ZERO = 10 };
/* A file of n bytes that is sound: size, magic, length (0 or 46..1024), the zero field, the CRC-32. */
static inline bool tb_file_sound(const uint8_t *p, size_t n, uint32_t *gen, size_t *len)
{
  if (!p || n < TB_FILE_HEAD + TB_FILE_CRC || n > TB_FILE_MAX || memcmp(p, "TBF1", 4)) return false;
  size_t l = tb_rd16(p + TB_FILE_LEN);
  if ((l && (l < TB_REC_MIN || l > TB_REC_MAX)) || tb_rd16(p + TB_FILE_ZERO) || n != TB_FILE_HEAD + l + TB_FILE_CRC) return false;
  if (tb_cfg_crc32(p, TB_FILE_HEAD + l) != tb_cfg_rd32(p + TB_FILE_HEAD + l)) return false;
  *gen = tb_cfg_rd32(p + TB_FILE_GEN);
  *len = l;
  return true;
}
/* Head and CRC around a record already at f + TB_FILE_HEAD (len bytes; 0: the reset file). Returns the file's size. */
static inline size_t tb_file_seal(uint8_t *f, uint32_t gen, size_t len)
{
  memcpy(f, "TBF1", 4);
  tb_cfg_wr32(f + TB_FILE_GEN, gen);
  f[TB_FILE_LEN] = (uint8_t)len; f[TB_FILE_LEN + 1] = (uint8_t)(len >> 8);
  f[TB_FILE_ZERO] = f[TB_FILE_ZERO + 1] = 0;
  tb_cfg_wr32(f + TB_FILE_HEAD + len, tb_cfg_crc32(f, TB_FILE_HEAD + len));
  return TB_FILE_HEAD + len + TB_FILE_CRC;
}

/* ---- the block ---- */
#define TB_BANK_NONE 0xffu
enum { TB_SS_IDLE, TB_SS_TRANSFER, TB_SS_COMMITTED };
/* The session, 40 bytes: token, client id, issue time, state, total, received, CRC-32, the last chunk's offset and length,
 * the last good COMMIT's sid, seq and generation, and the bank the transfer is staged in. */
typedef struct {
  uint32_t token;               /* 0: none (never issued, or expired) */
  uint32_t client;
  uint32_t issued;              /* stream_tick() of the QUERY that made the token */
  uint32_t crc;                 /* BEGIN's CRC-32 of the whole record */
  uint32_t commit_sid, commit_seq, commit_gen;
  uint16_t total, received;
  uint16_t last_off;
  uint8_t last_len;             /* 0: no chunk accepted yet in this transfer */
  uint8_t state;                /* TB_SS_* */
  uint8_t bank;                 /* the bank the transfer is staged in (never the active one) */
  uint8_t spare[3];
} TBCfgSession;
typedef struct {
  uint8_t slot[2][TB_FILE_MAX]; /* slot i holds bank i, laid out as the file; only a usable bank, a save or a transfer writes
                                 * it. After a load without the check a usable bank is an unchecked one: see hold */
  uint8_t reply[TB_CFG_RAW_MAX + TB_CFG_WIRE_MAX];   /* the reply's packet (240) and its wire form (492) */
  uint8_t active;               /* 0, 1, or TB_BANK_NONE: the built-in default is in use */
  uint8_t newest;               /* the sound bank with the higher file_gen, usable or not; or TB_BANK_NONE */
  uint8_t ready;                /* 0 while a bank is unreadable, or after a save whose disk state is unknown */
  uint8_t loaded;               /* the first load has run */
  uint8_t last_app;             /* the last app the board opened, 0 = none */
  uint8_t retry;                /* the controller timer's ticks since the last retry while not ready */
  uint8_t stored;               /* the newest sound bank holds a layout, not the reset file */
  uint8_t hold;                 /* 0: the stored layout is in use and was checked. 1: it isn't in use. 2: the same, read before
                                 * the boot guard's decision or with the board off. Whoever reads active or a slot to draw it
                                 * must test hold: tb_cfg_record does, and is the only way to the board */
  uint32_t serial;              /* counts every change of the active record; never 0 after the first load */
  uint32_t file_gen;            /* the highest sound file_gen seen */
  TBCfgSession session;
} TBCfgBlock;
_Static_assert(sizeof(TBCfgSession) == 40, "the session is 40 bytes (A7)");
_Static_assert(sizeof(TBCfgBlock) == 2868, "the block: 2 x 1,040 slots, 732 reply bytes, 8 state bytes, serial, file_gen, session (A5)");
_Static_assert(TB_FILE_MAX == 1040 && TB_FILE_READ == 1041, "file 16 + 1,024 bytes; a load reads 1,041");

/* The file layer (the glue's tap_fs_* calls, or the host test's fake). read: bytes read (0..cap), TB_IO_ABSENT when the
 * file does not exist, TB_IO_ERROR on any other open or read error. write: the exact bytes, flushed, fsynced, closed.
 * kill: the file's magic overwritten with zeros and fsynced (true also when there is no file). alloc/release: the
 * 1,041-byte scratch buffer of a load or a save. */
enum { TB_IO_ERROR = -1, TB_IO_ABSENT = -2 };
typedef struct {
  void *ctx;
  int (*read)(void *ctx, unsigned bank, uint8_t *p, size_t cap);
  bool (*write)(void *ctx, unsigned bank, const uint8_t *p, size_t n);
  bool (*kill)(void *ctx, unsigned bank);
  void *(*alloc)(void *ctx, size_t n);
  void (*release)(void *ctx, void *p);
} TBCfgIO;
enum { TB_BANK_ABSENT, TB_BANK_UNREADABLE, TB_BANK_BAD, TB_BANK_SOUND };

static inline void tb_cfg_init(TBCfgBlock *b)
{
  memset(b, 0, sizeof *b);
  b->active = b->newest = TB_BANK_NONE;
}
static inline void tb_cfg_bump(TBCfgBlock *b) { if (!++b->serial) b->serial = 1; }
/* File generations compare wrap-aware (serial-number arithmetic): a is newer than b when it is 1 to 2^31 - 1 ahead. Two
 * banks are always one save apart in normal use, so a bank at 0xffffffff loses to the next save's generation 1 (a save
 * skips 0, which stays "nothing stored"). Only seeded files can be 2^31 apart; then the order is the arithmetic's. */
static inline bool tb_cfg_gen_newer(uint32_t a, uint32_t b) { return (int32_t)(a - b) > 0; }
static inline uint32_t tb_cfg_gen_next(uint32_t g) { return g + 1u ? g + 1u : 1u; }
static inline size_t tb_cfg_slot_len(const TBCfgBlock *b, unsigned bank) { return tb_rd16(b->slot[bank] + TB_FILE_LEN); }
static inline size_t tb_cfg_active_len(const TBCfgBlock *b) { return b->active < 2 ? tb_cfg_slot_len(b, b->active) : 0; }
static inline void tb_cfg_end_transfer(TBCfgBlock *b) { if (b->session.state == TB_SS_TRANSFER) b->session.state = TB_SS_IDLE; }
/* The bank a save writes: never the active one; with none active, not the newest; with neither, bank 0. */
static inline unsigned tb_cfg_save_bank(const TBCfgBlock *b)
{
  if (b->active < 2) return b->active ^ 1u;
  if (b->newest < 2) return b->newest ^ 1u;
  return 0;
}

/* Load both banks. Each bank is read into a scratch buffer and classified; only a usable bank is copied into its slot: a
 * sound one whose record passes tb_record_check or that is the reset file. Without check, any sound bank is usable and no
 * record is looked at: its bytes may be sent to the phone, but not drawn (tb_cfg_open sets hold, tb_cfg_record tests it).
 * active and newest are set after both banks have been read. Any transfer is dropped. The serial goes up on the first load
 * and whenever the active record changes. Returns true when it went up. status (may be NULL) gets each bank's TB_BANK_*
 * class. The firmware loads through tb_cfg_open only. */
static inline bool tb_cfg_load_mode(TBCfgBlock *b, const TBCfgIO *io, bool check, uint8_t status[2])
{
  uint8_t st[2] = {TB_BANK_UNREADABLE, TB_BANK_UNREADABLE}, old = b->active;
  uint32_t gen[2] = {0, 0};
  size_t len[2] = {0, 0};
  bool usable[2] = {false, false}, bytes_changed = false, first = !b->loaded;
  tb_cfg_end_transfer(b);
  uint8_t *scratch = io->alloc(io->ctx, TB_FILE_READ);
  if (!scratch) {
    /* Nothing could be read: not ready (the controller's timer tries again in 10 s). A first load serves the default. */
    b->ready = 0;
    b->retry = 0;
    if (status) status[0] = status[1] = TB_BANK_UNREADABLE;
    if (first) { b->loaded = 1; b->active = b->newest = TB_BANK_NONE; tb_cfg_bump(b); return true; }
    return false;
  }
  for (unsigned i = 0; i < 2; i++) {
    int r = io->read(io->ctx, i, scratch, TB_FILE_READ);
    if (r == TB_IO_ABSENT) { st[i] = TB_BANK_ABSENT; continue; }
    if (r < 0 || r > (int)TB_FILE_READ) {
      /* Unreadable. A reload keeps serving the active bank from its slot ("the getter serves what it has"): it stays a
       * candidate with its slot's generation, so only a newer usable bank read now replaces it. ready stays 0. */
      /* The same when the default is in use because of a reset file in the newest bank
       * (its slot holds the length-0 file, copied at the last load or written by the save), so an older record in the
       * other bank does not become active. A newest bank that was sound but unusable has a stale slot; it is not kept
       * unless that slot happens to hold a reset file, which keeps the default in use, as before. */
      bool keep_reset = old == TB_BANK_NONE && i == b->newest && !memcmp(b->slot[i], "TBF1", 4) && !tb_cfg_slot_len(b, i);
      if (!first && (i == old || keep_reset)) { usable[i] = true; gen[i] = tb_cfg_rd32(b->slot[i] + TB_FILE_GEN); len[i] = tb_cfg_slot_len(b, i); }
      continue;
    }
    if (!tb_file_sound(scratch, (size_t)r, &gen[i], &len[i])) { st[i] = TB_BANK_BAD; continue; }
    st[i] = TB_BANK_SOUND;
    usable[i] = !check || !len[i] || tb_record_check(scratch + TB_FILE_HEAD, len[i], 0, NULL) == TB_CHK_OK;
    if (!usable[i]) continue;
    if (!first && i == old && memcmp(b->slot[i], scratch, (size_t)r)) bytes_changed = true;
    memcpy(b->slot[i], scratch, (size_t)r);
  }
  io->release(io->ctx, scratch);
  unsigned newest = TB_BANK_NONE, active = TB_BANK_NONE;
  for (unsigned i = 0; i < 2; i++) {
    if (st[i] != TB_BANK_SOUND && !usable[i]) continue;   /* usable and not sound: the kept active bank above */
    if (newest == TB_BANK_NONE || tb_cfg_gen_newer(gen[i], gen[newest])) newest = i;
    if (usable[i] && (active == TB_BANK_NONE || tb_cfg_gen_newer(gen[i], gen[active]))) active = i;
  }
  /* file_gen: the newest sound bank's generation (wrap-aware); a first load takes it as it is, a reload never moves back. */
  if (newest != TB_BANK_NONE && (first || tb_cfg_gen_newer(gen[newest], b->file_gen))) b->file_gen = gen[newest];
  if (active != TB_BANK_NONE && !len[active]) active = TB_BANK_NONE;   /* the reset file: the default */
  b->newest = (uint8_t)newest;
  b->active = (uint8_t)active;
  b->stored = newest != TB_BANK_NONE && len[newest] != 0;
  b->ready = st[0] != TB_BANK_UNREADABLE && st[1] != TB_BANK_UNREADABLE;
  b->loaded = 1;
  b->retry = 0;
  if (status) { status[0] = st[0]; status[1] = st[1]; }
  if (first || active != old || bytes_changed) { tb_cfg_bump(b); return true; }
  return false;
}
/* The load with the check, for host tests of the store alone. */
static inline bool tb_cfg_load(TBCfgBlock *b, const TBCfgIO *io, uint8_t status[2]) { return tb_cfg_load_mode(b, io, true, status); }

/* The boot guard as the store sees it. on: the board runs on this start. known: the guard's record is known and may be
 * written. report: tbg_report's bits. layout, put, reset: tb_guard_layout, tb_guard_layout_put and tb_guard_reset. */
typedef struct {
  void *ctx;
  bool on, known;
  uint32_t report;
  unsigned (*layout)(void *ctx);
  bool (*put)(void *ctx, unsigned lay);
  bool (*reset)(void *ctx);
} TBCfgGuard;
/* The one way to load, by what the guard's record says of the stored layout:
 * - USED: load with the check. No layout is stored any more: the record gets NONE.
 * - SUSPENDED (also with the board off, and before the decision): load without the check, and hold it back.
 * - NONE: look without the check. When a layout is stored, the record gets USED first; only then is the layout checked. So a
 *   start that ends in the check or in drawing the layout always counts against it. If the record can't be written, the
 *   layout is held back until the next start.
 * A bank that can't be read changes nothing in the record. What was read without the check is dropped before a load with it,
 * so an unreadable bank can't bring it back. Returns and status as tb_cfg_load_mode. */
static inline bool tb_cfg_open(TBCfgBlock *b, const TBCfgIO *io, const TBCfgGuard *g, uint8_t status[2])
{
  unsigned lay = g->layout(g->ctx);
  if (lay == TBG_LAY_USED && b->hold) b->loaded = 0;
  bool changed = tb_cfg_load_mode(b, io, lay == TBG_LAY_USED, status);
  if (b->ready && lay == TBG_LAY_NONE && b->stored && g->put(g->ctx, TBG_LAY_USED)) {
    lay = TBG_LAY_USED;
    b->loaded = 0;
    changed = tb_cfg_load_mode(b, io, true, status);
  } else if (b->ready && lay == TBG_LAY_USED && !b->stored) {
    (void)g->put(g->ctx, TBG_LAY_NONE);
  }
  b->hold = lay == TBG_LAY_USED ? 0 : g->on ? 1 : 2;
  return changed;
}

/* Save: the record already staged at slot[bank] + TB_FILE_HEAD (len bytes; 0 for the reset file). Writes the file, reads
 * it back and compares every byte. On a failed write or read-back the bank's magic is zeroed; if that fails too, *unknown
 * is set and ready goes to 0 (the next QUERY or the 10 s timer loads again). active and newest move only after a good
 * read-back. Returns TB_R_OK or TB_R_STORAGE. */
static inline unsigned tb_cfg_save(TBCfgBlock *b, const TBCfgIO *io, unsigned bank, size_t len, bool *unknown)
{
  *unknown = false;
  if (bank > 1 || bank == b->active || len > TB_REC_MAX) return TB_R_STORAGE;
  uint32_t gen = tb_cfg_gen_next(b->file_gen);
  uint8_t *f = b->slot[bank];
  size_t n = tb_file_seal(f, gen, len);
  uint8_t *scratch = io->alloc(io->ctx, TB_FILE_READ);
  if (!scratch) return TB_R_STORAGE;   /* nothing was written */
  bool ok = io->write(io->ctx, bank, f, n);
  if (ok) {
    int r = io->read(io->ctx, bank, scratch, TB_FILE_READ);
    ok = r == (int)n && !memcmp(scratch, f, n);
  }
  io->release(io->ctx, scratch);
  if (!ok) {
    if (!io->kill(io->ctx, bank)) { *unknown = true; b->ready = 0; b->retry = 0; }
    return TB_R_STORAGE;
  }
  b->file_gen = gen;
  b->newest = (uint8_t)bank;
  b->active = len ? (uint8_t)bank : TB_BANK_NONE;
  b->stored = len != 0;
  tb_cfg_bump(b);
  return TB_R_OK;
}
/* The token's 120 s: an expired token is dropped and with it a live transfer (the controller's 1 s timer, and every op). */
static inline void tb_cfg_expire(TBCfgBlock *b, uint32_t now)
{
  TBCfgSession *s = &b->session;
  if (s->token && (uint32_t)(now - s->issued) >= TB_CFG_TOKEN_MS) { s->token = 0; tb_cfg_end_transfer(b); }
}

/* One request that passed the codec. env: the time, the token a QUERY issues (nonzero), the gate, the OTA byte and the guard.
 * The reply is built in *a; a GET reply's data points into the active slot. Three replies say more than their result:
 *   QUERY    a the generation, b the stored layout's length (0..15), tbg_report's bits 16 to 18 and TB_CFG_SONG (19), c the cap
 *            (0..15), the record version (16..23) and tbg_report's bits 24 to 31;
 *   BLOCKED  a = 1: the board doesn't run on this start, so no layout is taken (BEGIN and COMMIT: the one stored may be what
 *            switched it off). a = 0: the gate or an update;
 *   STORAGE  b = 0: nothing was stored. 1: not known. 2: the layout file is done and the guard's record is not; a repeat is safe. */
typedef struct { uint32_t now, token; bool gate, ota; const TBCfgGuard *g; } TBCfgEnv;
static inline void tb_cfg_handle(TBCfgBlock *b, const TBCfgPacket *q, const TBCfgEnv *e, const TBCfgIO *io, TBCfgPacket *a)
{
  TBCfgSession *s = &b->session;
  memset(a, 0, sizeof *a);
  a->op = q->op; a->sid = q->sid; a->seq = q->seq;
  tb_cfg_expire(b, e->now);
  if (!e->gate) { a->result = TB_R_BLOCKED; return; }
  if (e->ota && (q->op == TB_OP_BEGIN || q->op == TB_OP_COMMIT || q->op == TB_OP_RESET)) { a->result = TB_R_BLOCKED; return; }
  if (!e->g->on && (q->op == TB_OP_BEGIN || q->op == TB_OP_COMMIT)) { a->result = TB_R_BLOCKED; a->a = 1; return; }
  if (q->op == TB_OP_QUERY) {
    if (q->sid) { a->result = TB_R_INVALID; return; }
    if (!b->ready) (void)tb_cfg_open(b, io, e->g, NULL);   /* QUERY reloads only while not ready */
    if (!b->ready) { a->result = TB_R_STORAGE; return; }
    if (s->state == TB_SS_TRANSFER && s->token && q->c != s->client) { a->result = TB_R_BUSY; return; }
    tb_cfg_end_transfer(b);
    s->token = e->token ? e->token : 1u;
    s->commit_sid = 0;   /* a COMMIT is a repeat only under the token it was sent with */
    s->client = q->c;
    s->issued = e->now;
    a->sid = s->token;
    a->a = b->file_gen;
    a->b = (uint32_t)tb_cfg_active_len(b) | (e->g->report & (TBG_REP_SUSPENDED | TBG_REP_NOT_ON | TBG_REP_UNKNOWN)) | TB_CFG_SONG;
    a->c = TB_CFG_CAP | (uint32_t)TB_REC_VERSION << 16 | (e->g->report & 0xff000000u);
    return;
  }
  if (!s->token || q->sid != s->token) { a->result = TB_R_SESSION; return; }
  switch (q->op) {
    case TB_OP_BEGIN:
      if (!b->ready) { a->result = TB_R_STORAGE; return; }
      if (q->a < TB_REC_MIN || q->a > TB_REC_MAX) { a->result = TB_R_INVALID; return; }
      if (q->c != b->file_gen) { a->result = TB_R_SESSION; return; }
      s->state = TB_SS_TRANSFER;
      s->bank = (uint8_t)tb_cfg_save_bank(b);
      s->total = (uint16_t)q->a;
      s->received = 0;
      s->crc = q->b;
      s->last_off = 0;
      s->last_len = 0;
      a->a = q->a;
      return;
    case TB_OP_CHUNK:
      if (!q->length || q->length > TB_CFG_DATA_MAX) { a->result = TB_R_INVALID; return; }
      if (s->state != TB_SS_TRANSFER || s->bank > 1 || s->bank == b->active) {
        tb_cfg_end_transfer(b);
        a->result = TB_R_ORDER; a->a = 0; return;
      }
      if (s->last_len && q->a == s->last_off && q->length == s->last_len) { a->a = s->received; return; }   /* a repeat */
      if (q->a != s->received || q->length > (size_t)(s->total - s->received)) { a->result = TB_R_ORDER; a->a = s->received; return; }
      memcpy(b->slot[s->bank] + TB_FILE_HEAD + s->received, q->data, q->length);
      s->last_off = s->received;
      s->last_len = (uint8_t)q->length;
      s->received = (uint16_t)(s->received + q->length);
      a->a = s->received;
      return;
    case TB_OP_COMMIT: {
      /* A repeat of the last good COMMIT (same sid and seq) gets its answer again, in any state: a late copy arriving after
       * the next BEGIN must not end that transfer. Tokens are never 0, so commit_sid 0 means none (none yet, or cleared by a
       * QUERY or a RESET: seq is unique within one token only). */
      if (s->commit_sid && q->sid == s->commit_sid && q->seq == s->commit_seq) { a->a = s->commit_gen; return; }
      if (!b->ready) { tb_cfg_end_transfer(b); a->result = TB_R_STORAGE; return; }
      if (s->state != TB_SS_TRANSFER || s->bank > 1 || s->bank == b->active || s->bank != tb_cfg_save_bank(b)) {
        tb_cfg_end_transfer(b);
        a->result = TB_R_ORDER; return;
      }
      const uint8_t *rec = b->slot[s->bank] + TB_FILE_HEAD;
      s->state = TB_SS_IDLE;   /* on any failure below the transfer is over */
      if (s->received != s->total || q->a != s->total || q->b != s->crc || tb_cfg_crc32(rec, s->total) != s->crc) {
        a->result = TB_R_CRC; return;
      }
      size_t off = 0;
      unsigned code = tb_record_check(rec, s->total, 0, &off);
      if (code) { a->result = TB_R_RECORD; a->a = code; a->b = (uint32_t)off; return; }
      bool unknown = false, unchecked = b->hold != 0;
      if (tb_cfg_save(b, io, s->bank, s->total, &unknown) != TB_R_OK) { a->result = TB_R_STORAGE; a->b = unknown ? 1u : 0u; return; }
      /* The order, here and in RESET: the layout file first, the guard's record second. If the power goes between the two, a
       * layout that was set aside stays set aside, and the phone, which got no answer, asks and sends again. The other way round
       * the layout that was set aside would be in use again. */
      if (!e->g->put(e->g->ctx, TBG_LAY_USED)) {   /* stored, but not in use on this start; commit_sid isn't set, so a repeat isn't answered as good */
        b->hold = 1;
        a->result = TB_R_STORAGE; a->a = b->file_gen; a->b = 2;
        return;
      }
      b->hold = 0;
      /* Last: what the other bank holds was not checked on this start and may be the layout that was set aside. A load with the
       * check would check it again as the older record, so its magic is zeroed. If that fails, the guard still counts. */
      if (unchecked) (void)io->kill(io->ctx, s->bank ^ 1u);
      s->state = TB_SS_COMMITTED;
      s->commit_sid = q->sid;
      s->commit_seq = q->seq;
      s->commit_gen = b->file_gen;
      a->a = b->file_gen;
      return;
    }
    case TB_OP_ABORT:
      tb_cfg_end_transfer(b);
      return;
    case TB_OP_GET: {
      size_t len = tb_cfg_active_len(b);
      if (q->a > len) { a->result = TB_R_INVALID; return; }
      size_t k = len - q->a;
      if (k > TB_CFG_DATA_MAX) k = TB_CFG_DATA_MAX;
      a->b = (uint32_t)len;
      if (k) { a->data = b->slot[b->active] + TB_FILE_HEAD + q->a; a->length = k; }
      return;
    }
    case TB_OP_RESET: {
      if (!b->ready || !e->g->known) { a->result = TB_R_STORAGE; return; }   /* without the guard's record nothing is written */
      if (q->c != b->file_gen) { a->result = TB_R_SESSION; return; }
      tb_cfg_end_transfer(b);
      if (s->state == TB_SS_COMMITTED) s->state = TB_SS_IDLE;
      bool unknown = false, unchecked = b->hold != 0;
      unsigned bank = tb_cfg_save_bank(b);
      if (tb_cfg_save(b, io, bank, 0, &unknown) != TB_R_OK) { a->result = TB_R_STORAGE; a->b = unknown ? 1u : 0u; return; }
      s->commit_sid = 0;   /* A late copy of a COMMIT from before the RESET is no longer a repeat */
      a->a = b->file_gen;
      if (!e->g->reset(e->g->ctx)) { a->result = TB_R_STORAGE; a->b = 2; return; }   /* the order: see COMMIT */
      if (unchecked) (void)io->kill(io->ctx, bank ^ 1u);
      return;
    }
    default:
      a->result = TB_R_INVALID;
      return;
  }
}
/* The getter's rule: the active slot's record with the block's serial; with the block loaded and none active, the
 * default with the block's serial; with no block, a block not loaded yet or a layout held back (hold), the default with serial
 * 0. So reading a layout that isn't in use changes nothing on the board, and putting it into use always does: a loaded
 * block's serial is never 0. Never NULL. */
static inline const uint8_t *tb_cfg_record(const TBCfgBlock *b, size_t *len, uint32_t *serial, const uint8_t *def, size_t def_len)
{
  bool use = b && b->loaded && !b->hold;
  if (use && b->active < 2) {
    *len = tb_cfg_slot_len(b, b->active);
    *serial = b->serial;
    return b->slot[b->active] + TB_FILE_HEAD;
  }
  *len = def_len;
  *serial = use ? b->serial : 0u;
  return def;
}
#endif
