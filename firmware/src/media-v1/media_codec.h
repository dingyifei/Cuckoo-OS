#ifndef TIO_MEDIA_CODEC_H
#define TIO_MEDIA_CODEC_H
/* TMG24 music from any app. Shared byte-identical with the phone
 * (ios-addon/media_codec.{c,h}). Pure: no stock call, no allocation, no .data or .bss.
 *
 * Glasses to phone: one TMN1 record per message, as cmd "turbo_media_v1" on the business-15 uplink (tmn_uplink).
 *   0 "TMN1" | 4 version 1 | 5 kind | 6 page | 7 pages | 8 track generation (u32) | 12..27 payload | 28 CRC-32 of 0..27.
 *   kind 1 STATE (page 0, pages 1): 12 elapsed ms at send time (u32) | 16 rate x100 (i16) | 18 AMS playback state 0..3 |
 *          19 flags (TMN_F_*) | 20..27 zero.
 *   kind 5 TRACK (page 0, pages 1): 12 duration ms (u32, 0 unknown) | 16 title pages | 17 artist pages | 18 album pages |
 *          19 truncated bits (bit 0 title, 1 artist, 2 album) | 20..27 zero.
 *   kinds 2 TITLE, 3 ARTIST, 4 ALBUM: page < pages <= the field's page cap; 12..27 the page's 16 bytes. After the field's
 *          length the bytes are NUL; the length is the bytes before the first NUL of the joined field. The phone joins
 *          every page of one generation before it decodes UTF-8 (a character can straddle a page).
 *   A track is complete when the TRACK record and every text page it announces have arrived with one generation.
 *
 * Phone to glasses: TMS: carrier, record TMQ1 (query or set the switch). Reply: TMR: carrier, record TMR1.
 *   TMQ1: 0 "TMQ1" | 4 version 1 | 5 op (0 query, 1 set) | 6 on (0/1; 0 on a query) | 7 zero | 8 request (u32, non-zero) |
 *         12..27 zero | 28 CRC.
 *   TMR1: 0 "TMR1" | 4 version 1 | 5 op | 6 stored on | 7 result (TMR_*) | 8 request | 12 live state (TMR_LIVE_*) |
 *         13..27 zero | 28 CRC.
 *   Counters (read-only; firmware from TMG24 with media counters on): TMQ1 op 2 with byte 6 the page index asks for one
 *   page of the glasses' per-boot counters (TMC_WORDS u32 words, TMC_WORDS_PER_PAGE per page, word list below). Reply: a
 *   TMC1 record in the TMR: carrier, one per request, nothing unasked:
 *   TMC1: 0 "TMC1" | 4 version 1 | 5 page | 6 pages | 7 zero | 8 request | 12..27 four u32 (words 4 x page ..) | 28 CRC.
 *   Earlier firmware drops op 2 without a reply; earlier phones never send it and ignore a TMC1 record.
 *   Remote command (TMG25): TMQ1 op 3 asks the glasses to write one AMS Remote Command to the iPhone (Apple's public AMS
 *   specification: one byte, the RemoteCommandID):
 *   TMQ1: 0 "TMQ1" | 4 version 1 | 5 op 3 | 6 RemoteCommandID 0..13, or TMQ_RC_PROBE | 7 origin (TMQ_FROM_*; 0 on the probe) |
 *         8 request (u32, non-zero) | 12..27 zero | 28 CRC.
 *   The probe is answered and never acted on: a reply means the glasses take op 3. One TMR1 per request, and one more,
 *   TMR_LATE, only for a request answered TMR_NO_ANSWER whose outcome the glasses learn later:
 *   TMR1: 0 "TMR1" | 4 version 1 | 5 op 3 | 6 the command | 7 result (TMR_*) | 8 request | 12 live state | 13 origin |
 *         14 status (the write status, below, for TMR_WRITE_FAILED after a write, the low byte of the call's return for one refused at once,
 *         the TMR_WHY_* bits for TMR_NOT_READY, TMR_STALE_OLDER for an older request sent again; 0xff none) | 15 flags (TMR_RC_*) | 16 supported commands (u16, bit n =
 *         RemoteCommandID n; meaningful with TMR_RC_LIST) | 18..27 zero | 28 CRC.
 *   The write status is 0 when the iPhone accepted the write. Otherwise it depends on the glasses' stock firmware. 1.0.6.11
 *   passes the iPhone's ATT error code unchanged. 1.0.7.22 maps it first: 2 gives 5, 3 gives 6, 5 gives 3,
 *   6 gives 2, 0x0d gives 7, 0x0f gives 4, and every other code gives 1, also all above 0x0f, so a refusal by AMS itself
 *   or by the playing app no longer says why. Test it for zero or non-zero only.
 *   TMG24 drops op 3 without a reply (its decode takes ops 0 to 2 only); phones before C38 never send it, and their TMR1
 *   decode refuses op 3 and every result above TMR_UNAVAILABLE.
 *
 * Storage: TMS1, the 20-byte record in /mnt/nand_data/turbo_media_v1_{0,1}.cfg (media_store.h). */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum { TMN_STATE = 1, TMN_TITLE = 2, TMN_ARTIST = 3, TMN_ALBUM = 4, TMN_TRACK = 5 };
