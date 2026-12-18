#ifndef NOTIF_PAGE_H
#define NOTIF_PAGE_H
/* The stock Notification page's card objects that the card code reads (notif_card.c, notif_geom.c): the page build makes
   the panel, the card build makes the content container, the icon and the title, subtitle, divider, app name and body
   labels, the reply bar build makes the reply bar, and the card layout reads them back. Each offset is a stock_layout.h
   value with two static witnesses on the stock AP (tests/stock_layout_witnesses.json: the store that keeps the object
   and the card layout's read). The fields before them (+0x8 root, +0xc shown, +0x10 service, +0x48 card object,
   +0x60/+0x61 the item copy's +4/+5, +0x10c reply) are stock_layout.h values too.

   1.0.7.22 (the card re-read, static only, nothing run): the page grew from 0x3a0 to 0x5dc bytes (getInstance's
   allocation) and every field here moved by +0xb4 from 1.0.6.11. The card code is not only relocated: the card build
   makes the four labels with lv_label_create directly (1.0.6.11's helper also set bit 7 of each label's byte +0x64,
   the text mode that 1.0.7.22's text engine always takes), the card layout's body measure passes flag 0 where
   1.0.6.11 passed 4, and the page build adds the kind-4 widget (page +0x390) on the panel. The align step puts a
   kind-1 or a kind-4 item at TOP_MID (+0x61 == 1 or 4); the card features test +0x61 == 1, so a kind-4 card takes
   neither the card font, the geometry nor the lift, though the geometry's restore still writes four styles at its
   align step (notif_geom.c). */
#include "stock_layout.h"

#define NOTIF_PAGE_PANEL TIO_STOCK_NOTIF_CARD_PANEL
#define NOTIF_PAGE_CONTAINER TIO_STOCK_NOTIF_CARD_CONTENT
#define NOTIF_PAGE_ICON TIO_STOCK_NOTIF_CARD_ICON
#define NOTIF_PAGE_TITLE TIO_STOCK_NOTIF_CARD_TITLE
#define NOTIF_PAGE_SUBTITLE TIO_STOCK_NOTIF_CARD_SUBTITLE
#define NOTIF_PAGE_DIVIDER TIO_STOCK_NOTIF_CARD_DIVIDER
#define NOTIF_PAGE_APPNAME TIO_STOCK_NOTIF_CARD_APPNAME
#define NOTIF_PAGE_BODY TIO_STOCK_NOTIF_CARD_BODY
#define NOTIF_PAGE_REPLY TIO_STOCK_NOTIF_CARD_REPLY_BAR

/* the nine objects are nine consecutive page words, from the panel to the reply bar */
_Static_assert(NOTIF_PAGE_REPLY - NOTIF_PAGE_PANEL == 0x20u, "the card objects are nine consecutive words");
#endif
