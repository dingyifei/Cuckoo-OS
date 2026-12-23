#ifndef TIO_MEDIA_AMS_H
#define TIO_MEDIA_AMS_H
/* AMS over ANCS's connection: the event-ownership core behind the five callback-table wrappers.
 * Pure: the stock GATT calls, ANCS's discovery byte and the word restores come in through TMAStock, so the host test
 * drives exactly this code; only notif-v1/notif_gone.c is told directly, whether disconnects are seen. media_hooks.c is the
 * thin device layer: it finds the state through the lock anchor and passes everything this core does not claim to the
 * pinned stock originals.
 *
 * Threads. Every tma_on_* and tma_after runs on the bt client callback thread (stock's client dispatcher). tma_tick and
 * tma_install run on the LVGL thread; they write only `installed`, `disabled`, `install_done`, `deadline` (tma_tick clears
 * it by compare-and-swap) and the off_* and overdue counters, never a table word and never the snapshot. The snapshot is written only on the client thread (tma_on_notify, and tma_on_disconnect, which drops the player state)
 * and is read with tma_read. tma_rc_run runs on rnlink's control thread (one Remote Command write at a time); the
 * fields it shares are listed at TMAState's rc_* members. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "media_parse.h"

/* The stock bt_uuid_t as ANCS builds it: type byte at +0 (2 for 16-bit, 0x10 for 128-bit),
 * the value little-endian at +4; 20 bytes. */
enum { TMA_UUID_BYTES = 20 };

/* The five words, in table order. */
enum { TMA_W_DISCONNECT = 1u, TMA_W_DISCOVER = 2u, TMA_W_WRITE = 4u, TMA_W_SUBSCRIBE = 8u, TMA_W_NOTIFY = 16u, TMA_W_ALL = 31u };

enum TMAPhase { TMA_IDLE = 0, TMA_SEARCH, TMA_SUBSCRIBE, TMA_WRITE_TRACK, TMA_WRITE_PLAYER, TMA_READY, TMA_STOPPED };

typedef struct {
  void *ctx;                           /* unused by the core (it passes TMAState.stock_ctx); kept for the tests */
  /* Stock GATT client calls on the connection (media_stock.h). 0 = sent. */
  int (*discover)(void *ctx, void *conn, const uint8_t uuid[TMA_UUID_BYTES]);
  int (*find_char)(void *ctx, void *conn, uint16_t start, uint16_t end, const uint8_t uuid[TMA_UUID_BYTES], uint16_t *handle);
  int (*subscribe)(void *ctx, void *conn, uint16_t handle, uint8_t ccc);
  int (*write)(void *ctx, void *conn, uint16_t handle, const uint8_t *data, uint16_t len);
  /* ANCS's discovery byte (+5 of its device entry) for this conn: 0 or 1, or -1 when the conn is not in ANCS's slots. */
  int (*ancs_busy)(void *ctx, void *conn);
  /* Put the stock originals back into the table for the words in mask (client thread only). */
  void (*restore)(void *ctx, unsigned mask);
  uint32_t (*now_ms)(void *ctx);
  /* Control thread only: ANCS's own mutex (the one its disconnect frees a conn under); lock returns 0 when held. */
  int (*lock)(void *ctx);
  void (*unlock)(void *ctx);
} TMAStock;

