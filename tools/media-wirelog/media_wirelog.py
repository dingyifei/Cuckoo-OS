#!/usr/bin/env python3
"""Offline decoder for TMG24/TMG25 music records in phone wire-log captures (wirelog-*.jsonl).

Usage: python3 -I media_wirelog.py [--text] PATH...
PATH is a wirelog-*.jsonl file or a directory (its wirelog-*.jsonl files, sorted by name).
Default output never prints title/artist/album text; --text also joins and prints it.
Stdlib only, no network.
"""
import json
import os
import struct
import sys
import zlib

KINDS = {1: "STATE", 2: "TITLE", 3: "ARTIST", 4: "ALBUM", 5: "TRACK"}
TEXT_KINDS = (2, 3, 4)
PAGE_CAP = {2: 6, 3: 5, 4: 5}
PLAY = {0: "paused", 1: "playing", 2: "rewind", 3: "forward"}
OPS = {0: "query", 1: "set", 2: "counters", 3: "remote"}
# TMG25 remote commands (TMQ1/TMR1 op 3): the AMS RemoteCommandID (Apple's AMS specification, Table A-1), 0xff the probe; the origin.
COMMANDS = {0: "play", 1: "pause", 2: "toggle", 3: "next", 4: "previous", 5: "volume_up", 6: "volume_down", 7: "repeat", 8: "shuffle",
            9: "skip_forward", 10: "skip_backward", 11: "like", 12: "dislike", 13: "bookmark", 0xff: "probe"}
ORIGINS = {0: "none", 1: "phone", 2: "lens"}
RC_LAST = 13          # media_codec.h TMQ_RC_LAST
RC_FLAGS = 3          # TMR_RC_FOUND | TMR_RC_LIST
# The glasses' counter words (media_codec.h TMC_W_*), in page order: four per TMC1 page.
WORDS = ["install", "state", "guard_ms", "install_ms", "adoptions", "evidence", "evidence_kind", "start_fires", "start_blocked",
         "searches", "discover_fails", "ams_results", "completions", "ams_absent", "subscribe", "writes", "ready", "ready_ms",
         "fail", "fail_ms", "off_ms", "off_phase", "notifies", "notify_dropped", "parse_errors", "ignored", "applied",
         "sent_state", "sent_title", "sent_artist", "sent_album", "sent_track", "send_fails", "snapshot_busy", "reads", "now_ms",
         "claimed", "switch_gen", "result_ms", "search_passed", "subscribe_ms", "done_deltas", "player_overdue", "overdue_ms",
         "bad_first", "bad_last", "bad_last_ms", "link_fail", "resumes", "resume_ms", "pause_ms", "resume_blocked",
         "rc", "rc_list", "rc_counts", "rc_last",   # 52-55: TMG25 remote commands (counter page 13; rc's top byte: the subscribe
         # completion or a subscribe call refused at once, 0xff not yet; rc_counts byte 2: commands answered without a write the iPhone saw)
         "eu_kinds", "eu_same", "eu_groups", "ancs_events", "uplink", "uplink_fast_ms", "dark_ticks", "dark_ms"]   # 56-63: the
         # wake-up measurement (counter pages 14 and 15); eu_kinds, eu_same, ancs_events and uplink hold two 16-bit counts each
PACKED = {"install", "state", "evidence_kind", "subscribe", "writes", "fail", "off_phase", "search_passed", "done_deltas", "player_overdue", "bad_first", "bad_last", "link_fail", "resumes", "resume_blocked",
          "rc", "rc_list", "rc_counts", "rc_last", "eu_kinds", "eu_same", "ancs_events", "uplink"}   # packed: printed as hex


def word_text(index, value):
    name = WORDS[index] if index < len(WORDS) else "w%d" % index
    return "%s=%s" % (name, ("0x%08x" % value) if name in PACKED else value)
RESULTS = {0: "ok", 1: "blocked", 2: "invalid", 3: "storage", 4: "unavailable",
           5: "stale", 6: "not_ready", 7: "write_failed", 8: "unsupported", 9: "no_answer", 10: "busy", 11: "late"}   # 5-11: op 3 only
