// Host test for the TMG24 media codec, the AMS Entity Update parser, the TMS1 switch record and the uplink scheduler
// (decomp dirty/tmg24-music/DESIGN-v2.1.md §5-§8, tests 5, 6, 8 and 10). Host only, no device.
#include "../src/media-v1/media_codec.h"
#include "../src/media-v1/media_parse.h"
#include "../src/media-v1/media_store.h"
#include "../src/media-v1/media_uplink.h"
#include "media_op3_vectors.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static uint32_t seed = 7;
static uint8_t rnd(void) { seed = seed * 1664525u + 1013904223u; return (uint8_t)(seed >> 24); }

static unsigned apply(TMPSnapshot *s, unsigned e, unsigned a, unsigned f, const char *v, uint32_t now) {
  uint8_t b[600]; size_t n = strlen(v); b[0] = (uint8_t)e; b[1] = (uint8_t)a; b[2] = (uint8_t)f; memcpy(b + 3, v, n);
  return tmp_apply(s, b, n + 3, now);
}

static void codec(void) {
  TMNRecord r = {.kind = TMN_STATE, .pages = 1, .generation = 9, .elapsed_ms = 123456, .rate100 = -200, .play = TMN_PLAY_REWIND, .flags = TMN_F_STOPPED}, d;
  uint8_t raw[32], pb[200], back[32];
  assert(tmn_encode(raw, &r) && tmn_decode(raw, 32, &d) && d.rate100 == -200 && d.elapsed_ms == 123456 && d.play == 2 && d.flags == 1);
  size_t n = tmn_uplink(pb, sizeof pb, raw);
  assert(n > 0 && n < 128 + 6 && tmn_unuplink(pb, n, back) && !memcmp(raw, back, 32));
  assert(!memcmp(pb + 6, "{\"cmd\":\"turbo_media_v1\",\"payload\":{\"data\":\"", 43));
  assert(!tmn_uplink(pb, n - 1, raw));
  // Every single-bit flip of an encoded record is refused.
  for (unsigned i = 0; i < 32; i++) for (unsigned b = 0; b < 8; b++) { uint8_t x[32]; memcpy(x, raw, 32); x[i] ^= 1u << b; assert(!tmn_decode(x, 32, &d)); }
  // Validity: pages beyond the cap, page >= pages, unknown kind, bad play state, nonzero padding.
  TMNRecord t = {.kind = TMN_TITLE, .page = 5, .pages = 6}; assert(tmn_encode(raw, &t));
  t.pages = 7; t.page = 0; assert(!tmn_encode(raw, &t));
  t = (TMNRecord){.kind = TMN_ARTIST, .page = 0, .pages = 6}; assert(!tmn_encode(raw, &t));
  t = (TMNRecord){.kind = TMN_ALBUM, .page = 2, .pages = 2}; assert(!tmn_encode(raw, &t));
  t = (TMNRecord){.kind = 6, .pages = 1}; assert(!tmn_encode(raw, &t));
  t = (TMNRecord){.kind = TMN_STATE, .pages = 1, .play = 4}; assert(!tmn_encode(raw, &t));
  t = (TMNRecord){.kind = TMN_TRACK, .pages = 1, .text_pages = {7, 0, 0}}; assert(!tmn_encode(raw, &t));
  t = (TMNRecord){.kind = TMN_STATE, .pages = 1}; assert(tmn_encode(raw, &t)); raw[24] = 1;
  { uint32_t c = tmn_crc(raw, 28); for (unsigned i = 0; i < 4; i++) raw[28 + i] = (uint8_t)(c >> (8 * i)); } assert(!tmn_decode(raw, 32, &d));
  // TMQ1 / TMR1 and the 74-byte carriers.
  TMQCommand q = {.request = 5, .op = TMQ_SET, .on = 1}, q2; uint8_t car[74];
  tmq_encode(raw, &q); tms_carrier(car, raw, false); assert(tms_uncarrier(car, 74, back, false) && tmq_decode(back, 32, &q2) && q2.on == 1 && q2.request == 5);
  assert(!tms_uncarrier(car, 74, back, true));
  q.op = TMQ_QUERY; tmq_encode(raw, &q); assert(!tmq_decode(raw, 32, &q2));   /* a query with on = 1 */
  q.on = 0; tmq_encode(raw, &q); assert(tmq_decode(raw, 32, &q2));
  q.request = 0; tmq_encode(raw, &q); assert(!tmq_decode(raw, 32, &q2));
  TMRReply rp = {.request = 8, .op = TMQ_SET, .on = 0, .result = TMR_OK, .live = TMR_LIVE_RESTART}, rp2;
  tmr_encode(raw, &rp); assert(tmr_decode(raw, 32, &rp2) && rp2.live == TMR_LIVE_RESTART);
  rp.live = TMR_LIVE_LAST + 1; tmr_encode(raw, &rp); assert(!tmr_decode(raw, 32, &rp2));
  // TMQ1 op 2 (counters): byte 6 is the page, below TMC_PAGES; ops above 2 stay refused. TMR1 never carries op 2.
  assert(TMC_PAGES * TMC_WORDS_PER_PAGE >= TMC_WORDS && TMC_PAGES < 256 && TMC_WORDS == 64 && TMC_PAGES == 16);   /* TMG24 (94) appended words 38 and 39, (102) words 40 to 43, TMG25 44 to 47, P4-resume 48 to 51, TMG25 remote commands 52 to 55, the wake-up measurement 56 to 63 */
  assert(TMC_W_RC == 52 && TMC_W_RC_LIST == 53 && TMC_W_RC_COUNTS == 54 && TMC_W_RC_LAST == 55);
  assert(TMC_W_EU_KINDS == 56 && TMC_W_EU_SAME == 57 && TMC_W_EU_GROUPS == 58 && TMC_W_ANCS_EVENTS == 59 && TMC_W_UPLINK == 60 &&
         TMC_W_UPLINK_FAST_MS == 61 && TMC_W_DARK_TICKS == 62 && TMC_W_DARK_MS == 63 && TMC_GROUP_MS == 1000 && TMC_LINK_IDLE_MS == 30000);
  q = (TMQCommand){.request = 9, .op = TMQ_COUNTERS, .on = 0};
  for (unsigned pg = 0; pg < TMC_PAGES; pg++) { q.on = (uint8_t)pg; tmq_encode(raw, &q); assert(tmq_decode(raw, 32, &q2) && q2.op == TMQ_COUNTERS && q2.on == pg && q2.request == 9); }
  q.on = TMC_PAGES; tmq_encode(raw, &q); assert(!tmq_decode(raw, 32, &q2));
  q.on = 0; q.request = 0; tmq_encode(raw, &q); assert(!tmq_decode(raw, 32, &q2));
  q = (TMQCommand){.request = 9, .op = 4, .on = 0}; tmq_encode(raw, &q); assert(!tmq_decode(raw, 32, &q2));   /* op 4 and above: refused */
  q = (TMQCommand){.request = 9, .op = TMQ_REMOTE, .on = 1}; tmq_encode(raw, &q); assert(!tmq_decode(raw, 32, &q2));   /* op 3 needs an origin */
  q = (TMQCommand){.request = 9, .op = TMQ_COUNTERS, .on = 1}; tmq_encode(raw, &q); raw[7] = 1; { uint32_t c = tmn_crc(raw, 28); for (unsigned i = 0; i < 4; i++) raw[28 + i] = (uint8_t)(c >> (8 * i)); } assert(!tmq_decode(raw, 32, &q2));
  rp = (TMRReply){.request = 8, .op = TMQ_COUNTERS}; tmr_encode(raw, &rp); assert(!tmr_decode(raw, 32, &rp2));
  // TMC1: round trip in the TMR: carrier; a C37 phone's checks (tmr_decode) refuse it; page bounds and CRC.
  TMCPage cp = {.request = 77, .page = 3, .pages = TMC_PAGES, .words = {1, 0xffffffffu, 0x01020304u, 0}}, cp2;
  tmc_encode(raw, &cp); tms_carrier(car, raw, true); assert(tms_uncarrier(car, 74, back, true) && tmc_decode(back, 32, &cp2));
  assert(cp2.request == 77 && cp2.page == 3 && cp2.pages == TMC_PAGES && !memcmp(cp2.words, cp.words, sizeof cp.words));
  assert(!tmr_decode(back, 32, &rp2) && !tmq_decode(back, 32, &q2));
  cp.pages=11; cp.page=10; tmc_encode(raw,&cp);
  assert(tmc_decode(raw,32,&cp2) && cp2.pages==11 && cp2.page==10 && cp2.words[2]==cp.words[2]);
  puts("11-page reply: PASS");
  cp.pages = TMC_PAGES; cp.page = TMC_PAGES; tmc_encode(raw, &cp); assert(!tmc_decode(raw, 32, &cp2));
  cp.page = 0; cp.request = 0; tmc_encode(raw, &cp); assert(!tmc_decode(raw, 32, &cp2));
  cp.request = 1; tmc_encode(raw, &cp); raw[12] ^= 1; assert(!tmc_decode(raw, 32, &cp2));
  for (unsigned i = 0; i < 20000; i++) { uint8_t x[32]; for (unsigned j = 0; j < 32; j++) x[j] = rnd(); TMNRecord o; memset(&o, 0x5a, sizeof o); TMNRecord before = o;
    if (!tmn_decode(x, 32, &o)) assert(!memcmp(&o, &before, sizeof o)); }
}

