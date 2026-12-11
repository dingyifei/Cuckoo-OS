#ifndef TIO_MEDIA_PARSE_H
#define TIO_MEDIA_PARSE_H
/* AMS Entity Update parser (DESIGN-v2.1.md §7). Pure: no stock call, no allocation, no libc float, no .data or .bss.
 * An Entity Update value is EntityID, AttributeID, Flags, Value...
 *   Track (EntityID 2): Artist 0, Album 1, Title 2, Duration 3 (decimal seconds, e.g. "215.379").
 *   Player (EntityID 0): PlaybackInfo 1, "state,rate,elapsed" (e.g. "1,1.0,42.125").
 * Anything else is ignored; a malformed update changes nothing. Text keeps the longest valid UTF-8 prefix of the whole
 * value, cut to the field size on a character boundary; Flags bit 0 (the phone truncated it) or our cut sets the
 * field's truncated bit. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "media_codec.h"

enum { TMP_IGNORED = 0, TMP_TRACK = 1, TMP_STATE = 2, TMP_BAD = 3 };

typedef struct {
  uint32_t track_generation;              /* advances when title, artist, album or duration changes */
  char title[TMN_TITLE_BYTES], artist[TMN_ARTIST_BYTES], album[TMN_ALBUM_BYTES];
  uint8_t title_len, artist_len, album_len, truncated;
  uint32_t duration_ms;
  uint8_t play; int16_t rate100; uint32_t elapsed_ms, elapsed_tick;  /* elapsed at elapsed_tick (ms clock) */
  bool have_state;
} TMPSnapshot;

/* Longest valid UTF-8 prefix of p[0..n): overlong forms, surrogates, code points above U+10FFFF and stray or missing
 * continuation bytes end it. */
size_t tmp_utf8_prefix(const uint8_t *p, size_t n);
/* That prefix, further cut to at most cap bytes on a character boundary. */
size_t tmp_utf8_fit(const uint8_t *p, size_t n, size_t cap);
/* Decimal "123", "123.4567" or "-1.5" to thousandths, rounding toward zero; false on anything else or overflow. */
bool tmp_milli(const char *p, size_t n, int32_t *out);
/* Apply one Entity Update value to the snapshot; now_ms stamps PlaybackInfo. Returns TMP_*. */
unsigned tmp_apply(TMPSnapshot *, const uint8_t *value, size_t len, uint32_t now_ms);
/* Text-free description of a rejected update: entity, attribute, length, reason/field/flags. */
uint32_t tmp_reject_code(const uint8_t *value, size_t len);
/* elapsed extrapolated to now_ms: elapsed + rate x (now - tick), clamped at 0 and at UINT32_MAX. */
uint32_t tmp_elapsed_at(const TMPSnapshot *, uint32_t now_ms);
#endif
