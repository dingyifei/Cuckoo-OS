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
void *lock_media_ui(void) { return block; }   /* the LVGL thread's way to the same block: also there while the lock's anchor is displaced */
static int monitor;
void *nav_monitors(void) { return &monitor; }
void *nav_link(void *m) { return m; }
bool nav_bonded(void *l) { (void)l; return true; }
static int connected = 1, iap2;   /* stock's link bits: connected at all, and the iPhone's iAP2 session (sends then go over Bluetooth Classic) */
static void (*link_hook)(void);   /* run once inside the next link check: the client thread preempting LVGL there */
int nav_connection(unsigned flag) { if (flag == TIO_STOCK_LINK_IAP2) return iap2; assert(flag == TIO_STOCK_LINK_CONNECTED); if (link_hook) { void (*h)(void) = link_hook; link_hook = NULL; h(); } return connected; }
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
// TMG25: the control-queue post (media_stock.c tma_ctl_post on the device). The test runs the control thread itself
// (tma_rc_run with the fake stock below) where it wants the post to be taken.
static unsigned posts; static uint8_t post_code; static int post_ret;
// TMG25: the Music page's feedback (music_service.c on the device): which command it was asked to show.
static unsigned feedbacks; static unsigned feedback_cmd = 0xee;
void tm_feedback_remote(unsigned command) { feedbacks++; feedback_cmd = command; }
// The wake-up measurement: stock's screen flag, as the lock tick reads it.
static bool screen_on = true;
bool focus_screen_on(void) { return screen_on; }
int tma_ctl_post(uint8_t code) { posts++; post_code = code; return post_ret; }
bool tma_stock_literals(TMAAddr *a) { (void)a; return literals_ok; }
bool tma_words_stock(const TMAAddr *a) { (void)a; return words_ok; }
void tma_words_publish(void *a) { (void)a; published++; }
void notif_gone_link_down(void) {}   // notif-v1/notif_gone.c, tested by media_ams_test.c
void notif_gone_link_unseen(void) {}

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

static TMNRecord uplinked(unsigned i) { uint8_t raw[32]; TMNRecord r; assert(i < sends && i < 128 && tmn_unuplink(sent[i], sent_len[i], raw) && tmn_decode(raw, 32, &r)); return r; }

static uint32_t notify_ms(void *ctx) { return *(uint32_t *)ctx; }

