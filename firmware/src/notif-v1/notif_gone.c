/* notif_gone.h says what this is for. Stock's two functions below are the ones the two calls went to. */
#include <string.h>
#include "stock_layout.h"
#include "notif-v1/notif_gone.h"
extern uint32_t stream_tick(void);
extern void stock_ancs_cancel(uint32_t uid);
extern bool stock_notif_may_show(void *service, const void *item);
extern bool stock_notif_is_text(const void *notification);
enum { KIND_NOTIFICATION = 1 };

/* The item's UID when it is one of the phone's numbers. A string that is not in the short form (more than 10 characters) is
 * no such number. */
static bool item_uid(const uint8_t *item, uint32_t *uid) {
  const uint8_t *s = item + TIO_STOCK_NOTIF_ITEM_UID;
  uint32_t n = s[0] >> 1, v = 0;
  if ((s[0] & 1u) || !n || n > TIO_STOCK_STRING_SHORT_MAX) return false;
  for (uint32_t i = 1; i <= n; i++) {
    uint32_t d = (uint32_t)s[i] - '0';
    if (d > 9u || v > (UINT32_MAX - d) / 10u) return false;
    v = v * 10u + d;
  }
  *uid = v;
  return true;
}
/* Was this card's notification removed after the card came? The phone gives its numbers anew for every connection, so a
 * removal before the card says nothing about it, and a removal after the last disconnect nothing about a card from before
 * it. While nobody sees the disconnects no card is gone. Everything is compared as an age, so the tick may wrap. */
static bool gone(const NotifGone *g, const uint8_t *item) {
  uint32_t uid, came, now = stream_tick();
  memcpy(&came, item + TIO_STOCK_NOTIF_ITEM_TICK, sizeof came);
  uint32_t age = now - came;
  uint32_t down = __atomic_load_n(&g->link_down, __ATOMIC_RELAXED);
  if (!came || !item_uid(item, &uid) || !down || age >= now - down) return false;   /* 0: stock's "no time" */
  for (unsigned i = 0; i < NOTIF_GONE_SLOTS; i++) {
    const NotifGoneSlot *s = &g->slot[i];
    uint32_t tick = __atomic_load_n(&s->tick, __ATOMIC_ACQUIRE);
    if (!tick || __atomic_load_n(&s->uid, __ATOMIC_RELAXED) != uid) continue;
    __atomic_thread_fence(__ATOMIC_ACQUIRE);
    if (__atomic_load_n(&s->tick, __ATOMIC_RELAXED) == tick && now - tick <= age) return true;   /* else rewritten meanwhile */
  }
  return false;
}
static uint32_t tick_set(void) { uint32_t t = stream_tick(); return t ? t : 1u; }

void notif_gone_cancel(uint32_t uid) {
  NotifGone *g = lock_notif_gone_any();
  if (g) {
    NotifGoneSlot *s = &g->slot[g->next++ % NOTIF_GONE_SLOTS];
    __atomic_store_n(&s->tick, 0u, __ATOMIC_RELAXED);   /* the reader never pairs the new number with the old tick */
    __atomic_thread_fence(__ATOMIC_RELEASE);
    __atomic_store_n(&s->uid, uid, __ATOMIC_RELAXED);
    __atomic_store_n(&s->tick, tick_set(), __ATOMIC_RELEASE);
  }
  stock_ancs_cancel(uid);
}
/* A text while message reply is on: stock holds it for its own message and then makes the card from that message or from the
 * phone's notification, and ties the two together only by the nearest time of arrival. Both keep stock's answer. */
static bool reply_text(const uint8_t *service, const uint8_t *item) {
  return service[TIO_STOCK_NOTIF_SVC_TEXT_REPLY] && stock_notif_is_text(item + TIO_STOCK_NOTIF_ITEM_DATA);
}
bool notif_gone_may_show(void *service, const void *item) {
  const uint8_t *b = item;
  if (b[TIO_STOCK_NOTIF_ITEM_KIND] == KIND_NOTIFICATION) {
    const NotifGone *g = lock_notif_gone_any();
    if (g && gone(g, b) && !reply_text(service, b)) return false;
  }
  return stock_notif_may_show(service, item);
}
void notif_gone_link_down(void) {
  NotifGone *g = lock_notif_gone_any();
  if (g) __atomic_store_n(&g->link_down, tick_set(), __ATOMIC_RELAXED);
}
void notif_gone_link_unseen(void) {
  NotifGone *g = lock_notif_gone_any();
  if (g) __atomic_store_n(&g->link_down, 0u, __ATOMIC_RELAXED);
}
