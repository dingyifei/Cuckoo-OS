#ifndef DND_STOCK_H
#define DND_STOCK_H
/* Stock 1.0.7.22 functions the Do Not Disturb overlay hooks (dnd-v1) call, all link.ld rows of the active rebase table.
   stock_dnd_refresh and stock_pack_load came with TMG25; the others the tree already binds (menu, navigation and
   notification code). The overlay's functions have the same instructions as on 1.0.6.11, where they were read (decomp
   dirty/tmg24-music TMG25-DND-RESTYLE-SCOPE-20261214.md section 1); only branch targets, literal words and log line
   numbers moved. Static evidence only; nothing here was checked on a device. */
#include <stdint.h>

/* The focus mode overlay's text refresh (view): for each {label, key, size} row of the view's label list it sets the font
   stock picks for that size and the current language, then the label's text from the i18n tables, and last it shows
   the one page-3 label that matches the view's remote-exit flag. Two callers: the overlay's ensure step, which runs at
   the start of every show function after the pages and the lottie exist ('Call site dnd_refresh_ensure'), and the
   language listener, once per live overlay ('Call site dnd_refresh_lang'). */
extern void stock_dnd_refresh(void *view);

/* The resource pack loader (name, size): the data of the named entry of the lottie pack, loaded once into a cache map by
   name and kept until the release by name; *size gets the entry's size plus one (the loader stores a NUL after the data,
   on a fresh load and on a cache hit alike). NULL, with *size 0 or unwritten, when the entry cannot be loaded. The
   overlay's lottie data load calls it until one load succeeds, then no more in that overlay's lifetime ('Call site dnd_lottie'). */
extern const void *stock_pack_load(const char *name, uint32_t *size);

/* The app font getter's regular route (size, pixel): menu_font(24, 0) is the 24 px default-chain font, whose node holds
   the module's pixel tables ahead of stock Roboto (font-v1). */
extern void *menu_font(int size, int pixel);
/* lv_obj_set_style_text_font (obj, font, selector). */
extern void menu_text_font(void *obj, void *font, uint32_t selector);
/* lv_obj_align (obj, align, x, y): stores the alignment and the offsets; LVGL places the object from them at each layout,
   with its size of that moment. */
extern void native_align(void *obj, int align, int x, int y);
/* lv_label_get_text (label): the label's text (NUL-terminated UTF-8). */
extern const char *tio_lv_label_get_text(void *label);
/* The I18nManager singleton (made on first call) and its current language code ("en-US", "zh-CN", ...), or NULL; the
   tree's board binds both (board-emu-v2/board.c), and stock's own text refresh calls both. */
extern void *i18n_manager(void);
extern const char *i18n_current_code(void *manager);
#endif
