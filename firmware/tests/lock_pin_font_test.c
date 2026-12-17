/* Host test for TMG27's PIN screen font (lock-v1/lock_native.c pin_font, lock_view.c tlv_pin_text_covered): every text the
 * PIN screen's band T labels show, in English and Chinese, is drawn wholly from the 20 px default chain's pixel tables
 * (font-v1/font_test.c: lat12, then cjk12), and fits its box at their advances.
 *
 * The real tables, the real install (tft_preload_shim against stubbed stock nodes, as tests/font_install_test.c) and the
 * real coverage check (tft_text_covered) are used; the texts are the ones tlv_layout writes, for the hint (shown) and the
 * time and battery (after the hint), over valid and invalid times and battery levels. The check also says no for stock's
 * font (pair not installed), a NULL font, and a text with a code point the tables lack, so lock_native.c falls back to
 * stock's 18 px font for all three labels in those cases.
 *
 *   cc -std=c11 -Wall -Wextra $(python3 -I firmware/tests/host_layout.py --flags) -I firmware/src \
 *      firmware/tests/lock_pin_font_test.c firmware/src/lock-v1/lock_view.c firmware/src/lock-v1/lock_core.c \
 *      firmware/src/common-v1/tio_text.c firmware/src/font-v1/font_test.c -o lock_pin_font_test && ./lock_pin_font_test */
#include "lock-v1/lock_view.h"
#include "common-v1/tio_text.h"
#include "font-v1/font_test.h"
#include "font-v1/font_abi.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Stubbed stock, as tests/font_install_test.c: two default-chain nodes holding a stock font each, wrappers, LVGL heap. */
typedef struct { uint8_t bytes[TIO_STOCK_FONT_NODE_FONT + sizeof(void *)]; } Node;
static Node node20, node24;
static TFTFont roboto20, roboto24, wrap20, wrap24;
static _Alignas(8) unsigned char heap[256];
static size_t heap_used;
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
  return size == TIO_STOCK_FONT_SIZE_TEXT ? &node20 : size == TIO_STOCK_FONT_SIZE_TITLE ? &node24 : NULL;
}
const TFTFont *app_font_get(int size, int pixel, int kind, int style)
{
  (void)pixel; (void)kind; (void)style;
  return size == TIO_STOCK_FONT_SIZE_TEXT ? &wrap20 : &wrap24;
}
void *tio_lv_malloc(size_t bytes)
{
  assert(heap_used + bytes <= sizeof heap);
  void *p = heap + heap_used;
  heap_used += (bytes + 7u) & ~(size_t)7u;
  return p;
}
unsigned tio_lang(void) { return 0; }
static const TFTFont *font_of(const Node *n)
{
  const TFTFont *f;
  memcpy(&f, n->bytes + TIO_STOCK_FONT_NODE_FONT, sizeof f);
  return f;
}
static void set_font(Node *n, const TFTFont *f) { memcpy(n->bytes + TIO_STOCK_FONT_NODE_FONT, &f, sizeof f); }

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

static _Alignas(64) TLKView view;
int main(void)
{
  set_font(&node20, &roboto20);
  set_font(&node24, &roboto24);
  /* Before the pair is installed the 20 px node holds stock's font: not ours, so the labels keep stock's 18 px font. */
  for (unsigned lang = 0; lang < 2; lang++) assert(!tlv_pin_text_covered(font_of(&node20), lang, covered));
  tft_preload_shim();
  const TFTFont *f = font_of(&node20);
  assert(f != &roboto20 && f->line_height == 12 && f->line_height <= (int32_t)TIO_LINE(TIO_FONT_LABEL));
  assert(!tlv_pin_text_covered(NULL, 0, covered) && !tlv_pin_text_covered(f, 0, NULL));
  assert(!tft_text_covered(f, "\xf0\x9f\x94\x92"));   /* a code point the tables lack (U+1F512): the check can say no */

  for (unsigned lang = 0; lang < 2; lang++) {
    assert(tlv_pin_text_covered(f, lang, covered));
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
  }
  const TIORect h = tlv_label_rect(TLV_HINT), tm = tlv_label_rect(TLV_TIME);
  printf("hint box %dx%d at (%d,%d), status boxes %dx%d; font line %d, labels moved down %d\n", h.w, h.h, h.x, h.y, tm.w, tm.h,
         (int)f->line_height, (h.h - (int)f->line_height) / 2);
  printf("PASS lock_pin_font (%d texts)\n", checked);
  return 0;
}