enum { TMN_PAGE_BYTES = 16, TMN_TITLE_BYTES = 96, TMN_ARTIST_BYTES = 80, TMN_ALBUM_BYTES = 80 };
enum { TMN_TITLE_PAGES = TMN_TITLE_BYTES / TMN_PAGE_BYTES, TMN_TEXT_PAGES = TMN_ARTIST_BYTES / TMN_PAGE_BYTES };
enum { TMN_F_STOPPED = 1u };          /* AMS stopped on this link (Service Changed or failure); a switch off stops the uplink, no record */
enum { TMN_TRUNC_TITLE = 1u, TMN_TRUNC_ARTIST = 2u, TMN_TRUNC_ALBUM = 4u };
enum { TMN_PLAY_PAUSED = 0, TMN_PLAY_PLAYING = 1, TMN_PLAY_REWIND = 2, TMN_PLAY_FORWARD = 3 };

typedef struct {
  uint8_t kind, page, pages;
  uint32_t generation;
  uint32_t elapsed_ms; int16_t rate100; uint8_t play, flags;       /* STATE */
  uint32_t duration_ms; uint8_t text_pages[3], truncated;          /* TRACK: title, artist, album */
  uint8_t text[TMN_PAGE_BYTES];                                    /* TITLE, ARTIST, ALBUM */
} TMNRecord;

enum { TMQ_QUERY = 0, TMQ_SET = 1, TMQ_COUNTERS = 2, TMQ_REMOTE = 3 };
/* AMS RemoteCommandID (Apple's AMS specification, Table A-1); 14..254 are reserved there and refused here. */
enum { TMQ_RC_PLAY = 0, TMQ_RC_PAUSE = 1, TMQ_RC_TOGGLE = 2, TMQ_RC_NEXT = 3, TMQ_RC_PREVIOUS = 4, TMQ_RC_LAST = 13, TMQ_RC_PROBE = 0xff };
enum { TMQ_FROM_PHONE = 1, TMQ_FROM_LENS = 2 };   /* a button on the phone, or a lens key the phone relays */
/* The counter words (TMC1), in page order. Byte-packed words list their bytes from the low end. Statuses read 0xff while
 * the operation has not happened. Counts are since boot. TMC_W_COMPLETIONS changed meaning in TMG24: before, the
 * completions claimed after our AMS result; from TMG24, the one claimed before it (stock sends the completion first). */
