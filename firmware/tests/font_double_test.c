/* Host test: the 24 px text font-v1 draws from the 12 px tables (src/font-v1/font_test.c, tft_glyph_dsc_x2 and
 * tft_glyph_bitmap_x2) is, glyph by glyph and byte by byte, what stock's fmt_txt callbacks draw from the 24 px tables the
 * image stored before. Built and run by tests/font_double_test.py, which writes the stored tables to stored24.inc (from
 * tools/font_tables.py, checked against pinned hashes) and puts its directory on the include path.
 *
 * The 24 px pair is taken from the font node after the real tft_preload_shim. Stock's two fmt_txt callbacks are modelled
 * here from their instructions on 1.0.7.22 (1 bpp, no kerning): the reference runs them on the stored tables; the module
 * reaches the descriptor model through the built-in font, as on the glasses.
 *   1. Every code point 0..0x10FFFF and the tab, on each of the pair's three fonts: the same answer, and the same descriptor
 *      byte for byte, with and without a next letter.
 *   2. Every glyph: the same return value and the same draw buffer byte for byte, with rows as wide as the box (stock's
 *      stride) and wider (rounded up to 16, plus 1, plus 64). The buffer starts as a pattern, so a byte one side leaves
 *      alone (the end of a wide row, the bytes around the pixels) must be left alone by the other.
 *   3. No draw buffer, or one without pixels: NULL for every code point and no byte written, on the 24 px pair; NULL and
 *      no stock call on the 20 px pair and the card's 16 px font.
 *   4. The 20 px pair and the card's font keep stock's own callbacks (with the module's check for a missing buffer).
 *   5. The enlarged letters of large labels (tft_big_font): 26 and 28 px text is drawn as 24 px text is; 32 px text is turbo-px16 and 48 px text the
 *      12 px Latin table with each pixel a 2 x 2 or 4 x 4 block, for every code point. */
#include "font-v1/font_test.h"
#include "font-v1/font_abi.h"
#include "stored24.inc"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- stock, modelled ---- */
static int dsc_calls, bitmap_calls;
static const uint32_t *model_record(const TFTFont *f, uint32_t letter)
{
  const TFTDsc *d = f->dsc;
  if (letter == 9u) letter = 0x20u;
  if (!letter) return NULL;
  for (unsigned i = 0; i < (d->bits & 0x1ffu); i++) {
    const TFTCmap *m = &d->cmaps[i];
    uint32_t rcp = letter - m->range_start;
    if (rcp >= m->range_length) continue;
    if (m->type == TFT_ABI_CMAP_FORMAT0_TINY) return d->glyph_dsc + 2u * (m->glyph_id_start + rcp);
    assert(m->type == TFT_ABI_CMAP_SPARSE_TINY);
    for (unsigned k = 0; k < m->list_length; k++)
      if (m->unicode_list[k] == rcp) return d->glyph_dsc + 2u * (m->glyph_id_start + k);
    return NULL;
  }
  return NULL;
}
typedef struct { TFTGlyph g; uint8_t format, flags, tail[16]; } Out;
static int model_glyph_dsc(const TFTFont *f, TFTGlyph *out, uint32_t letter, uint32_t next)
{
  (void)next;   /* no kerning in these tables */
  dsc_calls++;
  const TFTDsc *d = f->dsc;
  assert(!d->kern_dsc);
  const uint32_t *r = model_record(f, letter);
  if (!r) return 0;
  uint32_t adv = r[0] >> 20;
  if (letter == 9u) adv *= 2u;
  out->adv_w = (uint16_t)((adv + 8u) >> 4);
  out->box_h = (uint16_t)(r[1] >> 8 & 255u);
  out->box_w = (uint16_t)(r[1] & 255u);
  out->ofs_x = (int8_t)(r[1] >> 16);
  out->ofs_y = (int8_t)(r[1] >> 24);
  if (letter == 9u) out->box_w = (uint16_t)(out->box_w * 2);
  Out *o = (Out *)(void *)out;
  o->format = (uint8_t)(d->bits >> 9 & 15u);
  o->flags &= (uint8_t)~1u;
  return 1;
}
static const void *model_bitmap(const void *glyph, uint32_t letter, void *draw_buf)
{
  bitmap_calls++;
  const TFTFont *f = ((const TFTGlyph *)glyph)->resolved_font;
  const TFTDsc *d = f->dsc;
  const uint32_t *r = model_record(f, letter);
  if (!r) return NULL;
  unsigned w = r[1] & 255u, h = r[1] >> 8 & 255u, bit = 0;
  if (!(w * h)) return NULL;
  const uint8_t *in = d->glyph_bitmap + (r[0] & 0xfffffu);
  TFTDrawBuf *b = draw_buf;
  uint8_t *out = b->data;
  for (unsigned y = 0; y < h; y++, out += b->stride)   /* stock asks its width-to-stride helper; the buffer holds the same number */
    for (unsigned x = 0; x < w; x++, bit++) out[x] = in[bit / 8] >> (7 - bit % 8) & 1 ? 0xff : 0x00;
  return draw_buf;
}
const TFTFont tio_lv_font_builtin = {(void (*)(void))model_glyph_dsc, (void (*)(void))model_bitmap, NULL, 16, 3, 0, -1, 1,
                                     NULL, NULL, NULL};

