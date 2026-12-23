/* Host test of the knob paging (src/notif-v1/notif_scroll.c). This file includes notif_scroll.c (so the
 * control block's fields can be read) and links the real notif_card_up.c over the stock model of notif_paging_world.h.
 * Built by notif_paging_host_test.py under ASan and UBSan, with the host stock_layout.h (doubled pointer offsets).
 *
 * The stock model:
 * - tio_lv_malloc returns a block of exactly the requested size (so ASan reports any write past it) and tio_lv_free checks
 *   that it frees a live block;
 * - the body label behaves as LVGL's: its text is its own heap copy; lv_label_set_text frees that copy, then allocates,
 *   then copies from the source (a source inside the old copy is a use after free); in DOT mode the label writes "..." into
 *   its own copy where its box ends (rows x cols width units, a 3-byte character two units, a 2-byte character w2 units
 *   and a 4-byte one w4, by default 1 and 2; a newline ends a line; the last three characters before the box end
 *   replaced), and WRAP puts those bytes back. By default a line breaks at any character; in word mode (Label.word) a run
 *   of 1- and 2-byte characters up to a space is one piece that moves whole to the next line unless it starts the line,
 *   as LVGL's line breaking with LV_TXT_LINE_BREAK_LONG_LEN 0 (as seen in the emulator).
 *   A test can force where the dots go for a given text (force_cut);
 * - native_label_text (the module's set_text) asserts the source rule: the source, up to and including
 *   its NUL, lies inside the live body block and outside the label's own text;
 * - lock_notif_held_slot is the step record and the control block's slot: one-shot, NULL without lock state;
 * - stream_add_event records each registration. */
#include "notif_paging_world.h"
#include "notif-v1/notif_scroll.c"   /* the driver's host copy (notif_paging_host_test.py) */

/* ------------------------------------------------------------------ allocator */
typedef struct { void *p; size_t n; } Blk;
static Blk live[16];
static int n_malloc, n_free, malloc_fail;
static size_t last_size;
void *tio_lv_malloc(size_t n)
{
  last_size = n;
  if (malloc_fail) { malloc_fail--; return NULL; }
  void *p = malloc(n);
  for (int i = 0; i < 16; i++)
    if (!live[i].p) { live[i].p = p; live[i].n = n; n_malloc++; return p; }
  abort();
}
void tio_lv_free(void *p)
{
  for (int i = 0; i < 16; i++)
    if (live[i].p == p) { live[i].p = NULL; free(p); n_free++; return; }
  printf("FAIL tio_lv_free of a block that is not live\n");
  abort();
}
static size_t live_size(const void *p)
{
  for (int i = 0; i < 16; i++)
    if (live[i].p == p) return live[i].n;
  return 0;
}

/* ------------------------------------------------------------------ the body label */
typedef struct {
  char *text;
  size_t cap;          /* the text block's size */
  int mode;            /* TIO_STOCK_LABEL_LONG_WRAP or _DOT */
  int dotted;
  size_t dot_at;
  char saved[4];
  int rows, cols;
  int word, w2, w4;    /* word mode; the width units of a 2-byte and of a 4-byte character */
} Label;
static Label L1, L2;
static long (*force_cut)(const char *text, size_t n);   /* the dots' position for this text, or -1 for the box's own */
static int n_get, n_mode, n_set;

static size_t clen(unsigned char c) { return c < 0x80 ? 1 : c < 0xe0 ? 2 : c < 0xf0 ? 3 : 4; }
static int chw(const Label *L, size_t k) { return k == 1 ? 1 : k == 2 ? L->w2 : k == 3 ? 2 : L->w4; }
/* Word mode: a piece is one 3- or 4-byte character, or a run of 1- and 2-byte characters up to a space, a newline or a 3-
   or 4-byte character ("2»", "...word"). A piece wider than the room left moves whole to the next line; a piece that starts
   a line and is wider than the line is broken by character; a space after a piece hangs at the line end. */
static size_t box_end_word(const Label *L, const char *t, size_t n, int *overflow)
{
  size_t i = 0;
  int line = 0, w = 0;
  while (i < n) {
    if (t[i] == '\n') {
      if (++line == L->rows) { *overflow = 1; return i; }
      w = 0; i++;
      continue;
    }
    if (t[i] == ' ') { if (w < L->cols) w++; i++; continue; }
    size_t k = clen((unsigned char)t[i]), j = i + k;
    int pw = chw(L, k);
    if (k < 3)
      while (j < n && t[j] != ' ' && t[j] != '\n' && clen((unsigned char)t[j]) < 3) { size_t k2 = clen((unsigned char)t[j]); pw += chw(L, k2); j += k2; }
    if (w + pw <= L->cols) { w += pw; i = j; continue; }
    if (w > 0) {
      if (++line == L->rows) { *overflow = 1; return i; }
      w = 0;
      continue;
    }
    while (i < j) {
      size_t k2 = clen((unsigned char)t[i]);
      int c2 = chw(L, k2);
      if (w + c2 > L->cols) {
        if (++line == L->rows) { *overflow = 1; return i; }
        w = 0;
      }
      w += c2;
      i += k2;
    }
  }
  *overflow = 0;
  return n;
}
static size_t box_end(const Label *L, const char *t, size_t n, int *overflow)
{
  if (L->word) return box_end_word(L, t, n, overflow);
  size_t i = 0;
  int line = 0, w = 0;
  while (i < n) {
    unsigned char c = (unsigned char)t[i];
    size_t k = clen(c);
    int cw = chw(L, k);
    if (c == '\n') {
      if (++line == L->rows) { *overflow = 1; return i; }
      w = 0; i++;
      continue;
    }
    if (w + cw > L->cols) {
      if (++line == L->rows) { *overflow = 1; return i; }
      w = 0;
    }
    w += cw;
    i += k;
  }
  *overflow = 0;
  return n;
}
static void label_dots(Label *L)
{
  if (L->mode != TIO_STOCK_LABEL_LONG_DOT || L->dotted || !L->text) return;
  size_t n = strlen(L->text);
  long f = force_cut ? force_cut(L->text, n) : -1;
  size_t p;
  if (f >= 0) {
    p = (size_t)f;
  } else {
    int over;
    p = box_end(L, L->text, n, &over);
    if (!over) return;
    for (int k = 0; k < 3 && p; k++) {   /* three characters before the box end make room for the dots */
      p--;
      while (p && ((unsigned char)L->text[p] & 0xc0u) == 0x80u) p--;
    }
  }
  if (p + 3 > n) { printf("FAIL the model cannot put dots at %zu of %zu\n", p, n); failures++; return; }
  memcpy(L->saved, L->text + p, 4);
  memcpy(L->text + p, "...", 4);
  L->dotted = 1;
  L->dot_at = p;
}
static void label_undots(Label *L)
{
  if (!L->dotted) return;
  memcpy(L->text + L->dot_at, L->saved, 4);
  L->dotted = 0;
}
/* lv_label_set_text: free the old copy, allocate, copy from the source, then the long mode's cut. */
static void label_set(Label *L, const char *src)
{
  size_t n = strlen(src);   /* LVGL measures first */
  free(L->text);
  L->text = malloc(n + 1);
  L->cap = n + 1;
  memcpy(L->text, src, n + 1);
  L->dotted = 0;
  label_dots(L);
}
static void label_new(Label *L, int rows, int cols)
{
  free(L->text);
  memset(L, 0, sizeof *L);
  L->rows = rows;
  L->cols = cols;
  L->w2 = 1;
  L->w4 = 2;
  L->mode = TIO_STOCK_LABEL_LONG_DOT;
}

