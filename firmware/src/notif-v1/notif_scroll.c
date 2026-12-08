/* TMG23: the knob pages the notification card's body (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, section
   5; ported from the emulator prototype feat/tmg23-notif-scroll, decomp scroll/PROTO.md). LVGL thread only.

   The card cuts a long body at its box with "..." (the body label's DOT long mode). Each knob step forward shows the next
   page of the body in the same label, each step back the previous one. Page 1 is the card as stock drew it. A later page
   starts with its page prefix, the page number, U+00BB and a space ("2» ", "10» "; owner tweak 2, decomp paging
   DESIGN-R2-CORRECTIONS.md item 4), in place of the "..." the prototype put there; a page with more text after it ends
   with "..." (the label's own DOT cut); the last page has no trailing dots. The card never changes size: the layout
   measures the item's body, not the label's text.

   How a page is cut. The label stays in DOT mode. LVGL writes the dots into the label's own copy of the text, so the
   label's text is the visible part plus "...". The next page starts right after the visible part (leading spaces and
   newlines skipped); the module sets the label's text to the page prefix plus at most NS_CHUNK bytes of the rest, and the
   label's DOT cut finds the next page end with its own line breaking. The module never computes a line break.

   The body. On the first forward step the module takes the full body from the label (long mode WRAP makes LVGL put back
   the characters under the dots; then DOT again) into a body block from the LVGL heap: NS_LEAD bytes of room before the
   kept text, the kept text, room for the cut mark, a NUL. A page's prefix (4 or 5 bytes) is written into the bytes just
   before its start: the room and the previous pages' bytes, which are put back after the set_text. Every forward step
   advances at least one byte, so page k starts at byte k - 1 or later and its prefix never needs more than the 3 bytes of
   room (item 4's bound; show_page refuses a page that would). A body over NS_CAP bytes is cut at a UTF-8 boundary at or
   before NS_CAP, trailing spaces and newlines dropped, and the cut mark "…■" (U+2026 U+25A0, owner answer 6) appended, so
   the last page shows it. Every text the module hands to the label lies inside the body block, never inside the label's
   own text: lv_label_set_text frees that text before it copies (section 5.2).

   When the state is dropped. Before each step the module checks that the label shows the page it set. Stock's fill sets
   new text for every card, so any other text drops the state (the body block is freed) and the new card starts as stock
   drew it. A forward step on page 1 also compares the full label text with the kept body (a second card with the same
   first page). There is no DELETE registration: the control block is never freed, the body block only at a state drop.

   Which keys act (sections 3, 5 and 5.6). The callback acts only on a RIGHT or LEFT key on the card object of the
   Notification singleton, when the shared predicate (notif_card_up.c: a shown kind-1 card with no reply bar, the board
   guard's decision on, the card focused in editing mode, the screen on) and V (the content container shown) hold, and
   only for a step that this poll's held wheel read made (the step record, lock_notif_held_slot): the knob wake on a dark
   screen is a stock read and never pages. Stock's key handler stops processing every key it uses (the reply bar,
   suggestions, the crown click), and LVGL's event loop ends after it, so this callback sees only knob keys on a normal
   card.

   The display timer. A step that changes the page starts the stock display timer again for focusTime seconds (the stock
   restart's own call), only while the service's display timer exists (stock clears it when a hide starts) and focusTime
   is not 0.

   Memory (section 5.1). The module has no writable data, so its control block lives in the lock's heap state
   (LockCtl.notif_ctl, lock-v1): allocated by this callback at the first gated, held KEY of that LockCtl, after the whole
   gate, reused for every later card (a rebuilt card included), never freed. At most one body block is live. An allocation
   failure of ours does nothing on that KEY (page 1 stays stock's); lv_label_set_text asserts on heap exhaustion, as stock's
   own fill does. */
#include <stddef.h>
#include <string.h>
#include "stock_layout.h"
#include "notif-v1/notif_card_up.h"
#include "notif-v1/notif_scroll.h"