/* TMG25 TMQ1 op 3 and its TMR1 reply (media_codec.h): the encoder writes the golden records of media_op3_vectors.h;
 * every field round-trips; anything else is refused. */
static void recrc(uint8_t *raw) { uint32_t c = tmn_crc(raw, 28); for (unsigned i = 0; i < 4; i++) raw[28 + i] = (uint8_t)(c >> (8 * i)); }
static void op3(void) {
  static const TMQCommand qs[] = {
    {.request = 0x01020304, .op = TMQ_REMOTE, .command = TMQ_RC_PLAY, .origin = TMQ_FROM_PHONE},
    {.request = 7, .op = TMQ_REMOTE, .command = TMQ_RC_PAUSE, .origin = TMQ_FROM_LENS},
    {.request = 0xffffffffu, .op = TMQ_REMOTE, .command = TMQ_RC_NEXT, .origin = TMQ_FROM_LENS},
    {.request = 9, .op = TMQ_REMOTE, .command = TMQ_RC_PREVIOUS, .origin = TMQ_FROM_PHONE},
    {.request = 10, .op = TMQ_REMOTE, .command = TMQ_RC_PROBE, .origin = 0},
    {.request = 11, .op = TMQ_REMOTE, .command = TMQ_RC_LAST, .origin = TMQ_FROM_PHONE}};
  static const TMRReply rs[] = {
    {.request = 0x01020304, .op = TMQ_REMOTE, .result = TMR_OK, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_PLAY, .origin = TMQ_FROM_PHONE, .status = 0, .flags = TMR_RC_FOUND | TMR_RC_LIST, .supported = 0x1f},
    {.request = 10, .op = TMQ_REMOTE, .result = TMR_OK, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_PROBE, .origin = 0, .status = 0xff, .flags = TMR_RC_FOUND},
    {.request = 7, .op = TMQ_REMOTE, .result = TMR_WRITE_FAILED, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_PAUSE, .origin = TMQ_FROM_LENS, .status = 0xa0, .flags = TMR_RC_FOUND | TMR_RC_LIST, .supported = 0x3fff},
    {.request = 9, .op = TMQ_REMOTE, .result = TMR_NOT_READY, .live = TMR_LIVE_INSTALLED, .command = TMQ_RC_PREVIOUS, .origin = TMQ_FROM_PHONE, .status = TMR_WHY_PHASE | TMR_WHY_NO_RC},
    {.request = 12, .op = TMQ_REMOTE, .result = TMR_BUSY, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_NEXT, .origin = TMQ_FROM_LENS, .status = 0xff, .flags = TMR_RC_FOUND},
    {.request = 13, .op = TMQ_REMOTE, .result = TMR_LATE, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_PLAY, .origin = TMQ_FROM_PHONE, .status = 0, .flags = TMR_RC_FOUND | TMR_RC_LIST, .supported = 0x7}};
  _Static_assert(TMR_LATE == 11 && TMR_RESULT_LAST == TMR_LATE, "TMR_LATE is appended, the last result");
  _Static_assert(sizeof qs / sizeof *qs == sizeof op3_commands / sizeof *op3_commands, "one golden record per command");
  _Static_assert(sizeof rs / sizeof *rs == sizeof op3_replies / sizeof *op3_replies, "one golden record per reply");
  uint8_t raw[32], car[74], back[32];
  for (unsigned i = 0; i < sizeof qs / sizeof *qs; i++) {
    TMQCommand d; TMRReply r; TMCPage c;
    tmq_encode(raw, &qs[i]); assert(!memcmp(raw, op3_commands[i], 32));
    assert(tmq_decode(raw, 32, &d) && d.request == qs[i].request && d.op == TMQ_REMOTE && d.command == qs[i].command && d.origin == qs[i].origin && !d.on);
    assert(!tmr_decode(raw, 32, &r) && !tmc_decode(raw, 32, &c));
    tms_carrier(car, raw, false); assert(tms_uncarrier(car, 74, back, false) && tmq_decode(back, 32, &d) && d.command == qs[i].command);
    for (unsigned k = 0; k < 32; k++) for (unsigned b = 0; b < 8; b++) { uint8_t x[32]; memcpy(x, raw, 32); x[k] ^= 1u << b; assert(!tmq_decode(x, 32, &d)); }
  }
  for (unsigned i = 0; i < sizeof rs / sizeof *rs; i++) {
    TMRReply d; TMQCommand q;
    tmr_encode(raw, &rs[i]); assert(!memcmp(raw, op3_replies[i], 32));
    assert(tmr_decode(raw, 32, &d) && d.request == rs[i].request && d.op == TMQ_REMOTE && d.result == rs[i].result && d.live == rs[i].live &&
           d.command == rs[i].command && d.origin == rs[i].origin && d.status == rs[i].status && d.flags == rs[i].flags && d.supported == rs[i].supported && !d.on);
    assert(!tmq_decode(raw, 32, &q));
    for (unsigned k = 0; k < 32; k++) for (unsigned b = 0; b < 8; b++) { uint8_t x[32]; memcpy(x, raw, 32); x[k] ^= 1u << b; assert(!tmr_decode(x, 32, &d)); }
  }
  /* Refused commands (CRC made good each time): from Play by a phone button, a reserved RemoteCommandID (14, 0xfe), origin 0 or 3,
   * request 0, a non-zero byte 12 or 27, version 2; from the probe, an origin. */
  static const struct { uint8_t from, at, value; } bad_q[] = {{0, 6, 14}, {0, 6, 0xfe}, {0, 7, 0}, {0, 7, 3}, {0, 8, 0}, {0, 12, 1}, {0, 27, 1}, {0, 4, 2}, {4, 7, 1}};
  for (unsigned i = 0; i < sizeof bad_q / sizeof *bad_q; i++) {
    TMQCommand d; memcpy(raw, op3_commands[bad_q[i].from], 32);
    if (bad_q[i].at == 8) memset(raw + 8, 0, 4); else raw[bad_q[i].at] = bad_q[i].value;
    recrc(raw); assert(!tmq_decode(raw, 32, &d));
  }
  /* Refused replies (CRC made good each time): from Play's, a result past TMR_RESULT_LAST, an unknown flag, a supported bit past 13,
   * a non-zero byte 18..27, live past LAST, a reserved command, origin 0 or 3, request 0, version 2; from the probe's, an origin. */
  static const struct { uint8_t from, at, value; } bad_r[] = {{0, 7, TMR_RESULT_LAST + 1}, {0, 15, 4}, {0, 17, 0x40}, {0, 18, 1}, {0, 27, 1}, {0, 12, TMR_LIVE_LAST + 1}, {0, 6, 14},
    {0, 13, 0}, {0, 13, 3}, {0, 8, 0}, {0, 4, 2}, {1, 13, 1}};
  assert(op3_replies[1][6] == TMQ_RC_PROBE);
  for (unsigned i = 0; i < sizeof bad_r / sizeof *bad_r; i++) {
    TMRReply d; memcpy(raw, op3_replies[bad_r[i].from], 32);
    if (bad_r[i].at == 8) memset(raw + 8, 0, 4); else raw[bad_r[i].at] = bad_r[i].value;
    recrc(raw); assert(!tmr_decode(raw, 32, &d)); }
  /* Ops 0 and 1 keep their reply rules: results above TMR_UNAVAILABLE are refused there (a C37 phone's rule too). */
  { TMRReply q1 = {.request = 3, .op = TMQ_SET, .on = 1, .result = TMR_BUSY, .live = TMR_LIVE_RUNNING}, d; tmr_encode(raw, &q1); assert(!tmr_decode(raw, 32, &d)); }
  puts("op 3 records: PASS");
}