// ---- TMG25 remote commands -------------------------------------------------------------------------------------------------
static int conn_a, conn_b; static int busy_byte; static int lock_ret; static unsigned locks, unlocks; static int write_ret; static unsigned writes;
static void *write_conn; static uint16_t write_handle; static uint8_t write_byte;
static int rc_busy(void *ctx, void *conn) { (void)ctx; return conn == &conn_a || conn == &conn_b ? busy_byte : -1; }
static unsigned lock_tries; static uint32_t lock_wait;   /* lock_wait: ms the next lock waits for ANCS's mutex */
static int rc_lock(void *ctx) { (void)ctx; lock_tries++; now_ms += lock_wait; lock_wait = 0; if (!lock_ret) locks++; return lock_ret; }   /* locks: the ones granted */
static void rc_unlock(void *ctx) { (void)ctx; unlocks++; }
static int rc_write(void *ctx, void *conn, uint16_t h, const uint8_t *d, uint16_t n) { (void)ctx; assert(n == 1 && locks == unlocks + 1); writes++; write_conn = conn; write_handle = h; write_byte = d[0]; return write_ret; }
static uint32_t rc_now(void *ctx) { (void)ctx; return now_ms; }
static void rc_restore(void *ctx, unsigned mask) { (void)ctx; (void)mask; }
static const TMAStock rc_stock = {.write = rc_write, .ancs_busy = rc_busy, .restore = rc_restore, .now_ms = rc_now, .lock = rc_lock, .unlock = rc_unlock};
enum { RCH = 0x42 };
// A block whose AMS is installed and READY on conn_a with a Remote Command handle (what the discover chain leaves).
static TMedia *rc_ready(void) {
  TMedia *m = boot(); guard = true; media_tick(m, true); assert(m->ams.installed);
  m->ams.phase = TMA_READY; m->ams.rc = RCH; m->ams.eu = 0x45; m->ams.conn = &conn_a; m->ams.generation = 3; m->ams.rc_sub = 2;
  busy_byte = 0; lock_ret = 0; write_ret = 0; post_ret = 0; connected = 1;
  sends = 0; return m;                                /* a fresh send log per case: it holds 128 */
}
static uint32_t rq = 5000;
static void op3_send(TMedia *m, uint32_t request, uint8_t command, uint8_t origin, bool allowed) {
  TMQCommand q = {.request = request, .op = TMQ_REMOTE, .command = command, .origin = origin}; uint8_t raw[32], car[74];
  tmq_encode(raw, &q); tms_carrier(car, raw, false); assert(media_native_message(m, car, sizeof car, allowed));
}
// The one op 3 reply sent since `before` (a tick may also send the uplink's records): decoded, for this request, command
// and origin. Exactly one.
static TMRReply op3_reply(unsigned before, uint32_t request, uint8_t command, uint8_t origin) {
  assert(sends > before && sends <= 128);
  unsigned found = 0; TMRReply r = {0};
  for (unsigned i = before; i < sends; i++) {
    uint8_t raw[32]; TMRReply x;
    if (sent_len[i] == 74 && tms_uncarrier(sent[i], 74, raw, true) && tmr_decode(raw, 32, &x) && x.op == TMQ_REMOTE) { found++; r = x; }
  }
  assert(found == 1 && r.request == request && r.command == command && r.origin == origin);
  return r;
}
// No op 3 reply since `before`.
static void op3_none(unsigned before) {
  for (unsigned i = before; i < sends; i++) { uint8_t raw[32]; TMRReply x; assert(!(tms_uncarrier(sent[i], sent_len[i], raw, true) && tmr_decode(raw, 32, &x) && x.op == TMQ_REMOTE)); }
}
static TMedia *late_m;
static void late_completion(void) { assert(tma_on_write(&late_m->ams, &rc_stock, &conn_a, 0, RCH) == TMA_CLAIM); }   /* the iPhone's answer to the old write */
// One phone command written and accepted: its OK reply.
static void op3_done(TMedia *m, uint32_t request, uint8_t command) {
  unsigned s0 = sends, w0 = writes; op3_send(m, request, command, TMQ_FROM_LENS, true); tma_rc_run(&m->ams, &rc_stock); assert(writes == w0 + 1);
  assert(tma_on_write(&m->ams, &rc_stock, &conn_a, 0, RCH) == TMA_CLAIM); media_tick(m, true);
  assert(op3_reply(s0, request, command, TMQ_FROM_LENS).result == TMR_OK);
}
static void remote_commands(void) {
  // Probe: answered OK whatever the state, never posted, never acted on; before install the flags say nothing is found.
  { TMedia *m = boot(); sends = 0; unsigned s0 = sends, p0 = posts;
    op3_send(m, ++rq, TMQ_RC_PROBE, 0, false); TMRReply r = op3_reply(s0, rq, TMQ_RC_PROBE, 0);
    assert(r.result == TMR_OK && !r.flags && r.live == live(m) && !m->ams.installed && posts == p0);
    m = rc_ready(); s0 = sends; op3_send(m, ++rq, TMQ_RC_PROBE, 0, true); r = op3_reply(s0, rq, TMQ_RC_PROBE, 0);
    assert(r.result == TMR_OK && r.flags == TMR_RC_FOUND && r.live == TMR_LIVE_RUNNING && !r.supported && posts == p0 && !m->rc.awaiting);
    puts("op 3 probe: PASS"); }
  // Not ready: each gate alone, answered at once with its TMR_WHY_* bit, nothing posted.
  { struct { unsigned why; } cases[] = {{TMR_WHY_INSTALL}, {TMR_WHY_DISABLED}, {TMR_WHY_PHASE}, {TMR_WHY_NO_RC}, {TMR_WHY_LINK}};
    for (unsigned k = 0; k < 5; k++) {
      TMedia *m = rc_ready();
      if (cases[k].why == TMR_WHY_INSTALL) { m = boot(); guard = false; media_tick(m, true); assert(!m->ams.installed); sends = 0; }
      if (cases[k].why == TMR_WHY_DISABLED) tma_disable(&m->ams);
      if (cases[k].why == TMR_WHY_PHASE) m->ams.phase = TMA_WRITE_PLAYER;
      if (cases[k].why == TMR_WHY_NO_RC) m->ams.rc = 0;
      if (cases[k].why == TMR_WHY_LINK) connected = 0;
      unsigned s0 = sends, p0 = posts; op3_send(m, ++rq, TMQ_RC_PAUSE, TMQ_FROM_LENS, true);
      TMRReply r = op3_reply(s0, rq, TMQ_RC_PAUSE, TMQ_FROM_LENS);
      unsigned want = cases[k].why == TMR_WHY_INSTALL ? (TMR_WHY_INSTALL | TMR_WHY_PHASE | TMR_WHY_NO_RC) : cases[k].why;
      assert(r.result == TMR_NOT_READY && r.status == want && posts == p0 && !m->rc.awaiting);
      connected = 1; }
    puts("op 3 not ready: PASS"); }
  // The whole path, allowed() false (a lens key with the glasses folded): one post whose code is the ticket, no reply yet; the
  // control thread writes the one byte on the Remote Command handle under ANCS's mutex; no reply until the iPhone answers;
  // its answer (claimed on the client thread) gives the reply on the next tick.
  { TMedia *m = rc_ready(); unsigned s0 = sends, p0 = posts, w0 = writes; now_ms = 70000;
    op3_send(m, ++rq, TMQ_RC_PAUSE, TMQ_FROM_LENS, false); uint32_t req = rq;
    assert(posts == p0 + 1 && post_code == m->rc.ticket && m->rc.awaiting && sends == s0 && m->ams.rc_box);
    now_ms += 3; tma_rc_run(&m->ams, &rc_stock);
    assert(writes == w0 + 1 && write_conn == &conn_a && write_handle == RCH && write_byte == TMQ_RC_PAUSE && locks == unlocks && !m->ams.rc_box);
    assert(m->ams.rc_pending && TMA_RC_A(m->ams.rc_ctl) == TMA_RC_SENT && m->ams.xcnt.handoff_ms == 3);
    now_ms += 250; media_tick(m, true); assert(sends == s0 && m->rc.awaiting);   /* written, no answer yet: no reply */
    assert(tma_on_write(&m->ams, &rc_stock, &conn_a, 0, RCH) == TMA_CLAIM && !m->ams.rc_pending);
    unsigned s1 = sends; now_ms += 250; media_tick(m, true);
    unsigned replies = 0, at = 0; uint8_t raw[32]; TMRReply r;   /* the tick also sends the uplink's records: pick the op 3 reply */
    for (unsigned i = s1; i < sends; i++) if (tms_uncarrier(sent[i], sent_len[i], raw, true) && tmr_decode(raw, 32, &r) && r.op == TMQ_REMOTE) { replies++; at = i;
      assert(r.request == req && r.result == TMR_OK && r.status == 0 && r.command == TMQ_RC_PAUSE && r.origin == TMQ_FROM_LENS && r.flags == TMR_RC_FOUND && r.live == TMR_LIVE_RUNNING); }
    assert(replies == 1 && !m->rc.awaiting && !feedbacks);   /* a lens key's command: its press showed the feedback */
    // A retry of that request: the same reply again, byte for byte, and nothing posted or written.
    unsigned s2 = sends, p2 = posts, w2 = writes; op3_send(m, req, TMQ_RC_PAUSE, TMQ_FROM_LENS, true);
    assert(sends == s2 + 1 && posts == p2 && writes == w2 && sent_len[s2] == 74 && !memcmp(sent[s2], sent[at], 74));
    // Counter words 52..55: the handle, one write, one completion, the last status 0 and the 3 ms hand-off.
    uint32_t v[TMC_WORDS_PER_PAGE]; page(m, 13, v, true);
    assert((v[0] & 0xffffu) == RCH && byte(v[0], 2) == 0xff && byte(v[0], 3) == 0xff && byte(v[2], 0) == 1 && byte(v[2], 1) == 1 && byte(v[3], 0) == 0 && byte(v[3], 1) == 3);
    m->ams.rcnt.find = 0; m->ams.rcnt.sub_status = 0x11; assert(word(m, TMC_W_RC) == (RCH | 0x11u << 24));   /* the core's two statuses, as they are (RC9) */
    puts("op 3 written and answered: PASS"); }
  // The iPhone refuses the write (an ATT error): WRITE_FAILED with that status. AMS stays READY and on.
  { TMedia *m = rc_ready(); unsigned s0 = sends; op3_send(m, ++rq, TMQ_RC_NEXT, TMQ_FROM_PHONE, true); uint32_t req = rq;
    tma_rc_run(&m->ams, &rc_stock); assert(tma_on_write(&m->ams, &rc_stock, &conn_a, 0xa0, RCH) == TMA_CLAIM); media_tick(m, true);
    TMRReply r = op3_reply(s0, req, TMQ_RC_NEXT, TMQ_FROM_PHONE); assert(r.result == TMR_WRITE_FAILED && r.status == 0xa0 && !m->ams.disabled && m->ams.phase == TMA_READY);
    assert(!feedbacks);   /* refused by the iPhone: nothing on the lens */
    // A phone button's command the iPhone accepts: the Music page is asked to show it, once.
    s0 = sends; op3_send(m, ++rq, TMQ_RC_PREVIOUS, TMQ_FROM_PHONE, true); req = rq;
    tma_rc_run(&m->ams, &rc_stock); assert(tma_on_write(&m->ams, &rc_stock, &conn_a, 0, RCH) == TMA_CLAIM); media_tick(m, true);
    r = op3_reply(s0, req, TMQ_RC_PREVIOUS, TMQ_FROM_PHONE); assert(r.result == TMR_OK && feedbacks == 1 && feedback_cmd == TMQ_RC_PREVIOUS);
    feedbacks = 0;
    puts("op 3 ATT error: PASS"); }
  // Busy: a second command while one waits is answered BUSY at once; so is one while an earlier write is still unanswered.
  { TMedia *m = rc_ready(); op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_LENS, true); const uint32_t play = rq; const uint8_t play_ticket = m->rc.ticket;
    unsigned s0 = sends, p0 = posts;
    op3_send(m, ++rq, TMQ_RC_PAUSE, TMQ_FROM_LENS, true); TMRReply r = op3_reply(s0, rq, TMQ_RC_PAUSE, TMQ_FROM_LENS);
    assert(r.result == TMR_BUSY && posts == p0 && m->rc.awaiting);
    // No answer within TMR_RC_REPLY_MS after the write: NO_ANSWER; the write stays pending, so a newer command is BUSY.
    tma_rc_run(&m->ams, &rc_stock); unsigned s1 = sends; now_ms += TMR_RC_REPLY_MS - 1; media_tick(m, true); assert(sends == s1);
    now_ms += 1; media_tick(m, true); r = op3_reply(s1, play, TMQ_RC_PLAY, TMQ_FROM_LENS); assert(r.result == TMR_NO_ANSWER && m->ams.rc_pending && m->rc.late);
    s1 = sends; op3_send(m, ++rq, TMQ_RC_NEXT, TMQ_FROM_LENS, true); const uint32_t next = rq;
    r = op3_reply(s1, next, TMQ_RC_NEXT, TMQ_FROM_LENS); assert(r.result == TMR_BUSY && posts == p0 && m->rc.late);
    // TMG25 addendum, a late completion arriving after a newer command: it pairs with the Play's write (the only one
    // outstanding: the Next was never posted), and the next tick sends one TMR_LATE for the Play's request with the
    // iPhone's status. The Next's BUSY stays the reply a retry of the Next gets.
    assert(tma_on_write(&m->ams, &rc_stock, &conn_a, 0, RCH) == TMA_CLAIM && !m->ams.rc_pending);
    assert((m->ams.rc_done >> 31) && TMA_RC_TICKET(m->ams.rc_done) == play_ticket && m->ams.rcnt.unasked == 0);
    s1 = sends; now_ms += 250; media_tick(m, true); r = op3_reply(s1, play, TMQ_RC_PLAY, TMQ_FROM_LENS);
    assert(r.result == TMR_LATE && r.status == 0 && r.flags == TMR_RC_FOUND && !m->rc.late);
    s1 = sends; now_ms += 250; media_tick(m, true);   /* once */
    op3_none(s1);
    s1 = sends; unsigned p1 = posts; op3_send(m, next, TMQ_RC_NEXT, TMQ_FROM_LENS, true);
    r = op3_reply(s1, next, TMQ_RC_NEXT, TMQ_FROM_LENS); assert(r.result == TMR_BUSY && posts == p1);
    // The command after that is written and answered on its own ticket: OK for it, nothing more for the Play.
    s1 = sends; op3_send(m, ++rq, TMQ_RC_PAUSE, TMQ_FROM_LENS, true); tma_rc_run(&m->ams, &rc_stock);
    assert(TMA_RC_TICKET(m->ams.rc_ctl) != play_ticket && tma_on_write(&m->ams, &rc_stock, &conn_a, 0, RCH) == TMA_CLAIM);
    now_ms += 250; media_tick(m, true); r = op3_reply(s1, rq, TMQ_RC_PAUSE, TMQ_FROM_LENS); assert(r.result == TMR_OK && !m->rc.late);
    puts("op 3 busy, no answer, late completion after a newer command: PASS"); }
  // TMG25 addendum: the late outcome goes out before a new command is posted, even when no tick ran in between; an ATT
  // error arrives as it came (0xa0 here; the device reports AMS's 0xA0-0xA2 as 0x85).
  { TMedia *m = rc_ready(); op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_PHONE, true); const uint32_t play = rq; tma_rc_run(&m->ams, &rc_stock);
    unsigned s1 = sends; now_ms += TMR_RC_REPLY_MS; media_tick(m, true); TMRReply r = op3_reply(s1, play, TMQ_RC_PLAY, TMQ_FROM_PHONE); assert(r.result == TMR_NO_ANSWER);
    assert(tma_on_write(&m->ams, &rc_stock, &conn_a, 0xa0, RCH) == TMA_CLAIM);
    s1 = sends; unsigned p1 = posts; op3_send(m, ++rq, TMQ_RC_NEXT, TMQ_FROM_PHONE, true);
    r = op3_reply(s1, play, TMQ_RC_PLAY, TMQ_FROM_PHONE); assert(r.result == TMR_LATE && r.status == 0xa0 && posts == p1 + 1 && m->rc.awaiting && !m->rc.late);
    tma_rc_run(&m->ams, &rc_stock); assert(tma_on_write(&m->ams, &rc_stock, &conn_a, 0, RCH) == TMA_CLAIM);
    s1 = sends; now_ms += 250; media_tick(m, true); r = op3_reply(s1, rq, TMQ_RC_NEXT, TMQ_FROM_PHONE); assert(r.result == TMR_OK);
    feedbacks = 0;   /* the Next's OK asked the page (a phone button); the LATE did not */
    puts("op 3 late outcome before a new post: PASS"); }
  // The same write completes while LVGL is inside rc_command for the newer command: after its first look for a late outcome
  // and before its BUSY check (here from the link check between them). Still one TMR_LATE for the Play, before the Next's post.
  { TMedia *m = rc_ready(); op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_LENS, true); const uint32_t play = rq; tma_rc_run(&m->ams, &rc_stock);
    now_ms += TMR_RC_REPLY_MS; media_tick(m, true); assert(m->rc.late && m->ams.rc_pending);
    unsigned s1 = sends, p1 = posts; late_m = m; link_hook = late_completion; op3_send(m, ++rq, TMQ_RC_NEXT, TMQ_FROM_LENS, true);
    assert(!link_hook && posts == p1 + 1 && m->rc.awaiting && !m->rc.late);
    TMRReply r = op3_reply(s1, play, TMQ_RC_PLAY, TMQ_FROM_LENS); assert(r.result == TMR_LATE && r.status == 0);
    tma_rc_run(&m->ams, &rc_stock); late_completion(); s1 = sends; now_ms += 250; media_tick(m, true);
    r = op3_reply(s1, rq, TMQ_RC_NEXT, TMQ_FROM_LENS); assert(r.result == TMR_OK);
    puts("op 3 late outcome inside a new command: PASS"); }
  // An older request sent again: one of the last 8 that reached the post and not the newest answered one is answered STALE with
  // TMR_STALE_OLDER and never posted; the newest one's retry still gets its own reply. Past 8 posts an id is forgotten.
  { TMedia *m = rc_ready(); const uint32_t next = ++rq, pause = ++rq; op3_done(m, next, TMQ_RC_NEXT); op3_done(m, pause, TMQ_RC_PAUSE);
    const uint32_t refused = m->cnt.rc_refused; unsigned s0 = sends, p0 = posts, w0 = writes; op3_send(m, next, TMQ_RC_NEXT, TMQ_FROM_LENS, true);
    TMRReply r = op3_reply(s0, next, TMQ_RC_NEXT, TMQ_FROM_LENS); assert(r.result == TMR_STALE && r.status == TMR_STALE_OLDER && m->cnt.rc_refused == refused + 1);
    tma_rc_run(&m->ams, &rc_stock); assert(posts == p0 && writes == w0 && !m->rc.awaiting);
    s0 = sends; op3_send(m, pause, TMQ_RC_PAUSE, TMQ_FROM_LENS, true); r = op3_reply(s0, pause, TMQ_RC_PAUSE, TMQ_FROM_LENS); assert(r.result == TMR_OK && posts == p0);
    // While another command is in flight: the same answer, and that command keeps its own reply.
    op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_LENS, true); s0 = sends; p0 = posts; op3_send(m, next, TMQ_RC_NEXT, TMQ_FROM_LENS, true);
    r = op3_reply(s0, next, TMQ_RC_NEXT, TMQ_FROM_LENS); assert(r.result == TMR_STALE && r.status == TMR_STALE_OLDER && posts == p0 && m->rc.awaiting && m->rc.request == rq);
    tma_rc_run(&m->ams, &rc_stock); late_m = m; late_completion(); s0 = sends; media_tick(m, true); assert(op3_reply(s0, rq, TMQ_RC_PLAY, TMQ_FROM_LENS).result == TMR_OK);
    // The edge of the ring: after the 7th newer post the id is still known, after the 8th it is not.
    for (unsigned k = 2; k < 7; k++) op3_done(m, ++rq, TMQ_RC_PLAY);
    sends = 0; p0 = posts; op3_send(m, next, TMQ_RC_NEXT, TMQ_FROM_LENS, true); assert(posts == p0 && op3_reply(0, next, TMQ_RC_NEXT, TMQ_FROM_LENS).status == TMR_STALE_OLDER);
    op3_done(m, ++rq, TMQ_RC_PLAY); op3_done(m, next, TMQ_RC_NEXT);
    puts("op 3 older request: PASS"); }
  // An id answered at once was never posted, so it is not remembered: after a newer command the same id is posted and written.
  { for (unsigned k = 0; k < 4; k++) {
      TMedia *m = rc_ready(); const uint32_t id = ++rq; unsigned s0 = sends, p0 = posts; uint32_t other = 0;
      if (k == 0) m->ams.phase = TMA_WRITE_PLAYER;
      if (k == 1) m->ams.rc_list = TMA_RC_KNOWN | 0x3u;
      if (k == 2) post_ret = -1;
      if (k == 3) { op3_send(m, other = ++rq, TMQ_RC_PLAY, TMQ_FROM_LENS, true); p0 = posts; }
      op3_send(m, id, TMQ_RC_NEXT, TMQ_FROM_LENS, true); TMRReply r = op3_reply(s0, id, TMQ_RC_NEXT, TMQ_FROM_LENS);
      assert(r.result == (k == 1 ? TMR_UNSUPPORTED : k == 3 ? TMR_BUSY : TMR_NOT_READY) && posts == p0 + (k == 2));
      m->ams.phase = TMA_READY; m->ams.rc_list = 0; post_ret = 0;
      if (k == 3) { tma_rc_run(&m->ams, &rc_stock); late_m = m; late_completion(); s0 = sends; media_tick(m, true); assert(op3_reply(s0, other, TMQ_RC_PLAY, TMQ_FROM_LENS).result == TMR_OK); }
      else op3_done(m, ++rq, TMQ_RC_PLAY);
      op3_done(m, id, TMQ_RC_NEXT); }
    puts("op 3 refused id stays retryable: PASS"); }
  // A write the iPhone never answers: the Bluetooth core ends it 30 s after it went out, as an answer with status 1. Until then a
  // newer command is BUSY; then one TMR_LATE goes out and commands are taken again, on the same link.
  { TMedia *m = rc_ready(); op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_LENS, true); const uint32_t play = rq; tma_rc_run(&m->ams, &rc_stock);
    now_ms += TMR_RC_REPLY_MS; media_tick(m, true); assert(m->rc.late); now_ms += 28000; media_tick(m, true);
    unsigned s1 = sends; op3_send(m, ++rq, TMQ_RC_NEXT, TMQ_FROM_LENS, true); assert(op3_reply(s1, rq, TMQ_RC_NEXT, TMQ_FROM_LENS).result == TMR_BUSY);
    now_ms += 1000; assert(tma_on_write(&m->ams, &rc_stock, &conn_a, 1, RCH) == TMA_CLAIM); s1 = sends; media_tick(m, true);
    TMRReply r = op3_reply(s1, play, TMQ_RC_PLAY, TMQ_FROM_LENS); assert(r.result == TMR_LATE && r.status == 1 && !m->ams.rc_pending && m->ams.phase == TMA_READY && !m->ams.cnt.link_fails);
    op3_done(m, ++rq, TMQ_RC_NEXT);
    puts("op 3 no answer for 30 s: PASS"); }
  // TMG25 addendum: no TMR_LATE when the link drops first (the write is cleared with no answer), and none for a command
  // the next post overtook.
  { TMedia *m = rc_ready(); op3_send(m, ++rq, TMQ_RC_PAUSE, TMQ_FROM_LENS, true); const uint32_t pause = rq; tma_rc_run(&m->ams, &rc_stock);
    unsigned s1 = sends; now_ms += TMR_RC_REPLY_MS; media_tick(m, true); TMRReply r = op3_reply(s1, pause, TMQ_RC_PAUSE, TMQ_FROM_LENS); assert(r.result == TMR_NO_ANSWER);
    tma_on_disconnect(&m->ams, &rc_stock, &conn_a); assert(!m->ams.rc_pending && m->rc.late);
    s1 = sends; now_ms += 250; media_tick(m, true); assert(!m->rc.late);
    op3_none(s1);
    m = rc_ready(); op3_send(m, ++rq, TMQ_RC_PAUSE, TMQ_FROM_LENS, true); m->ams.rc_box = 0;   /* the control thread took it and is held up */
    s1 = sends; now_ms += TMR_RC_REPLY_MS; media_tick(m, true); r = op3_reply(s1, rq, TMQ_RC_PAUSE, TMQ_FROM_LENS); assert(r.result == TMR_NO_ANSWER && m->rc.late);
    op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_LENS, true); assert(m->rc.awaiting && !m->rc.late);
    puts("op 3 no late reply after a disconnect or a newer post: PASS"); }
  // TMG25 addendum: the control thread took the command but refused it after the NO_ANSWER (held up past the stale bound),
  // or its call refused the write: TMR_LATE with 0xff, or with the call's return. Nothing is written in the first case.
  { for (unsigned k = 0; k < 2; k++) {
      TMedia *m = rc_ready(); op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_LENS, true); const uint32_t req = rq; const uint32_t box = m->ams.rc_box; m->ams.rc_box = 0;
      unsigned s1 = sends, w0 = writes; now_ms += TMR_RC_REPLY_MS; media_tick(m, true); TMRReply r = op3_reply(s1, req, TMQ_RC_PLAY, TMQ_FROM_LENS);
      assert(r.result == TMR_NO_ANSWER && m->rc.late);
      if (k == 0) { m->ams.rc_box = box; now_ms += 1; }   /* now older than TMR_RC_STALE_MS */
      else { m->ams.rc_box = TMA_BOX(m->rc.ticket, TMA_BOX_GEN(box), TMQ_RC_PLAY, now_ms); write_ret = 0x11; }
      tma_rc_run(&m->ams, &rc_stock); write_ret = 0; assert(writes == w0 + k && !m->ams.rc_pending);
      s1 = sends; now_ms += 250; media_tick(m, true); r = op3_reply(s1, req, TMQ_RC_PLAY, TMQ_FROM_LENS);
      assert(r.result == TMR_LATE && r.status == (k == 0 ? 0xff : 0x11) && !m->rc.late); }
    puts("op 3 late refusal on the control thread: PASS"); }
  // Stale: the control thread never takes the post: at TMR_RC_REPLY_MS LVGL takes the box back (STALE: never written); a
  // late run then finds the mailbox empty and writes nothing. And a run that comes after TMR_RC_STALE_MS drops it itself.
  { TMedia *m = rc_ready(); unsigned s0 = sends, w0 = writes; op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_PHONE, true); uint32_t req = rq;
    now_ms += TMR_RC_REPLY_MS; media_tick(m, true); TMRReply r = op3_reply(s0, req, TMQ_RC_PLAY, TMQ_FROM_PHONE); assert(r.result == TMR_STALE && !m->ams.rc_box);
    unsigned e0 = m->ams.xcnt.empty; tma_rc_run(&m->ams, &rc_stock); assert(writes == w0 && m->ams.xcnt.empty == e0 + 1 && locks == unlocks);
    s0 = sends; op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_PHONE, true); req = rq;
    now_ms += TMR_RC_STALE_MS + 1; tma_rc_run(&m->ams, &rc_stock); assert(writes == w0 && TMA_RC_A(m->ams.rc_ctl) == TMR_STALE);
    media_tick(m, true); r = op3_reply(s0, req, TMQ_RC_PLAY, TMQ_FROM_PHONE); assert(r.result == TMR_STALE);
    // The wait for ANCS's mutex counts in full: just past the bound, and 65,546 ms, which reads as 10 ms in the box's 16 bits.
    static const uint32_t waits[] = {TMR_RC_STALE_MS + 1, 65546};
    for (unsigned k = 0; k < 2; k++) {
      s0 = sends; w0 = writes; op3_send(m, ++rq, TMQ_RC_NEXT, TMQ_FROM_LENS, true); lock_wait = waits[k]; tma_rc_run(&m->ams, &rc_stock);
      assert(!lock_wait && locks == unlocks && writes == w0 && TMA_RC_A(m->ams.rc_ctl) == TMR_STALE && !m->ams.rc_pending);
      media_tick(m, true); r = op3_reply(s0, rq, TMQ_RC_NEXT, TMQ_FROM_LENS); assert(r.result == TMR_STALE && r.status == 0xff); }
    w0 = writes; op3_send(m, ++rq, TMQ_RC_NEXT, TMQ_FROM_LENS, true); now_ms += 400; lock_wait = TMR_RC_STALE_MS - 400; tma_rc_run(&m->ams, &rc_stock);
    assert(writes == w0 + 1 && m->ams.rc_pending); late_m = m; late_completion(); media_tick(m, true);   /* exactly the bound: written */
    w0 = writes;
    // An empty mailbox (a post whose command LVGL took back) is a no-op.
    e0 = m->ams.xcnt.empty; unsigned l0 = locks; tma_rc_run(&m->ams, &rc_stock); assert(m->ams.xcnt.empty == e0 + 1 && locks == l0 && writes == w0);
    puts("op 3 stale: PASS"); }
  // The control thread's re-checks under ANCS's mutex, each alone: the conn gone from ANCS's slots, ANCS busy there, another
  // link generation, a disable after the post, the lock refused, the write call refused at once.
  { enum { GONE, BUSY, GEN, OFF, LOCK, CALL };
    for (unsigned k = GONE; k <= CALL; k++) {
      TMedia *m = rc_ready(); unsigned s0 = sends, w0 = writes; op3_send(m, ++rq, TMQ_RC_PREVIOUS, TMQ_FROM_LENS, true); uint32_t req = rq;
      if (k == GONE) m->ams.conn = NULL;
      if (k == BUSY) busy_byte = 1;
      if (k == GEN) m->ams.generation++;
      if (k == OFF) tma_disable(&m->ams);
      if (k == LOCK) lock_ret = 22;
      if (k == CALL) write_ret = 0x11;
      unsigned t0 = lock_tries; tma_rc_run(&m->ams, &rc_stock); assert(lock_tries == t0 + 1 && locks == unlocks && !m->ams.rc_pending);
      assert(writes == w0 + (k == CALL));
      media_tick(m, true); TMRReply r = op3_reply(s0, req, TMQ_RC_PREVIOUS, TMQ_FROM_LENS);
      if (k == CALL) assert(r.result == TMR_WRITE_FAILED && r.status == 0x11);
      else assert(r.result == TMR_NOT_READY && r.status == (k == LOCK ? TMR_WHY_LOCK : k == OFF ? TMR_WHY_DISABLED : TMR_WHY_LINK));
    }
    lock_ret = 0; write_ret = 0; busy_byte = 0;
    puts("op 3 control-thread re-checks: PASS"); }
  // The post refused: NOT_READY with TMR_WHY_POST at once, the mailbox empty again.
  { TMedia *m = rc_ready(); post_ret = -1; unsigned s0 = sends; op3_send(m, ++rq, TMQ_RC_PLAY, TMQ_FROM_LENS, true);
    TMRReply r = op3_reply(s0, rq, TMQ_RC_PLAY, TMQ_FROM_LENS); assert(r.result == TMR_NOT_READY && r.status == TMR_WHY_POST && !m->ams.rc_box && !m->rc.awaiting);
    post_ret = 0; puts("op 3 post refused: PASS"); }
  // The iPhone's list: known and naming Play and Pause only, a Next is UNSUPPORTED at once (no post); an empty list says nothing,
  // so the Next is posted. The reply carries the list.
  { TMedia *m = rc_ready(); m->ams.rc_list = TMA_RC_KNOWN | 0x3u; unsigned s0 = sends, p0 = posts;
    op3_send(m, ++rq, TMQ_RC_NEXT, TMQ_FROM_PHONE, true); TMRReply r = op3_reply(s0, rq, TMQ_RC_NEXT, TMQ_FROM_PHONE);
    assert(r.result == TMR_UNSUPPORTED && r.flags == (TMR_RC_FOUND | TMR_RC_LIST) && r.supported == 3 && posts == p0);
    m->ams.rc_list = TMA_RC_KNOWN; op3_send(m, ++rq, TMQ_RC_NEXT, TMQ_FROM_PHONE, true); assert(posts == p0 + 1 && m->rc.awaiting);
    puts("op 3 supported list: PASS"); }
  // A malformed op 3 (a reserved RemoteCommandID) is dropped as ours: no reply, nothing posted.
  { TMedia *m = rc_ready(); TMQCommand q = {.request = ++rq, .op = TMQ_REMOTE, .command = 14, .origin = TMQ_FROM_PHONE}; uint8_t raw[32], car[74];
    tmq_encode(raw, &q); tms_carrier(car, raw, false); unsigned s0 = sends, p0 = posts; assert(media_native_message(m, car, sizeof car, true) && sends == s0 && posts == p0);
    puts("op 3 malformed: PASS"); }
  assert(!feedbacks);   /* no busy, stale, no-answer, not-ready, unsupported or failed command asked the page for feedback */
}