/* ------------------------------------------------------------------ stock calls of notif_scroll.c */
const char *tio_lv_label_get_text(void *label) { n_get++; return ((Label *)label)->text; }
void tio_lv_label_set_long_mode(void *label, uint32_t mode)
{
  Label *L = label;
  n_mode++;
  if (L->mode == TIO_STOCK_LABEL_LONG_DOT) label_undots(L);
  L->mode = (int)mode;
  label_dots(L);
}
static NotifScroll *ctl;            /* the control block slot (LockCtl.notif_ctl) */
static char shown[64][4200];        /* the texts handed to the label, in order */
static int n_shown;
void native_label_text(void *label, const char *src)
{
  Label *L = label;
  n_set++;
  /* M5: inside the live body block, NUL included, and outside the label's own text */
  size_t len = strlen(src);
  NotifScroll *s = ctl;
  int in_body = s && s->body && live_size(s->body) && src >= s->body && src + len + 1 <= s->body + live_size(s->body);
  int in_label = L->text && src + len + 1 > L->text && src < L->text + L->cap;
  if (!in_body || in_label) { printf("FAIL set_text source rule (in body %d, in label text %d)\n", in_body, in_label); failures++; }
  if (n_shown < 64 && len < sizeof shown[0]) memcpy(shown[n_shown++], src, len + 1);
  label_set(L, src);
}
static int n_timer;
static uint32_t timer_ms;
void notif_start_display_timer(void *service, uint32_t ms) { CHECK(service == W_svc); n_timer++; timer_ms = ms; }
static int lock_present = 1, card_step, n_slot;   /* card_step: 1 a step of a poll that read samples, 2 the remainder alone */
void **lock_notif_held_slot(bool *remainder)
{
  n_slot++;
  if (!lock_present || !card_step) return NULL;
  if (remainder) *remainder = card_step == 2;
  card_step = 0;
  return (void **)&ctl;
}
typedef struct { void *obj; void (*cb)(void *); uint32_t filter; void *user; } Reg;
static Reg regs[16];
static int n_reg;
static uint8_t dsc[16][4];
void *stream_add_event(void *obj, void (*cb)(void *), uint32_t filter, void *user)
{
  if (n_reg < 16) regs[n_reg] = (Reg){obj, cb, filter, user};
  return dsc[n_reg++ & 15];
}
typedef struct { void *user; unsigned key; } Ev;
void *stream_event_user(void *e) { return ((Ev *)e)->user; }
unsigned native_event_key(void *e) { return ((Ev *)e)->key; }

/* ------------------------------------------------------------------ helpers */
static void counts0(void) { n_malloc = n_free = n_get = n_mode = n_set = n_timer = n_slot = n_reg = n_shown = 0; W_reset_counts(); }
/* One knob key on the card; held = the held wheel read made this step (the step record). */
static void key(unsigned k, int held)
{
  Ev e = {W_page, k};
  if (held) card_step = 1;
  notif_scroll_key(&e);
}
static void stock_fill(Label *L, const char *text) { label_set(L, text); }
static void reset_world(void)
{
  if (ctl) { if (ctl->body) tio_lv_free(ctl->body); tio_lv_free(ctl); ctl = NULL; }
  force_cut = NULL;
  lock_present = 1;
  card_step = 0;
  malloc_fail = 0;
  label_new(&L1, 5, 65);
  W_card(&L1);
  counts0();
}
static int valid_utf8(const char *s, size_t n)
{
  for (size_t i = 0; i < n;) {
    unsigned char c = (unsigned char)s[i];
    size_t k = c < 0x80 ? 1 : (c & 0xe0) == 0xc0 ? 2 : (c & 0xf0) == 0xe0 ? 3 : (c & 0xf8) == 0xf0 ? 4 : 0;
    if (!k || i + k > n) return 0;
    for (size_t j = 1; j < k; j++)
      if (((unsigned char)s[i + j] & 0xc0) != 0x80) return 0;
    i += k;
  }
  return 1;
}
static const char MARK[] = "\xE2\x80\xA6\xE2\x96\xA0";
static int ends_with(const char *s, const char *tail) { size_t a = strlen(s), b = strlen(tail); return a >= b && !memcmp(s + a - b, tail, b); }
/* The page prefix for page k >= 2: the decimal number, U+00BB
   (C2 BB) and a space, made here with snprintf, independently of the module's own digits. */
static size_t pfx(unsigned page, char out[8]) { return (size_t)snprintf(out, 8, "%u\xC2\xBB ", page); }
/* The page number of a text that starts with a page prefix (one or two digits, C2 BB 20), else 0. */
static unsigned prefixed(const char *t)
{
  unsigned v = 0;
  size_t i = 0;
  while (i < 2 && t[i] >= '0' && t[i] <= '9') v = v * 10 + (unsigned)(t[i++] - '0');
  return i && !memcmp(t + i, "\xC2\xBB ", 3) ? v : 0;
}
/* A Latin body of exactly n bytes: words of 3 to 9 letters separated by one space; then the given bytes overwritten. */
static char *latin(size_t n)
{
  char *b = malloc(n + 1);
  unsigned x = 12345;
  size_t i = 0;
  while (i < n) {
    x = x * 1103515245u + 12345u;
    size_t w = 3 + (x >> 16) % 7;
    for (size_t j = 0; j < w && i < n; j++) b[i++] = (char)('a' + (x >> (j % 16)) % 26);
    if (i < n) b[i++] = ' ';
  }
  b[n] = 0;
  return b;
}
/* A CJK body of exactly n bytes: three-byte hanzi, an ASCII fill at the end if n is not a multiple of 3. */
static char *cjk(size_t n)
{
  static const char *H[] = {"\xe4\xb8\xad", "\xe6\x96\x87", "\xe9\x80\x9a", "\xe7\x9f\xa5", "\xe5\x86\x85", "\xe5\xae\xb9"};
  char *b = malloc(n + 1);
  size_t i = 0;
  for (unsigned k = 0; i + 3 <= n; k++, i += 3) memcpy(b + i, H[k % 6], 3);
  while (i < n) b[i++] = 'x';
  b[n] = 0;
  return b;
}
/* Forward until the page stops changing (at most max keys); returns the number of pages shown after page 1. */
static int forward_all(int max)
{
  int before = n_set, pages = 0;
  for (int k = 0; k < max; k++) {
    int s0 = n_set;
    key(TIO_STOCK_KEY_RIGHT, 1);
    if (n_set == s0) break;
    pages++;
  }
  (void)before;
  return pages;
}

/* ------------------------------------------------------------------ cases */
static void registration(void)
{
  reset_world();
  static void (*stock_cb)(void *) = (void (*)(void *))0x1;
  void *d = notif_scroll_add_event(&W_obj, stock_cb, TIO_STOCK_EVENT_KEY, W_page);
  CHECK(n_reg == 2 && d == dsc[0]);
  CHECK(regs[0].obj == &W_obj && regs[0].cb == stock_cb && regs[0].filter == TIO_STOCK_EVENT_KEY && regs[0].user == W_page);
  CHECK(regs[1].obj == &W_obj && regs[1].cb == notif_scroll_key && regs[1].filter == TIO_STOCK_EVENT_KEY && regs[1].user == W_page);
  CHECK(n_slot == 0 && n_malloc == 0 && n_free == 0 && W_calls() == 0);
  /* the guard off: exactly the same (this path is not gated, and it allocates nothing) */
  W_guard = 0;
  counts0();
  (void)notif_scroll_add_event(&W_obj, stock_cb, TIO_STOCK_EVENT_KEY, W_page);
  CHECK(n_reg == 2 && regs[1].cb == notif_scroll_key && n_slot == 0 && n_malloc == 0 && n_free == 0 && W_calls() == 0);
  /* any other filter, or no object or user: stock's call only */
  const uint32_t filters[] = {TIO_STOCK_EVENT_DELETE, 0x1cu, 0u};
  for (unsigned k = 0; k < 3; k++) {
    counts0();
    (void)notif_scroll_add_event(&W_obj, stock_cb, filters[k], W_page);
    CHECK(n_reg == 1 && regs[0].filter == filters[k]);
  }
  counts0();
  (void)notif_scroll_add_event(NULL, stock_cb, TIO_STOCK_EVENT_KEY, W_page);
  CHECK(n_reg == 1);
  counts0();
  (void)notif_scroll_add_event(&W_obj, stock_cb, TIO_STOCK_EVENT_KEY, NULL);
  CHECK(n_reg == 1);
}

