#!/usr/bin/env python3
"""EMU-ONLY board stage 4a (BUILD-STAGE4.md A0): test records into the emulator. Host only: no device, no emulator, no
network. It writes

  record  the version 2 record bytes (DESIGN.md 18.5) from a record file (JSON, below), with its CRC-16;
  files   the two bank files turbo_board_v1_0.cfg / _1.cfg (BUILD-STAGE4.md A4) for the harness to seed into the data
          partition, also damaged ones (torn, oversize, bad CRC-32, zeroed magic) and the reset file;
  frames  the replay frames of a transfer (QUERY, BEGIN, CHUNKs, COMMIT, and GET, RESET, ABORT) in the board message family
          (A7), as RNLink frames of business 15 in the layout of dirty/emu/replay (mkreplay.py frame(): AA 55, L, seq,
          flags 0, business, payload, CRC-16/XMODEM), with the bare payloads for the payload-level route;
  token   the test token of a client id (TB_CFG_TEST_TOKEN 1; tb_cfg.h tb_cfg_test_token);
  data    (stage 4b, BUILD-STAGE4.md B9 and C10) the phone's data frames the board's blocks read through stock: a schedule
          batch (business 22, type 5), a to-do batch (business 22, type 6) and the phone clock (business 15, type 5,
          sync_time), as RNLink frames in the layouts of dirty/emu/replay (mkreplay.py: the same PbMsg fields 1 to 6 in the
          same order, the compact JSON with the logged key order). See DATA below.

The record file:
  {"header": {"flags": 12, "beyond_left": [3, 0], "beyond_right": [4, 0], "select_ms": 0, "edge": [50, 30],
              "beyond_l2": [1, 0], "spare": 0, "generation": 0},
   "main": {"mode": 0, "items": 511, "soon": 15, "clock": [4, 2, 0, 0], "slots": [[0,0,0,0,0,0], [0,0,0,0,0,0]],
            "page": PAGE (only with mode 1)},
   "left": [PAGE, ...] (left-most first), "right": [PAGE, ...] (next to Main first), "layer2": [PAGE, ...],
   "crc": "auto" (default) or a number (written as is, to make a record the checker refuses with code 5),
   "counts": {"n_left": .., "n_right": .., "n_layer2": ..} (optional: header counts other than the page lists' lengths),
   "version": 2, "magic": "TBC1" (optional overrides, for refusal records)}
  PAGE: {"grid": "1x2"|"2x1"|"2x2"|"2x4"|"4x2"|"3x3"|"4x4" or 0..6, "title": 0.., "status": 0..,
         "blocks": [[type, row, col, rows, cols, arg], ...]}
  Every field may be left out (the built-in default's value is used). Names are accepted for the block type ("clock",
  "date", "battery", "event", "todo1", "todo_list", "sched_list", "weather", "count", "shortcut", "action") and for a
  shortcut's app ("recorder", "captions", "assist", "prompter", "focus", "navigate", "music", "camera", "todo", "memory",
  "maps", "myapps", "list"): the numbering of tb_strip.h (a C host test checks the records this tool makes with
  tb_record_check, tests/board_v2_check_test.c --records).
  {"raw_hex": "..."} instead: the record bytes as given.

Usage:
  board_record.py record REC.json -o OUT.bin
  board_record.py files REC.json --gen G [--bank B] -o DIR [--torn N] [--pad-to N] [--bad-crc32] [--zero-magic]
  board_record.py files --reset --gen G [--bank B] -o DIR
  board_record.py frames REC.json -o DIR [--client C] [--gen G] [--steps STEPS] [--gap-ms MS] [--seq N] [--frame-seq N]
  board_record.py token CLIENT
  board_record.py data DATA.json -o DIR [--frame-seq N] [--gap-ms MS] [--write-len M]

STEPS (frames), separated by ';' (default "query;begin;chunks;commit"):
  query[:client=N]          the QUERY (sid 0, c = client id)
  begin[:total=N][:crc=N|bad][:gen=N]
  chunks                    every chunk in order (208 bytes each, the last one shorter)
  chunk[:off=N][:len=N][:data=O]   one chunk: the record bytes [data, data+len) sent with offset off (defaults: the next)
  commit[:total=N][:crc=N|bad]
  abort | get[:off=N] | reset[:gen=N]
  wait:S                    S seconds before the next frame (e.g. wait:121 for an expired token)
  any step: sid=bad (token + 1), sid=N, seq=N; a trailing '!' marks a step expected to be refused (no generation change)
The token every step but QUERY carries is the test token of the last QUERY's client. The generation that BEGIN and RESET
carry follows A0: --gen (0 on a fresh partition; on a seeded one the seeded file's file_gen, and with two sound banks the
newer one's, compared wrap-aware as the firmware does), then the next generation after each COMMIT or RESET that is not
marked '!' and has no refusing modifier (crc=bad, total=, gen=, sid=). The next generation of 0xffffffff is 1 (0 is
skipped). A COMMIT with the sid and seq of the last good COMMIT since the last QUERY or RESET is a repeat: the firmware
answers it with that COMMIT's generation again, so it does not advance the generation. seq must be unique within one token.

frames writes DIR/frames.bin (the RNLink frames back to back), DIR/payloads.bin (the bare PbMsg payloads), DIR/frames.tsv
(one row per frame) and DIR/expect.tsv (what the trace should show per packet); see TOOL.md in the run folder.

DATA (the data command's file):
  {"now": "2026-12-04 13:47:05", "offset": 28800, "timezone": "Asia/Shanghai",
   "frames": [FRAME, ...]}
  "now" is the phone's local time (the clock frame's default, and the day that "HH:MM" times fall on); "offset" is seconds
  east of UTC (the event's localTimeOffset and the clock's offset). FRAME is one of
  {"kind": "clock"[, "local": "YYYY-MM-DD HH:MM[:SS]" | "utc": N][, "offset": N][, "timezone": S]}
  {"kind": "schedule", "events": [EVENT, ...][, "batch": N][, "total": N]}
  {"kind": "todo", "items": [ITEM, ...][, "batch": N][, "total": N]}
  {"kind": "weather"[, "location": S][, "icon": N][, "temp": N][, "ts": N]}   (stage 4c: business 15, type 18,
      current_weather_update; "ts" (the phone's seconds, written as a string after "data", as logged) defaults to now)
  {"kind": "units"[, "date_format": S][, "time_format": N][, "temp_unit": N][, "measurement": N]}   (stage 4c: business
      15, type 5, system_unints_config, stock's spelling; the logged values are the defaults: "yyyy/M/d", 1, 1, 2)
  {"kind": "dashboard"[, "widgets": [2, 3]][, "simple_mode": 0..2]}
      the phone's dashboard_update (biz 15, PbMsg type 18) that sets the stock dashboard's active widget list (default
      [2, 3]: to-do and schedule). Stock copies schedule events into the snapshot the board reads only while kind 3 is in
      that list, and its default list is [2] (SCHEDULE-TRACE.md in the run folder). Stock's checks are mirrored: 1 to 6
      kinds, each an integer 1..6, no repeats; simple_mode 0..2.
  {"kind": "raw", "biz": N, "type": N, "json": {...}}         (any other PbMsg frame of the same shape)
  {"kind": "music", "op": "open"|"clock"|"close"|"query"[, "playing": bool][, "title": S][, "artist": S][, "mode": 0..2]
      [, "position_ms": N][, "duration_ms": N][, "sid": N][, "gen": N][, "seq": N]}
  {"kind": "route", "op": "start"|"update"|"heartbeat"|"stop"|"mode"|"query"[, "icon": NAME|N][, "distance_m": N]
      [, "road": S][, "turn": S][, "remaining_m": N][, "remaining_s": N][, "sid": N][, "seq": N] ...}
      (stage 4c, C10.12) TurboIO's music (TMU1) and navigation (TNV1) packets as the files turbo-music.tmu and
      turbo-navigation.tnv on stock's file share: two business 0x11 frames each (a TransferMessage FileInfoSync, then one
      FileChunk), no PbMsg; pb_type is "-" in frames.tsv. See kind_music, kind_route and the notes above them.
  and any frame may carry "t": seconds (its time in frames.tsv; default the previous frame's + --gap-ms).
  EVENT: {"title": S, "start": T, "end": T | "minutes": N (default 60), "all_day": bool, "tomorrow": bool, "location": S}
    T: "YYYY-MM-DD HH:MM[:SS]", "HH:MM" (on now's day, or the next day with "tomorrow"), or "+12m" / "-1h" / "+90s"
    (from now). An all-day event starts at local 00:00 of its day and lasts 86,400 s (the board's rule, tb_text.h
    tb_all_day: a local start of 00:00 and at least 86,340 s). Any logged key ("eventID", "createTime", "status", ...) given
    in EVENT is written as given, in its logged place.
  ITEM: {"title": S, "important": bool} and, likewise, any logged key.
  "batch": N splits the list into frames of N (default: all in one frame); each frame carries the list's total
  ("scheduleTotal" / "total", or "total" given) and "isLastBatch" true on the last only. A frame of more than M - 3 bytes is
  cut into BLE writes as the iOS sender does (pieces.bin; first piece M - 9 bytes, then M - 3).
  data writes DIR/frames.bin, payloads.bin, payloads.jsonl, frames.tsv, pieces.bin and pieces.tsv.
"""
import argparse, binascii, calendar, hashlib, json, os, re, struct, sys, time

