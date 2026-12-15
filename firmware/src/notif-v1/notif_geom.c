/* TMG23: the notification card's geometry (decomp dirty/emu/tmg23-notif geometry/GEOMETRY.md, geometry.json
   'best-combined', geometry/render/GEOREND.md, geometry/h3/H3.md; build lane u16/build/BUILD16.md).

   The owner chose (2026-12-06): square corners, the 1 px border kept, padding 4 on all four sides, a 532 px card, title
   and body without the 32 px indent (they start under the 24 px icon; the app name stays beside it), the card 6 px
   higher. At 16 px the title and body get 522 px instead of 472, the full card is 168 px tall instead of 178, and the
   dismiss pill drops below the card (its own rule: below when the card's bottom + 8 + the pill fits the page root),
   so it no longer covers the last body line.

   Two stock calls in the card's align step (r4 = the page there) are retargeted; addresses and the census of callers
   are in BUILD16.md (decomp dirty/emu/tmg23-notif/u16/build) and tests/notif_geom_image_test.py:
   - 'Call site notif_geometry', the step's layout pass on the card. notif_card_geometry makes that call, then sets the
     geometry from what stock's card layout wrote on its last pass. The align step runs at the end of every layout
     pass, after the card build, at the end of show_item, in both show paths and two more; it is never called from
     inside a layout pass, and every stock caller that reads the card's coordinates after it runs a layout pass first
     (the layout's trace, both show paths, the hide path, and the dismiss pill's anchor maths).
   - 'Call site notif_lift', the step's lv_obj_align(card, TOP_MID, 0, 8), reached when the page's item copy has
     +0x61 == 1 or, on 1.0.7.22, 4 (the kind-4 card). The thunk passes y 2 instead of 8 when the geometry applies,
     which needs +0x61 == 1 (notif_card_lift_y tests it again), so a kind-4 card keeps y 8; the slide-in reads the
     aligned y and starts from minus the card's height, so it follows.

   What the layout writes on every pass and this code reads back (GEOMETRY.md 1.2 to 1.4, read on the layout's bytes,
   which tests/notif_geom_image_test.py pins): the content bottom as the container's height; each label shown or hidden
   (hidden first, then shown when it has text); the reply bar shown or hidden, at its width; the panel at width W (524,
   or 472 for smartflight). From these alone, with the constants below:
     panel   radius 0, padding 4, size (532, bottom + 2 * (border + padding)), x = (card width - 532) / 2
     card    size (max(532, reply bar width), panel height + 34 when the reply bar is shown), as stock adds 34
     container  size (522, bottom): the content box, at (0, 0) as the layout put it
     app name or subtitle alone  width 490 at x 32 (beside the icon); both (split by the divider): stock's widths, which
             end inside 504 < 522
     title   with a header row above it: x 0, width 522; else (it shares the icon's row): x 32, width 490
     body    with anything above it: x 0, width 522; else x 32, width 490
     reply bar  x = (card width - its width) / 2, y = panel height + 8
   No label's y or height changes, and the body box is stock's (n lines measured at 472 px, n * 26 + (n - 1) * 6 tall).

   Pitch 18 (decomp dirty/emu/tmg23-notif morelines/MORELINES.md; the owner chose it on 2026-12-06): a shown body also
   gets text line space 0 instead of the 6 the card build gave it. The body is a DOT label with a fixed height, so LVGL
   draws as many lines as fit in stock's box at the label's own pitch, the font's 18 px line + the line space: a full
   card's 90 px box holds 5 lines at pitch 18 instead of 4 at 24, with the card's size unchanged. The style change makes
   the label redo its text and dots on its own. Stock's own measure passes a constant 6 to the text size function and
   never reads the style back, so the layout's box and line count are the same with either line space.

   Stepped intensity (decomp dirty/emu/tmg23-notif design-tweaks/COST.md T1; the owner chose "dim app name and bell
   only" on 2026-12-06): the app name label (TIO_STOCK_NOTIF_CARD_APPNAME) gets text colour lens-mid 0x007700 and the 24
   px icon (TIO_STOCK_NOTIF_CARD_ICON, an
   image: the bell, or the item's category icon; text colour does not reach it) gets opa 0x77, on every geometry pass,
   shown or hidden, so the two follow this pass's decision alone. The title, subtitle and body are not written: they keep
   stock's lens-full 0x00ff00. The display keeps the upper nibble of green, so the steps are 7 and 15 of 16 (the emulator
   shows grey 119 and 255). Stock gives all four labels lens-full once, in the label style function the card build calls
   (tests/notif_geom_image_test.py pins it), and nothing in the card code or the kind-4 widget's code writes their
   colour or the icon's opa after that (the census is in that test, which pins it).

   Nothing written here is read here, so running the geometry twice with no layout pass in between, or with one in
   between, gives the same objects (idempotent). Every geometry value written is written again by the next layout pass
   (for shown labels and a shown reply bar, the only ones touched for geometry) except four styles: the radius, which
   the page build gives the panel when it makes it (12; on 1.0.7.22 the kind-4 widget also writes it, below); the
   body's text line space, which only the card build sets (6; the label
   style function before it sets 0 on all four labels, and no other stock code sets it on the body); the app name's text
   colour, which only the label style function sets (lens-full); and the icon's opa, which no stock code sets (255, the
   default). A card that does not take the geometry gets all four back here, so it is drawn exactly as stock draws it,
   and the page's labels, which stock builds once and reuses for every item, never keep lens-mid into a stock card.

   The kind-4 widget (1.0.7.22; the card re-read NOTIF-CARD-10722-REREAD.md, R2-9; tests/notif_geom_image_test.py pins
   its writers): on the first kind-4 show of a run it saves the panel's radius and sets 12, and at the head of the next
   show_item of another kind, before the fill and this code, it writes the saved radius back. After a geometry card
   (radius 0) a kind-4 card saves 0; the restore below, at that kind-4 card's align step, sets 12 and the icon's opa
   back to 255, so took_geometry no longer holds. If G then turns false (or turned false before the kind-4 card), the
   next card of another kind gets the saved 0 back and this code writes nothing: square corners from then on, a
   cosmetic defect that needs a G true-to-false change and a kind-4 card in one boot. With G true throughout it does not
   occur. A fix waits for an emulator observation of that sequence.

   When it applies (notif_geom_applies): the top card only (the page's item copy, written by the show handler on every
   path to show_item, has +0x60 != 0 and +0x61 == 1: the test the language callback makes before it re-runs the layout;
   the align step puts kind 1 and, on 1.0.7.22, kind 4 at TOP_MID); so suggestion items (+0x61 == 2, show_item's
   suggestion predicate), kind-4 cards and any other centred card keep stock. Then the panel must be 524 (stock layout) or 532 (this code) wide, which leaves
   out smartflight (472) and anything unknown; the container must be shown (the smartflight widget hides it); and at
   least one text label must be shown (the empty card keeps stock). Each pointer is checked before use. The thunks run
   on the LVGL thread inside stock's own calls; nothing is allocated and nothing is kept.

   The guard (decomp dirty/emu/tmg23-notif/paging CARD-GUARD.md; tmg23n(9)): both entries read G (notif_card_on, the board
   guard's per-boot decision) after their stock call and their loads, and before any other call. G false writes nothing:
   notif_card_geometry returns after the stock layout pass (not even the restore below runs: it would rewrite values
   stock already holds), and notif_card_lift_y gives stock's y, so the align step is TMG22's. One exception (TMG24 F2):
   when G turns false later in a boot (the guard walk's 512-timer cap) on a card object that took the geometry earlier
   in that boot (took_geometry: a card font exists and the icon holds opa 0x77), the restore below runs, so the four
   styles the layout never rewrites go back to stock's with the font S2t puts back; a boot whose G is false throughout
   has no card font, so there it writes nothing. With G true the geometry and
   the lift apply only when this card's labels already carry the card font (notif_card_font_on), which only the card
   layout's pass sets (notif_card.c); otherwise again nothing is written and the y is stock's. So the first layout pass
   after the guard's decision moves the font, the geometry, pitch 18 and the lift together, and an align step after the
   decision on an item laid out before it (onShow's re-show) keeps the whole card stock. The restore path below then
   runs only on a G-true pass whose labels carry the card font, as before for a reused card object.
   The stepped intensity above (tmg23n(6b)) sits behind the same two returns: with G false, or before this card's labels
   carry the card font, neither the app name's colour nor the icon's opa is written, so a tripped, off or pre-decision
   boot keeps stock's lens-full and opa 255 (the manager's ruling: guard off = stock colours). Writing the icon's opa
   there would also add a local style property, and so an allocation, that TMG22 never makes (stock gives the icon
   none). */
