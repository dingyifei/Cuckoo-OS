/* Host test for TMG27's PIN screen font (lock-v1/lock_native.c pin_font, lock_view.c tlv_pin_text_covered): every text the
 * PIN screen's band T labels show, in English and Chinese, is drawn wholly from turbo-px16 (pinfont(3): tft_page_font16,
 * font-v1/font_test.c, the 16 px table in the 20 px node's block, line height 18), and fits its box at its advances: hint 208 px
 * (English) and 200 px (Chinese) of 460, time 40 and battery at most 32 of 64; the 18 px line sits 2 px down in the 22 px boxes.
 * The font is the same at Small and at Medium, and after a change of the text size, while the 20 px node stock's own pages ask
 * changes with it (the 12 px pair at Small, this same font at Medium).
 * The message line over the big one (TLV_M: the count of wrong tries, "while locked") asks for 20 px as any page of ours does
 * (tft_page_font); it gets the same font, holds every text of that line and fits it in the line's box. The big one (TLV_B) has the same letters
 * doubled (tft_big_font), and stock's 32 px font while the fonts are not in.
 *
 * The real tables, the real install (tft_preload_shim and tft_text_size against stubbed stock nodes, as tests/tuner_font_test.c) and the
 * real coverage check (tft_text_covered) are used; the texts are the ones tlv_layout writes, for the hint (shown) and the
 * time and battery (after the hint), over valid and invalid times and battery levels. Before the install tft_page_font16 gives
 * NULL, and the check says no for a NULL font and a text with a code point the table lacks, so lock_native.c falls back to
 * stock's 18 px font for all three labels in those cases.
 *
 * The page itself is drawn too: the real lock_native.c (with its stock model, tests/lock_native_test.c), lock_view.c and widgets (nav_lvgl.c)
 * open the PIN page on a key and show the hint, the time and the battery, then the message lines. Every label's text, font and box is
 * checked, in both languages, with the fonts in and in the three cases without turbo-px16: before the start put the fonts in, with no heap
 * for any of them and with no heap for the 20 px node's.
 *
 *   cc -std=c11 -Wall -Wextra $(python3 -I firmware/tests/host_layout.py --flags) -I firmware/src \
 *      firmware/tests/lock_pin_font_test.c firmware/src/lock-v1/lock_{view,core,service,store,codec}.c \
 *      firmware/src/navigation-runtime-v1/nav_lvgl.c firmware/src/common-v1/tio_text.c firmware/src/font-v1/font_test.c -o lock_pin_font_test && ./lock_pin_font_test */
#define main lock_native_test_main
#define LOCK_NATIVE_TEST_LABEL_SETTERS   /* the label's calls are below, with the page */
#define LOCK_NATIVE_TEST_WIDGETS
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wreturn-type"   /* its main relies on main's implicit return 0; renamed, it is never called */
#pragma clang diagnostic ignored "-Wunused-function"
#include "lock_native_test.c"
#pragma clang diagnostic pop
#undef main
#include "menu8-renderer.h"
#include "image-upload-test/render_idle.h"
#include "lock-v1/lock_view.h"
#include "common-v1/tio_text.h"
#include "font-v1/font_test.h"
#include "font-v1/font_abi.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Stubbed stock, as tests/tuner_font_test.c: one default-chain node per size holding a stock font, the punctuation wrappers,
 * the LVGL heap. app_font_get answers with the node's font, as stock's does. */
