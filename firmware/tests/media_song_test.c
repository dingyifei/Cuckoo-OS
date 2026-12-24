// Which song the dashboard shows (media_song.h), on the real AMS core and parser (media_ams.c, media_parse.c): the iPhone's
// notifications go in through tma_on_notify, and the rule is asked once a second, as the board's tick asks it.
// Every case runs twice, the second time across the wrap of the millisecond clock.
#include "media-v1/media_ams.h"
#include "media-v1/media_song.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

void notif_gone_link_down(void) {}      // notif-v1/notif_gone.c, tested by media_ams_test.c
void notif_gone_link_unseen(void) {}

static uint32_t now; static int busy, conn;
static int s_busy(void *ctx, void *c) { (void)ctx; (void)c; return busy; }
static int s_write(void *ctx, void *c, uint16_t h, const uint8_t *d, uint16_t n) { (void)ctx; (void)c; (void)h; (void)d; (void)n; return 0; }
static void s_restore(void *ctx, unsigned mask) { (void)ctx; (void)mask; }
static uint32_t s_now(void *ctx) { (void)ctx; return now; }
static const TMAStock stock = {.write = s_write, .ancs_busy = s_busy, .restore = s_restore, .now_ms = s_now};
enum { EU = 0x45 };

static TMAState st; static TSGSong song; static unsigned changes;   /* changes: how often the line came or went */
static void ready(void) { st.installed = 1; st.ours = TMA_W_ALL; st.conn = &conn; st.eu = EU; st.phase = TMA_READY; st.stopped_flag = 0; }
static void start(uint32_t t) { memset(&st, 0, sizeof st); memset(&song, 0, sizeof song); now = t; busy = 0; changes = 0; ready(); }
static void update(uint8_t entity, uint8_t attr, const char *v, size_t n) {
  uint8_t b[160] = {entity, attr, 0}; assert(n + 3 <= sizeof b); memcpy(b + 3, v, n);
  assert(tma_on_notify(&st, &stock, &conn, EU, b, (uint16_t)(n + 3)) == TMA_CLAIM);
}
static void title(const char *v) { update(2, 2, v, strlen(v)); }
static void player(const char *v) { update(0, 1, v, strlen(v)); }
static const char *ask(void) {
  TMPSnapshot s; bool stopped = false; const bool was = song.on, ok = tma_read(&st, &s, &stopped);
  tsg_step(&song, ok ? &s : NULL, stopped, now); changes += song.on != was; return song.on ? song.title : NULL;
}
static bool is(const char *want) { const char *t = ask(); return want ? t && !strcmp(t, want) : !t; }
/* The ms from the event at `at` until the line has gone, asked at the seconds after `tick`. */
static uint32_t gone_after(uint32_t tick, uint32_t at) { for (unsigned k = 1; k < 100; k++) { now = tick + 1000 * k; if (!ask()) return now - at; } assert(!"the line stays"); return 0; }

