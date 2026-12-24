#ifndef TIO_MENU_LINE_H
#define TIO_MENU_LINE_H
/* The status line of the layout with one large app at a time, on stock 1.0.7.22, where stock's own list is that layout: tile_state.h's text for Music,
 * Pomodoro, Cuckoo Nav and the camera, under the app's name (docs/design-system/screens/LensMenuCarousel.dc.html).
 * An entry of stock's list is a box of 110 x 98 px at y 56 of the list's root (540 x 180): the picture, then the name at y 128. It has no second line,
 * and stock deletes and makes all boxes again when the list changes. So the line is one label of ours on the root, between the names and the
 * position bar at y 170, and not a part of an entry. No pointer to an object of stock's is kept: the root, the records and the place of the list are
 * read again each time. Our label goes with the root's children when stock clears them; its DELETE event then clears our pointer. */
#include "../navigation-runtime-v1/nav_view.h"
#include "../music-runtime-v1/menu_records.h"
#include "../common-v1/tio_ui.h"
enum {ML_Y=149,ML_NAME_Y=128,ML_BAR_Y=170,ML_MS=200};   /* ML_MS: how often the line is made anew while the list shows */
/* The module tile that the list stands on, or -1: another app, no whole list, or a list that turns. At rest stock has both the drawn place and the
 * knob's sum on the chosen entry; a count of the knob moves the sum at once and the drawn place follows. The names slide and fade in between, so
 * there is no line then. */
static inline int ml_tile(const void *menu){
 const uint8_t *app=menu;const M8Records *v=(const M8Records *)(const void *)(app+TIO_STOCK_MENU_RECORDS);
 const int n=m8_records_count(v),i=(int)*(const uint32_t *)(const void *)(app+TIO_STOCK_MENU_SELECTED);if(i<0||i>=n)return -1;
 const uint8_t *motion=app+TIO_STOCK_MENU_MOTION;
 const float drawn=*(const float *)(const void *)(motion+TIO_STOCK_MOTION_POSITION)-(float)i,sum=*(const float *)(const void *)(motion+TIO_STOCK_MOTION_ACCUMULATOR)-(float)i;
 return drawn>-.02f&&drawn<.02f&&sum>-.02f&&sum<.02f?m8_record_tile(v->begin+(size_t)i*M8_RECORD_BYTES):-1;
}
/* The label on the list's root, hidden, or NULL. */
static inline void *ml_label(const TNWidgets *w,void *root){
 void *o=w->label(w->ctx,root,TIO_FONT_MIN);if(!o)return NULL;w->visible(w->ctx,o,false);
 w->place(w->ctx,o,TIO_CORE_X0,ML_Y,TIO_CORE_W,TIO_LINE(TIO_FONT_MIN));if(w->clip_text)w->clip_text(w->ctx,o);if(w->color)w->color(w->ctx,o,TIO_LENS_HIGH);
 return o;
}
#endif
