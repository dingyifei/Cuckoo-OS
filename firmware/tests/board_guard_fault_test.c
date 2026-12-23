/* Host test of the TMG23 boot guard (src/board-emu-v2/tb_guard.h) under injected storage faults.
 * The I/O is two in-memory banks; a write can be refused, garbled (reported written, read
 * back bad), or cut by a power loss in two models: littlefs-atomic (the old content kept) and truncating (a prefix
 * written); or the power goes just after it is stored. A read can fail once. The I/O records every write that landed intact
 * (a verified store).
 * Checked after every boot and every clear:
 * - the bank tbg_load chooses is the newest verified store or exactly one verified store older (or no bank is good, which
 *   tbg_boot takes as count K-1);
 * - an ON boot's mark is never below the true count (boots that ran the board since the last stored clear, plus one). A
 *   built-in start and a probation have one try, so they count as TBG_K whatever ran before, and so does the start after a
 *   RESET with the board off;
 * - a record that is off after crashes never has the stored layout in use.
 * Run on explicit sequences (a, b, c) and on every sequence of 2 boots (3 with --full) with any one fault per write, then
 * two plain crash boots, from every start state (d). The one case that can lower the count is reported, not hidden: a
 * non-atomic loss or a garbled write on the UNREADABLE repair write, which can hit the newest bank. It is counted and must be
 * at most one low.
 * (e) adds the third write of a boot, from the phone (a layout stored, a RESET) or from a load that finds no layout stored,
 * before or after the clear, and goes through every state reached with one failed read and one faulty write per boot at most.
 * There too: a layout that was set aside is not in use again until the phone sends one or resets, and from every state at
 * most 4 boots that crash run the board before it stays off. */
#include <stdio.h>
#include <stdlib.h>
#include "board-emu-v2/tb_guard.h"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); failures++; } } while (0)

enum { W_NONE = 0, W_REFUSE, W_GARBLE, W_LOSS_ATOMIC, W_LOSS_TORN, W_LOSS_AFTER, W_KINDS };
static const char *wname[W_KINDS] = {"none", "refused", "garbled", "power loss (atomic)", "power loss (torn)", "power loss (just after)"};
typedef struct {
  uint8_t data[2][64];
  int len[2];
  bool fail_once[2];
  unsigned wfault;           /* the fault for the write of the part under way: the decision, the phone's or the clear */
  unsigned wn;               /* writes so far in that part */
  bool lost;                 /* a power loss happened: the boot ends */
  uint8_t h[2][TBG_BYTES];   /* the last two verified stores: h[nh % 2] is the oldest of them */
  unsigned nh;               /* verified stores so far */
  unsigned writes;
} Fake;
static int fake_read(void *ctx, unsigned b, uint8_t *p, size_t cap) {
  Fake *f = ctx;
  if (f->fail_once[b]) { f->fail_once[b] = false; return -1; }
  if (f->len[b] < 0) return 0;
  if (!f->len[b]) { p[0] = 0; return 1; }
  size_t n = (size_t)f->len[b] < cap ? (size_t)f->len[b] : cap;
  memcpy(p, f->data[b], n);
  return (int)n;
}
static bool fake_write(void *ctx, unsigned b, const uint8_t *p, size_t n) {
  Fake *f = ctx;
  f->writes++;
  unsigned k = f->wfault;
  CHECK(++f->wn == 1);         /* each part of a boot writes once at most */
  if (f->lost) return false;   /* the boot already ended; nothing reaches storage */
  switch (k) {
  case W_REFUSE: return false;
  case W_LOSS_ATOMIC: f->lost = true; return false;
  case W_LOSS_TORN: f->lost = true; memcpy(f->data[b], p, 10); f->len[b] = 10; return false;
  case W_GARBLE: memcpy(f->data[b], p, n); f->data[b][n - 1] ^= 0x5a; f->len[b] = (int)n; return true;
  default: break;
  }
  memcpy(f->data[b], p, n);
  f->len[b] = (int)n;
  /* A store with the newest store's generation replaces it: the UNREADABLE repair, which rewrites the newest bank's
   * generation slot with a trip derived from the record before it. */
  if (n == TBG_BYTES) {
    if (f->nh && tbg_get32(f->h[(f->nh - 1) % 2] + 12) == tbg_get32(p + 12)) memcpy(f->h[(f->nh - 1) % 2], p, n);
    else { memcpy(f->h[f->nh % 2], p, n); f->nh++; }
  }
  f->lost = k == W_LOSS_AFTER;
  return !f->lost;
}
static TBGIO io_of(Fake *f) { TBGIO io = {f, fake_read, fake_write}; return io; }
static void part(Fake *f, unsigned fault) { f->wn = 0; f->wfault = fault; }
static void fake_init(Fake *f) { memset(f, 0, sizeof *f); f->len[0] = f->len[1] = -1; }