LIVE = {0: "off", 1: "waiting", 2: "installed", 3: "running", 4: "restart", 5: "refused"}
UP_HEAD = bytes([8, 1, 16, 6, 26])
CAR_HEAD = bytes([8, 1, 16, 127, 26, 68])
HEXDIGITS = set("0123456789abcdef")


def crc_ok(raw):
    # CRC-32, reflected poly 0xedb88320 (identical to zlib.crc32) over bytes 0..27, stored LE at 28.
    return zlib.crc32(raw[:28]) & 0xFFFFFFFF == struct.unpack_from("<I", raw, 28)[0]


def unhex64(s):
    if not isinstance(s, str) or len(s) != 64 or not set(s) <= HEXDIGITS:
        return None
    return bytes.fromhex(s)


def varint(p, at):
    v = 0
    for i in range(5):
        if at >= len(p):
            return None, at
        b = p[at]
        at += 1
        if i == 4 and b & 0xF0:
            return None, at
        v |= (b & 0x7F) << (7 * i)
        if not b & 0x80:
            return v, at
    return None, at


def pb_fields(p):
    """Flat PB walk (varint and length-delimited fields only). Returns {field: value} or None."""
    out, at = {}, 0
    while at < len(p):
        k, at = varint(p, at)
        if k is None or k >> 3 == 0 or (k >> 3) in out:
            return None
        if k & 7 == 0:
            v, at = varint(p, at)
            if v is None:
                return None
            out[k >> 3] = v
        elif k & 7 == 2:
            n, at = varint(p, at)
            if n is None or n > len(p) - at:
                return None
            out[k >> 3] = p[at:at + n]
            at += n
        else:
            return None
    return out