enum {
  TMC_W_INSTALL = 0,     /* install result (TMC_INSTALL_*) | guard seen | anchor present | stored switch on */
  TMC_W_STATE,           /* live (TMR_LIVE_*) | installed | disabled | AMS phase */
  TMC_W_GUARD_MS,        /* tick when the guard's decision was seen (0: not yet) */
  TMC_W_INSTALL_MS,      /* tick of the install (0: not installed) */
  TMC_W_ADOPTIONS,       /* ANCS connections adopted (the AMS generation) */
  TMC_W_EVIDENCE,        /* times the evidence of ANCS's discovery was set (the start check needs it) */
  TMC_W_EVIDENCE_KIND,   /* kind that last set evidence (TMA_W_*) | last start-check blocked bits (TMC_BLOCK_*) | EU handle (16) */
  TMC_W_START_FIRES,     /* start checks that issued our search */
  TMC_W_START_BLOCKED,   /* write or subscribe completions seen while the start check could not fire */
  TMC_W_SEARCHES,        /* AMS service searches issued */
  TMC_W_DISCOVER_FAILS,  /* a search call refused at once (from TMG27 it stops music on that link only) */
  TMC_W_AMS_RESULTS,     /* AMS service results claimed */
  TMC_W_COMPLETIONS,     /* search completions claimed: since TMG24 only the one before our AMS result (pre_completions) */
  TMC_W_AMS_ABSENT,      /* a failed search: completed with a status (counted from TMG27), or an AMS result with a status or a bad range; from TMG27 it stops music on that link only */
  TMC_W_SUBSCRIBE,       /* EU find status | subscribe call return | subscribe completion status (0 on 1.0.7.22 does not prove that the iPhone accepted: its Bluetooth core reports a refused subscribe as 0 too, and the next write then fails) | EU found (0/1) */
  TMC_W_WRITES,          /* track write call return | track completion status | player write call return | player completion status */
  TMC_W_READY,           /* times READY reached */
  TMC_W_READY_MS,        /* tick of the last READY */
  TMC_W_FAIL,            /* first client-thread failure that turned music off for the boot (TMC_FAIL_*; from 1.0.7.22.2 only TMC_FAIL_UNEXPECTED, before it any refused or failed step) | phase then | GATT status or call return | LVGL disable reason (TMC_OFF_*) */
  TMC_W_FAIL_MS,         /* tick of that failure */
  TMC_W_OFF_MS,          /* tick of the LVGL disable */
  TMC_W_OFF_PHASE,       /* AMS phase at the LVGL disable | Service Changed stops (24) */
  TMC_W_NOTIFIES,        /* EU notifications on our link */
  TMC_W_NOTIFY_DROPPED,  /* dropped: stopped or disabled */
  TMC_W_PARSE_ERRORS,
  TMC_W_IGNORED,         /* parsed, nothing to apply */
  TMC_W_APPLIED,
  TMC_W_SENT_STATE,      /* TMN1 records sent, by kind: STATE, TITLE, ARTIST, ALBUM, TRACK */
  TMC_W_SENT_TITLE, TMC_W_SENT_ARTIST, TMC_W_SENT_ALBUM, TMC_W_SENT_TRACK,
  TMC_W_SEND_FAILS,      /* record sends the link refused */
  TMC_W_SNAPSHOT_BUSY,   /* ticks a snapshot read met a write in progress */
  TMC_W_READS,           /* counter pages served */
  TMC_W_NOW_MS,          /* tick at this read */
  TMC_W_CLAIMED,         /* events ours (AMS core) */
  TMC_W_SWITCH_GEN,      /* the switch record's generation */
  /* Appended in TMG24; never renumber. */
  TMC_W_RESULT_MS,       /* tick of the AMS result that ended the last search (0: none yet) */
  TMC_W_SEARCH_PASSED,   /* discover events on our link passed to ANCS while SEARCH (16) | our leading completion passed while ANCS was busy (from TMG27 only one with status 0), in SEARCH or after the busy stop (8; not a subset of the first count) | status of the claimed completion before our result (0xff: none) */
  /* Appended in TMG24, the step latencies; deltas in ms, saturating at 0xffff, which also means "not yet". */
  TMC_W_SUBSCRIBE_MS,    /* tick when our subscribe call returned (0: none yet) */
  TMC_W_DONE_DELTAS,     /* subscribe completion - subscribe call (16) | track write completion - subscribe completion (16) */
  TMC_W_PLAYER_OVERDUE,  /* player write completion - track write completion (16) | steps marked overdue this boot (8, saturating) | phase of the last (8) */
  TMC_W_OVERDUE_MS,      /* tick of the last overdue mark (0: none) */
  TMC_W_BAD_FIRST = 44, TMC_W_BAD_LAST, TMC_W_BAD_LAST_MS,
  TMC_W_LINK_FAIL,       /* from 1.0.7.22.2 (0 before): the last setup step that was refused or failed, which ended music on that link only (TMC_FAIL_*) | phase then | GATT status or low byte of the call's return | links that ended so since boot (8, saturating) */
  /* Appended in TMG24 (the resume after a Service Changed pause); never renumber. Counts saturate here for display only. */
  TMC_W_RESUMES = 48,    /* resumes started this boot (16) | resumes whose chain ended in READY (16); the difference failed */
  TMC_W_RESUME_MS,       /* tick of the last resume (0: none) */
  TMC_W_PAUSE_MS,        /* tick of the last Service Changed pause (0: none) */
  TMC_W_RESUME_BLOCKED,  /* last refused check's TMC_RB_* bits | times the refusal reason changed (8) | phase at the last pause | resumes on this link since READY */
  /* Appended in TMG25 (remote commands, TMQ1 op 3); never renumber. Counts saturate here for display only. */
  TMC_W_RC = 52,         /* Remote Command handle on this link (16, 0 none) | its lookup status (8) | its subscribe status (8): the completion's, or the return of a subscribe call refused at once (0 and 0xff read 0xfe). Both 0xff: not yet on this link */
  TMC_W_RC_LIST,         /* supported-command mask (16) | list known on this link (8) | Remote Command notifications (8) */
  TMC_W_RC_COUNTS,       /* writes issued (8) | their completions (8) | commands answered without a write the iPhone saw: stale, not ready, unsupported, busy, an older id, a refused call (8; a refused call is also in the first count) | completions with a non-zero status (8) */
  TMC_W_RC_LAST,         /* last completion status (8) | last hand-off, post to the control thread in ms (8) | last write to completion in ms (16) */
  /* Appended for the music wake-up measurement; never
   * renumber. Read-only counts since boot: read at the start and the end of a run and subtract. The 16-bit halves saturate
   * at 0xffff (a run that starts with one there needs a restart first); the full words wrap. */
  TMC_W_EU_KINDS = 56,   /* Entity Update notifications on our link, by the raw bytes: Track entity (16) | Player PlaybackInfo (16); the rest of TMC_W_NOTIFIES is other attributes or too short */
  TMC_W_EU_SAME,         /* of those, applied and nothing changed: Track (16) | PlaybackInfo with the same state, rate and player presence, only elapsed (16) */
  TMC_W_EU_GROUPS,       /* AMS notifications on our link (Entity Update or Remote Command) TMC_GROUP_MS or more after the previous one */
  TMC_W_ANCS_EVENTS,     /* ANCS's own events on our link, passed to stock while the words are ours: notifications (16) | write completions (16) */
  TMC_W_UPLINK,          /* LVGL ticks that sent at least one TMN1 record, over any link (16) | of those, sent over BLE TMC_LINK_IDLE_MS or more after the previous one over BLE (16) */
  TMC_W_UPLINK_FAST_MS,  /* ms of the union of the TMC_LINK_IDLE_MS windows after each tick that sent over BLE (counted in full when the window opens) */
  TMC_W_DARK_TICKS,      /* lock ticks (media_tick) that saw the screen off */
  TMC_W_DARK_MS,         /* ms between two consecutive lock ticks that both saw the screen off, summed */
  TMC_WORDS,
  TMC_WORDS_PER_PAGE = 4,
  TMC_PAGES = (TMC_WORDS + TMC_WORDS_PER_PAGE - 1) / TMC_WORDS_PER_PAGE
};
/* The wake-up words' two spans: notifications closer than TMC_GROUP_MS share a group (a guess at one wake-up of the AP's
 * client thread, not a measured one); TMC_LINK_IDLE_MS is the quiet time after which stock relaxes the RNLink GATT link to
 * its slower interval, so a send after that much quiet may wake the link up again.
 * Only traffic over BLE restarts that time, sent or received. While the iPhone's iAP2 session is open stock sends over
 * Bluetooth Classic, so a run whose sends all went that way adds to the low half of TMC_W_UPLINK only: that says nothing
 * about the Classic link.
 * Opening the phone's Music page to read the words makes the glasses send the feed again: one tick more in each read, and
 * over BLE also one send after quiet and TMC_LINK_IDLE_MS. Subtract them once per run. */
