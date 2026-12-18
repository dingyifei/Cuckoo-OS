#ifndef NOTIF_GEOM_H
#define NOTIF_GEOM_H
#include <stdint.h>
/* TMG23: the notification card's geometry (notif_geom.c): square corners, a 1 px border, padding 4, a 532 px card,
   title and body without the 32 px indent, and the card 6 px higher on the lens. LVGL thread only. */

/* Whether the card on this page takes the geometry: the top card (the page's item copy has +0x60 != 0 and +0x61 == 1;
   1.0.7.22's align step also puts a kind-4 item, +0x61 == 4, at TOP_MID, and it never takes the geometry),
   with its panel, container and card made, laid out by stock at 524 px (or already at 532 by notif_card_geometry), the
   container shown (not the smartflight widget's card) and at least one text label shown. 0 for a NULL page. */
int notif_geom_applies(const uint8_t *page);

/* The target of 'Call site notif_geometry' (notif_geom_thunk.S), in place of the align step's layout pass on the card:
   the stock call with the same card first; then nothing more unless G (notif_card_on) is true and the card's labels
   carry the card font (notif_card_font_on); then, when notif_geom_applies(page), the card, panel, container, labels and
   reply bar set to the geometry from what the layout wrote, a shown body's text line space set to 0 (pitch 18), and the
   app name at lens-mid and the icon at opa 0x77 (stepped intensity); otherwise only the panel's radius set back to
   stock's 12, the body's line space back to stock's 6, the app name back to lens-full and the icon back to opa 255 (the
   four styles the layout does not write again). So with G false, or before the labels carry the card font, not even the
   app name's colour or the icon's opa is written: they keep stock's lens-full and 255. The one exception (TMG24 F2): G
   false on a card object that took the geometry earlier this boot (a card font exists and the icon holds opa 0x77)
   gets those four styles back to stock's. Running it again, with or
   without a layout pass in between, gives the same objects. */
void notif_card_geometry(void *card, uint8_t *page);

/* The y offset for 'Call site notif_lift' (notif_geom_thunk.S), the align step's lv_obj_align(card, TOP_MID, 0, 8):
   NOTIF_GEOM_LIFT_Y when G is true, the card's labels carry the card font and notif_geom_applies(page), else stock_y. */
int32_t notif_card_lift_y(const uint8_t *page, int32_t stock_y);

/* The two thunks (Arm code, not callable from C): the geometry thunk passes the align step's page (its r4) to
   notif_card_geometry; the lift thunk replaces r3 (y) by notif_card_lift_y(page, r3) and makes the stock call. */
void notif_card_geometry_thunk(void *card);
void notif_card_lift_thunk(void *card, uint32_t align, int32_t x, int32_t y);

#define NOTIF_GEOM_W 532          /* card and panel width (stock 524) */
#define NOTIF_GEOM_BORDER 1       /* stock's panel border width, kept */
#define NOTIF_GEOM_PAD 4          /* panel padding on all four sides (stock 10) */
#define NOTIF_GEOM_CONTENT_W (NOTIF_GEOM_W - 2 * NOTIF_GEOM_BORDER - 2 * NOTIF_GEOM_PAD)   /* 522 */
#define NOTIF_GEOM_LABEL_X 32     /* stock's text x beside the 24 px icon */
#define NOTIF_GEOM_TEXT_W (NOTIF_GEOM_CONTENT_W - NOTIF_GEOM_LABEL_X)                     /* 490 */
#define NOTIF_GEOM_LIFT_Y 2       /* the card's top offset in the page root (stock 8) */
#define NOTIF_GEOM_STOCK_W 524    /* the layout's W for every card but smartflight's (472) */
#define NOTIF_GEOM_BODY_LINE_SPACE 0    /* the body's text line space: pitch 18 = the 18 px line + 0 (owner, 2026-12-06) */
#define NOTIF_GEOM_STOCK_LINE_SPACE 6   /* the body's text line space the card build sets, once */
/* Stepped intensity (owner, 2026-12-06: "dim app name and bell only"): on a geometry card the app name label draws at
   lens-mid and the 24 px icon (the bell, or the item's category icon) at opa 0x77, which is lens-mid on full-intensity
   art; the title, subtitle and body keep stock's lens-full. Lens-mid is common-v1/tio_ui.h's TIO_LENS_MID, whose rule
   says 18 px or larger; the 16 px card's app name is the owner's exception. A card that keeps stock gets stock's values
   back: lens-full (the label style function's colour) and opa 255 (the default; no stock code sets the icon's opa). */
#define NOTIF_GEOM_APP_COLOR 0x007700u    /* lens-mid (TIO_LENS_MID) */
#define NOTIF_GEOM_ICON_OPA 0x77u         /* lens-mid on full-intensity art */
#define NOTIF_GEOM_STOCK_COLOR 0x00ff00u  /* lens-full (TIO_LENS_FULL): all four labels, from the label style function */
#define NOTIF_GEOM_STOCK_OPA 0xffu        /* LV_OPA_COVER */
#endif
