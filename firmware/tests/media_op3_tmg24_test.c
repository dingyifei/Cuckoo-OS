// TMG25's TMQ1 op 3 against TMG24's codec as of f8aaa049. ios-addon/test.py compiles this file with
// media_codec.{c,h} taken from git blob eece40c9533acbe0f4c8c862efe86cd94b7c0bdd and a5d6481b0ccbe02588495cb740a98275a63b52c4
// (firmware/src/media-v1 and ios-addon at feat/tmg24 f8aaa049), never from this tree. An earlier TMG24 or C37 build, such as
// de8db8a8's, has the same media_codec.c and a header with fewer counter words (11 pages, not 13), which op 3 does not read.
// Every op 3 command must be refused by TMG24's decoders, so TMG24 drops it as "ours" with no reply (media_native.c: a TMS:
// carrier whose TMQ1 does not decode) and changes nothing; every op 3 reply must be refused by a C37 phone's TMR1 decode. The carrier itself is
// unchanged, so TMG24 still recognises the message as its own and does not pass it on. Host only.
#include "media_codec.h"
#include "media_op3_vectors.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
  unsigned n = 0;
  for (unsigned i = 0; i < sizeof op3_commands / sizeof *op3_commands; i++) {
    const uint8_t *raw = op3_commands[i];
    TMQCommand q; TMRReply r; TMCPage c; TMNRecord t; uint8_t car[74], back[32];
    memset(&q, 0x5a, sizeof q); TMQCommand q0 = q;
    assert(!tmq_decode(raw, 32, &q) && !memcmp(&q, &q0, sizeof q));   /* refused, and the output untouched */
    assert(!tmr_decode(raw, 32, &r) && !tmc_decode(raw, 32, &c) && !tmn_decode(raw, 32, &t));
    tms_carrier(car, raw, false);
    assert(tms_uncarrier(car, 74, back, false) && !memcmp(back, raw, 32));   /* TMG24 still sees a TMS: carrier of its own */
    n++;
  }
  for (unsigned i = 0; i < sizeof op3_replies / sizeof *op3_replies; i++) {
    const uint8_t *raw = op3_replies[i];
    TMRReply r; TMQCommand q; TMCPage c; uint8_t car[74], back[32];
    memset(&r, 0x5a, sizeof r); TMRReply r0 = r;
    assert(!tmr_decode(raw, 32, &r) && !memcmp(&r, &r0, sizeof r));   /* a C37 phone takes no op 3 reply */
    assert(!tmq_decode(raw, 32, &q) && !tmc_decode(raw, 32, &c));
    tms_carrier(car, raw, true);
    assert(tms_uncarrier(car, 74, back, true) && !memcmp(back, raw, 32));
    n++;
  }
  printf("PASS media_op3_tmg24: TMG24's codec (glasses and phone, the f8aaa049 blobs) refuses all %u TMQ1/TMR1 op 3 records\n", n);
  return 0;
}