/* ---- the font manager, as tests/font_install_test.c models it ---- */
typedef struct { _Alignas(8) uint8_t bytes[TIO_STOCK_FONT_NODE_FONT + sizeof(void *)]; } Node;
static Node node20, node24, node_big[4];
static const int px_big[4] = {26, 28, 32, 48};
static TFTFont stock_big[4];
static TFTFont roboto20, roboto24, wrap20, wrap24;
void font_preload_reset(void) {}
void *font_find_node(int route, int size, int style, void **first)
{
  (void)route; (void)style; (void)first;
  for (int i = 0; i < 4; i++) if (size == px_big[i]) return &node_big[i];
  return size == TIO_STOCK_FONT_SIZE_TEXT ? &node20 : size == TIO_STOCK_FONT_SIZE_TITLE ? &node24 : NULL;
}
static const TFTFont *font_of(const Node *n)
{
  const TFTFont *f;
  memcpy(&f, n->bytes + TIO_STOCK_FONT_NODE_FONT, sizeof f);
  return f;
}
static void set_font(Node *n, const TFTFont *f) { memcpy(n->bytes + TIO_STOCK_FONT_NODE_FONT, &f, sizeof f); }
const TFTFont *app_font_get(int size, int pixel, int kind, int style)
{
  (void)pixel; (void)style;
  int text = size == TIO_STOCK_FONT_SIZE_TEXT;
  if (kind == TFT_ABI_FONT_KIND_PUNCT) return text ? &wrap20 : &wrap24;
  return font_of(text ? &node20 : &node24);
}
void *tio_lv_malloc(size_t bytes) { return malloc(bytes); }
void tio_lv_free(void *p) { free(p); }
const TFTFont *stock_punct_font(int size) { (void)size; assert(!"no Chinese stock page in this test"); return NULL; }

/* ---- the comparison ---- */
#define GUARD 64u
#define LAST 0x10ffffu
static uint8_t ours[GUARD * 2u + 128u * 64u], theirs[sizeof ours];
static unsigned glyphs, buffers;

static void describe(const TFTFont *font, Out *out, uint32_t letter, uint32_t next, int *answer)
{
  memset(out, 0xa5, sizeof *out);
  *answer = ((TFTGlyphDescribe)font->get_glyph_dsc)(font, &out->g, letter, next);
}
static void compare(const TFTFont *font, const TFTFont *stored, uint32_t letter)
{
  for (uint32_t next = 0; next < 2; next++) {
    Out a, b;
    int ra, rb;
    describe(font, &a, letter, next ? 'A' : 0u, &ra);
    describe(stored, &b, letter, next ? 'A' : 0u, &rb);
    if (ra != rb || memcmp(&a, &b, sizeof a)) { printf("FAIL descriptor U+%04X\n", letter); exit(1); }
    if (next) continue;
    a.g.resolved_font = font;
    b.g.resolved_font = stored;
    unsigned w = ra ? b.g.box_w : 8u, h = ra ? b.g.box_h : 8u;   /* a letter neither holds is asked for all the same */
    if (!w || !h) w = h = 8u;                         /* a space */
    const unsigned strides[] = {w, (w + 15u) & ~15u, w + 1u, w + 64u};
    for (unsigned s = 0; s < sizeof strides / sizeof strides[0]; s++) {
      size_t bytes = (size_t)strides[s] * h;
      size_t all = 2u * GUARD + bytes;
      assert(all <= sizeof ours);
      memset(ours, 0x5a, all);
      memset(theirs, 0x5a, all);
      TFTDrawBuf da = {0}, db;
      da.w = (uint16_t)w; da.h = (uint16_t)h; da.stride = (uint16_t)strides[s]; da.data_size = (uint32_t)bytes;
      db = da;
      da.data = ours + GUARD;
      db.data = theirs + GUARD;
      const TFTDrawBuf da_before = da;
      const void *pa = ((TFTGlyphBitmap)font->get_glyph_bitmap)(&a.g, letter, &da);
      const void *pb = ((TFTGlyphBitmap)stored->get_glyph_bitmap)(&b.g, letter, &db);
      if ((pa != NULL) != (pb != NULL) || (pa && pa != &da) || memcmp(ours, theirs, all) ||
          memcmp(&da, &da_before, sizeof da)) {
        printf("FAIL bitmap U+%04X stride %u\n", letter, strides[s]);
        exit(1);
      }
      if (pa && !s) glyphs++;
      buffers++;
      if (!pa) break;
    }
  }
}
/* 3: nothing is drawn, and nothing written, without a buffer or without pixels. */
static unsigned no_buffer(const TFTFont *font, int doubled)
{
  unsigned asked = 0;
  for (uint32_t letter = 0; letter <= 0xffffu; letter++) {
    Out a;
    int found;
    describe(font, &a, letter, 0, &found);
    a.g.resolved_font = font;
    Out before;
    memcpy(&before, &a, sizeof a);
    int calls = bitmap_calls, dcalls = dsc_calls;
    if (((TFTGlyphBitmap)font->get_glyph_bitmap)(&a.g, letter, NULL) != NULL) { printf("FAIL U+%04X drawn without a buffer\n", letter); exit(1); }
    if (doubled) {   /* the 24 px pair: a buffer whose pixels are missing */
      TFTDrawBuf empty = {0}, kept;
      empty.w = 24; empty.h = 24; empty.stride = 24;
      memcpy(&kept, &empty, sizeof empty);
      assert(((TFTGlyphBitmap)font->get_glyph_bitmap)(&a.g, letter, &empty) == NULL);
      assert(memcmp(&kept, &empty, sizeof empty) == 0);
    }
    assert(bitmap_calls == calls && dsc_calls == dcalls && memcmp(&before, &a, sizeof a) == 0);
    asked++;
  }
  return asked;
}

