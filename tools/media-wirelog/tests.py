#!/usr/bin/env python3
"""Self-test for media_wirelog.py. Fixtures come from the real codec (ios-addon/media_codec.c), compiled into a temp dir.

Run: python3 -I tests.py   (needs xcrun clang or cc; reads the codec from MEDIA_CODEC_DIR or the default tree)
"""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
DECODER = os.path.join(HERE, "media_wirelog.py")
CODEC = os.environ.get("MEDIA_CODEC_DIR") or os.path.join(HERE, "..", "..", "ios-addon")   # the phone copy of the shared codec

GEN_C = r'''
#include "media_codec.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static void hex(const char *name, const uint8_t *p, size_t n) {
  printf("%s ", name); for (size_t i = 0; i < n; i++) printf("%02x", p[i]); printf("\n");
}
static void recrc(uint8_t raw[32]) { uint32_t c = tmn_crc(raw, 28); for (unsigned i = 0; i < 4; i++) raw[28 + i] = (uint8_t)(c >> (8 * i)); }
static void refused_r(const char *name, const uint8_t raw[32]) { TMRReply t; if (tmr_decode(raw, 32, &t)) { fprintf(stderr, "codec took %s\n", name); exit(1); } }
static void up(const char *name, const uint8_t raw[32]) {
  uint8_t b[256]; size_t n = tmn_uplink(b, sizeof b, raw); if (!n) { fprintf(stderr, "uplink\n"); exit(1); } hex(name, b, n);
}
static void text(const char *name, uint8_t kind, uint32_t gen, const char *s) {
  size_t len = strlen(s); unsigned pages = tmn_pages(len);
  for (unsigned p = 0; p < pages; p++) {
    TMNRecord r; memset(&r, 0, sizeof r); r.kind = kind; r.page = (uint8_t)p; r.pages = (uint8_t)pages; r.generation = gen;
    size_t off = p * TMN_PAGE_BYTES, n = len - off < TMN_PAGE_BYTES ? len - off : TMN_PAGE_BYTES; memcpy(r.text, s + off, n);
    uint8_t raw[32]; if (!tmn_encode(raw, &r)) { fprintf(stderr, "encode text\n"); exit(1); }
    char nm[32]; snprintf(nm, sizeof nm, "%s%u", name, p); up(nm, raw);
  }
}
int main(int argc, char **argv) {
  const char *title = argv[1], *artist = argv[2], *album = argv[3];
  uint8_t raw[32], car[74];
  TMNRecord s; memset(&s, 0, sizeof s); s.kind = TMN_STATE; s.pages = 1; s.generation = 7; s.elapsed_ms = 12000; s.rate100 = 100; s.play = TMN_PLAY_PLAYING;
  if (!tmn_encode(raw, &s)) return 1; up("state", raw);
  printf("staterec "); for (int i = 0; i < 32; i++) printf("%02x", raw[i]); printf("\n");
  raw[13] ^= 0x40; up("damaged", raw);
  TMNRecord t; memset(&t, 0, sizeof t); t.kind = TMN_TRACK; t.pages = 1; t.generation = 7; t.duration_ms = 200000;
  t.text_pages[0] = (uint8_t)tmn_pages(strlen(title)); t.text_pages[1] = (uint8_t)tmn_pages(strlen(artist)); t.text_pages[2] = (uint8_t)tmn_pages(strlen(album));
  if (!tmn_encode(raw, &t)) return 1; up("track", raw);
  text("title", TMN_TITLE, 7, title); text("artist", TMN_ARTIST, 7, artist); text("album", TMN_ALBUM, 7, album);
  TMQCommand q = {123, TMQ_QUERY, 0}; tmq_encode(raw, &q); tms_carrier(car, raw, false); hex("tms123", car, 74);
  TMRReply r = {123, TMQ_QUERY, 1, TMR_OK, TMR_LIVE_INSTALLED}; tmr_encode(raw, &r); tms_carrier(car, raw, true); hex("tmr123", car, 74);
  TMRReply r2 = {999, TMQ_SET, 0, TMR_BLOCKED, TMR_LIVE_RESTART}; tmr_encode(raw, &r2); tms_carrier(car, raw, true); hex("tmr999", car, 74);
  TMQCommand q2 = {55, TMQ_SET, 1}; tmq_encode(raw, &q2); tms_carrier(car, raw, false); hex("tms55", car, 74);
  TMRReply r3 = {55, TMQ_SET, 1, TMR_OK, TMR_LIVE_RUNNING}; tmr_encode(raw, &r3); tms_carrier(car, raw, true); hex("tmr55", car, 74);
  /* A TMC1 counters page (the codec's encoder) and the TMQ1 op 2 request for it. */
  TMCPage cp = {.request = 55, .page = 1, .pages = TMC_PAGES, .words = {1, 2, 300, 70000}}; tmc_encode(raw, &cp);
  tms_carrier(car, raw, true); hex("tmc", car, 74);
  /* A TMC1 page the codec encodes but tmc_decode refuses: page not below pages (valid CRC). */
  TMCPage cb = {.request = 57, .page = TMC_PAGES, .pages = TMC_PAGES}; tmc_encode(raw, &cb);
  tms_carrier(car, raw, true); hex("tmcbad", car, 74);
  TMQCommand q3 = {56, TMQ_COUNTERS, 1}; tmq_encode(raw, &q3); tms_carrier(car, raw, false); hex("tms56", car, 74);
  /* The last page (TMG24 (94) appended words 38 and 39), and the word count the tool's WORDS list must match. */
  TMCPage c9 = {.request = 58, .page = 9, .pages = TMC_PAGES, .words = {5, 4, 24270, 0x00000002u}}; tmc_encode(raw, &c9);
  tms_carrier(car, raw, true); hex("tmc9", car, 74);
  TMCPage cl = {.request = 59, .page = 10, .pages = TMC_PAGES, .words = {21329, 0x00460c35u, 0x02010041u, 51329}}; tmc_encode(raw, &cl);
  tms_carrier(car, raw, true); hex("tmclast", car, 74);
  TMCPage bad = {.request = 60, .page = 11, .pages = TMC_PAGES, .words = {0x3100ffff, 0x0c050100, 202, 0}}; tmc_encode(raw, &bad);
  tms_carrier(car, raw, true); hex("tmcbadwords", car, 74);
  /* P4-resume, words 48 to 51 on page 12: resumes | reached READY, the resume and pause ticks, the refusal word (packed). */
  TMCPage rs = {.request = 61, .page = 12, .pages = TMC_PAGES, .words = {0x00020003u, 123456, 120000, 0x02031f08u}}; tmc_encode(raw, &rs);
  tms_carrier(car, raw, true); hex("tmcresume", car, 74);
  /* TMG25 remote commands, page 13: words 52 to 55 as the controls lane's C1b run read them (all byte-packed). */
  TMCPage rc = {.request = 62, .page = 13, .pages = TMC_PAGES, .words = {0x00000031u, 0x0101001fu, 0x00010405u, 0x03040300u}}; tmc_encode(raw, &rc);
  tms_carrier(car, raw, true); hex("tmcrc", car, 74);
  /* The wake-up measurement, pages 14 and 15: words 56 to 63 (two 16-bit counts in 56, 57, 59 and 60; the rest whole). */
  TMCPage wk = {.request = 64, .page = 14, .pages = TMC_PAGES, .words = {0x00050024u, 0x00020003u, 21, 0x00040006u}}; tmc_encode(raw, &wk);
  tms_carrier(car, raw, true); hex("tmcwake", car, 74);
  TMCPage dk = {.request = 65, .page = 15, .pages = TMC_PAGES, .words = {0x00030009u, 100000, 720, 180000}}; tmc_encode(raw, &dk);
  tms_carrier(car, raw, true); hex("tmcdark", car, 74);
  /* TMQ1 op 3: the probe, a phone Play, a lens Next; and one the codec encodes but tmq_decode refuses (Play with origin 0). */
  TMQCommand pr = {.request = 70, .op = TMQ_REMOTE, .command = TMQ_RC_PROBE, .origin = 0}; tmq_encode(raw, &pr); tms_carrier(car, raw, false); hex("probe70", car, 74);
  TMQCommand pl = {.request = 71, .op = TMQ_REMOTE, .command = TMQ_RC_PLAY, .origin = TMQ_FROM_PHONE}; tmq_encode(raw, &pl); tms_carrier(car, raw, false); hex("play71", car, 74);
  TMQCommand nx = {.request = 72, .op = TMQ_REMOTE, .command = TMQ_RC_NEXT, .origin = TMQ_FROM_LENS}; tmq_encode(raw, &nx); tms_carrier(car, raw, false); hex("next72", car, 74);
  TMQCommand bq = {.request = 73, .op = TMQ_REMOTE, .command = TMQ_RC_PLAY, .origin = 0}; tmq_encode(raw, &bq); tms_carrier(car, raw, false); hex("badq73", car, 74);
  /* TMR1 op 3: the probe answered; Play accepted; Next NO_ANSWER then LATE refused 0x85 (result 11, the last code); UNSUPPORTED. */
  TMRReply a0 = {.request = 70, .op = TMQ_REMOTE, .result = TMR_OK, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_PROBE, .origin = 0, .status = 0xff, .flags = TMR_RC_FOUND | TMR_RC_LIST, .supported = 0x1f};
  tmr_encode(raw, &a0); tms_carrier(car, raw, true); hex("ans70", car, 74);
  TMRReply a1 = {.request = 71, .op = TMQ_REMOTE, .result = TMR_OK, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_PLAY, .origin = TMQ_FROM_PHONE, .status = 0, .flags = 3, .supported = 0x1f};
  tmr_encode(raw, &a1); tms_carrier(car, raw, true); hex("ans71", car, 74);
  TMRReply a2 = {.request = 72, .op = TMQ_REMOTE, .result = TMR_NO_ANSWER, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_NEXT, .origin = TMQ_FROM_LENS, .status = 0xff, .flags = 3, .supported = 0x1f};
  tmr_encode(raw, &a2); tms_carrier(car, raw, true); hex("ans72", car, 74);
  a2.result = TMR_LATE; a2.status = 0x85; tmr_encode(raw, &a2); tms_carrier(car, raw, true); hex("late72", car, 74);
  TMRReply a3 = {.request = 74, .op = TMQ_REMOTE, .result = TMR_UNSUPPORTED, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_PREVIOUS, .origin = TMQ_FROM_PHONE, .status = 0xff, .flags = 3, .supported = 0x07};
  tmr_encode(raw, &a3); tms_carrier(car, raw, true); hex("ans74", car, 74);
  /* The claims the README makes, each with a record that can fail it: a TMQ1 op 2 request for page 13; TMR1 op 3 records the codec
     refuses with a valid CRC (a reserved byte set, result 12, flags 4, supported bit 14); a TMQ1 op 3 with byte 12 set. */
  TMQCommand q13 = {.request = 63, .op = TMQ_COUNTERS, .on = 13}; tmq_encode(raw, &q13); tms_carrier(car, raw, false); hex("tms63", car, 74);
  TMRReply b = {.request = 75, .op = TMQ_REMOTE, .result = TMR_OK, .live = TMR_LIVE_RUNNING, .command = TMQ_RC_PLAY, .origin = TMQ_FROM_PHONE, .status = 0, .flags = 3, .supported = 0x1f};
  tmr_encode(raw, &b); raw[20] = 1; recrc(raw); refused_r("rsv20", raw); tms_carrier(car, raw, true); hex("rsv20", car, 74);
  tmr_encode(raw, &b); raw[7] = 12; recrc(raw); refused_r("res12", raw); tms_carrier(car, raw, true); hex("res12", car, 74);
  tmr_encode(raw, &b); raw[15] = 4; recrc(raw); refused_r("flags4", raw); tms_carrier(car, raw, true); hex("flags4", car, 74);
  tmr_encode(raw, &b); raw[16] = 0x00; raw[17] = 0x40; recrc(raw); refused_r("sup4000", raw); tms_carrier(car, raw, true); hex("sup4000", car, 74);
  TMQCommand qb = {.request = 76, .op = TMQ_REMOTE, .command = TMQ_RC_NEXT, .origin = TMQ_FROM_PHONE}; tmq_encode(raw, &qb); raw[12] = 1; recrc(raw);
  { TMQCommand t; if (tmq_decode(raw, 32, &t)) { fprintf(stderr, "codec took q12\n"); exit(1); } }
  tms_carrier(car, raw, false); hex("q12", car, 74);
  printf("tmcwords %d\n", (int)TMC_WORDS);
  return 0;
}
'''