static void utf8(void) {
  const uint8_t ok[] = "a\xc3\xa9\xe4\xb8\xad\xf0\x9f\x8e\xb5";        /* a é 中 🎵 */
  assert(tmp_utf8_prefix(ok, 10) == 10);
  for (size_t cap = 0; cap <= 10; cap++) { size_t k = tmp_utf8_fit(ok, 10, cap); assert(k <= cap && (k == 0 || k == 1 || k == 3 || k == 6 || k == 10)); }
  assert(tmp_utf8_prefix((const uint8_t *)"ab\xc3", 3) == 2);                 /* cut inside a character */
  assert(tmp_utf8_prefix((const uint8_t *)"ab\x80" "cd", 5) == 2);            /* stray continuation */
  assert(tmp_utf8_prefix((const uint8_t *)"a\xc0\xaf", 3) == 1);              /* overlong '/' */
  assert(tmp_utf8_prefix((const uint8_t *)"a\xe0\x80\xaf", 4) == 1);          /* overlong, 3 bytes */
  assert(tmp_utf8_prefix((const uint8_t *)"a\xed\xa0\x80", 4) == 1);          /* surrogate */
  assert(tmp_utf8_prefix((const uint8_t *)"a\xf4\x90\x80\x80", 5) == 1);      /* above U+10FFFF */
  assert(tmp_utf8_prefix((const uint8_t *)"a\xf8", 2) == 1 && tmp_utf8_prefix((const uint8_t *)"a\xff", 2) == 1);
  assert(tmp_utf8_prefix((const uint8_t *)"ab\0cd", 5) == 2);                 /* NUL ends the text */
  assert(tmp_utf8_prefix((const uint8_t *)"a\xc3\xa9" "\xe4\xb8", 5) == 3);    /* bad bytes after a good prefix */
  for (unsigned i = 0; i < 200000; i++) {   /* fuzz: the kept prefix always re-validates whole */
    uint8_t x[24]; size_t n = rnd() % 25; for (size_t j = 0; j < n; j++) x[j] = rnd() & 1 ? rnd() : (uint8_t)(0x80 | (rnd() & 0x3f));
    size_t cap = rnd() % 25, k = tmp_utf8_fit(x, n, cap); assert(k <= cap && k <= n && tmp_utf8_prefix(x, k) == k);
  }
}

