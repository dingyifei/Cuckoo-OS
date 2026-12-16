#ifndef TURBO_FOCUS_MENU_H
#define TURBO_FOCUS_MENU_H
#include "../navigation-runtime-v1/nav_view.h"
#include "../music-runtime-v1/menu_tiles.h"
#include "../menu-grid-v2/tile_config.h"
#include "nav_title.h"
#include <stddef.h>
#include "../common-v1/tio_bank.h"
/* TMG7 LensMenu (docs/design-system/screens/LensMenu.dc.html, halved): status in band T, the icon grid in band M,
 * the focused name once in band B. A 24x3 caret under the focused icon replaces the 52 px ring.
 * TMG8 adds the live tile state: a 5 px lens-mid dot at the upper right of every grid icon whose tile has live state, and the focused tile's status line in the carousel.
 * TMG8 adds the carousel (rows == FM_CAROUSEL, LensMenuCarousel.dc.html): one row of 80/48/36 px icons that slide on the
 * wheel, a status line under the focused icon, the name in band B. It reuses the same widgets: icons[0..5] are the six
 * visible slots, ranked by distance from the focus, and the grid cell storage is a union with the carousel storage. */
enum { FM_ITEMS=TIO_MENU_ITEMS, FM_CELLS=9, FM_ICON=32, FM_CARET_W=24, FM_CARET_H=3, FM_CAROUSEL=1, FM_SLOTS=6, FM_LINE_MAX=96,
 FM_STATE_DOT=5, FM_STATE_W=8, FM_STATE_H=5 };   /* grid state dot: 5 px disc in an 8x5 canvas (rows stay 8 byte wide) */
unsigned fm_icon_row(unsigned id);   /* the row of fm_icon4 that draws tile id `id` in this model */
/* Carousel canvas capacity per slot rank (side length in px, nearest to the focus first) and the byte offset of each slot in one
 * bank. Slot k is the k-th nearest item to the (fractional) focus: 80 px at the centre, at most 64 for the second, then 48, 42, 36, 36.
 * Offsets are 64 byte aligned like every other retained canvas. */
