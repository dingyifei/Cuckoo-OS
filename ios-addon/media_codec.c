#include "media_codec.h"
#include <string.h>

static uint32_t get32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static void put32(uint8_t *p, uint32_t v) { for (unsigned i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (8 * i)); }
static bool zero(const uint8_t *p, unsigned from, unsigned to) { for (unsigned i = from; i < to; i++) if (p[i]) return false; return true; }

uint32_t tmn_crc(const uint8_t *p, size_t n) {
  uint32_t c = ~0u;
  for (size_t i = 0; i < n; i++) { c ^= p[i]; for (unsigned b = 0; b < 8; b++) c = (c >> 1) ^ (0xedb88320u & (0u - (c & 1u))); }
  return ~c;
}

unsigned tmn_pages(size_t n) { return (unsigned)((n + TMN_PAGE_BYTES - 1) / TMN_PAGE_BYTES); }

static unsigned page_cap(unsigned kind) { return kind == TMN_TITLE ? TMN_TITLE_PAGES : TMN_TEXT_PAGES; }

/* One rule set for both directions: a record tmn_encode accepts is exactly one tmn_decode returns. */
static bool valid(const TMNRecord *r) {
  switch (r->kind) {
  case TMN_STATE:
    return !r->page && r->pages == 1 && r->play <= TMN_PLAY_FORWARD && !(r->flags & ~TMN_F_STOPPED);
  case TMN_TRACK:
    return !r->page && r->pages == 1 && r->text_pages[0] <= TMN_TITLE_PAGES && r->text_pages[1] <= TMN_TEXT_PAGES &&
           r->text_pages[2] <= TMN_TEXT_PAGES && !(r->truncated & ~7u);
  case TMN_TITLE: case TMN_ARTIST: case TMN_ALBUM:
    return r->pages && r->pages <= page_cap(r->kind) && r->page < r->pages;
  default:
    return false;
  }
}

bool tmn_encode(uint8_t out[32], const TMNRecord *r) {
  if (!out || !r || !valid(r)) return false;
  memset(out, 0, 32); memcpy(out, "TMN1", 4); out[4] = 1; out[5] = r->kind; out[6] = r->page; out[7] = r->pages;
  put32(out + 8, r->generation);
  if (r->kind == TMN_STATE) {
    put32(out + 12, r->elapsed_ms); uint16_t rate = (uint16_t)r->rate100; out[16] = (uint8_t)rate; out[17] = (uint8_t)(rate >> 8);
    out[18] = r->play; out[19] = r->flags;
  } else if (r->kind == TMN_TRACK) {
    put32(out + 12, r->duration_ms); memcpy(out + 16, r->text_pages, 3); out[19] = r->truncated;
  } else {
    memcpy(out + 12, r->text, TMN_PAGE_BYTES);
  }
  put32(out + 28, tmn_crc(out, 28));
  return true;
}

bool tmn_decode(const uint8_t *p, size_t n, TMNRecord *out) {
  if (!p || !out || n != 32 || memcmp(p, "TMN1", 4) || p[4] != 1 || get32(p + 28) != tmn_crc(p, 28)) return false;
  TMNRecord r; memset(&r, 0, sizeof r);
  r.kind = p[5]; r.page = p[6]; r.pages = p[7]; r.generation = get32(p + 8);
  if (r.kind == TMN_STATE) {
    if (!zero(p, 20, 28)) return false;
    r.elapsed_ms = get32(p + 12); r.rate100 = (int16_t)(uint16_t)(p[16] | p[17] << 8); r.play = p[18]; r.flags = p[19];
  } else if (r.kind == TMN_TRACK) {
    if (!zero(p, 20, 28)) return false;
    r.duration_ms = get32(p + 12); memcpy(r.text_pages, p + 16, 3); r.truncated = p[19];
  } else {
    memcpy(r.text, p + 12, TMN_PAGE_BYTES);
  }
  if (!valid(&r)) return false;
  *out = r;
  return true;
}

