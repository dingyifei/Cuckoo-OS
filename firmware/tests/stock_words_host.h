#ifndef TIO_STOCK_WORDS_HOST_H
#define TIO_STOCK_WORDS_HOST_H
/* Host ABI shim for the 1.0.7.22 host models that run sliced module code over stock objects (native_ui_test.c,
 * native_lifecycle_test.c). That code reads stock objects (the menu, its tiles, plug-ins and records vector, the view
 * manager, an LVGL timer) at stock_layout.h offsets of the 32-bit target, where a pointer is one 32-bit word. On a 64-bit
 * host a pointer is two such words, so the fields of a stock object cannot sit at the target offsets without overlapping
 * (the records vector at +4 is three host pointers wide, and the plug-in vector starts at +0x10).
 * This header widens every target word to a host word: each offset below is redefined as its stock_layout.h value times
 * sizeof(void *)/sizeof(uint32_t). The fields keep the target's order and relative spacing, and nothing is typed here.
 * Not words, so left as they are: the record size (TIO_STOCK_RECORD_BYTES: a short-form record holds no pointer and
 * menu_records.h walks it in bytes) and the image header (TIO_STOCK_IMAGE_INFO_*: bytes the decoder fills).
 * Include it after stock_layout.h (the host flags force-include it) and before the sliced code. */
#include <stdint.h>
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
#error "stock_words_host.h is for the 1.0.7.22 host models only"
#endif
#define TIO_HOST_WORDS(o) ((unsigned)((o)*(sizeof(void *)/sizeof(uint32_t))))
enum {
 TIO_HOST_MENU_ROOT=TIO_HOST_WORDS(TIO_STOCK_MENU_ROOT),
 TIO_HOST_MENU_RECORDS=TIO_HOST_WORDS(TIO_STOCK_MENU_RECORDS),
 TIO_HOST_MENU_PLUGINS=TIO_HOST_WORDS(TIO_STOCK_MENU_PLUGINS),
 TIO_HOST_MENU_PLUGINS_END=TIO_HOST_WORDS(TIO_STOCK_MENU_PLUGINS_END),
 TIO_HOST_PLUGIN_BYTES=TIO_HOST_WORDS(TIO_STOCK_PLUGIN_BYTES),
 TIO_HOST_MENU_TILE_BEGIN=TIO_HOST_WORDS(TIO_STOCK_MENU_TILE_BEGIN),
 TIO_HOST_MENU_TILE_END=TIO_HOST_WORDS(TIO_STOCK_MENU_TILE_END),
 TIO_HOST_MENU_TILE_BYTES=TIO_HOST_WORDS(TIO_STOCK_MENU_TILE_BYTES),
 TIO_HOST_MENU_TILE_OBJ=TIO_HOST_WORDS(TIO_STOCK_MENU_TILE_OBJ),
 TIO_HOST_MENU_TILE_IMAGE=TIO_HOST_WORDS(TIO_STOCK_MENU_TILE_IMAGE),
 TIO_HOST_MENU_TILE_LABEL=TIO_HOST_WORDS(TIO_STOCK_MENU_TILE_LABEL),
 TIO_HOST_MENU_SELECTED=TIO_HOST_WORDS(TIO_STOCK_MENU_SELECTED),
 TIO_HOST_MENU_BYTES=TIO_HOST_WORDS(TIO_STOCK_MENU_BYTES),
 TIO_HOST_MANAGER_ROOT=TIO_HOST_WORDS(TIO_STOCK_MANAGER_ROOT),
 TIO_HOST_MANAGER_MENU=TIO_HOST_WORDS(TIO_STOCK_MANAGER_MENU),
 TIO_HOST_TIMER_CB=TIO_HOST_WORDS(TIO_STOCK_TIMER_CB),
 TIO_HOST_TIMER_USER=TIO_HOST_WORDS(TIO_STOCK_TIMER_USER),
};
#undef TIO_STOCK_MENU_ROOT
#define TIO_STOCK_MENU_ROOT ((unsigned)TIO_HOST_MENU_ROOT)
#undef TIO_STOCK_MENU_RECORDS
#define TIO_STOCK_MENU_RECORDS ((unsigned)TIO_HOST_MENU_RECORDS)
#undef TIO_STOCK_MENU_PLUGINS
#define TIO_STOCK_MENU_PLUGINS ((unsigned)TIO_HOST_MENU_PLUGINS)
#undef TIO_STOCK_MENU_PLUGINS_END
#define TIO_STOCK_MENU_PLUGINS_END ((unsigned)TIO_HOST_MENU_PLUGINS_END)
#undef TIO_STOCK_PLUGIN_BYTES
#define TIO_STOCK_PLUGIN_BYTES ((unsigned)TIO_HOST_PLUGIN_BYTES)
#undef TIO_STOCK_MENU_TILE_BEGIN
#define TIO_STOCK_MENU_TILE_BEGIN ((unsigned)TIO_HOST_MENU_TILE_BEGIN)
#undef TIO_STOCK_MENU_TILE_END
#define TIO_STOCK_MENU_TILE_END ((unsigned)TIO_HOST_MENU_TILE_END)
#undef TIO_STOCK_MENU_TILE_BYTES
#define TIO_STOCK_MENU_TILE_BYTES ((unsigned)TIO_HOST_MENU_TILE_BYTES)
#undef TIO_STOCK_MENU_TILE_OBJ
#define TIO_STOCK_MENU_TILE_OBJ ((unsigned)TIO_HOST_MENU_TILE_OBJ)
#undef TIO_STOCK_MENU_TILE_IMAGE
#define TIO_STOCK_MENU_TILE_IMAGE ((unsigned)TIO_HOST_MENU_TILE_IMAGE)
#undef TIO_STOCK_MENU_TILE_LABEL
#define TIO_STOCK_MENU_TILE_LABEL ((unsigned)TIO_HOST_MENU_TILE_LABEL)
#undef TIO_STOCK_MENU_SELECTED
#define TIO_STOCK_MENU_SELECTED ((unsigned)TIO_HOST_MENU_SELECTED)
#undef TIO_STOCK_MANAGER_ROOT
#define TIO_STOCK_MANAGER_ROOT ((unsigned)TIO_HOST_MANAGER_ROOT)
#undef TIO_STOCK_MANAGER_MENU
#define TIO_STOCK_MANAGER_MENU ((unsigned)TIO_HOST_MANAGER_MENU)
#undef TIO_STOCK_TIMER_CB
#define TIO_STOCK_TIMER_CB ((unsigned)TIO_HOST_TIMER_CB)
#undef TIO_STOCK_TIMER_USER
#define TIO_STOCK_TIMER_USER ((unsigned)TIO_HOST_TIMER_USER)
#endif