enum { SIZES = 8 };
static const int px[SIZES] = {16, 18, 20, 24, 26, 28, 32, 48};
static uint8_t node[SIZES][TIO_STOCK_FONT_NODE_FONT + sizeof(void *)];
static TFTFont stock[SIZES], wrap[SIZES];
static int at(int size)
{
  for (int i = 0; i < SIZES; i++)
    if (px[i] == size) return i;
  assert(!"a size stock does not have");
  return 0;
}
static const TFTFont *node_font(int size)
{
  const TFTFont *f;
  memcpy(&f, node[at(size)] + TIO_STOCK_FONT_NODE_FONT, sizeof f);
  return f;
}
static void glyph_dsc_cb(void) {}
static const void *glyph_bitmap_cb(const void *glyph, uint32_t letter, void *draw_buf)
{
  (void)glyph; (void)letter;
  return draw_buf;
}
const TFTFont tio_lv_font_builtin = {glyph_dsc_cb, (void (*)(void))glyph_bitmap_cb, NULL, 16, 3, 0, -1, 1, NULL, NULL, NULL};
void font_preload_reset(void) {}
void *font_find_node(int route, int size, int style, void **first)
{
  (void)route; (void)style;
  if (first) *first = NULL;
  return node[at(size)];
}
const TFTFont *app_font_get(int size, int pixel, int kind, int style)
{
  assert(!pixel && !style);
  return kind ? &wrap[at(size)] : node_font(size);
}
const TFTFont *stock_punct_font(int size) { return &wrap[at(size)]; }
static unsigned heap_refuses;   /* bit n: the n-th request after set_stock gets nothing */
static unsigned heap_asked;
void *tio_lv_malloc(size_t bytes) { return heap_refuses >> (heap_asked++ & 31u) & 1u ? NULL : malloc(bytes); }
void tio_lv_free(void *p) { free(p); }
unsigned tio_lang(void) { return 0; }

static int covered(const void *font, const char *utf8) { return tft_text_covered((const TFTFont *)font, utf8); }

/* The advance of code point c on the chain (the first of the module's tables whose cmaps hold it), in whole px. */
static int advance(const TFTFont *font, uint32_t c)
{
  for (const TFTFont *f = font; f && f->get_glyph_bitmap != tio_lv_font_builtin.get_glyph_bitmap && f->dsc; f = f->fallback) {
    const TFTDsc *d = f->dsc;
    const unsigned n = d->bits & (TFT_ABI_FMT_TXT_BITFIELD_BPP1 - 1u);
    for (unsigned i = 0; i < n; i++) {
      const TFTCmap *m = &d->cmaps[i];
      if (c < m->range_start || c - m->range_start >= m->range_length) continue;
      uint32_t off = c - m->range_start, gid;
      if (!m->unicode_list) gid = m->glyph_id_start + off;
      else {
        unsigned k = 0;
        while (k < m->list_length && m->unicode_list[k] != off) k++;
        if (k == m->list_length) break;
        gid = m->glyph_id_start + k;
      }
      return (int)((d->glyph_dsc[gid * 2] >> 20) / 16u);
    }
  }
  return -1;
}
static int text_width(const TFTFont *font, const char *s)
{
  int w = 0;
  for (const unsigned char *p = (const unsigned char *)s; *p;) {
    uint32_t c;
    unsigned n = *p < 0x80 ? 1 : (*p & 0xe0) == 0xc0 ? 2 : (*p & 0xf0) == 0xe0 ? 3 : 4;
    c = n == 1 ? *p : *p & (0x7fu >> n);
    for (unsigned k = 1; k < n; k++) c = c << 6 | (p[k] & 0x3fu);
    int a = advance(font, c);
    assert(a > 0);
    w += a;
    p += n;
  }
  return w;
}

static int checked, widest[2][TLV_LABELS];
static void check_text(const TFTFont *font, const char *s, unsigned label, unsigned lang)
{
  if (!*s) return;
  if (!tft_text_covered(font, s)) { fprintf(stderr, "not covered (lang %u, label %u): %s\n", lang, label, s); abort(); }
  const TIORect r = tlv_label_rect(label);
  const int w = text_width(font, s);
  if (w > r.w) { fprintf(stderr, "too wide (lang %u, label %u): %s is %d px in %d\n", lang, label, s, w, r.w); abort(); }
  if (w > widest[lang][label]) { widest[lang][label] = w; printf("lang %u label %u: %s  %d px of %d\n", lang, label, s, w, r.w); }
  checked++;
}

