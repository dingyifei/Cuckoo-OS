/* Host test for the notification card's 24 px font (TMG23, src/notif-v1/notif_card.c) against stubbed stock:
 * - notif_card_font asks app_font_get for (24, 0, 0, regular) once per call and returns that font, or NULL when stock
 *   gives NULL or LVGL's built-in font;
 * - notif_card_long_mode makes the stock long-mode call first, with its two arguments unchanged, then sets the label's
 *   text_font to the 24 px font with the same label and selector 0, as stock's own font call; with NULL or the built-in
 *   font it sets nothing, so the label keeps stock's 20 px font;
 * - it calls each stock function at most once and touches no other label.
 * The layout thunk (notif_card_thunk.S) is Arm code and is checked on the built image (tests/notif_card_image_test.py).
 * Built with the tree's base flags. */
#include "notif-v1/notif_card.h"
#include "notif-v1/notif_stock.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

const TFTFont tio_lv_font_builtin;
static TFTFont lat24, other;
static const TFTFont *font_result;
static int calls, font_calls, mode_calls, text_font_calls;
static int font_args[4];
static void *mode_obj, *font_obj;
static uint32_t mode_value, font_selector;
static void *font_set;
static int order[4];   /* 1 = long mode, 2 = app_font_get, 3 = text_font, in call order */

const TFTFont *app_font_get(int size, int pixel, int kind, int style)
{
  font_calls++;
  font_args[0] = size;
  font_args[1] = pixel;
  font_args[2] = kind;
  font_args[3] = style;
  assert(calls < 4);
  order[calls++] = 2;
  return font_result;
}
void tio_lv_label_set_long_mode(void *label, uint32_t mode)
{
  mode_calls++;
  mode_obj = label;
  mode_value = mode;
  assert(calls < 4);
  order[calls++] = 1;
}
void menu_text_font(void *obj, void *font, uint32_t selector)
{
  text_font_calls++;
  font_obj = obj;
  font_set = font;
  font_selector = selector;
  assert(calls < 4);
  order[calls++] = 3;
}
void tio_lv_obj_update_layout(void *obj) { (void)obj; assert(!"only the thunk calls the layout pass"); }
/* Unused stock names font_stock.h declares. */
void font_preload_reset(void) {}
void *font_find_node(int route, int size, int style, void **first) { (void)route; (void)size; (void)style; (void)first; return NULL; }
void *tio_lv_malloc(size_t bytes) { (void)bytes; return NULL; }

static void reset(const TFTFont *result)
{
  calls = font_calls = mode_calls = text_font_calls = 0;
  memset(font_args, -1, sizeof font_args);
  memset(order, 0, sizeof order);
  mode_obj = font_obj = font_set = NULL;
  mode_value = font_selector = 0xffffffffu;
  font_result = result;
}

int main(void)
{
  int label_a, label_b;

  /* notif_card_font: the request and its three outcomes */
  reset(&lat24);
  assert(notif_card_font() == &lat24 && font_calls == 1);
  assert(font_args[0] == TIO_STOCK_FONT_SIZE_TITLE && font_args[0] == 24 && font_args[1] == 0 && font_args[2] == 0 &&
         font_args[3] == TIO_STOCK_FONT_STYLE_REGULAR);
  assert(font_args[2] != TFT_ABI_FONT_KIND_PUNCT);   /* never the punctuation wrapper */
  reset(&other);
  assert(notif_card_font() == &other);   /* any real font stock gives (Roboto 24 when the pair is not installed) */
  reset(NULL);
  assert(notif_card_font() == NULL && font_calls == 1);
  reset(&tio_lv_font_builtin);
  assert(notif_card_font() == NULL && font_calls == 1);

  /* notif_card_long_mode: stock call first, unchanged; then the 24 px font on the same label, selector 0 */
  reset(&lat24);
  notif_card_long_mode(&label_a, 1);
  assert(mode_calls == 1 && mode_obj == &label_a && mode_value == 1);
  assert(font_calls == 1 && text_font_calls == 1 && font_obj == &label_a && font_set == &lat24 && font_selector == 0);
  assert(calls == 3 && order[0] == 1 && order[1] == 2 && order[2] == 3);
  reset(&lat24);
  notif_card_long_mode(&label_b, 3);   /* another mode passes through as it is */
  assert(mode_obj == &label_b && mode_value == 3 && font_obj == &label_b && font_set == &lat24 && order[0] == 1);

  /* fallback: NULL or the built-in font leaves the label as stock set it */
  reset(NULL);
  notif_card_long_mode(&label_a, 1);
  assert(mode_calls == 1 && mode_obj == &label_a && font_calls == 1 && text_font_calls == 0 && calls == 2);
  reset(&tio_lv_font_builtin);
  notif_card_long_mode(&label_a, 1);
  assert(mode_calls == 1 && font_calls == 1 && text_font_calls == 0 && font_set == NULL && calls == 2);

  printf("PASS notif card: the 24 px request is app_font_get(24, 0, 0, regular); NULL and the built-in font give NULL; "
         "the label style's long-mode call goes to stock first with its arguments unchanged, then the label gets the "
         "24 px font with selector 0, and nothing more when the request falls back\n");
  return 0;
}