/* 5: every glyph of an enlarged font against the stock drawing of its table's own glyph, each pixel n x n. */
static unsigned enlarged(const TFTFont *font, unsigned n)
{
  static uint8_t small[64u * 64u];
  TFTFont table;
  unsigned drawn = 0;
  memcpy(&table, font, sizeof table);
  for (uint32_t letter = 0; letter <= LAST; letter++) {
    Out a, b;
    int ra;
    describe(font, &a, letter, 0, &ra);
    memset(&b, 0xa5, sizeof b);
    const int rb = model_glyph_dsc(&table, &b.g, letter, 0);
    assert(ra == rb);
    if (!ra) continue;
    assert(a.g.adv_w == b.g.adv_w * n && a.g.box_w == b.g.box_w * n && a.g.box_h == b.g.box_h * n);
    assert(a.g.ofs_x == b.g.ofs_x * (int)n && a.g.ofs_y == b.g.ofs_y * (int)n);
    a.g.resolved_font = font;
    b.g.resolved_font = &table;
    const unsigned w = a.g.box_w, h = a.g.box_h, stride = w + 5u;
    const size_t all = 2u * GUARD + (size_t)stride * h;
    assert(all <= sizeof ours && sizeof small >= (size_t)b.g.box_w * b.g.box_h);
    memset(ours, 0x5a, all);
    TFTDrawBuf da = {0}, db = {0};
    da.stride = (uint16_t)stride; da.data = ours + GUARD;
    db.stride = b.g.box_w; db.data = small;
    const void *pa = ((TFTGlyphBitmap)font->get_glyph_bitmap)(&a.g, letter, &da), *pb = model_bitmap(&b.g, letter, &db);
    assert((pa != NULL) == (pb != NULL) && (!pa || pa == &da));
    for (size_t i = 0; i < all; i++) {
      const size_t at = i - GUARD, y = at / stride, x = at % stride;
      const int in = pa && i >= GUARD && y < h && x < w;
      if (ours[i] != (in ? small[y / n * b.g.box_w + x / n] : 0x5a)) { printf("FAIL %u times U+%04X byte %zu\n", n, letter, i); exit(1); }
    }
    drawn += pa != NULL;
  }
  return drawn;
}