/* Every node with stock's font again, as at a start; the line metrics are Roboto's. */
static void set_stock(void)
{
  for (int i = 0; i < SIZES; i++) {
    const TFTFont *f = &stock[i];
    stock[i].line_height = (px[i] * 2400 + 1024) / 2048;   /* as FreeType rounds Roboto Condensed's 2400 of 2048 units */
    stock[i].base_line = (px[i] * 244 + 999) / 1000;
    memcpy(node[i] + TIO_STOCK_FONT_NODE_FONT, &f, sizeof f);
  }
  heap_asked = heap_refuses = 0;
}

/* ---- the page: LVGL's objects under the real nav_lvgl.c ---- */
typedef struct { const void *parent; int x, y, w, h; bool hidden, label; const TFTFont *font; const char *text; } Obj;
static Obj objs[32];
static unsigned objs_made;
static void *mk(void *parent)
{
  assert(parent && objs_made < sizeof objs / sizeof objs[0]);
  objs[objs_made] = (Obj){.parent = parent};
  return &objs[objs_made++];
}
static void root_gone(void *o) { assert(o == &objs[0]); objs_made = 0; }   /* the root with all its children */
static void hide(void *o, bool yes) { ((Obj *)o)->hidden = yes; }
static bool root_set(void *o, void *parent) { return o && parent == cover_obj; }
const M8RenderAPI m8_native_api = {.create_root = mk, .delete_root = root_gone, .hidden = hide, .configure_root = root_set};
void *stream_canvas_create(void *p) { return mk(p); }
void *native_label_create(void *p) { Obj *o = mk(p); o->label = true; o->text = ""; return o; }
void stream_canvas_set_buffer(void *o, void *d, int32_t w, int32_t h, uint8_t cf) { assert(o && d && !((uintptr_t)d & 63) && w > 0 && h > 0 && cf == 6); }
uint32_t stream_stride(uint32_t w, uint8_t cf) { (void)cf; return w; }
void stream_invalidate(void *o) { assert(o); }
void tio_lv_obj_set_size(void *o, int w, int h)
{
  if (o == cover_obj) { cover_w = w; cover_h = h; return; }
  ((Obj *)o)->w = w; ((Obj *)o)->h = h;
}
void native_align(void *o, int a, int x, int y)
{
  assert(a == 1);
  if (o == cover_obj) { assert(!x && !y); return; }
  ((Obj *)o)->x = x; ((Obj *)o)->y = y;
}
void menu_text_font(void *o, void *font, uint32_t part) { assert(font && !part && ((Obj *)o)->label); ((Obj *)o)->font = font; }
const void *tio_lv_obj_get_style_prop(void *o, uint32_t part, uint32_t prop) { assert(!part && prop == 0x5a); return ((Obj *)o)->font; }
void nav_label_static(void *o, const char *s) { assert(((Obj *)o)->label && s); ((Obj *)o)->text = s; }
void native_text_color(void *o, uint32_t rgb, uint32_t part) { (void)rgb; (void)part; assert(o); }
void dc_text_mode(void *o, unsigned mode) { (void)mode; assert(o); }
bool tio_render_graph_idle(TIOReadWord r, TIONextDisplay n) { (void)r; (void)n; return true; }

