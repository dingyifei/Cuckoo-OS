#ifndef TIO_NATIVE_FILE_BRIDGE_H
#define TIO_NATIVE_FILE_BRIDGE_H
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include "image_test.h"
/* Strix 1.0.6.11 file-receive callback object. Stock's builder zeroes a
 * 0x15c-byte stack object, fills these fields from the file receiver's state
 * (complete from its own argument) and passes it to the callback at +0x18 of
 * each registered slot; the trailing 12 bytes stay zero and are not modelled.
 * tests/stock_layout_test.py checks every offset here against that builder.
 * This is an internal AP callback layout, NOT a packet sent by the phone. The
 * source and payload expire when the original callback returns. Never retain
 * either.
 * Strix 1.0.7.22 builds the same object (same builder bytes and offsets). Its
 * dispatcher no longer walks the slot table under the table lock: it copies
 * each live slot (0x30 bytes, a use count held) to its stack, calls +0x18 of
 * the copy with the lock released, then drops the count. The callback still
 * runs synchronously on the receiving thread, so the rules above hold. */
typedef struct {
 const uint8_t *data;
 uint32_t declared;
 char filename[256];
 char uuid[64];
 uint8_t route,complete,reserved[2];
 uint32_t received;
} TIONativeFile;
typedef struct {
 uint32_t id;
 const uint8_t *data;
 uint32_t bytes,reserved;
 void *context;
 /* Always NULL in module messages: stock's queue then copies `bytes` bytes on
  * post and its consumer frees the copy after the handler. */
 void (*release)(void *);
} TIONativeMessage;
/* In firmware compiles (stock_layout.h is force-included there) the message
 * must match stock's queued message on the 32-bit target. */
#if defined(TIO_STOCK_LAYOUT_H) && UINTPTR_MAX==0xffffffffu
_Static_assert(offsetof(TIONativeMessage,id)==TIO_STOCK_MESSAGE_ID,"message id offset is stock's");
_Static_assert(offsetof(TIONativeMessage,data)==TIO_STOCK_MESSAGE_DATA,"message data offset is stock's");
_Static_assert(offsetof(TIONativeMessage,bytes)==TIO_STOCK_MESSAGE_LENGTH,"message length offset is stock's");
_Static_assert(offsetof(TIONativeMessage,release)==TIO_STOCK_MESSAGE_RELEASE,"message release word is stock's");
_Static_assert(sizeof(TIONativeMessage)==24,"message is 24 bytes");
#endif
enum { TIO_NATIVE_MESSAGE_ID=0x54494d47 };
typedef int (*TIOCopyEnqueue)(unsigned module,const TIONativeMessage *);
/* Release word 0: the queue copies on post and its consumer frees after the
 * handler. enqueue MUST implement that deep-copy contract.
 * No UI access, heap ownership transfer, 8KB stack array or global state here.
 * The SDK/peer's existing pairing/authentication is not established here. */
TIOImageResult tio_native_file_receive(const TIONativeFile *,TIOCopyEnqueue);
/* UI dispatcher reads the message synchronously; the queue consumer owns and
 * frees the copy (release word 0) afterwards. Returns false for unrelated messages.
 * A malformed own message is consumed, never passed to native ID dispatch. */
bool tio_native_message_is_ours(const TIONativeMessage *);
TIOImageResult tio_native_message_copy(const TIONativeMessage *,TIOImageJob *);
#endif
