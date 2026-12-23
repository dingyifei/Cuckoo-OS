/* The store and the boot guard's record, part of board_v2_cfg_test.c: which loads check a record, what the guard's record gets,
 * and what the getter gives while a layout is held back. The guard's side is the real code of tb_guard.h (tbg_boot,
 * tbg_layout_put, tbg_reset, tbg_report) on two banks in memory. */

/* ---- the guard's two banks ---- */
typedef struct {
  uint8_t data[2][TBG_BYTES];
  int len[2];                   /* 0: absent */
  bool refuse;                  /* every write fails */
  unsigned writes;
} GuardFake;
static GuardFake gk;
static struct { bool decided; unsigned d; TBGRecord rec; TBGStored st; } gs;   /* the start's own copy, as tb_guard.c keeps it */
static const uint8_t guard_id[TBG_ID_BYTES] = {1, 2, 3, 4, 5, 6, 7};
static int gk_read(void *ctx, unsigned bank, uint8_t *p, size_t cap)
{
  (void)ctx; (void)cap;
  memcpy(p, gk.data[bank], (size_t)gk.len[bank]);
  return gk.len[bank];
}
static bool gk_write(void *ctx, unsigned bank, const uint8_t *p, size_t n)
{
  (void)ctx;
  gk.writes++;
  if (gk.refuse) return false;
  memcpy(gk.data[bank], p, n);
  gk.len[bank] = (int)n;
  return true;
}
static const TBGIO gio = {NULL, gk_read, gk_write};
static unsigned gs_layout(void *ctx) { (void)ctx; return gs.decided && tbg_on(gs.d) ? gs.rec.layout : TBG_LAY_SUSPENDED; }
static bool gs_put(void *ctx, unsigned lay) { (void)ctx; return gs.decided && tbg_layout_put(&gio, gs.d, &gs.rec, &gs.st, lay); }
static bool gs_reset(void *ctx) { (void)ctx; return gs.decided && tbg_reset(&gio, gs.d, &gs.rec, &gs.st); }
/* As board_guard() in remote_native.c: made new for each use. */
static const TBCfgGuard *real_guard(void)
{
  static TBCfgGuard g;
  uint32_t r = gs.decided ? tbg_report(gs.d, &gs.rec) : TBG_REP_NOT_ON | TBG_REP_UNKNOWN;
  g = (TBCfgGuard){NULL, !(r & TBG_REP_NOT_ON), !(r & TBG_REP_UNKNOWN), r, gs_layout, gs_put, gs_reset};
  return &g;
}
/* What the newest good bank holds: what the next start will read. */
static unsigned guard_on_disk(TBGRecord *r) { TBGStored s; return tbg_load(&gio, r, &s); }
static void guard_seed(unsigned count, unsigned off, unsigned clean_off, unsigned retries, unsigned layout)
{
  TBGRecord r = {{0}, (uint8_t)layout, (uint8_t)count, (uint8_t)off, (uint8_t)clean_off, (uint8_t)retries};
  memcpy(r.id, guard_id, sizeof r.id);
  memset(&gk, 0, sizeof gk);
  tbg_encode(gk.data[0], &r, 7);
  gk.len[0] = TBG_BYTES;
}
/* A start: the memory is gone, the files stay. */
static void start_undecided(void)
{
  if (blk) free(blk);
  blk = malloc(sizeof *blk);
  tb_cfg_init(blk);
  memset(&gs, 0, sizeof gs);
}
static unsigned decide(void)
{
  unsigned load;
  gs.d = tbg_boot(&gio, true, guard_id, &gs.rec, &gs.st, &load);
  gs.decided = true;
  gk.writes = 0;
  return gs.d;
}
static bool open_store(uint8_t st[2]) { return tb_cfg_open(blk, &io, real_guard(), st); }
/* The getter gives the built-in layout with serial 0: to the board, nothing has happened. */
static bool held_back(void) { size_t n; uint32_t s = 99; const uint8_t *p = getter(&n, &s); size_t dn; return p == tb_strip_default(&dn) && s == 0; }
/* While the store loads, a record is checked only when the stored guard record says that the layout is in use. */
static void check_only_used(void)
{
  TBGRecord r;
  CHECK(gs.decided && tbg_on(gs.d) && gs.rec.layout == TBG_LAY_USED);
  CHECK(guard_on_disk(&r) == TBG_LOAD_GOOD && r.layout == TBG_LAY_USED);
}

