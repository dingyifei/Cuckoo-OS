/* The store and the boot guard's record, part of board_v2_cfg_test.c: which loads check a record, what the guard's record gets,
 * what the getter gives while a layout is held back, what the phone is told, and a send and a RESET from every state, whole, with
 * each write failing and with the power cut at each write. The guard's side is the real code of tb_guard.h (tbg_boot,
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
  if (power.gone) return -1;
  memcpy(p, gk.data[bank], (size_t)gk.len[bank]);
  return gk.len[bank];
}
static bool gk_write(void *ctx, unsigned bank, const uint8_t *p, size_t n)
{
  (void)ctx;
  gk.writes++;
  unsigned cut = next_write('G');
  if (cut == CUT_BEFORE || gk.refuse) return false;
  memcpy(gk.data[bank], p, cut == CUT_TORN ? n / 2 : n);
  gk.len[bank] = (int)n;
  return cut != CUT_TORN;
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
  memset(&power, 0, sizeof power);
}
static unsigned decide(void)
{
  unsigned load;
  gs.d = tbg_boot(&gio, true, guard_id, &gs.rec, &gs.st, &load);
  gs.decided = true;
  gk.writes = 0;
  memset(&power, 0, sizeof power);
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

/* ---- a send and a RESET from every state ---- */
enum { S_NONE, S_USED, S_ASIDE, S_OFF, S_STATES };
/* A start in that state after the phone's first message: nothing stored, or layout a in bank 0, generation 5. */
static void start_in(unsigned state, const Rec *a)
{
  fake_reset();
  if (state != S_NONE) seed_bank(0, a->b, a->n, 5);
  guard_seed(state == S_OFF ? TBG_K : 1, state == S_OFF ? TBG_OFF_CRASH : 0, 0, 0,
             state == S_NONE ? TBG_LAY_NONE : state == S_USED ? TBG_LAY_USED : TBG_LAY_SUSPENDED);
  start_undecided();
  CHECK(tbg_on(decide()) == (state != S_OFF));
  (void)open_store(NULL);
  guard = real_guard();
}
/* The next start, with the load that its show makes, or the phone's first message while the layout is set aside. */
static unsigned next_start(void)
{
  start_undecided();
  unsigned d = decide();
  records_checked = 0;
  on_check = check_only_used;
  (void)open_store(NULL);
  on_check = NULL;
  guard = real_guard();
  return d;
}
static unsigned reset_layout(void) { return query() != TB_R_OK ? 100 : op(TB_OP_RESET, reply.sid, 0, 0, reply.a, NULL, 0); }
static bool magic_gone(unsigned bank) { return fk.len[bank] >= 4 && memcmp(fk.data[bank], "TBF1", 4); }

static void whole_requests(void)
{
  Rec a, b; rec_of_len(&a, 302, 1, 1); rec_of_len(&b, 794, 2, 2);
  size_t n; uint32_t s;
  for (unsigned state = 0; state < S_OFF; state++) {   /* a send; on an off start there is none */
    start_in(state, &a);
    const unsigned count = gs.rec.count;
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && reply.a == (state == S_NONE ? 1u : 6u) && reply.b == 0);
    CHECK(!strcmp(power.order, state == S_USED ? "L" : state == S_NONE ? "LG" : "LGK"));   /* the layout file, then the guard's record */
    CHECK(gs.rec.layout == TBG_LAY_USED && gs.rec.count == count && !gs.rec.off);           /* a send gives no fresh starts */
    CHECK(serving(&b) && getter(&n, &s) && s != 0 && !blk->hold);                            /* the board sees a change */
    /* The layout before it stays as the fallback when it was in use, and not when it was set aside. */
    if (state != S_NONE) CHECK(magic_gone(0) == (state == S_ASIDE));
    CHECK(next_start() == TBG_ON && serving(&b) && records_checked == (state == S_USED ? 2u : 1u));
  }
  for (unsigned state = 0; state < S_STATES; state++) {   /* a RESET */
    start_in(state, &a);
    const unsigned count = gs.rec.count, hold = blk->hold;
    CHECK(reset_layout() == TB_R_OK && reply.a == (state == S_NONE ? 1u : 6u) && reply.b == 0);
    CHECK(!strcmp(power.order, state == S_NONE ? "L" : state == S_USED ? "LG" : "LGK"));
    CHECK(serving_default() && blk->hold == hold && !gs.rec.off && gs.rec.layout == TBG_LAY_NONE);
    CHECK(gs.rec.count == (state == S_OFF ? TBG_K - 1 : count));
    if (state != S_NONE) CHECK(magic_gone(0) == (state != S_USED));
    CHECK(query() == TB_R_OK && (reply.b & 0xffffu) == 0 && !(reply.b & TBG_REP_SUSPENDED));
    CHECK(next_start() == TBG_ON && serving_default() && records_checked == 0);   /* also after an off start: its one try */
    CHECK(gs.rec.count == (state == S_OFF ? TBG_K : count + 1));
  }
  /* A message before the decision has read the files (hold 2); the layout is set aside. The same as above. */
  for (unsigned reset = 0; reset < 2; reset++) {
    fake_reset(); seed_bank(0, a.b, a.n, 5); guard_seed(1, 0, 0, 0, TBG_LAY_SUSPENDED);
    start_undecided(); (void)open_store(NULL); (void)decide(); guard = real_guard();
    CHECK(blk->hold == 2 && (reset ? reset_layout() : transfer(&b, TB_CFG_DATA_MAX)) == TB_R_OK && !strcmp(power.order, "LGK") && magic_gone(0));
  }
  /* RESET, then a send in the same start: the layout is in use again, and the one before the RESET is overwritten. */
  start_in(S_USED, &a);
  CHECK(reset_layout() == TB_R_OK && transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && gs.rec.layout == TBG_LAY_USED && serving(&b));
  CHECK(!strcmp(power.order, "LGLG") && blk->active == 0 && next_start() == TBG_ON && serving(&b));
}