#define FM_CAR_SIDES {80,64,48,42,36,36}
#define FM_CAR_OFFSETS {0,6400,10496,12800,14592,15936}
#define FM_CAR_BANK 17280u
#if defined(TD_STOCK_10722) && TD_STOCK_10722
#include "focus_list.h"
typedef struct {
 const char *(*label)(void *menu,unsigned i);
 const void *(*source)(void *menu,unsigned i);
 void *(*image)(void *parent,unsigned flags);
 void (*set_src)(void *,const void *);
 bool (*grey)(const void *source,unsigned size,uint8_t *levels);   /* tile_picture.h; false: not stock's own kind of picture, the image cell draws it (set_src, fit) */
 bool (*fit)(void *image,const void *source,unsigned size,unsigned gain,unsigned *w,unsigned *h);
} FMGridOps;
#endif
typedef struct {
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 FMList tiles;const FMGridOps *grid;void *menu,*images[FM_CELLS];const void *sources[FM_CELLS];
 char cell_names[2][FM_CELLS][48],focus_name[2][48];
 TNWidgets api;void *root,*icons[FM_CELLS],*labels[FM_CELLS],*dots[FM_CELLS],*caret,*status,*battery,*name,*page,*line,*title_arrow,*title_text;
#else
 TTVisible tiles;TNWidgets api;void *root,*icons[FM_CELLS],*labels[FM_CELLS],*dots[FM_CELLS],*caret,*status,*battery,*name,*page,*line,*title_arrow,*title_text;
#endif
#if defined(TD_STOCK_10722) && TD_STOCK_10722
 /* No carousel here, so no cpixels. levels: stock's picture in each cell, already shrunk to levels_size (tile_picture.h), at full
  * brightness; made when the cell gets another source or the icon size changes, and dimmed into `pixels` at each draw. */
 _Alignas(64) uint8_t pixels[2][FM_CELLS][FM_ICON*FM_ICON];uint8_t levels[FM_CELLS][FM_ICON*FM_ICON],levels_size[FM_CELLS];bool grey[FM_CELLS];
#else
 union {_Alignas(64) uint8_t pixels[2][FM_CELLS][FM_ICON*FM_ICON];_Alignas(64) uint8_t cpixels[2][FM_CAR_BANK];};
#endif
 _Alignas(64) uint8_t caret_px[FM_CARET_W*FM_CARET_H];
 _Alignas(64) uint8_t state_px[FM_STATE_W*FM_STATE_H];   /* the one state dot, shared by the nine dot canvases */
 _Alignas(64) uint8_t pager[2][FM_BANK64(36*4)];   /* bank 1 starts on a 64 byte boundary (tio_bank.h) */
 char header[2][48];unsigned bank,header_bank,rows,live_mask;   /* live_mask: bit per tile id that has live state */
 int selected,caret_x,caret_y,from_x,from_y,page_offset;
 unsigned weights[FM_CELLS],from_weights[FM_CELLS];
 uint32_t started,last_draw;bool moving,page_motion;
 /* Carousel state: position in item units (8.8 fixed point, unwrapped while a move runs), route weight (0 none .. 256 route). */
 int car_p,car_from_p,car_to_p;unsigned car_w,car_from_w,car_to_w;bool route,reduce_motion,dirty;
 char line_text[2][FM_LINE_MAX];unsigned line_bank;
 /* Navigation title (band T, both layouts): the arrow canvas and the text label, banked so a rewrite never touches what is shown. */
 _Alignas(64) uint8_t title_px[2][FM_BANK64(NT_ARROW*NT_ARROW)];char title_line[2][NT_TEXT_MAX];
 unsigned title_bank,title_w;uint8_t title_icon;bool title_on;uint32_t title_at;
} FMView;
/* Every bank of every canvas buffer starts on a 64 byte boundary (the stock draw buffer rounds the pointer up to 64, see tio_bank.h). */
#define FM_ON64(member) (offsetof(FMView,member)%64==0&&sizeof(((FMView *)0)->member[0])%64==0)
_Static_assert(FM_ON64(pixels)&&sizeof(((FMView *)0)->pixels[0][0])%64==0&&FM_ON64(pager)&&FM_ON64(title_px),"FMView canvas banks must be 64 byte aligned");
#if !(defined(TD_STOCK_10722) && TD_STOCK_10722)
_Static_assert(FM_ON64(cpixels),"FMView carousel banks must be 64 byte aligned");
#endif
_Static_assert(offsetof(FMView,caret_px)%64==0&&offsetof(FMView,state_px)%64==0,"FMView canvas buffers must be 64 byte aligned");
_Static_assert(FM_CAR_BANK%64==0&&FM_BANK64(36*4)==192&&FM_BANK64(NT_ARROW*NT_ARROW)==384,"menu bank sizes");
#if defined(TD_STOCK_10722) && TD_STOCK_10722
bool fm_view_open(FMView *,const TNWidgets *,void *,bool (*)(void *,void *),void *,const FMGridOps *,void *);
#else
bool fm_view_open(FMView *,const TNWidgets *,void *,bool (*)(void *,void *),void *);
#endif
bool fm_view_update(FMView *,int,int64_t,int,uint32_t);
bool fm_view_step(FMView *,uint32_t);
bool fm_view_rows(FMView *,unsigned);                /* 1 carousel, 2 or 3 grid rows */
/* Carousel hooks. A route (navigation title in band T) shrinks the icons to 64/40/32 px and moves the row down; the status
 * line is the focused tile's live state (UTF-8, cut at a character boundary to fit, empty hides it). Both animate in
 * lens-move-ms and snap under Reduce Motion. They only record state while another layout is shown. */
bool fm_view_route(FMView *,bool,uint32_t);
bool fm_view_line(FMView *,const char *);
void fm_view_reduce_motion(FMView *,bool);
/* Navigation title hook (nav_title.h): the next turn, centred in band T, in both layouts. `on` false hides it at once; a changed arrow or text
 * is applied at most once per NT_MIN_MS (an earlier change is picked up by the next refresh), in a fixed slot. Needs an idle renderer. The route
 * flag that makes room in the carousel is fm_view_route; the grid does not move. While the title is shown the page dots are hidden (same band). */
bool fm_view_title(FMView *,const NTTitle *,uint32_t);
/* Live tile state (tile_state.h): bit per tile id with a running state. The grid shows a dot on those tiles; nothing is rewritten when the mask is unchanged. */
bool fm_view_active(FMView *,unsigned);
#if defined(TD_STOCK_10722) && TD_STOCK_10722
bool fm_view_list(FMView *,const FMList *);
void fm_view_detach(FMView *);
void fm_list_changing(void *);
#else
bool fm_view_tiles(FMView *,const TTVisible *);
#endif
void fm_view_suspend(FMView *);
bool fm_view_close(FMView *);
void fm_show(void *app);
void fm_hide(void *app);
void fm_destroy(void *app);
void fm_sync(void *app);
/* Knob stepping (menu_wheel.h): the hook accumulates the raw counts and moves one item per D (the live detent, knob_detent.h). Returns the item
 * to select, FM_STEP_NONE when this delta completes no step, or FM_STEP_NO_CONTROL when the menu has no controller (the heap block that holds the
 * remainder next to the view); the hook then leaves the delta to the stock carousel, unscaled. */
#define FM_STEP_NONE (-1)
#define FM_STEP_NO_CONTROL (-2)
int fm_wheel_step(void *app,int index,int count,int delta,uint32_t now);
#endif
