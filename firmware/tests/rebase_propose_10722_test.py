#!/usr/bin/env python3
"""The 1.0.6.11 -> 1.0.7.22 rebase derive on the live pair: with the reviewed 1.0.7.22 entries of tools/rebase_derive.py
every row is accepted, the table written is the pinned one and the committed baseline/rebase-1.0.6.11-to-1.0.7.22.json
byte for byte, and the two positional rules clear exactly the rows they were reviewed for.

Inputs, the ones the 1.0.7.22 entries were reviewed against, under $TURBO_INPUTS/decomp/dirty/re-1.0.7.22/port-1/table
and checked before any run: the readiness TSV and its moved twin, each by sha256 (PINS), and the whole old-tree export
(1.0.6.11, lane code landed) by its file count and manifest (OLD_TREE), which covers every file the derive reads through
--old-tree (link.ld, build-inputs.json, the old table under baseline/, trampolines.S, tests/stock_abi_test.py and the
src, include and tests files it scans). The manifest is the sha256 of one '<sha256>  firmware/<path>' line per regular
file, in byte order of path: what `find firmware -type f | LC_ALL=C sort | xargs shasum -a 256` prints in old-tree.
The two stock ZIPs, at the paths build.py's STOCK_SHAPES gives them, are not pinned here: the derive checks each one
itself (build.safe_zip, against the old tree's stockZIP and stock_zip's pin for 1.0.7.22).

Four runs of tools/rebase_derive.py --propose, each in its own process, all at the same time:
  1. as-is: exit 0 and exactly the counts in AS_IS (250 rows, all accepted: 202 link.ld, 27 edits, 14 values, 7 ABI
     ranges; 190 shift, 60 changed); the written table hashes to TABLE_SHA256, equals the committed table (TABLE) byte
     for byte, has no rejected row, and holds all four
     addLinkld rows (ADDED) at the old and new values of their reviewed entries; every 1.0.7.22 REVIEWED_SITES entry
     applies, and each one with site pairs holds them; the ten rule rows are accepted, exactly four with a
     positionalSetAside record, in the report and in the written table's own proofs alike, and set_size is the only
     row with badOutsideBody, one edge at +48;
  2. moved (two rule rows proposed at align's answers): exactly those two rejected (248 accepted), each with sig, body
     and call disagreeing and no set-aside record;
  3. --disable-method call: every call record is the disabled one; exactly 45 rows rejected (205 accepted), the set
     whose sorted '<kind> <name>' lines hash to NO_CALL_REJECTED, among them the nine align rows, each with align
     disagreeing; no row with a positionalSetAside record, and set_size still accepted (the edge2 rule does not need
     call);
  4. --disable-method set-aside: exactly the nine align rows rejected (241 accepted), likewise; and each moved row's
     align answer here is its proposal in the moved TSV.
Rows are named; no stock address is written here (tests/ is scanned for them). The inputs live outside the repository,
under $TURBO_INPUTS, which must be exported; like tests/rebase_propose_test.py the test runs in test.py's tmg4-host
group. Offline; writes only to a temporary folder."""
import csv
import hashlib
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

FW = Path(__file__).resolve().parents[1]
TABLE_DIR = 'decomp/dirty/re-1.0.7.22/port-1/table'
TABLE = FW/'baseline/rebase-1.0.6.11-to-1.0.7.22.json'   # the committed table: the as-is run's output, byte for byte
PINS = {'propose-10722.tsv': '1665606fde69793c667accf0db115f7114599e3e9ce177a2134ff1ff7a6f8e57',
        'propose-10722-moved.tsv': 'ded85c9b4e7c51d7926912c0e564a95316778046f53e9b720f6afd0348ed7a87'}
OLD_TREE = (489, '878de9163e56deaa2afbecee71c3283627a5d8b103dec037a357b2901a76da69')   # files, manifest sha256
# What the as-is run gives: the report's counts, the written table's sha256, and the four link.ld rows that
# REVIEWED_UNIVERSE_CHANGES['1.0.7.22'] adds (their values are read from the tool, not written here).
AS_IS = {'rows': 250, 'accepted': 250, 'rejected': 0,
         'byFamily': {'linkld': {'accepted': 202, 'rejected': 0}, 'edit': {'accepted': 27, 'rejected': 0},
                      'value': {'accepted': 14, 'rejected': 0}, 'abi-range': {'accepted': 7, 'rejected': 0}},
         'byVerdict': {'changed': 60, 'shift': 190}}