/* Nothing past the gate runs: no slot lookup, no label read, no allocation, no set_text, no timer restart. */
static void refused(const char *what, int walks_indev)
{
  int bad = n_slot || n_get || n_mode || n_set || n_malloc || n_free || n_timer || (!walks_indev && n_next);
  if (bad) printf("FAIL %s: slot %d get %d mode %d set %d malloc %d free %d timer %d indev %d\n", what, n_slot, n_get, n_mode, n_set,
                  n_malloc, n_free, n_timer, n_next), failures++;
}
static void gate(void)
{
  char *body = latin(1200);
  struct { const char *what; int indev; } c[] = {
    {"no singleton", 0}, {"another user", 0}, {"kind 2", 0}, {"reply bar", 0}, {"not shown", 0}, {"guard off", 0},
    {"screen off", 1}, {"not focused", 1}, {"not editing", 1}, {"V: content hidden (smartflight)", 1}, {"no display timer", 1},
    {"key 9", 0}, {"key 0x3a", 0}};
  for (unsigned k = 0; k < sizeof c / sizeof *c; k++) {
    reset_world();
    stock_fill(&L1, body);
    Ev e = {W_page, TIO_STOCK_KEY_RIGHT};
    switch (k) {
      case 0: tio_notif_page = NULL; break;
      case 1: e.user = W_svc; break;
      case 2: W_page[TIO_STOCK_NOTIF_CARD_KIND] = 2; break;
      case 3: W_page[TIO_STOCK_NOTIF_CARD_REPLY] = 1; break;
      case 4: W_page[TIO_STOCK_NOTIF_CARD_SHOWN] = 0; break;
      case 5: W_guard = 0; break;
      case 6: W_screen_on = 0; break;
      case 7: W_focused = &W_other; break;
      case 8: W_editing = 0; break;
      case 9: W_content.hidden = 1; break;
      case 10: W_put(W_svc, TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER, NULL); break;
      case 11: e.key = 9; break;
      case 12: e.key = TIO_STOCK_KEY_CONFIRM; break;
    }
    counts0();
    card_step = 1;
    notif_scroll_key(&e);
    refused(c[k].what, c[k].indev);
    CHECK(ctl == NULL);
    if (k == 5) CHECK(n_next == 0 && n_guard == 1);
    if (k <= 4 || k >= 11) CHECK(n_guard == 0);   /* before G: stage 1 or the key filter refused */
    CHECK(card_step == 1);                        /* the record is not consumed by a refused KEY */
  }
  free(body);
}

/* P3: the gate true but the read was a stock poll (no record): no page; with the record: one page, consumed. */
static void step_record(void)
{
  reset_world();
  char *body = latin(1200);
  stock_fill(&L1, body);
  counts0();
  key(TIO_STOCK_KEY_RIGHT, 0);   /* the dark-screen wake: predicate false at the read, true at the KEY */
  CHECK(n_slot == 1 && n_malloc == 0 && n_set == 0 && n_get == 0 && n_timer == 0 && ctl == NULL);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_set == 1 && card_step == 0 && ctl && ctl->idx == 1 && n_timer == 1 && timer_ms == 10000);
  int set = n_set;
  key(TIO_STOCK_KEY_RIGHT, 0);   /* a second KEY in the same poll: the record was consumed */
  CHECK(n_set == set && ctl->idx == 1);
  free(body);
}

/* T6 and the control allocation: no lock state, then a failed control allocation; each KEY retries. */
static void slot_and_alloc(void)
{
  reset_world();
  char *body = latin(1200);
  stock_fill(&L1, body);
  char before[1300];
  strcpy(before, L1.text);
  lock_present = 0;
  counts0();
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_malloc == 0 && n_set == 0 && ctl == NULL && !strcmp(L1.text, before));
  lock_present = 1;
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl && ctl->idx == 1 && n_set == 1);
  reset_world();
  stock_fill(&L1, body);
  malloc_fail = 1;   /* the control block */
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl == NULL && n_set == 0 && n_mode == 0 && !strcmp(L1.text, before));
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl && ctl->idx == 1);
  /* a failed body allocation: page 1 stays stock's, the label in DOT mode, the next KEY retries */
  reset_world();
  stock_fill(&L1, body);
  key(TIO_STOCK_KEY_LEFT, 1);   /* LEFT allocates the control block and takes no body */
  CHECK(ctl && !ctl->body && n_malloc == 1 && n_set == 0);
  malloc_fail = 1;
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(!ctl->body && n_set == 0 && L1.mode == TIO_STOCK_LABEL_LONG_DOT && !strcmp(L1.text, before));
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->body && ctl->idx == 1);
  free(body);
}

/* P1 + M4: the lazy scheme across onDestroy -> onInit. */
static void rebuild(void)
{
  reset_world();
  char *body = latin(2000), *body2 = latin(1900);
  memcpy(body2, "Second ", 7);
  static void (*stock_cb)(void *) = (void (*)(void *))0x1;
  (void)notif_scroll_add_event(&W_obj, stock_cb, TIO_STOCK_EVENT_KEY, W_page);
  CHECK(n_malloc == 0);
  stock_fill(&L1, body);
  key(TIO_STOCK_KEY_RIGHT, 1);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_malloc == 2 && ctl && ctl->body && ctl->idx == 2);   /* the control block, then one body block */
  char *old_body = ctl->body;
  /* onDestroy: +0x10, +0x48 and the four label slots cleared; nothing of ours runs */
  W_put(W_page, TIO_STOCK_NOTIF_CARD_SERVICE, NULL);
  W_put(W_page, TIO_STOCK_NOTIF_CARD_OBJ, NULL);
  W_put(W_page, TIO_STOCK_NOTIF_CARD_BODY, NULL);
  /* onInit: a new card object and new labels, the registration again */
  static WObj new_obj;
  label_new(&L2, 5, 65);
  W_put(W_page, TIO_STOCK_NOTIF_CARD_OBJ, &new_obj);
  W_put(W_page, TIO_STOCK_NOTIF_CARD_BODY, &L2);
  W_focused = &new_obj;
  n_reg = 0;
  (void)notif_scroll_add_event(&new_obj, stock_cb, TIO_STOCK_EVENT_KEY, W_page);
  CHECK(n_reg == 2 && regs[0].filter == TIO_STOCK_EVENT_KEY && regs[1].filter == TIO_STOCK_EVENT_KEY);
  CHECK(n_malloc == 2 && n_free == 0 && ctl->body == old_body && live_size(old_body));
  /* a KEY on the rebuilt card: +0x10 stays NULL (I5 false), so it returns before the slot */
  stock_fill(&L2, body2);
  int slots = n_slot;
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_slot == slots && n_malloc == 2 && n_free == 0 && ctl->body == old_body);
  card_step = 0;
  /* test only, +0x10 restored: the first held KEY frees the old body once and takes the new one */
  W_put(W_page, TIO_STOCK_NOTIF_CARD_SERVICE, W_svc);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_free == 1 && n_malloc == 3 && ctl->body && ctl->label == &L2 && ctl->idx == 1);
  CHECK(!memcmp(ctl->body + NS_LEAD, "Second ", 7));
  CHECK(!strncmp(shown[n_shown - 1], "2\xC2\xBB ", 4));   /* page 2 of the new body, with its prefix */
  free(body);
  free(body2);
}

/* Pages of a body: forward to the end and back to page 1; the second forward pass gives byte-identical page texts (pages
   2 and on, each starting with its own prefix: a cut body's first pass also sets page 1 to the kept text and the mark). */
