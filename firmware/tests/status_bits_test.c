/* The driver of status_bits_test.py, built once with the firmware's diagnostics.c and once with the phone's copy.
 * encode: one hex caps word per input line -> that status's wire bytes in hex, or "refused". decode: the reverse.
 * samples: replies with every field filled, one per line -> their wire bytes and then every field as name=value.
 * fields: one wire in hex per input line -> every field read from it, in the same form, or "refused". */
#include "diagnostics.h"
#include <stdio.h>
#include <string.h>

/* Every number of a TDSample but the two arrays, which show_fields adds. status_bits_test.py compares the names with the struct. */
#define FIELDS(X) \
  X(session) X(sequence) X(tick_ms) X(probe_ms) X(valid) X(build) X(event_count) X(events_lost) X(flags) X(kind) X(caps) \
  X(extension_valid) X(nand_total) X(nand_available) X(tile_generation) X(detent) X(language) X(language_source) \
  X(calibration_state) X(calibration_result) X(calibration_window) X(calibration_elapsed) X(calibration_samples) \
  X(calibration_net) X(calibration_absolute) X(calibration_sequence) X(settings_flags) \
  X(backup.flags) X(backup.bytes) X(backup.items) X(backup.members) X(backup.present) X(backup.missing) X(backup.failed) \
  X(backup.free_kib) X(backup.total_kib) X(backup.ms) X(wear.word) X(wear.status)

static void show_fields(const TDSample *s) {
#define SHOW(field) printf(" " #field "=%lld", (long long)s->field);
  FIELDS(SHOW)
  for (unsigned i = 0; i < TD_METRICS; i++) printf(" values[%u]=%lld", i, (long long)s->values[i]);
  for (unsigned i = 0; i < sizeof s->build_sha; i++) printf(" build_sha[%u]=%u", i, s->build_sha[i]);
  puts("");
}
static void show_wire(const uint8_t *wire) {
  for (unsigned i = 0; i < TD_WIRE_BYTES; i++) printf("%02x", wire[i]);
}
/* Three replies that the codec takes. No two bytes of a wide field are the same, and two fields that must be small in one reply have
 * different values in another, so a field that is read from another's place shows. */
static TDSample sample(unsigned n) {
  TDSample s;
  memset(&s, 0, sizeof s);
  s.build = TD_BUILD_TMG6; s.caps = TD_CAPS_SENT | TD_CAP_WEAR_PROBE; s.kind = n == 2 ? TD_CALIBRATION : TD_STATUS;
  s.session = 0x01020304u + n; s.sequence = 0x05060708u + n; s.tick_ms = 0x090a0b0cu + n; s.probe_ms = 0x0d0e0f10u + n;
  s.valid = (1u << TD_RESERVED) - 1u - n; s.event_count = 33 + n; s.events_lost = 0x11121314u + n; s.flags = n == 0; s.detent = 350 + 50 * n;
  for (unsigned i = 0; i < TD_RESERVED; i++) if (s.valid >> i & 1u) s.values[i] = 0x20304050u + 0x01010101u * i + n;
  for (unsigned i = 0; i < sizeof s.build_sha; i++) s.build_sha[i] = (uint8_t)(0xa0 + i + n);
  s.extension_valid = TD_EXT_NAND | TD_EXT_TILES | TD_EXT_LANGUAGE | TD_EXT_CALIBRATION | (n == 2 ? 0 : TD_EXT_BACKUP | TD_EXT_WEAR);
  s.nand_total = 0xfedcba98u - n; s.nand_available = 0x76543210u - n; s.tile_generation = 0x61626364u + n;
  s.language = n != 1; s.language_source = n; s.settings_flags = 7 - n;
  s.calibration_state = (uint8_t)(3 + n); s.calibration_result = (uint8_t)(n == 1 ? 1 : 5); s.calibration_window = 0x31323334u + n;
  s.calibration_elapsed = 0x5b6c + n; s.calibration_samples = 0x41424344u + n; s.calibration_sequence = 0x51525354u + n;
  s.calibration_net = (n == 1 ? 1 : -1) * 0x0102030405060708ll; s.calibration_absolute = 0x7172737475767778ull;
  if (n == 2) return s;
  s.backup.flags = TD_BK_MANIFEST | TD_BK_READ | TD_BK_ARRAY | TD_BK_OTA_LISTED | TD_BK_VOLUME
      | (n ? TD_BK_ADOPT_OWED | TD_BK_TIME | (unsigned)TD_RF_NOT_KNOWN << TD_BK_REFRESH_SHIFT : TD_BK_ADOPTING | TD_BK_UNSURE | (unsigned)TD_RF_STALLED << TD_BK_REFRESH_SHIFT);
  s.backup.bytes = 0x81828384u + n; s.backup.items = (uint8_t)(23 + n); s.backup.members = 19; s.backup.present = 11; s.backup.missing = (uint8_t)(5 + n); s.backup.failed = (uint8_t)(3 + n);
  s.backup.free_kib = (uint16_t)(0x3435 + n); s.backup.total_kib = (uint16_t)(0x4546 + n); s.backup.ms = (uint16_t)(0x5657 + n);
  s.wear.word = 0xc35a0000u | TW_W_WHO_OK | TW_W_REV_OK | (2u + n) << 7 | (1u + n) << 5 | (3u + n);
  s.wear.status = (uint8_t)(TW_S_CONTROLS | TW_S_BUSES | (n ? TW_S_TIME : TW_S_AFTER));
  return s;
}

int main(int argc, char **argv) {
  char line[2 * TD_WIRE_BYTES + 8];
  if (argc != 2) return 2;
  if (!strcmp(argv[1], "samples")) {
    for (unsigned n = 0; n < 3; n++) {
      uint8_t wire[TD_WIRE_BYTES];
      TDSample s = sample(n);
      if (!td_encode(&s, wire, sizeof wire)) { puts("refused"); continue; }
      show_wire(wire);
      show_fields(&s);
    }
    return 0;
  }
  while (fgets(line, sizeof line, stdin)) {
    uint8_t wire[TD_WIRE_BYTES];
    TDSample s;
    unsigned v;
    if (!strcmp(argv[1], "encode")) {
      if (sscanf(line, "%x", &v) != 1) return 2;
      memset(&s, 0, sizeof s);
      s.build = TD_BUILD_TMG6; s.session = 5; s.sequence = 1; s.kind = TD_STATUS; s.caps = v; s.detent = TK_DETENT_DEFAULT;
      if (!td_encode(&s, wire, sizeof wire)) { puts("refused"); continue; }
      show_wire(wire);
      puts("");
    } else {
      for (unsigned i = 0; i < sizeof wire; i++) { if (sscanf(line + 2 * i, "%2x", &v) != 1) return 2; wire[i] = (uint8_t)v; }
      if (!td_decode(wire, sizeof wire, &s)) puts("refused");
      else if (!strcmp(argv[1], "fields")) show_fields(&s);
      else printf("%x\n", s.caps);
    }
  }
  return 0;
}
