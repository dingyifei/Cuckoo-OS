/* TMG25: the focus mode ("Do Not Disturb") overlay in our art style and font. What it does and why: dnd_overlay.h. */
#include <stddef.h>
#include "dnd_overlay.h"
#include "dnd_stock.h"
#include "stock_layout.h"
#include "font-v1/font_test.h"
#include "dnd_lottie.inc"

#if TIO_BOARD
extern bool tb_guard_on(void);   /* board-emu-v2/tb_guard.c: this boot's guard decision exists and is on */
#endif

/* The board guard's per-boot decision, the overlay's only switch: false before the decision, on a tripped or off boot,
   and in a tree without the board. Read at the overlay's lottie load (dnd_lottie_load): once, unless stock's pack load fails. */
static bool dnd_on(void)
{
#if TIO_BOARD
  return tb_guard_on();
#else
  return false;
#endif
}

/* A pointer field of the stock overlay view: a 32-bit word (the glasses' pointers; the label fields are 4 bytes apart),
   offsets from stock_layout.h. The host test keeps 32-bit handles there, as tests/notif_geom_test.c does. */
static uint32_t word(const void *view, uint32_t off)
{
  return *(const uint32_t *)(const void *)((const uint8_t *)view + off);   /* stock's fields are 4-byte aligned */
}
static void *slot(const void *view, uint32_t off) { return (void *)(uintptr_t)word(view, off); }

/* The languages in which every Do Not Disturb label of stock 1.0.7.22 is drawn by the module's 24 px tables, by stock's
   own language codes. tests/dnd_coverage_test.py reads stock's tables and checks that this list is exactly those
   languages. The restyle applies only while the glasses use one of them (owner ruling of 2026-12-14: in every other
   language the overlay stays stock's). */
static const char dnd_covered[][6] = {"en-US", "zh-CN", "es-ES", "fr-FR", "it-IT"};

/* Whether code (NUL-terminated) equals want: reads code only while it still matches, so a shorter code stops at its NUL. */
static bool code_is(const char *code, const char *want)
{
  for (size_t i = 0;; i++) {
    if (code[i] != want[i]) return false;
    if (!want[i]) return true;
  }
}

/* Whether the glasses' current language is one of dnd_covered (false when stock has no current code). */
static bool dnd_language_covered(void)
{
  void *manager = i18n_manager();
  const char *code = manager ? i18n_current_code(manager) : NULL;
  if (!code) return false;
  for (size_t i = 0; i < sizeof dnd_covered / sizeof dnd_covered[0]; i++)
    if (code_is(code, dnd_covered[i])) return true;
  return false;
}

/* The six text labels of the overlay's five pages, in page order (page 3 has two, one shown at a time). */
static const uint32_t dnd_labels[] = {
  TIO_STOCK_FOCUS_OVERLAY_LABEL_ON, TIO_STOCK_FOCUS_OVERLAY_LABEL_WAKE, TIO_STOCK_FOCUS_OVERLAY_LABEL_PHONE,
  TIO_STOCK_FOCUS_OVERLAY_LABEL_HOLD, TIO_STOCK_FOCUS_OVERLAY_LABEL_REMOTE, TIO_STOCK_FOCUS_OVERLAY_LABEL_OFF,
};

const void *dnd_lottie_load(const char *name, uint32_t *size)
{
  if (!dnd_on() || !dnd_language_covered()) return stock_pack_load(name, size);
  if (size) *size = DND_LOTTIE_BYTES + 1u;   /* the text and its NUL: stock's pack loader counts the NUL it stores */
  return dnd_lottie_json;
}

bool dnd_overlay_ours(const void *view)
{
  return view && word(view, TIO_STOCK_FOCUS_OVERLAY_LOTTIE_DATA) == (uint32_t)(uintptr_t)dnd_lottie_json;
}

void dnd_refresh(void *view)
{
  stock_dnd_refresh(view);
  if (!dnd_overlay_ours(view)) return;
  /* Our font only while the language is covered. After a switch to another language while this overlay is up, the labels
     keep the font stock's refresh has just set; the art and the places stay ours until stock deletes the overlay. */
  void *font = dnd_language_covered() ? tft_page_font(DND_FONT_PX) : NULL;
  for (size_t i = 0; i < sizeof dnd_labels / sizeof dnd_labels[0]; i++) {
    void *label = slot(view, dnd_labels[i]);
    if (!label) continue;
    if (font && tft_text_covered((const TFTFont *)font, tio_lv_label_get_text(label))) menu_text_font(label, font, 0);
    native_align(label, DND_LV_ALIGN_CENTER, 0, DND_LINE_DY);
  }
  void *lottie = slot(view, TIO_STOCK_FOCUS_OVERLAY_LOTTIE);
  if (lottie) native_align(lottie, DND_LV_ALIGN_TOP_MID, 0, DND_LOTTIE_Y);
}
