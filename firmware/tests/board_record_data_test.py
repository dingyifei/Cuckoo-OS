#!/usr/bin/env python3
"""EMU-ONLY board stage 4b (BUILD-STAGE4.md B9, C10): checks of tools/board_record.py `data`, the phone's data frames for
the replay (schedule batch: business 22 type 5; to-do batch: business 22 type 6; the phone clock: business 15 type 5
sync_time; stage 4c: the weather, business 15 type 18 current_weather_update, and the units, business 15 type 5
system_unints_config). Host only: no device, no emulator, no network.

Every frame the tool writes is decoded here by code of this file, not the tool's: the RNLink header, the CRC-16 (checked with
binascii.crc_hqx, init 0, an independent implementation of poly 0x1021), the sequence, the PbMsg fields 1 to 6 and their
order, and the JSON (compact, logged key order, the values the DATA file asks for). payloads.bin, frames.tsv and pieces.bin
must agree with frames.bin. A mutation run (--mutate) checks that the decoder catches a flipped byte.

With --replay DIR (the replay tool's output for one variant, e.g. dirty/emu/replay/out/ascii), the logged sync_time,
schedule and to-do frames found in DIR are rebuilt by the tool from their decoded values and must equal the replay's frames
byte for byte (frame sequence included). Without it that part is skipped and says so.

  python3 -I firmware/tests/board_record_data_test.py [--replay DIR]
"""
from pathlib import Path
import argparse, binascii, calendar, hashlib, json, subprocess, sys, tempfile, time

FW = Path(__file__).resolve().parents[1]
TOOL = FW / 'tools/board_record.py'
SCHED_KEYS = ['eventType', 'eventID', 'createTime', 'title', 'startTime', 'endTime', 'location', 'isTomorrowSchedule', 'status',
              'localTimeOffset', 'lastModifiedTime', 'eventSource']
TODO_KEYS = ['eventType', 'eventID', 'createTime', 'title', 'isImportant', 'status', 'lastModifiedTime', 'eventSource']
FAILS = []


def check(cond, what):
    if not cond:
        FAILS.append(what)
        print('  FAIL', what)
    return cond


def run_tool(spec, out, *extra):
    p = Path(out) / 'data.json'
    p.write_text(json.dumps(spec, ensure_ascii=False), encoding='utf-8')
    r = subprocess.run([sys.executable, '-I', str(TOOL), 'data', str(p), '-o', str(out), *extra], capture_output=True, text=True)
    if r.returncode:
        raise SystemExit('tool failed: ' + r.stderr)
    return json.loads(r.stdout)


def uvarint(b, i):
    v = s = 0
    while True:
        x = b[i]; i += 1
        v |= (x & 0x7f) << s; s += 7
        if not x & 0x80:
            return v, i


def decode_pb(b):
    out, i = [], 0
    while i < len(b):
        key, i = uvarint(b, i)
        if key & 7 == 0:
            v, i = uvarint(b, i); out.append((key >> 3, 0, v))
        elif key & 7 == 2:
            n, i = uvarint(b, i); out.append((key >> 3, 2, b[i:i + n])); i += n
        else:
            raise ValueError('wire type %d' % (key & 7))
    return out


def decode_frames(blob):
    """[(seq, biz, payload, raw frame)]; raises on any header or CRC fault."""
    out, i = [], 0
    while i < len(blob):
        if blob[i:i + 2] != b'\xaa\x55':
            raise ValueError('magic at %d' % i)
        L = int.from_bytes(blob[i + 2:i + 4], 'big')
        body = blob[i + 4:i + 4 + L]
        if len(body) != L or L < 4:
            raise ValueError('short frame at %d' % i)
        crc = int.from_bytes(blob[i + 4 + L:i + 6 + L], 'big')
        if binascii.crc_hqx(body, 0) != crc:
            raise ValueError('CRC at %d' % i)
        if body[2] != 0:
            raise ValueError('flags at %d' % i)
        out.append((int.from_bytes(body[0:2], 'big'), body[3], body[4:], blob[i:i + 6 + L]))
        i += 6 + L
    return out


def message(payload):
    """(type, json object) of a phone PbMsg, checking the logged field list: 1=1, 2, 3 (JSON), 4 empty, 5=0, 6=0."""
    f = decode_pb(payload)
    shape = [(n, w) for n, w, _ in f]
    if shape != [(1, 0), (2, 0), (3, 2), (4, 2), (5, 0), (6, 0)]:
        raise ValueError('field list %r' % shape)
    if f[0][2] != 1 or f[3][2] != b'' or f[4][2] != 0 or f[5][2] != 0:
        raise ValueError('fixed field values')
    text = f[2][2].decode('utf-8')
    obj = json.loads(text)
    if json.dumps(obj, ensure_ascii=False, separators=(',', ':')) != text:
        raise ValueError('JSON not compact or not round-trip')
    return f[1][2], obj