GRIDS = {'1x2': 0, '2x1': 1, '2x2': 2, '2x4': 3, '4x2': 4, '3x3': 5, '4x4': 6}
TYPES = {'clock': 0, 'date': 1, 'battery': 2, 'event': 3, 'todo1': 4, 'todo_list': 5, 'sched_list': 6, 'weather': 7,
         'count': 8, 'shortcut': 9, 'action': 10}
APPS = {'recorder': 1, 'captions': 2, 'assist': 3, 'prompter': 4, 'focus': 5, 'navigate': 6, 'music': 7, 'camera': 8,
        'todo': 9, 'memory': 10, 'maps': 11, 'myapps': 12, 'list': 13}
OPS = {'query': 0, 'begin': 1, 'chunk': 2, 'commit': 3, 'abort': 4, 'get': 5, 'reset': 6}
OP_NAMES = {v: k.upper() for k, v in OPS.items()}
BIZ = 15            # TIO_STOCK_RNLINK_BUSINESS
DATA_MAX = 208
REC_MIN, REC_MAX = 46, 1024
FILE_MAX = 16 + REC_MAX


def crc16_ccitt_false(b):                 # the record's CRC (tb_strip.h tb_crc16)
    c = 0xffff
    for x in b:
        c ^= x << 8
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) & 0xffff if c & 0x8000 else (c << 1) & 0xffff
    return c


def crc16_frame(b):                       # the RNLink frame's CRC (dirty/emu/replay/mkreplay.py crc16: init 0)
    c = 0
    for x in b:
        c ^= x << 8
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) & 0xffff if c & 0x8000 else (c << 1) & 0xffff
    return c


def crc32(b):
    return binascii.crc32(b) & 0xffffffff


def num(v, table=None):
    if isinstance(v, str):
        if table and v in table:
            return table[v]
        return int(v, 0)
    return int(v)


def page_bytes(pg):
    blocks = pg.get('blocks', [])
    out = bytearray([num(pg.get('grid', 0), GRIDS), pg.get('n', len(blocks)), num(pg.get('title', 0)), num(pg.get('status', 0))])
    for b in blocks:
        t, row, col, rows, cols, arg = b
        t = num(t, TYPES)
        a = num(arg, APPS) if t == TYPES['shortcut'] else num(arg)
        out += bytes([t, (row << 4) | col, (rows << 4) | cols, a])
    return bytes(out)


def record_bytes(spec):
    if 'raw_hex' in spec:
        return bytes.fromhex(spec['raw_hex'])
    h = spec.get('header', {})
    m = spec.get('main', {})
    left, right, l2 = spec.get('left', []), spec.get('right', []), spec.get('layer2', [])
    counts = spec.get('counts', {})
    bl, br, b2 = h.get('beyond_left', [3, 0]), h.get('beyond_right', [4, 0]), h.get('beyond_l2', [1, 0])
    sel = num(h.get('select_ms', 0))
    edge = h.get('edge', [50, 30])
    out = bytearray(spec.get('magic', 'TBC1').encode())
    out += bytes([spec.get('version', 2), num(h.get('flags', 0x0c)), counts.get('n_left', len(left)), counts.get('n_right', len(right)),
                  num(bl[0]), num(bl[1], APPS), num(br[0]), num(br[1], APPS), sel & 0xff, sel >> 8, edge[0], edge[1],
                  counts.get('n_layer2', len(l2)), num(b2[0]), num(b2[1], APPS), num(h.get('spare', 0))])
    out += struct.pack('<I', num(h.get('generation', 0)))
    items = num(m.get('items', 511))   # stage 4c: the built-in default's items are the M1 set (0x01ff)
    clock = m.get('clock', [4, 2, 0, 0])
    out += bytes([num(m.get('mode', 0)), items & 0xff, items >> 8, num(m.get('soon', 15))] + [num(x) for x in clock])
    slots = m.get('slots', [[0] * 6, [0] * 6])
    for s in slots:
        out += bytes(num(x) for x in s)
    if num(m.get('mode', 0)) and 'page' in m:
        out += page_bytes(m['page'])
    for pg in list(left) + list(right) + list(l2):
        out += page_bytes(pg)
    crc = spec.get('crc', 'auto')
    c = crc16_ccitt_false(bytes(out)) if crc == 'auto' else num(crc)
    out += struct.pack('<H', c)
    return bytes(out)


