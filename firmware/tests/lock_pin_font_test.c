/* Host test for TMG27's PIN screen font (lock-v1/lock_native.c pin_font, lock_view.c tlv_pin_text_covered): every text the
 * PIN screen's band T labels show, in English and Chinese, is drawn wholly from turbo-px16 (pinfont(3): tft_page_font16,
 * font-v1/font_test.c, the 16 px table in the 20 px node's block, line height 18), and fits its box at its advances: hint 208 px
 * (English) and 200 px (Chinese) of 460, time 40 and battery at most 32 of 64; the 18 px line sits 2 px down in the 22 px boxes.
 * The font is the same at Small and at Medium, and after a change of the text size, while the 20 px node stock's own pages ask
 * changes with it (the 12 px pair at Small, this same font at Medium).
 * The message line over the big one (TLV_M: the count of wrong tries, "since last unlock") asks for 20 px as any page of ours does
 * (tft_page_font); it gets the same font, holds every text of that line and fits it in the line's box.
 *
 * The real tables, the real install (tft_preload_shim and tft_text_size against stubbed stock nodes, as tests/tuner_font_test.c) and the
 * real coverage check (tft_text_covered) are used; the texts are the ones tlv_layout writes, for the hint (shown) and the
 * time and battery (after the hint), over valid and invalid times and battery levels. Before the install tft_page_font16 gives
 * NULL, and the check says no for a NULL font and a text with a code point the table lacks, so lock_native.c falls back to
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

/* Stubbed stock, as tests/tuner_font_test.c: one default-chain node per size holding a stock font, the punctuation wrappers,
 * the LVGL heap. app_font_get answers with the node's font, as stock's does. */
enum { SIZES = 4 };
static const int px[SIZES] = {16, 18, 20, 24};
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
void *tio_lv_malloc(size_t bytes) { return malloc(bytes); }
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

static _Alignas(64) TLKView view;
int main(void)
{
  for (int i = 0; i < SIZES; i++) {
    const TFTFont *f = &stock[i];
    memcpy(node[i] + TIO_STOCK_FONT_NODE_FONT, &f, sizeof f);
  }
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
  assert(widest[0][TLV_M] == 136 && widest[1][TLV_M] <= 136 && f->line_height <= tlv_label_rect(TLV_M).h);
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
  printf("PASS lock_pin_font (%d texts in turbo-px16, at Small and Medium; the 20 px node changes with the size, the PIN font does not)\n", checked);
  return 0;
}