static const uint8_t ID_A[TBG_ID_BYTES] = {1, 2, 3, 4, 5, 6, 7};
static const uint8_t ID_B[TBG_ID_BYTES] = {9, 9, 9, 9, 9, 9, 9};
#define N 900000u
#define L 180000u

/* The bank tbg_load chooses, read with no fault: it must be the newest verified store or the one before it. */
static int chosen_age(Fake *f) {
  Fake c = *f;
  c.fail_once[0] = c.fail_once[1] = false;
  TBGIO io = io_of(&c);
  TBGRecord r;
  TBGStored s;
  unsigned l = tbg_load(&io, &r, &s);
  if (l == TBG_LOAD_NONE) return f->nh == 0 ? 0 : -1;
  if (l == TBG_LOAD_DAMAGED) return 2;   /* no good bank: tbg_boot takes count K-1, the conservative case */
  if (l != TBG_LOAD_GOOD) return -1;
  uint8_t raw[TBG_BYTES];
  tbg_encode(raw, &r, s.generation);
  for (unsigned a = 0; a < 2 && a < f->nh; a++)
    if (!memcmp(f->h[(f->nh - 1 - a) % 2], raw, TBG_BYTES)) return (int)a;
  return -1;
}

typedef struct {
  unsigned t;             /* true count: boots that ran the board since the last stored clear */
  const uint8_t *id;
  unsigned lossy;         /* torn or garbled UNREADABLE repair writes in this sequence */
  unsigned low1, low2;    /* ON boots whose mark was one, or two or more, below the true count + 1 */
  unsigned deficit;       /* the largest such shortfall */
  unsigned on;
  bool aside;             /* the layout was set aside, and the phone has stored nothing since */
  unsigned back;          /* ON boots with the layout in use all the same */
} Shadow;
/* The third write of a boot: the phone stored a layout (COMMIT) or the reset file (RESET), or a load found no layout stored
 * though the record has one in use. */
enum { P_NONE = 0, P_COMMIT, P_RESET, P_GONE, P_KINDS };
static void phone(Fake *f, Shadow *sh, const TBGIO *io, unsigned what, unsigned d, TBGRecord *r, TBGStored *s) {
  unsigned stores = f->nh;
  if (what == P_COMMIT) (void)tbg_layout_put(io, d, r, s, TBG_LAY_USED);
  if (what == P_GONE && r->layout == TBG_LAY_USED) (void)tbg_layout_put(io, d, r, s, TBG_LAY_NONE);
  if (what == P_RESET) (void)tbg_reset(io, d, r, s);
  if (f->nh == stores) return;                                             /* nothing reached the storage */
  if (what != P_GONE) sh->aside = false;
  if (what == P_RESET && !tbg_on(d)) sh->t = TBG_K - 1;                    /* the next boot is the one try */
}
/* One boot. rf: a bank to fail once at the boot's load (0, 1, or -1 newest, -2 older, 2 none). w1, wp, w2: faults for the
 * decision's write (the mark, the trip or the repair), the phone's and the clear's. how: the boot crashes, or stays up N with
 * the link and the phone's write comes before the clear, or after it. */
