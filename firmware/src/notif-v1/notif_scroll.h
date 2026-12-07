#ifndef NOTIF_SCROLL_H
#define NOTIF_SCROLL_H
#include <stdint.h>
/* TMG23: the knob pages the notification card's body (notif_scroll.c). LVGL thread only. */

/* The target of 'Call site notif_scroll_event', in place of the notification page's registration of its KEY callback on
   the card object: stock's call with the same arguments first (its result is returned), then, for a KEY registration
   with an object and a user, one more stream_add_event of notif_scroll_key on the same object with stock's user (the
   Notification singleton). Nothing else: no lock lookup, no allocation of ours, no free. */
void *notif_scroll_add_event(void *obj, void (*cb)(void *), uint32_t filter, void *user);

/* The added KEY callback. Exposed for the host test. */
void notif_scroll_key(void *e);
#endif