static void playback_forms(void) {
  static const struct { const char *value; size_t n; int play, rate; uint32_t ms; unsigned cut; } cases[] = {
#define FORM(v,p,r,t) {v,sizeof(v)-1,p,r,t,0}
    FORM(",,",-1,0,0), FORM(",1,20",-1,0,0),
    FORM("1,,2",1,0,2000), FORM("1,NaN,2",1,0,2000), FORM("1,-Inf,2",1,0,2000),
    FORM("2,1,",2,0,0), FORM("2,1,nan",2,0,0), FORM("2,1,inf",2,0,0),
    FORM("1,1,-3",1,100,0), FORM("1,-2.5e-1,42",1,-25,42000), FORM("1,1,2e2",1,100,200000),
    FORM("1,1e-30,1e-99",1,0,0), FORM("1,1,1e90",1,100,UINT32_MAX),
    FORM("+1,+1,+2",1,100,2000), FORM("1.,1.,2.",1,100,2000),
    FORM("1,1,2\0",1,100,2000), FORM("1,1,2\r\n ",1,100,2000),
    FORM("1,400,1",1,32767,1000), FORM("1,-400,1",1,-32767,1000),
    {"3,2,42",6,3,0,0,1}
#undef FORM
  };
  for (size_t i=0;i<sizeof cases/sizeof *cases;i++) {
    uint8_t b[48]={0,1,cases[i].cut}; memcpy(b+3,cases[i].value,cases[i].n);
    TMPSnapshot s={.have_state=true,.rate100=75,.elapsed_ms=1234};
    bool ok=tmp_apply(&s,b,3+cases[i].n,0)==TMP_STATE && s.have_state==(cases[i].play>=0) &&
      (!s.have_state || (s.play==cases[i].play && s.rate100==cases[i].rate && s.elapsed_ms==cases[i].ms));
    printf("playback form %zu: %s\n",i+1,ok?"PASS":"FAIL"); assert(ok);
  }
  const char *duration[]={"abc","-2","Infinity","4294967.296"};
  for (size_t i=0;i<sizeof duration/sizeof *duration;i++) {
    TMPSnapshot s={.duration_ms=17};
    bool ok=apply(&s,2,3,0,duration[i],0)==TMP_TRACK && !s.duration_ms;
    printf("unknown duration %zu: %s\n",i+1,ok?"PASS":"FAIL"); assert(ok);
  }
}