enum { CRASH = 0, CLEAN, CLEAN_LATE };
static unsigned run_phone_boot(Fake *f, Shadow *sh, int rf, unsigned w1, unsigned what, unsigned wp, unsigned how, unsigned w2) {
  if (rf == -1 || rf == -2) {
    Fake c = *f; TBGIO io = io_of(&c); TBGRecord r; TBGStored s;
    if (tbg_load(&io, &r, &s) == TBG_LOAD_GOOD) rf = (int)(rf == -1 ? s.bank : s.bank ^ 1u); else rf = 2;
  }
  if (rf == 0 || rf == 1) f->fail_once[rf] = true;
  f->lost = false; part(f, w1);
  TBGIO io = io_of(f);
  TBGRecord r;
  TBGStored s;
  unsigned load;
  unsigned d = tbg_boot(&io, true, sh->id, &r, &s, &load);
  f->fail_once[0] = f->fail_once[1] = false;   /* a one-off read failure */
  if (load == TBG_LOAD_UNREADABLE && (w1 == W_LOSS_TORN || w1 == W_GARBLE)) sh->lossy++;
  CHECK(chosen_age(f) >= 0 && (!tbg_on(d) || chosen_age(f) == 0));   /* a board-on boot has its mark in the newest bank */
  if (d == TBG_ON) {
    sh->on++;
    if (r.count < sh->t + 1u) {
      unsigned dd = sh->t + 1u - r.count;
      if (dd == 1) sh->low1++; else sh->low2++;
      if (dd > sh->deficit) sh->deficit = dd;
    }
  }
  if (d == TBG_ON_PROBATION || d == TBG_ON_BUILTIN) { CHECK(r.count == TBG_K); sh->t = TBG_K - 1; sh->on++; }
  if (tbg_on(d)) { sh->t++; if (sh->aside && r.layout == TBG_LAY_USED) sh->back++; }
  if (d == TBG_ON_BUILTIN) { CHECK(r.layout == TBG_LAY_SUSPENDED); if (sh->aside) sh->back++; sh->aside = true; }
  for (unsigned p = 0; p < 2 && !f->lost; p++) {
    if (p == (how == CLEAN_LATE)) { part(f, wp); phone(f, sh, &io, what, d, &r, &s); }
    else if (how != CRASH) {
      unsigned stores = f->nh;
      part(f, w2);
      (void)tbg_clear(&io, d, &r, &s, N, L, N, L);
      if (tbg_on(d) && f->nh != stores) sh->t = 0;   /* the clear is stored, also when the power goes just after it */
    }
    CHECK(chosen_age(f) >= 0);
  }
  {
    Fake c = *f; TBGIO cio = io_of(&c); TBGStored cs;
    if (tbg_load(&cio, &r, &cs) == TBG_LOAD_GOOD && !memcmp(r.id, sh->id, TBG_ID_BYTES)) CHECK(r.off != TBG_OFF_CRASH || r.layout != TBG_LAY_USED);
  }
  return d;
}
static unsigned run_boot(Fake *f, Shadow *sh, int rf, unsigned w1, unsigned w2, bool clean) {
  return run_phone_boot(f, sh, rf, w1, P_NONE, W_NONE, clean ? CLEAN : CRASH, w2);
}