static const char up_prefix[] = "{\"cmd\":\"turbo_media_v1\",\"payload\":{\"data\":\"", up_suffix[] = "\"}}";
enum { UP_JSON = sizeof up_prefix - 1 + 64 + sizeof up_suffix - 1 };
_Static_assert(UP_JSON < 128, "one-byte PB length");
static const uint8_t up_head[] = {8, 1, 16, 6, 26, UP_JSON};
static const char hexd[] = "0123456789abcdef";
static int nib(uint8_t c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1; }
static bool unhex(const uint8_t *p, uint8_t raw[32]) {
  uint8_t d[32];
  for (unsigned i = 0; i < 32; i++) { int a = nib(p[2 * i]), b = nib(p[2 * i + 1]); if (a < 0 || b < 0) return false; d[i] = (uint8_t)(a << 4 | b); }
  memcpy(raw, d, 32);
  return true;
}

size_t tmn_uplink(uint8_t *out, size_t cap, const uint8_t raw[32]) {
  size_t need = sizeof up_head + UP_JSON;
  if (!out || !raw || cap < need) return 0;
  size_t pos = 0;
  memcpy(out, up_head, sizeof up_head); pos += sizeof up_head;
  memcpy(out + pos, up_prefix, sizeof up_prefix - 1); pos += sizeof up_prefix - 1;
  for (unsigned i = 0; i < 32; i++) { out[pos++] = (uint8_t)hexd[raw[i] >> 4]; out[pos++] = (uint8_t)hexd[raw[i] & 15]; }
  memcpy(out + pos, up_suffix, sizeof up_suffix - 1); pos += sizeof up_suffix - 1;
  return pos;
}

bool tmn_unuplink(const uint8_t *p, size_t n, uint8_t raw[32]) {
  size_t pre = sizeof up_head + sizeof up_prefix - 1;
  if (!p || !raw || n != sizeof up_head + UP_JSON || memcmp(p, up_head, sizeof up_head) ||
      memcmp(p + sizeof up_head, up_prefix, sizeof up_prefix - 1) || memcmp(p + pre + 64, up_suffix, sizeof up_suffix - 1)) return false;
  return unhex(p + pre, raw);
}

static bool base(const uint8_t *p, size_t n, const char *magic) {
  return p && n == 32 && !memcmp(p, magic, 4) && p[4] == 1 && p[5] <= TMQ_SET && p[6] <= 1 && get32(p + 8) &&
         get32(p + 28) == tmn_crc(p, 28);
}

/* Op 3 (TMG25): a RemoteCommandID 0..TMQ_RC_LAST with a known origin, or the probe with origin 0. */
static bool remote_command(uint8_t command, uint8_t origin) {
  return command == TMQ_RC_PROBE ? !origin : command <= TMQ_RC_LAST && (origin == TMQ_FROM_PHONE || origin == TMQ_FROM_LENS);
}
static bool remote(const uint8_t *p, size_t n, const char *magic) {
  return p && n == 32 && !memcmp(p, magic, 4) && p[4] == 1 && p[5] == TMQ_REMOTE && get32(p + 8) && get32(p + 28) == tmn_crc(p, 28);
}