typedef struct {
  /* LVGL-thread words (any thread may read). */
  volatile uint8_t install_done, installed, disabled;
  volatile uint32_t deadline;          /* 0, or the ms time after which the step is marked overdue (once; never a stop) */
  /* Client-thread state. */
  uint8_t phase, ours;                 /* ours: words still swapped to wrappers (TMA_W_*) */
  uint8_t evidence, result_seen, search_issued, ancs_was_busy, stopped_flag;
  uint8_t pre_seen;                    /* our search's completion (it comes before the AMS result) was claimed */
  uint8_t pre_passed;                  /* ... or was passed, with status 0, because ANCS was busy (counted once in cnt.pre_busy) */
  uint8_t pending;                     /* TMA_W_SUBSCRIBE or TMA_W_WRITE while our operation's completion is due; a stop keeps it */
  /* Pause and resume: a Service Changed pause keeps the EU and resumes with the two attribute writes on the same link.
   * Per link, reset at disconnect: the phase the pause stopped (0: not paused, or stopped until the link drops), resumes since the last
   * READY (reset there too), whether one ran since READY (resumed_ready is counted once), and the last resume's tick. */
  uint8_t pause_from, resumes_run, resuming, link_resumed;
  uint32_t link_resume_ms;
  void *conn; uint32_t generation;
  uint16_t start, end, eu;
  uint32_t parse_errors, claimed;
  /* Per-boot counters for the phone's counter read (media_codec.h TMC_W_*). Plain stores. The client thread writes
   * everything here except the off_* and overdue fields, which only the LVGL thread writes (tma_disable_why, tma_tick); a reason is
   * stored before `disabled`, so a reader that sees disabled finds its reason. Statuses are 0xff until they happen. */
  struct {
    uint32_t adoptions, evidence, start_fires, start_blocked, searches, discover_fails, ams_results, pre_completions, ams_absent;
    uint32_t ready, stops, notifies, notify_dropped, ignored, applied;
    uint32_t result_ms, search_passed;  /* the accepted AMS result's tick; discover events passed while SEARCH */
    uint32_t pre_busy;                   /* our leading status-0 completion passed because ANCS's +5 was 1 (SEARCH or after the busy stop) */
    uint32_t subscribe_ms, subscribe_done_ms, track_done_ms, player_done_ms;   /* the last link's step ticks (0: not yet) */
    uint8_t evidence_kind, blocked_bits, find_status, subscribe_call, subscribe_status, eu_found;
    uint8_t track_call, track_status, player_call, player_status, fail_site, fail_phase, fail_status;
    uint8_t pre_status;                /* status of the claimed completion before our result (0xff: none) */
    /* The last setup step that was refused or failed, which ended AMS on that link only: TMC_FAIL_*, the phase then, the
     * GATT status or the low byte of the call's return; and how many links ended so since boot (stops at 255). */
    uint8_t link_site, link_phase, link_status, link_fails;
    volatile uint8_t off_reason, off_phase; volatile uint32_t off_ms;
    volatile uint32_t overdue, overdue_ms; volatile uint8_t overdue_phase;   /* steps past their deadline; the last one's tick and phase */
    uint32_t bad_first, bad_last, bad_last_ms;
    /* Pauses and resumes, full width (the counter word saturates for display only). */
    uint32_t resumes, resumed_ready, resume_ms, pause_ms, resume_refusals;
    uint8_t resume_blocked, pause_phase;   /* the last refused check's TMC_RB_* bits (0: the last check fired); the phase of the last pause */
    /* The wake-up measurement (TMC_W_EU_KINDS to TMC_W_ANCS_EVENTS), full width; the counter words saturate. Entity Update
     * notifications by kind and those that changed nothing; AMS notification groups (last_notify_ms is the previous one's
     * tick, have_notify once there was one); ANCS's own notifications and write completions passed on our link. */
    uint32_t eu_track, eu_player, eu_track_same, eu_player_same, eu_groups, ancs_notifies, ancs_writes, last_notify_ms;
    uint8_t have_notify;
  } cnt;
  void *stock_ctx;                     /* passed to every TMAStock call (device: the resolved stock addresses) */
  /* The snapshot, single writer, seqlock: odd while being written. */
  volatile uint32_t seq;
  TMPSnapshot snap;
  /* Remote commands: AMS Remote Command on the same link (Apple's public AMS specification).
   * Client thread: rc (the Remote Command handle, looked up with the Entity Update one; 0 none), rc_sub (our subscribe on
   * it: 0 not issued on this link, 1 its completion is due, 2 answered) and rc_list (the supported-command list of its
   * notifications: bits 0..13 by RemoteCommandID, TMA_RC_KNOWN once one arrived on this link; release stores).
   * The write in flight: the control thread (tma_rc_run, LVGL posts it) stores rc_ticket and then
   * rc_pending (sequentially consistent) before its write. The client thread claims every completion on rc, records the
   * status in rc_done (release) and then clears rc_pending, so a reader that sees rc_pending 0 after a write also sees
   * its record (media_native.c rc_late); disconnect clears rc_pending with no record, and the old link's completion then
   * never reaches a callback: stock's dispatcher drops a deleted conn's events (this code alone would pass
   * it on, its conn and handle being forgotten). While rc_pending is set,
   * settle() keeps the write word, so an RC completion never reaches stock ANCS, and the control thread writes nothing
   * more (one Remote Command write at a time). */
  uint16_t rc;
  uint8_t rc_sub;
  volatile uint8_t rc_pending, rc_ticket;
  volatile uint32_t rc_done;           /* TMA_RC_RECORD(ticket, write status (media_codec.h), 0) of the last claimed completion of a pending write */
  volatile uint32_t rc_list;
  struct {
    uint8_t find, sub_status, last_status;   /* client thread; 0xff until they happen, find and sub_status on this link. sub_status: the completion's, or a refused call's return (rc_subscribe) */
    uint32_t notifies, completions, errors, unasked, done_ms;
  } rcnt;
  /* The one-slot mailbox (TMA_BOX; LVGL stores it with release, tma_rc_run exchanges it for 0, LVGL takes it back the same
   * way when it gives up) and the control thread's record of the command it took (TMA_RC_RECORD(ticket, result, status),
   * release). LVGL zeroes rc_ctl and rc_done before each new box. */
  volatile uint32_t rc_box, rc_ctl;
  struct { uint32_t runs, empty, writes, refused, write_ms, handoff_ms; } xcnt;   /* control thread only */
} TMAState;