/* (a) the mark write refused on several boots in a row; (b) written but read back bad. */
static void test_mark_write_fails(void) {
  for (unsigned kind = W_REFUSE; kind <= W_GARBLE; kind++) {
    Fake f; fake_init(&f);
    Shadow sh = {.id = ID_A};
    (void)run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
    (void)run_boot(&f, &sh, 2, W_NONE, W_NONE, false);   /* true count 2 */
    uint8_t newest[64]; unsigned nb;
    { TBGIO io = io_of(&f); TBGRecord r; TBGStored s; CHECK(tbg_load(&io, &r, &s) == TBG_LOAD_GOOD); nb = s.bank; memcpy(newest, f.data[nb], 64); }
    for (int i = 0; i < 4; i++) {
      CHECK(run_boot(&f, &sh, 2, kind, W_NONE, false) == TBG_OFF_WRITE);
      CHECK(!memcmp(f.data[nb], newest, 64));   /* the newest bank is untouched */
    }
    TBGRecord r; TBGStored s; unsigned load; TBGIO io = io_of(&f);
    part(&f, W_NONE); f.lost = false;
    CHECK(tbg_boot(&io, true, ID_A, &r, &s, &load) == TBG_ON && r.count == 3 && sh.low1 + sh.low2 == 0);
    printf("  (%s) mark write %s on 4 boots: each OFF_WRITE, newest bank untouched, then ON with mark 3 (true count 2)\n",
           kind == W_REFUSE ? "a" : "b", wname[kind]);
  }
}
/* (c) a power loss during the write, both models, on the normal path and on the UNREADABLE repair write. */
static void test_power_loss(void) {
  for (unsigned kind = W_LOSS_ATOMIC; kind <= W_LOSS_TORN; kind++) {
    /* normal path: the mark write to the older bank */
    Fake f; fake_init(&f);
    Shadow sh = {.id = ID_A};
    (void)run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
    (void)run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
    unsigned d = run_boot(&f, &sh, 2, kind, W_NONE, false);
    unsigned d2 = run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
    TBGRecord r; { TBGIO io = io_of(&f); TBGStored s; (void)tbg_load(&io, &r, &s); }
    CHECK(d == TBG_OFF_WRITE && d2 == TBG_ON && r.count == 3 && sh.low1 + sh.low2 == 0);
    printf("  (c) normal path, %s on the mark write: %s, next boot %s with mark %u (true count 2)\n", wname[kind], tbg_name(d), tbg_name(d2), r.count);
    /* the clear write */
    fake_init(&f); sh = (Shadow){.id = ID_A};
    (void)run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
    d = run_boot(&f, &sh, 2, W_NONE, kind, true);
    d2 = run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
    { TBGIO io = io_of(&f); TBGStored s; (void)tbg_load(&io, &r, &s); }
    CHECK(d == TBG_ON && d2 == TBG_ON && r.count == 3 && sh.low1 + sh.low2 == 0);
    printf("  (c) normal path, %s on the clear write: next boot %s with mark %u (true count 2)\n", wname[kind], tbg_name(d2), r.count);
    /* the repair write: two strikes stored (counts 1, 2), the newest bank (count 2) unreadable once, the repair write to it
     * cut by the power loss. */
    fake_init(&f); sh = (Shadow){.id = ID_A};
    (void)run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
    (void)run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
    d = run_boot(&f, &sh, -1, kind, W_NONE, false);
    d2 = run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
    { TBGIO io = io_of(&f); TBGStored s; (void)tbg_load(&io, &r, &s); }
    CHECK(d == TBG_OFF_READ && d2 == TBG_ON);
    if (kind == W_LOSS_ATOMIC) CHECK(r.count == 3 && sh.low1 + sh.low2 == 0);
    else CHECK(r.count == 2 && sh.low1 == 1 && sh.low2 == 0);   /* reported: one low */
    printf("  (c) repair write, %s, newest bank unreadable once: %s, next boot %s with mark %u (true count 2)%s\n", wname[kind],
           tbg_name(d), tbg_name(d2), r.count, r.count < 3 ? "  <- ONE LOW: the torn repair write destroyed the newest bank" : "");
  }
}

/* (d) every sequence of 2 boots (3 with --full) from each start state, every fault on each write. */
typedef struct { const char *name, *script; const uint8_t *id0; } Start;
/* script: x crash boot, c clean boot, o older bank unreadable once (crash), n newest unreadable once (crash), l crash boot on
 * which the phone stores a layout, r one on which it resets */
