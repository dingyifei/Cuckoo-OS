#ifndef TIO_MEDIA_NATIVE_H
#define TIO_MEDIA_NATIVE_H
/* Music from any app, the LVGL side. The block is allocated once per boot by the lock
 * (lock_boot) next to LockCtl and never freed; LockCtl.media points to it, so every thread finds it through the lock
 * anchor (lock_media_any). */
#include <stdbool.h>
#include <stdint.h>
typedef struct TMedia TMedia;
TMedia *media_boot(void);                                  /* LVGL, from lock_boot; NULL on allocation failure (feature off) */
void media_tick(TMedia *, bool anchor_present);            /* LVGL, from the lock tick (250 ms), after storage is mounted */
/* LVGL thread only: the title of the song that plays on the iPhone (media_song.h has the rule), or NULL when none does.
 * UTF-8, at most TMN_TITLE_BYTES bytes and a closing zero. Valid until the next call. */
const char *media_song(void);
/* LVGL, from the launcher message dispatch: true when the message was a TMS: command (answered or dropped).
 * allowed is the remote's gate (bonded, connected, no OTA). No command uses it. A SET is answered on and
 * changes nothing (always on), a remote command (op 3) is gated by AMS's own state, and a query or counter read never was. */
bool media_native_message(TMedia *, const uint8_t *data, unsigned bytes, bool allowed);
#endif
