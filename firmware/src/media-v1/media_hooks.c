#include "media_hooks.h"
#include "media_ams.h"
#include "../notif-v1/notif_gone.h"
/* Device: state through the lock anchor, originals as the pinned link.ld symbols (media_stock.h).
 * Host (TMA_HOST): the test provides the same five names and the state; nothing else differs. */
TMAState *tmh_state(void);
const TMAStock *tmh_stock(void);
#ifdef TMA_HOST
void tmh_orig_disconnect(void *, const void *);
void tmh_orig_discover(void *, uint8_t, const uint8_t *, uint16_t, uint16_t);
void tmh_orig_write(void *, uint8_t, uint16_t);
void tmh_orig_subscribe(void *, uint8_t, uint16_t, bool);
void tmh_orig_notify(void *, uint16_t, const uint8_t *, uint16_t);
#define O_DISCONNECT tmh_orig_disconnect
#define O_DISCOVER tmh_orig_discover
#define O_WRITE tmh_orig_write
#define O_SUBSCRIBE tmh_orig_subscribe
#define O_NOTIFY tmh_orig_notify
#else
#include "media_stock.h"
#define O_DISCONNECT stock_ancs_on_disconnect
#define O_DISCOVER stock_ancs_on_discover
#define O_WRITE stock_ancs_on_write
#define O_SUBSCRIBE stock_ancs_on_subscribe
#define O_NOTIFY stock_ancs_on_notify
#endif

void tmh_disconnect(void *conn, const void *addr) {
  TMAState *t = tmh_state();
  /* Waiting cards from this link show: the next one has new numbers. First: the next call may give this word back
   * (notif_gone_link_unseen). Not once the subscribe word is back: the cards then all show (media_ams.c settle). */
  if (t && (t->ours & TMA_W_SUBSCRIBE)) notif_gone_link_down();
  if (t) tma_on_disconnect(t, tmh_stock(), conn);   /* forgets the conn before stock frees it */
  O_DISCONNECT(conn, addr);
}

void tmh_discover(void *conn, uint8_t status, const uint8_t *uuid, uint16_t start, uint16_t end) {
  TMAState *t = tmh_state();
  if (!t) { O_DISCOVER(conn, status, uuid, start, end); return; }
  const TMAStock *s = tmh_stock();
  if (tma_on_discover(t, s, conn, status, uuid, start, end) == TMA_CLAIM) return;
  O_DISCOVER(conn, status, uuid, start, end);
  tma_after(t, s, conn, TMA_W_DISCOVER, status, !uuid || !uuid[0]);
}

void tmh_write(void *conn, uint8_t status, uint16_t handle) {
  TMAState *t = tmh_state();
  if (!t) { O_WRITE(conn, status, handle); return; }
  const TMAStock *s = tmh_stock();
  if (tma_on_write(t, s, conn, status, handle) == TMA_CLAIM) return;
  O_WRITE(conn, status, handle);
  tma_after(t, s, conn, TMA_W_WRITE, status, true);
}

void tmh_subscribe(void *conn, uint8_t status, uint16_t handle, bool enable) {
  TMAState *t = tmh_state();
  if (!t) { O_SUBSCRIBE(conn, status, handle, enable); return; }
  const TMAStock *s = tmh_stock();
  if (tma_on_subscribe(t, s, conn, status, handle, enable) == TMA_CLAIM) return;
  notif_gone_link_down();                           /* stock's recovery unsubscribes and subscribes on a live link: new numbers from here */
  O_SUBSCRIBE(conn, status, handle, enable);
  tma_after(t, s, conn, TMA_W_SUBSCRIBE, status, true);
}

void tmh_notify(void *conn, uint16_t handle, const uint8_t *data, uint16_t len) {
  TMAState *t = tmh_state();
  if (!t) { O_NOTIFY(conn, handle, data, len); return; }
  const TMAStock *s = tmh_stock();
  if (tma_on_notify(t, s, conn, handle, data, len) == TMA_CLAIM) return;
  O_NOTIFY(conn, handle, data, len);
  tma_after(t, s, conn, TMA_W_NOTIFY, 0xff, false);
}

void tmh_rc_run(uint8_t code, void *arg) {
  (void)code; (void)arg;                                         /* arg is always NULL: the control loop would free it */
  TMAState *t = tmh_state();
  if (t) tma_rc_run(t, tmh_stock());
}
