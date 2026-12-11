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

static size_t trimmed(const char *p, size_t n) {
  while (n && (!p[n-1] || p[n-1]==' ' || (p[n-1]>='\t' && p[n-1]<='\r'))) n--;
  return n;
}
static bool digit(char c) { return c >= '0' && c <= '9'; }

/* Decimal with an optional exponent. Move the decimal point by counting digits, then take only
 * the whole part at the requested scale. A huge exponent never causes a huge padding loop. */
static bool scaled(const char *p, size_t n, unsigned places, bool *negative, uint32_t *out) {
  size_t i=0;
  *negative=n && p[0]=='-';
  if (n && (*negative || p[0]=='+')) i++;
  size_t start=i;
  while (i<n && digit(p[i])) i++;
  if (i==start) return false;
  size_t take=i-start+places;
  if (i<n && p[i]=='.') { i++; while (i<n && digit(p[i])) i++; }
  size_t end=i;
  if (i<n && (p[i]=='e' || p[i]=='E')) {
    i++; bool minus=i<n && p[i]=='-';
    if (i<n && (minus || p[i]=='+')) i++;
    if (i==n || !digit(p[i])) return false;
    size_t exponent=0;
    while (i<n && digit(p[i])) {
      unsigned d=p[i++]-'0';
      exponent=exponent>(SIZE_MAX-d)/10 ? SIZE_MAX : exponent*10+d;
    }
    if (minus) take=exponent>=take ? 0 : take-exponent;
    else take=exponent>SIZE_MAX-take ? SIZE_MAX : take+exponent;
  }
  if (i!=n) return false;
  uint32_t value=0;
  for (i=start;i<end && take;i++) {
    if (p[i]=='.') continue;
    unsigned d=p[i]-'0'; take--;
    if (value>(UINT32_MAX-d)/10) { *out=UINT32_MAX; return true; }
    value=value*10+d;
  }
  while (value && take--) {
    if (value>UINT32_MAX/10) { value=UINT32_MAX; break; }
    value*=10;
  }
  *out=value; return true;
}

static bool state_value(const char *p, size_t n, uint8_t *out) {
  size_t i=0; bool neg=n && p[0]=='-';
  if (n && (neg || p[0]=='+')) i++;
  if (i==n || !digit(p[i])) return false;
  unsigned v=0;
  while (i<n && digit(p[i])) { v=v*10+(p[i++]-'0'); if (v>3) return false; }
  if (i<n && p[i]=='.') { i++; while (i<n && p[i]=='0') i++; }
  if (i!=n || (neg && v)) return false;
  *out=(uint8_t)v; return true;
}

static bool unknown(const char *p, size_t n) {
  if (!n) return true;
  if (*p=='+' || *p=='-') { p++; n--; }
  const char *word=n==8?"infinity":n==3&&((p[0]|32)=='n')?"nan":"inf";
  for (size_t i=0;i<n;i++) if (!word[i] || (p[i]|32)!=word[i]) return false;
  return !word[n];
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
      bool neg; uint32_t ms;
      const char *p=(const char *)val;
      if (!scaled(p,trimmed(p,n),3,&neg,&ms) || neg) ms=0;
      changed = (uint32_t)ms != s->duration_ms; s->duration_ms = (uint32_t)ms;
    } else return TMP_IGNORED;
    if (changed) { s->track_generation++; if (!s->track_generation) s->track_generation = 1; }
    return TMP_TRACK;
  }
  if (entity == 0 && attr == 1) {
    const char *p=(const char *)val, *f[3]; size_t l[3]; uint8_t state;
    n=trimmed(p,n);
    if (!n) { s->have_state=false; return TMP_STATE; }
    if (!three(p,n,f,l)) return TMP_BAD;
    for (unsigned i=0;i<3;i++) l[i]=trimmed(f[i],l[i]);
    if (!l[0]) { s->have_state=false; return TMP_STATE; }
    if (!state_value(f[0],l[0],&state)) return TMP_BAD;
    uint32_t rate=0,elapsed=0; bool neg=false;
    if (!cut && !unknown(f[1],l[1]) && !scaled(f[1],l[1],2,&neg,&rate)) return TMP_BAD;
    if (rate>32767) rate=32767;
    int16_t signed_rate=neg?-(int16_t)rate:(int16_t)rate;
    if (cut || unknown(f[2],l[2])) signed_rate=0;
    else if (!scaled(f[2],l[2],3,&neg,&elapsed)) return TMP_BAD;
    else if (neg) elapsed=0;
    s->play=state; s->rate100=signed_rate; s->elapsed_ms=elapsed;
    s->elapsed_tick = now_ms; s->have_state = true;
    return TMP_STATE;
  }
  return TMP_IGNORED;
}

uint32_t tmp_reject_code(const uint8_t *v, size_t len) {
  enum { HEADER_BYTES=3 };
  size_t n=len>HEADER_BYTES?len-HEADER_BYTES:0;
  unsigned reason=9,field=3,extra=0;
  if (len<3) reason=1;
  else if (v[0]==0 && v[1]==1) {
    const char *p=(const char *)(v+HEADER_BYTES), *f[3]; size_t l[3]; uint8_t state;
    if (!three(p,n,f,l)) {
      reason=2;
      unsigned commas=0;
      for (size_t i=0;i<n;i++) if (p[i]==',' && ++commas==3) { extra=128; break; }
    } else if (!state_value(f[0],trimmed(f[0],l[0]),&state)) { reason=12; field=0; }
    else {
      bool neg; uint32_t number;
      for (unsigned i=1;i<3;i++) {
        size_t k=trimmed(f[i],l[i]);
        if (!unknown(f[i],k) && !scaled(f[i],k,i+1,&neg,&number)) { field=i; break; }
      }
    }
  }
  unsigned detail=reason|(field<<4)|extra|(len>=3 && (v[2]&1)?64:0);
  return (len?v[0]:255u) | (len>1?v[1]:255u)<<8 | (uint32_t)(n>255?255:n)<<16 | (uint32_t)detail<<24;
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