static void reject_codes(void) {
  static const struct { const char *frame; size_t len; uint32_t code; } cases[]={
    {"",0,0x3100ffff}, {"\0\1\1,,,,",7,0xf2040100},
    {"\0\1\0" "1.0001,1,0",13,0x0c0a0100}, {"\0\1\0" "1,1,oops",11,0x29080100}
  };
  for (size_t i=0;i<sizeof cases/sizeof *cases;i++) {
    TMPSnapshot s={0}; const uint8_t *v=(const uint8_t *)cases[i].frame;
    uint32_t code=tmp_reject_code(v,cases[i].len);
    printf("reject: 0x%08x\n",(unsigned)code);
    assert(tmp_apply(&s,v,cases[i].len,0)==TMP_BAD && code==cases[i].code);
  }
}

static void parser(void) {
  TMPSnapshot s; memset(&s, 0, sizeof s);
  assert(apply(&s, 2, 2, 0, "Song", 0) == TMP_TRACK && s.track_generation == 1 && s.title_len == 4);
  assert(apply(&s, 2, 2, 0, "Song", 0) == TMP_TRACK && s.track_generation == 1);          /* unchanged: same generation */
  assert(apply(&s, 2, 0, 0, "Artist", 0) == TMP_TRACK && s.track_generation == 2);
  assert(apply(&s, 2, 1, 1, "Album", 0) == TMP_TRACK && (s.truncated & TMN_TRUNC_ALBUM));  /* the phone's truncated flag */
  assert(apply(&s, 2, 3, 0, "215.379", 0) == TMP_TRACK && s.duration_ms == 215379);

  char longt[200]; memset(longt, 'x', 150); longt[150] = 0;
  assert(apply(&s, 2, 2, 0, longt, 0) == TMP_TRACK && s.title_len == TMN_TITLE_BYTES && (s.truncated & TMN_TRUNC_TITLE));
  char cjk[200] = ""; for (unsigned i = 0; i < 40; i++) strcat(cjk, "\xe4\xb8\xad");
  assert(apply(&s, 2, 2, 0, cjk, 0) == TMP_TRACK && s.title_len == 96 && tmp_utf8_prefix((const uint8_t *)s.title, s.title_len) == 96);
  assert(apply(&s, 2, 2, 0, "ok\xc3", 0) == TMP_TRACK && s.title_len == 2 && (s.truncated & TMN_TRUNC_TITLE));
  assert(apply(&s, 2, 9, 0, "x", 0) == TMP_IGNORED && apply(&s, 1, 0, 0, "x", 0) == TMP_IGNORED && apply(&s, 0, 0, 0, "Music", 0) == TMP_IGNORED);
  assert(tmp_apply(&s, (const uint8_t *)"\x02\x02", 2, 0) == TMP_BAD);
  assert(apply(&s, 0, 1, 0, "1,1.0,42.125", 1000) == TMP_STATE && s.play == 1 && s.rate100 == 100 && s.elapsed_ms == 42125);
  assert(tmp_elapsed_at(&s, 1000 + 70000) == 42125 + 70000);                                 /* past the old u16 age wrap */
  assert(apply(&s, 0, 1, 0, "2,-2.0,10", 0) == TMP_STATE && s.rate100 == -200 && tmp_elapsed_at(&s, 20000) == 0);
  assert(apply(&s, 0, 1, 0, "0,0.0,5.5", 0) == TMP_STATE && tmp_elapsed_at(&s, 999999) == 5500);
  assert(apply(&s, 0, 1, 0, "4,1,1", 0) == TMP_BAD && apply(&s, 0, 1, 0, "1,1", 0) == TMP_BAD && apply(&s, 0, 1, 0, "1,1,1,1", 0) == TMP_BAD &&
         apply(&s, 0, 1, 0, "1.5,1,1", 0) == TMP_BAD);
  assert(apply(&s, 0, 1, 0, "", 0) == TMP_STATE && !s.have_state);
  for (unsigned i = 0; i < 100000; i++) { uint8_t x[40]; size_t n = rnd() % 41; for (size_t j = 0; j < n; j++) x[j] = rnd() % 4 ? (uint8_t)("0123456789.,-"[rnd() % 13]) : rnd();
    if (n) x[0] = rnd() % 3; if (n > 1) x[1] = rnd() % 4;
    TMPSnapshot t = s; tmp_apply(&t, x, n, 5);
    assert(t.title_len <= TMN_TITLE_BYTES && t.artist_len <= TMN_ARTIST_BYTES && t.album_len <= TMN_ALBUM_BYTES && t.play <= 3); }
}