static int later_pages(char (*out)[4200], int max)
{
  int k = 0;
  for (int i = 0; i < n_shown && k < max; i++)
    if (prefixed(shown[i])) {
      CHECK(prefixed(shown[i]) == (unsigned)k + 2u);   /* in page order: 2, 3, ... */
      strcpy(out[k++], shown[i]);
    }
  return k;
}
static void round_trip(const char *body, int rows, int cols, int expect_mark)
{
  static char pass1[64][4200], pass2[64][4200];
  reset_world();
  label_new(&L1, rows, cols);
  stock_fill(&L1, body);
  int pages = forward_all(80);
  CHECK(pages >= 1);
  int n1 = later_pages(pass1, 64);
  CHECK(!L1.dotted);                                     /* the last page has no trailing dots */
  CHECK(expect_mark ? ends_with(L1.text, MARK) : !ends_with(L1.text, MARK));
  int idx = ctl->idx;
  for (int k = 0; k < idx; k++) key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(ctl->idx == 0);
  n_shown = 0;
  int m0 = n_malloc, f0 = n_free;
  forward_all(80);
  CHECK(n_malloc == m0 && n_free == f0);                 /* no re-take: page 1 is the module's own and unchanged */
  int n2 = later_pages(pass2, 64);
  CHECK(n1 == n2 && n1 == idx);
  for (int i = 0; i < n1 && i < n2; i++)
    if (strcmp(pass1[i], pass2[i])) { printf("FAIL page %d differs on the second pass\n", i + 2); failures++; break; }
}

/* Section 5.5 case 1: a 4,097-byte ASCII body, case 5 (not cut), the page cap, CJK. */
static void cut_cases(void)
{
  char *b = latin(4097);
  memcpy(b + 4090, "abcdefg", 7);   /* letters across the cap: keep = 4,096 */
  round_trip(b, 5, 65, 1);
  CHECK(ctl->text_len == 4096 && ctl->full_len == 4102);
  CHECK(!memcmp(ctl->body + NS_LEAD + 4096, MARK, 6) && ctl->body[NS_LEAD + 4102] == 0);
  free(b);
  /* case 2: 5 KB, Latin and CJK; CJK's byte 4,096 falls inside a 3-byte character (4,096 = 3 x 1,365 + 1) */
  b = latin(5000);
  round_trip(b, 5, 65, 1);
  CHECK(ctl->text_len <= 4096 && ctl->full_len == ctl->text_len + 6 && valid_utf8(ctl->body + NS_LEAD, ctl->text_len));
  free(b);
  b = cjk(5001);
  round_trip(b, 5, 65, 1);
  CHECK(ctl->text_len == 4095 && valid_utf8(ctl->body + NS_LEAD, ctl->full_len));
  CHECK(((unsigned char)b[4095] & 0xc0) == 0x80 || ((unsigned char)b[4096] & 0xc0) == 0x80);
  free(b);
  /* case 3: a cut exactly at the block end: 4,200 bytes, no space at 4,095..4,096: the block is 4,106 bytes and the mark
     fills its indices 4,099..4,104, the NUL is its last byte (ASan: a smaller block fails here) */
  b = latin(4200);
  memcpy(b + 4093, "wxyz", 4);
  reset_world();
  stock_fill(&L1, b);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(last_size == 4106 && live_size(ctl->body) == 4106 && ctl->text_len == 4096 && ctl->full_len == 4102);
  CHECK(!memcmp(ctl->body + 4099, MARK, 6) && ctl->body[4105] == 0);
  forward_all(80);
  CHECK(ends_with(L1.text, MARK) && !L1.dotted);
  free(b);
  /* case 5: not cut (4,096 bytes and less): no mark, full_len == text_len */
  b = latin(4096);
  round_trip(b, 5, 65, 0);
  CHECK(ctl->text_len == 4096 && ctl->full_len == 4096 && live_size(ctl->body) == 4106);
  free(b);
  b = latin(700);
  round_trip(b, 5, 65, 0);
  CHECK(ctl->full_len == 700 && live_size(ctl->body) == 3 + 700 + 6 + 1);
  free(b);
  /* the page cap: a body of 2,000 short lines (400 pages of 5 lines) stops on page 64 with its dots */
  b = malloc(4001);
  for (int i = 0; i < 4000; i += 2) { b[i] = 'a'; b[i + 1] = '\n'; }
  b[4000] = 0;
  reset_world();
  stock_fill(&L1, b);
  for (int k = 0; k < 100; k++) key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->idx == 63 && L1.dotted);   /* page 64 (a literal: the cap is checked, not echoed) */
  free(b);
}

/* Section 5.5 case 4: a page that would start at the mark. Page 1 is cut at 3,000; page 2 ("2» " and the rest, mark
   included) is cut (a) right where the kept text ends, (b) between U+2026 and U+25A0, (c) one character before the kept
   text's end. The next page (3) starts at the kept text's last character and shows the mark after its own prefix. */
static size_t c4_text_len, c4_case;
static long c4_cut(const char *t, size_t n)
{
  if (strncmp(t, "2\xC2\xBB ", 4)) return n > 3000 ? 3000 : -1;   /* page 1 (and page 3, which fits) */
  if (n != 4 + (c4_text_len + 6) - 3000) return -1;                 /* page 2 must be the rest, mark included */
  size_t at_text_end = 4 + c4_text_len - 3000;
  return (long)(c4_case == 0 ? at_text_end : c4_case == 1 ? at_text_end + 3 : at_text_end - 1);
}
static void mark_page(void)
{
  for (c4_case = 0; c4_case < 3; c4_case++) {
    char *b = latin(4500);
    memcpy(b + 4090, "abcdefghij", 10);
    memcpy(b + 2998, "LMNOP", 5);
    reset_world();
    force_cut = c4_cut;
    c4_text_len = 4096;
    stock_fill(&L1, b);
    key(TIO_STOCK_KEY_RIGHT, 1);
    CHECK(ctl->idx == 1 && ctl->offs[1] == 3000);
    key(TIO_STOCK_KEY_RIGHT, 1);
    CHECK(ctl->idx == 2 && ctl->offs[2] == 4095);                   /* the kept text's last character */
    char want[32];
    snprintf(want, sizeof want, "3\xC2\xBB %c%s", b[4095], MARK);
    CHECK(!strcmp(L1.text, want) && !L1.dotted);
    int s0 = n_set;
    key(TIO_STOCK_KEY_RIGHT, 1);
    CHECK(n_set == s0 && ctl->idx == 2);                            /* that page is the last */
    free(b);
  }
  /* a body of only spaces past the cap: the kept text is empty and page 1 is the mark alone */
  char *sp = malloc(5001);
  memset(sp, ' ', 5000);
  sp[5000] = 0;
  reset_world();
  stock_fill(&L1, sp);
  CHECK(L1.dotted);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->text_len == 0 && ctl->full_len == 6 && !strcmp(L1.text, MARK) && n_set == 1);
  int m0 = n_malloc;
  for (int k = 0; k < 3; k++) key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_malloc == m0 && n_set == 1 && ctl->idx == 0);
  free(sp);
}

/* Section 5.5 case 6: the module's own page 1 after a step back, with full_len <= 4,096 (both thresholds), and the
   positive control; then a stock refill that differs only past the kept text re-takes, an identical one does not. */