#include "notif-v1/notif_geom.h"
#include "notif-v1/notif_stock.h"
#include "notif-v1/notif_card.h"
#include "notif-v1/notif_page.h"
#include "common-v1/tio_ui.h"

_Static_assert(NOTIF_GEOM_APP_COLOR == TIO_LENS_MID && NOTIF_GEOM_STOCK_COLOR == TIO_LENS_FULL,
               "the card's two steps are the design system's lens-mid and lens-full");

enum {
  PAGE_CARD = TIO_STOCK_NOTIF_CARD_OBJ,         /* the card object (the align step's r0) */
  PAGE_ITEM_ON = TIO_STOCK_NOTIF_CARD_VALID,    /* the current item copy's +4 (non-zero for a card shown) */
  PAGE_ITEM_MODE = TIO_STOCK_NOTIF_CARD_KIND,   /* its +5: 1 = the top card (TOP_MID), 2 = a suggestion item (1.0.7.22: 4 is
                                                   also TOP_MID; only 1 takes the geometry) */
  PAGE_PANEL = NOTIF_PAGE_PANEL,   /* the card objects: stock_layout.h's offsets, through notif_page.h */
  PAGE_CONTAINER = NOTIF_PAGE_CONTAINER,
  PAGE_ICON = NOTIF_PAGE_ICON,     /* the 24 px icon, an image (the card build's lv_image_create on the panel) */
  PAGE_TITLE = NOTIF_PAGE_TITLE,
  PAGE_SUBTITLE = NOTIF_PAGE_SUBTITLE,
  PAGE_DIVIDER = NOTIF_PAGE_DIVIDER,
  PAGE_APPNAME = NOTIF_PAGE_APPNAME,
  PAGE_BODY = NOTIF_PAGE_BODY,
  PAGE_REPLY = NOTIF_PAGE_REPLY,
};
#define REPLY_GAP 8               /* reply bar y = panel height + 8, as the layout puts it */
#define REPLY_EXTRA 34            /* the card grows by 34 with a reply bar, as in the layout */
#define SEL_MAIN 0u               /* main part, default state */
#define STOCK_RADIUS 12           /* the panel radius the page build gives the panel (1.0.7.22: the kind-4 widget too) */
#define PART_MAIN 0u              /* the part stock's style getter is asked for (notif_card.c) */
#define STYLE_OPA 0x5fu           /* the opa style property: the value lv_obj_set_style_opa (menu_opa) passes */