typedef struct { uint8_t bytes[2][24]; int n[2], error[2], fail; unsigned writes; } Disk;
static int rd(void *ctx, unsigned b, uint8_t *p, size_t cap) { Disk *d = ctx; assert(b < 2 && cap == 21); if (d->error[b]) return -1; size_t n = (unsigned)d->n[b]; if (n > cap) n = cap; memcpy(p, d->bytes[b], n); return (int)n; }
static bool wr(void *ctx, unsigned b, const uint8_t *p, size_t n) { Disk *d = ctx; assert(b < 2 && n == 20); d->writes++; if (d->fail == 1) return false; memcpy(d->bytes[b], p, n); d->n[b] = 20; if (d->fail == 2) d->bytes[b][19] ^= 1; return d->fail != 3; }
static void bank(Disk *d, unsigned b, unsigned on, uint32_t g) { tms_file_encode(d->bytes[b], on, g); d->n[b] = 20; }

static void store(void) {
  Disk d = {0}; TMSIO io = {&d, rd, wr};
  TMSStored s = tms_load(&io); assert(s.readable && s.on && !s.generation && !d.writes);   /* never stored: on by default (F3) */
  assert(tms_store(&io, &s, 1) && s.on && s.generation == 1 && tms_load(&io).on);
  assert(tms_store(&io, &s, 0) && !s.on && s.generation == 2 && !tms_load(&io).on);
  // Every bad form reads as off: short, long, bad CRC, version 2, on = 2. A 0-byte bank with the other missing is no record
  // at all: on by default (F3). A first-ever store torn by power loss leaves exactly this, unreported, and reads on.
  { Disk x = {0}; bank(&x, 0, 0, 1); x.n[0] = 0; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(t.on && t.readable && !t.generation); }
  for (int n = 1; n <= 21; n++) if (n != 20) { Disk x = {0}; bank(&x, 0, 1, 1); x.n[0] = n; TMSIO xi = {&x, rd, wr}; assert(!tms_load(&xi).on); }
  for (unsigned i = 0; i < 20; i++) for (unsigned b = 0; b < 8; b++) { Disk x = {0}; bank(&x, 0, 1, 1); x.bytes[0][i] ^= 1u << b; TMSIO xi = {&x, rd, wr}; assert(!tms_load(&xi).on); }
  { Disk x = {0}; bank(&x, 0, 1, 1); x.bytes[0][4] = 2; TMSIO xi = {&x, rd, wr}; assert(!tms_load(&xi).on); }
  { Disk x = {0}; uint8_t *p = x.bytes[0]; bank(&x, 0, 1, 1); p[5] = 2; uint32_t c = tmn_crc(p, 16); for (unsigned i = 0; i < 4; i++) p[16 + i] = (uint8_t)(c >> (8 * i)); TMSIO xi = {&x, rd, wr}; assert(!tms_load(&xi).on); }
  // Both banks bad, one bad, one unreadable.
  { Disk x = {0}; x.n[0] = x.n[1] = 5; TMSIO xi = {&x, rd, wr}; assert(!tms_load(&xi).on); }
  /* F3: only two missing (0-byte) banks read on. One missing with the other short, a read error, or a stored off: off. */
  { Disk x = {0}; x.n[1] = 5; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!t.on && t.readable); }
  { Disk x = {0}; x.error[1] = 1; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!t.on && !t.readable && !tms_store(&xi, &t, 0)); }
  { Disk x = {0}; x.error[0] = 1; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!t.on && !t.readable); }
  { Disk x = {0}; bank(&x, 1, 0, 1); TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!t.on && t.readable && t.generation == 1); }
  { Disk x = {0}; bank(&x, 0, 0, 7); x.bytes[0][19] ^= 1; TMSIO xi = {&x, rd, wr}; assert(!tms_load(&xi).on); }   /* the only record damaged */
  /* From the default, off is stored as generation 1 and persists; an explicit on is stored too. */
  { Disk x = {0}; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(t.on && !t.generation);
    assert(tms_store(&xi, &t, 0) && !t.on && t.generation == 1 && x.writes == 1); TMSStored u = tms_load(&xi); assert(!u.on && u.generation == 1); }
  { Disk x = {0}; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(tms_store(&xi, &t, 1) && t.on && t.generation == 1 && x.writes == 1); }
  { Disk x = {0}; bank(&x, 1, 1, 3); x.n[0] = 5; TMSIO xi = {&x, rd, wr}; assert(tms_load(&xi).on); }
  { Disk x = {0}; bank(&x, 0, 1, 3); x.error[1] = 1; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!t.readable && !t.on && !tms_store(&xi, &t, 0)); }
  // An unreadable bank reads as off whichever bank failed: on (gen 2) then off (gen 3), and the newer bank's read fails; the same
  // with the older bank's read failing; and both failing.
  { Disk x = {0}; bank(&x, 0, 1, 2); bank(&x, 1, 0, 3); x.error[1] = 1; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!t.readable && !t.on && !tms_store(&xi, &t, 1) && !x.writes); }
  { Disk x = {0}; bank(&x, 0, 1, 2); bank(&x, 1, 1, 3); x.error[0] = 1; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!t.readable && !t.on); }
  { Disk x = {0}; bank(&x, 0, 1, 2); x.error[0] = x.error[1] = 1; TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!t.readable && !t.on); }
  // Ambiguous generations read as off and unreadable.
  { Disk x = {0}; bank(&x, 0, 1, 9); bank(&x, 1, 0, 9); TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!t.on && !t.readable); }
  { Disk x = {0}; bank(&x, 0, 1, 9); bank(&x, 1, 1, 9u + 0x80000000u); TMSIO xi = {&x, rd, wr}; assert(!tms_load(&xi).on); }
  // Write faults: false, and the stored state is re-read.
  for (int f = 1; f <= 3; f++) { Disk x = {.fail = f}; bank(&x, 0, 0, 4); TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(!tms_store(&xi, &t, 1)); }
  // Serial wrap.
  { Disk x = {0}; bank(&x, 0, 0, UINT32_MAX); TMSIO xi = {&x, rd, wr}; TMSStored t = tms_load(&xi); assert(tms_store(&xi, &t, 1) && t.generation == 1 && tms_load(&xi).on); }
  assert(!tms_load(NULL).readable && !tms_store(&io, &s, 2));
}