static char *c6_body(int which)
{
  char *b = latin(4200);
  memset(b + 4080, 'k', 20);
  if (which == 0) { memset(b + 4090, ' ', 6); b[4096] = 'q'; }                               /* keep 4,090 */
  if (which == 1) { memset(b + 4090, ' ', 3); memcpy(b + 4093, "\xf0\x9f\x98\x80", 4); }     /* back-off 3, trim 3 */
  if (which == 2) { memset(b + 4091, ' ', 5); b[4096] = 'q'; }                               /* keep 4,091: the control */
  return b;
}
static void own_page1(void)
{
  const unsigned want_keep[3] = {4090, 4090, 4091};
  for (int which = 0; which < 3; which++) {
    char *b = c6_body(which);
    reset_world();
    stock_fill(&L1, b);
    key(TIO_STOCK_KEY_RIGHT, 1);
    CHECK(ctl->text_len == want_keep[which] && ctl->full_len == want_keep[which] + 6);
    CHECK(ctl->full_len <= 4096 || which == 2);
    unsigned tl = ctl->text_len, fl = ctl->full_len;
    char page2[4200];
    strcpy(page2, shown[n_shown - 1]);
    key(TIO_STOCK_KEY_LEFT, 1);                                     /* page 1: the module's own (kept text and mark) */
    CHECK(ctl->idx == 0);
    int m0 = n_malloc, f0 = n_free;
    key(TIO_STOCK_KEY_RIGHT, 1);
    CHECK(n_malloc == m0 && n_free == f0 && ctl->text_len == tl && ctl->full_len == fl && ctl->idx == 1);
    CHECK(!strcmp(shown[n_shown - 1], page2) && !strncmp(page2, "2\xC2\xBB ", 4));   /* (g): page 2 with its prefix */
    forward_all(80);
    CHECK(ends_with(L1.text, MARK) && !L1.dotted);
    free(b);
  }
  /* a stock refill on page 1 with the same first 4,090 bytes and letters where body 0 had spaces: re-taken */
  char *b = c6_body(0), *b2 = c6_body(0);
  memset(b2 + 4090, 'z', 6);
  reset_world();
  stock_fill(&L1, b);
  key(TIO_STOCK_KEY_RIGHT, 1);
  key(TIO_STOCK_KEY_LEFT, 1);
  stock_fill(&L1, b2);
  int m0 = n_malloc, f0 = n_free;
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_free == f0 + 1 && n_malloc == m0 + 1 && ctl->text_len == 4096 && ctl->idx == 1);
  /* a stock refill on page 1 identical to body 0: not re-taken (stock's full text, whose cut lands where the kept one did) */
  reset_world();
  stock_fill(&L1, b);
  key(TIO_STOCK_KEY_RIGHT, 1);
  key(TIO_STOCK_KEY_LEFT, 1);
  stock_fill(&L1, b);
  m0 = n_malloc; f0 = n_free;
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_free == f0 && n_malloc == m0 && ctl->text_len == 4090 && ctl->idx == 1);
  free(b);
  free(b2);
}

/* Section 5.5 case 7: a fitting body that ends in ASCII "...": no allocation, no free, no set_text over 5 keys; the same
   body ending in U+2026 returns at the dots check (no long-mode call at all). */
static void fitting_dots(void)
{
  reset_world();
  stock_fill(&L1, "See you...");
  key(TIO_STOCK_KEY_LEFT, 1);   /* the control block exists from an earlier KEY */
  CHECK(ctl != NULL);
  counts0();
  for (int k = 0; k < 5; k++) {
    key(TIO_STOCK_KEY_RIGHT, 1);
    CHECK(L1.mode == TIO_STOCK_LABEL_LONG_DOT && !strcmp(L1.text, "See you..."));
  }
  CHECK(n_malloc == 0 && n_free == 0 && n_set == 0 && n_mode == 10);
  stock_fill(&L1, "See you\xe2\x80\xa6");
  counts0();
  for (int k = 0; k < 5; k++) key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_malloc == 0 && n_free == 0 && n_set == 0 && n_mode == 0);
  /* a short body and an empty body: nothing */
  stock_fill(&L1, "Short message");
  counts0();
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_malloc == 0 && n_set == 0 && n_mode == 0);
  stock_fill(&L1, "");
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_malloc == 0 && n_set == 0 && n_mode == 0);
}

/* The dots can cover exactly the text's last three bytes: stock drops the line feed at the end of the last visible line and writes the dots there, so the cut
   text of a body that ends in a line feed and two letters is as long as the body. The rest is on page 2 all the same. */
static long last_three(const char *text, size_t n)
{
  return n > 3 && !strncmp(text, "one\n", 4) ? (long)n - 3 : -1;
}
static void short_rest(void)
{
  static const char *const body[2] = {"one\ntwo\nthree\nfour\nfive\nok", "one\ntwo\nthree\nfour\nfive\n:)"};
  static const char *const page2[2] = {"2\xc2\xbb ok", "2\xc2\xbb :)"};
  for (int i = 0; i < 2; i++) {
    reset_world();
    force_cut = last_three;
    stock_fill(&L1, body[i]);
    CHECK(!strcmp(L1.text, "one\ntwo\nthree\nfour\nfive..."));
    key(TIO_STOCK_KEY_RIGHT, 1);
    CHECK(ctl && ctl->idx == 1 && !strcmp(L1.text, page2[i]));
    key(TIO_STOCK_KEY_RIGHT, 1);
    CHECK(ctl && ctl->idx == 1);                          /* the last page */
    key(TIO_STOCK_KEY_LEFT, 1);
    CHECK(ctl && ctl->idx == 0 && !strcmp(L1.text, "one\ntwo\nthree\nfour\nfive..."));
    key(TIO_STOCK_KEY_RIGHT, 1);
    CHECK(ctl && ctl->idx == 1);
  }
  force_cut = NULL;
}

/* The timer guards and the second card mid-paging. */
static void timer_and_second_card(void)
{
  char *b = latin(2000), *b2 = latin(1500);
  memcpy(b2, "Other card ", 11);
  reset_world();
  stock_fill(&L1, b);
  W_svc[TIO_STOCK_NOTIF_SVC_FOCUS_SECONDS] = 0;   /* focusTime 0 (no settings yet): the timer is left alone */
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->idx == 1 && n_timer == 0);
  W_svc[TIO_STOCK_NOTIF_SVC_FOCUS_SECONDS] = 7;
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->idx == 2 && n_timer == 1 && timer_ms == 7000);
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(ctl->idx == 1 && n_timer == 2);
  /* a second card arrives while page 2 is shown: stock's fill sets its text; LEFT drops the state and does nothing,
     RIGHT takes the new body */
  stock_fill(&L1, b2);
  int f0 = n_free, s0 = n_set;
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(n_free == f0 + 1 && !ctl->body && n_set == s0);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->body && !memcmp(ctl->body + NS_LEAD, "Other card ", 11) && ctl->idx == 1);
  free(b);
  free(b2);
}

/* TMG24 F4: a step of the hold's kept remainder alone (card_step 2) continues the pages of the card it was turned on, and
   never starts pages: on a card that replaced that one it drops the old state and does nothing, and with no state it takes
   no body; a fresh step (1) after it pages the new card as before. */
static void remainder_step(void)
{
  char *b = latin(2000), *b2 = latin(1500);
  memcpy(b2, "Other card ", 11);
  reset_world();
  stock_fill(&L1, b);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl && ctl->idx == 1);
  card_step = 2;                              /* the remainder continues the same card: page 3 */
  notif_scroll_key(&(Ev){W_page, TIO_STOCK_KEY_RIGHT});
  CHECK(ctl->idx == 2 && card_step == 0);
  stock_fill(&L1, b2);                        /* card B replaces A inside the 250 ms window */
  int f0 = n_free, s0 = n_set, m0 = n_malloc;
  card_step = 2;
  notif_scroll_key(&(Ev){W_page, TIO_STOCK_KEY_RIGHT});
  CHECK(n_free == f0 + 1 && !ctl->body && n_set == s0 && n_malloc == m0 && card_step == 0);   /* A dropped, B not paged */
  card_step = 2;                              /* no state: a remainder step takes no body */
  notif_scroll_key(&(Ev){W_page, TIO_STOCK_KEY_RIGHT});
  CHECK(!ctl->body && n_set == s0 && n_malloc == m0 && card_step == 0);
  key(TIO_STOCK_KEY_RIGHT, 1);                /* the user's own step on B pages it */
  CHECK(ctl->body && !memcmp(ctl->body + NS_LEAD, "Other card ", 11) && ctl->idx == 1);
  free(b);
  free(b2);
}

