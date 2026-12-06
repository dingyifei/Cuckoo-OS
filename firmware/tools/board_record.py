#!/usr/bin/env python3
"""EMU-ONLY board stage 4a (BUILD-STAGE4.md A0): test records into the emulator. Host only: no device, no emulator, no
network. It writes

  record  the version 2 record bytes (DESIGN.md 18.5) from a record file (JSON, below), with its CRC-16;
  files   the two bank files turbo_board_v1_0.cfg / _1.cfg (BUILD-STAGE4.md A4) for the harness to seed into the data
          partition, also damaged ones (torn, oversize, bad CRC-32, zeroed magic) and the reset file;
  frames  the replay frames of a transfer (QUERY, BEGIN, CHUNKs, COMMIT, and GET, RESET, ABORT) in the board message family
          (A7), as RNLink frames of business 15 in the layout of dirty/emu/replay (mkreplay.py frame(): AA 55, L, seq,
          flags 0, business, payload, CRC-16/XMODEM), with the bare payloads for the payload-level route;
  token   the test token of a client id (TB_CFG_TEST_TOKEN 1; tb_cfg.h tb_cfg_test_token).

The record file:
  {"header": {"flags": 12, "beyond_left": [3, 0], "beyond_right": [4, 0], "select_ms": 0, "edge": [50, 30],
              "beyond_l2": [1, 0], "spare": 0, "generation": 0},
   "main": {"mode": 0, "items": 15, "soon": 15, "clock": [4, 2, 0, 0], "slots": [[0,0,0,0,0,0], [0,0,0,0,0,0]],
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
"""
import argparse, binascii, hashlib, json, os, struct, sys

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
    items = num(m.get('items', 15))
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
    args = ap.parse_args()
    if args.cmd == 'token':
        print('%08x' % test_token(args.client)); return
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