/* The phone's join rule: a track counts only when TRACK and every page it announces arrived with one generation. */
typedef struct { uint32_t gen; bool have_track; TMNRecord track; uint8_t text[3][96]; uint8_t got[3]; } Join;
static bool join(Join *j, const TMNRecord *r) {
  if (r->kind == TMN_STATE) return false;
  if (r->generation != j->gen) { memset(j, 0, sizeof *j); j->gen = r->generation; }
  if (r->kind == TMN_TRACK) { j->have_track = true; j->track = *r; }
  else { unsigned f = r->kind - TMN_TITLE; memcpy(j->text[f] + r->page * 16, r->text, 16); j->got[f] |= (uint8_t)(1u << r->page); }
  if (!j->have_track) return false;
  for (unsigned f = 0; f < 3; f++) if (j->got[f] != (uint8_t)((1u << j->track.text_pages[f]) - 1)) return false;
  return true;
}

static void uplink(void) {
  TMPSnapshot s; memset(&s, 0, sizeof s); TMUState u; memset(&u, 0, sizeof u); TMNRecord r; uint8_t raw[32];
  assert(!tmu_next(&u, &s, 0, false, &r));                                     /* nothing known: nothing sent */
  apply(&s, 2, 2, 0, "A song title that needs two pages", 0); apply(&s, 2, 0, 0, "Artist", 10); apply(&s, 2, 1, 0, "", 20); apply(&s, 2, 3, 0, "200", 30);
  apply(&s, 0, 1, 0, "1,1.0,0", 30);
  assert(!tmu_next(&u, &s, 100, false, &r));                                   /* not settled for 250 ms: only waits */
  Join j; memset(&j, 0, sizeof j); unsigned sent = 0; bool complete = false;
  for (uint32_t t = 300; t < 700; t += 100) for (unsigned k = 0; k < TMU_PER_TICK; k++) if (tmu_next(&u, &s, t, false, &r)) { assert(tmn_encode(raw, &r)); sent++; complete |= join(&j, &r); }
  assert(complete && sent == 1 + 3 + 1 + 0 + 1);                               /* TRACK, 3 title pages, 1 artist, no album, then STATE */
  assert(!memcmp(j.text[0], "A song title that needs two pages", 33) && j.text[0][33] == 0);
  // PlaybackInfo every 200 ms for 60 s, on the extrapolation: no state record at all.
  sent = 0;
  for (uint32_t t = 800; t < 60400; t += 200) { char b[40]; snprintf(b, sizeof b, "1,1.0,%u.%03u", (t - 30) / 1000, (t - 30) % 1000); apply(&s, 0, 1, 0, b, t); while (tmu_next(&u, &s, t, false, &r)) sent++; }
  assert(sent == 0);
  // A seek every 200 ms for 60 s: at most one state record per second.
  sent = 0;
  for (uint32_t t = 60400; t < 120400; t += 200) { char b[40]; snprintf(b, sizeof b, "1,1.0,%u", (t / 200) % 2 ? 5 : 100); apply(&s, 0, 1, 0, b, t); while (tmu_next(&u, &s, t, false, &r)) { assert(r.kind == TMN_STATE); sent++; } }
  assert(sent >= 55 && sent <= 61);
  // Play/pause flapping every 100 ms: still at most one per second.
  sent = 0;
  for (uint32_t t = 120400; t < 130400; t += 100) { apply(&s, 0, 1, 0, (t / 100) % 2 ? "0,0,1" : "1,1,1", t); while (tmu_next(&u, &s, t, false, &r)) sent++; }
  assert(sent <= 11);
  // A query resends the whole set and the state at once.
  tmu_query(&u); sent = 0; memset(&j, 0, sizeof j); complete = false;
  for (unsigned k = 0; k < 20; k++) if (tmu_next(&u, &s, 130400, false, &r)) { sent++; complete |= join(&j, &r); }
  assert(complete && sent == 6);
  // Two generations interleaved and a lost page: the phone never completes a mixed track.
  TMPSnapshot a = s, b = s; apply(&b, 2, 2, 0, "Other", 0);
  TMUState ua = {0}, ub = {0}; TMNRecord ra[10], rb[10]; unsigned na = 0, nb = 0; tmu_query(&ua); tmu_query(&ub);   /* send at once */
  while (na < 10 && tmu_next(&ua, &a, 1000, false, &ra[na])) if (ra[na].kind != TMN_STATE) na++; else break;
  while (nb < 10 && tmu_next(&ub, &b, 1000, false, &rb[nb])) if (rb[nb].kind != TMN_STATE) nb++; else break;
  assert(na == 5 && nb == 3);                                                  /* TRACK, 3 + 1 pages; TRACK, 1 + 1 pages */
  memset(&j, 0, sizeof j); complete = false;
  for (unsigned i = 0; i < na || i < nb; i++) { if (i < na && i != 1) complete |= join(&j, &ra[i]); if (i < nb) complete |= join(&j, &rb[i]) && j.gen == b.track_generation; }
  assert(!complete || j.gen == b.track_generation);
  memset(&j, 0, sizeof j); complete = false; for (unsigned i = 0; i < na; i++) if (i != 2) complete |= join(&j, &ra[i]);
  assert(!complete);                                                           /* one page lost: incomplete */
  // The player goes away (an empty PlaybackInfo) after a playing state went out: one state record with play 0.
  { TMPSnapshot g = s; TMUState ug; memset(&ug, 0, sizeof ug); uint32_t t0 = 200000; tmu_query(&ug);
    apply(&g, 0, 1, 0, "1,1.0,7", t0); while (tmu_next(&ug, &g, t0, false, &r)) {}
    assert(ug.have_sent_state && ug.sent_play == 1);
    apply(&g, 0, 1, 0, "", t0 + 2000); assert(!g.have_state);
    assert(tmu_next(&ug, &g, t0 + 2000, false, &r) && r.kind == TMN_STATE && r.play == 0 && r.rate100 == 0 && !r.flags);
    assert(!tmu_next(&ug, &g, t0 + 9000, false, &r)); }                       /* once */
  // The same with the track strings cleared in the same burst: the empty set goes out, then the play 0 state (fix check N1).
  for (int order = 0; order < 2; order++) {
    TMPSnapshot g; memset(&g, 0, sizeof g); TMUState ug; memset(&ug, 0, sizeof ug); unsigned sets = 0; bool gone = false;
    apply(&g, 2, 2, 0, "Song", 0); apply(&g, 2, 0, 0, "Art", 0); apply(&g, 0, 1, 0, "1,1.0,5", 0);
    for (uint32_t t = 300; t < 5000; t += 100) while (tmu_next(&ug, &g, t, false, &r)) {}
    assert(ug.have_sent_state && ug.sent_play == 1);
    if (order == 0) { apply(&g, 0, 1, 0, "", 5000); apply(&g, 2, 2, 0, "", 5010); apply(&g, 2, 0, 0, "", 5020); }
    else { apply(&g, 2, 2, 0, "", 5000); apply(&g, 2, 0, 0, "", 5010); apply(&g, 0, 1, 0, "", 5020); }
    for (uint32_t t = 5000; t < 20000; t += 100) while (tmu_next(&ug, &g, t, false, &r)) {
      if (r.kind == TMN_TRACK) sets++;
      if (r.kind == TMN_STATE) { assert(sets == 1 && r.generation == g.track_generation && r.play == 0 && !gone); gone = true; } }
    assert(sets == 1 && gone);
  }
  // A correction of a running song (TMU_DRIFT_MS): 400 ms stay here, 500 ms go out at once, and 500 ms more in the same second wait for the next.
  { TMPSnapshot g; memset(&g, 0, sizeof g); TMUState ug; memset(&ug, 0, sizeof ug);
    apply(&g, 2, 2, 0, "Song", 0); apply(&g, 0, 1, 0, "1,1.0,10", 0);
    for (uint32_t t = 300; t < 5000; t += 100) while (tmu_next(&ug, &g, t, false, &r)) {}
    assert(ug.have_sent_state && ug.sent_play == 1 && ug.sent_elapsed == 10000 + ug.sent_tick);   /* at 5000 ms the phone counts 15 s */
    apply(&g, 0, 1, 0, "1,1.0,15.400", 5000); assert(!tmu_next(&ug, &g, 5000, false, &r));
    apply(&g, 0, 1, 0, "1,1.0,15.500", 5000); assert(tmu_next(&ug, &g, 5000, false, &r) && r.kind == TMN_STATE && r.elapsed_ms == 15500);
    assert(!tmu_next(&ug, &g, 5000, false, &r));
    apply(&g, 0, 1, 0, "1,1.0,16.500", 5500); assert(!tmu_next(&ug, &g, 5500, false, &r) && !tmu_next(&ug, &g, 5900, false, &r));
    assert(tmu_next(&ug, &g, 6000, false, &r) && r.kind == TMN_STATE && r.elapsed_ms == 17000 && !tmu_next(&ug, &g, 7000, false, &r)); }
  // The stopped flag goes out once, without a player state.
  TMPSnapshot e; memset(&e, 0, sizeof e); TMUState ue = {0};
  assert(tmu_next(&ue, &e, 5000, true, &r) && r.kind == TMN_STATE && (r.flags & TMN_F_STOPPED) && !tmu_next(&ue, &e, 9000, true, &r));
}

int main(void) {
  playback_forms(); reject_codes(); codec(); op3(); utf8(); parser(); store(); uplink();
  puts("PASS media_codec: TMN1/TMQ1/TMR1/TMC1 codec and carriers, whole-value UTF-8, Entity Update parser, TMS1 banks, uplink rate and join");
  return 0;
}