/* A card layout pass between KEYs. Every G-true layout pass of the card (the fill's, or the language callback's
   re-layout of the shown item) runs S2t, which sets each label's font (notif_card_measure_font). The font write refreshes
   the body label: LVGL puts the bytes under its dots back and cuts again in DOT mode (lv_label_refr_text), modelled here
   by label_refresh. Paging never measures text, and the layout reads the item's body, not the label's text, so:
   - with the same font and box the cut lands where it was: the page shown is still recognised, RIGHT and LEFT go on
     exactly as with no layout pass, and the refresh allocates and frees nothing;
   - with a different box (the layout gives the body another size) the page is still recognised, the new cut becomes that
     page's end, and the next page starts right after it (no text lost, none repeated). */
static void label_refresh(Label *L) { label_undots(L); label_dots(L); }
static void layout_pass(void)
{
  char *b = latin(3000);
  char ref[8][4200];
  int nref = 0;
  reset_world();                                 /* the reference: no layout pass */
  stock_fill(&L1, b);
  for (int k = 0; k < 3; k++) key(TIO_STOCK_KEY_RIGHT, 1);
  key(TIO_STOCK_KEY_LEFT, 1);
  for (int i = 0; i < n_shown && nref < 8; i++) strcpy(ref[nref++], shown[i]);
  CHECK(nref == 4 && ctl->idx == 2);
  reset_world();                                 /* the same keys with a layout pass before each */
  stock_fill(&L1, b);
  for (int k = 0; k < 3; k++) {
    char before[4200];
    strcpy(before, L1.text);
    int m0 = n_malloc, f0 = n_free, s0 = n_set;
    label_refresh(&L1);
    CHECK(!strcmp(L1.text, before) && n_malloc == m0 && n_free == f0 && n_set == s0);
    key(TIO_STOCK_KEY_RIGHT, 1);
  }
  label_refresh(&L1);
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(n_shown == nref && ctl->idx == 2);
  for (int i = 0; i < n_shown && i < nref; i++) CHECK(!strcmp(shown[i], ref[i]));
  /* a box change while page 3 is shown: one row fewer */
  const size_t off3 = ctl->offs[2];
  L1.rows = 4;
  label_refresh(&L1);
  const size_t n = strlen(L1.text);
  CHECK(n >= 7 && !memcmp(L1.text, "3\xC2\xBB ", 4) && !memcmp(L1.text + n - 3, "...", 3));
  size_t next = off3 + (n - 4 - 3);              /* the visible bytes of page 3 after its prefix */
  while (next < ctl->text_len && (ctl->body[NS_LEAD + next] == ' ' || ctl->body[NS_LEAD + next] == '\n')) next++;
  CHECK(!memcmp(L1.text + 4, ctl->body + NS_LEAD + off3, n - 7));
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->idx == 3 && ctl->offs[3] == next && !memcmp(L1.text, "4\xC2\xBB ", 4));
  CHECK(!memcmp(L1.text + 4, ctl->body + NS_LEAD + next, 16));
  key(TIO_STOCK_KEY_LEFT, 1);                    /* back to page 3, cut by the new box */
  CHECK(ctl->idx == 2 && !memcmp(L1.text + 4, ctl->body + NS_LEAD + off3, 16));
  free(b);
}


/* ------------------------------------------------------------------ the page prefix: pages 2 and later start with their
   number, U+00BB and a space in place of "..."; page 1 has none */

/* force_cut for the prefix cases: a page's text is cut after fc_bytes body bytes (after its prefix), except page fc_free,
   which the label's own model cuts; with fc_only1 only page 1 is cut so. */
static size_t fc_bytes;
static unsigned fc_free;
static int fc_only1;
static long fixed_cut(const char *t, size_t n)
{
  unsigned pg = prefixed(t);
  size_t wl = 0;
  char b[8];
  if (pg) wl = pfx(pg, b);
  else pg = 1;
  if (pg == fc_free || (fc_only1 && pg != 1)) return -1;
  return n > wl + fc_bytes + 3 ? (long)(wl + fc_bytes) : -1;
}
static void fixed(size_t bytes, unsigned free_page, int only1)
{
  force_cut = fixed_cut;
  fc_bytes = bytes;
  fc_free = free_page;
  fc_only1 = only1;
}
static char *letters(size_t n)
{
  char *b = malloc(n + 1);
  for (size_t i = 0; i < n; i++) b[i] = (char)('a' + (i * 7 + i / 26) % 26);
  b[n] = 0;
  return b;
}

/* Forward from page 1 (as the label shows it now, before the first step) to the last page, or max steps, checking every
   page: its text starts with exactly its own prefix and then its own bytes; it starts where the page before ended (only
   spaces and newlines between: no byte lost, none repeated); with end_at_end the last page ends at the kept text's end
   (the mark included). The kept text is checked against the body stock showed. Each page's label text goes to snap[page].
   Returns the last page's number. */
static char snap[NS_PAGES + 2][4200];
static unsigned walk(const char *orig, int max, int end_at_end)
{
  size_t n = strlen(L1.text);
  CHECK(L1.dotted && !prefixed(L1.text) && n >= 3);
  size_t end = n - 3, len = 0;                     /* page 1's bytes before its dots */
  CHECK(!memcmp(L1.text, orig, end));
  strcpy(snap[1], L1.text);
  unsigned page = 1;
  const char *full = NULL;
  for (int k = 0; k < max; k++) {
    int s0 = n_set;
    key(TIO_STOCK_KEY_RIGHT, 1);
    if (n_set == s0) break;
    if (!full) {                                   /* the kept text: the body's first text_len bytes, then the mark when cut */
      full = ctl->body + NS_LEAD;
      len = ctl->full_len;
      CHECK(!memcmp(full, orig, ctl->text_len));
      CHECK(len == ctl->text_len || (len == ctl->text_len + 6u && !memcmp(full + ctl->text_len, MARK, 6)));
    }
    page++;
    CHECK(ctl->idx + 1u == page);
    char want[8];
    const size_t wl = pfx(page, want), off = ctl->offs[ctl->idx], m = strlen(L1.text), dots = L1.dotted ? 3u : 0u;
    if (m < wl + dots || memcmp(L1.text, want, wl)) { printf("FAIL page %u does not start with its prefix %s\n", page, want); failures++; continue; }
    int gap_ok = off >= end;
    for (size_t i = end; gap_ok && i < off; i++) gap_ok = full[i] == ' ' || full[i] == '\n';
    if (!gap_ok) { printf("FAIL page %u starts at %zu, the page before ended at %zu\n", page, off, end); failures++; }
    const size_t vis = m - wl - dots;
    if (off + vis > len || memcmp(L1.text + wl, full + off, vis)) { printf("FAIL page %u's bytes differ from the kept text at %zu\n", page, off); failures++; }
    end = off + vis;
    if (page < sizeof snap / sizeof *snap) strcpy(snap[page], L1.text);
  }
  if (end_at_end) CHECK(!L1.dotted && full && end == len);
  return page;
}

/* (a)-(d): a body of 2,600 letters whose pages are cut after 40 body bytes each, so page k starts at byte 40 (k - 1).
   Pages 2, 9, 10 and 64 start with exactly 32 C2 BB 20, 39 C2 BB 20, 31 30 C2 BB 20 and 36 34 C2 BB 20, then their own
   first byte; every page starts where the one before ended (a lead of 3, or of 4 on pages 10-64, starts them late); round
   trips across 9 <-> 10 and 63 <-> 64 give byte-identical texts; on page 64 a RIGHT makes no set_text and no timer
   restart. */