static void cases(uint32_t t0) {
  // Nothing yet; a title without a state; a paused song at the start; then it plays.
  start(t0); assert(is(NULL)); title("One"); assert(is(NULL)); player("0,0,0"); assert(is(NULL)); player("1,1.0,0"); assert(is("One") && changes == 1);
  // Ten minutes without a word from the iPhone: it says what changes, and nothing did. The line stays, with one change in all.
  for (unsigned k = 0; k < 600; k++) { now += 1000; assert(is("One")); }
  assert(changes == 1);
  // The next song, at once or with a pause of 1 s between the two: the title changes in place, the line never goes.
  title("Two"); now += 1000; assert(is("Two"));
  player("0,0,5"); now += 1000; assert(is("Two")); title("Three"); player("1,1.0,0"); now += 1000; assert(is("Three") && changes == 1);
  // Winding forward and back is playing too.
  player("2,-2.0,9"); for (unsigned k = 0; k < 10; k++) { now += 1000; assert(is("Three")); }
  player("3,2.0,9"); for (unsigned k = 0; k < 10; k++) { now += 1000; assert(is("Three")); }
  // The same song under a second artist: the same title, no change.
  update(2, 0, "Band", 4); now += 1000; assert(is("Three") && changes == 1);

  // A pause ends the line 2 to 3 s later (3 s after the last second that saw the song play), a pause of the feed 14 to 15 s later.
  for (uint32_t off = 0; off < 1000; off += 50) {
    start(t0); title("Hold"); player("1,1.0,0"); assert(is("Hold"));
    now = t0 + off; player("0,0,1"); uint32_t d = gone_after(t0, t0 + off); assert(d == 3000 - off && d >= 2050 && is(NULL) && changes == 2);
    start(t0); title("Hold"); player("1,1.0,0"); assert(is("Hold"));
    now = t0 + off; busy = 1; tma_after(&st, &stock, &conn, TMA_W_NOTIFY, 0xff, false); assert(st.phase == TMA_STOPPED && st.snap.have_state);
    d = gone_after(t0, t0 + off); assert(d == 15000 - off && d >= 14050 && changes == 2);
    // The feed is back and the song still plays: so is the line.
    busy = 0; ready(); now += 1000; assert(is("Hold") && changes == 3);
  }
  // The feed is back within the hold: the line never went.
  start(t0); title("Hold"); player("1,1.0,0"); assert(is("Hold")); busy = 1; tma_after(&st, &stock, &conn, TMA_W_NOTIFY, 0xff, false);
  for (unsigned k = 0; k < 14; k++) { now += 1000; assert(is("Hold")); }
  busy = 0; ready(); now += 1000; assert(is("Hold") && changes == 1);

  // The link goes: the line goes at the next call, whether the song played or was in a pause of the feed.
  tma_on_disconnect(&st, &stock, &conn); assert(is(NULL) && changes == 2);
  // The next link: nothing until the iPhone says that something plays.
  ready(); st.stopped_flag = 1; now += 1000; assert(is(NULL)); st.stopped_flag = 0; assert(is(NULL)); title("New"); player("1,1.0,0"); assert(is("New"));
  // The player went away (an empty state): as a pause.
  player(""); now += 2999; assert(is("New")); now += 1; assert(is(NULL));

  // A title that is empty: no line; one that goes empty between two songs: the old one stays until the new one is there.
  start(t0); title(""); player("1,1.0,0"); assert(is(NULL)); title("Named"); assert(is("Named")); title(""); now += 1000; assert(is("Named")); title("Next"); assert(is("Next") && changes == 1);

  // A write in progress at the read: the last answer stands, on or off, however long it takes.
  st.seq++; now += 60000; assert(is("Next")); st.seq++; assert(is("Next") && changes == 1);
  player("0,0,1"); now += 5000; assert(is(NULL)); st.seq++; assert(is(NULL)); st.seq++;

  // After 60 s in which nobody asked, the first answer is the present one: the next song, then nothing for a song paused meanwhile.
  start(t0); title("Before"); player("1,1.0,0"); assert(is("Before")); now += 30000; title("After"); now += 30000; assert(is("After"));
  now += 30000; player("0,0,1"); now += 30000; assert(is(NULL) && changes == 2);

  // A title of all 96 bytes ends properly, and a shorter one after it leaves nothing behind.
  { char full[TMN_TITLE_BYTES + 1]; memset(full, 't', TMN_TITLE_BYTES); full[TMN_TITLE_BYTES] = 0;
    start(t0); memset(&song.title, 'x', sizeof song.title); title(full); player("1,1.0,0"); assert(is(full) && strlen(song.title) == TMN_TITLE_BYTES);
    title("s"); assert(is("s")); }

  // The line is one row. A run of control bytes and spaces is one space, at the start nothing; the zero-width and direction marks and
  // U+FEFF go; every other character stays whole.
  { static const struct { const char *in, *out; } t[] = {
      {"A\nB", "A B"}, {"\nA", "A"}, {"  \t A", "A"}, {"A\r\n B\x7f" "C", "A B C"}, {"\xe2\x80\x8b\xef\xbb\xbf" "A\xe2\x80\x8f" "B\xe2\x80\xae" "C\xe2\x81\xa0", "ABC"},
      {"\xe4\xbd\xa0\n\xe5\xa5\xbd\xe2\x80\x8b\xc3\xa9 \xf0\x9f\x8e\xb5", "\xe4\xbd\xa0 \xe5\xa5\xbd\xc3\xa9 \xf0\x9f\x8e\xb5"}};
    for (unsigned i = 0; i < sizeof t / sizeof *t; i++) { start(t0); title(t[i].in); player("1,1.0,0"); assert(is(t[i].out)); now += 1000; assert(is(t[i].out) && changes == 1); }
    // All 96 bytes, with a break in the middle and a 3-byte character at the end; the parser has dropped the character that doesn't fit.
    char in[121] = "", out[121] = ""; for (unsigned i = 0; i < 40; i++) { strcat(in, i == 9 ? "abc" : "\xe7\x95\x8c"); strcat(out, i == 9 ? "a c" : "\xe7\x95\x8c"); }
    in[28] = '\n'; out[TMN_TITLE_BYTES] = 0; start(t0); title(in); player("1,1.0,0"); assert(is(out));
    // The snapshot, which goes up to the phone, keeps the title as the iPhone sent it.
    assert(st.snap.title_len == TMN_TITLE_BYTES && !memcmp(st.snap.title, in, TMN_TITLE_BYTES)); }
  // Nothing left: no title. After a song with one, its line goes as at an empty title, and a title with text brings the line back.
  { static const char *const blank[] = {"   ", "\n", " \t\n", "\xe2\x80\x8b", "\xef\xbb\xbf\n"};
    for (unsigned i = 0; i < sizeof blank / sizeof *blank; i++) {
      start(t0); title(blank[i]); player("1,1.0,0"); assert(is(NULL)); title("Named"); assert(is("Named"));
      title(blank[i]); now += TSG_PAUSE_MS - 1; assert(is("Named")); now += 1; assert(is(NULL)); title("Next"); assert(is("Next")); } }
}

int main(void) {
  cases(5000);
  cases(UINT32_MAX - 1500);     /* the wrap inside the 3 s */
  cases(UINT32_MAX - 10000);    /* ... inside the 15 s */
  cases(UINT32_MAX - 300000);   /* ... inside the ten minutes */
  _Static_assert(sizeof(((TSGSong *)0)->title) == TMN_TITLE_BYTES + 1, "a whole title and its end");
  puts("PASS media_song: the line stays for as long as the song plays, silent minutes included; a new title in place; the holds after a pause and a feed pause; link loss at once; a busy read keeps the answer; right after a stall; a full title; one row without control bytes and invisible marks, and a blank title as none; across the clock's wrap");
  return 0;
}