TABLE_SHA256 = 'a7bf7862b8e22bc1fe47d75f15f2ffef0077502db33d8cc61c85e4882cca18b9'
ADDED = ('port_stock_delete', 'stock_dnd_refresh', 'stock_pack_load', 'tio_view_manager_global')
# The rows --disable-method call rejects: how many, and the sha256 of their sorted '<kind> <name>' lines.
NO_CALL_REJECTED = (45, 'ab94131df6ba356aa768821493850cff4ee8526f33510bbbc02d695a45b6a9c5')
# The nine align rows of DESIGN-TABLE-R2 1.4 class 3 (by the end of their link.ld name), the four of them that keep a
# set-aside record once every row is known, and the row whose bad edge lies past its own body.
ALIGN_ROWS = ('menu_translate', 'tap_lv_border_opa', 'get_width', 'border_color', 'border_width', 'pad_top', 'pad_bottom',
              'pad_left', 'pad_right')
SET_ASIDE = ('menu_translate', 'get_width', 'border_color', 'border_width')
EDGE_ROW = 'set_size'


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def propose(mode, tsv, inputs, out, *extra):
    """Starts one --propose run; returns (mode, out, process)."""
    shapes = load(FW/'build.py', 'propose_10722_build').STOCK_SHAPES
    stock = {b: inputs/shapes[b]['stockZIPPath'][1] for b in ('1.0.6.11', '1.0.7.22')}
    assert all(shapes[b]['stockZIPPath'][0] == 'inputs' for b in stock), 'a stock ZIP is not under $TURBO_INPUTS'
    args = ['--propose', str(tsv), '--old-tree', str(inputs/TABLE_DIR/'old-tree/firmware'),
            '--stock-old', str(stock['1.0.6.11']), '--stock-new', str(stock['1.0.7.22']),
            '--from', '1.0.6.11', '--to', '1.0.7.22', '--inputs-root', str(inputs),
            '--report', str(out/(mode + '-report.json'))] + list(extra)
    return mode, out, subprocess.Popen([sys.executable, '-I', str(FW/'tools/rebase_derive.py')] + args, cwd=FW.parent,
                                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def finish(run, code):
    mode, out, process = run
    stdout, stderr = process.communicate()
    assert process.returncode == code, '%s: rebase_derive --propose exit %s, want %d:\n%s%s' % (
        mode, process.returncode, code, stdout[-2000:], stderr[-2000:])
    return json.loads((out/(mode + '-report.json')).read_text())


def row(report, suffix):
    """The one link.ld row whose name is suffix or ends in _suffix."""
    got = [x for x in report['rows'] if x['kind'] == 'linkld' and (x['name'] == suffix or x['name'].endswith('_' + suffix))]
    assert len(got) == 1, '%s: %d rows' % (suffix, len(got))
    return got[0]


def state(x, method):
    return x['proof'].get(method, {}).get('state')


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def manifest(tree):
    """(file count, sha256 of the manifest) of the folder tree, named firmware/ in the manifest (module docstring)."""
    rels = sorted(('firmware/' + p.relative_to(tree).as_posix() for p in tree.rglob('*') if p.is_file() and not p.is_symlink()),
                  key=lambda rel: rel.encode())
    lines = ''.join('%s  %s\n' % (sha256((tree/rel[len('firmware/'):]).read_bytes()), rel) for rel in rels)
    return len(rels), sha256(lines.encode())


def check_inputs():
    """$TURBO_INPUTS, after checking every pinned input under it; each failure has its own message."""
    raw = os.environ.get('TURBO_INPUTS', '')
    assert raw and Path(raw).is_dir(), 'set TURBO_INPUTS to the inputs folder'
    inputs = Path(raw)
    for rel, digest in PINS.items():
        path = inputs/TABLE_DIR/rel
        assert path.is_file(), '%s is missing from $TURBO_INPUTS/%s' % (rel, TABLE_DIR)
        got = sha256(path.read_bytes())
        assert got == digest, '%s is not the input the 1.0.7.22 entries were reviewed against: sha256 %s, want %s' % (
            rel, got, digest)
    tree = inputs/TABLE_DIR/'old-tree/firmware'
    assert tree.is_dir(), 'old-tree/firmware is missing from $TURBO_INPUTS/%s' % TABLE_DIR
    got = manifest(tree)
    assert got == OLD_TREE, ('old-tree/firmware is not the export the 1.0.7.22 entries were reviewed against: %d files, '
                             'manifest sha256 %s; want %d, %s' % (got + OLD_TREE))
    return inputs


def main():
    inputs = check_inputs()
    der = load(FW/'tools/rebase_derive.py', 'propose_10722_derive')
    entries = {(k, n): v for (t, k, n), v in der.REVIEWED_SITES.items() if t == '1.0.7.22'}
    tsv, moved_tsv = inputs/TABLE_DIR/'propose-10722.tsv', inputs/TABLE_DIR/'propose-10722-moved.tsv'
    def read(path):
        with open(path, newline='') as f:
            return {(r['kind'], r['name']): r['new_address_1611'] for r in csv.DictReader(f, delimiter='\t')}
    a, b = read(tsv), read(moved_tsv)
    moved = {k[1]: b[k] for k in a if a[k] != b[k]}
    assert set(a) == set(b) and len(moved) == 2, 'the moved TSV must differ from the TSV in exactly two proposals'
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp)
        runs = [propose('as-is', tsv, inputs, out, '--out', str(out/'table.json')),
                propose('moved', moved_tsv, inputs, out, '--out', str(out/'moved.json')),
                propose('without-call', tsv, inputs, out, '--disable-method', 'call'),
                propose('without-set-aside', tsv, inputs, out, '--disable-method', 'set-aside')]
        try:
            full, mv, no_call, no_sa = finish(runs[0], 0), finish(runs[1], 3), finish(runs[2], 3), finish(runs[3], 3)
        finally:
            for _mode, _out, process in runs:
                if process.poll() is None:
                    process.kill()
                    process.wait()
        raw = (out/'table.json').read_bytes()
    table = json.loads(raw)
    # 1. as-is: all four added link.ld rows in the written table at their entries' values, the exact counts, the table's hash
    added = der.REVIEWED_UNIVERSE_CHANGES['1.0.7.22']['addLinkld']
    links = {r['symbol']: r for r in table['linkld']}
    for sym in ADDED:
        assert sym in links, '%s: not a link.ld row of the written table' % sym
        assert sym in added and [int(links[sym][k], 16) for k in ('old', 'new')] == [int(added[sym][k], 16) for k in ('old', 'new')], \
            '%s: the table has old %s, new %s; its addLinkld entry %s' % (sym, links[sym]['old'], links[sym]['new'], added.get(sym))
    assert full['counts'] == AS_IS, full['counts']
    families = {f: len(table[f]) for f in ('linkld', 'edits', 'values', 'stockAbiRanges', 'rejected')}
    assert families == {'linkld': 202, 'edits': 27, 'values': 14, 'stockAbiRanges': 7, 'rejected': 0}, families
    assert sha256(raw) == TABLE_SHA256, 'the written table hashes to %s, not the pinned %s' % (sha256(raw), TABLE_SHA256)
    assert TABLE.is_file() and raw == TABLE.read_bytes(), 'the written table is not the committed %s byte for byte' % TABLE.name
    reviewed = {(x['kind'], x['name']): x['proof']['reviewedSite'] for x in full['rows'] if 'reviewedSite' in x['proof']}
    assert set(reviewed) == set(entries) and all(v['applies'] for v in reviewed.values()), \
        'every 1.0.7.22 REVIEWED_SITES entry must apply: %s' % sorted(k for k, v in reviewed.items() if not v['applies'])
    with_pairs = [k for k, v in entries.items() if 'pairs' in v]
    by_key = {(x['kind'], x['name']): x for x in full['rows']}
    assert with_pairs and all(state(by_key[k], 'pairs') == 'agree' for k in with_pairs), with_pairs
    for suffix in ALIGN_ROWS + (EDGE_ROW,):
        assert row(full, suffix)['status'] == 'accepted', suffix
    names = lambda key: sorted(x['name'] for x in full['rows'] if key(x['proof']))
    assert names(lambda p: 'positionalSetAside' in p) == sorted(row(full, s)['name'] for s in SET_ASIDE), \
        names(lambda p: 'positionalSetAside' in p)
    # the written table's own proofs hold the same set-aside records, on exactly those rows
    in_table = {r.get('symbol') or r.get('role') or r.get('name') or r['old']: r['proof']['positionalSetAside']
                for f in ('linkld', 'edits', 'values', 'stockAbiRanges') for r in table[f] if 'positionalSetAside' in r['proof']}
    assert in_table == {row(full, s)['name']: row(full, s)['proof']['positionalSetAside'] for s in SET_ASIDE}, sorted(in_table)
    edge = row(full, EDGE_ROW)['proof']['edge2']
    assert names(lambda p: p.get('edge2', {}).get('badOutsideBody')) == [row(full, EDGE_ROW)['name']] and \
        len(edge['badOutsideBody']) == 1 and edge['badOutsideBody'][0].startswith('+48 ') and edge['state'] == 'agree', edge
    # 2. moved
    rejected = {x['name']: x for x in mv['rows'] if x['status'] != 'accepted'}
    assert set(rejected) == set(moved) and (mv['counts']['accepted'], mv['counts']['rejected']) == (248, 2), \
        (sorted(rejected), mv['counts'])
    for x in rejected.values():
        assert all(state(x, k) == 'disagree' for k in ('sig', 'body', 'call')), x['name']
        assert 'positionalSetAside' not in x['proof'], x['name']
    # 3. without call, 4. without the set-aside
    for report, exact in ((no_call, False), (no_sa, True)):
        for suffix in ALIGN_ROWS:
            x = row(report, suffix)
            assert x['status'] == 'rejected' and state(x, 'align') == 'disagree' and 'positionalSetAside' not in x['proof'], \
                (report['disabledMethods'], suffix)
        assert row(report, EDGE_ROW)['status'] == 'accepted', report['disabledMethods']
        assert not [x['name'] for x in report['rows'] if 'positionalSetAside' in x['proof']], report['disabledMethods']
        if exact:
            assert sorted(x['name'] for x in report['rows'] if x['status'] != 'accepted') == \
                sorted(row(report, s)['name'] for s in ALIGN_ROWS), report['counts']
            assert (report['counts']['accepted'], report['counts']['rejected']) == (241, 9), report['counts']
    # without call: exactly the 45 reviewed rows rejected
    lines = sorted('%s %s' % (x['kind'], x['name']) for x in no_call['rows'] if x['status'] != 'accepted')
    got = (len(lines), sha256(''.join(line + '\n' for line in lines).encode()))
    assert got == NO_CALL_REJECTED and (no_call['counts']['accepted'], no_call['counts']['rejected']) == (205, 45), \
        'without call: %d rows rejected, sha256 %s; want %d, %s: %s' % (got + NO_CALL_REJECTED + (lines,))
    # without call, call really was off: every call record is the disabled one
    assert all(x['proof']['call'] == {'state': 'none', 'note': 'disabled'} for x in no_call['rows'] if 'call' in x['proof'])
    for name, proposal in moved.items():
        x = next(r for r in no_sa['rows'] if r['name'] == name)
        assert int(x['proof']['align']['answer'], 16) == int(proposal, 16) & ~1, name
    print('rebase propose 1.0.7.22 PASS: %d rows accepted, 0 rejected; table sha256 %s, the committed table byte for '
          'byte (%d link.ld rows, all four added ones); %d reviewed entries apply (%d with site pairs); %d rows set aside, 1 bad edge past its body; moved: the 2 '
          'rows rejected (sig, body and call disagree); without call: the %d align rows rejected (%d rows in all, the '
          'pinned set); without the set-aside: exactly the %d align rows' % (
              full['counts']['accepted'], sha256(raw)[:16], families['linkld'], len(reviewed), len(with_pairs), len(SET_ASIDE),
              len(ALIGN_ROWS), no_call['counts']['rejected'], len(ALIGN_ROWS)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