def media_json(p):
    """The turbo_media_v1 JSON dict in a business-15 PB envelope, or None when the frame is not ours."""
    f = pb_fields(p)
    if not f or not isinstance(f.get(3), bytes):
        return None
    try:
        j = json.loads(f[3].decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        return None
    if not isinstance(j, dict) or j.get("cmd") != "turbo_media_v1":
        return None
    if f.get(1) != 1 or f.get(2) != 6:
        return {"_bad": "envelope"}
    return j


def decode_tmn(raw):
    """Returns (item dict) or ("BAD", reason)."""
    if raw[:4] != b"TMN1":
        return None, "magic"
    if raw[4] != 1:
        return None, "version"
    if not crc_ok(raw):
        return None, "crc"
    kind, page, pages = raw[5], raw[6], raw[7]
    gen = struct.unpack_from("<I", raw, 8)[0]
    it = {"type": "TMN1", "kind": kind, "page": page, "pages": pages, "gen": gen}
    if kind == 1:
        if any(raw[20:28]) or page or pages != 1 or raw[18] > 3 or raw[19] & ~1:
            return None, "invalid"
        it.update(elapsed=struct.unpack_from("<I", raw, 12)[0], rate=struct.unpack_from("<h", raw, 16)[0],
                  play=raw[18], flags=raw[19])
    elif kind == 5:
        if any(raw[20:28]) or page or pages != 1 or raw[16] > 6 or raw[17] > 5 or raw[18] > 5 or raw[19] & ~7:
            return None, "invalid"
        it.update(dur=struct.unpack_from("<I", raw, 12)[0], tp=raw[16], ap=raw[17], bp=raw[18], trunc=raw[19])
    elif kind in TEXT_KINDS:
        if not pages or pages > PAGE_CAP[kind] or page >= pages:
            return None, "invalid"
        it["text"] = bytes(raw[12:28])
    else:
        return None, "kind"
    return it, None


def remote_command(command, origin):
    # As media_codec.c: a RemoteCommandID 0..13 with a phone or lens origin, or the probe with origin 0.
    return origin == 0 if command == 0xff else command <= RC_LAST and origin in (1, 2)


def decode_remote(raw, reply, req):
    """TMQ1 or TMR1 op 3 (TMG25), validated as tmq_decode and tmr_decode do."""
    command = raw[6]
    if reply:
        origin, supported = raw[13], struct.unpack_from("<H", raw, 16)[0]
        if (not remote_command(command, origin) or raw[7] > 11 or raw[12] > 5 or raw[15] & ~RC_FLAGS or supported >> (RC_LAST + 1)
                or any(raw[18:28])):
            return None, "invalid"
        return {"type": "TMR", "op": 3, "req": req, "cmd": command, "origin": origin, "result": raw[7], "live": raw[12], "status": raw[14],
                "flags": raw[15], "supported": supported}, None
    if not remote_command(command, raw[7]) or any(raw[12:28]):
        return None, "invalid"
    return {"type": "TMS", "op": 3, "req": req, "cmd": command, "origin": raw[7], "src": "carrier"}, None


def decode_switch(raw, reply):
    magic = raw[:4]
    if reply and magic == b"TMC1":
        if raw[4] != 1:
            return None, "version"
        if not crc_ok(raw):
            return None, "crc"
        if raw[7] or not raw[6] or raw[5] >= raw[6] or not struct.unpack_from("<I", raw, 8)[0]:   # as tmc_decode
            return None, "invalid"
        return {"type": "TMC1", "page": raw[5], "pages": raw[6], "req": struct.unpack_from("<I", raw, 8)[0],
                "counters": struct.unpack_from("<4I", raw, 12)}, None
    want = b"TMR1" if reply else b"TMQ1"
    if magic != want:
        return None, "magic"
    if raw[4] != 1:
        return None, "version"
    if not crc_ok(raw):
        return None, "crc"
    req = struct.unpack_from("<I", raw, 8)[0]
    op, on = raw[5], raw[6]
    if op == 3:
        return decode_remote(raw, reply, req) if req else (None, "invalid")
    counters = not reply and op == 2 and on < (len(WORDS) + 3) // 4   # TMQ1 op 2: byte 6 is the page
    if (op > 1 or on > 1) and not counters or not req:
        return None, "invalid"
    if reply:
        if raw[7] > 4 or raw[12] > 5 or any(raw[13:28]):
            return None, "invalid"
        return {"type": "TMR", "op": op, "on": on, "result": raw[7], "req": req, "live": raw[12]}, None
    if raw[7] or any(raw[12:28]) or (op == 0 and on):
        return None, "invalid"
    return {"type": "TMS", "op": op, "on": on, "req": req, "src": "carrier"}, None


def decode_frame(p):
    """Decode one protocol frame. Returns (dir, item) / (dir, ("BAD", reason, rec)) / None when not music."""
    if len(p) == 74 and p[:6] == CAR_HEAD and p[6:10] in (b"TMS:", b"TMR:"):
        reply = p[6:10] == b"TMR:"
        d = "rx" if reply else "tx"
        try:
            raw = unhex64(p[10:].decode("ascii"))
        except UnicodeDecodeError:
            raw = None
        if raw is None:
            return d, {"type": "BAD", "reason": "hex", "rec": "TMR:" if reply else "TMS:"}
        it, why = decode_switch(raw, reply)
        if it is None:
            return d, {"type": "BAD", "reason": why, "rec": "TMR:" if reply else "TMS:"}
        return d, it
    if p[:5] != UP_HEAD:
        return None
    j = media_json(p)
    if j is None:
        return None
    if "_bad" in j:
        return "rx", {"type": "BAD", "reason": j["_bad"], "rec": "TMN1"}
    pl = j.get("payload")
    raw = unhex64(pl.get("data") if isinstance(pl, dict) else None)
    if raw is None:
        return "rx", {"type": "BAD", "reason": "hex", "rec": "TMN1"}
    it, why = decode_tmn(raw)
    if it is None:
        return "rx", {"type": "BAD", "reason": why, "rec": "TMN1"}
    return "rx", it


def byte_fields(o, key=None):
    """Yield every {"$hex": ...} dict found under a key named payload or data, anywhere in the record."""
    if isinstance(o, dict):
        if key in ("payload", "data") and isinstance(o.get("$hex"), str):
            yield o
            return
        for k, v in o.items():
            yield from byte_fields(v, k)
    elif isinstance(o, list):
        for v in o:
            yield from byte_fields(v, key)


def as_int(v):
    if isinstance(v, bool):
        return int(v)
    if isinstance(v, (int, float)):
        return int(v)
    return v


def fmt(seq, wall, d, it):
    head = "%s %s %s" % (seq, wall, d)
    t = it["type"]
    if t == "BAD":
        return "%s BAD %s rec=%s" % (head, it["reason"], it["rec"])
    if t == "TMN1":
        k = it["kind"]
        name = KINDS[k]
        if k == 1:
            return "%s TMN1 STATE gen=%d elapsed=%d rate=%.2f play=%s flags=%d" % (
                head, it["gen"], it["elapsed"], it["rate"] / 100.0, PLAY[it["play"]], it["flags"])
        if k == 5:
            return "%s TMN1 TRACK gen=%d dur=%d pages=t%d/a%d/b%d trunc=%d" % (
                head, it["gen"], it["dur"], it["tp"], it["ap"], it["bp"], it["trunc"])
        n = it["text"].find(b"\0")
        used = 16 if n < 0 else n
        return "%s TMN1 %s gen=%d page=%d/%d bytes=%d" % (head, name, it["gen"], it["page"], it["pages"], used)
    if t == "TMS" and it["op"] == 3:
        sent = "" if it.get("sent") is None else " sent=%s" % as_int(it["sent"])
        return "%s TMS remote req=%s cmd=%s origin=%s%s src=%s" % (head, it["req"], COMMANDS.get(it["cmd"], it["cmd"]),
                                                               ORIGINS.get(it["origin"], it["origin"]), sent, it["src"])
    if t == "TMR" and it["op"] == 3:
        return "%s TMR remote req=%d cmd=%s origin=%s result=%s status=0x%02x flags=%d supported=0x%04x live=%s" % (
            head, it["req"], COMMANDS[it["cmd"]], ORIGINS[it["origin"]], RESULTS[it["result"]], it["status"], it["flags"], it["supported"],
            LIVE[it["live"]])
    if t == "TMS":
        sent = "" if it.get("sent") is None else " sent=%s" % as_int(it["sent"])
        op = OPS.get(it["op"], "op%s" % it["op"])
        arg = "page" if it["op"] == 2 else "on"
        return "%s TMS %s req=%s %s=%s%s src=%s" % (head, op, it["req"], arg, as_int(it["on"]), sent, it["src"])
    if t == "TMR":
        return "%s TMR %s req=%d on=%d result=%s live=%s" % (
            head, OPS[it["op"]], it["req"], it["on"], RESULTS[it["result"]], LIVE[it["live"]])
    if t == "TMC1":
        c = it["counters"]
        words = " ".join(word_text(it["page"] * 4 + i, c[i]) for i in range(4))
        return "%s TMC1 page=%d/%d req=%d %s%s" % (head, it["page"], it["pages"], it["req"], words,
                                                   " src=note" if it.get("src") == "note" else "")
    return head + " ?"


def files_of(paths):
    out = []
    for p in paths:
        if os.path.isdir(p):
            out += [os.path.join(p, n) for n in sorted(os.listdir(p))
                    if n.startswith("wirelog-") and n.endswith(".jsonl")]
        else:
            out.append(p)
    return out


def join_text(pages_by_index, count):
    joined = b"".join(pages_by_index[i] for i in range(count))
    n = joined.find(b"\0")
    if n >= 0:
        joined = joined[:n]
    # The longest valid UTF-8 prefix, as MediaFeed.m does.
    for k in range(len(joined), -1, -1):
        try:
            return joined[:k].decode("utf-8")
        except UnicodeDecodeError:
            continue
    return ""


def main(argv):
    text = False
    paths = []
    for a in argv:
        if a == "--text":
            text = True
        elif a in ("-h", "--help"):
            print(__doc__.strip())
            return 0
        else:
            paths.append(a)
    if not paths:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    counts = {k: 0 for k in ("STATE", "TRACK", "TITLE", "ARTIST", "ALBUM", "TMC1")}
    bad = tms = tmr = unmatched = skipped = truncated = 0
    tms_reqs = set()
    replies = []
    # --text joins one set at a time: {"gen", "track": item, "pages": {(kind, page): (pages, text)}}. The generation restarts
    # at every glasses boot and a directory holds many boots, so a set is open only within its file, and a TRACK (always
    # record 0 of a set) closes the open set of its generation and starts a new one. Sets print in the order they started.
    sets = []
    for path in files_of(paths):
        open_sets = {}  # generation -> the set being joined in this file
        items = []
        try:
            fh = open(path, "rb")
        except OSError as e:
            print("cannot read %s: %s" % (os.path.basename(path), e.strerror), file=sys.stderr)
            return 1
        with fh:
            for line in fh:
                if not line.strip():
                    continue
                try:
                    rec = json.loads(line.decode("utf-8"))
                except (UnicodeDecodeError, ValueError):
                    skipped += 1
                    continue
                if not isinstance(rec, dict):
                    skipped += 1
                    continue
                seq = rec.get("seq")
                wall = rec.get("wall", "-")
                key = seq if isinstance(seq, (int, float)) and not isinstance(seq, bool) else float("inf")
                if rec.get("dir") == "native.note" and rec.get("kind") == "media.counters":
                    f = rec.get("fields") if isinstance(rec.get("fields"), dict) else {}
                    items.append((key, seq, wall, "rx", {"type": "TMC1", "page": as_int(f.get("page")) or 0, "pages": as_int(f.get("pages")) or 0,
                                                         "req": as_int(f.get("request")) or 0,
                                                         "counters": tuple(as_int(f.get("w%d" % i)) or 0 for i in range(4)), "src": "note"}))
                    continue
                if rec.get("dir") == "native.note" and rec.get("kind") == "media.tms":
                    f = rec.get("fields") if isinstance(rec.get("fields"), dict) else {}
                    items.append((key, seq, wall, "tx", {"type": "TMS", "op": as_int(f.get("op")), "on": f.get("on"),
                                                         "cmd": as_int(f.get("command")), "origin": as_int(f.get("origin")),
                                                         "req": as_int(f.get("request")), "sent": f.get("sent"),
                                                         "src": "note"}))
                    continue
                for bf in byte_fields(rec):
                    h = bf["$hex"]
                    if bf.get("truncated") or len(h) % 2 or (isinstance(bf.get("len"), int) and bf["len"] * 2 != len(h)):
                        truncated += 1
                        continue
                    try:
                        p = bytes.fromhex(h)
                    except ValueError:
                        continue
                    r = decode_frame(p)
                    if r:
                        items.append((key, seq, wall, r[0], r[1]))
        items.sort(key=lambda x: x[0])
        for _, seq, wall, d, it in items:
            print(fmt(seq, wall, d, it))
            t = it["type"]
            if t == "BAD":
                bad += 1
            elif t == "TMS":
                tms += 1
                tms_reqs.add(it["req"])
            elif t == "TMR":
                tmr += 1
                replies.append(it["req"])
            elif t == "TMC1":
                counts["TMC1"] += 1
            elif t == "TMN1":
                counts[KINDS[it["kind"]]] += 1
                if it["kind"] == 5 or it["kind"] in TEXT_KINDS:   # STATE records are no part of a set
                    g = open_sets.get(it["gen"])
                    if g is None or it["kind"] == 5:
                        g = open_sets[it["gen"]] = {"gen": it["gen"], "track": None, "pages": {}}
                        sets.append(g)
                    if it["kind"] == 5:
                        g["track"] = it
                    else:
                        g["pages"][(it["kind"], it["page"])] = (it["pages"], it["text"])
    unmatched = sum(1 for r in replies if r not in tms_reqs)
    if text:
        for g in sets:
            gen = g["gen"]
            t = g["track"]
            if t is None:
                print("text gen=%d incomplete (no TRACK)" % gen)
                continue
            fields, missing = [], 0
            for kind, n in ((2, t["tp"]), (3, t["ap"]), (4, t["bp"])):
                pg = {}
                for i in range(n):
                    e = g["pages"].get((kind, i))
                    if e is None or e[0] != n:
                        missing += 1
                    else:
                        pg[i] = e[1]
                if len(pg) == n:
                    fields.append("%s=%s" % (KINDS[kind].lower(), json.dumps(join_text(pg, n), ensure_ascii=False)))
            if missing:
                print("text gen=%d incomplete (%d pages missing)" % (gen, missing))
            else:
                print("text gen=%d %s" % (gen, " ".join(fields)))
    print("summary STATE=%d TRACK=%d TITLE=%d ARTIST=%d ALBUM=%d TMC1=%d bad=%d tms=%d tmr=%d unmatched=%d "
          "skipped=%d truncated=%d" % (counts["STATE"], counts["TRACK"], counts["TITLE"], counts["ARTIST"],
                                      counts["ALBUM"], counts["TMC1"], bad, tms, tmr, unmatched, skipped, truncated))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