/* ---- the guard's record can't be written ---- */
static void guard_refuses(void)
{
  Rec a, b; rec_of_len(&a, 302, 1, 1); rec_of_len(&b, 794, 2, 2);
  /* A send: the layout is stored and not in use, and the phone is told so. */
  for (unsigned k = 0; k < 3; k++) {
    const unsigned state = k == 0 ? S_NONE : S_ASIDE;
    start_in(state, &a);
    if (k == 2) { start_in(S_USED, &a); CHECK(reset_layout() == TB_R_OK && !blk->hold); memset(&power, 0, sizeof power); }   /* and right after a RESET */
    const uint32_t gen = k == 2 ? 7 : k ? 6 : 1;
    gk.refuse = true;
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_STORAGE && reply.a == gen && reply.b == 2 && !strcmp(power.order, "LG"));
    CHECK(held_back() && blk->hold == 1 && gs.rec.layout == (k == 1 ? TBG_LAY_SUSPENDED : TBG_LAY_NONE));
    if (k) CHECK(!magic_gone(0) && !magic_gone(1));
    gk.refuse = false;
    /* The same COMMIT again is not a repeat of a good one. */
    uint32_t keep = seq_no--;
    CHECK(op(TB_OP_COMMIT, token(), (uint32_t)b.n, tb_cfg_crc32(b.b, b.n), 0, NULL, 0) == TB_R_ORDER);
    seq_no = keep;
    CHECK(query() == TB_R_OK && (reply.b & 0xffffu) == b.n && !!(reply.b & TBG_REP_SUSPENDED) == (k == 1));
    CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK && serving(&b) && !blk->hold && gs.rec.layout == TBG_LAY_USED);
  }
  /* A RESET: the layout file is done, the state stays until the phone asks once more. */
  for (unsigned state = S_USED; state < S_STATES; state++) {
    start_in(state, &a);
    TBGRecord before = gs.rec;
    if (state == S_USED) CHECK(transfer(&b, TB_CFG_DATA_MAX) == TB_R_OK);
    const uint32_t sid = token(), seq = seq_no - 1;
    memset(&power, 0, sizeof power);
    gk.refuse = true;
    /* After the send without a new QUERY: its token is still good. */
    CHECK((state == S_USED ? op(TB_OP_RESET, sid, 0, 0, blk->file_gen, NULL, 0) : reset_layout()) == TB_R_STORAGE);
    CHECK(reply.a == (state == S_USED ? 7u : 6u) && reply.b == 2 && !strcmp(power.order, "LG"));
    CHECK(serving_default() && !memcmp(&gs.rec, &before, sizeof before) && !magic_gone(0));
    gk.refuse = false;
    if (state == S_USED) {   /* a late copy of the COMMIT from before the RESET: the layout is gone, so not "stored" */
      const uint32_t keep = seq_no;
      seq_no = seq;
      CHECK(op(TB_OP_COMMIT, sid, (uint32_t)b.n, tb_cfg_crc32(b.b, b.n), 0, NULL, 0) == TB_R_ORDER);
      seq_no = keep;
    }
    CHECK(reset_layout() == TB_R_OK && gs.rec.layout == TBG_LAY_NONE && !gs.rec.off && serving_default());
  }
  /* The layout file can't be written: the guard's record is not touched. */
  for (unsigned reset = 0; reset < 2; reset++) {
    start_in(S_ASIDE, &a);
    fk.write_mode[1] = W_TORN;
    CHECK((reset ? reset_layout() : transfer(&b, TB_CFG_DATA_MAX)) == TB_R_STORAGE && reply.b == 0 && !strcmp(power.order, "LK"));
    CHECK(gs.rec.layout == TBG_LAY_SUSPENDED && held_back() && !magic_gone(0) && gk.writes == 0);
  }
}

