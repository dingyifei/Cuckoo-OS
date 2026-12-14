// media_native.c (the LVGL side of TMG24 music) on the host: the counter read (TMQ1 op 2, TMC1 pages) and the counters
// the native block keeps. The read is read-only: answering every page leaves the switch file, the uplink state, the AMS
// state and the rest of the block byte-identical; one reply per request, nothing unasked. The stock world is stubbed:
// files in memory, the link always bonded and connected, the stock checks and word publish as flags.
/* stock_layout.h comes force-included with tests/host_layout.py --flags, as in the firmware build. */
#include "media-v1/media_stock.h"
#include <assert.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// ---- stubs for media_native.c's externs -----------------------------------------------------------------------------------
static uint32_t now_ms = 1000;
uint32_t stream_tick(void) { return now_ms; }
void *stream_memalign(size_t a, size_t n) { (void)a; return malloc(n); }
static bool guard;
bool tb_guard_on(void) { return guard; }
static void *block;
void *lock_media_any(void) { return block; }
static int monitor;
void *nav_monitors(void) { return &monitor; }
void *nav_link(void *m) { return m; }
bool nav_bonded(void *l) { (void)l; return true; }
static int connected = 1;
int nav_connection(unsigned flag) { (void)flag; return connected; }
static uint8_t sent[128][128]; static unsigned sent_len[128], sends; static int send_result;   /* 128: room for every reply this test asks for */
int tdp_rnlink_send(unsigned bus, const uint8_t *p, unsigned n, void *cb) {
  assert(bus == TIO_STOCK_RNLINK_BUSINESS && !cb && n <= 128);
  if (sends < 128) { memcpy(sent[sends], p, n); sent_len[sends] = n; }
  sends++; return send_result;
}
void native_log(unsigned a, unsigned b, unsigned c, unsigned d, const char *f, ...) { (void)a; (void)b; (void)c; (void)d; (void)f; }
// The switch file's two banks in memory (media_files.inc's tap_fs_* calls).
static uint8_t bank[2][32]; static int bank_len[2] = {-1, -1}; static int err;
typedef struct { int b; bool w; size_t pos; } F;
static unsigned opens;
void *tap_fs_fopen(const char *path, const char *mode) {
  opens++;
  int b = strstr(path, "_0.cfg") ? 0 : strstr(path, "_1.cfg") ? 1 : -1; assert(b >= 0);
  if (mode[0] == 'r' && bank_len[b] < 0) { err = 2; return NULL; }
  F *f = calloc(1, sizeof *f); f->b = b; f->w = mode[0] == 'w'; if (f->w) bank_len[b] = 0; return f;
}
size_t tap_fs_fread(void *p, size_t s, size_t n, void *h) { F *f = h; size_t k = s * n, left = (size_t)bank_len[f->b] - f->pos; if (k > left) k = left; memcpy(p, bank[f->b] + f->pos, k); f->pos += k; return k; }
size_t tap_fs_fwrite(const void *p, size_t s, size_t n, void *h) { F *f = h; size_t k = s * n; memcpy(bank[f->b] + f->pos, p, k); f->pos += k; bank_len[f->b] = (int)f->pos; return k; }
int tap_fs_ferror(void *h) { (void)h; return 0; }
int tap_fs_feof(void *h) { F *f = h; return f->pos >= (size_t)bank_len[f->b]; }
int tap_fs_fflush(void *h) { (void)h; return 0; }
int tap_fs_fileno(void *h) { (void)h; return 3; }
int tap_fs_fclose(void *h) { free(h); return 0; }
int tap_fs_fsync(int fd) { (void)fd; return 0; }
int *tap_fs_errno(void) { return &err; }
// The stock checks and the word publish.
static bool literals_ok = true, words_ok = true; static int published;
bool tma_stock_literals(TMAAddr *a) { (void)a; return literals_ok; }
bool tma_words_stock(const TMAAddr *a) { (void)a; return words_ok; }
void tma_words_publish(void *a) { (void)a; published++; }

#include "media-v1/media_native.c"