/* a pointer field of the stock page: a 32-bit word (the glasses' pointers; the fields are 4 bytes apart) */
static void *field(const uint8_t *page, uint32_t off)
{
  return (void *)(uintptr_t)*(const uint32_t *)(const void *)(page + off);
}
static int shown(void *obj) { return obj && !native_has_flag(obj, TIO_STOCK_OBJ_FLAG_HIDDEN); }

/* the stepped intensity: on a geometry card (on != 0) the app name at lens-mid and the icon at opa 0x77; otherwise
   stock's lens-full and opa 255 back. Written shown or hidden, so they follow this pass's decision alone. */
static void intensity(const uint8_t *page, int on)
{
  void *app = field(page, PAGE_APPNAME), *icon = field(page, PAGE_ICON);
  if (app) native_text_color(app, on ? NOTIF_GEOM_APP_COLOR : NOTIF_GEOM_STOCK_COLOR, SEL_MAIN);
  if (icon) menu_opa(icon, (uint8_t)(on ? NOTIF_GEOM_ICON_OPA : NOTIF_GEOM_STOCK_OPA), SEL_MAIN);
}

/* TMG24 F2 (decomp dirty/emu/tmg23-board review/card slice3.md F2): G went from true to false within this boot (the guard's
   walk of at most 512 timers), and this card object took the geometry on an earlier G-true pass. Its icon then holds opa
   0x77, which only intensity() writes on a geometry card (nothing in stock's card code writes the icon's opa; the census
   is in tests/notif_geom_image_test.py) and which no G-true pass leaves on a card that keeps stock. Read only. A card font
   exists only after a G-true pass this boot (notif_card.c notif_card_font_made), so on a boot whose G is false throughout
   (tripped, off, before the decision) this is one slot lookup, as S2t's G-false branch makes, and no getter call: nothing is written. */
