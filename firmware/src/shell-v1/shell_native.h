#ifndef TIO_SHELL_NATIVE_H
#define TIO_SHELL_NATIVE_H
#include <stdbool.h>
#include <stdint.h>
/* UI thread: true when the message was a TSQ: request (answered, posted or dropped). From tgr_native_message. */
bool shell_native_message(const uint8_t *data,unsigned bytes);
/* UI thread, from the lock's tick: nothing to do until the first OPEN of this start. */
void shell_native_tick(void *state);
#endif