def file_bytes(rec, gen, reset=False):
    body = b'TBF1' + struct.pack('<IHH', gen, 0 if reset else len(rec), 0) + (b'' if reset else rec)
    return body + struct.pack('<I', crc32(body))


def test_token(client):                   # tb_cfg.h tb_cfg_test_token
    t = ((client ^ 0x54425331) * 0x9e3779b1) & 0xffffffff
    t ^= t >> 16
    return t or 1


def packet(op, sid, seq, a=0, b=0, c=0, data=b''):
    head = b'TBS1' + bytes([1, op, 0, 0]) + struct.pack('<IIIII', sid, seq, a, b, c)
    crc = crc32(head + data)
    return head + struct.pack('<I', crc) + data


def wrap(pkt):                             # tb_cfg.h tb_cfg_wrap (request): the PbMsg {1: 1, 2: 127, 3: "TBS:" + hex}
    s = b'TBS:' + pkt.hex().encode()
    n = len(s)
    ln = bytes([n]) if n < 128 else bytes([(n & 127) | 128, n >> 7])
    return bytes([8, 1, 16, 127, 26]) + ln + s


def frame(seq, payload, biz=BIZ):          # dirty/emu/replay/mkreplay.py frame()
    L = len(payload) + 4
    body = bytes([seq >> 8 & 0xff, seq & 0xff, 0, biz]) + payload
    return b'\xaa\x55' + bytes([L >> 8, L & 0xff]) + body + crc16_frame(body).to_bytes(2, 'big')


def parse_steps(text):
    out = []
    for raw in [s.strip() for s in text.split(';') if s.strip()]:
        expect_fail = raw.endswith('!')
        raw = raw.rstrip('!')
        parts = raw.split(':')
        name, mods = parts[0], {}
        for p in parts[1:]:
            k, _, v = p.partition('=')
            mods[k] = v
        out.append((name, mods, expect_fail))
    return out


def cmd_frames(args, rec):
    os.makedirs(args.out, exist_ok=True)
    steps = parse_steps(args.steps)
    client, gen, seq, fseq = args.client, args.gen, args.seq, args.frame_seq
    t, rows, frames, payloads, expect = 0.0, [], bytearray(), bytearray(), []
    pending_wait = 0.0
    sent = 0
    last_commit = None   # (sid, seq, generation) of the last good COMMIT

    def gen_next(g):
        return (g + 1) & 0xffffffff or 1

    def emit(op, sid, a=0, b=0, c=0, data=b'', note='', want='OK', mods=None):
        nonlocal seq, fseq, t, pending_wait
        mods = mods or {}
        s = num(mods['seq']) if 'seq' in mods else seq
        pkt = packet(op, sid, s, a, b, c, data)
        pl = wrap(pkt)
        fr = frame(fseq, pl)
        t += pending_wait
        pending_wait = 0.0
        rows.append([len(rows), '%.3f' % t, BIZ, OP_NAMES[op], fseq, s, '%08x' % sid, a, b, c, len(data), len(pl), len(payloads),
                     len(frames), len(fr), hashlib.sha256(fr).hexdigest(), want, note])
        expect.append([len(expect), OP_NAMES[op], s, '%u' % sid, want, note])
        payloads.extend(pl)
        frames.extend(fr)
        seq += 1
        fseq = fseq + 1 if fseq < 0xffff else 1
        t += args.gap_ms / 1000.0

    token = test_token(client)
    for name, mods, fail in steps:
        def sid_of():
            if mods.get('sid') == 'bad':
                return (token + 1) & 0xffffffff
            return num(mods['sid']) if 'sid' in mods else token
        refusing = fail or any(k in mods for k in ('crc', 'total', 'gen', 'sid', 'off', 'len', 'data'))
        if name == 'wait':
            pending_wait += float(list(mods.keys())[0]) if mods else 0.0
            continue
        if name == 'query':
            client = num(mods.get('client', client))
            token = test_token(client)
            last_commit = None   # a COMMIT is a repeat only under the token it was sent with (fix round 3)
            emit(OPS['query'], 0, c=client, note='client=%u token=%08x a(gen)=%u' % (client, token, gen), want='!' if fail else 'OK', mods=mods)
        elif name == 'begin':
            total = num(mods.get('total', len(rec)))
            crc = (crc32(rec) ^ 1) if mods.get('crc') == 'bad' else num(mods.get('crc', crc32(rec)))
            g = num(mods.get('gen', gen))
            emit(OPS['begin'], sid_of(), a=total, b=crc, c=g, note='total=%u gen=%u' % (total, g), want='!' if refusing else 'OK', mods=mods)
        elif name == 'chunks':
            off = 0
            while off < len(rec):
                d = rec[off:off + DATA_MAX]
                emit(OPS['chunk'], sid_of(), a=off, data=d, note='off=%u len=%u' % (off, len(d)), want='!' if fail else 'OK', mods=mods)
                sent = off + len(d)
                off += len(d)
        elif name == 'chunk':
            off = num(mods.get('off', sent))
            src = num(mods.get('data', off))
            ln = num(mods.get('len', min(DATA_MAX, len(rec) - src)))
            d = rec[src:src + ln]
            emit(OPS['chunk'], sid_of(), a=off, data=d, note='off=%u len=%u' % (off, len(d)), want='!' if refusing else 'OK', mods=mods)
            if not refusing:
                sent = off + len(d)
        elif name == 'commit':
            total = num(mods.get('total', len(rec)))
            crc = (crc32(rec) ^ 1) if mods.get('crc') == 'bad' else num(mods.get('crc', crc32(rec)))
            sid, s = sid_of(), (num(mods['seq']) if 'seq' in mods else seq)
            if last_commit and (sid, s) == last_commit[:2]:
                # A repeat of the last good COMMIT: answered again with its generation; the transfer state is untouched.
                emit(OPS['commit'], sid, a=total, b=crc, note='total=%u repeat a(gen)=%u' % (total, last_commit[2]),
                     want='!' if fail else 'OK', mods=mods)
                continue
            emit(OPS['commit'], sid, a=total, b=crc, note='total=%u a(new gen)=%u' % (total, gen if refusing else gen_next(gen)),
                 want='!' if refusing else 'OK', mods=mods)
            if not refusing:
                gen = gen_next(gen)
                last_commit = (sid, s, gen)
            sent = 0
        elif name == 'abort':
            emit(OPS['abort'], sid_of(), want='!' if fail else 'OK', mods=mods)
            sent = 0
        elif name == 'get':
            off = num(mods.get('off', 0))
            emit(OPS['get'], sid_of(), a=off, note='off=%u' % off, want='!' if fail else 'OK', mods=mods)
        elif name == 'reset':
            g = num(mods.get('gen', gen))
            emit(OPS['reset'], sid_of(), c=g, note='gen=%u a(new gen)=%u' % (g, gen if refusing else gen_next(gen)), want='!' if refusing else 'OK', mods=mods)
            if not refusing:
                gen = gen_next(gen)
                last_commit = None   # the firmware forgets the last COMMIT at a RESET
            sent = 0
        else:
            sys.exit('unknown step: ' + name)
    open(os.path.join(args.out, 'frames.bin'), 'wb').write(frames)
    open(os.path.join(args.out, 'payloads.bin'), 'wb').write(payloads)
    with open(os.path.join(args.out, 'frames.tsv'), 'w') as f:
        f.write('\t'.join(['index', 't_rel_s', 'biz', 'op', 'frame_seq', 'pkt_seq', 'sid', 'a', 'b', 'c', 'data_len', 'payload_len',
                           'payload_off', 'frame_off', 'frame_len', 'sha256_frame', 'expect', 'note']) + '\n')
        for r in rows:
            f.write('\t'.join(str(x) for x in r) + '\n')
    with open(os.path.join(args.out, 'expect.tsv'), 'w') as f:
        f.write('index\top\tseq\tsid\texpect\tnote\n')
        for r in expect:
            f.write('\t'.join(str(x) for x in r) + '\n')
    print(json.dumps({'frames': len(rows), 'frames_bin': len(frames), 'frames_sha256': hashlib.sha256(frames).hexdigest(),
                      'payloads_sha256': hashlib.sha256(payloads).hexdigest(), 'record_len': len(rec), 'client': client,
                      'token': '%08x' % test_token(client), 'gen_after': gen}))