extern void *stream_add_event(void *obj, void (*cb)(void *), uint32_t filter, void *user), *stream_event_user(void *e);
extern unsigned native_event_key(void *e);
extern const char *tio_lv_label_get_text(void *label);
extern void native_label_text(void *label, const char *text);
extern void tio_lv_label_set_long_mode(void *label, uint32_t mode);
extern void notif_start_display_timer(void *service, uint32_t ms);
extern void *tio_lv_malloc(size_t bytes);
extern void tio_lv_free(void *block);
/* lock-v1/lock_native.c: did this poll's held wheel read make the step behind this KEY? One-shot. Then the control block's
   slot in the lock's heap state; NULL refuses the KEY (no lock state, or not a held step). */
extern void **lock_notif_held_slot(bool *remainder);
#if (defined(TIO_EMU_ONLY) && TIO_EMU_ONLY) || TIO_HOLD_FAULT_TEST
extern void native_log(unsigned, unsigned, unsigned, unsigned, const char *, ...);
#endif
#if defined(TIO_EMU_ONLY) && TIO_EMU_ONLY
#define NS_TR(...) native_log(1, 0, 0, 0, __VA_ARGS__)
#else
#define NS_TR(...) ((void)0)
#endif

#define NS_DOTS "..."                           /* the label's own DOT cut, at the end of a page with more after it */
#define NS_LEAD 3u                              /* the length of those dots, and the room before the kept text */
#define NS_RAQUO "\xC2\xBB "                    /* the page prefix after the number: U+00BB, a space */
#define NS_PREFIX_MAX 5u                        /* "64» ": two digits, C2 BB, 20 */
#define NS_CAP 4096u                            /* body bytes kept (owner answer 6) */
#define NS_MARK "\xE2\x80\xA6\xE2\x96\xA0"      /* the cut mark, owner answer 6 (mark B): U+2026 U+25A0 */
#define NS_MARK_LEN 6u
#define NS_PAGES 64u                            /* pages remembered for the way back; forward stops on page 64 */
#define NS_CHUNK 1536u                          /* body bytes after a page start handed to the label: more than a page */
#define NS_MS_PER_S 1000u
#define NS_ALL ((size_t)-1)
_Static_assert(sizeof NS_DOTS - 1 == NS_LEAD, "the lead is the 3 bytes of \"...\"");
_Static_assert(sizeof NS_MARK - 1 == NS_MARK_LEN, "the cut mark is 6 bytes of UTF-8");
_Static_assert(NS_CAP + NS_MARK_LEN <= 0xffffu, "lengths and page offsets are 16-bit");
_Static_assert(NS_PAGES <= 99u, "the page prefix has at most two digits");
_Static_assert(2u + sizeof NS_RAQUO - 1u == NS_PREFIX_MAX, "the longest prefix is two digits, U+00BB and a space");
_Static_assert(NS_PREFIX_MAX - 1u <= NS_LEAD + 1u, "page 2 starts at byte 1 or later: its 4-byte prefix fits the room");

typedef struct {
  void *label;                 /* the body label the pages belong to (only compared, never read); NULL = no pages */
  char *body;                  /* the body block: NS_LEAD bytes, the kept text, the mark when cut, NUL; NULL = none */
  uint16_t text_len;           /* the kept text, without the mark */
  uint16_t full_len;           /* the kept text with the mark (== text_len when the body was not cut) */
  uint8_t idx;                 /* the page shown (0 = page 1) */
  uint16_t offs[NS_PAGES];     /* each page's start in the kept text */
} NotifScroll;

static void *slot(const uint8_t *base, uint32_t off)
{
  void *p;
  memcpy(&p, base + off, sizeof p);
  return p;
}

static int ends_in_dots(const char *t, size_t n)
{
  return n >= NS_LEAD && !memcmp(t + n - NS_LEAD, NS_DOTS, NS_LEAD);
}

/* The prefix of the page s->idx: none on page 1; else the page number (2..NS_PAGES, decimal, by hand), U+00BB and a space,
   written into buf (NS_PREFIX_MAX bytes). Returns its length: 0, 4 (pages 2-9) or 5 (pages 10-64). */
static size_t ns_prefix(const NotifScroll *s, char *buf)
{
  const unsigned page = s->idx + 1u;
  size_t k = 0;
  if (page < 2u) return 0;
  if (page >= 10u) buf[k++] = (char)('0' + page / 10u);
  buf[k++] = (char)('0' + page % 10u);
  memcpy(buf + k, NS_RAQUO, sizeof NS_RAQUO - 1u);
  return k + sizeof NS_RAQUO - 1u;
}