void tmq_encode(uint8_t out[32], const TMQCommand *q) {
  memset(out, 0, 32); memcpy(out, "TMQ1", 4); out[4] = 1; out[5] = q->op; put32(out + 8, q->request);
  if (q->op == TMQ_REMOTE) { out[6] = q->command; out[7] = q->origin; } else out[6] = q->on;
  put32(out + 28, tmn_crc(out, 28));
}
bool tmq_decode(const uint8_t *p, size_t n, TMQCommand *q) {
  if (q && remote(p, n, "TMQ1")) {   /* op 3: byte 6 the command, byte 7 the origin */
    if (!remote_command(p[6], p[7]) || !zero(p, 12, 28)) return false;
    *q = (TMQCommand){.request = get32(p + 8), .op = TMQ_REMOTE, .command = p[6], .origin = p[7]};
    return true;
  }
  /* op 2 (counters) carries its page index in byte 6; base() keeps ops 0 and 1, so it is checked on its own. */
  bool counters = p && n == 32 && !memcmp(p, "TMQ1", 4) && p[4] == 1 && p[5] == TMQ_COUNTERS && p[6] < TMC_PAGES && get32(p + 8) &&
                  get32(p + 28) == tmn_crc(p, 28);
  if (!q || !(counters || base(p, n, "TMQ1")) || p[7] || !zero(p, 12, 28) || (p[5] == TMQ_QUERY && p[6])) return false;
  *q = (TMQCommand){.request = get32(p + 8), .op = p[5], .on = p[6]};
  return true;
}
void tmr_encode(uint8_t out[32], const TMRReply *r) {
  memset(out, 0, 32); memcpy(out, "TMR1", 4); out[4] = 1; out[5] = r->op; out[6] = r->op == TMQ_REMOTE ? r->command : r->on;
  out[7] = r->result; put32(out + 8, r->request); out[12] = r->live;
  if (r->op == TMQ_REMOTE) { out[13] = r->origin; out[14] = r->status; out[15] = r->flags; out[16] = (uint8_t)r->supported; out[17] = (uint8_t)(r->supported >> 8); }
  put32(out + 28, tmn_crc(out, 28));
}
bool tmr_decode(const uint8_t *p, size_t n, TMRReply *r) {
  if (r && remote(p, n, "TMR1")) {   /* op 3: the reply layout of the header comment */
    uint16_t supported = (uint16_t)(p[16] | p[17] << 8);
    if (!remote_command(p[6], p[13]) || p[7] > TMR_RESULT_LAST || p[12] > TMR_LIVE_LAST || (p[15] & ~(TMR_RC_FOUND | TMR_RC_LIST)) ||
        supported >> (TMQ_RC_LAST + 1) || !zero(p, 18, 28)) return false;
    *r = (TMRReply){.request = get32(p + 8), .op = TMQ_REMOTE, .result = p[7], .live = p[12], .command = p[6], .origin = p[13],
                    .status = p[14], .flags = p[15], .supported = supported};
    return true;
  }
  if (!r || !base(p, n, "TMR1") || p[7] > TMR_UNAVAILABLE || p[12] > TMR_LIVE_LAST || !zero(p, 13, 28)) return false;
  *r = (TMRReply){.request = get32(p + 8), .op = p[5], .on = p[6], .result = p[7], .live = p[12]};
  return true;
}

void tmc_encode(uint8_t out[32], const TMCPage *c) {
  memset(out, 0, 32); memcpy(out, "TMC1", 4); out[4] = 1; out[5] = c->page; out[6] = c->pages; put32(out + 8, c->request);
  for (unsigned i = 0; i < TMC_WORDS_PER_PAGE; i++) put32(out + 12 + 4 * i, c->words[i]);
  put32(out + 28, tmn_crc(out, 28));
}
bool tmc_decode(const uint8_t *p, size_t n, TMCPage *c) {
  if (!c || !p || n != 32 || memcmp(p, "TMC1", 4) || p[4] != 1 || !p[6] || p[5] >= p[6] || p[7] || !get32(p + 8) ||
      get32(p + 28) != tmn_crc(p, 28)) return false;
  c->request = get32(p + 8); c->page = p[5]; c->pages = p[6];
  for (unsigned i = 0; i < TMC_WORDS_PER_PAGE; i++) c->words[i] = get32(p + 12 + 4 * i);
  return true;
}

static const uint8_t car_head[] = {8, 1, 16, 127, 26, 68};
size_t tms_carrier(uint8_t out[74], const uint8_t raw[32], bool reply) {
  memcpy(out, car_head, 6); memcpy(out + 6, reply ? "TMR:" : "TMS:", 4);
  for (unsigned i = 0; i < 32; i++) { out[10 + 2 * i] = (uint8_t)hexd[raw[i] >> 4]; out[11 + 2 * i] = (uint8_t)hexd[raw[i] & 15]; }
  return 74;
}
bool tms_uncarrier(const uint8_t *p, size_t n, uint8_t raw[32], bool reply) {
  if (!p || !raw || n != 74 || memcmp(p, car_head, 6) || memcmp(p + 6, reply ? "TMR:" : "TMS:", 4)) return false;
  return unhex(p + 10, raw);
}
