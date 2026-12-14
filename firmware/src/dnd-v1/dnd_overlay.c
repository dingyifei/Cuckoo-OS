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
   and in a tree without the board. Read once per overlay, at its lottie load (dnd_lottie_load). */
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

/* The six text labels of the overlay's five pages, in page order (page 3 has two, one shown at a time). */
static const uint32_t dnd_labels[] = {
  TIO_STOCK_FOCUS_OVERLAY_LABEL_ON, TIO_STOCK_FOCUS_OVERLAY_LABEL_WAKE, TIO_STOCK_FOCUS_OVERLAY_LABEL_PHONE,
  TIO_STOCK_FOCUS_OVERLAY_LABEL_HOLD, TIO_STOCK_FOCUS_OVERLAY_LABEL_REMOTE, TIO_STOCK_FOCUS_OVERLAY_LABEL_OFF,
};

const void *dnd_lottie_load(const char *name, uint32_t *size)
{
  if (!dnd_on()) return stock_pack_load(name, size);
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
  void *font = menu_font(DND_FONT_PX, 0);
  for (size_t i = 0; i < sizeof dnd_labels / sizeof dnd_labels[0]; i++) {
    void *label = slot(view, dnd_labels[i]);
    if (!label) continue;
    if (font && tft_text_covered((const TFTFont *)font, tio_lv_label_get_text(label))) menu_text_font(label, font, 0);
    native_align(label, DND_LV_ALIGN_CENTER, 0, DND_LINE_DY);
  }
  void *lottie = slot(view, TIO_STOCK_FOCUS_OVERLAY_LOTTIE);
  if (lottie) native_align(lottie, DND_LV_ALIGN_TOP_MID, 0, DND_LOTTIE_Y);
}