int main(void)
{
  set_font(&node20, &roboto20);
  set_font(&node24, &roboto24);
  tft_preload_shim();
  /* The 12 px pair stands at the 20 px node at Small; Medium, the start's size, is put back. */
  assert(tft_text_size(TFT_TEXT_SMALL));
  const TFTFont *lat20 = font_of(&node20);
  assert(tft_text_size(TFT_TEXT_MEDIUM));
  const TFTFont *cjk20 = lat20->fallback, *ext20 = cjk20->fallback, *lat = font_of(&node24), *cjk = lat->fallback, *ext = cjk->fallback;
  assert(lat20 != &roboto20 && lat != &roboto24 && ext20->fallback == &roboto20 && ext->fallback == &roboto24);

  /* The same line metrics as the stored fonts, and the 12 px tables behind them. */
  const TFTFont *const ours24[] = {lat, cjk, ext}, *const ours20[] = {lat20, cjk20, ext20};
  TFTFont stored[3];
  memcpy(&stored[0], &tft_lat24_font, sizeof stored[0]);
  memcpy(&stored[1], &tft_cjk24_font, sizeof stored[1]);
  memcpy(&stored[2], &tft_ext24_font, sizeof stored[2]);
  for (int i = 0; i < 3; i++) {
    const TFTFont *f = ours24[i];
    stored[i].get_glyph_dsc = tio_lv_font_builtin.get_glyph_dsc;
    stored[i].get_glyph_bitmap = tio_lv_font_builtin.get_glyph_bitmap;
    assert(f->line_height == stored[i].line_height && f->base_line == stored[i].base_line);
    assert(f->underline_position == stored[i].underline_position && f->underline_thickness == stored[i].underline_thickness);
    assert(f->subpx_kerning == stored[i].subpx_kerning && !f->release_glyph && !f->user_data);
    assert(f->dsc == ours20[i]->dsc);
  }

  for (uint32_t letter = 0; letter <= LAST; letter++) {
    compare(lat, &stored[0], letter);
    compare(cjk, &stored[1], letter);
    compare(ext, &stored[2], letter);
  }
  unsigned ink = 0;
  for (int i = 0; i < 3; i++)
    for (uint32_t letter = 1; letter <= 0xffffu; letter++) {
      const uint32_t *r = model_record(&stored[i], letter);
      ink += r && (r[1] & 0xffffu);
    }
  assert(glyphs == ink);

  unsigned asked = no_buffer(lat, 1) + no_buffer(cjk, 1) + no_buffer(ext, 1) + no_buffer(lat20, 0) + no_buffer(cjk20, 0) + no_buffer(ext20, 0);
  const TFTFont *card = tft_card16_font_new();
  assert(card && card->fallback == &roboto20);
  const TFTFont *medium20 = font_of(&node20);   /* the Medium text size's font of the 20 px node */
  assert(medium20 != lat20 && medium20->dsc == card->dsc && medium20->fallback == &roboto20);
  asked += no_buffer(card, 0) + no_buffer(medium20, 0);

  /* 4: the other fonts are drawn by stock's callbacks, as before. */
  const TFTFont *direct[] = {lat20, cjk20, card, ext20};
  for (unsigned i = 0; i < 4; i++) {
    assert(direct[i]->get_glyph_dsc == tio_lv_font_builtin.get_glyph_dsc);
    assert(direct[i]->get_glyph_bitmap == lat20->get_glyph_bitmap && direct[i]->get_glyph_bitmap != lat->get_glyph_bitmap);
    TFTGlyph g = {.resolved_font = direct[i]};
    TFTDrawBuf b = {0};
    b.stride = 64;
    b.data = ours;
    int calls = bitmap_calls;
    assert(((TFTGlyphBitmap)direct[i]->get_glyph_bitmap)(&g, i == 3 ? 0x142u : 'A', &b) == &b && bitmap_calls == calls + 1);
  }
  assert(lat->get_glyph_dsc == cjk->get_glyph_dsc && lat->get_glyph_dsc == ext->get_glyph_dsc && lat->get_glyph_dsc != tio_lv_font_builtin.get_glyph_dsc);

  /* 5 */
  const TFTFont *big[4];
  for (int i = 0; i < 4; i++) {
    set_font(&node_big[i], &stock_big[i]);
    stock_big[i].line_height = px_big[i];
    big[i] = tft_big_font(&stock_big[i], "10:0", 0);
    assert(big[i] != &stock_big[i]);
  }
  for (int i = 0; i < 2; i++)
    assert(big[i]->dsc == lat->dsc && big[i]->get_glyph_dsc == lat->get_glyph_dsc && big[i]->get_glyph_bitmap == lat->get_glyph_bitmap && big[i]->fallback->dsc == cjk->dsc && big[i]->fallback->fallback->dsc == ext->dsc);
  assert(big[2]->dsc == card->dsc && big[3]->dsc == lat->dsc);
  const unsigned large = enlarged(big[2], 2), hero = enlarged(big[3], 4);
  assert(large > 4000 && hero > 150);
  (void)no_buffer(big[2], 1);
  (void)no_buffer(big[3], 1);
  printf("32 px: %u glyphs of turbo-px16 doubled; 48 px: %u glyphs of the 12 px table four times\n", large, hero);

  printf("PASS 24 px drawing: %u glyphs drawn from the 12 px tables equal stock's drawing of the stored 24 px tables, byte "
         "for byte in %u draw buffers (row as wide as the box, and wider); the descriptors are equal for every code point "
         "up to U+%X; %u requests without a draw buffer drew nothing\n", glyphs, buffers, LAST, asked);
  return 0;
}