TITLE = "Test Song Titleénd"   # 15 ASCII bytes, then a 2-byte character across the page 0 / page 1 boundary
ARTIST = "Test Artist"
ALBUM = "Test Album"


def compiler():
    if shutil.which("xcrun"):
        return ["xcrun", "clang"]
    for c in ("cc", "clang", "gcc"):
        if shutil.which(c):
            return [c]
    raise SystemExit("no C compiler")


def bytes_obj(h):
    b = bytes.fromhex(h)
    return {"$hex": h, "len": len(b), "sha256": hashlib.sha256(b).hexdigest()}


def n2d(seq, payload_hex, bid=15):
    return {"seq": seq, "mono": 100.0 + seq, "wall": "2026-12-10T01:02:%02dZ" % (seq % 60), "dir": "n2d.message",
            "channel": "com.rayneo/sdk/rayneonet", "thread": "main", "codec": "envelope", "eventType": "messageReceived",
            "len": 200, "value": {"eventType": "messageReceived",
                                  "message": {"businessId": bid, "deviceId": "<redacted len=17>", "payload": bytes_obj(payload_hex)}}}


def d2n_call(seq, payload_hex):
    return {"seq": seq, "mono": 100.0 + seq, "wall": "2026-12-10T01:03:%02dZ" % (seq % 60), "dir": "d2n.call",
            "channel": "com.rayneo/sdk/rayneonet_bridge", "method": "rayneonet_sendMessage", "thread": "main",
            "arguments": {"businessId": 15, "deviceId": "<redacted len=17>", "payload": bytes_obj(payload_hex)}}