/* The state drop: the body block freed (its pointer NULLed), no pages. The control block itself is never freed. */
static void ns_drop(NotifScroll *s)
{
  if (s->body) {
    tio_lv_free(s->body);
    s->body = NULL;
  }
  s->label = NULL;
  s->idx = 0;
  s->full_len = 0;
  s->text_len = 0;
}

/* The kept length of a text f of fl bytes: all of it when it fits the cap, else cut at a UTF-8 boundary at or before
   NS_CAP, with trailing spaces and newlines dropped. One function for take_body and the page-1 re-take. */
static size_t ns_keep(const char *f, size_t fl)
{
  if (fl <= NS_CAP) return fl;
  size_t keep = NS_CAP;
  while (keep && ((uint8_t)f[keep] & 0xc0u) == 0x80u) keep--;          /* f[keep] is the first byte left out */
  while (keep && (f[keep - 1] == ' ' || f[keep - 1] == '\n')) keep--;  /* trailing spaces and newlines */
  return keep;
}

/* The end of the text handed to the label for the page starting at off: page 1 is the whole kept text (and the mark);
   a later page at most NS_CHUNK bytes, its end on a code point start. */
static size_t page_end(const NotifScroll *s, size_t off)
{
  const char *body = s->body + NS_LEAD;
  size_t end = off + NS_CHUNK;
  if (!off || end >= s->full_len) return s->full_len;
  while (end > off && ((uint8_t)body[end] & 0xc0u) == 0x80u) end--;
  return end;
}

/* Is the page s->idx on the label (text t)? Returns 1 and the number of label bytes before its dots, its page prefix
   included (NS_ALL when the whole page fits and nothing follows it), else 0. The label's text is the page text (the page's
   own prefix, then its bytes), whole, or cut by the dots: a prefix of it plus "...". The dots can replace exactly the
   page's last three bytes (a 3-byte character, or three bytes, cut off), so a text as long as the page that differs from it
   is checked as a cut one. */
static int page_shown(const NotifScroll *s, const char *t, size_t *visible)
{
  const char *body = s->body + NS_LEAD;
  char pre[NS_PREFIX_MAX];
  size_t off = s->offs[s->idx], end = page_end(s, off), lead = ns_prefix(s, pre), len = lead + (end - off), n = strlen(t);
  if (n > len || n < lead || (lead && memcmp(t, pre, lead))) return 0;
  if (n == len && !memcmp(t + lead, body + off, n - lead)) {
    /* the whole page: the last one, or (zero-width text) a whole chunk with more after it, so the next page starts at its end */
    *visible = end == s->full_len ? NS_ALL : n;
    return 1;
  }
  if (!ends_in_dots(t, n) || n - NS_LEAD < lead) return 0;
  const size_t cmp = n - NS_LEAD;
  if (memcmp(t + lead, body + off, cmp - lead)) return 0;
  *visible = cmp;
  return 1;
}

/* Hands page s->idx to the label and returns 1. Page 1: the kept text (and the mark), from the body block. A later page:
   its prefix written into the bytes just before it (the room, then the end of the page before) and a NUL at its end, then
   the bytes are put back (LVGL has copied the text). Returns 0, before any set_text, when the bytes before the page are
   fewer than its prefix: unreachable (a page k starts at byte k - 1 or later, so off + NS_LEAD covers every prefix), and
   the caller undoes its step. */
static int show_page(NotifScroll *s)
{
  char *body = s->body + NS_LEAD;
  size_t off = s->offs[s->idx];
  char pre[NS_PREFIX_MAX], save[NS_PREFIX_MAX];
  const size_t lead = ns_prefix(s, pre);
  if (!lead) {
    native_label_text(s->label, body);
    return 1;
  }
  if (off + NS_LEAD < lead) return 0;
  size_t end = page_end(s, off);
  char *p = body + off - lead, term = body[end];
  memcpy(save, p, lead);
  memcpy(p, pre, lead);
  body[end] = 0;
  native_label_text(s->label, p);
  memcpy(p, save, lead);
  body[end] = term;
  return 1;
}