static int took_geometry(const uint8_t *page)
{
  if (!notif_card_font_made()) return 0;     /* no G-true pass this boot */
  void *icon = field(page, PAGE_ICON);
  if (!icon) return 0;                       /* the getter asserts on NULL */
  return (uint32_t)(uintptr_t)tio_lv_obj_get_style_prop(icon, PART_MAIN, STYLE_OPA) == NOTIF_GEOM_ICON_OPA;
}

int notif_geom_applies(const uint8_t *page)
{
  if (!page || !page[PAGE_ITEM_ON] || page[PAGE_ITEM_MODE] != 1) return 0;
  void *card = field(page, PAGE_CARD), *panel = field(page, PAGE_PANEL), *box = field(page, PAGE_CONTAINER);
  if (!card || !panel || !box) return 0;
  int32_t w = tio_lv_obj_get_width(panel);
  if (w != NOTIF_GEOM_STOCK_W && w != NOTIF_GEOM_W) return 0;
  if (native_has_flag(box, TIO_STOCK_OBJ_FLAG_HIDDEN)) return 0;
  return shown(field(page, PAGE_APPNAME)) || shown(field(page, PAGE_SUBTITLE)) || shown(field(page, PAGE_TITLE)) ||
         shown(field(page, PAGE_BODY));
}