def note(seq, req, op, on, sent):
    return {"seq": seq, "mono": 100.0 + seq, "wall": "2026-12-10T01:02:%02dZ" % (seq % 60), "dir": "native.note",
            "channel": "native", "thread": "main", "kind": "media.tms", "fields": {"request": req, "op": op, "on": on, "sent": sent}}


def remote_note(seq, req, command, origin, sent):
    return {"seq": seq, "mono": 100.0 + seq, "wall": "2026-12-10T01:04:%02dZ" % (seq % 60), "dir": "native.note", "channel": "native",
            "thread": "main", "kind": "media.tms", "fields": {"request": req, "op": 3, "command": command, "origin": origin, "sent": sent}}


def counters_note(seq, req, page, pages, words):
    f = {"request": req, "page": page, "pages": pages}
    f.update({"w%d" % i: w for i, w in enumerate(words)})
    return {"seq": seq, "mono": 100.0 + seq, "wall": "2026-12-10T01:02:%02dZ" % (seq % 60), "dir": "native.note",
            "channel": "native", "thread": "main", "kind": "media.counters", "fields": f}


def run(*args):
    p = subprocess.run([sys.executable, "-I", DECODER] + list(args), capture_output=True, text=True)
    assert p.returncode == 0, p.stderr
    return p.stdout.splitlines()