// ---- helpers -------------------------------------------------------------------------------------------------------------
static uint32_t request = 100;
static void command(TMedia *m, uint8_t op, uint8_t on, bool allowed) {
  TMQCommand q = {.request = ++request, .op = op, .on = on}; uint8_t raw[32], car[74];
  tmq_encode(raw, &q); tms_carrier(car, raw, false); assert(media_native_message(m, car, sizeof car, allowed));
}
// One page: exactly one reply, a TMC1 record for this request and page.
static void page(TMedia *m, unsigned pg, uint32_t words[TMC_WORDS_PER_PAGE], bool allowed) {
  unsigned before = sends; command(m, TMQ_COUNTERS, (uint8_t)pg, allowed); assert(sends == before + 1 && sent_len[before] == 74);
  uint8_t raw[32]; TMCPage c; TMRReply r;
  assert(tms_uncarrier(sent[before], 74, raw, true) && tmc_decode(raw, 32, &c) && !tmr_decode(raw, 32, &r));
  assert(c.request == request && c.page == pg && c.pages == TMC_PAGES);
  memcpy(words, c.words, sizeof c.words);
}
static uint32_t word(TMedia *m, unsigned w) { uint32_t v[TMC_WORDS_PER_PAGE]; page(m, w / TMC_WORDS_PER_PAGE, v, true); return v[w % TMC_WORDS_PER_PAGE]; }
static unsigned byte(uint32_t v, unsigned i) { return (v >> (8 * i)) & 255u; }
static TMedia *boot(void) { TMedia *m = media_boot(); assert(m); block = m; guard = false; return m; }

static uint32_t notify_ms(void *ctx) { return *(uint32_t *)ctx; }

