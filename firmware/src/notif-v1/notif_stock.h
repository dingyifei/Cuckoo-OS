#ifndef NOTIF_STOCK_H
#define NOTIF_STOCK_H
/* Stock 1.0.6.11 functions the notification card hooks (notif-v1) call. tio_lv_label_set_long_mode and
   tio_lv_obj_update_layout are link.ld symbols that entered the tree through the rebase table (REVIEWED_UNIVERSE_CHANGES
   addLinkld in tools/rebase_derive.py, with their 1.0.5.12 counterparts); menu_text_font is the text_font setter the menu
   and navigation code already bind. Static evidence only (decomp dirty/emu/tmg23-notif static/STATIC.md and
   design/DESIGN.md); nothing here was checked on a device. The fonts come from font-v1/font_stock.h (app_font_get,
   tio_lv_font_builtin). */
#include <stdint.h>

/* lv_label_set_long_mode (label, mode): stops the label's scroll animations, stores the mode and refreshes the text.
   The card's label style function calls it once per label with mode 1 (DOT): that call is 'Call site notif_label_font'.
   The address is the one link.ld also names dc_text_mode; it has a name of its own here because a call site's callee
   must be a reviewed addLinkld row. */
extern void tio_lv_label_set_long_mode(void *label, uint32_t mode);

/* The layout pass of one object tree (inferred lv_obj_update_layout: a re-entry flag, the screen walk and the
   layout-dirty bit at +0x32; the name is not annotated). The card layout calls it on its page root just before it reads
   the root's content height; the result is never read there. That call is 'Call site notif_layout_font'. */
extern void tio_lv_obj_update_layout(void *obj);

/* lv_obj_set_style_text_font (obj, font, selector), the setter stock's label style function itself calls for the card's
   20 px font. */
extern void menu_text_font(void *obj, void *font, uint32_t selector);

/* The card geometry (notif_geom.c). lv_obj_set_x and lv_obj_set_y are the two calls of lv_obj_set_pos (set_x with r1 = x,
   then set_y with the saved y), and tio_lv_obj_align_card is lv_obj_align (obj, align, x, y), the callee of
   the align step's TOP_MID call ('Call site notif_lift'). All three entered the tree through the rebase table (addLinkld);
   lv_obj_align is also the old tree's tio_lv_obj_align / native_align, and has a name of its own here because a call
   site's callee must be an addLinkld row. The others are the old tree's link.ld rows: lv_obj_has_flag (native_has_flag),
   lv_obj_get_width / lv_obj_get_height (coordinates as of the last layout pass), lv_obj_set_size and the radius and
   padding setters (value, selector). */
extern void tio_lv_obj_set_x(void *obj, int32_t x);
extern void tio_lv_obj_set_y(void *obj, int32_t y);
extern void tio_lv_obj_align_card(void *obj, uint32_t align, int32_t x, int32_t y);
extern _Bool native_has_flag(void *obj, uint32_t flag);
extern int32_t tio_lv_obj_get_width(void *obj);
extern int32_t tio_lv_obj_get_height(void *obj);
extern void tio_lv_obj_set_size(void *obj, int32_t w, int32_t h);
extern void tio_lv_obj_set_style_radius(void *obj, int32_t value, uint32_t selector);
extern void tio_lv_obj_set_style_pad_top(void *obj, int32_t value, uint32_t selector);
extern void tio_lv_obj_set_style_pad_bottom(void *obj, int32_t value, uint32_t selector);
extern void tio_lv_obj_set_style_pad_left(void *obj, int32_t value, uint32_t selector);
extern void tio_lv_obj_set_style_pad_right(void *obj, int32_t value, uint32_t selector);
/* The card at pitch 18 (notif_geom.c): lv_obj_set_style_text_line_space (obj, value, selector), the setter the card
   build calls with 6 on the body label (and the label style function with 0 on all four labels before it). It entered
   the tree through the rebase table (addLinkld). */
extern void tio_lv_obj_set_style_text_line_space(void *obj, int32_t value, uint32_t selector);
/* The card's stepped intensity (notif_geom.c): lv_obj_set_style_text_color (obj, colour, selector), the setter the
   card's label style function calls with lens-full (0x00ff00) on all four labels, and lv_obj_set_style_opa (obj, opa,
   selector), style property 0x5f (opa, not opa_layered, so no layer). Both are the old tree's link.ld rows
   (native_text_color, menu_opa), declared as the menu and navigation code declare them; the colour goes in r1 as
   0x00RRGGBB, the byte order of stock's own call. */
extern void native_text_color(void *obj, uint32_t rgb, uint32_t selector);
extern void menu_opa(void *obj, uint8_t opa, uint32_t selector);
/* The card guard (notif_card.c notif_card_font_on): lv_obj_get_style_prop (obj, part, prop), stock 1.0.6.11 0x1056_bcf8
   (its assert names it: 'lv_obj_get_style_prop', lv_obj_style.c, 'obj != NULL'). It entered the tree through the rebase
   table (addLinkld; 1.0.5.12 0x1054_82b0, the same instructions). Read on its bytes: r0 = the object, asserted non-NULL
   (__assert at 0x1056_bd26, so a NULL object is never passed); r1 = the part, ORed with the object's state (+0x30) into
   the selector; r2 = the style property (0x5a = text_font, the value the text_font setter passes). It looks the property
   up in the object's styles for that selector, then, for an inheritable property such as text_font (flag byte 0x05 at
   0x181f_ff9c), in each parent's main part, and otherwise returns the property's default (for text_font the built-in
   font pointer 0x181b_7d58): never garbage. It returns lv_style_value_t, a 4-byte union, in r0 (here read as the
   pointer). It allocates nothing and stores only into its own stack frame. */
extern const void *tio_lv_obj_get_style_prop(void *obj, uint32_t part, uint32_t prop);
#endif
