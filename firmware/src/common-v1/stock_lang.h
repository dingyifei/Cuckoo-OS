#ifndef TIO_STOCK_LANG_H
#define TIO_STOCK_LANG_H
/* The language RayNeo set on the glasses, the one its own pages and the dashboard use. It only reads. LVGL thread only: the code is a
 * string inside RayNeo's object, which a language change rewrites there. */
#include "../global-remote-v1/lang_flag.h"
#include <stdbool.h>
#include <stddef.h>
extern void *i18n_manager(void);                  /* link.ld: I18nManager singleton, made on first call; NULL when that fails */
extern const char *i18n_current_code(void *);     /* link.ld: its current code ("zh-CN", ...), or NULL while none is set */
extern bool i18n_is_chinese(const char *);        /* link.ld: true for zh-CN, zh-HK, zh-TW */
enum {TIO_LANG_NONE=2};   /* RayNeo has set none yet; never sent */
static inline unsigned tio_stock_lang(void){
 void *m=i18n_manager();const char *code=m?i18n_current_code(m):NULL;
 if(!code||!*code)return TIO_LANG_NONE;
 return i18n_is_chinese(code)?TLG_ZH:TLG_EN;
}
#endif