void notif_card_geometry(void *card, uint8_t *page)
{
  tio_lv_obj_update_layout(card);   /* the stock call, as the align step made it */
  if (!card || !page || field(page, PAGE_CARD) != card) return;
  int on = 0;
  if (!notif_card_on()) {                    /* G false: nothing written, stock's values stand, unless this card object */
    if (!took_geometry(page)) return;        /* took the geometry earlier this boot (TMG24 F2): then the restore below */
  } else {
    if (!notif_card_font_on(page)) return;   /* the labels are not on the card font yet: stock's look until the layout
                                                pass that sets the font, which moves the font and the look together */
    on = notif_geom_applies(page);
  }
  void *panel = field(page, PAGE_PANEL), *box = field(page, PAGE_CONTAINER), *reply = field(page, PAGE_REPLY);
  intensity(page, on);   /* a colour and an opa: no coordinate or flag read below changes */
  if (!on) {
    /* stock: the radius, the body's line space, the app name's colour and the icon's opa are the four styles the
       layout does not write again, so a card that keeps stock after one that took the geometry gets back the radius
       the page build gave the panel and the line space the card build gave the body here, and stock's
       colour and opa from intensity() above */
    if (panel) tio_lv_obj_set_style_radius(panel, STOCK_RADIUS, SEL_MAIN);
    void *stock_body = field(page, PAGE_BODY);
    if (stock_body) tio_lv_obj_set_style_text_line_space(stock_body, NOTIF_GEOM_STOCK_LINE_SPACE, SEL_MAIN);
    return;
  }
  void *app = field(page, PAGE_APPNAME), *sub = field(page, PAGE_SUBTITLE), *title = field(page, PAGE_TITLE);
  void *body = field(page, PAGE_BODY);
  /* read everything first: the layout's values, as of the layout pass just made */
  int app_on = shown(app), sub_on = shown(sub), split = app_on && sub_on && shown(field(page, PAGE_DIVIDER));
  int header = app_on || sub_on, title_on = shown(title), body_on = shown(body), reply_on = shown(reply);
  int32_t bottom = tio_lv_obj_get_height(box);
  int32_t reply_w = reply_on ? tio_lv_obj_get_width(reply) : 0;
  int32_t app_h = app_on ? tio_lv_obj_get_height(app) : 0, sub_h = sub_on ? tio_lv_obj_get_height(sub) : 0;
  int32_t title_h = title_on ? tio_lv_obj_get_height(title) : 0, body_h = body_on ? tio_lv_obj_get_height(body) : 0;
  int32_t panel_h = bottom + 2 * (NOTIF_GEOM_BORDER + NOTIF_GEOM_PAD);
  int32_t card_w = reply_w > NOTIF_GEOM_W ? reply_w : NOTIF_GEOM_W;
  int32_t card_h = panel_h + (reply_on ? REPLY_EXTRA : 0);
  /* then write */
  tio_lv_obj_set_style_radius(panel, 0, SEL_MAIN);
  tio_lv_obj_set_style_pad_left(panel, NOTIF_GEOM_PAD, SEL_MAIN);
  tio_lv_obj_set_style_pad_right(panel, NOTIF_GEOM_PAD, SEL_MAIN);
  tio_lv_obj_set_style_pad_top(panel, NOTIF_GEOM_PAD, SEL_MAIN);
  tio_lv_obj_set_style_pad_bottom(panel, NOTIF_GEOM_PAD, SEL_MAIN);
  tio_lv_obj_set_size(panel, NOTIF_GEOM_W, panel_h);
  tio_lv_obj_set_x(panel, (card_w - NOTIF_GEOM_W) / 2);
  tio_lv_obj_set_size(card, card_w, card_h);
  tio_lv_obj_set_size(box, NOTIF_GEOM_CONTENT_W, bottom);
  if (!split) {
    if (app_on) tio_lv_obj_set_size(app, NOTIF_GEOM_TEXT_W, app_h);
    else if (sub_on) tio_lv_obj_set_size(sub, NOTIF_GEOM_TEXT_W, sub_h);
  }
  if (title_on) {
    tio_lv_obj_set_x(title, header ? 0 : NOTIF_GEOM_LABEL_X);
    tio_lv_obj_set_size(title, header ? NOTIF_GEOM_CONTENT_W : NOTIF_GEOM_TEXT_W, title_h);
  }
  if (body_on) {
    int below = header || title_on;
    tio_lv_obj_set_x(body, below ? 0 : NOTIF_GEOM_LABEL_X);
    tio_lv_obj_set_size(body, below ? NOTIF_GEOM_CONTENT_W : NOTIF_GEOM_TEXT_W, body_h);
    tio_lv_obj_set_style_text_line_space(body, NOTIF_GEOM_BODY_LINE_SPACE, SEL_MAIN);   /* pitch 18 */
  }
  if (reply_on) {
    tio_lv_obj_set_x(reply, (card_w - reply_w) / 2);
    tio_lv_obj_set_y(reply, panel_h + REPLY_GAP);
  }
}

int32_t notif_card_lift_y(const uint8_t *page, int32_t stock_y)
{
  if (!page || !page[PAGE_ITEM_ON] || page[PAGE_ITEM_MODE] != 1) return stock_y;   /* the loads (notif_geom_applies' own) */
  if (!notif_card_on()) return stock_y;                                             /* G false: stock's (2, 0, 8) */
  if (!notif_card_font_on(page)) return stock_y;                                    /* not on the card font yet */
  return notif_geom_applies(page) ? NOTIF_GEOM_LIFT_Y : stock_y;
}
