#ifndef TIO_MEDIA_STOCK_H
#define TIO_MEDIA_STOCK_H
/* The stock entries the AMS hook uses (DESIGN-v2.1.md §1, §3). All are link.ld symbols, with newOnly rows in
 * build-inputs.json (1.0.6.11 only) but for the queue post and the mutex lock, rows of the rebase table (tmg25(18)). No stock RAM address is written in this
 * tree: the three RAM addresses are read at run time from the literal pool of a pinned stock function (media_stock.c),
 * whose bytes are fixed by the pinned stock AP. Shape checks of these entries were run privately on the pinned AP and
 * are not part of the gate (decomp dirty/tmg24-music). */
#include <stdbool.h>
#include <stdint.h>
/* ANCS's client callbacks, the originals of the five table words (exact signatures in media_hooks.h). */
extern void stock_ancs_on_disconnect(void *, const void *);
extern void stock_ancs_on_discover(void *, uint8_t, const uint8_t *, uint16_t, uint16_t);
extern void stock_ancs_on_write(void *, uint8_t, uint16_t);
extern void stock_ancs_on_subscribe(void *, uint8_t, uint16_t, bool);
extern void stock_ancs_on_notify(void *, uint16_t, const uint8_t *, uint16_t);
/* The AP GATT client; each returns 7 for a NULL conn, the transport's non-zero code when the send fails, else the
 * server's status (0 = done). discover and find_by_uuid read TMA_UUID_BYTES (20) of the uuid. Whenever the transport
 * returns 0, hit or miss, find_by_uuid copies a TMA_FIND_RECORD_BYTES (28) record into its out buffer (three 8-byte
 * steps and one word) before it reads the status: the type byte at +0, the characteristic handle
 * (u16) at +2, the 20-byte UUID at +4, a u32 at +0x18. The buffer must hold the whole record. write copies its len bytes
 * and refuses more than 0x202; subscribe takes no pointer. */
enum { TMA_FIND_RECORD_BYTES = 28, TMA_FIND_OUT_BYTES = 32 };
extern uint8_t stock_gattc_discover(void *, const uint8_t *);
extern uint8_t stock_gattc_find_by_uuid(void *, uint16_t, uint16_t, const uint8_t *, uint8_t *);
extern uint8_t stock_gattc_write(void *, uint16_t, const void *, uint16_t);
extern uint8_t stock_gattc_subscribe(void *, uint16_t, uint16_t);
/* Three stock LDR (literal) instructions, each loading one of ANCS's RAM addresses: in the client connect, the callback
 * table (its create_connect argument); in the slot lookup, the slot table (8 entries of 0x20, the conn at +0x18); in the
 * entry reset, the device table (entries of 0x18, the discovery byte at +5). Data, never called; each row's byte pin
 * covers the instruction itself. */
extern const uint8_t stock_ancs_cbtab_ldr[], stock_ancs_slots_ldr[], stock_ancs_dev_ldr[];
/* TMG25 (remote commands; decomp dirty/tmg24-music/TMG25-HANDOFF-STUDY-20261214.md §2, §6). A fourth LDR (literal), in ANCS's
 * disconnect callback, loads ANCS's recursive mutex, the one that callback frees a conn under and that ANCS takes before its
 * own Control Point write; data, never called. rnlink's queue post (fn, code, arg, len, ctx): ctx 0 is its control queue,
 * whose thread (the client socket's task group, higher priority than the LVGL task) runs fn(code, arg) and then frees a
 * non-NULL arg. The mutex lock and unlock (0 = done). The queue post and the lock are rows of the rebase table;
 * the LDR and the unlock are newOnly rows (1.0.6.11; the unlock's 1.0.5.12 counterpart is recorded there). Their 1.0.7.22
 * counterparts are in the private port notes, not in this tree. */
extern const uint8_t stock_ancs_mutex_ldr[];
extern int stock_ctl_post(void (*)(uint8_t, void *), uint8_t, void *, int, uint8_t);
extern int stock_mutex_lock(void *), stock_mutex_unlock(void *);
enum { TMA_OFF_DISCONNECT = 0x08, TMA_OFF_DISCOVER = 0x0c, TMA_OFF_WRITE = 0x14, TMA_OFF_SUBSCRIBE = 0x18, TMA_OFF_NOTIFY = 0x1c };
enum { TMA_SLOT_STRIDE = 0x20, TMA_SLOT_CONN = 0x18, TMA_SLOT_COUNT = 8, TMA_DEV_STRIDE = 0x18, TMA_DEV_BUSY = 5 };
/* The four RAM addresses (TMG25 added ANCS's mutex), decoded once on the LVGL thread before install (false: feature off for
 * this boot). They live in the media block, which is never freed, and reach the client and control threads as
 * TMAState.stock_ctx. */
typedef struct { uint32_t table, slots, dev, mutex; } TMAAddr;
bool tma_stock_literals(TMAAddr *);
bool tma_words_stock(const TMAAddr *);
void tma_words_publish(void *addr);   /* tma_install's publish: ctx is the TMAAddr */
/* TMG25, LVGL thread: post tmh_rc_run to rnlink's control queue (ctx 0) with arg NULL and len 0; 0 = queued (the post blocks
 * only when its 200-message queue is full). */
int tma_ctl_post(uint8_t code);
#endif