static void prefix_pages(void)
{
  char *b = letters(2600);
  reset_world();
  fixed(40, 0, 0);
  stock_fill(&L1, b);
  unsigned last = walk(b, 100, 0);
  CHECK(last == 64 && ctl->idx == 63 && L1.dotted);
  for (unsigned k = 2; k <= 64 && k <= last; k++)
    if (ctl->offs[k - 1] != 40u * (k - 1)) { printf("FAIL page %u starts at %u, not %u\n", k, ctl->offs[k - 1], 40u * (k - 1)); failures++; break; }
  static const unsigned at[] = {2, 9, 10, 64};
  static const char *const bytes[] = {"\x32\xC2\xBB\x20", "\x39\xC2\xBB\x20", "\x31\x30\xC2\xBB\x20", "\x36\x34\xC2\xBB\x20"};
  for (int i = 0; i < 4; i++) {
    const size_t wl = strlen(bytes[i]);
    CHECK(!memcmp(snap[at[i]], bytes[i], wl) && snap[at[i]][wl] == b[40 * (at[i] - 1)]);
  }
  int s0 = n_set, t0 = n_timer;                    /* (d) page 64: RIGHT does nothing */
  key(TIO_STOCK_KEY_RIGHT, 1);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_set == s0 && n_timer == t0 && ctl->idx == 63 && !strcmp(L1.text, snap[64]));
  key(TIO_STOCK_KEY_LEFT, 1);                      /* (c) 64 -> 63 -> 64 */
  CHECK(ctl->idx == 62 && !strcmp(L1.text, snap[63]) && n_timer == t0 + 1);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->idx == 63 && !strcmp(L1.text, snap[64]));
  for (int k = 0; k < 64 && ctl->idx > 9; k++) key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(ctl->idx == 9 && !strcmp(L1.text, snap[10]));
  key(TIO_STOCK_KEY_LEFT, 1);                      /* 10 -> 9 -> 10 */
  CHECK(ctl->idx == 8 && !strcmp(L1.text, snap[9]));
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->idx == 9 && !strcmp(L1.text, snap[10]));
  free(b);
}

/* A first word that just fits after the prefix, and one that just does not (word mode, 5 rows of 65 units: "2» " takes
   3 units, "10» " 4, so line 1 has 62 or 61 units left). The pages before the one tested are cut after 20 body bytes each;
   the page tested is cut by the label's own model. Its first word is followed by "abcd " pieces, 13 to a line. Fits: line
   1 holds the prefix and the word, lines 2-5 52 pieces. Does not fit: the word moves whole to line 2, lines 3-5 hold 39
   pieces, one line less. The dots take the last three characters before the box end ("cd " of the last piece shown), so
   the next page starts at that piece's third letter. A "..." lead (3 units, glued to the word) differs on both pages. */
static void fit_case(unsigned page, size_t wlen, size_t pieces)
{
  const size_t before = 20u * (page - 1u), n = before + wlen + 1 + 5 * 120;
  char *b = malloc(n + 1);
  for (size_t i = 0; i < before + wlen; i++) b[i] = (char)('A' + i % 26);
  b[before + wlen] = ' ';
  for (size_t i = before + wlen + 1; i < n; i += 5) memcpy(b + i, "abcd ", 5);
  b[n] = 0;
  reset_world();
  L1.word = 1;
  fixed(20, page, 0);
  stock_fill(&L1, b);
  for (unsigned k = 1; k < page; k++) key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl && ctl->idx + 1u == page && ctl->offs[page - 1] == before);
  char want[8];
  const size_t wl = pfx(page, want);
  CHECK(!memcmp(L1.text, want, wl) && !memcmp(L1.text + wl, b + before, wlen + 1));
  key(TIO_STOCK_KEY_RIGHT, 1);
  const size_t next = before + wlen + 1 + 5 * pieces - 3;
  if (!(ctl->idx == page && ctl->offs[page] == next)) {
    printf("FAIL page %u, word of %zu: the next page starts at %u, not %zu\n", page, wlen, ctl->offs[ctl->idx], next);
    failures++;
  }
  free(b);
}
static void first_word(void)
{
  fit_case(2, 62, 52);    /* "2» " and 62 letters: 65 units, fits */
  fit_case(2, 63, 39);    /* 66: the word moves to line 2 */
  fit_case(10, 61, 52);   /* "10» " and 61 letters: 65, fits */
  fit_case(10, 62, 39);   /* 66: moves to line 2 (after a 1-digit prefix or "..." it would fit) */
  fit_case(9, 62, 52);    /* page 9 still holds 62 */
}

/* CJK first line: the page tested starts with hanzi (two units each, a break between any two): line 1 holds (65 - 3) / 2
   = 31 after "2» " and (65 - 4) / 2 = 30 after "10» ", lines 2-5 hold 32 each; the dots take the last three hanzi shown. */
static void cjk_case(unsigned page, size_t hz)
{
  const size_t before = 20u * (page - 1u);
  char *h = cjk(3 * 400), *b = malloc(before + 3 * 400 + 1);
  for (size_t i = 0; i < before; i++) b[i] = (char)('A' + i % 26);
  memcpy(b + before, h, 3 * 400 + 1);
  reset_world();
  L1.word = 1;
  fixed(20, page, 0);
  stock_fill(&L1, b);
  for (unsigned k = 1; k < page; k++) key(TIO_STOCK_KEY_RIGHT, 1);
  char want[8];
  const size_t wl = pfx(page, want);
  CHECK(ctl && ctl->idx + 1u == page && !memcmp(L1.text, want, wl) && !memcmp(L1.text + wl, h, 6));
  CHECK(valid_utf8(L1.text, strlen(L1.text)));
  key(TIO_STOCK_KEY_RIGHT, 1);
  if (!(ctl->idx == page && ctl->offs[page] == before + 3 * hz)) {
    printf("FAIL CJK page %u: the next page starts at %u, not %zu\n", page, ctl->offs[ctl->idx], before + 3 * hz);
    failures++;
  }
  CHECK(prefixed(L1.text) == page + 1u);
  CHECK(((unsigned char)L1.text[wl] & 0xc0u) != 0x80u && valid_utf8(L1.text + wl, 6));   /* the next page starts on a hanzi */
  free(h);
  free(b);
}
static void cjk_first(void)
{
  cjk_case(2, 31 + 4 * 32 - 3);
  cjk_case(10, 30 + 4 * 32 - 3);
}

/* (h) and the emoji case: a label with other advances, as the 20 px fallback chain draws them (U+00BB two units, a 4-byte
   character three). Page 2 starts with an emoji the 16 px font lacks (page 1 cut right before it); later pages are cut by
   the label's own model. The module never measures: each page starts with its prefix and the pages reassemble. */
static void fallback_emoji(void)
{
  const char *unit = "\xF0\x9F\x98\x80 ok then fine \xF0\x9F\x98\x80\xF0\x9F\x98\x80 word ";
  const size_t ul = strlen(unit), n = 30 + 110 * ul;
  char *b = malloc(n + 1);
  memset(b, 'x', 30);
  for (size_t i = 30; i < n; i += ul) memcpy(b + i, unit, ul);
  b[n] = 0;
  reset_world();
  L1.word = 1;
  L1.w2 = 2;
  L1.w4 = 3;
  fixed(30, 0, 1);
  stock_fill(&L1, b);
  unsigned last = walk(b, 80, 1);
  CHECK(last >= 10 && !memcmp(snap[2], "2\xC2\xBB \xF0\x9F\x98\x80", 8));
  free(b);
}

/* (e) page 2 at off 1 (page 1 shows one byte): the prefix uses the whole 3-byte room and the kept text's first byte, inside
   the exact-size block (ASan), the set_text source rule holds, and every byte is put back. */