/* ---- the power goes at each write ---- */
static void power_cuts(void)
{
  Rec a, b; rec_of_len(&a, 302, 1, 1); rec_of_len(&b, 794, 2, 2);
  unsigned cuts = 0;
  for (unsigned reset = 0; reset < 2; reset++)
    for (unsigned state = 0; state < (reset ? S_STATES : S_OFF); state++) {
      start_in(state, &a);
      CHECK((reset ? reset_layout() : transfer(&b, TB_CFG_DATA_MAX)) == TB_R_OK);
      char order[sizeof power.order]; memcpy(order, power.order, sizeof order);
      const unsigned writes = power.n;
      for (unsigned at = 1; at <= writes; at++)
        for (unsigned how = CUT_BEFORE; how <= CUT_AFTER; how++) {
          start_in(state, &a);
          const unsigned count = gs.rec.count;
          power.cut_at = at; power.cut = how;
          (void)(reset ? reset_layout() : transfer(&b, TB_CFG_DATA_MAX));
          CHECK(power.gone && !strncmp(power.order, order, at));
          cuts++;
          const unsigned done = how == CUT_AFTER ? at : at - 1;   /* a torn file is a bad one: the other bank counts */
          const bool file = done >= 1, record = done >= 2 && order[1] == 'G', zeroed = at == 3 && how != CUT_BEFORE;
          const unsigned d = next_start();
          CHECK(d == (state == S_OFF && !record ? TBG_OFF_STAYS : TBG_ON));
          CHECK(gs.rec.count == (state != S_OFF ? count + 1 : TBG_K));   /* never lower than without the request */
          const size_t len = tb_cfg_active_len(blk);
          CHECK(len == (!file ? state == S_NONE ? 0 : a.n : reset ? 0 : b.n));
          if (state == S_ASIDE || state == S_OFF) {
            CHECK(!serving(&a));   /* what was set aside never comes back by a cut */
            if (!record) CHECK(gs.rec.layout == TBG_LAY_SUSPENDED && held_back() && records_checked == 0);
            else if (reset) CHECK(gs.rec.layout == TBG_LAY_NONE && serving_default() && records_checked == 0);
            else CHECK(gs.rec.layout == TBG_LAY_USED && serving(&b) && records_checked == (zeroed ? 1u : 2u));
          } else if (file && !reset) CHECK(gs.rec.layout == TBG_LAY_USED && serving(&b));   /* found by the load if the record missed it */
          else if (!file && state == S_USED) CHECK(gs.rec.layout == TBG_LAY_USED && serving(&a));
          else CHECK(gs.rec.layout == TBG_LAY_NONE && serving_default());
        }
    }
  CHECK(cuts == 3 * (2 + 1 + 3 + 1 + 2 + 3 + 3));
}