enum { TMC_GROUP_MS = 1000, TMC_LINK_IDLE_MS = 30000 };
enum { TMC_INSTALL_NONE = 0, TMC_INSTALL_DONE = 1, TMC_INSTALL_REFUSED_LITERALS = 2, TMC_INSTALL_REFUSED_WORDS = 3 };
enum { TMC_BLOCK_STATUS = 1u, TMC_BLOCK_PHASE = 2u, TMC_BLOCK_EVIDENCE = 4u, TMC_BLOCK_BUSY = 8u, TMC_BLOCK_DISABLED = 16u };
/* Why the last resume check did not fire: the ANCS completion's status; ANCS's +5 not 0; ours still
 * pending; under 5 s since this link's last resume; 3 resumes on this link without READY; 32 resumes this boot that did not
 * reach READY; a SEARCH-phase pause (no EU); disabled. */
enum { TMC_RB_STATUS = 1u, TMC_RB_BUSY = 2u, TMC_RB_PENDING = 4u, TMC_RB_SPACING = 8u, TMC_RB_BOUND = 16u, TMC_RB_CAP = 32u,
       TMC_RB_NO_EU = 64u, TMC_RB_DISABLED = 128u };
/* TMC_FAIL_DISCOVER_CALL and TMC_FAIL_SEARCH come from TMG26 and older only: from TMG27 a failed search is no failure for the boot. */
enum { TMC_FAIL_NONE = 0, TMC_FAIL_DISCOVER_CALL, TMC_FAIL_SEARCH, TMC_FAIL_SUBSCRIBE_CALL, TMC_FAIL_TRACK_CALL, TMC_FAIL_PLAYER_CALL,
       TMC_FAIL_SUBSCRIBE_DONE, TMC_FAIL_TRACK_DONE, TMC_FAIL_PLAYER_DONE, TMC_FAIL_UNEXPECTED,
       TMC_FAIL_EU_FIND };   /* appended (never renumber): the Entity Update lookup missed or gave handle 0 */