# --- data: the phone's data frames (stage 4b, BUILD-STAGE4.md B9; 4c adds kinds to DATA_KINDS) ---------------------------
# Key orders and field values are the logged ones (dirty/emu/replay out/ascii: frames 15, 19 and 32 of the wire log).
BIZ_LAUNCHER, BIZ_TODO = 15, 22
PB_LAUNCHER_CMD, PB_SCHEDULE, PB_TODO = 5, 5, 6
PB_DASHBOARD = 18                          # biz 15 type 18: the dashboard commands (logged frame 7: cmd=dashboard_config)
SCHED_KEYS = ('eventType', 'eventID', 'createTime', 'title', 'startTime', 'endTime', 'location', 'isTomorrowSchedule', 'status',
              'localTimeOffset', 'lastModifiedTime', 'eventSource')
TODO_KEYS = ('eventType', 'eventID', 'createTime', 'title', 'isImportant', 'status', 'lastModifiedTime', 'eventSource')
DAY = 86400


def jdump(v):                              # compact, as the phone sends it (mkreplay.py dumps)
    return json.dumps(v, ensure_ascii=False, separators=(',', ':'))


def varint(n):
    out = bytearray()
    while True:
        b, n = n & 0x7f, n >> 7
        out.append(b | 0x80 if n else b)
        if not n:
            return bytes(out)


def pbmsg(pb_type, obj):
    """The phone's PbMsg as logged: 1 = 1, 2 = type, 3 = the compact JSON, 4 = empty bytes, 5 = 0, 6 = 0."""
    j = jdump(obj).encode()
    return (varint(1 << 3) + varint(1) + varint(2 << 3) + varint(pb_type) + varint(3 << 3 | 2) + varint(len(j)) + j +
            varint(4 << 3 | 2) + varint(0) + varint(5 << 3) + varint(0) + varint(6 << 3) + varint(0))


def local_secs(text):
    """'YYYY-MM-DD HH:MM[:SS]' as seconds of a naive local clock (UTC arithmetic, no zone)."""
    fmt = '%Y-%m-%d %H:%M:%S' if text.count(':') == 2 else '%Y-%m-%d %H:%M'
    return calendar.timegm(time.strptime(text, fmt))


class DataCtx:
    def __init__(self, spec):
        self.offset = int(spec.get('offset', 28800))
        self.timezone = spec.get('timezone', 'Asia/Shanghai')
        self.now_local = local_secs(spec.get('now', '2026-12-04 13:47:05'))
        self.now_utc = self.now_local - self.offset
        self.ids = 0

    def when(self, text, tomorrow=False):
        """A time of the DATA file as UTC seconds."""
        text = str(text).strip()
        m = re.fullmatch(r'([+-])(\d+)([smh])', text)
        if m:
            n = int(m.group(2)) * {'s': 1, 'm': 60, 'h': 3600}[m.group(3)]
            return self.now_utc + (n if m.group(1) == '+' else -n)
        if re.fullmatch(r'\d{1,2}:\d{2}(:\d{2})?', text):
            day = self.now_local - self.now_local % DAY + (DAY if tomorrow else 0)
            parts = [int(x) for x in text.split(':')] + [0]
            return day + parts[0] * 3600 + parts[1] * 60 + parts[2] - self.offset
        return local_secs(text) - self.offset

    def next_id(self):
        self.ids += 1
        return self.ids


def ordered(keys, values, given):
    """The logged keys in their logged order; a key given in the DATA entry replaces the made value; extra keys are refused."""
    extra = [k for k in given if k not in keys and k not in ('title', 'start', 'end', 'minutes', 'all_day', 'tomorrow',
                                                               'location', 'important')]
    if extra:
        sys.exit('unknown key(s) in a data entry: %s' % ', '.join(extra))
    return {k: given.get(k, values[k]) for k in keys}


def sched_event(ctx, e):
    tomorrow = bool(e.get('tomorrow', False))
    if e.get('all_day'):
        start = ctx.when(e.get('start', '00:00'), tomorrow)
        local = start + ctx.offset
        start = local - local % DAY - ctx.offset
        end = start + DAY
    else:
        start = ctx.when(e['start'], tomorrow)
        end = ctx.when(e['end'], tomorrow) if 'end' in e else start + 60 * int(e.get('minutes', 60))
    n = ctx.next_id()
    created = ctx.now_utc * 1000
    values = {'eventType': 0, 'eventID': 100000000 + 7919 * n, 'createTime': created, 'title': e.get('title', 'Event %d' % n),
              'startTime': start, 'endTime': end, 'location': e.get('location', ''), 'isTomorrowSchedule': tomorrow,
              'status': 0, 'localTimeOffset': ctx.offset, 'lastModifiedTime': created, 'eventSource': 0}
    return ordered(SCHED_KEYS, values, e)


def todo_item(ctx, e):
    n = ctx.next_id()
    # An integer eventID, as the schedule's: stock refuses a hex-string one ("TodoProtocol.cpp:1370 todo eventID is invalid or
    # missing", the batch discarded; acceptance rehearsal 2026-12-06). A logged-key override may still give any value.
    values = {'eventType': 1, 'eventID': 200000000 + 7919 * n, 'createTime': ctx.now_utc * 1000,
              'title': e.get('title', 'To-do %d' % n), 'isImportant': bool(e.get('important', False)), 'status': 0,
              'lastModifiedTime': ctx.now_utc, 'eventSource': 0}
    return ordered(TODO_KEYS, values, e)