/* ---- what the phone is told ---- */
static void what_the_phone_hears(void)
{
  Rec a; rec_of_len(&a, 302, 1, 1);
  const uint32_t c = 1024u | 2u << 16;
  /* {count, off, clean_off, retries, layout} in the file, and the guard's part of the QUERY's b above the length and of c above the version */
  static const struct { uint8_t count, off, clean_off, retries, layout; unsigned d; uint32_t b, c; } t[] = {
    {0, 0, 0, 0, TBG_LAY_USED, TBG_ON, 0, 1u << 26},
    {1, 0, 0, 2, TBG_LAY_USED, TBG_ON, 0, 2u << 26 | 2u << 30},
    {3, 0, 0, 1, TBG_LAY_USED, TBG_ON_BUILTIN, 1u << 16, 3u << 26 | 1u << 30},
    {3, 0, 0, 0, TBG_LAY_SUSPENDED, TBG_OFF_TRIPPED, 1u << 16 | 1u << 17, 1u << 24 | 3u << 26},
    {3, 1, 2, 1, TBG_LAY_SUSPENDED, TBG_OFF_STAYS, 1u << 16 | 1u << 17, 1u << 24 | 3u << 26 | 2u << 28 | 1u << 30},
    {0, 2, 1, 0, TBG_LAY_USED, TBG_OFF_STAYS, 1u << 17, 2u << 24 | 1u << 28},
  };
  for (unsigned i = 0; i < sizeof t / sizeof *t; i++) {
    fake_reset(); seed_bank(0, a.b, a.n, 5);
    guard_seed(t[i].count, t[i].off, t[i].clean_off, t[i].retries, t[i].layout);
    start_undecided(); CHECK(decide() == t[i].d); (void)open_store(NULL); guard = real_guard();
    CHECK(query() == TB_R_OK && reply.a == 5 && reply.b == (a.n | t[i].b | TB_CFG_SONG) && reply.c == (c | t[i].c));
    const uint32_t sid = reply.sid;
    const bool on = tbg_on(t[i].d);
    /* With the board off no layout is taken; it can be read and removed. */
    CHECK(op(TB_OP_BEGIN, sid, (uint32_t)a.n, 0, 5, NULL, 0) == (on ? TB_R_OK : TB_R_BLOCKED) && (on || reply.a == 1));
    if (!on) CHECK(op(TB_OP_COMMIT, sid, (uint32_t)a.n, 0, 0, NULL, 0) == TB_R_BLOCKED && reply.a == 1);
    CHECK(op(TB_OP_ABORT, sid, 0, 0, 0, NULL, 0) == TB_R_OK);
    CHECK(op(TB_OP_GET, sid, 208, 0, 0, NULL, 0) == TB_R_OK && reply.b == a.n && reply.length == a.n - 208 && !memcmp(reply.data, a.b + 208, reply.length));
    CHECK(power.n == 0 && gk.writes == 0);
    /* The two other ways to BLOCKED have a = 0. */
    ota = true; CHECK(op(TB_OP_BEGIN, sid, (uint32_t)a.n, 0, 5, NULL, 0) == TB_R_BLOCKED && reply.a == 0); ota = false;
    gate = false; CHECK(op(TB_OP_BEGIN, sid, (uint32_t)a.n, 0, 5, NULL, 0) == TB_R_BLOCKED && reply.a == 0); gate = true;
    CHECK(op(TB_OP_RESET, sid, 0, 0, 5, NULL, 0) == TB_R_OK && query() == TB_R_OK);
    CHECK(reply.b == ((on ? 0 : 1u << 17) | TB_CFG_SONG) && reply.c == (c | (on ? gs.rec.count : TBG_K - 1) << 26 | (uint32_t)t[i].retries << 30));
  }
  /* The guard's record is not known: before the decision, and after a mark that could not be written. Nothing is written. */
  for (unsigned k = 0; k < 2; k++) {
    fake_reset(); seed_bank(0, a.b, a.n, 5); guard_seed(0, 0, 0, 0, TBG_LAY_USED);
    start_undecided();
    if (k) { gk.refuse = true; CHECK(decide() == TBG_OFF_WRITE); gk.refuse = false; }
    (void)open_store(NULL); guard = real_guard();
    CHECK(query() == TB_R_OK && reply.b == (a.n | 1u << 17 | 1u << 18 | TB_CFG_SONG) && reply.c == c);
    const uint32_t sid = reply.sid;
    CHECK(op(TB_OP_GET, sid, 0, 0, 0, NULL, 0) == TB_R_OK && reply.length == 208);
    CHECK(op(TB_OP_BEGIN, sid, (uint32_t)a.n, 0, 5, NULL, 0) == TB_R_BLOCKED && reply.a == 1);
    CHECK(op(TB_OP_RESET, sid, 0, 0, 5, NULL, 0) == TB_R_STORAGE && reply.b == 0 && power.n == 0 && fk.writes[1] == 0 && gk.writes == 0);
  }
}
static void guard_cases(void)
{
  open_table();
  never_unchecked();
  getter_hold();
  whole_requests();
  guard_refuses();
  power_cuts();
  what_the_phone_hears();
  guard = &in_use;
  free(blk); blk = NULL;
  CHECK(fk.live == 0);
}
