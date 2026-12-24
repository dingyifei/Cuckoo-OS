#ifndef TIO_DUMP_STOCK_H
#define TIO_DUMP_STOCK_H
/* Everything of stock the flash dump and the screenshot call or read: the complete list (tests/dump_readonly_test.py holds the same one). Addresses
 * are in link.ld with their rows in build-inputs.json newOnly. Static evidence only:
 * read from the stock code. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
/* ---- flash, reads only ---- */
#define NAND_ID 2u
#define NAND_CORRECTED 0x11
#define NOR_WINDOW 0x30000000u   /* the uncached view stock's NOR copy takes addresses in */
/* The MTD node of a path: 0 and a counted inode, else a negative errno. */
extern int stock_find_mtd(const char *path,void **node);
extern void stock_inode_release(void *node);
/* The NAND device's lock: its mutex and the clock vote stock's block read holds around a page. Thread context only. */
extern void stock_nand_lock(void *dev),stock_nand_unlock(void *dev);
extern unsigned stock_nand_map(unsigned logical);   /* the physical block of a logical one, 0xffff for none; a table read */
/* One page into `out` (by DMA: aligned to 32): 0, NAND_CORRECTED, or an error. ECC-corrected data. */
extern int stock_nand_read(unsigned id,unsigned block,unsigned page,unsigned column,void *out,unsigned bytes);
extern int stock_nand_bad(unsigned id,unsigned block);   /* nonzero: marked bad (a read of its spare bytes) */
extern int stock_nand_geometry(unsigned id,uint32_t *total,uint32_t *block,uint32_t *page,uint32_t *spare,uint32_t *die);
extern int stock_nor_read(uint32_t address,void *out,size_t bytes);   /* a memcpy under stock's NOR semaphore; 0 */
/* ---- folders and sizes ---- */
#define STAT_WORDS 40u   /* more than stock's struct stat */
extern void *stock_opendir(const char *),*stock_readdir(void *);
extern int stock_closedir(void *),stock_stat(const char *,void *),tap_fs_statfs(const char *,void *);
/* ---- rnlink and its file sender ---- */
#define FILE_BUSINESS 0x11u
enum {FILE_INFO_ACK=2,FILE_CHUNK_REQ=3,FILE_RECV_STATE=5};   /* the message kinds a file's receiver sends */
extern void stock_ft_select(void *message);     /* the sender's entry; our hook stands at its one call */
extern void stock_ft_interval(unsigned units);  /* asks the phone for a connection interval, when only GATT is up */
extern const uint8_t stock_ft_asked_ldr[],stock_ft_state_ldr[];   /* data, never called: two LDR (literal) instructions */
extern void *stock_rnl_alloc(size_t);
extern void stock_rnl_free(void *);
extern int stock_ctl_post(void (*)(uint8_t,void *),uint8_t,void *,int,uint8_t);   /* media-v1/media_stock.h */
extern int tdp_rnlink_send(unsigned,const uint8_t *,unsigned,void *);
/* ---- the display, read only: eight 16-bit LDR (literal) instructions in stock's display code, data and never called. Their
 * words are the scan buffers (both eyes, left, right) and stock's own state (stock_layout.h TIO_STOCK_LCD_*). No display
 * routine of stock is bound. tests/shot_stock_test.py holds the eight words. ---- */
extern const uint8_t stock_lcd_main_ldr[],stock_lcd_left_ldr[],stock_lcd_right_ldr[];
extern const uint8_t stock_lcd_state_ldr[];      /* selector, eye-buffer flag, shifts, the panel's row */
extern const uint8_t stock_lcd_frames_ldr[];     /* the frames handed over: how many wait, two slots of them, a redraw owed */
extern const uint8_t stock_lcd_busy_ldr[];       /* a word, not 0 while the controller sends */
extern const uint8_t stock_lcd_compose_ldr[];    /* a word, the fast clock at the start of the last compose */
extern const uint8_t stock_lcd_panel_ldr[];      /* the panels' state */
/* ---- already bound by other parts of the module ---- */
#define GAUGE_TEMP 0x1bu
extern void *nav_monitors(void),*nav_link(void *),*fm_system(void *),*fm_battery_monitor(void *);
extern int fm_battery_level(void *),nav_connection(unsigned);
extern unsigned tgr_ota_status(void *);
extern bool nav_bonded(void *);
extern void *stream_memalign(size_t,size_t),stream_free(void *);
extern uint32_t stream_tick(void),tap_random(void);
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
/* lock-v1/lock_native.c */
extern bool lock_native_open(void);
extern void **lock_dump_slot(void);
extern void *lock_dump_any(void);
extern bool lock_cover_up(void),lock_cover_gone(void);
extern void **lock_shell_slot(void);
/* The 16-bit LDR (literal) at ins (01001 Rt imm8): the word it loads when that is an AP RAM address, else NULL. The row's
 * byte pin already fixes the instruction (the rule of media-v1/media_stock.c, for byte addresses). */
static inline void *dump_literal(const uint8_t *ins_thumb){
 uintptr_t pc=(uintptr_t)ins_thumb&~(uintptr_t)1;uint16_t ins=*(const volatile uint16_t *)pc;
 if((ins&0xf800u)!=0x4800u)return NULL;
 uintptr_t at=((pc+4)&~(uintptr_t)3)+(uintptr_t)(ins&0xffu)*4;uint32_t v=*(const volatile uint32_t *)at;
 return v>>24>=0x18u&&v>>24<=0x1fu?(void *)(uintptr_t)v:NULL;
}
/* The word that a 16-bit LDR (literal) loads, by dump_literal's rule, up to the RAM above it, where the scan
 * buffers are. For the display's rows: what it returns is only read. */
static __attribute__((noinline)) const uint8_t *screen_literal(const uint8_t *ins_thumb){
 uintptr_t pc=(uintptr_t)ins_thumb&~(uintptr_t)1;uint16_t ins=*(const volatile uint16_t *)pc;
 if((ins&0xf800u)!=0x4800u)return NULL;
 uintptr_t at=((pc+4)&~(uintptr_t)3)+(uintptr_t)(ins&0xffu)*4;uint32_t v=*(const volatile uint32_t *)at;
 return v>>24>=0x18u&&v>>24<=0x20u?(const uint8_t *)(uintptr_t)v:NULL;
}
#endif