def batches(entries, size):
    size = int(size) if size else max(1, len(entries))
    out = [entries[i:i + size] for i in range(0, len(entries), size)]
    return out or [[]]


def kind_schedule(ctx, fr):
    evs = [sched_event(ctx, e) for e in fr.get('events', [])]
    total = int(fr.get('total', len(evs)))
    parts = batches(evs, fr.get('batch'))
    return [(BIZ_TODO, PB_SCHEDULE, {'scheduleTotal': total, 'isLastBatch': i == len(parts) - 1, 'eventList': p},
             'schedule %d/%d events=%d total=%d' % (i + 1, len(parts), len(p), total)) for i, p in enumerate(parts)]


def kind_todo(ctx, fr):
    items = [todo_item(ctx, e) for e in fr.get('items', [])]
    total = int(fr.get('total', len(items)))
    parts = batches(items, fr.get('batch'))
    return [(BIZ_TODO, PB_TODO, {'total': total, 'isLastBatch': i == len(parts) - 1, 'eventList': p},
             'todo %d/%d items=%d total=%d' % (i + 1, len(parts), len(p), total)) for i, p in enumerate(parts)]


def launcher_cmd(cmd, data):
    """A launcher command as logged: {"cmd": .., "payload": {"value": 0, "mode": 0, "data": "<compact JSON as a string>"}}."""
    return {'cmd': cmd, 'payload': {'value': 0, 'mode': 0, 'data': jdump(data)}}


def kind_clock(ctx, fr):
    offset = int(fr.get('offset', ctx.offset))
    if 'utc' in fr:
        utc = int(fr['utc'])
    else:
        utc = local_secs(fr['local']) - offset if 'local' in fr else ctx.now_utc
    tz = fr.get('timezone', ctx.timezone)
    data = {'utc': str(utc), 'offset': offset, 'timezone': tz}
    return [(BIZ_LAUNCHER, PB_LAUNCHER_CMD, launcher_cmd('sync_time', data),
             'clock utc=%d local=%s offset=%d' % (utc, time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime(utc + offset)), offset))]


def kind_dashboard(ctx, fr):
    """dashboard_update with value 0 and a widget list, in the logged dashboard command's shape (frame 7 of the wire log:
    {"cmd": .., "payload": {"value": 0, "mode": 0, "data": "..", "ts": "0"}}). Stock 1.0.6.11: the command table at
    0x18216e74 maps "dashboard_update" to 2; processDashboardUpdate (0x105aee0c) needs value 0 (1..3 change nothing, more is
    refused); the data parser (0x1072e400) needs version 1, a JSON object with "widgets" an array of at most 6 integers
    1..6 without repeats, no "widgets_v2", and an optional integer "simple_mode" 0..2."""
    widgets = fr.get('widgets', [2, 3])
    if (not isinstance(widgets, list) or not 1 <= len(widgets) <= 6 or len(set(widgets)) != len(widgets) or
            not all(type(w) is int and 1 <= w <= 6 for w in widgets)):
        sys.exit('dashboard: widgets must be 1 to 6 different integers 1..6 (stock refuses anything else): %r' % (widgets,))
    data = {'widgets': widgets}
    if 'simple_mode' in fr:
        if type(fr['simple_mode']) is not int or not 0 <= fr['simple_mode'] <= 2:
            sys.exit('dashboard: simple_mode must be 0, 1 or 2: %r' % (fr['simple_mode'],))
        data = {'simple_mode': fr['simple_mode'], 'widgets': widgets}
    obj = {'cmd': 'dashboard_update', 'payload': {'value': 0, 'mode': 0, 'data': jdump(data), 'ts': '0'}}
    return [(BIZ_LAUNCHER, PB_DASHBOARD, obj, 'dashboard_update widgets=%s' % ','.join(str(w) for w in widgets))]


def kind_raw(ctx, fr):
    return [(int(fr['biz']), int(fr['type']), fr['json'], 'raw biz=%d type=%d' % (int(fr['biz']), int(fr['type'])))]


def kind_weather(ctx, fr):
    """Stage 4c (C10): the current weather as logged (out/ascii frame 35): data {location, icon, temp}, then "ts"."""
    data = {'location': fr.get('location', ''), 'icon': int(fr.get('icon', 0)), 'temp': int(fr.get('temp', 0))}
    obj = launcher_cmd('current_weather_update', data)
    obj['payload']['ts'] = str(int(fr.get('ts', ctx.now_utc)))
    return [(BIZ_LAUNCHER, 18, obj, 'weather location=%s icon=%d temp=%d' % (data['location'], data['icon'], data['temp']))]


def kind_units(ctx, fr):
    """Stage 4c (C10): the unit settings as logged (out/ascii frame 6); stock's own spelling of the command."""
    data = {'date_format': fr.get('date_format', 'yyyy/M/d'), 'time_format': int(fr.get('time_format', 1)),
            'temp_unit': int(fr.get('temp_unit', 1)), 'measurement': int(fr.get('measurement', 2))}
    return [(BIZ_LAUNCHER, PB_LAUNCHER_CMD, launcher_cmd('system_unints_config', data), 'units temp_unit=%d' % data['temp_unit'])]