// A setup step the link refuses: the phone reads "not running on this link", not "off until the next restart", and the word
// that names the step; TMC_W_FAIL stays for what turns music off for the boot.
static int refuse_write(void *ctx, void *conn, uint16_t h, const uint8_t *d, uint16_t n) { (void)ctx; (void)conn; (void)h; (void)d; (void)n; return 7; }
static const TMAStock refuse_stock = {.write = refuse_write, .ancs_busy = rc_busy, .restore = rc_restore, .now_ms = rc_now};
static void refused_step(void) {
  TMedia *m = rc_ready(); assert(!word(m, TMC_W_LINK_FAIL));
  m->ams.phase = TMA_SUBSCRIBE; m->ams.pending = TMA_W_SUBSCRIBE; m->ams.rc_sub = 0;
  assert(tma_on_subscribe(&m->ams, &refuse_stock, &conn_a, 0, 0x45, true) == TMA_CLAIM && m->ams.phase == TMA_STOPPED);
  unsigned s0 = sends; command(m, TMQ_QUERY, 0, true); uint8_t raw[32]; TMRReply r;
  assert(tms_uncarrier(sent[s0], 74, raw, true) && tmr_decode(raw, 32, &r) && r.on == 1 && r.live == TMR_LIVE_INSTALLED);
  assert(TMC_W_LINK_FAIL == 47 && word(m, TMC_W_LINK_FAIL) == (TMC_FAIL_TRACK_CALL | (uint32_t)TMA_SUBSCRIBE << 8 | 7u << 16 | 1u << 24));
  now_ms += 250; media_tick(m, true); assert(word(m, TMC_W_FAIL) == 0x00ff0000u && !word(m, TMC_W_FAIL_MS));
  tma_on_disconnect(&m->ams, &refuse_stock, &conn_a); assert(word(m, TMC_W_LINK_FAIL) >> 24 == 1);   /* since boot */
  puts("a refused setup step: PASS");
}

