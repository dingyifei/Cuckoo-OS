/* EMU-ONLY board stage 4c (BUILD-STAGE4.md C10.12): host check of the packets tools/board_record.py `data` writes for its
 * music and route kinds, with the firmware's own decoders (music-runtime-v1/music.c tm_decode, navigation-runtime-v1/
 * nav_runtime.c tn_packet_valid) and, for a sequence of packets, the firmware's own session rules (tm_receive, tn_receive with
 * a stub UI that accepts every call). Built and run by tests/board_record_data_test.py; host only.
 *   board_record_live_check m|n FILE...    one packet per file, in order; prints one line per packet:
 *     "<ok|BAD> <result> <file>" where result is tm_receive's TMResult (m) or tn_receive's TNResult (n); exit 1 if any
 *     packet fails to decode. */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "music-runtime-v1/music.h"
#include "navigation-runtime-v1/nav_runtime.h"

static bool yes(void *c) { (void)c; return true; }
static bool enter(void *c, const TNScene *s) { (void)c; (void)s; return true; }
static bool render(void *c, const TNScene *s, bool st) { (void)c; (void)s; (void)st; return true; }
static bool power(void *c, enum TNPower p) { (void)c; (void)p; return true; }
static void leave(void *c) { (void)c; }

static TMMusic music;   /* 50 KB: static */
static TNRuntime route;

int main(int argc, char **argv)
{
  if (argc < 3 || (argv[1][0] != 'm' && argv[1][0] != 'n')) { fprintf(stderr, "usage: %s m|n FILE...\n", argv[0]); return 2; }
  const TNUI ui = { NULL, yes, enter, render, power, leave, NULL, NULL };
  tn_init(&route);
  memset(&music, 0, sizeof music);
  int bad = 0;
  uint32_t now = 1000;
  for (int i = 2; i < argc; i++, now += 1000) {
    static uint8_t b[8192];
    FILE *f = fopen(argv[i], "rb");
    if (!f) { printf("BAD open %s\n", argv[i]); bad = 1; continue; }
    size_t n = fread(b, 1, sizeof b, f);
    fclose(f);
    if (argv[1][0] == 'm') {
      TMPacket q;
      bool ok = tm_decode(b, n, &q);
      int r = ok ? (int)tm_receive(&music, &q, now) : -1;
      printf("%s %d %s\n", ok ? "ok" : "BAD", r, argv[i]);
      bad |= !ok;
    } else {
      bool ok = tn_packet_valid(b, n);
      int r = ok ? (int)tn_receive(&route, &ui, b, n, now, true).result : -1;
      printf("%s %d %s\n", ok ? "ok" : "BAD", r, argv[i]);
      bad |= !ok;
    }
  }
  return bad;
}
