/* Host compiles of the pages under a notification card, force-included after firmware_profile.h: the card page's root is a
 * 4-byte pointer on the target, right before the shown byte; a host pointer needs 8, so it moves to a free place. The other
 * offsets stay stock's. */
#include "stock_layout.h"
#undef TIO_STOCK_NOTIF_CARD_ROOT
#define TIO_STOCK_NOTIF_CARD_ROOT 0x20u
