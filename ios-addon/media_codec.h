#ifndef TIO_MEDIA_CODEC_H
#define TIO_MEDIA_CODEC_H
/* TMG24 music from any app (decomp dirty/tmg24-music/DESIGN-v2.1.md §5, §6). Shared byte-identical with the phone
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

enum { TMQ_QUERY = 0, TMQ_SET = 1 };
enum { TMR_OK = 0, TMR_BLOCKED = 1, TMR_INVALID = 2, TMR_STORAGE = 3, TMR_UNAVAILABLE = 4 };
enum {
  TMR_LIVE_OFF = 0,        /* switch off, or not installed */
  TMR_LIVE_WAITING = 1,    /* switch on, the boot guard has not decided "on" yet */
  TMR_LIVE_INSTALLED = 2,  /* installed, AMS not running on the current link */
  TMR_LIVE_RUNNING = 3,    /* AMS subscribed on the current link */
  TMR_LIVE_RESTART = 4,    /* disabled this boot (failure or off): "on" applies after the next restart */
  TMR_LIVE_REFUSED = 5,    /* the five stock words did not match: never installed on this firmware */
  TMR_LIVE_LAST = TMR_LIVE_REFUSED
};
typedef struct { uint32_t request; uint8_t op, on; } TMQCommand;
typedef struct { uint32_t request; uint8_t op, on, result, live; } TMRReply;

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
size_t tms_carrier(uint8_t out[74], const uint8_t raw[32], bool reply);
bool tms_uncarrier(const uint8_t *, size_t, uint8_t raw[32], bool reply);
#endif