// The dashboard's song (media_song): through the iPhone's own notifications, asked as the board asks it.
static void eu(TMedia *m, uint8_t entity, uint8_t attr, const char *v) {
  uint8_t b[128] = {entity, attr, 0}; const size_t n = strlen(v); memcpy(b + 3, v, n);
  assert(tma_on_notify(&m->ams, &refuse_stock, &conn_a, 0x45, b, (uint16_t)(n + 3)) == TMA_CLAIM);
}
static bool shows(const char *want) { const char *t = media_song(); return want ? t && !strcmp(t, want) : !t; }
static void song_line(void) {
  TMedia *none = block; block = NULL; assert(!media_song()); block = none;                /* no block: no line */
  TMedia *m = rc_ready(); assert(shows(NULL));
  eu(m, 2, 2, "Song"); eu(m, 0, 1, "1,1.0,0"); assert(shows("Song"));
  // Ten minutes in which the iPhone says nothing, with the ticks going on.
  for (unsigned k = 0; k < 2400; k++) { now_ms += 250; media_tick(m, true); if (k % 4 == 3) assert(shows("Song")); }
  // RayNeo's app is not logged in on this link (bit 0x80 off): the song comes over the iPhone's Bluetooth link and stays.
  connected = 0; now_ms += 60000; assert(shows("Song")); eu(m, 2, 2, "Second"); assert(shows("Second")); connected = 1;
  // 60 s without a tick or a call, as after a sleep of the loop: the first answer is already the present one.
  eu(m, 2, 2, "Third"); now_ms += 60000; assert(shows("Third")); now_ms += 30000; eu(m, 0, 1, "0,0,9"); now_ms += 30000; assert(shows(NULL));
  // A pause ends the line after the hold, not at once.
  eu(m, 0, 1, "1,1.0,9"); assert(shows("Third")); eu(m, 0, 1, "0,0,9"); now_ms += 2000; assert(shows("Third")); now_ms += 1000; assert(shows(NULL));
  // A snapshot being written: the last answer.
  eu(m, 0, 1, "1,1.0,9"); assert(shows("Third")); m->ams.seq++; now_ms += 5000; assert(shows("Third")); m->ams.seq++; assert(shows("Third"));
  // The link goes: at the next call. Asking changes nothing the phone or the feed sees.
  TMAState ams = m->ams; TMUState up = m->up; const unsigned s0 = sends; assert(shows("Third") && !memcmp(&ams, &m->ams, sizeof ams) && !memcmp(&up, &m->up, sizeof up) && sends == s0);
  tma_on_disconnect(&m->ams, &refuse_stock, &conn_a); assert(shows(NULL));
  // Music from any app is off for this boot: the line goes 15 s after the last answer that saw the song play.
  m = rc_ready(); eu(m, 2, 2, "Last"); eu(m, 0, 1, "1,1.0,0"); assert(shows("Last")); tma_disable(&m->ams);
  now_ms += TSG_STOP_MS - 1; assert(shows("Last")); now_ms += 1; assert(shows(NULL));
  m->magic = 0; m->song.on = true; assert(shows(NULL)); m->magic = MEDIA_MAGIC;             /* not our block */
  puts("the song for the dashboard: PASS");
}