int main(void) {
  // 0. Default on (DESIGN-v2.2.md §F3): no switch file at all. A query before the guard reads the switch: on, live WAITING.
  // The guard's tick installs it (the guard is still the gate) with generation 0, and nothing is written to the disk.
  { assert(bank_len[0] < 0 && bank_len[1] < 0);
    TMedia *d = boot(); int pub = published; command(d, TMQ_QUERY, 0, true);
    uint8_t raw[32]; TMRReply r; assert(tms_uncarrier(sent[sends - 1], 74, raw, true) && tmr_decode(raw, 32, &r));
    assert(r.result == TMR_OK && r.on == 1 && r.live == TMR_LIVE_WAITING && !d->ams.installed);
    now_ms = 29000; media_tick(d, true); assert(!d->ams.installed && published == pub);   /* guard not on yet */
    guard = true; media_tick(d, true); assert(d->ams.installed && published == pub + 1 && d->sw.on && !d->sw.generation);
    assert(byte(word(d, TMC_W_INSTALL), 0) == TMC_INSTALL_DONE && byte(word(d, TMC_W_INSTALL), 3) == 1 && !word(d, TMC_W_SWITCH_GEN));
    assert(byte(word(d, TMC_W_STATE), 0) == TMR_LIVE_INSTALLED && bank_len[0] < 0 && bank_len[1] < 0);   /* no disk write */
    // A boot with no query: the guard's tick reads the default and installs.
    d = boot(); pub = published; media_tick(d, true); assert(!d->ams.installed); guard = true; media_tick(d, true);
    assert(d->ams.installed && published == pub + 1 && bank_len[0] < 0 && bank_len[1] < 0);
    puts("default on: PASS"); now_ms = 1000; published = 0; }   /* the cases below count publishes from 0 */
  // 1. Before the guard: nothing installed; statuses read 0xff (not happened); the switch is not read yet, so live reads off.
  TMedia *m = boot();
  uint32_t w = word(m, TMC_W_INSTALL); assert(byte(w, 0) == TMC_INSTALL_NONE && !byte(w, 1) && !byte(w, 3));
  media_tick(m, true); assert(byte(word(m, TMC_W_INSTALL), 2) == 1);    /* the anchor shows before any install */
  media_tick(m, false); assert(byte(word(m, TMC_W_INSTALL), 2) == 0); media_tick(m, true);
  w = word(m, TMC_W_STATE); assert(byte(w, 0) == TMR_LIVE_OFF && !byte(w, 1) && !byte(w, 2));
  assert(word(m, TMC_W_SUBSCRIBE) == 0x00ffffffu && word(m, TMC_W_WRITES) == 0xffffffffu);
  assert(byte(word(m, TMC_W_FAIL), 2) == 0xff && !byte(word(m, TMC_W_FAIL), 0));
  assert(!word(m, TMC_W_RESULT_MS) && word(m, TMC_W_SEARCH_PASSED) == 0xff000000u);   /* TMG24 (94): no result, no leading completion */
  // Answered whatever the remote's gate (as the query: the gate decides only "on"); one page per request.
  { uint32_t v[TMC_WORDS_PER_PAGE]; page(m, 0, v, false); }
  // 2. The switch stored on, the guard decides: installed, with its ticks.
  command(m, TMQ_SET, 1, true); now_ms = 29500; guard = true; media_tick(m, true);
  assert(published == 1 && m->ams.installed);
  w = word(m, TMC_W_INSTALL); assert(byte(w, 0) == TMC_INSTALL_DONE && byte(w, 1) == 1 && byte(w, 2) == 1 && byte(w, 3) == 1);
  assert(word(m, TMC_W_GUARD_MS) == 29500 && word(m, TMC_W_INSTALL_MS) == 29500);
  w = word(m, TMC_W_STATE); assert(byte(w, 0) == TMR_LIVE_INSTALLED && byte(w, 1) == 1 && !byte(w, 2) && byte(w, 3) == TMA_IDLE);
  assert(word(m, TMC_W_SWITCH_GEN) == m->sw.generation && word(m, TMC_W_NOW_MS) == now_ms);
  // Client-thread counters come through as they are (the AMS core's own test drives them).
  m->ams.cnt.start_fires = 7; m->ams.cnt.fail_site = TMC_FAIL_SEARCH; m->ams.cnt.fail_status = 0x0a; m->ams.cnt.fail_phase = TMA_SEARCH; m->ams.eu = 0x1234;
  m->ams.cnt.ready = 1; now_ms = 30000; media_tick(m, true);   /* the tick stamps the client's READY and failure */
  assert(word(m, TMC_W_START_FIRES) == 7 && word(m, TMC_W_READY_MS) == 30000 && word(m, TMC_W_FAIL_MS) == 30000);
  w = word(m, TMC_W_FAIL); assert(byte(w, 0) == TMC_FAIL_SEARCH && byte(w, 1) == TMA_SEARCH && byte(w, 2) == 0x0a);
  assert((word(m, TMC_W_EVIDENCE_KIND) >> 16) == 0x1234);
  // Two rejected notifications: the first stays, the last and its tick change.
  { TMAStock ops={.now_ms=notify_ms}; uint32_t tick=101;
    const uint8_t short_frame[]={2}, bad_state[]={0,1,0,'4',',','1',',','2'};
    void *ctx=m->ams.stock_ctx; m->ams.stock_ctx=&tick; m->ams.conn=m;
    tma_on_notify(&m->ams,&ops,m,0x1234,short_frame,sizeof short_frame); tick=202;
    tma_on_notify(&m->ams,&ops,m,0x1234,bad_state,sizeof bad_state);
    m->ams.conn=NULL; m->ams.stock_ctx=ctx;
    uint32_t words[4]; page(m,11,words,true);
    assert(words[0]==0x3100ff02 && words[1]==0x0c050100 && words[2]==202 && words[3]==0);
    puts("counter page 11: PASS");
  }
  // P4-resume, words 48 to 51 on page 12 (DESIGN-v2.2.md §4): started | reached READY (16 each, saturating; the core's counts
  // stay full width), the last resume and pause ticks, and the last refused check's bits | refusals (saturating at 255) |
  // phase at the last pause | resumes on this link since READY.
  assert(TMC_W_RESUMES == 48 && TMC_W_RESUME_MS == 49 && TMC_W_PAUSE_MS == 50 && TMC_W_RESUME_BLOCKED == 51);
  { uint32_t v[TMC_WORDS_PER_PAGE]; page(m, 12, v, true); assert(!v[0] && !v[1] && !v[2] && !v[3]); }
  m->ams.cnt.resumes = 70000; m->ams.cnt.resumed_ready = 41; m->ams.cnt.resume_ms = 123456; m->ams.cnt.pause_ms = 120000;
  m->ams.cnt.resume_blocked = TMC_RB_SPACING | TMC_RB_PENDING; m->ams.cnt.resume_refusals = 300; m->ams.cnt.pause_phase = TMA_WRITE_TRACK; m->ams.resumes_run = 2;
  { uint32_t v[TMC_WORDS_PER_PAGE]; page(m, 12, v, true);
    assert(v[0] == (0xffffu | 41u << 16) && v[1] == 123456 && v[2] == 120000 && v[3] == (0x0cu | 255u << 8 | (uint32_t)TMA_WRITE_TRACK << 16 | 2u << 24));
    puts("counter page 12: PASS"); }
  m->ams.cnt.resumes = m->ams.cnt.resumed_ready = m->ams.cnt.resume_ms = m->ams.cnt.pause_ms = m->ams.cnt.resume_refusals = 0;
  m->ams.cnt.resume_blocked = m->ams.cnt.pause_phase = 0; m->ams.resumes_run = 0;
  // TMG24 (94), appended words 38 and 39 on page 9: the AMS result's tick, and the passed count (16 bits, saturating), the busy passes (byte 2) and
  // leading completion's status in the top byte.
  assert(TMC_W_RESULT_MS == 38 && TMC_W_SEARCH_PASSED == 39 && TMC_WORDS == 56 && TMC_PAGES == 14);   /* TMG25 appended words 52 to 55 */
  // TMG24 (102), words 40 to 43 on page 10: the subscribe call's tick, the step latencies (16-bit, saturating; 0xffff = not
  // yet), the overdue count (saturating at 255) with the last overdue phase, and the last overdue tick.
  assert(TMC_W_SUBSCRIBE_MS == 40 && TMC_W_DONE_DELTAS == 41 && TMC_W_PLAYER_OVERDUE == 42 && TMC_W_OVERDUE_MS == 43);
  assert(word(m, TMC_W_SUBSCRIBE_MS) == 0 && word(m, TMC_W_DONE_DELTAS) == 0xffffffffu && word(m, TMC_W_PLAYER_OVERDUE) == 0x0000ffffu && !word(m, TMC_W_OVERDUE_MS));
  m->ams.cnt.subscribe_ms = 21329; m->ams.cnt.subscribe_done_ms = 21329 + 11000; m->ams.cnt.track_done_ms = 21329 + 11000 + 70;
  assert(word(m, TMC_W_SUBSCRIBE_MS) == 21329 && word(m, TMC_W_DONE_DELTAS) == (11000u | 70u << 16) && (word(m, TMC_W_PLAYER_OVERDUE) & 0xffffu) == 0xffffu);
  m->ams.cnt.player_done_ms = 21329 + 11000 + 70 + 65; m->ams.cnt.overdue = 1; m->ams.cnt.overdue_phase = TMA_SUBSCRIBE; m->ams.cnt.overdue_ms = 51329;
  assert(word(m, TMC_W_PLAYER_OVERDUE) == (65u | 1u << 16 | (uint32_t)TMA_SUBSCRIBE << 24) && word(m, TMC_W_OVERDUE_MS) == 51329);
  m->ams.cnt.subscribe_done_ms = 21329 + 70000; m->ams.cnt.track_done_ms = 21329 + 70000 + 0xffff; m->ams.cnt.overdue = 300;   /* saturations */
  assert(word(m, TMC_W_DONE_DELTAS) == 0xffffffffu && ((word(m, TMC_W_PLAYER_OVERDUE) >> 16) & 255u) == 255u);
  m->ams.cnt.subscribe_done_ms = 21329 + 0xfffe; assert((word(m, TMC_W_DONE_DELTAS) & 0xffffu) == 0xfffeu);
  m->ams.cnt.track_done_ms = 21329; assert((word(m, TMC_W_DONE_DELTAS) >> 16) == 0xffffu);   /* track before subscribe: not a latency */
  m->ams.cnt.result_ms = 24270; m->ams.cnt.search_passed = 0x10002u; m->ams.cnt.pre_status = 0;   /* the count saturates at 0xffff */
  assert(word(m, TMC_W_RESULT_MS) == 24270 && word(m, TMC_W_SEARCH_PASSED) == 0x0000ffffu);
  m->ams.cnt.search_passed = 3; m->ams.cnt.pre_status = 0x85; assert(word(m, TMC_W_SEARCH_PASSED) == 0x85000003u);
  m->ams.cnt.pre_completions = 7; m->ams.cnt.ams_results = 9; assert(word(m, TMC_W_COMPLETIONS) == 7);   /* since (93): the leading completions claimed */
  m->ams.cnt.pre_busy = 1; assert(word(m, TMC_W_SEARCH_PASSED) == 0x85010003u); m->ams.cnt.pre_busy = 300; assert(word(m, TMC_W_SEARCH_PASSED) == 0x85ff0003u);   /* passed while busy: byte 2 */
  now_ms = 31000; media_tick(m, true); assert(word(m, TMC_W_FAIL_MS) == 30000);   /* stamped once */

  // 3. Read-only: every page, then the block (but its read count), the AMS state, the uplink state and the switch file
  // are byte-identical, and nothing else was sent.
  // Settle first: whatever an earlier read could have changed idempotently is back to the tick's own state, so a read
  // that touched it would show below (the review's mutants: tmu_query, was_linked).
  now_ms = 32000; media_tick(m, true); assert(!m->up.query && m->was_linked);
  TMedia before = *m; uint8_t banks[2][32]; unsigned opens0 = opens; int lens[2]; memcpy(banks, bank, sizeof bank); memcpy(lens, bank_len, sizeof lens);
  unsigned s0 = sends, reads = m->cnt.reads;
  for (unsigned pg = 0; pg < TMC_PAGES; pg++) { uint32_t v[TMC_WORDS_PER_PAGE]; page(m, pg, v, true); }
  assert(sends == s0 + TMC_PAGES && m->cnt.reads == reads + TMC_PAGES);
  assert(!memcmp(&before.ams, &m->ams, sizeof m->ams) && !memcmp(&before.up, &m->up, sizeof m->up) && !memcmp(&before.sw, &m->sw, sizeof m->sw));
  before.cnt.reads = m->cnt.reads; assert(!memcmp(&before, m, sizeof *m));
  assert(!memcmp(banks, bank, sizeof bank) && !memcmp(lens, bank_len, sizeof lens) && opens == opens0);   /* no switch file read or write */
  // A page past the end is not a counter request: dropped as ours, no reply, nothing changed.
  { TMQCommand q = {.request = 5, .op = TMQ_COUNTERS, .on = TMC_PAGES}; uint8_t raw[32], car[74]; tmq_encode(raw, &q); tms_carrier(car, raw, false);
    unsigned s1 = sends; assert(media_native_message(m, car, sizeof car, true) && sends == s1); }

  // TMQ1 op 3 (TMG25 remote commands) decodes now, but this block has no handler yet: dropped as ours, no reply, and the
  // switch, the AMS state and the uplink are untouched (an op 3 must never read as a switch Off).
  { TMQCommand q = {.request = 77, .op = TMQ_REMOTE, .command = TMQ_RC_PAUSE, .origin = TMQ_FROM_LENS}; uint8_t raw[32], car[74];
    tmq_encode(raw, &q); tms_carrier(car, raw, false); TMedia keep = *m; unsigned s1 = sends;
    assert(media_native_message(m, car, sizeof car, true) && sends == s1 && !memcmp(&keep, m, sizeof *m)); }

  // 4. Switch off: its reason, phase and tick are stored before the flag; the first cause stays.
  now_ms = 40000; command(m, TMQ_SET, 0, true); assert(m->ams.disabled);
  w = word(m, TMC_W_FAIL); assert(byte(w, 3) == TMC_OFF_SWITCH && word(m, TMC_W_OFF_MS) == 40000 && (word(m, TMC_W_OFF_PHASE) & 255u) == TMA_IDLE);
  media_tick(m, false); assert(byte(word(m, TMC_W_FAIL), 3) == TMC_OFF_SWITCH);
  // A displaced anchor on another boot.
  m = boot(); command(m, TMQ_SET, 1, true); guard = true; now_ms = 50000; media_tick(m, true); assert(m->ams.installed);
  now_ms = 50250; media_tick(m, false); assert(m->ams.disabled && byte(word(m, TMC_W_FAIL), 3) == TMC_OFF_ANCHOR && word(m, TMC_W_OFF_MS) == 50250);
  assert(!byte(word(m, TMC_W_INSTALL), 2));   /* anchor absent this tick */

  // 5. Refused installs say which check failed.
  literals_ok = false; m = boot(); guard = true; media_tick(m, true); assert(byte(word(m, TMC_W_INSTALL), 0) == TMC_INSTALL_REFUSED_LITERALS && byte(word(m, TMC_W_STATE), 0) == TMR_LIVE_REFUSED);
  literals_ok = true; words_ok = false; m = boot(); guard = true; media_tick(m, true); assert(byte(word(m, TMC_W_INSTALL), 0) == TMC_INSTALL_REFUSED_WORDS);
  words_ok = true;

  // 6. The uplink: records sent by kind, sends the link refused, and a snapshot write in progress.
  m = boot(); guard = true; media_tick(m, true); assert(m->ams.installed && m->sw.on);
  m->ams.snap.have_state = true; m->ams.snap.play = TMN_PLAY_PLAYING; m->ams.phase = TMA_READY;
  tmu_query(&m->up); now_ms = 60000; unsigned s2 = sends; media_tick(m, true); unsigned records = sends - s2; assert(records >= 1);
  unsigned total = 0; for (unsigned k = TMC_W_SENT_STATE; k <= TMC_W_SENT_TRACK; k++) total += word(m, k);
  assert(total == records && word(m, TMC_W_SENT_STATE) >= 1 && !word(m, TMC_W_SEND_FAILS));
  send_result = -1; tmu_query(&m->up); now_ms = 61000; s2 = sends; media_tick(m, true); unsigned refused = sends - s2; send_result = 0;
  assert(refused >= 1 && word(m, TMC_W_SEND_FAILS) == refused);
  total = 0; for (unsigned k = TMC_W_SENT_STATE; k <= TMC_W_SENT_TRACK; k++) total += word(m, k); assert(total == records);   /* refused sends are not counted as sent */
  // Stock tdp_rnlink_send returns the u16 sequence id (0..65535) on success and a negative errno on failure
  // (DEVICE-RESULT-1, CHECK §7): a positive id is a send, not a failure; -107 (not connected) is a failure.
  { unsigned fails = word(m, TMC_W_SEND_FAILS); send_result = 0x1234; tmu_query(&m->up); now_ms = 61500; s2 = sends; media_tick(m, true);
    unsigned ided = sends - s2; send_result = 0; assert(ided >= 1 && word(m, TMC_W_SEND_FAILS) == fails);
    unsigned t2 = 0; for (unsigned k = TMC_W_SENT_STATE; k <= TMC_W_SENT_TRACK; k++) t2 += word(m, k); assert(t2 == records + ided);
    send_result = -107; tmu_query(&m->up); now_ms = 61800; s2 = sends; media_tick(m, true); unsigned errs = sends - s2; send_result = 0;
    assert(errs >= 1 && word(m, TMC_W_SEND_FAILS) == fails + errs);
    t2 = 0; for (unsigned k = TMC_W_SENT_STATE; k <= TMC_W_SENT_TRACK; k++) t2 += word(m, k); assert(t2 == records + ided);
    records += ided; }
  m->ams.seq = 1; now_ms = 62000; media_tick(m, true); m->ams.seq = 2;
  assert(word(m, TMC_W_SNAPSHOT_BUSY) == 1);

  puts("PASS media_native: TMQ1 op 2 counter pages (one reply each, read-only: block, AMS, uplink and switch file unchanged), install, switch-off and anchor reasons, uplink counts");
  return 0;
}
