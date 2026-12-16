/* Host test for src/notif-v1/notif_gone.c: which waiting cards are skipped once their notification is gone from the phone,
 * and that everything else is exactly stock's answer. The stock calls, the tick and the lock's state are stubs; the real
 * lock_notif_gone_any is in tests/notif_held_slot_test.c, the two calls in the image in tests/notif_gone_image_test.py. */
#include "notif-v1/notif_gone.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static uint32_t tick, cancelled;
static unsigned cancels, asks, looks;
static bool stock = true, text;
static NotifGone block, *anchor = &block;
static uint8_t service[0x220];
static const void *asked;
uint32_t stream_tick(void) { return tick; }
void stock_ancs_cancel(uint32_t uid) { cancelled = uid; cancels++; }
bool stock_notif_may_show(void *s, const void *item) { assert(s == service); asked = item; asks++; return stock; }
NotifGone *lock_notif_gone_any(void) { looks++; return anchor; }

static _Alignas(4) uint8_t item[0x21c];
bool stock_notif_is_text(const void *n) { assert(n == item + TIO_STOCK_NOTIF_ITEM_DATA); return text; }
/* a card in stock's queue: its kind, its UID in the string's short form (at most 10 characters), the tick it came at */
static void card(uint8_t kind, const char *uid, uint32_t at) {
  size_t n = strlen(uid);
  assert(n <= TIO_STOCK_STRING_SHORT_MAX);
  memset(item, 0xa5, sizeof item);
  item[TIO_STOCK_NOTIF_ITEM_KIND] = kind;
  item[TIO_STOCK_NOTIF_ITEM_UID] = (uint8_t)(n << 1);
  memcpy(item + TIO_STOCK_NOTIF_ITEM_UID + 1, uid, n);
  memcpy(item + TIO_STOCK_NOTIF_ITEM_TICK, &at, 4);
}
static bool ask(void) { return notif_gone_may_show(service, item); }
/* skipped: the answer is no and stock is not asked */
static bool skipped(uint8_t kind, const char *uid, uint32_t at) {
  unsigned a = asks;
  card(kind, uid, at);
  bool r = ask();
  assert(asks == a + (r ? 1u : 0u) && (!r || asked == item));
  return !r;
}
static void removed(uint32_t uid, uint32_t at) {
  unsigned c = cancels;
  tick = at;
  notif_gone_cancel(uid);
  assert(cancels == c + 1 && cancelled == uid);   /* stock's own cancel always runs, with the same number */
}
/* the hooks go in at the tick `seen`; the cards below come after it */
static void boot_seen(uint32_t seen) { memset(&block, 0, sizeof block); anchor = &block; stock = true; text = false; service[TIO_STOCK_NOTIF_SVC_TEXT_REPLY] = 0;
  tick = seen; notif_gone_link_down(); tick = seen + 900; }
static void boot(void) { boot_seen(100); }