enum { TMC_OFF_NONE = 0, TMC_OFF_DEADLINE, TMC_OFF_ANCHOR, TMC_OFF_SWITCH };
enum { TMR_OK = 0, TMR_BLOCKED = 1, TMR_INVALID = 2, TMR_STORAGE = 3, TMR_UNAVAILABLE = 4 };
/* Op 3 results (TMR_OK: the probe was answered, or the iPhone accepted the write: "the command has been successfully
 * forwarded to the active media player", which does not say the player acted on it):
 *   TMR_STALE         not written: the glasses' control thread did not take it within TMR_RC_STALE_MS, or a newer command
 *                     took its place (status 0xff); or the request is one of the last 8 the glasses posted and not the
 *                     newest answered one (status TMR_STALE_OLDER): it had its own reply and is never written again
 *   TMR_NOT_READY     not written: AMS is not running on this link or has no Remote Command (status: TMR_WHY_* bits)
 *   TMR_WRITE_FAILED  the iPhone answered the write with an ATT error (status: the write status), or the call refused it at once (status: the low byte of the call's return)
 *   TMR_UNSUPPORTED   not written: the iPhone's list of supported commands is known, not empty, and lacks this one
 *   TMR_NO_ANSWER     written (or being written), no answer within TMR_RC_REPLY_MS: it may still act
 *   TMR_BUSY          not written: an earlier command still waits for the iPhone's answer
 *   TMR_LATE          the second reply of a TMR_NO_ANSWER request, sent once (a retry of the newest request gets its
 *                     last reply again, as always): its outcome came after the reply. Status 0: the iPhone accepted the
 *                     write. Otherwise it did not act: the write status, the low byte of the call's return, or 0xff when the
 *                     control thread did not write it after all. Not sent when the link dropped first or a newer command
 *                     was posted first; the player's state comes, as always, with the next Entity Update */
