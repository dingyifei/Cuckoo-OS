#ifndef TIO_DUMP_NATIVE_H
#define TIO_DUMP_NATIVE_H
#include <stdbool.h>
#include <stdint.h>
/* UI thread: true when the message was a TDQ: command (answered or dropped). Answers while the PIN lock is up (with a
 * refusal). From tgr_native_message. */
bool dump_native_message(const uint8_t *data,unsigned bytes);
/* UI thread, from the lock's tick: nothing to do until the first HELLO or SHOT of this boot. */
void dump_native_tick(void *state);
/* UI thread, for the lock's cover (lock_native.c): the number of the frame in the display's first slot and of the one handed
 * over last, 0 for none. Reads a few words of stock's display. */
void dump_native_frames(uint32_t *shown,uint32_t *last);
#endif