# --- route and music (stage 4c, C10.12): TurboIO's own packets as files on stock's file share (business 0x11) ---------------
# The board's turn and now-playing lines read TSLive (focus_menu_native.c tile_live): the navigation slot's route session
# (nav_service.c, nav_runtime.c) and the music slot's state (music_service.c, music.c). The phone sends both as files through
# stock's file share (ios-addon TNVTransport.m: rayneonet_sendFile of "turbo-navigation.tnv"; MusicBridge.m: "turbo-music.tmu").
# Stock 1.0.6.11 receives business 0x11 in ft_on_file_transfer_recv 0x105136d8: the payload is a protobuf-c
# filetransfer.TransferMessage (its protobuf-c descriptor; no PbMsg, no cmd string), oneof 1 file_info_sync {1 uuid, 2 file_name,
# 3 file_size (uint64), 4 md5, 5 bus_id}, 4 file_chunk {1 uuid, 2 chunk_id, 3 chunk_start (uint64), 4 chunk_size, 5 chunk_data}.
# The receiver 0x10513370: a sync while a file is being received is refused ("file is recving, reject"); uuid, name and md5
# are copied with snprintf into 64, 256 and 64 bytes; a size of 0x1400001 or more is refused ("file too large"); the buffer is
# malloc(size). A chunk whose uuid differs (strcmp) resets the receiver ("uuid error"); chunk_data is copied to buffer +
# chunk_start before any bound check (so the tool refuses a chunk past the size); chunk_size must equal the data's length
# ("size mismatch" resets); received = max(received, start + size); at received >= size the MD5 of the buffer, upper-case hex,
# is compared with md5 by strcasecmp ("md5 check fail" resets); on a match the callbacks (0x10512fc4 -> 0x10523ec0, slot +0x18)
# get {data, declared = size, file_name, uuid, route = bus_id, complete = 1, received}. TurboIO's hook (menu10.c tio_hook_file)
# passes a file named exactly "turbo-music.tmu" to tm_file_receive and "turbo-navigation.tnv" to tn_file_receive, which need
# complete 1, received == declared and a valid packet, then queue it to the launcher (tm_/tn_message_dispatch). Each packet is
# two frames here: the sync and one chunk (the receiver's first request is start 0, at most 0x5000 bytes: a packet is at most
# 4,096). Zero fields are left out, as the phone's SwiftProtobuf does (ios-file-share-and-protobuf.md C11). The tool cannot
# model time: a route that went silent (60 s without an update, 30 s without a packet) or a music session the view closed ends
# in the firmware, and a later packet of it is answered NO_SESSION there although the tool wrote it.
BIZ_FILE = 0x11
FILE_BUS_ID = 17                           # the phone's metadata bus_id (ios-file-share-and-protobuf.md C14)
FILE_SIZE_MAX = 0x1400000                  # stock refuses 0x1400001 and more
FILE_CHUNK_MAX = 0x5000                    # stock's first chunk request
UUID_MAX, NAME_MAX = 63, 255               # stock's snprintf buffers less the NUL
MUSIC_FILE, ROUTE_FILE = 'turbo-music.tmu', 'turbo-navigation.tnv'
TM_OPS = {'open': 1, 'clock': 2, 'cover': 3, 'lyrics': 4, 'close': 5, 'query': 6}
TN_OPS = {'start': 1, 'update': 2, 'heartbeat': 3, 'stop': 4, 'mode': 5, 'query': 6}
TN_ICONS = {'unknown': 0, 'straight': 1, 'left': 2, 'right': 3, 'slight_left': 4, 'slight_right': 5, 'sharp_left': 6,
            'sharp_right': 7, 'uturn': 8, 'roundabout': 9, 'arrive': 10}
PACKET_MAX = 4096                          # TM_PACKET_MAX, TN_PACKET_MAX


def pb_key(field, wire):
    return varint(field << 3 | wire)


def pb_bytes(field, b):
    return pb_key(field, 2) + varint(len(b)) + b


def pb_uint(field, n):                     # proto3: a zero value is left out
    return pb_key(field, 0) + varint(n) if n else b''


def file_frames(name, data, uuid, what):
    """The two TransferMessage payloads of one file: FileInfoSync and one FileChunk with the whole file."""
    u = str(uuid).encode()
    if not 1 <= len(u) <= UUID_MAX:
        sys.exit('%s: uuid must be 1 to %d bytes (stock keeps %d and compares the chunk\'s with strcmp): %r' % (what, UUID_MAX, UUID_MAX, uuid))
    n = name.encode()
    if not 1 <= len(n) <= NAME_MAX:
        sys.exit('%s: file name must be 1 to %d bytes' % (what, NAME_MAX))
    if not 0 < len(data) <= min(FILE_CHUNK_MAX, FILE_SIZE_MAX):
        sys.exit('%s: a file of %d bytes does not fit one chunk (1 to %d)' % (what, len(data), FILE_CHUNK_MAX))
    md5 = hashlib.md5(data).hexdigest().encode()
    sync = pb_bytes(1, pb_bytes(1, u) + pb_bytes(2, n) + pb_uint(3, len(data)) + pb_bytes(4, md5) + pb_uint(5, FILE_BUS_ID))
    chunk = pb_bytes(4, pb_bytes(1, u) + pb_uint(2, 0) + pb_uint(3, 0) + pb_uint(4, len(data)) + pb_bytes(5, data))
    return [(BIZ_FILE, None, sync, '%s: FileInfoSync %s %d B md5 %s' % (what, name, len(data), md5.decode())),
            (BIZ_FILE, None, chunk, '%s: FileChunk 0+%d' % (what, len(data)))]


def u32le(v):
    return struct.pack('<I', v & 0xffffffff)


def int_in(fr, key, lo, hi, default, what):
    v = fr.get(key, default)
    if type(v) is bool or not isinstance(v, int) or not lo <= v <= hi:
        sys.exit('%s: %s must be an integer %d..%d (the firmware refuses anything else): %r' % (what, key, lo, hi, v))
    return v


def text_field(s, cap, what, key):
    """A UTF-8 text the firmware accepts (music.c utf8, nav_runtime.c text_ok: valid UTF-8, no control characters)."""
    b = str(s).encode('utf-8')
    if len(b) > cap:
        sys.exit('%s: %s is %d bytes, at most %d' % (what, key, len(b), cap))
    if any(c < 32 or c == 127 for c in b):
        sys.exit('%s: %s has a control character (the firmware refuses it)' % (what, key))
    return b


def session(ctx, name):
    if not hasattr(ctx, 'live'):
        ctx.live = {}
    return ctx.live.setdefault(name, {'sid': 0, 'seq': 0, 'gen': 0, 'active': False, 'last_sid': 0})


def kind_music(ctx, fr):
    """A TMU1 packet (music.c tm_decode, tm_receive) as turbo-music.tmu: op open | clock | close | query; open and clock carry
    the 208-byte state: position_ms, duration_ms (each at most 86,400,000), playing (bool), mode 0..2 (0: the view sleeps 30 s
    after the last packet; 1 and 2: 30 and 60 s after the wake), event_ack, title (at most 95 bytes) and artist (at most 79).
    sid, gen and seq (each 1..2^32-1) default to 1, 1 and the last seq + 1. Refused as the firmware refuses (unless the frame
    says "expect_refused": true): an op other than open after a close or with another sid or generation (NO_SESSION), a seq
    not above the last of the sid, a lower sid or generation (STALE). The board shows the title while playing is set and the
    last accepted packet is under 30 s old (C4). An open opens the music view (music_service.c enter)."""
    what = 'music'
    op = fr.get('op', 'open')
    if op not in TM_OPS or op in ('cover', 'lyrics'):
        sys.exit('%s: op must be open, clock, close or query: %r' % (what, op))
    s = session(ctx, 'music')
    sid = int_in(fr, 'sid', 1, 0xffffffff, s['sid'] or 1, what)
    gen = int_in(fr, 'gen', 1, 0xffffffff, s['gen'] if s['gen'] and sid == s['sid'] else 1, what)
    seq = int_in(fr, 'seq', 1, 0xffffffff, s['seq'] + 1 if sid == s['sid'] else 1, what)
    if not fr.get('expect_refused'):
        if sid < s['sid'] or (sid == s['sid'] and (seq <= s['seq'] or gen < s['gen'])):
            sys.exit('%s: sid %d gen %d seq %d is not newer than sid %d gen %d seq %d (the firmware answers STALE)' % (what, sid, gen, seq, s['sid'], s['gen'], s['seq']))
        if op != 'open' and (sid != s['sid'] or gen != s['gen'] or not s['active']):
            sys.exit('%s: %s without an open session of sid %d gen %d (the firmware answers NO_SESSION)' % (what, op, sid, gen))
    body = b''
    if op in ('open', 'clock'):
        title = text_field(fr.get('title', ''), 95, what, 'title')
        artist = text_field(fr.get('artist', ''), 79, what, 'artist')
        pos = int_in(fr, 'position_ms', 0, 86400000, 0, what)
        dur = int_in(fr, 'duration_ms', 0, 86400000, 240000, what)
        mode = int_in(fr, 'mode', 0, 2, 0, what)
        ack = int_in(fr, 'event_ack', 0, 0xffffffff, 0, what)
        playing = fr.get('playing', True)
        if type(playing) is not bool:
            sys.exit('%s: playing must be true or false: %r' % (what, playing))
        body = (u32le(pos) + u32le(dur) + bytes([1 if playing else 0, mode, 0, 0]) + u32le(ack) + title.ljust(96, b'\0') +
                artist.ljust(80, b'\0') + bytes(16))
    pkt = bytearray(b'TMU1' + bytes([1, TM_OPS[op], 0, 0]) + u32le(sid) + u32le(gen) + u32le(seq) + u32le(len(body)) + bytes(8) + body)
    pkt[24:28] = u32le(crc32(bytes(pkt)))    # CRC-32 over the packet with its CRC field (24..27) zero (tm_encode)
    if not fr.get('expect_refused'):
        s.update(sid=sid, gen=gen, seq=seq, active=op != 'close' and (op == 'open' or s['active']))
    uuid = fr.get('uuid', 'tio-music-%08x-%08x-%08x' % (sid, gen, seq))
    note = '%s sid=%d gen=%d seq=%d' % (op, sid, gen, seq)
    if body:
        note += ' playing=%d title=%s' % (body[8], fr.get('title', ''))
    return file_frames(MUSIC_FILE, bytes(pkt), uuid, 'music ' + note)