def transfer(payload):
    """A business 0x11 payload: stock's filetransfer.TransferMessage (its protobuf-c descriptor in the 1.0.6.11 AP), one
    member: 1 file_info_sync {1 uuid, 2 file_name, 3 file_size, 4 md5, 5 bus_id} or 4 file_chunk {1 uuid, 2 chunk_id,
    3 chunk_start, 4 chunk_size, 5 chunk_data}. Returns {'member': 'sync'|'chunk', field name: value}; zero fields absent."""
    f = decode_pb(payload)
    if len(f) != 1 or f[0][1] != 2 or f[0][0] not in (1, 4):
        raise ValueError('not one file_info_sync or file_chunk member: %r' % [(n, w) for n, w, _ in f])
    names = {1: ('uuid', 'file_name', 'file_size', 'md5', 'bus_id'), 4: ('uuid', 'chunk_id', 'chunk_start', 'chunk_size', 'chunk_data')}[f[0][0]]
    wires = {1: (2, 2, 0, 2, 0), 4: (2, 0, 0, 0, 2)}[f[0][0]]
    out, last = {'member': 'sync' if f[0][0] == 1 else 'chunk'}, 0
    for n, w, v in decode_pb(f[0][2]):
        if not 1 <= n <= 5 or w != wires[n - 1] or n <= last:
            raise ValueError('field %d wire %d out of place' % (n, w))
        last = n
        if w == 0 and v == 0:
            raise ValueError('zero field %d written (the phone leaves zero fields out)' % n)
        out[names[n - 1]] = v.decode('utf-8') if w == 2 and names[n - 1] != 'chunk_data' else v
    return out