static void restart_timer(const uint8_t *card)
{
  const uint8_t *service = slot(card, TIO_STOCK_NOTIF_CARD_SERVICE);
  if (!service || !slot(service, TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER)) return;   /* hiding, or not shown yet */
  uint32_t focus = service[TIO_STOCK_NOTIF_SVC_FOCUS_SECONDS];
  if (focus) notif_start_display_timer((void *)service, focus * NS_MS_PER_S);
}

/* Takes the full body from the label, at a forward step with no kept state (s->body is NULL). Returns 1 when the label hid
   text and the body is taken, else 0 with the label as it was and nothing allocated. */
static int take_body(NotifScroll *s, void *label)
{
  const char *t = tio_lv_label_get_text(label);
  if (!t) return 0;
  const size_t n = strlen(t);
  if (!ends_in_dots(t, n)) return 0;                                     /* nothing hidden (a short or empty body) */
  tio_lv_label_set_long_mode(label, TIO_STOCK_LABEL_LONG_WRAP);         /* puts the characters under the dots back */
  const char *f = tio_lv_label_get_text(label);
  const size_t fl = f ? strlen(f) : 0;
  if (fl <= n) {                                                         /* the dots were the text's own, or no text */
    tio_lv_label_set_long_mode(label, TIO_STOCK_LABEL_LONG_DOT);
    return 0;                                                            /* before any allocation */
  }
  const size_t want = fl > NS_CAP ? NS_CAP : fl;
  char *b = tio_lv_malloc(NS_LEAD + want + NS_MARK_LEN + 1);             /* 3 + min(len, 4096) + 6 + 1 <= 4,106 */
  if (!b) {
    tio_lv_label_set_long_mode(label, TIO_STOCK_LABEL_LONG_DOT);        /* page 1 stays stock's */
    return 0;
  }
  const int cut = fl > NS_CAP;
  const size_t keep = ns_keep(f, fl);
  memcpy(b + NS_LEAD, f, keep);                                          /* from the label's text, before any set_text */
  size_t len = keep;
  if (cut) {
    memcpy(b + NS_LEAD + len, NS_MARK, NS_MARK_LEN);
    len += NS_MARK_LEN;
  }
  b[NS_LEAD + len] = 0;                                                  /* at most index 3 + 4096 + 6: the block's last byte */
  tio_lv_label_set_long_mode(label, TIO_STOCK_LABEL_LONG_DOT);
  s->body = b;
  s->label = label;
  s->text_len = (uint16_t)keep;
  s->full_len = (uint16_t)len;
  s->idx = 0;
  s->offs[0] = 0;
  NS_TR("[NOTIF_SCROLL] body %u kept %u cut %u", (unsigned)fl, (unsigned)keep, (unsigned)cut);
  if (cut) native_label_text(label, b + NS_LEAD);                        /* page 1: the kept text and the mark */
  return 1;
}

/* A forward step on page 1: is the label's full text still the kept body? Either stock's full text, whose cut lands
   where the kept one did, or the module's own page 1 (the kept text and the mark, after a step back). The label is in
   DOT mode again on return; its text is only compared. */
static int page1_same(const NotifScroll *s, void *label)
{
  tio_lv_label_set_long_mode(label, TIO_STOCK_LABEL_LONG_WRAP);
  const char *f = tio_lv_label_get_text(label), *body = s->body + NS_LEAD;
  const size_t fl = f ? strlen(f) : 0;
  int same = 0;
  if (f && fl >= s->text_len && !memcmp(f, body, s->text_len)) {
    if (s->full_len == s->text_len) same = fl == s->text_len;                                         /* not cut */
    else same = (fl == s->full_len && !memcmp(f + s->text_len, NS_MARK, NS_MARK_LEN))                 /* our own page 1 */
             || (fl > NS_CAP && ns_keep(f, fl) == s->text_len);                                         /* stock's full text */
  }
  tio_lv_label_set_long_mode(label, TIO_STOCK_LABEL_LONG_DOT);
  return same;
}

/* The next page's start after the page shown (visible label bytes before its dots). 0: this is the last page (the whole
   page fits, nothing but spaces follows, page 64, or no progress). A cut body never gets a page that starts at its mark:
   that page starts at the kept text's last code point instead, so the last page always shows the mark. */
