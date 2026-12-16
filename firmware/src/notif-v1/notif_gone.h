#ifndef NOTIF_GONE_H
#define NOTIF_GONE_H
/* A notification card that still waits its turn is skipped when its notification is already gone from the phone (opened or
 * cleared there). A card already on the lens is not touched. Every doubt is stock's answer: the card shows.
 *
 * Two calls in stock code come here (build-inputs.json 'Call site ancs_removed' and 'notif_waiting'). The first notes the
 * number (UID) and the time of each removal the phone announces. The second asks stock whether the first waiting card may
 * show; when the card's notification was removed after the card came, the answer is no, and stock itself logs the card, counts
 * it as not shown, drops it and goes to the next. Stock's other call of the same question, for a card that arrives while the
 * display is free, stays stock's: such a card has just come, or is a text held while message reply is on, which shows as in
 * stock. No allocation, no message, no GATT call. */
#include <stdbool.h>
#include <stdint.h>
#define NOTIF_GONE_SLOTS 32u
typedef struct { uint32_t uid, tick; } NotifGoneSlot;   /* tick 0 = empty */
/* Zeroed at boot (it lives in lock-v1/lock_native.c LockCtl). Written by the Bluetooth client thread (link_down also once by
 * the LVGL thread, when the hooks go in), read by the notification service's thread. */
typedef struct {
  uint32_t link_down;   /* tick from which the phone's numbers hold: the last disconnect of the notification link, the last
                           subscribe or unsubscribe of stock's on it, or since when both are seen (media-v1's hooks);
                           0 = they are not seen, and every card shows */
  uint32_t next;
  NotifGoneSlot slot[NOTIF_GONE_SLOTS];
} NotifGone;
void notif_gone_cancel(uint32_t uid);                        /* for stock_ancs_cancel, at the Removed event's call */
bool notif_gone_may_show(void *service, const void *item);   /* for stock_notif_may_show, for the first waiting card */
void notif_gone_link_down(void);                             /* the numbers are new from now on: see link_down (media-v1) */
void notif_gone_link_unseen(void);                           /* they are no longer seen (media-v1/media_ams.c settle) */
NotifGone *lock_notif_gone_any(void);                        /* lock-v1/lock_native.c; NULL = everything as in stock */
#endif