enum { TMR_STALE = 5, TMR_NOT_READY = 6, TMR_WRITE_FAILED = 7, TMR_UNSUPPORTED = 8, TMR_NO_ANSWER = 9, TMR_BUSY = 10, TMR_LATE = 11,
       TMR_RESULT_LAST = TMR_LATE };
enum { TMR_STALE_OLDER = 0xfe };   /* TMR_STALE's status for an older request sent again */
enum { TMR_RC_FOUND = 1u, TMR_RC_LIST = 2u };   /* op 3 flags: a Remote Command handle on this link; its supported list is known */
enum { TMR_WHY_INSTALL = 1u, TMR_WHY_DISABLED = 2u, TMR_WHY_PHASE = 4u, TMR_WHY_NO_RC = 8u, TMR_WHY_LINK = 16u, TMR_WHY_POST = 32u,
       TMR_WHY_LOCK = 64u };   /* not installed; off this boot; AMS not READY; no Remote Command; the link changed or ANCS is busy; the post failed; the lock failed */
enum { TMR_RC_STALE_MS = 1000, TMR_RC_REPLY_MS = 1000 };   /* the stale bound of a queued command; the latest reply after a post */
enum {
  TMR_LIVE_OFF = 0,        /* switch off, or not installed */
  TMR_LIVE_WAITING = 1,    /* switch on, the boot guard has not decided "on" yet */
  TMR_LIVE_INSTALLED = 2,  /* installed, AMS not running on the current link */
  TMR_LIVE_RUNNING = 3,    /* AMS subscribed on the current link */
  TMR_LIVE_RESTART = 4,    /* disabled this boot (an unexpected completion or a displaced anchor; before 1.0.7.22.2 also a refused or failed step, before TMG25 also the switch): "on" applies after the next restart */
  TMR_LIVE_REFUSED = 5,    /* the five stock words did not match: never installed on this firmware */
  TMR_LIVE_LAST = TMR_LIVE_REFUSED
};
/* command and origin are op 3's (bytes 6 and 7); on is ops 0 to 2's byte 6. */
typedef struct { uint32_t request; uint8_t op, on, command, origin; } TMQCommand;
/* command, origin, status, flags and supported are op 3's; on is ops 0 and 1's byte 6. */
typedef struct { uint32_t request; uint8_t op, on, result, live, command, origin, status, flags; uint16_t supported; } TMRReply;
typedef struct { uint32_t request; uint8_t page, pages; uint32_t words[TMC_WORDS_PER_PAGE]; } TMCPage;

uint32_t tmn_crc(const uint8_t *, size_t);
bool tmn_encode(uint8_t out[32], const TMNRecord *);
bool tmn_decode(const uint8_t *, size_t, TMNRecord *);
/* Pages a field of n bytes needs (0 for an empty field). */
unsigned tmn_pages(size_t n);
/* The business-15 PB for one TMN1 record; returns its length, or 0 when cap is too small. */
size_t tmn_uplink(uint8_t *out, size_t cap, const uint8_t raw[32]);
bool tmn_unuplink(const uint8_t *, size_t, uint8_t raw[32]);

void tmq_encode(uint8_t out[32], const TMQCommand *);
bool tmq_decode(const uint8_t *, size_t, TMQCommand *);
void tmr_encode(uint8_t out[32], const TMRReply *);
bool tmr_decode(const uint8_t *, size_t, TMRReply *);
void tmc_encode(uint8_t out[32], const TMCPage *);
bool tmc_decode(const uint8_t *, size_t, TMCPage *);
size_t tms_carrier(uint8_t out[74], const uint8_t raw[32], bool reply);
bool tms_uncarrier(const uint8_t *, size_t, uint8_t raw[32], bool reply);
#endif