static void script_run(Fake *f, Shadow *sh, const char *p) {
  for (; *p; p++) {
    int rf = *p == 'o' ? -2 : *p == 'n' ? -1 : 2;
    (void)run_phone_boot(f, sh, rf, W_NONE, *p == 'l' ? P_COMMIT : *p == 'r' ? P_RESET : P_NONE, W_NONE, *p == 'c' ? CLEAN : CRASH, W_NONE);
  }
}
static const Start starts[] = {
  {"no record", "", ID_A},
  {"count 1", "x", ID_A},
  {"count 2", "xx", ID_A},
  {"count K (on)", "xxx", ID_A},
  {"crash trip", "xxxx", ID_A},
  {"crash trip, clean_off 1", "xxxxc", ID_A},
  {"crash trip, clean_off 2", "xxxxcc", ID_A},
  {"crash trip, probation due", "xxxxccc", ID_A},
  {"probation mark (crashed)", "xxxxcccx", ID_A},
  {"after a clean probation", "xxxxcccc", ID_A},
  {"second crash trip due", "xxxxcccxxccc", ID_A},
  {"retries used up", "xxxxcccxxcccxx", ID_A},
  {"retries used up, due", "xxxxcccxxcccxxccc", ID_A},
  {"after a clear", "c", ID_A},
  {"error trip", "co", ID_A},
  {"error trip, clean_off 2", "cocc", ID_A},
  {"error trip, due", "coccc", ID_A},
  {"another build, count 2", "xx", ID_B},
  {"another build, crash trip", "xxxx", ID_B},
  {"layout, count 0", "lc", ID_A},
  {"layout, count 1", "l", ID_A},
  {"layout, count K (on)", "lxx", ID_A},
  {"layout set aside", "lxxx", ID_A},
  {"layout set aside, count 0", "lxxc", ID_A},
  {"layout set aside, count K (on)", "lxxcxxx", ID_A},
  {"layout set aside and tripped", "lxxxx", ID_A},
  {"layout set aside, probation due", "lxxxxccc", ID_A},
  {"layout, error trip", "lco", ID_A},
  {"layout, error trip, due", "lcoccc", ID_A},
  {"layout sent again", "lxxl", ID_A},
  {"reset after a trip", "xxxxr", ID_A},
  {"another build, layout, count K", "lxx", ID_B},
};
static void test_explore(int steps) {
  const int rfs[3] = {2, -1, -2};
  unsigned seqs = 0, boots = 0, lossy[3] = {0}, lossy_low[3] = {0}, other_low = 0, over = 0;
  for (size_t si = 0; si < sizeof starts / sizeof *starts; si++) {
    Fake base; fake_init(&base);
    Shadow bsh = {.id = starts[si].id0};
    script_run(&base, &bsh, starts[si].script);
    if (starts[si].id0 != ID_A) { bsh.id = ID_A; bsh.t = 0; bsh.aside = false; }
    CHECK(bsh.low1 + bsh.low2 == 0);
    /* one step: read fault (3) x write 1 fault (6) x {crash, clean with write 2 fault (6)} = 126 options */
    enum { OPT = 3 * W_KINDS * (1 + W_KINDS) };
    unsigned total = 1;
    for (int i = 0; i < steps; i++) total *= OPT;
    for (unsigned a = 0; a < total; a++) {
      Fake f = base;
      Shadow sh = bsh;
      sh.low1 = sh.low2 = sh.deficit = sh.lossy = 0;
      unsigned code = a;
      for (int step = 0; step < steps; step++) {
        unsigned o = code % OPT; code /= OPT;
        int rf = rfs[o % 3]; o /= 3;
        unsigned w1 = o % W_KINDS; o /= W_KINDS;
        bool clean = o > 0;
        unsigned w2 = clean ? o - 1 : W_NONE;
        (void)run_boot(&f, &sh, rf, w1, w2, clean);
        boots++;
      }
      /* then two plain crash boots, to see the count the faults left */
      (void)run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
      (void)run_boot(&f, &sh, 2, W_NONE, W_NONE, false);
      seqs++;
      unsigned n = sh.lossy > 2 ? 2 : sh.lossy;
      lossy[n]++;
      if (sh.deficit) lossy_low[n]++;
      if (sh.deficit > sh.lossy) {   /* lower than one per lossy repair write: a real failure */
        if (!sh.lossy) other_low++; else over++;
        if (other_low + over < 6) printf("  unexpected low count %u (lossy repair writes %u) from start '%s', sequence %u\n", sh.deficit, sh.lossy, starts[si].name, a);
      }
    }
  }
  CHECK(other_low == 0 && over == 0);
  printf("  (d) %d steps: %u sequences (%u boots with faults) from %zu start states. The chosen bank: always the newest verified store,\n"
         "      or one older, or none good (K-1). Marks below the true count: in %u of %u sequences with no torn or garbled\n"
         "      UNREADABLE repair write; in %u of %u with one such write, never more than one low; in %u of %u with two,\n"
         "      never more than two low. Lower than one per such write: %u.\n",
         steps, seqs, boots, sizeof starts / sizeof *starts, lossy_low[0], lossy[0], lossy_low[1], lossy[1], lossy_low[2], lossy[2], over);
}

/* (e) every state reached from the start states with the phone's writes. */
typedef struct { Fake f; Shadow sh; } Node;
#define NODES 16384u
/* What tells two states apart: each bank (missing, bad or its record, and which verified store it is), which one is newer,
 * the true count and whether the layout was set aside. */