/* Label i shows exactly this text (NULL: nothing) in this font, in this box. */
static unsigned page_labels;
static void label_is(const LockCtl *c, unsigned i, const char *text, const TFTFont *font, int x, int y, int w, int h)
{
  const Obj *o = c->view.labels[i];
  const bool on = !objs[0].hidden && !o->hidden && *o->text;
  if (!text) { assert(!on); return; }
  if (!on || strcmp(o->text, text) || o->font != font || o->x != x || o->y != y || o->w != w || o->h != h) {
    fprintf(stderr, "PIN page label %u: %s \"%s\", font %p line %d, box %d x %d at %d, %d; not \"%s\", font %p, %d x %d at %d, %d\n", i, on ? "shown" : "hidden",
            o->text, (const void *)o->font, (int)o->font->line_height, o->w, o->h, o->x, o->y, text, (const void *)font, w, h, x, y);
    abort();
  }
  if (font->get_glyph_bitmap != stock[0].get_glyph_bitmap)   /* one of ours holds the whole text, and its ink ends in the box: the doubled letters reach 6 px under the base line */
    assert(tft_text_covered(font, text) && font->line_height - (i == TLV_B ? font->base_line - 6 : 0) <= h);
  page_labels++;
}
/* Opens the PIN page of locked glasses with a key. */
static LockCtl *page_open(unsigned lang)
{
  static const TLKCommand pin = {.pin = {2, 0, 0, 5}};
  reset_world(false);
  (void)boot();
  assert(op(TLK_OP_SET_PIN, &pin).result == TLK_R_OK);
  reset_world(true);
  objs_made = 0;
  lang_now = lang;
  LockCtl *c = boot();
  local_time = 1800057600 + 3600 * 14 + 60 * 7;   /* 1800057600 is a midnight */
  battery_level = 83;
  ms += 100;
  assert(key(TIO_STOCK_KEY_CONFIRM) == 0 && c->svc.lock.state == TLK_ENTRY && c->view_open && c->lang == lang);
  return c;
}
/* Follows the page: the hint for its 3 s, then time and battery, then wrong PINs until the waiting screen. small, y, h: the font and the
 * place of the band T labels; body and big: the fonts of the message lines. */
static void page_case(unsigned lang, const TFTFont *small, int y, int h, const TFTFont *body, const TFTFont *big)
{
  LockCtl *c = page_open(lang);
  const char *hint = tio_text(TT_LOCK_HINT, lang);
  label_is(c, TLV_HINT, hint, small, 40, y, 460, h);
  for (unsigned i = TLV_TIME; i <= TLV_B; i++) label_is(c, i, NULL, NULL, 0, 0, 0, 0);
  ms += TIO_HINT_MS;
  do_tick();
  label_is(c, TLV_TIME, "14:07", small, 40, y, 64, h);
  label_is(c, TLV_BATT, "83%", small, 436, y, 64, h);
  label_is(c, TLV_HINT, NULL, NULL, 0, 0, 0, 0);
  static const uint8_t bad[4] = {1, 1, 1, 1};
  for (unsigned n = 0; c->svc.lock.state != TLK_WAITING; n++) {
    assert(n < 10 && c->svc.lock.state == TLK_ENTRY);
    enter_pin(bad);
    if (c->svc.lock.state == TLK_WRONG) label_is(c, TLV_B, tio_text(TT_LOCK_WRONG, lang), big, 40, 126, 460, 36);
    ms += 2000;
    do_tick();
  }
  const Obj *m = c->view.labels[TLV_M], *b = c->view.labels[TLV_B];
  assert(*c->view.shown.text[TLV_M] && *c->view.shown.text[TLV_B]);
  label_is(c, TLV_M, c->view.shown.text[TLV_M], body, 40, 80, 460, 24);
  label_is(c, TLV_B, c->view.shown.text[TLV_B], big, 40, 126, 460, 36);
  assert(m->text != b->text);
}

/* The big message line's font: turbo-px16 doubled, on the line of stock's 32 px font. */
static const TFTFont *large(void)
{
  const TFTFont *theirs = &stock[at(32)], *f = tft_big_font(theirs, "PIN", 0);
  assert(f != theirs && f->line_height == theirs->line_height && f->base_line == theirs->base_line);
  return f;
}

