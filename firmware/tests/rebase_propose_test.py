#!/usr/bin/env python3
"""The committed 1.0.5.12 -> 1.0.6.11 rebase table reproduces from its inputs, and the call-site extension (TMG20,
rebase_derive.py addCallSites) and the raw-edit extension (TMG23, addRawEdits) add nothing but their own rows.

Three runs of tools/rebase_derive.py --propose, each in its own process (the three run at the same time), with the inputs the table records (the
readiness TSV, the old-tree export and both stock ZIPs, under $TURBO_INPUTS):
  1. as the tool is: the output equals baseline/rebase-1.0.5.12-to-1.0.6.11.json byte for byte;
  2. with REVIEWED_UNIVERSE_CHANGES['1.0.6.11']['addCallSites'] removed: the output equals the committed table with the
     call-site edit rows and provenance.reviewed.universe.addCallSites taken out;
  3. with REVIEWED_UNIVERSE_CHANGES['1.0.6.11']['addRawEdits'] and their REVIEWED_BEFORE_CHANGES entries removed: the
     output equals the committed table with the raw-edit rows, provenance.reviewed.universe.addRawEdits and their
     provenance.reviewed.beforeChanges entries taken out.
In 2 and 3 the rows of each list must come in the same order, with no name twice, and every other row is equal, with
one listed exception (ANCHOR_DIFFS): align and entry take the nearest
accepted row on each side of x as their span anchors, so a removed row that was the nearest anchor of a neighbour
changes that neighbour's evidence string (another anchor, another span). ANCHOR_DIFFS names each such (family, row,
proof field) per run. The set of differing proof fields must be exactly that list, each listed field must name the
removed row as an anchor in the committed table ("(edit <role>)"), and the row's addresses, befores, verdict and checks
must stay equal. Everything else (notStock, the other provenance) is equal. Offline; writes only to a temporary
folder."""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

FW = Path(__file__).resolve().parents[1]
REPO = FW.parent
TABLE = FW/'baseline/rebase-1.0.5.12-to-1.0.6.11.json'
RUN = r'''
import importlib.util, sys
spec = importlib.util.spec_from_file_location('rebase_derive', sys.argv[1])
der = importlib.util.module_from_spec(spec); spec.loader.exec_module(der)
if sys.argv[2] == 'without-call-sites':
    der.REVIEWED_UNIVERSE_CHANGES['1.0.6.11'].pop('addCallSites')
if sys.argv[2] == 'without-raw-edits':
    for role in der.REVIEWED_UNIVERSE_CHANGES['1.0.6.11'].pop('addRawEdits'):
        der.REVIEWED_BEFORE_CHANGES.pop(('1.0.6.11', role))
sys.exit(der.main(sys.argv[3:]))
'''


def written(table):
    return (json.dumps(table, indent=1, ensure_ascii=False) + '\n').encode()


