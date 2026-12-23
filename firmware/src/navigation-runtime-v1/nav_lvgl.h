#ifndef TURBO_NAV_LVGL_H
#define TURBO_NAV_LVGL_H
#include "nav_view.h"
TNWidgets tn_lvgl_widgets(void);
/* Gives a label of these widgets the font for this text, as row_static does with the same width, and leaves its text alone: for a page that has
 * the label copy its text. */
void tn_lvgl_font(void *label,const char *text,unsigned width);
typedef struct {uint32_t token;} TNNativePower;
/* owns_page must be checked against native launcher/page manager, not merely
 * a stale pointer. When another page takes focus, release only; never force off. */
bool tn_native_power(TNNativePower *,enum TNPower,bool owns_page);
#endif