static _Alignas(64) TLKView view;
int main(void)
{
  /* The PIN page with no turbo-px16: the labels stay in the font and the box that the page made them with. */
  for (unsigned lang = 0; lang < 2; lang++) {
    set_stock();   /* before the start put the fonts in */
    assert(!tft_page_font16());
    page_case(lang, &stock[at(18)], 23, 22, &stock[at(20)], &stock[at(32)]);
    set_stock();
    heap_refuses = ~0u;   /* the start found no heap for any size */
    tft_preload_shim();
    assert(!tft_page_font16() && heap_asked == 3);
    page_case(lang, &stock[at(18)], 23, 22, &stock[at(20)], &stock[at(32)]);
    set_stock();
    heap_refuses = 1;     /* none for the 20 px node's, which holds the font of the small labels; 18 px has its own */
    tft_preload_shim();
    const TFTFont *own = tft_page_font(18);
    assert(!tft_page_font16() && own != &stock[at(18)] && own->line_height == stock[at(18)].line_height);
    page_case(lang, own, 23, 22, &stock[at(20)], large());
    /* The fonts come in while the page is open: its next texts are in them, in the boxes the labels have. */
    set_stock();
    LockCtl *c = page_open(lang);
    label_is(c, TLV_HINT, tio_text(TT_LOCK_HINT, lang), &stock[at(18)], 40, 23, 460, 22);
    tft_preload_shim();
    ms += TIO_HINT_MS;
    do_tick();
    label_is(c, TLV_TIME, "14:07", tft_page_font(18), 40, 23, 64, 22);
    label_is(c, TLV_BATT, "83%", tft_page_font(18), 436, 23, 64, 22);
  }
  set_stock();
  /* Before the fonts are installed there is no turbo-px16 to give, so the labels keep stock's 18 px font. */
  assert(tft_page_font16() == NULL);
  for (unsigned lang = 0; lang < 2; lang++) assert(!tlv_pin_text_covered(tft_page_font16(), lang, covered));
  tft_preload_shim();
  const TFTFont *f = tft_page_font16();
  assert(f && f->line_height == 18 && f->base_line == 3 && f->line_height <= (int32_t)TIO_LINE(TIO_FONT_LABEL));
  assert(f->fallback == &stock[at(20)]);   /* turbo-px16 alone on the module's side: the coverage check sees no 12 px table */
  /* The text size of RayNeo's pages: the 20 px node changes with it (the 12 px pair at Small, turbo-px16 at Medium), the PIN
     screen's font doesn't. */
  const TFTFont *nodes[2];
  for (unsigned size = 0; size < 2; size++) {
    assert(tft_text_size(size));
    nodes[size] = node_font(20);
    assert(tft_page_font16() == f && tft_page_font(TIO_FONT_BODY) == f);   /* the message line's font: turbo-px16 at both sizes, never the 12 px pair */
  }
  assert(nodes[TFT_TEXT_SMALL] != f && nodes[TFT_TEXT_SMALL]->line_height == 12 && nodes[TFT_TEXT_MEDIUM] == f);
  assert(!tlv_pin_text_covered(NULL, 0, covered) && !tlv_pin_text_covered(f, 0, NULL));
  assert(!tft_text_covered(f, "\xf0\x9f\x94\x92"));   /* a code point the table lacks (U+1F512): the check can say no */

  for (unsigned size = 0; size < 2; size++)
  for (unsigned lang = 0; lang < 2; lang++) {
    assert(tft_text_size(size) && tft_page_font16() == f);
    assert(tlv_pin_text_covered(f, lang, covered));
    page_case(lang, f, 25, 18, f, large());   /* the page: 18 px high labels, 2 px down in the 22 px boxes */
    /* The texts tlv_layout writes on the PIN screen: the hint first, then time and battery once it has faded. */
    static const int64_t times[] = {0, 946684799, 946684800, 1765000000, 1765039199, 4102444800LL, 4102444801LL};
    static const int batteries[] = {-1, 0, 7, 42, 100, 101};
    for (unsigned t = 0; t < sizeof times / sizeof times[0]; t++)
      for (unsigned b = 0; b < sizeof batteries / sizeof batteries[0]; b++) {
        memset(&view, 0, sizeof view);
        TLVScene s = {.state = TLK_ENTRY, .slot = 1, .digit = 7, .now_ms = 1000, .local = times[t], .battery = batteries[b]};
        tlv_layout(&view, &s, lang);
        assert(*view.next.text[TLV_HINT]);
        check_text(f, view.next.text[TLV_HINT], TLV_HINT, lang);
        s.now_ms = 1000 + TIO_HINT_MS + 1000;   /* the hint has gone: time and battery */
        tlv_layout(&view, &s, lang);
        assert(!*view.next.text[TLV_HINT] && *view.next.text[TLV_TIME] && *view.next.text[TLV_BATT]);
        check_text(f, view.next.text[TLV_TIME], TLV_TIME, lang);
        check_text(f, view.next.text[TLV_BATT], TLV_BATT, lang);
      }
    check_text(f, TLV_PIN_STATUS_CHARS, TLV_HINT, lang);
    /* The message line, in the font its label asks for: the waiting screen's count of wrong tries and the notice after an unlock. */
    const TFTFont *m = tft_page_font(TIO_FONT_BODY);
    const TLVScene messages[] = {{.state = TLK_WAITING, .wrong = 1, .delay_left = 30}, {.state = TLK_WAITING, .wrong = 255, .delay_left = 30},
                                 {.state = TLK_NOTICE, .notice = 1}, {.state = TLK_NOTICE, .notice = 255}};
    for (unsigned i = 0; i < sizeof messages / sizeof messages[0]; i++) {
      memset(&view, 0, sizeof view);
      tlv_layout(&view, &messages[i], lang);
      assert(*view.next.text[TLV_M]);
      check_text(m, view.next.text[TLV_M], TLV_M, lang);
    }
  }
  /* The measured widths (8 px per Latin cell and the middle dot, 16 px per hanzi and fullwidth colon). */
  assert(widest[0][TLV_HINT] == 208 && widest[1][TLV_HINT] == 200);
  for (unsigned lang = 0; lang < 2; lang++) assert(widest[lang][TLV_TIME] == 40 && widest[lang][TLV_BATT] == 32);
  assert(widest[0][TLV_M] == 120 && widest[1][TLV_M] <= 128 && f->line_height <= tlv_label_rect(TLV_M).h);
  /* pin_font's placement: each label keeps its box's x and width, takes the font's line as its height and moves down by half the
     difference: 2 px in the 22 px lens-label boxes. */
  static const unsigned ids[] = {TLV_HINT, TLV_TIME, TLV_BATT};
  for (unsigned i = 0; i < 3; i++) {
    const TIORect r = tlv_label_rect(ids[i]);
    assert(r.h == 22 && (r.h - (int)f->line_height) / 2 == 2 && r.y + (r.h - (int)f->line_height) / 2 + (int)f->line_height <= r.y + r.h);
  }
  assert(tlv_label_rect(TLV_TIME).w == 64 && tlv_label_rect(TLV_BATT).w == 64 && tlv_label_rect(TLV_HINT).w == 460);
  const TIORect h = tlv_label_rect(TLV_HINT), tm = tlv_label_rect(TLV_TIME);
  printf("hint box %dx%d at (%d,%d), status boxes %dx%d; font line %d, labels moved down %d\n", h.w, h.h, h.x, h.y, tm.w, tm.h,
         (int)f->line_height, (h.h - (int)f->line_height) / 2);
  printf("PASS lock_pin_font (%d texts in turbo-px16, at Small and Medium; the 20 px node changes with the size, the PIN font does not; "
         "%u labels of the PIN page in their font and box, also without turbo-px16)\n", checked, page_labels);
  return 0;
}