def main():
    tmp = tempfile.mkdtemp(prefix=".test-", dir=HERE)
    try:
        src = os.path.join(tmp, "gen.c")
        with open(src, "w") as f:
            f.write(GEN_C)
        exe = os.path.join(tmp, "gen")
        subprocess.run(compiler() + ["-std=c11", "-O1", "-I", CODEC, src, os.path.join(CODEC, "media_codec.c"), "-o", exe], check=True)
        out = subprocess.run([exe, TITLE, ARTIST, ALBUM], capture_output=True, check=True).stdout.decode()
        fx = dict(line.split(" ", 1) for line in out.splitlines())
        assert {"title0", "title1", "artist0", "album0"} <= set(fx), sorted(fx)
        # A non-music business-15 frame: the same envelope, another cmd.
        other = json.dumps({"cmd": "turbo_music_v1", "payload": {"data": "00" * 32}}, separators=(",", ":")).encode()
        other_hex = (bytes([8, 1, 16, 6, 26, len(other)]) + other).hex()
        # The same STATE record in a non-canonical envelope (spaces in the JSON): decoded by the PB walk.
        alt = json.dumps({"cmd": "turbo_media_v1", "payload": {"data": fx["staterec"]}}).encode()
        alt_hex = (bytes([8, 1, 16, 6, 26, len(alt)]) + alt).hex()

        cap1 = [
            note(10, 123, 0, 0, True),
            n2d(11, fx["tmr123"]),
            n2d(12, fx["state"]),
            n2d(14, fx["title1"]),     # out of seq order in the file: the decoder sorts
            n2d(13, fx["track"]),
            n2d(15, fx["title0"]),
            n2d(16, fx["artist0"]),
            n2d(17, fx["album0"]),
            n2d(18, fx["damaged"]),
            n2d(19, other_hex),
            n2d(20, fx["tmr999"]),
            n2d(21, alt_hex),
        ]
        lines1 = [json.dumps(r) for r in cap1]
        lines1.insert(3, "{not json")
        cap2 = [d2n_call(30, fx["tms55"]), n2d(31, fx["tmr55"]), n2d(32, fx["tmc"]), d2n_call(33, fx["tms56"]),
                counters_note(34, 56, 1, 10, [1, 2, 300, 70000]), n2d(35, fx["tmcbad"])]
        d = os.path.join(tmp, "caps")
        os.mkdir(d)
        with open(os.path.join(d, "wirelog-20261210-010200.jsonl"), "w") as f:
            f.write("\n".join(lines1) + "\n")
        with open(os.path.join(d, "wirelog-20261210-010300.jsonl"), "w") as f:
            f.write("\n".join(json.dumps(r) for r in cap2) + "\n")
        with open(os.path.join(d, "other.jsonl"), "w") as f:   # not a wirelog-*.jsonl name: ignored in directory mode
            f.write(json.dumps(n2d(99, fx["state"])) + "\n")

        w = "2026-12-10T01:02:%02dZ"
        expect = [
            "10 %s tx TMS query req=123 on=0 sent=1 src=note" % (w % 10),
            "11 %s rx TMR query req=123 on=1 result=ok live=installed" % (w % 11),
            "12 %s rx TMN1 STATE gen=7 elapsed=12000 rate=1.00 play=playing flags=0" % (w % 12),
            "13 %s rx TMN1 TRACK gen=7 dur=200000 pages=t2/a1/b1 trunc=0" % (w % 13),
            "14 %s rx TMN1 TITLE gen=7 page=1/2 bytes=3" % (w % 14),
            "15 %s rx TMN1 TITLE gen=7 page=0/2 bytes=16" % (w % 15),
            "16 %s rx TMN1 ARTIST gen=7 page=0/1 bytes=11" % (w % 16),
            "17 %s rx TMN1 ALBUM gen=7 page=0/1 bytes=10" % (w % 17),
            "18 %s rx BAD crc rec=TMN1" % (w % 18),
            "20 %s rx TMR set req=999 on=0 result=blocked live=restart" % (w % 20),
            "21 %s rx TMN1 STATE gen=7 elapsed=12000 rate=1.00 play=playing flags=0" % (w % 21),
            "30 2026-12-10T01:03:30Z tx TMS set req=55 on=1 src=carrier",
            "31 2026-12-10T01:02:31Z rx TMR set req=55 on=1 result=ok live=running",
            "32 2026-12-10T01:02:32Z rx TMC1 page=1/16 req=55 adoptions=1 evidence=2 evidence_kind=0x0000012c start_fires=70000",
            "33 2026-12-10T01:03:33Z tx TMS counters req=56 page=1 src=carrier",
            "34 2026-12-10T01:02:34Z rx TMC1 page=1/10 req=56 adoptions=1 evidence=2 evidence_kind=0x0000012c start_fires=70000 src=note",
            "35 2026-12-10T01:02:35Z rx BAD invalid rec=TMR:",   # a TMC1 page tmc_decode refuses
        ]
        summary = "summary STATE=2 TRACK=1 TITLE=2 ARTIST=1 ALBUM=1 TMC1=2 bad=2 tms=3 tmr=3 unmatched=1 skipped=1 truncated=0"
        got = run(d)
        assert got == expect + [summary], "\n".join(got)

        # Every counter word has its name: the tool's list matches the codec's TMC_WORDS, and the last page names words
        # 38 (result_ms) and 39 (search_passed, packed: printed as hex).
        sys.path.insert(0, HERE)
        import media_wirelog
        assert len(media_wirelog.WORDS) == int(fx["tmcwords"]) == 64, (len(media_wirelog.WORDS), fx["tmcwords"])   # with the wake-up measurement: 16 pages
        last = os.path.join(tmp, "wirelog-last.jsonl")
        with open(last, "w") as f:
            f.write(json.dumps(n2d(40, fx["tmc9"])) + "\n" + json.dumps(n2d(41, fx["tmclast"])) + "\n" + json.dumps(n2d(42, fx["tmcbadwords"])) + "\n" + json.dumps(n2d(43, fx["tmcresume"])) + "\n" +
                    json.dumps(n2d(44, fx["tmcwake"])) + "\n" + json.dumps(n2d(45, fx["tmcdark"])) + "\n")
        got_last = run(last)
        assert got_last[0] == "40 2026-12-10T01:02:40Z rx TMC1 page=9/16 req=58 claimed=5 switch_gen=4 result_ms=24270 search_passed=0x00000002", got_last
        assert got_last[1] == ("41 2026-12-10T01:02:41Z rx TMC1 page=10/16 req=59 subscribe_ms=21329 done_deltas=0x00460c35 "
                               "player_overdue=0x02010041 overdue_ms=51329"), got_last
        assert got_last[2].endswith("page=11/16 req=60 bad_first=0x3100ffff bad_last=0x0c050100 bad_last_ms=202 reserved_47=0"), got_last
        assert got_last[3].endswith("page=12/16 req=61 resumes=0x00020003 resume_ms=123456 pause_ms=120000 resume_blocked=0x02031f08"), got_last
        assert got_last[4].endswith("page=14/16 req=64 eu_kinds=0x00050024 eu_same=0x00020003 eu_groups=21 ancs_events=0x00040006"), got_last
        assert got_last[5].endswith("page=15/16 req=65 uplink=0x00030009 uplink_fast_ms=100000 dark_ticks=720 dark_ms=180000"), got_last

        # TMG25 remote commands: counter page 13 (words 52-55, packed: hex) and every op 3 record, none BAD; result 11 is LATE.
        # A request for page 13 (TMQ1 op 2, byte 6 = 13) is a page the tool now knows. The phone's own op 3 note carries the
        # command and origin. A Play with origin 0 (the codec refuses it) is BAD, and so is each op 3 record the codec refuses with
        # a valid CRC (checked against the codec when the fixtures are made): a reserved byte, result 12, flags 4, supported 0x4000.
        remote = os.path.join(tmp, "wirelog-remote.jsonl")
        with open(remote, "w") as f:
            for r in (n2d(50, fx["tmcrc"]), d2n_call(51, fx["probe70"]), n2d(52, fx["ans70"]), d2n_call(53, fx["play71"]), n2d(54, fx["ans71"]),
                      remote_note(55, 72, 3, 2, True), n2d(56, fx["ans72"]), n2d(57, fx["late72"]), n2d(58, fx["ans74"]), d2n_call(59, fx["badq73"]),
                      d2n_call(60, fx["next72"]), d2n_call(61, fx["tms63"]), n2d(62, fx["rsv20"]), n2d(63, fx["res12"]), n2d(64, fx["flags4"]),
                      n2d(65, fx["sup4000"]), d2n_call(66, fx["q12"])):
                f.write(json.dumps(r) + "\n")
        got_remote = run(remote)
        want_remote = [
            "50 2026-12-10T01:02:50Z rx TMC1 page=13/16 req=62 rc=0x00000031 rc_list=0x0101001f rc_counts=0x00010405 rc_last=0x03040300",
            "51 2026-12-10T01:03:51Z tx TMS remote req=70 cmd=probe origin=none src=carrier",
            "52 2026-12-10T01:02:52Z rx TMR remote req=70 cmd=probe origin=none result=ok status=0xff flags=3 supported=0x001f live=running",
            "53 2026-12-10T01:03:53Z tx TMS remote req=71 cmd=play origin=phone src=carrier",
            "54 2026-12-10T01:02:54Z rx TMR remote req=71 cmd=play origin=phone result=ok status=0x00 flags=3 supported=0x001f live=running",
            "55 2026-12-10T01:04:55Z tx TMS remote req=72 cmd=next origin=lens sent=1 src=note",
            "56 2026-12-10T01:02:56Z rx TMR remote req=72 cmd=next origin=lens result=no_answer status=0xff flags=3 supported=0x001f live=running",
            "57 2026-12-10T01:02:57Z rx TMR remote req=72 cmd=next origin=lens result=late status=0x85 flags=3 supported=0x001f live=running",
            "58 2026-12-10T01:02:58Z rx TMR remote req=74 cmd=previous origin=phone result=unsupported status=0xff flags=3 supported=0x0007 live=running",
            "59 2026-12-10T01:03:59Z tx BAD invalid rec=TMS:",
            "60 2026-12-10T01:03:00Z tx TMS remote req=72 cmd=next origin=lens src=carrier",
            "61 2026-12-10T01:03:01Z tx TMS counters req=63 page=13 src=carrier",   # a request for page 13: a page the tool knows
            "62 2026-12-10T01:02:02Z rx BAD invalid rec=TMR:",   # op 3 with reserved byte 20 set (CRC valid; the codec refuses it)
            "63 2026-12-10T01:02:03Z rx BAD invalid rec=TMR:",   # result 12
            "64 2026-12-10T01:02:04Z rx BAD invalid rec=TMR:",   # flags 4
            "65 2026-12-10T01:02:05Z rx BAD invalid rec=TMR:",   # supported bit 14 (0x4000)
            "66 2026-12-10T01:03:06Z tx BAD invalid rec=TMS:",   # TMQ1 op 3 with byte 12 set
            "summary STATE=0 TRACK=0 TITLE=0 ARTIST=0 ALBUM=0 TMC1=1 bad=6 tms=5 tmr=5 unmatched=1 skipped=0 truncated=0",
        ]
        assert got_remote == want_remote, "\n".join(got_remote)
        assert not any(" BAD " in l for l in got_remote[:9]), got_remote
        for name in ("Test", "Song", "Artist", "Album", "é"):
            assert not any(name in l for l in got), name

        got_text = run("--text", d)
        text_line = 'text gen=7 title="%s" artist="%s" album="%s"' % (TITLE, ARTIST, ALBUM)
        assert got_text == expect + [text_line, summary], "\n".join(got_text)

        # A single file path, and a generation whose second title page is missing.
        part = os.path.join(tmp, "wirelog-part.jsonl")
        with open(part, "w") as f:
            for r in (n2d(1, fx["track"]), n2d(2, fx["title0"]), n2d(3, fx["artist0"]), n2d(4, fx["album0"])):
                f.write(json.dumps(r) + "\n")
        got_part = run("--text", part)
        assert got_part[-2] == "text gen=7 incomplete (1 pages missing)", got_part
        assert not any("Test" in l for l in got_part), got_part

        # Two glasses boots in two capture files, both with generation 7 (it restarts at every boot). Boot B's song has
        # another two-page title, and its title page 1 is missing. Each boot's set is joined on its own: A prints whole,
        # B is incomplete, and no line mixes A's page 1 into B's title.
        TITLE_B = "Other Song Name!ab"   # 16 + 2 bytes: two pages, as TITLE
        out_b = subprocess.run([exe, TITLE_B, "B Artist", "B Album"], capture_output=True, check=True).stdout.decode()
        fb = dict(line.split(" ", 1) for line in out_b.splitlines())
        boots = os.path.join(tmp, "boots")
        os.mkdir(boots)
        with open(os.path.join(boots, "wirelog-20261210-020000.jsonl"), "w") as f:
            for r in (n2d(1, fx["track"]), n2d(2, fx["title0"]), n2d(3, fx["title1"]), n2d(4, fx["artist0"]), n2d(5, fx["album0"])):
                f.write(json.dumps(r) + "\n")
        with open(os.path.join(boots, "wirelog-20261210-030000.jsonl"), "w") as f:
            for r in (n2d(1, fb["track"]), n2d(2, fb["title0"]), n2d(4, fb["artist0"]), n2d(5, fb["album0"])):
                f.write(json.dumps(r) + "\n")
        texts = [l for l in run("--text", boots) if l.startswith("text ")]
        assert texts == [text_line, "text gen=7 incomplete (1 pages missing)"], texts

        # One file with two sets of the same generation (a boot boundary inside one file, or a set sent again after one
        # was cut short): a TRACK starts a new set. The first, cut-off set prints as incomplete, and its title page 1
        # never fills the second set's missing page 1.
        one = os.path.join(tmp, "wirelog-one.jsonl")
        with open(one, "w") as f:
            for r in (n2d(1, fb["track"]), n2d(2, fb["title0"]), n2d(3, fb["title1"]),
                      n2d(4, fx["track"]), n2d(5, fx["title0"]), n2d(6, fx["artist0"]), n2d(7, fx["album0"])):
                f.write(json.dumps(r) + "\n")
        texts = [l for l in run("--text", one) if l.startswith("text ")]
        assert texts == ["text gen=7 incomplete (2 pages missing)", "text gen=7 incomplete (1 pages missing)"], texts

        # A file that starts without a TRACK (the capture rotated mid-set): its pages do not join the previous file's open
        # set. File A has the TRACK and every page but title page 1; file B has only title page 1. A prints as incomplete,
        # B as a set with no TRACK, and A is never printed whole.
        split = os.path.join(tmp, "split")
        os.mkdir(split)
        with open(os.path.join(split, "wirelog-20261210-040000.jsonl"), "w") as f:
            for r in (n2d(1, fx["track"]), n2d(2, fx["title0"]), n2d(3, fx["artist0"]), n2d(4, fx["album0"])):
                f.write(json.dumps(r) + "\n")
        with open(os.path.join(split, "wirelog-20261210-040100.jsonl"), "w") as f:
            f.write(json.dumps(n2d(1, fx["title1"])) + "\n")
        texts = [l for l in run("--text", split) if l.startswith("text ")]
        assert texts == ["text gen=7 incomplete (1 pages missing)", "text gen=7 incomplete (no TRACK)"], texts
        print("tests.py: all checks passed (%d record lines, codec %s)" % (len(expect), os.path.basename(CODEC)))
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
