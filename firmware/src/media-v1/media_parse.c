#include "media_parse.h"
#include <string.h>

/* Length of the valid UTF-8 character at p (n bytes left), or 0 when it is invalid or incomplete. */
static size_t char_len(const uint8_t *p, size_t n) {
  uint8_t c = p[0];
  if (c < 0x80) return 1;
  size_t len; uint32_t cp, min;
  if (c >= 0xc2 && c <= 0xdf) { len = 2; cp = c & 0x1fu; min = 0x80; }
  else if ((c & 0xf0) == 0xe0) { len = 3; cp = c & 0x0fu; min = 0x800; }
  else if (c >= 0xf0 && c <= 0xf4) { len = 4; cp = c & 0x07u; min = 0x10000; }
  else return 0;                                           /* 0x80..0xc1 (stray or overlong lead), 0xf5..0xff */
  if (n < len) return 0;
  for (size_t i = 1; i < len; i++) { if ((p[i] & 0xc0) != 0x80) return 0; cp = cp << 6 | (p[i] & 0x3fu); }
  if (cp < min || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff)) return 0;
  return len;
}

size_t tmp_utf8_prefix(const uint8_t *p, size_t n) { return tmp_utf8_fit(p, n, n); }

size_t tmp_utf8_fit(const uint8_t *p, size_t n, size_t cap) {
  size_t i = 0;
  if (!p) return 0;
  while (i < n) {
    size_t k = char_len(p + i, n - i);
    if (!k || i + k > cap) break;
    if (p[i] == 0) break;                                    /* a NUL ends the text: the wire uses NUL as padding */
    i += k;
  }
  return i;
}

bool tmp_milli(const char *p, size_t n, int32_t *out) {
  if (!p || !out || !n) return false;
  size_t i = 0; bool neg = false;
  if (p[0] == '-') { neg = true; i = 1; }
  if (i >= n || p[i] < '0' || p[i] > '9') return false;
  int64_t v = 0;
  for (; i < n && p[i] >= '0' && p[i] <= '9'; i++) { v = v * 10 + (p[i] - '0'); if (v > 2147483) return false; }
  v *= 1000;
  if (i < n && p[i] == '.') {
    i++;
    if (i >= n || p[i] < '0' || p[i] > '9') return false;
    int32_t scale = 100;
    for (; i < n && p[i] >= '0' && p[i] <= '9'; i++) { if (scale) { v += (p[i] - '0') * scale; scale /= 10; } }
  }
  if (i != n || v > INT32_MAX) return false;
  *out = (int32_t)(neg ? -v : v);
  return true;
}

/* Text attribute into one field; returns true when the field's bytes or truncated bit changed. */
static bool set_text(char *field, uint8_t *len, size_t cap, uint8_t *truncated, uint8_t bit, const uint8_t *v, size_t n, bool phone_cut) {
  size_t keep = tmp_utf8_fit(v, n, cap);
  uint8_t tr = (uint8_t)((*truncated & ~bit) | ((phone_cut || keep < n) ? bit : 0));
  if (keep == *len && !memcmp(field, v, keep) && tr == *truncated) return false;
  memset(field, 0, cap); memcpy(field, v, keep); *len = (uint8_t)keep; *truncated = tr;
  return true;
}

/* Split "a,b,c" into three fields. */
static bool three(const char *p, size_t n, const char *f[3], size_t l[3]) {
  size_t start = 0, k = 0;
  for (size_t i = 0; i <= n; i++) {
    if (i == n || p[i] == ',') { if (k == 3) return false; f[k] = p + start; l[k] = i - start; k++; start = i + 1; }
  }
  return k == 3;
}

unsigned tmp_apply(TMPSnapshot *s, const uint8_t *v, size_t len, uint32_t now_ms) {
  if (!s || !v || len < 3) return TMP_BAD;
  uint8_t entity = v[0], attr = v[1], flags = v[2];
  const uint8_t *val = v + 3; size_t n = len - 3;
  bool cut = flags & 1u;
  if (entity == 2) {
    bool changed = false;
    if (attr == 0) changed = set_text(s->artist, &s->artist_len, TMN_ARTIST_BYTES, &s->truncated, TMN_TRUNC_ARTIST, val, n, cut);
    else if (attr == 1) changed = set_text(s->album, &s->album_len, TMN_ALBUM_BYTES, &s->truncated, TMN_TRUNC_ALBUM, val, n, cut);
    else if (attr == 2) changed = set_text(s->title, &s->title_len, TMN_TITLE_BYTES, &s->truncated, TMN_TRUNC_TITLE, val, n, cut);
    else if (attr == 3) {
      int32_t ms;
      if (!n) ms = 0;                                        /* empty: unknown */
      else if (!tmp_milli((const char *)val, n, &ms) || ms < 0) return TMP_BAD;
      changed = (uint32_t)ms != s->duration_ms; s->duration_ms = (uint32_t)ms;
    } else return TMP_IGNORED;
    if (changed) { s->track_generation++; if (!s->track_generation) s->track_generation = 1; }
    return TMP_TRACK;
  }
  if (entity == 0 && attr == 1) {
    const char *f[3]; size_t l[3]; int32_t state, rate, elapsed;
    if (!n) { s->have_state = false; return TMP_STATE; }     /* empty: no player */
    if (!three((const char *)val, n, f, l) || !tmp_milli(f[0], l[0], &state) || !tmp_milli(f[1], l[1], &rate) ||
        !tmp_milli(f[2], l[2], &elapsed)) return TMP_BAD;
    if (state < 0 || state > 3000 || state % 1000 || elapsed < 0 || rate < -327670 || rate > 327670) return TMP_BAD;
    s->play = (uint8_t)(state / 1000); s->rate100 = (int16_t)(rate / 10); s->elapsed_ms = (uint32_t)elapsed;
    s->elapsed_tick = now_ms; s->have_state = true;
    return TMP_STATE;
  }
  return TMP_IGNORED;
}

uint32_t tmp_elapsed_at(const TMPSnapshot *s, uint32_t now_ms) {
  if (!s || !s->have_state) return 0;
  /* No 64-bit division (the AP build has no libgcc helpers): whole hundreds and the remainder separately. */
  uint32_t dt = now_ms - s->elapsed_tick;
  int32_t rest = (int32_t)(dt % 100u) * s->rate100;           /* |rest| < 100 * 32768 */
  int64_t e = (int64_t)s->elapsed_ms + (int64_t)(dt / 100u) * s->rate100 + rest / 100;
  if (e < 0) return 0;
  if (e > (int64_t)UINT32_MAX) return UINT32_MAX;
  return (uint32_t)e;
}