static void burst(void) {
  boot();
  /* three cards in a burst; the second is opened on the phone while the first is on the lens */
  removed(42, 2000);
  tick = 6000;
  assert(!skipped(1, "41", 1000) && skipped(1, "42", 1100) && !skipped(1, "43", 1200));
  /* whether stock shows the others stays stock's decision */
  stock = false;
  unsigned a = asks;
  card(1, "43", 1200);
  assert(!ask() && asks == a + 1);
  stock = true;
  /* more numbers than one, the largest one, and one past it, which does not wrap to a match */
  removed(UINT32_MAX, 6000);
  removed(0, 6000);
  tick = 6001;
  assert(skipped(1, "42", 1100) && skipped(1, "4294967295", 1100) && skipped(1, "0", 1100) && !skipped(1, "4294967296", 1100));
  assert(!skipped(1, "4", 1100) && !skipped(1, "420", 1100));
}
static void times(void) {
  boot();
  removed(7, 5000);
  tick = 9000;
  assert(skipped(1, "7", 4999) && skipped(1, "7", 5000));
  assert(!skipped(1, "7", 5001));   /* came after the removal: a new notification under a used number */
  assert(!skipped(1, "7", 0));      /* a card without a time */
  /* a card that had waited 4 s when it was opened on the phone */
  removed(8, 5000);
  assert(skipped(1, "8", 1000));
  /* the tick wraps while the card waits */
  boot_seen(0xffffff00u);
  removed(9, 5);
  tick = 100;
  assert(skipped(1, "9", 0xfffffff0u) && !skipped(1, "9", 50));
  boot_seen(0xffffff00u);
  removed(10, 0);   /* kept as tick 1: 0 is an empty slot */
  tick = 100;
  assert(skipped(1, "10", 0xfffffff0u));
  /* a removal from weeks ago, its slot never used again, and a new notification under the same number */
  boot();
  removed(11, 1000);
  tick = 1000 + 30u * 86400000u;
  assert(!skipped(1, "11", tick - 10));
}
/* the phone gives its numbers anew after a reconnect: 42 may then be another notification */
static void reconnect(void) {
  boot();
  removed(5, 1500);
  tick = 2000;
  notif_gone_link_down();
  removed(42, 8000);
  tick = 9000;
  assert(!skipped(1, "42", 1000) && !skipped(1, "42", 2000));   /* waits since before the disconnect: shows */
  assert(skipped(1, "42", 7000));                               /* came on this connection */
  assert(!skipped(1, "5", 1000) && !skipped(1, "5", 7000));     /* an old removal says nothing after it */
  boot();
  tick = 0xffffff00u;
  notif_gone_link_down();
  removed(42, 10);   /* the tick has wrapped since */
  tick = 20;
  assert(!skipped(1, "42", 0xfffffe00u) && skipped(1, "42", 0xffffff80u) && skipped(1, "42", 5));
  anchor = NULL;
  notif_gone_link_down();   /* no lock state: nothing to note */
  notif_gone_link_unseen();
  /* Disconnects not seen: before the hooks are in, and after they are given back. 42 was removed on the next link, and the
   * card from before it shows. */
  boot();
  memset(&block, 0, sizeof block);
  removed(42, 9000);
  assert(!skipped(1, "42", 1000));
  tick = 9100;
  notif_gone_link_down();   /* the hooks go in: the cards that came before stay stock's */
  assert(!skipped(1, "42", 1000));
  removed(43, 9500);
  assert(skipped(1, "43", 9200));
  notif_gone_link_unseen();
  assert(!skipped(1, "43", 9200));
}
static void others(void) {
  boot();
  removed(7, 5000);
  for (uint8_t kind = 2; kind <= 4; kind++) {   /* the other cards are stock's call alone */
    unsigned l = looks;
    assert(!skipped(kind, "7", 1000) && looks == l);
  }
  /* a text while message reply is on: also the one stock makes from the phone's notification, with the phone's number and
   * the tick the text first came at, when its own message doesn't come */
  text = true;
  service[TIO_STOCK_NOTIF_SVC_TEXT_REPLY] = 1;
  assert(!skipped(1, "7", 1000));
  text = false;
  assert(skipped(1, "7", 1000));   /* another app's notification */
  text = true;
  service[TIO_STOCK_NOTIF_SVC_TEXT_REPLY] = 0;
  assert(skipped(1, "7", 1000));   /* message reply off */
  assert(!skipped(1, "", 1000) && !skipped(1, "7a", 1000) && !skipped(1, "-7", 1000));
  /* a text made from its own message: "map:" and the message's handle, short and (pointed to, longer than 10 characters) long */
  assert(!skipped(1, "map:7", 1000));
  const uint32_t longform[3] = {33, 1, 0};   /* bit 0 set: size 1 and no text to follow: never followed */
  card(1, "", 1000);
  memcpy(item + TIO_STOCK_NOTIF_ITEM_UID, longform, sizeof longform);
  assert(ask());
}
static void many(void) {
  boot();
  for (uint32_t u = 100; u < 100 + NOTIF_GONE_SLOTS + 1; u++) removed(u, 5000);
  assert(!skipped(1, "100", 1000));   /* only the newest 32 are known */
  assert(skipped(1, "101", 1000) && skipped(1, "132", 1000));
}
static void no_block(void) {
  boot();
  removed(7, 5000);
  anchor = NULL;   /* no lock state, or another interceptor before it */
  removed(8, 5000);
  assert(!skipped(1, "7", 1000) && !skipped(1, "8", 1000));
  anchor = &block;
  assert(skipped(1, "7", 1000) && !skipped(1, "8", 1000));
}
int main(void) {
  burst();
  times();
  reconnect();
  others();
  many();
  no_block();
  puts("PASS notif_gone: a waiting card is skipped once its notification was removed on the phone after the card came, and "
       "only then: other numbers, a removal before the card, a card from before a disconnect, disconnects not seen, a wrapped tick, an old slot, "
       "other kinds, texts with message reply on, map: and long UIDs, more than 32 removals and no lock state are stock's answer; stock's cancel runs for "
       "every removal");
  return 0;
}
