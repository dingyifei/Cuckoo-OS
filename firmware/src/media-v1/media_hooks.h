#ifndef TIO_MEDIA_HOOKS_H
#define TIO_MEDIA_HOOKS_H
/* The five wrappers stored into ANCS's client callback table (+0x08, +0x0c, +0x14, +0x18, +0x1c) while
 * installed (DESIGN-v2.1.md §1). Exact stock signatures, read from stock's client dispatcher (REVIEW M2; addresses in the private notes):
 *   disconnect (conn, const void *addr)
 *   discover   (conn, u8 status, uuid*, u16 start, u16 end)  end is the stack argument
 *   write      (conn, u8 status, u16 handle)
 *   subscribe  (conn, u8 status, u16 handle, bool enable)
 *   notify     (conn, u16 handle, const u8 *data, u16 len)
 * Pass-through always goes to the pinned stock constant (media_stock.h), never to a word loaded at run time; with no
 * state reachable (no anchor, no media block) a wrapper does nothing but that call. */
#include <stdbool.h>
#include <stdint.h>
void tmh_disconnect(void *conn, const void *addr);
void tmh_discover(void *conn, uint8_t status, const uint8_t *uuid, uint16_t start, uint16_t end);
void tmh_write(void *conn, uint8_t status, uint16_t handle);
void tmh_subscribe(void *conn, uint8_t status, uint16_t handle, bool enable);
void tmh_notify(void *conn, uint16_t handle, const uint8_t *data, uint16_t len);
/* TMG25: the control thread's entry, posted by media_stock.c tma_ctl_post: rnlink's control loop calls fn(code, arg) with the
 * post's code and arg (NULL here). It finds the state through the lock anchor as the wrappers do and runs tma_rc_run. */
void tmh_rc_run(uint8_t code, void *arg);
#endif