def verify_dir(d, write_len=509):
    """Decode everything in a data output folder; returns [(seq, biz, type, obj)]. Every consistency fault is a FAIL."""
    d = Path(d)
    blob, pay, pcs = (d / 'frames.bin').read_bytes(), (d / 'payloads.bin').read_bytes(), (d / 'pieces.bin').read_bytes()
    try:
        frs = decode_frames(blob)
    except ValueError as e:
        check(False, '%s: frames.bin: %s' % (d.name, e)); return None
    rows = [l.split('\t') for l in (d / 'frames.tsv').read_text(encoding='utf-8').splitlines()]
    head, rows = rows[0], rows[1:]
    col = {k: i for i, k in enumerate(head)}
    check(len(rows) == len(frs), '%s: frames.tsv rows %d vs %d frames' % (d.name, len(rows), len(frs)))
    out, off, poff = [], 0, 0
    jl = [json.loads(l) for l in (d / 'payloads.jsonl').read_text().splitlines()]
    for k, ((seq, biz, payload, raw), r) in enumerate(zip(frs, rows)):
        check(int(r[col['frame_off']]) == off and int(r[col['frame_len']]) == len(raw), '%s: frame %d offset/len' % (d.name, k))
        check(r[col['sha256_frame']] == hashlib.sha256(raw).hexdigest(), '%s: frame %d sha256' % (d.name, k))
        check(int(r[col['payload_off']]) == poff and pay[poff:poff + len(payload)] == payload, '%s: payload %d slice' % (d.name, k))
        check(r[col['sha256_payload']] == hashlib.sha256(payload).hexdigest(), '%s: payload %d sha256' % (d.name, k))
        check(int(r[col['biz']]) == biz and int(r[col['seq']]) == seq, '%s: frame %d biz/seq column' % (d.name, k))
        check(jl[k]['payload_hex'] == payload.hex() and jl[k]['biz'] == biz, '%s: payloads.jsonl %d' % (d.name, k))
        try:
            t, obj = ('-', transfer(payload)) if biz == 0x11 else message(payload)   # stage 4c: the file share has no PbMsg
        except (ValueError, UnicodeDecodeError) as e:
            check(False, '%s: frame %d message: %s' % (d.name, k, e)); continue
        check(r[col['pb_type']] == str(t), '%s: frame %d type column' % (d.name, k))
        out.append((seq, biz, t, obj))
        off += len(raw); poff += len(payload)
    check(off == len(blob) and poff == len(pay), '%s: trailing bytes' % d.name)
    # Pieces: reassemble per frame; B = M - 3; first piece B - 6 when split; no continuation starts with AA 55.
    B = write_len - 3
    prow = [l.split('\t') for l in (d / 'pieces.tsv').read_text().splitlines()[1:]]
    for k, (_, _, _, raw) in enumerate(frs):
        mine = [p for p in prow if int(p[0]) == k]
        parts = [pcs[int(p[2]):int(p[2]) + int(p[3])] for p in mine]
        check(b''.join(parts) == raw, '%s: pieces of frame %d reassemble' % (d.name, k))
        want = [len(raw)] if len(raw) <= B else [B - 6] + [min(B, len(raw) - (B - 6) - B * j) for j in range((len(raw) - (B - 6) + B - 1) // B)]
        check([len(p) for p in parts] == want, '%s: piece sizes of frame %d %r want %r' % (d.name, k, [len(p) for p in parts], want))
        check(all(p[:2] != b'\xaa\x55' for p in parts[1:]), '%s: continuation of frame %d starts with AA 55' % (d.name, k))
        check(int(rows[k][col['pieces']]) == len(parts), '%s: pieces column of frame %d' % (d.name, k))
    check(sum(int(p[3]) for p in prow) == len(pcs), '%s: pieces.bin length' % d.name)
    return out


def utc_of(local, offset):
    return calendar.timegm(time.strptime(local, '%Y-%m-%d %H:%M:%S' if local.count(':') == 2 else '%Y-%m-%d %H:%M')) - offset


def test_main_set(tmp):
    print('$ the B12.11 set: clock, six events (today, an all-day one, tomorrow ones), three to-dos')
    off = -18000
    spec = {'now': '2026-12-04 13:47:05', 'offset': off, 'timezone': 'Etc/GMT+5', 'frames': [
        {'kind': 'clock'},
        {'kind': 'schedule', 'events': [
            {'title': 'Standup', 'start': '09:00', 'minutes': 15},
            {'title': 'Late review', 'start': '14:00', 'end': '15:00', 'location': 'Room 4'},
            {'title': 'Soon', 'start': '+12m', 'minutes': 30},
            {'title': 'Holiday', 'all_day': True},
            {'title': 'Tomorrow early', 'start': '08:30', 'tomorrow': True},
            {'title': '日程 六', 'start': '2026-12-05 10:00', 'end': '2026-12-05 11:30', 'tomorrow': True}]},
        {'kind': 'todo', 'items': [{'title': 'Buy milk'}, {'title': 'Call back', 'important': True}, {'title': '写报告'}]}]}
    d = Path(tmp) / 'main'; d.mkdir()
    res = run_tool(spec, d)
    got = verify_dir(d)
    if got is None:
        return
    check([(s, b, t) for s, b, t, _ in got] == [(1, 15, 5), (2, 22, 5), (3, 22, 6)], 'frame list (seq, biz, type): %r' % [(s, b, t) for s, b, t, _ in got])
    now = utc_of('2026-12-04 13:47:05', off)
    check(res['now_utc'] == now, 'now_utc %r' % res['now_utc'])
    clk = got[0][3]
    check(list(clk) == ['cmd', 'payload'] and clk['cmd'] == 'sync_time', 'clock keys')
    check(list(clk['payload']) == ['value', 'mode', 'data'] and clk['payload']['value'] == 0 and clk['payload']['mode'] == 0, 'clock payload keys')
    data = clk['payload']['data']
    check(isinstance(data, str), 'clock data is a JSON string')
    inner = json.loads(data)
    check(list(inner) == ['utc', 'offset', 'timezone'], 'clock inner keys %r' % list(inner))
    check(inner['utc'] == str(now) and isinstance(inner['utc'], str), 'clock utc is the string of now: %r' % inner['utc'])
    check(inner['offset'] == off and inner['timezone'] == 'Etc/GMT+5', 'clock offset/timezone')
    sch = got[1][3]
    check(list(sch) == ['scheduleTotal', 'isLastBatch', 'eventList'], 'schedule keys')
    check(sch['scheduleTotal'] == 6 and sch['isLastBatch'] is True and len(sch['eventList']) == 6, 'schedule total / last / count')
    evs = sch['eventList']
    check(all(list(e) == SCHED_KEYS for e in evs), 'event key order')
    check(len({e['eventID'] for e in evs}) == 6 and all(isinstance(e['eventID'], int) for e in evs), 'event ids unique ints')
    check(all(e['eventType'] == 0 and e['status'] == 0 and e['eventSource'] == 0 and e['localTimeOffset'] == off for e in evs), 'event fixed fields')
    check(all(e['createTime'] == now * 1000 == e['lastModifiedTime'] for e in evs), 'event createTime/lastModifiedTime in ms')
    want = [(utc_of('2026-12-04 09:00', off), utc_of('2026-12-04 09:15', off), False),
            (utc_of('2026-12-04 14:00', off), utc_of('2026-12-04 15:00', off), False),
            (now + 720, now + 720 + 1800, False),
            (utc_of('2026-12-04 00:00', off), utc_of('2026-12-05 00:00', off), False),
            (utc_of('2026-12-05 08:30', off), utc_of('2026-12-05 09:30', off), True),
            (utc_of('2026-12-05 10:00', off), utc_of('2026-12-05 11:30', off), True)]
    for k, (e, (s, en, tm)) in enumerate(zip(evs, want)):
        check((e['startTime'], e['endTime'], e['isTomorrowSchedule']) == (s, en, tm),
              'event %d times %r want %r' % (k, (e['startTime'], e['endTime'], e['isTomorrowSchedule']), (s, en, tm)))
    # The board's whole-day rule (tb_text.h tb_all_day): local start 00:00 and at least 86,340 s.
    hd = evs[3]
    check((hd['startTime'] + off) % 86400 == 0 and hd['endTime'] - hd['startTime'] >= 86340, 'all-day event meets tb_all_day')
    check(all(not ((e['startTime'] + off) % 86400 == 0 and e['endTime'] - e['startTime'] >= 86340) for i, e in enumerate(evs) if i != 3), 'only the all-day event is whole-day')
    check(evs[1]['location'] == 'Room 4' and evs[0]['location'] == '' and evs[5]['title'] == '日程 六', 'event location/title')
    td = got[2][3]
    check(list(td) == ['total', 'isLastBatch', 'eventList'] and td['total'] == 3 and td['isLastBatch'] is True, 'to-do keys/total')
    items = td['eventList']
    check(all(list(e) == TODO_KEYS for e in items), 'to-do key order')
    check([e['title'] for e in items] == ['Buy milk', 'Call back', '写报告'] and [e['isImportant'] for e in items] == [False, True, False], 'to-do titles/important')
    check(all(type(e['eventID']) is int and 0 < e['eventID'] < 2 ** 31 for e in items), 'to-do ids are integers (stock refuses a string id)')
    check(not any(isinstance(e['eventID'], int) and e['eventID'] in {s['eventID'] for s in evs} for e in items), 'to-do ids apart from event ids')
    check(len({e['eventID'] for e in items}) == 3, 'to-do ids unique')
    check(all(e['eventType'] == 1 and e['createTime'] == now * 1000 and e['lastModifiedTime'] == now for e in items), 'to-do times (ms / s as logged)')
    check(got[1][3] and len((d / 'frames.bin').read_bytes()) > 506 and int((d / 'frames.tsv').read_text().splitlines()[2].split('\t')[11]) >= 2,
          'the six-event frame is longer than one write and is split into pieces')


def test_tomorrow_fixture(tmp):
    """TMG24: tests/board_tomorrow_data.json, the day-marker fixture the emulator replay uses: its tomorrow events carry
    isTomorrowSchedule true and start on the day after "now" (local), the today one false on now's day, the all-day one
    meets tb_all_day on that next day, and the titles go through as given."""
    print('$ the TMG24 day-marker fixture (board_tomorrow_data.json)')
    spec = json.loads((FW / 'tests/board_tomorrow_data.json').read_text(encoding='utf-8'))
    d = Path(tmp) / 'tomorrow'; d.mkdir()
    res = run_tool(spec, d)
    got = verify_dir(d)
    if got is None:
        return
    off = spec['offset']
    now = utc_of(spec['now'], off)
    check(res['now_utc'] == now, 'tomorrow fixture now_utc %r' % res['now_utc'])
    check([(b, t) for _, b, t, _ in got] == [(15, 5), (15, 18), (22, 5), (22, 6), (22, 5), (22, 5)], 'tomorrow fixture frame list')
    today = (now + off) // 86400
    batches = [g[3]['eventList'] for g in got if (g[1], g[2]) == (22, 5)]
    want = [s['events'] for s in spec['frames'] if s['kind'] == 'schedule']
    check(len(batches) == len(want) == 3, 'tomorrow fixture: three schedule batches')
    n_tomorrow = 0
    for evs, ws in zip(batches, want):
        check([e['title'] for e in evs] == [w['title'] for w in ws], 'tomorrow fixture titles %r' % [e['title'] for e in evs])
        for e, w in zip(evs, ws):
            tm = bool(w.get('tomorrow', False))
            n_tomorrow += tm
            day = (e['startTime'] + off) // 86400
            check(e['isTomorrowSchedule'] is tm and day == today + (1 if tm else 0),
                  'tomorrow fixture %r: flag %r day %+d' % (w['title'], e['isTomorrowSchedule'], day - today))
            whole = (e['startTime'] + off) % 86400 == 0 and e['endTime'] - e['startTime'] >= 86340
            check(whole == bool(w.get('all_day', False)), 'tomorrow fixture %r: whole-day %r' % (w['title'], whole))
            if 'start' in w and ':' in w['start']:
                hh, mm = (int(x) for x in w['start'].split(':'))
                check((e['startTime'] + off) % 86400 == hh * 3600 + mm * 60, 'tomorrow fixture %r: local start' % w['title'])
    check(n_tomorrow == 7, 'tomorrow fixture: seven tomorrow events, %d' % n_tomorrow)


def test_batches_and_options(tmp):
    print('$ batches (64 events in tens, 0 events), --frame-seq wrap, t, raw, overrides, refusals')
    d = Path(tmp) / 'batch'; d.mkdir()
    evs = [{'title': 'E%02d' % i, 'start': '+%dm' % (10 + i)} for i in range(64)]
    run_tool({'frames': [{'kind': 'schedule', 'events': evs, 'batch': 10, 't': 2.5},
                         {'kind': 'schedule', 'events': []},
                         {'kind': 'todo', 'items': [{'title': 'x'}], 'total': 5},
                         {'kind': 'raw', 'biz': 15, 'type': 18, 'json': {'cmd': 'x', 'n': 1}},
                         {'kind': 'schedule', 'events': [{'title': 'kept', 'start': '10:00', 'eventID': 77, 'status': 2}]}]},
             d, '--frame-seq', '0xfffe', '--gap-ms', '50')
    got = verify_dir(d)
    if got is None:
        return
    check(len(got) == 7 + 1 + 1 + 1 + 1, 'frame count %d' % len(got))
    check([s for s, *_ in got[:4]] == [0xfffe, 0xffff, 1, 2], 'frame seq wraps 0xffff -> 1: %r' % [s for s, *_ in got[:4]])
    sch = [o for _, b, t, o in got[:7]]
    check([len(o['eventList']) for o in sch] == [10] * 6 + [4], 'batch sizes')
    check(all(o['scheduleTotal'] == 64 for o in sch) and [o['isLastBatch'] for o in sch] == [False] * 6 + [True], 'batch totals / last flag')
    check([e['title'] for o in sch for e in o['eventList']] == ['E%02d' % i for i in range(64)], 'batch order')
    empty = got[7][3]
    check(empty == {'scheduleTotal': 0, 'isLastBatch': True, 'eventList': []}, 'empty schedule frame %r' % empty)
    check(got[8][3]['total'] == 5 and len(got[8][3]['eventList']) == 1, 'given total kept')
    check(got[9][1:3] == (15, 18) and got[9][3] == {'cmd': 'x', 'n': 1}, 'raw frame')
    kept = got[10][3]['eventList'][0]
    check(kept['eventID'] == 77 and kept['status'] == 2 and list(kept) == SCHED_KEYS, 'logged-key overrides in place')
    ts = [float(l.split('\t')[1]) for l in (d / 'frames.tsv').read_text().splitlines()[1:]]
    check(ts[0] == 2.5 and ts[6] == 2.5 and abs(ts[7] - 2.55) < 1e-9, 't and gap: %r' % ts[:8])
    for bad, what in (({'frames': [{'kind': 'nav_turn'}]}, 'unknown data frame kind'),   # stage 4c: weather, route and music are kinds now
                      ({'frames': [{'kind': 'todo', 'items': [{'title': 'a', 'colour': 1}]}]}, 'unknown key')):
        p = Path(tmp) / 'bad.json'; p.write_text(json.dumps(bad))
        r = subprocess.run([sys.executable, '-I', str(TOOL), 'data', str(p), '-o', str(Path(tmp) / 'bad')], capture_output=True, text=True)
        check(r.returncode != 0 and what in r.stderr, 'refused: %s (%r)' % (what, r.stderr.strip()))


def test_weather_units(tmp):
    print('$ stage 4c: weather (business 15, type 18) and units (business 15, type 5, system_unints_config)')
    d = Path(tmp) / 'wx'; d.mkdir()
    res = run_tool({'now': '2026-12-04 13:47:05', 'offset': 28800, 'frames': [
        {'kind': 'weather', 'location': 'Shanghai', 'icon': 101, 'temp': 18},
        {'kind': 'weather', 'location': '上海', 'icon': 302, 'temp': -3, 'ts': 1796356284},
        {'kind': 'units', 'temp_unit': 2},
        {'kind': 'units'}]}, d)
    got = verify_dir(d)
    if got is None:
        return
    check([(b, t) for _, b, t, _ in got] == [(15, 18), (15, 18), (15, 5), (15, 5)], 'weather/units frame list %r' % [(b, t) for _, b, t, _ in got])
    w = got[0][3]
    check(list(w) == ['cmd', 'payload'] and w['cmd'] == 'current_weather_update', 'weather keys')
    check(list(w['payload']) == ['value', 'mode', 'data', 'ts'] and w['payload']['value'] == 0 and w['payload']['mode'] == 0, 'weather payload keys')
    check(w['payload']['ts'] == str(res['now_utc']), 'weather ts defaults to now, as a string: %r' % w['payload']['ts'])
    inner = json.loads(w['payload']['data'])
    check(list(inner) == ['location', 'icon', 'temp'] and inner == {'location': 'Shanghai', 'icon': 101, 'temp': 18}, 'weather data %r' % inner)
    inner = json.loads(got[1][3]['payload']['data'])
    check(inner == {'location': '上海', 'icon': 302, 'temp': -3} and got[1][3]['payload']['ts'] == '1796356284', 'weather data 2 %r' % inner)
    u = got[2][3]
    check(list(u) == ['cmd', 'payload'] and u['cmd'] == 'system_unints_config' and list(u['payload']) == ['value', 'mode', 'data'], 'units keys')
    inner = json.loads(u['payload']['data'])
    check(list(inner) == ['date_format', 'time_format', 'temp_unit', 'measurement'] and inner['temp_unit'] == 2, 'units data %r' % inner)
    check(json.loads(got[3][3]['payload']['data']) == {'date_format': 'yyyy/M/d', 'time_format': 1, 'temp_unit': 1, 'measurement': 2}, 'units defaults')


def dashboard_obj(tmp, name, frame):
    d = Path(tmp) / name; d.mkdir()
    run_tool({'frames': [frame]}, d)
    got = verify_dir(d)
    return got[0] if got else None


def test_dashboard(tmp):
    print('$ dashboard: dashboard_update with a widget list (biz 15, type 18), its stock checks and refusals')
    g = dashboard_obj(tmp, 'dash-default', {'kind': 'dashboard'})
    if g:
        _, biz, t, obj = g
        check((biz, t) == (15, 18), 'dashboard frame is biz 15 type 18: %r' % ((biz, t),))
        check(list(obj) == ['cmd', 'payload'] and obj['cmd'] == 'dashboard_update', 'dashboard cmd %r' % obj)
        pl = obj['payload']
        check(list(pl) == ['value', 'mode', 'data', 'ts'] and pl['value'] == 0 and pl['mode'] == 0 and pl['ts'] == '0',
              'dashboard payload keys and fixed values (the logged dashboard command\'s): %r' % pl)
        check(isinstance(pl['data'], str) and json.loads(pl['data']) == {'widgets': [2, 3]} and pl['data'] == '{"widgets":[2,3]}',
              'dashboard data is the compact JSON string {"widgets":[2,3]}: %r' % pl['data'])
    g = dashboard_obj(tmp, 'dash-simple', {'kind': 'dashboard', 'widgets': [3, 2, 1], 'simple_mode': 1})
    if g:
        check(json.loads(g[3]['payload']['data']) == {'simple_mode': 1, 'widgets': [3, 2, 1]}, 'dashboard simple_mode and order kept')
    for i, (bad, what) in enumerate((([2, 2], 'widgets'), ([0], 'widgets'), ([7], 'widgets'), ([], 'widgets'),
                                     ([1, 2, 3, 4, 5, 6, 1], 'widgets'), ([2.0], 'widgets'), (['2'], 'widgets'))):
        p = Path(tmp) / ('dbad%d.json' % i); p.write_text(json.dumps({'frames': [{'kind': 'dashboard', 'widgets': bad}]}))
        r = subprocess.run([sys.executable, '-I', str(TOOL), 'data', str(p), '-o', str(Path(tmp) / ('dbad%d' % i))], capture_output=True, text=True)
        check(r.returncode != 0 and what in r.stderr, 'dashboard refuses widgets %r (%r)' % (bad, r.stderr.strip()))
    p = Path(tmp) / 'dbadsm.json'; p.write_text(json.dumps({'frames': [{'kind': 'dashboard', 'simple_mode': 3}]}))
    r = subprocess.run([sys.executable, '-I', str(TOOL), 'data', str(p), '-o', str(Path(tmp) / 'dbadsm')], capture_output=True, text=True)
    check(r.returncode != 0 and 'simple_mode' in r.stderr, 'dashboard refuses simple_mode 3')


def live_packets(got):
    """Pairs (sync, chunk) of business 0x11 into [(name, packet bytes)], checking stock's receiver rules on each pair."""
    out, frs = [], [g for g in got if g[1] == 0x11]
    check(len(frs) % 2 == 0, 'file frames come in pairs (%d)' % len(frs))
    for k in range(0, len(frs) - 1, 2):
        sy, ch = frs[k][3], frs[k + 1][3]
        if not (check(sy['member'] == 'sync' and ch['member'] == 'chunk', 'pair %d is sync then chunk' % (k // 2))):
            continue
        data = ch['chunk_data']
        check(sy['uuid'] == ch['uuid'] and 1 <= len(sy['uuid'].encode()) <= 63, 'pair %d: one uuid of 1..63 bytes (stock: snprintf 64, strcmp)' % (k // 2))
        check(sy['file_size'] == len(data) == ch['chunk_size'] and 0 < len(data) <= 0x5000, 'pair %d: size = chunk_size = data, one first request (<= 0x5000)' % (k // 2))
        check('chunk_start' not in ch and 'chunk_id' not in ch, 'pair %d: the chunk starts at 0 (id 0), zero fields absent' % (k // 2))
        check(sy['md5'] == hashlib.md5(data).hexdigest(), 'pair %d: md5 of the data, lower-case hex (stock: strcasecmp)' % (k // 2))
        check(sy['bus_id'] == 17 and sy['file_name'] in ('turbo-music.tmu', 'turbo-navigation.tnv'), 'pair %d: bus_id 17 and the hook\'s file name' % (k // 2))
        out.append((sy['file_name'], data))
    return out


def packet_fields(name, b):
    """Independent decode of a TMU1 / TNV1 header (music.c tm_decode, nav_runtime.c tn_packet_valid layouts)."""
    u = lambda o: int.from_bytes(b[o:o + 4], 'little')
    if name == 'turbo-music.tmu':
        z = b[:24] + bytes(4) + b[28:]
        return {'magic': b[:4], 'ver': b[4], 'op': b[5], 'flags': b[6], 'sid': u(8), 'gen': u(12), 'seq': u(16), 'len': u(20),
                'crc_ok': u(24) == binascii.crc32(z) & 0xffffffff, 'body': b[32:]}
    z = b[:20] + bytes(4) + b[24:]
    return {'magic': b[:4], 'ver': b[4], 'op': b[5], 'sid': u(8), 'seq': u(12), 'len': u(16), 'crc_ok': u(20) == binascii.crc32(z) & 0xffffffff,
            'zero': b[24:32], 'body': b[32:]}


def firmware_check(tmp, kind, packets):
    """tests/board_record_live_check.c built with the host cc against the firmware's decoders; None when no cc."""
    exe = Path(tmp) / 'live_check'
    if not exe.exists():
        src = FW / 'src'
        r = subprocess.run(['cc', '-std=c11', '-O1', '-I', str(src), '-o', str(exe), str(FW / 'tests/board_record_live_check.c'),
                            str(src / 'music-runtime-v1/music.c'), str(src / 'navigation-runtime-v1/nav_runtime.c')], capture_output=True, text=True)
        if r.returncode:
            print('  firmware decoder check: SKIPPED (cc failed: %s)' % r.stderr.strip()[:200]); return None
    files = []
    for i, b in enumerate(packets):
        f = Path(tmp) / ('pkt-%s-%03d.bin' % (kind, i)); f.write_bytes(b); files.append(str(f))
    r = subprocess.run([str(exe), kind] + files, capture_output=True, text=True)
    return [(l.split()[0], int(l.split()[1])) for l in r.stdout.splitlines()]


def test_route_music(tmp):
    print('$ stage 4c C10.12: route (TNV1) and music (TMU1) packets as files on stock\'s file share (business 0x11), stock checks, refusals')
    d = Path(tmp) / 'live'; d.mkdir()
    spec = {'frames': [
        {'kind': 'route', 'op': 'start', 'distance_m': 300, 'road': 'Nanjing Rd', 'icon': 'right', 't': 45},
        {'kind': 'route', 'op': 'update', 'distance_m': 120, 'road': '南京东路', 'remaining_m': 1800},
        {'kind': 'route', 'op': 'heartbeat'},
        {'kind': 'route', 'op': 'mode', 'mode': 1},
        {'kind': 'route', 'op': 'stop'},
        {'kind': 'route', 'op': 'start', 'distance_m': 950, 'road': 'Huaihai Rd', 'points': [[0, 0], [1023, 1023]]},
        {'kind': 'music', 'op': 'open', 'title': 'Blue in Green', 'artist': 'Miles Davis'},
        {'kind': 'music', 'op': 'clock', 'title': 'Blue in Green', 'artist': 'Miles Davis', 'playing': False, 'position_ms': 61000},
        {'kind': 'music', 'op': 'query'},
        {'kind': 'music', 'op': 'close'},
        {'kind': 'music', 'op': 'clock', 'title': 'late', 'expect_refused': True},
        {'kind': 'music', 'op': 'open', 'sid': 2, 'title': '青花瓷', 'mode': 2}]}
    run_tool(spec, d)
    got = verify_dir(d)
    if got is None:
        return
    check([b for _, b, _, _ in got] == [0x11] * 24, 'every frame is business 0x11: %r' % [b for _, b, _, _ in got])
    pk = live_packets(got)
    routes = [b for n, b in pk if n == 'turbo-navigation.tnv']
    music = [b for n, b in pk if n == 'turbo-music.tmu']
    check(len(routes) == 6 and len(music) == 6, 'six route and six music files')
    rf = [packet_fields('turbo-navigation.tnv', b) for b in routes]
    check([f['op'] for f in rf] == [1, 2, 3, 5, 4, 1], 'route ops %r' % [f['op'] for f in rf])
    check([(f['sid'], f['seq']) for f in rf] == [(1, 1), (1, 2), (1, 3), (1, 4), (1, 5), (2, 1)], 'route sid/seq %r' % [(f['sid'], f['seq']) for f in rf])
    check(all(f['magic'] == b'TNV1' and f['ver'] == 1 and f['crc_ok'] and f['zero'] == bytes(8) and f['len'] == len(f['body']) for f in rf), 'route headers and CRC-32')
    sc = rf[1]['body']
    check(sc[0] == 3 and int.from_bytes(sc[4:8], 'little') == 120 and int.from_bytes(sc[8:12], 'little') == 1800 and
          sc[24:24 + sc[22]].decode() == '南京东路' and sc[23] == 0, 'route scene: icon, distance, remaining, road')
    check(rf[2]['len'] == 0 and rf[3]['body'] == b'\x01' and rf[5]['body'][1] == 2, 'heartbeat empty, mode byte, two points')
    mf = [packet_fields('turbo-music.tmu', b) for b in music]
    check([f['op'] for f in mf] == [1, 2, 6, 5, 2, 1], 'music ops %r' % [f['op'] for f in mf])
    check([(f['sid'], f['gen'], f['seq']) for f in mf] == [(1, 1, 1), (1, 1, 2), (1, 1, 3), (1, 1, 4), (1, 1, 5), (2, 1, 1)], 'music sid/gen/seq')
    check(all(f['magic'] == b'TMU1' and f['ver'] == 1 and f['flags'] == 0 and f['crc_ok'] and f['len'] == len(f['body']) for f in mf), 'music headers and CRC-32')
    st = mf[0]['body']
    check(len(st) == 208 and st[8] == 1 and st[9] == 0 and st[16:112].rstrip(b'\0') == b'Blue in Green' and st[112:192].rstrip(b'\0') == b'Miles Davis'
          and st[192:] == bytes(16), 'music state: playing, title, artist, zero tail')
    check(mf[1]['body'][8] == 0 and int.from_bytes(mf[1]['body'][:4], 'little') == 61000, 'music clock: paused at 61 s')
    check(mf[5]['body'][16:112].rstrip(b'\0').decode() == '青花瓷' and mf[5]['body'][9] == 2, 'music open 2: hanzi title, mode 2')
    fw = firmware_check(tmp, 'n', routes)
    if fw is not None:
        check(fw == [('ok', 0)] * 6, 'firmware tn_packet_valid + tn_receive: every route packet decodes and is TN_OK: %r' % fw)
        fm = firmware_check(tmp, 'm', music)
        check(fm == [('ok', 0)] * 4 + [('ok', 4), ('ok', 0)], 'firmware tm_decode + tm_receive: TM_OK, the clock after the close NO_SESSION (4): %r' % fm)
        print('  firmware decoders (cc build of tests/board_record_live_check.c): route results %s; music results %s' % (
            ' '.join(str(x) for _, x in fw), ' '.join(str(x) for _, x in fm)))
    for bad, what in (([{'kind': 'music', 'op': 'clock'}], 'NO_SESSION'),
                      ([{'kind': 'music'}, {'kind': 'music', 'op': 'clock', 'seq': 1}], 'STALE'),
                      ([{'kind': 'music', 'title': 'x' * 96}], 'title is 96 bytes'),
                      ([{'kind': 'music', 'title': 'a\tb'}], 'control character'),
                      ([{'kind': 'music', 'artist': 'y' * 80}], 'artist is 80 bytes'),
                      ([{'kind': 'music', 'mode': 3}], 'mode must be'),
                      ([{'kind': 'music', 'playing': 1}], 'playing must be'),
                      ([{'kind': 'music', 'position_ms': 86400001}], 'position_ms must be'),
                      ([{'kind': 'music', 'op': 'lyrics'}], 'op must be'),
                      ([{'kind': 'music', 'sid': 0}], 'sid must be'),
                      ([{'kind': 'music', 'uuid': 'u' * 64}], 'uuid must be'),
                      ([{'kind': 'route', 'op': 'update'}], 'NO_SESSION'),
                      ([{'kind': 'route'}, {'kind': 'route', 'op': 'stop'}, {'kind': 'route', 'sid': 1}], 'STALE'),
                      ([{'kind': 'route'}, {'kind': 'route', 'op': 'update', 'seq': 1}], 'STALE'),
                      ([{'kind': 'route', 'icon': 11}], 'icon must be'),
                      ([{'kind': 'route', 'icon': 'north'}], 'icon must be'),
                      ([{'kind': 'route', 'distance_m': 1000001}], 'distance_m must be'),
                      ([{'kind': 'route', 'remaining_s': 604801}], 'remaining_s must be'),
                      ([{'kind': 'route', 'heading': 360}], 'heading must be'),
                      ([{'kind': 'route', 'x': 1024}], 'x must be'),
                      ([{'kind': 'route', 'road': 'r' * 97}], 'road is 97 bytes'),
                      ([{'kind': 'route', 'turn': 't' * 49}], 'turn is 49 bytes'),
                      ([{'kind': 'route', 'points': [[0, 0]] * 33}], 'points must be'),
                      ([{'kind': 'route', 'op': 'jump'}], 'op must be')):
        p = Path(tmp) / 'bad-live.json'; p.write_text(json.dumps({'frames': bad}))
        r = subprocess.run([sys.executable, '-I', str(TOOL), 'data', str(p), '-o', str(Path(tmp) / 'bad-live')], capture_output=True, text=True)
        check(r.returncode != 0 and what in r.stderr, 'refused: %s %r (%r)' % (what, bad[-1], r.stderr.strip()[:160]))


def test_mutation(tmp):
    print('$ mutation: the decoder catches a flipped byte in frames.bin, payloads.bin and pieces.bin')
    d = Path(tmp) / 'main'
    caught = 0
    for name, at in (('frames.bin', 40), ('payloads.bin', 30), ('pieces.bin', 600), ('frames.bin', 3)):
        p = d / name; orig = p.read_bytes()
        b = bytearray(orig); b[at] ^= 0x01; p.write_bytes(bytes(b))
        before = len(FAILS)
        print('  (expected FAIL lines follow for %s byte %d)' % (name, at))
        verify_dir(d)
        n = len(FAILS) - before
        del FAILS[before:]
        p.write_bytes(orig)
        caught += n > 0
        check(n > 0, 'mutation %s byte %d not caught' % (name, at))
    print('  %d of 4 mutations caught' % caught)
    before = len(FAILS); verify_dir(d); check(len(FAILS) == before, 'restored folder verifies clean')


def test_replay(tmp, rd):
    print('$ byte-for-byte against the replay tool\'s frames in %s' % rd.name)
    rows = [l.split('\t') for l in (rd / 'frames.tsv').read_text(encoding='utf-8').splitlines()]
    col = {k: i for i, k in enumerate(rows[0])}
    blob = (rd / 'frames.bin').read_bytes()
    picked = {}
    for r in rows[1:]:
        biz, t, label = int(r[col['biz']]), r[col['pb_type']], r[col['cmd_action']]
        k = ('clock' if (biz, t, label) == (15, '5', 'cmd=sync_time') else 'schedule' if (biz, t) == (22, '5')
             else 'todo' if (biz, t) == (22, '6') else 'weather' if (biz, t, label) == (15, '18', 'cmd=current_weather_update')
             else 'units' if (biz, t, label) == (15, '5', 'cmd=system_unints_config')
             else 'dashboard' if (biz, t, label) == (15, '18', 'cmd=dashboard_config') else None)
        if k:
            picked.setdefault(k, []).append(r)
    n = 0
    for kind, rs in sorted(picked.items()):
        for r in rs:
            fo, fl, seq = int(r[col['frame_off']]), int(r[col['frame_len']]), int(r[col['seq']])
            want = blob[fo:fo + fl]
            (s, b, pl, raw), = decode_frames(want)
            _, obj = message(pl)
            if kind == 'dashboard':
                # The logged dashboard command is a dashboard_config query (data ""); the tool's dashboard_update must have
                # the same frame shape, key order and fixed values, with only cmd and data different.
                d = Path(tmp) / ('replay-dashboard-%d' % seq); d.mkdir()
                run_tool({'frames': [{'kind': 'dashboard'}]}, d, '--frame-seq', str(seq))
                (ms, mb, mpl, _), = decode_frames((d / 'frames.bin').read_bytes())
                mt, mobj = message(mpl)
                lt = int(r[col['pb_type']])
                same = dict(mobj, cmd=obj['cmd'], payload=dict(mobj['payload'], data=obj['payload']['data']))
                check((ms, mb, mt) == (s, b, lt) and same == obj and list(same['payload']) == list(obj['payload']),
                      'replay dashboard seq %d: shape differs from the logged command (%r vs %r)' % (seq, mobj, obj))
                n += 1
                continue
            if kind == 'clock':
                inner = json.loads(obj['payload']['data'])
                spec = {'frames': [{'kind': 'clock', 'utc': int(inner['utc']), 'offset': inner['offset'], 'timezone': inner['timezone']}]}
            elif kind == 'schedule':
                spec = {'frames': [{'kind': 'schedule', 'total': obj['scheduleTotal'], 'events': [dict(e) for e in obj['eventList']]}]}
            elif kind == 'weather':   # stage 4c
                inner = json.loads(obj['payload']['data'])
                spec = {'frames': [dict(kind='weather', ts=int(obj['payload']['ts']), **inner)]}
            elif kind == 'units':     # stage 4c
                spec = {'frames': [dict(kind='units', **json.loads(obj['payload']['data']))]}
            else:
                spec = {'frames': [{'kind': 'todo', 'total': obj['total'], 'items': [dict(e) for e in obj['eventList']]}]}
            for e in spec['frames'][0].get('events', []):   # times given as logged keys; start/end only to satisfy the parser
                e.setdefault('start', '00:00')
            d = Path(tmp) / ('replay-%s-%d' % (kind, seq)); d.mkdir()
            run_tool(spec, d, '--frame-seq', str(seq))
            mine = (d / 'frames.bin').read_bytes()
            check(mine == want, 'replay %s seq %d: rebuilt frame differs (%d vs %d bytes)' % (kind, seq, len(mine), len(want)))
            n += 1
    for k in ('clock', 'schedule', 'todo', 'weather', 'units', 'dashboard'):
        check(k in picked, 'replay folder has a %s frame' % k)
    print('  %d logged frames rebuilt (%s)' % (n, ', '.join('%s %d' % (k, len(v)) for k, v in sorted(picked.items()))))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--replay', type=Path, help="the replay tool's output folder for one variant (frames.bin, frames.tsv)")
    a = ap.parse_args()
    with tempfile.TemporaryDirectory(prefix='board-record-data-') as tmp:
        test_main_set(tmp)
        test_tomorrow_fixture(tmp)
        test_batches_and_options(tmp)
        test_weather_units(tmp)
        test_dashboard(tmp)
        test_route_music(tmp)
        test_mutation(tmp)
        if a.replay:
            test_replay(tmp, a.replay)
        else:
            print('$ byte-for-byte against the replay: SKIPPED (no --replay DIR)')
    print('%s: %d failure(s)' % ('PASS' if not FAILS else 'FAIL', len(FAILS)))
    sys.exit(1 if FAILS else 0)


if __name__ == '__main__':
    main()