enum { TMA_PASS = 0, TMA_CLAIM = 1 };

/* LVGL thread. Install: once per boot (install_done latches it). The caller has checked the five words, the guard, the switch and the
 * anchor; publish_words stores them. Returns false when the latch was already set. */
bool tma_install(TMAState *, void (*publish_words)(void *), void *);
void tma_disable(TMAState *);                                    /* any thread: an unexpected completion, a displaced anchor */
void tma_disable_why(TMAState *, unsigned reason, uint32_t now_ms); /* LVGL: the same, with its reason first (TMC_OFF_*) */
void tma_count_init(TMAState *);                                  /* once, at boot: every status 0xff (not happened) */
void tma_tick(TMAState *, uint32_t now_ms);                      /* LVGL: a step past its 30 s deadline is marked overdue, once */
/* LVGL: copy the snapshot without spinning; false when a write was in progress (try next tick). */
bool tma_read(const TMAState *, TMPSnapshot *out, bool *stopped);

/* Client thread, called by the wrappers before (on_*) or after (after) the stock original. */
void tma_on_disconnect(TMAState *, const TMAStock *, void *conn);                         /* never claims */
int tma_on_discover(TMAState *, const TMAStock *, void *conn, uint8_t status, const uint8_t *uuid, uint16_t start, uint16_t end);
int tma_on_write(TMAState *, const TMAStock *, void *conn, uint8_t status, uint16_t handle);
int tma_on_subscribe(TMAState *, const TMAStock *, void *conn, uint8_t status, uint16_t handle, bool enable);
int tma_on_notify(TMAState *, const TMAStock *, void *conn, uint16_t handle, const uint8_t *data, uint16_t len);
/* After an event was passed to the original: evidence bookkeeping, Service Changed detection, the start check and
 * restores of words nothing of ours can still arrive on. kind is the TMA_W_* of the wrapper; status 0xff = none. */
void tma_after(TMAState *, const TMAStock *, void *conn, unsigned kind, uint8_t status, bool was_completion);

extern const uint8_t tma_ams_uuid[TMA_UUID_BYTES];   /* 89D3502B-0F36-433A-8EF4-C502AD55F8DC, rodata */
extern const uint8_t tma_eu_uuid[TMA_UUID_BYTES];    /* 2F7CABCE-808D-411F-9A0C-BB92BA96C102, rodata */
extern const uint8_t tma_rc_uuid[TMA_UUID_BYTES];    /* 9B3C81D8-57B1-4A8A-B8DF-0E56F7CA51C2 (Remote Command), rodata */
enum { TMA_RC_KNOWN = 1u << 31 };                     /* rc_list: a supported-command list arrived on this link */
/* rc_done and the control thread's record: one word, so a reader never sees half of it. */
#define TMA_RC_RECORD(ticket, a, b) (1u << 31 | (uint32_t)((ticket) & 0x7fu) << 24 | (uint32_t)((a) & 0xffu) << 16 | (uint32_t)((b) & 0xffu) << 8)
#define TMA_RC_TICKET(w) ((uint8_t)((w) >> 24 & 0x7fu))
#define TMA_RC_A(w) ((uint8_t)((w) >> 16))
#define TMA_RC_B(w) ((uint8_t)((w) >> 8))
enum { TMA_RC_SENT = 0x80 };   /* rc_ctl's result for a write the call accepted: the iPhone's answer comes in rc_done */
/* The mailbox word: valid | ticket (7 bits) | the link generation's low 4 bits | the RemoteCommandID (4 bits) | the post's
 * tick (low 16 bits of ms; TMR_RC_STALE_MS is far below their 65 s wrap). Never 0. */
#define TMA_BOX(ticket, gen, cmd, ms) (1u << 31 | (uint32_t)((ticket) & 0x7fu) << 24 | (uint32_t)((gen) & 0xfu) << 20 | \
                                       (uint32_t)((cmd) & 0xfu) << 16 | ((uint32_t)(ms) & 0xffffu))
#define TMA_BOX_GEN(w) ((uint8_t)((w) >> 20 & 0xfu))
#define TMA_BOX_CMD(w) ((uint8_t)((w) >> 16 & 0xfu))
#define TMA_BOX_MS(w) ((uint16_t)(w))

/* Control thread: rnlink's control thread runs this once per LVGL post (media_hooks.c tmh_rc_run). It takes the
 * mailbox, drops a command older than TMR_RC_STALE_MS, takes ANCS's mutex, re-checks that AMS is READY with a Remote
 * Command handle on the same link (still in ANCS's slots and idle there), sets rc_pending and writes the one command byte.
 * Never a table word, never settle(): those stay client-thread only. */
void tma_rc_run(TMAState *, const TMAStock *);
#endif