def propose(mode, inputs, out):
    """Starts one --propose run; finish() waits for it and returns the table it wrote."""
    args = ['--propose', str(inputs/'decomp/dirty/si/port-readiness-1.0.6.11/sites_final_1.0.6.11.tsv'),
            '--old-tree', str(inputs/'decomp/dirty/port/f2/table/accept/tmg11/firmware'),
            '--stock-old', str(REPO/'firmware-research/strix-1.0.5.12/stock/Strix-OS-1.0.5.12-original.zip'),
            '--stock-new', str(inputs/'tmg12-emu/stock/Strix-OS-1.0.6.11-members-canonical.zip'),
            '--from', '1.0.5.12', '--to', '1.0.6.11', '--inputs-root', str(inputs),
            '--out', str(out/(mode + '.json')), '--report', str(out/(mode + '-report.json'))]
    return mode, out, subprocess.Popen([sys.executable, '-I', '-c', RUN, str(FW/'tools/rebase_derive.py'), mode] + args,
                                       cwd=REPO, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def finish(run):
    mode, out, process = run
    stdout, stderr = process.communicate()
    assert process.returncode == 0, '%s: rebase_derive --propose failed:\n%s%s' % (mode, stdout[-2000:], stderr[-2000:])
    return (out/(mode + '.json')).read_bytes()


# (family, row, proof field) that may differ in each run, and why (see the module doc). TMG23: the vm_set_state call
# site is the upper span anchor of resume_vm_event's align; the BoardView allocation, the nearest accepted row above
# applyDashboardUpdate, is the upper span anchor of board_apply's and resume_board_apply's align and entry. In each case
# the state stays as it was (agree, or none); only the anchor named and the span change. (No addresses here: tests/ is
# scanned for stock addresses.)
ANCHOR_DIFFS = {
    'addCallSites': {('linkld', 'resume_vm_event', 'align')},
    'addRawEdits': {('linkld', 'resume_board_apply', 'align'), ('edits', 'Entry trampoline board_apply', 'align'),
                    ('edits', 'Entry trampoline board_apply', 'entry')},
}


def without(table, got, removed, universe_key, before_changes=()):
    """Problems of `got` (a table written without the extension) against the committed `table` less the `removed` edit
    roles (see the module doc); empty when it holds."""
    out = []
    got = json.loads(got)
    expected = json.loads(json.dumps(table))
    expected['edits'] = [e for e in expected['edits'] if e['role'] not in removed]
    reviewed = expected['provenance']['reviewed']
    del reviewed['universe'][universe_key]
    for role in before_changes:
        del reviewed['beforeChanges'][role]
    anchors = ['(edit %s)' % role for role in removed]
    seen = set()
    for key, name in (('linkld', 'symbol'), ('edits', 'role'), ('values', 'name'), ('stockAbiRanges', 'old')):
        order_want, order_have = [r[name] for r in expected[key]], [r[name] for r in got[key]]
        for side, order in (('expected', order_want), ('written', order_have)):
            if len(set(order)) != len(order):
                out.append('%s: the %s table names a row twice: %s' % (key, side, sorted({n for n in order if order.count(n) > 1})))
        if order_want != order_have:
            out.append('%s rows differ in names or order (first difference at %d)' % (
                key, next((i for i, (a, b) in enumerate(zip(order_want, order_have)) if a != b), min(len(order_want), len(order_have)))))
        want, have = {r[name]: r for r in expected[key]}, {r[name]: r for r in got[key]}
        for n in set(want) & set(have):
            w, h = want[n], have[n]
            for field in set(w) | set(h):
                if field != 'proof' and w.get(field) != h.get(field):
                    out.append('%s %s: %s differs' % (key, n, field))
            for m in set(w.get('proof', {})) | set(h.get('proof', {})):
                a, b = w.get('proof', {}).get(m), h.get('proof', {}).get(m)
                if a != b:
                    seen.add((key, n, m))
                    if not any(x in json.dumps(a) for x in anchors):
                        out.append('%s %s: proof %s differs and names no removed row as an anchor' % (key, n, m))
                    elif (a or {}).get('state') != (b or {}).get('state'):
                        out.append('%s %s: proof %s changes state' % (key, n, m))
    if seen != ANCHOR_DIFFS[universe_key]:
        out.append('the differing proof fields %s are not the listed %s' % (sorted(seen), sorted(ANCHOR_DIFFS[universe_key])))
    for field in set(expected) | set(got):
        if field not in ('linkld', 'edits', 'values', 'stockAbiRanges') and expected.get(field) != got.get(field):
            out.append('%s differs' % field)
    return out


def main():
    inputs = Path(os.environ.get('TURBO_INPUTS', ''))
    assert inputs.is_dir(), 'set TURBO_INPUTS to the inputs folder'
    committed = TABLE.read_bytes()
    table = json.loads(committed)
    assert written(table) == committed, 'the committed table is not in the form the tool writes'
    sites = [e for e in table['edits'] if e['role'].startswith('Call site ')]
    assert sites and 'addCallSites' in table['provenance']['reviewed']['universe'], 'the committed table has no call site'
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp)
        runs = [propose('as-is', inputs, out), propose('without-call-sites', inputs, out), propose('without-raw-edits', inputs, out)]
        try:
            full, bare, no_raw = finish(runs[0]), finish(runs[1]), finish(runs[2])
        finally:
            for _mode, _out, process in runs:
                if process.poll() is None:
                    process.kill()
                    process.wait()
        assert full == committed, 'rebase_derive --propose does not reproduce the committed table byte for byte'
    raw = table['provenance']['reviewed']['universe'].get('addRawEdits', {})
    assert raw and all(role in {e['role'] for e in table['edits']} for role in raw), 'the committed table has no raw edit'
    problems = without(table, bare, {e['role'] for e in sites}, 'addCallSites')
    assert not problems, 'without addCallSites the table differs from the committed one in more than the call-site rows:\n  ' + '\n  '.join(problems)
    problems = without(table, no_raw, set(raw), 'addRawEdits', set(raw))
    assert not problems, 'without addRawEdits the table differs from the committed one in more than the raw-edit rows:\n  ' + '\n  '.join(problems)
    print('rebase propose PASS: the committed table reproduces byte for byte (%d edits, %d link.ld rows); without '
          'addCallSites the output is the same table less its %d call-site row(s) and their provenance entry, and without '
          'addRawEdits less its %d raw-edit row(s) and their provenance entries, every other row the same but for the %d listed '
          'anchor fields' % (len(table['edits']), len(table['linkld']), len(sites), len(raw), sum(len(v) for v in ANCHOR_DIFFS.values())))
    return 0


if __name__ == '__main__':
    sys.exit(main())