static uint64_t node_key(const Node *n) {
  uint64_t k = 0; uint32_t g[2] = {0, 0};
  for (unsigned b = 0; b < 2; b++) {
    TBGRecord r; unsigned v = 1;
    if (n->f.len[b] < 0) v = 2;
    else if (tbg_decode(n->f.data[b], n->f.len[b], &r, &g[b])) {
      unsigned age = 2;
      for (unsigned a = 0; a < 2 && a < n->f.nh; a++) if (!memcmp(n->f.h[(n->f.nh - 1 - a) % 2], n->f.data[b], TBG_BYTES)) age = a;
      v = 4u | age << 4 | (unsigned)r.count << 6 | (unsigned)r.off << 8 | (unsigned)r.clean_off << 10 | (unsigned)r.retries << 12 |
          (memcmp(r.id, ID_A, TBG_ID_BYTES) ? 3u : (unsigned)r.layout) << 14;
    } else g[b] = 0;
    k = k << 16 | v;
  }
  CHECK(n->sh.t < 256);
  return k << 16 | (uint64_t)n->sh.t << 8 | (n->sh.aside ? 4u : 0u) | (g[0] && g[1] ? 1u + (g[0] - g[1] < 0x80000000u) : 0u);
}
static Node nodes[NODES];
static unsigned node_n;
static void node_add(const Node *n) {
  static uint64_t seen[NODES * 4];
  uint64_t key = node_key(n);
  unsigned h = (unsigned)(key * 0x9e3779b97f4a7c15u >> 48);
  while (seen[h] && seen[h] != key) h = (h + 1) % (NODES * 4);
  if (seen[h] || node_n == NODES) return;
  seen[h] = key; nodes[node_n++] = *n;
}
static void test_phone(void) {
  const int rfs[3] = {2, -1, -2};
  unsigned boots = 0, low = 0, back = 0, most = 0, builtin = 0;
  for (size_t si = 0; si < sizeof starts / sizeof *starts; si++) {
    Node n; memset(&n, 0, sizeof n); fake_init(&n.f); n.sh.id = starts[si].id0;
    script_run(&n.f, &n.sh, starts[si].script);
    if (starts[si].id0 != ID_A) { n.sh.id = ID_A; n.sh.t = 0; n.sh.aside = false; }
    node_add(&n);
  }
  for (unsigned i = 0; i < node_n; i++) {
    for (unsigned rf = 0; rf < 3; rf++) for (unsigned what = 0; what < P_KINDS; what++) for (unsigned how = CRASH; how <= CLEAN_LATE; how++)
      for (unsigned part_n = 0; part_n < 3; part_n++) for (unsigned w = part_n ? W_REFUSE : W_NONE; w < W_KINDS; w++) {
        if ((what == P_NONE && (how == CLEAN_LATE || part_n == 1)) || (how == CRASH && part_n == 2)) continue;
        Node n = nodes[i];
        n.sh.low1 = n.sh.low2 = n.sh.deficit = 0;
        builtin += run_phone_boot(&n.f, &n.sh, rfs[rf], part_n == 0 ? w : W_NONE, what, part_n == 1 ? w : W_NONE, how, part_n == 2 ? w : W_NONE) == TBG_ON_BUILTIN;
        boots++;
        if (n.sh.lossy) continue;   /* a torn or garbled repair write: (d) has those */
        low += n.sh.low1 + n.sh.low2; back += n.sh.back;
        node_add(&n);
      }
    Node n = nodes[i];              /* and from here every boot crashes */
    n.sh.on = 0;
    unsigned d = TBG_ON;
    for (unsigned k = 0; k < 6; k++) d = run_boot(&n.f, &n.sh, 2, W_NONE, W_NONE, false);
    if (n.sh.on > most) most = n.sh.on;
    CHECK(n.sh.on <= TBG_K + 1 && !tbg_on(d));
  }
  CHECK(node_n < NODES && node_n > 2000 && builtin && !low && !back && most == TBG_K + 1);
  printf("  (e) with the phone's writes: %u boots over %u states. Marks below the true count: %u. Boots with a layout in use that\n"
         "      was set aside: %u. Board-on boots in a row that crash, from any state: at most %u.\n", boots, node_n, low, back, most);
}

int main(int argc, char **argv) {
  test_mark_write_fails();
  test_power_loss();
  test_explore(argc > 1 && !strcmp(argv[1], "--full") ? 3 : 2);   /* --full: 3 steps, more than 9 minutes at -O2 (not in the gate) */
  test_phone();
  if (failures) { printf("%d failures\n", failures); return 1; }
  printf("PASS board_guard_fault_test\n");
  return 0;
}