def kind_route(ctx, fr):
    """A TNV1 packet (nav_runtime.c tn_packet_valid, handle) as turbo-navigation.tnv: op start | update | heartbeat | stop |
    mode | query. start and update carry the scene: icon (a name of TN_ICONS or 0..10), distance_m (0..1,000,000, the next
    turn), remaining_m (0..10,000,000), remaining_s (0..604,800), heading 0..359, x and y 0..1023, mode 0..1, road (at most 96
    bytes), turn (at most 48), points (at most 32 [x, y] pairs, 0..1023). sid and seq (1..2^32-1) default to the next route
    and the last seq + 1. Refused as the firmware refuses (unless "expect_refused": true): a start whose sid is not above the
    last route's or the running one's (STALE), any other op without a running route of that sid (NO_SESSION), a seq not above
    the last of the sid (STALE). A start opens the navigation page (nav_service.c enter); the turn line shows while the route
    is connected and not stale: an update under 60 s old and a packet under 30 s old (nav_live.h, tn_tick)."""
    what = 'route'
    op = fr.get('op', 'start')
    if op not in TN_OPS:
        sys.exit('%s: op must be one of %s: %r' % (what, ', '.join(TN_OPS), op))
    s = session(ctx, 'route')
    sid = int_in(fr, 'sid', 1, 0xffffffff, max(s['last_sid'], s['sid']) + 1 if op == 'start' else (s['sid'] or 1), what)
    seq = int_in(fr, 'seq', 1, 0xffffffff, s['seq'] + 1 if sid == s['sid'] else 1, what)
    if not fr.get('expect_refused'):
        if sid == s['sid'] and seq <= s['seq']:
            sys.exit('%s: seq %d is not above %d of sid %d (the firmware answers STALE)' % (what, seq, s['seq'], sid))
        if op == 'start' and (sid <= s['last_sid'] or (s['active'] and sid <= s['sid'])):
            sys.exit('%s: start sid %d is not above the last route\'s sid (the firmware answers STALE)' % (what, sid))
        if op != 'start' and (not s['active'] or sid != s['sid']):
            sys.exit('%s: %s without a running route of sid %d (the firmware answers NO_SESSION)' % (what, op, sid))
    body = b''
    if op in ('start', 'update'):
        icon = fr.get('icon', 'right')
        icon = TN_ICONS.get(icon, icon) if isinstance(icon, str) else icon
        if type(icon) is not int or not 0 <= icon < len(TN_ICONS):
            sys.exit('%s: icon must be one of %s or 0..10: %r' % (what, ', '.join(TN_ICONS), fr.get('icon')))
        pts = fr.get('points', [])
        if not isinstance(pts, list) or len(pts) > 32 or not all(isinstance(p, list) and len(p) == 2 and all(type(v) is int and 0 <= v <= 1023 for v in p) for p in pts):
            sys.exit('%s: points must be at most 32 [x, y] pairs of integers 0..1023' % what)
        road = text_field(fr.get('road', ''), 96, what, 'road')
        turn = text_field(fr.get('turn', ''), 48, what, 'turn')
        body = (bytes([icon, len(pts), int_in(fr, 'mode', 0, 1, 0, what), 0]) +
                u32le(int_in(fr, 'distance_m', 0, 1000000, 300, what)) + u32le(int_in(fr, 'remaining_m', 0, 10000000, 2400, what)) +
                u32le(int_in(fr, 'remaining_s', 0, 604800, 600, what)) +
                struct.pack('<HHH', int_in(fr, 'heading', 0, 359, 0, what), int_in(fr, 'x', 0, 1023, 512, what), int_in(fr, 'y', 0, 1023, 512, what)) +
                bytes([len(road), len(turn)]) + road + turn + b''.join(struct.pack('<HH', x, y) for x, y in pts))
    elif op == 'mode':
        body = bytes([int_in(fr, 'mode', 0, 1, 0, what)])
    pkt = bytearray(b'TNV1' + bytes([1, TN_OPS[op], 0, 0]) + u32le(sid) + u32le(seq) + u32le(len(body)) + bytes(12) + body)
    pkt[20:24] = u32le(crc32(bytes(pkt)))    # CRC-32 over the packet with its CRC field (20..23) zero (wire_crc)
    if not fr.get('expect_refused'):
        if op == 'start':
            if s['active']:
                s['last_sid'] = s['sid']     # a background route is replaced by a newer one
            s['active'] = True
        elif op == 'stop':
            s['active'] = False; s['last_sid'] = sid
        s.update(sid=sid, seq=seq)
    uuid = fr.get('uuid', 'tio-route-%08x-%08x' % (sid, seq))
    note = '%s sid=%d seq=%d' % (op, sid, seq)
    if op in ('start', 'update'):
        note += ' %dm %s' % (struct.unpack('<I', body[4:8])[0], fr.get('road', ''))
    return file_frames(ROUTE_FILE, bytes(pkt), uuid, 'route ' + note)


