#ifndef TIO_TILE_NATIVE_H
#define TIO_TILE_NATIVE_H
#include "tile_config.h"
void fm_tile_snapshot(TTVisible *);
unsigned fm_tile_count(void),fm_tile_id(unsigned),fm_tile_rank(unsigned);
bool fm_tiles_apply(void *),fm_tiles_busy(void);
void fm_tiles_forget(void *);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
/* 1.0.7.22 (port-1 step 4c): the records hook adopts the stored tile order and hide mask for an armed menu (remote_native.c);
 * a changed order reaches stock's list through stock's own rebuild, and a language change through its relabel (menu10.c). */
bool fm_tiles_adopt(void *,TTVisible *);
void fm_tiles_unadopt(void *);
void fm_tiles_retry(void *);
/* Stock is about to rebuild the armed menu's list. page_up: a module page is open over it. True: not now, fm_tiles_apply
 * runs it once when the menu is plain again. False: let it run (no page, or nothing here to remember it by). */
bool fm_tiles_hold(void *,bool page_up);
void m8_menu_rebuild(void *),m8_menu_relabel(void);
#endif
/* The two banks of the stored tile record (tile_files.inc). 1.0.7.22: the version-4 model (with the tuner) has its own two
 * files, so the version-2 files of a 1.0.6.11 build and the version-3 files of a 1.0.7.22 build without the tuner are never
 * overwritten there, and are still there after a rollback. The version-3 files are read until the version-4 ones exist. */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#define TT_FILE_0 "/mnt/nand_data/turbo_tiles_v4_0.cfg"
#define TT_FILE_1 "/mnt/nand_data/turbo_tiles_v4_1.cfg"
#define TT_V3_FILE_0 "/mnt/nand_data/turbo_tiles_v3_0.cfg"
#define TT_V3_FILE_1 "/mnt/nand_data/turbo_tiles_v3_1.cfg"
#else
#define TT_FILE_0 "/mnt/nand_data/turbo_tiles_v2_0.cfg"
#define TT_FILE_1 "/mnt/nand_data/turbo_tiles_v2_1.cfg"
#endif
#endif