static int next_page(NotifScroll *s, size_t visible)
{
  const char *body = s->body + NS_LEAD;
  char pre[NS_PREFIX_MAX];
  size_t lead = ns_prefix(s, pre), off;   /* the shown page's own prefix length: 0, 4 or 5 */
  if (visible == NS_ALL || visible <= lead || s->idx + 1u >= NS_PAGES) return 0;
  off = s->offs[s->idx] + (visible - lead);
  while (off < s->text_len && (body[off] == ' ' || body[off] == '\n')) off++;
  if (off >= s->text_len) {                         /* the next page would start at the mark, or at the end */
    if (s->full_len == s->text_len || !s->text_len) return 0;
    off = s->text_len;
    do off--; while (off && ((uint8_t)body[off] & 0xc0u) == 0x80u);
    if (off <= s->offs[s->idx]) return 0;
  }
  s->offs[++s->idx] = (uint16_t)off;
  return 1;
}

/* One gated, held RIGHT or LEFT on the card. remainder: the step came from the hold's kept remainder alone (TMG24 F4); it
   may only continue pages that are still the label's, never start pages on a card (a card that replaced the one turned). */
static void page_key(NotifScroll *s, const uint8_t *card, unsigned key, bool remainder)
{
  void *label = slot(card, TIO_STOCK_NOTIF_CARD_BODY);
  if (!label) return;
  const char *t = tio_lv_label_get_text(label);
  if (!t) return;
  size_t visible = 0;
  int kept = s->body && s->label == label && page_shown(s, t, &visible);
  if (kept && key == TIO_STOCK_KEY_RIGHT && !s->idx)   /* page 1: the body may have changed under the same first page */
    kept = page1_same(s, label) && (t = tio_lv_label_get_text(label)) != NULL && page_shown(s, t, &visible);
  if (!kept) {
    if (s->body) NS_TR("[NOTIF_SCROLL] state dropped");
    ns_drop(s);
    if (remainder || key != TIO_STOCK_KEY_RIGHT || !take_body(s, label)) return;
    t = tio_lv_label_get_text(label);
    if (!t || !page_shown(s, t, &visible)) {
      ns_drop(s);
      return;
    }
  }
  if (key == TIO_STOCK_KEY_LEFT) {
    if (!s->idx) return;
    s->idx--;
    if (!show_page(s)) {   /* refused (unreachable): the step undone, the label and the state still agree */
      s->idx++;
      return;
    }
  } else {
    if (!next_page(s, visible)) return;
    if (!show_page(s)) {
      s->idx--;
      return;
    }
  }
  restart_timer(card);
  NS_TR("[NOTIF_SCROLL] page %u at %u of %u", (unsigned)s->idx + 1u, (unsigned)s->offs[s->idx], (unsigned)s->full_len);
}

void notif_scroll_key(void *e)
{
  uint8_t *card = stream_event_user(e);   /* stock's user: the Notification singleton */
  if (!card) return;
  unsigned key = native_event_key(e);
  if (key != TIO_STOCK_KEY_RIGHT && key != TIO_STOCK_KEY_LEFT) return;
  if (card != tio_notif_page || !tio_card_up_any() || !tio_card_content_shown()) return;   /* the gate */
#if TIO_HOLD_FAULT_TEST == 2
  native_log(1, 0, 0, 0, "[TurboHold] test fault");
  (void)*(volatile uint32_t *)(uintptr_t)0x10u;   /* emulator proof run only (notif_card_up.h) */
#endif
  bool remainder = false;
  void **ctl = lock_notif_held_slot(&remainder);   /* NULL unless this poll's held read made this step; else the control block's slot */
  if (!ctl) return;
  NotifScroll *s = *ctl;
  if (!s) {                               /* once per lock state, after the whole gate */
    s = tio_lv_malloc(sizeof *s);
    if (!s) return;
    memset(s, 0, sizeof *s);
    *ctl = s;
  }
  page_key(s, card, key, remainder);
}

void *notif_scroll_add_event(void *obj, void (*cb)(void *), uint32_t filter, void *user)
{
  void *dsc = stream_add_event(obj, cb, filter, user);   /* stock's own registration, unchanged */
  if (obj && user && filter == TIO_STOCK_EVENT_KEY)
    (void)stream_add_event(obj, notif_scroll_key, TIO_STOCK_EVENT_KEY, user);   /* the one extra stock call; ungated */
  return dsc;
}