DATA_KINDS = {'clock': kind_clock, 'schedule': kind_schedule, 'todo': kind_todo, 'dashboard': kind_dashboard, 'raw': kind_raw,
              'weather': kind_weather, 'units': kind_units,   # stage 4c: weather and units
              'music': kind_music, 'route': kind_route}       # stage 4c C10.12: TurboIO packets on stock's file share (business 0x11)


def ble_pieces(fr, write_len):             # dirty/emu/replay/mkreplay.py pieces()
    B = write_len - 3
    if len(fr) <= B:
        return [fr]
    out, i = [fr[:B - 6]], B - 6
    while i < len(fr):
        out.append(fr[i:i + B]); i += B
    return out


def cmd_data(args, spec):
    ctx = DataCtx(spec)
    os.makedirs(args.out, exist_ok=True)
    frames, payloads, pieces_bin = bytearray(), bytearray(), bytearray()
    rows, prows, jl = [], [], []
    t, fseq, first = 0.0, args.frame_seq, True
    for fr in spec.get('frames', []):
        kind = fr.get('kind')
        if kind not in DATA_KINDS:
            sys.exit('unknown data frame kind: %r (known: %s)' % (kind, ', '.join(sorted(DATA_KINDS))))
        for biz, pb_type, obj, note in DATA_KINDS[kind](ctx, fr):
            if 't' in fr:
                t = float(fr['t'])
            elif not first:
                t += args.gap_ms / 1000.0
            first = False
            pl = obj if pb_type is None else pbmsg(pb_type, obj)   # None: a raw payload (business 0x11 TransferMessage)
            pb_type = '-' if pb_type is None else pb_type
            f = frame(fseq, pl, biz)
            ps = ble_pieces(f, args.write_len)
            fo = 0
            for k, p in enumerate(ps):
                prows.append([len(rows), k, len(pieces_bin), len(p), fo])
                pieces_bin.extend(p); fo += len(p)
            rows.append([len(rows), '%.3f' % t, biz, pb_type, kind, len(pl), len(payloads), hashlib.sha256(pl).hexdigest(),
                         len(frames), len(f), fseq, len(ps), hashlib.sha256(f).hexdigest(), note])
            jl.append(json.dumps({'index': len(jl), 'biz': biz, 'payload_hex': pl.hex()}))
            payloads.extend(pl); frames.extend(f)
            fseq = fseq + 1 if fseq < 0xffff else 1
    for name, b in (('frames.bin', frames), ('payloads.bin', payloads), ('pieces.bin', pieces_bin)):
        open(os.path.join(args.out, name), 'wb').write(b)
    open(os.path.join(args.out, 'payloads.jsonl'), 'w').write(''.join(x + '\n' for x in jl))
    with open(os.path.join(args.out, 'frames.tsv'), 'w', encoding='utf-8') as f:
        f.write('\t'.join(['index', 't_rel_s', 'biz', 'pb_type', 'kind', 'payload_len', 'payload_off', 'sha256_payload',
                           'frame_off', 'frame_len', 'seq', 'pieces', 'sha256_frame', 'note']) + '\n')
        for r in rows:
            f.write('\t'.join(str(x) for x in r) + '\n')
    with open(os.path.join(args.out, 'pieces.tsv'), 'w') as f:
        f.write('index\tpiece\tpieces_off\tlen\tframe_off_in_frame\n')
        for r in prows:
            f.write('\t'.join(str(x) for x in r) + '\n')
    print(json.dumps({'frames': len(rows), 'frames_bin': len(frames), 'frames_sha256': hashlib.sha256(frames).hexdigest(),
                      'payloads_sha256': hashlib.sha256(payloads).hexdigest(), 'pieces': len(prows),
                      'now_utc': ctx.now_utc, 'offset': ctx.offset}, ensure_ascii=False))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    r = sub.add_parser('record'); r.add_argument('spec'); r.add_argument('-o', '--out', required=True)
    f = sub.add_parser('files'); f.add_argument('spec', nargs='?'); f.add_argument('-o', '--out', required=True)
    f.add_argument('--gen', type=lambda x: int(x, 0), required=True); f.add_argument('--bank', type=int, default=0)
    f.add_argument('--reset', action='store_true'); f.add_argument('--torn', type=int); f.add_argument('--pad-to', type=int)
    f.add_argument('--bad-crc32', action='store_true'); f.add_argument('--zero-magic', action='store_true')
    g = sub.add_parser('frames'); g.add_argument('spec'); g.add_argument('-o', '--out', required=True)
    g.add_argument('--client', type=lambda x: int(x, 0), default=1); g.add_argument('--gen', type=lambda x: int(x, 0), default=0)
    g.add_argument('--steps', default='query;begin;chunks;commit'); g.add_argument('--gap-ms', type=float, default=100.0)
    g.add_argument('--seq', type=lambda x: int(x, 0), default=1); g.add_argument('--frame-seq', type=lambda x: int(x, 0), default=1)
    k = sub.add_parser('token'); k.add_argument('client', type=lambda x: int(x, 0))
    d = sub.add_parser('data'); d.add_argument('spec'); d.add_argument('-o', '--out', required=True)
    d.add_argument('--frame-seq', type=lambda x: int(x, 0), default=1); d.add_argument('--gap-ms', type=float, default=100.0)
    d.add_argument('--write-len', type=int, default=509)
    args = ap.parse_args()
    if args.cmd == 'token':
        print('%08x' % test_token(args.client)); return
    if args.cmd == 'data':
        cmd_data(args, json.load(open(args.spec, encoding='utf-8'))); return
    rec = b''
    if getattr(args, 'spec', None):
        rec = record_bytes(json.load(open(args.spec)))
    if args.cmd == 'record':
        open(args.out, 'wb').write(rec)
        print(json.dumps({'len': len(rec), 'crc16': '%04x' % struct.unpack('<H', rec[-2:])[0], 'sha256': hashlib.sha256(rec).hexdigest()}))
    elif args.cmd == 'files':
        if args.bank not in (0, 1):
            sys.exit('bank is 0 or 1')
        if not args.reset and not rec:
            sys.exit('files needs a record file or --reset')
        b = bytearray(file_bytes(rec, args.gen, args.reset))
        if args.bad_crc32:
            b[-1] ^= 0xff
        if args.zero_magic:
            b[0:4] = b'\0\0\0\0'
        if args.torn is not None:
            b = b[:args.torn]
        if args.pad_to is not None:
            b = b + bytes(max(0, args.pad_to - len(b)))
        os.makedirs(args.out, exist_ok=True)
        p = os.path.join(args.out, 'turbo_board_v1_%d.cfg' % args.bank)
        open(p, 'wb').write(b)
        print(json.dumps({'file': os.path.basename(p), 'bytes': len(b), 'gen': args.gen, 'record_len': 0 if args.reset else len(rec),
                          'sha256': hashlib.sha256(bytes(b)).hexdigest()}))
    elif args.cmd == 'frames':
        cmd_frames(args, rec)


if __name__ == '__main__':
    main()