static long one_byte_cut(const char *t, size_t n) { return prefixed(t) ? -1 : n > 4 ? 1 : -1; }
static void off_one(void)
{
  char *b = latin(1200);
  reset_world();
  force_cut = one_byte_cut;
  stock_fill(&L1, b);
  CHECK(L1.dotted && L1.dot_at == 1);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl && ctl->idx == 1 && ctl->offs[1] == 1 && live_size(ctl->body) == 3 + 1200 + 6 + 1);
  char want[1300];
  snprintf(want, sizeof want, "2\xC2\xBB %s", b + 1);
  CHECK(n_shown >= 1 && !strcmp(shown[n_shown - 1], want));
  CHECK(!memcmp(ctl->body + NS_LEAD, b, 1200) && ctl->body[NS_LEAD + 1200] == 0);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->idx == 2 && prefixed(L1.text) == 3);
  key(TIO_STOCK_KEY_LEFT, 1);
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(ctl->idx == 0 && !strcmp(shown[n_shown - 1], b) && !memcmp(ctl->body + NS_LEAD, b, 1200));
  free(b);
}

/* (f) the refusal of show_page (the bytes before a page fewer than its prefix; unreachable, so forced here): no set_text,
   no timer restart, the index step undone, the label unchanged. LEFT: page 2's start poked to 0 while page 3 is shown.
   RIGHT: a body of one letter, page 9's start poked to 0 and its label cut after one body byte, so page 10 would start at
   byte 1 with a 5-byte prefix. */
static void refusal(void)
{
  char *b = latin(2000);
  reset_world();
  stock_fill(&L1, b);
  key(TIO_STOCK_KEY_RIGHT, 1);
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->idx == 2);
  char p3[4200];
  strcpy(p3, L1.text);
  const uint16_t keep = ctl->offs[1];
  ctl->offs[1] = 0;
  int s0 = n_set, t0 = n_timer;
  key(TIO_STOCK_KEY_LEFT, 1);
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(n_set == s0 && n_timer == t0 && ctl->idx == 2 && !strcmp(L1.text, p3));
  ctl->offs[1] = keep;
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(ctl->idx == 1 && n_set == s0 + 1 && n_timer == t0 + 1 && prefixed(L1.text) == 2);
  free(b);
  b = malloc(2001);
  memset(b, 'a', 2000);
  b[2000] = 0;
  reset_world();
  fixed(10, 0, 0);
  stock_fill(&L1, b);
  for (int k = 0; k < 8; k++) key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(ctl->idx == 8 && prefixed(L1.text) == 9);
  ctl->offs[8] = 0;
  fixed(1, 0, 0);
  label_undots(&L1);
  label_dots(&L1);
  CHECK(!strcmp(L1.text, "9\xC2\xBB a..."));
  s0 = n_set;
  t0 = n_timer;
  key(TIO_STOCK_KEY_RIGHT, 1);
  CHECK(n_set == s0 && n_timer == t0 && ctl->idx == 8 && !strcmp(L1.text, "9\xC2\xBB a..."));
  free(b);
}

/* The 4,096 / 4,097 boundary and the way back: a 4,097-byte body is cut (4,096 kept and the mark), its last page starts
   with its own prefix and ends in the mark; LEFT back to page 1 gives each page's text again and then page 1 as stock cut
   it, with no prefix (the text handed is the kept text and the mark). A 4,096-byte body is not cut: no mark. */
static void cap_boundary(void)
{
  char *b = latin(4097);
  memcpy(b + 4090, "abcdefg", 7);
  reset_world();
  stock_fill(&L1, b);
  unsigned last = walk(b, 80, 1);
  CHECK(ctl->text_len == 4096 && ctl->full_len == 4102 && last >= 10);
  CHECK(prefixed(L1.text) == last && ends_with(L1.text, MARK) && !L1.dotted);
  for (unsigned k = last; k > 2; k--) {
    key(TIO_STOCK_KEY_LEFT, 1);
    if (strcmp(L1.text, snap[k - 1])) { printf("FAIL back to page %u: the text differs\n", k - 1); failures++; break; }
  }
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(ctl->idx == 0 && !prefixed(L1.text) && !strcmp(L1.text, snap[1]));
  CHECK(!strcmp(shown[n_shown - 1], ctl->body + NS_LEAD) && ends_with(shown[n_shown - 1], MARK));
  int s0 = n_set;
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(n_set == s0 && ctl->idx == 0);
  free(b);
  b = latin(4096);
  reset_world();
  stock_fill(&L1, b);
  last = walk(b, 80, 1);
  CHECK(ctl->full_len == 4096 && prefixed(L1.text) == last && !ends_with(L1.text, MARK) && !strstr(L1.text, MARK));
  free(b);
}

/* The prefix is never drawn while paging is off (G off: the guard tripped, off or not decided): no set_text at all over
   RIGHT and LEFT keys; and with G going off on page 3, the keys do nothing more (the label keeps page 3) until G is on. */
static void guard_off(void)
{
  char *b = latin(3000);
  reset_world();
  W_guard = 0;
  stock_fill(&L1, b);
  char before[3100];
  strcpy(before, L1.text);
  for (int k = 0; k < 5; k++) key(TIO_STOCK_KEY_RIGHT, 1);
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(n_set == 0 && n_malloc == 0 && ctl == NULL && !strcmp(L1.text, before) && !strstr(L1.text, "\xC2\xBB"));
  reset_world();
  stock_fill(&L1, b);
  key(TIO_STOCK_KEY_RIGHT, 1);
  key(TIO_STOCK_KEY_RIGHT, 1);
  char p3[4200];
  strcpy(p3, L1.text);
  CHECK(prefixed(p3) == 3);
  int s0 = n_set, t0 = n_timer;
  W_guard = 0;
  for (int k = 0; k < 3; k++) {
    key(TIO_STOCK_KEY_RIGHT, 1);
    key(TIO_STOCK_KEY_LEFT, 1);
  }
  CHECK(n_set == s0 && n_timer == t0 && ctl->idx == 2 && !strcmp(L1.text, p3));
  W_guard = 1;
  key(TIO_STOCK_KEY_LEFT, 1);
  CHECK(ctl->idx == 1 && prefixed(L1.text) == 2);
  free(b);
}

static const struct { const char *name; void (*fn)(void); } CASES[] = {
  {"registration", registration}, {"gate", gate}, {"step_record", step_record}, {"slot_and_alloc", slot_and_alloc},
  {"rebuild", rebuild}, {"cut_cases", cut_cases}, {"mark_page", mark_page}, {"own_page1", own_page1},
  {"fitting_dots", fitting_dots}, {"short_rest", short_rest}, {"timer_and_second_card", timer_and_second_card}, {"layout_pass", layout_pass},
  {"prefix_pages", prefix_pages}, {"first_word", first_word}, {"cjk_first", cjk_first}, {"fallback_emoji", fallback_emoji},
  {"off_one", off_one}, {"refusal", refusal}, {"cap_boundary", cap_boundary}, {"guard_off", guard_off},
  {"remainder_step", remainder_step},
};

/* With an argument, only the case of that name runs (the kill-check runs each prefix case alone against the old code). */
int main(int argc, char **argv)
{
  int ran = 0;
  for (size_t i = 0; i < sizeof CASES / sizeof *CASES; i++) {
    if (argc > 1 && strcmp(argv[1], CASES[i].name)) continue;
    const int f0 = failures;
    CASES[i].fn();
    ran++;
    if (failures != f0) printf("CASE %s: %d failures\n", CASES[i].name, failures - f0);
  }
  if (!ran) { printf("FAIL no case named %s\n", argc > 1 ? argv[1] : "?"); failures++; }
  reset_world();
  free(L1.text);
  free(L2.text);
  free(W_page);
  printf("notif_scroll_test: %s\n", failures ? "FAILED" : "PASS");
  return failures != 0;
}