/* ---- each state of the guard's record against each state of the files, two loads in a row ---- */
enum { F_NONE, F_LAYOUT, F_RESET, F_REFUSED, F_TORN, F_UNREADABLE, F_HALF, F_TWO, F_KINDS };   /* F_HALF: a layout in one bank, the other unreadable */
static void put_files(unsigned kind, const Rec *a, const Rec *b, const Rec *bad)
{
  fake_reset();
  if (kind == F_LAYOUT || kind == F_TORN || kind == F_UNREADABLE || kind == F_HALF) seed_bank(0, a->b, a->n, 5);
  if (kind == F_TORN) fk.len[0] = 200;
  if (kind == F_UNREADABLE) fk.unreadable[0] = true;
  if (kind == F_HALF) fk.unreadable[1] = true;
  if (kind == F_RESET) { seed_bank(0, a->b, a->n, 5); seed_bank(1, NULL, 0, 6); }
  if (kind == F_REFUSED) seed_bank(0, bad->b, bad->n, 5);
  if (kind == F_TWO) { seed_bank(0, a->b, a->n, 5); seed_bank(1, b->b, b->n, 6); }
}
static void open_table(void)
{
  Rec a, b, bad;
  rec_of_len(&a, 302, 1, 1); rec_of_len(&b, 794, 2, 2);
  bad = a; bad.b[TB_REC_VER] = 3;
  { uint16_t c = tb_crc16(bad.b, bad.n - 2); bad.b[bad.n - 2] = (uint8_t)c; bad.b[bad.n - 1] = (uint8_t)(c >> 8); }
  enum { G_NONE, G_USED, G_ASIDE, G_OFF, G_BEFORE, G_STATES };
  for (unsigned g = 0; g < G_STATES; g++)
    for (unsigned kind = 0; kind < F_KINDS; kind++) {
      put_files(kind, &a, &b, &bad);
      guard_seed(g == G_OFF ? TBG_K : 1, g == G_OFF ? TBG_OFF_CRASH : 0, 0, 0,
                 g == G_NONE || g == G_BEFORE ? TBG_LAY_NONE : g == G_USED ? TBG_LAY_USED : TBG_LAY_SUSPENDED);
      start_undecided();
      if (g != G_BEFORE) CHECK(decide() == (g == G_OFF ? TBG_OFF_STAYS : TBG_ON));
      const bool ready = kind != F_UNREADABLE && kind != F_HALF, stored = kind == F_LAYOUT || kind == F_REFUSED || kind == F_HALF || kind == F_TWO;
      const unsigned layouts = kind == F_TWO ? 2 : stored ? 1 : kind == F_RESET ? 1 : 0;   /* the sound files that hold one */
      unsigned lay = gs.rec.layout;   /* what the record should hold; checked against memory and file */
      for (unsigned pass = 0; pass < 2; pass++) {
        const bool first_sight = lay == TBG_LAY_NONE && stored && ready && g == G_NONE, gone = lay == TBG_LAY_USED && !stored && ready;
        const bool in_use_now = lay == TBG_LAY_USED || first_sight;
        records_checked = gk.writes = 0;
        on_check = check_only_used;
        uint8_t st[2];
        (void)open_store(st);
        on_check = NULL;
        CHECK(records_checked == (in_use_now ? layouts : 0));
        CHECK(gk.writes == (first_sight || gone ? 1u : 0u));
        if (first_sight) lay = TBG_LAY_USED;
        if (gone) lay = TBG_LAY_NONE;
        TBGRecord r;
        CHECK(gs.rec.layout == lay || g == G_BEFORE);
        CHECK(guard_on_disk(&r) == TBG_LOAD_GOOD && r.layout == lay);
        CHECK(blk->loaded && blk->ready == ready && (!ready || blk->stored == stored));
        CHECK(blk->hold == (in_use_now ? 0 : g >= G_OFF ? 2 : 1));
        if (!in_use_now) CHECK(held_back());
        else if (kind == F_LAYOUT || kind == F_HALF) CHECK(serving(&a));
        else if (kind == F_TWO) CHECK(serving(&b));
        else CHECK(serving_default());   /* the refused one keeps USED, so its check stays under suspicion */
        /* What is stored can still be read by the phone, checked or not. */
        if (!in_use_now && stored) CHECK(tb_cfg_active_len(blk) == (kind == F_TWO ? b.n : kind == F_REFUSED ? bad.n : a.n));
      }
    }
}

