/* The driver of status_bits_test.py, built once with the firmware's diagnostics.c and once with the phone's copy.
 * encode: one hex caps word per input line -> that status's wire bytes in hex, or "refused". decode: the reverse. */
#include "diagnostics.h"
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv) {
  char line[2 * TD_WIRE_BYTES + 8];
  if (argc != 2) return 2;
  while (fgets(line, sizeof line, stdin)) {
    uint8_t wire[TD_WIRE_BYTES];
    TDSample s;
    unsigned v;
    if (!strcmp(argv[1], "encode")) {
      if (sscanf(line, "%x", &v) != 1) return 2;
      memset(&s, 0, sizeof s);
      s.build = TD_BUILD_TMG6; s.session = 5; s.sequence = 1; s.kind = TD_STATUS; s.caps = v; s.detent = TK_DETENT_DEFAULT;
      if (!td_encode(&s, wire, sizeof wire)) { puts("refused"); continue; }
      for (unsigned i = 0; i < sizeof wire; i++) printf("%02x", wire[i]);
      puts("");
    } else {
      for (unsigned i = 0; i < sizeof wire; i++) { if (sscanf(line + 2 * i, "%2x", &v) != 1) return 2; wire[i] = (uint8_t)v; }
      if (td_decode(wire, sizeof wire, &s)) printf("%x\n", s.caps); else puts("refused");
    }
  }
  return 0;
}