int main(void) {
  // 0. Default on: no switch file at all. A query before the guard reads the switch: on, live WAITING.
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
  // 1. Before the guard: nothing installed; statuses read 0xff (not happened); live reads WAITING (TMG25: never OFF).
  TMedia *m = boot();
  uint32_t w = word(m, TMC_W_INSTALL); assert(byte(w, 0) == TMC_INSTALL_NONE && !byte(w, 1) && !byte(w, 3));
  media_tick(m, true); assert(byte(word(m, TMC_W_INSTALL), 2) == 1);    /* the anchor shows before any install */
  media_tick(m, false); assert(byte(word(m, TMC_W_INSTALL), 2) == 0); media_tick(m, true);
  w = word(m, TMC_W_STATE); assert(byte(w, 0) == TMR_LIVE_WAITING && !byte(w, 1) && !byte(w, 2));
  assert(word(m, TMC_W_SUBSCRIBE) == 0x00ffffffu && word(m, TMC_W_WRITES) == 0xffffffffu);
  assert(byte(word(m, TMC_W_FAIL), 2) == 0xff && !byte(word(m, TMC_W_FAIL), 0));
  assert(!word(m, TMC_W_RESULT_MS) && word(m, TMC_W_SEARCH_PASSED) == 0xff000000u);   /* TMG24 (94): no result, no leading completion */
  // Answered whatever the remote's gate (as the query: the gate decides only "on"); one page per request.
  { uint32_t v[TMC_WORDS_PER_PAGE]; page(m, 0, v, false); }
  // 2. The guard decides: installed, with its ticks. The SET before it is accepted and writes nothing (TMG25).
  command(m, TMQ_SET, 1, true); assert(bank_len[0] < 0 && bank_len[1] < 0); now_ms = 29500; guard = true; media_tick(m, true);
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
  // P4-resume, words 48 to 51 on page 12: started | reached READY (16 each, saturating; the core's counts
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
  assert(TMC_W_RESULT_MS == 38 && TMC_W_SEARCH_PASSED == 39 && TMC_WORDS == 64 && TMC_PAGES == 16);   /* TMG25 appended words 52 to 55, the wake-up measurement 56 to 63 */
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
  // that touched it would show below (in tmu_query or was_linked).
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

  // TMQ1 op 3 (TMG25 remote commands) never touches the switch: one reply (NOT_READY here: AMS is not READY), and the switch
  // record and the uplink state are unchanged (an op 3 must never read as a switch Off).
  { TMQCommand q = {.request = 77, .op = TMQ_REMOTE, .command = TMQ_RC_PAUSE, .origin = TMQ_FROM_LENS}; uint8_t raw[32], car[74];
    tmq_encode(raw, &q); tms_carrier(car, raw, false); TMSStored sw = m->sw; TMUState up = m->up; unsigned s1 = sends;
    assert(media_native_message(m, car, sizeof car, true) && sends == s1 + 1 && !memcmp(&sw, &m->sw, sizeof sw) && !memcmp(&up, &m->up, sizeof up) && !m->ams.disabled); }

  // 4. TMG25, always on: a SET is accepted and changes nothing, off or on, with the remote allowed or
  // not. AMS stays on, no file is opened, the reply reads OK and on.
  { unsigned opens0 = opens; uint8_t b0[2][32]; int l0[2]; memcpy(b0, bank, sizeof bank); memcpy(l0, bank_len, sizeof l0);
    static const struct { uint8_t on; bool allowed; } sets[] = {{0, true}, {0, false}, {1, false}, {1, true}};
    for (unsigned i = 0; i < 4; i++) {
      now_ms = 40000 + i; unsigned s0 = sends; command(m, TMQ_SET, sets[i].on, sets[i].allowed);
      uint8_t raw[32]; TMRReply r; assert(sends == s0 + 1 && tms_uncarrier(sent[s0], 74, raw, true) && tmr_decode(raw, 32, &r));
      assert(r.op == TMQ_SET && r.request == request && r.result == TMR_OK && r.on == 1 && r.live == TMR_LIVE_INSTALLED && !m->ams.disabled);
    }
    assert(!byte(word(m, TMC_W_FAIL), 3) && !word(m, TMC_W_OFF_MS) && opens == opens0 && !memcmp(b0, bank, sizeof bank) && !memcmp(l0, bank_len, sizeof l0));
    // A query answers on too.
    unsigned s0 = sends; command(m, TMQ_QUERY, 0, false); uint8_t raw[32]; TMRReply r;
    assert(tms_uncarrier(sent[s0], 74, raw, true) && tmr_decode(raw, 32, &r) && r.result == TMR_OK && r.on == 1);
    puts("a SET changes nothing: PASS"); }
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
  // Stock tdp_rnlink_send returns the u16 sequence id (0..65535) on success and a negative errno on failure:
  // a positive id is a send, not a failure; -107 (not connected) is a failure.
  { unsigned fails = word(m, TMC_W_SEND_FAILS); send_result = 0x1234; tmu_query(&m->up); now_ms = 61500; s2 = sends; media_tick(m, true);
    unsigned ided = sends - s2; send_result = 0; assert(ided >= 1 && word(m, TMC_W_SEND_FAILS) == fails);
    unsigned t2 = 0; for (unsigned k = TMC_W_SENT_STATE; k <= TMC_W_SENT_TRACK; k++) t2 += word(m, k); assert(t2 == records + ided);
    send_result = -107; tmu_query(&m->up); now_ms = 61800; s2 = sends; media_tick(m, true); unsigned errs = sends - s2; send_result = 0;
    assert(errs >= 1 && word(m, TMC_W_SEND_FAILS) == fails + errs);
    t2 = 0; for (unsigned k = TMC_W_SENT_STATE; k <= TMC_W_SENT_TRACK; k++) t2 += word(m, k); assert(t2 == records + ided);
    records += ided; }
  m->ams.seq = 1; now_ms = 62000; media_tick(m, true); m->ams.seq = 2;
  assert(word(m, TMC_W_SNAPSHOT_BUSY) == 1);

  // 6b. The wake-up measurement, LVGL side. TMC_W_UPLINK: ticks that sent a TMN1 record | those TMC_LINK_IDLE_MS or more after
  // the previous one (the first included); TMC_W_UPLINK_FAST_MS: the union of the windows after them. Both windows count
  // BLE sends only: with iAP2 up the send is a tick and no more. A refused send and the replies (a counter read) count nothing. TMC_W_DARK_*: the lock ticks that saw the screen off, before install too, and the
  // ms between two consecutive ones. The client thread's words pass through, their 16-bit halves saturating.
  { sends = 0; now_ms = 100000; TMedia *u = boot(); guard = true; media_tick(u, true); assert(u->ams.installed);   /* a fresh send log: it holds 128 */
    assert(!word(u, TMC_W_UPLINK) && !word(u, TMC_W_UPLINK_FAST_MS) && !word(u, TMC_W_DARK_TICKS) && !word(u, TMC_W_DARK_MS));
    u->ams.snap.have_state = true; u->ams.snap.play = TMN_PLAY_PLAYING; u->ams.phase = TMA_READY;
    u->ams.snap.track_generation = 1; memcpy(u->ams.snap.title, "Song", 4); u->ams.snap.title_len = 4;   /* a track: TRACK, a title page and STATE in one tick */
    tmu_query(&u->up); now_ms = 101000; unsigned s0 = sends; media_tick(u, true); assert(sends == s0 + 3);
    assert(word(u, TMC_W_UPLINK) == (1u | 1u << 16) && word(u, TMC_W_UPLINK_FAST_MS) == 30000);
    now_ms = 101250; s0 = sends; media_tick(u, true); assert(sends == s0 && word(u, TMC_W_UPLINK) == (1u | 1u << 16));   /* nothing due */
    u->ams.snap.play = TMN_PLAY_PAUSED; now_ms = 111000; s0 = sends; media_tick(u, true); assert(sends == s0 + 1);   /* 10 s on: the window grows */
    assert(word(u, TMC_W_UPLINK) == (2u | 1u << 16) && word(u, TMC_W_UPLINK_FAST_MS) == 40000);
    iap2 = 1; u->ams.snap.play = TMN_PLAY_PLAYING; now_ms = 131000; s0 = sends; media_tick(u, true); iap2 = 0;   /* over Bluetooth Classic: a tick, no window */
    assert(sends == s0 + 1 && word(u, TMC_W_UPLINK) == (3u | 1u << 16) && word(u, TMC_W_UPLINK_FAST_MS) == 40000);
    u->ams.snap.play = TMN_PLAY_PAUSED; now_ms = 151000; media_tick(u, true);                                   /* 40 s after the last one over BLE: a new window */
    assert(word(u, TMC_W_UPLINK) == (4u | 2u << 16) && word(u, TMC_W_UPLINK_FAST_MS) == 70000);
    u->ams.snap.play = TMN_PLAY_PLAYING; now_ms = 151000 + TMC_LINK_IDLE_MS; media_tick(u, true);               /* exactly the idle span: a new one */
    assert(word(u, TMC_W_UPLINK) == (5u | 3u << 16) && word(u, TMC_W_UPLINK_FAST_MS) == 100000);
    send_result = -1; u->ams.snap.play = TMN_PLAY_PAUSED; now_ms = 190000; s0 = sends; media_tick(u, true); send_result = 0;
    assert(sends == s0 + 1 && word(u, TMC_W_UPLINK) == (5u | 3u << 16) && word(u, TMC_W_UPLINK_FAST_MS) == 100000);   /* refused: nothing */
    u->cnt.up_ticks = 70000; u->cnt.up_wakes = 0xffff; assert(word(u, TMC_W_UPLINK) == 0xffffffffu); u->cnt.up_ticks = 5; u->cnt.up_wakes = 3;
    // The lock tick with the screen off: four ticks 250 ms apart; a screen-on tick breaks the chain; a long gap (a paused loop) counts whole.
    screen_on = false; for (unsigned i = 0; i < 4; i++) { now_ms = 200000 + 250 * i; media_tick(u, true); }
    assert(word(u, TMC_W_DARK_TICKS) == 4 && word(u, TMC_W_DARK_MS) == 750);
    screen_on = true; now_ms = 201000; media_tick(u, true); assert(word(u, TMC_W_DARK_TICKS) == 4 && word(u, TMC_W_DARK_MS) == 750);
    screen_on = false; now_ms = 201250; media_tick(u, true); assert(word(u, TMC_W_DARK_TICKS) == 5 && word(u, TMC_W_DARK_MS) == 750);
    now_ms = 201500; media_tick(u, true); now_ms = 211500; media_tick(u, true); assert(word(u, TMC_W_DARK_TICKS) == 7 && word(u, TMC_W_DARK_MS) == 11000);
    { TMedia *d = boot(); guard = false; now_ms = 220000; media_tick(d, true); now_ms = 220250; media_tick(d, true);   /* before the guard: counted */
      assert(!d->ams.installed && word(d, TMC_W_DARK_TICKS) == 2 && word(d, TMC_W_DARK_MS) == 250); block = u; guard = true; }
    screen_on = true;
    u->ams.cnt.eu_track = 3; u->ams.cnt.eu_player = 70000; u->ams.cnt.eu_track_same = 1; u->ams.cnt.eu_player_same = 2;
    u->ams.cnt.eu_groups = 123456; u->ams.cnt.ancs_notifies = 5; u->ams.cnt.ancs_writes = 0x10000;
    assert(word(u, TMC_W_EU_KINDS) == (3u | 0xffffu << 16) && word(u, TMC_W_EU_SAME) == (1u | 2u << 16));
    assert(word(u, TMC_W_EU_GROUPS) == 123456 && word(u, TMC_W_ANCS_EVENTS) == (5u | 0xffffu << 16));
    puts("wake-up counter pages 14 and 15: PASS"); }

  // 6c. What the phone holds at the end is whole, whatever was lost on the way.
  { TMedia *u = boot(); guard = true; now_ms = 300000; media_tick(u, true); assert(u->ams.installed);
    u->ams.snap.have_state = true; u->ams.snap.play = TMN_PLAY_PLAYING; u->ams.snap.rate100 = 100; u->ams.phase = TMA_READY; u->ams.snap.track_generation = 1;
    memset(u->ams.snap.title, 't', u->ams.snap.title_len = TMN_TITLE_BYTES); memset(u->ams.snap.artist, 'a', u->ams.snap.artist_len = TMN_ARTIST_BYTES);
    enum { SET = 1 + TMN_TITLE_PAGES + TMN_TEXT_PAGES };   /* TRACK, the title's pages, the artist's; then the state */
    // The link goes after the first records of the set: the next link gets the set from its TRACK record on.
    now_ms = 301000; media_tick(u, true); sends = 0; now_ms += TMU_SETTLE_MS; media_tick(u, true); assert(sends == TMU_PER_TICK && uplinked(0).kind == TMN_TRACK && uplinked(sends - 1).kind == TMN_TITLE);
    connected = 0; now_ms += 250; media_tick(u, true); assert(sends == TMU_PER_TICK); connected = 1;
    sends = 0; for (unsigned i = 0; i < 8; i++) { now_ms += 250; media_tick(u, true); }
    assert(sends == SET + 1 && uplinked(0).kind == TMN_TRACK && uplinked(1).kind == TMN_TITLE && !uplinked(1).page && uplinked(SET).kind == TMN_STATE);
    // Stock refuses the record that says "paused", twice: it is tried again, once a tick, until it is out, with no query and no other change.
    u->ams.snap.play = TMN_PLAY_PAUSED; u->ams.snap.rate100 = 0; now_ms += 2000; send_result = -12; sends = 0; media_tick(u, true); now_ms += 250; media_tick(u, true);
    send_result = 0; assert(sends == 2 && u->cnt.send_fails == 2); now_ms += 250; media_tick(u, true);
    assert(sends == 3 && uplinked(2).kind == TMN_STATE && uplinked(2).play == TMN_PLAY_PAUSED); now_ms += 250; media_tick(u, true); assert(sends == 3);
    // The same inside a set: no page is left out.
    tmu_query(&u->up); send_result = -12; sends = 0; now_ms += 250; media_tick(u, true); assert(sends == 1); send_result = 0;
    now_ms += 250; media_tick(u, true); send_result = -12; now_ms += 250; media_tick(u, true); send_result = 0; assert(sends == 1 + TMU_PER_TICK + 1);
    const TMNRecord lost = uplinked(sends - 1); now_ms += 250; media_tick(u, true); const TMNRecord again = uplinked(1 + TMU_PER_TICK + 1);
    assert(lost.kind == TMN_TITLE && lost.page == TMU_PER_TICK - 1 && again.kind == lost.kind && again.page == lost.page);
    for (unsigned i = 0; i < 8; i++) { now_ms += 250; media_tick(u, true); } assert(sends == SET + 1 + 2 && uplinked(sends - 1).kind == TMN_STATE);
    puts("a lost link and a refused send: PASS"); }

  // 7. TMG25: glasses that hold an OFF record (stored by TMG24 or an earlier candidate) install all the same and send the
  // feed. The record is still read, for the counters only (TMC_W_INSTALL byte 3 reads its 0, TMC_W_SWITCH_GEN its
  // generation), and never rewritten. A query before the guard answers on, live WAITING.
  { TMSStored st = tms_load(&tms_io); assert(tms_store(&tms_io, &st, 0) && !st.on && st.generation);
    uint8_t b0[2][32]; int l0[2]; memcpy(b0, bank, sizeof bank); memcpy(l0, bank_len, sizeof l0);
    TMedia *o = boot(); unsigned s0 = sends; command(o, TMQ_QUERY, 0, true); uint8_t raw[32]; TMRReply r;
    assert(tms_uncarrier(sent[s0], 74, raw, true) && tmr_decode(raw, 32, &r) && r.on == 1 && r.live == TMR_LIVE_WAITING && !o->sw.on);
    guard = true; now_ms = 70000; media_tick(o, true); assert(o->ams.installed && !o->ams.disabled && !o->sw.on);
    w = word(o, TMC_W_INSTALL); assert(byte(w, 0) == TMC_INSTALL_DONE && byte(w, 3) == 0 && word(o, TMC_W_SWITCH_GEN) == st.generation);
    assert(byte(word(o, TMC_W_STATE), 0) == TMR_LIVE_INSTALLED);
    o->ams.snap.have_state = true; o->ams.snap.play = TMN_PLAY_PLAYING; o->ams.phase = TMA_READY; tmu_query(&o->up);
    now_ms = 70500; s0 = sends; media_tick(o, true); assert(sends > s0 && byte(word(o, TMC_W_STATE), 0) == TMR_LIVE_RUNNING);
    assert(!memcmp(b0, bank, sizeof bank) && !memcmp(l0, bank_len, sizeof l0));
    puts("a stored OFF installs: PASS"); }   /* the remote-command cases below boot with this OFF record on disk */

  // 8. TMG25 remote commands (TMQ1 op 3), through the real media_native.c, media_ams.c's control-thread write (tma_rc_run)
  // and its client-thread claim (tma_on_write), with a fake stock world.
  remote_commands();
  refused_step();
  // 9. The song the dashboard shows.
  song_line();

  puts("PASS media_native: TMG25 remote commands (op 3: probe, gate, one post, write, answer, every refusal, one reply per request, retries, the control thread's re-checks); TMQ1 op 2 counter pages (one reply each, read-only: block, AMS, uplink and switch file unchanged), install and anchor reasons, always on (a SET changes nothing, a stored OFF installs and sends), uplink counts");
  return 0;
}
