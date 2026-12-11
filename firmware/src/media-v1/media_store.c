#include "media_store.h"
#include "media_codec.h"
#include <string.h>
static uint32_t get32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static void put32(uint8_t *p, uint32_t n) { for (unsigned i = 0; i < 4; i++) p[i] = (uint8_t)(n >> (8 * i)); }
void tms_file_encode(uint8_t *p, unsigned on, uint32_t generation) {
  if (!p) return;
  memset(p, 0, 20); memcpy(p, "TMS1", 4); p[4] = 1; p[5] = (uint8_t)on; put32(p + 8, generation); put32(p + 16, tmn_crc(p, 16));
}
bool tms_file_decode(const uint8_t *p, int n, TMSStored *out) {
  if (!p || !out || n != 20 || memcmp(p, "TMS1", 4) || p[4] != 1 || p[5] > 1 || p[6] || p[7] || !get32(p + 8) || get32(p + 12) ||
      get32(p + 16) != tmn_crc(p, 16)) return false;
  *out = (TMSStored){.generation = get32(p + 8), .readable = true, .on = p[5]};
  return true;
}
/* Default on (DESIGN-v2.2.md §F3): when both banks read 0 bytes, the switch reads on with generation 0; nothing is written
 * until the phone sets it. 0 bytes is a missing bank, or an empty one: a first-ever store torn by power loss leaves bank 0
 * empty, nothing reports it (the phone saw no reply, or only a storage failure if the read-back ran), and the next boot
 * reads on whatever that store was setting. Everything else below stays on the off side.
 * As tls_load: the newer valid bank by serial order; equal generations with different values, or a half-circle
 * apart, are ambiguous and read as off and unreadable. A bank whose read fails also makes the load off and unreadable: the
 * other bank may be the older one, so its value is not the user's last choice. tms_store refuses an unreadable load. A read
 * error can clear at a later load; ambiguous banks would not, but the firmware never writes them (each store writes the
 * next generation to the other bank, and a torn write fails the CRC). */
TMSStored tms_load(const TMSIO *io) {
  TMSStored s = {.bank = 1, .readable = true, .on = 0};
  if (!io || !io->read) { s.readable = false; return s; }
  TMSStored banks[2]; bool valid[2] = {false, false}; uint8_t raw[21]; unsigned none = 0;
  for (unsigned b = 0; b < 2; b++) {
    int n = io->read(io->ctx, b, raw, sizeof raw);
    if (n < 0) s.readable = false;
    if (n == 0) none++;
    valid[b] = n >= 0 && tms_file_decode(raw, n, &banks[b]);
    if (valid[b]) banks[b].bank = b;
  }
  if (none == 2) { s.on = 1; return s; }                         /* never stored (or a torn first store): on, generation 0 */
  unsigned chosen = valid[0] ? 0 : 1;
  if (!valid[chosen]) return s;
  if (valid[0] && valid[1]) {
    uint32_t d = banks[0].generation - banks[1].generation;
    if (d == 0) { if (banks[0].on != banks[1].on) return (TMSStored){.bank = 1, .readable = false}; chosen = 0; }
    else if (d == 0x80000000u) return (TMSStored){.bank = 1, .readable = false};
    else chosen = d < 0x80000000u ? 0 : 1;
  }
  bool readable = s.readable; s = banks[chosen]; s.readable = readable;
  if (!readable) s.on = 0;
  return s;
}
bool tms_store(const TMSIO *io, TMSStored *s, unsigned on) {
  if (!io || !io->write || !s || !s->readable || on > 1) return false;
  if (s->generation && s->on == on) return true;
  uint32_t generation = s->generation + 1; if (!generation) generation = 1;
  unsigned bank = s->bank ^ 1u; if (bank > 1) return false;
  uint8_t raw[20]; tms_file_encode(raw, on, generation);
  bool wrote = io->write(io->ctx, bank, raw, sizeof raw);
  TMSStored latest = tms_load(io);
  if (!latest.readable) { s->readable = false; return false; }
  *s = latest;
  return wrote && s->generation == generation && s->bank == bank && s->on == on;
}
