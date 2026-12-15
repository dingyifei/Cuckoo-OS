#ifndef TIO_DUMP_NATIVE_H
#define TIO_DUMP_NATIVE_H
#include <stdbool.h>
#include <stdint.h>
/* UI thread: true when the message was a TDQ: command (answered or dropped). Answers while the PIN lock is up (with a
 * refusal). From tgr_native_message. */
bool dump_native_message(const uint8_t *data,unsigned bytes);
/* UI thread, from the lock's tick: nothing to do until the first HELLO of this boot. */
void dump_native_tick(void *state);
#endif