/* ---- what was read without the check never gets to the board ---- */
static void never_unchecked(void)
{
  Rec a; rec_of_len(&a, 302, 1, 1);
  uint8_t st[2];
  /* The first sight of a layout: the record gets USED, and then the file can't be read again. The bytes of the first read,
   * which nobody checked, are not kept; the retry loads with the check. */
  fake_reset(); seed_bank(0, a.b, a.n, 5); fk.unreadable_at[0] = 2;
  guard_seed(0, 0, 0, 0, TBG_LAY_NONE); start_undecided(); (void)decide();
  records_checked = 0;
  (void)open_store(st);
  CHECK(fk.reads[0] == 2 && gs.rec.layout == TBG_LAY_USED && records_checked == 0 && serving_default() && !blk->ready && !blk->hold);
  on_check = check_only_used;
  CHECK(open_store(st) && records_checked == 1 && serving(&a) && blk->ready);
  on_check = NULL;
  /* A message before the decision has read it, the decision says USED, and the show's load can't read it. */
  fake_reset(); seed_bank(0, a.b, a.n, 5); fk.unreadable_at[0] = 2;
  guard_seed(0, 0, 0, 0, TBG_LAY_USED); start_undecided();
  records_checked = 0;
  (void)open_store(st);
  CHECK(blk->hold == 2 && blk->ready && held_back() && tb_cfg_active_len(blk) == a.n);
  (void)decide();
  (void)open_store(st);
  CHECK(records_checked == 0 && serving_default() && !blk->ready && !blk->hold && gs.rec.layout == TBG_LAY_USED);
  CHECK(open_store(st) && records_checked == 1 && serving(&a));
  /* The guard's record can't be written: the layout stays back for this start, and nothing is checked. */
  fake_reset(); seed_bank(0, a.b, a.n, 5);
  guard_seed(0, 0, 0, 0, TBG_LAY_NONE); start_undecided(); (void)decide();
  gk.refuse = true; records_checked = 0;
  (void)open_store(st);
  CHECK(gk.writes == 1 && records_checked == 0 && blk->hold == 1 && held_back() && gs.rec.layout == TBG_LAY_NONE);
  start_undecided(); gk.refuse = false; (void)decide();
  (void)open_store(st);
  CHECK(records_checked == 1 && serving(&a) && gs.rec.layout == TBG_LAY_USED);
}

/* ---- the getter while a layout is held back ---- */
static void getter_hold(void)
{
  Rec a; rec_of_len(&a, 302, 1, 1);
  size_t n; uint32_t s;
  uint8_t st[2];
  for (unsigned hold = 0; hold < 3; hold++) {
    fake_reset(); seed_bank(1, a.b, a.n, 3); fresh();
    blk->hold = (uint8_t)hold;
    CHECK(hold ? held_back() : serving(&a) && getter(&n, &s) && s == blk->serial && s);
  }
  /* Set aside: QUERY and GET read the files (here at the first message) and answer, and the board sees no change. */
  guard = NULL;
  fake_reset(); seed_bank(0, a.b, a.n, 5);
  guard_seed(1, 0, 0, 0, TBG_LAY_SUSPENDED); start_undecided(); (void)decide();
  CHECK(held_back());   /* no load yet */
  records_checked = 0;
  (void)open_store(st);
  CHECK(held_back() && blk->serial != 0);
  guard = real_guard();
  CHECK(query() == TB_R_OK && (reply.b & 0xffffu) == a.n && held_back());
  CHECK(op(TB_OP_GET, token(), 0, 0, 0, NULL, 0) == TB_R_OK && reply.length == TB_CFG_DATA_MAX && !memcmp(reply.data, a.b, reply.length));
  /* A bank that can't be read, then a QUERY that loads again: the same. */
  blk->ready = 0;
  int reads = fk.reads[0];
  CHECK(query() == TB_R_OK && fk.reads[0] == reads + 1 && held_back() && records_checked == 0 && blk->hold == 1);
  guard = &in_use;
}
static void guard_cases(void)
{
  open_table();
  never_unchecked();
  getter_hold();
  free(blk); blk = NULL;
  CHECK(fk.live == 0);
}
